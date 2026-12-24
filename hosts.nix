# Inventory: one entry per machine. The only place IP addresses are written;
# everything else reads them from here (modules get `host` and `hosts`).
# Entry names are the machines' DNS names: with fleet.apps.technitium they
# become <name>.home.arpa (names from the homelab docs' plan-dns-names.md).
#
#   ip       LAN address (/24), or null for a DHCP machine (left out of DNS).
#            The LAN range is .100-.250: static addresses go in .100-.149, the
#            router's DHCP pool is .150-.250.
#   aliases  extra DNS names for it (CNAMEs in home.arpa)
#   services what it serves, by name: a port, or { port = ...; https = true; }
#            for one that serves HTTPS itself (self-signed). Caddy finds its
#            upstreams here as "<host>.<service>" (lib/service.nix), e.g.
#            "mediaserver.radarr"; "web" is a host's web UI.
#   user     user Colmena logs in as
#   kind     "lxc", "vm", "physical" or "laptop". For NixOS hosts, "lxc" adds
#            modules/profiles/lxc.nix; later also "vm".
#   os       "nixos" makes it a Colmena node; anything else is inventory only
#            (claude and the laptops run NixOS, but from ~/.config/nixos)
#   tags     Colmena deployment tags, and the CT's Proxmox tags
#   created  false for a NixOS host whose CT doesn't exist yet: it builds with
#            `colmena build`, but the hub's automatic update neither builds nor
#            deploys it. Remove the line once the CT is up.
#   proxmox  the guest on Tiny. For Colmena nodes, a record of how it was
#            created by hand (sizes in MB / GB), used to fill in the pct create
#            command in README.md; for the others only the VMID.
#
# Show one host's values: nix eval --json --file hosts.nix ntfy
{
  # ============================================================================
  # NETWORK AND HARDWARE
  # ============================================================================

  router = {
    ip = "192.168.1.1"; # TP-Link VX420-G2v
    services.web = 8000;
    kind = "physical";
    os = "other";
  };

  proxmox = {
    ip = "192.168.1.104"; # Proxmox host Tiny
    services = {
      web = { port = 8006; https = true; };
      # Exporters for fleet.monitoring.prometheus (homelab README). SMART and
      # NVMe data come through the node exporter (Debian's collectors package).
      node-exporter = 9100;
      # pve-exporter = 9221; # every guest, from the Proxmox API: not installed
      #                     # yet (where it runs is undecided, homelab README 8b)
    };
    aliases = [ "tiny" ];
    kind = "physical";
    os = "other";
  };

  nas = {
    ip = "192.168.1.108"; # OMV NAS tinyNAS (also Tailscale "omv")
    services.web = 80; # OMV
    aliases = [ "tinynas" ];
    kind = "physical";
    os = "other";
  };

  # DHCP, not reserved. predator was seen on .143.
  predator = {
    ip = null;
    kind = "laptop";
    os = "other";
  };

  surface = {
    ip = null;
    kind = "laptop";
    os = "other";
  };

  # ============================================================================
  # DNS
  # ============================================================================

  # Replaced by Technitium on 2026-12-22: technitium took over adguard's
  # address (.118, "DNS 1") and technitium2 adguard2's (.103, "DNS 2").
  adguard = {
    ip = null;
    kind = "lxc";
    os = "other";
    proxmox.vmid = 117;
  };

  adguard2 = {
    ip = null;
    kind = "lxc";
    os = "other";
    proxmox.vmid = 118;
  };

  unbound = {
    ip = "192.168.1.123"; # was AdGuard's upstream; unused since Technitium (resolves itself)
    kind = "lxc";
    os = "other";
    proxmox.vmid = 103;
  };

  # Old Debian Technitium (community script), stopped. Replaced by the NixOS
  # CT 124 below; delete once that one is in use.
  technitiumdns = {
    ip = null;
    kind = "lxc";
    os = "other";
    proxmox.vmid = 119;
  };

  # ============================================================================
  # OTHER PROXMOX GUESTS (inventory only, not managed by Colmena)
  # ============================================================================

  docker = {
    ip = "192.168.1.142"; # AdGuard Sync, router log saving
    kind = "lxc";
    os = "other";
    proxmox.vmid = 100;
  };

  pivpn = {
    ip = "192.168.1.121"; # WireGuard
    kind = "lxc";
    os = "other";
    proxmox.vmid = 101;
  };

  mediaserver = {
    ip = "192.168.1.101"; # media stack (docker compose, Portainer)
    services = {
      seerr = 5055;
      qbittorrent = 8701;
      radarr = 7878;
      sonarr = 8989;
      lidarr = 8686;
      prowlarr = 9696;
    };
    kind = "vm";
    os = "other";
    proxmox.vmid = 102;
  };

  pbs = {
    ip = "192.168.1.119"; # Proxmox Backup Server, web UI on :8007
    services.web = { port = 8007; https = true; };
    kind = "lxc";
    os = "other";
    proxmox.vmid = 104;
  };

  caddy = {
    ip = "192.168.1.109"; # reverse proxy
    kind = "lxc";
    os = "other";
    proxmox.vmid = 105;
  };

  jellyfin = {
    ip = "192.168.1.124";
    services.jellyfin = 8096;
    kind = "lxc";
    os = "other";
    proxmox.vmid = 106;
  };

  syncthing = {
    ip = "192.168.1.129";
    kind = "lxc";
    os = "other";
    proxmox.vmid = 107;
  };

  # Unused (stopped).
  "career-ops" = {
    ip = null;
    kind = "lxc";
    os = "other";
    proxmox.vmid = 108;
  };

  theboismc = {
    ip = "192.168.1.112"; # Minecraft (stopped)
    kind = "lxc";
    os = "other";
    proxmox.vmid = 109;
  };

  thehousemc = {
    ip = "192.168.1.117"; # Minecraft (stopped)
    kind = "lxc";
    os = "other";
    proxmox.vmid = 110;
  };

  audiobookshelf = {
    ip = "192.168.1.125"; # web UI on :13378
    services.web = 13378;
    kind = "lxc";
    os = "other";
    proxmox.vmid = 111;
  };

  homepage = {
    ip = "192.168.1.105"; # dashboard
    kind = "lxc";
    os = "other";
    proxmox.vmid = 112;
  };

  crowdsec = {
    ip = "192.168.1.115"; # intrusion prevention for Caddy
    services.lapi = 8080; # CrowdSec local API, used by the Caddy bouncer
    kind = "lxc";
    os = "other";
    proxmox.vmid = 113;
  };

  factorio = {
    ip = "192.168.1.131"; # (stopped)
    kind = "lxc";
    os = "other";
    proxmox.vmid = 114;
  };

  vaultwarden = {
    ip = "192.168.1.138";
    services.web = { port = 8000; https = true; }; # Vaultwarden
    kind = "lxc";
    os = "other";
    proxmox.vmid = 115;
  };

  routerreboot = {
    ip = "192.168.1.120"; # reboots the router via a smart plug on internet loss
    kind = "lxc";
    os = "other";
    proxmox.vmid = 116;
  };

  # Headless NixOS VM from ~/.config/nixos (host claude), DHCP for now.
  claude = {
    ip = null;
    kind = "vm";
    os = "other";
    proxmox.vmid = 121;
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
    services.web = 80;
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

  # Technitium DNS (fleet.apps.technitium), "DNS 1": replaced AdGuard on
  # 2026-12-22 and took over its address (was .110). The router hands it out.
  technitium = {
    ip = "192.168.1.118";
    services.web = 5380; # Technitium web UI
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [ "lxc" "dns" "nixos" ];
    proxmox = {
      vmid = 124;
      cores = 1;
      memory = 1024; # MB
      swap = 512; # MB
      disk = 8; # GB
      template = "nixos-lxc-base-2026-12-21.tar.xz"; # packages.lxc-base, sha256 c97291e0…8df9
      onboot = true;
    };
  };

  # Second Technitium, same config (hosts/shared/technitium.nix), so DNS keeps
  # working while the other restarts. "DNS 2": took over adguard2's address
  # on 2026-12-22 (was .111).
  technitium2 = {
    ip = "192.168.1.103";
    services.web = 5380; # Technitium web UI
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [ "lxc" "dns" "nixos" ];
    proxmox = {
      vmid = 125;
      cores = 1;
      memory = 1024; # MB
      swap = 512; # MB
      disk = 8; # GB
      template = "nixos-lxc-base-2026-12-21.tar.xz"; # packages.lxc-base, sha256 c97291e0…8df9
      onboot = true;
    };
  };

  # Caddy split in two (fleet.apps.caddy, hosts/shared/caddy.nix), to replace
  # CT 105. Created 2026-12-23. .110 and .111 were freed when technitium and
  # technitium2 moved to .118 and .103 (2026-12-22).
  caddy-internal = {
    ip = "192.168.1.110"; # LAN sites, *.house-internal.duckdns.org
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [ "lxc" "proxy" "nixos" ];
    proxmox = {
      vmid = 126;
      cores = 1;
      memory = 512; # MB
      swap = 512; # MB
      disk = 8; # GB
      template = "nixos-lxc-base-2026-12-21.tar.xz"; # packages.lxc-base, sha256 c97291e0…8df9
      onboot = true;
    };
  };

  caddy-external = {
    ip = "192.168.1.111"; # internet-facing: Jellyfin at house-private.duckdns.org
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [ "lxc" "proxy" "nixos" ];
    proxmox = {
      vmid = 127;
      cores = 1;
      memory = 512; # MB
      swap = 512; # MB
      disk = 8; # GB
      template = "nixos-lxc-base-2026-12-21.tar.xz"; # packages.lxc-base, sha256 c97291e0…8df9
      onboot = true;
    };
  };

  # Prometheus, Grafana and Gatus (fleet.monitoring.*), one CT. Address
  # checked free from surface on 2026-12-24 (no ping or ARP reply); check the
  # VMID and address against Tiny (pct list, guest configs) before creating it.
  monitoring = {
    ip = "192.168.1.106";
    services = {
      grafana = 3000;
      prometheus = 9090;
      gatus = 8080;
    };
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [ "lxc" "monitoring" "nixos" ];
    created = false;
    proxmox = {
      vmid = 128;
      cores = 2;
      memory = 2048; # MB
      swap = 512; # MB
      disk = 16; # GB
      template = "nixos-lxc-base-2026-12-21.tar.xz"; # packages.lxc-base, sha256 c97291e0…8df9
      onboot = true;
    };
  };
}
