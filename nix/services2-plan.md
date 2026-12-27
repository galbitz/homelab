# services2 on NixOS: conversion plan

Replace services2 (Debian, 192.168.1.19, VIP 192.168.1.18, `ansible/services2.yml`) with a new
NixOS VM, **services3** (`nix/hosts/services3`), at 192.168.1.20. services3 takes over the VIP
`.18` at cutover; services2 and `.19` are then retired. Anything pointing at `.19` moves to `.18`
(e.g. the default `hubUrl` in `beszel-agent.nix`), so it follows the VIP.

Guiding rule: **NixOS provides the host, plain Compose files run the apps.** Apps stay in Docker
so they can move to a machine without Nix. They are not written as Nix `oci-containers`, which only
run on Nix.

## Status (2026-12-24, 20:30)

**services2's apps are off; services3 has the data.** Every compose stack on services2 was taken
down (`compose down`, so they don't come back on a reboot) and portainer stopped with restart `no`.
Their data is still in place on services2 (`/opt/docker`), which is the rollback: `docker compose up -d`
in each folder there. The app data was copied to services3's `/opt/docker` (same layout, owners
kept): uptime-kuma, jellyfin `config`, netboot, qbittorrent `config/qBittorrent`, beszel hub
(`beszel_data` and the tailscale node state), traefik `config` (without `acme.bak*`), homepage
`config`, dozzle `data`. Left out: jellyfin `cache`, portainer, `insight` (alloy is native now).
The archive is kept at `/tmp/services2-appdata.tgz` on services2 and `/root/services2-appdata.tgz`
on services3; delete both once cutover is done.

Running on services3: uptime-kuma (real data) and traefik (static config as flags in
`stacks/traefik/compose.yaml`, secrets in `nix/secrets/stacks/traefik.env`, `acme.json` in
`/opt/docker/traefik/acme`; uptime-kuma's route is labels now, not `dynamic_conf.yaml`; the unused
`authelia` middleware is gone). Jellyfin runs too (same
image and settings, `/mnt/music` and `/mnt/movies` read-only; `cache` is created by
`homelab.stacks.stacks.jellyfin.dirs`, owned by 2001). Newt runs too (same site
credentials, `nix/secrets/stacks/newt.env`; targets `jellyfin.home.04a.ca:443`, `ha.04a.ca:443`;
`jellyfin.pa.04a.ca` checked end to end). Netboot runs too (TFTP checked with a
transfer from a container; web UI `:3500`, assets `:8080`). PXE: the router's DHCP named
`192.168.1.17` (the retired docker-server) as TFTP server, so PXE was already broken before this
move; it names `192.168.1.18` now (checked 2026-12-24). Its bootfile is `netboot.xyz.kpxe` (BIOS only;
UEFI clients need `netboot.xyz.efi`). Testing TFTP from a workstation fails on the workstation's own
firewall (replies come from a new port), not on the server. qbittorrent runs too (24
torrents restored, web UI `:8085`, 6881 tcp/udp, downloads to `/mnt/movies/downloads`). Its web UI
has no admin password and skips the login for `192.168.1.0/24`, as on services2. The beszel hub runs too
(`stacks/beszel`: hub key and tailscale node state came along, so agents trust it and the node is
still `beszel.cat-wage.ts.net`; `TS_DEBUG_FIREWALL_MODE=nftables`, as NixOS has no iptables-legacy).
Agents report again (the hub connects to them over ssh). `beszel-agent.nix`'s default `hubUrl` is
now `.18`; thin is deployed with it
(2026-12-24, WebSocket to `.18` connected). services3 has its own agent (`homelab.beszel-agent`,
`secrets/beszel-agent/services3.yaml` with token and fingerprint). nut_webgui (`stacks/nut`, reads
the UPS on thin) and dozzle run too; dozzle has no login and allows shell and actions, as on
services2. Homepage runs too: its config is
in the repo (`stacks/homepage/config`, read-only, same as the ansible templates, no secrets), logs
to stdout, no docker socket (docker.yaml is empty). Its old data copy is in
`/root/homepage.services2` on services3. **Every app of services2 now runs on services3.** **The VIP `.18` is on services3** (2026-12-24, 20:40): keepalived on services2 stopped and
disabled, `.18` is a second static address in `hosts/services3`, announced with `arping -U`.
`*.home.04a.ca` routes work again for the converted stacks (others answer 404). `*.tunnel.04a.ca`
is frp on wormhole (`ansible/oracle.yml`), not newt: wormhole refuses port 443 (checked
2026-12-24 from the LAN and from services3), unrelated to this move.

Follow-up: sops-nix warns that restarting or reloading units from activation (`reloadUnits` in
`stacks.nix`, `restartUnits` in mta/alloy/beszel-agent) goes away in a later NixOS.

Don't run the "Deploy all" workflow or `ansible/services2.yml`: it would start services2's stacks
again on the old data, and its keepalived role would take `.18` back (an IP conflict with services3).

## Current state (checked on the host, 2026-12-23)

- Debian, one 33 GB disk (`/dev/sda1` is `/`, 57% used), no separate data disk. `eth0` already
  holds both `192.168.1.19` and `192.168.1.18`.
- App data is in `/opt/docker/<app>`, not `/opt/docker/data/<app>`. Each folder also holds the
  rendered `compose.yaml`, a good starting point for `stacks/`. About 670 MB in total:

  | Folder | Size | Data to keep |
  |---|---|---|
  | `jellyfin` | 543 MB | `config/`, `cache/` (cache can be dropped) |
  | `netboot` | 91 MB | `config/`, `assets/` |
  | `uptime-kuma` | 9.3 MB | `data/` only. Top-level `docker-tls`, `screenshots`, `upload` and a `data ` folder (trailing space) are leftovers. |
  | `qbittorrent` | 9.1 MB | `config/qBittorrent/` |
  | `beszel` | 8.9 MB | `beszel-hub/beszel_data` (hub key) and `beszel-hub/tailscale` (node state) |
  | `insight` | 1.5 MB | grafana-stack folder: only `alloy/` is live. `grafana`, `influx`, `loki`, `prometheus`, `promtail`, `syslog-ng` are leftovers from the commented-out services. |
  | `traefik` | 128 KB | `config/acme.json`, `config/extra/`. `acme.bak*` and the `1` folder are leftovers. |
  | `portainer` | 72 KB | none: no longer used, not migrated or backed up |
  | `homepage` | 52 KB | `config/` (it has `proxmox.yaml` and a rendered `widgets.yaml` the role doesn't show) |
  | `dozzle` | 24 KB | `data/` |
  | `beszel-agent`, `newt`, `nut` | (only compose) | none |

- **Not in `services2.yml` but running:**
  - **Portainer** (`portainer/portainer-ce:2.43.0`), started by hand from `/opt/docker/portainer`.
    No longer used: dropped, not migrated and not backed up.
  - **Tailscale on the host** (Debian package 1.106.6, `tailscale0` 100.64.70.34), installed by hand.
    Turn on `homelab.tailscale` for services2, and check in the admin console what it advertises
    (routes, exit node, tags) before reinstalling. A reinstall is a new device: delete the old one.
- CIFS mounts as in the playbook: `/mnt/backup`, `/mnt/music`, `/mnt/movies`, `/mnt/notes`.
  Nothing on services2 seems to use `/mnt/notes`: check before carrying it over.

## Layout

```
stacks/                         portable: no Jinja, no Nix
  traefik/compose.yaml
  traefik/config/traefik.yaml
  uptime-kuma/compose.yaml
  ...
  services2.env                 non-secret host values (DATA_DIR, MAIN_DOMAIN, SECONDARY_DOMAIN, TZ)
  README.md                     how to run a stack without Nix
nix/secrets/stacks/<stack>.env  sops-encrypted secrets, one dotenv per stack
nix/modules/stacks.nix          runs each stack as a systemd unit
```

- Jinja becomes Compose variables: `{{ containers_traefik_main_domain }}` becomes `${MAIN_DOMAIN}`,
  data paths become `${DATA_DIR}/<app>`.
- On services2, `stacks.nix` creates one unit per stack, `stack-<name>.service`:

  ```
  docker compose -p <name> --project-directory <store copy of stacks/<name>> \
    --env-file stacks/services2.env --env-file /run/secrets/stack-<name>.env up -d --remove-orphans
  ```

  - `reloadIfChanged` with `ExecReload` set to the same `up -d`, so a deploy only recreates
    containers whose definition changed instead of taking every stack down and up.
  - Each stack folder is copied to the store on its own
    (`builtins.path { path = ../../stacks/<name>; name = "stack-<name>"; }`), not as part of the
    whole repo. The flake's source is the whole repo, so any commit (even an ansible change) would
    otherwise change every stack's path and reload every unit.
  - `After`/`Requires` on `docker.service` and the `proxy` network unit.
  - `RequiresMountsFor` for the CIFS shares a stack uses (jellyfin, qbittorrent).
- On a machine without Nix:

  ```
  docker network create proxy
  # in each stack's folder:
  sops -d ../../nix/secrets/stacks/<stack>.env > .env
  docker compose --env-file ../services2.env up -d
  ```

- Renovate: add `stacks/**/compose.yaml` to the `docker-compose` `managerFilePatterns`. Per-image
  PRs keep working. A merged tag bump reaches the host at its weekly autoupdate, or right away
  with `nix:deploy`.

## What runs where

| Role | Where it goes | Notes |
|---|---|---|
| linux-base, autoupdate, mta | existing Nix modules | Give autoupdate its own slot, e.g. Sun 05:00. Add services2 as a sops recipient. |
| containers/docker-base | `docker.nix` + `stacks.nix` | `proxy` network created by a oneshot unit. Docker log size limits (`log-opts max-size`) in `virtualisation.docker.daemon.settings`. |
| keepalived | Nix: second static IP `.18` | No other node runs keepalived (services2 is the only MASTER), so a plain second address keeps the VIP. The NIC won't be called `eth0` on NixOS. |
| network-mounts | Nix `network-mounts.nix` | CIFS mounted at boot with `_netdev`, `nofail`, a sops `credentials=` file per share (`secrets/network-mounts.yaml`, copied from the `TRUENAS_*` values in `.env.json`). Same `file_mode`/`dir_mode` as today. Not `x-systemd.automount`: docker would bind mount the empty autofs folder. `notes` left out (nothing on services2 used it). |
| file_backup | Nix `backup.nix` (restic) | All of `/opt/docker` (minus `jellyfin/cache`) to `/mnt/backup/services3/restic`, nightly 01:00, keep 7 daily / 4 weekly / 6 monthly, 5% data check each run. Password in `secrets/backup.yaml`. `homelab.backup.stopUnits`: stack units to stop during the backup (SQLite), started again afterwards. Failures mailed through mta. |
| grafana-stack (only alloy is active) | Nix `alloy.nix`, profile `docker-server`, `collectDocker = true` | Host monitoring, as on thin. Logs get the `services2` label instead of `docker-server`: check dashboards and alerts. |
| containers/beszel-agent | Nix `beszel-agent.nix` | Add `SupplementaryGroups = docker` for container stats. `secrets/beszel-agent/services2.yaml` with the existing fingerprint. Turn on at cutover. |
| containers/traefik | stack | Keep the docker provider and labels. `acme.json` moves to `${DATA_DIR}/traefik` (the config folder is read-only from the store). Drop the unused `authelia` middleware. CF token from sops. |
| containers/uptime-kuma | stack | Data copied as is, no version change. |
| containers/beszel_hub | stack, with its Tailscale sidecar | Unchanged. The hub's ssh key lives in its data folder: `beszel-agent.nix` trusts it, so it must come along. |
| containers/jellyfin | stack | Unchanged (uid 2001, `/mnt/music` and `/mnt/movies` read-only). |
| containers/qbittorrent | stack | Unchanged. |
| containers/homepage | stack | Config read-only from the store: set `LOG_TARGETS=stdout`. Docker integration keeps working. |
| containers/nut-server (nut_webgui only) | stack | Unchanged, still talks to thin (192.168.1.4). |
| containers/netboot | stack | Unchanged. The router's DHCP pointed PXE at `.17` (dead); now `.18`. |
| containers/newt | stack | Same id/secret as today (`nix/secrets/newt/services2.yaml`, now unused, can go at cleanup). Only one newt may run with them: two clients with the same id take the site from each other. |
| containers/dozzle | stack | Kept, Docker is still there. |
| portainer (no role, installed by hand) | dropped | No longer used. |
| tailscale (no role, installed by hand) | Nix `tailscale.nix` | Same settings as the current node. |

Alloy and beszel-agent go on the host side because they monitor whatever machine they run on, and
both modules already exist. Newt stays a stack because it exposes the apps and should move with them.

Firewall: ports Docker publishes skip the NixOS firewall, as on Debian today. Bind anything that
shouldn't be on the LAN to `127.0.0.1:` in the compose file, or leave it unpublished behind traefik.

## Order of work

1. **Check the repo layout.** Done (2026-12-24): the flake sees the whole repo both locally
   (`git+file` with `dir=nix`, as `nix:check`/`nix:deploy`/CI use it) and from
   `github:galbitz/homelab?dir=nix` (autoupdate), so `stacks/` stays at the repo root. As with
   `nix/`, files must be tracked by git to be seen.
2. **Host skeleton.** Written (2026-12-24): `hosts/services3/{default,disk}.nix`, static `.20` on
   `ens18`, system disk by id (Proxmox scsi0, 32 GB), data disk (scsi1, 16 GB) mounted at
   `/opt/docker` by label `docker-data` with `nofail` (not in `disk.nix`, so `nix:install` never
   formats it), host key in sops, `.sops.yaml` recipient of mta/autoupdate/alloy,
   base/mta/autoupdate (Sun 05:00)/alloy (`docker-server`), `docker.nix`, flake entry so CI builds
   it. Left: format the data disk once, then `nix:install`. Not yet: newt, beszel-agent, `.18`.
3. **Storage.** Done (2026-12-24): `network-mounts.nix` (music, movies, backup) and the restic
   `backup.nix`, deployed to services3. Mounts come back after a reboot; a test file was backed up,
   restored with a matching checksum, and removed. The failure mail is not tested yet. When a
   stack with SQLite data is added (step 4 and 5), add its unit to `homelab.backup.stopUnits`.
4. **`stacks.nix`** plus the `proxy` network, and uptime-kuma as the first stack. Done (2026-12-24):
   `nix/modules/stacks.nix`, `stacks/uptime-kuma`, `stacks/services3.env`, `stacks/README.md`,
   Renovate watches `stacks/*/compose.yaml`. Deployed with empty data: uptime-kuma runs, the
   nightly backup stops and restarts it, and after a reboot the order is data disk, shares, docker,
   `proxy` network, stacks. Docker itself also waits for `/opt/docker` (and after the shares), since
   it restarts containers with a restart policy on its own at boot. Stacks stop with `compose down`,
   so docker has nothing left to restart. A stack with secrets (`nix/secrets/stacks/<name>.env`) is
   not tried yet: its `.sops.yaml` rule comes with the first one (traefik).
5. **Convert the rest, one PR each:** (all done 2026-12-24: traefik, jellyfin, newt, netboot, qbittorrent, beszel hub, nut_webgui, dozzle, homepage) traefik, homepage, nut_webgui, dozzle, netboot, qbittorrent,
   jellyfin, beszel hub. For each:
   - Turn the Jinja into `${VARS}`.
   - Add a sops `.env` if it has secrets.
   - Add a Renovate `packageRules` source URL where one is missing.
   - Test on the new VM with copied data (`curl --resolve <host>:443:<temp-ip>` for traefik routes).
6. **Cutover.**
   - Stop the old stacks.
   - Final rsync of the data folder (same layout, one command).
   - Shut down the old VM, don't delete it. (Done 2026-12-27: powered off from inside the guest.)
   - (Done early: `.18` moved to services3, keepalived on services2 disabled.)
   - Turn on newt and beszel-agent.
   - Deploy, then check every route, Beszel, the Pangolin site, PXE boot and the first backup.
7. **Cleanup after about 2 weeks.**
   - Delete the old VM.
   - Remove `ansible/services2.yml` and its entry in `ansible/hosts`.
   - Keep the container roles other playbooks (gateway, thin, oracle) still use.
   - Remove services2's env vars from the ansible deploy workflow.
   - Update `nix/README.md` and `ipam.yaml`.

Rollback: before step 6 the old host keeps running, so there is nothing to undo. After step 6, power
the new VM off and the old one on. Changes made on the new host since then (uptime history, new
torrents) are lost unless copied back.

## Later (optional)

Once `stacks/` exists, other hosts can use the same Compose files, with Ansible or by hand, instead
of the Jinja templates.
