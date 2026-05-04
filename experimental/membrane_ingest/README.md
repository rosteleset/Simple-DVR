# Experimental Membrane ingest backend

This directory keeps the removed Membrane ingest producer, its vendored patches,
the H26x parser NIF prototype, and the related tests as reference material.

It is not part of the default Mix build, is not exposed by the admin UI/API
configuration, and is not used by the current Sesame DVR runtime. The supported
runtime ingest producers are only:

- `ffmpeg_nif`
- `ffmpeg` / `ffmpeg_cli`

Treat this code as experimental. Move it back into the main build only after a
separate design/review pass that defines the production contract, UI/API surface,
and deployment requirements.
