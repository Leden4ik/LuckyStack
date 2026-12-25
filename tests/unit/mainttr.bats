#!/usr/bin/env bats
# Перевод строк, которые сервер готовит для панели обслуживания (ss-maint-sync.php)

load helpers

@test "все проверки из ss-maint-sync.php есть в английском словаре" {
	run python3 - "$REPO" <<'PY'
import re,sys
r=sys.argv[1]
src=open(r+'/assets/ispconfig/maint-panel/ss-maint-sync.php',encoding='utf-8').read()
keys=[re.escape(k).replace('%s','.*') for k in re.findall(r'^_I18N\["(.*?)"\]=',open(r+'/lang/en.lng',encoding='utf-8').read(),re.M)]
pats=[re.compile('^'+k+'$') for k in keys]
bad=[]
for l in src.splitlines():
    for m in re.finditer(r"\$add\('(?:ok|warn|fail)', (.*?)\);",l):
        # выражение PHP: строковые куски как есть, всё между ними это значение
        txt=re.sub(r"'((?:[^'\\]|\\.)*)'",lambda x:'\x01'+x[1]+'\x01',m[1])
        parts=txt.split('\x01'); s=''.join(p if i%2 else ('X' if p.strip() else '') for i,p in enumerate(parts))
        if not any(p.match(s) for p in pats): bad.append(s)
print('\n'.join(bad)); sys.exit(bool(bad))
PY
	echo "$output"
	[ "$status" -eq 0 ]
}

@test "строки панели переводятся, значения остаются на местах" {
	load_libs i18n
	LANG_DIR="$REPO/lang"; i18n_load en
	[ "$(t 'OpenSSL 3.5.10 поддерживается до 2030-04-08')" = "OpenSSL 3.5.10 is supported until 2030-04-08" ]
	[ "$(t 'обновление: Антисканер')" = "update: Anti-scanner" ]
}
