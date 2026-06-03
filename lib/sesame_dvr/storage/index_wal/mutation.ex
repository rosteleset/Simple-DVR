defmodule SesameDvr.Storage.IndexWal.Mutation do
  @moduledoc false

  @types [
    :segment_added,
    :segment_deleted,
    :hour_deleted,
    :hour_summary_upsert,
    :camera_summary_upsert,
    :preview_added,
    :preview_deleted,
    :timelapse_segment_added,
    :timelapse_segment_deleted
  ]

  @type_by_string Map.new(@types, &{Atom.to_string(&1), &1})

  defstruct [
    :id,
    :type,
    :volume_id,
    :camera_name,
    :hour_key,
    :filename,
    :unix_ms,
    generation: 0,
    segment: %{},
    summary: %{},
    metadata: %{}
  ]

  def types, do: @types

  def new(attrs) when is_list(attrs), do: attrs |> Map.new() |> new()

  def new(attrs) when is_map(attrs) do
    mutation = %__MODULE__{
      id: value(attrs, :id),
      type: normalize_type(value(attrs, :type)),
      volume_id: value(attrs, :volume_id) || value(attrs, :volumeId),
      camera_name: value(attrs, :camera_name) || value(attrs, :cameraName),
      hour_key: value(attrs, :hour_key) || value(attrs, :hourKey),
      filename: value(attrs, :filename),
      generation: normalize_generation(value(attrs, :generation)),
      unix_ms: normalize_unix_ms(value(attrs, :unix_ms) || value(attrs, :unixMs)),
      segment: normalize_map(value(attrs, :segment)),
      summary: normalize_map(value(attrs, :summary)),
      metadata: normalize_map(value(attrs, :metadata))
    }

    with :ok <- validate(mutation) do
      {:ok, ensure_id(mutation)}
    end
  end

  def normalize(%__MODULE__{} = mutation), do: new(to_map(mutation))
  def normalize(attrs), do: new(attrs)

  def normalize!(attrs) do
    case normalize(attrs) do
      {:ok, mutation} -> mutation
      {:error, reason} -> raise ArgumentError, "invalid index WAL mutation: #{inspect(reason)}"
    end
  end

  def to_map(%__MODULE__{} = mutation) do
    %{
      id: mutation.id,
      type: mutation.type,
      volume_id: mutation.volume_id,
      camera_name: mutation.camera_name,
      hour_key: mutation.hour_key,
      filename: mutation.filename,
      generation: mutation.generation,
      unix_ms: mutation.unix_ms,
      segment: mutation.segment,
      summary: mutation.summary,
      metadata: mutation.metadata
    }
  end

  def index_key(%__MODULE__{type: :camera_summary_upsert} = mutation) do
    {:camera, mutation.volume_id, mutation.camera_name}
  end

  def index_key(%__MODULE__{type: type} = mutation)
      when type in [
             :segment_added,
             :segment_deleted,
             :hour_deleted,
             :hour_summary_upsert,
             :preview_added,
             :preview_deleted,
             :timelapse_segment_added,
             :timelapse_segment_deleted
           ] do
    {:hour, mutation.volume_id, mutation.camera_name, mutation.hour_key}
  end

  def stable_identity(%__MODULE__{} = mutation) do
    %{
      type: mutation.type,
      volume_id: mutation.volume_id,
      camera_name: mutation.camera_name,
      hour_key: mutation.hour_key,
      filename: mutation.filename,
      generation: mutation.generation,
      segment_identity: segment_identity(mutation.segment),
      summary_identity: summary_identity(mutation.summary)
    }
  end

  defp ensure_id(%__MODULE__{id: id} = mutation) when is_binary(id) and id != "", do: mutation

  defp ensure_id(%__MODULE__{} = mutation) do
    id =
      mutation
      |> stable_identity()
      |> :erlang.term_to_binary()
      |> then(&:crypto.hash(:sha256, &1))
      |> Base.encode16(case: :lower)

    %{mutation | id: "sha256:" <> id}
  end

  defp validate(%__MODULE__{type: type}) when type not in @types, do: {:error, :unknown_type}

  defp validate(%__MODULE__{type: type} = mutation)
       when type in [:segment_added, :segment_deleted, :preview_added, :preview_deleted] do
    validate_required(mutation, [:volume_id, :camera_name, :hour_key, :filename])
  end

  defp validate(%__MODULE__{type: type} = mutation)
       when type in [:timelapse_segment_added, :timelapse_segment_deleted] do
    validate_required(mutation, [:volume_id, :camera_name, :hour_key, :filename])
  end

  defp validate(%__MODULE__{type: type} = mutation)
       when type in [:hour_deleted, :hour_summary_upsert] do
    validate_required(mutation, [:volume_id, :camera_name, :hour_key])
  end

  defp validate(%__MODULE__{type: :camera_summary_upsert} = mutation) do
    validate_required(mutation, [:volume_id, :camera_name])
  end

  defp validate_required(mutation, keys) do
    case Enum.find(keys, &blank?(Map.fetch!(mutation, &1))) do
      nil -> :ok
      key -> {:error, {:missing, key}}
    end
  end

  defp normalize_type(type) when type in @types, do: type
  defp normalize_type(type) when is_binary(type), do: Map.get(@type_by_string, type)
  defp normalize_type(_type), do: nil

  defp normalize_generation(value) when is_integer(value) and value >= 0, do: value
  defp normalize_generation(_value), do: 0

  defp normalize_unix_ms(value) when is_integer(value) and value >= 0, do: value
  defp normalize_unix_ms(_value), do: System.system_time(:millisecond)

  defp normalize_map(value) when is_map(value), do: value
  defp normalize_map(_value), do: %{}

  defp value(map, key) when is_map_key(map, key), do: Map.fetch!(map, key)

  defp value(map, key) when is_atom(key) do
    Map.get(map, Atom.to_string(key))
  end

  defp value(_map, _key), do: nil

  defp blank?(value), do: not is_binary(value) or value == ""

  defp segment_identity(segment) when is_map(segment) do
    Map.take(segment, [:id, :path, :relative, :filename, :start_unix_ms, :end_unix_ms])
  end

  defp segment_identity(_segment), do: %{}

  defp summary_identity(summary) when is_map(summary) do
    Map.take(summary, [:count, :bytes, :from_unix_ms, :to_unix_ms, :retention_pending])
  end

  defp summary_identity(_summary), do: %{}
end
