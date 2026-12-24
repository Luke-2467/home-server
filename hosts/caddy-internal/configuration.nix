# CT 126 (proposed): Caddy for the LAN sites, <name>.house-internal.duckdns.org.
# Replaces the internal half of CT 105's Caddyfile. Each site names a service
# from hosts.nix ("<host>.<service>"), which gives its IP and port.
{ hosts, ... }:
{
  imports = [
    ../common.nix
    ../shared/caddy.nix
  ];

  fleet.apps.caddy = {
    domain = "house-internal.duckdns.org";

    proxies = {
      # Media
      jellyfin = "jellyfin.jellyfin";
      seerr = "mediaserver.seerr";
      qbittorrent = "mediaserver.qbittorrent";
      radarr = "mediaserver.radarr";
      sonarr = "mediaserver.sonarr";
      lidarr = "mediaserver.lidarr";
      prowlarr = "mediaserver.prowlarr";

      # Infrastructure
      router = "router.web";
      proxmox = "proxmox.web";
      dns1 = "technitium.web";
      dns2 = "technitium2.web";
      omv = "nas.web";

      # Vaultwarden, only from the WireGuard VPN (PiVPN NATs its clients to
      # its own IP); other clients have the connection dropped.
      bitwarden = {
        service = "vaultwarden.web";
        allowFrom = [ hosts.pivpn.ip ];
      };
      # Monitoring
      grafana = "monitoring.grafana";
    };
  };

  system.stateVersion = "27.05";
}
