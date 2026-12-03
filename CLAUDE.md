# Homelab

See `nix/README.md` for the NixOS setup (install, deploy, secrets, autoupdate).

## test-vm

`test-vm` (`nix/hosts/test-vm`) is a throwaway NixOS VM for experiments. Use it to try new or
changed modules before enabling them on real hosts: enable things there first, deploy with
`mise run nix:deploy test-vm <ip>`, and only then roll them out elsewhere. It holds no data worth
keeping and can be reinstalled at any time. It also autoupdates from `main`, so don't leave
half-finished experiments pushed for it.
