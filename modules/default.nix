# Every fleet.* module: each .nix file under modules/, found automatically, so
# a new module only needs `git add` (flakes only see tracked files). Imported
# by hosts/common.nix, so each host only sets the enable options it wants.
#
# Left out: this file, and ./profiles, which flake.nix picks by a host's kind
# (lxc.nix must only be on LXC hosts).
{ lib, ... }:
let
  isModule = path:
    lib.hasSuffix ".nix" (toString path)
    && path != ./default.nix
    && !lib.hasPrefix (toString ./profiles + "/") (toString path);
in
{
  imports = builtins.filter isModule (lib.filesystem.listFilesRecursive ./.);
}
