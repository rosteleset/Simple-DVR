defmodule SesameDvr.Web.ArchiveStorageMapControllerTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias SesameDvr.Web.Router

  test "serves archive storage map status and starts a manual refresh" do
    status_conn = conn(:get, "/api/system/archive-storage-map") |> Router.call([])
    assert status_conn.status == 200

    assert %{
             "archiveStorageMap" => %{
               "source" => "camera_index_hours",
               "hours" => hours,
               "volumes" => volumes
             }
           } = Jason.decode!(status_conn.resp_body)

    assert is_list(hours)
    assert is_list(volumes)

    refresh_conn = conn(:post, "/api/system/archive-storage-map/refresh") |> Router.call([])
    assert refresh_conn.status == 202

    assert %{
             "archiveStorageMap" => %{
               "source" => "camera_index_hours",
               "status" => status
             }
           } = Jason.decode!(refresh_conn.resp_body)

    assert status in ["running", "ready", "failed", "unavailable"]
  end
end
