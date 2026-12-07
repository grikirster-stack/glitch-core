extends ScenarioBase
## Хозяйство: таблички работников не ложатся друг на друга (плейтест башни, декабрь 2026:
## «подписи работников на соседних этажах наезжают», «непонятно, какой котик что делает»).
## Высоту таблички выбирает общий учёт (Workers.label_lift): занятую высоту она обходит сверху.
##  * два места в двух клетках на одном этаже — таблички на разной высоте;
##  * место этажом выше и в двух клетках вбок (башня): раньше подъём соседа съедала разница
##    этажей, имя ложилось на подпись — теперь врозь;
##  * три места подряд — три высоты;
##  * идущий мимо стоящего: табличка стоящего не прыгает, идущего — поднимается, пока он рядом;
##  * спящие рядом — имена врозь;
##  * телефон (таблички в полтора раза крупнее) — тоже врозь;
##  * работник ушёл или место сняли — его табличка никому не мешает.

var _base: int = 0
var _row: int = 0
var _bx: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	for dx in range(1, 18):
		for dy in range(1, 5):
			World.set_tile(_bx + dx, _row - dy, IDs.T.AIR)
	await wait(0.3)
	_same_floor()
	_two_floors()
	_three_in_row()
	_walker()
	_sleepers()
	_phone()
	await _gone()
	_cleanup()
	finish()


func _place(kind: String, dx: int, up: int, who: int, state: int, why: int) -> Workplace:
	var m: Workplace = put_machine(kind, Vector2i(_bx + dx, _row - up), 0) as Workplace
	m.call("stamp", player)
	m.hire(player, who)
	m.state = state
	m.why = why
	return m


func _wipe() -> void:
	for dx in range(1, 18):
		for dy in range(0, 5):
			var c: Vector2i = Vector2i(_bx + dx, _row - dy)
			var m = World.machines.get(c)
			if m is Workplace:
				(m as Workplace).worker = 0
				Workers.label_drop(m.get_instance_id())
			if m != null:
				remove_machine(c)
	Workers._label_boxes.clear()


## Поставить таблички мест по порядку (как их рисует кадр) и вернуть рамки. Кадров два: кто
## кому уступает, не зависит от порядка рисунка, но первый кадр видит не всех.
func _claim(places: Array) -> Array:
	var out: Array = []
	for frame in 2:
		out = []
		for p in places:
			out.append((p as Workplace).claim_label())
	return out


## Пары рамок, что налезают друг на друга: «0–1».
func _hits(boxes: Array) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for i in boxes.size():
		for j in range(i + 1, boxes.size()):
			if (boxes[i] as Rect2).has_area() and (boxes[i] as Rect2).intersects(boxes[j]):
				out.append("%d–%d" % [i, j])
	return out


func _tops(boxes: Array) -> Array:
	var out: Array = []
	for b in boxes:
		out.append(int((b as Rect2).position.y))
	return out


func _same_floor() -> void:
	var a: Workplace = _place("Cart", 3, 0, 1, Workplace.St.IDLE, Workplace.Why.NOTHING)
	var b: Workplace = _place("Basket", 5, 0, 2, Workplace.St.REST, Workplace.Why.NO_PAY)
	var boxes: Array = _claim([a, b])
	ok("два места в двух клетках: у обоих табличка с подписью, одна встала вплотную над другой", a.why_short() == "нечего везти"
			and b.why_short() == "жду рыбку" and (boxes[0] as Rect2).has_area() and _hits(boxes).is_empty()
			and absf((boxes[0] as Rect2).position.y - (boxes[1] as Rect2).position.y) == Workplace.LABEL_STEP,
			"верх табличек %s, налезают %s" % [str(_tops(boxes)), str(_hits(boxes))])
	# Кадр за кадром высота не скачет, и от порядка рисунка она не зависит.
	var again: Array = _claim([a, b])
	var swapped: Array = _claim([b, a])
	Workers._label_boxes.clear()
	var fresh: Array = _claim([b, a])
	ok("следующий кадр, другой порядок рисунка, учёт с нуля — таблички стоят там же", again == boxes
			and swapped == [boxes[1], boxes[0]] and fresh == swapped,
			"%s / %s / %s / %s" % [str(_tops(boxes)), str(_tops(again)), str(_tops(swapped)), str(_tops(fresh))])
	_wipe()


## Башня: тележка этажом выше, корзина ниже и в двух клетках правее. По старому счёту корзина
## поднимала табличку на 22 px, но сама стоит на 16 px ниже: таблички расходились на 6 px.
## Теперь нижняя стоит на месте, верхняя встаёт над ней вплотную — на те же несколько px.
func _two_floors() -> void:
	var up: Workplace = _place("Cart", 3, 1, 1, Workplace.St.REST, Workplace.Why.NO_PAY)
	var low: Workplace = _place("Basket", 5, 0, 2, Workplace.St.REST, Workplace.Why.NO_PAY)
	var alone: Rect2 = low.claim_label()
	var boxes: Array = _claim([up, low])
	var old_gap: float = absf(float(World.TILE) - Workplace.LABEL_STEP)
	var rise: float = (boxes[1] as Rect2).position.y - (boxes[0] as Rect2).position.y - float(World.TILE)
	ok("места на соседних этажах в двух клетках: таблички врозь (раньше между ними было %d px при высоте %d)"
			% [int(old_gap), int((boxes[0] as Rect2).size.y)], _hits(boxes).is_empty() and boxes[1] == alone,
			"верх табличек %s, налезают %s" % [str(_tops(boxes)), str(_hits(boxes))])
	ok("нижняя табличка на своём месте, верхняя поднялась чуть-чуть: подпись осталась у своего котика",
			boxes[1] == alone and rise > 0.0 and rise <= 8.0, "подъём верхней %d px" % int(rise))
	_wipe()


func _three_in_row() -> void:
	var places: Array = []
	for i in 3:
		places.append(_place("Cart", 3 + i, 0, i + 1, Workplace.St.IDLE, Workplace.Why.NOTHING))
	var boxes: Array = _claim(places)
	var tops: Dictionary = {}
	for t in _tops(boxes):
		tops[t] = true
	ok("три места вплотную — три высоты, ничего не налезает", _hits(boxes).is_empty() and tops.size() == 3,
			"верх табличек %s, налезают %s" % [str(_tops(boxes)), str(_hits(boxes))])
	_wipe()


## Работник идёт к своему месту мимо стоящего: табличка стоящего не двигается, идущего —
## обходит её сверху, пока они рядом, и возвращается на обычную высоту.
func _walker() -> void:
	var still: Workplace = _place("Cart", 8, 0, 1, Workplace.St.IDLE, Workplace.Why.NOTHING)
	var goer: Workplace = _place("Basket", 14, 0, 2, Workplace.St.COME, Workplace.Why.NONE)
	goer.trip_cells = Vector2i(-12, 0)
	var home: Rect2 = still.claim_label()
	var moved: bool = false
	var hit: bool = false
	var lifted: int = 0
	var flat: int = 0
	for k in 25:
		goer.progress = float(k) / 24.0
		for order in [[goer, still], [still, goer]]:
			var boxes: Array = _claim(order)
			var mine: Rect2 = boxes[1] if order[0] == goer else boxes[0]
			var his: Rect2 = boxes[0] if order[0] == goer else boxes[1]
			if mine != home:
				moved = true
			if mine.intersects(his):
				hit = true
			var usual: float = goer.global_position.y + float(goer.worker_spot()["at"].y) - 30.0 - 5.0
			if his.end.y < usual - 1.0:
				lifted += 1
			else:
				flat += 1
	ok("идёт мимо стоящего: табличка стоящего на месте, таблички не налезают; идущий поднял свою, пока был рядом, и опустил",
			bool(goer.worker_spot()["walk"]) and not moved and not hit and lifted > 0 and flat > 0,
			"стоящий сдвинулся %s, налезли %s, кадров с подъёмом %d, без %d" % [str(moved), str(hit), lifted, flat])
	_wipe()


func _sleepers() -> void:
	var a: Workplace = _place("Cart", 3, 0, 1, Workplace.St.SLEEP, Workplace.Why.NONE)
	var b: Workplace = _place("Cart", 4, 0, 2, Workplace.St.SLEEP, Workplace.Why.NONE)
	var boxes: Array = _claim([a, b])
	ok("спят рядом — имена врозь", _hits(boxes).is_empty() and (boxes[0] as Rect2).has_area() and (boxes[1] as Rect2).has_area()
			and (boxes[0] as Rect2).size.y < Workplace.LABEL_STEP, "верх табличек %s, налезают %s" % [str(_tops(boxes)), str(_hits(boxes))])
	_wipe()


func _phone() -> void:
	var touch0: bool = UI.touch_on
	UI.touch_on = true
	var up: Workplace = _place("Cart", 3, 1, 1, Workplace.St.REST, Workplace.Why.NO_PAY)
	var low: Workplace = _place("Basket", 5, 0, 2, Workplace.St.REST, Workplace.Why.NO_PAY)
	var side: Workplace = _place("Cart", 6, 0, 3, Workplace.St.IDLE, Workplace.Why.NOTHING)
	var boxes: Array = _claim([up, low, side])
	ok("телефон: таблички в %.1f раза крупнее — и тоже врозь" % Workers.label_scale(), Workers.label_scale() > 1.0
			and _hits(boxes).is_empty() and (boxes[0] as Rect2).size.y > Workplace.LABEL_STEP,
			"высота таблички %d, верх %s, налезают %s" % [int((boxes[0] as Rect2).size.y), str(_tops(boxes)), str(_hits(boxes))])
	UI.touch_on = touch0
	_wipe()


## Работник ушёл или место сняли — его табличка больше никому не мешает.
func _gone() -> void:
	var a: Workplace = _place("Cart", 3, 0, 1, Workplace.St.IDLE, Workplace.Why.NOTHING)
	var b: Workplace = _place("Basket", 5, 0, 2, Workplace.St.REST, Workplace.Why.NO_PAY)
	# Старшее место (a) стоит на обычной высоте, младшее (b) — над ним; уходит старший.
	var boxes: Array = _claim([a, b])
	var usual: float = maxf((boxes[0] as Rect2).end.y, (boxes[1] as Rect2).end.y)
	var low: Workplace = a if (boxes[0] as Rect2).end.y == usual else b
	var high: Workplace = b if low == a else a
	var lifted: bool = Workers.label_rect(high.get_instance_id()).end.y < usual
	low.worker = 0
	low.state = Workplace.St.EMPTY
	var after: Array = _claim([low, high])
	ok("работник ушёл с места — сосед опустил табличку на обычную высоту", lifted and not (after[0] as Rect2).has_area()
			and (after[1] as Rect2).end.y == usual, "было %s, стало %s" % [str(_tops(boxes)), str(_tops(after))])
	low.hire(player, 1)
	low.state = Workplace.St.IDLE
	low.why = Workplace.Why.NOTHING
	_claim([low, high])
	var id: int = low.get_instance_id()
	var again_up: bool = Workers.label_rect(high.get_instance_id()).end.y < usual
	remove_machine(low.cell)
	await wait(0.2)
	var free: Rect2 = high.claim_label()
	ok("место сняли — его таблички в учёте нет, сосед на обычной высоте", again_up and not Workers.label_rect(id).has_area()
			and free.end.y == usual, "низ %d при обычном %d" % [int(free.end.y), int(usual)])
	_wipe()


func _cleanup() -> void:
	_wipe()
	Game.workers_waiting.clear()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
