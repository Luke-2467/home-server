{ hosts, ... }:
{
  imports = [ ../common.nix ];

  # home.arpa zone from hosts.nix, forwarding everything else to Unbound
  # (as AdGuard does). Admin password: sudo cat /var/lib/technitium-admin-password
  fleet.apps.technitium = {
    enable = true;
    forwarders = [ hosts.unbound.ip ];
  };

  system.stateVersion = "27.05";
}
