# Prometheus node exporter (fleet.monitoring.nodeExporter): CPU, memory,
# disks, network and failed systemd units, for Prometheus to scrape. Turned
# on for every host in hosts/common.nix.
#
# Its port is only open to the hosts that scrape it (by default every
# hosts.nix entry tagged "monitoring"), not to the whole LAN.
#
# In an LXC container some numbers are the host's (load, CPU count); memory,
# the root filesystem and systemd units are the container's own.
{ config, lib, hosts, ... }:

with lib;

let
  cfg = config.fleet.monitoring.nodeExporter;

  # IPs of the hosts that run Prometheus.
  monitoringIps = mapAttrsToList (_: host: host.ip) (filterAttrs
    (_: host: (host.ip or null) != null && elem "monitoring" (host.tags or [ ]))
    hosts);
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.monitoring.nodeExporter = {
    enable = mkEnableOption "the Prometheus node exporter";

    port = mkOption {
      type = types.port;
      default = 9100;
      description = "Port the exporter listens on. Prometheus (fleet.monitoring.prometheus) scrapes this port on every NixOS host.";
    };

    allowFrom = mkOption {
      type = types.listOf types.str;
      default = monitoringIps;
      defaultText = literalExpression ''IPs of the hosts.nix entries tagged "monitoring"'';
      description = "Addresses allowed through the firewall to the exporter's port. Empty: the port stays closed.";
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  config = mkIf cfg.enable {
    services.prometheus.exporters.node = {
      enable = true;
      inherit (cfg) port;
      # systemd: a metric per unit, so failed services can be alerted on.
      enabledCollectors = [ "systemd" ];

      # Opened only for allowFrom (iptables, or nftables if a host uses it).
      openFirewall = cfg.allowFrom != [ ];
      firewallFilter = "-p tcp -m tcp -s ${concatStringsSep "," cfg.allowFrom} --dport ${toString cfg.port}";
      firewallRules = ''ip saddr { ${concatStringsSep ", " cfg.allowFrom} } tcp dport ${toString cfg.port} accept comment "node-exporter"'';
    };
  };
}
