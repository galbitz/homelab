# Stacks

Docker compose stacks, one folder each (`<name>/compose.yaml`). They are plain compose: no ansible,
no nix, so they run anywhere docker does.

- `<host>.env`: values that differ per host and aren't secret (`DATA_DIR`, domains, `TZ`), used as
  `${VAR}` in the compose files. `${DATA_DIR:?}` makes compose stop when it's not set, instead of
  writing data to `/<app>`.
- Secrets: `nix/secrets/stacks/<name>.env`, sops-encrypted dotenv, if the stack has any.
- Data lives under `${DATA_DIR}/<name>/`. The stack folder itself is only read: on NixOS it is a
  read-only copy in the nix store, so config files can be mounted from `./`, but anything the app
  writes goes under `${DATA_DIR}`.
- Shared network `proxy` (traefik): `external: true` in compose, created once per host.

## On NixOS

`nix/modules/stacks.nix` runs each stack listed in the host's `homelab.stacks.stacks` as
`stack-<name>.service`. A deploy that changes a stack reloads it (`compose up -d`, only changed
containers are recreated). `systemctl status stack-<name>`, `journalctl -u stack-<name>`.

## Without nix

```
docker network create proxy
cd stacks/<name>
sops -d ../../nix/secrets/stacks/<name>.env > .env    # only if the stack has secrets
docker compose -p <name> --env-file ../<host>.env --env-file .env up -d   # drop the last --env-file without secrets
```

Copy `<host>.env` for a new machine and adjust it. Never commit a decrypted `.env`.
