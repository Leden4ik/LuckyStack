<?php
/*
  LuckyStack: страница «Антисканер» (только админ).

  Новые входящие соединения из сетей сканеров (в том числе СКИПА, сканера РКН) только
  считаются (наблюдение) или отбрасываются (блок). Списки публичные, обновляются раз в сутки.
  Интерфейс не root: действия идут в очередь ss_antiscan_job, root-cron ss-antiscan-sync.php
  выполняет их через luckyctl antiscan и кладёт состояние в ss_antiscan_state. Действия только
  POST с CSRF-токеном, всё пишется в журнал. Локализована: en (база) + язык пользователя.
*/

require_once '../../lib/config.inc.php';
require_once '../../lib/app.inc.php';
require_once '../../lib/ss_panel.inc.php';

$app->auth->check_module_permissions('admin');
if(!$app->auth->is_admin()) die('Allowed for administrators only.');
$app->uses('functions');

$wb = array();
$_ld = __DIR__.'/lib/lang/';
@include $_ld.'en_antiscan.lng';
$_ul = isset($_SESSION['s']['language']) ? preg_replace('/[^a-z]/', '', $_SESSION['s']['language']) : 'en';
if($_ul && $_ul !== 'en' && file_exists($_ld.$_ul.'_antiscan.lng')) @include $_ld.$_ul.'_antiscan.lng';
function _aL($k) { global $wb; return isset($wb[$k]) ? $wb[$k] : $k; }
$h = function($s){ global $app; return $app->functions->htmlentities((string)$s); };

// те же правила, что у luckyctl antiscan allow: IPv4 не шире /16, IPv6 не шире /32
function _as_valid($t) {
	if(strpos($t, '/') === false) return (bool)filter_var($t, FILTER_VALIDATE_IP);
	$p = explode('/', $t, 2);
	if(!ctype_digit($p[1])) return false;
	$m = (int)$p[1];
	if(filter_var($p[0], FILTER_VALIDATE_IP, FILTER_FLAG_IPV4)) return ($m >= 16 && $m <= 32);
	if(filter_var($p[0], FILTER_VALIDATE_IP, FILTER_FLAG_IPV6)) return ($m >= 32 && $m <= 128);
	return false;
}

$user = isset($_SESSION['s']['user']['username']) ? (string)$_SESSION['s']['user']['username'] : '';
$my_ip = isset($_SERVER['REMOTE_ADDR']) ? (string)$_SERVER['REMOTE_ADDR'] : '';
$all_lists = array('scan', 'skipa', 'gov');

function _as_queue($action, $arg = '') {
	global $app, $user;
	// одинаковое действие, ещё не выполненное, второй раз не ставим
	$dup = $app->db->queryOneRecord("SELECT id FROM ss_antiscan_job WHERE status = 'pending' AND action = ? AND arg = ?", $action, $arg);
	if(is_array($dup) && !empty($dup)) return;
	$app->db->query("INSERT INTO ss_antiscan_job (action, arg, status, created, created_by) VALUES (?, ?, 'pending', NOW(), ?)", $action, $arg, $user);
}

// ---- действия (только POST + CSRF-токен) ----
$msg = '';
if(ss_is_action()) {
	$do = ss_post('do');
	if(in_array($do, array('watch', 'block', 'off', 'update'), true)) {
		_as_queue($do);
		ss_audit('antiscan', $do);
		$msg = '<div class="alert alert-info">'.$h(_aL('queued_txt')).'</div>';
	} elseif($do === 'lists') {
		$ids = array_values(array_intersect(preg_split('/[\s,]+/', ss_post('lists'), -1, PREG_SPLIT_NO_EMPTY), $all_lists));
		if(empty($ids)) {
			$msg = '<div class="alert alert-danger">'.$h(_aL('lists_empty_txt')).'</div>';
		} else {
			_as_queue('lists', implode(' ', $ids));
			ss_audit('antiscan', 'lists', implode(' ', $ids));
			$msg = '<div class="alert alert-info">'.$h(_aL('queued_txt')).'</div>';
		}
	} elseif($do === 'allow_add' || $do === 'allow_del') {
		$t = strtolower(ss_post('target'));
		$c = trim(preg_replace('/[^\p{L}\p{N} ._,:()@-]+/u', ' ', ss_post('comment')));
		$c = function_exists('mb_substr') ? mb_substr($c, 0, 80) : substr($c, 0, 80);
		if(!_as_valid($t)) {
			$msg = '<div class="alert alert-danger">'.$h(_aL('bad_target_txt')).'</div>';
		} else {
			_as_queue($do, $do === 'allow_add' && $c !== '' ? $t.' '.$c : $t);
			ss_audit('antiscan', $do, $t.($c !== '' ? ' ('.$c.')' : ''));
			$msg = '<div class="alert alert-info">'.$h(_aL('queued_txt')).'</div>';
		}
	} elseif($do === 'refresh') {
		$app->db->query("REPLACE INTO ss_antiscan_state (name, value, updated) VALUES ('refresh', '1', NOW())");
		$msg = '<div class="alert alert-info">'.$h(_aL('queued_txt')).'</div>';
	}
}

// ---- данные ----
$st = array();
foreach((array)$app->db->queryAllRecords("SELECT name, value, updated FROM ss_antiscan_state") as $r) $st[$r['name']] = $r;
$js = isset($st['json']) ? json_decode((string)$st['json']['value'], true) : null;
$jobs = $app->db->queryAllRecords("SELECT id, action, arg, status, result, created, created_by, processed FROM ss_antiscan_job ORDER BY id DESC LIMIT 6");
if(!is_array($jobs)) $jobs = array();
$pending = isset($st['refresh']);
foreach($jobs as $j) if($j['status'] === 'pending') { $pending = true; break; }

// ---- вывод ----
echo '<div class="page-header"><h1>'.$h(_aL('head_txt')).'</h1></div>';
echo '<p>'.$h(_aL('desc_txt')).'</p>';
echo $msg;
echo ss_action_form('antiscan');

if(!is_array($js)) {
	echo '<div class="alert alert-warning">'.$h(_aL('no_state_txt')).'</div>';
	if(isset($st['error']) && $st['error']['value'] !== '') echo '<pre style="max-width:900px;white-space:pre-wrap;">'.$h($st['error']['value']).'</pre>';
	$js = array('mode' => 'off', 'lists' => array(), 'allow' => array(), 'top' => array());
}
$mode = isset($js['mode']) ? (string)$js['mode'] : 'off';

// режим
$mlab = array('off' => _aL('mode_off_txt'), 'watch' => _aL('mode_watch_txt'), 'block' => _aL('mode_block_txt'));
$mcls = array('off' => 'default', 'watch' => 'info', 'block' => 'success');
echo '<h3 class="ss-legend">'.$h(_aL('mode_head_txt')).': <span class="label label-'.$mcls[isset($mcls[$mode]) ? $mode : 'off'].'">'.$h(isset($mlab[$mode]) ? $mlab[$mode] : $mode).'</span></h3>';
echo '<p class="help-block">'.$h(_aL('mode_'.(isset($mlab[$mode]) ? $mode : 'off').'_desc_txt')).'</p>';
echo '<div style="margin:8px 0 12px;">';
foreach(array('watch', 'block', 'off') as $m) {
	if($m === $mode) continue;
	$cfm = $m === 'block' ? _aL('confirm_block_txt') : ($m === 'off' ? _aL('confirm_off_txt') : '');
	echo '<a href="#" class="btn btn-default'.($m === 'block' ? ' formbutton-success' : '').' ss-as-do" data-do="'.$m.'" data-confirm="'.$h($cfm).'">'.$h(_aL('set_'.$m.'_txt')).'</a> ';
}
echo '</div>';

if($mode !== 'off') {
	$s = array();
	$s[] = _aL('set_size_txt').': IPv4 '.(int)@$js['set4'].', IPv6 '.(int)@$js['set6'];
	$s[] = _aL('matches_txt').': '.(int)@$js['packets'];
	echo '<p>'.$h(implode(' · ', $s)).'</p>';
	if(empty($js['rule'])) echo '<div class="alert alert-danger">'.$h(_aL('no_rule_txt')).'</div>';
	if(isset($js['ufw']) && !$js['ufw']) echo '<div class="alert alert-warning">'.$h(_aL('ufw_off_txt')).'</div>';
}

// списки
echo '<h3 class="ss-legend" style="margin-top:16px;">'.$h(_aL('lists_head_txt')).'</h3>';
echo '<table class="table table-auto" style="max-width:900px;"><thead class="dark"><tr><th style="width:40px;"></th><th>'.$h(_aL('col_list_txt')).'</th><th>'.$h(_aL('col_entries_txt')).'</th><th>'.$h(_aL('col_updated_txt')).'</th></tr></thead><tbody>';
foreach((array)$js['lists'] as $l) {
	$id = (string)$l['id'];
	if(!in_array($id, $all_lists, true)) continue;
	echo '<tr><td><input type="checkbox" class="ss-as-list" value="'.$h($id).'"'.(!empty($l['enabled']) ? ' checked' : '').'></td>'
		.'<td><b>'.$h(_aL('list_'.$id.'_txt')).'</b><div class="help-block" style="margin:0;white-space:normal">'.$h(_aL('list_'.$id.'_desc_txt')).'</div></td>'
		.'<td>'.(int)$l['entries'].'</td><td>'.$h($l['updated']).'</td></tr>';
}
echo '</tbody></table>';
echo '<a href="#" class="btn btn-default" id="as_lists_save">'.$h(_aL('lists_save_txt')).'</a> ';
echo '<a href="#" class="btn btn-default ss-as-do" data-do="update" data-confirm="">'.$h(_aL('update_now_txt')).'</a>';
if(!empty($js['updated'])) echo ' <span class="help-block" style="display:inline">'.$h(_aL('updated_txt')).': '.$h($js['updated']).'</span>';
if(!empty($js['error'])) echo '<div class="alert alert-warning" style="margin-top:8px;max-width:900px;">'.$h(_aL('update_err_txt')).': '.$h($js['error']).'</div>';

// кто попадался
echo '<h3 class="ss-legend" style="margin-top:16px;">'.$h(_aL('top_head_txt')).'</h3>';
echo '<p class="help-block">'.$h(_aL('top_desc_txt')).'</p>';
if(empty($js['top'])) {
	echo '<div class="alert alert-info">'.$h(_aL('top_empty_txt')).'</div>';
} else {
	echo '<table class="table table-auto" style="max-width:900px;"><thead class="dark"><tr><th>IP</th><th>'.$h(_aL('col_count_txt')).'</th><th>'.$h(_aL('col_ports_txt')).'</th><th>'.$h(_aL('col_lists_txt')).'</th><th style="width:140px;"></th></tr></thead><tbody>';
	foreach((array)$js['top'] as $t) {
		$ln = array(); foreach(explode(',', (string)$t['lists']) as $x) if($x !== '') $ln[] = _aL('list_'.$x.'_txt');
		echo '<tr><td><code>'.$h($t['ip']).'</code>'.($t['ip'] === $my_ip ? ' <span class="label label-info">'.$h(_aL('you_txt')).'</span>' : '').'</td>'
			.'<td>'.(int)$t['count'].'</td><td>'.$h($t['ports']).'</td><td>'.$h(implode(', ', $ln)).'</td>'
			.'<td><a href="#" class="btn btn-default btn-xs ss-as-allow" data-ip="'.$h($t['ip']).'">'.$h(_aL('to_allow_txt')).'</a></td></tr>';
	}
	echo '</tbody></table>';
}

// исключения
echo '<h3 class="ss-legend" style="margin-top:16px;">'.$h(_aL('allow_head_txt')).'</h3>';
echo '<p class="help-block">'.$h(sprintf(_aL('allow_desc_txt'), (int)@$js['allow_auto'])).'</p>';
echo '<div class="form-group" style="max-width:900px;margin:8px 0;">';
echo '<input type="text" id="as_target" class="form-control" placeholder="'.$h(_aL('target_ph_txt')).'" style="display:inline-block;width:280px;"> ';
echo '<input type="text" id="as_comment" class="form-control" placeholder="'.$h(_aL('comment_ph_txt')).'" style="display:inline-block;width:260px;"> ';
echo '<a href="#" class="btn btn-default formbutton-success" id="as_add">'.$h(_aL('add_txt')).'</a>';
echo '</div>';
if(!empty($js['allow'])) {
	echo '<table class="table table-auto" style="max-width:900px;"><thead class="dark"><tr><th>'.$h(_aL('col_target_txt')).'</th><th>'.$h(_aL('col_comment_txt')).'</th><th style="width:100px;"></th></tr></thead><tbody>';
	foreach((array)$js['allow'] as $a) {
		echo '<tr><td><code>'.$h($a['target']).'</code></td><td>'.$h($a['comment']).'</td>'
			.'<td><a href="#" class="btn btn-default btn-xs ss-as-del" data-ip="'.$h($a['target']).'" data-confirm="'.$h(_aL('confirm_del_txt')).'">'.$h(_aL('delete_txt')).'</a></td></tr>';
	}
	echo '</tbody></table>';
}

// последние действия
if(!empty($jobs)) {
	echo '<h3 class="ss-legend" style="margin-top:16px;">'.$h(_aL('jobs_head_txt')).'</h3>';
	foreach($jobs as $j) {
		$stt = $j['status'] === 'pending' ? '<span class="text-warning">⏳ '.$h(_aL('pending_txt')).'</span>'
			: ($j['status'] === 'done' ? '<span class="text-success">'.$h(_aL('done_txt')).'</span>' : '<span class="text-danger">'.$h(_aL('error_txt')).'</span>');
		echo '<details style="max-width:900px;margin-bottom:4px;"><summary><code>'.$h($j['action'].($j['arg'] !== '' ? ' '.$j['arg'] : '')).'</code> · '.$stt
			.' <span class="help-block" style="display:inline">'.$h($j['processed'] ?: $j['created']).($j['created_by'] !== '' ? ' · '.$h($j['created_by']) : '').'</span></summary>';
		if((string)$j['result'] !== '') echo '<pre style="white-space:pre-wrap;">'.$h($j['result']).'</pre>';
		echo '</details>';
	}
}
echo '<p class="help-block" style="margin-top:12px;">'.$h(_aL('cli_txt')).' <code>luckyctl antiscan</code>'
	.(isset($st['json']) ? ' · '.$h(_aL('state_at_txt')).': '.$h($st['json']['updated']) : '')
	.' <a href="#" class="ss-as-do" data-do="refresh" data-confirm="">'.$h(_aL('refresh_txt')).'</a></p>';
?>
<script type="text/javascript">
jQuery(function($){
	var page = 'admin/antiscan.php';
	function lock($b){ $b.css({opacity:.5,'pointer-events':'none'}); }
	$(document).off('click.asdo').on('click.asdo', '.ss-as-do', function(e){
		e.preventDefault();
		if(ssAct(page, {do: $(this).data('do')}, $(this).data('confirm') || null)) lock($(this));
	});
	$('#as_lists_save').off('click.as').on('click.as', function(e){
		e.preventDefault();
		var ids = $('.ss-as-list:checked').map(function(){ return this.value; }).get();
		lock($(this)); ssAct(page, {do: 'lists', lists: ids.join(' ')});
	});
	$('#as_add').off('click.as').on('click.as', function(e){
		e.preventDefault();
		var t = $.trim($('#as_target').val()); if(!t) return;
		lock($(this)); ssAct(page, {do: 'allow_add', target: t, comment: $('#as_comment').val()});
	});
	$(document).off('click.asallow').on('click.asallow', '.ss-as-allow', function(e){
		e.preventDefault(); $('#as_target').val($(this).data('ip')).focus();
	});
	$(document).off('click.asdel').on('click.asdel', '.ss-as-del', function(e){
		e.preventDefault();
		if(ssAct(page, {do: 'allow_del', target: $(this).data('ip')}, $(this).data('confirm'))) lock($(this));
	});
	<?php if($pending): ?>
	setTimeout(function(){ if(typeof loadContent==='function')loadContent(page); else if(typeof ISPConfig!=='undefined'&&ISPConfig.loadContent)ISPConfig.loadContent(page); }, 5000);
	<?php endif; ?>
});
</script>
