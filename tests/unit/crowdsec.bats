#!/usr/bin/env bats
# Режим «только наблюдать» для правил CrowdSec: панель, cron-скрипт и проверка здоровья

load helpers

P() { echo "$REPO/assets/ispconfig/crowdsec-panel"; }

# состояние правила по simulation.yaml глазами cron-скрипта: y = только наблюдает
sim() {
	command -v php >/dev/null || skip "нет php"
	{ echo '<?php'; sed -n '/^function cs_sim_state/,/^function cs_sim_is/p' "$(P)/ss-crowdsec-sync.php"
	  echo 'echo cs_sim_is($argv[2], cs_sim_state(file_get_contents($argv[1]))) ? "y" : "n";'; } >"$BATS_TEST_TMPDIR/s.php"
	php "$BATS_TEST_TMPDIR/s.php" "$1" "$2"
}

@test "наблюдение: список правил и общий режим" {
	f="$BATS_TEST_TMPDIR/s.yaml"; load_libs healthcheck
	printf 'simulation: false\nexclusions:\n    - crowdsecurity/ssh-bf\n    - "my/rule"\n' >"$f"
	[ "$(sim "$f" crowdsecurity/ssh-bf)" = y ]; [ "$(sim "$f" my/rule)" = y ]
	[ "$(sim "$f" crowdsecurity/ssh)" = n ]
	[ "$(_hc_cs_sim "$f")" = 2 ]
	printf 'exclusions:\n- a/b\nsimulation: true\n' >"$f"
	[ "$(sim "$f" a/b)" = n ]; [ "$(sim "$f" c/d)" = y ]
	[ "$(_hc_cs_sim "$f")" = all ]
	printf 'simulation: false\nexclusions: []\n' >"$f"
	[ "$(sim "$f" a/b)" = n ]; [ "$(_hc_cs_sim "$f")" = 0 ]
	printf 'simulation: off\n# exclusions:\n# - "crowdsecurity/ssh-bf"\n' >"$f"
	[ "$(sim "$f" crowdsecurity/ssh-bf)" = n ]; [ "$(_hc_cs_sim "$f")" = 0 ]
}

@test "правило переключается вместе со всеми своими частями" {
	command -v php >/dev/null || skip "нет php"
	{ echo '<?php'; sed -n '/^function cs_sim_state/,/^\/\/ Установленные правила/p' "$(P)/ss-crowdsec-sync.php"
	  cat <<'PHP'
$p = cs_parts('a/bf', "type: leaky\nname: a/bf\nlabels:\n  name: no\n---\nname: \"a/bf_enum\"\n");
if($p !== array('a/bf', 'a/bf_enum')) exit(1);
$off = cs_sim_state("simulation: false\n# exclusions:\n#  - x/y\n");
$y = cs_sim_yaml($off, $p, true);
if($y !== "simulation: false\nexclusions:\n    - a/bf\n    - a/bf_enum\n") exit(2);
if(cs_sim_yaml(cs_sim_state($y), $p, false) !== "simulation: false\n") exit(3);
$all = cs_sim_yaml(cs_sim_state("simulation: true\n"), $p, false);
if($all !== "simulation: true\nexclusions:\n    - a/bf\n    - a/bf_enum\n") exit(4);
if(cs_sim_yaml(cs_sim_state($all), $p, true) !== "simulation: true\n") exit(5);
PHP
	} >"$BATS_TEST_TMPDIR/s.php"
	php "$BATS_TEST_TMPDIR/s.php"
}

@test "все строки страницы CrowdSec есть в обоих словарях" {
	for l in ru en; do
		for k in $(grep -oE "'[a-z][a-z_]+_txt'" "$(P)/admin/crowdsec_list.php" | tr -d "'" | sort -u) sim_on_queued_txt sim_off_queued_txt; do
			grep -q "^\$wb\['$k'\]" "$(P)/admin/lib/lang/${l}_crowdsec.lng" || { echo "$l: $k"; false; }
		done
	done
}
