#!/usr/bin/env bats
# ISPConfig 3.4 и свежая nightly: ключи P-384, наша тёмная тема; просроченное продление acme.sh

load helpers

setup() {
	load_libs ui core healthcheck ispconfig i18n
	ui_info() { :; }; ui_warn() { :; }; ui_success() { :; }
	T="${BATS_TEST_TMPDIR}"
	php() { return "${PHP_RC:-0}"; }
	export ISPC_LE_CLASS="$T/letsencrypt.inc.php"
	TH="$T/default"; mkdir -p "$TH/templates" "$TH/assets/stylesheets"
	C="$T/example.com_ecc"; mkdir -p "$C"
}

renew_at() { printf "Le_Domain='example.com'\nLe_NextRenewTimeStr='x'\nLe_NextRenewTime='%s'\n" "$1" >"$C/example.com.conf"; }

@test "ec-256 меняется на ec-384, остальное не тронуто" {
	printf '%s\n' "\$a = ' --keylength ec-256';" "\$b = ' --keylength 4096';" >"$ISPC_LE_CLASS"
	_ispconfig_le_p384
	[ "$(cat "$ISPC_LE_CLASS")" = "\$a = ' --keylength ec-384';"$'\n'"\$b = ' --keylength 4096';" ]
	[ ! -e "$ISPC_LE_CLASS.new" ]
}

@test "в файле уже ec-384: файл не перезаписывается" {
	echo "\$a = ' --keylength ec-384';" >"$ISPC_LE_CLASS"
	touch -d '2020-01-01' "$ISPC_LE_CLASS"
	_ispconfig_le_p384
	[ "$(date -r "$ISPC_LE_CLASS" +%Y)" = 2020 ]
}

@test "php -l не прошёл: файл ISPConfig остаётся прежним" {
	echo "\$a = ' --keylength ec-256';" >"$ISPC_LE_CLASS"
	PHP_RC=1
	run _ispconfig_le_p384
	[ "$status" -eq 1 ]
	grep -q 'ec-256' "$ISPC_LE_CLASS"
	[ ! -e "$ISPC_LE_CLASS.new" ]
}

@test "новый дизайн узнаётся по своему переключателю, прежний нет" {
	echo "<html><head></head>" >"$TH/templates/main.tpl.htm"
	run _ispc_theme_has_dark "$TH"; [ "$status" -ne 0 ]
	echo "setAttribute('data-nz-theme','dark')" >>"$TH/templates/main.tpl.htm"
	_ispc_theme_has_dark "$TH"
}

@test "наша тёмная тема убирается из нового дизайна целиком" {
	printf '%s\n' "data-nz-theme" "<link href='x/ss-dark.css?v=7' />" "<script src='x/ss-dark.js'></script>" \
		"<button id='logout-button'></button>" "<button id='ss-theme-toggle'></button>" "</html>" >"$TH/templates/main.tpl.htm"
	touch "$TH/assets/stylesheets/ss-dark.css" "$TH/assets/stylesheets/ss-dark.js"
	echo "ss-dark" >"$T/metrics.htm"; echo "stock" >"$T/metrics.htm.ssbak"
	_ispc_theme_dark_remove "$TH" "$T/metrics.htm"
	[ "$(cat "$TH/templates/main.tpl.htm")" = "data-nz-theme"$'\n'"<button id='logout-button'></button>"$'\n'"</html>" ]
	[ -z "$(ls "$TH/assets/stylesheets")" ]
	[ "$(cat "$T/metrics.htm")" = stock ]
}

@test "продление просрочено: считаются дни" {
	renew_at $(( $(date +%s) - 26 * 86400 - 60 ))
	[ "$(_hc_renew_overdue "$C")" = 26 ]
}

@test "срок ещё не подошёл, прошли сутки или срок неизвестен: молчим" {
	renew_at $(( $(date +%s) + 86400 ));  run _hc_renew_overdue "$C"; [ "$status" -ne 0 ]
	renew_at $(( $(date +%s) - 86400 ));  run _hc_renew_overdue "$C"; [ "$status" -ne 0 ]
	echo "Le_Domain='example.com'" >"$C/example.com.conf"; run _hc_renew_overdue "$C"; [ "$status" -ne 0 ]
	rm "$C/example.com.conf"; run _hc_renew_overdue "$C"; [ "$status" -ne 0 ]
}

@test "перевод: длинное сообщение о продлении не путается с коротким" {
	export LC_ALL=C.UTF-8
	LANG_DIR="${REPO}/lang"; i18n_load en
	[ "$(t 'LE a.ru: не продлевается уже 26 дн., истекает через 4 дн. Причина: /var/log/ispconfig/acme.log')" = "LE a.ru: renewal has been failing for 26 days, expires in 4 days. Reason: /var/log/ispconfig/acme.log" ]
}

@test "ISPConfig 3.4: тумблер встаёт в classic, новая тема и дашборд не тронуты" {
	export ISPC_WEB="$T/web" ASSETS_DIR="$REPO/assets"
	D="$ISPC_WEB/themes/default"; K="$ISPC_WEB/themes/classic/templates/main.tpl.htm"
	M="$ISPC_WEB/dashboard/dashlets/templates/metrics.htm"
	mkdir -p "$D/templates" "$D/assets/stylesheets" "${K%/*}" "${M%/*}"
	install() { cp "${@: -2:1}" "${@: -1}"; }; chown() { :; }
	echo "data-nz-theme id='logout-button'" >"$D/templates/main.tpl.htm"
	echo "background-color: white;" >"$M"
	printf '%s\n' "</head>" "<button id='logout-button'></button>" "</html>" >"$K"
	_ispconfig_deploy_theme_dark
	[ "$(cat "$D/templates/main.tpl.htm")" = "data-nz-theme id='logout-button'" ]
	[ "$(cat "$M")" = "background-color: white;" ]
	[ "$(grep -c 'ss-theme-toggle' "$K")" = 1 ]
	[ -s "$ISPC_WEB/themes/classic/assets/stylesheets/ss-dark.css" ]
	cp "$K" "$T/once"
	_ispconfig_deploy_theme_dark
	cmp "$K" "$T/once"
}

# Нужен настоящий php, в setup он подменён заглушкой.
real_php() { unset -f php; command -v php >/dev/null 2>&1 || skip "нет php"; }

@test "русский перевод: недостающее дописано, готовое не тронуто, повтор ничего не меняет" {
	real_php
	I="$T/iface"; mkdir -p "$I/lib/lang" "$I/web/tools/lib/lang"
	printf '%s\n' '<?php' "\$wb['a'] = 'Security check';" "\$wb['b'] = 'Delete';" "\$wb['c'] = 'Thursday';" "\$wb['d'] = 'Page';" '?>' >"$I/web/tools/lib/lang/en.lng"
	printf '%s\n' '<?php' "\$wb['b'] = 'Стереть';" "\$wb['c'] = 'Черверг';" "\$wb['d'] = 'Страница';" '?>' >"$I/web/tools/lib/lang/ru.lng"
	cp "$I/web/tools/lib/lang/en.lng" "$I/lib/lang/en.lng"; cp "$I/web/tools/lib/lang/ru.lng" "$I/lib/lang/ru.lng"
	# своя страница: та же короткая строка там значит другое
	printf '%s\n' '<?php' "\$wb['x'] = 'Block';" '?>' >"$I/web/tools/lib/lang/en_antiscan.lng"
	printf '%s\n' '<?php' "\$wb['x'] = 'Блокировать';" '?>' >"$I/web/tools/lib/lang/ru_antiscan.lng"
	php "$REPO/assets/ispconfig/lang-ru/apply.php" "$I"
	[ "$(wc -l <"$I/web/tools/lib/lang/ru_antiscan.lng")" -eq 3 ]
	f="$I/web/tools/lib/lang/ru.lng"
	[ "$(php -r 'include $argv[1]; echo implode("|", array($wb["a"], $wb["b"], $wb["c"], $wb["d"]));' "$f")" = "Проверка безопасности|Стереть|Четверг|Страница" ]
	a="$(cksum <"$f")"
	php "$REPO/assets/ispconfig/lang-ru/apply.php" "$I"
	[ "$a" = "$(cksum <"$f")" ]
	[ "$(grep -c 'LuckyStack: перевод, начало' "$f")" = 1 ]
}

@test "журнал: текст экранируется, ошибки и фон различаются" {
	real_php
	out="$(php -r 'require $argv[1]; echo ss_log_html("2026-12-25T15:55:03+03:00 host postfix/smtp[2]: to=<u@example.com>, status=bounced <script>\n0 errors\n2026-12-25T15:55:04+03:00 host dovecot: imap-login: Disconnected (no auth attempts in 0 secs): error x");' "$REPO/assets/ispconfig/common/ss_log.inc.php")"
	[[ "$out" != *"<script>"* ]]
	[ "$(grep -o 'sl-l sl-err' <<<"$out" | wc -l)" -eq 1 ]
	[ "$(grep -o 'sl-l sl-dim' <<<"$out" | wc -l)" -eq 1 ]
	[[ "$out" == *"15:55:03"* && "$out" == *"25.12.2026"* ]]
}

@test "show_log.php правится один раз, без нужной строки остаётся прежним" {
	real_php
	export ISPC_IFACE="$T/iface2" ASSETS_DIR="$REPO/assets"
	mkdir -p "$ISPC_IFACE/lib/lang" "$ISPC_IFACE/web/monitor"
	mv_keep() { mv -f "$1" "$2"; }
	chown() { return 1; }  # пользователя ispconfig может не быть
	printf '%s\n' '<?php' '$logDataHtml = "";' '$app->tpl->setVar("log_data", $logDataHtml);' >"$ISPC_IFACE/web/monitor/show_log.php"
	_ispconfig_deploy_ui_ru_logs; _ispconfig_deploy_ui_ru_logs
	[ "$(grep -c ss_log_html "$ISPC_IFACE/web/monitor/show_log.php")" = 1 ]
	echo '<?php // другая версия' >"$ISPC_IFACE/web/monitor/show_log.php"
	_ispconfig_deploy_ui_ru_logs
	[ "$(cat "$ISPC_IFACE/web/monitor/show_log.php")" = '<?php // другая версия' ]
}

@test "штатный Firewall: отключается один раз и только если портами управляет наша страница" {
	T="$BATS_TEST_TMPDIR"; ISPC_FW_PLUGIN="$T/p"; UFW_BEFORE_RULES="$T/r"; ISPC_FW_EXTERNAL_DONE=""
	config_set() { printf -v "$1" '%s' "$2"; }
	_ispc_server_cfg_php() { echo "$1" >>"$T/calls"; echo ok; }
	_ispc_native_fw_active() { [ -n "$NATIVE" ]; }
	[ -f /usr/local/ispconfig/server/lib/config.inc.php ] || skip "нужен ISPConfig"
	echo old >"$ISPC_FW_PLUGIN"; echo '# luckystack: restrict-isp START' >"$UFW_BEFORE_RULES"
	_ispconfig_server_cfg; [ "$(tail -1 "$T/calls")" = n ]                 # ISPConfig до 3.4
	echo is_managed_externally >"$ISPC_FW_PLUGIN"
	NATIVE=1; _ispconfig_server_cfg; [ "$(tail -1 "$T/calls")" = n ]       # работает штатный
	NATIVE=""; _ispconfig_server_cfg; [ "$(tail -1 "$T/calls")" = y ]; [ "$ISPC_FW_EXTERNAL_DONE" = y ]
	_ispconfig_server_cfg; [ "$(tail -1 "$T/calls")" = n ]                 # выбор в панели не трогаем
}

@test "штатные страницы Firewall: пояснение вставляется после проверки прав и один раз" {
	command -v php >/dev/null || skip "нет php"
	d="$BATS_TEST_TMPDIR"
	printf '<?php\n$app->auth->check_module_permissions("admin");\nif(!$app->auth->is_admin()) die("no");\n$x = 1;\n' >"$d/firewall_list.php"
	printf '<?php\n$other = 1;\n' >"$d/firewall_edit.php"
	_ispconfig_native_firewall_page "$d"; _ispconfig_native_firewall_page "$d"
	[ "$(grep -c firewall_restrict_native "$d/firewall_list.php")" = 1 ]
	sed -n 4p "$d/firewall_list.php" | grep -q firewall_restrict_native
	[ "$(cat "$d/firewall_edit.php")" = "$(printf '<?php\n$other = 1;')" ]; [ ! -e "$d/firewall_edit.php.new" ]
}
