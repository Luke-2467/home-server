# Caddy reverse proxy (fleet.apps.caddy), as on the old CT 105 but split over
# two hosts: caddy-internal (LAN sites) and caddy-external (internet-facing).
#
# Builds Caddy with the plugins CT 105's Caddyfile uses (DuckDNS DNS-01,
# CrowdSec bouncer, MaxMind-format geo matcher). Secrets come from an
# environment file (a sops-nix template, never the Nix store) and are read
# in the Caddyfile as {$DUCKDNS_API_TOKEN} and {$CROWDSEC_API_KEY}. Upstream
# IPs and ports come from the `services` of hosts.nix entries.
{ config, lib, pkgs, hosts, ... }:

with lib;

let
  cfg = config.fleet.apps.caddy;
  service = import ../../lib/service.nix;

  # Same plugin versions as CT 105's custom build (caddy build-info,
  # 2026-12-23). CT 105 also had caddy-l4 and caddy-ratelimit compiled in,
  # but its Caddyfile used neither, so they're left out.
  caddyWithPlugins = pkgs.caddy.withPlugins {
    plugins = [
      "github.com/caddy-dns/duckdns@v0.5.0"
      "github.com/hslatman/caddy-crowdsec-bouncer/http@v0.14.0"
      "github.com/porech/caddy-maxmind-geolocation@v1.0.3"
    ];
    # Covers Caddy's source too, so it changes whenever nixpkgs bumps Caddy.
    hash = "sha256-OJAvM+YSJVICUu6yFSiGdVeCz0otAczKkSuw6AxdieQ=";
    # nixpkgs' check looks each plugin up in the build info by module path, so
    # it can't find the CrowdSec bouncer's /http subpackage (its go.mod is at
    # the repo root). `caddy list-modules` shows all three are compiled in.
    doInstallCheck = false;
  };

  port = toString cfg.httpsPort;

  # One site block per entry in `proxies`, upstream from hosts.nix.
  mkProxy = name: p: let up = service hosts p.service; in ''
    ${name}.${cfg.domain}:${port} {
    ${optionalString (p.allowFrom != [ ]) ''
      @allowed remote_ip ${concatStringsSep " " p.allowFrom}
      handle @allowed {
    ''}
      reverse_proxy ${up.address}${optionalString up.https " {\n  transport http {\n    tls_insecure_skip_verify\n  }\n}"}
    ${optionalString (p.allowFrom != [ ]) ''
      }
      handle {
        # Drop the connection rather than answer 403: a 403 made the
        # Bitwarden app log out on home Wi-Fi without the VPN.
        abort
      }
    ''}
    }
  '';
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.apps.caddy = {
    enable = mkEnableOption "the Caddy reverse proxy";

    package = mkOption {
      type = types.package;
      default = caddyWithPlugins;
      defaultText = literalExpression "pkgs.caddy.withPlugins { duckdns crowdsec maxmind-geolocation }";
      description = "Caddy with the plugins the config needs.";
    };

    httpPort = mkOption {
      type = types.port;
      default = 80;
      description = "Port for plain HTTP (redirects to HTTPS).";
    };

    httpsPort = mkOption {
      type = types.port;
      default = 443;
      description = "Port every site is served on.";
    };

    extraPorts = mkOption {
      type = types.listOf types.port;
      default = [ ];
      example = [ 2000 ];
      description = "Other ports a site listens on, opened in the firewall (TCP and UDP).";
    };

    environmentFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = "/run/secrets/rendered/caddy.env";
      description = ''
        Secret env file, e.g. a sops-nix template (hosts/shared/caddy.nix;
        never a file in the Nix store):
          DUCKDNS_API_TOKEN=...   (both hosts)
          CROWDSEC_API_KEY=...    (only with crowdsec.enable)
      '';
    };

    domain = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "house-internal.duckdns.org";
      description = ''
        Domain the `proxies` sites are under (<name>.<domain>). One wildcard
        certificate *.<domain> is issued by DNS-01 and reused by every site
        (one TXT record, as DuckDNS allows only one per domain); names with no
        site get a 404.
      '';
    };

    proxies = mkOption {
      default = { };
      example = literalExpression ''
        {
          radarr = "mediaserver.radarr";
          bitwarden = { service = "vaultwarden.web"; allowFrom = [ hosts.pivpn.ip ]; };
        }
      '';
      description = ''
        Simple reverse proxies, <name>.<domain> -> a hosts.nix service, given
        as "<host>.<service>" (or { service = ...; allowFrom = ...; }). The IP
        and port come from hosts.nix; an `https = true` service is reached over
        HTTPS without checking its (self-signed) certificate.
      '';
      type = types.attrsOf (types.coercedTo types.str (service: { inherit service; }) (types.submodule {
        options = {
          service = mkOption {
            type = types.str;
            example = "mediaserver.radarr";
            description = "The hosts.nix service to proxy to, as <host>.<service>.";
          };
          allowFrom = mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = "If set, only these client IPs/ranges get through; for others the connection is dropped (abort).";
          };
        };
      }));
    };

    crowdsec = {
      enable = mkEnableOption "the CrowdSec bouncer (sites use it with `route { crowdsec }`)";
      apiUrl = mkOption {
        type = types.str;
        example = "http://crowdsec.home.arpa:8080";
        description = "CrowdSec LAPI URL. The key is {$CROWDSEC_API_KEY} from environmentFile.";
      };
    };

    geoipDatabase = mkOption {
      type = types.str;
      default = pkgs.dbip-country-lite.mmdb;
      defaultText = literalExpression "pkgs.dbip-country-lite.mmdb";
      description = ''
        Country database for the maxmind_geolocation matcher. Default: DB-IP's
        free Country Lite (CC BY 4.0, same MMDB format as MaxMind's GeoLite2,
        updated with flake.lock). CT 105 used MaxMind GeoLite2-Country, whose
        licence forbids putting it in this public repo.
      '';
    };

    extraConfig = mkOption {
      type = types.lines;
      default = "";
      description = ''
        Other site blocks, raw Caddyfile. The snippet (tls_duckdns) is
        available: `import tls_duckdns`.
      '';
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  config = mkIf cfg.enable {
    warnings = optional (cfg.environmentFile == null)
      "fleet.apps.caddy: no environmentFile, so DUCKDNS_API_TOKEN is unset and no certificates can be issued.";

    services.caddy = {
      enable = true;
      package = cfg.package;
      inherit (cfg) httpPort httpsPort environmentFile;

      # Caddy's own default (INFO, to the journal), as on CT 105. NixOS's
      # default is ERROR.
      logFormat = "level INFO";

      globalConfig = optionalString cfg.crowdsec.enable ''
        crowdsec {
          api_url ${cfg.crowdsec.apiUrl}
          api_key {$CROWDSEC_API_KEY}
          ticker_interval 15s
        }
      '';

      # Everything as raw site blocks (not services.caddy.virtualHosts, which
      # adds a per-site access log by default).
      extraConfig = ''
        (tls_duckdns) {
          tls {
            dns duckdns {$DUCKDNS_API_TOKEN}
          }
        }

        ${optionalString (cfg.domain != null) ''
          # One wildcard certificate for every <name>.${cfg.domain} site below.
          *.${cfg.domain}:${port} {
            import tls_duckdns
            respond 404
          }
        ''}
        ${concatStringsSep "\n" (mapAttrsToList mkProxy cfg.proxies)}
        ${cfg.extraConfig}
      '';
    };

    networking.firewall = {
      allowedTCPPorts = [ cfg.httpPort cfg.httpsPort ] ++ cfg.extraPorts;
      allowedUDPPorts = [ cfg.httpsPort ] ++ cfg.extraPorts; # HTTP/3
    };
  };
}
