#!/usr/bin/env bash
# Run a command from the nix/ directory with nix available.
# Uses the host's nix if installed, otherwise the nixos/nix docker image.
# Set NIX_USE_DOCKER=1 to force docker.
# Set NIX_DOCKER_MOUNT=<dir> to also make a directory outside the repo available (read-only, same path).
#
# usage: nix-docker.sh nix flake check --no-build

set -euo pipefail

# renovate: datasource=docker depName=nixos/nix
nix_version="2.36.1"
nix_image="nixos/nix:$nix_version"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if command -v nix >/dev/null 2>&1 && [ "${NIX_USE_DOCKER:-0}" != "1" ]; then
  cd "$root/nix"
  exec "$@"
fi

args=(
  --rm -i
  -v "$root":/work
  -w /work/nix
  # first use copies the image's /nix into the volume, later runs reuse the downloaded packages.
  # One volume per nix version: the image's /etc links into its own /nix/store, which a volume
  # filled from an older image doesn't have (nix then fails: group 'nixbld' does not exist).
  -v "homelab-nix-store-$nix_version":/nix
  -v homelab-nix-cache:/root/.cache
  -e "NIX_CONFIG=experimental-features = nix-command flakes
sandbox = false"
  -e NIX_SSHOPTS
  -e HOST_UID="$(id -u)"
  -e HOST_GID="$(id -g)"
)
[ -n "${NIX_DOCKER_MOUNT:-}" ] && args+=(-v "$NIX_DOCKER_MOUNT":"$NIX_DOCKER_MOUNT":ro)
[ -t 0 ] && [ -t 1 ] && args+=(-t)

# 1Password (or any ssh agent) provides the keys; the container never sees key files
sock="${SSH_AUTH_SOCK:-$HOME/.1password/agent.sock}"
if [ -S "$sock" ]; then
  args+=(-v "$sock":/ssh-agent -e SSH_AUTH_SOCK=/ssh-agent)
else
  echo "warning: no ssh agent socket found at $sock, ssh to the target will not work" >&2
fi

# git refuses to read a repo owned by another uid; flake.lock would end up owned by root
exec docker run "${args[@]}" "$nix_image" sh -c '
  git config --global --add safe.directory "*"
  "$@"
  rc=$?
  [ -f flake.lock ] && chown "$HOST_UID:$HOST_GID" flake.lock
  exit $rc
' sh "$@"
