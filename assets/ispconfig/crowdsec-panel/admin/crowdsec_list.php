<?php
/*
  LuckyStack: страница «CrowdSec» (только админ) — активные решения (баны) + снятие.
  Аналог лог-вьюшек ISPConfig Monitor, но структурировано: кэш crowdsec_decision
  (наполняет root-cron ss-crowdsec-sync.php) + очередь crowdsec_action (снять бан).
  Локализована: en (база) + язык пользователя (поверх).
*/

require_once '../../lib/config.inc.php';
require_once '../../lib/app.inc.php';
require_once '../../lib/ss_panel.inc.php';

$app->auth->check_module_permissions('admin');
if(!$app->auth->is_admin()) die('Allowed for administrators only.');
$app->uses('functions');

$wb = array();
$_ld = __DIR__.'/lib/lang/';
@include $_ld.'en_crowdsec.lng';
$_ul = isset($_SESSION['s']['language']) ? preg_replace('/[^a-z]/', '', $_SESSION['s']['language']) : 'en';
if($_ul && $_ul !== 'en' && file_exists($_ld.$_ul.'_crowdsec.lng')) @include $_ld.$_ul.'_crowdsec.lng';
function _csL($k) { global $wb; return isset($wb[$k]) ? $wb[$k] : $k; }

$h = function($s){ global $app; return $app->functions->htmlentities((string)$s); };

// ---- действие: снять бан по IP → очередь (только POST + CSRF-токен) ----
$msg = '';
$do = ''; $ip = '';
if(ss_is_action()) { $do = ss_post('do'); $ip = ss_post('ip'); }
if($do === 'remove') {
	if(filter_var($ip, FILTER_VALIDATE_IP)) {
		$app->db->query("INSERT INTO crowdsec_action (action, value, status, created) VALUES ('delete_ip', ?, 'pending', NOW())", $ip);
		ss_audit('crowdsec', 'remove', $ip);
		$msg = '<div class="alert alert-success">'.$h(_csL('queued_txt')).' <code>'.$h($ip).'</code>. '.$h(_csL('queued_hint_txt')).'</div>';
	} else {
		$msg = '<div class="alert alert-danger">'.$h(_csL('bad_ip_txt')).'</div>';
	}
}

// ---- действие: правило «только наблюдать» / снова банить → очередь ----
if($do === 'sim_on' || $do === 'sim_off') {
	$rule = ss_post('rule');
	$have = $app->db->queryOneRecord("SELECT name FROM crowdsec_scenario WHERE name = ?", $rule);
	if(is_array($have) && !empty($have)) {
		$dup = $app->db->queryOneRecord("SELECT id FROM crowdsec_action WHERE status = 'pending' AND action = ? AND value = ?", $do, $rule);
		if(empty($dup)) $app->db->query("INSERT INTO crowdsec_action (action, value, status, created) VALUES (?, ?, 'pending', NOW())", $do, $rule);
		ss_audit('crowdsec', $do, $rule);
		$msg = '<div class="alert alert-success">'.$h(_csL($do.'_queued_txt')).' <code>'.$h($rule).'</code>. '.$h(_csL('queued_hint_txt')).'</div>';
	} else {
		$msg = '<div class="alert alert-danger">'.$h(_csL('bad_rule_txt')).'</div>';
	}
}

$rows = $app->db->queryAllRecords("SELECT value, scope, scenario, origin, type, country, as_name, duration, updated FROM crowdsec_decision ORDER BY origin, value");
if(!is_array($rows)) $rows = array();

// есть незавершённые снятия? (для авто-обновления, пока cron их применит ≤1 мин)
$pj = $app->db->queryOneRecord("SELECT id FROM crowdsec_action WHERE status IN ('pending','running') LIMIT 1");
$pending = (is_array($pj) && !empty($pj));

// сводка по origin
$by = array(); $upd = '';
foreach($rows as $r) { $o = $r['origin'] ?: '?'; $by[$o] = (isset($by[$o]) ? $by[$o] : 0) + 1; $upd = $r['updated']; }

echo '<div class="page-header"><h1>'.$h(_csL('list_head_txt')).'</h1></div>';
echo '<p>'.$h(_csL('list_desc_txt')).'</p>';
echo $msg;
echo ss_action_form('crowdsec');

// --- сводка всех заблокированных IP по источнику (вкл. community blocklist CAPI) ---
$origins = $app->db->queryAllRecords("SELECT origin, cnt FROM crowdsec_origin ORDER BY cnt DESC");
if(is_array($origins) && !empty($origins)) {
	$total = 0; $parts = array();
	foreach($origins as $o) {
		$total += (int)$o['cnt'];
		$lbl = (strcasecmp($o['origin'], 'CAPI') === 0) ? _csL('capi_txt') : (($o['origin'] === 'crowdsec') ? _csL('local_txt') : $o['origin']);
		$parts[] = $h($lbl).': <b>'.(int)$o['cnt'].'</b>';
	}
	echo '<div class="alert alert-info"><b>'.$h(_csL('blocked_total_txt')).': '.$total.'</b> &nbsp; ('.implode(' · ', $parts).')'
		.'<br><span class="help-block" style="display:inline">'.$h(_csL('capi_hint_txt')).'</span></div>';
}

if(empty($rows)) {
	echo '<div class="alert alert-info">'.$h(_csL('no_data_txt')).'</div>';
} else {

$sum = array();
foreach($by as $o => $n) $sum[] = $h($o).': '.(int)$n;
echo '<p class="help-block">'.$h(_csL('total_txt')).': <b>'.count($rows).'</b> ('.implode(' · ', $sum).') · '.$h(_csL('updated_txt')).': '.$h($upd).' · '.$h(_csL('apply_hint_txt')).'</p>';

echo '<table class="table table-auto"><thead class="dark"><tr>'
	.'<th>IP</th><th>'.$h(_csL('country_txt')).'</th><th>'.$h(_csL('as_txt')).'</th>'
	.'<th>'.$h(_csL('scenario_txt')).'</th><th>'.$h(_csL('origin_txt')).'</th>'
	.'<th>'.$h(_csL('expires_txt')).'</th><th style="width:110px;">'.$h(_csL('action_txt')).'</th></tr></thead><tbody>';
foreach($rows as $r) {
	$isip = (strcasecmp($r['scope'], 'Ip') === 0) && filter_var($r['value'], FILTER_VALIDATE_IP);
	echo '<tr>'
		.'<td><code>'.$h($r['value']).'</code>'.(strcasecmp($r['scope'],'Ip')!==0 ? ' <span class="help-block" style="display:inline">('.$h($r['scope']).')</span>' : '').'</td>'
		.'<td>'.$h($r['country']).'</td>'
		.'<td><span class="help-block" style="display:inline">'.$h($r['as_name']).'</span></td>'
		.'<td>'.$h($r['scenario']).'</td>'
		.'<td>'.$h($r['origin']).'</td>'
		.'<td>'.$h($r['duration']).'</td>'
		.'<td>'.($isip ? '<a class="btn btn-default btn-xs ss-cs-remove" href="#" data-ip="'.$h($r['value']).'">'.$h(_csL('remove_txt')).'</a>' : '').'</td>'
		.'</tr>';
}
echo '</tbody></table>';
}
if($pending) echo '<p class="text-warning">⏳ <b>'.$h(_csL('applying_txt')).'</b></p>';

// --- правила: кто сработал за 7 дней и режим «только наблюдать» ---
$rules = $app->db->queryAllRecords("SELECT name, description, simulated, banned, watched, last_ips FROM crowdsec_scenario ORDER BY (simulated = 'y') DESC, (banned + watched) DESC, name");
if(is_array($rules) && !empty($rules)) {
	$wait = array();
	$q = $app->db->queryAllRecords("SELECT value FROM crowdsec_action WHERE status = 'pending' AND action IN ('sim_on','sim_off')");
	foreach((array)$q as $r) $wait[$r['value']] = true;
	// последнее изменение режима не удалось: показать причину
	$bad = $app->db->queryOneRecord("SELECT value, status, result FROM crowdsec_action WHERE action IN ('sim_on','sim_off') AND status <> 'pending' ORDER BY id DESC LIMIT 1");
	$nsim = 0; $nrest = 0;
	foreach($rules as $r) { if($r['simulated'] === 'y') $nsim++; elseif(!$r['banned'] && !$r['watched']) $nrest++; }
	echo '<h3>'.$h(_csL('rules_head_txt')).'</h3><p>'.$h(_csL('rules_desc_txt')).'</p>';
	if(is_array($bad) && !empty($bad) && $bad['status'] === 'error') echo '<div class="alert alert-danger">'.$h(_csL('rule_err_txt')).' <code>'.$h($bad['value']).'</code>: '.$h($bad['result']).'</div>';
	if($nsim) echo '<div class="alert alert-warning">'.$h(sprintf(_csL('rules_sim_txt'), $nsim)).'</div>';
	echo '<table class="table table-auto"><thead class="dark"><tr><th>'.$h(_csL('rule_txt')).'</th><th>'.$h(_csL('rule_banned_txt')).'</th><th>'.$h(_csL('rule_watched_txt')).'</th><th>'.$h(_csL('rule_mode_txt')).'</th><th style="width:170px;">'.$h(_csL('action_txt')).'</th></tr></thead><tbody>';
	foreach($rules as $r) {
		$sim = ($r['simulated'] === 'y');
		$rest = (!$sim && !$r['banned'] && !$r['watched']);
		if(isset($wait[$r['name']])) $btn = '⏳';
		else $btn = '<a class="btn btn-default btn-xs ss-cs-rule" href="#" data-do="'.($sim ? 'sim_off' : 'sim_on').'" data-rule="'.$h($r['name']).'" data-confirm="'.$h(sprintf(_csL($sim ? 'sim_off_confirm_txt' : 'sim_on_confirm_txt'), $r['name'])).'">'.$h(_csL($sim ? 'sim_off_txt' : 'sim_on_txt')).'</a>';
		echo '<tr'.($rest ? ' class="ss-cs-rest" style="display:none"' : '').'>'
			.'<td>'.$h($r['name']).($r['description'] !== '' ? '<br><span class="help-block" style="display:inline">'.$h($r['description']).'</span>' : '').'</td>'
			.'<td>'.(int)$r['banned'].'</td>'
			.'<td>'.(int)$r['watched'].($r['last_ips'] !== '' && $r['last_ips'] !== null ? '<br><span class="help-block" style="display:inline">'.$h($r['last_ips']).'</span>' : '').'</td>'
			.'<td>'.($sim ? '<span class="label label-warning">'.$h(_csL('mode_watch_txt')).'</span>' : $h(_csL('mode_ban_txt'))).'</td>'
			.'<td>'.$btn.'</td></tr>';
	}
	echo '</tbody></table>';
	if($nrest) echo '<p><a href="#" class="btn btn-default btn-sm" id="ss_cs_all">'.$h(sprintf(_csL('rules_all_txt'), $nrest)).'</a></p>';
}
?>
<script type="text/javascript">
jQuery(function($){
	// анти-дубль: блокируем кнопку «снять» сразу на клике (loadContent уже ушёл)
	$(document).off('click.cslock').on('click.cslock','.ss-cs-remove',function(e){
		e.preventDefault();
		var $b=$(this); $b.css({opacity:.5,'pointer-events':'none'});
		ssAct('admin/crowdsec_list.php', {do: 'remove', ip: $b.data('ip')});
	});
	$(document).off('click.csrule').on('click.csrule','.ss-cs-rule',function(e){
		e.preventDefault();
		var $b=$(this);
		ssAct('admin/crowdsec_list.php', {do: $b.data('do'), rule: $b.data('rule')}, $b.data('confirm'));
	});
	$('#ss_cs_all').on('click',function(e){ e.preventDefault(); $('.ss-cs-rest').show(); $(this).parent().remove(); });
	// пока действие в очереди — сами обновляем список (строка исчезнет, когда cron применит ≤1 мин)
	<?php if($pending): ?>
	setTimeout(function(){ if(typeof loadContent==='function')loadContent('admin/crowdsec_list.php'); else if(typeof ISPConfig!=='undefined'&&ISPConfig.loadContent)ISPConfig.loadContent('admin/crowdsec_list.php'); }, 5000);
	<?php endif; ?>
});
</script>
<?php
