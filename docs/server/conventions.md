# Server conventions

How the Elixir code is written, with an example of each. Paths are relative to `server/`.

## Module layout and naming

- **Two namespaces.** `Wx.*` is everything without HTTP (contexts, schemas, sync core, the API router). `WxWeb.*` is Phoenix: endpoint, router, controllers, channels, LiveViews.
- **Contexts are plural, schemas singular.** `Wx.Tasks` writes `Wx.Task`; `Wx.Lists` writes `Wx.List`; `Wx.Memberships` writes `Wx.ListMembership`. Contexts own writes only: reads for sync live in `Wx.Sync.Reads`.
- **Schemas often live in their context's file.** `lib/wx/schema.ex` defines the core tree (`Wx.Root`, `Wx.User`, `Wx.List`, `Wx.ListMembership`, `Wx.Task`, folders). Leaf schemas sit above their context: `Wx.Note`, `Wx.Comment`, `Wx.Subtask`, `Wx.ItemLink`, `Wx.Attachment` at the top of `lib/wx/list_items.ex`; `Wx.Setting`, `Wx.Reminder`, `Wx.ReadMarker` at the top of `lib/wx/user_items.ex`.
- **Small private schemas are nested.** Tables that aren't synced get a nested schema with `@moduledoc false`: `Wx.History.Entry` (`lib/wx/history.ex`), `Wx.Security.Event` (`lib/wx/security.ex`), `Wx.SignIn.Request` (`lib/wx/sign_in.ex`), `Wx.McpUrls.McpUrl` (`lib/wx/mcp_urls.ex`).
- **Oban workers are nested too**: `Wx.Reminders.Job` (`lib/wx/reminders.ex`), `Wx.Notify.EmailJob` (`lib/wx/notify.ex`).
- **Sub-namespaces only where there's a family**: `Wx.Sync.*` (tree, reads, result, params), `Wx.Api.*` (router, json, broadcast), `Wx.Import.*`, `Wx.Storage.*` adapters.

## Aliases and imports

- **Aliases are grouped and at the top**, one `alias Wx.{…}` line for the app's modules and one per sub-namespace:

  ```elixir
  # lib/wx/tasks.ex
  import Ecto.Query
  alias Wx.{FractionalIndex, Lists, Repo, Task, User}
  alias Wx.Sync.{Params, Result, Tree}
  alias Wx.Sync.Tree.Access
  ```

  Less central modules often skip aliases and write the full name.
- **`Wx.List` is never aliased**, because `List` would shadow Elixir's `List`. Code writes `Wx.List` in full (`lib/wx/lists.ex`, `lib/wx/sync/reads.ex`). `Wx.Task` *is* aliased as `Task` in `tasks.ex`, `list_items.ex`, `sync/tree.ex`, `sync/reads.ex`, `api/broadcast.ex`, `history.ex` and `api/json.ex`, which shadows Elixir's `Task` in those files.
- **`import Ecto.Query` at module level** in every context that queries (`lib/wx/tasks.ex`). LiveView imports only `from/2` (`lib/wx_web/live/app_live.ex`).

## Schemas and changesets

- **Synced schemas `use Wx.Schema` and call `synced_fields()`** (`lib/wx/schema.ex`): client-generated `:binary_id` primary key (`autogenerate: false`), `revision` (default 1), `deleted_at`, and `created_at`/`updated_at` as `utc_datetime_usec`.

  ```elixir
  # lib/wx/schema.ex
  defmodule Wx.List do
    use Wx.Schema
    import Wx.Schema, only: [synced_fields: 0]

    schema "lists" do
      field :title, :string
      ...
      field :shared_folder_id, :binary_id
      synced_fields()
    end
  ```

- **No Ecto associations anywhere.** Foreign keys are plain `field :list_id, :binary_id`; there is no `belongs_to`, `has_many` or `preload` in `lib/`. Queries join explicitly (`lib/wx/sync/reads.ex`).
- **Ids, owners and parents are set on the struct, never cast.** The client's id and the server's `created_by_id` go into the struct before `changeset/2` (`lib/wx/tasks.ex`, `lib/wx/list_items.ex`), so a client can't send someone else's id as owner.
- **`changeset/2` for updates, `create_changeset/2` when a create allows different fields** (`lib/wx/list_items.ex`, `lib/wx/user_items.ex`). Core schemas have only `changeset/2`.
- **Editable fields are an explicit list** (`@editable` in `lib/wx/schema.ex`); the context also `Map.take`s the params to those keys before casting (`lib/wx/tasks.ex`, `lib/wx/lists.ex`).
- **Shared validations** live in `Wx.Schema.Validations` (`lib/wx/schema.ex`): `validate_position/2` (a valid fractional-index key) and `drop_nulls/2` (a `null` for a never-null column means "unchanged", for older clients).
- **Server-derived fields are set after the changeset**, in the context: who completed and when, who assigned and when (`derive/3` in `lib/wx/tasks.ex`), `edited_at` on a comment (`lib/wx/list_items.ex`).
- **Database constraints back the important rules**: role/status check constraints, partial unique indexes on live rows (`WHERE deleted_at IS NULL`), "only to-dos complete", and the two triggers that keep a list from being in a shared folder and directly shared at once (see [data.md](data.md)). Changesets name the matching `unique_constraint` (`lib/wx/schema.ex`).

## Errors

Contexts and the router return different shapes:

| Layer | Success | Failure |
|---|---|---|
| Write contexts | `{:ok, %Wx.Sync.Result{}}` (from `Result.transact/1`) | `{:error, reason}` where reason is `:not_found`, `:forbidden`, `:id_taken`, `:already_member`, `{:conflict, current_row}` or `{:invalid, changeset_or_message}` |
| `Wx.Api.Router.call/4` | `{:ok, body}` | `{:error, status, body}` |
| `WxWeb.UserChannel` reply | `{:ok, body}` | `{:error, %{status: status, body: body}}` (`lib/wx_web/channels/user_channel.ex`) |
| `Wx.Web.api/4` (LiveView) | `{:ok, body}` | `{:error, human_message}` (`lib/wx/web.ex`) |

The mapping from reason to status is in one place, `error/1` in `lib/wx/api/router.ex`: `:not_found` 404, `:forbidden` 403, `:id_taken` and `:already_member` and `:invalid` 422, `{:conflict, row}` 409 with `%{error: "conflict", current: row}`. Bad casts and argument errors anywhere below become a 422 (`router.ex`).

- **Not a member looks like not found.** `Wx.Lists.authorize/2` returns `:forbidden` only to someone who can read the list, `:not_found` otherwise (`lib/wx/lists.ex`), so ids of lists you can't see don't leak.
- **`with` chains carry the errors.** Guards that aren't `{:ok, _}` use the `cond || {:error, …}` idiom: `true <- Wx.UUIDv7.valid?(list_id) || {:error, {:invalid, "list_id is required"}}` (`lib/wx/tasks.ex`).
- **Validation errors pass the changeset up** as `{:invalid, changeset}` through private `insert_row/1` / `update_row/1` wrappers (`lib/wx/tasks.ex`), and the router turns it into `%{error: "invalid", fields: …}`.

## Transactions, locks and revisions

Every write to the sync tree has the same shape. `Wx.Tasks.update/3` is the reference:

```elixir
# lib/wx/tasks.ex (abridged)
def update(%User{} = user, id, params) do
  with {:ok, base} <- Params.revision(params) do          # 1. parse outside the transaction
    Result.transact(fn ->                                  # 2. one transaction
      with {:ok, task} <- locked_live_task(id),            # 3. lock in the global order
           children = if(moving?, do: Wx.ListItems.lock_children(id), else: []),
           lists = Tree.lock_lists(list_ids),
           access = Tree.lock_access(lists),
           :ok <- authorize_in(access, user, task.list_id),  # 4. permission
           :ok <- Params.check_revision(task, base),         # 5. stale? -> {:conflict, task}
           {:ok, updated} <- update_row(changeset) do        # 6. write
        users = Tree.bump_lists(list_ids, access, %{tasks: [id], rows: moved})  # 7. bump once
        %Result{value: task, changes: [task | moved_rows] ++ next_rows, users: users}
      end
    end)
  end
end
```

- **`Wx.Sync.Result.transact/1`** (`lib/wx/sync/result.ex`) wraps the function in `Repo.transaction`, rolls back on `{:error, reason}`, records history snapshots of `changes` inside the same transaction, and retries up to 3 times on `deadlock_detected` or `serialization_failure`.
- **The lock order** is written down in `lib/wx/sync/tree.ex`: tasks, a to-do's children (notes, comments, subtasks…), lists, private_folders, shared_folders, list_memberships, folder_memberships, users, roots, each level sorted by id. Every lock is `FOR NO KEY UPDATE` (`tree.ex`), so foreign-key checks (`FOR KEY SHARE`) on the same rows don't wait.
- **Inserts lock what their foreign keys reference first**, so the implicit share locks follow the same order: `FOR SHARE` on the to-do before inserting a note (it waits for a move of the to-do, and a move waits for it) (`lib/wx/list_items.ex`), on the list before inserting a list preference (`lib/wx/preferences.ex`).
- **Bumps go through `Tree.bump/1` or `Tree.bump_lists/3`** with the touched rows; the helpers lock users then roots, then run one `UPDATE … SET revision = revision + 1` per table (`tree.ex`). New rows start at 1 and aren't bumped. The return value is the list of users whose roots moved, which becomes `Result.users` and decides who gets the broadcast.
- **Creates are idempotent by id.** Each create first does `Repo.get(schema, id)`: missing → insert; present and created by the same user → return it unchanged with `users: []` (no bump, no broadcast); present and someone else's → `:id_taken` (`lib/wx/tasks.ex`).
- **Deletes are soft**: `update_all(set: [deleted_at: now])`, then bump (`lib/wx/tasks.ex`). Restores clear `deleted_at` and bump (`tasks.ex`).
- **Re-read after writing.** Contexts `Repo.get!` the row after the bump so the reply carries the bumped revision (`lib/wx/tasks.ex`).
- **Server-side writers send the current revision** (`Wx.Web.update/5`, `lib/wx/web.ex`) so they don't conflict with themselves.
- **Side effects that aren't data happen after commit**, in the router: `Broadcast.changes/1` and `Wx.Notify.after_write/2` (`lib/wx/api/router.ex`). Reminder jobs are the exception: they're inserted in the write's transaction (`lib/wx/user_items.ex`).
- **The acting user rides in the process dictionary.** `Router.call/4` does `Process.put(:wx_actor, user)` (`router.ex`), and `Result.transact/1` reads it for history (`result.ex`).

## The router

- **Pattern-matched `route/4` clauses** on `(method, path segments, params, user)`, specific before general (`lib/wx/api/router.ex`): `GET /tasks` with `list_id` comes before `GET /tasks` with `ids`.
- **Families are generated** with `for` + `unquote` at compile time: the five list-item types (`router.ex`) and the three user-item types (`router.ex`).
- **Response shapes are fixed**: `%{object: …}`, `%{objects: […]}`, `%{revisions: [%{id, revision}]}`, and for writes `%{object: …, changes: […]}` (`router.ex`). Every body goes through `Json.mask_personal/2` for the caller (`router.ex`).

## Tests

- **Case templates**: `Wx.DataCase` (sandbox, `test/support/data_case.ex`), `WxWeb.ConnCase`, `WxWeb.ChannelCase`. Most test files are `async: true`; the concurrency test and the web state oracle are not.
- **`Wx.SyncHelpers`** (`test/support/sync_helpers.ex`) builds the world through the real contexts (`user!/1`, `list!/2`, `task!/4`, `share!/4`, `inbox!/1`, `membership!/2`, `root!/1`), never by inserting rows directly.
- **`assert_bumped/3`** (`sync_helpers.ex`) is how bump rules are tested: it watches a set of rows and asserts exactly the expected ones went up by one and the rest didn't move.

  ```elixir
  # test/wx/sync/tree_test.exs
  test "editing a task bumps the task, its list, every member's membership, user and root", c do
    expected = [c.task, c.shared, c.ann_shared_m, c.bob_shared_m, c.ann, c.bob, c.ann_root, c.bob_root]
    assert_bumped(c.watched, expected, fn ->
      {:ok, _} = Tasks.update(c.bob, c.task.id, %{"revision" => c.task.revision, "title" => "Almond milk"})
    end)
  end
  ```

- **Exhaustive matrices are generated** with `for` at compile time: every role × action in `test/wx/permissions_test.exs`.
- **Fixtures shared with Swift** live in `fixtures/` at the repository root and are read with `Path.expand("../../../fixtures/…", __DIR__)`: `test/wx/fractional_index_test.exs`, and the quick add, mixed add, mentions, command bar, themes, link preview, note bodies and importer tests. `Wx.Setting` reads `fixtures/settings.json` at compile time as its list of allowed keys (`lib/wx/user_items.ex`, with `@external_resource`).
- **Real sockets**: `test/support/ws_client.ex` speaks Phoenix's V2 JSON frames over Mint, the same frames WxCore sends; `test/wx_web/socket_test.exs` uses it.
- **Concurrency**: `test/wx/sync/concurrency_test.exs` runs overlapping writes outside the sandbox to check the lock order doesn't deadlock.
- **UI state**: `WxWeb.StateOracle` (`test/support/state_oracle.ex`) and `test/wx_web/state_oracle_test.exs`; see [ui-state.md](../ui-state.md).
- **Test names are sentences** describing behaviour ("a stale write returns the current row and bumps nothing", `tree_test.exs`).

## Comments and docs

- **Every non-schema module has a `@moduledoc`** in plain prose that says what it owns and the rule it follows, often citing `architecture.md` (`lib/wx/folders.ex`). Schemas in `schema.ex` mostly have none; leaf schemas have one line (`lib/wx/list_items.ex`).
- **`@doc` on public functions**, one sentence. Cross-module helpers that aren't API are `@doc false` (`lib/wx/lists.ex`).
- **Comments say why**, especially about locks (`lib/wx/preferences.ex`, `priv/repo/migrations/20261127050000_drop_user_foreign_keys.exs`).
- **Section rules** split long modules: `# ── Reads ───…` (`lib/wx/list_items.ex`, also in `folders.ex`, `web.ex`, `history.ex`, `app_live.ex`).
- **Few typespecs**, and many lines are longer than the formatter's width: the code isn't run through `mix format`.

## Worth knowing

- **Some modules are in files with other names**: `Wx.Repeat` in `reminders.ex`, `Wx.Files` in `storage.ex`, `Wx.Mailer` in `sign_in.ex`. File attachments are `Wx.Attachment` in code, the table `files`, and the type `"file"` on the wire.
- **LiveView writes three ways** (`Web.api/4`, `Web.update/5`, `Router.call/4`). All three go through the router, so permissions and live updates are the same.
- **History reads the acting user from the process.** A write that doesn't start at `Router.call/4` has to set `:wx_actor` itself, as account deletion does, or history records no one.
