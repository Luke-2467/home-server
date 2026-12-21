{ config, lib, ... }:

with lib;

let
  cfg = config.fleet.apps.ntfy;
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.apps.ntfy = {
    enable = mkEnableOption "a self-hosted ntfy push notification server";

    port = mkOption {
      type = types.port;
      default = 2586;
      description = "Port ntfy listens on (all interfaces; Caddy proxies to it).";
    };

    baseUrl = mkOption {
      type = types.str;
      example = "https://ntfy.house-internal.duckdns.org";
      description = "Public URL clients use, as served by the reverse proxy.";
    };

    behindProxy = mkOption {
      type = types.bool;
      default = true;
      description = "Trust X-Forwarded-For from the reverse proxy (Caddy, CT 105).";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = true;
      description = "Open the port in the host firewall.";
    };

    upstreamBaseUrl = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "https://ntfy.sh";
      description = ''
        Upstream server for iOS push notifications. Only needed for iPhone
        clients; it sends a poll request (not the message) to that server.
      '';
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  # Users and topic access are managed on the host with `ntfy user add` and
  # `ntfy access` (stored in /var/lib/ntfy-sh/user.db), never in Nix.
  config = mkIf cfg.enable {
    services.ntfy-sh = {
      enable = true;
      settings = {
        base-url = cfg.baseUrl;
        listen-http = ":${toString cfg.port}";
        behind-proxy = cfg.behindProxy;
        auth-default-access = "deny-all";
      }
      // optionalAttrs (cfg.upstreamBaseUrl != null) { upstream-base-url = cfg.upstreamBaseUrl; };
    };

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [ cfg.port ];
  };
}
