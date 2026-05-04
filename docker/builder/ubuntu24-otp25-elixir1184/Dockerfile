FROM ubuntu:24.04

ARG ERLANG_PKG_VERSION="1:25.3.2.8+dfsg-1ubuntu4.6"
ARG ELIXIR_VERSION="1.18.4"

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    MIX_HOME=/root/.mix \
    HEX_HOME=/root/.hex

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      unzip \
      git \
      make \
      gcc \
      libc6-dev \
      tar \
      file \
      binutils \
      jq \
      erlang-base="${ERLANG_PKG_VERSION}" \
      erlang-dev="${ERLANG_PKG_VERSION}" \
      erlang-asn1="${ERLANG_PKG_VERSION}" \
      erlang-crypto="${ERLANG_PKG_VERSION}" \
      erlang-inets="${ERLANG_PKG_VERSION}" \
      erlang-parsetools="${ERLANG_PKG_VERSION}" \
      erlang-public-key="${ERLANG_PKG_VERSION}" \
      erlang-runtime-tools="${ERLANG_PKG_VERSION}" \
      erlang-ssl="${ERLANG_PKG_VERSION}" \
      erlang-syntax-tools="${ERLANG_PKG_VERSION}" \
      erlang-tools="${ERLANG_PKG_VERSION}" && \
    rm -rf /var/lib/apt/lists/*

RUN curl -fsSL \
      "https://github.com/elixir-lang/elixir/releases/download/v${ELIXIR_VERSION}/elixir-otp-25.zip" \
      -o /tmp/elixir.zip && \
    mkdir -p /opt/elixir && \
    unzip -q /tmp/elixir.zip -d /opt/elixir && \
    rm -f /tmp/elixir.zip

ENV PATH=/opt/elixir/bin:$PATH

RUN mix local.hex --force && mix local.rebar --force

WORKDIR /work/src
