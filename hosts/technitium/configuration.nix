{ hosts, ... }:
{
  imports = [ ../common.nix ];

  # home.arpa zone from hosts.nix, forwarding everything else to Unbound
  # (as AdGuard does). Admin password: sudo cat /var/lib/technitium-admin-password
  fleet.apps.technitium = {
    enable = true;
    forwarders = [ hosts.unbound.ip ];
    # Every hosts.nix entry with an IP becomes <name>.<zone.name>. Change the
    # domain here; records already made under an old name stay until deleted
    # in the web UI.
    zone.name = "home.arpa";
  };

  system.stateVersion = "27.05";
}
