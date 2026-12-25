// Сборка документации: node site/build.mjs [каталог сайта]. Русские тексты лежат в content/*.md, английские
// в en/content/*.md, меню в nav.json и en/nav.json. Русские страницы попадают в docs/, английские в en/docs/.
// Каталог сайта по умолчанию site/dist. Снимки панелей берутся из img/ каталога сайта: имя-dark.webp и имя-light.webp.
// Ничего ставить не нужно, хватает Node.js 18 и новее.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const outRoot = path.resolve(process.argv[2] || path.join(here, 'dist'));
const read = (f) => fs.readFileSync(path.resolve(here, f), 'utf8').replace(/\r\n/g, '\n');
const version = /^VERSION="([^"]+)"/m.exec(read('../server-setup.sh'))[1];
const imgDir = path.join(outRoot, 'img');
const haveImg = fs.existsSync(imgDir);

const LANGS = [
	{
		code: 'ru', dir: 'docs', nav: 'nav.json', content: 'content', other: 'en', otherName: 'English',
		t: {
			copy: 'Копировать', copied: 'Готово', anchor: 'Ссылка на раздел', sections: 'Разделы', search: 'Поиск',
			theme: 'Светлая или тёмная тема', find: 'Что найти', findLabel: 'Поиск по документации', close: 'Закрыть', version: 'Версия',
			prev: 'Назад', next: 'Дальше', onPage: 'На этой странице', none: 'Ничего не нашлось', home: 'LuckyStack, главная',
		},
	},
	{
		code: 'en', dir: 'en/docs', nav: 'en/nav.json', content: 'en/content', other: 'ru', otherName: 'Русский',
		t: {
			copy: 'Copy', copied: 'Copied', anchor: 'Link to this section', sections: 'Sections', search: 'Search',
			theme: 'Light or dark theme', find: 'What to find', findLabel: 'Search the documentation', close: 'Close', version: 'Version',
			prev: 'Back', next: 'Next', onPage: 'On this page', none: 'Nothing found', home: 'LuckyStack, home page',
		},
	},
];

// размер webp из заголовка, чтобы страница не прыгала при загрузке
function webpSize(f) {
	try {
		const b = fs.readFileSync(f);
		const kind = b.toString('latin1', 12, 16);
		if (kind === 'VP8X') return [1 + b.readUIntLE(24, 3), 1 + b.readUIntLE(27, 3)];
		if (kind === 'VP8 ') return [b.readUInt16LE(26) & 0x3fff, b.readUInt16LE(28) & 0x3fff];
		if (kind === 'VP8L') { const v = b.readUInt32LE(21); return [1 + (v & 0x3fff), 1 + ((v >> 14) & 0x3fff)]; }
	} catch { /* нет файла */ }
	return [0, 0];
}
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const plain = (s) => s.replace(/`|\*\*/g, '').replace(/\[([^\]]+)\]\([^)]+\)/g, '$1');
const errors = [];
const sun = '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>';
const logo = '<svg class="logo" viewBox="0 0 34 34" aria-hidden="true"><circle cx="17" cy="17" r="15" fill="none" stroke="var(--line)" stroke-width="1.5"/><ellipse cx="17" cy="17" rx="15" ry="6" fill="none" stroke="var(--cool)" stroke-width="1.3" transform="rotate(-24 17 17)"/><circle cx="17" cy="17" r="5" fill="var(--acc)"/><circle cx="29.5" cy="11.2" r="2" fill="var(--fg)"/></svg>';
const fonts = 'https://fonts.googleapis.com/css2?family=Manrope:wght@600;700;800&family=Golos+Text:wght@400;500;600&family=JetBrains+Mono:wght@400;600&display=swap';
const names = {};

function build(L) {
	const nav = JSON.parse(read(L.nav));
	const t = L.t;
	const err = (s) => errors.push(`${L.code}: ${s}`);
	const out = path.join(outRoot, L.dir);
	// путь от страницы к корню сайта и к той же странице на другом языке
	const root = '../'.repeat(L.dir.split('/').length);
	const alt = (file) => (L.code === 'ru' ? `../en/docs/${file}` : `../../docs/${file}`);

	function inline(s) {
		const keep = [];
		s = s.replace(/`([^`]+)`/g, (_, c) => `\u0000${keep.push(`<code>${esc(c)}</code>`) - 1}\u0000`);
		s = esc(s)
			.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (_, x, u) => `<a href="${u.replace(/^([a-z0-9-]+)\.md/, '$1.html')}">${x}</a>`)
			.replace(/\*\*([^*]+)\*\*/g, '<b>$1</b>');
		return s.replace(/\u0000(\d+)\u0000/g, (_, i) => keep[i]);
	}

	function markdown(src, page) {
		const lines = src.split('\n');
		const toc = [];
		const sections = [];
		const ids = new Set();
		let html = '';
		let i = 0;
		const text = (s) => { if (!sections.length) sections.push({ id: '', title: '', text: '' }); sections.at(-1).text += plain(s) + ' '; };
		while (i < lines.length) {
			const l = lines[i];
			if (!l.trim()) { i++; continue; }
			let m;
			if ((m = /^```(\w*)/.exec(l))) {
				const code = [];
				for (i++; i < lines.length && !lines[i].startsWith('```'); i++) code.push(lines[i]);
				i++;
				const body = code.join('\n');
				text(body);
				// ```term: вывод программы, без кнопки копирования
				const term = m[1] === 'term';
				html += `<div class="code${term ? ' term' : ''}">${term ? '' : `<button type="button" class="copy">${t.copy}</button>`}<pre><code>${esc(body)}</code></pre></div>\n`;
			} else if ((m = /^(##+) (.+?)(?: \{#([a-z0-9-]+)\})?$/.exec(l))) {
				const level = m[1].length;
				let id = m[3] || plain(m[2]).toLowerCase().replace(/[^a-zа-яё0-9]+/g, '-').replace(/^-|-$/g, '');
				if (m[3] && ids.has(id)) err(`${page}: раздел #${id} повторяется`);
				while (ids.has(id)) id += '-2';
				ids.add(id);
				if (level === 2) toc.push([id, plain(m[2])]);
				sections.push({ id, title: plain(m[2]), text: '' });
				html += `<h${level} id="${id}">${inline(m[2])}<a class="anchor" href="#${id}" aria-label="${t.anchor}">#</a></h${level}>\n`;
				i++;
			} else if ((m = /^!\[([^\]]*)\]\(img\/([\w-]+)\.webp\)$/.exec(l))) {
				// снимок панели: ![подпись](img/имя.webp), на странице тёмный или светлый под тему
				// у английских страниц свои снимки: img/en/
				const sub = L.code === 'en' ? 'en/' : '';
				const [w, h] = webpSize(path.join(imgDir, `${sub}${m[2]}-dark.webp`));
				if (haveImg) for (const v of ['dark', 'light']) if (!fs.existsSync(path.join(imgDir, `${sub}${m[2]}-${v}.webp`))) err(`${page}: нет картинки img/${sub}${m[2]}-${v}.webp`);
				const size = w ? ` width="${w}" height="${h}"` : '';
				text(m[1]);
				html += `<figure class="shot">${['dark', 'light'].map((v) => `<img class="${v}" src="${root}img/${sub}${m[2]}-${v}.webp" alt="${esc(m[1])}"${size} loading="lazy">`).join('')}<figcaption>${esc(m[1])}</figcaption></figure>\n`;
				i++;
			} else if ((m = /^> \[!(note|warn)\]/.exec(l))) {
				const body = [];
				for (i++; i < lines.length && lines[i].startsWith('>'); i++) body.push(lines[i].replace(/^> ?/, ''));
				text(body.join(' '));
				html += `<div class="call ${m[1]}"><p>${inline(body.join(' '))}</p></div>\n`;
			} else if (l.startsWith('|')) {
				const rows = [];
				for (; i < lines.length && lines[i].startsWith('|'); i++) rows.push(lines[i].replace(/^\||\|\s*$/g, '').split('|').map((c) => c.trim()));
				const head = rows.shift();
				if (rows.length && rows[0].every((c) => /^:?-+:?$/.test(c))) rows.shift();
				for (const r of rows) {
					if (r.length !== head.length) err(`${page}: в строке таблицы другое число столбцов: ${r.join(' | ')}`);
					text(r.join(' '));
				}
				const tr = (r, h) => `<tr>${r.map((c, n) => (h || !n ? `<th scope="${h ? 'col' : 'row'}">${inline(c)}</th>` : `<td>${inline(c)}</td>`)).join('')}</tr>`;
				html += `<div class="tbl"><table><thead>${tr(head, true)}</thead><tbody>${rows.map((r) => tr(r, false)).join('')}</tbody></table></div>\n`;
			} else if ((m = /^(\d+\.|-) /.exec(l))) {
				const tag = m[1] === '-' ? 'ul' : 'ol';
				const re = tag === 'ul' ? /^- (.*)$/ : /^\d+\. (.*)$/;
				const items = [];
				let k;
				while (i < lines.length && ((k = re.exec(lines[i])) || /^\s{2,}\S/.test(lines[i]))) {
					if (k) items.push(k[1]); else items[items.length - 1] += ' ' + lines[i].trim();
					i++;
				}
				items.forEach(text);
				html += `<${tag}>${items.map((x) => `<li>${inline(x)}</li>`).join('')}</${tag}>\n`;
			} else {
				const p = [];
				while (i < lines.length && lines[i].trim() && !/^(```|##|> |- |\||\d+\. |!\[)/.test(lines[i])) p.push(lines[i++]);
				if (!p.length) { err(`${page}: непонятная строка: ${l}`); i++; continue; }
				text(p.join(' '));
				html += `<p>${inline(p.join(' '))}</p>\n`;
			}
		}
		return { html, toc, sections, ids };
	}

	const pages = [];
	for (const g of nav.groups) {
		for (const name of g.pages) {
			const src = read(`${L.content}/${name}.md`);
			const m = /^# (.+)\n/.exec(src);
			if (!m) { err(`${name}: первая строка должна быть заголовком «# ...»`); continue; }
			pages.push({ name, group: g.title, title: m[1], ...markdown(src.slice(m[0].length), name) });
		}
	}
	for (const f of fs.readdirSync(path.join(here, L.content))) {
		const name = f.replace(/\.md$/, '');
		if (!pages.some((p) => p.name === name)) err(`${f}: нет в ${L.nav}`);
	}
	names[L.code] = pages.map((p) => p.name).join(' ');
	// ссылки между страницами и на разделы
	const all = new Map(pages.map((p) => [`${p.name}.html`, p]));
	for (const p of pages) {
		for (const [, u] of p.html.matchAll(/<a href="([^"]+)"/g)) {
			if (/^https?:/.test(u)) continue;
			const [file, hash] = decodeURI(u).split('#');
			const target = file ? all.get(file) : p;
			if (!target) err(`${p.name}: ссылка в никуда ${u}`);
			else if (hash && !target.ids.has(hash)) err(`${p.name}: нет раздела ${u}`);
		}
	}

	const tops = nav.top.map((name) => pages.find((p) => p.name === name));

	function shell({ title, desc, body, cur, file }) {
		const side = nav.groups.map((g) => `<div class="group">${esc(g.title)}</div>` + g.pages.map((n) => {
			const p = pages.find((x) => x.name === n);
			return p ? `<a href="${n}.html"${n === cur ? ' class="on" aria-current="page"' : ''}>${esc(p.title)}</a>` : '';
		}).join('')).join('');
		return `<!doctype html>
<html lang="${L.code}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${esc(title)}</title>
<meta name="description" content="${esc(desc)}">
<link rel="alternate" hreflang="${L.other}" href="${alt(file)}">
<link rel="icon" href="${root}favicon.svg" type="image/svg+xml">
<script>(function(){try{var t=localStorage.getItem('ls-theme');if(t==='light'||t==='dark')document.documentElement.dataset.theme=t}catch(e){}})()</script>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="${fonts}">
<link rel="stylesheet" href="${root}docs/style.css">
</head>
<body data-copy="${t.copy}" data-copied="${t.copied}" data-none="${t.none}">
<header class="top">
<button type="button" class="burger" aria-label="${t.sections}" aria-expanded="false"><span></span></button>
<a class="brand" href="${root}${L.code === 'ru' ? '' : 'en/'}" aria-label="${t.home}">${logo}LuckyStack</a>
<nav class="topnav">${tops.map((p) => `<a href="${p.name}.html"${p.name === cur ? ' class="on"' : ''}>${esc(p.title)}</a>`).join('')}<a href="https://github.com/Leden4ik/LuckyStack">GitHub</a></nav>
<button type="button" class="find"><span>${t.search}</span><kbd>Ctrl K</kbd></button>
<a class="lang" href="${alt(file)}" hreflang="${L.other}" lang="${L.other}">${L.otherName}</a>
<button type="button" class="theme" aria-label="${t.theme}">${sun}</button>
</header>
<div class="shade"></div>
<aside class="side"><nav>${side}</nav><div class="ver">${t.version} ${version}</div></aside>
${body}
<dialog class="search"><form method="dialog"><input type="search" placeholder="${t.find}" autocomplete="off" aria-label="${t.findLabel}"><button aria-label="${t.close}">Esc</button></form><div class="hits"></div></dialog>
<script src="search.js" defer></script>
<script src="${root}docs/app.js" defer></script>
</body>
</html>
`;
	}

	fs.mkdirSync(out, { recursive: true });
	pages.forEach((p, n) => {
		const prev = pages[n - 1];
		const next = pages[n + 1];
		const first = p.sections[0]?.text.trim() || p.title;
		const body = `<main class="page"><article>
<div class="crumb">${esc(p.group)}</div>
<h1>${inline(p.title)}</h1>
${p.html}
<div class="pn">${prev ? `<a href="${prev.name}.html"><small>${t.prev}</small>${esc(prev.title)}</a>` : '<span></span>'}${next ? `<a class="next" href="${next.name}.html"><small>${t.next}</small>${esc(next.title)}</a>` : ''}</div>
</article>
${p.toc.length > 1 ? `<nav class="toc"><div class="group">${t.onPage}</div>${p.toc.map(([id, x]) => `<a href="#${id}">${esc(x)}</a>`).join('')}</nav>` : '<div class="toc"></div>'}
</main>`;
		fs.writeFileSync(path.join(out, `${p.name}.html`), shell({ title: `${p.title} · LuckyStack`, desc: first.slice(0, 160), body, cur: p.name, file: `${p.name}.html` }));
	});
	if (!all.has('index.html')) err('нет страницы index: она открывается по адресу docs/');

	const idx = pages.flatMap((p) => p.sections.filter((s) => s.text.trim() || s.title)
		.map((s) => [p.name, s.id, p.title, s.title, s.text.replace(/\s+/g, ' ').trim()]));
	fs.writeFileSync(path.join(out, 'search.js'), `window.LS_INDEX=${JSON.stringify(idx)};\n`);
	// стили и скрипт общие у обоих языков, лежат в docs/
	if (L.code === 'ru') for (const f of ['style.css', 'app.js']) fs.copyFileSync(path.join(here, f), path.join(out, f));
	return pages.length;
}

const counts = LANGS.map(build);
// у обоих языков одни и те же страницы в одном порядке, иначе переключатель языка поведёт в никуда
if (names.ru !== names.en) errors.push(`страницы на русском и английском не совпадают:\n  ru: ${names.ru}\n  en: ${names.en}`);
if (!fs.existsSync(path.join(outRoot, 'favicon.svg'))) fs.copyFileSync(path.join(here, 'favicon.svg'), path.join(outRoot, 'favicon.svg'));
if (errors.length) { console.error(errors.map((e) => `ОШИБКА: ${e}`).join('\n')); process.exit(1); }
console.log(`Страниц: ${counts.join(' + ')}, каталог ${outRoot}${haveImg ? '' : ' (снимков панелей в img/ нет, они не проверены)'}`);
