#!/bin/bash
# =============================================================================
# lib/resolvers.sh — DNS-резолверы сервера (resolv.conf): проверка и замена неработающих.
#
# У части хостеров резолверы из resolv.conf отвечают REFUSED. glibc переходит к следующему,
# поэтому система живёт, но dig, rspamd и проверки почты получают отказ.
#
# DNS_RESOLVERS в setup.conf:
#   auto   менять, только если какой-то резолвер не отвечает (так ставится при установке)
#   local  свой named (127.0.0.1) первым, дальше публичные
#   keep   не трогать (так на серверах, где ключа нет)
#   адреса через пробел, используются первые три
# Система читает только первые три строки nameserver, поэтому резолверов три.
# =============================================================================

RES_MARK='# luckystack: DNS_RESOLVERS'
RES_PROBE=deb.debian.org
# Берутся первые три отвечающих. Яндекс последним: на сервере за рубежом российский DNS ни к чему,
# он попадает в resolv.conf, только если из остальных отвечают меньше трёх (бывает у хостеров в РФ).
RES_WITH_LOCAL="127.0.0.1 1.1.1.1 8.8.8.8 9.9.9.10 77.88.8.8"
RES_PUBLIC="1.1.1.1 8.8.8.8 9.9.9.10 77.88.8.8"
RES_BACKUP_DIR=/var/backups/luckystack

# Кто ведёт resolv.conf: file (обычный файл), resolved (systemd-resolved), nm, other:<куда ссылка>
_res_manager() {
	local tgt; tgt="$(readlink -f /etc/resolv.conf 2>/dev/null)"
	if [[ "$tgt" == /run/systemd/resolve/* ]] && systemctl is-active --quiet systemd-resolved 2>/dev/null; then echo resolved
	elif [[ -L /etc/resolv.conf ]]; then echo "other:${tgt}"
	elif systemctl is-active --quiet NetworkManager 2>/dev/null; then echo nm
	else echo file; fi
}

# Резолверы, к которым реально идут запросы (у systemd-resolved — его вышестоящие)
_res_upstream() {
	local f=/etc/resolv.conf l
	if [[ "$(_res_manager)" == resolved ]]; then
		# у systemd-resolved главный общий список, если он задан, иначе список интерфейса (DHCP)
		if command -v resolvectl >/dev/null 2>&1; then
			l="$(resolvectl dns 2>/dev/null | awk -F': ' '/^Global:/{print $2}')"
			[[ -n "${l// /}" ]] || l="$(resolvectl dns 2>/dev/null | awk -F': ' '/^Link /{print $2; exit}')"
			[[ -n "${l// /}" ]] && { tr ' ' '\n' <<<"$l" | grep .; return 0; }
		fi
		[[ -f /run/systemd/resolve/resolv.conf ]] && f=/run/systemd/resolve/resolv.conf
	fi
	awk '$1=="nameserver"{print $2}' "$f" 2>/dev/null
}

# Отвечает ли резолвер на обычный запрос: ok, refused, servfail, timeout…
_res_probe() {
	local out st
	out="$(dig "@$1" +tries=1 +time=3 A "$RES_PROBE" 2>/dev/null)"
	st="$(grep -oP 'status: \K[A-Z]+' <<<"$out" | head -1)"
	if [[ -z "$st" ]]; then echo timeout
	elif [[ "$st" == NOERROR ]] && grep -qE 'ANSWER: [1-9]' <<<"$out"; then echo ok
	else echo "${st,,}"; fi
}

# Первые три отвечающих из кандидатов, по порядку
_res_pick() {
	local ns out=()
	for ns in "$@"; do
		[[ " ${out[*]} " == *" ${ns} "* ]] && continue
		[[ "$(_res_probe "$ns")" == ok ]] || continue
		out+=("$ns")
		((${#out[@]} >= 3)) && break
	done
	echo "${out[*]}"
}

_res_valid_list() {
	local a
	[[ -n "$1" ]] || return 1
	for a in $1; do
		[[ "$a" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ || "$a" =~ ^[0-9a-fA-F:]+:[0-9a-fA-F:]*$ ]] || return 1
	done
}

# Чтобы DHCP-клиент не переписал resolv.conf при продлении аренды
_res_protect_dhcp() {
	if [[ -d /etc/dhcp/dhclient-enter-hooks.d ]]; then
		printf '%s\n%s\n' "$RES_MARK: resolv.conf ведёт LuckyStack, не DHCP" 'make_resolv_conf() { :; }' \
			>/etc/dhcp/dhclient-enter-hooks.d/luckystack-resolv
	fi
	if [[ -f /etc/dhcpcd.conf ]] && ! grep -qE '^nohook[[:space:]]+resolv\.conf' /etc/dhcpcd.conf; then
		printf '\n%s\nnohook resolv.conf\n' "$RES_MARK" >>/etc/dhcpcd.conf
	fi
}

_res_write_file() {
	local f=/etc/resolv.conf bak tmp ns
	mkdir -p "$RES_BACKUP_DIR"
	bak="${RES_BACKUP_DIR}/resolv.conf.$(date +%Y%m%d-%H%M%S)"
	cp -a "$f" "$bak" 2>/dev/null || : >"$bak"
	tmp="$(mktemp)"
	{
		echo "${RES_MARK} (luckyctl resolvers), прежний файл: ${bak}"
		grep -E '^(search|domain)[[:space:]]' "$f" 2>/dev/null
		for ns in "$@"; do echo "nameserver ${ns}"; done
		echo "options timeout:2 attempts:2"
	} >"$tmp"
	cat "$tmp" >"$f"; rm -f "$tmp"
	chmod 644 "$f"
	if ! getent ahostsv4 "$RES_PROBE" >/dev/null 2>&1; then
		cat "$bak" >"$f"
		ui_warn "С новыми резолверами имена не разрешаются, вернул прежний resolv.conf."
		return 1
	fi
	_res_protect_dhcp
	log "resolvers: $* (прежний файл ${bak})"
}

_res_write_resolved() {
	local d=/etc/systemd/resolved.conf.d f
	mkdir -p "$d"; f="${d}/luckystack.conf"
	# пустой DNS= сбрасывает список из resolved.conf: хостеры прописывают туда свои резолверы
	printf '%s\n[Resolve]\nDNS=\nDNS=%s\nDomains=~.\n' "$RES_MARK" "$*" >"$f"
	systemctl restart systemd-resolved >>"$SETUP_LOG" 2>&1 || true
	if ! getent ahostsv4 "$RES_PROBE" >/dev/null 2>&1; then
		rm -f "$f"; systemctl restart systemd-resolved >>"$SETUP_LOG" 2>&1 || true
		ui_warn "С новыми резолверами имена не разрешаются, настройку systemd-resolved убрал."
		return 1
	fi
	log "resolvers: systemd-resolved DNS=$*"
}

# Резолверы уже ставил LuckyStack
_res_ours() {
	grep -qsF "$RES_MARK" /etc/resolv.conf || [[ -f /etc/systemd/resolved.conf.d/luckystack.conf ]]
}

# resolvers_apply [режим по умолчанию, если DNS_RESOLVERS не задан]
# shellcheck disable=SC2120  # аргумент передаёт lib/dns.sh (keep)
resolvers_apply() {
	local mode="${DNS_RESOLVERS:-${1:-auto}}" mgr cur bad="" ns want
	[[ "$mode" == keep ]] && return 0
	if [[ "${DRY_RUN:-0}" == "1" ]]; then
		ui_info "${UI_D}[dry-run]${UI_NC} проверка DNS-резолверов (DNS_RESOLVERS=${mode})"; return 0
	fi
	if ! command -v dig >/dev/null 2>&1; then
		apt_install bind9-dnsutils
		# на свежем сервере списков пакетов может ещё не быть
		command -v dig >/dev/null 2>&1 || { apt_update; apt_install bind9-dnsutils; }
	fi
	command -v dig >/dev/null 2>&1 || { ui_warn "Нет dig, резолверы не проверены."; return 0; }
	mgr="$(_res_manager)"
	cur="$(_res_upstream | head -3 | tr '\n' ' ')"; cur="${cur% }"
	for ns in $cur; do [[ "$(_res_probe "$ns")" == ok ]] || bad+=" ${ns}"; done

	case "$mode" in
		auto|local)
			if [[ "$mode" == auto && -z "$bad" && -n "$cur" ]] && ! _res_ours; then
				ui_info "DNS-резолверы отвечают: ${cur}"
				return 0
			fi
			if [[ "$(_res_probe 127.0.0.1)" == ok ]]; then
				# shellcheck disable=SC2086
				want="$(_res_pick $RES_WITH_LOCAL)"
			else
				# named ещё не поставлен (preflight до этапа dns) — это не ошибка
				[[ "$mode" == local ]] && command -v named >/dev/null 2>&1 \
					&& ui_warn "Свой DNS (127.0.0.1) не отвечает, ставлю публичные резолверы."
				# shellcheck disable=SC2086
				want="$(_res_pick $RES_PUBLIC)"
			fi
			;;
		*)
			_res_valid_list "$mode" || { ui_warn "DNS_RESOLVERS: «${mode}» не похоже на список адресов, не меняю."; return 0; }
			want="$(echo "$mode" | awk '{print $1, $2, $3}' | sed 's/ *$//')"
			for ns in $want; do
				[[ "$(_res_probe "$ns")" == ok ]] || ui_warn "Резолвер ${ns} сейчас не отвечает."
			done
			;;
	esac

	[[ -n "$bad" ]] && ui_warn "Не отвечают резолверы:${bad}"
	if [[ -z "$want" ]]; then
		ui_warn "Ни один из запасных резолверов не ответил, resolv.conf не меняю."
		return 0
	fi
	if [[ "$want" == "$cur" ]]; then
		ui_info "DNS-резолверы без изменений: ${cur}"
		return 0
	fi
	# shellcheck disable=SC2086  # want — адреса через пробел
	case "$mgr" in
		file)     _res_write_file $want || return 0 ;;
		resolved) _res_write_resolved $want || return 0 ;;
		nm)
			ui_warn "resolv.conf ведёт NetworkManager, сам не меняю. Задайте DNS там: nmcli connection modify <соединение> ipv4.dns \"${want}\" ipv4.ignore-auto-dns yes"
			return 0 ;;
		*)
			ui_warn "resolv.conf ссылается на ${mgr#other:}, им управляет другая программа, сам не меняю. Нужные резолверы: ${want}"
			return 0 ;;
	esac
	ui_success "DNS-резолверы: ${want}"
}

# Строки для luckyctl check (блок «DNS / имя хоста»)
resolvers_hc() {
	command -v dig >/dev/null 2>&1 || return 0
	local all ns st good=0 bad=0 n
	all="$(_res_upstream)"
	n="$(grep -c . <<<"$all")"
	[[ -n "$all" ]] || { _hc_fail "в resolv.conf нет ни одного резолвера"; return 0; }
	for ns in $(head -3 <<<"$all"); do
		st="$(_res_probe "$ns")"
		if [[ "$st" == ok ]]; then ((good++))
		else ((bad++)); _hc_warn "резолвер ${ns} не отвечает (${st}): luckyctl resolvers auto"; fi
	done
	if ((good == 0)); then _hc_fail "ни один DNS-резолвер не отвечает"
	elif ((bad == 0)); then _hc_ok "DNS-резолверы отвечают: $(head -3 <<<"$all" | tr '\n' ' ' | sed 's/ $//')"
	fi
	((n > 3)) && ui_box_line "  ${UI_D}резолверы после третьего система не использует${UI_NC}"
	return 0
}

# luckyctl resolvers [auto|local|keep|адреса…]
run_resolvers_mode() {
	require_root
	ui_header "DNS-резолверы сервера"
	local arg="${RES_ARG:-}" ns st mgr
	if [[ -n "$arg" ]]; then
		if [[ "$arg" != auto && "$arg" != local && "$arg" != keep ]] && ! _res_valid_list "$arg"; then
			ui_error "Нужно auto, local, keep или адреса через пробел, например: luckyctl resolvers 1.1.1.1 77.88.8.8"
			return 1
		fi
		config_set DNS_RESOLVERS "$arg"
		if [[ "$arg" == keep ]]; then
			ui_success "DNS_RESOLVERS=keep: resolv.conf больше не трогаю."
			return 0
		fi
		resolvers_apply
		echo ""
	fi
	command -v dig >/dev/null 2>&1 || { ui_warn "Нет dig (пакет bind9-dnsutils), проверить резолверы нечем."; return 0; }
	mgr="$(_res_manager)"
	ui_info "Режим: ${DNS_RESOLVERS:-keep}. resolv.conf: $(case "$mgr" in file) t "обычный файл" ;; resolved) echo "systemd-resolved" ;; nm) echo "NetworkManager" ;; *) echo "${mgr#other:}" ;; esac)"
	for ns in $(_res_upstream | head -3); do
		st="$(_res_probe "$ns")"
		if [[ "$st" == ok ]]; then ui_success "${ns}: отвечает"; else ui_warn "${ns}: не отвечает (${st})"; fi
	done
	[[ -n "$arg" ]] || ui_info "Сменить: luckyctl resolvers auto | local | keep | адреса через пробел"
	return 0
}
