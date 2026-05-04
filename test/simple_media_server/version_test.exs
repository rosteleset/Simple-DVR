defmodule SimpleMediaServer.VersionTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Version

  test "reads generated server version file" do
    path = Path.join(System.tmp_dir!(), "sms_version_#{System.unique_integer([:positive])}.json")
    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")

    File.write!(
      path,
      Jason.encode!(%{
        "commit" => "abcdef123456",
        "commitSha" => "abcdef1234567890",
        "commitDate" => "2026-04-30T12:34:56Z",
        "branch" => "elexir-membrane",
        "dirty" => false,
        "generatedAt" => "2026-04-30T12:35:00Z"
      })
    )

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)

    on_exit(fn ->
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      File.rm(path)
    end)

    assert %{
             commit: "abcdef123456",
             commitSha: "abcdef1234567890",
             commitDate: "2026-04-30T12:34:56Z",
             branch: "elexir-membrane",
             dirty: false,
             generatedAt: "2026-04-30T12:35:00Z",
             source: "file"
           } = Version.info()
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
