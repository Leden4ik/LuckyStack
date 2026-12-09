# Troubleshooting

## The install stopped at a stage {#install}

The last lines of the log have a line with `[✗]` and the reason:

```
grep -n '\[✗\]' /var/log/luckystack/setup.log | tail -5
```

Common causes: the source archive did not download (network or mirror), memory ran out during the build, the hosting provider blocks port 25. After fixing it, run `luckyctl install --resume`, completed stages are not repeated.

## The panel does not open {#panel}

Check in order:

1. You open it by the server name, not by IP. By IP the panel serves nothing.
2. Your current IP is in the access list. If your address changed, add it in the Firewall IP-rules panel from another address on the list, or on the server with `ufw allow from 203.0.113.5 to any port 8080 proto tcp` (your port from the wizard).
3. The address is not banned: `cscli decisions list | grep 203.0.113.5`. To lift the ban: `cscli decisions delete --ip 203.0.113.5`.

## Sites do not open after an nginx update {#nginx}

Check the config with `nginx -t`, an error in the config shows up in the output. If the config is fine and the problem is in the new build, go back to the previous one with `luckyctl rollback nginx`. The rollback takes seconds and checks that the previous build accepts your config.

## A job says "installer is already running" {#running}

An update is already going: from the console or another job. Wait for it to finish. If nothing is running, check `cat /run/luckystack-update.pid` and whether that process exists. After a reboot this file goes away by itself.

## A job says "unsafe permissions or owner" {#owner}

The panel does not run the installer if someone other than root can change its files. Usually this happens after copying over FTP or unpacking as a user other than root. To fix:

```
chown -R root:root /opt/luckystack
chmod -R go-w /opt/luckystack
```

## self-update says the release failed verification {#self-update}

The signature or checksum of the downloaded archive did not match the key already on the server. In that case the update stops and changes nothing on the server. Try again later. If it keeps happening, write in [issues](https://github.com/Leden4ik/LuckyStack/issues).

If the command says the release has no signed archive, it is a release older than 0.1.6. It is installed only without verification: `SELF_UPDATE_REF=v0.1.5 SELF_UPDATE_ALLOW_UNSIGNED=y luckyctl self-update`.

## The hoster changed the server IP {#ip-change}

This happens when the old address gets blocked or the server moves to another network. The hoster adds a new address and often rewrites /etc/network/interfaces and /etc/hosts itself. Sites are down until DNS points to the new address.

First I look at what will change, then I change it:

```
luckyctl ip-change 185.184.121.79 185.184.121.91 --dry-run
luckyctl ip-change 185.184.121.79 185.184.121.91
```

The new address must already be on an interface. The command makes it the main and outgoing one, fixes hosts, changes the DNS records and the server IP in ISPConfig, trusted IPs, fail2ban, CrowdSec and rspamd. Before the changes it puts a snapshot into /var/backups/luckystack/ip-change-DATE. If the address is in site .env files, it lists them and changes them with `--with-env`.

Two things are left to me: the PTR of the new address (at the hoster, otherwise mail goes to spam) and the glue for ns1 at the registrar. The command reminds me at the end.

## Notifications do not arrive {#notify}

Press Test on the Notifications page. If it came to Telegram but not to email, look at the mail queue with `mailq` and at the Spam folder. For delivery to outside mailboxes the sender domain needs DKIM and SPF, they are turned on in ISPConfig for the mail domain.

## Diagnostics archive {#diagnostics}

The archive has versions, service status, settings and log tails, with passwords and tokens cut out:

```
luckyctl diagnostics
```

The archive can be attached to an issue in the [GitHub repository](https://github.com/Leden4ik/LuckyStack/issues).
