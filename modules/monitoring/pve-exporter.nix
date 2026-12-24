# Proxmox exporter (fleet.monitoring.pveExporter): every Proxmox guest's
# state (running, stopped, locked), CPU, memory, disk and network, and the
# storage pools' usage, read from the Proxmox API. Nothing is installed on
# the Proxmox host or in its guests; this runs next to Prometheus and asks
# the API over the network. fleet.monitoring.prometheus scrapes it when both
# run on the same host.
#
# It logs in with a read-only API token: user prometheus@pve with the
# PVEAuditor role, token "monitoring" (without privilege separation, so it
# has the user's rights). Only the token's value is secret; it comes from
# environmentFile (a sops-nix template, never the Nix store):
#   PVE_TOKEN_VALUE=<token value>
{ config, lib, ... }:

with lib;

let
  cfg = config.fleet.monitoring.pveExporter;
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.monitoring.pveExporter = {
    enable = mkEnableOption "the Proxmox exporter (prometheus-pve-exporter)";

    port = mkOption {
      type = types.port;
      default = 9221;
      description = "Port it listens on. Not opened in the firewall: Prometheus on this host reads it locally.";
    };

    target = mkOption {
      type = types.str;
      default = "proxmox";
      description = "The Proxmox host to read, by hosts.nix name (its API on port 8006).";
    };

    user = mkOption {
      type = types.str;
      default = "prometheus@pve";
      description = "Proxmox user the token belongs to (PVEAuditor role: read-only).";
    };

    tokenName = mkOption {
      type = types.str;
      default = "monitoring";
      description = "Name of that user's API token.";
    };

    environmentFile = mkOption {
      type = types.path;
      example = "/run/secrets/rendered/pve-exporter.env";
      description = "Secret env file with PVE_TOKEN_VALUE=<token value>.";
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  config = mkIf cfg.enable {
    services.prometheus.exporters.pve = {
      enable = true;
      inherit (cfg) port environmentFile;
    };

    # With PVE_USER set, the exporter takes its login from the environment
    # (the token's value from environmentFile) and ignores its config file.
    systemd.services.prometheus-pve-exporter.environment = {
      PVE_USER = cfg.user;
      PVE_TOKEN_NAME = cfg.tokenName;
      PVE_VERIFY_SSL = "false"; # Proxmox's self-signed certificate
    };
  };
}
