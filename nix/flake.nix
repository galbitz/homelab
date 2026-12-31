{
  description = "Homelab NixOS configurations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, disko, sops-nix, ... }:
    let
      # Every host gets the homelab.* modules; hosts/<name> enables the ones it needs.
      mkHost = name: extraModules: nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          disko.nixosModules.disko
          sops-nix.nixosModules.sops
          ./hosts/${name}
          ./modules/base.nix
          ./modules/alloy.nix
          ./modules/autoupdate.nix
          ./modules/backup.nix
          ./modules/beszel-agent.nix
          ./modules/mta.nix
          ./modules/network-mounts.nix
          ./modules/newt.nix
          ./modules/nut.nix
          ./modules/stacks.nix
          ./modules/tailscale.nix
        ] ++ extraModules;
      };
    in
    {
      nixosConfigurations = {
        test-vm = mkHost "test-vm" [ ./modules/docker.nix ];
        thin = mkHost "thin" [ ];
        services3 = mkHost "services3" [ ./modules/docker.nix ];
        gateway2 = mkHost "gateway2" [ ./modules/docker.nix ];
      };
    };
}
