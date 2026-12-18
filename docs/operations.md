# Operations

For servers with several machines, and for ours on Fly.io. If you run one server with `bin/self-host`, [self-hosting.md](self-hosting.md) is all you need.

`fly.toml` (staging) and `fly.production.toml` are our own settings. To use Fly yourself, change the app names. The rest works anywhere the release runs.

## Deploying

`make deploy-staging` and `make deploy-production` deploy what's in this checkout. Each start updates the database first. `/_health` then answers with the commit (`OK 585ce43`). It ends in `-dirty` if something wasn't committed.

## How it's doing

| Look at | For |
|---|---|
| `/_health` | Is it up, and which commit |
| `/_alerts` | Is anything wrong (below) |
| `bin/production-status -a <app>` | Each machine's memory, connected apps, database waits and recent errors. `--setup` makes its token the first time. |
| `/metrics` on `METRICS_PORT` | Everything measured, for Prometheus (`Wx.Metrics` lists it). `ops/grafana` has a dashboard. |

Errors are kept in memory until a restart, with where they happened in the code, and never with anything people wrote (`Wx.Errors`).

### Alerts: `GET /_alerts`

Point an uptime monitor at it. It answers `200 ok`, or `503` with a line for each problem:

```
sign-in emails failing (3 errors, 0 sent in the last 15 minutes)
errors: 42 in the last 5 minutes
database waiting: p95 queue 400 ms
a machine is low on memory
a machine is overloaded
```

It speaks for every machine and needs no password, so it never names a person. The thresholds are in `Wx.Alerts`.

## Several machines

The machines have to find each other, so that a change saved on one reaches people connected to another.

- **On Fly** this works by itself (`server/rel/env.sh.eex`).
- **Elsewhere,** set `DNS_CLUSTER_QUERY` to a name that resolves to every machine. Give each machine its own `RELEASE_NODE` (`RELEASE_DISTRIBUTION=name`), and all of them the same `RELEASE_COOKIE`.
- **To check,** run `IO.inspect(Node.list())` on each one (below). It should list the others.

They share live changes, who's online, rate limit counts and background jobs. Two things are counted on each machine alone: link previews, and how many guest accounts a network can make in a day. With two machines, that's up to twice as many guests.

### More machines when it's busy

In `fly.production.toml`, one machine always runs, and Fly starts another when it's busy (10,000 connections) or down. Make the others once, with `fly scale count 3`. When one stops again, its apps reconnect to the others by themselves. With one running, a deploy cuts people off for about 8 seconds, and a machine that stops for about 5; the apps keep what's changed meanwhile and send it after. For none of that, set `min_machines_running = 2`.

Set `ALERT_USER_ID` to an account's id, and that person gets a push and an email when a machine starts or stops (`Wx.ClusterWatch`), with the server's name first.

## Database connections

Each machine keeps `POOL_SIZE` connections open. Count every machine that could be running: machines × `POOL_SIZE` has to stay under the database's limit, with a few left for a console and updates. With a limit of 97 and three machines, that's 28 each.

Too few connections shows up as database waits, the number to watch. A query that waits too long fails ([load-testing.md](load-testing.md)).

For a database reached over the internet, set `DATABASE_CA_CERT` to its certificate authority's file in `server/priv/certs`, so the connection is encrypted and checked.

## Running a command on it

```
fly machine exec <id> "/app/bin/wxnderlist rpc 'IO.inspect(Node.list())'" -a <app>
```
