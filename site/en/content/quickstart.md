# Quick start

From an empty server to a working panel. Building nginx takes the longest, the rest is installed from packages.

## Server name

Choose a full name, for example `server.example.com`, and create an A record pointing to the server IP at your registrar. The panel opens at this name, the certificate is issued for it, mail is sent from it. To check that the record already works, on your own computer:

```term
$ dig +short server.example.com
203.0.113.10
```

## Key login

The wizard offers to turn off password login, so put an SSH key on the server beforehand. If you have no key, create one with `ssh-keygen -t ed25519` and copy it to the server with `ssh-copy-id root@203.0.113.10`.

## Run the installer {#install}

```
curl -fsSL https://raw.githubusercontent.com/Leden4ik/LuckyStack/main/get.sh | sudo bash
```

The command downloads the latest release, checks its signature and checksum and starts the wizard. If the signature does not match, nothing is installed. You can read the script first: [get.sh](https://github.com/Leden4ik/LuckyStack/blob/main/get.sh).

Without get.sh the code is downloaded like this, then `bash server-setup.sh` is run in the unpacked directory:

```
curl -L https://github.com/Leden4ik/LuckyStack/archive/refs/heads/main.tar.gz | tar xz
```

On the first run the installer copies itself to `/opt/luckystack`, installs the `luckyctl` command and from then on runs from there. The downloaded directory can be deleted after that.

## Wizard questions

Every question has a default answer, Enter picks it. Each question is described on the [Setup wizard](wizard.md) page.

## Panel

At the end the wizard shows the panel address and the admin password, and saves a copy of the credentials to `/root/server-access.txt`. The panel opens at the server name, the port is chosen in the wizard, 8080 by default:

```
https://server.example.com:8080
```

If the wizard changed SSH or turned on the firewall, it asks you to confirm that access to the server is not lost: open a second window, log in over SSH and run `touch /run/luckystack-net-ok`. Without confirmation, after 5 minutes SSH and the firewall go back to their previous settings.

After logging in, turn on two-factor login for admin: Tools › User Settings. The server status is shown in the [Add-ons](panel.md) menu group.

## Check

```
luckyctl check
```

There should be no errors. A fresh server may have warnings, for example that there is no backup copy on another server, or that the IP has no PTR reverse record if the hosting provider has not set it yet. Sample output is on the [luckyctl](luckyctl.md#check) page.
