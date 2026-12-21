---
name: self-host
description: Set up and look after a person's own Wxnderlist server with Docker, using bin/self-host. Use when someone wants to self-host Wxnderlist, or asks about their own server (is it working, HTTPS, sign-in links, backups, restoring, moving it, updating, email, push notifications).
---

# Self-hosting Wxnderlist

Everything goes through one script, `bin/self-host`, run from the repository's folder on the machine that will be the server. `bin/self-host help` lists its commands and options. The details, and what to do about each error, are in [reference.md](reference.md).

## Rules

- Never print `.env`, a backup's `env` file, or any password or key from them. Don't `cat` or `grep` them into your output. `bin/self-host status` shows what you need.
- Never write over `.env`. `bin/self-host setup` changes single settings and keeps the rest. To add a setting, append a line.
- Ask the person before you:
  - install software (Docker, Tailscale, cloudflared)
  - open the server to the internet (`bin/self-host https funnel` or `cloudflare`)
  - change the address of a server people already use (they have to sign in again)
  - remove someone, or make someone an admin
  - stop the server (`bin/self-host stop`), or start an old one again
  - delete Docker volumes, backups or `.env`
- `--yes` answers the script's own questions. Use it only after the person said yes to you. Without a terminal you need it for `https`, for `remove`, and for `setup` and `restore` when you want its suggestions.
- Never restore onto a machine that has Wxnderlist's data. `restore` refuses there. Never get around that by deleting volumes or `.env`: use another machine.
- Never run two servers with the same lists.
- After a restore, do the checks below with the person before anyone else uses the server. Tell them what's lost: everything that changed after that backup.
- The person signs in to Tailscale and Cloudflare themselves. Never ask for their password or a tunnel's token.
- A sign-in link signs in whoever uses it first. Give it only to the person it's for, or to the person you work for, to pass on privately. Opening the page doesn't use the link up. Pressing its button does.

## Ask first

1. Which machine will it run on? It needs 4 GB of memory (`free -h` shows about 3.8) and 10 GB of free disk. Ubuntu 24.04 and Macs are tested.
2. Who needs to reach the server, and from where?
   - Their own devices, and people who can join their Tailscale network: `tailscale`. Nothing is open to the internet. Every device needs Tailscale on.
   - People without Tailscale, from anywhere: `funnel`, which needs no domain.
   - The same, with their own domain on Cloudflare: `cloudflare`.
   - Only devices on the same home or office network: `off`, plain http with the machine's IP address. Tell them it isn't encrypted, so others on that network could read it, and the router should always give the machine the same address.
   - Plain http over Tailscale also works (`off`, with the machine's Tailscale IP address). Tailscale encrypts it.

   An assistant that connects by URL (Claude or ChatGPT on the web) needs `funnel` or `cloudflare`.
3. What's their email address? Setup makes them the server's admin, who can add other people.

## Set it up

1. Check for Docker with `docker version` and `docker compose version`. On Linux, "permission denied" is normal: Docker is there and needs `sudo`. Check with `sudo docker version`. The script uses `sudo` itself, so never run it with `sudo`. If it's missing, ask, then install it.
   - Ubuntu: `sudo apt update && sudo apt install -y git docker.io docker-compose-v2 docker-buildx`
   - It needs Docker Compose 2.20 or newer. The script says so when it's older, and changes nothing.
   - Mac: `brew install colima docker docker-compose`, then `colima start --cpu 4 --memory 4`
2. Run setup. The first build takes about 10 minutes, so run it in the background or with a long time limit.

   ```bash
   bin/self-host setup --https tailscale --yes --email ann@example.com
   bin/self-host setup --https off --address 192.168.1.20 --email ann@example.com   # hostname -I shows the address
   ```

   For Tailscale and Cloudflare, read [HTTPS](reference.md#https) first. Without a terminal, setup stops and names the option that's missing. `--yes` takes its suggestions, such as the machine's first IP address. On a rented server that can be a private address, so give `--address` yourself.
3. Give the person the sign-in link it prints near the end, before the status. Without a terminal, the build's output goes in `self-host.log`. Each link can be used once and expires after two days.
4. Show them the address and the lines about the apps from the end of the output. `bin/self-host status` prints them again.

Setup takes the person's name from their address. They can change it in Settings. `setup` is safe to run again. It keeps the passwords and the data.

## Is it working?

`bin/self-host status` exits with 0 only when the server and storage answer at the address people use. Otherwise its first line says what's wrong, and the last lines say what to try. [reference.md](reference.md) has more for each message. "Email not set up" and "Push not set up" are normal.

## Everything else

| To | Run |
|---|---|
| add someone, and make their sign-in link | `bin/self-host add ann@example.com --name "Ann"` |
| make a new link for someone | `bin/self-host sign-in-link ann@example.com` |
| see who's on the server | `bin/self-host people` |
| reach it over https | `bin/self-host https tailscale`, `https funnel` or `https cloudflare` |
| go back to http | `bin/self-host https off` |
| back up (the server keeps running) | `bin/self-host backup` |
| back up now and every night | `bin/self-host backup --nightly` |
| restore on a machine without Wxnderlist | `bin/self-host restore <backup>` |
| stop the server before moving it | `bin/self-host stop` |
| save everything for a server in one container | `bin/self-host export <new folder>` |
| start it again | `bin/self-host start` |
| update | `bin/self-host update` |
| test email | `bin/self-host test-email ann@example.com` |
| test push notifications | `bin/self-host test-push ann@example.com` |

After setup, offer nightly backups. Then tell the person that a backup on the same machine is gone when the machine is, and offer to set up the copy to another one ([Backups](reference.md#backups)).

Read the section in [reference.md](reference.md) before https, managing people, backups, restoring, moving, email or push.
