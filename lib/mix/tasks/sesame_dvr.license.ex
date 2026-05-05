defmodule Mix.Tasks.SesameDvr.License do
  @moduledoc """
  Generates host fingerprints and signs or verifies Sesame DVR host licenses.
  """

  use Mix.Task

  alias SesameDvr.HostFingerprint
  alias SesameDvr.License

  @shortdoc "Manage Sesame DVR host-bound licenses"

  @usage """
  Usage:
    mix sesame_dvr.license fingerprint
    mix sesame_dvr.license public-key
    mix sesame_dvr.license sign --fingerprint FP --private-key private.pem --server-name NAME --out license.json
    mix sesame_dvr.license verify --path license.json [--fingerprint FP]

  Options:
    --fingerprint FP     Host fingerprint allowed by the license; can be repeated
    --private-key PATH   RSA private key PEM used for signing
    --schema SCHEMA      License schema. Default: sesame-dvr-license-v2
    --server-name NAME   Human-readable server name stored in the payload
    --license-id ID      Optional license id
    --customer-id ID     Optional customer id
    --feature NAME       Optional feature flag; can be repeated
    --limit KEY=VALUE    Optional numeric/string/bool limit; can be repeated
    --key-id ID          Optional signing/license key id stored in the payload
    --expires-at ISO     Optional ISO-8601 expiration time
    --not-before ISO     Optional ISO-8601 activation time
    --channel NAME       Allowed artifact channel; can be repeated
    --build-id ID        Allowed artifact build id; can be repeated
    --commit-sha SHA     Allowed artifact source commit; can be repeated
    --protected BOOL     Required artifact protected flag: true or false
    --target-os OS       Required artifact target OS
    --target-arch ARCH   Required artifact target architecture
    --out PATH           Write generated license JSON to PATH
    --path PATH          License path for verify; defaults to SESAME_DVR_LICENSE_PATH or /var/lib/sesame-dvr/license.json
    --ignore-artifact-constraints
                         Verify signature/time/fingerprint without checking runtime artifact constraints
  """

  @switches [
    help: :boolean,
    fingerprint: :keep,
    private_key: :string,
    schema: :string,
    server_name: :string,
    license_id: :string,
    customer_id: :string,
    feature: :keep,
    limit: :keep,
    key_id: :string,
    expires_at: :string,
    not_before: :string,
    channel: :keep,
    build_id: :keep,
    commit_sha: :keep,
    protected: :string,
    target_os: :string,
    target_arch: :string,
    out: :string,
    path: :string,
    ignore_artifact_constraints: :boolean
  ]

  @aliases [h: :help]

  @impl true
  def run(args) do
    Mix.Task.run("app.config")

    {opts, argv, invalid} = OptionParser.parse(args, strict: @switches, aliases: @aliases)
    if invalid != [], do: Mix.raise("Invalid option(s): #{inspect(invalid)}")

    if Keyword.get(opts, :help, false) do
      Mix.shell().info(@usage)
    else
      run_command(opts, argv)
    end
  end

  defp run_command(_opts, ["fingerprint"]) do
    HostFingerprint.snapshot()
    |> Jason.encode!(pretty: true)
    |> Mix.shell().info()
  end

  defp run_command(_opts, ["public-key"]) do
    Mix.shell().info(License.compiled_public_key_pem())
  end

  defp run_command(opts, ["sign"]) do
    fingerprints = Keyword.get_values(opts, :fingerprint)
    private_key_path = Keyword.get(opts, :private_key)

    if fingerprints == [], do: Mix.raise("sign requires at least one --fingerprint")
    if is_nil(private_key_path), do: Mix.raise("sign requires --private-key")

    private_key =
      case License.load_private_key(private_key_path) do
        {:ok, private_key} -> private_key
        {:error, reason} -> Mix.raise("Cannot load private key: #{inspect(reason)}")
      end

    warn_if_key_mismatch(private_key)

    payload =
      %{
        "schema" => Keyword.get(opts, :schema) || "sesame-dvr-license-v2",
        "licenseId" => Keyword.get(opts, :license_id) || default_license_id(),
        "serverName" => Keyword.get(opts, :server_name) || "Sesame DVR server",
        "fingerprints" => fingerprints,
        "issuedAt" => now_iso()
      }
      |> put_optional("customerId", Keyword.get(opts, :customer_id))
      |> put_optional("keyId", Keyword.get(opts, :key_id))
      |> put_optional_list("features", Keyword.get_values(opts, :feature))
      |> put_optional_map("limits", limits_payload(opts))
      |> put_optional_map("artifact", artifact_constraints_payload(opts))
      |> put_optional("expiresAt", Keyword.get(opts, :expires_at))
      |> put_optional("notBefore", Keyword.get(opts, :not_before))

    document = License.build_document(payload, private_key)
    json = Jason.encode!(document, pretty: true) <> "\n"

    case Keyword.get(opts, :out) do
      nil ->
        Mix.shell().info(json)

      path ->
        File.write!(path, json)
        Mix.shell().info("Wrote #{path}")
    end
  end

  defp run_command(opts, ["verify"]) do
    path = Keyword.get(opts, :path) || License.license_path()
    fingerprint = Keyword.get(opts, :fingerprint)

    verify_opts =
      []
      |> maybe_put(:fingerprint, fingerprint)
      |> maybe_put(
        :version_info,
        if(Keyword.get(opts, :ignore_artifact_constraints, false), do: :skip)
      )

    case License.verify_file(path, verify_opts) do
      {:ok, %{payload: payload, fingerprint: verified_fingerprint}} ->
        Mix.shell().info(
          Jason.encode!(
            %{
              "ok" => true,
              "fingerprint" => verified_fingerprint,
              "licenseId" => Map.get(payload, "licenseId"),
              "customerId" => Map.get(payload, "customerId"),
              "serverName" => Map.get(payload, "serverName"),
              "expiresAt" => Map.get(payload, "expiresAt"),
              "keyId" => Map.get(payload, "keyId"),
              "artifact" => Map.get(payload, "artifact")
            },
            pretty: true
          )
        )

      {:error, reason} ->
        Mix.raise("License verification failed: #{License.format_error(reason)}")
    end
  end

  defp run_command(_opts, _argv) do
    Mix.raise(@usage)
  end

  defp warn_if_key_mismatch(private_key) do
    with {:ok, public_key} <- License.public_key(),
         derived when not is_nil(derived) <- License.public_key_from_private(private_key),
         false <- derived == public_key do
      Mix.shell().error(
        "Warning: private key does not match the public key compiled into this build"
      )
    end
  end

  defp put_optional(map, _key, nil), do: map
  defp put_optional(map, _key, ""), do: map
  defp put_optional(map, key, value), do: Map.put(map, key, value)

  defp put_optional_list(map, _key, []), do: map
  defp put_optional_list(map, key, values), do: Map.put(map, key, Enum.uniq(values))

  defp put_optional_map(map, _key, value) when value == %{}, do: map
  defp put_optional_map(map, key, value), do: Map.put(map, key, value)

  defp maybe_put(opts, _key, nil), do: opts
  defp maybe_put(opts, key, value), do: Keyword.put(opts, key, value)

  defp limits_payload(opts) do
    opts
    |> Keyword.get_values(:limit)
    |> Enum.reduce(%{}, fn spec, acc ->
      case String.split(spec, "=", parts: 2) do
        [key, value] when key != "" ->
          Map.put(acc, key, parse_limit_value(value))

        _other ->
          Mix.raise("--limit must be KEY=VALUE")
      end
    end)
  end

  defp parse_limit_value(value) do
    trimmed = String.trim(value)
    downcased = String.downcase(trimmed)

    cond do
      downcased in ["true", "yes", "on"] -> true
      downcased in ["false", "no", "off"] -> false
      match?({_int, ""}, Integer.parse(trimmed)) -> elem(Integer.parse(trimmed), 0)
      true -> trimmed
    end
  end

  defp artifact_constraints_payload(opts) do
    target =
      %{}
      |> put_optional("os", Keyword.get(opts, :target_os))
      |> put_optional("arch", Keyword.get(opts, :target_arch))

    %{}
    |> put_optional_list("channels", Keyword.get_values(opts, :channel))
    |> put_optional_list("buildIds", Keyword.get_values(opts, :build_id))
    |> put_optional_list("commitShas", Keyword.get_values(opts, :commit_sha))
    |> put_optional("protected", protected_constraint(opts))
    |> put_optional_map("target", target)
  end

  defp protected_constraint(opts) do
    case Keyword.get(opts, :protected) do
      nil ->
        nil

      value ->
        case value |> String.trim() |> String.downcase() do
          "1" -> true
          "true" -> true
          "yes" -> true
          "on" -> true
          "0" -> false
          "false" -> false
          "no" -> false
          "off" -> false
          _other -> Mix.raise("--protected must be true or false")
        end
    end
  end

  defp default_license_id do
    "lic-" <> (:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower))
  end

  defp now_iso do
    DateTime.utc_now()
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end
end
