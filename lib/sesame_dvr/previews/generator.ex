defmodule SesameDvr.Previews.Generator do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Previews.JPEGGeneratorQueue
  alias SesameDvr.Previews.MemoryCache
  alias SesameDvr.Previews.NativeQueue
  alias SesameDvr.Profiling
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RawFileIO

  @commit_attempt_table :sesame_dvr_preview_commit_attempts

  @jpeg_preview_widths %{
    "240p" => 240,
    "320p" => 320,
    "480p" => 480,
    "720p" => 720,
    "1080p" => 1080,
    "original" => nil
  }

  def generate(camera_name) when is_binary(camera_name) do
    Profiling.span("previews.generator.generate", %{camera: camera_name}, fn ->
      do_generate(camera_name)
    end)
  end

  def generate(camera_name, %{relative: _relative, full_path: _full_path} = entry)
      when is_binary(camera_name) do
    Profiling.span("previews.generator.generate", %{camera: camera_name}, fn ->
      do_generate(camera_name, entry)
    end)
  end

  def generate_async(camera_name, %{relative: _relative, full_path: _full_path} = entry)
      when is_binary(camera_name) do
    Profiling.span("previews.generator.enqueue", %{camera: camera_name}, fn ->
      do_generate_async(camera_name, entry)
    end)
  end

  def generate_for_committed_segment(
        camera_name,
        %{relative: _relative, full_path: _full_path} = entry
      )
      when is_binary(camera_name) do
    config = Store.get()

    with true <- config.preview_enabled != false,
         %Camera{} = camera <- camera_by_name(config, camera_name),
         latest_key when is_binary(latest_key) <- preview_key(camera, entry),
         true <- preview_commit_due?(camera_name, latest_key, config.preview_min_interval_ms) do
      maybe_enqueue_committed_jpeg(config, camera_name, entry)
      maybe_start_committed_mp4_task(config, camera_name, entry)
    else
      _other -> :ok
    end
  end

  def generate(camera_name, %{relative: _relative, full_path: _full_path} = entry, format)
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    Profiling.span("previews.generator.generate", %{camera: camera_name, format: format}, fn ->
      do_generate(camera_name, entry, [format])
    end)
  end

  def preview_key(%Camera{archive_enabled: false} = camera, %{relative: relative} = entry)
      when is_binary(relative) do
    cond do
      Camera.static_image?(camera) ->
        nil

      StorageLayout.self_initializing?(relative) ->
        live_buffer_preview_key(entry)

      true ->
        preview_key(entry)
    end
  end

  def preview_key(_camera, entry), do: preview_key(entry)

  def preview_key(%{relative: relative, unix: unix})
      when is_binary(relative) and is_integer(unix) do
    if StorageLayout.self_initializing?(relative) do
      preview_key_from_unix(unix)
    end
  end

  def preview_key(_entry), do: nil

  def preview_path(%Config{} = config, camera_name, entry) when is_binary(camera_name) do
    preview_path(config, camera_name, entry, :mp4)
  end

  def preview_path(%Config{} = config, camera_name, entry, format)
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    ArchiveStorage.preview_path_for_entry(config, camera_name, entry, format)
  end

  def live_buffer_preview_path(%Config{} = config, camera_name, entry, format)
      when is_binary(camera_name) and format in [:mp4, :jpg] do
    with %Camera{} = camera <- camera_by_name(config, camera_name) do
      live_buffer_preview_path(config, camera, entry, format)
    end
  end

  def live_buffer_preview_path(%Config{} = config, %Camera{} = camera, entry, format)
      when format in [:mp4, :jpg] do
    with true <- live_buffer_preview_camera?(camera),
         %{relative: relative} when is_binary(relative) <- entry,
         true <- StorageLayout.self_initializing?(relative),
         %Volume{} = volume <- live_buffer_preview_volume(config, entry) do
      ArchiveStorage.preview_path_for_entry(volume, camera.name, entry, format)
    else
      _other -> nil
    end
  end

  def mp4_target_for_segment_target(%Config{} = config, %Camera{} = camera, target)
      when is_map(target) do
    with true <- config.preview_enabled != false,
         true <- config.preview_mp4_cache_enabled,
         false <- Camera.static_image?(camera),
         entry <- segment_target_entry(target),
         mode <- preview_target_mode(camera, entry),
         target <- mp4_target_for_mode(config, camera, entry, mode) do
      Map.merge(target, %{
        format: :mp4,
        duration: config.preview_duration,
        settings_hash: preview_settings_hash(config, :mp4),
        min_interval_ms: max(normalize_min_interval_ms(config.preview_min_interval_ms), 0)
      })
    else
      _other -> nil
    end
  end

  defp do_generate(camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      nil ->
        :ok

      %{relative: _relative, full_path: _full_path} = entry ->
        do_generate(camera_name, entry)
    end
  end

  defp do_generate(camera_name, %{relative: _relative, full_path: _full_path} = entry) do
    do_generate(camera_name, entry, [:jpg, :mp4])
  end

  defp do_generate_async(
         camera_name,
         %{relative: relative, full_path: full_path} = entry,
         formats \\ [:jpg, :mp4]
       ) do
    config = Store.get()

    if StorageLayout.self_initializing?(relative) do
      enqueue_self_initializing_previews(
        config,
        camera_name,
        full_path,
        entry,
        MapSet.new(formats)
      )
    else
      :ok
    end
  end

  defp do_generate(camera_name, %{relative: relative, full_path: full_path} = entry, formats) do
    config = Store.get()

    if StorageLayout.self_initializing?(relative) do
      generate_self_initializing_previews(config, camera_name, full_path, entry, formats)
    else
      :ok
    end
  end

  defp preview_commit_due?(camera_name, latest_key, min_interval_ms) do
    now_ms = System.monotonic_time(:millisecond)
    min_interval_ms = max(normalize_min_interval_ms(min_interval_ms), 0)
    table = ensure_commit_attempt_table()

    due? =
      case :ets.lookup(table, camera_name) do
        [{^camera_name, ^latest_key, _last_attempted_at_ms}] ->
          false

        [{^camera_name, _last_key, last_attempted_at_ms}]
        when is_integer(last_attempted_at_ms) and min_interval_ms > 0 ->
          now_ms - last_attempted_at_ms >= min_interval_ms

        _other ->
          true
      end

    if due? do
      :ets.insert(table, {camera_name, latest_key, now_ms})
    end

    due?
  end

  defp normalize_min_interval_ms(value) when is_integer(value), do: value
  defp normalize_min_interval_ms(_value), do: 0

  defp maybe_enqueue_committed_jpeg(%Config{preview_jpeg_enabled: true}, camera_name, entry) do
    case JPEGGeneratorQueue.enqueue(camera_name, entry) do
      :ok ->
        :ok

      {:error, reason} ->
        Logger.debug("jpeg preview enqueue failed for #{camera_name}: #{inspect(reason)}")
        :ok

      _other ->
        :ok
    end
  end

  defp maybe_enqueue_committed_jpeg(_config, _camera_name, _entry), do: :ok

  defp maybe_start_committed_mp4_task(
         %Config{preview_mp4_cache_enabled: true},
         camera_name,
         entry
       ) do
    start_committed_preview_task(camera_name, entry, [:mp4])
  end

  defp maybe_start_committed_mp4_task(_config, _camera_name, _entry), do: :ok

  defp start_committed_preview_task(camera_name, entry, formats) do
    case Task.Supervisor.start_child(SesameDvr.PreviewTaskSupervisor, fn ->
           Process.flag(:priority, :low)

           Profiling.span("previews.generator.commit_enqueue", %{camera: camera_name}, fn ->
             do_generate_async(camera_name, entry, formats)
           end)
         end) do
      {:ok, _pid} ->
        :ok

      {:error, reason} ->
        Logger.debug(
          "failed to start committed preview task for #{camera_name}: #{inspect(reason)}"
        )

        :ok
    end
  catch
    :exit, reason ->
      Logger.debug(
        "failed to schedule committed preview task for #{camera_name}: #{inspect(reason)}"
      )

      :ok
  end

  defp ensure_commit_attempt_table do
    case :ets.whereis(@commit_attempt_table) do
      :undefined ->
        try do
          :ets.new(@commit_attempt_table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError ->
            case :ets.whereis(@commit_attempt_table) do
              :undefined -> ensure_commit_attempt_table()
              table -> table
            end
        end

      table ->
        table
    end
  end

  defp segment_target_entry(target) when is_map(target) do
    %{
      relative: Map.get(target, :relative),
      full_path: Map.get(target, :segment_path),
      hour_key: Map.get(target, :hour_key),
      unix: unix_from_target(target),
      unix_ms: Map.get(target, :unix_ms),
      layout: Map.get(target, :layout, :archive_fmp4),
      volume_id: Map.get(target, :volume_id)
    }
  end

  defp unix_from_target(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: div(unix_ms, 1_000)
  defp unix_from_target(%{unix: unix}) when is_integer(unix), do: unix
  defp unix_from_target(_target), do: nil

  defp preview_target_mode(%Camera{archive_enabled: false}, %{volume_id: volume_id})
       when is_binary(volume_id) do
    if volume_id == LiveBuffer.memory_volume_id(),
      do: :memory_live_buffer,
      else: :disk_live_buffer
  end

  defp preview_target_mode(_camera, _entry), do: :archive

  defp mp4_target_for_mode(_config, _camera, _entry, :memory_live_buffer) do
    %{
      mode: :memory_live_buffer,
      path: "",
      tmp_path: ""
    }
  end

  defp mp4_target_for_mode(config, camera, entry, mode)
       when mode in [:archive, :disk_live_buffer] do
    with preview_path when is_binary(preview_path) <-
           preview_path(config, camera.name, entry, :mp4) do
      %{
        mode: mode,
        path: preview_path,
        tmp_path: preview_tmp_path(preview_path)
      }
    end
  end

  defp mp4_target_for_mode(_config, _camera, _entry, _mode), do: nil

  defp preview_tmp_path(preview_path) when is_binary(preview_path) do
    "#{preview_path}.#{System.unique_integer([:positive, :monotonic])}.tmp"
  end

  defp preview_key_from_unix(unix) do
    with {:ok, datetime} <- DateTime.from_unix(unix),
         {:ok, preview_parts} <-
           Timestamps.preview_local_from_utc_parts(
             datetime.year,
             datetime.month,
             datetime.day,
             datetime.hour,
             datetime.minute,
             datetime.second
           ) do
      Path.join([preview_parts.day_dir, preview_parts.hour_dir, preview_parts.minute_key])
    else
      _other -> nil
    end
  end

  defp live_buffer_preview_key(%{relative: relative}) when is_binary(relative), do: relative

  defp live_buffer_preview_key(%{unix_ms: unix_ms}) when is_integer(unix_ms),
    do: "live/#{unix_ms}"

  defp live_buffer_preview_key(%{unix: unix}) when is_integer(unix), do: "live/#{unix}"
  defp live_buffer_preview_key(_entry), do: nil

  def jpeg_preview_width(%Config{preview_jpeg_scale: preview_jpeg_scale}) do
    jpeg_preview_width(preview_jpeg_scale)
  end

  def jpeg_preview_width(preview_jpeg_scale) when is_binary(preview_jpeg_scale) do
    Map.get(@jpeg_preview_widths, String.downcase(preview_jpeg_scale), 320)
  end

  def jpeg_preview_width(_preview_jpeg_scale), do: 320

  defp generate_self_initializing_previews(config, camera_name, segment_path, entry, formats) do
    formats = MapSet.new(formats)

    if memory_live_buffer_preview_entry?(entry) do
      generate_memory_live_buffer_previews(config, camera_name, segment_path, entry, formats)
    else
      generate_file_self_initializing_previews(config, camera_name, segment_path, entry, formats)
    end
  end

  defp generate_file_self_initializing_previews(config, camera_name, segment_path, entry, formats) do
    live_buffer_preview? = live_buffer_preview_entry?(config, camera_name, entry)

    mp4_path =
      if MapSet.member?(formats, :mp4) and config.preview_mp4_cache_enabled do
        preview_path(config, camera_name, entry, :mp4)
      end

    jpg_path =
      if MapSet.member?(formats, :jpg) and config.preview_jpeg_enabled do
        preview_path(config, camera_name, entry, :jpg)
      end

    output_paths =
      [
        mp4_path,
        jpg_path
      ]
      |> Enum.filter(&is_binary/1)

    if output_paths == [] do
      :ok
    else
      with :ok <- ensure_preview_dirs(output_paths) do
        jpg_result =
          if is_binary(jpg_path) do
            maybe_run_self_initializing_preview_jpeg_ffmpeg(
              config,
              camera_name,
              segment_path,
              jpg_path,
              overwrite?: live_buffer_preview?
            )
          else
            :ok
          end

        mp4_result =
          if config.preview_mp4_cache_enabled and is_binary(mp4_path) do
            maybe_run_self_initializing_preview_ffmpeg(
              camera_name,
              config.preview_duration,
              segment_path,
              mp4_path,
              overwrite?: live_buffer_preview?
            )
          else
            :ok
          end

        if live_buffer_preview? do
          maybe_replace_live_buffer_preview(
            config,
            camera_name,
            entry,
            :jpg,
            jpg_path,
            jpg_result
          )

          maybe_replace_live_buffer_preview(
            config,
            camera_name,
            entry,
            :mp4,
            mp4_path,
            mp4_result
          )
        else
          maybe_index_preview(config, camera_name, entry, :jpg, jpg_path, jpg_result)
          maybe_index_preview(config, camera_name, entry, :mp4, mp4_path, mp4_result)
        end

        combined_result([mp4_result, jpg_result])
      end
    end
  end

  defp enqueue_self_initializing_previews(config, camera_name, segment_path, entry, formats) do
    cond do
      memory_live_buffer_preview_entry?(entry) ->
        generate_memory_live_buffer_previews(
          config,
          camera_name,
          segment_path,
          entry,
          formats
        )

      live_buffer_preview_entry?(config, camera_name, entry) ->
        generate_file_self_initializing_previews(
          config,
          camera_name,
          segment_path,
          entry,
          formats
        )

      true ->
        case native_preview_intent(config, camera_name, segment_path, entry, formats) do
          {:ok, intent} ->
            case NativeQueue.enqueue(intent) do
              :ok ->
                :ok

              :unavailable ->
                generate_file_self_initializing_previews(
                  config,
                  camera_name,
                  segment_path,
                  entry,
                  formats
                )

              {:error, _reason} ->
                generate_file_self_initializing_previews(
                  config,
                  camera_name,
                  segment_path,
                  entry,
                  formats
                )
            end

          :skip ->
            :ok
        end
    end
  end

  defp native_preview_intent(config, camera_name, segment_path, entry, formats) do
    with volume_id when is_binary(volume_id) <- Map.get(entry, :volume_id),
         %Volume{} = volume <- Config.storage_volume(config, volume_id),
         hour_key when is_binary(hour_key) <- Map.get(entry, :hour_key),
         unix_ms when is_integer(unix_ms) <- entry_unix_ms(entry) do
      mp4_path =
        if MapSet.member?(formats, :mp4) and config.preview_mp4_cache_enabled do
          preview_path(config, camera_name, entry, :mp4)
        end

      jpg_path =
        if MapSet.member?(formats, :jpg) and config.preview_jpeg_enabled do
          preview_path(config, camera_name, entry, :jpg)
        end

      if is_binary(mp4_path) or is_binary(jpg_path) do
        preview_dir =
          [mp4_path, jpg_path]
          |> Enum.find(&is_binary/1)
          |> Path.dirname()

        writer_id = HourIndex.writer_id_for_volume(volume)

        {:ok,
         %{
           camera: camera_name,
           volume_id: volume.id,
           volume_root: volume.root,
           writer_id: writer_id,
           segment_path: segment_path,
           hour_key: hour_key,
           unix_ms: unix_ms,
           preview_dir: preview_dir,
           hour_pidx_path: "",
           camera_pidx_path: "",
           jpg_path: jpg_path,
           mp4_path: mp4_path,
           jpg_settings_hash: preview_settings_hash(config, :jpg),
           mp4_settings_hash: preview_settings_hash(config, :mp4),
           preview_duration: config.preview_duration,
           jpeg_width: jpeg_preview_width(config) || 0,
           overwrite: false,
           queued_ms: System.system_time(:millisecond)
         }}
      else
        :skip
      end
    else
      _other -> :skip
    end
  end

  defp generate_memory_live_buffer_previews(config, camera_name, segment_path, entry, formats) do
    jpg_result =
      if MapSet.member?(formats, :jpg) and config.preview_jpeg_enabled do
        run_memory_live_buffer_jpeg_preview(config, camera_name, segment_path, entry)
      else
        :ok
      end

    mp4_result =
      if MapSet.member?(formats, :mp4) and config.preview_mp4_cache_enabled do
        run_memory_live_buffer_mp4_preview(config, camera_name, segment_path, entry)
      else
        :ok
      end

    combined_result([mp4_result, jpg_result])
  end

  defp run_memory_live_buffer_mp4_preview(config, camera_name, segment_path, entry) do
    with payload_ref when is_binary(payload_ref) <- Map.get(entry, :payload_ref),
         true <- preview_mp4_memory_export_available?(),
         {:ok, payload} <-
           preview_mp4_memory_export(payload_ref, segment_path, config.preview_duration) do
      MemoryCache.put_latest(
        camera_name,
        :mp4,
        payload,
        memory_preview_attrs(entry, segment_path)
      )
    else
      false ->
        Logger.debug("preview ffmpeg_nif memory mp4 unavailable for #{camera_name}")
        :error

      nil ->
        Logger.debug("preview memory mp4 skipped for #{camera_name}: missing live payload ref")
        :error

      {:error, reason} ->
        Logger.debug(
          "preview ffmpeg_nif memory mp4 failed for #{camera_name}: #{inspect(reason)}"
        )

        :error

      other ->
        Logger.debug("preview ffmpeg_nif memory mp4 failed for #{camera_name}: #{inspect(other)}")
        :error
    end
  end

  defp run_memory_live_buffer_jpeg_preview(config, camera_name, segment_path, entry) do
    with payload_ref when is_binary(payload_ref) <- Map.get(entry, :payload_ref),
         true <- preview_jpeg_memory_export_available?(),
         {:ok, payload} <-
           preview_jpeg_memory_export(payload_ref, segment_path, jpeg_preview_width(config) || 0) do
      MemoryCache.put_latest(
        camera_name,
        :jpg,
        payload,
        memory_preview_attrs(entry, segment_path)
      )
    else
      false ->
        Logger.debug("preview ffmpeg_nif memory jpeg unavailable for #{camera_name}")
        :error

      nil ->
        Logger.debug("preview memory jpeg skipped for #{camera_name}: missing live payload ref")
        :error

      {:error, reason} ->
        Logger.debug(
          "preview ffmpeg_nif memory jpeg failed for #{camera_name}: #{inspect(reason)}"
        )

        :error

      other ->
        Logger.debug(
          "preview ffmpeg_nif memory jpeg failed for #{camera_name}: #{inspect(other)}"
        )

        :error
    end
  end

  defp memory_preview_attrs(entry, segment_path) do
    %{
      source_path: segment_path,
      relative: Map.get(entry, :relative),
      payload_ref: Map.get(entry, :payload_ref),
      unix: Map.get(entry, :unix),
      unix_ms: Map.get(entry, :unix_ms),
      hour_key: Map.get(entry, :hour_key)
    }
  end

  defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp entry_unix_ms(_entry), do: nil

  defp maybe_index_preview(config, camera_name, entry, format, preview_path, :ok)
       when is_binary(preview_path) and format in [:mp4, :jpg] do
    if RawFileIO.regular?(preview_path, source: :preview_generator_index_regular_check) do
      PreviewActualIndex.upsert_preview(config, camera_name, entry, format, preview_path,
        assume_index_dir_exists: true,
        settings_hash: preview_settings_hash(config, format)
      )
    end

    :ok
  rescue
    error ->
      Logger.debug(
        "preview #{format} index update failed for #{camera_name}: #{Exception.message(error)}"
      )

      :ok
  catch
    kind, reason ->
      Logger.debug(
        "preview #{format} index update failed for #{camera_name}: #{inspect({kind, reason})}"
      )

      :ok
  end

  defp maybe_index_preview(_config, _camera_name, _entry, _format, _preview_path, _result),
    do: :ok

  defp maybe_replace_live_buffer_preview(config, camera_name, entry, format, preview_path, :ok)
       when is_binary(preview_path) and format in [:mp4, :jpg] do
    if RawFileIO.regular?(preview_path, source: :preview_generator_replace_regular_check) do
      PreviewActualIndex.replace_latest_preview(config, camera_name, entry, format, preview_path,
        assume_index_dir_exists: true,
        settings_hash: preview_settings_hash(config, format)
      )
    end

    :ok
  rescue
    error ->
      Logger.debug(
        "live-buffer preview #{format} index replace failed for #{camera_name}: #{Exception.message(error)}"
      )

      :ok
  catch
    kind, reason ->
      Logger.debug(
        "live-buffer preview #{format} index replace failed for #{camera_name}: #{inspect({kind, reason})}"
      )

      :ok
  end

  defp maybe_replace_live_buffer_preview(
         _config,
         _camera_name,
         _entry,
         _format,
         _preview_path,
         _result
       ),
       do: :ok

  defp preview_settings_hash(%Config{} = config, :mp4) do
    :erlang.phash2({:mp4, config.preview_duration})
    |> Integer.to_string(36)
  end

  defp preview_settings_hash(%Config{} = config, :jpg) do
    :erlang.phash2({:jpg, config.preview_jpeg_scale, jpeg_preview_width(config)})
    |> Integer.to_string(36)
  end

  defp ensure_preview_dirs(paths) do
    paths
    |> Enum.map(&Path.dirname/1)
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn dir, :ok ->
      case RawFileIO.mkdir_p(dir, source: :preview_generator_ensure_dir) do
        :ok -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp live_buffer_preview_entry?(%Config{} = config, camera_name, entry) do
    is_binary(live_buffer_preview_path(config, camera_name, entry, :mp4))
  end

  defp memory_live_buffer_preview_entry?(%{volume_id: volume_id, payload_ref: payload_ref})
       when is_binary(payload_ref) do
    LiveBuffer.memory_volume_id() == volume_id
  end

  defp memory_live_buffer_preview_entry?(_entry), do: false

  defp camera_by_name(%Config{cameras: cameras}, camera_name) when is_list(cameras) do
    Enum.find(cameras, &match?(%Camera{name: ^camera_name}, &1))
  end

  defp camera_by_name(_config, _camera_name), do: nil

  defp live_buffer_preview_camera?(%Camera{archive_enabled: false} = camera) do
    not Camera.static_image?(camera)
  end

  defp live_buffer_preview_camera?(_camera), do: false

  defp live_buffer_preview_volume(%Config{} = config, %{volume_id: volume_id})
       when is_binary(volume_id) do
    case LiveBuffer.volume(config, volume_id) do
      %Volume{} = volume ->
        volume

      _other ->
        cond do
          LiveBuffer.disk_volume?(volume_id) ->
            nil

          match?(%Volume{}, Config.storage_volume(config, volume_id)) ->
            config
            |> Config.storage_volume(volume_id)
            |> LiveBuffer.disk_volume()

          true ->
            nil
        end
    end
  end

  defp live_buffer_preview_volume(_config, _entry), do: nil

  defp combined_result(results) do
    if Enum.all?(results, &(&1 == :ok)), do: :ok, else: :error
  end

  defp maybe_run_self_initializing_preview_ffmpeg(
         camera_name,
         preview_duration,
         segment_path,
         preview_path,
         opts
       ) do
    if not Keyword.get(opts, :overwrite?, false) and
         RawFileIO.exists?(preview_path, source: :preview_generator_mp4_exists) do
      :ok
    else
      run_self_initializing_preview_ffmpeg(
        camera_name,
        preview_duration,
        segment_path,
        preview_path,
        opts
      )
    end
  end

  defp maybe_run_self_initializing_preview_jpeg_ffmpeg(
         config,
         camera_name,
         segment_path,
         preview_path,
         opts
       ) do
    if not Keyword.get(opts, :overwrite?, false) and
         RawFileIO.exists?(preview_path, source: :preview_generator_jpeg_exists) do
      :ok
    else
      run_self_initializing_preview_jpeg_ffmpeg(
        config,
        camera_name,
        segment_path,
        preview_path,
        opts
      )
    end
  end

  defp run_self_initializing_preview_ffmpeg(
         camera_name,
         preview_duration,
         segment_path,
         preview_path,
         opts
       ) do
    output_path = output_path_for_preview(preview_path, opts)

    result =
      run_mp4_export(
        camera_name,
        segment_path,
        segment_path,
        output_path,
        preview_duration
      )

    finalize_preview_output(result, output_path, preview_path, opts)
  end

  defp run_self_initializing_preview_jpeg_ffmpeg(
         config,
         camera_name,
         segment_path,
         preview_path,
         opts
       ) do
    output_path = output_path_for_preview(preview_path, opts)

    result =
      run_jpeg_export(
        camera_name,
        segment_path,
        segment_path,
        output_path,
        jpeg_preview_width(config)
      )

    finalize_preview_output(result, output_path, preview_path, opts)
  end

  defp output_path_for_preview(preview_path, opts) do
    if Keyword.get(opts, :overwrite?, false) do
      preview_path <> ".#{System.unique_integer([:positive, :monotonic])}.tmp"
    else
      preview_path
    end
  end

  defp finalize_preview_output(:ok, output_path, preview_path, opts) do
    if Keyword.get(opts, :overwrite?, false) do
      case RawFileIO.rename(output_path, preview_path, source: :preview_generator_finalize_rename) do
        :ok ->
          :ok

        {:error, reason} ->
          Logger.debug("preview atomic rename failed for #{preview_path}: #{inspect(reason)}")
          _ = File.rm(output_path)
          :error
      end
    else
      :ok
    end
  end

  defp finalize_preview_output(:error, output_path, _preview_path, opts) do
    if Keyword.get(opts, :overwrite?, false), do: File.rm(output_path)
    :error
  end

  defp run_mp4_export(
         camera_name,
         input_url,
         segment_path,
         preview_path,
         preview_duration
       ) do
    if preview_mp4_export_available?() do
      Profiling.span(
        "previews.generator.ffmpeg_nif_mp4",
        %{segment_path: segment_path, preview_path: preview_path},
        fn ->
          case preview_mp4_export(input_url, preview_path, preview_duration) do
            :ok ->
              DiskFlowMetrics.record_preview_file_written(preview_path)
              :ok

            {:error, reason} ->
              Logger.debug("preview ffmpeg_nif mp4 failed for #{camera_name}: #{inspect(reason)}")

              _ = File.rm(preview_path)
              :error
          end
        end
      )
    else
      Logger.debug("preview ffmpeg_nif mp4 unavailable for #{camera_name}")

      _ = File.rm(preview_path)
      :error
    end
  end

  defp preview_mp4_export_available? do
    match?(
      fun when is_function(fun, 3),
      Application.get_env(:sesame_dvr, :preview_mp4_export_fun)
    ) or
      FFmpegIngest.available?()
  end

  defp preview_mp4_export(input_url, preview_path, preview_duration) do
    case Application.get_env(:sesame_dvr, :preview_mp4_export_fun) do
      fun when is_function(fun, 3) -> fun.(input_url, preview_path, preview_duration)
      _other -> FFmpegIngest.export_mp4_preview(input_url, preview_path, preview_duration)
    end
  end

  defp preview_mp4_memory_export_available? do
    match?(
      fun when is_function(fun, 3),
      Application.get_env(:sesame_dvr, :preview_mp4_memory_export_fun)
    ) or
      FFmpegIngest.available?()
  end

  defp preview_mp4_memory_export(payload_ref, input_label, preview_duration) do
    case Application.get_env(:sesame_dvr, :preview_mp4_memory_export_fun) do
      fun when is_function(fun, 3) ->
        fun.(payload_ref, input_label, preview_duration)

      _other ->
        FFmpegIngest.export_mp4_preview_from_live_buffer(
          payload_ref,
          input_label,
          preview_duration
        )
    end
  end

  defp run_jpeg_export(
         camera_name,
         input_url,
         segment_path,
         preview_path,
         preview_jpeg_width
       ) do
    if preview_jpeg_export_available?() do
      Profiling.span(
        "previews.generator.ffmpeg_nif_jpeg",
        %{segment_path: segment_path, preview_path: preview_path},
        fn ->
          case preview_jpeg_export(input_url, preview_path, preview_jpeg_width || 0) do
            :ok ->
              DiskFlowMetrics.record_preview_file_written(preview_path)
              :ok

            {:error, reason} ->
              Logger.debug(
                "preview ffmpeg_nif jpeg failed for #{camera_name}: #{inspect(reason)}"
              )

              _ = File.rm(preview_path)
              :error
          end
        end
      )
    else
      Logger.debug("preview ffmpeg_nif jpeg unavailable for #{camera_name}")

      _ = File.rm(preview_path)
      :error
    end
  end

  defp preview_jpeg_export_available? do
    match?(
      fun when is_function(fun, 3),
      Application.get_env(:sesame_dvr, :preview_jpeg_export_fun)
    ) or
      FFmpegIngest.available?()
  end

  defp preview_jpeg_export(input_url, preview_path, preview_jpeg_width) do
    case Application.get_env(:sesame_dvr, :preview_jpeg_export_fun) do
      fun when is_function(fun, 3) -> fun.(input_url, preview_path, preview_jpeg_width)
      _other -> FFmpegIngest.export_jpeg(input_url, preview_path, preview_jpeg_width)
    end
  end

  defp preview_jpeg_memory_export_available? do
    match?(
      fun when is_function(fun, 3),
      Application.get_env(:sesame_dvr, :preview_jpeg_memory_export_fun)
    ) or
      FFmpegIngest.available?()
  end

  defp preview_jpeg_memory_export(payload_ref, input_label, preview_jpeg_width) do
    case Application.get_env(:sesame_dvr, :preview_jpeg_memory_export_fun) do
      fun when is_function(fun, 3) ->
        fun.(payload_ref, input_label, preview_jpeg_width)

      _other ->
        FFmpegIngest.export_jpeg_from_live_buffer(payload_ref, input_label, preview_jpeg_width)
    end
  end
end
