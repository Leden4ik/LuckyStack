# Requirements

You need a clean server: a fresh OS install, with no panels and no sites. On a server already in use the wizard stops, for such a server there is the `luckyctl adopt` command, see [FAQ](faq.md).

| What | Minimum | Notes |
|---|---|---|
| OS | Debian 12 or 13, Ubuntu 22.04 or 24.04 | All four are tested with a clean install, a reboot, sites, mail and a restore from backup |
| Memory | 2 GB | ClamAV takes about 1.5 GB. On a server with little memory the wizard offers swap or an install without ClamAV |
| Disk | 20 GB | Plus space for sites, mail and backups |
| Network | public IPv4 | IPv6 is turned on automatically if the server has a global address and a route |
| Port 25 | open at the hosting provider | Needed for mail. Many hosting providers block it by default |
| Access | root | sudo works too |
