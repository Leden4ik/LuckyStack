#!/bin/bash
# =============================================================================
# lib/ipchange.sh — смена внешнего IPv4 сервера: luckyctl ip-change СТАРЫЙ НОВЫЙ
#
# Нужна, когда хостер выдаёт новый адрес (старый заблокировали, переезд в другую сеть).
# Новый адрес уже должен быть на интерфейсе: команда его не добавляет, а делает основным
# и переносит на него всё, что было на старом:
#   сеть       исходящий адрес (маршрут src) сразу и в /etc/network/interfaces (ifupdown);
#   /etc/hosts строка «НОВЫЙ полное-имя короткое», строки хостера на эти адреса закомментированы;
#   ISPConfig  A- и TXT-записи DNS, адрес сервера (server_ip, server.config), сайты на этом IP,
#              всё через datalog, зоны пересобирает и подписывает сам ISPConfig;
#   остальное  setup.conf, fail2ban ignoreip, rspamd local.d, Postfix, доверенные IP панели,
#              allowlist'ы CrowdSec; с --with-env ещё .env сайтов (Laravel: config:cache).
# До правок снимок в /var/backups/luckystack/ip-change-ДАТА: /etc, база ISPConfig, адреса и
# маршруты, apps.vhost. ISPConfig при смене адреса перегенерирует apps.vhost; если пропали
# наши правки (HTTP/3, TLS 1.3), файл возвращается из снимка.
# PTR нового адреса и glue NS у регистратора команда не меняет, только напоминает.
# =============================================================================

IPC_BACKUP_ROOT="${IPC_BACKUP_ROOT:-/var/backups/luckystack}"
IPC_HOSTS="${IPC_HOSTS:-/etc/hosts}"
IPC_IFACES="${IPC_IFACES:-/etc/network/interfaces}"
IPC_WWW="${IPC_WWW:-/var/www}"
IPC_ISPC_IFACE_LIB=/usr/local/ispconfig/interface/lib
IPC_TRUSTED_SYNC=/usr/local/ispconfig/server/scripts/ss-trusted-sync.php
IPC_APPS_VHOSTS="/etc/nginx/sites-available/apps.vhost /etc/apache2/sites-available/apps.vhost"
IPC_WAIT="${IPC_WAIT:-240}"   # сколько ждать, пока ISPConfig применит datalog, секунд

_ipc_valid() {
	local ip="$1" o
	[[ "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
	for o in "${BASH_REMATCH[@]:1}"; do ((10#$o <= 255)) || return 1; done
	return 0
}

# Регулярное выражение (ERE) для адреса целиком: 1.2.3.4 не совпадает с 11.2.3.45
_ipc_re() { printf '(^|[^0-9.])%s([^0-9]|$)' "${1//./\\.}"; }

# Заменить адрес в файле на месте. 0, если что-то поменялось.
_ipc_sed_file() {
	local old="$1" new="$2" f="$3" re
	re="$(_ipc_re "$old")"
	grep -qE "$re" "$f" 2>/dev/null || return 1
	# два прохода: соседние вхождения через один символ первый проход пропускает
	sed -i -E "s/${re}/\\1${new}\\2/g; s/${re}/\\1${new}\\2/g" "$f"
}

# Файлы, где встречается адрес (без копий и бэкапов)
_ipc_grep_files() {
	local old="$1"; shift
	grep -rlIE "$(_ipc_re "$old")" "$@" 2>/dev/null \
		| grep -vE '(\.bak|\.orig|\.old|~|\.dpkg-[a-z]+|\.ucf-[a-z]+|\.save)$|\.before-[^/]*$' || true
}

# Адрес на этом сервере? (есть на каком-то интерфейсе)
_ipc_local_ip() { ip -4 -o addr show 2>/dev/null | grep -qE "inet ${1//./\\.}/"; }

# Исходящий адрес по маршруту по умолчанию
_ipc_src_ip() { ip -4 route get 1.1.1.1 2>/dev/null | grep -oP 'src \K[0-9.]+' | head -1; }

# --- ifupdown: в каких строках какие адреса ---------------------------------
# Печатает «номер_строки адрес маска есть_шлюз» для каждого iface inet static.
# Маска из netmask или /NN в address; шлюз = в этом блоке есть gateway.
_ipc_ifaces_addrs() {
	local f="${1:-$IPC_IFACES}"
	[[ -f "$f" ]] || return 0
	awk '
		function flush() { if (al) print al, addr, mask, gw; al = 0; addr = ""; mask = ""; gw = 0 }
		/^[[:space:]]*#/ { next }
		/^[[:space:]]*(iface|auto|allow-|mapping|source)/ { flush() }
		$1 == "address" { al = NR; split($2, a, "/"); addr = a[1]; if (a[2] != "") mask = "/" a[2] }
		$1 == "netmask" { mask = $2 }
		$1 == "gateway" { gw = 1 }
		END { flush() }' "$f"
}

# Сделать НОВЫЙ основным адресом (блок со шлюзом) в interfaces. Коды: 0 поменял,
# 2 уже основной, 3 нового в файле нет, 4 маски разные (не трогаю), 5 нет блока со шлюзом.
# Если в файле нет нового, но основной = старый, старый заменяется новым (код 0).
_ipc_ifaces_primary() {
	local old="$1" new="$2" f="${3:-$IPC_IFACES}"
	local p_line="" p_addr="" p_mask="" n_line="" n_mask="" l a m g
	while read -r l a m g; do
		[[ "$g" == 1 && -z "$p_line" ]] && { p_line="$l"; p_addr="$a"; p_mask="$m"; }
		[[ "$a" == "$new" && -z "$n_line" ]] && { n_line="$l"; n_mask="$m"; }
	done < <(_ipc_ifaces_addrs "$f")
	[[ -n "$p_line" ]] || return 5
	[[ "$p_addr" == "$new" ]] && return 2
	if [[ -z "$n_line" ]]; then
		[[ "$p_addr" == "$old" ]] || return 3
		sed -i -E "${p_line}s/(address[[:space:]]+)${old//./\\.}/\\1${new}/" "$f"
		return 0
	fi
	[[ "$p_mask" == "$n_mask" ]] || return 4
	# меняем адреса местами, маски и остальное в блоках остаются
	sed -i -E "${p_line}s/(address[[:space:]]+)${p_addr//./\\.}/\\1${new}/; ${n_line}s/(address[[:space:]]+)${new//./\\.}/\\1${p_addr}/" "$f"
	return 0
}

# --- /etc/hosts -------------------------------------------------------------
# Строки со старым или новым адресом без нашего полного имени закомментировать (шаблон хостера:
# «НОВЫЙ чужое-имя»), в строках с нашим именем старый адрес заменить, пары «полное короткое»
# нет — дописать. Печатает закомментированные строки.
_ipc_hosts_fix() {
	local old="$1" new="$2" fqdn="$3" short="$4" f="${5:-$IPC_HOSTS}" n
	[[ -f "$f" ]] || return 0
	for n in $(awk -v o="$old" -v w="$new" -v fq="$fqdn" '/^[[:space:]]*#/ || NF < 2 {next}
		$1 == o || $1 == w { mine = 0; for (i = 2; i <= NF; i++) if ($i == fq) mine = 1; if (!mine) print NR }' "$f"); do
		sed -n "${n}p" "$f"
		sed -i "${n}s/^/# luckystack: ip-change: /" "$f"
	done
	awk -v o="$old" -v w="$new" -v fq="$fqdn" '!/^[[:space:]]*#/ && $1 == o { for (i = 2; i <= NF; i++) if ($i == fq) { $0 = w substr($0, index($0, $1) + length($1)); break } } { print }' "$f" >"${f}.ipc.$$" \
		&& cat "${f}.ipc.$$" >"$f"; rm -f "${f}.ipc.$$"
	[[ -n "$fqdn" ]] || return 0
	if declare -F _hosts_has_pair >/dev/null && _hosts_has_pair "$fqdn" "$short" "$f"; then return 0; fi
	awk -v fq="$fqdn" -v s="$short" '/^[[:space:]]*#/ {next} { a=0; b=0; for (i = 2; i <= NF; i++) { if ($i == fq) a=1; if ($i == s) b=1 } if (a && b) f=1 } END { exit !f }' "$f" && return 0
	printf '%s %s %s\n' "$new" "$fqdn" "$short" >>"$f"
}

# --- ISPConfig (PHP через datalog) ------------------------------------------
# _ipc_ispc plan|apply СТАРЫЙ НОВЫЙ: печатает строки «вид<TAB>что». В apply меняет.
_ipc_ispc() {
	[[ -f "$IPC_ISPC_IFACE_LIB/app.inc.php" ]] && command -v php >/dev/null 2>&1 || return 0
	# shellcheck disable=SC2016  # это код PHP, $ раскрывает он
	php -d display_errors=stderr -r '
		require "/usr/local/ispconfig/interface/lib/config.inc.php";
		$conf["start_session"] = false;
		require "/usr/local/ispconfig/interface/lib/app.inc.php";
		$app->uses("validate_dns");
		list(, $mode, $old, $new) = $argv;
		$apply = $mode === "apply";
		$re = "/(?<![0-9.])" . preg_quote($old, "/") . "(?![0-9])/";
		$zones = array();
		foreach ($app->db->queryAllRecords("SELECT r.id, r.zone, r.name, r.type, r.data, s.origin FROM dns_rr r JOIN dns_soa s ON s.id = r.zone WHERE (r.type = ? AND r.data = ?) OR (r.type = ? AND r.data LIKE ?) ORDER BY s.origin, r.name", "A", $old, "TXT", "%".$old."%") as $r) {
			if ($r["type"] === "TXT" && !preg_match($re, $r["data"])) continue;
			$name = ($r["name"] === "" || $r["name"] === "@" || $r["name"] === $r["origin"]) ? rtrim($r["origin"], ".") : (substr($r["name"], -1) === "." ? rtrim($r["name"], ".") : $r["name"] . "." . rtrim($r["origin"], "."));
			echo "dns\t" . $r["type"] . " " . $name . "\n";
			if ($r["type"] === "A" && preg_match("/^ns[0-9]*\\./", $name)) echo "glue\t" . $name . "\n";
			$zones[$r["zone"]] = $r["origin"];
			if ($apply) $app->db->datalogUpdate("dns_rr", array("data" => preg_replace($re, $new, $r["data"]), "stamp" => date("Y-m-d H:i:s")), "id", $r["id"]);
		}
		foreach ($zones as $id => $origin) {
			echo "zone\t" . rtrim($origin, ".") . "\n";
			if (!$apply) continue;
			$soa = $app->db->queryOneRecord("SELECT serial FROM dns_soa WHERE id = ?", $id);
			$app->db->datalogUpdate("dns_soa", array("serial" => $app->validate_dns->increase_serial($soa["serial"])), "id", $id);
		}
		foreach ($app->db->queryAllRecords("SELECT server_ip_id FROM server_ip WHERE ip_address = ?", $old) as $r) {
			echo "server_ip\t" . $r["server_ip_id"] . "\n";
			if ($apply) $app->db->datalogUpdate("server_ip", array("ip_address" => $new), "server_ip_id", $r["server_ip_id"]);
		}
		foreach ($app->db->queryAllRecords("SELECT server_id, server_name, config FROM server") as $s) {
			if (!preg_match($re, $s["config"])) continue;
			echo "server\t" . $s["server_name"] . "\n";
			if ($apply) $app->db->datalogUpdate("server", array("config" => preg_replace($re, $new, $s["config"])), "server_id", $s["server_id"]);
		}
		foreach ($app->db->queryAllRecords("SELECT domain_id, domain FROM web_domain WHERE ip_address = ?", $old) as $r) {
			echo "web\t" . $r["domain"] . "\n";
			if ($apply) $app->db->datalogUpdate("web_domain", array("ip_address" => $new), "domain_id", $r["domain_id"]);
		}' -- "$@" 2>>"${SETUP_LOG:-/dev/null}"
}

# Последняя запись datalog и что из неё уже применил этот сервер
_ipc_datalog_max() { _ispc_mysql -N -B -e "SELECT IFNULL(MAX(datalog_id),0) FROM sys_datalog" 2>/dev/null | tail -1; }
_ipc_server_updated() {
	local id
	id="$(grep -oP "\\\$conf\['server_id'\]\s*=\s*'?\K[0-9]+" /usr/local/ispconfig/server/lib/config.inc.php 2>/dev/null | head -1)"
	_ispc_mysql -N -B -e "SELECT IFNULL(updated,0) FROM server WHERE server_id=${id:-1}" 2>/dev/null | tail -1
}

# Ждать, пока сервер ISPConfig применит datalog до записи $1 (cron server.sh раз в минуту)
_ipc_wait_datalog() {
	local target="$1" t=0 u
	[[ "$target" =~ ^[0-9]+$ ]] || return 0
	while ((t < IPC_WAIT)); do
		u="$(_ipc_server_updated)"
		[[ "$u" =~ ^[0-9]+$ ]] && ((u >= target)) && return 0
		sleep 5; t=$((t + 5))
	done
	return 1
}

# Наши правки apps.vhost пережили перегенерацию? Если нет — вернуть из снимка.
_ipc_apps_vhost_check() {
	local dir="$1" old="$2" new="$3" f b
	for f in $IPC_APPS_VHOSTS; do
		b="$dir/files/$(cut -d/ -f3 <<<"$f")-apps.vhost"
		[[ -f "$b" && -f "$f" ]] || continue
		grep -qF '# luckystack: vhost-modernized' "$b" || continue
		grep -qF '# luckystack: vhost-modernized' "$f" && continue
		cp -p "$f" "$dir/files/$(cut -d/ -f3 <<<"$f")-apps.vhost.ispconfig-regen"
		cp -p "$b" "$f"
		_ipc_sed_file "$old" "$new" "$f" || true
		ui_warn "ISPConfig перегенерировал ${f} без наших правок (HTTP/3, TLS 1.3): возвращён из снимка."
		if [[ "$f" == /etc/nginx/* ]]; then
			nginx -t >>"$SETUP_LOG" 2>&1 && systemctl reload nginx >>"$SETUP_LOG" 2>&1 || { cp -p "$dir/files/nginx-apps.vhost.ispconfig-regen" "$f"; ui_error "nginx -t не прошёл, оставлен файл ISPConfig."; }
		else
			apache2ctl configtest >>"$SETUP_LOG" 2>&1 && systemctl reload apache2 >>"$SETUP_LOG" 2>&1 || true
		fi
	done
}

# .env сайтов, где встречается адрес
_ipc_env_files() {
	[[ -d "$IPC_WWW" ]] || return 0
	find "$IPC_WWW" -maxdepth 6 -name .env -type f 2>/dev/null | while read -r f; do
		grep -qE "$(_ipc_re "$1")" "$f" 2>/dev/null && printf '%s\n' "$f"
	done | sort -u
}

# Laravel рядом с .env: пересобрать кеш настроек и перезапустить очереди от владельца
_ipc_laravel_refresh() {
	local d u
	d="$(dirname "$1")"
	[[ -f "$d/artisan" ]] || return 0
	u="$(stat -c %U "$1")"
	if [[ -f "$d/bootstrap/cache/config.php" ]]; then
		(cd "$d" && runuser -u "$u" -- php artisan config:cache >>"$SETUP_LOG" 2>&1) \
			&& ui_success "${d}: config:cache" || ui_warn "${d}: config:cache не прошёл, см. журнал"
	fi
	(cd "$d" && runuser -u "$u" -- php artisan queue:restart >>"$SETUP_LOG" 2>&1) || true
}

# «имя<TAB>описание записи» allowlist'ов CrowdSec, где есть адрес $1
_ipc_cs_allowlists() {
	# shellcheck disable=SC2016  # это код PHP, $ раскрывает он
	cscli allowlists list -o json 2>/dev/null | php -r '
		foreach ((array)json_decode(stream_get_contents(STDIN), true) as $a) {
			if (!is_array($a) || !isset($a["name"]) || $a["name"] === "luckystack-trusted") continue;
			foreach ((array)($a["items"] ?? array()) as $it) {
				if (($it["value"] ?? "") !== $argv[1]) continue;
				echo $a["name"], "\t", preg_replace("/[\t\r\n]+/", " ", (string)($it["description"] ?? "")), "\n";
			}
		}' -- "$1" 2>/dev/null
}

# Снимок до правок
_ipc_snapshot() {
	local dir="$1" f def=()
	mkdir -p "$dir/files" && chmod 700 "$dir" || return 1
	tar czf "$dir/etc.tgz" -C / etc 2>>"$SETUP_LOG" || return 1
	if [[ -f /root/.my.cnf ]]; then def=(--defaults-file=/root/.my.cnf)
	elif [[ -f /etc/mysql/debian.cnf ]]; then def=(--defaults-file=/etc/mysql/debian.cnf); fi
	if command -v mariadb-dump >/dev/null 2>&1 && [[ -f "$IPC_ISPC_IFACE_LIB/app.inc.php" ]]; then
		mariadb-dump "${def[@]}" --single-transaction dbispconfig 2>>"$SETUP_LOG" | gzip >"$dir/dbispconfig.sql.gz"
		((PIPESTATUS[0] == 0)) || return 1
	fi
	ip addr >"$dir/ip-addr.txt" 2>&1; ip route >"$dir/ip-route.txt" 2>&1
	for f in $IPC_APPS_VHOSTS; do [[ -f "$f" ]] && cp -p "$f" "$dir/files/$(cut -d/ -f3 <<<"$f")-apps.vhost"; done
	(cd "$dir" && find . -type f ! -name SHA256SUMS -exec sha256sum {} + >SHA256SUMS)
	return 0
}

run_ipchange_mode() {
	require_root
	ui_header "Смена IP сервера"
	local old="${IPC_OLD:-}" new="${IPC_NEW:-}" dry="${DRY_RUN:-0}"
	if ! _ipc_valid "$old" || ! _ipc_valid "$new" || [[ "$old" == "$new" ]]; then
		ui_error "Нужно два разных IPv4: luckyctl ip-change СТАРЫЙ НОВЫЙ [--with-env] [--dry-run]"
		return 1
	fi
	if ! _ipc_local_ip "$new"; then
		if [[ "$dry" == 1 ]]; then ui_warn "Адреса ${new} нет на интерфейсах сервера (dry-run продолжаю)."
		else ui_error "Адреса ${new} нет на интерфейсах сервера. Сначала хостер или вы добавляете его, потом эта команда."; return 1; fi
	fi
	_ipc_local_ip "$old" && ui_info "${old} пока ещё на интерфейсе, его не снимаю."

	local fqdn="${SERVER_FQDN:-$(hostname -f 2>/dev/null)}" short re
	[[ "$fqdn" == *.* ]] || fqdn="$(awk '/^[[:space:]]*#/{next} NF>2 && $2 ~ /\./ && $1 !~ /^127\./ {print $2; exit}' "$IPC_HOSTS")"
	short="${fqdn%%.*}"
	re="$(_ipc_re "$old")"

	# --- что будет сделано ---
	local plan env_files etc_files gw_route
	plan="$(_ipc_ispc plan "$old" "$new")"
	env_files="$(_ipc_env_files "$old")"
	etc_files="$(_ipc_grep_files "$old" /etc/luckystack /etc/fail2ban /etc/rspamd/local.d /etc/postfix /etc/bind/named.conf.options)"
	gw_route="$(ip -4 route show default 2>/dev/null | head -1)"
	ui_step "Что поменяется: ${old} → ${new}"
	ui_info "Исходящий адрес: $(_ipc_src_ip) → ${new}"
	ui_info "Записей DNS: $(grep -c '^dns' <<<"$plan"), зон: $(grep -c '^zone' <<<"$plan"), адрес сервера в ISPConfig: $(grep -cE '^(server_ip|server)	' <<<"$plan"), сайтов на этом IP: $(grep -c '^web' <<<"$plan")"
	[[ -n "$etc_files" ]] && ui_info "Файлы настроек: $(tr '\n' ' ' <<<"$etc_files")"
	if [[ -n "$env_files" ]]; then
		if [[ "${IPC_WITH_ENV:-0}" == 1 ]]; then ui_info ".env сайтов: $(tr '\n' ' ' <<<"$env_files")"
		else ui_warn ".env сайтов с этим адресом (не трогаю без --with-env): $(tr '\n' ' ' <<<"$env_files")"; fi
	fi
	if [[ "$dry" == 1 ]]; then
		[[ -n "$plan" ]] && sed 's/^/    /' <<<"$plan"
		ui_info "${UI_D}[dry-run]${UI_NC} ничего не менял."
		return 0
	fi
	if [[ "${UNATTENDED:-0}" != 1 ]] && ! ui_confirm "Менять адрес ${old} на ${new}?" n; then
		ui_info "Отменено."; return 0
	fi

	# --- снимок ---
	local dir; dir="${IPC_BACKUP_ROOT}/ip-change-$(date +%Y%m%d-%H%M%S)"
	ui_step "Снимок до правок: ${dir}"
	_ipc_snapshot "$dir" || { ui_error "Снимок не получился, ничего не менял. Подробности в журнале."; return 1; }
	cp -p "$IPC_HOSTS" "$dir/files/hosts"
	[[ -f "$IPC_IFACES" ]] && cp -p "$IPC_IFACES" "$dir/files/interfaces"
	log "ip-change: ${old} → ${new}, снимок ${dir}"

	# --- сеть ---
	ui_step "Сеть"
	if [[ -n "$gw_route" ]]; then
		local -a rt; read -ra rt <<<"$(sed -E 's/ src [0-9.]+//' <<<"$gw_route")"
		if ip route replace "${rt[@]}" src "$new" >>"$SETUP_LOG" 2>&1; then
			ui_success "Исходящий адрес: $(_ipc_src_ip)"
		else ui_warn "Маршрут с src ${new} не встал, исходящий адрес прежний: $(_ipc_src_ip)"; fi
	fi
	if [[ -n "$(_ipc_ifaces_addrs "$IPC_IFACES")" ]]; then
		_ipc_ifaces_primary "$old" "$new" "$IPC_IFACES"
		case $? in
			0) ui_success "${IPC_IFACES}: основной адрес ${new} (копия в снимке)" ;;
			2) ui_info "${IPC_IFACES}: ${new} уже основной" ;;
			3) ui_warn "${new} нет в ${IPC_IFACES}: после перезагрузки исходящим станет прежний адрес, поправьте файл." ;;
			4) ui_warn "${IPC_IFACES}: у основного адреса и ${new} разные маски, файл не трогаю." ;;
			*) ui_warn "${IPC_IFACES}: не нашёл блок со шлюзом, файл не трогаю." ;;
		esac
	elif compgen -G "/etc/netplan/*.yaml" >/dev/null; then
		ui_warn "Сеть ведёт netplan: исходящий адрес поменян до перезагрузки. Чтобы сохранить, поставьте ${new} первым в addresses."
	else
		ui_warn "Не нашёл, где задана сеть: исходящий адрес поменян до перезагрузки."
	fi
	local hc; hc="$(_ipc_hosts_fix "$old" "$new" "$fqdn" "$short" "$IPC_HOSTS")"
	[[ -n "$hc" ]] && while read -r l; do ui_info "/etc/hosts: закомментировано «${l}»"; done <<<"$hc"
	local got; got="$(hostname -f 2>/dev/null)"
	if [[ "$got" == "$fqdn" ]]; then ui_success "hostname -f: ${got}"; else ui_warn "hostname -f отвечает «${got}», а должно быть ${fqdn}: проверьте /etc/hosts."; fi

	# --- файлы настроек ---
	ui_step "Файлы настроек"
	local f changed_f2b=0 changed_rspamd=0 changed_postfix=0 changed_bind=0
	for f in $etc_files; do
		_ipc_sed_file "$old" "$new" "$f" || continue
		ui_success "${f}"
		case "$f" in /etc/fail2ban/*) changed_f2b=1 ;; /etc/rspamd/*) changed_rspamd=1 ;; /etc/postfix/*) changed_postfix=1 ;; /etc/bind/*) changed_bind=1 ;; esac
	done
	config_load || true
	((changed_postfix)) && { postfix check >>"$SETUP_LOG" 2>&1 && systemctl reload postfix >>"$SETUP_LOG" 2>&1 || ui_warn "Postfix не перечитал настройки, см. журнал"; }
	((changed_bind)) && { named-checkconf >>"$SETUP_LOG" 2>&1 && rndc reconfig >>"$SETUP_LOG" 2>&1 || ui_warn "BIND не перечитал настройки, см. журнал"; }
	((changed_rspamd)) && { systemctl reload-or-restart rspamd >>"$SETUP_LOG" 2>&1 || ui_warn "Rspamd не перезапустился, см. журнал"; }

	# --- откуда Roundcube входит в remote API панели ---
	declare -F _rc_api_ips_replace >/dev/null && _rc_api_ips_replace "$old" "$new"

	# --- доверенные IP панели и CrowdSec ---
	if declare -F _ispc_mysql >/dev/null && _ispc_mysql -N -B -e "SELECT 1 FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name='ss_trusted_ip'" 2>/dev/null | grep -q 1; then
		local n; n="$(_ispc_mysql -N -B -e "UPDATE ss_trusted_ip SET target='${new}', applied='n', applied_at=NULL WHERE target='${old}'; SELECT ROW_COUNT();" 2>>"$SETUP_LOG" | tail -1)"
		[[ "$n" =~ ^[1-9] ]] && ui_success "Доверенные IP панели: ${old} → ${new}"
	fi
	# allowlist'ы CrowdSec со старым адресом (luckystack-trusted ведёт ss-trusted-sync.php из
	# таблицы панели, его не трогаем). JSON разбирает php: jq есть не везде.
	if command -v cscli >/dev/null 2>&1 && command -v php >/dev/null 2>&1; then
		local al desc
		while IFS=$'\t' read -r al desc; do
			[[ -n "$al" ]] || continue
			cscli allowlists add "$al" "$new" ${desc:+-d "$desc"} >>"$SETUP_LOG" 2>&1 \
				&& cscli allowlists remove "$al" "$old" >>"$SETUP_LOG" 2>&1 \
				&& ui_success "CrowdSec allowlist ${al}: ${old} → ${new}"
		done < <(_ipc_cs_allowlists "$old")
	fi

	# --- ISPConfig ---
	local before_max after_max
	if [[ -n "$plan" ]]; then
		ui_step "ISPConfig: DNS и адрес сервера"
		before_max="$(_ipc_datalog_max)"
		_ipc_ispc apply "$old" "$new" >/dev/null
		after_max="$(_ipc_datalog_max)"
		if [[ "$after_max" =~ ^[0-9]+$ && "$before_max" =~ ^[0-9]+$ ]] && ((after_max > before_max)); then
			ui_info "Изменения переданы ISPConfig, жду, пока сервер их применит (до ${IPC_WAIT} с)…"
			if _ipc_wait_datalog "$after_max"; then ui_success "ISPConfig применил изменения."
			else ui_warn "ISPConfig ещё не применил изменения: проверьте позже «Monitor → Jobqueue» в панели."; fi
		else
			ui_warn "ISPConfig не принял изменения, см. журнал."
		fi
		_ipc_apps_vhost_check "$dir" "$old" "$new"
	fi
	((changed_f2b)) && command -v fail2ban-client >/dev/null 2>&1 && { fail2ban-client reload >>"$SETUP_LOG" 2>&1 || ui_warn "fail2ban не перечитал настройки, см. журнал"; }
	# доверенные IP: fail2ban ignoreip и allowlist CrowdSec из таблицы панели
	[[ -f "$IPC_TRUSTED_SYNC" ]] && php -q "$IPC_TRUSTED_SYNC" >>"$SETUP_LOG" 2>&1

	# --- .env сайтов ---
	if [[ -n "$env_files" && "${IPC_WITH_ENV:-0}" == 1 ]]; then
		ui_step ".env сайтов"
		local i=0
		while read -r f; do
			[[ -n "$f" ]] || continue
			i=$((i + 1)); cp -p "$f" "$dir/files/env-${i}"; echo "$f" >>"$dir/files/env-list.txt"
			_ipc_sed_file "$old" "$new" "$f" && ui_success "$f"
			_ipc_laravel_refresh "$f"
		done <<<"$env_files"
	fi

	# --- итог ---
	ui_step "Проверка"
	local left ptr
	# hosts хранит закомментированные строки, а interfaces — старый адрес, пока он на интерфейсе
	left="$(_ipc_grep_files "$old" /etc | grep -vxF "$IPC_HOSTS")"
	_ipc_local_ip "$old" && left="$(grep -vxF "$IPC_IFACES" <<<"$left")"
	[[ -n "$left" ]] && ui_warn "Старый адрес ещё встречается: $(tr '\n' ' ' <<<"$left")"
	if command -v dig >/dev/null 2>&1 && [[ -n "$fqdn" ]]; then
		# только своя зона (+norecurse): чужое имя сервера свой BIND не знает
		local a; a="$(dig +short +norecurse +time=2 +tries=1 A "$fqdn" @127.0.0.1 2>/dev/null | grep -E '^[0-9.]+$' | head -1)"
		[[ -n "$a" ]] && { if [[ "$a" == "$new" ]]; then ui_success "${fqdn} в своём DNS: ${a}"; else ui_warn "${fqdn} в своём DNS: ${a}"; fi; }
		# PTR через ls_dig: заглушка systemd-resolved ответила бы из /etc/hosts
		if declare -F ls_dig >/dev/null; then
			ptr="$(ls_dig +short +time=3 +tries=1 -x "$new" | grep -E '^[A-Za-z0-9_.-]+\.?$' | sed 's/\.$//' | head -1)"
			if [[ "$ptr" == "$fqdn" ]]; then ui_success "PTR ${new}: ${ptr}"
			else ui_warn "PTR ${new}: «${ptr:--}». Попросите хостера поставить ${fqdn}, иначе почта пойдёт в спам."; fi
		fi
	fi
	local glue; glue="$(awk -F'\t' '$1=="glue"{print $2}' <<<"$plan" | sort -u | tr '\n' ' ')"
	[[ -n "$glue" ]] && ui_warn "Glue у регистратора поменяйте на ${new}: ${glue}"
	[[ -n "$env_files" && "${IPC_WITH_ENV:-0}" != 1 ]] && ui_info "В .env сайтов адрес не менял. Если нужно: luckyctl ip-change ${old} ${new} --with-env"
	ui_success "Готово. Снимок до правок: ${dir}"
	return 0
}
