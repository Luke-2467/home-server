# Inventory: one entry per machine. The only place IP addresses are written;
# everything else reads them from here (modules get `host` and `hosts`).
# Entry names are the machines' DNS names: with fleet.apps.technitium they
# become <name>.home.arpa (names from the homelab docs' plan-dns-names.md).
#
#   ip       LAN address (/24) as "${subnet}.<n>", or null for a DHCP machine
#            (left out of DNS).
#            The LAN range is .100-.250: static addresses go in .100-.149, the
#            router's DHCP pool is .150-.250.
#   aliases  extra DNS names for it (CNAMEs in home.arpa)
#   services what it serves, by name: a port, or { port = ...; https = true; }
#            for one that serves HTTPS itself (self-signed). Caddy finds its
#            upstreams here as "<host>.<service>" (lib/service.nix), e.g.
#            "mediaserver.radarr"; "web" is a host's web UI.
#   user     user Colmena logs in as
#   ssh      false if nothing answers on port 22 (no SSH server, or a guest
#            kept stopped). Gatus (fleet.monitoring.gatus) checks port 22 of
#            every other host with an IP.
#   kind     "lxc", "vm", "physical" or "laptop". For NixOS hosts, "lxc" adds
#            modules/profiles/lxc.nix; later also "vm".
#   os       "nixos" makes it a Colmena node; anything else is inventory only
#            (claude and the laptops run NixOS, but from ~/.config/nixos)
#   tags     Colmena deployment tags, and the CT's Proxmox tags
#   created  false for a NixOS host whose CT doesn't exist yet: it builds with
#            `colmena build`, but Gatus and Prometheus leave it out, and
#            Colmena deploys it to lxc-base's address (where a CT made from the
#            template boots). Remove the line after its first deploy.
#   sshHostKey  its SSH host key (public), for a machine the hosts log in to
#            that Colmena doesn't manage (the NAS, for fleet.infra.nasBuilder)
#   proxmox  the guest on Tiny. For Colmena nodes, a record of how it was
#            created by hand (sizes in MB / GB), used to fill in the pct create
#            command in README.md; for the others only the VMID.
#
# Show one host's values: nix eval --json --file hosts.nix ntfy
#
# Every IP is `subnet` plus the host's last number, so renumbering the LAN is
# a change to `subnet` alone (plus the router, Proxmox and NAS by hand). The
# whole LAN as CIDR is `router.lan`.
let
  # The LAN's first three octets (a /24).
  subnet = "192.168.1";
in
{
  # ============================================================================
  # NETWORK AND HARDWARE
  # ============================================================================

  router = {
    ip = "${subnet}.1"; # TP-Link VX420-G2v
    lan = "${subnet}.0/24"; # the whole LAN, e.g. for "is this client local?"
    services.web = 8000;
    ssh = false; # no SSH server
    kind = "physical";
    os = "other";
  };

  proxmox = {
    ip = "${subnet}.104"; # Proxmox host Tiny
    services = {
      web = {
        port = 8006;
        https = true;
      };
      # For fleet.monitoring.prometheus, installed with apt (homelab README).
      # Also serves SMART and NVMe data (Debian's collectors package). The
      # Proxmox exporter runs on the monitoring CT (fleet.monitoring.pveExporter).
      node-exporter = 9100;
    };
    aliases = [ "tiny" ];
    kind = "physical";
    os = "other";
  };

  nas = {
    ip = "${subnet}.108"; # OMV NAS tinyNAS (also Tailscale "omv")
    services.web = 80; # OMV
    aliases = [ "tinynas" ];
    # Checked 2026-12-31 (ssh-keyscan); the same key surface's nasBuilder has.
    sshHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBu2qd9lAj1kCXnsuoE6+yZvORHSLX2VYlI2/C/h0Ld+";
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
    ip = "${subnet}.142"; # AdGuard Sync, router log saving
    kind = "lxc";
    os = "other";
    proxmox.vmid = 100;
  };

  pivpn = {
    ip = "${subnet}.121"; # WireGuard
    kind = "lxc";
    os = "other";
    proxmox.vmid = 101;
  };

  mediaserver = {
    ip = "${subnet}.101"; # media stack (docker compose, Portainer)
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
    ip = "${subnet}.119"; # Proxmox Backup Server, web UI on :8007
    services.web = {
      port = 8007;
      https = true;
    };
    kind = "lxc";
    os = "other";
    proxmox.vmid = 104;
  };

  jellyfin = {
    ip = "${subnet}.124";
    services.jellyfin = 8096;
    kind = "lxc";
    os = "other";
    proxmox.vmid = 106;
  };

  syncthing = {
    ip = "${subnet}.129";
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
    ip = "${subnet}.112"; # Minecraft (stopped)
    ssh = false; # stopped
    kind = "lxc";
    os = "other";
    proxmox.vmid = 109;
  };

  thehousemc = {
    ip = "${subnet}.117"; # Minecraft (stopped)
    ssh = false; # stopped
    kind = "lxc";
    os = "other";
    proxmox.vmid = 110;
  };

  audiobookshelf = {
    ip = "${subnet}.125"; # web UI on :13378
    services.web = 13378;
    kind = "lxc";
    os = "other";
    proxmox.vmid = 111;
  };

  crowdsec = {
    ip = "${subnet}.115"; # intrusion prevention for Caddy
    services.lapi = 8080; # CrowdSec local API, used by the Caddy bouncer
    kind = "lxc";
    os = "other";
    proxmox.vmid = 113;
  };

  factorio = {
    ip = "${subnet}.131"; # (stopped)
    ssh = false; # stopped
    kind = "lxc";
    os = "other";
    proxmox.vmid = 114;
  };

  vaultwarden = {
    ip = "${subnet}.138";
    services.web = {
      port = 8000;
      https = true;
    }; # Vaultwarden
    kind = "lxc";
    os = "other";
    proxmox.vmid = 115;
  };

  routerreboot = {
    ip = "${subnet}.120"; # reboots the router via a smart plug on internet loss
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
  # TEMPLATE
  # ============================================================================

  # packages.lxc-base, the generic CT template. Every new CT made from it boots
  # on this address, so its Proxmox net0 needs no address (ip=manual). Its
  # first deploy (created = false, see flake.nix) goes here and moves it to its
  # own ip. Only one such CT can be up at a time. Last address of the static
  # range; checked free on 2026-12-31 (no ping or ARP reply from surface).
  lxc-base = {
    ip = "${subnet}.149";
    ssh = false; # only up between pct create and the first deploy
    kind = "lxc";
    os = "other"; # NixOS, but a template, not a Colmena node
  };

  # ============================================================================
  # NIXOS HOSTS (Colmena nodes)
  # ============================================================================

  colmena = {
    ip = "${subnet}.102";
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [
      "lxc"
      "infra"
      "nixos"
    ];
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
    ip = "${subnet}.107";
    services.web = 80;
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [
      "lxc"
      "apps"
      "nixos"
    ];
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
    ip = "${subnet}.118";
    services.web = 5380; # Technitium web UI
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [
      "lxc"
      "dns"
      "nixos"
    ];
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
    ip = "${subnet}.103";
    services.web = 5380; # Technitium web UI
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [
      "lxc"
      "dns"
      "nixos"
    ];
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
    ip = "${subnet}.110"; # LAN sites, *.house-internal.duckdns.org
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [
      "lxc"
      "proxy"
      "nixos"
    ];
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
    ip = "${subnet}.111"; # internet-facing: Jellyfin at house-private.duckdns.org
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [
      "lxc"
      "proxy"
      "nixos"
    ];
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
    ip = "${subnet}.106";
    services = {
      grafana = 3000;
      prometheus = 9090;
      gatus = 8080;
    };
    user = "deploy";
    kind = "lxc";
    os = "nixos";
    tags = [
      "lxc"
      "monitoring"
      "nixos"
    ];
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
