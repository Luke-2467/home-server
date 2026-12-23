# The Technitium DNS setup shared by both servers, technitium (CT 124) and
# technitium2 (CT 125), so they always answer the same way. Each builds the
# same zone from hosts.nix and gets the same settings on every deploy, so
# they need no syncing between them. Replaced AdGuard (2026-12-22): they took
# over its addresses, its DNS rewrites (`overrides`) and its custom rules.
{ hosts, ... }:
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
      forwarders = [ ];

      # Answer any client, not only private addresses (e.g. Tailscale's
      # 100.64.0.0/10). Safe while port 53 isn't forwarded from the internet.
      recursion = "Allow";

      # Ad blocking. Downloaded when this list changes, then daily.
      enableBlocking = true;
      blockListUrls = [
        # AdGuard's own list, as AdGuard used.
        "https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt"
        "https://blocklistproject.github.io/Lists/ads.txt"
        "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
      ];
    };

    # Query logging: the web UI's Logs > Query Logs page needs a query logger
    # app. This one keeps them in a Sqlite file on each server (its own
    # queries only). Kept 7 days, at most a million rows (the app's own
    # default of 10,000 rows is only a few hours of a home network).
    apps."Query Logs (Sqlite)".config = {
      maxLogDays = 7;
      maxLogRecords = 1000000;
    };

    # AdGuard's DNS rewrites: these names get the LAN address, not their
    # public one (other names under them still resolve as usual).
    overrides = {
      "house-internal.duckdns.org" = hosts.caddy-internal.ip;
      "house-private.duckdns.org" = hosts.caddy-external.ip;
      "house-secret.duckdns.org" = hosts.pivpn.ip; # the WireGuard endpoint name
      "ntfy.house-internal" = hosts.ntfy.ip;
    };

    # AdGuard's custom rules.
    blockedDomains = [ "flowplayer.com" ];
    allowedDomains = [
      "10.com.au"
      "pubads.g.doubleclick.net"
    ];
  };
}
