# CT 127 (proposed): the internet-facing Caddy. Replaces the external half of
# CT 105's Caddyfile: Jellyfin at house-private.duckdns.org (:443 and :2000),
# behind CrowdSec and an Australia-only geo-block for non-LAN clients.
{ config, hosts, ... }:
let
  cfg = config.fleet.apps.caddy;
  service = import ../../lib/service.nix hosts;
  jellyfin = (service "jellyfin.jellyfin").address;
  lan = "192.168.1.0/24";

  # Pass the real client to Jellyfin.
  proxyJellyfin = ''
    reverse_proxy ${jellyfin} {
      header_up X-Real-IP {remote_host}
      header_up X-Forwarded-For {remote_host}
      header_up X-Forwarded-Proto {scheme}
      header_up X-Forwarded-Host {host}
    }
  '';
in
{
  imports = [ ../common.nix ../shared/caddy.nix ];

  fleet.apps.caddy = {
    extraPorts = [ 2000 ];

    crowdsec = {
      enable = true;
      apiUrl = "http://${(service "crowdsec.lapi").address}";
    };

    extraConfig = ''
      house-private.duckdns.org:${toString cfg.httpsPort}, house-private.duckdns.org:2000 {
        import tls_duckdns

        header {
          X-Frame-Options "SAMEORIGIN"
          X-Content-Type-Options "nosniff"
          X-XSS-Protection "1; mode=block"
          Referrer-Policy "strict-origin-when-cross-origin"
          # Off on CT 105 because it caused problems:
          # Content-Security-Policy "default-src 'self'"
          -Server
        }

        log {
          output file /var/log/caddy/jellyfin-access.log
          format json
        }

        handle /media/* {
          # LAN clients go straight through.
          @local remote_ip ${lan}
          handle @local {
            ${proxyJellyfin}
          }

          # Everyone else: CrowdSec, then Australia only, then Jellyfin.
          handle {
            route {
              crowdsec
            }
            @blocked {
              not maxmind_geolocation {
                db_path ${cfg.geoipDatabase}
                allow_countries AU
              }
            }
            respond @blocked "Forbidden" 403

            ${proxyJellyfin}
          }
        }
      }
    '';
  };

  system.stateVersion = "27.05";
}
