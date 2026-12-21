# CT 123 (proposed): self-hosted ntfy push notifications, LAN and VPN only.
{ config, lib, host, ... }:
let
  # Encrypted users and tokens for when logins are turned on (see README).
  # Not created yet; everything below that uses it is skipped until it exists.
  authSecret = ../../secrets/ntfy-auth.env.age;
  haveAuth = builtins.pathExists authSecret;
  keyDir = "/var/lib/colmena-keys"; # on disk, so it survives Tiny's reboots
in
{
  # ============================================================================
  # IMPORTS
  # ============================================================================

  imports = [ ../common.nix ];

  # ============================================================================
  # SECRETS
  # ============================================================================

  # Colmena decrypts it on the deploying machine (the hub's ~/.ssh/colmena, or
  # AGE_IDENTITY=~/.ssh/surface on the Surface) and uploads it before activation.
  deployment.keys.ntfy-auth = lib.mkIf haveAuth {
    keyCommand = [
      "sh"
      "-c"
      ''exec age -d -i "''${AGE_IDENTITY:-$HOME/.ssh/colmena}" "$0"''
      "${authSecret}"
    ];
    destDir = keyDir;
    user = "root";
    group = "root";
    permissions = "0400";
  };

  # ============================================================================
  # SERVICES
  # ============================================================================

  # FOR NOW: no logins. Anyone on the LAN or PiVPN can publish and subscribe,
  # so it must not get a public Caddy site. Use a hard-to-guess topic name
  # (kept out of this public repo; ntfy creates topics on first use).
  #
  # To turn logins on later: create secrets/ntfy-auth.env.age (see README),
  # set defaultAccess = "deny-all", and add access rules such as
  #   access = [ "phone:<topic>:ro" "tiny:<topic>:wo" ];
  # The secret's environmentFile is wired up below and used once it exists.
  fleet.apps.ntfy = {
    enable = true;
    defaultAccess = "read-write";
    baseUrl = "http://${host.ip}:${toString config.fleet.apps.ntfy.port}";
    behindProxy = false; # clients connect directly, not through Caddy

    # Mail to <topic>@ntfy.home.arpa (SMTP to this host, port 25) becomes a
    # notification. Used by OMV's email notifications.
    smtp = {
      enable = true;
      domain = "ntfy.home.arpa";
    };
    environmentFile = lib.mkIf haveAuth "${keyDir}/ntfy-auth";
  };

  # ============================================================================
  # SYSTEM
  # ============================================================================

  system.stateVersion = "27.05";
}
