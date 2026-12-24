# Alerts from Grafana (fleet.monitoring.grafana.alerts): rules on what
# Prometheus collects (disk, memory, temperature, SMART, failed services,
# exporters down), sent to ntfy. Everything is provisioned from Nix: the
# rules, the ntfy contact point and the notification policy (rules can't be
# edited in the web UI; change them here).
#
# Gatus covers "is it answering"; these cover "is it about to break".
#
# Each alert sends one notification when it fires, one when it clears, and a
# reminder every repeatInterval while it stays on. Rules whose query finds
# nothing count as OK (no "no data" alerts); a scrape that stops is caught by
# the "Exporter down" rule instead.
#
# ntfy: Grafana's webhook sends JSON, and ntfy's message templates (tpl=yes)
# turn its "title" and "message" fields into the notification.
{ config, lib, hosts, ... }:

with lib;

let
  cfg = config.fleet.monitoring.grafana.alerts;
  grafana = config.fleet.monitoring.grafana;
  service = import ../../lib/service.nix;
  t = cfg.thresholds;

  # One rule: query A (instant PromQL, one alert per series it returns),
  # then threshold C on it. `summary` is the notification's text per alert.
  mkRule = { uid, title, expr, op ? "gt", threshold, for, summary }: {
    inherit uid title for;
    condition = "C";
    data = [
      {
        refId = "A";
        datasourceUid = "prometheus";
        relativeTimeRange = { from = 600; to = 0; };
        model = {
          refId = "A";
          inherit expr;
          instant = true;
          range = false;
          intervalMs = 1000;
          maxDataPoints = 43200;
        };
      }
      {
        refId = "C";
        datasourceUid = "__expr__";
        model = {
          refId = "C";
          type = "threshold";
          expression = "A";
          datasource = { type = "__expr__"; uid = "__expr__"; };
          conditions = [{ evaluator = { type = op; params = [ threshold ]; }; }];
        };
      }
    ];
    noDataState = "OK";
    execErrState = "KeepLast"; # a failed query (e.g. Prometheus restarting) changes nothing
    labels.severity = "warning";
    annotations.summary = summary;
  };

  # Guest names (e.g. "PiVPN") from the Proxmox exporter, joined onto a
  # per-guest series by its id ("lxc/101").
  withName = expr: "(${expr}) * on(id) group_left(name) pve_guest_info";

  rules = [
    (mkRule {
      uid = "fleet-guest-disk";
      title = "Guest disk nearly full";
      expr = withName ''pve_disk_usage_bytes{id=~"lxc/.+"} / (pve_disk_size_bytes > 0)'';
      threshold = t.guestDisk;
      for = "10m";
      summary = "{{ $labels.name }} ({{ $labels.id }}): disk {{ humanizePercentage $values.A.Value }} full";
    })
    (mkRule {
      uid = "fleet-guest-memory";
      title = "Guest memory high";
      # Containers only: Proxmox's memory figure for a VM (qemu/...) counts the
      # guest's page cache as used, so it reads near 100% on a healthy VM.
      expr = withName ''(pve_memory_usage_bytes{id=~"lxc/.+"} / (pve_memory_size_bytes > 0)) and on(id) (pve_up == 1)'';
      threshold = t.guestMemory;
      for = "10m";
      summary = "{{ $labels.name }} ({{ $labels.id }}): memory {{ humanizePercentage $values.A.Value }} used";
    })
    (mkRule {
      uid = "fleet-storage-pool";
      title = "Storage pool filling";
      expr = ''pve_disk_usage_bytes{id=~"storage/.+"} / (pve_disk_size_bytes > 0)'';
      threshold = t.storagePool;
      for = "10m";
      summary = "{{ $labels.id }}: {{ humanizePercentage $values.A.Value }} full";
    })
    (mkRule {
      uid = "fleet-host-disk";
      title = "Host disk nearly full";
      # /nix/store is the root filesystem again on NixOS hosts.
      expr = ''1 - node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|squashfs|overlay|nsfs|fuse.*|devtmpfs|efivarfs", mountpoint!="/nix/store"} / node_filesystem_size_bytes'';
      threshold = t.hostDisk;
      for = "10m";
      summary = "{{ $labels.instance }} {{ $labels.mountpoint }}: {{ humanizePercentage $values.A.Value }} full";
    })
    (mkRule {
      uid = "fleet-nvme-temperature";
      title = "NVMe hot";
      # Only the Proxmox host's own exporter: every CT reports the same
      # sensors. temp1 is the drive's Composite reading, the one its warning
      # and critical limits refer to.
      expr = ''node_hwmon_temp_celsius{instance="${cfg.nvmeHost}", chip=~"nvme.*", sensor="temp1"}'';
      threshold = t.nvmeCelsius;
      for = "5m";
      summary = "{{ $labels.instance }} NVMe ({{ $labels.chip }}): {{ humanize $values.A.Value }} °C";
    })
    (mkRule {
      uid = "fleet-smart-pending";
      title = "SMART pending sectors growing";
      # Change over the last hour: fires once when the count goes up, clears
      # an hour later. The count itself (1 on sdb since 2026-12) isn't alerted.
      expr = "smartmon_current_pending_sector_raw_value - (smartmon_current_pending_sector_raw_value offset 1h)";
      threshold = 0;
      for = "0s";
      summary = "{{ $labels.instance }} {{ $labels.disk }}: pending sectors up by {{ humanize $values.A.Value }} in the last hour (the disk may be failing)";
    })
    (mkRule {
      uid = "fleet-failed-unit";
      title = "Failed service";
      expr = ''node_systemd_unit_state{state="failed"} == 1'';
      threshold = 0;
      for = "5m";
      summary = "{{ $labels.instance }}: {{ $labels.name }} has failed";
    })
    (mkRule {
      uid = "fleet-exporter-down";
      title = "Exporter down";
      expr = "up";
      op = "lt";
      threshold = 1;
      for = "5m";
      summary = "{{ $labels.instance }}: Prometheus can't scrape its {{ $labels.job }} exporter";
    })
  ];
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.monitoring.grafana.alerts = {
    ntfy = {
      url = mkOption {
        type = types.nullOr types.str;
        default = if hosts ? ntfy then "http://${(service hosts "ntfy.web").address}" else null;
        defaultText = literalExpression ''"http://<ntfy.web from hosts.nix>"'';
        description = "ntfy server alerts go to.";
      };
      topic = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "homelab";
        description = "ntfy topic for alerts. Null: no alert rules at all.";
      };
    };

    repeatInterval = mkOption {
      type = types.str;
      default = "12h";
      description = "How often a reminder is sent for an alert that is still firing.";
    };

    nvmeHost = mkOption {
      type = types.str;
      default = "proxmox";
      description = "hosts.nix name (Prometheus `instance`) whose NVMe temperature is watched.";
    };

    thresholds = {
      guestDisk = mkOption {
        type = types.float;
        default = 0.9;
        description = "A container's disk, as a fraction full.";
      };
      guestMemory = mkOption {
        type = types.float;
        default = 0.9;
        description = "A running container's memory, as a fraction used (for 10 minutes). VMs aren't checked.";
      };
      storagePool = mkOption {
        type = types.float;
        default = 0.85;
        description = "A Proxmox storage pool, as a fraction full.";
      };
      hostDisk = mkOption {
        type = types.float;
        default = 0.9;
        description = "A filesystem on a host with a node exporter, as a fraction full.";
      };
      nvmeCelsius = mkOption {
        type = types.number;
        default = 75;
        description = "NVMe Composite temperature in °C (for 5 minutes). The drive's own critical limit is 95.";
      };
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  config = mkIf (grafana.enable && cfg.ntfy.topic != null) {
    services.grafana.provision.alerting = {
      contactPoints.settings = {
        apiVersion = 1;
        contactPoints = [{
          orgId = 1;
          name = "ntfy";
          receivers = [{
            uid = "fleet-ntfy";
            type = "webhook";
            disableResolveMessage = false;
            settings = {
              # tpl=yes: ntfy fills title and message from the JSON's fields
              # ({{.title}}, {{.message}}, URL-encoded here).
              url = "${cfg.ntfy.url}/${cfg.ntfy.topic}?tpl=yes&t=%7B%7B.title%7D%7D&m=%7B%7B.message%7D%7D&p=4";
              httpMethod = "POST";
              title = ''{{ if eq .Status "firing" }}FIRING{{ else }}RESOLVED{{ end }}: {{ .CommonLabels.alertname }}'';
              message = ''{{ range .Alerts }}{{ if eq .Status "resolved" }}OK again: {{ end }}{{ .Annotations.summary }}
{{ end }}'';
            };
          }];
        }];
      };

      policies.settings = {
        apiVersion = 1;
        policies = [{
          orgId = 1;
          receiver = "ntfy";
          group_by = [ "grafana_folder" "alertname" ];
          group_wait = "30s";
          group_interval = "5m";
          repeat_interval = cfg.repeatInterval;
        }];
      };

      rules.settings = {
        apiVersion = 1;
        groups = [{
          orgId = 1;
          name = "fleet";
          folder = "Fleet";
          interval = "1m";
          inherit rules;
        }];
      };
    };
  };
}
