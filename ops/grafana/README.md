# Grafana

`wx-at-a-glance.json`: a dashboard drawn from the metrics `Wx.Metrics` serves on port 9091 ([operations.md](../../docs/operations.md#how-its-doing)). It works in any Grafana with a Prometheus data source, Fly's included:

- **Health**: sockets connected, errors per minute, memory per machine; writes per minute and p95 write time; the database's p95 queue time with `DB_QUEUE_TARGET_MS` (1000 in fly.production.toml) as a red line; API requests per minute by status, and p95 request time.
- **Machines: why one starts or stops**: how many run, Fly's health checks (answered per minute, by status, and the slowest), connections and whether a machine was past its limit, load, Fly's proxy errors, machines out of memory.
- **People**: sign-in emails ok and error, every email by kind and result, accounts (people, agents, guests) and new accounts per day.
- **Sync, push and assistants**: 409 conflicts per minute by kind of row, pushes by result (ok, gone, error), MCP calls by tool.

Its variables: `datasource` (a Prometheus data source; Fly's is "Prometheus on Fly") and `app` (from the `app` label; Grafana starts on the first app it finds, so pick yours).

## Import it

Dashboards ▸ New ▸ Import, paste the JSON (or upload the file), pick the Prometheus data source, Import. To change it, edit it there, then Share ▸ Export ▸ Save to file, and put it back here.

A counter's series only exists once it has counted something since a machine started (no errors yet, no `wx_errors_count`): an empty panel can mean none.

## Alerts

The simplest alert needs no Grafana: point an uptime monitor at the server's `GET /_alerts` ([operations.md](../../docs/operations.md#alerts-get-_alerts)). It watches the same three things as the rules below: sign-in emails failing, errors, and the database waiting.

In a Grafana with alerting on (Fly's has it off), make these rules. Put your own app in `app="…"`.

Alerting ▸ Alert rules ▸ New alert rule, with the Prometheus data source, the query below as A, a threshold condition on it, the evaluation interval 1m, and "No data" set to OK (a counter with nothing counted has no series).

**Sign-in emails failing.** A broken mailer silently stops every new account.

```
# A: any sign-in email that failed in the last 10 minutes. Condition: A > 0, pending 0m.
sum(increase(wx_emails_count{app="your-app", kind="sign_in", result="error"}[10m]))
```

```
# B: sign-in emails tried in the last 2 hours and none of them went. Condition: A > 0, pending 0m.
(sum(increase(wx_emails_count{app="your-app", kind="sign_in"}[2h])) > 0)
  unless (sum(increase(wx_emails_count{app="your-app", kind="sign_in", result="ok"}[2h])) > 0)
```

**Errors or a waiting database, for 5 minutes.**

```
# A: errors per minute. Condition: A > 1, pending 5m.
sum(rate(wx_errors_count{app="your-app"}[5m])) * 60
```

```
# B: p95 wait for a database connection, in milliseconds. Condition: A > 250, pending 5m.
# Queries fail as 500s past DB_QUEUE_TARGET_MS (1000); a quarter of it is the warning.
histogram_quantile(0.95, sum by (le) (rate(wx_repo_query_queue_time_bucket{app="your-app"}[5m])))
```
