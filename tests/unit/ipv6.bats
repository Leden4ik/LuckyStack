#!/usr/bin/env bats
# Режим IPv6: секции inet6 в interfaces и listen [::] комментируются и возвращаются без потерь

load helpers

setup() {
	load_libs ui core ipv6
	export IPV6_NET_DIR="${BATS_TEST_TMPDIR}/net"
	export IPV6_BACKUP_DIR="${BATS_TEST_TMPDIR}/bak"
	mkdir -p "$IPV6_NET_DIR/interfaces.d"
	cat >"$IPV6_NET_DIR/interfaces" <<'IF'
auto lo
iface lo inet loopback

auto ens3
iface ens3 inet static
    address 203.0.113.10/24
    gateway 203.0.113.1

iface ens3 inet6 static
    address 2001:db8::10/64
    gateway 2001:db8::1

source /etc/network/interfaces.d/*
IF
	cp "$IPV6_NET_DIR/interfaces" "${BATS_TEST_TMPDIR}/orig"
}

@test "секция inet6 закомментирована целиком, остальное не тронуто" {
	_ipv6_if_comment
	f="$IPV6_NET_DIR/interfaces"
	grep -qx "${IPV6_OFF_MARK}iface ens3 inet6 static" "$f"
	grep -qx "${IPV6_OFF_MARK}    address 2001:db8::10/64" "$f"
	grep -qx "${IPV6_OFF_MARK}    gateway 2001:db8::1" "$f"
	grep -qx "iface ens3 inet static" "$f"
	grep -qx "    address 203.0.113.10/24" "$f"
	grep -qx "source /etc/network/interfaces.d/\*" "$f"
	ls "$IPV6_BACKUP_DIR" | grep -q '^interfaces\.'
}

@test "возврат даёт исходный файл" {
	_ipv6_if_comment
	_ipv6_if_restore
	cmp "$IPV6_NET_DIR/interfaces" "${BATS_TEST_TMPDIR}/orig"
}

@test "файл без inet6 не меняется и не бэкапится" {
	printf 'auto eth0\niface eth0 inet dhcp\n' >"$IPV6_NET_DIR/interfaces"
	_ipv6_if_comment
	[ "$(cat "$IPV6_NET_DIR/interfaces")" = "$(printf 'auto eth0\niface eth0 inet dhcp')" ]
	[ ! -d "$IPV6_BACKUP_DIR" ]
}

@test "listen [::] в nginx и шаблонах комментируется и возвращается" {
	VH="${BATS_TEST_TMPDIR}/vhost"
	printf '%s\n' 'server {' '        listen 8080 ssl;' '        listen [::]:8080 ssl ipv6only=on;' \
		'        {ssl_comment}listen [::]:8081 quic reuseport ipv6only=on;' '}' >"$VH"
	cp "$VH" "$VH.orig"
	_ipv6_listen_files() { echo "$VH"; }
	_ipv6_kernel_off_now() { return 1; }
	nginx() { return 0; }; systemctl() { return 0; }
	_ipv6_listens_off
	grep -qx "        ${IPV6_OFF_MARK}listen \[::\]:8080 ssl ipv6only=on;" "$VH"
	grep -qx "        ${IPV6_OFF_MARK}{ssl_comment}listen \[::\]:8081 quic reuseport ipv6only=on;" "$VH"
	grep -qx "        listen 8080 ssl;" "$VH"
	_ipv6_listens_on
	cmp "$VH" "$VH.orig"
}

@test "режимы: только auto, prefer4, off, kernel" {
	_ipv6_valid_mode auto && _ipv6_valid_mode prefer4 && _ipv6_valid_mode off && _ipv6_valid_mode kernel
	run _ipv6_valid_mode disable
	[ "$status" -ne 0 ]
}
