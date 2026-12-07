#!/usr/bin/env bats
# Выбор DNS-резолверов: первые три отвечающих по порядку, проверка списка адресов

load helpers

setup() {
	load_libs ui core resolvers
	# отвечают все, кроме перечисленных в DEAD
	DEAD=""
	_res_probe() { [[ " $DEAD " == *" $1 "* ]] && echo refused || echo ok; }
}

@test "берутся первые три отвечающих" {
	run _res_pick 127.0.0.1 1.1.1.1 77.88.8.8 8.8.8.8
	[ "$output" = "127.0.0.1 1.1.1.1 77.88.8.8" ]
}

@test "неотвечающие пропускаются, список добирается следующими" {
	DEAD="127.0.0.1 77.88.8.8"
	run _res_pick 127.0.0.1 1.1.1.1 77.88.8.8 8.8.8.8 9.9.9.10
	[ "$output" = "1.1.1.1 8.8.8.8 9.9.9.10" ]
}

@test "повторы не берутся" {
	run _res_pick 1.1.1.1 1.1.1.1 8.8.8.8
	[ "$output" = "1.1.1.1 8.8.8.8" ]
}

@test "никто не отвечает: пусто" {
	DEAD="1.1.1.1 8.8.8.8"
	run _res_pick 1.1.1.1 8.8.8.8
	[ -z "$output" ]
}

@test "адреса IPv4 и IPv6 принимаются" {
	_res_valid_list "1.1.1.1 77.88.8.8"
	_res_valid_list "2606:4700:4700::1111 1.1.1.1"
}

@test "слова и пустая строка не принимаются" {
	run _res_valid_list "auto"
	[ "$status" -ne 0 ]
	run _res_valid_list "1.1.1.1 foo"
	[ "$status" -ne 0 ]
	run _res_valid_list ""
	[ "$status" -ne 0 ]
}
