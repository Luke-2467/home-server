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

    deployKey = mkOption {
      type = types.str;
      default = "~/.ssh/colmena";
      description = ''
        Private key used to log in as the deploy user on other hosts. Its
        public half is secrets/recipients/colmena.pub (also the key secrets
        are encrypted to). No passphrase, so deploys run unattended.
      '';
    };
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

    # Colmena logs in to every host as deploy. SSH only tries default key
    # names (id_ed25519, ...), so point it at the deploy key for that user,
    # whatever the host's address.
    programs.ssh.extraConfig = ''
      Match user deploy
        IdentityFile ${cfg.deployKey}
        IdentitiesOnly yes
    '';
  };
}
