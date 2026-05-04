defmodule SimpleMediaServer.Version do
  @moduledoc false

  @version_file "server-version.json"

  def info do
    file_info() || git_info() || fallback_info()
  end

  def version_info_path do
    env_path("SESAME_DVR_VERSION_INFO_PATH") ||
      env_path("SIMPLE_DVR_VERSION_INFO_PATH") ||
      env_path("SIMPLE_MEDIA_SERVER_VERSION_INFO_PATH") ||
      Application.get_env(:simple_media_server, :version_info_path) ||
      priv_version_info_path()
  end

  defp file_info do
    with path when is_binary(path) <- version_info_path(),
         {:ok, raw} <- File.read(path),
         {:ok, decoded} <- Jason.decode(raw),
         true <- is_map(decoded) do
      normalize(decoded, "file")
    else
      _other -> nil
    end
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
      generatedAt: string_value(info, "generatedAt"),
      source: source
    }
  end

  defp app_version do
    case Application.spec(:simple_media_server, :vsn) do
      nil -> nil
      version -> List.to_string(version)
    end
  end

  defp priv_version_info_path do
    case :code.priv_dir(:simple_media_server) do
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
