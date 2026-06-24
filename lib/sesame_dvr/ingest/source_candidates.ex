defmodule SesameDvr.Ingest.SourceCandidates do
  @moduledoc false

  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.SourceFallback

  def candidates(%Camera{} = camera) do
    primary = %{
      index: 0,
      role: :primary,
      label: "primary",
      source: camera.source,
      source_type: camera.source_type,
      push: camera.push,
      switch_after_input_absent_sec: nil,
      switch_after_video_absent_sec: nil
    }

    fallbacks =
      camera
      |> fallback_sources()
      |> Enum.with_index(1)
      |> Enum.map(fn {fallback, index} ->
        %{
          index: index,
          role: :fallback,
          label: fallback_label(fallback, index),
          source: fallback.source,
          source_type: fallback.source_type,
          push: fallback.push,
          switch_after_input_absent_sec: fallback.switch_after_input_absent_sec,
          switch_after_video_absent_sec: fallback.switch_after_video_absent_sec
        }
      end)

    [primary | fallbacks]
  end

  def count(%Camera{} = camera), do: camera |> candidates() |> length()

  def camera_for_index(%Camera{} = camera, index) when is_integer(index) do
    case Enum.at(candidates(camera), index) do
      nil -> camera_for_index(camera, 0)
      candidate -> camera_for_candidate(camera, candidate)
    end
  end

  def candidate_status(%Camera{} = camera, index) when is_integer(index) do
    candidates = candidates(camera)
    candidate = Enum.at(candidates, index) || List.first(candidates)

    %{
      activeIndex: candidate.index,
      activeRole: Atom.to_string(candidate.role),
      activeLabel: candidate.label,
      activeSourceType: candidate.source_type,
      switchAfterInputAbsentSec: candidate.switch_after_input_absent_sec,
      switchAfterVideoAbsentSec: candidate.switch_after_video_absent_sec,
      candidateCount: length(candidates)
    }
  end

  def next_index(%Camera{} = camera, index) when is_integer(index) do
    if index + 1 < count(camera), do: index + 1, else: index
  end

  def higher_priority_indices(index) when is_integer(index) and index > 0 do
    Enum.to_list(0..(index - 1))
  end

  def higher_priority_indices(_index), do: []

  defp camera_for_candidate(%Camera{} = camera, candidate) do
    %{
      camera
      | source: candidate.source,
        source_type: candidate.source_type,
        push: candidate.push,
        fallback_source: nil,
        fallback_sources: [],
        ingest_producer: candidate_ingest_producer(camera, candidate)
    }
  end

  defp candidate_ingest_producer(%Camera{} = camera, %{source_type: "hls_passthrough"}),
    do: camera.ingest_producer

  defp candidate_ingest_producer(%Camera{} = camera, _candidate), do: camera.ingest_producer

  defp fallback_sources(%Camera{fallback_sources: fallbacks}) when is_list(fallbacks) do
    fallbacks
    |> Enum.reject(fn
      %SourceFallback{source_type: "push", push: nil} -> true
      %SourceFallback{source: nil, push: nil} -> true
      _other -> false
    end)
  end

  defp fallback_sources(_camera), do: []

  defp fallback_label(%SourceFallback{label: label}, _index)
       when is_binary(label) and label != "",
       do: label

  defp fallback_label(_fallback, index), do: "fallback #{index}"
end
