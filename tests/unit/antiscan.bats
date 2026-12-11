#!/usr/bin/env bats
# Антисканер: разбор списков, блок правил в before.rules, хук в before.init

load helpers

setup() {
	load_libs ui core antiscan
	SETUP_LOG="${BATS_TEST_TMPDIR}/setup.log"
	R="${BATS_TEST_TMPDIR}/before.rules"
	cat >"$R" <<'RULES'
*filter
:ufw-before-input - [0:0]
-A ufw-before-input -i lo -j ACCEPT
-A ufw-before-input -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
-A ufw-before-input -m conntrack --ctstate INVALID -j DROP
# luckystack: restrict START
-A ufw-before-input -p tcp --dport 8080 -j ACCEPT
# luckystack: restrict END
COMMIT
RULES
}

@test "разбор: частные сети, слишком широкие и мусор отбрасываются" {
	run _as_parse 4 <<'L'
# комментарий
1.2.3.0/24
1.2.3.4
10.1.0.0/16
192.168.1.0/24
5.0.0.0/8
6.7.8.9/33
999.1.1.1
01.2.3.4
100.64.1.0/24
45.10.0.77/22
L
	[ "$status" -eq 0 ]
	[ "$output" = $'1.2.3.0/24\n1.2.3.4/32\n45.10.0.0/22' ]
}

@test "разбор: IPv6 только глобальные и не шире /24" {
	run _as_parse 6 <<'L'
2a00:1450::/32
2001:db8::/32
fe80::/10
fc00::/7
2a00::/16
2a03:2880:f000::1
2a03::1::2
1.2.3.4
L
	[ "$status" -eq 0 ]
	[ "$output" = $'2a00:1450::/32\n2a03:2880:f000::1/128' ]
}

@test "исключения: частные адреса и /32 разрешены, шире /16 нет" {
	run _as_parse 4 1 <<'L'
192.168.1.10
10.0.0.0/16
10.0.0.0/8
L
	[ "$output" = $'192.168.1.10/32\n10.0.0.0/16' ]
}

@test "блок встаёт сразу после RELATED,ESTABLISHED и повторно не дублируется" {
	_as_rules_block "$R" ufw-before-input ls_antiscan watch
	_as_rules_block "$R" ufw-before-input ls_antiscan watch
	[ "$(grep -c '^# luckystack: antiscan START' "$R")" -eq 1 ]
	run awk '/RELATED,ESTABLISHED/ {getline; print; exit}' "$R"
	[ "$output" = '# luckystack: antiscan START' ]
	grep -qF -- '--comment ls-antiscan-watch' "$R"
	! grep -qF -- '-j DROP' <(sed -n '/antiscan START/,/antiscan END/p' "$R")
	grep -qF -- '--log-prefix "[LS-ANTISCAN] "' "$R"
}

@test "block меняет правило на DROP, off возвращает файл как был" {
	cp "$R" "$R.orig"
	_as_rules_block "$R" ufw-before-input ls_antiscan watch
	_as_rules_block "$R" ufw-before-input ls_antiscan block
	grep -qF -- '--comment ls-antiscan-block -j DROP' "$R"
	! grep -qF 'ls-antiscan-watch' "$R"
	_as_rules_block "$R" ufw-before-input ls_antiscan off
	cmp "$R" "$R.orig"
}

@test "без якоря блок встаёт перед первым правилом цепочки" {
	sed -i '/RELATED,ESTABLISHED/d' "$R"
	_as_rules_block "$R" ufw-before-input ls_antiscan block
	run awk '/^:ufw-before-input/ {getline; print; exit}' "$R"
	[ "$output" = '# luckystack: antiscan START' ]
}

@test "нет цепочки: ошибка, файл не тронут" {
	printf '*filter\nCOMMIT\n' >"$R"
	cp "$R" "$R.orig"
	run _as_rules_block "$R" ufw-before-input ls_antiscan block
	[ "$status" -ne 0 ]
	cmp "$R" "$R.orig"
}

@test "хук в before.init: после #!/bin/sh, до exit 0, один раз" {
	AS_BEFORE_INIT="${BATS_TEST_TMPDIR}/before.init"
	printf '#!/bin/sh\nset -e\n[ -d /nope ] || exit 0\ncase "$1" in start) ;; esac\nexit 0\n' >"$AS_BEFORE_INIT"
	_as_hook_ensure
	_as_hook_ensure
	[ "$(grep -cxF "$AS_HOOK2" "$AS_BEFORE_INIT")" -eq 1 ]
	[ "$(sed -n 3p "$AS_BEFORE_INIT")" = "$AS_HOOK2" ]
	[ -x "$AS_BEFORE_INIT" ]
}

@test "хук совпадает со строками плагина firewall_restrict" {
	local php="${REPO}/assets/ispconfig/firewall-ext/firewall_restrict_plugin.inc.php"
	grep -qF '"# luckystack: наборы антисканера (ls-antiscan-sets)\n"' "$php"
	grep -qF 'start|flush-on-reload) [ -x /usr/local/sbin/ls-antiscan-sets ] && /usr/local/sbin/ls-antiscan-sets || true ;; esac\n' "$php"
	[ "$AS_HOOK1" = '# luckystack: наборы антисканера (ls-antiscan-sets)' ]
}

@test "списки: включённые по умолчанию scan и skipa, мусор в ANTISCAN_LISTS игнорируется" {
	unset ANTISCAN_LISTS
	[ "$(_as_enabled)" = "scan skipa" ]
	ANTISCAN_LISTS="gov,bogus scan"
	[ "$(_as_enabled)" = "scan gov" ]
	ANTISCAN=nonsense
	[ "$(_as_mode)" = off ]
}
