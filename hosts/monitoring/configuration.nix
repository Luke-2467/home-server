# CT 128 (proposed): Prometheus, Grafana and Gatus in one CT. They're
# separate modules, so any of them can move to its own CT later.
#
# They all stop when Tiny does, so nothing here can report Tiny itself being
# down (optional fix: a Gatus on the NAS, see README, Monitoring).
{ ... }:
{
  # ============================================================================
  # IMPORTS
  # ============================================================================

  imports = [ ../common.nix ];

  # ============================================================================
  # SERVICES
  # ============================================================================

  # Scrapes every host from hosts.nix: the NixOS hosts' node exporters, and
  # the node, SMART and Proxmox exporters on Tiny.
  fleet.monitoring.prometheus.enable = true;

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
