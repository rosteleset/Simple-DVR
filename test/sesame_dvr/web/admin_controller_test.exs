defmodule SesameDvr.Web.AdminControllerTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias SesameDvr.Web.Router

  test "serves admin panel shell" do
    conn = conn(:get, "/admin") |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["text/html; charset=utf-8"]
    assert conn.resp_body =~ "SesameDVR"
    assert conn.resp_body =~ "Copyright Sesameware FZ-LLC 2026"
    assert conn.resp_body =~ "/admin/app.js"
    assert conn.resp_body =~ "/admin/timeline.js"
    assert conn.resp_body =~ "/admin/favicon.svg"
    assert conn.resp_body =~ "/admin/icons.svg#streams"
    assert conn.resp_body =~ "/admin/logo.svg"
    assert conn.resp_body =~ "/dashboard/app.js"
    assert conn.resp_body =~ "/dashboard/styles.css"
    assert conn.resp_body =~ ~s(id="admin-login-username")
    assert conn.resp_body =~ ~s(autocomplete="username" value="admin" readonly)
    assert conn.resp_body =~ ~s(id="admin-login-password" name="password")
    refute conn.resp_body =~ "Администрирование и мониторинг потоков"
    assert conn.resp_body =~ ~s(id="server-version")
    assert conn.resp_body =~ "Версия сервера"
    assert conn.resp_body =~ ~s(id="license-status-badge")
    assert conn.resp_body =~ ~s(id="license-status-details")
    assert conn.resp_body =~ ~s(id="license-renew-now")
    assert conn.resp_body =~ "Лицензия"
    assert conn.resp_body =~ ~s(id="update-banner")
    assert conn.resp_body =~ ~s(id="update-status-badge")
    assert conn.resp_body =~ ~s(id="update-check-now")
    assert conn.resp_body =~ ~s(id="update-hot-patch-start")
    assert conn.resp_body =~ ~s(id="update-start")
    assert conn.resp_body =~ "Обновления"
    assert conn.resp_body =~ "External WHEP base URL"
    assert conn.resp_body =~ "Auth backend URL"
    assert conn.resp_body =~ "WebRTC UDP port range"
    assert conn.resp_body =~ "Global config"
    assert conn.resp_body =~ ~s(data-i18n="interfaceLanguage")
    assert conn.resp_body =~ ~s(data-global-config-field="interfaceLanguage")
    assert conn.resp_body =~ ~s(data-global-config-field="ingestProducer")
    assert conn.resp_body =~ ~s(data-global-config-field="previewMp4CacheEnabled")
    assert conn.resp_body =~ ~s(data-global-config-field="previewJpegEnabled")
    refute conn.resp_body =~ ~s(data-global-config-field="previewEnabled")
    assert conn.resp_body =~ ~s(data-global-config-field="previewJpegScale")
    assert conn.resp_body =~ ~s(data-global-config-field="previewMaxConcurrency")
    assert conn.resp_body =~ ~s(data-global-config-field="onvifEventPullIntervalMs")
    assert conn.resp_body =~ ~s(data-global-config-field="segmentDuration")
    assert conn.resp_body =~ ~s(data-global-config-field="whepExternalBaseUrl")
    assert conn.resp_body =~ ~s(data-global-config-field="webrtcUdpPortRange")
    refute conn.resp_body =~ ~s(data-global-config-field="rtmpPushEnabled")
    refute conn.resp_body =~ ~s(data-global-config-field="srsStreamMonitorEnabled")
    refute conn.resp_body =~ "RTMP push URL"
    assert conn.resp_body =~ "/dashboard"
    assert conn.resp_body =~ ~s(data-page="main")
    assert conn.resp_body =~ ~s(data-page="dashboard")
    assert conn.resp_body =~ ~s(data-page="logs")
    assert conn.resp_body =~ ~s(data-page="clients")
    assert conn.resp_body =~ ~s(data-page="onvif")
    assert conn.resp_body =~ ~s(data-page="settings")
    assert conn.resp_body =~ ~s(id="refresh-orphan-archives")
    assert conn.resp_body =~ ~s(id="delete-orphan-archives")
    assert conn.resp_body =~ "Осиротевшие архивы"
    assert conn.resp_body =~ ~s(src="/i18n/i18n.js")
    assert conn.resp_body =~ ~s(<option value="hy">Հայերեն</option>)
    refute conn.resp_body =~ ~s(data-page="system")
    assert conn.resp_body =~ ~s(id="page-dashboard")
    assert conn.resp_body =~ ~s(id="page-settings")
    refute conn.resp_body =~ ~s(id="page-system")
    assert conn.resp_body =~ "Графики"
    assert conn.resp_body =~ "Текущее состояние"
    assert conn.resp_body =~ "network-history-chart"
    assert conn.resp_body =~ "cpu-history-chart"
    assert conn.resp_body =~ "memory-history-chart"
    assert conn.resp_body =~ "beam-history-chart"
    assert conn.resp_body =~ "disk-history-chart"
    assert conn.resp_body =~ "disk-flow-history-chart"
    assert conn.resp_body =~ "disk-io-throughput-history-chart"
    assert conn.resp_body =~ "disk-io-ops-history-chart"
    assert conn.resp_body =~ "disk-io-pressure-history-chart"
    assert conn.resp_body =~ "index-materialization-lag-history-chart"
    assert conn.resp_body =~ "stream-count-history-chart"
    assert conn.resp_body =~ "history-disk-legend"
    assert conn.resp_body =~ "history-dvr-memory-current"
    assert conn.resp_body =~ "is-dvr-memory"
    assert conn.resp_body =~ "is-nginx-memory"
    assert conn.resp_body =~ "BEAM RSS / native"
    assert conn.resp_body =~ "Ingest CPU"
    assert conn.resp_body =~ "ingest-pipeline-history-chart"
    assert conn.resp_body =~ "ingest-direct-history-chart"
    assert conn.resp_body =~ "disk-io-summary"
    assert conn.resp_body =~ "disk-io-lane-table"
    assert conn.resp_body =~ "is-beam-runtime"
    assert conn.resp_body =~ "is-beam-rss"
    assert conn.resp_body =~ "is-root-disk"
    assert conn.resp_body =~ "is-dvr-disk"
    assert conn.resp_body =~ "ingest-table"
    assert conn.resp_body =~ "beam-top-memory"
    assert conn.resp_body =~ "beam-state-sizes"
    assert conn.resp_body =~ ~s(aria-label="Новый поток")
    assert conn.resp_body =~ "Сводная статистика потоков"
    assert conn.resp_body =~ "Поиск по названию, имени или URL"
    assert conn.resp_body =~ "3d / 6h / 180m"
    assert conn.resp_body =~ "bulk-toolbar"
    assert conn.resp_body =~ "Все видимые"
    assert conn.resp_body =~ "enable-stream"
    assert conn.resp_body =~ "disable-stream"
    assert conn.resp_body =~ "stream-pagination-info"
    assert conn.resp_body =~ "На странице"
    assert conn.resp_body =~ ~s(id="stream-failover-panel" hidden)
    assert conn.resp_body =~ ~s(id="stream-sidebar-scroll-top")
    assert conn.resp_body =~ "К началу списка потоков"
    assert conn.resp_body =~ "API методы выбранного потока"
    assert conn.resp_body =~ ~s(data-tab="monitor">HLS)
    assert conn.resp_body =~ ~s(data-tab="webrtc">WebRTC)
    assert conn.resp_body =~ ~s(id="tab-webrtc")
    assert conn.resp_body =~ "Stream logs"
    assert conn.resp_body =~ "copy-logs"
    assert conn.resp_body =~ "clear-logs"
    assert conn.resp_body =~ "Sesame DVR лог"
    assert conn.resp_body =~ "event-logs"
    assert conn.resp_body =~ ~s(data-event-source-filter="dvr")
    assert conn.resp_body =~ ~s(data-event-source-filter="onvif")
    assert conn.resp_body =~ ~s(data-event-source-filter="fallback")
    assert conn.resp_body =~ "copy-events"
    assert conn.resp_body =~ "clear-events"
    assert conn.resp_body =~ "Ffprobe инфо"
    assert conn.resp_body =~ "Клиентские сессии"
    assert conn.resp_body =~ "refresh-sessions"
    assert conn.resp_body =~ "webrtc-sessions"
    assert conn.resp_body =~ "hls-sessions"
    assert conn.resp_body =~ "ONVIF устройства"
    assert conn.resp_body =~ "scan-onvif"
    assert conn.resp_body =~ "Обновить список"
    assert conn.resp_body =~ "без нового сканирования"
    assert conn.resp_body =~ "new-onvif-device"
    assert conn.resp_body =~ "back-onvif-list"
    assert conn.resp_body =~ "onvif-detail-title"
    assert conn.resp_body =~ ~s(data-onvif-detail-tab="events")
    assert conn.resp_body =~ ~s(data-onvif-detail-tab="edit")
    assert conn.resp_body =~ ~s(data-onvif-detail-tab="capabilities")
    refute conn.resp_body =~ "toggle-onvif-workspace"
    refute conn.resp_body =~ "Сборщики событий"
    refute conn.resp_body =~ ~s(id="onvif-collectors")
    assert conn.resp_body =~ "refresh-onvif-collectors"
    assert conn.resp_body =~ "stop-selected-onvif-collectors"
    assert conn.resp_body =~ "stop-all-onvif-collectors"
    refute conn.resp_body =~ "start-selected-onvif-collectors"
    refute conn.resp_body =~ "select-page-onvif-collectors"
    assert conn.resp_body =~ "onvif-filter"
    assert conn.resp_body =~ "check-onvif-capabilities"
    assert conn.resp_body =~ "subscribe-selected-onvif-events"
    assert conn.resp_body =~ "onvif-capabilities"
    refute conn.resp_body =~ "toggle-onvif-capabilities"
    assert conn.resp_body =~ "onvif-capability-workbench"
    assert conn.resp_body =~ "refresh-onvif-capabilities"
    refute conn.resp_body =~ "toggle-onvif-editor"
    refute conn.resp_body =~ "onvif-selected-summary"
    assert conn.resp_body =~ ~s(class="onvif-form")
    assert conn.resp_body =~ "onvif-events-list"
    assert conn.resp_body =~ "onvif-events-timeline"
    assert conn.resp_body =~ "onvif-events-pagination-info"
    assert conn.resp_body =~ "clear-onvif-events"
    assert conn.resp_body =~ "onvif-events-pull-interval-seconds"
    refute conn.resp_body =~ ~s(data-onvif-section="cameras")
    refute conn.resp_body =~ ~s(data-onvif-section="events")
    assert conn.resp_body =~ "subscribe-onvif-events"
    assert conn.resp_body =~ "open-stream-onvif"
    assert conn.resp_body =~ "select-page-onvif"
    assert conn.resp_body =~ "Название / URL"
    assert conn.resp_body =~ "onvif-devices"
    assert conn.resp_body =~ "onvif-pagination-info"
    refute conn.resp_body =~ "embed-link-block"
    refute conn.resp_body =~ "selected-embed-link"
    assert conn.resp_body =~ "embed-player"
    assert conn.resp_body =~ "reload-embed-player"
    refute conn.resp_body =~ "legacy-archive-controls"
    refute conn.resp_body =~ "timeline-zoom-in"
    assert conn.resp_body =~ "player-overlay"
    assert conn.resp_body =~ "overlay-play-live-webrtc"
    assert conn.resp_body =~ ">Старт<"
    assert conn.resp_body =~ "stream-auth-mode"
    assert conn.resp_body =~ "stream-auth-token"
    refute conn.resp_body =~ "stream-ingest-producer"
    refute conn.resp_body =~ "stream-ffmpeg-args-panel"
    assert conn.resp_body =~ "Ingest producer"
    assert conn.resp_body =~ "ffmpeg_nif"
    refute conn.resp_body =~ "auto-ffmpeg-args"
    refute conn.resp_body =~ "Авто по ffprobe"
    refute conn.resp_body =~ "ffmpeg-args-rules-form"
    refute conn.resp_body =~ "ffmpeg-args-rules-json"
    refute conn.resp_body =~ ~s(<option value="membrane">)
    refute conn.resp_body =~ "Membrane storage"
    refute conn.resp_body =~ removed_archive_mirror_label()
    refute conn.resp_body =~ removed_archive_mirror_key_prefix()
  end

  test "serves admin assets" do
    js_conn = conn(:get, "/admin/app.js") |> Router.call([])
    timeline_js_conn = conn(:get, "/admin/timeline.js") |> Router.call([])
    dashboard_js_conn = conn(:get, "/dashboard/app.js") |> Router.call([])
    i18n_js_conn = conn(:get, "/i18n/i18n.js") |> Router.call([])
    i18n_index_conn = conn(:get, "/i18n/index.json") |> Router.call([])
    i18n_en_conn = conn(:get, "/i18n/en.json") |> Router.call([])
    i18n_hy_conn = conn(:get, "/i18n/hy.json") |> Router.call([])
    css_conn = conn(:get, "/admin/styles.css") |> Router.call([])
    logo_conn = conn(:get, "/admin/logo.svg") |> Router.call([])
    icons_conn = conn(:get, "/admin/icons.svg") |> Router.call([])
    favicon_conn = conn(:get, "/admin/favicon.svg") |> Router.call([])
    status_icon_conn = conn(:get, "/admin/status-icons/tile/total-streams.svg") |> Router.call([])

    assert js_conn.status == 200
    assert timeline_js_conn.status == 200
    assert dashboard_js_conn.status == 200
    assert i18n_js_conn.status == 200
    assert i18n_index_conn.status == 200
    assert i18n_en_conn.status == 200
    assert i18n_hy_conn.status == 200
    assert logo_conn.status == 200
    assert icons_conn.status == 200
    assert favicon_conn.status == 200
    assert status_icon_conn.status == 200
    assert get_resp_header(js_conn, "content-type") == ["application/javascript; charset=utf-8"]

    assert get_resp_header(timeline_js_conn, "content-type") == [
             "application/javascript; charset=utf-8"
           ]

    assert get_resp_header(dashboard_js_conn, "content-type") == [
             "application/javascript; charset=utf-8"
           ]

    assert get_resp_header(i18n_js_conn, "content-type") == [
             "application/javascript; charset=utf-8"
           ]

    assert get_resp_header(i18n_index_conn, "content-type") == [
             "application/json; charset=utf-8"
           ]

    assert get_resp_header(i18n_en_conn, "content-type") == ["application/json; charset=utf-8"]
    assert get_resp_header(i18n_hy_conn, "content-type") == ["application/json; charset=utf-8"]

    assert get_resp_header(logo_conn, "content-type") == ["image/svg+xml; charset=utf-8"]
    assert get_resp_header(icons_conn, "content-type") == ["image/svg+xml; charset=utf-8"]
    assert get_resp_header(favicon_conn, "content-type") == ["image/svg+xml; charset=utf-8"]
    assert get_resp_header(status_icon_conn, "content-type") == ["image/svg+xml; charset=utf-8"]
    assert logo_conn.resp_body =~ "<svg"
    assert icons_conn.resp_body =~ ~s(id="streams")
    assert favicon_conn.resp_body =~ "<svg"
    assert status_icon_conn.resp_body =~ "Всего"
    assert dashboard_js_conn.resp_body =~ "/api/system/ingest_profile"
    assert dashboard_js_conn.resp_body =~ "cpu=cached"
    assert dashboard_js_conn.resp_body =~ "noOsProcesses=true"
    assert dashboard_js_conn.resp_body =~ "/api/system/history"
    assert dashboard_js_conn.resp_body =~ "renderIngestProfile"
    assert dashboard_js_conn.resp_body =~ "historyIngestPipelineSeries"
    assert dashboard_js_conn.resp_body =~ "historyDiskIoThroughputSeries"
    assert dashboard_js_conn.resp_body =~ "historyDiskIoOpsSeries"
    assert dashboard_js_conn.resp_body =~ "historyDiskIoPressureSeries"
    assert dashboard_js_conn.resp_body =~ "ingestAvgPacketProcessMsPerSecond"
    assert dashboard_js_conn.resp_body =~ "diskIoArchiveWriteBytesPerSecond"
    assert dashboard_js_conn.resp_body =~ "renderHistory"
    assert dashboard_js_conn.resp_body =~ "drawTimeChart"
    assert dashboard_js_conn.resp_body =~ "chartPadding"
    assert dashboard_js_conn.resp_body =~ "drawChartHover"
    assert dashboard_js_conn.resp_body =~ "formatChartTooltipValue"
    assert dashboard_js_conn.resp_body =~ "switchDashboardMode"
    assert dashboard_js_conn.resp_body =~ "setHistoryRange"
    assert dashboard_js_conn.resp_body =~ "orphanArchiveDiskRow"
    assert dashboard_js_conn.resp_body =~ "archiveOrphans"
    assert i18n_js_conn.resp_body =~ "SesameI18n"
    assert i18n_js_conn.resp_body =~ "element.getAttribute(attr) !== next"
    assert i18n_index_conn.resp_body =~ ~s("en")
    assert i18n_index_conn.resp_body =~ ~s("hy")
    assert i18n_en_conn.resp_body =~ ~s("streams": "Streams")
    assert i18n_hy_conn.resp_body =~ ~s("nativeName": "Հայերեն")
    assert timeline_js_conn.resp_body =~ "renderIntervalTimeline"
    assert timeline_js_conn.resp_body =~ "intervalBounds"
    assert timeline_js_conn.resp_body =~ "onSelectionChange"
    assert timeline_js_conn.resp_body =~ "data-timeline-window"
    assert timeline_js_conn.resp_body =~ "interval-timeline-selection"
    assert js_conn.resp_body =~ "api/streams"
    refute js_conn.resp_body =~ "sesame-dvr-whep-base"
    assert js_conn.resp_body =~ "applyQueryToken"
    assert js_conn.resp_body =~ "initialRoute"
    assert js_conn.resp_body =~ "updateAdminRoute"
    assert js_conn.resp_body =~ "query.get(\"stream\")"
    assert js_conn.resp_body =~ "url.searchParams.set(\"stream\""
    assert js_conn.resp_body =~ "archiveSelectionStream"
    assert js_conn.resp_body =~ "filteredStreams"
    assert js_conn.resp_body =~ "apiGroups"
    assert js_conn.resp_body =~ "copyToClipboard"
    assert js_conn.resp_body =~ ~s|els.name.getAttribute("title") !== title|
    assert js_conn.resp_body =~ "loadOrphanArchiveStatus"
    assert js_conn.resp_body =~ "refreshOrphanArchives"
    assert js_conn.resp_body =~ "/api/system/orphan-archives/scan"
    assert js_conn.resp_body =~ "/api/system/orphan-archives"
    assert js_conn.resp_body =~ "embedUrl"
    assert js_conn.resp_body =~ "renderEmbedPlayer"
    assert js_conn.resp_body =~ "Embed player"
    assert js_conn.resp_body =~ "/embed.html?dvr=true&autoplay=false"
    refute js_conn.resp_body =~ "renderEmbedLink"
    assert js_conn.resp_body =~ "/logs?limit=300"
    assert js_conn.resp_body =~ "/api/logs?limit=500"
    assert js_conn.resp_body =~ "renderLogs"
    assert js_conn.resp_body =~ "renderEvents"
    assert js_conn.resp_body =~ "eventIsFallbackEntry"
    assert js_conn.resp_body =~ "updateStreamSidebarScrollTop"
    assert js_conn.resp_body =~ "scrollStreamsSidebarTop"
    assert js_conn.resp_body =~ "eventMessageText"
    assert js_conn.resp_body =~ "copyLogEntries"
    assert js_conn.resp_body =~ "clearLogs"
    assert js_conn.resp_body =~ "clearEvents"
    refute js_conn.resp_body =~ "formatTimelineLabel"
    refute js_conn.resp_body =~ "updateTimelineSelection"
    refute js_conn.resp_body =~ "scheduleFieldValuesFromSelection"
    refute js_conn.resp_body =~ "timelineGaps"
    assert js_conn.resp_body =~ "loadEvents"
    assert js_conn.resp_body =~ "/ffprobe"
    assert js_conn.resp_body =~ "loadFfprobe"
    assert js_conn.resp_body =~ "renderFfprobe"
    assert js_conn.resp_body =~ "/api/sessions"
    assert js_conn.resp_body =~ "webrtcSessionRow"
    assert js_conn.resp_body =~ "/api/onvif/devices"
    assert js_conn.resp_body =~ "loadOnvifDevices"
    assert js_conn.resp_body =~ "scanOnvifDevices"
    assert js_conn.resp_body =~ "setOnvifScanning"
    assert js_conn.resp_body =~ "Сканирование ONVIF идёт"
    assert js_conn.resp_body =~ "checkSelectedOnvifCapabilities"
    assert js_conn.resp_body =~ "subscribeOnvifEvents"
    assert js_conn.resp_body =~ "loadOnvifEventCollectors"
    assert js_conn.resp_body =~ "bulkOnvifEventCollectors"
    assert js_conn.resp_body =~ "subscribeSelectedOnvifEvents"
    assert js_conn.resp_body =~ "stopSelectedOnvifCollectors"
    assert js_conn.resp_body =~ "openOnvifDetail"
    assert js_conn.resp_body =~ "showOnvifList"
    assert js_conn.resp_body =~ "switchOnvifDetailTab"
    assert js_conn.resp_body =~ "renderOnvifDetailHeader"
    refute js_conn.resp_body =~ "toggleOnvifCapabilities"
    assert js_conn.resp_body =~ "handleOnvifDetailWorkspaceClick"
    assert js_conn.resp_body =~ "openSelectedStreamOnvif"
    assert js_conn.resp_body =~ "licenseFeatureEnabled(\"onvif\")"
    assert js_conn.resp_body =~ "licenseFeatureEnabled(\"dvr_failover\")"
    assert js_conn.resp_body =~ "function failoverLicensed()"
    assert js_conn.resp_body =~ "ONVIF is disabled by license"
    assert js_conn.resp_body =~ "openStreamFromOnvif"
    assert js_conn.resp_body =~ "/api/onvif/events/subscriptions"
    assert js_conn.resp_body =~ "/api/onvif/events/subscriptions/bulk"
    assert js_conn.resp_body =~ "/events/subscribe"
    assert js_conn.resp_body =~ "clearOnvifEvents"
    assert js_conn.resp_body =~ "renderOnvifEventTimeline"
    assert js_conn.resp_body =~ "onvifTimelineSelectionStart"
    assert js_conn.resp_body =~ "onvifEventsFilterBounds"
    assert js_conn.resp_body =~ "const unixMs = timestampMs(event.unixMs);"
    assert js_conn.resp_body =~ "Number.isFinite(unixMs)"
    assert js_conn.resp_body =~ "timeline: \"true\""
    assert js_conn.resp_body =~ "query.set(\"from\""
    assert js_conn.resp_body =~ "recording_status.json"
    assert js_conn.resp_body =~ "setOnvifEventsPage"
    assert js_conn.resp_body =~ "handleOnvifCapabilityClick"
    refute js_conn.resp_body =~ "toggleOnvifEditor"
    assert js_conn.resp_body =~ "renderOnvifEditorState"
    assert js_conn.resp_body =~ "onvifDeviceLabel"
    assert js_conn.resp_body =~ "eventsPullIntervalMs"
    assert js_conn.resp_body =~ "onvifEventPullIntervalMs"
    assert js_conn.resp_body =~ "droppedRepeats"
    assert js_conn.resp_body =~ "/api/onvif/devices/capabilities/check"
    assert js_conn.resp_body =~ "renderOnvifPagination"
    assert js_conn.resp_body =~ "Глобальный лог Sesame DVR"
    assert js_conn.resp_body =~ "/api/config"
    assert js_conn.resp_body =~ "/api/system/version"
    assert js_conn.resp_body =~ "/api/system/license"
    assert js_conn.resp_body =~ "/api/system/license/renew"
    assert js_conn.resp_body =~ "/api/system/update/status"
    assert js_conn.resp_body =~ "/api/system/update/check"
    assert js_conn.resp_body =~ "/api/system/update/start"
    assert js_conn.resp_body =~ "/api/system/update/hot-patch/start"
    assert js_conn.resp_body =~ "loadServerConfig"
    assert js_conn.resp_body =~ "loadServerVersion"
    assert js_conn.resp_body =~ "loadLicenseStatus"
    assert js_conn.resp_body =~ "renewLicenseNow"
    assert js_conn.resp_body =~ "loadUpdateStatus"
    assert js_conn.resp_body =~ "startUpdateNow"
    assert js_conn.resp_body =~ "startHotPatchNow"
    assert js_conn.resp_body =~ "UPDATE_BANNER_DISMISSED_KEY"
    refute js_conn.resp_body =~ "updateFfmpegArgsVisibility"
    assert js_conn.resp_body =~ "GLOBAL_CONFIG_FIELD_TYPES"
    assert js_conn.resp_body =~ "whepExternalBaseUrl"
    assert js_conn.resp_body =~ "webrtcUdpPortRange"
    assert js_conn.resp_body =~ "serverConfigPayload"
    assert js_conn.resp_body =~ "globalConfigFields"
    assert js_conn.resp_body =~ "previewJpegLatestUrl"
    assert js_conn.resp_body =~ "previewJpegAtUrl"
    assert js_conn.resp_body =~ "Latest JPG preview"
    assert js_conn.resp_body =~ "Archive start JPG preview"
    assert js_conn.resp_body =~ "/preview.jpg"
    assert js_conn.resp_body =~ "-preview.jpg"
    assert js_conn.resp_body =~ "loadSessions"
    assert js_conn.resp_body =~ "renderSessions"
    assert js_conn.resp_body =~ "ffprobeSummary"
    assert js_conn.resp_body =~ "streamTags"
    assert js_conn.resp_body =~ "webrtcTagSpec"
    assert js_conn.resp_body =~ "WebRTC ready"
    assert js_conn.resp_body =~ "ADMIN_REFRESH_MS = 10000"
    assert js_conn.resp_body =~ "/api/streams/bulk"
    assert js_conn.resp_body =~ "bulkAction"
    assert js_conn.resp_body =~ "HLS_BUFFER_CONFIG"
    assert js_conn.resp_body =~ "liveBackBufferLength"
    assert js_conn.resp_body =~ "releasePlayerMedia"
    assert js_conn.resp_body =~ "renderStreamSummary"
    assert js_conn.resp_body =~ "streamStats"
    assert js_conn.resp_body =~ "summaryFilter"
    assert js_conn.resp_body =~ "archiveStatus"
    assert js_conn.resp_body =~ "runtimeDesired"
    assert js_conn.resp_body =~ "runtimeOverride"
    assert js_conn.resp_body =~ "ffmpegUptimeSeconds"
    assert js_conn.resp_body =~ "effectiveIngestProducer"
    assert js_conn.resp_body =~ "producerTagSpec"
    refute js_conn.resp_body =~ "producer-membrane"
    refute js_conn.resp_body =~ removed_archive_mirror_label()
    refute js_conn.resp_body =~ removed_archive_mirror_key_prefix()
    assert js_conn.resp_body =~ "producer-ffmpeg-nif"
    refute js_conn.resp_body =~ "producer-ffmpeg\""
    assert js_conn.resp_body =~ "formatDurationSeconds"
    assert js_conn.resp_body =~ "livePlaybackAvailable"
    assert js_conn.resp_body =~ "archive-writing"
    assert js_conn.resp_body =~ "archive-not-writing"
    assert js_conn.resp_body =~ "archiveNotWriting"
    assert js_conn.resp_body =~ "ffmpeg-running"
    assert js_conn.resp_body =~ "ffmpegRunning"
    assert js_conn.resp_body =~ "ffmpeg-failed"
    assert js_conn.resp_body =~ "handleStreamSummaryClick"
    assert js_conn.resp_body =~ "matchesSummaryFilter"
    assert js_conn.resp_body =~ "pageStreams"
    assert js_conn.resp_body =~ "renderStreamPagination"
    assert js_conn.resp_body =~ "STREAM_PAGE_SIZE_OPTIONS"
    assert js_conn.resp_body =~ "archiveEnabled"
    assert js_conn.resp_body =~ "payload.retentionDays = retention"
    refute js_conn.resp_body =~ "srsStreamName"
    refute js_conn.resp_body =~ "whepStreamName"
    refute js_conn.resp_body =~ "rtmpPushUrl"
    assert js_conn.resp_body =~ "streamsSignature"
    assert js_conn.resp_body =~ "rangesSignature"
    refute js_conn.resp_body =~ "zoomTimeline"
    refute js_conn.resp_body =~ "panTimeline"
    assert js_conn.resp_body =~ "authMode"
    assert js_conn.resp_body =~ "withPlaybackAuth"
    assert js_conn.resp_body =~ "resetPlayerState"
    assert js_conn.resp_body =~ "setPlayerActive"
    assert js_conn.resp_body =~ "overlayPlayLiveWebrtc"
    assert js_conn.resp_body =~ "renderApiLinksIfOpen"
    assert js_conn.resp_body =~ "/enable"
    assert js_conn.resp_body =~ "/disable"
    assert js_conn.resp_body =~ "handleStreamListClick"
    assert js_conn.resp_body =~ "document.hidden"
    refute js_conn.resp_body =~ "renderSrsPills"
    refute js_conn.resp_body =~ "formatKbps"
    refute js_conn.resp_body =~ "srsActive"
    refute js_conn.resp_body =~ "srsViewerClients"
    assert js_conn.resp_body =~ "activePage"
    assert js_conn.resp_body =~ "switchPage"
    assert js_conn.resp_body =~ "initialRoute"
    refute js_conn.resp_body =~ "applyRecommendedFfmpegArgs"
    refute js_conn.resp_body =~ "/api/ffmpeg-args-rules"
    refute js_conn.resp_body =~ "/ffmpeg-args/recommendation"

    assert css_conn.status == 200
    assert get_resp_header(css_conn, "content-type") == ["text/css; charset=utf-8"]
    refute css_conn.resp_body =~ ".timeline-controls"
    refute css_conn.resp_body =~ ".timeline-tick"
    refute css_conn.resp_body =~ ".gap-bar"
    assert css_conn.resp_body =~ ".player-shell"
    assert css_conn.resp_body =~ ".player-overlay"
    assert css_conn.resp_body =~ ".api-row"
    assert css_conn.resp_body =~ ".ffmpeg-logs"
    assert css_conn.resp_body =~ ".event-logs"
    assert css_conn.resp_body =~ ".log-source-filters"
    assert css_conn.resp_body =~ "text-overflow: ellipsis"
    assert css_conn.resp_body =~ ".ffprobe-info"
    assert css_conn.resp_body =~ ".ffprobe-streams"
    assert css_conn.resp_body =~ ".session-table"
    assert css_conn.resp_body =~ ".session-columns"
    assert css_conn.resp_body =~ ".onvif-layout"
    assert css_conn.resp_body =~ ".onvif-layout.is-detail"
    assert css_conn.resp_body =~ ".onvif-detail-view"
    assert css_conn.resp_body =~ ".onvif-detail-tabs"
    assert css_conn.resp_body =~ ".onvif-capabilities-detail-layout"
    assert css_conn.resp_body =~ ".onvif-layout.is-workspace-hidden"
    assert css_conn.resp_body =~ ".onvif-events-layout.is-workspace-hidden"
    assert css_conn.resp_body =~ ".onvif-section-tabs"
    assert css_conn.resp_body =~ ".onvif-events-layout"
    refute css_conn.resp_body =~ ".onvif-linked-streams"
    assert css_conn.resp_body =~ ".onvif-collectors-panel"
    assert css_conn.resp_body =~ ".onvif-collectors-table"
    assert css_conn.resp_body =~ ".onvif-scan-summary.is-running"
    assert css_conn.resp_body =~ ".onvif-capabilities"
    refute css_conn.resp_body =~ ".onvif-capabilities-panel.is-collapsed"
    assert css_conn.resp_body =~ ".onvif-capability-workbench"
    assert css_conn.resp_body =~ ".onvif-capability-item.is-active"
    refute css_conn.resp_body =~ ".onvif-form.is-collapsed .onvif-editor-body"
    assert css_conn.resp_body =~ ".onvif-events-list"
    assert css_conn.resp_body =~ ".onvif-events-timeline"
    assert css_conn.resp_body =~ ".interval-timeline"
    assert css_conn.resp_body =~ ".interval-timeline-canvas"
    assert css_conn.resp_body =~ ".interval-timeline-selection"
    assert css_conn.resp_body =~ ".onvif-status.is-good"
    assert css_conn.resp_body =~ ".onvif-table"
    assert css_conn.resp_body =~ ".topnav-item"
    assert css_conn.resp_body =~ ".top-page"
    assert css_conn.resp_body =~ ".app-copyright"
    assert css_conn.resp_body =~ ".settings-grid"
    assert css_conn.resp_body =~ ".global-settings-grid"
    assert css_conn.resp_body =~ ".settings-checks"
    assert css_conn.resp_body =~ ".settings-maintenance"
    assert css_conn.resp_body =~ ".update-banner"
    assert css_conn.resp_body =~ ".settings-update"
    assert css_conn.resp_body =~ ".update-status-badge"
    assert css_conn.resp_body =~ ".update-log-tail"
    assert css_conn.resp_body =~ ".stream-tags"
    assert css_conn.resp_body =~ ".stream-tag.is-good"
    assert css_conn.resp_body =~ ".bulk-toolbar"
    assert css_conn.resp_body =~ ".stream-quick-actions"
    assert css_conn.resp_body =~ ".stream-sidebar-scroll-top"
    assert css_conn.resp_body =~ ".stream-summary-grid"
    assert css_conn.resp_body =~ ".stream-stat"
    assert css_conn.resp_body =~ ".stream-stat.is-active"
    assert css_conn.resp_body =~ ".stream-stat.is-archive"
    assert css_conn.resp_body =~ ".stream-stat.is-archive-missing"
    assert css_conn.resp_body =~ ".stream-stat.is-ffmpeg-running"
    assert css_conn.resp_body =~ ".stream-stat.is-ffmpeg-failed"
    refute css_conn.resp_body =~ ".stream-stat.is-srs"
    assert css_conn.resp_body =~ ".stream-stat.is-producer"
    assert css_conn.resp_body =~ ".stream-tag.is-producer"
    assert css_conn.resp_body =~ ".pagination-row"
    assert css_conn.resp_body =~ ".page-size-label"
    assert css_conn.resp_body =~ "position: sticky"
  end

  test "redirects old server dashboard shell to admin dashboard page" do
    conn = conn(:get, "/dashboard") |> Router.call([])

    assert conn.status == 302
    assert get_resp_header(conn, "location") == ["/admin#dashboard"]
  end

  test "preserves query token when redirecting old dashboard URL" do
    conn = conn(:get, "/dashboard?token=secret") |> Router.call([])

    assert conn.status == 302
    assert get_resp_header(conn, "location") == ["/admin?token=secret#dashboard"]
  end

  test "serves server dashboard assets" do
    js_conn = conn(:get, "/dashboard/app.js") |> Router.call([])
    css_conn = conn(:get, "/dashboard/styles.css") |> Router.call([])

    assert js_conn.status == 200
    assert get_resp_header(js_conn, "content-type") == ["application/javascript; charset=utf-8"]
    assert js_conn.resp_body =~ "/api/system/status"
    assert js_conn.resp_body =~ "sesame-dvr-token"
    assert js_conn.resp_body =~ "renderCpu"
    assert js_conn.resp_body =~ "renderBeam"
    assert js_conn.resp_body =~ "usagePercent"
    assert js_conn.resp_body =~ "topCpu"
    assert js_conn.resp_body =~ "drawChartHover"
    assert js_conn.resp_body =~ "formatChartTooltipValue"
    assert js_conn.resp_body =~ "historyDiskSeries"
    assert js_conn.resp_body =~ "historyMemoryLayers"
    assert js_conn.resp_body =~ "historyDvrMemoryBytes"
    assert js_conn.resp_body =~ "historyIngestDirectSeries"
    assert js_conn.resp_body =~ "renderDiskDetails"
    assert js_conn.resp_body =~ "orphanArchiveDiskMeta"

    assert css_conn.status == 200
    assert get_resp_header(css_conn, "content-type") == ["text/css; charset=utf-8"]
    assert css_conn.resp_body =~ ".metric-grid"
    assert css_conn.resp_body =~ ".bar-row"
    assert css_conn.resp_body =~ ".legend-item.is-beam-runtime"
    assert css_conn.resp_body =~ ".legend-item.is-beam-rss"
    assert css_conn.resp_body =~ ".legend-item.is-dvr-memory"
    assert css_conn.resp_body =~ ".legend-item.is-nginx-memory"
    assert css_conn.resp_body =~ ".legend-item.is-root-disk"
    assert css_conn.resp_body =~ ".legend-item.is-dvr-disk"
    assert css_conn.resp_body =~ ".disk-detail-row"
    assert css_conn.resp_body =~ ".disk-row.is-orphan-archive"
    assert css_conn.resp_body =~ ".topnav-item"
    assert css_conn.resp_body =~ ".topnav-item.is-active"
    assert css_conn.resp_body =~ ".app-copyright"
  end

  defp removed_archive_mirror_label, do: "EMS" <> "-lite"

  defp removed_archive_mirror_key_prefix, do: "ems" <> "Lite"
end
