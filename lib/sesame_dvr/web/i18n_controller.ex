defmodule SesameDvr.Web.I18nController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Web.ControllerHelpers

  @json_assets MapSet.new(
                 ["index.json"] ++ Enum.map(Config.supported_interface_languages(), &"#{&1}.json")
               )

  def show(conn) do
    config = Store.get()

    ControllerHelpers.send_json(conn, 200, %{
      language: config.interface_language || "ru",
      languages: Config.supported_interface_languages()
    })
  end

  def asset(conn, filename) do
    cond do
      filename == "i18n.js" ->
        serve_file(conn, filename, "application/javascript")

      MapSet.member?(@json_assets, filename) ->
        serve_file(conn, filename, "application/json")

      true ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp serve_file(conn, filename, content_type) do
    path = Application.app_dir(:sesame_dvr, Path.join(["priv", "i18n", filename]))

    if RawFileIO.regular?(path) do
      conn
      |> put_resp_content_type(content_type)
      |> put_resp_header("cache-control", "no-cache")
      |> send_file(200, path)
    else
      send_resp(conn, 404, "Not found")
    end
  end
end
