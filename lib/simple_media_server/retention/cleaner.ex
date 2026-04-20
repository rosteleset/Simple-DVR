defmodule SimpleMediaServer.Retention.Cleaner do
  @moduledoc false

  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.Timestamps

  @day_ms 24 * 60 * 60 * 1_000

  def cleanup(dvr_root, cameras) do
    now_ms = System.system_time(:millisecond)

    Enum.each(cameras, fn
      %Camera{} = camera -> cleanup_camera(dvr_root, camera, now_ms)
      _other -> :ok
    end)

    :ok
  end

  defp cleanup_camera(_dvr_root, %Camera{retention_days: retention_days}, _now_ms)
       when not is_number(retention_days) or retention_days < 0 do
    :ok
  end

  defp cleanup_camera(
         dvr_root,
         %Camera{name: camera_name, retention_days: retention_days},
         now_ms
       ) do
    base_dir = Path.join(dvr_root, camera_name)
    retention_ms = trunc(retention_days * @day_ms)

    if File.dir?(base_dir) do
      base_dir
      |> safe_ls()
      |> Enum.each(fn day_name ->
        cleanup_day(base_dir, day_name, retention_ms, now_ms)
      end)
    end
  end

  defp cleanup_day(base_dir, day_name, retention_ms, now_ms) do
    day_path = Path.join(base_dir, day_name)

    if File.dir?(day_path) and String.match?(day_name, ~r/^\d{4}-\d{2}-\d{2}$/) do
      case day_end_ms(day_name) do
        {:ok, day_end_ms} when now_ms - day_end_ms > retention_ms ->
          _ = File.rm_rf(day_path)

        {:ok, _day_end_ms} ->
          day_path
          |> safe_ls()
          |> Enum.each(fn hour_name ->
            cleanup_hour(day_path, day_name, hour_name, retention_ms, now_ms)
          end)

        {:error, _reason} ->
          :ok
      end
    end
  end

  defp cleanup_hour(day_path, day_name, hour_name, retention_ms, now_ms) do
    hour_path = Path.join(day_path, hour_name)

    if File.dir?(hour_path) and String.match?(hour_name, ~r/^\d{2}$/) do
      case hour_end_ms(day_name, hour_name) do
        {:ok, hour_end_ms} when now_ms - hour_end_ms > retention_ms ->
          _ = File.rm_rf(hour_path)

        _other ->
          :ok
      end
    end
  end

  defp day_end_ms(day_name) do
    with [year, month, day] <- String.split(day_name, "-", trim: true),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, 23, 59, 59),
         {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
      {:ok, unix * 1_000 + 999}
    else
      _other -> {:error, :bad_day}
    end
  end

  defp hour_end_ms(day_name, hour_name) do
    with [year, month, day] <- String.split(day_name, "-", trim: true),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour_name),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, hour, 59, 59),
         {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
      {:ok, unix * 1_000 + 999}
    else
      _other -> {:error, :bad_hour}
    end
  end

  defp safe_ls(path) do
    case File.ls(path) do
      {:ok, entries} -> entries
      {:error, _reason} -> []
    end
  end
end
