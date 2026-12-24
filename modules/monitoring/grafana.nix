# Grafana (fleet.monitoring.grafana): graphs of what Prometheus collects.
#
# Everything is declared: the Prometheus data source and the dashboards
# below are provisioned from Nix (edits made in the web UI to them can't be
# saved; save a copy instead). Users and other settings live in Grafana's
# own database.
#
# Secrets: before Grafana's first start the CT makes a random admin password
# and secret key (never in the public repo or the Nix store), handed to
# Grafana as systemd credentials. The admin password only sets the first
# login; change it in the web UI afterwards. Read it with:
#   sudo cat /var/lib/grafana-secrets/admin-password      (user: admin)
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.fleet.monitoring.grafana;
  prometheus = config.fleet.monitoring.prometheus;

  secretsDir = "/var/lib/grafana-secrets";
  credential = name: "$__file{/run/credentials/grafana.service/${name}}";

  # Dashboards, pinned by hash. Node Exporter Full and Gatus pick their data
  # source from a drop-down, which defaults to the provisioned Prometheus one.
  dashboards = pkgs.linkFarm "fleet-grafana-dashboards" [
    {
      # Node Exporter Full: every host's CPU, memory, disks, temperatures.
      name = "node-exporter-full.json";
      path = pkgs.fetchurl {
        url = "https://grafana.com/api/dashboards/1860/revisions/46/download";
        hash = "sha256-5Y3cXcU11MkB+U2pZIvD49Wue2946Y4YW86LKJlhzqM=";
      };
    }
    {
      # Proxmox via Prometheus: the host, every guest and the storage pools.
      # Made for prometheus-pve-exporter (fleet.monitoring.pveExporter); its
      # metric names differ from other Proxmox exporters', so dashboards for
      # those (e.g. 24550) show nothing. It names its data source with the
      # import placeholder ${DS_PROMETHEUS}, which file provisioning doesn't
      # fill in, so it's replaced with the provisioned data source's uid.
      name = "proxmox-via-prometheus.json";
      path = pkgs.runCommand "proxmox-via-prometheus.json" {
        src = pkgs.fetchurl {
          url = "https://grafana.com/api/dashboards/10347/revisions/5/download";
          hash = "sha256-rHtSUxuvD9ZWO4QZdC2AtzhDmtXbaBmqLLt7EcaFjv8=";
        };
      } ''
        sed 's/''${DS_PROMETHEUS}/prometheus/g' "$src" > "$out"
      '';
    }
    {
      # Gatus's own dashboard: uptime and response times per check.
      name = "gatus.json";
      path = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/TwiN/gatus/v5.38.0/.examples/docker-compose-grafana-prometheus/grafana/provisioning/dashboards/gatus.json";
        hash = "sha256-qXo73c9rR30nxjnnkh3e7gd3GKkMi0kaVxJFBHCDq1o=";
      };
    }
  ];
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.monitoring.grafana = {
    enable = mkEnableOption "Grafana, with this host's Prometheus as its data source";

    port = mkOption {
      type = types.port;
      default = 3000;
      description = "Port Grafana listens on, on all interfaces.";
    };

    rootUrl = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "https://grafana.house-internal.duckdns.org";
      description = "Address users open it at, if behind a reverse proxy (for links in alerts). Null: Grafana's default.";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = true;
      description = "Open the port to the LAN.";
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  config = mkIf cfg.enable {
    assertions = [{
      assertion = prometheus.enable;
      message = "fleet.monitoring.grafana reads this host's Prometheus: enable fleet.monitoring.prometheus too.";
    }];

    # The admin password and secret key, made once on the CT.
    systemd.services.grafana-secrets = {
      description = "Make Grafana's admin password and secret key if they don't exist";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
      };
      script = ''
        mkdir -p ${secretsDir}
        for name in admin-password secret-key; do
          if [ ! -s ${secretsDir}/$name ]; then
            head -c 32 /dev/urandom | ${pkgs.coreutils}/bin/base64 | tr -d '/+=' > ${secretsDir}/$name.new
            mv ${secretsDir}/$name.new ${secretsDir}/$name
          fi
        done
      '';
    };

    systemd.services.grafana = {
      requires = [ "grafana-secrets.service" ];
      after = [ "grafana-secrets.service" ];
      serviceConfig.LoadCredential = [
        "admin-password:${secretsDir}/admin-password"
        "secret-key:${secretsDir}/secret-key"
      ];
    };

    services.grafana = {
      enable = true;
      settings = {
        server = {
          http_addr = "0.0.0.0";
          http_port = cfg.port;
        } // optionalAttrs (cfg.rootUrl != null) { root_url = cfg.rootUrl; };
        security = {
          admin_password = credential "admin-password";
          secret_key = credential "secret-key";
        };
        analytics = {
          reporting_enabled = false;
          check_for_updates = false; # updates come with flake.lock
          check_for_plugin_updates = false;
        };
      };

      provision = {
        enable = true;
        datasources.settings = {
          apiVersion = 1;
          datasources = [{
            name = "Prometheus";
            type = "prometheus";
            uid = "prometheus";
            url = "http://127.0.0.1:${toString prometheus.port}";
            isDefault = true;
            editable = false;
          }];
        };
        dashboards.settings = {
          apiVersion = 1;
          providers = [{
            name = "fleet";
            allowUiUpdates = false;
            options.path = dashboards;
          }];
        };
      };
    };

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [ cfg.port ];
  };
}
