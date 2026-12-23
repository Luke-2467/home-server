# CT 123 (proposed): self-hosted ntfy push notifications, LAN and VPN only.
{ config, lib, host, ... }:
let
  # This host's own secrets (sops-nix): users and tokens for when logins are
  # turned on (see README). Not created yet; everything below that uses it is
  # skipped until it exists.
  secretsFile = ./secrets.yaml;
  haveAuth = builtins.pathExists secretsFile;
in
{
  # ============================================================================
  # IMPORTS
  # ============================================================================

  imports = [ ../common.nix ];

  # ============================================================================
  # SECRETS
  # ============================================================================

  # Decrypted on this host at activation with its SSH host key (its age key
  # must be in .sops.yaml's rule for this file), into an env file for ntfy.
  sops = lib.mkIf haveAuth {
    secrets.ntfy_auth_users.sopsFile = secretsFile;
    secrets.ntfy_auth_tokens.sopsFile = secretsFile;
    templates."ntfy-auth.env" = {
      content = ''
        NTFY_AUTH_USERS='${config.sops.placeholder.ntfy_auth_users}'
        NTFY_AUTH_TOKENS='${config.sops.placeholder.ntfy_auth_tokens}'
      '';
      restartUnits = [ "ntfy-sh.service" ];
    };
  };

  # ============================================================================
  # SERVICES
  # ============================================================================

  # FOR NOW: no logins. Anyone on the LAN or PiVPN can publish and subscribe,
  # so it must not get a public Caddy site. Use a hard-to-guess topic name
  # (kept out of this public repo; ntfy creates topics on first use).
  #
  # To turn logins on later: create hosts/ntfy/secrets.yaml (see README),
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
    environmentFile = lib.mkIf haveAuth config.sops.templates."ntfy-auth.env".path;
  };

  # ============================================================================
  # SYSTEM
  # ============================================================================

  system.stateVersion = "27.05";
}
