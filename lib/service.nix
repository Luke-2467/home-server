# Look up a service from hosts.nix by "<host>.<service>", e.g. "mediaserver.radarr".
# A service is a port number, or { port = ...; https = true; } for one that
# serves HTTPS itself (self-signed). Returns { host, name, ip, port, https,
# address }, where address is what a proxy connects to, e.g.
# "<mediaserver ip>:7878" or "https://<proxmox ip>:8006".
hosts: ref:
let
  parts = builtins.split "\\." ref;
  hostName = builtins.elemAt parts 0;
  name = builtins.elemAt parts 2;
  host = hosts.${hostName} or (throw "service ${ref}: no host ${hostName} in hosts.nix");
  raw = (host.services or { }).${name}
    or (throw "service ${ref}: host ${hostName} has no service ${name} in hosts.nix");
  svc = if builtins.isInt raw then { port = raw; } else raw;
  https = svc.https or false;
  ip = if host.ip != null then host.ip else throw "service ${ref}: host ${hostName} has no fixed ip";
in
assert builtins.length parts == 3 || throw "service ${ref}: write it as <host>.<service>";
{
  inherit hostName name ip https;
  inherit (svc) port;
  address = "${if https then "https://" else ""}${ip}:${toString svc.port}";
}
