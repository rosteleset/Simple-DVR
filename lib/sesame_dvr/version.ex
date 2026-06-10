defmodule SesameDvr.Version do
  @moduledoc false

  alias SesameDvr.Storage.RawFileIO

  @version_file "server-version.json"

  def info do
    case file_info() do
      {:ok, info} ->
        require_protected_info!(info)

      {:error, reason} ->
        if version_info_required?() do
          raise "Sesame DVR version info is required: #{format_file_info_error(reason)}"
        else
          git_info() || fallback_info()
        end
    end
  end

  def protected? do
    protected?(info())
  end

  def protected?(%{protected: true}), do: true
  def protected?(_info), do: false

  def version_info_path do
    env_path("SESAME_DVR_VERSION_INFO_PATH") ||
      Application.get_env(:sesame_dvr, :version_info_path) ||
      priv_version_info_path()
  end

  defp file_info do
    path = version_info_path()

    with path when is_binary(path) <- path,
         {:ok, raw} <- RawFileIO.read(path),
         {:ok, decoded} <- Jason.decode(raw),
         true <- is_map(decoded) do
      {:ok, normalize(decoded, "file")}
    else
      {:error, %Jason.DecodeError{} = error} ->
        {:error, {:invalid_json, path, error}}

      {:error, reason} ->
        {:error, {:read_failed, path, reason}}

      false ->
        {:error, {:invalid_document, path}}

      _other ->
        {:error, {:missing, path}}
    end
  end

  defp require_protected_info!(info) do
    if protected_runtime_expected?() and not protected?(info) do
      raise "Sesame DVR protected runtime requires protected version info at #{version_info_path()}"
    end

    info
  end

  defp version_info_required? do
    protected_runtime_expected?() ||
      env_bool("SESAME_DVR_VERSION_INFO_REQUIRED") ||
      Application.get_env(:sesame_dvr, :version_info_required, false) == true
  end

  defp protected_runtime_expected? do
    env_bool("SESAME_DVR_PROTECTED_RUNTIME") ||
      Application.get_env(:sesame_dvr, :protected_runtime, false) == true
  end

  defp git_info do
    with commit_sha when is_binary(commit_sha) and commit_sha != "" <- git(["rev-parse", "HEAD"]) do
      commit_short = git(["rev-parse", "--short=12", "HEAD"]) || String.slice(commit_sha, 0, 12)

      %{
        appVersion: app_version(),
        commit: commit_short,
        commitSha: commit_sha,
        commitDate: git(["show", "-s", "--format=%cI", "HEAD"]),
        branch: git(["rev-parse", "--abbrev-ref", "HEAD"]),
        dirty: git_dirty?(),
        buildId: nil,
        channel: nil,
        protected: nil,
        target: nil,
        runtime: nil,
        anchor: nil,
        licensePublicKeyId: nil,
        licensePublicKeyVersion: nil,
        licensePublicKeySha256: nil,
        generatedAt: nil,
        source: "git"
      }
    else
      _other -> nil
    end
  end

  defp fallback_info do
    %{
      appVersion: app_version(),
      commit: nil,
      commitSha: nil,
      commitDate: nil,
      branch: nil,
      dirty: nil,
      buildId: nil,
      channel: nil,
      protected: nil,
      target: nil,
      runtime: nil,
      anchor: nil,
      licensePublicKeyId: nil,
      licensePublicKeyVersion: nil,
      licensePublicKeySha256: nil,
      generatedAt: nil,
      source: "fallback"
    }
  end

  defp normalize(info, source) do
    %{
      appVersion: string_value(info, "appVersion") || app_version(),
      commit: string_value(info, "commit"),
      commitSha: string_value(info, "commitSha"),
      commitDate: string_value(info, "commitDate"),
      branch: string_value(info, "branch"),
      dirty: boolean_value(info, "dirty"),
      buildId: string_value(info, "buildId"),
      channel: string_value(info, "channel"),
      protected: boolean_value(info, "protected"),
      target: target_value(info),
      runtime: runtime_value(info),
      anchor: anchor_value(info),
      licensePublicKeyId: string_value(info, "licensePublicKeyId"),
      licensePublicKeyVersion: string_value(info, "licensePublicKeyVersion"),
      licensePublicKeySha256: string_value(info, "licensePublicKeySha256"),
      generatedAt: string_value(info, "generatedAt"),
      source: source
    }
  end

  defp app_version do
    case Application.spec(:sesame_dvr, :vsn) do
      nil -> nil
      version -> List.to_string(version)
    end
  end

  defp priv_version_info_path do
    case :code.priv_dir(:sesame_dvr) do
      path when is_list(path) -> Path.join(List.to_string(path), @version_file)
      {:error, _reason} -> Path.expand(Path.join(["priv", @version_file]))
    end
  end

  defp env_path(name) do
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> value
    end
  end

  defp env_bool(name) do
    case System.get_env(name) do
      value when value in ["1", "true", "TRUE", "yes", "YES", "on", "ON"] -> true
      _other -> false
    end
  end

  defp format_file_info_error({:read_failed, path, :enoent}), do: "#{path} does not exist"
  defp format_file_info_error({:read_failed, path, reason}), do: "#{path} read failed: #{reason}"
  defp format_file_info_error({:invalid_json, path, _error}), do: "#{path} is not valid JSON"
  defp format_file_info_error({:invalid_document, path}), do: "#{path} must contain a JSON object"
  defp format_file_info_error({:missing, path}), do: "#{path} is missing"
  defp format_file_info_error(reason), do: inspect(reason)

  defp git(args) do
    case System.find_executable("git") do
      nil ->
        nil

      git ->
        case System.cmd(git, args, cd: File.cwd!(), stderr_to_stdout: true) do
          {output, 0} -> output |> String.trim() |> blank_to_nil()
          {_output, _status} -> nil
        end
    end
  end

  defp git_dirty? do
    tracked_dirty? =
      git_status(["diff", "--quiet", "--ignore-submodules", "--"]) != 0 ||
        git_status(["diff", "--cached", "--quiet", "--ignore-submodules", "--"]) != 0

    untracked_dirty? =
      case git(["ls-files", "--others", "--exclude-standard"]) do
        nil -> false
        "" -> false
        _files -> true
      end

    tracked_dirty? || untracked_dirty?
  end

  defp git_status(args) do
    case System.find_executable("git") do
      nil ->
        1

      git ->
        {_output, status} = System.cmd(git, args, cd: File.cwd!(), stderr_to_stdout: true)
        status
    end
  end

  defp string_value(info, key) do
    case map_value(info, key) do
      value when is_binary(value) -> blank_to_nil(value)
      _other -> nil
    end
  end

  defp boolean_value(info, key) do
    case map_value(info, key) do
      value when is_boolean(value) -> value
      _other -> nil
    end
  end

  defp target_value(info) do
    case map_value(info, "target") do
      %{} = target ->
        normalized = %{
          os: string_value(target, "os"),
          arch: string_value(target, "arch"),
          distribution: string_value(target, "distribution"),
          otp: string_value(target, "otp"),
          erts: string_value(target, "erts"),
          includeErts: boolean_value(target, "includeErts")
        }

        empty_map_to_nil(normalized)

      _other ->
        nil
    end
  end

  defp runtime_value(info) do
    case map_value(info, "runtime") do
      %{} = runtime ->
        normalized = %{
          nifName: string_value(runtime, "nifName"),
          nifSha256: string_value(runtime, "nifSha256"),
          nifTarget: string_value(runtime, "nifTarget"),
          nifAbi: string_value(runtime, "nifAbi")
        }

        empty_map_to_nil(normalized)

      _other ->
        nil
    end
  end

  defp anchor_value(info) do
    case map_value(info, "anchor") do
      %{} = anchor ->
        normalized = %{
          required: boolean_value(anchor, "required"),
          requiredId: string_value(anchor, "requiredId"),
          requiredAbi: string_value(anchor, "requiredAbi"),
          minVersion: string_value(anchor, "minVersion"),
          maxVersion: string_value(anchor, "maxVersion")
        }

        empty_map_to_nil(normalized)

      _other ->
        nil
    end
  end

  defp empty_map_to_nil(map) do
    if Enum.all?(map, fn {_key, value} -> is_nil(value) end), do: nil, else: map
  end

  defp map_value(info, key) do
    if Map.has_key?(info, key) do
      Map.get(info, key)
    else
      Map.get(info, Macro.underscore(key))
    end
  end

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value
end
