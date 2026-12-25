<?php
/*
  LuckyStack: синхронизатор CrowdSec ↔ панель ISPConfig (root-cron, раз в минуту).

  Интерфейс ISPConfig (непривилегированный пользователь) не может дёргать cscli (root).
  Поэтому:
    1) панель пишет запросы (снять решение по IP) в очередь crowdsec_action (status='pending');
    2) этот скрипт (root) их выполняет (cscli decisions delete) и обновляет кэш активных
       решений (таблица crowdsec_decision), который читает страница «CrowdSec».
    3) правила (сценарии): «только наблюдать» это штатный режим симуляции CrowdSec. Срабатывания
       пишутся, бан не ставится. Список правил и счётчики за 7 дней в таблице crowdsec_scenario.

  Источник — `cscli decisions list -o json`: массив алертов, в каждом decisions[] + source{cn,as_name}.
*/

$conf = array();
require '/usr/local/ispconfig/server/lib/config.inc.php';
require '/usr/local/ispconfig/server/lib/app.inc.php';

if(!function_exists('exec')) exit(1);
exec('which cscli 2>/dev/null', $w, $rc);
if($rc !== 0 || empty($w)) exit(0);

$SIM_FILE = '/etc/crowdsec/simulation.yaml';

// Состояние симуляции: array(включена ли для всех, список исключений). Если включена для всех,
// исключения это правила, которые банят, иначе это правила, которые только наблюдают.
function cs_sim_state($yaml) {
	$all = (bool)preg_match('/^simulation:\s*true\b/m', $yaml);
	$ex = array(); $in = false;
	foreach(explode("\n", $yaml) as $l) {
		if(preg_match('/^exclusions:/', $l)) { $in = true; continue; }
		if($in && preg_match('/^\s*-\s*["\']?([A-Za-z0-9_.\/-]+)["\']?\s*$/', $l, $m)) { $ex[$m[1]] = true; continue; }
		if($in && preg_match('/^[^\s#-]/', $l)) $in = false;
	}
	return array($all, $ex);
}
function cs_sim_is($name, $st) { return $st[0] xor isset($st[1][$name]); }
// Новый текст simulation.yaml: части $names только наблюдают ($watch) или снова банят.
function cs_sim_yaml($st, $names, $watch) {
	foreach($names as $n) { if($st[0] xor $watch) $st[1][$n] = true; else unset($st[1][$n]); }
	$y = 'simulation: '.($st[0] ? 'true' : 'false')."\n";
	if($st[1]) { $y .= "exclusions:\n"; foreach(array_keys($st[1]) as $n) $y .= '    - '.$n."\n"; }
	return $y;
}
// Имена частей правила. В одном файле их бывает несколько, и режим у каждой свой, поэтому
// «cscli simulation enable правило» переключил бы только часть с тем же именем.
function cs_parts($name, $text) {
	preg_match_all('/^name:\s*["\']?([A-Za-z0-9_.\/-]+)/m', $text, $m);
	return array_values(array_unique(array_merge(array($name), $m[1])));
}
// Установленные правила: имя => array(описание, части)
function cs_rules() {
	$out = array(); $rc = 1; $res = array();
	exec('cscli scenarios list -o json 2>/dev/null', $out, $rc);
	$j = json_decode(implode("\n", $out), true);
	if($rc !== 0 || empty($j['scenarios']) || !is_array($j['scenarios'])) return $res;
	foreach($j['scenarios'] as $s) {
		if(empty($s['name']) || (isset($s['status']) && strpos((string)$s['status'], 'enabled') === false)) continue;
		$n = (string)$s['name'];
		$res[$n] = array(isset($s['description']) ? (string)$s['description'] : '',
			cs_parts($n, empty($s['local_path']) ? '' : (string)@file_get_contents($s['local_path'])));
	}
	return $res;
}
function cs_put($file, $text) {
	$t = $file.'.luckystack';
	if(@file_put_contents($t, $text) !== strlen($text)) { @unlink($t); return false; }
	@chmod($t, @fileperms($file) & 0777);
	return @rename($t, $file);
}

$force = false;       // список правил обновить сразу
$rules = null;        // установленные правила, читаются при надобности
$sim_done = array();  // действия, которым нужна перезагрузка настроек CrowdSec
$sim_old = '';        // прежний simulation.yaml

// --- 1) выполнить отложенные действия (снятие бана по IP, режим правила) ---
$acts = $app->db->queryAllRecords("SELECT id, action, value FROM crowdsec_action WHERE status = 'pending' ORDER BY id ASC LIMIT 100");
if(is_array($acts)) {
	foreach($acts as $a) {
		$val = (string)$a['value'];
		$o = array(); $rc = 1;
		if($a['action'] === 'delete_ip' && filter_var($val, FILTER_VALIDATE_IP)) {
			exec('cscli decisions delete --ip '.escapeshellarg($val).' 2>&1', $o, $rc);
		} elseif($a['action'] === 'sim_on' || $a['action'] === 'sim_off') {
			if($rules === null) $rules = cs_rules();
			$force = true;
			$cur = @file_get_contents($SIM_FILE);
			if(!isset($rules[$val])) $o = array('unknown rule');
			elseif($cur === false || !cs_put($SIM_FILE, cs_sim_yaml(cs_sim_state($cur), $rules[$val][1], $a['action'] === 'sim_on'))) $o = array($SIM_FILE.': write error');
			else {
				if(!$sim_done) $sim_old = $cur;
				$sim_done[] = $a['id'];
				continue;
			}
		} else {
			$o = array('invalid value');
		}
		$app->db->query("UPDATE crowdsec_action SET status = ?, result = ?, processed = NOW() WHERE id = ?",
			($rc === 0 ? 'done' : 'error'), substr(trim(implode(' ', $o)), 0, 255), $a['id']);
	}
}

// Одна перезагрузка настроек на все изменения. Не прошла: возвращаем прежний файл.
if($sim_done) {
	$o = array(); $rc = 1;
	exec('systemctl reload crowdsec 2>&1', $o, $rc);
	if($rc !== 0) cs_put($SIM_FILE, $sim_old);
	foreach($sim_done as $id) {
		$app->db->query("UPDATE crowdsec_action SET status = ?, result = ?, processed = NOW() WHERE id = ?",
			($rc === 0 ? 'done' : 'error'), ($rc === 0 ? 'ok' : substr('reload: '.trim(implode(' ', $o)), 0, 255)), $id);
	}
}

// --- 2) обновить кэш активных решений ---
$out = array(); $rc = 0;
exec('cscli decisions list -o json 2>/dev/null', $out, $rc);
$arr = json_decode(implode("\n", $out), true);

$app->db->query("DELETE FROM crowdsec_decision");
if(is_array($arr)) {
	foreach($arr as $al) {
		$src = (isset($al['source']) && is_array($al['source'])) ? $al['source'] : array();
		$cn  = isset($src['cn']) ? (string)$src['cn'] : '';
		$asn = isset($src['as_name']) ? (string)$src['as_name'] : '';
		$decs = (isset($al['decisions']) && is_array($al['decisions'])) ? $al['decisions'] : array();
		foreach($decs as $d) {
			if(isset($d['simulated']) && $d['simulated']) continue;
			$g = function($k) use ($d) { return isset($d[$k]) ? (string)$d[$k] : ''; };
			$app->db->query(
				"INSERT INTO crowdsec_decision (value, scope, scenario, origin, type, country, as_name, duration, updated) VALUES (?,?,?,?,?,?,?,?,NOW())",
				substr($g('value'), 0, 64), substr($g('scope'), 0, 16), substr($g('scenario'), 0, 128),
				substr($g('origin'), 0, 32), substr($g('type'), 0, 16), substr($cn, 0, 8),
				substr($asn, 0, 128), substr($g('duration'), 0, 32)
			);
		}
	}
}

// --- 3) сводка по origin (вкл. community blocklist CAPI) — дёшево прямо из sqlite CrowdSec.
// Детальная таблица выше (cscli decisions list, по умолчанию) — только ЛОКАЛЬНЫЕ решения (их
// можно снимать). Community blocklist (CAPI) — это десятки тысяч IP, их показываем СВОДКОЙ.
$app->db->query("DELETE FROM crowdsec_origin");
$csdb = '/var/lib/crowdsec/data/crowdsec.db';
if(class_exists('PDO') && is_readable($csdb)) {
	try {
		$cs = new PDO('sqlite:'.$csdb);
		$cs->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
		$q = $cs->query("SELECT origin, COUNT(*) c FROM decisions WHERE until > datetime('now') AND COALESCE(simulated, 0) = 0 GROUP BY origin");
		foreach($q as $r) {
			$app->db->query("INSERT INTO crowdsec_origin (origin, cnt, updated) VALUES (?,?,NOW())",
				substr((string)$r['origin'], 0, 32), (int)$r['c']);
		}
		$cs = null;
	} catch(Exception $e) { /* иная схема/нет доступа — сводку пропускаем */ }
}

// --- 4) правила: режим и срабатывания за 7 дней (раз в 5 минут или сразу после изменения) ---
$r = $app->db->queryOneRecord("SELECT TIMESTAMPDIFF(SECOND, MAX(updated), NOW()) AS age FROM crowdsec_scenario");
if($force || !is_array($r) || !isset($r['age']) || (int)$r['age'] >= 290) {
	if($rules === null) $rules = cs_rules();
	if($rules) {
		$hits = array(); $last = array();
		if(class_exists('PDO') && is_readable($csdb)) {
			try {
				$cs = new PDO('sqlite:'.$csdb);
				$cs->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
				foreach($cs->query("SELECT scenario, simulated, source_value, COUNT(*) c, MAX(created_at) t FROM alerts WHERE created_at > datetime('now', '-7 days') GROUP BY 1, 2, 3 ORDER BY t DESC") as $q) {
					$n = (string)$q['scenario']; $k = $q['simulated'] ? 'w' : 'b';
					$hits[$n][$k] = (isset($hits[$n][$k]) ? $hits[$n][$k] : 0) + (int)$q['c'];
					// кого правило забанило бы: последние адреса из наблюдения
					if($k === 'w' && (!isset($last[$n]) || count($last[$n]) < 5)) $last[$n][] = (string)$q['source_value'];
				}
				$cs = null;
			} catch(Exception $e) { /* иная схема: счётчики останутся нулевыми */ }
		}
		$st = cs_sim_state((string)@file_get_contents($SIM_FILE));
		$app->db->query("DELETE FROM crowdsec_scenario");
		foreach($rules as $n => $r) {
			// режим «наблюдает», только если наблюдают все части; срабатывания частей складываются
			$sim = true; $c = array('b' => 0, 'w' => 0); $ips = array();
			foreach($r[1] as $p) {
				if(!cs_sim_is($p, $st)) $sim = false;
				foreach($c as $k => $v) if(isset($hits[$p][$k])) $c[$k] += $hits[$p][$k];
				if(isset($last[$p])) $ips = array_merge($ips, $last[$p]);
			}
			$app->db->query("REPLACE INTO crowdsec_scenario (name, description, simulated, banned, watched, last_ips, updated) VALUES (?,?,?,?,?,?,NOW())",
				substr($n, 0, 128), substr($r[0], 0, 255), $sim ? 'y' : 'n', $c['b'], $c['w'],
				substr(implode(', ', array_slice(array_unique($ips), 0, 5)), 0, 255));
		}
	}
}

// подчистить старые выполненные действия
$app->db->query("DELETE FROM crowdsec_action WHERE status <> 'pending' AND processed < (NOW() - INTERVAL 7 DAY)");
exit(0);
?>
