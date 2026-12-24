# CT 128 (created 2026-12-24): Prometheus, Grafana and Gatus in one CT, plus the
# Proxmox exporter. They're separate modules, so any of them can move to its
# own CT later.
#
# They all stop when Tiny does, so nothing here can report Tiny itself being
# down (optional fix: a Gatus on the NAS, see README, Monitoring).
{ config, lib, ... }:
let
  # This host's own secrets (sops-nix): the Proxmox exporter's API token.
  # Created once the CT exists (it must be encrypted to the CT's host key;
  # see README, Monitoring). Until then the Proxmox exporter stays off.
  secretsFile = ./secrets.yaml;
  haveSecrets = builtins.pathExists secretsFile;
in
{
  # ============================================================================
  # IMPORTS
  # ============================================================================

  imports = [ ../common.nix ];

  # ============================================================================
  # SECRETS
  # ============================================================================

  # Decrypted on this host at activation with its SSH host key, into an env
  # file for the Proxmox exporter (root only, never the Nix store).
  sops = lib.mkIf haveSecrets {
    secrets.pve_token_value.sopsFile = secretsFile;
    templates."pve-exporter.env" = {
      content = ''
        PVE_TOKEN_VALUE=${config.sops.placeholder.pve_token_value}
      '';
      restartUnits = [ "prometheus-pve-exporter.service" ];
    };
  };

  # ============================================================================
  # SERVICES
  # ============================================================================

  # Scrapes every host from hosts.nix (the NixOS hosts' node exporters and
  # Tiny's), the Proxmox exporter below, and Gatus.
  fleet.monitoring.prometheus.enable = true;

  # Every Proxmox guest and storage pool, from Tiny's API (read-only token
  # prometheus@pve!monitoring, PVEAuditor role).
  fleet.monitoring.pveExporter = lib.mkIf haveSecrets {
    enable = true;
    environmentFile = config.sops.templates."pve-exporter.env".path;
  };

  # Web UI on :3000, user admin; first password: sudo cat /var/lib/grafana-secrets/admin-password
  fleet.monitoring.grafana.enable = true;

  # Status page on :8080. Checks every hosts.nix service, both DNS servers,
  # and the SSH port of hosts with nothing else to check.
  fleet.monitoring.gatus = {
    enable = true;
    ssh = [
      # NixOS hosts with no web service in hosts.nix
      "colmena"
      "caddy-internal"
      "caddy-external"
      # Debian CTs with no web service in hosts.nix
      "pivpn"
      "docker"
      "syncthing"
      "routerreboot"
    ];
    # The same topic the hub's weekly update reports to.
    ntfy.topic = "homelab";
  };

  # ============================================================================
  # SYSTEM
  # ============================================================================

  system.stateVersion = "27.05";
}
