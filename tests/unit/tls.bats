#!/usr/bin/env bats
# Режим TLS: compat комментирует QUIC, http3 и Alt-Svc, убирает TLSv1.3, modern возвращает байт в байт

load helpers

setup() {
	load_libs ui core tls
	IN="${BATS_TEST_TMPDIR}/vhost"
	cat >"$IN" <<'VH'
server {
        listen 203.0.113.10:443 ssl;
        listen <tmpl_var name='ip_address'>:<tmpl_var name='https_port'> quic;
    listen [::]:443 quic reuseport ipv6only=on;
        #luckystack-ipv6-off# listen [::]:443 quic;
        http2 on;
	http3 on;
	add_header Alt-Svc 'h3=":<tmpl_var name='https_port'>"; ma=86400' always;
        location / {
            add_header alt-svc 'h3=":443"; ma=86400';
            more_set_headers 'Alt-Svc: h3=":443"';
        }
        ssl_protocols TLSv1.3 TLSv1.2;
    {ssl_comment}ssl_protocols TLSv1.2 TLSv1.3;
    ssl_protocols TLSv1.3;
    ssl_protocols TLSv1.2;
    # listen 443 quic reuseport;
}
VH
	printf 'quic_bpf on;' >>"$IN"
}

@test "compat: не остаётся ни QUIC, ни http3, ни Alt-Svc, ни TLSv1.3" {
	_tls_filter on <"$IN" >"$IN.on"
	run _tls_has_active "$IN.on"
	[ "$status" -ne 0 ]
	run _tls_has_active "$IN"
	[ "$status" -eq 0 ]
	grep -qxF '        ssl_protocols TLSv1.2; #luckystack-tls12' "$IN.on"
	grep -qxF '    {ssl_comment}ssl_protocols TLSv1.2; #luckystack-tls12' "$IN.on"
	grep -qxF '    ssl_protocols TLSv1.2; #luckystack-tls12' "$IN.on"
	grep -qxF '        listen 203.0.113.10:443 ssl;' "$IN.on"
	grep -qxF '    # listen 443 quic reuseport;' "$IN.on"
	grep -qxF '        #luckystack-ipv6-off# listen [::]:443 quic;' "$IN.on"
}

@test "compat повторно ничего не меняет" {
	_tls_filter on <"$IN" >"$IN.on"
	_tls_filter on <"$IN.on" >"$IN.on2"
	cmp "$IN.on" "$IN.on2"
}

@test "modern возвращает файл байт в байт, последняя строка без перевода строки тоже" {
	_tls_filter on <"$IN" >"$IN.on"
	_tls_filter off <"$IN.on" >"$IN.off"
	cmp "$IN" "$IN.off"
}

@test "текст с CRLF (из формы панели) возвращается байт в байт" {
	sed 's/$/\r/' "$IN" >"$IN.crlf"
	_tls_filter on <"$IN.crlf" >"$IN.on"
	run _tls_has_active "$IN.on"
	[ "$status" -ne 0 ]
	_tls_filter off <"$IN.on" >"$IN.off"
	cmp "$IN.crlf" "$IN.off"
}

@test "Alt-Svc посреди строки вырезается, остальное в строке остаётся" {
	printf '%s\n' "        location /a { add_header Alt-Svc 'h3=\":443\"; ma=86400' always; return 200; }" \
		"        location /b { add_header X-B 1; more_set_headers 'Alt-Svc: h3=\":443\"'; }" >"$IN.mid"
	_tls_filter on <"$IN.mid" >"$IN.on"
	grep -qxF '        location /a { return 200; } #luckystack-tls12' "$IN.on"
	grep -qxF '        location /b { add_header X-B 1; } #luckystack-tls12' "$IN.on"
	run _tls_has_active "$IN.on"
	[ "$status" -ne 0 ]
	_tls_filter off <"$IN.on" >"$IN.off"
	cmp "$IN.mid" "$IN.off"
}

@test "modern на нетронутом файле ничего не меняет" {
	_tls_filter off <"$IN" >"$IN.off"
	cmp "$IN" "$IN.off"
}
