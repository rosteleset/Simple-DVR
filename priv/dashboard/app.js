(() => {
  const MANAGEMENT_TOKEN_KEY = "sesame-dvr-token";
  // Keep the auto-polled snapshot cheap. NativeIO/RawFileIO/Kernel IO/Retention
  // WAL diagnostics are intentionally fetched only by the manual debug snapshot.
  const STATUS_SNAPSHOT_URL =
    "/api/system/status?noOsProcesses=true&cacheTtlMs=10000&writeQueueDetails=false&networkTuning=false";
  const DEBUG_STATUS_SNAPSHOT_URL =
    "/api/system/status?noOsProcesses=true&cacheTtlMs=0&writeQueueDetails=false&networkTuning=false&debugDiagnostics=true&retentionWalDebug=true&retentionDetails=true";
  const NATIVE_IO_PHASE_CAPTURE_URL =
    "/api/system/native-io-gateway/phase-capture?noOsProcesses=true&cacheTtlMs=0&writeQueueDetails=false&networkTuning=false&debugDiagnostics=true";
  const RETENTION_DEBUG_STATUS_SNAPSHOT_URL =
    "/api/system/status?noOsProcesses=true&cacheTtlMs=5000&writeQueueDetails=false&networkTuning=false&debugDiagnostics=true&retentionWalDebug=true&retentionDetails=true";
  const RETENTION_DIAGNOSTICS_REFRESH_MS = 2000;
  const HISTORY_STATUS_REFRESH_MS = 10_000;
  const STORAGE_VOLUMES_REFRESH_MS = 300_000;
  const HISTORY_MAX_POINTS_BY_RANGE = {
    "1h": 360,
    "6h": 720,
    "24h": 1000,
    "7d": 1400
  };
  const ARCHIVE_STORAGE_MAP_REFRESH_MS = 1500;

  const state = {
    previous: null,
    history: null,
    historyGroupResponses: new Map(),
    historyLoadedRange: null,
    historyLoadId: 0,
    historyRenderFrame: null,
    historyPendingRender: null,
    historyLazyLoadTimer: null,
    historyObserver: null,
    timer: null,
    dashboardRefresh: {
      loading: false,
      controller: null,
      id: 0
    },
    refreshMs: 10000,
    dashboardMode: "charts",
    historyRange: "1h",
    storage: null,
    storageLoadedAt: 0,
    latestStatus: null,
    latestStatusError: null,
    historyStatusLoadedAt: 0,
    debugSnapshot: null,
    previousDebugSnapshot: null,
    debugSnapshotLoading: false,
    debugSnapshotError: null,
    debugSnapshotLoadedAt: 0,
    nativeIoPhaseCaptureLoading: false,
    retentionDiagnosticsAutoRefresh: {
      keys: new Set(),
      timer: null,
      loading: false,
      snapshot: null,
      previousSnapshot: null,
      error: null
    },
    historyStatusLoading: false,
    archiveStorageMap: null,
    archiveStorageMapStatusLoading: false,
    archiveStorageMapStatusLoadId: 0,
    archiveStorageMapRefreshLoading: false,
    archiveStorageMapRefreshVersion: 0,
    archiveStorageMapRefreshTimer: null,
    latestIngestProfile: null,
    ingestProfileLoading: false,
    ingestProfileRefreshId: 0,
    beamBreakdown: null,
    beamBreakdownLoading: false,
    beamBreakdownLoadedAt: 0,
    fullscreenChart: null,
    lastCpuUsage: {
      aggregate: null,
      cores: new Map()
    },
    lastSystemPressureRates: Object.create(null),
    lastProcessCpu: new Map()
  };

  const els = {
    connectionStatus: document.getElementById("connection-status"),
    updatedAt: document.getElementById("updated-at"),
    refreshInterval: document.getElementById("refresh-interval"),
    refreshNow: document.getElementById("refresh-now"),
    debugSnapshotPanel: document.getElementById("debug-snapshot-panel"),
    debugSnapshotStatus: document.getElementById("debug-snapshot-status"),
    debugSnapshotRefresh: document.getElementById("debug-snapshot-refresh"),
    nativeIoPhaseCapture: document.getElementById("native-io-phase-capture"),
    dashboardModeTabs: document.querySelectorAll("[data-dashboard-mode]"),
    dashboardPanels: {
      charts: document.getElementById("dashboard-charts"),
      current: document.getElementById("dashboard-current"),
      lifecycle: document.getElementById("dashboard-lifecycle")
    },
    historyRangeTabs: document.querySelectorAll("[data-history-range]"),
    historyUpdatedAt: document.getElementById("history-updated-at"),
    historyRxCurrent: document.getElementById("history-rx-current"),
    historyTxCurrent: document.getElementById("history-tx-current"),
    historyCpuCurrent: document.getElementById("history-cpu-current"),
    historyServiceCpuCurrent: document.getElementById("history-service-cpu-current"),
    historyIngestCpuCurrent: document.getElementById("history-ingest-cpu-current"),
    historyOnvifCpuCurrent: document.getElementById("history-onvif-cpu-current"),
    historyMemoryCurrent: document.getElementById("history-memory-current"),
    historyDvrMemoryCurrent: document.getElementById("history-dvr-memory-current"),
    historyIngestMemoryCurrent: document.getElementById("history-ingest-memory-current"),
    historyOnvifMemoryCurrent: document.getElementById("history-onvif-memory-current"),
    historyBeamCurrent: document.getElementById("history-beam-current"),
    historyBeamRuntimeCurrent: document.getElementById("history-beam-runtime-current"),
    historyBeamSchedulerDirtyIoCurrent: document.getElementById("history-beam-scheduler-dirty-io-current"),
    historyBeamSchedulerDirtyIoMaxCurrent: document.getElementById("history-beam-scheduler-dirty-io-max-current"),
    historyBeamSchedulerDirtyCpuCurrent: document.getElementById("history-beam-scheduler-dirty-cpu-current"),
    historyBeamSchedulerNormalCurrent: document.getElementById("history-beam-scheduler-normal-current"),
    historyDiskCurrent: document.getElementById("history-disk-current"),
    historyDiskWriteCurrent: document.getElementById("history-disk-write-current"),
    historyDiskDeleteCurrent: document.getElementById("history-disk-delete-current"),
    historyRetentionLogicalCurrent: document.getElementById("history-retention-logical-current"),
    historyDiskIoArchiveWriteCurrent: document.getElementById("history-disk-io-archive-write-current"),
    historyDiskIoPhysicalDeleteCurrent: document.getElementById("history-disk-io-physical-delete-current"),
    historyDiskIoAccountedDeleteCurrent: document.getElementById("history-disk-io-accounted-delete-current"),
    historyDiskIoIndexOpsCurrent: document.getElementById("history-disk-io-index-ops-current"),
    historyDiskIoDeleteFilesOpsCurrent: document.getElementById("history-disk-io-delete-files-ops-current"),
    historyDiskIoDeleteDirsOpsCurrent: document.getElementById("history-disk-io-delete-dirs-ops-current"),
    historyDiskIoIndexRunCurrent: document.getElementById("history-disk-io-index-run-current"),
    historyDiskIoIndexAvgCurrent: document.getElementById("history-disk-io-index-avg-current"),
    historyKernelIoDirtyCurrent: document.getElementById("history-kernel-io-dirty-current"),
    historyKernelIoWritebackCurrent: document.getElementById("history-kernel-io-writeback-current"),
    historyKernelIoAwaitCurrent: document.getElementById("history-kernel-io-await-current"),
    historyHourIndexHidxAppendCurrent: document.getElementById("history-hour-index-hidx-append-current"),
    historyHourIndexHidxRewriteCurrent: document.getElementById("history-hour-index-hidx-rewrite-current"),
    historyHourIndexHidxPatchCurrent: document.getElementById("history-hour-index-hidx-patch-current"),
    historyCameraIndexCidxPatchCurrent: document.getElementById("history-camera-index-cidx-patch-current"),
    historyCameraIndexCidxRewriteCurrent: document.getElementById("history-camera-index-cidx-rewrite-current"),
    historyCameraIndexCidxLoadCurrent: document.getElementById("history-camera-index-cidx-load-current"),
    historyDiskIoActiveCurrent: document.getElementById("history-disk-io-active-current"),
    historyDiskIoQueuedCurrent: document.getElementById("history-disk-io-queued-current"),
    historyDeleteQueuePendingCurrent: document.getElementById("history-delete-queue-pending-current"),
    historyDeleteQueueActiveCurrent: document.getElementById("history-delete-queue-active-current"),
    historyDeleteQueueWorkersCurrent: document.getElementById("history-delete-queue-workers-current"),
    historyWriteQueueTargetWaitCurrent: document.getElementById("history-write-queue-target-wait-current"),
    historyWriteQueueTargetMailboxCurrent: document.getElementById("history-write-queue-target-mailbox-current"),
    historyWriteQueueCommitPendingCurrent: document.getElementById("history-write-queue-commit-pending-current"),
    historyCatalogFlushWriteCurrent: document.getElementById("history-catalog-flush-write-current"),
    historyCatalogFlushActiveCurrent: document.getElementById("history-catalog-flush-active-current"),
    historyCatalogFlushPendingCurrent: document.getElementById("history-catalog-flush-pending-current"),
    historyCatalogFlushQueuedCurrent: document.getElementById("history-catalog-flush-queued-current"),
    historyCatalogFlushNativeCidxCurrent: document.getElementById("history-catalog-flush-native-cidx-current"),
    historyCatalogFlushCameraCurrent: document.getElementById("history-catalog-flush-camera-current"),
    historyCatalogFlushVolumeCurrent: document.getElementById("history-catalog-flush-volume-current"),
    historyIngestPipelineChart: document.getElementById("ingest-pipeline-history-chart"),
    historyIngestDirectChart: document.getElementById("ingest-direct-history-chart"),
    historyIngestPipelineProcessCurrent: document.getElementById("history-ingest-pipeline-process-current"),
    historyIngestPipelineWriteCurrent: document.getElementById("history-ingest-pipeline-write-current"),
    historyIngestPipelineBrokerCurrent: document.getElementById("history-ingest-pipeline-broker-current"),
    historyIngestDirectMuxCurrent: document.getElementById("history-ingest-direct-mux-current"),
    historyIngestDirectWriteCurrent: document.getElementById("history-ingest-direct-write-current"),
    historyIngestDirectPatchCurrent: document.getElementById("history-ingest-direct-patch-current"),
    historyIngestPipelineNote: document.getElementById("history-ingest-pipeline-note"),
    historyIngestDirectNote: document.getElementById("history-ingest-direct-note"),
    historyStorageTotalCurrent: document.getElementById("history-storage-total-current"),
    historyStorageUsedCurrent: document.getElementById("history-storage-used-current"),
    historyStorageMaxUsedCurrent: document.getElementById("history-storage-max-used-current"),
    archiveStorageMapBytesCurrent: document.getElementById("archive-storage-map-bytes-current"),
    archiveStorageMapHoursCurrent: document.getElementById("archive-storage-map-hours-current"),
    archiveStorageMapCameraHoursCurrent: document.getElementById("archive-storage-map-camera-hours-current"),
    archiveStorageMapRefresh: document.getElementById("archive-storage-map-refresh"),
    historyStreamConfigOnCurrent: document.getElementById("history-stream-config-on-current"),
    historyStreamRuntimeOnCurrent: document.getElementById("history-stream-runtime-on-current"),
    historyStreamArchiveWritingCurrent: document.getElementById("history-stream-archive-writing-current"),
    historyCpuMeter: document.getElementById("history-cpu-meter"),
    historyBeamBreakdownNote: document.getElementById("history-beam-breakdown-note"),
    historyBeamBreakdownRefresh: document.getElementById("history-beam-breakdown-refresh"),
    historyMemoryMeter: document.getElementById("history-memory-meter"),
    historyDiskMeter: document.getElementById("history-disk-meter"),
    historyCpuNote: document.getElementById("history-cpu-note"),
    historyMemoryNote: document.getElementById("history-memory-note"),
    historyBeamNote: document.getElementById("history-beam-note"),
    historyBeamSchedulerNote: document.getElementById("history-beam-scheduler-note"),
    historyDiskLegend: document.getElementById("history-disk-legend"),
    historyDiskNote: document.getElementById("history-disk-note"),
    historyDiskFlowNote: document.getElementById("history-disk-flow-note"),
    historyDiskIoThroughputNote: document.getElementById("history-disk-io-throughput-note"),
    historyDiskIoOpsNote: document.getElementById("history-disk-io-ops-note"),
    historyDiskIoIndexRunNote: document.getElementById("history-disk-io-index-run-note"),
    historyKernelIoNote: document.getElementById("history-kernel-io-note"),
    historyHourIndexHidxNote: document.getElementById("history-hour-index-hidx-note"),
    historyCameraIndexCidxNote: document.getElementById("history-camera-index-cidx-note"),
    historyDiskIoPressureNote: document.getElementById("history-disk-io-pressure-note"),
    historyDeleteQueueNote: document.getElementById("history-delete-queue-note"),
    historyWriteQueueNote: document.getElementById("history-write-queue-note"),
    historyCatalogFlushNote: document.getElementById("history-catalog-flush-note"),
    historyCatalogFlushQueueNote: document.getElementById("history-catalog-flush-queue-note"),
    historyIndexMaterializationTotalCurrent: document.getElementById("history-index-materialization-total-current"),
    historyIndexMaterializationHourCurrent: document.getElementById("history-index-materialization-hour-current"),
    historyIndexMaterializationCameraCurrent: document.getElementById("history-index-materialization-camera-current"),
    historyIndexMaterializationVolumeCurrent: document.getElementById("history-index-materialization-volume-current"),
    historyIndexMaterializationLagNote: document.getElementById("history-index-materialization-lag-note"),
    historyStoragePressureNote: document.getElementById("history-storage-pressure-note"),
    archiveStorageMapNote: document.getElementById("archive-storage-map-note"),
    historyStreamCountNote: document.getElementById("history-stream-count-note"),
    retentionDiagnostics: document.getElementById("retention-diagnostics"),
    retentionDiagnosticsVerdict: document.getElementById("retention-diagnostics-verdict"),
    retentionDiagnosticsSummary: document.getElementById("retention-diagnostics-summary"),
    retentionDiagnosticsGrid: document.getElementById("retention-diagnostics-grid"),
    timelapseWorkflow: document.getElementById("timelapse-workflow"),
    timelapseWorkflowVerdict: document.getElementById("timelapse-workflow-verdict"),
    timelapseWorkflowSummary: document.getElementById("timelapse-workflow-summary"),
    timelapseWorkflowGrid: document.getElementById("timelapse-workflow-grid"),
    retentionWalDebugSections: document.querySelectorAll('[data-debug-ui="retention-wal"]'),
    debugDiagnosticsSections: document.querySelectorAll('[data-debug-ui="debug-diagnostics"]'),
    networkHistoryChart: document.getElementById("network-history-chart"),
    cpuHistoryChart: document.getElementById("cpu-history-chart"),
    memoryHistoryChart: document.getElementById("memory-history-chart"),
    beamHistoryChart: document.getElementById("beam-history-chart"),
    beamSchedulerHistoryChart: document.getElementById("beam-scheduler-history-chart"),
    diskHistoryChart: document.getElementById("disk-history-chart"),
    diskFlowHistoryChart: document.getElementById("disk-flow-history-chart"),
    diskIoThroughputHistoryChart: document.getElementById("disk-io-throughput-history-chart"),
    diskIoOpsHistoryChart: document.getElementById("disk-io-ops-history-chart"),
    diskIoIndexRunHistoryChart: document.getElementById("disk-io-index-run-history-chart"),
    kernelIoHistoryChart: document.getElementById("kernel-io-history-chart"),
    hourIndexHidxHistoryChart: document.getElementById("hour-index-hidx-history-chart"),
    cameraIndexCidxHistoryChart: document.getElementById("camera-index-cidx-history-chart"),
    diskIoPressureHistoryChart: document.getElementById("disk-io-pressure-history-chart"),
    retentionBacklogHistoryChart: document.getElementById("retention-backlog-history-chart"),
    writeQueueHistoryChart: document.getElementById("write-queue-history-chart"),
    catalogFlushHistoryChart: document.getElementById("catalog-flush-history-chart"),
    catalogFlushQueueHistoryChart: document.getElementById("catalog-flush-queue-history-chart"),
    indexMaterializationLagHistoryChart: document.getElementById("index-materialization-lag-history-chart"),
    storagePressureHistoryChart: document.getElementById("storage-pressure-history-chart"),
    archiveStorageMapChart: document.getElementById("archive-storage-map-chart"),
    streamCountHistoryChart: document.getElementById("stream-count-history-chart"),
    hostSummary: document.getElementById("host-summary"),
    hardwareInfo: document.getElementById("hardware-info"),
    cpuOverview: document.getElementById("cpu-overview"),
    cpuCores: document.getElementById("cpu-cores"),
    memoryOverview: document.getElementById("memory-overview"),
    processSummary: document.getElementById("process-summary"),
    processTable: document.getElementById("process-table"),
    storageSummary: document.getElementById("storage-summary"),
    storageVolumeHealth: document.getElementById("storage-volume-health"),
    diskIoSummary: document.getElementById("disk-io-summary"),
    diskIoLaneTable: document.getElementById("disk-io-lane-table"),
    diskIoVolumeTable: document.getElementById("disk-io-volume-table"),
    nativeIoGatewaySummary: document.getElementById("native-io-gateway-summary"),
    nativeIoGatewayPhaseGrid: document.getElementById("native-io-gateway-phase-grid"),
    nativeIoGatewayClassTable: document.getElementById("native-io-gateway-class-table"),
    nativeIoGatewayVolumeTable: document.getElementById("native-io-gateway-volume-table"),
    rawFileIoSummary: document.getElementById("raw-file-io-summary"),
    rawFileIoOperationTable: document.getElementById("raw-file-io-operation-table"),
    rawFileIoPathTable: document.getElementById("raw-file-io-path-table"),
    rawFileIoSourceTable: document.getElementById("raw-file-io-source-table"),
    rawFileIoErrorTable: document.getElementById("raw-file-io-error-table"),
    kernelIoSummary: document.getElementById("kernel-io-summary"),
    kernelIoDeviceTable: document.getElementById("kernel-io-device-table"),
    motionEventRangeStoreSummary: document.getElementById("motion-event-range-store-summary"),
    motionEventRangeStoreOperationTable: document.getElementById("motion-event-range-store-operation-table"),
    segmentLifecycle: document.getElementById("segment-lifecycle"),
    ingestSummary: document.getElementById("ingest-summary"),
    ingestDetails: document.getElementById("ingest-details"),
    ingestTable: document.getElementById("ingest-table"),
    networkTable: document.getElementById("network-table"),
    diskList: document.getElementById("disk-list"),
    beamSummary: document.getElementById("beam-summary"),
    beamTopMemory: document.getElementById("beam-top-memory"),
    beamStateSizes: document.getElementById("beam-state-sizes"),
    beamInitialCalls: document.getElementById("beam-initial-calls"),
    beamModuleCounts: document.getElementById("beam-module-counts"),
    scrollTopButton: document.getElementById("scroll-top-button"),
    toast: document.getElementById("toast")
  };

  function actionIcon(name) {
    return `<svg aria-hidden="true" viewBox="0 0 24 24"><use href="/admin/icons.svg#${name}"></use></svg>`;
  }

  function setRefreshIconButton(button, label) {
    if (!button) return;
    button.classList.add("square-icon-btn");
    delete button.dataset.i18n;
    button.innerHTML = actionIcon("refresh");
    button.title = label;
    button.setAttribute("aria-label", label);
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

  function token() {
    return sessionStorage.getItem(MANAGEMENT_TOKEN_KEY) || "";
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

  function apiHeaders(extra = {}) {
    const headers = { accept: "application/json", ...extra };
    const currentToken = token();
    if (currentToken) headers.authorization = `Bearer ${currentToken}`;
    return headers;
  }

  async function api(path, options = {}) {
    const headers = apiHeaders(options.headers || {});
    const fetchOptions = { method: options.method || "GET", headers };
    if (options.signal) fetchOptions.signal = options.signal;
    if (options.body != null) {
      if (typeof options.body === "string") {
        fetchOptions.body = options.body;
      } else {
        headers["content-type"] = headers["content-type"] || "application/json";
        fetchOptions.body = JSON.stringify(options.body);
      }
    }
    const response = await fetch(path, fetchOptions);
    const text = await response.text();
    let body = text;
    try {
      body = text ? JSON.parse(text) : null;
    } catch (_error) {
      body = text;
    }
    if (!response.ok) {
      const message = body && body.error ? body.error : `HTTP ${response.status}`;
      throw new Error(message);
    }
    return body;
  }

  async function loadStatus(options = {}) {
    // This view refreshes every 10s; keep the regular polling path away from
    // full /proc scans and per-stream CPU walks on 800-1000 active ingests.
    const storagePromise = loadStorageVolumesCached(STORAGE_VOLUMES_REFRESH_MS, options).catch((error) => ({
      storage: { error: error.message || String(error) }
    }));
    const snapshot = await api(STATUS_SNAPSHOT_URL, options);
    if (options.signal && options.signal.aborted) return;

    applyUiFeatures(snapshot);
    if (shouldLoadIngestProfile(snapshot)) {
      if (state.latestIngestProfile) snapshot.ingestProfile = state.latestIngestProfile;
    } else {
      state.latestIngestProfile = null;
    }
    snapshot.storage = state.storage || null;
    state.latestStatus = snapshot;
    state.latestStatusError = null;
    render(snapshot, state.previous);
    updateConnectionStatus(snapshot);
    els.updatedAt.textContent = formatDateTime(snapshot.collectedAt);
    if (shouldLoadIngestProfile(snapshot)) void loadIngestProfile(options);

    const storageResponse = await storagePromise;
    if (options.signal && options.signal.aborted) return;

    snapshot.storage = storageResponse && storageResponse.storage;
    state.storage = snapshot.storage || null;
    state.storageLoadedAt = state.storage ? Date.now() : 0;
    render(snapshot, state.previous);
    state.previous = snapshot;
    updateConnectionStatus(snapshot);
    els.updatedAt.textContent = formatDateTime(snapshot.collectedAt);
  }

  async function loadDebugSnapshot(options = {}) {
    if (state.debugSnapshotLoading) return;

    const baseSnapshot = state.latestStatus;
    if (!debugDiagnosticsAvailable(baseSnapshot)) {
      renderDebugSnapshotPanel(baseSnapshot);
      return;
    }

    state.debugSnapshotLoading = true;
    state.debugSnapshotError = null;
    renderDebugSnapshotPanel(baseSnapshot);

    try {
      const snapshot = await api(DEBUG_STATUS_SNAPSHOT_URL, options);
      if (options.signal && options.signal.aborted) return;

      state.previousDebugSnapshot = state.debugSnapshot;
      state.debugSnapshot = debugDiagnosticsSnapshotIncluded(snapshot) ? snapshot : null;
      state.debugSnapshotLoadedAt = state.debugSnapshot ? Date.now() : 0;
      state.debugSnapshotError = null;
      state.retentionDiagnosticsAutoRefresh.previousSnapshot = state.previousDebugSnapshot;
      state.retentionDiagnosticsAutoRefresh.snapshot = state.debugSnapshot;

      applyUiFeatures(baseSnapshot || snapshot);
      if (state.dashboardMode === "charts" && state.history) {
        renderHistory(state.history);
      } else if (state.latestStatus) {
        render(state.latestStatus, state.previous);
      } else {
        render(snapshot, null);
      }
      if (state.debugSnapshot && retentionWalDebugEnabled(state.debugSnapshot)) {
        renderRetentionDiagnostics(state.debugSnapshot, latestHistoryForRetentionDiagnostics(), state.previousDebugSnapshot);
      }
    } catch (error) {
      if (error && error.name === "AbortError") return;
      state.debugSnapshotError = error.message || String(error);
      applyUiFeatures(baseSnapshot);
    } finally {
      state.debugSnapshotLoading = false;
      renderDebugSnapshotPanel(baseSnapshot || state.latestStatus || state.debugSnapshot);
    }
  }

  async function captureNativeIoGatewayPhaseWindow(options = {}) {
    if (state.debugSnapshotLoading || state.nativeIoPhaseCaptureLoading) return;

    const baseSnapshot = state.latestStatus;
    if (!debugDiagnosticsAvailable(baseSnapshot)) {
      renderDebugSnapshotPanel(baseSnapshot);
      return;
    }

    state.nativeIoPhaseCaptureLoading = true;
    state.debugSnapshotError = null;
    renderDebugSnapshotPanel(baseSnapshot);

    try {
      const response = await api(NATIVE_IO_PHASE_CAPTURE_URL, options);
      if (options.signal && options.signal.aborted) return;

      const capture = response && response.phaseCapture;
      const first = capture && capture.first;
      const second = capture && capture.second;
      if (!debugDiagnosticsSnapshotIncluded(second)) throw new Error("phase_capture_missing_snapshot");

      state.previousDebugSnapshot = debugDiagnosticsSnapshotIncluded(first) ? first : null;
      state.debugSnapshot = second;
      state.debugSnapshotLoadedAt = Date.now();
      state.debugSnapshotError = null;
      state.retentionDiagnosticsAutoRefresh.previousSnapshot = state.previousDebugSnapshot;
      state.retentionDiagnosticsAutoRefresh.snapshot = state.debugSnapshot;

      applyUiFeatures(baseSnapshot || second);
      if (state.dashboardMode === "charts" && state.history) {
        renderHistory(state.history);
      } else if (state.latestStatus) {
        render(state.latestStatus, state.previous);
      } else {
        render(second, null);
      }
    } catch (error) {
      if (error && error.name === "AbortError") return;
      state.debugSnapshotError = error.message || String(error);
      applyUiFeatures(baseSnapshot);
    } finally {
      state.nativeIoPhaseCaptureLoading = false;
      renderDebugSnapshotPanel(baseSnapshot || state.latestStatus || state.debugSnapshot);
    }
  }

  async function loadRetentionDiagnosticsAutoRefresh(options = {}) {
    const autoRefresh = state.retentionDiagnosticsAutoRefresh;
    if (autoRefresh.loading || autoRefresh.keys.size === 0) return;
    if (!debugDiagnosticsAvailable(state.latestStatus)) return;

    const onlyKeys = new Set(autoRefresh.keys);
    autoRefresh.loading = true;
    autoRefresh.error = null;

    try {
      const snapshot = await api(RETENTION_DEBUG_STATUS_SNAPSHOT_URL, options);
      if (options.signal && options.signal.aborted) return;
      if (!retentionWalDebugEnabled(snapshot)) return;

      const previousSnapshot = autoRefresh.snapshot || activeDebugSnapshot() || state.previousDebugSnapshot;
      autoRefresh.previousSnapshot = previousSnapshot;
      autoRefresh.snapshot = snapshot;
      renderRetentionDiagnostics(snapshot, latestHistoryForRetentionDiagnostics(), previousSnapshot, { onlyKeys });
    } catch (error) {
      if (error && error.name === "AbortError") return;
      autoRefresh.error = error.message || String(error);
      renderRetentionDiagnosticsAutoRefreshError(onlyKeys, autoRefresh.error);
    } finally {
      autoRefresh.loading = false;
    }
  }

  function latestHistoryForRetentionDiagnostics() {
    const history = state.history || {};
    if (history.latest) return history.latest;
    const samples = Array.isArray(history.samples) ? history.samples : [];
    return samples[samples.length - 1] || null;
  }

  function renderRetentionDiagnosticsAutoRefreshError(keys, error) {
    if (!els.retentionDiagnosticsGrid || !keys || keys.size === 0) return;
    keys.forEach((key) => {
      const section = els.retentionDiagnosticsGrid.querySelector(`[data-diagnostics-section="${key}"]`);
      if (!section) return;
      section.dataset.refreshError = "true";
      section.title = error || "refresh failed";
    });
  }

  function handleRetentionDiagnosticsAutoRefreshChange(event) {
    const input = event.target && event.target.closest("[data-retention-diagnostics-refresh]");
    if (!input) return;

    const key = input.dataset.retentionDiagnosticsRefresh;
    if (!key) return;

    if (input.checked) {
      state.retentionDiagnosticsAutoRefresh.keys.add(key);
    } else {
      state.retentionDiagnosticsAutoRefresh.keys.delete(key);
    }

    syncRetentionDiagnosticsAutoRefresh();
  }

  function syncRetentionDiagnosticsAutoRefresh() {
    const autoRefresh = state.retentionDiagnosticsAutoRefresh;
    if (autoRefresh.keys.size === 0) {
      if (autoRefresh.timer) {
        window.clearInterval(autoRefresh.timer);
        autoRefresh.timer = null;
      }
      return;
    }

    if (!autoRefresh.timer) {
      autoRefresh.timer = window.setInterval(() => {
        guarded(loadRetentionDiagnosticsAutoRefresh);
      }, RETENTION_DIAGNOSTICS_REFRESH_MS);
    }

    guarded(loadRetentionDiagnosticsAutoRefresh);
  }

  async function loadIngestProfile(options = {}) {
    if (!shouldLoadIngestProfile(state.latestStatus) || state.ingestProfileLoading) return;

    const refreshId = state.ingestProfileRefreshId + 1;
    state.ingestProfileRefreshId = refreshId;
    state.ingestProfileLoading = true;

    try {
      const ingestResponse = await api("/api/system/ingest_profile?limit=50&cpu=cached&cpuSampleIntervalMs=10000", options).catch((error) => ({
        ingestProfile: { error: error.message || String(error) }
      }));
      if (options.signal && options.signal.aborted) return;
      if (refreshId !== state.ingestProfileRefreshId) return;
      if (!shouldLoadIngestProfile(state.latestStatus)) return;

      const ingestProfile = ingestResponse.ingestProfile || ingestResponse;
      state.latestIngestProfile = ingestProfile;
      if (state.latestStatus) state.latestStatus.ingestProfile = ingestProfile;
      renderIngestProfile(ingestProfile);
    } finally {
      if (refreshId === state.ingestProfileRefreshId) {
        state.ingestProfileLoading = false;
      }
    }
  }

  function shouldLoadIngestProfile(snapshot = state.latestStatus) {
    return (
      debugDiagnosticsEnabled(snapshot) &&
      dashboardVisible() &&
      state.dashboardMode === "current" &&
      Boolean(els.ingestDetails && els.ingestDetails.open)
    );
  }

  async function loadHistory(options = {}, loadOptions = {}) {
    if (state.historyLoadedRange !== state.historyRange) {
      state.historyGroupResponses.clear();
      state.historyLoadedRange = state.historyRange;
    }

    const loadId = state.historyLoadId + 1;
    state.historyLoadId = loadId;
    const visibleGroups = visibleHistoryGroups();
    const groupResponses = new Map();
    const renderPartialHistory = !state.history;
    state.historyGroupResponses = groupResponses;

    const dataPromise = loadHistoryGroups(visibleGroups, options, (partialData) => {
      if (!renderPartialHistory) return;
      if (loadId !== state.historyLoadId) return;
      if (options.signal && options.signal.aborted) return;
      scheduleHistoryRender(partialData, loadId, options.signal);
    }, groupResponses);
    const storagePromise = loadStorageVolumesCached(STORAGE_VOLUMES_REFRESH_MS, options).catch((error) => ({
      storage: { error: error.message || String(error) }
    }));
    loadHistoryStatus(options, loadId, { force: loadOptions.force === true });
    ensureArchiveStorageMapStatus(options);

    const [data, storageResponse] = await Promise.all([dataPromise, storagePromise]);
    if (loadId !== state.historyLoadId) return;
    cancelScheduledHistoryRender();

    state.storage = storageResponse && storageResponse.storage;
    state.history = data;
    renderHistory(data);
    if (!debugDiagnosticsAvailable(state.latestStatus)) {
      state.beamBreakdown = null;
    }
    renderBeamBreakdownNote();
    updateConnectionStatus(state.latestStatus);
    els.updatedAt.textContent = formatDateTime(data.collectedAt);
  }

  function loadHistoryStatus(options = {}, loadId = state.historyLoadId, loadOptions = {}) {
    if (state.historyStatusLoading) return;
    if (
      loadOptions.force !== true &&
      state.latestStatus &&
      Date.now() - state.historyStatusLoadedAt < HISTORY_STATUS_REFRESH_MS
    ) {
      return;
    }

    state.historyStatusLoading = true;

    api(STATUS_SNAPSHOT_URL, options)
      .then((statusResponse) => {
        if (loadId !== state.historyLoadId) return;
        if (options.signal && options.signal.aborted) return;
        applyHistoryStatus(statusResponse);
        state.historyStatusLoadedAt = Date.now();
        updateConnectionStatus(state.latestStatus);
      })
      .catch((error) => {
        if (loadId !== state.historyLoadId) return;
        if (options.signal && options.signal.aborted) return;
        const statusResponse = { statusError: error.message || String(error) };
        applyHistoryStatus(statusResponse);
        state.historyStatusLoadedAt = Date.now();
        updateConnectionStatus(state.latestStatus);
      })
      .finally(() => {
        state.historyStatusLoading = false;
      });
  }

  function ensureArchiveStorageMapStatus(options = {}) {
    if (!dashboardVisible() || state.dashboardMode !== "charts") return;
    if (state.archiveStorageMapStatusLoading || state.archiveStorageMapRefreshLoading) return;
    if (state.archiveStorageMapRefreshTimer) return;

    if (!state.archiveStorageMap || state.archiveStorageMap.status === "running") {
      loadArchiveStorageMapStatus(options);
    }
  }

  function loadArchiveStorageMapStatus(options = {}) {
    if (state.archiveStorageMapStatusLoading || state.archiveStorageMapRefreshLoading) return;

    const loadId = state.archiveStorageMapStatusLoadId + 1;
    state.archiveStorageMapStatusLoadId = loadId;
    const refreshVersion = state.archiveStorageMapRefreshVersion;
    state.archiveStorageMapStatusLoading = true;

    api("/api/system/archive-storage-map", options)
      .then((response) => {
        if (loadId !== state.archiveStorageMapStatusLoadId) return;
        if (options.signal && options.signal.aborted) return;
        if (refreshVersion !== state.archiveStorageMapRefreshVersion) return;
        const storageMap = response && (response.archiveStorageMap || response);
        state.archiveStorageMap = storageMap;
        renderArchiveStorageMap(storageMap);
        scheduleArchiveStorageMapStatusRefresh(storageMap);
      })
      .catch((error) => {
        if (loadId !== state.archiveStorageMapStatusLoadId) return;
        if (options.signal && options.signal.aborted) return;
        if (refreshVersion !== state.archiveStorageMapRefreshVersion) return;
        state.archiveStorageMap = {
          status: "error",
          source: "camera_index_hours",
          error: error.message || String(error),
          hours: [],
          volumes: []
        };
        renderArchiveStorageMap(state.archiveStorageMap);
      })
      .finally(() => {
        if (loadId === state.archiveStorageMapStatusLoadId) {
          state.archiveStorageMapStatusLoading = false;
          renderArchiveStorageMap(state.archiveStorageMap);
        }
      });
  }

  async function refreshArchiveStorageMap() {
    if (state.archiveStorageMapRefreshLoading) return;

    clearArchiveStorageMapRefreshTimer();
    const refreshVersion = state.archiveStorageMapRefreshVersion + 1;
    state.archiveStorageMapRefreshVersion = refreshVersion;
    state.archiveStorageMapRefreshLoading = true;
    renderArchiveStorageMap(state.archiveStorageMap);

    try {
      const response = await api("/api/system/archive-storage-map/refresh", { method: "POST" });
      if (refreshVersion !== state.archiveStorageMapRefreshVersion) return;
      const storageMap = response && (response.archiveStorageMap || response);
      state.archiveStorageMap = storageMap;
      renderArchiveStorageMap(storageMap);
      scheduleArchiveStorageMapStatusRefresh(storageMap);
    } catch (error) {
      if (refreshVersion !== state.archiveStorageMapRefreshVersion) return;
      state.archiveStorageMap = {
        status: "error",
        source: "camera_index_hours",
        error: error.message || String(error),
        hours: [],
        volumes: []
      };
      renderArchiveStorageMap(state.archiveStorageMap);
      toast(error.message || String(error));
    } finally {
      if (refreshVersion === state.archiveStorageMapRefreshVersion) {
        state.archiveStorageMapRefreshLoading = false;
        renderArchiveStorageMap(state.archiveStorageMap);
      }
    }
  }

  function scheduleArchiveStorageMapStatusRefresh(storageMap) {
    clearArchiveStorageMapRefreshTimer();
    if (!storageMap || storageMap.status !== "running") return;

    state.archiveStorageMapRefreshTimer = window.setTimeout(() => {
      state.archiveStorageMapRefreshTimer = null;
      if (!dashboardVisible() || state.dashboardMode !== "charts") return;
      loadArchiveStorageMapStatus();
    }, ARCHIVE_STORAGE_MAP_REFRESH_MS);
  }

  function clearArchiveStorageMapRefreshTimer() {
    if (!state.archiveStorageMapRefreshTimer) return;
    window.clearTimeout(state.archiveStorageMapRefreshTimer);
    state.archiveStorageMapRefreshTimer = null;
  }

  function applyHistoryStatus(statusResponse) {
    const previousRetentionWalDebug = retentionWalDebugEnabled(state.latestStatus);

    if (statusResponse && !statusResponse.statusError) {
      state.latestStatus = statusResponse;
      state.latestStatusError = null;
      applyUiFeatures(statusResponse);
    } else {
      state.latestStatus = null;
      state.latestStatusError = statusResponse && statusResponse.statusError;
      applyUiFeatures(null);
    }

    if (
      state.dashboardMode === "charts" &&
      state.history &&
      previousRetentionWalDebug !== retentionWalDebugEnabled(state.latestStatus)
    ) {
      scheduleHistoryRender(state.history, state.historyLoadId);
    }
  }

  function scheduleHistoryRender(data, loadId, signal) {
    state.historyPendingRender = { data, loadId, signal };
    if (state.historyRenderFrame) return;

    state.historyRenderFrame = window.requestAnimationFrame(() => {
      state.historyRenderFrame = null;
      const pending = state.historyPendingRender;
      state.historyPendingRender = null;
      if (!pending) return;
      if (pending.loadId != null && pending.loadId !== state.historyLoadId) return;
      if (pending.signal && pending.signal.aborted) return;
      state.history = pending.data;
      renderHistory(pending.data);
      updateConnectionStatus(state.latestStatus);
      els.updatedAt.textContent = formatDateTime(pending.data.collectedAt);
    });
  }

  function cancelScheduledHistoryRender() {
    if (state.historyRenderFrame) {
      window.cancelAnimationFrame(state.historyRenderFrame);
      state.historyRenderFrame = null;
    }
    state.historyPendingRender = null;
  }

  async function loadHistoryGroups(groups, options = {}, onGroupData = null, groupResponses = new Map()) {
    const groupList = Array.from(groups || []).filter(Boolean);
    if (groupList.length === 0) return emptyHistoryResponse();

    const data = await api(historyGroupsUrl(groupList), options);
    groupList.forEach((group) => groupResponses.set(group, data));
    if (data && typeof onGroupData === "function") onGroupData(data);
    if (data) return data;
    return emptyHistoryResponse();
  }

  function historyGroupsUrl(groups) {
    const params = new URLSearchParams();
    params.set("range", state.historyRange);
    params.set("maxPoints", String(historyMaxPoints(state.historyRange)));
    params.set("groups", Array.from(groups || []).filter(Boolean).join(","));
    return `/api/system/history?${params.toString()}`;
  }

  function historyMaxPoints(range) {
    return HISTORY_MAX_POINTS_BY_RANGE[range] || 720;
  }

  function visibleHistoryGroups() {
    const groups = new Set();

    historyChartGroups().forEach(({ element, groups: chartGroups }) => {
      if (historyElementVisible(element())) {
        chartGroups.forEach((group) => groups.add(group));
      }
    });

    if (groups.size === 0) {
      ["network", "cpu", "memory"].forEach((group) => groups.add(group));
    }

    return groups;
  }

  function historyChartGroups() {
    return [
      { element: () => els.networkHistoryChart, groups: ["network"] },
      { element: () => els.cpuHistoryChart, groups: ["cpu"] },
      { element: () => els.memoryHistoryChart, groups: ["memory"] },
      { element: () => els.beamHistoryChart, groups: ["beam"] },
      { element: () => els.beamSchedulerHistoryChart, groups: ["beam"] },
      { element: () => els.diskHistoryChart, groups: ["disk"] },
      { element: () => els.diskFlowHistoryChart, groups: ["disk_flow"] },
      { element: () => els.diskIoThroughputHistoryChart, groups: ["disk_io"] },
      { element: () => els.diskIoOpsHistoryChart, groups: ["disk_io"] },
      { element: () => els.diskIoIndexRunHistoryChart, groups: ["disk_io"] },
      { element: () => els.kernelIoHistoryChart, groups: ["kernel_io"] },
      { element: () => els.hourIndexHidxHistoryChart, groups: ["index_formats"] },
      { element: () => els.cameraIndexCidxHistoryChart, groups: ["index_formats"] },
      { element: () => els.diskIoPressureHistoryChart, groups: ["disk_io"] },
      { element: () => els.retentionBacklogHistoryChart, groups: ["delete_queue"] },
      { element: () => els.writeQueueHistoryChart, groups: ["write_queue", "catalog"] },
      { element: () => els.catalogFlushHistoryChart, groups: ["catalog"] },
      { element: () => els.catalogFlushQueueHistoryChart, groups: ["catalog"] },
      { element: () => els.indexMaterializationLagHistoryChart, groups: ["materialization_lag"] },
      { element: () => els.historyIngestPipelineChart, groups: ["ingest"] },
      { element: () => els.historyIngestDirectChart, groups: ["ingest"] },
      { element: () => els.storagePressureHistoryChart, groups: ["storage"] },
      { element: () => els.streamCountHistoryChart, groups: ["streams"] }
    ];
  }

  function historyElementVisible(element) {
    if (!element) return false;
    const target = element.closest(".chart-card") || element;
    const rect = target.getBoundingClientRect();
    const margin = 300;
    return rect.width > 0 && rect.height > 0 && rect.bottom >= -margin && rect.top <= (window.innerHeight || 0) + margin;
  }

  function mergeHistoryGroupResponses(responses) {
    const valid = responses.filter((response) => response && Array.isArray(response.samples));
    if (valid.length === 0) return null;

    const byUnixMs = new Map();
    let latest = {};
    let collectedAt = null;
    let range = null;
    let ranges = null;
    let intervalMs = null;
    let retentionSeconds = null;
    let sampleCount = 0;
    let downsampled = false;
    let commonStartUnixMs = null;
    let commonEndUnixMs = null;

    valid.forEach((response) => {
      collectedAt = maxIsoTimestamp(collectedAt, response.collectedAt);
      range = response.range || range;
      ranges = response.ranges || ranges;
      intervalMs = response.intervalMs ?? intervalMs;
      retentionSeconds = response.retentionSeconds ?? retentionSeconds;
      sampleCount = Math.max(sampleCount, numberOrZero(response.sampleCount));
      downsampled = downsampled || response.downsampled === true;
      if (response.latest) latest = { ...latest, ...response.latest };

      const responseWindow = historyResponseWindow(response.samples);
      if (responseWindow) {
        commonStartUnixMs =
          commonStartUnixMs == null ? responseWindow.start : Math.max(commonStartUnixMs, responseWindow.start);
        commonEndUnixMs =
          commonEndUnixMs == null ? responseWindow.end : Math.min(commonEndUnixMs, responseWindow.end);
      }

      response.samples.forEach((sample) => {
        const key = sample && (sample.unixMs ?? sample.collectedAt);
        if (key == null) return;
        byUnixMs.set(key, { ...(byUnixMs.get(key) || {}), ...sample });
      });
    });

    let samples = Array.from(byUnixMs.values()).sort(
      (left, right) => numberOrZero(left.unixMs) - numberOrZero(right.unixMs)
    );
    if (
      Number.isFinite(commonStartUnixMs) &&
      Number.isFinite(commonEndUnixMs) &&
      commonEndUnixMs >= commonStartUnixMs
    ) {
      samples = samples.filter((sample) => {
        const unixMs = Number(sample && sample.unixMs);
        return Number.isFinite(unixMs) && unixMs >= commonStartUnixMs && unixMs <= commonEndUnixMs;
      });
    }

    if (Object.keys(latest).length === 0 && samples.length > 0) latest = samples[samples.length - 1];

    return {
      collectedAt: collectedAt || new Date().toISOString(),
      range: range || { id: state.historyRange },
      ranges: ranges || ["1h", "6h", "24h", "7d"],
      intervalMs,
      retentionSeconds,
      sampleCount,
      returnedSampleCount: samples.length,
      downsampled,
      samples,
      latest
    };
  }

  function historyResponseWindow(samples) {
    const rows = Array.isArray(samples) ? samples : [];
    let start = null;
    let end = null;

    rows.forEach((sample) => {
      const unixMs = Number(sample && sample.unixMs);
      if (!Number.isFinite(unixMs)) return;
      start = start == null ? unixMs : Math.min(start, unixMs);
      end = end == null ? unixMs : Math.max(end, unixMs);
    });

    return start == null || end == null ? null : { start, end };
  }

  function emptyHistoryResponse() {
    return {
      collectedAt: new Date().toISOString(),
      range: { id: state.historyRange },
      ranges: ["1h", "6h", "24h", "7d"],
      sampleCount: 0,
      returnedSampleCount: 0,
      downsampled: false,
      samples: [],
      latest: null
    };
  }

  function maxIsoTimestamp(left, right) {
    if (!left) return right || null;
    if (!right) return left;
    return Date.parse(right) > Date.parse(left) ? right : left;
  }

  async function loadStorageVolumesCached(maxAgeMs = 60_000, options = {}) {
    const now = Date.now();
    if (state.storage && now - state.storageLoadedAt < maxAgeMs) {
      return { storage: state.storage };
    }

    const response = await api("/api/storage/volumes", options);
    state.storage = response && response.storage;
    state.storageLoadedAt = Date.now();
    return response;
  }

  function systemFeatures(snapshot) {
    return (snapshot && snapshot.ui && snapshot.ui.features) || {};
  }

  function debugDiagnosticsEnabled(snapshot = state.latestStatus) {
    return debugDiagnosticsSnapshotIncluded(snapshot);
  }

  function segmentLifecycleEnabled() {
    // The lifecycle graph joins NativeIO/RawFileIO/Retention details. Keep it
    // tied to the manual debug snapshot so normal dashboard polling stays cheap.
    return Boolean(activeDebugSnapshot());
  }

  function debugDiagnosticsSnapshotIncluded(snapshot) {
    const features = systemFeatures(snapshot);
    return features.debugDiagnosticsIncluded === true || features.retentionWalDebug === true;
  }

  function debugDiagnosticsAvailable(snapshot = state.latestStatus) {
    const features = systemFeatures(snapshot);
    return (
      features.debugDiagnostics === true ||
      debugDiagnosticsSnapshotIncluded(snapshot) ||
      debugDiagnosticsSnapshotIncluded(state.debugSnapshot)
    );
  }

  function retentionWalDebugEnabled(snapshot = state.latestStatus) {
    return systemFeatures(snapshot).retentionWalDebug === true;
  }

  function activeDebugSnapshot() {
    return debugDiagnosticsSnapshotIncluded(state.debugSnapshot) ? state.debugSnapshot : null;
  }

  function debugSnapshotPlaceholder(snapshot = state.latestStatus) {
    if (debugDiagnosticsAvailable(snapshot)) {
      return { status: "not_loaded" };
    }
    return { status: "disabled" };
  }

  function clearDebugSnapshotIfDisabled(snapshot) {
    const features = systemFeatures(snapshot);
    const hasDebugFeatureInfo =
      features.debugDiagnostics != null ||
      features.debugDiagnosticsIncluded != null ||
      features.retentionWalDebug != null;

    if (!hasDebugFeatureInfo || debugDiagnosticsAvailable(snapshot)) return;

    state.debugSnapshot = null;
    state.previousDebugSnapshot = null;
    state.debugSnapshotError = null;
    state.debugSnapshotLoadedAt = 0;
    state.retentionDiagnosticsAutoRefresh.keys.clear();
    state.retentionDiagnosticsAutoRefresh.snapshot = null;
    state.retentionDiagnosticsAutoRefresh.previousSnapshot = null;
    state.retentionDiagnosticsAutoRefresh.error = null;
    syncRetentionDiagnosticsAutoRefresh();
  }

  function renderDebugSnapshotPanel(snapshot = state.latestStatus) {
    if (!els.debugSnapshotPanel) return;

    const hasStatus = Boolean(snapshot || state.latestStatus || state.debugSnapshot || state.debugSnapshotError);
    const available = debugDiagnosticsAvailable(snapshot);
    const loaded = debugDiagnosticsSnapshotIncluded(state.debugSnapshot);
    els.debugSnapshotPanel.hidden = !hasStatus;

    if (els.debugSnapshotRefresh) {
      els.debugSnapshotRefresh.disabled = state.debugSnapshotLoading || state.nativeIoPhaseCaptureLoading || !available;
      els.debugSnapshotRefresh.textContent = state.debugSnapshotLoading
        ? tr("debugSnapshotLoadingButton", "Загрузка...")
        : loaded
          ? tr("debugSnapshotRefreshAgain", "Обновить снова")
          : tr("debugSnapshotRefresh", "Обновить debug snapshot");
    }
    if (els.nativeIoPhaseCapture) {
      els.nativeIoPhaseCapture.disabled = state.debugSnapshotLoading || state.nativeIoPhaseCaptureLoading || !available;
      els.nativeIoPhaseCapture.textContent = state.nativeIoPhaseCaptureLoading
        ? tr("nativeIoPhaseCaptureLoadingButton", "Снимаю окно...")
        : tr("nativeIoPhaseCapture", "Снять окно Native IO");
    }

    if (!els.debugSnapshotStatus) return;

    if (state.nativeIoPhaseCaptureLoading) {
      setText(
        els.debugSnapshotStatus,
        tr("nativeIoPhaseCaptureLoading", "Debug diagnostics включён · снимаю окно Native IO Gateway...")
      );
      return;
    }

    if (state.debugSnapshotLoading) {
      setText(
        els.debugSnapshotStatus,
        tr("debugSnapshotLoading", "Debug diagnostics включён · debug snapshot загружается...")
      );
      return;
    }

    if (state.debugSnapshotError) {
      setText(
        els.debugSnapshotStatus,
        tr("debugSnapshotError", "Debug diagnostics включён · ошибка: {error}", {
          error: state.debugSnapshotError
        })
      );
      return;
    }

    if (loaded) {
      const updatedAt =
        (state.debugSnapshot && state.debugSnapshot.collectedAt) ||
        (state.debugSnapshotLoadedAt ? new Date(state.debugSnapshotLoadedAt).toISOString() : null);
      setText(
        els.debugSnapshotStatus,
        tr("debugSnapshotLoaded", "Debug diagnostics включён · обновлено {time}", {
          time: updatedAt ? formatDateTime(updatedAt) : "-"
        })
      );
      return;
    }

    if (available) {
      setText(
        els.debugSnapshotStatus,
        tr("debugSnapshotNotLoaded", "Debug diagnostics включён · debug snapshot не загружен")
      );
      return;
    }

    setText(els.debugSnapshotStatus, tr("debugSnapshotDisabled", "debug disabled"));
  }

  function applyUiFeatures(snapshot) {
    clearDebugSnapshotIfDisabled(snapshot);
    const features = systemFeatures(snapshot);
    const loadedDebugSnapshot = activeDebugSnapshot();
    const debugVisible = debugDiagnosticsAvailable(snapshot);
    const retentionWalVisible = Boolean(loadedDebugSnapshot && retentionWalDebugEnabled(loadedDebugSnapshot));
    window.SesameDvrSystemFeatures = Object.assign({}, window.SesameDvrSystemFeatures || {}, features, {
      debugDiagnostics: debugVisible,
      debugDiagnosticsAvailable: debugDiagnosticsAvailable(snapshot),
      retentionWalDebug: retentionWalVisible
    });

    renderDebugSnapshotPanel(snapshot);

    els.debugDiagnosticsSections.forEach((section) => {
      section.hidden = !debugVisible;
    });

    els.retentionWalDebugSections.forEach((section) => {
      section.hidden = !retentionWalVisible;
    });

    applySegmentLifecycleVisibility(segmentLifecycleEnabled());
  }

  function applySegmentLifecycleVisibility(visible) {
    const show = Boolean(visible);

    els.dashboardModeTabs.forEach((tab) => {
      if (tab.dataset.dashboardMode === "lifecycle") tab.hidden = !show;
    });

    if (els.dashboardPanels.lifecycle) {
      els.dashboardPanels.lifecycle.hidden = !show;
    }

    if (!show && state.dashboardMode === "lifecycle") {
      setDashboardMode("charts");
      if (els.segmentLifecycle) els.segmentLifecycle.replaceChildren();
    }
  }

  function updateConnectionStatus(snapshot) {
    if (!els.connectionStatus) return;
    const text = dashboardStatusText(snapshot);
    els.connectionStatus.textContent = text;
    els.connectionStatus.title = text;
  }

  function dashboardStatusText(snapshot) {
    const parts = [tr("online", "online")];
    const retention = snapshot && snapshot.retention ? snapshot.retention : {};
    const warmup = retention.catalogWarmup || {};

    if ((warmup.running === true && warmup.ready !== true) || retention.status === "waiting_catalog_warmup") {
      parts.push("waiting_catalog_warmup");

      const loaded = numberOrNull(warmup.loadedCameras);
      const total = numberOrNull(warmup.cameras);
      if (loaded != null && total != null && total > 0) {
        parts.push(`${formatCount(loaded)}/${formatCount(total)} cameras`);
      }

      const hours = numberOrNull(warmup.hours);
      if (hours != null && hours > 0) {
        parts.push(`${formatCount(hours)} hours`);
      }

      const elapsed = numberOrNull(warmup.elapsedMs);
      if (elapsed != null && elapsed > 0) {
        parts.push(formatMs(elapsed));
      }
    } else if (warmup.running === true && warmup.ready === true) {
      parts.push("catalog_warmup_background");

      const loaded = numberOrNull(warmup.loadedCameras);
      const total = numberOrNull(warmup.cameras);
      if (loaded != null && total != null && total > 0) {
        parts.push(`${formatCount(loaded)}/${formatCount(total)} cameras`);
      }
    } else if (retention.status && retention.status !== "ok") {
      parts.push(retention.status);
    }

    return parts.filter(Boolean).join(" · ");
  }

  async function loadBeamBreakdown() {
    if (!debugDiagnosticsAvailable(state.latestStatus)) {
      state.beamBreakdown = null;
      renderBeamBreakdownNote();
      return;
    }

    if (state.beamBreakdownLoading) {
      renderBeamBreakdownNote();
      return;
    }

    state.beamBreakdownLoading = true;
    renderBeamBreakdownNote(tr("beamReductionsUpdating", "BEAM reductions: обновление..."));

    try {
      const data = await api("/api/system/beam_profile?duration_ms=1000&limit=8");
      state.beamBreakdown = data && data.beamProfile;
      state.beamBreakdownLoadedAt = Date.now();
      renderBeamBreakdownNote();
    } catch (error) {
      renderBeamBreakdownNote(`BEAM reductions: ${error.message || error}`);
    } finally {
      state.beamBreakdownLoading = false;
    }
  }

  async function loadDashboard(options = {}) {
    const force = options.force === true;
    const previousRefresh = state.dashboardRefresh;

    if (previousRefresh.loading) {
      if (!force) return;
      if (previousRefresh.controller) previousRefresh.controller.abort();
    }

    const controller = typeof AbortController === "function" ? new AbortController() : null;
    const refreshId = previousRefresh.id + 1;
    state.dashboardRefresh = { loading: true, controller, id: refreshId };

    try {
      const requestOptions = controller ? { signal: controller.signal } : {};

      if (state.dashboardMode === "current" || state.dashboardMode === "lifecycle") {
        await loadStatus(requestOptions);
      } else {
        await loadHistory(requestOptions, { force });
      }
    } catch (error) {
      if (error && error.name === "AbortError") return;
      throw error;
    } finally {
      if (state.dashboardRefresh.id === refreshId) {
        state.dashboardRefresh = { loading: false, controller: null, id: refreshId };
      }
    }
  }

  function render(snapshot, previous) {
    const debugSnapshot = activeDebugSnapshot();
    const previousDebugSnapshot = debugSnapshot ? state.previousDebugSnapshot : null;
    const debugElapsedSeconds = debugSnapshot ? elapsedSeconds(debugSnapshot, previousDebugSnapshot) : 0;

    renderHost(snapshot.host || {});
    renderHardware(snapshot.hardware || {});
    renderCpu(
      snapshot.cpu || {},
      previous && previous.cpu,
      snapshot.systemPressure || {},
      previous && previous.systemPressure,
      elapsedSeconds(snapshot, previous)
    );
    renderMemory(snapshot.memory || {});
    renderProcesses(snapshot.processes || {}, snapshot.cpu || {}, previous);
    renderStorage(snapshot.storage || {});
    renderDiskIoScheduler(snapshot.diskIoScheduler || {});
    renderNativeIoGateway(
      debugSnapshot ? debugSnapshot.nativeIoGateway || {} : debugSnapshotPlaceholder(snapshot),
      previousDebugSnapshot && previousDebugSnapshot.nativeIoGateway,
      debugElapsedSeconds
    );
    renderRawFileIO(debugSnapshot ? debugSnapshot.rawFileIO || {} : debugSnapshotPlaceholder(snapshot));
    renderKernelIO(debugSnapshot ? debugSnapshot.kernelIo || {} : debugSnapshotPlaceholder(snapshot));
    renderMotionEventRangeStore(snapshot.motionEventRangeStore);
    const ingestProfile =
      els.ingestDetails && els.ingestDetails.open
        ? (debugSnapshot && debugSnapshot.ingestProfile) || snapshot.ingestProfile || state.latestIngestProfile
        : null;
    if (ingestProfile) {
      renderIngestProfile(ingestProfile);
    }
    renderNetwork(snapshot.network || {}, snapshot, previous);
    renderDisks(snapshot.disks || [], snapshot.archiveOrphans || null, snapshot.storage || state.storage || {});
    renderBeam(snapshot);
    if (debugSnapshot && retentionWalDebugEnabled(debugSnapshot)) {
      if (state.retentionDiagnosticsAutoRefresh.keys.size === 0) {
        renderRetentionDiagnostics(debugSnapshot, null, previousDebugSnapshot);
      }
      renderTimelapseWorkflow(debugSnapshot);
    }
    renderSegmentLifecycle(snapshot, debugSnapshot);
  }

  function renderSegmentLifecycle(snapshot, debugSnapshot = activeDebugSnapshot()) {
    if (!els.segmentLifecycle) return;
    if (!debugSnapshot) {
      els.segmentLifecycle.replaceChildren();
      return;
    }

    const base = snapshot || {};
    const source = debugSnapshot || base;
    const retention = source.retention || base.retention || {};
    const writeQueue = source.writeQueue || base.writeQueue || {};
    const deleteQueue = retention.deleteQueue || {};
    const indexQueue = retention.indexMutationQueue || {};
    const cameraMaterializer = retention.cameraIndexMaterializer || {};
    const volumeMaterializer = retention.volumeIndexMaterializer || {};
    const catalogQueue = writeQueue.catalogQueue || {};
    const nativeGateway = debugSnapshot ? debugSnapshot.nativeIoGateway || {} : debugSnapshotPlaceholder(snapshot);
    const rawFileIO = debugSnapshot ? debugSnapshot.rawFileIO || {} : debugSnapshotPlaceholder(snapshot);
    const ingest = source.ingestProfile || base.ingestProfile || state.latestIngestProfile || {};
    const recordingStatusCache = retention.recordingStatusCache || {};
    const caches = normalizedCacheStats(
      source,
      retention,
      retention.catalogCache || {},
      recordingStatusCache,
      retention.timelapseSegmentsCache || {}
    );
    const hourIndexCache = caches.hourIndex || {};
    const cameraIndexCache = caches.cameraIndex || {};
    const cameraIndexCidx = source.cameraIndexCidx || {};
    const traceRegistry =
      (debugSnapshot && debugSnapshot.debugTraceRegistry) || base.debugTraceRegistry || {};

    const stages = {
      ingest: lifecycleCard("ingest", "FFmpegIngest", "producer", [
        ["streams", formatCount(ingest.running || source.streamArchiveWriting || source.streamRuntimeOn)],
        ["packets", formatOpsRate(ingest.packetsPerSecond)],
        ["read", formatOpsRate(ingest.readCallsPerSecond)],
        ["mux/write", formatMsPerSecond(ingest.muxWriteMsPerSecond || ingest.writePacketMsPerSecond)]
      ]),
      target: lifecycleCard("target", "ArchiveTargetBroker", "target/commit", [
        ["mailbox", formatCount(writeQueue.targetMailboxPending)],
        ["commit pending", formatCount(writeQueue.commitPending)],
        ["target wait", formatMs(writeQueue.targetAvgWaitMs)],
        ["flush active", formatCount(catalogQueue.activeFlushPending)]
      ]),
      native: lifecycleCard("native", "NativeIoGateway", "archive_write / commit", [
        ["archive write", lifecycleGatewayClassText(nativeGateway, "archive_write")],
        ["archive commit", lifecycleGatewayClassText(nativeGateway, "archive_commit")],
        ["index write", lifecycleGatewayClassText(nativeGateway, "index_write")],
        ["raw ops", lifecycleRawFileOpsText(rawFileIO)]
      ], { debug: !debugSnapshot }),
      archiveIndex: lifecycleCard("archive-index", "ArchiveIndexQueue", "segment registrations", [
        ["index queue", formatCount(writeQueue.indexQueuePending || writeQueue.indexPending)],
        ["catalog backlog", `${formatCount(catalogQueue.queuedPending)} queued · ${formatCount(catalogQueue.activeFlushPending)} active`],
        ["batch", formatCount(catalogQueue.maxCamerasPerFlush || catalogQueue.batchCameras)],
        ["oldest", formatMs(catalogQueue.oldestAgeMs)]
      ]),
      hourIndex: lifecycleCard("hour-index", "HourIndex", ".hidx source of truth", [
        ["retention IO", lifecycleArchiveIndexBrief(retention.archive || {})],
        ["hidx write", lifecycleHidxWriteBrief(source.hourIndexHidx || {})],
        ["hidx read", lifecycleHidxReadBrief(source.hourIndexHidx || {})]
      ]),
      hourCache: lifecycleCard("hour-cache", "HourIndexCache", "full + delta", [
        ["payload", lifecycleValue(catalogQueue.hourIndexLiveCache && catalogQueue.hourIndexLiveCache.payloadEntries, "entries")],
        ["delta", lifecycleValue(catalogQueue.hourIndexLiveCache && catalogQueue.hourIndexLiveCache.deltaEntries, "entries")],
        ["pending cameras", formatCount(catalogQueue.hourIndexLiveCache && catalogQueue.hourIndexLiveCache.pendingCameras)],
        ["oldest", formatMs(catalogQueue.hourIndexLiveCache && catalogQueue.hourIndexLiveCache.oldestMs)]
      ], { compact: true }),
      cameraMat: lifecycleCard("camera-mat", "CameraIndexMaterializer", ".cidx materialization", [
        ["queue", lifecycleCameraMaterializerQueueBrief(cameraMaterializer)],
        ["workers", lifecycleMaterializerWorkersBrief(cameraMaterializer)],
        ["flush", lifecycleMaterializerFlushBrief(cameraMaterializer)],
        ["phases", lifecycleCameraMaterializerPhaseBrief(cameraMaterializer)],
        ["native flusher", retentionCidxIntentFlusherText(cameraMaterializer.cidxIntentFlusher || {})],
        ["cidx batch", lifecycleCidxPatchBrief(source.cameraIndexCidx || {})],
        ["cidx read", lifecycleCidxReadBrief(source.cameraIndexCidx || {})]
      ]),
      cameraCache: lifecycleCard("camera-cache", "CameraIndexCache", "layout/index/volumeDelta", [
        ["layout", lifecycleCacheBrief({ ...(cameraIndexCidx.layoutCache || {}), ...(cameraIndexCache.layout || {}) })],
        ["pending", lifecyclePendingCameraIndexBrief(hourIndexCache.delta || {}, cameraMaterializer)],
        ["index", lifecycleCacheBrief(cameraIndexCache.index || {})],
        ["paths", lifecycleCacheBrief(cameraIndexCache.paths || {})],
        ["volumeDelta", lifecycleCacheBrief(cameraIndexCache.volumeDelta || {})]
      ], { compact: true }),
      volumeMat: lifecycleCard("volume-mat", "VolumeIndexMaterializer", "volume index projection", [
        ["queue", retentionVolumeMaterializerText(volumeMaterializer)],
        ["flush", retentionIndexFlushText(volumeMaterializer)],
        ["phases", retentionVolumeMaterializerPhaseText(volumeMaterializer)]
      ]),
      retention: lifecycleCard("retention", "Retention Planner", "expired candidates", [
        ["status", retention.status || retention.reason || "-"],
        ["cursor", lifecycleCursorText(retention.archive || {})],
        ["archive phase", formatMs(retention.archive && retention.archive.durationMs)],
        ["work", retentionWorkText(retention.archive || {})]
      ]),
      indexMutation: lifecycleCard("index-mutation", "IndexMutationQueue", "HourIndex delete/tombstone", [
        ["pending", formatCount(indexQueue.pending)],
        ["flush last", formatMs(indexQueue.lastFlushMs)],
        ["flush max", formatMs(indexQueue.maxFlushMs)],
        ["failures", formatCount(indexQueue.failures)]
      ], { compact: true }),
      deleteQueue: lifecycleCard("delete-queue", "DeleteQueue", "physical delete", [
        ["pending", deleteQueuePendingSplitText(deleteQueue)],
        ["active", `${formatCount(deleteQueue.activeTasks)} tasks · ${formatCount(deleteQueue.activeWorkers)} workers`],
        ["actual", deleteQueueActualStateText(deleteQueue)],
        ["throughput", deleteQueueThroughputText(deleteQueue)],
        ["head", lifecycleDeleteHeadText(deleteQueue)]
      ]),
      statusCache: lifecycleCard("status-cache", "RecordingStatusCache", "player/API ranges", [
        ["cache", lifecycleRecordingStatusBrief(recordingStatusCache)],
        ["entries", lifecycleCacheEntries(caches.recordingStatus || recordingStatusCache)],
        ["hit rate", lifecycleCacheHitRate(recordingStatusCache)]
      ], { compact: true })
    };

    const graph = document.createElement("div");
    graph.className = "segment-lifecycle-graph";
    graph.append(
      lifecyclePipelineStage(stages.ingest),
      lifecycleEdge(
        "target request",
        `${formatCount(writeQueue.targetMailboxPending)} mailbox · wait ${formatMs(writeQueue.targetAvgWaitMs)}`
      ),
      lifecyclePipelineStage(stages.target),
      lifecycleEdge(
        "tmp archive write",
        lifecycleGatewayClassText(nativeGateway, "archive_write")
      ),
      lifecyclePipelineStage(stages.native),
      lifecycleEdge(
        "commit handoff",
        `${formatCount(writeQueue.commitPending)} pending · ${lifecycleGatewayClassText(nativeGateway, "archive_commit")}`
      ),
      lifecyclePipelineStage(stages.archiveIndex),
      lifecycleEdge(
        "HourIndex upsert",
        `queue ${formatCount(writeQueue.indexQueuePending || writeQueue.indexPending)} · batch ${formatCount(catalogQueue.maxCamerasPerFlush || catalogQueue.batchCameras)}`
      ),
      lifecyclePipelineSplit(stages.hourIndex, [
        lifecycleBranch(
          "live summary/delta handoff",
          `${lifecycleValue(catalogQueue.hourIndexLiveCache && catalogQueue.hourIndexLiveCache.deltaEntries, "delta")} · oldest ${formatMs(catalogQueue.hourIndexLiveCache && catalogQueue.hourIndexLiveCache.oldestMs)}`,
          stages.hourCache
        ),
        lifecycleBranch(
          "read API cache",
          `entries ${lifecycleCacheEntries(caches.recordingStatus || recordingStatusCache)} · hit ${lifecycleCacheHitRate(recordingStatusCache)}`,
          stages.statusCache
        )
      ]),
      lifecycleEdge(
        "dirty {volume,camera}",
        `${formatCount(catalogQueue.hourIndexLiveCache && catalogQueue.hourIndexLiveCache.pendingCameras)} cameras`
      ),
      lifecyclePipelineSplit(stages.cameraMat, [
        lifecycleBranch(
          "patch/cache update",
          lifecyclePendingCameraIndexBrief(hourIndexCache.delta || {}, cameraMaterializer),
          stages.cameraCache
        )
      ]),
      lifecycleEdge(
        "camera summary delta",
        lifecycleCacheEntries(cameraIndexCache.volumeDelta || {})
      ),
      lifecyclePipelineStage(stages.volumeMat),
      lifecycleEdge(
        "VolumeIndex projection",
        retentionVolumeMaterializerText(volumeMaterializer)
      ),
      lifecyclePipelineStage(stages.retention),
      lifecycleEdge(
        "expired work enqueue",
        retentionWorkText(retention.archive || {})
      ),
      lifecyclePipelineSplit(stages.deleteQueue, [
        lifecycleBranch(
          "missing dir / tombstone feedback",
          `${formatCount(deleteQueue.missingDirIndexEnqueued)} enqueued · ${formatCount(deleteQueue.missingDirIndexSkipped)} skipped`,
          stages.indexMutation
        )
      ])
    );

    const note = document.createElement("p");
    note.className = "segment-lifecycle-note";
    note.textContent = debugSnapshot
      ? "Показаны данные из последнего debug snapshot и текущего status. Метрики внутри блоков относятся к стадии обработки, подписи на стрелках — к передаче работы между стадиями."
      : "Показаны дешёвые status-метрики. Для NativeIo/RawFileIO/Retention деталей нажмите «Обновить debug snapshot» в блоке Debug diagnostics.";

    els.segmentLifecycle.replaceChildren(note, graph, lifecycleTraceRegistryPanel(traceRegistry, debugSnapshot));
  }

  function lifecycleTraceRegistryPanel(registry, debugSnapshot) {
    const panel = document.createElement("section");
    panel.className = "segment-trace-registry";

    const head = document.createElement("div");
    head.className = "segment-trace-registry-head";
    const title = document.createElement("h3");
    title.textContent = "Debug trace registry";
    const status = document.createElement("span");
    status.textContent = lifecycleTraceRegistryStatus(registry, debugSnapshot);
    head.append(title, status);

    const actions = document.createElement("div");
    actions.className = "segment-trace-actions";
    const unavailable =
      !debugSnapshot ||
      !registry ||
      registry.status === "disabled" ||
      registry.status === "not_running";
    const timedOut = registry && registry.status === "timeout";
    const queued = numberOrZero(registry && registry.messageQueueLen);
    const dropped = numberOrZero(registry && registry.dropStats && registry.dropStats.dropped);
    const hasContent =
      numberOrZero(registry && registry.traceCount) > 0 ||
      numberOrZero((registry && registry.pendingCaptureRules || []).length) > 0 ||
      queued > 0 ||
      dropped > 0;
    actions.append(
      lifecycleTraceButton("capture-segment", "Поймать следующий segment", unavailable || timedOut, "segment"),
      lifecycleTraceButton("capture-delete", "Поймать следующий file", unavailable || timedOut, "delete_file"),
      lifecycleTraceButton("capture-delete", "Поймать следующий dir", unavailable || timedOut, "delete_dir"),
      lifecycleTraceButton("manual", "Добавить path вручную", unavailable || timedOut),
      lifecycleTraceButton("clear", "Очистить список", unavailable || !hasContent)
    );

    panel.append(head, actions, lifecycleTraceList(registry));
    return panel;
  }

  function lifecycleTraceRegistryStatus(registry, debugSnapshot) {
    if (!debugSnapshot) return "debug snapshot не загружен";
    if (!registry || registry.status === "disabled") return "disabled";
    const queue = numberOrZero(registry.messageQueueLen);
    const dropped = numberOrZero(registry.dropStats && registry.dropStats.dropped);
    const suffix = queue > 0 || dropped > 0
      ? ` · mailbox ${formatCount(queue)} · dropped ${formatCount(dropped)}`
      : "";
    if (registry.status && registry.status !== "ok") return `${registry.status}${suffix}`;
    return `${formatCount(registry.traceCount)} traces · ${formatCount((registry.pendingCaptureRules || []).length)} capture rules${suffix}`;
  }

  function lifecycleTraceButton(action, label, disabled, kind = "") {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "segment-trace-button";
    button.dataset.traceAction = action;
    if (kind) button.dataset.traceKind = kind;
    button.disabled = Boolean(disabled);
    button.textContent = label;
    return button;
  }

  function lifecycleTraceList(registry) {
    const traces = Array.isArray(registry && registry.traces) ? registry.traces : [];
    const list = document.createElement("div");
    list.className = "segment-trace-list";

    if (traces.length === 0) {
      const empty = document.createElement("p");
      empty.className = "segment-lifecycle-note";
      empty.textContent = "Отслеживаемых объектов пока нет.";
      list.appendChild(empty);
      return list;
    }

    traces.slice().reverse().forEach((trace) => {
      const item = document.createElement("article");
      item.className = "segment-trace-item";

      const head = document.createElement("div");
      head.className = "segment-trace-item-head";
      const title = document.createElement("strong");
      title.textContent = `${trace.type || "trace"} · ${trace.status || "active"}`;
      const remove = document.createElement("button");
      remove.type = "button";
      remove.className = "segment-trace-remove";
      remove.dataset.traceAction = "delete";
      remove.dataset.traceId = trace.id || "";
      remove.textContent = "Убрать";
      head.append(title, remove);

      const object = document.createElement("div");
      object.className = "segment-trace-object";
      object.textContent = lifecycleTraceObjectText(trace.object || {});

      item.append(head, object, lifecycleTracePipeline(trace));
      list.appendChild(item);
    });

    return list;
  }

  function lifecycleTracePipeline(trace) {
    const events = Array.isArray(trace && trace.events) ? trace.events : [];
    const pipeline = document.createElement("div");
    pipeline.className = "segment-trace-pipeline";

    if (events.length === 0) {
      const empty = document.createElement("p");
      empty.className = "segment-lifecycle-note";
      empty.textContent = "Событий по объекту пока нет.";
      pipeline.appendChild(empty);
      return pipeline;
    }

    const grouped = new Map();
    events.forEach((event) => {
      const stageId = lifecycleTraceStageId(event);
      if (!grouped.has(stageId)) grouped.set(stageId, []);
      grouped.get(stageId).push(event);
    });

    const orderedStages = lifecycleTraceStageOrder()
      .filter(([stageId]) => grouped.has(stageId))
      .map(([stageId, label]) => ({ stageId, label, events: grouped.get(stageId) || [] }));

    orderedStages.forEach((stage, index) => {
      if (index > 0) {
        pipeline.appendChild(lifecycleTraceEdge(orderedStages[index - 1], stage));
      }
      pipeline.appendChild(lifecycleTraceStage(stage));
    });

    return pipeline;
  }

  function lifecycleTraceStageOrder() {
    return [
      ["capture", "Capture"],
      ["commit", "Archive commit"],
      ["archive-index", "ArchiveIndexQueue"],
      ["hour-cache", "HourIndex cache"],
      ["camera-index", "CameraIndex"],
      ["volume-index", "VolumeIndex"],
      ["planner", "Planner"],
      ["delete-queue", "DeleteQueue"],
      ["index-feedback", "Index feedback"],
      ["failed", "Ошибка"],
      ["other", "Прочее"]
    ];
  }

  function lifecycleTraceStageId(event) {
    const stage = String(event && event.stage || "").toLowerCase();
    if (!stage) return "other";
    if (stage.includes("failed") || stage.includes("error")) return "failed";
    if (stage.includes("capture")) return "capture";
    if (stage.startsWith("archive_commit")) return "commit";
    if (stage.startsWith("archive_index")) return "archive-index";
    if (stage.startsWith("hour_index_delta") || stage.includes("hour_index_cache")) return "hour-cache";
    if (stage.startsWith("camera_materializer") || stage.includes("camera_index")) return "camera-index";
    if (stage.startsWith("volume_materializer") || stage.includes("volume_index")) return "volume-index";
    if (stage.startsWith("delete_queue")) return "delete-queue";
    if (stage.includes("index_feedback") || stage.includes("index_tombstone")) return "index-feedback";
    if (stage.includes("retention") || stage.includes("planner")) return "planner";
    return "other";
  }

  function lifecycleTraceStage(stage) {
    const node = document.createElement("article");
    node.className = `segment-trace-stage is-${stage.stageId}`;

    const head = document.createElement("div");
    head.className = "segment-trace-stage-head";
    const title = document.createElement("strong");
    title.textContent = stage.label;
    const meta = document.createElement("span");
    meta.textContent = `${formatCount(stage.events.length)} events · ${formatTraceTime(stage.events[stage.events.length - 1] && stage.events[stage.events.length - 1].atMs)}`;
    head.append(title, meta);

    const list = document.createElement("ul");
    list.className = "segment-trace-stage-events";
    stage.events.slice(-4).forEach((event) => {
      const row = document.createElement("li");
      const eventName = document.createElement("strong");
      eventName.textContent = event.stage || "-";
      const attrs = document.createElement("span");
      attrs.textContent = lifecycleTraceAttrsText(event.attrs || {});
      row.append(eventName, attrs);
      list.appendChild(row);
    });

    node.append(head, list);
    return node;
  }

  function lifecycleTraceEdge(previous, next) {
    const edge = document.createElement("div");
    edge.className = "segment-trace-edge";
    const lastPrevious = previous && previous.events && previous.events[previous.events.length - 1];
    const firstNext = next && next.events && next.events[0];
    const delta = lifecycleTraceEventDeltaMs(lastPrevious, firstNext);
    edge.textContent = delta == null ? "handoff" : `handoff · ${formatMs(delta)}`;
    return edge;
  }

  function lifecycleTraceEventDeltaMs(left, right) {
    const leftMs = Number(left && left.atMs);
    const rightMs = Number(right && right.atMs);
    if (!Number.isFinite(leftMs) || !Number.isFinite(rightMs) || rightMs < leftMs) return null;
    return rightMs - leftMs;
  }

  function lifecycleTraceObjectText(object) {
    if (!object || typeof object !== "object") return "-";
    const parts = [
      object.camera,
      object.volumeId,
      object.hourKey,
      object.path || object.segmentPath || object.relative
    ].filter(Boolean);
    return parts.length > 0 ? parts.join(" · ") : JSON.stringify(object);
  }

  function lifecycleTraceAttrsText(attrs) {
    if (!attrs || typeof attrs !== "object") return "-";
    const parts = Object.entries(attrs)
      .filter(([_key, value]) => value != null && value !== "")
      .slice(0, 6)
      .map(([key, value]) => `${key}=${lifecycleTraceValueText(value)}`);
    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function lifecycleTraceValueText(value) {
    if (value == null) return "-";
    if (typeof value === "string" || typeof value === "number" || typeof value === "boolean") {
      return String(value);
    }
    if (Array.isArray(value)) {
      const items = value.slice(0, 4).map(lifecycleTraceValueText);
      return `[${items.join(", ")}${value.length > 4 ? ", ..." : ""}]`;
    }
    if (typeof value === "object") {
      const entries = Object.entries(value)
        .filter(([_key, nested]) => nested != null && nested !== "")
        .slice(0, 5)
        .map(([key, nested]) => `${key}: ${lifecycleTraceValueText(nested)}`);
      return `{${entries.join(", ")}${Object.keys(value).length > 5 ? ", ..." : ""}}`;
    }
    return String(value);
  }

  function formatTraceTime(value) {
    const ms = Number(value);
    return Number.isFinite(ms) && ms > 0 ? new Date(ms).toLocaleTimeString("ru-RU") : "-";
  }

  async function handleLifecycleTraceAction(event) {
    const button = event.target && event.target.closest("[data-trace-action]");
    if (!button) return;

    event.preventDefault();
    const action = button.dataset.traceAction;

    if (action === "capture-segment" || action === "capture-delete") {
      await api("/api/system/debug-traces/capture-next", {
        method: "POST",
        body: { kind: button.dataset.traceKind || "segment", count: 1 }
      });
      await loadDebugSnapshot();
      return;
    }

    if (action === "manual") {
      const path = window.prompt("Path, который надо отслеживать");
      if (!path) return;
      await api("/api/system/debug-traces/manual", {
        method: "POST",
        body: { object: { type: "manual", path } }
      });
      await loadDebugSnapshot();
      return;
    }

    if (action === "delete") {
      const traceId = button.dataset.traceId;
      if (!traceId) return;
      await api(`/api/system/debug-traces/${encodeURIComponent(traceId)}`, { method: "DELETE" });
      await loadDebugSnapshot();
      return;
    }

    if (action === "clear") {
      await api("/api/system/debug-traces", { method: "DELETE" });
      await loadDebugSnapshot();
    }
  }

  function lifecycleCard(kind, title, subtitle, rows, options = {}) {
    const card = document.createElement("article");
    card.className = `segment-lifecycle-card is-${kind}`;
    if (options.debug) card.classList.add("needs-debug");
    if (options.compact) card.classList.add("is-compact");

    const head = document.createElement("div");
    head.className = "segment-lifecycle-card-head";
    const titleEl = document.createElement("h3");
    titleEl.textContent = title;
    const subtitleEl = document.createElement("span");
    subtitleEl.textContent = subtitle;
    head.append(titleEl, subtitleEl);
    card.appendChild(head);

    const dl = document.createElement("dl");
    rows.forEach(([label, value]) => {
      const dt = document.createElement("dt");
      dt.textContent = label;
      const dd = document.createElement("dd");
      dd.textContent = value == null || value === "" ? "-" : String(value);
      dl.append(dt, dd);
    });
    card.appendChild(dl);
    return card;
  }

  function lifecyclePipelineStage(card) {
    const row = document.createElement("div");
    row.className = "segment-lifecycle-stage";
    row.appendChild(card);
    return row;
  }

  function lifecyclePipelineSplit(mainCard, branches) {
    const split = document.createElement("div");
    split.className = "segment-lifecycle-split";

    const main = document.createElement("div");
    main.className = "segment-lifecycle-split-main";
    main.appendChild(mainCard);

    const branchList = document.createElement("div");
    branchList.className = "segment-lifecycle-branches";
    branches.filter(Boolean).forEach((branch) => branchList.appendChild(branch));

    split.append(main, branchList);
    return split;
  }

  function lifecycleBranch(label, detail, card) {
    const branch = document.createElement("div");
    branch.className = "segment-lifecycle-branch";
    branch.append(lifecycleEdge(label, detail, { branch: true }), card);
    return branch;
  }

  function lifecycleEdge(label, detail = "", options = {}) {
    const edge = document.createElement("div");
    edge.className = "segment-lifecycle-edge";
    if (options.branch) edge.classList.add("is-branch");

    const body = document.createElement("span");
    body.className = "segment-lifecycle-edge-label";
    const strong = document.createElement("strong");
    strong.textContent = label;
    body.appendChild(strong);

    if (detail != null && detail !== "") {
      const small = document.createElement("small");
      small.textContent = String(detail);
      body.appendChild(small);
    }

    edge.appendChild(body);
    return edge;
  }

  function lifecycleGatewayClassText(snapshot, className) {
    if (!snapshot || snapshot.status === "disabled") return "debug disabled";
    if (snapshot.status === "not_loaded") return "not loaded";
    const rows = Array.isArray(snapshot.classes) ? snapshot.classes : [];
    const row = rows.find((item) => item && (item.class === className || item.className === className));
    if (!row) return "-";
    return `${formatCount(row.active)} active · ${formatCount(row.queued)} queued · held ${formatMsPerSecond(row.heldMsPerSecond)}`;
  }

  function lifecycleRawFileOpsText(snapshot) {
    if (!snapshot || snapshot.status === "disabled") return "debug disabled";
    if (snapshot.status === "not_loaded") return "not loaded";
    const totals = snapshot.totals || {};
    return `${formatOpsRate(totals.callsPerSecond)} · ${formatMsPerSecond(totals.wallMsPerSecond)}`;
  }

  function lifecycleArchiveIndexBrief(archive) {
    if (!archive || typeof archive !== "object") return "-";
    return [
      lifecycleCountedMs("load", archive.hourIndexLoadMs, archive.hourIndexLoadCount),
      lifecycleCountedMs("update", archive.hourIndexUpdateMs, archive.hourIndexUpdateCount),
      lifecycleCountedMs("flush", archive.catalogFlushMs, archive.catalogFlushCount)
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleCountedMs(label, ms, count) {
    if (ms == null && count == null) return null;
    return `${label} ${formatMs(ms)} / ${formatCount(count)}`;
  }

  function lifecycleHidxWriteBrief(stats) {
    if (!stats) return "-";
    if (stats.status) return stats.status;
    const native = stats.native || {};
    return [
      lifecycleOpBrief("native", native.commit),
      lifecycleOpBrief("append", stats.appendCommit || stats.append),
      lifecycleOpBrief("native header", native.headerPatch),
      lifecycleOpBrief("header", stats.headerPatch),
      lifecycleOpBrief("rewrite", stats.rewrite)
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleHidxReadBrief(stats) {
    if (!stats) return "-";
    if (stats.status) return stats.status;
    return [
      lifecycleOpBrief("summary", stats.loadSummaryHeader),
      lifecycleOpBrief("replay", stats.replay),
      stats.corruptTailRecoveries != null ? `recover ${formatCount(stats.corruptTailRecoveries)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleCidxPatchBrief(stats) {
    if (!stats) return "-";
    if (stats.status) return stats.status;
    const phases = stats.patchPhases || {};
    return [
      lifecycleOpBrief("batch", stats.patch),
      lifecyclePhaseBrief("prepare", phases.prepare),
      lifecyclePhaseBrief("batch wall", phases.pwrite)
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleCidxReadBrief(stats) {
    if (!stats) return "-";
    if (stats.status) return stats.status;
    const phases = stats.patchPhases || {};
    return [
      lifecycleOpBrief("load", stats.load),
      lifecyclePhaseBrief("read", phases.readHeader),
      lifecyclePhaseBrief("decode", phases.decodeTable),
      stats.fallbackRewriteCount != null ? `fallback ${formatCount(stats.fallbackRewriteCount)}` : null,
      stats.corruptCount != null ? `corrupt ${formatCount(stats.corruptCount)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleOpBrief(label, op) {
    if (!op) return null;
    const count = numberOrNull(op.count) || 0;
    const bytes = numberOrNull(op.bytes) || 0;
    if (count === 0 && bytes === 0) return `${label} 0`;
    return [
      `${label} ${formatCount(count)}`,
      op.avgMs != null ? `avg ${formatMs(op.avgMs)}` : null,
      op.maxMs != null ? `max ${formatMs(op.maxMs)}` : null,
      bytes > 0 ? formatBytes(bytes) : null
    ].filter(Boolean).join(" ");
  }

  function lifecyclePhaseBrief(label, op) {
    if (!op) return null;
    const count = numberOrNull(op.count) || 0;
    if (count === 0) return null;
    return [
      `${label} ${formatCount(count)}`,
      op.avgMs != null ? `avg ${formatMs(op.avgMs)}` : null,
      op.maxMs != null ? `max ${formatMs(op.maxMs)}` : null
    ].filter(Boolean).join(" ");
  }

  function lifecycleCameraMaterializerQueueBrief(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      `${formatCount(queue.pending)} pending`,
      `${formatCount(queue.pendingCameras)} cameras`,
      queue.pendingUpserts != null ? `${formatCount(queue.pendingUpserts)} upserts` : null,
      queue.pendingDeletes != null ? `${formatCount(queue.pendingDeletes)} deletes` : null,
      queue.oldestPendingAgeMs != null ? `oldest ${formatMs(queue.oldestPendingAgeMs)}` : null,
      queue.lastLagMs != null ? `lag ${formatMs(queue.lastLagMs)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleMaterializerWorkersBrief(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      queue.activeWorkers != null && queue.maxWorkers != null
        ? `${formatCount(queue.activeWorkers)} / ${formatCount(queue.maxWorkers)}`
        : null,
      queue.lastWorkerCount != null && queue.lastWorkerLimit != null
        ? `last ${formatCount(queue.lastWorkerCount)} / ${formatCount(queue.lastWorkerLimit)}`
        : null,
      queue.lastWorkerPerVolumeLimit != null
        ? `per volume ${formatCount(queue.lastWorkerPerVolumeLimit)}`
        : null,
      queue.lastSliceSize != null && queue.maxCamerasPerSlice != null
        ? `slice ${formatCount(queue.lastSliceSize)} / ${formatCount(queue.maxCamerasPerSlice)}`
        : null,
      queue.lastSliceRemaining != null ? `remaining ${formatCount(queue.lastSliceRemaining)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleMaterializerFlushBrief(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      `${formatCount(queue.flushes)} flushes`,
      queue.lastFlushMs != null ? `last ${formatMs(queue.lastFlushMs)}` : null,
      queue.cameraIndexApplyP95Ms != null ? `p95 ${formatMs(queue.cameraIndexApplyP95Ms)}` : null,
      queue.maxFlushMs != null ? `max ${formatMs(queue.maxFlushMs)}` : null,
      queue.sliceDelayMs != null ? `delay ${formatMs(queue.sliceDelayMs)}` : null,
      `${formatCount(queue.failures)} failures`
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleCameraMaterializerPhaseBrief(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      materializerPhaseText("load", queue.cameraIndexLoadMs, queue.cameraIndexLoadMaxMs),
      materializerPhaseText("encode", queue.cameraIndexEncodeMs, queue.cameraIndexEncodeMaxMs),
      materializerPhaseText("write", queue.cameraIndexWriteMs, queue.cameraIndexWriteMaxMs),
      materializerPhaseText("cache", queue.cameraIndexCacheMs, queue.cameraIndexCacheMaxMs)
    ].filter(Boolean).join(" · ") || "-";
  }

  function retentionCidxIntentFlusherText(flusher) {
    if (!flusher || typeof flusher !== "object") return "-";
    const avgFlushMs = cidxIntentFlusherAvgMs(flusher);
    return [
      flusher.running === false ? "not running" : "running",
      flusher.activeFlushes != null
        ? `active ${formatCount(flusher.activeFlushes)} / ${formatCount(flusher.maxActiveFlushes)}`
        : null,
      `${formatCount(flusher.flushes)} flushes`,
      flusher.lastBatchSize != null
        ? `batch ${formatCount(flusher.lastBatchSize)} / ${formatCount(flusher.maxBatchSize)}`
        : null,
      flusher.requests != null ? `requests ${formatCount(flusher.requests)}` : null,
      flusher.receivedIntents != null ? `received ${formatCount(flusher.receivedIntents)}` : null,
      flusher.replacedIntents != null ? `replaced ${formatCount(flusher.replacedIntents)}` : null,
      flusher.writtenPatches != null ? `written ${formatCount(flusher.writtenPatches)}` : null,
      avgFlushMs != null ? `avg ${formatMs(avgFlushMs)}` : null,
      flusher.lastFlushMs != null ? `last ${formatMs(flusher.lastFlushMs)}` : null,
      flusher.maxFlushMs != null ? `max ${formatMs(flusher.maxFlushMs)}` : null,
      flusher.errors != null ? `${formatCount(flusher.errors)} errors` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function cidxIntentFlusherAvgMs(flusher) {
    const total = numberOrNull(flusher && flusher.flushMsTotal);
    const count = numberOrNull(flusher && flusher.flushes);
    if (total == null || count == null || count <= 0) return null;
    return total / count;
  }

  function lifecycleCacheBrief(cache) {
    if (!cache || typeof cache !== "object") return "-";
    if (cache.status) return cache.status;
    const hits = numberOrNull(cache.hits);
    const misses = numberOrNull(cache.misses);
    return [
      cache.memoryBytes != null ? formatBytes(cache.memoryBytes) : null,
      lifecycleCacheEntries(cache),
      lifecycleCacheHitRate(cache),
      hits != null ? `${formatCount(hits)} hits` : null,
      misses != null ? `${formatCount(misses)} misses` : null,
      cache.expired != null ? `${formatCount(cache.expired)} expired` : null
    ].filter((part) => part && part !== "-").join(" · ") || "-";
  }

  function lifecyclePendingCameraIndexBrief(cache, queue) {
    return [
      lifecycleCacheBrief(cache),
      queue && queue.pending != null ? `${formatCount(queue.pending)} pending` : null,
      queue && queue.pendingCameras != null ? `${formatCount(queue.pendingCameras)} cameras` : null,
      queue && queue.oldestPendingAgeMs != null ? `oldest ${formatMs(queue.oldestPendingAgeMs)}` : null
    ].filter((part) => part && part !== "-").join(" · ") || "-";
  }

  function lifecycleRecordingStatusBrief(cache) {
    if (!cache) return "-";
    if (cache.running === false) return "not running";
    return [
      `${formatCount(cache.cacheEntries)} cached`,
      `${formatCount(cache.watchedCameras)} watched`,
      `${formatCount(cache.pending)} pending`,
      `${formatCount(cache.hits)} hits`,
      `${formatCount(cache.misses)} misses`,
      `${formatCount(cache.failures)} failures`
    ].filter(Boolean).join(" · ") || "-";
  }

  function lifecycleValue(value, suffix) {
    const count = formatCount(value);
    return count === "-" || !suffix ? count : `${count} ${suffix}`;
  }

  function lifecycleCacheEntries(cache) {
    if (!cache || typeof cache !== "object") return "-";
    return lifecycleValue(cache.entries ?? cache.size ?? cache.count ?? cache.pending, "entries");
  }

  function lifecycleCacheHitRate(cache) {
    if (!cache || typeof cache !== "object") return "-";
    if (cache.hitRate != null) return formatPercent(cache.hitRate);
    if (cache.hitRatePercent != null) return formatPercent(cache.hitRatePercent);
    const hits = numberOrZero(cache.hits);
    const misses = numberOrZero(cache.misses);
    const total = hits + misses;
    return total > 0 ? formatPercent((hits / total) * 100) : "-";
  }

  function lifecycleCursorText(archive) {
    if (!archive || typeof archive !== "object") return "-";
    const from = archive.cursorFrom ?? archive.cursorStart ?? archive.cursor;
    const to = archive.cursorTo ?? archive.cursorEnd;
    const total = archive.cameraCount ?? archive.totalCameras;
    if (from == null && to == null && total == null) return "-";
    return `${formatCount(from)} -> ${formatCount(to)} / ${formatCount(total)}`;
  }

  function lifecycleDeleteHeadText(deleteQueue) {
    const breakdown = deleteQueue && deleteQueue.volumeBreakdown;
    if (!Array.isArray(breakdown) || breakdown.length === 0) return "-";
    const row = breakdown.find((item) => numberOrZero(item.queuedFiles) + numberOrZero(item.queuedDirs) > 0) || breakdown[0];
    return `${row.volumeId || "-"} · ${row.headType || row.blockedReason || "-"}`;
  }

  function renderHistory(data) {
    const samples = Array.isArray(data.samples) ? data.samples : [];
    const latest = data.latest || samples[samples.length - 1] || {};
    const latestDiskFlow = latestHistorySampleWithDiskFlow(samples, latest);
    const latestDisks = mergeStorageVolumeDisks(historyDisksFromSample(latest), state.storage || {});
    const diskSeries = historyDiskSeries(samples, latestDisks);
    const maxDiskPercent = maxUsedPercent(latestDisks);
    const cpuLayers = historyCpuLayers();
    const cpuOverlays = historyCpuOverlays();

    setText(
      els.historyUpdatedAt,
      latest.collectedAt
        ? tr("updatedAtValue", "Обновлено {value}", { value: formatDateTime(latest.collectedAt) })
        : tr("historyEmpty", "Истории пока нет")
    );
    const cpuView = historyCpuBreakdown(latest);

    setText(els.historyRxCurrent, formatBitsPerSecond(latest.rxBitsPerSecond));
    setText(els.historyTxCurrent, formatBitsPerSecond(latest.txBitsPerSecond));
    setText(els.historyCpuCurrent, formatPercent(cpuView.total));
    setText(els.historyServiceCpuCurrent, formatPercent(cpuView.service));
    setText(els.historyIngestCpuCurrent, formatPercent(cpuView.ingest));
    setText(els.historyOnvifCpuCurrent, formatPercent(cpuView.onvif));
    setText(els.historyMemoryCurrent, formatPercent(latest.memoryPercent));
    setText(els.historyDvrMemoryCurrent, formatBytes(historyDvrMemoryBytes(latest)));
    setText(els.historyIngestMemoryCurrent, formatBytes(historyIngestMemoryBytes(latest)));
    setText(els.historyOnvifMemoryCurrent, formatBytes(historyOnvifMemoryBytes(latest)));
    setText(els.historyBeamCurrent, formatBytes(historyBeamRssBytes(latest)));
    setText(els.historyBeamRuntimeCurrent, formatBytes(historyBeamRuntimeBytes(latest)));
    setText(els.historyBeamSchedulerDirtyIoCurrent, formatPercent(latest.beamSchedulerDirtyIoSumPercent));
    setText(els.historyBeamSchedulerDirtyIoMaxCurrent, formatPercent(latest.beamSchedulerDirtyIoMaxPercent));
    setText(els.historyBeamSchedulerDirtyCpuCurrent, formatPercent(latest.beamSchedulerDirtyCpuSumPercent));
    setText(els.historyBeamSchedulerNormalCurrent, formatPercent(latest.beamSchedulerNormalSumPercent));
    setText(els.historyDiskCurrent, formatPercent(maxDiskPercent));
    setText(els.historyDiskWriteCurrent, formatRate(diskFlowArchiveWriteRate(latestDiskFlow)));
    setText(els.historyDiskDeleteCurrent, formatRate(diskFlowPhysicalDeleteRate(latestDiskFlow)));
    setText(els.historyRetentionLogicalCurrent, formatRate(diskFlowLogicalDeleteRate(latestDiskFlow)));
    setText(els.historyDiskIoArchiveWriteCurrent, formatRate(diskIoArchiveWriteRate(latest)));
    setText(els.historyDiskIoPhysicalDeleteCurrent, formatRate(diskIoPhysicalDeleteRate(latest)));
    setText(els.historyDiskIoAccountedDeleteCurrent, formatRate(diskIoAccountedDeleteRate(latest)));
    setText(els.historyDiskIoIndexOpsCurrent, formatOpsRate(historyDiskIoIndexOpsRate(latest)));
    setText(els.historyDiskIoDeleteFilesOpsCurrent, formatOpsRate(latest.diskIoDeleteFilesPerSecond));
    setText(els.historyDiskIoDeleteDirsOpsCurrent, formatOpsRate(latest.diskIoDeleteDirsPerSecond));
    setText(els.historyDiskIoIndexRunCurrent, formatMsPerSecond(historyDiskIoIndexRunMsRate(latest)));
    setText(els.historyDiskIoIndexAvgCurrent, formatMs(historyDiskIoIndexAvgRunMs(latest)));
    setText(els.historyKernelIoDirtyCurrent, formatBytes(latest.kernelIoDirtyBytes));
    setText(els.historyKernelIoWritebackCurrent, formatBytes(latest.kernelIoWritebackBytes));
    setText(els.historyKernelIoAwaitCurrent, formatMs(latest.kernelIoMaxWriteAwaitMs));
    setText(
      els.historyHourIndexHidxAppendCurrent,
      formatOpsRate(
        latest.hourIndexHidxNativeCommitOpsPerSecond ??
          latest.hourIndexHidxAppendCommitOpsPerSecond ??
          latest.hourIndexHidxAppendOpsPerSecond
      )
    );
    setText(
      els.historyHourIndexHidxPatchCurrent,
      formatOpsRate(latest.hourIndexHidxNativeHeaderPatchOpsPerSecond ?? latest.hourIndexHidxHeaderPatchOpsPerSecond)
    );
    setText(els.historyHourIndexHidxRewriteCurrent, formatOpsRate(latest.hourIndexHidxRewriteOpsPerSecond));
    setText(
      els.historyCameraIndexCidxPatchCurrent,
      formatOpsRate(
        latest.cameraIndexCidxNativeWrittenPatchesPerSecond ??
          latest.cameraIndexCidxPatchOpsPerSecond
      )
    );
    setText(els.historyCameraIndexCidxRewriteCurrent, formatOpsRate(latest.cameraIndexCidxRewriteOpsPerSecond));
    setText(els.historyCameraIndexCidxLoadCurrent, formatOpsRate(latest.cameraIndexCidxLoadOpsPerSecond));
    setText(els.historyDiskIoActiveCurrent, formatCount(latest.diskIoActive));
    setText(els.historyDiskIoQueuedCurrent, formatCount(latest.diskIoQueued));
    setText(els.historyDeleteQueuePendingCurrent, formatCount(latest.deleteQueuePendingTasks));
    setText(els.historyDeleteQueueActiveCurrent, formatCount(latest.deleteQueueActiveTasks));
    setText(els.historyDeleteQueueWorkersCurrent, formatCount(latest.deleteQueueActiveWorkers));
    setText(els.historyWriteQueueTargetWaitCurrent, formatMs(latest.writeQueueTargetAvgWaitMs));
    setText(els.historyWriteQueueTargetMailboxCurrent, formatCount(latest.writeQueueTargetMailboxPending));
    setText(els.historyWriteQueueCommitPendingCurrent, formatCount(latest.writeQueueCommitPending));
    setText(els.historyCatalogFlushWriteCurrent, formatMsPerSecond(latest.writeQueueCatalogFlushWriteMsPerSecond));
    setText(els.historyCatalogFlushCameraCurrent, formatMsPerSecond(latest.writeQueueCatalogCameraIndexMsPerSecond));
    setText(els.historyCatalogFlushVolumeCurrent, formatMsPerSecond(latest.writeQueueCatalogVolumeIndexMsPerSecond));
    setText(els.historyCatalogFlushPendingCurrent, formatCount(latest.writeQueueCatalogPending));
    setText(els.historyCatalogFlushQueuedCurrent, formatCount(latest.writeQueueCatalogQueuedPending));
    setText(els.historyCatalogFlushActiveCurrent, formatCount(latest.writeQueueCatalogActiveFlushPending));
    setText(els.historyCatalogFlushNativeCidxCurrent, formatCount(latest.cameraIndexCidxNativePendingGroups));
    setText(els.historyIndexMaterializationTotalCurrent, formatMaterializationLag(latest.indexMaterializationLagTotalMs));
    setText(els.historyIndexMaterializationHourCurrent, formatMaterializationLag(latest.indexMaterializationLagHourMs));
    setText(els.historyIndexMaterializationCameraCurrent, formatMaterializationLag(latest.indexMaterializationLagCameraMs));
    setText(els.historyIndexMaterializationVolumeCurrent, formatMaterializationLag(latest.indexMaterializationLagVolumeMs));
    setText(els.historyIngestPipelineProcessCurrent, formatMsPerSecond(latest.ingestAvgPacketProcessMsPerSecond));
    setText(els.historyIngestPipelineWriteCurrent, formatMsPerSecond(latest.ingestAvgWritePacketMsPerSecond));
    setText(els.historyIngestPipelineBrokerCurrent, formatMsPerSecond(latest.ingestAvgArchiveTargetWaitMsPerSecond));
    setText(els.historyIngestDirectMuxCurrent, formatMsPerSecond(latest.ingestAvgDirectMuxSingleStreamMsPerSecond));
    setText(els.historyIngestDirectWriteCurrent, formatMsPerSecond(latest.ingestAvgDirectOutputWriteMsPerSecond));
    setText(els.historyIngestDirectPatchCurrent, formatMsPerSecond(latest.ingestAvgDirectMp4PatchMsPerSecond));
    setText(els.historyStorageTotalCurrent, formatBytes(latest.storageTotalBytes));
    setText(els.historyStorageUsedCurrent, formatBytes(historyStorageUsedBytes(latest)));
    setText(els.historyStorageMaxUsedCurrent, formatPercent(latest.storageMaxVolumeUsedPercent));
    setText(els.historyStreamConfigOnCurrent, formatCount(latest.streamConfigOn));
    setText(els.historyStreamRuntimeOnCurrent, formatCount(latest.streamRuntimeOn));
    setText(els.historyStreamArchiveWritingCurrent, formatCount(latest.streamArchiveWriting));
    setMeter(els.historyCpuMeter, cpuView.total);
    setMeter(els.historyMemoryMeter, latest.memoryPercent);
    setMeter(els.historyDiskMeter, maxDiskPercent);
    setText(
      els.historyCpuNote,
      `${tr("service", "Сервис")} ${formatPercent(cpuView.service)} · Ingest ${formatPercent(cpuView.ingest)} · ONVIF ${formatPercent(cpuView.onvif)} · BEAM other ${formatPercent(cpuView.beamOther)} · nginx ${formatPercent(cpuView.nginx)} · ${tr("hostOtherCpu", "Остальной CPU")} ${formatPercent(cpuView.hostOther)}`
    );
    setText(
      els.historyMemoryNote,
      historyMemoryNote(latest)
    );
    setText(els.historyBeamNote, historyBeamNote(latest));
    setText(els.historyBeamSchedulerNote, historyBeamSchedulerNote(latest));
    renderDiskLegend(els.historyDiskLegend, diskSeries);
    renderDiskDetails(els.historyDiskNote, latestDisks, diskSeries);
    setText(els.historyDiskFlowNote, historyDiskFlowNote(latestDiskFlow));
    setText(els.historyDiskIoThroughputNote, historyDiskIoThroughputNote(latest));
    setText(els.historyDiskIoOpsNote, historyDiskIoOpsNote(latest));
    setText(els.historyDiskIoIndexRunNote, historyDiskIoIndexRunNote(latest));
    setText(els.historyKernelIoNote, historyKernelIoNote(latest));
    setText(els.historyHourIndexHidxNote, historyIndexFormatNote(latest, historyHourIndexHidxSeries()));
    setText(els.historyCameraIndexCidxNote, historyIndexFormatNote(latest, historyCameraIndexCidxSeries()));
    setText(els.historyDiskIoPressureNote, historyDiskIoPressureNote(latest));
    setText(els.historyDeleteQueueNote, historyDeleteQueueNote(latest));
    setText(els.historyWriteQueueNote, historyWriteQueueNote(latest));
    setText(els.historyCatalogFlushNote, historyCatalogFlushNote(latest));
    setText(els.historyCatalogFlushQueueNote, historyCatalogFlushQueueNote(latest));
    setText(els.historyIndexMaterializationLagNote, historyIndexMaterializationLagNote(latest));
    setText(els.historyIngestPipelineNote, historyIngestPipelineNote(latest));
    setText(els.historyIngestDirectNote, historyIngestDirectNote(latest));
    setText(els.historyStoragePressureNote, historyStoragePressureNote(latest));
    setText(els.historyStreamCountNote, historyStreamCountNote(latest));

    drawTimeChart(els.networkHistoryChart, samples, {
      unit: "Mbps",
      series: [
        { key: "rxBitsPerSecond", label: `↓ ${tr("inbound", "Входящий")}`, color: "#5b84ff", scale: bitsToMbps, format: formatBitsPerSecond },
        { key: "txBitsPerSecond", label: `↑ ${tr("outbound", "Исходящий")}`, color: "#2aa876", scale: bitsToMbps, format: formatBitsPerSecond }
      ]
    });
    drawTimeChart(els.cpuHistoryChart, samples, {
      unit: "%",
      maxY: 100,
      stackedArea: true,
      series: cpuLayers,
      overlays: cpuOverlays
    });
    drawTimeChart(els.memoryHistoryChart, samples, {
      unit: "%",
      maxY: 100,
      stackedArea: true,
      series: historyMemoryLayers(),
      overlays: historyMemoryOverlays()
    });
    drawTimeChart(els.beamHistoryChart, samples, {
      unit: "MB",
      series: [
        { label: "BEAM runtime", color: "#7c5cff", value: historyBeamRuntimeBytes, scale: bytesToMb, format: formatBytes },
        { label: "BEAM RSS / native", color: "#b96500", value: historyBeamRssBytes, scale: bytesToMb, format: formatBytes }
      ]
    });
    drawTimeChart(els.beamSchedulerHistoryChart, samples, {
      unit: "%",
      series: historyBeamSchedulerSeries()
    });
    drawTimeChart(els.diskHistoryChart, samples, {
      unit: "%",
      maxY: 100,
      series: diskSeries
    });
    drawTimeChart(els.diskFlowHistoryChart, samples, {
      unit: "MB/s",
      series: [
        { value: diskFlowArchiveWriteRate, label: tr("archiveWrite", "Архив запись"), color: "#5b84ff", scale: bytesToMb, format: formatRate },
        { key: "storagePreviewTimelapseWriteBytesPerSecond", label: tr("previewTimelapseWrite", "Preview/timelapse"), color: "#8b949e", scale: bytesToMb, format: formatRate },
        { value: diskFlowPhysicalDeleteRate, label: tr("physicalDelete", "Физически удалено"), color: "#e06b2f", scale: bytesToMb, format: formatRate },
        { value: diskFlowLogicalDeleteRate, label: tr("logicalDeleteQueued", "Поставлено на удаление"), color: "#d6534a", scale: bytesToMb, format: formatRate, dash: [6, 4] }
      ]
    });
    drawTimeChart(els.diskIoThroughputHistoryChart, samples, {
      unit: "MB/s",
      series: historyDiskIoThroughputSeries()
    });
    drawTimeChart(els.diskIoOpsHistoryChart, samples, {
      unit: "ops/s",
      series: historyDiskIoOpsSeries()
    });
    drawTimeChart(els.diskIoIndexRunHistoryChart, samples, {
      unit: "ms/s",
      series: historyDiskIoIndexRunSeries()
    });
    drawTimeChart(els.kernelIoHistoryChart, samples, {
      unit: "MB / ms",
      series: historyKernelIoSeries(),
      tooltipSeries: historyKernelIoTooltipSeries(),
      tooltipSort: "desc"
    });
    drawTimeChart(els.hourIndexHidxHistoryChart, samples, {
      unit: "ops/s",
      series: historyHourIndexHidxSeries()
    });
    drawTimeChart(els.cameraIndexCidxHistoryChart, samples, {
      unit: "ops/s",
      series: historyCameraIndexCidxSeries()
    });
    drawTimeChart(els.diskIoPressureHistoryChart, samples, {
      unit: "tasks",
      series: historyDiskIoPressureSeries()
    });
    drawTimeChart(els.retentionBacklogHistoryChart, samples, {
      unit: tr("tasksUnit", "заданий"),
      series: [
        { key: "deleteQueuePendingTasks", label: "Pending", color: "#b96500", format: formatCount },
        { key: "deleteQueueQueuedTasks", label: "Queued", color: "#5b84ff", format: formatCount },
        { key: "deleteQueueActiveTasks", label: "Active tasks", color: "#2aa876", format: formatCount },
        { key: "deleteQueueActiveWorkers", label: "Workers", color: "#7c5cff", format: formatCount },
        { key: "deleteQueueFailuresPerSecond", label: "Failures/s", color: "#d6534a", format: formatRate, dash: [5, 4] }
      ]
    });
    drawTimeChart(els.writeQueueHistoryChart, samples, {
      unit: "ms / tasks",
      series: [
        { key: "writeQueueTargetAvgWaitMs", label: "Target wait avg", color: "#b96500", format: formatMs },
        { key: "writeQueueTargetMailboxPending", label: "Target mailbox", color: "#5b84ff", format: formatCount },
        { key: "writeQueueCommitPending", label: "Commit pending", color: "#2aa876", format: formatCount },
        { key: "writeQueueIndexPending", label: "Index pending", color: "#7c5cff", format: formatCount },
        { key: "writeQueueCatalogPending", label: "Catalog pending", color: "#8b949e", format: formatCount },
        { key: "writeQueueTargetTimeoutsPerSecond", label: "Timeouts/s", color: "#d6534a", format: formatNumber, dash: [5, 4] }
      ]
    });
    drawTimeChart(els.catalogFlushHistoryChart, samples, {
      unit: "ms/s",
      series: historyCatalogFlushPressureSeries()
    });
    drawTimeChart(els.catalogFlushQueueHistoryChart, samples, {
      unit: "tasks",
      series: historyCatalogFlushQueueSeries()
    });
    drawTimeChart(els.indexMaterializationLagHistoryChart, samples, {
      unit: "ms",
      stackedArea: true,
      series: historyIndexMaterializationLagSeries(),
      overlays: historyIndexMaterializationLagOverlays()
    });
    drawTimeChart(els.historyIngestPipelineChart, samples, {
      unit: "ms/s avg",
      series: historyIngestPipelineSeries()
    });
    drawTimeChart(els.historyIngestDirectChart, samples, {
      unit: "ms/s avg",
      series: historyIngestDirectSeries(),
      tooltipSeries: historyIngestDirectTooltipSeries(),
      tooltipSort: "desc"
    });
    drawTimeChart(els.storagePressureHistoryChart, samples, {
      unit: "TB / %",
      series: [
        { key: "storageTotalBytes", label: tr("storageTotal", "Всего"), color: "#5b84ff", scale: bytesToTb, format: formatBytes },
        { label: tr("storageOccupied", "Занято"), color: "#2aa876", value: historyStorageUsedBytes, scale: bytesToTb, format: formatBytes },
        { key: "storageMaxVolumeUsedPercent", label: tr("maxVolumeUsed", "Макс. том"), color: "#e06b2f", format: formatPercent },
        { key: "storageVolumesAboveHighWatermark", label: tr("volumesAboveWatermark", "Выше порога"), color: "#b96500", format: formatCount },
        { key: "storageVolumesFull", label: tr("fullVolumes", "Full"), color: "#d6534a", format: formatCount, dash: [5, 4] }
      ]
    });
    drawTimeChart(els.streamCountHistoryChart, samples, {
      unit: tr("streamsUnit", "потоков"),
      series: [
        { key: "streamConfigOn", label: "Config on", color: "#2aa876", format: formatCount },
        { key: "streamConfigOff", label: "Config off", color: "#8b949e", format: formatCount },
        { key: "streamRuntimeOn", label: "Runtime on", color: "#5b84ff", format: formatCount },
        { key: "streamRuntimeOff", label: "Runtime off", color: "#7c5cff", format: formatCount },
        { key: "streamRuntimeStopping", label: "Runtime stopping", color: "#d98a2b", format: formatCount },
        { key: "streamArchiveWriting", label: tr("writingArchive", "Пишут архив"), color: "#b96500", format: formatCount },
        { key: "streamArchiveNotWriting", label: tr("notWritingArchive", "Не пишут архив"), color: "#d6534a", format: formatCount }
      ]
    });

    syncFullscreenChart();
    renderBeamBreakdownNote();
    const debugSnapshot = activeDebugSnapshot();
    if (debugSnapshot && retentionWalDebugEnabled(debugSnapshot)) {
      if (state.retentionDiagnosticsAutoRefresh.keys.size === 0) {
        renderRetentionDiagnostics(debugSnapshot, latest, state.previousDebugSnapshot);
      }
      renderTimelapseWorkflow(debugSnapshot);
    }
  }

  function renderRetentionDiagnostics(snapshot, latestHistory = null, previousSnapshot = null, options = {}) {
    if (!retentionWalDebugEnabled(snapshot)) return;
    if (!els.retentionDiagnosticsGrid && !els.retentionDiagnosticsVerdict) return;

    if (!snapshot) {
      setRetentionDiagnosticsVerdict("status unavailable", "is-warn");
      setText(
        els.retentionDiagnosticsSummary,
        state.latestStatusError || tr("systemStatusUnavailable", "Системный status snapshot недоступен")
      );
      if (els.retentionDiagnosticsGrid) els.retentionDiagnosticsGrid.replaceChildren();
      return;
    }

    const retention = snapshot.retention || {};
    const deleteQueue = retention.deleteQueue || {};
    const indexQueue = retention.indexMutationQueue || {};
    const cameraMaterializer = retention.cameraIndexMaterializer || {};
    const volumeMaterializer = retention.volumeIndexMaterializer || {};
    const recordingStatusCache = retention.recordingStatusCache || {};
    const timelapseSegmentsCache = retention.timelapseSegmentsCache || {};
    const motionTimelineCache = retention.motionTimelineCache || {};
    const timelineDirectCache = retention.timelineDirectCache || {};
    const hourIndexHidx = snapshot.hourIndexHidx || {};
    const previousHourIndexHidx = (previousSnapshot && previousSnapshot.hourIndexHidx) || {};
    const cameraIndexCidx = snapshot.cameraIndexCidx || {};
    const previewScheduler = snapshot.previewScheduler || {};
    const catalogCache = retention.catalogCache || {};
    const caches = normalizedCacheStats(
      snapshot,
      retention,
      catalogCache,
      recordingStatusCache,
      timelapseSegmentsCache,
      motionTimelineCache,
      timelineDirectCache
    );
    const previousCaches = normalizedCacheStats(
      previousSnapshot || {},
      (previousSnapshot && previousSnapshot.retention) || {},
      previousSnapshot && previousSnapshot.retention && previousSnapshot.retention.catalogCache,
      previousSnapshot && previousSnapshot.retention && previousSnapshot.retention.recordingStatusCache,
      previousSnapshot && previousSnapshot.retention && previousSnapshot.retention.timelapseSegmentsCache,
      previousSnapshot && previousSnapshot.retention && previousSnapshot.retention.motionTimelineCache,
      previousSnapshot && previousSnapshot.retention && previousSnapshot.retention.timelineDirectCache
    );
    const writeQueue = snapshot.writeQueue || {};
    const partialRefresh = options.onlyKeys && options.onlyKeys.size > 0;
    const verdict = retentionDiagnosticsVerdict(retention, deleteQueue, indexQueue);

    if (!partialRefresh) {
      setRetentionDiagnosticsVerdict(verdict.label, verdict.className);
      setText(els.retentionDiagnosticsSummary, retentionDiagnosticsSummary(retention, deleteQueue, indexQueue, latestHistory));
    }

    if (!els.retentionDiagnosticsGrid) return;
    const cardOptions = { autoRefresh: true };
    const archiveWriteCatalogSection = diagnosticsSection(
      "archive_write_catalog",
      tr("archiveWriteCatalog", "Archive write catalog"),
      [
        ["Handoff", writeQueueCatalogHandoffText(writeQueue)],
        ["Index queue", writeQueueIndexText(writeQueue.indexQueue)],
        ["Backlog", writeQueueCatalogBacklogText(writeQueue.catalogQueue)],
        ["Cameras", writeQueueCatalogCameraBacklogText(writeQueue.catalogQueue)],
        ["Flush state", writeQueueCatalogFlushStateText(writeQueue.catalogQueue)],
        ["Flush timing", writeQueueCatalogFlushText(writeQueue.catalogQueue)],
        ["Flush write", writeQueueCatalogLockText(writeQueue.catalogQueue)],
        ["Materializer handoff", writeQueueCatalogHandoffTotalsText(writeQueue.catalogQueue)],
        ["Native hidx write", hourIndexHidxNativeText(hourIndexHidx && hourIndexHidx.native)],
        [
          "Native hidx queue",
          hourIndexHidxNativeQueueText(
            hourIndexHidx && hourIndexHidx.native && hourIndexHidx.native.intentQueue,
            previousHourIndexHidx &&
              previousHourIndexHidx.native &&
              previousHourIndexHidx.native.intentQueue,
            snapshot,
            previousSnapshot
          )
        ],
        ["HourIndex live cache", writeQueueHourIndexLiveCacheText(writeQueue.catalogQueue)],
        ["Failures", writeQueueFailuresText(writeQueue)]
      ],
      cardOptions
    );
    const plannerTimingSection = diagnosticsSection(
      "planner_timing",
      tr("retentionPlannerTiming", "Planner timing"),
      [
        [tr("status", "Статус"), retentionStatusText(retention)],
        [tr("lastCycle", "Последний цикл"), retentionCycleTimingText(retention)],
        [tr("plannerParts", "Фазы"), retentionPhaseTimingText(retention)],
        [tr("cadence", "Период"), retentionCadenceText(retention)],
        [tr("cameraSlice", "Slice камер"), retentionCameraSliceText(retention.archive || {})],
        [tr("plannerWork", "Работа"), retentionWorkText(retention.archive || {})],
        ["Archive lookup", retentionArchiveLookupText(retention.archive || {})],
        ["Workset cache", retentionWorksetCacheText(retention.archive || {})],
        ["Archive index", retentionArchiveIndexText(retention.archive || {})]
      ],
      cardOptions
    );
    const previewSchedulerSection = diagnosticsSection(
      "preview_scheduler",
      "Preview scheduler",
      [
        ["Status", previewSchedulerStatusText(previewScheduler)],
        ["Config", previewSchedulerConfigText(previewScheduler.config || {})],
        ["Last scan", previewSchedulerLastScanText(previewScheduler.lastScan || {})],
        ["State", previewSchedulerStateText(previewScheduler)],
        ["Totals", previewSchedulerTotalsText(previewScheduler.totals || {})]
      ],
      cardOptions
    );
    const deleteQueueSection = diagnosticsSection(
      "delete_queue",
      tr("deleteQueue", "DeleteQueue"),
      [
        ["Pending", deleteQueuePendingSplitText(deleteQueue)],
        ["Sources", deleteQueueSourceBreakdownText(deleteQueue)],
        ["Queued / active", deleteQueueQueuedActiveSplitText(deleteQueue)],
        ["Dir deletes", `${formatCount(deleteQueue.activeDirDeletes)} / ${formatCount(deleteQueue.maxActiveDirDeletes)}`],
        ["Workers", `${formatCount(deleteQueue.activeDeletes)} / ${formatCount(deleteQueue.maxWorkers)}`],
        ["Actual state", deleteQueueActualStateText(deleteQueue)],
        ["Queue limits", deleteQueueLimitsText(deleteQueue)],
        ["Throughput counters", deleteQueueThroughputText(deleteQueue)],
        ["Retries / failures", `${formatCount(deleteQueue.retries)} / ${formatCount(deleteQueue.failures)}`]
      ],
      cardOptions
    );
    const retentionIndexSection = diagnosticsSection(
      "retention_index",
      tr("retentionIndex", "Retention index"),
      [
        ["Index pending", formatCount(indexQueue.pending)],
        ["Index flush", retentionIndexFlushText(indexQueue)],
        ["Camera materializer", retentionCameraMaterializerText(cameraMaterializer)],
        ["Camera materializer flush", retentionIndexFlushText(cameraMaterializer)],
        ["Camera materializer phases", retentionCameraMaterializerPhaseText(cameraMaterializer)],
        ["CIDX flusher", retentionCidxIntentFlusherText(cameraMaterializer.cidxIntentFlusher || {})],
        ["HourIndex hidx", hourIndexHidxText(hourIndexHidx)],
        ["CameraIndex cidx", cameraIndexCidxText(cameraIndexCidx)],
        ["Volume materializer", retentionVolumeMaterializerText(volumeMaterializer)],
        ["Volume materializer flush", retentionIndexFlushText(volumeMaterializer)],
        ["Volume materializer phases", retentionVolumeMaterializerPhaseText(volumeMaterializer)]
      ],
      cardOptions
    );
    const cachesSection = diagnosticsSection(
      "caches",
      "Caches",
      cacheDiagnosticsRows(caches, previousCaches, snapshot, previousSnapshot),
      cardOptions
    );

    const sectionsByKey = {
      archive_write_catalog: archiveWriteCatalogSection,
      planner_timing: plannerTimingSection,
      preview_scheduler: previewSchedulerSection,
      delete_queue: deleteQueueSection,
      retention_index: retentionIndexSection,
      caches: cachesSection
    };

    if (options.onlyKeys && options.onlyKeys.size > 0 && els.retentionDiagnosticsGrid.childElementCount > 0) {
      let replaced = 0;
      options.onlyKeys.forEach((key) => {
        const nextSection = sectionsByKey[key];
        if (!nextSection) return;
        const current = els.retentionDiagnosticsGrid.querySelector(`[data-diagnostics-section="${key}"]`);
        if (!current) return;
        current.replaceWith(nextSection);
        replaced += 1;
      });
      if (replaced > 0) return;
    }

    els.retentionDiagnosticsGrid.replaceChildren(
      diagnosticsColumn(archiveWriteCatalogSection, plannerTimingSection, previewSchedulerSection, deleteQueueSection),
      diagnosticsColumn(retentionIndexSection),
      diagnosticsColumn(cachesSection)
    );
  }

  function renderDiskIoScheduler(scheduler) {
    const lanes = Array.isArray(scheduler.lanes) ? scheduler.lanes : [];
    const volumes = Array.isArray(scheduler.volumes) ? scheduler.volumes : [];
    const totals = diskIoTotals(lanes);
    const status = scheduler.running === true ? (scheduler.enabled === false ? "disabled" : "enabled") : "not running";
    const archivePressure = scheduler.archiveWritePressure || {};

    if (els.diskIoSummary) {
      renderMetricGrid(els.diskIoSummary, [
        {
          label: "Status",
          value: status,
          detail: `max ${limitText(scheduler.maxActive)} · volume ${limitText(scheduler.maxActivePerVolume)}`
        },
        {
          label: "Active",
          value: formatCount(scheduler.active),
          detail: `queued ${formatCount(scheduler.queued)}`
        },
        {
          label: "Wait",
          value: formatMs(totals.maxWaitMs),
          detail: `last ${formatMs(totals.lastWaitMs)}`
        },
        {
          label: "Gateway wait",
          value: formatMs(totals.maxGatewayWaitMs),
          detail: `last ${formatMs(totals.lastGatewayWaitMs)} · waits ${formatCount(totals.gatewayWaits)}`
        },
        {
          label: "Run",
          value: formatMs(totals.maxRunMs),
          detail: `last ${formatMs(totals.lastRunMs)}`
        },
        {
          label: "Throughput",
          value: formatRate(totals.bytesPerSecond),
          detail: `${formatNumber(totals.filesPerSecond)} files/s · ${formatNumber(totals.dirsPerSecond)} dirs/s`
        },
        {
          label: "Archive pressure",
          value: archivePressure.active ? "active" : "idle",
          detail: `${formatCount(archivePressure.volumes)} volumes · throttled ${formatCount(archivePressure.throttled)} · window ${formatMs(scheduler.rateWindowMs)}`
        },
        {
          label: "Completed",
          value: formatCount(totals.completed),
          detail: `errors ${formatCount(totals.errors)}`
        }
      ]);
    }

    renderDiskIoRows(
      els.diskIoLaneTable,
      lanes,
      [
        (row) => diskIoLaneText(row),
        (row) =>
          `${formatCount(row.active)} / ${formatCount(row.queued)} · throttled ${formatCount(row.archivePressureThrottled)}`,
        (row) => diskIoLimitText(row),
        (row) => `last ${formatMs(row.lastWaitMs)} · max ${formatMs(row.maxWaitMs)}`,
        (row) => diskIoGatewayWaitText(row),
        (row) => `last ${formatMs(row.lastRunMs)} · max ${formatMs(row.maxRunMs)}`,
        (row) => diskIoThroughputText(row),
        (row) => `${formatCount(row.completed)} / ${formatCount(row.errors)}`
      ],
      8
    );

    renderDiskIoRows(
      els.diskIoVolumeTable,
      diskIoTopVolumes(volumes),
      [
        (row) => shortVolumeKey(row.volumeKey),
        (row) =>
          `${formatCount(row.active)} / ${formatCount(row.queued)} · throttled ${formatCount(row.archivePressureThrottled)}`,
        (row) => `last ${formatMs(row.lastWaitMs)} · max ${formatMs(row.maxWaitMs)}`,
        (row) => diskIoGatewayWaitText(row),
        (row) => `last ${formatMs(row.lastRunMs)} · max ${formatMs(row.maxRunMs)}`,
        (row) => diskIoThroughputText(row),
        (row) => `${formatCount(row.completed)} / ${formatCount(row.errors)}`
      ],
      7
    );
  }

  function renderNativeIoGateway(gateway, previous, elapsedSecondsValue) {
    if (!els.nativeIoGatewaySummary && !els.nativeIoGatewayClassTable) return;

    if (!gateway || gateway.status === "not_loaded") {
      if (els.nativeIoGatewaySummary) {
        renderMetricGrid(els.nativeIoGatewaySummary, [
          { label: "Status", value: "not loaded", detail: "click debug snapshot to inspect gateway" }
        ]);
      }
      renderNativeIoGatewayRows(els.nativeIoGatewayClassTable, []);
      renderNativeIoGatewayVolumeRows(els.nativeIoGatewayVolumeTable, []);
      renderNativeIoGatewayPhaseGrid(null, null, 0);
      return;
    }

    if (!gateway || gateway.status === "disabled") {
      if (els.nativeIoGatewaySummary) {
        renderMetricGrid(els.nativeIoGatewaySummary, [
          { label: "Status", value: "debug disabled", detail: "enable debug diagnostics to inspect gateway" }
        ]);
      }
      renderNativeIoGatewayRows(els.nativeIoGatewayClassTable, []);
      renderNativeIoGatewayVolumeRows(els.nativeIoGatewayVolumeTable, []);
      renderNativeIoGatewayPhaseGrid(null, null, 0);
      return;
    }

    if (gateway.status === "unavailable") {
      if (els.nativeIoGatewaySummary) {
        renderMetricGrid(els.nativeIoGatewaySummary, [
          { label: "Status", value: "unavailable", detail: gateway.reason || "native stats are not available" }
        ]);
      }
      renderNativeIoGatewayRows(els.nativeIoGatewayClassTable, []);
      renderNativeIoGatewayVolumeRows(els.nativeIoGatewayVolumeTable, []);
      renderNativeIoGatewayPhaseGrid(null, null, 0);
      return;
    }

    const classes = Array.isArray(gateway.classes) ? gateway.classes : [];
    const volumes = Array.isArray(gateway.volumes) ? gateway.volumes : [];
    const previousClasses = Array.isArray(previous && previous.classes) ? previous.classes : [];
    const previousVolumes = Array.isArray(previous && previous.volumes) ? previous.volumes : [];
    const previousByClass = new Map(previousClasses.map((row) => [row.class, row]));
    const previousByVolume = new Map(previousVolumes.map((row) => [row.volumeId, row]));
    const rows = classes
      .map((row) => nativeIoGatewayClassView(row, previousByClass.get(row.class), elapsedSecondsValue))
      .sort(nativeIoGatewayClassNameCompare);
    const allVolumeRows = volumes
      .map((row) => nativeIoGatewayVolumeView(row, previousByVolume.get(row.volumeId), elapsedSecondsValue))
      .sort((left, right) => nativeIoGatewayVolumeSortValue(right) - nativeIoGatewayVolumeSortValue(left));
    const volumeRows = allVolumeRows.slice(0, 16);
    const totals = nativeIoGatewayTotals(rows);
    const globalMaxActive = nativeIoGatewayBoundedLimit(gateway.globalMaxActive);
    const globalMaxQueued = nativeIoGatewayBoundedLimit(gateway.globalMaxQueued);
    const globalMaxInflightBytes = nativeIoGatewayBoundedLimit(gateway.globalMaxInflightBytes);
    const volumeMaxActive = nativeIoGatewayBoundedLimit(gateway.volumeMaxActive);
    const volumeMaxQueued = nativeIoGatewayBoundedLimit(gateway.volumeMaxQueued);
    const volumeMaxInflightBytes = nativeIoGatewayBoundedLimit(gateway.volumeMaxInflightBytes);
    const capacityMsPerSecond = globalMaxActive == null ? null : globalMaxActive * 1000;
    const active = numberOrNull(gateway.globalActive);
    const queued = numberOrNull(gateway.globalQueued);
    const inflightBytes = numberOrNull(gateway.globalInflightBytes);
    const pressureVolumeKeys = allVolumeRows.filter((row) => numberOrZero(row.active) > 0 || numberOrZero(row.queued) > 0);
    const physicalPressureVolumes = nativeIoGatewayPhysicalVolumeCount(pressureVolumeKeys);
    const freeMsPerSecond =
      capacityMsPerSecond == null || totals.heldMsPerSecond == null
        ? null
        : Math.max(capacityMsPerSecond - totals.heldMsPerSecond, 0);

    if (els.nativeIoGatewaySummary) {
      renderMetricGrid(els.nativeIoGatewaySummary, [
        {
          label: "Status",
          value: gateway.enabled === false ? "disabled" : "enabled",
          detail: `global ${nativeIoGatewayLimitText(gateway.globalMaxActive)} · volume ${nativeIoGatewayLimitText(gateway.volumeMaxActive)}`
        },
        {
          label: "Active slots",
          value: `${formatCount(active)} / ${nativeIoGatewayLimitText(gateway.globalMaxActive)}`,
          detail: `per volume ${nativeIoGatewayLimitText(gateway.volumeMaxActive)}`,
          bar: percent(active, globalMaxActive)
        },
        {
          label: "Queued slots",
          value: `${formatCount(queued)} / ${nativeIoGatewayLimitText(gateway.globalMaxQueued)}`,
          detail: `per volume ${nativeIoGatewayLimitText(gateway.volumeMaxQueued)}`,
          bar: percent(queued, globalMaxQueued)
        },
        {
          label: "Inflight bytes",
          value: formatBytes(inflightBytes),
          detail: `max ${nativeIoGatewayByteLimitText(gateway.globalMaxInflightBytes)} · queued ${formatBytes(gateway.globalQueuedBytes)}`,
          bar: percent(inflightBytes, globalMaxInflightBytes)
        },
        {
          label: "Used time",
          value: formatMsPerSecond(totals.heldMsPerSecond),
          detail: `${formatNumber(totals.releasesPerSecond)} completed/s · cap ${formatMsPerSecond(capacityMsPerSecond)}`,
          bar: percent(totals.heldMsPerSecond, capacityMsPerSecond)
        },
        {
          label: "Free time",
          value: formatMsPerSecond(freeMsPerSecond),
          detail: `${formatPercent(percent(freeMsPerSecond, capacityMsPerSecond))} unused permit capacity`,
          bar: percent(freeMsPerSecond, capacityMsPerSecond)
        },
        {
          label: "Wait pressure",
          value: formatMsPerSecond(totals.waitMsPerSecond),
          detail: `${formatNumber(totals.waitsPerSecond)} waits/s`,
          bar: percent(totals.waitMsPerSecond, capacityMsPerSecond)
        },
        {
          label: "Archive waiters",
          value: formatCount(gateway.globalArchiveWriteWaiters),
          detail: "archive_write blocks lower-priority classes"
        },
        {
          label: "Physical pressure volumes",
          value: formatCount(physicalPressureVolumes),
          detail: `${formatCount(pressureVolumeKeys.length)} active keys · ${formatCount(volumes.length)} observed volume keys`
        }
      ]);
    }

    renderNativeIoGatewayRows(
      els.nativeIoGatewayClassTable,
      rows,
      globalMaxActive,
      globalMaxInflightBytes,
      capacityMsPerSecond
    );
    renderNativeIoGatewayVolumeRows(
      els.nativeIoGatewayVolumeTable,
      volumeRows,
      volumeMaxActive,
      gateway.volumeMaxQueued,
      volumeMaxQueued,
      volumeMaxInflightBytes
    );
    renderNativeIoGatewayPhaseGrid(gateway, previous, elapsedSecondsValue);
  }

  function renderNativeIoGatewayPhaseGrid(gateway, previous, elapsedSecondsValue) {
    if (!els.nativeIoGatewayPhaseGrid) return;
    els.nativeIoGatewayPhaseGrid.innerHTML = "";

    if (!gateway || gateway.status === "not_loaded" || gateway.status === "disabled" || gateway.status === "unavailable") {
      return;
    }

    const classes = Array.isArray(gateway.classes) ? gateway.classes : [];
    const previousClasses = Array.isArray(previous && previous.classes) ? previous.classes : [];
    const previousByClass = new Map(previousClasses.map((row) => [row.class, row]));
    const windowMs = numberOrNull(gateway.phaseWindowMs);
    const bucketCount = numberOrNull(gateway.phaseBucketCount);
    const rows = ["archive_write", "archive_commit"]
      .map((className) => {
        const row = classes.find((item) => item && item.class === className);
        if (!row) return null;
        return nativeIoGatewayPhaseView(row, previousByClass.get(className), windowMs, bucketCount);
      })
      .filter(Boolean);

    if (rows.length === 0) return;

    rows.forEach((row) => els.nativeIoGatewayPhaseGrid.appendChild(nativeIoGatewayPhaseCard(row, elapsedSecondsValue)));
  }

  function nativeIoGatewayPhaseView(row, previous, windowMs, bucketCount) {
    const buckets = Array.isArray(row.phaseBuckets) ? row.phaseBuckets : [];
    const previousByBucket = new Map(
      (Array.isArray(previous && previous.phaseBuckets) ? previous.phaseBuckets : []).map((bucket) => [
        numberOrNull(bucket.bucket),
        bucket
      ])
    );
    const safeWindowMs = windowMs && windowMs > 0 ? windowMs : 0;
    const safeBucketCount = bucketCount && bucketCount > 0 ? bucketCount : buckets.length || 1;
    const bucketWidthMs = safeWindowMs > 0 ? safeWindowMs / safeBucketCount : null;
    const hasPrevious = previousByBucket.size > 0;
    const phaseBuckets = buckets.map((bucket) => {
      const index = numberOrNull(bucket.bucket);
      const previousBucket = previousByBucket.get(index);
      const permits = hasPrevious ? counterDelta(bucket.permits, previousBucket && previousBucket.permits) ?? 0 : 0;
      const waits = hasPrevious ? counterDelta(bucket.waits, previousBucket && previousBucket.waits) ?? 0 : 0;
      const bytes = hasPrevious ? counterDelta(bucket.bytes, previousBucket && previousBucket.bytes) ?? 0 : 0;
      const waitNs = hasPrevious ? counterDelta(bucket.waitNs, previousBucket && previousBucket.waitNs) ?? 0 : 0;
      const heldNs = hasPrevious ? counterDelta(bucket.heldNs, previousBucket && previousBucket.heldNs) ?? 0 : 0;
      const fromMs = bucketWidthMs == null || index == null ? null : index * bucketWidthMs;
      const toMs = fromMs == null ? null : fromMs + bucketWidthMs;

      return {
        index,
        fromMs,
        toMs,
        permits,
        waits,
        bytes,
        waitMs: waitNs / 1_000_000,
        heldMs: heldNs / 1_000_000
      };
    });
    const totals = phaseBuckets.reduce(
      (acc, bucket) => {
        acc.permits += bucket.permits;
        acc.waits += bucket.waits;
        acc.bytes += bucket.bytes;
        acc.waitMs += bucket.waitMs;
        acc.heldMs += bucket.heldMs;
        return acc;
      },
      { permits: 0, waits: 0, bytes: 0, waitMs: 0, heldMs: 0 }
    );

    return {
      className: row.class,
      windowMs: safeWindowMs,
      bucketWidthMs,
      buckets: phaseBuckets,
      totals,
      hasPrevious
    };
  }

  function nativeIoGatewayPhaseCard(row, elapsedSecondsValue) {
    const card = document.createElement("div");
    card.className = "gateway-phase-card";

    const head = document.createElement("div");
    head.className = "gateway-phase-head";
    const title = document.createElement("strong");
    title.textContent = `${row.className} phase`;
    const detail = document.createElement("span");
    const intervalText =
      row.hasPrevious && elapsedSecondsValue > 0 ? `delta ${formatNumber(elapsedSecondsValue)}s` : "need second snapshot";
    detail.textContent = `${formatMs(row.windowMs)} window · ${formatMs(row.bucketWidthMs)} buckets · ${intervalText}`;
    head.append(title, detail);
    card.appendChild(head);

    const maxHeldMs = Math.max(...row.buckets.map((bucket) => bucket.heldMs), 0);
    const maxPermits = Math.max(...row.buckets.map((bucket) => bucket.permits), 0);
    const bars = document.createElement("div");
    bars.className = "gateway-phase-bars";
    row.buckets.forEach((bucket) => {
      const bar = document.createElement("span");
      const heldRatio = maxHeldMs > 0 ? bucket.heldMs / maxHeldMs : 0;
      const permitRatio = maxHeldMs > 0 ? heldRatio : maxPermits > 0 ? bucket.permits / maxPermits : 0;
      bar.style.height = `${Math.max(permitRatio * 100, bucket.permits > 0 ? 3 : 0)}%`;
      bar.title = [
        `${formatMs(bucket.fromMs)}-${formatMs(bucket.toMs)}`,
        `${formatCount(bucket.permits)} permits`,
        `${formatMs(bucket.heldMs)} held`,
        `${formatMs(bucket.waitMs)} wait`,
        formatBytes(bucket.bytes)
      ].join(" · ");
      bars.appendChild(bar);
    });
    card.appendChild(bars);

    const summary = document.createElement("div");
    summary.className = "gateway-phase-summary";
    summary.textContent = [
      `${formatCount(row.totals.permits)} permits`,
      `${formatMs(row.totals.heldMs)} held`,
      `${formatMs(row.totals.waitMs)} wait`,
      formatBytes(row.totals.bytes)
    ].join(" · ");
    card.appendChild(summary);

    return card;
  }

  function nativeIoGatewayClassView(row, previous, elapsedSecondsValue) {
    const waitNsDelta = counterDelta(row.waitNs, previous && previous.waitNs);
    const waitsDelta = counterDelta(row.waits, previous && previous.waits);
    const heldNsDelta = counterDelta(row.heldNs, previous && previous.heldNs);
    const releasesDelta = counterDelta(row.releases, previous && previous.releases);
    const previousBreakdown = new Map(
      (Array.isArray(previous && previous.breakdown) ? previous.breakdown : []).map((breakdownRow) => [
        breakdownRow.lane,
        breakdownRow
      ])
    );
    const waitsPerSecond =
      numberOrNull(row.waitsPerSecond) ?? counterRate(row.waits, previous && previous.waits, elapsedSecondsValue);
    const releasesPerSecond =
      numberOrNull(row.releasesPerSecond) ??
      counterRate(row.releases, previous && previous.releases, elapsedSecondsValue);
    const waitMsPerSecond =
      numberOrNull(row.waitMsPerSecond) ?? nativeIoGatewayCounterNsRateMs(row, previous, "waitNs", elapsedSecondsValue);
    const heldMsPerSecond =
      numberOrNull(row.heldMsPerSecond) ?? nativeIoGatewayCounterNsRateMs(row, previous, "heldNs", elapsedSecondsValue);

    return {
      className: row.class,
      active: numberOrNull(row.active),
      queued: numberOrNull(row.queued),
      inflightBytes: numberOrNull(row.inflightBytes),
      queuedBytes: numberOrNull(row.queuedBytes),
      permitsPerSecond:
        numberOrNull(row.permitsPerSecond) ?? counterRate(row.permits, previous && previous.permits, elapsedSecondsValue),
      releasesPerSecond,
      waitsPerSecond,
      waitMsPerSecond,
      heldMsPerSecond,
      avgWaitMs:
        numberOrNull(row.avgWaitMs) ??
        (waitNsDelta == null || waitsDelta == null || waitsDelta <= 0 ? null : waitNsDelta / waitsDelta / 1_000_000),
      avgHeldMs:
        numberOrNull(row.avgHeldMs) ??
        (heldNsDelta == null || releasesDelta == null || releasesDelta <= 0
          ? null
          : heldNsDelta / releasesDelta / 1_000_000),
      maxWaitMs: nativeIoGatewayNsToMs(row.maxWaitNs),
      maxHeldMs: nativeIoGatewayNsToMs(row.maxHeldNs),
      breakdown: nativeIoGatewayBreakdownRows(row.breakdown, previousBreakdown, elapsedSecondsValue),
      blockRates: nativeIoGatewayBlockRates(row, previous, elapsedSecondsValue)
    };
  }

  function nativeIoGatewayBreakdownRows(rows, previousByLane, elapsedSecondsValue) {
    if (!Array.isArray(rows) || rows.length === 0) return [];

    return rows
      .map((row) => {
        const previous = previousByLane.get(row.lane);
        const runMsDelta = counterDelta(row.runMsTotal, previous && previous.runMsTotal);
        const completedDelta = counterDelta(row.completed, previous && previous.completed);
        const gatewayWaitMsDelta = counterDelta(row.gatewayWaitMsTotal, previous && previous.gatewayWaitMsTotal);
        const gatewayWaitsDelta = counterDelta(row.gatewayWaits, previous && previous.gatewayWaits);

        return {
          lane: row.lane,
          label: row.label || row.lane || "-",
          active: numberOrNull(row.active),
          queued: numberOrNull(row.queued),
          opsPerSecond: numberOrNull(row.opsPerSecond),
          bytesPerSecond: numberOrNull(row.bytesPerSecond),
          filesPerSecond: numberOrNull(row.filesPerSecond),
          dirsPerSecond: numberOrNull(row.dirsPerSecond),
          runMsPerSecond: counterRate(row.runMsTotal, previous && previous.runMsTotal, elapsedSecondsValue),
          completedPerSecond: counterRate(row.completed, previous && previous.completed, elapsedSecondsValue),
          avgRunMs:
            runMsDelta == null || completedDelta == null || completedDelta <= 0
              ? null
              : runMsDelta / completedDelta,
          gatewayWaitMsPerSecond:
            gatewayWaitMsDelta == null || elapsedSecondsValue <= 0 ? null : gatewayWaitMsDelta / elapsedSecondsValue,
          avgGatewayWaitMs:
            gatewayWaitMsDelta == null || gatewayWaitsDelta == null || gatewayWaitsDelta <= 0
              ? null
              : gatewayWaitMsDelta / gatewayWaitsDelta,
          lastRunMs: numberOrNull(row.lastRunMs),
          maxRunMs: numberOrNull(row.maxRunMs),
          lastGatewayWaitMs: numberOrNull(row.lastGatewayWaitMs),
          maxGatewayWaitMs: numberOrNull(row.maxGatewayWaitMs)
        };
      })
      .sort((left, right) => nativeIoGatewayBreakdownSortValue(right) - nativeIoGatewayBreakdownSortValue(left));
  }

  function nativeIoGatewayBreakdownSortValue(row) {
    return (
      numberOrZero(row.runMsPerSecond) * 1000 +
      numberOrZero(row.active) * 100 +
      numberOrZero(row.queued) +
      numberOrZero(row.opsPerSecond)
    );
  }

  function nativeIoGatewayClassNameCompare(left, right) {
    return String(left && left.className || "").localeCompare(String(right && right.className || ""));
  }

  function nativeIoGatewayVolumeView(row, previous, elapsedSecondsValue) {
    const previousClasses = Array.isArray(previous && previous.classes) ? previous.classes : [];
    const previousByClass = new Map(previousClasses.map((classRow) => [classRow.class, classRow]));
    const classes = Array.isArray(row.classes) ? row.classes : [];
    const classRows = classes
      .map((classRow) => nativeIoGatewayClassView(classRow, previousByClass.get(classRow.class), elapsedSecondsValue))
      .sort(nativeIoGatewayClassNameCompare);

    return {
      volumeId: row.volumeId,
      active: numberOrNull(row.active),
      queued: numberOrNull(row.queued),
      inflightBytes: numberOrNull(row.inflightBytes),
      queuedBytes: numberOrNull(row.queuedBytes),
      archiveWriteWaiters: numberOrNull(row.archiveWriteWaiters),
      classes: classRows
    };
  }

  function nativeIoGatewayVolumeSortValue(row) {
    return numberOrZero(row.active) * 1000 + numberOrZero(row.queued) + numberOrZero(row.inflightBytes) / 1_000_000;
  }

  function nativeIoGatewayPhysicalVolumeCount(rows) {
    const ids = new Set();
    rows.forEach((row) => {
      const id = nativeIoGatewayPhysicalVolumeId(row && row.volumeId);
      if (id) ids.add(id);
    });
    return ids.size;
  }

  function nativeIoGatewayPhysicalVolumeId(value) {
    const text = value == null ? "" : String(value);
    if (!text) return null;

    if (text.startsWith("volume:")) {
      const parts = text.split(":");
      return parts[1] || text;
    }

    if (text.startsWith("path:")) {
      const path = text.slice(5);
      const parts = path.split("/").filter(Boolean);
      const dvrIndex = parts.indexOf("dvr");
      if (dvrIndex >= 0 && parts[dvrIndex + 1]) return parts[dvrIndex + 1];

      const hddVolume = parts.find((part) => /^hdd\d+$/i.test(part));
      if (hddVolume) return hddVolume;
    }

    return text;
  }

  function nativeIoGatewayTotals(rows) {
    const waitMsPerSecond = sumNumbers(rows.map((row) => row.waitMsPerSecond));
    const heldMsPerSecond = sumNumbers(rows.map((row) => row.heldMsPerSecond));
    const waitsPerSecond = sumNumbers(rows.map((row) => row.waitsPerSecond));
    const releasesPerSecond = sumNumbers(rows.map((row) => row.releasesPerSecond));

    return {
      waitsPerSecond,
      releasesPerSecond,
      waitMsPerSecond,
      heldMsPerSecond
    };
  }

  function renderNativeIoGatewayRows(tbody, rows, globalMaxActive, globalMaxInflightBytes, capacityMsPerSecond) {
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, 6, tr("noData", "Нет данных"));
      return;
    }

    rows.forEach((row) => {
      const tr = document.createElement("tr");
      appendCell(tr, row.className);
      appendBarCell(
        tr,
        `${formatCount(row.active)} / ${formatCount(row.queued)}`,
        `queued ${formatCount(row.queued)}`,
        percent(row.active, globalMaxActive)
      );
      appendBarCell(
        tr,
        `${formatBytes(row.inflightBytes)} / ${formatBytes(row.queuedBytes)}`,
        "inflight / queued",
        percent(row.inflightBytes, globalMaxInflightBytes)
      );
      appendBarCell(
        tr,
        nativeIoGatewayWaitText(row),
        `max ${formatMs(row.maxWaitMs)}`,
        percent(row.waitMsPerSecond, capacityMsPerSecond)
      );
      appendBarCell(
        tr,
        nativeIoGatewayHeldText(row),
        nativeIoGatewayHeldDetail(row),
        percent(row.heldMsPerSecond, capacityMsPerSecond)
      );
      appendCell(tr, nativeIoGatewayBlockText(row));
      tbody.appendChild(tr);
    });
  }

  function renderNativeIoGatewayVolumeRows(tbody, rows, volumeMaxActive, volumeMaxQueuedRaw, volumeMaxQueued, volumeMaxInflightBytes) {
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, 6, tr("noData", "Нет данных"));
      return;
    }

    rows.forEach((row) => {
      const tr = document.createElement("tr");
      appendCell(tr, row.volumeId || "-");
      appendBarCell(
        tr,
        `${formatCount(row.active)} / ${formatCount(row.queued)}`,
        `queued ${formatCount(row.queued)} / ${nativeIoGatewayLimitText(volumeMaxQueuedRaw)}`,
        percent(row.active, volumeMaxActive)
      );
      appendBarCell(
        tr,
        `${formatBytes(row.inflightBytes)} / ${formatBytes(row.queuedBytes)}`,
        "inflight / queued",
        percent(row.inflightBytes, volumeMaxInflightBytes)
      );
      appendCell(tr, formatCount(row.archiveWriteWaiters));
      appendCell(tr, nativeIoGatewayVolumeClassText(row));
      appendCell(tr, nativeIoGatewayVolumeBlockText(row));
      tbody.appendChild(tr);
    });
  }

  function renderKernelIO(snapshot) {
    if (!els.kernelIoSummary && !els.kernelIoDeviceTable) return;

    if (!snapshot || snapshot.status === "not_loaded") {
      if (els.kernelIoSummary) {
        renderMetricGrid(els.kernelIoSummary, [
          { label: "Status", value: "not loaded", detail: "click debug snapshot to inspect kernel IO" }
        ]);
      }
      renderKernelIORows([]);
      return;
    }

    if (!snapshot || snapshot.status === "disabled") {
      if (els.kernelIoSummary) {
        renderMetricGrid(els.kernelIoSummary, [
          { label: "Status", value: "debug disabled", detail: "enable debug diagnostics to inspect kernel IO" }
        ]);
      }
      renderKernelIORows([]);
      return;
    }

    if (snapshot.status === "unavailable") {
      if (els.kernelIoSummary) {
        renderMetricGrid(els.kernelIoSummary, [
          { label: "Status", value: "unavailable", detail: snapshot.reason || "kernel IO stats are not available" }
        ]);
      }
      renderKernelIORows([]);
      return;
    }

    const totals = snapshot.totals || {};
    const pressure = snapshot.pressure || {};
    const vm = snapshot.vm || {};
    const memory = snapshot.memory || {};
    const rows = Array.isArray(snapshot.devices) ? snapshot.devices : [];
    const pressureSome = pressure.some || {};
    const pressureFull = pressure.full || {};
    const statusText = snapshot.status === "warming" ? "warming" : "ok";
    const elapsedText = snapshot.elapsedMs == null ? "need second sample for rates" : `window ${formatMs(snapshot.elapsedMs)}`;

    if (els.kernelIoSummary) {
      renderMetricGrid(els.kernelIoSummary, [
        {
          label: "Status",
          value: statusText,
          detail: `${formatCount(snapshot.matchedDevices)} matched · ${formatCount(snapshot.observedDevices)} observed · ${elapsedText}`
        },
        {
          label: "Write",
          value: formatRate(totals.writeBytesPerSecond),
          detail: `${formatOpsRate(totals.writesPerSecond)} · max w_await ${formatMs(totals.maxWriteAwaitMs)}`
        },
        {
          label: "Read",
          value: formatRate(totals.readBytesPerSecond),
          detail: `${formatOpsRate(totals.readsPerSecond)} · max r_await ${formatMs(totals.maxReadAwaitMs)}`
        },
        {
          label: "Queue pressure",
          value: `aqu ${formatNumber(totals.maxAquSz)}`,
          detail: `util ${formatPercent(totals.maxUtilPercent)} · pressure volumes ${formatCount(totals.pressureVolumes)}`
        },
        {
          label: "IO PSI",
          value: `some ${formatMsPerSecond(pressureSome.msPerSecond)}`,
          detail: `full ${formatMsPerSecond(pressureFull.msPerSecond)} · avg10 ${formatPercent(pressureSome.avg10)}`
        },
        {
          label: "Dirty/writeback",
          value: `${formatBytes(memory.dirtyBytes)} / ${formatBytes(memory.writebackBytes)}`,
          detail: `nr_dirty ${formatCount(vm.nrDirty)} · nr_writeback ${formatCount(vm.nrWriteback)} · dirtied ${formatNumber(vm.nrDirtiedPerSecond)} pages/s`
        }
      ]);
    }

    renderKernelIORows(rows);
  }

  function renderKernelIORows(rows) {
    const tbody = els.kernelIoDeviceTable;
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, 7, tr("noData", "Нет данных"));
      return;
    }

    rows.slice(0, 24).forEach((row) => {
      const tr = document.createElement("tr");
      appendCell(tr, kernelIoVolumeLabel(row));
      appendCell(tr, kernelIoDeviceLabel(row));
      appendCell(tr, `${formatRate(row.writeBytesPerSecond)} · ${formatOpsRate(row.writesPerSecond)}`);
      appendCell(tr, `${formatRate(row.readBytesPerSecond)} · ${formatOpsRate(row.readsPerSecond)}`);
      appendCell(
        tr,
        `w ${formatMs(row.writeAwaitMs)} · r ${formatMs(row.readAwaitMs)} · all ${formatMs(row.awaitMs)}`
      );
      appendCell(tr, `aqu ${formatNumber(row.aquSz)} · util ${formatPercent(row.utilPercent)}`);
      appendCell(tr, formatCount(row.inFlight));
      tbody.appendChild(tr);
    });
  }

  function kernelIoVolumeLabel(row) {
    return row.volumeId || row.diskRole || row.mount || row.path || "-";
  }

  function kernelIoDeviceLabel(row) {
    const device = row.device || "-";
    const mount = row.mount || row.path || "";
    const filesystem = row.filesystem || "";
    return [device, filesystem, mount].filter(Boolean).join(" · ");
  }

  function renderRawFileIO(snapshot) {
    if (
      !els.rawFileIoSummary &&
      !els.rawFileIoOperationTable &&
      !els.rawFileIoPathTable &&
      !els.rawFileIoSourceTable &&
      !els.rawFileIoErrorTable
    ) return;

    if (!snapshot || snapshot.status === "not_loaded") {
      if (els.rawFileIoSummary) {
        renderMetricGrid(els.rawFileIoSummary, [
          { label: "Status", value: "not loaded", detail: "click debug snapshot to inspect RawFileIO" }
        ]);
      }
      renderRawFileIORows([]);
      renderRawFileIOPathRows([]);
      renderRawFileIOSourceRows([]);
      renderRawFileIOErrorRows([]);
      return;
    }

    if (!snapshot || snapshot.status === "disabled") {
      if (els.rawFileIoSummary) {
        renderMetricGrid(els.rawFileIoSummary, [
          { label: "Status", value: "debug disabled", detail: "enable debug diagnostics to inspect RawFileIO" }
        ]);
      }
      renderRawFileIORows([]);
      renderRawFileIOPathRows([]);
      renderRawFileIOSourceRows([]);
      renderRawFileIOErrorRows([]);
      return;
    }

    if (snapshot.status === "unavailable") {
      if (els.rawFileIoSummary) {
        renderMetricGrid(els.rawFileIoSummary, [
          { label: "Status", value: "unavailable", detail: snapshot.reason || "RawFileIO stats are not available" }
        ]);
      }
      renderRawFileIORows([]);
      renderRawFileIOPathRows([]);
      renderRawFileIOSourceRows([]);
      renderRawFileIOErrorRows([]);
      return;
    }

    const rows = Array.isArray(snapshot.operations)
      ? [...snapshot.operations].sort((left, right) =>
          String(left.operation || "").localeCompare(String(right.operation || ""))
        )
      : [];
    const errorRows = Array.isArray(snapshot.errorBreakdown)
      ? [...snapshot.errorBreakdown].sort((left, right) =>
          (numberOrZero(right.errorsPerSecond) - numberOrZero(left.errorsPerSecond)) ||
          (numberOrZero(right.errors) - numberOrZero(left.errors)) ||
          String(left.operation || "").localeCompare(String(right.operation || "")) ||
          String(left.pathClass || "").localeCompare(String(right.pathClass || "")) ||
          String(left.reason || "").localeCompare(String(right.reason || ""))
        )
      : [];
    const pathRows = Array.isArray(snapshot.pathBreakdown)
      ? [...snapshot.pathBreakdown].sort((left, right) =>
          (numberOrZero(right.wallMsPerSecond) - numberOrZero(left.wallMsPerSecond)) ||
          (numberOrZero(right.callsPerSecond) - numberOrZero(left.callsPerSecond)) ||
          String(left.operation || "").localeCompare(String(right.operation || "")) ||
          String(left.pathClass || "").localeCompare(String(right.pathClass || ""))
        )
      : [];
    const sourceRows = Array.isArray(snapshot.sourceBreakdown)
      ? [...snapshot.sourceBreakdown].sort((left, right) =>
          (numberOrZero(right.wallMsPerSecond) - numberOrZero(left.wallMsPerSecond)) ||
          (numberOrZero(right.callsPerSecond) - numberOrZero(left.callsPerSecond)) ||
          String(left.operation || "").localeCompare(String(right.operation || "")) ||
          String(left.pathClass || "").localeCompare(String(right.pathClass || "")) ||
          String(left.source || "").localeCompare(String(right.source || ""))
        )
      : [];
    const totals = snapshot.totals || {};

    if (els.rawFileIoSummary) {
      renderMetricGrid(els.rawFileIoSummary, [
        {
          label: "Calls",
          value: `${formatNumber(totals.callsPerSecond)} ops/s`,
          detail: `${formatCount(totals.calls)} total`
        },
        {
          label: "Wall time",
          value: formatMsPerSecond(totals.wallMsPerSecond),
          detail: `avg ${formatMs(totals.avgMs)} · max ${formatMs(totals.maxMs)}`
        },
        {
          label: "Bytes",
          value: formatRate(totals.bytesPerSecond),
          detail: `${formatBytes(totals.bytes)} total`
        },
        {
          label: "Items",
          value: `${formatNumber(totals.itemsPerSecond)} items/s`,
          detail: `${formatCount(totals.items)} total`
        },
        {
          label: "Errors",
          value: `${formatNumber(totals.errorsPerSecond)} /s`,
          detail: `${formatCount(totals.errors)} total`
        }
      ]);
    }

    renderRawFileIORows(rows);
    renderRawFileIOPathRows(pathRows);
    renderRawFileIOSourceRows(sourceRows);
    renderRawFileIOErrorRows(errorRows);
  }

  function renderRawFileIORows(rows) {
    const tbody = els.rawFileIoOperationTable;
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, 6, tr("noData", "Нет данных"));
      return;
    }

    rows.forEach((row) => {
      const tr = document.createElement("tr");
      appendCell(tr, row.operation || "-");
      appendCell(tr, `${formatNumber(row.callsPerSecond)} /s · total ${formatCount(row.calls)}`);
      appendCell(
        tr,
        `${formatMsPerSecond(row.wallMsPerSecond)} · avg ${formatMs(row.avgMs)} · max ${formatMs(row.maxMs)}`
      );
      appendCell(tr, `${formatRate(row.bytesPerSecond)} · total ${formatBytes(row.bytes)}`);
      appendCell(tr, `${formatNumber(row.itemsPerSecond)} /s · total ${formatCount(row.items)}`);
      appendCell(tr, `${formatCount(row.ok)} / ${formatCount(row.errors)}`);
      tbody.appendChild(tr);
    });
  }

  function renderRawFileIOPathRows(rows) {
    const tbody = els.rawFileIoPathTable;
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, 7, tr("noData", "Нет данных"));
      return;
    }

    rows.slice(0, 80).forEach((row) => {
      const tr = document.createElement("tr");
      appendCell(tr, row.operation || "-");
      appendCell(tr, row.pathClass || "-");
      appendCell(tr, `${formatNumber(row.callsPerSecond)} /s · total ${formatCount(row.calls)}`);
      appendCell(
        tr,
        `${formatMsPerSecond(row.wallMsPerSecond)} · avg ${formatMs(row.avgMs)} · max ${formatMs(row.maxMs)}`
      );
      appendCell(tr, `${formatRate(row.bytesPerSecond)} · total ${formatBytes(row.bytes)}`);
      appendCell(tr, `${formatNumber(row.itemsPerSecond)} /s · total ${formatCount(row.items)}`);
      appendCell(tr, `${formatCount(row.ok)} / ${formatCount(row.errors)}`);
      tbody.appendChild(tr);
    });
  }

  function renderRawFileIOSourceRows(rows) {
    const tbody = els.rawFileIoSourceTable;
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, 8, tr("noData", "Нет данных"));
      return;
    }

    rows.slice(0, 120).forEach((row) => {
      const tr = document.createElement("tr");
      appendCell(tr, row.operation || "-");
      appendCell(tr, row.pathClass || "-");
      appendCell(tr, row.source || "-");
      appendCell(tr, `${formatNumber(row.callsPerSecond)} /s · total ${formatCount(row.calls)}`);
      appendCell(
        tr,
        `${formatMsPerSecond(row.wallMsPerSecond)} · avg ${formatMs(row.avgMs)} · max ${formatMs(row.maxMs)}`
      );
      appendCell(tr, `${formatRate(row.bytesPerSecond)} · total ${formatBytes(row.bytes)}`);
      appendCell(tr, `${formatNumber(row.itemsPerSecond)} /s · total ${formatCount(row.items)}`);
      appendCell(tr, `${formatCount(row.ok)} / ${formatCount(row.errors)}`);
      tbody.appendChild(tr);
    });
  }

  function renderRawFileIOErrorRows(rows) {
    const tbody = els.rawFileIoErrorTable;
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, 4, tr("noData", "Нет данных"));
      return;
    }

    rows.forEach((row) => {
      const tr = document.createElement("tr");
      appendCell(tr, row.operation || "-");
      appendCell(tr, row.reason || "-");
      appendCell(tr, row.pathClass || "-");
      appendCell(tr, `${formatNumber(row.errorsPerSecond)} /s · total ${formatCount(row.errors)}`);
      tbody.appendChild(tr);
    });
  }

  function renderMotionEventRangeStore(snapshot) {
    if (!els.motionEventRangeStoreSummary && !els.motionEventRangeStoreOperationTable) return;

    if (!snapshot || Object.keys(snapshot).length === 0 || snapshot.status === "unavailable") {
      if (els.motionEventRangeStoreSummary) {
        renderMetricGrid(els.motionEventRangeStoreSummary, [
          { label: "Status", value: "unavailable", detail: snapshot && snapshot.reason ? snapshot.reason : "motion range store stats are not available" }
        ]);
      }
      renderMotionEventRangeStoreRows([]);
      return;
    }

    const append = snapshot.append || {};
    const read = snapshot.read || {};

    if (els.motionEventRangeStoreSummary) {
      renderMetricGrid(els.motionEventRangeStoreSummary, [
        {
          label: "Directory",
          value: "enabled",
          detail: `${snapshot.dir || "-"} · record ${formatBytes(snapshot.recordSize)}`
        },
        {
          label: "Append",
          value: `${formatNumber(append.callsPerSecond)} ops/s`,
          detail: `${formatCount(append.calls)} calls · ${formatNumber(append.itemsPerSecond)} records/s`
        },
        {
          label: "Read",
          value: `${formatNumber(read.callsPerSecond)} ops/s`,
          detail: `${formatCount(read.calls)} calls · ${formatNumber(read.itemsPerSecond)} files/s`
        },
        {
          label: "Bytes",
          value: formatRate(sumNumbers([append.bytesPerSecond, read.bytesPerSecond])),
          detail: `append ${formatRate(append.bytesPerSecond)} · read ${formatRate(read.bytesPerSecond)}`
        },
        {
          label: "Latency",
          value: `append ${formatMs(append.avgMs)} · read ${formatMs(read.avgMs)}`,
          detail: `max append ${formatMs(append.maxMs)} · max read ${formatMs(read.maxMs)}`
        },
        {
          label: "Errors",
          value: `${formatNumber(sumNumbers([append.errorsPerSecond, read.errorsPerSecond]))} /s`,
          detail: `${formatCount(numberOrZero(append.errors) + numberOrZero(read.errors))} total`
        }
      ]);
    }

    renderMotionEventRangeStoreRows(motionEventRangeStoreRows(snapshot));
  }

  function motionEventRangeStoreRows(snapshot) {
    const append = snapshot && snapshot.append ? snapshot.append : {};
    const read = snapshot && snapshot.read ? snapshot.read : {};

    return [
      {
        operation: "append",
        calls: append.calls,
        callsPerSecond: append.callsPerSecond,
        itemsLabel: "records",
        items: append.items,
        itemsPerSecond: append.itemsPerSecond,
        bytes: append.bytes,
        bytesPerSecond: append.bytesPerSecond,
        lastMs: append.lastMs,
        minMs: append.minMs,
        avgMs: append.avgMs,
        maxMs: append.maxMs,
        errors: append.errors,
        errorsPerSecond: append.errorsPerSecond,
        notes: ""
      },
      {
        operation: "read",
        calls: read.calls,
        callsPerSecond: read.callsPerSecond,
        itemsLabel: "files",
        items: read.items,
        itemsPerSecond: read.itemsPerSecond,
        bytes: read.bytes,
        bytesPerSecond: read.bytesPerSecond,
        lastMs: read.lastMs,
        minMs: read.minMs,
        avgMs: read.avgMs,
        maxMs: read.maxMs,
        errors: read.errors,
        errorsPerSecond: read.errorsPerSecond,
        notes: [
          `${formatCount(read.ranges)} ranges`,
          `${formatCount(read.byHourCalls)} by-hour`,
          `${formatCount(read.missingFiles)} missing`,
          `${formatCount(read.corruptTail)} corrupt tail`
        ].join(" · ")
      }
    ];
  }

  function renderMotionEventRangeStoreRows(rows) {
    const tbody = els.motionEventRangeStoreOperationTable;
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, 6, tr("noData", "Нет данных"));
      return;
    }

    rows.forEach((row) => {
      const tr = document.createElement("tr");
      appendCell(tr, row.operation || "-");
      appendCell(tr, `${formatNumber(row.callsPerSecond)} /s · total ${formatCount(row.calls)}`);
      appendCell(tr, `${formatNumber(row.itemsPerSecond)} ${row.itemsLabel || "items"}/s · total ${formatCount(row.items)}`);
      appendCell(tr, `${formatRate(row.bytesPerSecond)} · total ${formatBytes(row.bytes)}`);
      appendCell(
        tr,
        `last ${formatMs(row.lastMs)} · min ${formatMs(row.minMs)} · avg ${formatMs(row.avgMs)} · max ${formatMs(row.maxMs)}`
      );
      appendCell(tr, `${formatNumber(row.errorsPerSecond)} /s · total ${formatCount(row.errors)}${row.notes ? ` · ${row.notes}` : ""}`);
      tbody.appendChild(tr);
    });
  }

  function appendBarCell(tr, text, detail, bar) {
    const td = document.createElement("td");
    const wrap = document.createElement("div");
    wrap.className = "gateway-bar-cell";
    const label = document.createElement("span");
    label.textContent = text == null || text === "" ? "-" : text;
    wrap.appendChild(label);
    if (detail) {
      const small = document.createElement("small");
      small.textContent = detail;
      wrap.appendChild(small);
    }
    if (bar != null) wrap.appendChild(progressBar(bar));
    td.appendChild(wrap);
    tr.appendChild(td);
  }

  function nativeIoGatewayWaitText(row) {
    return [
      formatMsPerSecond(row.waitMsPerSecond),
      `${formatNumber(row.waitsPerSecond)} waits/s`,
      `avg ${formatMs(row.avgWaitMs)}`
    ].join(" · ");
  }

  function nativeIoGatewayHeldText(row) {
    return [
      formatMsPerSecond(row.heldMsPerSecond),
      `${formatNumber(row.releasesPerSecond)} done/s`,
      `avg ${formatMs(row.avgHeldMs)}`
    ].join(" · ");
  }

  function nativeIoGatewayHeldDetail(row) {
    const breakdown = nativeIoGatewayBreakdownText(row);
    const base = `max ${formatMs(row.maxHeldMs)}`;
    return breakdown ? `${base} · ${breakdown}` : base;
  }

  function nativeIoGatewayBreakdownText(row) {
    const rows = Array.isArray(row.breakdown) ? row.breakdown : [];
    const visible = rows
      .filter((item) =>
        numberOrZero(item.runMsPerSecond) > 0 ||
        numberOrZero(item.completedPerSecond) > 0 ||
        numberOrZero(item.active) > 0 ||
        numberOrZero(item.queued) > 0
      )
      .slice(0, 6);

    if (visible.length === 0) return "";

    return visible.map(nativeIoGatewayBreakdownItemText).join(" · ");
  }

  function nativeIoGatewayBreakdownItemText(item) {
    const runText =
      item.runMsPerSecond == null ? `last ${formatMs(item.lastRunMs)}` : formatMsPerSecond(item.runMsPerSecond);
    const doneText =
      item.completedPerSecond == null ? "" : ` / ${formatNumber(item.completedPerSecond)} done/s`;
    const avgText = item.avgRunMs == null ? "" : ` avg ${formatMs(item.avgRunMs)}`;
    const pressureText =
      numberOrZero(item.active) > 0 || numberOrZero(item.queued) > 0
        ? ` ${formatCount(item.active)}/${formatCount(item.queued)}`
        : "";

    return `${item.label}: ${runText}${doneText}${avgText}${pressureText}`;
  }

  function nativeIoGatewayBlockRates(row, previous, elapsedSecondsValue) {
    const keys = [
      ["active", "blockedByGlobalActive", "blockedByGlobalActivePerSecond"],
      ["volume", "blockedByVolumeActive", "blockedByVolumeActivePerSecond"],
      ["bytes", "blockedByGlobalBytes", "blockedByGlobalBytesPerSecond"],
      ["volume bytes", "blockedByVolumeBytes", "blockedByVolumeBytesPerSecond"],
      ["weighted", "blockedByWeightedPriority", "blockedByWeightedPriorityPerSecond"]
    ];
    return keys.map(([label, key, rateKey]) => ({
      label,
      rate: numberOrNull(row[rateKey]) ?? counterRate(row[key], previous && previous[key], elapsedSecondsValue)
    }));
  }

  function nativeIoGatewayBlockText(row) {
    const parts = row.blockRates
      .filter(({ rate }) => rate && rate > 0)
      .map(({ label, rate }) => `${label} ${formatNumber(rate)}/s`);
    return parts.length ? parts.join(" · ") : "-";
  }

  function nativeIoGatewayVolumeClassText(row) {
    const parts = row.classes
      .filter((classRow) => numberOrZero(classRow.active) > 0 || numberOrZero(classRow.queued) > 0)
      .slice(0, 3)
      .map((classRow) => `${classRow.className} ${formatCount(classRow.active)}/${formatCount(classRow.queued)}`);
    return parts.length ? parts.join(" · ") : "-";
  }

  function nativeIoGatewayVolumeBlockText(row) {
    const merged = new Map();
    row.classes.forEach((classRow) => {
      classRow.blockRates.forEach(({ label, rate }) => {
        if (rate && rate > 0) merged.set(label, numberOrZero(merged.get(label)) + rate);
      });
    });

    const parts = Array.from(merged.entries()).map(([label, rate]) => `${label} ${formatNumber(rate)}/s`);
    return parts.length ? parts.join(" · ") : "-";
  }

  function nativeIoGatewayCounterNsRateMs(row, previous, key, elapsedSecondsValue) {
    const nsPerSecond = counterRate(row[key], previous && previous[key], elapsedSecondsValue);
    return nsPerSecond == null ? null : nsPerSecond / 1_000_000;
  }

  function nativeIoGatewayNsToMs(value) {
    const ns = numberOrNull(value);
    return ns == null ? null : ns / 1_000_000;
  }

  function nativeIoGatewayBoundedLimit(value) {
    const limit = numberOrNull(value);
    return limit == null || limit === 0 ? null : limit;
  }

  function nativeIoGatewayLimitText(value) {
    const limit = numberOrNull(value);
    return limit == null ? "-" : limit === 0 ? "unbounded" : formatCount(limit);
  }

  function nativeIoGatewayByteLimitText(value) {
    const limit = numberOrNull(value);
    return limit == null ? "-" : limit === 0 ? "unbounded" : formatBytes(limit);
  }

  function counterDelta(current, previous) {
    const currentNumber = numberOrNull(current);
    const previousNumber = numberOrNull(previous);
    if (currentNumber == null || previousNumber == null || currentNumber < previousNumber) return null;
    return currentNumber - previousNumber;
  }

  function renderDiskIoRows(tbody, rows, columns, colspan) {
    if (!tbody) return;
    tbody.innerHTML = "";

    if (!Array.isArray(rows) || rows.length === 0) {
      emptyRow(tbody, colspan, tr("noData", "Нет данных"));
      return;
    }

    rows.forEach((row) => {
      const tr = document.createElement("tr");
      columns.forEach((value) => appendCell(tr, value(row)));
      tbody.appendChild(tr);
    });
  }

  function diskIoTotals(lanes) {
    return lanes.reduce(
      (acc, lane) => ({
        completed: acc.completed + numberOrZero(lane.completed),
        errors: acc.errors + numberOrZero(lane.errors),
        archivePressureThrottled:
          acc.archivePressureThrottled + numberOrZero(lane.archivePressureThrottled),
        bytesPerSecond: acc.bytesPerSecond + numberOrZero(lane.bytesPerSecond),
        filesPerSecond: acc.filesPerSecond + numberOrZero(lane.filesPerSecond),
        dirsPerSecond: acc.dirsPerSecond + numberOrZero(lane.dirsPerSecond),
        opsPerSecond: acc.opsPerSecond + numberOrZero(lane.opsPerSecond),
        gatewayWaits: acc.gatewayWaits + numberOrZero(lane.gatewayWaits),
        lastWaitMs: Math.max(acc.lastWaitMs, numberOrZero(lane.lastWaitMs)),
        maxWaitMs: Math.max(acc.maxWaitMs, numberOrZero(lane.maxWaitMs)),
        lastGatewayWaitMs: Math.max(acc.lastGatewayWaitMs, numberOrZero(lane.lastGatewayWaitMs)),
        maxGatewayWaitMs: Math.max(acc.maxGatewayWaitMs, numberOrZero(lane.maxGatewayWaitMs)),
        lastRunMs: Math.max(acc.lastRunMs, numberOrZero(lane.lastRunMs)),
        maxRunMs: Math.max(acc.maxRunMs, numberOrZero(lane.maxRunMs))
      }),
      {
        completed: 0,
        errors: 0,
        archivePressureThrottled: 0,
        bytesPerSecond: 0,
        filesPerSecond: 0,
        dirsPerSecond: 0,
        opsPerSecond: 0,
        gatewayWaits: 0,
        lastWaitMs: 0,
        maxWaitMs: 0,
        lastGatewayWaitMs: 0,
        maxGatewayWaitMs: 0,
        lastRunMs: 0,
        maxRunMs: 0
      }
    );
  }

  function diskIoTopVolumes(volumes) {
    return [...volumes]
      .sort((left, right) => {
        const leftPressure = numberOrZero(left.active) + numberOrZero(left.queued);
        const rightPressure = numberOrZero(right.active) + numberOrZero(right.queued);
        if (rightPressure !== leftPressure) return rightPressure - leftPressure;
        const rightThroughput = numberOrZero(right.bytesPerSecond) + numberOrZero(right.filesPerSecond);
        const leftThroughput = numberOrZero(left.bytesPerSecond) + numberOrZero(left.filesPerSecond);
        if (rightThroughput !== leftThroughput) return rightThroughput - leftThroughput;
        return numberOrZero(right.maxWaitMs) - numberOrZero(left.maxWaitMs);
      })
      .slice(0, 12);
  }

  function diskIoThroughputText(row) {
    return `${formatRate(row.bytesPerSecond)} · ${formatNumber(row.filesPerSecond)} f/s · ${formatNumber(row.dirsPerSecond)} d/s`;
  }

  function diskIoLaneText(row) {
    const lane = row && row.lane ? row.lane : "-";
    const backend = diskIoBackendText(row);
    return backend ? `${lane} · ${backend}` : lane;
  }

  function diskIoBackendText(row) {
    if (!row) return null;
    if (row.ioBackend === "native_io_gateway" && row.nativeGatewayClass) {
      return `NativeIoGateway ${row.nativeGatewayClass}`;
    }
    if (row.ioBackend === "native_ingest" && row.nativeGatewayClass) {
      return `native ingest ${row.nativeGatewayClass}`;
    }
    if (row.ioBackend === "beam") return "BEAM";
    return null;
  }

  function diskIoGatewayWaitText(row) {
    return `last ${formatMs(row.lastGatewayWaitMs)} · max ${formatMs(row.maxGatewayWaitMs)} · ${formatCount(row.gatewayWaits)}`;
  }

  function diskIoLimitText(row) {
    const base = `lane ${limitText(row.maxActive)} · volume ${limitText(row.maxPerVolume)}`;
    if (row.archivePressureMaxActive === "unbounded" && row.archivePressureMaxPerVolume === "unbounded") {
      return base;
    }
    return `${base} · pressure ${limitText(row.archivePressureMaxActive)}/${limitText(row.archivePressureMaxPerVolume)}`;
  }

  function limitText(value) {
    if (value === "unbounded") return "unbounded";
    return formatCount(value);
  }

  function shortVolumeKey(value) {
    const text = value == null ? "-" : String(value);
    if (text.length <= 72) return text;
    return `...${text.slice(-69)}`;
  }

  function shortenMiddle(value, maxLength) {
    const text = value == null ? "" : String(value);
    if (!Number.isFinite(maxLength) || maxLength <= 0 || text.length <= maxLength) return text;
    if (maxLength <= 3) return ".".repeat(maxLength);
    const head = Math.ceil((maxLength - 3) / 2);
    const tail = Math.floor((maxLength - 3) / 2);
    return `${text.slice(0, head)}...${text.slice(text.length - tail)}`;
  }

  function renderTimelapseWorkflow(snapshot) {
    if (!retentionWalDebugEnabled(snapshot)) return;
    if (!els.timelapseWorkflowGrid && !els.timelapseWorkflowVerdict) return;

    if (!snapshot) {
      setTimelapseWorkflowVerdict("status unavailable", "is-warn");
      setText(
        els.timelapseWorkflowSummary,
        state.latestStatusError || tr("systemStatusUnavailable", "Системный status snapshot недоступен")
      );
      if (els.timelapseWorkflowGrid) els.timelapseWorkflowGrid.replaceChildren();
      return;
    }

    const timelapse = snapshot.timelapse || {};
    const generate = timelapse.generate || {};
    const rawExport = timelapse.rawExport || {};
    const chunkPack = timelapse.chunkPack || {};
    const limiter = timelapse.transcodeLimiter || {};
    const retention = snapshot.retention || {};
    const cleanup = retention.timelapse || {};
    const diskFlow = snapshot.diskFlow || {};
    const verdict = timelapseWorkflowVerdict(generate, rawExport, chunkPack, limiter);

    setTimelapseWorkflowVerdict(verdict.label, verdict.className);
    setText(els.timelapseWorkflowSummary, timelapseWorkflowSummary(generate, rawExport, chunkPack, limiter));

    if (!els.timelapseWorkflowGrid) return;
    els.timelapseWorkflowGrid.replaceChildren(
      diagnosticsSection(
        tr("timelapseGenerate", "Generate"),
        [
          ["Tasks", timelapseGenerateTasksText(generate)],
          ["Frames", timelapseGenerateText(generate)],
          ["Raw export", timelapseTimedText(rawExport)],
          ["Storage", timelapseStorageText(diskFlow)]
        ]
      ),
      diagnosticsSection(
        tr("timelapseChunkPack", "Chunk pack"),
        [
          ["Queued / active", `${formatCount(chunkPack.queued)} / ${formatCount(chunkPack.active)}`],
          ["Results", timelapseChunkPackText(chunkPack)],
          ["Timing", timelapseTimedText(chunkPack)],
          ["Errors", formatCount(chunkPack.errors)]
        ]
      ),
      diagnosticsSection(
        tr("timelapseTranscodeLimiter", "Transcode limiter"),
        [
          ["Status", limiter.running === false ? "not running" : "running"],
          ["Active", `${formatCount(limiter.active)} / ${formatCount(limiter.limit)}`],
          ["Queued", formatCount(limiter.queued)],
          ["Error", limiter.error || "-"]
        ]
      ),
      diagnosticsSection(
        tr("timelapseCleanupDelete", "Cleanup/delete"),
        [
          ["Last cleanup", formatMs(retention.timelapseMs)],
          ["Camera slice", retentionCameraSliceText(cleanup)],
          ["Deleted", timelapseCleanupDeletedText(cleanup)],
          ["Index/catalog", timelapseCleanupIndexText(cleanup)]
        ]
      )
    );
  }

  function setTimelapseWorkflowVerdict(label, className) {
    if (!els.timelapseWorkflowVerdict) return;
    els.timelapseWorkflowVerdict.textContent = label || "-";
    els.timelapseWorkflowVerdict.className = ["retention-diagnostics-verdict", className].filter(Boolean).join(" ");
  }

  function timelapseWorkflowVerdict(generate, rawExport, chunkPack, limiter) {
    const errors =
      (numberOrNull(generate.taskStartErrors) || 0) +
      (numberOrNull(generate.errors) || 0) +
      (numberOrNull(rawExport.errors) || 0) +
      (numberOrNull(chunkPack.errors) || 0);
    const active = (numberOrNull(chunkPack.active) || 0) + (numberOrNull(limiter.active) || 0);
    const queued = numberOrNull(limiter.queued) || 0;
    const attempted =
      (numberOrNull(generate.attempted) || 0) +
      (numberOrNull(rawExport.attempted) || 0) +
      (numberOrNull(chunkPack.attempted) || 0);

    if (errors > 0) return { label: tr("timelapseErrors", "timelapse errors"), className: "is-warn" };
    if (active > 0 || queued > 0) return { label: tr("timelapseWorking", "timelapse working"), className: "is-busy" };
    if (attempted > 0) return { label: tr("timelapseObserved", "timelapse observed"), className: "is-ok" };
    return { label: tr("timelapseIdle", "timelapse idle"), className: "is-neutral" };
  }

  function timelapseWorkflowSummary(generate, rawExport, chunkPack, limiter) {
    return [
      `generate ${formatCount(generate.succeeded)} ok / ${formatCount(generate.skipped)} skip / ${formatCount(generate.errors)} err`,
      `raw avg ${formatMs(rawExport.avgMs)} max ${formatMs(rawExport.maxMs)}`,
      `chunk ${formatCount(chunkPack.succeeded)} ok / ${formatCount(chunkPack.errors)} err`,
      `limiter ${formatCount(limiter.active)}/${formatCount(limiter.limit)} active, queue ${formatCount(limiter.queued)}`
    ].join(" · ");
  }

  function timelapseGenerateTasksText(generate) {
    return [
      `${formatCount(generate.tasksQueued)} queued`,
      `${formatCount(generate.taskStartErrors)} start errors`
    ].join(" · ");
  }

  function timelapseGenerateText(generate) {
    return [
      `${formatCount(generate.attempted)} attempted`,
      `${formatCount(generate.succeeded)} success`,
      `${formatCount(generate.skipped)} skip`,
      `${formatCount(generate.errors)} errors`
    ].join(" · ");
  }

  function timelapseChunkPackText(chunkPack) {
    return [
      `${formatCount(chunkPack.attempted)} attempted`,
      `${formatCount(chunkPack.succeeded)} success`,
      `${formatCount(chunkPack.errors)} errors`
    ].join(" · ");
  }

  function timelapseTimedText(stats) {
    return [
      `${formatCount(stats.attempted)} attempts`,
      `last ${formatMs(stats.lastMs)}`,
      `avg ${formatMs(stats.avgMs)}`,
      `max ${formatMs(stats.maxMs)}`,
      `total ${formatMs(stats.totalMs)}`
    ].join(" · ");
  }

  function timelapseStorageText(diskFlow) {
    return [
      formatBytes(diskFlow.timelapseWrittenBytes),
      `${formatCount(diskFlow.timelapseFiles)} files`
    ].join(" · ");
  }

  function timelapseCleanupDeletedText(cleanup) {
    return [
      formatBytes(cleanup.deletedBytes),
      `${formatCount(cleanup.deletedFiles)} files`,
      `${formatCount(cleanup.deletedDirs)} dirs`,
      cleanup.deletedBytesUnknownDirs ? `${formatCount(cleanup.deletedBytesUnknownDirs)} unknown dirs` : null
    ].filter(Boolean).join(" · ");
  }

  function timelapseCleanupIndexText(cleanup) {
    return [
      `hour load ${formatMs(cleanup.hourIndexLoadMs)} / ${formatCount(cleanup.hourIndexLoadCount)}`,
      `hour update ${formatMs(cleanup.hourIndexUpdateMs)} / ${formatCount(cleanup.hourIndexUpdateCount)}`,
      `catalog ${formatMs(cleanup.catalogFlushMs)} / ${formatCount(cleanup.catalogFlushCount)}`,
      (numberOrNull(cleanup.fileRmErrors) || 0) > 0 ? `file errors ${formatCount(cleanup.fileRmErrors)}` : null
    ].filter(Boolean).join(" · ");
  }

  function setRetentionDiagnosticsVerdict(label, className) {
    if (!els.retentionDiagnosticsVerdict) return;
    els.retentionDiagnosticsVerdict.textContent = label || "-";
    els.retentionDiagnosticsVerdict.className = ["retention-diagnostics-verdict", className].filter(Boolean).join(" ");
  }

  function retentionDiagnosticsVerdict(retention, deleteQueue, indexQueue) {
    const pending = numberOrNull(deleteQueue.pending) || 0;
    const active = numberOrNull(deleteQueue.activeDeleteTasks) || 0;
    const indexPending = numberOrNull(indexQueue.pending) || 0;
    const cameraMaterializerPending = numberOrNull(retention.cameraIndexMaterializer && retention.cameraIndexMaterializer.pending) || 0;
    const volumeMaterializerPending = numberOrNull(retention.volumeIndexMaterializer && retention.volumeIndexMaterializer.pending) || 0;
    const archive = retention.archive || {};
    const status = String(retention.status || "");

    if (status === "running") {
      return { label: `${tr("plannerRunning", "planner running")} ${formatMs(retention.runningMs)}`, className: "is-warn" };
    }
    if (status === "paused") {
      return { label: retentionPausedText(retention), className: "is-warn" };
    }
    if (pending > 0 || active > 0) {
      return { label: tr("physicalDeleteBacklog", "physical delete backlog"), className: "is-busy" };
    }
    if (indexPending > 0) {
      return { label: tr("retentionIndexPending", "index mutations pending"), className: "is-busy" };
    }
    if (cameraMaterializerPending > 0 || volumeMaterializerPending > 0) {
      return { label: tr("retentionMaterializerPending", "index materialization pending"), className: "is-busy" };
    }
    if (archive.cursorComplete === false || archive.cursorComplete === 0) {
      return { label: tr("plannerCursorCatchup", "planner cursor catch-up"), className: "is-busy" };
    }
    if ((numberOrNull(archive.budgetExhausted) || 0) > 0) {
      return { label: tr("plannerBudgetLimited", "planner budget limited"), className: "is-warn" };
    }
    if (retentionDeletedSomething(archive)) {
      return { label: tr("deleteQueueCaughtUp", "delete queue caught up"), className: "is-ok" };
    }
    if ((numberOrNull(archive.processedCameras) || 0) > 0) {
      return { label: tr("nothingExpiredInSlice", "nothing expired in last slice"), className: "is-ok" };
    }
    return { label: tr("waitingPlannerTick", "waiting planner tick"), className: "is-neutral" };
  }

  function retentionDiagnosticsSummary(retention, deleteQueue, indexQueue, latestHistory) {
    const parts = [
      retentionLimiterText(retention, deleteQueue, indexQueue),
      latestHistory ? historyDeleteRatesText(latestHistory) : null,
      retentionNextTickText(retention)
    ].filter(Boolean);
    return parts.length === 0 ? "-" : parts.join(" · ");
  }

  function retentionLimiterText(retention, deleteQueue, indexQueue) {
    const pending = numberOrNull(deleteQueue.pending) || 0;
    const active = numberOrNull(deleteQueue.activeDeleteTasks) || 0;
    const indexPending = numberOrNull(indexQueue.pending) || 0;
    const cameraMaterializerPending = numberOrNull(retention.cameraIndexMaterializer && retention.cameraIndexMaterializer.pending) || 0;
    const volumeMaterializerPending = numberOrNull(retention.volumeIndexMaterializer && retention.volumeIndexMaterializer.pending) || 0;
    const archive = retention.archive || {};

    if (retention.status === "paused") return retentionPausedText(retention);
    if (pending > 0 || active > 0) {
      return tr("limitedByPhysicalDelete", "сейчас ограничивает physical delete: pending {pending}, active {active}", {
        pending: formatCount(pending),
        active: formatCount(active)
      });
    }
    if (indexPending > 0) {
      return tr("limitedByIndexMutationQueue", "после planner ждёт index queue: {pending}", {
        pending: formatCount(indexPending)
      });
    }
    if (cameraMaterializerPending > 0 || volumeMaterializerPending > 0) {
      return tr(
        "limitedByIndexMaterializers",
        "после planner ждёт materializers: camera {camera}, volume {volume}",
        {
          camera: formatCount(cameraMaterializerPending),
          volume: formatCount(volumeMaterializerPending)
        }
      );
    }
    if (archive.cursorComplete === false || archive.cursorComplete === 0) {
      return tr("limitedByPlannerCursor", "planner ещё обходит камеры: {cursor}", {
        cursor: retentionCameraSliceText(archive)
      });
    }
    if ((numberOrNull(archive.budgetExhausted) || 0) > 0) {
      return tr("limitedByPlannerBudget", "planner упёрся в budget: {count}", {
        count: formatCount(archive.budgetExhausted)
      });
    }
    if (retentionDeletedSomething(archive)) {
      return tr("nothingBlockingDeletes", "очередь удаления пустая: последняя порция уже физически удалена");
    }
    return tr("nothingToDeleteInLastSlice", "очередь удаления пустая: в последнем slice не найдено устаревших файлов");
  }

  function retentionPausedText(retention) {
    if (retention.reason === "delete_backlog") {
      return tr("plannerPausedDeleteBacklog", "planner paused by delete backlog");
    }
    return tr("plannerPaused", "planner paused: {reason}", { reason: retention.reason || retention.status || "-" });
  }

  function historyDeleteRatesText(row) {
    return tr("deleteRates", "write {write}/s, queued {queued}/s, physical {physical}/s", {
      write: formatBytes(row.storageArchiveWriteBytesPerSecond ?? row.diskWriteBytesPerSecond),
      queued: formatBytes(row.storageRetentionLogicalDeleteBytesPerSecond),
      physical: formatBytes(row.storageRetentionPhysicalDeleteBytesPerSecond ?? row.diskDeleteBytesPerSecond)
    });
  }

  function retentionNextTickText(retention) {
    if (retention.nextCleanupDelayMs == null) return null;
    return tr("nextPlannerTick", "next tick {delay}", { delay: formatMs(retention.nextCleanupDelayMs) });
  }

  function retentionStatusText(retention) {
    const parts = [
      retention.status || "-",
      retention.catchupReason && retention.catchupReason !== "normal" ? `catch-up ${retention.catchupReason}` : null,
      retention.configSource ? `config ${retention.configSource}` : null
    ].filter(Boolean);
    return parts.join(" · ");
  }

  function retentionCycleTimingText(retention) {
    if (retention.status === "running") {
      return `${tr("running", "running")} ${formatMs(retention.runningMs)}`;
    }
    return formatMs(retention.totalMs);
  }

  function retentionPhaseTimingText(retention) {
    return [
      `config ${formatMs(retention.configMs)}`,
      `archive ${formatMs(retention.archiveMs)}`,
      `previews ${formatMs(retention.previewsMs)}`,
      `timelapse ${formatMs(retention.timelapseMs)}`
    ].join(" · ");
  }

  function retentionCadenceText(retention) {
    return [
      `${formatCount(retention.cleanupIntervalMinutes)} min`,
      `next ${formatMs(retention.nextCleanupDelayMs)}`,
      `start gap ${formatMs(retention.startGapMs)}`,
      `finish gap ${formatMs(retention.finishGapMs)}`
    ].join(" · ");
  }

  function retentionCameraSliceText(archive) {
    const processed = formatCount(archive.processedCameras);
    const maxPerTick = formatCount(archive.maxCamerasPerTick);
    const cursor = formatCount(archive.cameraCursor);
    const next = formatCount(archive.nextCameraCursor);
    const total = formatCount(archive.totalCameras);
    return `${processed}/${maxPerTick} · cursor ${cursor} -> ${next} / ${total}`;
  }

  function retentionWorkText(archive) {
    return [
      `${formatBytes(archive.deletedBytes)} deleted`,
      `${formatCount(archive.deletedFiles)} files`,
      `${formatCount(archive.deletedDirs)} dirs`,
      `${formatCount(archive.deletedBytesUnknownDirs)} unknown-size dirs`,
      `${formatCount(archive.deletedHours)} hours`,
      archive.skipReason ? `skip ${archive.skipReason}` : null,
      (numberOrNull(archive.directoryEnqueueLimited) || 0) > 0
        ? `dir enqueue limited ${formatCount(archive.directoryEnqueueLimited)}`
        : null,
      (numberOrNull(archive.budgetExhausted) || 0) > 0 ? `budget ${formatCount(archive.budgetExhausted)}` : null
    ].filter(Boolean).join(" · ");
  }

  function retentionArchiveLookupText(archive) {
    return [
      `summary ${formatMs(archive.catalogSummaryCheckMs)} / ${formatCount(archive.catalogSummaryCheckCount)}`,
      `candidate ${formatMs(archive.candidateHourBuildMs)} / ${formatCount(archive.candidateHourBuildCount)}`,
      `workset ${formatMs(archive.cameraWorksetLoadMs)} / ${formatCount(archive.cameraWorksetLoadCount)}`,
      `total ${formatMs(archive.hourDirLookupMs)} / ${formatCount(archive.hourDirLookupCount)}`,
      `fs fallback ${formatMs(archive.filesystemFallbackMs)} / ${formatCount(archive.filesystemFallbackCount)}`
    ].join(" · ");
  }

  function retentionWorksetCacheText(archive) {
    return [
      `hit ${formatCount(archive.worksetCacheHit)}`,
      `miss ${formatCount(archive.worksetCacheMiss)}`,
      `expired ${formatCount(archive.worksetCacheExpired)}`,
      `generation rejected ${formatCount(archive.worksetGenerationRejected)}`,
      `loaded full cidx ${formatCount(archive.worksetLoadedFull)}`,
      `loaded requested hours ${formatCount(archive.worksetLoadedRequestedHours)}`,
      `negative cached ${formatCount(archive.worksetNegativeCached)}`
    ].join(" · ");
  }

  function retentionArchiveIndexText(archive) {
    return [
      `hour load ${formatMs(archive.hourIndexLoadMs)} / ${formatCount(archive.hourIndexLoadCount)}`,
      `hour update ${formatMs(archive.hourIndexUpdateMs)} / ${formatCount(archive.hourIndexUpdateCount)}`,
      `catalog flush ${formatMs(archive.catalogFlushMs)} / ${formatCount(archive.catalogFlushCount)}`
    ].join(" · ");
  }

  function previewSchedulerStatusText(scheduler) {
    if (!scheduler || scheduler.status === "unavailable") return "unavailable";
    return [
      scheduler.enabled === false ? "disabled" : "enabled",
      scheduler.running ? `running ${formatMs(scheduler.runningMs)}` : "idle",
      scheduler.skippedTicks ? `skipped ${formatCount(scheduler.skippedTicks)}` : null
    ].filter(Boolean).join(" · ");
  }

  function previewSchedulerConfigText(config) {
    return [
      `interval ${formatMs(config.checkIntervalMs)}`,
      `min per camera ${formatMs(config.minIntervalMs)}`,
      `concurrency ${formatCount(config.maxConcurrency)}`,
      `batch ${formatCount(config.maxCandidatesPerScan)}`,
      config.mp4CacheEnabled === false ? "mp4 off" : "mp4 on",
      config.jpegEnabled === false ? "jpg off" : "jpg on"
    ].filter(Boolean).join(" · ");
  }

  function previewSchedulerLastScanText(scan) {
    return [
      `duration ${formatMs(scan.durationMs)}`,
      `${formatCount(scan.candidates)} candidates`,
      `${formatCount(scan.generated)} generated`,
      scan.failures ? `${formatCount(scan.failures)} failures` : null,
      scan.timeouts ? `${formatCount(scan.timeouts)} timeouts` : null,
      `cursor ${formatCount(scan.nextCameraCursor)}`
    ].filter(Boolean).join(" · ");
  }

  function previewSchedulerStateText(scheduler) {
    return [
      `cursor ${formatCount(scheduler.cameraCursor)}`,
      `${formatCount(scheduler.latestSeenEntries)} seen`,
      `${formatCount(scheduler.lastAttemptedEntries)} attempted`
    ].join(" · ");
  }

  function previewSchedulerTotalsText(totals) {
    return [
      `${formatCount(totals.scans)} scans`,
      `${formatCount(totals.candidates)} candidates`,
      `${formatCount(totals.generated)} generated`,
      totals.failures ? `${formatCount(totals.failures)} failures` : null,
      totals.timeouts ? `${formatCount(totals.timeouts)} timeouts` : null
    ].filter(Boolean).join(" · ");
  }

  function retentionDeletedSomething(archive) {
    return [
      archive.deletedBytes,
      archive.deletedFiles,
      archive.deletedDirs,
      archive.deletedHours,
      archive.deletedSegments
    ].some((value) => (numberOrNull(value) || 0) > 0);
  }

  function deleteQueueThroughputText(queue) {
    const backlogBytes = Math.max((numberOrNull(queue.enqueuedBytes) || 0) - (numberOrNull(queue.deletedBytes) || 0), 0);
    return [
      `${formatBytes(queue.deletedBytes)} / ${formatBytes(queue.enqueuedBytes)}`,
      `backlog ${formatBytes(backlogBytes)}`,
      `${formatCount(queue.deletedFiles)} files`,
      `${formatCount(queue.deletedDirs)} dirs`,
      queue.missingDirs != null ? `${formatCount(queue.missingDirs)} missing dirs` : null,
      queue.missingDirIndexEnqueues != null ? `${formatCount(queue.missingDirIndexEnqueues)} hour-dir index tombstones enqueued` : null,
      queue.missingDirIndexErrors ? `${formatCount(queue.missingDirIndexErrors)} hour-dir index tombstone errors` : null,
      queue.missingDirIndexSkipped ? `${formatCount(queue.missingDirIndexSkipped)} hour-dir index tombstones skipped` : null,
      queue.deletedBytesUnknownDirs != null ? `${formatCount(queue.deletedBytesUnknownDirs)} unknown-size dirs` : null,
      queue.deletedHours != null ? `${formatCount(queue.deletedHours)} hours` : null
    ].filter(Boolean).join(" · ");
  }

  function deleteQueueActualStateText(queue) {
    const actual = queue.actualDeleteState || {};
    const journal = queue.deletePendingJournal || {};
    return [
      `${formatCount(actual.entries)} entries`,
      `${formatCount(actual.actualHourEntries)} hours`,
      `${formatCount(actual.actualCameraEntries)} cameras`,
      `${formatCount(actual.deleteQueued)} queued`,
      `${formatCount(actual.deleteActive)} active`,
      `${formatCount(actual.deleted)} deleted`,
      `${formatCount(actual.deleteFailed)} failed`,
      `${formatCount(actual.dirtyHidxHours)} dirty hidx`,
      `${formatCount(actual.dirtyCidxHours)} dirty cidx`,
      queue.actualDeleteSkips != null ? `${formatCount(queue.actualDeleteSkips)} skips` : null,
      journal.enabled === false ? "journal off" : null,
      journal.recoveredTasks ? `${formatCount(journal.recoveredTasks)} recovered queued` : null,
      journal.recoveredCompletedTasks ? `${formatCount(journal.recoveredCompletedTasks)} recovered deleted` : null,
      journal.restoredQueueTasks ? `${formatCount(journal.restoredQueueTasks)} restored queued` : null,
      journal.restoredCompletedTasks ? `${formatCount(journal.restoredCompletedTasks)} restored deleted` : null,
      journal.restoredCompletedIndexTombstones ? `${formatCount(journal.restoredCompletedIndexTombstones)} restored index tombstones` : null,
      journal.compacted ? `${formatCount(journal.compacted)} compacted` : null,
      journal.errors ? `${formatCount(journal.errors)} journal errors` : null,
      actual.oldestActualChangeAgeMs != null ? `oldest ${formatMs(actual.oldestActualChangeAgeMs)}` : null
    ].filter(Boolean).join(" · ");
  }

  function deleteQueueLimitsText(queue) {
    const maxFiles = numberOrNull(queue.maxQueuedFiles);
    const maxDirs = numberOrNull(queue.maxQueuedDirs);
    return [
      `files ${maxFiles && maxFiles > 0 ? formatCount(maxFiles) : "unlimited"}`,
      `dirs ${maxDirs && maxDirs > 0 ? formatCount(maxDirs) : "unlimited"}`,
      `rejected files ${formatCount(queue.rejectedFiles)}`,
      `rejected dirs ${formatCount(queue.rejectedDirs)}`
    ].join(" · ");
  }

  function deleteQueuePendingSplitText(queue) {
    const filePending = numberOrNull(queue.pendingFileDeletes);
    const dirPending = numberOrNull(queue.pendingDirDeletes);

    if (filePending == null && dirPending == null) {
      return formatCount(queue.pending);
    }

    return [
      `files ${formatCount(filePending || 0)}`,
      `dirs ${formatCount(dirPending || 0)}`,
      `total ${formatCount(queue.pending)}`
    ].join(" · ");
  }

  function deleteQueueSourceBreakdownText(queue) {
    const pendingBySource = queue && queue.pendingBySource;
    const parts = [];
    const plannerPending = numberOrNull(queue && queue.plannerDeleteBacklogPending);

    if (plannerPending != null) {
      parts.push(`planner ${formatCount(plannerPending)}`);
    }

    if (pendingBySource && typeof pendingBySource === "object") {
      Object.entries(pendingBySource)
        .sort((left, right) => (numberOrNull(right[1]) || 0) - (numberOrNull(left[1]) || 0))
        .forEach(([source, count]) => {
          parts.push(`${source} ${formatCount(count)}`);
        });
    }

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function deleteQueueQueuedActiveSplitText(queue) {
    const queuedFiles = numberOrNull(queue.queuedFileDeletes);
    const queuedDirs = numberOrNull(queue.queuedDirDeletes);
    const activeFiles = numberOrNull(queue.activeFileDeletes);
    const activeDirs = numberOrNull(queue.activeDirDeletes);

    if (queuedFiles == null && queuedDirs == null && activeFiles == null && activeDirs == null) {
      return `${formatCount(queue.queuedDeletes)} / ${formatCount(queue.activeDeleteTasks)}`;
    }

    return [
      `files ${formatCount(queuedFiles || 0)} / ${formatCount(activeFiles || 0)}`,
      `dirs ${formatCount(queuedDirs || 0)} / ${formatCount(activeDirs || 0)}`,
      `total ${formatCount(queue.queuedDeletes)} / ${formatCount(queue.activeDeleteTasks)}`
    ].join(" · ");
  }

  function retentionIndexFlushText(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      `${formatCount(queue.flushes)} flushes`,
      queue.lastFlushMs != null ? `last ${formatMs(queue.lastFlushMs)}` : null,
      queue.maxFlushMs != null ? `max ${formatMs(queue.maxFlushMs)}` : null,
      queue.flushMsTotal != null ? `total ${formatMs(queue.flushMsTotal)}` : null,
      queue.cameraIndexApplyMs != null ? `per camera last ${formatMs(queue.cameraIndexApplyMs)}` : null,
      queue.cameraIndexApplyP50Ms != null ? `p50 ${formatMs(queue.cameraIndexApplyP50Ms)}` : null,
      queue.cameraIndexApplyP95Ms != null ? `p95 ${formatMs(queue.cameraIndexApplyP95Ms)}` : null,
      queue.cameraIndexApplyMaxMs != null ? `apply max ${formatMs(queue.cameraIndexApplyMaxMs)}` : null,
      queue.cameraIndexApplySamples != null ? `samples ${formatCount(queue.cameraIndexApplySamples)}` : null,
      queue.lastWorkerCount != null && queue.lastWorkerLimit != null
        ? `workers last ${formatCount(queue.lastWorkerCount)} / ${formatCount(queue.lastWorkerLimit)}`
        : null,
      queue.lastWorkerPerVolumeLimit != null
        ? `per volume ${formatCount(queue.lastWorkerPerVolumeLimit)}`
        : null,
      queue.idleDelayMs != null ? `${formatMs(queue.idleDelayMs)} idle` : null,
      queue.flushDelayMs != null && queue.idleDelayMs == null ? `${formatMs(queue.flushDelayMs)} delay` : null,
      queue.forceFlushMs != null && queue.idleDelayMs == null ? `${formatMs(queue.forceFlushMs)} force` : null,
      queue.sliceDelayMs != null ? `${formatMs(queue.sliceDelayMs)} slice delay` : null,
      `${formatCount(queue.failures)} failures`
    ].filter(Boolean).join(" · ");
  }

  function retentionCameraMaterializerText(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      `${formatCount(queue.pending)} pending`,
      `${formatCount(queue.pendingCameras)} cameras`,
      queue.pendingUpserts != null ? `upserts ${formatCount(queue.pendingUpserts)}` : null,
      queue.pendingDeletes != null ? `deletes ${formatCount(queue.pendingDeletes)}` : null,
      queue.deltaHourSnapshots != null ? `snapshots ${formatCount(queue.deltaHourSnapshots)}` : null,
      queue.missingHourSummaries != null ? `missing summaries ${formatCount(queue.missingHourSummaries)}` : null,
      queue.activeWorkers != null && queue.maxWorkers != null
        ? `workers ${formatCount(queue.activeWorkers)} / ${formatCount(queue.maxWorkers)}`
        : null,
      queue.oldestPendingAgeMs != null ? `oldest ${formatMs(queue.oldestPendingAgeMs)}` : null,
      queue.lastLagMs != null ? `lag ${formatMs(queue.lastLagMs)}` : null,
      materializerSliceAgeText(queue),
      queue.lastSliceSize != null && queue.maxCamerasPerSlice != null
        ? `slice ${formatCount(queue.lastSliceSize)} / ${formatCount(queue.maxCamerasPerSlice)}`
        : null,
      queue.lastSliceRemaining != null ? `remaining ${formatCount(queue.lastSliceRemaining)}` : null,
      retentionMaterializerCursorText(queue),
      `${formatCount(queue.materializedCameras)} materialized`,
      `${formatCount(queue.upsertedHours)} hours`,
      `${formatCount(queue.failures)} failures`
    ].filter(Boolean).join(" · ") || "-";
  }

  function retentionVolumeMaterializerText(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      `${formatCount(queue.pending)} pending`,
      `${formatCount(queue.pendingVolumes)} volumes`,
      `${formatCount(queue.pendingCameras)} cameras`,
      queue.oldestPendingAgeMs != null ? `oldest ${formatMs(queue.oldestPendingAgeMs)}` : null,
      queue.lastLagMs != null ? `lag ${formatMs(queue.lastLagMs)}` : null,
      materializerSliceAgeText(queue),
      queue.lastSliceSize != null && queue.maxVolumesPerSlice != null
        ? `slice ${formatCount(queue.lastSliceSize)} / ${formatCount(queue.maxVolumesPerSlice)}`
        : null,
      queue.lastSliceCameras != null && queue.maxCamerasPerSlice != null
        ? `cameras ${formatCount(queue.lastSliceCameras)} / ${formatCount(queue.maxCamerasPerSlice)}`
        : null,
      queue.lastSliceRemaining != null ? `remaining ${formatCount(queue.lastSliceRemaining)}` : null,
      retentionMaterializerCursorText(queue),
      `${formatCount(queue.materializedVolumes)} materialized volumes`,
      `${formatCount(queue.materializedCameras)} cameras`,
      `${formatCount(queue.volumeIndexWrites)} writes`,
      `${formatCount(queue.failures)} failures`
    ].filter(Boolean).join(" · ") || "-";
  }

  function retentionCameraMaterializerPhaseText(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      materializerPhaseText("load", queue.cameraIndexLoadMs, queue.cameraIndexLoadMaxMs),
      materializerPhaseText("build", queue.cameraIndexBuildMs, queue.cameraIndexBuildMaxMs),
      materializerPhaseText("encode", queue.cameraIndexEncodeMs, queue.cameraIndexEncodeMaxMs),
      materializerPhaseText("write", queue.cameraIndexWriteMs, queue.cameraIndexWriteMaxMs),
      materializerPhaseText("rename", queue.cameraIndexRenameMs, queue.cameraIndexRenameMaxMs),
      materializerPhaseText("cache", queue.cameraIndexCacheMs, queue.cameraIndexCacheMaxMs)
    ].filter(Boolean).join(" · ") || "-";
  }

  function retentionVolumeMaterializerPhaseText(queue) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";
    return [
      materializerPhaseText("load cameras", queue.loadCameraMs, queue.loadCameraMaxMs),
      materializerPhaseText("write", queue.writeMs, queue.writeMaxMs)
    ].filter(Boolean).join(" · ") || "-";
  }

  function hourIndexHidxText(stats) {
    if (!stats) return "-";
    if (stats.status) return stats.status;

    return [
      hourIndexHidxNativeText(stats.native),
      cameraIndexCidxOpText("append commit", stats.appendCommit),
      cameraIndexCidxOpText("append", stats.append),
      cameraIndexCidxOpText("header patch", stats.headerPatch),
      cameraIndexCidxOpText("rewrite", stats.rewrite),
      cameraIndexCidxOpText("replay", stats.replay),
      cameraIndexCidxOpText("summary header", stats.loadSummaryHeader),
      stats.fallbackRewriteCount != null ? `fallback rewrites ${formatCount(stats.fallbackRewriteCount)}` : null,
      stats.corruptTailRecoveries != null ? `corrupt tail recoveries ${formatCount(stats.corruptTailRecoveries)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function hourIndexHidxNativeText(native) {
    if (!native || native.status) return null;

    return [
      cameraIndexCidxOpText("native commit", native.commit),
      cameraIndexCidxOpText("native create", native.create),
      cameraIndexCidxOpText("native append record", native.appendRecord),
      cameraIndexCidxOpText("native header patch", native.headerPatch),
      cameraIndexCidxOpText("native prefix trim", native.prefixTrim),
      native.failures != null ? `native failures ${formatCount(native.failures)}` : null,
      native.fallbacks != null ? `native fallbacks ${formatCount(native.fallbacks)}` : null
    ].filter(Boolean).join(" · ") || null;
  }

  function hourIndexHidxNativeQueueText(queue, previousQueue, snapshot, previousSnapshot) {
    if (!queue || typeof queue !== "object") return "-";

    const seconds = elapsedSeconds(snapshot, previousSnapshot);
    const enqueueRate = counterRate(queue.enqueueCalls, previousQueue && previousQueue.enqueueCalls, seconds);
    const enqueuedIntentRate = counterRate(queue.enqueuedIntents, previousQueue && previousQueue.enqueuedIntents, seconds);
    const coalescedRate = counterRate(queue.coalescedGroups, previousQueue && previousQueue.coalescedGroups, seconds);
    const flushRate = counterRate(queue.flushCalls, previousQueue && previousQueue.flushCalls, seconds);
    const flushedIntentRate = counterRate(queue.flushedIntents, previousQueue && previousQueue.flushedIntents, seconds);
    const failureRate = counterRate(queue.failedGroups, previousQueue && previousQueue.failedGroups, seconds);

    return [
      `pending ${formatCount(queue.pendingGroups)} groups / ${formatCount(queue.pendingIntents)} intents`,
      queue.oldestQueuedMs != null ? `oldest ${formatMs(queue.oldestQueuedMs)}` : null,
      queue.flusherRunning != null ? `flusher ${queue.flusherRunning ? "running" : "idle"}` : null,
      enqueueRate != null ? `enqueue ${formatOpsRate(enqueueRate)}` : `enqueue ${formatCount(queue.enqueueCalls)}`,
      enqueuedIntentRate != null
        ? `intents ${formatOpsRate(enqueuedIntentRate)}`
        : `intents ${formatCount(queue.enqueuedIntents)}`,
      coalescedRate != null
        ? `coalesced ${formatOpsRate(coalescedRate)}`
        : `coalesced ${formatCount(queue.coalescedGroups)}`,
      flushRate != null ? `flush ${formatOpsRate(flushRate)}` : `flush ${formatCount(queue.flushCalls)}`,
      flushedIntentRate != null
        ? `flushed intents ${formatOpsRate(flushedIntentRate)}`
        : `flushed intents ${formatCount(queue.flushedIntents)}`,
      failureRate != null
        ? `failed ${formatOpsRate(failureRate)}`
        : `failed ${formatCount(queue.failedGroups)}`
    ].filter(Boolean).join(" · ") || "-";
  }

  function cameraIndexCidxText(stats) {
    if (!stats) return "-";
    if (stats.status) return stats.status;

    return [
      cameraIndexCidxOpText("rewrite", stats.rewrite),
      cameraIndexCidxOpText("native batch wall", stats.patch),
      cameraIndexCidxPatchPhasesText(stats.patchPhases),
      cameraIndexCidxOpText("load", stats.load),
      stats.fallbackRewriteCount != null ? `fallback rewrites ${formatCount(stats.fallbackRewriteCount)}` : null,
      stats.collisionCount != null ? `collisions ${formatCount(stats.collisionCount)}` : null,
      stats.corruptCount != null ? `corrupt ${formatCount(stats.corruptCount)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function cameraIndexCidxOpText(label, op) {
    if (!op) return null;
    const count = numberOrNull(op.count) || 0;
    const bytes = numberOrNull(op.bytes) || 0;
    if (count === 0 && bytes === 0) return `${label} 0`;

    return [
      `${label} ${formatCount(count)}`,
      op.avgMs != null ? `avg ${formatMs(op.avgMs)}` : null,
      op.maxMs != null ? `max ${formatMs(op.maxMs)}` : null,
      bytes > 0 ? formatBytes(bytes) : null
    ].filter(Boolean).join(" ");
  }

  function cameraIndexCidxPatchPhasesText(phases) {
    if (!phases) return null;

    const parts = [
      cameraIndexCidxPhaseText("prepare total", phases.prepare),
      cameraIndexCidxPhaseText("read", phases.readHeader),
      cameraIndexCidxPhaseText("decode", phases.decodeTable),
      cameraIndexCidxPhaseText("encode", phases.encode),
      cameraIndexCidxPhaseText("native batch", phases.pwrite)
    ].filter(Boolean);

    return parts.length ? `batch phases ${parts.join(" · ")}` : null;
  }

  function cameraIndexCidxPhaseText(label, op) {
    if (!op) return null;
    const count = numberOrNull(op.count) || 0;
    if (count === 0) return null;

    return [
      label,
      op.avgMs != null ? `avg ${formatMs(op.avgMs)}` : null,
      op.maxMs != null ? `max ${formatMs(op.maxMs)}` : null
    ].filter(Boolean).join(" ");
  }

  function indexWriterCacheText(cache, previousCache, snapshot, previousSnapshot) {
    if (!cache) return "-";
    if (cache.enabled === false || cache.status === "disabled") return "disabled";

    const seconds = elapsedSeconds(snapshot, previousSnapshot);
    const memoryBytes = numberOrNull(cache.memoryBytes);
    const entries = numberOrNull(cache.entries);
    const hits = numberOrNull(cache.hits);
    const misses = numberOrNull(cache.misses);
    const puts = numberOrNull(cache.puts);
    const invalidations = numberOrNull(cache.invalidations);
    const lookups = sumNumbers([hits, misses]);
    const putRate = cacheCounterRate(cache.puts, previousCache && previousCache.puts, seconds);
    const invalidationRate = cacheCounterRate(
      cache.invalidations,
      previousCache && previousCache.invalidations,
      seconds
    );

    return [
      memoryBytes != null ? formatBytes(memoryBytes) : null,
      entries != null ? `${formatCount(entries)} entries` : null,
      hitRateText(hits, lookups),
      hits != null ? `${formatCount(hits)} hits` : null,
      misses != null ? `${formatCount(misses)} misses` : null,
      puts != null ? `${formatCount(puts)} puts` : null,
      invalidations != null ? `${formatCount(invalidations)} invalidations` : null,
      putRate != null ? `put ${formatOpsRate(putRate)}` : null,
      invalidationRate != null ? `invalidate ${formatOpsRate(invalidationRate)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function cameraIndexLayoutCacheText(
    layoutCache,
    previousLayoutCache,
    cidxCache,
    previousCidxCache,
    snapshot,
    previousSnapshot
  ) {
    const merged = {
      ...(cidxCache || {}),
      ...(layoutCache || {})
    };
    const previousMerged = {
      ...(previousCidxCache || {}),
      ...(previousLayoutCache || {})
    };
    const text = indexWriterCacheText(merged, previousMerged, snapshot, previousSnapshot);
    const hasLayoutStats =
      numberOrNull(layoutCache && layoutCache.entries) != null ||
      numberOrNull(layoutCache && layoutCache.memoryBytes) != null;
    const hasCidxCounters =
      numberOrNull(cidxCache && cidxCache.hits) != null ||
      numberOrNull(cidxCache && cidxCache.misses) != null ||
      numberOrNull(cidxCache && cidxCache.puts) != null ||
      numberOrNull(cidxCache && cidxCache.invalidations) != null;

    return [
      text,
      hasLayoutStats ? "storage CameraIndexCache" : null,
      hasCidxCounters ? "counters CIDX" : null
    ].filter((part) => part && part !== "-").join(" · ") || "-";
  }

  function cameraIndexPendingMaterializationText(
    pendingCache,
    previousPendingCache,
    queue,
    previousQueue,
    snapshot,
    previousSnapshot
  ) {
    if (!queue) return "-";
    if (queue.running === false) return "not running";

    const seconds = elapsedSeconds(snapshot, previousSnapshot);
    const pendingCacheText = cacheStatsText(
      pendingCache || {},
      previousPendingCache || {},
      snapshot,
      previousSnapshot
    );
    const materializedRate = cacheCounterRate(
      queue.materializedCameras,
      previousQueue && previousQueue.materializedCameras,
      seconds
    );
    const hoursRate = cacheCounterRate(
      queue.upsertedHours,
      previousQueue && previousQueue.upsertedHours,
      seconds
    );

    return [
      pendingCacheText && pendingCacheText !== "-" ? `cache ${pendingCacheText}` : null,
      `${formatCount(queue.pending)} pending`,
      `${formatCount(queue.pendingCameras)} cameras`,
      queue.pendingUpserts != null ? `upserts ${formatCount(queue.pendingUpserts)}` : null,
      queue.pendingDeletes != null ? `deletes ${formatCount(queue.pendingDeletes)}` : null,
      queue.deltaHourSnapshots != null ? `snapshots ${formatCount(queue.deltaHourSnapshots)}` : null,
      queue.missingHourSummaries != null ? `missing summaries ${formatCount(queue.missingHourSummaries)}` : null,
      queue.activeWorkers != null && queue.maxWorkers != null
        ? `workers ${formatCount(queue.activeWorkers)} / ${formatCount(queue.maxWorkers)}`
        : null,
      queue.oldestPendingAgeMs != null ? `oldest ${formatMs(queue.oldestPendingAgeMs)}` : null,
      queue.lastLagMs != null ? `lag ${formatMs(queue.lastLagMs)}` : null,
      queue.lastSliceSize != null && queue.maxCamerasPerSlice != null
        ? `slice ${formatCount(queue.lastSliceSize)} / ${formatCount(queue.maxCamerasPerSlice)}`
        : null,
      queue.lastSliceRemaining != null ? `remaining ${formatCount(queue.lastSliceRemaining)}` : null,
      `${formatCount(queue.materializedCameras)} materialized`,
      materializedRate != null ? `materialize ${formatOpsRate(materializedRate)}` : null,
      `${formatCount(queue.upsertedHours)} hours`,
      hoursRate != null ? `hours ${formatOpsRate(hoursRate)}` : null,
      `${formatCount(queue.failures)} failures`
    ].filter(Boolean).join(" · ") || "-";
  }

  function recordingStatusCacheText(cache) {
    if (!cache) return "-";
    if (cache.running === false) return "not running";
    return [
      `${formatCount(cache.cacheEntries)} cached`,
      `${formatCount(cache.watchedCameras)} watched`,
      `${formatCount(cache.pending)} pending`,
      cache.lastLagMs != null ? `lag ${formatMs(cache.lastLagMs)}` : null,
      cache.lastSliceSize != null && cache.maxCamerasPerSlice != null
        ? `slice ${formatCount(cache.lastSliceSize)} / ${formatCount(cache.maxCamerasPerSlice)}`
        : null,
      cache.lastSliceRemaining != null ? `remaining ${formatCount(cache.lastSliceRemaining)}` : null,
      cache.lastCursor ? `cursor ${formatMaterializerCursor(cache.lastCursor)}` : null,
      `${formatCount(cache.hits)} hits`,
      `${formatCount(cache.misses)} misses`,
      cache.lastRangeCount != null ? `ranges ${formatCount(cache.lastRangeCount)}` : null,
      cache.maxRangeCount != null ? `max ranges ${formatCount(cache.maxRangeCount)}` : null,
      `${formatCount(cache.failures)} failures`
    ].filter(Boolean).join(" · ") || "-";
  }

  function materializerPhaseText(label, lastMs, maxMs) {
    if (lastMs == null && maxMs == null) return null;
    return `${label} ${formatMs(lastMs)} / ${formatMs(maxMs)} max`;
  }

  function materializerSliceAgeText(queue) {
    if (!queue || queue.lastSliceOldestAgeMs == null) return null;

    return [
      `slice age ${formatMs(queue.lastSliceOldestAgeMs)} oldest`,
      queue.lastSliceAvgAgeMs != null ? `${formatMs(queue.lastSliceAvgAgeMs)} avg` : null,
      queue.lastSliceNewestAgeMs != null ? `${formatMs(queue.lastSliceNewestAgeMs)} newest` : null
    ].filter(Boolean).join(" / ");
  }

  function retentionMaterializerCursorText(queue) {
    if (!queue) return null;

    const from = numberOrNull(queue.lastCursorFrom);
    const to = numberOrNull(queue.lastCursorTo);
    const total = numberOrNull(queue.lastCursorTotal);

    if (from != null && to != null && total != null && total > 0) {
      return `cursor ${formatCount(from)} -> ${formatCount(to)} / ${formatCount(total)}`;
    }

    return queue.lastCursor ? `cursor ${formatMaterializerCursor(queue.lastCursor)}` : null;
  }

  function formatMaterializerCursor(cursor) {
    if (cursor == null) return null;
    if (typeof cursor !== "object") return String(cursor);

    const volume = cursor.volumeId || cursor.volume_id || cursor.volumeRoot || cursor.volume_root;
    const camera = cursor.camera || cursor.cameraName || cursor.camera_name;
    const parts = [volume, camera].filter(Boolean);

    if (parts.length > 0) return parts.join(" / ");

    try {
      return JSON.stringify(cursor);
    } catch (_error) {
      return String(cursor);
    }
  }

  function writeQueueTargetText(queue) {
    if (!queue) return "-";
    return [
      formatCount(queue.mailboxPending ?? queue.pending),
      queue.avgWaitMs != null ? `avg ${formatMs(queue.avgWaitMs)}` : null,
      queue.maxWaitMs != null ? `max ${formatMs(queue.maxWaitMs)}` : null
    ].filter(Boolean).join(" · ");
  }

  function normalizedCacheStats(
    snapshot,
    retention,
    catalogFallback,
    recordingFallback,
    timelapseSegmentsFallback,
    motionTimelineFallback,
    timelineDirectFallback
  ) {
    const caches = (snapshot && snapshot.caches) || {};
    return {
      retentionCatalog: caches.retentionCatalog || catalogFallback || {},
      actualIndexState: caches.actualIndexState || {},
      hourIndex: caches.hourIndex || {},
      cameraIndex: caches.cameraIndex || {},
      previewIndex: caches.previewIndex || {},
      segmentIndex: caches.segmentIndex || {},
      recordingStatus: caches.recordingStatus || recordingFallback || {},
      timelapseSegments: caches.timelapseSegments || timelapseSegmentsFallback || {},
      motionTimeline: caches.motionTimeline || motionTimelineFallback || {},
      timelineDirect: caches.timelineDirect || timelineDirectFallback || {}
    };
  }

  function cacheDiagnosticsRows(caches, previousCaches, snapshot, previousSnapshot) {
    const catalog = caches.retentionCatalog || {};
    const previousCatalog = (previousCaches && previousCaches.retentionCatalog) || {};
    const buckets = catalog.buckets || {};
    const previousBuckets = previousCatalog.buckets || {};
    const actualIndexState = caches.actualIndexState || {};
    const hourIndex = caches.hourIndex || {};
    const previousHourIndex = (previousCaches && previousCaches.hourIndex) || {};
    const cameraIndex = caches.cameraIndex || {};
    const previousCameraIndex = (previousCaches && previousCaches.cameraIndex) || {};
    const previewIndex = caches.previewIndex || {};
    const previousPreviewIndex = (previousCaches && previousCaches.previewIndex) || {};
    const segmentIndex = caches.segmentIndex || {};
    const recordingStatus = caches.recordingStatus || {};
    const previousRecordingStatus = (previousCaches && previousCaches.recordingStatus) || {};
    const timelapseSegments = caches.timelapseSegments || {};
    const previousTimelapseSegments = (previousCaches && previousCaches.timelapseSegments) || {};
    const motionTimeline = caches.motionTimeline || {};
    const previousMotionTimeline = (previousCaches && previousCaches.motionTimeline) || {};
    const timelineDirect = caches.timelineDirect || {};
    const previousTimelineDirect = (previousCaches && previousCaches.timelineDirect) || {};
    const hourIndexHidx = (snapshot && snapshot.hourIndexHidx) || {};
    const previousHourIndexHidx = (previousSnapshot && previousSnapshot.hourIndexHidx) || {};
    const cameraIndexCidx = (snapshot && snapshot.cameraIndexCidx) || {};
    const previousCameraIndexCidx = (previousSnapshot && previousSnapshot.cameraIndexCidx) || {};
    const cameraMaterializer =
      (snapshot && snapshot.retention && snapshot.retention.cameraIndexMaterializer) || {};
    const previousCameraMaterializer =
      (previousSnapshot &&
        previousSnapshot.retention &&
        previousSnapshot.retention.cameraIndexMaterializer) ||
      {};
    const writeQueue = (snapshot && snapshot.writeQueue) || {};
    const catalogQueue = writeQueue.catalogQueue || {};
    const deleteQueue = (snapshot && snapshot.retention && snapshot.retention.deleteQueue) || {};

    return [
      [
        "Retention catalog total",
        cacheStatsText(catalog, previousCatalog, snapshot, previousSnapshot)
      ],
      [
        "Live changed-hour groups",
        cacheStatsText(
          buckets.changedHours || {},
          previousBuckets.changedHours || {},
          snapshot,
          previousSnapshot,
          { entries: catalog.changedHourEntries, memoryBytes: catalog.memoryBytes }
        )
      ],
      [
        "Live camera worksets",
        cacheStatsText(
          buckets.cameraWorksets || {},
          previousBuckets.cameraWorksets || {},
          snapshot,
          previousSnapshot,
          { entries: catalog.cameraEntries, memoryBytes: catalog.memoryBytes }
        )
      ],
      [
        "Known camera summaries",
        cacheStatsText(
          buckets.knownCameraSummaries || {},
          previousBuckets.knownCameraSummaries || {},
          snapshot,
          previousSnapshot,
          { entries: catalog.knownCameraEntries, memoryBytes: catalog.memoryBytes }
        )
      ],
      ["HIDX actual cache", actualIndexHidxActualText(actualIndexState)],
      ["HIDX disk mirror cache", actualIndexHidxDiskMirrorText(actualIndexState)],
      ["HIDX materializer", actualIndexHidxMaterializerText(actualIndexState, deleteQueue)],
      ["CIDX actual cache", actualIndexCidxActualText(actualIndexState)],
      ["CIDX disk mirror cache", actualIndexCidxDiskMirrorText(actualIndexState)],
      ["CIDX materializer", actualIndexCidxMaterializerText(actualIndexState, cameraMaterializer)],
      ["Legacy direct index access", actualIndexLegacyText(actualIndexState)],
      ["CIDX dirty journal", cidxDirtyJournalCacheText(cameraMaterializer)],
      ["Delete pending journal", deletePendingJournalCacheText(deleteQueue.deletePendingJournal || {})],
      [
        "Disk mirror HIDX / Full HourIndex cache",
        cacheStatsText(hourIndex.full || {}, previousHourIndex.full || {}, snapshot, previousSnapshot)
      ],
      [
        "HIDX header writer cache",
        indexWriterCacheText(
          hourIndexHidx.headerCache || {},
          previousHourIndexHidx.headerCache || {},
          snapshot,
          previousSnapshot
        )
      ],
      [
        "Disk mirror CIDX layout",
        cameraIndexLayoutCacheText(
          cameraIndex.layout || {},
          previousCameraIndex.layout || {},
          cameraIndexCidx.layoutCache || {},
          previousCameraIndexCidx.layoutCache || {},
          snapshot,
          previousSnapshot
        )
      ],
      [
        "CameraIndex pending/materialization",
        cameraIndexPendingMaterializationText(
          hourIndex.delta || {},
          previousHourIndex.delta || {},
          cameraMaterializer,
          previousCameraMaterializer,
          snapshot,
          previousSnapshot
        )
      ],
      [
        "Disk mirror CIDX index",
        cacheStatsText(cameraIndex.index || {}, previousCameraIndex.index || {}, snapshot, previousSnapshot)
      ],
      [
        "Disk mirror CIDX paths",
        cacheStatsText(cameraIndex.paths || {}, previousCameraIndex.paths || {}, snapshot, previousSnapshot)
      ],
      [
        "CameraIndex volumeDelta",
        cacheStatsText(
          cameraIndex.volumeDelta || {},
          previousCameraIndex.volumeDelta || {},
          snapshot,
          previousSnapshot
        )
      ],
      ["Preview index cache", previewIndexCacheText(previewIndex, previousPreviewIndex, snapshot, previousSnapshot)],
      [
        "Preview index paths",
        cacheStatsText(previewIndex.paths || {}, previousPreviewIndex.paths || {}, snapshot, previousSnapshot)
      ],
      ["SegmentIndex live head", segmentIndexLiveHeadText(segmentIndex)],
      [
        "Recording status cache",
        cacheStatsText(
          {
            ...recordingStatus,
            entries: recordingStatus.cacheEntries,
            hits: numberOrNull(recordingStatus.hits) || 0
          },
          {
            ...previousRecordingStatus,
            entries: previousRecordingStatus.cacheEntries,
            hits: numberOrNull(previousRecordingStatus.hits) || 0
          },
          snapshot,
          previousSnapshot
        )
      ],
      ["Recording status build", recordingStatusBuildText(recordingStatus)],
      [
        "Timelapse segments cache",
        cacheStatsText(
          {
            ...timelapseSegments,
            entries: timelapseSegments.cacheEntries,
            hits: numberOrNull(timelapseSegments.hits) || 0
          },
          {
            ...previousTimelapseSegments,
            entries: previousTimelapseSegments.cacheEntries,
            hits: numberOrNull(previousTimelapseSegments.hits) || 0
          },
          snapshot,
          previousSnapshot
        )
      ],
      ["Timelapse segments build", recordingStatusBuildText(timelapseSegments)],
      [
        "Motion timeline cache",
        cacheStatsText(
          {
            ...motionTimeline,
            entries: motionTimeline.cacheEntries,
            hits: numberOrNull(motionTimeline.hits) || 0
          },
          {
            ...previousMotionTimeline,
            entries: previousMotionTimeline.cacheEntries,
            hits: numberOrNull(previousMotionTimeline.hits) || 0
          },
          snapshot,
          previousSnapshot
        )
      ],
      ["Motion timeline build", recordingStatusBuildText(motionTimeline)],
      [
        "Timeline direct cache",
        cacheStatsText(
          {
            ...timelineDirect,
            entries: timelineDirect.cacheEntries,
            hits: numberOrNull(timelineDirect.hits) || 0
          },
          {
            ...previousTimelineDirect,
            entries: previousTimelineDirect.cacheEntries,
            hits: numberOrNull(previousTimelineDirect.hits) || 0
          },
          snapshot,
          previousSnapshot
        )
      ],
      ["Timeline direct build", recordingStatusBuildText(timelineDirect)],
      ["Catalog load", retentionCatalogCacheLoadText(catalog)],
      ["Slow workset loads", retentionCatalogSlowWorksetLoadsText(catalog)],
      ["Catalog prune", retentionCatalogCachePruneText(catalog)]
    ];
  }

  function actualHourStateHeadCacheText(catalogQueue) {
    if (!catalogQueue || typeof catalogQueue !== "object") return "-";
    const liveCache = catalogQueue.hourIndexLiveCache || {};
    return [
      catalogQueue.hourIndexCachePayloadEntries != null
        ? `payload ${formatCount(catalogQueue.hourIndexCachePayloadEntries)} entries`
        : null,
      catalogQueue.hourIndexCacheDeltaEntries != null
        ? `delta ${formatCount(catalogQueue.hourIndexCacheDeltaEntries)} entries`
        : null,
      catalogQueue.hourIndexCacheDeltaPendingCameras != null
        ? `pending ${formatCount(catalogQueue.hourIndexCacheDeltaPendingCameras)} cameras`
        : null,
      catalogQueue.hourIndexCacheDeltaPendingHours != null
        ? `${formatCount(catalogQueue.hourIndexCacheDeltaPendingHours)} hours`
        : null,
      catalogQueue.hourIndexCacheOldestPendingAgeMs != null
        ? `oldest ${formatDurationMsShort(catalogQueue.hourIndexCacheOldestPendingAgeMs)}`
        : null,
      liveCache.payloadEntries != null ? `payload ${formatCount(liveCache.payloadEntries)} entries` : null,
      liveCache.deltaEntries != null ? `delta ${formatCount(liveCache.deltaEntries)} entries` : null,
      liveCache.pendingCameras != null ? `pending ${formatCount(liveCache.pendingCameras)} cameras` : null,
      liveCache.pendingHours != null ? `${formatCount(liveCache.pendingHours)} hours` : null,
      liveCache.oldestMs != null ? `oldest ${formatDurationMsShort(liveCache.oldestMs)}` : null
    ].filter(Boolean).join(" · ") || "not populated yet";
  }

  function actualIndexHidxActualText(actual) {
    if (!actual || typeof actual !== "object" || Object.keys(actual).length === 0) return "not populated yet";
    const hidx = actual.hidxActual || {};
    return [
      `${formatCount(hidx.hours ?? actual.actualHourEntries)} hours`,
      `${formatCount(hidx.deletedHourTombstones || 0)} tombstones`,
      `${formatCount(hidx.segments ?? actual.segmentEntries)} segments`,
      `${formatCount(hidx.presentSegments ?? actual.presentSegments)} present`,
      `${formatCount(hidx.deleteQueuedSegments ?? actual.deleteQueuedSegments)} queued`,
      `${formatCount(hidx.deleteActiveSegments ?? actual.deleteActiveSegments)} active`,
      `${formatCount(hidx.deletedSegments ?? actual.deletedSegments)} deleted`,
      `${formatCount(hidx.deleteFailedSegments ?? actual.deleteFailedSegments)} failed`,
      `${formatCount(hidx.dirtyHours ?? actual.dirtyHidxHours)} dirty`,
      `${formatCount(actual.committedSegments)} committed`,
      hidx.oldestDirtyAgeMs != null
        ? `oldest dirty ${formatDurationMsShort(hidx.oldestDirtyAgeMs)}`
        : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function actualIndexHidxDiskMirrorText(actual) {
    if (!actual || typeof actual !== "object" || Object.keys(actual).length === 0) return "not populated yet";
    const mirror = actual.hidxDiskMirror || {};
    return [
      `${formatCount(mirror.loadedHours || 0)} loaded hours`,
      `${formatCount(mirror.loadedSegments || 0)} loaded segments`,
      formatBytes(mirror.bytes || 0),
      `${formatCount(mirror.hits || 0)} hits`,
      `${formatCount(mirror.misses || 0)} misses`,
      `${formatCount(mirror.fileLoads || 0)} .hidx loads`,
      `${formatCount(mirror.fileLoadFailures || 0)} failures`,
      mirror.oldestLoadedAgeMs != null ? `oldest ${formatDurationMsShort(mirror.oldestLoadedAgeMs)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function actualIndexHidxMaterializerText(actual, queue) {
    if (!actual || typeof actual !== "object" || Object.keys(actual).length === 0) return "not populated yet";
    const mat = actual.hidxMaterializer || {};
    return [
      `${formatCount(mat.pendingDirtyHours || 0)} pending dirty`,
      `${formatCount(mat.reads || 0)} reads`,
      `${formatCount(mat.acks || 0)} acks`,
      `${formatCount(mat.writes || 0)} writes`,
      `${formatCount(mat.skippedNonPrefix || 0)} skipped non-prefix`,
      `${formatCount(mat.skippedMissingSeq || 0)} skipped missing seq`,
      mat.lagMs != null ? `lag ${formatDurationMsShort(mat.lagMs)}` : null,
      `${formatCount(mat.failures || 0)} failures`,
      `${formatCount(actual.deleteQueuedTransitions)} queued transitions`,
      `${formatCount(actual.deleteDoneTransitions)} done transitions`,
      `${formatCount(actual.missingDeleteMarks)} missing marks`,
      `${formatCount(actual.duplicatePlannerSkips)} duplicate skips`,
      queue && queue.actualDeleteSkips != null ? `${formatCount(queue.actualDeleteSkips)} queue skips` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function actualIndexCidxActualText(actual) {
    if (!actual || typeof actual !== "object" || Object.keys(actual).length === 0) return "not populated yet";
    const cidx = actual.cidxActual || {};
    return [
      `${formatCount(cidx.cameras ?? actual.actualCameraEntries)} cameras`,
      `${formatCount(cidx.hourSummaries ?? actual.actualCameraHourEntries)} hour summaries`,
      `${formatCount(cidx.deletedHours || 0)} deleted hours`,
      `${formatCount(cidx.hidxPendingHours ?? actual.hidxPendingCidxHours ?? 0)} HIDX pending`,
      `${formatCount(cidx.hidxMaterializedHours ?? actual.hidxMaterializedCidxHours ?? 0)} HIDX materialized`,
      `${formatCount(cidx.materializableHours ?? actual.materializableCidxHours ?? 0)} materializable`,
      `${formatCount(cidx.dirtyCameras ?? actual.dirtyCidxCameras)} dirty cameras`,
      `${formatCount(cidx.dirtyHours ?? actual.dirtyCidxHours)} dirty hours`,
      cidx.oldestDirtyAgeMs != null ? `oldest dirty ${formatDurationMsShort(cidx.oldestDirtyAgeMs)}` : null,
      `${formatCount(cidx.reads || 0)} reads`
    ].filter(Boolean).join(" · ") || "-";
  }

  function actualIndexCidxDiskMirrorText(actual) {
    if (!actual || typeof actual !== "object" || Object.keys(actual).length === 0) return "not populated yet";
    const mirror = actual.cidxDiskMirror || {};
    return [
      `${formatCount(mirror.loadedCameras || 0)} loaded cameras`,
      `${formatCount(mirror.loadedHours || 0)} loaded hours`,
      formatBytes(mirror.bytes || 0),
      mirror.oldestMaterializedAgeMs != null
        ? `oldest materialized ${formatDurationMsShort(mirror.oldestMaterializedAgeMs)}`
        : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function actualIndexCidxMaterializerText(actual, cameraMaterializer) {
    const materializer = cameraMaterializer || {};
    if (!actual || typeof actual !== "object" || Object.keys(actual).length === 0) return "not populated yet";
    const cidx = actual.cidxMaterializer || {};
    return [
      `${formatCount(cidx.pendingCameras || 0)} pending cameras`,
      `${formatCount(cidx.pendingHours || 0)} pending hours`,
      `${formatCount(cidx.reads || 0)} reads`,
      `${formatCount(cidx.acks || 0)} acks`,
      cidx.lagMs != null ? `native lag ${formatDurationMsShort(cidx.lagMs)}` : null,
      materializer.pending != null ? `${formatCount(materializer.pending)} materializer pending` : null,
      materializer.lagMs != null ? `lag ${formatDurationMsShort(materializer.lagMs)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function actualIndexLegacyText(actual) {
    if (!actual || typeof actual !== "object" || Object.keys(actual).length === 0) return "not populated yet";
    const legacy = actual.legacy || {};
    return [
      `${formatCount(legacy.directHourIndexReads || 0)} HourIndex reads`,
      `${formatCount(legacy.directHourIndexWrites || 0)} HourIndex writes`,
      `${formatCount(legacy.directCameraIndexReads || 0)} CameraIndex reads`,
      `${formatCount(legacy.directCameraIndexWrites || 0)} CameraIndex writes`,
      `${formatCount(legacy.filesystemFallbacks || 0)} filesystem fallbacks`
    ].filter(Boolean).join(" · ") || "-";
  }

  function actualHourStateTailCacheText(queue) {
    if (!queue) return "-";
    const actual = queue.actualDeleteState || {};
    const ttl = actual.ttlMs || {};
    if (Object.keys(actual).length === 0) return "not populated yet";
    return [
      `${formatCount(actual.entries)} entries`,
      `${formatCount(actual.actualHourEntries)} hours`,
      `${formatCount(actual.deleteQueued)} queued`,
      `${formatCount(actual.deleteActive)} active`,
      `${formatCount(actual.deleted)} deleted`,
      `${formatCount(actual.deleteFailed)} failed`,
      `${formatCount(actual.deleteQueuedSegments)} queued segments`,
      `${formatCount(actual.deleteActiveSegments)} active segments`,
      `${formatCount(actual.deletedNotMaterializedSegments)} deleted not materialized`,
      `${formatCount(actual.dirtyHidxHours)} dirty hidx`,
      `${formatCount(actual.dirtyCidxHours)} dirty cidx`,
      queue.actualDeleteSkips != null ? `${formatCount(queue.actualDeleteSkips)} skips` : null,
      ttl.pending != null ? `pending ttl ${formatDurationMsShort(ttl.pending)}` : null,
      ttl.deleted != null ? `deleted ttl ${formatDurationMsShort(ttl.deleted)}` : null,
      ttl.failed != null ? `failed ttl ${formatDurationMsShort(ttl.failed)}` : null,
      actual.oldestChangeAgeMs != null ? `oldest change ${formatDurationMsShort(actual.oldestChangeAgeMs)}` : null,
      actual.oldestActualChangeAgeMs != null
        ? `oldest actual ${formatDurationMsShort(actual.oldestActualChangeAgeMs)}`
        : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function actualCameraStateCacheText(queue, cameraMaterializer) {
    const actual = (queue && queue.actualDeleteState) || {};
    const materializer = cameraMaterializer || {};
    const hasActual = Object.keys(actual).length > 0;
    const hasMaterializer = Object.keys(materializer).length > 0;
    if (!hasActual && !hasMaterializer) return "not populated yet";

    return [
      hasActual ? `${formatCount(actual.actualCameraEntries)} cameras` : null,
      hasActual ? `${formatCount(actual.dirtyCidxHours)} dirty cidx hours` : null,
      materializer.pending != null ? `${formatCount(materializer.pending)} pending` : null,
      materializer.pendingCameras != null ? `${formatCount(materializer.pendingCameras)} pending cameras` : null,
      materializer.pendingUpserts != null ? `${formatCount(materializer.pendingUpserts)} upserts` : null,
      materializer.pendingDeletes != null ? `${formatCount(materializer.pendingDeletes)} deletes` : null,
      materializer.deltaHourSnapshots != null ? `${formatCount(materializer.deltaHourSnapshots)} snapshots` : null,
      materializer.missingHourSummaries != null
        ? `${formatCount(materializer.missingHourSummaries)} missing summaries`
        : null,
      materializer.lastLagMs != null ? `lag ${formatDurationMsShort(materializer.lastLagMs)}` : null,
      materializer.oldestPendingAgeMs != null
        ? `oldest ${formatDurationMsShort(materializer.oldestPendingAgeMs)}`
        : null,
      materializer.materializedCameras != null
        ? `${formatCount(materializer.materializedCameras)} materialized`
        : null,
      materializer.upsertedHours != null ? `${formatCount(materializer.upsertedHours)} hours` : null,
      materializer.failures != null ? `${formatCount(materializer.failures)} failures` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function cidxDirtyJournalCacheText(cameraMaterializer) {
    const materializer = cameraMaterializer || {};
    const flusher = materializer.cidxIntentFlusher || {};
    if (Object.keys(materializer).length === 0 && Object.keys(flusher).length === 0) {
      return "not populated yet";
    }

    return [
      materializer.pending != null ? `${formatCount(materializer.pending)} dirty hours pending` : null,
      materializer.pendingCameras != null ? `${formatCount(materializer.pendingCameras)} cameras` : null,
      materializer.pendingUpserts != null ? `${formatCount(materializer.pendingUpserts)} upserts` : null,
      materializer.pendingDeletes != null ? `${formatCount(materializer.pendingDeletes)} deletes` : null,
      materializer.deltaHourSnapshots != null ? `${formatCount(materializer.deltaHourSnapshots)} snapshots` : null,
      Object.keys(flusher).length > 0 ? retentionCidxIntentFlusherText(flusher) : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function deletePendingJournalCacheText(journal) {
    if (!journal || Object.keys(journal).length === 0) return "not populated yet";
    return [
      journal.enabled === false ? "disabled" : "enabled",
      journal.volumes != null ? `${formatCount(journal.volumes)} volumes` : null,
      journal.records != null ? `${formatCount(journal.records)} records` : null,
      journal.recoveredTasks != null ? `${formatCount(journal.recoveredTasks)} recovered queued` : null,
      journal.recoveredCompletedTasks != null
        ? `${formatCount(journal.recoveredCompletedTasks)} recovered deleted`
        : null,
      journal.restoredQueueTasks != null ? `${formatCount(journal.restoredQueueTasks)} restored queued` : null,
      journal.restoredCompletedTasks != null ? `${formatCount(journal.restoredCompletedTasks)} restored deleted` : null,
      journal.restoredCompletedIndexTombstones != null
        ? `${formatCount(journal.restoredCompletedIndexTombstones)} restored index tombstones`
        : null,
      journal.compacted != null ? `${formatCount(journal.compacted)} compacted` : null,
      journal.errors != null ? `${formatCount(journal.errors)} errors` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function segmentIndexLiveHeadText(stats) {
    if (!stats) return "-";
    if (stats.status === "unavailable") {
      return stats.processModel ? `unavailable · ${stats.processModel}` : "unavailable";
    }
    if (stats.status && stats.status !== "ok") return String(stats.status);

    const entriesTotal = numberOrNull(stats.entriesTotal);
    const pendingTotal = numberOrNull(stats.pendingSegmentPathsTotal);
    const latestLagMax = numberOrNull(stats.latestLagMsMax);
    const latestLagP95 = numberOrNull(stats.latestLagMsP95);
    const shardQueueTotal = numberOrNull(stats.shardQueueTotal);
    const shardQueueMax = numberOrNull(stats.shardQueueMax);

    return [
      entriesTotal != null ? `${formatCount(entriesTotal)} entries` : null,
      stats.cameras != null ? `${formatCount(stats.cameras)} cameras` : null,
      stats.entriesAvg != null ? `avg ${formatNumber(stats.entriesAvg)}` : null,
      stats.entriesP95 != null ? `p95 ${formatCount(stats.entriesP95)}` : null,
      stats.entriesMax != null ? `max ${formatCount(stats.entriesMax)}` : null,
      pendingTotal != null ? `pending paths ${formatCount(pendingTotal)}` : null,
      stats.pendingSegmentPathsMax != null ? `pending max ${formatCount(stats.pendingSegmentPathsMax)}` : null,
      latestLagP95 != null ? `lag p95 ${formatDurationMsShort(latestLagP95)}` : null,
      latestLagMax != null ? `lag max ${formatDurationMsShort(latestLagMax)}` : null,
      stats.memoryBytes != null ? `mem ${formatBytes(stats.memoryBytes)}` : null,
      stats.shardProcessMemoryBytes != null ? `proc ${formatBytes(stats.shardProcessMemoryBytes)}` : null,
      stats.runningShards != null && stats.shardCount != null
        ? `shards ${formatCount(stats.runningShards)} / ${formatCount(stats.shardCount)}`
        : null,
      shardQueueTotal != null || shardQueueMax != null
        ? `queues ${formatCount(shardQueueTotal || 0)} / ${formatCount(shardQueueMax || 0)}`
        : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function recordingStatusBuildText(cache) {
    if (!cache) return "-";
    if (cache.running === false) return "not running";
    return [
      `${formatCount(cache.syncBuilds)} sync builds`,
      cache.syncBuildMsLast != null ? `last ${formatMs(cache.syncBuildMsLast)}` : null,
      cache.syncBuildMsMin != null ? `min ${formatMs(cache.syncBuildMsMin)}` : null,
      cache.syncBuildMsAvg != null ? `avg ${formatMs(cache.syncBuildMsAvg)}` : null,
      cache.syncBuildMsMax != null ? `max ${formatMs(cache.syncBuildMsMax)}` : null,
      cache.syncBuildMsTotal != null ? `total ${formatMs(cache.syncBuildMsTotal)}` : null,
      `${formatCount(cache.failures)} failures`
    ].filter(Boolean).join(" · ") || "-";
  }

  function previewIndexCacheText(cache, previousCache, snapshot, previousSnapshot) {
    if (!cache) return "-";
    if (cache.running === false) return "not running";

    const base = cacheStatsText(cache, previousCache, snapshot, previousSnapshot);
    const pidxOk = numberOrNull(cache.pidxOkEntries);
    const pidxError = numberOrNull(cache.pidxErrorEntries);
    const legacyOk = numberOrNull(cache.legacyOkEntries);
    const legacyError = numberOrNull(cache.legacyErrorEntries);
    const okEntries = numberOrNull(cache.okEntries);
    const errorEntries = numberOrNull(cache.errorEntries);
    const indexEntries = numberOrNull(cache.indexEntries);
    const pathEntries = numberOrNull(cache.pathEntries);

    return [
      base && base !== "-" ? base : null,
      indexEntries != null ? `index ${formatCount(indexEntries)}` : null,
      pidxOk != null || pidxError != null
        ? `pidx ok/error ${formatCount(pidxOk || 0)} / ${formatCount(pidxError || 0)}`
        : null,
      legacyOk != null || legacyError != null
        ? `legacy ok/error ${formatCount(legacyOk || 0)} / ${formatCount(legacyError || 0)}`
        : null,
      okEntries != null || errorEntries != null
        ? `total ok/error ${formatCount(okEntries || 0)} / ${formatCount(errorEntries || 0)}`
        : null,
      pathEntries != null ? `paths ${formatCount(pathEntries)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function cacheStatsText(cache, previousCache, snapshot, previousSnapshot, defaults = {}) {
    if (!cache) return "-";
    const seconds = elapsedSeconds(snapshot, previousSnapshot);
    const entries = numberOrNull(cache.entries ?? cache.cacheEntries ?? defaults.entries);
    const memoryBytes = numberOrNull(cache.memoryBytes ?? defaults.memoryBytes);
    const hits = numberOrNull(cache.hits);
    const misses = numberOrNull(cache.misses);
    const expired = numberOrNull(cache.expired);
    const lookups = numberOrNull(cache.lookups) ?? sumNumbers([hits, misses]);
    const writes = numberOrNull(cache.writes);
    const updates = numberOrNull(cache.updates);
    const readsRate = cacheCounterRate(cache.lookups ?? sumNumbers([cache.hits, cache.misses]), previousCache && (previousCache.lookups ?? sumNumbers([previousCache.hits, previousCache.misses])), seconds);
    const writesRate = cacheCounterRate(cache.writes, previousCache && previousCache.writes, seconds);
    const updatesRate = cacheCounterRate(cache.updates, previousCache && previousCache.updates, seconds);

    return [
      memoryBytes != null ? formatBytes(memoryBytes) : null,
      entries != null ? `${formatCount(entries)} entries` : null,
      cache.hitRatePercent != null ? formatPercent(cache.hitRatePercent) : hitRateText(hits, lookups),
      hits != null ? `${formatCount(hits)} hits` : null,
      misses != null ? `${formatCount(misses)} misses` : null,
      expired != null ? `${formatCount(expired)} expired` : null,
      readsRate != null ? `read ${formatOpsRate(readsRate)}` : null,
      writesRate != null ? `write ${formatOpsRate(writesRate)}` : null,
      updatesRate != null && updatesRate !== writesRate ? `update ${formatOpsRate(updatesRate)}` : null,
      cacheTtlText(cache),
      cacheLimitsText(cache),
      cacheRuntimeText(cache.runtime)
    ].filter(Boolean).join(" · ") || "-";
  }

  function cacheCounterRate(current, previous, seconds) {
    return counterRate(current, previous, seconds);
  }

  function hitRateText(hits, lookups) {
    if (hits == null || lookups == null || lookups <= 0) return null;
    return formatPercent((hits / lookups) * 100);
  }

  function cacheTtlText(cache) {
    const minTtl = numberOrNull(cache.ttlMinMs ?? cache.ttlMs);
    const maxTtl = numberOrNull(cache.ttlMaxMs ?? cache.ttlMs);
    if (minTtl == null && maxTtl == null) return null;
    if (minTtl === maxTtl || maxTtl == null) return `ttl ${formatDurationMsShort(minTtl)}`;
    if (minTtl == null) return `ttl ${formatDurationMsShort(maxTtl)}`;
    return `ttl ${formatDurationMsShort(minTtl)}..${formatDurationMsShort(maxTtl)}`;
  }

  function cacheLimitsText(cache) {
    return [
      cache.maxEntries != null ? `max ${formatCount(cache.maxEntries)}` : null,
      cache.maxBytes != null ? `max ${formatBytes(cache.maxBytes)}` : null
    ].filter(Boolean).join(" / ") || null;
  }

  function cacheRuntimeText(runtime) {
    if (!runtime || typeof runtime !== "object") return null;
    const parts = Object.entries(runtime)
      .filter(([, value]) => value != null)
      .map(([key, value]) => `${key}=${formatCacheRuntimeValue(key, value)}`);
    return parts.length > 0 ? `runtime ${parts.join(", ")}` : null;
  }

  function formatCacheRuntimeValue(key, value) {
    const number = numberOrNull(value);
    if (number == null) return String(value);
    if (/Bytes$/.test(key)) return formatBytes(number);
    if (/Ms$/.test(key)) return formatDurationMsShort(number);
    return formatCount(number);
  }

  function retentionCatalogCacheBucket(cache, bucket) {
    if (!cache) return {};
    if (cache[bucket]) return cache[bucket];
    if (bucket === "camera") {
      return {
        hits: cache.summaryHit,
        misses: cache.summaryMiss,
        expired: cache.summaryExpired
      };
    }
    return {
      hits: cache.hoursLookupHit ?? cache.hoursHit,
      misses: cache.hoursMiss,
      empty: cache.hoursEmpty,
      expired: cache.hoursExpired,
      entriesHit: cache.hoursHit,
      estimatedSavedMsTotal: cache.estimatedSavedMsTotal
    };
  }

  function retentionCatalogCacheBucketText(cache, previousCache, snapshot, previousSnapshot, bucket) {
    if (!cache) return "-";
    const stats = retentionCatalogCacheBucket(cache, bucket);
    const seconds = elapsedSeconds(snapshot, previousSnapshot);
    const previousStats = retentionCatalogCacheBucket(previousCache, bucket);
    const hitsPerMinute =
      seconds == null ? null : perMinuteCounterDelta(stats.hits, previousStats.hits, seconds);
    const missesPerMinute =
      seconds == null ? null : perMinuteCounterDelta(stats.misses, previousStats.misses, seconds);
    const expiredPerMinute =
      seconds == null ? null : perMinuteCounterDelta(stats.expired, previousStats.expired, seconds);
    const emptyPerMinute =
      seconds == null ? null : perMinuteCounterDelta(stats.empty, previousStats.empty, seconds);
    const entriesHitPerMinute =
      seconds == null
        ? null
        : perMinuteCounterDelta(stats.entriesHit, previousStats.entriesHit, seconds);
    const savedMsPerMinute =
      bucket !== "hours" || entriesHitPerMinute == null || cache.loadAvgMs == null
        ? null
        : entriesHitPerMinute * numberOrNull(cache.loadAvgMs);

    return [
      stats.hitRatePercent != null ? formatPercent(stats.hitRatePercent) : null,
      `${formatCount(stats.hits)} hits`,
      `${formatCount(stats.misses)} misses`,
      bucket === "hours" && stats.empty != null ? `${formatCount(stats.empty)} no changes` : null,
      stats.expired != null ? `${formatCount(stats.expired)} expired` : null,
      bucket === "hours" && stats.entriesHit != null
        ? `${formatCount(stats.entriesHit)} served hour entries total`
        : null,
      stats.lookups != null ? `${formatCount(stats.lookups)} lookups` : null,
      hitsPerMinute != null ? `hits ${formatPerMinute(hitsPerMinute)}` : null,
      missesPerMinute != null ? `miss ${formatPerMinute(missesPerMinute)}` : null,
      emptyPerMinute != null ? `no changes ${formatPerMinute(emptyPerMinute)}` : null,
      expiredPerMinute != null ? `expired ${formatPerMinute(expiredPerMinute)}` : null,
      savedMsPerMinute != null ? `saved ${formatMsPerMinute(savedMsPerMinute)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function retentionCatalogCacheLoadText(cache) {
    if (!cache) return "-";
    if (numberOrNull(cache.loadAttempts) === 0) return "not used";
    return [
      `${formatCount(cache.loadOk)} ok`,
      `${formatCount(cache.loadError)} errors`,
      cache.loadAvgMs != null ? `avg ${formatMs(cache.loadAvgMs)}` : null,
      cache.loadLastMs != null ? `last ${formatMs(cache.loadLastMs)}` : null,
      cache.loadMaxMs != null ? `max ${formatMs(cache.loadMaxMs)}` : null,
      cache.loadMsTotal != null ? `total ${formatMs(cache.loadMsTotal)}` : null
    ].filter(Boolean).join(" · ");
  }

  function retentionCatalogSlowWorksetLoadsText(cache) {
    const loads = Array.isArray(cache && cache.slowWorksetLoads) ? cache.slowWorksetLoads : [];
    if (!loads.length) return "none";

    return loads.slice(0, 8).map((load) => {
      const volume = load.volume || load.volumeId || "-";
      const camera = load.camera || "-";
      const reason = load.reason || "-";
      const requested = formatCount(load.requestedHourKeys);
      const cached = formatCount(load.cachedHours);
      const missing = formatCount(load.missingHours);
      const loaded = formatCount(load.loadedHours);
      const ttl = load.ttlLeftMs == null ? null : `ttl ${formatMs(load.ttlLeftMs)}`;
      return [
        `${formatMs(load.loadMs)} ${reason}`,
        `${volume}/${camera}`,
        `req ${requested}`,
        `cached ${cached}`,
        `missing ${missing}`,
        `loaded ${loaded}`,
        ttl
      ].filter(Boolean).join(" ");
    }).join(" · ");
  }

  function retentionCatalogCacheSizeText(cache) {
    if (!cache) return "-";
    return [
      formatBytes(cache.memoryBytes),
      `${formatCount(cache.entries)} live ETS entries`,
      `${formatCount(cache.changedHourEntries ?? cache.hourEntries)} live changed-hour groups`,
      `${formatCount(cache.cameraEntries)} live camera worksets`,
      cache.legacyHourEntries ? `${formatCount(cache.legacyHourEntries)} legacy-hour` : null,
      `${formatCount(cache.knownCameraEntries)} known camera summaries`
    ].filter(Boolean).join(" · ");
  }

  function retentionCatalogCachePruneText(cache) {
    if (!cache) return "-";
    return [
      `expired ${formatCount(cache.prunedExpired)}`,
      `over-limit ${formatCount(cache.prunedOverLimit)}`
    ].join(" · ");
  }

  function perMinuteCounterDelta(current, previous, seconds) {
    const currentNumber = numberOrNull(current);
    const previousNumber = numberOrNull(previous);
    if (currentNumber == null || previousNumber == null || !seconds) return null;
    return Math.max(currentNumber - previousNumber, 0) / seconds * 60;
  }

  function writeQueueIndexText(queue) {
    if (!queue) return "-";
    return [
      `${formatCount(queue.pending)} pending`,
      queue.catalogUpdatesPending != null ? `catalog updates ${formatCount(queue.catalogUpdatesPending)}` : null,
      queue.catalogFlushes != null ? `flushes ${formatCount(queue.catalogFlushes)}` : null
    ].filter(Boolean).join(" · ");
  }

  function writeQueueCatalogHandoffText(writeQueue) {
    if (!writeQueue) return "-";
    return [
      `target mailbox ${writeQueueTargetText(writeQueue.targetBroker)}`,
      `commit ${formatCount(writeQueue.commitQueue && writeQueue.commitQueue.pending)} pending`
    ].join(" · ");
  }

  function writeQueueCatalogBacklogText(queue) {
    if (!queue) return "-";
    return [
      `${formatCount(queue.pending)} total`,
      `${formatCount(queue.queuedPending)} queued`,
      `${formatCount(queue.activeFlushPending)} active flush`
    ].join(" · ");
  }

  function writeQueueCatalogCameraBacklogText(queue) {
    if (!queue) return "-";
    return [
      queue.pendingCameras != null ? `${formatCount(queue.pendingCameras)} cameras` : null,
      queue.activeFlushCameras != null ? `${formatCount(queue.activeFlushCameras)} active cameras` : null,
      queue.catalogFlushPriorityCameras != null && queue.catalogFlushPriorityCameras > 0
        ? `priority ${formatCount(queue.catalogFlushPriorityCameras)}`
        : null,
      queue.priorityFlushRequested ? "priority requested" : null,
      queue.catalogFlushShardMaxCameras != null ? `batch ${formatCount(queue.catalogFlushShardMaxCameras)} cameras` : null
    ].filter(Boolean).join(" · ");
  }

  function writeQueueCatalogFlushStateText(queue) {
    if (!queue) return "-";
    const activeFlushMs = numberOrNull(queue.activeFlushMs) || 0;
    const running = Boolean(queue.flushRunning) || activeFlushMs > 0;
    const queued = numberOrNull(queue.queuedPending) || 0;
    const stateText = running ? `running ${formatMs(activeFlushMs)}` : queued > 0 ? "idle with backlog" : "idle";

    return [
      stateText,
      queue.flushRequested ? "flush requested" : null,
      queue.priorityFlushRequested ? "priority requested" : null,
      queue.catalogFlushDelayMs != null ? `delay ${formatMs(queue.catalogFlushDelayMs)}` : null,
      queue.catalogForceFlushMs != null ? `force ${formatMs(queue.catalogForceFlushMs)}` : null
    ].filter(Boolean).join(" · ");
  }

  function writeQueueCatalogFlushText(queue) {
    if (!queue) return "-";
    return [
      `count ${formatCount(queue.catalogFlushes)}`,
      queue.lastFlushMs != null ? `last ${formatMs(queue.lastFlushMs)}` : null,
      queue.maxFlushMs != null ? `max ${formatMs(queue.maxFlushMs)}` : null,
      queue.flushMsTotal != null ? `total ${formatMs(queue.flushMsTotal)}` : null
    ].filter(Boolean).join(" · ");
  }

  function writeQueueCatalogLockText(queue) {
    if (!queue) return "-";
    return [
      queue.catalogFlushWriteMs != null ? `last ${formatMs(queue.catalogFlushWriteMs)}` : null,
      queue.catalogFlushWriteMaxMs != null ? `max ${formatMs(queue.catalogFlushWriteMaxMs)}` : null,
      queue.catalogFlushLockWaitMs != null ? `lock ${formatMs(queue.catalogFlushLockWaitMs)}` : null,
      queue.catalogFlushLockWaitMaxMs != null ? `lock max ${formatMs(queue.catalogFlushLockWaitMaxMs)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function writeQueueCatalogHandoffTotalsText(queue) {
    if (!queue) return "-";
    return [
      queue.cacheUpdatedCameras != null ? `${formatCount(queue.cacheUpdatedCameras)} camera updates` : null,
      queue.cacheUpdatedHours != null ? `${formatCount(queue.cacheUpdatedHours)} hour updates` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function writeQueueHourIndexLiveCacheText(queue) {
    if (!queue) return "-";
    return [
      queue.hourIndexCachePayloadEntries != null ? `payload ${formatCount(queue.hourIndexCachePayloadEntries)} entries` : null,
      queue.hourIndexCacheDeltaEntries != null ? `delta ${formatCount(queue.hourIndexCacheDeltaEntries)} entries` : null,
      queue.hourIndexCacheDeltaPendingCameras != null ? `pending ${formatCount(queue.hourIndexCacheDeltaPendingCameras)} cameras` : null,
      queue.hourIndexCacheDeltaPendingHours != null ? `${formatCount(queue.hourIndexCacheDeltaPendingHours)} hours` : null,
      queue.hourIndexCacheOldestPendingAgeMs != null ? `oldest ${formatMs(queue.hourIndexCacheOldestPendingAgeMs)}` : null
    ].filter(Boolean).join(" · ") || "-";
  }

  function writeQueueFailuresText(writeQueue) {
    return [
      writeQueue.targetBroker && writeQueue.targetBroker.failures,
      writeQueue.commitQueue && writeQueue.commitQueue.failures,
      writeQueue.indexQueue && writeQueue.indexQueue.failures,
      writeQueue.catalogQueue && writeQueue.catalogQueue.failures
    ]
      .map((value) => numberOrNull(value) || 0)
      .reduce((sum, value) => sum + value, 0)
      .toLocaleString(currentLocale());
  }

  function diagnosticsSection(keyOrTitle, titleOrRows, rowsOrOptions, maybeOptions) {
    const hasExplicitKey = typeof titleOrRows === "string";
    const key = hasExplicitKey ? keyOrTitle : null;
    const title = hasExplicitKey ? titleOrRows : keyOrTitle;
    const rows = hasExplicitKey ? rowsOrOptions : titleOrRows;
    const options = hasExplicitKey ? maybeOptions || {} : rowsOrOptions || {};
    const section = document.createElement("section");
    section.className = "retention-diagnostics-card";
    if (key) section.dataset.diagnosticsSection = key;

    const headingRow = document.createElement("div");
    headingRow.className = "retention-diagnostics-card-head";
    const heading = document.createElement("h3");
    heading.textContent = title;
    headingRow.appendChild(heading);

    if (key && options.autoRefresh) {
      const label = document.createElement("label");
      label.className = "retention-diagnostics-refresh";
      label.title = "Обновлять этот блок каждые 2 секунды";

      const checkbox = document.createElement("input");
      checkbox.type = "checkbox";
      checkbox.dataset.retentionDiagnosticsRefresh = key;
      checkbox.checked = state.retentionDiagnosticsAutoRefresh.keys.has(key);

      const text = document.createElement("span");
      text.textContent = "обновлять";

      label.append(checkbox, text);
      headingRow.appendChild(label);
    }

    section.appendChild(headingRow);

    const list = document.createElement("dl");
    for (const [label, value] of rows) {
      const term = document.createElement("dt");
      term.textContent = label;
      const detail = document.createElement("dd");
      detail.textContent = value == null || value === "" ? "-" : String(value);
      list.append(term, detail);
    }
    section.appendChild(list);
    return section;
  }

  function diagnosticsColumn(...sections) {
    const column = document.createElement("div");
    column.className = "retention-diagnostics-column";
    column.append(...sections.filter(Boolean));
    return column;
  }

  function renderBeamBreakdownNote(message) {
    if (!els.historyBeamBreakdownNote) return;
    if (els.historyBeamBreakdownRefresh) {
      els.historyBeamBreakdownRefresh.disabled =
        state.beamBreakdownLoading || !debugDiagnosticsAvailable(state.latestStatus);
    }

    if (message) {
      setText(els.historyBeamBreakdownNote, message);
      return;
    }

    const profile = state.beamBreakdown || {};
    const rows = Array.isArray(profile.byComponentModule) ? profile.byComponentModule : [];
    const top = rows
      .filter((row) => row && row.componentModule && Number(row.percent) > 0)
      .slice(0, 5)
      .map((row) => `${beamComponentLabel(row.componentModule)} ${formatPercent(row.percent)}`);

    if (top.length === 0) {
      setText(els.historyBeamBreakdownNote, tr("beamReductionsManual", "BEAM reductions: нажмите BEAM profile"));
      return;
    }

    setText(els.historyBeamBreakdownNote, `BEAM reductions: ${top.join(" · ")}`);
  }

  function beamComponentLabel(value) {
    switch (value) {
      case "DVR index/archive":
        return "DVR index/archive";
      case "Playback/API":
        return "Playback/API";
      case "WebRTC/session":
        return "WebRTC/session";
      case "Runtime/config":
        return "Runtime/config";
      case "Metrics/logs":
        return "Metrics/logs";
      case "BEAM runtime":
        return "BEAM runtime";
      default:
        return value || "unknown";
    }
  }

  function historyCpuLayers() {
    return [
      {
        label: "Ingest",
        color: "#e06b2f",
        fillColor: "rgba(224, 107, 47, 0.72)",
        value: historyIngestCpu,
        format: formatPercent
      },
      {
        label: "ONVIF",
        color: "#0891b2",
        fillColor: "rgba(8, 145, 178, 0.42)",
        value: historyOnvifCpu,
        format: formatPercent
      },
      {
        label: "BEAM other",
        color: "#7c5cff",
        fillColor: "rgba(124, 92, 255, 0.52)",
        value: historyBeamOtherCpu,
        format: formatPercent
      },
      {
        label: "nginx",
        color: "#4f9f38",
        fillColor: "rgba(79, 159, 56, 0.42)",
        value: historyNginxCpu,
        format: formatPercent
      },
      {
        label: tr("hostOtherCpu", "Остальной CPU"),
        color: "#8b949e",
        fillColor: "rgba(139, 148, 158, 0.36)",
        value: historyHostOtherCpu,
        format: formatPercent
      }
    ];
  }

  function historyCpuOverlays() {
    return [
      { key: "cpuPercent", label: tr("totalCpu", "CPU всего"), color: "#1f2529", format: formatPercent, lineWidth: 2 },
      { label: tr("service", "Сервис"), color: "#5b84ff", value: historyServiceCpu, format: formatPercent, lineWidth: 2 }
    ];
  }

  function historyCpuBreakdown(row) {
    return {
      total: numberOrNull(row && row.cpuPercent),
      service: historyServiceCpu(row),
      ingest: historyIngestCpu(row),
      onvif: historyOnvifCpu(row),
      beamOther: historyBeamOtherCpu(row),
      nginx: historyNginxCpu(row),
      hostOther: historyHostOtherCpu(row)
    };
  }

  function historyMemoryLayers() {
    return [
      {
        label: "Sesame DVR",
        color: "#5b84ff",
        fillColor: "rgba(91, 132, 255, 0.46)",
        value: historyDvrMemoryPercent,
        format: formatPercent
      },
      {
        label: "Ingest",
        color: "#e06b2f",
        fillColor: "rgba(224, 107, 47, 0.62)",
        value: historyIngestMemoryPercent,
        format: formatPercent
      },
      {
        label: "ONVIF",
        color: "#0891b2",
        fillColor: "rgba(8, 145, 178, 0.42)",
        value: historyOnvifMemoryPercent,
        format: formatPercent
      },
      {
        label: "nginx",
        color: "#4f9f38",
        fillColor: "rgba(79, 159, 56, 0.38)",
        value: historyNginxMemoryPercent,
        format: formatPercent
      },
      {
        label: tr("hostOtherRam", "Остальная RAM"),
        color: "#8b949e",
        fillColor: "rgba(139, 148, 158, 0.34)",
        value: historyHostOtherMemoryPercent,
        format: formatPercent
      }
    ];
  }

  function historyMemoryOverlays() {
    return [
      { key: "memoryPercent", label: tr("totalRam", "RAM всего"), color: "#2aa876", format: formatPercent, lineWidth: 2 }
    ];
  }

  function historyIngestCpu(row) {
    const ingest = numberOrNull(row && row.ingestCpuPercent);
    const total = numberOrNull(row && row.cpuPercent);
    if (ingest == null) return null;
    return total == null ? clamp(ingest, 0, 100) : clamp(ingest, 0, total);
  }

  function historyOnvifCpu(row) {
    const onvif = numberOrNull(row && row.onvifCpuPercent);
    const total = numberOrNull(row && row.cpuPercent);
    if (onvif == null) return null;
    return total == null ? clamp(onvif, 0, 100) : clamp(onvif, 0, total);
  }

  function historyServiceCpu(row) {
    const service = numberOrNull(row && row.serviceCpuPercent);
    if (service != null) return clamp(service, 0, 100);

    const beam = numberOrNull(row && row.beamCpuPercent);
    const ingestProcess = numberOrNull(row && row.ingestProcessCpuPercent);
    const ingest = numberOrNull(row && row.ingestCpuPercent);

    if (beam != null || ingestProcess != null) {
      return clamp(Math.max((beam || 0) + (ingestProcess || 0), ingest || 0), 0, 100);
    }

    return ingest == null ? null : clamp(ingest, 0, 100);
  }

  function historyBeamOtherCpu(row) {
    const beamOther = numberOrNull(row && row.beamOtherCpuPercent);
    if (beamOther != null) return clamp(beamOther, 0, 100);

    const serviceOther = numberOrNull(row && row.serviceOtherCpuPercent);
    if (serviceOther != null) return clamp(serviceOther, 0, 100);

    const service = historyServiceCpu(row);
    const ingest = numberOrNull(row && row.ingestCpuPercent);
    if (service == null) return null;
    return clamp(service - (ingest || 0), 0, 100);
  }

  function historyServiceOtherCpu(row) {
    return historyBeamOtherCpu(row);
  }

  function historyNginxCpu(row) {
    const nginx = numberOrNull(row && row.nginxCpuPercent);
    const total = numberOrNull(row && row.cpuPercent);
    if (nginx == null) return null;
    return total == null ? clamp(nginx, 0, 100) : clamp(nginx, 0, total);
  }

  function historyHostOtherCpu(row) {
    const hostOther = numberOrNull(row && row.hostOtherCpuPercent);
    if (hostOther != null) return clamp(hostOther, 0, 100);

    const total = numberOrNull(row && row.cpuPercent);
    const service = historyServiceCpu(row);
    const nginx = historyNginxCpu(row);
    if (total == null) return null;
    return clamp(total - (service || 0) - (nginx || 0), 0, 100);
  }

  function historyIngestPipelineSeries() {
    return [
      { key: "ingestAvgInputReadMsPerSecond", label: "read", color: "#4f7cff", format: formatMsPerSecond },
      { key: "ingestAvgInputReadCpuMsPerSecond", label: "read cpu", color: "#0f9d58", format: formatMsPerSecond },
      { key: "ingestAvgPacketProcessMsPerSecond", label: "proc", color: "#252a30", format: formatMsPerSecond },
      { key: "ingestAvgPacketProcessCpuMsPerSecond", label: "proc cpu", color: "#d6534a", format: formatMsPerSecond },
      { key: "ingestAvgTimestampNormalizeMsPerSecond", label: "ts", color: "#0f9d58", format: formatMsPerSecond },
      { key: "ingestAvgWritePacketMsPerSecond", label: "mux/write", color: "#e06b2f", format: formatMsPerSecond },
      { key: "ingestAvgArchiveTargetWaitMsPerSecond", label: "broker", color: "#b96500", format: formatMsPerSecond },
      { label: "direct", color: "#7c5cff", value: historyIngestDirectSegmentAvg, format: formatMsPerSecond },
      { key: "ingestAvgBitstreamFilterMsPerSecond", label: "bsf", color: "#007c89", format: formatMsPerSecond },
      { key: "ingestAvgAudioTranscodeMsPerSecond", label: "aac", color: "#d6534a", format: formatMsPerSecond },
      { key: "ingestAvgWebrtcBroadcastMsPerSecond", label: "rtc", color: "#667079", format: formatMsPerSecond }
    ];
  }

  function historyIngestDirectSeries() {
    return [
      { key: "ingestAvgDirectSegmentOpenMsPerSecond", label: "open", color: "#4f7cff", format: formatMsPerSecond },
      { key: "ingestAvgDirectOutputOpenMsPerSecond", label: "out open", color: "#0f9d58", format: formatMsPerSecond },
      { key: "ingestAvgDirectWriteHeaderMsPerSecond", label: "header", color: "#252a30", format: formatMsPerSecond },
      { label: "mux total", color: "#007c89", value: historyIngestDirectMuxTotal, format: formatMsPerSecond },
      { label: "mux self", color: "#0f9d58", value: historyIngestDirectMuxSelf, format: formatMsPerSecond },
      {
        key: "ingestAvgArchiveFmp4DirectMuxMsPerSecond",
        label: "archive mux/stream",
        color: "#e06b2f",
        format: formatMsPerSecond
      },
      {
        key: "ingestAvgArchiveFmp4LiveBufferMuxMsPerSecond",
        label: "live mux/stream",
        color: "#00a0b0",
        format: formatMsPerSecond,
        dash: [5, 4]
      },
      { key: "ingestAvgDirectMuxSingleStreamMsPerSecond", label: "mux1 total", color: "#e06b2f", format: formatMsPerSecond },
      { key: "ingestAvgDirectMuxSingleStreamSelfMsPerSecond", label: "mux1 self", color: "#b96500", format: formatMsPerSecond },
      { key: "ingestAvgDirectMuxSingleStreamCpuMsPerSecond", label: "mux1 cpu", color: "#d6534a", format: formatMsPerSecond },
      { key: "ingestAvgDirectMuxFastMultiStreamMsPerSecond", label: "muxN total", color: "#c1964e", format: formatMsPerSecond },
      { key: "ingestAvgDirectMuxFastMultiStreamSelfMsPerSecond", label: "muxN self", color: "#8b949e", format: formatMsPerSecond },
      { key: "ingestAvgDirectMuxFastMultiStreamCpuMsPerSecond", label: "muxN cpu", color: "#c1964e", format: formatMsPerSecond },
      { key: "ingestAvgDirectMuxReorderFallbackMsPerSecond", label: "fallback total", color: "#d6534a", format: formatMsPerSecond },
      { key: "ingestAvgDirectMuxReorderFallbackSelfMsPerSecond", label: "fallback self", color: "#8b949e", format: formatMsPerSecond },
      { key: "ingestAvgDirectMuxReorderFallbackCpuMsPerSecond", label: "fallback cpu", color: "#8b949e", format: formatMsPerSecond },
      { key: "ingestAvgDirectOutputWriteMsPerSecond", label: "movenc write", color: "#7c5cff", format: formatMsPerSecond },
      {
        key: "ingestAvgDirectOutputWriteSelfMsPerSecond",
        label: "movenc self",
        color: "#805ad5",
        format: formatMsPerSecond,
        dash: [3, 3]
      },
      {
        key: "ingestAvgDirectOutputWriteFileMsPerSecond",
        label: "movenc file",
        color: "#5b84ff",
        format: formatMsPerSecond
      },
      {
        key: "ingestAvgDirectFileWriteMsPerSecond",
        label: "real file",
        color: "#252a30",
        format: formatMsPerSecond,
        dash: [6, 3]
      },
      {
        key: "ingestAvgDirectOutputWriteGatewayWaitMsPerSecond",
        label: "gateway wait",
        color: "#b96500",
        format: formatMsPerSecond,
        dash: [2, 4]
      },
      {
        key: "ingestAvgArchiveFmp4DirectWriteMsPerSecond",
        label: "archive write/stream",
        color: "#5b84ff",
        format: formatMsPerSecond
      },
      {
        key: "ingestAvgArchiveFmp4DirectRealFileWriteMsPerSecond",
        label: "archive real file/stream",
        color: "#252a30",
        format: formatMsPerSecond,
        dash: [6, 3]
      },
      {
        key: "ingestAvgArchiveFmp4LiveBufferWriteMsPerSecond",
        label: "live write/stream",
        color: "#7c5cff",
        format: formatMsPerSecond,
        dash: [4, 4]
      },
      {
        key: "ingestAvgArchiveFmp4LiveBufferRealFileWriteMsPerSecond",
        label: "live real file/stream",
        color: "#667079",
        format: formatMsPerSecond,
        dash: [6, 3]
      },
      { key: "ingestAvgDirectOutputWriteCpuMsPerSecond", label: "movenc cpu", color: "#252a30", format: formatMsPerSecond },
      { key: "ingestAvgDirectWriteTrailerMsPerSecond", label: "trailer", color: "#667079", format: formatMsPerSecond },
      { key: "ingestAvgDirectMp4PatchMsPerSecond", label: "patch", color: "#c1964e", format: formatMsPerSecond },
      { key: "ingestAvgDirectTfdtPatchMsPerSecond", label: "tfdt", color: "#d69e2e", format: formatMsPerSecond },
      { key: "ingestAvgDirectVideoTimelinePatchMsPerSecond", label: "video patch", color: "#b7791f", format: formatMsPerSecond },
      { key: "ingestAvgDirectContinuousTimelinePatchMsPerSecond", label: "timeline", color: "#805ad5", format: formatMsPerSecond },
      { key: "ingestAvgDirectRenameMsPerSecond", label: "rename", color: "#8b949e", format: formatMsPerSecond }
    ];
  }

  function historyIngestDirectTooltipSeries() {
    return [
      {
        key: "ingestArchiveFmp4DirectStreams",
        label: "archive streams",
        color: "#e06b2f",
        format: formatCount,
        marker: false,
        tooltipSortValue: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferStreams",
        label: "live streams",
        color: "#00a0b0",
        format: formatCount,
        marker: false,
        tooltipSortValue: false
      },
      {
        key: "ingestArchiveFmp4DirectMuxTotalMsPerSecond",
        label: "archive mux total",
        color: "#e06b2f",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferMuxTotalMsPerSecond",
        label: "live mux total",
        color: "#00a0b0",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4DirectWriteTotalMsPerSecond",
        label: "archive write total",
        color: "#5b84ff",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4DirectWriteSelfTotalMsPerSecond",
        label: "archive self total",
        color: "#805ad5",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4DirectWriteFileTotalMsPerSecond",
        label: "archive movenc file",
        color: "#5b84ff",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4DirectWriteGatewayWaitTotalMsPerSecond",
        label: "archive gateway wait",
        color: "#b96500",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4DirectRealFileWriteTotalMsPerSecond",
        label: "archive real file",
        color: "#252a30",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4DirectRealFileWriteCallsPerSecond",
        label: "archive real writes",
        color: "#252a30",
        format: formatOpsRate,
        marker: false
      },
      {
        key: "ingestArchiveFmp4DirectRealFileWriteBytesPerSecond",
        label: "archive real bytes",
        color: "#252a30",
        scale: bytesToMb,
        format: formatRate,
        marker: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferWriteTotalMsPerSecond",
        label: "live write total",
        color: "#7c5cff",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferWriteSelfTotalMsPerSecond",
        label: "live self total",
        color: "#805ad5",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferWriteFileTotalMsPerSecond",
        label: "live movenc file",
        color: "#5b84ff",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferWriteGatewayWaitTotalMsPerSecond",
        label: "live gateway wait",
        color: "#b96500",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferRealFileWriteTotalMsPerSecond",
        label: "live real file",
        color: "#667079",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferRealFileWriteCallsPerSecond",
        label: "live real writes",
        color: "#667079",
        format: formatOpsRate,
        marker: false
      },
      {
        key: "ingestArchiveFmp4LiveBufferRealFileWriteBytesPerSecond",
        label: "live real bytes",
        color: "#667079",
        scale: bytesToMb,
        format: formatRate,
        marker: false
      },
      {
        key: "ingestDirectIoGatewayWriteWaitMsPerSecond",
        label: "gateway write wait total",
        color: "#b96500",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "ingestDirectIoGatewayWriteWaitsPerSecond",
        label: "gateway write waits",
        color: "#b96500",
        format: formatOpsRate,
        marker: false
      },
      {
        key: "ingestAvgDirectOutputWriteAvioCallbacksPerSecond",
        label: "avio cb/stream",
        color: "#8b949e",
        format: formatOpsRate,
        marker: false
      },
      {
        key: "ingestAvgDirectOutputWriteAvioBytesPerSecond",
        label: "avio bytes/stream",
        color: "#2aa876",
        scale: bytesToMb,
        format: formatRate,
        marker: false
      },
      {
        key: "ingestAvgDirectOutputWriteAvioAvgBytes",
        label: "avio avg bytes",
        color: "#8b949e",
        format: formatBytes,
        marker: false,
        tooltipSortValue: false
      },
      {
        key: "ingestAvgDirectOutputWriteAvioCallbacksPerCall",
        label: "avio cb/call",
        color: "#8b949e",
        format: formatNumber,
        marker: false,
        tooltipSortValue: false
      },
      {
        key: "ingestAvgDirectOutputWriteSlowCallsPerSecond",
        label: "slow calls/stream",
        color: "#d6534a",
        format: formatOpsRate,
        marker: false
      },
      {
        key: "ingestDirectOutputWriteMaxMs",
        label: "max write call",
        color: "#d6534a",
        format: formatMs,
        marker: false
      },
      {
        key: "ingestDirectOutputWriteP95Ms",
        label: "p95 write call",
        color: "#b96500",
        format: formatMs,
        marker: false
      }
    ];
  }

  function historyIngestDirectMuxTotal(row) {
    return (
      numberOrNull(row && row.ingestAvgDirectMuxTotalMsPerSecond) ??
      numberOrNull(row && row.ingestAvgDirectReorderMsPerSecond)
    );
  }

  function historyIngestDirectMuxSelf(row) {
    const explicit = numberOrNull(row && row.ingestAvgDirectMuxSelfMsPerSecond);
    if (explicit != null) return explicit;

    const total = historyIngestDirectMuxTotal(row);
    const write = numberOrNull(row && row.ingestAvgDirectOutputWriteMsPerSecond);
    if (total == null || write == null) return null;
    return Math.max(total - write, 0);
  }

  function historyCatalogFlushPressureSeries() {
    return [
      { key: "writeQueueCatalogFlushLockWaitMsPerSecond", label: "Lock wait", color: "#b96500", format: formatMsPerSecond },
      { key: "writeQueueCatalogFlushWriteMsPerSecond", label: "Flush write", color: "#5b84ff", format: formatMsPerSecond },
      { key: "writeQueueCatalogCameraIndexMsPerSecond", label: "CameraIndex", color: "#2aa876", format: formatMsPerSecond },
      { key: "writeQueueCatalogVolumeIndexMsPerSecond", label: "VolumeIndex", color: "#7c5cff", format: formatMsPerSecond }
    ];
  }

  function historyCatalogFlushQueueSeries() {
    return [
      { key: "writeQueueCatalogPending", label: "Catalog pending", color: "#8b949e", format: formatCount },
      { key: "writeQueueCatalogQueuedPending", label: "Queued pending", color: "#5b84ff", format: formatCount },
      { key: "writeQueueIndexPending", label: "Index pending", color: "#7c5cff", format: formatCount },
      { key: "cameraIndexCidxNativePendingGroups", label: "Native CIDX groups", color: "#2aa876", format: formatCount },
      { key: "cameraIndexCidxNativePendingHours", label: "Native CIDX hours", color: "#b96500", format: formatCount, dash: [5, 4] },
      { key: "writeQueueCatalogActiveFlushPending", label: "Active flush", color: "#2aa876", format: formatCount, dash: [6, 4] }
    ];
  }

  function historyIndexMaterializationLagSeries() {
    return [
      {
        key: "indexMaterializationLagHourMs",
        label: "HourIndex disk flush",
        color: "#5b84ff",
        fillColor: "rgba(91, 132, 255, 0.48)",
        format: formatMaterializationLag
      },
      {
        key: "indexMaterializationLagCameraMs",
        label: "CameraIndex disk flush",
        color: "#2aa876",
        fillColor: "rgba(42, 168, 118, 0.46)",
        format: formatMaterializationLag
      },
      {
        key: "indexMaterializationLagVolumeMs",
        label: "VolumeIndex disk flush",
        color: "#7c5cff",
        fillColor: "rgba(124, 92, 255, 0.42)",
        format: formatMaterializationLag
      }
    ];
  }

  function historyIndexMaterializationLagOverlays() {
    return [
      {
        key: "indexMaterializationLagTotalMs",
        label: "disk flush lag",
        color: "#1f2529",
        format: formatMaterializationLag,
        lineWidth: 2
      }
    ];
  }

  function historyDiskIoThroughputSeries() {
    return [
      {
        value: diskIoArchiveWriteRate,
        label: "archive write",
        color: "#5b84ff",
        scale: bytesToMb,
        format: formatRate
      },
      {
        value: diskIoPhysicalDeleteRate,
        label: "physical delete bytes",
        color: "#e06b2f",
        scale: bytesToMb,
        format: formatRate
      },
      {
        value: diskIoAccountedDeleteRate,
        label: "accounted delete bytes",
        color: "#d6534a",
        scale: bytesToMb,
        format: formatRate,
        dash: [6, 4]
      },
      {
        key: "diskIoLiveBufferDeleteBytesPerSecond",
        label: "live-buffer delete",
        color: "#805ad5",
        scale: bytesToMb,
        format: formatRate,
        dash: [3, 3]
      }
    ];
  }

  function historyDiskIoOpsSeries() {
    return [
      {
        key: "diskIoArchiveWriteFilesPerSecond",
        label: "archive files",
        color: "#5b84ff",
        format: formatOpsRate
      },
      {
        key: "diskIoIndexHourOpsPerSecond",
        label: "hour index",
        color: "#4f7cff",
        format: formatOpsRate
      },
      {
        key: "diskIoCatalogCameraOpsPerSecond",
        label: "camera index",
        color: "#2aa876",
        format: formatOpsRate
      },
      {
        key: "diskIoCatalogVolumeOpsPerSecond",
        label: "volume index",
        color: "#7c5cff",
        format: formatOpsRate
      },
      {
        key: "diskIoRetentionOpsPerSecond",
        label: "retention index",
        color: "#b96500",
        format: formatOpsRate
      },
      {
        key: "diskIoCameraIndexMaterializerOpsPerSecond",
        label: "camera mat writes",
        color: "#1f9d7a",
        format: formatOpsRate
      },
      {
        key: "diskIoVolumeIndexMaterializerOpsPerSecond",
        label: "volume mat writes",
        color: "#8e61d9",
        format: formatOpsRate
      },
      {
        key: "diskIoDeleteFilesPerSecond",
        label: "delete files",
        color: "#e06b2f",
        format: formatOpsRate
      },
      {
        key: "diskIoDeleteDirsPerSecond",
        label: "delete dirs",
        color: "#d6534a",
        format: formatOpsRate,
        dash: [5, 4]
      },
      {
        key: "diskIoLiveBufferDeleteFilesPerSecond",
        label: "live-buffer files",
        color: "#805ad5",
        format: formatOpsRate,
        dash: [3, 3]
      },
      {
        key: "diskIoLiveBufferDeleteDirsPerSecond",
        label: "live-buffer dirs",
        color: "#b7791f",
        format: formatOpsRate,
        dash: [2, 4]
      }
    ];
  }

  function historyDiskIoIndexRunSeries() {
    return [
      {
        key: "diskIoIndexHourRunMsPerSecond",
        avgKey: "diskIoIndexHourAvgRunMs",
        label: "hour index",
        color: "#4f7cff",
        format: formatMsPerSecond
      },
      {
        key: "diskIoCatalogCameraRunMsPerSecond",
        avgKey: "diskIoCatalogCameraAvgRunMs",
        label: "camera index",
        color: "#2aa876",
        format: formatMsPerSecond
      },
      {
        key: "diskIoCameraIndexMaterializerRunMsPerSecond",
        avgKey: "diskIoCameraIndexMaterializerAvgRunMs",
        label: "camera mat",
        color: "#1f9d7a",
        format: formatMsPerSecond
      },
      {
        key: "diskIoCatalogVolumeRunMsPerSecond",
        avgKey: "diskIoCatalogVolumeAvgRunMs",
        label: "volume index",
        color: "#7c5cff",
        format: formatMsPerSecond
      },
      {
        key: "diskIoVolumeIndexMaterializerRunMsPerSecond",
        avgKey: "diskIoVolumeIndexMaterializerAvgRunMs",
        label: "volume mat",
        color: "#8e61d9",
        format: formatMsPerSecond
      },
      {
        key: "diskIoRetentionRunMsPerSecond",
        avgKey: "diskIoRetentionAvgRunMs",
        label: "retention index",
        color: "#b96500",
        format: formatMsPerSecond
      }
    ];
  }

  function historyKernelIoSeries() {
    return [
      { key: "kernelIoDirtyBytes", label: "dirty", color: "#5b84ff", scale: bytesToMb, format: formatBytes },
      {
        key: "kernelIoWritebackBytes",
        label: "writeback",
        color: "#e06b2f",
        scale: bytesToMb,
        format: formatBytes
      },
      {
        key: "kernelIoWritebackTmpBytes",
        label: "writeback tmp",
        color: "#b96500",
        scale: bytesToMb,
        format: formatBytes,
        dash: [5, 4]
      },
      { key: "kernelIoMaxWriteAwaitMs", label: "max w_await", color: "#d6534a", format: formatMs },
      { key: "kernelIoMaxAquSz", label: "max aqu-sz", color: "#2aa876", format: formatNumber, dash: [3, 3] },
      { key: "kernelIoMaxUtilPercent", label: "max util", color: "#7c5cff", format: formatPercent, dash: [2, 4] }
    ];
  }

  function historyKernelIoTooltipSeries() {
    return [
      {
        key: "kernelIoWriteBytesPerSecond",
        label: "kernel write",
        color: "#5b84ff",
        scale: bytesToMb,
        format: formatRate,
        marker: false
      },
      {
        key: "kernelIoWritesPerSecond",
        label: "kernel writes",
        color: "#8b949e",
        format: formatOpsRate,
        marker: false
      },
      {
        key: "kernelIoNrDirtiedPerSecond",
        label: "nr dirtied",
        color: "#2aa876",
        format: (value) => `${formatNumber(value)} pages/s`,
        marker: false
      },
      {
        key: "kernelIoNrWrittenPerSecond",
        label: "nr written",
        color: "#b96500",
        format: (value) => `${formatNumber(value)} pages/s`,
        marker: false
      },
      {
        key: "kernelIoPressureSomeMsPerSecond",
        label: "io pressure some",
        color: "#d6534a",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "kernelIoPressureFullMsPerSecond",
        label: "io pressure full",
        color: "#805ad5",
        format: formatMsPerSecond,
        marker: false
      },
      {
        key: "kernelIoPressureVolumes",
        label: "pressure volumes",
        color: "#8b949e",
        format: formatCount,
        marker: false,
        tooltipSortValue: false
      }
    ];
  }

  function historyHourIndexHidxSeries() {
    return [
      {
        key: "hourIndexHidxAppendCommitOpsPerSecond",
        avgKey: "hourIndexHidxAppendCommitAvgMs",
        label: "append commit",
        color: "#7c5cff",
        format: formatOpsRate
      },
      {
        key: "hourIndexHidxNativeCommitOpsPerSecond",
        avgKey: "hourIndexHidxNativeCommitAvgMs",
        label: "native commit",
        color: "#2aa876",
        format: formatOpsRate,
        dash: [2, 3]
      },
      {
        key: "hourIndexHidxNativeCreateOpsPerSecond",
        avgKey: "hourIndexHidxNativeCreateAvgMs",
        label: "native create",
        color: "#1f9d7a",
        format: formatOpsRate,
        dash: [4, 2]
      },
      {
        key: "hourIndexHidxAppendOpsPerSecond",
        avgKey: "hourIndexHidxAppendAvgMs",
        label: "append",
        color: "#5b84ff",
        format: formatOpsRate
      },
      {
        key: "hourIndexHidxHeaderPatchOpsPerSecond",
        avgKey: "hourIndexHidxHeaderPatchAvgMs",
        label: "header patch",
        color: "#2aa876",
        format: formatOpsRate
      },
      {
        key: "hourIndexHidxNativeHeaderPatchOpsPerSecond",
        avgKey: "hourIndexHidxNativeHeaderPatchAvgMs",
        label: "native header patch",
        color: "#38a169",
        format: formatOpsRate,
        dash: [6, 3]
      },
      {
        key: "hourIndexHidxNativePrefixTrimOpsPerSecond",
        avgKey: "hourIndexHidxNativePrefixTrimAvgMs",
        label: "native prefix trim",
        color: "#00a3a3",
        format: formatOpsRate,
        dash: [2, 5]
      },
      {
        key: "hourIndexHidxNativeQueueEnqueueCallsPerSecond",
        label: "hidx queue enqueue",
        color: "#c69026",
        format: formatOpsRate,
        dash: [1, 3]
      },
      {
        key: "hourIndexHidxNativeQueueFlushCallsPerSecond",
        label: "hidx queue flush",
        color: "#8b5cf6",
        format: formatOpsRate,
        dash: [4, 4]
      },
      {
        key: "hourIndexHidxRewriteOpsPerSecond",
        avgKey: "hourIndexHidxRewriteAvgMs",
        label: "rewrite",
        color: "#e06b2f",
        format: formatOpsRate
      },
      {
        key: "hourIndexHidxFallbackRewriteOpsPerSecond",
        label: "fallback rewrite",
        color: "#d6534a",
        format: formatOpsRate,
        dash: [5, 4]
      },
      {
        key: "hourIndexHidxNativeQueueFailedGroupsPerSecond",
        label: "hidx queue failures",
        color: "#b91c1c",
        format: formatOpsRate,
        dash: [2, 2]
      }
    ];
  }

  function historyCameraIndexCidxSeries() {
    return [
      {
        key: "cameraIndexCidxNativeWrittenPatchesPerSecond",
        label: "written patches",
        color: "#2aa876",
        format: formatOpsRate
      },
      {
        key: "cameraIndexCidxNativeReceivedIntentsPerSecond",
        label: "received intents",
        color: "#b96500",
        format: formatOpsRate
      },
      {
        key: "cameraIndexCidxNativeReplacedIntentsPerSecond",
        label: "coalesced intents",
        color: "#a475ff",
        format: formatOpsRate,
        dash: [5, 4]
      },
      {
        key: "cameraIndexCidxNativeFlushesPerSecond",
        avgKey: "cameraIndexCidxNativeAvgFlushMs",
        label: "native batches",
        color: "#5b84ff",
        format: formatOpsRate
      },
      {
        key: "cameraIndexCidxRewriteOpsPerSecond",
        avgKey: "cameraIndexCidxRewriteAvgMs",
        label: "rewrite",
        color: "#e06b2f",
        format: formatOpsRate
      },
      {
        key: "cameraIndexCidxLoadOpsPerSecond",
        avgKey: "cameraIndexCidxLoadAvgMs",
        label: "load",
        color: "#5b84ff",
        format: formatOpsRate
      },
      {
        key: "cameraIndexCidxFallbackRewriteOpsPerSecond",
        label: "fallback rewrite",
        color: "#d6534a",
        format: formatOpsRate,
        dash: [5, 4]
      },
      {
        key: "cameraIndexCidxNativeErrorsPerSecond",
        label: "native errors",
        color: "#1f2937",
        format: formatOpsRate,
        dash: [2, 4]
      }
    ];
  }

  function historyDiskIoPressureSeries() {
    return [
      { key: "diskIoActive", label: "active", color: "#2aa876", format: formatCount },
      { key: "diskIoQueued", label: "queued", color: "#b96500", format: formatCount },
      {
        key: "diskIoArchivePressureVolumes",
        label: "pressure volumes",
        color: "#5b84ff",
        format: formatCount
      },
      {
        key: "diskIoArchivePressureThrottled",
        label: "throttled",
        color: "#d6534a",
        format: formatCount,
        dash: [5, 4]
      }
    ];
  }

  function historyDiskIoThroughputNote(row) {
    return historySeriesNote(row, historyDiskIoThroughputSeries());
  }

  function historyDiskIoOpsNote(row) {
    return historySeriesNote(row, historyDiskIoOpsSeries());
  }

  function historyDiskIoIndexRunNote(row) {
    const parts = historyDiskIoIndexRunSeries()
      .map((item) => {
        const value = chartRawValue(row || {}, item);
        const avg = row ? numberOrNull(row[item.avgKey]) : null;
        const hasValue = Number.isFinite(value);
        if (!hasValue && avg == null) return null;

        const fragments = [];
        if (hasValue) fragments.push(formatMsPerSecond(value));
        if (avg != null) fragments.push(`avg ${formatMs(avg)}`);
        return `${item.label} ${fragments.join(" · ")}`;
      })
      .filter(Boolean);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function historyKernelIoNote(row) {
    if (!row) return "-";

    const parts = [];
    const dirty = numberOrNull(row.kernelIoDirtyBytes);
    const writeback = numberOrNull(row.kernelIoWritebackBytes);
    const tmp = numberOrNull(row.kernelIoWritebackTmpBytes);
    const write = numberOrNull(row.kernelIoWriteBytesPerSecond);
    const writes = numberOrNull(row.kernelIoWritesPerSecond);
    const awaitMs = numberOrNull(row.kernelIoMaxWriteAwaitMs);
    const aqu = numberOrNull(row.kernelIoMaxAquSz);
    const util = numberOrNull(row.kernelIoMaxUtilPercent);
    const some = numberOrNull(row.kernelIoPressureSomeMsPerSecond);
    const full = numberOrNull(row.kernelIoPressureFullMsPerSecond);
    const volumes = numberOrNull(row.kernelIoPressureVolumes);

    if (dirty != null) parts.push(`dirty ${formatBytes(dirty)}`);
    if (writeback != null) parts.push(`writeback ${formatBytes(writeback)}`);
    if (tmp != null && tmp > 0) parts.push(`tmp ${formatBytes(tmp)}`);
    if (write != null) parts.push(`write ${formatRate(write)}`);
    if (writes != null) parts.push(`${formatOpsRate(writes)}`);
    if (awaitMs != null) parts.push(`w_await ${formatMs(awaitMs)}`);
    if (aqu != null) parts.push(`aqu ${formatNumber(aqu)}`);
    if (util != null) parts.push(`util ${formatPercent(util)}`);
    if (some != null && some > 0) parts.push(`psi some ${formatMsPerSecond(some)}`);
    if (full != null && full > 0) parts.push(`psi full ${formatMsPerSecond(full)}`);
    if (volumes != null) parts.push(`pressure volumes ${formatCount(volumes)}`);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function historyIndexFormatNote(row, series) {
    const parts = series
      .map((item) => {
        const value = chartRawValue(row || {}, item);
        const avg = item.avgKey ? numberOrNull(row && row[item.avgKey]) : null;
        const hasValue = Number.isFinite(value);
        if (!hasValue && avg == null) return null;

        const fragments = [];
        if (hasValue) fragments.push(formatOpsRate(value));
        if (avg != null) fragments.push(`avg ${formatMs(avg)}`);
        return `${item.label} ${fragments.join(" · ")}`;
      })
      .filter(Boolean);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function historyDiskIoPressureNote(row) {
    return historySeriesNote(row, historyDiskIoPressureSeries());
  }

  function historyDiskIoIndexOpsRate(row) {
    return sumNumbers([
      row && row.diskIoIndexHourOpsPerSecond,
      row && row.diskIoCatalogCameraOpsPerSecond,
      row && row.diskIoCatalogVolumeOpsPerSecond,
      row && row.diskIoRetentionOpsPerSecond,
      row && row.diskIoCameraIndexMaterializerOpsPerSecond,
      row && row.diskIoVolumeIndexMaterializerOpsPerSecond
    ]);
  }

  function historyDiskIoIndexRunMsRate(row) {
    return sumNumbers([
      row && row.diskIoIndexHourRunMsPerSecond,
      row && row.diskIoCatalogCameraRunMsPerSecond,
      row && row.diskIoCatalogVolumeRunMsPerSecond,
      row && row.diskIoRetentionRunMsPerSecond,
      row && row.diskIoCameraIndexMaterializerRunMsPerSecond,
      row && row.diskIoVolumeIndexMaterializerRunMsPerSecond
    ]);
  }

  function historyDiskIoIndexAvgRunMs(row) {
    const totalRun = historyDiskIoIndexRunMsRate(row);
    const totalOps = historyDiskIoIndexOpsRate(row);
    if (totalRun == null || totalOps == null || totalOps <= 0) return null;
    return totalRun / totalOps;
  }

  function historyIngestDirectSegmentAvg(row) {
    return sumNumbers([
      row && row.ingestAvgDirectSegmentOpenMsPerSecond,
      row && row.ingestAvgDirectSegmentCloseMsPerSecond
    ]);
  }

  function historyIngestPipelineNote(row) {
    const parts = [];
    const seriesNote = historySeriesNote(row, historyIngestPipelineSeries());
    const readCallDetail = historyIngestReadCallDetail(row);

    if (seriesNote && seriesNote !== "-") parts.push(seriesNote);
    if (readCallDetail && readCallDetail !== "-") parts.push(readCallDetail);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function historyIngestReadCallDetail(row) {
    if (!row) return "-";

    const parts = [];
    const avgCalls = numberOrNull(row.ingestAvgInputReadCallsPerSecond);
    const packetsPerCall = numberOrNull(row.ingestInputReadPacketsPerCall);
    const emptyPerCall = numberOrNull(row.ingestInputReadEmptyPerCall);
    const errorsPerCall = numberOrNull(row.ingestInputReadErrorsPerCall);
    const cpuPerCall = numberOrNull(row.ingestInputReadCpuMsPerCall);

    if (avgCalls != null) parts.push(`read avg ${formatNumber(avgCalls)}/s`);
    if (packetsPerCall != null) parts.push(`${formatNumber(packetsPerCall)} pkt/call`);
    if (emptyPerCall != null) parts.push(`${formatNumber(emptyPerCall)} empty/call`);
    if (errorsPerCall != null) parts.push(`${formatNumber(errorsPerCall)} err/call`);
    if (cpuPerCall != null) parts.push(`${formatNumber(cpuPerCall)} ms/call`);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function historyIngestDirectNote(row) {
    const parts = [];
    const seriesNote = historySeriesNote(row, historyIngestDirectSeries());
    const totalsNote = historyIngestDirectModeTotalsNote(row);

    if (seriesNote && seriesNote !== "-") parts.push(seriesNote);
    if (totalsNote && totalsNote !== "-") parts.push(totalsNote);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function historyIngestDirectModeTotalsNote(row) {
    if (!row) return "-";

    const parts = [];
    const archiveStreams = numberOrNull(row.ingestArchiveFmp4DirectStreams);
    const liveStreams = numberOrNull(row.ingestArchiveFmp4LiveBufferStreams);
    const archiveMuxTotal = numberOrNull(row.ingestArchiveFmp4DirectMuxTotalMsPerSecond);
    const liveMuxTotal = numberOrNull(row.ingestArchiveFmp4LiveBufferMuxTotalMsPerSecond);
    const archiveWriteTotal = numberOrNull(row.ingestArchiveFmp4DirectWriteTotalMsPerSecond);
    const liveWriteTotal = numberOrNull(row.ingestArchiveFmp4LiveBufferWriteTotalMsPerSecond);
    const archiveWriteSelfTotal = numberOrNull(row.ingestArchiveFmp4DirectWriteSelfTotalMsPerSecond);
    const archiveWriteFileTotal = numberOrNull(row.ingestArchiveFmp4DirectWriteFileTotalMsPerSecond);
    const archiveWriteGatewayTotal = numberOrNull(row.ingestArchiveFmp4DirectWriteGatewayWaitTotalMsPerSecond);
    const archiveRealFileTotal = numberOrNull(row.ingestArchiveFmp4DirectRealFileWriteTotalMsPerSecond);
    const archiveRealFileCalls = numberOrNull(row.ingestArchiveFmp4DirectRealFileWriteCallsPerSecond);
    const liveWriteSelfTotal = numberOrNull(row.ingestArchiveFmp4LiveBufferWriteSelfTotalMsPerSecond);
    const liveWriteFileTotal = numberOrNull(row.ingestArchiveFmp4LiveBufferWriteFileTotalMsPerSecond);
    const liveWriteGatewayTotal = numberOrNull(row.ingestArchiveFmp4LiveBufferWriteGatewayWaitTotalMsPerSecond);
    const liveRealFileTotal = numberOrNull(row.ingestArchiveFmp4LiveBufferRealFileWriteTotalMsPerSecond);
    const liveRealFileCalls = numberOrNull(row.ingestArchiveFmp4LiveBufferRealFileWriteCallsPerSecond);

    if (archiveStreams != null) parts.push(`archive streams ${formatCount(archiveStreams)}`);
    if (liveStreams != null) parts.push(`live streams ${formatCount(liveStreams)}`);
    if (archiveMuxTotal != null) parts.push(`archive mux total ${formatMsPerSecond(archiveMuxTotal)}`);
    if (liveMuxTotal != null) parts.push(`live mux total ${formatMsPerSecond(liveMuxTotal)}`);
    if (archiveWriteTotal != null) parts.push(`archive write total ${formatMsPerSecond(archiveWriteTotal)}`);
    if (archiveWriteSelfTotal != null) parts.push(`archive self total ${formatMsPerSecond(archiveWriteSelfTotal)}`);
    if (archiveWriteFileTotal != null) parts.push(`archive movenc file total ${formatMsPerSecond(archiveWriteFileTotal)}`);
    if (archiveWriteGatewayTotal != null) parts.push(`archive gateway total ${formatMsPerSecond(archiveWriteGatewayTotal)}`);
    if (archiveRealFileTotal != null) parts.push(`archive real file total ${formatMsPerSecond(archiveRealFileTotal)}`);
    if (archiveRealFileCalls != null) parts.push(`archive real writes ${formatNumber(archiveRealFileCalls)}/s`);
    if (liveWriteTotal != null) parts.push(`live write total ${formatMsPerSecond(liveWriteTotal)}`);
    if (liveWriteSelfTotal != null) parts.push(`live self total ${formatMsPerSecond(liveWriteSelfTotal)}`);
    if (liveWriteFileTotal != null) parts.push(`live movenc file total ${formatMsPerSecond(liveWriteFileTotal)}`);
    if (liveWriteGatewayTotal != null) parts.push(`live gateway total ${formatMsPerSecond(liveWriteGatewayTotal)}`);
    if (liveRealFileTotal != null) parts.push(`live real file total ${formatMsPerSecond(liveRealFileTotal)}`);
    if (liveRealFileCalls != null) parts.push(`live real writes ${formatNumber(liveRealFileCalls)}/s`);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function historyCatalogFlushNote(row) {
    if (!row) return "-";

    return [
      `lock ${formatMsPerSecond(row.writeQueueCatalogFlushLockWaitMsPerSecond)}`,
      `flush write ${formatMsPerSecond(row.writeQueueCatalogFlushWriteMsPerSecond)}`,
      `camera ${formatMsPerSecond(row.writeQueueCatalogCameraIndexMsPerSecond)}`,
      `volume ${formatMsPerSecond(row.writeQueueCatalogVolumeIndexMsPerSecond)}`
    ].join(" · ");
  }

  function historyCatalogFlushQueueNote(row) {
    if (!row) return "-";

    return [
      `catalog ${formatCount(row.writeQueueCatalogPending)} pending`,
      `queued ${formatCount(row.writeQueueCatalogQueuedPending)}`,
      `active flush ${formatCount(row.writeQueueCatalogActiveFlushPending)}`,
      `index ${formatCount(row.writeQueueIndexPending)} pending`,
      `native cidx ${formatCount(row.cameraIndexCidxNativePendingGroups)} groups`,
      `native hours ${formatCount(row.cameraIndexCidxNativePendingHours)}`,
      row.cameraIndexCidxNativeOldestAgeMs != null
        ? `native oldest ${formatMaterializationLag(row.cameraIndexCidxNativeOldestAgeMs)}`
        : null
    ].filter(Boolean).join(" · ");
  }

  function historyIndexMaterializationLagNote(row) {
    if (!row) return "-";

    const total = numberOrNull(row.indexMaterializationLagTotalMs);
    const parts = [
      total != null ? `durable disk lag ${formatMaterializationLag(total)}` : null,
      `HourIndex disk flush ${formatMaterializationLag(row.indexMaterializationLagHourMs)}`,
      `CameraIndex disk flush ${formatMaterializationLag(row.indexMaterializationLagCameraMs)}`,
      `VolumeIndex disk flush ${formatMaterializationLag(row.indexMaterializationLagVolumeMs)}`,
      "memory cache can be fresher than disk"
    ].filter(Boolean);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function historySeriesNote(row, series) {
    const parts = series
      .map((item) => {
        const value = chartRawValue(row || {}, item);
        const formatter = typeof item.format === "function" ? item.format : formatNumber;
        return Number.isFinite(value) ? `${item.label} ${formatter(value)}` : null;
      })
      .filter(Boolean);

    return parts.length === 0 ? "-" : parts.join(" · ");
  }

  function historyDvrMemoryBytes(row) {
    const value = numberOrNull(row && row.dvrMemoryBytes);
    if (value != null && value > 0) return value;

    const service = numberOrNull(row && row.serviceTotalRssBytes);
    const ingest = numberOrNull(row && row.ingestMemoryBytes) || 0;
    const onvif = numberOrNull(row && row.onvifMemoryBytes) || 0;
    if (service != null) return Math.max(service - ingest - onvif, 0);

    const beam = numberOrNull(row && row.beamMemoryBytes);
    if (beam != null) return beam;

    return value;
  }

  function historyIngestMemoryBytes(row) {
    return numberOrNull(row && row.ingestMemoryBytes);
  }

  function historyIngestNativeMemoryBytes(row) {
    return numberOrNull(row && row.ingestNativeMemoryBytes);
  }

  function historyIngestProcessMemoryBytes(row) {
    return numberOrNull(row && row.ingestProcessMemoryBytes);
  }

  function historyOnvifMemoryBytes(row) {
    return numberOrNull(row && row.onvifMemoryBytes);
  }

  function historyNginxMemoryBytes(row) {
    return numberOrNull(row && row.nginxMemoryBytes);
  }

  function historyHostOtherMemoryBytes(row) {
    const value = numberOrNull(row && row.hostOtherMemoryBytes);
    const used = numberOrNull(row && row.memoryUsedBytes);
    if (used == null) return value;

    const components = [
      historyDvrMemoryBytes(row),
      historyIngestMemoryBytes(row),
      historyOnvifMemoryBytes(row),
      historyNginxMemoryBytes(row)
    ].filter((item) => item != null);

    return components.length === 0 ? value : Math.max(used - components.reduce((sum, item) => sum + item, 0), 0);
  }

  function historyBeamRuntimeBytes(row) {
    if (!row) return null;
    return numberOrNull(row && (row.beamRuntimeBytes ?? row.beamTotalBytes));
  }

  function historyBeamRssBytes(row) {
    if (!row) return null;
    const rss = numberOrNull(row && row.serviceBeamRssBytes);
    if (rss != null) return rss;
    return numberOrNull(row && row.beamMemoryBytes);
  }

  function historyBeamNativeBytes(row) {
    const rss = historyBeamRssBytes(row);
    const runtime = historyBeamRuntimeBytes(row);
    if (rss == null || runtime == null) return null;
    return Math.max(rss - runtime, 0);
  }

  function historyBeamNote(row) {
    const rss = historyBeamRssBytes(row);
    const runtime = historyBeamRuntimeBytes(row);
    const native = historyBeamNativeBytes(row);
    const parts = [
      ["runtime", runtime],
      ["RSS/native", rss],
      ["RSS-runtime gap", native]
    ]
      .filter(([_label, value]) => value != null)
      .map(([label, value]) => `${label} ${formatBytes(value)}`);

    return parts.length === 0 ? "-" : parts.join(" · ");
  }

  function historyBeamSchedulerSeries() {
    return [
      { key: "beamSchedulerNormalSumPercent", label: "normal total", color: "#5b84ff", format: formatPercent },
      { key: "beamSchedulerDirtyCpuSumPercent", label: "dirty CPU total", color: "#7c5cff", format: formatPercent },
      { key: "beamSchedulerDirtyIoSumPercent", label: "dirty IO total", color: "#e06b2f", format: formatPercent },
      { key: "beamSchedulerDirtyIoMaxPercent", label: "dirty IO max", color: "#d6534a", format: formatPercent, dash: [5, 4] },
      { value: historyBeamSchedulerRunQueue, label: "run queue", color: "#8b949e", format: formatCount, dash: [3, 3] }
    ];
  }

  function historyBeamSchedulerRunQueue(row) {
    return row ? row.beamSchedulerTotalRunQueueLengths ?? row.beamSchedulerRunQueue : null;
  }

  function historyBeamSchedulerNote(row) {
    if (!row) return "-";

    const runQueue = historyBeamSchedulerRunQueue(row);
    const parts = [
      beamSchedulerHistoryPoolNote("normal", row.beamSchedulerNormalSumPercent, row.beamSchedulerNormalMaxPercent, row.beamSchedulerNormalCount),
      beamSchedulerHistoryPoolNote("dirty CPU", row.beamSchedulerDirtyCpuSumPercent, row.beamSchedulerDirtyCpuMaxPercent, row.beamSchedulerDirtyCpuCount),
      beamSchedulerHistoryPoolNote("dirty IO", row.beamSchedulerDirtyIoSumPercent, row.beamSchedulerDirtyIoMaxPercent, row.beamSchedulerDirtyIoCount),
      `run queue ${formatCount(runQueue)}`,
      `active tasks ${formatCount(row.beamSchedulerTotalActiveTasks)}`
    ].filter(Boolean);

    return parts.length === 0 ? "-" : parts.join(" · ");
  }

  function beamSchedulerHistoryPoolNote(label, total, max, count) {
    if (total == null && max == null && count == null) return null;
    return `${label} ${formatPercent(total)} total / ${formatPercent(max)} max / ${formatCount(count)} sched`;
  }

  function historyDvrMemoryPercent(row) {
    return historyMemoryPercent(row, historyDvrMemoryBytes(row));
  }

  function historyIngestMemoryPercent(row) {
    return historyMemoryPercent(row, historyIngestMemoryBytes(row));
  }

  function historyOnvifMemoryPercent(row) {
    return historyMemoryPercent(row, historyOnvifMemoryBytes(row));
  }

  function historyNginxMemoryPercent(row) {
    return historyMemoryPercent(row, historyNginxMemoryBytes(row));
  }

  function historyHostOtherMemoryPercent(row) {
    return historyMemoryPercent(row, historyHostOtherMemoryBytes(row));
  }

  function historyMemoryPercent(row, bytes) {
    const total = numberOrNull(row && row.memoryTotalBytes);
    if (bytes == null || total == null || total <= 0) return null;
    return clamp((bytes / total) * 100, 0, 100);
  }

  function historyMemoryNote(row) {
    const base = tr("bytesOf", "{used} из {total}", {
      used: formatBytes(row && row.memoryUsedBytes),
      total: formatBytes(row && row.memoryTotalBytes)
    });
    const ingestNative = historyIngestNativeMemoryBytes(row);
    const ingestProcess = historyIngestProcessMemoryBytes(row);
    const parts = [
      ["Sesame DVR", historyDvrMemoryBytes(row)],
      [
        "Ingest",
        historyIngestMemoryBytes(row),
        ingestNative != null || ingestProcess != null
          ? `NIF ${formatBytes(ingestNative || 0)}, ffmpeg ${formatBytes(ingestProcess || 0)}`
          : null
      ],
      ["ONVIF", historyOnvifMemoryBytes(row)],
      ["nginx", historyNginxMemoryBytes(row)],
      [tr("hostOtherRam", "остальная RAM"), historyHostOtherMemoryBytes(row)]
    ]
      .filter(([_label, value]) => value != null)
      .map(([label, value, detail]) => `${label} ${formatBytes(value)}${detail ? ` (${detail})` : ""}`);

    return parts.length === 0 ? base : `${base} · ${parts.join(" · ")}`;
  }

  function historyDisksFromSample(sample) {
    if (!sample || typeof sample !== "object") return [];

    if (Array.isArray(sample.disks) && sample.disks.length > 0) {
      return sample.disks
        .map((disk) => normalizeHistoryDisk(disk))
        .filter((disk) => disk && disk.id);
    }

    const disks = [];
    const rootPercent = numberOrNull(sample.rootDiskPercent);
    const dvrPercent = numberOrNull(sample.dvrDiskPercent);

    if (rootPercent != null || sample.rootDiskUsedBytes != null || sample.rootDiskTotalBytes != null) {
      disks.push({
        id: "/",
        label: "/",
        path: "/",
        usedPercent: rootPercent,
        usedBytes: sample.rootDiskUsedBytes,
        totalBytes: sample.rootDiskTotalBytes
      });
    }

    if (dvrPercent != null || sample.dvrDiskUsedBytes != null || sample.dvrDiskTotalBytes != null) {
      const label = sample.dvrDiskPath || "DVR";
      disks.push({
        id: label,
        label,
        path: sample.dvrDiskPath,
        usedPercent: dvrPercent,
        usedBytes: sample.dvrDiskUsedBytes,
        totalBytes: sample.dvrDiskTotalBytes
      });
    }

    return uniqueDisks(disks);
  }

  function mergeStorageVolumeDisks(disks, storage) {
    const rows = (Array.isArray(disks) ? disks : [])
      .map((disk) => normalizeHistoryDisk(disk))
      .filter((disk) => disk && disk.id);

    for (const volumeDisk of storageVolumeDisks(storage)) {
      const existingIndex = rows.findIndex((disk) => sameDiskIdentity(disk, volumeDisk));
      if (existingIndex >= 0) {
        rows[existingIndex] = mergeDiskRows(rows[existingIndex], volumeDisk);
      } else {
        rows.push(volumeDisk);
      }
    }

    return uniqueDisks(rows);
  }

  function storageVolumeDisks(storage) {
    const volumes = storage && Array.isArray(storage.volumes) ? storage.volumes : [];

    return volumes
      .map((volume) => {
        if (!volume || typeof volume !== "object") return null;
        const path = volume.root || volume.path || "";
        const volumeId = volume.id || "";
        const label = storageVolumeDiskLabel(volumeId, path);

        return {
          id: volumeId ? `volume:${volumeId}` : path || label,
          label,
          path,
          mount: volume.mountpoint || volume.mount || "",
          filesystem: volume.filesystem || "",
          diskRole: "storage_volume",
          volumeId,
          volumeRoot: path,
          volumeEnabled: volume.enabled,
          volumeWritable: volume.configuredWritable,
          online: volume.online,
          writable: volume.writable,
          state: volume.state,
          usedPercent: numberOrNull(volume.usedPercent),
          usedBytes: volume.usedBytes,
          totalBytes: volume.totalBytes,
          freeBytes: volume.freeBytes
        };
      })
      .filter((disk) => disk && disk.id);
  }

  function storageVolumeDiskLabel(volumeId, path) {
    if (!volumeId || volumeId === "default") return path || "storage";
    return path ? `${volumeId} · ${path}` : volumeId;
  }

  function sameDiskIdentity(left, right) {
    if (!left || !right) return false;
    if (left.volumeId && right.volumeId && left.volumeId === right.volumeId) return true;
    return Boolean(left.path && right.path && left.path === right.path);
  }

  function mergeDiskRows(base, overlay) {
    const merged = { ...base, ...overlay };
    ["usedPercent", "usedBytes", "totalBytes", "freeBytes"].forEach((key) => {
      if (overlay[key] == null && base[key] != null) merged[key] = base[key];
    });
    if (!merged.mount && base.mount) merged.mount = base.mount;
    if (!merged.filesystem && base.filesystem) merged.filesystem = base.filesystem;
    return merged;
  }

  function normalizeHistoryDisk(disk) {
    if (!disk || typeof disk !== "object") return null;
    const path = disk.path || disk.volumeRoot || disk.root || "";
    const volumeId = disk.volumeId || "";
    const label = volumeId
      ? storageVolumeDiskLabel(volumeId, path)
      : path || disk.mount || disk.filesystem || "disk";
    const id = volumeId ? `volume:${volumeId}` : `${label}`;
    return {
      id,
      label,
      path,
      mount: disk.mount || "",
      filesystem: disk.filesystem || "",
      diskRole: disk.diskRole || "",
      volumeId,
      volumeRoot: disk.volumeRoot || path,
      volumeEnabled: disk.volumeEnabled,
      volumeWritable: disk.volumeWritable,
      online: disk.online,
      writable: disk.writable,
      state: disk.state,
      usedPercent: numberOrNull(disk.usedPercent),
      usedBytes: disk.usedBytes,
      totalBytes: disk.totalBytes,
      freeBytes: disk.freeBytes
    };
  }

  function uniqueDisks(disks) {
    const rows = [];

    for (const disk of disks) {
      if (!disk || !disk.id) continue;
      const existingIndex = rows.findIndex((row) => row.id === disk.id || sameDiskIdentity(row, disk));
      if (existingIndex >= 0) rows[existingIndex] = mergeDiskRows(rows[existingIndex], disk);
      else rows.push(disk);
    }

    return rows;
  }

  function historyDiskSeries(samples, latestDisks) {
    const colors = ["#5b84ff", "#2aa876", "#b96500", "#7c5cff", "#d95c82", "#0096a6"];
    const ordered = uniqueDisks([
      ...latestDisks,
      ...samples.flatMap((sample) => historyDisksFromSample(sample))
    ]);

    return ordered.map((disk, index) => ({
      label: disk.label,
      color: colors[index % colors.length],
      format: formatPercent,
      value: (row) => {
        const match = historyDisksFromSample(row).find(
          (item) => item.id === disk.id || (disk.path && item.path === disk.path)
        );
        return match ? match.usedPercent : null;
      }
    }));
  }

  function maxUsedPercent(disks) {
    const values = disks.map((disk) => disk.usedPercent).filter((value) => Number.isFinite(value));
    return values.length === 0 ? null : Math.max(...values);
  }

  function renderDiskLegend(element, series) {
    if (!element) return;
    element.innerHTML = "";

    for (const item of series) {
      const entry = document.createElement("span");
      entry.className = "legend-item";
      entry.style.color = item.color;
      entry.textContent = item.label;
      element.appendChild(entry);
    }
  }

  function renderDiskDetails(element, disks, series) {
    if (!element) return;
    element.innerHTML = "";

    if (disks.length === 0) {
      element.textContent = "-";
      return;
    }

    disks.forEach((disk) => {
      const row = document.createElement("div");
      row.className = "disk-detail-row";

      const marker = document.createElement("span");
      marker.className = "disk-detail-marker";
      marker.style.background = series.find((item) => item.label === disk.label)?.color || "#8b949e";
      row.appendChild(marker);

      const text = document.createElement("span");
      text.textContent = diskDetailText(disk);
      row.appendChild(text);

      element.appendChild(row);
    });
  }

  function historyDiskFlowNote(row) {
    const parts = [
      [tr("archive", "Архив"), row && row.storageArchiveWrittenBytes],
      ["Preview", row && row.storagePreviewWrittenBytes],
      ["Timelapse", row && row.storageTimelapseWrittenBytes],
      [tr("physicalDelete", "Физически удалено"), row && row.storageRetentionPhysicalDeletedBytes],
      [tr("logicalDeleteQueued", "Поставлено на удаление"), row && row.storageRetentionLogicalDeletedBytes]
    ]
      .filter(([_label, value]) => value != null)
      .map(([label, value]) => `${label} ${formatBytes(value)}`);

    return parts.length === 0 ? "-" : parts.join(" · ");
  }

  function latestHistorySampleWithDiskFlow(samples, fallback) {
    const rows = Array.isArray(samples) ? samples : [];
    for (let index = rows.length - 1; index >= 0; index -= 1) {
      if (diskFlowSampleHasValue(rows[index])) return rows[index];
    }

    return fallback || {};
  }

  function diskFlowSampleHasValue(row) {
    return (
      numberOrNull(diskFlowArchiveWriteRate(row)) != null ||
      numberOrNull(diskFlowPhysicalDeleteRate(row)) != null ||
      numberOrNull(diskFlowLogicalDeleteRate(row)) != null ||
      numberOrNull(row && row.storageArchiveWrittenBytes) != null ||
      numberOrNull(row && row.storageRetentionPhysicalDeletedBytes) != null ||
      numberOrNull(row && row.storageRetentionLogicalDeletedBytes) != null
    );
  }

  function diskFlowArchiveWriteRate(row) {
    return row && (row.storageArchiveWriteBytesPerSecond ?? row.diskWriteBytesPerSecond);
  }

  function diskFlowPhysicalDeleteRate(row) {
    return row && (row.storageRetentionPhysicalDeleteBytesPerSecond ?? row.diskDeleteBytesPerSecond);
  }

  function diskFlowLogicalDeleteRate(row) {
    return row && row.storageRetentionLogicalDeleteBytesPerSecond;
  }

  function diskIoArchiveWriteRate(row) {
    return row && (row.diskIoArchiveWriteBytesPerSecond ?? row.storageArchiveWriteBytesPerSecond);
  }

  function diskIoPhysicalDeleteRate(row) {
    return row && (row.storageRetentionPhysicalDeleteBytesPerSecond ?? row.diskDeleteBytesPerSecond);
  }

  function diskIoAccountedDeleteRate(row) {
    // DiskIoScheduler records the logical size attached to completed delete
    // jobs. Directory deletes can account many gigabytes at once even when the
    // filesystem only performs metadata work, so keep this separate from
    // physical freed bytes in the throughput chart.
    return row && (row.diskIoDeleteBytesPerSecond ?? row.storageRetentionLogicalDeleteBytesPerSecond);
  }

  function historyDeleteQueueNote(row) {
    if (!row) return "-";

    return [
      `queued ${formatCount(row.deleteQueueQueuedTasks)}`,
      `active ${formatCount(row.deleteQueueActiveTasks)}`,
      `workers ${formatCount(row.deleteQueueActiveWorkers)}`,
      row.deleteQueueActualEntries != null ? `actual ${formatCount(row.deleteQueueActualEntries)}` : null,
      row.deleteQueueCrashRecoveredPendingDeletes != null ? `recovered queued ${formatCount(row.deleteQueueCrashRecoveredPendingDeletes)}` : null,
      row.deleteQueueCrashRecoveredCompletedDeletes != null ? `recovered deleted ${formatCount(row.deleteQueueCrashRecoveredCompletedDeletes)}` : null,
      `retries ${formatCount(row.deleteQueueRetries)}`,
      `failures ${formatCount(row.deleteQueueFailures)}`
    ].filter(Boolean).join(" · ");
  }

  function historyWriteQueueNote(row) {
    if (!row) return "-";

    return [
      `target req/s ${formatNumber(row.writeQueueTargetRequestsPerSecond)}`,
      `target local/s ${formatNumber(row.writeQueueTargetLocalRequestsPerSecond)}`,
      `target wait ${formatMs(row.writeQueueTargetAvgWaitMs)} avg / ${formatMs(row.writeQueueTargetMaxWaitMs)} max`,
      `target mailbox ${formatCount(row.writeQueueTargetMailboxPending)} / ${formatCount(row.writeQueueTargetMaxMailboxPending)} max`,
      `commit ${formatCount(row.writeQueueCommitPending)} pending`,
      `index ${formatCount(row.writeQueueIndexPending)} pending`,
      `catalog ${formatCount(row.writeQueueCatalogPending)} pending`,
      `timeouts/s ${formatNumber(row.writeQueueTargetTimeoutsPerSecond)}`
    ].join(" · ");
  }

  function historyStoragePressureNote(row) {
    if (!row) return "-";

    return [
      `${tr("available", "Доступно")} ${formatBytes(row.storageTotalAvailableBytes)}`,
      `${tr("storageTotal", "Всего")} ${formatBytes(row.storageTotalBytes)}`,
      `${tr("storageOccupied", "Занято")} ${formatBytes(historyStorageUsedBytes(row))}`,
      `${tr("maxVolumeUsed", "Макс. том")} ${formatPercent(row.storageMaxVolumeUsedPercent)}`,
      `${tr("volumesAboveWatermark", "Выше порога")} ${formatCount(row.storageVolumesAboveHighWatermark)} / ${formatCount(row.storagePressureVolumes)}`,
      `${tr("fullVolumes", "Full")} ${formatCount(row.storageVolumesFull)}`
    ].join(" · ");
  }

  function renderArchiveStorageMap(storageMap = state.archiveStorageMap) {
    const snapshot = archiveStorageMapSnapshot(storageMap);
    const isRunning = storageMap && storageMap.status === "running";

    setText(els.archiveStorageMapBytesCurrent, formatBytes(snapshot && snapshot.bytes));
    setText(els.archiveStorageMapHoursCurrent, formatCount(snapshot && snapshot.hourCount));
    setText(els.archiveStorageMapCameraHoursCurrent, formatCount(snapshot && snapshot.cameraHourCount));
    setText(els.archiveStorageMapNote, archiveStorageMapNote(storageMap, snapshot));

    if (els.archiveStorageMapRefresh) {
      const refreshBusy = Boolean(isRunning || state.archiveStorageMapRefreshLoading);
      els.archiveStorageMapRefresh.disabled = refreshBusy;
      els.archiveStorageMapRefresh.classList.toggle("is-loading", refreshBusy);
    }

    drawTimeChart(els.archiveStorageMapChart, archiveStorageMapRows(snapshot), {
      unit: "GB",
      timeFormatter: formatArchiveStorageMapChartTime,
      series: [
        {
          key: "bytes",
          label: tr("archive", "Архив"),
          color: "#2aa876",
          scale: bytesToGb,
          format: formatBytes
        }
      ]
    });
  }

  function archiveStorageMapSnapshot(storageMap) {
    if (!storageMap) return null;
    if (storageMap.status === "running" && storageMap.latest) return storageMap.latest;
    return storageMap;
  }

  function archiveStorageMapRows(snapshot) {
    const rows = Array.isArray(snapshot && snapshot.hours) ? snapshot.hours : [];

    return rows
      .map((row) => ({
        unixMs: numberOrNull(row.fromUnixMs) ?? numberOrNull(row.unixMs),
        bytes: numberOrNull(row.bytes),
        hourKey: row.hourKey
      }))
      .filter((row) => row.unixMs != null && row.bytes != null)
      .sort((left, right) => left.unixMs - right.unixMs);
  }

  function archiveStorageMapNote(storageMap, snapshot) {
    if (!storageMap) return tr("archiveStorageMapNotCollected", "Карта ещё не считалась");
    if (storageMap.status === "running") {
      const latestText = snapshot && snapshot.collectedAt ? ` · latest ${formatDateTime(snapshot.collectedAt)}` : "";
      return `${tr("archiveStorageMapRefreshing", "Пересчёт")} ${formatMs(storageMap.refreshElapsedMs)}${latestText}`;
    }
    if (storageMap.status === "empty") return tr("archiveStorageMapNotCollected", "Карта ещё не считалась");
    if (storageMap.status === "error" || storageMap.status === "failed" || storageMap.status === "unavailable") {
      return storageMap.error || tr("archiveStorageMapError", "Карта архива недоступна");
    }
    if (!snapshot) return "-";

    return [
      `${tr("updatedAt", "Обновлено")} ${formatDateTime(snapshot.collectedAt)}`,
      `${tr("volumes", "Тома")} ${formatCount(snapshot.loadedVolumes)} / ${formatCount(snapshot.volumeCount)}`,
      `${tr("hours", "Часы")} ${formatCount(snapshot.hourCount)}`,
      `${tr("cameraHours", "Камера-часы")} ${formatCount(snapshot.cameraHourCount)}`,
      `${tr("segments", "Сегменты")} ${formatCount(snapshot.segmentCount)}`,
      `${tr("scan", "Скан")} ${formatMs(snapshot.elapsedMs)}`
    ].join(" · ");
  }

  function formatArchiveStorageMapChartTime(unixMs) {
    const date = new Date(unixMs);
    if (Number.isNaN(date.getTime())) return "-";
    return date.toLocaleString(currentLocale(), { month: "2-digit", day: "2-digit", hour: "2-digit" });
  }

  function historyStorageUsedBytes(row) {
    const total = numberOrNull(row && row.storageTotalBytes);
    const available = numberOrNull(row && row.storageTotalAvailableBytes);
    if (total == null || available == null) return null;
    return Math.max(total - available, 0);
  }

  function historyStreamCountNote(row) {
    if (!row) return "-";

    return [
      `Config on/off ${formatCount(row.streamConfigOn)} / ${formatCount(row.streamConfigOff)}`,
      `Runtime on/off ${formatCount(row.streamRuntimeOn)} / ${formatCount(row.streamRuntimeOff)}`,
      `Stopping ${formatCount(row.streamRuntimeStopping)}`,
      `${tr("archive", "Архив")} ${formatCount(row.streamArchiveWriting)} / ${formatCount(row.streamArchiveNotWriting)}`
    ].join(" · ");
  }

  function diskDetailText(disk) {
    const parts = [
      disk.label,
      diskStatusText(disk),
      formatPercent(disk.usedPercent),
      diskBytesText(disk, tr("bytesSeparatorOf", "из"))
    ].filter((part) => part && part !== "-");

    return parts.length === 0 ? "-" : parts.join(" · ");
  }

  function drawTimeChart(canvas, samples, options) {
    if (!canvas) return;
    ensureChartHoverHandlers(canvas);
    canvas._chartSamples = samples;
    canvas._chartOptions = options;
    if (!chartRenderVisible(canvas)) return;

    const rect = canvas.getBoundingClientRect();
    const minChartWidth = window.matchMedia("(max-width: 760px)").matches ? 220 : 320;
    const cssWidth = Math.max(Math.floor(rect.width || canvas.clientWidth || 760), minChartWidth);
    const cssHeight = Math.max(Math.floor(rect.height || canvas.clientHeight || canvas.height || 150), 96);
    const ratio = window.devicePixelRatio || 1;
    ensureCanvasBitmapSize(canvas, cssWidth, cssHeight, ratio);
    const renderCanvas = ensureChartRenderCanvas(canvas);
    const ctx = renderCanvas.getContext("2d");
    ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
    ctx.clearRect(0, 0, cssWidth, cssHeight);

    const rows = Array.isArray(samples) ? samples.filter((sample) => Number.isFinite(Number(sample.unixMs))) : [];
    const series = options.series || [];
    const overlays = Array.isArray(options.overlays) ? options.overlays : [];
    const yMax =
      rows.length === 0
        ? Number(options.maxY) || 1
        : chartMaxY(rows, series, options.maxY, { stackedArea: options.stackedArea, overlays });
    const pad = chartPadding(ctx, options.unit, yMax);
    const width = Math.max(cssWidth - pad.left - pad.right, 1);
    const height = Math.max(cssHeight - pad.top - pad.bottom, 1);

    drawChartGrid(ctx, pad, width, height, cssWidth, cssHeight);

    if (rows.length === 0) {
      drawChartEmpty(ctx, cssWidth, cssHeight);
      commitChartBitmap(canvas, renderCanvas);
      return;
    }

    const minTime = rows[0].unixMs;
    const maxTime = rows[rows.length - 1].unixMs;
    const timeFormatter = typeof options.timeFormatter === "function" ? options.timeFormatter : formatChartTime;

    drawChartYAxis(ctx, pad, height, yMax, options.unit);
    drawChartXAxis(ctx, pad, width, height, minTime, maxTime, timeFormatter);

    if (options.stackedArea) {
      drawStackedChartSeries(ctx, rows, series, pad, width, height, minTime, maxTime, yMax);
    } else {
      for (const item of series) {
        drawChartSeries(ctx, rows, item, pad, width, height, minTime, maxTime, yMax);
      }
    }

    for (const item of overlays) {
      drawChartSeries(ctx, rows, item, pad, width, height, minTime, maxTime, yMax);
    }

    const tooltipSeries = Array.isArray(options.tooltipSeries) ? options.tooltipSeries : [];
    const hoverSeries = options.stackedArea
      ? [...overlays, ...series.map((item) => ({ ...item, marker: false })), ...tooltipSeries]
      : [...series, ...overlays, ...tooltipSeries];

    drawChartHover(
      ctx,
      canvas,
      rows,
      hoverSeries,
      pad,
      width,
      height,
      cssWidth,
      cssHeight,
      minTime,
      maxTime,
      yMax,
      options.unit,
      options
    );
    commitChartBitmap(canvas, renderCanvas);
  }

  function ensureCanvasBitmapSize(canvas, cssWidth, cssHeight, ratio) {
    const bitmapWidth = Math.max(Math.floor(cssWidth * ratio), 1);
    const bitmapHeight = Math.max(Math.floor(cssHeight * ratio), 1);
    const previous = canvas._chartBitmapSize || {};

    if (
      previous.width === bitmapWidth &&
      previous.height === bitmapHeight &&
      previous.ratio === ratio &&
      canvas.width === bitmapWidth &&
      canvas.height === bitmapHeight
    ) {
      return;
    }

    canvas.width = bitmapWidth;
    canvas.height = bitmapHeight;
    canvas._chartBitmapSize = { width: bitmapWidth, height: bitmapHeight, ratio };
  }

  function ensureChartRenderCanvas(canvas) {
    let renderCanvas = canvas._chartRenderCanvas;
    if (!renderCanvas) {
      renderCanvas = document.createElement("canvas");
      canvas._chartRenderCanvas = renderCanvas;
    }

    if (renderCanvas.width !== canvas.width) renderCanvas.width = canvas.width;
    if (renderCanvas.height !== canvas.height) renderCanvas.height = canvas.height;
    return renderCanvas;
  }

  function commitChartBitmap(canvas, renderCanvas) {
    const ctx = canvas.getContext("2d");
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(renderCanvas, 0, 0);
  }

  function chartRenderVisible(canvas) {
    if (!canvas) return false;
    const fullscreen = state.fullscreenChart;
    if (fullscreen && fullscreen.canvas === canvas) return true;
    return historyElementVisible(canvas);
  }

  function ensureChartHoverHandlers(canvas) {
    if (canvas._chartHoverBound) return;
    canvas._chartHoverBound = true;

    canvas.addEventListener("mousemove", (event) => {
      const rect = canvas.getBoundingClientRect();
      canvas._chartHover = {
        x: event.clientX - rect.left,
        y: event.clientY - rect.top
      };
      redrawStoredChart(canvas);
    });

    canvas.addEventListener("mouseleave", () => {
      canvas._chartHover = null;
      redrawStoredChart(canvas);
    });
  }

  function redrawStoredChart(canvas) {
    if (!canvas._chartSamples || !canvas._chartOptions) return;
    drawTimeChart(canvas, canvas._chartSamples, canvas._chartOptions);
  }

  function setupChartFullscreenControls() {
    document.querySelectorAll(".history-chart").forEach((canvas) => {
      if (canvas._chartFullscreenButton) return;

      const card = canvas.closest(".chart-card");
      const head = card && card.querySelector(".chart-card-head");
      if (!card || !head) return;

      const button = document.createElement("button");
      button.type = "button";
      button.className = "chart-fullscreen-button";
      button.setAttribute("aria-label", tr("openChartFullscreen", "Открыть график на весь экран"));
      button.title = tr("openChartFullscreen", "Открыть график на весь экран");
      button.innerHTML =
        '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 5h6v2H8.4l3.1 3.1-1.4 1.4L7 8.4V11H5V5zm8 0h6v6h-2V8.4l-3.1 3.1-1.4-1.4L15.6 7H13V5zM7 15.6l3.1-3.1 1.4 1.4L8.4 17H11v2H5v-6h2v2.6zm6.9-3.1 3.1 3.1V13h2v6h-6v-2h2.6l-3.1-3.1 1.4-1.4z"/></svg>';
      button.addEventListener("click", () => openChartFullscreen(canvas));

      canvas._chartFullscreenButton = button;
      head.appendChild(button);
    });
  }

  function openChartFullscreen(sourceCanvas) {
    if (!sourceCanvas || !sourceCanvas._chartSamples || !sourceCanvas._chartOptions) {
      toast(tr("chartNotLoadedYet", "График ещё не загружен"));
      return;
    }

    closeChartFullscreen({ exitNative: false });

    const overlay = document.createElement("div");
    overlay.className = "chart-fullscreen-overlay";
    overlay.setAttribute("role", "dialog");
    overlay.setAttribute("aria-modal", "true");

    const panel = document.createElement("div");
    panel.className = "chart-fullscreen-panel";
    overlay.appendChild(panel);

    const header = document.createElement("div");
    header.className = "chart-fullscreen-head";
    panel.appendChild(header);

    const title = document.createElement("h2");
    title.textContent = fullscreenChartTitle(sourceCanvas);
    header.appendChild(title);

    const closeButton = document.createElement("button");
    closeButton.type = "button";
    closeButton.className = "chart-fullscreen-close";
    closeButton.setAttribute("aria-label", tr("close", "Закрыть"));
    closeButton.title = tr("close", "Закрыть");
    closeButton.innerHTML =
      '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m6.4 5 5.6 5.6L17.6 5 19 6.4 13.4 12l5.6 5.6-1.4 1.4-5.6-5.6L6.4 19 5 17.6l5.6-5.6L5 6.4 6.4 5z"/></svg>';
    closeButton.addEventListener("click", () => closeChartFullscreen());
    header.appendChild(closeButton);

    const body = document.createElement("div");
    body.className = "chart-fullscreen-body";
    panel.appendChild(body);

    const canvas = document.createElement("canvas");
    canvas.className = "chart-fullscreen-canvas";
    body.appendChild(canvas);

    const footer = document.createElement("div");
    footer.className = "chart-fullscreen-footer";
    panel.appendChild(footer);

    overlay.addEventListener("click", (event) => {
      if (event.target === overlay) closeChartFullscreen();
    });

    document.body.appendChild(overlay);
    document.body.classList.add("chart-fullscreen-open");
    state.fullscreenChart = { sourceCanvas, overlay, canvas, footer };

    window.requestAnimationFrame(syncFullscreenChart);
  }

  function closeChartFullscreen(_options = {}) {
    const current = state.fullscreenChart;
    if (!current) return;

    state.fullscreenChart = null;
    document.body.classList.remove("chart-fullscreen-open");
    current.overlay.remove();
  }

  function syncFullscreenChart() {
    const current = state.fullscreenChart;
    if (!current || !current.sourceCanvas._chartSamples || !current.sourceCanvas._chartOptions) return;
    drawTimeChart(current.canvas, current.sourceCanvas._chartSamples, current.sourceCanvas._chartOptions);
    syncFullscreenChartFooter(current);
  }

  function syncFullscreenChartFooter(current) {
    if (!current.footer) return;

    const card = current.sourceCanvas.closest(".chart-card");
    const auxElements = card ? Array.from(card.querySelectorAll(".chart-legend, .chart-meter, .chart-note")) : [];

    current.footer.replaceChildren();
    for (const element of auxElements) {
      current.footer.appendChild(cloneChartAuxElement(element));
    }
    current.footer.hidden = auxElements.length === 0;
  }

  function cloneChartAuxElement(element) {
    const clone = element.cloneNode(true);
    removeElementIds(clone);
    return clone;
  }

  function removeElementIds(element) {
    if (element.removeAttribute) element.removeAttribute("id");
    if (element.querySelectorAll) {
      element.querySelectorAll("[id]").forEach((child) => child.removeAttribute("id"));
    }
  }

  function fullscreenChartTitle(canvas) {
    const card = canvas.closest(".chart-card");
    const title = card && card.querySelector(".chart-title h3");
    const titleText = title ? title.textContent.trim() : tr("chart", "График");
    if (canvas && canvas.id === "archive-storage-map-chart") return titleText;
    return `${titleText} · ${historyRangeLabel(state.historyRange)}`;
  }

  function historyRangeLabel(range) {
    switch (range) {
      case "7d":
        return tr("rangeWeek", "Неделя");
      case "24h":
        return tr("rangeDay", "Сутки");
      case "6h":
        return tr("rangeSixHours", "6 часов");
      case "1h":
      default:
        return tr("rangeHour", "Час");
    }
  }

  function drawChartGrid(ctx, pad, width, height, cssWidth, cssHeight) {
    ctx.strokeStyle = "rgba(102, 112, 121, 0.16)";
    ctx.lineWidth = 1;
    ctx.beginPath();
    for (let i = 0; i <= 4; i += 1) {
      const y = pad.top + (height * i) / 4;
      ctx.moveTo(pad.left, y);
      ctx.lineTo(cssWidth - pad.right, y);
    }
    for (let i = 0; i <= 6; i += 1) {
      const x = pad.left + (width * i) / 6;
      ctx.moveTo(x, pad.top);
      ctx.lineTo(x, cssHeight - pad.bottom);
    }
    ctx.stroke();
  }

  function chartPadding(ctx, unit, yMax) {
    const baseLeft = unit === "Mbps" || unit === "MB/s" ? 70 : unit === "MB" ? 62 : 50;
    ctx.font = "12px system-ui, sans-serif";

    const labelWidth = chartYAxisLabels(yMax, unit).reduce((maxWidth, label) => {
      return Math.max(maxWidth, ctx.measureText(label).width);
    }, 0);

    return {
      top: 12,
      right: 12,
      bottom: 24,
      left: Math.max(baseLeft, Math.ceil(labelWidth) + 14)
    };
  }

  function drawChartYAxis(ctx, pad, height, yMax, unit) {
    ctx.fillStyle = "#8b949e";
    ctx.font = "12px system-ui, sans-serif";
    ctx.textAlign = "right";
    ctx.textBaseline = "middle";
    chartYAxisLabels(yMax, unit).forEach((label, i) => {
      const y = pad.top + (height * i) / 4;
      ctx.fillText(label, pad.left - 8, y);
    });
  }

  function drawChartXAxis(ctx, pad, width, height, minTime, maxTime, timeFormatter = formatChartTime) {
    ctx.fillStyle = "#8b949e";
    ctx.font = "12px system-ui, sans-serif";
    ctx.textAlign = "center";
    ctx.textBaseline = "top";
    const span = Math.max(maxTime - minTime, 1);
    for (let i = 0; i <= 4; i += 1) {
      const time = minTime + (span * i) / 4;
      const x = pad.left + (width * i) / 4;
      ctx.fillText(timeFormatter(time), x, pad.top + height + 9);
    }
  }

  function drawChartSeries(ctx, rows, item, pad, width, height, minTime, maxTime, yMax) {
    const span = Math.max(maxTime - minTime, 1);
    let started = false;
    ctx.strokeStyle = item.color;
    ctx.lineWidth = item.lineWidth || 2;
    ctx.setLineDash(item.dash || []);
    ctx.beginPath();

    for (const row of rows) {
      const value = chartValue(row, item);
      if (!Number.isFinite(value)) {
        started = false;
        continue;
      }
      const x = pad.left + ((row.unixMs - minTime) / span) * width;
      const y = pad.top + height - (clamp(value / yMax, 0, 1) * height);
      if (!started) {
        ctx.moveTo(x, y);
        started = true;
      } else {
        ctx.lineTo(x, y);
      }
    }

    ctx.stroke();
    ctx.setLineDash([]);
  }

  function drawStackedChartSeries(ctx, rows, series, pad, width, height, minTime, maxTime, yMax) {
    const span = Math.max(maxTime - minTime, 1);
    const baselines = rows.map(() => 0);

    for (const item of series) {
      const tops = [];
      const bottoms = [];

      rows.forEach((row, index) => {
        const x = pad.left + ((row.unixMs - minTime) / span) * width;
        const bottomValue = baselines[index];
        const rawValue = chartValue(row, item);
        const value = Number.isFinite(rawValue) ? Math.max(rawValue, 0) : 0;
        const topValue = bottomValue + value;
        baselines[index] = topValue;

        tops.push({ x, y: chartY(topValue, pad, height, yMax) });
        bottoms.push({ x, y: chartY(bottomValue, pad, height, yMax) });
      });

      if (tops.length === 0) continue;

      ctx.fillStyle = item.fillColor || item.color;
      ctx.strokeStyle = item.color;
      ctx.lineWidth = 1;
      ctx.beginPath();
      tops.forEach((point, index) => {
        if (index === 0) ctx.moveTo(point.x, point.y);
        else ctx.lineTo(point.x, point.y);
      });

      for (let index = bottoms.length - 1; index >= 0; index -= 1) {
        const point = bottoms[index];
        ctx.lineTo(point.x, point.y);
      }

      ctx.closePath();
      ctx.fill();
      ctx.stroke();
    }
  }

  function chartY(value, pad, height, yMax) {
    return pad.top + height - clamp(value / yMax, 0, 1) * height;
  }

  function drawChartHover(
    ctx,
    canvas,
    rows,
    series,
    pad,
    width,
    height,
    cssWidth,
    cssHeight,
    minTime,
    maxTime,
    yMax,
    unit,
    options = {}
  ) {
    const hover = canvas._chartHover;
    if (!hover || rows.length === 0) return;

    const x = clamp(hover.x, pad.left, pad.left + width);
    const targetTime = minTime + ((x - pad.left) / Math.max(width, 1)) * Math.max(maxTime - minTime, 1);
    const row = nearestChartRow(rows, targetTime);
    if (!row) return;

    const span = Math.max(maxTime - minTime, 1);
    const rowX = pad.left + ((row.unixMs - minTime) / span) * width;
    const entries = chartTooltipEntries(row, series, unit, options);

    ctx.save();
    ctx.strokeStyle = "rgba(31, 37, 41, 0.42)";
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(rowX, pad.top);
    ctx.lineTo(rowX, pad.top + height);
    ctx.stroke();

    for (const entry of entries) {
      if (entry.item.marker === false) continue;
      const value = chartValue(row, entry.item);
      if (!Number.isFinite(value)) continue;
      const y = pad.top + height - clamp(value / yMax, 0, 1) * height;
      ctx.fillStyle = "#ffffff";
      ctx.strokeStyle = entry.item.color;
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.arc(rowX, y, 4, 0, Math.PI * 2);
      ctx.fill();
      ctx.stroke();
    }

    drawChartTooltip(ctx, cssWidth, cssHeight, rowX, hover.y, row, entries);
    ctx.restore();
  }

  function nearestChartRow(rows, targetTime) {
    let nearest = rows[0];
    let nearestDistance = Math.abs(Number(nearest.unixMs) - targetTime);

    for (const row of rows) {
      const distance = Math.abs(Number(row.unixMs) - targetTime);
      if (distance < nearestDistance) {
        nearest = row;
        nearestDistance = distance;
      }
    }

    return nearest;
  }

  function chartTooltipEntries(row, series, unit, options = {}) {
    const entries = series
      .map((item) => {
        const raw = chartRawValue(row, item);
        if (!Number.isFinite(raw)) return null;
        return {
          item,
          label: item.label || item.key,
          value: formatChartTooltipValue(raw, item, unit),
          sortValue: chartTooltipSortValue(row, item, raw)
        };
      })
      .filter(Boolean);

    if (options.tooltipSort === "desc") {
      return entries.sort((left, right) => right.sortValue - left.sortValue);
    }

    return entries;
  }

  function chartTooltipSortValue(row, item, raw) {
    if (item.tooltipSortValue === false) return Number.NEGATIVE_INFINITY;
    if (typeof item.tooltipSortValue === "function") {
      const value = item.tooltipSortValue(row, raw);
      return Number.isFinite(Number(value)) ? Number(value) : Number.NEGATIVE_INFINITY;
    }
    return Math.abs(Number(raw));
  }

  function drawChartTooltip(ctx, cssWidth, cssHeight, anchorX, anchorY, row, entries) {
    const titleLine = { text: formatTooltipTime(row.unixMs), color: "#1f2529", strong: true };
    let bodyLines = entries.map((entry) => ({ text: `${entry.label}: ${entry.value}`, color: entry.item.color }));
    if (bodyLines.length === 0) return;

    const margin = 4;
    const maxBoxWidth = Math.max(cssWidth - margin * 2, 80);
    const maxBoxHeight = Math.max(cssHeight - margin * 2, 48);
    let fontSize = bodyLines.length > 14 ? 11 : 12;
    let paddingX = 9;
    let paddingY = 7;
    let lineHeight = fontSize <= 11 ? 14 : 17;
    let columnGap = 14;
    let columnCount = preferredTooltipColumnCount(cssWidth, bodyLines.length);
    let layout = chartTooltipLayout(ctx, titleLine, bodyLines, {
      columnCount,
      columnGap,
      fontSize,
      lineHeight,
      paddingX,
      paddingY
    });

    if ((layout.boxHeight > maxBoxHeight || layout.boxWidth > maxBoxWidth) && bodyLines.length > 1) {
      fontSize = 11;
      paddingX = 8;
      paddingY = 6;
      lineHeight = 14;
      columnGap = 12;

      const maxColumns = Math.min(bodyLines.length, maxTooltipColumnCount(cssWidth));
      for (let count = 2; count <= maxColumns; count += 1) {
        const candidate = chartTooltipLayout(ctx, titleLine, bodyLines, {
          columnCount: count,
          columnGap,
          fontSize,
          lineHeight,
          paddingX,
          paddingY
        });
        layout = candidate;
        if (candidate.boxHeight <= maxBoxHeight) break;
      }

      while (layout.boxWidth > maxBoxWidth && layout.columnCount > 1) {
        layout = chartTooltipLayout(ctx, titleLine, bodyLines, {
          columnCount: layout.columnCount - 1,
          columnGap,
          fontSize,
          lineHeight,
          paddingX,
          paddingY
        });
      }

      if (layout.boxHeight > maxBoxHeight) {
        const visibleRows = Math.max(Math.floor((maxBoxHeight - paddingY * 2 - lineHeight) / lineHeight), 1);
        const visibleBodyCount = Math.max(visibleRows * layout.columnCount - 1, 1);
        const hiddenCount = Math.max(bodyLines.length - visibleBodyCount, 0);
        if (hiddenCount > 0) {
          bodyLines = [
            ...bodyLines.slice(0, visibleBodyCount),
            {
              text: tr("andMoreListItem", "- и ещё {count}", { count: hiddenCount }),
              color: "#667079"
            }
          ];
        }

        layout = chartTooltipLayout(ctx, titleLine, bodyLines, {
          columnCount: layout.columnCount,
          columnGap,
          fontSize,
          lineHeight,
          paddingX,
          paddingY
        });
      }
    }

    const boxWidth = Math.min(layout.boxWidth, maxBoxWidth);
    const boxHeight = Math.min(layout.boxHeight, maxBoxHeight);
    const preferredX = anchorX + boxWidth + 14 > cssWidth ? anchorX - boxWidth - 12 : anchorX + 12;
    const x = clamp(preferredX, margin, Math.max(cssWidth - boxWidth - margin, margin));
    const y = clamp(anchorY - boxHeight / 2, margin, Math.max(cssHeight - boxHeight - margin, margin));

    ctx.fillStyle = "rgba(255, 255, 255, 0.96)";
    ctx.strokeStyle = "rgba(102, 112, 121, 0.28)";
    ctx.lineWidth = 1;
    roundRect(ctx, x, y, boxWidth, boxHeight, 7);
    ctx.fill();
    ctx.stroke();

    ctx.textAlign = "left";
    ctx.textBaseline = "top";
    ctx.fillStyle = titleLine.color;
    ctx.font = `700 ${fontSize}px system-ui, sans-serif`;
    ctx.fillText(truncateCanvasText(ctx, titleLine.text, boxWidth - paddingX * 2), x + paddingX, y + paddingY);

    let columnX = x + paddingX;
    layout.columns.forEach((column, columnIndex) => {
      const columnWidth = layout.columnWidths[columnIndex] || 0;
      column.forEach((line, index) => {
        const lineWidth = Math.max(Math.min(columnWidth, x + boxWidth - paddingX - columnX), 1);
        ctx.fillStyle = line.color;
        ctx.font = `${fontSize}px system-ui, sans-serif`;
        ctx.fillText(
          truncateCanvasText(ctx, line.text, lineWidth),
          columnX,
          y + paddingY + (index + 1) * lineHeight
        );
      });
      columnX += columnWidth + columnGap;
    });
  }

  function preferredTooltipColumnCount(cssWidth, lineCount) {
    if (lineCount <= 8) return 1;
    return Math.min(maxTooltipColumnCount(cssWidth), Math.ceil(lineCount / 8));
  }

  function maxTooltipColumnCount(cssWidth) {
    if (cssWidth >= 1120) return 5;
    if (cssWidth >= 860) return 4;
    if (cssWidth >= 520) return 3;
    return 2;
  }

  function chartTooltipLayout(ctx, titleLine, bodyLines, options) {
    const columnCount = Math.max(Math.min(options.columnCount || 1, bodyLines.length || 1), 1);
    const rowsPerColumn = Math.ceil(bodyLines.length / columnCount);
    const columns = [];
    const columnWidths = [];

    ctx.font = `700 ${options.fontSize}px system-ui, sans-serif`;
    const titleWidth = ctx.measureText(titleLine.text).width;

    ctx.font = `${options.fontSize}px system-ui, sans-serif`;
    for (let index = 0; index < columnCount; index += 1) {
      const column = bodyLines.slice(index * rowsPerColumn, (index + 1) * rowsPerColumn);
      columns.push(column);
      columnWidths.push(Math.ceil(Math.max(0, ...column.map((line) => ctx.measureText(line.text).width))));
    }

    const bodyWidth =
      columnWidths.reduce((sum, width) => sum + width, 0) + Math.max(columnWidths.length - 1, 0) * options.columnGap;
    const rowCount = Math.max(1, rowsPerColumn) + 1;

    return {
      boxHeight: options.paddingY * 2 + rowCount * options.lineHeight,
      boxWidth: Math.ceil(Math.max(titleWidth, bodyWidth) + options.paddingX * 2),
      columnCount,
      columns,
      columnWidths
    };
  }

  function truncateCanvasText(ctx, text, maxWidth) {
    if (ctx.measureText(text).width <= maxWidth) return text;
    if (maxWidth <= ctx.measureText("...").width) return "";

    let result = text;
    while (result.length > 0 && ctx.measureText(`${result}...`).width > maxWidth) {
      result = result.slice(0, -1);
    }

    return result ? `${result}...` : "";
  }

  function roundRect(ctx, x, y, width, height, radius) {
    const r = Math.min(radius, width / 2, height / 2);
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + width - r, y);
    ctx.quadraticCurveTo(x + width, y, x + width, y + r);
    ctx.lineTo(x + width, y + height - r);
    ctx.quadraticCurveTo(x + width, y + height, x + width - r, y + height);
    ctx.lineTo(x + r, y + height);
    ctx.quadraticCurveTo(x, y + height, x, y + height - r);
    ctx.lineTo(x, y + r);
    ctx.quadraticCurveTo(x, y, x + r, y);
    ctx.closePath();
  }

  function drawChartEmpty(ctx, width, height) {
    ctx.fillStyle = "#667079";
    ctx.font = "13px system-ui, sans-serif";
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.fillText(tr("historyCollecting", "История ещё собирается"), width / 2, height / 2);
  }

  function chartMaxY(rows, series, fixedMax, opts = {}) {
    if (Number.isFinite(Number(fixedMax))) return Number(fixedMax);
    let maxValue = 0;

    if (opts.stackedArea) {
      for (const row of rows) {
        const stackedValue = series.reduce((sum, item) => {
          const value = chartValue(row, item);
          return sum + (Number.isFinite(value) ? Math.max(value, 0) : 0);
        }, 0);
        maxValue = Math.max(maxValue, stackedValue);
      }
    }

    for (const item of [...series, ...(opts.overlays || [])]) {
      for (const row of rows) {
        const value = chartValue(row, item);
        if (Number.isFinite(value)) maxValue = Math.max(maxValue, value);
      }
    }
    if (maxValue <= 0) return 1;
    return niceChartMax(maxValue * 1.15);
  }

  function chartValue(row, item) {
    const raw = chartRawValue(row, item);
    if (!Number.isFinite(raw)) return null;
    return item.scale ? item.scale(raw) : raw;
  }

  function chartRawValue(row, item) {
    if (typeof item.value === "function") {
      const value = item.value(row);
      return value == null ? NaN : Number(value);
    }
    return Number(row[item.key]);
  }

  function niceChartMax(value) {
    const power = Math.pow(10, Math.floor(Math.log10(value)));
    const normalized = value / power;
    const step = normalized <= 2 ? 2 : normalized <= 5 ? 5 : 10;
    return step * power;
  }

  function formatAxisNumber(value) {
    if (value >= 100) return String(Math.round(value));
    if (value >= 10) return value.toFixed(1).replace(/\.0$/, "");
    return value.toFixed(2).replace(/0$/, "").replace(/\.0$/, "");
  }

  function formatAxisLabel(value, unit) {
    if (unit === "Mbps" && value >= 1000) return `${formatAxisNumber(value / 1000)} Gbps`;
    if (unit === "MB" && value >= 1024) return `${formatAxisNumber(value / 1024)} GB`;
    if (unit === "ms") return formatDurationMsShort(value);
    return `${formatAxisNumber(value)} ${unit || ""}`.trim();
  }

  function chartYAxisLabels(yMax, unit) {
    return Array.from({ length: 5 }, (_item, i) => {
      const value = yMax - (yMax * i) / 4;
      return formatAxisLabel(value, unit);
    });
  }

  function formatChartTooltipValue(raw, item, unit) {
    if (typeof item.format === "function") return item.format(raw);
    if (unit === "%") return formatPercent(raw);
    if (unit === "Mbps") return formatBitsPerSecond(raw);
    if (unit === "MB") return formatBytes(raw);
    return formatNumber(raw);
  }

  function formatTooltipTime(unixMs) {
    const date = new Date(unixMs);
    if (Number.isNaN(date.getTime())) return "-";
    return date.toLocaleString(currentLocale(), {
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit"
    });
  }

  function formatChartTime(unixMs) {
    const date = new Date(unixMs);
    if (state.historyRange === "1h" || state.historyRange === "6h") {
      return date.toLocaleTimeString(currentLocale(), { hour: "2-digit", minute: "2-digit" });
    }
    return date.toLocaleString(currentLocale(), { month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit" });
  }

  function renderHost(host) {
    renderMetricGrid(els.hostSummary, [
      { label: "Host", value: host.hostname || "-", detail: host.os || "-" },
      { label: "Uptime", value: formatDuration(host.uptimeSeconds), detail: "system" },
      { label: "BEAM uptime", value: formatDuration(host.beamUptimeSeconds), detail: "runtime" },
      { label: "Elixir / OTP", value: `${host.elixirVersion || "-"} / ${host.otpRelease || "-"}`, detail: "release" }
    ]);
  }

  function renderHardware(hardware) {
    els.hardwareInfo.innerHTML = "";

    const sections = [
      hardwareSystemRows(hardware.system || {}),
      hardwareCpuRows(hardware.cpu || {}),
      hardwareMemoryRows(hardware.memory || {}),
      hardwareGpuRows(hardware.gpus || []),
      hardwareDiskRows(hardware.blockDevices || [])
    ].filter((section) => section.rows.length > 0);

    if (sections.length === 0) {
      const empty = document.createElement("div");
      empty.className = "empty";
      empty.textContent = tr("serverConfigUnavailable", "Данные о конфигурации сервера недоступны");
      els.hardwareInfo.appendChild(empty);
      return;
    }

    for (const section of sections) {
      const block = document.createElement("div");
      block.className = "hardware-section";

      const title = document.createElement("div");
      title.className = "hardware-title";
      title.textContent = section.title;
      block.appendChild(title);

      for (const row of section.rows) {
        const item = document.createElement("div");
        item.className = "hardware-row";

        const label = document.createElement("span");
        label.textContent = row.label;
        item.appendChild(label);

        const value = document.createElement("strong");
        value.textContent = row.value;
        item.appendChild(value);

        block.appendChild(item);
      }

      els.hardwareInfo.appendChild(block);
    }
  }

  function hardwareSystemRows(system) {
    return {
      title: tr("system", "Система"),
      rows: [
        rowIfPresent(tr("model", "Модель"), [system.vendor, system.product].filter(Boolean).join(" ")),
        rowIfPresent(tr("board", "Плата"), system.board),
        rowIfPresent(tr("architecture", "Архитектура"), system.architecture),
        rowIfPresent("Kernel", system.kernel)
      ].filter(Boolean)
    };
  }

  function hardwareCpuRows(cpu) {
    const models = Array.isArray(cpu.models) ? cpu.models : [];
    return {
      title: "CPU",
      rows: [
        rowIfPresent(tr("model", "Модель"), cpu.model || models.map((item) => item.model).filter(Boolean).join(", ")),
        rowIfPresent(tr("logicalCores", "Логические ядра"), cpu.logicalCores),
        rowIfPresent(tr("sockets", "Сокеты"), cpu.physicalPackages),
        ...models.map((item) => rowIfPresent(tr("configuration", "Конфигурация"), `${item.count || 1}x ${item.model || "-"}`))
      ].filter(Boolean)
    };
  }

  function hardwareMemoryRows(memory) {
    return {
      title: "RAM",
      rows: [
        rowIfPresent(tr("total", "Всего"), formatBytes(memory.totalBytes)),
        rowIfPresent("Swap", formatBytes(memory.swapTotalBytes))
      ].filter(Boolean)
    };
  }

  function hardwareGpuRows(gpus) {
    return {
      title: "GPU",
      rows: gpus
        .map((gpu, index) => rowIfPresent(gpu.slot || `GPU ${index + 1}`, gpu.model))
        .filter(Boolean)
    };
  }

  function hardwareDiskRows(devices) {
    const rows = flattenBlockDevices(devices)
      .filter((device) => ["disk", "raid", "rom"].includes(device.type))
      .map((device) => {
        const kind = device.rotational === true ? "HDD" : device.rotational === false ? "SSD/NVMe" : device.type || "disk";
        const detail = [
          device.model,
          formatBytes(device.sizeBytes),
          kind,
          device.transport,
          device.mountpoint ? `mount ${device.mountpoint}` : ""
        ]
          .filter(Boolean)
          .join(" · ");
        return rowIfPresent(device.name || device.type || "disk", detail);
      })
      .filter(Boolean);

    return { title: "HDD / SSD", rows };
  }

  function flattenBlockDevices(devices) {
    if (!Array.isArray(devices)) return [];
    return devices.flatMap((device) => [device, ...flattenBlockDevices(device.children || [])]);
  }

  function rowIfPresent(label, value) {
    if (value == null || value === "" || value === "-") return null;
    return { label, value: String(value) };
  }

  function renderCpu(cpu, previousCpu, pressure = {}, previousPressure = null, elapsed = null) {
    const aggregate = cpu.aggregate || null;
    const cores = Array.isArray(cpu.cores) ? cpu.cores : [];
    const aggregateUsage = cachedCpuUsage(
      "aggregate",
      numberOrNull(aggregate && aggregate.usagePercent) ??
        cpuUsage(aggregate, previousCpu && previousCpu.aggregate)
    );
    const load = cpu.loadAverage;
    const loadText = load
      ? `${formatNumber(load.oneMinute)} / ${formatNumber(load.fiveMinute)} / ${formatNumber(load.fifteenMinute)}`
      : "-";
    const processText = load && load.runningProcesses != null ? `${load.runningProcesses}/${load.totalProcesses}` : "-";
    const softirqs = pressure.softirqs || {};
    const previousSoftirqs = previousPressure && previousPressure.softirqs;
    const pressureRates = state.lastSystemPressureRates;
    const contextSwitchRate = cachedCounterRate(
      pressureRates,
      "contextSwitches",
      pressure.contextSwitches,
      previousPressure && previousPressure.contextSwitches,
      elapsed
    );
    const processesCreatedRate = cachedCounterRate(
      pressureRates,
      "processesCreated",
      pressure.processesCreated,
      previousPressure && previousPressure.processesCreated,
      elapsed
    );
    const softirqRate = cachedCounterRate(
      pressureRates,
      "softirqTotal",
      softirqs.total,
      previousSoftirqs && previousSoftirqs.total,
      elapsed
    );
    const netRxSoftirqRate = cachedCounterRate(
      pressureRates,
      "softirqNetRx",
      softirqs.netRx,
      previousSoftirqs && previousSoftirqs.netRx,
      elapsed
    );
    const netTxSoftirqRate = cachedCounterRate(
      pressureRates,
      "softirqNetTx",
      softirqs.netTx,
      previousSoftirqs && previousSoftirqs.netTx,
      elapsed
    );

    renderMetricGrid(els.cpuOverview, [
      { label: "CPU", value: formatPercent(aggregateUsage), detail: tr("usage", "загрузка") },
      { label: tr("cores", "Ядра"), value: cpu.logicalCores || cores.length || "-", detail: `${cpu.schedulersOnline || "-"} schedulers` },
      { label: "Load avg", value: loadText, detail: tr("loadAvgMinutes", "1 / 5 / 15 мин") },
      { label: "Runnable", value: processText, detail: "processes" },
      {
        label: "Context switches",
        value: formatOpsRate(contextSwitchRate),
        detail: `fork ${formatOpsRate(processesCreatedRate)} · run ${formatCount(pressure.procsRunning)} · block ${formatCount(pressure.procsBlocked)}`
      },
      {
        label: "SoftIRQ",
        value: formatOpsRate(softirqRate),
        detail: `rx ${formatOpsRate(netRxSoftirqRate)} · tx ${formatOpsRate(netTxSoftirqRate)}`
      }
    ]);

    els.cpuCores.innerHTML = "";
    for (const core of cores) {
      const previousCores = previousCpu && Array.isArray(previousCpu.cores) ? previousCpu.cores : [];
      const prevCore = previousCores.find((item) => item.name === core.name);
      const usage = numberOrNull(core.usagePercent) ?? cpuUsage(core, prevCore);
      els.cpuCores.appendChild(barRow(core.name, cachedCpuUsage(core.name, usage)));
    }
  }

  function renderMemory(memory) {
    const usedPercent = percent(memory.usedBytes, memory.totalBytes);
    const swapUsed = subtract(memory.swapTotalBytes, memory.swapFreeBytes);

    renderMetricGrid(els.memoryOverview, [
      {
        label: "RAM",
        value: formatPercent(usedPercent),
        detail: `${formatBytes(memory.usedBytes)} / ${formatBytes(memory.totalBytes)}`,
        bar: usedPercent
      },
      {
        label: "Available",
        value: formatBytes(memory.availableBytes),
        detail: `free ${formatBytes(memory.freeBytes)}`
      },
      {
        label: "Swap",
        value: formatBytes(swapUsed),
        detail: `${formatBytes(memory.swapTotalBytes)} total`,
        bar: percent(swapUsed, memory.swapTotalBytes)
      },
      {
        label: "BEAM",
        value: formatBytes(memory.serviceBeamRssBytes ?? memory.beamTotalBytes),
        detail:
          memory.serviceBeamRssBytes == null
            ? `${formatBytes(memory.beamProcessBytes)} processes`
            : `${formatBytes(memory.beamTotalBytes)} runtime`
      }
    ]);
  }

  function renderStorage(storage) {
    const summary = storage.summary || {};
    const volumes = Array.isArray(storage.volumes) ? storage.volumes : [];
    const total = summary.total || volumes.length || 0;

    if (els.storageSummary) {
      renderMetricGrid(els.storageSummary, [
        { label: tr("storageVolumesShort", "Тома"), value: `${summary.online || 0}/${total}`, detail: tr("storageOnlineShort", "онлайн") },
        {
          label: tr("storageWritable", "Доступно для записи"),
          value: `${summary.writable || 0}/${summary.enabled || total}`,
          detail: tr("storageEnabled", "включён")
        },
        { label: tr("storageActiveWrites", "Активные записи"), value: summary.activeWrites || 0, detail: tr("storageSegments", "сегменты") },
        { label: tr("storageRetention", "Очистка"), value: summary.retentionPending || 0, detail: tr("storagePending", "ожидает") }
      ]);
    }

    if (!els.storageVolumeHealth) return;
    els.storageVolumeHealth.replaceChildren();

    if (storage.error) {
      const item = document.createElement("div");
      item.className = "storage-health-item is-bad";
      item.textContent = storage.error;
      els.storageVolumeHealth.appendChild(item);
      return;
    }

    if (volumes.length === 0) {
      const item = document.createElement("div");
      item.className = "storage-health-item";
      item.textContent = tr("storageVolumesNotConfigured", "Тома хранения не настроены");
      els.storageVolumeHealth.appendChild(item);
      return;
    }

    volumes.forEach((volume) => {
      const item = document.createElement("div");
      item.className = `storage-health-item ${storageHealthClass(volume)}`;

      const title = document.createElement("strong");
      title.textContent = `${volume.id || "-"} · ${storageStateLabel(volume.state || "unknown")}`;

      const detail = document.createElement("span");
      detail.textContent = [
        tr("storageUsedValue", "{value} использовано", { value: formatPercent(volume.usedPercent) }),
        tr("storageFreeValue", "{value} свободно", { value: formatBytes(volume.freeBytes) }),
        tr("storageActiveWritesValue", "{count} активных записей", { count: volume.activeWriteCount || 0 }),
        tr("storageRetentionPendingValue", "{count} ожидает", { count: volume.retentionPendingCount || 0 })
      ].join(" · ");

      item.append(title, detail);
      els.storageVolumeHealth.appendChild(item);
    });
  }

  function storageHealthClass(volume) {
    if (volume.writable) return "is-good";
    if (volume.online || volume.state === "disabled") return "is-neutral";
    return "is-bad";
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
      default:
        return value || tr("unknown", "неизвестно");
    }
  }

  function renderProcesses(processes, cpu, previous) {
    const summary = processes.summary || {};
    renderMetricGrid(els.processSummary, [
      { label: tr("total", "Всего"), value: summary.total || 0, detail: "processes" },
      { label: "Running", value: summary.running || 0, detail: `sleeping ${summary.sleeping || 0}` },
      { label: "Threads", value: summary.threads || 0, detail: "total" },
      { label: "Zombie", value: summary.zombie || 0, detail: `D ${summary.diskSleep || 0}, T ${summary.stopped || 0}` }
    ]);

    const rows = topProcessRows(processes, cpu, previous).slice(0, 12);
    els.processTable.innerHTML = "";

    if (rows.length === 0) {
      emptyRow(els.processTable, 6, tr("noProcessData", "Нет данных по процессам"));
      return;
    }

    for (const row of rows) {
      const tr = document.createElement("tr");
      appendCell(tr, row.pid == null ? "-" : row.pid);
      appendCell(tr, processDisplayName(row));
      appendCell(tr, row.stateLabel || row.state || "-");
      appendCell(tr, row.cpuPercent == null ? "-" : formatPercent(row.cpuPercent));
      appendCell(tr, formatBytes(row.rssBytes));
      appendCell(tr, row.threads == null ? "-" : row.threads);
      els.processTable.appendChild(tr);
    }
  }

  function topProcessRows(processes, cpu, previous) {
    const samples = processes.samples || [];
    const rows = samples.length > 0 ? samples : uniqueProcessRows([processes.topCpu, processes.topCpuTime, processes.topMemory]);

    if (!previous || !previous.processes || !previous.cpu || !cpu.aggregate || !previous.cpu.aggregate) {
      return rows
        .map((item) => ({ ...item, cpuPercent: cachedProcessCpu(item.pid, numberOrNull(item.cpuPercent)) }))
        .sort(compareProcessRows);
    }

    const previousSamples = previous.processes.samples || [];
    const previousRows =
      samples.length > 0
        ? previousSamples
        : uniqueProcessRows([previous.processes.topCpu, previous.processes.topCpuTime, previous.processes.topMemory]);
    const previousByPid = new Map(previousRows.map((item) => [item.pid, item]));
    const totalDelta = cpu.aggregate.total - previous.cpu.aggregate.total;
    const cores = cpu.logicalCores || (cpu.cores || []).length || 1;

    return rows
      .map((item) => {
        const prev = previousByPid.get(item.pid);
        const delta = prev ? item.cpuTimeJiffies - prev.cpuTimeJiffies : null;
        const computedCpuPercent = delta != null && totalDelta > 0 ? Math.max((delta / totalDelta) * cores * 100, 0) : null;
        const cpuPercent = cachedProcessCpu(item.pid, numberOrNull(item.cpuPercent) ?? computedCpuPercent);
        return { ...item, cpuPercent };
      })
      .sort(compareProcessRows);
  }

  function compareProcessRows(left, right) {
    const cpuDiff = (right.cpuPercent || 0) - (left.cpuPercent || 0);
    if (cpuDiff !== 0) return cpuDiff;
    return (right.rssBytes || 0) - (left.rssBytes || 0);
  }

  function processDisplayName(row) {
    const name = row.name || "-";
    const unit = typeof row.serviceUnit === "string" && row.serviceUnit ? row.serviceUnit.replace(/\.service$/, "") : "";
    const role = typeof row.serviceRole === "string" && row.serviceRole ? row.serviceRole : "";
    const suffix = unit || role;
    return suffix ? `${name} · ${suffix}` : name;
  }

  function renderIngestProfile(profile) {
    if (!els.ingestSummary || !els.ingestTable) return;

    const summary = profile.summary || {};
    const directSegmentTotalMsPerSecond = sumNumbers([
      summary.totalDirectSegmentOpenMsPerSecond,
      summary.totalDirectSegmentCloseMsPerSecond
    ]);
    const cpuStats = summaryStreamStat(summary, "cpuPercent", "totalCpuPercent", "sampledCpuStreams");
    const packetStats = summaryStreamStat(summary, "packetsPerSecond", "totalPacketsPerSecond", "runningStreams");
    const inputByteStats = summaryStreamStat(summary, "inputBytesPerSecond", "totalInputBytesPerSecond", "runningStreams");
    const inputReadCallStats = summaryStreamStat(
      summary,
      "inputReadCallsPerSecond",
      "totalInputReadCallsPerSecond",
      "runningStreams"
    );
    const packetStageStats = summaryStreamStat(
      summary,
      "packetProcessMsPerSecond",
      "totalPacketProcessMsPerSecond",
      "runningStreams"
    );
    const archiveBrokerStats = summaryStreamStat(
      summary,
      "archiveTargetWaitMsPerSecond",
      "totalArchiveTargetWaitMsPerSecond",
      "runningStreams"
    );
    const directSegmentStats = summaryStreamStat(
      summary,
      "directSegmentMsPerSecond",
      null,
      "runningStreams",
      directSegmentTotalMsPerSecond
    );
    const directWriteStats = summaryStreamStat(
      summary,
      "directOutputWriteMsPerSecond",
      "totalDirectOutputWriteMsPerSecond",
      "runningStreams"
    );
    const directFileWriteStats = summaryStreamStat(
      summary,
      "directFileWriteMsPerSecond",
      "totalDirectFileWriteMsPerSecond",
      "runningStreams"
    );
    const directIoGatewayStats = summaryStreamStat(
      summary,
      "directIoGatewayWaitMsPerSecond",
      "totalDirectIoGatewayWaitMsPerSecond",
      "runningStreams"
    );
    renderMetricGrid(els.ingestSummary, [
      {
        label: "Ingest CPU",
        value: formatAverageStat(cpuStats, formatPercent),
        detail: statRangeDetail(cpuStats, formatPercent, "sampled")
      },
      { label: "Running", value: summary.runningStreams || 0, detail: `${summary.sampledCpuStreams || 0} with CPU sample` },
      {
        label: "Lifecycle",
        value: ingestLifecycleValue(summary),
        detail: ingestLifecycleDetail(summary)
      },
      {
        label: "Packets",
        value: formatAverageStat(packetStats, (value) => `${formatNumber(value)}/s`),
        detail: statRangeDetail(packetStats, (value) => `${formatNumber(value)}/s`)
      },
      {
        label: "Input bytes",
        value: formatAverageStat(inputByteStats, formatRate),
        detail: inputByteSummaryDetail(summary, inputByteStats)
      },
      {
        label: "Input read",
        value: formatAverageStat(inputReadCallStats, (value) => `${formatNumber(value)} calls/s`),
        detail: inputReadSummaryDetail(summary, inputReadCallStats)
      },
      {
        label: "Source",
        value: breakdownCountsValue(summary.sourceBreakdown || summary.sourceSchemes),
        detail: breakdownStageDetail(summary.sourceBreakdown)
      },
      {
        label: "RTSP transport",
        value: breakdownCountsValue(summary.rtspTransportBreakdown || summary.rtspTransports),
        detail: breakdownStageDetail(summary.rtspTransportBreakdown)
      },
      {
        label: "Archive mode",
        value: breakdownCountsValue(summary.outputModes),
        detail: archiveModeSummaryDetail(summary)
      },
      {
        label: "Video profiles",
        value: videoProfileSummaryValue(summary.videoProfileBreakdown),
        detail: breakdownStageDetail(summary.videoProfileBreakdown)
      },
      {
        label: "Packet stage",
        value: formatAverageStat(packetStageStats, formatMsPerSecond),
        detail: statRangeDetail(packetStageStats, formatMsPerSecond)
      },
      {
        label: "ArchiveBroker",
        value: formatAverageStat(archiveBrokerStats, formatMsPerSecond),
        detail: statRangeDetail(archiveBrokerStats, formatMsPerSecond)
      },
      {
        label: "Direct segment",
        value: formatAverageStat(directSegmentStats, formatMsPerSecond),
        detail: statRangeDetail(directSegmentStats, formatMsPerSecond)
      },
      {
        label: "Movenc write",
        value: formatAverageStat(directWriteStats, formatMsPerSecond),
        detail: directWriteSummaryDetail(summary)
      },
      {
        label: "File write",
        value: directFileSummaryValue(summary),
        detail: directFileSummaryDetail(summary, directFileWriteStats, directIoGatewayStats)
      },
      {
        label: "Direct mux",
        value: directMuxSummaryValue(summary),
        detail: directMuxSummaryDetail(summary)
      }
    ]);

    els.ingestTable.innerHTML = "";

    if (profile.error) {
      emptyRow(els.ingestTable, 9, tr("ingestProfileError", "Ошибка ingest profile: {error}", { error: profile.error }));
      return;
    }

    const rows = Array.isArray(profile.streams) ? profile.streams.slice(0, 50) : [];

    if (rows.length === 0) {
      emptyRow(els.ingestTable, 9, tr("noRunningIngestCpuSamples", "Нет running ingest streams с CPU sample"));
      return;
    }

    for (const row of rows) {
      const tr = document.createElement("tr");
      appendCell(tr, row.name || "-");
      appendCell(tr, row.producer || "-");
      appendCell(tr, formatPercent(row.cpuPercent));
      appendCell(tr, formatNumber(row.packetsPerSecond));
      appendCell(tr, formatMsPerSecond(row.inputReadMsPerSecond));
      appendCell(tr, formatMsPerSecond(row.timestampNormalizeMsPerSecond));
      appendCell(tr, formatMsPerSecond(row.writePacketMsPerSecond));
      appendCell(tr, nativeStageBreakdown(row));
      appendCell(tr, row.nativeThreadId || row.osPid || "-");
      els.ingestTable.appendChild(tr);
    }
  }

  function summaryStreamStat(summary, key, totalKey, countKey, explicitTotal = null) {
    const stats = summary && summary.streamStats && summary.streamStats[key];
    const avg = numberOrNull(stats && stats.avg);
    if (avg != null) return stats;

    const total = explicitTotal != null ? numberOrNull(explicitTotal) : numberOrNull(summary && summary[totalKey]);
    const count = numberOrNull(summary && summary[countKey]);
    if (total == null || count == null || count <= 0) return null;

    return { avg: total / count, count };
  }

  function formatAverageStat(stats, formatter) {
    const avg = numberOrNull(stats && stats.avg);
    return avg == null ? "-" : `avg ${formatter(avg)}`;
  }

  function statRangeDetail(stats, formatter, countLabel = "streams") {
    const parts = [];
    const count = numberOrNull(stats && stats.count);
    const min = numberOrNull(stats && stats.min);
    const max = numberOrNull(stats && stats.max);

    if (count != null && count > 0) parts.push(`${formatCount(count)} ${countLabel}`);
    if (min != null) parts.push(`min ${formatter(min)}`);
    if (max != null) parts.push(`max ${formatter(max)}`);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function inputByteSummaryDetail(summary, inputByteStats) {
    const parts = [];
    const totalBytes = numberOrNull(summary && summary.totalInputBytesPerSecond);
    const avgPacketBytes = numberOrNull(summary && summary.totalAvgInputPacketBytes);
    const readCpuPerMb = numberOrNull(summary && summary.totalInputReadCpuMsPerMegabyte);
    const processCpuPerMb = numberOrNull(summary && summary.totalPacketProcessCpuMsPerMegabyte);
    const packetBuckets = packetSizeBucketsText(summary && summary.totalPacketSizeBucketsPerSecond);

    if (totalBytes != null) parts.push(`total ${formatRate(totalBytes)}`);
    if (avgPacketBytes != null) parts.push(`${formatBytes(avgPacketBytes)}/pkt`);
    if (packetBuckets) parts.push(packetBuckets);
    if (readCpuPerMb != null) parts.push(`readCPU ${formatNumber(readCpuPerMb)} ms/MB`);
    if (processCpuPerMb != null) parts.push(`procCPU ${formatNumber(processCpuPerMb)} ms/MB`);

    const range = statRangeDetail(inputByteStats, formatRate);
    if (range && range !== "-") parts.push(range);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function inputReadSummaryDetail(summary, inputReadCallStats) {
    const parts = [];
    const packetsPerCall = numberOrNull(summary && summary.totalInputReadPacketsPerCall);
    const emptyPerCall = numberOrNull(summary && summary.totalInputReadEmptyPerCall);
    const errorsPerCall = numberOrNull(summary && summary.totalInputReadErrorsPerCall);
    const cpuPerCall = numberOrNull(summary && summary.totalInputReadCpuMsPerCall);
    const errorsPerSecond = numberOrNull(summary && summary.totalInputReadErrorsPerSecond);

    if (packetsPerCall != null) parts.push(`${formatNumber(packetsPerCall)} pkt/call`);
    if (emptyPerCall != null) parts.push(`${formatNumber(emptyPerCall)} empty/call`);
    if (errorsPerCall != null) parts.push(`${formatNumber(errorsPerCall)} err/call`);
    if (cpuPerCall != null) parts.push(`${formatNumber(cpuPerCall)} ms/call`);
    if (errorsPerSecond != null && errorsPerSecond > 0) parts.push(`${formatNumber(errorsPerSecond)} err/s`);

    const range = statRangeDetail(inputReadCallStats, (value) => `${formatNumber(value)} calls/s`);
    if (range && range !== "-") parts.push(range);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function ingestLifecycleValue(summary) {
    if (!summary) return "-";
    const recent1m = numberOrNull(summary.recentFfmpegStarts1m);
    const recent5m = numberOrNull(summary.recentFfmpegStarts5m);
    if (recent1m == null && recent5m == null) return "-";
    return `${formatCount(recent1m || 0)} <1m · ${formatCount(recent5m || 0)} <5m`;
  }

  function ingestLifecycleDetail(summary) {
    if (!summary) return "-";
    const parts = [];
    const recent15m = numberOrNull(summary.recentFfmpegStarts15m);
    const minUptime = numberOrNull(summary.ffmpegUptimeMinSeconds);
    const avgUptime = numberOrNull(summary.ffmpegUptimeAvgSeconds);
    const maxUptime = numberOrNull(summary.ffmpegUptimeMaxSeconds);

    if (recent15m != null) parts.push(`${formatCount(recent15m)} <15m`);
    if (minUptime != null) parts.push(`min ${formatDurationMsShort(minUptime * 1000)}`);
    if (avgUptime != null) parts.push(`avg ${formatDurationMsShort(avgUptime * 1000)}`);
    if (maxUptime != null) parts.push(`max ${formatDurationMsShort(maxUptime * 1000)}`);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function nativePacketDetail(item, prefix) {
    return compactStageText([
      ["read", `${prefix}InputReadMsPerSecond`],
      ["readCPU", `${prefix}InputReadCpuMsPerSecond`],
      ["ts", `${prefix}TimestampNormalizeMsPerSecond`],
      ["mux", `${prefix}WritePacketMsPerSecond`],
      ["out", `${prefix}DirectOutputWriteMsPerSecond`],
      ["outCPU", `${prefix}DirectOutputWriteCpuMsPerSecond`],
      ["bsf", `${prefix}BitstreamFilterMsPerSecond`],
      ["aac", `${prefix}AudioTranscodeMsPerSecond`],
      ["rtc", `${prefix}WebrtcBroadcastMsPerSecond`]
    ], item);
  }

  function archiveTargetDetail(item, prefix) {
    const parts = compactStageParts([
      ["wait", `${prefix}ArchiveTargetWaitMsPerSecond`],
      ["mkdir", `${prefix}ArchiveTargetMkdirMsPerSecond`],
      ["notify", `${prefix}ArchiveCommitNotifyMsPerSecond`]
    ], item);
    const requests = numberOrNull(item[`${prefix}ArchiveTargetRequestsPerSecond`]);
    const localRequests = numberOrNull(item[`${prefix}ArchiveTargetLocalRequestsPerSecond`]);
    const commits = numberOrNull(item[`${prefix}ArchiveCommitEventsPerSecond`]);
    if (requests != null) parts.push(`req ${formatNumber(requests)}/s`);
    if (localRequests != null) parts.push(`local ${formatNumber(localRequests)}/s`);
    if (commits != null) parts.push(`commit ${formatNumber(commits)}/s`);
    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function directSegmentDetail(item, prefix) {
    return compactStageText([
      ["out", `${prefix}DirectOutputOpenMsPerSecond`],
      ["hdr", `${prefix}DirectWriteHeaderMsPerSecond`],
      ["mux", `${prefix}DirectMuxSelfMsPerSecond`],
      ["muxTotal", `${prefix}DirectMuxTotalMsPerSecond`],
      ["mux1", `${prefix}DirectMuxSingleStreamSelfMsPerSecond`],
      ["mux1Total", `${prefix}DirectMuxSingleStreamMsPerSecond`],
      ["mux1CPU", `${prefix}DirectMuxSingleStreamCpuMsPerSecond`],
      ["muxN", `${prefix}DirectMuxFastMultiStreamSelfMsPerSecond`],
      ["muxNTotal", `${prefix}DirectMuxFastMultiStreamMsPerSecond`],
      ["muxNCPU", `${prefix}DirectMuxFastMultiStreamCpuMsPerSecond`],
      ["fallback", `${prefix}DirectMuxReorderFallbackSelfMsPerSecond`],
      ["fallbackTotal", `${prefix}DirectMuxReorderFallbackMsPerSecond`],
      ["fallbackCPU", `${prefix}DirectMuxReorderFallbackCpuMsPerSecond`],
      ["write", `${prefix}DirectOutputWriteMsPerSecond`],
      ["file", `${prefix}DirectFileWriteMsPerSecond`],
      ["flush", `${prefix}DirectFileFlushMsPerSecond`],
      ["seek", `${prefix}DirectFileSeekMsPerSecond`],
      ["trailer", `${prefix}DirectWriteTrailerMsPerSecond`],
      ["patch", `${prefix}DirectMp4PatchMsPerSecond`],
      ["tfdt", `${prefix}DirectTfdtPatchMsPerSecond`],
      ["videoPatch", `${prefix}DirectVideoTimelinePatchMsPerSecond`],
      ["timelinePatch", `${prefix}DirectContinuousTimelinePatchMsPerSecond`],
      ["rename", `${prefix}DirectRenameMsPerSecond`]
    ], item);
  }

  function directMuxSummaryValue(summary) {
    const modes = summary.directMuxModes || {};
    const entries = Object.entries(modes)
      .map(([mode, count]) => [mode, numberOrNull(count)])
      .filter(([, count]) => count != null && count > 0)
      .sort(compareMuxModeEntries);

    if (entries.length === 0) return "-";

    return entries.map(([mode, count]) => `${directMuxModeLabel(mode)} ${formatCount(count)}`).join(" · ");
  }

  function directMuxSummaryDetail(summary) {
    const parts = [];
    const fragmentModes = summary.directMp4FragmentModes || {};
    const fragmentEntries = Object.entries(fragmentModes)
      .map(([mode, count]) => [mode, numberOrNull(count)])
      .filter(([, count]) => count != null && count > 0)
      .sort(compareMuxModeEntries);
    const fallbackRate = numberOrNull(summary.totalDirectReorderFallbacksPerSecond);
    const maxGapMs = numberOrNull(summary.directReorderFallbackMaxGapMs);
    const muxCpuParts = compactStageParts([
      ["mux", "totalDirectMuxSelfMsPerSecond"],
      ["mux1CPU", "totalDirectMuxSingleStreamCpuMsPerSecond"],
      ["mux1Self", "totalDirectMuxSingleStreamSelfMsPerSecond"],
      ["muxNCPU", "totalDirectMuxFastMultiStreamCpuMsPerSecond"],
      ["muxNSelf", "totalDirectMuxFastMultiStreamSelfMsPerSecond"],
      ["fallbackSelf", "totalDirectMuxReorderFallbackSelfMsPerSecond"],
      ["fallbackCPU", "totalDirectMuxReorderFallbackCpuMsPerSecond"]
    ], summary);

    if (fragmentEntries.length > 0) {
      parts.push(fragmentEntries.map(([mode, count]) => `frag ${mode} ${formatCount(count)}`).join(" / "));
    }
    if (muxCpuParts.length > 0) parts.push(muxCpuParts.join(" · "));
    if (fallbackRate != null) parts.push(`fallback ${formatNumber(fallbackRate)}/s`);
    if (maxGapMs && maxGapMs > 0) parts.push(`gap ${formatNumber(maxGapMs)} ms`);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function compareMuxModeEntries(left, right) {
    const order = { fast: 0, reorder_fallback: 1 };
    const leftOrder = order[left[0]] ?? 99;
    const rightOrder = order[right[0]] ?? 99;
    if (leftOrder !== rightOrder) return leftOrder - rightOrder;
    return String(left[0]).localeCompare(String(right[0]));
  }

  function directMuxModeLabel(mode) {
    return mode === "reorder_fallback" ? "fallback" : mode;
  }

  function nativeStageBreakdown(row) {
    const parts = [
      compactStageText([
        ["readCPU", "inputReadCpuMsPerSecond"],
        ["proc", "packetProcessMsPerSecond"],
        ["procCPU", "packetProcessCpuMsPerSecond"],
        ["fill", "directPacketTimestampFillMsPerSecond"],
        ["sample", "directPacketWebrtcSampleMsPerSecond"],
        ["tpl", "directPacketTemplateRepairMsPerSecond"],
        ["ready", "directPacketHeaderReadyCheckMsPerSecond"],
        ["rot", "directPacketRotateCheckMsPerSecond"],
        ["hevc", "directPacketHevcProbeMsPerSecond"],
        ["resid", "directPacketProcessResidualMsPerSecond"],
        ["bsf", "bitstreamFilterMsPerSecond"],
        ["aac", "audioTranscodeMsPerSecond"],
        ["rtc", "webrtcBroadcastMsPerSecond"]
      ], row),
      compactStageText([
        ["broker", "archiveTargetWaitMsPerSecond"],
        ["mkdir", "archiveTargetMkdirMsPerSecond"],
        ["notify", "archiveCommitNotifyMsPerSecond"]
      ], row),
      compactStageText([
        ["open", "directSegmentOpenMsPerSecond"],
        ["close", "directSegmentCloseMsPerSecond"],
        ["mux", "directMuxSelfMsPerSecond"],
        ["muxTotal", "directMuxTotalMsPerSecond"],
        ["mux1", "directMuxSingleStreamSelfMsPerSecond"],
        ["mux1Total", "directMuxSingleStreamMsPerSecond"],
        ["mux1CPU", "directMuxSingleStreamCpuMsPerSecond"],
        ["mux1WriteCPU", "directOutputWriteSingleStreamCpuMsPerSecond"],
        ["muxN", "directMuxFastMultiStreamSelfMsPerSecond"],
        ["muxNTotal", "directMuxFastMultiStreamMsPerSecond"],
        ["muxNCPU", "directMuxFastMultiStreamCpuMsPerSecond"],
        ["muxNWriteCPU", "directOutputWriteFastMultiStreamCpuMsPerSecond"],
        ["fallback", "directMuxReorderFallbackSelfMsPerSecond"],
        ["fallbackTotal", "directMuxReorderFallbackMsPerSecond"],
        ["fallbackCPU", "directMuxReorderFallbackCpuMsPerSecond"],
        ["fallbackWriteCPU", "directOutputWriteReorderFallbackCpuMsPerSecond"],
        ["movencWrite", "directOutputWriteMsPerSecond"],
        ["movencCPU", "directOutputWriteCpuMsPerSecond"],
        ["file", "directFileWriteMsPerSecond"],
        ["fileFlush", "directFileFlushMsPerSecond"],
        ["fileSeek", "directFileSeekMsPerSecond"],
        ["patch", "directMp4PatchMsPerSecond"],
        ["tfdt", "directTfdtPatchMsPerSecond"],
        ["videoPatch", "directVideoTimelinePatchMsPerSecond"],
        ["timelinePatch", "directContinuousTimelinePatchMsPerSecond"],
        ["rename", "directRenameMsPerSecond"]
      ], row),
      directWriteIoText(row),
      directVideoTimelineRepairText(row),
      directMuxModeText(row),
      archiveModeText(row),
      ingestInputText(row)
    ].filter((part) => part && part !== "-");

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function breakdownCountsValue(breakdown) {
    const entries = breakdownEntries(breakdown);
    if (entries.length === 0) return "-";
    return entries.slice(0, 3).map(([key, item]) => `${key} ${formatCount(item.streams || item)}`).join(" · ");
  }

  function videoProfileSummaryValue(breakdown) {
    const entries = breakdownEntriesByPressure(breakdown);
    if (entries.length === 0) return "-";
    return entries.slice(0, 3).map(([key, item]) => `${key} ${formatCount(item.streams || 0)}`).join(" · ");
  }

  function breakdownStageDetail(breakdown) {
    const entries = breakdownEntries(breakdown);
    if (entries.length === 0) return "-";

    return entries.slice(0, 2).map(([key, item]) => {
      const parts = [`${key}`];
      const readCpu = numberOrNull(item.inputReadCpuMsPerSecond);
      const processCpu = numberOrNull(item.packetProcessCpuMsPerSecond);
      const writeCpu = numberOrNull(item.directOutputWriteCpuMsPerSecond);
      const packets = numberOrNull(item.packetsPerSecond);
      const inputBytes = numberOrNull(item.inputBytesPerSecond);
      const avgInputPacketBytes = numberOrNull(item.avgInputPacketBytes);
      const ratio = numberOrNull(item.inputReadCpuRatio);
      const readCpuPerPacket = numberOrNull(item.inputReadCpuMsPerPacket);
      const readCpuPerMb = numberOrNull(item.inputReadCpuMsPerMegabyte);
      const readCpuPerCall = numberOrNull(item.inputReadCpuMsPerCall);
      const packetsPerCall = numberOrNull(item.inputReadPacketsPerCall);
      const emptyPerCall = numberOrNull(item.inputReadEmptyPerCall);
      const errorsPerCall = numberOrNull(item.inputReadErrorsPerCall);

      if (readCpu != null) parts.push(`readCPU ${formatMsPerSecond(readCpu)}`);
      if (processCpu != null) parts.push(`procCPU ${formatMsPerSecond(processCpu)}`);
      if (writeCpu != null) parts.push(`writeCPU ${formatMsPerSecond(writeCpu)}`);
      if (packets != null) parts.push(`${formatNumber(packets)} pkt/s`);
      if (readCpuPerPacket != null) parts.push(`readCPU/pkt ${formatNumber(readCpuPerPacket)} ms`);
      if (readCpuPerCall != null) parts.push(`readCPU/call ${formatNumber(readCpuPerCall)} ms`);
      if (packetsPerCall != null) parts.push(`${formatNumber(packetsPerCall)} pkt/call`);
      if (emptyPerCall != null && emptyPerCall > 0) parts.push(`${formatNumber(emptyPerCall)} empty/call`);
      if (errorsPerCall != null && errorsPerCall > 0) parts.push(`${formatNumber(errorsPerCall)} err/call`);
      if (readCpuPerMb != null) parts.push(`readCPU/MB ${formatNumber(readCpuPerMb)} ms`);
      if (inputBytes != null) parts.push(`in ${formatRate(inputBytes)}`);
      if (avgInputPacketBytes != null) parts.push(`${formatBytes(avgInputPacketBytes)}/pkt`);
      if (ratio != null) parts.push(`read cpu/wall ${formatPercent(ratio * 100)}`);

      return parts.join(" ");
    }).join(" · ");
  }

  function breakdownEntries(breakdown) {
    if (!breakdown || typeof breakdown !== "object") return [];

    return Object.entries(breakdown)
      .map(([key, item]) => {
        if (typeof item === "number") return [key, { streams: item }];
        if (item && typeof item === "object") return [key, item];
        return [key, null];
      })
      .filter(([, item]) => item != null)
      .sort((left, right) => {
        const leftStreams = numberOrNull(left[1].streams) || 0;
        const rightStreams = numberOrNull(right[1].streams) || 0;
        if (leftStreams !== rightStreams) return rightStreams - leftStreams;
        return String(left[0]).localeCompare(String(right[0]));
      });
  }

  function breakdownEntriesByPressure(breakdown) {
    return breakdownEntries(breakdown).sort((left, right) => {
      const leftCpu = numberOrNull(left[1].inputReadCpuMsPerSecond) || 0;
      const rightCpu = numberOrNull(right[1].inputReadCpuMsPerSecond) || 0;
      if (leftCpu !== rightCpu) return rightCpu - leftCpu;

      const leftStreams = numberOrNull(left[1].streams) || 0;
      const rightStreams = numberOrNull(right[1].streams) || 0;
      if (leftStreams !== rightStreams) return rightStreams - leftStreams;

      return String(left[0]).localeCompare(String(right[0]));
    });
  }

  function directWriteSummaryDetail(summary) {
    const parts = [];
    const bytesPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteBytesPerSecond);
    const callsPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteCallsPerSecond);
    const avgBytes = numberOrNull(summary && summary.totalDirectOutputWriteAvgBytes);
    const selfMsPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteSelfMsPerSecond);
    const fileMsPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteFileMsPerSecond);
    const gatewayWaitMsPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteGatewayWaitMsPerSecond);
    const avioCallbacksPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteAvioCallbacksPerSecond);
    const avioBytesPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteAvioBytesPerSecond);
    const avioAvgBytes = numberOrNull(summary && summary.totalDirectOutputWriteAvioAvgBytes);
    const avioCallbacksPerCall = numberOrNull(summary && summary.totalDirectOutputWriteAvioCallbacksPerCall);
    const slowCallsPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteSlowCallsPerSecond);
    const maxWriteMs = numberOrNull(summary && summary.directOutputWriteMaxMs);
    const p95WriteMs = numberOrNull(summary && summary.directOutputWriteP95Ms);
    const cpuMsPerSecond = numberOrNull(summary && summary.totalDirectOutputWriteCpuMsPerSecond);
    const cpuRatio = numberOrNull(summary && summary.totalDirectOutputWriteCpuRatio);
    const cpuProfileStreams = numberOrNull(summary && summary.directOutputWriteCpuProfileStreams);
    const topSlowStreams = directWriteTopSlowStreamsText(summary && summary.topDirectOutputWriteSlowStreams);
    const topFileStreams = directFileTopStreamsText(summary && summary.topDirectFileWriteStreams);

    if (bytesPerSecond != null) parts.push(formatRate(bytesPerSecond));
    if (callsPerSecond != null) parts.push(`${formatNumber(callsPerSecond)} calls/s`);
    if (avgBytes != null) parts.push(`${formatBytes(avgBytes)}/write`);
    if (selfMsPerSecond != null && selfMsPerSecond > 0) parts.push(`self ${formatMsPerSecond(selfMsPerSecond)}`);
    if (fileMsPerSecond != null && fileMsPerSecond > 0) parts.push(`file ${formatMsPerSecond(fileMsPerSecond)}`);
    if (gatewayWaitMsPerSecond != null && gatewayWaitMsPerSecond > 0) {
      parts.push(`gateway ${formatMsPerSecond(gatewayWaitMsPerSecond)}`);
    }
    if (avioCallbacksPerSecond != null && avioCallbacksPerSecond > 0) {
      parts.push(`avio ${formatNumber(avioCallbacksPerSecond)} cb/s`);
    }
    if (avioBytesPerSecond != null && avioBytesPerSecond > 0) {
      parts.push(`avio ${formatRate(avioBytesPerSecond)}`);
    }
    if (avioAvgBytes != null && avioAvgBytes > 0) parts.push(`avio ${formatBytes(avioAvgBytes)}/cb`);
    if (avioCallbacksPerCall != null && avioCallbacksPerCall > 0) {
      parts.push(`avio ${formatNumber(avioCallbacksPerCall)} cb/call`);
    }
    if (slowCallsPerSecond != null && slowCallsPerSecond > 0) {
      parts.push(`slow ${formatNumber(slowCallsPerSecond)}/s`);
    }
    if (maxWriteMs != null && maxWriteMs > 0) parts.push(`max ${formatMs(maxWriteMs)}`);
    if (p95WriteMs != null && p95WriteMs > 0) parts.push(`p95 ${formatMs(p95WriteMs)}`);
    if (topSlowStreams) parts.push(`top ${topSlowStreams}`);
    if (topFileStreams) parts.push(`top file ${topFileStreams}`);
    if (cpuMsPerSecond != null && cpuMsPerSecond > 0) parts.push(`cpu ${formatMsPerSecond(cpuMsPerSecond)}`);
    if (cpuRatio != null) parts.push(`cpu/wall ${formatPercent(cpuRatio * 100)}`);
    if (cpuProfileStreams != null && cpuProfileStreams > 0) parts.push(`${formatCount(cpuProfileStreams)} cpu-profiled`);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function directWriteTopSlowStreamsText(streams) {
    if (!Array.isArray(streams) || streams.length === 0) return null;

    const entries = streams
      .map((stream) => {
        const name = stream && stream.name ? String(stream.name) : null;
        if (!name) return null;
        const slow = numberOrNull(stream.slowCallsPerSecond);
        const p95Ms = numberOrNull(stream.p95Ms);
        const maxMs = numberOrNull(stream.maxMs);
        const parts = [shortenMiddle(name, 32)];
        if (slow != null && slow > 0) parts.push(`${formatNumber(slow)}/s`);
        if (p95Ms != null && p95Ms > 0) parts.push(`p95 ${formatMs(p95Ms)}`);
        if (maxMs != null && maxMs > 0) parts.push(`max ${formatMs(maxMs)}`);
        return parts.join(" ");
      })
      .filter(Boolean)
      .slice(0, 3);

    return entries.length > 0 ? entries.join(" | ") : null;
  }

  function directFileTopStreamsText(streams) {
    if (!Array.isArray(streams) || streams.length === 0) return null;

    const entries = streams
      .map((stream) => {
        const name = stream && stream.name ? String(stream.name) : null;
        if (!name) return null;
        const fileMs = numberOrNull(stream.fileMsPerSecond);
        const calls = numberOrNull(stream.fileCallsPerSecond);
        const bytes = numberOrNull(stream.fileBytesPerSecond);
        const parts = [shortenMiddle(name, 32)];
        if (fileMs != null && fileMs > 0) parts.push(formatMsPerSecond(fileMs));
        if (calls != null && calls > 0) parts.push(`${formatNumber(calls)} writes/s`);
        if (bytes != null && bytes > 0) parts.push(formatRate(bytes));
        return parts.join(" ");
      })
      .filter(Boolean)
      .slice(0, 3);

    return entries.length > 0 ? entries.join(" | ") : null;
  }

  function directVideoTimelineRepairText(row) {
    const parts = [];
    const mode = row && row.directVideoTimelineRepairMode;
    const source = row && row.directVideoTimelineRepairModeSource;
    const runs = numberOrNull(row && row.directVideoTimelineRepairRunsPerSecond);
    const skipped = numberOrNull(row && row.directVideoTimelineRepairSkippedPerSecond);
    const signals = numberOrNull(row && row.directVideoTimelineRepairSignalsPerSecond);
    const capturePatches = numberOrNull(row && row.directMp4MetadataCapturePatchesPerSecond);
    const captureFallbacks = numberOrNull(row && row.directMp4MetadataCaptureFallbacksPerSecond);
    const capturePatchBytes = numberOrNull(row && row.directMp4MetadataCapturePatchBytesPerSecond);

    if (mode) parts.push(`repair ${mode}${source ? `/${source}` : ""}`);
    if (runs != null && runs > 0.01) parts.push(`run ${formatNumber(runs)}/s`);
    if (skipped != null && skipped > 0.01) parts.push(`skip ${formatNumber(skipped)}/s`);
    if (signals != null && signals > 0.01) parts.push(`signal ${formatNumber(signals)}/s`);
    if (capturePatches != null && capturePatches > 0.01) {
      parts.push(`capture ${formatNumber(capturePatches)}/s`);
    }
    if (captureFallbacks != null && captureFallbacks > 0.01) {
      parts.push(`capture fallback ${formatNumber(captureFallbacks)}/s`);
    }
    if (capturePatchBytes != null && capturePatchBytes > 0.01) {
      parts.push(`capture patch ${formatRate(capturePatchBytes)}`);
    }

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function directMuxModeText(row) {
    if (!row || !row.directMuxMode) return null;
    const parts = [`mux ${row.directMuxMode}`];
    if (row.directMp4FragmentMode) parts.push(`fragment ${row.directMp4FragmentMode}`);
    const fallbackRate = numberOrNull(row.directReorderFallbacksPerSecond);
    const fallbacks = numberOrNull(row.directReorderFallbacks);
    if (fallbackRate && fallbackRate > 0) {
      parts.push(`fallback ${formatNumber(fallbackRate)}/s`);
    } else if (fallbacks && fallbacks > 0) {
      parts.push(`fallback ${formatNumber(fallbacks)}`);
    }

    if ((fallbackRate && fallbackRate > 0) || (fallbacks && fallbacks > 0)) {
      const maxGapMs = numberOrNull(row.directReorderFallbackMaxGapMs);
      if (maxGapMs != null) parts.push(`gap ${formatNumber(maxGapMs)} ms`);
    }
    return parts.join(" ");
  }

  function archiveModeSummaryDetail(summary) {
    const parts = [];
    const suppressed = numberOrNull(summary && summary.archiveWritesSuppressedStreams);
    const tempOnly = numberOrNull(summary && summary.archiveTempOnlyStreams);
    const modeCosts = archiveModeCostDetail(summary && summary.outputModeBreakdown);

    if (suppressed != null && suppressed > 0) parts.push(`discard ${formatCount(suppressed)}`);
    if (tempOnly != null && tempOnly > 0) parts.push(`temp only ${formatCount(tempOnly)}`);
    if (modeCosts) parts.push(modeCosts);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function archiveModeCostDetail(breakdown) {
    const entries = breakdownEntries(breakdown);
    if (entries.length === 0) return null;

    return entries.slice(0, 3).map(([key, item]) => {
      const parts = [`${key} ${formatCount(item.streams || 0)}`];
      const mux = numberOrNull(item.directMuxTotalMsPerSecond);
      const write = numberOrNull(item.directOutputWriteMsPerSecond);
      const writeSelf = numberOrNull(item.directOutputWriteSelfMsPerSecond);
      const writeFile = numberOrNull(item.directOutputWriteFileMsPerSecond);
      const gatewayWait = numberOrNull(item.directOutputWriteGatewayWaitMsPerSecond);
      const fileBytes = numberOrNull(item.directFileWriteBytesPerSecond);
      const fileCalls = numberOrNull(item.directFileWriteCallsPerSecond);

      if (mux != null) parts.push(`mux ${formatMsPerSecond(mux)}`);
      if (write != null) parts.push(`write ${formatMsPerSecond(write)}`);
      if (writeSelf != null && writeSelf > 0) parts.push(`self ${formatMsPerSecond(writeSelf)}`);
      if (writeFile != null && writeFile > 0) parts.push(`file wait ${formatMsPerSecond(writeFile)}`);
      if (gatewayWait != null && gatewayWait > 0) parts.push(`gw ${formatMsPerSecond(gatewayWait)}`);
      if (fileBytes != null) parts.push(`file ${formatRate(fileBytes)}`);
      if (fileCalls != null) parts.push(`${formatNumber(fileCalls)} writes/s`);

      return parts.join(" ");
    }).join(" · ");
  }

  function archiveModeText(row) {
    if (!row) return null;

    if (row.archiveWritesSuppressed) {
      return "archive writes suppressed";
    }

    if (row.archiveTempOnly) {
      return "archive temp only";
    }

    return row.outputMode ? `mode ${row.outputMode}` : null;
  }

  function ingestInputText(row) {
    if (!row) return null;

    const parts = [];
    if (row.sourceScheme) parts.push(`src ${row.sourceScheme}`);
    if (row.rtspTransport) parts.push(`rtsp ${row.rtspTransport}`);

    const readCpuPerPacket = numberOrNull(row.inputReadCpuMsPerPacket);
    const readCpuPerCall = numberOrNull(row.inputReadCpuMsPerCall);
    const packetsPerCall = numberOrNull(row.inputReadPacketsPerCall);
    const emptyPerCall = numberOrNull(row.inputReadEmptyPerCall);
    const errorsPerCall = numberOrNull(row.inputReadErrorsPerCall);
    const processCpuPerPacket = numberOrNull(row.packetProcessCpuMsPerPacket);
    const writeCpuPerPacket = numberOrNull(row.directOutputWriteCpuMsPerPacket);
    const readCpuPerMb = numberOrNull(row.inputReadCpuMsPerMegabyte);
    const processCpuPerMb = numberOrNull(row.packetProcessCpuMsPerMegabyte);
    const inputBytes = numberOrNull(row.inputBytesPerSecond);
    const avgInputPacketBytes = numberOrNull(row.avgInputPacketBytes);
    const uptime = numberOrNull(row.ffmpegUptimeSeconds);
    const idleMs = numberOrNull(row.inputIdleMs);
    const videoProfile = ingestVideoProfileText(row);
    const rtspOptions = ingestRtspOptionsText(row);
    const packetBuckets = packetSizeBucketsText(row.packetSizeBucketsPerSecond);
    if (videoProfile) parts.push(videoProfile);
    if (rtspOptions) parts.push(rtspOptions);
    if (inputBytes != null) parts.push(`in ${formatRate(inputBytes)}`);
    if (avgInputPacketBytes != null) parts.push(`${formatBytes(avgInputPacketBytes)}/pkt`);
    if (packetBuckets) parts.push(packetBuckets);
    if (readCpuPerPacket != null) parts.push(`readCPU/pkt ${formatNumber(readCpuPerPacket)} ms`);
    if (readCpuPerCall != null) parts.push(`readCPU/call ${formatNumber(readCpuPerCall)} ms`);
    if (packetsPerCall != null) parts.push(`${formatNumber(packetsPerCall)} pkt/call`);
    if (emptyPerCall != null && emptyPerCall > 0) parts.push(`${formatNumber(emptyPerCall)} empty/call`);
    if (errorsPerCall != null && errorsPerCall > 0) parts.push(`${formatNumber(errorsPerCall)} err/call`);
    if (processCpuPerPacket != null) parts.push(`procCPU/pkt ${formatNumber(processCpuPerPacket)} ms`);
    if (writeCpuPerPacket != null) parts.push(`writeCPU/pkt ${formatNumber(writeCpuPerPacket)} ms`);
    if (readCpuPerMb != null) parts.push(`readCPU/MB ${formatNumber(readCpuPerMb)} ms`);
    if (processCpuPerMb != null) parts.push(`procCPU/MB ${formatNumber(processCpuPerMb)} ms`);
    if (uptime != null) parts.push(`up ${formatDurationMsShort(uptime * 1000)}`);
    if (idleMs != null) parts.push(`idle ${formatDurationMsShort(idleMs)}`);

    return parts.length > 0 ? parts.join(" ") : null;
  }

  function packetSizeBucketsText(buckets) {
    if (!buckets || typeof buckets !== "object" || Array.isArray(buckets)) return null;

    const labels = {
      le512: "<=512B",
      le1k: "<=1KB",
      le4k: "<=4KB",
      le16k: "<=16KB",
      le64k: "<=64KB",
      gt64k: ">64KB"
    };

    const entries = Object.entries(buckets)
      .map(([key, value]) => [key, numberOrNull(value)])
      .filter(([, value]) => value != null && value > 0)
      .sort((left, right) => right[1] - left[1])
      .slice(0, 3);

    if (entries.length === 0) return null;

    return `pkt ${entries.map(([key, value]) => `${labels[key] || key} ${formatNumber(value)}/s`).join(" ")}`;
  }

  function ingestRtspOptionsText(row) {
    const options = row && row.rtspInputOptions;
    if (!options || typeof options !== "object" || Array.isArray(options)) return null;

    const baseline = new Set(["rtsp_transport", "stimeout", "rw_timeout", "allowed_media_types"]);
    const parts = Object.entries(options)
      .filter(([key, value]) => key && value != null && value !== "" && !baseline.has(key))
      .sort(([left], [right]) => String(left).localeCompare(String(right)))
      .map(([key, value]) => `${key}=${value}`);

    return parts.length > 0 ? `rtsp opts ${parts.join(" ")}` : null;
  }

  function ingestVideoProfileText(row) {
    if (!row) return null;
    const parts = [];
    if (row.videoCodec) parts.push(String(row.videoCodec));
    const width = numberOrNull(row.videoWidth);
    const height = numberOrNull(row.videoHeight);
    const fps = numberOrNull(row.videoFps);
    const bitRate = numberOrNull(row.videoBitRate || row.inputFormatBitRate);

    if (width != null && height != null) parts.push(`${formatCount(width)}x${formatCount(height)}`);
    if (fps != null) parts.push(`${formatNumber(fps)}fps`);
    if (bitRate != null) parts.push(formatRate(bitRate / 8));

    return parts.length > 0 ? parts.join(" ") : null;
  }

  function formatDurationMsShort(value) {
    const ms = numberOrNull(value);
    if (ms == null) return "-";
    const seconds = Math.max(0, ms / 1000);
    if (seconds < 60) return `${formatNumber(seconds)}s`;
    if (seconds < 3600) return `${formatNumber(seconds / 60)}m`;
    if (seconds < 86400) return `${formatNumber(seconds / 3600)}h`;
    return `${formatNumber(seconds / 86400)}d`;
  }

  function directWriteIoText(row) {
    if (!row) return null;

    const parts = [];
    const bytesPerSecond = numberOrNull(row.directOutputWriteBytesPerSecond);
    const callsPerSecond = numberOrNull(row.directOutputWriteCallsPerSecond);
    const avgBytes = numberOrNull(row.directOutputWriteAvgBytes);
    const selfMsPerSecond = numberOrNull(row.directOutputWriteSelfMsPerSecond);
    const fileMsPerSecond = numberOrNull(row.directOutputWriteFileMsPerSecond);
    const gatewayWriteWait = numberOrNull(row.directOutputWriteGatewayWaitMsPerSecond);
    const avioCallbacksPerSecond = numberOrNull(row.directOutputWriteAvioCallbacksPerSecond);
    const avioBytesPerSecond = numberOrNull(row.directOutputWriteAvioBytesPerSecond);
    const avioAvgBytes = numberOrNull(row.directOutputWriteAvioAvgBytes);
    const avioCallbacksPerCall = numberOrNull(row.directOutputWriteAvioCallbacksPerCall);
    const slowCallsPerSecond = numberOrNull(row.directOutputWriteSlowCallsPerSecond);
    const p95WriteMs = numberOrNull(row.directOutputWriteP95Ms);
    const maxWriteMs = numberOrNull(row.directOutputWriteMaxMs);
    const cpuRatio = numberOrNull(row.directOutputWriteCpuRatio);
    const fileWriteMsPerSecond = numberOrNull(row.directFileWriteMsPerSecond);
    const fileBytesPerSecond = numberOrNull(row.directFileWriteBytesPerSecond);
    const fileCallsPerSecond = numberOrNull(row.directFileWriteCallsPerSecond);
    const fileAvgBytes = numberOrNull(row.directFileWriteAvgBytes);
    const fileFlushCallsPerSecond = numberOrNull(row.directFileFlushCallsPerSecond);
    const fileSeekCallsPerSecond = numberOrNull(row.directFileSeekCallsPerSecond);
    const avioBufferSize = numberOrNull(row.directFileAvioBufferSize);
    const gatewayWait = numberOrNull(row.directIoGatewayWaitMsPerSecond);
    const gatewayWaits = numberOrNull(row.directIoGatewayWaitsPerSecond);
    const gatewayAvgWait = numberOrNull(row.directIoGatewayAvgWaitMs);
    const gatewayVolumeQueued = numberOrNull(row.directIoGatewayVolumeQueuedBytesMax);
    const gatewayVolumeInflight = numberOrNull(row.directIoGatewayVolumeInflightBytesMax);

    if (bytesPerSecond != null && bytesPerSecond > 0) parts.push(`out ${formatRate(bytesPerSecond)}`);
    if (callsPerSecond != null && callsPerSecond > 0) {
      parts.push(`${formatNumber(callsPerSecond)} calls/s`);
    }
    if (avgBytes != null && avgBytes > 0) parts.push(`${formatBytes(avgBytes)}/write`);
    if (selfMsPerSecond != null && selfMsPerSecond > 0) parts.push(`self ${formatMsPerSecond(selfMsPerSecond)}`);
    if (fileMsPerSecond != null && fileMsPerSecond > 0) parts.push(`movenc file ${formatMsPerSecond(fileMsPerSecond)}`);
    if (gatewayWriteWait != null && gatewayWriteWait > 0) parts.push(`write gw ${formatMsPerSecond(gatewayWriteWait)}`);
    if (avioCallbacksPerSecond != null && avioCallbacksPerSecond > 0) {
      parts.push(`avio ${formatNumber(avioCallbacksPerSecond)} cb/s`);
    }
    if (avioBytesPerSecond != null && avioBytesPerSecond > 0) parts.push(`avio ${formatRate(avioBytesPerSecond)}`);
    if (avioAvgBytes != null && avioAvgBytes > 0) parts.push(`avio ${formatBytes(avioAvgBytes)}/cb`);
    if (avioCallbacksPerCall != null && avioCallbacksPerCall > 0) {
      parts.push(`avio ${formatNumber(avioCallbacksPerCall)} cb/call`);
    }
    if (slowCallsPerSecond != null && slowCallsPerSecond > 0) {
      parts.push(`slow ${formatNumber(slowCallsPerSecond)}/s`);
    }
    if (p95WriteMs != null && p95WriteMs > 0) parts.push(`p95 ${formatMs(p95WriteMs)}`);
    if (maxWriteMs != null && maxWriteMs > 0) parts.push(`max ${formatMs(maxWriteMs)}`);
    if (fileWriteMsPerSecond != null && fileWriteMsPerSecond > 0) {
      parts.push(`real file ${formatMsPerSecond(fileWriteMsPerSecond)}`);
    }
    if (fileBytesPerSecond != null && fileBytesPerSecond > 0) parts.push(`real file ${formatRate(fileBytesPerSecond)}`);
    if (fileCallsPerSecond != null && fileCallsPerSecond > 0) parts.push(`${formatNumber(fileCallsPerSecond)} file writes/s`);
    if (fileAvgBytes != null && fileAvgBytes > 0) parts.push(`${formatBytes(fileAvgBytes)}/file write`);
    if (fileFlushCallsPerSecond != null && fileFlushCallsPerSecond > 0) {
      parts.push(`${formatNumber(fileFlushCallsPerSecond)} flush/s`);
    }
    if (fileSeekCallsPerSecond != null && fileSeekCallsPerSecond > 0) {
      parts.push(`${formatNumber(fileSeekCallsPerSecond)} seek/s`);
    }
    if (gatewayWait != null && gatewayWait > 0) parts.push(`gw ${formatMsPerSecond(gatewayWait)}`);
    if (gatewayWaits != null && gatewayWaits > 0) parts.push(`${formatNumber(gatewayWaits)} gw waits/s`);
    if (gatewayAvgWait != null && gatewayAvgWait > 0) parts.push(`gw avg ${formatMs(gatewayAvgWait)}`);
    if (gatewayVolumeQueued != null && gatewayVolumeQueued > 0) parts.push(`gw vq ${formatBytes(gatewayVolumeQueued)}`);
    if (gatewayVolumeInflight != null && gatewayVolumeInflight > 0) parts.push(`gw vif ${formatBytes(gatewayVolumeInflight)}`);
    if (avioBufferSize != null && avioBufferSize > 0) parts.push(`buf ${formatBytes(avioBufferSize)}`);
    if (cpuRatio != null) parts.push(`cpu/wall ${formatPercent(cpuRatio * 100)}`);

    if (row.stageSampleState === "warming") {
      parts.push("warming sample");
    } else if (row.stageSampleState === "no_packet_delta") {
      parts.push("no packet delta");
    }

    return parts.length > 0 ? parts.join(" ") : null;
  }

  function directFileSummaryValue(summary) {
    const bytesPerSecond = numberOrNull(summary.totalDirectFileWriteBytesPerSecond);
    const callsPerSecond = numberOrNull(summary.totalDirectFileWriteCallsPerSecond);
    if (bytesPerSecond != null && bytesPerSecond > 0) return formatRate(bytesPerSecond);
    if (callsPerSecond != null && callsPerSecond > 0) return `${formatNumber(callsPerSecond)} writes/s`;
    return "-";
  }

  function directFileSummaryDetail(summary, writeStats, gatewayStats) {
    const parts = [];
    const callsPerSecond = numberOrNull(summary.totalDirectFileWriteCallsPerSecond);
    const avgBytes = numberOrNull(summary.totalDirectFileWriteAvgBytes);
    const flushCallsPerSecond = numberOrNull(summary.totalDirectFileFlushCallsPerSecond);
    const seekCallsPerSecond = numberOrNull(summary.totalDirectFileSeekCallsPerSecond);
    const gatewayStreams = numberOrNull(summary.directIoGatewayStreams);
    const gatewayWaitsPerSecond = numberOrNull(summary.totalDirectIoGatewayWaitsPerSecond);
    const gatewayAvgWaitMs = numberOrNull(summary.totalDirectIoGatewayAvgWaitMs);
    const gatewayWriteWait = numberOrNull(summary.totalDirectIoGatewayWriteWaitMsPerSecond);
    const gatewayWriteWaits = numberOrNull(summary.totalDirectIoGatewayWriteWaitsPerSecond);
    const gatewayWriteAvgWait = numberOrNull(summary.totalDirectIoGatewayWriteAvgWaitMs);
    const gatewayCommitWait = numberOrNull(summary.totalDirectIoGatewayCommitWaitMsPerSecond);
    const gatewayCommitWaits = numberOrNull(summary.totalDirectIoGatewayCommitWaitsPerSecond);
    const gatewayCommitAvgWait = numberOrNull(summary.totalDirectIoGatewayCommitAvgWaitMs);
    const gatewayGlobalQueued = numberOrNull(summary.directIoGatewayGlobalQueuedBytesMax);
    const gatewayVolumeQueued = numberOrNull(summary.directIoGatewayVolumeQueuedBytesMax);
    const gatewayGlobalInflight = numberOrNull(summary.directIoGatewayGlobalInflightBytesMax);
    const gatewayVolumeInflight = numberOrNull(summary.directIoGatewayVolumeInflightBytesMax);
    const topFileStreams = directFileTopStreamsText(summary && summary.topDirectFileWriteStreams);

    const stage = statRangeDetail(writeStats, formatMsPerSecond);
    if (stage && stage !== "-") parts.push(stage);
    const gatewayStage = statRangeDetail(gatewayStats, formatMsPerSecond);
    if (gatewayStage && gatewayStage !== "-") parts.push(`gateway wait ${gatewayStage}`);
    if (gatewayStreams != null && gatewayStreams > 0) parts.push(`gateway ${formatNumber(gatewayStreams)} streams`);
    if (gatewayWaitsPerSecond != null && gatewayWaitsPerSecond > 0) {
      parts.push(`${formatNumber(gatewayWaitsPerSecond)} waits/s`);
    }
    if (gatewayAvgWaitMs != null && gatewayAvgWaitMs > 0) parts.push(`avg wait ${formatMs(gatewayAvgWaitMs)}`);
    if (gatewayWriteWait != null && gatewayWriteWait > 0) {
      const detail = gatewayWriteWaits != null && gatewayWriteWaits > 0
        ? `${formatMsPerSecond(gatewayWriteWait)} / ${formatNumber(gatewayWriteWaits)} waits/s`
        : formatMsPerSecond(gatewayWriteWait);
      const avg = gatewayWriteAvgWait != null && gatewayWriteAvgWait > 0 ? ` avg ${formatMs(gatewayWriteAvgWait)}` : "";
      parts.push(`write gw ${detail}${avg}`);
    }
    if (gatewayCommitWait != null && gatewayCommitWait > 0) {
      const detail = gatewayCommitWaits != null && gatewayCommitWaits > 0
        ? `${formatMsPerSecond(gatewayCommitWait)} / ${formatNumber(gatewayCommitWaits)} waits/s`
        : formatMsPerSecond(gatewayCommitWait);
      const avg = gatewayCommitAvgWait != null && gatewayCommitAvgWait > 0 ? ` avg ${formatMs(gatewayCommitAvgWait)}` : "";
      parts.push(`commit gw ${detail}${avg}`);
    }
    if (gatewayGlobalQueued != null && gatewayGlobalQueued > 0) parts.push(`gq ${formatBytes(gatewayGlobalQueued)}`);
    if (gatewayVolumeQueued != null && gatewayVolumeQueued > 0) parts.push(`vq ${formatBytes(gatewayVolumeQueued)}`);
    if (gatewayGlobalInflight != null && gatewayGlobalInflight > 0) parts.push(`gif ${formatBytes(gatewayGlobalInflight)}`);
    if (gatewayVolumeInflight != null && gatewayVolumeInflight > 0) parts.push(`vif ${formatBytes(gatewayVolumeInflight)}`);
    if (callsPerSecond != null && callsPerSecond > 0) parts.push(`${formatNumber(callsPerSecond)} writes/s`);
    if (avgBytes != null && avgBytes > 0) parts.push(`${formatBytes(avgBytes)}/write`);
    if (flushCallsPerSecond != null && flushCallsPerSecond > 0) parts.push(`${formatNumber(flushCallsPerSecond)} flush/s`);
    if (seekCallsPerSecond != null && seekCallsPerSecond > 0) parts.push(`${formatNumber(seekCallsPerSecond)} seek/s`);
    if (topFileStreams) parts.push(`top ${topFileStreams}`);

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function compactStageText(pairs, item) {
    const parts = compactStageParts(pairs, item);
    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function compactStageParts(pairs, item) {
    return pairs
      .map(([label, key]) => compactStagePart(label, item[key]))
      .filter((part) => part != null);
  }

  function compactStagePart(label, value) {
    const number = numberOrNull(value);
    if (number == null || Math.abs(number) < 0.05) return null;
    return `${label} ${formatNumber(number)} ms/s`;
  }

  function cachedProcessCpu(pid, value) {
    if (pid == null) return value;
    const key = String(pid);
    if (value != null) {
      state.lastProcessCpu.set(key, value);
      return value;
    }
    return state.lastProcessCpu.get(key) ?? null;
  }

  function uniqueProcessRows(groups) {
    const rows = [];
    const seen = new Set();

    for (const group of groups || []) {
      for (const item of group || []) {
        const key = item.pid == null ? `${item.name || ""}:${item.rssBytes || ""}` : String(item.pid);
        if (seen.has(key)) continue;
        seen.add(key);
        rows.push(item);
      }
    }

    return rows;
  }

  function renderNetwork(network, snapshot, previous) {
    const interfaces = network.interfaces || [];
    const prevByName = new Map(((previous && previous.network && previous.network.interfaces) || []).map((item) => [item.name, item]));
    const previousNetwork = (previous && previous.network) || {};
    const elapsed = elapsedSeconds(snapshot, previous);
    els.networkTable.innerHTML = "";

    if (interfaces.length === 0) {
      emptyRow(els.networkTable, 4, tr("noNetworkData", "Нет данных по сети"));
      return;
    }

    for (const item of interfaces) {
      const prev = prevByName.get(item.name);
      const rxRate = prev && elapsed ? (item.rxBytes - prev.rxBytes) / elapsed : null;
      const txRate = prev && elapsed ? (item.txBytes - prev.txBytes) / elapsed : null;
      const tr = document.createElement("tr");
      appendCell(tr, item.name);
      appendCell(tr, `${formatBytes(item.rxBytes)} (${formatRate(rxRate)})`);
      appendCell(tr, `${formatBytes(item.txBytes)} (${formatRate(txRate)})`);
      appendCell(tr, networkInterfaceErrorText(item, prev, elapsed));
      els.networkTable.appendChild(tr);
    }

    appendNetworkCounterRow("TCP", network.tcp || {}, previousNetwork.tcp || {}, elapsed, {
      rx: [["in", "inSegments"]],
      tx: [["out", "outSegments"]],
      errors: [
        ["retrans", "retransSegments"],
        ["inErr", "inErrors"]
      ]
    });
    appendNetworkCounterRow("TCP ext", network.tcpExt || {}, previousNetwork.tcpExt || {}, elapsed, {
      rx: [["listenDrop", "listenDrops"], ["listenOvfl", "listenOverflows"]],
      tx: [["synRetr", "synRetransmits"], ["timeout", "timeouts"]],
      errors: [
        ["backlog", "backlogDrops"],
        ["rcvQ", "receiveQueueDrops"]
      ]
    });
    appendNetworkCounterRow("softnet", network.softnet || {}, previousNetwork.softnet || {}, elapsed, {
      rx: [["processed", "processed"]],
      tx: [["squeeze", "timeSqueeze"]],
      errors: [
        ["drop", "dropped"],
        ["flowLimit", "flowLimitCount"]
      ]
    });
    appendNetworkTuningRows(network.tuning || {});
  }

  function networkInterfaceErrorText(item, previous, elapsed) {
    const rxErrorsRate = previous ? counterRate(item.rxErrors, previous.rxErrors, elapsed) : null;
    const rxDroppedRate = previous ? counterRate(item.rxDropped, previous.rxDropped, elapsed) : null;
    const txErrorsRate = previous ? counterRate(item.txErrors, previous.txErrors, elapsed) : null;
    const txDroppedRate = previous ? counterRate(item.txDropped, previous.txDropped, elapsed) : null;

    return [
      `RX ${item.rxErrors || 0}/${item.rxDropped || 0}`,
      `TX ${item.txErrors || 0}/${item.txDropped || 0}`,
      `rx/s ${formatNumber(rxErrorsRate)}/${formatNumber(rxDroppedRate)}`,
      `tx/s ${formatNumber(txErrorsRate)}/${formatNumber(txDroppedRate)}`
    ].join(" · ");
  }

  function appendNetworkCounterRow(label, current, previous, elapsed, groups) {
    if (!current || Object.keys(current).length === 0) return;

    const tr = document.createElement("tr");
    appendCell(tr, label);
    appendCell(tr, networkCounterGroupText(groups.rx, current, previous, elapsed));
    appendCell(tr, networkCounterGroupText(groups.tx, current, previous, elapsed));
    appendCell(tr, networkCounterGroupText(groups.errors, current, previous, elapsed));
    els.networkTable.appendChild(tr);
  }

  function networkCounterGroupText(entries, current, previous, elapsed) {
    const parts = (entries || []).map(([label, key]) => {
      const value = current[key];
      const rate = previous ? counterRate(value, previous[key], elapsed) : null;
      return `${label} ${formatCount(value)} (${formatOpsRate(rate)})`;
    });

    return parts.length > 0 ? parts.join(" · ") : "-";
  }

  function appendNetworkTuningRows(tuning) {
    const sysctl = tuning && tuning.sysctl;
    const interfaces = Array.isArray(tuning && tuning.interfaces) ? tuning.interfaces : [];

    if (sysctl && Object.keys(sysctl).length > 0) {
      const tr = document.createElement("tr");
      appendCell(tr, "Kernel tuning");
      appendCell(tr, networkSysctlPrimaryText(sysctl));
      appendCell(tr, networkSysctlSocketText(sysctl));
      appendCell(tr, networkSysctlTcpText(sysctl));
      els.networkTable.appendChild(tr);
    }

    for (const item of interfaces.filter(networkTuningInterfaceVisible)) {
      const tr = document.createElement("tr");
      appendCell(tr, `${item.name} tuning`);
      appendCell(tr, networkQueueText(item));
      appendCell(tr, networkRpsText(item));
      appendCell(tr, networkXpsText(item));
      els.networkTable.appendChild(tr);
    }
  }

  function networkSysctlPrimaryText(sysctl) {
    return [
      `budget ${formatCount(sysctl.netdevBudget)}`,
      `usecs ${formatCount(sysctl.netdevBudgetUsecs)}`,
      `backlog ${formatCount(sysctl.netdevMaxBacklog)}`,
      `RPS flows ${formatCount(sysctl.rpsSockFlowEntries)}`
    ].join(" · ");
  }

  function networkSysctlSocketText(sysctl) {
    return [
      `rmem ${formatBytes(sysctl.rmemDefault)} / ${formatBytes(sysctl.rmemMax)}`,
      `wmem ${formatBytes(sysctl.wmemDefault)} / ${formatBytes(sysctl.wmemMax)}`,
      `somax ${formatCount(sysctl.somaxconn)}`
    ].join(" · ");
  }

  function networkSysctlTcpText(sysctl) {
    return [
      `tcp_rmem ${formatSysctlList(sysctl.tcpRmem, formatBytes)}`,
      `tcp_wmem ${formatSysctlList(sysctl.tcpWmem, formatBytes)}`,
      `moderate ${formatCount(sysctl.tcpModerateReceiveBuffer)}`
    ].join(" · ");
  }

  function networkTuningInterfaceVisible(item) {
    if (!item || !item.name) return false;
    if (["lo", "lo0"].includes(item.name)) return false;
    return (numberOrZero(item.rxQueues) + numberOrZero(item.txQueues)) > 0;
  }

  function networkQueueText(item) {
    const slaves = Array.isArray(item.bondSlaves) && item.bondSlaves.length > 0
      ? ` · slaves ${item.bondSlaves.join(",")}`
      : "";
    return `rx ${formatCount(item.rxQueues)} · tx ${formatCount(item.txQueues)}${slaves}`;
  }

  function networkRpsText(item) {
    return [
      `RPS queues ${formatCount(item.rpsEnabledQueues)} / ${formatCount(item.rxQueues)}`,
      `flow ${formatCount(item.rpsFlowCountTotal)}`,
      `masks ${formatMaskList(item.rpsCpuMasks)}`
    ].join(" · ");
  }

  function networkXpsText(item) {
    return [
      `XPS queues ${formatCount(item.xpsEnabledQueues)} / ${formatCount(item.txQueues)}`,
      `masks ${formatMaskList(item.xpsCpuMasks)}`
    ].join(" · ");
  }

  function formatSysctlList(value, formatter) {
    if (!Array.isArray(value)) return formatter(value);
    return value.map(formatter).join(" / ");
  }

  function formatMaskList(value) {
    if (!Array.isArray(value) || value.length === 0) return "-";
    return value.slice(0, 3).join(",") + (value.length > 3 ? ",..." : "");
  }

  function renderDisks(disks, orphanArchives, storage) {
    els.diskList.innerHTML = "";
    const rows = mergeStorageVolumeDisks(disks, storage || {});

    if (rows.length === 0 && !orphanArchives) {
      const empty = document.createElement("div");
      empty.className = "empty";
      empty.textContent = tr("noDiskData", "Нет данных по дискам");
      els.diskList.appendChild(empty);
      return;
    }

    for (const disk of rows) {
      const usedPercent = disk.usedPercent != null ? disk.usedPercent : percent(disk.usedBytes, disk.totalBytes);
      const row = document.createElement("div");
      row.className = "disk-row";
      row.appendChild(barRow(disk.label || disk.path || disk.mount || "-", usedPercent));
      const meta = document.createElement("div");
      meta.className = "disk-meta";
      meta.textContent = diskMetaText(disk);
      row.appendChild(meta);
      els.diskList.appendChild(row);
    }

    if (orphanArchives) {
      els.diskList.appendChild(orphanArchiveDiskRow(orphanArchives));
    }
  }

  function diskMetaText(disk) {
    const parts = [
      disk.volumeId && disk.volumeId !== "default" ? `volume ${disk.volumeId}` : null,
      diskStatusText(disk),
      disk.mount || null,
      disk.filesystem || null,
      diskBytesText(disk, "/")
    ].filter((part) => part && part !== "-");

    return parts.length === 0 ? "-" : parts.join(" · ");
  }

  function diskStatusText(disk) {
    if (disk.diskRole !== "storage_volume") return null;
    if (disk.state) return disk.state;
    if (disk.online === false) return "offline";
    return null;
  }

  function diskBytesText(disk, separator) {
    if (disk.usedBytes == null && disk.totalBytes == null) return null;
    return `${formatBytes(disk.usedBytes)} ${separator} ${formatBytes(disk.totalBytes)}`;
  }

  function orphanArchiveDiskRow(orphanArchives) {
    const row = document.createElement("div");
    row.className = "disk-row is-orphan-archive";

    const summary = document.createElement("div");
    summary.className = "disk-orphan-summary";
    const label = document.createElement("span");
    label.textContent = tr("orphanArchives", "Осиротевшие архивы");
    const value = document.createElement("strong");
    value.textContent = orphanArchiveDiskValue(orphanArchives);
    summary.append(label, value);

    const meta = document.createElement("div");
    meta.className = "disk-meta";
    meta.textContent = orphanArchiveDiskMeta(orphanArchives);

    row.append(summary, meta);
    return row;
  }

  function orphanArchiveDiskValue(orphanArchives) {
    if (!orphanArchives) return "-";
    if (orphanArchives.status === "pending") {
      return orphanArchives.refreshing ? tr("calculating", "расчёт...") : tr("notCalculated", "не считалось");
    }
    if (orphanArchives.status === "unavailable") return "-";
    return formatBytes(orphanArchives.totalBytes);
  }

  function orphanArchiveDiskMeta(orphanArchives) {
    if (!orphanArchives) return tr("noDataLower", "нет данных");
    if (orphanArchives.status === "pending") {
      return orphanArchives.refreshing
        ? tr("orphanSizeBackground", "размер считается в фоне, без блокировки обновления мониторинга")
        : tr("orphanManualCalculation", "расчёт запускается вручную в настройках");
    }
    if (orphanArchives.status === "unavailable") return tr("statisticsUnavailable", "статистика недоступна");

    const archiveCount = Number(orphanArchives.archiveDirectoryCount) || 0;
    const previewCount = Number(orphanArchives.previewDirectoryCount) || 0;
    const parts = [
      tr("archiveDirectoryCount", "архив {bytes} / {count} каталог(ов)", {
        bytes: formatBytes(orphanArchives.archiveBytes),
        count: archiveCount
      }),
      tr("previewDirectoryCount", "превью {bytes} / {count} каталог(ов)", {
        bytes: formatBytes(orphanArchives.previewBytes),
        count: previewCount
      })
    ];
    if (orphanArchives.refreshing) parts.push(tr("updating", "обновляется"));
    if (orphanArchives.stale) parts.push(tr("cacheStale", "кэш устарел"));
    if (orphanArchives.scannedAt) parts.push(tr("scanAt", "скан {time}", { time: formatDateTime(orphanArchives.scannedAt) }));
    return parts.join(" · ");
  }

  function beamSchedulerPoolDetail(pool) {
    const parts = [
      pool && pool.avgPercent != null ? `avg ${formatPercent(pool.avgPercent)}` : null,
      pool && pool.maxPercent != null ? `max ${formatPercent(pool.maxPercent)}` : null,
      pool && pool.count != null ? `${formatCount(pool.count)} sched` : null,
      beamSchedulerTopText(pool)
    ].filter(Boolean);

    return parts.length === 0 ? "-" : parts.join(" · ");
  }

  function beamSchedulerTopText(pool) {
    const top = Array.isArray(pool && pool.top) ? pool.top : [];
    if (top.length === 0) return null;

    return `top ${top
      .slice(0, 3)
      .map((row) => `#${row.schedulerId} ${formatPercent(row.percent)}`)
      .join(" / ")}`;
  }

  function renderBeam(snapshot) {
    const memory = snapshot.memory || {};
    const erlangMemory = memory.erlangMemory || {};
    const beam = (snapshot.processes && snapshot.processes.beam) || {};
    const beamSummary = beam.summary || {};
    const beamSchedulers = snapshot.beamSchedulers || {};
    const schedulerPools = beamSchedulers.pools || {};
    const normalSchedulers = schedulerPools.normal || {};
    const dirtyCpuSchedulers = schedulerPools.dirtyCpu || {};
    const dirtyIoSchedulers = schedulerPools.dirtyIo || {};
    const schedulerRunQueue = beamSchedulers.totalRunQueueLengths ?? beamSchedulers.runQueue;
    const serviceBeamRssBytes = numberOrNull(memory.serviceBeamRssBytes);

    renderMetricGrid(els.beamSummary, [
      {
        label: "BEAM RSS",
        value: formatBytes(serviceBeamRssBytes ?? erlangMemory.total ?? memory.beamTotalBytes),
        detail: serviceBeamRssBytes == null ? "current runtime" : "all DVR services"
      },
      { label: "Runtime total", value: formatBytes(erlangMemory.total || memory.beamTotalBytes), detail: "current node" },
      { label: "Binary", value: formatBytes(erlangMemory.binary), detail: "binary heap" },
      { label: "ETS", value: formatBytes(erlangMemory.ets), detail: "tables" },
      { label: "BEAM processes", value: beamSummary.total || 0, detail: "count" },
      { label: "Queues", value: beamSummary.totalMessageQueueLen || 0, detail: "messages" },
      {
        label: "Normal schedulers",
        value: formatPercent(normalSchedulers.sumPercent),
        detail: beamSchedulerPoolDetail(normalSchedulers)
      },
      {
        label: "Dirty CPU pool",
        value: formatPercent(dirtyCpuSchedulers.sumPercent),
        detail: beamSchedulerPoolDetail(dirtyCpuSchedulers)
      },
      {
        label: "Dirty IO pool",
        value: formatPercent(dirtyIoSchedulers.sumPercent),
        detail: beamSchedulerPoolDetail(dirtyIoSchedulers)
      },
      {
        label: "Scheduler run queue",
        value: formatCount(schedulerRunQueue),
        detail: `active tasks ${formatCount(beamSchedulers.totalActiveTasks)}`
      }
    ]);

    renderBeamTable(els.beamTopMemory, beam.topMemory || [], [
      ["PID", (row) => row.pid],
      ["Name", (row) => row.registeredName || ""],
      ["Memory", (row) => formatBytes(row.memoryBytes)],
      ["Queue", (row) => row.messageQueueLen],
      ["Initial call", (row) => row.initialCall],
      ["Current", (row) => row.currentFunction]
    ]);

    renderBeamTable(els.beamStateSizes, beam.topStateSize || [], [
      ["PID", (row) => row.pid],
      ["Name", (row) => row.registeredName || ""],
      ["State", (row) => formatBytes(row.stateBytes)],
      ["Proc mem", (row) => formatBytes(row.processMemoryBytes)],
      ["Type", (row) => row.stateType],
      ["Initial call", (row) => row.initialCall]
    ]);

    renderBeamTable(els.beamInitialCalls, beam.byInitialCall || [], [
      ["Initial call", (row) => row.initialCall],
      ["Count", (row) => row.count],
      ["Memory", (row) => formatBytes(row.memoryBytes)],
      ["Queue", (row) => row.messageQueueLen]
    ]);

    renderBeamTable(els.beamModuleCounts, beam.countsByModule || [], [
      ["Module", (row) => row.module],
      ["Count", (row) => row.count],
      ["Memory", (row) => formatBytes(row.memoryBytes)]
    ]);
  }

  function renderBeamTable(container, rows, columns) {
    if (!container) return;
    container.innerHTML = "";
    if (!Array.isArray(rows) || rows.length === 0) {
      const empty = document.createElement("div");
      empty.className = "empty";
      empty.textContent = tr("noData", "Нет данных");
      container.appendChild(empty);
      return;
    }

    const wrap = document.createElement("div");
    wrap.className = "table-shell";
    const table = document.createElement("table");
    const thead = document.createElement("thead");
    const headRow = document.createElement("tr");
    for (const [label] of columns) {
      const th = document.createElement("th");
      th.textContent = label;
      headRow.appendChild(th);
    }
    thead.appendChild(headRow);
    table.appendChild(thead);

    const tbody = document.createElement("tbody");
    for (const row of rows) {
      const tr = document.createElement("tr");
      for (const [, value] of columns) {
        const text = value(row);
        appendCell(tr, text == null || text === "" ? "-" : String(text));
      }
      tbody.appendChild(tr);
    }

    table.appendChild(tbody);
    wrap.appendChild(table);
    container.appendChild(wrap);
  }

  function renderMetricGrid(container, items) {
    container.innerHTML = "";
    for (const item of items) {
      const card = document.createElement("div");
      card.className = "metric";

      const label = document.createElement("span");
      label.className = "metric-label";
      label.textContent = item.label;
      card.appendChild(label);

      const value = document.createElement("strong");
      value.textContent = item.value == null ? "-" : item.value;
      card.appendChild(value);

      const detail = document.createElement("span");
      detail.className = "metric-detail";
      detail.textContent = item.detail || "";
      card.appendChild(detail);

      if (item.bar != null) {
        card.appendChild(progressBar(item.bar));
      }

      container.appendChild(card);
    }
  }

  function barRow(label, value) {
    const row = document.createElement("div");
    row.className = "bar-row";

    const name = document.createElement("span");
    name.textContent = label;
    row.appendChild(name);

    row.appendChild(progressBar(value));

    const text = document.createElement("strong");
    text.textContent = formatPercent(value);
    row.appendChild(text);

    return row;
  }

  function progressBar(value) {
    const outer = document.createElement("div");
    outer.className = "progress";
    const inner = document.createElement("div");
    inner.style.width = `${clamp(value == null ? 0 : value, 0, 100)}%`;
    outer.appendChild(inner);
    return outer;
  }

  function appendCell(tr, text) {
    const td = document.createElement("td");
    td.textContent = text == null ? "-" : text;
    tr.appendChild(td);
  }

  function emptyRow(tbody, colspan, message) {
    const tr = document.createElement("tr");
    const td = document.createElement("td");
    td.colSpan = colspan;
    td.className = "empty-cell";
    td.textContent = message;
    tr.appendChild(td);
    tbody.appendChild(tr);
  }

  function cpuUsage(current, previous) {
    if (!current || !previous) return null;
    const totalDelta = current.total - previous.total;
    const busyDelta = current.busy - previous.busy;
    if (totalDelta <= 0) return null;
    return clamp((busyDelta / totalDelta) * 100, 0, 100);
  }

  function cachedCpuUsage(key, value) {
    if (value != null) {
      if (key === "aggregate") {
        state.lastCpuUsage.aggregate = value;
      } else {
        state.lastCpuUsage.cores.set(key, value);
      }
      return value;
    }

    return key === "aggregate" ? state.lastCpuUsage.aggregate : state.lastCpuUsage.cores.get(key) ?? null;
  }

  function numberOrNull(value) {
    const number = Number(value);
    return value == null || Number.isNaN(number) ? null : number;
  }

  function percent(used, total) {
    if (used == null || !total) return null;
    return (used / total) * 100;
  }

  function subtract(left, right) {
    if (left == null || right == null) return null;
    return Math.max(left - right, 0);
  }

  function counterRate(current, previous, elapsed) {
    const currentNumber = numberOrNull(current);
    const previousNumber = numberOrNull(previous);
    const elapsedNumber = numberOrNull(elapsed);
    if (currentNumber == null || previousNumber == null || !elapsedNumber || currentNumber < previousNumber) return null;
    return (currentNumber - previousNumber) / elapsedNumber;
  }

  function cachedCounterRate(cache, key, current, previous, elapsed) {
    const currentNumber = numberOrNull(current);
    const previousNumber = numberOrNull(previous);
    if (currentNumber != null && previousNumber != null && currentNumber < previousNumber) {
      delete cache[key];
      return null;
    }

    const rate = counterRate(current, previous, elapsed);
    if (rate != null) {
      cache[key] = rate;
      return rate;
    }

    return numberOrNull(cache[key]);
  }

  function sumNumbers(values) {
    const numbers = values.map(numberOrNull).filter((value) => value != null);
    return numbers.length === 0 ? null : numbers.reduce((total, value) => total + value, 0);
  }

  function elapsedSeconds(current, previous) {
    if (!current || !previous) return null;
    const currentTime = Date.parse(current.collectedAt);
    const previousTime = Date.parse(previous.collectedAt);
    if (!Number.isFinite(currentTime) || !Number.isFinite(previousTime)) return null;
    const elapsed = (currentTime - previousTime) / 1000;
    return elapsed > 0 ? elapsed : null;
  }

  function formatBytes(value) {
    if (value == null || Number.isNaN(Number(value))) return "-";
    const units = ["B", "KB", "MB", "GB", "TB", "PB"];
    let number = Number(value);
    let unit = 0;
    while (number >= 1024 && unit < units.length - 1) {
      number /= 1024;
      unit += 1;
    }
    return `${formatNumber(number)} ${units[unit]}`;
  }

  function formatBitsPerSecond(value) {
    if (value == null || Number.isNaN(Number(value))) return "-";
    const bits = Number(value);
    if (bits >= 1_000_000_000) return `${formatNumber(bits / 1_000_000_000)} Gbps`;
    if (bits >= 1_000_000) return `${formatNumber(bits / 1_000_000)} Mbps`;
    if (bits >= 1_000) return `${formatNumber(bits / 1_000)} Kbps`;
    return `${formatNumber(bits)} bps`;
  }

  function formatRate(value) {
    return value == null ? "-" : `${formatBytes(value)}/s`;
  }

  function formatCount(value) {
    const number = numberOrNull(value);
    return number == null ? "-" : Math.round(number).toLocaleString(currentLocale());
  }

  function formatPercent(value) {
    return value == null ? "-" : `${formatNumber(value)}%`;
  }

  function formatMsPerSecond(value) {
    return value == null ? "-" : `${formatNumber(value)} ms/s`;
  }

  function formatMsPerMinute(value) {
    return value == null ? "-" : `${formatNumber(value)} ms/min`;
  }

  function formatPerMinute(value) {
    return value == null ? "-" : `${formatNumber(value)}/min`;
  }

  function formatOpsRate(value) {
    return value == null ? "-" : `${formatNumber(value)} ops/s`;
  }

  function formatMs(value) {
    return value == null ? "-" : `${formatNumber(value)} ms`;
  }

  function formatMaterializationLag(value) {
    const ms = numberOrNull(value);
    if (ms == null) return "-";
    return ms < 10_000 ? formatMs(ms) : formatDurationMsShort(ms);
  }

  function formatNumber(value) {
    if (value == null || Number.isNaN(Number(value))) return "-";
    return Number(value).toLocaleString(currentLocale(), { maximumFractionDigits: 1 });
  }

  function currentLocale() {
    return window.SesameI18n ? window.SesameI18n.locale() : [];
  }

  function numberOrNull(value) {
    const number = Number(value);
    return Number.isFinite(number) ? number : null;
  }

  function numberOrZero(value) {
    const number = numberOrNull(value);
    return number == null ? 0 : number;
  }

  function formatDuration(seconds) {
    if (seconds == null) return "-";
    const days = Math.floor(seconds / 86400);
    const hours = Math.floor((seconds % 86400) / 3600);
    const minutes = Math.floor((seconds % 3600) / 60);
    if (days > 0) return tr("durationDaysHours", "{days}д {hours}ч", { days, hours });
    if (hours > 0) return tr("durationHoursMinutesShort", "{hours}ч {minutes}м", { hours, minutes });
    return tr("durationMinutesOnly", "{minutes}м", { minutes });
  }

  function formatDateTime(value) {
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? "-" : date.toLocaleString(currentLocale());
  }

  function clamp(value, min, max) {
    return Math.min(Math.max(value, min), max);
  }

  function bitsToMbps(value) {
    return Number(value) / 1_000_000;
  }

  function bytesToMb(value) {
    return Number(value) / (1024 * 1024);
  }

  function bytesToGb(value) {
    return Number(value) / (1024 * 1024 * 1024);
  }

  function bytesToTb(value) {
    return Number(value) / (1024 * 1024 * 1024 * 1024);
  }

  function setText(element, value) {
    if (element) element.textContent = value == null || value === "" ? "-" : String(value);
  }

  function setMeter(element, value) {
    if (element) element.style.width = `${clamp(Number(value) || 0, 0, 100)}%`;
  }

  function toast(message) {
    els.toast.textContent = message;
    els.toast.classList.add("is-visible");
    window.clearTimeout(toast.timer);
    toast.timer = window.setTimeout(() => els.toast.classList.remove("is-visible"), 3200);
  }

  function setupScrollTopButton() {
    const button = els.scrollTopButton;
    if (!button) return;

    let frame = null;
    const update = () => {
      if (frame) return;
      frame = window.requestAnimationFrame(() => {
        frame = null;
        setScrollTopButtonVisible(anyScrollContainerScrolled());
      });
    };

    button.addEventListener("click", scrollAllContainersToTop);
    window.addEventListener("scroll", update, { passive: true });
    document.addEventListener("scroll", update, { capture: true, passive: true });
    update();
  }

  function setupHistoryLazyLoading() {
    if (state.historyObserver || typeof IntersectionObserver !== "function") return;

    state.historyObserver = new IntersectionObserver(
      (entries) => {
        if (!entries.some((entry) => entry.isIntersecting)) return;
        scheduleHistoryLazyLoad();
      },
      { root: null, rootMargin: "700px 0px", threshold: 0.01 }
    );

    historyChartGroups().forEach(({ element }) => {
      const canvas = element();
      const target = canvas && (canvas.closest(".chart-card") || canvas);
      if (target) state.historyObserver.observe(target);
    });
  }

  function scheduleHistoryLazyLoad() {
    if (!dashboardVisible() || state.dashboardMode !== "charts") return;

    window.clearTimeout(state.historyLazyLoadTimer);
    state.historyLazyLoadTimer = window.setTimeout(() => {
      guarded(() => loadDashboard({ force: true }));
    }, 200);
  }

  function scrollContainers() {
    return Array.from(
      document.querySelectorAll(
        ".sidebar, .workspace, .table-shell, .onvif-list-panel, .onvif-device-workspace, .onvif-events-list, .session-table-wrap"
      )
    ).filter((element) => element && element.scrollHeight > element.clientHeight + 8);
  }

  function anyScrollContainerScrolled() {
    const viewportTop = window.scrollY || document.documentElement.scrollTop || document.body.scrollTop || 0;
    if (viewportTop > 220) return true;
    return scrollContainers().some((element) => element.scrollTop > 220);
  }

  function setScrollTopButtonVisible(visible) {
    if (!els.scrollTopButton) return;
    els.scrollTopButton.hidden = !visible;
    els.scrollTopButton.classList.toggle("is-visible", visible);
  }

  function scrollAllContainersToTop() {
    window.scrollTo({ top: 0, behavior: "smooth" });
    for (const container of scrollContainers()) {
      container.scrollTo({ top: 0, behavior: "smooth" });
    }
    setScrollTopButtonVisible(false);
  }

  async function guarded(fn) {
    try {
      await fn();
    } catch (error) {
      els.connectionStatus.textContent = tr("error", "ошибка");
      toast(error.message || String(error));
    }
  }

  function restartTimer() {
    window.clearInterval(state.timer);
    state.timer = window.setInterval(() => {
      if (dashboardVisible()) guarded(loadDashboard);
    }, state.refreshMs);
  }

  function dashboardVisible() {
    if (document.hidden) return false;
    const page = document.getElementById("page-dashboard");
    if (!page) return true;
    return page.classList.contains("is-active") || window.location.hash === "#dashboard";
  }

  function switchDashboardMode(mode) {
    if (!els.dashboardPanels[mode]) return;
    if (mode === "lifecycle" && !segmentLifecycleEnabled()) mode = "charts";
    setDashboardMode(mode);
    guarded(() => loadDashboard({ force: true }));
  }

  function setDashboardMode(mode) {
    if (!els.dashboardPanels[mode]) return;
    state.dashboardMode = mode;
    els.dashboardModeTabs.forEach((tab) => tab.classList.toggle("is-active", tab.dataset.dashboardMode === mode));
    Object.entries(els.dashboardPanels).forEach(([panelMode, panel]) => {
      if (panel) panel.classList.toggle("is-active", panelMode === mode);
    });
  }

  function setHistoryRange(range) {
    state.historyRange = range || "1h";
    state.historyGroupResponses.clear();
    state.historyLoadedRange = state.historyRange;
    state.history = null;
    els.historyRangeTabs.forEach((tab) => tab.classList.toggle("is-active", tab.dataset.historyRange === state.historyRange));
    if (state.dashboardMode === "charts") guarded(() => loadDashboard({ force: true }));
  }

  function wireEvents() {
    applyQueryToken();
    setupScrollTopButton();
    setupChartFullscreenControls();
    setupHistoryLazyLoading();
    state.refreshMs = Number(els.refreshInterval.value) || state.refreshMs;
    els.refreshNow.addEventListener("click", () => guarded(() => loadDashboard({ force: true })));
    if (els.archiveStorageMapRefresh) {
      els.archiveStorageMapRefresh.addEventListener("click", () => guarded(refreshArchiveStorageMap));
    }
    if (els.historyBeamBreakdownRefresh) {
      els.historyBeamBreakdownRefresh.addEventListener("click", () => guarded(loadBeamBreakdown));
    }
    if (els.debugSnapshotRefresh) {
      els.debugSnapshotRefresh.addEventListener("click", (event) => {
        event.preventDefault();
        event.stopPropagation();
        guarded(loadDebugSnapshot);
      });
    }
    if (els.nativeIoPhaseCapture) {
      els.nativeIoPhaseCapture.addEventListener("click", (event) => {
        event.preventDefault();
        event.stopPropagation();
        guarded(captureNativeIoGatewayPhaseWindow);
      });
    }
    if (els.retentionDiagnosticsGrid) {
      els.retentionDiagnosticsGrid.addEventListener("change", handleRetentionDiagnosticsAutoRefreshChange);
    }
    if (els.segmentLifecycle) {
      els.segmentLifecycle.addEventListener("click", (event) => {
        guarded(() => handleLifecycleTraceAction(event));
      });
    }
    if (els.ingestDetails) {
      els.ingestDetails.addEventListener("toggle", () => {
        if (els.ingestDetails.open) guarded(() => loadIngestProfile());
      });
    }
    els.refreshInterval.addEventListener("change", () => {
      state.refreshMs = Number(els.refreshInterval.value) || 10000;
      restartTimer();
    });
    els.dashboardModeTabs.forEach((tab) => {
      tab.addEventListener("click", () => switchDashboardMode(tab.dataset.dashboardMode));
    });
    els.historyRangeTabs.forEach((tab) => {
      tab.addEventListener("click", () => setHistoryRange(tab.dataset.historyRange));
    });
    const dashboardNav = document.querySelector('[data-page="dashboard"]');
    if (dashboardNav) dashboardNav.addEventListener("click", () => guarded(() => loadDashboard({ force: true })));
    document.addEventListener("visibilitychange", () => {
      if (dashboardVisible()) guarded(() => loadDashboard({ force: true }));
    });
    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape") closeChartFullscreen();
    });
    window.addEventListener("resize", () => {
      if (dashboardVisible() && state.dashboardMode === "charts" && state.history) {
        scheduleHistoryRender(state.history, state.historyLoadId);
      }
      if (dashboardVisible() && state.dashboardMode === "charts" && state.archiveStorageMap) {
        renderArchiveStorageMap(state.archiveStorageMap);
      }
      syncFullscreenChart();
    });
  }

  wireEvents();
  function renderDashboardLocale() {
    setRefreshIconButton(els.refreshNow, tr("refreshMonitoring", "Обновить мониторинг"));
    setRefreshIconButton(els.archiveStorageMapRefresh, tr("refreshArchiveStorageMap", "Обновить карту архива"));
    if (els.historyBeamBreakdownRefresh) {
      els.historyBeamBreakdownRefresh.textContent = tr("beamProfileRefresh", "BEAM profile");
    }
    renderDebugSnapshotPanel(state.latestStatus);
    if (state.history) renderHistory(state.history);
    if (state.archiveStorageMap) renderArchiveStorageMap(state.archiveStorageMap);
    if (state.previous) render(state.previous, null);
  }

  document.addEventListener("sesame:i18n", renderDashboardLocale);
  setRefreshIconButton(els.refreshNow, tr("refreshMonitoring", "Обновить мониторинг"));
  setRefreshIconButton(els.archiveStorageMapRefresh, tr("refreshArchiveStorageMap", "Обновить карту архива"));
  if (els.historyBeamBreakdownRefresh) {
    els.historyBeamBreakdownRefresh.textContent = tr("beamProfileRefresh", "BEAM profile");
  }
  renderDebugSnapshotPanel(state.latestStatus);
  if (dashboardVisible()) guarded(loadDashboard);
  restartTimer();
})();
