defmodule SesameDvr.Ingest.ArchiveTargetPlan do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Previews.Generator, as: PreviewGenerator
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeManager

  @direct_archive_mode "archive_fmp4_direct"
  @live_buffer_archive_mode "archive_fmp4_live_buffer"
  @volume_snapshot_opts [include_catalog_counts: false, active_writes: false]
  @version 1

  @doc false
  def build(%Config{} = config, %Camera{} = camera, output_mode)
      when is_binary(output_mode) do
    if native_plan_allowed?(camera, output_mode) do
      config
      |> build_from_policy(camera, output_mode)
      |> maybe_put_live_buffer_segment_limit(config, camera, output_mode)
      |> maybe_put_preview_plan(config, camera, output_mode)
    else
      nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  def build(_config, _camera, _output_mode), do: nil

  @doc false
  def refresh_running(%Config{cameras: cameras} = config) when is_list(cameras) do
    runtime_statuses = RuntimeState.runtime_statuses(cameras)

    Enum.reduce(cameras, empty_refresh_report(), fn %Camera{name: camera_name} = camera, report ->
      status = Map.get(runtime_statuses, camera_name, %{})

      cond do
        not refreshable_runtime?(status) ->
          bump_refresh_report(report, :skipped)

        true ->
          refresh_running_camera(config, camera, status, report)
      end
    end)
  rescue
    error -> %{empty_refresh_report() | errors: [inspect(error)]}
  catch
    :exit, reason -> %{empty_refresh_report() | errors: [inspect(reason)]}
  end

  def refresh_running(_config), do: empty_refresh_report()

  defp native_plan_allowed?(%Camera{} = camera, output_mode)
       when output_mode in [@direct_archive_mode, @live_buffer_archive_mode] do
    not Camera.static_image?(camera)
  end

  defp native_plan_allowed?(_camera, _output_mode), do: false

  defp refresh_running_camera(%Config{} = config, %Camera{} = camera, status, report) do
    output_mode = runtime_output_mode(status) || fallback_output_mode(camera)

    case build(config, camera, output_mode) do
      %{} = plan ->
        report = bump_refresh_report(report, :attempted)

        plan_json = Jason.encode!(plan)

        case FFmpegIngest.update_archive_target_plan(camera.name, plan_json) do
          {:ok, %{} = native_report} ->
            report
            |> bump_refresh_report(:updated)
            |> put_last_native_report(native_report)

          {:error, reason} ->
            put_refresh_error(report, "#{camera.name}:#{inspect(reason)}")
        end

      _other ->
        bump_refresh_report(report, :skipped)
    end
  end

  defp refreshable_runtime?(status) when is_map(status) do
    Map.get(status, :running) == true and Map.get(status, :ingest_producer) == "ffmpeg_nif"
  end

  defp refreshable_runtime?(_status), do: false

  defp runtime_output_mode(status) when is_map(status) do
    status
    |> Map.get(:last_args, [])
    |> output_mode_from_args()
  end

  defp runtime_output_mode(_status), do: nil

  defp output_mode_from_args(args) when is_list(args) do
    args
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.find_value(fn
      ["--output-mode", mode] when is_binary(mode) -> mode
      _pair -> nil
    end)
  end

  defp output_mode_from_args(_args), do: nil

  defp fallback_output_mode(%Camera{archive_enabled: false}), do: @live_buffer_archive_mode
  defp fallback_output_mode(%Camera{}), do: @direct_archive_mode

  defp empty_refresh_report do
    %{attempted: 0, updated: 0, skipped: 0, errors: [], lastNativeReport: nil}
  end

  defp bump_refresh_report(report, key) when key in [:attempted, :updated, :skipped] do
    Map.update!(report, key, &(&1 + 1))
  end

  defp put_refresh_error(report, error) do
    report
    |> Map.update!(:errors, fn errors -> Enum.take([error | errors], 20) end)
  end

  defp put_last_native_report(report, native_report) do
    Map.put(report, :lastNativeReport, native_report)
  end

  defp build_from_policy(%Config{} = config, %Camera{name: camera_name} = camera, output_mode) do
    cond do
      LiveBuffer.memory_target?(config, camera, @live_buffer_archive_mode) ->
        build_single_plan({LiveBuffer.memory_volume(config), nil}, output_mode)

      LiveBuffer.disk_target?(config, camera, @live_buffer_archive_mode) ->
        config
        |> build_from_storage_policy(camera_name, output_mode)
        |> put_disk_live_buffer_volumes()

      true ->
        build_from_storage_policy(config, camera_name, output_mode)
    end
  end

  defp build_from_storage_policy(%Config{} = config, camera_name, output_mode) do
    storage = Config.storage(config)
    policy = storage.write_policy || %WritePolicy{}
    candidates = writable_candidates(config)

    case policy do
      %WritePolicy{type: type, scope: "camera"}
      when type in ["single", "round_robin", "weighted_round_robin"] ->
        build_sticky_camera_plan(candidates, policy, camera_name, output_mode)

      %WritePolicy{type: type, scope: "camera_segment"}
      when type in ["round_robin", "weighted_round_robin"] ->
        build_camera_segment_plan(candidates, policy, camera_name, output_mode)

      %WritePolicy{type: "single"} ->
        build_single_plan(selected_candidate(candidates, policy), output_mode)

      _other ->
        nil
    end
  end

  defp writable_candidates(%Config{} = config) do
    {snapshot, _source} = VolumeManager.target_snapshot(config, @volume_snapshot_opts)
    VolumeManager.writable_candidates(config, snapshot)
  end

  defp build_sticky_camera_plan(candidates, %WritePolicy{} = policy, camera_name, output_mode) do
    ids =
      candidates
      |> weighted_ids(policy)

    with [_ | _] <- ids,
         id <- Enum.at(ids, :erlang.phash2(camera_name, length(ids))),
         {%Volume{} = volume, _status} <- by_id(candidates, id) do
      build_single_plan({volume, nil}, output_mode)
    else
      _other -> nil
    end
  end

  defp build_camera_segment_plan(candidates, %WritePolicy{} = policy, camera_name, output_mode) do
    volumes =
      candidates
      |> weighted_candidates(policy)
      |> Enum.map(fn {%Volume{} = volume, _status} -> volume_entry(volume, output_mode) end)

    case volumes do
      [] ->
        nil

      _volumes ->
        %{
          "version" => @version,
          "mode" => "round_robin",
          "initialCursor" => :erlang.phash2(camera_name, length(volumes)),
          "nativeCidxMaterializer" => native_cidx_materializer_enabled?(),
          "volumes" => volumes
        }
    end
  end

  defp build_single_plan({%Volume{} = volume, _status}, output_mode) do
    %{
      "version" => @version,
      "mode" => "single",
      "initialCursor" => 0,
      "nativeCidxMaterializer" => native_cidx_materializer_enabled?(),
      "volumes" => [volume_entry(volume, output_mode)]
    }
  end

  defp build_single_plan(_candidate, _output_mode), do: nil

  defp selected_candidate(candidates, %WritePolicy{type: "single", volume_id: volume_id} = policy) do
    by_id(candidates, volume_id) || fallback_candidate(candidates, policy)
  end

  defp selected_candidate(candidates, %WritePolicy{} = policy),
    do: fallback_candidate(candidates, policy)

  defp fallback_candidate(candidates, %WritePolicy{fallback: "least_used"}) do
    Enum.min_by(
      candidates,
      fn {_volume, status} ->
        {
          Map.get(status, :usedPercent) || 0,
          -1 * (Map.get(status, :freeBytes) || 0)
        }
      end,
      fn -> nil end
    )
  end

  defp fallback_candidate([candidate | _rest], _policy), do: candidate
  defp fallback_candidate([], _policy), do: nil

  defp weighted_candidates(candidates, %WritePolicy{type: "weighted_round_robin"}) do
    Enum.flat_map(candidates, fn {%Volume{weight: weight}, _status} = candidate ->
      List.duplicate(candidate, normalized_weight(weight))
    end)
  end

  defp weighted_candidates(candidates, _policy), do: candidates

  defp weighted_ids(candidates, %WritePolicy{type: "weighted_round_robin"}) do
    Enum.flat_map(candidates, fn {%Volume{id: id, weight: weight}, _status} ->
      List.duplicate(id, normalized_weight(weight))
    end)
  end

  defp weighted_ids(candidates, _policy) do
    Enum.map(candidates, fn {%Volume{id: id}, _status} -> id end)
  end

  defp normalized_weight(weight) when is_integer(weight) and weight > 0, do: weight
  defp normalized_weight(_weight), do: 1

  defp by_id(candidates, id) when is_binary(id) do
    Enum.find(candidates, fn
      {%Volume{id: ^id}, _status} -> true
      _other -> false
    end)
  end

  defp by_id(_candidates, _id), do: nil

  defp volume_entry(%Volume{id: id, root: root}, output_mode)
       when is_binary(id) and is_binary(root) do
    volume = %Volume{id: id, root: root}

    entry = %{
      "id" => id,
      "root" => Path.expand(root)
    }

    # Live-buffer segments are transient Actual entries. Passing a writer id here
    # makes native close append .hidx on every no-archive segment, which defeats
    # the live-buffer catalog bypass.
    if output_mode == @live_buffer_archive_mode do
      if id == LiveBuffer.memory_volume_id() do
        Map.put(entry, "memoryAvio", true)
      else
        entry
      end
    else
      Map.put(entry, "hourIndexWriterId", HourIndex.writer_id_for_volume(volume))
    end
  end

  defp put_disk_live_buffer_volumes(%{"volumes" => volumes} = plan) when is_list(volumes) do
    volumes =
      Enum.map(volumes, fn
        %{"id" => id, "root" => root} = volume when is_binary(id) and is_binary(root) ->
          volume
          |> Map.put("id", LiveBuffer.disk_volume_id(id))
          |> Map.put("root", Path.join(root, LiveBuffer.disk_root_dir()))

        other ->
          other
      end)

    Map.put(plan, "volumes", volumes)
  end

  defp put_disk_live_buffer_volumes(plan), do: plan

  defp maybe_put_live_buffer_segment_limit(nil, _config, _camera, _output_mode), do: nil

  defp maybe_put_live_buffer_segment_limit(
         plan,
         %Config{} = config,
         %Camera{} = camera,
         output_mode
       )
       when is_map(plan) and output_mode == @live_buffer_archive_mode do
    Map.put(plan, "liveBufferSegmentLimit", LiveBuffer.segment_count(config, camera))
  end

  defp maybe_put_live_buffer_segment_limit(plan, _config, _camera, _output_mode), do: plan

  defp maybe_put_preview_plan(nil, _config, _camera, _output_mode), do: nil

  defp maybe_put_preview_plan(plan, %Config{} = config, %Camera{} = camera, output_mode)
       when is_map(plan) do
    plan
    |> maybe_put_mp4_preview_plan(config, camera, output_mode)
    |> maybe_put_jpeg_preview_plan(config, camera, output_mode)
  end

  defp maybe_put_mp4_preview_plan(plan, %Config{} = config, %Camera{} = camera, output_mode) do
    if mp4_preview_plan_enabled?(config, camera) do
      Map.put(plan, "preview", preview_plan(config, camera, output_mode, "mp4"))
    else
      plan
    end
  end

  defp maybe_put_jpeg_preview_plan(plan, %Config{} = config, %Camera{} = camera, output_mode) do
    if jpeg_preview_plan_enabled?(config, camera) do
      Map.put(
        plan,
        "jpegPreview",
        config
        |> preview_plan(camera, output_mode, "jpg")
        |> Map.put("jpegWidth", PreviewGenerator.jpeg_preview_width(config))
      )
    else
      plan
    end
  end

  defp mp4_preview_plan_enabled?(%Config{} = config, %Camera{} = camera) do
    config.preview_enabled != false and
      config.preview_mp4_cache_enabled == true and
      not Camera.static_image?(camera)
  end

  defp jpeg_preview_plan_enabled?(%Config{} = config, %Camera{} = camera) do
    config.preview_enabled != false and
      config.preview_jpeg_enabled == true and
      not Camera.static_image?(camera)
  end

  defp preview_plan(%Config{} = config, %Camera{} = camera, output_mode, format) do
    %{
      "mode" => preview_plan_mode(config, camera, output_mode),
      "format" => format,
      "duration" => config.preview_duration,
      "settingsHash" => preview_settings_hash(config, format),
      "minIntervalMs" => normalize_preview_min_interval_ms(config.preview_min_interval_ms)
    }
  end

  defp preview_plan_mode(
         %Config{} = config,
         %Camera{archive_enabled: false} = camera,
         output_mode
       )
       when output_mode == @live_buffer_archive_mode do
    if LiveBuffer.memory_target?(config, camera, output_mode),
      do: "memory_live_buffer",
      else: "disk_live_buffer"
  end

  defp preview_plan_mode(_config, _camera, _output_mode), do: "archive"

  defp preview_settings_hash(%Config{} = config, "mp4") do
    :erlang.phash2({:mp4, config.preview_duration})
    |> Integer.to_string(36)
  end

  defp preview_settings_hash(%Config{} = config, "jpg") do
    :erlang.phash2({:jpg, config.preview_jpeg_scale, PreviewGenerator.jpeg_preview_width(config)})
    |> Integer.to_string(36)
  end

  defp normalize_preview_min_interval_ms(value) when is_integer(value), do: max(value, 0)

  defp normalize_preview_min_interval_ms(value) when is_float(value) and value == value do
    value
    |> round()
    |> max(0)
  end

  defp normalize_preview_min_interval_ms(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} -> max(parsed, 0)
      _other -> 0
    end
  end

  defp normalize_preview_min_interval_ms(_value), do: 0

  defp native_cidx_materializer_enabled? do
    Application.get_env(:sesame_dvr, :native_cidx_materializer_enabled, false) == true
  end
end
