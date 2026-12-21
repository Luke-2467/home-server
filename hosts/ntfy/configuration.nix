# CT 123 (proposed): self-hosted ntfy push notifications, behind Caddy.
{ lib, ... }:
let
  # Encrypted users and tokens (see secrets/README). Until it exists, ntfy
  # runs with no users, so every topic is denied.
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

  warnings = lib.optional (!haveAuth) "secrets/ntfy-auth.env.age is missing: ntfy has no users yet.";

  # ============================================================================
  # SERVICES
  # ============================================================================

  fleet.apps.ntfy = {
    enable = true;
    baseUrl = "https://ntfy.house-internal.duckdns.org";

    # Users (in the secret): luke (admin, all topics), phone (user), tiny (user,
    # token only). Topic "homelab" is for alerts from Tiny, backups, Colmena.
    access = [
      "phone:homelab:ro" # the phone app subscribes, can't publish
      "tiny:homelab:wo" # Tiny's token publishes, can't read
    ];
    environmentFile = lib.mkIf haveAuth "${keyDir}/ntfy-auth";
  };

  # ============================================================================
  # SYSTEM
  # ============================================================================

  system.stateVersion = "27.05";
}
