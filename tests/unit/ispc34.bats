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
