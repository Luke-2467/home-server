{
  description = "Homelab NixOS hosts, deployed with Colmena";

  inputs = {
    # Locked to rev 23bf328 (2026-12-17), which is not the rev surface's
    # ~/.config/nixos is locked to.
    nixpkgs.url = "nixpkgs/nixos-unstable";

    colmena = {
      url = "github:zhaofengli/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.stable.follows = "nixpkgs";
    };

    # Secrets: each host decrypts its own at activation, with its SSH host key.
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, nixpkgs, colmena, sops-nix, ... }:
    let
      system = "x86_64-linux";
      lib = nixpkgs.lib;
      pkgs = nixpkgs.legacyPackages.${system};
      hosts = import ./hosts.nix;

      # Hosts Colmena manages. Others stay in hosts.nix as inventory only.
      nixosHosts = lib.filterAttrs (_: host: host.os == "nixos") hosts;

      # Hosts whose first deploy goes to the template's address (mkHost). Only
      # one at a time, or two configs would be deployed to the same CT.
      notCreated = lib.attrNames (lib.filterAttrs (_: host: !(host.created or true)) nixosHosts);
      checkedHosts =
        if lib.length notCreated <= 1 then
          nixosHosts
        else
          throw "hosts.nix: only one host may have created = false (they all deploy to lxc-base's address), found: ${lib.concatStringsSep ", " notCreated}";

      # One Colmena node per NixOS host (fleet's mkHost): where to deploy from
      # hosts.nix, the profile for its kind, and its hosts/<name>/configuration.nix.
      mkHost = name: host: {
        imports = [
          ./hosts/${name}/configuration.nix
          sops-nix.nixosModules.sops # sops.* options (secrets); only Colmena nodes use them
        ] ++ lib.optional (host.kind == "lxc") ./modules/profiles/lxc.nix;

        networking.hostName = name;

        # Every module can take `host` (this host's hosts.nix entry) and `hosts`
        # (all of them) as arguments, so IPs are only ever written in hosts.nix.
        _module.args = {
          inherit host hosts;
          # The same colmena as the dev shell, for the hub (fleet.infra.colmenaHub).
          colmenaPackage = colmena.packages.${system}.colmena;
        };

        deployment = {
          # A CT not deployed yet (created = false) is still on the template's
          # address; its first deploy moves it to host.ip.
          targetHost = if (host.created or true) then host.ip else hosts.lxc-base.ip;
          targetUser = host.user;
          tags = host.tags;
        };
      };
    in
    {
      colmenaHive = colmena.lib.makeHive (
        {
          meta = {
            nixpkgs = import nixpkgs { inherit system; };
          };

        }
        // lib.mapAttrs mkHost checkedHosts
      );

      nixosConfigurations = self.colmenaHive.nodes;

      # Generic LXC template: hosts/common.nix and the LXC profile, no services.
      # New CTs start from it, then Colmena deploys their real config.
      packages.${system}.lxc-base =
        (lib.nixosSystem {
          inherit system;
          modules = [
            ./hosts/common.nix
            ./modules/profiles/lxc.nix
            {
              system.stateVersion = "27.05";
              # hosts/common.nix reads the DNS servers from hosts; the LXC
              # profile takes the template's address from host.
              _module.args = {
                inherit hosts;
                host = hosts.lxc-base;
              };
            }
          ];
        }).config.system.build.image;

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          colmena.packages.${system}.colmena
          pkgs.sops # sops edit / sops updatekeys (see README, Secrets)
          pkgs.ssh-to-age # a host's age key from its SSH host key
          pkgs.age # the old secrets/edit.sh (superseded by sops)
          pkgs.ntfy-sh # ntfy user hash, ntfy token generate
        ];
      };
    };
}
