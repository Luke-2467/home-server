# Inventory: one entry per machine. The only place IP addresses are written;
# everything else reads them from here (modules get `host` and `hosts`).
#
#   ip       LAN address (/24). Static addresses go in .2-.149; the router's
#            DHCP range is .150-.250.
#   user     user Colmena logs in as
#   kind     "lxc" adds modules/profiles/lxc.nix; later also "vm"
#   os       "nixos" makes it a Colmena node; anything else is inventory only
#   tags     Colmena deployment tags, and the CT's Proxmox tags
#   proxmox  record of how the guest was created on Tiny by hand (sizes in MB / GB).
#            Used to fill in the pct create command in README.md.
#
# Show one host's values: nix eval --json --file hosts.nix ntfy
{
  # ============================================================================
  # NETWORK (inventory only: gateway and DNS for every host)
  # ============================================================================

  router = {
    ip = "192.168.1.1";
    os = "other";
  };

  adguard = {
    ip = "192.168.1.118"; # DNS 1 (CT 117)
    os = "other";
  };

  adguard2 = {
    ip = "192.168.1.103"; # DNS 2 (CT 118)
    os = "other";
  };

  # ============================================================================
  # NIXOS HOSTS (Colmena nodes)
  # ============================================================================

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

  # VMID 123 and the address checked free on 2026-12-21 (no ARP reply from Tiny).
  ntfy = {
    ip = "192.168.1.107";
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
      template = "nixos-lxc-base-2026-12-21.tar.xz"; # packages.lxc-base, sha256 c97291e0…8df9
      onboot = true;
    };
  };
}
