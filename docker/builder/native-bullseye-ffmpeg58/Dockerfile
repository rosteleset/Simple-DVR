FROM rust:1.91-bullseye

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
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
    rm -rf /var/lib/apt/lists/*

WORKDIR /work/src
