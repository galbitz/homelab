{ pkgs, ... }:

# Nix equivalent of ansible role: linux-base
let
  sshKeys = [
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC35CIT8ClLeLB4qkHsxTPER7roriYqyQ9MXfP3ySZsIsfIPH6XCYgVXfR84mxXrt81c59aSvFTsIh8kuJATcz5+DT2PabOqFouyAVApEdEAD44ZgbNmootUGQVjRcZTk9HvBg4Xb4+mHdUfHGlaOJGLvMl51Jih81ioSoqIe7tEDa18VaHyqayet1hj/86fkRFKGrRcN0jXY3YGPRLXcH5YPX6+ui+aB06jT7hc+vC6TkZPNGLnt5xkSowOKBebTRSMqiQCDZHvo7Sn/6pchWRVY4s24OW0Js5Urm9fYWDkHTpYlDOU/dib2SSZak0wJQ8vnX3gSs7yKbUsyFzaNE3X35bj9WZaHZQskKvALhh6TUV5+p5yZH+rj3DhEpMxOBoLljvKssTbNOM00O8lLzUYplTbkTXd3qjpVb7ny2LjLprdL2wVnzIsse8bKPftU1R5uCO/G4E8cLXK0sLQkld56BXahJs3S+uOUUKZBeaOCEaDEYs8IlP694yt/yj60xlOaUZmWngU9gYe5NP5PxworF3FZkch6OXb//LJHUCUMnDJLrrZDBTesrnhWDDOMRU8Dgo5RdNbH6WW0lWSrmoi6OMmcfZ6e/sP4MreQX931hyPN9rxsgP1kxCc/PUh2GRjCDRlFt+SMYSKNgEtFcX7iG412j+JEB6xteZPZ83HQ=="
  ];
in
{
  time.timeZone = "America/Toronto";

  # Blank the console, which also lets the monitor sleep, after 5 idle minutes; the kernel default is
  # never. Some monitors briefly signal a disconnect when they go to standby and the screen turns
  # straight back on: force the port connected on those hosts (see hosts/thin).
  boot.kernelParams = [ "consoleblank=300" ];

  environment.systemPackages = with pkgs; [
    git
    curl
    wget
    htop
    jq
    nmap
    tmux
    tree
    vim
  ];

  services.openssh = {
    enable = true;
    # restored by nix:install from secrets/host-keys/<name>.yaml, and used by sops-nix
    hostKeys = [
      {
        type = "ed25519";
        path = "/etc/ssh/ssh_host_ed25519_key";
      }
    ];
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password"; # used by nixos-anywhere / nixos-rebuild
    };
  };

  users.users.root.openssh.authorizedKeys.keys = sshKeys;

  users.users.gabor = {
    isNormalUser = true;
    extraGroups = [ "wheel" "docker" ];
    openssh.authorizedKeys.keys = sshKeys;
  };
  security.sudo.wheelNeedsPassword = false;

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    trusted-users = [ "root" "@wheel" ];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
}
