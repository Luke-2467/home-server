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
      description = "IPv4 addresses allowed through the firewall to the exporter's port. Empty: the port stays closed.";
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
    };

    # The port, opened only for allowFrom. Not with the exporter's own
    # openFirewall and firewallFilter: nixpkgs adds that rule to ip6tables too,
    # which rejects an IPv4 address, and the firewall script then stops before
    # it turns the firewall on. These rules are IPv4 only; over IPv6 the port
    # stays closed.
    networking.firewall =
      if config.networking.nftables.enable then {
        extraInputRules = optionalString (cfg.allowFrom != [ ])
          ''ip saddr { ${concatStringsSep ", " cfg.allowFrom} } tcp dport ${toString cfg.port} accept comment "node-exporter"'';
      } else {
        extraCommands = concatMapStrings (ip: ''
          iptables -w -A nixos-fw -p tcp -s ${ip} --dport ${toString cfg.port} -m comment --comment node-exporter -j nixos-fw-accept
        '') cfg.allowFrom;
      };
  };
}
