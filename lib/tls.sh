#!/bin/bash
# =============================================================================
# lib/tls.sh — какие версии TLS и HTTP/3 отдаёт nginx (TLS_MODE в setup.conf).
#
#   modern  как ставится: TLS 1.2 и 1.3, HTTP/3 (QUIC), если nginx собран с ним
#   compat  только TLS 1.2, без HTTP/3: строки listen … quic, http3 on и Alt-Svc
#           закомментированы, из ssl_protocols убран TLSv1.3
#
# compat нужен, когда сайты из какой-то сети перестают открываться и есть подозрение, что
# режут TLS 1.3 или QUIC. Правятся nginx.conf, conf.d, vhost'ы сайтов, панели и apps, шаблоны
# ISPConfig в conf-custom (из них ISPConfig пересобирает vhost'ы), копии в sites-frozen и текст
# замороженных vhost'ов в базе панели. Каждая правка помечена, поэтому возврат в modern снимает
# ровно её. nginx при этом не пересобирается, модуль HTTP/3 в нём остаётся.
# Почта (Postfix, Dovecot) не меняется. UDP-порты в фаерволе остаются открытыми, но их никто
# не слушает.
# =============================================================================

TLS_STATE=/var/lib/luckystack/tls.mode
TLS_MARK='#luckystack-tls12# '      # в начале закомментированной строки (после отступа)
TLS_TAIL=' #luckystack-tls12'       # в конце строки ssl_protocols, которую мы написали
TLS_BACKUP_DIR=/var/backups/luckystack
TLS_CC_DIR=/usr/local/ispconfig/server/conf-custom
TLS_STOCK_DIR=/usr/local/ispconfig/server/conf
TLS_MASTERS="nginx_vhost.conf.master nginx_apps.vhost.master nginx_ispconfig.vhost.master"

_tls_valid_mode() { [[ "$1" == modern || "$1" == compat ]]; }

# Правка одного потока: $1 = on (в compat) или off (обратно). Строки читаются как есть,
# перевод строки в конце файла не добавляется и не теряется.
_tls_filter() {
	LS_TLS_DIR="$1" LS_TLS_MARK="$TLS_MARK" LS_TLS_TAIL="$TLS_TAIL" perl -pe '
		BEGIN { $m = $ENV{LS_TLS_MARK}; $t = $ENV{LS_TLS_TAIL}; $on = ($ENV{LS_TLS_DIR} eq "on") }
		if ($on) {
			next if /^\s*#/;
			if (/^\s*(?:\{[a-z_]+\})?listen\s[^;#]*\bquic\b/
			    || /^\s*http3\s+on\s*;/
			    || /^\s*(?:add_header|more_set_headers)\s+["\x27]?alt-svc\b/i) {
				s/^(\s*)/$1$m/;
			} elsif (/^(\s*)((?:\{[a-z_]+\})?ssl_protocols\s[^;#]*\bTLSv1\.3\b[^;#]*;)(.*?)(\r?\n?)\z/) {
				my ($ind, $dir, $rest, $nl) = ($1, $2, $3, $4);
				(my $new = $dir) =~ s/\s+TLSv1\.3\b//g;
				$new =~ s/ssl_protocols\s*;/ssl_protocols TLSv1.2;/;
				# перевод строки тот же, что в файле (текст из формы панели бывает с CRLF)
				$_ = $ind . $m . $dir . $rest . ($nl eq "" ? "\n" : $nl) . $ind . $new . $t . $nl;
			} elsif (/^[^#]*?\b(?:add_header|more_set_headers)\s+["\x27]?alt-svc/i) {
				# Alt-Svc посреди строки (location / { add_header Alt-Svc …; }): вырезаем только его
				my ($body, $nl) = /^(.*?)(\r?\n?)\z/s;
				(my $new = $body) =~ s/(?:add_header\s+["\x27]?alt-svc["\x27]?\s+(?:\x27[^\x27]*\x27|"(?:[^"\\]|\\.)*"|[^\s;]+)(?:\s+always)?|more_set_headers\s+(?:\x27alt-svc:[^\x27]*\x27|"alt-svc:(?:[^"\\]|\\.)*")[^;]*)\s*;\s*//gi;
				if ($new ne $body) {
					my ($ind, $rest) = $body =~ /^(\s*)(.*)\z/s;
					$_ = $ind . $m . $rest . ($nl eq "" ? "\n" : $nl) . $new . $t . $nl;
				}
			}
		} else {
			if (/\Q$t\E\s*\z/) { $_ = ""; next }
			s/^(\s*)\Q$m\E/$1/;
		}
	'
}

# Файлы nginx и шаблоны ISPConfig, которые правим
_tls_files() {
	local f
	for f in /etc/nginx/nginx.conf /etc/nginx/conf.d/*.conf /etc/nginx/sites-available/* \
	         /etc/nginx/sites-frozen/*.vhost "$TLS_CC_DIR"/nginx_*.master; do
		[[ -f "$f" && ! -L "$f" ]] || continue
		case "$f" in *.bak|*.err|*~|*.orig) continue ;; esac
		echo "$f"
	done
}

# Есть ли в файле (или в тексте на stdin) что-то из TLS 1.3 / HTTP/3, не закомментированное
_tls_has_active() {
	grep -qiE '^[[:space:]]*(\{[a-z_]+\})?listen[[:space:]][^;#]*[[:space:]]quic([[:space:];]|$)|^[[:space:]]*http3[[:space:]]+on[[:space:]]*;|^[[:space:]]*(add_header|more_set_headers)[[:space:]]+["'"'"']?alt-svc|^[^#]*[;{[:space:]](add_header|more_set_headers)[[:space:]]+["'"'"']?alt-svc|^[[:space:]]*(\{[a-z_]+\})?ssl_protocols[[:space:]][^;#]*TLSv1\.3' "$@"
}

# Шаблон ISPConfig без нашей копии в conf-custom: ISPConfig берёт стандартный из conf/, а его
# перезаписывают обновления. Для compat делаем копию в conf-custom (ISPConfig предпочитает её);
# после обновления ISPConfig её пересоберёт _ispconfig_confcustom_refresh, а update наложит
# compat заново.
_tls_masters_copy() {
	local m
	[[ -d "$TLS_STOCK_DIR" ]] || return 0
	for m in $TLS_MASTERS; do
		[[ -f "$TLS_STOCK_DIR/$m" && ! -f "$TLS_CC_DIR/$m" ]] || continue
		_tls_has_active "$TLS_STOCK_DIR/$m" || continue
		install -d "$TLS_CC_DIR" && cp -a "$TLS_STOCK_DIR/$m" "$TLS_CC_DIR/$m" \
			&& ui_info "Шаблон ${m}: копия в conf-custom, правка пойдёт в неё."
	done
	return 0
}

# Есть ли у сайтов замороженный текст vhost (колонка появляется с заморозкой vhost)
_tls_db_ready() {
	declare -F _ispc_mysql >/dev/null || return 1
	[[ -f /usr/local/ispconfig/server/lib/config.inc.php ]] || return 1
	[[ "$(_ispc_mysql -NBe "SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='web_domain' AND COLUMN_NAME='freeze_vhost_content'" 2>/dev/null)" == 1 ]]
}

# Текст замороженных vhost'ов в базе: $1 = on|off, $2 = каталог бэкапа. Печатает число изменённых.
_tls_db_apply() {
	local dir="$1" bdir="$2" id n=0 cur new
	_tls_db_ready || { echo 0; return 0; }
	cur="$(mktemp)"; new="$(mktemp)"
	while read -r id; do
		[[ "$id" =~ ^[0-9]+$ ]] || continue
		_ispc_mysql -NBre "SELECT TO_BASE64(freeze_vhost_content) FROM web_domain WHERE domain_id=${id}" 2>/dev/null \
			| base64 -d >"$cur" 2>/dev/null || continue
		[[ -s "$cur" ]] || continue
		_tls_filter "$dir" <"$cur" >"$new" || continue
		cmp -s "$cur" "$new" && continue
		cp "$cur" "$bdir/db-freeze-${id}.vhost"
		if _ispc_mysql -e "UPDATE web_domain SET freeze_vhost_content=FROM_BASE64('$(base64 -w0 <"$new")') WHERE domain_id=${id}" >>"$SETUP_LOG" 2>&1; then
			n=$((n + 1))
		fi
	done < <(_ispc_mysql -NBe "SELECT domain_id FROM web_domain WHERE freeze_vhost_content IS NOT NULL AND freeze_vhost_content<>''" 2>/dev/null)
	rm -f "$cur" "$new"
	echo "$n"
}

# Вернуть базу из бэкапа (если nginx -t не прошёл)
_tls_db_restore() {
	local bdir="$1" f id
	for f in "$bdir"/db-freeze-*.vhost; do
		[[ -f "$f" ]] || continue
		id="${f##*/db-freeze-}"; id="${id%.vhost}"
		[[ "$id" =~ ^[0-9]+$ ]] || continue
		_ispc_mysql -e "UPDATE web_domain SET freeze_vhost_content=FROM_BASE64('$(base64 -w0 <"$f")') WHERE domain_id=${id}" >>"$SETUP_LOG" 2>&1
	done
}

# Сайты, чей vhost ISPConfig собрал уже в compat. ISPConfig при сборке выкидывает из шаблона
# строки-комментарии, поэтому у таких сайтов есть наша строка ssl_protocols с меткой в конце, а
# закомментированных оригиналов нет: вернуть их снятием меток нельзя, только пересборкой.
_tls_orphans() {
	local f d
	for f in /etc/nginx/sites-available/*.vhost; do
		[[ -f "$f" ]] || continue
		d="${f##*/}"; d="${d%.vhost}"
		[[ "$d" == apps || "$d" == ispconfig || "$d" == acme ]] && continue
		grep -qF "$TLS_TAIL" "$f" && ! grep -qF "$TLS_MARK" "$f" && echo "$d"
	done
	return 0
}

# Пересобрать vhost сайтов через ISPConfig (как Tools → Resync, только для этих сайтов) и
# дождаться, пока сервер применит. Печатает, сколько сайтов поставлено на пересборку.
_tls_resync() {
	(($#)) || { echo 0; return 0; }
	[[ -f /usr/local/ispconfig/interface/lib/app.inc.php ]] && command -v php >/dev/null 2>&1 || { echo 0; return 0; }
	local n last t=0 u
	# shellcheck disable=SC2016  # это код PHP, $ раскрывает он
	n="$(php -d display_errors=stderr -r '
		require "/usr/local/ispconfig/interface/lib/config.inc.php";
		$conf["start_session"] = false;
		require "/usr/local/ispconfig/interface/lib/app.inc.php";
		$n = 0;
		foreach (array_slice($argv, 1) as $d) {
			$rec = $app->db->queryOneRecord("SELECT * FROM web_domain WHERE domain = ? AND type IN (\"vhost\", \"vhostsubdomain\", \"vhostalias\")", $d);
			if (!$rec) continue;
			$app->db->datalogUpdate("web_domain", $rec, "domain_id", $rec["domain_id"], true);
			$n++;
		}
		echo $n;' -- "$@" 2>>"${SETUP_LOG:-/dev/null}")"
	[[ "$n" =~ ^[0-9]+$ ]] || n=0
	if ((n)); then
		last="$(_ispc_mysql -NBe "SELECT IFNULL(MAX(datalog_id),0) FROM sys_datalog" 2>/dev/null)"
		while ((t < 300)); do
			u="$(_ispc_mysql -NBe "SELECT IFNULL(MIN(updated),0) FROM server WHERE active=1" 2>/dev/null)"
			[[ "$u" =~ ^[0-9]+$ && "$last" =~ ^[0-9]+$ ]] && ((u >= last)) && break
			/usr/local/ispconfig/server/server.sh >/dev/null 2>&1
			sleep 5; t=$((t + 5))
		done
		((t < 300)) || ui_warn "ISPConfig не пересобрал сайты за 5 минут, они пересоберутся сами при следующем проходе cron."
	fi
	echo "$n"
}

# tls_apply — привести nginx к TLS_MODE
tls_apply() {
	local mode="${TLS_MODE:-modern}" dir f n=0 ndb bdir tmp
	_tls_valid_mode "$mode" || { ui_warn "TLS_MODE: «${mode}» не из modern, compat, оставляю как есть."; return 0; }
	if [[ "${WEBSERVER:-nginx}" != nginx ]] || ! command -v nginx >/dev/null 2>&1; then
		ui_info "Режим TLS меняется только у nginx."; return 0
	fi
	if [[ "${DRY_RUN:-0}" == "1" ]]; then
		ui_info "${UI_D}[dry-run]${UI_NC} режим TLS: ${mode}"; return 0
	fi
	[[ "$mode" == compat ]] && dir=on || dir=off
	[[ "$dir" == on ]] && _tls_masters_copy
	local -a orphans=()
	[[ "$dir" == off ]] && mapfile -t orphans < <(_tls_orphans)

	bdir="${TLS_BACKUP_DIR}/tls-$(date +%Y%m%d-%H%M%S)"
	mkdir -p "$bdir" && chmod 700 "$bdir"
	tmp="$(mktemp)"
	local -a changed=()
	while read -r f; do
		_tls_filter "$dir" <"$f" >"$tmp" || continue
		cmp -s "$f" "$tmp" && continue
		cp -a --parents "$f" "$bdir/" 2>/dev/null
		cat "$tmp" >"$f"
		changed+=("$f"); n=$((n + 1))
	done < <(_tls_files)
	rm -f "$tmp"
	ndb="$(_tls_db_apply "$dir" "$bdir")"

	if ((n + ndb == 0)); then
		rmdir "$bdir" 2>/dev/null
	else
		if nginx -t >>"$SETUP_LOG" 2>&1; then
			systemctl reload nginx >>"$SETUP_LOG" 2>&1 || true
			sleep 3   # прежние процессы nginx отпускают UDP-сокеты не сразу
			ui_info "Изменено файлов: ${n}, замороженных vhost'ов в базе: ${ndb}. Прежние версии: ${bdir}"
		else
			for f in "${changed[@]}"; do cp -a "$bdir$f" "$f"; done
			_tls_db_restore "$bdir"
			nginx -t >>"$SETUP_LOG" 2>&1 && systemctl reload nginx >>"$SETUP_LOG" 2>&1
			ui_error "nginx -t не прошёл, всё вернул как было (см. ${SETUP_LOG}, копии в ${bdir})."
			return 1
		fi
	fi

	if [[ "$mode" == compat ]]; then
		ui_success "nginx отдаёт только TLS 1.2, HTTP/3 выключен. Вернуть: luckyctl tls modern"
		ui_info "Браузеры, запомнившие HTTP/3 (Alt-Svc, до суток), сами перейдут на TCP."
	else
		# сайты, собранные ISPConfig уже в compat, пересобираем по вернувшемуся шаблону
		if ((${#orphans[@]})); then
			ui_info "Пересборка vhost через ISPConfig (собраны в compat): ${orphans[*]}"
			_tls_resync "${orphans[@]}" >/dev/null
		fi
		# vhost панели/apps, если ISPConfig собрал их в compat, добивает обычный шаг установщика
		declare -F _ispconfig_modernize_panel_vhosts >/dev/null && [[ -f /etc/nginx/sites-available/ispconfig.vhost ]] \
			&& _ispconfig_modernize_panel_vhosts >/dev/null
		ui_success "nginx: TLS 1.2 и 1.3$([[ "$(nginx -V 2>&1)" == *--with-http_v3_module* ]] && echo ", HTTP/3 где был")."
	fi
	mkdir -p "${TLS_STATE%/*}" && echo "$mode" >"$TLS_STATE"
	log "tls: режим ${mode}, файлов ${n}, в базе ${ndb}"
	return 0
}

# Принимает ли nginx TLS 1.3 на адресе: 0 да, 1 нет, 2 не проверить
_tls13_probe() {  # $1 порт, $2 имя (SNI)
	command -v openssl >/dev/null 2>&1 || return 2
	timeout 8 openssl s_client -connect "127.0.0.1:$1" -servername "$2" -tls1_3 </dev/null >/dev/null 2>&1 && return 0
	timeout 8 openssl s_client -connect "127.0.0.1:$1" -servername "$2" -tls1_2 </dev/null >/dev/null 2>&1 && return 1
	return 2
}

# Строки для luckyctl check (рядом с HTTP/3)
tls_hc() {
	[[ "${TLS_MODE:-modern}" == compat ]] || return 0
	local cfg left
	cfg="$(nginx -T 2>/dev/null)"
	left="$(_tls_has_active <<<"$cfg" && echo y)"
	if [[ -n "$left" ]]; then
		_hc_warn "TLS_MODE=compat, но в конфиге nginx остались TLS 1.3 или HTTP/3: luckyctl tls compat"
	else
		_hc_ok "TLS: только 1.2, HTTP/3 выключен (TLS_MODE=compat)"
	fi
	if ss -H -lnu 2>/dev/null | awk '{print $4}' | grep -qE '[:.]443$'; then
		_hc_warn "TLS_MODE=compat, но nginx слушает UDP/443 (QUIC): luckyctl tls compat"
	fi
	if [[ -n "${SERVER_FQDN:-}" && -f /etc/nginx/conf.d/10-host-fqdn.conf ]]; then
		_tls13_probe 443 "$SERVER_FQDN"
		[[ $? == 0 ]] && _hc_warn "TLS_MODE=compat, но ${SERVER_FQDN}:443 принимает TLS 1.3"
	fi
	return 0
}

# luckyctl tls [modern|compat]
run_tls_mode() {
	require_root
	ui_header "TLS и HTTP/3 в nginx"
	local arg="${TLS_ARG:-}" rc=0 cfg port
	if [[ -n "$arg" ]]; then
		_tls_valid_mode "$arg" || { ui_error "Нужно modern или compat."; return 1; }
		local prev="${TLS_MODE:-modern}"
		config_set TLS_MODE "$arg"
		TLS_MODE="$arg"
		if ! tls_apply; then
			config_set TLS_MODE "$prev"; TLS_MODE="$prev"
			ui_info "Режим остался прежним: ${prev}"
			rc=1
		fi
		echo ""
	fi
	ui_info "Режим: ${TLS_MODE:-modern}"
	cfg="$(nginx -T 2>/dev/null)"
	if grep -qE '^[[:space:]]*(\{[a-z_]+\})?ssl_protocols[[:space:]][^;#]*TLSv1\.3' <<<"$cfg"; then
		ui_info "TLS 1.3 в конфиге: есть"
	else
		ui_info "TLS 1.3 в конфиге: нет"
	fi
	if ss -H -lnu 2>/dev/null | awk '{print $4}' | grep -qE '[:.]443$'; then
		ui_info "HTTP/3 (UDP/443): слушает"
	else
		ui_info "HTTP/3 (UDP/443): не слушает"
	fi
	if [[ -n "${SERVER_FQDN:-}" && -f /etc/nginx/conf.d/10-host-fqdn.conf ]]; then
		_tls13_probe 443 "$SERVER_FQDN"
		case $? in
			0) ui_info "${SERVER_FQDN}:443 принимает TLS 1.3" ;;
			1) ui_info "${SERVER_FQDN}:443 TLS 1.3 не принимает, TLS 1.2 принимает" ;;
		esac
	fi
	port="${ISPCONFIG_PANEL_PORT:-}"
	if [[ "$port" =~ ^[0-9]+$ && -f /etc/nginx/sites-available/ispconfig.vhost ]]; then
		_tls13_probe "$port" "${SERVER_FQDN:-localhost}"
		case $? in
			0) ui_info "Панель :${port} принимает TLS 1.3" ;;
			1) ui_info "Панель :${port} TLS 1.3 не принимает, TLS 1.2 принимает" ;;
		esac
	fi
	[[ -n "$arg" ]] || ui_info "Сменить: luckyctl tls modern | compat"
	return $rc
}
