<?php
/*
  php apply.php /usr/local/ispconfig/interface
  Дописывает в файлы ru_*.lng ISPConfig недостающие переводы из ru.php отдельным блоком в конце.
  Штатные строки в файле остаются как были, наш блок их перекрывает. При повторном запуске блок
  собирается заново, поэтому перевод, который появится в самом ISPConfig, не затирается.
*/
if(PHP_SAPI !== 'cli') exit(1);
$root = rtrim(isset($argv[1]) ? $argv[1] : '', '/');
if(!is_dir($root.'/lib/lang') || !is_dir($root.'/web')) { fwrite(STDERR, "нет каталога интерфейса ISPConfig\n"); exit(1); }
$dict = include __DIR__.'/ru.php';
const LS_BEGIN = '// LuckyStack: перевод, начало';
const LS_END = '// LuckyStack: перевод, конец';

// страницы LuckyStack переведены сами, правки штатного перевода к ним не относятся
const LS_OWN = '/^(antiscan|backup_restore|crowdsec|fail2ban|firewall_restrict(_list)?|nodecomposer|notify|ss_maint|trusted_ips|ufw_block_list|web_vhost_freeze)$/';

function ls_read($file) { $wb = array(); ob_start(); include $file; ob_end_clean(); return is_array($wb) ? $wb : array(); }

$fix = array();
foreach($dict['fix'] as $f) $fix[$f[0]][isset($f[2]) ? $f[2] : ''] = $f[1];

$files = glob($root.'/lib/lang/en*.lng');
foreach(glob($root.'/web/*/lib/lang/en*.lng') as $f) $files[] = $f;
$n_files = 0; $n_keys = 0; $left = 0;
foreach($files as $enf) {
	if(!preg_match('~^en([_.].*)$~', basename($enf), $m)) continue;
	$ruf = dirname($enf).'/ru'.$m[1];
	if(!is_file($ruf)) continue;
	$orig = file_get_contents($ruf);
	$src = preg_replace('~'.preg_quote(LS_BEGIN, '~').'.*?'.preg_quote(LS_END, '~').'\n~s', '', $orig);
	$name = trim(str_replace('.lng', '', $m[1]), '_.');
	$own = isset($dict['files'][$name]) ? $dict['files'][$name] : array();
	$en = ls_read($enf);
	// значения штатного файла без нашего блока
	$tmp = tempnam(sys_get_temp_dir(), 'lsru');
	file_put_contents($tmp, $src);
	$ru = ls_read($tmp);
	unlink($tmp);

	$add = array();
	if(!preg_match(LS_OWN, $name)) foreach($en as $k => $e) {
		if(!is_string($e)) continue;
		if(!isset($ru[$k]) || $ru[$k] === $e) {
			$n = str_replace("\r\n", "\n", $e);
			if(isset($own[$n])) $add[$k] = $own[$n];
			elseif(isset($dict['t'][$n])) $add[$k] = $dict['t'][$n];
			elseif(!isset($ru[$k])) { $add[$k] = $e; if(preg_match('/[a-z]{4,}/i', $e)) $left++; }
			continue;
		}
		$v = $ru[$k];
		// в части строк кавычки экранированы лишний раз, и в панели виден обратный слэш
		if(strpos($e, '\\"') === false) $v = str_replace('\\"', '"', $v);
		if(isset($fix[$v][$e])) $v = $fix[$v][$e];
		elseif(isset($fix[$v][''])) $v = $fix[$v][''];
		else $v = strtr($v, $dict['sub']);
		if($v !== $ru[$k]) $add[$k] = $v;
	}
	if($ruf === $root.'/lib/lang/ru.lng') foreach($dict['keys'] as $k => $v) if(!isset($ru[$k]) && !isset($add[$k])) $add[$k] = $v;
	if(empty($add)) $new = $src;
	else {
		$block = LS_BEGIN."\n";
		foreach($add as $k => $v) $block .= '$wb['.var_export((string)$k, true).'] = '.var_export($v, true).";\n";
		$block .= LS_END."\n";
		$pos = strrpos($src, '?>');
		$new = ($pos !== false && trim(substr($src, $pos + 2)) === '') ? rtrim(substr($src, 0, $pos))."\n".$block.substr($src, $pos) : rtrim($src)."\n".$block;
		$n_files++; $n_keys += count($add);
	}
	if($new === $orig) continue;
	$t = $ruf.'.lsnew';
	if(file_put_contents($t, $new) !== strlen($new)) { @unlink($t); fwrite(STDERR, "не записан $ruf\n"); exit(1); }
	// файл должен читаться и давать ровно то, что задумано
	try { $chk = ls_read($t); } catch(Throwable $x) { $chk = null; }
	if($chk != ($add + $ru)) { unlink($t); fwrite(STDERR, "пропущен $ruf\n"); continue; }
	chmod($t, fileperms($ruf) & 0777); @chown($t, fileowner($ruf)); @chgrp($t, filegroup($ruf));
	rename($t, $ruf);
}
echo "$n_keys $n_files $left\n";
