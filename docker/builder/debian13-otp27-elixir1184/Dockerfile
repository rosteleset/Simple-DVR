FROM debian:13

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
      erlang-base \
      erlang-dev \
      erlang-asn1 \
      erlang-crypto \
      erlang-inets \
      erlang-parsetools \
      erlang-public-key \
      erlang-runtime-tools \
      erlang-ssl \
      erlang-syntax-tools \
      erlang-tools && \
    rm -rf /var/lib/apt/lists/*

RUN curl -fsSL \
      "https://github.com/elixir-lang/elixir/releases/download/v${ELIXIR_VERSION}/elixir-otp-27.zip" \
      -o /tmp/elixir.zip && \
    mkdir -p /opt/elixir && \
    unzip -q /tmp/elixir.zip -d /opt/elixir && \
    rm -f /tmp/elixir.zip

ENV PATH=/opt/elixir/bin:$PATH

RUN mix local.hex --force && mix local.rebar --force

WORKDIR /work/src
