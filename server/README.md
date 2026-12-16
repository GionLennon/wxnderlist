# The server

The Phoenix app: the sync API, the web app and remote MCP. [docs/server/README.md](../docs/server/README.md) maps the code.

From the top of the repository, with Elixir and Postgres installed (`bin/setup-mac` installs both on a Mac):

```bash
make server         # http://localhost:4000
make test-server    # the Elixir tests
make reset-db       # drop, create, migrate and seed the development database
```

To run it for real, see [docs/self-hosting.md](../docs/self-hosting.md).
