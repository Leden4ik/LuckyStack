<?php
/*
  LuckyStack: страница «Антисканер» ↔ luckyctl antiscan (root-cron, раз в минуту).

  Интерфейс ISPConfig работает не от root и не может трогать ipset, ufw и setup.conf. Страница
  кладёт действия в очередь ss_antiscan_job, а этот скрипт выполняет их через luckyctl antiscan
  и пишет состояние (luckyctl antiscan json) в ss_antiscan_state. Состояние обновляется после
  каждого действия и не реже раза в 5 минут.

  Ещё здесь: когда меняется список «Доверенные IP» (ss_trusted_ip), исключения антисканера
  пересобираются (luckyctl antiscan rebuild), доверенный адрес не должен попасть под блок.
  Всё из базы проверяется заново, аргументы идут через escapeshellarg.
*/

$conf = array();
require '/usr/local/ispconfig/server/lib/config.inc.php';
require '/usr/local/ispconfig/server/lib/app.inc.php';
if(!function_exists('exec')) exit(1);

$lock = @fopen('/run/ss-antiscan-sync.lock', 'c');
if($lock === false) $lock = @fopen(sys_get_temp_dir().'/ss-antiscan-sync.lock', 'c');
if($lock === false || !flock($lock, LOCK_EX | LOCK_NB)) exit(0);

$LC = is_executable('/usr/local/bin/luckyctl') ? '/usr/local/bin/luckyctl' : 'luckyctl';

function run($cmd, &$rc = null) { $o = array(); exec($cmd.' 2>&1', $o, $rc); return $o; }
function st_get($k) { global $app; $r = $app->db->queryOneRecord("SELECT value, UNIX_TIMESTAMP(updated) AS ts FROM ss_antiscan_state WHERE name = ?", $k); return is_array($r) ? $r : null; }
function st_set($k, $v) { global $app; $app->db->query("REPLACE INTO ss_antiscan_state (name, value, updated) VALUES (?, ?, NOW())", $k, (string)$v); }
// вывод luckyctl без цветов и рамок, не длиннее 4000 символов
function clean_out($lines) {
	$s = preg_replace('/\x1b\[[0-9;]*[A-Za-z]/', '', implode("\n", (array)$lines));
	// рамка заголовка luckyctl в панели не нужна
	$s = preg_replace('/^\s*(═+|Антисканер|Anti-scanner)\s*$/mu', '', $s);
	$s = trim(preg_replace("/\n{3,}/", "\n\n", $s));
	return strlen($s) > 4000 ? substr($s, -4000) : $s;
}
// IP или подсеть для исключения: IPv4 не шире /16, IPv6 не шире /32
function as_valid($t) {
	$t = (string)$t;
	if(strpos($t, '/') === false) return (bool)filter_var($t, FILTER_VALIDATE_IP);
	$p = explode('/', $t, 2);
	if(!ctype_digit($p[1])) return false;
	$m = (int)$p[1];
	if(filter_var($p[0], FILTER_VALIDATE_IP, FILTER_FLAG_IPV4)) return ($m >= 16 && $m <= 32);
	if(filter_var($p[0], FILTER_VALIDATE_IP, FILTER_FLAG_IPV6)) return ($m >= 32 && $m <= 128);
	return false;
}
function clean_comment($s) { return substr(trim(preg_replace('/[^\p{L}\p{N} ._,:()@-]+/u', ' ', (string)$s)), 0, 80); }

$lists_ok = array('scan', 'skipa', 'gov');
$refresh = false;

// --- 1) очередь действий (до 3 за прогон) ---
$jobs = $app->db->queryAllRecords("SELECT id, action, arg FROM ss_antiscan_job WHERE status = 'pending' ORDER BY id ASC LIMIT 3");
foreach((array)$jobs as $job) {
	$a = (string)$job['action']; $arg = (string)$job['arg']; $cmd = null;
	if(in_array($a, array('watch', 'block', 'off', 'update'), true)) {
		$cmd = $LC.' antiscan '.$a;
	} elseif($a === 'lists') {
		$ids = array_values(array_intersect(preg_split('/[\s,]+/', $arg, -1, PREG_SPLIT_NO_EMPTY), $lists_ok));
		if($ids) $cmd = $LC.' antiscan lists '.implode(' ', array_map('escapeshellarg', $ids));
	} elseif($a === 'allow_add' || $a === 'allow_del') {
		$p = preg_split('/\s+/', trim($arg), 2);
		if(as_valid($p[0])) {
			$cmd = $LC.' antiscan allow '.($a === 'allow_add' ? 'add' : 'del').' '.escapeshellarg($p[0]);
			$c = isset($p[1]) ? clean_comment($p[1]) : '';
			if($a === 'allow_add' && $c !== '') $cmd .= ' '.escapeshellarg($c);
		}
	}
	if($cmd === null) {
		$app->db->query("UPDATE ss_antiscan_job SET status = 'error', result = 'некорректное действие', processed = NOW() WHERE id = ?", (int)$job['id']);
		continue;
	}
	$o = run('timeout 600 '.$cmd, $rc);
	$app->db->query("UPDATE ss_antiscan_job SET status = ?, result = ?, processed = NOW() WHERE id = ?", $rc === 0 ? 'done' : 'error', clean_out($o), (int)$job['id']);
	$refresh = true;
}
$app->db->query("DELETE FROM ss_antiscan_job WHERE processed IS NOT NULL AND processed < (NOW() - INTERVAL 30 DAY)");

// --- 2) «Доверенные IP» поменялись — пересобрать исключения ---
$tr = @$app->db->queryOneRecord("SELECT MD5(IFNULL(GROUP_CONCAT(target ORDER BY target SEPARATOR ' '), '')) AS h FROM ss_trusted_ip");
if(is_array($tr) && isset($tr['h'])) {
	$prev = st_get('trusted_hash');
	if($prev === null || $prev['value'] !== $tr['h']) {
		run('timeout 120 '.$LC.' antiscan rebuild', $rc);
		if($rc === 0) st_set('trusted_hash', $tr['h']);
		$refresh = true;
	}
}

// --- 3) состояние для страницы ---
$js = st_get('json');
if($refresh || $js === null || (time() - (int)$js['ts']) >= 300 || st_get('refresh') !== null) {
	$o = run('timeout 120 '.$LC.' antiscan json', $rc);
	$line = '';
	foreach($o as $l) if(isset($l[0]) && $l[0] === '{') $line = $l;   // только строка JSON
	if($rc === 0 && is_array(json_decode($line, true))) {
		st_set('json', $line);
		st_set('error', '');
	} else {
		st_set('error', clean_out($o));
	}
	$app->db->query("DELETE FROM ss_antiscan_state WHERE name = 'refresh'");
}

flock($lock, LOCK_UN);
exit(0);
