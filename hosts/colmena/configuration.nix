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
    # 06:00, not the default 04:00: keeps the builds clear of the 03:00 PBS
    # sync to Wasabi, which was running during Tiny's freezes (2026-12-18, -24).
    schedule = "Sun 06:00";
    ntfyTopic = "homelab"; # results go to http://<ntfy>/homelab
  };

  # Lets `colmena apply-local` deploy this host from itself.
  deployment.allowLocalDeployment = true;

  # ============================================================================
  # SYSTEM
  # ============================================================================

  system.stateVersion = "27.05";
}
