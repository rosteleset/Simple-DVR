# H26x NIF

Optional Rust/Rustler helper for the hottest H264/H265 slice parsing paths.

The Elixir code works without the native library. `SimpleMediaServer.Native.H26x`
does not load `priv/native/h26x_nif.so` unless `SIMPLE_MEDIA_SERVER_H26X_NIF=1`
is set, and falls back to the existing Elixir parser if the library is absent or
cannot be loaded. The Membrane parser integration is opt-in because small NIF
calls can be as expensive as the Elixir fast-path.

The Membrane parser path only uses the NIF when both conditions are true:

- `priv/native/h26x_nif.so` is loadable by the current BEAM architecture.
- `SIMPLE_MEDIA_SERVER_H26X_NIF=1` is set.

Use `SIMPLE_MEDIA_SERVER_H26X_NIF_PATH=/absolute/path/to/h26x_nif.so` to test a
library outside `priv/native`.

Build the platform-local library with:

```sh
scripts/build-h26x-nif.sh
```

On Apple Silicon the script prefers `/opt/homebrew/bin/cargo` and
`/opt/homebrew/bin/rustc`, because an x86_64 Rust toolchain cannot be loaded by
the arm64 BEAM. On Linux the regular `cargo` from `PATH` is used.

The current NIF exports both small prefix helpers and larger slice-header
helpers. Keep production rollout behind a runtime A/B check on real streams.
