# Profile for Proxmox LXC containers (unprivileged). flake.nix adds it to
# every host with kind = "lxc"; a vm.nix profile can sit beside it later.
#
# Networking: the CT's address comes from hosts.nix (this host's `ip`, the
# prefix from `router.lan`, the gateway from `router.ip`), not from Proxmox.
# On Tiny, set the CT's net0 to ip=manual (no gw) so Proxmox stops assigning
# one. Proxmox may still write its own /etc/systemd/network/eth0.network; ours
# is 40-eth0.network, which sorts first, so systemd-networkd uses ours.
#
# Changing a host's ip: the deploy connects to the old address and the CT
# switches to the new one during activation, so Colmena loses the connection.
# Deploy, then check the host on its new address (console on Tiny if not).
# A new CT boots from the lxc-base template on the template's own address
# (hosts.lxc-base.ip, through this same profile). While its hosts.nix entry
# has created = false, Colmena deploys it there (flake.nix), and that first
# deploy moves it to its own ip.
{
  config,
  lib,
  modulesPath,
  host,
  hosts,
  ...
}:
let
  prefixLength = lib.toInt (lib.last (lib.splitString "/" hosts.router.lan));
in
{
  imports = [ "${modulesPath}/virtualisation/proxmox-lxc.nix" ];

  proxmoxLXC = {
    # true: the network is set here from hosts.nix (below), not by Proxmox.
    manageNetwork = true;
    manageHostName = true;
    privileged = false;
  };

  assertions = [
    {
      assertion = (host.ip or null) != null;
      message = "lxc profile: ${config.networking.hostName} needs an ip in hosts.nix (its static address).";
    }
  ];

  # What proxmox-lxc.nix sets itself when manageNetwork = false.
  networking = {
    useDHCP = false;
    useNetworkd = true;
    useHostResolvConf = false;
  };

  systemd.network.networks."40-eth0" = {
    matchConfig.Name = "eth0";
    address = [ "${host.ip}/${toString prefixLength}" ];
    routes = [ { Gateway = hosts.router.ip; } ];
    # DNS is networking.nameservers (hosts/common.nix).
    linkConfig.RequiredForOnline = "routable";
  };

  # Keep sshd running rather than socket-activated.
  services.openssh.startWhenNeeded = false;

  networking.firewall.enable = true;
}
