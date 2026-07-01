#!/usr/bin/env python3

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
INSTALLER = ROOT / "scripts" / "install-protected-artifact.sh"
UPDATER = ROOT / "scripts" / "sesame-dvr-update.sh"


class SupportToolsSelfUpdateTest(unittest.TestCase):
    def test_installer_refreshes_support_tools_during_real_install(self):
        script = INSTALLER.read_text(encoding="utf-8")

        self.assertIn('UPDATER_PATH="/usr/local/sbin/sesame-dvr-update"', script)
        self.assertIn(
            'STORAGE_GARBAGE_CLEANER_PATH="/usr/local/sbin/sesame-dvr-clean-storage-garbage"',
            script,
        )
        self.assertIn("install_support_tools()", script)
        self.assertIn(
            'install_support_tool_from_url "sesame-dvr-update" "$UPDATER_URL" "$UPDATER_PATH"',
            script,
        )
        self.assertIn(
            'install_support_tool_from_url \\\n'
            '    "sesame-dvr-clean-storage-garbage" \\\n'
            '    "$STORAGE_GARBAGE_CLEANER_URL" \\\n'
            '    "$STORAGE_GARBAGE_CLEANER_PATH"',
            script,
        )
        self.assertIn('bash -n "$downloaded"', script)
        self.assertIn("--no-install-support-tools", script)
        self.assertIn(
            "$SERVICE_USER ALL=(root) NOPASSWD: $systemctl --no-block start $UPDATE_SERVICE.service",
            script,
        )
        self.assertIn(
            "$SERVICE_USER ALL=(root) NOPASSWD: $systemctl --no-block start $ROLLBACK_SERVICE.service",
            script,
        )
        self.assertIn("write_rollback_unit_file()", script)
        self.assertIn("Environment=SESAME_DVR_UPDATE_ACTION=rollback", script)

        install_release = script.index("install_release_files")
        install_support = script.index("install_support_tools", install_release)
        restart = script.index('write_update_stage "restarting"', install_support)
        self.assertLess(install_release, install_support)
        self.assertLess(install_support, restart)

    def test_installer_prunes_old_releases_after_successful_smoke(self):
        script = INSTALLER.read_text(encoding="utf-8")

        self.assertIn('RELEASES_KEEP="${SESAME_DVR_RELEASES_KEEP:-5}"', script)
        self.assertIn("--keep-releases <count>", script)
        self.assertIn("cleanup_old_release_dirs()", script)
        self.assertIn("Current and rollback releases", script)

        run_smoke = script.index("run_smoke", script.index("main() {"))
        persist_rollback = script.index("persist_rollback_state", run_smoke)
        cleanup_releases = script.index("cleanup_old_release_dirs", persist_rollback)
        success_log = script.index("installed Sesame DVR artifact successfully", cleanup_releases)
        self.assertLess(run_smoke, persist_rollback)
        self.assertLess(persist_rollback, cleanup_releases)
        self.assertLess(cleanup_releases, success_log)

    def test_updater_passes_support_tools_base_url_to_installer(self):
        script = UPDATER.read_text(encoding="utf-8")

        self.assertIn("SUPPORT_TOOLS_BASE_URL", script)
        self.assertIn("--support-tools-base-url", script)
        self.assertIn("--keep-releases", script)
        self.assertIn("--management-token TOKEN", script)
        self.assertIn("MANAGEMENT_TOKEN=", script)
        self.assertIn('INSTALLER_ARGS+=("$1" "$2")', script)
        self.assertIn("--rollback-previous", script)
        self.assertIn('support_tool_args+=(--support-tools-base-url "${INSTALLER_URL%/*}")', script)
        self.assertIn('"${support_tool_args[@]}"', script)

    def test_updater_skips_nginx_auto_refresh_when_server_name_is_ambiguous(self):
        script = UPDATER.read_text(encoding="utf-8")

        self.assertIn("nginx_other_enabled_configs()", script)
        self.assertIn('other_configs="$(nginx_other_enabled_configs', script)
        self.assertIn('[[ -z "$server_name" && -n "$other_configs" ]]', script)
        self.assertIn("skipping nginx auto-refresh", script)

        detect = script.index("maybe_append_detected_publish_service_args()")
        guard = script.index('[[ -z "$server_name" && -n "$other_configs" ]]', detect)
        append = script.index("INSTALLER_ARGS+=(--publish-service)", detect)
        self.assertLess(guard, append)

    def test_updater_no_publish_service_disables_installer_nginx_auto_refresh(self):
        updater = UPDATER.read_text(encoding="utf-8")
        installer = INSTALLER.read_text(encoding="utf-8")

        self.assertIn("--no-publish-service", updater)
        self.assertIn('PUBLISH_SERVICE_MODE="disabled"', updater)
        self.assertIn('INSTALLER_ARGS+=("$1")', updater)

        self.assertIn('PUBLISH_SERVICE_AUTO_DETECT=1', installer)
        self.assertIn('PUBLISH_SERVICE_AUTO_DETECT=0', installer)
        self.assertIn('[[ "$PUBLISH_SERVICE_AUTO_DETECT" == "1" ]] || return 0', installer)

        parse = updater.index("--no-publish-service)")
        mode = updater.index('PUBLISH_SERVICE_MODE="disabled"', parse)
        pass_through = updater.index('INSTALLER_ARGS+=("$1")', mode)
        self.assertLess(mode, pass_through)

        detect = installer.index("maybe_detect_existing_nginx_publication()")
        auto_guard = installer.index('[[ "$PUBLISH_SERVICE_AUTO_DETECT" == "1" ]] || return 0', detect)
        publish_guard = installer.index('[[ "$PUBLISH_SERVICE" == "0" ]] || return 0', detect)
        self.assertLess(auto_guard, publish_guard)

    def test_updater_drains_storage_pipeline_before_installer_restart(self):
        script = UPDATER.read_text(encoding="utf-8")

        self.assertIn('UPDATE_PRE_STOP_DRAIN="${SESAME_DVR_UPDATE_PRE_STOP_DRAIN:-1}"', script)
        self.assertIn('UPDATE_REQUEST_PATH="${SESAME_DVR_UPDATE_REQUEST_PATH:-}"', script)
        self.assertIn("apply_update_request_file()", script)
        self.assertIn('"skipPreStopDrain"', script)
        self.assertIn("pre-stop storage drain disabled for this run", script)
        self.assertIn("UPDATE_PRE_STOP_RUNTIME_STOP_CONCURRENCY", script)
        self.assertIn('"draining",', script)
        self.assertIn("suspend_runtime_reconciler()", script)
        self.assertIn("suspend_failover_backup_trigger()", script)
        self.assertIn("resume_failover_backup_trigger()", script)
        self.assertIn("SesameDvr.Failover.BackupTrigger", script)
        self.assertIn("failover backup trigger suspended before update restart", script)
        self.assertIn("stop_stream_runtimes_before_restart()", script)
        self.assertIn("suspend_retention_planner()", script)
        self.assertIn(":sys.suspend(pid, 5_000)", script)
        self.assertIn("flush_storage_pipeline_once()", script)
        self.assertIn("storage_pipeline_stats_line()", script)
        self.assertIn("SesameDvr.Ingest.ArchiveCommitQueue", script)
        self.assertIn("SesameDvr.Storage.ActualIndexState", script)
        self.assertIn("drain_materializers", script)
        self.assertIn("SesameDvr.Storage.PreviewActualIndex", script)
        self.assertNotIn("SesameDvr.Storage.CameraIndexMaterializer", script)
        self.assertIn("SesameDvr.Storage.VolumeIndexMaterializer", script)
        self.assertIn("SesameDvr.Camera.AsyncStopper", script)
        self.assertIn("SesameDvr.Camera.RuntimeState", script)
        self.assertIn("runtime_state.set(name, :stopped)", script)
        self.assertIn("runtime_active_sample", script)
        self.assertIn("actual_hidx_pending", script)
        self.assertIn("actual_cidx_pending", script)
        self.assertIn("pidx_pending", script)
        self.assertIn("async_stop_pending", script)
        self.assertIn("safe_stats = fn module, fun, args ->", script)
        self.assertIn("call_stage = fn module, fun, args ->", script)
        self.assertIn("retention_delete_queue_stats_line()", script)
        self.assertIn("legacy_missing_delete_queue", script)
        self.assertIn("Code.ensure_loaded?(delete_queue)", script)
        self.assertIn("function_exported?(delete_queue, :stats, 1)", script)
        self.assertIn("log_storage_pipeline_progress()", script)
        self.assertIn("requesting stream runtime stops before update restart", script)
        self.assertIn("stream runtime stop in progress before update restart", script)
        self.assertIn("stream runtime stop RPC completed before queue drain", script)
        self.assertNotIn("System.halt(0)", script)
        self.assertIn("running_pid = Map.get(state, :running_pid)", script)
        self.assertIn(
            'stream writes stopped and storage write/delete/materializer queues drained',
            script,
        )
        self.assertIn("resume_runtime_reconciler || true", script)
        self.assertIn("resume_failover_backup_trigger || true", script)
        self.assertIn("resume_retention_planner || true", script)

        main = script.index("main() {")
        request_anchor = script.index("request_anchor_if_needed", main)
        drain = script.index("drain_storage_pipeline_before_restart", request_anchor)
        installer = script.index("run_installer", drain)
        success = script.index('write_update_stage "success"', installer)
        drain_body = script.index("drain_storage_pipeline_before_restart()")
        suspend_runtime = script.index("suspend_runtime_reconciler", drain_body)
        suspend_failover = script.index("suspend_failover_backup_trigger", suspend_runtime)
        stop = script.index("stop_stream_runtimes_before_restart", suspend_failover)
        stop_body = script.index("stop_stream_runtimes_before_restart()")
        stop_fun = script.index("stop_fun =", stop_body)
        request_stop = script.index(
            'function_exported?(manager, :request_stop_runtime, 1)',
            stop_fun,
        )
        stop_runtime = script.index('function_exported?(manager, :stop_runtime, 1)', request_stop)
        progress_helper = script.index("log_storage_pipeline_progress()")
        stop_progress = script.index(
            'log_storage_pipeline_progress "stream runtime stop in progress before update restart"',
            stop_body,
        )
        flush = script.index('flush_result="$(flush_storage_pipeline_once "$flush_timeout_ms")')
        stats_line = script.index('stats_line="$(storage_pipeline_stats_line)"', flush)
        parse = script.index("IFS=$'\\t' read -r runtime_active", stats_line)

        self.assertLess(request_anchor, drain)
        self.assertLess(drain, installer)
        self.assertLess(installer, success)
        self.assertLess(suspend_runtime, suspend_failover)
        self.assertLess(suspend_failover, stop)
        self.assertLess(stop, flush)
        self.assertLess(stop_body, stop_progress)
        self.assertLess(request_stop, stop_runtime)
        self.assertLess(stop_progress, flush)
        self.assertLess(progress_helper, flush)
        self.assertLess(flush, stats_line)
        self.assertLess(stats_line, parse)

    def test_installer_disables_needrestart_auto_restart_for_dvr(self):
        installer = INSTALLER.read_text(encoding="utf-8")

        self.assertIn("install_needrestart_policy()", installer)
        self.assertIn("/etc/needrestart/conf.d", installer)
        self.assertIn("99-sesame-dvr-no-auto-restart.conf", installer)
        self.assertIn("$nrconf{override_rc}{qr(^sesame-dvr\\.service$)} = 0;", installer)
        self.assertIn("$nrconf{override_rc}{qr(^sesame-dvr$)} = 0;", installer)

        main = installer.index("main() {")
        units = installer.index("maybe_write_systemd_units", main)
        policy = installer.index("install_needrestart_policy", units)
        start = installer.index("start_services", policy)

        self.assertLess(units, policy)
        self.assertLess(policy, start)

    def test_installer_auto_refreshes_existing_managed_nginx_publication(self):
        script = INSTALLER.read_text(encoding="utf-8")

        self.assertIn("maybe_detect_existing_nginx_publication()", script)
        self.assertIn('site_path="/etc/nginx/sites-available/sesame-dvr.conf"', script)
        self.assertIn('enabled_path="/etc/nginx/sites-enabled/sesame-dvr.conf"', script)
        self.assertIn("nginx_site_is_sesame_managed \"$site_path\" || return 0", script)
        self.assertIn('PUBLISH_SERVICE=1', script)
        self.assertIn(
            'detected existing installer-managed nginx publication; installer will refresh it',
            script,
        )

        main = script.index("main() {")
        detect = script.index("maybe_detect_existing_nginx_publication", main)
        validate = script.index("validate_public_service_settings", main)
        configure = script.index("configure_nginx_public_service", main)
        self.assertLess(detect, validate)
        self.assertLess(validate, configure)

    def test_installer_skips_nginx_auto_refresh_when_server_name_is_ambiguous(self):
        script = INSTALLER.read_text(encoding="utf-8")

        self.assertIn('custom_configs="$(nginx_custom_enabled_configs "/etc/nginx/sites-enabled" || true)', script)
        self.assertIn('[[ -z "$server_name" && -n "$custom_configs" ]]', script)
        self.assertIn("skipping nginx auto-refresh", script)

        detect = script.index("maybe_detect_existing_nginx_publication()")
        guard = script.index('[[ -z "$server_name" && -n "$custom_configs" ]]', detect)
        enable = script.index("PUBLISH_SERVICE=1", detect)
        self.assertLess(guard, enable)

    def test_installer_repairs_runtime_tmp_ownership(self):
        script = INSTALLER.read_text(encoding="utf-8")

        self.assertIn("prepare_runtime_tmp_dirs()", script)
        self.assertIn('local archive_tmp_dir="$DVR_ROOT/tmp"', script)
        self.assertIn('install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$dir"', script)
        self.assertIn("/tmp|/var/tmp|/dev/shm", script)

        ensure_user = script.index("ensure_user_group")
        prepare_tmp = script.index("prepare_runtime_tmp_dirs", ensure_user)
        workspace_permissions = script.index("prepare_workspace_permissions", prepare_tmp)
        self.assertLess(ensure_user, prepare_tmp)
        self.assertLess(prepare_tmp, workspace_permissions)

    def test_installer_managed_nginx_maps_hls_mp4_aliases_to_fmp4_files(self):
        script = INSTALLER.read_text(encoding="utf-8")

        self.assertIn("\\\\.(mp4|m4s)$", script)
        self.assertIn("^/dvr/v/default/", script)
        self.assertIn("location /dvr/t/default/", script)
        self.assertIn("alias $DVR_ROOT/timelapse/;", script)
        self.assertIn("^/dvr/([^/]+/", script)
        self.assertIn("alias $segments_dir/\\$1.fmp4;", script)
        self.assertIn("error_page 418 = @sesame_dvr_rewrite_proxy;", script)
        self.assertIn('if (\\$arg_base_us != "") { return 418; }', script)
        self.assertIn('if (\\$arg_frag_seq != "") { return 418; }', script)
        self.assertIn("location @sesame_dvr_rewrite_proxy", script)

        default_alias = script.index("^/dvr/v/default/")
        default_static = script.index("location /dvr/v/default/", default_alias)
        rewrite_proxy = script.index("location @sesame_dvr_rewrite_proxy", default_static)
        timelapse_static = script.index("location /dvr/t/default/", default_static)
        timelapse_proxy = script.index("location /dvr/t/", timelapse_static + 1)
        legacy_alias = script.index("^/dvr/([^/]+/", timelapse_proxy)
        legacy_static = script.index("location /dvr/", legacy_alias)
        self.assertLess(default_alias, default_static)
        self.assertLess(default_static, rewrite_proxy)
        self.assertLess(rewrite_proxy, timelapse_static)
        self.assertLess(timelapse_static, timelapse_proxy)
        self.assertLess(legacy_alias, legacy_static)


if __name__ == "__main__":
    unittest.main()
