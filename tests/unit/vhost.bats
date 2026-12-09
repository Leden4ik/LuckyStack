#!/usr/bin/env bats
# Модернизация vhost панели: http2, TLSv1.3, QUIC и дубли заголовков безопасности

load helpers

setup() {
	load_libs ui ispconfig
	V="${BATS_TEST_TMPDIR}/ispconfig.vhost"
	export LS_NGINX_CONF="${BATS_TEST_TMPDIR}/nginx.conf"
	cat >"$V" <<'EOF'
server {
        listen 8080 ssl http2;
        server_name _;
        ssl_protocols TLSv1.2;
        add_header X-Content-Type-Options nosniff always;
        add_header X-Frame-Options SAMEORIGIN always;
        add_header Referrer-Policy same-origin always;
        add_header Strict-Transport-Security "max-age=15768000" always;
}
EOF
}

with_global_headers() {
	cat >"$LS_NGINX_CONF" <<'EOF'
http {
    more_set_headers 'X-Content-Type-Options: nosniff' always;
    more_set_headers 'X-Frame-Options: SAMEORIGIN' always;
    more_set_headers 'Referrer-Policy: strict-origin-when-cross-origin' always;
}
EOF
}

@test "http2 из listen переносится в http2 on, TLSv1.3 добавляется" {
	: >"$LS_NGINX_CONF"
	_modernize_vhost_file "$V" n
	grep -q '^ *listen 8080 ssl;' "$V"
	grep -q '^ *http2 on;' "$V"
	grep -q 'ssl_protocols TLSv1.2 TLSv1.3;' "$V"
}

@test "без глобальных заголовков свои заголовки панели остаются" {
	: >"$LS_NGINX_CONF"
	_modernize_vhost_file "$V" n
	grep -q 'add_header X-Frame-Options' "$V"
	grep -q 'add_header Referrer-Policy same-origin' "$V"
}

@test "при глобальных заголовках дубли убираются, Referrer-Policy панели остаётся строгим" {
	with_global_headers
	_modernize_vhost_file "$V" n
	! grep -q 'add_header X-Content-Type-Options' "$V"
	! grep -q 'add_header X-Frame-Options' "$V"
	grep -q "more_set_headers 'Referrer-Policy: same-origin' always;" "$V"
	grep -q 'Strict-Transport-Security' "$V"
}

@test "HTTP/3: добавляются http3 on, Alt-Svc и quic-listen" {
	: >"$LS_NGINX_CONF"
	_modernize_vhost_file "$V" y
	grep -q '^ *http3 on;' "$V"
	grep -q "Alt-Svc 'h3=\":8080\"" "$V"
	grep -q 'listen 8080 quic reuseport;' "$V"
}

@test "повторный прогон ничего не меняет" {
	with_global_headers
	_modernize_vhost_file "$V" y
	cp "$V" "${V}.1"
	run _modernize_vhost_file "$V" y
	[ "$status" -eq 2 ]
	cmp -s "$V" "${V}.1"
}

apps_master() {
	M="${BATS_TEST_TMPDIR}/nginx_apps.vhost.master"
	cat >"$M" <<'EOF2'
server {
        listen {apps_vhost_ip}{apps_vhost_port} {ssl_on};
        listen [::]:{apps_vhost_port} {ssl_on} ipv6only=on;

        {ssl_comment}ssl_protocols TLSv1.2;
        {ssl_comment}ssl_certificate /usr/local/ispconfig/interface/ssl/ispserver.crt;

        server_name {apps_vhost_servername};
}
EOF2
}

@test "шаблон apps: TLSv1.3, ssl вместо {ssl_on}, HTTP/3 с подстановкой порта" {
	: >"$LS_NGINX_CONF"
	apps_master
	_modernize_vhost_file "$M" y 1
	grep -q '^ *listen {apps_vhost_ip}{apps_vhost_port} ssl;' "$M"
	grep -q '^ *listen {apps_vhost_ip}{apps_vhost_port} quic reuseport;' "$M"
	grep -q '^ *listen \[::\]:{apps_vhost_port} ssl ipv6only=on;' "$M"
	grep -q '^ *listen \[::\]:{apps_vhost_port} quic reuseport;' "$M"
	grep -q '{ssl_comment}ssl_protocols TLSv1.2 TLSv1.3;' "$M"
	grep -q "Alt-Svc 'h3=\":{apps_vhost_port}\"" "$M"
	grep -q '^ *http2 on;' "$M"
	! grep -q '{ssl_on}' "$M"
}

@test "шаблон apps: повторный прогон ничего не меняет, метка одна" {
	: >"$LS_NGINX_CONF"
	apps_master
	_modernize_vhost_file "$M" y 1
	cp "$M" "${M}.1"
	run _modernize_vhost_file "$M" y 1
	[ "$status" -eq 2 ]
	cmp -s "$M" "${M}.1"
	[ "$(grep -c 'luckystack: vhost-modernized' "$M")" -eq 1 ]
}

@test "шаблон без tok: {ssl_on} остаётся, порт не подставляется" {
	: >"$LS_NGINX_CONF"
	apps_master
	_modernize_vhost_file "$M" n
	grep -q '{ssl_on}' "$M"
	grep -q '{ssl_comment}ssl_protocols TLSv1.2 TLSv1.3;' "$M"
}
