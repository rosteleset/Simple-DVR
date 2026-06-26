defmodule SesameDvr.RuntimeTuning do
  @moduledoc false

  alias SesameDvr.EventLogStore
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.ArchiveCatalogQueue
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Retention.IndexMutationQueue
  alias SesameDvr.Retention.Scheduler
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.CameraIndexDirtyJournal
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.VolumeIndexMaterializer

  @originals_key {__MODULE__, :originals}
  @app :sesame_dvr

  @delete_queue_defaults %{
    "enabled" => true,
    "max_active_tasks" => 256,
    "max_active_dirs" => 1,
    "max_active_dirs_per_volume" => 1,
    "max_tasks_per_worker" => 256,
    "max_dirs_per_worker" => 16,
    "max_ops_per_drain" => 5_000,
    "max_dirs_per_drain" => 256,
    "max_drain_ms" => 2_000,
    "drain_interval_ms" => 15_000,
    "fast_drain_pending" => 5_000,
    "fast_drain_interval_ms" => 3_000,
    "max_queued_files" => 0,
    "max_queued_dirs" => 0
  }

  @state_startup_defaults %{
    "retentionScheduler.enabled" => true,
    "archiveIndexQueue.max_segments_per_batch" => 512,
    "archiveIndexQueue.hour_flush_delay_ms" => 0,
    "archiveCatalogQueue.enabled" => true,
    "archiveCatalogQueue.catalog_flush_max_updates" => 1_000,
    "archiveCatalogQueue.catalog_flush_max_cameras" => 25,
    "archiveCatalogQueue.catalog_flush_delay_ms" => 10 * 60 * 1_000,
    "archiveCatalogQueue.catalog_force_flush_ms" => 20 * 60 * 1_000,
    "retentionIndexQueue.flush_delay_ms" => 30_000,
    "retentionIndexQueue.force_flush_ms" => 60_000,
    "cameraIndexMaterializer.enabled" => true,
    "cameraIndexMaterializer.idle_delay_ms" => 5_000,
    "cameraIndexMaterializer.slice_delay_ms" => 250,
    "cameraIndexMaterializer.max_cameras_per_slice" => 100,
    "cameraIndexMaterializer.max_workers" => 12,
    "cameraIndexMaterializer.max_workers_per_volume" => 1,
    "cameraIndexDirtyJournal.flush_interval_ms" => 500,
    "volumeIndexMaterializer.enabled" => true,
    "volumeIndexMaterializer.idle_delay_ms" => 10_000,
    "volumeIndexMaterializer.slice_delay_ms" => 500,
    "volumeIndexMaterializer.max_volumes_per_tick" => 12,
    "volumeIndexMaterializer.max_cameras_per_slice" => 100
  }

  @diagnostics_fields [
    %{
      key: "debug_enabled",
      label: "Debug diagnostics enabled",
      type: :boolean,
      default: false,
      env_name: "SESAME_DVR_DEBUG_ENABLED",
      app_key: :debug_enabled,
      apply: :env
    },
    %{
      key: "event_log_store_enabled",
      label: "Event log store enabled",
      type: :boolean,
      default: true,
      env_name: "SESAME_DVR_EVENT_LOG_STORE_ENABLED",
      app_key: :event_log_store_enabled,
      apply: :app_env
    },
    %{
      key: "ffmpeg_log_store_enabled",
      label: "FFmpeg log store enabled",
      type: :boolean,
      default: true,
      env_name: "SESAME_DVR_FFMPEG_LOG_STORE_ENABLED",
      app_key: :ffmpeg_log_store_enabled,
      apply: :app_env
    }
  ]

  @stream_runtime_fields [
    %{
      key: "stream_bulk_concurrency",
      label: "Stream bulk concurrency",
      type: :integer,
      min: 1,
      default: 20,
      apply: :app_env
    }
  ]

  @native_io_gateway_fields [
    %{
      key: "native_io_gateway_global_max_active_writes",
      label: "Global active permits",
      type: :integer,
      min: 1,
      default: 256,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_ACTIVE_WRITES",
      apply: :env
    },
    %{
      key: "native_io_gateway_volume_max_active_writes",
      label: "Per-volume active permits",
      type: :integer,
      min: 1,
      default: 32,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_ACTIVE_WRITES",
      apply: :env
    },
    %{
      key: "native_io_gateway_global_max_queued",
      label: "Global queued permits",
      type: :integer,
      min: 0,
      default: 0,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED",
      apply: :env
    },
    %{
      key: "native_io_gateway_volume_max_queued",
      label: "Per-volume queued permits",
      type: :integer,
      min: 0,
      default: 0,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED",
      apply: :env
    },
    %{
      key: "native_io_gateway_global_max_queued_bytes",
      label: "Global queued bytes",
      type: :integer,
      min: 0,
      default: 0,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_QUEUED_BYTES",
      apply: :env
    },
    %{
      key: "native_io_gateway_volume_max_queued_bytes",
      label: "Per-volume queued bytes",
      type: :integer,
      min: 0,
      default: 0,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_QUEUED_BYTES",
      apply: :env
    },
    %{
      key: "native_io_gateway_global_max_inflight_bytes",
      label: "Global inflight bytes",
      type: :integer,
      min: 0,
      default: 64 * 1024 * 1024,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_GLOBAL_MAX_INFLIGHT_BYTES",
      apply: :env
    },
    %{
      key: "native_io_gateway_volume_max_inflight_bytes",
      label: "Per-volume inflight bytes",
      type: :integer,
      min: 0,
      default: 8 * 1024 * 1024,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_VOLUME_MAX_INFLIGHT_BYTES",
      apply: :env
    },
    %{
      key: "native_io_gateway_archive_write_weight",
      label: "Archive write weight",
      type: :integer,
      min: 1,
      default: 16,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_WRITE_WEIGHT",
      apply: :env
    },
    %{
      key: "native_io_gateway_archive_commit_weight",
      label: "Archive commit weight",
      type: :integer,
      min: 1,
      default: 4,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_ARCHIVE_COMMIT_WEIGHT",
      apply: :env
    },
    %{
      key: "native_io_gateway_index_write_weight",
      label: "Index write weight",
      type: :integer,
      min: 1,
      default: 3,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_INDEX_WRITE_WEIGHT",
      apply: :env
    },
    %{
      key: "native_io_gateway_delete_file_weight",
      label: "Delete file weight",
      type: :integer,
      min: 1,
      default: 2,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_DELETE_FILE_WEIGHT",
      apply: :env
    },
    %{
      key: "native_io_gateway_delete_dir_weight",
      label: "Delete dir weight",
      type: :integer,
      min: 1,
      default: 1,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_DELETE_DIR_WEIGHT",
      apply: :env
    },
    %{
      key: "native_io_gateway_repair_background_weight",
      label: "Repair/background weight",
      type: :integer,
      min: 1,
      default: 1,
      env_name: "SESAME_DVR_NATIVE_IO_GATEWAY_REPAIR_BACKGROUND_WEIGHT",
      apply: :env
    }
  ]

  @direct_archive_fields [
    %{
      key: "direct_archive_video_timeline_repair_mode",
      label: "Video timeline repair mode",
      type: :enum,
      values: ["auto", "always", "off"],
      default: "auto",
      env_name: "SESAME_DVR_DIRECT_ARCHIVE_VIDEO_TIMELINE_REPAIR_MODE",
      apply: :env
    },
    %{
      key: "direct_archive_segment_close_jitter_ms",
      label: "Segment close jitter, ms",
      type: :integer,
      min: 0,
      max: 60_000,
      default: 0,
      env_name: "SESAME_DVR_DIRECT_ARCHIVE_SEGMENT_CLOSE_JITTER_MS",
      apply: :env
    },
    %{
      key: "native_direct_write_cpu_profile_enabled",
      label: "Native direct write CPU profile",
      type: :boolean,
      default: false,
      env_name: "SESAME_DVR_NATIVE_DIRECT_WRITE_CPU_PROFILE_ENABLED",
      apply: :env
    },
    %{
      key: "native_direct_archive_mux_guard_enabled",
      label: "Native direct archive mux guard",
      type: :boolean,
      default: true,
      env_name: "SESAME_DVR_NATIVE_DIRECT_ARCHIVE_MUX_GUARD_ENABLED",
      apply: :env
    },
    %{
      key: "native_direct_archive_hidx_enabled",
      label: "Native direct archive hidx",
      type: :boolean,
      default: true,
      env_name: "SESAME_DVR_NATIVE_DIRECT_ARCHIVE_HIDX_ENABLED",
      apply: :env
    }
  ]

  @live_buffer_fields [
    %{
      key: "live_buffer_mode",
      label: "Live buffer mode",
      type: :enum,
      values: ["disk", "memory"],
      default: "disk",
      env_name: "SESAME_DVR_LIVE_BUFFER_MODE",
      apply: :app_env
    },
    %{
      key: "live_segment_duration_ms",
      label: "Live segment duration, ms",
      type: :integer,
      min: 0,
      default: 0,
      env_name: "SESAME_DVR_LIVE_BUFFER_SEGMENT_DURATION_MS",
      app_key: :live_buffer_segment_duration_ms,
      apply: :app_env
    },
    %{
      key: "live_segment_count",
      label: "Live segment count",
      type: :integer,
      min: 0,
      default: 0,
      env_name: "SESAME_DVR_LIVE_BUFFER_SEGMENT_COUNT",
      app_key: :live_buffer_segment_count,
      apply: :app_env
    }
  ]

  @retention_scheduler_fields [
    %{
      key: "enabled",
      label: "Scheduler enabled",
      type: :boolean,
      default: true,
      env_name: "SESAME_DVR_RETENTION_SCHEDULER_ENABLED",
      app_key: :retention_scheduler_enabled,
      mirror_app_env: true,
      live_apply: {:state, Scheduler, :enabled},
      apply: :env
    },
    %{
      key: "retention_max_cameras_per_tick",
      label: "Retention cameras per tick",
      type: :integer,
      min: 1,
      default: 25,
      apply: :env
    },
    %{
      key: "retention_max_expired_dirs_per_camera",
      label: "Expired dirs per camera",
      type: :integer,
      min: 1,
      default: 5,
      apply: :env
    },
    %{
      key: "retention_max_expired_files_per_camera",
      label: "Expired files per camera",
      type: :integer,
      min: 1,
      default: 200,
      apply: :env
    },
    %{
      key: "retention_timelapse_cleanup_interval_ms",
      label: "Timelapse cleanup interval, ms",
      type: :integer,
      min: 0,
      default: 300_000,
      apply: :env
    },
    %{
      key: "retention_timelapse_max_hours_per_volume",
      label: "Timelapse hours per volume",
      type: :integer,
      min: 1,
      default: 16,
      apply: :env
    },
    %{
      key: "retention_catchup_delay_ms",
      label: "Catch-up delay, ms",
      type: :integer,
      min: 1,
      default: 5_000,
      apply: :env
    },
    %{
      key: "retention_cursor_catchup_delay_ms",
      label: "Cursor catch-up delay, ms",
      type: :integer,
      min: 1,
      default: 5_000,
      apply: :env
    },
    %{
      key: "retention_volume_pressure_cursor_catchup_delay_ms",
      label: "Volume pressure cursor delay, ms",
      type: :integer,
      min: 1,
      default: 30_000,
      apply: :env
    },
    %{
      key: "retention_delete_backlog_cursor_catchup_delay_ms",
      label: "Delete backlog cursor delay, ms",
      type: :integer,
      min: 1,
      default: 30_000,
      apply: :env
    },
    %{
      key: "retention_delete_backlog_pause_pending",
      label: "Backlog pause pending",
      type: :integer,
      min: 1,
      default: 200,
      apply: :env
    },
    %{
      key: "retention_delete_backlog_resume_pending",
      label: "Backlog resume pending",
      type: :integer,
      min: 1,
      default: 50,
      apply: :env
    },
    %{
      key: "retention_delete_backlog_hard_pause_pending",
      label: "Backlog hard pause pending",
      type: :integer,
      min: 1,
      default: 250_000,
      apply: :env
    },
    %{
      key: "retention_catalog_cache_max_bytes",
      label: "Catalog cache max bytes",
      type: :integer,
      min: 0,
      default: 2 * 1024 * 1024 * 1024,
      apply: :env
    },
    %{
      key: "retention_catalog_cache_prune_batch",
      label: "Catalog cache prune batch",
      type: :integer,
      min: 1,
      default: 512,
      apply: :env
    },
    %{
      key: "retention_volume_cleanup_concurrency",
      label: "Volume cleanup concurrency",
      type: :integer,
      min: 1,
      default: 4,
      apply: :app_env
    },
    %{
      key: "retention_catalog_lookup_enabled",
      label: "Catalog lookup enabled",
      type: :boolean,
      default: true,
      apply: :app_env
    },
    %{
      key: "retention_filesystem_fallback_enabled",
      label: "Filesystem fallback enabled",
      type: :boolean,
      default: false,
      apply: :app_env
    },
    %{
      key: "retention_directory_delete_queue_limit",
      label: "Directory enqueue limit",
      type: :integer,
      min: 0,
      default: 2048,
      apply: :app_env
    },
    %{
      key: "retention_catalog_cache_ttl_ms",
      label: "Catalog cache TTL, ms",
      type: :integer,
      min: 0,
      default: 300_000,
      apply: :app_env
    },
    %{
      key: "retention_catalog_camera_cache_ttl_ms",
      label: "Camera catalog cache TTL, ms",
      type: :integer,
      min: 0,
      default: 60 * 60 * 1_000,
      apply: :app_env
    },
    %{
      key: "retention_catalog_startup_warmup_enabled",
      label: "Startup catalog warmup",
      type: :boolean,
      default: false,
      apply: :app_env
    },
    %{
      key: "retention_catalog_startup_warmup_max_concurrency",
      label: "Startup warmup concurrency",
      type: :integer,
      min: 1,
      default: 4,
      apply: :app_env
    },
    %{
      key: "retention_catalog_startup_warmup_timeout_ms",
      label: "Startup warmup timeout, ms",
      type: :integer,
      min: 0,
      default: 0,
      apply: :app_env
    },
    %{
      key: "retention_volume_pressure_headroom_percent",
      label: "Volume pressure headroom, %",
      type: :number,
      min: 0,
      default: 12.0,
      apply: :app_env
    },
    %{
      key: "retention_volume_pressure_min_percent",
      label: "Volume pressure min, %",
      type: :number,
      min: 0,
      default: 85.0,
      apply: :app_env
    }
  ]

  @delete_queue_fields [
    %{
      key: "enabled",
      label: "Delete queue enabled",
      type: :boolean,
      state_key: :enabled,
      stat_key: :enabled,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_workers",
      label: "Delete workers",
      type: :integer,
      min: 1,
      state_key: :max_workers,
      stat_key: :maxWorkers,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_active_tasks",
      label: "Max active delete tasks",
      type: :integer,
      min: 0,
      state_key: :max_active_tasks,
      stat_key: :maxActiveDeleteTasks,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_active_dirs",
      label: "Max active dir deletes",
      type: :integer,
      min: 0,
      state_key: :max_active_dirs,
      stat_key: :maxActiveDirDeletes,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_active_dirs_per_volume",
      label: "Dir deletes per volume",
      type: :integer,
      min: 0,
      state_key: :max_active_dirs_per_volume,
      stat_key: :maxActiveDirDeletesPerVolume,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_tasks_per_worker",
      label: "Tasks per worker",
      type: :integer,
      min: 1,
      state_key: :max_tasks_per_worker,
      stat_key: :maxTasksPerWorker,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_dirs_per_worker",
      label: "Dirs per worker",
      type: :integer,
      min: 1,
      state_key: :max_dirs_per_worker,
      stat_key: :maxDirsPerWorker,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_ops_per_drain",
      label: "Max ops per drain",
      type: :integer,
      min: 1,
      state_key: :max_ops_per_drain,
      stat_key: :maxOpsPerDrain,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_dirs_per_drain",
      label: "Max dirs per drain",
      type: :integer,
      min: 1,
      state_key: :max_dirs_per_drain,
      stat_key: :maxDirsPerDrain,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_drain_ms",
      label: "Max drain wall time, ms",
      type: :integer,
      min: 0,
      state_key: :max_drain_ms,
      stat_key: :maxDrainMs,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "drain_interval_ms",
      label: "Drain interval, ms",
      type: :integer,
      min: 1,
      state_key: :drain_interval_ms,
      stat_key: :drainIntervalMs,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "fast_drain_pending",
      label: "Fast drain pending threshold",
      type: :integer,
      min: 1,
      state_key: :fast_drain_pending,
      stat_key: :fastDrainPending,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "fast_drain_interval_ms",
      label: "Fast drain interval, ms",
      type: :integer,
      min: 1,
      state_key: :fast_drain_interval_ms,
      stat_key: :fastDrainIntervalMs,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_queued_files",
      label: "Max queued files",
      type: :integer,
      min: 0,
      state_key: :max_queued_files,
      stat_key: :maxQueuedFiles,
      apply: {:state, DeleteQueue}
    },
    %{
      key: "max_queued_dirs",
      label: "Max queued dirs",
      type: :integer,
      min: 0,
      state_key: :max_queued_dirs,
      stat_key: :maxQueuedDirs,
      apply: {:state, DeleteQueue}
    }
  ]

  @archive_catalog_queue_fields [
    %{
      key: "enabled",
      label: "Catalog flush enabled",
      type: :boolean,
      state_key: :enabled,
      stat_key: :enabled,
      apply: {:state, ArchiveCatalogQueue}
    },
    %{
      key: "catalog_flush_max_updates",
      label: "Catalog flush max updates",
      type: :integer,
      min: 0,
      state_key: :catalog_flush_max_updates,
      stat_key: :catalogFlushMaxUpdates,
      apply: {:state, ArchiveCatalogQueue}
    },
    %{
      key: "catalog_flush_max_cameras",
      label: "Catalog flush max cameras",
      type: :integer,
      min: 0,
      state_key: :catalog_flush_max_cameras,
      stat_key: :catalogFlushMaxCameras,
      apply: {:state, ArchiveCatalogQueue}
    },
    %{
      key: "catalog_flush_delay_ms",
      label: "Catalog flush delay, ms",
      type: :integer,
      min: 0,
      state_key: :catalog_flush_delay_ms,
      stat_key: :catalogFlushDelayMs,
      apply: {:state, ArchiveCatalogQueue}
    },
    %{
      key: "catalog_force_flush_ms",
      label: "Catalog force flush, ms",
      type: :integer,
      min: 0,
      state_key: :catalog_force_flush_ms,
      stat_key: :catalogForceFlushMs,
      apply: {:state, ArchiveCatalogQueue}
    }
  ]

  @archive_index_queue_fields [
    %{
      key: "max_segments_per_batch",
      label: "HourIndex max segments per batch",
      type: :integer,
      min: 1,
      state_key: :max_segments_per_batch,
      stat_key: :maxSegmentsPerBatch,
      apply: {:state, ArchiveIndexQueue}
    },
    %{
      key: "hour_flush_delay_ms",
      label: "HourIndex flush delay, ms",
      type: :integer,
      min: 0,
      state_key: :hour_flush_delay_ms,
      stat_key: :hourFlushDelayMs,
      apply: {:state, ArchiveIndexQueue}
    }
  ]

  @retention_index_queue_fields [
    %{
      key: "flush_delay_ms",
      label: "Index flush delay, ms",
      type: :integer,
      min: 0,
      state_key: :flush_delay_ms,
      stat_key: :flushDelayMs,
      apply: {:state, IndexMutationQueue}
    },
    %{
      key: "force_flush_ms",
      label: "Index force flush, ms",
      type: :integer,
      min: 0,
      state_key: :force_flush_ms,
      stat_key: :forceFlushMs,
      apply: {:state, IndexMutationQueue}
    }
  ]

  @camera_index_materializer_fields [
    %{
      key: "enabled",
      label: "Materializer enabled",
      type: :boolean,
      state_key: :enabled,
      stat_key: :enabled,
      apply: {:state, CameraIndexMaterializer}
    },
    %{
      key: "idle_delay_ms",
      label: "Idle delay, ms",
      type: :integer,
      min: 0,
      state_key: :idle_delay_ms,
      stat_key: :idleDelayMs,
      apply: {:state, CameraIndexMaterializer}
    },
    %{
      key: "slice_delay_ms",
      label: "Slice delay, ms",
      type: :integer,
      min: 0,
      state_key: :slice_delay_ms,
      stat_key: :sliceDelayMs,
      apply: {:state, CameraIndexMaterializer}
    },
    %{
      key: "max_cameras_per_slice",
      label: "Max cameras per slice",
      type: :integer,
      min: 1,
      state_key: :max_cameras_per_slice,
      stat_key: :maxCamerasPerSlice,
      apply: {:state, CameraIndexMaterializer}
    },
    %{
      key: "max_workers",
      label: "Max workers",
      type: :integer,
      min: 1,
      state_key: :max_workers,
      stat_key: :maxWorkers,
      apply: {:state, CameraIndexMaterializer}
    },
    %{
      key: "max_workers_per_volume",
      label: "Max workers per volume",
      type: :integer,
      min: 1,
      state_key: :max_workers_per_volume,
      stat_key: :maxWorkersPerVolume,
      apply: {:state, CameraIndexMaterializer}
    }
  ]

  @volume_index_materializer_fields [
    %{
      key: "enabled",
      label: "Materializer enabled",
      type: :boolean,
      state_key: :enabled,
      stat_key: :enabled,
      apply: {:state, VolumeIndexMaterializer}
    },
    %{
      key: "idle_delay_ms",
      label: "Idle delay, ms",
      type: :integer,
      min: 0,
      state_key: :idle_delay_ms,
      stat_key: :idleDelayMs,
      apply: {:state, VolumeIndexMaterializer}
    },
    %{
      key: "slice_delay_ms",
      label: "Slice delay, ms",
      type: :integer,
      min: 0,
      state_key: :slice_delay_ms,
      stat_key: :sliceDelayMs,
      apply: {:state, VolumeIndexMaterializer}
    },
    %{
      key: "max_volumes_per_tick",
      label: "Max volumes per tick",
      type: :integer,
      min: 1,
      state_key: :max_volumes_per_tick,
      stat_key: :maxVolumesPerTick,
      apply: {:state, VolumeIndexMaterializer}
    },
    %{
      key: "max_cameras_per_slice",
      label: "Max cameras per slice",
      type: :integer,
      min: 1,
      state_key: :max_cameras_per_slice,
      stat_key: :maxCamerasPerSlice,
      apply: {:state, VolumeIndexMaterializer}
    }
  ]

  @camera_index_dirty_journal_fields [
    %{
      key: "flush_interval_ms",
      label: "Dirty journal flush interval, ms",
      type: :integer,
      min: 1,
      state_key: :flush_interval_ms,
      stat_key: :flushIntervalMs,
      apply: {:state, CameraIndexDirtyJournal}
    }
  ]

  @disk_io_scheduler_fields [
    %{
      key: "enabled",
      label: "Scheduler enabled",
      type: :boolean,
      default: true,
      env_name: "SESAME_DVR_DISK_IO_SCHEDULER_ENABLED",
      state_key: :enabled,
      stat_key: :enabled,
      apply: {:state, DiskIoScheduler}
    },
    %{
      key: "max_active",
      label: "Global active permits",
      type: :integer,
      min: 0,
      default: 0,
      env_name: "SESAME_DVR_DISK_IO_MAX_ACTIVE",
      state_key: :max_active,
      stat_key: :maxActive,
      limit_zero_unbounded: true,
      apply: {:state, DiskIoScheduler}
    },
    %{
      key: "max_active_per_volume",
      label: "Per-volume active permits",
      type: :integer,
      min: 0,
      default: 0,
      env_name: "SESAME_DVR_DISK_IO_MAX_ACTIVE_PER_VOLUME",
      state_key: :max_active_per_volume,
      stat_key: :maxActivePerVolume,
      limit_zero_unbounded: true,
      apply: {:state, DiskIoScheduler}
    },
    %{
      key: "archive_index_hour_weight",
      label: "Archive hour weight",
      type: :integer,
      min: 1,
      default: 91,
      env_name: "SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_WEIGHT",
      state_key: :weight,
      stat_key: :weight,
      apply: {:disk_io_lane, :archive_index_hour}
    },
    %{
      key: "archive_index_hour_max_active",
      label: "Archive hour max active",
      type: :integer,
      min: 0,
      default: 64,
      env_name: "SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_MAX_ACTIVE",
      state_key: :max_active,
      stat_key: :maxActive,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :archive_index_hour}
    },
    %{
      key: "archive_index_hour_max_per_volume",
      label: "Archive hour per volume",
      type: :integer,
      min: 0,
      default: 1,
      env_name: "SESAME_DVR_DISK_IO_ARCHIVE_INDEX_HOUR_MAX_PER_VOLUME",
      state_key: :max_per_volume,
      stat_key: :maxPerVolume,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :archive_index_hour}
    },
    %{
      key: "camera_index_materializer_weight",
      label: "CameraIndex materializer weight",
      type: :integer,
      min: 1,
      default: 69,
      env_name: "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_WEIGHT",
      state_key: :weight,
      stat_key: :weight,
      apply: {:disk_io_lane, :camera_index_materializer}
    },
    %{
      key: "camera_index_materializer_max_active",
      label: "CameraIndex lane max active",
      type: :integer,
      min: 0,
      default: 12,
      env_name: "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_ACTIVE",
      state_key: :max_active,
      stat_key: :maxActive,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :camera_index_materializer}
    },
    %{
      key: "camera_index_materializer_max_per_volume",
      label: "CameraIndex lane per volume",
      type: :integer,
      min: 0,
      default: 1,
      env_name: "SESAME_DVR_DISK_IO_CAMERA_INDEX_MATERIALIZER_MAX_PER_VOLUME",
      state_key: :max_per_volume,
      stat_key: :maxPerVolume,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :camera_index_materializer}
    },
    %{
      key: "volume_index_materializer_weight",
      label: "VolumeIndex materializer weight",
      type: :integer,
      min: 1,
      default: 65,
      env_name: "SESAME_DVR_DISK_IO_VOLUME_INDEX_MATERIALIZER_WEIGHT",
      state_key: :weight,
      stat_key: :weight,
      apply: {:disk_io_lane, :volume_index_materializer}
    },
    %{
      key: "volume_index_materializer_max_active",
      label: "VolumeIndex lane max active",
      type: :integer,
      min: 0,
      default: 4,
      env_name: "SESAME_DVR_DISK_IO_VOLUME_INDEX_MATERIALIZER_MAX_ACTIVE",
      state_key: :max_active,
      stat_key: :maxActive,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :volume_index_materializer}
    },
    %{
      key: "volume_index_materializer_max_per_volume",
      label: "VolumeIndex lane per volume",
      type: :integer,
      min: 0,
      default: 1,
      env_name: "SESAME_DVR_DISK_IO_VOLUME_INDEX_MATERIALIZER_MAX_PER_VOLUME",
      state_key: :max_per_volume,
      stat_key: :maxPerVolume,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :volume_index_materializer}
    },
    %{
      key: "retention_index_weight",
      label: "Retention index weight",
      type: :integer,
      min: 1,
      default: 61,
      env_name: "SESAME_DVR_DISK_IO_RETENTION_INDEX_WEIGHT",
      state_key: :weight,
      stat_key: :weight,
      apply: {:disk_io_lane, :retention_index}
    },
    %{
      key: "retention_index_max_active",
      label: "Retention index max active",
      type: :integer,
      min: 0,
      default: 8,
      env_name: "SESAME_DVR_DISK_IO_RETENTION_INDEX_MAX_ACTIVE",
      state_key: :max_active,
      stat_key: :maxActive,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :retention_index}
    },
    %{
      key: "retention_index_max_per_volume",
      label: "Retention index per volume",
      type: :integer,
      min: 0,
      default: 1,
      env_name: "SESAME_DVR_DISK_IO_RETENTION_INDEX_MAX_PER_VOLUME",
      state_key: :max_per_volume,
      stat_key: :maxPerVolume,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :retention_index}
    },
    %{
      key: "delete_file_weight",
      label: "Delete file weight",
      type: :integer,
      min: 1,
      default: 51,
      env_name: "SESAME_DVR_DISK_IO_DELETE_FILE_WEIGHT",
      state_key: :weight,
      stat_key: :weight,
      apply: {:disk_io_lane, :delete_file}
    },
    %{
      key: "delete_file_max_active",
      label: "Delete file max active",
      type: :integer,
      min: 0,
      default: 256,
      env_name: "SESAME_DVR_DISK_IO_DELETE_FILE_MAX_ACTIVE",
      state_key: :max_active,
      stat_key: :maxActive,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :delete_file}
    },
    %{
      key: "delete_file_max_per_volume",
      label: "Delete file per volume",
      type: :integer,
      min: 0,
      default: 128,
      env_name: "SESAME_DVR_DISK_IO_DELETE_FILE_MAX_PER_VOLUME",
      state_key: :max_per_volume,
      stat_key: :maxPerVolume,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :delete_file}
    },
    %{
      key: "delete_dir_weight",
      label: "Delete dir weight",
      type: :integer,
      min: 1,
      default: 41,
      env_name: "SESAME_DVR_DISK_IO_DELETE_DIR_WEIGHT",
      state_key: :weight,
      stat_key: :weight,
      apply: {:disk_io_lane, :delete_dir}
    },
    %{
      key: "delete_dir_max_active",
      label: "Delete dir max active",
      type: :integer,
      min: 0,
      default: 4,
      env_name: "SESAME_DVR_DISK_IO_DELETE_DIR_MAX_ACTIVE",
      state_key: :max_active,
      stat_key: :maxActive,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :delete_dir}
    },
    %{
      key: "delete_dir_max_per_volume",
      label: "Delete dir per volume",
      type: :integer,
      min: 0,
      default: 1,
      env_name: "SESAME_DVR_DISK_IO_DELETE_DIR_MAX_PER_VOLUME",
      state_key: :max_per_volume,
      stat_key: :maxPerVolume,
      limit_zero_unbounded: true,
      apply: {:disk_io_lane, :delete_dir}
    }
  ]

  @camera_index_cache_fields [
    %{
      key: "storage_camera_index_cache_ttl_ms",
      label: "CameraIndex cache TTL, ms",
      type: :integer,
      min: 0,
      default: 3_600_000,
      apply: :app_env
    },
    %{
      key: "storage_camera_index_cache_max_size",
      label: "CameraIndex cache max entries",
      type: :integer,
      min: 0,
      default: 25_000,
      apply: :app_env
    },
    %{
      key: "storage_camera_index_cache_max_bytes",
      label: "CameraIndex cache max bytes",
      type: :integer,
      min: 0,
      default: 512 * 1024 * 1024,
      apply: :app_env
    }
  ]

  @camera_index_cidx_fields [
    %{
      key: "storage_camera_index_cidx_safety_hours",
      label: "CameraIndex cidx safety hours",
      type: :integer,
      min: 0,
      default: 4,
      apply: :app_env
    },
    %{
      key: "storage_camera_index_cidx_layout_cache_ttl_ms",
      label: "CameraIndex cidx layout cache TTL, ms",
      type: :integer,
      min: 0,
      default: 15 * 60 * 1_000,
      apply: :app_env
    },
    %{
      key: "storage_camera_index_cidx_layout_cache_max_size",
      label: "CameraIndex cidx layout cache max entries",
      type: :integer,
      min: 0,
      default: 8_192,
      apply: :app_env
    }
  ]

  @hour_index_cache_fields [
    %{
      key: "storage_hour_index_cache_ttl_ms",
      label: "HourIndex cache TTL, ms",
      type: :integer,
      min: 0,
      default: 3_600_000,
      apply: :app_env
    },
    %{
      key: "storage_hour_index_cache_max_size",
      label: "HourIndex latest cache max entries",
      type: :integer,
      min: 0,
      default: 4_096,
      apply: :app_env
    },
    %{
      key: "storage_hour_index_cache_delta_max_size",
      label: "HourIndex delta cache max entries",
      type: :integer,
      min: 0,
      default: 65_536,
      apply: :app_env
    }
  ]

  @preview_index_cache_fields [
    %{
      key: "storage_preview_index_cache_ttl_ms",
      label: "Preview index cache TTL, ms",
      type: :integer,
      min: 0,
      default: 3_600_000,
      apply: :app_env
    },
    %{
      key: "storage_preview_index_cache_max_size",
      label: "Preview index cache max entries",
      type: :integer,
      min: 0,
      default: 32_000,
      apply: :app_env
    },
    %{
      key: "storage_preview_index_cache_error_ttl_ms",
      label: "Preview index error cache TTL, ms",
      type: :integer,
      min: 0,
      default: 300_000,
      apply: :app_env
    },
    %{
      key: "storage_preview_index_cache_error_max_size",
      label: "Preview index error cache max entries",
      type: :integer,
      min: 0,
      default: 8_000,
      apply: :app_env
    }
  ]

  @recording_status_cache_fields [
    %{
      key: "recording_status_cache_ttl_ms",
      label: "Recording status cache TTL, ms",
      type: :integer,
      min: 0,
      default: 300_000,
      apply: :app_env
    },
    %{
      key: "recording_status_cache_max_entries",
      label: "Recording status cache max entries",
      type: :integer,
      min: 1,
      default: 4_096,
      apply: :app_env
    }
  ]

  @timelapse_segments_cache_fields [
    %{
      key: "timelapse_segments_cache_ttl_ms",
      label: "Timelapse segments cache TTL, ms",
      type: :integer,
      min: 0,
      default: 10_000,
      apply: :app_env
    },
    %{
      key: "timelapse_segments_cache_max_entries",
      label: "Timelapse segments cache max entries",
      type: :integer,
      min: 1,
      default: 4_096,
      apply: :app_env
    }
  ]

  @motion_timeline_cache_fields [
    %{
      key: "motion_timeline_cache_ttl_ms",
      label: "Motion timeline cache TTL, ms",
      type: :integer,
      min: 0,
      default: 30_000,
      apply: :app_env
    },
    %{
      key: "motion_timeline_cache_max_entries",
      label: "Motion timeline cache max entries",
      type: :integer,
      min: 1,
      default: 4_096,
      apply: :app_env
    }
  ]

  @field_hints %{
    "runtimeDiagnostics.debug_enabled" =>
      "Включает расширенную диагностику Dashboard/API. Используйте временно: подробные профили могут добавлять нагрузку.",
    "runtimeDiagnostics.event_log_store_enabled" =>
      "Включает in-memory журнал системных событий. При выключении append/list возвращают пустой результат и не создают нагрузку на BEAM.",
    "runtimeDiagnostics.ffmpeg_log_store_enabled" =>
      "Включает in-memory журналы ffmpeg по камерам и recent warnings. При большой нагрузке можно временно выключить, чтобы убрать log-store overhead.",
    "streamRuntime.stream_bulk_concurrency" =>
      "Сколько потоков start/stop bulk job обрабатывает одновременно. Увеличение ускоряет массовые операции, но может одновременно нагрузить stop/flush/commit path.",
    "nativeIoGateway.native_io_gateway_global_max_active_writes" =>
      "Глобальный лимит одновременных native gateway permits. Меньше значение сильнее сглаживает IO, но может зажать запись.",
    "nativeIoGateway.native_io_gateway_volume_max_active_writes" =>
      "Лимит одновременных native gateway permits на один volume. Используйте для ограничения конкуренции на одном диске.",
    "nativeIoGateway.native_io_gateway_global_max_queued" =>
      "Глобальный лимит ожидающих native gateway permit requests. Значение 0 оставляет очередь без жесткого лимита.",
    "nativeIoGateway.native_io_gateway_volume_max_queued" =>
      "Лимит ожидающих native gateway permit requests на один volume. Значение 0 отключает per-volume queue limit.",
    "nativeIoGateway.native_io_gateway_global_max_queued_bytes" =>
      "Глобальный лимит суммарных bytes в ожидающих native gateway permit requests. Значение 0 отключает byte-limit очереди.",
    "nativeIoGateway.native_io_gateway_volume_max_queued_bytes" =>
      "Лимит суммарных bytes в ожидающих native gateway permit requests на один volume. Значение 0 отключает per-volume byte-limit очереди.",
    "nativeIoGateway.native_io_gateway_global_max_inflight_bytes" =>
      "Глобальный byte-budget активных native gateway операций. Значение 0 отключает byte-limit.",
    "nativeIoGateway.native_io_gateway_volume_max_inflight_bytes" =>
      "Byte-budget активных native gateway операций на один volume. Значение 0 отключает byte-limit на volume.",
    "nativeIoGateway.native_io_gateway_archive_write_weight" =>
      "Вес горячей записи packet data. Больше значение даёт archive_write большую долю permits при общей очереди.",
    "nativeIoGateway.native_io_gateway_archive_commit_weight" =>
      "Вес commit/rename после закрытия сегмента. Слишком низкое значение увеличивает commit wait и задерживает видимость сегментов.",
    "nativeIoGateway.native_io_gateway_index_write_weight" =>
      "Вес index writes и materializer IO. Увеличение ускоряет CameraIndex/VolumeIndex при нагрузке ingest.",
    "nativeIoGateway.native_io_gateway_delete_file_weight" =>
      "Вес удаления отдельных файлов через DeleteQueue в общем native gateway.",
    "nativeIoGateway.native_io_gateway_delete_dir_weight" =>
      "Вес удаления директорий через DeleteQueue в общем native gateway.",
    "nativeIoGateway.native_io_gateway_repair_background_weight" =>
      "Вес repair/background IO в общем native gateway.",
    "directArchive.direct_archive_video_timeline_repair_mode" =>
      "Управляет video timeline patch на закрытии direct archive segment. auto запускает patch только после обнаруженных timestamp/duration repairs; always запускает для video streams с duration cap; off отключает patch.",
    "directArchive.direct_archive_segment_close_jitter_ms" =>
      "Стабильный jitter окна закрытия direct archive/live-buffer сегментов по имени камеры. 0 выключает; для 8-секундных сегментов обычно проверять 8000 ms. Первый неполный фазовый кусок пропускается, чтобы сегменты оставались полноценными.",
    "directArchive.native_direct_write_cpu_profile_enabled" =>
      "Включает thread CPU profiling вокруг native packet.write/movenc path. Использовать кратковременно: это добавляет thread CPU sampling в ingest hotpath, но позволяет отличить CPU burn от ожидания IO/FFmpeg.",
    "directArchive.native_direct_archive_mux_guard_enabled" =>
      "Включает late monotonic DTS guard перед movenc в direct archive path. Выключать только кратковременно для A/B диагностики роста mux/write wall time; базовая защита от отрицательных DTS/duration остаётся включенной.",
    "directArchive.native_direct_archive_hidx_enabled" =>
      "Включает синхронную native запись .hidx при закрытии direct archive segment. Выключать кратковременно для A/B диагностики: сегменты вернутся в async ArchiveIndexQueue, а direct segment close перестанет ждать native hidx append.",
    "liveBuffer.live_buffer_mode" =>
      "Режим live-buffer для камер без архива. disk пишет короткое live-окно на обычные storage volumes; memory держит live-segment payload в памяти SegmentIndex и отдаёт его без tmpfs-файлов.",
    "liveBuffer.live_segment_duration_ms" =>
      "Длительность live-only сегмента для камер без архива. 0 использует обычную длительность сегмента потока.",
    "liveBuffer.live_segment_count" =>
      "Число live-only сегментов, удерживаемых для камер без архива. 0 использует обычное live_window потока.",
    "diskIoScheduler.enabled" =>
      "Включает BEAM-side DiskIoScheduler для index/delete/materializer IO. При выключении операции идут напрямую в свои функции, но native gateway всё ещё может применяться к native archive writes.",
    "diskIoScheduler.max_active" =>
      "Глобальный лимит одновременных DiskIoScheduler permits. 0 означает без лимита; фактическое давление дальше ограничивает Native IO Gateway.",
    "diskIoScheduler.max_active_per_volume" =>
      "Лимит одновременных DiskIoScheduler permits на один volume. 0 означает без лимита.",
    "diskIoScheduler.archive_index_hour_weight" =>
      "Вес lane записи HourIndex от archive ingest. Больше значение даёт этой lane большую долю BEAM-side permits.",
    "diskIoScheduler.archive_index_hour_max_active" =>
      "Глобальный лимит одновременных операций HourIndex lane. 0 означает без лимита.",
    "diskIoScheduler.archive_index_hour_max_per_volume" =>
      "Лимит одновременных HourIndex операций на один volume. 0 означает без лимита.",
    "diskIoScheduler.camera_index_materializer_weight" =>
      "Вес CameraIndex materializer lane. Увеличение помогает CameraIndex догонять при постоянном ingest/index pressure.",
    "diskIoScheduler.camera_index_materializer_max_active" =>
      "Глобальный лимит DiskIoScheduler permits для CameraIndex materializer lane.",
    "diskIoScheduler.camera_index_materializer_max_per_volume" =>
      "Лимит CameraIndex materializer operations на один volume. Обычно 1, чтобы один диск не получил несколько конкурирующих metadata writes.",
    "diskIoScheduler.volume_index_materializer_weight" =>
      "Вес VolumeIndex materializer lane. Увеличение помогает VolumeIndex догонять CameraIndex summaries.",
    "diskIoScheduler.volume_index_materializer_max_active" =>
      "Глобальный лимит DiskIoScheduler permits для VolumeIndex materializer lane.",
    "diskIoScheduler.volume_index_materializer_max_per_volume" =>
      "Лимит VolumeIndex materializer operations на один volume.",
    "diskIoScheduler.retention_index_weight" =>
      "Вес retention index lane. Увеличение ускоряет индексные tombstones/updates от retention относительно остальных metadata lanes.",
    "diskIoScheduler.retention_index_max_active" =>
      "Глобальный лимит одновременных retention index операций.",
    "diskIoScheduler.retention_index_max_per_volume" =>
      "Лимит retention index операций на один volume.",
    "diskIoScheduler.delete_file_weight" =>
      "Вес file delete lane. Увеличение даёт физическому удалению файлов большую долю BEAM-side permits.",
    "diskIoScheduler.delete_file_max_active" =>
      "Глобальный DiskIoScheduler лимит одновременных file delete операций.",
    "diskIoScheduler.delete_file_max_per_volume" =>
      "DiskIoScheduler лимит file delete операций на один volume.",
    "diskIoScheduler.delete_dir_weight" =>
      "Вес directory delete lane. Увеличение ускоряет dir deletes относительно index/materializer lanes.",
    "diskIoScheduler.delete_dir_max_active" =>
      "Глобальный DiskIoScheduler лимит одновременных directory delete операций.",
    "diskIoScheduler.delete_dir_max_per_volume" =>
      "DiskIoScheduler лимит directory delete операций на один volume.",
    "retentionScheduler.enabled" =>
      "Включает retention scheduler. При выключении новые cleanup ticks не запускаются, но уже поставленные delete tasks могут продолжить удаляться.",
    "retentionScheduler.retention_max_cameras_per_tick" =>
      "Сколько камер cleaner обрабатывает за один retention tick. Увеличение ускоряет полный обход, но повышает metadata IO/CPU burst.",
    "retentionScheduler.retention_max_expired_dirs_per_camera" =>
      "Лимит устаревших hour-директорий, которые cleaner ставит на удаление за одну камеру за один проход.",
    "retentionScheduler.retention_max_expired_files_per_camera" =>
      "Лимит отдельных устаревших файлов за камеру за один проход, когда удаление идет не целой hour-директорией.",
    "retentionScheduler.retention_timelapse_cleanup_interval_ms" =>
      "Минимальный интервал между timelapse cleanup проходами. Значение 0 запускает timelapse cleanup на каждом tick.",
    "retentionScheduler.retention_timelapse_max_hours_per_volume" =>
      "Сколько timelapse hour-директорий на volume можно обработать за один cleanup pass.",
    "retentionScheduler.retention_catchup_delay_ms" =>
      "Базовая задержка следующего catch-up tick, когда cleanup не завершил работу полностью или есть pressure reason.",
    "retentionScheduler.retention_cursor_catchup_delay_ms" =>
      "Задержка между cursor catch-up ticks, когда полный обход камер еще не завершен.",
    "retentionScheduler.retention_volume_pressure_cursor_catchup_delay_ms" =>
      "Задержка cursor catch-up при high volume usage. Используется для ускоренного, но не непрерывного обхода.",
    "retentionScheduler.retention_delete_backlog_cursor_catchup_delay_ms" =>
      "Задержка cursor catch-up, когда уже есть delete backlog, чтобы planner не ставил задачи быстрее физического удаления.",
    "retentionScheduler.retention_delete_backlog_pause_pending" =>
      "Порог pending задач DeleteQueue, после которого scheduler считает физическое удаление отстающим и притормаживает новые планирования.",
    "retentionScheduler.retention_delete_backlog_resume_pending" =>
      "Нижний порог hysteresis. После backlog pause scheduler возобновляет планирование, когда pending падает до этого уровня.",
    "retentionScheduler.retention_delete_backlog_hard_pause_pending" =>
      "Жесткий аварийный порог pending. При достижении всегда включается backlog pressure независимо от предыдущего состояния.",
    "retentionScheduler.retention_catalog_cache_max_bytes" =>
      "Максимальный объем ETS cache для retention catalog data. Больше cache снижает повторные чтения индексов, но повышает RSS.",
    "retentionScheduler.retention_catalog_cache_prune_batch" =>
      "Сколько cache keys удалять за один prune step при истечении TTL или превышении memory budget.",
    "retentionScheduler.retention_volume_cleanup_concurrency" =>
      "Сколько volume cleanup веток cleaner может вести параллельно. Фактическое значение ограничивается числом volumes.",
    "retentionScheduler.retention_catalog_lookup_enabled" =>
      "Включает catalog-based retention lookup через индексы. Обычно это основной путь без широких filesystem scans.",
    "retentionScheduler.retention_filesystem_fallback_enabled" =>
      "Разрешает legacy fallback к filesystem scan, если catalog/native actual lookup не дал данных. В normal planner path должен быть выключен; включать только для repair/compatibility.",
    "retentionScheduler.retention_directory_delete_queue_limit" =>
      "Глобальный лимит directory delete tasks, которые retention может поставить в DeleteQueue за один tick. Лимит распределяется по volumes; 0 отключает лимит.",
    "retentionScheduler.retention_catalog_cache_ttl_ms" =>
      "TTL volume/hour catalog cache entries в retention cleaner. Больше TTL снижает disk/index reads между ticks.",
    "retentionScheduler.retention_catalog_camera_cache_ttl_ms" =>
      "TTL camera-level retention catalog cache. Увеличение снижает повторные чтения CameraIndex/HourIndex для retention.",
    "retentionScheduler.retention_catalog_startup_warmup_enabled" =>
      "На старте прогревает retention catalog workset cache из VolumeIndex/CameraIndex. Boot/Planner ждут только первый slice камер плюс запас, после чего полный warmup продолжается фоном.",
    "retentionScheduler.retention_catalog_startup_warmup_max_concurrency" =>
      "Сколько CameraIndex worksets читать параллельно во время startup warmup. Больше значение быстрее прогревает cache, но сильнее грузит metadata IO на старте.",
    "retentionScheduler.retention_catalog_startup_warmup_timeout_ms" =>
      "Timeout одной операции чтения CameraIndex во время startup warmup. Значение 0 ждёт без ограничения.",
    "retentionScheduler.retention_volume_pressure_headroom_percent" =>
      "Запас ниже observed max volume usage при расчете pressure cutoff. Больше значение делает pressure retention агрессивнее.",
    "retentionScheduler.retention_volume_pressure_min_percent" =>
      "Минимальный used percent, с которого volume pressure считается значимым.",
    "deleteQueue.enabled" =>
      "Включает запуск новых delete drains. Выключение оставляет задачи в очереди и не освобождает disk space.",
    "deleteQueue.max_workers" =>
      "Максимальное число delete worker процессов. Больше workers повышает параллелизм физического удаления.",
    "deleteQueue.max_active_tasks" =>
      "Глобальный лимит одновременно активных delete tasks. Ограничивает inflight набор независимо от числа workers.",
    "deleteQueue.max_active_dirs" =>
      "Глобальный лимит одновременных directory deletes. Директории тяжелее file deletes, поэтому лимит обычно низкий.",
    "deleteQueue.max_active_dirs_per_volume" =>
      "Лимит directory deletes на один volume. Защищает один диск от нескольких параллельных rm_rf(hour).",
    "deleteQueue.max_tasks_per_worker" =>
      "Сколько file tasks worker может забрать за один batch. Больше batch снижает scheduling overhead.",
    "deleteQueue.max_dirs_per_worker" =>
      "Сколько directory tasks одного volume dir-worker может забрать за один rm -rf batch. При max active dirs per volume больше 1 batch отключается, чтобы сохранить параллельные workers.",
    "deleteQueue.max_ops_per_drain" =>
      "Общий бюджет операций, которые drain может стартовать за один проход.",
    "deleteQueue.max_dirs_per_drain" =>
      "Бюджет directory-delete задач на один drain. Эффективное число также ограничено active dir лимитами.",
    "deleteQueue.max_drain_ms" =>
      "Максимальное wall-clock время одного drain loop. Значение 0 отключает wall-time budget.",
    "deleteQueue.drain_interval_ms" =>
      "Обычный интервал между drain attempts, когда очередь не в fast mode.",
    "deleteQueue.fast_drain_pending" =>
      "Pending threshold для fast-drain cadence. Когда backlog выше порога, используется короткий interval.",
    "deleteQueue.fast_drain_interval_ms" =>
      "Интервал fast drain при большом backlog. Фактически не должен быть больше обычного drain interval.",
    "deleteQueue.max_queued_files" =>
      "Жесткий лимит file tasks, которые DeleteQueue может держать в queued состоянии. 0 отключает лимит.",
    "deleteQueue.max_queued_dirs" =>
      "Жесткий лимит dir tasks, которые DeleteQueue может держать в queued состоянии. 0 отключает лимит.",
    "archiveIndexQueue.max_segments_per_batch" =>
      "Сколько segment registrations один shard может записать в HourIndex за один drain batch. Больше значение уменьшает overhead на batch, но может удлинить один drain.",
    "archiveIndexQueue.hour_flush_delay_ms" =>
      "Debounce перед физической записью .hidx для одного {volume,camera,hour}. На 12 volumes и 8s segments тот же ключ обычно повторяется примерно через 96s, поэтому малые значения почти не coalesce-ят записи и только добавляют lag HourIndex.",
    "archiveCatalogQueue.enabled" =>
      "Включает catalog queue flush. При выключении dirty HourIndex updates могут накапливаться и не попадать в pipeline.",
    "archiveCatalogQueue.catalog_flush_max_updates" =>
      "Сколько distinct dirty hour updates shard coalesce-ит до flush. Значение применяется per shard.",
    "archiveCatalogQueue.catalog_flush_max_cameras" =>
      "Сколько камер catalog flush обрабатывает за один batch. Ограничивает fan-out в HourIndexCache/materializers.",
    "archiveCatalogQueue.catalog_flush_delay_ms" =>
      "Idle delay до catalog flush. Позволяет собрать много мелких ingest updates в один batch.",
    "archiveCatalogQueue.catalog_force_flush_ms" =>
      "Максимальный возраст dirty updates до принудительного flush, даже если обычный delay еще не сработал.",
    "retentionIndexQueue.flush_delay_ms" =>
      "Idle delay до flush retention index mutations. Позволяет coalesce-ить feedback от retention/delete queue перед передачей в HourIndex cache/materializers.",
    "retentionIndexQueue.force_flush_ms" =>
      "Максимальный возраст pending retention index mutations до принудительного flush, даже если обычный delay еще не сработал.",
    "cameraIndexMaterializer.enabled" =>
      "Включает CameraIndex materializer. При выключении pending deltas остаются в cache, а CameraIndex отстает от HourIndex.",
    "cameraIndexMaterializer.idle_delay_ms" =>
      "Пауза перед следующим проходом, когда pending работы нет или slice закончился полностью.",
    "cameraIndexMaterializer.slice_delay_ms" =>
      "Пауза между slices, когда pending работа еще есть. Меньше значение быстрее догоняет backlog, но повышает metadata IO.",
    "cameraIndexMaterializer.max_cameras_per_slice" =>
      "Сколько {volume,camera} targets CameraIndex materializer обрабатывает за один slice.",
    "cameraIndexMaterializer.max_workers" =>
      "Сколько CameraIndex targets materializer может обрабатывать параллельно. DiskIoScheduler дополнительно ограничивает fan-out по lane и volume.",
    "cameraIndexMaterializer.max_workers_per_volume" =>
      "Сколько CameraIndex targets materializer может обрабатывать параллельно на одном volume. Значение 1 означает максимум один .cidx patch на диск.",
    "cameraIndexDirtyJournal.flush_interval_ms" =>
      "Как часто CameraIndex dirty journal сбрасывает накопленные pending hour pointers на диск. Больше значение сильнее батчит записи, но увеличивает crash-window до восстановления из журнала.",
    "volumeIndexMaterializer.enabled" =>
      "Включает VolumeIndex materializer. При выключении VolumeIndex перестает догонять CameraIndex.",
    "volumeIndexMaterializer.idle_delay_ms" =>
      "Пауза перед следующим проходом, когда materializer не видит pending volume work.",
    "volumeIndexMaterializer.slice_delay_ms" =>
      "Пауза между slices при наличии backlog. Меньше значение быстрее снижает lag, но увеличивает IO cadence.",
    "volumeIndexMaterializer.max_volumes_per_tick" =>
      "Сколько volumes VolumeIndex materializer обходит за один tick курсора.",
    "volumeIndexMaterializer.max_cameras_per_slice" =>
      "Сколько самых старых camera summaries внутри выбранных volumes VolumeIndex materializer может обработать за один slice.",
    "cameraIndexCache.storage_camera_index_cache_ttl_ms" =>
      "TTL in-memory cache entry для .camera_index term файлов. Значение 0 отключает cache.",
    "cameraIndexCache.storage_camera_index_cache_max_size" =>
      "Максимальное число CameraIndex cache entries. Значение 0 отключает cache.",
    "cameraIndexCache.storage_camera_index_cache_max_bytes" =>
      "Приблизительный memory budget CameraIndex cache. При превышении старые entries удаляются.",
    "cameraIndexCidx.storage_camera_index_cidx_safety_hours" =>
      "Дополнительный запас fixed slots поверх retention конкретной камеры, чтобы hot path реже попадал в controlled full rewrite.",
    "cameraIndexCidx.storage_camera_index_cidx_layout_cache_ttl_ms" =>
      "TTL in-memory .cidx layout cache entry. Значение 0 отключает layout cache.",
    "cameraIndexCidx.storage_camera_index_cidx_layout_cache_max_size" =>
      "Максимальное число .cidx layout cache entries. Значение 0 отключает layout cache.",
    "hourIndexCache.storage_hour_index_cache_ttl_ms" =>
      "TTL shared HourIndex latest/delta cache. Больше TTL снижает риск fallback-чтений HourIndex с диска между catalog/materializer стадиями.",
    "hourIndexCache.storage_hour_index_cache_max_size" =>
      "Максимальное число latest HourIndex payload entries. Значение 0 отключает HourIndexCache; слишком большое значение может увеличить RSS, потому что payload может включать segment list.",
    "hourIndexCache.storage_hour_index_cache_delta_max_size" =>
      "Максимальное число pending {volume,camera} delta rows для CameraIndex/VolumeIndex materializers. Должно покрывать число камер на volumes с запасом.",
    "previewIndexCache.storage_preview_index_cache_ttl_ms" =>
      "TTL PreviewHourIndex cache entries. Больше TTL снижает повторные чтения .preview_index при retention cleanup и playback preview lookups.",
    "previewIndexCache.storage_preview_index_cache_max_size" =>
      "Максимальное число PreviewHourIndex/path cache entries. Значение 0 отключает PreviewIndexCache.",
    "previewIndexCache.storage_preview_index_cache_error_ttl_ms" =>
      "TTL negative/error entries в PreviewIndexCache. Должен быть существенно меньше positive TTL, чтобы missing preview indexes не вытесняли полезный кеш.",
    "previewIndexCache.storage_preview_index_cache_error_max_size" =>
      "Отдельный лимит negative/error entries в PreviewIndexCache внутри общего max size.",
    "recordingStatusCache.recording_status_cache_ttl_ms" =>
      "TTL готовых merged ranges для recording_status/timeline reads. Значение 0 отключает cache path.",
    "recordingStatusCache.recording_status_cache_max_entries" =>
      "Максимальное число camera entries в RecordingStatusCache.",
    "timelapseSegmentsCache.timelapse_segments_cache_ttl_ms" =>
      "TTL готового timelapse_segments.json ответа для одного camera/from/to окна. Значение 0 отключает cache path.",
    "timelapseSegmentsCache.timelapse_segments_cache_max_entries" =>
      "Максимальное число cached timelapse_segments.json окон.",
    "motionTimelineCache.motion_timeline_cache_ttl_ms" =>
      "TTL готового motion_events.json ответа для одного camera/from/to/bucket окна. Значение 0 отключает cache path.",
    "motionTimelineCache.motion_timeline_cache_max_entries" =>
      "Максимальное число cached ONVIF motion timeline окон."
  }

  @sections [
    %{
      id: "runtimeDiagnostics",
      title: "Runtime diagnostics",
      description:
        "Controls debug diagnostics endpoints and dashboard profiling in the current process.",
      fields: @diagnostics_fields
    },
    %{
      id: "streamRuntime",
      title: "Stream runtime",
      description: "Controls runtime start/stop batch behavior for camera streams.",
      fields: @stream_runtime_fields
    },
    %{
      id: "nativeIoGateway",
      title: "Native IO Gateway",
      description:
        "Controls shared native storage pressure gate permits and weighted scheduling classes.",
      fields: @native_io_gateway_fields
    },
    %{
      id: "directArchive",
      title: "Direct archive",
      description: "Controls native direct archive fMP4 close and patch behavior.",
      fields: @direct_archive_fields
    },
    %{
      id: "liveBuffer",
      title: "Live buffer",
      description:
        "Controls live-only segment storage for streams with archive recording disabled.",
      fields: @live_buffer_fields
    },
    %{
      id: "retentionScheduler",
      title: "Retention scheduler / cleaner",
      description: "Applied on following retention ticks and cleanup runs.",
      fields: @retention_scheduler_fields
    },
    %{
      id: "deleteQueue",
      title: "Delete queue",
      description: "Patches the live DeleteQueue GenServer state.",
      fields: @delete_queue_fields
    },
    %{
      id: "archiveIndexQueue",
      title: "Archive index queue",
      description:
        "Patches segment registration batching before physical HourIndex .hidx writes.",
      fields: @archive_index_queue_fields
    },
    %{
      id: "archiveCatalogQueue",
      title: "Archive catalog queue",
      description:
        "Patches HourIndex cache handoff batching and timing across live catalog queue shards.",
      fields: @archive_catalog_queue_fields
    },
    %{
      id: "retentionIndexQueue",
      title: "Retention index queue",
      description:
        "Patches retention/delete index feedback batching and timing across live mutation queue shards.",
      fields: @retention_index_queue_fields
    },
    %{
      id: "cameraIndexMaterializer",
      title: "CameraIndex materializer",
      description: "Controls autonomous CameraIndex materialization from HourIndex cache deltas.",
      fields: @camera_index_materializer_fields
    },
    %{
      id: "cameraIndexDirtyJournal",
      title: "CameraIndex dirty journal",
      description:
        "Controls durable pending-hour journal batching before CameraIndex materialization.",
      fields: @camera_index_dirty_journal_fields
    },
    %{
      id: "diskIoScheduler",
      title: "Disk IO Scheduler",
      description: "Controls BEAM-side DiskIoScheduler global permits and weighted lane shares.",
      fields: @disk_io_scheduler_fields
    },
    %{
      id: "volumeIndexMaterializer",
      title: "VolumeIndex materializer",
      description: "Controls autonomous VolumeIndex materialization from CameraIndex summaries.",
      fields: @volume_index_materializer_fields
    },
    %{
      id: "cameraIndexCache",
      title: "CameraIndex cache",
      description: "Controls in-memory .camera_index term cache used by playback/status reads.",
      fields: @camera_index_cache_fields
    },
    %{
      id: "cameraIndexCidx",
      title: "CameraIndex cidx",
      description: "Controls fixed-slot .cidx CameraIndex storage rollout and capacity.",
      fields: @camera_index_cidx_fields
    },
    %{
      id: "hourIndexCache",
      title: "HourIndex cache",
      description:
        "Controls shared HourIndex latest/delta cache used by catalog and materializers.",
      fields: @hour_index_cache_fields
    },
    %{
      id: "previewIndexCache",
      title: "Preview index cache",
      description:
        "Controls cached PreviewHourIndex entries used by retention and preview reads.",
      fields: @preview_index_cache_fields
    },
    %{
      id: "recordingStatusCache",
      title: "Recording status cache",
      description: "Controls in-memory merged recording_status ranges cached per watched camera.",
      fields: @recording_status_cache_fields
    },
    %{
      id: "timelapseSegmentsCache",
      title: "Timelapse segments cache",
      description:
        "Controls in-memory timelapse_segments.json responses cached per camera/window.",
      fields: @timelapse_segments_cache_fields
    },
    %{
      id: "motionTimelineCache",
      title: "Motion timeline cache",
      description: "Controls in-memory motion_events.json responses cached per camera/window.",
      fields: @motion_timeline_cache_fields
    }
  ]

  @section_aliases %{
    "runtimeDiagnostics" => "runtimeDiagnostics",
    "runtime_diagnostics" => "runtimeDiagnostics",
    "diagnostics" => "runtimeDiagnostics",
    "debug" => "runtimeDiagnostics",
    "streamRuntime" => "streamRuntime",
    "stream_runtime" => "streamRuntime",
    "streams" => "streamRuntime",
    "nativeIoGateway" => "nativeIoGateway",
    "native_io_gateway" => "nativeIoGateway",
    "directArchive" => "directArchive",
    "direct_archive" => "directArchive",
    "liveBuffer" => "liveBuffer",
    "live_buffer" => "liveBuffer",
    "retentionScheduler" => "retentionScheduler",
    "retention_scheduler" => "retentionScheduler",
    "retention" => "retentionScheduler",
    "deleteQueue" => "deleteQueue",
    "delete_queue" => "deleteQueue",
    "archiveIndexQueue" => "archiveIndexQueue",
    "archive_index_queue" => "archiveIndexQueue",
    "archiveIndex" => "archiveIndexQueue",
    "archive_index" => "archiveIndexQueue",
    "archiveCatalogQueue" => "archiveCatalogQueue",
    "archive_catalog_queue" => "archiveCatalogQueue",
    "catalogQueue" => "archiveCatalogQueue",
    "catalog_queue" => "archiveCatalogQueue",
    "retentionIndexQueue" => "retentionIndexQueue",
    "retention_index_queue" => "retentionIndexQueue",
    "retentionIndex" => "retentionIndexQueue",
    "retention_index" => "retentionIndexQueue",
    "cameraIndexMaterializer" => "cameraIndexMaterializer",
    "camera_index_materializer" => "cameraIndexMaterializer",
    "cameraIndexDirtyJournal" => "cameraIndexDirtyJournal",
    "camera_index_dirty_journal" => "cameraIndexDirtyJournal",
    "cameraIndexDirty" => "cameraIndexDirtyJournal",
    "camera_index_dirty" => "cameraIndexDirtyJournal",
    "diskIoScheduler" => "diskIoScheduler",
    "disk_io_scheduler" => "diskIoScheduler",
    "volumeIndexMaterializer" => "volumeIndexMaterializer",
    "volume_index_materializer" => "volumeIndexMaterializer",
    "cameraIndexCache" => "cameraIndexCache",
    "camera_index_cache" => "cameraIndexCache",
    "cameraIndexCidx" => "cameraIndexCidx",
    "camera_index_cidx" => "cameraIndexCidx",
    "cidx" => "cameraIndexCidx",
    "hourIndexCache" => "hourIndexCache",
    "hour_index_cache" => "hourIndexCache",
    "recordingStatusCache" => "recordingStatusCache",
    "recording_status_cache" => "recordingStatusCache",
    "timelapseSegmentsCache" => "timelapseSegmentsCache",
    "timelapse_segments_cache" => "timelapseSegmentsCache",
    "motionTimelineCache" => "motionTimelineCache",
    "motion_timeline_cache" => "motionTimelineCache"
  }

  def snapshot do
    stats = stats_snapshot()

    %{
      persisted: false,
      resetAvailable: map_size(originals()) > 0,
      sections: Enum.map(@sections, &section_snapshot(&1, stats)),
      stats: stats
    }
  end

  def update(params) when is_map(params) do
    with {:ok, changes} <- normalize_changes(params),
         :ok <- apply_changes(changes),
         :ok <- apply_post_changes(changes) do
      log_changes("runtime_tuning_changed", changes)
      {:ok, snapshot()}
    end
  end

  def update(_params), do: {:error, :invalid_runtime_tuning_payload}

  def reset do
    originals = originals()

    Enum.each(originals, fn
      {{:env, env_name}, value} ->
        restore_env(env_name, value)

      {{:app_env, key}, value} ->
        restore_app_env(key, value)

      {{:state, server, state_key}, value} ->
        restore_state(server, state_key, value)
    end)

    maybe_restore_scheduler_enabled_from_config(originals)
    apply_native_io_gateway_live_config()
    apply_direct_archive_live_config()
    :persistent_term.erase(@originals_key)

    EventLogStore.append(:warning, "Runtime tuning reset", %{
      source: "system",
      event: "runtime_tuning_reset",
      fields: map_size(originals)
    })

    {:ok, snapshot()}
  end

  def persist_startup(opts \\ []) do
    snapshot = snapshot()
    path = startup_env_file_path(opts)
    {env_names, entries, skipped} = startup_env_plan(snapshot)

    with :ok <- File.mkdir_p(Path.dirname(path)),
         {:ok, current} <- read_optional_file(path),
         {:ok, result} <- write_startup_env_file(path, current, env_names, entries) do
      EventLogStore.append(:warning, "Runtime tuning startup config persisted", %{
        source: "system",
        event: "runtime_tuning_startup_persisted",
        path: path,
        written_keys: Enum.map(entries, & &1.name),
        removed_keys: result.removedKeys,
        skipped: skipped
      })

      {:ok,
       %{
         runtimeTuning: snapshot,
         startupConfig:
           Map.merge(result, %{
             path: path,
             written: length(entries),
             writtenKeys: Enum.map(entries, & &1.name),
             skipped: skipped
           })
       }}
    end
  end

  defp section_snapshot(%{id: id, fields: fields} = section, stats) do
    fields = Enum.map(fields, &field_snapshot(id, &1, stats))

    section
    |> Map.take([:id, :title, :description])
    |> Map.put(:fields, fields)
    |> maybe_put_section_unavailable(fields)
  end

  defp field_snapshot(section_id, spec, stats) do
    spec
    |> Map.take([:key, :label, :min, :max, :values])
    |> Map.merge(field_hint(section_id, spec.key))
    |> maybe_put_startup_env_name(section_id, spec)
    |> Map.put(:type, Atom.to_string(spec.type))
    |> Map.merge(field_value(section_id, spec, stats))
  end

  defp maybe_put_startup_env_name(field, section_id, spec) do
    case startup_env_name(section_id, spec) do
      nil -> field
      env_name -> Map.put(field, :startupEnvName, env_name)
    end
  end

  defp field_hint(section_id, key) do
    hint_key = "#{section_id}.#{key}"

    case Map.fetch(@field_hints, hint_key) do
      {:ok, hint} -> %{hint: hint, hintI18nKey: "runtimeTuningHint.#{hint_key}"}
      :error -> %{}
    end
  end

  defp field_value(_section_id, %{apply: :env} = spec, _stats) do
    env_name = Map.get(spec, :env_name) || env_name_for(spec.key)
    app_key = Map.get(spec, :app_key) || String.to_atom(spec.key)
    env_value = System.get_env(env_name)
    app_value = Application.get_env(@app, app_key)

    {value, source} =
      cond do
        not is_nil(env_value) ->
          {parse_for_snapshot(spec, env_value), env_source(env_name, env_value)}

        not is_nil(app_value) ->
          {app_value, app_env_source(app_key, app_value)}

        true ->
          {Map.get(spec, :default), "default"}
      end

    %{value: normalize_snapshot_value(spec, value), source: source}
  end

  defp field_value(_section_id, %{apply: :app_env} = spec, _stats) do
    app_key = Map.get(spec, :app_key) || String.to_atom(spec.key)
    app_value = Application.get_env(@app, app_key)
    env_name = Map.get(spec, :env_name) || RuntimeEnv.env_name(app_key)
    env_value = System.get_env(env_name)

    {value, source} =
      cond do
        not is_nil(app_value) ->
          {app_value, app_env_source(app_key, app_value)}

        not is_nil(env_value) ->
          {parse_for_snapshot(spec, env_value), env_source(env_name, env_value)}

        true ->
          {Map.get(spec, :default), "default"}
      end

    %{value: normalize_snapshot_value(spec, value), source: source}
  end

  defp field_value(
         _section_id,
         %{apply: {:state, server}, state_key: state_key, stat_key: stat_key} = spec,
         stats
       ) do
    case state_stats(stats, server) do
      server_stats when is_map(server_stats) and is_map_key(server_stats, stat_key) ->
        %{
          value: snapshot_field_value(spec, server_stats[stat_key]),
          source: state_source(server, state_key)
        }

      %{status: "unavailable", reason: reason} ->
        %{value: nil, source: "unavailable", error: reason}

      _other ->
        %{value: nil, source: "unavailable"}
    end
  end

  defp field_value(
         _section_id,
         %{apply: {:disk_io_lane, lane}, state_key: state_key, stat_key: stat_key} = spec,
         stats
       ) do
    case disk_io_lane_stats(stats, lane) do
      lane_stats when is_map(lane_stats) and is_map_key(lane_stats, stat_key) ->
        %{
          value: snapshot_field_value(spec, lane_stats[stat_key]),
          source: state_source(DiskIoScheduler, {:lane, lane, state_key})
        }

      %{status: "unavailable", reason: reason} ->
        %{value: nil, source: "unavailable", error: reason}

      _other ->
        %{value: nil, source: "unavailable"}
    end
  end

  defp state_stats(stats, DeleteQueue), do: Map.get(stats, :deleteQueue)
  defp state_stats(stats, Scheduler), do: Map.get(stats, :retentionScheduler)
  defp state_stats(stats, ArchiveIndexQueue), do: Map.get(stats, :archiveIndexQueue)
  defp state_stats(stats, ArchiveCatalogQueue), do: Map.get(stats, :archiveCatalogQueue)
  defp state_stats(stats, IndexMutationQueue), do: Map.get(stats, :retentionIndexQueue)
  defp state_stats(stats, CameraIndexMaterializer), do: Map.get(stats, :cameraIndexMaterializer)
  defp state_stats(stats, CameraIndexDirtyJournal), do: Map.get(stats, :cameraIndexDirtyJournal)
  defp state_stats(stats, VolumeIndexMaterializer), do: Map.get(stats, :volumeIndexMaterializer)
  defp state_stats(stats, DiskIoScheduler), do: Map.get(stats, :diskIoScheduler)
  defp state_stats(_stats, _server), do: nil

  defp snapshot_field_value(%{limit_zero_unbounded: true}, value)
       when value in [:infinity, "unbounded"],
       do: 0

  defp snapshot_field_value(_spec, value), do: value

  defp disk_io_lane_stats(stats, lane) do
    stats
    |> Map.get(:diskIoScheduler)
    |> case do
      %{status: "unavailable"} = unavailable ->
        unavailable

      %{lanes: lanes} when is_list(lanes) ->
        lane_name = Atom.to_string(lane)
        Enum.find(lanes, &(&1[:lane] == lane_name or &1["lane"] == lane_name))

      _other ->
        nil
    end
  end

  defp maybe_put_section_unavailable(section, fields) do
    if fields != [] and Enum.all?(fields, &(&1[:source] == "unavailable")) do
      reason =
        fields
        |> Enum.map(& &1[:error])
        |> Enum.find(&is_binary/1)

      section
      |> Map.put(:status, "unavailable")
      |> maybe_put_unavailable_reason(reason)
    else
      section
    end
  end

  defp maybe_put_unavailable_reason(section, reason) when is_binary(reason),
    do: Map.put(section, :unavailableReason, reason)

  defp maybe_put_unavailable_reason(section, _reason), do: section

  defp normalize_changes(params) do
    values =
      cond do
        is_map(params["values"]) -> params["values"]
        is_map(params[:values]) -> params[:values]
        true -> params
      end

    changes =
      values
      |> Enum.flat_map(fn {section_id, section_values} ->
        case normalize_section_id(section_id) do
          {:ok, normalized_id} when is_map(section_values) ->
            Enum.map(section_values, fn {key, value} -> {normalized_id, to_string(key), value} end)

          _other ->
            []
        end
      end)

    if changes == [] do
      {:error, :empty_runtime_tuning_changes}
    else
      validate_changes(changes)
    end
  end

  defp normalize_section_id(section_id) do
    case Map.fetch(@section_aliases, to_string(section_id)) do
      {:ok, normalized} -> {:ok, normalized}
      :error -> {:error, :unknown_runtime_tuning_section}
    end
  end

  defp validate_changes(changes) do
    changes
    |> Enum.reduce_while({:ok, []}, fn {section_id, key, raw_value}, {:ok, acc} ->
      case field_spec(section_id, key) do
        nil ->
          {:halt, {:error, {:unknown_runtime_tuning_field, section_id, key}}}

        spec ->
          case normalize_value(spec, raw_value) do
            {:ok, value} ->
              {:cont, {:ok, [%{section: section_id, key: key, value: value, spec: spec} | acc]}}

            {:error, reason} ->
              {:halt, {:error, {reason, section_id, key}}}
          end
      end
    end)
    |> case do
      {:ok, validated} -> {:ok, Enum.reverse(validated)}
      {:error, _reason} = error -> error
    end
  end

  defp field_spec(section_id, key) do
    @sections
    |> Enum.find(%{}, &(&1.id == section_id))
    |> Map.get(:fields, [])
    |> Enum.find(&(&1.key == key))
  end

  defp normalize_value(%{type: :integer} = spec, value) do
    with {:ok, int} <- parse_integer(value),
         true <- int >= Map.get(spec, :min, 0),
         true <- is_nil(Map.get(spec, :max)) or int <= spec.max do
      {:ok, int}
    else
      _other -> {:error, :invalid_runtime_tuning_value}
    end
  end

  defp normalize_value(%{type: :number} = spec, value) do
    with {:ok, number} <- parse_number(value),
         true <- number >= Map.get(spec, :min, 0),
         true <- is_nil(Map.get(spec, :max)) or number <= spec.max do
      {:ok, number}
    else
      _other -> {:error, :invalid_runtime_tuning_value}
    end
  end

  defp normalize_value(%{type: :boolean}, value) do
    case normalize_bool(value) do
      value when is_boolean(value) -> {:ok, value}
      _other -> {:error, :invalid_runtime_tuning_value}
    end
  end

  defp normalize_value(%{type: :enum, values: values}, value) do
    normalized = value |> to_string() |> String.trim()

    if normalized in values do
      {:ok, normalized}
    else
      {:error, :invalid_runtime_tuning_value}
    end
  end

  defp normalize_value(%{type: :string}, value) when is_binary(value) do
    case String.trim(value) do
      "" -> {:error, :invalid_runtime_tuning_value}
      string -> {:ok, string}
    end
  end

  defp normalize_value(%{type: :string}, value),
    do: normalize_value(%{type: :string}, to_string(value))

  defp apply_changes(changes) do
    changes
    |> Enum.group_by(& &1.spec.apply)
    |> Enum.reduce_while(:ok, fn
      {:env, env_changes}, :ok ->
        Enum.each(env_changes, &apply_env_change/1)
        {:cont, :ok}

      {:app_env, app_env_changes}, :ok ->
        Enum.each(app_env_changes, &apply_app_env_change/1)
        {:cont, :ok}

      {{:disk_io_lane, lane}, lane_changes}, :ok ->
        case apply_disk_io_lane_changes(lane, lane_changes) do
          :ok -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end

      {{:state, server}, state_changes}, :ok ->
        case apply_state_changes(server, state_changes) do
          :ok -> {:cont, :ok}
          {:error, _reason} = error -> {:halt, error}
        end
    end)
  end

  defp apply_post_changes(changes) do
    if Enum.any?(changes, &(&1.section == "nativeIoGateway")) do
      apply_native_io_gateway_live_config()
    end

    if Enum.any?(changes, &(&1.section == "directArchive")) do
      apply_direct_archive_live_config()
    end

    :ok
  end

  defp apply_env_change(%{spec: spec, value: value}) do
    env_name = Map.get(spec, :env_name) || env_name_for(spec.key)
    remember_original({:env, env_name}, System.get_env(env_name))
    System.put_env(env_name, env_value(value))
    maybe_mirror_app_env_change(spec, value)
    maybe_apply_live_change(spec, value)
  end

  defp apply_app_env_change(%{spec: spec, value: value}) do
    key = Map.get(spec, :app_key) || String.to_atom(spec.key)
    remember_original({:app_env, key}, Application.fetch_env(@app, key))
    Application.put_env(@app, key, value)
    maybe_apply_live_change(spec, value)
  end

  defp maybe_mirror_app_env_change(%{mirror_app_env: true} = spec, value) do
    key = Map.get(spec, :app_key) || String.to_atom(spec.key)
    remember_original({:app_env, key}, Application.fetch_env(@app, key))
    Application.put_env(@app, key, value)
  end

  defp maybe_mirror_app_env_change(_spec, _value), do: :ok

  defp maybe_apply_live_change(%{live_apply: {:state, server, state_key}}, value) do
    remember_live_state_original(server, state_key)

    case Process.whereis(server) do
      nil -> :ok
      _pid -> _ = server.update_runtime(%{state_key => value}, 200)
    end

    :ok
  end

  defp maybe_apply_live_change(%{live_apply: {module, function}}, value)
       when is_atom(module) and is_atom(function) do
    _ = apply(module, function, [value])
    :ok
  end

  defp maybe_apply_live_change(_spec, _value), do: :ok

  defp apply_native_io_gateway_live_config do
    # Native gateway env remains the startup/persisted source, but live tuning
    # must also update Rust atomics directly. Relying on periodic native env
    # reads caused Dashboard/runtime_env to diverge from actual gateway limits.
    @native_io_gateway_fields
    |> Map.new(fn spec ->
      {String.to_atom(spec.key), current_env_field_value(spec)}
    end)
    |> FFmpegIngest.configure_native_io_gateway()

    :ok
  end

  defp apply_direct_archive_live_config do
    @direct_archive_fields
    |> Map.new(fn spec ->
      {String.to_atom(spec.key), current_env_field_value(spec)}
    end)
    |> FFmpegIngest.configure_direct_archive()

    :ok
  end

  defp current_env_field_value(spec) do
    env_name = Map.get(spec, :env_name) || env_name_for(spec.key)

    value =
      case System.get_env(env_name) do
        nil -> Map.fetch!(spec, :default)
        raw -> parse_for_snapshot(spec, raw)
      end

    case normalize_value(spec, value) do
      {:ok, normalized} -> normalized
      {:error, _reason} -> Map.fetch!(spec, :default)
    end
  end

  defp remember_live_state_original(server, state_key) do
    case {Map.has_key?(originals(), {:state, server, state_key}), Process.whereis(server)} do
      {true, _pid} ->
        :ok

      {false, nil} ->
        :ok

      {false, pid} ->
        state = :sys.get_state(pid, 200)
        remember_original({:state, server, state_key}, Map.get(state, state_key))
    end
  catch
    :exit, _reason -> :ok
  end

  defp apply_disk_io_lane_changes(lane, changes) do
    case Process.whereis(DiskIoScheduler) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, DiskIoScheduler}}

      pid ->
        state = :sys.get_state(pid, 2_000)
        current = Map.get(state.lanes, lane, %{})

        Enum.each(changes, fn %{spec: spec} ->
          remember_original(
            {:state, DiskIoScheduler, {:lane, lane, spec.state_key}},
            Map.get(current, spec.state_key)
          )
        end)

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case DiskIoScheduler.update_runtime(%{lane_limits: %{lane => updates}}, 2_000) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, DiskIoScheduler, reason}}
  end

  defp apply_state_changes(DiskIoScheduler, changes) do
    case Process.whereis(DiskIoScheduler) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, DiskIoScheduler}}

      pid ->
        state = :sys.get_state(pid, 2_000)
        keys = Enum.map(changes, & &1.spec.state_key)

        Enum.each(keys, fn key ->
          remember_original({:state, DiskIoScheduler, key}, Map.get(state, key))
        end)

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case DiskIoScheduler.update_runtime(updates, 2_000) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, DiskIoScheduler, reason}}
  end

  defp apply_state_changes(ArchiveIndexQueue, changes) do
    case Process.whereis(ArchiveIndexQueue) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, ArchiveIndexQueue}}

      _pid ->
        stats = ArchiveIndexQueue.stats(500, include_catalog_queue: false)

        Enum.each(changes, fn %{spec: spec} ->
          case Map.fetch(stats, spec.stat_key) do
            {:ok, value} -> remember_original({:state, ArchiveIndexQueue, spec.state_key}, value)
            :error -> :ok
          end
        end)

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case ArchiveIndexQueue.update_runtime(updates, 2_000) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, ArchiveIndexQueue, reason}}
  end

  defp apply_state_changes(ArchiveCatalogQueue, changes) do
    case Process.whereis(ArchiveCatalogQueue) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, ArchiveCatalogQueue}}

      pid ->
        state = :sys.get_state(pid, 2_000)
        keys = Enum.map(changes, & &1.spec.state_key)

        Enum.each(keys, fn key ->
          remember_original({:state, ArchiveCatalogQueue, key}, Map.get(state, key))
        end)

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case ArchiveCatalogQueue.update_runtime(updates, 2_000) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, ArchiveCatalogQueue, reason}}
  end

  defp apply_state_changes(IndexMutationQueue, changes) do
    case Process.whereis(IndexMutationQueue) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, IndexMutationQueue}}

      _pid ->
        stats = IndexMutationQueue.stats(timeout: 500, include_shards: false)

        Enum.each(changes, fn %{spec: spec} ->
          case Map.fetch(stats, spec.stat_key) do
            {:ok, value} -> remember_original({:state, IndexMutationQueue, spec.state_key}, value)
            :error -> :ok
          end
        end)

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case IndexMutationQueue.update_runtime(updates, 2_000) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, IndexMutationQueue, reason}}
  end

  defp apply_state_changes(DeleteQueue, changes) do
    case Process.whereis(DeleteQueue) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, DeleteQueue}}

      _pid ->
        stats = DeleteQueue.stats(500)
        keys = Enum.map(changes, & &1.spec.state_key)

        Enum.each(changes, fn %{spec: spec} ->
          case Map.fetch(stats, spec.stat_key) do
            {:ok, value} -> remember_original({:state, DeleteQueue, spec.state_key}, value)
            :error -> :ok
          end
        end)

        with true <- :max_workers in keys,
             source when is_atom(source) and not is_nil(source) <-
               delete_queue_max_workers_source(stats) do
          remember_original(
            {:state, DeleteQueue, :max_workers_source},
            source
          )
        end

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case DeleteQueue.update_runtime(updates, 10_000) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, DeleteQueue, reason}}
  end

  defp apply_state_changes(server, changes)
       when server in [CameraIndexMaterializer, VolumeIndexMaterializer] do
    case Process.whereis(server) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, server}}

      _pid ->
        stats = server.stats(500)

        Enum.each(changes, fn %{spec: spec} ->
          case Map.fetch(stats, spec.stat_key) do
            {:ok, value} -> remember_original({:state, server, spec.state_key}, value)
            :error -> :ok
          end
        end)

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case server.update_runtime_async(updates) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, server, reason}}
  end

  defp apply_state_changes(server, changes) when server == Scheduler do
    case Process.whereis(server) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, server}}

      pid ->
        state = :sys.get_state(pid, 2_000)
        keys = Enum.map(changes, & &1.spec.state_key)

        Enum.each(keys, fn key ->
          remember_original({:state, server, key}, Map.get(state, key))
        end)

        if server == DeleteQueue and :max_workers in keys do
          remember_original(
            {:state, server, :max_workers_source},
            Map.get(state, :max_workers_source)
          )
        end

        updates = Map.new(changes, fn %{spec: spec, value: value} -> {spec.state_key, value} end)

        case server.update_runtime(updates, 2_000) do
          :ok -> :ok
          {:error, _reason} = error -> error
        end
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, server, reason}}
  end

  defp apply_state_changes(server, changes) do
    case Process.whereis(server) do
      nil ->
        {:error, {:runtime_tuning_process_not_running, server}}

      pid ->
        state = :sys.get_state(pid, 2_000)
        keys = Enum.map(changes, & &1.spec.state_key)

        Enum.each(keys, fn key ->
          remember_original({:state, server, key}, Map.get(state, key))
        end)

        if server == DeleteQueue and :max_workers in keys do
          remember_original(
            {:state, server, :max_workers_source},
            Map.get(state, :max_workers_source)
          )
        end

        :sys.replace_state(pid, fn current ->
          current
          |> apply_state_values(server, changes)
        end)

        :ok
    end
  catch
    :exit, reason -> {:error, {:runtime_tuning_state_patch_failed, server, reason}}
  end

  defp apply_state_values(state, server, changes) do
    Enum.reduce(changes, state, fn %{spec: spec, value: value}, acc ->
      acc
      |> Map.put(spec.state_key, value)
      |> maybe_mark_runtime_source(server, spec.state_key)
    end)
  end

  defp maybe_mark_runtime_source(state, DeleteQueue, :max_workers) do
    Map.put(state, :max_workers_source, :runtime)
  end

  defp maybe_mark_runtime_source(state, _server, _state_key), do: state

  defp delete_queue_max_workers_source(%{maxWorkersSource: source}) when is_binary(source),
    do: String.to_atom(source)

  defp delete_queue_max_workers_source(%{"maxWorkersSource" => source}) when is_binary(source),
    do: String.to_atom(source)

  defp delete_queue_max_workers_source(_stats), do: nil

  defp restore_env(env_name, nil), do: System.delete_env(env_name)
  defp restore_env(env_name, value) when is_binary(value), do: System.put_env(env_name, value)

  defp restore_app_env(key, :error), do: Application.delete_env(@app, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(@app, key, value)

  defp restore_state(ArchiveCatalogQueue, state_key, value) do
    _ = ArchiveCatalogQueue.update_runtime(%{state_key => value}, 2_000)
    :ok
  end

  defp restore_state(ArchiveIndexQueue, state_key, value) do
    _ = ArchiveIndexQueue.update_runtime(%{state_key => value}, 2_000)
    :ok
  end

  defp restore_state(IndexMutationQueue, state_key, value) do
    _ = IndexMutationQueue.update_runtime(%{state_key => value}, 2_000)
    :ok
  end

  defp restore_state(server, state_key, value)
       when server in [CameraIndexMaterializer, VolumeIndexMaterializer] do
    _ = server.update_runtime_async(%{state_key => value})
    :ok
  end

  defp restore_state(server, state_key, value)
       when server in [DeleteQueue, Scheduler] do
    _ = server.update_runtime(%{state_key => value}, 2_000)
    :ok
  end

  defp restore_state(DiskIoScheduler, {:lane, lane, state_key}, value) do
    _ = DiskIoScheduler.update_runtime(%{lane_limits: %{lane => %{state_key => value}}}, 2_000)
    :ok
  end

  defp restore_state(DiskIoScheduler, state_key, value) do
    _ = DiskIoScheduler.update_runtime(%{state_key => value}, 2_000)
    :ok
  end

  defp restore_state(server, state_key, value) do
    case Process.whereis(server) do
      nil ->
        :ok

      pid ->
        :sys.replace_state(pid, fn state -> Map.put(state, state_key, value) end)
        :ok
    end
  catch
    :exit, _reason -> :ok
  end

  defp maybe_restore_scheduler_enabled_from_config(originals) do
    changed_config? =
      Map.has_key?(originals, {:env, "SESAME_DVR_RETENTION_SCHEDULER_ENABLED"}) or
        Map.has_key?(originals, {:app_env, :retention_scheduler_enabled})

    state_restored? = Map.has_key?(originals, {:state, Scheduler, :enabled})

    if changed_config? and not state_restored? do
      case Process.whereis(Scheduler) do
        nil -> :ok
        _pid -> _ = Scheduler.update_runtime(%{enabled: scheduler_enabled_from_config()}, 200)
      end
    end

    :ok
  end

  defp scheduler_enabled_from_config do
    Application.get_env(@app, :retention_scheduler_enabled, true) != false and
      env_enabled?("SESAME_DVR_RETENTION_SCHEDULER_ENABLED")
  end

  defp env_enabled?(name) do
    case System.get_env(name) do
      nil -> true
      value -> String.trim(value) not in ["0", "false", "FALSE", "no", "NO"]
    end
  end

  defp startup_env_plan(%{sections: sections, stats: stats}) when is_list(sections) do
    Enum.reduce(sections, {[], [], []}, fn section, {env_names, entries, skipped} ->
      section_id = section.id

      section.fields
      |> Enum.reduce({env_names, entries, skipped}, fn field, acc ->
        startup_env_plan_field(section_id, field, stats, acc)
      end)
    end)
    |> then(fn {env_names, entries, skipped} ->
      {Enum.reverse(env_names), Enum.reverse(entries), Enum.reverse(skipped)}
    end)
  end

  defp startup_env_plan(_snapshot), do: {[], [], []}

  defp startup_env_plan_field(section_id, field, stats, {env_names, entries, skipped}) do
    spec = field_spec(section_id, field.key)
    env_name = if spec, do: startup_env_name(section_id, spec)

    cond do
      is_nil(spec) or is_nil(env_name) ->
        {env_names, entries, skipped}

      field.source == "unavailable" or is_nil(field.value) ->
        {env_names, entries,
         [
           %{
             section: section_id,
             key: field.key,
             reason: Map.get(field, :error) || "unavailable"
           }
           | skipped
         ]}

      true ->
        env_names = [env_name | env_names]

        if startup_field_persisted?(section_id, spec, field, stats) do
          entry = %{
            name: env_name,
            value: env_value(field.value),
            section: section_id,
            key: field.key
          }

          {env_names, [entry | entries], skipped}
        else
          {env_names, entries, skipped}
        end
    end
  end

  defp startup_field_persisted?("deleteQueue", %{key: "max_workers"}, field, stats) do
    source =
      stats
      |> Map.get(:deleteQueue, %{})
      |> Map.get(:maxWorkersSource)

    source in ["env", "app_env", "opts", "runtime"] or
      field.source in ["runtime_state", "runtime_env", "runtime_app_env", "env", "app_env"] or
      (not is_nil(source) and source != "storage_volumes")
  end

  defp startup_field_persisted?(section_id, spec, field, _stats) do
    field.source in ["runtime_state", "runtime_env", "runtime_app_env", "env", "app_env"] or
      not startup_default_value?(section_id, spec, field.value)
  end

  defp startup_default_value?(section_id, spec, value) do
    case startup_default(section_id, spec) do
      {:ok, default} -> values_equal?(spec, value, default)
      :error -> false
    end
  end

  defp startup_default(_section_id, %{default: default}), do: {:ok, default}

  defp startup_default("deleteQueue", %{key: key}) do
    Map.fetch(@delete_queue_defaults, key)
  end

  defp startup_default(section_id, %{key: key}) do
    Map.fetch(@state_startup_defaults, "#{section_id}.#{key}")
  end

  defp values_equal?(%{type: :number}, left, right) do
    case {parse_number(left), parse_number(right)} do
      {{:ok, left}, {:ok, right}} -> left == right
      _other -> left == right
    end
  end

  defp values_equal?(_spec, left, right), do: left == right

  defp startup_env_name(_section_id, %{env_name: env_name}) when is_binary(env_name), do: env_name

  defp startup_env_name("retentionScheduler", %{key: "enabled"}),
    do: "SESAME_DVR_RETENTION_SCHEDULER_ENABLED"

  defp startup_env_name("deleteQueue", %{key: key}),
    do: "SESAME_DVR_RETENTION_DELETE_QUEUE_" <> (key |> String.upcase())

  defp startup_env_name("archiveIndexQueue", %{key: "max_segments_per_batch"}),
    do: "SESAME_DVR_ARCHIVE_INDEX_MAX_SEGMENTS_PER_BATCH"

  defp startup_env_name("archiveIndexQueue", %{key: "hour_flush_delay_ms"}),
    do: "SESAME_DVR_ARCHIVE_INDEX_HOUR_FLUSH_DELAY_MS"

  defp startup_env_name("archiveCatalogQueue", %{key: "enabled"}),
    do: "SESAME_DVR_ARCHIVE_CATALOG_QUEUE_ENABLED"

  defp startup_env_name("archiveCatalogQueue", %{key: "catalog_flush_max_updates"}),
    do: "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_UPDATES"

  defp startup_env_name("archiveCatalogQueue", %{key: "catalog_flush_max_cameras"}),
    do: "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MAX_CAMERAS"

  defp startup_env_name("archiveCatalogQueue", %{key: "catalog_flush_delay_ms"}),
    do: "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FLUSH_MS"

  defp startup_env_name("archiveCatalogQueue", %{key: "catalog_force_flush_ms"}),
    do: "SESAME_DVR_ARCHIVE_INDEX_CATALOG_FORCE_FLUSH_MS"

  defp startup_env_name("retentionIndexQueue", %{key: "flush_delay_ms"}),
    do: "SESAME_DVR_RETENTION_INDEX_MUTATION_FLUSH_MS"

  defp startup_env_name("retentionIndexQueue", %{key: "force_flush_ms"}),
    do: "SESAME_DVR_RETENTION_INDEX_MUTATION_FORCE_FLUSH_MS"

  defp startup_env_name("cameraIndexMaterializer", %{key: "enabled"}),
    do: "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_ENABLED"

  defp startup_env_name("cameraIndexMaterializer", %{key: "idle_delay_ms"}),
    do: "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_IDLE_MS"

  defp startup_env_name("cameraIndexMaterializer", %{key: "slice_delay_ms"}),
    do: "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_SLICE_DELAY_MS"

  defp startup_env_name("cameraIndexMaterializer", %{key: "max_cameras_per_slice"}),
    do: "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_CAMERAS_PER_SLICE"

  defp startup_env_name("cameraIndexMaterializer", %{key: "max_workers"}),
    do: "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS"

  defp startup_env_name("cameraIndexMaterializer", %{key: "max_workers_per_volume"}),
    do: "SESAME_DVR_CAMERA_INDEX_MATERIALIZER_MAX_WORKERS_PER_VOLUME"

  defp startup_env_name("cameraIndexDirtyJournal", %{key: "flush_interval_ms"}),
    do: "SESAME_DVR_CAMERA_INDEX_DIRTY_JOURNAL_FLUSH_INTERVAL_MS"

  defp startup_env_name("volumeIndexMaterializer", %{key: "enabled"}),
    do: "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_ENABLED"

  defp startup_env_name("volumeIndexMaterializer", %{key: "idle_delay_ms"}),
    do: "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_IDLE_MS"

  defp startup_env_name("volumeIndexMaterializer", %{key: "slice_delay_ms"}),
    do: "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_SLICE_DELAY_MS"

  defp startup_env_name("volumeIndexMaterializer", %{key: "max_volumes_per_tick"}),
    do: "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_VOLUMES_PER_TICK"

  defp startup_env_name("volumeIndexMaterializer", %{key: "max_cameras_per_slice"}),
    do: "SESAME_DVR_VOLUME_INDEX_MATERIALIZER_MAX_CAMERAS_PER_SLICE"

  defp startup_env_name(_section_id, %{apply: :env, key: key}), do: env_name_for(key)

  defp startup_env_name(_section_id, %{apply: :app_env, key: key}),
    do: RuntimeEnv.env_name(String.to_atom(key))

  defp startup_env_name(_section_id, _spec), do: nil

  defp startup_env_file_path(opts) do
    Keyword.get(opts, :env_file) ||
      System.get_env("SESAME_DVR_ENV_FILE") ||
      Path.join(SesameDvr.state_dir(), "sesame-dvr.env")
  end

  defp read_optional_file(path) do
    case File.read(path) do
      {:ok, data} -> {:ok, data}
      {:error, :enoent} -> {:ok, ""}
      {:error, reason} -> {:error, {:read_startup_env_failed, path, reason}}
    end
  end

  defp write_startup_env_file(path, current, env_names, entries) do
    env_name_set = MapSet.new(env_names)
    {kept_lines, removed_keys} = filter_startup_env_lines(current, env_name_set)
    lines = trim_trailing_blank_lines(kept_lines) ++ Enum.map(entries, &startup_env_line/1)
    data = Enum.join(lines, "\n") <> if(lines == [], do: "", else: "\n")
    tmp_path = "#{path}.tmp.#{System.unique_integer([:positive])}"

    with :ok <- File.write(tmp_path, data),
         :ok <- File.chmod(tmp_path, 0o640),
         :ok <- File.rename(tmp_path, path) do
      {:ok,
       %{
         removed: length(removed_keys),
         removedKeys: removed_keys
       }}
    else
      {:error, reason} ->
        _ = File.rm(tmp_path)
        {:error, {:write_startup_env_failed, path, reason}}
    end
  end

  defp filter_startup_env_lines(data, env_name_set) do
    data
    |> String.split("\n", trim: false)
    |> Enum.reduce({[], []}, fn line, {lines, removed} ->
      case startup_env_line_key(line) do
        key when is_binary(key) ->
          if MapSet.member?(env_name_set, key) do
            {lines, [key | removed]}
          else
            {[line | lines], removed}
          end

        nil ->
          {[line | lines], removed}
      end
    end)
    |> then(fn {lines, removed} -> {Enum.reverse(lines), Enum.reverse(removed)} end)
  end

  defp startup_env_line_key(line) do
    trimmed = String.trim_leading(line)

    cond do
      trimmed == "" or String.starts_with?(trimmed, "#") ->
        nil

      true ->
        case Regex.run(~r/^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=/, trimmed) do
          [_, key] -> key
          _other -> nil
        end
    end
  end

  defp startup_env_line(%{name: name, value: value}), do: name <> "=" <> env_quote(value)

  defp trim_trailing_blank_lines(lines) do
    lines
    |> Enum.reverse()
    |> Enum.drop_while(&(&1 == ""))
    |> Enum.reverse()
  end

  defp env_quote(value) do
    "'" <> String.replace(to_string(value), "'", "'\\''") <> "'"
  end

  defp stats_snapshot do
    %{
      retentionScheduler: safe_call(fn -> Scheduler.metrics(500) end),
      deleteQueue: safe_call(fn -> DeleteQueue.stats(500) end),
      archiveIndexQueue:
        safe_call(fn ->
          ArchiveIndexQueue.stats(500,
            include_catalog_queue: false,
            source: :runtime_tuning_snapshot
          )
        end),
      archiveCatalogQueue:
        safe_call(fn -> ArchiveCatalogQueue.stats(500, source: :runtime_tuning_snapshot) end),
      retentionIndexQueue:
        safe_call(fn -> IndexMutationQueue.stats(timeout: 500, include_shards: false) end),
      cameraIndexMaterializer: safe_call(fn -> CameraIndexMaterializer.stats(500) end),
      cameraIndexDirtyJournal: safe_call(fn -> CameraIndexDirtyJournal.stats(500) end),
      volumeIndexMaterializer: safe_call(fn -> VolumeIndexMaterializer.stats(500) end),
      diskIoScheduler: safe_call(fn -> DiskIoScheduler.stats(500) end)
    }
  end

  defp safe_call(fun) do
    fun.()
  catch
    :exit, reason -> %{status: "unavailable", reason: unavailable_reason(reason)}
    kind, reason -> %{status: "unavailable", reason: inspect({kind, reason})}
  end

  defp unavailable_reason({:noproc, {GenServer, :call, _call}}), do: "process_not_running"
  defp unavailable_reason(reason), do: inspect(reason)

  defp env_name_for(key) do
    "SESAME_DVR_" <> (key |> to_string() |> String.upcase())
  end

  defp env_source(env_name, value) do
    case Map.fetch(originals(), {:env, env_name}) do
      {:ok, original} when original != value -> "runtime_env"
      _other -> "env"
    end
  end

  defp app_env_source(key, value) do
    case Map.fetch(originals(), {:app_env, key}) do
      {:ok, {:ok, original}} when original != value -> "runtime_app_env"
      {:ok, :error} -> "runtime_app_env"
      _other -> "app_env"
    end
  end

  defp state_source(server, state_key) do
    if Map.has_key?(originals(), {:state, server, state_key}) do
      "runtime_state"
    else
      "state"
    end
  end

  defp parse_for_snapshot(%{type: :integer}, value) do
    case parse_integer(value) do
      {:ok, int} -> int
      :error -> value
    end
  end

  defp parse_for_snapshot(%{type: :number}, value) do
    case parse_number(value) do
      {:ok, number} -> number
      :error -> value
    end
  end

  defp parse_for_snapshot(%{type: :boolean}, value), do: normalize_bool(value)
  defp parse_for_snapshot(%{type: :enum}, nil), do: "default"
  defp parse_for_snapshot(%{type: :enum}, value), do: to_string(value)
  defp parse_for_snapshot(%{type: :string}, nil), do: nil
  defp parse_for_snapshot(%{type: :string}, value), do: to_string(value)

  defp normalize_snapshot_value(%{type: :enum}, nil), do: "default"
  defp normalize_snapshot_value(_spec, value), do: value

  defp parse_integer(value) when is_integer(value), do: {:ok, value}

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> {:ok, int}
      _other -> :error
    end
  end

  defp parse_integer(_value), do: :error

  defp parse_number(value) when is_integer(value), do: {:ok, value / 1}
  defp parse_number(value) when is_float(value), do: {:ok, value}

  defp parse_number(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} -> {:ok, number}
      _other -> :error
    end
  end

  defp parse_number(_value), do: :error

  defp normalize_bool(value)
       when value in [true, 1, "1", "true", "TRUE", "yes", "YES", "on", "ON"],
       do: true

  defp normalize_bool(value)
       when value in [false, 0, "0", "false", "FALSE", "no", "NO", "off", "OFF"],
       do: false

  defp normalize_bool(value), do: value

  defp env_value(value) when is_boolean(value), do: if(value, do: "1", else: "0")
  defp env_value(value), do: to_string(value)

  defp remember_original(key, value) do
    originals = originals()

    unless Map.has_key?(originals, key) do
      :persistent_term.put(@originals_key, Map.put(originals, key, value))
    end
  end

  defp originals do
    :persistent_term.get(@originals_key, %{})
  end

  defp log_changes(event, changes) do
    EventLogStore.append(:warning, "Runtime tuning changed", %{
      source: "system",
      event: event,
      changes:
        Enum.map(changes, fn %{section: section, key: key, value: value} ->
          %{section: section, key: key, value: value}
        end)
    })
  end
end
