extends ScenarioBase
## Большие схемы на лучах (docs/logic.md, «Что можно построить»).
##  * раздвоитель — зеркало после E: ниточка огонька идёт и прямо, и в сторону, длины не теряет;
##    сильный луч делит остаток пополам; E ещё раз — обычное зеркало; режим переживает
##    сохранение, а у старого зеркала запись прежняя;
##  * сто огоньков со ста лампами горят все до одного (раньше шестьдесят четвёртый луч гасил всю
##    логику мира), и триста стёкол не путают лучи (раньше двести пятьдесят пятое — путало);
##  * два раздвоителя и два зеркала кольцом не зацикливают расчёт;
##  * четыре звена «Сумматора на три числа» подряд — калькулятор до 15 + 15 = 30.

const SPAN: int = 48
const ROWS: int = 26

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 110, 4)
	_wipe()
	await wait(0.2)
	await _splitter()
	await _ring()
	await _many()
	await _calculator()
	_wipe()
	clear_input()
	finish()


func _wipe() -> void:
	SchemeLibrary.clear(_o, SPAN, ROWS)


func _build(cells: Array) -> void:
	_wipe()
	SchemeLibrary.build({"cells": cells}, _o)
	World.beams.note_machines()
	World.beams.mark_dirty()


func _m(x: int, y: int):
	return World.machines.get(_o + Vector2i(x, y))


func _lit(x: int, y: int) -> bool:
	var lamp = _m(x, y)
	return lamp is SignalLamp and (lamp as SignalLamp).lit_color != 0


## Самый длинный отрезок луча, что вышел из клетки в сторону d (в клетках).
func _reach(x: int, y: int, d: Vector2i) -> int:
	var from: Vector2i = _o + Vector2i(x, y)
	var best: int = 0
	for sg in World.beams.segments:
		var way: Vector2i = (sg["to"] as Vector2i) - (sg["from"] as Vector2i)
		if sg["from"] == from and way.sign() == d:
			best = maxi(best, maxi(absi(way.x), absi(way.y)))
	return best


# ------------------------------------------------------------------ РАЗДВОИТЕЛЬ

func _splitter() -> void:
	var g: int = Beams.G
	_build([[0, 5, "Ember", 0, g], [4, 5, "Mirror", 1, -1], [9, 5, "SignalLamp", -1, -1], [4, 9, "SignalLamp", -1, -1]])
	await wait(0.5)
	var mirror: Mirror = _m(4, 5) as Mirror
	ok("обычное зеркало: весь луч вниз, прямо — темно", not mirror.half and _lit(4, 9) and not _lit(9, 5))
	ok("у обычного зеркала запись прежняя: про раздвоитель ни слова", not mirror.save_state().has("half"))
	mirror.interact(player)
	await wait(0.5)
	ok("E — раздвоитель: горят обе лампы", mirror.half and _lit(4, 9) and _lit(9, 5))
	var kept: Dictionary = mirror.save_state()
	mirror.interact(player)
	await wait(0.4)
	ok("E ещё раз — снова обычное зеркало", not mirror.half and _lit(4, 9) and not _lit(9, 5))
	mirror.load_state(kept)
	await wait(0.4)
	ok("раздвоитель переживает сохранение", mirror.half and _lit(4, 9) and _lit(9, 5))
	mirror.dir = 0
	World.beams.mark_dirty()
	await wait(0.4)
	ok("повернули — половина ушла вверх, прямо светит по-прежнему", _lit(9, 5) and not _lit(4, 9) and _reach(4, 5, Vector2i(0, -1)) > 0)
	# Столбик: три раздвоителя и зеркало раздают один огонёк четырём лампам.
	var cells: Array = [[0, 0, "Ember", 0, g]]
	for i in 4:
		cells.append_array([[2, i * 2, "Mirror", 1, SchemeLibrary.SPLIT if i < 3 else -1], [6, i * 2, "SignalLamp", -1, -1]])
	_build(cells)
	await wait(0.5)
	ok("столбик раздвоителей: один огонёк — четыре лампы", _lit(6, 0) and _lit(6, 2) and _lit(6, 4) and _lit(6, 6))
	# Сильный луч: длиннее на раздвоителе не становится.
	var whole: Array = await _strong(-1)
	var parts: Array = await _strong(SchemeLibrary.SPLIT)
	ok("сильный луч делит остаток пополам: света раздвоитель не прибавляет", whole[1] > 4 and parts[0] > 0
			and parts[0] == parts[1] and parts[0] + parts[1] <= whole[1] + 2, "целый %s, половины %s" % [str(whole), str(parts)])


## Горелка в зеркало: [сколько клеток прошло прямо, сколько вниз].
func _strong(mode: int) -> Array:
	_build([[0, 1, "Burner", -1, -1], [5, 1, "Mirror", 1, mode]])
	var burner: Burner = _m(0, 1) as Burner
	burner.add_fuel(IDs.I.COAL, 5)
	burner.dir = 0
	burner.enabled = true
	World.beams.mark_dirty()
	# Не «пока не засветит»: до пересчёта на том же месте ещё лежит луч прошлой постройки.
	await wait(0.8)
	return [_reach(5, 1, Vector2i(1, 0)), _reach(5, 1, Vector2i(0, 1))]


# ------------------------------------------------------------------ КОЛЬЦО

func _ring() -> void:
	var s: int = SchemeLibrary.SPLIT
	_build([[0, 1, "Ember", 0, Beams.G], [3, 1, "Mirror", 1, s], [7, 1, "Mirror", 1, s], [7, 4, "Mirror", 0, s], [3, 4, "Mirror", 1, s],
			[20, 1, "Ember", 0, Beams.G], [24, 1, "SignalLamp", -1, -1]])
	await wait(0.5)
	World.beams.rebuild()
	ok("кольцо раздвоителей не зацикливает расчёт: отрезков немного, соседняя лампа горит",
			World.beams.segments.size() < 200 and _lit(24, 1), "отрезков %d" % World.beams.segments.size())


# ------------------------------------------------------------------ МНОГО ЛУЧЕЙ

func _many() -> void:
	# Сто рядов «огонёк → три стекла → лампа»: сто лучей и четыреста построек, что пропускают луч.
	var cells: Array = []
	for i in 100:
		var x: int = (i % 5) * 9
		var y: int = i / 5
		cells.append_array([[x, y, "Ember", 0, Beams.G], [x + 5, y, "SignalLamp", -1, -1]])
		for k in 3:
			cells.append([x + 1 + k, y, "ColorGlass", -1, Beams.G])
	_build(cells)
	await wait(0.8)
	var lamps: int = 0
	var panes: int = 0
	for c in cells:
		if String(c[2]) == "SignalLamp" and _lit(int(c[0]), int(c[1])):
			lamps += 1
		elif String(c[2]) == "ColorGlass" and (_m(int(c[0]), int(c[1])) as ColorGlass).passed() == Beams.G:
			panes += 1
	ok("сто огоньков — горят все сто ламп", lamps == 100, "горит %d" % lamps)
	ok("и все триста стёкол на пути лучей", panes == 300, "горит %d" % panes)


# ------------------------------------------------------------------ КАЛЬКУЛЯТОР

## Четыре звена «Сумматора на три числа»: перенос соседа вместо третьего рычага.
func _calculator() -> void:
	var cells: Array = []
	for k in 4:
		for c in SchemeLibrary._full_adder():
			var third: bool = int(c[1]) == 3 and int(c[0]) < 2
			if k == 0 or not third:
				cells.append([int(c[0]) + k * 10, c[1], c[2], c[3], c[4]])
		cells.append([k * 10 + 11, 3, "SignalLamp", -1, -1])
		if k < 3:
			cells.append_array([[k * 10 + 12, 5, "Mirror", 0, -1], [k * 10 + 12, 3, "Mirror", 0, -1]])
	cells.append([41, 5, "SignalLamp", -1, -1])
	_build(cells)
	await wait(0.6)
	var wrong: PackedStringArray = PackedStringArray()
	for sum in [[0, 0], [1, 1], [5, 3], [7, 9], [15, 1], [10, 5], [15, 15]]:
		for k in 4:
			SchemeLibrary.set_input(_o, 5 + k * 10, 1, (int(sum[0]) >> k & 1) == 1)
			SchemeLibrary.set_input(_o, 5 + k * 10, 6, (int(sum[1]) >> k & 1) == 1)
		await wait(2.5)
		var got: int = 16 if _lit(41, 5) else 0
		for k in 4:
			got += (1 << k) if _lit(k * 10 + 11, 3) else 0
		if got != int(sum[0]) + int(sum[1]):
			wrong.append("%d + %d = %d" % [sum[0], sum[1], got])
	ok("калькулятор из четырёх звеньев складывает: от 0 + 0 до 15 + 15 = 30", wrong.is_empty(), "; ".join(wrong))
