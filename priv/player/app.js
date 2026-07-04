(() => {
  const HLS_JS_URL = "https://cdn.jsdelivr.net/npm/hls.js@1.6.7/dist/hls.min.js";
  const ARCHIVE_PLAY_WINDOW_SECONDS = 3600;
  const ARCHIVE_SLIDING_WINDOW_SECONDS = 900;
  const LIVE_REFRESH_MS = 10000;
  const PLAYBACK_WATCHDOG_MS = 2000;
  const PLAYBACK_STALL_TIMEOUT_MS = 12000;
  const PLAYBACK_PROGRESS_EPSILON = 0.25;
  const WEBRTC_WATCHDOG_MS = 2000;
  const WEBRTC_STALL_TIMEOUT_MS = 12000;
  const WEBRTC_MAX_RECOVERIES = 4;
  const WEBRTC_RECOVERY_DELAY_MS = 500;
  const OSD_HIDE_DELAY_MS = 5000;
  const LIVE_STALL_MAX_RECOVERIES = 2;
  const LIVE_MEDIA_ERROR_MAX_RECOVERIES = 3;
  const ARCHIVE_STALL_MAX_RECOVERIES = 8;
  const ARCHIVE_MEDIA_ERROR_MAX_RECOVERIES = 8;
  const ARCHIVE_NETWORK_ERROR_MAX_RECOVERIES = 12;
  const ARCHIVE_RECOVERY_DELAY_MS = 500;
  const ARCHIVE_RECOVERY_STEP_SECONDS = 5;
  const ARCHIVE_WARNING_REPORT_THROTTLE_MS = 60000;
  const ARCHIVE_HLS_MAX_BUFFER_SECONDS = 300;
  const ARCHIVE_HLS_BACK_BUFFER_SECONDS = 30;
  const MOTION_ARCHIVE_PREFETCH_CONCURRENCY = 4;
  const MOTION_ARCHIVE_PREFETCH_AHEAD_SEGMENTS = 48;
  const MOTION_ARCHIVE_PREFETCH_TRAILING_SEGMENTS = 3;
  const MOTION_ARCHIVE_PREFETCH_MAX_BYTES = 160 * 1024 * 1024;
  const MEDIA_ERROR_RECOVERY_DELAY_MS = 250;
  const RANGE_REFRESH_MS = 10000;
  const RANGE_GROWTH_MS = 1000;
  const RANGE_LOAD_DEBOUNCE_MS = 120;
  const RANGE_AGGREGATION_TARGET_PX = 2;
  const RANGE_AGGREGATION_MIN_SECONDS = 2;
  const RANGE_AGGREGATION_MAX_SECONDS = 3600;
  const RANGE_VISIBLE_REFRESH_MS = 30000;
  const RANGE_CACHE_MAX_ENTRIES = 64;
  const RANGE_CACHE_TTL_MS = 5 * 60 * 1000;
  const MOTION_VIEW_BUCKET_SECONDS = 10;
  const MOTION_AGGREGATION_TARGET_PX = 4;
  const MOTION_AGGREGATION_MIN_SECONDS = 2;
  const MOTION_AGGREGATION_MAX_SECONDS = 1800;
  const MOTION_CACHE_MAX_ENTRIES = 128;
  const MOTION_CACHE_TTL_MS = 5 * 60 * 1000;
  const MOTION_REQUEST_MIN_INTERVAL_MS = 500;
  const INITIAL_TIMELINE_WINDOW_SECONDS = 12 * 3600;
  const MOTION_PLAYBACK_LOOKAHEAD_SECONDS = 3600;
  const MOTION_PLAYBACK_PADDING_SECONDS = 5;
  const MOTION_PLAYBACK_MERGE_GAP_SECONDS = 10;
  const SEEK_STEP_SECONDS = 30;
  const KEYBOARD_SEEK_SECONDS = 15;
  const TIMELINE_MIN_WINDOW_SECONDS = 60;
  const TIMELINE_DRAG_THRESHOLD_PX = 4;
  const VIDEO_ZOOM_MIN = 1;
  const VIDEO_ZOOM_MAX = 8;
  const VIDEO_ZOOM_WHEEL_STEP = 0.0015;
  const VIDEO_ZOOM_POINTER_MIN_DISTANCE = 8;
  const LIVE_EDGE_FOLLOW_SECONDS = 15;
  const TICK_MIN_SPACING_PX = 118;
  const TICK_INTERVALS = [
    1, 2, 5, 10, 15, 30,
    60, 120, 300, 600, 900, 1800,
    3600, 7200, 10800, 21600, 43200,
    86400, 172800, 604800, 1209600, 2592000
  ];

  const state = {
    cameraName: cameraNameFromPath(),
    token: "",
    dvrRequested: true,
    dvrEnabled: true,
    autoplay: true,
    requestedStart: null,
    requestedDuration: ARCHIVE_PLAY_WINDOW_SECONDS,
    mode: "idle",
    playbackLoading: false,
    hls: null,
    hlsContext: null,
    livePlaybackMode: "hls",
    playbackInfo: null,
    playbackInfoLoaded: false,
    playbackInfoLoading: null,
    backUrl: "",
    backLabel: "Back",
    settingsUrl: "",
    settingsLabel: "Settings",
    webrtcContext: null,
    webrtcRuntimeUnavailable: false,
    webrtcWatchdogTimer: null,
    ranges: [],
    archiveGapReasons: [],
    recordingStart: null,
    recordingEnd: null,
    rangesLoadedKey: null,
    rangesLoadingKey: null,
    rangesLoadTimer: null,
    rangesRequestSeq: 0,
    rangesBucketSeconds: 0,
    rangesCache: new Map(),
    allStart: null,
    allEnd: null,
    viewStart: null,
    viewEnd: null,
    timelineWindow: String(INITIAL_TIMELINE_WINDOW_SECONDS),
    archiveTimelineSnapshot: null,
    archiveStart: null,
    archiveEnd: null,
    archiveSliding: false,
    archiveMediaMap: [],
    archivePlaylistMode: "vod",
    playheadUnix: null,
    exportStart: null,
    exportEnd: null,
    exportSelectionEnabled: false,
    archivePlaybackMode: "all",
    motionIntervals: [],
    motionLoadTimer: null,
    motionTimer: null,
    motionIntervalsSignature: "",
    motionLoadedKey: null,
    motionLoadingKey: null,
    motionQueuedKey: null,
    motionCache: new Map(),
    motionAbortController: null,
    motionRequestStartedAt: 0,
    motionRequestSeq: 0,
    motionPlaybackWindows: [],
    motionPlaybackLoadedFrom: null,
    motionPlaybackLoadedTo: null,
    motionPlaybackLoading: null,
    motionPlaybackRequestSeq: 0,
    motionPlaybackSeeking: false,
    motionPlaybackActiveWindow: null,
    motionPlaybackSeenUntil: null,
    motionArchiveMap: [],
    motionArchiveWindows: [],
    motionArchiveRangeEnd: null,
    motionArchiveMapKey: null,
    motionArchiveMapUrl: "",
    motionArchiveMapTimer: null,
    motionArchiveMapRefreshing: false,
    motionArchiveContinuing: false,
    timelapseMediaMap: [],
    archiveWarningReports: new Map(),
    liveFollow: false,
    timelineDrag: null,
    timelinePointers: new Map(),
    timelinePinch: null,
    playheadDrag: null,
    selectionDrag: null,
    rangeTimer: null,
    rangeGrowthTimer: null,
    liveTimer: null,
    playbackWatchdogTimer: null,
    osdHideTimer: null,
    osdPointerType: "mouse",
    loadedOnce: false,
    previewImage: null,
    fullscreenPointerY: null,
    fullscreenControlsHideTimer: null,
    fullscreenFallback: false,
    nativeVideoFullscreen: false,
    mobileControlsCollapsed: false,
    controlsResizeObserver: null,
    videoFrameRequest: null,
    videoFrameGeneration: 0,
    videoFrameMediaTime: null,
    videoFrameObservedAt: 0,
    videoZoomScale: 1,
    videoZoomX: 0,
    videoZoomY: 0,
    videoZoomPointers: new Map(),
    videoZoomPinch: null,
    videoZoomDrag: null,
    videoZoomTouch: null
  };

  const els = {
    app: document.getElementById("player-app"),
    stage: document.querySelector(".stage"),
    video: document.getElementById("player-video"),
    previewCanvas: document.getElementById("preview-canvas"),
    cameraTitle: document.getElementById("camera-title"),
    topOverlay: document.getElementById("top-overlay"),
    backButton: document.getElementById("embed-back-button"),
    status: document.getElementById("status-pill"),
    playbackModeMenu: document.getElementById("playback-mode-menu"),
    centerPlay: document.getElementById("center-play"),
    videoOverlayActions: document.querySelector(".video-overlay-actions"),
    controls: document.getElementById("controls"),
    mobileControlsToggle: document.getElementById("mobile-controls-toggle"),
    timelinePanel: document.getElementById("timeline-panel"),
    timelineHead: document.getElementById("timeline-head"),
    rangeLabel: document.getElementById("range-label"),
    exportLabel: document.getElementById("export-label"),
    timeline: document.getElementById("timeline"),
    timelineTrack: document.getElementById("timeline-track"),
    timelineSelection: document.getElementById("timeline-selection"),
    selectionDuration: document.getElementById("selection-duration"),
    selectionStart: document.getElementById("selection-start"),
    selectionEnd: document.getElementById("selection-end"),
    selectionStartLabel: document.getElementById("selection-start-label"),
    selectionEndLabel: document.getElementById("selection-end-label"),
    playhead: document.getElementById("timeline-playhead"),
    liveMarker: document.getElementById("timeline-live"),
    tooltip: document.getElementById("timeline-tooltip"),
    ticks: document.getElementById("timeline-ticks"),
    zoom: document.getElementById("timeline-zoom"),
    playToggle: document.getElementById("play-toggle"),
    liveButton: document.getElementById("live-button"),
    seekBack: document.getElementById("seek-back"),
    seekForward: document.getElementById("seek-forward"),
    clock: document.getElementById("clock"),
    jumpInput: document.getElementById("jump-input"),
    jumpButton: document.getElementById("jump-button"),
    speedSelect: document.getElementById("speed-select"),
    selectionToggle: document.getElementById("selection-toggle"),
    motionPlaybackToggle: document.getElementById("motion-playback-toggle"),
    timelapsePlaybackToggle: document.getElementById("timelapse-playback-toggle"),
    muteToggle: document.getElementById("mute-toggle"),
    muteOverlayToggle: document.getElementById("mute-overlay-toggle"),
    downloadButton: document.getElementById("download-button"),
    fullscreenButton: document.getElementById("fullscreen-button"),
    fullscreenOverlayButton: document.getElementById("fullscreen-overlay-button")
  };

  function init() {
    readQuery();
    applyCameraTitle();
    setDvrEnabled(state.dvrRequested);
    configureBackButton();
    updateViewportHeight();
    wireEvents();
    startVideoFrameTracking();
    observeControlsHeight();
    updatePlayButton();
    updateMuteButton();
    updateMobileControlsToggle();
    updateSelectionToggle();
    updateArchivePlaybackToggle();
    updateClock();
    if (!state.autoplay && !state.requestedStart) setStatus("ready", "");

    const playbackInfoReady = loadPlaybackInfo().catch(() => null);
    playbackInfoReady.then(() => startInitialPlayback());
    state.liveTimer = window.setInterval(updateLiveState, LIVE_REFRESH_MS);
  }

  function applyCameraTitle() {
    const label = cameraDisplayLabel();
    document.title = `${label} - Sesame DVR`;
    if (els.cameraTitle) els.cameraTitle.textContent = label;
  }

  function cameraDisplayLabel() {
    const info = state.playbackInfo;
    const displayName = info && typeof info === "object"
      ? String(info.displayName || info.display_name || info.title || "").trim()
      : "";
    const streamName = info && typeof info === "object" ? String(info.stream || "").trim() : "";
    return displayName || streamName || state.cameraName;
  }

  function readQuery() {
    const params = new URLSearchParams(window.location.search);
    state.token = params.get("token") || "";
    state.dvrRequested = !["false", "0", "no", "off"].includes((params.get("dvr") || "true").toLowerCase());
    state.dvrEnabled = state.dvrRequested;
    state.autoplay = !["false", "0", "no", "off"].includes((params.get("autoplay") || "true").toLowerCase());
    state.requestedStart = parseRequestTime(params.get("from") || params.get("start"));
    state.backUrl = safeNavigationUrl(params.get("back_url") || params.get("return_url") || "");
    state.backLabel = (params.get("back_label") || "Back").trim().slice(0, 40) || "Back";
    state.settingsUrl = safeNavigationUrl(params.get("settings_url") || "");
    state.settingsLabel = (params.get("settings_label") || "Settings").trim().slice(0, 40) || "Settings";

    const duration = Number(params.get("play_duration") || params.get("duration"));
    if (Number.isFinite(duration) && duration > 0) {
      state.requestedDuration = Math.min(Math.floor(duration), 24 * 3600);
    }

    const archivePlaylistMode = (params.get("archive_playlist") || params.get("archivePlaylist") || "vod")
      .trim()
      .toLowerCase();
    state.archivePlaylistMode = archivePlaylistMode === "sliding" ? "sliding" : "vod";
  }

  function startInitialPlayback() {
    if (state.dvrEnabled) {
      if (state.requestedStart) {
        guarded(() => playArchiveAt(state.requestedStart)).finally(() => {
          loadRanges().catch(() => {});
        });
      } else {
        loadRanges().finally(() => {
          if (state.autoplay) {
            guarded(playLive);
          }
        });
      }
      state.rangeTimer = window.setInterval(() => guarded(loadRanges), RANGE_REFRESH_MS);
      state.rangeGrowthTimer = window.setInterval(optimisticGrowLatestRange, RANGE_GROWTH_MS);
      state.motionTimer = window.setInterval(() => guarded(invalidateMotionIntervals), RANGE_REFRESH_MS);
    } else if (state.autoplay) {
      guarded(playLive);
    }

    if (!state.autoplay && (!state.requestedStart || !state.dvrEnabled)) guarded(loadInitialPreview);
  }

  function setDvrEnabled(enabled) {
    const next = Boolean(enabled);
    state.dvrEnabled = next;
    els.app.classList.toggle("no-dvr", !next);

    if (!next) {
      state.requestedStart = null;
      state.ranges = [];
      state.archiveGapReasons = [];
      state.recordingStart = null;
      state.recordingEnd = null;
      state.rangesLoadedKey = null;
      state.rangesLoadingKey = null;
      state.rangesRequestSeq += 1;
      state.rangesBucketSeconds = 0;
      state.rangesCache.clear();
      state.allStart = null;
      state.allEnd = null;
      state.viewStart = null;
      state.viewEnd = null;
      state.exportStart = null;
      state.exportEnd = null;
      state.exportSelectionEnabled = false;
      state.motionIntervals = [];
      state.motionIntervalsSignature = "";
      state.motionLoadedKey = null;
      state.motionLoadingKey = null;
      state.motionQueuedKey = null;
      state.motionCache.clear();
      abortMotionTimelineRequest();
      state.motionRequestSeq += 1;
      resetMotionPlaybackWindows();
      clearDvrTimers();
      hideExportSelection();
      updateSelectionToggle();
      updateArchivePlaybackToggle();
    }

    renderPlaybackModeMenu();
  }

  function clearDvrTimers() {
    if (state.rangeTimer) {
      window.clearInterval(state.rangeTimer);
      state.rangeTimer = null;
    }
    if (state.rangeGrowthTimer) {
      window.clearInterval(state.rangeGrowthTimer);
      state.rangeGrowthTimer = null;
    }
    if (state.motionTimer) {
      window.clearInterval(state.motionTimer);
      state.motionTimer = null;
    }
    if (state.rangesLoadTimer) {
      window.clearTimeout(state.rangesLoadTimer);
      state.rangesLoadTimer = null;
    }
    if (state.motionLoadTimer) {
      window.clearTimeout(state.motionLoadTimer);
      state.motionLoadTimer = null;
    }
    state.motionQueuedKey = null;
    abortMotionTimelineRequest();
  }

  function cameraNameFromPath() {
    const part = window.location.pathname.split("/").filter(Boolean)[0] || "";
    try {
      return decodeURIComponent(part);
    } catch (_error) {
      return part;
    }
  }

  function safeNavigationUrl(value) {
    const candidate = String(value || "").trim();
    if (!candidate) return "";

    try {
      const url = new URL(candidate, window.location.href);
      return ["http:", "https:"].includes(url.protocol) ? url.href : "";
    } catch (_error) {
      return "";
    }
  }

  function configureBackButton() {
    if (!els.backButton) return;

    if (!state.backUrl) {
      els.backButton.hidden = true;
      els.topOverlay?.classList.remove("has-back-button");
      return;
    }

    els.backButton.href = state.backUrl;
    els.backButton.setAttribute("aria-label", state.backLabel);
    els.backButton.setAttribute("title", state.backLabel);
    els.backButton.hidden = false;
    els.topOverlay?.classList.add("has-back-button");
  }

  function handleBackButtonClick(event) {
    if (!state.backUrl || window.parent === window) return;
    event.preventDefault();

    const id = `${Date.now()}-${Math.random().toString(16).slice(2)}`;
    let acknowledged = false;
    const fallbackTimer = window.setTimeout(() => {
      if (acknowledged) return;
      navigateTopToBackUrl();
    }, 250);
    const handleAck = (messageEvent) => {
      const data = messageEvent.data || {};
      if (!data || data.type !== "sesame-dvr:player-back-ack" || data.id !== id) return;
      acknowledged = true;
      window.clearTimeout(fallbackTimer);
      window.removeEventListener("message", handleAck);
    };

    window.addEventListener("message", handleAck);
    window.parent.postMessage({ type: "sesame-dvr:player-back", id, url: state.backUrl }, "*");
  }

  function navigateTopToBackUrl() {
    try {
      window.top.location.href = state.backUrl;
    } catch (_error) {
      window.location.href = state.backUrl;
    }
  }

  function observeControlsHeight() {
    updateControlsPanelHeight();
    if (!els.controls || typeof ResizeObserver !== "function") return;

    state.controlsResizeObserver = new ResizeObserver(updateControlsPanelHeight);
    state.controlsResizeObserver.observe(els.controls);
  }

  function updateControlsPanelHeight() {
    if (!els.controls || !els.app) return;
    const height = state.mobileControlsCollapsed ? 0 : Math.ceil(els.controls.offsetHeight || 0);
    els.app.style.setProperty("--controls-panel-height", `${height}px`);
  }

  function toggleMobileControls() {
    setMobileControlsCollapsed(!state.mobileControlsCollapsed);
  }

  function setMobileControlsCollapsed(collapsed) {
    state.mobileControlsCollapsed = Boolean(collapsed);
    els.app.classList.toggle("mobile-controls-collapsed", state.mobileControlsCollapsed);
    hideTimelineTooltip();
    updateControlsPanelHeight();
    updateMobileControlsToggle();
  }

  function updateMobileControlsToggle() {
    if (!els.mobileControlsToggle) return;
    const expanded = !state.mobileControlsCollapsed;
    const label = expanded ? "Скрыть панель управления" : "Показать панель управления";
    els.mobileControlsToggle.setAttribute("aria-label", label);
    els.mobileControlsToggle.setAttribute("title", label);
    els.mobileControlsToggle.setAttribute("aria-expanded", expanded ? "true" : "false");
  }

  function handleStagePointerActivity(event) {
    if (event.type === "pointermove" && event.pointerType && event.pointerType !== "mouse") return;
    state.osdPointerType = event.pointerType === "mouse" ? "mouse" : "touch";
    showOsd();
    if (fullscreenTouchControlsMode()) showFullscreenControlsTemporarily();
    scheduleOsdHide();
  }

  function handleControlsPointerActivity(event) {
    if (event.pointerType === "mouse") return;
    state.osdPointerType = "touch";
    if (fullscreenTouchControlsMode()) showFullscreenControlsTemporarily();
  }

  function handleStageWheelZoom(event) {
    if (!els.stage || videoZoomInteractiveTarget(event)) return;

    event.preventDefault();
    const deltaY = Math.min(Math.max(normalizedWheelDelta(event), -600), 600);
    const nextScale = state.videoZoomScale * Math.exp(-deltaY * VIDEO_ZOOM_WHEEL_STEP);
    zoomVideoAt(event.clientX, event.clientY, nextScale);
  }

  function handleVideoZoomPointerDown(event) {
    if (!els.stage || videoZoomInteractiveTarget(event)) return;
    if (event.pointerType === "touch" && videoZoomTouchEventsAvailable()) return;
    if (event.pointerType === "mouse" && event.button !== 0) return;

    rememberVideoZoomPointer(event);
    setVideoZoomPointerCapture(event.pointerId);

    if (event.pointerType === "touch" && state.videoZoomPointers.size >= 2) {
      event.preventDefault();
      if (!state.videoZoomPinch) beginVideoZoomPinch();
      return;
    }

    if (state.videoZoomScale <= VIDEO_ZOOM_MIN + 0.001) return;

    event.preventDefault();
    state.videoZoomDrag = {
      pointerId: event.pointerId,
      startClientX: event.clientX,
      startClientY: event.clientY,
      zoomX: state.videoZoomX,
      zoomY: state.videoZoomY,
      moved: false
    };
    applyVideoZoomTransform();
  }

  function handleVideoZoomPointerMove(event) {
    if (event.pointerType === "touch" && videoZoomTouchEventsAvailable()) return;
    if (!state.videoZoomPointers.has(event.pointerId) && state.videoZoomDrag?.pointerId !== event.pointerId) return;

    rememberVideoZoomPointer(event);

    if (state.videoZoomPinch?.pointerIds.includes(event.pointerId)) {
      event.preventDefault();
      handleVideoZoomPinchMove();
      return;
    }

    if (state.videoZoomDrag?.pointerId === event.pointerId) {
      event.preventDefault();
      handleVideoZoomDragMove(event);
    }
  }

  function handleVideoZoomPointerUp(event) {
    if (event.pointerType === "touch" && videoZoomTouchEventsAvailable()) return;
    const wasPinching = state.videoZoomPinch?.pointerIds.includes(event.pointerId);
    const wasDragging = state.videoZoomDrag?.pointerId === event.pointerId;

    forgetVideoZoomPointer(event);

    if (wasPinching) {
      event.preventDefault();
      endVideoZoomPinch({ resumeDrag: true });
      return;
    }

    if (wasDragging) {
      event.preventDefault();
      state.videoZoomDrag = null;
      applyVideoZoomTransform();
    }
  }

  function handleVideoZoomPointerCancel(event) {
    if (event?.pointerType === "touch" && videoZoomTouchEventsAvailable()) return;
    if (event) forgetVideoZoomPointer(event);
    if (!event || state.videoZoomPinch?.pointerIds.includes(event.pointerId)) state.videoZoomPinch = null;
    if (!event || state.videoZoomDrag?.pointerId === event.pointerId) state.videoZoomDrag = null;
    if (!event) {
      for (const pointerId of Array.from(state.videoZoomPointers.keys())) releaseVideoZoomPointerCapture(pointerId);
      state.videoZoomPointers.clear();
    }
    applyVideoZoomTransform();
  }

  function handleVideoZoomDragMove(event) {
    const drag = state.videoZoomDrag;
    if (!drag) return;

    const dx = event.clientX - drag.startClientX;
    const dy = event.clientY - drag.startClientY;
    drag.moved = drag.moved || Math.hypot(dx, dy) >= TIMELINE_DRAG_THRESHOLD_PX;
    setVideoZoomState(state.videoZoomScale, drag.zoomX + dx, drag.zoomY + dy);
  }

  function handleVideoZoomTouchStart(event) {
    if (!els.stage || videoZoomInteractiveTarget(event)) return;

    if (event.touches.length >= 2) {
      event.preventDefault();
      beginVideoZoomTouchPinch(event);
      return;
    }

    if (event.touches.length === 1 && state.videoZoomScale > VIDEO_ZOOM_MIN + 0.001) {
      event.preventDefault();
      beginVideoZoomTouchDrag(event.touches[0]);
    }
  }

  function handleVideoZoomTouchMove(event) {
    const gesture = state.videoZoomTouch;
    if (!gesture) return;

    if (gesture.mode === "pinch") {
      event.preventDefault();
      handleVideoZoomTouchPinchMove(event);
      return;
    }

    if (gesture.mode === "drag") {
      event.preventDefault();
      handleVideoZoomTouchDragMove(event);
    }
  }

  function handleVideoZoomTouchEnd(event) {
    if (!state.videoZoomTouch) return;
    event.preventDefault();

    if (event.touches.length >= 2) {
      beginVideoZoomTouchPinch(event);
      return;
    }

    if (event.touches.length === 1 && state.videoZoomScale > VIDEO_ZOOM_MIN + 0.001) {
      beginVideoZoomTouchDrag(event.touches[0]);
      return;
    }

    state.videoZoomTouch = null;
    applyVideoZoomTransform();
  }

  function handleVideoZoomTouchCancel(event) {
    if (!state.videoZoomTouch) return;
    event.preventDefault();
    state.videoZoomTouch = null;
    applyVideoZoomTransform();
  }

  function beginVideoZoomTouchPinch(event) {
    const points = videoZoomTouchPoints(event).slice(0, 2);
    if (points.length < 2) return false;

    const distance = videoZoomPointerDistance(points);
    if (distance < VIDEO_ZOOM_POINTER_MIN_DISTANCE) return false;

    const center = videoZoomPointsCenter(points);
    const anchor = videoZoomStagePoint(center.clientX, center.clientY);
    const scale = Math.max(state.videoZoomScale, VIDEO_ZOOM_MIN);
    state.videoZoomTouch = {
      mode: "pinch",
      touchIds: points.map((point) => point.pointerId),
      startDistance: distance,
      startScale: scale,
      anchorContentX: (anchor.x - state.videoZoomX) / scale,
      anchorContentY: (anchor.y - state.videoZoomY) / scale
    };
    state.videoZoomDrag = null;
    state.videoZoomPinch = null;
    applyVideoZoomTransform();
    return true;
  }

  function handleVideoZoomTouchPinchMove(event) {
    const gesture = state.videoZoomTouch;
    if (!gesture || gesture.mode !== "pinch") return;

    const points = gesture.touchIds
      .map((touchId) => videoZoomTouchById(event.touches, touchId))
      .filter(Boolean);
    if (points.length < 2) {
      beginVideoZoomTouchPinch(event);
      return;
    }

    const distance = videoZoomPointerDistance(points);
    if (distance < VIDEO_ZOOM_POINTER_MIN_DISTANCE) return;

    const center = videoZoomPointsCenter(points);
    const anchor = videoZoomStagePoint(center.clientX, center.clientY);
    const nextScale = clampVideoZoomScale(gesture.startScale * (distance / gesture.startDistance));
    setVideoZoomState(
      nextScale,
      anchor.x - gesture.anchorContentX * nextScale,
      anchor.y - gesture.anchorContentY * nextScale
    );
  }

  function beginVideoZoomTouchDrag(touch) {
    const point = videoZoomTouchPoint(touch);
    state.videoZoomTouch = {
      mode: "drag",
      touchId: point.pointerId,
      startClientX: point.clientX,
      startClientY: point.clientY,
      zoomX: state.videoZoomX,
      zoomY: state.videoZoomY,
      moved: false
    };
    applyVideoZoomTransform();
  }

  function handleVideoZoomTouchDragMove(event) {
    const gesture = state.videoZoomTouch;
    if (!gesture || gesture.mode !== "drag") return;

    const point = videoZoomTouchById(event.touches, gesture.touchId);
    if (!point) return;

    const dx = point.clientX - gesture.startClientX;
    const dy = point.clientY - gesture.startClientY;
    gesture.moved = gesture.moved || Math.hypot(dx, dy) >= TIMELINE_DRAG_THRESHOLD_PX;
    setVideoZoomState(state.videoZoomScale, gesture.zoomX + dx, gesture.zoomY + dy);
  }

  function beginVideoZoomPinch() {
    const points = Array.from(state.videoZoomPointers.values()).slice(0, 2);
    if (points.length < 2) return false;

    const distance = videoZoomPointerDistance(points);
    if (distance < VIDEO_ZOOM_POINTER_MIN_DISTANCE) return false;

    const center = videoZoomPointsCenter(points);
    const anchor = videoZoomStagePoint(center.clientX, center.clientY);
    const scale = Math.max(state.videoZoomScale, VIDEO_ZOOM_MIN);
    state.videoZoomPinch = {
      pointerIds: points.map((point) => point.pointerId),
      startDistance: distance,
      startScale: scale,
      anchorContentX: (anchor.x - state.videoZoomX) / scale,
      anchorContentY: (anchor.y - state.videoZoomY) / scale
    };
    state.videoZoomDrag = null;
    applyVideoZoomTransform();
    return true;
  }

  function handleVideoZoomPinchMove() {
    const pinch = state.videoZoomPinch;
    if (!pinch) return;

    const points = pinch.pointerIds.map((pointerId) => state.videoZoomPointers.get(pointerId)).filter(Boolean);
    if (points.length < 2) return;

    const distance = videoZoomPointerDistance(points);
    if (distance < VIDEO_ZOOM_POINTER_MIN_DISTANCE) return;

    const center = videoZoomPointsCenter(points);
    const anchor = videoZoomStagePoint(center.clientX, center.clientY);
    const nextScale = clampVideoZoomScale(pinch.startScale * (distance / pinch.startDistance));
    setVideoZoomState(
      nextScale,
      anchor.x - pinch.anchorContentX * nextScale,
      anchor.y - pinch.anchorContentY * nextScale
    );
  }

  function endVideoZoomPinch({ resumeDrag = false } = {}) {
    if (!state.videoZoomPinch) return;
    state.videoZoomPinch = null;
    state.videoZoomDrag = null;

    if (resumeDrag && state.videoZoomScale > VIDEO_ZOOM_MIN + 0.001 && state.videoZoomPointers.size === 1) {
      const point = Array.from(state.videoZoomPointers.values())[0];
      state.videoZoomDrag = {
        pointerId: point.pointerId,
        startClientX: point.clientX,
        startClientY: point.clientY,
        zoomX: state.videoZoomX,
        zoomY: state.videoZoomY,
        moved: false
      };
    }

    applyVideoZoomTransform();
  }

  function zoomVideoAt(clientX, clientY, nextScale) {
    const currentScale = Math.max(state.videoZoomScale, VIDEO_ZOOM_MIN);
    const scale = clampVideoZoomScale(nextScale);
    const anchor = videoZoomStagePoint(clientX, clientY);
    const contentX = (anchor.x - state.videoZoomX) / currentScale;
    const contentY = (anchor.y - state.videoZoomY) / currentScale;
    setVideoZoomState(scale, anchor.x - contentX * scale, anchor.y - contentY * scale);
  }

  function setVideoZoomState(scale, x, y) {
    state.videoZoomScale = clampVideoZoomScale(scale);
    const clamped = clampVideoZoomTranslation(x, y, state.videoZoomScale);
    state.videoZoomX = clamped.x;
    state.videoZoomY = clamped.y;
    applyVideoZoomTransform();
  }

  function applyVideoZoomTransform() {
    if (!els.stage) return;

    state.videoZoomScale = clampVideoZoomScale(state.videoZoomScale);
    if (state.videoZoomScale <= VIDEO_ZOOM_MIN + 0.001) {
      state.videoZoomScale = VIDEO_ZOOM_MIN;
      state.videoZoomX = 0;
      state.videoZoomY = 0;
      state.videoZoomDrag = null;
      state.videoZoomPinch = null;
    } else {
      const clamped = clampVideoZoomTranslation(state.videoZoomX, state.videoZoomY, state.videoZoomScale);
      state.videoZoomX = clamped.x;
      state.videoZoomY = clamped.y;
    }

    els.stage.style.setProperty("--video-zoom-scale", state.videoZoomScale.toFixed(4));
    els.stage.style.setProperty("--video-zoom-x", `${Math.round(state.videoZoomX * 100) / 100}px`);
    els.stage.style.setProperty("--video-zoom-y", `${Math.round(state.videoZoomY * 100) / 100}px`);
    els.stage.classList.toggle("is-video-zoomed", state.videoZoomScale > VIDEO_ZOOM_MIN + 0.001);
    els.stage.classList.toggle("is-video-panning", Boolean(state.videoZoomDrag?.moved || state.videoZoomTouch?.moved));
  }

  function clampVideoZoomToStage() {
    applyVideoZoomTransform();
  }

  function clampVideoZoomScale(scale) {
    const value = Number(scale);
    if (!Number.isFinite(value)) return VIDEO_ZOOM_MIN;
    return Math.min(Math.max(value, VIDEO_ZOOM_MIN), VIDEO_ZOOM_MAX);
  }

  function clampVideoZoomTranslation(x, y, scale = state.videoZoomScale) {
    if (!els.stage || scale <= VIDEO_ZOOM_MIN + 0.001) return { x: 0, y: 0 };

    const rect = els.stage.getBoundingClientRect();
    const maxX = Math.max(0, (rect.width * scale - rect.width) / 2);
    const maxY = Math.max(0, (rect.height * scale - rect.height) / 2);
    return {
      x: Math.min(Math.max(Number(x) || 0, -maxX), maxX),
      y: Math.min(Math.max(Number(y) || 0, -maxY), maxY)
    };
  }

  function videoZoomStagePoint(clientX, clientY) {
    const rect = els.stage.getBoundingClientRect();
    return {
      x: clientX - rect.left - rect.width / 2,
      y: clientY - rect.top - rect.height / 2
    };
  }

  function videoZoomPointsCenter(points) {
    return {
      clientX: (points[0].clientX + points[1].clientX) / 2,
      clientY: (points[0].clientY + points[1].clientY) / 2
    };
  }

  function videoZoomPointerDistance(points) {
    return Math.hypot(points[1].clientX - points[0].clientX, points[1].clientY - points[0].clientY);
  }

  function videoZoomTouchPoints(event) {
    return Array.from(event.touches || []).map(videoZoomTouchPoint);
  }

  function videoZoomTouchPoint(touch) {
    return {
      pointerId: touch.identifier,
      clientX: touch.clientX,
      clientY: touch.clientY
    };
  }

  function videoZoomTouchById(touches, touchId) {
    for (const touch of Array.from(touches || [])) {
      if (touch.identifier === touchId) return videoZoomTouchPoint(touch);
    }
    return null;
  }

  function rememberVideoZoomPointer(event) {
    state.videoZoomPointers.set(event.pointerId, {
      pointerId: event.pointerId,
      clientX: event.clientX,
      clientY: event.clientY
    });
  }

  function forgetVideoZoomPointer(event) {
    state.videoZoomPointers.delete(event.pointerId);
    releaseVideoZoomPointerCapture(event.pointerId);
  }

  function setVideoZoomPointerCapture(pointerId) {
    try {
      els.stage?.setPointerCapture(pointerId);
    } catch (_error) {
      // Some mobile browsers can reject capture during multi-touch transitions.
    }
  }

  function releaseVideoZoomPointerCapture(pointerId) {
    try {
      if (els.stage?.hasPointerCapture(pointerId)) els.stage.releasePointerCapture(pointerId);
    } catch (_error) {
      // Ignore stale captures from cancelled touch gestures.
    }
  }

  function videoZoomInteractiveTarget(event) {
    return Boolean(event.target?.closest?.("button, input, select, textarea, a, [role='button'], [role='menuitem']"));
  }

  function videoZoomTouchEventsAvailable() {
    return typeof window.TouchEvent === "function";
  }

  function handlePlaybackOsdState() {
    showOsd();
    if (fullscreenTouchControlsMode()) showFullscreenControlsTemporarily();
    scheduleOsdHide();
  }

  function showOsd() {
    els.app.classList.remove("osd-hidden");
  }

  function scheduleOsdHide() {
    clearOsdHideTimer();
    if (!osdCanAutoHide()) return;
    state.osdHideTimer = window.setTimeout(hideOsdWhenIdle, OSD_HIDE_DELAY_MS);
  }

  function hideOsdWhenIdle() {
    state.osdHideTimer = null;
    if (!videoPlaybackActive()) return;
    if (osdInteractionActive()) {
      state.osdHideTimer = window.setTimeout(hideOsdWhenIdle, OSD_HIDE_DELAY_MS);
      return;
    }
    els.app.classList.add("osd-hidden");
  }

  function osdCanAutoHide() {
    return videoPlaybackActive() && !osdInteractionActive();
  }

  function videoPlaybackActive() {
    if (!["archive", "live"].includes(state.mode)) return false;
    return (
      !els.video.paused &&
      !els.video.ended &&
      (Boolean(els.video.src) || Boolean(els.video.srcObject))
    );
  }

  function osdInteractionActive() {
    if (els.playbackModeMenu && !els.playbackModeMenu.hidden) return true;
    if (state.osdPointerType !== "mouse") return false;
    return [els.topOverlay, els.videoOverlayActions, els.mobileControlsToggle].some((element) => {
      if (!element) return false;
      return element.matches(":hover") || element.matches(":focus-within");
    });
  }

  function clearOsdHideTimer() {
    if (!state.osdHideTimer) return;
    window.clearTimeout(state.osdHideTimer);
    state.osdHideTimer = null;
  }

  function showFullscreenControlsTemporarily() {
    els.app.classList.remove("controls-hidden");
    scheduleFullscreenControlsHide();
  }

  function scheduleFullscreenControlsHide() {
    clearFullscreenControlsHideTimer();
    if (!fullscreenTouchControlsMode()) return;
    state.fullscreenControlsHideTimer = window.setTimeout(hideFullscreenControlsWhenIdle, OSD_HIDE_DELAY_MS);
  }

  function hideFullscreenControlsWhenIdle() {
    state.fullscreenControlsHideTimer = null;
    if (!fullscreenTouchControlsMode()) return;
    if (fullscreenControlsInteractionActive()) {
      scheduleFullscreenControlsHide();
      return;
    }
    els.app.classList.add("controls-hidden");
  }

  function fullscreenControlsInteractionActive() {
    return Boolean(
      state.timelineDrag ||
      state.playheadDrag ||
      state.selectionDrag ||
      (els.playbackModeMenu && !els.playbackModeMenu.hidden)
    );
  }

  function clearFullscreenControlsHideTimer() {
    if (!state.fullscreenControlsHideTimer) return;
    window.clearTimeout(state.fullscreenControlsHideTimer);
    state.fullscreenControlsHideTimer = null;
  }

  function startVideoFrameTracking() {
    if (!els.video || typeof els.video.requestVideoFrameCallback !== "function") return;
    scheduleVideoFrameTracking();
  }

  function scheduleVideoFrameTracking() {
    if (!els.video || typeof els.video.requestVideoFrameCallback !== "function") return;
    if (state.videoFrameRequest) return;

    const generation = state.videoFrameGeneration;
    state.videoFrameRequest = els.video.requestVideoFrameCallback((_now, metadata = {}) => {
      state.videoFrameRequest = null;

      if (generation === state.videoFrameGeneration && Number.isFinite(metadata.mediaTime)) {
        state.videoFrameMediaTime = Math.max(0, metadata.mediaTime);
        state.videoFrameObservedAt = Date.now();
      }

      scheduleVideoFrameTracking();
    });
  }

  function stopVideoFrameTracking() {
    if (
      state.videoFrameRequest &&
      els.video &&
      typeof els.video.cancelVideoFrameCallback === "function"
    ) {
      els.video.cancelVideoFrameCallback(state.videoFrameRequest);
    }
    state.videoFrameRequest = null;
    resetVideoFrameClock();
  }

  function resetVideoFrameClock() {
    state.videoFrameGeneration += 1;
    state.videoFrameMediaTime = null;
    state.videoFrameObservedAt = 0;
  }

  function presentedMediaTime() {
    if (!Number.isFinite(state.videoFrameMediaTime)) return null;
    return state.videoFrameMediaTime;
  }

  function currentMediaTimeForPlayback() {
    const mediaTime = Number(els.video.currentTime || 0);
    if (motionArchivePlaybackActive()) {
      const presented = presentedMediaTime();
      if (Number.isFinite(presented)) return presented;
    }
    return mediaTime;
  }

  function setVideoMediaTime(mediaTime) {
    resetVideoFrameClock();
    els.video.currentTime = Math.max(0, Number(mediaTime) || 0);
  }

  function wireEvents() {
    els.playToggle.addEventListener("click", () => guarded(togglePlayback));
    els.centerPlay.addEventListener("click", () => guarded(togglePlayback));
    els.backButton?.addEventListener("click", handleBackButtonClick);
    els.liveButton.addEventListener("click", () => guarded(activateLive));
    els.status?.addEventListener("click", (event) => {
      event.stopPropagation();
      togglePlaybackModeMenu();
    });
    els.playbackModeMenu?.addEventListener("click", (event) => {
      event.stopPropagation();
      const externalLink = event.target.closest("[data-external-url]");
      if (externalLink) {
        closePlaybackModeMenu();
        return;
      }
      const button = event.target.closest("[data-playback-mode]");
      if (button) guarded(() => selectPlaybackMode(button.dataset.playbackMode));
    });
    els.seekBack.addEventListener("click", () => guarded(() => seekRelative(-SEEK_STEP_SECONDS)));
    els.seekForward.addEventListener("click", () => guarded(() => seekRelative(SEEK_STEP_SECONDS)));
    els.speedSelect.addEventListener("change", handlePlaybackRateChange);
    els.selectionToggle.addEventListener("click", () => guarded(toggleExportSelectionMode));
    els.motionPlaybackToggle.addEventListener("click", () => guarded(toggleArchivePlaybackMode));
    els.timelapsePlaybackToggle?.addEventListener("click", () => guarded(toggleTimelapsePlaybackMode));
    els.mobileControlsToggle?.addEventListener("click", toggleMobileControls);
    els.mobileControlsToggle?.addEventListener("pointerdown", handleControlsPointerActivity, { passive: true });
    els.controls?.addEventListener("pointerdown", handleControlsPointerActivity, { passive: true });
    els.stage?.addEventListener("pointermove", handleStagePointerActivity, { passive: true });
    els.stage?.addEventListener("pointerdown", handleStagePointerActivity, { passive: true });
    els.stage?.addEventListener("wheel", handleStageWheelZoom, { passive: false });
    els.stage?.addEventListener("pointerdown", handleVideoZoomPointerDown);
    els.stage?.addEventListener("pointermove", handleVideoZoomPointerMove);
    els.stage?.addEventListener("pointerup", handleVideoZoomPointerUp);
    els.stage?.addEventListener("pointercancel", handleVideoZoomPointerCancel);
    els.stage?.addEventListener("lostpointercapture", handleVideoZoomPointerCancel);
    els.stage?.addEventListener("touchstart", handleVideoZoomTouchStart, { passive: false });
    els.stage?.addEventListener("touchmove", handleVideoZoomTouchMove, { passive: false });
    els.stage?.addEventListener("touchend", handleVideoZoomTouchEnd, { passive: false });
    els.stage?.addEventListener("touchcancel", handleVideoZoomTouchCancel, { passive: false });
    [els.muteToggle, els.muteOverlayToggle].forEach((button) => {
      button?.addEventListener("click", toggleMute);
    });
    els.downloadButton.addEventListener("click", () => guarded(openMp4Archive));
    [els.fullscreenButton, els.fullscreenOverlayButton].forEach((button) => {
      button?.addEventListener("click", () => guarded(toggleFullscreen));
    });
    els.stage?.addEventListener("dblclick", handleStageDoubleClick);
    els.jumpButton.addEventListener("click", () => guarded(jumpToInputTime));
    els.jumpInput.addEventListener("keydown", (event) => {
      if (event.key !== "Enter") return;
      event.preventDefault();
      guarded(jumpToInputTime);
    });
    els.zoom.addEventListener("click", (event) => {
      const zoomButton = event.target.closest("[data-zoom]");
      if (zoomButton) {
        zoomTimeline(zoomButton.dataset.zoom);
        return;
      }

      const windowButton = event.target.closest("[data-window]");
      if (windowButton) setTimelineWindow(windowButton.dataset.window);
    });
    timelineSurfaces().forEach((surface) => {
      surface.addEventListener("pointerdown", handleTimelinePointerDown);
      surface.addEventListener("pointermove", handleTimelinePointerMove);
      surface.addEventListener("pointerup", handleTimelinePointerUp);
      surface.addEventListener("pointercancel", cancelTimelineDrag);
      surface.addEventListener("lostpointercapture", cancelTimelineDrag);
      surface.addEventListener("pointerleave", () => {
        if (!state.timelineDrag) hideTimelineTooltip();
      });
      surface.addEventListener("wheel", handleTimelineWheel, { passive: false });
    });
    els.timeline.addEventListener("keydown", handleTimelineKeyboard);
    document.addEventListener("keydown", handleDocumentKeyboard);
    els.playhead.addEventListener("pointerdown", handlePlayheadPointerDown);
    bindSelectionHandle(els.selectionStart, "start");
    bindSelectionHandle(els.selectionEnd, "end");
    els.video.addEventListener("play", updatePlayButton);
    els.video.addEventListener("play", handlePlaybackOsdState);
    els.video.addEventListener("play", hideInitialPreview);
    els.video.addEventListener("pause", updatePlayButton);
    els.video.addEventListener("pause", handlePlaybackOsdState);
    els.video.addEventListener("ended", handleVideoEnded);
    els.video.addEventListener("ended", handlePlaybackOsdState);
    els.video.addEventListener("playing", () => notePlaybackProgress());
    els.video.addEventListener("loadedmetadata", handleVideoTimelineMetadata);
    els.video.addEventListener("durationchange", handleVideoTimelineMetadata);
    els.video.addEventListener("timeupdate", handleVideoTimeUpdate);
    els.video.addEventListener("volumechange", updateMuteButton);
    els.video.addEventListener("error", handleVideoError);
    els.video.addEventListener("error", handlePlaybackOsdState);
    document.addEventListener("fullscreenchange", handleFullscreenChange);
    document.addEventListener("webkitfullscreenchange", handleFullscreenChange);
    document.addEventListener("mozfullscreenchange", handleFullscreenChange);
    document.addEventListener("MSFullscreenChange", handleFullscreenChange);
    els.video.addEventListener("webkitbeginfullscreen", handleVideoFullscreenBegin);
    els.video.addEventListener("webkitendfullscreen", handleVideoFullscreenEnd);
    document.addEventListener("pointermove", handleDocumentPointerMove, { passive: true });
    document.addEventListener("pointerup", handleDocumentPointerRelease, { passive: true });
    document.addEventListener("pointercancel", handleDocumentPointerRelease, { passive: true });
    document.addEventListener("click", closePlaybackModeMenu);
    window.addEventListener("resize", redrawInitialPreview);
    window.addEventListener("resize", updateViewportHeight);
    window.visualViewport?.addEventListener("resize", updateViewportHeight);
    window.visualViewport?.addEventListener("scroll", updateViewportHeight);
    window.addEventListener("resize", clampVideoZoomToStage);
    window.addEventListener("resize", updateControlsPanelHeight);
    window.addEventListener("resize", updateFullscreenControlsVisibility);
    window.addEventListener("pagehide", handlePageHide);
  }

  function updateViewportHeight() {
    const height = window.visualViewport?.height || window.innerHeight;
    if (!Number.isFinite(height) || height <= 0) return;
    document.documentElement.style.setProperty("--player-viewport-height", `${Math.round(height)}px`);
  }

  function handlePageHide(event) {
    if (event.persisted) return;
    cleanup({ unloading: true });
  }

  async function loadInitialPreview() {
    if (!initialPreviewAllowed()) return;

    try {
      const response = await fetch(withPlaybackToken(`/${encodeURIComponent(state.cameraName)}/preview.jpg`), {
        headers: { accept: "image/jpeg,image/*" }
      });
      if (!response.ok) return;

      const blob = await response.blob();
      if (blob.type && !blob.type.startsWith("image/")) return;

      const url = URL.createObjectURL(blob);
      try {
        const image = await loadPreviewImage(url);
        if (!initialPreviewAllowed()) return;
        state.previewImage = image;
        drawPreviewImage(image);
        els.previewCanvas.classList.add("is-visible");
      } finally {
        URL.revokeObjectURL(url);
      }
    } catch (_error) {
      // Preview is optional; leave the player in its normal paused state.
    }
  }

  function initialPreviewAllowed() {
    return Boolean(
      els.previewCanvas &&
        previewAvailable() &&
        !state.autoplay &&
        !state.requestedStart &&
        !els.video.src &&
        !els.video.srcObject &&
        els.video.paused
    );
  }

  function loadPreviewImage(src) {
    return new Promise((resolve, reject) => {
      const image = new Image();
      image.onload = () => resolve(image);
      image.onerror = () => reject(new Error("preview image unavailable"));
      image.src = src;
    });
  }

  function drawPreviewImage(image) {
    const canvas = els.previewCanvas;
    if (!canvas || !image.naturalWidth || !image.naturalHeight) return;

    const rect = canvas.getBoundingClientRect();
    const width = Math.max(1, Math.round(rect.width || image.naturalWidth));
    const height = Math.max(1, Math.round(rect.height || image.naturalHeight));
    const dpr = Math.max(1, window.devicePixelRatio || 1);
    canvas.width = Math.round(width * dpr);
    canvas.height = Math.round(height * dpr);

    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    ctx.save();
    ctx.scale(dpr, dpr);
    ctx.fillStyle = "#000";
    ctx.fillRect(0, 0, width, height);

    const imageRatio = image.naturalWidth / image.naturalHeight;
    const canvasRatio = width / height;
    let drawWidth = width;
    let drawHeight = height;
    if (imageRatio > canvasRatio) {
      drawHeight = width / imageRatio;
    } else {
      drawWidth = height * imageRatio;
    }

    ctx.drawImage(image, (width - drawWidth) / 2, (height - drawHeight) / 2, drawWidth, drawHeight);
    ctx.restore();
  }

  function redrawInitialPreview() {
    if (!els.previewCanvas || !state.previewImage || !els.previewCanvas.classList.contains("is-visible")) return;
    drawPreviewImage(state.previewImage);
  }

  function hideInitialPreview() {
    if (!els.previewCanvas) return;
    els.previewCanvas.classList.remove("is-visible");
    state.previewImage = null;
  }

  async function loadPlaybackInfo(force = false) {
    if (state.playbackInfoLoading && !force) return state.playbackInfoLoading;

    const request = fetch(withPlaybackToken(`/${encodeURIComponent(state.cameraName)}/playback_info.json`), {
      headers: { accept: "application/json" }
    })
      .then(async (response) => {
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        const info = await response.json();
        state.playbackInfo = info && typeof info === "object" ? info : null;
        state.playbackInfoLoaded = true;
        applyCameraTitle();
        applyPlaybackArchiveAvailability();
        state.webrtcRuntimeUnavailable = false;
        renderPlaybackModeMenu();
        updateArchivePlaybackToggle();
        return state.playbackInfo;
      })
      .catch((error) => {
        state.playbackInfoLoaded = true;
        state.playbackInfo = null;
        renderPlaybackModeMenu();
        updateArchivePlaybackToggle();
        throw error;
      })
      .finally(() => {
        if (state.playbackInfoLoading === request) state.playbackInfoLoading = null;
      });

    state.playbackInfoLoading = request;
    return request;
  }

  function applyPlaybackArchiveAvailability() {
    if (playbackArchiveEnabled()) {
      setDvrEnabled(state.dvrRequested);
    } else {
      setDvrEnabled(false);
    }
  }

  function playbackArchiveEnabled() {
    const info = state.playbackInfo;
    if (!info || typeof info !== "object") return true;
    if (info.archiveEnabled === false) return false;
    const archive = info.archive;
    if (archive && typeof archive === "object" && archive.enabled === false) return false;
    return true;
  }

  function previewAvailable() {
    const info = state.playbackInfo;
    if (!info || typeof info !== "object") return true;
    const preview = info.preview;
    if (preview && typeof preview === "object" && preview.enabled === false) return false;
    return true;
  }

  function timelapseAvailable() {
    return state.playbackInfo?.timelapse?.enabled === true;
  }

  function timelapseFramesPerHour() {
    const value = Number(state.playbackInfo?.timelapse?.framesPerHour);
    return Number.isFinite(value) && value > 0 ? value : 60;
  }

  function timelapsePlaybackFps() {
    const value = Number(state.playbackInfo?.timelapse?.playbackFps);
    return Number.isFinite(value) && value > 0 ? value : 25;
  }

  function timelapseWallSecondsPerMediaSecond() {
    return (3600 / timelapseFramesPerHour()) * timelapsePlaybackFps();
  }

  function timelapseSlotSeconds() {
    return 3600 / timelapseFramesPerHour();
  }

  function timelapsePlaybackActive() {
    return state.archivePlaybackMode === "timelapse" && state.mode === "archive";
  }

  function timelapseMediaTimeForArchive(unix) {
    const mapped = timelapseMediaTimeFromMap(unix);
    if (Number.isFinite(mapped)) return mapped;
    if (!Number.isFinite(unix) || !Number.isFinite(state.archiveStart)) return 0;
    return Math.max(0, (unix - state.archiveStart) / timelapseWallSecondsPerMediaSecond());
  }

  function timelapseArchiveTimeFromMediaTime(mediaTime) {
    const mapped = timelapseArchiveTimeFromMap(mediaTime);
    if (Number.isFinite(mapped)) return mapped;
    if (!Number.isFinite(mediaTime) || !Number.isFinite(state.archiveStart)) return null;
    return state.archiveStart + mediaTime * timelapseWallSecondsPerMediaSecond();
  }

  function timelapseTimelineArchiveTime(value) {
    if (!timelapsePlaybackActive()) return null;
    if (!Number.isFinite(value) || !Number.isFinite(state.archiveStart) || !Number.isFinite(state.archiveEnd)) {
      return null;
    }
    const clamped = Math.min(Math.max(value, state.archiveStart), state.archiveEnd);
    const snapped = timelapseArchiveTimeForTimelineValue(clamped);
    return Number.isFinite(snapped) ? snapped : clamped;
  }

  function timelapseMediaDuration() {
    const videoDuration = Number(els.video?.duration);
    if (timelapsePlaybackActive() && Number.isFinite(videoDuration) && videoDuration > 0) {
      return videoDuration;
    }
    const mappedDuration = timelapseMediaMapDuration();
    if (Number.isFinite(mappedDuration) && mappedDuration > 0) return mappedDuration;
    if (!Number.isFinite(state.archiveStart) || !Number.isFinite(state.archiveEnd) || state.archiveEnd <= state.archiveStart) {
      return 0;
    }
    return (state.archiveEnd - state.archiveStart) / timelapseWallSecondsPerMediaSecond();
  }

  function setTimelapseTimelineView(start, end) {
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return;
    state.viewStart = start;
    state.viewEnd = end;
    state.timelineWindow = "all";
  }

  function saveArchiveTimelineView() {
    if (timelapsePlaybackActive()) return;
    if (state.mode !== "archive") return;
    if (!Number.isFinite(state.viewStart) || !Number.isFinite(state.viewEnd) || state.viewEnd <= state.viewStart) {
      return;
    }

    state.archiveTimelineSnapshot = {
      allStart: Number.isFinite(state.allStart) ? state.allStart : null,
      allEnd: Number.isFinite(state.allEnd) ? state.allEnd : null,
      viewStart: state.viewStart,
      viewEnd: state.viewEnd,
      timelineWindow: state.timelineWindow,
      liveFollow: state.liveFollow
    };
  }

  function restoreArchiveTimelineView() {
    const snapshot = state.archiveTimelineSnapshot;
    state.archiveTimelineSnapshot = null;
    if (!snapshot) return false;
    if (
      !Number.isFinite(snapshot.viewStart) ||
      !Number.isFinite(snapshot.viewEnd) ||
      snapshot.viewEnd <= snapshot.viewStart
    ) {
      return false;
    }

    if (Number.isFinite(snapshot.allStart)) state.allStart = snapshot.allStart;
    if (Number.isFinite(snapshot.allEnd)) state.allEnd = snapshot.allEnd;
    state.viewStart = snapshot.viewStart;
    state.viewEnd = snapshot.viewEnd;
    state.timelineWindow = snapshot.timelineWindow || String(INITIAL_TIMELINE_WINDOW_SECONDS);
    state.liveFollow = Boolean(snapshot.liveFollow);
    return true;
  }

  function enterTimelapsePlaybackMode() {
    saveArchiveTimelineView();
    state.archivePlaybackMode = "timelapse";
  }

  function syncTimelapseTimelineFromHlsDetails(details) {
    if (!timelapsePlaybackActive()) return false;
    const timeline = timelapseTimelineFromHlsDetails(details);
    if (!timeline) return false;

    state.timelapseMediaMap = timeline.segments;
    return applyTimelapseTimelineBounds(timeline.bounds);
  }

  function applyTimelapseTimelineBounds(bounds) {
    if (!bounds || !Number.isFinite(bounds.start) || !Number.isFinite(bounds.end) || bounds.end <= bounds.start) {
      return false;
    }

    state.archiveStart = bounds.start;
    state.archiveEnd = bounds.end;
    state.allStart = bounds.start;
    state.allEnd = bounds.end;
    setTimelapseTimelineView(bounds.start, bounds.end);

    const mediaTime = currentMediaTimeForPlayback();
    const mapped = timelapseArchiveTimeFromMediaTime(mediaTime);
    if (Number.isFinite(mapped)) {
      state.playheadUnix = Math.min(Math.max(mapped, bounds.start), bounds.end);
    }

    renderTimeline();
    updateClock();
    updateJumpInput();
    return true;
  }

  async function preloadTimelapseTimeline(url) {
    if (!timelapsePlaybackActive()) return false;

    const timeline = await fetchTimelapseTimeline(url);
    if (!timeline) return false;
    state.timelapseMediaMap = timeline.segments;
    return applyTimelapseTimelineBounds(timeline.bounds);
  }

  async function fetchTimelapseTimeline(url) {
    try {
      const response = await fetch(url, { credentials: "same-origin", cache: "no-store" });
      if (!response.ok) return null;
      const timeline = timelapseTimelineFromPlaylistText(await response.text());
      return timeline || null;
    } catch (_error) {
      return null;
    }
  }

  function timelapseBoundsFromHlsDetails(details) {
    const timeline = timelapseTimelineFromHlsDetails(details);
    return timeline ? timeline.bounds : null;
  }

  function timelapseTimelineFromHlsDetails(details) {
    const fragments = Array.isArray(details?.fragments) ? details.fragments : [];
    return timelapseTimelineFromFragments(
      fragments.map((fragment, index) => ({
        start: timelapseFragmentProgramDateTime(fragment),
        duration: Number(fragment?.duration),
        mediaStart: timelapseFragmentMediaStart(fragment, index)
      }))
    );
  }

  function timelapseTimelineFromPlaylistText(text) {
    if (typeof text !== "string" || text.length === 0) return null;
    const fragments = [];
    let programDateTime = null;
    let mediaStart = 0;

    text.split(/\r?\n/).forEach((line) => {
      if (line.startsWith("#EXT-X-PROGRAM-DATE-TIME:")) {
        const parsed = Date.parse(line.slice("#EXT-X-PROGRAM-DATE-TIME:".length));
        programDateTime = Number.isFinite(parsed) ? parsed / 1000 : null;
        return;
      }

      if (!line.startsWith("#EXTINF:")) return;
      const duration = Number(line.match(/^#EXTINF:([^,]+)/)?.[1]);
      if (!Number.isFinite(duration) || duration <= 0) return;
      fragments.push({
        start: programDateTime,
        duration,
        mediaStart
      });
      mediaStart += duration;
    });

    return timelapseTimelineFromFragments(fragments);
  }

  function timelapseTimelineFromFragments(fragments) {
    const scale = timelapseWallSecondsPerMediaSecond();
    let nextMediaStart = 0;

    const segments = fragments
      .filter((fragment) => Number.isFinite(fragment.start))
      .map((fragment) => {
        const start = Number(fragment.start);
        const duration = Number(fragment.duration);
        const mediaDuration = Number.isFinite(duration) && duration > 0 ? duration : 0;
        const mediaStart = Number.isFinite(fragment.mediaStart) ? Math.max(0, fragment.mediaStart) : nextMediaStart;
        nextMediaStart = mediaStart + mediaDuration;
        const wallDuration =
          mediaDuration > 0 && Number.isFinite(scale) && scale > 0
            ? duration * scale
            : timelapseSlotSeconds();
        return {
          mediaFrom: mediaStart,
          mediaTo: mediaStart + Math.max(mediaDuration, 0.001),
          archiveFrom: start,
          archiveTo: start + wallDuration
        };
      })
      .filter(
        (segment) =>
          Number.isFinite(segment.mediaFrom) &&
          Number.isFinite(segment.mediaTo) &&
          segment.mediaTo > segment.mediaFrom &&
          Number.isFinite(segment.archiveFrom) &&
          Number.isFinite(segment.archiveTo) &&
          segment.archiveTo > segment.archiveFrom
      )
      .sort((left, right) => left.mediaFrom - right.mediaFrom);

    if (segments.length === 0) return null;

    const start = Math.min(...segments.map((segment) => segment.archiveFrom));
    const end = Math.max(...segments.map((segment) => segment.archiveTo));
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return null;
    return {
      bounds: {
        start: Math.floor(start),
        end: Math.ceil(end)
      },
      segments
    };
  }

  function timelapseFragmentMediaStart(fragment, _index) {
    const candidates = [fragment?.start, fragment?.startPTS, fragment?.startDTS];
    const value = candidates.find((candidate) => Number.isFinite(candidate) && candidate >= 0);
    return Number.isFinite(value) ? value : null;
  }

  function timelapseMediaTimeFromMap(unix) {
    const map = timelapseValidMediaMap();
    if (!Number.isFinite(unix) || map.length === 0) return null;
    const archiveUnix = timelapseArchiveTimeForTimelineValue(unix);
    if (!Number.isFinite(archiveUnix)) return null;
    const segment = timelapseSegmentForArchive(archiveUnix, map);
    if (!segment) return null;
    const archiveTime = Math.min(Math.max(archiveUnix, segment.archiveFrom), segment.archiveTo);
    const ratio = (archiveTime - segment.archiveFrom) / (segment.archiveTo - segment.archiveFrom);
    return segment.mediaFrom + ratio * (segment.mediaTo - segment.mediaFrom);
  }

  function timelapseArchiveTimeFromMap(mediaTime) {
    const map = timelapseValidMediaMap();
    if (!Number.isFinite(mediaTime) || map.length === 0) return null;
    const segment = timelapseSegmentForMedia(mediaTime, map);
    if (!segment) return null;
    const clampedMedia = Math.min(Math.max(mediaTime, segment.mediaFrom), segment.mediaTo);
    const ratio = (clampedMedia - segment.mediaFrom) / (segment.mediaTo - segment.mediaFrom);
    return segment.archiveFrom + ratio * (segment.archiveTo - segment.archiveFrom);
  }

  function timelapseArchiveTimeForTimelineValue(unix) {
    const map = timelapseValidMediaMap();
    if (!Number.isFinite(unix) || map.length === 0) return null;
    const segment = timelapseSegmentForArchive(unix, map);
    if (segment) return Math.min(Math.max(unix, segment.archiveFrom), segment.archiveTo);

    const nextIndex = map.findIndex((candidate) => unix < candidate.archiveFrom);
    if (nextIndex <= 0) return map[0].archiveFrom;
    if (nextIndex === -1) return map[map.length - 1].archiveTo;

    const previous = map[nextIndex - 1];
    const next = map[nextIndex];
    return unix - previous.archiveTo <= next.archiveFrom - unix ? previous.archiveTo : next.archiveFrom;
  }

  function timelapseMediaMapDuration() {
    const map = timelapseValidMediaMap();
    if (map.length === 0) return null;
    return Math.max(...map.map((segment) => segment.mediaTo));
  }

  function timelapseSegmentForArchive(unix, map = timelapseValidMediaMap()) {
    return map.find((segment) => unix >= segment.archiveFrom && unix <= segment.archiveTo) || null;
  }

  function timelapseSegmentForMedia(mediaTime, map = timelapseValidMediaMap()) {
    const segment = map.find((candidate) => mediaTime >= candidate.mediaFrom && mediaTime <= candidate.mediaTo);
    if (segment) return segment;
    if (mediaTime < map[0].mediaFrom) return map[0];
    const nextIndex = map.findIndex((candidate) => mediaTime < candidate.mediaFrom);
    if (nextIndex > 0) {
      const previous = map[nextIndex - 1];
      const next = map[nextIndex];
      return mediaTime - previous.mediaTo <= next.mediaFrom - mediaTime ? previous : next;
    }
    return map[map.length - 1] || null;
  }

  function timelapseValidMediaMap() {
    return Array.isArray(state.timelapseMediaMap) ? state.timelapseMediaMap : [];
  }

  function timelapseFragmentProgramDateTime(fragment) {
    const value = fragment?.programDateTime;
    const numeric = Number(value);
    if (Number.isFinite(numeric) && numeric > 0) {
      return numeric > 10_000_000_000 ? numeric / 1000 : numeric;
    }

    const parsed = Date.parse(String(fragment?.rawProgramDateTime || value || ""));
    return Number.isFinite(parsed) ? parsed / 1000 : null;
  }

  function archiveFragmentStartTime(fragment) {
    const programDateTime = timelapseFragmentProgramDateTime(fragment);
    if (Number.isFinite(programDateTime)) return programDateTime;
    return archiveFragmentStartTimeFromUri(fragment);
  }

  function archiveFragmentStartTimeFromUri(fragment) {
    const candidates = [
      fragment?.url,
      fragment?.relurl,
      fragment?.uri,
      fragment?.baseurl,
      fragment?.initSegment?.url,
      fragment?.initSegment?.relurl,
      fragment?.initSegment?.uri
    ];

    for (const candidate of candidates) {
      const unix = archiveUnixFromSegmentUri(candidate);
      if (Number.isFinite(unix)) return unix;
    }

    return null;
  }

  function archiveUnixFromSegmentUri(value) {
    if (typeof value !== "string" || value.length === 0) return null;
    const uri = safeDecodeUriComponent(value);
    const match = uri.match(/(?:^|\/)(\d{10}|\d{13})\.(?:fmp4|mp4)(?=$|[?#])/i);
    if (!match) return null;

    const timestamp = Number(match[1]);
    if (!Number.isFinite(timestamp) || timestamp <= 0) return null;
    return match[1].length === 13 ? timestamp / 1000 : timestamp;
  }

  function safeDecodeUriComponent(value) {
    try {
      return decodeURIComponent(value);
    } catch (_error) {
      return value;
    }
  }

  function timelapsePlaylistUrl() {
    // Timelapse is a compact VOD. The backend keeps chunk metadata prepared, so
    // the player requests one full manifest and lets HLS load media segments on demand.
    const params = new URLSearchParams({ _: String(Date.now()) });
    return `/${encodeURIComponent(state.cameraName)}/timelapse.m3u8?${params.toString()}`;
  }

  function archiveTimelineFromHlsDetails(details) {
    const fragments = Array.isArray(details?.fragments) ? details.fragments : [];
    return archiveTimelineFromFragments(
      fragments.map((fragment, index) => ({
        start: archiveFragmentStartTime(fragment),
        duration: Number(fragment?.duration),
        mediaStart: timelapseFragmentMediaStart(fragment, index)
      }))
    );
  }

  function archiveTimelineFromFragments(fragments) {
    let nextMediaStart = 0;

    const segments = fragments
      .map((fragment) => {
        const duration = Number(fragment.duration);
        const archiveStart = Number(fragment.start);
        const mediaDuration = Number.isFinite(duration) && duration > 0 ? duration : 0;
        const mediaStart = Number.isFinite(fragment.mediaStart) ? Math.max(0, fragment.mediaStart) : nextMediaStart;
        nextMediaStart = mediaStart + mediaDuration;

        return {
          mediaFrom: mediaStart,
          mediaTo: mediaStart + Math.max(mediaDuration, 0.001),
          archiveFrom: archiveStart,
          archiveTo: archiveStart + mediaDuration
        };
      })
      .filter(
        (segment) =>
          Number.isFinite(segment.mediaFrom) &&
          Number.isFinite(segment.mediaTo) &&
          segment.mediaTo > segment.mediaFrom &&
          Number.isFinite(segment.archiveFrom) &&
          Number.isFinite(segment.archiveTo) &&
          segment.archiveTo > segment.archiveFrom
      )
      .sort((left, right) => left.mediaFrom - right.mediaFrom);

    if (segments.length === 0) return null;

    const start = Math.min(...segments.map((segment) => segment.archiveFrom));
    const end = Math.max(...segments.map((segment) => segment.archiveTo));
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return null;

    return {
      bounds: {
        start: Math.floor(start),
        end: Math.ceil(end)
      },
      segments
    };
  }

  function syncArchiveTimelineFromHlsDetails(details) {
    if (!normalArchivePlaybackActive()) return false;
    const timeline = archiveTimelineFromHlsDetails(details);
    if (!timeline) return false;

    state.archiveMediaMap = timeline.segments;
    state.archiveStart = timeline.bounds.start;
    state.archiveEnd = timeline.bounds.end;
    return true;
  }

  function normalArchivePlaybackActive() {
    return state.mode === "archive" && state.archivePlaybackMode === "all";
  }

  function archiveValidMediaMap() {
    return Array.isArray(state.archiveMediaMap) ? state.archiveMediaMap : [];
  }

  function archiveMediaTimeForArchive(unix) {
    const map = archiveValidMediaMap();
    if (!Number.isFinite(unix) || map.length === 0) return null;
    const archiveUnix = archiveTimelineArchiveTime(unix);
    if (!Number.isFinite(archiveUnix)) return null;
    const segment = archiveSegmentForArchive(archiveUnix, map);
    if (!segment) return null;
    const archiveTime = Math.min(Math.max(archiveUnix, segment.archiveFrom), segment.archiveTo);
    const ratio = (archiveTime - segment.archiveFrom) / (segment.archiveTo - segment.archiveFrom);
    return segment.mediaFrom + ratio * (segment.mediaTo - segment.mediaFrom);
  }

  function archiveTimeFromMediaTime(mediaTime) {
    const map = archiveValidMediaMap();
    if (!Number.isFinite(mediaTime) || map.length === 0) return null;
    const segment = archiveSegmentForMedia(mediaTime, map);
    if (!segment) return null;
    const clampedMedia = Math.min(Math.max(mediaTime, segment.mediaFrom), segment.mediaTo);
    const ratio = (clampedMedia - segment.mediaFrom) / (segment.mediaTo - segment.mediaFrom);
    return segment.archiveFrom + ratio * (segment.archiveTo - segment.archiveFrom);
  }

  function archiveTimelineArchiveTime(unix) {
    const map = archiveValidMediaMap();
    if (!Number.isFinite(unix) || map.length === 0) return null;
    const segment = archiveSegmentForArchive(unix, map);
    if (segment) return Math.min(Math.max(unix, segment.archiveFrom), segment.archiveTo);

    const nextIndex = map.findIndex((candidate) => unix < candidate.archiveFrom);
    if (nextIndex <= 0) return map[0].archiveFrom;
    if (nextIndex === -1) return map[map.length - 1].archiveTo;

    const previous = map[nextIndex - 1];
    const next = map[nextIndex];
    return unix - previous.archiveTo <= next.archiveFrom - unix ? previous.archiveTo : next.archiveFrom;
  }

  function archiveSegmentForArchive(unix, map = archiveValidMediaMap()) {
    return map.find((segment) => unix >= segment.archiveFrom && unix <= segment.archiveTo) || null;
  }

  function archiveSegmentForMedia(mediaTime, map = archiveValidMediaMap()) {
    const segment = map.find((candidate) => mediaTime >= candidate.mediaFrom && mediaTime <= candidate.mediaTo);
    if (segment) return segment;
    if (mediaTime < map[0].mediaFrom) return map[0];
    const nextIndex = map.findIndex((candidate) => mediaTime < candidate.mediaFrom);
    if (nextIndex > 0) {
      const previous = map[nextIndex - 1];
      const next = map[nextIndex];
      return mediaTime - previous.mediaTo <= next.mediaFrom - mediaTime ? previous : next;
    }
    return map[map.length - 1] || null;
  }

  async function loadRanges() {
    if (!state.dvrEnabled) return;
    if (timelapsePlaybackActive()) return;
    const key = rangeViewKey() || "initial";
    await loadTimelineRanges(key, { force: forceRangeRefreshForKey(key) });
    const viewKey = rangeViewKey();
    if (viewKey && viewKey !== state.rangesLoadedKey) {
      await loadTimelineRanges(viewKey, { force: forceRangeRefreshForKey(viewKey) });
    }
  }

  function forceRangeRefreshForKey(key) {
    // The range timer runs often to keep UI state responsive, but the backend
    // ranges request should only bypass the local cache when the visible window
    // is due for revalidation. The live head is grown optimistically between
    // these refreshes.
    return rangeViewRefreshDue(key);
  }

  function rangeViewRefreshDue(key) {
    const entry = state.rangesCache.get(key);
    if (!entry) return false;
    return timelineRangeCacheAgeMs(entry) >= RANGE_VISIBLE_REFRESH_MS;
  }

  function rangeViewContainsArchiveHead(key) {
    const view = parseRangeViewKey(key);
    if (!view || view.initial) return false;

    const head = archiveHeadUnix();
    if (!Number.isFinite(head)) return false;

    const tolerance = Math.max(2, Math.min(60, Math.ceil(Number(view.bucket || 0) || 0)));
    return head >= view.from - tolerance && head <= view.to + tolerance;
  }

  function archiveHeadUnix() {
    const candidates = [
      finiteNumber(state.recordingEnd),
      rangeListEnd(state.ranges),
      Number.isFinite(state.allEnd) && state.allEnd <= nowUnix() + 120 ? state.allEnd : null
    ].filter(Number.isFinite);

    if (candidates.length === 0) return null;
    return Math.max(...candidates);
  }

  function ensureRangesForView() {
    if (!state.dvrEnabled || !state.viewStart || !state.viewEnd || state.viewEnd <= state.viewStart) return;
    const key = rangeViewKey();
    if (!key || state.rangesLoadedKey === key || state.rangesLoadingKey === key) return;
    if (state.rangesLoadTimer) window.clearTimeout(state.rangesLoadTimer);
    state.rangesLoadTimer = window.setTimeout(() => {
      state.rangesLoadTimer = null;
      loadTimelineRanges(key);
    }, RANGE_LOAD_DEBOUNCE_MS);
  }

  async function loadTimelineRanges(key = rangeViewKey() || "initial", options = {}) {
    if (!key || state.rangesLoadingKey === key) return;
    const apply = options.apply !== false;
    if (apply && !options.force && state.rangesLoadedKey === key && timelineRangeCacheFresh(key)) return;
    const view = parseRangeViewKey(key);
    if (!view) return;

    if (!options.force) {
      const cached = timelineRangeCacheGet(key);
      if (cached) {
        if (apply) applyCachedTimelineRanges(cached);
        return cached;
      }
    }

    if (apply) state.rangesLoadingKey = key;
    const requestSeq = apply ? ++state.rangesRequestSeq : state.rangesRequestSeq;

    try {
      const response = await fetch(withPlaybackToken(timelineRangesPath(view)), {
        cache: "no-store",
        headers: { accept: "application/json" }
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const data = await response.json();
      if (apply && requestSeq !== state.rangesRequestSeq) return;

      const entry = normalizeTimelineRangeCacheEntry(key, view, data);
      timelineRangeCachePut(entry);
      if (apply) applyTimelineRangeEntry(entry);
      return entry;
    } catch (error) {
      if (!apply) return null;
      if (requestSeq !== state.rangesRequestSeq) return;
      if (timelapsePlaybackActive()) return;
      state.ranges = [];
      state.archiveGapReasons = [];
      if (view.initial || !state.loadedOnce) {
        state.recordingStart = null;
        state.recordingEnd = null;
      }
      state.rangesLoadedKey = null;
      state.rangesBucketSeconds = 0;
      state.motionIntervals = [];
      state.motionIntervalsSignature = "";
      state.motionLoadedKey = null;
      state.motionLoadingKey = null;
      resetMotionPlaybackWindows();
      updateTimelineBounds();
      ensureExportSelection();
      renderTimeline();
      if (!state.loadedOnce) setStatus(error.message || "archive unavailable", "error");
    } finally {
      if (apply && state.rangesLoadingKey === key) state.rangesLoadingKey = null;
    }
  }

  function normalizeTimelineRangeCacheEntry(key, view, data) {
    return {
      key,
      view,
      ranges: normalizeRanges(Array.isArray(data.ranges) ? data.ranges : []),
      gapReasons: Array.isArray(data.gapReasons) ? data.gapReasons : [],
      archiveStart: finiteNumber(data.archiveStart),
      archiveEnd: finiteNumber(data.archiveEnd),
      bucketSeconds: Math.max(0, Math.floor(Number(data.bucketSeconds) || 0)),
      cachedAt: Date.now()
    };
  }

  function applyCachedTimelineRanges(entry) {
    state.rangesRequestSeq += 1;
    applyTimelineRangeEntry(entry);
  }

  function applyTimelineRangeEntry(entry) {
    state.archiveGapReasons = entry.gapReasons.slice();
    updateRecordingBounds(
      {
        archiveStart: entry.archiveStart,
        archiveEnd: entry.archiveEnd
      },
      entry.view
    );
    state.ranges = cloneRanges(entry.ranges);
    state.rangesLoadedKey = entry.key;
    state.rangesBucketSeconds = entry.bucketSeconds;
    if (timelapsePlaybackActive()) {
      state.loadedOnce = true;
      return;
    }
    if (state.ranges.length === 0) {
      state.motionIntervals = [];
      state.motionIntervalsSignature = "";
      state.motionLoadedKey = null;
      state.motionLoadingKey = null;
      resetMotionPlaybackWindows();
    }
    updateTimelineBounds();
    ensureExportSelection();
    renderTimeline();
    ensureMotionIntervalsForView();
    state.loadedOnce = true;
  }

  function cloneRanges(ranges) {
    return ranges.map((range) => ({ from: range.from, duration: range.duration }));
  }

  function timelineRangeCacheGet(key) {
    const entry = state.rangesCache.get(key);
    if (!entry) return null;
    if (!timelineRangeCacheEntryFresh(entry)) {
      state.rangesCache.delete(key);
      return null;
    }
    state.rangesCache.delete(key);
    state.rangesCache.set(key, entry);
    return entry;
  }

  function timelineRangeCacheFresh(key) {
    const entry = state.rangesCache.get(key);
    return Boolean(entry && timelineRangeCacheEntryFresh(entry));
  }

  function timelineRangeCacheEntryFresh(entry) {
    return timelineRangeCacheAgeMs(entry) <= RANGE_CACHE_TTL_MS;
  }

  function timelineRangeCacheAgeMs(entry) {
    return Date.now() - Number(entry?.cachedAt || 0);
  }

  function timelineRangeCachePut(entry) {
    if (!entry || !entry.key) return;
    state.rangesCache.delete(entry.key);
    state.rangesCache.set(entry.key, entry);
    while (state.rangesCache.size > RANGE_CACHE_MAX_ENTRIES) {
      const oldestKey = state.rangesCache.keys().next().value;
      if (!oldestKey) break;
      state.rangesCache.delete(oldestKey);
    }
  }

  function timelineExactRangeCacheForUnix(unix) {
    const target = Number(unix);
    if (!Number.isFinite(target)) return null;

    let best = null;
    for (const entry of state.rangesCache.values()) {
      const view = entry.view;
      if (!view || view.initial || view.bucket !== 0) continue;
      if (!timelineRangeCacheEntryFresh(entry)) continue;
      if (target < view.from || target > view.to) continue;
      if (!best || (entry.cachedAt || 0) > (best.cachedAt || 0)) best = entry;
    }
    return best;
  }

  function updateRecordingBounds(data, view) {
    const archiveStart = finiteNumber(data.archiveStart);
    const archiveEnd = finiteNumber(data.archiveEnd);

    if (!Number.isFinite(archiveStart) || !Number.isFinite(archiveEnd) || archiveEnd <= archiveStart) {
      if (view.initial) {
        state.recordingStart = null;
        state.recordingEnd = null;
      }
      return;
    }

    if (view.initial || !Number.isFinite(state.recordingStart) || !Number.isFinite(state.recordingEnd)) {
      state.recordingStart = archiveStart;
      state.recordingEnd = archiveEnd;
      return;
    }

    state.recordingStart = Math.min(state.recordingStart, archiveStart);
    state.recordingEnd = Math.max(state.recordingEnd, archiveEnd);
  }

  function rangeViewKey() {
    if (!state.viewStart || !state.viewEnd || state.viewEnd <= state.viewStart) return null;
    return `${Math.floor(state.viewStart)}:${Math.ceil(state.viewEnd)}:${rangeAggregationSeconds()}`;
  }

  function parseRangeViewKey(key) {
    if (key === "initial") return { initial: true, bucket: 0 };
    const [from, to, bucket = 0] = String(key).split(":").map((value) => Number(value));
    if (!Number.isFinite(from) || !Number.isFinite(to) || !Number.isFinite(bucket) || to <= from) return null;
    return { from: Math.floor(from), to: Math.ceil(to), bucket: Math.max(0, Math.floor(bucket)) };
  }

  function timelineRangesPath(view) {
    const params = new URLSearchParams();
    if (!view.initial) {
      params.set("from", String(view.from));
      params.set("to", String(view.to));
    }
    if (view.bucket > 0) params.set("bucket", String(view.bucket));
    const query = params.toString();
    return `/${encodeURIComponent(state.cameraName)}/timeline_ranges.json${query ? `?${query}` : ""}`;
  }

  function rangeAggregationSeconds() {
    if (!els.timeline || !state.viewStart || !state.viewEnd || state.viewEnd <= state.viewStart) return 0;
    const width = Math.max(1, Math.floor(els.timeline.clientWidth || els.timelineTrack.clientWidth || 0));
    const secondsPerPixel = (state.viewEnd - state.viewStart) / width;
    const bucket = Math.round(secondsPerPixel * RANGE_AGGREGATION_TARGET_PX);
    if (bucket < RANGE_AGGREGATION_MIN_SECONDS) return 0;
    return Math.min(RANGE_AGGREGATION_MAX_SECONDS, bucket);
  }

  async function ensureExactRangesForUnix(unix) {
    const target = Number(unix);
    if (!Number.isFinite(target)) return;
    if (state.rangesBucketSeconds === 0 && findRange(target)) return { ranges: state.ranges };

    const cached = timelineExactRangeCacheForUnix(target);
    if (cached) return cached;

    const span = Math.max(TIMELINE_MIN_WINDOW_SECONDS, Math.min(ARCHIVE_PLAY_WINDOW_SECONDS, liveTimelineSpan(target)));
    const min = Number.isFinite(state.recordingStart) ? state.recordingStart : target - span;
    const max = Number.isFinite(state.recordingEnd) ? state.recordingEnd : target + span;
    const from = Math.max(min, Math.floor(target - span / 2));
    const to = Math.min(max, Math.ceil(target + span));
    if (to <= from) return;

    return loadTimelineRanges(`${from}:${to}:0`, { apply: false });
  }

  async function ensureArchiveRangesForUnix(unix) {
    const exact = await ensureExactRangesForUnix(unix);
    const exactRanges = Array.isArray(exact?.ranges) ? exact.ranges : [];
    if (state.ranges.length === 0 && exactRanges.length === 0) await loadRanges();
    if (exactRanges.length === 0 && !availableArchiveTime(unix)) await loadRanges();
    return exact;
  }

  function finiteNumber(value) {
    const number = Number(value);
    return Number.isFinite(number) ? number : null;
  }

  function optimisticGrowLatestRange() {
    if (!state.dvrEnabled || state.ranges.length === 0) return;
    if (timelapsePlaybackActive()) return;
    if (state.timelineDrag || state.selectionDrag || state.playheadDrag) return;

    const last = state.ranges[state.ranges.length - 1];
    const now = nowUnix();
    const currentEnd = last.from + last.duration;
    if (Number.isFinite(state.recordingEnd) && currentEnd < state.recordingEnd - 2) return;
    if (currentEnd >= now) return;
    if (state.mode !== "live" && currentEnd < now - RANGE_REFRESH_MS / 1000 - 5) return;

    const nextEnd = Math.min(now, currentEnd + 1);
    last.duration = nextEnd - last.from;
    state.recordingEnd = Math.max(state.recordingEnd || 0, nextEnd);
    updateTimelineBounds();
    renderTimeline();
  }

  function ensureMotionIntervalsForView() {
    if (!state.dvrEnabled || !state.viewStart || !state.viewEnd || state.viewEnd <= state.viewStart) return;
    if (timelapsePlaybackActive()) return;
    const key = motionViewKey();
    if (!key) {
      state.motionLoadedKey = null;
      state.motionLoadingKey = null;
      return;
    }
    if (state.motionLoadedKey === key) return;

    const cached = motionCacheCoverageForKey(key);
    if (cached.complete) {
      applyMotionIntervals(key, cached.intervals);
      return;
    }

    if (state.motionLoadingKey === key) return;
    scheduleMotionLoad(key);
  }

  async function loadMotionIntervals(key = motionViewKey()) {
    if (!key) return;
    const view = parseMotionViewKey(key);
    if (!view) return;

    const cached = motionCacheCoverageForView(view);
    if (cached.complete) {
      applyMotionIntervals(key, cached.intervals);
      return;
    }

    const nextSpan = cached.missingSpans[0] || { from: view.from, to: view.to };
    if (!nextSpan || nextSpan.to <= nextSpan.from) return;

    if (state.motionLoadingKey && state.motionLoadingKey !== key) abortMotionTimelineRequest();

    state.motionLoadingKey = key;
    const requestView = { from: nextSpan.from, to: nextSpan.to, bucket: view.bucket };
    const requestSeq = ++state.motionRequestSeq;
    const controller = motionAbortController();
    state.motionAbortController = controller;
    state.motionRequestStartedAt = Date.now();

    try {
      const intervals = await fetchMotionIntervals(motionEventsPath(requestView), {
        signal: controller?.signal
      });
      if (requestSeq !== state.motionRequestSeq) return;

      motionCachePut(requestView, intervals);
      const refreshed = motionCacheCoverageForView(view);
      if (refreshed.complete) {
        applyMotionIntervals(key, refreshed.intervals);
      } else if (state.motionLoadingKey === key) {
        scheduleMotionLoad(key);
      }
    } catch (error) {
      if (isAbortError(error)) return;
      if (requestSeq === state.motionRequestSeq) {
        // Keep the last valid event timeline; transient refresh failures should not erase controls.
        state.motionLoadedKey = null;
      }
    } finally {
      if (state.motionLoadingKey === key) state.motionLoadingKey = null;
      if (state.motionAbortController === controller) state.motionAbortController = null;
    }
  }

  function scheduleMotionLoad(key) {
    if (!key) return;
    if (state.motionLoadingKey && state.motionLoadingKey !== key) {
      abortMotionTimelineRequest();
      state.motionLoadingKey = null;
      state.motionRequestSeq += 1;
    }
    state.motionQueuedKey = key;
    if (state.motionLoadTimer) window.clearTimeout(state.motionLoadTimer);

    const elapsed = Date.now() - Number(state.motionRequestStartedAt || 0);
    const throttleDelay = Math.max(0, MOTION_REQUEST_MIN_INTERVAL_MS - elapsed);
    const delay = Math.max(RANGE_LOAD_DEBOUNCE_MS, throttleDelay);
    state.motionLoadTimer = window.setTimeout(() => {
      state.motionLoadTimer = null;
      const queuedKey = state.motionQueuedKey;
      state.motionQueuedKey = null;
      loadMotionIntervals(queuedKey);
    }, delay);
  }

  function applyMotionIntervals(key, intervals) {
    const signature = motionIntervalsSignature(intervals);
    if (signature !== state.motionIntervalsSignature) {
      resetMotionPlaybackWindows({ keepPlaybackPosition: true });
    }
    state.motionIntervals = intervals;
    state.motionIntervalsSignature = signature;
    state.motionLoadedKey = key;
    renderTimeline();
  }

  async function fetchMotionIntervals(path, options = {}) {
    const response = await fetch(withPlaybackToken(path), {
      headers: { accept: "application/json" },
      signal: options.signal
    });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const data = await response.json();
    return normalizeMotionIntervals(data.intervals || [], data.devices || []);
  }

  function motionEventsPath(view) {
    const params = new URLSearchParams({
      from: String(Math.floor(view.from)),
      to: String(Math.ceil(view.to))
    });
    if (view.bucket > 0) params.set("bucket", String(Math.floor(view.bucket)));
    return `/${encodeURIComponent(state.cameraName)}/motion_events.json?${params.toString()}`;
  }

  function motionAbortController() {
    return typeof AbortController === "function" ? new AbortController() : null;
  }

  function abortMotionTimelineRequest() {
    if (!state.motionAbortController) return;
    try {
      state.motionAbortController.abort();
    } catch (_error) {
      // AbortController.abort() is best-effort here.
    }
    state.motionAbortController = null;
  }

  function isAbortError(error) {
    const abortCode = typeof DOMException === "function" ? DOMException.ABORT_ERR : undefined;
    return error && (error.name === "AbortError" || (abortCode != null && error.code === abortCode));
  }

  function motionCacheCoverageForKey(key) {
    const view = parseMotionViewKey(key);
    return view ? motionCacheCoverageForView(view) : { complete: false, intervals: [], missingSpans: [] };
  }

  function motionCacheCoverageForView(view) {
    const normalizedView = normalizeMotionView(view);
    if (!normalizedView) return { complete: false, intervals: [], missingSpans: [] };

    pruneMotionCache();

    const candidates = [];
    const touchedKeys = [];
    for (const [key, entry] of state.motionCache.entries()) {
      if (!motionCacheEntryFresh(entry)) {
        state.motionCache.delete(key);
        continue;
      }
      if (!motionCacheEntryCoversResolution(entry, normalizedView)) continue;
      if (entry.to <= normalizedView.from || entry.from >= normalizedView.to) continue;
      candidates.push(entry);
      touchedKeys.push(key);
    }
    touchedKeys.forEach((key) => touchMotionCacheEntry(key));

    if (candidates.length === 0) {
      return {
        complete: false,
        intervals: [],
        missingSpans: [{ from: normalizedView.from, to: normalizedView.to }]
      };
    }

    const coverage = mergeSimpleSpans(
      candidates.map((entry) => ({
        from: Math.max(entry.from, normalizedView.from),
        to: Math.min(entry.to, normalizedView.to)
      }))
    );
    const missingSpans = motionMissingSpans(normalizedView, coverage);
    const intervals = aggregateMotionIntervals(
      candidates.flatMap((entry) => clipMotionIntervals(entry.intervals, normalizedView.from, normalizedView.to)),
      normalizedView.bucket,
      normalizedView.from,
      normalizedView.to
    );

    return { complete: missingSpans.length === 0, intervals, missingSpans };
  }

  function normalizeMotionView(view) {
    const from = Math.floor(Number(view?.from));
    const to = Math.ceil(Number(view?.to));
    const bucket = Math.max(0, Math.floor(Number(view?.bucket) || 0));
    if (!Number.isFinite(from) || !Number.isFinite(to) || to <= from) return null;
    return { from, to, bucket };
  }

  function motionCacheEntryCoversResolution(entry, view) {
    if (!entry || !view) return false;
    if (view.bucket === 0) return entry.bucket === 0;
    return entry.bucket === 0 || entry.bucket <= view.bucket;
  }

  function motionMissingSpans(view, coverage) {
    const missing = [];
    let cursor = view.from;
    for (const span of coverage) {
      if (span.from > cursor) missing.push({ from: cursor, to: span.from });
      cursor = Math.max(cursor, span.to);
    }
    if (cursor < view.to) missing.push({ from: cursor, to: view.to });
    return missing.filter((span) => span.to > span.from);
  }

  function mergeSimpleSpans(spans) {
    return spans
      .filter((span) => Number.isFinite(span.from) && Number.isFinite(span.to) && span.to > span.from)
      .sort((left, right) => left.from - right.from || left.to - right.to)
      .reduce((acc, span) => {
        const last = acc[acc.length - 1];
        if (!last || span.from > last.to) {
          acc.push({ from: span.from, to: span.to });
        } else {
          last.to = Math.max(last.to, span.to);
        }
        return acc;
      }, []);
  }

  function clipMotionIntervals(intervals, from, to) {
    return (Array.isArray(intervals) ? intervals : [])
      .map((interval) => {
        const start = Math.max(Number(interval.from), from);
        const end = Math.min(Number(interval.to), to);
        return {
          ...interval,
          from: start,
          to: end,
          duration: Math.max(0, end - start)
        };
      })
      .filter((interval) => Number.isFinite(interval.from) && Number.isFinite(interval.to) && interval.to > interval.from);
  }

  function aggregateMotionIntervals(intervals, bucket, from, to) {
    const normalized = bucket > 0
      ? intervals.map((interval) => {
          const start = Math.max(from, Math.floor(interval.from / bucket) * bucket);
          const end = Math.min(to, Math.ceil(interval.to / bucket) * bucket);
          return {
            ...interval,
            from: start,
            to: end,
            duration: Math.max(0, end - start)
          };
        })
      : intervals;

    return mergeMotionIntervals(normalized);
  }

  function mergeMotionIntervals(intervals) {
    return (Array.isArray(intervals) ? intervals : [])
      .filter((interval) => Number.isFinite(interval.from) && Number.isFinite(interval.to) && interval.to > interval.from)
      .sort((left, right) =>
        left.from - right.from ||
        left.to - right.to ||
        String(left.state).localeCompare(String(right.state)) ||
        String(left.deviceId).localeCompare(String(right.deviceId))
      )
      .reduce((acc, interval) => {
        const last = acc[acc.length - 1];
        if (
          last &&
          last.state === interval.state &&
          last.deviceId === interval.deviceId &&
          last.deviceName === interval.deviceName &&
          interval.from <= last.to + 1
        ) {
          last.to = Math.max(last.to, interval.to);
          last.duration = last.to - last.from;
        } else {
          acc.push({ ...interval, duration: interval.to - interval.from });
        }
        return acc;
      }, []);
  }

  function motionCacheKey(view) {
    return `${Math.floor(view.from)}:${Math.ceil(view.to)}:${Math.max(0, Math.floor(view.bucket || 0))}`;
  }

  function motionCachePut(view, intervals) {
    const normalizedView = normalizeMotionView(view);
    if (!normalizedView) return;
    const key = motionCacheKey(normalizedView);
    const entry = {
      key,
      from: normalizedView.from,
      to: normalizedView.to,
      bucket: normalizedView.bucket,
      intervals: mergeMotionIntervals(intervals),
      cachedAt: Date.now()
    };
    state.motionCache.delete(key);
    state.motionCache.set(key, entry);
    pruneMotionCache();
  }

  function motionCacheDeleteOverlapping(view) {
    const normalizedView = normalizeMotionView(view);
    if (!normalizedView) return;

    for (const [key, entry] of state.motionCache.entries()) {
      if (entry.to <= normalizedView.from || entry.from >= normalizedView.to) continue;
      state.motionCache.delete(key);
    }
  }

  function touchMotionCacheEntry(key) {
    const entry = state.motionCache.get(key);
    if (!entry) return;
    state.motionCache.delete(key);
    state.motionCache.set(key, entry);
  }

  function pruneMotionCache() {
    for (const [key, entry] of state.motionCache.entries()) {
      if (!motionCacheEntryFresh(entry)) state.motionCache.delete(key);
    }
    while (state.motionCache.size > MOTION_CACHE_MAX_ENTRIES) {
      const oldestKey = state.motionCache.keys().next().value;
      if (!oldestKey) break;
      state.motionCache.delete(oldestKey);
    }
  }

  function motionCacheEntryFresh(entry) {
    return Date.now() - Number(entry?.cachedAt || 0) <= MOTION_CACHE_TTL_MS;
  }

  function motionViewKey() {
    if (!state.viewStart || !state.viewEnd || state.viewEnd <= state.viewStart) return null;
    const bounds = motionVisibleDayBounds();
    if (!bounds) return null;
    return `${bounds.from}:${bounds.to}:${motionAggregationSeconds()}`;
  }

  function parseMotionViewKey(key) {
    const [from, to, bucket = 0] = String(key).split(":").map((value) => Number(value));
    if (!Number.isFinite(from) || !Number.isFinite(to) || !Number.isFinite(bucket) || to <= from) return null;
    return { from, to, bucket: Math.max(0, Math.floor(bucket)) };
  }

  function motionVisibleDayBounds() {
    const nowBucket = Math.ceil(nowUnix() / MOTION_VIEW_BUCKET_SECONDS) * MOTION_VIEW_BUCKET_SECONDS;
    const from = startOfLocalDayUnix(state.viewStart);
    const dayTo = startOfNextLocalDayUnix(state.viewEnd);
    const to = Math.min(dayTo, nowBucket);
    if (!Number.isFinite(from) || !Number.isFinite(to) || to <= from) return null;
    return { from, to };
  }

  function startOfLocalDayUnix(unix) {
    const date = new Date(Number(unix) * 1000);
    date.setHours(0, 0, 0, 0);
    return Math.floor(date.getTime() / 1000);
  }

  function startOfNextLocalDayUnix(unix) {
    const date = new Date(Number(unix) * 1000);
    date.setHours(0, 0, 0, 0);
    date.setDate(date.getDate() + 1);
    return Math.floor(date.getTime() / 1000);
  }

  function motionAggregationSeconds() {
    if (!els.timeline || !state.viewStart || !state.viewEnd || state.viewEnd <= state.viewStart) return 0;
    const width = Math.max(1, Math.floor(els.timeline.clientWidth || els.timelineTrack.clientWidth || 0));
    const secondsPerPixel = (state.viewEnd - state.viewStart) / width;
    const bucket = Math.round(secondsPerPixel * MOTION_AGGREGATION_TARGET_PX);
    if (bucket < MOTION_AGGREGATION_MIN_SECONDS) return 0;
    return Math.min(MOTION_AGGREGATION_MAX_SECONDS, bucket);
  }

  function invalidateMotionIntervals() {
    if (timelapsePlaybackActive()) return;
    const key = motionViewKey();
    if (!key) return;
    if (!forceMotionRefreshForKey(key)) return;

    const view = parseMotionViewKey(key);
    if (view) motionCacheDeleteOverlapping(view);

    state.motionLoadedKey = null;
    ensureMotionIntervalsForView();
  }

  function forceMotionRefreshForKey(key) {
    return state.mode === "live" || state.liveFollow || motionViewContainsArchiveHead(key);
  }

  function motionViewContainsArchiveHead(key) {
    const view = parseMotionViewKey(key);
    if (!view) return false;

    const head = archiveHeadUnix();
    if (!Number.isFinite(head)) return false;

    const tolerance = Math.max(2, Math.min(60, Math.ceil(Number(view.bucket || 0) || 0)));
    return head >= view.from - tolerance && head <= view.to + tolerance;
  }

  function resetMotionPlaybackWindows(options = {}) {
    state.motionPlaybackWindows = [];
    state.motionPlaybackLoadedFrom = null;
    state.motionPlaybackLoadedTo = null;
    state.motionPlaybackLoading = null;
    state.motionPlaybackRequestSeq += 1;
    if (!options.keepPlaybackPosition) {
      state.motionPlaybackActiveWindow = null;
      state.motionPlaybackSeenUntil = null;
    }
  }

  function resetMotionArchiveMap() {
    stopMotionArchiveMapRefresh();
    state.motionArchiveMap = [];
    state.motionArchiveWindows = [];
    state.motionArchiveRangeEnd = null;
    state.motionArchiveMapKey = null;
    state.motionArchiveMapUrl = "";
    state.motionArchiveMapRefreshing = false;
    state.motionArchiveContinuing = false;
  }

  function normalizeMotionDevices(devices) {
    const byId = new Map();
    for (const device of devices) {
      const id = device.deviceId || device.device_id || device.id || "";
      if (!id) continue;
      byId.set(id, {
        deviceName: device.deviceName || device.device_name || device.name || ""
      });
    }
    return byId;
  }

  function normalizeMotionIntervals(intervals, devices = []) {
    const devicesById = normalizeMotionDevices(devices);

    return intervals
      .map((interval) => {
        const from = Number(interval.from);
        const to = Number(interval.to || from + Number(interval.duration));
        const deviceId = interval.deviceId || interval.device_id || "";
        const device = devicesById.get(deviceId) || {};
        return {
          from,
          to,
          duration: Math.max(0, to - from),
          state: String(interval.state || ""),
          deviceId,
          deviceName: device.deviceName || ""
        };
      })
      .filter(
        (interval) =>
          Number.isFinite(interval.from) &&
          Number.isFinite(interval.to) &&
          interval.to > interval.from &&
          ["motion", "idle", "unavailable"].includes(interval.state)
      )
      .sort((left, right) => left.from - right.from || left.to - right.to);
  }

  function motionIntervalsSignature(intervals) {
    if (!Array.isArray(intervals) || intervals.length === 0) return "";

    return intervals
      .map((interval) =>
        [
          Math.round(interval.from),
          Math.round(interval.to),
          interval.state,
          interval.deviceId
        ].join(":")
      )
      .join("|");
  }

  function normalizeRanges(ranges) {
    return ranges
      .map((range) => ({
        from: Number(range.from),
        duration: Number(range.duration)
      }))
      .filter((range) => Number.isFinite(range.from) && Number.isFinite(range.duration) && range.duration > 0)
      .sort((left, right) => left.from - right.from)
      .reduce((acc, range) => {
        const last = acc[acc.length - 1];
        if (!last || range.from > last.from + last.duration + 1) {
          acc.push(range);
        } else {
          const end = Math.max(last.from + last.duration, range.from + range.duration);
          last.duration = end - last.from;
        }
        return acc;
      }, []);
  }

  function archiveGapReasonText() {
    if (!Array.isArray(state.archiveGapReasons) || state.archiveGapReasons.length === 0) return "";
    const volumes = state.archiveGapReasons
      .map((reason) => {
        const id = reason.volumeId || "unknown";
        const detail = reason.detail || reason.state || reason.reason || "unavailable";
        return `${id} (${detail})`;
      })
      .join(", ");
    return `возможны пропуски из-за недоступных томов: ${volumes}`;
  }

  function updateTimelineBounds() {
    if (timelapsePlaybackActive()) return;

    const recordingStart = Number.isFinite(state.recordingStart)
      ? state.recordingStart
      : state.ranges[0]?.from;
    const recordingEnd = Number.isFinite(state.recordingEnd)
      ? state.recordingEnd
      : rangeListEnd(state.ranges);

    if (!Number.isFinite(recordingStart) || !Number.isFinite(recordingEnd) || recordingEnd <= recordingStart) {
      state.allStart = null;
      state.allEnd = null;
      state.viewStart = null;
      state.viewEnd = null;
      return;
    }

    state.allStart = recordingStart;
    const currentSpan = state.viewStart && state.viewEnd ? state.viewEnd - state.viewStart : null;

    if (state.mode === "live" && state.liveFollow) {
      state.allEnd = timelineFutureMaxEnd(currentSpan || liveTimelineSpan(nowUnix()));
      state.playheadUnix = nowUnix();
      syncLiveTimelineBounds(state.playheadUnix, true);
      return;
    }

    if (state.timelineWindow === "all") {
      setFullArchiveTimelineView();
      return;
    }

    state.allEnd = timelineFutureMaxEnd(currentSpan || liveTimelineSpan(nowUnix()));

    if (currentSpan && currentSpan > 0) {
      const configuredSpan = Number(state.timelineWindow);
      setTimelineView(state.viewStart, Number.isFinite(configuredSpan) ? configuredSpan : currentSpan);
    } else {
      setFixedViewAround(state.playheadUnix || state.requestedStart || recordingEnd);
    }
  }

  function archiveTimelineBounds() {
    const start = Number.isFinite(state.recordingStart)
      ? state.recordingStart
      : state.ranges[0]?.from;
    const end = Number.isFinite(state.recordingEnd)
      ? state.recordingEnd
      : rangeListEnd(state.ranges);
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return null;
    return { start, end };
  }

  function setFullArchiveTimelineView() {
    const bounds = archiveTimelineBounds();
    if (!bounds) return false;

    const archiveSpan = Math.max(1, Math.round(bounds.end - bounds.start));
    const viewSpan = Math.max(TIMELINE_MIN_WINDOW_SECONDS, archiveSpan * 2);

    state.timelineWindow = "all";
    state.allStart = bounds.start;
    state.allEnd = bounds.start + viewSpan;
    state.viewStart = bounds.start;
    state.viewEnd = state.allEnd;
    return true;
  }

  function renderTimeline() {
    if (!state.dvrEnabled) return;
    els.timelineTrack.innerHTML = "";
    els.ticks.innerHTML = "";

    if (!state.viewStart || !state.viewEnd || state.viewEnd <= state.viewStart) {
      const reasonText = archiveGapReasonText();
      els.rangeLabel.textContent = reasonText ? `Архив недоступен; ${reasonText}` : "Архив недоступен";
      els.exportLabel.textContent = "-";
      els.playhead.classList.remove("is-visible");
      els.liveMarker.classList.remove("is-visible");
      hideExportSelection();
      updateZoomButtons();
      return;
    }

    if (timelapsePlaybackActive()) {
      renderTimelapseTimeline();
      return;
    }

    const span = state.viewEnd - state.viewStart;
    const loadedSpans = timelineLoadedSpansForCurrentView();
    const visibleRanges = [];

    for (const range of state.ranges) {
      const start = Math.max(range.from, state.viewStart);
      const end = Math.min(range.from + range.duration, state.viewEnd);
      if (end <= start) continue;
      for (const segment of clipSpanToCoverage(start, end, loadedSpans)) {
        visibleRanges.push({ start: segment.from, end: segment.to });
        appendBar("range-bar", segment.from, segment.to, span);
      }
    }

    appendUnavailableTimelineSpans(visibleRanges, loadedSpans, span);
    renderMotionSegments(span);
    renderTicks(span);
    renderMarkers();
    els.rangeLabel.textContent = `${formatShortDateTime(state.viewStart)} - ${formatShortDateTime(state.viewEnd)}`;
    updateZoomButtons();
    ensureRangesForView();
    ensureMotionIntervalsForView();
  }

  function renderTimelapseTimeline() {
    const span = state.viewEnd - state.viewStart;

    appendTimelapseBars(span);
    renderTicks(span);
    renderTimelapseMarkers();
    renderTimelapseLabels();

    updateZoomButtons();
  }

  function appendTimelapseBars(span) {
    if (!Number.isFinite(span) || span <= 0) return;

    const map = timelapseValidMediaMap();
    if (map.length > 0) {
      for (const segment of map) {
        const start = Math.max(segment.archiveFrom, state.viewStart);
        const end = Math.min(segment.archiveTo, state.viewEnd);
        if (end <= start) continue;
        appendTimelapseSegmentBar(start, end, span, segment);
      }
      return;
    }

    if (!Number.isFinite(state.archiveStart) || !Number.isFinite(state.archiveEnd)) return;
    const start = Math.max(state.archiveStart, state.viewStart);
    const end = Math.min(state.archiveEnd, state.viewEnd);
    if (end > start) appendTimelapseSegmentBar(start, end, span, null);
  }

  function appendTimelapseSegmentBar(start, end, span, segment) {
    const bar = document.createElement("div");
    bar.className = "range-bar timelapse-range-bar";
    bar.style.left = `${((start - state.viewStart) / span) * 100}%`;
    bar.style.width = `${Math.max(((end - start) / span) * 100, 0.2)}%`;
    bar.title = timelapseSegmentTitle(start, end, segment);
    els.timelineTrack.appendChild(bar);
  }

  function timelapseSegmentTitle(start, end, segment) {
    const archiveLabel = `${formatDateTime(start)} - ${formatDateTime(end)}`;
    if (!segment) return archiveLabel;

    const mediaStart = timelapseMediaTimeForArchive(start);
    const mediaEnd = timelapseMediaTimeForArchive(end);
    if (!Number.isFinite(mediaStart) || !Number.isFinite(mediaEnd)) return archiveLabel;
    return `${archiveLabel} · Timelapse ${formatMediaClock(mediaStart)} - ${formatMediaClock(mediaEnd)}`;
  }

  function appendBar(className, start, end, span, titleSuffix = "") {
    const bar = document.createElement("div");
    bar.className = className;
    bar.style.left = `${((start - state.viewStart) / span) * 100}%`;
    bar.style.width = `${Math.max(((end - start) / span) * 100, 0.2)}%`;
    bar.title = `${formatDateTime(start)} - ${formatDateTime(end)}${titleSuffix}`;
    els.timelineTrack.appendChild(bar);
  }

  function renderMotionSegments(span) {
    const motionTimelineNow = nowUnix();

    for (const interval of state.motionIntervals) {
      const start = Math.max(interval.from, state.viewStart);
      const end = Math.min(interval.to, state.viewEnd, motionTimelineNow);
      if (end <= start) continue;

      const segment = document.createElement(interval.state === "motion" ? "button" : "div");
      if (interval.state === "motion") segment.type = "button";
      segment.className = `motion-event-bar is-${interval.state}`;
      segment.style.left = `${((start - state.viewStart) / span) * 100}%`;
      segment.style.width = `${Math.max(((end - start) / span) * 100, 0.15)}%`;
      segment.title = motionIntervalTitle(interval, start, end);
      segment.setAttribute("aria-label", segment.title);

      if (interval.state === "motion") {
        segment.addEventListener("pointerdown", (event) => {
          event.preventDefault();
          event.stopPropagation();
        });
        segment.addEventListener("click", (event) => {
          event.preventDefault();
          event.stopPropagation();
          selectMotionInterval(interval);
        });
      } else {
        segment.tabIndex = -1;
        segment.setAttribute("aria-hidden", "true");
      }

      els.timelineTrack.appendChild(segment);
    }
  }

  function motionIntervalTitle(interval, visibleStart = interval.from, visibleEnd = interval.to) {
    const labels = {
      motion: "Движение",
      idle: "Нет движения",
      unavailable: "Нет данных ONVIF"
    };
    const device = interval.deviceName ? ` · ${interval.deviceName}` : "";
    return `${labels[interval.state] || interval.state}${device}: ${formatDateTime(visibleStart)} - ${formatDateTime(visibleEnd)}`;
  }

  function selectMotionInterval(interval) {
    if (!state.exportSelectionEnabled || interval.state !== "motion" || state.ranges.length === 0) return;
    const min = state.ranges[0].from;
    const max = Math.floor(lastRangeEnd());
    const start = Math.max(min, Math.floor(interval.from - MOTION_PLAYBACK_PADDING_SECONDS));
    const end = Math.min(max, Math.ceil(interval.to + MOTION_PLAYBACK_PADDING_SECONDS));
    const windows = clipMotionPlaybackWindowToRanges(start, end);
    if (windows.length === 0) return;
    state.exportStart = windows[0].start;
    state.exportEnd = windows[windows.length - 1].end;
    renderTimeline();
  }

  function motionPlaybackWindowsFromIntervals(intervals) {
    if (state.ranges.length === 0) return [];
    const min = state.ranges[0].from;
    const max = Math.floor(lastRangeEnd());

    return intervals
      .filter((interval) => interval.state === "motion")
      .flatMap((interval) =>
        clipMotionPlaybackWindowToRanges(
          Math.max(min, Math.floor(interval.from - MOTION_PLAYBACK_PADDING_SECONDS)),
          Math.min(max, Math.ceil(interval.to + MOTION_PLAYBACK_PADDING_SECONDS))
        )
      )
      .filter((window) => Number.isFinite(window.start) && Number.isFinite(window.end) && window.end > window.start)
      .sort((left, right) => left.start - right.start || left.end - right.end)
      .reduce((acc, window) => {
        const last = acc[acc.length - 1];
        if (!last || window.start > last.end + MOTION_PLAYBACK_MERGE_GAP_SECONDS) {
          acc.push(window);
        } else {
          last.end = Math.max(last.end, window.end);
        }
        return acc;
      }, []);
  }

  function clipMotionPlaybackWindowToRanges(start, end) {
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return [];

    return state.ranges
      .map((range) => {
        const rangeStart = range.from;
        const rangeEnd = range.from + range.duration;
        return {
          start: Math.max(start, rangeStart),
          end: Math.min(end, rangeEnd)
        };
      })
      .filter((window) => window.end > window.start);
  }

  async function ensureMotionPlaybackWindows(searchFrom) {
    if (state.ranges.length === 0) return [];

    const min = state.ranges[0].from;
    const max = Math.floor(lastRangeEnd());
    const safeFrom = Math.min(max, Math.max(min, Math.floor(Number(searchFrom) || min)));
    const safeTo = Math.min(max, safeFrom + MOTION_PLAYBACK_LOOKAHEAD_SECONDS);

    if (
      state.motionPlaybackLoadedFrom != null &&
      state.motionPlaybackLoadedTo != null &&
      state.motionPlaybackLoadedFrom <= safeFrom &&
      state.motionPlaybackLoadedTo >= safeTo
    ) {
      return state.motionPlaybackWindows;
    }

    if (state.motionPlaybackLoading) return state.motionPlaybackLoading;

    const view = { from: safeFrom, to: safeTo, bucket: 0 };
    const cached = motionCacheCoverageForView(view);
    if (cached.complete) {
      state.motionPlaybackWindows = motionPlaybackWindowsFromIntervals(cached.intervals);
      state.motionPlaybackLoadedFrom = safeFrom;
      state.motionPlaybackLoadedTo = safeTo;
      return state.motionPlaybackWindows;
    }

    const requestSeq = ++state.motionPlaybackRequestSeq;

    state.motionPlaybackLoading = fetchMotionIntervals(motionEventsPath(view))
      .then((intervals) => {
        if (requestSeq !== state.motionPlaybackRequestSeq) return state.motionPlaybackWindows;
        motionCachePut(view, intervals);
        state.motionPlaybackWindows = motionPlaybackWindowsFromIntervals(intervals);
        state.motionPlaybackLoadedFrom = safeFrom;
        state.motionPlaybackLoadedTo = safeTo;
        return state.motionPlaybackWindows;
      })
      .finally(() => {
        if (requestSeq === state.motionPlaybackRequestSeq) state.motionPlaybackLoading = null;
      });

    return state.motionPlaybackLoading;
  }

  function currentMotionPlaybackWindow(unix) {
    const activeWindow = state.motionPlaybackActiveWindow;
    if (activeWindow && unix >= activeWindow.start && unix < activeWindow.end) return activeWindow;

    const window = state.motionPlaybackWindows.find((item) => unix >= item.start && unix < item.end) || null;
    if (window) activateMotionPlaybackWindow(window);
    return window;
  }

  function activateMotionPlaybackWindow(window) {
    state.motionPlaybackActiveWindow = window;
    state.motionPlaybackSeenUntil = Math.max(state.motionPlaybackSeenUntil || 0, window.end);
  }

  function nextMotionPlaybackWindow(unix) {
    const seenUntil = Number.isFinite(state.motionPlaybackSeenUntil) ? state.motionPlaybackSeenUntil : null;
    const notSeen = (window) => seenUntil == null || window.end > seenUntil + 0.25;

    return (
      state.motionPlaybackWindows.find((window) => notSeen(window) && unix >= window.start && unix < window.end) ||
      state.motionPlaybackWindows.find((window) => notSeen(window) && window.start > unix) ||
      null
    );
  }

  async function findNextMotionPlaybackWindow(unix) {
    const max = Math.floor(lastRangeEnd());
    let searchFrom = unix;

    while (searchFrom <= max) {
      await ensureMotionPlaybackWindows(searchFrom);
      const window = nextMotionPlaybackWindow(unix);
      if (window) return window;

      if (state.motionPlaybackLoadedTo == null || state.motionPlaybackLoadedTo >= max) return null;
      searchFrom = state.motionPlaybackLoadedTo + 1;
    }

    return null;
  }

  async function jumpToMotionPlaybackWindow(window) {
    if (!window) return false;
    if (state.archivePlaybackMode !== "motion" || state.mode !== "archive") return false;
    if (motionArchivePlaybackActive()) return seekMotionArchivePlayback(window.start);

    const previousWindow = state.motionPlaybackActiveWindow;
    const sameWindow = sameMotionPlaybackWindow(previousWindow, window);
    activateMotionPlaybackWindow(window);

    if (sameWindow && archiveTimeInCurrentPlaylist(window.start)) {
      setVideoMediaTime(window.start - state.archiveStart);
      state.playheadUnix = window.start;
      updateClock();
      renderMarkers();
      if (els.video.paused) await maybePlay();
      restorePlaybackStatus();
      return true;
    }

    await playArchiveAt(window.start, { skipMotionAlign: true });
    return true;
  }

  function sameMotionPlaybackWindow(left, right) {
    if (!left || !right) return false;
    return left.start === right.start && left.end === right.end;
  }

  function archiveTimeInCurrentPlaylist(unix) {
    return (
      state.mode === "archive" &&
      Number.isFinite(unix) &&
      Number.isFinite(state.archiveStart) &&
      Number.isFinite(state.archiveEnd) &&
      unix >= state.archiveStart &&
      unix < state.archiveEnd
    );
  }

  async function jumpToNextMotionPlayback(searchFrom) {
    if (state.motionPlaybackSeeking) return;
    state.motionPlaybackSeeking = true;

    try {
      const window = await findNextMotionPlaybackWindow(searchFrom);
      if (state.archivePlaybackMode !== "motion" || state.mode !== "archive") return;
      if (!window) {
        els.video.pause();
        restorePlaybackStatus();
        return;
      }
      await jumpToMotionPlaybackWindow(window);
    } finally {
      state.motionPlaybackSeeking = false;
    }
  }

  function handleVideoEnded() {
    updatePlayButton();

    if (state.mode !== "archive") return;

    const archiveEnd = state.archiveSliding
      ? currentPlaybackUnix()
      : Number.isFinite(state.archiveEnd)
        ? state.archiveEnd
        : currentPlaybackUnix();
    if (!Number.isFinite(archiveEnd)) return;

    if (state.archivePlaybackMode === "timelapse") {
      restorePlaybackStatus();
      return;
    }

    if (state.archivePlaybackMode === "motion") {
      if (state.motionArchiveContinuing) return;
      const nextStart = motionArchivePlaybackActive()
        ? motionArchiveContinuationStart(archiveEnd)
        : archiveEnd + 0.1;
      state.motionArchiveContinuing = true;
      playMotionArchiveAt(nextStart, { continuation: true })
        .catch((error) => setStatus(error.message || String(error), "error"))
        .finally(() => {
          state.motionArchiveContinuing = false;
        });
      return;
    }

    const nextStart = archiveContinuationTarget(archiveEnd);
    if (!Number.isFinite(nextStart)) return;

    playArchiveAt(nextStart).catch((error) => setStatus(error.message || String(error), "error"));
  }

  function enforceMotionPlayback() {
    if (state.archivePlaybackMode !== "motion" || state.mode !== "archive" || state.motionPlaybackSeeking) return;
    if (motionArchivePlaybackActive()) return;
    const unix = currentPlaybackUnix();
    if (!Number.isFinite(unix)) return;

    const window = currentMotionPlaybackWindow(unix);
    if (window && unix < window.end - 0.35) return;

    const searchFrom = window ? window.end + 0.1 : unix;
    jumpToNextMotionPlayback(searchFrom).catch((error) => setStatus(error.message || String(error), "error"));
  }

  async function alignMotionPlaybackToCurrent() {
    if (state.archivePlaybackMode !== "motion" || state.mode !== "archive") return;
    const unix = currentPlaybackUnix();
    if (!Number.isFinite(unix)) return;

    await ensureMotionPlaybackWindows(unix);
    const window = currentMotionPlaybackWindow(unix);
    if (window) return;

    await jumpToNextMotionPlayback(unix);
  }

  function timelineLoadedSpansForCurrentView() {
    const view = normalizeTimelineRangeView({
      from: state.viewStart,
      to: state.viewEnd,
      bucket: rangeAggregationSeconds()
    });
    if (!view) return [];

    const spans = [];

    for (const entry of state.rangesCache.values()) {
      if (!timelineRangeCacheEntryFresh(entry)) continue;
      if (!timelineRangeEntryCoversResolution(entry, view)) continue;

      const loaded = timelineRangeEntryLoadedSpan(entry, view);
      if (!loaded) continue;

      const from = Math.max(view.from, loaded.from);
      const to = Math.min(view.to, loaded.to);
      if (to > from) spans.push({ from, to });
    }

    return mergeSimpleSpans(spans);
  }

  function normalizeTimelineRangeView(view) {
    const from = Math.floor(Number(view?.from));
    const to = Math.ceil(Number(view?.to));
    const bucket = Math.max(0, Math.floor(Number(view?.bucket) || 0));
    if (!Number.isFinite(from) || !Number.isFinite(to) || to <= from) return null;
    return { from, to, bucket };
  }

  function timelineRangeEntryCoversResolution(entry, view) {
    if (!entry || !view) return false;
    const bucket = Math.max(0, Math.floor(Number(entry.bucketSeconds) || 0));
    if (view.bucket === 0) return bucket === 0;
    return bucket === 0 || bucket <= view.bucket;
  }

  function timelineRangeEntryLoadedSpan(entry, view) {
    if (!entry || !entry.view) return null;
    if (!entry.view.initial) return { from: entry.view.from, to: entry.view.to };

    const archiveStart = finiteNumber(entry.archiveStart);
    const archiveEnd = finiteNumber(entry.archiveEnd);
    if (Number.isFinite(archiveStart) && Number.isFinite(archiveEnd) && archiveEnd > archiveStart) {
      return { from: archiveStart, to: archiveEnd };
    }

    const rangeStart = entry.ranges[0]?.from;
    const rangeEnd = rangeListEnd(entry.ranges);
    if (Number.isFinite(rangeStart) && Number.isFinite(rangeEnd) && rangeEnd > rangeStart) {
      return { from: rangeStart, to: rangeEnd };
    }

    return view ? { from: view.from, to: view.to } : null;
  }

  function clipSpanToCoverage(start, end, coverage) {
    return coverage
      .map((span) => ({
        from: Math.max(start, span.from),
        to: Math.min(end, span.to)
      }))
      .filter((span) => span.to > span.from);
  }

  function appendUnavailableTimelineSpans(visibleRanges, loadedSpans, span) {
    const view = normalizeTimelineRangeView({
      from: state.viewStart,
      to: state.viewEnd,
      bucket: rangeAggregationSeconds()
    });
    if (!view) return;

    const availableSpans = timelineAvailableSpansForView(view);
    const outsideSpans = timelineMissingSpans(view, availableSpans);
    for (const segment of outsideSpans) appendOutsideTimeline(segment.from, segment.to, span);

    const loaded = mergeSimpleSpans(loadedSpans);

    for (const availableSpan of availableSpans) {
      const loadedInsideAvailable = clipSpansToSpan(loaded, availableSpan.from, availableSpan.to);
      const unknown = timelineMissingSpans(availableSpan, loadedInsideAvailable);
      for (const segment of unknown) appendUnknown(segment.from, segment.to, span);

      for (const loadedSpan of loadedInsideAvailable) {
        const ranges = clipVisibleRangesToSpan(visibleRanges, loadedSpan.from, loadedSpan.to);
        appendGaps(ranges, span, loadedSpan.from, loadedSpan.to);
      }
    }
  }

  function timelineAvailableSpansForView(view) {
    const start = Number.isFinite(state.recordingStart) ? state.recordingStart : state.ranges[0]?.from;
    const end = Number.isFinite(state.recordingEnd) ? state.recordingEnd : rangeListEnd(state.ranges);
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) {
      return [{ from: view.from, to: view.to }];
    }

    const from = Math.max(view.from, start);
    const to = Math.min(view.to, end);
    return to > from ? [{ from, to }] : [];
  }

  function clipSpansToSpan(spans, from, to) {
    return mergeSimpleSpans(
      spans.map((span) => ({
        from: Math.max(from, span.from),
        to: Math.min(to, span.to)
      }))
    );
  }

  function timelineMissingSpans(view, coverage) {
    const missing = [];
    let cursor = view.from;
    for (const span of coverage) {
      if (span.from > cursor) missing.push({ from: cursor, to: span.from });
      cursor = Math.max(cursor, span.to);
    }
    if (cursor < view.to) missing.push({ from: cursor, to: view.to });
    return missing.filter((span) => span.to > span.from);
  }

  function clipVisibleRangesToSpan(ranges, from, to) {
    return mergeSimpleSpans(
      ranges.map((range) => ({
        from: Math.max(from, range.start),
        to: Math.min(to, range.end)
      }))
    ).map((range) => ({ start: range.from, end: range.to }));
  }

  function appendGaps(visibleRanges, span, from = state.viewStart, to = state.viewEnd) {
    if (visibleRanges.length === 0) {
      appendGap(from, to, span);
      return;
    }

    let cursor = from;
    for (const range of visibleRanges) {
      if (range.start > cursor) appendGap(cursor, range.start, span);
      cursor = Math.max(cursor, range.end);
    }
    if (cursor < to) appendGap(cursor, to, span);
  }

  function appendUnknown(start, end, span) {
    appendBar("unknown-bar", start, end, span, "; информация об архиве ещё загружается");
  }

  function appendOutsideTimeline(start, end, span) {
    appendBar("outside-timeline-bar", start, end, span, "; вне доступного timeline потока");
  }

  function appendGap(start, end, span) {
    const now = nowUnix();
    const reasonText = archiveGapReasonText();
    const reasonTitle = reasonText ? `; ${reasonText}` : "";
    if (end <= now) {
      appendBar("gap-bar", start, end, span, reasonTitle);
      return;
    }

    if (start >= now) {
      appendBar("future-bar", start, end, span);
      return;
    }

    appendBar("gap-bar", start, now, span, reasonTitle);
    appendBar("future-bar", now, end, span);
  }

  function renderTicks(span) {
    const width = Math.max(els.timeline.clientWidth, 1);
    const interval = tickInterval(span, width);
    renderMinorTicks(span, interval);

    const firstTick = Math.ceil(state.viewStart / interval) * interval;
    const maxTicks = Math.ceil(width / Math.max(TICK_MIN_SPACING_PX * 0.5, 1)) + 4;
    let rendered = 0;

    for (let unix = firstTick; unix <= state.viewEnd && rendered < maxTicks; unix += interval) {
      const ratio = (unix - state.viewStart) / span;
      if (ratio < -0.02 || ratio > 1.02) continue;
      const tick = document.createElement("span");
      tick.className = "timeline-tick";
      tick.style.left = `${ratio * 100}%`;
      tick.textContent = formatTick(unix, span, interval);
      els.ticks.appendChild(tick);
      rendered += 1;
    }
  }

  function renderMinorTicks(span, interval) {
    const minorInterval = interval / 5;
    if (!Number.isFinite(minorInterval) || minorInterval <= 0) return;

    const firstMinor = Math.ceil(state.viewStart / minorInterval) * minorInterval;
    const maxMinorTicks = Math.ceil(els.timeline.clientWidth / 14) + 10;
    let rendered = 0;

    for (let unix = firstMinor; unix <= state.viewEnd && rendered < maxMinorTicks; unix += minorInterval) {
      const majorRatio = unix / interval;
      if (Math.abs(majorRatio - Math.round(majorRatio)) < 0.001) continue;

      const ratio = (unix - state.viewStart) / span;
      if (ratio < -0.02 || ratio > 1.02) continue;
      const tick = document.createElement("span");
      tick.className = "timeline-minor-tick";
      tick.style.left = `${ratio * 100}%`;
      els.ticks.appendChild(tick);
      rendered += 1;
    }
  }

  function tickInterval(span, width) {
    const secondsPerPixel = span / Math.max(width, 1);
    const minInterval = secondsPerPixel * TICK_MIN_SPACING_PX;
    return TICK_INTERVALS.find((interval) => interval >= minInterval) || TICK_INTERVALS[TICK_INTERVALS.length - 1];
  }

  function renderMarkers() {
    els.liveMarker.classList.remove("is-visible");
    updateSelectionToggle();
    if (timelapsePlaybackActive()) {
      hideExportSelectionVisuals();
      renderTimelapseMarkers();
      renderTimelapseLabels();
      return;
    }
    positionMarker(els.playhead, state.playheadUnix, false);
    renderExportSelection();
  }

  function renderTimelapseMarkers() {
    const span = state.viewEnd - state.viewStart;
    const archiveUnix = timelapseDisplayArchiveTime();

    if (
      !Number.isFinite(span) ||
      span <= 0 ||
      !Number.isFinite(archiveUnix) ||
      archiveUnix < state.viewStart ||
      archiveUnix > state.viewEnd
    ) {
      els.playhead.classList.remove("is-visible");
      return;
    }

    const clamped = Math.min(Math.max(archiveUnix, state.viewStart), state.viewEnd);
    els.playhead.style.left = `${((clamped - state.viewStart) / span) * 100}%`;
    els.playhead.classList.add("is-visible");
    els.playhead.title = formatTimelapseArchiveTooltip(clamped);
  }

  function renderTimelapseLabels() {
    setTimelineHeadVisible(true);
    const duration = timelapseMediaDuration();
    const archiveUnix = timelapseDisplayArchiveTime();
    const mediaTime = Number.isFinite(archiveUnix)
      ? timelapseMediaTimeForArchive(archiveUnix)
      : currentMediaTimeForPlayback();
    const clampedMediaTime = Math.min(Math.max(mediaTime, 0), duration || 0);
    els.rangeLabel.textContent = `Timelapse ${formatMediaClock(clampedMediaTime)} / ${formatMediaClock(duration)}`;

    els.exportLabel.textContent = Number.isFinite(archiveUnix)
      ? `Кадр: ${formatDateTime(archiveUnix)}`
      : "-";
  }

  function timelapseDisplayArchiveTime() {
    const dragUnix = Number(state.playheadDrag?.unix);
    if (Number.isFinite(dragUnix)) return dragUnix;

    const playbackUnix = currentPlaybackUnix();
    if (Number.isFinite(playbackUnix)) return playbackUnix;

    return Number.isFinite(state.playheadUnix) ? state.playheadUnix : null;
  }

  function ensureExportSelection(options = {}) {
    if (state.ranges.length === 0) {
      state.exportStart = null;
      state.exportEnd = null;
      return;
    }

    const min = state.ranges[0].from;
    const max = Math.floor(lastRangeEnd());
    const current = normalizeExportBounds(state.exportStart, state.exportEnd);
    if (current && current.end > min && current.start < max) {
      const start = Math.max(min, Math.min(current.start, max - 1));
      const end = Math.min(max, Math.max(current.end, start + 1));
      const bounds = normalizeExportBounds(start, end);
      if (bounds && (!options.preferVisible || exportSelectionVisible(bounds))) {
        state.exportStart = bounds.start;
        state.exportEnd = bounds.end;
        return;
      }
    }

    const visibleBounds = options.preferVisible ? visibleExportSelectionBounds() : null;
    if (visibleBounds) {
      state.exportStart = visibleBounds.start;
      state.exportEnd = visibleBounds.end;
      return;
    }

    const last = state.ranges[state.ranges.length - 1];
    const end = Math.floor(last.from + last.duration);
    state.exportEnd = end;
    state.exportStart = Math.max(last.from, end - Math.min(900, last.duration));
  }

  function renderExportSelection() {
    if (!state.exportSelectionEnabled) {
      hideExportSelection();
      return;
    }
    setTimelineHeadVisible(true);

    const bounds = currentExportBounds();
    if (!bounds || !state.viewStart || !state.viewEnd) {
      hideExportSelectionVisuals();
      els.exportLabel.textContent = "Выбор отрезка недоступен";
      return;
    }

    const visibleStart = Math.max(bounds.start, state.viewStart);
    const visibleEnd = Math.min(bounds.end, state.viewEnd);
    if (visibleEnd > visibleStart) {
      const span = state.viewEnd - state.viewStart;
      els.timelineSelection.style.left = `${((visibleStart - state.viewStart) / span) * 100}%`;
      els.timelineSelection.style.width = `${Math.max(((visibleEnd - visibleStart) / span) * 100, 0.2)}%`;
      els.timelineSelection.classList.add("is-visible");
      renderSelectionDuration(bounds, visibleStart, visibleEnd, span);
    } else {
      els.timelineSelection.classList.remove("is-visible");
      hideSelectionDuration();
    }

    positionSelectionHandle(els.selectionStart, bounds.start);
    positionSelectionHandle(els.selectionEnd, bounds.end);
    els.selectionStart.title = `Начало MP4: ${formatDateTime(bounds.start)}`;
    els.selectionEnd.title = `Конец MP4: ${formatDateTime(bounds.end)}`;
    els.selectionStartLabel.textContent = formatHandleTime(bounds.start);
    els.selectionEndLabel.textContent = formatHandleTime(bounds.end);
    els.exportLabel.textContent =
      `MP4 ${formatShortDateTime(bounds.start)} - ${formatShortDateTime(bounds.end)} (${formatDuration(bounds.duration)})`;
  }

  function hideExportSelection() {
    setTimelineHeadVisible(false);
    hideExportSelectionVisuals();
    els.exportLabel.textContent = "-";
  }

  function hideExportSelectionVisuals() {
    els.timelineSelection.classList.remove("is-visible");
    hideSelectionDuration();
    els.selectionStart.classList.remove("is-visible");
    els.selectionEnd.classList.remove("is-visible");
  }

  function setTimelineHeadVisible(visible) {
    if (!els.timelineHead) return;
    els.timelineHead.hidden = !visible;
    els.timelineHead.setAttribute("aria-hidden", visible ? "false" : "true");
  }

  function renderSelectionDuration(bounds, visibleStart, visibleEnd, span) {
    if (!els.selectionDuration) return;
    const fullyVisible = bounds.start >= state.viewStart && bounds.end <= state.viewEnd;
    const widthPx = els.timeline.clientWidth * ((visibleEnd - visibleStart) / span);
    const label = formatDuration(bounds.duration);
    const minWidth = Math.max(74, label.length * 7 + 18);

    if (fullyVisible && widthPx >= minWidth) {
      els.selectionDuration.textContent = label;
      els.selectionDuration.classList.add("is-visible");
      return;
    }

    hideSelectionDuration();
  }

  function hideSelectionDuration() {
    if (!els.selectionDuration) return;
    els.selectionDuration.textContent = "";
    els.selectionDuration.classList.remove("is-visible");
  }

  function positionSelectionHandle(handle, unix) {
    if (!unix || unix < state.viewStart || unix > state.viewEnd) {
      handle.classList.remove("is-visible");
      return;
    }

    const ratio = (unix - state.viewStart) / (state.viewEnd - state.viewStart);
    handle.style.left = `${ratio * 100}%`;
    handle.classList.add("is-visible");
  }

  function validExportSelection() {
    return currentExportBounds() != null;
  }

  function currentExportBounds() {
    if (!state.exportSelectionEnabled) return null;
    if (state.exportStart == null || state.exportEnd == null) return null;
    return normalizeExportBounds(state.exportStart, state.exportEnd);
  }

  function exportSelectionVisible(bounds) {
    if (!bounds || !state.viewStart || !state.viewEnd) return false;
    return bounds.start >= state.viewStart && bounds.end <= state.viewEnd;
  }

  function visibleExportSelectionBounds() {
    if (!state.viewStart || !state.viewEnd) return null;

    const visibleRanges = state.ranges
      .map((range) => ({
        start: Math.max(range.from, state.viewStart),
        end: Math.min(range.from + range.duration, state.viewEnd)
      }))
      .filter((range) => range.end - range.start >= 1);

    if (visibleRanges.length === 0) return null;

    const playhead = Number(state.playheadUnix);
    const range =
      visibleRanges.find((candidate) => Number.isFinite(playhead) && playhead >= candidate.start && playhead <= candidate.end) ||
      visibleRanges[visibleRanges.length - 1];
    const anchor = Number.isFinite(playhead) && playhead >= range.start && playhead <= range.end ? playhead : range.end;
    const end = Math.max(range.start + 1, Math.min(range.end, Math.floor(anchor)));
    const duration = Math.min(900, Math.max(1, Math.floor(range.end - range.start)));
    const start = Math.max(range.start, end - duration);
    return normalizeExportBounds(start, end);
  }

  function normalizeExportBounds(start, end) {
    const safeStart = Math.round(Number(start));
    const safeEnd = Math.round(Number(end));
    if (!Number.isFinite(safeStart) || !Number.isFinite(safeEnd) || safeEnd <= safeStart) return null;
    return {
      start: safeStart,
      end: safeEnd,
      duration: safeEnd - safeStart
    };
  }

  function positionMarker(marker, unix, isLive) {
    if (!unix || !state.viewStart || !state.viewEnd || unix < state.viewStart || unix > state.viewEnd) {
      marker.classList.remove("is-visible");
      return;
    }

    const ratio = (unix - state.viewStart) / (state.viewEnd - state.viewStart);
    marker.style.left = `${ratio * 100}%`;
    marker.classList.add("is-visible");
    if (isLive) marker.title = "live";
    else if (timelapsePlaybackActive()) marker.title = formatMediaClock(timelapseMediaTimeForArchive(unix));
  }

  function updateZoomButtons() {
    els.zoom.querySelectorAll("[data-window]").forEach((button) => {
      button.classList.toggle("is-active", button.dataset.window === String(state.timelineWindow));
    });
  }

  function setTimelineWindow(value) {
    if (timelapsePlaybackActive()) return;
    state.timelineWindow = value === "all" ? "all" : String(Number(value));
    if (!state.allStart || !state.allEnd) return;
    state.allEnd =
      state.mode === "live"
        ? timelineFutureMaxEnd(liveTimelineSpan(state.playheadUnix || nowUnix()))
        : timelineArchiveAllEnd();
    if (state.mode === "live") {
      state.liveFollow = true;
      syncLiveTimelineBounds(state.playheadUnix || nowUnix(), true);
    } else if (state.timelineWindow === "all") {
      if (!setFullArchiveTimelineView()) {
        state.viewStart = state.allStart;
        state.viewEnd = state.allEnd;
      }
    } else {
      setFixedViewAround(state.playheadUnix || lastRangeEnd());
    }
    renderTimeline();
  }

  function zoomTimeline(direction) {
    if (timelapsePlaybackActive()) return;
    if (!state.dvrEnabled || !state.viewStart || !state.viewEnd || !state.allStart || !state.allEnd) return;
    const span = state.viewEnd - state.viewStart;
    const nextSpan = span * (direction === "in" ? 0.5 : 2);

    if (state.mode === "live" && state.liveFollow) {
      setLiveTimelineSpan(nextSpan);
      centerLiveTimeline(nowUnix());
    } else {
      const anchor = timelineZoomAnchor();
      state.liveFollow = false;
      setTimelineViewAnchored(anchor.unix, nextSpan, anchor.ratio);
    }

    renderTimeline();
  }

  function timelineZoomAnchor() {
    const span = state.viewEnd - state.viewStart;
    const playhead = state.playheadUnix;
    if (Number.isFinite(playhead) && playhead >= state.viewStart && playhead <= state.viewEnd) {
      return {
        unix: playhead,
        ratio: (playhead - state.viewStart) / span
      };
    }

    return {
      unix: state.viewStart + span * 0.5,
      ratio: 0.5
    };
  }

  function setFixedViewAround(center) {
    const windowSize = Number(state.timelineWindow);
    if (!Number.isFinite(windowSize) || windowSize <= 0) return;
    setTimelineView(Math.round(center - windowSize / 2), windowSize);
  }

  function setTimelineView(start, span) {
    if (!state.allStart || !state.allEnd) return;
    state.allEnd = timelineFutureMaxEnd(span);
    const maxSpan = Math.max(1, Math.round(state.allEnd - state.allStart));
    const safeSpan = Math.max(1, Math.min(Math.round(span), maxSpan));
    let viewStart = Math.round(start);
    let viewEnd = viewStart + safeSpan;

    if (viewStart < state.allStart) {
      viewStart = state.allStart;
      viewEnd = viewStart + safeSpan;
    }

    if (viewEnd > state.allEnd) {
      viewEnd = state.allEnd;
      viewStart = Math.max(state.allStart, viewEnd - safeSpan);
    }

    state.viewStart = viewStart;
    state.viewEnd = Math.max(viewEnd, viewStart + 1);
  }

  function setTimelineViewAnchored(anchorUnix, span, anchorRatio) {
    const safeRatio = Math.min(Math.max(anchorRatio, 0), 1);
    state.allEnd = timelineFutureMaxEnd(span);
    const maxSpan = Math.max(1, Math.round(state.allEnd - state.allStart));
    const minSpan = Math.min(maxSpan, TIMELINE_MIN_WINDOW_SECONDS);
    const safeSpan = Math.max(minSpan, Math.min(Math.round(span), maxSpan));

    if (safeSpan >= maxSpan) {
      if (!setFullArchiveTimelineView()) {
        state.timelineWindow = "all";
        state.viewStart = state.allStart;
        state.viewEnd = state.allEnd;
      }
      return;
    }

    state.timelineWindow = String(safeSpan);
    setTimelineView(Math.round(anchorUnix - safeSpan * safeRatio), safeSpan);
  }

  function togglePlaybackModeMenu() {
    if (!els.playbackModeMenu) return;
    if (els.playbackModeMenu.hidden) {
      renderPlaybackModeMenu();
      els.playbackModeMenu.hidden = false;
      els.status?.setAttribute("aria-expanded", "true");
    } else {
      closePlaybackModeMenu();
    }
  }

  function closePlaybackModeMenu() {
    if (!els.playbackModeMenu || els.playbackModeMenu.hidden) return;
    els.playbackModeMenu.hidden = true;
    els.status?.setAttribute("aria-expanded", "false");
  }

  function renderPlaybackModeMenu() {
    if (!els.playbackModeMenu) return;
    const options = [];
    if (state.dvrEnabled) options.push({ mode: "archive", label: "Archive" });
    if (state.dvrEnabled && timelapseAvailable()) options.push({ mode: "timelapse", label: "Timelapse" });
    options.push({ mode: "live-hls", label: "Live HLS" });
    if (webRtcLiveAvailable()) options.push({ mode: "live-webrtc", label: "Live WebRTC" });

    const activeMode = currentPlaybackMode();
    const items = options.map((option) => {
      const button = document.createElement("button");
      button.type = "button";
      button.setAttribute("role", "menuitem");
      button.dataset.playbackMode = option.mode;
      button.className = "playback-mode-option";
      if (option.mode === activeMode) button.classList.add("is-active");
      button.textContent = option.label;
      return button;
    });

    if (state.settingsUrl) {
      const link = document.createElement("a");
      link.href = state.settingsUrl;
      link.target = "_top";
      link.rel = "noopener";
      link.setAttribute("role", "menuitem");
      link.dataset.externalUrl = "settings";
      link.className = "playback-mode-option playback-mode-link";
      link.textContent = state.settingsLabel;
      items.push(link);
    }

    els.playbackModeMenu.replaceChildren(...items);
  }

  function currentPlaybackMode() {
    if (state.mode === "archive" && state.archivePlaybackMode === "timelapse") return "timelapse";
    if (state.mode === "archive") return "archive";
    if (state.mode === "live" && state.livePlaybackMode === "webrtc") return "live-webrtc";
    return "live-hls";
  }

  async function selectPlaybackMode(mode) {
    closePlaybackModeMenu();
    if (mode === "archive") {
      if (!state.dvrEnabled) return;
      if (state.ranges.length === 0) await loadRanges();
      const target = archiveMenuTarget();
      if (!target) throw new Error("Нет записи на выбранное время");
      if (state.mode === "archive" && state.archivePlaybackMode === "all") return;
      state.archivePlaybackMode = "all";
      restoreArchiveTimelineView();
      resetMotionArchiveMap();
      resetMotionPlaybackWindows();
      return playArchiveAt(target, { plainArchive: true, skipMotionAlign: true });
    }
    if (mode === "timelapse") {
      if (!state.dvrEnabled || !timelapseAvailable()) return;
      enterTimelapsePlaybackMode();
      resetMotionArchiveMap();
      resetMotionPlaybackWindows();
      return playTimelapseArchiveAt(null, { startAtBeginning: true });
    }
    if (mode === "live-webrtc") return playLive("webrtc");
    return playLive("hls");
  }

  function archiveMenuTarget() {
    if (!state.dvrEnabled) return null;
    const current = currentPlaybackUnix();
    const fromCurrent = Number.isFinite(current) ? availableArchiveTime(current - 5) : null;
    if (fromCurrent) return fromCurrent;
    const last = lastRangeEnd();
    return Number.isFinite(last) ? availableArchiveTime(last - 5) : null;
  }

  function timelapseInitialArchiveTarget() {
    if (!state.dvrEnabled) return null;
    const current = currentPlaybackUnix();
    if (Number.isFinite(current)) return current;
    const last = lastRangeEnd();
    if (Number.isFinite(last)) return last - 5;
    const first = state.ranges.find((range) => Number.isFinite(range.from) && Number(range.duration) > 0);
    if (first) return availableArchiveTime(first.from) || first.from;
    return nowUnix();
  }

  function defaultLivePlaybackMode() {
    return webRtcLiveAvailable() ? "webrtc" : "hls";
  }

  function livePlaybackActive() {
    return Boolean(state.hlsContext?.live || state.webrtcContext?.live);
  }

  async function playLive(preferredMode = defaultLivePlaybackMode()) {
    state.mode = "live";
    state.archiveStart = null;
    state.archiveEnd = null;
    state.archiveSliding = false;
    state.archiveMediaMap = [];
    resetMotionPlaybackWindows();
    resetMotionArchiveMap();
    state.liveFollow = true;
    state.playheadUnix = nowUnix();
    syncLiveTimelineBounds(state.playheadUnix, true);
    renderTimeline();
    els.liveButton.classList.add("is-live");
    updateArchivePlaybackToggle();
    els.speedSelect.value = "1";
    els.video.playbackRate = 1;
    updateJumpInput();
    if (preferredMode === "webrtc" && webRtcLiveAvailable()) {
      try {
        await playWebRtcLive();
        return;
      } catch (error) {
        state.webrtcRuntimeUnavailable = true;
        renderPlaybackModeMenu();
        setStatus(error.message || "WebRTC unavailable", "error");
      }
    }
    await playLiveHls();
  }

  async function activateLive() {
    if (state.mode !== "live" || !livePlaybackActive()) return playLive();

    state.archiveStart = null;
    state.archiveEnd = null;
    state.archiveSliding = false;
    state.archiveMediaMap = [];
    resetMotionPlaybackWindows();
    resetMotionArchiveMap();
    state.liveFollow = true;
    state.playheadUnix = nowUnix();
    syncLiveTimelineBounds(state.playheadUnix, true);
    renderTimeline();
    updateClock();
    updateJumpInput();
    els.liveButton.classList.add("is-live");
    updateArchivePlaybackToggle();
    els.speedSelect.value = "1";
    els.video.playbackRate = 1;
    if (els.video.paused) await maybePlay();
  }

  async function playArchiveAt(unix, options = {}) {
    if (!state.dvrEnabled) throw new Error("DVR disabled");
    if (state.archivePlaybackMode === "motion" && !options.plainArchive) {
      return playMotionArchiveAt(unix, options);
    }
    if (state.archivePlaybackMode === "timelapse" && !options.plainArchive) {
      return playTimelapseArchiveAt(unix, options);
    }

    const requested = Number(unix);
    previewArchiveSeek(Number.isFinite(requested) ? requested : availableArchiveTime(unix));

    const exact = await ensureArchiveRangesForUnix(requested);
    const exactRanges = Array.isArray(exact?.ranges) ? exact.ranges : null;

    const start = exactRanges
      ? availableExactArchiveTime(requested, exactRanges)
      : availableArchiveTime(requested);
    if (!start) throw new Error("Нет записи на выбранное время");

    const range = findRange(start, exactRanges);
    const rangeEnd = archivePlaybackSearchEnd(range);
    const archiveSliding = archiveSlidingPlaylistEnabled();
    const end = Math.min(rangeEnd, start + state.requestedDuration);
    if (end <= start) throw new Error("Нет записи на выбранное время");

    previewArchiveSeek(start);

    state.mode = "archive";
    state.archiveStart = start;
    state.archiveEnd = archiveSliding ? rangeEnd : end;
    state.archiveSliding = archiveSliding;
    state.archiveMediaMap = [];
    state.livePlaybackMode = "hls";
    resetMotionArchiveMap();
    if (state.archivePlaybackMode === "motion" && !options.skipMotionAlign) resetMotionPlaybackWindows();
    state.liveFollow = false;
    state.playheadUnix = start;
    els.liveButton.classList.remove("is-live");
    updateArchivePlaybackToggle();
    updateJumpInput();
    updateTimelineBounds();
    ensurePlayheadVisible(start);

    const startIso = new Date(start * 1000).toISOString();
    const playlistEnd = archiveSliding ? Math.min(rangeEnd, start + ARCHIVE_SLIDING_WINDOW_SECONDS) : end;
    const endIso = new Date(playlistEnd * 1000).toISOString();
    const params = new URLSearchParams({
      start: startIso,
      end: endIso
    });
    if (archiveSliding) {
      params.set("sliding", "1");
      params.set("window", String(ARCHIVE_SLIDING_WINDOW_SECONDS));
      params.set("rate", String(selectedPlaybackRate()));
      params.set("clientStartedMs", String(Date.now()));
      params.set("maxEnd", new Date(rangeEnd * 1000).toISOString());
    }
    const path = `/${encodeURIComponent(state.cameraName)}/dvr.m3u8?${params.toString()}`;
    let alignedStart = false;
    const alignArchiveTimeline = (details) => {
      if (!syncArchiveTimelineFromHlsDetails(details) || alignedStart) return;
      const seekTarget = archiveTimelineArchiveTime(start);
      const mediaTime = archiveMediaTimeForArchive(seekTarget);
      if (!Number.isFinite(mediaTime)) return;

      alignedStart = true;
      setVideoMediaTime(mediaTime);
      state.playheadUnix = seekTarget;
      updateClock();
      renderMarkers();
    };

    await playHls(withPlaybackToken(path), "Archive", {
      live: false,
      archiveSliding,
      onLevelLoaded: alignArchiveTimeline,
      archiveRecoveries: options.archiveRecoveries,
      mediaErrorRecoveries: options.mediaErrorRecoveries,
      networkErrorRecoveries: options.networkErrorRecoveries,
      stallRecoveries: options.stallRecoveries
    });
  }

  async function playTimelapseArchiveAt(unix, options = {}) {
    if (!state.dvrEnabled) throw new Error("DVR disabled");
    if (!timelapseAvailable()) throw new Error("Timelapse disabled");

    if (Number.isFinite(unix)) previewArchiveSeek(unix);

    const url = withPlaybackToken(timelapsePlaylistUrl());
    const timeline = await fetchTimelapseTimeline(url);
    if (!timeline) {
      setStatus("Timelapse pending", "");
      updatePlayButton();
      return;
    }

    state.timelapseMediaMap = timeline.segments;
    const bounds = timeline.bounds;
    const requested = options.startAtBeginning ? bounds.start : Number.isFinite(unix) ? unix : bounds.end;
    const snapped = timelapseArchiveTimeForTimelineValue(requested);
    const target = Number.isFinite(snapped)
      ? snapped
      : Math.min(Math.max(requested, bounds.start), bounds.end);

    await playTimelapseArchiveWindow(bounds.start, bounds.end, target, {
      ...options,
      timelapseTimeline: timeline,
      timelapseUrl: url
    });
  }

  async function playTimelapseArchiveWindow(start, end, target, options = {}) {
    const playhead = Math.min(Math.max(target, start), end);

    previewArchiveSeek(playhead);

    els.speedSelect.value = "1";
    els.video.defaultPlaybackRate = 1;
    els.video.playbackRate = 1;

    state.mode = "archive";
    state.archiveStart = start;
    state.archiveEnd = end;
    state.allStart = start;
    state.allEnd = end;
    state.archiveSliding = false;
    state.archiveMediaMap = [];
    state.livePlaybackMode = "hls";
    state.archivePlaybackMode = "timelapse";
    state.timelapseMediaMap = [];
    resetMotionArchiveMap();
    resetMotionPlaybackWindows();
    state.liveFollow = false;
    state.playheadUnix = playhead;
    els.liveButton.classList.remove("is-live");
    updateArchivePlaybackToggle();
    updateJumpInput();
    stopWebRtc();
    stopHls();
    setTimelapseTimelineView(start, end);
    renderTimeline();

    let alignedStart = false;
    const alignTimelapseTimeline = (details) => {
      if (!syncTimelapseTimelineFromHlsDetails(details) || alignedStart) return;
      if (playhead < state.archiveStart || playhead > state.archiveEnd) return;
      const seekTarget = timelapseTimelineArchiveTime(playhead);
      if (!Number.isFinite(seekTarget)) return;

      alignedStart = true;
      setVideoMediaTime(timelapseMediaTimeForArchive(seekTarget));
      state.playheadUnix = seekTarget;
      updateClock();
      renderMarkers();
    };

    const url = options.timelapseUrl || withPlaybackToken(timelapsePlaylistUrl());
    const providedTimeline = options.timelapseTimeline;
    let timelineLoaded = false;
    if (providedTimeline) {
      state.timelapseMediaMap = providedTimeline.segments;
      timelineLoaded = applyTimelapseTimelineBounds(providedTimeline.bounds);
    } else {
      timelineLoaded = await preloadTimelapseTimeline(url);
    }
    if (!timelineLoaded) {
      setStatus("Timelapse pending", "");
      updatePlayButton();
      return;
    }
    let startPosition = 0;
    const seekTarget = timelapseTimelineArchiveTime(playhead);
    if (Number.isFinite(seekTarget)) {
      state.playheadUnix = seekTarget;
      startPosition = timelapseMediaTimeForArchive(seekTarget);
      updateClock();
      renderMarkers();
    }

    await playHls(url, "Timelapse", {
      live: false,
      startPosition,
      onLevelLoaded: alignTimelapseTimeline,
      archiveRecoveries: options.archiveRecoveries,
      mediaErrorRecoveries: options.mediaErrorRecoveries,
      networkErrorRecoveries: options.networkErrorRecoveries,
      stallRecoveries: options.stallRecoveries
    });
  }

  function previewArchiveSeek(unix) {
    if (!Number.isFinite(unix)) return;

    const stopLiveWebRtc = Boolean(state.webrtcContext?.live);
    state.mode = "archive";
    state.archiveStart = null;
    state.archiveEnd = null;
    state.archiveSliding = false;
    state.archiveMediaMap = [];
    state.liveFollow = false;
    state.playheadUnix = unix;
    els.liveButton.classList.remove("is-live");
    updateArchivePlaybackToggle();
    updateClock();
    updateJumpInput();
    ensurePlayheadVisible(unix);
    renderMarkers();
    setStatus("loading", "");

    if (stopLiveWebRtc) stopWebRtc();
  }

  async function playMotionArchiveAt(unix, options = {}) {
    if (!state.dvrEnabled) throw new Error("DVR disabled");
    const requested = Number(unix);
    previewArchiveSeek(Number.isFinite(requested) ? requested : availableArchiveTime(unix));

    const exact = await ensureArchiveRangesForUnix(requested);
    const exactRanges = Array.isArray(exact?.ranges) ? exact.ranges : null;

    const start = exactRanges
      ? availableExactArchiveTime(requested, exactRanges)
      : availableArchiveTime(requested);
    if (!start) throw new Error("Нет записи на выбранное время");

    const range = findRange(start, exactRanges);
    const rangeEnd = motionArchiveSearchEnd(range);
    const archiveSliding = archiveSlidingPlaylistEnabled();
    const playlistEnd = rangeEnd;
    if (playlistEnd <= start) throw new Error("Нет записи на выбранное время");

    const slidingStartedMs = Date.now();
    const motionWindow = motionArchiveMediaWindowSeconds(archiveSliding);
    const payloadUrl = motionArchiveMapUrl(start, playlistEnd, archiveSliding, rangeEnd, slidingStartedMs, motionWindow);
    const payload = await fetchMotionArchivePayload(payloadUrl);
    const target = motionArchiveSeekTarget(payload.segments, unix);
    if (!target) throw new Error("Нет событий движения");
    const archiveEnd = motionArchivePayloadEnd(payload, start, playlistEnd);

    previewArchiveSeek(target.archiveUnix);

    state.mode = "archive";
    state.archiveStart = start;
    state.archiveEnd = archiveEnd;
    state.archiveSliding = archiveSliding;
    state.livePlaybackMode = "hls";
    state.liveFollow = false;
    state.playheadUnix = target.archiveUnix;
    state.motionArchiveMap = payload.segments;
    state.motionArchiveWindows = payload.windows;
    state.motionArchiveRangeEnd = rangeEnd;
    state.motionArchiveMapKey = `${start}:${rangeEnd}:${motionWindow}:${archiveSliding ? "sliding" : "vod"}`;
    state.motionArchiveMapUrl = payloadUrl;
    startMotionArchiveMapRefresh();
    resetMotionPlaybackWindows({ keepPlaybackPosition: true });
    els.liveButton.classList.remove("is-live");
    updateArchivePlaybackToggle();
    updateJumpInput();
    ensurePlayheadVisible(target.archiveUnix);

    const params = motionArchivePlaylistParams(start, playlistEnd, archiveSliding, rangeEnd, slidingStartedMs, motionWindow);
    params.set("media", "1");
    const path = `/${encodeURIComponent(state.cameraName)}/motion_dvr.m3u8?${params.toString()}`;
    const hlsUrl = withPlaybackToken(path);
    const motionArchivePrefetcher = createMotionArchivePrefetcher(payload.segments, hlsUrl, target.mediaTime);
    await playHls(hlsUrl, "Archive", {
      live: false,
      startPosition: target.mediaTime,
      archiveSliding,
      motionArchivePrefetcher,
      archiveRecoveries: options.archiveRecoveries,
      mediaErrorRecoveries: options.mediaErrorRecoveries,
      networkErrorRecoveries: options.networkErrorRecoveries,
      stallRecoveries: options.stallRecoveries
    });
  }

  function motionArchiveSearchEnd(range) {
    const rangeEnd = range.from + range.duration;
    const recordingEnd = Number(state.recordingEnd);
    return Number.isFinite(recordingEnd) && recordingEnd > rangeEnd ? recordingEnd : rangeEnd;
  }

  function archivePlaybackSearchEnd(range) {
    const rangeEnd = range.from + range.duration;
    const recordingEnd = Number(state.recordingEnd);
    return Number.isFinite(recordingEnd) && recordingEnd > rangeEnd ? recordingEnd : rangeEnd;
  }

  function motionArchiveMediaWindowSeconds(archiveSliding) {
    if (archiveSliding) return ARCHIVE_SLIDING_WINDOW_SECONDS;
    const requestedWindow = Number.isFinite(state.requestedDuration)
      ? state.requestedDuration
      : ARCHIVE_PLAY_WINDOW_SECONDS;
    return Math.max(60, requestedWindow);
  }

  function motionArchivePlaylistParams(start, end, archiveSliding, rangeEnd, startedMs = Date.now(), motionWindow = null) {
    const params = new URLSearchParams({
      start: new Date(start * 1000).toISOString(),
      end: new Date(end * 1000).toISOString()
    });
    if (Number.isFinite(motionWindow) && motionWindow > 0) {
      params.set("motionWindow", String(Math.round(motionWindow)));
      params.set("maxEnd", new Date(rangeEnd * 1000).toISOString());
    }
    if (archiveSliding) {
      params.set("sliding", "1");
      params.set("window", String(ARCHIVE_SLIDING_WINDOW_SECONDS));
      params.set("rate", String(selectedPlaybackRate()));
      params.set("clientStartedMs", String(startedMs));
      params.set("maxEnd", new Date(rangeEnd * 1000).toISOString());
    }
    return params;
  }

  function motionArchiveMapUrl(start, end, archiveSliding, rangeEnd, startedMs, motionWindow) {
    const params = motionArchivePlaylistParams(start, end, archiveSliding, rangeEnd, startedMs, motionWindow);
    return `/${encodeURIComponent(state.cameraName)}/motion_dvr_map.json?${params.toString()}`;
  }

  async function fetchMotionArchivePayload(path) {
    const response = await fetch(withPlaybackToken(path), { headers: { accept: "application/json" } });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const data = await response.json();
    return normalizeMotionArchivePayload(data);
  }

  function normalizeMotionArchivePayload(data) {
    const segments = Array.isArray(data?.segments) ? data.segments : [];
    const windows = Array.isArray(data?.windows) ? data.windows : [];

    return {
      archiveFrom: Number(data?.archiveFrom),
      archiveTo: Number(data?.archiveTo),
      mediaDuration: Number(data?.mediaDuration) || 0,
      windows: windows
        .map((window) => ({
          from: Number(window.from),
          to: Number(window.to)
        }))
        .filter((window) => Number.isFinite(window.from) && Number.isFinite(window.to) && window.to > window.from),
      segments: segments
        .map((segment) => ({
          mediaFrom: Number(segment.mediaFrom),
          mediaTo: Number(segment.mediaTo),
          archiveFrom: Number(segment.archiveFrom),
          archiveTo: Number(segment.archiveTo),
          duration: Number(segment.duration),
          discontinuity: segment.discontinuity === true,
          uri: typeof segment.uri === "string" ? segment.uri : "",
          byterange: segment.byterange || null
        }))
        .filter(
          (segment) =>
            Number.isFinite(segment.mediaFrom) &&
            Number.isFinite(segment.mediaTo) &&
            Number.isFinite(segment.archiveFrom) &&
            Number.isFinite(segment.archiveTo) &&
            segment.mediaTo > segment.mediaFrom &&
            segment.archiveTo > segment.archiveFrom
        )
        .sort((left, right) => left.mediaFrom - right.mediaFrom || left.archiveFrom - right.archiveFrom)
    };
  }

  function motionArchivePayloadEnd(payload, start, fallbackEnd) {
    const candidates = [
      Number(payload?.archiveTo),
      payload?.segments?.length ? payload.segments[payload.segments.length - 1].archiveTo : null,
      payload?.windows?.length ? payload.windows[payload.windows.length - 1].to : null
    ].filter((value) => Number.isFinite(value) && value > start);
    if (candidates.length > 0) return Math.min(Math.max(...candidates), fallbackEnd);
    return fallbackEnd;
  }

  function motionArchivePlaybackActive() {
    return state.archivePlaybackMode === "motion" && state.mode === "archive" && state.motionArchiveMap.length > 0;
  }

  function startMotionArchiveMapRefresh() {
    stopMotionArchiveMapRefresh();
    if (!state.archiveSliding || !state.motionArchiveMapUrl) return;
    state.motionArchiveMapTimer = window.setInterval(() => {
      guarded(refreshMotionArchiveMap);
    }, RANGE_REFRESH_MS);
  }

  function stopMotionArchiveMapRefresh() {
    if (state.motionArchiveMapTimer) {
      window.clearInterval(state.motionArchiveMapTimer);
      state.motionArchiveMapTimer = null;
    }
  }

  async function refreshMotionArchiveMap() {
    if (
      state.motionArchiveMapRefreshing ||
      !state.archiveSliding ||
      !motionArchivePlaybackActive() ||
      !state.motionArchiveMapUrl
    ) {
      return;
    }

    state.motionArchiveMapRefreshing = true;
    try {
      const payload = await fetchMotionArchivePayload(state.motionArchiveMapUrl);
      if (!payload.segments.length) return;
      state.motionArchiveMap = payload.segments;
      state.motionArchiveWindows = payload.windows;
      const rangeEnd = Number.isFinite(state.motionArchiveRangeEnd)
        ? state.motionArchiveRangeEnd
        : state.archiveEnd || Number.MAX_SAFE_INTEGER;
      state.archiveEnd = Math.max(
        state.archiveEnd || 0,
        motionArchivePayloadEnd(payload, state.archiveStart, rangeEnd)
      );
      renderMarkers();
    } finally {
      state.motionArchiveMapRefreshing = false;
    }
  }

  function motionArchiveSeekTarget(segments, archiveUnix) {
    if (!Array.isArray(segments) || segments.length === 0 || !Number.isFinite(archiveUnix)) return null;

    const exact = segments.find(
      (segment) => archiveUnix >= segment.archiveFrom && archiveUnix < segment.archiveTo
    );
    if (exact) {
      // Archive event playback is segment-based. Starting in the middle of an
      // HLS fragment can make the browser show preroll/keyframe frames while UI
      // already points at the requested timestamp, so seek to the fragment edge.
      return {
        mediaTime: exact.mediaFrom,
        archiveUnix: exact.archiveFrom
      };
    }

    const next = segments.find((segment) => segment.archiveFrom > archiveUnix);
    if (next) return { mediaTime: next.mediaFrom, archiveUnix: next.archiveFrom };

    return null;
  }

  function motionArchiveTimeFromMediaTime(mediaTime) {
    const fragmentTime = motionArchiveTimeFromCurrentFragment(mediaTime);
    if (Number.isFinite(fragmentTime)) return fragmentTime;

    const mappedTime = motionArchiveTimeFromMap(mediaTime);
    if (Number.isFinite(mappedTime)) return mappedTime;
    return null;
  }

  function motionArchiveTimeFromMap(mediaTime) {
    const segments = state.motionArchiveMap;
    if (!Array.isArray(segments) || segments.length === 0 || !Number.isFinite(mediaTime)) return null;

    const segment =
      segments.find((item) => mediaTime >= item.mediaFrom && mediaTime < item.mediaTo) ||
      (mediaTime >= segments[segments.length - 1].mediaTo ? segments[segments.length - 1] : null);
    if (!segment) return null;

    const offset = Math.max(0, Math.min(mediaTime - segment.mediaFrom, segment.mediaTo - segment.mediaFrom));
    return segment.archiveFrom + offset;
  }

  function motionArchiveTimeFromCurrentFragment(mediaTime) {
    const segment = state.hlsContext?.motionArchiveSegment;
    if (!segment || !Number.isFinite(mediaTime)) return null;

    const hlsFrom = Number(segment.hlsFrom);
    const hlsTo = Number(segment.hlsTo);
    if (!Number.isFinite(hlsFrom) || !Number.isFinite(hlsTo) || hlsTo <= hlsFrom) return null;

    if (mediaTime < hlsFrom - 0.75 || mediaTime > hlsTo + 2) return null;

    const archiveDuration = Math.max(0, segment.archiveTo - segment.archiveFrom);
    const offset = Math.max(0, Math.min(mediaTime - hlsFrom, archiveDuration));
    return segment.archiveFrom + offset;
  }

  function motionArchiveLastArchiveTo() {
    if (!state.motionArchiveMap.length) return null;
    return state.motionArchiveMap[state.motionArchiveMap.length - 1].archiveTo;
  }

  function motionArchiveLastWindowTo() {
    if (!state.motionArchiveWindows.length) return null;
    return state.motionArchiveWindows[state.motionArchiveWindows.length - 1].to;
  }

  function motionArchiveContinuationStart(fallbackUnix) {
    const candidates = [
      motionArchiveLastArchiveTo(),
      motionArchiveLastWindowTo(),
      fallbackUnix
    ].filter(Number.isFinite);
    if (candidates.length === 0) return fallbackUnix + 0.1;
    return Math.floor(Math.max(...candidates)) + 1;
  }

  async function seekMotionArchivePlayback(archiveUnix) {
    const target = archiveTimeInCurrentPlaylist(archiveUnix)
      ? motionArchiveSeekTarget(state.motionArchiveMap, archiveUnix)
      : null;
    if (target) {
      setVideoMediaTime(target.mediaTime);
      state.hlsContext?.motionArchivePrefetcher?.setCurrentMediaTime(target.mediaTime);
      state.playheadUnix = target.archiveUnix;
      updateClock();
      renderMarkers();
      if (els.video.paused) await maybePlay();
      return;
    }

    await playMotionArchiveAt(archiveUnix);
  }

  async function playLiveHls() {
    state.livePlaybackMode = "hls";
    await playHls(withPlaybackToken(`/${encodeURIComponent(state.cameraName)}/live.m3u8`), "Live HLS", { live: true });
  }

  async function playWebRtcLive(options = {}) {
    if (!webRtcLiveAvailable()) throw new Error("Live WebRTC недоступен");
    hideInitialPreview();
    stopHls();
    stopWebRtc();
    clearPlaybackWatchdog();
    state.livePlaybackMode = "webrtc";
    setStatus("loading", "");

    const pc = new RTCPeerConnection();
    const media = new MediaStream();
    const context = {
      pc,
      media,
      live: true,
      label: "Live WebRTC",
      sessionUrl: null,
      candidateQueue: [],
      recoveries: Math.max(0, Number(options.recoveries) || 0),
      lastProgressAt: Date.now(),
      lastFrameObservedAt: state.videoFrameObservedAt || 0,
      stalled: false,
      recovering: false,
      closed: false
    };
    state.webrtcContext = context;
    els.video.srcObject = media;

    try {
      const videoTransceiver = pc.addTransceiver("video", { direction: "recvonly" });
      preferWebRtcVideoCodec(videoTransceiver);

      const audioCodec = selectedWebRtcAudioCodec();
      if (webRtcAudioAvailable(audioCodec)) {
        const audioTransceiver = pc.addTransceiver("audio", { direction: "recvonly" });
        preferWebRtcAudioCodec(audioTransceiver, audioCodec);
      }

      pc.ontrack = (event) => {
        if (state.webrtcContext !== context) return;
        media.addTrack(event.track);
        event.track?.addEventListener?.("ended", () => recoverWebRtcLive(context, "track-ended"));
      };

      pc.onicecandidate = (event) => {
        handleWebRtcIceCandidate(context, event.candidate);
      };
      pc.onconnectionstatechange = () => handleWebRtcConnectionState(context);
      pc.oniceconnectionstatechange = () => handleWebRtcConnectionState(context);

      const offer = await pc.createOffer();
      await pc.setLocalDescription(offer);

      const url = whepUrl();
      const response = await fetch(url, {
        method: "POST",
        headers: { "content-type": "application/sdp", accept: "application/sdp" },
        body: pc.localDescription.sdp
      });
      if (!response.ok) throw new Error(whepError(response.status));

      context.sessionUrl = resolveWhepSessionUrl(response.headers.get("location"), url);
      flushWebRtcIceCandidates(context);
      const answer = await response.text();
      await pc.setRemoteDescription({ type: "answer", sdp: answer });
      startWebRtcWatchdog(context);
      await maybePlay();
      setStatus("Live WebRTC", "live");
      renderPlaybackModeMenu();
    } catch (error) {
      if (state.webrtcContext === context) stopWebRtc();
      throw error;
    }
  }

  function whepUrl() {
    const path = `/${encodeURIComponent(state.cameraName)}/whep/`;
    return withPlaybackToken(joinWhepExternalBaseUrl(path));
  }

  function joinWhepExternalBaseUrl(path) {
    const value = state.playbackInfo?.webrtc?.externalBaseUrl;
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

    fetch(withPlaybackToken(context.sessionUrl), {
      method: "PATCH",
      headers: { "content-type": "application/trickle-ice-sdpfrag" },
      body
    }).catch(() => {});
  }

  function startWebRtcWatchdog(context) {
    clearWebRtcWatchdog();
    state.webrtcWatchdogTimer = window.setInterval(() => checkWebRtcProgress(context), WEBRTC_WATCHDOG_MS);
  }

  function clearWebRtcWatchdog() {
    if (!state.webrtcWatchdogTimer) return;
    window.clearInterval(state.webrtcWatchdogTimer);
    state.webrtcWatchdogTimer = null;
  }

  function checkWebRtcProgress(context) {
    if (state.webrtcContext !== context || context.closed) {
      clearWebRtcWatchdog();
      return;
    }

    if (els.video.paused || els.video.ended) {
      context.lastProgressAt = Date.now();
      return;
    }

    if (webRtcConnectionFailed(context)) {
      recoverWebRtcLive(context, webRtcConnectionReason(context));
      return;
    }
    if (document.hidden || typeof els.video.requestVideoFrameCallback !== "function") {
      context.lastProgressAt = Date.now();
      return;
    }

    const observedAt = Number(state.videoFrameObservedAt) || 0;
    if (observedAt > 0 && observedAt !== context.lastFrameObservedAt) {
      noteWebRtcProgress(context, observedAt);
      return;
    }

    if (Date.now() - context.lastProgressAt < WEBRTC_STALL_TIMEOUT_MS) return;
    recoverWebRtcLive(context, webRtcConnectionReason(context) || "frame-stall");
  }

  function noteWebRtcProgress(context, observedAt = Number(state.videoFrameObservedAt) || 0) {
    if (state.webrtcContext !== context || context.closed) return;

    context.lastFrameObservedAt = observedAt;
    context.lastProgressAt = Date.now();
    context.recoveries = 0;
    if (context.stalled || context.recovering) {
      context.stalled = false;
      context.recovering = false;
      restorePlaybackStatus();
    }
  }

  function handleWebRtcConnectionState(context) {
    if (state.webrtcContext !== context || context.closed) return;
    if (webRtcConnectionFailed(context)) recoverWebRtcLive(context, webRtcConnectionReason(context));
  }

  function webRtcConnectionFailed(context) {
    const states = [context.pc?.connectionState, context.pc?.iceConnectionState];
    return states.some((state) => state === "failed" || state === "closed");
  }

  function webRtcConnectionReason(context) {
    const state = context.pc?.connectionState || context.pc?.iceConnectionState || "";
    if (state === "failed" || state === "closed" || state === "disconnected") {
      return `connection-${state}`;
    }
    return "";
  }

  function recoverWebRtcLive(context, reason) {
    if (state.webrtcContext !== context || context.closed || context.recovering) return;

    const recoveries = context.recoveries + 1;
    if (recoveries > WEBRTC_MAX_RECOVERIES) {
      state.webrtcRuntimeUnavailable = true;
      stopWebRtc();
      playLive("hls").catch((error) => setStatus(error.message || String(error), "error"));
      return;
    }

    Object.assign(context, {
      recoveries,
      recovering: true,
      lastRecoveryReason: reason || "recovery",
      stalled: true,
      lastProgressAt: Date.now()
    });
    setStatus("reconnecting", "");

    const delay = Math.min(WEBRTC_RECOVERY_DELAY_MS * recoveries, 3000);
    window.setTimeout(() => {
      if (state.webrtcContext !== context || state.mode !== "live") return;
      stopWebRtc();
      playWebRtcLive({ recoveries }).catch((error) => {
        state.webrtcRuntimeUnavailable = true;
        setStatus(error.message || String(error), "error");
        renderPlaybackModeMenu();
      });
    }, delay);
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

  function selectedWebRtcVideoCodec() {
    return normalizeCodec(state.playbackInfo?.webrtc?.videoCodec);
  }

  function selectedWebRtcAudioCodec() {
    return webRtcAudioCodec(state.playbackInfo?.webrtc?.audioCodec);
  }

  function webRtcLiveAvailable() {
    if (state.webrtcRuntimeUnavailable) return false;
    if (!window.RTCPeerConnection) return false;
    const info = state.playbackInfo?.webrtc;
    if (!info || info.available !== true) return false;
    return webRtcVideoAvailable(selectedWebRtcVideoCodec());
  }

  function webRtcVideoAvailable(videoCodec) {
    if (["h264", "avc", "avc1"].includes(videoCodec)) return true;
    if (hevcCodec(videoCodec)) return browserSupportsAnyWebRtcMime("video", ["video/h265", "video/hevc"]);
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

  function preferWebRtcVideoCodec(transceiver) {
    const videoCodec = selectedWebRtcVideoCodec();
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
    if (status === 404) return "WHEP HTTP 404";
    if (status === 415) return "WebRTC codec unsupported";
    if (status === 503) return "WebRTC unavailable";
    return `WHEP HTTP ${status}`;
  }

  function normalizeCodec(value) {
    return String(value || "").trim().toLowerCase();
  }

  function createMotionArchivePrefetcher(segments, playlistUrl, startMediaTime) {
    if (!window.fetch || !Array.isArray(segments) || segments.length === 0) return null;

    const entries = motionArchivePrefetchEntries(segments, playlistUrl);
    if (entries.length === 0) return null;

    const byKey = new Map(entries.map((entry) => [entry.key, entry]));
    const records = new Map();
    const queue = [];
    const queuedKeys = new Set();
    let currentIndex = motionArchivePrefetchIndex(entries, startMediaTime);
    let active = 0;
    let cachedBytes = 0;
    let destroyed = false;

    function setCurrentMediaTime(mediaTime) {
      if (destroyed) return;
      currentIndex = motionArchivePrefetchIndex(entries, mediaTime);
      enqueueAhead();
      evictCachedRecords();
      pumpQueue();
    }

    function request(context) {
      if (destroyed) return null;

      const key = motionArchivePrefetchContextKey(context);
      const entry = key ? byKey.get(key) : null;
      if (!entry) return null;

      currentIndex = Math.max(currentIndex, entry.index);
      entry.url = context.url || entry.url;
      enqueueAhead();

      const record = ensureRecord(entry, true);
      record.lastUsedAt = Date.now();
      return record.promise.then(() => {
        record.lastUsedAt = Date.now();
        if (!record.data) throw new Error("Empty prefetched fragment");
        return { data: record.data, networkDetails: record.networkDetails };
      });
    }

    function destroy() {
      destroyed = true;
      for (const record of records.values()) {
        if (record.controller) record.controller.abort();
      }
      records.clear();
      queue.length = 0;
      queuedKeys.clear();
      cachedBytes = 0;
    }

    function enqueueAhead() {
      const from = Math.max(0, currentIndex);
      const to = Math.min(entries.length, from + MOTION_ARCHIVE_PREFETCH_AHEAD_SEGMENTS);
      for (let index = from; index < to; index += 1) {
        const entry = entries[index];
        if (records.has(entry.key) || queuedKeys.has(entry.key)) continue;
        queuedKeys.add(entry.key);
        queue.push(entry);
      }
    }

    function ensureRecord(entry, priority) {
      const existing = records.get(entry.key);
      if (existing) return existing;

      if (queuedKeys.has(entry.key)) {
        queuedKeys.delete(entry.key);
        const index = queue.findIndex((item) => item.key === entry.key);
        if (index >= 0) queue.splice(index, 1);
      }

      return startFetch(entry, priority);
    }

    function pumpQueue() {
      while (!destroyed && active < MOTION_ARCHIVE_PREFETCH_CONCURRENCY && queue.length > 0) {
        const entry = queue.shift();
        queuedKeys.delete(entry.key);
        if (!records.has(entry.key)) startFetch(entry, false);
      }
    }

    function startFetch(entry, priority) {
      const controller = new AbortController();
      const record = {
        entry,
        controller,
        data: null,
        bytes: 0,
        networkDetails: null,
        lastUsedAt: Date.now(),
        promise: null
      };
      records.set(entry.key, record);
      active += 1;

      record.promise = fetchMotionArchivePrefetchEntry(entry, controller.signal)
        .then(({ data, networkDetails }) => {
          if (destroyed) return record;
          record.data = data;
          record.bytes = data.byteLength || data.length || 0;
          record.networkDetails = networkDetails;
          cachedBytes += record.bytes;
          evictCachedRecords();
          return record;
        })
        .catch((error) => {
          if (records.get(entry.key) === record) records.delete(entry.key);
          if (!destroyed) throw error;
          return record;
        })
        .finally(() => {
          active = Math.max(0, active - 1);
          pumpQueue();
        });
      if (!priority) record.promise.catch(() => {});

      return record;
    }

    function evictCachedRecords() {
      const minIndex = Math.max(0, currentIndex - MOTION_ARCHIVE_PREFETCH_TRAILING_SEGMENTS);
      for (const record of Array.from(records.values())) {
        if (record.data && record.entry.index < minIndex) removeRecord(record);
      }

      if (cachedBytes <= MOTION_ARCHIVE_PREFETCH_MAX_BYTES) return;

      const loaded = Array.from(records.values())
        .filter((record) => record.data && record.entry.index > currentIndex + MOTION_ARCHIVE_PREFETCH_TRAILING_SEGMENTS)
        .sort((left, right) => right.entry.index - left.entry.index || left.lastUsedAt - right.lastUsedAt);

      for (const record of loaded) {
        if (cachedBytes <= MOTION_ARCHIVE_PREFETCH_MAX_BYTES) break;
        removeRecord(record);
      }
    }

    function removeRecord(record) {
      if (!records.delete(record.entry.key)) return;
      cachedBytes = Math.max(0, cachedBytes - (record.bytes || 0));
    }

    setCurrentMediaTime(startMediaTime);

    return {
      setCurrentMediaTime,
      request,
      destroy
    };
  }

  function motionArchivePrefetchEntries(segments, playlistUrl) {
    return segments
      .map((segment, index) => {
        const range = motionArchiveByteRangeBounds(segment?.byterange);
        const uri = typeof segment?.uri === "string" ? segment.uri : "";
        const urlInfo = motionArchiveSegmentUrl(uri, playlistUrl);
        if (!range || !urlInfo) return null;

        return {
          index,
          key: motionArchivePrefetchKey(urlInfo.normalizedUri, range.start, range.end),
          url: urlInfo.url,
          rangeStart: range.start,
          rangeEnd: range.end,
          mediaFrom: Number(segment.mediaFrom),
          mediaTo: Number(segment.mediaTo)
        };
      })
      .filter(Boolean);
  }

  function motionArchiveSegmentUrl(uri, playlistUrl) {
    if (!uri) return null;

    try {
      const resolved = new URL(uri, new URL(playlistUrl, window.location.href));
      return {
        url: withPlaybackToken(resolved.toString()),
        normalizedUri: normalizedMediaUri(resolved.toString())
      };
    } catch (_error) {
      return null;
    }
  }

  function motionArchiveByteRangeBounds(value) {
    if (!value) return null;

    if (typeof value === "string") {
      const match = value.trim().match(/^(\d+)(?:@(\d+))?$/);
      if (!match || match[2] == null) return null;
      const length = Number(match[1]);
      const start = Number(match[2]);
      if (!Number.isFinite(length) || !Number.isFinite(start) || length <= 0) return null;
      return { start, end: start + length };
    }

    if (Array.isArray(value) && value.length >= 2) {
      const start = Number(value[0]);
      const end = Number(value[1]);
      if (Number.isFinite(start) && Number.isFinite(end) && end > start) return { start, end };
    }

    const start = Number(value.offset ?? value.start ?? value.startOffset ?? value.byteRangeStartOffset);
    const length = Number(value.length ?? value.len ?? value.size);
    if (Number.isFinite(start) && Number.isFinite(length) && length > 0) {
      return { start, end: start + length };
    }

    const rangeStart = Number(value.byteRangeStart ?? value.byteRangeStartOffset ?? value.startOffset);
    const rangeEnd = Number(value.byteRangeEnd ?? value.byteRangeEndOffset ?? value.endOffset);
    if (Number.isFinite(rangeStart) && Number.isFinite(rangeEnd) && rangeEnd > rangeStart) {
      return { start: rangeStart, end: rangeEnd };
    }

    return null;
  }

  function motionArchivePrefetchIndex(entries, mediaTime) {
    if (!Number.isFinite(mediaTime)) return 0;
    const index = entries.findIndex((entry) => mediaTime >= entry.mediaFrom - 0.25 && mediaTime < entry.mediaTo + 0.25);
    if (index >= 0) return index;
    const next = entries.findIndex((entry) => entry.mediaFrom > mediaTime);
    return next >= 0 ? next : Math.max(0, entries.length - 1);
  }

  function motionArchivePrefetchContextKey(context) {
    const start = Number(context?.rangeStart);
    const end = Number(context?.rangeEnd);
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return "";
    return motionArchivePrefetchKey(normalizedMediaUri(context.url || ""), start, end);
  }

  function motionArchivePrefetchKey(uri, start, end) {
    return `${uri}|${start}-${end}`;
  }

  async function fetchMotionArchivePrefetchEntry(entry, signal) {
    const response = await fetch(entry.url, {
      credentials: "same-origin",
      headers: {
        Range: `bytes=${entry.rangeStart}-${entry.rangeEnd - 1}`
      },
      signal
    });

    if (response.status !== 206 && !(response.status === 200 && entry.rangeStart === 0)) {
      const error = new Error(`HTTP ${response.status}`);
      error.code = response.status;
      error.networkDetails = response;
      throw error;
    }

    if (!response.ok) {
      const error = new Error(`HTTP ${response.status}`);
      error.code = response.status;
      error.networkDetails = response;
      throw error;
    }

    const data = await response.arrayBuffer();
    const expected = entry.rangeEnd - entry.rangeStart;
    if (response.status === 206 && data.byteLength !== expected) {
      const error = new Error(`Byte range size mismatch: ${data.byteLength}/${expected}`);
      error.code = response.status;
      error.networkDetails = response;
      throw error;
    }

    return { data, networkDetails: response };
  }

  function createMotionArchivePrefetchLoader(prefetcher) {
    const DefaultLoader = window.Hls?.DefaultConfig?.loader;
    if (!prefetcher || !DefaultLoader) return null;

    return class MotionArchivePrefetchLoader {
      constructor(config) {
        this.delegate = new DefaultLoader(config);
        this.stats = this.delegate.stats || createHlsLoadStats();
        this.context = null;
        this.callbacks = null;
        this.usingPrefetch = false;
        this.aborted = false;
      }

      destroy() {
        this.aborted = true;
        if (this.delegate) this.delegate.destroy();
        this.delegate = null;
        this.context = null;
        this.callbacks = null;
      }

      abort() {
        if (this.aborted) return;
        this.aborted = true;
        this.stats.aborted = true;
        if (this.usingPrefetch) {
          this.callbacks?.onAbort?.(this.stats, this.context, null);
        } else if (this.delegate) {
          this.delegate.abort();
        }
      }

      load(context, config, callbacks) {
        this.context = context;
        this.callbacks = callbacks;
        this.aborted = false;
        const request = prefetcher.request(context);
        if (!request) {
          this.usingPrefetch = false;
          this.delegate.load(context, config, callbacks);
          return;
        }

        this.usingPrefetch = true;
        const startedAt = nowMs();
        resetHlsLoadStats(this.stats, startedAt);
        request
          .then(({ data, networkDetails }) => {
            if (this.aborted) return;
            const endedAt = nowMs();
            const length = data.byteLength || data.length || 0;
            this.stats.loading.first = Math.max(startedAt, Math.min(endedAt, this.stats.loading.first || endedAt));
            this.stats.loading.end = endedAt;
            this.stats.loaded = length;
            this.stats.total = length;
            this.stats.bwEstimate = endedAt > startedAt ? length * 8000 / (endedAt - startedAt) : 0;
            callbacks.onSuccess(
              { url: context.url, data, code: networkDetails?.status || 206 },
              this.stats,
              context,
              networkDetails || null
            );
          })
          .catch((error) => {
            if (this.aborted) return;
            callbacks.onError(
              { code: error?.code || 0, text: error?.message || String(error) },
              context,
              error?.networkDetails || null,
              this.stats
            );
          });
      }
    };
  }

  function createHlsLoadStats() {
    return {
      aborted: false,
      loaded: 0,
      retry: 0,
      total: 0,
      chunkCount: 0,
      bwEstimate: 0,
      loading: { start: 0, first: 0, end: 0 },
      parsing: { start: 0, end: 0 },
      buffering: { start: 0, first: 0, end: 0 }
    };
  }

  function resetHlsLoadStats(stats, startedAt) {
    stats.aborted = false;
    stats.loaded = 0;
    stats.retry = 0;
    stats.total = 0;
    stats.chunkCount = 0;
    stats.bwEstimate = 0;
    if (!stats.loading) stats.loading = {};
    if (!stats.parsing) stats.parsing = {};
    if (!stats.buffering) stats.buffering = {};
    stats.loading.start = startedAt;
    stats.loading.first = 0;
    stats.loading.end = 0;
    stats.parsing.start = 0;
    stats.parsing.end = 0;
    stats.buffering.start = 0;
    stats.buffering.first = 0;
    stats.buffering.end = 0;
  }

  function nowMs() {
    return window.performance?.now ? window.performance.now() : Date.now();
  }

  async function playHls(url, label, options = {}) {
    hideInitialPreview();
    stopWebRtc();
    stopHls();
    const progress = playbackProgressSample();
    const live = Boolean(options.live);
    const startPosition = Number.isFinite(Number(options.startPosition))
      ? Math.max(0, Number(options.startPosition))
      : live ? -1 : 0;
    const context = {
      url,
      label,
      live,
      startPosition,
      archiveSliding: Boolean(options.archiveSliding),
      motionArchiveSegment: null,
      restarts: 0,
      networkErrorRecoveries: Math.max(0, Number(options.networkErrorRecoveries) || 0),
      archiveRecoveries: Math.max(0, Number(options.archiveRecoveries) || 0),
      stallRecoveries: Math.max(0, Number(options.stallRecoveries) || 0),
      mediaErrorRecoveries: Math.max(0, Number(options.mediaErrorRecoveries) || 0),
      archiveRecovering: false,
      mediaErrorRecovering: false,
      motionArchivePrefetcher: options.motionArchivePrefetcher || null,
      lastProgressAt: Date.now(),
      lastMediaTime: progress.mediaTime,
      lastFrameCount: progress.frameCount,
      stalled: false
    };
    state.hlsContext = context;
    context.motionArchivePrefetcher?.setCurrentMediaTime(startPosition);
    startPlaybackWatchdog();
    setStatus("loading", "");
    try {
      if (nativeHlsPreferred()) {
        await playNativeHls(url, label, options, startPosition);
        return;
      }

      await loadHlsJs();
      if (!window.Hls || !window.Hls.isSupported()) {
        if (nativeHlsAvailable()) {
          await playNativeHls(url, label, options, startPosition);
          return;
        }
        throw new Error("HLS не поддерживается в этом браузере");
      }

      const hlsConfig = {
        startPosition,
        lowLatencyMode: live,
        backBufferLength: live ? 60 : ARCHIVE_HLS_BACK_BUFFER_SECONDS,
        maxBufferLength: live ? 30 : ARCHIVE_HLS_MAX_BUFFER_SECONDS,
        maxMaxBufferLength: live ? 60 : ARCHIVE_HLS_MAX_BUFFER_SECONDS,
        fragLoadingMaxRetry: live ? 6 : 12,
        fragLoadingRetryDelay: 500,
        fragLoadingMaxRetryTimeout: live ? 8000 : 15000,
        manifestLoadingMaxRetry: 6,
        manifestLoadingRetryDelay: 500,
        manifestLoadingMaxRetryTimeout: 10000,
        liveSyncDurationCount: 3
      };
      const prefetchLoader = createMotionArchivePrefetchLoader(context.motionArchivePrefetcher);
      if (prefetchLoader) hlsConfig.fLoader = prefetchLoader;
      state.hls = new window.Hls(hlsConfig);
      state.hls.on(window.Hls.Events.ERROR, (_event, data = {}) => handleHlsError(context, data));
      if (window.Hls.Events.FRAG_CHANGED) {
        state.hls.on(window.Hls.Events.FRAG_CHANGED, (_event, data = {}) =>
          noteHlsFragmentChanged(context, data.frag)
        );
      }
      if (typeof options.onLevelLoaded === "function" && window.Hls.Events.LEVEL_LOADED) {
        state.hls.on(window.Hls.Events.LEVEL_LOADED, (_event, data = {}) => {
          options.onLevelLoaded(data.details);
        });
      }
      state.hls.on(window.Hls.Events.MANIFEST_PARSED, () => {
        if (state.hlsContext !== context) return;
        applySelectedPlaybackRate();
        maybePlay().then(() => {
          if (state.hlsContext !== context) return;
          applySelectedPlaybackRate();
          setStatus(label, options.live ? "live" : "");
        });
      });
      state.hls.loadSource(url);
      state.hls.attachMedia(els.video);
    } catch (error) {
      stopHls();
      setStatus(error.message || String(error), "error");
      throw error;
    }
  }

  async function playNativeHls(url, label, options, startPosition) {
    els.video.src = url;
    if (!options.live && startPosition > 0) {
      seekNativeHlsStartPosition(startPosition);
    }
    applySelectedPlaybackRate();
    await maybePlay();
    applySelectedPlaybackRate();
    setStatus(label, options.live ? "live" : "");
  }

  function seekNativeHlsStartPosition(startPosition) {
    const seek = () => {
      try {
        setVideoMediaTime(startPosition);
      } catch (_error) {
        // Native HLS can reject early seeks until metadata is available.
      }
    };

    if (els.video.readyState >= 1) {
      seek();
    } else {
      els.video.addEventListener("loadedmetadata", seek, { once: true });
    }
  }

  function noteHlsFragmentChanged(context, frag) {
    if (state.hlsContext !== context || !motionArchivePlaybackActive()) return;

    const segment = motionArchiveSegmentForFragment(frag);
    if (!segment) {
      context.motionArchiveSegment = null;
      return;
    }

    const hlsFrom = hlsFragmentStartTime(frag, segment);
    const duration = hlsFragmentDuration(frag, segment);
    context.motionArchiveSegment = {
      ...segment,
      hlsFrom,
      hlsTo: hlsFrom + duration
    };
    context.motionArchivePrefetcher?.setCurrentMediaTime(hlsFrom);
  }

  function motionArchiveSegmentForFragment(frag) {
    const segments = state.motionArchiveMap;
    if (!frag || !Array.isArray(segments) || segments.length === 0) return null;

    const sn = Number(frag.sn);
    if (Number.isInteger(sn) && sn >= 0 && sn < segments.length) return segments[sn];

    const uri = normalizedMediaUri(frag.relurl || frag.url || "");
    if (uri) {
      const byterange = normalizedByteRange(frag);
      const byUri = segments.find((segment) => {
        if (normalizedMediaUri(segment.uri) !== uri) return false;
        return !byterange || !segment.byterange || normalizedByteRange(segment) === byterange;
      });
      if (byUri) return byUri;
    }

    const mediaTime = hlsFragmentStartTime(frag, null);
    if (Number.isFinite(mediaTime)) {
      return (
        segments.find((segment) => mediaTime >= segment.mediaFrom - 0.25 && mediaTime < segment.mediaTo + 0.25) ||
        null
      );
    }

    return null;
  }

  function normalizedByteRange(value) {
    const range = value?.byterange || value?.byteRange || value?.rawByteRange;
    if (typeof range === "string" && range.length) return range;
    if (Array.isArray(range) && range.length >= 2) {
      const start = Number(range[0]);
      const end = Number(range[1]);
      if (Number.isFinite(start) && Number.isFinite(end) && end >= start) return `${end - start}@${start}`;
    }

    const offset = value?.byteRangeStartOffset ?? value?.byteRangeStart ?? value?.startOffset;
    const end = value?.byteRangeEndOffset ?? value?.byteRangeEnd ?? value?.endOffset;
    if (Number.isFinite(offset) && Number.isFinite(end) && end >= offset) return `${end - offset}@${offset}`;

    const segmentRange = value?.byterange;
    if (segmentRange && Number.isFinite(segmentRange.length) && Number.isFinite(segmentRange.offset)) {
      return `${segmentRange.length}@${segmentRange.offset}`;
    }

    return "";
  }

  function hlsFragmentStartTime(frag, fallbackSegment) {
    const candidates = [frag?.start, frag?.startPTS, frag?.startDTS, fallbackSegment?.mediaFrom];
    const value = candidates.find(Number.isFinite);
    return Number.isFinite(value) ? value : 0;
  }

  function hlsFragmentDuration(frag, fallbackSegment) {
    const candidates = [
      frag?.duration,
      Number.isFinite(frag?.endPTS) && Number.isFinite(frag?.startPTS) ? frag.endPTS - frag.startPTS : null,
      fallbackSegment ? fallbackSegment.mediaTo - fallbackSegment.mediaFrom : null,
      fallbackSegment?.duration
    ];
    const value = candidates.find((item) => Number.isFinite(item) && item > 0);
    return Number.isFinite(value) ? value : 1;
  }

  function normalizedMediaUri(value) {
    if (typeof value !== "string" || value.length === 0) return "";

    try {
      const url = new URL(value, window.location.href);
      url.searchParams.delete("token");
      return `${url.pathname}${url.search}`;
    } catch (_error) {
      return value;
    }
  }

  function handleHlsError(context, data) {
    if (state.hlsContext !== context || !state.hls) return;
    if (!data.fatal) return;

    if (data.type === window.Hls.ErrorTypes.NETWORK_ERROR) {
      if (!context.live) {
        recoverArchiveNetworkError(context, data);
        return;
      }
      setStatus("network recovery", "");
      state.hls.startLoad(-1);
      return;
    }

    if (data.type === window.Hls.ErrorTypes.MEDIA_ERROR) {
      if (!context.live) {
        recoverArchiveMediaError(context, data);
        return;
      }
      setStatus("media recovery", "");
      state.hls.recoverMediaError();
      return;
    }

    if (!context.live) {
      recoverArchivePlayback(context, "fatal", data);
      return;
    }

    if (context.restarts < 2) {
      context.restarts += 1;
      const { url, label, live } = context;
      const { mediaErrorRecoveries, stallRecoveries } = context;
      window.setTimeout(() => {
        if (state.hlsContext === context) {
          playHls(url, label, { live, mediaErrorRecoveries, stallRecoveries }).catch(() => {});
        }
      }, 500);
    } else {
      setStatus("playback error", "error");
    }
  }

  function startPlaybackWatchdog() {
    if (state.playbackWatchdogTimer) window.clearInterval(state.playbackWatchdogTimer);
    state.playbackWatchdogTimer = window.setInterval(checkPlaybackProgress, PLAYBACK_WATCHDOG_MS);
  }

  function clearPlaybackWatchdog() {
    if (!state.playbackWatchdogTimer) return;
    window.clearInterval(state.playbackWatchdogTimer);
    state.playbackWatchdogTimer = null;
  }

  function playbackProgressSample() {
    const mediaTime = Number(els.video.currentTime) || 0;
    const quality =
      typeof els.video.getVideoPlaybackQuality === "function"
        ? els.video.getVideoPlaybackQuality()
        : null;
    const frameCount =
      quality && Number.isFinite(quality.totalVideoFrames) ? quality.totalVideoFrames : null;

    return { mediaTime, frameCount };
  }

  function notePlaybackProgress(context = state.hlsContext) {
    if (!context) return;
    const progress = playbackProgressSample();
    context.lastMediaTime = progress.mediaTime;
    context.lastFrameCount = progress.frameCount;
    context.lastProgressAt = Date.now();
    context.networkErrorRecoveries = 0;
    context.archiveRecoveries = 0;
    context.archiveRecovering = false;
    context.mediaErrorRecoveries = 0;
    context.mediaErrorRecovering = false;
    context.stallRecoveries = 0;
    if (context.stalled) {
      context.stalled = false;
      restorePlaybackStatus();
    }
  }

  function checkPlaybackProgress() {
    const context = state.hlsContext;
    if (!context) return;

    if (els.video.paused || els.video.ended) {
      notePlaybackProgress(context);
      return;
    }

    const progress = playbackProgressSample();
    const mediaAdvanced =
      progress.mediaTime > context.lastMediaTime + PLAYBACK_PROGRESS_EPSILON;
    const framesAdvanced =
      progress.frameCount != null &&
      context.lastFrameCount != null &&
      progress.frameCount > context.lastFrameCount;

    if (mediaAdvanced || framesAdvanced) {
      notePlaybackProgress(context);
      return;
    }

    if (Date.now() - context.lastProgressAt < PLAYBACK_STALL_TIMEOUT_MS) return;

    if (context.live && context.stallRecoveries < LIVE_STALL_MAX_RECOVERIES) {
      recoverStalledLive(context);
    } else if (!context.live && context.stallRecoveries < ARCHIVE_STALL_MAX_RECOVERIES) {
      recoverStalledArchive(context);
    } else {
      failStalledPlayback(context);
    }
  }

  function archiveHlsPlaybackNeedsRecovery() {
    const context = state.hlsContext;
    if (!context || context.live || context.archiveRecovering) return false;
    if (context.stalled) return true;

    return Boolean(els.video.src && els.video.readyState === 0);
  }

  function recoverCurrentArchivePlayback(reason) {
    const context = state.hlsContext;
    if (!context || context.live) return Promise.resolve();
    recoverArchivePlayback(context, reason);
    return Promise.resolve();
  }

  function recoverStalledLive(context) {
    if (state.hlsContext !== context) return;

    const stallRecoveries = context.stallRecoveries + 1;
    const { mediaErrorRecoveries } = context;
    Object.assign(context, {
      stallRecoveries,
      stalled: true,
      lastProgressAt: Date.now()
    });
    setStatus("reconnecting", "");

    const { url, label, live } = context;
    window.setTimeout(() => {
      if (state.hlsContext === context) {
        playHls(url, label, { live, mediaErrorRecoveries, stallRecoveries }).catch(() => {});
      }
    }, 250);
  }

  function recoverArchiveNetworkError(context, data = null) {
    if (state.hlsContext !== context || !state.hls) return;

    const networkErrorRecoveries = context.networkErrorRecoveries + 1;
    if (networkErrorRecoveries <= ARCHIVE_NETWORK_ERROR_MAX_RECOVERIES) {
      Object.assign(context, {
        networkErrorRecoveries,
        lastProgressAt: Date.now(),
        stalled: true
      });
      setStatus("network recovery", "");
      state.hls.startLoad(Math.max(0, els.video.currentTime || 0));
      return;
    }

    recoverArchivePlayback(context, "network", data);
  }

  function recoverArchiveMediaError(context, data = null) {
    if (state.hlsContext !== context) return;
    if (context.mediaErrorRecovering) return;

    const mediaErrorRecoveries = context.mediaErrorRecoveries + 1;
    if (mediaErrorRecoveries <= ARCHIVE_MEDIA_ERROR_MAX_RECOVERIES) {
      Object.assign(context, { mediaErrorRecoveries });
      recoverArchivePlayback(context, "media", data);
      return;
    }

    failMediaPlayback(context);
  }

  function recoverStalledArchive(context) {
    if (state.hlsContext !== context) return;
    Object.assign(context, { stallRecoveries: context.stallRecoveries + 1 });
    recoverArchivePlayback(context, "stall");
  }

  function recoverArchivePlayback(context, reason, data = null) {
    if (state.hlsContext !== context || context.archiveRecovering) return;

    const archiveRecoveries = context.archiveRecoveries + 1;
    if (archiveRecoveries > ARCHIVE_STALL_MAX_RECOVERIES) {
      failStalledPlayback(context);
      return;
    }

    const target = archiveRecoveryTarget();
    if (!Number.isFinite(target)) {
      failStalledPlayback(context);
      return;
    }

    Object.assign(context, {
      archiveRecoveries,
      archiveRecovering: true,
      lastProgressAt: Date.now(),
      stalled: true
    });
    setStatus("reconnecting", "");
    reportArchivePlaybackWarning(context, reason, target, archiveRecoveries, data);

    const delay = Math.min(ARCHIVE_RECOVERY_DELAY_MS * archiveRecoveries, 3000);
    window.setTimeout(() => {
      if (state.hlsContext !== context) return;
      playArchiveAt(target, {
        skipMotionAlign: true,
        archiveRecoveries,
        mediaErrorRecoveries: context.mediaErrorRecoveries,
        networkErrorRecoveries: context.networkErrorRecoveries,
        stallRecoveries: context.stallRecoveries
      }).catch((error) => setStatus(error.message || String(error), "error"));
    }, delay);
  }

  function archiveRecoveryTarget() {
    const current = currentPlaybackUnix();
    if (!Number.isFinite(current)) return null;

    return archiveContinuationTarget(current) || availableArchiveTime(current);
  }

  function reportArchivePlaybackWarning(context, reason, targetUnix, attempt, data = null) {
    if (!context || context.live) return;

    const archiveUnix = currentPlaybackUnix();
    if (!archiveWarningReportAllowed(reason)) return;

    const params = new URLSearchParams({
      reason: warningText(reason || "recovery"),
      mode: warningText(state.archivePlaybackMode || "all")
    });
    appendWarningNumber(params, "attempt", attempt);
    appendWarningNumber(params, "archiveUnix", archiveUnix);
    appendWarningNumber(params, "targetUnix", targetUnix);
    appendWarningNumber(params, "mediaTime", els.video.currentTime);
    appendWarningNumber(params, "readyState", els.video.readyState);
    appendWarningNumber(params, "networkState", els.video.networkState);

    if (els.video.error && Number.isFinite(Number(els.video.error.code))) {
      params.set("videoError", String(els.video.error.code));
    }

    if (data && typeof data === "object") {
      params.set("hlsType", warningText(data.type || ""));
      params.set("hlsDetails", warningText(data.details || data.reason || ""));
      appendWarningNumber(params, "hlsFrag", data.frag?.sn);
      appendWarningNumber(params, "hlsFragStart", data.frag?.start);
      appendWarningNumber(params, "hlsFragDuration", data.frag?.duration);
    }

    const path = `/${encodeURIComponent(state.cameraName)}/playback_warning.json?${params.toString()}`;
    fetch(withPlaybackToken(path), { method: "POST", keepalive: true }).catch(() => {});
  }

  function archiveWarningReportAllowed(reason) {
    const key = [
      warningText(reason || "recovery"),
      warningText(state.archivePlaybackMode || "all")
    ].join(":");
    const now = Date.now();
    const last = state.archiveWarningReports.get(key) || 0;
    if (now - last < ARCHIVE_WARNING_REPORT_THROTTLE_MS) return false;

    state.archiveWarningReports.set(key, now);
    if (state.archiveWarningReports.size > 100) {
      for (const [storedKey, storedAt] of state.archiveWarningReports) {
        if (now - storedAt > ARCHIVE_WARNING_REPORT_THROTTLE_MS) {
          state.archiveWarningReports.delete(storedKey);
        }
      }
    }

    return true;
  }

  function appendWarningNumber(params, key, value) {
    const number = Number(value);
    if (!Number.isFinite(number)) return;
    params.set(key, String(Math.round(number * 1000) / 1000));
  }

  function warningText(value) {
    return String(value || "")
      .trim()
      .replace(/\s+/g, "-")
      .slice(0, 120);
  }

  function archiveContinuationTarget(unix) {
    if (!Number.isFinite(unix)) return null;

    const forward = unix + ARCHIVE_RECOVERY_STEP_SECONDS;
    if (findRange(forward)) return forward;

    const nextRange = nextArchiveRange(forward);
    if (nextRange) return nextRange.from;

    return null;
  }

  function handleVideoError() {
    const context = state.hlsContext;
    if (!context && state.webrtcContext?.live) {
      state.webrtcRuntimeUnavailable = true;
      playLive("hls").catch((error) => setStatus(error.message || String(error), "error"));
      return;
    }
    if (!context || (!els.video.src && !els.video.srcObject)) return;

    if (context.live) {
      recoverLiveMediaError(context);
      return;
    }

    recoverArchiveMediaError(context, { type: "video", details: "video-error", fatal: true });
  }

  function recoverLiveMediaError(context) {
    if (state.hlsContext !== context) return;
    if (context.mediaErrorRecovering) return;

    const mediaErrorRecoveries = context.mediaErrorRecoveries + 1;
    if (mediaErrorRecoveries > LIVE_MEDIA_ERROR_MAX_RECOVERIES) {
      failMediaPlayback(context);
      return;
    }

    const { url, label, live, stallRecoveries } = context;
    Object.assign(context, {
      mediaErrorRecoveries,
      mediaErrorRecovering: true,
      lastProgressAt: Date.now(),
      stalled: true
    });
    setStatus("media recovery", "");

    window.setTimeout(() => {
      if (state.hlsContext === context) {
        playHls(url, label, { live, mediaErrorRecoveries, stallRecoveries }).catch(() => {});
      }
    }, MEDIA_ERROR_RECOVERY_DELAY_MS);
  }

  function failMediaPlayback(context) {
    if (state.hlsContext !== context) return;

    state.liveFollow = false;
    stopHls();
    setStatus("media error", "error");
    updatePlayButton();
    renderMarkers();
  }

  function failStalledPlayback(context) {
    if (state.hlsContext !== context) return;

    state.liveFollow = false;

    if (context.live) {
      stopHls();
    } else {
      els.video.pause();
    }

    setStatus("playback stalled", "error");
    updatePlayButton();
    renderMarkers();
  }

  function loadHlsJs() {
    if (window.Hls) return Promise.resolve();
    return new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = HLS_JS_URL;
      script.async = true;
      script.onload = resolve;
      script.onerror = () => reject(new Error("failed to load hls.js"));
      document.head.appendChild(script);
    });
  }

  async function maybePlay() {
    await els.video.play().catch(() => {});
    updatePlayButton();
  }

  function selectedPlaybackRate() {
    if (timelapsePlaybackActive()) return 1;
    const rate = Number(els.speedSelect.value);
    return Number.isFinite(rate) && rate > 0 ? rate : 1;
  }

  function nativeHlsAvailable() {
    return Boolean(els.video.canPlayType("application/vnd.apple.mpegurl"));
  }

  function nativeHlsPreferred() {
    if (!nativeHlsAvailable()) return false;

    const userAgent = navigator.userAgent || "";
    const vendor = navigator.vendor || "";
    const platform = navigator.platform || "";
    const isAppleTouchDevice =
      /iPad|iPhone|iPod/.test(userAgent) || (platform === "MacIntel" && navigator.maxTouchPoints > 1);
    const isSafari =
      /Safari/.test(userAgent) &&
      /Apple/.test(vendor) &&
      !/(Chrome|Chromium|CriOS|FxiOS|Edg|EdgiOS|OPR|Android)/.test(userAgent);

    return isSafari || isAppleTouchDevice;
  }

  function archiveSlidingPlaylistEnabled() {
    return state.archivePlaylistMode === "sliding" && !nativeHlsPreferred();
  }

  function applySelectedPlaybackRate() {
    const rate = selectedPlaybackRate();
    els.video.defaultPlaybackRate = rate;
    els.video.playbackRate = rate;
  }

  function handlePlaybackRateChange() {
    applySelectedPlaybackRate();
    if (state.mode !== "archive" || !state.archiveSliding || !state.hlsContext || state.hlsContext.live) {
      return;
    }

    const target = currentPlaybackUnix();
    if (!Number.isFinite(target)) return;

    const context = state.hlsContext;
    playArchiveAt(target, {
      skipMotionAlign: true,
      archiveRecoveries: context.archiveRecoveries,
      mediaErrorRecoveries: context.mediaErrorRecoveries,
      networkErrorRecoveries: context.networkErrorRecoveries,
      stallRecoveries: context.stallRecoveries
    }).catch((error) => setStatus(error.message || String(error), "error"));
  }

  function togglePlayback() {
    if (state.playbackLoading) return Promise.resolve();

    if (!els.video.src && !els.video.srcObject) {
      if (state.mode === "archive" && Number.isFinite(state.playheadUnix)) {
        return playArchiveAt(state.playheadUnix);
      }

      return state.dvrEnabled && state.requestedStart ? playArchiveAt(state.requestedStart) : activateLive();
    }
    if (archiveHlsPlaybackNeedsRecovery()) {
      return recoverCurrentArchivePlayback(state.hlsContext?.stalled ? "play-stalled" : "play-unready");
    }
    if (els.video.paused) {
      return els.video.play();
    }
    els.video.pause();
    return Promise.resolve();
  }

  function archivePlaybackMediaTimeForArchive(unix) {
    if (timelapsePlaybackActive()) return timelapseMediaTimeForArchive(unix);
    if (normalArchivePlaybackActive()) {
      const mapped = archiveMediaTimeForArchive(unix);
      if (Number.isFinite(mapped)) return mapped;
    }
    return unix - state.archiveStart;
  }

  function seekRelative(delta) {
    const current = currentPlaybackUnix();
    if (!current) return;
    const target = timelapsePlaybackActive()
      ? current + delta * timelapseWallSecondsPerMediaSecond()
      : current + delta;
    if (timelapsePlaybackActive()) {
      const clamped = timelapseTimelineArchiveTime(target);
      if (!Number.isFinite(clamped)) return;
      setVideoMediaTime(timelapseMediaTimeForArchive(clamped));
      state.playheadUnix = clamped;
      updateClock();
      renderMarkers();
      return;
    }
    if (motionArchivePlaybackActive()) {
      return seekMotionArchivePlayback(target);
    }
    if (state.mode === "archive" && target >= state.archiveStart && target < state.archiveEnd) {
      const archiveTarget = normalArchivePlaybackActive() ? archiveTimelineArchiveTime(target) || target : target;
      setVideoMediaTime(archivePlaybackMediaTimeForArchive(archiveTarget));
      state.playheadUnix = archiveTarget;
      updateClock();
      renderMarkers();
      return;
    }
    if (delta > 0 && target >= nowUnix() - 5) {
      return activateLive();
    }
    return playArchiveAt(target);
  }

  function handleVideoTimeUpdate() {
    notePlaybackProgress();
    if (state.playheadDrag) return;
    let timelineChanged = false;
    if (state.mode === "archive" && state.archiveStart) {
      const playheadUnix = currentPlaybackUnix();
      if (Number.isFinite(playheadUnix) && playheadUnix > 0) {
        state.playheadUnix = state.archiveSliding
          ? playheadUnix
          : Math.min(playheadUnix, state.archiveEnd || Infinity);
      }
      enforceMotionPlayback();
    } else if (state.mode === "live") {
      state.playheadUnix = nowUnix();
      timelineChanged = syncLiveTimelineBounds(state.playheadUnix, false);
    }
    updateClock();
    updateJumpInput();
    if (timelineChanged) {
      renderTimeline();
    } else {
      renderMarkers();
    }
  }

  function handleVideoTimelineMetadata() {
    if (timelapsePlaybackActive()) renderTimeline();
  }

  function updateLiveState() {
    if (state.playheadDrag) return;
    if (state.mode === "live") {
      if (els.video.paused || state.hlsContext?.stalled) return;
      state.playheadUnix = nowUnix();
      const timelineChanged = syncLiveTimelineBounds(state.playheadUnix, false);
      updateClock();
      if (timelineChanged) {
        renderTimeline();
      } else {
        renderMarkers();
      }
    }
  }

  function currentPlaybackUnix() {
    const fallbackUnix = Number.isFinite(state.playheadUnix) && state.playheadUnix > 0 ? state.playheadUnix : null;

    if (state.mode === "archive" && state.archiveStart) {
      const mediaTime = currentMediaTimeForPlayback();
      if (motionArchivePlaybackActive()) {
        const mapped = motionArchiveTimeFromMediaTime(mediaTime);
        if (Number.isFinite(mapped)) return mapped;
      }
      if (timelapsePlaybackActive()) {
        const mapped = timelapseArchiveTimeFromMediaTime(mediaTime);
        if (Number.isFinite(mapped)) return mapped;
      }
      if (normalArchivePlaybackActive()) {
        const mapped = archiveTimeFromMediaTime(mediaTime);
        if (Number.isFinite(mapped)) return mapped;
      }
      const unix = state.archiveStart + mediaTime;
      return Number.isFinite(unix) && unix > 0 ? unix : fallbackUnix;
    }
    if (state.mode === "live") return nowUnix();
    return fallbackUnix;
  }

  function syncLiveTimelineBounds(unix, forceFollow) {
    if (!state.dvrEnabled || !state.allStart || !Number.isFinite(unix)) return false;
    if (forceFollow || state.liveFollow) return centerLiveTimeline(unix);

    let changed = false;
    const span = state.viewStart && state.viewEnd ? state.viewEnd - state.viewStart : liveTimelineSpan(unix);
    const nextAllEnd = timelineFutureMaxEnd(span);

    if (state.allEnd !== nextAllEnd) {
      state.allEnd = nextAllEnd;
      changed = true;
    }

    if (!state.viewStart || !state.viewEnd) return changed;

    if (state.timelineWindow === "all") {
      if (state.viewEnd !== state.allEnd) {
        state.viewEnd = state.allEnd;
        changed = true;
      }
      return changed;
    }

    const justPassedRightEdge = unix > state.viewEnd && unix - state.viewEnd <= LIVE_EDGE_FOLLOW_SECONDS;
    if (forceFollow || justPassedRightEdge) {
      setTimelineView(unix - span * 0.92, span);
      changed = true;
    }

    return changed;
  }

  function centerLiveTimeline(unix) {
    const previousStart = state.viewStart;
    const previousEnd = state.viewEnd;
    const previousAllEnd = state.allEnd;
    const span = liveTimelineSpan(unix);
    const start = state.timelineWindow === "all" ? state.allStart : unix - span / 2;

    state.allEnd = timelineFutureMaxEnd(span);
    setTimelineView(start, span);

    return previousStart !== state.viewStart || previousEnd !== state.viewEnd || previousAllEnd !== state.allEnd;
  }

  function timelineFutureMaxEnd(span) {
    const safeSpan = Number.isFinite(span) && span > 0 ? span : liveTimelineSpan(nowUnix());
    return Math.max(lastRangeEnd(), nowUnix() + Math.max(TIMELINE_MIN_WINDOW_SECONDS, Math.round(safeSpan / 2)));
  }

  function timelineArchiveAllEnd(recordingEnd = state.recordingEnd) {
    const candidates = [lastRangeEnd(), nowUnix()];
    if (Number.isFinite(recordingEnd)) candidates.push(recordingEnd);
    return Math.max(...candidates);
  }

  function liveTimelineSpan(unix) {
    if (state.timelineWindow === "all") {
      return Math.max(TIMELINE_MIN_WINDOW_SECONDS, Math.round((unix - state.allStart) * 2));
    }

    const configuredSpan = Number(state.timelineWindow);
    if (Number.isFinite(configuredSpan) && configuredSpan > 0) return configuredSpan;
    if (state.viewStart && state.viewEnd && state.viewEnd > state.viewStart) return state.viewEnd - state.viewStart;
    return 6 * 3600;
  }

  function bindSelectionHandle(handle, side) {
    handle.addEventListener("pointerdown", (event) => {
      if (!state.dvrEnabled || !state.viewStart || !state.viewEnd || !validExportSelection()) return;
      event.preventDefault();
      event.stopPropagation();
      const dragSide = selectionHandleDragSide(event, side);
      state.selectionDrag = dragSide;
      handle.setPointerCapture(event.pointerId);
      const grabbedUnix = dragSide === "start" ? state.exportStart : state.exportEnd;
      const grabOffset = grabbedUnix - timelineUnix(event);

      const move = (moveEvent) => {
        moveEvent.preventDefault();
        const rawUnix = timelineUnix(moveEvent) + grabOffset;
        updateExportSelection(dragSide, rawUnix);
        updateSelectionTooltip(moveEvent, dragSide === "start" ? state.exportStart : state.exportEnd);
      };
      const done = () => {
        state.selectionDrag = null;
        hideTimelineTooltip();
        if (handle.hasPointerCapture(event.pointerId)) {
          handle.releasePointerCapture(event.pointerId);
        }
        handle.removeEventListener("pointermove", move);
        handle.removeEventListener("pointerup", done);
        handle.removeEventListener("pointercancel", done);
      };

      handle.addEventListener("pointermove", move);
      handle.addEventListener("pointerup", done);
      handle.addEventListener("pointercancel", done);
      move(event);
    });

    handle.addEventListener("keydown", (event) => {
      if (!validExportSelection()) return;
      const largeStep = event.shiftKey ? 300 : 30;
      if (event.key === "ArrowLeft") {
        event.preventDefault();
        updateExportSelection(side, (side === "start" ? state.exportStart : state.exportEnd) - largeStep);
      } else if (event.key === "ArrowRight") {
        event.preventDefault();
        updateExportSelection(side, (side === "start" ? state.exportStart : state.exportEnd) + largeStep);
      }
    });
  }

  function selectionHandleDragSide(event, fallbackSide) {
    const startRect = els.selectionStart?.getBoundingClientRect();
    const endRect = els.selectionEnd?.getBoundingClientRect();
    if (!startRect || !endRect) return fallbackSide;

    const horizontalOverlap =
      Math.abs(rectCenterX(startRect) - rectCenterX(endRect)) < Math.max(startRect.width, endRect.width);
    const verticalOverlap = startRect.bottom > endRect.top && endRect.bottom > startRect.top;
    if (!horizontalOverlap || !verticalOverlap) return fallbackSide;

    const top = Math.min(startRect.top, endRect.top);
    const bottom = Math.max(startRect.bottom, endRect.bottom);
    if (bottom <= top) return fallbackSide;

    return event.clientY < top + (bottom - top) / 2 ? "start" : "end";
  }

  function rectCenterX(rect) {
    return rect.left + rect.width / 2;
  }

  function updateExportSelection(side, unix) {
    if (state.ranges.length === 0) return;

    const min = state.ranges[0].from;
    const max = Math.floor(lastRangeEnd());
    const value = Math.round(Math.min(Math.max(unix, min), max));
    if (side === "start") {
      state.exportStart = Math.min(value, state.exportEnd - 1);
    } else {
      state.exportEnd = Math.max(value, state.exportStart + 1);
    }
    renderTimeline();
  }

  function handleTimelinePointerDown(event) {
    if (!state.dvrEnabled || !state.viewStart || !state.viewEnd) return;
    if (event.pointerType === "mouse" && event.button !== 0) return;
    event.preventDefault();
    const surface = timelineEventSurface(event);
    if (event.pointerType === "touch") {
      rememberTimelinePointer(event);
      setTimelinePointerCapture(event.pointerId, surface);
      if (state.timelinePointers.size >= 2 && beginTimelinePinch()) return;
    } else {
      setTimelinePointerCapture(event.pointerId, surface);
    }

    state.timelineDrag = {
      pointerId: event.pointerId,
      seekOnClick: surface === els.timeline,
      startX: event.clientX,
      startY: event.clientY,
      viewStart: state.viewStart,
      viewEnd: state.viewEnd,
      moved: false
    };
    const unix = timelineUnix(event);
    updateTimelineTooltip(event, unix);
  }

  function handleTimelinePointerMove(event) {
    if (!state.dvrEnabled || !state.viewStart || !state.viewEnd) return;
    if (event.pointerType === "touch" && state.timelinePointers.has(event.pointerId)) {
      rememberTimelinePointer(event);
      if (state.timelinePinch?.pointerIds.includes(event.pointerId)) {
        event.preventDefault();
        handleTimelinePinchMove();
        return;
      }
    }

    if (state.timelineDrag && state.timelineDrag.pointerId === event.pointerId) {
      event.preventDefault();
      handleTimelineDragMove(event);
      return;
    }

    const unix = timelineUnix(event);
    updateTimelineTooltip(event, unix);
  }

  function handleTimelineDragMove(event) {
    const drag = state.timelineDrag;
    const distance = Math.hypot(event.clientX - drag.startX, event.clientY - drag.startY);
    const span = drag.viewEnd - drag.viewStart;
    const canPan = !timelapsePlaybackActive() && span < Math.round(state.allEnd - state.allStart) - 1;
    if (!drag.moved && distance >= TIMELINE_DRAG_THRESHOLD_PX) {
      drag.moved = true;
      setTimelinePanning(true);
    }

    if (drag.moved && canPan) {
      state.liveFollow = false;
      const rect = els.timeline.getBoundingClientRect();
      const shift = ((drag.startX - event.clientX) / Math.max(rect.width, 1)) * span;
      setTimelineView(drag.viewStart + shift, span);
      state.timelineWindow = String(Math.round(state.viewEnd - state.viewStart));
      renderTimeline();
    }

    updateTimelineTooltip(event, timelineUnix(event));
  }

  function handleTimelinePointerUp(event) {
    const wasPinching = state.timelinePinch?.pointerIds.includes(event.pointerId);
    if (event.pointerType === "touch") rememberTimelinePointerEnd(event);
    if (wasPinching) {
      event.preventDefault();
      endTimelinePinch();
      return;
    }

    const drag = state.timelineDrag;
    if (!drag || drag.pointerId !== event.pointerId) return;
    event.preventDefault();

    state.timelineDrag = null;
    setTimelinePanning(false);
    releaseTimelinePointerCapture(event.pointerId);

    hideTimelineTooltip();
    if (!drag.moved && drag.seekOnClick && (timelapsePlaybackActive() || lowerTimelineLane(event))) {
      seekTimelineAt(event);
    }
  }

  function cancelTimelineDrag(event) {
    if (event?.pointerType === "touch") rememberTimelinePointerEnd(event);
    if (!event || state.timelinePinch?.pointerIds.includes(event.pointerId)) {
      endTimelinePinch();
    }
    if (event && state.timelineDrag && event.pointerId !== state.timelineDrag.pointerId) return;
    state.timelineDrag = null;
    setTimelinePanning(false);
    hideTimelineTooltip();
  }

  function rememberTimelinePointer(event) {
    state.timelinePointers.set(event.pointerId, {
      pointerId: event.pointerId,
      clientX: event.clientX,
      clientY: event.clientY
    });
  }

  function rememberTimelinePointerEnd(event) {
    state.timelinePointers.delete(event.pointerId);
    releaseTimelinePointerCapture(event.pointerId);
  }

  function setTimelinePointerCapture(pointerId, surface = els.timeline) {
    try {
      (surface || els.timeline).setPointerCapture(pointerId);
    } catch (_error) {
      // Some mobile browsers can reject capture during multi-touch transitions.
    }
  }

  function releaseTimelinePointerCapture(pointerId) {
    for (const surface of timelineSurfaces()) {
      try {
        if (surface.hasPointerCapture(pointerId)) surface.releasePointerCapture(pointerId);
      } catch (_error) {
        // Ignore stale captures from cancelled touch gestures.
      }
    }
  }

  function beginTimelinePinch() {
    if (timelapsePlaybackActive()) return false;
    if (!state.allStart || !state.allEnd) return false;
    const points = Array.from(state.timelinePointers.values()).slice(0, 2);
    if (points.length < 2) return false;
    const distance = timelinePointerDistance(points);
    if (distance < 8) return false;

    const rect = els.timeline.getBoundingClientRect();
    const centerX = (points[0].clientX + points[1].clientX) / 2;
    const ratio = Math.min(Math.max((centerX - rect.left) / Math.max(rect.width, 1), 0), 1);
    const span = state.viewEnd - state.viewStart;
    state.timelinePinch = {
      pointerIds: points.map((point) => point.pointerId),
      startDistance: distance,
      startSpan: span,
      anchorUnix: state.viewStart + span * ratio,
      anchorRatio: ratio,
      liveFollow: state.mode === "live" && state.liveFollow
    };
    state.timelineDrag = null;
    setTimelinePanning(false);
    hideTimelineTooltip();
    return true;
  }

  function handleTimelinePinchMove() {
    const pinch = state.timelinePinch;
    if (!pinch) return;
    const points = pinch.pointerIds.map((pointerId) => state.timelinePointers.get(pointerId)).filter(Boolean);
    if (points.length < 2) return;
    const distance = timelinePointerDistance(points);
    if (distance < 8) return;

    const nextSpan = pinch.startSpan * (pinch.startDistance / distance);
    if (pinch.liveFollow && state.mode === "live") {
      setLiveTimelineSpan(nextSpan);
      centerLiveTimeline(nowUnix());
    } else {
      state.liveFollow = false;
      setTimelineViewAnchored(pinch.anchorUnix, nextSpan, pinch.anchorRatio);
    }
    renderTimeline();
  }

  function endTimelinePinch() {
    if (!state.timelinePinch) return;
    for (const pointerId of state.timelinePinch.pointerIds) releaseTimelinePointerCapture(pointerId);
    state.timelinePinch = null;
    state.timelinePointers.clear();
    setTimelinePanning(false);
    hideTimelineTooltip();
  }

  function timelinePointerDistance(points) {
    return Math.hypot(points[1].clientX - points[0].clientX, points[1].clientY - points[0].clientY);
  }

  function handleTimelineWheel(event) {
    if (!state.dvrEnabled || !state.viewStart || !state.viewEnd || !state.allStart || !state.allEnd) return;
    if (timelapsePlaybackActive()) return;
    event.preventDefault();
    const followLive = state.mode === "live" && state.liveFollow;

    const rect = els.timeline.getBoundingClientRect();
    const ratio = Math.min(Math.max((event.clientX - rect.left) / Math.max(rect.width, 1), 0), 1);
    const anchorUnix = state.viewStart + (state.viewEnd - state.viewStart) * ratio;
    const deltaY = normalizedWheelDelta(event);
    const factor = Math.exp(Math.min(Math.max(deltaY, -600), 600) * 0.0015);
    const nextSpan = (state.viewEnd - state.viewStart) * factor;

    if (followLive) {
      setLiveTimelineSpan(nextSpan);
      centerLiveTimeline(nowUnix());
    } else {
      state.liveFollow = false;
      setTimelineViewAnchored(anchorUnix, nextSpan, ratio);
    }

    renderTimeline();
    updateTimelineTooltip(event, timelineUnix(event));
  }

  function setLiveTimelineSpan(span) {
    const now = nowUnix();
    const maxSpan = Math.max(TIMELINE_MIN_WINDOW_SECONDS, Math.round((now - state.allStart) * 2));
    const safeSpan = Math.max(TIMELINE_MIN_WINDOW_SECONDS, Math.min(Math.round(span), maxSpan));
    state.timelineWindow = String(safeSpan);
  }

  function handlePlayheadPointerDown(event) {
    if (!state.dvrEnabled || !state.viewStart || !state.viewEnd) return;
    if (!timelapsePlaybackActive() && !state.playheadUnix) return;
    event.preventDefault();
    event.stopPropagation();

    if (timelapsePlaybackActive()) {
      beginTimelapsePlayheadDrag(event);
      return;
    }

    state.playheadDrag = {
      pointerId: event.pointerId,
      unix: state.playheadUnix,
      offset: state.playheadUnix - timelineUnix(event)
    };
    els.playhead.setPointerCapture(event.pointerId);

    const move = (moveEvent) => {
      if (!state.playheadDrag || state.playheadDrag.pointerId !== moveEvent.pointerId) return;
      moveEvent.preventDefault();
      const rawUnix = timelineUnix(moveEvent) + state.playheadDrag.offset;
      const unix = timelapsePlaybackActive()
        ? timelapseTimelineArchiveTime(rawUnix)
        : availableArchiveTime(rawUnix);
      if (!unix) return;
      state.playheadDrag.unix = unix;
      state.playheadUnix = unix;
      updateClock();
      renderMarkers();
      updateTimelineTooltip(moveEvent, unix);
    };

    const done = (doneEvent) => {
      if (!state.playheadDrag || state.playheadDrag.pointerId !== doneEvent.pointerId) return;
      doneEvent.preventDefault();
      const unix = state.playheadDrag.unix;
      state.playheadDrag = null;
      hideTimelineTooltip();
      if (els.playhead.hasPointerCapture(doneEvent.pointerId)) {
        els.playhead.releasePointerCapture(doneEvent.pointerId);
      }
      els.playhead.removeEventListener("pointermove", move);
      els.playhead.removeEventListener("pointerup", done);
      els.playhead.removeEventListener("pointercancel", done);
      if (doneEvent.type === "pointercancel") return;
      if (timelapsePlaybackActive()) {
        setVideoMediaTime(timelapseMediaTimeForArchive(unix));
        restorePlaybackStatus();
        return;
      }
      playArchiveAt(unix).catch((error) => setStatus(error.message || String(error), "error"));
    };

    els.playhead.addEventListener("pointermove", move);
    els.playhead.addEventListener("pointerup", done);
    els.playhead.addEventListener("pointercancel", done);
    updateTimelineTooltip(event, state.playheadUnix);
  }

  function beginTimelapsePlayheadDrag(event) {
    const currentArchive = currentPlaybackUnix();
    if (!Number.isFinite(currentArchive)) return;

    const grabbedUnix = timelapseTimelineArchiveTime(currentArchive);
    if (!Number.isFinite(grabbedUnix)) return;

    state.playheadDrag = {
      pointerId: event.pointerId,
      unix: grabbedUnix,
      offset: grabbedUnix - timelineUnix(event)
    };
    els.playhead.setPointerCapture(event.pointerId);

    const move = (moveEvent) => {
      if (!state.playheadDrag || state.playheadDrag.pointerId !== moveEvent.pointerId) return;
      moveEvent.preventDefault();
      const rawUnix = timelineUnix(moveEvent) + state.playheadDrag.offset;
      const unix = timelapseTimelineArchiveTime(rawUnix);
      if (!Number.isFinite(unix)) return;
      state.playheadDrag.unix = unix;
      state.playheadUnix = unix;
      updateClock();
      renderMarkers();
      updateTimelineTooltip(moveEvent, unix);
    };

    const done = (doneEvent) => {
      if (!state.playheadDrag || state.playheadDrag.pointerId !== doneEvent.pointerId) return;
      doneEvent.preventDefault();
      const unix = state.playheadDrag.unix;
      state.playheadDrag = null;
      hideTimelineTooltip();
      if (els.playhead.hasPointerCapture(doneEvent.pointerId)) {
        els.playhead.releasePointerCapture(doneEvent.pointerId);
      }
      els.playhead.removeEventListener("pointermove", move);
      els.playhead.removeEventListener("pointerup", done);
      els.playhead.removeEventListener("pointercancel", done);
      if (doneEvent.type === "pointercancel") return;
      setVideoMediaTime(timelapseMediaTimeForArchive(unix));
      state.playheadUnix = unix;
      restorePlaybackStatus();
    };

    els.playhead.addEventListener("pointermove", move);
    els.playhead.addEventListener("pointerup", done);
    els.playhead.addEventListener("pointercancel", done);
    updateTimelineTooltip(event, grabbedUnix);
  }

  function handleTimelineKeyboard(event) {
    if (!state.dvrEnabled || !state.viewStart || !state.viewEnd) return;
    if (event.key === "ArrowLeft") {
      event.preventDefault();
      event.stopPropagation();
      guarded(() => seekRelative(-KEYBOARD_SEEK_SECONDS));
    } else if (event.key === "ArrowRight") {
      event.preventDefault();
      event.stopPropagation();
      guarded(() => seekRelative(KEYBOARD_SEEK_SECONDS));
    } else if (event.key === "Home") {
      event.preventDefault();
      if (timelapsePlaybackActive()) {
        setVideoMediaTime(0);
        state.playheadUnix = state.archiveStart;
        updateClock();
        renderMarkers();
        return;
      }
      playArchiveAt(state.allStart).catch((error) => setStatus(error.message || String(error), "error"));
    } else if (event.key === "End") {
      event.preventDefault();
      if (timelapsePlaybackActive()) {
        const duration = timelapseMediaDuration();
        setVideoMediaTime(duration);
        state.playheadUnix = state.archiveEnd;
        updateClock();
        renderMarkers();
        return;
      }
      playArchiveAt(Math.max(state.allStart, lastRangeEnd() - 5)).catch((error) =>
        setStatus(error.message || String(error), "error")
      );
    }
  }

  function handleDocumentKeyboard(event) {
    if (event.key === "Escape" && !els.playbackModeMenu?.hidden) {
      event.preventDefault();
      closePlaybackModeMenu();
      return;
    }

    if (event.key === "Escape" && state.fullscreenFallback) {
      event.preventDefault();
      setFullscreenFallback(false);
      return;
    }

    if (keyboardEventFromEditor(event) || event.defaultPrevented) return;
    if (event.key === "ArrowLeft") {
      event.preventDefault();
      guarded(() => seekRelative(-KEYBOARD_SEEK_SECONDS));
    } else if (event.key === "ArrowRight") {
      event.preventDefault();
      guarded(() => seekRelative(KEYBOARD_SEEK_SECONDS));
    }
  }

  function keyboardEventFromEditor(event) {
    const target = event.target;
    if (!target || target === document.body) return false;
    if (target.isContentEditable) return true;
    return ["INPUT", "TEXTAREA", "SELECT", "BUTTON"].includes(target.tagName);
  }

  function panTimeline(direction) {
    if (timelapsePlaybackActive()) return;
    if (state.timelineWindow === "all" || !state.viewStart || !state.viewEnd) return;
    state.liveFollow = false;
    const span = state.viewEnd - state.viewStart;
    const shift = Math.round(span * 0.6 * direction);
    setTimelineView(state.viewStart + shift, span);
    renderTimeline();
  }

  function timelineUnix(event) {
    const rect = els.timeline.getBoundingClientRect();
    const ratio = Math.min(Math.max((event.clientX - rect.left) / Math.max(rect.width, 1), 0), 1);
    return Math.round(state.viewStart + ratio * (state.viewEnd - state.viewStart));
  }

  function timelineSurfaces() {
    return [els.timeline, els.ticks].filter(Boolean);
  }

  function timelineEventSurface(event) {
    const surface = event.currentTarget;
    return surface === els.ticks ? els.ticks : els.timeline;
  }

  function setTimelinePanning(active) {
    for (const surface of timelineSurfaces()) {
      surface.classList.toggle("is-panning", active);
    }
  }

  function lowerTimelineLane(event) {
    const rect = els.timeline.getBoundingClientRect();
    return event.clientY - rect.top >= rect.height * 0.5;
  }

  function seekTimelineAt(event) {
    if (timelapsePlaybackActive()) {
      const unix = timelapseTimelineArchiveTime(timelineUnix(event));
      if (!Number.isFinite(unix)) return;
      setVideoMediaTime(timelapseMediaTimeForArchive(unix));
      state.playheadUnix = unix;
      updateClock();
      renderMarkers();
      restorePlaybackStatus();
      return;
    }
    const unix = timelineUnix(event);
    const target = availableArchiveTime(unix);
    if (!target) return;
    playArchiveAt(target).catch((error) => setStatus(error.message || String(error), "error"));
  }

  function normalizedWheelDelta(event) {
    if (event.deltaMode === 1) return event.deltaY * 16;
    if (event.deltaMode === 2) return event.deltaY * 240;
    return event.deltaY;
  }

  function updateTimelineTooltip(event, unix) {
    const rect = els.timeline.getBoundingClientRect();
    const x = Math.min(Math.max(event.clientX - rect.left, 0), rect.width);
    if (timelapsePlaybackActive()) {
      const targetUnix = timelapseTimelineArchiveTime(Number.isFinite(unix) ? unix : timelineUnix(event));
      els.tooltip.style.left = `${x}px`;
      els.tooltip.textContent = Number.isFinite(targetUnix)
        ? formatTimelapseArchiveTooltip(targetUnix)
        : "Timelapse";
      els.tooltip.classList.add("is-visible");
      return;
    }
    const available = availableArchiveTime(unix);
    els.tooltip.style.left = `${x}px`;
    els.tooltip.textContent = available ? formatDateTime(available) : "нет записи";
    els.tooltip.classList.add("is-visible");
  }

  function updateSelectionTooltip(event, unix) {
    const rect = els.timeline.getBoundingClientRect();
    const x = Math.min(Math.max(event.clientX - rect.left, 0), rect.width);
    els.tooltip.style.left = `${x}px`;
    els.tooltip.textContent = formatDateTime(unix);
    els.tooltip.classList.add("is-visible");
  }

  function hideTimelineTooltip() {
    els.tooltip.classList.remove("is-visible");
  }

  function availableArchiveTime(unix, ranges = state.ranges) {
    const sourceRanges = Array.isArray(ranges) ? ranges : state.ranges;
    const exact = findRange(unix, sourceRanges);
    if (exact) return Math.max(exact.from, Math.min(unix, exact.from + exact.duration - 1));

    let nearest = null;
    let nearestDistance = Infinity;
    for (const range of sourceRanges || []) {
      const startDistance = Math.abs(unix - range.from);
      if (startDistance < nearestDistance) {
        nearest = range.from;
        nearestDistance = startDistance;
      }
      const end = range.from + range.duration - 1;
      const endDistance = Math.abs(unix - end);
      if (endDistance < nearestDistance) {
        nearest = end;
        nearestDistance = endDistance;
      }
    }

    return nearest;
  }

  function availableExactArchiveTime(unix, ranges) {
    const sourceRanges = Array.isArray(ranges) ? ranges : [];
    const range = findRange(unix, sourceRanges);
    if (!range) return null;
    return Math.max(range.from, Math.min(unix, range.from + range.duration - 1));
  }

  function findRange(unix, ranges = state.ranges) {
    const sourceRanges = Array.isArray(ranges) ? ranges : state.ranges;
    return (sourceRanges || []).find((range) => unix >= range.from && unix < range.from + range.duration) || null;
  }

  function nextArchiveRange(unix) {
    return state.ranges.find((range) => range.from >= unix) || null;
  }

  function ensurePlayheadVisible(unix) {
    if (!state.viewStart || !state.viewEnd || (unix >= state.viewStart && unix <= state.viewEnd)) return;
    if (state.timelineWindow === "all") return;
    setFixedViewAround(unix);
    renderTimeline();
  }

  function openMp4Archive() {
    if (!state.dvrEnabled) return;
    const bounds = downloadBounds();
    if (!bounds) throw new Error("Нет диапазона для MP4");
    const prefix = timelapsePlaybackActive() ? "timelapse" : "archive";
    const path = `/${encodeURIComponent(state.cameraName)}/${prefix}-${bounds.start}-${bounds.duration}.mp4`;
    const link = document.createElement("a");
    link.href = withPlaybackToken(path);
    link.download = mp4ArchiveFilename(prefix, bounds);
    link.rel = "noopener";
    link.style.display = "none";
    document.body.appendChild(link);
    link.click();
    link.remove();
  }

  function mp4ArchiveFilename(prefix, bounds) {
    const safeCameraName = String(state.cameraName || "archive").replace(/[^A-Za-z0-9._-]+/g, "_");
    if (prefix === "timelapse") {
      return `${safeCameraName}-timelapse-${bounds.start}-${bounds.duration}.mp4`;
    }
    return `${safeCameraName}-${bounds.start}-${bounds.duration}.mp4`;
  }

  function downloadBounds() {
    if (timelapsePlaybackActive()) {
      return normalizeExportBounds(state.archiveStart, state.archiveEnd);
    }

    const selectionBounds = currentExportBounds();
    if (selectionBounds) return selectionBounds;

    const last = state.ranges[state.ranges.length - 1];
    if (!last) return null;
    const end = last.from + last.duration;
    return normalizeExportBounds(Math.max(last.from, end - 900), end);
  }

  function withPlaybackToken(pathOrUrl) {
    if (!state.token) return pathOrUrl;
    const url = new URL(pathOrUrl, window.location.origin);
    url.searchParams.set("token", state.token);
    if (/^https?:\/\//i.test(pathOrUrl)) return url.toString();
    return `${url.pathname}${url.search}${url.hash}`;
  }

  function setStatus(message, type) {
    els.status.textContent = message;
    els.status.classList.toggle("is-live", type === "live");
    els.status.classList.toggle("is-error", type === "error");
    state.playbackLoading = message === "loading";
    updatePlayButton();
    renderPlaybackModeMenu();
  }

  function restorePlaybackStatus() {
    if (state.webrtcContext?.label) {
      setStatus(state.webrtcContext.label, state.webrtcContext.live ? "live" : "");
      return;
    }

    if (state.hlsContext?.label) {
      setStatus(state.hlsContext.label, state.hlsContext.live ? "live" : "");
      return;
    }

    if (state.mode === "live") {
      setStatus("Live", "live");
    } else if (state.mode === "archive" && state.archiveStart) {
      setStatus("Archive", "");
    }
  }

  function updatePlayButton() {
    const disabled = state.playbackLoading;
    const paused = els.video.paused;
    els.playToggle.disabled = disabled;
    els.centerPlay.disabled = disabled;
    els.centerPlay.classList.toggle("is-visible", paused && !disabled);
    els.playToggle.innerHTML = paused
      ? '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 5v14l11-7z" /></svg>'
      : '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 5h4v14H6V5zm8 0h4v14h-4V5z" /></svg>';
  }

  function toggleMute() {
    els.video.muted = !els.video.muted;
    updateMuteButton();
  }

  function updateMuteButton() {
    const muted = els.video.muted;
    const icon = muted
      ? '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9v6h4l5 4V5L8 9H4Zm11.59 3 2.7-2.7 1.41 1.4-2.7 2.71 2.7 2.7-1.41 1.42-2.7-2.71-2.71 2.71-1.41-1.42 2.7-2.7-2.7-2.71 1.41-1.4 2.71 2.7Z" /></svg>'
      : '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9v6h4l5 4V5L8 9H4Zm11.5-1.5a5.5 5.5 0 0 1 0 9v-2.2a3.5 3.5 0 0 0 0-4.6V7.5Z" /></svg>';
    const label = muted ? "Включить звук" : "Отключить звук";

    [els.muteToggle, els.muteOverlayToggle].forEach((button) => {
      if (!button) return;
      button.innerHTML = icon;
      button.setAttribute("aria-label", label);
      button.title = label;
    });
  }

  function toggleExportSelectionMode() {
    setExportSelectionEnabled(!state.exportSelectionEnabled);
    renderTimeline();
  }

  function setExportSelectionEnabled(enabled) {
    state.exportSelectionEnabled = Boolean(enabled && state.dvrEnabled && !timelapsePlaybackActive());
    if (state.exportSelectionEnabled) {
      ensureExportSelection({ preferVisible: true });
    } else {
      state.selectionDrag = null;
      hideTimelineTooltip();
    }
    updateSelectionToggle();
  }

  function updateSelectionToggle() {
    if (!els.selectionToggle) return;
    const enabled = state.dvrEnabled && state.exportSelectionEnabled && !timelapsePlaybackActive();
    els.selectionToggle.disabled = timelapsePlaybackActive();
    els.selectionToggle.classList.toggle("is-active", enabled);
    els.selectionToggle.setAttribute("aria-pressed", enabled ? "true" : "false");
    els.selectionToggle.setAttribute(
      "aria-label",
      enabled ? "Выбор отрезка включён" : "Выбрать отрезок"
    );
    els.selectionToggle.title = enabled ? "Выбор отрезка включён" : "Выбрать отрезок";
  }

  async function toggleArchivePlaybackMode() {
    const target = currentPlaybackUnix();
    state.archivePlaybackMode = state.archivePlaybackMode === "motion" ? "all" : "motion";
    resetMotionPlaybackWindows();
    updateArchivePlaybackToggle();

    if (state.archivePlaybackMode === "motion" && state.mode === "archive") {
      await playArchiveAt(Number.isFinite(target) ? target : state.playheadUnix);
    } else {
      resetMotionArchiveMap();
      if (state.mode === "archive" && Number.isFinite(target)) {
        await playArchiveAt(target, { plainArchive: true, skipMotionAlign: true });
        return;
      }
      restorePlaybackStatus();
    }
  }

  async function toggleTimelapsePlaybackMode() {
    if (!state.dvrEnabled || !timelapseAvailable()) return;

    const active = state.archivePlaybackMode === "timelapse";
    if (active && state.ranges.length === 0) await loadRanges();
    const current = currentPlaybackUnix();
    const target = active
      ? Number.isFinite(current)
        ? availableArchiveTime(current)
        : archiveMenuTarget()
      : null;

    if (active) {
      state.archivePlaybackMode = "all";
      restoreArchiveTimelineView();
    } else {
      enterTimelapsePlaybackMode();
    }
    resetMotionArchiveMap();
    resetMotionPlaybackWindows();
    updateArchivePlaybackToggle();

    if (active && !Number.isFinite(target)) {
      restorePlaybackStatus();
      return;
    }

    if (active) {
      await playArchiveAt(target, { plainArchive: true, skipMotionAlign: true });
    } else {
      await playTimelapseArchiveAt(null, { startAtBeginning: true });
    }
  }

  function updateArchivePlaybackToggle() {
    const baseArchiveMode = state.dvrEnabled && state.mode === "archive";
    const timelapseMode = state.archivePlaybackMode === "timelapse";
    const archiveMode = baseArchiveMode && !timelapseMode;
    const motionMode = state.archivePlaybackMode === "motion";
    els.app?.classList.toggle("is-timelapse-archive", baseArchiveMode && timelapseMode);
    [
      els.selectionToggle,
      els.zoom,
      els.speedSelect,
      els.jumpInput,
      els.jumpButton,
      els.seekBack,
      els.seekForward,
      els.muteToggle,
      els.clock
    ].forEach((element) => {
      if (element) element.hidden = baseArchiveMode && timelapseMode;
    });
    if (els.motionPlaybackToggle) {
      els.motionPlaybackToggle.hidden = !archiveMode;
      els.motionPlaybackToggle.classList.toggle("is-active", motionMode);
      els.motionPlaybackToggle.setAttribute("aria-pressed", motionMode ? "true" : "false");
      els.motionPlaybackToggle.setAttribute(
        "aria-label",
        motionMode ? "Архив: только движение" : "Архив: все"
      );
      els.motionPlaybackToggle.title = motionMode ? "Архив: только движение" : "Архив: все";
      els.motionPlaybackToggle.innerHTML =
        '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M13 3 6 13h5l-1 8 8-11h-5l1-7z" /></svg>';
    }

    if (els.timelapsePlaybackToggle) {
      const showTimelapse = baseArchiveMode && timelapseAvailable();
      els.timelapsePlaybackToggle.hidden = !showTimelapse;
      els.timelapsePlaybackToggle.classList.toggle("is-active", timelapseMode);
      els.timelapsePlaybackToggle.setAttribute("aria-pressed", timelapseMode ? "true" : "false");
      els.timelapsePlaybackToggle.setAttribute(
        "aria-label",
        timelapseMode ? "Timelapse включён" : "Timelapse"
      );
      els.timelapsePlaybackToggle.title = timelapseMode ? "Timelapse включён" : "Timelapse";
    }
  }

  function updateFullscreenButton() {
    const active = fullscreenActive();
    [els.fullscreenButton, els.fullscreenOverlayButton].forEach((button) => {
      if (!button) return;
      button.classList.toggle("is-active", active);
      button.setAttribute("aria-pressed", active ? "true" : "false");
    });
  }

  function handleFullscreenChange() {
    if (!fullscreenElement()) state.fullscreenFallback = false;
    syncFullscreenState();
  }

  function handleVideoFullscreenBegin() {
    state.nativeVideoFullscreen = true;
    updateFullscreenButton();
  }

  function handleVideoFullscreenEnd() {
    state.nativeVideoFullscreen = false;
    updateFullscreenButton();
  }

  function handleStageDoubleClick(event) {
    if (event.target.closest("button, input, select, textarea, a, [role='button']")) return;

    event.preventDefault();
    guarded(toggleFullscreen);
  }

  async function toggleFullscreen() {
    if (fullscreenActive()) return exitFullscreen();

    const request = requestElementFullscreen(els.app);
    if (request.supported) {
      try {
        await request.result;
        syncFullscreenState();
        return;
      } catch (_error) {
        // Mobile WebKit can expose a prefixed API but reject it for embedded pages.
      }
    }

    if (enterNativeVideoFullscreen()) return;
    setFullscreenFallback(true);
  }

  function requestElementFullscreen(element) {
    const method =
      element.requestFullscreen ||
      element.webkitRequestFullscreen ||
      element.mozRequestFullScreen ||
      element.msRequestFullscreen;

    if (typeof method !== "function") return { supported: false, result: null };
    try {
      const result =
        method === element.requestFullscreen
          ? method.call(element, { navigationUI: "hide" })
          : method.call(element);
      return { supported: true, result: Promise.resolve(result) };
    } catch (error) {
      return { supported: true, result: Promise.reject(error) };
    }
  }

  function exitFullscreen() {
    if (state.fullscreenFallback) {
      setFullscreenFallback(false);
      return Promise.resolve();
    }

    if (state.nativeVideoFullscreen && typeof els.video.webkitExitFullscreen === "function") {
      els.video.webkitExitFullscreen();
      return Promise.resolve();
    }

    const method =
      document.exitFullscreen ||
      document.webkitExitFullscreen ||
      document.mozCancelFullScreen ||
      document.msExitFullscreen;

    return typeof method === "function" ? method.call(document) : Promise.resolve();
  }

  function enterNativeVideoFullscreen() {
    if (typeof els.video.webkitEnterFullscreen !== "function") return false;

    try {
      els.video.webkitEnterFullscreen();
      state.nativeVideoFullscreen = true;
      updateFullscreenButton();
      return true;
    } catch (_error) {
      return false;
    }
  }

  function setFullscreenFallback(active) {
    state.fullscreenFallback = Boolean(active);
    document.body.classList.toggle("is-player-fullscreen-fallback", state.fullscreenFallback);
    els.app.classList.toggle("is-fullscreen-fallback", state.fullscreenFallback);
    syncFullscreenState();
  }

  function syncFullscreenState() {
    els.app.classList.toggle("is-fullscreen", appFullscreenActive());
    updateFullscreenButton();
    updateFullscreenControlsVisibility();
    if (fullscreenTouchControlsMode()) {
      showFullscreenControlsTemporarily();
    } else {
      clearFullscreenControlsHideTimer();
    }
  }

  function fullscreenActive() {
    return appFullscreenActive() || state.nativeVideoFullscreen;
  }

  function fullscreenTouchControlsMode() {
    return fullscreenActive() && (state.osdPointerType !== "mouse" || coarsePointerMode());
  }

  function coarsePointerMode() {
    if (typeof window.matchMedia !== "function") return false;
    return window.matchMedia("(hover: none)").matches || window.matchMedia("(pointer: coarse)").matches;
  }

  function appFullscreenActive() {
    const activeElement = fullscreenElement();
    return (
      state.fullscreenFallback ||
      activeElement === els.app ||
      Boolean(activeElement?.contains?.(els.app))
    );
  }

  function fullscreenElement() {
    return (
      document.fullscreenElement ||
      document.webkitFullscreenElement ||
      document.mozFullScreenElement ||
      document.msFullscreenElement ||
      null
    );
  }

  function handleDocumentPointerMove(event) {
    if (event.pointerType && event.pointerType !== "mouse") return;
    state.fullscreenPointerY = event.clientY;
    updateFullscreenControlsVisibility(event.clientY, event.buttons);
  }

  function handleDocumentPointerRelease(event) {
    if (event.pointerType && event.pointerType !== "mouse") return;
    state.fullscreenPointerY = event.clientY;
    updateFullscreenControlsVisibility(event.clientY, 0);
  }

  function updateFullscreenControlsVisibility(pointerY = state.fullscreenPointerY, pointerButtons = 0) {
    if (!fullscreenActive()) {
      els.app.classList.remove("controls-hidden");
      clearFullscreenControlsHideTimer();
      return;
    }

    if (fullscreenTouchControlsMode()) {
      if (fullscreenControlsInteractionActive()) showFullscreenControlsTemporarily();
      return;
    }

    const keepVisible =
      pointerButtons > 0 ||
      state.timelineDrag ||
      state.playheadDrag ||
      state.selectionDrag ||
      pointerInControlsZone(pointerY);

    els.app.classList.toggle("controls-hidden", !keepVisible);
  }

  function pointerInControlsZone(pointerY) {
    if (!Number.isFinite(pointerY)) return true;
    const controlsHeight = Math.max(els.controls.offsetHeight || 0, 56);
    return pointerY >= window.innerHeight - controlsHeight;
  }

  function updateClock() {
    if (timelapsePlaybackActive()) {
      els.clock.textContent = formatMediaClock(currentMediaTimeForPlayback());
      return;
    }
    const unix = currentPlaybackUnix();
    els.clock.textContent = unix ? formatDateTime(unix) : "--:--:--";
  }

  function jumpToInputTime() {
    const unix = fromDatetimeLocal(els.jumpInput.value);
    els.jumpInput.blur();
    els.jumpButton.blur();
    if (!unix) return Promise.resolve();
    return playArchiveAt(unix);
  }

  function updateJumpInput() {
    if (timelapsePlaybackActive()) return;
    const unix = currentPlaybackUnix();
    if (!unix || document.activeElement === els.jumpInput) return;
    els.jumpInput.value = toDatetimeLocal(unix);
  }

  function stopHls(options = {}) {
    clearPlaybackWatchdog();
    resetVideoFrameClock();
    state.hlsContext?.motionArchivePrefetcher?.destroy();
    if (state.hls) {
      state.hls.destroy();
      state.hls = null;
    }
    state.hlsContext = null;
    els.video.pause();
    els.video.removeAttribute("src");
    if (!options.unloading) els.video.load();
  }

  function stopWebRtc(options = {}) {
    clearWebRtcWatchdog();
    const context = state.webrtcContext;
    if (!context) return;
    state.webrtcContext = null;
    context.closed = true;
    resetVideoFrameClock();

    if (context.sessionUrl) {
      fetch(withPlaybackToken(context.sessionUrl), { method: "DELETE", keepalive: true }).catch(() => {});
    }

    if (context.media && typeof context.media.getTracks === "function") {
      context.media.getTracks().forEach((track) => track.stop());
    }

    if (context.pc) {
      try {
        context.pc.close();
      } catch (_error) {
        // Closing an already closed peer connection is harmless.
      }
    }

    if (els.video.srcObject === context.media) {
      els.video.pause();
      els.video.srcObject = null;
      if (!options.unloading) els.video.load();
    }
  }

  function cleanup(options = {}) {
    stopWebRtc(options);
    stopHls(options);
    stopVideoFrameTracking();
    if (state.rangeTimer) window.clearInterval(state.rangeTimer);
    if (state.rangeGrowthTimer) window.clearInterval(state.rangeGrowthTimer);
    if (state.rangesLoadTimer) window.clearTimeout(state.rangesLoadTimer);
    if (state.motionTimer) window.clearInterval(state.motionTimer);
    if (state.motionLoadTimer) window.clearTimeout(state.motionLoadTimer);
    abortMotionTimelineRequest();
    stopMotionArchiveMapRefresh();
    if (state.liveTimer) window.clearInterval(state.liveTimer);
    clearOsdHideTimer();
    state.controlsResizeObserver?.disconnect();
    document.removeEventListener("keydown", handleDocumentKeyboard);
    document.removeEventListener("click", closePlaybackModeMenu);
  }

  function guarded(fn) {
    return Promise.resolve()
      .then(fn)
      .catch((error) => {
        setStatus(error.message || String(error), "error");
      });
  }

  function lastRangeEnd() {
    if (Number.isFinite(state.recordingEnd)) return state.recordingEnd;
    const end = rangeListEnd(state.ranges);
    return Number.isFinite(end) ? end : nowUnix();
  }

  function rangeListEnd(ranges) {
    const last = ranges[ranges.length - 1];
    return last ? last.from + last.duration : null;
  }

  function nowUnix() {
    return Math.floor(Date.now() / 1000);
  }

  function parseRequestTime(value) {
    if (!value) return null;
    const numeric = Number(value);
    if (Number.isFinite(numeric) && numeric > 0) return Math.floor(numeric);
    const parsed = Date.parse(value);
    return Number.isFinite(parsed) ? Math.floor(parsed / 1000) : null;
  }

  function toDatetimeLocal(unix) {
    const date = new Date(unix * 1000);
    const pad = (value) => String(value).padStart(2, "0");
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`;
  }

  function fromDatetimeLocal(value) {
    if (!value) return null;
    const time = new Date(value).getTime();
    return Number.isFinite(time) ? Math.floor(time / 1000) : null;
  }

  function formatDateTime(unix) {
    return new Date(unix * 1000).toLocaleString(currentLocale(), {
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit"
    });
  }

  function formatShortDateTime(unix) {
    return new Date(unix * 1000).toLocaleString(currentLocale(), {
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit"
    });
  }

  function formatHandleTime(unix) {
    return new Date(unix * 1000).toLocaleTimeString(currentLocale(), {
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit"
    });
  }

  function formatDuration(seconds) {
    const total = Math.max(0, Math.floor(seconds));
    const hours = Math.floor(total / 3600);
    const minutes = Math.floor((total % 3600) / 60);
    const secs = total % 60;
    if (hours > 0) return `${hours}h ${String(minutes).padStart(2, "0")}m`;
    if (minutes > 0) return `${minutes}m ${String(secs).padStart(2, "0")}s`;
    return `${secs}s`;
  }

  function formatMediaClock(seconds) {
    const total = Math.max(0, Math.floor(Number(seconds) || 0));
    const hours = Math.floor(total / 3600);
    const minutes = Math.floor((total % 3600) / 60);
    const secs = total % 60;
    if (hours > 0) return `${hours}:${String(minutes).padStart(2, "0")}:${String(secs).padStart(2, "0")}`;
    return `${minutes}:${String(secs).padStart(2, "0")}`;
  }

  function formatTimelapseTooltip(mediaTime) {
    const archiveUnix = timelapseArchiveTimeFromMediaTime(mediaTime);
    if (!Number.isFinite(archiveUnix)) return formatMediaClock(mediaTime);
    return `${formatMediaClock(mediaTime)} · ${formatShortDateTime(archiveUnix)}`;
  }

  function formatTimelapseArchiveTooltip(archiveUnix) {
    const mediaTime = timelapseMediaTimeForArchive(archiveUnix);
    if (!Number.isFinite(mediaTime)) return formatDateTime(archiveUnix);
    return `${formatDateTime(archiveUnix)} · Timelapse ${formatMediaClock(mediaTime)}`;
  }

  function formatTick(unix, span, interval) {
    const options =
      interval < 60
        ? { hour: "2-digit", minute: "2-digit", second: "2-digit" }
        : span > 36 * 3600
        ? { month: "2-digit", day: "2-digit", hour: "2-digit" }
        : { hour: "2-digit", minute: "2-digit" };
    return new Date(unix * 1000).toLocaleString(currentLocale(), options);
  }

  function currentLocale() {
    return window.SesameI18n ? window.SesameI18n.locale() : [];
  }

  init();
})();
