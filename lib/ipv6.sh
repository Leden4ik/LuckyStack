#!/bin/bash
# =============================================================================
# lib/ipv6.sh — режим IPv6 сервера (IPV6_MODE в setup.conf).
#
#   auto     как раньше: IPv4 первым, только если IPv6 у хостера наружу не работает
#   prefer4  всегда ходить наружу по IPv4 первым (/etc/gai.conf, Postfix), IPv6 не выключать
#   off      выключить IPv6 на сетевых интерфейсах через sysctl, без перезагрузки. Loopback
#            (::1) остаётся: rspamd, Redis и другие локальные службы его слушают
#   kernel   выключить IPv6 в ядре (ipv6.disable=1 в GRUB), нужна перезагрузка. Строки
#            listen [::] в nginx, Dovecot и шаблонах ISPConfig комментируются
#
# Секции inet6 в /etc/network/interfaces при off и kernel комментируются (бэкап рядом
# в /var/backups/luckystack): иначе ifupdown при загрузке спотыкается о выключенный IPv6.
# Возврат в auto или prefer4 откатывает всё, что сделали off и kernel.
# =============================================================================

IPV6_STATE=/var/lib/luckystack/ipv6.mode
IPV6_SYSCTL=/etc/sysctl.d/60-luckystack-ipv6.conf
IPV6_GRUB=/etc/default/grub.d/60-luckystack-ipv6.cfg
IPV6_OFF_MARK='#luckystack-ipv6-off# '
IPV6_BACKUP_DIR=/var/backups/luckystack
IPV6_UNIT=/etc/systemd/system/luckystack-ipv6-finish.service

_ipv6_valid_mode() { [[ "$1" == auto || "$1" == prefer4 || "$1" == off || "$1" == kernel ]]; }

# IPv6 выключен в работающем ядре (ipv6.disable=1): сокеты AF_INET6 недоступны
_ipv6_kernel_off_now() { [[ ! -d /proc/sys/net/ipv6 ]]; }

# Можно ли писать listen [::] в новые конфиги
_ipv6_listen_ok() { [[ "${IPV6_MODE:-auto}" != kernel ]] && ! _ipv6_kernel_off_now; }

# --- IPv4 первым (gai.conf) ---------------------------------------------------
_ipv6_gai_on() {
	local f=/etc/gai.conf
	grep -qsxF "$IPV6_GAI_MARK" "$f" && return 0
	[[ -f "$f" && ! -f "$f.luckystack.bak" ]] && cp -a "$f" "$f.luckystack.bak"
	printf '%s\nprecedence ::ffff:0:0/96  100\n' "$IPV6_GAI_MARK" >>"$f"
}
_ipv6_gai_off() {
	grep -qsxF "$IPV6_GAI_MARK" /etc/gai.conf && sed -i "\|^${IPV6_GAI_MARK}\$|{N;d}" /etc/gai.conf
	return 0
}

# --- Postfix ------------------------------------------------------------------
_ipv6_postfix() {  # $1 — inet_protocols: ipv4 или all
	command -v postconf >/dev/null 2>&1 && [[ -f /etc/postfix/main.cf ]] || return 0
	local ch=0
	if [[ "$(postconf -h inet_protocols 2>/dev/null)" != "$1" ]]; then
		postconf -e "inet_protocols = $1" >>"$SETUP_LOG" 2>&1 && ch=1
	fi
	if [[ "$1" == ipv4 || "$(grep -csxF "$IPV6_GAI_MARK" /etc/gai.conf)" != 0 ]] \
	   && [[ "$(postconf -h smtp_address_preference 2>/dev/null)" != ipv4 ]]; then
		postconf -e 'smtp_address_preference = ipv4' >>"$SETUP_LOG" 2>&1 && ch=1
	fi
	((ch)) && systemctl restart postfix >>"$SETUP_LOG" 2>&1
	return 0
}

# --- sysctl -------------------------------------------------------------------
_ipv6_sysctl_on() {
	printf '%s\n' "# luckystack: IPV6_MODE=${IPV6_MODE:-off}, IPv6 выключен на интерфейсах, loopback оставлен" \
		'-net.ipv6.conf.all.disable_ipv6 = 1' '-net.ipv6.conf.default.disable_ipv6 = 1' \
		'-net.ipv6.conf.lo.disable_ipv6 = 0' >"$IPV6_SYSCTL"
	_ipv6_kernel_off_now && return 0
	sysctl -qw net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1 >>"$SETUP_LOG" 2>&1
	sysctl -qw net.ipv6.conf.lo.disable_ipv6=0 >>"$SETUP_LOG" 2>&1
	return 0
}
_ipv6_sysctl_off() {
	local f
	[[ -f "$IPV6_SYSCTL" ]] || return 0
	rm -f "$IPV6_SYSCTL"
	_ipv6_kernel_off_now && return 0
	for f in /proc/sys/net/ipv6/conf/*/disable_ipv6; do echo 0 >"$f" 2>/dev/null; done
	ui_info "IPv6 на интерфейсах снова включён. Статические IPv6-адреса вернутся после перезагрузки."
}

# --- /etc/network/interfaces ----------------------------------------------------
_ipv6_if_files() {
	local f
	local d="${IPV6_NET_DIR:-/etc/network}"
	for f in "$d/interfaces" "$d"/interfaces.d/*; do [[ -f "$f" ]] && echo "$f"; done
}
# закомментировать секции «iface … inet6» до следующей секции
_ipv6_if_comment() {
	local f
	while read -r f; do
		[[ -n "$f" ]] || continue
		grep -qE '^[[:space:]]*iface[[:space:]]+[^[:space:]]+[[:space:]]+inet6([[:space:]]|$)' "$f" || continue
		mkdir -p "$IPV6_BACKUP_DIR"
		cp -a "$f" "${IPV6_BACKUP_DIR}/$(basename "$f").$(date +%Y%m%d-%H%M%S)"
		awk -v m="$IPV6_OFF_MARK" '
			/^[[:space:]]*(iface|auto|allow-[^[:space:]]+|mapping|source|source-directory|no-auto-down|no-scripts)([[:space:]]|$)/ {
				in6 = ($1 == "iface" && $3 == "inet6")
			}
			{ if (in6 && $0 !~ /^[[:space:]]*$/) print m $0; else print }' "$f" >"$f.luckystack-tmp" \
			&& cat "$f.luckystack-tmp" >"$f"
		rm -f "$f.luckystack-tmp"
		ui_info "Секции inet6 в ${f} закомментированы, иначе сеть при загрузке спотыкается о выключенный IPv6."
	done < <(_ipv6_if_files)
	return 0
}
_ipv6_if_restore() {
	local f
	while read -r f; do
		[[ -n "$f" ]] && grep -qF "$IPV6_OFF_MARK" "$f" || continue
		sed -i "s|^${IPV6_OFF_MARK}||" "$f"
		ui_info "Секции inet6 в ${f} возвращены."
	done < <(_ipv6_if_files)
	return 0
}

# --- listen [::] в nginx и шаблонах ISPConfig, Dovecot (режим kernel) -------------
_ipv6_listen_files() {
	local f
	for f in /etc/nginx/sites-available/* /etc/nginx/conf.d/*.conf \
	         /usr/local/ispconfig/server/conf-custom/nginx_*.master /usr/local/ispconfig/server/conf/nginx_*.master; do
		[[ -f "$f" ]] && echo "$f"
	done
}
_ipv6_listens_off() {
	local f n=0
	while read -r f; do
		grep -qE '^[[:space:]]*(\{[a-z_]+\})?listen[[:space:]]+\[::\]' "$f" || continue
		sed -i -E "s/^([[:space:]]*)((\{[a-z_]+\})?listen[[:space:]]+\[::\])/\1${IPV6_OFF_MARK}\2/" "$f"
		n=$((n + 1))
	done < <(_ipv6_listen_files)
	if [[ -f /etc/dovecot/dovecot.conf ]] && grep -qE '^listen[[:space:]]*=.*\[::\]' /etc/dovecot/dovecot.conf; then
		sed -i -E "s/^(listen[[:space:]]*=.*)$/${IPV6_OFF_MARK}\1\nlisten = */" /etc/dovecot/dovecot.conf
		systemctl restart dovecot >>"$SETUP_LOG" 2>&1 || true
		n=$((n + 1))
	fi
	((n)) || return 0
	if command -v nginx >/dev/null 2>&1; then
		if nginx -t >>"$SETUP_LOG" 2>&1; then systemctl reload nginx >>"$SETUP_LOG" 2>&1 || true
		else ui_warn "nginx -t не прошёл после правки listen [::], см. ${SETUP_LOG}."; fi
	fi
	ui_info "listen [::] закомментированы (nginx, шаблоны ISPConfig, Dovecot): файлов ${n}."
}
_ipv6_listens_on() {
	local f n=0
	if _ipv6_kernel_off_now; then
		_ipv6_listens_pending && ui_info "listen [::] вернутся сами после перезагрузки."
		return 0
	fi
	while read -r f; do
		grep -qF "$IPV6_OFF_MARK" "$f" || continue
		sed -i "s/${IPV6_OFF_MARK}//" "$f"; n=$((n + 1))
	done < <(_ipv6_listen_files)
	if grep -qsF "$IPV6_OFF_MARK" /etc/dovecot/dovecot.conf; then
		sed -i -E "/^${IPV6_OFF_MARK}listen/{s/^${IPV6_OFF_MARK}//;n;/^listen = \*\$/d}" /etc/dovecot/dovecot.conf
		systemctl restart dovecot >>"$SETUP_LOG" 2>&1 || true
		n=$((n + 1))
	fi
	((n)) || return 0
	command -v nginx >/dev/null 2>&1 && nginx -t >>"$SETUP_LOG" 2>&1 && systemctl reload nginx >>"$SETUP_LOG" 2>&1
	ui_info "listen [::] возвращены (файлов ${n})."
}

# Redis: адрес ::1 без «-» (обязательный) не даст запуститься без IPv6 в ядре
_ipv6_redis_fix() {
	local f
	for f in /etc/redis/redis.conf /etc/redis.conf; do
		[[ -f "$f" ]] && grep -qE '^bind .*[[:space:]]::1([[:space:]]|$)' "$f" || continue
		sed -i -E '/^bind /s/[[:space:]]::1([[:space:]]|$)/\1/' "$f"
		systemctl restart redis-server >>"$SETUP_LOG" 2>&1 || systemctl restart redis >>"$SETUP_LOG" 2>&1 || true
		ui_info "Redis: из bind убран ::1 (${f})."
	done
	return 0
}

# --- GRUB (режим kernel) ----------------------------------------------------------
_ipv6_grub_ready() {
	if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt -cq; then
		ui_warn "Это контейнер (${UI_W}$(systemd-detect-virt -c)${UI_NC}), ядром управляет хостер: режим kernel недоступен, подойдёт off."
		return 1
	fi
	command -v update-grub >/dev/null 2>&1 || { ui_warn "Нет update-grub: режим kernel недоступен, подойдёт off."; return 1; }
	return 0
}
_ipv6_grub_on() {
	mkdir -p "${IPV6_GRUB%/*}"
	printf '%s\n%s\n' '# luckystack: IPV6_MODE=kernel' 'GRUB_CMDLINE_LINUX="$GRUB_CMDLINE_LINUX ipv6.disable=1"' >"$IPV6_GRUB"
	if ! update-grub >>"$SETUP_LOG" 2>&1; then
		rm -f "$IPV6_GRUB"; update-grub >>"$SETUP_LOG" 2>&1
		ui_warn "update-grub завершился с ошибкой, параметр ядра не добавлен (см. ${SETUP_LOG})."
		return 1
	fi
	return 0
}
_ipv6_grub_off() {
	[[ -f "$IPV6_GRUB" ]] || return 0
	rm -f "$IPV6_GRUB"
	update-grub >>"$SETUP_LOG" 2>&1 || ui_warn "update-grub завершился с ошибкой (см. ${SETUP_LOG})."
	_ipv6_kernel_off_now && ui_warn "IPv6 в ядре вернётся после перезагрузки: reboot."
	return 0
}

# После выхода из kernel listen [::] можно вернуть, только когда IPv6 в ядре уже есть, то есть
# после перезагрузки. Одноразовая служба доделывает это при загрузке и удаляет себя.
_ipv6_listens_pending() {
	# shellcheck disable=SC2046
	grep -qsF "$IPV6_OFF_MARK" $(_ipv6_listen_files) /etc/dovecot/dovecot.conf
}
_ipv6_finish_unit() {
	if [[ "${IPV6_MODE:-auto}" != kernel ]] && _ipv6_kernel_off_now && _ipv6_listens_pending; then
		[[ -f "$IPV6_UNIT" ]] && return 0
		printf '%s\n' '[Unit]' 'Description=LuckyStack: return listen [::] after IPv6 is back in the kernel' \
			'After=network-online.target nginx.service dovecot.service' 'ConditionPathExists=/proc/sys/net/ipv6' \
			'[Service]' 'Type=oneshot' "ExecStart=/usr/local/sbin/luckyctl ipv6 ${IPV6_MODE:-auto}" \
			'[Install]' 'WantedBy=multi-user.target' >"$IPV6_UNIT"
		systemctl daemon-reload >>"$SETUP_LOG" 2>&1
		systemctl enable luckystack-ipv6-finish.service >>"$SETUP_LOG" 2>&1
	elif [[ -f "$IPV6_UNIT" ]]; then
		systemctl disable luckystack-ipv6-finish.service >>"$SETUP_LOG" 2>&1
		rm -f "$IPV6_UNIT"
		systemctl daemon-reload >>"$SETUP_LOG" 2>&1
	fi
	return 0
}

# Сервер без IPv6: named на IPv4, проверки портов без IPv6
_ipv6_mark_absent() {
	config_set SERVER_HAS_IPV6 n
	declare -F _dns_named_ipv4_only >/dev/null && _dns_named_ipv4_only
}

# ipv6_apply — привести сервер к IPV6_MODE
ipv6_apply() {
	local mode="${IPV6_MODE:-auto}" prev
	prev="$(cat "$IPV6_STATE" 2>/dev/null)"; prev="${prev:-auto}"
	_ipv6_valid_mode "$mode" || { ui_warn "IPV6_MODE: «${mode}» не из auto, prefer4, off, kernel, оставляю как есть."; return 0; }
	if [[ "${DRY_RUN:-0}" == "1" ]]; then
		ui_info "${UI_D}[dry-run]${UI_NC} режим IPv6: ${mode}"; return 0
	fi
	if [[ "$mode" == kernel ]] && ! _ipv6_grub_ready; then
		ui_warn "Режим IPv6 остаётся ${prev}."
		return 0
	fi

	case "$mode" in
		auto|prefer4)
			_ipv6_grub_off
			_ipv6_sysctl_off
			_ipv6_if_restore
			# доделываем возврат из kernel после перезагрузки: IPv6 появился, определить заново
			local was_off=0
			[[ "$prev" == off || "$prev" == kernel ]] && was_off=1
			_ipv6_listens_pending && ! _ipv6_kernel_off_now && was_off=1
			_ipv6_listens_on
			((was_off)) && _ipv6_postfix all
			if [[ "$mode" == prefer4 ]]; then
				_ipv6_gai_on
				declare -F _ipv6_postfix_prefer_v4 >/dev/null && _ipv6_postfix_prefer_v4
				ui_success "IPv6: наружу по IPv4 первым, IPv6 не выключен."
			else
				[[ "$prev" != auto ]] && _ipv6_gai_off
				_ipv6_egress_fix
				declare -F _ipv6_postfix_prefer_v4 >/dev/null && _ipv6_postfix_prefer_v4
				# из off/kernel/prefer4: если IPv4 первым больше не нужен, Postfix тоже как был
				if [[ "$prev" != auto ]] && ! grep -qsxF "$IPV6_GAI_MARK" /etc/gai.conf \
				   && command -v postconf >/dev/null 2>&1 \
				   && [[ "$(postconf -nh smtp_address_preference 2>/dev/null)" == ipv4 ]]; then
					postconf -X smtp_address_preference >>"$SETUP_LOG" 2>&1 \
						&& systemctl reload postfix >>"$SETUP_LOG" 2>&1
				fi
				[[ "$prev" != auto ]] && ui_success "IPv6: обычный режим (IPv4 первым, только если IPv6 у хостера не работает)."
			fi
			if ((was_off)); then
				config_set SERVER_HAS_IPV6 ""
				declare -F _detect_ipv6 >/dev/null && _detect_ipv6
				declare -F _dns_named_ipv4_only >/dev/null && _dns_named_ipv4_only
			fi
			;;
		off)
			_ipv6_grub_off
			_ipv6_listens_on
			_ipv6_if_comment
			_ipv6_sysctl_on
			_ipv6_gai_on
			_ipv6_postfix ipv4
			_ipv6_mark_absent
			ui_success "IPv6 выключен на интерфейсах (loopback ::1 оставлен). Вернуть: luckyctl ipv6 auto"
			;;
		kernel)
			_ipv6_if_comment
			_ipv6_sysctl_on
			_ipv6_listens_off
			_ipv6_redis_fix
			_ipv6_gai_on
			_ipv6_postfix ipv4
			_ipv6_mark_absent
			if [[ -f "$IPV6_GRUB" ]] || _ipv6_grub_on; then
				if _ipv6_kernel_off_now; then ui_success "IPv6 выключен в ядре."
				else ui_warn "IPv6 выключится в ядре после перезагрузки: reboot. До неё он выключен на интерфейсах."; fi
			fi
			;;
	esac
	_ipv6_finish_unit
	mkdir -p "${IPV6_STATE%/*}" && echo "$mode" >"$IPV6_STATE"
	log "ipv6: режим ${mode} (был ${prev})"
	return 0
}

# Строки для luckyctl check (блок «DNS / имя хоста»)
ipv6_hc() {
	local mode="${IPV6_MODE:-auto}" f
	case "$mode" in
		prefer4) ui_box_line "  ${UI_D}IPv6: наружу по IPv4 первым (IPV6_MODE=prefer4)${UI_NC}" ;;
		off)
			if [[ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null)" == 1 ]] || _ipv6_kernel_off_now; then
				_hc_ok "IPv6 выключен на интерфейсах (IPV6_MODE=off)"
			else
				_hc_warn "IPV6_MODE=off, но IPv6 на интерфейсах включён: luckyctl ipv6 off"
			fi ;;
		kernel)
			if _ipv6_kernel_off_now; then
				_hc_ok "IPv6 выключен в ядре (IPV6_MODE=kernel)"
				for f in $(_ipv6_listen_files); do
					[[ "$f" == /usr/local/ispconfig/* ]] && continue
					grep -qE '^[[:space:]]*listen[[:space:]]+\[::\]' "$f" \
						&& _hc_fail "в ${f} есть listen [::], а IPv6 в ядре выключен: luckyctl ipv6 kernel"
				done
			else
				_hc_warn "IPV6_MODE=kernel, IPv6 выключится в ядре после перезагрузки: reboot"
			fi ;;
	esac
	return 0
}

# luckyctl ipv6 [auto|prefer4|off|kernel]
run_ipv6_mode() {
	require_root
	ui_header "IPv6 на сервере"
	local arg="${IPV6_ARG:-}" st
	if [[ -n "$arg" ]]; then
		_ipv6_valid_mode "$arg" || { ui_error "Нужно auto, prefer4, off или kernel."; return 1; }
		if [[ "$arg" == kernel ]] && ! _ipv6_grub_ready; then return 1; fi
		config_set IPV6_MODE "$arg"
		ipv6_apply
		echo ""
	fi
	ui_info "Режим: ${IPV6_MODE:-auto}"
	if _ipv6_kernel_off_now; then
		ui_info "IPv6 в ядре: выключен"
	else
		ui_info "IPv6 в ядре: есть, на интерфейсах $([[ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null)" == 1 ]] && t "выключен" || t "включён")"
		st="$(ip -6 addr show scope global 2>/dev/null | awk '/inet6/{print $2}' | head -3 | tr '\n' ' ')"
		ui_info "Глобальные IPv6-адреса: ${st:-—}"
		if [[ -n "$st" ]]; then
			_ipv6_egress_ok; case $? in
				0) ui_success "IPv6 наружу работает" ;;
				1) ui_warn "IPv6 наружу не работает" ;;
			esac
		fi
	fi
	grep -qsxF "$IPV6_GAI_MARK" /etc/gai.conf && ui_info "IPv4 первым: да (/etc/gai.conf)"
	[[ -f "$IPV6_GRUB" ]] && ui_info "В GRUB: ipv6.disable=1"
	[[ -n "$arg" ]] || ui_info "Сменить: luckyctl ipv6 auto | prefer4 | off | kernel"
	return 0
}
