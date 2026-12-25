<?php
/*
  Журнал с цветом: ss_log_html($text) превращает простой текст в строки, где видно время, службу,
  ошибки, предупреждения, адреса. Работает в новой теме ISPConfig и в classic, в светлом и тёмном виде.
  Текст экранируется здесь, передавать его нужно как есть. Полная исходная строка лежит в title.
*/

function ss_log_style() {
	return '<style>
.sl{--sl-t:#6b7780;--sl-line:rgba(110,125,135,.16);--sl-err:#b3261e;--sl-errb:rgba(214,69,58,.10);--sl-warn:#8a5a00;--sl-warnb:rgba(226,160,30,.13);--sl-ok:#1f7a3d;--sl-ip:#0b63a5;--sl-mail:#7a3fa0;--sl-p0:#0b63a5;--sl-p1:#7a3fa0;--sl-p2:#0b7070;--sl-p3:#a0460f;--sl-p4:#4a6a10;--sl-p5:#a03064;font:12px/1.55 Menlo,Consolas,"DejaVu Sans Mono",monospace;white-space:normal}
html[data-nz-theme=dark] .sl,html.ss-dark .sl{--sl-t:#8b99a1;--sl-line:rgba(160,175,185,.12);--sl-err:#ff8a80;--sl-errb:rgba(255,99,88,.13);--sl-warn:#f2c46b;--sl-warnb:rgba(240,180,60,.10);--sl-ok:#7fd49a;--sl-ip:#7cc4ff;--sl-mail:#d3a6f2;--sl-p0:#7cc4ff;--sl-p1:#d3a6f2;--sl-p2:#6fd6d0;--sl-p3:#ffb087;--sl-p4:#b9d67a;--sl-p5:#ff9fc4}
.sl .sl-l{display:flex;gap:10px;padding:3px 8px;border-left:3px solid transparent;border-top:1px solid var(--sl-line);background:none;color:inherit}
.sl .sl-t{flex:none;color:var(--sl-t)}.sl .sl-m{min-width:0;overflow-wrap:anywhere;white-space:pre-wrap}
.sl .sl-day{padding:9px 8px 3px;font-weight:bold;color:var(--sl-t)}
.sl .sl-err{border-left-color:var(--sl-err);background:var(--sl-errb)}.sl .sl-warn{border-left-color:var(--sl-warn);background:var(--sl-warnb)}
.sl .sl-dim .sl-m{color:var(--sl-t)}
.sl b{font-weight:bold}.sl .e{color:var(--sl-err);font-weight:bold}.sl .w{color:var(--sl-warn);font-weight:bold}.sl .o{color:var(--sl-ok)}.sl .i{color:var(--sl-ip)}.sl .a{color:var(--sl-mail)}
.sl .p0{color:var(--sl-p0)}.sl .p1{color:var(--sl-p1)}.sl .p2{color:var(--sl-p2)}.sl .p3{color:var(--sl-p3)}.sl .p4{color:var(--sl-p4)}.sl .p5{color:var(--sl-p5)}
.sl .sl-h{padding:4px 8px 8px}.sl .sl-h label{display:inline;margin:0 0 0 4px;font:inherit;cursor:pointer}.sl .sl-h input{margin:0;vertical-align:middle;position:static;opacity:1}
.sl .sl-h:has(input:checked) ~ .sl-l:not(.sl-err):not(.sl-warn){display:none}
</style>';
}

// Время в начале строки: ISO (rsyslog), acme.sh «[Fri Dec 25 15:37:02 MSK 2026]», date «Fri Dec 25 03:50:02 PM MSK 2026»,
// syslog «Dec 25 15:55:01», «2026-12-25 15:55:01», «25.12.2026-15:55».
// Возвращает array(день, время, остаток строки) или null.
function ss_log_time($s) {
	static $mon = array('Jan'=>1,'Feb'=>2,'Mar'=>3,'Apr'=>4,'May'=>5,'Jun'=>6,'Jul'=>7,'Aug'=>8,'Sep'=>9,'Oct'=>10,'Nov'=>11,'Dec'=>12);
	if(preg_match('/^\[?(\d{4})-(\d\d)-(\d\d)[T ](\d\d:\d\d:\d\d)(?:[.,]\d+)?(?:Z|[+-]\d\d:?\d\d)?\]?[ :]*(.*)$/s', $s, $m)) return array($m[3].'.'.$m[2].'.'.$m[1], $m[4], $m[5]);
	if(preg_match('/^\[?(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun) (\w{3}) +(\d+) (\d\d):(\d\d:\d\d)(?: (AM|PM))? (?:[A-Z+-][\w+-]* )?(\d{4})\]?(?: ->)?[ :]*(.*)$/s', $s, $m) && isset($mon[$m[1]])) {
		$h = (int)$m[3];
		if($m[5] === 'PM' && $h < 12) $h += 12;
		if($m[5] === 'AM' && $h === 12) $h = 0;
		return array(sprintf('%02d.%02d.%s', $m[2], $mon[$m[1]], $m[6]), sprintf('%02d:%s', $h, $m[4]), $m[7]);
	}
	if(preg_match('/^(\w{3}) +(\d+) (\d\d:\d\d:\d\d) (.*)$/s', $s, $m) && isset($mon[$m[1]])) return array(sprintf('%02d.%02d', $m[2], $mon[$m[1]]), $m[3], $m[4]);
	if(preg_match('/^(\d\d\.\d\d\.\d{4})-(\d\d:\d\d(?::\d\d)?)[ -]*(.*)$/s', $s, $m)) return array($m[1], $m[2], $m[3]);
	return null;
}

function ss_log_words($s) {
	$s = htmlspecialchars($s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
	$re = '~(?<a>[\w.+=-]+@[\w-]+(?:\.[\w-]+)+)|(?<![\w.])(?<i>\d{1,3}(?:\.\d{1,3}){3}(?:/\d{1,2})?)(?![\w.])'
		.'|\b(?<e>status=bounced|NOQUEUE: reject|(?:permission )?denied|(?<!\b0 )errors?|failed|failure|fatal|panic|critical|unable to|ошибк[аи]|не удалось)\b'
		.'|\b(?<w>status=deferred|warnings?|warn|time[d ]*out|lost connection|refused|Ban|предупреждени[ея])\b'
		.'|\b(?<o>status=sent|successful(?:ly)?|success|accepted|Unban|готово)\b~iu';
	$r = preg_replace_callback($re, function($m) {
		foreach(array('a', 'i', 'e', 'w', 'o') as $c) if(isset($m[$c]) && $m[$c] !== '') return '<span class="'.$c.'">'.$m[0].'</span>';
		return $m[0];
	}, $s);
	return $r === null ? $s : $r;
}

// Важность строки: слова вида «0 errors» и «error=0» ошибкой не считаются.
function ss_log_level($s) {
	// подключился и ушёл, не пытаясь войти: сканеры и проверки связи, для владельца это не ошибка
	if(preg_match('/\b(?:no auth attempts|disconnected before auth|lost connection after (?:CONNECT|UNKNOWN|EHLO|HELO|STARTTLS)|SSL_accept error from)\b/', $s)) return 'dim';
	$x = preg_replace('/\b(?:0|no) (?:errors?|warnings?|failed)\b|\b(?:errors?|warnings?|failed)[=:] ?0\b/i', '', $s);
	if(preg_match('/^\s*[✗✘]|\b(?:status=bounced|NOQUEUE: reject|error|fatal|panic|critical|emerg|failed|failure|permission denied|unable to)\b|ошибка|не удалось/iu', $x)) return 'err';
	if(preg_match('/^\s*[⚠!]|\b(?:warning|warn|status=deferred|time[d ]*out|lost connection|refused)\b|предупреждение/iu', $x)) return 'warn';
	// ежеминутный фон: cron панели и пустые проходы сервера
	if(preg_match('/^CRON\[\d+\]:|finished server\.php\.|There is already an instance/', $x)) return 'dim';
	return '';
}

function ss_log_html($text) {
	static $n = 0;
	$ru = !isset($_SESSION['s']['language']) || $_SESSION['s']['language'] === 'ru';
	// цвета терминала в журналах заданий не нужны
	$text = preg_replace('/\x1b\[[0-9;?]*[A-Za-z]/', '', str_replace("\r", '', (string)$text));
	$out = ''; $day = ''; $cnt = array('err' => 0, 'warn' => 0);
	foreach(explode("\n", $text) as $raw) {
		if(trim($raw) === '') continue;
		$tm = ''; $msg = $raw;
		$t = ss_log_time($raw);
		if($t !== null) {
			if($t[0] !== $day) { $day = $t[0]; $out .= '<div class="sl-day">'.$day.'</div>'; }
			$tm = $t[1]; $msg = $t[2];
		}
		$body = $msg; $tag = '';
		// «host служба[pid]: текст» из syslog: имя сервера одинаково во всех строках, оно остаётся в title
		if($t !== null && preg_match('~^(?:[\w.-]+ )?([A-Za-z][\w./-]*(?:\[\d+\])?|\([\w.-]+\)):\s(.*)$~s', $msg, $m)) {
			$body = $m[2];
			$name = preg_replace('/\[\d+\]$/', '', $m[1]);
			$base = preg_replace('~/.*~', '', $name);
			$tag = '<b class="p'.(crc32($base) % 6).'">'.htmlspecialchars($name, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8').'</b> ';
			$lvl = ss_log_level($m[1].': '.$body);
		} else $lvl = ss_log_level($msg);
		if(isset($cnt[$lvl])) $cnt[$lvl]++;
		$out .= '<div class="sl-l'.($lvl !== '' ? ' sl-'.$lvl : '').'" title="'.htmlspecialchars($raw, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8').'">'
			.($tm !== '' ? '<span class="sl-t">'.$tm.'</span>' : '').'<span class="sl-m">'.$tag.ss_log_words($body).'</span></div>';
	}
	if($out === '') return '';
	$head = '';
	if($cnt['err'] || $cnt['warn']) {
		$id = 'sl_only'.(++$n);
		$head = '<div class="sl-h"><span class="e">'.($ru ? 'Ошибок: ' : 'Errors: ').$cnt['err'].'</span> &nbsp; <span class="w">'.($ru ? 'Предупреждений: ' : 'Warnings: ').$cnt['warn'].'</span> &nbsp; '
			.'<input type="checkbox" id="'.$id.'"><label for="'.$id.'">'.($ru ? 'показать только их' : 'show only these').'</label></div>';
	}
	return ss_log_style().'<div class="sl">'.$head.$out.'</div>';
}
