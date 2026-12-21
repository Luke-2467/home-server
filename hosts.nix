# Inventory: one entry per machine.
#
#   ip       LAN address (/24, gateway 192.168.1.1)
#   user     user Colmena logs in as
#   kind     "lxc" adds modules/profiles/lxc.nix; later also "vm"
#   os       "nixos" makes it a Colmena node; anything else is inventory only
#   tags     Colmena deployment tags, and the CT's Proxmox tags
#   proxmox  record of how the guest was created on Tiny by hand (sizes in MB / GB).
#            No code reads it; the pct create commands are in README.md.
{
  colmena = {
    ip = "192.168.1.102";
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [ "lxc" "infra" "nixos" ];
    proxmox = {
      vmid = 122;
      cores = 2;
      memory = 4096; # MB
      swap = 2048; # MB
      disk = 32; # GB on local-lvm
      template = "nixos-colmena-hub-2026-12-21.tar.xz"; # in local:vztmpl
      onboot = true;
    };
  };

  # PROPOSED: VMID 123 and .106 are unchecked. Confirm on Tiny (nextid, pct
  # status, grep /etc/pve, ping) and against the router's DHCP pool first.
  ntfy = {
    ip = "192.168.1.106";
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [ "lxc" "apps" "nixos" ];
    proxmox = {
      vmid = 123;
      cores = 1;
      memory = 512; # MB
      swap = 512; # MB
      disk = 8; # GB
      template = "nixos-lxc-base-YYYY-MM-DD.tar.xz"; # set when packages.lxc-base is uploaded
      onboot = true;
    };
  };
}
