# CT 122: the Colmena hub. Deploys the other hosts, and itself.
{ ... }:
{
  # ============================================================================
  # IMPORTS
  # ============================================================================

  imports = [ ../common.nix ];

  # ============================================================================
  # SERVICES
  # ============================================================================

  fleet.infra.colmenaHub.enable = true;

  # Weekly: update flake.lock, deploy every host, push (modules/infra/auto-update.nix).
  fleet.infra.autoUpdate = {
    enable = true;
    ntfyTopic = "homelab"; # results go to http://<ntfy>/homelab
  };

  # Lets `colmena apply-local` deploy this host from itself.
  deployment.allowLocalDeployment = true;

  # ============================================================================
  # SYSTEM
  # ============================================================================

  system.stateVersion = "27.05";
}
