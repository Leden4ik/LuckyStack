# Security

What LuckyStack turns on during installation, part by part.

## Network and firewall {#firewall}

- ufw closes all ports except the ones the selected services need. SSH and the panel can be opened only to your own IPs.
- CrowdSec reads web server, SSH and mail logs, bans password brute force and scanners and gets a shared list of attackers. If its repository cannot be downloaded from the server, which happens in Russia, the same release is installed from GitHub with a checksum check, and `luckyctl update` keeps it up to date.
- If a CrowdSec rule hits your own people, switch it to "Watch only" in the CrowdSec panel: matches are still visible, nobody new gets banned.
- On Apache there is an optional ModSecurity WAF with the OWASP CRS rules, see [Apache](apache.md#waf).
- fail2ban watches SSH, mail, FTP, the ISPConfig panel, Roundcube and MariaDB logins.
- Addresses from the Trusted IPs list are not banned, so you do not lock yourself out by accident.
- Changes to SSH and the firewall roll back on their own if you do not confirm within a few minutes that you still have access to the server.

![The CrowdSec panel: banned addresses with country, network, reason and a button to lift the ban](img/crowdsec.webp)

![Trusted IPs: addresses that CrowdSec and fail2ban do not ban](img/trusted.webp)

![The Fail2ban panel: jail status, unbanning and manually banning an address](img/fail2ban.webp)

## Anti-scanner {#antiscan}

New incoming connections from scanner networks, including SKIPA (the Roskomnadzor scanner), can be just counted or dropped. The anti-scanner is off by default.

- The lists are public, from [traffic-guard-lists](https://github.com/shadow-netlab/traffic-guard-lists): scan (scanners), skipa (SKIPA) and gov (government networks, about 300 thousand addresses). scan and skipa are on by default. Regular visitors match gov too.
- The lists update once a day. Every entry is checked, private networks and too wide subnets are dropped. If a list fails to download or comes suspiciously short, the previous one stays.
- Watch: matches are counted and written to the kernel log, nobody is blocked. Block: new connections from the lists are dropped, open ones are not cut.
- Never blocked: server addresses, current SSH sessions, trusted IPs, admin IPs from the settings and your own exceptions.
- `luckyctl antiscan` and the Anti-scanner page in the panel show who matched, on which ports and in which lists.

Start with watch. Scanner lists also cover subnets with regular users, add them to the exceptions before turning on blocking.

## Access {#access}

- The panel opens only by the server name. A request by IP gets an empty response, so scanners do not see that ISPConfig is on the server.
- On port 443, a connection by IP or by a foreign name is dropped before the certificate, so the certificate does not reveal which sites are on the server. On Apache, instead of dropping it, the server answers 403 with its own certificate.
- On port 80 by IP the server serves, as chosen, its start page, a redirect to its name or an empty response.
- SSH: a custom port, no port or agent forwarding, optionally key-only login.
- Roundcube plugins use the panel API with a separate user: it has only mail functions and can log in only from the server itself.
- Mail and FTP accept a password only over TLS.

## PHP and sites {#php}

- The PHP version is not shown in headers, session cookies are not accessible from JavaScript.
- Each site has its own OPcache, one site cannot read another site's code from the cache.
- ISPConfig shell users are locked in a jail. If a user has no jail, the check in the panel says so and moves the user into a jail with a button.
- World-writable site files are found during the check and fixed with a button, the old permissions can be brought back.
- The common website, mail and web log folders cannot be listed: other system users do not see what is inside.
- Once a day sites are scanned for malicious code, an email is sent when something is found.

## Kernel and services {#kernel}

- sysctl: protection against route spoofing, SYN flood and kernel address leaks.
- Short nginx and Apache timeouts against slow attacks: 15 seconds for headers, 60 for the body and sending.
- Optional systemd restrictions for nginx and MariaDB: a read-only system, a separate /tmp, no extra kernel privileges. With them the `systemd-analyze security` score is 4.9 for nginx and 5.7 for MariaDB, lower means stricter. If a service does not start with the restrictions, they are removed on their own.
- Encryption: TLS 1.2 and 1.3, X25519MLKEM768 key exchange, resistant to quantum computers, when the browser supports it.

## Fixes and mail reputation {#fixes}

- Once a day the server checks nginx against the nginx.org vulnerability list, OpenSSL in the nginx build against the latest release of its branch, PHP against the package repository and php.net. If a fix is out, a notification with the update command is sent.
- PHP versions without support show up in the check.
- The same check looks at whether the IP has a PTR reverse record and whether the IP or mail domains are on blacklists. Without PTR and when listed, mail goes to spam or does not arrive.
- When nginx is built, the nginx, OpenSSL and PCRE2 sources are checked against their authors' signatures, other archives against a checksum, modules come from a pinned commit. If anything does not match, the build stops and the running nginx stays as it was.
- LuckyStack releases are signed, installation and self-update only install what passed the signature check.

> [!warn]
> LuckyStack does not turn on two-factor login to the panel, each administrator turns it on: Tools › User Settings. Without it the panel password stays the only protection of all sites.
