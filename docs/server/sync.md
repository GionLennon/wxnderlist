# Sync, from the server's side

How a client reads (the walk), writes (lock, write, bump, reply or 409), hears about other people's changes (wet paint), and ends up identical to the server. The design is in [architecture.md](../architecture.md); this page follows the code. Server paths are relative to `server/`, client paths to `core/Sources/WxCore/`.

## One connection

Native clients keep one WebSocket (`/socket`, `WxWeb.UserSocket`) and join `user:<their id>` (`WxWeb.UserChannel`). Every request is a channel push:

```json
["1", "7", "user:019…", "request", {"method": "GET", "path": "/tasks/revisions", "params": {"list_id": "019…"}}]
```

`handle_in("request", …)` queues it and starts at most 32 at a time, each in its own task under `Wx.RequestSupervisor` (`lib/wx_web/channels/user_channel.ex`). A task calls `Wx.Api.Router.call/4` and replies to the push's ref, so replies come back in whatever order they finish. A crash in a request replies 500 and doesn't take the channel down (`user_channel.ex`).

The same channel process is subscribed to `user:<id>` on `Wx.PubSub`, so live updates arrive in `handle_info({:wx_change, …})` and go out as `"change"` events (`user_channel.ex`).

## The walk (reads)

The client walks down from its root and only descends where a revision changed (`SyncEngine.walk()`, `core/Sources/WxCore/SyncEngine.swift`). Every read on the server goes through `Wx.Sync.Reads` (`lib/wx/sync/reads.ex`), which returns only live rows the user may see, so "missing from a listing" means "deleted, or you lost access".

```mermaid
sequenceDiagram
  autonumber
  participant C as Client (WxCore SyncEngine)
  participant R as Wx.Api.Router
  participant Q as Wx.Sync.Reads / Wx.ListItems

  C->>R: GET /root {since: the revision it holds}
  R->>Q: Reads.root(user)
  Q-->>C: {object: root}
  alt unchanged
    Note over C: nothing changed for me. Done.
  else changed
    par
      C->>R: GET /user
    and memberships (full)
      C->>R: GET /list_memberships (mine, pending and accepted)
      C->>R: GET /folder_memberships (mine)
    end
    Note over C: diff memberships locally.<br/>A membership that's gone = access lost.
    par each changed folder membership
      C->>R: GET /shared_folders?ids=…
      C->>R: GET /lists?shared_folder_id=… (accepted folders only)
      C->>R: GET /folder_memberships?shared_folder_id=… (co-members)
    and each changed list membership
      C->>R: GET /lists?ids=…
    end
    par each list whose revision changed
      C->>R: GET /lists/:id/children (every kind's revisions, and co-members)
      Note over C,R: older servers: GET /tasks|notes|…|pages/revisions?list_id=… and /list_memberships?list_id=…
    end
    C->>R: GET /users?ids=… (co-members' profiles)
    C->>R: GET /private_folders, /list_preferences, /settings, /reminders, /read_markers (full; skipped when GET /root's personal matches the last walk's)
    C->>R: GET /tasks?ids=…, /notes?ids=…, … (only changed ids, in batches)
    Q-->>C: {objects: […]}
    Note over C: upsert by id, delete what's missing,<br/>then save each parent's revision bottom-up ("dry paint")
  end
```

What makes this safe on the server:

- **A listing is a snapshot of what you may see.** `tasks_query/1` joins the list and filters on an accepted list membership or an accepted folder membership (`reads.ex`). List children check `readable_list?/2` (`lib/wx/list_items.ex`) or filter by `readable_pairs/2` (`list_items.ex`).
- **Invited people read the whole list.** Every read in `reads.ex` counts pending memberships too, so the invitation downloads the list, and the apps hide it until it's accepted. Writes still need `status == "accepted"` (`Wx.Permissions`). So do emails and reminders (`member_pairs/2`). Changes in the list bump pending memberships as well (`Tree.lock_access`). See "Invitations download the list" in `docs/architecture.md`.
- **Children whose to-do is deleted disappear** from child listings (`live_query/2` joins a live task, `list_items.ex`).
- **Reads aren't in a transaction.** Each request reads at its own moment. That's fine because of the walk's order: a parent is always read before its children, and a parent's revision is saved only after its subtree is applied, so anything that changes mid-walk leaves the parent stale and the next walk redoes it.

## A write

Writes are entity writes with the base revision the client edited from. `Wx.Tasks.update/3` is the reference implementation; every context follows the same steps.

```mermaid
sequenceDiagram
  autonumber
  participant C as Client
  participant Ch as UserChannel task
  participant R as Wx.Api.Router
  participant T as Wx.Tasks.update/3
  participant DB as Postgres (one transaction)
  participant B as Wx.Api.Broadcast

  C->>Ch: push "request" PUT /tasks/:id {revision: 7, title: "Oat milk"}
  Ch->>R: call("PUT", "tasks/:id", params, user)
  Note over R: Process.put(:wx_actor, user)
  R->>T: update(user, id, params)
  T->>T: Params.revision(params) → base 7
  T->>DB: BEGIN (Result.transact)
  T->>DB: lock task FOR NO KEY UPDATE
  opt moving to another list
    T->>DB: lock its notes, comments, files, subtasks, links
  end
  T->>DB: lock lists (sorted), shared folder,<br/>list_memberships, folder_memberships (sorted)
  T->>T: authorize: :write_tasks in old and new list
  alt task.revision != 7
    T-->>DB: ROLLBACK
    T-->>R: {:error, {:conflict, current_task}}
    R-->>C: {:error, %{status: 409, body: %{error: "conflict", current: task}}}
  else revision matches
    T->>DB: UPDATE tasks … (changeset, derived fields)
    T->>DB: Tree.bump_lists: lock users, roots (sorted),<br/>revision + 1 on task, lists, folders, memberships, users, roots
    T->>DB: History.record(changes, actor)
    T->>DB: COMMIT
    T-->>R: {:ok, %Result{value, changes, users}}
    R->>B: Broadcast.changes(result) (after commit)
    R->>R: Wx.Notify.after_write(result, actor)
    R-->>C: {:ok, %{object: task (rev 8), changes: […]}}
  end
```

How it works in detail:

- **Lock order.** Tasks, lists, shared folders, list memberships, folder memberships, users, roots, each sorted by id (`lib/wx/sync/tree.ex`). Every lock is `FOR NO KEY UPDATE`, which serializes writers but doesn't block the `FOR KEY SHARE` locks that foreign-key checks take. Inserts lock the row they reference first (`FOR SHARE` on the to-do for a note, so it waits for a move of it; `list_items.ex`; the list for a preference, `lib/wx/preferences.ex`), so the implicit locks follow the same order.
- **Deadlock retry.** If Postgres still finds a deadlock (unique-index checks take locks too), the transaction wrote nothing, and `Result.transact/1` retries up to three times with a short random sleep (`lib/wx/sync/result.ex`).
- **Permission before revision.** A 409 carries the current row, so `authorize_in` runs before `check_revision` (`lib/wx/tasks.ex`), and someone who can't see the list gets 404, never the row.
- **Bump once.** `bump/1` dedupes every set and runs one `UPDATE … SET revision = revision + 1, updated_at = now` per table (`tree.ex`). `Result.users` is the list of users whose roots moved.
- **Creates.** `POST` with the client's UUIDv7. A retry with the same id by the same creator returns the existing row and bumps nothing (`tasks.ex`). A new row starts at revision 1.
- **Online-only commands** (`POST /lists/:id/move`, `POST /private_folders/:id/share`, invites) change several rows. Their reply's `changes` carries every changed row; clients apply them like live updates (see architecture.md, Online-only commands).

### The client's side of a 409

```mermaid
sequenceDiagram
  autonumber
  participant A as Phone A (offline edit, base 7)
  participant S as Server
  participant B as Laptop B

  B->>S: PUT /tasks/:id {revision: 7, title: "Almond milk"}
  S-->>B: 200 {object: rev 8}
  S-->>A: "change" (if online): wet paint, rev 8
  A->>S: PUT /tasks/:id {revision: 7, title: "Oat milk"}
  S-->>A: 409 {error: "conflict", current: rev 8 "Almond milk"}
  Note over A: Merge.threeWay(base rev 7, mine, theirs rev 8):<br/>per field, mine wins where I changed it
  A->>S: PUT /tasks/:id {revision: 8, title: "Oat milk"}
  S-->>A: 200 {object: rev 9}
  S-->>B: "change": rev 9 "Oat milk"
```

The merge is `Merge.threeWay` (`core/Sources/WxCore/Merge.swift`), called from `pushPending` on a 409 (`SyncEngine.swift`). The server never merges. For a page's body, the client merges the server's Automerge bytes into its document and resends. On the server, `Wx.Pages` does the same for the web and remote MCP.

LiveView doesn't keep a base: `Wx.Web.update/5` reads the row and sends its current revision (`lib/wx/web.ex`). That read is outside the write's transaction, so a write landing in between still gets a 409, which the page shows as "Someone changed that just now; try again." (`web.ex`).

## Live updates ("wet paint")

After commit, `Broadcast.changes/1` sends every changed row to every user whose root was bumped (`lib/wx/api/broadcast.ex`):

```mermaid
sequenceDiagram
  autonumber
  participant R as Wx.Api.Router
  participant B as Wx.Api.Broadcast
  participant PS as Wx.PubSub
  participant UC as UserChannel (each device)
  participant LV as AppLive (each browser tab)
  participant C as WxCore client

  R->>B: changes(%Result{changes, users})
  B->>B: readable_pairs(users, list_ids)
  loop each affected user
    B->>B: encode each row, or {type, id, gone: true}<br/>if they cannot read its list, then mask_personal
    B->>PS: broadcast on user topic {:wx_change, %{objects: […], revisions: […]}}
  end
  PS->>UC: {:wx_change, payload}
  UC->>C: push "change" {objects, revisions}
  alt a plain change, and every row it bumped is one behind here
    Note over C: store the fields and the new revisions. No walk.
  else something was missed, or a membership, folder or setting changed
    Note over C: applyLive: set fields, keep stored revisions,<br/>mark root, my membership and the lists wet (-1)
    C->>C: a walk soon after dries the wet paint
  end
  PS->>LV: {:wx_change, payload}
  Note over LV: queue_refresh: one reload after 80 ms,<br/>however many changes arrive (app_live.ex)
  LV->>LV: load/1 rereads everything it renders
```

- **Who hears it** is exactly `Result.users`: the users whose roots were bumped. A user who lost access is still in that set (their membership was bumped), so they get `gone` stand-ins for list children they can no longer read (`broadcast.ex`).
- **Live updates carry the bumped revisions** (`Broadcast.revisions_for/3`): those of the rows in that person's own tree. If the app holds each one exactly one behind, this is the only change since, so it stores them and skips the walk (`LiveRevisions`, `fixtures/live_revisions.json`). Otherwise `SyncEngine.applyLive` sets the fields but not the revision, `markWet` marks the path, and the next walk confirms or corrects it. See architecture.md, Realtime.
- **Changes outside the tree** (devices, secret URLs, agents, security events, invitees hearing about a rename) use `Broadcast.user_changed/1`: an empty `change` that apps ignore and pages reload on (`broadcast.ex`).
- **Reminders** use the same topic with `{:wx_reminder, …}` (`lib/wx/reminders.ex`).
- **Presence** (`list:<id>`) and **page co-editing** (`page:<id>`) are separate topics and never touch revisions.

## How a client converges

After syncing, a client holds exactly what the server says it may see. The convergence harness (`make converge`, `core/Sources/converge/`) checks this with randomized concurrent clients against a real server.

```mermaid
flowchart TD
  edit["Local edit<br/>(store, mark pending)"] --> push["pushPending: PUT with base revision"]
  push -->|200| leaf["store reply: only leaves advance<br/>(a parent's revision moves only in the walk)"]
  push -->|409 + current| merge["three-way merge, mine wins"] --> push
  push -->|404 / 403| restore["restore last server copy,<br/>mark its lists wet"]
  live["'change' from the server"] --> wet["apply fields, keep revision,<br/>mark path wet (-1)"]
  live -- "every row one behind" --> same
  leaf --> walk
  restore --> walk
  wet --> walk["walk from root"]
  walk --> dry["apply subtree, delete what's missing,<br/>save parent revisions bottom-up"]
  dry --> same(("same as server"))
```

It relies on this from the server:

1. **Every write bumps every path to every affected root, in the same transaction.** If a row changed, every root that can see it moved, so no walk can skip it. Tested row by row with `assert_bumped/3` (`test/wx/sync/tree_test.exs`).
2. **A stale write is refused, not merged.** `Params.check_revision/2` (`lib/wx/sync/params.ex`) and no bump on a 409 (`tree_test.exs`).
3. **Reads only show what you may see**, so a missing row means "remove it" (`test/wx/api/router_test.exs`, "losing access removes the list and its to-dos from every read").
4. **Writes don't get stuck on deadlocks**: the fixed lock order, no foreign keys to users, and the retry (`test/wx/sync/concurrency_test.exs`).
