defmodule SesameDvr.Web.I18nController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.StaticAsset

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
    StaticAsset.send_no_cache(conn, "i18n", filename, content_type, :i18n_controller_asset)
  end
end
