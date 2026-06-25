defmodule SesameDvr.Storage.VolumeStatus do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.ActiveWrites
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeIndex

  @df_executable_key {__MODULE__, :df_executable}

  def snapshot(%Config{} = config, opts \\ []) do
    storage = Config.storage(config)
    mountinfo = Keyword.get_lazy(opts, :mountinfo, &read_mountinfo/0)
    mounts = parse_mountinfo(mountinfo)
    # Status is polled by dashboards and catalog readers. Batch df once per
    # snapshot so a 12-volume host does not fork one df process per volume.
    opts = put_default_df_results(storage.volumes, opts)

    volumes =
      storage.volumes
      |> Enum.map(&volume_status(&1, storage.require_mountpoints, mounts, opts))

    active_writes_by_volume =
      config
      |> ActiveWrites.list(opts)
      |> Enum.group_by(& &1.volumeId)

    volumes =
      Enum.map(volumes, fn volume ->
        writes = Map.get(active_writes_by_volume, volume.id, [])

        volume
        |> Map.put(:activeWrites, writes)
        |> Map.put(:activeWriteCount, length(writes))
      end)

    %{
      mode: storage.mode,
      requireMountpoints: storage.require_mountpoints,
      writePolicy: write_policy(storage.write_policy),
      summary: summary(volumes),
      productionReadiness: production_readiness(%{volumes: volumes}),
      volumes: volumes
    }
  end

  def production_readiness(%{volumes: volumes}) when is_list(volumes) do
    enabled = Enum.filter(volumes, &volume_enabled?/1)
    online = Enum.filter(enabled, &Map.get(&1, :online))
    writable = Enum.filter(enabled, &Map.get(&1, :writable))
    exact_mountpoints = Enum.filter(enabled, &Map.get(&1, :exactMountpoint))
    filesystem_groups = filesystem_groups(enabled)

    shared_filesystems =
      Enum.filter(filesystem_groups, &(length(Map.get(&1, :volumeIds, [])) > 1))

    reasons =
      []
      |> maybe_reason(length(enabled) < 2, "less_than_two_enabled_volumes")
      |> maybe_reason(length(online) < 2, "less_than_two_online_volumes")
      |> maybe_reason(length(writable) < 2, "less_than_two_writable_volumes")
      |> maybe_reason(
        length(exact_mountpoints) < length(enabled),
        "volumes_are_not_exact_mountpoints"
      )
      |> maybe_reason(shared_filesystems != [], "volumes_share_filesystem")
      |> maybe_reason(filesystem_groups == [], "volume_filesystem_unknown")

    %{
      ready: reasons == [],
      reasons: Enum.reverse(reasons),
      requiredVolumes: 2,
      enabledVolumes: length(enabled),
      onlineVolumes: length(online),
      writableVolumes: length(writable),
      exactMountpointVolumes: length(exact_mountpoints),
      distinctFilesystems: length(filesystem_groups),
      sharedFilesystemGroups: shared_filesystems
    }
  end

  def production_readiness(_status_snapshot) do
    %{
      ready: false,
      reasons: ["volume_status_unavailable"],
      requiredVolumes: 2,
      enabledVolumes: 0,
      onlineVolumes: 0,
      writableVolumes: 0,
      exactMountpointVolumes: 0,
      distinctFilesystems: 0,
      sharedFilesystemGroups: []
    }
  end

  def parse_mountinfo(content) when is_binary(content) do
    content
    |> String.split("\n", trim: true)
    |> Enum.flat_map(&parse_mountinfo_line/1)
  end

  def parse_mountinfo(_content), do: []

  defp volume_status(%Volume{} = volume, require_mountpoints, mounts, opts) do
    root = Path.expand(volume.root)
    mount = mount_for_path(root, mounts)
    exact_mountpoint? = match?(%{mountPoint: ^root}, mount)
    root_exists? = root_exists?(root, exact_mountpoint?, opts)
    df = df(root, opts)
    disk = if match?({:ok, _disk}, df), do: elem(df, 1), else: %{}
    disk_error = if match?({:error, _reason}, df), do: elem(df, 1), else: nil
    mounted? = mounted?(root_exists?, mount, mounts, disk_error)
    read_only? = not is_nil(mount) and Map.get(mount, :readOnly, false)
    full? = full?(volume, disk)

    online? =
      volume.enabled and root_exists? and mounted? and
        (not require_mountpoints or exact_mountpoint?) and is_nil(disk_error)

    writable? = online? and volume.writable and not read_only? and not full?

    {catalog_shard_count, retention_pending_count} =
      if Keyword.get(opts, :include_catalog_counts, true) do
        catalog_counts(volume, online?)
      else
        {0, 0}
      end

    %{
      id: volume.id,
      root: volume.root,
      enabled: volume.enabled,
      configuredWritable: volume.writable,
      writable: writable?,
      mounted: mounted?,
      exactMountpoint: exact_mountpoint?,
      mountpoint: mount && mount.mountPoint,
      filesystem: disk[:filesystem],
      online: online?,
      readOnly: read_only?,
      full: full?,
      state: state(volume, online?, read_only?, full?, writable?),
      freeBytes: disk[:availableBytes],
      usedBytes: disk[:usedBytes],
      totalBytes: disk[:totalBytes],
      usedPercent: disk[:usedPercent],
      minFreeBytes: volume.min_free_bytes,
      maxUsagePercent: volume.max_usage_percent,
      role: volume.role,
      weight: volume.weight,
      catalogShardCount: catalog_shard_count,
      retentionPendingCount: retention_pending_count,
      lastError:
        last_error(
          volume,
          root_exists?,
          mounted?,
          exact_mountpoint?,
          require_mountpoints,
          disk_error,
          read_only?,
          full?
        )
    }
  end

  defp summary(volumes) do
    %{
      total: length(volumes),
      enabled: Enum.count(volumes, & &1.enabled),
      online: Enum.count(volumes, & &1.online),
      writable: Enum.count(volumes, & &1.writable),
      offline: Enum.count(volumes, &(&1.enabled and not &1.online)),
      full: Enum.count(volumes, & &1.full),
      readOnly: Enum.count(volumes, & &1.readOnly),
      retentionPending: Enum.map(volumes, & &1.retentionPendingCount) |> Enum.sum(),
      activeWrites: Enum.map(volumes, & &1.activeWriteCount) |> Enum.sum()
    }
  end

  defp write_policy(%WritePolicy{} = policy) do
    %{
      type: policy.type,
      scope: policy.scope,
      volumeId: policy.volume_id,
      fallback: policy.fallback
    }
  end

  defp write_policy(_policy), do: nil

  defp volume_enabled?(volume), do: Map.get(volume, :enabled, true)

  defp filesystem_groups(volumes) do
    volumes
    |> Enum.group_by(&Map.get(&1, :filesystem))
    |> Enum.reject(fn {filesystem, _volumes} -> is_nil(filesystem) or filesystem == "" end)
    |> Enum.map(fn {filesystem, grouped} ->
      %{
        filesystem: filesystem,
        volumeIds: grouped |> Enum.map(&Map.get(&1, :id)) |> Enum.reject(&is_nil/1) |> Enum.sort()
      }
    end)
    |> Enum.sort_by(& &1.filesystem)
  end

  defp maybe_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_reason(reasons, false, _reason), do: reasons

  defp mounted?(_root_exists?, mount, mounts, _disk_error) when mounts != [] do
    not is_nil(mount)
  end

  defp mounted?(root_exists?, _mount, _mounts, nil), do: root_exists?
  defp mounted?(_root_exists?, _mount, _mounts, _disk_error), do: false

  defp parse_mountinfo_line(line) do
    with [left, right] <- String.split(line, " - ", parts: 2),
         left_fields when length(left_fields) >= 6 <- String.split(left, " "),
         right_fields when length(right_fields) >= 3 <- String.split(right, " "),
         mount_point <- Enum.at(left_fields, 4),
         options <- Enum.at(left_fields, 5),
         fs_type <- Enum.at(right_fields, 0),
         source <- Enum.at(right_fields, 1) do
      [
        %{
          mountPoint: mountinfo_unescape(mount_point),
          options: String.split(options, ",", trim: true),
          readOnly: "ro" in String.split(options, ",", trim: true),
          filesystemType: fs_type,
          source: source
        }
      ]
    else
      _other -> []
    end
  end

  defp mount_for_path(path, mounts) do
    mounts
    |> Enum.filter(&inside_mount?(path, &1.mountPoint))
    |> Enum.max_by(fn mount -> String.length(mount.mountPoint) end, fn -> nil end)
  end

  defp inside_mount?(path, mount_point) do
    path == mount_point or String.starts_with?(path, mount_point <> "/") or mount_point == "/"
  end

  defp mountinfo_unescape(value) do
    value
    |> String.replace("\\040", " ")
    |> String.replace("\\011", "\t")
    |> String.replace("\\012", "\n")
    |> String.replace("\\134", "\\")
  end

  defp exists?(path, opts) do
    case Keyword.get(opts, :exists?) do
      fun when is_function(fun, 1) -> fun.(path)
      _other -> RawFileIO.exists?(path, source: :volume_status_root_exists)
    end
  end

  defp root_exists?(_root, true, _opts), do: true
  defp root_exists?(root, _exact_mountpoint?, opts), do: exists?(root, opts)

  defp df(path, opts) do
    case Keyword.get(opts, :df) do
      fun when is_function(fun, 1) ->
        fun.(path)

      _other ->
        case Keyword.get(opts, :df_results) do
          results when is_map(results) -> Map.get(results, path, {:error, :df_failed})
          _other -> default_df(path)
        end
    end
  end

  defp put_default_df_results(volumes, opts) when is_list(volumes) do
    cond do
      Keyword.has_key?(opts, :df) ->
        opts

      Keyword.has_key?(opts, :df_results) ->
        opts

      true ->
        roots = Enum.map(volumes, &volume_root/1)
        Keyword.put(opts, :df_results, default_df_many(roots))
    end
  end

  defp put_default_df_results(_volumes, opts), do: opts

  defp volume_root(%Volume{root: root}) when is_binary(root), do: Path.expand(root)
  defp volume_root(root) when is_binary(root), do: Path.expand(root)
  defp volume_root(_other), do: nil

  defp default_df(path) do
    case System.cmd(df_executable(), ["-Pk", path], stderr_to_stdout: true) do
      {output, 0} ->
        output
        |> String.split("\n", trim: true)
        |> Enum.drop(1)
        |> List.first()
        |> parse_df_line()

      {_output, _status} ->
        {:error, :df_failed}
    end
  rescue
    _error -> {:error, :df_failed}
  end

  defp default_df_many(paths) when is_list(paths) do
    paths =
      paths
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&Path.expand/1)
      |> Enum.uniq()

    case paths do
      [] ->
        %{}

      paths ->
        batch_default_df(paths)
    end
  end

  defp default_df_many(_paths), do: %{}

  defp batch_default_df(paths) do
    case System.cmd(df_executable(), ["-Pk" | paths], stderr_to_stdout: true) do
      {output, 0} ->
        lines = output |> String.split("\n", trim: true) |> Enum.drop(1)

        if length(lines) == length(paths) do
          paths
          |> Enum.zip(lines)
          |> Map.new(fn {path, line} -> {path, parse_df_line(line)} end)
        else
          individual_default_df(paths)
        end

      {_output, _status} ->
        individual_default_df(paths)
    end
  rescue
    _error -> individual_default_df(paths)
  end

  defp individual_default_df(paths) do
    Map.new(paths, fn path -> {path, default_df(path)} end)
  end

  defp df_executable do
    case :persistent_term.get(@df_executable_key, nil) do
      executable when is_binary(executable) ->
        executable

      _other ->
        executable = System.find_executable("df") || "df"
        :persistent_term.put(@df_executable_key, executable)
        executable
    end
  end

  defp parse_df_line(line) when is_binary(line) do
    case String.split(line, ~r/\s+/, trim: true) do
      [filesystem, blocks, used, available, capacity, mount | _rest] ->
        total_bytes = blocks |> parse_int() |> blocks_to_bytes()
        used_bytes = used |> parse_int() |> blocks_to_bytes()

        {:ok,
         %{
           filesystem: filesystem,
           mount: mount,
           totalBytes: total_bytes,
           usedBytes: used_bytes,
           availableBytes: available |> parse_int() |> blocks_to_bytes(),
           usedPercent: percent_value(capacity, total_bytes, used_bytes)
         }}

      _other ->
        {:error, :df_parse_failed}
    end
  end

  defp parse_df_line(_line), do: {:error, :df_parse_failed}

  defp full?(%Volume{} = volume, disk) do
    below_min_free? =
      is_integer(volume.min_free_bytes) and is_integer(disk[:availableBytes]) and
        disk[:availableBytes] <= volume.min_free_bytes

    above_max_usage? =
      is_number(volume.max_usage_percent) and is_number(disk[:usedPercent]) and
        disk[:usedPercent] >= volume.max_usage_percent

    below_min_free? or above_max_usage?
  end

  defp state(%Volume{enabled: false}, _online?, _read_only?, _full?, _writable?), do: "disabled"
  defp state(_volume, false, _read_only?, _full?, _writable?), do: "offline"
  defp state(_volume, true, true, _full?, _writable?), do: "read_only"
  defp state(_volume, true, _read_only?, true, _writable?), do: "full"
  defp state(_volume, true, _read_only?, _full?, true), do: "writable"
  defp state(_volume, true, _read_only?, _full?, false), do: "online"

  defp last_error(
         %Volume{enabled: false},
         _root_exists?,
         _mounted?,
         _exact?,
         _require?,
         _disk_error,
         _read_only?,
         _full?
       ),
       do: nil

  defp last_error(
         _volume,
         false,
         _mounted?,
         _exact?,
         _require?,
         _disk_error,
         _read_only?,
         _full?
       ),
       do: "root_missing"

  defp last_error(
         _volume,
         _root_exists?,
         false,
         _exact?,
         _require?,
         _disk_error,
         _read_only?,
         _full?
       ),
       do: "not_mounted"

  defp last_error(
         _volume,
         _root_exists?,
         _mounted?,
         false,
         true,
         _disk_error,
         _read_only?,
         _full?
       ),
       do: "mountpoint_required"

  defp last_error(
         _volume,
         _root_exists?,
         _mounted?,
         _exact?,
         _require?,
         disk_error,
         _read_only?,
         _full?
       )
       when not is_nil(disk_error),
       do: Atom.to_string(disk_error)

  defp last_error(
         _volume,
         _root_exists?,
         _mounted?,
         _exact?,
         _require?,
         _disk_error,
         true,
         _full?
       ),
       do: "read_only"

  defp last_error(
         _volume,
         _root_exists?,
         _mounted?,
         _exact?,
         _require?,
         _disk_error,
         _read_only?,
         true
       ),
       do: "full"

  defp last_error(
         _volume,
         _root_exists?,
         _mounted?,
         _exact?,
         _require?,
         _disk_error,
         _read_only?,
         _full?
       ),
       do: nil

  defp catalog_counts(_volume, false), do: {0, 0}

  defp catalog_counts(%Volume{} = volume, true) do
    case VolumeIndex.load(volume) do
      {:ok, %{cameras: cameras}} -> count_catalog(cameras)
      :error -> {0, 0}
    end
  end

  defp count_catalog(cameras) when is_map(cameras) do
    cameras
    |> Map.values()
    |> Enum.reduce({0, 0}, fn
      %{hour_count: hour_count} = summary, {shards, pending} when is_integer(hour_count) ->
        {shards + hour_count, pending + Map.get(summary, :retention_pending_count, 0)}

      hours, {shards, pending} when is_map(hours) ->
        hours
        |> Map.values()
        |> List.flatten()
        |> Enum.reduce({shards, pending}, fn placement, {shards, pending} ->
          pending = if Map.get(placement, :retention_pending), do: pending + 1, else: pending
          {shards + 1, pending}
        end)

      _other, acc ->
        acc
    end)
  end

  defp parse_int(nil), do: nil
  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {integer, _rest} -> integer
      :error -> nil
    end
  end

  defp blocks_to_bytes(nil), do: nil
  defp blocks_to_bytes(blocks), do: blocks * 1024

  defp percent_value(value, _total, _used) when is_binary(value) do
    value
    |> String.trim_trailing("%")
    |> Float.parse()
    |> case do
      {float, _rest} -> float
      :error -> nil
    end
  end

  defp percent_value(_value, total, used) when is_integer(total) and total > 0 do
    used / total * 100
  end

  defp percent_value(_value, _total, _used), do: nil

  defp read_mountinfo do
    case RawFileIO.read("/proc/self/mountinfo", source: :volume_status_mountinfo) do
      {:ok, content} -> content
      {:error, _reason} -> ""
    end
  rescue
    _error -> ""
  end
end
