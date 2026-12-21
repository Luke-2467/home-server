{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.fleet.infra.colmenaHub;
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.infra.colmenaHub = {
    enable = mkEnableOption "the Colmena hub: the host that deploys the others";
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  # deployment.allowLocalDeployment is a Colmena option, so it is set in the
  # host's configuration.nix, not here (packages.lxc-base has no Colmena options).
  config = mkIf cfg.enable {
    # age decrypts secrets for deployment.keys (also in the dev shell).
    environment.systemPackages = [ pkgs.git pkgs.age ];

    # Only on the hub: luke runs colmena apply-local --sudo here.
    security.sudo.wheelNeedsPassword = false;

    nix.settings.trusted-users = [ "luke" ];
  };
}
