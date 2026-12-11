#!/bin/bash
# =============================================================================
# lib/antiscan.sh — антисканер: новые входящие соединения из сетей сканеров, в том числе
# сканера РКН «СКИПА», отбрасываются или только считаются. Режим в setup.conf (ANTISCAN):
#
#   off    выключен
#   watch  наблюдение: совпадения пишутся в журнал ядра и считаются, никто не блокируется
#   block  новые соединения из списков отбрасываются, уже открытые не рвутся
#
# Списки публичные (shadow-netlab/traffic-guard-lists), обновляются раз в сутки. Какие
# включены, задаёт ANTISCAN_LISTS (по умолчанию scan skipa). Каждая запись проверяется:
# частные и служебные сети, слишком широкие подсети и мусор отбрасываются, оборванный или
# подозрительно короткий список не заменяет прежний.
#
# Наборы ipset ls_antiscan и ls_antiscan6 создаёт /usr/local/sbin/ls-antiscan-sets: при
# загрузке (служба раньше ufw) и на каждом старте и reload ufw (хук в /etc/ufw/before.init).
# Правило стоит в before.rules сразу после пропуска уже открытых соединений, то есть раньше
# всех разрешений портов, в том числе правил панели «Firewall IP-rules».
#
# Не блокируются никогда: адреса самого сервера, текущие SSH-сессии, доверенные IP панели,
# админские IP из setup.conf и свой список исключений (luckyctl antiscan allow add IP).
# =============================================================================

AS_DIR=/var/lib/luckystack/antiscan
AS_SETS_BIN=/usr/local/sbin/ls-antiscan-sets
AS_SET4=ls_antiscan
AS_SET6=ls_antiscan6
AS_SRC=https://raw.githubusercontent.com/shadow-netlab/traffic-guard-lists/refs/heads/main/public
AS_MIRROR=https://cdn.jsdelivr.net/gh/shadow-netlab/traffic-guard-lists@main/public
AS_START='# luckystack: antiscan START'
AS_END='# luckystack: antiscan END'
AS_LOGP='[LS-ANTISCAN] '
AS_UNIT=ls-antiscan-sets.service
AS_UPD=ls-antiscan-update
AS_BEFORE_INIT=/etc/ufw/before.init
AS_RULES4=/etc/ufw/before.rules
AS_RULES6=/etc/ufw/before6.rules
# Хук в before.init. Точно такие же строки пишет плагин firewall_restrict, когда пересобирает
# файл: при расхождении он перезаписал бы наш вариант.
AS_HOOK1='# luckystack: наборы антисканера (ls-antiscan-sets)'
# shellcheck disable=SC2016  # $1 раскрывает уже sh в before.init
AS_HOOK2='case "$1" in start|flush-on-reload) [ -x /usr/local/sbin/ls-antiscan-sets ] && /usr/local/sbin/ls-antiscan-sets || true ;; esac'
AS_MAX_ENTRIES=200000
AS_MAX_SPAN4=16777216   # больше 2^24 адресов IPv4 в одном списке — это уже не список сканеров

# id|файл|подпись|минимум записей
_as_lists() {
	printf '%s\n' \
		'scan|antiscanner.list|Сканеры|20' \
		'skipa|skipa.list|СКИПА, сканер РКН|20' \
		'gov|government_networks.list|Сети госорганов|300'
}

_as_label() { _as_lists | awk -F'|' -v id="$1" '$1 == id {print $3}'; }

_as_mode() {
	case "${ANTISCAN:-off}" in watch|block) echo "$ANTISCAN" ;; *) echo off ;; esac
}

_as_mode_label() {
	case "$1" in watch) echo "наблюдение" ;; block) echo "блокировка" ;; *) echo "выключен" ;; esac
}

# Включённые списки: известные id из ANTISCAN_LISTS (через пробел или запятую)
_as_enabled() {
	local want=" ${ANTISCAN_LISTS:-scan skipa} " id out=""
	want="${want//,/ }"
	while IFS='|' read -r id _; do
		[[ "$want" == *" $id "* ]] && out+="${out:+ }$id"
	done < <(_as_lists)
	echo "$out"
}

_as_state_get() { sed -n "s/^$1=//p" "$AS_DIR/state" 2>/dev/null | tail -1; }
_as_state_set() {
	mkdir -p "$AS_DIR" && chmod 700 "$AS_DIR"
	local tmp="$AS_DIR/.state.$$"
	{ grep -v "^$1=" "$AS_DIR/state" 2>/dev/null; printf '%s=%s\n' "$1" "${2//$'\n'/ }"; } >"$tmp" && mv -f "$tmp" "$AS_DIR/state"
}

# Разбор списка: из stdin в stdout «адрес/длина», по одной записи в строке.
# $1 = 4 или 6, $2 = 1 для исключений (там разрешены и частные сети, и /32 одного адреса).
_as_parse() {
	awk -v fam="$1" -v allow="${2:-0}" '
		function n(s,  a) { split(s, a, "."); return ((a[1] * 256 + a[2]) * 256 + a[3]) * 256 + a[4] }
		function ip(v,  a, i) { for (i = 4; i >= 1; i--) { a[i] = v % 256; v = int(v / 256) } return a[1] "." a[2] "." a[3] "." a[4] }
		BEGIN {
			# частные, служебные, документационные и multicast: блокировать их нельзя ни при каком списке
			k = split("0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/3", r, " ")
			for (i = 1; i <= k; i++) { split(r[i], q, "/"); lo[i] = n(q[1]); hi[i] = lo[i] + 2 ^ (32 - q[2]) - 1 }
		}
		{ sub(/[#;].*/, ""); gsub(/[ \t\r]/, ""); $0 = tolower($0) }
		$0 == "" { next }
		fam == 4 && /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+(\/[0-9]+)?$/ {
			split($0, p, "/"); len = (p[2] == "" ? 32 : p[2] + 0); split(p[1], o, ".")
			for (i = 1; i <= 4; i++) if (o[i] + 0 > 255 || o[i] ~ /^0[0-9]/) next
			if (len > 32 || len < (allow ? 16 : 12)) next
			size = 2 ^ (32 - len); s = n(p[1]); s -= s % size; e = s + size - 1
			if (!allow) for (i = 1; i <= k; i++) if (s <= hi[i] && e >= lo[i]) next
			print ip(s) "/" len; next
		}
		fam == 6 && /:/ {
			if (split($0, p, "/") > 2) next
			a = p[1]; len = (p[2] == "" ? 128 : p[2])
			if (len !~ /^[0-9]+$/) next
			len += 0
			if (a !~ /^[0-9a-f:]+$/ || a ~ /:::/ || len > 128 || len < (allow ? 32 : 24)) next
			t = a; dbl = gsub(/::/, "", t)
			if (dbl > 1 || a ~ /^:[^:]/ || a ~ /[^:]:$/) next
			m = split(a, g, ":"); c = 0
			for (i = 1; i <= m; i++) { if (length(g[i]) > 4) next; if (g[i] != "") c++ }
			if ((dbl == 0 && (m != 8 || c != 8)) || (dbl == 1 && c > 7)) next
			# в списках только глобальные адреса 2000::/3 без документационной 2001:db8::/32
			if (!allow && (g[1] !~ /^[23][0-9a-f][0-9a-f][0-9a-f]$/ || a ~ /^2001:0?db8:/)) next
			print a "/" len; next
		}
	'
}

# Сколько адресов IPv4 покрывают записи (stdin). %.0f: mawk обрезал бы большие числа
_as_span4() { awk -F/ '{ s += 2 ^ (32 - $2) } END { printf "%.0f\n", s + 0 }'; }

_as_download() {   # файл куда
	local f="$1" out="$2" u
	for u in "$AS_SRC/$f" "$AS_MIRROR/$f"; do
		curl -fsS --proto '=https' --max-time 40 --max-filesize 8000000 -o "$out" "$u" 2>>"${SETUP_LOG:-/dev/null}" && [[ -s "$out" ]] && return 0
	done
	return 1
}

# Скачать все списки (и выключенные: в панели видно, сколько в них записей).
# Код 0, если обновился хотя бы один.
_as_fetch() {
	local id file label min raw n4 n6 n s4 ok=0 errs=() now
	mkdir -p "$AS_DIR/lists" && chmod 700 "$AS_DIR"
	now="$(date '+%F %T')"
	while IFS='|' read -r id file label min; do
		raw="$(mktemp "$AS_DIR/.dl.XXXXXX")" || return 1
		if ! _as_download "$file" "$raw"; then
			errs+=("${id}: не скачался"); rm -f "$raw"; continue
		fi
		_as_parse 4 <"$raw" | sort -u >"$raw.4"
		_as_parse 6 <"$raw" | sort -u >"$raw.6"
		n4=$(wc -l <"$raw.4"); n6=$(wc -l <"$raw.6"); n=$((n4 + n6))
		s4="$(_as_span4 <"$raw.4")"
		if ((n < min)); then
			errs+=("${id}: пришло ${n} записей, оставлен прежний список")
		elif ((n > AS_MAX_ENTRIES || s4 > AS_MAX_SPAN4)); then
			errs+=("${id}: слишком большой (${n} записей), оставлен прежний список")
		else
			mv -f "$raw.4" "$AS_DIR/lists/${id}.v4"; mv -f "$raw.6" "$AS_DIR/lists/${id}.v6"
			_as_state_set "N_${id}" "$n"; _as_state_set "AT_${id}" "$now"
			ok=$((ok + 1))
		fi
		rm -f "$raw" "$raw.4" "$raw.6"
	done < <(_as_lists)
	local IFS='; '
	_as_state_set ERROR "${errs[*]}"
	((ok > 0)) && _as_state_set UPDATED "$now"
	log "antiscan: списки обновлены: ${ok}, ошибки: ${errs[*]:--}"
	((ok > 0))
}

# Свои исключения: файл allow, «адрес [комментарий]» в строке
_as_allow_user() { awk '!/^[[:space:]]*(#|$)/ {print $1}' "$AS_DIR/allow" 2>/dev/null; }

_as_ssh_peers() {
	{
		[[ -n "${SSH_CONNECTION:-}" ]] && echo "${SSH_CONNECTION%% *}"
		ss -tnpH state established 2>/dev/null | awk '/"sshd/ {print $4}' | sed -E 's/^\[?([^]]*)\]?:[0-9]+$/\1/'
	} | sed 's/^::ffff://'
}

# Исключения, которые ставятся сами: адреса сервера, SSH, админские IP, доверенные IP панели
_as_allow_auto() {
	{
		ip -o addr show scope global 2>/dev/null | awk '{sub(/\/.*/, "", $4); print $4}'
		_as_ssh_peers
		# shellcheck disable=SC2086  # списки через пробел
		printf '%s\n' ${ISPCONFIG_ADMIN_IPS:-} ${SSH_ALLOW_IPS:-}
		if declare -F _ispc_mysql >/dev/null && [[ -f /usr/local/ispconfig/server/lib/config.inc.php ]]; then
			_ispc_mysql -N -B -e "SELECT target FROM ss_trusted_ip" 2>/dev/null
		fi
	} | grep -E '^[0-9a-fA-F.:/]+$' | sort -u
}

# Собрать set4/set6 (включённые списки) и allow4/allow6 (все исключения) для ls-antiscan-sets
_as_build() {
	local id f all
	mkdir -p "$AS_DIR" && chmod 700 "$AS_DIR"
	: >"$AS_DIR/.set4"; : >"$AS_DIR/.set6"
	for id in $(_as_enabled); do
		[[ -f "$AS_DIR/lists/${id}.v4" ]] && cat "$AS_DIR/lists/${id}.v4" >>"$AS_DIR/.set4"
		[[ -f "$AS_DIR/lists/${id}.v6" ]] && cat "$AS_DIR/lists/${id}.v6" >>"$AS_DIR/.set6"
	done
	sort -u "$AS_DIR/.set4" >"$AS_DIR/set4"; sort -u "$AS_DIR/.set6" >"$AS_DIR/set6"
	all="$( { _as_allow_auto; _as_allow_user; } )"
	_as_parse 4 1 <<<"$all" | sort -u >"$AS_DIR/allow4"
	_as_parse 6 1 <<<"$all" | sort -u >"$AS_DIR/allow6"
	rm -f "$AS_DIR/.set4" "$AS_DIR/.set6"
	for f in set4 set6 allow4 allow6; do chmod 600 "$AS_DIR/$f"; done
	_as_mode >"$AS_DIR/mode"
}

# Скрипт наборов. Создаёт наборы всегда, даже пустые: правила ufw ссылаются на них, и без
# наборов ufw не загрузил бы ни одного правила. Набор пересобирается во временной копии и
# подменяется целиком, так что защита не пропадает ни на миг.
_as_sets_script() {
	cat <<'SH'
#!/bin/sh
# luckystack: наборы ipset антисканера (ls_antiscan, ls_antiscan6). Пишет luckyctl antiscan.
D=/var/lib/luckystack/antiscan
command -v ipset >/dev/null 2>&1 || exit 0
[ "$(cat "$D/mode" 2>/dev/null)" = off ] && exit 0
# таймер и панель могут прийти одновременно: временный набор у них общий
if command -v flock >/dev/null 2>&1; then exec 9>/run/ls-antiscan-sets.lock; flock -w 60 9 || exit 1; fi
load() {
	set=$1; fam=$2; tmp="${1}_new"
	ipset create "$set" hash:net family "$fam" hashsize 1024 maxelem 262144 -exist || return 1
	ipset destroy "$tmp" 2>/dev/null
	{
		echo "create $tmp hash:net family $fam hashsize 1024 maxelem 262144"
		[ -f "$D/$3" ] && sed "s/^/add $tmp /" "$D/$3"
		[ -f "$D/$4" ] && sed "s/^/add $tmp /; s/\$/ nomatch/" "$D/$4"
	} | ipset restore -exist || { ipset destroy "$tmp" 2>/dev/null; return 1; }
	ipset swap "$tmp" "$set" && ipset destroy "$tmp"
}
rc=0
load ls_antiscan inet set4 allow4 || rc=1
load ls_antiscan6 inet6 set6 allow6 || rc=1
exit $rc
SH
}

_as_write_if_changed() {   # файл режим < содержимое
	local f="$1" mode="$2" tmp
	tmp="$(mktemp)" || return 1
	cat >"$tmp"
	if [[ -f "$f" ]] && cmp -s "$tmp" "$f"; then rm -f "$tmp"; else install -m "$mode" "$tmp" "$f"; rm -f "$tmp"; fi
}

_as_units_write() {
	local lc; lc="$(command -v luckyctl 2>/dev/null || echo /usr/local/bin/luckyctl)"
	_as_write_if_changed "/etc/systemd/system/${AS_UNIT}" 644 <<UNIT
[Unit]
Description=LuckyStack: наборы ipset антисканера (до ufw)
DefaultDependencies=no
After=local-fs.target
Before=network-pre.target ufw.service
Wants=network-pre.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=${AS_SETS_BIN}

[Install]
WantedBy=multi-user.target
UNIT
	_as_write_if_changed "/etc/systemd/system/${AS_UPD}.service" 644 <<UNIT
[Unit]
Description=LuckyStack: обновление списков антисканера
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
Nice=10
ExecStart=${lc} antiscan update
UNIT
	_as_write_if_changed "/etc/systemd/system/${AS_UPD}.timer" 644 <<'UNIT'
[Unit]
Description=LuckyStack: обновление списков антисканера раз в сутки

[Timer]
OnCalendar=*-*-* 04:40
RandomizedDelaySec=3600
Persistent=true

[Install]
WantedBy=timers.target
UNIT
	systemctl daemon-reload >>"$SETUP_LOG" 2>&1
}

# Хук в before.init: сразу после первой строки (#!/bin/sh), до любых «exit 0» в файле
_as_hook_ensure() {
	local f="$AS_BEFORE_INIT" tmp
	if [[ ! -f "$f" ]]; then
		printf '#!/bin/sh\n%s\n%s\nexit 0\n' "$AS_HOOK1" "$AS_HOOK2" >"$f"
		chmod 755 "$f"; return 0
	fi
	grep -qxF "$AS_HOOK2" "$f" && { chmod 755 "$f"; return 0; }
	tmp="$(mktemp)" || return 1
	awk -v h1="$AS_HOOK1" -v h2="$AS_HOOK2" '
		NR == 1 && /^#!/ { print; print h1; print h2; done = 1; next }
		NR == 1 { print h1; print h2; done = 1 }
		{ print }
		END { if (!done) { print h1; print h2 } }' "$f" >"$tmp" && cat "$tmp" >"$f"
	rm -f "$tmp"; chmod 755 "$f"
}

# Блок правил в before.rules: убрать прежний и, если режим не off, вставить новый сразу после
# пропуска уже открытых соединений (иначе перед первым правилом цепочки).
_as_rules_block() {   # файл цепочка набор режим
	local f="$1" chain="$2" set="$3" mode="$4" tmp blk=""
	[[ -f "$f" ]] || return 0
	if [[ "$mode" != off ]]; then
		local m="-A ${chain} -m conntrack --ctstate NEW -m set --match-set ${set} src"
		blk="${AS_START}"$'\n'"# Антисканер (luckyctl antiscan). Правит LuckyStack, не редактируйте."$'\n'
		blk+="${m} -m limit --limit 20/min --limit-burst 40 -j LOG --log-prefix \"${AS_LOGP}\" --log-level 6"$'\n'
		if [[ "$mode" == block ]]; then blk+="${m} -m comment --comment ls-antiscan-block -j DROP"$'\n'
		else blk+="${m} -m comment --comment ls-antiscan-watch"$'\n'; fi
		blk+="${AS_END}"
	fi
	tmp="$(mktemp)" || return 1
	# блок через окружение: многострочное значение в awk -v переносится не везде одинаково
	AS_BLK="$blk" awk -v s="$AS_START" -v e="$AS_END" -v chain="$chain" '
		$0 == s { skip = 1; next }
		skip { if ($0 == e) skip = 0; next }
		{ line[++n] = $0 }
		END {
			blk = ENVIRON["AS_BLK"]; after = 0; before = 0
			if (blk != "") {
				anchor = "-A " chain " -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT"
				for (i = 1; i <= n; i++) if (line[i] == anchor) { after = i; break }
				if (!after) for (i = 1; i <= n; i++) if (index(line[i], "-A " chain " ") == 1) { before = i; break }
				if (!after && !before) { print "antiscan: в файле нет цепочки " chain > "/dev/stderr"; exit 3 }
			}
			for (i = 1; i <= n; i++) {
				if (i == before) print blk
				print line[i]
				if (i == after) print blk
			}
		}' "$f" >"$tmp" || { rm -f "$tmp"; return 1; }
	if ! cmp -s "$tmp" "$f"; then cat "$tmp" >"$f"; fi
	rm -f "$tmp"
}

_as_ufw_active() {
	ufw status 2>/dev/null | grep -q 'Status: active' && grep -q '^ENABLED=yes' /etc/ufw/ufw.conf 2>/dev/null
}

_as_rule_loaded() { iptables -S ufw-before-input 2>/dev/null | grep -q -- "--match-set ${AS_SET4} src"; }

# Пакеты, попавшие под правило с последней загрузки правил ufw (IPv4 + IPv6)
_as_packets() {
	{ iptables -L ufw-before-input -v -x -n 2>/dev/null; ip6tables -L ufw6-before-input -v -x -n 2>/dev/null; } \
		| awk '/ls-antiscan-(watch|block)/ { s += $1 } END { printf "%.0f\n", s + 0 }'
}

_as_set_size() { ipset list -t "$1" 2>/dev/null | awk -F': ' '/^Number of entries/ {print $2}'; }

# Кто попадал под правило: «число адрес порт» по журналу ядра за N дней (журнал пишет не больше
# 20 строк в минуту, так что это выборка, а не точный счёт)
_as_top() {
	local days="${1:-7}" lim="${2:-20}"
	{
		journalctl -k --since "${days} days ago" --no-pager -o cat 2>/dev/null \
			|| cat /var/log/kern.log /var/log/kern.log.1 2>/dev/null
	} | grep -F "${AS_LOGP% }" | awk '
		{ src = ""; dpt = "-"
		  for (i = 1; i <= NF; i++) { if ($i ~ /^SRC=/) src = substr($i, 5); else if ($i ~ /^DPT=/) dpt = substr($i, 5) }
		  if (src != "") { c[src] += 1; if (!(src in p)) p[src] = dpt; else if (index("," p[src] ",", "," dpt ",") == 0 && length(p[src]) < 30) p[src] = p[src] "," dpt } }
		END { for (s in c) print c[s], s, p[s] }' | sort -rn | head -n "$lim"
}

# В каких включённых или нет списках есть адрес IPv4
_as_ip_lists() {
	local addr="$1" id out=""
	[[ "$addr" == *:* ]] && return 0
	while IFS='|' read -r id _; do
		[[ -f "$AS_DIR/lists/${id}.v4" ]] || continue
		awk -F/ -v a="$addr" '
			function n(s,  q) { split(s, q, "."); return ((q[1] * 256 + q[2]) * 256 + q[3]) * 256 + q[4] }
			BEGIN { x = n(a) }
			{ s = n($1); if (x >= s && x < s + 2 ^ (32 - $2)) { f = 1; exit } }
			END { exit !f }' "$AS_DIR/lists/${id}.v4" && out+="${out:+,}$id"
	done < <(_as_lists)
	echo "$out"
}

# Применить текущий режим: списки, наборы, служба, хук, правила, reload ufw. При сбое
# before.rules возвращаются как были.
antiscan_apply() {
	local mode; mode="$(_as_mode)"
	if ! command -v ufw >/dev/null 2>&1; then
		ui_warn "Антисканер работает через правила ufw, а ufw не установлен."
		return 1
	fi
	if [[ "${DRY_RUN:-0}" == 1 ]]; then
		ui_info "${UI_D}[dry-run]${UI_NC} антисканер: режим $(_as_mode_label "$mode")"
		return 0
	fi
	mkdir -p "$AS_DIR" && chmod 700 "$AS_DIR"
	if [[ "$mode" == off ]]; then _as_disable; return $?; fi

	command -v ipset >/dev/null 2>&1 || apt_install ipset
	command -v ipset >/dev/null 2>&1 || { ui_error "Не удалось поставить ipset."; return 1; }
	local id need=0
	for id in $(_as_enabled); do [[ -f "$AS_DIR/lists/${id}.v4" ]] || need=1; done
	if ((need)); then
		ui_info "Скачиваю списки сетей сканеров…"
		_as_fetch || ui_warn "Списки не скачались: $(_as_state_get ERROR)"
	fi
	_as_build
	_as_sets_script | _as_write_if_changed "$AS_SETS_BIN" 755
	_as_units_write
	_as_hook_ensure
	if ! "$AS_SETS_BIN" >>"$SETUP_LOG" 2>&1; then
		ui_error "Наборы ipset не загрузились, правила не меняю. Подробности в журнале."
		return 1
	fi

	cp -p "$AS_RULES4" "$AS_DIR/before.rules.prev" 2>/dev/null
	[[ -f "$AS_RULES6" ]] && cp -p "$AS_RULES6" "$AS_DIR/before6.rules.prev"
	local ok=1
	_as_rules_block "$AS_RULES4" ufw-before-input "$AS_SET4" "$mode" 2>>"$SETUP_LOG" || ok=0
	_as_rules_block "$AS_RULES6" ufw6-before-input "$AS_SET6" "$mode" 2>>"$SETUP_LOG" || ok=0
	if ((ok)) && _as_ufw_active; then
		ufw reload >>"$SETUP_LOG" 2>&1 || ok=0
		((ok)) && { _as_rule_loaded || ok=0; }
	fi
	if ((!ok)); then
		cp -p "$AS_DIR/before.rules.prev" "$AS_RULES4" 2>/dev/null
		[[ -f "$AS_DIR/before6.rules.prev" ]] && cp -p "$AS_DIR/before6.rules.prev" "$AS_RULES6"
		_as_ufw_active && ufw reload >>"$SETUP_LOG" 2>&1
		ui_error "Правило антисканера не загрузилось в ufw, before.rules возвращены. Подробности в журнале."
		return 1
	fi
	systemctl enable "$AS_UNIT" >>"$SETUP_LOG" 2>&1
	systemctl enable --now "${AS_UPD}.timer" >>"$SETUP_LOG" 2>&1
	_as_ufw_active || ui_warn "ufw выключен: правило записано, но заработает только после включения ufw."
	log "antiscan: режим ${mode}, списки $(_as_enabled), записей v4 $(_as_set_size "$AS_SET4"), исключений $(wc -l <"$AS_DIR/allow4")"
	return 0
}

_as_disable() {
	_as_rules_block "$AS_RULES4" ufw-before-input "$AS_SET4" off 2>>"$SETUP_LOG"
	_as_rules_block "$AS_RULES6" ufw6-before-input "$AS_SET6" off 2>>"$SETUP_LOG"
	echo off >"$AS_DIR/mode"
	_as_ufw_active && ufw reload >>"$SETUP_LOG" 2>&1
	systemctl disable --now "${AS_UPD}.timer" >>"$SETUP_LOG" 2>&1
	systemctl disable "$AS_UNIT" >>"$SETUP_LOG" 2>&1
	if command -v ipset >/dev/null 2>&1; then
		ipset destroy "$AS_SET4" 2>/dev/null; ipset destroy "$AS_SET6" 2>/dev/null
	fi
	log "antiscan: выключен"
	return 0
}

# Обновить списки и наборы (таймер раз в сутки, кнопка в панели). ufw не перезагружается:
# наборы подменяются на месте.
antiscan_refresh() {
	_as_fetch || ui_warn "Списки не обновились: $(_as_state_get ERROR)"
	[[ "$(_as_mode)" == off ]] && return 0
	_as_build
	"$AS_SETS_BIN" >>"$SETUP_LOG" 2>&1 || { ui_error "Наборы ipset не обновились."; return 1; }
	# правило могли снять (ufw reset, ручная правка): вернуть
	if _as_ufw_active && ! _as_rule_loaded; then antiscan_apply; fi
	return 0
}

# Для luckyctl check
antiscan_hc() {
	local mode n age upd
	mode="$(_as_mode)"
	[[ "$mode" == off ]] && return 0
	if ! command -v ipset >/dev/null 2>&1 || ! ipset list -n 2>/dev/null | grep -qx "$AS_SET4"; then
		_hc_fail "антисканер: набор ${AS_SET4} не загружен (luckyctl antiscan $mode)"
		return 0
	fi
	n="$(_as_set_size "$AS_SET4")"
	if _as_ufw_active && ! _as_rule_loaded; then
		_hc_fail "антисканер: правила нет в ufw (luckyctl antiscan $mode)"
	else
		_hc_ok "антисканер: $(_as_mode_label "$mode"), сетей в наборе ${n:-0}"
	fi
	upd="$(_as_state_get UPDATED)"
	if [[ -n "$upd" ]]; then
		age=$(( ($(date +%s) - $(date -d "$upd" +%s 2>/dev/null || date +%s)) / 86400 ))
		((age > 3)) && _hc_warn "антисканер: списки не обновлялись ${age} дн. (luckyctl antiscan update)"
	else
		_hc_warn "антисканер: списки ещё ни разу не скачались (luckyctl antiscan update)"
	fi
	return 0
}

# ---- вывод -------------------------------------------------------------------

_as_status() {
	local mode id file label min n at on
	mode="$(_as_mode)"
	ui_info "Режим: $(_as_mode_label "$mode")"
	while IFS='|' read -r id file label min; do
		n="$(_as_state_get "N_${id}")"; at="$(_as_state_get "AT_${id}")"
		on=" "; [[ " $(_as_enabled) " == *" $id "* ]] && on="x"
		ui_info "[${on}] ${id}  ${label}: ${n:-0} записей${at:+, обновлён ${at}}"
	done < <(_as_lists)
	if [[ "$mode" != off ]]; then
		local s4 s6; s4="$(_as_set_size "$AS_SET4")"; s6="$(_as_set_size "$AS_SET6")"
		ui_info "В наборе: IPv4 ${s4:-0}, IPv6 ${s6:-0}"
		ui_info "Исключений: $(cat "$AS_DIR/allow4" "$AS_DIR/allow6" 2>/dev/null | wc -l), из них своих: $(_as_allow_user | wc -l)"
		if _as_rule_loaded; then ui_info "Правило в ufw: есть, совпадений с последней загрузки правил: $(_as_packets)"
		else ui_warn "Правила в ufw нет"; fi
	fi
	local err; err="$(_as_state_get ERROR)"
	[[ -n "$err" ]] && ui_warn "Ошибки последнего обновления: ${err}"
	local top; top="$(_as_top 7 10)"
	if [[ -n "$top" ]]; then
		ui_info "Чаще всего за 7 дней (выборка из журнала):"
		local c a p
		while read -r c a p; do
			ui_info "  ${a}  ${c} раз, порт ${p}, списки: $(_as_ip_lists "$a")"
		done <<<"$top"
	fi
	ui_info "Сменить: luckyctl antiscan watch | block | off; списки: luckyctl antiscan lists scan,skipa"
}

_as_jstr() {
	local s="$1"
	s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\t'/ }"; s="${s//$'\n'/ }"; s="${s//$'\r'/}"
	printf '"%s"' "$s"
}

# Состояние для панели одной строкой JSON
_as_json() {
	local mode id file label min n at on first=1 c a p
	mode="$(_as_mode)"
	printf '{"mode":%s,"lists":[' "$(_as_jstr "$mode")"
	while IFS='|' read -r id file label min; do
		n="$(_as_state_get "N_${id}")"; at="$(_as_state_get "AT_${id}")"
		on=false; [[ " $(_as_enabled) " == *" $id "* ]] && on=true
		((first)) || printf ','; first=0
		printf '{"id":%s,"label":%s,"enabled":%s,"entries":%s,"updated":%s}' \
			"$(_as_jstr "$id")" "$(_as_jstr "$label")" "$on" "${n:-0}" "$(_as_jstr "$at")"
	done < <(_as_lists)
	local s4 s6; s4="$(_as_set_size "$AS_SET4")"; s6="$(_as_set_size "$AS_SET6")"
	printf '],"set4":%s,"set6":%s' "${s4:-0}" "${s6:-0}"
	printf ',"rule":%s,"packets":%s,"ufw":%s' "$(_as_rule_loaded && echo true || echo false)" "$(_as_packets)" "$(_as_ufw_active && echo true || echo false)"
	printf ',"updated":%s,"error":%s' "$(_as_jstr "$(_as_state_get UPDATED)")" "$(_as_jstr "$(_as_state_get ERROR)")"
	printf ',"allow_auto":%s,"allow":[' "$( { _as_allow_auto | _as_parse 4 1; _as_allow_auto | _as_parse 6 1; } | wc -l)"
	first=1
	while read -r a rest; do
		[[ -n "$a" ]] || continue
		((first)) || printf ','; first=0
		printf '{"target":%s,"comment":%s}' "$(_as_jstr "$a")" "$(_as_jstr "$rest")"
	done < <(awk '!/^[[:space:]]*(#|$)/' "$AS_DIR/allow" 2>/dev/null)
	printf '],"top":['
	first=1
	while read -r c a p; do
		[[ -n "$a" ]] || continue
		((first)) || printf ','; first=0
		printf '{"ip":%s,"count":%s,"ports":%s,"lists":%s}' "$(_as_jstr "$a")" "$c" "$(_as_jstr "$p")" "$(_as_jstr "$(_as_ip_lists "$a")")"
	done < <(_as_top 7 20)
	printf ']}\n'
}

# ---- команды -------------------------------------------------------------------

_as_set_mode() {
	local new="$1" prev; prev="$(_as_mode)"
	config_set ANTISCAN "$new"
	ANTISCAN="$new"
	if ! antiscan_apply; then
		config_set ANTISCAN "$prev"; ANTISCAN="$prev"
		ui_info "Режим остался прежним: $(_as_mode_label "$prev")"
		return 1
	fi
	case "$new" in
		watch) ui_success "Антисканер в режиме наблюдения: совпадения считаются, никто не блокируется." ;;
		block) ui_success "Антисканер блокирует новые соединения из списков." ;;
		off)   ui_success "Антисканер выключен." ;;
	esac
}

_as_set_lists() {
	local arg="$*" id ok="" bad=""
	arg="${arg//,/ }"
	for id in $arg; do
		if _as_lists | cut -d'|' -f1 | grep -qx "$id"; then ok+="${ok:+ }$id"; else bad+=" $id"; fi
	done
	[[ -z "$bad" ]] || { ui_error "Нет таких списков:${bad}. Есть: scan, skipa, gov."; return 1; }
	[[ -n "$ok" ]] || { ui_error "Нужен хотя бы один список."; return 1; }
	config_set ANTISCAN_LISTS "$ok"
	ANTISCAN_LISTS="$ok"
	ui_success "Списки: ${ok}"
	[[ "$(_as_mode)" == off ]] && return 0
	antiscan_apply
}

_as_allow_cmd() {
	local act="${1:-}" t="${2:-}" c="${3:-}"
	mkdir -p "$AS_DIR" && chmod 700 "$AS_DIR"; touch "$AS_DIR/allow"; chmod 600 "$AS_DIR/allow"
	case "$act" in
		"")
			ui_info "Свои исключения:"
			awk '!/^[[:space:]]*(#|$)/ {print "  " $0}' "$AS_DIR/allow"
			ui_info "Ещё сами собой: адреса сервера, текущие SSH-сессии, доверенные IP панели, админские IP из setup.conf."
			return 0 ;;
		add|del) ;;
		*) ui_error "Нужно: allow add|del АДРЕС"; return 1 ;;
	esac
	t="${t,,}"
	if [[ -z "$(printf '%s\n' "$t" | _as_parse 4 1)$(printf '%s\n' "$t" | _as_parse 6 1)" ]]; then
		ui_error "Нужен адрес IPv4 или IPv6 либо подсеть не шире /16 (IPv6 /32)."; return 1
	fi
	local tmp; tmp="$(mktemp)"
	awk -v t="$t" '$1 != t' "$AS_DIR/allow" >"$tmp"
	if [[ "$act" == add ]]; then
		c="${c//[^[:alnum:][:space:]._,:()@-]/}"
		printf '%s %s\n' "$t" "${c:0:80}" | sed 's/ $//' >>"$tmp"
	fi
	cat "$tmp" >"$AS_DIR/allow"; rm -f "$tmp"
	if [[ "$act" == add ]]; then ui_success "Добавлено исключение ${t}"; else ui_success "Исключение ${t} убрано"; fi
	if [[ "$(_as_mode)" != off ]]; then
		_as_build
		"$AS_SETS_BIN" >>"$SETUP_LOG" 2>&1 || { ui_error "Наборы ipset не обновились."; return 1; }
	fi
	return 0
}

# luckyctl antiscan [status|watch|block|off|update|lists [ид]|allow [add|del АДРЕС [комментарий]]|top [дней]|json|rebuild]
run_antiscan_mode() {
	require_root
	local cmd="${AS_ARGS[0]:-status}"
	if [[ "$cmd" == json ]]; then _as_json; return 0; fi
	# пересобрать исключения (панель зовёт после правки «Доверенных IP»)
	if [[ "$cmd" == rebuild ]]; then
		[[ "$(_as_mode)" == off ]] && return 0
		_as_build && "$AS_SETS_BIN" >>"$SETUP_LOG" 2>&1; return $?
	fi
	ui_header "Антисканер"
	case "$cmd" in
		status) ;;
		watch|block|off) _as_set_mode "$cmd" || return 1; echo "" ;;
		update)
			antiscan_refresh || return 1
			ui_success "Списки обновлены: $(_as_state_get UPDATED)"; echo "" ;;
		lists)
			if [[ -n "${AS_ARGS[1]:-}" ]]; then _as_set_lists "${AS_ARGS[@]:1}" || return 1; echo ""; fi ;;
		allow)
			_as_allow_cmd "${AS_ARGS[1]:-}" "${AS_ARGS[2]:-}" "${AS_ARGS[*]:3}"; return $? ;;
		top)
			local d="${AS_ARGS[1]:-7}" c a p
			[[ "$d" =~ ^[0-9]{1,3}$ ]] || d=7
			ui_info "Кто попадал под правило за ${d} дн. (выборка из журнала ядра):"
			while read -r c a p; do
				[[ -n "$a" ]] && ui_info "  ${a}  ${c} раз, порт ${p}, списки: $(_as_ip_lists "$a")"
			done < <(_as_top "$d" 50)
			return 0 ;;
		*) ui_error "Нужно: status, watch, block, off, update, lists, allow или top."; return 1 ;;
	esac
	_as_status
}
