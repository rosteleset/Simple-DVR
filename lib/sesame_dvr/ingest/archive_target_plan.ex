defmodule SesameDvr.Ingest.ArchiveTargetPlan do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Ingest.LiveBuffer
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
      build_from_policy(config, camera)
    else
      nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  def build(_config, _camera, _output_mode), do: nil

  defp native_plan_allowed?(%Camera{} = camera, output_mode)
       when output_mode in [@direct_archive_mode, @live_buffer_archive_mode] do
    not Camera.static_image?(camera)
  end

  defp native_plan_allowed?(_camera, _output_mode), do: false

  defp build_from_policy(%Config{} = config, %Camera{name: camera_name} = camera) do
    if LiveBuffer.memory_target?(config, camera, @live_buffer_archive_mode) do
      build_single_plan({LiveBuffer.memory_volume(config), nil})
    else
      build_from_storage_policy(config, camera_name)
    end
  end

  defp build_from_storage_policy(%Config{} = config, camera_name) do
    storage = Config.storage(config)
    policy = storage.write_policy || %WritePolicy{}
    candidates = writable_candidates(config)

    case policy do
      %WritePolicy{type: type, scope: "camera"}
      when type in ["single", "round_robin", "weighted_round_robin"] ->
        build_sticky_camera_plan(candidates, policy, camera_name)

      %WritePolicy{type: type, scope: "camera_segment"}
      when type in ["round_robin", "weighted_round_robin"] ->
        build_camera_segment_plan(candidates, policy, camera_name)

      %WritePolicy{type: "single"} ->
        build_single_plan(selected_candidate(candidates, policy))

      _other ->
        nil
    end
  end

  defp writable_candidates(%Config{} = config) do
    {snapshot, _source} = VolumeManager.target_snapshot(config, @volume_snapshot_opts)
    VolumeManager.writable_candidates(config, snapshot)
  end

  defp build_sticky_camera_plan(candidates, %WritePolicy{} = policy, camera_name) do
    ids =
      candidates
      |> weighted_ids(policy)

    with [_ | _] <- ids,
         id <- Enum.at(ids, :erlang.phash2(camera_name, length(ids))),
         {%Volume{} = volume, _status} <- by_id(candidates, id) do
      build_single_plan({volume, nil})
    else
      _other -> nil
    end
  end

  defp build_camera_segment_plan(candidates, %WritePolicy{} = policy, camera_name) do
    volumes =
      candidates
      |> weighted_candidates(policy)
      |> Enum.map(fn {%Volume{} = volume, _status} -> volume_entry(volume) end)

    case volumes do
      [] ->
        nil

      _volumes ->
        %{
          "version" => @version,
          "mode" => "round_robin",
          "initialCursor" => :erlang.phash2(camera_name, length(volumes)),
          "volumes" => volumes
        }
    end
  end

  defp build_single_plan({%Volume{} = volume, _status}) do
    %{
      "version" => @version,
      "mode" => "single",
      "initialCursor" => 0,
      "volumes" => [volume_entry(volume)]
    }
  end

  defp build_single_plan(_candidate), do: nil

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

  defp volume_entry(%Volume{id: id, root: root}) when is_binary(id) and is_binary(root) do
    volume = %Volume{id: id, root: root}

    %{
      "id" => id,
      "root" => Path.expand(root),
      "hourIndexWriterId" => HourIndex.writer_id_for_volume(volume)
    }
  end
end
