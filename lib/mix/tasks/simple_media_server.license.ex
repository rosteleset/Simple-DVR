defmodule Mix.Tasks.SimpleMediaServer.License do
  @moduledoc """
  Generates host fingerprints and signs or verifies Sesame DVR host licenses.
  """

  use Mix.Task

  alias SimpleMediaServer.HostFingerprint
  alias SimpleMediaServer.License

  @shortdoc "Manage Sesame DVR host-bound licenses"

  @usage """
  Usage:
    mix simple_media_server.license fingerprint
    mix simple_media_server.license public-key
    mix simple_media_server.license sign --fingerprint FP --private-key private.pem --server-name NAME --out license.json
    mix simple_media_server.license verify --path license.json [--fingerprint FP]

  Options:
    --fingerprint FP     Host fingerprint allowed by the license; can be repeated
    --private-key PATH   RSA private key PEM used for signing
    --server-name NAME   Human-readable server name stored in the payload
    --license-id ID      Optional license id
    --expires-at ISO     Optional ISO-8601 expiration time
    --not-before ISO     Optional ISO-8601 activation time
    --out PATH           Write generated license JSON to PATH
    --path PATH          License path for verify; defaults to SESAME_DVR_LICENSE_PATH or /var/lib/sesame-dvr/license.json
  """

  @switches [
    help: :boolean,
    fingerprint: :keep,
    private_key: :string,
    server_name: :string,
    license_id: :string,
    expires_at: :string,
    not_before: :string,
    out: :string,
    path: :string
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
        "schema" => "simple-dvr-license-v1",
        "licenseId" => Keyword.get(opts, :license_id) || default_license_id(),
        "serverName" => Keyword.get(opts, :server_name) || "Sesame DVR server",
        "fingerprints" => fingerprints,
        "issuedAt" => now_iso()
      }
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
    verify_opts = if fingerprint, do: [fingerprint: fingerprint], else: []

    case License.verify_file(path, verify_opts) do
      {:ok, %{payload: payload, fingerprint: verified_fingerprint}} ->
        Mix.shell().info(
          Jason.encode!(
            %{
              "ok" => true,
              "fingerprint" => verified_fingerprint,
              "licenseId" => Map.get(payload, "licenseId"),
              "serverName" => Map.get(payload, "serverName"),
              "expiresAt" => Map.get(payload, "expiresAt")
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

  defp default_license_id do
    "lic-" <> (:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower))
  end

  defp now_iso do
    DateTime.utc_now()
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end
end
