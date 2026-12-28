extends "res://tools/load_reference.gd"
## Эталон ADR-037: счёт ярмарки соседей (scripts/world/neighbor_fair.gd, ADR-034) без самих дворов. Случайные книги
## смен, соперники и открытые дела — и что о них говорит игра: смета, сколько рыбок не хватает до обгона и до раунда,
## места и рекорды. Потом книги дворов из файла, целые и с кривым полем: какие из них игра примет.
## То же самое повторяет engine/examples/verify_fair_book.rs.
##
##     python3 -B tools/ci_tool.py res://tools/fair_book_reference.gd --quit-after 2

const BOOK_OUTPUT := "res://engine/target/fair_book.bin"
const SHIFTS := 60000
const YARDS := 20000
## Значения, каких в поле книги быть не должно.
const WRONG: Array = [null, -1, 4096, 1.0, "много", "Ник длиннее шестнадцати", true, [], [1, 2, 3, 4, 5, 6, 7], {}]

var _fair: GDScript


func _run() -> void:
	_prepare()
	_fair = load("res://scripts/world/neighbor_fair.gd")
	_rng.seed = 34
	var shifts := PackedInt32Array()
	for i in SHIFTS:
		shifts.append_array(_scores())
	var yards: Array = []
	var good := 0
	for i in YARDS:
		var yard := _yard()
		var is_good: bool = _fair._valid(yard)
		good += int(is_good)
		yards.append([yard, is_good])
	print("Книга ярмарки — %d смен, %d книг дворов, из них целых %d" % [SHIFTS, YARDS, good])
	_finish(BOOK_OUTPUT, {"width": shifts.size() / SHIFTS, "shifts": shifts, "yards": yards})


# ------------------------------------------------------------------ СМЕНЫ

func _scores() -> Array:
	var cash: Array = [0, 0, 0, 0, _rng.randi_range(0, 3)]
	for lane in 3:
		cash[lane] = [0, 0, _rng.randi_range(0, 3), _rng.randi_range(0, 9)][_rng.randi_range(0, 3)]
	cash[3] = [0, 1, 2, _rng.randi_range(0, 12)][_rng.randi_range(0, 3)]
	var focus := _rng.randi_range(0, 2)
	var rival := _rng.randi_range(0, 30) if _rng.randi_range(0, 3) > 0 else _rng.randi_range(0, 63)
	if _rng.randi_range(0, 2) == 0:
		rival = _fair.points(cash, focus) + _rng.randi_range(-3, 9)
	rival = clampi(rival, 0, 63)
	var rival_focus := _rng.randi_range(0, 3)
	var open := [7, 7, 7, _rng.randi_range(0, 7)][_rng.randi_range(0, 3)] as int
	var hold := _rng.randi_range(0, 1) == 1
	var waiting := _rng.randi_range(0, 8)
	var goal := _rng.randi_range(-2, 66)
	var history: Array = []
	for i in _rng.randi_range(0, 3):
		history.append(_rng.randi_range(0, 63) if _rng.randi_range(0, 1) == 0 else _rng.randi_range(20, 34))
	var above := _rng.randi_range(0, 60)
	var best := _rng.randi_range(0, 40)
	var out: Array = cash + [focus, rival, rival_focus, open, int(hold), waiting, goal, history.size()]
	out.append_array(history + [0, 0, 0].slice(history.size()))
	out.append_array([above, best])
	var tally: Dictionary = _fair.tally(cash, focus)
	for key in ["gross", "net", "counted", "bonus", "light", "score", "more"]:
		out.append(tally[key])
	out.append_array(_plan(_fair.catchup_plan(cash, focus, goal, open)))
	for plan: Dictionary in [_fair.round_plan(cash, focus, rival, rival_focus, open, hold),
			_fair.round_plan_with_mail(cash, focus, rival, rival_focus, open, hold, waiting)]:
		out.append_array(_plan(plan["added"]))
		out.append_array([int(plan["tie"]), plan.get("mail", 0)])
	var bonus: int = focus if int(tally["bonus"]) > 0 else 3
	var last: Array = _fair.with_shift(history, tally["score"])
	out.append_array([_fair.compare(tally["score"], rival, bonus, rival_focus), _fair.rating(history), last.size(),
			_fair.rating(last), _fair.shift_goal(history, above), _fair.best_shift(history),
			int(_fair.drill_with(history, last.size(), best))])
	return out


func _plan(added: Array) -> Array:
	return [0, 0, 0, 0] if added.is_empty() else [1] + added


# ------------------------------------------------------------------ КНИГИ

## Книга двора. У половины одно из полей чужое.
func _yard() -> Dictionary:
	var id := _rng.randi_range(1, 9)
	var y: Dictionary = _fair._yard(id, _nick(), _rng.randi_range(0, 2))
	y["next"] = _rng.randi_range(0, 2)
	y["ready"] = _rng.randi_range(0, 1) == 0
	y["last_focus"] = _rng.randi_range(0, 3)
	y["cash"] = [_few(), _few(), _few(), _few()] + ([] if _rng.randi_range(0, 1) == 0 else [_rng.randi_range(1, 2)])
	for i in _rng.randi_range(0, 3):
		y["history"].append(_rng.randi_range(0, 63))
	y["phase"] = _rng.randi_range(0, 4)
	y["target"] = _rng.randi_range(1, 4) if y["phase"] > 0 else 0
	for key in ["rounds", "wins", "losses"]:
		y[key] = _rng.randi_range(0, 2)
	y["result"] = _rng.randi_range(0, 4)
	y["flags"] = _few()
	y["raid_mode"] = _rng.randi_range(0, 2)
	var more: Dictionary = {"best": _rng.randi_range(1, 63), "sum": [_few(), _few()], "drill": y["target"] in [1, 2],
			"called": y["phase"] == 2 and y["target"] in [1, 2], "calm": _few() + 1, "beat": _rng.randi_range(1, 2),
			"spy_day": _few() + 1, "spies": [_few(), _few()], "heist_day": _few() + 1, "heist_told": true,
			"heists": [_few(), _few()], "toy_reds": [_few(), _rng.randi_range(1, 3)], "wise": _rng.randi_range(1, 2),
			"marks": _rng.randi_range(1, 15), "behind": 1, "beaten": true, "raid_own": _few() + 1, "raid_news": true,
			"trapped": _nick(), "trap_day": _few() + 1, "trap_news": true, "peace_news": _nick(), "gone": _few(),
			"gone_rounds": _rng.randi_range(0, 3)}
	for key in more:
		if _rng.randi_range(0, 3) == 0 and (not more[key] is bool or more[key]):
			y[key] = more[key]
	if y.has("peace_news"):
		for key in ["peace_left", "peace_won"]:
			if _rng.randi_range(0, 1) == 0:
				y[key] = true
	if _rng.randi_range(0, 3) == 0:
		y["over"] = [_rng.randi_range(1, 3), _rng.randi_range(0, 2), _rng.randi_range(0, 2), _few(), _few(), _rng.randi_range(0, 2)]
		y["over_by"] = _nick()
	if _rng.randi_range(0, 3) == 0:
		y["raider"] = _nick()
		y["taken"] = _rng.randi_range(1, 3)
		y["raid_day"] = _few()
		y["raid_rest"] = _rng.randi_range(0, 1) == 0
	if _rng.randi_range(0, 1) == 0:
		var keys: Array = y.keys() + more.keys() + ["over", "over_by", "peace_left", "peace_won"]
		var key: String = keys[_rng.randi_range(0, keys.size() - 1)]
		var wrong: Variant = WRONG[_rng.randi_range(0, WRONG.size() - 1)]
		if key == "behind" or wrong is int and key in ["raid_day", "raid_own", "trap_day", "calm", "gone"]:
			return y   # здесь годится любое число
		if key == "target" and y.has("drill"):
			return y   # тренировку игра сверяет раньше, чем узнаёт, число ли это
		if wrong == null:
			y.erase(key)
		else:
			y[key] = wrong
	return y


func _few() -> int:
	return [0, 1, 2, _rng.randi_range(0, 60)][_rng.randi_range(0, 3)]


func _nick() -> String:
	return ["Аня", "Боря", "Кот Матроскин", "", "Шестнадцать букв"][_rng.randi_range(0, 4)]
