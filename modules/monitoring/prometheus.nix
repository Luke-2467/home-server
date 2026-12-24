# Prometheus (fleet.monitoring.prometheus): collects metrics from every host
# and keeps their history. Grafana (fleet.monitoring.grafana) draws them.
#
# What it scrapes comes from hosts.nix, so a new host is picked up without
# editing this file:
#   node      every NixOS host (fleet.monitoring.nodeExporter, in common.nix),
#             plus any host with a "node-exporter" service (Tiny, installed
#             with apt, which also reports SMART and NVMe data)
#   pve       this host's Proxmox exporter (fleet.monitoring.pveExporter),
#             if it runs here: every Proxmox guest and storage pool, with
#             nothing installed on the Proxmox host or in the guests
#   gatus     this host's Gatus, if it runs here (up/down history)
# Hosts with ip = null or created = false are left out. Each target's
# `instance` label is its hosts.nix name (e.g. "ntfy"), not its IP.
{ config, lib, hosts, ... }:

with lib;

let
  cfg = config.fleet.monitoring.prometheus;
  service = import ../../lib/service.nix;
  gatus = config.fleet.monitoring.gatus;
  pve = config.fleet.monitoring.pveExporter;

  live = filterAttrs (_: host: (host.ip or null) != null && (host.created or true)) hosts;
  hasService = name: host: (host.services or { }) ? ${name};

  # One static config per host, so `instance` is its name.
  target = name: address: { targets = [ address ]; labels.instance = name; };
  serviceTargets = svc: mapAttrsToList (name: _: target name (service hosts "${name}.${svc}").address)
    (filterAttrs (_: hasService svc) live);

  nixosNodes = mapAttrsToList
    (name: host: target name "${host.ip}:${toString config.fleet.monitoring.nodeExporter.port}")
    (filterAttrs (_: host: host.os == "nixos") live);
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.monitoring.prometheus = {
    enable = mkEnableOption "Prometheus, scraping every host in hosts.nix";

    port = mkOption {
      type = types.port;
      default = 9090;
      description = "Port Prometheus listens on.";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = "Open the port to the LAN. Off: Grafana on this host reads it locally.";
    };

    interval = mkOption {
      type = types.str;
      default = "30s";
      description = "How often every target is scraped.";
    };

    retention = {
      time = mkOption {
        type = types.str;
        default = "90d";
        description = "How long metrics are kept.";
      };
      size = mkOption {
        type = types.str;
        default = "8GB";
        description = "Most disk the metrics may take; the oldest are dropped first.";
      };
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  config = mkIf cfg.enable {
    services.prometheus = {
      enable = true;
      inherit (cfg) port;
      retentionTime = cfg.retention.time;
      extraFlags = [ "--storage.tsdb.retention.size=${cfg.retention.size}" ];
      globalConfig = {
        scrape_interval = cfg.interval;
        evaluation_interval = cfg.interval;
      };

      scrapeConfigs = [
        {
          job_name = "prometheus";
          static_configs = [ (target config.networking.hostName "127.0.0.1:${toString cfg.port}") ];
        }
        {
          job_name = "node";
          static_configs = nixosNodes ++ serviceTargets "node-exporter";
        }
      ] ++ optional pve.enable {
        # /pve?target=<Proxmox host>: the exporter on this host asks that
        # host's API. Labelled with its hosts.nix name, e.g. "proxmox".
        job_name = "pve";
        metrics_path = "/pve";
        params = {
          target = [ hosts.${pve.target}.ip ];
          module = [ "default" ];
          cluster = [ "1" ];
          node = [ "1" ];
        };
        static_configs = [ (target pve.target "127.0.0.1:${toString pve.port}") ];
      } ++ optional gatus.enable {
        job_name = "gatus";
        static_configs = [ (target config.networking.hostName "127.0.0.1:${toString gatus.port}") ];
      };
    };

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [ cfg.port ];
  };
}
