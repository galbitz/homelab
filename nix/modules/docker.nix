{
  virtualisation.docker = {
    enable = true;
    autoPrune = {
      enable = true;
      dates = "weekly";
    };
  };

  # Run containers declared in nix (virtualisation.oci-containers) through docker
  virtualisation.oci-containers.backend = "docker";
}
