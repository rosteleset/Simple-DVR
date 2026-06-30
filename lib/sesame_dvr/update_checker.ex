defmodule SesameDvr.UpdateChecker do
  @moduledoc false

  alias SesameDvr.HotPatch
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Version

  @default_index_url "https://license.sesameware.com/sesame-dvr-artifacts/protected/index.json"
  @default_timeout_ms 15_000

  def status(opts \\ []) do
    now = DateTime.utc_now()

    version_info =
      opts
      |> Keyword.get_lazy(:version_info, &Version.info/0)
      |> HotPatch.effective_version_info()

    license_status = license_status(opts)
    host = host_target(opts)
    index_url = index_url(opts)

    base = %{
      checkedAt: DateTime.to_iso8601(now),
      status: "unknown",
      available: false,
      availableReason: nil,
      indexUrl: index_url,
      current: current_summary(version_info, license_status),
      host: host,
      latest: nil,
      hotPatch: nil,
      hotPatchChain: [],
      error: nil
    }

    allowed_update_channels = allowed_update_channels(license_status)

    with {:ok, index} <- fetch_index(index_url, opts),
         {:ok, artifact} <- select_artifact(index, host, allowed_update_channels) do
      latest = artifact_summary(artifact, fetch_artifact_contract(artifact, opts))
      hot_patch_chain = select_hot_patch_chain(index, host, version_info, allowed_update_channels)
      hot_patch = hot_patch_chain |> List.first() |> hot_patch_summary()

      %{
        base
        | status: availability_status(version_info, latest, license_status),
          available: update_available?(version_info, latest, license_status),
          availableReason: available_reason(version_info, latest, license_status),
          latest: latest,
          hotPatch: hot_patch,
          hotPatchChain: Enum.map(hot_patch_chain, &hot_patch_summary/1)
      }
    else
      {:error, {:no_matching_artifact, available}} ->
        %{
          base
          | status: "unsupported_host",
            error: %{
              code: "no_matching_artifact",
              message: "No artifact is available for this host OS/version/arch.",
              available: available
            }
        }

      {:error, reason} ->
        %{base | status: "error", error: error_summary(reason)}
    end
  end

  defp index_url(opts) do
    Keyword.get(opts, :index_url) ||
      env_value("SESAME_DVR_ARTIFACT_INDEX_URL") ||
      Application.get_env(:sesame_dvr, :artifact_index_url) ||
      @default_index_url
  end

  defp fetch_index(_url, opts) do
    cond do
      Keyword.has_key?(opts, :index) ->
        normalize_index(Keyword.get(opts, :index))

      Keyword.has_key?(opts, :index_json) ->
        decode_index(Keyword.get(opts, :index_json))

      app_index = Application.get_env(:sesame_dvr, :artifact_index) ->
        normalize_index(app_index)

      app_index_json = Application.get_env(:sesame_dvr, :artifact_index_json) ->
        decode_index(app_index_json)

      true ->
        http_get_json(index_url(opts), opts)
    end
  end

  defp normalize_index(%{} = index), do: {:ok, index}
  defp normalize_index(_other), do: {:error, :invalid_index}

  defp decode_index(json) when is_binary(json) do
    case Jason.decode(json) do
      {:ok, %{} = index} -> {:ok, index}
      {:ok, _other} -> {:error, :invalid_index}
      {:error, error} -> {:error, {:invalid_index_json, Exception.message(error)}}
    end
  end

  defp decode_index(_other), do: {:error, :invalid_index}

  defp select_artifact(index, host, allowed_update_channels) do
    artifacts = Map.get(index, "artifacts") || []

    cond do
      not is_list(artifacts) ->
        {:error, :invalid_index}

      artifact =
          artifacts
          |> Enum.filter(fn artifact ->
            artifact_matches_host?(artifact, host) and
                artifact_update_channel_allowed?(artifact, allowed_update_channels)
          end)
          |> Enum.sort(&artifact_preferred?(&1, &2, allowed_update_channels))
          |> List.first() ->
        {:ok, artifact}

      true ->
        available =
          artifacts
          |> Enum.filter(&is_map/1)
          |> Enum.filter(&artifact_update_channel_allowed?(&1, allowed_update_channels))
          |> Enum.map(fn artifact ->
            [Map.get(artifact, "os"), Map.get(artifact, "version"), Map.get(artifact, "arch")]
            |> Enum.reject(&blank?/1)
            |> Enum.join(" ")
          end)
          |> Enum.reject(&(&1 == ""))
          |> Enum.uniq()
          |> Enum.sort()

        {:error, {:no_matching_artifact, available}}
    end
  end

  defp select_hot_patch_chain(index, host, version_info, allowed_update_channels) do
    patches = Map.get(index, "hotPatches") || Map.get(index, "hot_patches") || []
    current_build_id = map_value(version_info || %{}, :buildId)

    do_select_hot_patch_chain(
      List.wrap(patches),
      host,
      string_value(current_build_id),
      allowed_update_channels,
      MapSet.new(),
      []
    )
  end

  defp do_select_hot_patch_chain(_patches, _host, "", _channels, _visited, acc),
    do: Enum.reverse(acc)

  defp do_select_hot_patch_chain(patches, host, current_build_id, channels, visited, acc) do
    cond do
      length(acc) >= 16 ->
        Enum.reverse(acc)

      MapSet.member?(visited, current_build_id) ->
        Enum.reverse(acc)

      patch =
          patches
          |> Enum.filter(fn patch ->
            hot_patch_matches_host?(patch, host) and
              artifact_update_channel_allowed?(patch, channels) and
                string_value(Map.get(patch, "fromBuildId")) == current_build_id
          end)
          |> Enum.sort(&hot_patch_preferred?(&1, &2, channels))
          |> List.first() ->
        next_build_id = string_value(Map.get(patch, "toBuildId"))

        if next_build_id == "" or next_build_id == current_build_id do
          Enum.reverse([patch | acc])
        else
          do_select_hot_patch_chain(
            patches,
            host,
            next_build_id,
            channels,
            MapSet.put(visited, current_build_id),
            [patch | acc]
          )
        end

      true ->
        Enum.reverse(acc)
    end
  end

  defp hot_patch_preferred?(left, right, allowed_update_channels) do
    left_rank = artifact_update_channel_rank(left, allowed_update_channels)
    right_rank = artifact_update_channel_rank(right, allowed_update_channels)

    cond do
      left_rank != right_rank ->
        left_rank < right_rank

      hot_patch_sort_key(left) != hot_patch_sort_key(right) ->
        hot_patch_sort_key(left) > hot_patch_sort_key(right)

      true ->
        string_value(Map.get(left, "patchId")) > string_value(Map.get(right, "patchId"))
    end
  end

  defp hot_patch_sort_key(patch) do
    [
      string_value(Map.get(patch, "sourceCommitDate")),
      string_value(Map.get(patch, "createdAt")),
      string_value(Map.get(patch, "toBuildId"))
    ]
    |> Enum.join("|")
  end

  defp hot_patch_matches_host?(%{} = patch, host) do
    Map.get(patch, "artifactType") == "beam_hot_patch" and
      Map.get(patch, "os") == host.os and
      version_equal?(Map.get(patch, "version"), host.version) and
      Map.get(patch, "arch") == host.arch and
      not blank?(hot_patch_manifest_url(patch))
  end

  defp hot_patch_matches_host?(_patch, _host), do: false

  defp hot_patch_summary(nil), do: nil

  defp hot_patch_summary(%{} = patch) do
    %{
      artifactType: "beam_hot_patch",
      patchId: Map.get(patch, "patchId"),
      fromBuildId: Map.get(patch, "fromBuildId"),
      toBuildId: Map.get(patch, "toBuildId"),
      sourceCommit: Map.get(patch, "sourceCommit"),
      sourceCommitDate: Map.get(patch, "sourceCommitDate"),
      manifestJsonUrl: hot_patch_manifest_url(patch),
      manifestSha256: Map.get(patch, "manifestSha256"),
      manifestBytes: Map.get(patch, "manifestBytes"),
      manifestSignatureUrl:
        Map.get(patch, "manifestSignatureUrl") || Map.get(patch, "signatureUrl"),
      manifestSignatureSha256:
        Map.get(patch, "manifestSignatureSha256") || Map.get(patch, "signatureSha256"),
      manifestSignatureBytes:
        Map.get(patch, "manifestSignatureBytes") || Map.get(patch, "signatureBytes"),
      signatureRequired: Map.get(patch, "signatureRequired"),
      signatureAlgorithm:
        Map.get(patch, "manifestSignatureAlgorithm") || Map.get(patch, "signatureAlgorithm"),
      releaseSigningPublicKeyUrl:
        Map.get(patch, "releaseSigningPublicKeyUrl") || Map.get(patch, "publicKeyUrl"),
      releaseSigningPublicKeySha256:
        Map.get(patch, "releaseSigningPublicKeySha256") || Map.get(patch, "publicKeySha256"),
      releaseSigningPublicKeyBytes:
        Map.get(patch, "releaseSigningPublicKeyBytes") || Map.get(patch, "publicKeyBytes"),
      updateChannel: artifact_update_channel(patch),
      modules: Map.get(patch, "modules") || Map.get(patch, "moduleAllowlist") || [],
      staticFiles: Map.get(patch, "staticFiles") || [],
      staticFileCount: Map.get(patch, "staticFileCount"),
      requiresQuiesce: Map.get(patch, "requiresQuiesce") || []
    }
    |> compact_map()
  end

  defp hot_patch_manifest_url(%{} = patch) do
    Map.get(patch, "manifestJsonUrl") ||
      Map.get(patch, "hotPatchJsonUrl") ||
      Map.get(patch, "artifactJsonUrl")
  end

  defp artifact_matches_host?(%{} = artifact, host) do
    Map.get(artifact, "os") == host.os and
      version_equal?(Map.get(artifact, "version"), host.version) and
      Map.get(artifact, "arch") == host.arch and
      not blank?(Map.get(artifact, "artifactJsonUrl"))
  end

  defp artifact_matches_host?(_artifact, _host), do: false

  defp artifact_update_channel_allowed?(%{} = artifact, allowed_update_channels) do
    artifact_update_channel(artifact) in allowed_update_channels
  end

  defp artifact_update_channel_allowed?(_artifact, _allowed_update_channels), do: false

  defp artifact_update_channel_rank(%{} = artifact, allowed_update_channels) do
    channel = artifact_update_channel(artifact)

    case Enum.find_index(allowed_update_channels, &(&1 == channel)) do
      nil -> length(allowed_update_channels)
      index -> index
    end
  end

  defp artifact_preferred?(left, right, allowed_update_channels) do
    left_rank = artifact_update_channel_rank(left, allowed_update_channels)
    right_rank = artifact_update_channel_rank(right, allowed_update_channels)

    cond do
      left_rank != right_rank ->
        left_rank < right_rank

      artifact_sort_key(left) != artifact_sort_key(right) ->
        artifact_sort_key(left) > artifact_sort_key(right)

      true ->
        string_value(Map.get(left, "buildId")) > string_value(Map.get(right, "buildId"))
    end
  end

  defp artifact_update_channel(%{} = artifact) do
    artifact
    |> map_value(:updateChannel)
    |> case do
      value when is_binary(value) and value != "" -> value
      _other -> "release"
    end
  end

  defp version_equal?(left, right), do: string_value(left) == string_value(right)

  defp current_summary(version_info, license_status) when is_map(version_info) do
    target = map_value(version_info, :target) || %{}

    %{
      buildId: map_value(version_info, :buildId),
      commit: map_value(version_info, :commit),
      commitSha: map_value(version_info, :commitSha),
      channel: map_value(version_info, :channel),
      updateChannel: map_value(version_info, :updateChannel),
      protected: map_value(version_info, :protected),
      allowedUpdateChannels: allowed_update_channels(license_status),
      anchor: current_anchor_summary(version_info, license_status),
      target: %{
        os: map_value(target, :os),
        arch: map_value(target, :arch),
        distribution: map_value(target, :distribution)
      }
    }
  end

  defp current_summary(_version_info, license_status), do: current_summary(%{}, license_status)

  defp artifact_summary(%{} = artifact, contract) do
    %{
      buildId: Map.get(artifact, "buildId"),
      channel: Map.get(artifact, "channel"),
      updateChannel: artifact_update_channel(artifact),
      profile: Map.get(artifact, "profile"),
      sourceCommit: Map.get(artifact, "sourceCommit"),
      sourceCommitDate: Map.get(artifact, "sourceCommitDate"),
      artifactJsonUrl: Map.get(artifact, "artifactJsonUrl"),
      artifactSha256: Map.get(artifact, "artifactSha256"),
      artifactBytes: Map.get(artifact, "artifactBytes"),
      anchor: artifact_anchor_summary(artifact, contract),
      target: %{
        os: Map.get(artifact, "os"),
        version: Map.get(artifact, "version"),
        arch: Map.get(artifact, "arch"),
        distribution: Map.get(artifact, "distribution")
      }
    }
  end

  defp fetch_artifact_contract(%{} = artifact, opts) do
    cond do
      Keyword.has_key?(opts, :artifact_contract) ->
        normalize_optional_contract(Keyword.get(opts, :artifact_contract))

      Keyword.has_key?(opts, :artifact_contract_json) ->
        decode_optional_contract(Keyword.get(opts, :artifact_contract_json))

      contract = Application.get_env(:sesame_dvr, :artifact_contract) ->
        normalize_optional_contract(contract)

      contract_json = Application.get_env(:sesame_dvr, :artifact_contract_json) ->
        decode_optional_contract(contract_json)

      fetch_artifact_contract?(opts) ->
        artifact
        |> Map.get("artifactJsonUrl")
        |> fetch_artifact_contract_url(opts)

      true ->
        nil
    end
  end

  defp fetch_artifact_contract(_artifact, _opts), do: nil

  defp fetch_artifact_contract_url(url, opts) do
    if blank?(url) do
      nil
    else
      case http_get_json(url, opts) do
        {:ok, %{} = contract} -> contract
        _other -> nil
      end
    end
  end

  defp normalize_optional_contract(%{} = contract), do: contract
  defp normalize_optional_contract(_other), do: nil

  defp decode_optional_contract(json) when is_binary(json) do
    case Jason.decode(json) do
      {:ok, %{} = contract} -> contract
      _other -> nil
    end
  end

  defp decode_optional_contract(_other), do: nil

  defp fetch_artifact_contract?(opts) do
    cond do
      Keyword.has_key?(opts, :fetch_artifact_contract) ->
        Keyword.get(opts, :fetch_artifact_contract) == true

      Keyword.has_key?(opts, :http_get) ->
        true

      index_provided?(opts) ->
        false

      true ->
        true
    end
  end

  defp index_provided?(opts) do
    Keyword.has_key?(opts, :index) or
      Keyword.has_key?(opts, :index_json) or
      not is_nil(Application.get_env(:sesame_dvr, :artifact_index)) or
      not is_nil(Application.get_env(:sesame_dvr, :artifact_index_json))
  end

  defp current_anchor_summary(version_info, license_status) do
    version_anchor = map_value(version_info || %{}, :anchor) || %{}
    status_anchor = map_value(license_status || %{}, :anchor) || %{}

    %{
      required: anchor_required?(version_anchor) or anchor_required?(status_anchor),
      configured: map_value(status_anchor, :configured),
      loaded: map_value(status_anchor, :loaded),
      valid: map_value(status_anchor, :valid),
      reason: map_value(status_anchor, :reason),
      functions: map_value(status_anchor, :functions),
      anchorId: map_value(status_anchor, :anchorId),
      metadataPath: map_value(status_anchor, :metadataPath),
      path: map_value(status_anchor, :path),
      expectedSha256: map_value(status_anchor, :expectedSha256)
    }
    |> compact_map()
  end

  defp artifact_anchor_summary(artifact, contract) do
    anchor =
      runtime_anchor(contract || %{}) ||
        runtime_anchor(artifact || %{}) ||
        map_value(artifact || %{}, :anchor) ||
        %{}

    summary =
      %{
        required: map_value(anchor, :required),
        requiredId: map_value(anchor, :requiredId),
        requiredAbi: map_value(anchor, :requiredAbi),
        minVersion: map_value(anchor, :minVersion),
        maxVersion: map_value(anchor, :maxVersion)
      }
      |> compact_map()

    if map_size(summary) == 0, do: nil, else: summary
  end

  defp runtime_anchor(%{} = document) do
    runtime = map_value(document, :runtime) || %{}

    case map_value(runtime, :anchor) || map_value(document, :anchor) do
      %{} = anchor -> anchor
      _other -> nil
    end
  end

  defp runtime_anchor(_document), do: nil

  defp update_available?(version_info, latest, license_status) do
    build_update_available?(version_info, latest) or
      anchor_repair_available?(version_info, latest, license_status)
  end

  defp build_update_available?(version_info, latest) do
    cond do
      same_source_commit?(version_info, latest) ->
        false

      candidate_not_newer?(version_info, latest) ->
        false

      source_commit_known?(version_info, latest) ->
        true

      true ->
        build_id_update_available?(version_info, latest)
    end
  end

  defp available_reason(version_info, latest, license_status) do
    cond do
      build_update_available?(version_info, latest) -> "new_build"
      anchor_repair_available?(version_info, latest, license_status) -> "anchor_required"
      true -> nil
    end
  end

  defp availability_status(version_info, latest, license_status) do
    current_build_id = map_value(version_info || %{}, :buildId)

    cond do
      update_available?(version_info, latest, license_status) ->
        "available"

      same_source_commit?(version_info, latest) or same_build?(version_info, latest) ->
        "current"

      candidate_not_newer?(version_info, latest) ->
        "current"

      blank?(current_build_id) ->
        "unknown_current"

      true ->
        "unknown"
    end
  end

  defp anchor_repair_available?(version_info, latest, license_status) do
    same_build?(version_info, latest) and
      target_anchor_required?(version_info, latest) and
      not current_anchor_ready?(license_status)
  end

  defp same_build?(version_info, latest) do
    current_build_id = map_value(version_info || %{}, :buildId)
    latest_build_id = latest[:buildId]

    is_binary(current_build_id) and current_build_id != "" and
      is_binary(latest_build_id) and latest_build_id != "" and
      current_build_id == latest_build_id
  end

  defp build_id_update_available?(version_info, latest) do
    cond do
      candidate_newer?(version_info, latest) ->
        true

      candidate_not_newer?(version_info, latest) ->
        false

      true ->
        build_id_changed?(version_info, latest)
    end
  end

  defp build_id_changed?(version_info, latest) do
    current_build_id = map_value(version_info || %{}, :buildId)
    latest_build_id = latest[:buildId]

    is_binary(current_build_id) and current_build_id != "" and
      is_binary(latest_build_id) and latest_build_id != "" and
      current_build_id != latest_build_id
  end

  defp candidate_newer?(version_info, latest) do
    case candidate_order(version_info, latest) do
      :newer -> true
      _other -> false
    end
  end

  defp candidate_not_newer?(version_info, latest) do
    case candidate_order(version_info, latest) do
      :older -> true
      :same -> true
      _other -> false
    end
  end

  defp candidate_order(version_info, latest) do
    with current when is_integer(current) <- current_sort_unix(version_info),
         candidate when is_integer(candidate) <- latest_sort_unix(latest) do
      cond do
        candidate > current -> :newer
        candidate < current -> :older
        true -> :same
      end
    else
      _other -> :unknown
    end
  end

  defp current_sort_unix(version_info) do
    version_info
    |> map_value(:commitDate)
    |> parse_datetime_unix()
    |> fallback_nil(build_id_unix(map_value(version_info || %{}, :buildId)))
  end

  defp latest_sort_unix(latest) do
    latest[:sourceCommitDate]
    |> parse_datetime_unix()
    |> fallback_nil(build_id_unix(latest[:buildId]))
  end

  defp artifact_sort_key(artifact) do
    {
      artifact
      |> Map.get("sourceCommitDate")
      |> parse_datetime_unix()
      |> fallback_nil(build_id_unix(Map.get(artifact, "buildId")))
      |> case do
        value when is_integer(value) -> value
        _other -> 0
      end,
      string_value(Map.get(artifact, "buildId"))
    }
  end

  defp parse_datetime_unix(value) do
    value = string_value(value)

    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> DateTime.to_unix(datetime)
      _other -> nil
    end
  end

  defp build_id_unix(value) do
    value = string_value(value)

    case Regex.run(~r/-(\d{14})Z$/, value) do
      [_, timestamp] ->
        with {:ok, naive} <- NaiveDateTime.from_iso8601(format_build_timestamp(timestamp)),
             {:ok, datetime} <- DateTime.from_naive(naive, "Etc/UTC") do
          DateTime.to_unix(datetime)
        else
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp format_build_timestamp(
         <<year::binary-size(4), month::binary-size(2), day::binary-size(2), hour::binary-size(2),
           minute::binary-size(2), second::binary-size(2)>>
       ) do
    "#{year}-#{month}-#{day}T#{hour}:#{minute}:#{second}"
  end

  defp fallback_nil(nil, fallback), do: fallback
  defp fallback_nil(value, _fallback), do: value

  defp same_source_commit?(version_info, latest) do
    case source_commits(version_info, latest) do
      {current, latest} when is_binary(current) and is_binary(latest) ->
        commits_match?(current, latest)

      _other ->
        false
    end
  end

  defp source_commit_known?(version_info, latest) do
    case source_commits(version_info, latest) do
      {current, latest} -> is_binary(current) and is_binary(latest)
    end
  end

  defp source_commits(version_info, latest) do
    current =
      map_value(version_info || %{}, :commitSha)
      |> fallback_blank(map_value(version_info || %{}, :commit))
      |> string_value()

    latest =
      latest[:sourceCommit]
      |> fallback_blank(latest[:commitSha])
      |> fallback_blank(latest[:commit])
      |> string_value()

    {empty_to_nil(current), empty_to_nil(latest)}
  end

  defp fallback_blank(value, fallback) do
    if blank?(value), do: fallback, else: value
  end

  defp commits_match?(left, right) do
    left = String.downcase(String.trim(left))
    right = String.downcase(String.trim(right))

    cond do
      left == "" or right == "" ->
        false

      left == right ->
        true

      min(byte_size(left), byte_size(right)) >= 7 ->
        String.starts_with?(left, right) or String.starts_with?(right, left)

      true ->
        false
    end
  end

  defp target_anchor_required?(version_info, latest) do
    anchor_required?(latest[:anchor]) or
      anchor_required?(map_value(version_info || %{}, :anchor))
  end

  defp current_anchor_ready?(license_status) do
    anchor = map_value(license_status || %{}, :anchor) || %{}

    map_value(anchor, :configured) == true and
      map_value(anchor, :loaded) == true and
      map_value(anchor, :valid) == true and
      anchor_functions_ready?(anchor)
  end

  defp anchor_functions_ready?(%{} = anchor) do
    functions = map_value(anchor, :functions)

    not is_map(functions) or
      Enum.all?(
        [
          "anchorCapabilities",
          "anchorChallengeResponse",
          "anchorInit",
          "codecSamplePlan",
          "hlsPlaylistFinalize",
          "ingestTimestampPlan",
          "segmentIndexNormalizeEntriesBatch",
          "segmentIndexRangeBatchBoundary",
          "segmentIndexRangeBoundary"
        ],
        &(map_value(functions, &1) == true)
      )
  end

  defp anchor_functions_ready?(_anchor), do: false

  defp anchor_required?(%{} = anchor) do
    case map_value(anchor, :required) do
      true -> true
      "true" -> true
      _other -> false
    end
  end

  defp anchor_required?(_anchor), do: false

  defp host_target(opts) do
    os_release =
      Keyword.get(opts, :os_release) ||
        Application.get_env(:sesame_dvr, :artifact_host_os_release) ||
        read_os_release()

    %{
      os: os_release["ID"],
      version: os_release["VERSION_ID"],
      prettyName: os_release["PRETTY_NAME"],
      arch:
        Keyword.get(opts, :arch) ||
          Application.get_env(:sesame_dvr, :artifact_host_arch) ||
          host_arch()
    }
  end

  defp license_status(opts) do
    cond do
      Keyword.has_key?(opts, :license_status) ->
        Keyword.get(opts, :license_status)

      status = Application.get_env(:sesame_dvr, :license_status) ->
        status

      true ->
        LicenseGuard.status()
    end
  rescue
    _error -> nil
  end

  defp allowed_update_channels(license_status) do
    channels =
      env_update_channels() ||
        app_update_channels() ||
        license_update_channels(license_status) ||
        ["release"]

    channels
    |> Enum.map(&string_value/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> case do
      [] -> ["release"]
      values -> values
    end
  end

  defp env_update_channels do
    case env_value("SESAME_DVR_UPDATE_CHANNELS") do
      nil -> nil
      value -> split_update_channels(value)
    end
  end

  defp app_update_channels do
    case Application.get_env(:sesame_dvr, :update_channels) do
      value when is_list(value) -> value
      value when is_binary(value) -> split_update_channels(value)
      _other -> nil
    end
  end

  defp license_update_channels(license_status) do
    [
      [:lease, :lease, :artifact, :updateChannels],
      [:lease, :lease, :artifact, :updateChannel],
      [:license, :artifactConstraints, :updateChannels],
      [:license, :artifactConstraints, :updateChannel],
      [:offline, :license, :artifactConstraints, :updateChannels],
      [:offline, :license, :artifactConstraints, :updateChannel]
    ]
    |> Enum.find_value(&nested_update_channels(license_status, &1))
  end

  defp nested_update_channels(value, keys) do
    channels =
      Enum.reduce_while(keys, value, fn key, acc ->
        case map_value(acc, key) do
          nil -> {:halt, nil}
          value -> {:cont, value}
        end
      end)

    normalize_update_channels(channels)
  end

  defp normalize_update_channels(values) when is_list(values), do: values
  defp normalize_update_channels(value) when is_binary(value), do: split_update_channels(value)
  defp normalize_update_channels(_value), do: nil

  defp split_update_channels(value) when is_binary(value) do
    value
    |> String.split([",", " ", "\n", "\t"], trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp read_os_release do
    case File.read("/etc/os-release") do
      {:ok, content} -> parse_os_release(content)
      {:error, _reason} -> %{}
    end
  end

  def parse_os_release(content) when is_binary(content) do
    content
    |> String.split("\n")
    |> Enum.reduce(%{}, fn line, acc ->
      case String.split(line, "=", parts: 2) do
        [key, value] when key != "" ->
          Map.put(acc, key, unquote_os_release_value(value))

        _other ->
          acc
      end
    end)
  end

  defp unquote_os_release_value(value) do
    value
    |> String.trim()
    |> String.trim_leading("\"")
    |> String.trim_trailing("\"")
  end

  defp host_arch do
    case System.cmd("uname", ["-m"], stderr_to_stdout: true) do
      {arch, 0} -> normalize_arch(String.trim(arch))
      {_output, _status} -> nil
    end
  rescue
    _error -> nil
  end

  defp normalize_arch(arch) when arch in ["x86_64", "amd64"], do: "amd64"
  defp normalize_arch(arch) when arch in ["aarch64", "arm64"], do: "arm64"
  defp normalize_arch(arch), do: arch

  defp http_get_json(url, opts) do
    case Keyword.get(opts, :http_get) do
      client when is_function(client, 1) ->
        client.(url) |> decode_http_get_result()

      _other ->
        httpc_get_json(url, opts)
    end
  end

  defp decode_http_get_result({:ok, %{} = decoded}), do: {:ok, decoded}
  defp decode_http_get_result({:ok, body}) when is_binary(body), do: decode_index(body)
  defp decode_http_get_result({:error, reason}), do: {:error, reason}
  defp decode_http_get_result(_other), do: {:error, :invalid_http_response}

  defp httpc_get_json(url, opts) do
    with :ok <- ensure_http_started() do
      timeout = Keyword.get(opts, :timeout_ms, @default_timeout_ms)

      http_options =
        [
          timeout: timeout,
          connect_timeout: timeout,
          autoredirect: false
        ] ++ ssl_options(url)

      request = {String.to_charlist(url), [{~c"Accept", ~c"application/json"}]}

      case :httpc.request(:get, request, http_options, body_format: :binary) do
        {:ok, {{_version, status, _reason}, _headers, response_body}} when status in 200..299 ->
          decode_index(response_body)

        {:ok, {{_version, status, _reason}, _headers, response_body}} ->
          {:error, {:http_status, status, response_error(response_body)}}

        {:error, reason} ->
          {:error, {:http_error, reason}}
      end
    end
  end

  defp ensure_http_started do
    case Application.ensure_all_started(:inets) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, _app}} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp ssl_options("https://" <> _rest) do
    [
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        depth: 4,
        customize_hostname_check: [
          match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
        ]
      ]
    ]
  rescue
    _error -> [ssl: [verify: :verify_none]]
  end

  defp ssl_options(_url), do: []

  defp response_error(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{} = decoded} -> decoded
      _other -> String.slice(body, 0, 500)
    end
  end

  defp error_summary({:http_status, status, detail}) do
    %{code: "http_status", status: status, detail: detail}
  end

  defp error_summary({:http_error, reason}) do
    %{code: "http_error", reason: inspect(reason)}
  end

  defp error_summary({:invalid_index_json, message}) do
    %{code: "invalid_index_json", message: message}
  end

  defp error_summary(reason) when is_atom(reason), do: %{code: Atom.to_string(reason)}
  defp error_summary(reason), do: %{code: "update_check_failed", reason: inspect(reason)}

  defp map_value(map, key) when is_map(map) and is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp map_value(map, key) when is_map(map) and is_binary(key) do
    Map.get(map, key) || Map.get(map, String.to_existing_atom(key))
  rescue
    ArgumentError -> Map.get(map, key)
  end

  defp map_value(_map, _key), do: nil

  defp compact_map(map) when is_map(map) do
    Map.reject(map, fn {_key, value} -> value in [nil, "", [], %{}] end)
  end

  defp env_value(name) do
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> value
    end
  end

  defp string_value(value) when is_binary(value), do: String.trim(value)
  defp string_value(value) when is_integer(value), do: Integer.to_string(value)
  defp string_value(_value), do: ""

  defp empty_to_nil(""), do: nil
  defp empty_to_nil(value), do: value

  defp blank?(value), do: string_value(value) == ""
end
