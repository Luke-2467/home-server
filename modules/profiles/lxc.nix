# Profile for Proxmox LXC containers (unprivileged). flake.nix adds it to
# every host with kind = "lxc"; a vm.nix profile can sit beside it later.
{ modulesPath, ... }:
{
  imports = [ "${modulesPath}/virtualisation/proxmox-lxc.nix" ];

  proxmoxLXC = {
    # false: systemd-networkd takes the IP, gateway and DNS from the CT's Proxmox config.
    manageNetwork = false;
    manageHostName = true;
    privileged = false;
  };

  # Keep sshd running rather than socket-activated.
  services.openssh.startWhenNeeded = false;

  networking.firewall.enable = true;
}
