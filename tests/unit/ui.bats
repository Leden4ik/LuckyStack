#!/usr/bin/env bats
# Видимая длина строки для рамок: цвета не считаются, кириллица — по символам

load helpers

setup() {
	export LC_ALL=C.UTF-8
	load_libs ui
}

@test "цвет текстом \\033[...m не считается" {
	s='\033[0;90m[ ]\033[0m \033[0;32m 1)\033[0m PHP 8.5'
	[ "$(ui_vislen "$s")" = "15" ]
}

@test "настоящий ESC тоже не считается" {
	s="$(printf '\033[0;32mok\033[0m')"
	[ "$(ui_vislen "$s")" = "2" ]
}

@test "кириллица считается по символам" {
	[ "$(ui_vislen 'Готово')" = "6" ]
}

@test "строка рамки дополняется до ширины" {
	out="$(UI_BOX_INNER=40 ui_box_line '\033[0;32m1)\033[0m stable')"
	plain="$(printf '%s' "$out" | sed 's/\x1b\[[0-9;]*m//g')"
	[ "$(printf '%s' "$plain" | wc -m)" = "42" ]
}

@test "длинная строка рамки переносится по словам, продолжение под текстом пункта" {
	long='  \033[1;33m!\033[0m раз два три четыре пять шесть семь восемь девять десять одиннадцать'
	out="$(UI_WRAP=1 UI_BOX_INNER=30 ui_box_line "$long")"
	plain="$(printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g')"
	[ "$(wc -l <<<"$plain")" -ge 3 ]
	# все строки одной ширины, рамка ровная
	while IFS= read -r l; do [ "$(printf '%s' "$l" | wc -m)" = "32" ]; done <<<"$plain"
	[[ "$(sed -n 1p <<<"$plain")" == "│   ! раз два"* ]]
	[[ "$(sed -n 2p <<<"$plain")" == "│     "[![:space:]]* ]]
}

@test "без терминала длинная строка не переносится (её читает панель)" {
	long="  ! $(printf 'слово%.0s ' {1..20})"
	out="$(UI_WRAP=auto UI_BOX_INNER=30 ui_box_line "$long" | cat)"
	[ "$(wc -l <<<"$out")" -eq 1 ]
}

@test "длинный заголовок уходит внутрь рамки, угол на месте" {
	out="$(UI_COLS_CACHE=40 ui_box_top 'Очень длинный заголовок окна, который не влезает в рамку')"
	plain="$(printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g')"
	[ "$(wc -l <<<"$plain")" -eq 2 ]
	while IFS= read -r l; do [ "$(printf '%s' "$l" | wc -m)" = "40" ]; done <<<"$plain"
	[[ "$(sed -n 1p <<<"$plain")" == *"──┐" ]]
}

@test "цветной номер пункта при переносе не даёт лишнего пробела" {
	long='\033[0;32m 4)\033[0m [x] раз два три четыре пять шесть семь восемь девять десять'
	out="$(UI_WRAP=1 UI_BOX_INNER=30 ui_box_line "$long")"
	plain="$(printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g')"
	while IFS= read -r l; do [ "$(printf '%s' "$l" | wc -m)" = "32" ]; done <<<"$plain"
	[[ "$(sed -n 1p <<<"$plain")" == "│  4) [x] раз"* ]]
	[[ "$(sed -n 2p <<<"$plain")" == "│         "[![:space:]]* ]]
}

@test "заставка: не в терминале и в узком окне обычный заголовок" {
	out="$(TERM=xterm UI_COLS_CACHE=100 ui_splash 1.2.3 | cat)"
	[[ "$out" == *"LuckyStack v1.2.3"* && "$out" != *"█"* ]]
}

@test "логотип не шире заявленного и влезает в 80 колонок" {
	while IFS= read -r l; do [ "$(ui_vislen "$l")" -le "$UI_LOGO_W" ]; done <<<"$UI_LOGO"
	[ "$UI_LOGO_W" -lt 80 ]
}
