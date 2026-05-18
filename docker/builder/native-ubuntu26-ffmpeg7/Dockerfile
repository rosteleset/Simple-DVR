FROM ubuntu:26.04

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    CARGO_HOME=/usr/local/cargo \
    RUSTUP_HOME=/usr/local/rustup \
    PATH=/usr/local/cargo/bin:$PATH

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      git \
      make \
      gcc \
      g++ \
      libc6-dev \
      pkg-config \
      clang \
      libclang-dev \
      file \
      libavformat-dev \
      libavcodec-dev \
      libavutil-dev \
      libswscale-dev \
      libavfilter-dev \
      libavdevice-dev && \
    curl -fsSL https://sh.rustup.rs | \
      sh -s -- -y --profile minimal --default-toolchain 1.91.0 && \
    chmod -R a+w /usr/local/cargo /usr/local/rustup && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /work/src
