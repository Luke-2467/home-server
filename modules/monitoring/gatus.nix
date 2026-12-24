# Gatus (fleet.monitoring.gatus): checks that each service answers, shows a
# status page, and alerts through ntfy when one stops.
#
# The checks come from hosts.nix, so a new service is checked without
# editing this file:
#   services  an HTTP(S) request to every hosts.nix service ("<host>.<service>"):
#             up if it connects and answers with any status below 500 (a login page or
#             401 counts as up). Self-signed HTTPS is accepted.
#   dns       a DNS query to each host tagged "dns"
#   ssh       a TCP connection to port 22 of every host, so each machine is
#             checked even with no web service (e.g. PiVPN), except hosts
#             with ssh = false in hosts.nix (no SSH server, or kept stopped).
#             Not ICMP ping: an unprivileged LXC can't allow ping for non-root
#             users, and Gatus runs as one.
# Hosts with ip = null or created = false are left out.
#
# If the Proxmox host this runs on goes down, Gatus goes with it and can't
# alert. Watching Tiny from outside (e.g. a Gatus on the NAS) is an optional
# later step: see README, Monitoring.
{ config, lib, hosts, ... }:

with lib;

let
  cfg = config.fleet.monitoring.gatus;
  service = import ../../lib/service.nix;
  self = config.networking.hostName;

  live = filterAttrs (_: host: (host.ip or null) != null && (host.created or true)) hosts;

  allServices = concatLists (mapAttrsToList
    (name: host: map (svc: "${name}.${svc}") (attrNames (host.services or { })))
    live);

  alerts = optional (cfg.ntfy.topic != null) { type = "ntfy"; };

  httpCheck = ref: let s = service hosts ref; in {
    name = s.name;
    group = s.hostName;
    url = if s.https then s.address else "http://${s.address}";
    interval = cfg.interval;
    # [CONNECTED] first: with no connection at all Gatus records status 0,
    # which "< 500" alone would count as up.
    conditions = [ "[CONNECTED] == true" "[STATUS] < 500" ];
    client.insecure = s.https;
    inherit alerts;
  };

  dnsCheck = name: {
    name = "dns";
    group = name;
    url = hosts.${name}.ip;
    interval = cfg.interval;
    dns = {
      query-name = cfg.dnsQuery;
      query-type = "A";
    };
    conditions = [ "[DNS_RCODE] == NOERROR" ];
    inherit alerts;
  };

  sshCheck = name: {
    name = "ssh";
    group = name;
    url = "tcp://${hosts.${name}.ip or (throw "fleet.monitoring.gatus.ssh: no host ${name} with an ip in hosts.nix")}:22";
    interval = cfg.interval;
    conditions = [ "[CONNECTED] == true" ];
    inherit alerts;
  };
in
{
  # ============================================================================
  # MODULE OPTIONS
  # ============================================================================

  options.fleet.monitoring.gatus = {
    enable = mkEnableOption "Gatus, checking the services in hosts.nix";

    port = mkOption {
      type = types.port;
      default = 8080;
      description = "Port of the status page (and /metrics, scraped by Prometheus).";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = true;
      description = "Open the status page to the LAN.";
    };

    interval = mkOption {
      type = types.str;
      default = "1m";
      description = "How often each check runs.";
    };

    services = mkOption {
      type = types.listOf types.str;
      default = filter (ref: ref != "${self}.gatus") allServices;
      defaultText = literalExpression ''every "<host>.<service>" in hosts.nix, except this Gatus'';
      description = "hosts.nix services to check over HTTP(S), as <host>.<service>.";
    };

    dns = mkOption {
      type = types.listOf types.str;
      default = attrNames (filterAttrs (_: host: elem "dns" (host.tags or [ ])) live);
      defaultText = literalExpression ''the hosts.nix hosts tagged "dns"'';
      description = "DNS servers to check, by hosts.nix name.";
    };

    dnsQuery = mkOption {
      type = types.str;
      default = "proxmox.home.arpa";
      description = "Name each DNS server is asked for (must resolve).";
    };

    ssh = mkOption {
      type = types.listOf types.str;
      default = attrNames (filterAttrs (name: host: (host.ssh or true) && name != self) live);
      defaultText = literalExpression ''every hosts.nix host with an ip, except those with ssh = false and this one'';
      description = "Hosts whose SSH port (22) must accept a connection, by hosts.nix name.";
    };

    ntfy = {
      url = mkOption {
        type = types.nullOr types.str;
        default = if hosts ? ntfy then "http://${(service hosts "ntfy.web").address}" else null;
        defaultText = literalExpression ''"http://<ntfy.web from hosts.nix>"'';
        description = "ntfy server alerts go to.";
      };
      topic = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "homelab";
        description = "ntfy topic for alerts. Null: no alerts, status page only.";
      };
      failureThreshold = mkOption {
        type = types.ints.positive;
        default = 3;
        description = "Failed checks in a row before an alert (with interval 1m: about 3 minutes).";
      };
    };

    extraEndpoints = mkOption {
      type = types.listOf (types.attrsOf types.anything);
      default = [ ];
      description = "More Gatus endpoints, as in Gatus's config (https://github.com/TwiN/gatus#endpoints).";
    };

    environmentFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = "Secret env file (never the Nix store); Gatus's config can read its variables as \${NAME}.";
    };
  };

  # ============================================================================
  # MODULE IMPLEMENTATION
  # ============================================================================

  config = mkIf cfg.enable {
    services.gatus = {
      enable = true;
      inherit (cfg) environmentFile openFirewall;
      settings = {
        web.port = cfg.port;
        metrics = true;
        storage = {
          type = "sqlite";
          path = "/var/lib/gatus/data.db";
        };
        endpoints = map httpCheck cfg.services
          ++ map dnsCheck cfg.dns
          ++ map sshCheck cfg.ssh
          ++ cfg.extraEndpoints;
      } // optionalAttrs (cfg.ntfy.topic != null) {
        alerting.ntfy = {
          inherit (cfg.ntfy) url topic;
          priority = 4;
          default-alert = {
            failure-threshold = cfg.ntfy.failureThreshold;
            success-threshold = 2;
            send-on-resolved = true;
          };
        };
      };
    };
  };
}
