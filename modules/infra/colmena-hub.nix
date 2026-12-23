{ config, lib, pkgs, colmenaPackage, ... }:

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
        public half is secrets/recipients/colmena.pub (also a .sops.yaml
        recipient, so the hub can edit secrets). No passphrase, so deploys run unattended.
      '';
    };

    package = mkOption {
      type = types.package;
      default = colmenaPackage;
      defaultText = literalExpression "the flake's colmena input (the same one as the dev shell)";
      description = "Colmena, installed on the hub so `colmena` works without `nix develop`.";
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  # deployment.allowLocalDeployment is a Colmena option, so it is set in the
  # host's configuration.nix, not here (packages.lxc-base has no Colmena options).
  config = mkIf cfg.enable {
    # colmena without nix develop; sops edits secrets from the hub (its key
    # is a .sops.yaml recipient).
    environment.systemPackages = [ cfg.package pkgs.git pkgs.sops ];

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
