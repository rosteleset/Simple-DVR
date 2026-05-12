(() => {
  const TICK_INTERVALS = [
    1, 2, 5, 10, 15, 30,
    60, 120, 300, 600, 900, 1800,
    3600, 7200, 10_800, 21_600, 43_200, 86_400,
    172_800, 604_800, 2_592_000
  ];
  const DEFAULT_WINDOWS = [3600, 21_600, 86_400, 604_800];
  const MIN_TICK_SPACING_PX = 118;
  const MIN_BAR_PERCENT = 0.18;
  const MIN_WINDOW_SECONDS = 60;
  const DRAG_THRESHOLD_PX = 4;
  const LANE_TOP = 30;
  const LANE_ROW_HEIGHT = 24;
  const LANE_BAR_HEIGHT = 10;
  const LANE_BOTTOM_PADDING = 14;

  function timelineTr(key, fallback, params = {}) {
    const source = String(key == null ? "" : key);
    const translated = window.SesameI18n ? window.SesameI18n.t(source, params) : source;
    if (translated !== source) return translated;

    let value = fallback == null ? source : String(fallback);
    Object.entries(params || {}).forEach(([name, replacement]) => {
      value = value.replaceAll(`{${name}}`, String(replacement));
    });
    return value;
  }

  function renderIntervalTimeline(container, options = {}) {
    if (!container) return;
    container.innerHTML = "";

    const fullStart = finiteNumber(options.start);
    const fullEnd = finiteNumber(options.end);
    const lanes = Array.isArray(options.lanes) ? options.lanes : [];
    if (fullStart == null || fullEnd == null || fullEnd <= fullStart || lanes.length === 0) {
      container.appendChild(emptyTimeline(options.emptyText || timelineTr("timelineNoIntervals", "Интервалов нет")));
      return;
    }

    let view = normalizeView(
      finiteNumber(options.viewStart),
      finiteNumber(options.viewEnd),
      fullStart,
      fullEnd,
      options.minWindowSeconds
    );
    let selection = normalizeSelection(options.selectionStart, options.selectionEnd, fullStart, fullEnd);
    let mode = options.mode === "select" ? "select" : "pan";
    let drag = null;

    const canvasHeight = LANE_TOP + lanes.length * LANE_ROW_HEIGHT + LANE_BOTTOM_PADDING;
    const root = document.createElement("div");
    root.className = "interval-timeline";
    root.style.setProperty("--interval-timeline-lanes", String(lanes.length));
    root.style.setProperty("--interval-timeline-canvas-height", `${canvasHeight}px`);

    const head = document.createElement("div");
    head.className = "interval-timeline-head";

    const labels = document.createElement("div");
    labels.className = "interval-timeline-head-labels";
    const rangeLabel = document.createElement("div");
    rangeLabel.className = "interval-timeline-range-label";
    const selectionLabel = document.createElement("div");
    selectionLabel.className = "interval-timeline-selection-label";
    labels.append(rangeLabel, selectionLabel);
    head.appendChild(labels);

    const controls = document.createElement("div");
    controls.className = "interval-timeline-controls";
    renderControls(controls, mode, selection, options.windows);
    head.appendChild(controls);

    const body = document.createElement("div");
    body.className = "interval-timeline-body";

    const laneLabels = document.createElement("div");
    laneLabels.className = "interval-timeline-lane-labels";
    for (const lane of lanes) laneLabels.appendChild(laneLabel(lane));

    const canvas = document.createElement("div");
    canvas.className = `interval-timeline-canvas is-tool-${mode}`;
    canvas.setAttribute("role", "application");
    canvas.setAttribute("tabindex", "0");
    canvas.setAttribute("aria-label", options.ariaLabel || "Timeline");

    const track = document.createElement("div");
    track.className = "interval-timeline-track";

    const selectionLayer = document.createElement("div");
    selectionLayer.className = "interval-timeline-selection";
    const selectionDuration = document.createElement("span");
    selectionDuration.className = "interval-timeline-selection-duration";
    selectionLayer.appendChild(selectionDuration);

    const startHandle = selectionHandle("start");
    const endHandle = selectionHandle("end");
    const tooltip = document.createElement("div");
    tooltip.className = "interval-timeline-tooltip";

    canvas.append(track, selectionLayer, startHandle, endHandle, tooltip);

    const ticks = document.createElement("div");
    ticks.className = "interval-timeline-ticks";

    body.append(laneLabels, canvas);
    root.append(head, body, ticks);
    container.appendChild(root);

    draw();
    bindControls(controls);
    bindCanvas();
    bindSelectionHandle(startHandle, "start");
    bindSelectionHandle(endHandle, "end");

    function draw() {
      const span = view.end - view.start;
      const width = Math.max(canvas.clientWidth || container.clientWidth || 720, 1);
      const now = finiteNumber(options.now);
      const viewLabel = `${formatShortDateTime(view.start)} - ${formatShortDateTime(view.end)}`;
      rangeLabel.textContent = options.label ? `${options.label} · ${viewLabel}` : viewLabel;
      selectionLabel.textContent = selectionText(selection);
      canvas.className = `interval-timeline-canvas is-tool-${mode}${drag && drag.type === "pan" ? " is-panning" : ""}`;
      track.innerHTML = "";
      ticks.innerHTML = "";

      renderTrackGrid(track, view.start, view.end, span, width, canvasHeight);
      renderFutureArea(track, view.start, view.end, span, canvasHeight, now);
      for (const [index, lane] of lanes.entries()) {
        renderLaneLine(track, index);
        renderLaneBars(track, lane, index, view.start, view.end, span);
      }
      renderBottomTicks(ticks, view.start, view.end, span, width);
      updateSelectionOverlay();
      updateControlState();
    }

    function renderFutureArea(parent, start, end, span, height, now) {
      if (!Number.isFinite(now) || end <= now) return;

      const futureStart = Math.max(start, now);
      const width = end - futureStart;
      if (width <= 0) return;

      const area = document.createElement("span");
      area.className = "interval-timeline-future";
      area.style.left = `${((futureStart - start) / span) * 100}%`;
      area.style.width = `${(width / span) * 100}%`;
      area.style.height = `${height}px`;
      parent.appendChild(area);

      if (now >= start && now <= end) {
        const marker = document.createElement("span");
        marker.className = "interval-timeline-now";
        marker.style.left = `${((now - start) / span) * 100}%`;
        marker.style.height = `${height}px`;
        marker.title = timelineTr("timelineNowTitle", "Сейчас: {time}", { time: formatDateTime(now) });
        parent.appendChild(marker);
      }
    }

    function renderLaneBars(parent, lane, laneIndex, start, end, span) {
      const intervals = normalizeIntervals(lane.intervals, start, end);
      const top = laneTop(laneIndex);

      if (intervals.length === 0 && lane.emptyText) {
        const empty = document.createElement("span");
        empty.className = "interval-timeline-empty";
        empty.style.top = `${top + LANE_BAR_HEIGHT / 2}px`;
        empty.textContent = lane.emptyText;
        parent.appendChild(empty);
        return;
      }

      for (const interval of intervals) {
        const bar = document.createElement("span");
        bar.className = `interval-timeline-bar${lane.id ? ` is-${cssToken(lane.id)}` : ""}${interval.className ? ` ${interval.className}` : ""}`;
        bar.style.top = `${top}px`;
        bar.style.left = `${((interval.start - start) / span) * 100}%`;
        bar.style.width = `${Math.max(((interval.end - interval.start) / span) * 100, MIN_BAR_PERCENT)}%`;
        bar.title = interval.title || `${formatDateTime(interval.start)} - ${formatDateTime(interval.end)}`;
        bar.setAttribute("aria-label", bar.title);
        parent.appendChild(bar);
      }
    }

    function renderTrackGrid(parent, start, end, span, width, height) {
      const interval = tickInterval(span, width);
      const minorInterval = interval / 5;
      if (Number.isFinite(minorInterval) && minorInterval > 0) {
        const firstMinor = Math.ceil(start / minorInterval) * minorInterval;
        const maxMinorTicks = Math.ceil(width / 14) + 10;
        let rendered = 0;

        for (let unix = firstMinor; unix <= end && rendered < maxMinorTicks; unix += minorInterval) {
          const majorRatio = unix / interval;
          if (Math.abs(majorRatio - Math.round(majorRatio)) < 0.001) continue;
          const ratio = (unix - start) / span;
          if (ratio < -0.02 || ratio > 1.02) continue;
          const tick = document.createElement("span");
          tick.className = "interval-timeline-minor-tick";
          tick.style.left = `${ratio * 100}%`;
          tick.style.height = `${height}px`;
          parent.appendChild(tick);
          rendered += 1;
        }
      }

      const firstTick = Math.ceil(start / interval) * interval;
      const maxTicks = Math.ceil(width / Math.max(MIN_TICK_SPACING_PX * 0.5, 1)) + 4;
      let rendered = 0;

      for (let unix = firstTick; unix <= end && rendered < maxTicks; unix += interval) {
        const ratio = (unix - start) / span;
        if (ratio < -0.02 || ratio > 1.02) continue;
        const tick = document.createElement("span");
        tick.className = "interval-timeline-track-tick";
        tick.style.left = `${ratio * 100}%`;
        tick.style.height = `${height}px`;
        parent.appendChild(tick);
        rendered += 1;
      }
    }

    function renderLaneLine(parent, laneIndex) {
      const line = document.createElement("span");
      line.className = "interval-timeline-lane-line";
      line.style.top = `${laneTop(laneIndex) + LANE_BAR_HEIGHT / 2}px`;
      parent.appendChild(line);
    }

    function renderBottomTicks(parent, start, end, span, width) {
      const interval = tickInterval(span, width);
      const firstTick = Math.ceil(start / interval) * interval;
      const maxTicks = Math.ceil(width / Math.max(MIN_TICK_SPACING_PX * 0.5, 1)) + 4;
      let rendered = 0;

      for (let unix = firstTick; unix <= end && rendered < maxTicks; unix += interval) {
        const ratio = (unix - start) / span;
        if (ratio < -0.02 || ratio > 1.02) continue;
        const tick = document.createElement("span");
        tick.className = "interval-timeline-tick";
        tick.style.left = `${ratio * 100}%`;
        tick.textContent = formatTick(unix, span, interval);
        parent.appendChild(tick);
        rendered += 1;
      }
    }

    function updateSelectionOverlay() {
      if (!selection) {
        selectionLayer.classList.remove("is-visible");
        startHandle.classList.remove("is-visible");
        endHandle.classList.remove("is-visible");
        selectionDuration.classList.remove("is-visible");
        selectionDuration.textContent = "";
        return;
      }

      const visibleStart = Math.max(selection.start, view.start);
      const visibleEnd = Math.min(selection.end, view.end);
      const visible = visibleEnd > visibleStart;
      const span = view.end - view.start;

      if (visible) {
        selectionLayer.style.left = `${((visibleStart - view.start) / span) * 100}%`;
        selectionLayer.style.width = `${Math.max(((visibleEnd - visibleStart) / span) * 100, MIN_BAR_PERCENT)}%`;
        selectionLayer.classList.add("is-visible");
        renderSelectionDuration(visibleStart, visibleEnd, span);
      } else {
        selectionLayer.classList.remove("is-visible");
        selectionDuration.classList.remove("is-visible");
      }

      positionSelectionHandle(startHandle, selection.start, timelineTr("timelineFilterStartTitle", "Начало фильтра: {time}", { time: formatDateTime(selection.start) }));
      positionSelectionHandle(endHandle, selection.end, timelineTr("timelineFilterEndTitle", "Конец фильтра: {time}", { time: formatDateTime(selection.end) }));
    }

    function renderSelectionDuration(visibleStart, visibleEnd, span) {
      const fullyVisible = selection.start >= view.start && selection.end <= view.end;
      const widthPx = canvas.clientWidth * ((visibleEnd - visibleStart) / span);
      const label = formatDuration(selection.end - selection.start);
      const minWidth = Math.max(74, label.length * 7 + 18);

      if (fullyVisible && widthPx >= minWidth) {
        selectionDuration.textContent = label;
        selectionDuration.classList.add("is-visible");
      } else {
        selectionDuration.textContent = "";
        selectionDuration.classList.remove("is-visible");
      }
    }

    function positionSelectionHandle(handle, unix, title) {
      if (unix == null || unix < view.start || unix > view.end) {
        handle.classList.remove("is-visible");
        return;
      }

      const ratio = (unix - view.start) / (view.end - view.start);
      handle.style.left = `${ratio * 100}%`;
      handle.title = title;
      handle.querySelector(".interval-timeline-handle-time").textContent = formatHandleTime(unix);
      handle.classList.add("is-visible");
    }

    function bindControls(element) {
      element.addEventListener("click", (event) => {
        const button = event.target.closest("[data-timeline-action], [data-timeline-window], [data-timeline-tool]");
        if (!button) return;
        event.preventDefault();

        const tool = button.dataset.timelineTool;
        if (tool) {
          mode = tool === "select" ? "select" : "pan";
          call(options.onModeChange, mode);
          draw();
          return;
        }

        const windowValue = button.dataset.timelineWindow;
        if (windowValue) {
          setWindow(windowValue);
          emitViewChange();
          draw();
          return;
        }

        switch (button.dataset.timelineAction) {
          case "pan-left":
            pan(-1);
            emitViewChange();
            draw();
            break;
          case "pan-right":
            pan(1);
            emitViewChange();
            draw();
            break;
          case "zoom-in":
            zoom(0.5);
            emitViewChange();
            draw();
            break;
          case "zoom-out":
            zoom(2);
            emitViewChange();
            draw();
            break;
          case "reset":
            view = { start: fullStart, end: fullEnd };
            emitViewChange();
            draw();
            break;
          case "clear-selection":
            selection = null;
            call(options.onSelectionChange, null);
            draw();
            break;
        }
      });
    }

    function bindCanvas() {
      canvas.addEventListener("pointerdown", handlePointerDown);
      canvas.addEventListener("pointermove", handlePointerMove);
      canvas.addEventListener("pointerup", handlePointerUp);
      canvas.addEventListener("pointercancel", cancelDrag);
      canvas.addEventListener("lostpointercapture", cancelDrag);
      canvas.addEventListener("pointerleave", () => {
        if (!drag) hideTooltip();
      });
      canvas.addEventListener("wheel", handleWheel, { passive: false });
      canvas.addEventListener("keydown", handleKeyboard);
    }

    function bindSelectionHandle(handle, side) {
      handle.addEventListener("pointerdown", (event) => {
        if (!selection || event.pointerType === "mouse" && event.button !== 0) return;
        event.preventDefault();
        event.stopPropagation();
        handle.setPointerCapture(event.pointerId);
        const grabbedUnix = side === "start" ? selection.start : selection.end;
        const grabOffset = grabbedUnix - timelineUnix(event);

        const move = (moveEvent) => {
          moveEvent.preventDefault();
          updateSelectionSide(side, timelineUnix(moveEvent) + grabOffset);
          updateTooltip(moveEvent, side === "start" ? selection.start : selection.end);
        };
        const done = (doneEvent) => {
          doneEvent.preventDefault();
          hideTooltip();
          if (handle.hasPointerCapture(event.pointerId)) {
            handle.releasePointerCapture(event.pointerId);
          }
          handle.removeEventListener("pointermove", move);
          handle.removeEventListener("pointerup", done);
          handle.removeEventListener("pointercancel", done);
          call(options.onSelectionChange, selection);
        };

        handle.addEventListener("pointermove", move);
        handle.addEventListener("pointerup", done);
        handle.addEventListener("pointercancel", done);
        move(event);
      });

      handle.addEventListener("keydown", (event) => {
        if (!selection) return;
        const step = event.shiftKey ? 300 : 30;
        if (event.key === "ArrowLeft") {
          event.preventDefault();
          updateSelectionSide(side, (side === "start" ? selection.start : selection.end) - step);
          call(options.onSelectionChange, selection);
        } else if (event.key === "ArrowRight") {
          event.preventDefault();
          updateSelectionSide(side, (side === "start" ? selection.start : selection.end) + step);
          call(options.onSelectionChange, selection);
        }
      });
    }

    function updateSelectionSide(side, unix) {
      const value = clamp(Math.round(unix), fullStart, fullEnd);
      if (side === "start") {
        selection = normalizeSelection(Math.min(value, selection.end - 1), selection.end, fullStart, fullEnd);
      } else {
        selection = normalizeSelection(selection.start, Math.max(value, selection.start + 1), fullStart, fullEnd);
      }
      updateSelectionOverlay();
      selectionLabel.textContent = selectionText(selection);
      updateControlState();
    }

    function handlePointerDown(event) {
      if (event.pointerType === "mouse" && event.button !== 0) return;
      if (event.target.closest(".interval-timeline-handle")) return;
      event.preventDefault();
      canvas.setPointerCapture(event.pointerId);
      const unix = timelineUnix(event);
      drag = {
        type: mode,
        pointerId: event.pointerId,
        startX: event.clientX,
        startY: event.clientY,
        unix,
        viewStart: view.start,
        viewEnd: view.end,
        moved: false,
        pendingSelection: null
      };
      if (mode === "select") {
        selection = { start: unix, end: unix + 1 };
        updateSelectionOverlay();
      }
      updateTooltip(event, unix);
      draw();
    }

    function handlePointerMove(event) {
      if (drag && drag.pointerId === event.pointerId) {
        event.preventDefault();
        handleDragMove(event);
        return;
      }
      updateTooltip(event, timelineUnix(event));
    }

    function handleDragMove(event) {
      const distance = Math.hypot(event.clientX - drag.startX, event.clientY - drag.startY);
      if (!drag.moved && distance >= DRAG_THRESHOLD_PX) drag.moved = true;

      if (drag.type === "pan") {
        if (drag.moved) {
          const rect = canvas.getBoundingClientRect();
          const span = drag.viewEnd - drag.viewStart;
          const shift = ((drag.startX - event.clientX) / Math.max(rect.width, 1)) * span;
          view = clampView(drag.viewStart + shift, span, fullStart, fullEnd, options.minWindowSeconds);
          draw();
        }
        updateTooltip(event, timelineUnix(event));
        return;
      }

      const unix = timelineUnix(event);
      const start = Math.min(drag.unix, unix);
      const end = Math.max(drag.unix, unix);
      selection = normalizeSelection(start, Math.max(end, start + 1), fullStart, fullEnd);
      updateSelectionOverlay();
      updateTooltip(event, unix);
    }

    function handlePointerUp(event) {
      if (!drag || drag.pointerId !== event.pointerId) return;
      event.preventDefault();
      const completed = drag;
      drag = null;
      if (canvas.hasPointerCapture(event.pointerId)) {
        canvas.releasePointerCapture(event.pointerId);
      }
      hideTooltip();

      if (completed.type === "pan") {
        emitViewChange();
      } else if (completed.moved && selection) {
        call(options.onSelectionChange, selection);
      } else if (!completed.moved) {
        selection = normalizeSelection(options.selectionStart, options.selectionEnd, fullStart, fullEnd);
      }
      draw();
    }

    function cancelDrag(event) {
      if (event && drag && event.pointerId !== drag.pointerId) return;
      const cancelled = drag;
      drag = null;
      hideTooltip();
      if (cancelled && cancelled.type === "select") {
        selection = normalizeSelection(options.selectionStart, options.selectionEnd, fullStart, fullEnd);
      }
      draw();
    }

    function handleWheel(event) {
      event.preventDefault();
      const rect = canvas.getBoundingClientRect();
      const ratio = clamp((event.clientX - rect.left) / Math.max(rect.width, 1), 0, 1);
      const anchor = view.start + (view.end - view.start) * ratio;
      const deltaY = normalizedWheelDelta(event);
      const factor = Math.exp(clamp(deltaY, -600, 600) * 0.0015);
      setViewAnchored(anchor, (view.end - view.start) * factor, ratio);
      emitViewChange();
      draw();
      updateTooltip(event, timelineUnix(event));
    }

    function handleKeyboard(event) {
      if (event.key === "ArrowLeft") {
        event.preventDefault();
        pan(-1);
        emitViewChange();
        draw();
      } else if (event.key === "ArrowRight") {
        event.preventDefault();
        pan(1);
        emitViewChange();
        draw();
      } else if (event.key === "+" || event.key === "=") {
        event.preventDefault();
        zoom(0.5);
        emitViewChange();
        draw();
      } else if (event.key === "-") {
        event.preventDefault();
        zoom(2);
        emitViewChange();
        draw();
      } else if (event.key === "Home") {
        event.preventDefault();
        view = { start: fullStart, end: Math.min(fullEnd, fullStart + (view.end - view.start)) };
        emitViewChange();
        draw();
      } else if (event.key === "End") {
        event.preventDefault();
        view = { start: Math.max(fullStart, fullEnd - (view.end - view.start)), end: fullEnd };
        emitViewChange();
        draw();
      }
    }

    function setWindow(value) {
      if (value === "all") {
        view = { start: fullStart, end: fullEnd };
        return;
      }

      const span = Number(value);
      if (!Number.isFinite(span) || span <= 0) return;
      const center = selection ? (selection.start + selection.end) / 2 : view.start + (view.end - view.start) / 2;
      setViewAnchored(center, span, 0.5);
    }

    function pan(direction) {
      const span = view.end - view.start;
      const shift = Math.round(span * 0.6 * direction);
      view = clampView(view.start + shift, span, fullStart, fullEnd, options.minWindowSeconds);
    }

    function zoom(factor) {
      const anchor = selection ? (selection.start + selection.end) / 2 : view.start + (view.end - view.start) / 2;
      const ratio = clamp((anchor - view.start) / (view.end - view.start), 0, 1);
      setViewAnchored(anchor, (view.end - view.start) * factor, ratio);
    }

    function setViewAnchored(anchor, span, ratio) {
      const safeRatio = clamp(ratio, 0, 1);
      const maxSpan = fullEnd - fullStart;
      const minSpan = Math.min(maxSpan, finiteNumber(options.minWindowSeconds) || MIN_WINDOW_SECONDS);
      const safeSpan = clamp(Math.round(span), minSpan, maxSpan);
      view = clampView(Math.round(anchor - safeSpan * safeRatio), safeSpan, fullStart, fullEnd, options.minWindowSeconds);
    }

    function emitViewChange() {
      call(options.onViewChange, { start: Math.round(view.start), end: Math.round(view.end) });
    }

    function updateControlState() {
      controls.querySelectorAll("[data-timeline-tool]").forEach((button) => {
        button.classList.toggle("is-active", button.dataset.timelineTool === mode);
      });
      controls.querySelectorAll("[data-timeline-window]").forEach((button) => {
        const value = button.dataset.timelineWindow;
        const span = Math.round(view.end - view.start);
        button.classList.toggle("is-active", value === "all"
          ? span >= Math.round(fullEnd - fullStart) - 1
          : Math.abs(span - Number(value)) <= Math.max(2, Number(value) * 0.02));
      });
      const clearButton = controls.querySelector('[data-timeline-action="clear-selection"]');
      if (clearButton) clearButton.disabled = !selection;
    }

    function updateTooltip(event, unix) {
      const rect = canvas.getBoundingClientRect();
      const ratio = clamp((event.clientX - rect.left) / Math.max(rect.width, 1), 0, 1);
      tooltip.style.left = `${ratio * 100}%`;
      tooltip.textContent = formatDateTime(unix);
      tooltip.classList.add("is-visible");
    }

    function hideTooltip() {
      tooltip.classList.remove("is-visible");
    }

    function timelineUnix(event) {
      const rect = canvas.getBoundingClientRect();
      const ratio = clamp((event.clientX - rect.left) / Math.max(rect.width, 1), 0, 1);
      return Math.round(view.start + ratio * (view.end - view.start));
    }
  }

  function renderControls(container, mode, selection, windows) {
    const controls = [
      { tool: "pan", text: "↔", title: timelineTr("timelinePanTool", "Перемещение по шкале") },
      { tool: "select", text: "▭", title: timelineTr("timelineSelectTool", "Выделить интервал для фильтра") },
      { action: "pan-left", text: "‹", title: timelineTr("timelinePanLeft", "Сдвинуть шкалу влево") },
      { action: "zoom-out", text: "-", title: timelineTr("timelineZoomOut", "Уменьшить масштаб") },
      { action: "zoom-in", text: "+", title: timelineTr("timelineZoomIn", "Увеличить масштаб") },
      { action: "pan-right", text: "›", title: timelineTr("timelinePanRight", "Сдвинуть шкалу вправо") }
    ];

    for (const item of controls) {
      const button = timelineButton(item.text, item.title);
      if (item.tool) {
        button.dataset.timelineTool = item.tool;
        button.classList.toggle("is-active", item.tool === mode);
      } else {
        button.dataset.timelineAction = item.action;
      }
      container.appendChild(button);
    }

    const divider = document.createElement("span");
    divider.className = "interval-timeline-control-divider";
    container.appendChild(divider);

    for (const value of Array.isArray(windows) && windows.length > 0 ? windows : DEFAULT_WINDOWS) {
      const button = timelineButton(windowLabel(value), windowTitle(value));
      button.dataset.timelineWindow = String(value);
      container.appendChild(button);
    }

    const reset = timelineButton(timelineTr("all", "Все"), timelineTr("timelineShowFullRange", "Показать весь диапазон"));
    reset.dataset.timelineAction = "reset";
    container.appendChild(reset);

    const clear = timelineButton("×", timelineTr("timelineClearFilter", "Сбросить фильтр"));
    clear.classList.add("is-clear-selection");
    clear.dataset.timelineAction = "clear-selection";
    clear.disabled = !selection;
    container.appendChild(clear);
  }

  function timelineButton(text, title) {
    const button = document.createElement("button");
    button.className = "interval-timeline-button";
    button.type = "button";
    button.textContent = text;
    button.title = title;
    button.setAttribute("aria-label", title);
    return button;
  }

  function selectionHandle(side) {
    const handle = document.createElement("button");
    handle.className = `interval-timeline-handle interval-timeline-handle-${side}`;
    handle.type = "button";
    handle.setAttribute("aria-label", side === "start"
      ? timelineTr("timelineFilterStart", "Начало фильтра")
      : timelineTr("timelineFilterEnd", "Конец фильтра"));
    const label = document.createElement("span");
    label.className = "interval-timeline-handle-time";
    handle.appendChild(label);
    return handle;
  }

  function laneLabel(lane) {
    const label = document.createElement("div");
    label.className = "interval-timeline-lane-label";
    label.textContent = lane.label || lane.id || "";
    if (lane.title) label.title = lane.title;
    return label;
  }

  function laneTop(index) {
    return LANE_TOP + index * LANE_ROW_HEIGHT;
  }

  function normalizeIntervals(intervals, start, end) {
    const normalized = [];
    for (const interval of Array.isArray(intervals) ? intervals : []) {
      const intervalStart = finiteNumber(interval.start);
      const intervalEnd = finiteNumber(interval.end);
      if (intervalStart == null || intervalEnd == null) continue;

      const visibleStart = Math.max(intervalStart, start);
      const visibleEnd = Math.min(intervalEnd, end);
      if (visibleEnd <= visibleStart) continue;
      normalized.push({ ...interval, start: visibleStart, end: visibleEnd });
    }
    return normalized.sort((left, right) => left.start - right.start);
  }

  function mergeIntervals(intervals, gapSeconds = 0) {
    const sorted = normalizeIntervals(intervals, Number.NEGATIVE_INFINITY, Number.POSITIVE_INFINITY);
    const merged = [];

    for (const interval of sorted) {
      const previous = merged[merged.length - 1];
      if (previous && interval.start <= previous.end + gapSeconds) {
        previous.end = Math.max(previous.end, interval.end);
        previous.title = [previous.title, interval.title].filter(Boolean).join("\n");
      } else {
        merged.push({ ...interval });
      }
    }

    return merged;
  }

  function intervalBounds(intervalGroups, paddingSeconds = 0) {
    const values = [];
    for (const intervals of Array.isArray(intervalGroups) ? intervalGroups : []) {
      for (const interval of Array.isArray(intervals) ? intervals : []) {
        const start = finiteNumber(interval.start);
        const end = finiteNumber(interval.end);
        if (start != null) values.push(start);
        if (end != null) values.push(end);
      }
    }
    if (values.length === 0) return null;

    let start = Math.min(...values);
    let end = Math.max(...values);
    if (end <= start) {
      start -= paddingSeconds || 300;
      end += paddingSeconds || 300;
    } else if (paddingSeconds > 0) {
      start -= paddingSeconds;
      end += paddingSeconds;
    }
    return { start, end };
  }

  function normalizeView(start, end, fullStart, fullEnd, minWindowSeconds) {
    if (start == null || end == null || end <= start) return { start: fullStart, end: fullEnd };
    return clampView(start, end - start, fullStart, fullEnd, minWindowSeconds);
  }

  function clampView(start, span, fullStart, fullEnd, minWindowSeconds) {
    const maxSpan = Math.max(1, fullEnd - fullStart);
    const minSpan = Math.min(maxSpan, finiteNumber(minWindowSeconds) || MIN_WINDOW_SECONDS);
    const safeSpan = clamp(Math.round(span), minSpan, maxSpan);
    let viewStart = Math.round(start);
    let viewEnd = viewStart + safeSpan;

    if (viewStart < fullStart) {
      viewStart = fullStart;
      viewEnd = viewStart + safeSpan;
    }

    if (viewEnd > fullEnd) {
      viewEnd = fullEnd;
      viewStart = Math.max(fullStart, viewEnd - safeSpan);
    }

    return { start: viewStart, end: Math.max(viewEnd, viewStart + 1) };
  }

  function normalizeSelection(start, end, fullStart, fullEnd) {
    const selectionStart = finiteNumber(start);
    const selectionEnd = finiteNumber(end);
    if (selectionStart == null || selectionEnd == null) return null;
    const safeStart = clamp(Math.round(Math.min(selectionStart, selectionEnd)), fullStart, fullEnd);
    const safeEnd = clamp(Math.round(Math.max(selectionStart, selectionEnd)), fullStart, fullEnd);
    if (safeEnd <= safeStart) return null;
    return { start: safeStart, end: safeEnd };
  }

  function tickInterval(span, width) {
    const secondsPerPixel = span / Math.max(width, 1);
    const minInterval = secondsPerPixel * MIN_TICK_SPACING_PX;
    return TICK_INTERVALS.find((interval) => interval >= minInterval) || TICK_INTERVALS[TICK_INTERVALS.length - 1];
  }

  function normalizedWheelDelta(event) {
    if (event.deltaMode === WheelEvent.DOM_DELTA_LINE) return event.deltaY * 16;
    if (event.deltaMode === WheelEvent.DOM_DELTA_PAGE) return event.deltaY * 640;
    return event.deltaY;
  }

  function windowLabel(value) {
    if (value === "all") return timelineTr("all", "Все");
    const seconds = Number(value);
    if (seconds >= 604_800 && seconds % 604_800 === 0) return timelineTr("durationWeeksShort", "{count}н", { count: seconds / 604_800 });
    if (seconds >= 86_400 && seconds % 86_400 === 0) return timelineTr("durationDaysShort", "{count}д", { count: seconds / 86_400 });
    if (seconds >= 3600 && seconds % 3600 === 0) return timelineTr("durationHoursShort", "{count}ч", { count: seconds / 3600 });
    if (seconds >= 60 && seconds % 60 === 0) return timelineTr("durationMinutesShort", "{count}м", { count: seconds / 60 });
    return timelineTr("durationSecondsShort", "{count}с", { count: seconds });
  }

  function windowTitle(value) {
    return value === "all"
      ? timelineTr("timelineWholeRange", "Весь диапазон")
      : timelineTr("timelineWindowTitle", "Окно {label}", { label: windowLabel(value) });
  }

  function formatTick(unix, span, interval) {
    const date = new Date(unix * 1000);
    if (span <= 3600) {
      return date.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: interval < 60 ? "2-digit" : undefined });
    }
    if (span <= 172_800) {
      return date.toLocaleString([], { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" });
    }
    return date.toLocaleDateString([], { day: "2-digit", month: "2-digit" });
  }

  function formatDateTime(unix) {
    return new Date(unix * 1000).toLocaleString();
  }

  function formatShortDateTime(unix) {
    return new Date(unix * 1000).toLocaleString([], {
      day: "2-digit",
      month: "2-digit",
      hour: "2-digit",
      minute: "2-digit"
    });
  }

  function formatHandleTime(unix) {
    return new Date(unix * 1000).toLocaleString([], {
      day: "2-digit",
      month: "2-digit",
      hour: "2-digit",
      minute: "2-digit"
    });
  }

  function formatDuration(seconds) {
    const value = Math.max(0, Math.round(Number(seconds) || 0));
    const hours = Math.floor(value / 3600);
    const minutes = Math.floor((value % 3600) / 60);
    const secs = value % 60;
    if (hours > 0) return timelineTr("durationHoursMinutes", "{hours}ч {minutes}м", { hours, minutes: String(minutes).padStart(2, "0") });
    if (minutes > 0) return timelineTr("durationMinutesSeconds", "{minutes}м {seconds}с", { minutes, seconds: String(secs).padStart(2, "0") });
    return timelineTr("durationSecondsShort", "{count}с", { count: secs });
  }

  function selectionText(selection) {
    return selection
      ? timelineTr("timelineFilterSelected", "Фильтр: {start} - {end} ({duration})", {
          start: formatShortDateTime(selection.start),
          end: formatShortDateTime(selection.end),
          duration: formatDuration(selection.end - selection.start)
        })
      : timelineTr("timelineFilterNotSelected", "Фильтр не выбран");
  }

  function emptyTimeline(text) {
    const empty = document.createElement("div");
    empty.className = "interval-timeline-empty-state";
    empty.textContent = text;
    return empty;
  }

  function finiteNumber(value) {
    const number = Number(value);
    return Number.isFinite(number) ? number : null;
  }

  function clamp(value, min, max) {
    return Math.min(Math.max(value, min), max);
  }

  function cssToken(value) {
    return String(value).trim().toLowerCase().replace(/[^a-z0-9_-]+/g, "-");
  }

  function call(callback, value) {
    if (typeof callback === "function") callback(value);
  }

  window.SesameDvrTimeline = {
    renderIntervalTimeline,
    normalizeIntervals,
    mergeIntervals,
    intervalBounds
  };
})();
