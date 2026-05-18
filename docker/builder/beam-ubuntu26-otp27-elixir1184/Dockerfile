FROM hexpm/elixir:1.18.4-erlang-27.3.4.6-ubuntu-resolute-20260421

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    MIX_HOME=/root/.mix \
    HEX_HOME=/root/.hex \
    ERL_AFLAGS="+S 1:1 +sbwt none +sbwtdcpu none +sbwtdio none"

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      file \
      binutils \
      git \
      make \
      gcc \
      libc6-dev \
      tar \
      gzip && \
    rm -rf /var/lib/apt/lists/*

RUN mix local.hex --force && mix local.rebar --force

WORKDIR /work/src
