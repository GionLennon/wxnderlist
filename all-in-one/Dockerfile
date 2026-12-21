# Wxnderlist in one container: the server, its Postgres, and files in a folder, with everything
# it keeps in /data (docs/self-hosting.md, "In one container"). Build the server's image first:
#
#   docker build -t wxnderlist . && docker build -t wxnderlist-all-in-one all-in-one
ARG SERVER=wxnderlist
FROM ${SERVER}
# Numbers of our own for both users: they own what's in /data, and have to be the same in every version.
RUN groupadd --gid 5432 postgres && useradd --uid 5432 --gid postgres --home-dir /var/lib/postgresql --shell /bin/sh postgres \
    && apt-get update \
    && mkdir -p /etc/postgresql-common && echo "create_main_cluster = false" > /etc/postgresql-common/createcluster.conf \
    && apt-get install -y --no-install-recommends postgresql-17 \
    && rm -rf /var/lib/apt/lists/*
COPY start backup /app/
RUN chmod 755 /app/start /app/backup
ENV WX_DATA=/data
EXPOSE 4000
HEALTHCHECK --interval=10s --start-period=180s --retries=6 CMD curl -fs http://127.0.0.1:4000/_health || exit 1
ENTRYPOINT ["/app/start"]
