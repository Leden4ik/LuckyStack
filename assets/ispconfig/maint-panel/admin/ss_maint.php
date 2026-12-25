<?php
/*
  LuckyStack: страница «Обслуживание сервера» (только админ). Показывает состояние сервера
  и проверки, запускает обновление по списку разрешённых пунктов, меняет настройки установщика
  и показывает журнал действий в наших панелях.

  Интерфейс работает не от root: страница только ставит задание в очередь ss_maint_job, а root-cron
  ss-maint-sync.php его проверяет и выполняет. Действия только POST с CSRF-токеном, каждое пишется
  в журнал. Локализована (en + язык пользователя).
*/

require_once '../../lib/config.inc.php';
require_once '../../lib/app.inc.php';
require_once '../../lib/ss_panel.inc.php';
require_once '../../lib/ss_log.inc.php';
$app->auth->check_module_permissions('admin');
if(!$app->auth->is_admin()) die('Allowed for administrators only.');
$app->uses('functions');

$wb = array();
$_ld = __DIR__.'/lib/lang/';
@include $_ld.'en_ss_maint.lng';
$_ul = isset($_SESSION['s']['language']) ? preg_replace('/[^a-z]/', '', $_SESSION['s']['language']) : 'en';
if($_ul && $_ul !== 'en' && file_exists($_ld.$_ul.'_ss_maint.lng')) @include $_ld.$_ul.'_ss_maint.lng';
function _mL($k) { global $wb; return isset($wb[$k]) ? $wb[$k] : $k; }
// строка от сервера (проверка, шаг, результат): русскому пользователю как есть, остальным перевод
$tr = function($s) use ($_ul) {
	static $map = null;
	global $app;
	if($_ul === 'ru') return $s;
	if($map === null) {
		$r = $app->db->queryOneRecord("SELECT value FROM ss_maint_setting WHERE name='tr_en'");
		$map = is_array($r) ? (array)json_decode((string)$r['value'], true) : array();
	}
	return isset($map[$s]) ? $map[$s] : str_replace(' (БД ', ' (DB ', (string)$s);
};
// название панели, действия или состояния; неизвестное показывается как есть
$au = function($k, $def) { $t = _mL('au_'.$k.'_txt'); return ($t === 'au_'.$k.'_txt' || $t === '') ? $def : $t; };
$h = function($s) { global $app; return $app->functions->htmlentities((string)$s); };

// Списки дублируют ss-maint-sync.php: здесь для показа, проверка обязательная там.
$ITEMS = array('pkgs', 'security', 'confcustom', 'mail', 'certs', 'rcplugins', 'backup', 'notify', 'tuning', 'nginx', 'ispconfig');
$ITEMS_CORE = array('nginx', 'ispconfig');
$SET_GROUPS = array(
	'set_group_nginx_txt'    => array('OPENSSL_BRANCH' => array('3.5', '4.1', '4.0'), 'NGINX_CHANNEL' => array('stable', 'mainline'),
		'NGX_BROTLI' => 0, 'NGX_ZSTD' => 0, 'NGX_ZLIBNG' => 0, 'NGX_HEADERMOD' => 0, 'NGX_CACHEPURGE' => 0, 'NGX_SETMISC' => 0, 'NGX_VTS' => 0, 'NGX_JEMALLOC' => 0, 'NGX_NATIVE_OPT' => 0,
		'NGX_QUIC_GSO' => 0, 'NGX_QUIC_RETRY' => 0),
	'set_group_apache_txt'   => array('APACHE_WAF' => array('detect', 'block', 'off')),
	'set_group_security_txt' => array('NGX_TIGHT_TIMEOUTS' => 0, 'SEC_SERVICE_HARDEN' => 0, 'SEC_AUTO_UPDATES_3RD' => 0, 'SEC_USERNS_OFF' => 0, 'SSH_TCP_FORWARD' => 0, 'FTP_TLS_REQUIRED' => 0, 'RC_BRANCH' => array('1.6', '1.7')),
);
// Веб-сервер (пишет ss-maint-sync.php): на Apache нет сборки и отката nginx, и его настроек тоже
$web = 'nginx';
$_w = $app->db->queryOneRecord("SELECT value FROM ss_maint_setting WHERE name='webserver'");
if(is_array($_w) && isset($_w['value']) && $_w['value'] === 'apache') $web = 'apache';
if($web === 'apache') {
	unset($SET_GROUPS['set_group_nginx_txt']);
	$ITEMS = array_values(array_diff($ITEMS, array('nginx')));
	$ITEMS_CORE = array_values(array_diff($ITEMS_CORE, array('nginx')));
} else {
	unset($SET_GROUPS['set_group_apache_txt']);
}
$RB_TARGETS = ($web === 'apache') ? array('roundcube') : array('nginx', 'roundcube');
// подписи значений в списках (если нет перевода, показывается само значение)
// строка с вариантом для веб-сервера: 'x_txt' → 'x_apache_txt', если такой перевод есть
$mLw = function($k) use ($web) { $a = preg_replace('/_txt$/', '_'.$web.'_txt', $k); return (_mL($a) !== $a) ? _mL($a) : _mL($k); };
$VAL_LABEL = function($k, $o) { $t = _mL('val_'.$k.'_'.$o.'_txt'); return ($t === 'val_'.$k.'_'.$o.'_txt') ? $o : $t; };

$TABS = array('overview', 'update', 'changes', 'settings', 'audit');
$tab = isset($_GET['tab']) ? (string)$_GET['tab'] : 'overview';
if(!in_array($tab, $TABS, true)) $tab = 'overview';
// Разделы проверки сервера, которые показываем отдельным блоком (luckyctl cve и blacklist)
$FIX_GROUPS = array('Исправления безопасности', 'Репутация почты');

$msg = '';
$pending = $app->db->queryOneRecord("SELECT id, action, status FROM ss_maint_job WHERE status IN ('pending','running') ORDER BY id ASC LIMIT 1");
$busy = (is_array($pending) && !empty($pending));

$queue = function($action, $payload = null) use ($app) {
	$app->db->query("INSERT INTO ss_maint_job (action, payload, status, created) VALUES (?, ?, 'pending', NOW())", $action, $payload === null ? null : json_encode($payload));
};

if(ss_is_action()) {
	$do = ss_post('do');
	if($busy) {
		$msg = '<div class="alert alert-info"><b>'.$h(_mL('busy_txt')).'</b></div>';
	} elseif($do === 'refresh' || $do === 'healthcheck' || $do === 'fix_ww') {
		$queue($do);
		ss_audit('maint', $do);
		$busy = true;
	} elseif($do === 'jail') {
		// как при правке пользователя в Sites → Shell users: chroot=jailkit через очередь ISPConfig
		$u = ss_post('user');
		$r = $app->db->queryOneRecord("SELECT shell_user_id FROM shell_user WHERE username=? AND active='y' AND (chroot='' OR chroot='no')", $u);
		if(is_array($r) && !empty($r)) {
			$app->db->datalogUpdate('shell_user', array('chroot' => 'jailkit'), 'shell_user_id', (int)$r['shell_user_id']);
			// проверки безопасности пересчитаются на ближайшем проходе cron
			$app->db->query("UPDATE ss_maint_setting SET updated = NOW() - INTERVAL 1 DAY WHERE name='versions'");
			ss_audit('maint', 'jail', $u);
			$msg = '<div class="alert alert-success">'.$h(sprintf(_mL('jail_done_txt'), $u)).'</div>';
		}
	} elseif($do === 'update') {
		$items = array_values(array_intersect($ITEMS, preg_split('/[\s,]+/', ss_post('items'), -1, PREG_SPLIT_NO_EMPTY)));
		if(empty($items)) $msg = '<div class="alert alert-warning">'.$h(_mL('no_items_txt')).'</div>';
		else {
			$queue('update', array('items' => $items));
			ss_audit('maint', 'update', implode(' ', $items));
			$busy = true;
		}
	} elseif($do === 'rollback') {
		$target = ss_post('target');
		if(in_array($target, $RB_TARGETS, true)) {
			$queue('rollback', array('target' => $target));
			ss_audit('maint', 'rollback', $target);
			$busy = true;
		}
	} elseif($do === 'save') {
		$p = array();
		$em = ss_post('sec_email');
		if($em !== '') {
			if(preg_match('/^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/', $em)) $p['SEC_ADMIN_EMAIL'] = $em;
			else $msg = '<div class="alert alert-warning">'.$h(_mL('bad_email_txt')).'</div>';
		}
		foreach($SET_GROUPS as $g) foreach($g as $k => $vals) {
			$v = ss_post('s_'.$k);
			$allowed = is_array($vals) ? $vals : array('y', 'n');
			if(in_array($v, $allowed, true)) $p[$k] = $v;
		}
		$queue('save', $p);
		$summary = array(); foreach($p as $k => $v) $summary[] = $k.'='.$v;
		ss_audit('maint', 'save', implode(' ', $summary));
		$busy = true;
	}
}

$st = array();
foreach((array)$app->db->queryAllRecords("SELECT name, value, updated FROM ss_maint_setting") as $r) { $st[$r['name']] = $r['value']; $st[$r['name'].'__t'] = $r['updated']; }
$g = function($k, $d = '') use ($st) { return isset($st[$k]) ? $st[$k] : $d; };
$J = function($k) use ($g) { $v = json_decode($g($k, ''), true); return is_array($v) ? $v : array(); };
$problem = $g('installer_problem');
$can_run = ($problem === '' && $g('installer_dir') !== '');

$page = 'admin/ss_maint.php';
echo '<div class="page-header"><h1>'.$h(_mL('head_txt')).'</h1></div>';
echo $msg;
echo ss_action_form('maint');
if($problem !== '') echo '<div class="alert alert-danger"><b>'.$h(_mL('installer_bad_txt')).'</b> '.$h($problem).'</div>';
elseif($g('installer_dir') === '') echo '<div class="alert alert-info">'.$h(_mL('no_data_txt')).'</div>';

echo '<ul class="nav nav-tabs" style="margin-bottom:15px">';
foreach($TABS as $t) {
	echo '<li'.($t === $tab ? ' class="active"' : '').'><a href="#" class="ss-mt-nav" data-u="'.$h($page.'?tab='.$t).'">'.$h(_mL('tab_'.$t.'_txt')).'</a></li>';
}
echo '</ul>';
if($busy) echo '<div class="alert alert-warning">⏳ <b>'.$h(_mL('busy_txt')).'</b> '.$h(_mL('busy_hint_txt')).'</div>';

// Куда идти, чтобы исправить проверку. Тексты проверок приходят из ss-maint-sync.php и --healthcheck.
$FIXES = array(
	'/двухфакторн/u'                                  => 'tools/user_settings.php',
	'/Письма о безопасности/u'                        => $page.'?tab=settings',
	'/уведомления никуда/u'                           => 'admin/notify_settings.php',
	'/бэкап|\/var\/vmail/ui'                          => 'admin/backup_restore_list.php',
	'/ограничений systemd/u'                          => $page.'?tab=settings',
	'/Автообновления PHP/u'                           => $page.'?tab=settings',
	'/OpenSSL/u'                                      => $page.'?tab=settings',
	'/Пакетов к обновлению|setup\.log/u'              => $page.'?tab=update',
	'/Shell-пользовател/u'                            => 'sites/shell_user_list.php',
	'/^PHP [0-9.]+:? поддержка закончилась/u'        => 'sites/web_vhost_domain_list.php',
	'/^Roundcube 1[.][0-9]+ больше не/u'              => $page.'?tab=settings',
	'/luckyctl update (nginx|pkgs|security)/u'        => $page.'?tab=update',
	'/^PHP [0-9.]+/u'                                 => 'sites/web_vhost_domain_list.php',
);
// Пояснение к строке проверки: текст с рабочими ссылками (адреса только https, после экранирования)
$note = function($c) use ($h, $tr) {
	if(empty($c[2])) return '';
	$t = preg_replace('#(https://[A-Za-z0-9./_-]+)#', '<a href="$1" target="_blank" rel="noopener noreferrer">$1</a>', $h($tr($c[2])));
	return '<br><span class="help-block" style="display:inline">'.$t.'</span>';
};
$fix = function($lvl, $text) use ($FIXES, $h, $busy, $can_run) {
	if($lvl === 'ok') return '';
	$off = ($busy || !$can_run) ? ' style="opacity:.5;pointer-events:none"' : '';
	// исправление прямо отсюда: запись для всех снимается заданием root-cron (прежние права сохраняются)
	if(preg_match('/^Файлов сайтов с записью для всех/u', $text)) {
		return ' <a href="#" class="btn btn-default btn-xs ss-mt-act" data-do="fix_ww" data-confirm="'.$h(_mL('ww_confirm_txt')).'"'.$off.'>'.$h(_mL('ww_btn_txt')).'</a>';
	}
	// каждого shell-пользователя без jail можно перевести в jail отдельной кнопкой
	if(preg_match('/^Shell-пользователи без jail: (.+)$/u', $text, $m)) {
		$b = '';
		foreach(preg_split('/,\s*/', $m[1]) as $u) {
			if(!preg_match('/^[A-Za-z0-9._-]+$/', $u)) continue;
			$b .= ' <a href="#" class="btn btn-default btn-xs ss-mt-act" data-do="jail" data-user="'.$h($u).'" data-confirm="'.$h(sprintf(_mL('jail_confirm_txt'), $u)).'"'.$off.'>'.$h(sprintf(_mL('jail_btn_txt'), $u)).'</a>';
		}
		return $b;
	}
	foreach($FIXES as $re => $u) if(preg_match($re, $text)) return ' <a href="#" class="btn btn-default btn-xs ss-mt-nav" data-u="'.$h($u).'">'.$h(_mL('fix_btn_txt')).'</a>';
	return '';
};

$icon = array('ok' => '<span class="text-success">✓</span>', 'warn' => '<span class="text-warning">!</span>', 'fail' => '<span class="text-danger">✗</span>', 'info' => '<span class="text-muted">i</span>');
$dis = ($busy || !$can_run) ? ' style="opacity:.5;pointer-events:none"' : '';

if($tab === 'overview') {
	echo '<p><a href="#" class="btn btn-default ss-mt-act" data-do="refresh"'.$dis.'>'.$h(_mL('refresh_btn_txt')).'</a> '
		.'<a href="#" class="btn btn-default ss-mt-act" data-do="healthcheck"'.$dis.'>'.$h(_mL('health_btn_txt')).'</a></p>';

	$v = $J('versions');
	echo '<table class="table table-auto" style="max-width:820px"><tbody>';
	foreach(array('luckystack', 'os', 'kernel', 'nginx', 'apache', 'waf', 'openssl', 'php', 'php_default', 'mariadb', 'ispconfig', 'roundcube', 'uptime') as $k) {
		$vk = 'ver_'.$k.'_'.$web.'_txt'; if(_mL($vk) === $vk) $vk = 'ver_'.$k.'_txt';
		if(!empty($v[$k])) echo '<tr><th style="width:240px">'.$h(_mL($vk)).'</th><td>'.$h($k === 'waf' ? $VAL_LABEL('APACHE_WAF', $v[$k]) : $tr($v[$k])).'</td></tr>';
	}
	if($g('installer_dir') !== '') echo '<tr><th>'.$h(_mL('installer_txt')).'</th><td><code>'.$h($g('installer_dir')).'</code> ('.$h($g('installer_date')).')</td></tr>';
	echo '</tbody></table>';

	$order = array('fail' => 0, 'warn' => 1, 'ok' => 2);
	$checks = $J('checks');
	usort($checks, function($a, $b) use ($order) { return $order[$a[0]] - $order[$b[0]]; });
	echo '<h3>'.$h(_mL('security_head_txt')).'</h3>';
	if(empty($checks)) echo '<p class="help-block">'.$h(_mL('no_data_txt')).'</p>';
	else {
		echo '<table class="table table-auto" style="max-width:820px"><tbody>';
		foreach($checks as $c) echo '<tr><td style="width:24px">'.$icon[$c[0]].'</td><td>'.$h($tr($c[1])).$fix($c[0], $c[1]).'</td></tr>';
		echo '</tbody></table>';
	}
	if(is_file(ISPC_WEB_PATH.'/tools/security_check.php')) echo '<p class="help-block">'.$h(_mL('ispc_check_txt')).' <a href="#" class="ss-mt-nav" data-u="tools/security_check.php">'.$h(_mL('ispc_check_link_txt')).'</a></p>';

	$hc = $J('health');
	// Исправления безопасности и репутация почты: все строки, вместе с «в порядке»
	$fx = array();
	foreach($FIX_GROUPS as $gn) if(!empty($hc['groups'][$gn])) $fx[$gn] = $hc['groups'][$gn];
	echo '<h3>'.$h(_mL('fixes_head_txt')).'</h3><p class="help-block">'.$h($mLw('fixes_desc_txt')).'</p>';
	if(empty($fx)) echo '<p class="help-block">'.$h(_mL('no_data_txt')).'</p>';
	else {
		echo '<table class="table table-auto" style="max-width:820px"><colgroup><col style="width:28px"><col></colgroup><tbody>';
		foreach($fx as $gn => $rows) {
			echo '<tr><th colspan="2" style="padding-top:14px">'.$h($tr($gn)).'</th></tr>';
			foreach($rows as $c) {
				$lv = isset($icon[$c[0]]) ? $c[0] : 'info';
				echo '<tr><td style="width:24px">'.$icon[$lv].'</td><td>'.$h($tr($c[1])).$fix($lv, $c[1]).$note($c).'</td></tr>';
			}
		}
		echo '</tbody></table>';
	}

	echo '<h3>'.$h(_mL('health_head_txt')).'</h3>';
	if(empty($hc['groups'])) echo '<p class="help-block">'.$h(_mL('no_data_txt')).'</p>';
	else {
		$cn = $hc['counts'];
		echo '<p>'.$h(_mL('health_time_txt')).' '.$h($hc['time']).': <span class="text-success">OK '.(int)$cn['ok'].'</span>, <span class="text-warning">'.$h(_mL('warn_txt')).' '.(int)$cn['warn'].'</span>, <span class="text-danger">'.$h(_mL('fail_txt')).' '.(int)$cn['fail'].'</span></p>';
		echo '<table class="table table-auto" style="max-width:820px"><tbody>';
		$any = false;
		foreach($hc['groups'] as $gn => $rows) foreach($rows as $c) {
			if($c[0] === 'ok' || $c[0] === 'info' || in_array($gn, $FIX_GROUPS, true)) continue;
			$any = true;
			echo '<tr><td style="width:24px">'.$icon[$c[0]].'</td><td style="width:220px">'.$h($tr($gn)).'</td><td>'.$h($tr($c[1])).$fix($c[0], $c[1]).$note($c).'</td></tr>';
		}
		if(!$any) echo '<tr><td>'.$icon['ok'].'</td><td colspan="2">'.$h(_mL('health_all_ok_txt')).'</td></tr>';
		echo '</tbody></table>';
	}
}

if($tab === 'update') {
	$apt = $g('apt_upgradable');
	echo '<p>'.$h(_mL('update_desc_txt')).'</p>';
	echo '<div style="max-width:820px">';
	foreach($ITEMS as $i) {
		$checked = in_array($i, array('pkgs', 'security'), true) ? ' checked' : '';
		echo '<div class="checkbox"><label><input type="checkbox" class="ss-mt-item" value="'.$h($i).'"'.$checked.'> <b>'.$h(_mL('item_'.$i.'_txt')).'</b>';
		if($i === 'pkgs' && $apt !== '' && (int)$apt > 0) echo ' <span class="label label-warning">'.(int)$apt.'</span>';
		echo '<br><span class="help-block" style="display:inline">'.$h(_mL('item_'.$i.'_hint_txt')).'</span></label></div>';
	}
	echo '<div class="alert alert-warning">'.$h($mLw('update_warn_txt')).'</div>';
	echo '<a href="#" class="btn btn-default formbutton-success" id="mt_run"'.$dis.'>'.$h(_mL('update_btn_txt')).'</a>';
	echo '</div>';

	$rb = $J('rollback');
	echo '<h3>'.$h(_mL('rollback_head_txt')).'</h3><p>'.$h(_mL('rollback_desc_txt')).'</p>';
	echo '<table class="table table-auto" style="max-width:820px"><tbody>';
	foreach($RB_TARGETS as $t) {
		echo '<tr><th style="width:140px">'.$h(_mL('rollback_'.$t.'_txt')).'</th><td>';
		if(!empty($rb[$t])) echo $h(_mL('rollback_to_txt')).' '.$h($rb[$t]).'</td><td style="width:120px"><a href="#" class="btn btn-default btn-sm ss-mt-rollback" data-t="'.$h($t).'"'.$dis.'>'.$h(_mL('rollback_btn_txt')).'</a>';
		else echo '<span class="help-block" style="display:inline">'.$h(_mL('rollback_none_txt')).'</span></td><td>';
		echo '</td></tr>';
	}
	echo '</tbody></table>';

	$last = $app->db->queryOneRecord("SELECT id, status, result, log, started, processed FROM ss_maint_job WHERE action IN ('update','rollback') ORDER BY id DESC LIMIT 1");
	if(is_array($last) && !empty($last)) {
		$cl = ($last['status'] === 'done') ? 'text-success' : (($last['status'] === 'error') ? 'text-danger' : 'text-warning');
		echo '<h3>'.$h(_mL('log_head_txt')).' #'.(int)$last['id'].' <small class="'.$cl.'">'.$h($au('s_'.$last['status'], $last['status'])).'</small></h3>';
		if($last['result']) echo '<p class="'.$cl.'">'.$h($tr($last['result'])).'</p>';
		if($last['log']) {
			$lines = explode("\n", (string)$last['log']);
			echo '<div style="max-height:420px;overflow:auto">'.ss_log_html(implode("\n", array_slice($lines, -250))).'</div>';
			echo '<p class="help-block">'.$h(_mL('log_full_txt')).' <code>/var/log/luckystack/panel/job-'.(int)$last['id'].'.log</code></p>';
		}
	}

	$jobs = $app->db->queryAllRecords("SELECT id, action, status, result, created, processed FROM ss_maint_job ORDER BY id DESC LIMIT 12");
	if(is_array($jobs) && !empty($jobs)) {
		echo '<h3>'.$h(_mL('history_head_txt')).'</h3><table class="table table-auto" style="max-width:820px"><thead class="dark"><tr><th>'.$h(_mL('col_action_txt')).'</th><th>'.$h(_mL('col_status_txt')).'</th><th>'.$h(_mL('col_when_txt')).'</th></tr></thead><tbody>';
		foreach($jobs as $j) {
			$c = ($j['status'] === 'done') ? 'text-success' : (($j['status'] === 'error') ? 'text-danger' : 'text-warning');
			echo '<tr><td>'.$h($au('a_'.$j['action'], $j['action'])).'</td><td class="'.$c.'"><b>'.$h($au('s_'.$j['status'], $j['status'])).'</b>'.($j['result'] ? ' <span class="help-block" style="display:inline">'.$h($tr($j['result'])).'</span>' : '').'</td><td>'.$h($j['processed'] ?: $j['created']).'</td></tr>';
		}
		echo '</tbody></table>';
	}
}

if($tab === 'changes') {
	echo '<p>'.$h(_mL('changes_desc_txt')).'</p>';
	$ch = $J('changes');
	$steps = isset($ch['steps']) && is_array($ch['steps']) ? $ch['steps'] : array();
	if(empty($steps)) echo '<p class="help-block">'.$h(_mL('changes_empty_txt')).'</p>';
	else {
		$opc = array('+' => 'text-success', '~' => 'text-warning', '-' => 'text-danger');
		echo '<table class="table table-auto" style="max-width:980px"><thead class="dark"><tr><th style="width:150px">'.$h(_mL('col_when_txt')).'</th><th>'.$h(_mL('changes_step_txt')).'</th><th style="width:90px">'.$h(_mL('changes_files_txt')).'</th></tr></thead><tbody>';
		foreach($steps as $i => $s) {
			$files = isset($s['files']) && is_array($s['files']) ? $s['files'] : array();
			$total = (int)(isset($s['total']) ? $s['total'] : count($files));
			echo '<tr><td style="white-space:nowrap">'.$h(isset($s['time']) ? $s['time'] : '').'</td><td><a href="#" class="ss-mt-toggle" data-i="'.(int)$i.'">'.$h($tr(isset($s['label']) ? $s['label'] : '')).'</a>'
				.'<div class="ss-mt-files" id="ss_mt_f'.(int)$i.'" style="display:none;margin-top:6px;font-family:monospace;font-size:12px;word-break:break-all">';
			foreach($files as $f) {
				$op = (is_array($f) && isset($f[0], $opc[$f[0]])) ? $f[0] : '~';
				echo '<div><span class="'.$opc[$op].'">'.$h($op).'</span> '.$h(isset($f[1]) ? $f[1] : '').'</div>';
			}
			if($total > count($files)) echo '<div class="help-block">'.$h(_mL('changes_more_txt')).' '.($total - count($files)).'</div>';
			echo '</div></td><td>'.$total.'</td></tr>';
		}
		echo '</tbody></table>';
		echo '<p class="help-block">'.$h(_mL('changes_hint_txt')).'</p>';
	}
}

if($tab === 'settings') {
	$cfg = $J('cfg');
	$used = $J('module_used');
	echo '<p>'.$h(_mL('settings_desc_txt')).'</p>';
	echo '<div class="alert alert-info">'.$h($mLw('settings_apply_txt')).'</div>';
	foreach($SET_GROUPS as $gl => $keys) {
		echo '<h3>'.$h(_mL($gl)).'</h3><table class="table table-auto" style="max-width:820px"><tbody>';
		foreach($keys as $k => $vals) {
			$cur = isset($cfg[$k]) ? $cfg[$k] : '';
			// у некоторых настроек на Apache своя подпись (set_KEY_apache_txt), если она есть
			$lk = function($s) use ($k, $web) { $a = 'set_'.$k.'_'.$web.$s; return (_mL($a) !== $a) ? _mL($a) : _mL('set_'.$k.$s); };
			echo '<tr><td style="width:300px"><b>'.$h($lk('_txt')).'</b><br><span class="help-block" style="display:inline">'.$h($lk('_hint_txt')).'</span>';
			if(isset($used[$k]) && $used[$k] === 'y') echo '<br><span class="text-warning">'.$h(_mL('module_in_use_txt')).'</span>';
			elseif(isset($used[$k]) && $cur === 'y') echo '<br><span class="help-block" style="display:inline">'.$h(_mL('module_unused_txt')).'</span>';
			echo '</td><td>';
			echo '<select class="form-control ss-mt-set" data-k="'.$h($k).'" style="width:auto">';
			$opts = is_array($vals) ? $vals : array('y', 'n');
			foreach($opts as $o) {
				$label = is_array($vals) ? $VAL_LABEL($k, $o) : _mL($o === 'y' ? 'on_txt' : 'off_txt');
				echo '<option value="'.$h($o).'"'.($o === $cur ? ' selected' : '').'>'.$h($label).'</option>';
			}
			echo '</select></td></tr>';
		}
		echo '</tbody></table>';
	}
	echo '<h3>'.$h(_mL('set_group_mail_txt')).'</h3><table class="table table-auto" style="max-width:820px"><tbody><tr><td style="width:300px"><b>'.$h(_mL('sec_email_txt')).'</b><br><span class="help-block" style="display:inline">'.$h(_mL('sec_email_hint_txt')).'</span></td>'
		.'<td><input type="text" id="mt_sec_email" class="form-control" style="max-width:340px" value="'.$h($g('sec_email') === 'root@localhost' ? '' : $g('sec_email')).'" placeholder="admin@example.com"></td></tr></tbody></table>';
	echo '<a href="#" class="btn btn-default formbutton-success" id="mt_save"'.$dis.'>'.$h(_mL('save_btn_txt')).'</a>';
}

if($tab === 'audit') {
	echo '<p>'.$h(_mL('audit_desc_txt')).'</p>';
	$rows = $app->db->queryAllRecords("SELECT created, username, ip, panel, action, detail FROM ss_panel_audit ORDER BY id DESC LIMIT 200");
	if(!is_array($rows) || empty($rows)) echo '<p class="help-block">'.$h(_mL('audit_empty_txt')).'</p>';
	else {
		echo '<table class="table table-auto"><thead class="dark"><tr><th>'.$h(_mL('col_when_txt')).'</th><th>'.$h(_mL('col_user_txt')).'</th><th>IP</th><th>'.$h(_mL('col_panel_txt')).'</th><th>'.$h(_mL('col_action_txt')).'</th><th>'.$h(_mL('col_detail_txt')).'</th></tr></thead><tbody>';
		$acol = function($a) {
			if(preg_match('/^(del|remove|unban|disable|bulk_disable|rollback|restore)/', $a)) return 'warn';
			if(preg_match('/^(add|enable|bulk_enable|save|config|seed|jail|lists)/', $a)) return 'ok';
			return 'info';
		};
		echo '<style>.ss-act{white-space:nowrap;font-weight:bold}.ss-act-ok{color:#1f7a3d}.ss-act-warn{color:#a0560a}.ss-act-info{color:#0b63a5}'
			.'html[data-nz-theme=dark] .ss-act-ok,html.ss-dark .ss-act-ok{color:#7fd49a}html[data-nz-theme=dark] .ss-act-warn,html.ss-dark .ss-act-warn{color:#ffb35c}html[data-nz-theme=dark] .ss-act-info,html.ss-dark .ss-act-info{color:#7cc4ff}</style>';
		foreach($rows as $r) echo '<tr><td style="white-space:nowrap">'.$h($r['created']).'</td><td>'.$h($r['username']).'</td><td>'.$h($r['ip']).'</td><td>'.$h($au('p_'.$r['panel'], $r['panel'])).'</td><td><span class="ss-act ss-act-'.$acol($r['action']).'">'.$h($au('a_'.$r['action'], $r['action'])).'</span></td><td style="word-break:break-word">'.$h($r['detail']).'</td></tr>';
		echo '</tbody></table>';
	}
}
?>
<script type="text/javascript">
jQuery(function($){
	function nav(u){ if(typeof loadContent==='function')loadContent(u); else if(typeof ISPConfig!=='undefined'&&ISPConfig.loadContent)ISPConfig.loadContent(u); }
	var self = <?php echo json_encode($page.'?tab='.$tab); ?>;
	var txtUpdate = <?php echo json_encode(_mL('update_confirm_txt'), JSON_UNESCAPED_UNICODE); ?>;
	var txtCore = <?php echo json_encode($mLw('update_core_confirm_txt'), JSON_UNESCAPED_UNICODE); ?>;
	var core = <?php echo json_encode($ITEMS_CORE); ?>;
	var txtRollback = <?php echo json_encode(_mL('rollback_confirm_txt'), JSON_UNESCAPED_UNICODE); ?>;
	$(document).off('click.mtnav').on('click.mtnav','.ss-mt-nav',function(e){e.preventDefault(); nav($(this).data('u'));});
	$(document).off('click.mtact').on('click.mtact','.ss-mt-act',function(e){e.preventDefault(); var $b=$(this); ssAct(self,{do:$b.data('do'),user:$b.data('user')||''},$b.data('confirm')||'');});
	$(document).off('click.mttg').on('click.mttg','.ss-mt-toggle',function(e){e.preventDefault(); $('#ss_mt_f'+parseInt($(this).data('i'),10)).toggle();});
	$('#mt_run').off('click.mt').on('click.mt',function(e){e.preventDefault();
		var it=[], hasCore=false;
		$('.ss-mt-item:checked').each(function(){ it.push(this.value); if($.inArray(this.value,core)>=0)hasCore=true; });
		if(!it.length)return;
		ssAct(self,{do:'update',items:it.join(' ')},(hasCore?txtCore:txtUpdate)+'\n\n'+it.join(', '));
	});
	$(document).off('click.mtrb').on('click.mtrb','.ss-mt-rollback',function(e){e.preventDefault();
		ssAct(self,{do:'rollback',target:$(this).data('t')},txtRollback);
	});
	$('#mt_save').off('click.mt').on('click.mt',function(e){e.preventDefault();
		var p={do:'save'};
		$('.ss-mt-set').each(function(){ p['s_'+$(this).data('k')]=$(this).val(); });
		p.sec_email = $.trim($('#mt_sec_email').val());
		ssAct(self,p);
	});
	<?php if($busy) { ?>setTimeout(function(){ if($('#pageContent .ss-mt-nav').length||$('.ss-mt-nav').length) nav(self); }, 6000);<?php } ?>
});
</script>
