#!/bin/bash
# =============================================================================
# lib/rspamd.sh — Этап (опц.): антиспам Rspamd + антивирус ClamAV.
# Rspamd ставится из официального репозитория rspamd.com (свежее, чем в Debian).
# Хранилище Rspamd — Redis (ставится этапом database). Интеграцию с Postfix
# (milter) и DKIM настраивает ISPConfig. ClamAV используется Rspamd как antivirus.
# =============================================================================

_rspamd_add_repo() {
	local codename; codename="$(os_codename)"
	[[ -z "$codename" ]] && { ui_warn "Не определено кодовое имя релиза — откат на пакет Rspamd из Debian."; return 1; }
	ui_step "Подключение официального репозитория Rspamd"
	if [[ -f /etc/apt/sources.list.d/rspamd.list ]]; then
		ui_info "Репозиторий Rspamd уже подключён."; return 0
	fi
	apt_install lsb-release wget gpg ca-certificates
	mkdir -p /etc/apt/keyrings
	# timeout + --batch: иначе `wget | gpg --dearmor` может зависнуть на свежей
	# системе (gpg-agent/dirmngr) или медленной сети без какого-либо ограничения.
	if ! ui_spin "Ключ Rspamd" timeout 90 bash -c \
		"set -o pipefail; wget -qO- --timeout=30 --tries=2 https://rspamd.com/apt-stable/gpg.key | gpg --batch --yes --dearmor > /etc/apt/keyrings/rspamd.gpg && gpg --batch --show-keys /etc/apt/keyrings/rspamd.gpg >/dev/null 2>&1"; then
		rm -f /etc/apt/keyrings/rspamd.gpg
		ui_warn "Не удалось получить ключ Rspamd (таймаут/сеть) — откат на пакет из Debian."
		return 1
	fi
	echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/rspamd.gpg] http://rspamd.com/apt-stable/ ${codename} main" \
		>/etc/apt/sources.list.d/rspamd.list
	apt_update
	return 0
}

stage_rspamd() {
	ui_info "Антиспам Rspamd + антивирус ClamAV (хранилище — Redis)"

	if [[ "${DRY_RUN:-0}" == "1" ]]; then
		ui_info "${UI_D}[dry-run]${UI_NC} репозиторий rspamd.com + apt install rspamd"
		ui_info "${UI_D}[dry-run]${UI_NC} rspamadm pw → пароль web-UI Rspamd (RSPAMD_PASSWORD)"
		ui_info "${UI_D}[dry-run]${UI_NC} apt install clamav clamav-daemon + freshclam"
		ui_info "${UI_D}[dry-run]${UI_NC} milter/DKIM-интеграцию с Postfix настроит ISPConfig"
		ui_success "Rspamd + ClamAV (имитация) установлены."
		return 0
	fi

	# Предупредим, если Redis выключен — Rspamd сильно завязан на него
	if [[ "${INSTALL_REDIS:-y}" != "y" ]]; then
		ui_warn "Redis отключён, а Rspamd использует его как хранилище — рекомендуется включить Redis."
	fi

	# --- Rspamd ---
	if _rspamd_add_repo; then
		ui_step "Установка Rspamd (офиц. репозиторий)"
	else
		ui_step "Установка Rspamd (пакет Debian)"
	fi
	apt_install rspamd
	sys_run "Автозагрузка Rspamd" systemctl enable --now rspamd

	# B1: пароль на web-UI Rspamd (без него любой по пути /rspamd/ зайдёт в панель)
	_rspamd_set_password

	# История в Redis: лимит строк + сжатие + приватность тем писем (ISPConfig не пишет этот файл)
	_rspamd_history_tuning

	# --- ClamAV (опционально: на малой RAM мастер мог отключить, INSTALL_CLAMAV=n) ---
	if [[ "${INSTALL_CLAMAV:-y}" != "y" ]]; then
		ui_info "ClamAV отключён (мало RAM/swap) — Rspamd работает без антивируса."
		log "rspamd: clamav пропущен (INSTALL_CLAMAV=n)"
	else
		ui_step "Установка ClamAV (антивирус)"
		apt_install clamav clamav-daemon
		# официальный CDN закрыт для части регионов: сначала выбрать, откуда качать базы
		clamav_mirror_apply
		clamav_mem_tuning
		# Первичное обновление баз (freshclam): останавливаем демон на время апдейта.
		# timeout: базы ~250 МБ, медленные зеркала «подвешивали» установку навсегда —
		# при превышении 15 мин продолжаем (демон clamav-freshclam доскачает сам).
		systemctl stop clamav-freshclam >>"$SETUP_LOG" 2>&1 || true
		ui_spin "Обновление антивирусных баз (freshclam, до 15 мин)" timeout 900 freshclam || \
			ui_warn "freshclam не успел/не смог сейчас — базы доскачает clamav-freshclam по расписанию."
		sys_run "Запуск clamav-freshclam" systemctl enable --now clamav-freshclam

		# clamav-daemon стартуем ТОЛЬКО если базы реально скачаны — иначе он падает
		# («No supported database files found»). Если баз нет — включаем, но не стартуем
		# (поднимется на следующем --update/перезагрузке, когда freshclam докачает).
		systemctl enable clamav-daemon >>"$SETUP_LOG" 2>&1 || true
		if compgen -G "/var/lib/clamav/main.c?d" >/dev/null && compgen -G "/var/lib/clamav/daily.c?d" >/dev/null; then
			if sys_run "Запуск clamav-daemon" systemctl restart clamav-daemon; then :; else
				ui_warn "clamav-daemon не запустился. Частые причины: мало RAM (clamd грузит сигнатуры, нужно ~1–2 ГБ) или базы повреждены."
				ui_info "Диагностика: ${UI_W}journalctl -u clamav-daemon${UI_NC} · ${UI_W}free -h${UI_NC}. Антиспам rspamd работает и без clamd."
			fi
		else
			ui_warn "Антивирусные базы ещё не докачаны — clamav-daemon пока не запускаю (иначе упадёт). Стартует после freshclam."
		fi
	fi

	ui_success "Rspamd установлен$([[ "${INSTALL_CLAMAV:-y}" == "y" ]] && echo " + ClamAV") (milter/DKIM настроит ISPConfig)."
	log "rspamd: установлен (clamav=${INSTALL_CLAMAV:-y}), ожидает интеграции в ISPConfig"
	return 0
}

# --- Откуда качать базы ClamAV -------------------------------------------------------
# Официальный CDN (database.clamav.net) части регионов отвечает 403 «Blocked by CDN». Тогда
# freshclam уходит в «cool-down» на сутки, баз нет, и clamav-daemon не стартует.
# CLAMAV_MIRROR в setup.conf:
#   auto      (по умолчанию) официальный CDN, если он отдаёт базы, иначе первое рабочее зеркало
#   official  только официальный CDN
#   URL       своё зеркало, например https://packages.microsoft.com/clamav
# Подменить базы зеркало не может: freshclam проверяет подпись ClamAV у файлов .cvd, так что
# худшее, что даст плохое зеркало, это старые базы. Зеркало пишется и в файл, и в debconf
# (clamav-freshclam/PrivateMirror): так его не сотрёт обновление пакета или dpkg-reconfigure.
CLAMAV_FRESHCLAM_CONF="${CLAMAV_FRESHCLAM_CONF:-/etc/clamav/freshclam.conf}"
CLAMAV_DB_DIR="${CLAMAV_DB_DIR:-/var/lib/clamav}"
CLAMAV_OFFICIAL=https://database.clamav.net
CLAMAV_MIRRORS_DEFAULT="https://packages.microsoft.com/clamav https://clamav-mirror.ru https://mirror.truenetwork.ru/clamav"

# Можно ли обновляться с адреса: 200, код ответа на daily.cvd (403…), 000 без связи или nosign.
# ClamAV 1.5+ проверяет базы по отдельной подписи daily-<номер>.cvd.sign и без неё их не берёт
# (packages.microsoft.com, например, отдаёт базы без подписей), поэтому для него ищем и её.
_clamav_probe() {
	local u="${1%/}" v c n ua
	v="$(freshclam --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
	ua="ClamAV/${v:-1.4.0}"
	c="$(curl -sI -o /dev/null -w '%{http_code}' -m 20 -A "$ua" "$u/daily.cvd" 2>/dev/null)"
	c="${c:-000}"
	[[ "$c" == 200 ]] || { echo "$c"; return 0; }
	if [[ -n "$v" && "$(printf '%s\n' 1.5.0 "$v" | sort -V | head -1)" == 1.5.0 ]]; then
		# номер базы: третье поле заголовка ClamAV-VDB:дата:номер:…
		n="$(curl -s -m 20 -r 0-99 -A "$ua" "$u/daily.cvd" 2>/dev/null | tr -d '\0' | cut -d: -f3)"
		[[ "$n" =~ ^[0-9]+$ ]] || { echo nosign; return 0; }
		c="$(curl -sI -o /dev/null -w '%{http_code}' -m 20 -A "$ua" "$u/daily-${n}.cvd.sign" 2>/dev/null)"
		[[ "$c" == 200 ]] || { echo nosign; return 0; }
	fi
	echo 200
}
_clamav_cur_mirror() { awk '$1 == "PrivateMirror" { print $2; exit }' "$CLAMAV_FRESHCLAM_CONF" 2>/dev/null; }
_clamav_bases_ok() {
	compgen -G "$CLAMAV_DB_DIR/main.c?d" >/dev/null && compgen -G "$CLAMAV_DB_DIR/daily.c?d" >/dev/null
}

# Записать зеркало (пусто = официальный CDN). Сначала файл, потом debconf: скрипт пакета
# при dpkg-reconfigure берёт значения из текущего файла.
_clamav_set_mirror() {
	local url="$1" f="$CLAMAV_FRESHCLAM_CONF"
	sed -i '/^PrivateMirror[[:space:]]/d' "$f"
	[[ -n "$url" ]] && echo "PrivateMirror ${url}" >>"$f"
	if command -v debconf-set-selections >/dev/null 2>&1; then
		echo "clamav-freshclam clamav-freshclam/PrivateMirror string ${url}" | debconf-set-selections 2>>"$SETUP_LOG"
		DEBIAN_FRONTEND=noninteractive dpkg-reconfigure -f noninteractive clamav-freshclam >>"$SETUP_LOG" 2>&1 || true
	fi
	# если пакет оставил свою версию файла, правим ещё раз
	if [[ "$(_clamav_cur_mirror)" != "$url" ]]; then
		sed -i '/^PrivateMirror[[:space:]]/d' "$f"
		[[ -n "$url" ]] && echo "PrivateMirror ${url}" >>"$f"
	fi
	[[ "$(_clamav_cur_mirror)" == "$url" ]]
}

# Выбрать и записать зеркало по CLAMAV_MIRROR. CLAMAV_MIRROR_CHANGED=1, если поменялось.
clamav_mirror_apply() {
	CLAMAV_MIRROR_CHANGED=0
	[[ -f "$CLAMAV_FRESHCLAM_CONF" ]] && command -v freshclam >/dev/null 2>&1 || return 0
	local mode="${CLAMAV_MIRROR:-auto}" cur want code m
	if [[ "${DRY_RUN:-0}" == "1" ]]; then
		ui_info "${UI_D}[dry-run]${UI_NC} ClamAV: откуда качать базы (CLAMAV_MIRROR=${mode})"
		return 0
	fi
	cur="$(_clamav_cur_mirror)"
	case "$mode" in
		official) want="" ;;
		auto)
			code="$(_clamav_probe "$CLAMAV_OFFICIAL")"
			if [[ "$code" == 200 ]]; then
				want=""
			elif [[ "$code" == 000 ]]; then
				ui_info "ClamAV: официальный CDN не ответил, зеркало не меняю."
				return 0
			else
				want=""
				for m in $cur $CLAMAV_MIRRORS_DEFAULT; do
					[[ "$(_clamav_probe "$m")" == 200 ]] && { want="$m"; break; }
				done
				if [[ -z "$want" ]]; then
					ui_warn "ClamAV: официальный CDN отвечает ${code}, и ни одно зеркало не отдаёт базы. Задайте своё: CLAMAV_MIRROR=адрес в setup.conf"
					return 0
				fi
				[[ "$want" == "$cur" ]] || ui_info "ClamAV: официальный CDN отвечает ${code} (закрыт для этого региона), беру зеркало ${want}"
			fi ;;
		http://*|https://*)
			want="${mode%/}"
			code="$(_clamav_probe "$want")"
			if [[ "$code" == nosign ]]; then
				ui_warn "ClamAV: зеркало ${want} отдаёт базы без подписей .sign, ClamAV 1.5 и новее их не примет. Ставлю, раз задано в CLAMAV_MIRROR."
			elif [[ "$code" != 200 ]]; then
				ui_warn "ClamAV: зеркало ${want} отвечает ${code}, но оно задано в CLAMAV_MIRROR, ставлю его."
			fi
			;;
		*)
			ui_warn "CLAMAV_MIRROR=${mode}: нужно auto, official или адрес зеркала."
			return 0 ;;
	esac
	[[ "$want" == "$cur" ]] && return 0
	if ! _clamav_set_mirror "$want"; then
		ui_warn "Не удалось записать зеркало в ${CLAMAV_FRESHCLAM_CONF} (см. ${SETUP_LOG})."
		return 0
	fi
	# после 403 freshclam сутки не пробует снова: метка в freshclam.dat, файл он создаст заново
	rm -f "$CLAMAV_DB_DIR/freshclam.dat"
	CLAMAV_MIRROR_CHANGED=1
	if [[ -n "$want" ]]; then ui_success "ClamAV: базы качаются с зеркала ${want}."
	else ui_success "ClamAV: базы снова качаются с официального CDN."; fi
	log "clamav: PrivateMirror '${cur}' → '${want}'"
	return 0
}

# Память для clamd. С базами он держит около 1 ГБ, а после каждого обновления баз по умолчанию
# грузит новые рядом со старыми (ConcurrentDatabaseReload) и на это время занимает вдвое больше.
# На сервере до 4 ГБ так можно поймать OOM, поэтому там базы перезагружаются по очереди: clamd
# на эти полминуты не проверяет письма, Rspamd пропускает их без антивируса.
# Строку в clamd.conf скрипт пакета при обновлении сохраняет: он собирает файл из текущего.
CLAMAV_CLAMD_CONF="${CLAMAV_CLAMD_CONF:-/etc/clamav/clamd.conf}"
_clamav_ram_mb() { awk '/^MemTotal:/ { print int($2 / 1024) }' /proc/meminfo 2>/dev/null; }
clamav_mem_tuning() {
	local f="$CLAMAV_CLAMD_CONF" ram want cur
	[[ -f "$f" ]] || return 0
	[[ "${DRY_RUN:-0}" == "1" ]] && return 0
	ram="$(_clamav_ram_mb)"; [[ -n "$ram" ]] || return 0
	want=yes; ((ram < 4096)) && want=no
	cur="$(awk '$1 == "ConcurrentDatabaseReload" { print tolower($2) }' "$f" | tail -1)"
	[[ "${cur:-yes}" == "$want" ]] && return 0
	sed -i '/^ConcurrentDatabaseReload[[:space:]]/d' "$f"
	echo "ConcurrentDatabaseReload ${want}" >>"$f"
	if [[ "$want" == no ]]; then
		ui_info "ClamAV: памяти ${ram} МБ, базы после обновления перезагружаются по очереди, без второй копии в памяти."
	fi
	log "clamav: ConcurrentDatabaseReload ${want} (RAM ${ram} МБ)"
	systemctl is-active --quiet clamav-daemon && systemctl restart clamav-daemon >>"$SETUP_LOG" 2>&1
	return 0
}

# Для luckyctl update: зеркало, а если баз нет или зеркало сменилось, скачать базы и поднять
# clamav-freshclam и clamav-daemon. clamav-daemon сам не поднимаем, если памяти мало
# (меньше CLAMAV_MIN_RAM_MB): там его убьёт OOM, и под удар попадут соседние службы.
clamav_update_step() {
	[[ -f "$CLAMAV_FRESHCLAM_CONF" ]] && command -v freshclam >/dev/null 2>&1 || return 0
	clamav_mirror_apply
	clamav_mem_tuning
	[[ "${DRY_RUN:-0}" == "1" ]] && return 0
	if [[ "${CLAMAV_MIRROR_CHANGED:-0}" == 1 ]] || ! _clamav_bases_ok; then
		systemctl stop clamav-freshclam >>"$SETUP_LOG" 2>&1 || true
		ui_spin "Обновление антивирусных баз (freshclam, до 15 мин)" timeout 900 freshclam || \
			ui_warn "freshclam не смог скачать базы, см. journalctl -u clamav-freshclam и ${SETUP_LOG}."
	fi
	if systemctl is-enabled --quiet clamav-freshclam 2>/dev/null && ! systemctl is-active --quiet clamav-freshclam; then
		systemctl restart clamav-freshclam >>"$SETUP_LOG" 2>&1 || ui_warn "clamav-freshclam не запустился, см. journalctl -u clamav-freshclam."
	fi
	if _clamav_bases_ok && systemctl is-enabled --quiet clamav-daemon 2>/dev/null && ! systemctl is-active --quiet clamav-daemon; then
		local ram; ram="$(_clamav_ram_mb)"
		if [[ -n "$ram" ]] && ((ram < ${CLAMAV_MIN_RAM_MB:-2800})); then
			ui_warn "clamav-daemon не запускаю: памяти ${ram} МБ, а clamd с базами держит около 1 ГБ и здесь упадёт с OOM. Rspamd работает без него. Отключить антивирус совсем (иначе его поднимет сокет при первом письме): systemctl disable --now clamav-daemon.socket clamav-daemon"
		elif systemctl restart clamav-daemon >>"$SETUP_LOG" 2>&1; then ui_success "clamav-daemon запущен: базы на месте."
		else ui_warn "clamav-daemon не запустился. Частые причины: мало RAM или повреждённые базы. journalctl -u clamav-daemon"; fi
	fi
	return 0
}

# Строки для luckyctl check (после строки службы ClamAV)
clamav_hc() {
	[[ -f "$CLAMAV_FRESHCLAM_CONF" ]] || return 0
	local m d
	m="$(_clamav_cur_mirror)"
	if ! _clamav_bases_ok; then
		_hc_warn "баз ClamAV нет: luckyctl update security (сам выберет зеркало, если CDN закрыт)"
	else
		d="$(find "$CLAMAV_DB_DIR" -maxdepth 1 -name 'daily.c?d' -mtime +3 2>/dev/null | head -1)"
		if [[ -n "$d" ]]; then _hc_warn "базы ClamAV не обновлялись больше 3 дней: luckyctl update security"
		else _hc_ok "базы ClamAV свежие${m:+ (зеркало ${m})}"; fi
	fi
	if [[ "$(systemctl show -p Result --value clamav-daemon 2>/dev/null)" == oom-kill ]]; then
		_hc_warn "clamav-daemon убит из-за нехватки памяти (OOM): clamd с базами держит около 1 ГБ. Добавить RAM или отказаться от антивируса: systemctl disable --now clamav-daemon.socket clamav-daemon"
	fi
	if journalctl -u clamav-freshclam --since "-2 days" --no-pager 2>/dev/null | grep -q 'Blocked by CDN'; then
		[[ -n "$m" ]] || _hc_warn "официальный CDN ClamAV закрыт для этого сервера: luckyctl update security переключит на зеркало"
	fi
	return 0
}

# B1: задать пароль на просмотр/управление web-UI Rspamd (controller).
# Генерируем пароль, хэшируем через rspamadm pw, пишем local.d/worker-controller.inc
# (rspamd мерджит local.d/). Пароль в открытом виде сохраняем в setup.conf.
_rspamd_set_password() {
	ui_step "Пароль на web-UI Rspamd"
	local pw; pw="$(config_get_or_gen_password RSPAMD_PASSWORD 20)"
	if [[ "${DRY_RUN:-0}" == "1" ]]; then
		ui_info "${UI_D}[dry-run]${UI_NC} rspamadm pw → хэш в /etc/rspamd/local.d/worker-controller.inc"
		return 0
	fi
	command -v rspamadm >/dev/null 2>&1 || { ui_warn "rspamadm не найден — пароль Rspamd не задан."; return 0; }
	local hash; hash="$(rspamadm pw -p "$pw" 2>/dev/null)"
	if [[ -z "$hash" ]]; then ui_warn "rspamadm pw не вернул хэш — пропуск."; return 0; fi
	mkdir -p /etc/rspamd/local.d
	cat >/etc/rspamd/local.d/worker-controller.inc <<RSP
# luckystack: web-UI Rspamd — слушать только локально (наружу через nginx /rspamd/)
bind_socket = "localhost:11334";
password = "${hash}";
enable_password = "${hash}";
secure_ip = "127.0.0.1";
RSP
	sys_run "Перезапуск Rspamd" systemctl restart rspamd
	ui_success "Пароль Rspamd установлен (открытый — в setup.conf: RSPAMD_PASSWORD)."
}

# История rspamd в Redis: размер (nrows), сжатие, приватность тем писем (хэшируются).
# ISPConfig этот файл НЕ создаёт — наш тюнинг безопасен (Perfect Server делает то же вручную).
_rspamd_history_tuning() {
	[[ "${DRY_RUN:-0}" == "1" ]] && return 0
	mkdir -p /etc/rspamd/local.d
	cat >/etc/rspamd/local.d/history_redis.conf <<'HIST'
# luckystack: история rspamd в Redis
nrows = 2500;
compress = true;
subject_privacy = true;
HIST
	systemctl reload rspamd >>"$SETUP_LOG" 2>&1 || systemctl restart rspamd >>"$SETUP_LOG" 2>&1 || true
	ui_success "Rspamd: история в Redis (nrows=2500, compress, subject_privacy)."
}

stage_rspamd_summary() { echo "Antispam: Rspamd + ClamAV (интеграция через ISPConfig)"; }
