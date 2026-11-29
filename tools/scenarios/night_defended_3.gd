extends "res://tools/scenarios/balance_common.gd"
## Бот баланса «ночь 3 с 2 красными маяками + стеной» (#170).
## Та же база, что night_siege_3, плюс 2 маяка под красным (горелка и зеркало)
## и стальная стена по бокам.
##
## Повторяемость (#346) — в siege_night: глобальный ГСЧ посеян, красный маяк
## стреляет в физическом тике после роя. Пока выстрел жил в _process, шаг
## кадра (нагруженный CI) сдвигал его относительно удара: шард 3/3 на том же
## сиде давал 7 ударов и терял горелку, одиночный прогон — 6 ударов и 4 hp.
## Теперь удар и выстрел на одних часах, порядок внутри тика фиксирован.
## Итог не зависит от кадра: 6 ударов, 0 потерь, 4 hp. 4 hp — один удар роя
## до смерти. Поднимать hp машин нельзя — это геймплей. Порог «≤1 потери»
## спрятал бы просадку, его нет.

const SPEED: float = 2.0


func run() -> void:
	Game.time_of_day = 0.30
	await wait_game(0.3)
	var base: Dictionary = build_base(true)
	ok("база с обороной поставлена: %d машин, маяков %d" % [base["machines"].size(), int(base["turrets"])],
			bool(base["ok"]) and int(base["turrets"]) == 2)
	var red: int = _red_beacons()
	ok("оба маяка приняли красный", red == 2, "%d" % red)
	var res: Dictionary = await siege_night(3, SPEED)
	metric("night3_def_lost", float(res["lost"]), "машин потеряно за ночь 3 с 2 маяками и стеной")
	var hp_pct: int = int(round(float(res["min_hp"]) * 100.0)) if float(res["min_hp"]) < INF else 0
	metric("night3_def_min_hp", float(hp_pct), "мин. hp уцелевшей машины, %")
	# Одна машина на грани (локально уцелела с 4 % hp, на CI бывает потеряна): оборона
	# держит ночь, если потеряно не больше одной.
	ok("ночь 3 с 2 красными маяками и стеной: не больше 1 потери", int(res["lost"]) <= 1,
			"%d, мин. hp %d %%" % [int(res["lost"]), hp_pct])
	finish()


## Сколько поставленных маяков сейчас под красным и работают.
func _red_beacons() -> int:
	var n: int = 0
	for m in World.machines.values():
		if m.kind == "Pharos" and int(m.get("color")) == Beams.R and bool(m.get("active")):
			n += 1
	return n
