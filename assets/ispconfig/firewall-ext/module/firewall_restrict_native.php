<?php
/*
  LuckyStack: заглушка вместо штатных страниц Firewall ISPConfig (firewall_list.php, firewall_edit.php).

  Портами управляет «Firewall IP-rules», а у сервера включено «Файрволом управляет внешняя программа».
  ISPConfig в этом случае сообщает об этом только при сохранении, поэтому сразу объясняем и ведём на нашу
  страницу. Подключается из штатных файлов после проверки прав, строку в них дописывает установщик.
  Выключили настройку в панели хотя бы у одного сервера: штатные страницы работают как обычно.
*/
if(!isset($app) || !is_object($app)) die('Direct access is not allowed.');

if(!function_exists('ss_native_firewall_notice')) {
	function ss_native_firewall_notice() {
		global $app;
		$app->uses('getconf,functions');
		$servers = $app->db->queryAllRecords("SELECT server_id FROM server WHERE mirror_server_id = 0");
		if(!is_array($servers) || !$servers) return;
		foreach($servers as $s) {
			$c = $app->getconf->get_server_config($s['server_id'], 'server');
			if(!isset($c['firewall_managed_externally']) || $c['firewall_managed_externally'] !== 'y') return;
		}
		$wb = array();
		$dir = __DIR__.'/lib/lang/';
		@include $dir.'en_firewall_restrict_list.lng';
		$lng = isset($_SESSION['s']['language']) ? preg_replace('/[^a-z]/', '', $_SESSION['s']['language']) : 'en';
		if($lng !== 'en' && is_file($dir.$lng.'_firewall_restrict_list.lng')) @include $dir.$lng.'_firewall_restrict_list.lng';
		$t = function($k) use ($wb, $app) { return $app->functions->htmlentities(isset($wb[$k]) ? $wb[$k] : $k); };
		echo '<div class="page-header"><h1>Firewall</h1></div>'
			.'<div class="alert alert-info">'.$t('native_off_txt').'</div>'
			.'<p><button class="btn btn-default formbutton-success" type="button" data-load-content="admin/firewall_restrict_list.php">'.$t('native_open_txt').'</button></p>'
			.'<p>'.$t('native_how_txt').'</p>';
		exit;
	}
}
ss_native_firewall_notice();
