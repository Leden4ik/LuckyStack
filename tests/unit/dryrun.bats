#!/usr/bin/env bats
# Демо-режим ничего не пишет в систему

load helpers

@test "файл с доступами: демо не трогает, обычный запуск пишет" {
	load_libs ui
	eval "$(sed -n '/^_write_access_file() {/,/^}/p' "$REPO/server-setup.sh")"
	state_get() { :; }
	f="$BATS_TEST_TMPDIR/access.txt"; echo "настоящие" >"$f"
	DRY_RUN=1 _write_access_file "$f"
	[ "$(cat "$f")" = "настоящие" ]
	DRY_RUN=0 SERVER_FQDN=s.example.com _write_access_file "$f"
	grep -q "https://s.example.com:8080" "$f"
	[ "$(stat -c %a "$f")" = 600 ]
}
