(() => {
  const ADMIN_REFRESH_MS = 10000;
  const MANAGEMENT_TOKEN_KEY = "sesame-dvr-token";
  const STREAM_PAGE_SIZE_KEY = "sesame-dvr-stream-page-size";
  const ONVIF_CAPABILITIES_EXPANDED_KEY = "sesame-dvr-onvif-capabilities-expanded";
  const UPDATE_BANNER_DISMISSED_KEY = "sesame-dvr-update-banner-dismissed-build";
  const UPDATE_STATUS_REFRESH_MS = 5000;
  const UPDATE_RECONNECT_REFRESH_MS = 2500;
  const UPDATE_SUCCESS_RELOAD_DELAY_MS = 1800;
  const UPDATE_RELOAD_READY_CHECK_MS = 1000;
  const UPDATE_RELOAD_READY_REQUIRED_SUCCESSES = 3;
  const UPDATE_RELOAD_READY_TIMEOUT_MS = 120000;
  const STATUS_ICON_BASE = "/admin/status-icons";
  const STATUS_ICON_NAMES = new Set([
    "add",
    "archive-not-writing",
    "archive-writing",
    "config-off",
    "config-on",
    "ffmpeg-nif",
    "ingest-missing",
    "ingest-ok",
    "refresh",
    "restart",
    "runtime-off",
    "runtime-on",
    "search",
    "total-streams"
  ]);
  const ONVIF_DETAIL_TABS = ["events", "edit", "capabilities"];
  const STREAM_PAGE_SIZE_OPTIONS = [25, 50, 100, 200];
  const DEFAULT_STREAM_PAGE_SIZE = 50;
  const EVENT_LOG_LEVELS = ["debug", "info", "warning", "error"];
  const EVENT_LOG_SOURCES = ["dvr", "onvif", "fallback"];
  const HLS_STALL_CHECK_MS = 10000;
  const HLS_MAX_RECOVERY_ATTEMPTS = 3;
  const HLS_MAX_AUTO_RESTARTS = 3;
  const HLS_RESTART_RESET_MS = 30000;
  const ONVIF_EVENT_FUTURE_SKEW_MS = 120000;
  const ONVIF_FILTER_DEBOUNCE_MS = 250;
  const TIMELINE_MIN_WINDOW_SECONDS = 60;
  const ONVIF_TIMELINE_RANGE_LOAD_DEBOUNCE_MS = 180;
  const ONVIF_TIMELINE_RANGE_AGGREGATION_TARGET_PX = 2;
  const ONVIF_TIMELINE_RANGE_AGGREGATION_MIN_SECONDS = 2;
  const ONVIF_TIMELINE_RANGE_AGGREGATION_MAX_SECONDS = 3600;
  const ONVIF_TIMELINE_LIVE_RENDER_MS = 1000;
  const ONVIF_TIMELINE_LIVE_EDGE_GRACE_SECONDS = 45;
  const ONVIF_SCAN_BUTTON_KEY = "scanRtsp";
  const LOG_ISO_TIMESTAMP_RE = /\b\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?(?:Z|[+-]\d{2}:\d{2})\b/g;
  const STREAM_NAME_PATTERN = "^[A-Za-z0-9][A-Za-z0-9._-]*$";
  const STREAM_NAME_RE = /^[A-Za-z0-9][A-Za-z0-9._-]*$/;
  const STREAM_NAME_MAX_LENGTH = 128;
  const PREVIEW_GENERATION_FIELDS = new Set(["previewMp4CacheEnabled", "previewJpegEnabled"]);
  const GLOBAL_CONFIG_FIELD_TYPES = {
    dvrRoot: "string",
    ffmpegRestartDelayMs: "integer",
    cameraStopTimeoutMs: "integer",
    previewEnabled: "boolean",
    previewMp4CacheEnabled: "boolean",
    previewDuration: "number",
    previewJpegEnabled: "boolean",
    previewJpegScale: "string",
    previewCheckInterval: "integer",
    previewMaxConcurrency: "integer",
    previewMaxCandidatesPerScan: "integer",
    previewMinIntervalMs: "integer",
    ffprobeMaxConcurrency: "integer",
    onvifEventPullIntervalMs: "seconds-to-ms",
    eventArchivePaddingBeforeMs: "non-negative-seconds-to-ms",
    eventArchivePaddingAfterMs: "non-negative-seconds-to-ms",
    segmentDuration: "number",
    liveWindow: "integer",
    ingestProducer: "string",
    cleanupIntervalMinutes: "integer",
    archiveStaleRestartEnabled: "boolean",
    archiveStaleRestartAfterSeconds: "integer",
    authBackendUrl: "optional-string",
    whepExternalBaseUrl: "optional-string",
    webrtcUdpPortRange: "optional-string",
    metricsAuthMode: "string",
    metricsBearerToken: "optional-password",
    metricsBasicUsername: "optional-string",
    metricsBasicPassword: "optional-password",
    interfaceLanguage: "string"
  };
  const HLS_BUFFER_CONFIG = {
    lowLatencyMode: true,
    liveSyncDurationCount: 3,
    liveMaxLatencyDurationCount: 6,
    maxLiveSyncPlaybackRate: 1.5,
    backBufferLength: 30,
    liveBackBufferLength: 30,
    maxBufferLength: 30,
    maxMaxBufferLength: 60,
    maxBufferSize: 60 * 1000 * 1000,
    manifestLoadingMaxRetry: 6,
    manifestLoadingRetryDelay: 1000,
    levelLoadingMaxRetry: 6,
    levelLoadingRetryDelay: 1000,
    fragLoadingMaxRetry: 6,
    fragLoadingRetryDelay: 1000,
    nudgeOffset: 0.2,
    nudgeMaxRetry: 5
  };

  const state = {
    streams: [],
    selectedName: null,
    preferredSelectedName: null,
    optimisticStream: null,
    ranges: [],
    archiveGapReasons: [],
    selectionStart: null,
    selectionEnd: null,
    archiveSelectionStream: null,
    hls: null,
    hlsContext: null,
    pc: null,
    webrtcContext: null,
    playerActive: false,
    playerCleanup: [],
    refreshTimer: null,
    creatingNew: false,
    formDirty: false,
    lastFormKey: null,
    pushPublishUrls: {},
    sourceFallbackPushUrls: {},
    streamFilter: "",
    summaryFilter: null,
    streamTagFilter: null,
    streamPage: 1,
    streamPageSize: loadStreamPageSize(),
    activePage: "main",
    activeTab: "monitor",
    adminSession: {
      authenticated: false,
      passwordConfigured: false,
      passwordChangeRequired: false,
      passwordChangeCurrentPasswordRequired: true
    },
    serverConfig: null,
    serverVersion: null,
    licenseStatus: null,
    updateStatus: null,
    updateChecking: false,
    updateStarting: false,
    updateHotPatchStarting: false,
    updateRollbackStarting: false,
    updateRefreshTimer: null,
    updateAwaitingCompletion: false,
    updateReconnectError: null,
    updateReconnectCount: 0,
    updateReloadScheduled: false,
    updateReloadReadyChecks: 0,
    updateReloadError: null,
    updateLastLogTail: null,
    updateLogAutoScroll: true,
    ffmpegLogs: null,
    ffmpegLogLevels: new Set(EVENT_LOG_LEVELS),
    eventLogs: [],
    eventLogLevels: new Set(EVENT_LOG_LEVELS),
    eventLogSources: new Set(EVENT_LOG_SOURCES),
    sessions: null,
    agents: [],
    selectedAgentId: null,
    agentCreatingNew: false,
    agentFormDirty: false,
    agentSettingsFormDirty: false,
    agentCameras: [],
    agentCameraConfigEditingId: null,
    agentCameraConfigFormDirty: false,
    agentOnvifDiscoveryAgentId: null,
    agentOnvifDiscoveryCandidates: [],
    agentOnvifDiscoveryScannedAt: null,
    agentOnvifEventsByCamera: {},
    agentCommands: [],
    agentLogs: [],
    pushAgentCameras: [],
    pushAgentCameraAgentId: null,
    agentsLoading: false,
    onvifDevices: [],
    onvifSelectedDevice: null,
    onvifView: "list",
    onvifDetailTab: "events",
    onvifPage: 1,
    onvifPageSize: 50,
    onvifTotal: 0,
    onvifTotalPages: 1,
    onvifEditingId: null,
    onvifEditorExpanded: true,
    onvifFilter: "",
    onvifDevicesLoading: false,
    onvifDevicesRequestId: 0,
    onvifSelection: new Set(),
    onvifEventCollectors: [],
    onvifEventCollectorsSummary: { total: 0, running: 0, desired: 0 },
    onvifEventCollectorsLoading: false,
    onvifEventCollectorsBusy: false,
    onvifEventCollectorSelection: new Set(),
    onvifEventCollectorsPage: 1,
    onvifEventCollectorsPageSize: 50,
    onvifAgentCollectors: [],
    onvifAgentCollectorsLoading: false,
    onvifAgentCollectorsError: null,
    onvifAgentCollectorsPage: 1,
    onvifAgentCollectorsPageSize: 50,
    onvifCapabilitiesExpanded: loadBooleanSetting(ONVIF_CAPABILITIES_EXPANDED_KEY, true),
    onvifCapabilitiesChecking: false,
    onvifEvents: [],
    onvifEventsPage: 1,
    onvifEventsPageSize: 50,
    onvifEventsTotal: 0,
    onvifEventsTotalPages: 1,
    onvifEventsStatus: null,
    onvifEventsListKey: null,
    onvifEventsListSignature: null,
    onvifTimelineEvents: [],
    onvifTimelineRanges: [],
    onvifTimelineRangeStream: null,
    onvifTimelineArchiveStart: null,
    onvifTimelineArchiveEnd: null,
    onvifTimelineRangesLoadedAtMs: 0,
    onvifTimelineRangeReloadTimer: null,
    onvifTimelineRenderTimer: null,
    onvifTimelineRangesLoading: false,
    onvifTimelineViewStart: null,
    onvifTimelineViewEnd: null,
    onvifTimelineSelectionStart: null,
    onvifTimelineSelectionEnd: null,
    onvifTimelineTool: "select",
    onvifEventsLoading: false,
    onvifActiveCapability: null,
    onvifScanSummary: null,
    onvifScanning: false,
    onvifMotionRangesRebuilding: false,
    onvifMotionRangesRebuildJob: null,
    onvifMotionRangesRebuildTimer: null,
    onvifScanStartedAt: null,
    onvifScanTimer: null,
    bulkSelection: new Set(),
    streamsLoading: false,
    rangesLoading: false,
    sessionsLoading: false,
    eventsLoading: false,
    pendingStreamsRefresh: null,
    pendingRangesRefresh: null,
    pendingSessionsRefresh: null,
    streamsSignature: "",
    rangesSignature: "",
    archiveGapReasonsSignature: "",
    rangesStream: null,
    sessionsSignature: "",
    bulkJob: null,
    ffprobeRefreshTimer: null,
    orphanArchiveRefreshTimer: null,
    orphanArchiveRefreshTickTimer: null,
    orphanArchivesRefreshing: false,
    orphanArchiveRefreshStartedAtMs: null,
    orphanArchivesDeleting: false,
    orphanArchivesStatus: null,
    storageStatus: null,
    storageConfigBusy: false,
    storageConfigDirty: false,
    storageVolumeBusy: null,
    storageVolumeEditId: null,
    storageVolumeFormDirty: false,
    storageCatalogRebuildModeByVolume: new Map(),
    storageCatalogRebuildModeEditingVolumeId: null,
    storageCatalogRebuildModeEditingUntil: 0,
    storageCatalogConcurrencyDraftByJob: new Map(),
    storageCatalogConcurrencyEditingJobId: null,
    storageCatalogConcurrencyEditingUntil: 0,
    storageCatalogDetailsOpenByKey: new Map(),
    storageVolumeCatalogReports: new Map(),
    storageVolumeJobPollTimer: null,
    systemFeatures: null,
    systemFeaturesLoadedAt: 0,
    runtimeTuning: null,
    runtimeTuningLoadedAt: 0,
    runtimeTuningBusy: false,
    multiBitrateStreams: [],
    multiBitrateSelectedName: null,
    multiBitrateEditingOriginalName: null,
    multiBitrateFilter: "",
    multiBitrateLoading: false,
    multiBitrateSaving: false,
    multiBitrateFormDirty: false
  };

  let onvifFilterTimer = null;

  const els = {
    adminAuthOverlay: document.getElementById("admin-auth-overlay"),
    adminLoginForm: document.getElementById("admin-login-form"),
    adminLoginPassword: document.getElementById("admin-login-password"),
    firstRunPasswordForm: document.getElementById("first-run-password-form"),
    firstRunPasswordCurrent: document.getElementById("first-run-password-current"),
    firstRunPasswordInput: document.getElementById("first-run-password-input"),
    firstRunPasswordConfirm: document.getElementById("first-run-password-confirm"),
    adminPasswordForm: document.getElementById("admin-password-form"),
    adminPasswordStatus: document.getElementById("admin-password-status"),
    adminPasswordCurrent: document.getElementById("admin-password-current"),
    adminPasswordInput: document.getElementById("admin-password-input"),
    adminPasswordConfirm: document.getElementById("admin-password-confirm"),
    adminLogout: document.getElementById("admin-logout"),
    tokenForm: document.getElementById("token-form"),
    tokenInput: document.getElementById("token-input"),
    managementTokenStatus: document.getElementById("management-token-status"),
    rotateManagementToken: document.getElementById("rotate-management-token"),
    generatedManagementTokenRow: document.getElementById("generated-management-token-row"),
    generatedManagementToken: document.getElementById("generated-management-token"),
    copyGeneratedManagementToken: document.getElementById("copy-generated-management-token"),
    clearToken: document.getElementById("clear-token"),
    globalConfigForm: document.getElementById("global-config-form"),
    globalConfigFields: document.querySelectorAll("[data-global-config-field]"),
    orphanArchivesStatus: document.getElementById("orphan-archives-status"),
    orphanArchivesMaintenance: document.getElementById("orphan-archives-maintenance"),
    refreshOrphanArchives: document.getElementById("refresh-orphan-archives"),
    deleteOrphanArchives: document.getElementById("delete-orphan-archives"),
    runtimeTuningDetails: document.getElementById("runtime-tuning-details"),
    runtimeTuningStatus: document.getElementById("runtime-tuning-status"),
    runtimeTuningFields: document.getElementById("runtime-tuning-fields"),
    runtimeTuningForm: document.getElementById("runtime-tuning-form"),
    refreshRuntimeTuning: document.getElementById("refresh-runtime-tuning"),
    persistRuntimeTuningStartup: document.getElementById("persist-runtime-tuning-startup"),
    resetRuntimeTuning: document.getElementById("reset-runtime-tuning"),
    storageStatusBadge: document.getElementById("storage-status-badge"),
    storageVolumeSummary: document.getElementById("storage-volume-summary"),
    storageVolumeList: document.getElementById("storage-volume-list"),
    storageConfigForm: document.getElementById("storage-config-form"),
    storageModeSelect: document.getElementById("storage-mode-select"),
    storageRequireMountpointsCheck: document.getElementById("storage-require-mountpoints-check"),
    storagePolicyTypeSelect: document.getElementById("storage-policy-type-select"),
    storagePolicyScopeSelect: document.getElementById("storage-policy-scope-select"),
    storagePolicyVolumeSelect: document.getElementById("storage-policy-volume-select"),
    storagePolicyFallbackSelect: document.getElementById("storage-policy-fallback-select"),
    storageVolumeForm: document.getElementById("storage-volume-form"),
    storageVolumeNew: document.getElementById("storage-volume-new"),
    storageVolumeIdInput: document.getElementById("storage-volume-id-input"),
    storageVolumeRootInput: document.getElementById("storage-volume-root-input"),
    storageVolumeWeightInput: document.getElementById("storage-volume-weight-input"),
    storageVolumeMaxUsageInput: document.getElementById("storage-volume-max-usage-input"),
    storageVolumeMinFreeInput: document.getElementById("storage-volume-min-free-input"),
    storageVolumeEnabledCheck: document.getElementById("storage-volume-enabled-check"),
    storageVolumeWritableCheck: document.getElementById("storage-volume-writable-check"),
    storageVolumeDelete: document.getElementById("storage-volume-delete"),
    refreshStorageVolumes: document.getElementById("refresh-storage-volumes"),
    refreshMultiBitrateStreams: document.getElementById("refresh-multibitrate-streams"),
    newMultiBitrateStream: document.getElementById("new-multibitrate-stream"),
    multiBitrateSearch: document.getElementById("multibitrate-search"),
    multiBitrateList: document.getElementById("multibitrate-list"),
    multiBitrateForm: document.getElementById("multibitrate-form"),
    multiBitrateName: document.getElementById("multibitrate-name"),
    multiBitrateAuthMode: document.getElementById("multibitrate-auth-mode"),
    multiBitrateAuthToken: document.getElementById("multibitrate-auth-token"),
    multiBitrateEnabled: document.getElementById("multibitrate-enabled"),
    multiBitrateVariantList: document.getElementById("multibitrate-variant-list"),
    multiBitrateStreamOptions: document.getElementById("multibitrate-stream-options"),
    addMultiBitrateVariant: document.getElementById("add-multibitrate-variant"),
    saveMultiBitrateStream: document.getElementById("save-multibitrate-stream"),
    deleteMultiBitrateStream: document.getElementById("delete-multibitrate-stream"),
    serverVersion: document.getElementById("server-version"),
    licenseStatusBadge: document.getElementById("license-status-badge"),
    licenseStatusSummary: document.getElementById("license-status-summary"),
    licenseStatusDetails: document.getElementById("license-status-details"),
    licenseRenewNow: document.getElementById("license-renew-now"),
    updateBanner: document.getElementById("update-banner"),
    updateBannerTitle: document.getElementById("update-banner-title"),
    updateBannerText: document.getElementById("update-banner-text"),
    updateBannerStart: document.getElementById("update-banner-start"),
    updateBannerDismiss: document.getElementById("update-banner-dismiss"),
    updateStatusBadge: document.getElementById("update-status-badge"),
    updateStatusSummary: document.getElementById("update-status-summary"),
    updateStatusDetails: document.getElementById("update-status-details"),
    updateCheckNow: document.getElementById("update-check-now"),
    updateHotPatchStart: document.getElementById("update-hot-patch-start"),
    updateStart: document.getElementById("update-start"),
    updateSkipPreStopDrain: document.getElementById("update-skip-pre-stop-drain"),
    updateRollback: document.getElementById("update-rollback"),
    updateDetailsToggle: document.getElementById("update-details-toggle"),
    updateLogPanel: document.getElementById("update-log-panel"),
    updateLogAutoScroll: document.getElementById("update-log-autoscroll"),
    updateLogTail: document.getElementById("update-log-tail"),
    streamsSidebar: document.getElementById("streams-sidebar"),
    refreshStreams: document.getElementById("refresh-streams"),
    streamSearch: document.getElementById("stream-search"),
    streamSummary: document.getElementById("stream-summary"),
    bulkCount: document.getElementById("bulk-count"),
    selectVisibleStreams: document.getElementById("select-visible-streams"),
    selectAllStreams: document.getElementById("select-all-streams"),
    clearStreamSelection: document.getElementById("clear-stream-selection"),
    bulkActionButtons: document.querySelectorAll("[data-bulk-action]"),
    streamPaginationInfo: document.getElementById("stream-pagination-info"),
    firstStreamPage: document.getElementById("first-stream-page"),
    prevStreamPage: document.getElementById("prev-stream-page"),
    nextStreamPage: document.getElementById("next-stream-page"),
    lastStreamPage: document.getElementById("last-stream-page"),
    streamPageSize: document.getElementById("stream-page-size"),
    streamList: document.getElementById("stream-list"),
    streamSidebarScrollTop: document.getElementById("stream-sidebar-scroll-top"),
    selectedTitle: document.getElementById("selected-title"),
    statusPills: document.getElementById("status-pills"),
    openStreamOnvif: document.getElementById("open-stream-onvif"),
    apiHelp: document.getElementById("api-help"),
    apiLinks: document.getElementById("api-links"),
    topNavItems: document.querySelectorAll("[data-page]"),
    pages: {
      main: document.getElementById("page-main"),
      dashboard: document.getElementById("page-dashboard"),
      logs: document.getElementById("page-logs"),
      clients: document.getElementById("page-clients"),
      agents: document.getElementById("page-agents"),
      onvif: document.getElementById("page-onvif"),
      settings: document.getElementById("page-settings")
    },
    tabs: document.querySelectorAll(".tab"),
    panels: {
      monitor: document.getElementById("tab-monitor"),
      webrtc: document.getElementById("tab-webrtc"),
      logs: document.getElementById("tab-logs"),
      ffprobe: document.getElementById("tab-ffprobe"),
      manage: document.getElementById("tab-manage")
    },
    embedPlayer: document.getElementById("embed-player"),
    embedPlayerEmpty: document.getElementById("embed-player-empty"),
    embedPlayerMeta: document.getElementById("embed-player-meta"),
    reloadEmbedPlayer: document.getElementById("reload-embed-player"),
    player: document.getElementById("player"),
    playerOverlay: document.getElementById("player-overlay"),
    overlayPlayLiveWebrtc: document.getElementById("overlay-play-live-webrtc"),
    playerMeta: document.getElementById("player-meta"),
    playLiveWebrtc: document.getElementById("play-live-webrtc"),
    stopPlayer: document.getElementById("stop-player"),
    refreshLogs: document.getElementById("refresh-logs"),
    copyLogs: document.getElementById("copy-logs"),
    clearLogs: document.getElementById("clear-logs"),
    autoRefreshLogs: document.getElementById("auto-refresh-logs"),
    ffmpegLevelFilters: document.querySelectorAll("[data-ffmpeg-level-filter]"),
    ffmpegLogs: document.getElementById("ffmpeg-logs"),
    refreshEvents: document.getElementById("refresh-events"),
    copyEvents: document.getElementById("copy-events"),
    clearEvents: document.getElementById("clear-events"),
    autoRefreshEvents: document.getElementById("auto-refresh-events"),
    eventLevelFilters: document.querySelectorAll("[data-event-level-filter]"),
    eventSourceFilters: document.querySelectorAll("[data-event-source-filter]"),
    eventLogs: document.getElementById("event-logs"),
    refreshFfprobe: document.getElementById("refresh-ffprobe"),
    refreshNow: document.getElementById("refresh-now"),
    ffprobeInfo: document.getElementById("ffprobe-info"),
    refreshSessions: document.getElementById("refresh-sessions"),
    clientUsers: document.getElementById("client-users"),
    clientUserCount: document.getElementById("client-user-count"),
    webrtcSessions: document.getElementById("webrtc-sessions"),
    hlsSessions: document.getElementById("hls-sessions"),
    webrtcSessionCount: document.getElementById("webrtc-session-count"),
    hlsSessionCount: document.getElementById("hls-session-count"),
    refreshAgents: document.getElementById("refresh-agents"),
    newAgent: document.getElementById("new-agent"),
    agentList: document.getElementById("agent-list"),
    agentTitle: document.getElementById("agent-title"),
    agentMeta: document.getElementById("agent-meta"),
    agentStatus: document.getElementById("agent-status"),
    agentForm: document.getElementById("agent-form"),
    agentId: document.getElementById("agent-id"),
    agentName: document.getElementById("agent-name"),
    agentPassword: document.getElementById("agent-password"),
    agentCapabilities: document.getElementById("agent-capabilities"),
    agentEnabled: document.getElementById("agent-enabled"),
    setAgentPassword: document.getElementById("set-agent-password"),
    rotateAgentSecret: document.getElementById("rotate-agent-secret"),
    revokeAgent: document.getElementById("revoke-agent"),
    deleteAgent: document.getElementById("delete-agent"),
    agentEnrollment: document.getElementById("agent-enrollment"),
    copyAgentEnrollment: document.getElementById("copy-agent-enrollment"),
    scanAgentCameras: document.getElementById("scan-agent-cameras"),
    collectAgentDiagnostics: document.getElementById("collect-agent-diagnostics"),
    refreshAgentDetail: document.getElementById("refresh-agent-detail"),
    agentCameraActionButtons: document.querySelectorAll("[data-agent-camera-action]"),
    agentOperationResult: document.getElementById("agent-operation-result"),
    agentDiagnosticsSection: document.getElementById("agent-diagnostics-section"),
    agentDiagnosticsStatus: document.getElementById("agent-diagnostics-status"),
    agentDiagnosticsResult: document.getElementById("agent-diagnostics-result"),
    agentOnvifDiscoverySection: document.getElementById("agent-onvif-discovery-section"),
    agentOnvifDiscoveryCount: document.getElementById("agent-onvif-discovery-count"),
    agentOnvifDiscovery: document.getElementById("agent-onvif-discovery"),
    agentRemoteAgentName: document.getElementById("agent-remote-agent-name"),
    agentRemoteListen: document.getElementById("agent-remote-listen"),
    agentRemoteServerUrl: document.getElementById("agent-remote-server-url"),
    agentRemoteControlUrl: document.getElementById("agent-remote-control-url"),
    agentRemoteMediaRunner: document.getElementById("agent-remote-media-runner"),
    agentRemoteFfmpegPath: document.getElementById("agent-remote-ffmpeg-path"),
    agentRemoteSnapshotFfmpegPath: document.getElementById("agent-remote-snapshot-ffmpeg-path"),
    agentRemoteMaxMedia: document.getElementById("agent-remote-max-media"),
    agentRemoteNoProgressTimeout: document.getElementById("agent-remote-no-progress-timeout"),
    agentRemoteSettingsReason: document.getElementById("agent-remote-settings-reason"),
    saveAgentRemoteSettings: document.getElementById("save-agent-remote-settings"),
    newAgentCameraConfig: document.getElementById("new-agent-camera-config"),
    agentCameraConfigForm: document.getElementById("agent-camera-config-form"),
    agentCameraConfigTitle: document.getElementById("agent-camera-config-title"),
    agentCameraConfigId: document.getElementById("agent-camera-config-id"),
    agentCameraConfigName: document.getElementById("agent-camera-config-name"),
    agentCameraConfigRtspUrl: document.getElementById("agent-camera-config-rtsp-url"),
    agentCameraConfigRtspTransport: document.getElementById("agent-camera-config-rtsp-transport"),
    agentCameraConfigRewriteFps: document.getElementById("agent-camera-config-rewrite-fps"),
    agentCameraConfigSnapshotUrl: document.getElementById("agent-camera-config-snapshot-url"),
    agentCameraConfigOnvifHost: document.getElementById("agent-camera-config-onvif-host"),
    agentCameraConfigOnvifPort: document.getElementById("agent-camera-config-onvif-port"),
    agentCameraConfigOnvifPath: document.getElementById("agent-camera-config-onvif-path"),
    agentCameraConfigOnvifUsername: document.getElementById("agent-camera-config-onvif-username"),
    agentCameraConfigOnvifPassword: document.getElementById("agent-camera-config-onvif-password"),
    agentCameraConfigReason: document.getElementById("agent-camera-config-reason"),
    agentCameraConfigEnabled: document.getElementById("agent-camera-config-enabled"),
    agentCameraConfigForwarding: document.getElementById("agent-camera-config-forwarding"),
    agentCameraConfigOnvifEnabled: document.getElementById("agent-camera-config-onvif-enabled"),
    saveAgentCameraConfig: document.getElementById("save-agent-camera-config"),
    deleteAgentCameraConfig: document.getElementById("delete-agent-camera-config"),
    agentNetwork: document.getElementById("agent-network"),
    agentCameraCount: document.getElementById("agent-camera-count"),
    agentCameras: document.getElementById("agent-cameras"),
    agentOnvifCount: document.getElementById("agent-onvif-count"),
    agentOnvifStatus: document.getElementById("agent-onvif-status"),
    agentCommands: document.getElementById("agent-commands"),
    agentLogs: document.getElementById("agent-logs"),
    scanOnvif: document.getElementById("scan-onvif"),
    refreshOnvif: document.getElementById("refresh-onvif"),
    onvifDetailTabs: document.querySelectorAll("[data-onvif-detail-tab]"),
    onvifCamerasSection: document.getElementById("onvif-cameras-section"),
    backOnvifList: document.getElementById("back-onvif-list"),
    onvifDetailTitle: document.getElementById("onvif-detail-title"),
    onvifDetailMeta: document.getElementById("onvif-detail-meta"),
    onvifDetailEvents: document.getElementById("onvif-detail-events"),
    onvifDetailEdit: document.getElementById("onvif-detail-edit"),
    onvifDetailCapabilities: document.getElementById("onvif-detail-capabilities"),
    onvifScanSummary: document.getElementById("onvif-scan-summary"),
    onvifLayout: document.getElementById("onvif-layout"),
    onvifListPanel: document.getElementById("onvif-list-panel"),
    onvifDeviceWorkspace: document.getElementById("onvif-device-workspace"),
    onvifListScrollTop: document.getElementById("onvif-list-scroll-top"),
    onvifWorkspaceScrollTop: document.getElementById("onvif-workspace-scroll-top"),
    refreshOnvifCollectors: document.getElementById("refresh-onvif-collectors"),
    onvifCollectorsSummary: document.getElementById("onvif-collectors-summary"),
    onvifCollectorsPaginationInfo: document.getElementById("onvif-collectors-pagination-info"),
    firstOnvifCollectorsPage: document.getElementById("first-onvif-collectors-page"),
    prevOnvifCollectorsPage: document.getElementById("prev-onvif-collectors-page"),
    nextOnvifCollectorsPage: document.getElementById("next-onvif-collectors-page"),
    lastOnvifCollectorsPage: document.getElementById("last-onvif-collectors-page"),
    onvifCollectorsPageSize: document.getElementById("onvif-collectors-page-size"),
    onvifCollectors: document.getElementById("onvif-collectors"),
    refreshOnvifAgentCollectors: document.getElementById("refresh-onvif-agent-collectors"),
    onvifAgentCollectorsSummary: document.getElementById("onvif-agent-collectors-summary"),
    onvifAgentCollectorsPaginationInfo: document.getElementById("onvif-agent-collectors-pagination-info"),
    firstOnvifAgentCollectorsPage: document.getElementById("first-onvif-agent-collectors-page"),
    prevOnvifAgentCollectorsPage: document.getElementById("prev-onvif-agent-collectors-page"),
    nextOnvifAgentCollectorsPage: document.getElementById("next-onvif-agent-collectors-page"),
    lastOnvifAgentCollectorsPage: document.getElementById("last-onvif-agent-collectors-page"),
    onvifAgentCollectorsPageSize: document.getElementById("onvif-agent-collectors-page-size"),
    onvifAgentCollectors: document.getElementById("onvif-agent-collectors"),
    stopSelectedOnvifCollectors: document.getElementById("stop-selected-onvif-collectors"),
    stopAllOnvifCollectors: document.getElementById("stop-all-onvif-collectors"),
    deleteSelectedOnvifDevices: document.getElementById("delete-selected-onvif-devices"),
    recreateSelectedOnvifDevices: document.getElementById("recreate-selected-onvif-devices"),
    rebuildOnvifMotionRanges: document.getElementById("rebuild-onvif-motion-ranges"),
    onvifDevices: document.getElementById("onvif-devices"),
    onvifFilter: document.getElementById("onvif-filter"),
    onvifListStatus: document.getElementById("onvif-list-status"),
    onvifSelectionCount: document.getElementById("onvif-selection-count"),
    selectPageOnvif: document.getElementById("select-page-onvif"),
    selectVisibleOnvif: document.getElementById("select-visible-onvif"),
    clearOnvifSelection: document.getElementById("clear-onvif-selection"),
    checkOnvifCapabilities: document.getElementById("check-onvif-capabilities"),
    subscribeSelectedOnvifEvents: document.getElementById("subscribe-selected-onvif-events"),
    onvifCapabilitiesPanel: document.getElementById("onvif-capabilities-panel"),
    onvifCapabilities: document.getElementById("onvif-capabilities"),
    refreshOnvifCapabilities: document.getElementById("refresh-onvif-capabilities"),
    onvifCapabilityWorkbench: document.getElementById("onvif-capability-workbench"),
    onvifPaginationInfo: document.getElementById("onvif-pagination-info"),
    firstOnvifPage: document.getElementById("first-onvif-page"),
    prevOnvifPage: document.getElementById("prev-onvif-page"),
    nextOnvifPage: document.getElementById("next-onvif-page"),
    lastOnvifPage: document.getElementById("last-onvif-page"),
    onvifPageSize: document.getElementById("onvif-page-size"),
    onvifForm: document.getElementById("onvif-form"),
    onvifFormTitle: document.getElementById("onvif-form-title"),
    onvifId: document.getElementById("onvif-id"),
    onvifName: document.getElementById("onvif-name"),
    onvifHost: document.getElementById("onvif-host"),
    onvifPort: document.getElementById("onvif-port"),
    onvifPath: document.getElementById("onvif-path"),
    onvifUsername: document.getElementById("onvif-username"),
    onvifPassword: document.getElementById("onvif-password"),
    onvifEnabled: document.getElementById("onvif-enabled"),
    onvifEventsRetentionDays: document.getElementById("onvif-events-retention-days"),
    onvifEventsPullIntervalSeconds: document.getElementById("onvif-events-pull-interval-seconds"),
    newOnvifDevice: document.getElementById("new-onvif-device"),
    checkOnvifDevice: document.getElementById("check-onvif-device"),
    deleteOnvifDevice: document.getElementById("delete-onvif-device"),
    subscribeOnvifEvents: document.getElementById("subscribe-onvif-events"),
    unsubscribeOnvifEvents: document.getElementById("unsubscribe-onvif-events"),
    autoRefreshOnvifEvents: document.getElementById("auto-refresh-onvif-events"),
    refreshOnvifEvents: document.getElementById("refresh-onvif-events"),
    clearOnvifEvents: document.getElementById("clear-onvif-events"),
    onvifEventsPanel: document.getElementById("onvif-events-panel"),
    onvifEventsTimeline: document.getElementById("onvif-events-timeline"),
    onvifEventsPaginationInfo: document.getElementById("onvif-events-pagination-info"),
    firstOnvifEventsPage: document.getElementById("first-onvif-events-page"),
    prevOnvifEventsPage: document.getElementById("prev-onvif-events-page"),
    nextOnvifEventsPage: document.getElementById("next-onvif-events-page"),
    lastOnvifEventsPage: document.getElementById("last-onvif-events-page"),
    onvifEventsPageSize: document.getElementById("onvif-events-page-size"),
    onvifEventsStatus: document.getElementById("onvif-events-status"),
    onvifEventsList: document.getElementById("onvif-events-list"),
    form: document.getElementById("stream-form"),
    name: document.getElementById("stream-name"),
    displayName: document.getElementById("stream-display-name"),
    sourceType: document.getElementById("stream-source-type"),
    sourceField: document.getElementById("stream-source-field"),
    source: document.getElementById("stream-source"),
    sourceFallbacksPanel: document.getElementById("stream-source-fallbacks-panel"),
    sourceFallbacksList: document.getElementById("stream-source-fallbacks-list"),
    addSourceFallback: document.getElementById("add-stream-source-fallback"),
    staticImageField: document.getElementById("stream-static-image-field"),
    staticImage: document.getElementById("stream-static-image"),
    staticVideoField: document.getElementById("stream-static-video-field"),
    staticVideo: document.getElementById("stream-static-video"),
    retention: document.getElementById("stream-retention"),
    ingestProducer: document.getElementById("stream-ingest-producer"),
    authMode: document.getElementById("stream-auth-mode"),
    authToken: document.getElementById("stream-auth-token"),
    audioCodec: document.getElementById("stream-audio-codec"),
    directArchiveVideoTimelineRepairMode: document.getElementById("stream-direct-archive-video-timeline-repair-mode"),
    enabled: document.getElementById("stream-enabled"),
    archiveEnabled: document.getElementById("stream-archive-enabled"),
    eventArchiveRetentionEnabled: document.getElementById("stream-event-archive-retention-enabled"),
    eventArchivePanel: document.getElementById("stream-event-archive-panel"),
    eventArchiveMaxSize: document.getElementById("stream-event-archive-max-size"),
    eventArchiveMaxSizeUnit: document.getElementById("stream-event-archive-max-size-unit"),
    eventArchiveMaxDuration: document.getElementById("stream-event-archive-max-duration"),
    eventArchiveMaxAge: document.getElementById("stream-event-archive-max-age"),
    eventArchivePaddingBefore: document.getElementById("stream-event-archive-padding-before"),
    eventArchivePaddingAfter: document.getElementById("stream-event-archive-padding-after"),
    disableAudio: document.getElementById("stream-disable-audio"),
    webrtcFastStart: document.getElementById("stream-webrtc-fast-start"),
    timelapseEnabled: document.getElementById("stream-timelapse-enabled"),
    timelapsePanel: document.getElementById("stream-timelapse-panel"),
    timelapseFramesPerHour: document.getElementById("stream-timelapse-frames-per-hour"),
    timelapseRetention: document.getElementById("stream-timelapse-retention"),
    timelapsePlaybackFps: document.getElementById("stream-timelapse-playback-fps"),
    failoverPanel: document.getElementById("stream-failover-panel"),
    failoverState: document.getElementById("stream-failover-state"),
    failoverMode: document.getElementById("stream-failover-mode"),
    failoverPeerField: document.getElementById("stream-failover-peer-field"),
    failoverPeerUrl: document.getElementById("stream-failover-peer-url"),
    failoverMasterChecks: document.getElementById("stream-failover-master-checks"),
    failoverMasterFields: document.getElementById("stream-failover-master-fields"),
    failoverRepairEnabled: document.getElementById("stream-failover-repair-enabled"),
    failoverRepairDeleteOnBackup: document.getElementById("stream-failover-repair-delete-on-backup"),
    failoverRepairPollInterval: document.getElementById("stream-failover-repair-poll-interval"),
    failoverRepairLookback: document.getElementById("stream-failover-repair-lookback"),
    failoverRepairBandwidth: document.getElementById("stream-failover-repair-bandwidth"),
    failoverRepairConcurrency: document.getElementById("stream-failover-repair-concurrency"),
    failoverRepairDeleteGrace: document.getElementById("stream-failover-repair-delete-grace"),
    failoverBackupChecks: document.getElementById("stream-failover-backup-checks"),
    failoverBackupFields: document.getElementById("stream-failover-backup-fields"),
    failoverHotBufferEnabled: document.getElementById("stream-failover-hot-buffer-enabled"),
    failoverHotBufferWarning: document.getElementById("stream-failover-hot-buffer-warning"),
    failoverPollInterval: document.getElementById("stream-failover-poll-interval"),
    failoverFailureThreshold: document.getElementById("stream-failover-failure-threshold"),
    failoverRecoveryThreshold: document.getElementById("stream-failover-recovery-threshold"),
    failoverRecoveryMinStable: document.getElementById("stream-failover-recovery-min-stable"),
    failoverMasterFreshAge: document.getElementById("stream-failover-master-fresh-age"),
    failoverStartCooldown: document.getElementById("stream-failover-start-cooldown"),
    failoverStopDelay: document.getElementById("stream-failover-stop-delay"),
    failoverBackupRetentionBytes: document.getElementById("stream-failover-backup-retention-bytes"),
    failoverHotBufferDuration: document.getElementById("stream-failover-hot-buffer-duration"),
    failoverHotBufferMaxBytes: document.getElementById("stream-failover-hot-buffer-max-bytes"),
	    newStream: document.getElementById("new-stream"),
    startStream: document.getElementById("start-stream"),
    stopStream: document.getElementById("stop-stream"),
    restartStream: document.getElementById("restart-stream"),
    enableStream: document.getElementById("enable-stream"),
    disableStream: document.getElementById("disable-stream"),
    streamCatalogRebuildMode: document.getElementById("stream-catalog-rebuild-mode"),
    rebuildStreamCatalog: document.getElementById("rebuild-stream-catalog"),
    rebuildTimelapseManifest: document.getElementById("rebuild-timelapse-manifest"),
    streamCatalogOperation: document.getElementById("stream-catalog-operation"),
    pushPanel: document.getElementById("stream-push-panel"),
    pushStatus: document.getElementById("stream-push-status"),
    pushPublisher: document.getElementById("stream-push-publisher"),
    pushLastSeen: document.getElementById("stream-push-last-seen"),
    pushBytes: document.getElementById("stream-push-bytes"),
    pushError: document.getElementById("stream-push-error"),
    pushUrl: document.getElementById("stream-push-url"),
    pushPublisherKind: document.getElementById("stream-push-publisher-kind"),
    pushTransport: document.getElementById("stream-push-transport"),
    pushAgentField: document.getElementById("stream-push-agent-field"),
    pushAgent: document.getElementById("stream-push-agent"),
    pushAgentCameraField: document.getElementById("stream-push-agent-camera-field"),
    pushAgentCamera: document.getElementById("stream-push-agent-camera"),
    pushAgentDetails: document.getElementById("stream-push-agent-details"),
    pushAgentMediaStatus: document.getElementById("stream-push-agent-media-status"),
    pushAgentOnvifStatus: document.getElementById("stream-push-agent-onvif-status"),
    pushAgentLastSeen: document.getElementById("stream-push-agent-last-seen"),
    pushAgentRtsp: document.getElementById("stream-push-agent-rtsp"),
    pushAgentActions: document.getElementById("stream-push-agent-actions"),
    scanPushAgentCameras: document.getElementById("scan-push-agent-cameras"),
    testPushAgentCamera: document.getElementById("test-push-agent-camera"),
    startPushAgentOnvif: document.getElementById("start-push-agent-onvif"),
    stopPushAgentOnvif: document.getElementById("stop-push-agent-onvif"),
    pushAgentOperation: document.getElementById("stream-push-agent-operation"),
    refreshPushAgents: document.getElementById("refresh-push-agents"),
    rotatePushToken: document.getElementById("rotate-push-token"),
    copyPushUrl: document.getElementById("copy-push-url"),
    deleteStream: document.getElementById("delete-stream"),
    streamDeleteDialog: document.getElementById("stream-delete-dialog"),
    streamDeleteBackdrop: document.getElementById("stream-delete-backdrop"),
    streamDeleteTitle: document.getElementById("stream-delete-title"),
    streamDeleteMessage: document.getElementById("stream-delete-message"),
    streamDeleteList: document.getElementById("stream-delete-list"),
    streamDeleteConfirm: document.getElementById("stream-delete-confirm"),
    streamDeleteConfirmLabel: document.getElementById("stream-delete-confirm-label"),
    streamDeletePurge: document.getElementById("stream-delete-purge"),
    streamDeletePurgeLabel: document.getElementById("stream-delete-purge-label"),
    streamDeletePurgeNote: document.getElementById("stream-delete-purge-note"),
    streamDeleteCancel: document.getElementById("stream-delete-cancel"),
    streamDeleteSubmit: document.getElementById("stream-delete-submit"),
    toast: document.getElementById("toast")
  };

  function actionIcon(name) {
    if (STATUS_ICON_NAMES.has(name)) {
      return `<img class="action-icon-img" src="${statusIconPath(name)}" alt="" aria-hidden="true">`;
    }
    return `<svg aria-hidden="true" viewBox="0 0 24 24"><use href="/admin/icons.svg#${name}"></use></svg>`;
  }

  function statusIconPath(name, variant = "plain") {
    return `${STATUS_ICON_BASE}/${variant}/${name}.svg`;
  }

  function setSquareIconButton(button, icon, label, options = {}) {
    if (!button) return;
    button.classList.add("square-icon-btn");
    delete button.dataset.i18n;
    button.innerHTML = actionIcon(icon);
    button.title = label;
    button.setAttribute("aria-label", label);
    if (Object.prototype.hasOwnProperty.call(options, "expanded")) {
      button.setAttribute("aria-expanded", String(options.expanded));
    }
  }

  function setRefreshIconButton(button, label) {
    setSquareIconButton(button, "refresh", label || tr("refresh", "Обновить"));
  }

  function configureIconButtons() {
    [
      [els.refreshStreams, tr("refreshStreams", "Обновить потоки")],
      [els.reloadEmbedPlayer, tr("refreshEmbed", "Обновить Embed")],
      [els.refreshLogs, tr("refreshStreamLog", "Обновить лог потока")],
      [els.refreshEvents, tr("refreshDvrLog", "Обновить Sesame DVR лог")],
      [els.refreshFfprobe, tr("refreshFfprobe", "Обновить ffprobe")],
      [els.refreshNow, tr("refreshMonitoring", "Обновить мониторинг")],
      [els.refreshSessions, tr("refreshClientSessions", "Обновить клиентские сессии")],
      [els.refreshOnvif, tr("refreshOnvifDevices", "Обновить список ONVIF устройств")],
      [els.refreshOnvifCollectors, tr("refreshEventCollectors", "Обновить сборщики событий")],
      [els.refreshOnvifCapabilities, tr("refreshOnvifCapabilities", "Обновить ONVIF возможности")],
      [els.refreshOnvifEvents, tr("refreshEventLog", "Обновить журнал событий")],
      [els.refreshStorageVolumes, tr("refresh", "Обновить")],
      [els.refreshRuntimeTuning, tr("refresh", "Обновить")],
      [els.refreshMultiBitrateStreams, tr("refresh", "Обновить")]
    ].forEach(([button, label]) => setRefreshIconButton(button, label));

    setSquareIconButton(els.newStream, "add", tr("newStream", "Новый поток"));
    setSquareIconButton(els.newMultiBitrateStream, "add", tr("newMultiBitrateStream", "Новый multi-bitrate поток"));
  }

  function token() {
    return sessionStorage.getItem(MANAGEMENT_TOKEN_KEY) || "";
  }

  function clearManagementToken() {
    sessionStorage.removeItem(MANAGEMENT_TOKEN_KEY);
    if (els.tokenInput) els.tokenInput.value = "";
  }

  function applyQueryToken() {
    const url = new URL(window.location.href);
    const tokenKeys = ["token", "management_token", "managementToken"];
    let queryToken = "";
    let changed = false;

    for (const key of tokenKeys) {
      if (!url.searchParams.has(key)) continue;
      queryToken = queryToken || url.searchParams.get(key) || "";
      url.searchParams.delete(key);
      changed = true;
    }

    if (queryToken) {
      sessionStorage.setItem(MANAGEMENT_TOKEN_KEY, queryToken);
    }
    if (changed && window.history && window.history.replaceState) {
      window.history.replaceState({}, document.title, `${url.pathname}${url.search}${url.hash}`);
    }
  }

  function parseAdminHash() {
    const hash = (window.location.hash || "").replace(/^#/, "");
    if (!hash) return { page: "", params: new URLSearchParams() };
    const queryIndex = hash.indexOf("?");
    if (queryIndex === -1) return { page: hash, params: new URLSearchParams() };
    return {
      page: hash.slice(0, queryIndex),
      params: new URLSearchParams(hash.slice(queryIndex + 1))
    };
  }

  function initialRoute() {
    const query = new URLSearchParams(window.location.search);
    const hash = parseAdminHash();
    const streamName = (query.get("stream") || hash.params.get("stream") || "").trim();
    const pageCandidate = streamName ? "main" : hash.page;
    const tabCandidate = query.get("tab") || hash.params.get("tab") || "";
    return {
      page: Object.prototype.hasOwnProperty.call(els.pages, pageCandidate) ? pageCandidate : "main",
      tab: Object.prototype.hasOwnProperty.call(els.panels, tabCandidate)
        ? tabCandidate
        : (streamName ? "manage" : "monitor"),
      streamName
    };
  }

  function updateAdminRoute() {
    if (!window.history || !window.history.replaceState) return;
    const url = new URL(window.location.href);
    if (state.activePage === "main") {
      if (state.selectedName && !state.creatingNew) {
        url.searchParams.set("stream", state.selectedName);
      } else {
        url.searchParams.delete("stream");
      }
      if (state.activeTab && state.activeTab !== "monitor") {
        url.searchParams.set("tab", state.activeTab);
      } else {
        url.searchParams.delete("tab");
      }
      url.hash = "";
    } else {
      url.searchParams.delete("stream");
      url.searchParams.delete("tab");
      url.hash = state.activePage === "main" ? "" : state.activePage;
    }
    window.history.replaceState({}, document.title, `${url.pathname}${url.search}${url.hash}`);
  }

  function apiHeaders(extra = {}) {
    const headers = { accept: "application/json", ...extra };
    const currentToken = token();
    if (currentToken) headers.authorization = `Bearer ${currentToken}`;
    return headers;
  }

  async function api(path, options = {}) {
    const response = await fetch(path, {
      ...options,
      credentials: "same-origin",
      headers: apiHeaders(options.headers || {})
    });
    const text = await response.text();
    let body = text;
    try {
      body = text ? JSON.parse(text) : null;
    } catch (_error) {
      body = text;
    }
    if (!response.ok) {
      const message = apiErrorMessage(body, response.status);
      const error = new Error(message);
      error.status = response.status;
      error.body = body;
      throw error;
    }
    return body;
  }

  function apiErrorMessage(body, status) {
    const code = body && body.error ? String(body.error) : "";

    if (code === "current_admin_password_required") {
      return tr("currentAdminPasswordRequired", "Введите текущий пароль");
    }
    if (code === "current_admin_password_invalid") {
      return tr("currentAdminPasswordInvalid", "Текущий пароль неверен");
    }
    if (code === "current_management_token_required") {
      return tr("currentManagementTokenRequired", "Введите текущий management token");
    }
    if (code === "current_management_token_invalid") {
      return tr("currentManagementTokenInvalid", "Текущий management token неверен");
    }
    if (code === "invalid_stream_name" || (code === "invalid_stream" && String(body && body.reason || "").includes("invalid_name"))) {
      return streamNameValidationMessage();
    }
    if (code === "stream_already_exists") {
      return tr("streamAlreadyExists", "Поток с таким техническим именем уже существует");
    }

    return body && (body.message || body.error) ? body.message || body.error : `HTTP ${status}`;
  }

  async function jsonApi(path, method, payload) {
    return api(path, {
      method,
      headers: { "content-type": "application/json" },
      body: JSON.stringify(payload || {})
    });
  }

  async function loadAdminSession() {
    const data = await api("/api/admin/session");
    state.adminSession = {
      authenticated: data && data.authenticated === true,
      passwordConfigured: data && data.passwordConfigured === true,
      passwordChangeRequired: data && data.passwordChangeRequired === true,
      passwordChangeCurrentPasswordRequired: data
        ? data.passwordChangeCurrentPasswordRequired !== false
        : true
    };
    renderAdminSession();
  }

  function adminDataUnlocked() {
    const session = state.adminSession || {};
    return (session.authenticated === true || session.passwordConfigured !== true) &&
      session.passwordChangeRequired !== true;
  }

  function renderAdminSession() {
    const session = state.adminSession || {};
    const loginRequired = session.passwordConfigured === true && session.authenticated !== true;
    const passwordChangeRequired =
      session.passwordChangeRequired === true && session.authenticated === true;
    const firstRunCurrentPasswordRequired =
      passwordChangeRequired && session.passwordChangeCurrentPasswordRequired !== false;
    const locked = loginRequired || passwordChangeRequired;

    document.body.classList.toggle("admin-auth-locked", locked);

    if (els.adminAuthOverlay) {
      els.adminAuthOverlay.hidden = !locked;
    }
    if (els.adminLoginForm) {
      els.adminLoginForm.hidden = !loginRequired;
    }
    if (els.firstRunPasswordForm) {
      els.firstRunPasswordForm.hidden = !passwordChangeRequired;
    }
    if (els.firstRunPasswordCurrent) {
      const currentPasswordLabel = els.firstRunPasswordCurrent.closest("label");
      els.firstRunPasswordCurrent.required = firstRunCurrentPasswordRequired;
      els.firstRunPasswordCurrent.disabled = passwordChangeRequired && !firstRunCurrentPasswordRequired;
      if (!firstRunCurrentPasswordRequired) {
        els.firstRunPasswordCurrent.value = "";
      }
      if (currentPasswordLabel) {
        currentPasswordLabel.hidden = passwordChangeRequired && !firstRunCurrentPasswordRequired;
      }
    }

    if (els.adminPasswordStatus) {
      els.adminPasswordStatus.textContent = session.passwordChangeRequired
        ? tr("adminPasswordChangeRequired", "Требуется сменить стандартный пароль")
        : session.passwordConfigured
        ? tr("adminPasswordConfigured", "Пароль админ-панели задан")
        : tr("adminPasswordNotConfigured", "Пароль админ-панели не задан");
    }

    if (els.adminLogout) {
      els.adminLogout.hidden = session.authenticated !== true;
    }
  }

  async function loginAdmin(event) {
    event.preventDefault();
    const password = els.adminLoginPassword.value.trim();
    if (!password) throw new Error(tr("enterPassword", "Введите пароль"));
    await jsonApi("/api/admin/login", "POST", { password });
    els.adminLoginPassword.value = "";
    await loadAdminSession();
    if (adminDataUnlocked()) {
      await loadServerVersion();
      await loadLicenseStatus();
      await loadUpdateStatus();
      await loadServerConfig();
      await loadMultiBitrateStreams();
      await loadStreams(true);
      await loadStorageCatalogJobs({ status: "running" });
    }
    toast(tr("signedIn", "Вход выполнен"));
  }

  async function logoutAdmin() {
    await jsonApi("/api/admin/logout", "POST", {});
    clearManagementToken();
    await loadAdminSession();
    toast(tr("signedOut", "Выход выполнен"));
  }

  async function loadServerConfig() {
    const data = await api("/api/config");
    state.serverConfig = data || {};
    renderServerConfig();
  }

  async function loadMultiBitrateStreams() {
    if (state.multiBitrateLoading) return;
    state.multiBitrateLoading = true;
    try {
      const data = await api("/api/config/multi-bitrate-streams");
      const streams = Array.isArray(data && data.multiBitrateStreams) ? data.multiBitrateStreams : [];
      state.multiBitrateStreams = streams.map(normalizeMultiBitrateStream);
      if (
        state.multiBitrateSelectedName &&
        !state.multiBitrateStreams.some((stream) => stream.name === state.multiBitrateSelectedName)
      ) {
        state.multiBitrateSelectedName = state.multiBitrateStreams[0] ? state.multiBitrateStreams[0].name : null;
        state.multiBitrateEditingOriginalName = state.multiBitrateSelectedName;
        state.multiBitrateFormDirty = false;
      }
      renderMultiBitrateStreams();
      renderStreams();
      if (isMultiBitrateStream(selectedStream())) renderSelected();
    } finally {
      state.multiBitrateLoading = false;
      renderMultiBitrateStreams();
    }
  }

  async function loadStorageVolumes() {
    const data = await api("/api/storage/volumes");
    state.storageStatus = data && data.storage ? data.storage : null;
    await loadStorageCatalogJobs({ status: "running", render: false });
    renderStorageVolumes();
    renderSelected();
  }

  async function loadSystemFeatures(options = {}) {
    const now = Date.now();
    if (!options.force && state.systemFeatures && now - state.systemFeaturesLoadedAt < 30_000) {
      applySystemFeatures();
      return state.systemFeatures;
    }

    const data = await api("/api/system/features");
    state.systemFeatures = data && data.features ? data.features : {};
    state.systemFeaturesLoadedAt = Date.now();
    window.SesameDvrSystemFeatures = Object.assign(
      {},
      window.SesameDvrSystemFeatures || {},
      state.systemFeatures
    );
    applySystemFeatures();
    return state.systemFeatures;
  }

  function systemFeatures() {
    return Object.assign({}, window.SesameDvrSystemFeatures || {}, state.systemFeatures || {});
  }

  function runtimeDebugEnabled() {
    const features = systemFeatures();
    return features.debugDiagnostics === true || features.retentionWalDebug === true;
  }

  function applySystemFeatures() {
    if (els.runtimeTuningDetails) els.runtimeTuningDetails.hidden = false;
  }

  async function loadRuntimeTuning(options = {}) {
    await loadSystemFeatures();
    if (options.ifNeeded && state.runtimeTuningLoadedAt > 0) return state.runtimeTuning;

    const data = await api("/api/system/runtime-tuning");
    state.runtimeTuning = data && data.runtimeTuning ? data.runtimeTuning : null;
    state.runtimeTuningLoadedAt = Date.now();
    renderRuntimeTuning();
    return state.runtimeTuning;
  }

  async function saveRuntimeTuning(event) {
    event.preventDefault();
    const values = runtimeTuningPayload();
    if (Object.keys(values).length === 0) {
      throw new Error(tr("runtimeTuningNoChanges", "Нет изменённых runtime-настроек"));
    }

    state.runtimeTuningBusy = true;
    renderRuntimeTuningBusy();
    try {
      const data = await jsonApi("/api/system/runtime-tuning", "PATCH", { values });
      state.runtimeTuning = data && data.runtimeTuning ? data.runtimeTuning : null;
      state.runtimeTuningLoadedAt = Date.now();
      renderRuntimeTuning();
      toast(tr("runtimeTuningApplied", "Runtime-настройки применены"));
    } finally {
      state.runtimeTuningBusy = false;
      renderRuntimeTuningBusy();
    }
  }

  async function resetRuntimeTuning() {
    if (!window.confirm(tr("confirmResetRuntimeTuning", "Сбросить временные runtime-настройки?"))) return;
    state.runtimeTuningBusy = true;
    renderRuntimeTuningBusy();
    try {
      const data = await jsonApi("/api/system/runtime-tuning/reset", "POST", {});
      state.runtimeTuning = data && data.runtimeTuning ? data.runtimeTuning : null;
      state.runtimeTuningLoadedAt = Date.now();
      renderRuntimeTuning();
      toast(tr("runtimeTuningReset", "Runtime-настройки сброшены"));
    } finally {
      state.runtimeTuningBusy = false;
      renderRuntimeTuningBusy();
    }
  }

  async function persistRuntimeTuningStartup() {
    const message = tr(
      "confirmPersistRuntimeTuningStartup",
      "Сохранить текущие runtime-настройки в start-up конфиг? Значения применятся после перезапуска сервиса."
    );
    if (!window.confirm(message)) return;

    state.runtimeTuningBusy = true;
    renderRuntimeTuningBusy();
    try {
      const data = await jsonApi("/api/system/runtime-tuning/persist-startup", "POST", {});
      state.runtimeTuning = data && data.runtimeTuning ? data.runtimeTuning : null;
      state.runtimeTuningLoadedAt = Date.now();
      renderRuntimeTuning();

      const startup = data && data.startupConfig ? data.startupConfig : {};
      const path = startup.path ? `: ${startup.path}` : "";
      toast(tr("runtimeTuningStartupPersisted", "Runtime-настройки сохранены в start-up конфиг") + path);
    } finally {
      state.runtimeTuningBusy = false;
      renderRuntimeTuningBusy();
    }
  }

  async function loadStorageCatalogJobs(options = {}) {
    const params = [];
    if (options.status) params.push(`status=${encodeURIComponent(options.status)}`);
    const query = params.length ? `?${params.join("&")}` : "";
    const data = await api(`/api/storage/catalog-jobs${query}`);
    const jobs = Array.isArray(data && data.storageCatalogJobs) ? data.storageCatalogJobs : [];
    let hasRunning = false;

    jobs.forEach((job) => {
      rememberStorageCatalogJob(job);
      if (job && job.status === "running") hasRunning = true;
    });

    if (options.render !== false) {
      renderStorageVolumes();
      renderSelected();
    }
    if (hasRunning) scheduleStorageCatalogJobPoll();
  }

  async function loadServerVersion() {
    const data = await api("/api/system/version");
    state.serverVersion = data && data.version ? data.version : {};
    renderServerVersion();
  }

  async function loadLicenseStatus() {
    const data = await api("/api/system/license");
    state.licenseStatus = data && data.license ? data.license : {};
    renderLicenseStatus();
  }

  async function renewLicenseNow() {
    if (els.licenseRenewNow) els.licenseRenewNow.disabled = true;
    try {
      const data = await jsonApi("/api/system/license/renew", "POST", {});
      state.licenseStatus = data && data.license ? data.license : {};
      renderLicenseStatus();
      toast("License renewal requested");
    } finally {
      renderLicenseStatus();
    }
  }

  async function loadUpdateStatus(options = {}) {
    try {
      const data = await api("/api/system/update/status?cacheTtlMs=10000");
      const wasAwaitingCompletion = state.updateAwaitingCompletion;
      state.updateStatus = data && data.update ? data.update : {};
      state.updateReconnectError = null;
      state.updateReconnectCount = 0;

      if (systemUpdateRunning(state.updateStatus)) {
        state.updateAwaitingCompletion = true;
        showUpdateProgressPanel();
      }

      renderUpdateStatus();

      if (wasAwaitingCompletion && systemUpdateTerminal(systemUpdateStatusName(state.updateStatus))) {
        await handleUpdateFinished(systemUpdateStatusName(state.updateStatus));
      }

      scheduleUpdateStatusRefresh();
    } catch (error) {
      if (options.allowReconnect && apiUnavailableError(error) && systemUpdatePollingActive()) {
        noteUpdateReconnect(error);
        renderUpdateStatus();
        scheduleUpdateStatusRefresh();
        return;
      }

      throw error;
    }
  }

  async function checkUpdatesNow() {
    if (state.updateChecking || systemUpdatePollingActive()) return;
    state.updateChecking = true;
    renderUpdateStatus();

    try {
      const data = await jsonApi("/api/system/update/check", "POST", {});
      state.updateStatus = data && data.update ? data.update : {};
      renderUpdateStatus();
      toast(systemUpdateCheckToast(state.updateStatus));
    } finally {
      state.updateChecking = false;
      renderUpdateStatus();
      scheduleUpdateStatusRefresh();
    }
  }

  async function startUpdateNow() {
    if (state.updateStarting) return;

    const status = state.updateStatus || {};
    if (!systemUpdateCanStart(status)) throw new Error(systemUpdateStartBlockedMessage(status));
    if (!window.confirm(tr("confirmStartUpdate", "Запустить обновление SesameDVR? Сервис будет перезапущен."))) return;

    state.updateStarting = true;
    state.updateAwaitingCompletion = true;
    showUpdateProgressPanel({ focusSettings: true });
    renderUpdateStatus();

    try {
      const payload = els.updateSkipPreStopDrain && els.updateSkipPreStopDrain.checked
        ? { skipPreStopDrain: true }
        : {};
      const data = await jsonApi("/api/system/update/start", "POST", payload);
      state.updateStatus = data && data.update ? data.update : {};
      state.updateReconnectError = null;
      state.updateReconnectCount = 0;
      renderUpdateStatus();
      toast(tr("updateStarted", "Обновление запущено"));
    } catch (error) {
      if (apiUnavailableError(error)) {
        noteUpdateReconnect(error);
        renderUpdateStatus();
        scheduleUpdateStatusRefresh();
        return;
      }

      state.updateAwaitingCompletion = false;
      throw error;
    } finally {
      state.updateStarting = false;
      renderUpdateStatus();
      scheduleUpdateStatusRefresh();
    }
  }

  async function startHotPatchNow() {
    if (state.updateHotPatchStarting) return;

    const status = state.updateStatus || {};
    if (!systemUpdateHotPatchCanStart(status)) throw new Error(systemUpdateHotPatchBlockedMessage(status));
    if (!window.confirm(tr("confirmStartHotPatch", "Применить BEAM hot patch без перезапуска сервиса?"))) return;

    state.updateHotPatchStarting = true;
    showUpdateProgressPanel({ focusSettings: true });
    renderUpdateStatus();

    try {
      const data = await jsonApi("/api/system/update/hot-patch/start", "POST", { source: "available" });
      const current = state.updateStatus || {};
      state.updateStatus = {
        ...current,
        hotPatchRuntime: data && data.hotPatch ? data.hotPatch : current.hotPatchRuntime
      };
      renderUpdateStatus();
      toast(tr("hotPatchStarted", "Hot patch запущен"));
    } finally {
      state.updateHotPatchStarting = false;
      renderUpdateStatus();
      scheduleUpdateStatusRefresh();
    }
  }

  async function rollbackUpdateNow() {
    if (state.updateRollbackStarting) return;

    const status = state.updateStatus || {};
    if (!systemUpdateRollbackCanStart(status)) throw new Error(systemUpdateRollbackBlockedMessage(status));
    if (!window.confirm(tr("confirmRollbackUpdate", "Откатиться на предыдущую версию SesameDVR? Сервис будет перезапущен."))) return;

    state.updateRollbackStarting = true;
    state.updateAwaitingCompletion = true;
    showUpdateProgressPanel({ focusSettings: true });
    renderUpdateStatus();

    try {
      const data = await jsonApi("/api/system/update/rollback", "POST", {});
      state.updateStatus = data && data.update ? data.update : {};
      state.updateReconnectError = null;
      state.updateReconnectCount = 0;
      renderUpdateStatus();
      toast(tr("updateRollbackStarted", "Откат запущен"));
    } catch (error) {
      if (apiUnavailableError(error)) {
        noteUpdateReconnect(error);
        renderUpdateStatus();
        scheduleUpdateStatusRefresh();
        return;
      }

      state.updateAwaitingCompletion = false;
      throw error;
    } finally {
      state.updateRollbackStarting = false;
      renderUpdateStatus();
      scheduleUpdateStatusRefresh();
    }
  }

  async function handleUpdateFinished(statusName) {
    state.updateAwaitingCompletion = false;
    state.updateReconnectError = null;
    state.updateReconnectCount = 0;

    if (statusName === "success" || statusName === "current" || statusName === "skipped") {
      await loadServerVersion().catch(() => {});
      await loadLicenseStatus().catch(() => {});
      toast(tr("updateCompletedReloading", "Обновление завершено, страница будет перезагружена"));
      scheduleUpdateSuccessReload();
      return;
    }

    if (statusName === "failed" || statusName === "error") {
      toast(tr("updateFailed", "Обновление не удалось"));
    }
  }

  function scheduleUpdateSuccessReload() {
    if (state.updateReloadScheduled) return;
    state.updateReloadScheduled = true;
    state.updateReloadReadyChecks = 0;
    state.updateReloadError = null;
    window.clearTimeout(state.updateRefreshTimer);
    state.updateRefreshTimer = null;
    renderUpdateStatus();
    window.setTimeout(() => {
      waitForUpdateReloadReady().catch((error) => {
        state.updateReloadScheduled = false;
        state.updateReloadError = error;
        renderUpdateStatus();
        toast(error.message || String(error));
      });
    }, UPDATE_SUCCESS_RELOAD_DELAY_MS);
  }

  async function waitForUpdateReloadReady() {
    const expiresAt = Date.now() + UPDATE_RELOAD_READY_TIMEOUT_MS;
    let readyChecks = 0;

    while (Date.now() <= expiresAt) {
      try {
        await assertUpdateReloadReady();
        readyChecks += 1;
        state.updateReloadReadyChecks = readyChecks;
        state.updateReloadError = null;
        renderUpdateStatus();

        if (readyChecks >= UPDATE_RELOAD_READY_REQUIRED_SUCCESSES) {
          window.location.reload();
          return;
        }
      } catch (error) {
        readyChecks = 0;
        state.updateReloadReadyChecks = 0;
        state.updateReloadError = error;
        renderUpdateStatus();
      }

      await sleep(UPDATE_RELOAD_READY_CHECK_MS);
    }

    throw new Error(tr("updateReloadReadinessTimeout", "Сервис не стал готов к безопасной перезагрузке страницы"));
  }

  async function assertUpdateReloadReady() {
    const response = await fetch(updateReloadReadinessPath(), {
      cache: "no-store",
      credentials: "same-origin",
      headers: { accept: "text/html" }
    });

    if (!response.ok) throw new Error(`HTTP ${response.status}`);

    const body = await response.text();
    if (!body || !body.includes("<html")) {
      throw new Error(tr("updateReloadReadinessInvalid", "Страница админки ещё не готова"));
    }
  }

  function updateReloadReadinessPath() {
    const url = new URL(window.location.href);
    url.hash = "";
    url.searchParams.set("_update_ready", String(Date.now()));
    return `${url.pathname}${url.search}`;
  }

  function sleep(ms) {
    return new Promise((resolve) => window.setTimeout(resolve, ms));
  }

  function showUpdateProgressPanel(options = {}) {
    if (els.updateDetailsToggle) els.updateDetailsToggle.open = true;
    if (options.focusSettings && state.activePage !== "settings") switchPage("settings");
  }

  function noteUpdateReconnect(error) {
    state.updateReconnectError = error;
    state.updateReconnectCount += 1;
    state.updateAwaitingCompletion = true;
    showUpdateProgressPanel();
  }

  function dismissUpdateBanner() {
    const buildId = systemUpdateLatestBuildId(state.updateStatus);
    if (buildId) window.localStorage.setItem(UPDATE_BANNER_DISMISSED_KEY, buildId);
    renderUpdateBanner();
  }

  function renderUpdateStatus() {
    const status = state.updateStatus || {};
    const launcher = status.launcher || {};
    const launcherState = launcher.state || {};
    const statusName = systemUpdateStatusName(status);

    if (els.updateStatusBadge) {
      els.updateStatusBadge.textContent = systemUpdateStatusLabel(statusName);
      els.updateStatusBadge.className = `update-status-badge ${systemUpdateStatusClass(statusName)}`;
      els.updateStatusBadge.title = systemUpdateErrorLabel(status.error || launcher.startError);
    }

    const polling = systemUpdatePollingActive(status);
    const startDisabled = !systemUpdateCanStart(status) || state.updateStarting;
    const startText = systemUpdateRunning(status)
      ? tr("updatingEllipsis", "Обновляется...")
      : state.updateStarting
        ? tr("startingEllipsis", "Запуск...")
        : tr("refresh", "Обновить");
    const startTitle = systemUpdateStartTitle(status);

    [els.updateStart, els.updateBannerStart].forEach((button) => {
      if (!button) return;
      button.disabled = startDisabled;
      button.textContent = startText;
      button.title = startTitle;
    });

    if (els.updateHotPatchStart) {
      els.updateHotPatchStart.disabled =
        !systemUpdateHotPatchCanStart(status) || state.updateHotPatchStarting;
      els.updateHotPatchStart.textContent =
        systemUpdateHotPatchRunning(status)
          ? tr("hotPatchApplyingEllipsis", "Применяется...")
          : state.updateHotPatchStarting
            ? tr("startingEllipsis", "Запуск...")
            : tr("hotPatchUpdate", "Обновить без перезапуска");
      els.updateHotPatchStart.title = systemUpdateHotPatchTitle(status);
    }

    if (els.updateCheckNow) {
      els.updateCheckNow.disabled = state.updateChecking || polling;
      els.updateCheckNow.textContent = state.updateChecking
        ? tr("checkingEllipsis", "Проверка...")
        : tr("check", "Проверить");
    }

    if (els.updateSkipPreStopDrain) {
      els.updateSkipPreStopDrain.disabled = startDisabled || polling;
    }

    if (els.updateRollback) {
      els.updateRollback.disabled = !systemUpdateRollbackCanStart(status) || state.updateRollbackStarting;
      els.updateRollback.textContent = state.updateRollbackStarting
        ? tr("startingEllipsis", "Запуск...")
        : tr("rollback", "Откатить");
      els.updateRollback.title = systemUpdateRollbackTitle(status);
    }

    if (els.updateStatusSummary) {
      const summaryRows = [
        [tr("currentVersion", "Текущая версия"), systemUpdateBuildLabel(status.current)],
        [tr("availableVersion", "Доступная версия"), systemUpdateBuildLabel(status.latest)],
        ["Hot patch", systemUpdateHotPatchLabel(status.hotPatch, status.hotPatchRuntime)],
        [tr("reason", "Причина"), systemUpdateAvailableReasonLabel(status.availableReason)],
        [tr("checkedAt", "Проверено"), formatIsoDateTime(status.checkedAt)],
        ["Launcher", systemUpdateLauncherLabel(launcher, status)],
        [tr("connection", "Соединение"), systemUpdateReconnectLabel()],
        [tr("error", "Ошибка"), systemUpdateErrorLabel(state.updateReloadError || status.error || launcher.startError)]
      ].filter(([, value]) => value != null && value !== "" && value !== "-");

      if (summaryRows.length === 0) {
        summaryRows.push([tr("status", "Статус"), systemUpdateStatusLabel(statusName)]);
      }

      renderStatusRows(els.updateStatusSummary, summaryRows, "update-status-row");
    }

    if (els.updateStatusDetails) {
      const rows = [
        [tr("host", "Хост"), systemUpdateHostLabel(status.host)],
        ["Unit", launcher.unit || ""],
        ["Systemd", systemUpdateSystemdLabel(launcher.systemd)],
        ["Hot patch runtime", systemUpdateHotPatchRuntimeLabel(status.hotPatchRuntime)],
        ["Hot patch modules", systemUpdateHotPatchModulesLabel(status.hotPatch || status.hotPatchRuntime)],
        ["Hot patch quiesce", systemUpdateHotPatchQuiesceLabel(status.hotPatch || status.hotPatchRuntime)],
        ["Hot patch duration", formatDurationMs(status.hotPatchRuntime && status.hotPatchRuntime.durationMs)],
        [tr("startedAt", "Запущено"), formatNonZeroIsoDateTime(launcherState.startedAt)],
        [tr("finishedAt", "Завершено"), formatNonZeroIsoDateTime(launcherState.finishedAt)],
        [tr("exitCode", "Код выхода"), launcherState.exitCode == null ? "" : launcherState.exitCode]
      ].filter(([, value]) => value != null && value !== "" && value !== "-");

      renderStatusRows(els.updateStatusDetails, rows, "update-status-row");
    }

    renderUpdateLog(launcher.logTail || "", polling);

    renderUpdateBanner();
  }

  function renderUpdateLog(logTail, polling) {
    const hasLog = Boolean(logTail.trim());
    if (els.updateLogPanel) {
      els.updateLogPanel.hidden = !hasLog && !polling;
    }
    if (!els.updateLogTail) return;

    const text = logTail
      ? localizeLogTimestamps(logTail)
      : tr("waitingForUpdateLog", "Ожидание вывода сервиса обновления...");

    if (logTail !== state.updateLastLogTail || els.updateLogTail.textContent !== text) {
      state.updateLastLogTail = logTail;
      els.updateLogTail.textContent = text;
      if (state.updateLogAutoScroll) {
        els.updateLogTail.scrollTop = els.updateLogTail.scrollHeight;
      }
    } else if (state.updateLogAutoScroll) {
      els.updateLogTail.scrollTop = els.updateLogTail.scrollHeight;
    }
  }

  function renderUpdateBanner() {
    if (!els.updateBanner) return;

    const status = state.updateStatus || {};
    const latestBuildId = systemUpdateLatestBuildId(status);
    const dismissedBuildId = storageValue(window.localStorage, UPDATE_BANNER_DISMISSED_KEY);
    const visible = systemUpdateAvailable(status) && latestBuildId && dismissedBuildId !== latestBuildId;

    els.updateBanner.hidden = !visible;
    if (!visible) return;

    if (els.updateBannerTitle) {
      els.updateBannerTitle.textContent = status.availableReason === "anchor_required"
        ? tr("licenseAnchorRequired", "Требуется license anchor")
        : tr("newVersionAvailable", "Доступна новая версия");
    }
    if (els.updateBannerText) {
      const currentBuildId = status.current && status.current.buildId
        ? status.current.buildId
        : tr("currentVersionShort", "текущая");
      els.updateBannerText.textContent = status.availableReason === "anchor_required"
        ? tr("licenseAnchorRequiredBannerText", "Сейчас {current}; для этой версии нужно установить персональный license anchor.", {
          current: currentBuildId
        })
        : tr("newVersionBannerText", "Сейчас {current}, доступна {latest}.", {
          current: currentBuildId,
          latest: latestBuildId
        });
    }
  }

  function systemUpdateAvailable(status) {
    return status && status.available === true;
  }

  function systemUpdateRunning(status) {
    const launcher = status && status.launcher ? status.launcher : {};
    return launcher.running === true || launcher.status === "running";
  }

  function systemUpdatePollingActive(status = state.updateStatus) {
    return state.updateAwaitingCompletion === true ||
      state.updateReloadScheduled === true ||
      systemUpdateHotPatchRunning(status) ||
      systemUpdateRunning(status);
  }

  function systemUpdateTerminal(statusName) {
    return ["current", "success", "skipped", "failed", "error"].includes(statusName);
  }

  function systemUpdateCanStart(status) {
    const launcher = status && status.launcher ? status.launcher : {};
    return systemUpdateAvailable(status) &&
      launcher.configured === true &&
      !systemUpdateRunning(status) &&
      !systemUpdateHotPatchRunning(status) &&
      state.updateAwaitingCompletion !== true;
  }

  function systemUpdateRollbackCanStart(status) {
    const rollback = status && status.rollback ? status.rollback : {};
    return rollback.configured === true &&
      rollback.available === true &&
      !systemUpdateRunning(status) &&
      !systemUpdateHotPatchRunning(status) &&
      state.updateAwaitingCompletion !== true;
  }

  function systemUpdateHotPatchRunning(status) {
    const runtime = status && status.hotPatchRuntime ? status.hotPatchRuntime : {};
    return runtime.running === true || runtime.status === "running";
  }

  function systemUpdateHotPatchAvailable(status) {
    const patch = status && status.hotPatch ? status.hotPatch : null;
    return Boolean(patch && patch.artifactType === "beam_hot_patch" && patch.manifestJsonUrl);
  }

  function systemUpdateHotPatchCanStart(status) {
    return systemUpdateHotPatchAvailable(status) &&
      !systemUpdateRunning(status) &&
      !systemUpdateHotPatchRunning(status) &&
      state.updateAwaitingCompletion !== true;
  }

  function systemUpdateStatusName(status) {
    const launcher = status && status.launcher ? status.launcher : {};
    if (state.updateReloadScheduled) return "reconnecting";
    if (state.updateReconnectError && systemUpdatePollingActive(status)) return "reconnecting";
    if (systemUpdateRunning(status)) {
      return launcher.status && launcher.status !== "running" ? launcher.status : "running";
    }
    if (systemUpdateStaleLauncherFailure(status)) return status.status;
    if (launcher.status === "failed") return "failed";
    if (launcher.status === "success" && status && status.status === "current") return "current";
    return status && status.status ? status.status : "unknown";
  }

  function systemUpdateStatusLabel(status) {
    if (status === "available") return tr("updateStatusAvailable", "доступно");
    if (status === "current") return tr("updateStatusCurrent", "актуально");
    if (status === "running") return tr("updateStatusRunning", "обновляется");
    if (status === "resolving") return tr("updateStatusResolving", "подбор artifact");
    if (status === "downloading") return tr("updateStatusDownloading", "скачивание");
    if (status === "preflight") return "preflight";
    if (status === "draining") return tr("updateStatusDraining", "очистка очереди удаления");
    if (status === "installing") return tr("updateStatusInstalling", "установка");
    if (status === "restarting") return tr("updateStatusRestarting", "рестарт");
    if (status === "reconnecting") return tr("updateStatusReconnecting", "ожидание сервиса");
    if (status === "rollback") return tr("updateStatusRollback", "откат");
    if (status === "skipped") return tr("updateStatusSkipped", "пропущено");
    if (status === "success") return tr("updateStatusSuccess", "успешно");
    if (status === "failed") return tr("updateStatusFailed", "ошибка");
    if (status === "unsupported_host") return tr("updateStatusUnsupportedHost", "не поддерживается");
    if (status === "error") return tr("updateStatusFailed", "ошибка");
    if (status === "unknown_current") return tr("updateStatusUnknownCurrent", "неизвестна текущая");
    return tr("unknown", "неизвестно");
  }

  function systemUpdateAvailableReasonLabel(reason) {
    if (reason === "anchor_required") return tr("licenseAnchorRequiredShort", "нужен license anchor");
    if (reason === "new_build") return "";
    return "";
  }

  function systemUpdateStatusClass(status) {
    if (status === "current" || status === "success" || status === "skipped") return "is-good";
    if (
      status === "available" ||
      status === "running" ||
      status === "resolving" ||
      status === "downloading" ||
      status === "preflight" ||
      status === "draining" ||
      status === "installing" ||
      status === "restarting" ||
      status === "reconnecting" ||
      status === "rollback" ||
      status === "unknown_current"
    ) return "is-warn";
    if (status === "error" || status === "failed" || status === "unsupported_host") return "is-bad";
    return "is-neutral";
  }

  function systemUpdateCheckToast(status) {
    if (systemUpdateAvailable(status) && status.availableReason === "anchor_required") {
      return tr("licenseAnchorRequired", "Требуется license anchor");
    }
    if (systemUpdateAvailable(status)) return tr("newVersionAvailable", "Доступна новая версия");
    if (status && status.status === "current") return tr("installedCurrentVersion", "Установлена актуальная версия");
    if (status && status.status === "unsupported_host") {
      return tr("noSuitableArtifact", "Для этого сервера нет подходящего artifact");
    }
    if (status && status.status === "error") {
      return systemUpdateErrorLabel(status.error) || tr("updateCheckFailed", "Проверка обновлений не удалась");
    }
    return tr("updateCheckCompleted", "Проверка обновлений завершена");
  }

  function systemUpdateStartBlockedMessage(status) {
    const launcher = status && status.launcher ? status.launcher : {};
    if (systemUpdateRunning(status) || systemUpdatePollingActive(status)) {
      return tr("updateAlreadyRunning", "Обновление уже выполняется");
    }
    if (!systemUpdateAvailable(status)) return tr("noNewVersionFound", "Новая версия не найдена");
    if (launcher.configured !== true) return tr("updateLauncherNotConfigured", "Launcher обновления не настроен");
    return tr("updateUnavailable", "Обновление сейчас недоступно");
  }

  function systemUpdateHotPatchBlockedMessage(status) {
    if (systemUpdateRunning(status) || systemUpdateHotPatchRunning(status)) {
      return tr("updateAlreadyRunning", "Обновление уже выполняется");
    }
    if (!systemUpdateHotPatchAvailable(status)) {
      return tr("hotPatchUnavailable", "Hot patch для текущей версии недоступен");
    }
    return tr("updateUnavailable", "Обновление сейчас недоступно");
  }

  function systemUpdateRollbackBlockedMessage(status) {
    const rollback = status && status.rollback ? status.rollback : {};
    if (systemUpdateRunning(status) || systemUpdatePollingActive(status)) {
      return tr("updateAlreadyRunning", "Обновление уже выполняется");
    }
    if (rollback.configured !== true) return tr("updateRollbackNotConfigured", "Откат обновления не настроен");
    if (rollback.available !== true) return tr("updateRollbackUnavailable", "Предыдущая версия недоступна");
    return tr("updateUnavailable", "Обновление сейчас недоступно");
  }

  function systemUpdateStartTitle(status) {
    return systemUpdateCanStart(status)
      ? tr("startUpdateViaSystemd", "Запустить обновление через systemd")
      : systemUpdateStartBlockedMessage(status);
  }

  function systemUpdateHotPatchTitle(status) {
    return systemUpdateHotPatchCanStart(status)
      ? tr("startHotPatchWithoutRestart", "Применить BEAM hot patch без рестарта сервиса")
      : systemUpdateHotPatchBlockedMessage(status);
  }

  function systemUpdateRollbackTitle(status) {
    return systemUpdateRollbackCanStart(status)
      ? tr("rollbackToPreviousVersion", "Откатиться на предыдущую версию")
      : systemUpdateRollbackBlockedMessage(status);
  }

  function systemUpdateBuildLabel(build) {
    if (!build) return "";
    return [build.buildId, systemUpdateTargetLabel(build.target)].filter(Boolean).join(" · ");
  }

  function systemUpdateHotPatchLabel(patch, runtime) {
    const runtimeLabel = systemUpdateHotPatchRuntimeLabel(runtime);
    if (patch && patch.patchId) {
      const target = patch.toBuildId ? ` -> ${patch.toBuildId}` : "";
      return [patch.patchId + target, runtimeLabel].filter(Boolean).join(" · ");
    }
    return runtimeLabel;
  }

  function systemUpdateHotPatchRuntimeLabel(runtime) {
    if (!runtime) return "";
    const status = runtime.status || "";
    const stage = runtime.stage || "";
    const error = systemUpdateErrorLabel(runtime.error);
    return [status, stage, error].filter(Boolean).join(" · ");
  }

  function systemUpdateHotPatchModulesLabel(patch) {
    const modules = patch && (patch.modules || patch.loadedModules);
    if (!Array.isArray(modules) || modules.length === 0) return "";
    return modules.map((module) => {
      if (typeof module === "string") return module;
      return module.moduleName || module.name || module.module || "";
    }).filter(Boolean).join(", ");
  }

  function systemUpdateHotPatchQuiesceLabel(patch) {
    const quiesce = patch && (patch.requiresQuiesce || patch.quiesce || patch.quiescedSubsystems);
    return Array.isArray(quiesce) ? quiesce.filter(Boolean).join(", ") : "";
  }

  function systemUpdateHostLabel(host) {
    if (!host) return "";
    return [host.prettyName || host.os, host.version, host.arch].filter(Boolean).join(" · ");
  }

  function systemUpdateTargetLabel(target) {
    if (!target) return "";
    return [target.os, target.version, target.arch].filter(Boolean).join(" ");
  }

  function systemUpdateLauncherLabel(launcher, updateStatus = null) {
    if (!launcher) return "";
    if (launcher.configured !== true) return tr("notConfigured", "не настроен");
    if (systemUpdateStaleLauncherFailure(updateStatus)) {
      return systemUpdateStatusLabel(updateStatus.status || "current");
    }
    return systemUpdateStatusLabel(launcher.status || "unknown");
  }

  function systemUpdateStaleLauncherFailure(status) {
    const launcher = status && status.launcher ? status.launcher : {};
    const state = launcher.state || {};
    const currentBuildId = status && status.current ? status.current.buildId : "";
    const failedBuildId = state.buildId || (state.plan && state.plan.target && state.plan.target.buildId) || "";

    // A failed systemd launcher state can survive a later successful repair/install.
    // If the runtime checker already confirms that this exact build is current, the
    // old launcher failure is historical detail, not the active update status.
    return launcher.status === "failed" &&
      status &&
      status.status === "current" &&
      currentBuildId &&
      failedBuildId === currentBuildId;
  }

  function systemUpdateSystemdLabel(systemd) {
    if (!systemd) return "";
    return [
      systemd.loadState,
      systemd.activeState,
      systemd.subState,
      systemd.result,
      systemd.execMainStatus == null ? "" : `exit ${systemd.execMainStatus}`
    ].filter(Boolean).join(" · ");
  }

  function systemUpdateReconnectLabel() {
    if (state.updateReloadScheduled) {
      const checks = state.updateReloadReadyChecks > 0
        ? ` ${state.updateReloadReadyChecks}/${UPDATE_RELOAD_READY_REQUIRED_SUCCESSES}`
        : "";
      return `${tr("waitingForReloadReadiness", "ожидание готовности страницы")}${checks}`;
    }
    if (!state.updateReconnectError) return "";
    const count = state.updateReconnectCount > 1 ? ` #${state.updateReconnectCount}` : "";
    return `${tr("waitingForServiceRestart", "ожидание рестарта сервиса")}${count}`;
  }

  function systemUpdateLatestBuildId(status) {
    return status && status.latest && status.latest.buildId ? status.latest.buildId : "";
  }

  function systemUpdateErrorLabel(error) {
    if (!error) return "";
    if (typeof error === "string") return error;
    if (typeof error === "object") {
      const code = error.code || error.error || "";
      const message = error.message || error.reason || error.output || "";
      return [code, message].filter(Boolean).join(": ");
    }
    return String(error);
  }

  function apiUnavailableError(error) {
    if (!error) return false;
    if (error.status === 502 || error.status === 503 || error.status === 504) return true;
    if (error.status) return false;
    const message = String(error.message || error || "").toLowerCase();
    return error instanceof TypeError ||
      message.includes("failed to fetch") ||
      message.includes("networkerror") ||
      message.includes("load failed");
  }

  function scheduleUpdateStatusRefresh() {
    window.clearTimeout(state.updateRefreshTimer);
    state.updateRefreshTimer = null;
    if (!systemUpdatePollingActive()) return;

    state.updateRefreshTimer = window.setTimeout(() => {
      if (!document.hidden && adminDataUnlocked()) {
        loadUpdateStatus({ allowReconnect: true }).catch((error) => {
          if (apiUnavailableError(error) && systemUpdatePollingActive()) {
            noteUpdateReconnect(error);
            renderUpdateStatus();
            scheduleUpdateStatusRefresh();
            return;
          }
          toast(error.message || String(error));
          scheduleUpdateStatusRefresh();
        });
      } else {
        scheduleUpdateStatusRefresh();
      }
    }, state.updateReconnectError ? UPDATE_RECONNECT_REFRESH_MS : UPDATE_STATUS_REFRESH_MS);
  }

  function renderServerVersion() {
    if (!els.serverVersion) return;
    const version = state.serverVersion || {};
    const commit = version.commit || "";
    const appVersion = version.appVersion || "";
    const date = formatVersionDate(version.commitDate);
    const dirty = version.dirty ? "+" : "";
    const label = commit ? `${commit}${dirty}` : appVersion ? `v${appVersion}` : "";

    els.serverVersion.textContent = label ? `${label}${date ? ` · ${date}` : ""}` : "";
    els.serverVersion.title = versionTitle(version);
  }

  function versionTitle(version) {
    const target = version.target || {};
    const runtime = version.runtime || {};
    const rows = [
      ["App", version.appVersion],
      ["Commit", version.commitSha || version.commit],
      ["Build ID", version.buildId],
      ["Channel", version.channel],
      ["Protected", typeof version.protected === "boolean" ? String(version.protected) : ""],
      ["Target", [target.os, target.arch, target.otp].filter(Boolean).join(" ")],
      ["Native NIF", [runtime.nifName, runtime.nifTarget, runtime.nifSha256].filter(Boolean).join(" ")],
      ["License key", version.licensePublicKeyId || version.licensePublicKeySha256],
      ["Commit date", version.commitDate],
      ["Branch", version.branch],
      ["Generated", version.generatedAt],
      ["Source", version.source]
    ].filter(([, value]) => value != null && value !== "");

    return rows.map(([label, value]) => `${label}: ${value}`).join("\n");
  }

  function renderLicenseStatus() {
    const badge = els.licenseStatusBadge;
    const summary = els.licenseStatusSummary;
    const details = els.licenseStatusDetails;
    const status = state.licenseStatus || {};
    const license = status.license || {};
    const lease = status.lease || {};
    const renewal = status.renewal || {};
    const limits = licenseEffectiveLimits(license, lease);

    if (badge) {
      const statusName = status.status || "unknown";
      badge.textContent = licenseStatusLabel(statusName);
      badge.className = `license-status-badge ${licenseStatusClass(statusName)}`;
      badge.title = status.error && status.error.message ? status.error.message : "";
    }

    if (els.licenseRenewNow) {
      const canRenew = renewal.enabled === true && license.trusted === true;
      els.licenseRenewNow.disabled = !canRenew;
      els.licenseRenewNow.title = canRenew
        ? "Request license lease renewal now"
        : "Online license renewal is not configured";
    }
    applyLicensedFeatureVisibility();

    const summaryRows = [
      [tr("customer", "Клиент"), license.trusted ? license.customerId : ""],
      [tr("server", "Сервер"), license.trusted ? license.serverName : ""],
      [tr("licenseValidUntil", "Действует до"), license.trusted ? formatIsoDateTime(license.expiresAt) : ""],
      [tr("streams", "Потоки"), licenseStreamLimitLabel(limits)],
      [tr("clientUsers", "Клиенты"), licenseClientLimitLabel(limits)],
      [tr("retention", "Retention"), licenseRetentionLimitLabel(limits)],
      [tr("lease", "Lease"), lease.status ? licenseLeaseSummary(lease) : ""],
      [
        "Fingerprint",
        license.trusted ? licenseMatchLabel(license.fingerprintMatched) : shortFingerprint(status.fingerprint),
        status.fingerprint
      ],
      [tr("renewal", "Обновление"), licenseRenewalSummary(renewal)],
      [tr("error", "Ошибка"), status.error && status.error.message ? status.error.message : ""]
    ].filter(([, value]) => value != null && value !== "");

    if (summaryRows.length === 0) {
      summaryRows.push([tr("status", "Статус"), licenseStatusLabel(status.status || "unknown")]);
    }

    if (summary) renderStatusRows(summary, summaryRows, "license-status-row");

    if (!details) return;

    const rows = [
      ["ID", license.trusted ? license.licenseId : ""],
      ["Customer", license.trusted ? license.customerId : ""],
      ["Server", license.trusted ? license.serverName : ""],
      ["Key", license.trusted ? license.keyId : ""],
      ["Expires", license.trusted ? formatOptionalIsoDateTime(license.expiresAt) : "", license.expiresAt],
      ["Features", license.trusted ? licenseFeatureLabel(license.features) : ""],
      [tr("maxStreams", "Max streams"), licenseLimitValue(limits, "maxStreams")],
      [tr("runningStreams", "Running streams"), licenseRunningStreamCount()],
      [tr("maxClientUsers", "Max client users"), licenseClientLimitValue(limits)],
      [tr("activeClientUsers", "Active client users"), licenseActiveClientCount()],
      [tr("retentionDays", "Retention days"), licenseLimitValue(limits, "retentionDays")],
      ["Limits", licenseLimitsLabel(limits)],
      ["Fingerprint", shortFingerprint(status.fingerprint), status.fingerprint],
      ["Match", license.trusted ? licenseMatchLabel(license.fingerprintMatched) : ""],
      ["Artifact", license.trusted ? licenseArtifactLabel(license.artifactMatched) : ""],
      ["Lease", lease.status ? licenseStatusLabel(lease.status) : ""],
      ["Activation", lease.lease && lease.lease.activationId ? lease.lease.activationId : ""],
      ["Lease until", formatOptionalIsoDateTime(lease.validUntil), lease.validUntil],
      ["Grace until", formatOptionalIsoDateTime(lease.graceUntil), lease.graceUntil],
      ["Renewal", renewal.status ? renewalStatusLabel(renewal.status) : ""],
      ["Last renewal", formatOptionalIsoDateTime(renewal.lastSuccessAt), renewal.lastSuccessAt],
      ["Next renewal", formatOptionalIsoDateTime(renewal.nextAttemptAt), renewal.nextAttemptAt],
      ["Renewal failures", renewal.failureCount ? renewal.failureCount : ""],
      ["Renewal error", renewalErrorLabel(renewal.lastError)],
      ["Error", status.error && status.error.message ? status.error.message : ""]
    ].filter(([, value]) => value != null && value !== "");

    renderStatusRows(details, rows, "license-status-row");
  }

  function renderStatusRows(container, rows, rowClass) {
    container.replaceChildren();

    rows.forEach(([label, value, title]) => {
      const row = document.createElement("div");
      row.className = rowClass;

      const labelEl = document.createElement("span");
      labelEl.textContent = label;

      const valueEl = document.createElement("strong");
      valueEl.textContent = String(value);
      if (title) valueEl.title = String(title);

      row.append(labelEl, valueEl);
      container.appendChild(row);
    });
  }

  function licenseLeaseSummary(lease) {
    const status = licenseStatusLabel(lease.status);
    const validUntil = formatIsoDateTime(lease.validUntil);
    const graceUntil = formatIsoDateTime(lease.graceUntil);
    if (lease.validUntil) return tr("licenseLeaseUntil", "{status} до {value}", { status, value: validUntil });
    if (lease.graceUntil) return tr("licenseLeaseGraceUntil", "{status}, grace до {value}", { status, value: graceUntil });
    return status;
  }

  function licenseRenewalSummary(renewal) {
    const parts = [];
    if (renewal.status) parts.push(renewalStatusLabel(renewal.status));
    if (renewal.nextAttemptAt) {
      parts.push(tr("nextRenewalShort", "след. {value}", { value: formatIsoDateTime(renewal.nextAttemptAt) }));
    }
    if (renewal.failureCount) {
      parts.push(tr("failureCount", "{count} ошибок", { count: renewal.failureCount }));
    }
    if (renewal.lastError) parts.push(renewalErrorLabel(renewal.lastError));
    return parts.join(" / ");
  }

  function licenseStatusLabel(status) {
    if (status === "valid") return "valid";
    if (status === "grace") return "grace";
    if (status === "error") return "error";
    if (status === "attempting") return "renewing";
    if (status === "not_configured") return "not configured";
    if (status === "missing") return "missing";
    if (status === "invalid") return "invalid";
    if (status === "not_required") return "not required";
    return "unknown";
  }

  function licenseStatusClass(status) {
    if (status === "valid") return "is-good";
    if (status === "not_required") return "is-neutral";
    return "is-bad";
  }

  function licenseMatchLabel(value) {
    if (value === true) return "yes";
    if (value === false) return "no";
    return "";
  }

  function licenseArtifactLabel(value) {
    if (value === true) return "allowed";
    if (value === false) return "blocked";
    return "";
  }

  function licenseFeatureLabel(value) {
    if (Array.isArray(value)) return value.join(", ");
    if (value && typeof value === "object") return Object.keys(value).join(", ");
    return "";
  }

  function licenseEffectiveFeatures(license, lease) {
    const leaseFeatures = lease && lease.lease && lease.lease.features;
    if (Array.isArray(leaseFeatures) || (leaseFeatures && typeof leaseFeatures === "object")) return leaseFeatures;
    if (license && (Array.isArray(license.features) || (license.features && typeof license.features === "object"))) {
      return license.features;
    }
    return null;
  }

  function licenseFeatureEnabled(feature) {
    const status = state.licenseStatus || {};
    if (Object.keys(status).length === 0) return true;
    if (status.status === "not_required" || (status.offline && status.offline.status === "not_required")) return true;
    if (status.effective && status.effective.valid === false) return false;

    const features = licenseEffectiveFeatures(status.license || {}, status.lease || {});
    if (Array.isArray(features)) return features.includes(feature);
    if (features && typeof features === "object") {
      const value = features[feature];
      return value === true || value === "true" || value === 1 || value === "1";
    }
    return false;
  }

  function licenseStatusLoaded() {
    return state.licenseStatus !== null;
  }

  function licenseFeatureError(feature) {
    return licenseFeatureEnabled(feature)
      ? ""
      : tr("licenseFeatureDisabled", "Функция отключена лицензией: {feature}", { feature });
  }

  function agentCapabilityEnabled(agent, capabilities) {
    if (!agent || agent.enabled === false) return false;
    const available = Array.isArray(agent.capabilities) ? agent.capabilities : [];
    return capabilities.some((capability) => available.includes(capability));
  }

  function agentCapabilityError(agent, capabilities) {
    if (!agent) return tr("agentNotSelected", "Агент не выбран");
    if (agent.enabled === false) return tr("agentDisabled", "Агент отключён");
    return agentCapabilityEnabled(agent, capabilities)
      ? ""
      : tr("agentCapabilityDisabled", "Capability агента не разрешает команду: {capability}", {
          capability: capabilities[0] || "-"
        });
  }

  function agentCommandCapabilities(command) {
    switch (command) {
      case "start_media":
      case "stop_media":
      case "restart_media":
        return ["rtmp_push", "srt_push", "media"];
      case "scan_onvif":
      case "start_onvif_events":
      case "stop_onvif_events":
        return ["onvif_events"];
      case "collect_diagnostics":
        return ["diagnostics"];
      case "update_agent_config":
      case "update_camera_config":
      case "delete_camera_config":
        return ["camera_config"];
      default:
        return [];
    }
  }

  function setSystemOperationMessage(element, key, message) {
    if (!element) return;
    if (message) {
      element.hidden = false;
      element.dataset.systemMessage = key;
      element.textContent = message;
      return;
    }

    if (element.dataset.systemMessage === key) {
      element.hidden = true;
      element.textContent = "";
      delete element.dataset.systemMessage;
    }
  }

  function applyLicensedFeatureVisibility() {
    const onvifAllowed = licenseFeatureEnabled("onvif");
    const edgeAgentAllowed = licenseFeatureEnabled("edge_agent");
    const onvifNav = Array.from(els.topNavItems || []).find((item) => item.dataset.page === "onvif");
    const agentsNav = Array.from(els.topNavItems || []).find((item) => item.dataset.page === "agents");

    if (onvifNav) {
      onvifNav.hidden = !onvifAllowed;
      onvifNav.disabled = !onvifAllowed;
      onvifNav.setAttribute("aria-disabled", onvifAllowed ? "false" : "true");
    }
    if (agentsNav) {
      agentsNav.hidden = !edgeAgentAllowed;
      agentsNav.disabled = !edgeAgentAllowed;
      agentsNav.setAttribute("aria-disabled", edgeAgentAllowed ? "false" : "true");
    }
    if (els.pages && els.pages.onvif) els.pages.onvif.hidden = !onvifAllowed;
    if (els.pages && els.pages.agents) els.pages.agents.hidden = !edgeAgentAllowed;
    if (els.openStreamOnvif) els.openStreamOnvif.hidden = !onvifAllowed;
    if (els.sourceType) updateSourceTypeUi(selectedStream());
    else updateFailoverUi(selectedStream());

    if (!onvifAllowed && state.activePage === "onvif") switchPage("main");
    if (!edgeAgentAllowed && state.activePage === "agents") switchPage("main");
  }

  function licenseEffectiveLimits(license, lease) {
    const leaseLimits = lease && lease.lease && lease.lease.limits;
    if (leaseLimits && typeof leaseLimits === "object") return leaseLimits;
    if (license && license.limits && typeof license.limits === "object") return license.limits;
    return null;
  }

  function licenseLimitValue(limits, key) {
    if (!limits || typeof limits !== "object") return "";
    const value = limits[key];
    return value == null || value === "" ? "" : value;
  }

  function licenseStreamLimitLabel(limits) {
    const maxStreams = licenseLimitValue(limits, "maxStreams");
    if (maxStreams === "") return "";
    return `${licenseRunningStreamCount()} / ${maxStreams}`;
  }

  function licenseClientLimitValue(limits) {
    return licenseLimitValue(limits, "maxClientUsers") || licenseLimitValue(limits, "maxClientConnections");
  }

  function licenseClientLimitLabel(limits) {
    const maxClientUsers = licenseClientLimitValue(limits);
    if (maxClientUsers === "") return "";
    const activeClientUsers = licenseActiveClientCount();
    if (activeClientUsers === "") return `limit ${maxClientUsers}`;
    return `${activeClientUsers} / ${maxClientUsers}`;
  }

  function licenseActiveClientCount() {
    const clients = state.sessions && state.sessions.playbackClients;
    if (clients && typeof clients.total === "number") return clients.total;
    return "";
  }

  function licenseRunningStreamCount() {
    if (!Array.isArray(state.streams)) return 0;
    return state.streams.filter(
      (stream) =>
        stream &&
        stream.running === true &&
        (stream.effectiveIngestProducer || stream.ingestProducer || "") === "ffmpeg_nif"
    ).length;
  }

  function licenseRetentionLimitLabel(limits) {
    const retentionDays = licenseLimitValue(limits, "retentionDays");
    if (retentionDays === "") return "";
    return tr("retentionDaysValue", "{count} days", { count: retentionDays });
  }

  function licenseLimitsLabel(limits) {
    if (!limits || typeof limits !== "object") return "";
    return Object.keys(limits)
      .sort()
      .map((key) => `${key}: ${limits[key]}`)
      .join(", ");
  }

  function renewalStatusLabel(status) {
    if (status === "ok") return "ok";
    return licenseStatusLabel(status);
  }

  function renewalErrorLabel(error) {
    if (!error) return "";
    if (typeof error === "string") return error;
    if (typeof error === "object") {
      const reason = error.reason || "renewal_failed";
      const message = error.message || error.detail || "";
      return message ? `${reason}: ${message}` : reason;
    }
    return String(error);
  }

  function shortFingerprint(value) {
    if (!value || typeof value !== "string") return "";
    return value.length > 18 ? `${value.slice(0, 10)}...${value.slice(-6)}` : value;
  }

  function formatVersionDate(value) {
    if (!value || typeof value !== "string") return "";
    return value.slice(0, 10);
  }

  async function saveServerConfig(event) {
    event.preventDefault();
    const data = await jsonApi("/api/config", "PATCH", serverConfigPayload());
    state.serverConfig = data || {};
    renderServerConfig();
    if (window.SesameI18n && data && data.interfaceLanguage) {
      await window.SesameI18n.setLanguage(data.interfaceLanguage);
    }
    await loadStorageVolumes();
    await loadStreams(true, { forceRender: true, refreshRanges: false });
    toast(tr("globalSettingsSaved", "Глобальные настройки сохранены"));
  }

  async function saveAdminPassword(event) {
    event.preventDefault();
    const currentPassword = els.adminPasswordCurrent.value.trim();
    const password = els.adminPasswordInput.value.trim();
    const confirm = els.adminPasswordConfirm.value.trim();

    await saveAdminPasswordValue(currentPassword, password, confirm);
    els.adminPasswordCurrent.value = "";
    els.adminPasswordInput.value = "";
    els.adminPasswordConfirm.value = "";
  }

  async function saveFirstRunAdminPassword(event) {
    event.preventDefault();
    const currentPassword = els.firstRunPasswordCurrent.value.trim();
    const password = els.firstRunPasswordInput.value.trim();
    const confirm = els.firstRunPasswordConfirm.value.trim();

    const currentPasswordRequired =
      (state.adminSession || {}).passwordChangeCurrentPasswordRequired !== false;

    await saveAdminPasswordValue(currentPassword, password, confirm, { currentPasswordRequired });
    els.firstRunPasswordCurrent.value = "";
    els.firstRunPasswordInput.value = "";
    els.firstRunPasswordConfirm.value = "";
  }

  async function saveAdminPasswordValue(currentPassword, password, confirm, options = {}) {
    const currentPasswordRequired = options.currentPasswordRequired !== false;
    if (currentPasswordRequired && !currentPassword) {
      throw new Error(tr("enterCurrentAdminPassword", "Введите текущий пароль"));
    }
    if (!password) throw new Error(tr("enterNewPassword", "Введите новый пароль"));
    if (password !== confirm) throw new Error(tr("passwordsDoNotMatch", "Пароли не совпадают"));
    if (password === "admin") {
      throw new Error(tr("defaultAdminPasswordRejected", "Новый пароль не должен быть admin"));
    }

    const payload = { adminUiPassword: password };
    if (currentPasswordRequired || currentPassword) {
      payload.currentAdminUiPassword = currentPassword;
    }

    const data = await jsonApi("/api/config", "PATCH", payload);
    state.serverConfig = data || {};
    renderServerConfig();
    await loadAdminSession();
    if (adminDataUnlocked()) {
      await loadServerVersion();
      await loadLicenseStatus();
      await loadUpdateStatus();
      await loadServerConfig();
      await loadMultiBitrateStreams();
      await loadStreams(true, { forceRender: true });
      await loadStorageCatalogJobs({ status: "running" });
    }
    toast(tr("adminPasswordSaved", "Пароль админ-панели сохранён"));
  }

  async function rotateManagementToken() {
    const currentManagementToken = els.tokenInput.value.trim();
    if (managementTokenConfiguredForCurrentServer() && !currentManagementToken) {
      throw new Error(tr("enterCurrentManagementToken", "Введите текущий management token"));
    }
    if (!window.confirm(tr("confirmRotateManagementToken", "Сгенерировать новый management token? Старый token перестанет работать."))) return;

    const data = await jsonApi("/api/admin/management-token/rotate", "POST", {
      currentManagementToken
    });
    const nextToken = data && data.managementToken ? String(data.managementToken) : "";
    if (!nextToken) throw new Error(tr("serverDidNotReturnToken", "Сервер не вернул новый token"));

    sessionStorage.setItem(MANAGEMENT_TOKEN_KEY, nextToken);
    els.tokenInput.value = nextToken;

    if (els.generatedManagementToken) {
      els.generatedManagementToken.value = nextToken;
    }
    if (els.generatedManagementTokenRow) {
      els.generatedManagementTokenRow.hidden = false;
    }

    state.serverConfig = data && data.config ? data.config : {};
    renderServerConfig();
    await loadAdminSession();
    toast(tr("managementTokenUpdated", "Management token обновлён"));
  }

  function managementTokenConfiguredForCurrentServer() {
    return state.serverConfig && state.serverConfig.managementTokenConfigured === true;
  }

  async function loadOrphanArchiveStatus() {
    const data = await api("/api/system/orphan-archives");
    const orphanArchives = data && data.archiveOrphans ? data.archiveOrphans : null;
    syncOrphanArchiveRefreshState(orphanArchives);
    syncOrphanArchiveDeleteState(orphanArchives);
    renderOrphanArchiveStatus(orphanArchives);
    scheduleOrphanArchiveStatusRefresh(orphanArchives);
  }

  async function refreshOrphanArchives() {
    if (state.orphanArchivesRefreshing || state.orphanArchivesDeleting) return;
    state.orphanArchivesRefreshing = true;
    state.orphanArchiveRefreshStartedAtMs = Date.now();
    renderOrphanArchiveStatus({ status: "pending", refreshing: true });
    scheduleOrphanArchiveStatusRefresh({ refreshing: true });
    await nextPaint();

    let orphanArchives = null;
    try {
      const data = await api("/api/system/orphan-archives/scan", { method: "POST" });
      orphanArchives = data && data.archiveOrphans ? data.archiveOrphans : null;
      syncOrphanArchiveRefreshState(orphanArchives, { keepPending: true });
      toast(tr("orphanArchiveScanStarted", "Расчёт осиротевших архивов запущен"));
    } catch (error) {
      state.orphanArchivesRefreshing = false;
      state.orphanArchiveRefreshStartedAtMs = null;
      throw error;
    } finally {
      renderOrphanArchiveStatus(orphanArchives);
      scheduleOrphanArchiveStatusRefresh(orphanArchives);
    }
  }

  async function deleteOrphanArchives() {
    if (state.orphanArchivesDeleting || state.orphanArchivesRefreshing) return;
    const currentStatus = els.orphanArchivesStatus ? els.orphanArchivesStatus.textContent : "";
    const prompt = [
      tr("confirmDeleteOrphanArchives", "Удалить осиротевшие архивы и превью потоков, которых уже нет в конфиге?"),
      currentStatus
    ].filter(Boolean).join("\n");
    if (!window.confirm(prompt)) return;

    state.orphanArchivesDeleting = true;
    state.orphanArchivesRefreshing = false;
    state.orphanArchiveRefreshStartedAtMs = null;
    renderOrphanArchiveStatus(null);
    await nextPaint();

    let orphanArchives = null;
    try {
      const data = await api("/api/system/orphan-archives", { method: "DELETE" });
      orphanArchives = data && data.archiveOrphans ? data.archiveOrphans : null;
      syncOrphanArchiveDeleteState(orphanArchives, { keepPending: true });
      toast(orphanArchiveDeleteToast(orphanArchives));
    } finally {
      renderOrphanArchiveStatus(orphanArchives);
      scheduleOrphanArchiveStatusRefresh(orphanArchives);
    }
  }

  function renderOrphanArchiveStatus(orphanArchives) {
    state.orphanArchivesStatus = orphanArchives || null;
    const refreshRunning =
      state.orphanArchivesRefreshing || Boolean(orphanArchives && orphanArchives.refreshing);
    const deleteRunning =
      state.orphanArchivesDeleting || Boolean(orphanArchives && orphanArchives.deleting);
    const busy = refreshRunning || deleteRunning;
    if (els.orphanArchivesMaintenance) {
      els.orphanArchivesMaintenance.setAttribute("aria-busy", busy ? "true" : "false");
      els.orphanArchivesMaintenance.classList.toggle("is-working", busy);
    }
    if (refreshRunning) {
      startOrphanArchiveRefreshTick();
    } else if (!deleteRunning) {
      stopOrphanArchiveRefreshTick();
    }
    if (els.orphanArchivesStatus) {
      els.orphanArchivesStatus.textContent = orphanArchiveStatusText(orphanArchives);
      els.orphanArchivesStatus.classList.toggle("is-working", busy);
    }
    if (els.refreshOrphanArchives) {
      els.refreshOrphanArchives.disabled = refreshRunning || state.orphanArchivesDeleting;
      els.refreshOrphanArchives.classList.toggle("is-loading", refreshRunning);
      els.refreshOrphanArchives.textContent = refreshRunning
        ? tr("calculatingEllipsis", "Считаю...")
        : tr("calculateSize", "Посчитать размер");
    }
    if (els.deleteOrphanArchives) {
      els.deleteOrphanArchives.disabled = deleteRunning || refreshRunning;
      els.deleteOrphanArchives.classList.toggle("is-loading", deleteRunning);
    }
  }

  function nextPaint() {
    return new Promise((resolve) => {
      window.requestAnimationFrame(() => window.requestAnimationFrame(resolve));
    });
  }

  function scheduleOrphanArchiveStatusRefresh(orphanArchives) {
    window.clearTimeout(state.orphanArchiveRefreshTimer);
    state.orphanArchiveRefreshTimer = null;
    if (
      !state.orphanArchivesRefreshing &&
      !state.orphanArchivesDeleting &&
      (!orphanArchives || (!orphanArchives.refreshing && !orphanArchives.deleting))
    ) return;

    state.orphanArchiveRefreshTimer = window.setTimeout(() => {
      if (state.activePage === "settings") guarded(loadOrphanArchiveStatus);
    }, 2500);
  }

  function startOrphanArchiveRefreshTick() {
    if (state.orphanArchiveRefreshTickTimer) return;
    state.orphanArchiveRefreshTickTimer = window.setInterval(() => {
      if (!state.orphanArchivesRefreshing && !state.orphanArchivesDeleting) {
        stopOrphanArchiveRefreshTick();
        return;
      }
      renderOrphanArchiveStatus(state.orphanArchivesStatus || { status: "pending", refreshing: true });
    }, 1000);
  }

  function stopOrphanArchiveRefreshTick() {
    window.clearInterval(state.orphanArchiveRefreshTickTimer);
    state.orphanArchiveRefreshTickTimer = null;
  }

  function orphanArchiveStatusText(orphanArchives) {
    if (state.orphanArchivesDeleting || (orphanArchives && orphanArchives.deleting)) {
      const completed = Number(orphanArchives && orphanArchives.deleteCompletedEntryCount);
      const total = Number(orphanArchives && orphanArchives.deleteTotalEntryCount);
      const concurrency = Number(orphanArchives && orphanArchives.deleteConcurrency);
      const remaining = Number(orphanArchives && orphanArchives.deleteRemainingEntryCount);
      const rate = Number(orphanArchives && orphanArchives.deleteEntryRate);
      const etaMs = Number(orphanArchives && orphanArchives.deleteEtaMs);
      const activeEntries = Array.isArray(orphanArchives && orphanArchives.deleteActiveEntries)
        ? orphanArchives.deleteActiveEntries
        : [];
      const currentName = orphanArchives && orphanArchives.deleteCurrentName ? String(orphanArchives.deleteCurrentName) : "";
      const elapsed = orphanArchiveDeleteElapsedSeconds(orphanArchives);
      const parts = [
        tr("deleteInProgressElapsed", "Удаление выполняется · {elapsed}", {
          elapsed: formatDurationSeconds(elapsed)
        })
      ];
      if (Number.isFinite(completed) && Number.isFinite(total) && total > 0) {
        parts.push(tr("progressCount", "{done}/{total}", { done: completed, total }));
      }
      if (Number.isFinite(remaining) && remaining >= 0) {
        parts.push(tr("remainingCount", "осталось {count}", { count: remaining }));
      }
      if (Number.isFinite(rate) && rate > 0) {
        parts.push(tr("deleteRate", "{value}/s", { value: formatNumber(rate) }));
      }
      if (Number.isFinite(etaMs) && etaMs > 0) {
        parts.push(tr("eta", "ETA {value}", { value: formatDurationMs(etaMs) }));
      }
      if (Number.isFinite(concurrency) && concurrency > 0) {
        const activeCount = activeEntries.length;
        parts.push(
          tr("deleteConcurrencyActive", "потоков {active}/{total}", {
            active: activeCount,
            total: concurrency
          })
        );
      }
      const activeNames = activeEntries
        .map((entry) => (entry && entry.name ? String(entry.name) : ""))
        .filter(Boolean)
        .slice(0, 6);
      if (activeNames.length > 0) {
        parts.push(tr("activeItems", "активны: {value}", { value: activeNames.join(", ") }));
      } else if (currentName) {
        parts.push(tr("lastItem", "последний {value}", { value: currentName }));
      }
      return parts.join(" · ");
    }
    if (state.orphanArchivesRefreshing || (orphanArchives && orphanArchives.refreshing)) {
      const elapsed = orphanArchiveRefreshElapsedSeconds(orphanArchives);
      return tr("sizeCalculationInBackgroundElapsed", "Расчёт размера выполняется в фоне · {elapsed}", {
        elapsed: formatDurationSeconds(elapsed)
      });
    }
    if (!orphanArchives) return tr("orphanArchiveStatsUnavailable", "Статистика осиротевших архивов недоступна");
    if (orphanArchives.status === "pending") return tr("sizeNotCalculatedYet", "Размер ещё не посчитан");
    if (orphanArchives.status === "unavailable") {
      const error = orphanArchives.error ? String(orphanArchives.error) : "";
      return [
        tr("orphanArchiveStatsUnavailable", "Статистика осиротевших архивов недоступна"),
        error
      ].filter(Boolean).join(" · ");
    }

    const totalBytes = Number(orphanArchives.totalBytes) || 0;
    const entryCount = Number(orphanArchives.entryCount) || 0;
    const directoryCount = Number(orphanArchives.directoryCount) || 0;
    const fileCount = Number(orphanArchives.fileCount) || 0;
    const archiveCount = Number(orphanArchives.archiveDirectoryCount) || 0;
    const parts = [
      tr("orphanArchiveTotalBytes", "всего {value}", { value: formatBytes(totalBytes) }),
      tr("orphanArchiveArchiveBytes", "архивы {value}/{count}", {
        value: formatBytes(orphanArchives.archiveBytes),
        count: archiveCount
      }),
      tr("entryCount", "{count} объект(ов)", { count: entryCount }),
      tr("directoryCount", "{count} каталог(ов)", { count: directoryCount }),
      tr("fileCount", "{count} файл(ов)", { count: fileCount })
    ];

    if (orphanArchives.status === "deleted") {
      parts.unshift(tr("deletedBytes", "удалено {value}", { value: formatBytes(orphanArchives.deletedBytes || 0) }));
    }
    if (orphanArchives.status === "partial") {
      parts.unshift(tr("partiallyDeletedBytes", "частично удалено {value}", {
        value: formatBytes(orphanArchives.deletedBytes || 0)
      }));
      parts.push(tr("errorCount", "ошибок {count}", {
        count: Array.isArray(orphanArchives.failed) ? orphanArchives.failed.length : 0
      }));
    }
    if (orphanArchives.refreshing) parts.push(tr("updating", "обновляется"));
    if (orphanArchives.stale) parts.push(tr("cacheStale", "кэш устарел"));
    if (orphanArchives.scannedAt) {
      parts.push(tr("scanAt", "скан {value}", { value: formatIsoDateTime(orphanArchives.scannedAt) }));
    }

    return parts.join(" · ");
  }

  function syncOrphanArchiveRefreshState(orphanArchives, options = {}) {
    const backendRefreshing = Boolean(orphanArchives && orphanArchives.refreshing);
    if (backendRefreshing) {
      state.orphanArchivesRefreshing = true;
      const startedAtMs = orphanArchiveRefreshStartedAtMs(orphanArchives);
      if (startedAtMs) state.orphanArchiveRefreshStartedAtMs = startedAtMs;
      return;
    }

    const status = orphanArchives && orphanArchives.status;
    const pending = status === "pending";
    if (pending && options.keepPending) {
      state.orphanArchivesRefreshing = true;
      if (!state.orphanArchiveRefreshStartedAtMs) state.orphanArchiveRefreshStartedAtMs = Date.now();
      return;
    }

    state.orphanArchivesRefreshing = false;
    state.orphanArchiveRefreshStartedAtMs = null;
  }

  function syncOrphanArchiveDeleteState(orphanArchives, options = {}) {
    const backendDeleting = Boolean(orphanArchives && orphanArchives.deleting);
    if (backendDeleting) {
      state.orphanArchivesDeleting = true;
      return;
    }

    const status = orphanArchives && orphanArchives.status;
    if (status === "deleting" && options.keepPending) {
      state.orphanArchivesDeleting = true;
      return;
    }

    state.orphanArchivesDeleting = false;
  }

  function orphanArchiveRefreshStartedAtMs(orphanArchives) {
    const startedAt = orphanArchives && orphanArchives.refreshStartedAt;
    const parsed = startedAt ? Date.parse(startedAt) : NaN;
    if (Number.isFinite(parsed)) return parsed;
    return state.orphanArchiveRefreshStartedAtMs || null;
  }

  function orphanArchiveRefreshElapsedSeconds(orphanArchives) {
    const elapsedMs = Number(orphanArchives && orphanArchives.refreshElapsedMs);
    if (Number.isFinite(elapsedMs) && elapsedMs >= 0) return Math.floor(elapsedMs / 1000);

    const startedAtMs = orphanArchiveRefreshStartedAtMs(orphanArchives);
    if (!startedAtMs) return 0;
    return Math.max(0, Math.floor((Date.now() - startedAtMs) / 1000));
  }

  function orphanArchiveDeleteElapsedSeconds(orphanArchives) {
    const elapsedMs = Number(orphanArchives && orphanArchives.deleteElapsedMs);
    if (Number.isFinite(elapsedMs) && elapsedMs >= 0) return Math.floor(elapsedMs / 1000);

    const startedAt = orphanArchives && orphanArchives.deleteStartedAt;
    const parsed = startedAt ? Date.parse(startedAt) : NaN;
    if (!Number.isFinite(parsed)) return 0;
    return Math.max(0, Math.floor((Date.now() - parsed) / 1000));
  }

  function orphanArchiveDeleteToast(orphanArchives) {
    if (!orphanArchives) return tr("orphanArchiveDeleteCompleted", "Удаление осиротевших архивов завершено");
    if (orphanArchives.deleting || orphanArchives.status === "deleting") {
      return tr("orphanArchiveDeleteStarted", "Удаление осиротевших архивов запущено");
    }
    const deletedBytes = Number(orphanArchives.deletedBytes) || 0;
    const deletedCount = Number(orphanArchives.deletedDirectoryCount) || 0;
    const failedCount = Array.isArray(orphanArchives.failed) ? orphanArchives.failed.length : 0;
    if (failedCount > 0) {
      return tr("orphanArchiveDeletePartialToast", "Удалено {bytes} / {count} каталог(ов), ошибок: {failed}", {
        bytes: formatBytes(deletedBytes),
        count: deletedCount,
        failed: failedCount
      });
    }
    return tr("orphanArchiveDeleteToast", "Удалено {bytes} / {count} каталог(ов)", {
      bytes: formatBytes(deletedBytes),
      count: deletedCount
    });
  }

  async function saveStorageConfig(event) {
    event.preventDefault();
    const storage = storageConfigWithControlValues(currentStorageConfig(), true);
    await persistStorageConfig(storage, tr("storageConfigSaved", "Настройки хранилища сохранены"));
    state.storageConfigDirty = false;
    renderStorageVolumes();
  }

  async function saveStorageVolume(event) {
    event.preventDefault();
    const storage = currentStorageConfig();
    const volume = storageVolumePayloadFromControls();
    const editId = state.storageVolumeEditId === "" ? null : state.storageVolumeEditId || volume.id;
    const duplicate = storage.volumes.some(
      (existing) => existing.id === volume.id && (!editId || existing.id !== editId)
    );
    if (duplicate) throw new Error(tr("storageVolumeDuplicateId", "Том с таким ID уже есть"));

    const replaced = editId && storage.volumes.some((existing) => existing.id === editId);
    storage.volumes = replaced
      ? storage.volumes.map((existing) => (existing.id === editId ? volume : existing))
      : storage.volumes.concat([volume]);
    storage.writePolicy = normalizeStorageWritePolicy(storage.writePolicy, storage.volumes);
    state.storageVolumeEditId = volume.id;
    await persistStorageConfig(storage, tr("storageVolumeSaved", "Том хранения сохранён"));
    state.storageVolumeFormDirty = false;
    renderStorageVolumes();
  }

  async function deleteStorageVolume() {
    const storage = currentStorageConfig();
    const volumeId = state.storageVolumeEditId;
    if (!volumeId) throw new Error(tr("selectStorageVolume", "Выберите том хранения"));
    if (storage.volumes.length <= 1) {
      throw new Error(tr("cannotDeleteLastStorageVolume", "Нельзя удалить последний том хранения"));
    }
    if (!window.confirm(tr("confirmDeleteStorageVolume", "Удалить том хранения {volumeId} из конфигурации?", { volumeId }))) return;

    storage.volumes = storage.volumes.filter((volume) => volume.id !== volumeId);
    storage.writePolicy = normalizeStorageWritePolicy(storage.writePolicy, storage.volumes);
    state.storageVolumeEditId = storage.volumes[0] ? storage.volumes[0].id : "";
    state.storageVolumeFormDirty = false;
    await persistStorageConfig(storage, tr("storageVolumeDeleted", "Том хранения удалён из конфигурации"));
  }

  async function persistStorageConfig(storage, message) {
    if (state.storageConfigBusy) return;
    state.storageConfigBusy = true;
    renderStorageVolumes();

    try {
      const data = await jsonApi("/api/config", "PATCH", { storage });
      state.serverConfig = data || {};
      await loadStorageVolumes();
      toast(message || tr("storageConfigSaved", "Настройки хранилища сохранены"));
    } finally {
      state.storageConfigBusy = false;
      renderStorageVolumes();
    }
  }

  function renderServerConfig() {
    const previewGenerationEnabled = state.serverConfig?.previewEnabled !== false;

    els.globalConfigFields.forEach((field) => {
      const key = field.dataset.globalConfigField;
      const type = GLOBAL_CONFIG_FIELD_TYPES[key] || "string";
      const value = state.serverConfig ? state.serverConfig[key] : null;

      if (type === "boolean") {
        const checked = value === true;
        field.checked = PREVIEW_GENERATION_FIELDS.has(key) ? checked && previewGenerationEnabled : checked;
      } else if (type === "optional-password") {
        field.value = "";
      } else if (type === "seconds-to-ms" || type === "non-negative-seconds-to-ms") {
        field.value = value == null ? "" : String(Number(value) / 1000);
      } else {
        field.value = value == null ? "" : String(value);
      }
    });

    if (els.managementTokenStatus) {
      els.managementTokenStatus.textContent = managementTokenStatusText(state.serverConfig || {});
    }

    renderAdminSession();
  }

  function renderRuntimeTuning() {
    if (!els.runtimeTuningFields) return;
    const tuning = state.runtimeTuning || {};
    const sections = Array.isArray(tuning.sections) ? tuning.sections : [];
    els.runtimeTuningFields.innerHTML = "";

    if (sections.length === 0) {
      els.runtimeTuningFields.textContent = tr("runtimeTuningEmpty", "Runtime tuning недоступен");
      renderRuntimeTuningBusy();
      return;
    }

    sections.forEach((section) => {
      els.runtimeTuningFields.appendChild(runtimeTuningSection(section));
    });

    renderRuntimeTuningBusy();
  }

  function renderRuntimeTuningBusy() {
    const busy = state.runtimeTuningBusy;
    const tuning = state.runtimeTuning || {};
    if (els.runtimeTuningStatus) {
      els.runtimeTuningStatus.textContent = tuning.resetAvailable
        ? tr("runtimeTuningTemporaryActive", "есть runtime overrides")
        : tr("runtimeTuningTemporaryInactive", "без runtime overrides");
    }
    [
      els.refreshRuntimeTuning,
      els.persistRuntimeTuningStartup,
      els.resetRuntimeTuning
    ].forEach((button) => {
      if (button) button.disabled = busy;
    });
    if (els.runtimeTuningForm) {
      els.runtimeTuningForm
        .querySelectorAll("input, select, button")
        .forEach((element) => {
          element.disabled = busy || element.dataset.runtimeTuningUnavailable === "true";
        });
    }
  }

  function runtimeTuningSection(section) {
    const wrap = document.createElement("section");
    wrap.className = "runtime-tuning-section";
    if (section.status === "unavailable") wrap.classList.add("is-unavailable");
    wrap.dataset.runtimeTuningSection = section.id || "";

    const head = document.createElement("div");
    head.className = "runtime-tuning-section-head";
    const title = document.createElement("h5");
    title.textContent = section.title || section.id || "-";
    head.appendChild(title);
    if (section.description) {
      const note = document.createElement("p");
      note.className = "panel-note";
      note.textContent = section.description;
      head.appendChild(note);
    }
    if (section.status === "unavailable") {
      const unavailable = document.createElement("p");
      unavailable.className = "panel-note";
      unavailable.textContent = runtimeTuningReason(section.unavailableReason || "unavailable");
      head.appendChild(unavailable);
    }
    wrap.appendChild(head);

    const grid = document.createElement("div");
    grid.className = "runtime-tuning-grid";
    const fields = Array.isArray(section.fields) ? section.fields : [];
    fields.forEach((field) => grid.appendChild(runtimeTuningField(section.id, field, section)));
    wrap.appendChild(grid);

    return wrap;
  }

  function runtimeTuningField(sectionId, field, section) {
    const label = document.createElement("label");
    label.className = "runtime-tuning-field";
    if ((field.type || "integer") === "boolean") label.classList.add("is-boolean");
    if (field.error || field.source === "unavailable") label.classList.add("is-unavailable");

    const titleRow = document.createElement("span");
    titleRow.className = "runtime-tuning-field-title";
    const title = document.createElement("span");
    title.textContent = field.label || field.key;
    titleRow.appendChild(title);

    const hintText = runtimeTuningFieldHint(field);
    if (hintText) {
      const hint = document.createElement("span");
      hint.className = "runtime-tuning-hint";
      hint.textContent = "?";
      hint.tabIndex = 0;
      hint.setAttribute("role", "img");
      hint.setAttribute("aria-label", hintText);
      hint.setAttribute("title", hintText);
      if (field.hintI18nKey) {
        hint.dataset.i18nAriaLabel = field.hintI18nKey;
        hint.dataset.i18nTitle = field.hintI18nKey;
      }
      ["mousedown", "click"].forEach((eventName) => {
        hint.addEventListener(eventName, (event) => {
          event.preventDefault();
          event.stopPropagation();
        });
      });
      titleRow.appendChild(hint);
    }

    label.appendChild(titleRow);
    label.appendChild(runtimeTuningInput(sectionId, field));

    const meta = document.createElement("small");
    meta.textContent = runtimeTuningFieldMeta(field, section);
    label.appendChild(meta);

    return label;
  }

  function runtimeTuningFieldHint(field) {
    if (!field) return "";
    const key = field.hintI18nKey || field.hintKey || "";
    const fallback = field.hint || key;
    return key ? tr(key, fallback) : String(fallback || "");
  }

  function runtimeTuningInput(sectionId, field) {
    let input;
    const type = field.type || "integer";

    if (type === "boolean") {
      input = document.createElement("input");
      input.type = "checkbox";
      input.checked = field.value === true;
      input.dataset.runtimeTuningOriginal = String(input.checked);
    } else if (type === "enum") {
      input = document.createElement("select");
      const values = Array.isArray(field.values) ? field.values : [];
      values.forEach((value) => {
        const option = document.createElement("option");
        option.value = value;
        option.textContent = value;
        input.appendChild(option);
      });
      input.value = field.value == null ? "default" : String(field.value);
      input.dataset.runtimeTuningOriginal = input.value;
    } else if (type === "string") {
      input = document.createElement("input");
      input.type = "text";
      input.value = field.value == null ? "" : String(field.value);
      input.dataset.runtimeTuningOriginal = input.value;
    } else {
      input = document.createElement("input");
      input.type = "number";
      input.step = type === "number" ? "any" : "1";
      if (field.min != null) input.min = String(field.min);
      if (field.max != null) input.max = String(field.max);
      input.value = field.value == null ? "" : String(field.value);
      input.dataset.runtimeTuningOriginal = input.value;
    }

    input.dataset.runtimeTuningSection = sectionId || "";
    input.dataset.runtimeTuningKey = field.key || "";
    input.dataset.runtimeTuningType = type;
    if (field.source === "unavailable") input.dataset.runtimeTuningUnavailable = "true";

    return input;
  }

  function runtimeTuningFieldMeta(field, section) {
    if (section && section.status === "unavailable" && field.source === "unavailable") return "";
    const parts = [];
    if (field.source) parts.push(field.source);
    if (field.effectiveValue !== undefined && field.effectiveValue !== field.value) {
      parts.push(`effective ${field.effectiveValue}`);
    }
    if (field.error) parts.push(runtimeTuningReason(field.error));
    return parts.join(" · ");
  }

  function runtimeTuningReason(reason) {
    if (reason === "process_not_running") {
      return tr("runtimeTuningProcessNotRunning", "process not running");
    }
    if (reason === "unavailable") return tr("unavailable", "недоступна");
    return reason || "";
  }

  function runtimeTuningPayload() {
    const payload = {};
    if (!els.runtimeTuningForm) return payload;

    els.runtimeTuningForm.querySelectorAll("[data-runtime-tuning-key]").forEach((input) => {
      if (input.dataset.runtimeTuningUnavailable === "true") return;
      const section = input.dataset.runtimeTuningSection;
      const key = input.dataset.runtimeTuningKey;
      const value = runtimeTuningInputValue(input);
      const comparable = runtimeTuningComparableValue(input, value);
      if (comparable === input.dataset.runtimeTuningOriginal) return;

      if (!payload[section]) payload[section] = {};
      payload[section][key] = value;
    });

    return payload;
  }

  function runtimeTuningInputValue(input) {
    const type = input.dataset.runtimeTuningType || "integer";
    if (type === "boolean") return input.checked;
    if (type === "enum") return input.value;
    if (type === "string") {
      const raw = input.value.trim();
      if (!raw) throw new Error(`${input.dataset.runtimeTuningKey}: empty value`);
      return raw;
    }

    const raw = input.value.trim();
    if (!raw) throw new Error(`${input.dataset.runtimeTuningKey}: empty value`);
    const parsed = Number(raw);
    if (!Number.isFinite(parsed)) throw new Error(`${input.dataset.runtimeTuningKey}: expected number`);
    if (type === "integer" && !Number.isInteger(parsed)) {
      throw new Error(`${input.dataset.runtimeTuningKey}: expected integer`);
    }
    return parsed;
  }

  function runtimeTuningComparableValue(input, value) {
    if (input.dataset.runtimeTuningType === "boolean") return String(value);
    return String(value);
  }

  function renderStorageConfigControls() {
    const storage = storageConfigWithControlValues(currentStorageConfig(), state.storageConfigDirty);
    const volumes = storage.volumes;
    const writePolicy = normalizeStorageWritePolicy(storage.writePolicy, volumes);

    setSelectValue(els.storageModeSelect, storage.mode || "single_volume");
    if (els.storageRequireMountpointsCheck) {
      els.storageRequireMountpointsCheck.checked = storage.requireMountpoints === true;
    }
    setSelectValue(els.storagePolicyTypeSelect, writePolicy.type || "single");
    setSelectValue(els.storagePolicyScopeSelect, writePolicy.scope || "camera");
    replaceStorageVolumeOptions(els.storagePolicyVolumeSelect, volumes, writePolicy.volumeId);
    setSelectValue(els.storagePolicyFallbackSelect, writePolicy.fallback === "least_used" ? "least_used" : "");

    const selectedVolume = selectedStorageVolume(volumes);
    renderStorageVolumeForm(selectedVolume);

    const busy = state.storageConfigBusy || Boolean(state.storageVolumeBusy);
    [
      els.storageModeSelect,
      els.storageRequireMountpointsCheck,
      els.storagePolicyTypeSelect,
      els.storagePolicyScopeSelect,
      els.storagePolicyVolumeSelect,
      els.storagePolicyFallbackSelect,
      els.storageVolumeIdInput,
      els.storageVolumeRootInput,
      els.storageVolumeWeightInput,
      els.storageVolumeMaxUsageInput,
      els.storageVolumeMinFreeInput,
      els.storageVolumeEnabledCheck,
      els.storageVolumeWritableCheck,
      els.storageVolumeDelete,
      els.storageVolumeNew
    ].forEach((field) => {
      if (field) field.disabled = busy;
    });
    [els.storageConfigForm, els.storageVolumeForm].forEach((form) => {
      if (!form) return;
      form.querySelectorAll("button").forEach((button) => {
        button.disabled = busy;
      });
    });
    if (els.storageVolumeDelete) {
      els.storageVolumeDelete.disabled = busy || !selectedVolume || volumes.length <= 1;
    }
  }

  function renderStorageVolumeForm(volume) {
    const creatingNew = state.storageVolumeEditId === "";
    if (!els.storageVolumeForm) return;
    if (state.storageVolumeFormDirty) return;

    if (!volume || creatingNew) {
      setFieldValue(els.storageVolumeIdInput, "");
      setFieldValue(els.storageVolumeRootInput, "");
      setFieldValue(els.storageVolumeWeightInput, "1");
      setFieldValue(els.storageVolumeMaxUsageInput, "");
      setFieldValue(els.storageVolumeMinFreeInput, "");
      if (els.storageVolumeEnabledCheck) els.storageVolumeEnabledCheck.checked = true;
      if (els.storageVolumeWritableCheck) els.storageVolumeWritableCheck.checked = true;
      return;
    }

    setFieldValue(els.storageVolumeIdInput, volume.id || "");
    setFieldValue(els.storageVolumeRootInput, volume.root || "");
    setFieldValue(els.storageVolumeWeightInput, String(volume.weight || 1));
    setFieldValue(els.storageVolumeMaxUsageInput, volume.maxUsagePercent == null ? "" : String(volume.maxUsagePercent));
    setFieldValue(els.storageVolumeMinFreeInput, volume.minFreeBytes == null ? "" : String(volume.minFreeBytes));
    if (els.storageVolumeEnabledCheck) els.storageVolumeEnabledCheck.checked = volume.enabled !== false;
    if (els.storageVolumeWritableCheck) {
      els.storageVolumeWritableCheck.checked =
        volume.configuredWritable == null ? volume.writable !== false : volume.configuredWritable !== false;
    }
  }

  function setFieldValue(field, value) {
    if (field) field.value = value == null ? "" : String(value);
  }

  function setSelectValue(select, value) {
    if (!select) return;
    select.value = value == null ? "" : String(value);
  }

  function replaceStorageVolumeOptions(select, volumes, selectedValue) {
    if (!select) return;
    select.replaceChildren(
      ...volumes.map((volume) => {
        const option = document.createElement("option");
        option.value = volume.id || "";
        option.textContent = volume.root ? `${volume.id} · ${volume.root}` : volume.id || "";
        return option;
      })
    );
    select.value = selectedValue && volumes.some((volume) => volume.id === selectedValue)
      ? selectedValue
      : volumes[0]
      ? volumes[0].id
      : "";
  }

  function currentStorageSource() {
    const status = state.storageStatus;
    const configStorage = state.serverConfig && state.serverConfig.storage;

    if (storageHasVolumes(status)) return { storage: status, hasRuntimeStatus: true };
    if (storageHasVolumes(configStorage)) return { storage: configStorage, hasRuntimeStatus: false };
    if (status) return { storage: status, hasRuntimeStatus: true };
    return { storage: configStorage || {}, hasRuntimeStatus: false };
  }

  function storageHasVolumes(storage) {
    return Boolean(storage && Array.isArray(storage.volumes) && storage.volumes.length > 0);
  }

  function currentStorageConfig() {
    const { storage } = currentStorageSource();
    const volumes = Array.isArray(storage.volumes) ? storage.volumes.map(storageVolumeConfig) : [];
    const normalizedVolumes = volumes.length > 0 ? volumes : [defaultStorageVolumeConfig()];

    return {
      mode: storage.mode || (normalizedVolumes.length > 1 ? "multi_volume" : "single_volume"),
      requireMountpoints: storage.requireMountpoints === true,
      volumes: normalizedVolumes,
      writePolicy: normalizeStorageWritePolicy(storage.writePolicy || {}, normalizedVolumes)
    };
  }

  function storageConfigWithControlValues(storage, force) {
    if (!force) return storage;
    const volumes = storage.volumes;

    return {
      ...storage,
      mode: els.storageModeSelect ? els.storageModeSelect.value : storage.mode,
      requireMountpoints: Boolean(
        els.storageRequireMountpointsCheck && els.storageRequireMountpointsCheck.checked
      ),
      writePolicy: normalizeStorageWritePolicy(
        {
          type: els.storagePolicyTypeSelect ? els.storagePolicyTypeSelect.value : storage.writePolicy.type,
          scope: els.storagePolicyScopeSelect ? els.storagePolicyScopeSelect.value : storage.writePolicy.scope,
          volumeId: els.storagePolicyVolumeSelect ? els.storagePolicyVolumeSelect.value : storage.writePolicy.volumeId,
          fallback: els.storagePolicyFallbackSelect
            ? els.storagePolicyFallbackSelect.value || null
            : storage.writePolicy.fallback
        },
        volumes
      )
    };
  }

  function markStorageConfigDirty() {
    if (state.storageConfigBusy) return;
    state.storageConfigDirty = true;
  }

  function markStorageVolumeFormDirty() {
    if (state.storageConfigBusy || state.storageVolumeBusy) return;
    state.storageVolumeFormDirty = true;
  }

  function defaultStorageVolumeConfig() {
    const root = state.serverConfig && state.serverConfig.dvrRoot ? state.serverConfig.dvrRoot : "/var/dvr";
    return {
      id: "default",
      root,
      enabled: true,
      writable: true,
      weight: 1
    };
  }

  function storageVolumeConfig(volume) {
    const result = {
      id: String(volume.id || "").trim(),
      root: String(volume.root || "").trim(),
      enabled: volume.enabled !== false,
      writable:
        volume.configuredWritable == null ? volume.writable !== false : volume.configuredWritable !== false,
      weight: positiveInteger(volume.weight, 1)
    };
    const minFreeBytes = optionalInteger(volume.minFreeBytes);
    const maxUsagePercent = optionalInteger(volume.maxUsagePercent);
    if (minFreeBytes != null) result.minFreeBytes = minFreeBytes;
    if (maxUsagePercent != null) result.maxUsagePercent = maxUsagePercent;
    return result;
  }

  function storageDisplayVolumes(storage, hasRuntimeStatus) {
    const volumes = Array.isArray(storage.volumes) ? storage.volumes : [];
    if (hasRuntimeStatus) return volumes;

    return volumes.map((volume) => {
      const normalized = storageVolumeConfig(volume);

      return {
        ...normalized,
        configuredWritable: normalized.writable,
        online: null,
        mounted: null,
        state: normalized.enabled ? "configured" : "disabled"
      };
    });
  }

  function storageSummaryFromVolumes(volumes) {
    return {
      total: volumes.length,
      enabled: volumes.filter((volume) => volume.enabled !== false).length,
      online: volumes.filter((volume) => volume.online === true).length,
      writable: volumes.filter((volume) => volume.writable === true || volume.configuredWritable === true).length,
      offline: volumes.filter((volume) => volume.enabled !== false && volume.online === false).length,
      full: volumes.filter((volume) => volume.full === true).length,
      readOnly: volumes.filter((volume) => volume.readOnly === true).length,
      retentionPending: volumes.reduce((sum, volume) => sum + (Number(volume.retentionPendingCount) || 0), 0),
      activeWrites: volumes.reduce((sum, volume) => sum + (Number(volume.activeWriteCount) || 0), 0)
    };
  }

  function storageVolumePayloadFromControls() {
    const id = (els.storageVolumeIdInput && els.storageVolumeIdInput.value.trim()) || "";
    const root = (els.storageVolumeRootInput && els.storageVolumeRootInput.value.trim()) || "";
    if (!id) throw new Error(tr("storageVolumeIdRequired", "Введите ID тома"));
    if (!/^[A-Za-z0-9_.-]+$/.test(id)) {
      throw new Error(tr("storageVolumeIdInvalid", "ID тома может содержать только буквы, цифры, точку, подчёркивание и дефис"));
    }
    if (!root || !root.startsWith("/")) {
      throw new Error(tr("storageVolumeRootRequired", "Root тома должен быть абсолютным путём"));
    }

    const result = {
      id,
      root,
      enabled: Boolean(els.storageVolumeEnabledCheck && els.storageVolumeEnabledCheck.checked),
      writable: Boolean(els.storageVolumeWritableCheck && els.storageVolumeWritableCheck.checked),
      weight: positiveInteger(els.storageVolumeWeightInput && els.storageVolumeWeightInput.value, 1)
    };
    const minFreeBytes = optionalInteger(els.storageVolumeMinFreeInput && els.storageVolumeMinFreeInput.value);
    const maxUsagePercent = optionalInteger(els.storageVolumeMaxUsageInput && els.storageVolumeMaxUsageInput.value);
    if (maxUsagePercent != null && (maxUsagePercent < 1 || maxUsagePercent > 100)) {
      throw new Error(tr("storageMaxUsageInvalid", "Max usage должен быть от 1 до 100"));
    }
    if (minFreeBytes != null) result.minFreeBytes = minFreeBytes;
    if (maxUsagePercent != null) result.maxUsagePercent = maxUsagePercent;
    return result;
  }

  function normalizeStorageWritePolicy(policy, volumes) {
    const volumeIds = volumes.map((volume) => volume.id).filter(Boolean);
    const firstId = volumeIds[0] || "default";
    const type = ["single", "round_robin", "weighted_round_robin", "least_used"].includes(policy && policy.type)
      ? policy.type
      : "single";
    const scope = ["camera", "camera_segment", "global"].includes(policy && policy.scope)
      ? policy.scope
      : "camera";
    const requestedVolumeId = policy && policy.volumeId ? String(policy.volumeId) : firstId;
    const volumeId = volumeIds.includes(requestedVolumeId) ? requestedVolumeId : firstId;
    const fallback = policy && policy.fallback === "least_used" ? "least_used" : null;
    const normalized = { type, scope, volumeId };
    if (fallback) normalized.fallback = fallback;
    return normalized;
  }

  function selectedStorageVolume(volumes) {
    if (state.storageVolumeEditId === "") return null;
    const selected = volumes.find((volume) => volume.id === state.storageVolumeEditId) || volumes[0] || null;
    if (selected && state.storageVolumeEditId == null) state.storageVolumeEditId = selected.id;
    if (selected && state.storageVolumeEditId && selected.id !== state.storageVolumeEditId) {
      state.storageVolumeEditId = selected.id;
    }
    return selected;
  }

  function selectStorageVolumeForEdit(volumeId) {
    state.storageVolumeEditId = volumeId || null;
    state.storageVolumeFormDirty = false;
    renderStorageVolumes();
  }

  function startNewStorageVolume() {
    state.storageVolumeEditId = "";
    state.storageVolumeFormDirty = false;
    renderStorageVolumes();
    if (els.storageVolumeIdInput) els.storageVolumeIdInput.focus();
  }

  function positiveInteger(value, fallback) {
    const parsed = Number(value);
    return Number.isInteger(parsed) && parsed > 0 ? parsed : fallback;
  }

  function nonNegativeSecondsToMs(value, label) {
    const parsed = Number(value);
    if (!Number.isFinite(parsed) || parsed < 0) throw new Error(`${label}: expected non-negative seconds`);
    return Math.round(parsed * 1000);
  }

  function eventArchiveMaxBytesPayload() {
    if (!els.eventArchiveMaxSize || String(els.eventArchiveMaxSize.value).trim() === "") return null;
    const value = Number(els.eventArchiveMaxSize.value);
    if (!Number.isFinite(value) || value < 0) return null;
    const unit = els.eventArchiveMaxSizeUnit ? els.eventArchiveMaxSizeUnit.value : "MB";
    const multiplier = { KB: 1024, MB: 1024 ** 2, GB: 1024 ** 3, TB: 1024 ** 4 }[unit] || 1024 ** 2;
    return Math.round(value * multiplier);
  }

  function applyEventArchiveLimit(bytes) {
    if (!els.eventArchiveMaxSize || !els.eventArchiveMaxSizeUnit) return;
    if (bytes == null || bytes === "") {
      els.eventArchiveMaxSize.value = "";
      els.eventArchiveMaxSizeUnit.value = "MB";
      return;
    }

    const value = Number(bytes);
    if (!Number.isFinite(value) || value <= 0) {
      els.eventArchiveMaxSize.value = "";
      els.eventArchiveMaxSizeUnit.value = "MB";
      return;
    }

    const units = [
      ["TB", 1024 ** 4],
      ["GB", 1024 ** 3],
      ["MB", 1024 ** 2],
      ["KB", 1024]
    ];
    const [unit, multiplier] = units.find(([, multiplier]) => value >= multiplier && value % multiplier === 0) || ["MB", 1024 ** 2];
    els.eventArchiveMaxSize.value = value >= multiplier ? value / multiplier : value;
    els.eventArchiveMaxSizeUnit.value = unit;
  }

  function optionalInteger(value) {
    if (value == null || String(value).trim() === "") return null;
    const parsed = Number(value);
    return Number.isInteger(parsed) && parsed >= 0 ? parsed : null;
  }

  function normalizeMultiBitrateStream(stream) {
    const variants = Array.isArray(stream && stream.variants) ? stream.variants : [];
    return {
      name: String((stream && stream.name) || "").trim(),
      displayName: String((stream && stream.displayName) || "").trim(),
      enabled: !stream || stream.enabled !== false,
      authMode: String((stream && stream.authMode) || "none"),
      authToken: String((stream && stream.authToken) || ""),
      variants: variants.map(normalizeMultiBitrateVariant).filter((variant) => variant.streamName)
    };
  }

  function normalizeMultiBitrateVariant(variant) {
    return {
      name: String((variant && variant.name) || "").trim(),
      streamName: String((variant && variant.streamName) || "").trim(),
      bandwidth: variant && variant.bandwidth != null ? variant.bandwidth : null,
      averageBandwidth: variant && variant.averageBandwidth != null ? variant.averageBandwidth : null,
      resolution: String((variant && variant.resolution) || "").trim(),
      frameRate: variant && variant.frameRate != null ? variant.frameRate : null,
      codecs: String((variant && variant.codecs) || "").trim()
    };
  }

  function selectedMultiBitrateStream() {
    return state.multiBitrateStreams.find((stream) => stream.name === state.multiBitrateSelectedName) || null;
  }

  function renderMultiBitrateStreams() {
    if (!els.multiBitrateForm) return;
    renderMultiBitrateStreamOptions();

    if (!els.multiBitrateList) {
      if (sourceTypeIsMultiBitrateHls()) renderStreamMultiBitratePanel(selectedStream(), { preserveDirty: state.formDirty });
      return;
    }

    if (
      state.multiBitrateEditingOriginalName !== "" &&
      !state.multiBitrateSelectedName &&
      state.multiBitrateStreams.length > 0 &&
      !state.multiBitrateFormDirty
    ) {
      state.multiBitrateSelectedName = state.multiBitrateStreams[0].name;
      state.multiBitrateEditingOriginalName = state.multiBitrateSelectedName;
    }

    const filtered = filteredMultiBitrateStreams();
    els.multiBitrateList.innerHTML = "";

    if (state.multiBitrateLoading) {
      const loading = document.createElement("div");
      loading.className = "multibitrate-empty";
      loading.textContent = tr("loading", "Загрузка...");
      els.multiBitrateList.appendChild(loading);
    } else if (state.multiBitrateStreams.length === 0) {
      const empty = document.createElement("div");
      empty.className = "multibitrate-empty";
      empty.textContent = tr("noMultiBitrateStreams", "Multi-bitrate потоков нет");
      els.multiBitrateList.appendChild(empty);
    } else if (filtered.length === 0) {
      const empty = document.createElement("div");
      empty.className = "multibitrate-empty";
      empty.textContent = tr("nothingFound", "Ничего не найдено");
      els.multiBitrateList.appendChild(empty);
    } else {
      const fragment = document.createDocumentFragment();
      filtered.forEach((stream) => fragment.appendChild(multiBitrateListItem(stream)));
      els.multiBitrateList.appendChild(fragment);
    }

    renderMultiBitrateForm(
      state.multiBitrateEditingOriginalName === "" ? null : selectedMultiBitrateStream(),
      { preserveDirty: state.multiBitrateFormDirty }
    );
  }

  function renderMultiBitrateStreamOptions() {
    if (!els.multiBitrateStreamOptions) return;
    els.multiBitrateStreamOptions.replaceChildren(
      ...state.streams.map((stream) => {
        const option = document.createElement("option");
        option.value = stream.name;
        option.label = streamLabel(stream);
        return option;
      })
    );
  }

  function streamLabel(stream) {
    const displayName = streamDisplayName(stream);
    const parts = [displayName || stream.name];
    if (displayName && stream.name && displayName !== stream.name) parts.push(stream.name);
    if (stream.width && stream.height) parts.push(`${stream.width}x${stream.height}`);
    if (stream.codec) parts.push(stream.codec);
    return parts.join(" · ");
  }

  function streamDisplayName(stream) {
    const displayName = String((stream && stream.displayName) || "").trim();
    return displayName || String((stream && stream.name) || "").trim();
  }

  function hasCustomDisplayName(stream) {
    const displayName = String((stream && stream.displayName) || "").trim();
    const name = String((stream && stream.name) || "").trim();
    return Boolean(displayName && name && displayName !== name);
  }

  function filteredMultiBitrateStreams() {
    const query = String(state.multiBitrateFilter || "").trim().toLowerCase();
    if (!query) return state.multiBitrateStreams;
    return state.multiBitrateStreams.filter((stream) => {
      const haystack = [
        stream.displayName,
        stream.name,
        stream.authMode,
        ...stream.variants.flatMap((variant) => [variant.name, variant.streamName])
      ]
        .join(" ")
        .toLowerCase();
      return haystack.includes(query);
    });
  }

  function multiBitrateListItem(stream) {
    const item = document.createElement("button");
    item.type = "button";
    item.className = `multibitrate-item${stream.name === state.multiBitrateSelectedName ? " is-active" : ""}`;
    item.dataset.multibitrateName = stream.name;

    const title = document.createElement("strong");
    title.textContent = streamDisplayName(stream);
    item.appendChild(title);

    if (hasCustomDisplayName(stream)) {
      const technicalName = document.createElement("span");
      technicalName.className = "multibitrate-technical-name";
      technicalName.textContent = stream.name;
      item.appendChild(technicalName);
    }

    const details = document.createElement("span");
    details.textContent = tr("multiBitrateVariantCount", "{count} variants", {
      count: stream.variants.length
    });
    item.appendChild(details);

    const variantNames = document.createElement("small");
    variantNames.textContent = stream.variants
      .map((variant) => `${variant.name || "variant"}:${variant.streamName}`)
      .join(" · ");
    item.appendChild(variantNames);

    return item;
  }

  function renderMultiBitrateForm(stream, options = {}) {
    const preserveDirty = Boolean(options.preserveDirty);
    const busy = state.multiBitrateLoading || state.multiBitrateSaving;
    const creatingNew = state.multiBitrateEditingOriginalName === "";

    if (!preserveDirty) {
      setFieldValue(els.multiBitrateName, stream ? stream.name : "");
      setSelectValue(els.multiBitrateAuthMode, stream ? stream.authMode || "none" : "none");
      setFieldValue(els.multiBitrateAuthToken, stream ? stream.authToken || "" : "");
      if (els.multiBitrateEnabled) els.multiBitrateEnabled.checked = stream ? stream.enabled !== false : true;
      renderMultiBitrateVariantRows(stream ? stream.variants : []);
    } else if (els.multiBitrateVariantList && els.multiBitrateVariantList.children.length === 0) {
      renderMultiBitrateVariantRows(stream ? stream.variants : []);
    }

    const hasEditable = creatingNew || Boolean(stream) || state.multiBitrateStreams.length === 0;
    els.multiBitrateForm.querySelectorAll("input, select, button").forEach((field) => {
      field.disabled = busy || !hasEditable;
    });
    if (els.deleteMultiBitrateStream) {
      els.deleteMultiBitrateStream.disabled = busy || !state.multiBitrateEditingOriginalName;
    }
  }

  function renderMultiBitrateVariantRows(variants) {
    if (!els.multiBitrateVariantList) return;
    const rows = variants.length > 0 ? variants : [{ name: "main", streamName: "" }];
    els.multiBitrateVariantList.replaceChildren(
      ...rows.map((variant, index) => multiBitrateVariantRow(variant, index))
    );
  }

  function multiBitrateVariantRow(variant, index) {
    const row = document.createElement("div");
    row.className = "multibitrate-variant-row";
    row.dataset.variantIndex = String(index);

    const main = document.createElement("div");
    main.className = "multibitrate-variant-main";
    main.appendChild(labeledInput("Variant", "text", variant.name || defaultVariantName(index), "variant-name", {
      maxlength: String(STREAM_NAME_MAX_LENGTH),
      title: streamNameValidationMessage()
    }));
    main.appendChild(labeledInput("Canonical stream", "text", variant.streamName || "", "variant-stream", {
      list: "multibitrate-stream-options",
      required: true
    }));

    const remove = document.createElement("button");
    remove.type = "button";
    remove.className = "danger multibitrate-remove-variant";
    remove.dataset.removeMultibitrateVariant = "1";
    remove.textContent = tr("delete", "Удалить");
    main.appendChild(remove);
    row.appendChild(main);

    const advanced = document.createElement("details");
    advanced.className = "multibitrate-variant-advanced";
    advanced.open = multiBitrateVariantHasOverrides(variant);

    const summary = document.createElement("summary");
    summary.textContent = tr("multiBitrateVariantOverrides", "Advanced / Overrides");
    advanced.appendChild(summary);

    const fields = document.createElement("div");
    fields.className = "multibitrate-variant-advanced-fields";
    fields.appendChild(labeledInput("BANDWIDTH", "number", variant.bandwidth == null ? "" : String(variant.bandwidth), "variant-bandwidth", {
      min: "1",
      step: "1"
    }));
    fields.appendChild(
      labeledInput(
        "AVG",
        "number",
        variant.averageBandwidth == null ? "" : String(variant.averageBandwidth),
        "variant-average-bandwidth",
        { min: "1", step: "1" }
      )
    );
    fields.appendChild(labeledInput("Resolution", "text", variant.resolution || "", "variant-resolution", {
      placeholder: "1920x1080"
    }));
    fields.appendChild(labeledInput("FPS", "number", variant.frameRate == null ? "" : String(variant.frameRate), "variant-frame-rate", {
      min: "0.001",
      step: "0.001"
    }));
    fields.appendChild(labeledInput("CODECS", "text", variant.codecs || "", "variant-codecs", {
      placeholder: "avc1.640028"
    }));
    advanced.appendChild(fields);
    row.appendChild(advanced);

    return row;
  }

  function multiBitrateVariantHasOverrides(variant) {
    if (!variant) return false;
    return (
      variant.bandwidth != null ||
      variant.averageBandwidth != null ||
      variant.frameRate != null ||
      Boolean(String(variant.resolution || "").trim()) ||
      Boolean(String(variant.codecs || "").trim())
    );
  }

  function labeledInput(labelText, type, value, className, attrs = {}) {
    const label = document.createElement("label");
    const span = document.createElement("span");
    span.textContent = labelText;
    const input = document.createElement("input");
    input.type = type;
    input.value = value == null ? "" : String(value);
    input.className = className;
    Object.entries(attrs).forEach(([key, attrValue]) => {
      if (attrValue === true) input.setAttribute(key, "");
      else if (attrValue !== false && attrValue != null) input.setAttribute(key, String(attrValue));
    });
    label.appendChild(span);
    label.appendChild(input);
    return label;
  }

  function defaultVariantName(index) {
    return index === 0 ? "main" : `variant-${index + 1}`;
  }

  function startNewMultiBitrateStream() {
    if (!confirmDiscardMultiBitrateChanges()) return;
    state.multiBitrateSelectedName = null;
    state.multiBitrateEditingOriginalName = "";
    state.multiBitrateFormDirty = false;
    renderMultiBitrateStreams();
    if (els.multiBitrateName) els.multiBitrateName.focus();
  }

  function selectMultiBitrateStream(name) {
    if (!name || name === state.multiBitrateSelectedName) return;
    if (!confirmDiscardMultiBitrateChanges()) return;
    state.multiBitrateSelectedName = name;
    state.multiBitrateEditingOriginalName = name;
    state.multiBitrateFormDirty = false;
    renderMultiBitrateStreams();
  }

  function confirmDiscardMultiBitrateChanges() {
    if (!state.multiBitrateFormDirty) return true;
    return window.confirm(tr("discardUnsavedChanges", "Сбросить несохранённые изменения?"));
  }

  function markMultiBitrateFormDirty() {
    state.multiBitrateFormDirty = true;
    state.formDirty = true;
  }

  function addMultiBitrateVariantRow() {
    if (!els.multiBitrateVariantList) return;
    const index = els.multiBitrateVariantList.querySelectorAll(".multibitrate-variant-row").length;
    els.multiBitrateVariantList.appendChild(
      multiBitrateVariantRow({ name: defaultVariantName(index), streamName: "" }, index)
    );
    state.multiBitrateFormDirty = true;
    state.formDirty = true;
  }

  function removeMultiBitrateVariantRow(button) {
    const row = button && button.closest(".multibitrate-variant-row");
    if (row) row.remove();
    state.multiBitrateFormDirty = true;
    state.formDirty = true;
  }

  async function saveMultiBitrateStream(event) {
    event.preventDefault();
    const stream = multiBitratePayloadFromForm();
    const original = state.multiBitrateEditingOriginalName || stream.name;
    const nextStreams = state.multiBitrateStreams
      .filter((item) => item.name !== original && item.name !== stream.name)
      .concat([stream]);

    await persistMultiBitrateStreams(nextStreams, stream.name);
    toast(tr("multiBitrateStreamSaved", "Multi-bitrate поток сохранён"));
  }

  async function deleteSelectedMultiBitrateStream() {
    const original = state.multiBitrateEditingOriginalName || state.multiBitrateSelectedName;
    if (!original) return;
    if (
      !window.confirm(
        tr("deleteMultiBitrateStreamConfirm", "Удалить multi-bitrate поток {name}?", { name: original })
      )
    ) {
      return;
    }

    const nextStreams = state.multiBitrateStreams.filter((stream) => stream.name !== original);
    await persistMultiBitrateStreams(nextStreams, null);
    toast(tr("multiBitrateStreamDeleted", "Multi-bitrate поток удалён"));
  }

  async function persistMultiBitrateStreams(streams, selectedName) {
    state.multiBitrateSaving = true;
    renderMultiBitrateStreams();
    try {
      const data = await jsonApi("/api/config", "PATCH", { multiBitrateStreams: streams });
      state.serverConfig = data || state.serverConfig;
      state.selectedName = selectedName;
      state.preferredSelectedName = selectedName;
      state.creatingNew = false;
      state.formDirty = false;
      state.lastFormKey = null;
      resetRangesState();
      state.multiBitrateSelectedName = selectedName;
      state.multiBitrateEditingOriginalName = selectedName;
      state.multiBitrateFormDirty = false;
      renderServerConfig();
      await loadMultiBitrateStreams();
      await loadStreams(true, { forceRender: true, refreshRanges: false });
    } finally {
      state.multiBitrateSaving = false;
      renderMultiBitrateStreams();
    }
  }

  function multiBitratePayloadFromForm() {
    const name =
      (els.multiBitrateName && els.multiBitrateName.value.trim()) ||
      (els.name && els.name.value.trim()) ||
      "";
    if (!name) throw new Error(tr("multiBitrateNameRequired", "Введите имя multi-bitrate потока"));
    const original = state.multiBitrateEditingOriginalName || "";
    if (!original || name !== original) requireValidStreamName(name);
    const canonicalNames = canonicalStreamNames();
    if (canonicalNames.has(name)) {
      throw new Error(tr("multiBitrateNameConflictsWithStream", "Имя уже занято canonical потоком"));
    }
    const duplicateOriginal = original || name;
    if (name !== duplicateOriginal && state.multiBitrateStreams.some((stream) => stream.name === name)) {
      throw new Error(tr("multiBitrateNameAlreadyExists", "Multi-bitrate поток с таким именем уже существует"));
    }

    const authMode =
      (els.multiBitrateAuthMode && els.multiBitrateAuthMode.value) ||
      (els.authMode && els.authMode.value) ||
      "none";
    const authToken =
      (els.multiBitrateAuthToken && els.multiBitrateAuthToken.value.trim()) ||
      (els.authToken && els.authToken.value.trim()) ||
      "";
    const displayName = els.displayName ? els.displayName.value.trim() : "";
    const variants = multiBitrateVariantPayloads(canonicalNames);
    if (variants.length === 0) {
      throw new Error(tr("multiBitrateVariantRequired", "Добавьте хотя бы один поток"));
    }

    const payload = {
      name,
      enabled: els.multiBitrateEnabled ? Boolean(els.multiBitrateEnabled.checked) : Boolean(els.enabled && els.enabled.checked),
      authMode,
      variants
    };
    if (displayName) payload.displayName = displayName;
    if (authToken) payload.authToken = authToken;
    return payload;
  }

  function multiBitrateVariantPayloads(canonicalNames) {
    return [...els.multiBitrateVariantList.querySelectorAll(".multibitrate-variant-row")].map((row, index) => {
      const variantName = fieldValue(row, ".variant-name") || defaultVariantName(index);
      const streamName = fieldValue(row, ".variant-stream");
      requireValidStreamName(variantName);
      if (!streamName) throw new Error(tr("variantStreamRequired", "Выберите canonical stream для variant {name}", { name: variantName }));
      if (!canonicalNames.has(streamName)) {
        throw new Error(tr("variantStreamUnknown", "Canonical stream не найден: {name}", { name: streamName }));
      }

      const variant = { name: variantName, streamName };
      putOptionalPositiveInteger(variant, "bandwidth", fieldValue(row, ".variant-bandwidth"), "BANDWIDTH");
      putOptionalPositiveInteger(variant, "averageBandwidth", fieldValue(row, ".variant-average-bandwidth"), "AVERAGE-BANDWIDTH");
      putOptionalPositiveNumber(variant, "frameRate", fieldValue(row, ".variant-frame-rate"), "FRAME-RATE");

      const resolution = fieldValue(row, ".variant-resolution");
      if (resolution) {
        if (!/^\d+x\d+$/.test(resolution)) {
          throw new Error(tr("variantResolutionInvalid", "Resolution должен быть в формате 1920x1080"));
        }
        variant.resolution = resolution;
      }

      const codecs = fieldValue(row, ".variant-codecs");
      if (codecs) variant.codecs = codecs;
      return variant;
    });
  }

  function fieldValue(parent, selector) {
    const field = parent.querySelector(selector);
    return field && "value" in field ? field.value.trim() : "";
  }

  function putOptionalPositiveInteger(target, key, value, label) {
    if (!value) return;
    const parsed = Number(value);
    if (!Number.isInteger(parsed) || parsed <= 0) throw new Error(`${label}: expected positive integer`);
    target[key] = parsed;
  }

  function putOptionalPositiveNumber(target, key, value, label) {
    if (!value) return;
    const parsed = Number(value);
    if (!Number.isFinite(parsed) || parsed <= 0) throw new Error(`${label}: expected positive number`);
    target[key] = parsed;
  }

  function renderStorageVolumes() {
    const { storage, hasRuntimeStatus } = currentStorageSource();
    const volumes = storageDisplayVolumes(storage, hasRuntimeStatus);
    const summary = storage.summary || storageSummaryFromVolumes(volumes);
    const health = hasRuntimeStatus
      ? storageHealth(summary)
      : {
          label: tr("storageHealthConfigOnly", "конфиг"),
          className: "is-neutral",
          title: tr("storageRuntimeStatusUnavailable", "Runtime status хранилища пока недоступен")
        };
    renderStorageConfigControls();

    if (els.storageStatusBadge) {
      els.storageStatusBadge.textContent = health.label;
      els.storageStatusBadge.className = `storage-status-badge ${health.className}`;
      els.storageStatusBadge.title = health.title || "";
    }

    if (els.storageVolumeSummary) {
      renderStatusRows(
        els.storageVolumeSummary,
        [
          [tr("storageMode", "Режим"), storageModeLabel(storage.mode)],
          [tr("storageWritePolicy", "Политика записи"), storageWritePolicyLabel(storage.writePolicy)],
          [
            tr("storageOnline", "Онлайн"),
            hasRuntimeStatus
              ? `${summary.online || 0}/${summary.total || volumes.length}`
              : `-/${summary.total || volumes.length}`
          ],
          [
            tr("storageWritable", "Доступно для записи"),
            `${summary.writable || 0}/${summary.enabled || volumes.length}`
          ],
          [tr("storageActiveWrites", "Активные записи"), summary.activeWrites || 0],
          [tr("storageRetentionPending", "Ожидает очистки"), summary.retentionPending || 0]
        ],
        "storage-summary-row"
      );
    }

    if (!els.storageVolumeList) return;
    els.storageVolumeList.replaceChildren();

    if (volumes.length === 0) {
      const empty = document.createElement("div");
      empty.className = "storage-volume-empty";
      empty.textContent = tr("storageVolumesNotConfigured", "Тома хранения не настроены");
      els.storageVolumeList.appendChild(empty);
      return;
    }

    volumes.forEach((volume) => {
      els.storageVolumeList.appendChild(storageVolumeItem(volume));
    });
  }

  function storageVolumeItem(volume) {
    const item = document.createElement("div");
    item.className = "storage-volume-item";
    item.classList.toggle("is-selected", volume.id && volume.id === state.storageVolumeEditId);

    const head = document.createElement("div");
    head.className = "storage-volume-item-head";

    const title = document.createElement("div");
    title.className = "storage-volume-title";
    const name = document.createElement("strong");
    name.textContent = volume.id || "-";
    const root = document.createElement("span");
    root.textContent = volume.root || "";
    root.title = volume.root || "";
    title.append(name, root);

    const badges = document.createElement("div");
    badges.className = "storage-volume-badges";
    badges.append(
      storageBadge(storageStateLabel(volume.state || "unknown"), storageStateClass(volume)),
      storageBadge(
        volume.enabled ? tr("storageEnabled", "включён") : tr("storageDisabled", "выключен"),
        volume.enabled ? "is-good" : "is-neutral"
      ),
      storageBadge(
        volume.configuredWritable ? tr("storageWriteOn", "запись включена") : tr("storageWriteOff", "запись выключена"),
        volume.configuredWritable ? "is-good" : "is-neutral"
      )
    );

    head.append(title, badges);
    item.appendChild(head);

    const metrics = document.createElement("div");
    metrics.className = "storage-volume-metrics";
    [
      [tr("storageUsed", "Использовано"), storageUsedLabel(volume)],
      [tr("storageFree", "Свободно"), formatBytes(volume.freeBytes)],
      [tr("storageCatalog", "Каталог"), tr("storageCatalogShards", "{count} шардов", { count: volume.catalogShardCount || 0 })],
      [
        tr("storageRetention", "Очистка"),
        tr("storageRetentionPendingValue", "{count} ожидает", { count: volume.retentionPendingCount || 0 })
      ],
      [
        tr("storageWrites", "Записи"),
        tr("storageWritesActiveValue", "{count} активно", { count: volume.activeWriteCount || 0 })
      ],
      [
        tr("storageMount", "Точка монтирования"),
        volume.mountpoint ||
          (volume.mounted
            ? tr("storageMounted", "смонтирован")
            : tr("storageNotMounted", "не смонтирован"))
      ]
    ].forEach(([label, value]) => {
      const row = document.createElement("div");
      row.className = "storage-volume-metric";
      const labelEl = document.createElement("span");
      labelEl.textContent = label;
      const valueEl = document.createElement("strong");
      valueEl.textContent = value == null || value === "" ? "-" : String(value);
      row.append(labelEl, valueEl);
      metrics.appendChild(row);
    });
    item.appendChild(metrics);

    if (volume.lastError) {
      const error = document.createElement("div");
      error.className = "storage-volume-error";
      error.textContent = volume.lastError;
      item.appendChild(error);
    }

    const catalogReport = volume.id ? state.storageVolumeCatalogReports.get(volume.id) : null;
    if (catalogReport) {
      item.appendChild(storageCatalogReportBlock(catalogReport));
    }

    const actions = document.createElement("div");
    actions.className = "storage-volume-actions";
    const volumeEnabled = volume.enabled !== false;
    [
      ["edit", tr("edit", "Изменить"), ""],
      ["audit", tr("storageAudit", "Проверить"), ""],
      volumeEnabled
        ? ["disable", tr("storageDisable", "Выключить"), "danger"]
        : ["enable", tr("storageEnable", "Включить"), ""],
      !volumeEnabled
        ? ["drain", tr("storageWriteOffAction", "Выключить запись"), "", true]
        : volume.configuredWritable
        ? ["drain", tr("storageWriteOffAction", "Выключить запись"), ""]
        : ["writable-on", tr("storageWriteOnAction", "Включить запись"), ""],
      ["rebuild-catalog", tr("storageRebuildCatalog", "Пересобрать каталог"), ""]
    ].forEach(([action, label, className, forceDisabled]) => {
      const button = document.createElement("button");
      button.type = "button";
      button.dataset.storageVolumeAction = action;
      button.dataset.storageVolumeId = volume.id || "";
      button.textContent = label;
      if (className) button.className = className;
      button.disabled = Boolean(forceDisabled) || state.storageConfigBusy || Boolean(state.storageVolumeBusy) || storageVolumeJobRunning(volume.id);
      actions.appendChild(button);
    });
    const rebuildMode = storageVolumeRebuildModeControl(volume);
    if (rebuildMode) actions.appendChild(rebuildMode);
    item.appendChild(actions);

    return item;
  }

  function storageVolumeRebuildModeControl(volume) {
    if (!volume || !volume.id) return null;

    const label = document.createElement("label");
    label.className = "storage-volume-rebuild-option";
    label.title = tr("storageRebuildModeTitle", "Источник данных для пересборки CameraIndex/VolumeIndex");

    const text = document.createElement("span");
    text.textContent = tr("storageRebuildMode", "режим");

    const select = document.createElement("select");
    select.dataset.storageRebuildMode = volume.id;
    select.disabled =
      state.storageConfigBusy || Boolean(state.storageVolumeBusy) || storageVolumeJobRunning(volume.id);

    [
      ["hour-indexes", tr("storageRebuildModeHourIndexes", "из HourIndex")],
      ["preview-daily-index", tr("storageRebuildModePreviewDailyIndex", "Preview из daily PIDX")],
      ["cidx-summary", tr("storageRebuildModeCidxSummary", "Обновить индексы томов из CIDX")],
      ["files", tr("storageRebuildModeFiles", "из файлов сегментов")]
    ].forEach(([value, label]) => {
      const option = document.createElement("option");
      option.value = value;
      option.textContent = label;
      select.appendChild(option);
    });
    select.value = storageVolumeRebuildMode(volume.id);

    label.append(text, select);
    return label;
  }

  function storageVolumeRebuildMode(volumeId) {
    const mode = state.storageCatalogRebuildModeByVolume.get(volumeId);
    return ["hour-indexes", "preview-daily-index", "cidx-summary", "files"].includes(mode) ? mode : "hour-indexes";
  }

  function storageHealth(summary) {
    const total = Number(summary.total || 0);
    const enabled = Number(summary.enabled || 0);
    const offline = Number(summary.offline || 0);
    const writable = Number(summary.writable || 0);
    const full = Number(summary.full || 0);
    const readOnly = Number(summary.readOnly || 0);
    const pending = Number(summary.retentionPending || 0);

    if (!total) return { label: tr("storageHealthNone", "нет"), className: "is-neutral" };
    if (offline || full || readOnly || pending) {
      return {
        label: tr("storageHealthWarning", "внимание"),
        className: "is-warn",
        title: `offline=${offline}, full=${full}, readOnly=${readOnly}, retentionPending=${pending}`
      };
    }
    if (!writable && enabled) return { label: tr("storageHealthReadOnly", "только чтение"), className: "is-warn" };
    return { label: tr("storageHealthOk", "ok"), className: "is-good" };
  }

  function storageStateClass(volume) {
    if (volume.writable) return "is-good";
    if (volume.online || volume.state === "disabled") return "is-neutral";
    return "is-bad";
  }

  function storageBadge(label, className) {
    const badge = document.createElement("span");
    badge.className = `storage-volume-badge ${className || "is-neutral"}`;
    badge.textContent = label;
    return badge;
  }

  function rememberStorageCatalogReport(volumeId, action, report) {
    if (!volumeId || !report) return;
    const next = new Map(state.storageVolumeCatalogReports || []);
    next.set(volumeId, {
      ...report,
      kind: "report",
      requestedAction: action,
      rememberedAt: new Date().toISOString()
    });
    state.storageVolumeCatalogReports = next;
  }

  function rememberStorageCatalogJob(job) {
    const key = storageCatalogOperationKey(job);
    if (!key) return;
    if (job.id && job.status !== "running") {
      state.storageCatalogConcurrencyDraftByJob.delete(job.id);
      if (state.storageCatalogConcurrencyEditingJobId === job.id) {
        state.storageCatalogConcurrencyEditingJobId = null;
        state.storageCatalogConcurrencyEditingUntil = 0;
      }
    }
    const next = new Map(state.storageVolumeCatalogReports || []);
    next.set(key, {
      ...job,
      kind: "job",
      rememberedAt: new Date().toISOString()
    });
    state.storageVolumeCatalogReports = next;
  }

  function storageVolumeJobRunning(volumeId) {
    if (!volumeId) return false;
    const operation = state.storageVolumeCatalogReports.get(volumeId);
    return operation && operation.kind === "job" && operation.status === "running";
  }

  function streamCatalogOperationKey(streamOrName) {
    const name = typeof streamOrName === "string" ? streamOrName : streamOrName && streamOrName.name;
    return name ? `stream:${name}` : "";
  }

  function storageCatalogOperationKey(job) {
    if (!job) return "";
    if (job.cameraName) return streamCatalogOperationKey(job.cameraName);
    return job.volumeId || "";
  }

  function streamCatalogJobRunning(streamOrName) {
    const key = streamCatalogOperationKey(streamOrName);
    if (!key) return false;
    const operation = state.storageVolumeCatalogReports.get(key);
    return operation && operation.kind === "job" && operation.status === "running";
  }

  function renderStreamCatalogOperation(stream) {
    if (!els.streamCatalogOperation) return;
    const key = streamCatalogOperationKey(stream);
    const operation = key ? state.storageVolumeCatalogReports.get(key) : null;
    els.streamCatalogOperation.innerHTML = "";
    els.streamCatalogOperation.hidden = !operation;
    if (!operation) return;
    els.streamCatalogOperation.appendChild(storageCatalogReportBlock(operation));
  }

  function storageCatalogReportBlock(operation) {
    const job = operation && operation.kind === "job" ? operation : null;
    const report = job ? job.result : operation;
    const progress = job ? job.progress || {} : {};
    const rebuildMode = storageCatalogRebuildMode(job, report);
    const volume = report && report.volume ? report.volume : { id: job ? job.volumeId : "" };
    const block = document.createElement("div");
    block.className = "storage-volume-operation";

    const head = document.createElement("div");
    head.className = "storage-volume-operation-head";
    const title = document.createElement("strong");
    title.textContent = storageCatalogActionTitle(job || report);
    head.append(
      title,
      storageBadge(storageOperationStatusLabel(job, report), storageOperationStatusClass(job, report))
    );
    block.appendChild(head);

    if (job) {
      block.appendChild(storageCatalogJobProgress(job));
      const concurrencyControl = storageCatalogJobConcurrencyControl(job);
      if (concurrencyControl) block.appendChild(concurrencyControl);
      const actions = storageCatalogJobActions(job);
      if (actions) block.appendChild(actions);
    }
    const activeSchedulerProgress =
      job && job.status === "running" ? storageCatalogSchedulerProgressItems(progress) : [];

    const details = document.createElement("details");
    details.className = "storage-volume-operation-details";
    const detailsKey = storageCatalogDetailsKey(operation);
    const storedDetailsOpen = detailsKey ? state.storageCatalogDetailsOpenByKey.get(detailsKey) : undefined;
    details.open =
      storedDetailsOpen == null ? Boolean(job && job.status === "running") : storedDetailsOpen === true;
    if (detailsKey) {
      details.dataset.storageCatalogDetails = detailsKey;
      details.addEventListener("toggle", () => {
        state.storageCatalogDetailsOpenByKey.set(detailsKey, details.open);
      });
    }
    const summary = document.createElement("summary");
    summary.textContent = tr("storageCatalogDetails", "Детали проверки");
    details.appendChild(summary);

    const grid = document.createElement("div");
    grid.className = "storage-volume-operation-grid";
    [
      [tr("storageOperationStatus", "Статус"), storageOperationStatusLabel(job, report)],
      [
        tr("storageOperationMode", "Режим"),
        (job ? job.dryRun : report.dryRun) ? tr("storageOperationDryRun", "проверка без записи") : tr("storageOperationWrite", "пересборка с записью")
      ],
      rebuildMode ? [tr("storageOperationRebuildMode", "Источник пересборки"), storageCatalogRebuildModeLabel(rebuildMode)] : null,
      [tr("storageOperationCameras", "Камеры"), storageCatalogCameraValue(volume, progress)],
      job ? [tr("storageOperationCatalogConcurrency", "Шедуллеры"), storageCatalogConcurrencyValue(progress)] : null,
      job ? [tr("storageOperationElapsed", "Время выполнения"), formatDurationMs(job.elapsedMs)] : null,
      job && job.status === "running" ? [tr("storageOperationEta", "Осталось"), job.etaMs == null ? "-" : formatDurationMs(job.etaMs)] : null,
      job ? [tr("storageOperationLastProgress", "Последний прогресс"), storageCatalogLastProgressLabel(job)] : null,
      [tr("storageOperationHours", "Часы"), formatNumber(volume.hours || progress.hours || 0)],
      [tr("storageOperationSegments", "Сегменты"), formatNumber(volume.segments || progress.segments || 0)],
      [tr("storageOperationRetentionPending", "Ожидает очистки"), formatNumber(volume.retentionPending || 0)],
      [tr("storageOperationStarted", "Начато"), formatOptionalIsoDateTime((report && report.startedAt) || (job && job.startedAt))],
      [tr("storageOperationCompleted", "Завершено"), formatOptionalIsoDateTime((report && report.completedAt) || (job && job.completedAt))],
      job ? [tr("storageOperationJobId", "Job"), job.id] : null,
      job && job.cameraName ? [tr("stream", "Поток"), job.cameraName] : null,
      !activeSchedulerProgress.length && progress.currentCamera ? [tr("storageOperationCurrentCamera", "Текущая камера"), progress.currentCamera] : null,
      !activeSchedulerProgress.length && progress.cameraHoursTotal ? [tr("storageOperationCameraHours", "Часы камеры"), storageCatalogRatioValue(progress.cameraHoursDone, progress.cameraHoursTotal)] : null,
      !activeSchedulerProgress.length && progress.currentHour ? [tr("storageOperationCurrentHour", "Текущий час"), progress.currentHour] : null,
      !activeSchedulerProgress.length && progress.cameraHourSegmentsTotal ? [tr("storageOperationCameraHourSegments", "Сегменты часа"), storageCatalogRatioValue(progress.cameraHourSegmentsDone, progress.cameraHourSegmentsTotal)] : null,
      [tr("storageOperationProblems", "Проблемы"), storageCatalogProblemLabel(report)]
    ]
      .filter(Boolean)
      .concat(volume.catalogPath ? [[tr("storageOperationCatalogPath", "Файл каталога"), volume.catalogPath]] : [])
      .forEach(([label, value]) => {
        const row = document.createElement("div");
        row.className = "storage-volume-operation-row";
        const labelEl = document.createElement("span");
        labelEl.textContent = label;
        const valueEl = document.createElement("strong");
        valueEl.textContent = value == null || value === "" ? "-" : String(value);
        valueEl.title = valueEl.textContent;
        row.append(labelEl, valueEl);
        grid.appendChild(row);
      });
    details.appendChild(grid);
    if (activeSchedulerProgress.length) {
      details.appendChild(storageCatalogSchedulerProgress(job));
    }
    block.appendChild(details);

    return block;
  }

  function storageCatalogDetailsKey(operation) {
    if (!operation) return "";
    if (operation.kind === "job" && operation.id) return `job:${operation.id}`;
    const key = storageCatalogOperationKey(operation);
    const action = operation.requestedAction || operation.action || "";
    return key ? `${key}:${action || "catalog"}` : "";
  }

  function storageCatalogJobProgress(job) {
    const progress = job && job.progress ? job.progress : {};
    const percent = storageCatalogJobPercent(job);
    const wrap = document.createElement("div");
    wrap.className = "storage-volume-operation-progress";

    const bar = document.createElement("div");
    bar.className = "storage-volume-operation-progress-bar";
    const fill = document.createElement("span");
    fill.style.width = `${percent}%`;
    bar.appendChild(fill);

    const label = document.createElement("div");
    label.className = "storage-volume-operation-progress-label";
    const labelParts = [
      tr("storageOperationProgressValue", "{percent}% · {phase}", {
        percent: formatNumber(percent),
        phase: storageProgressPhaseLabel(progress.phase || job.status)
      })
    ];
    if (job && job.status === "running") {
      if (job.elapsedMs != null) {
        labelParts.push(
          tr("storageOperationElapsedShort", "идёт {value}", {
            value: formatDurationMs(job.elapsedMs)
          })
        );
      }
      if (job.etaMs != null) {
        labelParts.push(
          tr("storageOperationEtaShort", "осталось {value}", {
            value: formatDurationMs(job.etaMs)
          })
        );
      }
      if (job.progressStale) {
        labelParts.push(
          tr("storageOperationProgressStaleShort", "нет обновлений {value}", {
            value: formatDurationMs(job.lastProgressAgeMs)
          })
        );
      }
    }
    label.textContent = labelParts.join(" · ");

    wrap.append(bar, label);
    return wrap;
  }

  function storageCatalogSchedulerProgress(job) {
    const items = storageCatalogSchedulerProgressItems(job && job.progress);
    if (!items.length) return null;

    const wrap = document.createElement("div");
    wrap.className = "storage-volume-scheduler-progress";

    const head = document.createElement("div");
    head.className = "storage-volume-scheduler-progress-head";
    const title = document.createElement("span");
    title.textContent = tr("storageCatalogActiveSchedulers", "Активные шедуллеры");
    const count = document.createElement("strong");
    count.textContent = formatNumber(items.length);
    head.append(title, count);

    const list = document.createElement("div");
    list.className = "storage-volume-scheduler-progress-list";

    items.forEach((item, index) => {
      const row = document.createElement("div");
      row.className = "storage-volume-scheduler-progress-item";

      const line = document.createElement("div");
      line.className = "storage-volume-scheduler-progress-title";
      const slot = document.createElement("strong");
      slot.textContent = tr("storageCatalogSchedulerSlot", "#{value}", {
        value: formatNumber(item.schedulerIndex || index + 1)
      });
      const camera = document.createElement("span");
      camera.textContent = item.cameraName || "-";
      camera.title = camera.textContent;
      line.append(slot, camera);

      const meta = document.createElement("div");
      meta.className = "storage-volume-scheduler-progress-meta";
      meta.textContent = storageCatalogSchedulerProgressMeta(item);

      row.append(line, meta);
      list.appendChild(row);
    });

    wrap.append(head, list);
    return wrap;
  }

  function storageCatalogSchedulerProgressItems(progress) {
    const items = progress && Array.isArray(progress.catalogSchedulerProgress)
      ? progress.catalogSchedulerProgress
      : [];
    return items
      .filter(item => item && typeof item === "object")
      .slice()
      .sort((a, b) => Number(a.schedulerIndex || 0) - Number(b.schedulerIndex || 0));
  }

  function storageCatalogSchedulerProgressMeta(item) {
    const parts = [storageProgressPhaseLabel(item.phase)];
    if (item.currentHour) {
      parts.push(tr("storageCatalogSchedulerCurrentHour", "час {value}", { value: item.currentHour }));
    }
    if (item.cameraHoursTotal) {
      parts.push(
        tr("storageCatalogSchedulerHours", "часы {value}", {
          value: storageCatalogRatioValue(item.cameraHoursDone, item.cameraHoursTotal)
        })
      );
    }
    if (item.cameraHourSegmentsTotal) {
      parts.push(
        tr("storageCatalogSchedulerSegments", "сегменты {value}", {
          value: storageCatalogRatioValue(item.cameraHourSegmentsDone, item.cameraHourSegmentsTotal)
        })
      );
    }
    return parts.filter(Boolean).join(" · ");
  }

  function storageCatalogJobActions(job) {
    if (!job || job.status !== "running" || !job.id) return null;

    const wrap = document.createElement("div");
    wrap.className = "storage-volume-operation-actions";

    const cancel = document.createElement("button");
    cancel.type = "button";
    cancel.className = "danger";
    cancel.dataset.storageCatalogJobCancel = job.id;
    cancel.textContent = tr("storageCatalogJobCancel", "Отменить job");
    wrap.appendChild(cancel);

    return wrap;
  }

  function storageCatalogJobConcurrencyControl(job) {
    if (!job || job.status !== "running" || !job.id) return null;
    const progress = job.progress || {};
    const min = boundedInteger(progress.catalogConcurrencyMin, 1, 1, Number.MAX_SAFE_INTEGER);
    const max = boundedInteger(progress.catalogConcurrencyMax, min, min, Number.MAX_SAFE_INTEGER);
    if (max <= min) return null;
    const target = boundedInteger(
      progress.catalogConcurrencyTarget || progress.catalogConcurrency,
      min,
      min,
      max
    );
    const draft = state.storageCatalogConcurrencyDraftByJob.get(job.id);
    const value = draft == null ? target : boundedInteger(draft, target, min, max);
    const active = Number(progress.catalogConcurrencyActive);

    const wrap = document.createElement("div");
    wrap.className = "storage-volume-operation-concurrency";

    const title = document.createElement("span");
    title.textContent = tr("storageCatalogSchedulers", "Шедуллеры пересборки");

    const input = document.createElement("input");
    input.type = "range";
    input.min = String(min);
    input.max = String(max);
    input.step = "1";
    input.value = String(value);
    input.dataset.storageCatalogJobConcurrency = job.id;
    input.dataset.storageCatalogConcurrencyMin = String(min);
    input.dataset.storageCatalogConcurrencyMax = String(max);
    input.dataset.storageCatalogConcurrencyTarget = String(target);
    input.dataset.storageCatalogConcurrencyActive = Number.isFinite(active) ? String(active) : "";
    input.setAttribute("aria-label", title.textContent);

    const valueEl = document.createElement("strong");
    renderStorageCatalogConcurrencyValue(input, valueEl);

    wrap.append(title, input, valueEl);
    return wrap;
  }

  function renderStorageCatalogConcurrencyValue(input, valueEl) {
    if (!input || !valueEl) return;
    const min = boundedInteger(input.dataset.storageCatalogConcurrencyMin, 1, 1, Number.MAX_SAFE_INTEGER);
    const max = boundedInteger(input.dataset.storageCatalogConcurrencyMax, min, min, Number.MAX_SAFE_INTEGER);
    const fallback = boundedInteger(input.dataset.storageCatalogConcurrencyTarget, min, min, max);
    const current = boundedInteger(input.value, fallback, min, max);
    const active = Number(input.dataset.storageCatalogConcurrencyActive);
    valueEl.textContent = tr("storageCatalogSchedulersValue", "{value} / {max}", {
      value: current,
      max
    });
    if (Number.isFinite(active) && active >= 0) {
      valueEl.title = tr("storageCatalogSchedulersActiveValue", "{active} активно / {value} задано", {
        active: formatNumber(active),
        value: current
      });
    } else {
      valueEl.title = "";
    }
  }

  function storageCatalogConcurrencyInput(event) {
    if (!(event.target instanceof Element)) return null;
    return event.target.closest("[data-storage-catalog-job-concurrency]");
  }

  function handleStorageCatalogConcurrencyInput(event) {
    const input = storageCatalogConcurrencyInput(event);
    if (!input) return;
    const jobId = input.dataset.storageCatalogJobConcurrency;
    if (!jobId) return;
    state.storageCatalogConcurrencyEditingJobId = jobId;
    state.storageCatalogConcurrencyEditingUntil = Date.now() + 3_000;
    state.storageCatalogConcurrencyDraftByJob.set(jobId, input.value);
    renderStorageCatalogConcurrencyValue(input, input.parentElement && input.parentElement.querySelector("strong"));
  }

  function handleStorageCatalogConcurrencyChange(event) {
    const input = storageCatalogConcurrencyInput(event);
    if (!input) return;
    const jobId = input.dataset.storageCatalogJobConcurrency;
    if (!jobId) return;
    state.storageCatalogConcurrencyEditingJobId = jobId;
    state.storageCatalogConcurrencyEditingUntil = Date.now() + 30_000;
    state.storageCatalogConcurrencyDraftByJob.set(jobId, input.value);
    guarded(() => updateStorageCatalogJobConcurrency(jobId, input.value));
  }

  function beginStorageCatalogConcurrencyEdit(event) {
    const input = storageCatalogConcurrencyInput(event);
    if (!input) return;
    const jobId = input.dataset.storageCatalogJobConcurrency;
    if (jobId) {
      state.storageCatalogConcurrencyEditingJobId = jobId;
      state.storageCatalogConcurrencyEditingUntil = Date.now() + 1_500;
    }
  }

  function storageCatalogConcurrencyEditActive() {
    return Boolean(
      state.storageCatalogConcurrencyEditingJobId &&
        Date.now() < (state.storageCatalogConcurrencyEditingUntil || 0)
    );
  }

  function storageCatalogRebuildModeInput(event) {
    if (!(event.target instanceof Element)) return null;
    return event.target.closest("[data-storage-rebuild-mode]");
  }

  function rememberStorageCatalogRebuildMode(select, holdMs = 1_500) {
    if (!select) return;
    const volumeId = select.dataset.storageRebuildMode;
    if (!volumeId) return;
    state.storageCatalogRebuildModeEditingVolumeId = volumeId;
    state.storageCatalogRebuildModeEditingUntil = Date.now() + holdMs;
    state.storageCatalogRebuildModeByVolume.set(volumeId, select.value);
  }

  function handleStorageCatalogRebuildModeInput(event) {
    const select = storageCatalogRebuildModeInput(event);
    if (!select) return;
    rememberStorageCatalogRebuildMode(select);
  }

  function beginStorageCatalogRebuildModeEdit(event) {
    const select = storageCatalogRebuildModeInput(event);
    if (!select) return;
    const volumeId = select.dataset.storageRebuildMode;
    if (!volumeId) return;
    state.storageCatalogRebuildModeEditingVolumeId = volumeId;
    state.storageCatalogRebuildModeEditingUntil = Date.now() + 30_000;
  }

  function storageCatalogRebuildModeEditActive() {
    return Boolean(
      state.storageCatalogRebuildModeEditingVolumeId &&
        Date.now() < (state.storageCatalogRebuildModeEditingUntil || 0)
    );
  }

  function storageCatalogControlEditActive() {
    return storageCatalogConcurrencyEditActive() || storageCatalogRebuildModeEditActive();
  }

  function storageCatalogJobPercent(job) {
    const progress = job && job.progress ? job.progress : {};
    const percent = Number(progress.percent);
    if (Number.isFinite(percent)) return Math.max(0, Math.min(100, percent));
    if (job && job.status === "completed") return 100;
    return 0;
  }

  function storageCatalogRebuildMode(job, report) {
    const progress = job && job.progress ? job.progress : {};
    return progress.catalogRebuildMode || (report && report.catalogRebuildMode) || "";
  }

  function storageCatalogRebuildModeLabel(mode) {
    switch (mode) {
      case "files":
        return tr("storageRebuildModeFiles", "из файлов сегментов");
      case "hour-indexes":
        return tr("storageRebuildModeHourIndexes", "из HourIndex");
      case "preview-daily-index":
        return tr("storageRebuildModePreviewDailyIndex", "Preview из daily PIDX");
      case "cidx-summary":
        return tr("storageRebuildModeCidxSummary", "Обновить индексы томов из CIDX");
      default:
        return mode || "-";
    }
  }

  function storageCatalogActionTitle(report) {
    if (report && report.cameraName) {
      return tr("streamCatalogRebuildStatus", "Пересборка каталога потока");
    }
    const action = (report && (report.action || report.requestedAction)) || "";
    if (action === "rebuild_catalog" || action === "rebuild-catalog") {
      return tr("storageLastRebuild", "Последняя пересборка каталога");
    }
    return tr("storageLastCheck", "Последняя проверка");
  }

  function storageOperationStatusLabel(job, report) {
    if (job) return storageCatalogJobStatusLabel(job.status, report && report.status);
    return storageCatalogStatusLabel(report && report.status);
  }

  function storageOperationStatusClass(job, report) {
    if (job) return storageCatalogJobStatusClass(job.status, report && report.status);
    return storageCatalogStatusClass(report && report.status);
  }

  function storageCatalogJobStatusLabel(status, resultStatus) {
    if (status === "running") return tr("storageJobStatusRunning", "выполняется");
    if (status === "completed") return tr("storageJobStatusCompleted", "завершено");
    if (status === "cancelled") return tr("storageJobStatusCancelled", "отменено");
    if (status === "failed") {
      const detail = resultStatus ? ` / ${storageCatalogStatusLabel(resultStatus)}` : "";
      return `${tr("storageJobStatusFailed", "ошибка")}${detail}`;
    }
    return status || tr("unknown", "неизвестно");
  }

  function storageCatalogJobStatusClass(status, resultStatus) {
    if (status === "running") return "is-neutral";
    if (status === "completed") return "is-good";
    if (status === "cancelled") return "is-warn";
    if (resultStatus === "skipped") return "is-warn";
    return "is-bad";
  }

  function storageCatalogStatusLabel(status) {
    switch (status) {
      case "ok":
        return tr("storageCatalogStatusOk", "ok");
      case "skipped":
        return tr("storageCatalogStatusSkipped", "пропущено");
      case "error":
        return tr("storageCatalogStatusError", "ошибка");
      default:
        return status || tr("unknown", "неизвестно");
    }
  }

  function storageCatalogStatusClass(status) {
    if (status === "ok") return "is-good";
    if (status === "skipped") return "is-warn";
    return "is-bad";
  }

  function storageCatalogProblemLabel(report) {
    const volume = report && report.volume ? report.volume : {};
    if (volume.reason) return volume.reason;
    if (volume.status && volume.status !== "audited") return volume.status;
    if (report && report.status && report.status !== "ok") return storageCatalogStatusLabel(report.status);
    return tr("storageOperationNoProblems", "нет");
  }

  function storageCatalogCameraValue(volume, progress) {
    if (volume.cameras != null) return formatNumber(volume.cameras);
    if (progress.cameras != null) return formatNumber(progress.cameras);
    if (progress.camerasTotal) {
      return storageCatalogRatioValue(progress.camerasDone, progress.camerasTotal);
    }
    return "0";
  }

  function storageCatalogRatioValue(done, total) {
    return `${formatNumber(done || 0)} / ${formatNumber(total || 0)}`;
  }

  function storageCatalogConcurrencyValue(progress) {
    const target = Number(progress.catalogConcurrencyTarget || progress.catalogConcurrency);
    const active = Number(progress.catalogConcurrencyActive);
    const max = Number(progress.catalogConcurrencyMax);
    if (!Number.isFinite(target) || target <= 0) return "-";
    if (Number.isFinite(active) && active >= 0 && active !== target) {
      return tr("storageCatalogSchedulersDetailValue", "{active} активно / {target} задано", {
        active: formatNumber(active),
        target: formatNumber(target)
      });
    }
    if (Number.isFinite(max) && max > 0) {
      return tr("storageCatalogSchedulersValue", "{value} / {max}", {
        value: formatNumber(target),
        max: formatNumber(max)
      });
    }
    return formatNumber(target);
  }

  function storageCatalogLastProgressLabel(job) {
    if (!job) return "-";
    const lastAt = formatOptionalIsoDateTime(job.lastProgressAt || (job.progress && job.progress.updatedAt));
    const age = job.lastProgressAgeMs == null ? "" : formatDurationMs(job.lastProgressAgeMs);
    if (job.status === "running" && age) {
      const suffix = job.progressStale ? tr("storageProgressStale", "нет свежих обновлений") : tr("storageProgressFresh", "обновляется");
      return `${age} · ${suffix}`;
    }
    return lastAt || "-";
  }

  function boundedInteger(value, fallback, min, max) {
    const parsed = Number.parseInt(value, 10);
    const number = Number.isFinite(parsed) ? parsed : fallback;
    return Math.max(min, Math.min(max, number));
  }

  function storageProgressPhaseLabel(phase) {
    switch (phase) {
      case "queued":
        return tr("storageProgressQueued", "в очереди");
      case "started":
      case "audit_started":
      case "rebuild_started":
        return tr("storageProgressStarted", "запуск");
      case "scan_started":
        return tr("storageProgressScanStarted", "сканирование");
      case "camera_started":
        return tr("storageProgressCameraStarted", "камера");
      case "hour_started":
        return tr("storageProgressHourStarted", "индексация часа");
      case "hour_progress":
        return tr("storageProgressHourProgress", "индексация сегментов");
      case "hour_done":
        return tr("storageProgressHourDone", "индексация часов");
      case "camera_done":
        return tr("storageProgressCameraDone", "камера готова");
      case "save_started":
        return tr("storageProgressSaveStarted", "запись каталога");
      case "save_completed":
        return tr("storageProgressSaveCompleted", "каталог записан");
      case "ok":
        return tr("storageProgressOk", "готово");
      case "skipped":
        return tr("storageProgressSkipped", "пропущено");
      case "cancelled":
        return tr("storageProgressCancelled", "отменено");
      case "error":
      case "failed":
        return tr("storageProgressFailed", "ошибка");
      default:
        return phase || "-";
    }
  }

  function storageUsedLabel(volume) {
    if (volume.usedPercent == null) return "-";
    return `${formatNumber(volume.usedPercent)}% / ${formatBytes(volume.totalBytes)}`;
  }

  function storageModeLabel(mode) {
    switch (mode) {
      case "single_volume":
        return tr("storageModeSingleVolume", "один том");
      case "multi_volume":
        return tr("storageModeMultiVolume", "несколько томов");
      default:
        return mode || "-";
    }
  }

  function storageWritePolicyLabel(policy) {
    if (!policy || typeof policy !== "object") return "-";
    return [
      storageWritePolicyTokenLabel(policy.type),
      storageWritePolicyTokenLabel(policy.scope),
      policy.volumeId
    ]
      .filter(Boolean)
      .join(" / ");
  }

  function storageWritePolicyTokenLabel(value) {
    switch (value) {
      case "single":
        return tr("storagePolicySingle", "один том");
      case "round_robin":
        return tr("storagePolicyRoundRobin", "round-robin");
      case "weighted_round_robin":
        return tr("storagePolicyWeightedRoundRobin", "взвешенный round-robin");
      case "least_used":
        return tr("storagePolicyLeastUsed", "наименее заполненный");
      case "global":
        return tr("storagePolicyGlobal", "глобально");
      case "camera_segment":
        return tr("storagePolicyCameraSegment", "сегменты камеры");
      case "camera":
        return tr("storagePolicyCamera", "камеры по дискам");
      default:
        return value;
    }
  }

  function storageStateLabel(value) {
    switch (value) {
      case "writable":
        return tr("storageStateWritable", "доступен для записи");
      case "online":
        return tr("storageStateOnline", "онлайн");
      case "disabled":
        return tr("storageStateDisabled", "выключен");
      case "offline":
        return tr("storageStateOffline", "оффлайн");
      case "read_only":
        return tr("storageStateReadOnly", "только чтение");
      case "full":
        return tr("storageStateFull", "заполнен");
      case "configured":
        return tr("storageStateConfigured", "настроен");
      default:
        return value || tr("unknown", "неизвестно");
    }
  }

  async function runStorageVolumeAction(volumeId, action) {
    if (!volumeId || !action || state.storageVolumeBusy) return;
    if (action === "edit") {
      selectStorageVolumeForEdit(volumeId);
      return;
    }
    const confirmActions = new Set(["disable", "drain", "rebuild-catalog"]);
    if (
      confirmActions.has(action) &&
      !window.confirm(
        tr("storageActionConfirm", "Выполнить действие {action} для тома хранения {volumeId}?", {
          action: storageActionLabel(action),
          volumeId
        })
      )
    ) {
      return;
    }

    const payload = storageVolumeActionPayload(volumeId, action);
    if (action === "rebuild-catalog" && state.storageCatalogRebuildModeEditingVolumeId === volumeId) {
      state.storageCatalogRebuildModeEditingVolumeId = null;
      state.storageCatalogRebuildModeEditingUntil = 0;
    }
    state.storageVolumeBusy = `${volumeId}:${action}`;
    renderStorageVolumes();
    try {
      const result = await jsonApi(`/api/storage/volumes/${encodeURIComponent(volumeId)}/${action}`, "POST", payload);
      if (result && result.storageCatalogJob) {
        rememberStorageCatalogJob(result.storageCatalogJob);
        scheduleStorageCatalogJobPoll();
        toast(storageCatalogJobStartedToast(result.storageCatalogJob));
        return;
      }
      if (result && result.storageCatalog) {
        rememberStorageCatalogReport(volumeId, action, result.storageCatalog);
      }
      if (result && result.storage) {
        state.storageStatus = result.storage;
      } else {
        await loadStorageVolumes();
      }
      toast(storageVolumeActionToast(action, result));
    } catch (error) {
      const body = error && error.body;
      if ((action === "audit" || action === "rebuild-catalog") && body && body.storageCatalog) {
        rememberStorageCatalogReport(volumeId, action, body.storageCatalog);
        toast(storageVolumeActionToast(action, body));
        return;
      }
      throw error;
    } finally {
      state.storageVolumeBusy = null;
      renderStorageVolumes();
    }
  }

  function storageVolumeActionPayload(volumeId, action) {
    if (action === "rebuild-catalog") {
      return {
        catalogRebuildMode: storageVolumeRebuildMode(volumeId)
      };
    }

    return {};
  }

  function storageCatalogJobStartedToast(job) {
    return tr("storageCatalogJobStartedToast", "{action}: job {jobId} запущен", {
      action: storageActionLabel(job && job.action ? job.action : ""),
      jobId: job && job.id ? job.id : "-"
    });
  }

  function scheduleStorageCatalogJobPoll(delayMs = 1000) {
    if (state.storageVolumeJobPollTimer) return;
    state.storageVolumeJobPollTimer = window.setTimeout(() => {
      state.storageVolumeJobPollTimer = null;
      guarded(pollStorageCatalogJobs);
    }, delayMs);
  }

  async function pollStorageCatalogJobs() {
    const runningJobs = [...(state.storageVolumeCatalogReports || new Map()).values()].filter(
      (operation) => operation && operation.kind === "job" && operation.status === "running" && operation.id
    );
    if (!runningJobs.length) return;

    let hasRunning = false;
    let hasCompleted = false;

    for (const job of runningJobs) {
      const data = await api(`/api/storage/catalog-jobs/${encodeURIComponent(job.id)}`);
      const updatedJob = data && data.storageCatalogJob ? data.storageCatalogJob : null;
      if (!updatedJob) continue;
      rememberStorageCatalogJob(updatedJob);
      if (updatedJob.status === "running") hasRunning = true;
      if (["completed", "failed", "cancelled"].includes(updatedJob.status)) hasCompleted = true;
    }

    if (hasCompleted) {
      await loadStorageVolumes();
    } else {
      if (!storageCatalogControlEditActive()) renderStorageVolumes();
    }
    if (!storageCatalogControlEditActive()) renderSelected();

    if (hasRunning) scheduleStorageCatalogJobPoll();
  }

  async function updateStorageCatalogJobConcurrency(jobId, value) {
    if (!jobId) return;
    const concurrency = boundedInteger(value, 1, 1, Number.MAX_SAFE_INTEGER);
    try {
      const result = await jsonApi(`/api/storage/catalog-jobs/${encodeURIComponent(jobId)}/concurrency`, "POST", {
        concurrency
      });
      if (result && result.storageCatalogJob) {
        state.storageCatalogConcurrencyDraftByJob.delete(jobId);
        rememberStorageCatalogJob(result.storageCatalogJob);
        renderStorageVolumes();
        if (result.storageCatalogJob.status === "running") scheduleStorageCatalogJobPoll();
        const progress = result.storageCatalogJob.progress || {};
        toast(
          tr("storageCatalogSchedulersUpdated", "Шедуллеры пересборки: {value}", {
            value: progress.catalogConcurrencyTarget || progress.catalogConcurrency || concurrency
          })
        );
      }
    } finally {
      if (state.storageCatalogConcurrencyEditingJobId === jobId) {
        state.storageCatalogConcurrencyEditingJobId = null;
        state.storageCatalogConcurrencyEditingUntil = 0;
      }
    }
  }

  function promptStreamCatalogRebuildSchedulers(stream) {
    const key = streamCatalogOperationKey(stream);
    const operation = key ? state.storageVolumeCatalogReports.get(key) : null;
    const progress = operation && operation.progress ? operation.progress : {};
    const initial = boundedInteger(
      progress.catalogConcurrencyTarget || progress.catalogConcurrency || 1,
      1,
      1,
      Number.MAX_SAFE_INTEGER
    );
    const value = window.prompt(
      tr("streamCatalogRebuildSchedulersPrompt", "Шедуллеры пересборки каталога потока"),
      String(initial)
    );
    if (value === null) return null;
    const schedulers = boundedInteger(value, initial, 1, Number.MAX_SAFE_INTEGER);
    if (!Number.isFinite(schedulers) || schedulers < 1) {
      throw new Error(tr("storageCatalogSchedulersInvalid", "Некорректное число шедуллеров"));
    }
    return schedulers;
  }

  async function cancelStorageCatalogJob(jobId) {
    if (!jobId) return;
    if (
      !window.confirm(
        tr("storageCatalogJobCancelConfirm", "Отменить фоновую задачу пересборки/проверки каталога {jobId}?", {
          jobId
        })
      )
    ) {
      return;
    }

    const result = await jsonApi(`/api/storage/catalog-jobs/${encodeURIComponent(jobId)}/cancel`, "POST", {});
    if (result && result.storageCatalogJob) {
      rememberStorageCatalogJob(result.storageCatalogJob);
      renderStorageVolumes();
      renderSelected();
      toast(
        tr("storageCatalogJobCancelledToast", "Job {jobId} отменён", {
          jobId
        })
      );
    }
  }

  function storageVolumeActionToast(action, result) {
    if (action === "audit" || action === "rebuild-catalog") {
      const report = result && result.storageCatalog && result.storageCatalog.volume;
      if (report) {
        return tr("storageCatalogActionToast", "{action}: {hours} ч / {segments} сегментов", {
          action: storageActionLabel(action),
          hours: report.hours || 0,
          segments: report.segments || 0
        });
      }
    }
    if (action === "drain" && result && result.status) {
      return tr("storageDrainActionToast", "{action}: {status}", {
        action: storageActionLabel(action),
        status: storageDrainStatusLabel(result.status)
      });
    }

    return tr("storageActionCompletedToast", "Том хранения: {action} выполнено", {
      action: storageActionLabel(action)
    });
  }

  function storageActionLabel(action) {
    switch (action) {
      case "edit":
        return tr("edit", "Изменить");
      case "disable":
        return tr("storageDisable", "Выключить");
      case "enable":
        return tr("storageEnable", "Включить");
      case "writable-off":
        return tr("storageWriteOffAction", "Выключить запись");
      case "writable-on":
        return tr("storageWriteOnAction", "Включить запись");
      case "drain":
        return tr("storageWriteOffAction", "Выключить запись");
      case "audit":
        return tr("storageAudit", "Проверить");
      case "rebuild-catalog":
      case "rebuild_catalog":
        return tr("storageRebuildCatalog", "Пересобрать каталог");
      default:
        return action || "-";
    }
  }

  function storageDrainStatusLabel(status) {
    switch (status) {
      case "draining":
        return tr("storageDrainStatusDraining", "ждём завершения активных записей");
      case "drained":
        return tr("storageDrainStatusDrained", "запись выключена");
      default:
        return status || "-";
    }
  }

  function serverConfigPayload() {
    const payload = {};
    els.globalConfigFields.forEach((field) => {
      const key = field.dataset.globalConfigField;
      const type = GLOBAL_CONFIG_FIELD_TYPES[key] || "string";
      const value = globalConfigFieldValue(field, key, type);
      if (value !== undefined) payload[key] = value;
    });
    payload.previewEnabled =
      payload.previewMp4CacheEnabled === true || payload.previewJpegEnabled === true;
    return payload;
  }

  function globalConfigFieldValue(field, key, type) {
    if (type === "boolean") return field.checked;

    const value = field.value.trim();
    if (type === "optional-password") return value || undefined;
    if (type === "optional-string") return value || null;
    if (type === "string") {
      if (!value) throw new Error(`${key}: empty value`);
      return value;
    }
    if (type === "integer") {
      if (!value) throw new Error(`${key}: empty value`);
      const parsed = Number(value);
      if (!Number.isInteger(parsed)) throw new Error(`${key}: expected integer`);
      return parsed;
    }
    if (type === "number") {
      if (!value) throw new Error(`${key}: empty value`);
      const parsed = Number(value);
      if (!Number.isFinite(parsed)) throw new Error(`${key}: expected number`);
      return parsed;
    }
    if (type === "seconds-to-ms") {
      if (!value) throw new Error(`${key}: empty value`);
      const parsed = Number(value);
      if (!Number.isFinite(parsed) || parsed <= 0) throw new Error(`${key}: expected positive seconds`);
      return Math.round(parsed * 1000);
    }
    if (type === "non-negative-seconds-to-ms") {
      if (value === "") throw new Error(`${key}: empty value`);
      return nonNegativeSecondsToMs(value, key);
    }
    return value;
  }

  function toast(message) {
    els.toast.textContent = message;
    els.toast.classList.add("is-visible");
    window.clearTimeout(toast.timer);
    toast.timer = window.setTimeout(() => els.toast.classList.remove("is-visible"), 3200);
  }

  function selectedStream() {
    return streamItemByName(state.selectedName);
  }

  function streamItemByName(name) {
    if (!name) return null;
    return state.streams.find((stream) => stream.name === name) || multiBitrateStreamItemByName(name);
  }

  function multiBitrateStreamItemByName(name) {
    const stream = state.multiBitrateStreams.find((item) => item.name === name);
    return stream ? multiBitrateStreamItem(stream) : null;
  }

  function streamItems() {
    return state.streams.concat(state.multiBitrateStreams.map(multiBitrateStreamItem));
  }

  function multiBitrateStreamItem(stream) {
    return {
      name: stream.name,
      displayName: stream.displayName || "",
      source: multiBitrateSourceSummary(stream),
      sourceType: "multi_bitrate_hls",
      enabled: stream.enabled !== false,
      authMode: stream.authMode || "none",
      authToken: stream.authToken || "",
      variants: stream.variants || [],
      multiBitrate: true,
      running: false,
      stopping: false,
      runtimeDesired: false,
      supervisorRunning: false,
      restarting: false,
      archiveEnabled: false,
      disableAudio: false
    };
  }

  function multiBitrateSourceSummary(stream) {
    const variants = Array.isArray(stream && stream.variants) ? stream.variants : [];
    return variants
      .map((variant) => `${variant.name || "variant"}:${variant.streamName}`)
      .join(" · ");
  }

  function isMultiBitrateStream(stream) {
    return Boolean(stream && stream.sourceType === "multi_bitrate_hls");
  }

  function canonicalStreamNames() {
    return new Set(state.streams.map((stream) => stream.name));
  }

  function loadStreamPageSize() {
    const parsed = Number(storageValue(window.localStorage, STREAM_PAGE_SIZE_KEY));
    return STREAM_PAGE_SIZE_OPTIONS.includes(parsed) ? parsed : DEFAULT_STREAM_PAGE_SIZE;
  }

  function saveStreamPageSize(value) {
    window.localStorage.setItem(STREAM_PAGE_SIZE_KEY, String(value));
  }

  function loadBooleanSetting(key, fallback) {
    const value = storageValue(window.localStorage, key);
    if (value === "true") return true;
    if (value === "false") return false;
    return fallback;
  }

  function saveBooleanSetting(key, value) {
    window.localStorage.setItem(key, String(Boolean(value)));
  }

  function storageValue(storage, key) {
    return storage.getItem(key);
  }

  async function loadStreams(keepSelection = true, options = {}) {
    if (state.streamsLoading) {
      state.pendingStreamsRefresh = {
        keepSelection,
        options: { ...options, forceRender: Boolean(options.forceRender) }
      };
      return;
    }
    state.streamsLoading = true;
    const forceRender = Boolean(options.forceRender);
    const refreshRanges = options.refreshRanges !== false;

    try {
      await doLoadStreams(keepSelection, forceRender, refreshRanges, options.selectName || "");
    } finally {
      state.streamsLoading = false;
      const pending = state.pendingStreamsRefresh;
      state.pendingStreamsRefresh = null;
      if (pending) {
        window.setTimeout(() => guarded(() => loadStreams(pending.keepSelection, pending.options)), 0);
      }
    }
  }

  async function doLoadStreams(keepSelection, forceRender, refreshRanges, selectName = "") {
    const data = await api("/api/streams");
    let streams = data.streams || [];
    const optimisticName = state.optimisticStream && state.optimisticStream.name;
    const optimisticLoaded = Boolean(optimisticName && streams.some((stream) => stream.name === optimisticName));
    if (state.optimisticStream && !optimisticLoaded) {
      streams = [state.optimisticStream, ...streams];
    }

    const requestedSelection = String(selectName || state.preferredSelectedName || "").trim();
    const previousSelectedName = state.selectedName;
    const previousSignature = state.streamsSignature;
    const nextSignature = streamsSignature(streams);
    state.streams = streams;
    state.streamsSignature = nextSignature;
    pruneBulkSelection();
    if (requestedSelection && streamItemByName(requestedSelection)) {
      state.selectedName = requestedSelection;
      state.creatingNew = false;
    } else if (state.creatingNew) {
      state.selectedName = null;
    } else if (!keepSelection || !streamItemByName(state.selectedName)) {
      const items = streamItems();
      state.selectedName = items[0] ? items[0].name : null;
    }
    if (optimisticLoaded) {
      if (state.preferredSelectedName === optimisticName) state.preferredSelectedName = null;
      state.optimisticStream = null;
    }

    const selectionChanged = previousSelectedName !== state.selectedName;
    const streamsChanged = previousSignature !== nextSignature;
    if (selectionChanged) resetPlayerState();
    if (selectionChanged) updateAdminRoute();
    if (forceRender || streamsChanged || selectionChanged) {
      renderStreams();
    } else {
      renderStreamSummary();
    }
    renderLicenseStatus();
    renderSelected();
    renderMultiBitrateStreams();
    if (refreshRanges) {
      await loadRanges({ forceRender: forceRender || selectionChanged });
    }
    const selected = selectedStream();
    if (state.activeTab === "logs" && els.autoRefreshLogs.checked && !isMultiBitrateStream(selected)) {
      await loadLogs();
    }
    if (state.activePage === "logs" && els.autoRefreshEvents.checked) {
      await loadEvents();
    }
    if (state.activeTab === "ffprobe" && !isMultiBitrateStream(selected)) {
      await loadFfprobe();
    }
    if (state.activePage === "clients") {
      await loadSessions();
    }
    if (onvifEventsAutoRefreshEnabled()) {
      await loadOnvifEvents(state.onvifEditingId, { forceRanges: true });
    }
  }

  function renderStreams() {
    els.streamList.innerHTML = "";
    const fragment = document.createDocumentFragment();
    renderStreamSummary();
    const streams = filteredStreams();
    clampStreamPage(streams.length);
    renderStreamPagination(streams.length);
    if (streamItems().length === 0) {
      renderStreamEmpty(tr("noStreams", "Потоков нет"));
      updateBulkToolbar();
      updateStreamSidebarScrollTop();
      return;
    }
    if (streams.length === 0) {
      renderStreamEmpty(tr("nothingFound", "Ничего не найдено"));
      updateBulkToolbar();
      updateStreamSidebarScrollTop();
      return;
    }
    for (const stream of pageStreams(streams)) {
      const item = document.createElement("div");
      item.className = `stream-item${stream.name === state.selectedName ? " is-active" : ""}`;
      item.tabIndex = 0;
      item.setAttribute("role", "button");
      item.dataset.streamName = stream.name;

      const checkbox = document.createElement("input");
      checkbox.type = "checkbox";
      checkbox.className = "stream-select";
      checkbox.checked = state.bulkSelection.has(stream.name);
      checkbox.disabled = !streamBulkSelectable(stream);
      checkbox.setAttribute("aria-label", tr("selectStreamNamed", "Выделить {name}", { name: streamDisplayName(stream) }));
      if (streamBulkSelectable(stream)) checkbox.dataset.selectStream = stream.name;
      item.appendChild(checkbox);

      const main = document.createElement("div");
      main.className = "stream-main";

      const title = document.createElement("span");
      title.className = "stream-title";

      const titleContent = document.createElement("span");
      titleContent.className = "stream-title-content";

      const displayName = document.createElement("span");
      displayName.className = "stream-display-name";
      displayName.textContent = streamDisplayName(stream);
      titleContent.appendChild(displayName);
      titleContent.appendChild(streamTags(stream));
      title.appendChild(titleContent);

      const dot = document.createElement("span");
      dot.className = `dot ${dotClass(stream)}`;
      title.appendChild(dot);
      main.appendChild(title);

      if (hasCustomDisplayName(stream)) {
        const technicalName = document.createElement("span");
        technicalName.className = "stream-technical-name";
        technicalName.textContent = stream.name;
        main.appendChild(technicalName);
      }

      const source = document.createElement("span");
      source.className = "stream-source";
      source.textContent = stream.source || "";
      main.appendChild(source);
      item.appendChild(main);

      const actions = document.createElement("div");
      actions.className = "stream-quick-actions";
      if (streamRuntimeActionable(stream)) {
        actions.appendChild(quickActionButton(tr("start", "Старт"), "start"));
        actions.appendChild(quickActionButton(tr("stop", "Стоп"), "stop", "danger"));
      }
      item.appendChild(actions);

      fragment.appendChild(item);
    }
    els.streamList.appendChild(fragment);
    updateBulkToolbar();
    updateStreamSidebarScrollTop();
  }

  function updateStreamSidebarScrollTop() {
    updatePanelScrollTop(els.streamsSidebar, els.streamSidebarScrollTop, state.activePage === "main");
  }

  function updatePanelScrollTop(panel, button, active = true) {
    if (!panel || !button) return;

    window.requestAnimationFrame(() => {
      const canScroll = panel.scrollHeight > panel.clientHeight + 24;
      const scrolled = panel.scrollTop > 120;
      const visible = active && canScroll && scrolled && panelInViewport(panel);
      button.hidden = !visible;
      if (button.classList.contains("panel-scroll-top")) {
        if (visible) positionPanelScrollTop(panel, button);
        else resetPanelScrollTopPosition(button);
      }
    });

  }

  function managementTokenStatusText(config) {
    if (config.managementTokenSource === "config") {
      return tr("effectiveTokenInConfig", "Effective token задан в config");
    }
    if (config.managementTokenSource === "environment") {
      return tr("effectiveTokenInEnvironment", "Effective token задан в environment");
    }
    if (config.managementTokenConfigured === true) {
      return tr("managementTokenConfigured", "Management token задан");
    }
    return tr("managementTokenNotConfigured", "Management token не задан");
  }

  function panelInViewport(panel) {
    const rect = panel.getBoundingClientRect();
    return rect.bottom > 0 && rect.top < window.innerHeight && rect.right > 0 && rect.left < window.innerWidth;
  }

  function positionPanelScrollTop(panel, button) {
    const rect = panel.getBoundingClientRect();
    const size = button.offsetWidth || 42;
    const inset = 16;
    const left = Math.min(rect.right - size - inset, window.innerWidth - size - inset);
    const top = Math.min(rect.bottom - size - inset, window.innerHeight - size - inset);
    button.style.left = `${Math.max(rect.left + inset, left)}px`;
    button.style.top = `${Math.max(rect.top + inset, top)}px`;
  }

  function resetPanelScrollTopPosition(button) {
    button.style.left = "";
    button.style.top = "";
  }

  function updatePageModeClasses() {
    document.body.classList.toggle(
      "is-onvif-camera-columns",
      state.activePage === "onvif"
    );
  }

  function scrollStreamsSidebarTop() {
    scrollPanelTop(els.streamsSidebar);
    updateStreamSidebarScrollTop();
  }

  function updateOnvifColumnScrollTops() {
    const active = state.activePage === "onvif";
    updatePanelScrollTop(els.onvifListPanel, els.onvifListScrollTop, active && state.onvifView === "list");
    updatePanelScrollTop(
      els.onvifDeviceWorkspace,
      els.onvifWorkspaceScrollTop,
      active && state.onvifView === "detail"
    );
  }

  function scrollPanelTop(panel) {
    if (!panel) return;
    panel.scrollTo({ top: 0, behavior: "smooth" });
  }

  function renderStreamSummary() {
    const stats = streamStats();
    const items = [
      { label: tr("total", "Всего"), value: stats.total, status: "total", filter: "all", icon: "total-streams", title: tr("totalStreamsTitle", "Все потоки в конфиге") },
      { label: tr("configOn", "Config on"), value: stats.enabled, status: "enabled", filter: "enabled", icon: "config-on", title: tr("configOnTitle", "Потоки, включённые в конфиге") },
      { label: tr("configOff", "Config off"), value: stats.disabled, status: "disabled", filter: "disabled", icon: "config-off", title: tr("configOffTitle", "Потоки, выключенные в конфиге") },
      {
        label: tr("runtimeOn", "Runtime on"),
        value: stats.runtimeDesired,
        status: "ffmpeg-running",
        filter: "runtime-on",
        icon: "runtime-on",
        title: tr("runtimeOnTitle", "Потоки, которые должны быть запущены сейчас")
      },
      {
        label: tr("runtimeOff", "Runtime off"),
        value: stats.runtimeStopped,
        status: "disabled",
        filter: "runtime-off",
        icon: "runtime-off",
        title: tr("runtimeOffTitle", "Потоки, которые сейчас не должны быть запущены")
      },
      {
        label: tr("writingArchive", "Пишут архив"),
        value: stats.archiveWriting,
        status: "archive",
        filter: "archive-writing",
        icon: "archive-writing",
        title: tr("writingArchiveTitle", "Потоки, у которых сейчас идёт запись архива")
      },
      {
        label: tr("notWritingArchive", "Не пишут архив"),
        value: stats.archiveNotWriting,
        status: "archive-missing",
        filter: "archive-not-writing",
        icon: "archive-not-writing",
        title: tr("notWritingArchiveTitle", "Потоки, где runtime нужен, но архив сейчас не пишется")
      },
      {
        label: tr("ingestOk", "Ingest ok"),
        value: stats.ffmpegRunning,
        status: "ffmpeg-running",
        filter: "ffmpeg-running",
        icon: "ingest-ok",
        title: tr("ingestOkTitle", "Потоки, где ingest producer жив и отдаёт данные")
      },
      {
        label: tr("ingestMissing", "Ingest нет"),
        value: stats.ffmpegFailed,
        status: "ffmpeg-failed",
        filter: "ffmpeg-failed",
        icon: "ingest-missing",
        title: tr("ingestMissingTitle", "Потоки, где runtime нужен, но ingest producer не жив")
      },
      {
        label: tr("streamWarnings", "Warnings"),
        value: stats.warnings,
        status: "warnings",
        filter: "warnings",
        icon: "warnings",
        title: tr("streamWarningsTitle", "Потоки, где за последние 5 минут были ошибки или предупреждения")
      },
      {
        label: tr("ffmpegNif", "FFmpeg NIF"),
        value: stats.ffmpegNif,
        status: "producer",
        filter: "producer-ffmpeg-nif",
        icon: "ffmpeg-nif",
        title: tr("ffmpegNifTitle", "Потоки, которые пишутся через встроенный ffmpeg_nif ingest")
      },
      { label: tr("restartAction", "Restart"), value: stats.restarting, status: "restarting", filter: "restarting", icon: "restart", title: tr("restartTitle", "Потоки, которые сейчас находятся в рестарте") }
    ];

    els.streamSummary.innerHTML = "";
    for (const { label, value, status, filter, icon, title = "" } of items) {
      const item = document.createElement("button");
      item.type = "button";
      item.className = `stream-stat is-${status}`;
      if (summaryCardActive(filter)) item.classList.add("is-active");
      item.dataset.summaryFilter = filter;
      item.setAttribute("aria-pressed", summaryCardActive(filter) ? "true" : "false");
      item.title = title || label;
      item.setAttribute("aria-label", `${label}: ${value}. ${title || ""}`.trim());
      item.dataset.valueDigits = String(value).length;
      item.innerHTML = `
        <span class="stream-stat-metric">
          <img class="stream-stat-icon" src="${statusIconPath(icon, "tile")}" alt="" aria-hidden="true" loading="lazy">
          <span class="stream-stat-value">${value}</span>
        </span>
        <span class="stream-stat-label">${label}</span>
      `;
      els.streamSummary.appendChild(item);
    }
  }

  function streamStats() {
    const searched = searchFilteredStreams();
    const runtimeCapable = searched.filter((stream) => !isMultiBitrateStream(stream));
    const enabledStreams = searched.filter((stream) => stream.enabled);
    const runtimeStreams = runtimeCapable.filter((stream) => stream.runtimeDesired);
    const archiveRuntimeStreams = runtimeStreams.filter(archiveConfigured);
    return {
      total: streamItems().length,
      enabled: enabledStreams.length,
      disabled: searched.filter((stream) => !stream.enabled).length,
      runtimeDesired: runtimeStreams.length,
      runtimeStopped: runtimeCapable.filter((stream) => !stream.runtimeDesired).length,
      archiveWriting: archiveRuntimeStreams.filter(archiveWriting).length,
      archiveNotWriting: archiveRuntimeStreams.filter((stream) => !archiveWriting(stream)).length,
      ffmpegRunning: runtimeCapable.filter((stream) => stream.runtimeDesired && stream.running).length,
      ffmpegFailed: runtimeCapable.filter((stream) => stream.runtimeDesired && !stream.running).length,
      warnings: runtimeCapable.filter(streamHasWarnings).length,
      ffmpegNif: runtimeCapable.filter((stream) => effectiveIngestProducer(stream) === "ffmpeg_nif").length,
      restarting: runtimeCapable.filter((stream) => stream.restarting).length
    };
  }

  function summaryCardActive(filter) {
    if (filter === "all") return !state.summaryFilter && !state.streamTagFilter && !state.streamFilter.trim();
    return state.summaryFilter === filter;
  }

  function streamsSignature(streams) {
    return JSON.stringify(
      streams.map((stream) => [
        stream.name,
        stream.displayName || "",
        stream.source || "",
        stream.enabled ? 1 : 0,
        stream.running ? 1 : 0,
        stream.restarting ? 1 : 0,
        stream.runtimeDesired ? 1 : 0,
        stream.runtimeOverride || "",
        stream.supervisorRunning ? 1 : 0,
        stream.osPid || "",
        stream.ffmpegStartedAtUnix || "",
        stream.ffmpegUptimeSeconds || "",
        stream.retentionDays ?? "",
        stream.disableAudio ? 1 : 0,
        stream.ingestProducer || "",
        stream.effectiveIngestProducer || "",
        stream.authMode || "",
        stream.authToken || "",
        stream.archiveStatus ? (archiveWriting(stream) ? 1 : 0) : "",
        stream.archiveStatus ? stream.archiveStatus.latestUnix || "" : "",
        stream.archiveStatus ? stream.archiveStatus.lagSeconds || "" : "",
        stream.archiveStatus ? stream.archiveStatus.reason || "" : "",
        stream.archiveStatus ? stream.archiveStatus.message || "" : "",
        stream.warningStatus ? (stream.warningStatus.active ? 1 : 0) : "",
        stream.warningStatus ? stream.warningStatus.count || "" : "",
        stream.warningStatus ? stream.warningStatus.lastAtUnix || "" : "",
        stream.warningStatus ? (stream.warningStatus.sources || []).join(",") : "",
        stream.warningStatus ? stream.warningStatus.lastReason || "" : "",
        stream.warningStatus ? stream.warningStatus.lastLevel || "" : "",
        stream.warningStatus ? stream.warningStatus.lastMessage || "" : "",
        stream.ffprobeSummary ? stream.ffprobeSummary.status || "" : "",
        stream.ffprobeSummary ? stream.ffprobeSummary.videoCodec || "" : "",
        stream.ffprobeSummary ? stream.ffprobeSummary.audioCodec || "" : "",
        stream.ffprobeSummary ? stream.ffprobeSummary.bitRate || "" : ""
      ])
    );
  }

  function rangesSignature(ranges) {
    return ranges.map((range) => `${range.from}:${range.duration}`).join("|");
  }

  function archiveGapReasonsSignature(reasons) {
    return reasons
      .map((reason) =>
        [
          reason.reason || "",
          reason.volumeId || "",
          reason.state || "",
          reason.detail || ""
        ].join(":")
      )
      .join("|");
  }

  function pageStreams(streams = filteredStreams()) {
    const start = (state.streamPage - 1) * state.streamPageSize;
    return streams.slice(start, start + state.streamPageSize);
  }

  function totalStreamPages(count = filteredStreams().length) {
    return Math.max(1, Math.ceil(count / state.streamPageSize));
  }

  function clampStreamPage(count = filteredStreams().length) {
    const pages = totalStreamPages(count);
    state.streamPage = Math.min(Math.max(state.streamPage, 1), pages);
  }

  function renderStreamPagination(count) {
    const pages = totalStreamPages(count);
    const hasRows = count > 0;
    const start = hasRows ? (state.streamPage - 1) * state.streamPageSize + 1 : 0;
    const end = hasRows ? Math.min(count, state.streamPage * state.streamPageSize) : 0;

    els.streamPaginationInfo.textContent = tr("paginationInfo", "{start}-{end} из {count} · стр. {page}/{pages}", {
      start,
      end,
      count,
      page: state.streamPage,
      pages
    });
    els.firstStreamPage.disabled = !hasRows || state.streamPage <= 1;
    els.prevStreamPage.disabled = !hasRows || state.streamPage <= 1;
    els.nextStreamPage.disabled = !hasRows || state.streamPage >= pages;
    els.lastStreamPage.disabled = !hasRows || state.streamPage >= pages;
    els.streamPageSize.value = String(state.streamPageSize);
  }

  function setStreamPage(page) {
    state.streamPage = page;
    renderStreams();
  }

  function setStreamPageSize(value) {
    const parsed = Number(value);
    if (!STREAM_PAGE_SIZE_OPTIONS.includes(parsed)) return;
    state.streamPageSize = parsed;
    state.streamPage = 1;
    saveStreamPageSize(parsed);
    renderStreams();
  }

  async function selectStream(name) {
    const stream = streamItemByName(name);
    if (!stream) return;
    if (state.selectedName !== stream.name) resetPlayerState();
    state.selectedName = stream.name;
    state.preferredSelectedName = null;
    state.optimisticStream = null;
    state.creatingNew = false;
    state.formDirty = false;
    state.multiBitrateFormDirty = false;
    updateAdminRoute();
    resetRangesState();
    renderStreams();
    renderSelected();
    if (isMultiBitrateStream(stream)) return;
    await loadRanges();
    if (state.activeTab === "logs") await loadLogs();
    if (state.activeTab === "ffprobe") await loadFfprobe();
  }

  function quickActionButton(label, action, className = "") {
    const button = document.createElement("button");
    button.type = "button";
    button.className = `mini-button${className ? ` ${className}` : ""}`;
    button.textContent = label;
    button.dataset.streamAction = action;
    return button;
  }

  function streamBulkSelectable(stream) {
    return !isMultiBitrateStream(stream);
  }

  function streamRuntimeActionable(stream) {
    return !isMultiBitrateStream(stream);
  }

  function streamTags(stream) {
    const tags = document.createElement("span");
    tags.className = "stream-tags";
    for (const spec of streamTagSpecs(stream)) {
      tags.appendChild(streamTag(spec));
    }
    return tags;
  }

  function streamTagSpecs(stream) {
    if (isMultiBitrateStream(stream)) {
      return [
        {
          label: "Multi-bitrate HLS",
          status: "media",
          filter: "source:multi-bitrate-hls",
          title: tr("multiBitrateHlsTagTitle", "Playback stream assembled from canonical streams")
        }
      ];
    }
    const summary = stream.ffprobeSummary || null;
    const specs = [];
    const runningWithUptime = stream.running && numberValue(stream.ffmpegUptimeSeconds) > 0;
    const archiveProblem = streamArchiveProblem(stream);
    if (!runningWithUptime) specs.push(producerTagSpec(stream));
    const warningTag = streamWarningTagSpec(stream);
    if (warningTag) specs.push(warningTag);
    const archiveProblemTag = archiveProblemTagSpec(stream);
    if (archiveProblemTag) specs.push(archiveProblemTag);
    if (runningWithUptime) {
      specs.push({
        label: `${effectiveIngestProducer(stream)} ${formatDurationSeconds(stream.ffmpegUptimeSeconds)}`,
        status: archiveProblem ? "warn" : "good",
        filter: streamProducerTagFilter(stream),
        title: producerRuntimeTitle(stream, archiveProblem)
      });
    }
    const onvifTag = onvifTagSpec(stream);
    if (onvifTag) specs.push(onvifTag);
    specs.push(...pushIngestTagSpecs(stream));
    if (summary && summary.status === "ok") {
      const probeStatus = archiveProblem ? "warn" : "media";
      const probeSuffix = archiveProblem ? ` ${tr("cached", "cached")}` : "";
      const probeTitle = ffprobeTagTitle(summary, archiveProblem);
      if (summary.videoCodec) {
        specs.push({
          label: `V ${summary.videoCodec}${probeSuffix}`,
          status: probeStatus,
          filter: `video:${normalizeCodec(summary.videoCodec)}`,
          title: probeTitle
        });
      }
      if (summary.audioCodec) {
        specs.push({
          label: `A ${summary.audioCodec}${probeSuffix}`,
          status: probeStatus,
          filter: `audio:${normalizeCodec(summary.audioCodec)}`,
          title: probeTitle
        });
      }
      if (summary.bitRate) {
        specs.push({
          label: `${formatProbeBitrate(summary.bitRate)}${probeSuffix}`,
          status: probeStatus,
          title: probeTitle
        });
      }
    } else if (summary && summary.status === "error") {
      specs.push({
        label: "ffprobe error",
        status: "bad",
        filter: "ffprobe:error",
        title: summary.error || "ffprobe failed"
      });
    }
    specs.push(webrtcTagSpec(stream));
    return specs;
  }

  function streamWarningTagSpec(stream) {
    if (!streamHasWarnings(stream)) return null;
    return {
      label: "Warnings",
      status: "warn",
      filter: "warnings",
      title: streamWarningTitle(stream.warningStatus)
    };
  }

  function streamHasWarnings(stream) {
    return Boolean(stream && stream.warningStatus && stream.warningStatus.active);
  }

  function streamWarningTitle(status) {
    if (!status || !status.active) return "";
    const windowSeconds = Number(status.windowSeconds) || 300;
    const parts = [
      tr("streamWarningsRecentTitle", "За последние {minutes} минут были ошибки или предупреждения", {
        minutes: Math.max(1, Math.round(windowSeconds / 60))
      })
    ];
    if (Number(status.count) > 0) {
      parts.push(tr("streamWarningsCount", "событий: {count}", { count: Number(status.count) }));
    }
    if (Array.isArray(status.sources) && status.sources.length) {
      parts.push(`source: ${status.sources.join(", ")}`);
    }
    if (status.lastReason) parts.push(`reason: ${status.lastReason}`);
    if (status.lastLevel) parts.push(`level: ${status.lastLevel}`);
    if (status.lastAtUnix) parts.push(formatDateTime(Number(status.lastAtUnix)));
    if (status.lastMessage) parts.push(String(status.lastMessage).slice(0, 160));
    return parts.join(" · ");
  }

  function pushIngestTagSpecs(stream) {
    const push = stream && stream.push ? stream.push : null;
    if (!push || stream.sourceType !== "push") return [];

    const specs = [];
    if (push.publisherKind === "agent") {
      const agent = push.agent || {};
      const status = agent.status || "unknown";
      specs.push({
        label: status === "online" ? "agent online" : "agent offline",
        status: status === "online" ? "good" : "warn",
        filter: `agent:${status}`,
        title: agent.id ? `${agent.name || agent.id} · ${status}` : "SesameAgent publisher"
      });
      const mediaTag = agentMediaStatusTagSpec(push);
      if (mediaTag) specs.push(mediaTag);
    }

    specs.push({
      label: push.session ? "push connected" : "push waiting",
      status: push.session ? "good" : "warn",
      filter: push.session ? "push:connected" : "push:waiting",
      title: push.session
        ? `publisher ${push.session.publisherKind || push.publisherKind || "push"} connected`
        : "waiting for push publisher"
    });
    return specs;
  }

  function agentMediaStatusTagSpec(push) {
    const camera = push && push.agentCamera ? push.agentCamera : null;
    const media = camera && camera.mediaStatus ? camera.mediaStatus : null;
    if (!media) return null;

    const state = agentMediaState(media);
    if (!state || state === "ready") return null;

    const title = agentMediaStatusTitle(media, camera);
    const status =
      state === "connected" || state === "running" ? "good" :
      state === "retrying" || state === "stopped" ? "warn" :
      state === "error" ? "bad" :
      "media";

    return {
      label: `agent media ${state}`,
      status,
      filter: `agent-media:${state}`,
      title
    };
  }

  function onvifTagSpec(stream) {
    const eventSource = stream && stream.onvifEventSource ? stream.onvifEventSource : null;
    if (eventSource && eventSource.source && eventSource.source !== "none") {
      return onvifEventSourceTagSpec(stream, eventSource);
    }

    const status = normalizeOnvifStatus(stream && stream.onvifStatus);
    switch (status) {
      case "on":
        return {
          label: "onvif on",
          status: "good",
          filter: "onvif:on",
          title: tr("streamOnvifCollectorRunning", "Для потока есть ONVIF-сборщик, он включён и сейчас работает")
        };
      case "off":
        return {
          label: "onvif off",
          status: "media",
          filter: "onvif:off",
          title: tr("streamOnvifCollectorOff", "Для потока есть ONVIF-устройство, но сборщик событий отключён")
        };
      case "err":
        return {
          label: "onvif err",
          status: "bad",
          filter: "onvif:err",
          title: tr("streamOnvifCollectorError", "Для потока есть ONVIF-сборщик, но он сейчас не работает")
        };
      default:
        return null;
    }
  }

  function onvifEventSourceTagSpec(stream, eventSource) {
    const source = eventSource.source || "none";
    const status = eventSource.status || "disabled";
    const push = stream && stream.push ? stream.push : null;
    const agentCamera = push && push.agentCamera ? push.agentCamera : null;
    const sourceLabel = source === "agent" ? "agent" : source === "local" ? "local" : source;
    const stateLabel =
      status === "on" ? "on" : status === "offline" ? "offline" : status === "disabled" ? "off" : status;
    const titleParts = [`ONVIF events: ${sourceLabel} ${stateLabel}`];
    if (agentCamera) {
      titleParts.push(agentCamera.name || agentCamera.agentCameraId || "");
      if (agentCamera.onvifStatus) titleParts.push(agentOnvifStatusSummary(agentCamera.onvifStatus));
    }

    return {
      label: source === "agent" ? "ONVIF via agent" : `ONVIF ${sourceLabel}`,
      status: status === "on" ? "good" : status === "offline" ? "bad" : "media",
      filter: `onvif:${source}:${status}`,
      title: titleParts.filter(Boolean).join(" · ")
    };
  }

  function producerTagSpec(stream) {
    const producer = effectiveIngestProducer(stream);
    const configured = stream.ingestProducer || "inherit";
    return {
      label: producer,
      status: "media",
      filter: streamProducerTagFilter(stream),
      title: configured === "inherit" ? "inherits global producer setting" : `configured ${configured}`
    };
  }

  function archiveProblemTagSpec(stream) {
    const status = streamArchiveProblem(stream);
    if (!status) return null;
    return {
      label: archiveProblemLabel(status.reason),
      status: "bad",
      filter: `archive:${status.reason || "unknown"}`,
      title: status.message || "archive is not receiving valid media segments"
    };
  }

  function archiveProblemLabel(reason) {
    switch (reason) {
      case "source_no_media_packets":
        return tr("archiveProblemSourceNoMedia", "source no media");
      case "archive_stale":
        return tr("archiveProblemStale", "archive stale");
      case "no_valid_archive_segments":
        return tr("archiveProblemNoArchive", "no archive");
      case "ingest_not_running":
        return tr("archiveProblemIngestMissing", "ingest нет");
      default:
        return tr("archiveProblemArchiveMissing", "archive нет");
    }
  }

  function streamMediaFresh(stream) {
    if (!stream || !stream.runtimeDesired) return false;
    const status = stream.archiveStatus || null;
    if (!status) return Boolean(stream.running);
    if (status.enabled === false) return Boolean(stream.running);
    return archiveFresh(stream);
  }

  function streamArchiveProblem(stream) {
    const status = stream && stream.archiveStatus ? stream.archiveStatus : null;
    if (!stream || !stream.runtimeDesired || !status || archiveFresh(stream) || status.enabled === false) return null;
    return status;
  }

  function archiveProblemTitle(status) {
    if (!status) return "";
    const label = archiveProblemLabel(status.reason);
    return status.message ? `${label}: ${status.message}` : label;
  }

  function producerRuntimeTitle(stream, archiveProblem) {
    const parts = [];
    if (stream.ffmpegStartedAtUnix) parts.push(`started ${formatDateTime(stream.ffmpegStartedAtUnix)}`);
    if (archiveProblem) parts.push(archiveProblemTitle(archiveProblem));
    return parts.join(". ");
  }

  function ffprobeTagTitle(summary, archiveProblem) {
    const parts = [];
    if (summary && summary.timestamp) {
      parts.push(`ffprobe ${formatIsoDateTime(summary.timestamp)}`);
    }
    if (archiveProblem) {
      parts.push(`${tr("cachedFfprobeBecauseArchiveStale", "cached ffprobe data; media is not fresh")}: ${archiveProblemTitle(archiveProblem)}`);
    }
    return parts.join(". ");
  }

  function streamTag(spec) {
    const { label, status = "media", title = "" } = spec;
    const tag = document.createElement("button");
    const filter = streamTagFilterValue(spec);
    tag.type = "button";
    tag.className = `stream-tag stream-tag-filter is-${status}`;
    if (state.streamTagFilter === filter) tag.classList.add("is-active");
    tag.textContent = label;
    tag.dataset.streamTagFilter = filter;
    tag.dataset.streamTagLabel = label;
    tag.setAttribute("aria-pressed", state.streamTagFilter === filter ? "true" : "false");
    tag.title = title
      ? tr("filterByTagWithTitle", "{title}. Фильтровать по тегу", { title })
      : tr("filterByTag", "Фильтровать по тегу {label}", { label });
    return tag;
  }

  function streamProducerTagFilter(stream) {
    return `producer:${effectiveIngestProducer(stream)}`;
  }

  function streamTagFilterValue(spec) {
    return spec.filter || `${spec.status || "media"}:${spec.label}`;
  }

  function webrtcTagSpec(stream) {
    const summary = stream.ffprobeSummary || null;
    const videoCodec = normalizeCodec(summary && summary.videoCodec);
    const audioCodec = webRtcAudioCodec(summary && summary.audioCodec);
    const hasWebRtcVideoCodec = webRtcCodecAvailable(videoCodec);
    const hasWebRtcAudioCodec = webRtcAudioAvailable(audioCodec);
    const archiveProblem = streamArchiveProblem(stream);
    if (summary && summary.status === "ok" && videoCodec && !hasWebRtcVideoCodec) {
      const title = hevcCodec(videoCodec)
        ? tr("hevcWebrtcRequiresBrowser", "HEVC WebRTC требует браузер с video/H265 или video/HEVC в RTCRtpReceiver capabilities")
        : tr("videoCodecNotSuitableForBrowserWebrtc", "Видео codec {codec} не подходит для браузерного WebRTC", { codec: summary.videoCodec });

      return {
        label: tr("webrtcCodecMissing", "WebRTC codec нет"),
        status: "bad",
        filter: "webrtc:codec-missing",
        title
      };
    }
    if (hasWebRtcVideoCodec) {
      if (archiveProblem) {
        return {
          label: hevcCodec(videoCodec) ? "WebRTC HEVC cached" : "WebRTC cached",
          status: "warn",
          filter: "webrtc:cached",
          title: `${tr("webrtcCodecReadyButMediaStale", "WebRTC codec is compatible, but live media is not fresh")}: ${archiveProblemTitle(archiveProblem)}`
        };
      }
      return {
        label: hevcCodec(videoCodec) ? "WebRTC HEVC" : "WebRTC ready",
        status: "good",
        filter: hevcCodec(videoCodec) ? "webrtc:hevc" : "webrtc:ready",
        title: hevcCodec(videoCodec)
          ? tr("sesameWhepEndpointHevc", "Собственный WHEP endpoint Sesame DVR, HEVC/H.265{audio}", { audio: hasWebRtcAudioCodec ? ", audio passthrough" : "" })
          : tr("sesameWhepEndpoint", "Собственный WHEP endpoint Sesame DVR{audio}", { audio: hasWebRtcAudioCodec ? ", audio passthrough" : "" })
      };
    }
    return {
      label: "WebRTC ?",
      status: "warn",
      filter: "webrtc:unknown",
      title: tr("webrtcRequiresBrowserCodec", "Нужен H.264/AVC или HEVC/H.265 с поддержкой браузера")
    };
  }

  function normalizeCodec(value) {
    return String(value || "").trim().toLowerCase();
  }

  function webRtcCodecAvailable(videoCodec) {
    if (videoCodec === "h264" || videoCodec === "avc1") return true;
    if (hevcCodec(videoCodec)) {
      return browserSupportsAnyWebRtcMime("video", ["video/h265", "video/hevc"]);
    }
    return false;
  }

  function webRtcAudioCodec(audioCodec) {
    const codec = normalizeCodec(audioCodec);
    if (["pcma", "pcm_alaw", "alaw", "g711a"].includes(codec)) return "pcma";
    if (["pcmu", "pcm_mulaw", "mulaw", "g711u"].includes(codec)) return "pcmu";
    return "";
  }

  function webRtcAudioAvailable(audioCodec) {
    if (audioCodec === "pcma") return browserSupportsAnyWebRtcMime("audio", ["audio/pcma"]);
    if (audioCodec === "pcmu") return browserSupportsAnyWebRtcMime("audio", ["audio/pcmu"]);
    return false;
  }

  function hevcCodec(videoCodec) {
    return ["hevc", "h265", "hvc1", "hev1"].includes(videoCodec);
  }

  function browserSupportsAnyWebRtcMime(kind, mimeTypes) {
    const capabilities = window.RTCRtpReceiver?.getCapabilities?.(kind);
    const codecs = Array.isArray(capabilities?.codecs) ? capabilities.codecs : [];
    const normalizedMimeTypes = mimeTypes.map(normalizeCodec);
    return codecs.some((codec) => normalizedMimeTypes.includes(normalizeCodec(codec.mimeType)));
  }

  async function quickStreamAction(name, action) {
    const stream = streamItemByName(name);
    if (isMultiBitrateStream(stream)) return;
    if (state.selectedName !== name) resetPlayerState();
    state.selectedName = name;
    state.preferredSelectedName = null;
    state.optimisticStream = null;
    state.creatingNew = false;
    updateAdminRoute();
    await jsonApi(`/api/streams/${encodeURIComponent(name)}/${action}`, "POST", {});
    toast(action === "start" ? tr("runtimeStarted", "Runtime запущен") : tr("runtimeStopped", "Runtime остановлен"));
    await loadStreams(true);
  }

  function setBulkSelected(name, selected) {
    if (selected) {
      state.bulkSelection.add(name);
    } else {
      state.bulkSelection.delete(name);
    }
    updateBulkToolbar();
  }

  function selectVisibleStreams() {
    for (const stream of pageStreams()) {
      if (streamBulkSelectable(stream)) state.bulkSelection.add(stream.name);
    }
    renderStreams();
  }

  function selectAllStreams() {
    for (const stream of filteredStreams()) {
      if (streamBulkSelectable(stream)) state.bulkSelection.add(stream.name);
    }
    renderStreams();
  }

  function clearBulkSelection() {
    state.bulkSelection.clear();
    renderStreams();
  }

  function selectedBulkNames() {
    const existing = new Set(state.streams.map((stream) => stream.name));
    return Array.from(state.bulkSelection).filter((name) => existing.has(name));
  }

  function pruneBulkSelection() {
    state.bulkSelection = new Set(selectedBulkNames());
  }

  function confirmStreamDeletion(names) {
    const streamNames = Array.isArray(names) ? names.filter(Boolean) : [];
    if (streamNames.length === 0) {
      return Promise.resolve({ confirmed: false, purgeArchive: false });
    }

    if (!els.streamDeleteDialog) {
      const message =
        streamNames.length === 1
          ? tr("confirmDeleteStream", "Удалить поток {name}?", { name: streamNames[0] })
          : tr("confirmDeleteSelectedStreams", "Удалить выбранные потоки ({count})?", { count: streamNames.length });
      return Promise.resolve({ confirmed: window.confirm(message), purgeArchive: false });
    }

    const isBulk = streamNames.length > 1;
    const previewNames = streamNames.slice(0, 12);
    const overflowCount = Math.max(0, streamNames.length - previewNames.length);

    els.streamDeleteTitle.textContent = isBulk
      ? tr("deleteSelectedStreamsTitle", "Удалить выбранные потоки")
      : tr("deleteStreamTitle", "Удалить поток");
    els.streamDeleteMessage.textContent = isBulk
      ? tr(
          "deleteSelectedStreamsMessage",
          "Будет удалено {count} поток(ов) из конфигурации. Runtime выбранных потоков будет остановлен.",
          { count: streamNames.length }
        )
      : tr(
          "deleteStreamMessage",
          "Поток {name} будет удалён из конфигурации. Runtime этого потока будет остановлен.",
          { name: streamNames[0] }
        );
    els.streamDeleteConfirmLabel.textContent = isBulk
      ? tr("confirmSelectedStreamsDeletionCheckbox", "Подтверждаю удаление {count} поток(ов)", { count: streamNames.length })
      : tr("confirmStreamDeletionCheckbox", "Подтверждаю удаление потока {name}", { name: streamNames[0] });
    els.streamDeletePurgeLabel.textContent = isBulk
      ? tr("purgeSelectedStreamFilesCheckbox", "Также удалить архивы, превью и индексы выбранных потоков")
      : tr("purgeStreamFilesCheckbox", "Также удалить архив, превью и индексы этого потока");
    els.streamDeletePurgeNote.textContent = tr(
      "purgeStreamFilesNote",
      "Удаление файлов необратимо и очищает данные потока на всех настроенных volumes."
    );

    els.streamDeleteList.replaceChildren(
      ...previewNames.map((name) => {
        const item = document.createElement("li");
        item.textContent = name;
        return item;
      })
    );
    if (overflowCount > 0) {
      const item = document.createElement("li");
      item.textContent = tr("andMoreListItem", "- и ещё {count}", { count: overflowCount });
      els.streamDeleteList.appendChild(item);
    }

    els.streamDeleteConfirm.checked = false;
    els.streamDeletePurge.checked = false;
    els.streamDeleteSubmit.disabled = true;
    els.streamDeleteDialog.hidden = false;
    document.body.classList.add("modal-open");

    return new Promise((resolve) => {
      const cleanup = () => {
        els.streamDeleteDialog.hidden = true;
        document.body.classList.remove("modal-open");
        els.streamDeleteConfirm.removeEventListener("change", updateSubmit);
        els.streamDeleteCancel.removeEventListener("click", cancel);
        els.streamDeleteBackdrop.removeEventListener("click", cancel);
        els.streamDeleteSubmit.removeEventListener("click", submit);
        document.removeEventListener("keydown", keydown);
      };
      const close = (result) => {
        cleanup();
        resolve(result);
      };
      const updateSubmit = () => {
        els.streamDeleteSubmit.disabled = !els.streamDeleteConfirm.checked;
      };
      const cancel = () => close({ confirmed: false, purgeArchive: false });
      const submit = () => close({ confirmed: true, purgeArchive: els.streamDeletePurge.checked });
      const keydown = (event) => {
        if (event.key === "Escape") cancel();
      };

      els.streamDeleteConfirm.addEventListener("change", updateSubmit);
      els.streamDeleteCancel.addEventListener("click", cancel);
      els.streamDeleteBackdrop.addEventListener("click", cancel);
      els.streamDeleteSubmit.addEventListener("click", submit);
      document.addEventListener("keydown", keydown);
      els.streamDeleteConfirm.focus();
    });
  }

  function updateBulkToolbar() {
    const selected = selectedBulkNames();
    const visibleCount = pageStreams().filter(streamBulkSelectable).length;
    const selectableCount = filteredStreams().filter(streamBulkSelectable).length;
    const busy = isBulkJobRunning();
    els.bulkCount.textContent = busy
      ? tr("selectedBulkJobProgress", "{count} выбрано · задача {done}/{total}", {
          count: selected.length,
          done: state.bulkJob.completed,
          total: state.bulkJob.total
        })
      : tr("selectedCount", "{count} выбрано", { count: selected.length });
    els.clearStreamSelection.disabled = selected.length === 0 || busy;
    els.selectVisibleStreams.disabled = visibleCount === 0 || busy;
    els.selectAllStreams.disabled = selectableCount === 0 || busy;
    els.bulkActionButtons.forEach((button) => {
      button.disabled = selected.length === 0 || busy;
    });
  }

  async function bulkAction(action) {
    const names = selectedBulkNames();
    if (names.length === 0) throw new Error(tr("noSelectedStreams", "Нет выбранных потоков"));

    const payload = { action, names };
    if (action === "delete") {
      const decision = await confirmStreamDeletion(names);
      if (!decision.confirmed) return;
      if (decision.purgeArchive) payload.purgeArchive = true;
    }

    const initialJob = await jsonApi("/api/streams/bulk", "POST", payload);
    state.bulkJob = initialJob;
    updateBulkToolbar();
    toast(tr("bulkJobQueued", "Задача {action} поставлена: {count} поток(ов)", { action: bulkActionNoun(action), count: names.length }));

    let result;
    try {
      result = await waitForBulkJob(initialJob.id);
    } catch (error) {
      state.bulkJob = null;
      updateBulkToolbar();
      throw error;
    }

    const failed = (result.results || []).filter((item) => item.status !== "ok");
    if (action === "delete") {
      for (const item of result.results || []) {
        if (item.status === "ok") state.bulkSelection.delete(item.name);
      }
    }
    state.bulkJob = null;
    updateBulkToolbar();

    if (result.status === "failed") {
      toast(tr("bulkJobFailed", "Задача {action} завершилась с ошибкой: {error}", { action: bulkActionNoun(action), error: result.error || "unknown error" }));
    } else {
      toast(bulkToast(action, names.length, failed.length));
    }

    await loadStreams(true);
  }

  async function waitForBulkJob(jobId) {
    if (!jobId) throw new Error("Bulk job id is missing");

    let job = await api(`/api/streams/bulk/${encodeURIComponent(jobId)}`);
    while (job && (job.status === "queued" || job.status === "running")) {
      state.bulkJob = job;
      updateBulkToolbar();
      await delay(1000);
      job = await api(`/api/streams/bulk/${encodeURIComponent(jobId)}`);
    }

    state.bulkJob = job;
    updateBulkToolbar();
    return job;
  }

  function isBulkJobRunning() {
    return state.bulkJob && (state.bulkJob.status === "queued" || state.bulkJob.status === "running");
  }

  function bulkToast(action, count, failedCount) {
    const actionText =
      {
        start: tr("bulkActionDoneStart", "запущено"),
        stop: tr("bulkActionDoneStop", "остановлено"),
        enable: tr("bulkActionDoneEnable", "включено"),
        disable: tr("bulkActionDoneDisable", "отключено"),
        delete: tr("bulkActionDoneDelete", "удалено")
      }[action] || tr("bulkActionDoneProcessed", "обработано");

    return failedCount === 0
      ? tr("bulkActionSuccess", "{count} поток(ов) {action}", { count, action: actionText })
      : tr("bulkActionPartial", "{count} поток(ов) {action}, ошибок: {failed}", { count: count - failedCount, action: actionText, failed: failedCount });
  }

  function bulkActionNoun(action) {
    return (
      {
        start: tr("bulkActionNounStart", "запуска"),
        stop: tr("bulkActionNounStop", "остановки"),
        enable: tr("bulkActionNounEnable", "включения"),
        disable: tr("bulkActionNounDisable", "отключения"),
        delete: tr("bulkActionNounDelete", "удаления")
      }[action] || tr("bulkActionNounProcess", "обработки")
    );
  }

  function delay(ms) {
    return new Promise((resolve) => window.setTimeout(resolve, ms));
  }

  function filteredStreams() {
    return filterStreamsByTag(filterStreamsBySummary(searchFilteredStreams()));
  }

  function searchFilteredStreams() {
    const query = state.streamFilter.trim().toLowerCase();
    const streams = streamItems();
    if (!query) return streams;
    return streams.filter((stream) => {
      return [
        stream.displayName,
        stream.name,
        stream.source,
        stream.ingestProducer,
        stream.effectiveIngestProducer
      ]
        .filter(Boolean)
        .some((value) => String(value).toLowerCase().includes(query));
    });
  }

  function filterStreamsBySummary(streams) {
    if (!state.summaryFilter) return streams;
    return streams.filter((stream) => matchesSummaryFilter(stream, state.summaryFilter));
  }

  function filterStreamsByTag(streams) {
    if (!state.streamTagFilter) return streams;
    return streams.filter((stream) => {
      return streamTagSpecs(stream).some((spec) => streamTagFilterValue(spec) === state.streamTagFilter);
    });
  }

  function matchesSummaryFilter(stream, filter) {
    if (
      isMultiBitrateStream(stream) &&
      ["runtime-on", "runtime-off", "archive-writing", "archive-not-writing", "ffmpeg-running", "ffmpeg-failed", "producer-ffmpeg-nif", "restarting", "warnings"].includes(filter)
    ) {
      return false;
    }
    switch (filter) {
      case "enabled":
        return Boolean(stream.enabled);
      case "disabled":
        return !stream.enabled;
      case "runtime-on":
        return Boolean(stream.runtimeDesired);
      case "runtime-off":
        return !stream.runtimeDesired;
      case "archive-writing":
        return archiveWriting(stream);
      case "archive-not-writing":
        return Boolean(stream.runtimeDesired && archiveConfigured(stream) && !archiveWriting(stream));
      case "ffmpeg-running":
        return Boolean(stream.runtimeDesired && stream.running);
      case "ffmpeg-failed":
        return Boolean(stream.runtimeDesired && !stream.running);
      case "warnings":
        return streamHasWarnings(stream);
      case "producer-ffmpeg-nif":
        return effectiveIngestProducer(stream) === "ffmpeg_nif";
      case "restarting":
        return Boolean(stream.restarting);
      default:
        return true;
    }
  }

  function archiveWriting(stream) {
    const status = stream && stream.archiveStatus ? stream.archiveStatus : null;
    if (!stream || !stream.runtimeDesired || !status) return false;
    if (typeof status.activeWriting === "boolean") return status.activeWriting;
    return Boolean(status.writing);
  }

  function archiveFresh(stream) {
    const status = stream && stream.archiveStatus ? stream.archiveStatus : null;
    if (!stream || !stream.runtimeDesired || !status) return false;
    if (typeof status.archiveFresh === "boolean") return status.archiveFresh;
    return Boolean(status.writing);
  }

  function archiveConfigured(stream) {
    const status = stream && stream.archiveStatus ? stream.archiveStatus : null;
    return !status || status.enabled !== false;
  }

  function effectiveIngestProducer(stream) {
    return String(stream.effectiveIngestProducer || stream.ingestProducer || "ffmpeg_nif").trim().toLowerCase();
  }

  function normalizeOnvifStatus(value) {
    switch (String(value || "").trim().toLowerCase()) {
      case "on":
      case "off":
      case "err":
        return String(value || "").trim().toLowerCase();
      default:
        return "";
    }
  }

  function renderStreamEmpty(message) {
    const empty = document.createElement("div");
    empty.className = "stream-empty";
    empty.textContent = message;
    els.streamList.appendChild(empty);
  }

  function renderSelected() {
    const stream = selectedStream();
    els.selectedTitle.textContent = stream ? streamDisplayName(stream) : "-";
    els.selectedTitle.title = stream && hasCustomDisplayName(stream) ? stream.name : "";
    els.statusPills.innerHTML = "";
    if (!stream) {
      resetRangesState();
      renderEmbedPlayer(null);
      fillForm(null);
      setButtons(null);
      renderStreamCatalogOperation(null);
      renderApiLinksIfOpen(null);
      renderLogs(null);
      renderFfprobe(null);
      return;
    }
    addPill(stream.enabled ? tr("enabled", "enabled") : tr("disabled", "disabled"), stream.enabled);
    if (hasCustomDisplayName(stream)) addPill(tr("technicalNamePill", "id {name}", { name: stream.name }), true);
    if (isMultiBitrateStream(stream)) {
      addPill(
        tr("multiBitrateVariantCount", "{count} variants", { count: (stream.variants || []).length }),
        true
      );
      resetRangesState();
      renderEmbedPlayer(stream);
      fillForm(stream);
      setButtons(stream);
      renderStreamCatalogOperation(null);
      renderApiLinksIfOpen(stream);
      renderLogs(null);
      renderFfprobe(null);
      return;
    }
    if (stream.runtimeOverride) {
      addPill(tr("runtimeOverridePill", "runtime {value}", { value: stream.runtimeOverride }), stream.runtimeDesired);
    }
    addPill(
      tr("producerStatusPill", "{producer} {status}", {
        producer: effectiveIngestProducer(stream),
        status: stream.running ? tr("running", "running") : tr("stopped", "stopped")
      }),
      stream.running
    );
    if (stream.running && numberValue(stream.ffmpegUptimeSeconds) > 0) {
      addPill(tr("ingestUptimePill", "ingest uptime {value}", { value: formatDurationSeconds(stream.ffmpegUptimeSeconds) }), true);
    }
    renderOnvifPill(stream);
    addPill(
      stream.supervisorRunning ? tr("supervisorRunning", "supervisor running") : tr("supervisorStopped", "supervisor stopped"),
      stream.supervisorRunning
    );
    if (stream.stopping) {
      addPill(tr("stopping", "stopping"), false);
    } else {
      addPill(stream.restarting ? tr("restarting", "restarting") : tr("stable", "stable"), !stream.restarting);
    }
    renderArchivePill(stream);
    if (stream.osPid) addPill(`pid ${stream.osPid}`, true);
    renderEmbedPlayer(stream);
    fillForm(stream);
    setButtons(stream);
    renderStreamCatalogOperation(stream);
    renderApiLinksIfOpen(stream);
  }

  function renderEmbedPlayer(stream, options = {}) {
    if (!stream) {
      els.embedPlayer.removeAttribute("src");
      els.embedPlayer.dataset.src = "";
      els.embedPlayerEmpty.textContent = tr("selectAStream", "Выберите поток");
      els.embedPlayerEmpty.classList.add("is-visible");
      els.embedPlayerMeta.textContent = "";
      return;
    }

    if (isMultiBitrateStream(stream)) {
      const url = withPlaybackAuth(`/${encodeURIComponent(stream.name)}/live.m3u8`, stream);
      els.embedPlayer.removeAttribute("src");
      els.embedPlayer.dataset.src = "";
      els.embedPlayerEmpty.textContent = tr("multiBitrateNoEmbedPreview", "Multi-bitrate HLS доступен как live.m3u8");
      els.embedPlayerEmpty.classList.add("is-visible");
      els.embedPlayerMeta.textContent = `Live HLS: ${absoluteUrl(url)}`;
      return;
    }

    const url = embedUrl(stream);
    const force = Boolean(options.force);
    els.embedPlayerEmpty.classList.remove("is-visible");
    els.embedPlayerMeta.textContent = `Embed: ${url}`;
    if (!force && els.embedPlayer.dataset.src === url) return;

    els.embedPlayer.dataset.src = url;
    els.embedPlayer.src = url;
  }

  function renderArchivePill(stream) {
    const status = stream.archiveStatus || null;
    if (!stream.runtimeDesired || !status) return;
    if (archiveFresh(stream)) {
      addPill(tr("archiveFreshPill", "archive fresh"), true);
    } else if (status.enabled === false) {
      addPill(tr("liveBufferPill", "live only"), true, tr("liveBufferTitle", "Archive is disabled; only the live buffer is kept"));
    } else {
      addPill(archiveProblemLabel(status.reason), false, status.message || "");
    }
  }

  function addPill(text, good, title = "") {
    const pill = document.createElement("span");
    pill.className = `pill ${good ? "is-good" : "is-bad"}`;
    pill.textContent = text;
    if (title) pill.title = title;
    els.statusPills.appendChild(pill);
  }

  function renderOnvifPill(stream) {
    const status = normalizeOnvifStatus(stream && stream.onvifStatus);
    switch (status) {
      case "on":
        addPill(tr("onvifOn", "onvif on"), true);
        return;
      case "off":
        addPill(tr("onvifOff", "onvif off"), true);
        return;
      case "err":
        addPill(tr("onvifErr", "onvif err"), false);
        return;
      default:
        return;
    }
  }

  function setButtons(stream) {
    const hasSelection = Boolean(stream);
    const runtimeActionable = hasSelection && streamRuntimeActionable(stream);
    const liveAvailable = livePlaybackAvailable(stream);
    const webRtcReady = webRtcCodecReady(stream);
    const onvifAllowed = licenseFeatureEnabled("onvif");
    els.startStream.disabled = !runtimeActionable;
    els.stopStream.disabled = !runtimeActionable;
    els.restartStream.disabled = !runtimeActionable;
    els.enableStream.disabled = !runtimeActionable;
    els.disableStream.disabled = !runtimeActionable;
    if (els.rebuildStreamCatalog) {
      els.rebuildStreamCatalog.disabled = !runtimeActionable || streamCatalogJobRunning(stream);
    }
    if (els.streamCatalogRebuildMode) {
      els.streamCatalogRebuildMode.disabled = !runtimeActionable || streamCatalogJobRunning(stream);
    }
    if (els.rebuildTimelapseManifest) {
      const timelapseRepairVisible = hasSelection && stream.timelapseEnabled === true;
      els.rebuildTimelapseManifest.hidden = !timelapseRepairVisible;
      els.rebuildTimelapseManifest.disabled = !timelapseRepairVisible;
    }
    els.deleteStream.disabled = !hasSelection;
    if (els.openStreamOnvif) {
      els.openStreamOnvif.disabled = !hasSelection || !onvifAllowed;
      els.openStreamOnvif.hidden = !onvifAllowed;
    }
    els.playLiveWebrtc.disabled = !liveAvailable || !webRtcReady;
    els.overlayPlayLiveWebrtc.disabled = !liveAvailable || !webRtcReady;
    const liveTitle = hasSelection && !liveAvailable ? liveUnavailableTitle(stream) : "";
    els.playLiveWebrtc.title =
      hasSelection && !liveAvailable
        ? liveTitle
        : hasSelection && !webRtcReady
          ? tr("webrtcRequiresBrowserCodec", "WebRTC требует H.264/AVC или HEVC/H.265 с поддержкой браузера")
          : "";
    els.overlayPlayLiveWebrtc.title = els.playLiveWebrtc.title;
    els.reloadEmbedPlayer.disabled = !hasSelection;
    els.refreshFfprobe.disabled = !runtimeActionable;
  }

  function livePlaybackAvailable(stream) {
    if (isMultiBitrateStream(stream)) return false;
    return Boolean(stream && stream.running && streamMediaFresh(stream));
  }

  function webRtcCodecReady(stream) {
    const summary = stream && stream.ffprobeSummary ? stream.ffprobeSummary : null;
    const videoCodec = normalizeCodec(summary && summary.videoCodec);
    return webRtcCodecAvailable(videoCodec);
  }

  function webRtcAvailable(stream) {
    return Boolean(livePlaybackAvailable(stream) && webRtcCodecReady(stream));
  }

  function liveUnavailableTitle(stream) {
    if (!stream) return "";
    if (!stream.running) return tr("liveUnavailableIngestStopped", "Live недоступен: ingest producer не запущен");
    const archiveProblem = streamArchiveProblem(stream);
    if (archiveProblem) {
      return `${tr("liveUnavailableMediaStale", "Live недоступен: источник не отдаёт свежие media packets")}: ${archiveProblemTitle(archiveProblem)}`;
    }
    return tr("liveUnavailableMediaNotReady", "Live недоступен: свежие media segments ещё не готовы");
  }

  function dotClass(stream) {
    if (isMultiBitrateStream(stream)) return stream.enabled ? "is-waiting" : "is-stopped";
    if (stream.running && streamArchiveProblem(stream)) return "is-waiting";
    if (stream.running) return "is-running";
    if (stream.restarting) return "is-waiting";
    return "is-stopped";
  }

  async function loadRanges(options = {}) {
    if (state.rangesLoading) {
      state.pendingRangesRefresh = {
        forceRender: Boolean(options.forceRender || (state.pendingRangesRefresh && state.pendingRangesRefresh.forceRender))
      };
      return;
    }
    const stream = selectedStream();
    const streamName = stream ? stream.name : null;
    const forceRender = Boolean(options.forceRender);
    const preserveSelection =
      stream && state.archiveSelectionStream === stream.name && validSelection(state.selectionStart, state.selectionEnd);
    const preservedStart = state.selectionStart;
    const preservedEnd = state.selectionEnd;
    if (!stream) {
      state.ranges = [];
      state.rangesSignature = "";
      state.archiveGapReasons = [];
      state.archiveGapReasonsSignature = "";
      state.rangesStream = null;
      clearSelection();
      return;
    }
    if (isMultiBitrateStream(stream)) {
      state.ranges = [];
      state.rangesSignature = "";
      state.archiveGapReasons = [];
      state.archiveGapReasonsSignature = "";
      state.rangesStream = stream.name;
      clearSelection();
      renderRanges();
      return;
    }
    state.rangesLoading = true;
    try {
      const data = await api(`/${encodeURIComponent(stream.name)}/recording_status.json`);
      if (state.selectedName !== streamName) return;
      const status = Array.isArray(data) && data[0] ? data[0] : {};
      const ranges = Array.isArray(status.ranges) ? status.ranges : [];
      const gapReasons = Array.isArray(status.gapReasons) ? status.gapReasons : [];
      const nextSignature = rangesSignature(ranges);
      const nextGapSignature = archiveGapReasonsSignature(gapReasons);
      const changed =
        state.rangesStream !== streamName ||
        state.rangesSignature !== nextSignature ||
        state.archiveGapReasonsSignature !== nextGapSignature;
      if (!changed && !forceRender) return;
      state.ranges = ranges;
      state.rangesSignature = nextSignature;
      state.archiveGapReasons = gapReasons;
      state.archiveGapReasonsSignature = nextGapSignature;
      state.rangesStream = streamName;
    } catch (_error) {
      if (state.selectedName !== streamName) return;
      const changed =
        state.rangesStream !== streamName ||
        state.rangesSignature !== "" ||
        state.archiveGapReasonsSignature !== "";
      if (!changed && !forceRender) return;
      state.ranges = [];
      state.rangesSignature = "";
      state.archiveGapReasons = [];
      state.archiveGapReasonsSignature = "";
      state.rangesStream = streamName;
    } finally {
      state.rangesLoading = false;
      const pending = state.pendingRangesRefresh;
      state.pendingRangesRefresh = null;
      if (pending) {
        window.setTimeout(() => guarded(() => loadRanges(pending)), 0);
      }
    }
    if (preserveSelection && selectionIntersectsRanges(preservedStart, preservedEnd)) {
      state.selectionStart = preservedStart;
      state.selectionEnd = preservedEnd;
      state.archiveSelectionStream = stream.name;
      renderApiLinksIfOpen(stream);
    } else {
      setDefaultSelection(stream.name);
    }
    renderApiLinksIfOpen(stream);
  }

  function setDefaultSelection(streamName) {
    if (state.ranges.length === 0) {
      clearSelection();
      return;
    }
    const last = state.ranges[state.ranges.length - 1];
    const end = last.from + last.duration;
    const start = Math.max(last.from, end - 900);
    state.selectionStart = start;
    state.selectionEnd = end;
    state.archiveSelectionStream = streamName;
    renderApiLinksIfOpen(selectedStream());
  }

  function clearSelection() {
    state.selectionStart = null;
    state.selectionEnd = null;
    state.archiveSelectionStream = null;
    renderApiLinksIfOpen(selectedStream());
  }

  function resetRangesState() {
    state.ranges = [];
    state.rangesSignature = "";
    state.archiveGapReasons = [];
    state.archiveGapReasonsSignature = "";
    state.rangesStream = null;
    clearSelection();
  }

  function validSelection(start, end) {
    return start != null && end != null && end > start;
  }

  function selectionIntersectsRanges(start, end) {
    return state.ranges.some((range) => {
      const rangeStart = range.from;
      const rangeEnd = range.from + range.duration;
      return end > rangeStart && start < rangeEnd;
    });
  }

  async function playHls(url, label, options = {}) {
    stopPlayback();
    const context = {
      url,
      label,
      live: Boolean(options.live),
      restartCount: options.restartCount || 0,
      startedAt: Date.now(),
      recoveryAttempts: 0,
      stallTimer: null,
      lastTime: 0,
      lastProgressAt: Date.now(),
      statusShown: false
    };
    state.hlsContext = context;
    els.playerMeta.textContent = label;
    setPlayerActive(true);
    attachHlsWatchdog(context);

    try {
      if (els.player.canPlayType("application/vnd.apple.mpegurl")) {
        els.player.src = url;
        await els.player.play().catch(() => {});
        return;
      }
      await loadHlsJs();
      if (!window.Hls || !window.Hls.isSupported()) {
        throw new Error("HLS is not supported in this browser");
      }
      state.hls = new window.Hls(HLS_BUFFER_CONFIG);
      attachHlsErrorRecovery(state.hls, context);
      state.hls.loadSource(url);
      state.hls.attachMedia(els.player);
      state.hls.on(window.Hls.Events.MANIFEST_PARSED, () => {
        els.player.play().catch(() => {});
      });
    } catch (error) {
      resetPlayerState();
      throw error;
    }
  }

  function attachHlsWatchdog(context) {
    bindPlayerEvent("waiting", () => scheduleHlsStallCheck(context, "waiting"));
    bindPlayerEvent("stalled", () => scheduleHlsStallCheck(context, "stalled"));
    bindPlayerEvent("error", () => scheduleHlsStallCheck(context, "media error"));
    bindPlayerEvent("playing", () => markHlsProgress(context, true));
    bindPlayerEvent("canplay", () => markHlsProgress(context, true));
    bindPlayerEvent("timeupdate", () => markHlsProgress(context, false));
  }

  function attachHlsErrorRecovery(hls, context) {
    if (!window.Hls || !hls || !window.Hls.Events) return;

    hls.on(window.Hls.Events.ERROR, (_event, data = {}) => {
      if (state.hlsContext !== context) return;

      const detail = String(data.details || "hls error");
      if (!data.fatal) {
        if (detail.toLowerCase().includes("stall")) {
          scheduleHlsStallCheck(context, detail);
        }
        return;
      }

      const type = String(data.type || "");
      if (type === window.Hls.ErrorTypes.NETWORK_ERROR) {
        setHlsStatus(context, tr("hlsNetworkRecovery", "восстановление сети: {detail}", { detail }));
        hls.startLoad(-1);
        scheduleHlsStallCheck(context, detail);
      } else if (type === window.Hls.ErrorTypes.MEDIA_ERROR) {
        setHlsStatus(context, tr("hlsMediaRecovery", "восстановление media: {detail}", { detail }));
        hls.recoverMediaError();
        scheduleHlsStallCheck(context, detail);
      } else {
        restartHlsPlayback(context, detail);
      }
    });
  }

  function bindPlayerEvent(type, handler) {
    els.player.addEventListener(type, handler);
    state.playerCleanup.push(() => els.player.removeEventListener(type, handler));
  }

  function cleanupPlayerEvents() {
    for (const cleanup of state.playerCleanup.splice(0)) {
      cleanup();
    }
  }

  function scheduleHlsStallCheck(context, reason) {
    if (state.hlsContext !== context || context.stallTimer || !state.playerActive) return;

    const observedTime = els.player.currentTime || 0;
    context.stallTimer = window.setTimeout(() => {
      context.stallTimer = null;
      if (state.hlsContext !== context || !state.playerActive || els.player.paused) return;

      const currentTime = els.player.currentTime || 0;
      const noProgress = Math.abs(currentTime - observedTime) < 0.15;
      const oldProgress = Date.now() - context.lastProgressAt >= HLS_STALL_CHECK_MS;
      if (noProgress || oldProgress || els.player.readyState < 3) {
        recoverHlsPlayback(context, reason);
      }
    }, HLS_STALL_CHECK_MS);
  }

  function clearHlsStallTimer(context) {
    if (context && context.stallTimer) {
      window.clearTimeout(context.stallTimer);
      context.stallTimer = null;
    }
  }

  function markHlsProgress(context, force) {
    if (state.hlsContext !== context) return;

    const currentTime = els.player.currentTime || 0;
    const advanced = Math.abs(currentTime - context.lastTime) > 0.05;
    if (!force && !advanced) return;

    context.lastTime = currentTime;
    context.lastProgressAt = Date.now();
    context.recoveryAttempts = 0;
    if (Date.now() - context.startedAt > HLS_RESTART_RESET_MS) {
      context.restartCount = 0;
    }
    clearHlsStallTimer(context);
    if (context.statusShown) {
      els.playerMeta.textContent = context.label;
      context.statusShown = false;
    }
  }

  function recoverHlsPlayback(context, reason) {
    if (state.hlsContext !== context) return;

    context.recoveryAttempts += 1;
    if (context.recoveryAttempts > HLS_MAX_RECOVERY_ATTEMPTS) {
      restartHlsPlayback(context, reason);
      return;
    }

    setHlsStatus(context, tr("hlsRecovery", "восстановление HLS: {reason}", { reason }));
    if (context.live) seekHlsLiveEdge();

    if (state.hls) {
      state.hls.startLoad(-1);
      if (context.recoveryAttempts >= 2) {
        state.hls.recoverMediaError();
      }
    } else {
      els.player.load();
    }

    els.player.play().catch(() => {});
    scheduleHlsStallCheck(context, "after recovery");
  }

  function restartHlsPlayback(context, reason) {
    if (state.hlsContext !== context) return;

    const nextRestartCount = context.restartCount + 1;
    if (nextRestartCount > HLS_MAX_AUTO_RESTARTS) {
      setHlsStatus(context, tr("hlsRecoveryFailed", "HLS не восстановился: {reason}. Нажмите Live HLS ещё раз.", { reason }));
      return;
    }

    setHlsStatus(context, tr("hlsReconnecting", "переподключение HLS: {reason}", { reason }));
    const { url, label, live } = context;
    window.setTimeout(() => {
      if (state.hlsContext !== context) return;
      playHls(url, label, { live, restartCount: nextRestartCount }).catch((error) => {
        resetPlayerState();
        toast(error.message || String(error));
      });
    }, 250);
  }

  function seekHlsLiveEdge() {
    if (state.hls && Number.isFinite(state.hls.liveSyncPosition)) {
      const liveSyncPosition = state.hls.liveSyncPosition;
      if (liveSyncPosition > 0 && Math.abs((els.player.currentTime || 0) - liveSyncPosition) > 1) {
        els.player.currentTime = liveSyncPosition;
        return;
      }
    }

    const seekable = els.player.seekable;
    if (seekable && seekable.length > 0) {
      const edge = seekable.end(seekable.length - 1);
      if (Number.isFinite(edge) && edge > 1) {
        els.player.currentTime = Math.max(edge - 1, 0);
      }
    }
  }

  function setHlsStatus(context, suffix) {
    if (state.hlsContext !== context) return;
    context.statusShown = true;
    els.playerMeta.textContent = `${context.label} · ${suffix}`;
  }

  function loadHlsJs() {
    if (window.Hls) return Promise.resolve();
    return new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = "https://cdn.jsdelivr.net/npm/hls.js@1.6.7/dist/hls.min.js";
      script.async = true;
      script.onload = resolve;
      script.onerror = () => reject(new Error("failed to load hls.js"));
      document.head.appendChild(script);
    });
  }

  async function playWebrtc() {
    const stream = requireStream();
    if (!livePlaybackAvailable(stream)) {
      throw new Error(liveUnavailableTitle(stream) || tr("liveWebrtcUnavailable", "Live WebRTC недоступен"));
    }
    if (!webRtcCodecReady(stream)) {
      throw new Error(tr("webrtcUnavailableCodec", "WebRTC недоступен: нужен H.264/AVC или HEVC/H.265 с поддержкой браузера"));
    }
    const url = whepUrl(stream);
    stopPlayback();
    els.playerMeta.textContent = `Live WebRTC: ${url}`;
    setPlayerActive(true);
    try {
      const pc = new RTCPeerConnection();
      const context = {
        pc,
        stream,
        sessionUrl: null,
        candidateQueue: [],
        closed: false
      };
      state.pc = pc;
      state.webrtcContext = context;
      const media = new MediaStream();
      els.player.srcObject = media;
      const videoTransceiver = pc.addTransceiver("video", { direction: "recvonly" });
      preferWebRtcVideoCodec(videoTransceiver, stream);
      const audioCodec = selectedWebRtcAudioCodec(stream);
      if (webRtcAudioAvailable(audioCodec)) {
        const audioTransceiver = pc.addTransceiver("audio", { direction: "recvonly" });
        preferWebRtcAudioCodec(audioTransceiver, audioCodec);
      }
      pc.ontrack = (event) => media.addTrack(event.track);
      pc.onicecandidate = (event) => {
        handleWebRtcIceCandidate(context, event.candidate);
      };
      const offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      const response = await fetch(url, {
        method: "POST",
        headers: { "content-type": "application/sdp", accept: "application/sdp" },
        body: pc.localDescription.sdp
      });
      if (!response.ok) {
        throw new Error(whepError(response.status));
      }
      context.sessionUrl = resolveWhepSessionUrl(response.headers.get("location"), url);
      flushWebRtcIceCandidates(context);
      const answer = await response.text();
      await pc.setRemoteDescription({ type: "answer", sdp: answer });
      await els.player.play().catch(() => {});
    } catch (error) {
      resetPlayerState();
      throw error;
    }
  }

  function whepUrl(stream) {
    const path = `/${encodeURIComponent(stream.name)}/whep/`;
    return withPlaybackAuth(joinWhepExternalBaseUrl(path), stream);
  }

  function joinWhepExternalBaseUrl(path) {
    const value = state.serverConfig?.whepExternalBaseUrl;
    const base = typeof value === "string" ? value.trim().replace(/\/+$/, "") : "";
    return base ? `${base}${path}` : path;
  }

  function resolveWhepSessionUrl(location, requestUrl) {
    if (!location) return null;
    try {
      return new URL(location, requestUrl || window.location.href).toString();
    } catch (_error) {
      return location;
    }
  }

  function handleWebRtcIceCandidate(context, candidate) {
    if (state.webrtcContext !== context || context.closed) return;
    const payload = candidate ? candidate.toJSON?.() || candidate : null;

    if (!context.sessionUrl) {
      context.candidateQueue.push(payload);
      return;
    }

    sendWebRtcIceCandidate(context, payload);
  }

  function flushWebRtcIceCandidates(context) {
    if (state.webrtcContext !== context || context.closed || !context.sessionUrl) return;
    const queued = context.candidateQueue.splice(0);
    queued.forEach((candidate) => sendWebRtcIceCandidate(context, candidate));
  }

  function sendWebRtcIceCandidate(context, candidate) {
    if (state.webrtcContext !== context || context.closed || !context.sessionUrl) return;
    const body = webRtcIceCandidateFragment(candidate);
    if (!body) return;

    fetch(withPlaybackAuth(context.sessionUrl, context.stream), {
      method: "PATCH",
      headers: { "content-type": "application/trickle-ice-sdpfrag" },
      body
    }).catch(() => {});
  }

  function webRtcIceCandidateFragment(candidate) {
    if (!candidate) return "a=end-of-candidates\r\n";

    const candidateLine = String(candidate.candidate || "").trim();
    if (!candidateLine) return "a=end-of-candidates\r\n";

    const lines = [];
    const usernameFragment = String(candidate.usernameFragment || "").trim();
    const sdpMid = String(candidate.sdpMid || "").trim();

    if (usernameFragment) lines.push(`a=ice-ufrag:${usernameFragment}`);
    if (sdpMid) lines.push(`a=mid:${sdpMid}`);
    lines.push(`a=${candidateLine.startsWith("candidate:") ? candidateLine : `candidate:${candidateLine}`}`);

    return `${lines.join("\r\n")}\r\n`;
  }

  function selectedWebRtcAudioCodec(stream) {
    const summary = stream && stream.ffprobeSummary ? stream.ffprobeSummary : null;
    return webRtcAudioCodec(summary && summary.audioCodec);
  }

  function preferWebRtcVideoCodec(transceiver, stream) {
    const summary = stream && stream.ffprobeSummary ? stream.ffprobeSummary : null;
    const videoCodec = normalizeCodec(summary && summary.videoCodec);
    const preferredMimes = hevcCodec(videoCodec)
      ? ["video/h265", "video/hevc"]
      : ["video/h264"];
    preferWebRtcCodec(transceiver, "video", preferredMimes);
  }

  function preferWebRtcAudioCodec(transceiver, audioCodec) {
    const preferredMimes =
      audioCodec === "pcma" ? ["audio/pcma"] : audioCodec === "pcmu" ? ["audio/pcmu"] : [];
    preferWebRtcCodec(transceiver, "audio", preferredMimes);
  }

  function preferWebRtcCodec(transceiver, kind, preferredMimes) {
    if (!transceiver.setCodecPreferences || !window.RTCRtpReceiver?.getCapabilities) return;
    if (!Array.isArray(preferredMimes) || preferredMimes.length === 0) return;

    const capabilities = window.RTCRtpReceiver.getCapabilities(kind);
    const codecs = Array.isArray(capabilities?.codecs) ? capabilities.codecs : [];
    const normalizedPreferred = preferredMimes.map(normalizeCodec);
    const preferred = codecs.filter((codec) =>
      normalizedPreferred.includes(normalizeCodec(codec.mimeType))
    );

    if (preferred.length === 0) return;

    const rest = codecs.filter((codec) =>
      !normalizedPreferred.includes(normalizeCodec(codec.mimeType))
    );
    try {
      transceiver.setCodecPreferences([...preferred, ...rest]);
    } catch (_error) {
      // Some browsers expose receive codecs that they still reject in preferences.
    }
  }

  function whepError(status) {
    if (status === 404) {
      return tr("whepEndpointUnavailable", "WHEP HTTP 404: Sesame DVR WHEP endpoint недоступен для выбранного потока");
    }
    return `WHEP HTTP ${status}`;
  }

  function stopPlayback() {
    const hlsContext = state.hlsContext;
    clearHlsStallTimer(hlsContext);
    state.hlsContext = null;
    cleanupPlayerEvents();

    if (state.hls) {
      state.hls.stopLoad();
      state.hls.detachMedia();
      state.hls.destroy();
      state.hls = null;
    }
    if (state.webrtcContext) {
      state.webrtcContext.closed = true;
      state.webrtcContext = null;
    }
    if (state.pc) {
      stopPeerConnectionTracks(state.pc);
      state.pc.close();
      state.pc = null;
    }
    releasePlayerMedia();
    setPlayerActive(false);
  }

  function resetPlayerState() {
    stopPlayback();
    els.playerMeta.textContent = "";
  }

  function setPlayerActive(active) {
    state.playerActive = Boolean(active);
    els.playerOverlay.classList.toggle("is-visible", !state.playerActive);
  }

  function stopPeerConnectionTracks(pc) {
    for (const sender of pc.getSenders ? pc.getSenders() : []) {
      if (sender.track) sender.track.stop();
    }
    for (const receiver of pc.getReceivers ? pc.getReceivers() : []) {
      if (receiver.track) receiver.track.stop();
    }
  }

  function releasePlayerMedia() {
    const media = els.player.srcObject;
    if (media && typeof media.getTracks === "function") {
      for (const track of media.getTracks()) {
        track.stop();
      }
    }
    els.player.pause();
    els.player.removeAttribute("src");
    els.player.src = "";
    els.player.srcObject = null;
    els.player.load();
  }

  function fillForm(stream) {
    const formKey = stream ? stream.name : "__new__";
    if (state.formDirty && state.lastFormKey === formKey) return;
    state.lastFormKey = formKey;
    state.formDirty = false;
    els.name.disabled = Boolean(stream && !isMultiBitrateStream(stream));
    els.name.value = stream ? stream.name : "";
    syncStreamNameConstraint(stream);
    if (els.displayName) els.displayName.value = stream ? stream.displayName || "" : "";
    if (els.sourceType) els.sourceType.value = streamSourceType(stream);
    els.source.value = stream ? stream.source || "" : "";
    renderSourceFallbacksForm(sourceFallbacksForStream(stream));
    if (els.staticImage) els.staticImage.value = "";
    if (els.staticVideo) els.staticVideo.value = "";
    els.retention.value = stream && stream.retentionDays != null ? stream.retentionDays : "";
    if (els.ingestProducer) els.ingestProducer.value = stream ? stream.ingestProducer || "" : "";
    els.authMode.value = stream ? stream.authMode || "none" : "none";
    els.authToken.value = stream ? stream.authToken || "" : "";
    if (els.audioCodec) els.audioCodec.value = stream ? stream.audioCodec || "" : "";
    if (els.directArchiveVideoTimelineRepairMode) {
      els.directArchiveVideoTimelineRepairMode.value =
        stream && stream.directArchiveVideoTimelineRepairMode
          ? stream.directArchiveVideoTimelineRepairMode
          : "";
    }
    els.enabled.checked = stream ? Boolean(stream.enabled) : true;
    if (els.archiveEnabled) {
      els.archiveEnabled.checked = stream ? stream.archiveEnabled !== false : !(sourceTypeIsImage() || sourceTypeIsVideoFile());
    }
    if (els.eventArchiveRetentionEnabled) {
      els.eventArchiveRetentionEnabled.checked = stream ? stream.eventArchiveRetentionEnabled === true : false;
    }
    applyEventArchiveLimit(stream && stream.eventArchiveMaxBytes);
    if (els.eventArchiveMaxDuration) {
      els.eventArchiveMaxDuration.value = stream && stream.eventArchiveMaxDuration != null ? stream.eventArchiveMaxDuration : "";
    }
    if (els.eventArchiveMaxAge) {
      els.eventArchiveMaxAge.value = stream && stream.eventArchiveMaxAge != null ? stream.eventArchiveMaxAge : "";
    }
    if (els.eventArchivePaddingBefore) {
      els.eventArchivePaddingBefore.value =
        stream && stream.eventArchivePaddingBeforeMs != null ? String(Number(stream.eventArchivePaddingBeforeMs) / 1000) : "";
    }
    if (els.eventArchivePaddingAfter) {
      els.eventArchivePaddingAfter.value =
        stream && stream.eventArchivePaddingAfterMs != null ? String(Number(stream.eventArchivePaddingAfterMs) / 1000) : "";
    }
    els.disableAudio.checked = stream ? Boolean(stream.disableAudio) : false;
    if (els.webrtcFastStart) {
      els.webrtcFastStart.checked = stream ? stream.webrtcFastStart === true : false;
    }
    if (els.timelapseEnabled) {
      els.timelapseEnabled.checked = stream ? stream.timelapseEnabled === true : false;
    }
	    if (els.timelapseFramesPerHour) {
	      els.timelapseFramesPerHour.value = stream && stream.timelapseFramesPerHour ? stream.timelapseFramesPerHour : 60;
	    }
	    if (els.timelapseRetention) {
	      els.timelapseRetention.value = stream && stream.timelapseRetentionDays != null ? stream.timelapseRetentionDays : "";
	    }
	    if (els.timelapsePlaybackFps) {
	      els.timelapsePlaybackFps.value = stream && stream.timelapsePlaybackFps ? stream.timelapsePlaybackFps : 25;
	    }
    applyFailoverForm(stream);
	    const push = stream && stream.push ? stream.push : null;
    if (els.pushPublisherKind) els.pushPublisherKind.value = push ? push.publisherKind || "external" : "external";
    if (els.pushTransport) els.pushTransport.value = push ? push.transport || "rtmp" : "rtmp";
    if (els.pushAgent) els.pushAgent.value = push && push.agentId ? push.agentId : "";
    if (els.pushAgentCamera) els.pushAgentCamera.value = push && push.agentCameraId ? push.agentCameraId : "";
	    updateSourceTypeUi(stream);
    updateFailoverUi(stream);
    renderPushPanel(stream);
    if (push && push.publisherKind === "agent") {
      guarded(() => loadPushAgentsForForm(push.agentId, push.agentCameraId));
    }
    updateAuthTokenState();
  }

  function streamSourceType(stream) {
    if (isMultiBitrateStream(stream)) return "multi_bitrate_hls";
    if (stream && stream.sourceType === "push") return "push";
    if (stream && stream.sourceType === "image") return "image";
    if (stream && stream.sourceType === "video_file") return "video_file";
    if (stream && stream.sourceType === "udp_multicast") return "udp_multicast";
    if (stream && stream.sourceType === "hls_passthrough") return "hls_passthrough";
    if (stream && stream.sourceType === "udp_multicast_passthrough") return "udp_multicast_passthrough";
    return "direct";
  }

  function selectedSourceType() {
    return els.sourceType ? els.sourceType.value : "direct";
  }

  function sourceTypeIsPush(value = selectedSourceType()) {
    return value === "push";
  }

  function sourceTypeIsImage(value = selectedSourceType()) {
    return value === "image";
  }

  function sourceTypeIsVideoFile(value = selectedSourceType()) {
    return value === "video_file";
  }

  function sourceTypeIsUdpMulticast(value = selectedSourceType()) {
    return value === "udp_multicast";
  }

  function sourceTypeIsHlsPassthrough(value = selectedSourceType()) {
    return value === "hls_passthrough";
  }

  function sourceTypeIsUdpMulticastPassthrough(value = selectedSourceType()) {
    return value === "udp_multicast_passthrough";
  }

  function sourceTypeIsMultiBitrateHls(value = selectedSourceType()) {
    return value === "multi_bitrate_hls";
  }

  function timelapseSupportedBySourceType(value = selectedSourceType()) {
    return (
      !sourceTypeIsImage(value) &&
      !sourceTypeIsVideoFile(value) &&
      !sourceTypeIsMultiBitrateHls(value) &&
      !sourceTypeIsHlsPassthrough(value)
    );
  }

  function sourceFallbackLicensed() {
    return licenseStatusLoaded() && licenseFeatureEnabled("source_fallback_url");
  }

  function sourceFallbacksForStream(stream) {
    if (!stream) return [];
    if (Array.isArray(stream.fallbackSources) && stream.fallbackSources.length > 0) {
      return stream.fallbackSources.map(normalizeSourceFallback).filter(Boolean);
    }
    if (stream.fallbackSource) {
      return [
        normalizeSourceFallback({
          sourceType: stream.sourceType || "direct",
          source: stream.fallbackSource
        })
      ];
    }
    return [];
  }

  function normalizeSourceFallback(fallback) {
    if (!fallback) return null;
    const sourceType = normalizeFallbackSourceType(fallback.sourceType || fallback.source_type || "direct");
    const push = fallback.push || null;
    const source =
      fallback.source ||
      (sourceType === "push" && push && push.streamName ? `push://${push.streamName}` : "");
    return {
      id: fallback.id || null,
      label: fallback.label || "",
      sourceType,
      source,
      push,
      switchAfterInputAbsentSec: positiveInteger(
        fallback.switchAfterInputAbsentSec || fallback.switch_after_input_absent_sec,
        10
      ),
      switchAfterVideoAbsentSec: positiveInteger(
        fallback.switchAfterVideoAbsentSec || fallback.switch_after_video_absent_sec,
        20
      )
    };
  }

  function normalizeFallbackSourceType(value) {
    if (
      value === "udp_multicast" ||
      value === "hls_passthrough" ||
      value === "udp_multicast_passthrough" ||
      value === "push" ||
      value === "image" ||
      value === "video_file"
    ) {
      return value;
    }
    return "direct";
  }

  function fallbackSourceTypeOptions() {
    return [
      ["direct", tr("sourceTypeDirect", "Прямой RTSP/HTTP")],
      ["udp_multicast", tr("sourceTypeUdpMulticast", "UDP multicast")],
      ["udp_multicast_passthrough", tr("sourceTypeUdpMulticastPassthrough", "UDP multicast passthrough")],
      ["hls_passthrough", tr("sourceTypeHlsPassthrough", "HLS passthrough")],
      ["push", tr("sourceTypePush", "Push ingest")],
      ["image", tr("sourceTypeImage", "JPEG изображение")],
      ["video_file", tr("sourceTypeVideoFile", "Видео-файл по кругу")]
    ];
  }

  function renderSourceFallbacksForm(fallbacks) {
    if (!els.sourceFallbacksPanel || !els.sourceFallbacksList) return;
    const licensed = sourceFallbackLicensed();
    els.sourceFallbacksPanel.hidden = !licensed;
    els.sourceFallbacksPanel.classList.toggle("is-disabled", !licensed);
    if (els.addSourceFallback) els.addSourceFallback.disabled = !licensed;
    els.sourceFallbacksList.innerHTML = "";
    if (!licensed) return;
    (fallbacks || []).forEach((fallback, index) => {
      els.sourceFallbacksList.appendChild(sourceFallbackRow(fallback, index));
    });
    updateSourceFallbackRows();
  }

  function fallbackPushConfig(fallback = {}) {
    const push = fallback.push || {};
    const source = String(fallback.source || "");
    const parsedStreamName = source.startsWith("push://") ? source.slice("push://".length).trim() : "";
    return {
      transport: push.transport || push.transportType || "rtmp",
      publisherKind: push.publisherKind || push.publisher_kind || "external",
      streamName: push.streamName || push.stream_name || parsedStreamName
    };
  }

  function sourceFallbackPushUrlKey(streamName, index) {
    return `${streamName || ""}:fallback:${index + 1}`;
  }

  function selectedSourceFallbackStreamName() {
    const stream = selectedStream();
    return stream && stream.name ? stream.name : (els.name ? els.name.value.trim() : "");
  }

  function sourceFallbackRow(fallback = {}, index = 0) {
    const row = document.createElement("div");
    row.className = "stream-source-fallback-row";
    row.draggable = true;
    if (fallback.id) row.dataset.fallbackId = fallback.id;
    row.dataset.fallbackIndex = String(index);

    const drag = document.createElement("button");
    drag.type = "button";
    drag.className = "icon-button stream-source-fallback-drag";
    drag.textContent = "↕";
    drag.title = tr("dragToReorder", "Перетащить для изменения порядка");

    const sourceType = document.createElement("select");
    sourceType.className = "stream-source-fallback-type";
    for (const [value, label] of fallbackSourceTypeOptions()) {
      const option = document.createElement("option");
      option.value = value;
      option.textContent = label;
      sourceType.appendChild(option);
    }
    sourceType.value = normalizeFallbackSourceType(fallback.sourceType);

    const source = document.createElement("input");
    source.className = "stream-source-fallback-source";
    source.value = fallback.source || "";
    source.placeholder = fallbackSourcePlaceholder(sourceType.value);

    const sourceWrap = document.createElement("div");
    sourceWrap.className = "stream-source-fallback-source-wrap";
    sourceWrap.appendChild(source);

    const imageFile = document.createElement("input");
    imageFile.type = "file";
    imageFile.accept = "image/jpeg,.jpg,.jpeg";
    imageFile.className = "stream-source-fallback-image";
    sourceWrap.appendChild(imageFile);

    const videoFile = document.createElement("input");
    videoFile.type = "file";
    videoFile.accept = "video/mp4,video/webm,video/quicktime,.mp4,.m4v,.mov,.webm,.mkv";
    videoFile.className = "stream-source-fallback-video";
    sourceWrap.appendChild(videoFile);

    const push = fallbackPushConfig(fallback);
    const pushFields = document.createElement("div");
    pushFields.className = "stream-source-fallback-push-fields";

    const pushTransport = document.createElement("select");
    pushTransport.className = "stream-source-fallback-push-transport";
    for (const value of ["rtmp", "srt"]) {
      const option = document.createElement("option");
      option.value = value;
      option.textContent = value.toUpperCase();
      pushTransport.appendChild(option);
    }
    pushTransport.value = push.transport === "srt" ? "srt" : "rtmp";

    const pushPublisherKind = document.createElement("select");
    pushPublisherKind.className = "stream-source-fallback-push-publisher-kind";
    for (const [value, label] of [["external", tr("externalPublisher", "Внешний publisher")]]) {
      const option = document.createElement("option");
      option.value = value;
      option.textContent = label;
      pushPublisherKind.appendChild(option);
    }
    pushPublisherKind.value = "external";

    const pushStreamName = document.createElement("input");
    pushStreamName.className = "stream-source-fallback-push-stream-name";
    pushStreamName.value = push.streamName || "";
    pushStreamName.placeholder = tr("pushStreamNamePlaceholder", "stream-name");

    const pushUrl = document.createElement("input");
    pushUrl.className = "stream-source-fallback-push-url";
    pushUrl.readOnly = true;
    pushUrl.value = state.sourceFallbackPushUrls[sourceFallbackPushUrlKey(selectedSourceFallbackStreamName(), index)] || "";
    pushUrl.placeholder = tr("pushUrlPlaceholder", "Нажмите «Сгенерировать publish URL»");

    const pushToken = document.createElement("button");
    pushToken.type = "button";
    pushToken.className = "stream-source-fallback-push-token";
    pushToken.textContent = tr("rotatePublishToken", "Сгенерировать publish URL");
    pushFields.append(pushTransport, pushPublisherKind, pushStreamName, pushUrl, pushToken);
    sourceWrap.appendChild(pushFields);

    const switchFields = document.createElement("div");
    switchFields.className = "stream-source-fallback-switch-fields";

    const inputAbsent = document.createElement("input");
    inputAbsent.type = "number";
    inputAbsent.min = "1";
    inputAbsent.step = "1";
    inputAbsent.className = "stream-source-fallback-input-absent";
    inputAbsent.value = String(positiveInteger(fallback.switchAfterInputAbsentSec, 10));
    inputAbsent.placeholder = "10";
    inputAbsent.title = tr("sourceFallbackInputAbsentTitle", "Секунд без входящих пакетов до переключения");

    const videoAbsent = document.createElement("input");
    videoAbsent.type = "number";
    videoAbsent.min = "1";
    videoAbsent.step = "1";
    videoAbsent.className = "stream-source-fallback-video-absent";
    videoAbsent.value = String(positiveInteger(fallback.switchAfterVideoAbsentSec, 20));
    videoAbsent.placeholder = "20";
    videoAbsent.title = tr("sourceFallbackVideoAbsentTitle", "Секунд без новых video packets до переключения");

    switchFields.append(inputAbsent, videoAbsent);
    sourceWrap.appendChild(switchFields);

    const up = document.createElement("button");
    up.type = "button";
    up.className = "stream-source-fallback-up";
    up.textContent = "↑";
    up.title = tr("moveUp", "Выше");

    const down = document.createElement("button");
    down.type = "button";
    down.className = "stream-source-fallback-down";
    down.textContent = "↓";
    down.title = tr("moveDown", "Ниже");

    const remove = document.createElement("button");
    remove.type = "button";
    remove.className = "stream-source-fallback-remove";
    remove.textContent = "×";
    remove.title = tr("delete", "Удалить");

    sourceType.addEventListener("change", () => {
      source.placeholder = fallbackSourcePlaceholder(sourceType.value);
      updateSourceFallbackRowMode(row);
      state.formDirty = true;
    });
    source.addEventListener("input", () => {
      state.formDirty = true;
    });
    imageFile.addEventListener("change", () => {
      state.formDirty = true;
    });
    videoFile.addEventListener("change", () => {
      state.formDirty = true;
    });
    for (const input of [pushTransport, pushPublisherKind, pushStreamName]) {
      input.addEventListener("input", () => {
        updateSourceFallbackRowMode(row);
        state.formDirty = true;
      });
      input.addEventListener("change", () => {
        updateSourceFallbackRowMode(row);
        state.formDirty = true;
      });
    }
    for (const input of [inputAbsent, videoAbsent]) {
      input.addEventListener("input", () => {
        state.formDirty = true;
      });
      input.addEventListener("change", () => {
        state.formDirty = true;
      });
    }
    pushToken.addEventListener("click", () => guarded(() => rotateSourceFallbackPushToken(row)));
    up.addEventListener("click", () => moveSourceFallbackRow(row, -1));
    down.addEventListener("click", () => moveSourceFallbackRow(row, 1));
    remove.addEventListener("click", () => {
      row.remove();
      updateSourceFallbackRows();
      state.formDirty = true;
    });
    row.addEventListener("dragstart", (event) => {
      row.classList.add("is-dragging");
      event.dataTransfer.effectAllowed = "move";
    });
    row.addEventListener("dragend", () => {
      row.classList.remove("is-dragging");
      updateSourceFallbackRows();
    });
    row.addEventListener("dragover", (event) => {
      event.preventDefault();
      const dragging = els.sourceFallbacksList.querySelector(".stream-source-fallback-row.is-dragging");
      if (!dragging || dragging === row) return;
      const rect = row.getBoundingClientRect();
      const after = event.clientY > rect.top + rect.height / 2;
      els.sourceFallbacksList.insertBefore(dragging, after ? row.nextSibling : row);
      state.formDirty = true;
    });

    row.append(drag, sourceType, sourceWrap, up, down, remove);
    updateSourceFallbackRowMode(row);
    return row;
  }

  function updateSourceFallbackRowMode(row) {
    if (!row) return;
    const sourceType = normalizeFallbackSourceType(row.querySelector(".stream-source-fallback-type")?.value);
    const source = row.querySelector(".stream-source-fallback-source");
    const imageFile = row.querySelector(".stream-source-fallback-image");
    const videoFile = row.querySelector(".stream-source-fallback-video");
    const pushFields = row.querySelector(".stream-source-fallback-push-fields");
    const pushToken = row.querySelector(".stream-source-fallback-push-token");
    const pushPublisherKind = row.querySelector(".stream-source-fallback-push-publisher-kind");
    const pushUrl = row.querySelector(".stream-source-fallback-push-url");
    const streamName = selectedSourceFallbackStreamName();
    const index = Number(row.dataset.fallbackIndex || "0");
    const isPush = sourceType === "push";

    if (source) {
      source.placeholder = fallbackSourcePlaceholder(sourceType);
      source.hidden = isPush;
      source.disabled = isPush;
    }
    if (imageFile) imageFile.hidden = sourceType !== "image";
    if (videoFile) videoFile.hidden = sourceType !== "video_file";
    if (pushFields) pushFields.hidden = !isPush;
    if (pushUrl) {
      pushUrl.value = state.sourceFallbackPushUrls[sourceFallbackPushUrlKey(streamName, index)] || "";
      pushUrl.placeholder = streamName
        ? tr("pushUrlPlaceholder", "Нажмите «Сгенерировать publish URL»")
        : tr("saveStreamFirstPlaceholder", "Сначала сохраните поток");
    }
    if (pushToken) {
      const external = !pushPublisherKind || pushPublisherKind.value === "external";
      const saved = Boolean(selectedStream() && selectedStream().name);
      const edgeLicenseError = licenseFeatureError("edge_agent");
      pushToken.disabled = !isPush || !external || !saved || state.formDirty || Boolean(edgeLicenseError);
      pushToken.title = edgeLicenseError
        ? edgeLicenseError
        : !external
        ? tr("pushTokenOnlyExternal", "Publish URL генерируется только для внешнего push")
        : state.formDirty
          ? tr("saveChangesBeforeToken", "Сначала сохраните изменения потока")
          : !saved
            ? tr("saveStreamFirst", "save stream first")
            : "";
    }
  }

  function fallbackSourcePlaceholder(sourceType) {
    if (sourceType === "push") return "push://stream-name";
    if (sourceType === "hls_passthrough") return "https://example.com/live/index.m3u8";
    if (sourceType === "udp_multicast_passthrough") return "udp://@239.0.0.1:1234";
    if (sourceType === "udp_multicast") return "udp://239.0.0.1:1234";
    if (sourceType === "image") return "/var/lib/sesame-dvr/static/image.jpg";
    if (sourceType === "video_file") return "/var/dvr/static-sources/example.loop.mp4";
    return "rtsp://backup.example/stream";
  }

  function moveSourceFallbackRow(row, direction) {
    if (!row || !els.sourceFallbacksList) return;
    const sibling = direction < 0 ? row.previousElementSibling : row.nextElementSibling;
    if (!sibling) return;
    if (direction < 0) {
      els.sourceFallbacksList.insertBefore(row, sibling);
    } else {
      els.sourceFallbacksList.insertBefore(sibling, row);
    }
    updateSourceFallbackRows();
    state.formDirty = true;
  }

  function updateSourceFallbackRows() {
    if (!els.sourceFallbacksList) return;
    const rows = [...els.sourceFallbacksList.querySelectorAll(".stream-source-fallback-row")];
    rows.forEach((row, index) => {
      row.dataset.fallbackIndex = String(index);
      const up = row.querySelector(".stream-source-fallback-up");
      const down = row.querySelector(".stream-source-fallback-down");
      if (up) up.disabled = index === 0;
      if (down) down.disabled = index === rows.length - 1;
      updateSourceFallbackRowMode(row);
    });
  }

  function addSourceFallbackRow() {
    if (!els.sourceFallbacksList || !sourceFallbackLicensed()) return;
    els.sourceFallbacksList.appendChild(sourceFallbackRow({ sourceType: selectedSourceType(), source: "" }));
    updateSourceFallbackRows();
    state.formDirty = true;
  }

  function sourceFallbacksPayload() {
    if (!els.sourceFallbacksList || !sourceFallbackLicensed()) return [];
    return [...els.sourceFallbacksList.querySelectorAll(".stream-source-fallback-row")]
      .map((row) => {
        const sourceType = normalizeFallbackSourceType(row.querySelector(".stream-source-fallback-type")?.value);
        const switchCriteria = {
          switchAfterInputAbsentSec: positiveInteger(row.querySelector(".stream-source-fallback-input-absent")?.value, 10),
          switchAfterVideoAbsentSec: positiveInteger(row.querySelector(".stream-source-fallback-video-absent")?.value, 20)
        };
        if (sourceType === "push") {
          const streamName = (row.querySelector(".stream-source-fallback-push-stream-name")?.value || "").trim();
          const transport = row.querySelector(".stream-source-fallback-push-transport")?.value || "rtmp";
          const publisherKind = row.querySelector(".stream-source-fallback-push-publisher-kind")?.value || "external";
          return {
            id: row.dataset.fallbackId || null,
            sourceType,
            source: streamName ? `push://${streamName}` : "",
            ...switchCriteria,
            push: {
              transport,
              publisherKind,
              streamName,
              requested: publisherKind === "agent"
            }
          };
        }
        const source = (row.querySelector(".stream-source-fallback-source")?.value || "").trim();
        return {
          id: row.dataset.fallbackId || null,
          sourceType,
          source,
          ...switchCriteria
        };
      })
      .filter((fallback) => fallback.source !== "");
  }

  async function uploadStaticImageFallbackSources(streamName) {
    if (!els.sourceFallbacksList || !sourceFallbackLicensed()) return;

    const rows = [...els.sourceFallbacksList.querySelectorAll(".stream-source-fallback-row")];

    for (const [index, row] of rows.entries()) {
      const sourceType = normalizeFallbackSourceType(row.querySelector(".stream-source-fallback-type")?.value);
      if (sourceType !== "image") continue;

      const imageInput = row.querySelector(".stream-source-fallback-image");
      const file = imageInput && imageInput.files && imageInput.files.length ? imageInput.files[0] : null;
      if (!file) continue;

      const assetName = staticFallbackAssetName(streamName, index);
      const result = await api(
        `/api/streams/${encodeURIComponent(streamName)}/static-image?asset=${encodeURIComponent(assetName)}`,
        {
          method: "PUT",
          headers: { "content-type": file.type || "image/jpeg" },
          body: file
        }
      );

      if (!result || !result.source) {
        throw new Error(tr("staticImageUploadFailed", "Не удалось загрузить JPEG источник"));
      }

      const source = row.querySelector(".stream-source-fallback-source");
      if (source) source.value = result.source;
      imageInput.value = "";
    }
  }

  async function uploadStaticVideoFallbackSources(streamName) {
    if (!els.sourceFallbacksList || !sourceFallbackLicensed()) return;

    const rows = [...els.sourceFallbacksList.querySelectorAll(".stream-source-fallback-row")];

    for (const [index, row] of rows.entries()) {
      const sourceType = normalizeFallbackSourceType(row.querySelector(".stream-source-fallback-type")?.value);
      if (sourceType !== "video_file") continue;

      const videoInput = row.querySelector(".stream-source-fallback-video");
      const file = videoInput && videoInput.files && videoInput.files.length ? videoInput.files[0] : null;
      if (!file) continue;

      const assetName = staticFallbackAssetName(streamName, index);
      const result = await api(
        `/api/streams/${encodeURIComponent(streamName)}/static-video?asset=${encodeURIComponent(assetName)}`,
        {
          method: "PUT",
          headers: { "content-type": file.type || "video/mp4" },
          body: file
        }
      );

      if (!result || !result.source) {
        throw new Error(tr("staticVideoUploadFailed", "Не удалось загрузить видео-источник"));
      }

      const source = row.querySelector(".stream-source-fallback-source");
      if (source) source.value = result.source;
      videoInput.value = "";
    }
  }

  function staticFallbackAssetName(streamName, index) {
    const suffix = `.fallback-${index + 1}`;
    const maxPrefixLength = Math.max(1, 128 - suffix.length);
    return `${String(streamName || "stream").slice(0, maxPrefixLength)}${suffix}`;
  }

  function pushStreamName(stream = selectedStream()) {
    const push = stream && stream.push ? stream.push : null;
    return (push && push.streamName) || els.name.value.trim();
  }

  function updateSourceTypeUi(stream = selectedStream()) {
    if (!els.sourceType || !els.source) return;
    const edgeAllowed = licenseFeatureEnabled("edge_agent");
    const pushOption = els.sourceType.querySelector('option[value="push"]');
    if (pushOption) pushOption.disabled = !edgeAllowed && selectedSourceType() !== "push";
    const multiBitrateOption = els.sourceType.querySelector('option[value="multi_bitrate_hls"]');
    if (multiBitrateOption) {
      multiBitrateOption.disabled = Boolean(stream && !isMultiBitrateStream(stream) && !state.creatingNew);
    }
    const sourceType = selectedSourceType();
    const push = sourceTypeIsPush(sourceType);
    const image = sourceTypeIsImage(sourceType);
    const videoFile = sourceTypeIsVideoFile(sourceType);
    const udpMulticast = sourceTypeIsUdpMulticast(sourceType);
    const hlsPassthrough = sourceTypeIsHlsPassthrough(sourceType);
    const udpMulticastPassthrough = sourceTypeIsUdpMulticastPassthrough(sourceType);
    const passthrough = hlsPassthrough || udpMulticastPassthrough;
    const multiBitrate = sourceTypeIsMultiBitrateHls(sourceType);
    const streamName = pushStreamName(stream);
    if (els.sourceField) els.sourceField.hidden = push || multiBitrate;
    if (els.sourceFallbacksPanel) {
      const licensed = sourceFallbackLicensed();
      els.sourceFallbacksPanel.hidden = !licensed;
      els.sourceFallbacksPanel.classList.toggle("is-disabled", !licensed);
      if (els.addSourceFallback) els.addSourceFallback.disabled = !licensed;
    }
    if (els.staticImageField) els.staticImageField.hidden = !image;
    if (els.staticVideoField) els.staticVideoField.hidden = !videoFile;
    els.source.required = !push && !image && !videoFile && !multiBitrate;
    els.source.disabled = push || image || videoFile || multiBitrate;
    setControlContainerHidden(els.retention, multiBitrate);
    setControlContainerHidden(els.audioCodec, multiBitrate || passthrough);
    setControlContainerHidden(els.directArchiveVideoTimelineRepairMode, multiBitrate || passthrough);
    setControlContainerHidden(els.disableAudio, multiBitrate || passthrough);
    setControlContainerHidden(els.webrtcFastStart, multiBitrate || passthrough);
    setControlContainerHidden(els.archiveEnabled, multiBitrate);
    if (push) {
      els.source.placeholder = "";
      els.source.value = streamName ? `push://${streamName}` : "";
    } else if (multiBitrate) {
      els.source.placeholder = "";
      els.source.value = multiBitrateSourceSummary(stream);
    } else if (image) {
      if (stream && stream.sourceType === "image") {
        els.source.value = stream.source || "";
      } else {
        els.source.value = "";
      }
      els.source.placeholder = tr("staticImageSourcePlaceholder", "JPEG будет сохранён на сервере");
    } else if (videoFile) {
      if (stream && stream.sourceType === "video_file") {
        els.source.value = stream.source || "";
      } else {
        els.source.value = "";
      }
      els.source.placeholder = tr("staticVideoSourcePlaceholder", "Видео будет сохранено на сервере");
    } else if (hlsPassthrough) {
      if (stream) els.source.value = stream.source || "";
      els.source.placeholder = "https://example.com/live/index.m3u8";
    } else if (stream) {
      els.source.value = stream.source || "";
      els.source.placeholder = udpMulticast || udpMulticastPassthrough
        ? tr(
            "udpMulticastSourcePlaceholder",
            "udp://@239.10.10.10:5000?localaddr=192.168.0.1&overrun_nonfatal=1&fifo_size=5000000"
          )
        : "";
    } else {
      els.source.placeholder = udpMulticast || udpMulticastPassthrough
        ? tr(
            "udpMulticastSourcePlaceholder",
            "udp://@239.10.10.10:5000?localaddr=192.168.0.1&overrun_nonfatal=1&fifo_size=5000000"
          )
        : "";
    }
    updatePushPublisherUi(stream);
    updateEventArchiveUi(sourceType);
    updateTimelapseUi(sourceType);
    updateFailoverUi(stream);
    renderStreamMultiBitratePanel(stream);
  }

  function updateTimelapseUi(sourceType = selectedSourceType()) {
    const supported = timelapseSupportedBySourceType(sourceType);
    if (els.timelapseEnabled) {
      els.timelapseEnabled.disabled = !supported;
      if (!supported) els.timelapseEnabled.checked = false;
      setControlContainerHidden(els.timelapseEnabled, !supported);
    }

    const enabled = supported && els.timelapseEnabled && els.timelapseEnabled.checked;
    if (els.timelapsePanel) els.timelapsePanel.hidden = !enabled;
    if (els.timelapseFramesPerHour) els.timelapseFramesPerHour.disabled = !enabled;
    if (els.timelapseRetention) els.timelapseRetention.disabled = !enabled;
    if (els.timelapsePlaybackFps) els.timelapsePlaybackFps.disabled = !enabled;
  }

  function eventArchiveRetentionSupportedBySourceType(value = selectedSourceType()) {
    return (
      licenseFeatureEnabled("event_archive_retention") &&
      !sourceTypeIsImage(value) &&
      !sourceTypeIsVideoFile(value) &&
      !sourceTypeIsMultiBitrateHls(value) &&
      !sourceTypeIsHlsPassthrough(value) &&
      !sourceTypeIsUdpMulticastPassthrough(value)
    );
  }

  function updateEventArchiveUi(sourceType = selectedSourceType()) {
    const supported = eventArchiveRetentionSupportedBySourceType(sourceType);
    if (els.eventArchiveRetentionEnabled) {
      els.eventArchiveRetentionEnabled.disabled = !supported;
      if (!supported) els.eventArchiveRetentionEnabled.checked = false;
      setControlContainerHidden(els.eventArchiveRetentionEnabled, !supported);
    }

    const enabled = supported && els.eventArchiveRetentionEnabled && els.eventArchiveRetentionEnabled.checked;
    if (els.eventArchivePanel) els.eventArchivePanel.hidden = !enabled;
    if (els.eventArchiveMaxSize) els.eventArchiveMaxSize.disabled = !enabled;
    if (els.eventArchiveMaxSizeUnit) els.eventArchiveMaxSizeUnit.disabled = !enabled;
    if (els.eventArchiveMaxDuration) els.eventArchiveMaxDuration.disabled = !enabled;
    if (els.eventArchiveMaxAge) els.eventArchiveMaxAge.disabled = !enabled;
    if (els.eventArchivePaddingBefore) els.eventArchivePaddingBefore.disabled = !enabled;
    if (els.eventArchivePaddingAfter) els.eventArchivePaddingAfter.disabled = !enabled;
  }

  function failoverSupportedBySourceType(value = selectedSourceType()) {
    return (
      !sourceTypeIsImage(value) &&
      !sourceTypeIsVideoFile(value) &&
      !sourceTypeIsMultiBitrateHls(value) &&
      !sourceTypeIsHlsPassthrough(value) &&
      !sourceTypeIsUdpMulticastPassthrough(value)
    );
  }

  function failoverLicensed() {
    return licenseStatusLoaded() && licenseFeatureEnabled("dvr_failover");
  }

  function applyFailoverForm(stream) {
    const failover = stream && stream.failover ? stream.failover : {};
    const repair = failover.repair || {};
    const hotBuffer = failover.hotBuffer || {};
    if (els.failoverMode) els.failoverMode.value = failover.mode || "none";
    if (els.failoverPeerUrl) els.failoverPeerUrl.value = failover.peerUrl || "";
    if (els.failoverRepairEnabled) els.failoverRepairEnabled.checked = repair.enabled === true;
    if (els.failoverRepairDeleteOnBackup) els.failoverRepairDeleteOnBackup.checked = repair.deleteOnBackup === true;
    if (els.failoverRepairPollInterval) els.failoverRepairPollInterval.value = repair.pollIntervalSec || 300;
    if (els.failoverRepairLookback) els.failoverRepairLookback.value = repair.lookbackHours || 24;
    if (els.failoverRepairBandwidth) els.failoverRepairBandwidth.value = repair.maxBandwidthBytesPerSec ?? "";
    if (els.failoverRepairConcurrency) els.failoverRepairConcurrency.value = repair.maxConcurrentDownloads || repair.maxConcurrency || 1;
    if (els.failoverRepairDeleteGrace) els.failoverRepairDeleteGrace.value = repair.deleteGraceSec || 3600;
    if (els.failoverPollInterval) els.failoverPollInterval.value = failover.pollIntervalSec || 10;
    if (els.failoverFailureThreshold) els.failoverFailureThreshold.value = failover.failureThreshold || 3;
    if (els.failoverRecoveryThreshold) els.failoverRecoveryThreshold.value = failover.recoveryThreshold || 12;
    if (els.failoverRecoveryMinStable) {
      els.failoverRecoveryMinStable.value = failover.recoveryMinStableSec || failover.stableRecoveryDurationSec || 120;
    }
    if (els.failoverMasterFreshAge) els.failoverMasterFreshAge.value = failover.masterFreshSegmentMaxAgeSec || 20;
    if (els.failoverStartCooldown) els.failoverStartCooldown.value = failover.failoverStartCooldownSec || 60;
    if (els.failoverStopDelay) els.failoverStopDelay.value = failover.failoverStopDelaySec || 180;
    if (els.failoverBackupRetentionBytes) els.failoverBackupRetentionBytes.value = failover.backupRetentionMaxBytes ?? "";
    if (els.failoverHotBufferEnabled) els.failoverHotBufferEnabled.checked = hotBuffer.enabled === true;
    if (els.failoverHotBufferDuration) els.failoverHotBufferDuration.value = hotBuffer.durationSec || 300;
    if (els.failoverHotBufferMaxBytes) els.failoverHotBufferMaxBytes.value = hotBuffer.maxBytes ?? "";
    renderFailoverState(stream);
  }

  function updateFailoverUi(stream = selectedStream()) {
    if (!els.failoverPanel || !els.failoverMode) return;
    const sourceSupported = failoverSupportedBySourceType();
    const supported = sourceSupported && failoverLicensed();
    els.failoverPanel.hidden = !supported;
    els.failoverMode.disabled = !supported;
    if (!supported) {
      if (!sourceSupported || licenseStatusLoaded()) els.failoverMode.value = "none";
      if (els.failoverPeerField) els.failoverPeerField.hidden = true;
      if (els.failoverPeerUrl) {
        els.failoverPeerUrl.disabled = true;
        els.failoverPeerUrl.required = false;
      }
      if (els.failoverMasterChecks) els.failoverMasterChecks.hidden = true;
      if (els.failoverMasterFields) els.failoverMasterFields.hidden = true;
      if (els.failoverBackupChecks) els.failoverBackupChecks.hidden = true;
      if (els.failoverBackupFields) els.failoverBackupFields.hidden = true;
      if (els.failoverHotBufferDuration) els.failoverHotBufferDuration.disabled = true;
      if (els.failoverHotBufferMaxBytes) els.failoverHotBufferMaxBytes.disabled = true;
      if (els.failoverHotBufferWarning) els.failoverHotBufferWarning.hidden = true;
      if (els.failoverHotBufferEnabled) els.failoverHotBufferEnabled.title = "";
      renderFailoverState(stream);
      return;
    }

    const mode = els.failoverMode.value || "none";
    const master = mode === "master";
    const backup = mode === "backup";
    if (els.failoverPeerField) els.failoverPeerField.hidden = mode === "none";
    if (els.failoverPeerUrl) {
      els.failoverPeerUrl.disabled = mode === "none";
      els.failoverPeerUrl.required = mode !== "none";
    }
    if (els.failoverMasterChecks) els.failoverMasterChecks.hidden = !master;
    if (els.failoverMasterFields) els.failoverMasterFields.hidden = !master;
    if (els.failoverBackupChecks) els.failoverBackupChecks.hidden = !backup;
    if (els.failoverBackupFields) els.failoverBackupFields.hidden = !backup;
    const hotBufferEnabled = backup && els.failoverHotBufferEnabled && els.failoverHotBufferEnabled.checked;
    if (els.failoverHotBufferDuration) els.failoverHotBufferDuration.disabled = !hotBufferEnabled;
    if (els.failoverHotBufferMaxBytes) els.failoverHotBufferMaxBytes.disabled = !hotBufferEnabled;
    if (els.failoverHotBufferWarning) els.failoverHotBufferWarning.hidden = !hotBufferEnabled;
    if (els.failoverHotBufferEnabled) {
      els.failoverHotBufferEnabled.title = hotBufferEnabled
        ? tr("failoverHotBufferWarning", "Hot-buffer opens a second continuous camera connection and can fail on single-client RTSP cameras.")
        : "";
    }
    renderFailoverState(stream);
  }

  function renderFailoverState(stream = selectedStream()) {
    if (!els.failoverState) return;
    const failover = stream && stream.failover ? stream.failover : {};
    const trigger = failover.triggerState || null;
    const stateLabel = trigger && trigger.state ? trigger.state : failover.mode || "none";
    els.failoverState.textContent = stateLabel;
    els.failoverState.className = `pill ${stateLabel === "recording_due_to_failover" ? "is-bad" : stateLabel === "none" ? "" : "is-good"}`;
    if (trigger && trigger.lastError) els.failoverState.title = trigger.lastError;
    else els.failoverState.removeAttribute("title");
  }

  function setControlContainerHidden(control, hidden) {
    if (!control) return;
    const label = control.closest("label");
    if (label) label.hidden = Boolean(hidden);
  }

  function renderStreamMultiBitratePanel(stream = selectedStream(), options = {}) {
    if (!els.multiBitrateForm) return;
    const show = sourceTypeIsMultiBitrateHls();
    els.multiBitrateForm.hidden = !show;
    if (!show) return;

    if (isMultiBitrateStream(stream)) {
      state.multiBitrateSelectedName = stream.name;
      state.multiBitrateEditingOriginalName = stream.name;
    } else if (!stream || state.creatingNew) {
      state.multiBitrateSelectedName = null;
      state.multiBitrateEditingOriginalName = "";
    }

    renderMultiBitrateStreamOptions();
    renderMultiBitrateForm(
      state.multiBitrateEditingOriginalName === "" ? null : selectedMultiBitrateStream(),
      { preserveDirty: Boolean(options.preserveDirty) }
    );
  }

  function selectedPushPublisherKind(stream = selectedStream()) {
    return els.pushPublisherKind ? els.pushPublisherKind.value : stream && stream.push ? stream.push.publisherKind || "external" : "external";
  }

  function selectedPushTransport(stream = selectedStream()) {
    if (els.pushTransport && els.pushTransport.value) return els.pushTransport.value;
    return stream && stream.push ? stream.push.transport || "rtmp" : "rtmp";
  }

  function updatePushPublisherUi(stream = selectedStream()) {
    if (!els.pushPublisherKind) return;
    const showAgentFields = sourceTypeIsPush() && selectedPushPublisherKind(stream) === "agent";
    if (els.pushAgentField) els.pushAgentField.hidden = !showAgentFields;
    if (els.pushAgentCameraField) els.pushAgentCameraField.hidden = !showAgentFields;
    if (els.refreshPushAgents) els.refreshPushAgents.hidden = !showAgentFields;
    if (els.pushAgentDetails) els.pushAgentDetails.hidden = !showAgentFields;
    if (els.pushAgentActions) els.pushAgentActions.hidden = !showAgentFields;
    if (els.pushAgent) els.pushAgent.disabled = !showAgentFields;
    if (els.pushAgentCamera) els.pushAgentCamera.disabled = !showAgentFields;
    renderPushAgentOptions(stream);
  }

  function selectedPushAgent(stream = selectedStream()) {
    const id = els.pushAgent ? els.pushAgent.value : "";
    const push = stream && stream.push ? stream.push : null;
    return state.agents.find((agent) => agent.id === id) || (push && push.agent) || null;
  }

  function selectedPushAgentCamera(stream = selectedStream()) {
    const id = els.pushAgentCamera ? els.pushAgentCamera.value : "";
    const push = stream && stream.push ? stream.push : null;
    return state.pushAgentCameras.find((camera) => camera.agentCameraId === id) || (push && push.agentCamera) || null;
  }

  function renderPushAgentOptions(stream = selectedStream()) {
    if (!els.pushAgent || !els.pushAgentCamera) return;
    const push = stream && stream.push ? stream.push : null;
    const selectedAgentId = els.pushAgent.value || (push && push.agentId) || state.pushAgentCameraAgentId || "";
    const selectedCameraId = els.pushAgentCamera.value || (push && push.agentCameraId) || "";

    replaceSelectOptions(
      els.pushAgent,
      state.agents.map((agent) => ({
        value: agent.id,
        label: [agent.name || agent.id, agent.status].filter(Boolean).join(" · ")
      })),
      selectedAgentId,
      tr("selectAgent", "Выберите агента")
    );

    const camerasForSelectedAgent =
      state.pushAgentCameraAgentId === els.pushAgent.value ? state.pushAgentCameras : [];

    replaceSelectOptions(
      els.pushAgentCamera,
      camerasForSelectedAgent.map((camera) => ({
        value: camera.agentCameraId,
        label: [camera.name || camera.agentCameraId, camera.rtspUrlRedacted].filter(Boolean).join(" · ")
      })),
      selectedCameraId,
      tr("selectAgentCamera", "Выберите камеру агента")
    );
  }

  function replaceSelectOptions(select, options, selectedValue, placeholder) {
    const current = selectedValue || select.value || "";
    select.innerHTML = "";
    const empty = document.createElement("option");
    empty.value = "";
    empty.textContent = placeholder || "-";
    select.appendChild(empty);
    for (const option of options) {
      const node = document.createElement("option");
      node.value = option.value;
      node.textContent = option.label || option.value;
      select.appendChild(node);
    }
    if (current && Array.from(select.options).some((option) => option.value === current)) {
      select.value = current;
    }
  }

  async function loadPushAgentsForForm(agentId = "", cameraId = "") {
    const data = await api("/api/agents");
    state.agents = Array.isArray(data.agents) ? data.agents : [];
    const selectedAgentId = agentId || (els.pushAgent && els.pushAgent.value) || (state.agents[0] && state.agents[0].id) || "";
    if (selectedAgentId) {
      const camerasData = await api(`/api/agents/${encodeURIComponent(selectedAgentId)}/cameras`);
      state.pushAgentCameras = Array.isArray(camerasData.cameras) ? camerasData.cameras : [];
      state.pushAgentCameraAgentId = selectedAgentId;
    } else {
      state.pushAgentCameras = [];
      state.pushAgentCameraAgentId = null;
    }
    if (els.pushAgent) els.pushAgent.value = selectedAgentId;
    if (els.pushAgentCamera && cameraId) els.pushAgentCamera.value = cameraId;
    renderPushPanel(selectedStream());
  }

  function renderPushAgentCameraStatus() {
    const agentMode = sourceTypeIsPush() && selectedPushPublisherKind() === "agent";
    const stream = selectedStream();
    const agent = selectedPushAgent(stream);
    const camera = selectedPushAgentCamera(stream);
    const licenseError = licenseFeatureError("edge_agent");
    if (els.pushAgentDetails) els.pushAgentDetails.hidden = !agentMode;
    if (els.pushAgentActions) els.pushAgentActions.hidden = !agentMode;
    if (!agentMode) {
      if (els.pushAgentOperation) els.pushAgentOperation.hidden = true;
      return;
    }

    if (els.pushAgentMediaStatus) els.pushAgentMediaStatus.textContent = camera ? agentValueSummary(camera.mediaStatus, tr("media", "media")) || "-" : "-";
    if (els.pushAgentOnvifStatus) els.pushAgentOnvifStatus.textContent = camera ? agentOnvifStatusSummary(camera.onvifStatus) || "-" : "-";
    if (els.pushAgentLastSeen) els.pushAgentLastSeen.textContent = camera && camera.lastSeenAt ? formatIsoDateTime(camera.lastSeenAt) : "-";
    if (els.pushAgentRtsp) {
      const rtsp = camera && camera.rtspUrlRedacted ? camera.rtspUrlRedacted : "-";
      els.pushAgentRtsp.textContent = rtsp;
      els.pushAgentRtsp.title = rtsp;
    }
    if (els.scanPushAgentCameras) {
      const error = licenseError || agentCapabilityError(agent, ["onvif_events"]);
      els.scanPushAgentCameras.disabled = Boolean(error);
      els.scanPushAgentCameras.title = error;
    }
    if (els.testPushAgentCamera) {
      const error = licenseError || agentCapabilityError(agent, ["rtmp_push", "srt_push", "media", "onvif_events"]);
      els.testPushAgentCamera.disabled = Boolean(error) || !camera;
      els.testPushAgentCamera.title = !camera ? tr("agentCameraNotSelected", "Камера агента не выбрана") : error;
    }
    if (els.startPushAgentOnvif) {
      const error = licenseError || agentCapabilityError(agent, ["onvif_events"]);
      els.startPushAgentOnvif.disabled = Boolean(error) || !camera;
      els.startPushAgentOnvif.title = !camera ? tr("agentCameraNotSelected", "Камера агента не выбрана") : error;
    }
    if (els.stopPushAgentOnvif) {
      const error = licenseError || agentCapabilityError(agent, ["onvif_events"]);
      els.stopPushAgentOnvif.disabled = Boolean(error) || !camera;
      els.stopPushAgentOnvif.title = !camera ? tr("agentCameraNotSelected", "Камера агента не выбрана") : error;
    }
    setSystemOperationMessage(els.pushAgentOperation, "license", licenseError);
  }

  function renderPushPanel(stream) {
    if (!els.pushPanel) return;
    const sourceType = selectedSourceType();
    const show = sourceTypeIsPush(sourceType);
    els.pushPanel.hidden = !show;
    if (!show) return;
    updatePushPublisherUi(stream);

    const push = stream && stream.push ? stream.push : null;
    const session = push && push.session ? push.session : null;
    const authFailure = push && push.lastAuthFailure ? push.lastAuthFailure : null;
    const publishUrl = stream ? state.pushPublishUrls[stream.name] || "" : "";
    const external = selectedPushPublisherKind(stream) === "external";
    const saved = Boolean(stream && stream.name);
    const edgeLicenseError = licenseFeatureError("edge_agent");

    els.pushStatus.className = `pill ${session ? "is-good" : saved ? "is-bad" : ""}`;
    if (edgeLicenseError) {
      els.pushStatus.className = "pill is-bad";
      els.pushStatus.textContent = tr("licenseDisabled", "disabled by license");
    } else {
      els.pushStatus.textContent = session
        ? tr("pushSessionActive", "publisher active")
        : saved
          ? tr("pushWaitingPublisher", "waiting publisher")
          : tr("saveStreamFirst", "save stream first");
    }
    els.pushPublisher.textContent =
      session && session.publisherKind
        ? `${session.publisherKind}${session.agentId ? ` / ${session.agentId}` : ""}`
        : push && push.publisherKind
          ? push.publisherKind
          : "-";
    els.pushLastSeen.textContent = session && session.lastSeenAt ? formatIsoDateTime(session.lastSeenAt) : "-";
    els.pushBytes.textContent = session && session.bytesReceived != null ? formatBytes(session.bytesReceived) : "-";
    els.pushError.textContent =
      edgeLicenseError
        ? edgeLicenseError
        : session && session.restartReason
        ? session.restartReason
        : authFailure && authFailure.reason
          ? `${authFailure.reason}${authFailure.timestamp ? ` · ${formatIsoDateTime(authFailure.timestamp)}` : ""}`
          : "-";
    els.pushUrl.value = publishUrl;
    els.pushUrl.placeholder = saved
      ? tr("pushUrlPlaceholder", "Нажмите «Сгенерировать publish URL»")
      : tr("saveStreamFirstPlaceholder", "Сначала сохраните поток");
    els.rotatePushToken.disabled = Boolean(edgeLicenseError) || !external || !saved || state.formDirty;
    els.rotatePushToken.title = edgeLicenseError
      ? edgeLicenseError
      : !external
      ? tr("pushTokenOnlyExternal", "Publish URL генерируется только для внешнего push")
      : state.formDirty
        ? tr("saveChangesBeforeToken", "Сначала сохраните изменения потока")
        : "";
    els.copyPushUrl.disabled = !publishUrl;
    renderPushAgentCameraStatus();
  }

  function upsertStream(stream) {
    if (!stream || !stream.name) return;
    const index = state.streams.findIndex((item) => item.name === stream.name);
    if (index >= 0) {
      state.streams.splice(index, 1, stream);
    } else {
      state.streams.unshift(stream);
    }
    state.streamsSignature = streamsSignature(state.streams);
  }

  function selectSavedStream(name, stream) {
    if (stream && stream.name) upsertStream(stream);
    state.selectedName = stream && stream.name ? stream.name : name;
    state.preferredSelectedName = state.selectedName;
    state.optimisticStream = stream && stream.name ? stream : null;
    state.creatingNew = false;
    state.formDirty = false;
    state.multiBitrateFormDirty = false;
    state.lastFormKey = null;
    resetRangesState();
    renderStreams();
    renderSelected();
  }

  function formPayload(includeName) {
    const sourceType = selectedSourceType();
    const sourceIsPush = sourceTypeIsPush(sourceType);
    const sourceIsImage = sourceTypeIsImage(sourceType);
    const sourceIsVideoFile = sourceTypeIsVideoFile(sourceType);
    const sourceIsUdpMulticast = sourceTypeIsUdpMulticast(sourceType);
    const sourceIsHlsPassthrough = sourceTypeIsHlsPassthrough(sourceType);
    const sourceIsUdpMulticastPassthrough = sourceTypeIsUdpMulticastPassthrough(sourceType);
    const sourceIsPassthrough = sourceIsHlsPassthrough || sourceIsUdpMulticastPassthrough;
    let payloadSourceType = "direct";
    if (sourceIsPush) payloadSourceType = "push";
    else if (sourceIsImage) payloadSourceType = "image";
    else if (sourceIsVideoFile) payloadSourceType = "video_file";
    else if (sourceIsUdpMulticast) payloadSourceType = "udp_multicast";
    else if (sourceIsHlsPassthrough) payloadSourceType = "hls_passthrough";
    else if (sourceIsUdpMulticastPassthrough) payloadSourceType = "udp_multicast_passthrough";
    const streamName = els.name.value.trim();
    const existingPush = selectedStream() && selectedStream().push ? selectedStream().push : null;
    const onvifEventsRequested = Boolean(existingPush && existingPush.onvifEventsRequested);
    const payload = {
      displayName: els.displayName ? els.displayName.value.trim() || null : null,
      source: sourceIsPush ? `push://${pushStreamName() || streamName}` : els.source.value.trim(),
      sourceType: payloadSourceType,
      push: null,
      enabled: els.enabled.checked,
      archiveEnabled: els.archiveEnabled ? els.archiveEnabled.checked : true,
      disableAudio: sourceIsPassthrough ? false : els.disableAudio.checked,
      webrtcFastStart: sourceIsPassthrough ? false : els.webrtcFastStart ? els.webrtcFastStart.checked : false,
      audioCodec: sourceIsPassthrough ? null : els.audioCodec ? els.audioCodec.value || null : null,
      directArchiveVideoTimelineRepairMode: els.directArchiveVideoTimelineRepairMode
        ? sourceIsPassthrough
          ? null
          : els.directArchiveVideoTimelineRepairMode.value || null
        : null,
      ingestProducer: null,
      authMode: els.authMode.value,
      authToken: els.authToken.value.trim() || null
    };
    if (sourceType === "push" && selectedPushPublisherKind() === "external") {
      const pushName = pushStreamName() || streamName;
      payload.push = {
        transport: selectedPushTransport(),
        publisherKind: "external",
        streamName: pushName
      };
    } else if (sourceType === "push" && selectedPushPublisherKind() === "agent") {
      payload.push = {
        transport: selectedPushTransport(),
        publisherKind: "agent",
        streamName: pushStreamName() || streamName,
        agentId: els.pushAgent ? els.pushAgent.value : "",
        agentCameraId: els.pushAgentCamera ? els.pushAgentCamera.value : "",
        requested: true,
        onvifEventsRequested
      };
    }
    if (includeName) payload.name = els.name.value.trim();
    const retention = els.retention.value.trim();
    payload.retentionDays = retention === "" ? null : retention;
    const eventArchiveSupported = eventArchiveRetentionSupportedBySourceType(sourceType);
    const eventArchiveEnabled = eventArchiveSupported && Boolean(els.eventArchiveRetentionEnabled && els.eventArchiveRetentionEnabled.checked);
    payload.eventArchiveRetentionEnabled = eventArchiveEnabled;
    payload.eventArchiveMaxBytes = eventArchiveEnabled ? eventArchiveMaxBytesPayload() : null;
    payload.eventArchiveMaxDuration =
      eventArchiveEnabled && els.eventArchiveMaxDuration && els.eventArchiveMaxDuration.value.trim() !== ""
        ? els.eventArchiveMaxDuration.value.trim()
        : null;
    payload.eventArchiveMaxAge =
      eventArchiveEnabled && els.eventArchiveMaxAge && els.eventArchiveMaxAge.value.trim() !== ""
        ? els.eventArchiveMaxAge.value.trim()
        : null;
    payload.eventArchivePaddingBeforeMs =
      eventArchiveEnabled && els.eventArchivePaddingBefore && els.eventArchivePaddingBefore.value.trim() !== ""
        ? nonNegativeSecondsToMs(els.eventArchivePaddingBefore.value, "eventArchivePaddingBeforeMs")
        : null;
    payload.eventArchivePaddingAfterMs =
      eventArchiveEnabled && els.eventArchivePaddingAfter && els.eventArchivePaddingAfter.value.trim() !== ""
        ? nonNegativeSecondsToMs(els.eventArchivePaddingAfter.value, "eventArchivePaddingAfterMs")
        : null;
    const timelapseSupported = timelapseSupportedBySourceType(sourceType);
    const timelapseEnabled = timelapseSupported && Boolean(els.timelapseEnabled && els.timelapseEnabled.checked);
    payload.timelapseEnabled = timelapseEnabled;
    payload.timelapseFramesPerHour = positiveInteger(els.timelapseFramesPerHour && els.timelapseFramesPerHour.value, 60);
    payload.timelapseRetentionDays =
      els.timelapseRetention && els.timelapseRetention.value.trim() !== ""
        ? els.timelapseRetention.value.trim()
        : null;
    payload.timelapsePlaybackFps = positiveInteger(els.timelapsePlaybackFps && els.timelapsePlaybackFps.value, 25);
    if (failoverLicensed()) payload.failover = failoverPayload(sourceType);
    if (sourceFallbackLicensed()) payload.fallbackSources = sourceFallbacksPayload();
    return payload;
  }

  function validateSourceFallbacksPayload(fallbacks) {
    for (const fallback of fallbacks || []) {
      if (!fallback.source) continue;
      if (fallback.sourceType === "push") {
        if (!fallback.push || !fallback.push.streamName || !fallback.source.startsWith("push://")) {
          throw new Error(tr("pushFallbackSourceRequired", "Для push-резерва укажите streamName"));
        }
        if (fallback.push.publisherKind !== "external") {
          throw new Error(tr("pushFallbackOnlyExternal", "Резервный push сейчас поддерживает только внешний publisher"));
        }
      }
    }
  }

  function failoverPayload(sourceType) {
    if (!failoverLicensed() || !failoverSupportedBySourceType(sourceType) || !els.failoverMode) return { mode: "none" };
    const mode = els.failoverMode.value || "none";
    const payload = { mode };
    if (mode === "none") return payload;

    payload.peerUrl = els.failoverPeerUrl ? els.failoverPeerUrl.value.trim() : "";

    if (mode === "master") {
      payload.repair = {
        enabled: Boolean(els.failoverRepairEnabled && els.failoverRepairEnabled.checked),
        pollIntervalSec: positiveInteger(els.failoverRepairPollInterval && els.failoverRepairPollInterval.value, 300),
        lookbackHours: positiveInteger(els.failoverRepairLookback && els.failoverRepairLookback.value, 24),
        maxBandwidthBytesPerSec: optionalInteger(els.failoverRepairBandwidth && els.failoverRepairBandwidth.value),
        maxConcurrentDownloads: positiveInteger(els.failoverRepairConcurrency && els.failoverRepairConcurrency.value, 1),
        deleteOnBackup: Boolean(els.failoverRepairDeleteOnBackup && els.failoverRepairDeleteOnBackup.checked),
        deleteGraceSec: positiveInteger(els.failoverRepairDeleteGrace && els.failoverRepairDeleteGrace.value, 3600)
      };
    }

    if (mode === "backup") {
      payload.pollIntervalSec = positiveInteger(els.failoverPollInterval && els.failoverPollInterval.value, 10);
      payload.failureThreshold = positiveInteger(els.failoverFailureThreshold && els.failoverFailureThreshold.value, 3);
      payload.recoveryThreshold = positiveInteger(els.failoverRecoveryThreshold && els.failoverRecoveryThreshold.value, 12);
      payload.recoveryMinStableSec = positiveInteger(els.failoverRecoveryMinStable && els.failoverRecoveryMinStable.value, 120);
      payload.masterFreshSegmentMaxAgeSec = positiveInteger(els.failoverMasterFreshAge && els.failoverMasterFreshAge.value, 20);
      payload.failoverStartCooldownSec = positiveInteger(els.failoverStartCooldown && els.failoverStartCooldown.value, 60);
      payload.failoverStopDelaySec = positiveInteger(els.failoverStopDelay && els.failoverStopDelay.value, 180);
      payload.backupRetentionMaxBytes = optionalInteger(els.failoverBackupRetentionBytes && els.failoverBackupRetentionBytes.value);
      payload.hotBuffer = {
        enabled: Boolean(els.failoverHotBufferEnabled && els.failoverHotBufferEnabled.checked),
        durationSec: positiveInteger(els.failoverHotBufferDuration && els.failoverHotBufferDuration.value, 300),
        maxBytes: optionalInteger(els.failoverHotBufferMaxBytes && els.failoverHotBufferMaxBytes.value)
      };
    }

    return payload;
  }

  function selectedStaticImageFile() {
    if (!els.staticImage || !els.staticImage.files || !els.staticImage.files.length) return null;
    return els.staticImage.files[0];
  }

  function selectedStaticVideoFile() {
    if (!els.staticVideo || !els.staticVideo.files || !els.staticVideo.files.length) return null;
    return els.staticVideo.files[0];
  }

  async function uploadStaticImageSource(name) {
    const file = selectedStaticImageFile();
    if (!file) return null;
    const result = await api(`/api/streams/${encodeURIComponent(name)}/static-image`, {
      method: "PUT",
      headers: { "content-type": file.type || "image/jpeg" },
      body: file
    });
    if (!result || !result.source) {
      throw new Error(tr("staticImageUploadFailed", "Не удалось загрузить JPEG источник"));
    }
    els.source.value = result.source;
    return result.source;
  }

  function staticImageSourceReady(source) {
    const value = String(source || "").trim().split("#")[0].split("?")[0].toLowerCase();
    return value.endsWith(".jpg") || value.endsWith(".jpeg");
  }

  async function uploadStaticVideoSource(name) {
    const file = selectedStaticVideoFile();
    if (!file) return null;
    const result = await api(`/api/streams/${encodeURIComponent(name)}/static-video`, {
      method: "PUT",
      headers: { "content-type": file.type || "video/mp4" },
      body: file
    });
    if (!result || !result.source) {
      throw new Error(tr("staticVideoUploadFailed", "Не удалось загрузить видео-источник"));
    }
    els.source.value = result.source;
    return result.source;
  }

  function staticVideoSourceReady(source) {
    const value = String(source || "").trim().split("#")[0].split("?")[0].toLowerCase();
    return value.endsWith(".mp4") || value.endsWith(".m4v") || value.endsWith(".mov") || value.endsWith(".webm") || value.endsWith(".mkv");
  }

  function updateAuthTokenState() {
    const isStatic = els.authMode.value === "static";
    els.authToken.disabled = !isStatic;
    els.authToken.placeholder = isStatic ? tr("tokenQueryPlaceholder", "token для query ?token=...") : "";
  }

  function failoverIdentityChangeError(error) {
    return (
      error &&
      error.status === 409 &&
      error.body &&
      error.body.error === "failover_identity_change_requires_confirmation"
    );
  }

  function failoverIdentityLabel(identity) {
    if (!identity) return tr("notConfigured", "не задано");
    const peer = identity.peer || {};
    return [
      identity.mode || "",
      peer.baseUrl || peer.peerUrlMasked || "",
      peer.streamName || ""
    ].filter(Boolean).join(" / ");
  }

  function confirmFailoverIdentityChange(error) {
    const change = error && error.body ? error.body.change || {} : {};
    const message = [
      tr(
        "confirmFailoverIdentityChange",
        "Изменяется failover-связь потока. Старые backup-интервалы могут стать недоступны для автоматического repair."
      ),
      "",
      `${tr("previousFailoverPeer", "Было")}: ${failoverIdentityLabel(change.previous)}`,
      `${tr("nextFailoverPeer", "Стало")}: ${failoverIdentityLabel(change.next)}`,
      "",
      tr("continueFailoverIdentityChange", "Продолжить сохранение?")
    ].join("\n");

    if (!window.confirm(message)) return { confirmed: false, purgeOldFailoverArchive: false };

    const purgeOldFailoverArchive = window.confirm(
      tr(
        "confirmPurgeOldFailoverArchive",
        "Удалить существующий локальный архив этого потока, связанный со старой failover-связью?"
      )
    );

    return { confirmed: true, purgeOldFailoverArchive };
  }

  async function saveStream(event) {
    event.preventDefault();
    if (sourceTypeIsMultiBitrateHls()) {
      await saveMultiBitrateStream(event);
      updateAdminRoute();
      return;
    }
    const editing = Boolean(selectedStream()) && els.name.disabled;
    const name = els.name.value.trim();
    const payload = formPayload(!editing);
    if (!name) {
      throw new Error("name and source are required");
    }
    if (!editing) requireValidStreamName(name);
    if (!editing && streamItemByName(name)) {
      throw new Error(tr("streamAlreadyExists", "Поток с таким техническим именем уже существует"));
    }
    if (payload.sourceType === "image") {
      const uploadedSource = await uploadStaticImageSource(name);
      if (uploadedSource) payload.source = uploadedSource;
      if (!staticImageSourceReady(payload.source)) payload.source = "";
    }
    if (payload.sourceType === "video_file") {
      const uploadedSource = await uploadStaticVideoSource(name);
      if (uploadedSource) payload.source = uploadedSource;
      if (!staticVideoSourceReady(payload.source)) payload.source = "";
    }
    await uploadStaticImageFallbackSources(name);
    await uploadStaticVideoFallbackSources(name);
    if (sourceFallbackLicensed()) payload.fallbackSources = sourceFallbacksPayload();
    if (payload.sourceType !== "push" && !payload.source) {
      throw new Error(
        payload.sourceType === "image"
          ? tr("nameAndStaticImageRequired", "Укажите имя и выберите JPEG файл")
          : payload.sourceType === "video_file"
            ? tr("nameAndStaticVideoRequired", "Укажите имя и выберите видео-файл")
          : "name and source are required"
      );
    }
    validateSourceFallbacksPayload(payload.fallbackSources);
    if (payload.sourceType === "push" && (!payload.push || !payload.push.publisherKind)) {
      throw new Error("push publisher is required");
    }
    if (
      payload.sourceType === "push" &&
      payload.push.publisherKind === "agent" &&
      (!payload.push.agentId || !payload.push.agentCameraId)
    ) {
      throw new Error("agent and agent camera are required");
    }
    let savedStream;
    if (editing) {
      try {
        savedStream = await jsonApi(`/api/streams/${encodeURIComponent(name)}`, "PUT", payload);
      } catch (error) {
        if (!failoverIdentityChangeError(error)) throw error;
        const decision = confirmFailoverIdentityChange(error);
        if (!decision.confirmed) return;
        payload.confirmFailoverIdentityChange = true;
        payload.purgeOldFailoverArchive = decision.purgeOldFailoverArchive;
        savedStream = await jsonApi(`/api/streams/${encodeURIComponent(name)}`, "PUT", payload);
      }
      toast(tr("streamUpdated", "Поток обновлён"));
    } else {
      savedStream = await jsonApi("/api/streams", "POST", payload);
      toast(tr("streamAdded", "Поток добавлен"));
    }
    const selectedName = savedStream && savedStream.name ? savedStream.name : name;
    selectSavedStream(selectedName, savedStream);
    updateAdminRoute();
    await loadStreams(true, { forceRender: true, selectName: selectedName });
  }

  async function rotatePushToken() {
    const stream = requireStream();
    const push = stream && stream.push ? stream.push : null;
    if (streamSourceType(stream) !== "push" || !push || push.publisherKind !== "external") {
      throw new Error(tr("pushTokenOnlyExternal", "Publish URL генерируется только для внешнего push"));
    }
    if (state.formDirty) {
      throw new Error(tr("saveChangesBeforeToken", "Сначала сохраните изменения потока"));
    }

    const result = await jsonApi(`/api/streams/${encodeURIComponent(stream.name)}/push-token/rotate`, "POST", {});
    const savedStream = result.stream || stream;
    if (result.publish && result.publish.url) {
      state.pushPublishUrls[savedStream.name] = result.publish.url;
    }
    selectSavedStream(savedStream.name, savedStream);
    renderPushPanel(savedStream);
    toast(tr("pushPublishUrlGenerated", "Publish URL сгенерирован"));
  }

  async function rotateSourceFallbackPushToken(row) {
    const stream = requireStream();
    const rows = els.sourceFallbacksList ? [...els.sourceFallbacksList.querySelectorAll(".stream-source-fallback-row")] : [];
    const index = rows.indexOf(row);
    if (index < 0) return;
    const sourceType = normalizeFallbackSourceType(row.querySelector(".stream-source-fallback-type")?.value);
    const publisherKind = row.querySelector(".stream-source-fallback-push-publisher-kind")?.value || "external";
    if (sourceType !== "push" || publisherKind !== "external") {
      throw new Error(tr("pushTokenOnlyExternal", "Publish URL генерируется только для внешнего push"));
    }
    if (state.formDirty) {
      throw new Error(tr("saveChangesBeforeToken", "Сначала сохраните изменения потока"));
    }

    const result = await jsonApi(
      `/api/streams/${encodeURIComponent(stream.name)}/source-fallbacks/${index + 1}/push-token/rotate`,
      "POST",
      {}
    );
    const savedStream = result.stream || stream;
    if (result.publish && result.publish.url) {
      state.sourceFallbackPushUrls[sourceFallbackPushUrlKey(savedStream.name, index)] = result.publish.url;
    }
    selectSavedStream(savedStream.name, savedStream);
    renderSourceFallbacksForm(sourceFallbacksForStream(savedStream));
    toast(tr("pushPublishUrlGenerated", "Publish URL сгенерирован"));
  }

  async function runSelectedPushAgentCommand(kind) {
    const agent = selectedPushAgent();
    if (!agent) throw new Error("agent is not selected");

    const camera = selectedPushAgentCamera();
    let result;
    if (kind === "scan") {
      result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/cameras/scan`, "POST", { timeoutMs: 60000 });
      renderPushAgentScanOutput(result);
      await loadPushAgentsForForm(agent.id, camera && camera.agentCameraId);
      const completed = result && result.commandId
        ? await waitForAgentCommandResult(agent.id, result.commandId, 65000)
        : null;
      if (completed) {
        renderPushAgentScanOutput(completed);
        await loadPushAgentsForForm(agent.id, camera && camera.agentCameraId);
      }
      toast(tr("agentScanQueued", "Скан камер отправлен агенту"));
    } else if (kind === "test") {
      if (!camera) throw new Error("agent camera is not selected");
      result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/commands`, "POST", {
        command: "test_camera",
        payload: {
          cameraId: camera.agentCameraId,
          agentCameraId: camera.agentCameraId,
          cameraName: els.name.value.trim() || null
        }
      });
      toast(tr("agentTestQueued", "Проверка камеры отправлена агенту"));
    } else if (kind === "start_onvif_events" || kind === "stop_onvif_events") {
      if (!camera) throw new Error("agent camera is not selected");
      result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/commands`, "POST", {
        command: kind,
        payload: {
          cameraId: camera.agentCameraId,
          agentCameraId: camera.agentCameraId,
          cameraName: els.name.value.trim() || null
        }
      });
      toast(
        kind === "start_onvif_events"
          ? tr("agentOnvifStartQueued", "Запуск ONVIF events отправлен агенту")
          : tr("agentOnvifStopQueued", "Остановка ONVIF events отправлена агенту")
      );
      const stream = selectedStream();
      if (stream && stream.push && stream.push.publisherKind === "agent") {
        stream.push.onvifEventsRequested = kind === "start_onvif_events";
        upsertStream(stream);
        renderSelected();
      }
    } else {
      throw new Error("unknown agent command");
    }

    if (els.pushAgentOperation && kind !== "scan") {
      els.pushAgentOperation.hidden = false;
      els.pushAgentOperation.textContent = JSON.stringify(result, null, 2);
    }
  }

  async function waitForAgentCommandResult(agentId, commandId, timeoutMs) {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      const data = await api(`/api/agents/${encodeURIComponent(agentId)}/commands`);
      const commands = Array.isArray(data.commands) ? data.commands : [];
      const command = commands.find((item) => item && item.commandId === commandId);
      if (command && agentCommandTerminal(command)) return command;
      await delay(1000);
    }
    return null;
  }

  function agentCommandTerminal(command) {
    const status = command && (command.status || command.state);
    return status === "completed" || status === "failed" || status === "timed_out" || status === "offline";
  }

  function renderPushAgentScanOutput(command) {
    if (!els.pushAgentOperation) return;
    const status = command && (command.status || command.state || command.dispatchStatus || "queued");
    const candidates = extractAgentScanCandidates(command);
    const lines = [
      status === "completed"
        ? tr("agentScanCompleted", "Сканирование завершено.")
        : tr("agentScanPending", "Сканирование отправлено агенту. Результат появится здесь после ответа агента."),
      command && command.commandId ? `commandId=${command.commandId}` : "",
      `status=${status}`,
      status === "completed" ? tr("agentScanFoundCount", "найдено: {count}", { count: candidates.length }) : ""
    ].filter(Boolean);

    if (candidates.length > 0) {
      lines.push("");
      candidates.forEach((candidate, index) => {
        const endpoint = agentOnvifCandidateEndpoint(candidate);
        lines.push(`${index + 1}. ${agentOnvifCandidateTitle(candidate, endpoint)} - ${agentOnvifCandidateMeta(candidate, endpoint, null)}`);
      });
    }

    const payload = agentCommandResultPayload(command) || command;
    const details = agentCommandTerminal(command) ? `\n\n${JSON.stringify(payload, null, 2)}` : "";
    els.pushAgentOperation.hidden = false;
    els.pushAgentOperation.textContent = `${lines.join("\n")}${details}`;
  }

  function requireStream() {
    const stream = selectedStream();
    if (!stream) throw new Error("stream is not selected");
    return stream;
  }

  function embedUrl(stream = requireStream()) {
    const name = encodeURIComponent(stream.name);
    return absoluteUrl(withPlaybackAuth(`/${name}/embed.html?dvr=true&autoplay=false`, stream));
  }

  function withPlaybackAuth(pathOrUrl, stream) {
    const token = stream && stream.authMode === "static" ? stream.authToken || "" : "";
    if (!token) return pathOrUrl;
    const url = new URL(pathOrUrl, window.location.origin);
    url.searchParams.set("token", token);
    if (/^https?:\/\//i.test(pathOrUrl)) return url.toString();
    return `${url.pathname}${url.search}${url.hash}`;
  }

  function renderApiLinksIfOpen(stream) {
    if (!els.apiHelp.open) return;
    renderApiLinks(stream);
  }

  function renderApiLinks(stream) {
    els.apiLinks.innerHTML = "";
    if (!stream) {
      renderApiEmpty(tr("selectStreamForApiMethods", "Выберите поток, чтобы увидеть его API методы"));
      return;
    }

    let groups;
    try {
      groups = apiGroups(stream);
    } catch (error) {
      renderApiEmpty(error.message || String(error));
      return;
    }

    for (const group of groups) {
      const title = document.createElement("div");
      title.className = "api-group-title";
      title.textContent = group.title;
      els.apiLinks.appendChild(title);

      for (const item of group.items) {
        els.apiLinks.appendChild(apiRow(item));
      }
    }
  }

  function apiGroups(stream) {
    const name = encodeURIComponent(stream.name);
    if (isMultiBitrateStream(stream)) {
      const mediaItems = [
        apiItem("Live HLS", "GET", withPlaybackAuth(`/${name}/live.m3u8`, stream)),
        apiItem("Live HLS alias", "GET", withPlaybackAuth(`/${name}/index.m3u8`, stream)),
        apiItem("Live HLS video alias", "GET", withPlaybackAuth(`/${name}/video.m3u8`, stream))
      ];

      return [
        { title: tr("playbackAndArchive", "Воспроизведение и архив"), items: mediaItems },
        {
          title: "Management API",
          items: [
            apiItem("Multi-bitrate streams", "GET", "/api/config/multi-bitrate-streams"),
            apiItem(tr("apiGlobalSettings", "Глобальные настройки"), "PATCH", "/api/config")
          ]
        }
      ];
    }

    const mediaItems = [
      apiItem("Live HLS", "GET", withPlaybackAuth(`/${name}/live.m3u8`, stream)),
      apiItem("Live HLS alias", "GET", withPlaybackAuth(`/${name}/index.m3u8`, stream)),
      apiItem("Live HLS video alias", "GET", withPlaybackAuth(`/${name}/video.m3u8`, stream)),
      apiItem("Live fMP4 HLS", "GET", withPlaybackAuth(`/${name}/live.fmp4.m3u8`, stream)),
      apiItem("Live fMP4 alias", "GET", withPlaybackAuth(`/${name}/index.fmp4.m3u8`, stream)),
      apiItem("Live fMP4 video alias", "GET", withPlaybackAuth(`/${name}/video.fmp4.m3u8`, stream)),
      apiItem("Embed player", "GET", embedUrl(stream)),
      apiItem("Archive status", "GET", withPlaybackAuth(`/${name}/recording_status.json`, stream)),
      apiItem("Latest preview", "GET", withPlaybackAuth(`/${name}/preview.mp4`, stream)),
      apiItem("Latest JPG preview", "GET", withPlaybackAuth(previewJpegLatestUrl(name), stream))
    ];

    const range = archiveRange(stream);
    if (range) {
      const start = new Date(range.from * 1000).toISOString();
      const end = new Date(range.to * 1000).toISOString();
      mediaItems.push(
        apiItem(
          "Archive HLS",
          "GET",
          withPlaybackAuth(
            `/${name}/dvr.m3u8?start=${encodeURIComponent(start)}&end=${encodeURIComponent(end)}`,
            stream
          )
        )
      );

      if (stream.timelapseEnabled === true) {
        mediaItems.push(
          apiItem(
            "Timelapse HLS",
            "GET",
            withPlaybackAuth(`/${name}/timelapse.m3u8`, stream)
          )
        );
      }

      mediaItems.push(
        apiItem("Archive start preview", "GET", withPlaybackAuth(previewAtUrl(name, range.from), stream)),
        apiItem(
          "Archive start JPG preview",
          "GET",
          withPlaybackAuth(previewJpegAtUrl(name, range.from), stream)
        ),
        apiItem(
          "Archive fMP4 HLS",
          "GET",
          withPlaybackAuth(`/${name}/index-${range.from}-${range.duration}.fmp4.m3u8`, stream)
        ),
        apiItem(
          "Archive HLS by range",
          "GET",
          withPlaybackAuth(`/${name}/index-${range.from}-${range.duration}.m3u8`, stream)
        ),
        apiItem("Archive MP4", "GET", withPlaybackAuth(`/${name}/archive-${range.from}-${range.duration}.mp4`, stream))
      );
    }

    if (webRtcAvailable(stream)) {
      mediaItems.push(apiItem("Live WebRTC WHEP", "POST", whepUrl(stream)));
    }

    return [
      { title: tr("playbackAndArchive", "Воспроизведение и архив"), items: mediaItems },
      {
        title: "Management API",
        items: [
          apiItem(tr("apiStreamsList", "Список потоков"), "GET", "/api/streams"),
          apiItem(tr("apiClientSessions", "Клиентские сессии"), "GET", "/api/sessions"),
          apiItem(tr("apiGlobalDvrLog", "Глобальный лог Sesame DVR"), "GET", "/api/logs"),
          apiItem(tr("apiGlobalSettings", "Глобальные настройки"), "GET", "/api/config"),
          apiItem(tr("apiSystemDiagnostics", "Системная диагностика"), "GET", "/api/system/status"),
          apiItem(tr("apiLicenseStatus", "Статус лицензии"), "GET", "/api/system/license"),
          apiItem(tr("apiOnvifDevices", "ONVIF устройства"), "GET", "/api/onvif/devices"),
          apiItem(tr("apiOnvifCapabilities", "ONVIF возможности"), "POST", "/api/onvif/devices/capabilities/check"),
          apiItem(tr("apiOnvifEvents", "ONVIF события"), "GET", "/api/onvif/devices/<id>/events"),
          apiItem(tr("apiOnvifCollectors", "ONVIF сборщики событий"), "GET", "/api/onvif/events/subscriptions"),
          apiItem(tr("apiOnvifCollectorsBulk", "ONVIF bulk сборщиков"), "POST", "/api/onvif/events/subscriptions/bulk"),
          apiItem(tr("apiOnvifDevicesBulk", "ONVIF bulk устройств"), "POST", "/api/onvif/devices/bulk"),
          apiItem(tr("apiOnvifSubscribe", "ONVIF подписка на события"), "POST", "/api/onvif/devices/<id>/events/subscribe"),
          apiItem(tr("apiOnvifUnsubscribe", "ONVIF остановка событий"), "POST", "/api/onvif/devices/<id>/events/unsubscribe"),
          apiItem(tr("apiAddStream", "Добавить поток"), "POST", "/api/streams"),
          apiItem(tr("apiBulkOperations", "Массовые операции"), "POST", "/api/streams/bulk"),
          apiItem(tr("apiBulkJobStatus", "Статус bulk-задачи"), "GET", "/api/streams/bulk/<job-id>"),
          apiItem(tr("apiStreamStatus", "Статус потока"), "GET", `/api/streams/${name}`),
          apiItem(tr("apiStreamLogs", "Логи потока"), "GET", `/api/streams/${name}/logs`),
          apiItem(tr("ffprobeInfo", "Ffprobe инфо"), "GET", `/api/streams/${name}/ffprobe`),
          apiItem(tr("apiRunFfprobe", "Запустить ffprobe"), "POST", `/api/streams/${name}/ffprobe`),
          apiItem(tr("apiUploadStaticImage", "Загрузить JPEG источник"), "PUT", `/api/streams/${name}/static-image`),
          apiItem(tr("apiReplaceSettings", "Заменить настройки"), "PUT", `/api/streams/${name}`),
          apiItem(tr("apiPatchFields", "Изменить поля"), "PATCH", `/api/streams/${name}`),
          apiItem(tr("apiStartRuntime", "Старт runtime"), "POST", `/api/streams/${name}/start`),
          apiItem(tr("apiStopRuntime", "Стоп runtime"), "POST", `/api/streams/${name}/stop`),
          apiItem(tr("apiRestartRuntime", "Рестарт runtime"), "POST", `/api/streams/${name}/restart`),
          apiItem(tr("apiRebuildStreamCatalog", "Пересобрать каталог потока"), "POST", `/api/streams/${name}/rebuild-catalog`),
          ...(stream.timelapseEnabled === true
            ? [
                apiItem(
                  tr("apiRebuildTimelapseManifest", "Пересобрать timelapse manifest"),
                  "POST",
                  `/api/streams/${name}/rebuild-timelapse-manifest`
                )
              ]
            : []),
          apiItem(tr("apiEnableConfig", "Включить в config"), "POST", `/api/streams/${name}/enable`),
          apiItem(tr("apiDisableConfig", "Выключить в config"), "POST", `/api/streams/${name}/disable`),
          apiItem(tr("apiDeleteStream", "Удалить поток"), "DELETE", `/api/streams/${name}`),
          apiItem(tr("apiDeleteStreamWithFiles", "Удалить поток с файлами"), "DELETE", `/api/streams/${name}?purge=true`)
        ]
      }
    ];
  }

  function archiveRange(stream) {
    if (!stream || state.archiveSelectionStream !== stream.name) return null;
    if (!validSelection(state.selectionStart, state.selectionEnd)) return null;
    return {
      from: Math.floor(state.selectionStart),
      to: Math.floor(state.selectionEnd),
      duration: Math.max(1, Math.floor(state.selectionEnd - state.selectionStart))
    };
  }

  function apiItem(label, method, path) {
    const url = absoluteUrl(path);
    return { label, method, url, copyText: url };
  }

  function absoluteUrl(path) {
    return new URL(path, window.location.origin).toString();
  }

  function previewAtUrl(encodedName, unix) {
    const date = new Date(unix * 1000);
    const pad = (value) => String(value).padStart(2, "0");
    return [
      "",
      encodedName,
      date.getUTCFullYear(),
      pad(date.getUTCMonth() + 1),
      pad(date.getUTCDate()),
      pad(date.getUTCHours()),
      pad(date.getUTCMinutes()),
      `${pad(date.getUTCSeconds())}-preview.mp4`
    ].join("/");
  }

  function previewJpegLatestUrl(encodedName) {
    return `/${encodedName}/preview.jpg`;
  }

  function previewJpegAtUrl(encodedName, unix) {
    return `/${encodedName}/${Math.floor(unix)}-preview.jpg`;
  }

  function apiRow(item) {
    const row = document.createElement("div");
    row.className = "api-row";

    const label = document.createElement("div");
    label.className = "api-label";
    label.textContent = item.label;
    row.appendChild(label);

    const method = document.createElement("span");
    method.className = "api-method";
    method.textContent = item.method;
    row.appendChild(method);

    const url = item.method === "GET" ? document.createElement("a") : document.createElement("code");
    url.className = "api-url";
    url.textContent = item.url;
    if (item.method === "GET") {
      url.href = item.url;
      url.target = "_blank";
      url.rel = "noopener";
    }
    row.appendChild(url);

    const button = document.createElement("button");
    button.type = "button";
    button.className = "copy-api";
    button.dataset.copy = item.copyText;
    button.textContent = tr("copy", "Копировать");
    row.appendChild(button);

    return row;
  }

  function renderApiEmpty(message) {
    const empty = document.createElement("div");
    empty.className = "stream-empty";
    empty.textContent = message;
    els.apiLinks.appendChild(empty);
  }

  async function loadLogs() {
    const stream = selectedStream();
    if (!stream || isMultiBitrateStream(stream)) {
      renderLogs(null);
      return;
    }

    const data = await api(`/api/streams/${encodeURIComponent(stream.name)}/logs?limit=300`);
    renderLogs(data.logs || []);
  }

  function renderLogs(logs) {
    state.ffmpegLogs = Array.isArray(logs) ? logs : null;
    renderFfmpegLogRows();
  }

  function renderFfmpegLogRows() {
    const logs = filteredFfmpegLogs();
    els.ffmpegLogs.innerHTML = "";
    if (!state.ffmpegLogs) {
      renderLogEmpty(tr("selectStreamForLogs", "Выберите поток, чтобы увидеть логи потока"));
      return;
    }
    if (state.ffmpegLogs.length === 0) {
      renderLogEmpty(tr("noStreamLogsYet", "Логов пока нет"));
      return;
    }
    if (logs.length === 0) {
      renderLogEmpty(tr("noStreamLogsForSelectedLevels", "Нет логов потока для выбранных уровней"));
      return;
    }

    for (const entry of logs) {
      const row = document.createElement("div");
      row.className = `log-row is-${ffmpegLogLevel(entry)}`;

      const meta = document.createElement("span");
      meta.className = "log-meta";
      meta.textContent = `${formatLogTime(entry.timestamp)} ${ffmpegLogLevel(entry)} ${entry.source || ""}`.trim();
      row.appendChild(meta);

      const message = document.createElement("span");
      message.className = "log-message";
      message.textContent = entry.message || "";
      row.appendChild(message);

      els.ffmpegLogs.appendChild(row);
    }

    els.ffmpegLogs.scrollTop = els.ffmpegLogs.scrollHeight;
  }

  function filteredFfmpegLogs() {
    if (!Array.isArray(state.ffmpegLogs)) return [];
    return state.ffmpegLogs.filter((entry) => state.ffmpegLogLevels.has(ffmpegLogLevel(entry)));
  }

  function ffmpegLogLevel(entry) {
    const level = String((entry && entry.level) || "info").toLowerCase();
    return EVENT_LOG_LEVELS.includes(level) ? level : "info";
  }

  function renderLogEmpty(message) {
    const empty = document.createElement("div");
    empty.className = "stream-empty";
    empty.textContent = message;
    els.ffmpegLogs.appendChild(empty);
  }

  function clearLogs() {
    els.autoRefreshLogs.checked = false;
    state.ffmpegLogs = [];
    els.ffmpegLogs.innerHTML = "";
    renderLogEmpty(tr("logClearedRefreshAgain", "Лог очищен локально. Нажмите Обновить, чтобы загрузить снова."));
  }

  async function copyLogs() {
    await copyLogEntries(filteredFfmpegLogs(), (entry) =>
      [
        formatLogDateTime(entry.timestamp),
        ffmpegLogLevel(entry),
        entry.source || "",
        entry.message || ""
      ]
        .filter(Boolean)
        .join(" ")
    );
  }

  function handleFfmpegLevelFilterChange(event) {
    if (!(event.target instanceof HTMLInputElement)) return;
    const level = event.target.dataset.ffmpegLevelFilter;
    if (!EVENT_LOG_LEVELS.includes(level)) return;

    if (event.target.checked) {
      state.ffmpegLogLevels.add(level);
    } else {
      state.ffmpegLogLevels.delete(level);
    }

    renderFfmpegLogRows();
  }

  async function loadEvents() {
    if (state.eventsLoading) return;
    state.eventsLoading = true;

    try {
      const data = await api("/api/logs?limit=500");
      renderEvents(data.logs || []);
    } finally {
      state.eventsLoading = false;
    }
  }

  function renderEvents(logs) {
    state.eventLogs = Array.isArray(logs) ? logs : [];
    renderEventRows();
  }

  function renderEventRows() {
    const logs = filteredEventLogs();
    els.eventLogs.innerHTML = "";

    if (state.eventLogs.length === 0) {
      renderEventLogEmpty(tr("noSesameDvrEventsYet", "Событий Sesame DVR пока нет"));
      return;
    }

    if (logs.length === 0) {
      renderEventLogEmpty(tr("noEventsForSelectedFilters", "Нет событий для выбранных фильтров"));
      return;
    }

    for (const entry of logs) {
      const row = document.createElement("div");
      row.className = `log-row is-${eventLevel(entry)}`;
      const onvifContext = eventOnvifContext(entry);

      const meta = document.createElement("span");
      meta.className = "log-meta";
      const metaText = [
        formatLogTime(entry.timestamp),
        eventLevel(entry),
        entry.source || ""
      ]
        .filter(Boolean)
        .join(" ");

      if (onvifContext) {
        const metaPrefix = document.createElement("span");
        metaPrefix.className = "log-meta-text";
        metaPrefix.textContent = metaText;
        meta.appendChild(metaPrefix);
        meta.appendChild(eventOnvifLink(onvifContext));
      } else {
        meta.textContent = metaText;
      }

      meta.title = [
        metaText,
        entry.camera || "",
        onvifContext ? onvifContext.title : ""
      ].filter(Boolean).join(" ");
      row.appendChild(meta);

      const message = document.createElement("span");
      message.className = "log-message";
      message.textContent = eventMessageText(entry, { includeContext: false });
      row.appendChild(message);

      els.eventLogs.appendChild(row);
    }

    els.eventLogs.scrollTop = els.eventLogs.scrollHeight;
  }

  function filteredEventLogs() {
    return state.eventLogs.filter(
      (entry) =>
        state.eventLogLevels.has(eventLevel(entry)) &&
        state.eventLogSources.has(eventSourceBucket(entry))
    );
  }

  function eventLevel(entry) {
    const level = String((entry && entry.level) || "info").toLowerCase();
    return EVENT_LOG_LEVELS.includes(level) ? level : "info";
  }

  function eventSourceBucket(entry) {
    if (eventIsFallbackEntry(entry)) return "fallback";

    const source = String((entry && entry.source) || "").toLowerCase();
    const message = String((entry && entry.message) || "").toLowerCase();
    if (source.startsWith("onvif") || message.includes("onvif")) return "onvif";
    return "dvr";
  }

  function eventIsFallbackEntry(entry) {
    const source = String((entry && entry.source) || "").toLowerCase();
    const event = String((entry && entry.event) || "").toLowerCase();
    const message = String((entry && entry.message) || "").toLowerCase();

    return source.includes("fallback") || event.includes("fallback") || message.includes("fallback");
  }

  function eventMessageText(entry, options = {}) {
    const message = entry.message || "";
    const camera = entry.camera || "";
    const onvifContext = eventOnvifContext(entry);
    const contextLabel = camera || (onvifContext ? onvifContext.label : "");

    if (options.includeContext === false || !contextLabel || message.includes(contextLabel)) {
      return message;
    }

    return `[${contextLabel}] ${message}`;
  }

  function eventOnvifContext(entry) {
    if (!entry || eventSourceBucket(entry) !== "onvif") return null;

    const sourceStreams = Array.isArray(entry.sourceStreams)
      ? entry.sourceStreams.filter(Boolean)
      : [];
    const id = firstNonEmpty(entry.onvifDeviceId, entry.deviceId, entry.id);
    const host = firstNonEmpty(entry.host);
    const port = firstNonEmpty(entry.port);
    const path = firstNonEmpty(entry.path);
    const endpoint = firstNonEmpty(entry.eventsXaddr, entry.endpoint) || onvifEndpointFromParts(host, port, path);
    const label = firstNonEmpty(entry.deviceName, entry.name, sourceStreams[0], host, id);

    if (!id && !host && !label) return null;

    return {
      id,
      host,
      label: label || tr("onvifCamera", "ONVIF камера"),
      title: endpoint || host || id || label
    };
  }

  function eventOnvifLink(context) {
    const link = document.createElement("a");
    link.href = "#onvif";
    link.className = "log-onvif-link";
    link.textContent = context.label;
    link.title = tr("openOnvifDeviceNamed", "Открыть ONVIF устройство {name}", { name: context.title || context.label });
    if (context.id) link.dataset.eventOnvifDevice = context.id;
    if (context.host) link.dataset.eventOnvifHost = context.host;
    if (context.label) link.dataset.eventOnvifLabel = context.label;
    return link;
  }

  function onvifEndpointFromParts(host, port, path) {
    if (!host) return "";
    return `${host}:${port || 80}${path || ""}`;
  }

  function firstNonEmpty(...values) {
    for (const value of values) {
      if (value === null || value === undefined) continue;
      const text = String(value).trim();
      if (text) return text;
    }
    return "";
  }

  function handleEventLogsClick(event) {
    if (!(event.target instanceof Element)) return;
    const link = event.target.closest("[data-event-onvif-device], [data-event-onvif-host]");
    if (!link) return;

    event.preventDefault();
    guarded(() => openOnvifDeviceFromLog({
      id: link.dataset.eventOnvifDevice || "",
      host: link.dataset.eventOnvifHost || "",
      label: link.dataset.eventOnvifLabel || ""
    }));
  }

  function clearEvents() {
    els.autoRefreshEvents.checked = false;
    state.eventLogs = [];
    els.eventLogs.innerHTML = "";
    renderEventLogEmpty(tr("logClearedRefreshAgain", "Лог очищен локально. Нажмите Обновить, чтобы загрузить снова."));
  }

  async function copyEvents() {
    await copyLogEntries(filteredEventLogs(), (entry) =>
      [
        formatLogDateTime(entry.timestamp),
        eventLevel(entry),
        entry.source || "",
        eventMessageText(entry)
      ]
        .filter(Boolean)
        .join(" ")
    );
  }

  function handleEventLevelFilterChange(event) {
    if (!(event.target instanceof HTMLInputElement)) return;
    const level = event.target.dataset.eventLevelFilter;
    if (!EVENT_LOG_LEVELS.includes(level)) return;

    if (event.target.checked) {
      state.eventLogLevels.add(level);
    } else {
      state.eventLogLevels.delete(level);
    }

    renderEventRows();
  }

  function handleEventSourceFilterChange(event) {
    if (!(event.target instanceof HTMLInputElement)) return;
    const source = event.target.dataset.eventSourceFilter;
    if (!EVENT_LOG_SOURCES.includes(source)) return;

    if (event.target.checked) {
      state.eventLogSources.add(source);
    } else {
      state.eventLogSources.delete(source);
    }

    renderEventRows();
  }

  async function copyLogEntries(entries, formatEntry) {
    if (!Array.isArray(entries) || entries.length === 0) throw new Error(tr("noLogsToCopy", "Нет логов для копирования"));
    await copyToClipboard(entries.map(formatEntry).join("\n"));
  }

  function renderEventLogEmpty(message) {
    const empty = document.createElement("div");
    empty.className = "stream-empty";
    empty.textContent = message;
    els.eventLogs.appendChild(empty);
  }

  async function loadFfprobe() {
    const stream = selectedStream();
    if (!stream || isMultiBitrateStream(stream)) {
      renderFfprobe(null);
      return;
    }

    const selectedName = stream.name;
    const data = await api(`/api/streams/${encodeURIComponent(selectedName)}/ffprobe`);
    if (state.selectedName !== selectedName) return;
    renderFfprobe(data.ffprobe || null);
  }

  async function refreshFfprobe() {
    const stream = selectedStream();
    if (!stream || isMultiBitrateStream(stream)) {
      renderFfprobe(null);
      return;
    }

    const selectedName = stream.name;
    const previousTimestamp = stream.ffprobeSummary ? stream.ffprobeSummary.timestamp : null;
    window.clearTimeout(state.ffprobeRefreshTimer);
    els.refreshFfprobe.disabled = true;
    renderFfprobeEmpty(tr("ffprobeStarted", "Ffprobe запущен..."));

    try {
      await api(`/api/streams/${encodeURIComponent(selectedName)}/ffprobe`, { method: "POST" });
      const info = await waitForFfprobeResult(selectedName, previousTimestamp);
      if (state.selectedName === selectedName) renderFfprobe(info || null);
      await loadStreams(true, { forceRender: true, refreshRanges: false });
    } finally {
      els.refreshFfprobe.disabled = false;
    }
  }

  async function waitForFfprobeResult(name, previousTimestamp) {
    let latest = null;
    for (let attempt = 0; attempt < 36; attempt += 1) {
      await delay(attempt === 0 ? 1200 : 2000);
      if (state.selectedName !== name) return latest;
      const data = await api(`/api/streams/${encodeURIComponent(name)}/ffprobe`);
      latest = data.ffprobe || null;
      if (latest && (!previousTimestamp || latest.timestamp !== previousTimestamp)) return latest;
    }
    return latest;
  }

  function delay(ms) {
    return new Promise((resolve) => {
      state.ffprobeRefreshTimer = window.setTimeout(() => {
        state.ffprobeRefreshTimer = null;
        resolve();
      }, ms);
    });
  }

  function renderFfprobe(info) {
    els.ffprobeInfo.innerHTML = "";
    if (!info) {
      renderFfprobeEmpty(tr("ffprobeNotStarted", "Ffprobe ещё не запускался для выбранного потока"));
      return;
    }

    const summary = document.createElement("div");
    summary.className = "ffprobe-summary";
    const format = info.format || {};
    [
      [tr("status", "Статус"), info.status || "-"],
      [tr("time", "Время"), info.timestamp ? new Date(info.timestamp).toLocaleString(currentLocale()) : "-"],
      [tr("source", "Source"), info.source || "-"],
      [tr("format", "Format"), format.format_name || "-"],
      [tr("duration", "Длительность"), formatProbeDuration(format.duration)],
      [tr("bitrate", "Bitrate"), formatProbeBitrate(format.bit_rate)]
    ].forEach(([label, value]) => summary.appendChild(ffprobeMetric(label, value)));
    els.ffprobeInfo.appendChild(summary);

    if (info.status === "error") {
      const error = document.createElement("div");
      error.className = "ffprobe-error";
      error.textContent = info.error || "ffprobe failed";
      els.ffprobeInfo.appendChild(error);
      if (info.output) els.ffprobeInfo.appendChild(ffprobePre(info.output));
    }

    const streams = Array.isArray(info.streams) ? info.streams : [];
    if (streams.length > 0) {
      els.ffprobeInfo.appendChild(ffprobeStreamsTable(streams));
    } else if (info.status !== "error") {
      renderFfprobeEmpty(tr("ffprobeNoStreamEntries", "Ffprobe не вернул stream entries"));
    }

    els.ffprobeInfo.appendChild(ffprobePre(JSON.stringify(info, null, 2), "ffprobe-json"));
  }

  function ffprobeMetric(label, value) {
    const item = document.createElement("div");
    item.className = "ffprobe-metric";

    const metricValue = document.createElement("span");
    metricValue.className = "ffprobe-metric-value";
    metricValue.textContent = value == null || value === "" ? "-" : String(value);
    item.appendChild(metricValue);

    const metricLabel = document.createElement("span");
    metricLabel.className = "ffprobe-metric-label";
    metricLabel.textContent = label;
    item.appendChild(metricLabel);

    return item;
  }

  function ffprobeStreamsTable(streams) {
    const table = document.createElement("table");
    table.className = "ffprobe-streams";

    const thead = document.createElement("thead");
    const headRow = document.createElement("tr");
    [
      "#",
      tr("type", "Тип"),
      tr("codec", "Codec"),
      tr("profile", "Profile"),
      tr("parameters", "Параметры"),
      "FPS",
      tr("bitrate", "Bitrate")
    ].forEach((label) => {
      const th = document.createElement("th");
      th.textContent = label;
      headRow.appendChild(th);
    });
    thead.appendChild(headRow);
    table.appendChild(thead);

    const tbody = document.createElement("tbody");
    for (const stream of streams) {
      const row = document.createElement("tr");
      [
        stream.index,
        stream.codec_type,
        stream.codec_name,
        stream.profile,
        ffprobeStreamParams(stream),
        stream.avg_frame_rate && stream.avg_frame_rate !== "0/0" ? stream.avg_frame_rate : "",
        formatProbeBitrate(stream.bit_rate)
      ].forEach((value) => {
        const cell = document.createElement("td");
        cell.textContent = value == null || value === "" ? "-" : String(value);
        row.appendChild(cell);
      });
      tbody.appendChild(row);
    }
    table.appendChild(tbody);
    return table;
  }

  function ffprobeStreamParams(stream) {
    if (stream.codec_type === "video") {
      return [resolutionText(stream), stream.pix_fmt].filter(Boolean).join(" ");
    }
    if (stream.codec_type === "audio") {
      return [stream.sample_rate ? `${stream.sample_rate} Hz` : "", stream.channels ? `${stream.channels} ch` : ""]
        .filter(Boolean)
        .join(" ");
    }
    return stream.codec_tag_string || "";
  }

  function ffprobePre(value, className = "") {
    const pre = document.createElement("pre");
    pre.className = `ffprobe-pre${className ? ` ${className}` : ""}`;
    pre.textContent = value || "";
    return pre;
  }

  function renderFfprobeEmpty(message) {
    const empty = document.createElement("div");
    empty.className = "stream-empty";
    empty.textContent = message;
    els.ffprobeInfo.appendChild(empty);
  }

  async function loadSessions(options = {}) {
    if (state.sessionsLoading) {
      state.pendingSessionsRefresh = {
        forceRender: Boolean(options.forceRender || (state.pendingSessionsRefresh && state.pendingSessionsRefresh.forceRender))
      };
      return;
    }

    state.sessionsLoading = true;
    try {
      const data = await api("/api/sessions");
      const signature = JSON.stringify(data || {});
      const changed = signature !== state.sessionsSignature;
      state.sessions = data || {};
      state.sessionsSignature = signature;
      if (changed || options.forceRender) {
        renderSessions();
        renderLicenseStatus();
      }
    } finally {
      state.sessionsLoading = false;
      const pending = state.pendingSessionsRefresh;
      state.pendingSessionsRefresh = null;
      if (pending) {
        window.setTimeout(() => guarded(() => loadSessions(pending)), 0);
      }
    }
  }

  function renderSessions() {
    const sessions = state.sessions || {};
    const webrtc = sessions.webrtc || {};
    const hls = sessions.hls || {};
    const webrtcRows = Array.isArray(webrtc.sessions) ? webrtc.sessions : [];
    const hlsRows = Array.isArray(hls.sessions) ? hls.sessions : [];
    const clientRows = aggregateClientSessionRows(webrtcRows, hlsRows);

    els.clientUserCount.textContent = String(clientRows.length);
    els.webrtcSessionCount.textContent = String(webrtcRows.length);
    els.hlsSessionCount.textContent = String(hlsRows.length);
    els.clientUsers.innerHTML = "";
    els.webrtcSessions.innerHTML = "";
    els.hlsSessions.innerHTML = "";

    renderClientUserTable(els.clientUsers, clientRows);
    renderSessionTable(els.webrtcSessions, webrtcRows, "webrtc");
    renderSessionTable(els.hlsSessions, hlsRows, "hls");
  }

  async function loadAgents(options = {}) {
    if (state.agentsLoading) return;
    state.agentsLoading = true;
    try {
      const data = await api("/api/agents");
      state.agents = Array.isArray(data.agents) ? data.agents : [];
      if (!agentFormHasLocalDraft()) {
        if (!state.selectedAgentId && state.agents.length > 0) {
          state.selectedAgentId = state.agents[0].id;
        }
        if (state.selectedAgentId && !state.agents.some((agent) => agent.id === state.selectedAgentId)) {
          state.selectedAgentId = state.agents[0] ? state.agents[0].id : null;
        }
        if (state.selectedAgentId) {
          await loadAgentDetail(state.selectedAgentId, { renderList: false });
        }
      }
      renderAgents();
    } catch (error) {
      if (els.agentList) {
        els.agentList.innerHTML = "";
        renderAgentEmpty(els.agentList, error.message || String(error));
      }
      if (!agentFormHasLocalDraft()) renderAgentDetail(null);
    } finally {
      state.agentsLoading = false;
    }
    if (options.forceRender) renderAgents();
  }

  async function loadAgentDetail(agentId, options = {}) {
    if (!agentId) {
      state.agentOnvifEventsByCamera = {};
      state.agentCameraConfigEditingId = null;
      state.agentCameraConfigFormDirty = false;
      state.agentSettingsFormDirty = false;
      clearAgentOnvifDiscovery();
      renderAgentDetail(null);
      return;
    }

    if (state.agentOnvifDiscoveryAgentId && state.agentOnvifDiscoveryAgentId !== agentId) {
      clearAgentOnvifDiscovery();
    }

    const [agentData, camerasData, commandsData, logsData] = await Promise.all([
      api(`/api/agents/${encodeURIComponent(agentId)}`),
      api(`/api/agents/${encodeURIComponent(agentId)}/cameras`),
      api(`/api/agents/${encodeURIComponent(agentId)}/commands`),
      api(`/api/agents/${encodeURIComponent(agentId)}/logs`)
    ]);
    const agent = agentData.agent || agentById(agentId);
    state.agentCameras = Array.isArray(camerasData.cameras) ? camerasData.cameras : [];
    state.agentOnvifEventsByCamera = await loadAgentOnvifEventSummaries(agentId, state.agentCameras);
    state.agentCommands = Array.isArray(commandsData.commands) ? commandsData.commands : [];
    state.agentLogs = Array.isArray(logsData.logs) ? logsData.logs : [];
    syncAgentOnvifDiscoveryFromCommands(agentId);
    upsertAgent(agent);
    markAgentFormClean();
    if (!state.agentCameraConfigFormDirty && !state.agentCameras.some((camera) => camera.agentCameraId === state.agentCameraConfigEditingId)) {
      state.agentCameraConfigEditingId = null;
    }
    renderAgentDetail(agent);
    if (options.renderList !== false) renderAgents();
  }

  async function loadAgentOnvifEventSummaries(agentId, cameras) {
    const selected = (Array.isArray(cameras) ? cameras : [])
      .filter((camera) => camera && camera.agentCameraId)
      .slice(0, 8);
    if (!agentId || selected.length === 0) return {};

    const pairs = await Promise.all(selected.map(async (camera) => {
      try {
        const query = new URLSearchParams({ events: "true", pageSize: "5" });
        const data = await api(`/api/agents/${encodeURIComponent(agentId)}/cameras/${encodeURIComponent(camera.agentCameraId)}/onvif/events?${query.toString()}`);
        return [camera.agentCameraId, {
          total: data.total || 0,
          events: Array.isArray(data.events) ? data.events : []
        }];
      } catch (_error) {
        return [camera.agentCameraId, null];
      }
    }));

    return Object.fromEntries(pairs.filter(([, value]) => value));
  }

  function upsertAgent(agent) {
    if (!agent || !agent.id) return;
    const index = state.agents.findIndex((item) => item.id === agent.id);
    if (index >= 0) state.agents.splice(index, 1, agent);
    else state.agents.unshift(agent);
  }

  function clearAgentOnvifDiscovery() {
    state.agentOnvifDiscoveryAgentId = null;
    state.agentOnvifDiscoveryCandidates = [];
    state.agentOnvifDiscoveryScannedAt = null;
  }

  function agentById(id) {
    return state.agents.find((agent) => agent.id === id) || null;
  }

  function renderAgents() {
    if (!els.agentList) return;
    els.agentList.innerHTML = "";
    if (state.agents.length === 0) {
      renderAgentEmpty(els.agentList, tr("noAgents", "Агентов нет"));
      if (!agentFormHasLocalDraft()) renderAgentDetail(null);
      return;
    }

    const fragment = document.createDocumentFragment();
    for (const agent of state.agents) {
      const item = document.createElement("button");
      item.type = "button";
      item.className = `agent-list-item${agent.id === state.selectedAgentId ? " is-active" : ""}`;
      item.dataset.agentId = agent.id;
      item.innerHTML = `
        <span>
          <strong></strong>
          <small></small>
        </span>
        <span class="pill"></span>
      `;
      item.querySelector("strong").textContent = agent.name || agent.id;
      item.querySelector("small").textContent = agentListMeta(agent);
      const pill = item.querySelector(".pill");
      pill.textContent = agent.status || "unknown";
      if (agent.status === "online") pill.classList.add("is-good");
      else if (agent.enabled === false) pill.classList.add("is-bad");
      fragment.appendChild(item);
    }
    els.agentList.appendChild(fragment);
  }

  function agentFormHasLocalDraft() {
    return Boolean(state.agentCreatingNew || state.agentFormDirty);
  }

  function markAgentFormClean() {
    state.agentCreatingNew = false;
    state.agentFormDirty = false;
  }

  function renderAgentDetail(agent, options = {}) {
    if (!els.agentTitle) return;
    const selected = agent || agentById(state.selectedAgentId);
    const hasAgent = Boolean(selected);
    const creatingNew = state.agentCreatingNew && !hasAgent;
    els.agentTitle.textContent = selected
      ? selected.name || selected.id
      : creatingNew
        ? tr("newAgent", "Новый агент")
        : "-";
    els.agentMeta.textContent = selected
      ? agentDetailMeta(selected)
      : creatingNew
        ? tr("fillAgentForm", "Заполните параметры агента")
        : tr("selectAgent", "Выберите агента");
    els.agentStatus.textContent = selected ? selected.status || "unknown" : "-";
    els.agentStatus.className = `pill ${selected && selected.status === "online" ? "is-good" : selected && selected.enabled === false ? "is-bad" : ""}`;
    const shouldPopulateForm = Boolean(options.resetForm || hasAgent || !state.agentFormDirty);
    els.agentId.disabled = hasAgent;
    if (shouldPopulateForm) {
      els.agentId.value = selected ? selected.id : "";
      els.agentName.value = selected ? selected.name || "" : "";
      els.agentPassword.value = "";
      els.agentCapabilities.value = selected && Array.isArray(selected.capabilities)
        ? selected.capabilities.join(", ")
        : "";
      els.agentEnabled.checked = selected ? selected.enabled !== false : true;
    }
    const licenseError = licenseFeatureError("edge_agent");
    const agentMissingError = hasAgent ? "" : tr("agentNotSelected", "Агент не выбран");
    const configActionError = licenseError || agentMissingError;
    els.setAgentPassword.disabled = Boolean(configActionError);
    els.setAgentPassword.title = configActionError;
    if (els.rotateAgentSecret) {
      els.rotateAgentSecret.disabled = Boolean(configActionError) || !selected.enrolled;
      els.rotateAgentSecret.title =
        configActionError || (!selected.enrolled ? tr("agentNotEnrolled", "not enrolled") : "");
    }
    els.revokeAgent.disabled = Boolean(configActionError) || !selected.enrolled;
    els.revokeAgent.title =
      configActionError || (!selected.enrolled ? tr("agentNotEnrolled", "not enrolled") : "");
    if (els.deleteAgent) {
      els.deleteAgent.disabled = Boolean(configActionError);
      els.deleteAgent.title = configActionError;
    }
    const scanError = licenseError || agentCapabilityError(selected, agentCommandCapabilities("scan_onvif"));
    els.scanAgentCameras.disabled = Boolean(scanError);
    els.scanAgentCameras.title = scanError;
    const diagnosticsError =
      licenseError || agentCapabilityError(selected, agentCommandCapabilities("collect_diagnostics"));
    els.collectAgentDiagnostics.disabled = Boolean(diagnosticsError);
    els.collectAgentDiagnostics.title = diagnosticsError;
    els.refreshAgentDetail.disabled = !hasAgent;
    if (els.agentCameraActionButtons) {
      els.agentCameraActionButtons.forEach((button) => {
        const command = button.dataset.agentCameraAction;
        const error = licenseError || agentCapabilityError(selected, agentCommandCapabilities(command));
        button.disabled = Boolean(error);
        button.title = error;
      });
    }
    const remoteConfigError =
      licenseError || agentCapabilityError(selected, agentCommandCapabilities("update_agent_config"));
    if (els.saveAgentRemoteSettings) {
      els.saveAgentRemoteSettings.disabled = Boolean(remoteConfigError);
      els.saveAgentRemoteSettings.title = remoteConfigError;
    }
    if (els.newAgentCameraConfig) {
      els.newAgentCameraConfig.disabled = Boolean(remoteConfigError);
      els.newAgentCameraConfig.title = remoteConfigError;
    }
    if (els.saveAgentCameraConfig) {
      els.saveAgentCameraConfig.disabled = Boolean(remoteConfigError);
      els.saveAgentCameraConfig.title = remoteConfigError;
    }
    if (els.deleteAgentCameraConfig) {
      els.deleteAgentCameraConfig.disabled = Boolean(remoteConfigError) || !state.agentCameraConfigEditingId;
      els.deleteAgentCameraConfig.title =
        remoteConfigError || (!state.agentCameraConfigEditingId ? tr("agentCameraNotSelected", "Камера не выбрана") : "");
    }
    setSystemOperationMessage(els.agentOperationResult, "license", licenseError);
    renderAgentEnrollment(selected);
    renderAgentRemoteSettings(selected);
    renderAgentCameraConfigForm(selected);
    renderAgentNetwork(selected);
    renderAgentDiagnostics(selected);
    renderAgentOnvifDiscovery(selected);
    renderAgentCameras(selected);
    renderAgentOnvifStatus(selected);
    renderAgentCommands();
    renderAgentLogs();
  }

  function agentListMeta(agent) {
    return [
      agent.id,
      agent.version,
      agent.uptimeSeconds != null ? `${tr("uptime", "uptime")} ${formatDurationSeconds(agent.uptimeSeconds)}` : "",
      agent.cameraCount != null ? `${agent.cameraCount} ${tr("camerasShort", "cameras")}` : "",
      agent.lastSeenAt ? formatIsoDateTime(agent.lastSeenAt) : ""
    ].filter(Boolean).join(" · ");
  }

  function agentDetailMeta(agent) {
    const runtime = agent.runtime || {};
    const activeMedia = agent.activeMediaSessions ?? runtime.activeMediaSessions;
    const activeOnvif = agent.activeOnvifCollectors ?? runtime.activeOnvifCollectors;
    const lastCommand = agent.lastCommand || runtime.lastCommand || null;
    return [
      agent.id,
      agent.enrolled ? tr("agentEnrolled", "enrolled") : tr("agentNotEnrolled", "not enrolled"),
      agent.uptimeSeconds != null ? `${tr("uptime", "uptime")} ${formatDurationSeconds(agent.uptimeSeconds)}` : "",
      agent.cameraCount != null ? `${tr("camerasShort", "cameras")} ${agent.cameraCount}` : "",
      activeMedia != null ? `${tr("media", "media")} ${activeMedia}` : "",
      activeOnvif != null ? `ONVIF ${activeOnvif}` : "",
      lastCommand && lastCommand.status ? `${tr("lastCommand", "last command")} ${lastCommand.command || "-"}: ${lastCommand.status}` : "",
      agent.lastLogLevel ? `${tr("lastLog", "last log")} ${agent.lastLogLevel}` : "",
      agent.lastSeenAt ? `${tr("lastSeen", "Last seen")} ${formatIsoDateTime(agent.lastSeenAt)}` : ""
    ].filter(Boolean).join(" · ");
  }

  function renderAgentEnrollment(agent) {
    if (!els.agentEnrollment) return;
    if (!agent) {
      els.agentEnrollment.value = "";
      els.copyAgentEnrollment.disabled = true;
      return;
    }
    const serverUrl = window.location.origin;
    els.agentEnrollment.value =
      `sesame-dvr-edge-agent enroll --server ${serverUrl} --agent-id ${agent.id} --password '<enrollment-password>'`;
    els.copyAgentEnrollment.disabled = false;
  }

  function renderAgentRemoteSettings(agent, options = {}) {
    if (!els.agentRemoteAgentName) return;
    const config = agent && agent.runtime && agent.runtime.config ? agent.runtime.config : {};
    const shouldPopulate = options.reset || !state.agentSettingsFormDirty;
    const disabled = !agent || Boolean(agentCapabilityError(agent, agentCommandCapabilities("update_agent_config")));
    const fields = [
      els.agentRemoteAgentName,
      els.agentRemoteListen,
      els.agentRemoteServerUrl,
      els.agentRemoteControlUrl,
      els.agentRemoteMediaRunner,
      els.agentRemoteFfmpegPath,
      els.agentRemoteSnapshotFfmpegPath,
      els.agentRemoteMaxMedia,
      els.agentRemoteNoProgressTimeout,
      els.agentRemoteSettingsReason
    ].filter(Boolean);
    fields.forEach((field) => {
      field.disabled = disabled;
    });
    if (els.saveAgentRemoteSettings) els.saveAgentRemoteSettings.disabled = disabled;
    if (!shouldPopulate) return;
    els.agentRemoteAgentName.value = config.agentName || "";
    els.agentRemoteListen.value = config.listen || "";
    els.agentRemoteServerUrl.value = config.serverUrl || "";
    els.agentRemoteControlUrl.value = config.controlUrl || "";
    els.agentRemoteMediaRunner.value = config.mediaRunner || "";
    els.agentRemoteFfmpegPath.value = config.ffmpegPath || "";
    els.agentRemoteSnapshotFfmpegPath.value = config.snapshotFfmpegPath || "";
    els.agentRemoteMaxMedia.value = config.maxConcurrentMedia != null ? String(config.maxConcurrentMedia) : "";
    els.agentRemoteNoProgressTimeout.value =
      config.mediaNoProgressTimeoutSec != null ? String(config.mediaNoProgressTimeoutSec) : "";
    els.agentRemoteSettingsReason.value = "";
  }

  function renderAgentCameraConfigForm(agent, options = {}) {
    if (!els.agentCameraConfigForm) return;
    const camera = state.agentCameras.find((item) => item.agentCameraId === state.agentCameraConfigEditingId) || null;
    const cameraConfig = agentRuntimeCamera(agent, state.agentCameraConfigEditingId) || camera;
    const editing = Boolean(camera);
    if (!editing && state.agentCameraConfigEditingId && !state.agentCameraConfigFormDirty) {
      state.agentCameraConfigEditingId = null;
    }
    const disabled = !agent || Boolean(agentCapabilityError(agent, agentCommandCapabilities("update_camera_config")));
    const shouldPopulate = options.reset || !state.agentCameraConfigFormDirty;
    els.agentCameraConfigTitle.textContent = editing
      ? tr("editAgentCamera", "Конфигурация камеры агента")
      : tr("newAgentCamera", "Новая камера агента");
    const fields = [
      els.agentCameraConfigId,
      els.agentCameraConfigName,
      els.agentCameraConfigRtspUrl,
      els.agentCameraConfigRtspTransport,
      els.agentCameraConfigRewriteFps,
      els.agentCameraConfigSnapshotUrl,
      els.agentCameraConfigOnvifHost,
      els.agentCameraConfigOnvifPort,
      els.agentCameraConfigOnvifPath,
      els.agentCameraConfigOnvifUsername,
      els.agentCameraConfigOnvifPassword,
      els.agentCameraConfigReason,
      els.agentCameraConfigEnabled,
      els.agentCameraConfigForwarding,
      els.agentCameraConfigOnvifEnabled
    ].filter(Boolean);
    fields.forEach((field) => {
      field.disabled = disabled;
    });
    els.agentCameraConfigId.disabled = disabled || editing;
    if (els.saveAgentCameraConfig) els.saveAgentCameraConfig.disabled = disabled;
    if (els.deleteAgentCameraConfig) els.deleteAgentCameraConfig.disabled = disabled || !editing;
    if (!shouldPopulate) return;
    const onvif = cameraConfig && cameraConfig.onvif && typeof cameraConfig.onvif === "object" ? cameraConfig.onvif : {};
    els.agentCameraConfigId.value = cameraConfig ? cameraConfig.agentCameraId || cameraConfig.id || "" : "";
    els.agentCameraConfigName.value = cameraConfig ? cameraConfig.name || "" : "";
    els.agentCameraConfigRtspUrl.value = "";
    els.agentCameraConfigRtspUrl.placeholder =
      cameraConfig && cameraConfig.rtspUrlRedacted
        ? `${cameraConfig.rtspUrlRedacted} (${tr("leaveBlankToKeep", "оставьте пустым, чтобы сохранить")})`
        : tr("rtspUrlRequiredForNewCamera", "rtsp://... для новой камеры");
    els.agentCameraConfigRtspTransport.value = cameraConfig && cameraConfig.rtspTransport === "udp" ? "udp" : "tcp";
    els.agentCameraConfigRewriteFps.value =
      cameraConfig && cameraConfig.rtmpTimestampRewriteFps ? String(cameraConfig.rtmpTimestampRewriteFps) : "";
    els.agentCameraConfigSnapshotUrl.value = "";
    els.agentCameraConfigSnapshotUrl.placeholder =
      cameraConfig && cameraConfig.snapshotUrlRedacted
        ? `${cameraConfig.snapshotUrlRedacted} (${tr("leaveBlankToKeep", "оставьте пустым, чтобы сохранить")})`
        : "";
    els.agentCameraConfigOnvifHost.value = onvif.host || "";
    els.agentCameraConfigOnvifPort.value = onvif.port != null ? String(onvif.port) : "80";
    els.agentCameraConfigOnvifPath.value = onvif.path || "/onvif/device_service";
    els.agentCameraConfigOnvifUsername.value = onvif.username || "";
    els.agentCameraConfigOnvifPassword.value = "";
    els.agentCameraConfigReason.value = "";
    els.agentCameraConfigEnabled.checked = cameraConfig ? cameraConfig.enabled !== false : true;
    els.agentCameraConfigForwarding.checked = cameraConfig ? cameraConfig.forwardingEnabled !== false : true;
    els.agentCameraConfigOnvifEnabled.checked = Boolean(onvif.enabled);
  }

  function agentRuntimeCamera(agent, agentCameraId) {
    const cameras =
      agent &&
      agent.runtime &&
      agent.runtime.config &&
      Array.isArray(agent.runtime.config.cameras)
        ? agent.runtime.config.cameras
        : [];
    if (!agentCameraId) return null;
    return cameras.find((camera) => camera && (camera.agentCameraId === agentCameraId || camera.id === agentCameraId)) || null;
  }

  function renderAgentDiagnostics(agent) {
    if (!els.agentDiagnosticsSection || !els.agentDiagnosticsResult) return;
    const selected = agent || agentById(state.selectedAgentId);
    const command = selected ? latestAgentCommand("collect_diagnostics") : null;
    if (!selected || !command) {
      els.agentDiagnosticsSection.hidden = true;
      els.agentDiagnosticsResult.textContent = "";
      if (els.agentDiagnosticsStatus) {
        els.agentDiagnosticsStatus.textContent = "-";
        els.agentDiagnosticsStatus.className = "pill";
      }
      return;
    }

    const status = command.status || command.state || "queued";
    els.agentDiagnosticsSection.hidden = false;
    if (els.agentDiagnosticsStatus) {
      els.agentDiagnosticsStatus.textContent = status;
      els.agentDiagnosticsStatus.className = `pill ${status === "completed" ? "is-good" : status === "failed" || status === "timed_out" ? "is-bad" : ""}`;
    }

    if (status !== "completed" && status !== "failed" && status !== "timed_out") {
      els.agentDiagnosticsResult.textContent = [
        tr("agentDiagnosticsPending", "Диагностика отправлена агенту. Результат появится после ответа агента."),
        command.commandId ? `commandId=${command.commandId}` : "",
        command.issuedAt ? `${tr("issuedAt", "отправлено")} ${formatIsoDateTime(command.issuedAt)}` : "",
        command.expiresAt ? `${tr("expiresAt", "истекает")} ${formatIsoDateTime(command.expiresAt)}` : ""
      ].filter(Boolean).join("\n");
      return;
    }

    const result = agentCommandResultPayload(command);
    els.agentDiagnosticsResult.textContent = JSON.stringify(result || command, null, 2);
  }

  function latestAgentCommand(commandName) {
    const commands = Array.isArray(state.agentCommands) ? state.agentCommands : [];
    return commands
      .filter((command) => agentCommandName(command) === commandName)
      .sort((a, b) => String(agentCommandTimestamp(b) || "").localeCompare(String(agentCommandTimestamp(a) || "")))[0] || null;
  }

  function agentCommandName(command) {
    return command && (command.command || command.type || command.name);
  }

  function agentCommandResultPayload(command) {
    const result = command && command.result;
    if (!result || typeof result !== "object") return result;
    const nested = result.result || result.diagnostics || result.payload;
    return nested && typeof nested === "object" ? nested : result;
  }

  function renderAgentOnvifDiscovery(agent) {
    if (!els.agentOnvifDiscoverySection || !els.agentOnvifDiscovery) return;
    const selected = agent || agentById(state.selectedAgentId);
    const hasResult =
      selected &&
      state.agentOnvifDiscoveryAgentId === selected.id &&
      state.agentOnvifDiscoveryScannedAt;
    if (!selected || !hasResult) {
      els.agentOnvifDiscoverySection.hidden = true;
      els.agentOnvifDiscovery.innerHTML = "";
      if (els.agentOnvifDiscoveryCount) els.agentOnvifDiscoveryCount.textContent = "0";
      return;
    }

    const candidates = Array.isArray(state.agentOnvifDiscoveryCandidates)
      ? state.agentOnvifDiscoveryCandidates
      : [];
    els.agentOnvifDiscoverySection.hidden = false;
    if (els.agentOnvifDiscoveryCount) {
      els.agentOnvifDiscoveryCount.textContent = tr("agentOnvifDiscoveryCount", "{count} найдено", {
        count: candidates.length
      });
    }
    els.agentOnvifDiscovery.innerHTML = "";

    if (candidates.length === 0) {
      renderAgentEmpty(els.agentOnvifDiscovery, tr("noAgentOnvifDiscovery", "ONVIF устройства пока не найдены"));
      return;
    }

    const actionError =
      licenseFeatureError("edge_agent") || agentCapabilityError(selected, agentCommandCapabilities("update_camera_config"));
    candidates.forEach((candidate, index) => {
      const endpoint = agentOnvifCandidateEndpoint(candidate);
      const existing = findAgentCameraByOnvifCandidate(candidate, selected);
      const item = document.createElement("div");
      item.className = `agent-discovery-item${existing ? " is-existing" : ""}`;
      item.dataset.agentOnvifDiscoveryIndex = String(index);
      item.innerHTML = `
        <div class="agent-discovery-main">
          <strong></strong>
          <small></small>
        </div>
        <div class="agent-discovery-actions"></div>
      `;

      item.querySelector("strong").textContent = agentOnvifCandidateTitle(candidate, endpoint);
      item.querySelector("small").textContent = agentOnvifCandidateMeta(candidate, endpoint, existing);
      const actions = item.querySelector(".agent-discovery-actions");
      if (existing) {
        const pill = document.createElement("span");
        pill.className = "pill is-good";
        pill.textContent = tr("alreadyAdded", "уже добавлена");
        const button = document.createElement("button");
        button.type = "button";
        button.dataset.agentOnvifEdit = existing.agentCameraId;
        button.textContent = tr("edit", "Изменить");
        button.disabled = Boolean(actionError);
        button.title = actionError || tr("editExistingAgentCamera", "Открыть существующую камеру агента");
        actions.append(pill, button);
      } else {
        const button = document.createElement("button");
        button.type = "button";
        button.dataset.agentOnvifCreate = String(index);
        button.textContent = tr("createCamera", "Создать камеру");
        button.disabled = Boolean(actionError);
        button.title = actionError || tr("createAgentCameraFromDiscovery", "Подставить ONVIF параметры в форму новой камеры");
        actions.appendChild(button);
      }
      els.agentOnvifDiscovery.appendChild(item);
    });
  }

  function syncAgentOnvifDiscoveryFromCommands(agentId) {
    if (!agentId) return;
    const command = latestAgentScanCommandWithResult();
    if (!command) return;
    const scannedAt = agentCommandTimestamp(command) || new Date().toISOString();
    const candidates = extractAgentScanCandidates(command);
    if (
      state.agentOnvifDiscoveryAgentId === agentId &&
      state.agentOnvifDiscoveryScannedAt &&
      String(state.agentOnvifDiscoveryScannedAt) >= String(scannedAt) &&
      !(state.agentOnvifDiscoveryCandidates.length === 0 && candidates.length > 0)
    ) {
      return;
    }
    if (candidates.length === 0 && !agentScanCommandCompleted(command)) return;
    state.agentOnvifDiscoveryAgentId = agentId;
    state.agentOnvifDiscoveryCandidates = candidates;
    state.agentOnvifDiscoveryScannedAt = scannedAt;
  }

  function latestAgentScanCommandWithResult() {
    const commands = Array.isArray(state.agentCommands) ? state.agentCommands : [];
    return commands
      .filter((command) => {
        const name = command && (command.command || command.type || command.name);
        return name === "scan_onvif" && (agentScanCommandCompleted(command) || extractAgentScanCandidates(command).length > 0);
      })
      .sort((a, b) => String(agentCommandTimestamp(b) || "").localeCompare(String(agentCommandTimestamp(a) || "")))[0] || null;
  }

  function agentScanCommandCompleted(command) {
    const status = command && (command.status || command.state);
    return status === "completed" || status === "failed" || status === "timed_out";
  }

  function agentCommandTimestamp(command) {
    return command && (
      command.completedAt ||
      command.finishedAt ||
      command.updatedAt ||
      command.ackedAt ||
      command.issuedAt ||
      command.createdAt
    );
  }

  function extractAgentScanCandidates(value) {
    const candidates = findNestedCandidates(value, 0);
    return Array.isArray(candidates)
      ? candidates.filter((candidate) => candidate && typeof candidate === "object")
      : [];
  }

  function findNestedCandidates(value, depth) {
    if (!value || typeof value !== "object" || depth > 7) return null;
    if (Array.isArray(value.candidates)) return value.candidates;
    if (Array.isArray(value.devices)) return value.devices;
    if (Array.isArray(value.results)) return value.results;
    for (const key of ["result", "payload", "response", "discovery", "data", "command"]) {
      const nested = value[key];
      const found = findNestedCandidates(nested, depth + 1);
      if (Array.isArray(found)) return found;
    }
    return null;
  }

  function agentOnvifCandidateTitle(candidate, endpoint) {
    const name =
      candidate.name ||
      candidate.deviceName ||
      candidate.friendlyName ||
      candidate.hostname ||
      [candidate.manufacturer, candidate.model].filter(Boolean).join(" ");
    return name || [endpoint.host, endpoint.port].filter(Boolean).join(":") || tr("onvifDevice", "ONVIF устройство");
  }

  function agentOnvifCandidateMeta(candidate, endpoint, existing) {
    const parts = [
      [endpoint.host, endpoint.port].filter(Boolean).join(":"),
      endpoint.path,
      candidate.manufacturer,
      candidate.model,
      candidate.serialNumber || candidate.serial,
      existing ? `${tr("agentCamera", "камера")}: ${existing.agentCameraId}` : ""
    ];
    const xaddr = firstOnvifXaddr(candidate);
    if (xaddr) parts.splice(2, 0, xaddr);
    return parts.filter(Boolean).join(" · ");
  }

  function firstOnvifXaddr(candidate) {
    const keys = ["xaddr", "xAddr", "xAddress", "deviceServiceUrl", "serviceUrl", "url"];
    for (const key of keys) {
      const value = candidate && candidate[key];
      if (typeof value === "string" && value.trim()) return value.trim();
    }
    const list = candidate && (candidate.xaddrs || candidate.xAddrs || candidate.urls);
    if (Array.isArray(list)) {
      const value = list.find((item) => typeof item === "string" && item.trim());
      if (value) return value.trim();
    }
    return "";
  }

  function agentOnvifCandidateEndpoint(candidate) {
    const parsed = parseOnvifEndpoint(firstOnvifXaddr(candidate));
    const host = normalizeOnvifHost(candidate.host || candidate.ip || candidate.address || parsed.host);
    const port = String(candidate.port || candidate.onvifPort || parsed.port || "80").trim();
    const path = normalizeOnvifPath(candidate.path || candidate.onvifPath || parsed.path || "/onvif/device_service");
    return { host, port, path };
  }

  function parseOnvifEndpoint(value) {
    const raw = String(value || "").trim();
    if (!raw) return {};
    try {
      const url = new URL(raw);
      return {
        host: url.hostname,
        port: url.port || (url.protocol === "https:" ? "443" : "80"),
        path: url.pathname || "/onvif/device_service"
      };
    } catch (_error) {
      return {};
    }
  }

  function normalizeOnvifHost(value) {
    return String(value || "").trim().toLowerCase();
  }

  function normalizeOnvifPath(value) {
    const parsed = parseOnvifEndpoint(value);
    let path = parsed.path || String(value || "").trim();
    if (!path) path = "/onvif/device_service";
    if (!path.startsWith("/")) path = `/${path}`;
    return path.length > 1 ? path.replace(/\/+$/g, "") : path;
  }

  function findAgentCameraByOnvifCandidate(candidate, agent) {
    const endpoint = agentOnvifCandidateEndpoint(candidate);
    if (!endpoint.host) return null;
    const configs = allAgentCameraConfigs(agent);
    const exactOnvifMatch = configs.find((camera) => {
      const cameraEndpoint = agentCameraOnvifEndpoint(camera);
      if (!cameraEndpoint || !cameraEndpoint.host) return false;
      return cameraEndpoint.host === endpoint.host && cameraEndpoint.port === endpoint.port;
    });
    if (exactOnvifMatch) return exactOnvifMatch;

    return configs.find((camera) => agentCameraNetworkHosts(camera).includes(endpoint.host)) || null;
  }

  function allAgentCameraConfigs(agent) {
    const byId = new Map();
    for (const camera of state.agentCameras || []) {
      const id = camera && (camera.agentCameraId || camera.id);
      if (id) byId.set(id, camera);
    }
    const runtimeCameras =
      agent &&
      agent.runtime &&
      agent.runtime.config &&
      Array.isArray(agent.runtime.config.cameras)
        ? agent.runtime.config.cameras
        : [];
    for (const camera of runtimeCameras) {
      const id = camera && (camera.agentCameraId || camera.id);
      if (id) byId.set(id, { ...(byId.get(id) || {}), ...camera, agentCameraId: id });
    }
    return Array.from(byId.values());
  }

  function agentCameraOnvifEndpoint(camera) {
    const onvif = camera && camera.onvif && typeof camera.onvif === "object" ? camera.onvif : null;
    if (!onvif) return null;
    return {
      host: normalizeOnvifHost(onvif.host),
      port: String(onvif.port || "80").trim(),
      path: normalizeOnvifPath(onvif.path || "/onvif/device_service")
    };
  }

  function agentCameraNetworkHosts(camera) {
    const hosts = new Set();
    const onvif = agentCameraOnvifEndpoint(camera);
    if (onvif && onvif.host) hosts.add(onvif.host);
    [
      camera && camera.rtspUrl,
      camera && camera.rtspUrlRedacted,
      camera && camera.source,
      camera && camera.sourceUrl,
      camera && camera.snapshotUrl,
      camera && camera.snapshotUrlRedacted
    ].forEach((value) => {
      const host = hostFromUrlLike(value);
      if (host) hosts.add(host);
    });
    return Array.from(hosts);
  }

  function hostFromUrlLike(value) {
    const raw = String(value || "").trim();
    if (!raw) return "";
    try {
      return normalizeOnvifHost(new URL(raw).hostname);
    } catch (_error) {
      const match = raw.match(/^[a-z][a-z0-9+.-]*:\/\/(?:[^@/?#]+@)?(\[[^\]]+\]|[^:/?#]+)/i);
      return match ? normalizeOnvifHost(match[1].replace(/^\[|\]$/g, "")) : "";
    }
  }

  function startAgentCameraFromOnvifCandidate(index) {
    const agent = agentById(state.selectedAgentId);
    const candidate = state.agentOnvifDiscoveryCandidates[index];
    if (!agent || !candidate) return;
    const existing = findAgentCameraByOnvifCandidate(candidate, agent);
    if (existing) {
      editAgentCameraConfig(existing.agentCameraId || existing.id);
      return;
    }
    const endpoint = agentOnvifCandidateEndpoint(candidate);
    startNewAgentCameraConfig();
    const suggestedId = uniqueAgentCameraId(suggestAgentCameraId(endpoint));
    els.agentCameraConfigId.value = suggestedId;
    els.agentCameraConfigName.value = agentOnvifCandidateTitle(candidate, endpoint);
    const rtspUrl = candidate.rtspUrl || candidate.streamUri || candidate.streamUrl || candidate.mediaUri || "";
    els.agentCameraConfigRtspUrl.value = rtspUrl;
    els.agentCameraConfigOnvifHost.value = endpoint.host;
    els.agentCameraConfigOnvifPort.value = endpoint.port || "80";
    els.agentCameraConfigOnvifPath.value = endpoint.path || "/onvif/device_service";
    els.agentCameraConfigOnvifEnabled.checked = true;
    els.agentCameraConfigEnabled.checked = true;
    els.agentCameraConfigForwarding.checked = true;
    els.agentCameraConfigReason.value = tr("agentCameraFromOnvifScanReason", "добавление камеры из ONVIF scan");
    state.agentCameraConfigFormDirty = true;
    if (!rtspUrl && els.agentCameraConfigRtspUrl) els.agentCameraConfigRtspUrl.focus();
    else if (els.agentCameraConfigName) els.agentCameraConfigName.focus();
  }

  function suggestAgentCameraId(endpoint) {
    const base = endpoint && endpoint.host
      ? endpoint.host.replace(/[^a-z0-9]+/gi, "-").replace(/^-+|-+$/g, "")
      : "onvif-camera";
    return `cam-${base || "onvif-camera"}`.toLowerCase();
  }

  function uniqueAgentCameraId(base) {
    const ids = new Set(allAgentCameraConfigs(agentById(state.selectedAgentId)).map((camera) => camera.agentCameraId || camera.id).filter(Boolean));
    let value = base;
    let suffix = 2;
    while (ids.has(value)) {
      value = `${base}-${suffix}`;
      suffix += 1;
    }
    return value;
  }

  function renderAgentNetwork(agent) {
    if (!els.agentNetwork) return;
    els.agentNetwork.innerHTML = "";
    const runtime = agent && agent.runtime ? agent.runtime : {};
    const resources = runtime.metrics && runtime.metrics.resources ? runtime.metrics.resources : {};
    const interfaces = Array.isArray(resources.networkInterfaces) ? resources.networkInterfaces : [];
    const rows = [];
    if (runtime.remoteAddress) {
      rows.push({
        title: tr("agentRemoteAddress", "Remote address"),
        detail: runtime.remoteAddress
      });
    }
    for (const iface of interfaces) {
      rows.push({
        title: iface.name || "-",
        detail: [
          iface.up ? tr("networkUp", "up") : tr("networkDown", "down"),
          iface.loopback ? tr("loopback", "loopback") : "",
          iface.addresses != null ? `${iface.addresses} ${tr("addresses", "addresses")}` : ""
        ].filter(Boolean).join(" · ")
      });
    }
    if (rows.length === 0) {
      renderAgentEmpty(els.agentNetwork, agent ? tr("noAgentNetworkInfo", "Агент ещё не сообщил сетевые интерфейсы") : tr("selectAgent", "Выберите агента"));
      return;
    }
    for (const row of rows) {
      const item = document.createElement("div");
      item.className = "agent-runtime-item";
      const title = document.createElement("strong");
      const detail = document.createElement("small");
      title.textContent = row.title;
      detail.textContent = row.detail;
      item.append(title, detail);
      els.agentNetwork.appendChild(item);
    }
  }

  function renderAgentCameras(agent) {
    els.agentCameraCount.textContent = String(state.agentCameras.length);
    els.agentCameras.innerHTML = "";
    if (state.agentCameras.length === 0) {
      renderAgentEmpty(els.agentCameras, tr("noAgentCameras", "Камер агент ещё не сообщил"));
      return;
    }
    const onvifByCamera = agentOnvifStatusByCamera(agent);
    for (const camera of state.agentCameras) {
      const onvifStatus = onvifByCamera.get(camera.agentCameraId) || camera.onvifStatus;
      const item = document.createElement("div");
      item.className = "agent-camera-item";
      item.innerHTML = `
        <div class="agent-camera-item-head">
          <strong></strong>
          <div class="agent-camera-item-actions">
            <button type="button" data-agent-camera-edit>Изменить</button>
            <button type="button" class="danger" data-agent-camera-delete>Удалить</button>
          </div>
        </div>
        <span class="agent-camera-status-line"></span>
        <small class="agent-camera-detail-line"></small>
        <div class="agent-camera-command-groups">
          <div class="agent-camera-command-group">
            <span>Media</span>
            <button type="button" data-agent-camera-command="start_media">Старт</button>
            <button type="button" data-agent-camera-command="restart_media">Рестарт</button>
            <button type="button" data-agent-camera-command="stop_media">Стоп</button>
          </div>
          <div class="agent-camera-command-group">
            <span>ONVIF</span>
            <button type="button" data-agent-camera-command="start_onvif_events">Старт</button>
            <button type="button" data-agent-camera-command="stop_onvif_events">Стоп</button>
          </div>
        </div>
      `;
      item.dataset.agentCameraId = camera.agentCameraId || "";
      item.querySelector("strong").textContent = camera.name || camera.agentCameraId;
      const editError = licenseFeatureError("edge_agent") || agentCapabilityError(agent, agentCommandCapabilities("update_camera_config"));
      const deleteError = licenseFeatureError("edge_agent") || agentCapabilityError(agent, agentCommandCapabilities("delete_camera_config"));
      const editButton = item.querySelector("[data-agent-camera-edit]");
      const deleteButton = item.querySelector("[data-agent-camera-delete]");
      if (editButton) {
        editButton.disabled = Boolean(editError);
        editButton.title = editError || tr("editAgentCameraTitle", "Изменить постоянную конфигурацию камеры на агенте");
      }
      if (deleteButton) {
        deleteButton.disabled = Boolean(deleteError);
        deleteButton.title = deleteError || tr("deleteAgentCameraTitle", "Удалить камеру из конфигурации агента");
      }
      item.querySelector(".agent-camera-status-line").textContent = [
        agentValueSummary(camera.mediaStatus, tr("media", "media")),
        agentOnvifStatusSummary(onvifStatus)
      ].filter(Boolean).join(" · ") || "-";
      item.querySelector(".agent-camera-detail-line").textContent = [
        camera.agentCameraId,
        camera.rtspUrlRedacted,
        camera.rtmpTimestampRewriteFps ? `${tr("timestampRewrite", "timestamp rewrite")} ${camera.rtmpTimestampRewriteFps} fps` : "",
        camera.lastSeenAt ? formatIsoDateTime(camera.lastSeenAt) : ""
      ]
        .filter(Boolean)
        .join(" · ");
      item.querySelectorAll("[data-agent-camera-command]").forEach((button) => {
        const command = button.dataset.agentCameraCommand;
        const error = licenseFeatureError("edge_agent") || agentCapabilityError(agent, agentCommandCapabilities(command));
        button.disabled = Boolean(error);
        button.title = error || agentCameraCommandTitle(command);
      });
      els.agentCameras.appendChild(item);
    }
  }

  function renderAgentOnvifStatus(agent) {
    if (!els.agentOnvifStatus) return;
    const statuses = agentOnvifStatusRows(agent);
    els.agentOnvifCount.textContent = String(statuses.length);
    els.agentOnvifStatus.innerHTML = "";
    if (statuses.length === 0) {
      renderAgentEmpty(
        els.agentOnvifStatus,
        agent ? tr("noAgentOnvifStatus", "ONVIF collectors ещё не запускались") : tr("selectAgent", "Выберите агента")
      );
      return;
    }
    for (const status of statuses) {
      const item = document.createElement("div");
      const bad = status.running === false && (status.lastError || status.state === "polling_error");
      const warn = status.mode === "polling" || Boolean(status.nextRetry);
      item.className = `agent-runtime-item${bad ? " is-error" : warn ? " is-warn" : ""}`;

      const head = document.createElement("div");
      head.className = "agent-runtime-line";
      const title = document.createElement("strong");
      title.textContent = status.cameraName || status.cameraId || status.agentCameraId || "-";
      const pill = document.createElement("span");
      pill.className = `pill ${status.running && !status.lastError ? "is-good" : bad ? "is-bad" : ""}`;
      pill.textContent = agentOnvifStateLabel(status);
      head.append(title, pill);

      const meta = document.createElement("small");
      meta.textContent = [
        status.cameraId || status.agentCameraId,
        status.mode ? `mode ${status.mode}` : "",
        status.pulls != null ? `polls ${status.pulls}` : "",
        status.notifications != null ? `notifications ${status.notifications}` : "",
        status.eventsReceived != null ? `received ${status.eventsReceived}` : "",
        status.eventsSent != null ? `sent ${status.eventsSent}` : "",
        status.eventsQueued ? `queued ${status.eventsQueued}` : "",
        status.lastPollAt ? `${tr("lastPoll", "last poll")} ${formatIsoDateTime(status.lastPollAt)}` : "",
        status.lastEventAt ? `${tr("lastEvent", "last event")} ${formatIsoDateTime(status.lastEventAt)}` : "",
        status.nextRetry ? `${tr("nextRetry", "next retry")} ${formatIsoDateTime(status.nextRetry)}` : ""
      ].filter(Boolean).join(" · ");

      item.append(head, meta);
      if (status.fallbackReason) {
        const fallback = document.createElement("small");
        fallback.textContent = `${tr("fallbackReason", "fallback")}: ${localizeLogTimestamps(status.fallbackReason)}`;
        item.appendChild(fallback);
      }
      if (status.lastError) {
        const error = document.createElement("small");
        error.textContent = `${tr("error", "error")}: ${localizeLogTimestamps(status.lastError)}`;
        item.appendChild(error);
      }
      if (status.lastBatchAt) {
        const batch = document.createElement("small");
        batch.textContent = [
          `${tr("lastBatch", "last batch")} ${formatIsoDateTime(status.lastBatchAt)}`,
          `stored ${status.lastBatchStored || 0}`,
          `duplicates ${status.lastBatchDuplicate || 0}`,
          status.lastBatchFailed ? `failed ${status.lastBatchFailed}` : ""
        ].filter(Boolean).join(" · ");
        item.appendChild(batch);
      }
      const events = state.agentOnvifEventsByCamera[status.cameraId || status.agentCameraId];
      if (events && events.events.length > 0) {
        const latest = document.createElement("small");
        latest.textContent = `${tr("latestEvents", "latest events")}: ` + events.events
          .slice(0, 3)
          .map((event) => [
            event.eventTime ? formatIsoDateTime(event.eventTime) : event.receivedAt ? formatIsoDateTime(event.receivedAt) : "",
            event.topic || event.eventType || "event",
            event.motion === true ? "motion on" : event.motion === false ? "motion off" : ""
          ].filter(Boolean).join(" "))
          .join(" · ");
        item.appendChild(latest);
      }
      els.agentOnvifStatus.appendChild(item);
    }
  }

  function agentOnvifStatusRows(agent) {
    const rows = [];
    const runtime = agent && agent.runtime ? agent.runtime : {};
    const metrics = runtime.metrics || {};
    const active = Array.isArray(metrics.onvif) ? metrics.onvif : [];
    for (const status of active) rows.push(status);

    const existing = new Set(active.map((status) => status.cameraId || status.agentCameraId).filter(Boolean));
    for (const camera of state.agentCameras) {
      const id = camera.agentCameraId;
      if (!id || existing.has(id) || !camera.onvifStatus) continue;
      if (typeof camera.onvifStatus === "object") {
        rows.push({ ...camera.onvifStatus, cameraId: id, cameraName: camera.name || id });
      } else {
        rows.push({ cameraId: id, cameraName: camera.name || id, state: String(camera.onvifStatus) });
      }
    }

    if (agent && agent.runtime && agent.runtime.onvifStatus) {
      rows.push({ cameraName: tr("serverDelivery", "Доставка в SesameDVR"), ...agent.runtime.onvifStatus });
    } else if (agent && agent.onvifStatus) {
      rows.push({ cameraName: tr("serverDelivery", "Доставка в SesameDVR"), ...agent.onvifStatus });
    }
    return rows;
  }

  function agentOnvifStatusByCamera(agent) {
    const map = new Map();
    for (const status of agentOnvifStatusRows(agent)) {
      const id = status.cameraId || status.agentCameraId;
      if (id) map.set(id, status);
    }
    return map;
  }

  function agentOnvifStateLabel(status) {
    if (!status) return "";
    if (typeof status === "string") return status;
    if (status.running === true) return status.state || status.mode || "running";
    return status.state || (status.lastError ? "error" : "stopped");
  }

  function agentOnvifStatusSummary(status) {
    if (!status) return "";
    if (typeof status === "string") return `ONVIF ${status}`;
    const label = agentOnvifStateLabel(status);
    const mode = status.mode ? `/${status.mode}` : "";
    const events = status.eventsSent != null ? ` events ${status.eventsSent}` : "";
    return `ONVIF ${label}${mode}${events}`;
  }

  function agentMediaState(status) {
    if (!status) return "";
    if (typeof status === "string") return status;
    if (typeof status !== "object") return String(status);
    const stats = status.stats && typeof status.stats === "object" ? status.stats : {};
    const error = status.lastError || status.error || stats.lastError;
    if (status.running === true && status.nextRetry) return "retrying";
    if (status.running === true && (status.connected === true || stats.connected === true)) return "connected";
    if (status.running === true) return "running";
    if (error) return "error";
    if (status.running === false) return "stopped";
    return status.state || status.status || "";
  }

  function agentMediaStatusTitle(status, camera = null) {
    const parts = [];
    if (camera) parts.push(camera.name || camera.agentCameraId || "");
    parts.push(agentValueSummary(status, tr("media", "media")));
    if (status && typeof status === "object") {
      if (status.startedAt) parts.push(`${tr("started", "запущено")} ${formatIsoDateTime(status.startedAt)}`);
      if (status.nextRetry) parts.push(`${tr("nextRetry", "следующая попытка")} ${formatIsoDateTime(status.nextRetry)}`);
      if (status.restarts != null) parts.push(`${tr("restarts", "рестартов")} ${status.restarts}`);
    }
    return parts.filter(Boolean).join(" · ");
  }

  function agentValueSummary(value, label) {
    if (!value) return "";
    if (typeof value === "string") return value;
    if (typeof value !== "object") return String(value);
    const state = value.state || value.status || (value.running === true ? "running" : value.running === false ? "stopped" : "");
    const stats = value.stats && typeof value.stats === "object" ? value.stats : {};
    const error = value.lastError || value.error || stats.lastError;
    return [label, state, error ? `error ${error}` : ""].filter(Boolean).join(" ");
  }

  function renderAgentCommands() {
    els.agentCommands.innerHTML = "";
    if (state.agentCommands.length === 0) {
      renderAgentEmpty(els.agentCommands, tr("noAgentCommands", "Команд нет"));
      return;
    }
    for (const command of state.agentCommands.slice(0, 20)) {
      const item = document.createElement("div");
      item.className = "agent-runtime-item";
      item.textContent = [
        command.status || "-",
        command.command || command.type || "-",
        commandReasonText(command),
        command.issuedAt ? formatIsoDateTime(command.issuedAt) : ""
      ].filter(Boolean).join(" · ");
      els.agentCommands.appendChild(item);
    }
  }

  function commandReasonText(command) {
    if (!command) return "";
    const result = command.result || {};
    return command.reason || result.reason || result.error || result.message || "";
  }

  function renderAgentLogs() {
    els.agentLogs.textContent = state.agentLogs
      .slice(0, 100)
      .map((entry) => {
        if (typeof entry === "string") return localizeLogTimestamps(entry);
        return [
          entry.timestamp ? formatIsoDateTime(entry.timestamp) : "",
          entry.level || "",
          localizeLogTimestamps(entry.message || JSON.stringify(entry))
        ].filter(Boolean).join(" ");
      })
      .join("\n");
  }

  function renderAgentEmpty(container, message) {
    const empty = document.createElement("div");
    empty.className = "stream-empty";
    empty.textContent = message;
    container.appendChild(empty);
  }

  function agentPayload(includeId) {
    const payload = {
      name: els.agentName.value.trim(),
      enabled: els.agentEnabled.checked,
      capabilities: listFromTextarea(els.agentCapabilities.value.replace(/,/g, "\n"))
    };
    if (includeId) payload.id = els.agentId.value.trim();
    const password = els.agentPassword.value.trim();
    if (password) payload.password = password;
    return payload;
  }

  async function saveAgent(event) {
    event.preventDefault();
    const editing = Boolean(state.selectedAgentId && els.agentId.disabled);
    const payload = agentPayload(!editing);
    if (!payload.name || (!editing && !payload.id)) throw new Error("agent id and name are required");
    const result = editing
      ? await jsonApi(`/api/agents/${encodeURIComponent(state.selectedAgentId)}`, "PATCH", payload)
      : await jsonApi("/api/agents", "POST", payload);
    const agent = result.agent;
    state.selectedAgentId = agent && agent.id ? agent.id : payload.id;
    markAgentFormClean();
    if (result.enrollment && result.enrollment.enrollmentPasswordStored) {
      toast(tr("agentCreatedWithEnrollmentPassword", "Агент создан, enrollment password сохранён"));
    } else {
      toast(editing ? tr("agentUpdated", "Агент обновлён") : tr("agentCreated", "Агент создан"));
    }
    await loadAgents({ forceRender: true });
  }

  async function setAgentEnrollmentPassword() {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    const password = els.agentPassword.value.trim();
    if (!password) throw new Error("enrollment password is required");
    const result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/enrollment-password`, "POST", { password });
    upsertAgent(result.agent);
    els.agentPassword.value = "";
    state.agentFormDirty = false;
    renderAgentDetail(result.agent);
    toast(tr("agentEnrollmentPasswordSaved", "Enrollment password сохранён"));
  }

  async function rotateAgentSecret() {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    if (!window.confirm(tr("confirmRotateAgentSecret", "Сгенерировать новый agent secret для {id}? Старый secret перестанет работать.", { id: agent.id }))) return;
    const result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/rotate-secret`, "POST", {});
    upsertAgent(result.agent);
    renderAgentDetail(result.agent);
    renderAgents();
    if (els.agentEnrollment && result.agentSecret) {
      els.agentEnrollment.value = [
        `agentId=${agent.id}`,
        `agentSecret=${result.agentSecret}`,
        "",
        "Сохраните новый agentSecret сейчас. После закрытия ответа SesameDVR больше его не покажет."
      ].join("\n");
    }
    toast(tr("agentSecretRotated", "Agent secret заменён"));
  }

  async function revokeAgentSecret() {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    const result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/revoke`, "POST", {});
    upsertAgent(result.agent);
    renderAgentDetail(result.agent);
    renderAgents();
    toast(tr("agentSecretRevoked", "Agent secret отозван"));
  }

  async function deleteSelectedAgent() {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    if (!window.confirm(tr("confirmDeleteAgent", "Удалить agent {id} из конфигурации?", { id: agent.id }))) return;
    await api(`/api/agents/${encodeURIComponent(agent.id)}`, { method: "DELETE" });
    state.agents = state.agents.filter((item) => item.id !== agent.id);
    state.selectedAgentId = state.agents[0] ? state.agents[0].id : null;
    markAgentFormClean();
    state.agentCameras = [];
    state.agentSettingsFormDirty = false;
    state.agentCameraConfigEditingId = null;
    state.agentCameraConfigFormDirty = false;
    state.agentOnvifEventsByCamera = {};
    clearAgentOnvifDiscovery();
    state.agentCommands = [];
    state.agentLogs = [];
    toast(tr("agentDeleted", "Agent удалён"));
    await loadAgents({ forceRender: true });
  }

  async function runAgentCommand(kind) {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    const path = kind === "scan"
      ? `/api/agents/${encodeURIComponent(agent.id)}/cameras/scan`
      : `/api/agents/${encodeURIComponent(agent.id)}/diagnostics`;
    const payload = kind === "scan" ? { timeoutMs: 30000 } : {};
    const result = await jsonApi(path, "POST", payload);
    els.agentOperationResult.textContent = JSON.stringify(result, null, 2);
    if (kind === "scan") {
      state.agentOnvifDiscoveryAgentId = agent.id;
      state.agentOnvifDiscoveryCandidates = extractAgentScanCandidates(result);
      state.agentOnvifDiscoveryScannedAt = new Date().toISOString();
    }
    await loadAgentDetail(agent.id);
    toast(kind === "scan" ? tr("agentScanQueued", "Скан камер отправлен агенту") : tr("agentDiagnosticsQueued", "Диагностика запрошена"));
  }

  async function runAgentCameraBulkAction(command) {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    const cameras = state.agentCameras.filter((camera) => camera && camera.agentCameraId);
    if (cameras.length === 0) throw new Error(tr("noAgentCameras", "Камер агент ещё не сообщил"));

    const results = [];
    for (const camera of cameras) {
      try {
        const result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/commands`, "POST", {
          command,
          payload: {
            cameraId: camera.agentCameraId,
            agentCameraId: camera.agentCameraId
          }
        });
        results.push({
          agentCameraId: camera.agentCameraId,
          ok: true,
          commandId: result.commandId,
          status: result.status,
          dispatchStatus: result.dispatchStatus
        });
      } catch (error) {
        results.push({
          agentCameraId: camera.agentCameraId,
          ok: false,
          error: error.message || String(error)
        });
      }
    }

    const failed = results.filter((item) => !item.ok);
    const summary = {
      command,
      total: results.length,
      ok: results.length - failed.length,
      failed: failed.length,
      results
    };
    await loadAgentDetail(agent.id);
    els.agentOperationResult.textContent = JSON.stringify(summary, null, 2);
    toast(tr("agentBulkCommandQueued", "Bulk команда отправлена: {ok}/{total}", { ok: summary.ok, total: summary.total }));
  }

  async function runAgentCameraAction(command, agentCameraId) {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    if (!agentCameraId) throw new Error("agent camera is not selected");
    const result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/commands`, "POST", {
      command,
      payload: {
        cameraId: agentCameraId,
        agentCameraId
      }
    });
    els.agentOperationResult.textContent = JSON.stringify(result, null, 2);
    await loadAgentDetail(agent.id);
    toast(tr("agentCameraCommandQueued", "Команда отправлена камере {id}", { id: agentCameraId }));
  }

  function agentCameraCommandTitle(command) {
    switch (command) {
      case "start_media":
        return tr("agentStartMediaTitle", "Запустить публикацию media для связанного SesameDVR-потока");
      case "restart_media":
        return tr("agentRestartMediaTitle", "Перезапустить публикацию media для связанного SesameDVR-потока");
      case "stop_media":
        return tr("agentStopMediaTitle", "Остановить текущую публикацию media на агенте");
      case "start_onvif_events":
        return tr("agentStartOnvifTitle", "Запустить сбор ONVIF events для этой камеры");
      case "stop_onvif_events":
        return tr("agentStopOnvifTitle", "Остановить сбор ONVIF events для этой камеры");
      default:
        return "";
    }
  }

  async function saveAgentRemoteSettings() {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    const reason = els.agentRemoteSettingsReason.value.trim();
    if (!reason) throw new Error(tr("reasonRequired", "Укажите причину операции"));
    const config = {};
    putTrimmed(config, "agentName", els.agentRemoteAgentName.value);
    putTrimmed(config, "listen", els.agentRemoteListen.value);
    putTrimmed(config, "serverUrl", els.agentRemoteServerUrl.value);
    putTrimmed(config, "controlUrl", els.agentRemoteControlUrl.value);
    putTrimmed(config, "mediaRunner", els.agentRemoteMediaRunner.value);
    putTrimmed(config, "ffmpegPath", els.agentRemoteFfmpegPath.value);
    putTrimmed(config, "snapshotFfmpegPath", els.agentRemoteSnapshotFfmpegPath.value);
    putInteger(config, "maxConcurrentMedia", els.agentRemoteMaxMedia.value);
    putInteger(config, "mediaNoProgressTimeoutSec", els.agentRemoteNoProgressTimeout.value);
    if (Object.keys(config).length === 0) throw new Error(tr("nothingToSave", "Нет изменений для сохранения"));
    if (!window.confirm(tr("confirmAgentRemoteConfig", "Применить настройки на агенте {id}?", { id: agent.id }))) return;
    const result = await jsonApi(`/api/agents/${encodeURIComponent(agent.id)}/remote-config`, "PUT", {
      reason,
      config
    });
    els.agentOperationResult.textContent = JSON.stringify(result, null, 2);
    state.agentSettingsFormDirty = false;
    await loadAgentDetail(agent.id);
    toast(tr("agentRemoteSettingsSaved", "Настройки агента отправлены"));
  }

  function startNewAgentCameraConfig() {
    state.agentCameraConfigEditingId = null;
    state.agentCameraConfigFormDirty = false;
    renderAgentCameraConfigForm(agentById(state.selectedAgentId), { reset: true });
    if (els.agentCameraConfigId) els.agentCameraConfigId.focus();
  }

  function editAgentCameraConfig(agentCameraId) {
    if (!agentCameraId) return;
    state.agentCameraConfigEditingId = agentCameraId;
    state.agentCameraConfigFormDirty = false;
    renderAgentCameraConfigForm(agentById(state.selectedAgentId), { reset: true });
    if (els.agentCameraConfigName) els.agentCameraConfigName.focus();
  }

  async function saveAgentCameraConfig(event) {
    if (event) event.preventDefault();
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    const cameraId = els.agentCameraConfigId.value.trim();
    const reason = els.agentCameraConfigReason.value.trim();
    if (!cameraId) throw new Error("camera id is required");
    if (!reason) throw new Error(tr("reasonRequired", "Укажите причину операции"));
    const editing = Boolean(state.agentCameraConfigEditingId);
    const camera = agentCameraConfigPayload(editing);
    if (!editing && !camera.rtspUrl) throw new Error("rtspUrl is required for a new camera");
    if (!window.confirm(tr("confirmAgentCameraConfig", "Сохранить конфигурацию камеры {id} на агенте?", { id: cameraId }))) return;
    const result = await jsonApi(
      `/api/agents/${encodeURIComponent(agent.id)}/cameras/${encodeURIComponent(cameraId)}/config`,
      "PUT",
      { reason, camera }
    );
    els.agentOperationResult.textContent = JSON.stringify(result, null, 2);
    state.agentCameraConfigEditingId = cameraId;
    state.agentCameraConfigFormDirty = false;
    await loadAgentDetail(agent.id);
    toast(tr("agentCameraConfigSaved", "Конфигурация камеры отправлена агенту"));
  }

  async function deleteAgentCameraConfig(agentCameraId = null) {
    const agent = agentById(state.selectedAgentId);
    if (!agent) throw new Error("agent is not selected");
    const cameraId = agentCameraId || state.agentCameraConfigEditingId || els.agentCameraConfigId.value.trim();
    if (!cameraId) throw new Error("camera id is required");
    let reason = els.agentCameraConfigReason.value.trim();
    if (!reason && agentCameraId) {
      reason = (window.prompt(tr("agentCameraDeleteReasonPrompt", "Причина удаления камеры из конфигурации агента")) || "").trim();
    }
    if (!reason) throw new Error(tr("reasonRequired", "Укажите причину операции"));
    const confirmText = `delete ${cameraId}`;
    const message = tr("confirmDeleteAgentCameraConfig", "Удалить камеру {id} из конфигурации агента? Для подтверждения будет отправлено: {confirm}", {
      id: cameraId,
      confirm: confirmText
    });
    if (!window.confirm(message)) return;
    const result = await jsonApi(
      `/api/agents/${encodeURIComponent(agent.id)}/cameras/${encodeURIComponent(cameraId)}/config`,
      "DELETE",
      { reason, confirm: confirmText }
    );
    els.agentOperationResult.textContent = JSON.stringify(result, null, 2);
    state.agentCameraConfigEditingId = null;
    state.agentCameraConfigFormDirty = false;
    await loadAgentDetail(agent.id);
    toast(tr("agentCameraConfigDeleted", "Камера удалена из конфигурации агента"));
  }

  function agentCameraConfigPayload(editing) {
    const camera = {
      id: els.agentCameraConfigId.value.trim(),
      name: els.agentCameraConfigName.value.trim(),
      enabled: els.agentCameraConfigEnabled.checked,
      forwardingEnabled: els.agentCameraConfigForwarding.checked,
      rtspTransport: els.agentCameraConfigRtspTransport.value || "tcp",
      onvif: {
        enabled: els.agentCameraConfigOnvifEnabled.checked,
        host: els.agentCameraConfigOnvifHost.value.trim(),
        port: intOrNull(els.agentCameraConfigOnvifPort.value) || 80,
        path: els.agentCameraConfigOnvifPath.value.trim() || "/onvif/device_service",
        username: els.agentCameraConfigOnvifUsername.value.trim()
      }
    };
    putTrimmed(camera, "rtspUrl", els.agentCameraConfigRtspUrl.value);
    putTrimmed(camera, "snapshotUrl", els.agentCameraConfigSnapshotUrl.value);
    putFloat(camera, "rtmpTimestampRewriteFps", els.agentCameraConfigRewriteFps.value);
    putTrimmed(camera.onvif, "password", els.agentCameraConfigOnvifPassword.value);
    if (!editing && !camera.name) camera.name = camera.id;
    return camera;
  }

  function putTrimmed(target, key, value) {
    const trimmed = String(value || "").trim();
    if (trimmed) target[key] = trimmed;
  }

  function putInteger(target, key, value) {
    const parsed = intOrNull(value);
    if (parsed != null) target[key] = parsed;
  }

  function putFloat(target, key, value) {
    const trimmed = String(value || "").trim();
    if (!trimmed) return;
    const parsed = Number(trimmed);
    if (Number.isFinite(parsed)) target[key] = parsed;
  }

  function intOrNull(value) {
    const trimmed = String(value || "").trim();
    if (!trimmed) return null;
    const parsed = Number.parseInt(trimmed, 10);
    return Number.isFinite(parsed) ? parsed : null;
  }

  function aggregateClientSessionRows(webrtcRows, hlsRows) {
    const byClient = new Map();

    for (const session of hlsRows) {
      const client = ensureClientAggregate(byClient, session, "hls");
      client.hls += 1;
      client.requests += numberValue(session.requests);
      if (session.stream) client.streams.add(session.stream);
      updateClientLastSeen(client, session.lastSeenUnix);
    }

    for (const session of webrtcRows) {
      const client = ensureClientAggregate(byClient, session, "webrtc");
      client.webrtc += 1;
      if (session.stream) client.streams.add(session.stream);
      updateClientLastSeen(client, session.lastSeenUnix || unixFromMs(session.createdUnixMs));
    }

    return Array.from(byClient.values())
      .map((client) => ({
        ip: client.ip,
        userAgent: client.userAgent,
        hls: client.hls,
        webrtc: client.webrtc,
        sessions: client.hls + client.webrtc,
        requests: client.requests,
        streams: Array.from(client.streams).sort(),
        lastSeenUnix: client.lastSeenUnix
      }))
      .sort((a, b) => (b.lastSeenUnix || 0) - (a.lastSeenUnix || 0) || String(a.ip || "").localeCompare(String(b.ip || "")));
  }

  function ensureClientAggregate(byClient, session, protocol) {
    const key = clientSessionKey(session, protocol);
    if (!byClient.has(key)) {
      byClient.set(key, {
        ip: session.ip || "",
        userAgent: session.userAgent || "",
        hls: 0,
        webrtc: 0,
        requests: 0,
        streams: new Set(),
        lastSeenUnix: 0
      });
    }
    return byClient.get(key);
  }

  function clientSessionKey(session, protocol) {
    const ip = session.ip || "";
    const userAgent = session.userAgent || "";
    if (ip) return `${ip}\u0000${userAgent}`;
    return `${protocol}\u0000${session.id || session.stream || ""}\u0000${userAgent}`;
  }

  function updateClientLastSeen(client, value) {
    const unix = Number(value);
    if (Number.isFinite(unix) && unix > client.lastSeenUnix) client.lastSeenUnix = unix;
  }

  function unixFromMs(value) {
    const ms = Number(value);
    if (!Number.isFinite(ms) || ms <= 0) return 0;
    return Math.floor(ms / 1000);
  }

  function renderClientUserTable(container, rows) {
    if (rows.length === 0) {
      container.appendChild(sessionNotice(tr("noActiveClients", "Активных клиентов нет")));
      return;
    }

    const wrap = document.createElement("div");
    wrap.className = "session-table-wrap";
    const table = document.createElement("table");
    table.className = "session-table client-user-table";

    const thead = document.createElement("thead");
    const headRow = document.createElement("tr");
    [
      "IP",
      tr("protocols", "Протоколы"),
      tr("streams", "Потоки"),
      tr("sessions", "Сессии"),
      tr("requests", "Запросы"),
      tr("lastActivity", "Активность"),
      "User-Agent"
    ].forEach((label) => {
      const th = document.createElement("th");
      th.textContent = label;
      headRow.appendChild(th);
    });
    thead.appendChild(headRow);
    table.appendChild(thead);

    const tbody = document.createElement("tbody");
    rows.forEach((row) => tbody.appendChild(clientUserRow(row)));
    table.appendChild(tbody);
    wrap.appendChild(table);
    container.appendChild(wrap);
  }

  function clientUserRow(client) {
    const row = document.createElement("tr");
    [
      client.ip,
      clientProtocolLabel(client),
      client.streams.join(", "),
      client.sessions,
      client.requests || "",
      clientLastSeen(client),
      client.userAgent
    ].forEach((value, index) => row.appendChild(sessionCell(value, index >= 6 ? "session-detail" : "")));
    return row;
  }

  function clientProtocolLabel(client) {
    return [
      client.hls ? `HLS ${client.hls}` : "",
      client.webrtc ? `WebRTC ${client.webrtc}` : ""
    ].filter(Boolean).join(" · ");
  }

  function clientLastSeen(client) {
    const lastSeen = Number(client.lastSeenUnix);
    if (!Number.isFinite(lastSeen) || lastSeen <= 0) return "";
    return formatDateTime(lastSeen);
  }

  function renderSessionTable(container, rows, kind) {
    if (rows.length === 0) {
      container.appendChild(sessionNotice(tr("noActiveSessions", "Активных сессий нет")));
      return;
    }

    const wrap = document.createElement("div");
    wrap.className = "session-table-wrap";
    const table = document.createElement("table");
    table.className = "session-table";
    table.appendChild(sessionTableHead(kind));

    const tbody = document.createElement("tbody");
    for (const row of rows) {
      tbody.appendChild(kind === "webrtc" ? webrtcSessionRow(row) : hlsSessionRow(row));
    }
    table.appendChild(tbody);
    wrap.appendChild(table);
    container.appendChild(wrap);
  }

  function sessionTableHead(kind) {
    const thead = document.createElement("thead");
    const row = document.createElement("tr");
    const labels =
      kind === "webrtc"
        ? ["IP", tr("stream", "Поток"), "Session", "Alive", "User-Agent", "Path"]
        : ["IP", tr("stream", "Поток"), tr("types", "Типы"), tr("lastRequest", "Последний запрос"), tr("requests", "Запросы"), "User-Agent", "Path"];
    for (const label of labels) {
      const th = document.createElement("th");
      th.textContent = label;
      row.appendChild(th);
    }
    thead.appendChild(row);
    return thead;
  }

  function webrtcSessionRow(session) {
    const row = document.createElement("tr");
    [
      session.ip,
      session.stream,
      session.id,
      formatWebRtcAge(session),
      session.userAgent,
      session.lastPath
    ].forEach((value, index) => row.appendChild(sessionCell(value, index >= 2 ? "session-detail" : "")));
    return row;
  }

  function hlsSessionRow(session) {
    const row = document.createElement("tr");
    [
      session.ip,
      session.stream,
      hlsSessionTypes(session),
      hlsLastSeen(session),
      session.requests,
      session.userAgent,
      session.lastPath
    ].forEach((value, index) => row.appendChild(sessionCell(value, index >= 5 ? "session-detail" : "")));
    return row;
  }

  function sessionCell(value, className = "") {
    const cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = value == null || value === "" ? "-" : String(value);
    return cell;
  }

  function sessionNotice(message, type = "") {
    const empty = document.createElement("div");
    empty.className = `session-notice${type ? ` is-${type}` : ""}`;
    empty.textContent = message;
    return empty;
  }

  async function loadOnvifDevices() {
    const requestId = state.onvifDevicesRequestId + 1;
    state.onvifDevicesRequestId = requestId;
    state.onvifDevicesLoading = true;
    renderOnvifListStatus();
    renderOnvifPagination();

    const query = new URLSearchParams({
      page: String(state.onvifPage),
      pageSize: String(state.onvifPageSize)
    });
    const filter = state.onvifFilter.trim();
    if (filter) query.set("q", filter);

    try {
      const data = await api(`/api/onvif/devices?${query.toString()}`);
      if (requestId !== state.onvifDevicesRequestId) return;

      state.onvifDevices = Array.isArray(data.devices) ? data.devices : [];
      state.onvifPage = Number(data.page) || 1;
      state.onvifPageSize = Number(data.pageSize) || state.onvifPageSize;
      state.onvifTotal = Number(data.total) || 0;
      state.onvifTotalPages = Number(data.totalPages) || 1;
      const selected = state.onvifDevices.find((device) => device.id === state.onvifEditingId);
      if (selected) state.onvifSelectedDevice = selected;
      pruneOnvifSelection();
      renderOnvifDevices();
    } finally {
      if (requestId === state.onvifDevicesRequestId) {
        state.onvifDevicesLoading = false;
        renderOnvifListStatus();
        renderOnvifPagination();
      }
    }
  }

  async function loadOnvifPage() {
    await Promise.all([
      loadOnvifDevices(),
      loadOnvifEventCollectors(),
      loadOnvifAgentCollectors(),
      loadOnvifMotionRangesRebuildStatus({ notify: false })
    ]);
  }

  function renderOnvifSections() {
    const detail = state.onvifView === "detail";
    if (!ONVIF_DETAIL_TABS.includes(state.onvifDetailTab)) state.onvifDetailTab = "events";
    updatePageModeClasses();

    if (els.onvifCamerasSection) els.onvifCamerasSection.hidden = false;
    if (els.onvifLayout) els.onvifLayout.classList.toggle("is-detail", detail);
    if (els.onvifLayout) {
      els.onvifLayout.classList.toggle(
        "is-events-detail",
        detail && state.onvifDetailTab === "events"
      );
    }
    if (els.onvifListPanel) els.onvifListPanel.hidden = detail;
    if (els.onvifDeviceWorkspace) els.onvifDeviceWorkspace.hidden = !detail;

    els.onvifDetailTabs.forEach((button) => {
      const active = button.dataset.onvifDetailTab === state.onvifDetailTab;
      button.classList.toggle("is-active", active);
      button.setAttribute("aria-selected", String(active));
    });

    [
      ["events", els.onvifDetailEvents],
      ["edit", els.onvifDetailEdit],
      ["capabilities", els.onvifDetailCapabilities]
    ].forEach(([tab, panel]) => {
      if (panel) panel.hidden = !detail || state.onvifDetailTab !== tab;
    });

    renderOnvifDetailHeader(selectedOnvifDevice());
    updateOnvifColumnScrollTops();
  }

  function showOnvifList() {
    state.onvifView = "list";
    renderOnvifDevices();
  }

  function openOnvifDetail(device, options = {}) {
    if (!device) return;
    const tab = ONVIF_DETAIL_TABS.includes(options.tab) ? options.tab : defaultOnvifDetailTab(device);
    state.onvifView = "detail";
    state.onvifDetailTab = tab;
    if (tab === "capabilities") {
      state.onvifCapabilitiesExpanded = true;
      saveBooleanSetting(ONVIF_CAPABILITIES_EXPANDED_KEY, true);
    }
    fillOnvifForm(device, {
      forceEvents: tab === "events",
      loadEvents: options.loadEvents
    });
  }

  function defaultOnvifDetailTab(device) {
    return device ? "events" : "edit";
  }

  function switchOnvifDetailTab(tab) {
    if (!ONVIF_DETAIL_TABS.includes(tab)) return;
    state.onvifDetailTab = tab;
    if (tab === "capabilities") {
      state.onvifCapabilitiesExpanded = true;
      saveBooleanSetting(ONVIF_CAPABILITIES_EXPANDED_KEY, true);
    }
    renderOnvifDevices();
    if (tab === "events" && state.onvifEditingId) guarded(() => loadOnvifEvents(state.onvifEditingId, { forceRanges: true }));
  }

  function renderOnvifDetailHeader(device) {
    if (!els.onvifDetailTitle || !els.onvifDetailMeta) return;
    els.onvifDetailMeta.innerHTML = "";

    if (!device) {
      els.onvifDetailTitle.textContent = tr("onvifDevice", "ONVIF устройство");
      els.onvifDetailMeta.textContent = tr("deviceNotSelected", "Устройство не выбрано");
      return;
    }

    const streams = Array.isArray(device.sourceStreams) ? device.sourceStreams.filter(Boolean) : [];
    els.onvifDetailTitle.textContent = device.name || streams[0] || device.host || tr("onvifDevice", "ONVIF устройство");
    const endpoint = `${device.host || "-"}:${device.port || 80}${device.path || ""}`;
    els.onvifDetailMeta.appendChild(document.createTextNode(endpoint));

    if (streams.length > 0) {
      els.onvifDetailMeta.appendChild(document.createTextNode(" · "));
      streams.forEach((stream, index) => {
        if (index > 0) els.onvifDetailMeta.appendChild(document.createTextNode(", "));
        const link = document.createElement("a");
        link.href = "#main";
        link.className = "onvif-stream-link";
        link.dataset.onvifOpenStream = stream;
        link.textContent = stream;
        link.title = tr("openStreamNamed", "Открыть поток {name}", { name: stream });
        els.onvifDetailMeta.appendChild(link);
      });
    }
  }

  async function loadOnvifEventCollectors() {
    state.onvifEventCollectorsLoading = true;
    renderOnvifEventCollectors();
    try {
      const data = await api("/api/onvif/events/subscriptions");
      applyOnvifEventCollectorsPayload(data);
    } finally {
      state.onvifEventCollectorsLoading = false;
      renderOnvifEventCollectors();
      renderOnvifDevices();
    }
  }

  async function loadOnvifAgentCollectors() {
    if (!els.onvifAgentCollectors) return;

    state.onvifAgentCollectorsLoading = true;
    state.onvifAgentCollectorsError = null;
    renderOnvifAgentCollectors();

    try {
      if (!licenseFeatureEnabled("edge_agent")) {
        state.onvifAgentCollectors = [];
        return;
      }

      const [agentsData, streamsData] = await Promise.all([
        api("/api/agents"),
        api("/api/streams").catch(() => ({ streams: state.streams || [] }))
      ]);
      const agents = Array.isArray(agentsData.agents) ? agentsData.agents : [];
      const streams = Array.isArray(streamsData.streams) ? streamsData.streams : state.streams || [];

      state.agents = agents;
      state.onvifAgentCollectors = onvifAgentCollectorRows(agents, streams);
      clampOnvifAgentCollectorsPage();
    } catch (error) {
      state.onvifAgentCollectors = [];
      state.onvifAgentCollectorsError = error.message || String(error);
      clampOnvifAgentCollectorsPage(0);
    } finally {
      state.onvifAgentCollectorsLoading = false;
      renderOnvifAgentCollectors();
    }
  }

  function onvifAgentCollectorRows(agents, streams) {
    const streamByAgentCamera = new Map();

    for (const stream of Array.isArray(streams) ? streams : []) {
      const push = stream && stream.push ? stream.push : null;
      if (!push || push.publisherKind !== "agent" || !push.agentId || !push.agentCameraId) continue;
      streamByAgentCamera.set(`${push.agentId}:${push.agentCameraId}`, stream);
    }

    const rows = [];
    for (const agent of Array.isArray(agents) ? agents : []) {
      const runtime = agent && agent.runtime ? agent.runtime : {};
      const metrics = runtime.metrics || {};
      const statuses = Array.isArray(metrics.onvif) ? metrics.onvif : [];

      for (const status of statuses) {
        if (!status || typeof status !== "object") continue;
        const cameraId = status.cameraId || status.agentCameraId || "";
        const stream = streamByAgentCamera.get(`${agent.id}:${cameraId}`) || null;
        rows.push({
          agent,
          status,
          cameraId,
          cameraName: status.cameraName || cameraId,
          stream
        });
      }
    }

    return rows.sort((left, right) => {
      const leftAgent = (left.agent && (left.agent.name || left.agent.id)) || "";
      const rightAgent = (right.agent && (right.agent.name || right.agent.id)) || "";
      return leftAgent.localeCompare(rightAgent) ||
        String(left.cameraName || "").localeCompare(String(right.cameraName || ""));
    });
  }

  function applyOnvifEventCollectorsPayload(payload) {
    const collectors = Array.isArray(payload && payload.collectors) ? payload.collectors : [];
    state.onvifEventCollectors = collectors;
    state.onvifEventCollectorsSummary = {
      total: Number(payload && payload.total) || collectors.length,
      running: Number(payload && payload.running) || 0,
      desired: Number(payload && payload.desired) || 0
    };
    clampOnvifEventCollectorsPage();
    pruneOnvifEventCollectorSelection();
  }

  function renderOnvifDevices() {
    renderOnvifSections();
    els.onvifDevices.innerHTML = "";
    renderOnvifPagination();
    renderOnvifListStatus();
    renderOnvifScanSummary();
    renderOnvifSelection();
    renderOnvifWorkspaceState();
    renderOnvifCapabilitiesPanelState();
    const device = selectedOnvifDevice();
    ensureActiveOnvifCapability(device);
    renderOnvifCapabilities(device);
    renderOnvifCapabilityWorkbench(device);
    renderOnvifEventsPanel(device);
    updateOnvifFormButtons();
    renderOnvifEditorState();

    if (state.onvifDevices.length === 0) {
      const row = document.createElement("tr");
      const cell = document.createElement("td");
      cell.colSpan = 8;
      cell.className = "empty-cell";
      cell.textContent = state.onvifFilter.trim()
        ? tr("noResultsForFilter", "По фильтру ничего не найдено")
        : tr("noOnvifDevices", "ONVIF устройств нет");
      row.appendChild(cell);
      els.onvifDevices.appendChild(row);
      updateOnvifColumnScrollTops();
      return;
    }

    for (const device of state.onvifDevices) {
      els.onvifDevices.appendChild(onvifDeviceRow(device));
    }
    updateOnvifColumnScrollTops();
  }

  function renderOnvifEventCollectors() {
    const collectors = state.onvifEventCollectors;
    clampOnvifEventCollectorsPage(collectors.length);
    const pageCollectors = pagedOnvifEventCollectors(collectors);
    const busy = state.onvifEventCollectorsLoading || state.onvifEventCollectorsBusy;
    const summary = state.onvifEventCollectorsSummary || {};
    const selectedCount = state.onvifSelection.size;

    if (els.onvifCollectorsSummary) {
      const suffix = state.onvifEventCollectorsLoading
        ? ` · ${tr("loading", "загрузка")}`
        : state.onvifEventCollectorsBusy
          ? ` · ${tr("operationInProgress", "операция выполняется")}`
          : "";
      els.onvifCollectorsSummary.textContent =
        tr("onvifCollectorsSummary", "Всего: {total}, запущено: {running}, включено в конфиге: {desired}, выбрано: {selected}{suffix}", {
          total: summary.total || collectors.length,
          running: summary.running || 0,
          desired: summary.desired || 0,
          selected: selectedCount,
          suffix
        });
    }

    renderOnvifEventCollectorsPagination(collectors.length, busy);

    if (els.refreshOnvifCollectors) els.refreshOnvifCollectors.disabled = busy;
    if (els.stopSelectedOnvifCollectors) els.stopSelectedOnvifCollectors.disabled = selectedCount === 0 || busy;
    if (els.stopAllOnvifCollectors) els.stopAllOnvifCollectors.disabled = collectors.length === 0 || busy;
    renderOnvifSelection();

    if (!els.onvifCollectors) return;

    els.onvifCollectors.innerHTML = "";
    if (collectors.length === 0) {
      const row = document.createElement("tr");
      const cell = document.createElement("td");
      cell.colSpan = 8;
      cell.className = "empty-cell";
      cell.textContent = state.onvifEventCollectorsLoading
        ? tr("loadingEventCollectors", "Загрузка сборщиков событий...")
        : tr("noActiveEventCollectors", "Активных или включённых сборщиков событий нет");
      row.appendChild(cell);
      els.onvifCollectors.appendChild(row);
      return;
    }

    for (const collector of pageCollectors) {
      els.onvifCollectors.appendChild(onvifEventCollectorRow(collector, busy));
    }
  }

  function renderOnvifAgentCollectors() {
    if (!els.onvifAgentCollectors) return;

    const rows = state.onvifAgentCollectors || [];
    clampOnvifAgentCollectorsPage(rows.length);
    const pageRows = pagedOnvifAgentCollectors(rows);
    const running = rows.filter((row) => row.status && row.status.running === true).length;
    const errors = rows.filter((row) => agentOnvifStatusHasError(row.status)).length;
    const suffix = state.onvifAgentCollectorsLoading
      ? ` · ${tr("loading", "загрузка")}`
      : state.onvifAgentCollectorsError
        ? ` · ${tr("error", "error")}: ${state.onvifAgentCollectorsError}`
        : "";

    if (els.onvifAgentCollectorsSummary) {
      els.onvifAgentCollectorsSummary.textContent = licenseFeatureEnabled("edge_agent")
        ? tr("agentOnvifCollectorsSummary", "Всего: {total}, запущено: {running}, ошибок: {errors}{suffix}", {
            total: rows.length,
            running,
            errors,
            suffix
          })
        : tr("edgeAgentDisabledByLicense", "SesameAgent отключён лицензией");
    }

    if (els.refreshOnvifAgentCollectors) {
      els.refreshOnvifAgentCollectors.disabled = state.onvifAgentCollectorsLoading;
    }
    renderOnvifAgentCollectorsPagination(rows.length, state.onvifAgentCollectorsLoading);

    els.onvifAgentCollectors.innerHTML = "";

    if (!licenseFeatureEnabled("edge_agent")) {
      appendOnvifAgentCollectorsEmpty(tr("edgeAgentDisabledByLicense", "SesameAgent отключён лицензией"));
      return;
    }

    if (state.onvifAgentCollectorsLoading && rows.length === 0) {
      appendOnvifAgentCollectorsEmpty(tr("loadingAgentOnvifCollectors", "Загрузка agent ONVIF collector-ов..."));
      return;
    }

    if (state.onvifAgentCollectorsError && rows.length === 0) {
      appendOnvifAgentCollectorsEmpty(state.onvifAgentCollectorsError);
      return;
    }

    if (rows.length === 0) {
      appendOnvifAgentCollectorsEmpty(tr("noAgentOnvifCollectors", "Agent ONVIF collector-ов нет"));
      return;
    }

    for (const row of pageRows) {
      els.onvifAgentCollectors.appendChild(onvifAgentCollectorRow(row));
    }
  }

  function appendOnvifAgentCollectorsEmpty(message) {
    const row = document.createElement("tr");
    const cell = document.createElement("td");
    cell.colSpan = 8;
    cell.className = "empty-cell";
    cell.textContent = message;
    row.appendChild(cell);
    els.onvifAgentCollectors.appendChild(row);
  }

  function onvifAgentCollectorRow(rowData) {
    const row = document.createElement("tr");
    const agent = rowData.agent || {};
    const status = rowData.status || {};
    row.dataset.agentId = agent.id || "";
    row.dataset.agentCameraId = rowData.cameraId || "";

    const agentCell = document.createElement("td");
    const agentLink = document.createElement("a");
    agentLink.href = "#agents";
    agentLink.className = "onvif-stream-link";
    agentLink.dataset.onvifOpenAgent = agent.id || "";
    agentLink.textContent = agent.name || agent.id || "-";
    agentCell.appendChild(agentLink);
    const agentMeta = document.createElement("small");
    agentMeta.textContent = [
      agent.id,
      agent.status,
      agent.version,
      agent.lastSeenAt ? `${tr("lastSeen", "Last seen")} ${formatIsoDateTime(agent.lastSeenAt)}` : ""
    ].filter(Boolean).join(" · ");
    agentCell.appendChild(agentMeta);
    row.appendChild(agentCell);

    appendOnvifAgentTextCell(row, rowData.cameraName || rowData.cameraId || "-", rowData.cameraId || "");

    const streamCell = document.createElement("td");
    if (rowData.stream && rowData.stream.name) {
      const link = document.createElement("a");
      link.href = "#main";
      link.className = "onvif-stream-link";
      link.dataset.onvifOpenStream = rowData.stream.name;
      link.textContent = rowData.stream.name;
      link.title = tr("openStreamNamed", "Открыть поток {name}", { name: rowData.stream.name });
      streamCell.appendChild(link);
      const requested = rowData.stream.push && rowData.stream.push.onvifEventsRequested === true;
      const meta = document.createElement("small");
      meta.textContent = requested
        ? tr("eventsRequested", "события включены")
        : tr("eventsNotRequested", "события не включены для потока");
      streamCell.appendChild(meta);
    } else {
      streamCell.textContent = "-";
    }
    row.appendChild(streamCell);

    const statusCell = document.createElement("td");
    const statusWrap = document.createElement("div");
    statusWrap.className = "onvif-collector-state";
    statusWrap.appendChild(onvifAgentStatusBadge(status));
    const summary = agentOnvifStatusSummary(status);
    if (summary) {
      const small = document.createElement("small");
      small.textContent = summary;
      statusWrap.appendChild(small);
    }
    statusCell.appendChild(statusWrap);
    row.appendChild(statusCell);

    appendOnvifAgentTextCell(row, status.mode || "-", status.subscriptionUrl || "");
    appendOnvifAgentTextCell(row, onvifAgentCollectorCounters(status));
    appendOnvifAgentTextCell(row, onvifAgentCollectorLastActivity(status));
    appendOnvifAgentTextCell(row, status.lastError || status.fallbackReason || "-");

    return row;
  }

  function appendOnvifAgentTextCell(row, value, detail = "") {
    const cell = document.createElement("td");
    cell.textContent = value == null || value === "" ? "-" : String(value);
    if (detail) {
      const small = document.createElement("small");
      small.textContent = detail;
      cell.appendChild(small);
    }
    row.appendChild(cell);
    return cell;
  }

  function onvifAgentStatusBadge(status) {
    const label = agentOnvifStateLabel(status) || "unknown";
    const span = document.createElement("span");
    span.className = `onvif-status ${agentOnvifStatusClass(status)}`;
    span.textContent = label;
    return span;
  }

  function agentOnvifStatusClass(status) {
    if (!status || typeof status !== "object") return "is-warn";
    if (agentOnvifStatusHasError(status)) return "is-bad";
    if (status.running === true) return "is-good";
    return "is-warn";
  }

  function agentOnvifStatusHasError(status) {
    return Boolean(status && (status.lastError || status.state === "polling_error" || status.state === "error"));
  }

  function onvifAgentCollectorCounters(status) {
    return tr("agentOnvifCollectorCounters", "получено {received}, отправлено {sent}, в очереди {queued}", {
      received: Number(status && status.eventsReceived) || 0,
      sent: Number(status && status.eventsSent) || 0,
      queued: Number(status && status.eventsQueued) || 0
    });
  }

  function onvifAgentCollectorLastActivity(status) {
    const values = [
      status && status.lastEventAt ? `${tr("lastEvent", "last event")} ${formatIsoDateTime(status.lastEventAt)}` : "",
      status && status.lastPollAt ? `${tr("lastPoll", "last poll")} ${formatIsoDateTime(status.lastPollAt)}` : "",
      status && status.lastStatusAt ? `${tr("status", "Статус")} ${formatIsoDateTime(status.lastStatusAt)}` : "",
      status && status.pulls != null ? `polls ${status.pulls}` : "",
      status && status.notifications != null ? `notifications ${status.notifications}` : ""
    ].filter(Boolean);

    return values.length > 0 ? values.join(" · ") : "-";
  }

  function pagedOnvifAgentCollectors(rows = state.onvifAgentCollectors) {
    const start = (state.onvifAgentCollectorsPage - 1) * state.onvifAgentCollectorsPageSize;
    return rows.slice(start, start + state.onvifAgentCollectorsPageSize);
  }

  function totalOnvifAgentCollectorsPages(count = state.onvifAgentCollectors.length) {
    return Math.max(1, Math.ceil(count / state.onvifAgentCollectorsPageSize));
  }

  function clampOnvifAgentCollectorsPage(count = state.onvifAgentCollectors.length) {
    const pages = totalOnvifAgentCollectorsPages(count);
    state.onvifAgentCollectorsPage = Math.min(Math.max(state.onvifAgentCollectorsPage, 1), pages);
  }

  function renderOnvifAgentCollectorsPagination(count, busy) {
    const pages = totalOnvifAgentCollectorsPages(count);
    const hasRows = count > 0;
    const start = hasRows ? (state.onvifAgentCollectorsPage - 1) * state.onvifAgentCollectorsPageSize + 1 : 0;
    const end = hasRows ? Math.min(count, state.onvifAgentCollectorsPage * state.onvifAgentCollectorsPageSize) : 0;

    if (els.onvifAgentCollectorsPaginationInfo) {
      els.onvifAgentCollectorsPaginationInfo.textContent = tr("paginationInfo", "{start}-{end} из {count} · стр. {page}/{pages}", {
        start,
        end,
        count,
        page: state.onvifAgentCollectorsPage,
        pages
      });
    }
    if (els.firstOnvifAgentCollectorsPage) els.firstOnvifAgentCollectorsPage.disabled = !hasRows || state.onvifAgentCollectorsPage <= 1 || busy;
    if (els.prevOnvifAgentCollectorsPage) els.prevOnvifAgentCollectorsPage.disabled = !hasRows || state.onvifAgentCollectorsPage <= 1 || busy;
    if (els.nextOnvifAgentCollectorsPage) els.nextOnvifAgentCollectorsPage.disabled = !hasRows || state.onvifAgentCollectorsPage >= pages || busy;
    if (els.lastOnvifAgentCollectorsPage) els.lastOnvifAgentCollectorsPage.disabled = !hasRows || state.onvifAgentCollectorsPage >= pages || busy;
    if (els.onvifAgentCollectorsPageSize) els.onvifAgentCollectorsPageSize.value = String(state.onvifAgentCollectorsPageSize);
  }

  function pagedOnvifEventCollectors(collectors = state.onvifEventCollectors) {
    const start = (state.onvifEventCollectorsPage - 1) * state.onvifEventCollectorsPageSize;
    return collectors.slice(start, start + state.onvifEventCollectorsPageSize);
  }

  function totalOnvifEventCollectorsPages(count = state.onvifEventCollectors.length) {
    return Math.max(1, Math.ceil(count / state.onvifEventCollectorsPageSize));
  }

  function clampOnvifEventCollectorsPage(count = state.onvifEventCollectors.length) {
    const pages = totalOnvifEventCollectorsPages(count);
    state.onvifEventCollectorsPage = Math.min(Math.max(state.onvifEventCollectorsPage, 1), pages);
  }

  function renderOnvifEventCollectorsPagination(count, busy) {
    const pages = totalOnvifEventCollectorsPages(count);
    const hasRows = count > 0;
    const start = hasRows ? (state.onvifEventCollectorsPage - 1) * state.onvifEventCollectorsPageSize + 1 : 0;
    const end = hasRows ? Math.min(count, state.onvifEventCollectorsPage * state.onvifEventCollectorsPageSize) : 0;

    if (els.onvifCollectorsPaginationInfo) {
      els.onvifCollectorsPaginationInfo.textContent = tr("paginationInfo", "{start}-{end} из {count} · стр. {page}/{pages}", {
        start,
        end,
        count,
        page: state.onvifEventCollectorsPage,
        pages
      });
    }
    if (els.firstOnvifCollectorsPage) els.firstOnvifCollectorsPage.disabled = !hasRows || state.onvifEventCollectorsPage <= 1 || busy;
    if (els.prevOnvifCollectorsPage) els.prevOnvifCollectorsPage.disabled = !hasRows || state.onvifEventCollectorsPage <= 1 || busy;
    if (els.nextOnvifCollectorsPage) els.nextOnvifCollectorsPage.disabled = !hasRows || state.onvifEventCollectorsPage >= pages || busy;
    if (els.lastOnvifCollectorsPage) els.lastOnvifCollectorsPage.disabled = !hasRows || state.onvifEventCollectorsPage >= pages || busy;
    if (els.onvifCollectorsPageSize) els.onvifCollectorsPageSize.value = String(state.onvifEventCollectorsPageSize);
  }

  function onvifEventCollectorRow(collector, busy) {
    const row = document.createElement("tr");
    const id = collector.deviceId || "";
    row.dataset.onvifCollectorId = id;
    row.tabIndex = 0;
    row.setAttribute("role", "button");
    if (id && id === state.onvifEditingId && state.onvifView === "detail") row.classList.add("is-active");

    const selectCell = document.createElement("td");
    selectCell.className = "select-col";
    const checkbox = document.createElement("input");
    checkbox.type = "checkbox";
    checkbox.checked = state.onvifEventCollectorSelection.has(id);
    checkbox.disabled = busy;
    checkbox.dataset.onvifCollectorSelect = id;
    checkbox.setAttribute("aria-label", tr("selectCollectorNamed", "Выбрать сборщик {name}", { name: collector.deviceName || id }));
    selectCell.appendChild(checkbox);
    row.appendChild(selectCell);

    appendOnvifCollectorTextCell(row, onvifCollectorDeviceLabel(collector), {
      title: onvifCollectorDeviceEndpoint(collector),
      className: "onvif-collector-device-cell"
    });
    appendOnvifCollectorTextCell(row, collector.eventsXaddr || "-", {
      className: "onvif-collector-endpoint-cell"
    });

    const streamsCell = document.createElement("td");
    streamsCell.className = "onvif-collector-stream-cell";
    appendOnvifCollectorStreamLinks(streamsCell, collector);
    row.appendChild(streamsCell);

    appendOnvifCollectorTextCell(row, collector.eventsEnabled ? "enabled" : "off", {
      className: "onvif-collector-config-cell"
    });

    const statusCell = document.createElement("td");
    statusCell.className = "onvif-collector-status-cell";
    const statusWrap = document.createElement("div");
    statusWrap.className = "onvif-collector-state";
    statusWrap.appendChild(onvifCollectorStatusBadge(collector));
    const statusDetail = onvifCollectorStatusDetail(collector);
    if (statusDetail) {
      const detail = document.createElement("small");
      detail.textContent = statusDetail;
      statusWrap.appendChild(detail);
    }
    statusCell.appendChild(statusWrap);
    row.appendChild(statusCell);

    const eventsCell = document.createElement("td");
    eventsCell.className = "onvif-collector-events-cell";
    eventsCell.textContent = onvifCollectorCounters(collector);
    row.appendChild(eventsCell);

    const actionCell = document.createElement("td");
    actionCell.className = "onvif-row-actions";
    const start = document.createElement("button");
    start.type = "button";
    start.textContent = tr("startAction", "Запустить");
    start.dataset.onvifCollectorAction = "start";
    start.dataset.onvifCollectorId = id;
    start.disabled = busy || (collector.eventsEnabled === true && onvifCollectorRunning(collector));
    actionCell.appendChild(start);
    const stop = document.createElement("button");
    stop.type = "button";
    stop.textContent = tr("stopAction", "Остановить");
    stop.dataset.onvifCollectorAction = "stop";
    stop.dataset.onvifCollectorId = id;
    stop.disabled = busy || (collector.eventsEnabled !== true && onvifCollectorState(collector) === "stopped");
    actionCell.appendChild(stop);
    row.appendChild(actionCell);

    return row;
  }

  function appendOnvifCollectorTextCell(row, value, options = {}) {
    const cell = document.createElement("td");
    cell.textContent = value;
    if (options.title) cell.title = options.title;
    if (options.className) cell.className = options.className;
    row.appendChild(cell);
    return cell;
  }

  function appendOnvifCollectorStreamLinks(cell, collector) {
    const streams = Array.isArray(collector.sourceStreams)
      ? collector.sourceStreams.filter(Boolean)
      : [];
    if (streams.length === 0) {
      cell.textContent = "-";
      return;
    }

    const links = document.createElement("div");
    links.className = "onvif-collector-stream-links";
    for (const stream of streams) {
      const link = document.createElement("a");
      link.href = "#";
      link.className = "onvif-stream-link";
      link.dataset.onvifOpenStream = stream;
      link.textContent = stream;
      link.title = tr("openStreamNamed", "Открыть поток {name}", { name: stream });
      links.appendChild(link);
    }
    cell.appendChild(links);
  }

  function onvifCollectorDeviceLabel(collector) {
    return collector.deviceName || collector.deviceId || "-";
  }

  function onvifCollectorDeviceEndpoint(collector) {
    const endpoint = `${collector.host || "-"}:${collector.port || 80}${collector.path || ""}`;
    return endpoint;
  }

  function onvifCollectorState(collector) {
    const subscription = collector && collector.subscription && typeof collector.subscription === "object"
      ? collector.subscription
      : {};
    return subscription.state || "stopped";
  }

  function onvifCollectorRunning(collector) {
    const subscription = collector && collector.subscription && typeof collector.subscription === "object"
      ? collector.subscription
      : {};
    return subscription.running === true;
  }

  function onvifCollectorStatusBadge(collector) {
    const supported = collector.supported !== false && collector.pullPointSupported !== false && Boolean(collector.eventsXaddr);
    const stateName = onvifCollectorDisplayState(collector, supported);
    const status = stateName === "running" || stateName === "on" ? "good" : stateName === "error" ? "bad" : "warn";

    return onvifFilterBadge({
      status,
      text: stateName,
      title: tr("eventsStateTitle", "События: {state}", { state: stateName }),
      filter: `events:${stateName}`,
      label: tr("eventsStateLabel", "события {state}", { state: stateName })
    });
  }

  function onvifCollectorDisplayState(collector, supported) {
    if (collector && collector.eventsEnabled !== true) return "off";
    if (!supported) return "error";
    if (onvifCollectorRunning(collector)) return "running";

    switch (onvifCollectorState(collector)) {
      case "error":
        return "error";
      case "stopped":
        return "stopped";
      case "off":
        return "off";
      case "running":
        return "running";
      default:
        return "on";
    }
  }

  function onvifCollectorStatusDetail(collector) {
    const subscription = collector && collector.subscription && typeof collector.subscription === "object"
      ? collector.subscription
      : {};
    if (subscription.lastError) return subscription.lastError;
    if (subscription.lastPullAt) return `pull ${formatIsoDateTime(subscription.lastPullAt)}`;
    if (subscription.connectedAt) return `connected ${formatIsoDateTime(subscription.connectedAt)}`;
    return "";
  }

  function onvifCollectorCounters(collector) {
    const subscription = collector && collector.subscription && typeof collector.subscription === "object"
      ? collector.subscription
      : {};
    const received = Number(subscription.received) || 0;
    const stored = Number(subscription.stored) || 0;
    const dropped = Number(subscription.droppedRepeats) || 0;
    const last = subscription.lastEventAt ? ` · ${formatIsoDateTime(subscription.lastEventAt)}` : "";
    return tr("onvifCollectorCounters", "получено {received}, сохранено {stored}, пропущено {dropped}{last}", {
      received,
      stored,
      dropped,
      last
    });
  }

  function onvifDeviceRow(device) {
    const row = document.createElement("tr");
    row.dataset.onvifId = device.id || "";
    row.tabIndex = 0;
    row.setAttribute("role", "button");
    if (device.id === state.onvifEditingId) row.classList.add("is-active");

    const selectCell = document.createElement("td");
    selectCell.className = "select-col";
    const checkbox = document.createElement("input");
    checkbox.type = "checkbox";
    checkbox.checked = state.onvifSelection.has(device.id);
    checkbox.dataset.onvifSelect = device.id || "";
    checkbox.setAttribute("aria-label", tr("selectNamed", "Выбрать {name}", { name: device.name || device.host || device.id }));
    selectCell.appendChild(checkbox);
    row.appendChild(selectCell);

    appendOnvifTextCell(row, onvifDeviceLabel(device), "onvif-device-name-cell", tr("nameOrUrl", "Название / URL"));
    appendOnvifTextCell(row, device.username || "-", "onvif-device-login-cell", "Login");
    appendOnvifTextCell(
      row,
      [device.manufacturer, device.model].filter(Boolean).join(" ") || "-",
      "onvif-device-model-cell",
      tr("model", "Модель")
    );

    const statusCell = document.createElement("td");
    statusCell.dataset.label = tr("status", "Статус");
    statusCell.appendChild(onvifStatusBadges(device));
    row.appendChild(statusCell);

    const eventsCell = document.createElement("td");
    eventsCell.dataset.label = tr("events", "События");
    appendOnvifDeviceEventState(eventsCell, device);
    row.appendChild(eventsCell);

    const capabilitiesCell = document.createElement("td");
    capabilitiesCell.dataset.label = tr("capabilities", "Возможности");
    capabilitiesCell.appendChild(onvifCapabilitiesBadge(device));
    row.appendChild(capabilitiesCell);

    const streamsCell = document.createElement("td");
    streamsCell.dataset.label = tr("streams", "Потоки");
    appendOnvifDeviceStreamLinks(streamsCell, device);
    row.appendChild(streamsCell);

    return row;
  }

  function appendOnvifTextCell(row, value, className = "", label = "") {
    const cell = document.createElement("td");
    if (className) cell.className = className;
    if (label) cell.dataset.label = label;
    cell.textContent = value == null || value === "" ? "-" : String(value);
    row.appendChild(cell);
    return cell;
  }

  function appendOnvifDeviceEventState(cell, device) {
    const collector = onvifCollectorForDevice(device);
    const wrap = document.createElement("div");
    wrap.className = "onvif-collector-state";
    wrap.appendChild(onvifCollectorStatusBadge(collector));
    cell.appendChild(wrap);
  }

  function onvifCollectorForDevice(device) {
    const id = device && device.id ? device.id : "";
    const collector = state.onvifEventCollectors.find((item) => item.deviceId === id);
    if (collector) return collector;
    const enabled = device && device.eventsEnabled === true;
    return {
      deviceId: id,
      deviceName: device ? device.name : "",
      host: device ? device.host : "",
      port: device ? device.port : 80,
      path: device ? device.path : "/onvif/device_service",
      eventsEnabled: enabled,
      eventsXaddr: onvifEventsXaddr(device) || "",
      supported: enabled ? onvifEventsSupported(device) : true,
      pullPointSupported: enabled ? onvifEventsSupported(device) : true,
      subscription: {
        state: enabled ? "stopped" : "off",
        running: false
      }
    };
  }

  function appendOnvifDeviceStreamLinks(cell, device) {
    const streams = Array.isArray(device.sourceStreams) ? device.sourceStreams.filter(Boolean) : [];
    if (streams.length === 0) {
      cell.textContent = "-";
      return;
    }

    const links = document.createElement("div");
    links.className = "onvif-collector-stream-links";
    for (const stream of streams) {
      const link = document.createElement("a");
      link.href = "#main";
      link.className = "onvif-stream-link";
      link.dataset.onvifOpenStream = stream;
      link.textContent = stream;
      link.title = tr("openStreamNamed", "Открыть поток {name}", { name: stream });
      links.appendChild(link);
    }
    cell.appendChild(links);
  }

  function onvifDeviceLabel(device) {
    const url = `${device.host || "-"}:${device.port || 80}${device.path || ""}`;
    const streamLabel = onvifDeviceStreamLabel(device);
    const label = device.name || streamLabel;
    return label ? `${label} · ${url}` : url;
  }

  function onvifDeviceStreamLabel(device) {
    const streams = Array.isArray(device.sourceStreams) ? device.sourceStreams.filter(Boolean) : [];
    if (streams.length === 0) return "";
    return streams.length === 1 ? streams[0] : `${streams[0]} +${streams.length - 1}`;
  }

  function onvifStatusText(device) {
    if (device.lastStatus === "ok") return device.lastCheckedAt ? `ok · ${device.lastCheckedAt}` : "ok";
    if (device.lastStatus === "error") return device.lastError || "error";
    return tr("notChecked", "не проверено");
  }

  function onvifStatusBadges(device) {
    const wrap = document.createElement("div");
    wrap.className = "onvif-status-tags";
    wrap.appendChild(onvifDeviceStatusBadge(device));
    return wrap;
  }

  function onvifDeviceStatusBadge(device) {
    const status = device.lastStatus === "ok" ? "good" : device.lastStatus === "error" ? "bad" : "warn";
    return onvifFilterBadge({
      status,
      text: device.lastStatus === "ok" ? "ok" : device.lastStatus === "error" ? "error" : "?",
      title: onvifStatusText(device),
      filter: device.lastStatus === "ok" ? "status:ok" : device.lastStatus === "error" ? "status:error" : "status:unchecked",
      label: tr("deviceStatus", "статус устройства")
    });
  }

  function onvifCapabilitiesSummary(device) {
    const names = onvifCapabilityNames(device);
    if (names.length > 0) return names.join(", ");
    if (device.capabilitiesStatus === "error") return "error";
    return tr("notChecked", "не проверено");
  }

  function onvifCapabilitiesBadge(device) {
    const names = onvifCapabilityNames(device);
    const status = device.capabilitiesStatus === "ok" ? "good" : device.capabilitiesStatus === "error" ? "bad" : "warn";
    return onvifFilterBadge({
      status,
      text: names.length > 0 ? `${names.length}` : device.capabilitiesStatus === "error" ? "error" : "?",
      title: onvifCapabilitiesSummary(device),
      filter: device.capabilitiesStatus === "ok"
        ? "capabilities:ok"
        : device.capabilitiesStatus === "error"
          ? "capabilities:error"
          : "capabilities:unchecked",
      label: tr("capabilities", "возможности")
    });
  }

  function onvifFilterBadge({ status, text, title, filter, label }) {
    const badge = document.createElement("button");
    badge.type = "button";
    badge.className = `onvif-status onvif-status-filter is-${status}${onvifFilterActive(filter) ? " is-active" : ""}`;
    badge.textContent = text;
    badge.title = tr("filterBadgeTitle", "{title}. Нажмите, чтобы фильтровать: {filter}", { title, filter });
    badge.dataset.onvifFilter = filter;
    badge.dataset.onvifFilterLabel = label || filter;
    return badge;
  }

  function onvifFilterActive(filter) {
    return state.onvifFilter.trim().toLowerCase() === String(filter || "").toLowerCase();
  }

  function onvifCapabilityNames(device) {
    const capabilities = device && device.capabilities && typeof device.capabilities === "object" ? device.capabilities : {};
    return Object.keys(capabilities)
      .filter((key) => capabilities[key] && capabilities[key].available !== false)
      .sort();
  }

  function selectedOnvifDevice() {
    if (!state.onvifEditingId) {
      return state.onvifSelectedDevice && !state.onvifSelectedDevice.id
        ? state.onvifSelectedDevice
        : null;
    }

    return state.onvifDevices.find((device) => device.id === state.onvifEditingId) ||
      (state.onvifSelectedDevice && state.onvifSelectedDevice.id === state.onvifEditingId
        ? state.onvifSelectedDevice
        : null);
  }

  function ensureActiveOnvifCapability(device) {
    if (!device) {
      state.onvifActiveCapability = null;
      return;
    }

    const names = onvifCapabilityNames(device);
    if (names.length === 0) {
      state.onvifActiveCapability = null;
      return;
    }

    if (!state.onvifActiveCapability || !names.includes(state.onvifActiveCapability)) {
      state.onvifActiveCapability = state.onvifDetailTab === "events" && names.includes("events")
        ? "events"
        : names.find((name) => name !== "events") || names[0];
    }
  }

  function renderOnvifCapabilities(device) {
    if (!els.onvifCapabilities) return;
    els.onvifCapabilities.innerHTML = "";

    if (!device) {
      els.onvifCapabilities.textContent = tr("deviceNotSelected", "Устройство не выбрано");
      return;
    }

    const meta = document.createElement("div");
    meta.className = "onvif-capability-meta";
    const status = device.capabilitiesStatus || tr("notChecked", "не проверено");
    const checkedAt = device.capabilitiesCheckedAt ? ` · ${device.capabilitiesCheckedAt}` : "";
    meta.textContent = tr("statusLine", "Статус: {status}{suffix}", { status, suffix: checkedAt });
    if (device.capabilitiesError) meta.title = device.capabilitiesError;
    els.onvifCapabilities.appendChild(meta);

    const names = onvifCapabilityNames(device);
    if (names.length === 0) {
      const empty = document.createElement("div");
      empty.className = "muted-text";
      empty.textContent = device.capabilitiesError || tr("capabilitiesCacheEmpty", "Кеш возможностей пуст");
      els.onvifCapabilities.appendChild(empty);
      return;
    }

    const list = document.createElement("div");
    list.className = "onvif-capability-list";
    for (const name of names) {
      const item = document.createElement("button");
      item.type = "button";
      item.className = "onvif-capability-item";
      if (name === state.onvifActiveCapability) item.classList.add("is-active");
      item.dataset.onvifCapability = name;
      const title = document.createElement("strong");
      title.textContent = name;
      item.appendChild(title);

      const value = document.createElement("span");
      value.textContent = capabilityDescription(device.capabilities[name]);
      item.appendChild(value);
      list.appendChild(item);
    }
    els.onvifCapabilities.appendChild(list);
  }

  function capabilityDescription(capability) {
    if (!capability || typeof capability !== "object") return "";
    const parts = [];
    if (capability.xaddr) parts.push(capability.xaddr);
    if (capability.features && typeof capability.features === "object") {
      const featureNames = Object.keys(capability.features).slice(0, 5);
      if (featureNames.length > 0) parts.push(featureNames.map((key) => `${key}: ${capability.features[key]}`).join(", "));
    }
    return parts.join(" · ") || "available";
  }

  function renderOnvifCapabilityWorkbench(device) {
    if (!els.onvifCapabilityWorkbench) return;
    els.onvifCapabilityWorkbench.innerHTML = "";

    if (!device) {
      els.onvifCapabilityWorkbench.appendChild(mutedBlock(tr("selectOnvifDevice", "Выберите ONVIF устройство.")));
      return;
    }

    const name = state.onvifActiveCapability;
    if (!name || !device.capabilities || !device.capabilities[name]) {
      els.onvifCapabilityWorkbench.appendChild(mutedBlock(tr("selectOnvifCapability", "Выберите ONVIF возможность, чтобы открыть доступные действия.")));
      return;
    }

    const capability = device.capabilities[name] || {};
    const head = document.createElement("div");
    head.className = "onvif-workbench-head";

    const title = document.createElement("div");
    const h4 = document.createElement("h4");
    h4.textContent = capabilityTitle(name);
    const subtitle = document.createElement("div");
    subtitle.className = "muted-text";
    subtitle.textContent = capabilitySubtitle(name, capability);
    title.append(h4, subtitle);
    head.appendChild(title);

    const actions = document.createElement("div");
    actions.className = "button-row";
    actions.appendChild(capabilityActionButton("copy-endpoint", tr("copyEndpoint", "Копировать endpoint"), !capability.xaddr));
    actions.appendChild(capabilityActionButton("refresh-capabilities", tr("refreshCapabilities", "Обновить возможности"), false));
    if (name === "device") actions.appendChild(capabilityActionButton("check-device", tr("checkDevice", "Проверить устройство"), false));
    head.appendChild(actions);
    els.onvifCapabilityWorkbench.appendChild(head);

    const grid = document.createElement("div");
    grid.className = "onvif-workbench-grid";
    grid.appendChild(infoTile("Endpoint", capability.xaddr || "-"));
    grid.appendChild(infoTile(tr("status", "Статус"), capability.available === false ? tr("unavailable", "недоступна") : tr("available", "доступна")));

    const features = capability.features && typeof capability.features === "object" ? capability.features : {};
    const featureKeys = Object.keys(features).sort();
    grid.appendChild(infoTile("Features", featureKeys.length > 0 ? `${featureKeys.length}` : "-"));
    grid.appendChild(infoTile(tr("device", "Устройство"), `${device.host}:${device.port || 80}`));
    els.onvifCapabilityWorkbench.appendChild(grid);

    if (name === "events") {
      const note = document.createElement("div");
      note.className = "onvif-workbench-note";
      note.textContent = tr("eventsCapabilityNote", "Для Events ниже доступна подписка PullPoint, пагинация журнала и очистка сохранённых событий.");
      els.onvifCapabilityWorkbench.appendChild(note);
    } else {
      const note = document.createElement("div");
      note.className = "onvif-workbench-note";
      note.textContent = capabilityUsageText(name);
      els.onvifCapabilityWorkbench.appendChild(note);
    }

    if (featureKeys.length > 0) {
      const table = document.createElement("div");
      table.className = "onvif-feature-table";
      for (const key of featureKeys) {
        const row = document.createElement("div");
        const label = document.createElement("span");
        label.textContent = key;
        const value = document.createElement("strong");
        value.textContent = String(features[key]);
        row.append(label, value);
        table.appendChild(row);
      }
      els.onvifCapabilityWorkbench.appendChild(table);
    }
  }

  function capabilityActionButton(action, label, disabled) {
    const button = document.createElement("button");
    button.type = "button";
    button.dataset.onvifCapabilityAction = action;
    if (action === "refresh-capabilities") {
      setRefreshIconButton(button, label);
    } else {
      button.textContent = label;
    }
    button.disabled = Boolean(disabled);
    return button;
  }

  function capabilityTitle(name) {
    const titles = {
      analytics: "Analytics",
      analyticsDevice: "Analytics Device",
      device: "Device service",
      deviceIO: "Device IO",
      events: "Events",
      imaging: "Imaging",
      media: "Media",
      media2: "Media2",
      ptz: "PTZ"
    };
    return titles[name] || name;
  }

  function capabilitySubtitle(name, capability) {
    const xaddr = capability && capability.xaddr ? capability.xaddr : tr("endpointMissing", "endpoint не указан");
    return `${name} · ${xaddr}`;
  }

  function capabilityUsageText(name) {
    const texts = {
      analytics: tr("capabilityUsageAnalytics", "Кеш показывает поддержку analytics rules/modules. Следующий прикладной сценарий здесь: чтение и изменение правил аналитики камеры."),
      analyticsDevice: tr("capabilityUsageAnalyticsDevice", "Кеш показывает поддержку analytics device service. Доступные операции зависят от модели камеры."),
      device: tr("capabilityUsageDevice", "Можно быстро перепроверить Device service и обновить паспорт устройства."),
      deviceIO: tr("capabilityUsageDeviceIo", "Кеш показывает входы/выходы устройства: audio/video sources и relay outputs."),
      imaging: tr("capabilityUsageImaging", "Кеш показывает Imaging endpoint. Через него обычно настраиваются параметры изображения камеры."),
      media: tr("capabilityUsageMedia", "Кеш показывает Media profiles/transport support. Это основа для RTSP/profile discovery."),
      media2: tr("capabilityUsageMedia2", "Кеш показывает Media2 service, если камера поддерживает новый media API."),
      ptz: tr("capabilityUsagePtz", "Кеш показывает PTZ endpoint. Управление PTZ можно добавить отдельным набором команд по этому endpoint.")
    };
    return texts[name] || tr("capabilityUsageDefault", "Для этой возможности сейчас доступен просмотр кеша и endpoint; прикладные команды можно добавить поверх этого API.");
  }

  function infoTile(label, value) {
    const tile = document.createElement("div");
    tile.className = "onvif-info-tile";
    const title = document.createElement("span");
    title.textContent = label;
    const content = document.createElement("strong");
    content.textContent = value == null || value === "" ? "-" : String(value);
    tile.append(title, content);
    return tile;
  }

  function mutedBlock(text) {
    const block = document.createElement("div");
    block.className = "muted-text";
    block.textContent = text;
    return block;
  }

  function renderOnvifEventsPanel(device) {
    if (!els.onvifEventsStatus || !els.onvifEventsList) return;
    const isEventsDetail = state.onvifView === "detail" && state.onvifDetailTab === "events";
    if (els.onvifEventsPanel) els.onvifEventsPanel.hidden = false;

    if (!device) {
      els.onvifEventsStatus.textContent = tr("selectCamera", "Выберите камеру");
      clearOnvifEventsList();
      renderOnvifEventTimeline(null);
      updateOnvifEventButtons(false);
      renderOnvifEventsPagination();
      syncOnvifTimelineLiveRendering();
      return;
    }

    const supported = onvifEventsSupported(device);
    if (!isEventsDetail) {
      updateOnvifEventButtons(supported);
      renderOnvifEventsPagination();
      syncOnvifTimelineLiveRendering();
      return;
    }

    const status = state.onvifEventsStatus && state.onvifEventsStatus.subscription
      ? state.onvifEventsStatus.subscription
      : {};
    const statusText = status.state || "stopped";
    const lastEvent = status.lastEventAt
      ? ` · ${tr("lastEventAt", "последнее событие {time}", { time: formatIsoDateTime(status.lastEventAt) })}`
      : "";
    const error = status.lastError ? ` · ${status.lastError}` : "";
    const eventsXaddr = onvifEventsXaddr(device) || (state.onvifEventsStatus && state.onvifEventsStatus.eventsXaddr);
    const received = Number(status.received) || 0;
    const stored = Number(status.stored) || 0;
    const dropped = Number(status.droppedRepeats) || 0;
    const pullInterval = status.pullIntervalMs || (state.onvifEventsStatus && state.onvifEventsStatus.pullIntervalMs);
    const filter = onvifEventsFilterBounds();
    const filterText = filter
      ? ` · ${tr("filterLower", "фильтр")} ${formatDateTime(filter.start)} - ${formatDateTime(filter.end)}`
      : "";
    els.onvifEventsStatus.textContent = supported
      ? tr("onvifEventsStatusLine", "Статус: {status}, получено: {received}, сохранено: {stored}, пропущено: {dropped}{pull}{lastEvent}{error}{filter}{endpoint}", {
          status: statusText,
          received,
          stored,
          dropped,
          pull: pullInterval ? ` · pull ${formatDurationSeconds(Number(pullInterval) / 1000)}` : "",
          lastEvent,
          error,
          filter: filterText,
          endpoint: eventsXaddr ? ` · ${eventsXaddr}` : ""
        })
      : tr("eventsPullPointNotFound", "Events/PullPoint не найдены в кеше возможностей");
    renderOnvifEventTimeline(device);
    renderOnvifEventsList(filter);

    updateOnvifEventButtons(supported);
    renderOnvifEventsPagination();
    syncOnvifTimelineLiveRendering();
  }

  function syncOnvifTimelineLiveRendering() {
    const enabled = Boolean(
      state.activePage === "onvif" &&
      state.onvifView === "detail" &&
      state.onvifDetailTab === "events" &&
      state.onvifEditingId
    );

    if (!enabled) {
      stopOnvifTimelineLiveRendering();
      return;
    }
    if (state.onvifTimelineRenderTimer) return;

    state.onvifTimelineRenderTimer = window.setInterval(() => {
      if (
        state.activePage !== "onvif" ||
        state.onvifView !== "detail" ||
        state.onvifDetailTab !== "events" ||
        !state.onvifEditingId
      ) {
        stopOnvifTimelineLiveRendering();
        return;
      }
      renderOnvifEventTimeline(selectedOnvifDevice());
    }, ONVIF_TIMELINE_LIVE_RENDER_MS);
  }

  function stopOnvifTimelineLiveRendering() {
    if (!state.onvifTimelineRenderTimer) return;
    window.clearInterval(state.onvifTimelineRenderTimer);
    state.onvifTimelineRenderTimer = null;
  }

  function renderOnvifEventsList(filter) {
    if (!els.onvifEventsList) return;

    const key = onvifEventsListKey(filter);
    if (state.onvifEventsLoading) {
      if (state.onvifEventsListKey === key && state.onvifEventsListSignature != null) return;
      clearOnvifEventsListState();
      els.onvifEventsList.textContent = tr("loadingEvents", "Загрузка событий...");
      return;
    }

    const signature = onvifEventsListSignature(state.onvifEvents);
    if (state.onvifEventsListKey === key && state.onvifEventsListSignature === signature) return;

    els.onvifEventsList.innerHTML = "";
    if (state.onvifEvents.length === 0) {
      els.onvifEventsList.textContent = filter
        ? tr("noMotionEventsForSelectedInterval", "Событий движения за выбранный интервал нет")
        : tr("noMotionEventsYet", "Событий движения пока нет");
    } else {
      for (const event of state.onvifEvents) {
        els.onvifEventsList.appendChild(onvifEventItem(event));
      }
    }

    state.onvifEventsListKey = key;
    state.onvifEventsListSignature = signature;
  }

  function clearOnvifEventsList() {
    clearOnvifEventsListState();
    if (els.onvifEventsList) els.onvifEventsList.innerHTML = "";
  }

  function clearOnvifEventsListState() {
    state.onvifEventsListKey = null;
    state.onvifEventsListSignature = null;
  }

  function onvifEventsListKey(filter) {
    return [
      state.onvifEditingId || "",
      state.onvifEventsPage,
      state.onvifEventsPageSize,
      filter ? filter.start : "",
      filter ? filter.end : ""
    ].join("|");
  }

  function onvifEventsListSignature(events) {
    return (Array.isArray(events) ? events : [])
      .map((event) => [
        event && event.id ? event.id : "",
        onvifEventUnixSeconds(event) ?? "",
        event && event.topic ? event.topic : "",
        event && event.operation ? event.operation : "",
        event && event.motion === true ? "1" : event && event.motion === false ? "0" : "",
        JSON.stringify((event && event.motionTransition) || null),
        JSON.stringify((event && event.source) || null),
        JSON.stringify((event && event.data) || null)
      ].join("\u001f"))
      .join("\u001e");
  }

  function renderOnvifEventTimeline(device) {
    if (!els.onvifEventsTimeline) return;
    const timeline = window.SesameDvrTimeline;
    if (!timeline || typeof timeline.renderIntervalTimeline !== "function") {
      els.onvifEventsTimeline.textContent = "";
      return;
    }

    if (!device) {
      timeline.renderIntervalTimeline(els.onvifEventsTimeline, {
        emptyText: tr("selectEventCollector", "Выберите сборщик событий")
      });
      return;
    }

    const now = nowUnix();
    const archiveIntervals = onvifArchiveTimelineIntervals();
    const eventMarkers = onvifEventMarkers(state.onvifTimelineEvents);
    const dataBounds = timeline.intervalBounds([archiveIntervals, eventMarkers], archiveIntervals.length > 0 ? 0 : 300);
    const motionBounds = dataBounds
      ? { start: dataBounds.start, end: Math.min(dataBounds.end, now) }
      : null;
    const motionIntervals = onvifMotionTimelineIntervals(state.onvifTimelineEvents, motionBounds);
    const contentBounds = timeline.intervalBounds([archiveIntervals, motionIntervals, eventMarkers], archiveIntervals.length > 0 ? 0 : 300);
    const bounds = onvifTimelineDisplayBounds(contentBounds, now);
    const streamName = onvifTimelineStreamName(device);
    ensureOnvifTimelineView(bounds);

    timeline.renderIntervalTimeline(els.onvifEventsTimeline, {
      start: bounds && bounds.start,
      end: bounds && bounds.end,
      now,
      viewStart: state.onvifTimelineViewStart,
      viewEnd: state.onvifTimelineViewEnd,
      selectionStart: state.onvifTimelineSelectionStart,
      selectionEnd: state.onvifTimelineSelectionEnd,
      mode: state.onvifTimelineTool,
      label: onvifTimelineLabel(streamName, bounds),
      emptyText: onvifTimelineEmptyText(device),
      ariaLabel: tr("motionEventLog", "Журнал событий движения"),
      onModeChange: (mode) => {
        state.onvifTimelineTool = mode;
      },
      onViewChange: (view) => {
        state.onvifTimelineViewStart = view && Number.isFinite(view.start) ? view.start : null;
        state.onvifTimelineViewEnd = view && Number.isFinite(view.end) ? view.end : null;
        scheduleOnvifTimelineRangesReload();
      },
      onSelectionChange: (selection) => {
        setOnvifTimelineSelection(selection);
        guarded(() => loadOnvifEvents());
      },
      lanes: [
        {
          id: "archive",
          label: tr("archive", "Архив"),
          title: streamName ? tr("linkedStream", "Связанный поток: {name}", { name: streamName }) : "",
          emptyText: state.onvifTimelineRangesLoading
            ? tr("loadingArchive", "загрузка архива")
            : streamName
              ? tr("noRecords", "записей нет")
              : tr("streamNotLinked", "поток не связан"),
          intervals: archiveIntervals
        },
        {
          id: "motion",
          label: tr("motion", "Движение"),
          emptyText: state.onvifEventsLoading ? tr("loadingEventsLower", "загрузка событий") : tr("noMotionLower", "движения нет"),
          intervals: motionIntervals
        }
      ]
    });
  }

  function scheduleOnvifTimelineRangesReload() {
    if (state.onvifTimelineRangeReloadTimer) {
      window.clearTimeout(state.onvifTimelineRangeReloadTimer);
    }
    state.onvifTimelineRangeReloadTimer = window.setTimeout(() => {
      state.onvifTimelineRangeReloadTimer = null;
      if (
        state.activePage !== "onvif" ||
        state.onvifView !== "detail" ||
        state.onvifDetailTab !== "events" ||
        !state.onvifEditingId
      ) return;
      guarded(() => loadOnvifEventTimelineRanges(selectedOnvifDevice(), state.onvifEditingId, {
        force: true,
        silent: true
      }));
    }, ONVIF_TIMELINE_RANGE_LOAD_DEBOUNCE_MS);
  }

  function onvifTimelineRangesPath(streamName) {
    const params = new URLSearchParams();
    const viewStart = Number(state.onvifTimelineViewStart);
    const viewEnd = Number(state.onvifTimelineViewEnd);
    if (Number.isFinite(viewStart) && Number.isFinite(viewEnd) && viewEnd > viewStart) {
      params.set("from", String(Math.floor(viewStart)));
      params.set("to", String(Math.ceil(viewEnd)));
    }

    const bucket = onvifTimelineRangeAggregationSeconds();
    if (bucket > 0) params.set("bucket", String(bucket));

    const query = params.toString();
    return `/${encodeURIComponent(streamName)}/timeline_ranges.json${query ? `?${query}` : ""}`;
  }

  function onvifTimelineRangeAggregationSeconds() {
    const viewStart = Number(state.onvifTimelineViewStart);
    const viewEnd = Number(state.onvifTimelineViewEnd);
    if (!Number.isFinite(viewStart) || !Number.isFinite(viewEnd) || viewEnd <= viewStart) return 0;

    const timelineEl = els.onvifEventsTimeline;
    const canvas = timelineEl ? timelineEl.querySelector(".interval-timeline-canvas") : null;
    const width = Math.max(1, Math.floor((canvas && canvas.clientWidth) || (timelineEl && timelineEl.clientWidth) || 0));
    const secondsPerPixel = (viewEnd - viewStart) / width;
    const bucket = Math.round(secondsPerPixel * ONVIF_TIMELINE_RANGE_AGGREGATION_TARGET_PX);
    if (bucket < ONVIF_TIMELINE_RANGE_AGGREGATION_MIN_SECONDS) return 0;
    return Math.min(ONVIF_TIMELINE_RANGE_AGGREGATION_MAX_SECONDS, bucket);
  }

  function ensureOnvifTimelineView(bounds) {
    if (!bounds || !Number.isFinite(bounds.start) || !Number.isFinite(bounds.end) || bounds.end <= bounds.start) {
      state.onvifTimelineViewStart = null;
      state.onvifTimelineViewEnd = null;
      return;
    }

    const currentStart = Number(state.onvifTimelineViewStart);
    const currentEnd = Number(state.onvifTimelineViewEnd);
    if (!Number.isFinite(currentStart) || !Number.isFinite(currentEnd) || currentEnd <= currentStart) {
      state.onvifTimelineViewStart = bounds.start;
      state.onvifTimelineViewEnd = bounds.end;
      return;
    }

    const fullSpan = bounds.end - bounds.start;
    const span = Math.min(Math.max(currentEnd - currentStart, 1), fullSpan);
    let start = currentStart;
    let end = start + span;

    if (start < bounds.start) {
      start = bounds.start;
      end = start + span;
    }
    if (end > bounds.end) {
      end = bounds.end;
      start = Math.max(bounds.start, end - span);
    }

    state.onvifTimelineViewStart = start;
    state.onvifTimelineViewEnd = end;
  }

  function onvifTimelineDisplayBounds(bounds, now) {
    if (!bounds || !Number.isFinite(bounds.start) || !Number.isFinite(bounds.end) || bounds.end <= bounds.start) {
      return null;
    }

    const span = Math.max(bounds.end - bounds.start, TIMELINE_MIN_WINDOW_SECONDS);
    const futureEnd = Number.isFinite(now)
      ? now + Math.max(TIMELINE_MIN_WINDOW_SECONDS, Math.round(span / 2))
      : bounds.end;

    return {
      start: bounds.start,
      end: Math.max(bounds.end, futureEnd)
    };
  }

  function setOnvifTimelineSelection(selection) {
    if (!selection || !Number.isFinite(selection.start) || !Number.isFinite(selection.end) || selection.end <= selection.start) {
      state.onvifTimelineSelectionStart = null;
      state.onvifTimelineSelectionEnd = null;
    } else {
      state.onvifTimelineSelectionStart = Math.round(selection.start);
      state.onvifTimelineSelectionEnd = Math.round(selection.end);
    }
    state.onvifEventsPage = 1;
  }

  function onvifEventsFilterBounds() {
    const start = Number(state.onvifTimelineSelectionStart);
    const end = Number(state.onvifTimelineSelectionEnd);
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return null;
    return { start, end };
  }

  function onvifArchiveTimelineIntervals() {
    const ranges = Array.isArray(state.onvifTimelineRanges) ? state.onvifTimelineRanges : [];
    return ranges
      .map((range, index) => {
        const start = Number(range.from);
        const duration = Number(range.duration);
        const sourceEnd = start + duration;
        const end = onvifLiveArchiveRangeEnd(sourceEnd, index, ranges);
        if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return null;
        return {
          start,
          end,
          title: [
            tr("archiveIntervalTitle", "Архив: {start} - {end}", { start: formatDateTime(start), end: formatDateTime(end) }),
            tr("durationTitle", "Длительность: {duration}", { duration: formatDurationSeconds(end - start) })
          ].join("\n")
        };
      })
      .filter(Boolean);
  }

  function onvifLiveArchiveRangeEnd(sourceEnd, index, ranges) {
    if (!Number.isFinite(sourceEnd) || index !== ranges.length - 1) return sourceEnd;

    const archiveEnd = Number(state.onvifTimelineArchiveEnd);
    const loadedAt = Number(state.onvifTimelineRangesLoadedAtMs);
    const now = nowUnix();
    if (
      !Number.isFinite(archiveEnd) ||
      !Number.isFinite(loadedAt) ||
      loadedAt <= 0 ||
      Math.abs(sourceEnd - archiveEnd) > 2 ||
      now - archiveEnd > ONVIF_TIMELINE_LIVE_EDGE_GRACE_SECONDS
    ) {
      return sourceEnd;
    }

    // The embed player shows the writable edge growing every second, while the
    // server rechecks actual ranges less often. Do the same here, but only for
    // a range that was already at the archive edge when it was loaded.
    const elapsed = Math.max(0, Math.floor((Date.now() - loadedAt) / 1000));
    return Math.min(now, sourceEnd + elapsed);
  }

  function onvifEventMarkers(events) {
    return (Array.isArray(events) ? events : [])
      .map((event) => {
        const unix = onvifEventUnixSeconds(event);
        return unix == null ? null : { start: unix, end: unix };
      })
      .filter(Boolean);
  }

  function onvifMotionTimelineIntervals(events, bounds) {
    const sorted = (Array.isArray(events) ? events : [])
      .map((event) => ({ event, unix: onvifEventUnixSeconds(event) }))
      .filter((entry) => entry.unix != null)
      .sort((left, right) => left.unix - right.unix);
    const intervals = [];
    let active = null;
    let previousMotion = false;
    const fallbackStart = bounds && Number.isFinite(bounds.start) ? bounds.start : null;
    const fallbackEnd = bounds && Number.isFinite(bounds.end) ? bounds.end : nowUnix();

    for (const entry of sorted) {
      const transition = onvifMotionTransition(entry.event, previousMotion);
      if (!transition) continue;

      if (transition.from === true && !active && fallbackStart != null && fallbackStart < entry.unix) {
        active = { event: null, unix: fallbackStart };
      }

      if (transition.to === true) {
        if (!active) active = entry;
      } else if (transition.to === false && active) {
        if (entry.unix > active.unix) {
          intervals.push(onvifMotionTimelineInterval(active, entry));
        }
        active = null;
      }

      previousMotion = transition.to;
    }

    if (active && fallbackEnd > active.unix) {
      intervals.push(onvifMotionTimelineInterval(active, { unix: fallbackEnd, event: null }));
    }

    return intervals;
  }

  function onvifMotionTransition(event, previousMotion) {
    if (!event || typeof event !== "object") return null;
    const transition = event.motionTransition && typeof event.motionTransition === "object"
      ? event.motionTransition
      : null;
    const to = typeof (transition && transition.to) === "boolean" ? transition.to : event.motion;
    if (typeof to !== "boolean") return null;
    const from = typeof (transition && transition.from) === "boolean" ? transition.from : Boolean(previousMotion);
    return { from, to };
  }

  function onvifMotionTimelineInterval(startEntry, endEntry) {
    const start = startEntry.unix;
    const end = endEntry.unix;
    const endEvent = endEntry.event;
    const title = [
      tr("motionIntervalTitle", "Движение: {start} - {end}", { start: formatDateTime(start), end: formatDateTime(end) }),
      tr("durationTitle", "Длительность: {duration}", { duration: formatDurationSeconds(end - start) }),
      startEntry.event && startEntry.event.topic ? `Topic: ${startEntry.event.topic}` : "",
      startEntry.event ? onvifEventDetails(startEntry.event) : "",
      endEvent ? tr("intervalEndDetails", "Окончание: {details}", { details: onvifEventDetails(endEvent) }) : tr("intervalEndActive", "Окончание: активный интервал")
    ]
      .filter(Boolean)
      .join("\n");

    return { start, end, title };
  }

  function onvifTimelineLabel(streamName, bounds) {
    const parts = [];
    if (streamName) parts.push(tr("streamNameLabel", "Поток {name}", { name: streamName }));
    if (state.onvifTimelineRangesLoading) parts.push(tr("loadingArchive", "загрузка архива"));
    return parts.join(" · ");
  }

  function onvifTimelineEmptyText(device) {
    if (state.onvifEventsLoading || state.onvifTimelineRangesLoading) return tr("loadingTimeline", "Загрузка timeline...");
    const streamName = onvifTimelineStreamName(device);
    return streamName
      ? tr("noArchiveAndMotionForTimeline", "Нет архивных интервалов и событий движения для timeline")
      : tr("noLinkedStreamForArchiveLane", "У ONVIF устройства нет связанного потока для строки архива");
  }

  function onvifEventUnixSeconds(event) {
    if (!event || typeof event !== "object") return null;
    const unixMs = timestampMs(event.unixMs);
    if (Number.isFinite(unixMs)) return Math.floor(unixMs / 1000);

    const eventMs = timestampMs(event.eventTime);
    const receivedMs = timestampMs(event.receivedAt);

    if (Number.isFinite(eventMs) && Number.isFinite(receivedMs) && eventMs - receivedMs > ONVIF_EVENT_FUTURE_SKEW_MS) {
      return Math.floor(receivedMs / 1000);
    }

    const value = Number.isFinite(eventMs)
      ? eventMs
      : receivedMs;
    return Number.isFinite(value) ? Math.floor(value / 1000) : null;
  }

  function formatOnvifEventTime(event) {
    const unix = onvifEventUnixSeconds(event);
    if (unix != null) return formatDateTime(unix);
    return formatIsoDateTime(event && (event.eventTime || event.receivedAt));
  }

  function resetOnvifEventTimelineState() {
    if (state.onvifTimelineRangeReloadTimer) {
      window.clearTimeout(state.onvifTimelineRangeReloadTimer);
      state.onvifTimelineRangeReloadTimer = null;
    }
    stopOnvifTimelineLiveRendering();
    state.onvifTimelineEvents = [];
    state.onvifTimelineRanges = [];
    state.onvifTimelineRangeStream = null;
    state.onvifTimelineArchiveStart = null;
    state.onvifTimelineArchiveEnd = null;
    state.onvifTimelineRangesLoadedAtMs = 0;
    state.onvifTimelineRangesLoading = false;
    state.onvifTimelineViewStart = null;
    state.onvifTimelineViewEnd = null;
    state.onvifTimelineSelectionStart = null;
    state.onvifTimelineSelectionEnd = null;
  }

  function onvifTimelineStreamName(device) {
    const streams = Array.isArray(device && device.sourceStreams) ? device.sourceStreams.filter(Boolean) : [];
    return streams[0] || "";
  }

  function onvifEventItem(event) {
    const item = document.createElement("div");
    item.className = "onvif-event-item";
    const connectionState = onvifConnectionEventState(event);
    if (connectionState) item.classList.add(`is-connection-${connectionState}`);

    const title = document.createElement("strong");
    title.textContent = `${formatOnvifEventTime(event)} · ${onvifEventTitle(event)}`;
    item.appendChild(title);

    const topic = document.createElement("span");
    topic.textContent = event.topic || "-";
    item.appendChild(topic);

    const details = document.createElement("span");
    details.textContent = onvifEventDetails(event);
    item.appendChild(details);
    return item;
  }

  function onvifEventDetails(event) {
    const data = event && event.data && typeof event.data === "object" ? event.data : {};
    const source = event && event.source && typeof event.source === "object" ? event.source : {};
    const connectionState = onvifConnectionEventState(event);
    if (connectionState) {
      const endpoint = [source.host, source.port].filter((part) => part != null && part !== "").join(":");
      return [
        endpoint ? tr("eventCameraEndpoint", "камера: {endpoint}", { endpoint }) : "",
        data.request ? tr("eventRequest", "запрос: {request}", { request: data.request }) : "",
        data.reason ? tr("eventReason", "причина: {reason}", { reason: data.reason }) : ""
      ].filter(Boolean).join(" · ") || "-";
    }

    const transition = event && event.motionTransition && typeof event.motionTransition === "object"
      ? `transition: ${event.motionTransition.from} -> ${event.motionTransition.to}`
      : "";
    const dataText = Object.keys(data).map((key) => `${key}: ${data[key]}`).join(", ");
    const sourceText = Object.keys(source).map((key) => `${key}: ${source[key]}`).join(", ");
    return [event.operation, transition, dataText, sourceText].filter(Boolean).join(" · ") || "-";
  }

  function onvifMotionText(event) {
    if (event.motion === true) return "motion=true";
    if (event.motion === false) return "motion=false";
    return "motion";
  }

  function onvifEventTitle(event) {
    const connectionState = onvifConnectionEventState(event);
    if (connectionState === "lost") return tr("cameraConnectionLost", "связь с камерой потеряна");
    if (connectionState === "restored") return tr("cameraConnectionRestored", "связь с камерой восстановлена");
    return onvifMotionText(event);
  }

  function onvifConnectionEventState(event) {
    const operation = event && event.operation;
    if (operation === "collector_connection_lost") return "lost";
    if (operation === "collector_connection_restored") return "restored";
    return "";
  }

  function onvifEventsSupported(device) {
    const events = device && device.capabilities && device.capabilities.events;
    const features = events && events.features ? events.features : {};
    return Boolean(events && events.available !== false && (features.WSPullPointSupport === true || features.WSPullPointSupport === "true" || onvifEventsXaddr(device)));
  }

  function onvifEventsXaddr(device) {
    return device && device.capabilities && device.capabilities.events && device.capabilities.events.xaddr;
  }

  function updateOnvifEventButtons(supported) {
    const editing = Boolean(state.onvifEditingId);
    const busy = state.onvifEventsLoading;
    if (els.subscribeOnvifEvents) els.subscribeOnvifEvents.disabled = !editing || !supported || busy;
    if (els.unsubscribeOnvifEvents) els.unsubscribeOnvifEvents.disabled = !editing || busy;
    if (els.refreshOnvifEvents) els.refreshOnvifEvents.disabled = !editing || busy;
    if (els.clearOnvifEvents) els.clearOnvifEvents.disabled = !editing || busy || state.onvifEventsTotal === 0;
  }

  function renderOnvifEventsPagination() {
    const total = state.onvifEventsTotal;
    const totalPages = state.onvifEventsTotalPages || 1;
    const hasRows = total > 0;
    const start = hasRows ? (state.onvifEventsPage - 1) * state.onvifEventsPageSize + 1 : 0;
    const end = hasRows ? Math.min(total, state.onvifEventsPage * state.onvifEventsPageSize) : 0;

    if (els.onvifEventsPaginationInfo) {
      els.onvifEventsPaginationInfo.textContent = tr("paginationInfo", "{start}-{end} из {count} · стр. {page}/{pages}", {
        start,
        end,
        count: total,
        page: state.onvifEventsPage,
        pages: totalPages
      });
    }
    if (els.firstOnvifEventsPage) els.firstOnvifEventsPage.disabled = !hasRows || state.onvifEventsPage <= 1 || state.onvifEventsLoading;
    if (els.prevOnvifEventsPage) els.prevOnvifEventsPage.disabled = !hasRows || state.onvifEventsPage <= 1 || state.onvifEventsLoading;
    if (els.nextOnvifEventsPage) els.nextOnvifEventsPage.disabled = !hasRows || state.onvifEventsPage >= totalPages || state.onvifEventsLoading;
    if (els.lastOnvifEventsPage) els.lastOnvifEventsPage.disabled = !hasRows || state.onvifEventsPage >= totalPages || state.onvifEventsLoading;
    if (els.onvifEventsPageSize) els.onvifEventsPageSize.value = String(state.onvifEventsPageSize);
  }

  function renderOnvifPagination() {
    const total = state.onvifTotal;
    const hasRows = total > 0;
    const start = hasRows ? (state.onvifPage - 1) * state.onvifPageSize + 1 : 0;
    const end = hasRows ? Math.min(total, state.onvifPage * state.onvifPageSize) : 0;
    const loading = state.onvifDevicesLoading;

    els.onvifPaginationInfo.textContent =
      tr("paginationInfo", "{start}-{end} из {count} · стр. {page}/{pages}", {
        start,
        end,
        count: total,
        page: state.onvifPage,
        pages: state.onvifTotalPages
      }) + (loading ? ` · ${tr("updating", "обновление")}` : "");
    els.firstOnvifPage.disabled = loading || !hasRows || state.onvifPage <= 1;
    els.prevOnvifPage.disabled = loading || !hasRows || state.onvifPage <= 1;
    els.nextOnvifPage.disabled = loading || !hasRows || state.onvifPage >= state.onvifTotalPages;
    els.lastOnvifPage.disabled = loading || !hasRows || state.onvifPage >= state.onvifTotalPages;
    els.onvifPageSize.value = String(state.onvifPageSize);
  }

  function renderOnvifListStatus() {
    if (!els.onvifListStatus) return;

    const filter = state.onvifFilter.trim();
    const rebuildRunning = state.onvifMotionRangesRebuilding;
    els.onvifListStatus.classList.toggle("is-loading", state.onvifDevicesLoading || rebuildRunning);

    if (state.onvifMotionRangesRebuildJob && state.onvifMotionRangesRebuildJob.status !== "idle") {
      els.onvifListStatus.hidden = false;
      els.onvifListStatus.textContent = motionRangeRebuildJobText(state.onvifMotionRangesRebuildJob);
      return;
    }

    if (state.onvifDevicesLoading) {
      els.onvifListStatus.hidden = false;
      els.onvifListStatus.textContent = filter
        ? tr("updatingListByFilter", "Обновление списка по фильтру: {filter}", { filter })
        : tr("updatingOnvifDeviceList", "Обновление списка ONVIF устройств");
      return;
    }

    if (filter) {
      els.onvifListStatus.hidden = false;
      els.onvifListStatus.textContent = tr("filterFoundCount", "Фильтр: {filter} · найдено {count}", { filter, count: state.onvifTotal });
    } else {
      els.onvifListStatus.hidden = true;
      els.onvifListStatus.textContent = "";
    }
  }

  function motionRangeRebuildJobText(job) {
    const status = job && job.status ? String(job.status) : "idle";
    if (status === "idle") return "";

    const percent = Number(job.percent);
    const progress = Number.isFinite(percent) ? `${percent.toFixed(1)}%` : "0%";
    const devicesDone = Number(job.devicesDone) || 0;
    const devicesTotal = Number(job.devicesTotal) || 0;
    const legacyFilesQueued = Number(job.legacyFilesQueued) || 0;
    const legacyFilesTotal = Number(job.legacyFilesTotal) || 0;
    const legacyFilesRejected = Number(job.legacyFilesRejected) || 0;
    const events = Number(job.events) || 0;
    const ranges = Number(job.ranges) || 0;
    const errors = Number(job.errors) || 0;
    const current = job.currentDeviceId ? ` · ${job.currentDeviceId}` : "";
    const elapsed = job.startedAt ? ` · ${formatDurationSeconds((Date.now() - Date.parse(job.startedAt)) / 1000)}` : "";
    const cleanupProgress = legacyFilesTotal > 0
      ? ` · jsonl cleanup ${legacyFilesQueued}/${legacyFilesTotal}`
      : "";
    const rejectedProgress = legacyFilesRejected > 0 ? ` · rejected ${legacyFilesRejected}` : "";

    if (status === "running") {
      return tr(
        "motionRangesRebuildRunning",
        "Пересборка motion ranges: {progress} · devices {devicesDone}/{devicesTotal}{cleanupProgress}{rejectedProgress} · events {events} · ranges {ranges} · errors {errors}{current}{elapsed}",
        { progress, devicesDone, devicesTotal, cleanupProgress, rejectedProgress, events, ranges, errors, current, elapsed }
      );
    }

    return tr(
      "motionRangesRebuildStatus",
      "Пересборка motion ranges: {status} · devices {devicesDone}/{devicesTotal} · events {events} · ranges {ranges} · errors {errors}",
      { status, devicesDone, devicesTotal, events, ranges, errors }
    );
  }

  function renderOnvifSelection() {
    const selectedCount = state.onvifSelection.size;
    const busy = state.onvifCapabilitiesChecking || state.onvifScanning;
    if (els.onvifSelectionCount) {
      els.onvifSelectionCount.textContent = state.onvifCapabilitiesChecking
        ? tr("selectedCheckingCapabilities", "{count} выбрано · проверяем возможности", { count: selectedCount })
        : tr("selectedCount", "{count} выбрано", { count: selectedCount });
    }

    const visibleIds = state.onvifDevices.map((device) => device.id).filter(Boolean);
    const selectedVisible = visibleIds.filter((id) => state.onvifSelection.has(id));
    if (els.selectPageOnvif) {
      els.selectPageOnvif.checked = visibleIds.length > 0 && selectedVisible.length === visibleIds.length;
      els.selectPageOnvif.indeterminate = selectedVisible.length > 0 && selectedVisible.length < visibleIds.length;
      els.selectPageOnvif.disabled = visibleIds.length === 0 || busy;
    }

    if (els.selectVisibleOnvif) {
      els.selectVisibleOnvif.disabled = visibleIds.length === 0 || busy;
    }
    if (els.clearOnvifSelection) {
      els.clearOnvifSelection.disabled = selectedCount === 0 || busy;
    }
    if (els.checkOnvifCapabilities) {
      els.checkOnvifCapabilities.disabled = selectedCount === 0 || busy;
      els.checkOnvifCapabilities.textContent = state.onvifCapabilitiesChecking
        ? tr("checkingEllipsis", "Проверяем...")
        : tr("checkCapabilities", "Проверить возможности");
    }
    if (els.subscribeSelectedOnvifEvents) {
      els.subscribeSelectedOnvifEvents.disabled = selectedCount === 0 || busy || state.onvifEventCollectorsBusy;
      els.subscribeSelectedOnvifEvents.textContent = state.onvifEventCollectorsBusy
        ? tr("startingEllipsis", "Запускаем...")
        : tr("startEvents", "Запустить события");
    }
    if (els.stopSelectedOnvifCollectors) {
      els.stopSelectedOnvifCollectors.disabled = selectedCount === 0 || busy || state.onvifEventCollectorsBusy;
    }
    if (els.deleteSelectedOnvifDevices) {
      els.deleteSelectedOnvifDevices.disabled = selectedCount === 0 || busy || state.onvifEventCollectorsBusy;
    }
    if (els.recreateSelectedOnvifDevices) {
      els.recreateSelectedOnvifDevices.disabled = selectedCount === 0 || busy || state.onvifEventCollectorsBusy;
    }
    if (els.refreshOnvifCollectors) {
      els.refreshOnvifCollectors.disabled = state.onvifEventCollectorsLoading || state.onvifEventCollectorsBusy;
    }
    if (els.rebuildOnvifMotionRanges) {
      els.rebuildOnvifMotionRanges.disabled = state.onvifMotionRangesRebuilding;
      els.rebuildOnvifMotionRanges.textContent = state.onvifMotionRangesRebuilding
        ? tr("rebuildingMotionRangesEllipsis", "Пересборка...")
        : tr("rebuildMotionRanges", "Пересобрать motion ranges");
    }
    if (els.stopAllOnvifCollectors) {
      els.stopAllOnvifCollectors.disabled = state.onvifEventCollectors.length === 0 || state.onvifEventCollectorsBusy;
    }
  }

  function pruneOnvifSelection() {
    if (state.onvifTotal === 0 && !state.onvifFilter.trim()) {
      state.onvifSelection.clear();
    }
  }

  function setVisibleOnvifSelection(selected) {
    for (const device of state.onvifDevices) {
      if (!device.id) continue;
      if (selected) state.onvifSelection.add(device.id);
      else state.onvifSelection.delete(device.id);
    }
    renderOnvifDevices();
  }

  function clearOnvifSelection() {
    state.onvifSelection.clear();
    renderOnvifDevices();
  }

  function pruneOnvifEventCollectorSelection() {
    const ids = new Set(state.onvifEventCollectors.map((collector) => collector.deviceId).filter(Boolean));
    for (const id of Array.from(state.onvifEventCollectorSelection)) {
      if (!ids.has(id)) state.onvifEventCollectorSelection.delete(id);
    }
  }

  function setVisibleOnvifCollectorSelection(selected) {
    for (const collector of pagedOnvifEventCollectors()) {
      if (!collector.deviceId) continue;
      if (selected) state.onvifEventCollectorSelection.add(collector.deviceId);
      else state.onvifEventCollectorSelection.delete(collector.deviceId);
    }
    renderOnvifEventCollectors();
  }

  function renderOnvifWorkspaceState() {
    if (els.onvifLayout) els.onvifLayout.classList.remove("is-workspace-hidden");
    updateOnvifColumnScrollTops();
  }

  function renderOnvifCapabilitiesPanelState() {
    if (!els.onvifCapabilitiesPanel) return;
    state.onvifCapabilitiesExpanded = true;
    els.onvifCapabilitiesPanel.classList.remove("is-collapsed");
  }

  function renderOnvifScanSummary() {
    els.onvifScanSummary.classList.toggle("is-running", state.onvifScanning);

    if (state.onvifScanning) {
      const elapsed = state.onvifScanStartedAt ? (Date.now() - state.onvifScanStartedAt) / 1000 : 0;
      els.onvifScanSummary.textContent = tr("onvifScanRunningSummary", "Сканирование ONVIF идёт: проверяем кандидатов из RTSP URL, это может занять несколько минут · {elapsed}", { elapsed: formatDurationSeconds(elapsed) });
      return;
    }

    const summary = state.onvifScanSummary;
    els.onvifScanSummary.textContent = summary
      ? tr("onvifScanSummary", "Кандидатов: {candidates}, проверено: {tested}, добавлено: {added}, уже были: {existing}, ошибок: {failed}", {
          candidates: summary.candidates || 0,
          tested: summary.tested || 0,
          added: summary.added || 0,
          existing: summary.skippedExisting || 0,
          failed: summary.failed || 0
        })
      : "";
  }

  function setOnvifScanning(scanning) {
    state.onvifScanning = Boolean(scanning);
    state.onvifScanStartedAt = scanning ? Date.now() : null;

    if (state.onvifScanTimer) {
      window.clearInterval(state.onvifScanTimer);
      state.onvifScanTimer = null;
    }

    if (els.scanOnvif) {
      els.scanOnvif.disabled = state.onvifScanning;
      els.scanOnvif.textContent = state.onvifScanning
        ? tr("scanningEllipsis", "Сканирование...")
        : tr(ONVIF_SCAN_BUTTON_KEY, "Сканировать RTSP");
    }

    if (els.refreshOnvif) {
      els.refreshOnvif.disabled = state.onvifScanning;
    }

    if (state.onvifScanning) {
      state.onvifScanTimer = window.setInterval(renderOnvifScanSummary, 1000);
    }

    renderOnvifScanSummary();
    renderOnvifSelection();
  }

  function resetOnvifForm(expand = false) {
    state.onvifEditingId = null;
    state.onvifSelectedDevice = null;
    state.onvifEditorExpanded = Boolean(expand);
    state.onvifView = expand ? "detail" : "list";
    state.onvifDetailTab = expand ? "edit" : state.onvifDetailTab;
    els.onvifFormTitle.textContent = expand ? tr("addDevice", "Добавить устройство") : tr("deviceParameters", "Параметры устройства");
    els.onvifId.value = "";
    els.onvifName.value = "";
    els.onvifHost.value = "";
    els.onvifPort.value = "80";
    els.onvifPath.value = "/onvif/device_service";
    els.onvifUsername.value = "";
    els.onvifPassword.value = "";
    els.onvifEnabled.checked = true;
    els.onvifEventsRetentionDays.value = "";
    els.onvifEventsPullIntervalSeconds.value = "";
    state.onvifEvents = [];
    state.onvifEventsPage = 1;
    state.onvifEventsTotal = 0;
    state.onvifEventsTotalPages = 1;
    state.onvifEventsStatus = null;
    resetOnvifEventTimelineState();
    state.onvifActiveCapability = null;
    updateOnvifFormButtons();
    renderOnvifDevices();
  }

  function fillOnvifForm(device, options = {}) {
    state.onvifEditingId = device.id || null;
    state.onvifSelectedDevice = device;
    state.onvifEditorExpanded = true;
    els.onvifFormTitle.textContent = device.id ? tr("editDevice", "Редактировать устройство") : tr("addDevice", "Добавить устройство");
    els.onvifId.value = device.id || "";
    els.onvifName.value = device.name || "";
    els.onvifHost.value = device.host || "";
    els.onvifPort.value = String(device.port || 80);
    els.onvifPath.value = device.path || "/onvif/device_service";
    els.onvifUsername.value = device.username || "";
    els.onvifPassword.value = device.password || "";
    els.onvifEnabled.checked = device.enabled !== false;
    els.onvifEventsRetentionDays.value = device.eventsRetentionDays == null ? "" : String(device.eventsRetentionDays);
    els.onvifEventsPullIntervalSeconds.value =
      device.eventsPullIntervalMs == null ? "" : String(Number(device.eventsPullIntervalMs) / 1000);
    state.onvifEvents = [];
    state.onvifEventsPage = 1;
    state.onvifEventsTotal = 0;
    state.onvifEventsTotalPages = 1;
    state.onvifEventsStatus = null;
    resetOnvifEventTimelineState();
    if (options.forceEvents) state.onvifActiveCapability = "events";
    else ensureActiveOnvifCapability(device);
    updateOnvifFormButtons();
    renderOnvifDevices();
    renderOnvifEventCollectors();
    if (state.onvifDetailTab === "events" && options.loadEvents !== false) {
      guarded(() => loadOnvifEvents(device.id));
    }
  }

  function updateOnvifFormButtons() {
    const editing = Boolean(state.onvifEditingId);
    els.checkOnvifDevice.disabled = !editing || state.onvifCapabilitiesChecking;
    els.deleteOnvifDevice.disabled = !editing || state.onvifCapabilitiesChecking;
    if (els.refreshOnvifCapabilities) {
      els.refreshOnvifCapabilities.disabled = !editing || state.onvifCapabilitiesChecking;
      setRefreshIconButton(
        els.refreshOnvifCapabilities,
        state.onvifCapabilitiesChecking ? tr("checkingOnvifCapabilities", "Проверяем ONVIF возможности") : tr("refreshOnvifCapabilities", "Обновить ONVIF возможности")
      );
    }
  }

  function renderOnvifEditorState() {
    if (!els.onvifForm) return;
    state.onvifEditorExpanded = true;
    els.onvifForm.classList.remove("is-collapsed");
  }

  function onvifFormPayload() {
    const host = els.onvifHost.value.trim();
    const port = Number(els.onvifPort.value);
    if (!host) throw new Error("ONVIF host is required");
    if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error("ONVIF port is invalid");

    return {
      name: els.onvifName.value.trim() || null,
      host,
      port,
      path: els.onvifPath.value.trim() || "/onvif/device_service",
      username: els.onvifUsername.value.trim() || null,
      password: els.onvifPassword.value || null,
      enabled: els.onvifEnabled.checked,
      eventsRetentionDays: numberOrNull(els.onvifEventsRetentionDays.value),
      eventsPullIntervalMs: onvifEventsPullIntervalMs(),
      sourceStreams: onvifFormSourceStreams()
    };
  }

  function onvifFormSourceStreams() {
    const device = state.onvifSelectedDevice || selectedOnvifDevice();
    const streams = Array.isArray(device && device.sourceStreams) ? device.sourceStreams : [];
    return Array.from(new Set(streams.map((value) => String(value || "").trim()).filter(Boolean)));
  }

  function onvifEventsPullIntervalMs() {
    const seconds = numberOrNull(els.onvifEventsPullIntervalSeconds.value);
    if (seconds == null) return null;
    if (!Number.isFinite(seconds) || seconds <= 0) throw new Error("ONVIF events pull interval must be positive seconds");
    return Math.round(seconds * 1000);
  }

  async function saveOnvifDevice(event) {
    event.preventDefault();
    const payload = onvifFormPayload();
    if (state.onvifEditingId) {
      await jsonApi(`/api/onvif/devices/${encodeURIComponent(state.onvifEditingId)}`, "PUT", payload);
      toast(tr("onvifDeviceUpdated", "ONVIF устройство обновлено"));
    } else {
      const created = await jsonApi("/api/onvif/devices", "POST", payload);
      state.onvifEditingId = created.id || null;
      toast(tr("onvifDeviceAdded", "ONVIF устройство добавлено"));
    }
    await loadOnvifDevices();
  }

  async function scanOnvifDevices() {
    if (state.onvifScanning) return;
    state.onvifScanSummary = null;
    setOnvifScanning(true);
    try {
      const data = await jsonApi("/api/onvif/devices/scan", "POST", {});
      applyOnvifScanSummary(data);
      toast(tr("onvifScanComplete", "ONVIF скан завершён, добавлено: {added}", { added: state.onvifScanSummary.added }));
      await loadOnvifDevices();
    } finally {
      setOnvifScanning(false);
    }
  }

  function applyOnvifScanSummary(data) {
    state.onvifScanSummary = {
      candidates: Array.isArray(data && data.candidates) ? data.candidates.length : 0,
      tested: Array.isArray(data && data.tested) ? data.tested.length : 0,
      added: Array.isArray(data && data.added) ? data.added.length : 0,
      skippedExisting: Number(data && data.skippedExisting) || 0,
      failed: Number(data && data.failed) || 0
    };
  }

  async function checkOnvifDevice(id = state.onvifEditingId) {
    if (!id) throw new Error(tr("onvifDeviceNotSelected", "ONVIF устройство не выбрано"));
    const checked = await jsonApi(`/api/onvif/devices/${encodeURIComponent(id)}/check`, "POST", {});
    toast(checked.lastStatus === "ok"
      ? tr("onvifDeviceChecked", "ONVIF устройство проверено")
      : tr("onvifDeviceCheckFailed", "ONVIF проверка завершилась ошибкой"));
    await loadOnvifDevices();
    const current = state.onvifDevices.find((device) => device.id === id) || checked;
    fillOnvifForm(current);
  }

  async function checkSelectedOnvifCapabilities() {
    if (state.onvifScanning) throw new Error(tr("waitForOnvifScan", "Дождитесь завершения сканирования ONVIF"));
    const ids = Array.from(state.onvifSelection);
    if (ids.length === 0) throw new Error(tr("onvifDevicesNotSelected", "ONVIF устройства не выбраны"));
    state.onvifCapabilitiesChecking = true;
    renderOnvifDevices();
    try {
      const result = await jsonApi("/api/onvif/devices/capabilities/check", "POST", { ids });
      const failed = Number(result.failed) || 0;
      toast(tr("capabilityCheckComplete", "Проверка возможностей завершена: ok {ok}, ошибок {failed}", { ok: Number(result.ok) || 0, failed }));
      const returned = Array.isArray(result.devices) ? result.devices : [];
      const returnedIds = new Set(returned.map((device) => device.id).filter(Boolean));
      for (const id of returnedIds) {
        state.onvifSelection.delete(id);
      }
      await loadOnvifDevices();
      if (state.onvifEditingId) {
        const current = state.onvifDevices.find((device) => device.id === state.onvifEditingId);
        if (current) {
          ensureActiveOnvifCapability(current);
          renderOnvifCapabilities(current);
          renderOnvifCapabilityWorkbench(current);
          renderOnvifEventsPanel(current);
        }
      }
    } finally {
      state.onvifCapabilitiesChecking = false;
      renderOnvifDevices();
    }
  }

  async function subscribeSelectedOnvifEvents() {
    const ids = Array.from(state.onvifSelection);
    if (ids.length === 0) throw new Error(tr("onvifDevicesNotSelected", "ONVIF устройства не выбраны"));
    await bulkOnvifEventCollectors("start", ids);
  }

  async function stopSelectedOnvifCollectors() {
    const ids = Array.from(state.onvifSelection);
    if (ids.length === 0) throw new Error(tr("onvifDevicesNotSelected", "ONVIF устройства не выбраны"));
    await bulkOnvifEventCollectors("stop", ids);
  }

  async function stopAllOnvifCollectors() {
    const ids = state.onvifEventCollectors.map((collector) => collector.deviceId).filter(Boolean);
    if (ids.length === 0) throw new Error(tr("noEventCollectors", "Сборщиков событий нет"));
    if (!window.confirm(tr("confirmStopAllCollectors", "Остановить все сборщики событий ({count})?", { count: ids.length }))) return;
    await bulkOnvifEventCollectors("stop", ids);
  }

  async function deleteSelectedOnvifDevices() {
    const ids = Array.from(state.onvifSelection);
    if (ids.length === 0) throw new Error(tr("onvifDevicesNotSelected", "ONVIF устройства не выбраны"));
    if (!window.confirm(tr("confirmDeleteSelectedOnvifDevices", "Удалить выбранные ONVIF устройства ({count})?", { count: ids.length }))) return;
    await bulkDeleteOnvifDevices(ids);
  }

  async function recreateSelectedOnvifDevices() {
    const ids = Array.from(state.onvifSelection);
    if (ids.length === 0) throw new Error(tr("onvifDevicesNotSelected", "ONVIF устройства не выбраны"));
    if (!window.confirm(tr("confirmRecreateSelectedOnvifDevices", "Удалить выбранные ONVIF устройства ({count}) и заново выполнить скан RTSP?", { count: ids.length }))) return;
    await bulkDeleteOnvifDevices(ids, { quiet: true });
    await scanOnvifDevices();
  }

  async function loadOnvifMotionRangesRebuildStatus(options = {}) {
    const data = await api("/api/onvif/events/motion-ranges/rebuild");
    applyOnvifMotionRangesRebuildJob(data && data.motionRangeRebuildJob, options);
  }

  function applyOnvifMotionRangesRebuildJob(job, options = {}) {
    const previousRunning = state.onvifMotionRangesRebuilding;
    const nextJob = job && typeof job === "object" ? job : { status: "idle", running: false };
    const running = nextJob.status === "running" || nextJob.running === true;

    state.onvifMotionRangesRebuildJob = nextJob;
    state.onvifMotionRangesRebuilding = running;
    renderOnvifSelection();
    renderOnvifListStatus();

    if (running) {
      startOnvifMotionRangesRebuildPolling();
      return;
    }

    stopOnvifMotionRangesRebuildPolling();

    if (previousRunning && options.notify !== false) {
      toast(rebuildMotionRangesToast(nextJob));
      if (state.onvifDetailTab === "events" && state.onvifEditingId) {
        guarded(() => loadOnvifEvents(state.onvifEditingId, { forceRanges: true }));
      }
    }
  }

  function startOnvifMotionRangesRebuildPolling() {
    if (state.onvifMotionRangesRebuildTimer) return;

    state.onvifMotionRangesRebuildTimer = window.setInterval(() => {
      guarded(() => loadOnvifMotionRangesRebuildStatus());
    }, 2000);
  }

  function stopOnvifMotionRangesRebuildPolling() {
    if (!state.onvifMotionRangesRebuildTimer) return;
    window.clearInterval(state.onvifMotionRangesRebuildTimer);
    state.onvifMotionRangesRebuildTimer = null;
  }

  async function rebuildOnvifMotionRanges() {
    if (state.onvifMotionRangesRebuilding) return;
    if (
      !window.confirm(
        tr(
          "confirmRebuildMotionRanges",
          "Пересобрать camera-level motion ranges из всех legacy ONVIF событий? Операция может занять долгое время и будет выполняться в фоне."
        )
      )
    ) {
      return;
    }

    state.onvifMotionRangesRebuilding = true;
    renderOnvifSelection();
    try {
      const result = await jsonApi("/api/onvif/events/motion-ranges/rebuild", "POST", {
        async: true
      });
      applyOnvifMotionRangesRebuildJob(result && result.motionRangeRebuildJob, { notify: false });
      toast(tr("motionRangesRebuildStarted", "Пересборка motion ranges запущена в фоне"));
    } catch (error) {
      state.onvifMotionRangesRebuilding = false;
      throw error;
    } finally {
      renderOnvifSelection();
      renderOnvifListStatus();
    }
  }

  function rebuildMotionRangesToast(result) {
    const job = result && result.motionRangeRebuildJob ? result.motionRangeRebuildJob : result;
    const status = job && job.status ? String(job.status) : "completed";
    const cameras = Number(job && job.cameras) || 0;
    const devices = Number(job && (job.devices || job.devicesDone)) || 0;
    const ranges = Number(job && job.ranges) || 0;
    const errors = Number(job && job.errors) || 0;
    const truncated = job && job.truncated === true;
    const suffix = truncated ? ` · ${tr("truncated", "truncated")}` : "";

    return tr(
      "motionRangesRebuildComplete",
      "Motion ranges пересобраны: status {status}, cameras {cameras}, devices {devices}, ranges {ranges}, errors {errors}",
      { status, cameras, devices, ranges, errors }
    ) + suffix;
  }

  async function bulkDeleteOnvifDevices(ids, options = {}) {
    const selectedIds = Array.from(new Set(ids.filter(Boolean)));
    if (selectedIds.length === 0) throw new Error(tr("onvifDevicesNotSelected", "ONVIF устройства не выбраны"));

    state.onvifEventCollectorsBusy = true;
    renderOnvifEventCollectors();
    renderOnvifSelection();
    try {
      const result = await jsonApi("/api/onvif/devices/bulk", "POST", {
        action: "delete",
        ids: selectedIds
      });
      const ok = Number(result.ok) || 0;
      const failed = Number(result.failed) || 0;
      for (const id of selectedIds) state.onvifSelection.delete(id);
      if (!options.quiet) {
        toast(tr("onvifBulkDeleteResult", "Удаление ONVIF устройств: ok {ok}, ошибок {failed}", { ok, failed }));
      }
      if (state.onvifEditingId && selectedIds.includes(state.onvifEditingId)) {
        resetOnvifForm();
        showOnvifList();
      }
      await loadOnvifDevices();
      await loadOnvifEventCollectors();
    } finally {
      state.onvifEventCollectorsBusy = false;
      renderOnvifEventCollectors();
      renderOnvifSelection();
    }
  }

  async function bulkOnvifEventCollectors(action, ids) {
    const selectedIds = Array.from(new Set(ids.filter(Boolean)));
    if (selectedIds.length === 0) throw new Error(tr("eventCollectorsNotSelected", "Сборщики событий не выбраны"));

    state.onvifEventCollectorsBusy = true;
    renderOnvifEventCollectors();
    renderOnvifSelection();
    try {
      const result = await jsonApi("/api/onvif/events/subscriptions/bulk", "POST", {
        action,
        ids: selectedIds
      });
      const ok = Number(result.ok) || 0;
      const failed = Number(result.failed) || 0;
      toast(tr("collectorBulkResult", "{action} сборщиков: ok {ok}, ошибок {failed}", {
        action: action === "start" ? tr("collectorActionStart", "Запуск") : tr("collectorActionStop", "Остановка"),
        ok,
        failed
      }));
      if (action === "stop") {
        for (const id of selectedIds) state.onvifEventCollectorSelection.delete(id);
      }
      await loadOnvifDevices();
      await loadOnvifEventCollectors();
      if (state.onvifActiveCapability === "events" && state.onvifEditingId) {
        await loadOnvifEvents();
      }
    } finally {
      state.onvifEventCollectorsBusy = false;
      renderOnvifEventCollectors();
      renderOnvifSelection();
    }
  }

  function handleOnvifCapabilityClick(event) {
    if (!(event.target instanceof Element)) return;
    const button = event.target.closest("[data-onvif-capability]");
    if (!button) return;

    const name = button.dataset.onvifCapability;
    if (!name) return;

    state.onvifActiveCapability = name;
    state.onvifEventsPage = 1;
    const device = selectedOnvifDevice();
    renderOnvifCapabilities(device);
    renderOnvifCapabilityWorkbench(device);
    renderOnvifEventsPanel(device);
  }

  function handleOnvifCapabilityAction(event) {
    if (!(event.target instanceof Element)) return;
    const button = event.target.closest("[data-onvif-capability-action]");
    if (!button) return;

    const action = button.dataset.onvifCapabilityAction;
    if (action === "copy-endpoint") {
      guarded(copyActiveOnvifEndpoint);
    } else if (action === "refresh-capabilities") {
      guarded(checkSelectedOnvifDeviceCapabilities);
    } else if (action === "check-device") {
      guarded(() => checkOnvifDevice());
    }
  }

  async function copyActiveOnvifEndpoint() {
    const device = selectedOnvifDevice();
    const capability = activeOnvifCapability(device);
    const endpoint = capability && capability.xaddr;
    if (!endpoint) throw new Error(tr("selectedCapabilityHasNoEndpoint", "У выбранной возможности нет endpoint"));
    await copyToClipboard(endpoint);
    toast(tr("onvifEndpointCopied", "ONVIF endpoint скопирован"));
  }

  async function checkSelectedOnvifDeviceCapabilities() {
    if (!state.onvifEditingId) throw new Error(tr("onvifDeviceNotSelected", "ONVIF устройство не выбрано"));
    const id = state.onvifEditingId;
    state.onvifCapabilitiesChecking = true;
    renderOnvifDevices();
    try {
      const result = await jsonApi("/api/onvif/devices/capabilities/check", "POST", { ids: [id] });
      const failed = Number(result.failed) || 0;
      toast(tr("capabilityCheckComplete", "Проверка возможностей завершена: ok {ok}, ошибок {failed}", { ok: Number(result.ok) || 0, failed }));
      await loadOnvifDevices();
      const current = state.onvifDevices.find((device) => device.id === id);
      if (current) fillOnvifForm(current);
    } finally {
      state.onvifCapabilitiesChecking = false;
      renderOnvifDevices();
    }
  }

  function activeOnvifCapability(device) {
    if (!device || !state.onvifActiveCapability || !device.capabilities) return null;
    return device.capabilities[state.onvifActiveCapability] || null;
  }

  async function loadOnvifEvents(id = state.onvifEditingId, options = {}) {
    if (!id) {
      state.onvifEvents = [];
      state.onvifEventsPage = 1;
      state.onvifEventsTotal = 0;
      state.onvifEventsTotalPages = 1;
      state.onvifEventsStatus = null;
      resetOnvifEventTimelineState();
      renderOnvifEventsPanel(null);
      return;
    }

    state.onvifEventsLoading = true;
    renderOnvifEventsPanel(selectedOnvifDevice());
    try {
      const query = new URLSearchParams({
        page: String(state.onvifEventsPage),
        pageSize: String(state.onvifEventsPageSize),
        timeline: "true"
      });
      const filter = onvifEventsFilterBounds();
      if (filter) {
        query.set("from", new Date(filter.start * 1000).toISOString());
        query.set("to", new Date(filter.end * 1000).toISOString());
      }
      const data = await api(`/api/onvif/devices/${encodeURIComponent(id)}/events?${query.toString()}`);
      state.onvifEvents = Array.isArray(data.events) ? data.events : [];
      state.onvifTimelineEvents = Array.isArray(data.timelineEvents) ? data.timelineEvents : state.onvifEvents;
      state.onvifEventsPage = Number(data.page) || 1;
      state.onvifEventsPageSize = Number(data.pageSize) || state.onvifEventsPageSize;
      state.onvifEventsTotal = Number(data.total) || 0;
      state.onvifEventsTotalPages = Number(data.totalPages) || 1;
      state.onvifEventsStatus = data.status ? { subscription: data.status } : null;
      await loadOnvifEventTimelineRanges(selectedOnvifDevice(), id, {
        force: options.forceRanges === true
      });
    } finally {
      state.onvifEventsLoading = false;
      renderOnvifEventsPanel(selectedOnvifDevice());
    }
  }

  async function loadOnvifEventTimelineRanges(device, expectedDeviceId = state.onvifEditingId, options = {}) {
    const streamName = onvifTimelineStreamName(device);
    if (!streamName) {
      state.onvifTimelineRanges = [];
      state.onvifTimelineRangeStream = null;
      state.onvifTimelineArchiveStart = null;
      state.onvifTimelineArchiveEnd = null;
      state.onvifTimelineRangesLoadedAtMs = 0;
      return;
    }

    if (!options.force && state.onvifTimelineRangeStream === streamName && !state.onvifTimelineRangesLoading) return;

    state.onvifTimelineRangesLoading = true;
    if (!options.silent) renderOnvifEventsPanel(device);
    try {
      // Use the same timeline endpoint as the embed player: it returns only the
      // visible window when from/to are passed and may aggregate tiny adjacent
      // ranges for low zoom levels.
      const data = await api(onvifTimelineRangesPath(streamName));
      if (state.onvifEditingId !== expectedDeviceId) return;
      state.onvifTimelineRanges = onvifTimelineRangesFromResponse(data);
      state.onvifTimelineRangeStream = streamName;
      state.onvifTimelineArchiveStart =
        onvifTimelineTimestampSeconds(data && data.archiveStart) ?? onvifTimelineRangesStart(state.onvifTimelineRanges);
      state.onvifTimelineArchiveEnd =
        onvifTimelineTimestampSeconds(data && data.archiveEnd) ?? onvifTimelineRangesEnd(state.onvifTimelineRanges);
      state.onvifTimelineRangesLoadedAtMs = Date.now();
    } catch (_error) {
      if (state.onvifEditingId !== expectedDeviceId) return;
      state.onvifTimelineRanges = [];
      state.onvifTimelineRangeStream = streamName;
      state.onvifTimelineArchiveStart = null;
      state.onvifTimelineArchiveEnd = null;
      state.onvifTimelineRangesLoadedAtMs = 0;
    } finally {
      if (state.onvifEditingId === expectedDeviceId) {
        state.onvifTimelineRangesLoading = false;
        renderOnvifEventTimeline(selectedOnvifDevice());
      }
    }
  }

  function onvifTimelineRangesFromResponse(data) {
    if (data && Array.isArray(data.ranges)) return data.ranges;
    if (Array.isArray(data) && data[0] && Array.isArray(data[0].ranges)) return data[0].ranges;
    return [];
  }

  function onvifTimelineTimestampSeconds(value) {
    if (value == null || value === "") return null;
    const direct = Number(value);
    if (Number.isFinite(direct)) return direct > 100000000000 ? Math.floor(direct / 1000) : direct;
    const ms = timestampMs(value);
    return Number.isFinite(ms) ? Math.floor(ms / 1000) : null;
  }

  function onvifTimelineRangesStart(ranges) {
    const starts = (Array.isArray(ranges) ? ranges : [])
      .map((range) => Number(range && range.from))
      .filter(Number.isFinite);
    return starts.length > 0 ? Math.min(...starts) : null;
  }

  function onvifTimelineRangesEnd(ranges) {
    const ends = (Array.isArray(ranges) ? ranges : [])
      .map((range) => {
        const start = Number(range && range.from);
        const duration = Number(range && range.duration);
        return Number.isFinite(start) && Number.isFinite(duration) ? start + duration : null;
      })
      .filter(Number.isFinite);
    return ends.length > 0 ? Math.max(...ends) : null;
  }

  async function subscribeOnvifEvents() {
    if (!state.onvifEditingId) throw new Error(tr("onvifDeviceNotSelected", "ONVIF устройство не выбрано"));
    state.onvifEventsLoading = true;
    renderOnvifEventsPanel(selectedOnvifDevice());
    try {
      const data = await jsonApi(
        `/api/onvif/devices/${encodeURIComponent(state.onvifEditingId)}/events/subscribe`,
        "POST",
        {}
      );
      state.onvifEventsStatus = data.subscription ? { subscription: data.subscription } : data;
      toast(tr("onvifEventsSubscriptionStarted", "Подписка на ONVIF события запущена"));
      await loadOnvifDevices();
      await loadOnvifEventCollectors();
      await loadOnvifEvents();
    } finally {
      state.onvifEventsLoading = false;
      renderOnvifEventsPanel(selectedOnvifDevice());
    }
  }

  async function unsubscribeOnvifEvents() {
    if (!state.onvifEditingId) throw new Error(tr("onvifDeviceNotSelected", "ONVIF устройство не выбрано"));
    const data = await jsonApi(
      `/api/onvif/devices/${encodeURIComponent(state.onvifEditingId)}/events/unsubscribe`,
      "POST",
      {}
    );
    state.onvifEventsStatus = data.subscription ? { subscription: data.subscription } : data;
    toast(tr("onvifEventsSubscriptionStopped", "Подписка на ONVIF события остановлена"));
    await loadOnvifDevices();
    await loadOnvifEventCollectors();
    await loadOnvifEvents();
  }

  async function clearOnvifEvents() {
    if (!state.onvifEditingId) throw new Error(tr("onvifDeviceNotSelected", "ONVIF устройство не выбрано"));
    if (!window.confirm(tr("confirmClearOnvifEvents", "Очистить журнал ONVIF событий выбранной камеры?"))) return;
    const data = await api(`/api/onvif/devices/${encodeURIComponent(state.onvifEditingId)}/events`, { method: "DELETE" });
    state.onvifEvents = [];
    state.onvifTimelineEvents = [];
    state.onvifTimelineSelectionStart = null;
    state.onvifTimelineSelectionEnd = null;
    state.onvifEventsPage = 1;
    state.onvifEventsTotal = Number(data.total) || 0;
    state.onvifEventsTotalPages = Number(data.totalPages) || 1;
    state.onvifEventsStatus = data.status ? { subscription: data.status } : null;
    toast(tr("onvifEventsCleared", "Журнал ONVIF событий очищен"));
    renderOnvifEventsPanel(selectedOnvifDevice());
  }

  function onvifEventsAutoRefreshEnabled() {
    return Boolean(
      state.activePage === "onvif" &&
      state.onvifView === "detail" &&
      state.onvifDetailTab === "events" &&
      state.onvifEditingId &&
      els.autoRefreshOnvifEvents &&
      els.autoRefreshOnvifEvents.checked &&
      !state.onvifEventsLoading
    );
  }

  async function deleteOnvifDevice() {
    if (!state.onvifEditingId) throw new Error(tr("onvifDeviceNotSelected", "ONVIF устройство не выбрано"));
    if (!window.confirm(tr("confirmDeleteOnvifDevice", "Удалить ONVIF устройство?"))) return;
    await api(`/api/onvif/devices/${encodeURIComponent(state.onvifEditingId)}`, { method: "DELETE" });
    toast(tr("onvifDeviceDeleted", "ONVIF устройство удалено"));
    resetOnvifForm();
    await loadOnvifDevices();
    await loadOnvifEventCollectors();
  }

  function handleOnvifTableClick(event) {
    if (!(event.target instanceof Element)) return;
    const streamLink = event.target.closest("[data-onvif-open-stream]");
    if (streamLink) {
      event.preventDefault();
      event.stopPropagation();
      const name = streamLink.dataset.onvifOpenStream;
      if (name) guarded(() => openStreamFromOnvif(name));
      return;
    }

    const filterButton = event.target.closest("[data-onvif-filter]");
    if (filterButton) {
      event.preventDefault();
      guarded(() => applyOnvifFilter(filterButton.dataset.onvifFilter, filterButton.dataset.onvifFilterLabel));
      return;
    }

    const row = event.target.closest("[data-onvif-id]");
    const id = row ? row.dataset.onvifId : "";
    const device = state.onvifDevices.find((item) => item.id === id);
    if (!device) return;

    if (event.target.closest("[data-onvif-select]")) {
      return;
    }

    openOnvifDetail(device);
  }

  async function applyOnvifFilter(filter, label) {
    cancelScheduledOnvifFilterLoad();
    const nextFilter = String(filter || "").trim();
    const currentFilter = state.onvifFilter.trim();
    state.onvifFilter = currentFilter.toLowerCase() === nextFilter.toLowerCase() ? "" : nextFilter;
    state.onvifPage = 1;
    if (els.onvifFilter) els.onvifFilter.value = state.onvifFilter;
    await loadOnvifDevices();
    toast(state.onvifFilter
      ? tr("filterApplied", "Фильтр: {label}", { label: label || state.onvifFilter })
      : tr("filterCleared", "Фильтр сброшен"));
  }

  function handleOnvifTableChange(event) {
    const target = event.target;
    if (!(target instanceof HTMLInputElement) || !target.dataset.onvifSelect) return;
    if (target.checked) state.onvifSelection.add(target.dataset.onvifSelect);
    else state.onvifSelection.delete(target.dataset.onvifSelect);
    renderOnvifSelection();
  }

  function handleOnvifDetailWorkspaceClick(event) {
    if (!(event.target instanceof Element)) return;
    const link = event.target.closest("[data-onvif-open-stream]");
    if (!link) return;
    event.preventDefault();
    const name = link.dataset.onvifOpenStream;
    if (name) guarded(() => openStreamFromOnvif(name));
  }

  async function openStreamFromOnvif(name) {
    state.summaryFilter = null;
    state.streamTagFilter = null;
    state.streamFilter = name;
    state.streamPage = 1;
    if (els.streamSearch) els.streamSearch.value = name;
    switchPage("main");
    if (state.streams.length === 0 || !state.streams.some((stream) => stream.name === name)) {
      await loadStreams(true, { refreshRanges: false });
    }
    const stream = state.streams.find((item) => item.name === name);
    if (!stream) throw new Error(tr("streamNotFound", "Поток {name} не найден", { name }));
    await selectStream(name);
  }

  async function openAgentFromOnvif(agentId) {
    state.selectedAgentId = agentId;
    state.agentCreatingNew = false;
    markAgentFormClean();
    switchPage("agents");
    await loadAgentDetail(agentId);
  }

  async function openOnvifDeviceFromLog(context) {
    if (!licenseFeatureEnabled("onvif")) throw new Error("ONVIF is disabled by license");
    const id = (context && context.id) || "";
    const host = (context && context.host) || "";
    const label = (context && context.label) || "";
    const filter = host || label || id;

    if (!filter) throw new Error(tr("logHasNoOnvifDeviceLink", "В логе нет ссылки на ONVIF устройство"));

    state.onvifFilter = filter;
    state.onvifPage = 1;
    if (els.onvifFilter) els.onvifFilter.value = filter;
    switchPage("onvif");
    showOnvifList();
    await loadOnvifDevices();

    const device = state.onvifDevices.find((item) => onvifDeviceMatchesLogContext(item, { id, host, label })) ||
      state.onvifDevices[0];

    if (!device) throw new Error(tr("onvifDeviceNamedNotFound", "ONVIF устройство {name} не найдено", { name: label || host || id }));
    openOnvifDetail(device, { tab: "events" });
  }

  function onvifDeviceMatchesLogContext(device, context) {
    if (!device) return false;
    if (context.id && device.id === context.id) return true;
    if (context.host && device.host === context.host) return true;

    const streams = Array.isArray(device.sourceStreams) ? device.sourceStreams : [];
    return Boolean(context.label) && (
      device.name === context.label ||
      streams.includes(context.label)
    );
  }

  async function openSelectedStreamOnvif() {
    if (!licenseFeatureEnabled("onvif")) throw new Error("ONVIF is disabled by license");
    const stream = selectedStream();
    if (!stream) throw new Error(tr("streamNotSelected", "Поток не выбран"));
    if (state.onvifScanning) throw new Error(tr("waitForOnvifScan", "Дождитесь завершения сканирования ONVIF"));

    const match = await findOnvifDeviceForStream(stream);
    state.onvifFilter = match.filter || stream.name;
    state.onvifPage = 1;
    if (els.onvifFilter) els.onvifFilter.value = state.onvifFilter;
    switchPage("onvif");
    showOnvifList();
    await loadOnvifDevices();

    const device = match.device
      ? state.onvifDevices.find((item) => item.id === match.device.id) || match.device
      : findOnvifDeviceInListForStream(state.onvifDevices, stream);

    if (device) {
      openOnvifDetail(device, { tab: "events" });
      return;
    }

    await scanSelectedStreamOnvif(stream);
  }

  async function findOnvifDeviceForStream(stream) {
    const terms = onvifStreamLookupTerms(stream);

    for (const term of terms) {
      const query = new URLSearchParams({
        q: term,
        page: "1",
        pageSize: "200"
      });
      const data = await api(`/api/onvif/devices?${query.toString()}`);
      const devices = Array.isArray(data.devices) ? data.devices : [];
      const device = findOnvifDeviceInListForStream(devices, stream);
      if (device) return { device, filter: term };
    }

    return { device: null, filter: terms[0] || (stream && stream.name) || "" };
  }

  function onvifStreamLookupTerms(stream) {
    const url = parseRtspUrl(stream && stream.source);
    return uniqueNonEmpty([
      stream && stream.name,
      url && url.hostname,
      url && url.host
    ]);
  }

  function findOnvifDeviceInListForStream(devices, stream) {
    if (!Array.isArray(devices) || devices.length === 0) return null;

    let bestDevice = null;
    let bestScore = 0;
    for (const device of devices) {
      const score = onvifDeviceStreamMatchScore(device, stream);
      if (score > bestScore) {
        bestDevice = device;
        bestScore = score;
      }
    }
    return bestDevice;
  }

  function onvifDeviceStreamMatchScore(device, stream) {
    if (!device || !stream) return 0;
    const streamName = String(stream.name || "").trim();
    const streams = Array.isArray(device.sourceStreams) ? device.sourceStreams.map((value) => String(value || "").trim()) : [];

    if (streamName && streams.includes(streamName)) return 100;
    if (streamName && String(device.name || "").trim() === streamName) return 90;

    const url = parseRtspUrl(stream.source);
    if (url && sameHost(device.host, url.hostname)) return 50;
    return 0;
  }

  function sameHost(left, right) {
    return String(left || "").trim().toLowerCase() === String(right || "").trim().toLowerCase();
  }

  function uniqueNonEmpty(values) {
    const seen = new Set();
    const result = [];
    for (const value of values) {
      const text = String(value || "").trim();
      const key = text.toLowerCase();
      if (!text || seen.has(key)) continue;
      seen.add(key);
      result.push(text);
    }
    return result;
  }

  async function scanSelectedStreamOnvif(stream) {
    const draft = onvifDraftFromStream(stream);
    if (!draft) {
      throw new Error(tr("streamHasNoRtspForOnvif", "У потока {name} нет RTSP URL, по которому можно заполнить ONVIF", { name: stream.name }));
    }

    state.onvifScanSummary = null;
    setOnvifScanning(true);

    try {
      const preview = await jsonApi("/api/onvif/devices/scan-stream", "POST", {
        name: stream.name,
        dryRun: true
      });
      applyOnvifScanSummary(preview);

      if (!onvifScanHasProposal(preview)) {
        toast(tr("onvifAutodiscoveryNoEndpoint", "ONVIF автопоиск для {name} не нашёл endpoint, проверьте порт и путь вручную", { name: stream.name }));
        return openOnvifDraft(draft);
      }

      if (!window.confirm(onvifScanConfirmMessage(stream, preview))) {
        toast(tr("onvifDeviceAddCancelled", "Добавление ONVIF устройства для {name} отменено", { name: stream.name }));
        return openOnvifDraft(draft);
      }

      const data = await jsonApi("/api/onvif/devices/scan-stream", "POST", {
        name: stream.name,
        confirm: true
      });
      applyOnvifScanSummary(data);
      await loadOnvifDevices();

      const device = state.onvifDevices.find((item) => {
        const streams = Array.isArray(item.sourceStreams) ? item.sourceStreams : [];
        return streams.includes(stream.name);
      }) || state.onvifDevices[0];

      if (device) {
        toast(tr("onvifDeviceForStreamFound", "ONVIF устройство для {name} найдено", { name: stream.name }));
        openOnvifDetail(device, { tab: "edit" });
        return;
      }

      toast(tr("onvifDeviceSavedOutsideFilter", "ONVIF устройство для {name} сохранено, но не попало в текущий фильтр", { name: stream.name }));
    } catch (error) {
      console.warn("Selected stream ONVIF scan failed", error);
      toast(tr("onvifAutodiscoveryFailed", "ONVIF автопоиск для {name} не выполнен, заполните параметры вручную", { name: stream.name }));
    } finally {
      setOnvifScanning(false);
    }

    openOnvifDraft(draft);
  }

  function onvifScanHasProposal(data) {
    return onvifScanProposalDevices(data).length > 0;
  }

  function onvifScanProposalDevices(data) {
    return []
      .concat(Array.isArray(data && data.proposedAdded) ? data.proposedAdded : [])
      .concat(Array.isArray(data && data.proposedUpdated) ? data.proposedUpdated : []);
  }

  function onvifScanConfirmMessage(stream, data) {
    const added = Array.isArray(data && data.proposedAdded) ? data.proposedAdded : [];
    const updated = Array.isArray(data && data.proposedUpdated) ? data.proposedUpdated : [];
    const lines = [tr("onvifParametersFoundForStream", "Найдены ONVIF параметры для потока {name}.", { name: stream.name })];

    if (added.length > 0) {
      lines.push("");
      lines.push(tr("addDeviceColon", "Добавить устройство:"));
      lines.push(...added.slice(0, 3).map((device) => `- ${onvifDeviceConfirmLabel(device)}`));
    }

    if (updated.length > 0) {
      lines.push("");
      lines.push(tr("linkExistingDeviceColon", "Привязать существующее устройство:"));
      lines.push(...updated.slice(0, 3).map((device) => `- ${onvifDeviceConfirmLabel(device)}`));
    }

    const displayed = Math.min(added.length, 3) + Math.min(updated.length, 3);
    const hidden = added.length + updated.length - displayed;
    if (hidden > 0) lines.push(tr("andMoreListItem", "- и ещё {count}", { count: hidden }));

    const failed = Number(data && data.failed) || 0;
    if (failed > 0) lines.push(`\n${tr("unsuitableVariants", "Не подошло вариантов: {count}", { count: failed })}`);

    lines.push("");
    lines.push(tr("saveChangesQuestion", "Сохранить изменения?"));
    return lines.join("\n");
  }

  function onvifDeviceConfirmLabel(device) {
    const name = device && device.name ? `${device.name} · ` : "";
    const host = device && device.host ? device.host : "-";
    const port = device && device.port ? device.port : 80;
    const path = device && device.path ? device.path : "";
    return `${name}${host}:${port}${path}`;
  }

  function openOnvifDraft(device) {
    state.onvifView = "detail";
    state.onvifDetailTab = "edit";
    fillOnvifForm(device, { loadEvents: false });
  }

  function onvifDraftFromStream(stream) {
    const url = parseRtspUrl(stream && stream.source);
    if (!url) return null;

    return {
      id: "",
      name: stream.name || url.hostname,
      host: url.hostname,
      port: 80,
      path: "/onvif/device_service",
      username: decodeUrlPart(url.username),
      password: decodeUrlPart(url.password),
      enabled: true,
      eventsRetentionDays: retentionDurationDaysOrNull(stream.retentionDays),
      eventsPullIntervalMs: null,
      sourceStreams: stream.name ? [stream.name] : []
    };
  }

  function parseRtspUrl(source) {
    const text = String(source || "").trim();
    if (!text) return null;

    try {
      const url = new URL(text);
      if (!["rtsp:", "rtsps:"].includes(url.protocol)) return null;
      if (!url.hostname) return null;
      return url;
    } catch (_error) {
      return null;
    }
  }

  function decodeUrlPart(value) {
    try {
      return decodeURIComponent(value || "");
    } catch (_error) {
      return value || "";
    }
  }

  function positiveNumberOrNull(value) {
    const number = Number(value);
    return Number.isFinite(number) && number > 0 ? number : null;
  }

  function retentionDurationDaysOrNull(value) {
    const text = String(value ?? "").trim();
    if (!text) return null;
    const match = text.match(/^([+-]?(?:\d+(?:\.\d+)?|\.\d+))\s*([dDhHmM]?)$/);
    if (!match) return positiveNumberOrNull(value);
    const number = Number(match[1]);
    if (!Number.isFinite(number) || number <= 0) return null;
    const unit = match[2].toLowerCase();
    if (unit === "h") return number / 24;
    if (unit === "m") return number / (24 * 60);
    return number;
  }

  function handleOnvifCollectorsChange(event) {
    const target = event.target;
    if (!(target instanceof HTMLInputElement) || !target.dataset.onvifCollectorSelect) return;
    if (target.checked) state.onvifEventCollectorSelection.add(target.dataset.onvifCollectorSelect);
    else state.onvifEventCollectorSelection.delete(target.dataset.onvifCollectorSelect);
    renderOnvifEventCollectors();
  }

  function handleOnvifCollectorsClick(event) {
    if (!(event.target instanceof Element)) return;
    const streamLink = event.target.closest("[data-onvif-open-stream]");
    if (streamLink) {
      event.preventDefault();
      const name = streamLink.dataset.onvifOpenStream;
      if (name) guarded(() => openStreamFromOnvif(name));
      return;
    }

    const filterButton = event.target.closest("[data-onvif-filter]");
    if (filterButton) {
      event.preventDefault();
      event.stopPropagation();
      guarded(() => applyOnvifFilter(filterButton.dataset.onvifFilter, filterButton.dataset.onvifFilterLabel));
      return;
    }

    const button = event.target.closest("[data-onvif-collector-action]");
    if (button) {
      const action = button.dataset.onvifCollectorAction;
      const id = button.dataset.onvifCollectorId;
      if (!action || !id) return;
      guarded(() => bulkOnvifEventCollectors(action, [id]));
      return;
    }

    if (event.target.closest("[data-onvif-collector-select]")) return;

    const row = event.target.closest("[data-onvif-collector-id]");
    const id = row ? row.dataset.onvifCollectorId : "";
    const collector = state.onvifEventCollectors.find((item) => item.deviceId === id);
    if (collector) selectOnvifEventCollector(collector);
  }

  function handleOnvifAgentCollectorsClick(event) {
    if (!(event.target instanceof Element)) return;

    const streamLink = event.target.closest("[data-onvif-open-stream]");
    if (streamLink) {
      event.preventDefault();
      const name = streamLink.dataset.onvifOpenStream;
      if (name) guarded(() => openStreamFromOnvif(name));
      return;
    }

    const agentLink = event.target.closest("[data-onvif-open-agent]");
    if (agentLink) {
      event.preventDefault();
      const agentId = agentLink.dataset.onvifOpenAgent;
      if (agentId) guarded(() => openAgentFromOnvif(agentId));
    }
  }

  function selectOnvifEventCollector(collector) {
    const device = onvifDeviceFromCollector(collector);
    openOnvifDetail(device, { tab: "events", loadEvents: false });
  }

  function onvifDeviceFromCollector(collector) {
    const id = collector.deviceId || "";
    const existing = state.onvifDevices.find((device) => device.id === id) ||
      (state.onvifSelectedDevice && state.onvifSelectedDevice.id === id ? state.onvifSelectedDevice : null);
    if (existing) return existing;

    return {
      id,
      name: collector.deviceName || id,
      host: collector.host || "",
      port: collector.port || 80,
      path: collector.path || "/onvif/device_service",
      enabled: true,
      eventsEnabled: collector.eventsEnabled === true,
      eventsRetentionDays: collector.retentionDays,
      eventsPullIntervalMs: collector.pullIntervalMs,
      sourceStreams: Array.isArray(collector.sourceStreams) ? collector.sourceStreams : [],
      capabilitiesStatus: collector.supported === false ? "error" : "ok",
      capabilities: {
        events: {
          available: collector.supported !== false,
          xaddr: collector.eventsXaddr || "",
          features: {
            WSPullPointSupport: collector.pullPointSupported !== false
          }
        }
      }
    };
  }

  function setOnvifPage(page) {
    cancelScheduledOnvifFilterLoad();
    state.onvifPage = Math.max(1, Math.min(page, state.onvifTotalPages || 1));
    guarded(loadOnvifDevices);
  }

  function setOnvifPageSize(value) {
    const parsed = Number(value);
    if (!STREAM_PAGE_SIZE_OPTIONS.includes(parsed)) return;
    cancelScheduledOnvifFilterLoad();
    state.onvifPageSize = parsed;
    state.onvifPage = 1;
    guarded(loadOnvifDevices);
  }

  function scheduleOnvifFilterLoad() {
    state.onvifFilter = els.onvifFilter.value;
    state.onvifPage = 1;
    state.onvifDevicesRequestId += 1;
    state.onvifDevicesLoading = true;
    renderOnvifListStatus();
    renderOnvifPagination();

    cancelScheduledOnvifFilterLoad();
    onvifFilterTimer = window.setTimeout(() => {
      onvifFilterTimer = null;
      guarded(loadOnvifDevices);
    }, ONVIF_FILTER_DEBOUNCE_MS);
  }

  function cancelScheduledOnvifFilterLoad() {
    if (!onvifFilterTimer) return;
    window.clearTimeout(onvifFilterTimer);
    onvifFilterTimer = null;
  }

  function setOnvifCollectorsPage(page) {
    state.onvifEventCollectorsPage = Math.max(1, Math.min(page, totalOnvifEventCollectorsPages()));
    renderOnvifEventCollectors();
  }

  function setOnvifCollectorsPageSize(value) {
    const parsed = Number(value);
    if (!STREAM_PAGE_SIZE_OPTIONS.includes(parsed)) return;
    state.onvifEventCollectorsPageSize = parsed;
    state.onvifEventCollectorsPage = 1;
    renderOnvifEventCollectors();
  }

  function setOnvifAgentCollectorsPage(page) {
    state.onvifAgentCollectorsPage = Math.max(1, Math.min(page, totalOnvifAgentCollectorsPages()));
    renderOnvifAgentCollectors();
  }

  function setOnvifAgentCollectorsPageSize(value) {
    const parsed = Number(value);
    if (!STREAM_PAGE_SIZE_OPTIONS.includes(parsed)) return;
    state.onvifAgentCollectorsPageSize = parsed;
    state.onvifAgentCollectorsPage = 1;
    renderOnvifAgentCollectors();
  }

  function setOnvifEventsPage(page) {
    state.onvifEventsPage = Math.max(1, Math.min(page, state.onvifEventsTotalPages || 1));
    guarded(() => loadOnvifEvents());
  }

  function setOnvifEventsPageSize(value) {
    const parsed = Number(value);
    if (!STREAM_PAGE_SIZE_OPTIONS.includes(parsed)) return;
    state.onvifEventsPageSize = parsed;
    state.onvifEventsPage = 1;
    guarded(() => loadOnvifEvents());
  }

  function hlsSessionTypes(session) {
    const types = Array.isArray(session.types) ? session.types : Object.keys(session.requestTypes || {});
    return types.join(", ");
  }

  function formatWebRtcAge(session) {
    if (Number.isFinite(Number(session.ageMs))) return formatSessionDurationMs(session.ageMs);
    if (Number.isFinite(Number(session.ageSeconds))) return formatSessionDurationMs(Number(session.ageSeconds) * 1000);
    return "";
  }

  function hlsLastSeen(session) {
    const lastSeen = Number(session.lastSeenUnix);
    if (!Number.isFinite(lastSeen) || lastSeen <= 0) return "";
    const age = numberValue(session.ageSeconds);
    return `${formatDateTime(lastSeen)} · ${age}s ago`;
  }

  function formatSessionDurationMs(value) {
    const ms = numberValue(value);
    if (ms <= 0) return "";
    const seconds = Math.floor(ms / 1000);
    return formatDurationSeconds(seconds);
  }

  function formatDurationMs(value) {
    const ms = Number(value);
    if (!Number.isFinite(ms) || ms < 0) return "-";
    return formatDurationSeconds(ms / 1000);
  }

  function formatDurationSeconds(value) {
    const seconds = Math.floor(numberValue(value));
    if (seconds <= 0) return "0s";
    if (seconds >= 3600) return `${Math.floor(seconds / 3600)}h ${Math.floor((seconds % 3600) / 60)}m`;
    if (seconds >= 60) return `${Math.floor(seconds / 60)}m ${seconds % 60}s`;
    return `${seconds}s`;
  }

  function formatBytes(value) {
    const bytes = numberValue(value);
    if (bytes >= 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
    if (bytes >= 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
    if (bytes >= 1024) return `${Math.round(bytes / 1024)} KB`;
    return `${bytes} B`;
  }

  function formatLogTime(value) {
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) return "--:--:--";
    return date.toLocaleTimeString(currentLocale(), {
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit"
    });
  }

  function formatLogDateTime(value) {
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) return "";
    return date.toLocaleString(currentLocale(), {
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit"
    });
  }

  function localizeLogTimestamps(value) {
    return String(value || "").replace(LOG_ISO_TIMESTAMP_RE, (timestamp) => formatLogDateTime(timestamp) || timestamp);
  }

  function formatProbeDuration(value) {
    const number = Number(value);
    if (!Number.isFinite(number) || number <= 0) return "-";
    if (number >= 3600) return `${(number / 3600).toFixed(2)} h`;
    if (number >= 60) return `${(number / 60).toFixed(2)} min`;
    return `${number.toFixed(2)} s`;
  }

  function formatProbeBitrate(value) {
    const number = Number(value);
    if (!Number.isFinite(number) || number <= 0) return "-";
    if (number >= 1000000) return `${(number / 1000000).toFixed(2)} Mbps`;
    if (number >= 1000) return `${Math.round(number / 1000)} Kbps`;
    return `${number} bps`;
  }

  function listFromTextarea(value) {
    const trimmed = value.trim();
    if (!trimmed) return [];

    if (trimmed.startsWith("[")) {
      try {
        const parsed = JSON.parse(trimmed);
        if (Array.isArray(parsed) && parsed.every((item) => typeof item === "string")) {
          return parsed.map((item) => item.trim()).filter(Boolean);
        }
      } catch (_error) {
        // Fall back to one-argument-per-line parsing below.
      }
    }

    return trimmed
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter(Boolean);
  }

  function lines(value) {
    return Array.isArray(value) ? value.join("\n") : "";
  }

  function formatDateTime(unix) {
    return new Date(unix * 1000).toLocaleString(currentLocale());
  }

  function formatIsoDateTime(value) {
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) return value || "-";
    return date.toLocaleString(currentLocale());
  }

  function formatNonZeroIsoDateTime(value) {
    if (value == null || value === "" || value === 0 || value === "0") return "";
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) return value || "";
    if (date.getTime() <= 1000) return "";
    return date.toLocaleString(currentLocale());
  }

  function formatOptionalIsoDateTime(value) {
    return value ? formatIsoDateTime(value) : "";
  }

  function timestampMs(value) {
    if (typeof value === "number" && Number.isFinite(value)) {
      return value > 10_000_000_000 ? Math.floor(value) : Math.floor(value * 1000);
    }

    if (typeof value === "string" && value.trim()) {
      const numeric = Number(value);
      if (Number.isFinite(numeric)) {
        return numeric > 10_000_000_000 ? Math.floor(numeric) : Math.floor(numeric * 1000);
      }

      const parsed = new Date(value).getTime();
      return Number.isFinite(parsed) ? parsed : null;
    }

    return null;
  }

  function nowUnix() {
    return Math.floor(Date.now() / 1000);
  }

  function currentLocale() {
    return window.SesameI18n ? window.SesameI18n.locale() : [];
  }

  function tr(key, fallback, params = {}) {
    const source = String(key == null ? "" : key);
    const translated = window.SesameI18n ? window.SesameI18n.t(source, params) : source;
    if (translated !== source) return translated;

    let value = fallback == null ? source : String(fallback);
    Object.entries(params || {}).forEach(([name, replacement]) => {
      value = value.replaceAll(`{${name}}`, String(replacement));
    });
    return value;
  }

  function streamNameValidationMessage() {
    return tr(
      "streamNameAllowedChars",
      "Имя должно начинаться с латинской буквы или цифры и содержать только латиницу, цифры, точку, дефис и подчёркивание."
    );
  }

  function validStreamName(name) {
    return (
      typeof name === "string" &&
      name.length > 0 &&
      name.length <= STREAM_NAME_MAX_LENGTH &&
      STREAM_NAME_RE.test(name)
    );
  }

  function requireValidStreamName(name) {
    if (!validStreamName(name)) throw new Error(streamNameValidationMessage());
  }

  function syncStreamNameConstraint(stream) {
    if (!els.name) return;
    const title = streamNameValidationMessage();
    if (els.name.getAttribute("title") !== title) els.name.setAttribute("title", title);
    if (stream && !validStreamName(stream.name)) {
      if (els.name.hasAttribute("pattern")) els.name.removeAttribute("pattern");
      return;
    }
    if (els.name.getAttribute("pattern") !== STREAM_NAME_PATTERN) {
      els.name.setAttribute("pattern", STREAM_NAME_PATTERN);
    }
  }

  function formatNumber(value) {
    if (value == null || Number.isNaN(Number(value))) return "-";
    return Number(value).toLocaleString(currentLocale(), { maximumFractionDigits: 1 });
  }

  function numberValue(value) {
    const number = Number(value);
    return Number.isFinite(number) ? number : 0;
  }

  function numberOrNull(value) {
    if (value == null || String(value).trim() === "") return null;
    const number = Number(value);
    return Number.isFinite(number) ? number : null;
  }

  function resolutionText(video) {
    const width = numberValue(video.width);
    const height = numberValue(video.height);
    return width > 0 && height > 0 ? `${width}x${height}` : "";
  }

  function escapeHtml(value) {
    return String(value).replace(/[&<>"']/g, (char) => {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#039;" }[char];
    });
  }

  function wireEvents() {
    applyQueryToken();
    els.tokenInput.value = token();
    document.addEventListener("sesame:i18n", renderLocalizedAdminState);
    if (els.adminLoginForm) {
      els.adminLoginForm.addEventListener("submit", (event) => guarded(() => loginAdmin(event)));
    }
    if (els.firstRunPasswordForm) {
      els.firstRunPasswordForm.addEventListener("submit", (event) => guarded(() => saveFirstRunAdminPassword(event)));
    }
    if (els.adminPasswordForm) {
      els.adminPasswordForm.addEventListener("submit", (event) => guarded(() => saveAdminPassword(event)));
    }
    if (els.adminLogout) {
      els.adminLogout.addEventListener("click", () => guarded(logoutAdmin));
    }
    els.tokenForm.addEventListener("submit", async (event) => {
      event.preventDefault();
      sessionStorage.setItem(MANAGEMENT_TOKEN_KEY, els.tokenInput.value.trim());
      await guarded(loadAdminSession);
      await guarded(loadServerConfig);
      await guarded(() => loadStreams(true));
    });
    if (els.rotateManagementToken) {
      els.rotateManagementToken.addEventListener("click", () => guarded(rotateManagementToken));
    }
    if (els.licenseRenewNow) {
      els.licenseRenewNow.addEventListener("click", () => guarded(renewLicenseNow));
    }
    if (els.updateCheckNow) {
      els.updateCheckNow.addEventListener("click", () => guarded(checkUpdatesNow));
    }
    if (els.updateStart) {
      els.updateStart.addEventListener("click", () => guarded(startUpdateNow));
    }
    if (els.updateHotPatchStart) {
      els.updateHotPatchStart.addEventListener("click", () => guarded(startHotPatchNow));
    }
    if (els.updateRollback) {
      els.updateRollback.addEventListener("click", () => guarded(rollbackUpdateNow));
    }
    if (els.updateBannerStart) {
      els.updateBannerStart.addEventListener("click", () => guarded(startUpdateNow));
    }
    if (els.updateBannerDismiss) {
      els.updateBannerDismiss.addEventListener("click", dismissUpdateBanner);
    }
    if (els.updateLogAutoScroll) {
      els.updateLogAutoScroll.checked = state.updateLogAutoScroll;
      els.updateLogAutoScroll.addEventListener("change", () => {
        state.updateLogAutoScroll = els.updateLogAutoScroll.checked;
        if (state.updateLogAutoScroll && els.updateLogTail) {
          els.updateLogTail.scrollTop = els.updateLogTail.scrollHeight;
        }
      });
    }
    if (els.copyGeneratedManagementToken) {
      els.copyGeneratedManagementToken.addEventListener("click", () =>
        guarded(async () => {
          await copyToClipboard(els.generatedManagementToken.value);
          toast(tr("managementTokenCopied", "Management token скопирован"));
        })
      );
    }
    els.clearToken.addEventListener("click", async () => {
      clearManagementToken();
      await guarded(loadAdminSession);
      await guarded(loadServerConfig);
      await guarded(() => loadStreams(true));
    });
    els.globalConfigForm.addEventListener("submit", (event) => guarded(() => saveServerConfig(event)));
    if (els.refreshOrphanArchives) {
      els.refreshOrphanArchives.addEventListener("click", () => guarded(refreshOrphanArchives));
    }
    if (els.deleteOrphanArchives) {
      els.deleteOrphanArchives.addEventListener("click", () => guarded(deleteOrphanArchives));
    }
    if (els.runtimeTuningForm) {
      els.runtimeTuningForm.addEventListener("submit", (event) => guarded(() => saveRuntimeTuning(event)));
    }
    if (els.refreshRuntimeTuning) {
      els.refreshRuntimeTuning.addEventListener("click", () => guarded(loadRuntimeTuning));
    }
    if (els.resetRuntimeTuning) {
      els.resetRuntimeTuning.addEventListener("click", () => guarded(resetRuntimeTuning));
    }
    if (els.persistRuntimeTuningStartup) {
      els.persistRuntimeTuningStartup.addEventListener("click", () =>
        guarded(persistRuntimeTuningStartup)
      );
    }
    if (els.refreshStorageVolumes) {
      els.refreshStorageVolumes.addEventListener("click", () => guarded(loadStorageVolumes));
    }
    if (els.storageConfigForm) {
      els.storageConfigForm.addEventListener("change", markStorageConfigDirty);
      els.storageConfigForm.addEventListener("submit", (event) => guarded(() => saveStorageConfig(event)));
    }
    if (els.storageVolumeForm) {
      els.storageVolumeForm.addEventListener("input", markStorageVolumeFormDirty);
      els.storageVolumeForm.addEventListener("change", markStorageVolumeFormDirty);
      els.storageVolumeForm.addEventListener("submit", (event) => guarded(() => saveStorageVolume(event)));
    }
    if (els.storageVolumeNew) {
      els.storageVolumeNew.addEventListener("click", startNewStorageVolume);
    }
    if (els.storageVolumeDelete) {
      els.storageVolumeDelete.addEventListener("click", () => guarded(deleteStorageVolume));
    }
    if (els.refreshMultiBitrateStreams) {
      els.refreshMultiBitrateStreams.addEventListener("click", () =>
        guarded(async () => {
          if (!confirmDiscardMultiBitrateChanges()) return;
          state.multiBitrateFormDirty = false;
          await loadMultiBitrateStreams();
        })
      );
    }
    if (els.newMultiBitrateStream) {
      els.newMultiBitrateStream.addEventListener("click", startNewMultiBitrateStream);
    }
    if (els.multiBitrateSearch) {
      els.multiBitrateSearch.addEventListener("input", () => {
        state.multiBitrateFilter = els.multiBitrateSearch.value;
        renderMultiBitrateStreams();
      });
    }
    if (els.multiBitrateList) {
      els.multiBitrateList.addEventListener("click", (event) => {
        if (!(event.target instanceof Element)) return;
        const item = event.target.closest("[data-multibitrate-name]");
        if (item && item.dataset.multibitrateName) selectMultiBitrateStream(item.dataset.multibitrateName);
      });
    }
    if (els.multiBitrateForm) {
      els.multiBitrateForm.addEventListener("input", markMultiBitrateFormDirty);
      els.multiBitrateForm.addEventListener("change", markMultiBitrateFormDirty);
      els.multiBitrateForm.addEventListener("submit", (event) => guarded(() => saveMultiBitrateStream(event)));
    }
    if (els.addMultiBitrateVariant) {
      els.addMultiBitrateVariant.addEventListener("click", addMultiBitrateVariantRow);
    }
    if (els.multiBitrateVariantList) {
      els.multiBitrateVariantList.addEventListener("click", (event) => {
        if (!(event.target instanceof Element)) return;
        const button = event.target.closest("[data-remove-multibitrate-variant]");
        if (button) removeMultiBitrateVariantRow(button);
      });
    }
    if (els.deleteMultiBitrateStream) {
      els.deleteMultiBitrateStream.addEventListener("click", () => guarded(deleteSelectedMultiBitrateStream));
    }
    if (els.storageVolumeList) {
      els.storageVolumeList.addEventListener("pointerdown", beginStorageCatalogConcurrencyEdit);
      els.storageVolumeList.addEventListener("pointerdown", beginStorageCatalogRebuildModeEdit);
      els.storageVolumeList.addEventListener("focusin", beginStorageCatalogConcurrencyEdit);
      els.storageVolumeList.addEventListener("focusin", beginStorageCatalogRebuildModeEdit);
      els.storageVolumeList.addEventListener("input", handleStorageCatalogConcurrencyInput);
      els.storageVolumeList.addEventListener("input", handleStorageCatalogRebuildModeInput);
      els.storageVolumeList.addEventListener("click", (event) => {
        if (!(event.target instanceof Element)) return;
        const cancelButton = event.target.closest("[data-storage-catalog-job-cancel]");
        if (cancelButton) {
          guarded(() => cancelStorageCatalogJob(cancelButton.dataset.storageCatalogJobCancel));
          return;
        }
        if (event.target.closest("[data-storage-rebuild-mode]")) return;
        const button = event.target.closest("[data-storage-volume-action]");
        if (!button) return;
        guarded(() => runStorageVolumeAction(button.dataset.storageVolumeId, button.dataset.storageVolumeAction));
      });
      els.storageVolumeList.addEventListener("change", (event) => {
        if (!(event.target instanceof Element)) return;
        if (storageCatalogConcurrencyInput(event)) {
          handleStorageCatalogConcurrencyChange(event);
          return;
        }
        const rebuildMode = event.target.closest("[data-storage-rebuild-mode]");
        if (!rebuildMode) return;
        rememberStorageCatalogRebuildMode(rebuildMode);
      });
    }
    if (els.streamCatalogOperation) {
      els.streamCatalogOperation.addEventListener("pointerdown", beginStorageCatalogConcurrencyEdit);
      els.streamCatalogOperation.addEventListener("focusin", beginStorageCatalogConcurrencyEdit);
      els.streamCatalogOperation.addEventListener("input", handleStorageCatalogConcurrencyInput);
      els.streamCatalogOperation.addEventListener("change", handleStorageCatalogConcurrencyChange);
      els.streamCatalogOperation.addEventListener("click", (event) => {
        if (!(event.target instanceof Element)) return;
        const cancelButton = event.target.closest("[data-storage-catalog-job-cancel]");
        if (cancelButton) guarded(() => cancelStorageCatalogJob(cancelButton.dataset.storageCatalogJobCancel));
      });
    }
    els.streamSearch.addEventListener("input", () => {
      state.streamFilter = els.streamSearch.value;
      state.summaryFilter = null;
      state.streamTagFilter = null;
      state.streamPage = 1;
      renderStreams();
    });
    els.streamSummary.addEventListener("click", handleStreamSummaryClick);
    els.firstStreamPage.addEventListener("click", () => setStreamPage(1));
    els.prevStreamPage.addEventListener("click", () => setStreamPage(state.streamPage - 1));
    els.nextStreamPage.addEventListener("click", () => setStreamPage(state.streamPage + 1));
    els.lastStreamPage.addEventListener("click", () => setStreamPage(totalStreamPages()));
    els.streamPageSize.addEventListener("change", () => setStreamPageSize(els.streamPageSize.value));
    els.selectVisibleStreams.addEventListener("click", selectVisibleStreams);
    els.selectAllStreams.addEventListener("click", selectAllStreams);
    els.clearStreamSelection.addEventListener("click", clearBulkSelection);
    els.bulkActionButtons.forEach((button) => {
      button.addEventListener("click", () => guarded(() => bulkAction(button.dataset.bulkAction)));
    });
    els.streamList.addEventListener("click", handleStreamListClick);
    els.streamList.addEventListener("change", handleStreamListChange);
    els.streamList.addEventListener("keydown", handleStreamListKeydown);
    els.streamsSidebar.addEventListener("scroll", updateStreamSidebarScrollTop, { passive: true });
    els.streamSidebarScrollTop.addEventListener("click", scrollStreamsSidebarTop);
    els.onvifListPanel.addEventListener("scroll", updateOnvifColumnScrollTops, { passive: true });
    els.onvifDeviceWorkspace.addEventListener("scroll", updateOnvifColumnScrollTops, { passive: true });
    els.onvifListScrollTop.addEventListener("click", () => {
      scrollPanelTop(els.onvifListPanel);
      updateOnvifColumnScrollTops();
    });
    els.onvifWorkspaceScrollTop.addEventListener("click", () => {
      scrollPanelTop(els.onvifDeviceWorkspace);
      updateOnvifColumnScrollTops();
    });
    window.addEventListener("resize", () => {
      updateStreamSidebarScrollTop();
      updateOnvifColumnScrollTops();
    });
    window.addEventListener("scroll", updateOnvifColumnScrollTops, { passive: true });
    els.refreshStreams.addEventListener("click", () => guarded(() => loadStreams(true)));
    els.openStreamOnvif.addEventListener("click", () => guarded(openSelectedStreamOnvif));
    els.reloadEmbedPlayer.addEventListener("click", () => guarded(() => {
      renderEmbedPlayer(requireStream(), { force: true });
      toast(tr("embedPlayerUpdated", "Embed player обновлён"));
    }));
    els.refreshFfprobe.addEventListener("click", () => guarded(refreshFfprobe));
    els.refreshSessions.addEventListener("click", () => guarded(() => loadSessions({ forceRender: true })));
    if (els.refreshAgents) els.refreshAgents.addEventListener("click", () => guarded(() => loadAgents({ forceRender: true })));
    if (els.newAgent) {
      els.newAgent.addEventListener("click", () => {
        state.selectedAgentId = null;
        state.agentCreatingNew = true;
        state.agentFormDirty = false;
        state.agentSettingsFormDirty = false;
        state.agentCameras = [];
        state.agentCameraConfigEditingId = null;
        state.agentCameraConfigFormDirty = false;
        clearAgentOnvifDiscovery();
        state.agentCommands = [];
        state.agentLogs = [];
        renderAgents();
        renderAgentDetail(null, { resetForm: true });
        els.agentId.focus();
      });
    }
    if (els.agentList) {
      els.agentList.addEventListener("click", (event) => {
        if (!(event.target instanceof Element)) return;
        const item = event.target.closest("[data-agent-id]");
        if (!item) return;
        state.selectedAgentId = item.dataset.agentId;
        markAgentFormClean();
        state.agentSettingsFormDirty = false;
        state.agentCameraConfigEditingId = null;
        state.agentCameraConfigFormDirty = false;
        guarded(() => loadAgentDetail(state.selectedAgentId));
      });
    }
    if (els.agentForm) {
      els.agentForm.addEventListener("input", () => {
        state.agentFormDirty = true;
      });
      els.agentForm.addEventListener("change", () => {
        state.agentFormDirty = true;
      });
      els.agentForm.addEventListener("submit", (event) => guarded(() => saveAgent(event)));
    }
    if (els.setAgentPassword) els.setAgentPassword.addEventListener("click", () => guarded(setAgentEnrollmentPassword));
    if (els.rotateAgentSecret) els.rotateAgentSecret.addEventListener("click", () => guarded(rotateAgentSecret));
    if (els.revokeAgent) els.revokeAgent.addEventListener("click", () => guarded(revokeAgentSecret));
    if (els.deleteAgent) els.deleteAgent.addEventListener("click", () => guarded(deleteSelectedAgent));
    if (els.copyAgentEnrollment) els.copyAgentEnrollment.addEventListener("click", () => guarded(() => copyToClipboard(els.agentEnrollment.value)));
    if (els.scanAgentCameras) els.scanAgentCameras.addEventListener("click", () => guarded(() => runAgentCommand("scan")));
    if (els.collectAgentDiagnostics) els.collectAgentDiagnostics.addEventListener("click", () => guarded(() => runAgentCommand("diagnostics")));
    if (els.refreshAgentDetail) els.refreshAgentDetail.addEventListener("click", () => guarded(() => loadAgentDetail(state.selectedAgentId)));
    els.agentCameraActionButtons.forEach((button) => {
      button.addEventListener("click", () => guarded(() => runAgentCameraBulkAction(button.dataset.agentCameraAction)));
    });
    if (els.saveAgentRemoteSettings) {
      const markSettingsDirty = () => {
        state.agentSettingsFormDirty = true;
      };
      [
        els.agentRemoteAgentName,
        els.agentRemoteListen,
        els.agentRemoteServerUrl,
        els.agentRemoteControlUrl,
        els.agentRemoteMediaRunner,
        els.agentRemoteFfmpegPath,
        els.agentRemoteSnapshotFfmpegPath,
        els.agentRemoteMaxMedia,
        els.agentRemoteNoProgressTimeout,
        els.agentRemoteSettingsReason
      ].filter(Boolean).forEach((field) => {
        field.addEventListener("input", markSettingsDirty);
        field.addEventListener("change", markSettingsDirty);
      });
      els.saveAgentRemoteSettings.addEventListener("click", () => guarded(saveAgentRemoteSettings));
    }
    if (els.newAgentCameraConfig) {
      els.newAgentCameraConfig.addEventListener("click", startNewAgentCameraConfig);
    }
    if (els.agentCameraConfigForm) {
      els.agentCameraConfigForm.addEventListener("input", () => {
        state.agentCameraConfigFormDirty = true;
      });
      els.agentCameraConfigForm.addEventListener("change", () => {
        state.agentCameraConfigFormDirty = true;
      });
      els.agentCameraConfigForm.addEventListener("submit", (event) => guarded(() => saveAgentCameraConfig(event)));
    }
    if (els.deleteAgentCameraConfig) {
      els.deleteAgentCameraConfig.addEventListener("click", () => guarded(() => deleteAgentCameraConfig()));
    }
    if (els.agentCameras) {
      els.agentCameras.addEventListener("click", (event) => {
        if (!(event.target instanceof Element)) return;
        const item = event.target.closest("[data-agent-camera-id]");
        const cameraId = item && item.dataset.agentCameraId;
        if (!cameraId) return;
        if (event.target.closest("[data-agent-camera-edit]")) {
          editAgentCameraConfig(cameraId);
        } else if (event.target.closest("[data-agent-camera-delete]")) {
          state.agentCameraConfigEditingId = cameraId;
          state.agentCameraConfigFormDirty = false;
          renderAgentCameraConfigForm(agentById(state.selectedAgentId), { reset: true });
          guarded(() => deleteAgentCameraConfig(cameraId));
        } else {
          const commandButton = event.target.closest("[data-agent-camera-command]");
          const command = commandButton && commandButton.dataset.agentCameraCommand;
          if (command) guarded(() => runAgentCameraAction(command, cameraId));
        }
      });
    }
    if (els.agentOnvifDiscovery) {
      els.agentOnvifDiscovery.addEventListener("click", (event) => {
        if (!(event.target instanceof Element)) return;
        const editButton = event.target.closest("[data-agent-onvif-edit]");
        if (editButton && editButton.dataset.agentOnvifEdit) {
          editAgentCameraConfig(editButton.dataset.agentOnvifEdit);
          return;
        }
        const createButton = event.target.closest("[data-agent-onvif-create]");
        if (createButton && createButton.dataset.agentOnvifCreate) {
          const index = Number.parseInt(createButton.dataset.agentOnvifCreate, 10);
          if (Number.isFinite(index)) startAgentCameraFromOnvifCandidate(index);
        }
      });
    }
    els.scanOnvif.addEventListener("click", () => guarded(scanOnvifDevices));
    els.refreshOnvif.addEventListener("click", () => guarded(loadOnvifPage));
    els.onvifDetailTabs.forEach((button) => {
      button.addEventListener("click", () => switchOnvifDetailTab(button.dataset.onvifDetailTab));
    });
    if (els.backOnvifList) els.backOnvifList.addEventListener("click", showOnvifList);
    if (els.refreshOnvifCollectors) els.refreshOnvifCollectors.addEventListener("click", () => guarded(loadOnvifEventCollectors));
    if (els.refreshOnvifAgentCollectors) els.refreshOnvifAgentCollectors.addEventListener("click", () => guarded(loadOnvifAgentCollectors));
    if (els.firstOnvifCollectorsPage) els.firstOnvifCollectorsPage.addEventListener("click", () => setOnvifCollectorsPage(1));
    if (els.prevOnvifCollectorsPage) els.prevOnvifCollectorsPage.addEventListener("click", () => setOnvifCollectorsPage(state.onvifEventCollectorsPage - 1));
    if (els.nextOnvifCollectorsPage) els.nextOnvifCollectorsPage.addEventListener("click", () => setOnvifCollectorsPage(state.onvifEventCollectorsPage + 1));
    if (els.lastOnvifCollectorsPage) els.lastOnvifCollectorsPage.addEventListener("click", () => setOnvifCollectorsPage(totalOnvifEventCollectorsPages()));
    if (els.onvifCollectorsPageSize) els.onvifCollectorsPageSize.addEventListener("change", () => setOnvifCollectorsPageSize(els.onvifCollectorsPageSize.value));
    if (els.firstOnvifAgentCollectorsPage) els.firstOnvifAgentCollectorsPage.addEventListener("click", () => setOnvifAgentCollectorsPage(1));
    if (els.prevOnvifAgentCollectorsPage) els.prevOnvifAgentCollectorsPage.addEventListener("click", () => setOnvifAgentCollectorsPage(state.onvifAgentCollectorsPage - 1));
    if (els.nextOnvifAgentCollectorsPage) els.nextOnvifAgentCollectorsPage.addEventListener("click", () => setOnvifAgentCollectorsPage(state.onvifAgentCollectorsPage + 1));
    if (els.lastOnvifAgentCollectorsPage) els.lastOnvifAgentCollectorsPage.addEventListener("click", () => setOnvifAgentCollectorsPage(totalOnvifAgentCollectorsPages()));
    if (els.onvifAgentCollectorsPageSize) els.onvifAgentCollectorsPageSize.addEventListener("change", () => setOnvifAgentCollectorsPageSize(els.onvifAgentCollectorsPageSize.value));
    if (els.stopSelectedOnvifCollectors) els.stopSelectedOnvifCollectors.addEventListener("click", () => guarded(stopSelectedOnvifCollectors));
    if (els.stopAllOnvifCollectors) els.stopAllOnvifCollectors.addEventListener("click", () => guarded(stopAllOnvifCollectors));
    if (els.deleteSelectedOnvifDevices) els.deleteSelectedOnvifDevices.addEventListener("click", () => guarded(deleteSelectedOnvifDevices));
    if (els.recreateSelectedOnvifDevices) els.recreateSelectedOnvifDevices.addEventListener("click", () => guarded(recreateSelectedOnvifDevices));
    if (els.rebuildOnvifMotionRanges) els.rebuildOnvifMotionRanges.addEventListener("click", () => guarded(rebuildOnvifMotionRanges));
    if (els.onvifCollectors) {
      els.onvifCollectors.addEventListener("change", handleOnvifCollectorsChange);
      els.onvifCollectors.addEventListener("click", handleOnvifCollectorsClick);
    }
    if (els.onvifAgentCollectors) {
      els.onvifAgentCollectors.addEventListener("click", handleOnvifAgentCollectorsClick);
    }
    els.onvifFilter.addEventListener("input", () => {
      scheduleOnvifFilterLoad();
    });
    els.selectPageOnvif.addEventListener("change", () => setVisibleOnvifSelection(els.selectPageOnvif.checked));
    els.selectVisibleOnvif.addEventListener("click", () => setVisibleOnvifSelection(true));
    els.clearOnvifSelection.addEventListener("click", clearOnvifSelection);
    els.checkOnvifCapabilities.addEventListener("click", () => guarded(checkSelectedOnvifCapabilities));
    els.subscribeSelectedOnvifEvents.addEventListener("click", () => guarded(subscribeSelectedOnvifEvents));
    els.refreshOnvifCapabilities.addEventListener("click", () => guarded(checkSelectedOnvifDeviceCapabilities));
    els.firstOnvifPage.addEventListener("click", () => setOnvifPage(1));
    els.prevOnvifPage.addEventListener("click", () => setOnvifPage(state.onvifPage - 1));
    els.nextOnvifPage.addEventListener("click", () => setOnvifPage(state.onvifPage + 1));
    els.lastOnvifPage.addEventListener("click", () => setOnvifPage(state.onvifTotalPages));
    els.onvifPageSize.addEventListener("change", () => setOnvifPageSize(els.onvifPageSize.value));
    els.onvifDevices.addEventListener("click", handleOnvifTableClick);
    els.onvifDevices.addEventListener("change", handleOnvifTableChange);
    els.onvifDeviceWorkspace.addEventListener("click", handleOnvifDetailWorkspaceClick);
    els.onvifCapabilities.addEventListener("click", handleOnvifCapabilityClick);
    els.onvifCapabilityWorkbench.addEventListener("click", handleOnvifCapabilityAction);
    els.onvifForm.addEventListener("submit", (event) => guarded(() => saveOnvifDevice(event)));
    els.newOnvifDevice.addEventListener("click", () => resetOnvifForm(true));
    els.checkOnvifDevice.addEventListener("click", () => guarded(() => checkOnvifDevice()));
    els.deleteOnvifDevice.addEventListener("click", () => guarded(deleteOnvifDevice));
    els.subscribeOnvifEvents.addEventListener("click", () => guarded(subscribeOnvifEvents));
    els.unsubscribeOnvifEvents.addEventListener("click", () => guarded(unsubscribeOnvifEvents));
    els.refreshOnvifEvents.addEventListener("click", () => guarded(() => loadOnvifEvents(state.onvifEditingId, { forceRanges: true })));
    els.clearOnvifEvents.addEventListener("click", () => guarded(clearOnvifEvents));
    els.firstOnvifEventsPage.addEventListener("click", () => setOnvifEventsPage(1));
    els.prevOnvifEventsPage.addEventListener("click", () => setOnvifEventsPage(state.onvifEventsPage - 1));
    els.nextOnvifEventsPage.addEventListener("click", () => setOnvifEventsPage(state.onvifEventsPage + 1));
    els.lastOnvifEventsPage.addEventListener("click", () => setOnvifEventsPage(state.onvifEventsTotalPages));
    els.onvifEventsPageSize.addEventListener("change", () => setOnvifEventsPageSize(els.onvifEventsPageSize.value));
    els.apiHelp.addEventListener("toggle", () => {
      if (els.apiHelp.open) renderApiLinks(selectedStream());
    });
    els.topNavItems.forEach((item) => {
      item.addEventListener("click", () => {
        switchPage(item.dataset.page);
      });
    });
    els.tabs.forEach((tab) => {
      tab.addEventListener("click", () => {
        switchTab(tab.dataset.tab);
      });
    });
    els.refreshLogs.addEventListener("click", () => guarded(loadLogs));
    els.copyLogs.addEventListener("click", () => guarded(copyLogs));
    els.clearLogs.addEventListener("click", clearLogs);
    els.ffmpegLevelFilters.forEach((input) => {
      input.addEventListener("change", handleFfmpegLevelFilterChange);
    });
    els.refreshEvents.addEventListener("click", () => guarded(loadEvents));
    els.copyEvents.addEventListener("click", () => guarded(copyEvents));
    els.clearEvents.addEventListener("click", clearEvents);
    els.eventLogs.addEventListener("click", handleEventLogsClick);
    els.eventLevelFilters.forEach((input) => {
      input.addEventListener("change", handleEventLevelFilterChange);
    });
    els.eventSourceFilters.forEach((input) => {
      input.addEventListener("change", handleEventSourceFilterChange);
    });
    els.playLiveWebrtc.addEventListener("click", () => guarded(playWebrtc));
    els.overlayPlayLiveWebrtc.addEventListener("click", () => guarded(playWebrtc));
    els.stopPlayer.addEventListener("click", () => {
      resetPlayerState();
    });
    els.apiLinks.addEventListener("click", (event) => {
      if (!(event.target instanceof Element)) return;
      const button = event.target.closest("[data-copy]");
      if (!button) return;
      guarded(() => copyToClipboard(button.dataset.copy || ""));
    });
    els.form.addEventListener("submit", (event) => guarded(() => saveStream(event)));
    els.form.addEventListener("invalid", handleStreamFormInvalid, true);
    els.form.addEventListener("input", () => {
      state.formDirty = true;
    });
    if (els.addSourceFallback) {
      els.addSourceFallback.addEventListener("click", addSourceFallbackRow);
    }
    if (els.ingestProducer) {
      els.ingestProducer.addEventListener("change", () => {
        state.formDirty = true;
      });
    }
    if (els.staticImage) {
      els.staticImage.addEventListener("change", () => {
        state.formDirty = true;
      });
    }
    if (els.staticVideo) {
      els.staticVideo.addEventListener("change", () => {
        state.formDirty = true;
      });
    }
    if (els.sourceType) {
      els.sourceType.addEventListener("change", () => {
        state.formDirty = true;
        if (els.archiveEnabled && (sourceTypeIsImage() || sourceTypeIsVideoFile() || sourceTypeIsMultiBitrateHls())) {
          els.archiveEnabled.checked = false;
        }
        if (els.eventArchiveRetentionEnabled && !eventArchiveRetentionSupportedBySourceType()) els.eventArchiveRetentionEnabled.checked = false;
        const passthrough = sourceTypeIsHlsPassthrough() || sourceTypeIsUdpMulticastPassthrough();
        if (els.disableAudio && (sourceTypeIsMultiBitrateHls() || passthrough)) els.disableAudio.checked = false;
        if (els.audioCodec && (sourceTypeIsMultiBitrateHls() || passthrough)) els.audioCodec.value = "";
        if (els.directArchiveVideoTimelineRepairMode && (sourceTypeIsMultiBitrateHls() || passthrough)) {
          els.directArchiveVideoTimelineRepairMode.value = "";
        }
        if (els.timelapseEnabled && !timelapseSupportedBySourceType()) els.timelapseEnabled.checked = false;
        updateSourceTypeUi(selectedStream());
        renderPushPanel(selectedStream());
        if (sourceTypeIsPush() && selectedPushPublisherKind() === "agent") {
          guarded(() => loadPushAgentsForForm());
        }
      });
    }
    if (els.eventArchiveRetentionEnabled) {
      els.eventArchiveRetentionEnabled.addEventListener("change", () => {
        state.formDirty = true;
        updateEventArchiveUi();
      });
    }
    if (els.timelapseEnabled) {
      els.timelapseEnabled.addEventListener("change", () => {
        state.formDirty = true;
        updateTimelapseUi();
      });
    }
    if (els.directArchiveVideoTimelineRepairMode) {
      els.directArchiveVideoTimelineRepairMode.addEventListener("change", () => {
        state.formDirty = true;
      });
    }
    if (els.failoverMode) {
      els.failoverMode.addEventListener("change", () => {
        state.formDirty = true;
        updateFailoverUi(selectedStream());
      });
    }
    if (els.failoverHotBufferEnabled) {
      els.failoverHotBufferEnabled.addEventListener("change", () => {
        state.formDirty = true;
        updateFailoverUi(selectedStream());
      });
    }
    if (els.pushPublisherKind) {
      els.pushPublisherKind.addEventListener("change", () => {
        state.formDirty = true;
        updatePushPublisherUi(selectedStream());
        renderPushPanel(selectedStream());
        if (selectedPushPublisherKind() === "agent") guarded(() => loadPushAgentsForForm());
      });
    }
    if (els.pushTransport) {
      els.pushTransport.addEventListener("change", () => {
        state.formDirty = true;
        renderPushPanel(selectedStream());
      });
    }
    if (els.pushAgent) {
      els.pushAgent.addEventListener("change", () => {
        state.formDirty = true;
        guarded(() => loadPushAgentsForForm(els.pushAgent.value));
      });
    }
    if (els.pushAgentCamera) {
      els.pushAgentCamera.addEventListener("change", () => {
        state.formDirty = true;
        renderPushAgentCameraStatus();
      });
    }
    if (els.refreshPushAgents) {
      els.refreshPushAgents.addEventListener("click", () => guarded(() => loadPushAgentsForForm(els.pushAgent.value, els.pushAgentCamera.value)));
    }
    if (els.scanPushAgentCameras) {
      els.scanPushAgentCameras.addEventListener("click", () => guarded(() => runSelectedPushAgentCommand("scan")));
    }
    if (els.testPushAgentCamera) {
      els.testPushAgentCamera.addEventListener("click", () => guarded(() => runSelectedPushAgentCommand("test")));
    }
    if (els.startPushAgentOnvif) {
      els.startPushAgentOnvif.addEventListener("click", () => guarded(() => runSelectedPushAgentCommand("start_onvif_events")));
    }
    if (els.stopPushAgentOnvif) {
      els.stopPushAgentOnvif.addEventListener("click", () => guarded(() => runSelectedPushAgentCommand("stop_onvif_events")));
    }
    els.name.addEventListener("input", () => {
      updateSourceTypeUi(selectedStream());
      renderPushPanel(selectedStream());
    });
    els.authMode.addEventListener("change", updateAuthTokenState);
    els.newStream.addEventListener("click", () => {
      resetPlayerState();
      state.selectedName = null;
      state.preferredSelectedName = null;
      state.optimisticStream = null;
      state.creatingNew = true;
      state.formDirty = false;
      state.multiBitrateFormDirty = false;
      state.lastFormKey = null;
      resetRangesState();
      renderStreams();
      renderSelected();
      switchTab("manage");
    });
    els.startStream.addEventListener("click", () => guarded(async () => {
      const stream = requireStream();
      await jsonApi(`/api/streams/${encodeURIComponent(stream.name)}/start`, "POST", {});
      toast(tr("runtimeStarted", "Runtime запущен"));
      await loadStreams(true);
    }));
    els.stopStream.addEventListener("click", () => guarded(async () => {
      const stream = requireStream();
      await jsonApi(`/api/streams/${encodeURIComponent(stream.name)}/stop`, "POST", {});
      toast(tr("runtimeStopped", "Runtime остановлен"));
      await loadStreams(true);
    }));
    els.restartStream.addEventListener("click", () => guarded(async () => {
      const stream = requireStream();
      await jsonApi(`/api/streams/${encodeURIComponent(stream.name)}/restart`, "POST", {});
      toast(tr("runtimeRestarted", "Runtime перезапущен"));
      await loadStreams(true);
    }));
    if (els.rotatePushToken) {
      els.rotatePushToken.addEventListener("click", () => guarded(rotatePushToken));
    }
    if (els.copyPushUrl) {
      els.copyPushUrl.addEventListener("click", () => guarded(() => copyToClipboard(els.pushUrl.value)));
    }
    els.enableStream.addEventListener("click", () => guarded(async () => {
      const stream = requireStream();
      await jsonApi(`/api/streams/${encodeURIComponent(stream.name)}/enable`, "POST", {});
      toast(tr("streamEnabledInConfig", "Поток включён в config"));
      await loadStreams(true);
    }));
    els.disableStream.addEventListener("click", () => guarded(async () => {
      const stream = requireStream();
      await jsonApi(`/api/streams/${encodeURIComponent(stream.name)}/disable`, "POST", {});
      toast(tr("streamDisabledInConfig", "Поток выключен в config"));
      await loadStreams(true);
    }));
    if (els.rebuildStreamCatalog) {
      els.rebuildStreamCatalog.addEventListener("click", () => guarded(async () => {
        const stream = requireStream();
        if (
          !window.confirm(
            tr("rebuildStreamCatalogConfirm", "Пересобрать каталог архива только для потока {name}?", {
              name: stream.name
            })
          )
        ) {
          return;
        }

        const schedulers = promptStreamCatalogRebuildSchedulers(stream);
        if (schedulers === null) return;

        const result = await jsonApi(`/api/streams/${encodeURIComponent(stream.name)}/rebuild-catalog`, "POST", {
          catalogRebuildMode: els.streamCatalogRebuildMode ? els.streamCatalogRebuildMode.value : "hour-indexes",
          schedulers
        });
        if (result && result.storageCatalogJob) {
          rememberStorageCatalogJob(result.storageCatalogJob);
          scheduleStorageCatalogJobPoll();
          renderSelected();
          toast(storageCatalogJobStartedToast(result.storageCatalogJob));
        }
      }));
    }
    if (els.rebuildTimelapseManifest) {
      els.rebuildTimelapseManifest.addEventListener("click", () => guarded(async () => {
        const stream = requireStream();
        if (stream.timelapseEnabled !== true) return;
        if (
          !window.confirm(
            tr("rebuildTimelapseManifestConfirm", "Пересобрать timelapse manifest только для потока {name}?", {
              name: stream.name
            })
          )
        ) {
          return;
        }

        const result = await jsonApi(`/api/streams/${encodeURIComponent(stream.name)}/rebuild-timelapse-manifest`, "POST", {});
        const manifest = result && result.timelapseManifest ? result.timelapseManifest : {};
        toast(
          tr("timelapseManifestRebuilt", "Timelapse manifest пересобран") +
            (manifest.recordsPath ? ` · ${manifest.recordsPath}` : "")
        );
        await loadStreams(true);
      }));
    }
    els.deleteStream.addEventListener("click", () => guarded(async () => {
      const stream = requireStream();
      if (isMultiBitrateStream(stream)) {
        await deleteSelectedMultiBitrateStream();
        updateAdminRoute();
        return;
      }
      const decision = await confirmStreamDeletion([stream.name]);
      if (!decision.confirmed) return;
      const query = decision.purgeArchive ? "?purge=true" : "";
      await api(`/api/streams/${encodeURIComponent(stream.name)}${query}`, { method: "DELETE" });
      toast(
        decision.purgeArchive
          ? tr("streamDeletedWithFiles", "Поток удалён вместе с файлами")
          : tr("streamDeleted", "Поток удалён")
      );
      resetPlayerState();
      state.selectedName = null;
      state.preferredSelectedName = null;
      state.optimisticStream = null;
      state.creatingNew = false;
      state.formDirty = false;
      updateAdminRoute();
      await loadStreams(false);
    }));
  }

  function renderLocalizedAdminState() {
    configureIconButtons();
    renderStreams();
    renderSelected();
    renderAdminSession();
    renderServerConfig();
    renderLicenseStatus();
    renderUpdateStatus();
    renderUpdateBanner();
    renderOrphanArchiveStatus(state.orphanArchivesStatus);
    renderStorageVolumes();
    renderMultiBitrateStreams();
    renderOnvifAgentCollectors();
    if (state.sessions) renderSessions();
    if (state.activeTab === "ffprobe" && selectedStream() && !isMultiBitrateStream(selectedStream())) guarded(loadFfprobe);
  }

  function handleStreamSummaryClick(event) {
    if (!(event.target instanceof Element)) return;
    const button = event.target.closest("[data-summary-filter]");
    if (!button) return;
    const filter = button.dataset.summaryFilter || "";

    if (filter === "all") {
      state.summaryFilter = null;
      state.streamTagFilter = null;
      state.streamFilter = "";
      els.streamSearch.value = "";
    } else {
      state.summaryFilter = state.summaryFilter === filter ? null : filter;
      state.streamTagFilter = null;
    }

    state.streamPage = 1;
    renderStreams();
  }

  function handleStreamListClick(event) {
    if (!(event.target instanceof Element)) return;
    if (event.target.closest("[data-select-stream]")) return;

    const tagButton = event.target.closest("[data-stream-tag-filter]");
    if (tagButton) {
      event.preventDefault();
      event.stopPropagation();
      toggleStreamTagFilter(tagButton.dataset.streamTagFilter || "", tagButton.dataset.streamTagLabel || "");
      return;
    }

    const actionButton = event.target.closest("[data-stream-action]");
    if (actionButton) {
      const item = actionButton.closest(".stream-item");
      const name = item ? item.dataset.streamName : "";
      const action = actionButton.dataset.streamAction;
      if (name && action) guarded(() => quickStreamAction(name, action));
      return;
    }

    const item = event.target.closest(".stream-item");
    if (item && item.dataset.streamName) {
      guarded(() => selectStream(item.dataset.streamName));
    }
  }

  function toggleStreamTagFilter(filter, label) {
    if (!filter) return;
    const active = state.streamTagFilter === filter;
    state.streamTagFilter = active ? null : filter;
    state.summaryFilter = null;
    state.streamFilter = "";
    els.streamSearch.value = "";
    state.streamPage = 1;
    renderStreams();
    toast(active
      ? tr("filterCleared", "Фильтр сброшен")
      : tr("filterApplied", "Фильтр: {label}", { label: label || filter }));
  }

  function handleStreamListChange(event) {
    if (!(event.target instanceof HTMLInputElement)) return;
    const name = event.target.dataset.selectStream;
    if (name) setBulkSelected(name, event.target.checked);
  }

  function handleStreamListKeydown(event) {
    if (event.key !== "Enter" && event.key !== " ") return;
    if (!(event.target instanceof Element)) return;
    const item = event.target.closest(".stream-item");
    if (!item || event.target !== item || !item.dataset.streamName) return;
    event.preventDefault();
    guarded(() => selectStream(item.dataset.streamName));
  }

  function switchPage(name) {
    if (!els.pages[name]) return;
    if (name === "onvif" && !licenseFeatureEnabled("onvif")) {
      toast("ONVIF is disabled by license");
      name = "main";
    }
    if (name === "agents" && !licenseFeatureEnabled("edge_agent")) {
      toast("SesameAgent is disabled by license");
      name = "main";
    }
    state.activePage = name;
    updatePageModeClasses();
    updateAdminRoute();
    els.topNavItems.forEach((item) => item.classList.toggle("is-active", item.dataset.page === name));
    Object.entries(els.pages).forEach(([pageName, page]) => {
      page.classList.toggle("is-active", pageName === name);
    });
    updateStreamSidebarScrollTop();
    updateOnvifColumnScrollTops();
    if (name === "logs") guarded(loadEvents);
    if (name === "clients") guarded(() => loadSessions({ forceRender: true }));
    if (name === "agents") guarded(() => loadAgents({ forceRender: true }));
    if (name === "onvif") guarded(loadOnvifPage);
    if (name === "settings") {
      guarded(async () => {
        await loadServerVersion();
        await loadLicenseStatus();
        await loadUpdateStatus();
        await loadServerConfig();
        await loadStreams(true, { refreshRanges: false });
        await loadMultiBitrateStreams();
        await loadStorageVolumes();
        await loadRuntimeTuning({ ifNeeded: true });
        await loadOrphanArchiveStatus();
      });
    }
  }

  function switchTab(name) {
    state.activeTab = name;
    updateAdminRoute();
    els.tabs.forEach((tab) => tab.classList.toggle("is-active", tab.dataset.tab === name));
    Object.entries(els.panels).forEach(([panelName, panel]) => {
      panel.classList.toggle("is-active", panelName === name);
    });
    if (name === "logs" && !isMultiBitrateStream(selectedStream())) guarded(loadLogs);
    if (name === "ffprobe" && !isMultiBitrateStream(selectedStream())) guarded(loadFfprobe);
  }

  function handleStreamFormInvalid(event) {
    const target = event.target;
    if (
      !(
        target instanceof HTMLInputElement ||
        target instanceof HTMLSelectElement ||
        target instanceof HTMLTextAreaElement
      )
    ) {
      return;
    }

    const label = formControlLabel(target);
    const message =
      target.validationMessage ||
      tr("invalidFormField", "Проверьте поле {field}", { field: label });
    toast(label ? `${label}: ${message}` : message);
  }

  function formControlLabel(control) {
    const label = control.closest("label");
    if (!label) return control.name || control.id || "";

    const explicitText = label.querySelector("span")?.textContent;
    if (explicitText && explicitText.trim()) return explicitText.trim();

    const text = Array.from(label.childNodes)
      .filter((node) => node.nodeType === Node.TEXT_NODE)
      .map((node) => node.textContent || "")
      .join(" ")
      .trim();

    return text || control.name || control.id || "";
  }

  async function guarded(fn) {
    try {
      await fn();
    } catch (error) {
      if (apiUnavailableError(error) && systemUpdatePollingActive()) {
        noteUpdateReconnect(error);
        renderUpdateStatus();
        scheduleUpdateStatusRefresh();
        return;
      }
      if (error && error.status === 401) {
        try {
          await loadAdminSession();
        } catch (_sessionError) {
          // Ignore follow-up auth refresh failures; show original error below.
        }
      }
      toast(error.message || String(error));
    }
  }

  async function copyToClipboard(value) {
    if (!value) throw new Error(tr("nothingToCopy", "Нет текста для копирования"));
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(value);
    } else {
      const textarea = document.createElement("textarea");
      textarea.value = value;
      textarea.setAttribute("readonly", "");
      textarea.style.position = "fixed";
      textarea.style.opacity = "0";
      document.body.appendChild(textarea);
      textarea.select();
      const copied = document.execCommand("copy");
      textarea.remove();
      if (!copied) throw new Error(tr("copyFailed", "Не удалось скопировать"));
    }
    toast(tr("copied", "Скопировано"));
  }

  wireEvents();
  configureIconButtons();
  setButtons(null);
  setPlayerActive(false);
  updateOnvifFormButtons();
  renderOnvifSections();
  renderOnvifWorkspaceState();
  renderOnvifCapabilitiesPanelState();
  renderOnvifEventCollectors();
  renderOnvifAgentCollectors();
  const route = initialRoute();
  if (route.streamName) {
    state.selectedName = route.streamName;
    state.creatingNew = false;
  }
  switchPage(route.page);
  switchTab(route.tab);
  guarded(async () => {
    await loadAdminSession();
    if (adminDataUnlocked()) {
      await loadServerVersion();
      await loadLicenseStatus();
      await loadUpdateStatus();
      await loadServerConfig();
      await loadMultiBitrateStreams();
      await loadStreams(true);
      await loadStorageCatalogJobs({ status: "running" });
    }
  });
  state.refreshTimer = window.setInterval(() => {
    if (!document.hidden && adminDataUnlocked()) {
      guarded(() => loadStreams(true, { refreshRanges: false }));
      if (state.activePage === "agents") guarded(() => loadAgents());
    }
  }, ADMIN_REFRESH_MS);
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden && adminDataUnlocked()) {
      loadUpdateStatus({ allowReconnect: true }).catch((error) => {
        if (apiUnavailableError(error) && systemUpdatePollingActive()) {
          noteUpdateReconnect(error);
          renderUpdateStatus();
          scheduleUpdateStatusRefresh();
          return;
        }
        toast(error.message || String(error));
      });
      guarded(() => loadStreams(true, { forceRender: true, refreshRanges: false }));
      if (state.activePage === "agents") guarded(() => loadAgents({ forceRender: true }));
    }
  });
})();
