# Nix

NixOS configs, intended to replace the ansible playbooks over time.

```
flake.nix                    host definitions
hosts/<name>/default.nix     host specific settings (hardware, hostname, enabled services)
hosts/<name>/disk.nix        disk layout (disko)
modules/                     reusable pieces, roughly one per ansible role
secrets/<module>.yaml        sops encrypted secrets of modules/<module>.nix, decrypted on the host (sops-nix)
secrets/host-keys/<name>.yaml  sops encrypted ssh host key, restored by nix:install
```

Hosts:

- `test-vm`: a throwaway VM for trying out experimental modules and changes before they go to real hosts.
- `thin`: HP t430 with the UPS (192.168.1.4), replacing `ansible/thin.yml` and the hand installed
  tailscale and beszel-agent: nut server, newt, alloy, mta, tailscale (exit node, LAN route),
  beszel-agent. It logs in to Tailscale by itself as `tag:server`, with the OAuth client secret in
  `secrets/tailscale.yaml`; the tailnet policy's `autoApprovers` approve its exit node and subnet
  route. A reinstall is a new device in the admin console: delete the old one.

## Prerequisites (workstation)

Nothing needs installing besides docker (your user must be in the `docker` group) and an ssh agent
with your key (1Password's `~/.1password/agent.sock` is picked up automatically, or `SSH_AUTH_SOCK`).

The mise tasks run nix through `scripts/nix-docker.sh`, which uses the `nixos/nix` image with two
docker volumes (`homelab-nix-store-<nix version>`, `homelab-nix-cache`) so downloads are cached between runs.
The store volume is per nix version, so a new image starts with an empty one: remove the old ones
with `docker volume ls -q | grep homelab-nix-store-`.
If nix is installed on the workstation it is used instead; set `NIX_USE_DOCKER=1` to force docker.
To start from scratch: `docker volume rm homelab-nix-store-<nix version> homelab-nix-cache`.

Flakes only see files tracked by git, so `git add nix/` after creating new files.

## Build a new server

1. Create a VM (x86_64, 2+ GB RAM, 20+ GB disk on a SCSI/SATA controller (shows up as `/dev/sda`), network on the LAN) and boot it from the
   [NixOS minimal ISO](https://nixos.org/download/#nixos-iso).
2. In the VM console, add your GitHub ssh keys to root (no root password needed) and note the IP
   with `ip a`:

   ```
   sudo mkdir -p /root/.ssh
   curl -fsSL https://github.com/galbitz.keys | sudo tee /root/.ssh/authorized_keys
   ```

   This only affects the ISO. The installed system trusts just the key in `modules/base.nix`.
3. From the workstation, check that it works: `ssh root@<ip>` should log in through 1Password.
4. From this repo:

   ```
   mise run nix:install test-vm <ip>
   ```

   This partitions the disk, installs NixOS and reboots into it. The installer runs from RAM, so
   on hosts with little memory (< 2 GB) give `disk.nix` a swap partition: `nix:install` turns it on
   before copying the system (see `hosts/thin/disk.nix`). After reboot only the ssh key
   from `modules/base.nix` works.

## Change something

Edit the nix files, then:

```
mise run nix:check                       # evaluate only
mise run nix:deploy test-vm <ip>     # build locally and switch the server
```

## Automatic upgrades

Hosts with `homelab.autoupdate.enable` upgrade themselves once a week (default Sunday 03:00, set
per host with `homelab.autoupdate.time`/`day`; give each host its own slot so they don't all go down
at once). They rebuild from `github:galbitz/homelab?dir=nix` on `main`, so:

- **Everything pushed to `main` gets deployed** at each host's next weekly slot. Test with
  `nix:deploy` before pushing.
- Security fixes arrive through `flake.lock`. Renovate opens a lock-maintenance PR on Saturday night
  and automerges it once the `Nix` workflow has built every host. If the build fails, the PR stays
  open and hosts keep their current versions.
- Services restart when the new config is switched to. If the kernel changed, the host reboots,
  but only if the upgrade finishes between an hour before and two hours after its slot. An upgrade
  outside that window (e.g. caught up at boot after the host was off) is installed for the next boot only.
- A failed upgrade is mailed to `notification_email` in `secrets/autoupdate.yaml` (needs `homelab.mta`).
  Check by hand: `systemctl start nixos-upgrade; journalctl -fu nixos-upgrade`.
- `flake.nix` follows a NixOS release branch (`nixos-26.11`), which only gets fixes for ~7 months.
  Move to the next release (`nixos-27.05`, ...) by hand before it ends.

## Secrets and host keys

All sops files live in `secrets/`, laid out like `modules/`:

- `secrets/<module>.yaml`: the secrets of `modules/<module>.nix`, which points its `sops.secrets` at it
  with `sopsFile`. Shared by every host that enables the module: each such host must be a recipient in
  the file's `.sops.yaml` rule, and decrypts it at activation with its ssh host key (sops-nix). Also
  encrypted to the workstation's `age.key`, for editing: `sops nix/secrets/<module>.yaml`.
- `secrets/newt/<name>.yaml`, `secrets/beszel-agent/<name>.yaml`: exception for per-host secrets, the
  host's own Pangolin site credentials (`id`, `secret`) and Beszel agent `token`/`fingerprint`.
  Encrypted only to that host and `age.key`: give each host its own rule in `.sops.yaml` above the
  catch-all `newt/` one.
- `secrets/host-keys/<name>.yaml`: the host's ssh host key (ed25519), encrypted to `age.key` only.
  `nix:install` copies it to the new system, so a reinstalled host keeps its identity and can decrypt
  its secrets on first boot.

The age keys are defined once at the top of `.sops.yaml` (`&admin`, `&<host>`) and referenced in the rules.
After changing a rule's recipients, run `sops updatekeys nix/secrets/<module>.yaml`.

`mta_remotes` is a copy of `MTA_REMOTES` and `secrets/autoupdate.yaml`'s `notification_email` a copy of
`HOMELAB_EMAIL` in `.env.json` (used by ansible); change both. Likewise `secrets/newt/thin.yaml` and
`services2.yaml` copy `PANGOLIN_NEWT_{ID,SECRET}_{THIN,DOCKER_SERVER}`, and `secrets/alloy.yaml`'s
`loki_token` copies `GRAFANA_CLOUD_LOKI_TOKEN` (and `prometheus_token`, needed by the alloy `generic`
profile and not added yet, would copy `GRAFANA_CLOUD_PROMETHEUS_TOKEN`).

## Add another server

1. Copy `hosts/test-vm` to `hosts/<name>`, adjust hostname and disk.
2. Add a `nixosConfigurations.<name> = mkHost "<name>" [ ];` entry in `flake.nix`, and enable the
   `homelab.*` modules it needs in `hosts/<name>/default.nix`.
3. `mise run nix:host-keys <name>` generates its ssh host key and prints its age key.
4. In `.sops.yaml`, add that age key to `keys:` as `&<name>`, add `*<name>` to the rule of each
   `secrets/<module>.yaml` the host's modules use, and run `sops updatekeys` on those files.
5. `git add nix/`, then install as above.
