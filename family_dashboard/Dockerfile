FROM elixir:1.18.3-otp-27-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends build-essential ca-certificates git && rm -rf /var/lib/apt/lists/*
ENV MIX_ENV=prod
WORKDIR /app
RUN mix local.hex --force && mix local.rebar --force
COPY mix.exs mix.lock ./
COPY config/config.exs config/prod.exs config/
RUN mix deps.get --only prod && mix deps.compile
COPY lib lib
COPY priv priv
COPY config/runtime.exs config/
RUN mix compile --warnings-as-errors && mix release

FROM debian:bookworm-slim AS runtime
RUN apt-get update && apt-get install -y --no-install-recommends libstdc++6 libssl3 libncurses6 ca-certificates locales && rm -rf /var/lib/apt/lists/* \
    && sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen \
    && useradd --create-home --uid 10001 family
ENV LANG=en_US.UTF-8 MIX_ENV=prod
WORKDIR /app
COPY --from=build --chown=family:family /app/_build/prod/rel/family_dashboard ./
COPY --chown=family:family docker-entrypoint.sh ./
COPY --chown=family:family LICENSE NOTICE.md ./
USER family
EXPOSE 4000
ENTRYPOINT ["/app/docker-entrypoint.sh"]
