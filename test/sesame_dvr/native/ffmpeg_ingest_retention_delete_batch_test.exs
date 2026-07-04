defmodule SesameDvr.Native.FFmpegIngestRetentionDeleteBatchTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Native.FFmpegIngest

  # Exercises the async retention delete path: the NIF enqueues the batch on
  # the native RawFileIO pool and the result comes back as a message. With
  # the NIF loaded this never takes the sync DirtyIo fallback.
  test "retention delete batch deletes files through the async pool" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_retention_delete_batch_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf(root) end)

    paths =
      for index <- 1..3 do
        path = Path.join(root, "segment_#{index}.m4s")
        File.write!(path, "payload-#{index}")
        path
      end

    entries =
      Enum.map(paths, fn path ->
        %{
          kind: "segment",
          path: path,
          recursive: false,
          volume_id: "test-volume",
          volume_root: root,
          writer_id: "test-writer",
          camera: "test-camera",
          hour_key: "2026/07/04/12",
          segment_id: Path.basename(path),
          delete_task_id: "",
          preview_format: ""
        }
      end)

    assert {:ok, %{marked: marked, failures: []}} =
             FFmpegIngest.actual_index_retention_delete_batch(entries, 0, 0)

    assert is_integer(marked)
    refute Enum.any?(paths, &File.exists?/1)
  end

  test "retention delete batch reports per-path failures without aborting the batch" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_retention_delete_batch_fail_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf(root) end)

    good_path = Path.join(root, "segment_ok.m4s")
    File.write!(good_path, "payload")

    # A directory deleted with recursive: false fails at the unlink; the rest
    # of the batch must still be processed.
    dir_path = Path.join(root, "not_a_file")
    File.mkdir_p!(dir_path)

    entries = [
      %{
        kind: "segment",
        path: dir_path,
        recursive: false,
        volume_id: "test-volume",
        volume_root: root,
        writer_id: "test-writer",
        camera: "test-camera",
        hour_key: "2026/07/04/12",
        segment_id: "not_a_file",
        delete_task_id: "",
        preview_format: ""
      },
      %{
        kind: "segment",
        path: good_path,
        recursive: false,
        volume_id: "test-volume",
        volume_root: root,
        writer_id: "test-writer",
        camera: "test-camera",
        hour_key: "2026/07/04/12",
        segment_id: "segment_ok.m4s",
        delete_task_id: "",
        preview_format: ""
      }
    ]

    assert {:ok, %{failures: failures}} =
             FFmpegIngest.actual_index_retention_delete_batch(entries, 0, 0)

    assert [{failed_path, reason}] = failures
    assert failed_path == dir_path
    assert is_atom(reason)
    assert File.dir?(dir_path)
    refute File.exists?(good_path)
  end
end
