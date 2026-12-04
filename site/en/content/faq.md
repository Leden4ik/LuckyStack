# FAQ

## Can it be installed on a server that already has sites? {#adopt}

The wizard is meant for a clean server and stops if it finds a working install. For a server built by hand following the Perfect Server guide there is `luckyctl adopt`: first a backup, then a confirmation, then only the backup, notifications and security get installed. Your nginx, templates and ISPConfig configs are not changed.

## Why is nginx built from source? {#nginx}

nginx from the Debian packages comes without HTTP/3 and Brotli and with an old OpenSSL. The build gives a fresh nginx, OpenSSL with long-term support and only the needed modules. The build is updated with a checkbox in the panel or with `luckyctl update nginx`, the previous build stays for a rollback.

## Will an ISPConfig update wipe the changes? {#ispconfig}

The ISPConfig updater overwrites some files. After it LuckyStack applies its changes again, and the Add-ons menu lives in a separate directory the updater does not touch.

## How is this different from the ISPConfig Autoinstaller? {#autoinstaller}

The Autoinstaller installs ISPConfig and packages from repositories, after that the server is maintained by hand. LuckyStack installs the nginx build, security and backups, and after the install it updates, rolls back and checks the server and reports problems.

## Where are passwords stored? {#passwords}

In `setup.conf`, readable only by root. Passwords are masked in the logs.

## Can LuckyStack be removed and the server kept? {#remove}

Yes. All services are ordinary: nginx, PHP-FPM, MariaDB, ISPConfig. Without LuckyStack the server keeps working, only the Add-ons panels, scheduled backups and notifications go away.
