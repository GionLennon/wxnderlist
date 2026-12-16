# Load testing

`converge load` (in `core/Sources/converge/Load.swift`) simulates people using the apps against a server, and measures how long they wait.

## What it does

Each simulated person is a fresh app: an in-memory store, a socket, a sync engine and the apps' own `SyncCoordinator`. So it syncs when the Mac and iPhone apps would.

In each step (1, 5, 10, 20, 50, 100 people by default):

1. Everyone opens the app, spread over 10 seconds (people don't all open it in the same second).
2. They all join one shared folder with 5 lists, through the real API. The owner invites √N people as admins, and they invite the rest, which keeps everyone under the invitation limit (50 an hour each).
3. For 2 minutes, each person acts every 20 seconds on average, at random times. They add to-dos (35%), complete or reopen them (20%), rename (15%), star (10%) and comment (20%). That's busier than most people.
4. Everyone syncs until nothing is pending. Then each store is compared with what the server says that person can see, the same check `converge` makes.
5. The owner deletes the folder.

## What it measures

- **first sync**: opening the app until its first sync is done (connect, walk, everything in the store).
- **acked**: a new to-do made until the server has it (it leaves the author's pending changes).
- **seen**: a new to-do made until it's in each other person's store, once for each person. This is what people notice: "I added it, when does she see it?"
- **late**: to-dos that hadn't reached everyone 30 seconds after they were made.
- **failed** and **limited**: every sync that failed (with its message and the phase it was in) or was told "too many" (429). **cut off**: syncs under way when the tool shut the apps down at the end; counted apart, they aren't failures.
- **converged**: every store equals the server's view after settling.
- The server, every 20 seconds (through `rpc` on each machine, one line per machine): memory, processes, run queue, scheduler use, Postgres connections, nodes in the cluster.

## What counts as passing

| | Must | Good |
|---|---|---|
| Converged after settling | every step | |
| Late to-dos (over 30 s) | none | |
| Failed syncs | none | |
| Limited (429) | none (these are people using it normally) | |
| seen, p95 | under 3 s | under 1 s |
| seen, max | under 10 s | under 3 s |
| acked, p95 | under 2 s | under 1 s |
| first sync, p95 | under 5 s | under 2 s |
| Server | no restarts; memory back to where it was after a step | scheduler under 70% |

Times include the network's round trip to the server, from wherever the test runs.

## Running it

On a dev server, people are made with dev sign-in:

```
make converge ARGS="load --server http://localhost:4000 --steps 1,5,10 --seconds 30"
```

A production build has no dev sign-in. Make accounts on the server with `rpc`; give them addresses ending in `.invalid`, so no email is ever sent to them. Then pass the file with `--accounts` (lines of `email user_id token`; keep it to yourself, the tokens sign in):

```
bin/wxnderlist rpc 'Enum.each(1..100, fn i -> email = "load-#{i}@loadtest.example.invalid"; {:ok, u, t} = Wx.Accounts.dev_sign_in(email, "Load #{i}"); IO.puts("#{email} #{u.id} #{t}") end)' > accounts.txt
core/.build/release/converge load --server https://your-server.example --accounts accounts.txt --report results.jsonl
```

One computer with 8 vCPU and 16 GB makes about 6,500–9,000 people, since each is a whole app at about 1.5 MB. On Linux, raise the open-file limit first (`ulimit -n`, often 1,024): every person holds a socket. Its settings (`converge load --help` lists them all):

- `--idle` is the share of people who never act.
- `--pace` is the seconds between each active person's actions.
- `--settle-spread` spreads the sync after activity over 0–10 s, the way a deploy's reconnects are spread.

Cleanup deletes 16 folders at a time. A run stopped early leaves its folders behind; delete them through `rpc` with `Wx.Folders.delete_shared`, a few at a time.

## What limits a server

Measured with a 2-CPU, 4 GB server machine and a 2-vCPU Postgres:

- **One machine** holds about 20,000 connected people, and about 12,000 with half of them acting every minute, which is far busier than real use.
- **Database queries** run out first, since every machine shares the database. `write_queries_test` caps how many each write makes.
- **The distance to the database** counts for every query: each round trip holds a pooled connection longer. Keep the database close to the server.
- **Memory per connection** is about 0.13 MB, most of it the TCP driver's buffer.
- **After a deploy** everyone syncs at once. `GET /root` is answered from memory (`Wx.RootRevisions`), and the apps reconnect at random times over a few seconds.
