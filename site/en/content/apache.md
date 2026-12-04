# Apache

The web server is chosen in the wizard. nginx is built from source. Apache is installed from packages and understands `.htaccess`. Security and maintenance are shared, the differences are below.

## What is done with Apache

- The version is hidden and the TRACE method is off. `.env`, `.git` and other hidden files are closed, as well as database dumps, backups and `composer.json`.
- Security headers and HSTS are added only where the site does not set its own, so there are no duplicates.
- Short client timeouts against slow attacks. Apache waits up to 300 seconds for PHP, so a long import in phpMyAdmin is not cut off.
- Brotli for text, gzip for older clients.
- The number of threads is chosen by the server memory.
- Requests by IP or a foreign name go to the default site: the start page, a redirect to the server name or a refusal. Over https a foreign name gets a refusal with the server's own certificate, so the certificate does not reveal which sites are on the server.
- CrowdSec reads the shared Apache log with real visitor addresses, new sites are covered right away.
- Each LuckyStack setting is a separate file and is checked with `apache2ctl configtest` before it is applied. If the check fails, the previous file stays and Apache keeps running. Package files are not edited, so system updates install without config questions.

## WAF {#waf}

ModSecurity with the OWASP CRS rules checks requests to sites and catches SQL injection, XSS, path traversal and similar attacks.

| Mode | What it does |
|---|---|
| Detection | The default. Blocks nothing, logs to `/var/log/apache2/modsec_audit.log` what it would have stopped. The log shows whether your sites get false positives |
| Blocking | Answers an attack with 403, CrowdSec bans the attacker |
| Off | The module is off, the packages stay |

The WAF does not check the ISPConfig panel, phpMyAdmin and Roundcube: the rules give many false positives there, and those are behind a password.

The mode is changed in the panel: Add-ons › Server maintenance › Settings, then an update with the Security item. From the console: the `APACHE_WAF` key in `setup.conf` and `luckyctl update security`.

## Where it comes from

| Source | What it is |
|---|---|
| Debian or Ubuntu | The default. Security fixes arrive with system updates |
| Sury | The latest 2.4 release, earlier than in the distribution |

`luckyctl cve` and the panel compare the installed Apache with the repository.

## What Apache does not have

HTTP/3, zstd, GeoIP in the web server itself and the traffic statistics pages. There is no rebuild and rollback like with nginx either: Apache is updated with packages together with the system.
