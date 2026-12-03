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

Currently one test host: `dockhand-vm` (docker + [Dockhand](https://dockhand.pro) on port 3000).

## Prerequisites (workstation)

Nothing needs installing besides docker (your user must be in the `docker` group) and an ssh agent
with your key (1Password's `~/.1password/agent.sock` is picked up automatically, or `SSH_AUTH_SOCK`).

The mise tasks run nix through `scripts/nix-docker.sh`, which uses the `nixos/nix` image with two
docker volumes (`homelab-nix-store`, `homelab-nix-cache`) so downloads are cached between runs.
If nix is installed on the workstation it is used instead; set `NIX_USE_DOCKER=1` to force docker.
To start from scratch: `docker volume rm homelab-nix-store homelab-nix-cache`.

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
   mise run nix:install dockhand-vm <ip>
   ```

   This partitions the disk, installs NixOS and reboots into it. After reboot only the ssh key
   from `modules/base.nix` works.
5. Open `http://<ip>:3000` and create the admin user (Settings > Authentication).

## Change something

Edit the nix files, then:

```
mise run nix:check                       # evaluate only
mise run nix:deploy dockhand-vm <ip>     # build locally and switch the server
```

## Secrets and host keys

All sops files live in `secrets/`, laid out like `modules/`:

- `secrets/<module>.yaml`: the secrets of `modules/<module>.nix`, which points its `sops.secrets` at it
  with `sopsFile`. Shared by every host that enables the module: each such host must be a recipient in
  the file's `.sops.yaml` rule, and decrypts it at activation with its ssh host key (sops-nix). Also
  encrypted to the workstation's `age.key`, for editing: `sops nix/secrets/<module>.yaml`.
- `secrets/host-keys/<name>.yaml`: the host's ssh host key (ed25519), encrypted to `age.key` only.
  `nix:install` copies it to the new system, so a reinstalled host keeps its identity and can decrypt
  its secrets on first boot.

The age keys are defined once at the top of `.sops.yaml` (`&admin`, `&<host>`) and referenced in the rules.
After changing a rule's recipients, run `sops updatekeys nix/secrets/<module>.yaml`.

`mta_remotes` is a copy of `MTA_REMOTES` in `.env.json` (used by ansible); change both.

## Add another server

1. Copy `hosts/dockhand-vm` to `hosts/<name>`, adjust hostname and disk.
2. Add a `nixosConfigurations.<name>` entry in `flake.nix` with the modules it needs.
3. `mise run nix:host-keys <name>` generates its ssh host key and prints its age key.
4. In `.sops.yaml`, add that age key to `keys:` as `&<name>`, add `*<name>` to the rule of each
   `secrets/<module>.yaml` the host's modules use, and run `sops updatekeys` on those files.
5. `git add nix/`, then install as above.
