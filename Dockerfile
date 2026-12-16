# The Wxnderlist server as a container: a Phoenix release with its assets and
# the Automerge NIF. Build from the repository root (the server compiles the
# shared fixtures in): `docker build -t wxnderlist .`
# Run it with Postgres and S3-compatible storage: see compose.yaml and
# docs/self-hosting.md.

FROM elixir:1.19 AS build

# Rust for the Automerge NIF; Node for the JavaScript dependencies (Automerge in the browser).
RUN apt-get update && apt-get install -y --no-install-recommends build-essential curl git nodejs npm ca-certificates \
    && rm -rf /var/lib/apt/lists/*
# rustup-init at a pinned version, checked against its sha256 before it runs, and a pinned
# toolchain. To update: the version in static.rust-lang.org/rustup/release-stable.toml, and each
# .../rustup/archive/<version>/<target>/rustup-init.sha256.
ARG RUSTUP_VERSION=1.29.3
ARG RUST_TOOLCHAIN=1.100.1
RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
      amd64) target=x86_64-unknown-linux-gnu; sum=b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55 ;; \
      arm64) target=aarch64-unknown-linux-gnu; sum=9f608c142e0e38a78957d0661ba1dfaf0b6fb37184cfaa4b9a0aa57af6184282 ;; \
      *) echo "no pinned rustup-init for $(dpkg --print-architecture)" >&2; exit 1 ;; \
    esac; \
    curl -sSfo /tmp/rustup-init "https://static.rust-lang.org/rustup/archive/${RUSTUP_VERSION}/${target}/rustup-init"; \
    echo "${sum}  /tmp/rustup-init" | sha256sum -c -; \
    chmod +x /tmp/rustup-init; \
    /tmp/rustup-init -y --profile minimal --default-toolchain "${RUST_TOOLCHAIN}"; \
    rm /tmp/rustup-init
ENV PATH="/root/.cargo/bin:${PATH}" MIX_ENV=prod

WORKDIR /src
COPY fixtures fixtures
WORKDIR /src/server
RUN mix local.hex --force && mix local.rebar --force
COPY server/mix.exs server/mix.lock ./
RUN mix deps.get --only prod && mix deps.compile
# Exactly the lock file's versions (npm ci fails without one, or if it disagrees with package.json).
COPY server/assets/package.json server/assets/package-lock.json assets/
RUN cd assets && npm ci --omit=dev
COPY server .
# Compile first: it generates the colocated hooks the JavaScript imports.
RUN mix compile && mix tailwind.install --if-missing && mix assets.deploy && mix release --overwrite

# The runtime is the same base (Erlang and system libraries match the build).
FROM elixir:1.19
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates postgresql-client \
    && rm -rf /var/lib/apt/lists/* && useradd --create-home --uid 1000 wx
WORKDIR /app
COPY --from=build --chown=wx /src/server/_build/prod/rel/wxnderlist ./
# chmod as its own step, not COPY --chmod: that needs BuildKit, and docker-compose with
# Homebrew's docker (Colima on a Mac) builds without it.
COPY bin/container-entrypoint /app/entrypoint
COPY bin/container-sign-in-link /app/sign-in-link
COPY bin/container-people /app/people
RUN chmod 755 /app/entrypoint /app/sign-in-link /app/people
# No USER: the entrypoint raises the open-files limit as root, then runs as wx.
# The commit this was built from, shown by /_health and Settings (make deploy-staging passes it).
ARG GIT_SHA
ENV WX_GIT_SHA=${GIT_SHA}
ENV PHX_SERVER=true PORT=4000
EXPOSE 4000
ENTRYPOINT ["/app/entrypoint"]
