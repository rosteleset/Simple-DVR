(() => {
  const TICK_INTERVALS = [
    1, 2, 5, 10, 15, 30,
    60, 120, 300, 600, 900, 1800,
    3600, 7200, 10_800, 21_600, 43_200, 86_400,
    172_800, 604_800, 2_592_000
  ];
  const MIN_TICK_SPACING_PX = 118;
  const MIN_BAR_PERCENT = 0.18;

  function renderIntervalTimeline(container, options = {}) {
    if (!container) return;
    container.innerHTML = "";

    const start = finiteNumber(options.start);
    const end = finiteNumber(options.end);
    const lanes = Array.isArray(options.lanes) ? options.lanes : [];
    if (start == null || end == null || end <= start || lanes.length === 0) {
      container.appendChild(emptyTimeline(options.emptyText || "Интервалов нет"));
      return;
    }

    const span = end - start;
    const root = document.createElement("div");
    root.className = "interval-timeline";
    root.style.setProperty("--interval-timeline-lanes", String(lanes.length));

    const head = document.createElement("div");
    head.className = "interval-timeline-head";
    head.textContent = options.label || `${formatDateTime(start)} - ${formatDateTime(end)}`;
    root.appendChild(head);

    const body = document.createElement("div");
    body.className = "interval-timeline-body";

    const labels = document.createElement("div");
    labels.className = "interval-timeline-labels";

    const tracks = document.createElement("div");
    tracks.className = "interval-timeline-tracks";
    tracks.appendChild(renderTicks(start, end, container.clientWidth || 720));

    for (const lane of lanes) {
      labels.appendChild(laneLabel(lane));
      tracks.appendChild(laneTrack(lane, start, end, span));
    }

    body.append(labels, tracks);
    root.appendChild(body);
    container.appendChild(root);
  }

  function laneLabel(lane) {
    const label = document.createElement("div");
    label.className = "interval-timeline-lane-label";
    label.textContent = lane.label || lane.id || "";
    if (lane.title) label.title = lane.title;
    return label;
  }

  function laneTrack(lane, start, end, span) {
    const track = document.createElement("div");
    track.className = `interval-timeline-lane${lane.id ? ` is-${cssToken(lane.id)}` : ""}`;
    const intervals = normalizeIntervals(lane.intervals, start, end);

    if (intervals.length === 0) {
      const empty = document.createElement("span");
      empty.className = "interval-timeline-empty";
      empty.textContent = lane.emptyText || "нет интервалов";
      track.appendChild(empty);
      return track;
    }

    for (const interval of intervals) {
      const bar = document.createElement("span");
      bar.className = `interval-timeline-bar${lane.id ? ` is-${cssToken(lane.id)}` : ""}${interval.className ? ` ${interval.className}` : ""}`;
      bar.style.left = `${((interval.start - start) / span) * 100}%`;
      bar.style.width = `${Math.max(((interval.end - interval.start) / span) * 100, MIN_BAR_PERCENT)}%`;
      bar.title = interval.title || `${formatDateTime(interval.start)} - ${formatDateTime(interval.end)}`;
      bar.setAttribute("aria-label", bar.title);
      track.appendChild(bar);
    }

    return track;
  }

  function renderTicks(start, end, width) {
    const span = end - start;
    const layer = document.createElement("div");
    layer.className = "interval-timeline-ticks";
    const interval = tickInterval(span, width);
    const ticks = [{ unix: start, left: 0, position: "start" }];
    const first = Math.ceil(start / interval) * interval;

    for (let unix = first; unix < end; unix += interval) {
      const left = ((unix - start) / span) * 100;
      if (left > 6 && left < 94) ticks.push({ unix, left, position: "middle" });
    }

    ticks.push({ unix: end, left: 100, position: "end" });
    for (const tick of ticks) {
      layer.appendChild(tickElement(tick, span, interval));
    }
    return layer;
  }

  function tickElement(tick, span, interval) {
    const item = document.createElement("span");
    item.className = `interval-timeline-tick is-${tick.position}`;
    item.style.left = `${tick.left}%`;

    const label = document.createElement("span");
    label.className = "interval-timeline-tick-label";
    label.textContent = formatTick(tick.unix, span, interval);
    item.appendChild(label);
    return item;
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

  function tickInterval(span, width) {
    const secondsPerPixel = span / Math.max(width, 1);
    const minInterval = secondsPerPixel * MIN_TICK_SPACING_PX;
    return TICK_INTERVALS.find((interval) => interval >= minInterval) || TICK_INTERVALS[TICK_INTERVALS.length - 1];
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

  function cssToken(value) {
    return String(value).trim().toLowerCase().replace(/[^a-z0-9_-]+/g, "-");
  }

  window.SimpleDvrTimeline = {
    renderIntervalTimeline,
    normalizeIntervals,
    mergeIntervals,
    intervalBounds
  };
})();
