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

  # Deploys compile on the NAS, like surface. Needs /root/.ssh/nas-builder
  # (README, "Building on the NAS").
  fleet.infra.nasBuilder.enable = true;

  # Lets `colmena apply-local` deploy this host from itself.
  deployment.allowLocalDeployment = true;

  # ============================================================================
  # SYSTEM
  # ============================================================================

  system.stateVersion = "27.05";
}
