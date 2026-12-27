extends SceneTree
## Светопечать без рендера и ожидания настоящих секунд.
## python -B tools/engine_check.py screen_print
##
## В файле {cells, steps}. Каждый шаг {op, state} содержит состояние после действия.
## ["tick", n, [[i, dir, color], ...]] — входы последнего прохода, затем n тактов подряд.
## dir — куда летит луч (1 — сверху вниз). Входы не переносятся между действиями tick.
## ["cmd", i, act, arg] — команда окна. ["load"] — все экраны заново из своих записей.
## Индексы i и строки state идут в порядке cells. Строка [dots, color, abc, cursor,
## first, bar] хранит отдельно первую вспышку головы и цвет черты на этой клетке.

const OUTPUT := "res://engine/target/screen_print.bin"
const CELLS := [
	Vector2i(10, 8), Vector2i(11, 8), Vector2i(12, 8), Vector2i(13, 8), Vector2i(14, 8), Vector2i(15, 8),
	Vector2i(20, 8), Vector2i(21, 8), Vector2i(20, 9), Vector2i(21, 9),
]

var _screen: GDScript
var _machines: Dictionary
var _steps: Array = []
var _clock := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_screen = load("res://scripts/machines/light_screen.gd")
	_machines = root.get_node("World").machines
	_open()
	_tick(0)
	_tick(2)
	_mix()
	_scroll()
	_waiting()
	_reload()
	_close()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes({"cells": CELLS, "steps": _steps}))
	var ok := file.get_error() == OK
	file.close()
	print("Светопечать — %d действий, %d тактов" % [_steps.size(), _clock])
	quit(0 if ok else 1)


func _open(saved: Array = []) -> void:
	for i in CELLS.size():
		var s: Node2D = _screen.new()
		s.cell = CELLS[i]
		_machines[CELLS[i]] = s
		root.add_child(s)
		if not saved.is_empty():
			s.load_state(saved[i])


func _close() -> void:
	for cell: Vector2i in CELLS:
		var s: Node2D = _machines[cell]
		_machines.erase(cell)
		s.free()


func _record(op: Array) -> void:
	var state: Array = []
	for cell: Vector2i in CELLS:
		var s: Node2D = _machines[cell]
		# В LightScreen._draw при заполненном табло черта остаётся под последним знаком.
		var head: Node2D = s.head()
		var bar: int = head.first if s.place() == mini(head.cursor, s.group().size() - 1) else 0
		state.append([s.dots.duplicate(), s.color, s.abc, s.cursor, s.first, bar])
	_steps.append({"op": op, "state": state})


func _tick(n: int, rays: Array = []) -> void:
	# В Beams вход текущего прохода становится виден логике при следующем сбросе.
	for cell: Vector2i in CELLS:
		_machines[cell].beam_reset_inputs()
	for ray: Array in rays:
		_machines[CELLS[ray[0]]].beam_pass(ray[1], ray[2])
	for cell: Vector2i in CELLS:
		_machines[cell].beam_reset_inputs()
	for i in n:
		_clock += 1
		for cell: Vector2i in CELLS:
			_machines[cell].logic_step(_clock)
	_record(["tick", n, rays])


func _cmd(i: int, act: int, arg: int) -> void:
	_machines[CELLS[i]].net_cmd(null, act, arg)
	_record(["cmd", i, act, arg])


func _pulse(rays: Array) -> void:
	_tick(2, rays)
	_tick(1)


func _mix() -> void:
	# Сумма цветов по соседним экранам и по разным тактам одной вспышки.
	_tick(1, [[0, 0, 1], [3, 3, 2], [6, 0, 4]])
	_tick(2, [[5, 2, 4], [8, 3, 2]])
	_tick(1)
	_pulse([[1, 3, 1], [5, 2, 2], [7, 2, 4]])
	# Стирает только фронт верхнего луча, даже если свет переехал на соседа.
	_tick(1, [[2, 1, 2], [6, 1, 1]])
	_cmd(0, _screen.ACT_CHAR, _screen.index_of("Ё"))
	_tick(2, [[4, 1, 7], [7, 1, 2]])
	_tick(1)
	_pulse([[4, 1, 1]])


func _scroll() -> void:
	_cmd(1, _screen.ACT_COLOR, 3)
	_cmd(5, _screen.ACT_COLOR, 2)
	_cmd(8, _screen.ACT_ABC, 1)
	# Разные алфавиты. При прокрутке переезжает рисунок, цвет остаётся на месте.
	for ch in "МИР!123":
		for color: int in _screen.flashes(0, ch):
			_pulse([[0, 0, color]])
	for ch in "Z♥9+B":
		for color: int in _screen.flashes(1, ch):
			_pulse([[9, 3, color]])
	_pulse([[0, 0, 1], [9, 2, 3]])
	_cmd(1, _screen.ACT_CURSOR, 0)
	_cmd(5, _screen.ACT_ABC, 1)
	_cmd(7, _screen.ACT_CLEAR, 1)
	_pulse([[5, 2, 2]])


func _waiting() -> void:
	var wait_ticks: int = _screen.FLASH_WAIT
	_pulse([[0, 0, 4]])
	_tick(wait_ticks - 1)
	_tick(1)
	# Вторая вспышка началась вовремя, но закончилась уже после срока.
	_pulse([[3, 3, 5]])
	_tick(wait_ticks - 2)
	_tick(4, [[5, 2, 6]])
	_tick(1)
	# Верхний луч гасит и незавершённую пару.
	_pulse([[6, 0, 1]])
	_pulse([[7, 1, 4]])


func _reload() -> void:
	_pulse([[0, 0, 3], [8, 3, 6]])
	var saved: Array = []
	for cell: Vector2i in CELLS:
		saved.append(_machines[cell].save_state())
	_close()
	_open(saved)
	_record(["load"])
	# Уже горящие при загрузке лучи не печатают и не стирают.
	_tick(3, [[0, 0, 1], [2, 1, 4], [8, 3, 2]])
	_tick(1)
	_pulse([[1, 3, 4], [6, 0, 2]])
	_pulse([[0, 0, 2], [7, 2, 1]])
