# Diagnostic reports

When something's wrong, a person can send a report about their copy of the app to whoever runs the server: **Help ▸ Send Diagnostic Report…** on the Mac, **Settings ▸ Share Diagnostic Report** on the iPhone. The web has none.

## What they see

1. The report itself, as plain text (monospaced, scrollable, selectable), with the line "This helps us find problems. It has no titles, notes or other people's names. It's sent with your name and email so we can write back." (the email adds the sender's name, email and account id) and **Send** and **Cancel**. The text is made once, when it opens, and sent exactly as shown.
2. After Send: "Sent. If you write to <address>, mention D-7KQ3." The address is the server's own (`support_email` in its answer), never one built into the apps. The code is the report's subject line in the support inbox.
3. If it couldn't go (offline, rate limited, a server without a support address): why, in `UserFacingError`'s words, with the report still there and **Copy Report**, and where to send it: the address the server's answer gave, or "Copy the report and send it to whoever runs your server." without one. The words are in `fixtures/diagnostic_report.json` (`dialog`).

Signed out on the Mac, the report (app and device only) can be copied but not sent: sending needs an account.

## What's in it

WxCore's `DiagnosticReport.text(from: Facts)`, the same on both apps. `fixtures/diagnostic_report.json` has the exact text for fixed facts. An example:

```
Wxnderlist diagnostic report
Generated: 2026-12-14T09:30:00Z

App: Wxnderlist 1.4 (57)
Platform: macOS 26.2
Device: Mac16,8
Locale: en_US
Time zone: Europe/Berlin

Server: wxnderlist.app
Signed in: yes
Account: person, id 0193b7a2-0000-7000-8000-000000000001

Sync: offline
Connected: no
Last synced: 2026-12-14T09:12:04Z
Writes waiting to send: 3
Last sync error: network error -1009

Lists: 4
Folders: 1
To-dos: 12 open, 3 completed
Subtasks: 5
Comments: 2
Files: 1

Theme: Rosé Pine
Appearance: dark
Window: 1280x800
Screen: 1512x982

Recent problems (2, oldest first):
2026-12-14T09:20:11Z edit: the server answered 409 (conflict)
2026-12-14T09:25:40Z sync: network error -1009
```

- **App and device:** name, version, build, OS, the hardware model, locale, time zone.
- **Account:** the server's host (never its path or the token), signed in or not, the account's kind (person, agent or guest) and id. Never its email or name.
- **Sync:** the coordinator's status, whether the socket is connected, the last finished sync, how many writes wait to be sent (the `pending` table), and what the last failed sync ran into.
- **Counts** of what's in the store on this device.
- **Look:** the theme (a built-in name) and appearance, the window and screen sizes in points.
- **Recent problems:** the last 50 from `DiagnosticLog` (in memory; a relaunch starts over): failed syncs, failed edits (`perform` on both apps), a failed send. Each is where, when and what.

## What's never in it

Titles, notes, pages, comments, people's names or emails, list, folder or file names, tokens. Nothing in `Facts` is a string read from the store, and a problem's words come from `DiagnosticLog.describe`, which says a status code, an error's kind or a type's name, never the error's own text (a server's message or a refusal's reason can quote a title). `DiagnosticReportTests` fills a store with the fixture's `seeded` words, gathers the facts and checks none of them appear; `check_diagnostic_report` (mac-check) and `diagnostic_report` (ios-check) do the same through the apps.

## Where it goes

`POST /diagnostics` with `{text}` (over the socket, or `POST /api/diagnostics` with the device token), `Wx.Diagnostics`:

- At most 32,000 bytes (`diagnostic_report_bytes`, docs/limits.md); 5 an hour per person, 30 per network (`diagnostic` in fixtures/rates.json).
- Emailed to `SUPPORT_EMAIL` through `Wx.Mailer.send(email, "diagnostic")`, subject "Diagnostic report D-XXXX", Reply-To the person (a guest's made-up address isn't one), with who sent it and when above the text.
- Answers `{code: "D-XXXX", support_email: "…"}` (a 502 when the email fails carries `support_email` too): 4 characters from an alphabet without look-alikes (no 0/O, 1/I/L, 2/Z, 5/S, 8/B).
- Nothing is stored. A server without `SUPPORT_EMAIL` answers 503 ("This server doesn't take diagnostic reports…") and logs only the code and the account id. Development sends to support@wxnderlist.local, kept in `/dev/mailbox` (the app checks read it from `/dev/mailbox/json`).
