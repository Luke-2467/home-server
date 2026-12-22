# The Technitium DNS setup shared by both servers, technitium (CT 124) and
# technitium2 (CT 125), so they always answer the same way. Each builds the
# same zone from hosts.nix and gets the same settings on every deploy, so
# they need no syncing between them.
{ ... }:
{
  # Admin password (one per server): sudo cat /var/lib/technitium-admin-password
  fleet.apps.technitium = {
    enable = true;

    # Every hosts.nix entry with an IP becomes <name>.<zone.name>. Change the
    # domain here; records already made under an old name stay until deleted
    # in the web UI.
    zone.name = "home.arpa";

    # Technitium's own settings, by their API names, applied on every deploy.
    settings = {
      # No forwarders: Technitium resolves everything outside home.arpa
      # itself, from the root servers (no Unbound, Cloudflare or other public
      # resolver). The empty list also clears forwarders set earlier.
      # To forward to Unbound instead: forwarders = [ hosts.unbound.ip ];
      # (and add `hosts` to this file's arguments).
      forwarders = [ ];

      # Answer any client, not only private addresses (e.g. Tailscale's
      # 100.64.0.0/10). Safe while port 53 isn't forwarded from the internet.
      recursion = "Allow";

      # Ad blocking. Downloaded when this list changes, then daily.
      enableBlocking = true;
      blockListUrls = [
        "https://blocklistproject.github.io/Lists/ads.txt"
        "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
      ];
    };
  };
}
