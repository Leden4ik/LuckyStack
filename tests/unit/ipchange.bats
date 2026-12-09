#!/usr/bin/env bats
# Смена IP сервера: проверка адресов, замена в файлах, interfaces и hosts

load helpers

setup() {
	load_libs ui preflight ipchange
	IF="${BATS_TEST_TMPDIR}/interfaces"
	H="${BATS_TEST_TMPDIR}/hosts"
	# так хостер оставил прод: основной чужой адрес, новый вторым алиасом
	cat >"$IF" <<'EOF'
# The primary network interface
auto ens3
iface ens3 inet static
    address   144.31.200.146
    netmask   255.255.255.255
    gateway   10.0.0.1
    dns-nameservers 1.1.1.1 8.8.8.8

auto ens3:0
iface ens3:0 inet static
    address   144.31.97.3
    netmask   255.255.255.255

auto ens3:2
iface ens3:2 inet static
    address   185.184.121.91
    netmask   255.255.255.255
EOF
	cat >"$H" <<'EOF'
127.0.0.1	localhost
::1     localhost ip6-localhost ip6-loopback
185.184.121.91 langame.net langame
EOF
}

@test "адрес: только IPv4 целиком" {
	_ipc_valid 185.184.121.91
	_ipc_valid 0.0.0.0
	! _ipc_valid 256.1.1.1
	! _ipc_valid 1.2.3
	! _ipc_valid 1.2.3.4.5
	! _ipc_valid "1.2.3.4 "
	! _ipc_valid ""
}

@test "замена в файле: только адрес целиком" {
	f="${BATS_TEST_TMPDIR}/f"
	printf 'a=1.2.3.4\nb=11.2.3.45\nc=1.2.3.40\nd="1.2.3.4,1.2.3.4"\nip4:1.2.3.4 ~all\n' >"$f"
	_ipc_sed_file 1.2.3.4 5.6.7.8 "$f"
	run cat "$f"
	[ "${lines[0]}" = "a=5.6.7.8" ]
	[ "${lines[1]}" = "b=11.2.3.45" ]
	[ "${lines[2]}" = "c=1.2.3.40" ]
	[ "${lines[3]}" = 'd="5.6.7.8,5.6.7.8"' ]
	[ "${lines[4]}" = "ip4:5.6.7.8 ~all" ]
}

@test "замена в файле: нет адреса — код 1, файл не тронут" {
	f="${BATS_TEST_TMPDIR}/f"
	echo "x=9.9.9.9" >"$f"
	run _ipc_sed_file 1.2.3.4 5.6.7.8 "$f"
	[ "$status" -eq 1 ]
	[ "$(cat "$f")" = "x=9.9.9.9" ]
}

@test "interfaces: адреса блоков и шлюз" {
	run _ipc_ifaces_addrs "$IF"
	[ "${lines[0]}" = "4 144.31.200.146 255.255.255.255 1" ]
	[ "${lines[1]}" = "11 144.31.97.3 255.255.255.255 0" ]
	[ "${lines[2]}" = "16 185.184.121.91 255.255.255.255 0" ]
}

@test "interfaces: новый адрес меняется местами с основным" {
	_ipc_ifaces_primary 185.184.121.79 185.184.121.91 "$IF"
	run _ipc_ifaces_addrs "$IF"
	[ "${lines[0]}" = "4 185.184.121.91 255.255.255.255 1" ]
	[ "${lines[2]}" = "16 144.31.200.146 255.255.255.255 0" ]
	grep -q 'gateway   10.0.0.1' "$IF"
}

@test "interfaces: уже основной — код 2" {
	_ipc_ifaces_primary 1.1.1.1 185.184.121.91 "$IF"
	run _ipc_ifaces_primary 1.1.1.1 185.184.121.91 "$IF"
	[ "$status" -eq 2 ]
}

@test "interfaces: нового нет, основной старый — старый заменяется" {
	run _ipc_ifaces_primary 144.31.200.146 203.0.113.5 "$IF"
	[ "$status" -eq 0 ]
	grep -q 'address   203.0.113.5' "$IF"
	! grep -q '144.31.200.146' "$IF"
}

@test "interfaces: нового нет и основной не старый — код 3, файл не тронут" {
	cp "$IF" "${IF}.orig"
	run _ipc_ifaces_primary 9.9.9.9 203.0.113.5 "$IF"
	[ "$status" -eq 3 ]
	cmp -s "$IF" "${IF}.orig"
}

@test "interfaces: адрес с /маской и разные маски" {
	cat >"$IF" <<'EOF'
iface eth0 inet static
    address 10.0.0.2/24
    gateway 10.0.0.1
iface eth0:1 inet static
    address 203.0.113.5/32
EOF
	run _ipc_ifaces_primary 1.1.1.1 203.0.113.5 "$IF"
	[ "$status" -eq 4 ]
	sed -i 's#203.0.113.5/32#203.0.113.5/24#' "$IF"
	_ipc_ifaces_primary 1.1.1.1 203.0.113.5 "$IF"
	grep -q 'address 203.0.113.5/24' <(sed -n 2p "$IF")
	grep -q 'address 10.0.0.2/24' <(sed -n 5p "$IF")
}

@test "interfaces: блока со шлюзом нет — код 5" {
	printf 'source /etc/network/interfaces.d/*\n' >"$IF"
	run _ipc_ifaces_primary 1.1.1.1 2.2.2.2 "$IF"
	[ "$status" -eq 5 ]
}

@test "hosts: строка хостера закомментирована, наша пара добавлена" {
	run _ipc_hosts_fix 185.184.121.79 185.184.121.91 cp.landgame.net cp "$H"
	[ "$output" = "185.184.121.91 langame.net langame" ]
	grep -qx '# luckystack: ip-change: 185.184.121.91 langame.net langame' "$H"
	grep -qx '185.184.121.91 cp.landgame.net cp' "$H"
	grep -qx '127.0.0.1	localhost' "$H"
}

@test "hosts: старый адрес в нашей строке меняется, повтор ничего не добавляет" {
	printf '127.0.0.1 localhost\n185.184.121.79 cp.landgame.net cp\n185.184.121.79 other.example\n' >"$H"
	_ipc_hosts_fix 185.184.121.79 185.184.121.91 cp.landgame.net cp "$H"
	grep -qx '185.184.121.91 cp.landgame.net cp' "$H"
	grep -qx '# luckystack: ip-change: 185.184.121.79 other.example' "$H"
	_ipc_hosts_fix 185.184.121.79 185.184.121.91 cp.landgame.net cp "$H"
	[ "$(grep -c 'cp.landgame.net' "$H")" -eq 1 ]
	[ "$(wc -l <"$H")" -eq 3 ]
}

@test "поиск файлов: копии и бэкапы не считаются" {
	d="${BATS_TEST_TMPDIR}/etc"
	mkdir -p "$d/ufw"
	for f in a.conf a.conf.bak hosts.before-ip-change-20261209 ufw/before.rules x.dpkg-old; do echo "ip 1.2.3.4" >"$d/$f"; done
	echo "ip 1.2.3.45" >"$d/b.conf"
	run _ipc_grep_files 1.2.3.4 "$d"
	[ "$(sort <<<"$output" | tr '\n' ' ')" = "$d/a.conf $d/ufw/before.rules " ]
}
