defmodule SesameDvr.Web.AgentControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Writer
  alias SesameDvr.EdgeAgents.AuthRateLimiter
  alias SesameDvr.EdgeAgents.Registry
  alias SesameDvr.Ingest.PushSessionRegistry
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Onvif
  alias SesameDvr.Onvif.EventStore
  alias SesameDvr.Web.AgentSocket
  alias SesameDvr.Web.Router

  setup do
    unique = System.unique_integer([:positive])
    dvr_root = Path.join(System.tmp_dir!(), "sms_agent_api_dvr_#{unique}")
    config_path = Path.join(System.tmp_dir!(), "sms_agent_api_config_#{unique}.json")

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: []
    }

    old_config_path = System.get_env("SESAME_DVR_CONFIG_PATH")
    old_store_state = :sys.get_state(Store)
    old_guard_state = :sys.get_state(LicenseGuard)
    old_auth_rate_state = :sys.get_state(AuthRateLimiter)
    old_registry_state = :sys.get_state(Registry)
    old_publish_tokens_state = :sys.get_state(SesameDvr.EdgeAgents.PublishTokens)
    old_push_session_state = :sys.get_state(PushSessionRegistry)
    old_event_store_state = :sys.get_state(EventStore)
    event_dir = Path.join(System.tmp_dir!(), "sms_agent_api_onvif_events_#{unique}")
    motion_ranges_dir = Path.join(Path.dirname(event_dir), "motion-event-ranges")
    old_motion_ranges_dir = Application.get_env(:sesame_dvr, :motion_event_ranges_dir)

    File.write!(config_path, Jason.encode!(Writer.to_map(config)))
    System.put_env("SESAME_DVR_CONFIG_PATH", config_path)
    Application.put_env(:sesame_dvr, :motion_event_ranges_dir, motion_ranges_dir)
    :sys.replace_state(Store, fn _old_state -> config end)

    :sys.replace_state(EventStore, fn state ->
      %{
        state
        | dir: event_dir,
          motion_dir: motion_ranges_dir,
          runtime_events: %{},
          motion_started_at: %{}
      }
    end)

    with_license_features(["edge_agent"])
    AuthRateLimiter.reset()

    on_exit(fn ->
      restore_env("SESAME_DVR_CONFIG_PATH", old_config_path)

      if is_nil(old_motion_ranges_dir) do
        Application.delete_env(:sesame_dvr, :motion_event_ranges_dir)
      else
        Application.put_env(:sesame_dvr, :motion_event_ranges_dir, old_motion_ranges_dir)
      end

      :sys.replace_state(Store, fn _old_state -> old_store_state end)
      :sys.replace_state(LicenseGuard, fn _old_state -> old_guard_state end)
      :sys.replace_state(AuthRateLimiter, fn _old_state -> old_auth_rate_state end)
      :sys.replace_state(Registry, fn _old_state -> old_registry_state end)
      :sys.replace_state(PushSessionRegistry, fn _old_state -> old_push_session_state end)

      :sys.replace_state(SesameDvr.EdgeAgents.PublishTokens, fn _old_state ->
        old_publish_tokens_state
      end)

      :sys.replace_state(EventStore, fn _old_state -> old_event_store_state end)
      LicenseGuard.refresh()
      File.rm_rf!(dvr_root)
      File.rm_rf!(event_dir)
      File.rm_rf!(motion_ranges_dir)
      File.rm(config_path)
    end)

    {:ok, config_path: config_path}
  end

  test "creates an edge agent and enrolls it" do
    create_conn =
      conn(
        :post,
        "/api/agents",
        Jason.encode!(%{
          "id" => "agt-nanopi-test",
          "name" => "NanoPi test",
          "password" => "enroll-secret",
          "capabilities" => ["rtmp_push"]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201

    assert %{"agent" => %{"id" => "agt-nanopi-test", "enrollmentPasswordConfigured" => true}} =
             Jason.decode!(create_conn.resp_body)

    enroll_conn =
      conn(
        :post,
        "/api/agents/enroll",
        Jason.encode!(%{
          "agentId" => "agt-nanopi-test",
          "password" => "enroll-secret",
          "version" => "0.1.0",
          "capabilities" => ["rtmp_push", "onvif_events"]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert enroll_conn.status == 200

    assert %{
             "agentId" => "agt-nanopi-test",
             "agentSecret" => secret,
             "controlUrl" => control_url
           } = Jason.decode!(enroll_conn.resp_body)

    assert is_binary(secret)
    assert String.starts_with?(control_url, "ws://")
    assert String.ends_with?(control_url, "/agent/v1/connect")

    list_conn = conn(:get, "/api/agents") |> Router.call([])
    assert list_conn.status == 200

    assert %{"agents" => [%{"id" => "agt-nanopi-test", "enrolled" => true}]} =
             Jason.decode!(list_conn.resp_body)
  end

  test "deletes an edge agent" do
    _secret = create_enrolled_agent!("agt-delete")

    delete_conn = conn(:delete, "/api/agents/agt-delete") |> Router.call([])
    assert delete_conn.status == 200
    assert %{"id" => "agt-delete", "deleted" => true} = Jason.decode!(delete_conn.resp_body)

    show_conn = conn(:get, "/api/agents/agt-delete") |> Router.call([])
    assert show_conn.status == 404
  end

  test "rotates an edge agent secret" do
    old_secret = create_enrolled_agent!("agt-rotate")

    rotate_conn = conn(:post, "/api/agents/agt-rotate/rotate-secret") |> Router.call([])
    assert rotate_conn.status == 200

    assert %{
             "agent" => %{"id" => "agt-rotate", "enrolled" => true},
             "agentSecret" => new_secret
           } = Jason.decode!(rotate_conn.resp_body)

    assert is_binary(new_secret)
    refute new_secret == old_secret
    assert {:error, :unauthorized} = SesameDvr.EdgeAgents.authenticate("agt-rotate", old_secret)
    assert {:ok, _agent} = SesameDvr.EdgeAgents.authenticate("agt-rotate", new_secret)
  end

  test "lists multiple agents with runtime status and without secrets" do
    _online_secret = create_enrolled_agent!("agt-list-online")
    _offline_secret = create_enrolled_agent!("agt-list-offline")
    {:ok, online_agent} = Store.fetch_agent("agt-list-online")

    assert {:push, {:text, _welcome_json}, _state} = AgentSocket.init(%{agent: online_agent})

    conn = conn(:get, "/api/agents") |> Router.call([])
    assert conn.status == 200

    assert %{"agents" => agents} = Jason.decode!(conn.resp_body)
    by_id = Map.new(agents, &{&1["id"], &1})

    assert %{"status" => "online", "enrolled" => true} = by_id["agt-list-online"]
    assert %{"status" => "offline", "enrolled" => true} = by_id["agt-list-offline"]

    for agent <- agents do
      refute Map.has_key?(agent, "agentSecret")
      refute Map.has_key?(agent, "secretHash")
      refute Map.has_key?(agent, "passwordHash")
    end
  end

  test "agent connect requires a websocket upgrade request" do
    secret = create_enrolled_agent!("agt-connect")

    conn =
      conn(:get, "/agent/v1/connect?agentId=agt-connect&agentSecret=#{secret}")
      |> Router.call([])

    assert conn.status == 426
    assert %{"error" => "websocket_upgrade_required"} = Jason.decode!(conn.resp_body)
  end

  test "enrollment failures are rate limited" do
    with_agent_auth_rate_limit(max_failures: 2, window_ms: 60_000, block_ms: 60_000)

    create_conn =
      conn(
        :post,
        "/api/agents",
        Jason.encode!(%{
          "id" => "agt-enroll-limit",
          "name" => "Enroll limit",
          "password" => "correct-password",
          "capabilities" => ["rtmp_push"]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201

    for _ <- 1..2 do
      denied_conn =
        conn(
          :post,
          "/api/agents/enroll",
          Jason.encode!(%{"agentId" => "agt-enroll-limit", "password" => "wrong-password"})
        )
        |> put_json_content_type()
        |> Router.call([])

      assert denied_conn.status == 401
    end

    limited_conn =
      conn(
        :post,
        "/api/agents/enroll",
        Jason.encode!(%{"agentId" => "agt-enroll-limit", "password" => "correct-password"})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert limited_conn.status == 429
    assert ["60"] = get_resp_header(limited_conn, "retry-after")

    assert %{"error" => "agent_auth_rate_limited", "retryAfterSeconds" => 60} =
             Jason.decode!(limited_conn.resp_body)
  end

  test "agent connect auth failures are rate limited" do
    with_agent_auth_rate_limit(max_failures: 1, window_ms: 60_000, block_ms: 60_000)
    _secret = create_enrolled_agent!("agt-connect-limit")

    denied_conn =
      conn(:get, "/agent/v1/connect?agentId=agt-connect-limit&agentSecret=wrong-secret")
      |> Router.call([])

    assert denied_conn.status == 401

    limited_conn =
      conn(:get, "/agent/v1/connect?agentId=agt-connect-limit&agentSecret=wrong-secret")
      |> Router.call([])

    assert limited_conn.status == 429
    assert %{"error" => "agent_auth_rate_limited"} = Jason.decode!(limited_conn.resp_body)
  end

  test "agent commands are reported offline until the websocket is connected" do
    _secret = create_enrolled_agent!("agt-command-offline")

    conn =
      conn(
        :post,
        "/api/agents/agt-command-offline/commands",
        Jason.encode!(%{"command" => "scan_onvif", "payload" => %{"timeoutMs" => 1_000}})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 202

    assert %{
             "agentId" => "agt-command-offline",
             "command" => "scan_onvif",
             "queued" => false,
             "status" => "offline"
           } = Jason.decode!(conn.resp_body)
  end

  test "agent command capabilities are enforced server-side" do
    create_conn =
      conn(
        :post,
        "/api/agents",
        Jason.encode!(%{
          "id" => "agt-capability-policy",
          "name" => "Capability policy",
          "password" => "enroll-secret",
          "capabilities" => ["rtmp_push"]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201

    denied_conn =
      conn(
        :post,
        "/api/agents/agt-capability-policy/commands",
        Jason.encode!(%{
          "command" => "start_onvif_events",
          "payload" => %{"agentCameraId" => "cam-a"}
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert denied_conn.status == 403

    assert %{"error" => "agent_capability_disabled", "capability" => "onvif_events"} =
             Jason.decode!(denied_conn.resp_body)
  end

  test "agent commands are idempotent and track lifecycle" do
    _secret = create_enrolled_agent!("agt-command-online")
    {:ok, agent} = Store.fetch_agent("agt-command-online")

    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "agent-stream",
              source: "push://agent-stream",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "agent",
                stream_name: "agent-stream",
                agent_id: "agt-command-online",
                agent_camera_id: "cam-a"
              }
            }
            | config.cameras
          ]
      }
    end)

    first_conn =
      conn(
        :post,
        "/api/agents/agt-command-online/commands",
        Jason.encode!(%{
          "command" => "start_media",
          "idempotencyKey" => "media-cam-a",
          "timeoutMs" => 5_000,
          "payload" => %{"agentCameraId" => "cam-a"}
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert first_conn.status == 202

    assert %{
             "agentId" => "agt-command-online",
             "command" => "start_media",
             "commandId" => command_id,
             "payload" => %{
               "publish" => %{"token" => "[redacted]", "url" => redacted_publish_url}
             },
             "queued" => true,
             "status" => "queued"
           } = Jason.decode!(first_conn.resp_body)

    assert String.contains?(redacted_publish_url, "token=[redacted]")

    assert_receive {:agent_command,
                    %{
                      commandId: ^command_id,
                      command: "start_media",
                      payload: %{
                        "publish" => %{"token" => publish_token, "url" => publish_url}
                      }
                    }}

    assert publish_token != "[redacted]"
    assert String.contains?(publish_url, "rtmp://")
    assert String.contains?(publish_url, publish_token)

    assert {:ok, %{cameraName: "agent-stream", publisherKind: "agent"}} =
             SesameDvr.EdgeAgents.PublishTokens.verify("agent-stream", publish_token,
               agent_id: "agt-command-online",
               agent_camera_id: "cam-a"
             )

    duplicate_conn =
      conn(
        :post,
        "/api/agents/agt-command-online/commands",
        Jason.encode!(%{
          "command" => "start_media",
          "idempotencyKey" => "media-cam-a",
          "payload" => %{"agentCameraId" => "cam-a"}
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert duplicate_conn.status == 202

    assert %{
             "commandId" => ^command_id,
             "duplicate" => true,
             "dispatchStatus" => "duplicate"
           } = Jason.decode!(duplicate_conn.resp_body)

    refute_receive {:agent_command, _command}, 50

    ack = Jason.encode!(%{"type" => "command_ack", "commandId" => command_id})
    assert {:ok, ^state} = AgentSocket.handle_in({ack, [opcode: :text]}, state)

    commands_conn = conn(:get, "/api/agents/agt-command-online/commands") |> Router.call([])
    assert commands_conn.status == 200

    assert %{"commands" => [%{"commandId" => ^command_id, "status" => "acked"}]} =
             Jason.decode!(commands_conn.resp_body)

    result = Jason.encode!(%{"type" => "command_result", "commandId" => command_id, "ok" => true})
    assert {:ok, ^state} = AgentSocket.handle_in({result, [opcode: :text]}, state)

    commands_conn = conn(:get, "/api/agents/agt-command-online/commands") |> Router.call([])
    assert commands_conn.status == 200

    assert %{"commands" => [%{"commandId" => ^command_id, "status" => "completed"}]} =
             Jason.decode!(commands_conn.resp_body)
  end

  test "agent camera snapshot proxy returns image bytes from websocket command" do
    _secret = create_enrolled_agent!("agt-snapshot")
    {:ok, agent} = Store.fetch_agent("agt-snapshot")

    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})

    task =
      Task.async(fn ->
        conn(:get, "/api/agents/agt-snapshot/cameras/cam-a/snapshot.jpg?timeoutMs=1000")
        |> Router.call([])
      end)

    assert_receive {:agent_command,
                    %{
                      commandId: command_id,
                      command: "get_snapshot",
                      timeoutMs: 1_500,
                      payload: %{
                        "cameraId" => "cam-a",
                        "snapshotTimeoutMs" => 1_000
                      }
                    }}

    image = <<0xFF, 0xD8, 0xFF, 0xD9>>

    result =
      Jason.encode!(%{
        "type" => "command_result",
        "commandId" => command_id,
        "name" => "get_snapshot",
        "ok" => true,
        "result" => %{
          "cameraId" => "cam-a",
          "contentType" => "image/jpeg",
          "source" => "manual_url",
          "cacheHit" => false,
          "dataBase64" => Base.encode64(image)
        }
      })

    assert {:ok, ^state} = AgentSocket.handle_in({result, [opcode: :text]}, state)

    conn = Task.await(task)
    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["image/jpeg; charset=utf-8"]
    assert get_resp_header(conn, "x-sesame-snapshot-source") == ["manual_url"]
    assert conn.resp_body == image
  end

  test "agent remote camera config update requires reason and awaits command result" do
    _secret = create_enrolled_agent!("agt-camera-config")
    {:ok, agent} = Store.fetch_agent("agt-camera-config")

    missing_reason_conn =
      conn(
        :put,
        "/api/agents/agt-camera-config/cameras/cam-a/config",
        Jason.encode!(%{"camera" => %{"name" => "Camera A"}})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert missing_reason_conn.status == 422

    assert %{"error" => "agent_config_reason_required"} =
             Jason.decode!(missing_reason_conn.resp_body)

    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})

    task =
      Task.async(fn ->
        conn(
          :put,
          "/api/agents/agt-camera-config/cameras/cam-a/config",
          Jason.encode!(%{
            "reason" => "operator edit",
            "camera" => %{
              "name" => "Camera A",
              "rtspUrl" => "rtsp://user:secret@10.0.0.10/stream",
              "enabled" => true
            }
          })
        )
        |> put_json_content_type()
        |> Router.call([])
      end)

    assert_receive {:agent_command,
                    %{
                      commandId: command_id,
                      command: "update_camera_config",
                      payload: %{
                        "reason" => "operator edit",
                        "camera" => %{
                          "id" => "cam-a",
                          "agentCameraId" => "cam-a",
                          "name" => "Camera A"
                        }
                      }
                    }}

    result =
      Jason.encode!(%{
        "type" => "command_result",
        "commandId" => command_id,
        "ok" => true,
        "result" => %{
          "camera" => %{
            "agentCameraId" => "cam-a",
            "name" => "Camera A",
            "rtspUrlRedacted" => "rtsp://user:[redacted]@10.0.0.10/stream"
          }
        }
      })

    assert {:ok, ^state} = AgentSocket.handle_in({result, [opcode: :text]}, state)

    conn = Task.await(task)
    assert conn.status == 200

    assert %{"agentCameraId" => "cam-a", "camera" => %{"agentCameraId" => "cam-a"}} =
             Jason.decode!(conn.resp_body)
  end

  test "agent remote camera delete requires explicit confirmation" do
    _secret = create_enrolled_agent!("agt-camera-delete")
    {:ok, agent} = Store.fetch_agent("agt-camera-delete")

    denied_conn =
      conn(
        :delete,
        "/api/agents/agt-camera-delete/cameras/cam-a/config",
        Jason.encode!(%{"reason" => "remove stale camera", "confirm" => "delete wrong"})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert denied_conn.status == 422

    assert %{"error" => "agent_config_delete_confirmation_required"} =
             Jason.decode!(denied_conn.resp_body)

    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})

    task =
      Task.async(fn ->
        conn(
          :delete,
          "/api/agents/agt-camera-delete/cameras/cam-a/config",
          Jason.encode!(%{"reason" => "remove stale camera", "confirm" => "delete cam-a"})
        )
        |> put_json_content_type()
        |> Router.call([])
      end)

    assert_receive {:agent_command,
                    %{
                      commandId: command_id,
                      command: "delete_camera_config",
                      payload: %{
                        "cameraId" => "cam-a",
                        "reason" => "remove stale camera"
                      }
                    }}

    result =
      Jason.encode!(%{
        "type" => "command_result",
        "commandId" => command_id,
        "ok" => true,
        "result" => %{"cameraId" => "cam-a"}
      })

    assert {:ok, ^state} = AgentSocket.handle_in({result, [opcode: :text]}, state)

    conn = Task.await(task)
    assert conn.status == 200
    assert %{"agentCameraId" => "cam-a", "deleted" => true} = Jason.decode!(conn.resp_body)
  end

  test "agent remote settings update is sent through command API" do
    _secret = create_enrolled_agent!("agt-remote-config")
    {:ok, agent} = Store.fetch_agent("agt-remote-config")
    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})

    task =
      Task.async(fn ->
        conn(
          :put,
          "/api/agents/agt-remote-config/remote-config",
          Jason.encode!(%{
            "reason" => "change worker limit",
            "config" => %{"maxConcurrentMedia" => 4}
          })
        )
        |> put_json_content_type()
        |> Router.call([])
      end)

    assert_receive {:agent_command,
                    %{
                      commandId: command_id,
                      command: "update_agent_config",
                      payload: %{
                        "reason" => "change worker limit",
                        "config" => %{"maxConcurrentMedia" => 4}
                      }
                    }}

    result =
      Jason.encode!(%{
        "type" => "command_result",
        "commandId" => command_id,
        "ok" => true,
        "result" => %{
          "config" => %{"maxConcurrentMedia" => 4},
          "restartRequired" => false
        }
      })

    assert {:ok, ^state} = AgentSocket.handle_in({result, [opcode: :text]}, state)

    conn = Task.await(task)
    assert conn.status == 200
    assert %{"config" => %{"maxConcurrentMedia" => 4}} = Jason.decode!(conn.resp_body)
  end

  test "agent commands time out when no result arrives" do
    _secret = create_enrolled_agent!("agt-command-timeout")
    {:ok, agent} = Store.fetch_agent("agt-command-timeout")

    assert {:push, {:text, _welcome_json}, _state} = AgentSocket.init(%{agent: agent})

    conn =
      conn(
        :post,
        "/api/agents/agt-command-timeout/commands",
        Jason.encode!(%{
          "command" => "collect_diagnostics",
          "idempotencyKey" => "diag-1",
          "timeoutMs" => 100
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 202
    assert %{"commandId" => command_id, "status" => "queued"} = Jason.decode!(conn.resp_body)
    assert_receive {:agent_command, %{commandId: ^command_id}}

    Process.sleep(150)

    commands_conn = conn(:get, "/api/agents/agt-command-timeout/commands") |> Router.call([])
    assert commands_conn.status == 200

    assert %{"commands" => [%{"commandId" => ^command_id, "status" => "timed_out"}]} =
             Jason.decode!(commands_conn.resp_body)
  end

  test "agent log tail is available through the API" do
    _secret = create_enrolled_agent!("agt-logs")
    {:ok, agent} = Store.fetch_agent("agt-logs")

    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})

    logs =
      Jason.encode!(%{
        "type" => "logs",
        "entries" => [
          %{"level" => "info", "message" => "media session started", "cameraId" => "cam-a"},
          %{
            "level" => "warn",
            "message" =>
              "camera reconnecting rtsp://admin:secret@10.0.0.10/stream?token=leaked-token",
            "data" => %{
              "password" => "secret",
              "publishUrl" => "rtmp://dvr.example.com/push/cam-a?token=publish-token"
            }
          }
        ]
      })

    assert {:ok, ^state} = AgentSocket.handle_in({logs, [opcode: :text]}, state)

    conn = conn(:get, "/api/agents/agt-logs/logs") |> Router.call([])
    assert conn.status == 200

    assert %{
             "agentId" => "agt-logs",
             "logs" => [
               %{"cameraId" => "cam-a", "level" => "info", "message" => "media session started"},
               %{
                 "level" => "warning",
                 "message" =>
                   "camera reconnecting rtsp://[redacted]@10.0.0.10/stream?token=[redacted]",
                 "data" => %{
                   "password" => "[redacted]",
                   "publishUrl" => "rtmp://dvr.example.com/push/cam-a?token=[redacted]"
                 }
               }
             ]
           } = Jason.decode!(conn.resp_body)
  end

  test "external push publish token is separate from playback auth token" do
    publish_token = SesameDvr.Web.ManagementToken.generate()
    playback_token = "viewer-token"

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "external-push",
              source: "push://external-push",
              source_type: "push",
              auth_mode: "static",
              auth_token: playback_token,
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "external-push",
                token_hash: SesameDvr.Web.ManagementToken.hash_token(publish_token)
              }
            }
            | config.cameras
          ]
      }
    end)

    assert {:ok, %{cameraName: "external-push", publisherKind: "external"}} =
             SesameDvr.EdgeAgents.verify_publish_token("external-push", publish_token,
               publisher_kind: "external"
             )

    assert {:error, :invalid_publish_token} =
             SesameDvr.EdgeAgents.verify_publish_token("external-push", playback_token,
               publisher_kind: "external"
             )
  end

  test "rotates direct external push publish token through stream API" do
    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "external-push",
              source: "push://external-push",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "external-push"
              }
            }
            | config.cameras
          ]
      }
    end)

    conn =
      conn(:post, "/api/streams/external-push/push-token/rotate")
      |> put_req_header("x-forwarded-proto", "https")
      |> put_req_header("x-forwarded-host", "dvr.example.com")
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "stream" => %{
               "name" => "external-push",
               "push" => %{"publisherKind" => "external", "streamName" => "external-push"}
             },
             "publish" => %{
               "transport" => "rtmp",
               "publisherKind" => "external",
               "streamName" => "external-push",
               "token" => token,
               "url" => publish_url
             }
           } = Jason.decode!(conn.resp_body)

    assert String.starts_with?(publish_url, "rtmp://dvr.example.com/push/external-push")
    assert String.contains?(publish_url, token)

    assert {:ok, %{cameraName: "external-push", publisherKind: "external"}} =
             SesameDvr.EdgeAgents.verify_publish_token("external-push", token,
               publisher_kind: "external"
             )
  end

  test "stream update preserves external push publish token when push settings are saved" do
    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "external-push",
              source: "push://external-push",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "external-push"
              }
            }
            | config.cameras
          ]
      }
    end)

    rotate_conn = conn(:post, "/api/streams/external-push/push-token/rotate") |> Router.call([])
    assert rotate_conn.status == 200
    assert %{"publish" => %{"token" => token}} = Jason.decode!(rotate_conn.resp_body)

    update_body =
      Jason.encode!(%{
        "sourceType" => "push",
        "enabled" => true,
        "disableAudio" => false,
        "retentionDays" => nil,
        "authMode" => "none",
        "authToken" => nil,
        "push" => %{
          "transport" => "rtmp",
          "publisherKind" => "external",
          "streamName" => "external-push"
        }
      })

    update_conn =
      conn(:put, "/api/streams/external-push", update_body)
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert {:ok, %{cameraName: "external-push", publisherKind: "external"}} =
             SesameDvr.EdgeAgents.verify_publish_token("external-push", token,
               publisher_kind: "external"
             )
  end

  test "push ingest sessions validate publish tokens and reject duplicate publishers" do
    publish_token = SesameDvr.Web.ManagementToken.generate()

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "external-push",
              source: "push://external-push",
              source_type: "push",
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "external-push",
                token_hash: SesameDvr.Web.ManagementToken.hash_token(publish_token)
              }
            }
            | config.cameras
          ]
      }
    end)

    assert {:ok, session} =
             PushSessionRegistry.authorize("external-push", publish_token,
               publisher_kind: "external",
               remote_addr: "192.0.2.10"
             )

    assert %{
             sessionId: session_id,
             cameraName: "external-push",
             streamName: "external-push",
             publisherKind: "external",
             status: "active",
             remoteAddress: "192.0.2.10"
           } = session

    assert {:error, {:push_session_already_active, %{sessionId: ^session_id}}} =
             PushSessionRegistry.authorize("external-push", publish_token,
               publisher_kind: "external"
             )

    assert {:ok, %{status: "active", bytesReceived: 1024, videoCodec: "h264"}} =
             PushSessionRegistry.heartbeat(session_id, %{
               "bytesReceived" => 1024,
               "videoCodec" => "h264"
             })

    assert %{sessionId: ^session_id, bytesReceived: 1024} =
             PushSessionRegistry.stream_session("external-push")

    conn = conn(:get, "/api/push-ingest/sessions") |> Router.call([])
    assert conn.status == 200
    assert %{"sessions" => [%{"sessionId" => ^session_id}]} = Jason.decode!(conn.resp_body)

    assert {:ok, %{status: "closed", closeReason: "disconnect"}} =
             PushSessionRegistry.finish(session_id)

    assert {:ok, %{status: "active"}} =
             PushSessionRegistry.authorize("external-push", publish_token,
               publisher_kind: "external"
             )
  end

  test "RTMP callback endpoints authorize, update, and close push sessions" do
    publish_token = SesameDvr.Web.ManagementToken.generate()

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "rtmp-callback",
              source: "push://rtmp-callback",
              source_type: "push",
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "rtmp-callback",
                token_hash: SesameDvr.Web.ManagementToken.hash_token(publish_token)
              }
            }
            | config.cameras
          ]
      }
    end)

    publish_conn =
      conn(
        :post,
        "/api/push-ingest/rtmp/publish",
        URI.encode_query(%{
          "app" => "push",
          "name" => "rtmp-callback",
          "token" => publish_token,
          "addr" => "203.0.113.10"
        })
      )
      |> put_req_header("content-type", "application/x-www-form-urlencoded")
      |> Router.call([])

    assert publish_conn.status == 200

    assert %{
             "ok" => true,
             "session" => %{
               "sessionId" => session_id,
               "streamName" => "rtmp-callback",
               "publisherKind" => "external",
               "remoteAddress" => "203.0.113.10"
             }
           } = Jason.decode!(publish_conn.resp_body)

    update_conn =
      conn(
        :post,
        "/api/push-ingest/rtmp/update",
        URI.encode_query(%{
          "name" => "rtmp-callback",
          "bytes" => "4096",
          "vcodec" => "h264",
          "acodec" => "aac"
        })
      )
      |> put_req_header("content-type", "application/x-www-form-urlencoded")
      |> Router.call([])

    assert update_conn.status == 200

    assert %{
             "ok" => true,
             "session" => %{
               "sessionId" => ^session_id,
               "bytesReceived" => 4096,
               "videoCodec" => "h264",
               "audioCodec" => "aac"
             }
           } = Jason.decode!(update_conn.resp_body)

    done_conn =
      conn(
        :post,
        "/api/push-ingest/rtmp/done",
        URI.encode_query(%{"name" => "rtmp-callback", "reason" => "publish_done"})
      )
      |> put_req_header("content-type", "application/x-www-form-urlencoded")
      |> Router.call([])

    assert done_conn.status == 200

    assert %{
             "ok" => true,
             "session" => %{
               "sessionId" => ^session_id,
               "status" => "closed",
               "closeReason" => "publish_done"
             }
           } = Jason.decode!(done_conn.resp_body)

    refute PushSessionRegistry.stream_session("rtmp-callback")
  end

  test "RTMP callback publish rejects invalid tokens" do
    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "rtmp-denied",
              source: "push://rtmp-denied",
              source_type: "push",
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "rtmp-denied",
                token_hash: SesameDvr.Web.ManagementToken.hash_token("valid-token")
              }
            }
            | config.cameras
          ]
      }
    end)

    conn =
      conn(
        :post,
        "/api/push-ingest/rtmp/publish?name=rtmp-denied&token=wrong-token"
      )
      |> Router.call([])

    assert conn.status == 403
    assert %{"ok" => false, "error" => "invalid_publish_token"} = Jason.decode!(conn.resp_body)

    assert [%{streamName: "rtmp-denied", reason: "invalid_publish_token"} | _] =
             PushSessionRegistry.auth_failures()
  end

  test "RTMP push endpoint exposes separate publish and local pull URLs" do
    old_publish = System.get_env("SESAME_DVR_RTMP_PUBLISH_BASE_URL")
    old_pull = System.get_env("SESAME_DVR_RTMP_PULL_BASE_URL")

    System.put_env("SESAME_DVR_RTMP_PUBLISH_BASE_URL", "rtmp://public.example.com/push/")
    System.put_env("SESAME_DVR_RTMP_PULL_BASE_URL", "rtmp://127.0.0.1/push/")

    on_exit(fn ->
      restore_env("SESAME_DVR_RTMP_PUBLISH_BASE_URL", old_publish)
      restore_env("SESAME_DVR_RTMP_PULL_BASE_URL", old_pull)
    end)

    assert SesameDvr.Ingest.PushEndpoint.publish_url("cam-push", "secret") ==
             "rtmp://public.example.com/push/cam-push?token=secret"

    assert SesameDvr.Ingest.PushEndpoint.pull_url("cam-push") ==
             "rtmp://127.0.0.1/push/cam-push"
  end

  test "SRT push endpoint exposes one public caller port and local router pull URL" do
    old_publish_host = System.get_env("SESAME_DVR_SRT_PUBLISH_HOST")
    old_bind_host = System.get_env("SESAME_DVR_SRT_BIND_HOST")
    old_base_port = System.get_env("SESAME_DVR_SRT_BASE_PORT")
    old_latency = System.get_env("SESAME_DVR_SRT_LATENCY_MS")
    old_passphrase = System.get_env("SESAME_DVR_SRT_PASSPHRASE")

    System.put_env("SESAME_DVR_SRT_PUBLISH_HOST", "srt.example.com")
    System.put_env("SESAME_DVR_SRT_BIND_HOST", "0.0.0.0")
    System.put_env("SESAME_DVR_SRT_BASE_PORT", "12000")
    System.put_env("SESAME_DVR_SRT_LATENCY_MS", "250")
    System.put_env("SESAME_DVR_SRT_PASSPHRASE", "0123456789abcdef")

    on_exit(fn ->
      restore_env("SESAME_DVR_SRT_PUBLISH_HOST", old_publish_host)
      restore_env("SESAME_DVR_SRT_BIND_HOST", old_bind_host)
      restore_env("SESAME_DVR_SRT_BASE_PORT", old_base_port)
      restore_env("SESAME_DVR_SRT_LATENCY_MS", old_latency)
      restore_env("SESAME_DVR_SRT_PASSPHRASE", old_passphrase)
    end)

    publish =
      URI.parse(SesameDvr.Ingest.PushEndpoint.publish_url("cam-push", "secret", transport: "srt"))

    pull = URI.parse(SesameDvr.Ingest.PushEndpoint.pull_url("cam-push", transport: "srt"))

    assert publish.scheme == "srt"
    assert publish.host == "srt.example.com"
    assert publish.port == 12_000
    assert pull.scheme == "tcp"
    assert pull.host == "127.0.0.1"
    assert pull.port != publish.port
    assert URI.decode_query(pull.query)["listen"] == "1"

    publish_query = URI.decode_query(publish.query)
    assert publish_query["mode"] == "caller"
    assert publish_query["streamid"] == "sesame:stream=cam-push"
    assert publish_query["latency"] == "250000"
    assert publish_query["passphrase"] == "0123456789abcdef"
    refute publish.query =~ "secret"
  end

  test "push ingest sessions accept edge agent short-lived publish tokens" do
    _secret = create_enrolled_agent!("agt-push-session")

    camera = %Config.Camera{
      name: "agent-push",
      source: "push://agent-push",
      source_type: "push",
      enabled: true,
      push: %Config.Camera.Push{
        publisher_kind: "agent",
        stream_name: "agent-push",
        agent_id: "agt-push-session",
        agent_camera_id: "cam-a"
      }
    }

    :sys.replace_state(Store, fn config ->
      %{config | cameras: [camera | config.cameras]}
    end)

    assert {:ok, issued} =
             SesameDvr.EdgeAgents.PublishTokens.issue_agent_token(camera, ttl_ms: 60_000)

    assert {:ok, session} =
             PushSessionRegistry.authorize("agent-push", issued.token,
               publisher_kind: "agent",
               agent_id: "agt-push-session",
               agent_camera_id: "cam-a"
             )

    assert %{
             cameraName: "agent-push",
             streamName: "agent-push",
             publisherKind: "agent",
             agentId: "agt-push-session",
             agentCameraId: "cam-a",
             publishTokenExpiresAt: expires_at
           } = session

    assert expires_at == issued.expiresAt
  end

  test "stream status includes edge agent publisher context" do
    _secret = create_enrolled_agent!("agt-push-status")

    camera = %Config.Camera{
      name: "agent-push-status",
      source: "push://agent-push-status",
      source_type: "push",
      enabled: true,
      push: %Config.Camera.Push{
        publisher_kind: "agent",
        stream_name: "agent-push-status",
        agent_id: "agt-push-status",
        agent_camera_id: "cam-status",
        onvif_events_requested: true
      }
    }

    agent_camera = %Config.AgentCamera{
      agent_id: "agt-push-status",
      agent_camera_id: "cam-status",
      name: "Door",
      rtsp_url_redacted: "rtsp://user:***@192.168.1.10/stream1",
      media_status: "ready",
      onvif_status: "online",
      last_seen_at: "2026-05-18T06:00:00Z"
    }

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [camera | config.cameras],
          agent_cameras: [agent_camera | config.agent_cameras]
      }
    end)

    Registry.touch("agt-push-status", %{status: "online", lastSeenAt: "2026-05-18T06:01:00Z"})

    conn = conn(:get, "/api/streams/agent-push-status") |> Router.call([])
    assert conn.status == 200

    assert %{
             "push" => %{
               "publisherKind" => "agent",
               "agent" => %{"id" => "agt-push-status", "status" => "online"},
               "agentCamera" => %{
                 "agentCameraId" => "cam-status",
                 "mediaStatus" => "ready",
                 "onvifStatus" => "online",
                 "rtspUrlRedacted" => "rtsp://user:***@192.168.1.10/stream1"
               }
             },
             "onvifEventSource" => %{
               "source" => "agent",
               "status" => "on",
               "agentId" => "agt-push-status",
               "agentCameraId" => "cam-status"
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "stream status uses live edge agent ONVIF collector status" do
    _secret = create_enrolled_agent!("agt-live-onvif")

    camera = %Config.Camera{
      name: "agent-live-onvif-stream",
      source: "push://agent-live-onvif-stream",
      source_type: "push",
      enabled: true,
      push: %Config.Camera.Push{
        publisher_kind: "agent",
        stream_name: "agent-live-onvif-stream",
        agent_id: "agt-live-onvif",
        agent_camera_id: "cam-live-onvif",
        onvif_events_requested: true
      }
    }

    agent_camera = %Config.AgentCamera{
      agent_id: "agt-live-onvif",
      agent_camera_id: "cam-live-onvif",
      name: "Live ONVIF",
      rtsp_url_redacted: "rtsp://user:***@192.168.1.11/stream1"
    }

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [camera | config.cameras],
          agent_cameras: [agent_camera | config.agent_cameras]
      }
    end)

    Registry.touch("agt-live-onvif", %{
      status: "online",
      metrics: %{
        "onvif" => [
          %{
            "cameraId" => "cam-live-onvif",
            "running" => true,
            "mode" => "pullpoint",
            "state" => "running",
            "eventsSent" => 3
          }
        ]
      }
    })

    conn = conn(:get, "/api/streams/agent-live-onvif-stream") |> Router.call([])
    assert conn.status == 200

    assert %{
             "push" => %{
               "agentCamera" => %{
                 "onvifStatus" => %{"mode" => "pullpoint", "running" => true}
               }
             },
             "onvifEventSource" => %{
               "source" => "agent",
               "status" => "on"
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "stream status uses live edge agent media status" do
    _secret = create_enrolled_agent!("agt-live-media")

    camera = %Config.Camera{
      name: "agent-live-media-stream",
      source: "push://agent-live-media-stream",
      source_type: "push",
      enabled: true,
      push: %Config.Camera.Push{
        publisher_kind: "agent",
        stream_name: "agent-live-media-stream",
        agent_id: "agt-live-media",
        agent_camera_id: "cam-live-media"
      }
    }

    agent_camera = %Config.AgentCamera{
      agent_id: "agt-live-media",
      agent_camera_id: "cam-live-media",
      name: "Live Media",
      media_status: "ready"
    }

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [camera | config.cameras],
          agent_cameras: [agent_camera | config.agent_cameras]
      }
    end)

    live_media = %{
      "cameraId" => "cam-live-media",
      "cameraName" => "Live Media",
      "running" => true,
      "backend" => "ffmpeg_process",
      "lastError" => "RTP missed packets",
      "nextRetry" => "2026-05-18T06:05:00Z",
      "stats" => %{"connected" => false, "lastError" => "RTP missed packets"}
    }

    Registry.touch("agt-live-media", %{
      status: "online",
      metrics: %{"media" => [live_media]}
    })

    conn = conn(:get, "/api/streams/agent-live-media-stream") |> Router.call([])
    assert conn.status == 200

    assert %{
             "push" => %{
               "agentCamera" => %{
                 "mediaStatus" => %{
                   "backend" => "ffmpeg_process",
                   "cameraId" => "cam-live-media",
                   "lastError" => "RTP missed packets",
                   "running" => true
                 }
               }
             }
           } = Jason.decode!(conn.resp_body)

    assert {:ok, [%{mediaStatus: %{"running" => true, "lastError" => "RTP missed packets"}}]} =
             SesameDvr.EdgeAgents.cameras("agt-live-media")
  end

  test "disabling an agent stops linked media and ONVIF sessions" do
    _secret = create_enrolled_agent!("agt-disable-stop")
    {:ok, agent} = Store.fetch_agent("agt-disable-stop")

    assert {:push, {:text, _welcome_json}, _state} = AgentSocket.init(%{agent: agent})

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "agent-disable-stream",
              source: "push://agent-disable-stream",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "agent",
                stream_name: "agent-disable-stream",
                agent_id: "agt-disable-stop",
                agent_camera_id: "cam-disable",
                requested: true,
                onvif_events_requested: true
              }
            }
            | config.cameras
          ]
      }
    end)

    update_conn =
      conn(
        :patch,
        "/api/agents/agt-disable-stop",
        Jason.encode!(%{"enabled" => false})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert %{"agent" => %{"enabled" => false, "status" => "disabled"}} =
             Jason.decode!(update_conn.resp_body)

    assert_receive {:agent_command,
                    %{
                      command: "stop_media",
                      payload: %{"agentCameraId" => "cam-disable", "reason" => "agent_disabled"}
                    }}

    assert_receive {:agent_command,
                    %{
                      command: "stop_onvif_events",
                      payload: %{"agentCameraId" => "cam-disable", "reason" => "agent_disabled"}
                    }}

    command_conn =
      conn(
        :post,
        "/api/agents/agt-disable-stop/commands",
        Jason.encode!(%{"command" => "scan_onvif"})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert command_conn.status == 403
    assert %{"error" => "agent_disabled"} = Jason.decode!(command_conn.resp_body)

    stream_conn = conn(:get, "/api/streams/agent-disable-stream") |> Router.call([])
    assert stream_conn.status == 200

    assert %{
             "push" => %{"agent" => %{"status" => "disabled"}},
             "onvifEventSource" => %{"source" => "agent", "status" => "offline"}
           } = Jason.decode!(stream_conn.resp_body)
  end

  test "push ingest sessions record auth failures and clean stale publishers" do
    publish_token = SesameDvr.Web.ManagementToken.generate()

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "stale-push",
              source: "push://stale-push",
              source_type: "push",
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "stale-push",
                token_hash: SesameDvr.Web.ManagementToken.hash_token(publish_token)
              }
            }
            | config.cameras
          ]
      }
    end)

    assert {:error, :invalid_publish_token} =
             PushSessionRegistry.authorize("stale-push", "wrong-token",
               publisher_kind: "external",
               remote_addr: "198.51.100.10"
             )

    assert [%{streamName: "stale-push", reason: "invalid_publish_token"} | _] =
             PushSessionRegistry.auth_failures()

    stream_conn = conn(:get, "/api/streams/stale-push") |> Router.call([])
    assert stream_conn.status == 200

    assert %{"push" => %{"lastAuthFailure" => %{"reason" => "invalid_publish_token"}}} =
             Jason.decode!(stream_conn.resp_body)

    assert {:ok, %{sessionId: session_id}} =
             PushSessionRegistry.authorize("stale-push", publish_token,
               publisher_kind: "external",
               stale_after_ms: 1_000
             )

    :sys.replace_state(PushSessionRegistry, fn state ->
      update_in(state.sessions[session_id], fn session ->
        %{session | lastSeenAtMs: System.monotonic_time(:millisecond) - 2_000}
      end)
    end)

    assert %{closed: 1} = PushSessionRegistry.cleanup_stale()
    assert %{status: "closed", closeReason: "stale"} = PushSessionRegistry.session(session_id)
    assert is_nil(PushSessionRegistry.stream_session("stale-push"))
  end

  test "push ingest sessions count against maxStreams license limit" do
    with_license_features(["edge_agent"], %{"maxStreams" => 1})
    first_token = SesameDvr.Web.ManagementToken.generate()
    second_token = SesameDvr.Web.ManagementToken.generate()

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "push-one",
              source: "push://push-one",
              source_type: "push",
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "push-one",
                token_hash: SesameDvr.Web.ManagementToken.hash_token(first_token)
              }
            },
            %Config.Camera{
              name: "push-two",
              source: "push://push-two",
              source_type: "push",
              push: %Config.Camera.Push{
                publisher_kind: "external",
                stream_name: "push-two",
                token_hash: SesameDvr.Web.ManagementToken.hash_token(second_token)
              }
            }
            | config.cameras
          ]
      }
    end)

    assert {:ok, %{sessionId: session_id}} =
             PushSessionRegistry.authorize("push-one", first_token, publisher_kind: "external")

    assert {:error, :max_streams_exceeded} =
             PushSessionRegistry.authorize("push-two", second_token, publisher_kind: "external")

    assert {:ok, %{status: "closed"}} = PushSessionRegistry.finish(session_id)

    assert {:ok, %{streamName: "push-two"}} =
             PushSessionRegistry.authorize("push-two", second_token, publisher_kind: "external")
  end

  test "stream start and stop dispatch media commands to an agent-backed push camera" do
    _secret = create_enrolled_agent!("agt-stream-control")
    {:ok, agent} = Store.fetch_agent("agt-stream-control")

    assert {:push, {:text, _welcome_json}, _state} = AgentSocket.init(%{agent: agent})

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "agent-stream-control",
              source: "push://agent-stream-control",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "agent",
                stream_name: "agent-stream-control",
                agent_id: "agt-stream-control",
                agent_camera_id: "cam-control"
              }
            }
            | config.cameras
          ]
      }
    end)

    start_conn =
      conn(:post, "/api/streams/agent-stream-control/start")
      |> put_req_header("x-forwarded-proto", "https")
      |> put_req_header("x-forwarded-host", "dvr.example.com")
      |> Router.call([])

    assert start_conn.status == 200

    assert %{"name" => "agent-stream-control", "runtimeDesired" => true} =
             Jason.decode!(start_conn.resp_body)

    assert_receive {:agent_command,
                    %{
                      command: "start_media",
                      payload: %{
                        "cameraId" => "cam-control",
                        "agentCameraId" => "cam-control",
                        "publish" => %{"url" => publish_url}
                      }
                    }}

    assert String.starts_with?(publish_url, "rtmp://dvr.example.com/push/agent-stream-control")

    stop_conn = conn(:post, "/api/streams/agent-stream-control/stop") |> Router.call([])
    assert stop_conn.status == 200

    assert %{"name" => "agent-stream-control", "runtimeDesired" => false} =
             Jason.decode!(stop_conn.resp_body)

    assert_receive {:agent_command,
                    %{
                      command: "stop_media",
                      payload: %{"agentCameraId" => "cam-control"}
                    }}
  end

  test "agent reconnect restores requested media streams" do
    _secret = create_enrolled_agent!("agt-reconnect-media")
    {:ok, agent} = Store.fetch_agent("agt-reconnect-media")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "agent-reconnect-stream",
              source: "push://agent-reconnect-stream",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "agent",
                stream_name: "agent-reconnect-stream",
                agent_id: "agt-reconnect-media",
                agent_camera_id: "cam-reconnect",
                requested: true
              }
            }
            | config.cameras
          ]
      }
    end)

    assert {:push, {:text, _welcome_json}, state} =
             AgentSocket.init(%{agent: agent, base_url: "https://dvr.example.com"})

    assert {:ok, ^state} = AgentSocket.handle_info(:restore_agent_runtime, state)

    assert_receive {:agent_command,
                    %{
                      command: "start_media",
                      payload: %{
                        "cameraId" => "cam-reconnect",
                        "agentCameraId" => "cam-reconnect",
                        "streamName" => "agent-reconnect-stream",
                        "publish" => %{"url" => publish_url}
                      }
                    }}

    assert String.starts_with?(publish_url, "rtmp://dvr.example.com/push/agent-reconnect-stream")

    :ok = SesameDvr.Camera.Manager.stop("agent-reconnect-stream")
  end

  test "stream create and enable dispatch media commands to an agent-backed push camera" do
    _secret = create_enrolled_agent!("agt-stream-runtime")
    {:ok, agent} = Store.fetch_agent("agt-stream-runtime")

    assert {:push, {:text, _welcome_json}, _state} = AgentSocket.init(%{agent: agent})

    create_conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => "agent-created-stream",
          "sourceType" => "push",
          "enabled" => true,
          "push" => %{
            "transport" => "rtmp",
            "publisherKind" => "agent",
            "streamName" => "agent-created-stream",
            "agentId" => "agt-stream-runtime",
            "agentCameraId" => "cam-created"
          }
        })
      )
      |> put_json_content_type()
      |> put_req_header("x-forwarded-proto", "https")
      |> put_req_header("x-forwarded-host", "dvr.example.com")
      |> Router.call([])

    assert create_conn.status == 201

    assert_receive {:agent_command,
                    %{
                      command: "start_media",
                      payload: %{
                        "agentCameraId" => "cam-created",
                        "publish" => %{"url" => create_publish_url}
                      }
                    }}

    assert String.starts_with?(
             create_publish_url,
             "rtmp://dvr.example.com/push/agent-created-stream"
           )

    :ok = SesameDvr.Camera.Manager.stop("agent-created-stream")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras:
            Enum.map(
              config.cameras,
              &if(&1.name == "agent-created-stream", do: %{&1 | enabled: false}, else: &1)
            )
      }
    end)

    enable_conn =
      conn(:post, "/api/streams/agent-created-stream/enable")
      |> put_req_header("x-forwarded-proto", "https")
      |> put_req_header("x-forwarded-host", "dvr.example.com")
      |> Router.call([])

    assert enable_conn.status == 200

    assert_receive {:agent_command,
                    %{
                      command: "restart_media",
                      payload: %{
                        "agentCameraId" => "cam-created",
                        "publish" => %{"url" => enable_publish_url}
                      }
                    }}

    assert String.starts_with?(
             enable_publish_url,
             "rtmp://dvr.example.com/push/agent-created-stream"
           )

    :ok = SesameDvr.Camera.Manager.stop("agent-created-stream")
  end

  test "ONVIF event commands persist desired collector state" do
    _secret = create_enrolled_agent!("agt-onvif-desired")
    {:ok, agent} = Store.fetch_agent("agt-onvif-desired")

    assert {:push, {:text, _welcome_json}, _state} = AgentSocket.init(%{agent: agent})

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "agent-onvif-stream",
              source: "push://agent-onvif-stream",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "agent",
                stream_name: "agent-onvif-stream",
                agent_id: "agt-onvif-desired",
                agent_camera_id: "cam-onvif"
              }
            }
            | config.cameras
          ]
      }
    end)

    start_conn =
      conn(
        :post,
        "/api/agents/agt-onvif-desired/commands",
        Jason.encode!(%{
          "command" => "start_onvif_events",
          "payload" => %{"agentCameraId" => "cam-onvif"}
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert start_conn.status == 202
    assert_receive {:agent_command, %{command: "start_onvif_events"}}

    assert {:ok, %{push: %{onvif_events_requested: true}}} =
             Store.fetch_camera("agent-onvif-stream")

    stop_conn =
      conn(
        :post,
        "/api/agents/agt-onvif-desired/commands",
        Jason.encode!(%{
          "command" => "stop_onvif_events",
          "payload" => %{"agentCameraId" => "cam-onvif"}
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert stop_conn.status == 202
    assert_receive {:agent_command, %{command: "stop_onvif_events"}}

    assert {:ok, %{push: %{onvif_events_requested: false}}} =
             Store.fetch_camera("agent-onvif-stream")
  end

  test "agent reconnect restores requested ONVIF event collectors" do
    _secret = create_enrolled_agent!("agt-reconnect-onvif")
    {:ok, agent} = Store.fetch_agent("agt-reconnect-onvif")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "agent-reconnect-onvif-stream",
              source: "push://agent-reconnect-onvif-stream",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "agent",
                stream_name: "agent-reconnect-onvif-stream",
                agent_id: "agt-reconnect-onvif",
                agent_camera_id: "cam-reconnect-onvif",
                onvif_events_requested: true
              }
            }
            | config.cameras
          ]
      }
    end)

    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})
    assert {:ok, ^state} = AgentSocket.handle_info(:restore_agent_runtime, state)

    assert_receive {:agent_command,
                    %{
                      command: "start_onvif_events",
                      payload: %{
                        "cameraId" => "cam-reconnect-onvif",
                        "agentCameraId" => "cam-reconnect-onvif",
                        "streamName" => "agent-reconnect-onvif-stream"
                      }
                    }}
  end

  test "accepts ONVIF event batches from an authenticated agent" do
    secret = create_enrolled_agent!("agt-events")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Config.Camera{
              name: "agent-stream",
              source: "push://agent-stream",
              source_type: "push",
              enabled: true,
              push: %Config.Camera.Push{
                publisher_kind: "agent",
                stream_name: "agent-stream",
                agent_id: "agt-events",
                agent_camera_id: "cam-a"
              }
            }
            | config.cameras
          ]
      }
    end)

    conn =
      conn(
        :post,
        "/api/agents/agt-events/onvif/events/batch",
        Jason.encode!(%{
          "agentCameraId" => "cam-a",
          "events" => [
            %{
              "eventId" => "evt-1",
              "eventType" => "motion",
              "topic" => "tns1:RuleEngine/CellMotionDetector/Motion",
              "utcMs" => 1_777_777_001_000,
              "motion" => true,
              "payload" => %{
                "source" => "nanopi",
                "password" => "camera-secret",
                "snapshotUrl" => "rtsp://admin:camera-secret@10.0.0.10/stream?token=event-token"
              }
            }
          ]
        })
      )
      |> put_json_content_type()
      |> put_req_header("authorization", "Bearer #{secret}")
      |> Router.call([])

    assert conn.status == 202

    assert %{"agentId" => "agt-events", "stored" => 1, "failed" => 0} =
             Jason.decode!(conn.resp_body)

    device_id = SesameDvr.EdgeAgents.onvif_device_id("agt-events", "cam-a")
    events = EventStore.list(device_id, %{"events" => "true"}).events

    assert [
             %{
               "agentId" => "agt-events",
               "agentCameraId" => "cam-a",
               "eventId" => "evt-1",
               "motion" => true,
               "payload" => %{
                 "password" => "[redacted]",
                 "snapshotUrl" => "rtsp://[redacted]@10.0.0.10/stream?token=[redacted]"
               }
             }
           ] = events

    duplicate_conn =
      conn(
        :post,
        "/api/agents/agt-events/onvif/events/batch",
        Jason.encode!(%{
          "agentCameraId" => "cam-a",
          "events" => [
            %{
              "eventId" => "evt-1",
              "eventType" => "motion",
              "topic" => "tns1:RuleEngine/CellMotionDetector/Motion",
              "utcMs" => 1_777_777_001_000,
              "motion" => true,
              "payload" => %{"source" => "nanopi"}
            },
            %{
              "eventType" => "motion",
              "topic" => "tns1:RuleEngine/CellMotionDetector/Motion",
              "utcMs" => 1_777_777_002_000,
              "motion" => false,
              "motionTransition" => %{"from" => true, "to" => false},
              "payload" => %{"source" => "nanopi"}
            },
            %{
              "eventType" => "motion",
              "topic" => "tns1:RuleEngine/CellMotionDetector/Motion",
              "utcMs" => 1_777_777_002_000,
              "motion" => false,
              "payload" => %{"source" => "nanopi"}
            }
          ]
        })
      )
      |> put_json_content_type()
      |> put_req_header("authorization", "Bearer #{secret}")
      |> Router.call([])

    assert duplicate_conn.status == 202

    assert %{"stored" => 1, "failed" => 0, "duplicate" => 2} =
             Jason.decode!(duplicate_conn.resp_body)

    assert %{total: 2} = EventStore.list(device_id, %{"events" => "true"})

    :sys.replace_state(Store, fn config ->
      %{
        config
        | agent_cameras: [
            %Config.AgentCamera{
              agent_id: "agt-events",
              agent_camera_id: "cam-a",
              name: "Agent Camera A",
              onvif_status: "online"
            }
            | config.agent_cameras
          ]
      }
    end)

    list_conn =
      conn(:get, "/api/agents/agt-events/cameras/cam-a/onvif/events?events=true")
      |> Router.call([])

    assert list_conn.status == 200

    assert %{"deviceId" => ^device_id, "total" => 2, "events" => events} =
             Jason.decode!(list_conn.resp_body)

    assert Enum.any?(events, &(&1["agentCameraId"] == "cam-a"))
    assert Enum.any?(events, &(&1["motionTransition"] == %{"from" => true, "to" => false}))

    timeline =
      Onvif.motion_timeline_for_stream("agent-stream", %{
        "from" => 1_777_777_000,
        "to" => 1_777_777_010
      })

    assert [%{deviceId: ^device_id}] = timeline.devices
    assert Enum.any?(timeline.intervals, &(&1.state == "motion"))
  end

  test "agent websocket acknowledges ONVIF duplicate counts" do
    _secret = create_enrolled_agent!("agt-events-ws")
    {:ok, agent} = Store.fetch_agent("agt-events-ws")

    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})

    batch =
      Jason.encode!(%{
        "type" => "onvif_events_batch",
        "agentCameraId" => "cam-a",
        "events" => [
          %{
            "eventId" => "evt-ws-1",
            "topic" => "tns1:RuleEngine/CellMotionDetector/Motion",
            "utcMs" => 1_777_777_003_000,
            "motion" => true
          },
          %{
            "eventId" => "evt-ws-1",
            "topic" => "tns1:RuleEngine/CellMotionDetector/Motion",
            "utcMs" => 1_777_777_003_000,
            "motion" => true
          }
        ]
      })

    assert {:push, {:text, ack_json}, ^state} =
             AgentSocket.handle_in({batch, [opcode: :text]}, state)

    assert %{
             "type" => "onvif_events_batch_ack",
             "stored" => 1,
             "failed" => 0,
             "duplicate" => 1
           } = Jason.decode!(ack_json)
  end

  test "agent websocket records status and forwards commands" do
    agent = %Config.Agent{
      id: "agt-socket",
      name: "Socket agent",
      enabled: true,
      capabilities: ["rtmp_push"]
    }

    assert {:push, {:text, welcome_json}, state} = AgentSocket.init(%{agent: agent})
    assert %{"agentId" => "agt-socket", "type" => "welcome"} = Jason.decode!(welcome_json)

    heartbeat =
      Jason.encode!(%{
        "type" => "heartbeat",
        "version" => "0.2.0",
        "capabilities" => ["rtmp_push", "onvif_events"],
        "uptimeSeconds" => 42
      })

    assert {:push, {:text, ack_json}, state} =
             AgentSocket.handle_in({heartbeat, [opcode: :text]}, state)

    assert %{"type" => "heartbeat_ack"} = Jason.decode!(ack_json)

    assert %{status: "online", version: "0.2.0", uptimeSeconds: 42} =
             Registry.status("agt-socket")

    pong = Jason.encode!(%{"type" => "pong"})
    assert {:ok, ^state} = AgentSocket.handle_in({pong, [opcode: :text]}, state)

    command = %{
      type: "command",
      commandId: "cmd-test",
      command: "scan_onvif",
      payload: %{},
      issuedAt: "2026-05-17T00:00:00Z"
    }

    assert {:push, {:text, command_json}, ^state} =
             AgentSocket.handle_info({:agent_command, command}, state)

    assert %{"commandId" => "cmd-test", "type" => "command"} = Jason.decode!(command_json)

    assert :ok = AgentSocket.terminate(:normal, state)
    assert %{status: "offline"} = Registry.status("agt-socket")
  end

  test "agent websocket syncs cameras from status payload" do
    agent = %Config.Agent{
      id: "agt-status-cameras",
      name: "Status cameras agent",
      enabled: true,
      capabilities: ["rtmp_push", "onvif_events"]
    }

    assert {:ok, _agent} = Store.add_agent(agent)
    assert {:push, {:text, _welcome_json}, state} = AgentSocket.init(%{agent: agent})

    status =
      Jason.encode!(%{
        "type" => "status",
        "payload" => %{
          "config" => %{
            "cameras" => [
              %{
                "agentCameraId" => "cam-a",
                "name" => "Camera A",
                "sourceKind" => "rtsp",
                "rtspUrlRedacted" => "rtsp://[redacted]@10.0.0.10/stream"
              }
            ]
          }
        }
      })

    assert {:ok, ^state} = AgentSocket.handle_in({status, [opcode: :text]}, state)

    assert {:ok, [%{agentCameraId: "cam-a", name: "Camera A"}]} =
             SesameDvr.EdgeAgents.cameras("agt-status-cameras")
  end

  test "blocks agents API when edge_agent feature is disabled" do
    with_license_features(["protected"])

    conn =
      conn(:get, "/api/agents")
      |> Router.call([])

    assert conn.status == 403
    assert %{"error" => "license_blocked"} = Jason.decode!(conn.resp_body)
  end

  test "blocks agent-backed push streams when edge_agent feature is disabled" do
    with_license_features(["protected"])

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => "agent-camera",
          "sourceType" => "push",
          "enabled" => false,
          "push" => %{
            "transport" => "rtmp",
            "publisherKind" => "agent",
            "streamName" => "agent-camera",
            "agentId" => "agt-test",
            "agentCameraId" => "cam1"
          }
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 403

    assert %{"error" => "license_feature_disabled", "feature" => "edge_agent"} =
             Jason.decode!(conn.resp_body)
  end

  defp with_license_features(features, limits \\ %{}) do
    fake_status = %{
      status: "valid",
      valid: true,
      license: %{features: features, limits: limits},
      lease: %{valid: false, status: "not_configured"},
      effective: %{valid: true, reason: nil}
    }

    :sys.replace_state(LicenseGuard, fn state ->
      %{state | status: fake_status, refresh_interval_ms: 0, timer: nil}
    end)
  end

  defp with_agent_auth_rate_limit(opts) do
    old_max = Application.get_env(:sesame_dvr, :agent_auth_rate_limit_max_failures)
    old_window = Application.get_env(:sesame_dvr, :agent_auth_rate_limit_window_ms)
    old_block = Application.get_env(:sesame_dvr, :agent_auth_rate_limit_block_ms)

    Application.put_env(:sesame_dvr, :agent_auth_rate_limit_max_failures, opts[:max_failures])
    Application.put_env(:sesame_dvr, :agent_auth_rate_limit_window_ms, opts[:window_ms])
    Application.put_env(:sesame_dvr, :agent_auth_rate_limit_block_ms, opts[:block_ms])
    AuthRateLimiter.reset()

    on_exit(fn ->
      restore_app_env(:agent_auth_rate_limit_max_failures, old_max)
      restore_app_env(:agent_auth_rate_limit_window_ms, old_window)
      restore_app_env(:agent_auth_rate_limit_block_ms, old_block)
    end)
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp put_json_content_type(conn) do
    put_req_header(conn, "content-type", "application/json")
  end

  defp create_enrolled_agent!(agent_id) do
    create_conn =
      conn(
        :post,
        "/api/agents",
        Jason.encode!(%{
          "id" => agent_id,
          "name" => agent_id,
          "password" => "enroll-secret",
          "capabilities" => ["rtmp_push", "onvif_events", "diagnostics", "camera_config"]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201

    enroll_conn =
      conn(
        :post,
        "/api/agents/enroll",
        Jason.encode!(%{
          "agentId" => agent_id,
          "password" => "enroll-secret"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert enroll_conn.status == 200
    %{"agentSecret" => secret} = Jason.decode!(enroll_conn.resp_body)
    secret
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
