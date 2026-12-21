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
      default = 80;
      description = "Port ntfy listens on, on all interfaces (clients connect directly).";
    };

    baseUrl = mkOption {
      type = types.str;
      example = "https://ntfy.house-internal.duckdns.org";
      description = "Public URL clients use, as served by the reverse proxy.";
    };

    defaultAccess = mkOption {
      type = types.enum [
        "read-write"
        "read-only"
        "write-only"
        "deny-all"
      ];
      default = "deny-all";
      description = ''
        Access for anyone not logged in. "read-write" means no logins at all:
        only for a server reachable from the LAN and VPN, never the internet.
      '';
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

    access = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "phone:homelab:ro"
        "tiny:homelab:wo"
      ];
      description = ''
        Declarative access rules, "user:topic:permission" (rw, ro, wo, deny).
        Not secret, so they live in Nix. Admin users need no rules. Only
        applied once environmentFile provides the users they refer to.
      '';
    };

    environmentFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = "/var/lib/colmena-keys/ntfy-auth";
      description = ''
        Secret env file with the declarative users and tokens, e.g. uploaded
        by Colmena's deployment.keys (never a file in the Nix store):
          NTFY_AUTH_USERS=luke:<bcrypt>:admin,phone:<bcrypt>:user
          NTFY_AUTH_TOKENS=tiny:<tk_...>:Tiny alerts
        Make hashes with `ntfy user hash`, tokens with `ntfy token generate`.
      '';
    };

    smtp = {
      enable = mkEnableOption ''
        ntfy's built-in mail receiver: an email to <topic>@<domain> is
        published to that topic (e.g. OMV's notifications). Plain SMTP, no
        TLS or login, so LAN only'';

      port = mkOption {
        type = types.port;
        default = 25;
        description = "Port the mail receiver listens on.";
      };

      domain = mkOption {
        type = types.str;
        example = "ntfy.home.arpa";
        description = ''
          Domain of the recipient addresses (<topic>@<domain>). Senders only
          need this host's IP as their SMTP server; no DNS record is needed.
        '';
      };
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  # Users, tokens and access rules are declarative: users and tokens come from
  # environmentFile (secret), access rules from `access`. Anything added with
  # `ntfy user add` on the host still works alongside them.
  config = mkIf cfg.enable {
    services.ntfy-sh = {
      enable = true;
      environmentFile = cfg.environmentFile;
      settings = {
        base-url = cfg.baseUrl;
        listen-http = ":${toString cfg.port}";
        behind-proxy = cfg.behindProxy;
        auth-default-access = cfg.defaultAccess;
      }
      // optionalAttrs (cfg.upstreamBaseUrl != null) { upstream-base-url = cfg.upstreamBaseUrl; }
      // optionalAttrs (cfg.environmentFile != null && cfg.access != [ ]) { auth-access = cfg.access; }
      // optionalAttrs cfg.smtp.enable {
        smtp-server-listen = ":${toString cfg.smtp.port}";
        smtp-server-domain = cfg.smtp.domain;
      };
    };

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall (
      [ cfg.port ] ++ optional cfg.smtp.enable cfg.smtp.port
    );
  };
}
