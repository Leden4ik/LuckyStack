#!/usr/bin/env bats
# Откуда можно входить API-пользователю Roundcube и каталоги без просмотра для всех.

load helpers

setup() {
	load_libs security rcplugins
	DB="${BATS_TEST_TMPDIR}/ips"; : >"$DB"
	SERVER_FQDN=server.example.com RCPLUGINS_API_IPS=""
	config_set() { printf -v "$1" '%s' "$2"; }
	getent() { echo "198.51.100.10 STREAM server.example.com"; }
	ip() { printf '%s\n' '2: ens3    inet 198.51.100.10/24 scope global ens3' '2: ens3    inet6 2001:db8::5/64 scope global' '3: docker0    inet 172.17.0.1/16 scope global docker0'; }
	# вместо базы один файл со списком адресов
	_rc_mysql() {
		case "$*" in
			*"CONCAT('='"*) echo "=$(cat "$DB")" ;;
			*SELECT*) cat "$DB" ;;
			*"SET remote_ips='"*) sed -E "s/.*remote_ips='([^']*)'.*/\1/" <<<"$*" >"$DB" ;;
		esac
	}
	_rc_soap_login_test() { if [ -n "${LOGIN:-}" ]; then echo "$LOGIN"; elif [ -s "$DB" ] && [ -n "${NAT:-}" ] && [ -n "$(cat "$DB")" ]; then echo FAIL; else echo OK; fi; }
	WANT="127.0.0.1,::1,198.51.100.10,2001:db8::5"
}

@test "API: список из адресов сервера, без docker и повторов" {
	[ "$(_rc_api_ips)" = "$WANT" ]
}

@test "API: пустой список ограничивается, повтор ничего не меняет" {
	_rc_api_ips_sync u; [ "$(cat "$DB")" = "$WANT" ]; [ "$RCPLUGINS_API_IPS" = "$WANT" ]
	_rc_api_ips_sync u; [ "$(cat "$DB")" = "$WANT" ]
}

@test "API: заданное вручную не трогается, и свой список, и снятое ограничение" {
	echo 203.0.113.7 >"$DB"; _rc_api_ips_sync u; [ "$(cat "$DB")" = 203.0.113.7 ]
	RCPLUGINS_API_IPS="$WANT"; : >"$DB"; _rc_api_ips_sync u; [ -z "$(cat "$DB")" ]
}

@test "API: вход с ограничением не прошёл или не проверить: как было" {
	NAT=1; _rc_api_ips_sync u; [ -z "$(cat "$DB")" ]; [ -z "$RCPLUGINS_API_IPS" ]
	NAT=""; LOGIN=NOSOAP; _rc_api_ips_sync u; [ -z "$(cat "$DB")" ]
}

@test "API: свой список обновляется под новые адреса сервера" {
	RCPLUGINS_API_IPS="127.0.0.1,198.51.100.9"; echo "$RCPLUGINS_API_IPS" >"$DB"
	_rc_api_ips_sync u; [ "$(cat "$DB")" = "$WANT" ]
}

@test "API: смена IP меняет только точное совпадение, список остаётся нашим" {
	echo "127.0.0.1,198.51.100.1,198.51.100.10" >"$DB"
	RCPLUGINS_API_IPS="127.0.0.1,198.51.100.10,198.51.100.10"   # setup.conf после замены адреса
	_rc_api_ips_replace 198.51.100.1 198.51.100.10
	[ "$(cat "$DB")" = "127.0.0.1,198.51.100.10" ]
	[ "$RCPLUGINS_API_IPS" = "127.0.0.1,198.51.100.10" ]
	_rc_api_ips_replace 198.51.100.1 192.0.2.1
	[ "$(cat "$DB")" = "127.0.0.1,198.51.100.10" ]
}

@test "каталоги: 755 → 711, у необычных прав только просмотр, SEC_DIR_LISTING=y не трогает" {
	export SEC_DIRS_ROOT="${BATS_TEST_TMPDIR}/r"; r="$SEC_DIRS_ROOT"
	mkdir -p "$r/var/www/clients/client1/web1" "$r/var/log/ispconfig/httpd/a.example" "$r/var/vmail"
	chmod 755 "$r/var/www" "$r/var/www/clients" "$r/var/www/clients/client1" "$r/var/www/clients/client1/web1" "$r/var/vmail"
	chmod 2775 "$r/var/log/ispconfig/httpd"
	SEC_DIR_LISTING=y _security_dir_listing; [ "$(stat -c %a "$r/var/vmail")" = 755 ]
	DRY_RUN=1 _security_dir_listing; [ "$(stat -c %a "$r/var/vmail")" = 755 ]
	_security_dir_listing; _security_dir_listing
	for d in www www/clients www/clients/client1 vmail; do [ "$(stat -c %a "$r/var/$d")" = 711 ]; done
	[ "$(stat -c %a "$r/var/log/ispconfig/httpd")" = 2771 ]
	[ "$(stat -c %a "$r/var/www/clients/client1/web1")" = 755 ]
}
