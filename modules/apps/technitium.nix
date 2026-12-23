# Technitium DNS Server (fleet.apps.technitium), with the home.arpa zone
# built from hosts.nix.
#
# nixpkgs' services.technitium-dns-server only runs the server. Technitium
# keeps its config in binary files, so Nix can't write them directly; this
# module sets what it can:
#   - on first start (no config yet): the admin password, domain and web port,
#     read by Technitium from DNS_SERVER_* environment variables
#   - on every deploy, through Technitium's HTTP API
#     (technitium-dns-server-sync.service): `settings` (any of Technitium's
#     own settings, by their API names); `apps` (DNS apps installed from the
#     DNS App Store, with their config); then the zone, with an A record (plus
#     PTR) for every host and a CNAME for every alias; `overrides` (names
#     answered locally, like AdGuard's DNS rewrites); `blockedDomains` and
#     `allowedDomains` (custom block and allow rules)
# Records are added and updated, never deleted: remove old ones in the web UI.
#
# Admin password: by default the CT makes a random one before Technitium's
# first start (never admin/admin, never in the public repo or the Nix store).
# Read it with: sudo cat /var/lib/technitium-admin-password
{ config, lib, pkgs, hosts, ... }:
let
  cfg = config.fleet.apps.technitium;
  inherit (lib) mkEnableOption mkIf mkOption types;

  # Made on the CT by technitium-dns-server-password.service when missing.
  generatedPasswordFile = "/var/lib/technitium-admin-password";
  generatePassword = cfg.adminPasswordFile == generatedPasswordFile;

  # Every hosts.nix entry with an IP, and its aliases.
  hostsWithIp = lib.filterAttrs (_: host: (host.ip or null) != null) hosts;
  hostRecords = lib.mapAttrs (_: host: host.ip) hostsWithIp;
  hostAliases = lib.listToAttrs (lib.concatLists (lib.mapAttrsToList
    (name: host: map (alias: lib.nameValuePair alias name) (host.aliases or [ ]))
    hostsWithIp));

  # A Nix value as Technitium's API wants it: lists comma-separated.
  toFormValue = value:
    if builtins.isList value then lib.concatStringsSep "," (map toString value)
    else if builtins.isBool value then lib.boolToString value
    else toString value;

  # Read by the sync script.
  syncSettings = pkgs.writeText "technitium-sync.json" (builtins.toJSON {
    settings = lib.mapAttrs (_: toFormValue) cfg.settings;
    apps = lib.mapAttrs (_: app: { inherit (app) config; }) cfg.apps;
    zone = cfg.zone.name;
    inherit (cfg.zone) records aliases;
    inherit (cfg) overrides blockedDomains allowedDomains;
  });

  syncScript = pkgs.writeShellApplication {
    name = "technitium-dns-server-sync";
    runtimeInputs = [ pkgs.curl pkgs.jq ];
    text = ''
      api="http://127.0.0.1:${toString cfg.webPort}/api"
      sync=${syncSettings}

      # call <endpoint> [form fields...]: POST, fail unless status is "ok".
      call() {
        local endpoint=$1
        shift
        local args=()
        for field in "$@"; do args+=(--data-urlencode "$field"); done
        response=$(curl -sS --fail "$api/$endpoint" "''${args[@]}")
        if [ "$(jq -r .status <<<"$response")" != ok ]; then
          echo "$endpoint: $(jq -r '.errorMessage // .status' <<<"$response")" >&2
          return 1
        fi
      }

      # Wait for the web service (up to 60 s).
      for _ in $(seq 60); do
        curl -s -o /dev/null "$api/user/session/get" && break
        sleep 1
      done

      # First line only, as Technitium reads it; sent on stdin so it never
      # appears in the process list.
      IFS= read -r password < ${cfg.adminPasswordFile} || true
      response=$(printf '%s' "$password" | curl -sS --fail "$api/user/login" \
        --data-urlencode user=admin \
        --data-urlencode pass@-)
      unset password
      token=$(jq -r '.token // empty' <<<"$response")
      if [ -z "$token" ]; then
        echo "login failed: $(jq -r '.errorMessage // .status' <<<"$response")" >&2
        exit 1
      fi
      trap 'curl -s -o /dev/null "$api/user/logout" --data-urlencode "token=$token"' EXIT

      # Settings: one settings/set call with every field.
      mapfile -t fields < <(jq -r '.settings | to_entries[] | "\(.key)=\(.value)"' "$sync")
      if [ "''${#fields[@]}" -gt 0 ]; then
        # Block lists only download on Technitium's update interval, so fetch
        # them now if the list is changing.
        wanted=$(jq -r '.settings.blockListUrls // empty' "$sync")
        current=$(curl -sS --fail "$api/settings/get" --data-urlencode "token=$token" |
          jq -r '(.response.blockListUrls // []) | join(",")')
        call settings/set "token=$token" "''${fields[@]}"
        echo "settings: $(jq -r '.settings | keys | join(", ")' "$sync")"
        if [ -n "$wanted" ] && [ "$wanted" != "$current" ]; then
          call settings/forceUpdateBlockLists "token=$token"
          echo "block lists changed: downloading them now"
        fi
      fi

      # Apps: install each one that isn't installed yet from the DNS App Store
      # (the store gives the version made for this server; Technitium updates
      # installed apps itself), then merge `config` into the app's config.
      mapfile -t apps < <(jq -r '.apps | keys[]' "$sync")
      if [ "''${#apps[@]}" -gt 0 ]; then
        installed=$(curl -sS --fail "$api/apps/list" --data-urlencode "token=$token")
        store=""
        for app in "''${apps[@]}"; do
          if ! jq -e --arg name "$app" '.response.apps[] | select(.name == $name)' <<<"$installed" >/dev/null; then
            if [ -z "$store" ]; then
              store=$(curl -sS --fail "$api/apps/listStoreApps" --data-urlencode "token=$token")
            fi
            url=$(jq -r --arg name "$app" '.response.storeApps[] | select(.name == $name) | .url' <<<"$store")
            if [ -z "$url" ]; then
              echo "app $app: not in the DNS App Store" >&2
              exit 1
            fi
            call apps/downloadAndInstall "token=$token" "name=$app" "url=$url"
            echo "app $app: installed from $url"
          fi

          wanted=$(jq -c --arg name "$app" '.apps[$name].config // empty' "$sync")
          if [ -n "$wanted" ]; then
            current=$(curl -sS --fail "$api/apps/config/get" --data-urlencode "token=$token" \
              --data-urlencode "name=$app" | jq -c '.response.config // "{}" | fromjson')
            merged=$(jq -n --argjson current "$current" --argjson wanted "$wanted" '$current * $wanted')
            if [ "$(jq -S . <<<"$merged")" != "$(jq -S . <<<"$current")" ]; then
              call apps/config/set "token=$token" "name=$app" "config=$(jq . <<<"$merged")"
              echo "app $app: config set ($(jq -r 'keys | join(", ")' <<<"$wanted"))"
            fi
          fi
        done
      fi

      zone=$(jq -r .zone "$sync")
      if ! call zones/create "token=$token" "zone=$zone" type=Primary 2>/tmp/zone-create.err; then
        grep -q "already exists" /tmp/zone-create.err || { cat /tmp/zone-create.err >&2; exit 1; }
      fi

      jq -r '.records | to_entries[] | "\(.key) \(.value)"' "$sync" |
        while read -r name ip; do
          call zones/records/add "token=$token" "zone=$zone" "domain=$name.$zone" \
            type=A "ipAddress=$ip" overwrite=true ptr=true createPtrZone=true
        done

      jq -r '.aliases | to_entries[] | "\(.key) \(.value)"' "$sync" |
        while read -r alias target; do
          call zones/records/add "token=$token" "zone=$zone" "domain=$alias.$zone" \
            type=CNAME "cname=$target.$zone" overwrite=true
        done

      echo "zone $zone: $(jq '.records | length' "$sync") A records, $(jq '.aliases | length' "$sync") CNAMEs"

      # Overrides: a Forwarder zone per name, forwarding to this server's own
      # resolver, with an A record at the name itself. So the name gets the
      # local address and every other name under it resolves as usual (as
      # AdGuard's rewrites do; a Primary zone would hide its subdomains).
      jq -r '.overrides | to_entries[] | "\(.key) \(.value)"' "$sync" |
        while read -r name ip; do
          if ! call zones/create "token=$token" "zone=$name" type=Forwarder \
            initializeForwarder=true forwarder=this-server protocol=Udp \
            dnssecValidation=true 2>/tmp/override-create.err; then
            grep -q "already exists" /tmp/override-create.err || { cat /tmp/override-create.err >&2; exit 1; }
          fi
          call zones/records/add "token=$token" "zone=$name" "domain=$name" \
            type=A "ipAddress=$ip" overwrite=true
        done

      # Custom rules: blocked and allowed domains (each covers its subdomains;
      # allowed wins over the block lists).
      jq -r '.blockedDomains[]' "$sync" | while read -r domain; do
        call blocked/add "token=$token" "domain=$domain"
      done
      jq -r '.allowedDomains[]' "$sync" | while read -r domain; do
        call allowed/add "token=$token" "domain=$domain"
      done

      echo "overrides: $(jq '.overrides | length' "$sync"), blocked: $(jq '.blockedDomains | length' "$sync"), allowed: $(jq '.allowedDomains | length' "$sync")"
    '';
  };
in
{
  options.fleet.apps.technitium = {
    enable = mkEnableOption "Technitium DNS Server";

    webPort = mkOption {
      type = types.port;
      default = 5380;
      description = "Port of the web UI and HTTP API (Technitium's default). Set on first start only.";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = true;
      description = "Open DNS (53, TCP and UDP) and the web UI port.";
    };

    domain = mkOption {
      type = types.str;
      default = "${config.networking.hostName}.${cfg.zone.name}";
      defaultText = "<hostName>.<zone.name>";
      description = "The server's own domain name (first start only).";
    };

    adminPasswordFile = mkOption {
      type = types.str;
      default = generatedPasswordFile;
      example = "/var/lib/colmena-keys/technitium-admin";
      description = ''
        File with the password of Technitium's `admin` user (first line). Used
        as the admin password on first start, and by the sync service to log
        in. The default is a random password the CT makes for itself before
        the first start. To keep it in Vaultwarden instead, make an age secret,
        deploy it as a Colmena key and point this at it (never a Nix path: the
        store is world-readable). Either way it only takes effect on first
        start: to change it later, change it in the web UI and in the file
        together, or the sync service can't log in.
      '';
    };

    settings = mkOption {
      type = with types; attrsOf (oneOf [ str int bool (listOf str) ]);
      default = { };
      example = lib.literalExpression ''
        {
          forwarders = [ hosts.unbound.ip ];
          recursion = "Allow";
          enableBlocking = true;
          blockListUrls = [ "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts" ];
        }
      '';
      description = ''
        Technitium settings, by the names of its API (`/api/settings/set`;
        the web UI's Settings page has the same ones). Lists become comma
        separated, booleans true/false. Sent on every deploy, so they win over
        changes made in the web UI; settings not listed here are left alone.
        When `blockListUrls` changes, the lists are downloaded straight away.
      '';
    };

    apps = mkOption {
      type = types.attrsOf (types.submodule {
        options.config = mkOption {
          type = types.nullOr (pkgs.formats.json { }).type;
          default = null;
          description = ''
            Keys to set in the app's `dnsApp.config` (its Config button in the
            web UI). Merged into the app's current config on every deploy, so
            keys not given keep the app's defaults or what was set in the web
            UI. `null` leaves the config alone.
          '';
        };
      });
      default = { };
      example = lib.literalExpression ''
        { "Query Logs (Sqlite)".config = { maxLogDays = 30; maxLogRecords = 0; }; }
      '';
      description = ''
        DNS apps, by their name in the DNS App Store (the web UI's Apps >
        App Store). Each is installed on deploy if it isn't already, at the
        version the store gives for this server. Technitium keeps installed
        apps updated itself. Never uninstalled: remove old ones in the web UI.
      '';
    };

    overrides = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = lib.literalExpression ''{ "house-internal.duckdns.org" = hosts.caddy.ip; }'';
      description = ''
        Names answered with a local IPv4 address instead of their public one,
        like AdGuard's DNS rewrites: name to address. Only the name itself is
        overridden; other names under it resolve as usual. Added or updated
        on every deploy, never deleted (remove old ones in the web UI).
      '';
    };

    blockedDomains = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "flowplayer.com" ];
      description = "Domains always blocked (with their subdomains). Added on every deploy, never removed.";
    };

    allowedDomains = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "pubads.g.doubleclick.net" ];
      description = "Domains never blocked, even if a block list has them (with their subdomains). Added on every deploy, never removed.";
    };

    zone = {
      name = mkOption {
        type = types.str;
        default = "home.arpa";
        description = "Primary zone to create and fill.";
      };

      records = mkOption {
        type = types.attrsOf types.str;
        default = hostRecords;
        defaultText = "every hosts.nix entry with an ip";
        description = "A records, name to IPv4 address. Each also gets a PTR record.";
      };

      aliases = mkOption {
        type = types.attrsOf types.str;
        default = hostAliases;
        defaultText = "the aliases of hosts.nix entries";
        description = "CNAME records, alias to a name in `records`.";
      };
    };
  };

  config = mkIf cfg.enable {
    services.technitium-dns-server.enable = true;

    systemd.services.technitium-dns-server = {
      environment = {
        DNS_SERVER_DOMAIN = cfg.domain;
        DNS_SERVER_WEB_SERVICE_HTTP_PORT = toString cfg.webPort;
        # The service runs as a dynamic user, so it gets the root-only file
        # through a systemd credential. If the file is missing the service
        # doesn't start, so it can never come up with admin/admin.
        DNS_SERVER_ADMIN_PASSWORD_FILE = "%d/admin-password";
      };
      serviceConfig.LoadCredential = [ "admin-password:${cfg.adminPasswordFile}" ];
      requires = lib.optional generatePassword "technitium-dns-server-password.service";
      after = lib.optional generatePassword "technitium-dns-server-password.service";
    };

    systemd.services.technitium-dns-server-password = mkIf generatePassword {
      description = "Make Technitium's admin password if it doesn't exist";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
      };
      script = ''
        if [ ! -s ${generatedPasswordFile} ]; then
          head -c 24 /dev/urandom | ${pkgs.coreutils}/bin/base64 | tr -d '/+=' > ${generatedPasswordFile}.new
          mv ${generatedPasswordFile}.new ${generatedPasswordFile}
        fi
      '';
    };

    systemd.services.technitium-dns-server-sync = {
      description = "Apply settings and the ${cfg.zone.name} zone to Technitium";
      wantedBy = [ "multi-user.target" ];
      requires = [ "technitium-dns-server.service" ];
      after = [ "technitium-dns-server.service" ];
      serviceConfig = {
        Type = "oneshot";
        # Not RemainAfterExit: the unit goes inactive once done, and every
        # deploy (switch-to-configuration starts multi-user.target again)
        # starts it again, even with no changes. So anything deleted by hand
        # in the web UI (a zone, record or setting it manages) comes back on
        # the next deploy, as well as at boot.
        RemainAfterExit = false;
        ExecStart = "${syncScript}/bin/technitium-dns-server-sync";
        PrivateTmp = true;
      };
    };

    # systemd-resolved's stub listener holds port 53 on 127.0.0.53. Turn it off
    # and use resolved's upstream list as resolv.conf instead (what Technitium's
    # own Linux installer does), so this host doesn't depend on itself for DNS.
    services.resolved.settings.Resolve.DNSStubListener = false;
    environment.etc."resolv.conf".source = lib.mkForce "/run/systemd/resolve/resolv.conf";

    networking.firewall = mkIf cfg.openFirewall {
      allowedTCPPorts = [ 53 cfg.webPort ];
      allowedUDPPorts = [ 53 ];
    };
  };
}
