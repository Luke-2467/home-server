# Shared by both Caddy hosts, caddy-internal (CT 126) and caddy-external
# (CT 127), which replace the single Caddy on CT 105.
#
# Secrets (sops-nix) come from the shared file ./secrets.yaml, written once
# for both hosts:
#   duckdns_api_token  both hosts (DNS-01 certificates)
#   crowdsec_api_key   only hosts with fleet.apps.caddy.crowdsec.enable
# Each host decrypts them at activation with its own SSH host key, so its age
# key must be in .sops.yaml for that file (see README, Secrets).
{ config, lib, ... }:
let
  crowdsec = config.fleet.apps.caddy.crowdsec.enable;
  inherit (config.sops) placeholder;
in
{
  sops.secrets = {
    duckdns_api_token.sopsFile = ./secrets.yaml;
    crowdsec_api_key = lib.mkIf crowdsec { sopsFile = ./secrets.yaml; };
  };

  # Caddy reads them as {$DUCKDNS_API_TOKEN} and {$CROWDSEC_API_KEY}. The file
  # is written to /run/secrets/rendered/ at activation (root only; systemd
  # reads EnvironmentFile as root), never to the Nix store.
  sops.templates."caddy.env" = {
    content = ''
      DUCKDNS_API_TOKEN=${placeholder.duckdns_api_token}
    '' + lib.optionalString crowdsec ''
      CROWDSEC_API_KEY=${placeholder.crowdsec_api_key}
    '';
    restartUnits = [ "caddy.service" ];
  };

  fleet.apps.caddy = {
    enable = true;
    # As on CT 105 (its HTTP_PORT): plain HTTP, only for redirects to HTTPS.
    # Certificates use DNS-01, so port 80 isn't needed.
    httpPort = 1999;
    environmentFile = config.sops.templates."caddy.env".path;
  };
}
