class_name WorkCart
extends Workplace
## Тележка (docs/workers.md, этап 1): рабочее место возчика. Котик берёт из сундука за
## спиной тележки и везёт в первую постройку впереди по прямой (до CART_REACH клеток),
## которая это примет: сундук, кормушку, горелку. Что нести, решает приёмник: кормушка
## берёт только лакомства, горелка — только топливо, поэтому фильтры не нужны.
## ПКМ поворачивает тележку. Цель — на прямой, а идёт котик по дороге (WorkerPath): в обход
## стены, по шахте с этажа на этаж. Ходка тем дольше, чем длиннее дорога.

const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_WOOD_HI: Color = Color("#C89260")
const C_WHEEL: Color = Color("#3A3340")
var _dest: Vector2i = Vector2i.ZERO
var _carry_id: int = IDs.I.NONE
var _carry_n: int = 0


func _init() -> void:
	kind = "Cart"
	can_turn = true
	z_index = 3


func job_text() -> String:
	return "возит груз на тележке"


func place_name() -> String:
	return "тележка"


## Тележке нужен сундук за спиной и постройка впереди, которая принимает груз.
func setup_problem() -> String:
	if source() == null:
		return "сзади нет сундука"
	return "" if _has_target() else "везти некуда"


## Есть ли впереди (не дальше CART_REACH клеток) постройка, куда возят: сундук или то, что
## принимает предметы. Рабочие места и копилки тележка проезжает.
func _has_target() -> bool:
	for k in range(1, Balance.CART_REACH + 1):
		var m = World.machines.get(cell + _ahead() * k)
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or m is Workplace or m is FishPail:
			continue
		if m is Chest or m is WormFeeder or m is Burner or m is Ember or m is Press:
			return true
	return false


func _ahead() -> Vector2i:
	return Vector2i(Beams.DIR[dir & 3])


## Сундук за спиной тележки (ящик запроса червя — тоже сундук).
func source() -> Chest:
	var m = World.machines.get(cell - _ahead())
	if m != null and is_instance_valid(m) and not m.is_queued_for_deletion() and m is Chest:
		return m
	return null


## Возьмёт ли постройка m предмет id.
static func accepts(m, id: int) -> bool:
	if m is Chest:
		return chest_room(m, id)
	return bool(m.input_accepts(id))


## Что из сундука src возьмёт постройка dst: первый подходящий предмет (NONE — ничего).
static func pick(src: Chest, dst) -> int:
	for s in src.slots:
		if not s.is_empty() and accepts(dst, s.id):
			return s.id
	return IDs.I.NONE


## Что тележка повезёт прямо сейчас: {"why": Why.NONE, "k": клеток до цели, "id": предмет} —
## или {"why": почему везти нечего}. Ничего не берёт: по этому ответу и начинается ходка, и
## работники решают, есть ли тут дело.
func _plan() -> Dictionary:
	var from: Chest = source()
	if from == null:
		return {"why": Why.NO_SOURCE}
	# Первая постройка впереди, которая что-то из сундука примет.
	var any: bool = false
	var full: bool = false
	var loaded: bool = false
	for s in from.slots:
		if not s.is_empty():
			loaded = true
			break
	for k in range(1, Balance.CART_REACH + 1):
		var m = World.machines.get(cell + _ahead() * k)
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or m is Workplace or m is FishPail:
			continue
		any = true
		var id: int = pick(from, m)
		if id == IDs.I.NONE:
			# Сундук берёт всё: не взял — значит, полон.
			full = full or (loaded and m is Chest)
			continue
		return {"why": Why.NONE, "k": k, "id": id}
	return {"why": Why.CHEST_FULL if full else (Why.NOTHING if any else Why.NO_TARGET)}


func work_why() -> int:
	return int(_plan()["why"])


func _start_trip() -> void:
	var plan: Dictionary = _plan()
	if int(plan["why"]) != Why.NONE:
		_go(St.IDLE, int(plan["why"]))
		return
	var from: Chest = source()
	var k: int = int(plan["k"])
	var id: int = int(plan["id"])
	var c: Vector2i = cell + _ahead() * k
	var m = World.machines.get(c)
	var n: int = 0
	while n < Balance.CART_LOAD and accepts(m, id) and from.take_any(id) == id:
		n += 1
	if n <= 0:
		_go(St.IDLE, Why.NOTHING)
		return
	InvOps.chest_changed(from)
	_dest = c
	_carry_id = id
	_carry_n = n
	trip_cells = _ahead() * k
	# Ходка тем дольше, чем дальше везти: по дороге, а не по прямой (в обход — дольше).
	var road: int = path_cells()
	_leave(Balance.CART_BASE + Balance.CART_PER_CELL * float(road if road > 0 else k))
	_sound("pickup", -14.0, 0.9)


## У приёмника: отдать груз. Что не взяли (или приёмник сняли) — везём обратно.
func _midway() -> void:
	var m = World.machines.get(_dest)
	if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
		return
	var left: int = _carry_n
	if m is Chest:
		left = stow(m, _carry_id, _carry_n)
		InvOps.chest_changed(m)
	else:
		left = int(m.receive_item(_carry_id, _carry_n))
	_count(_carry_n - left)
	_carry_n = left
	_sound("place", -14.0, 1.1)


## Дома: остаток — обратно в сундук, не влез — на землю у тележки.
func _finish_trip() -> void:
	if _carry_n <= 0:
		return
	var left: int = _carry_n
	var src: Chest = source()
	if src != null:
		left = stow(src, _carry_id, _carry_n)
		InvOps.chest_changed(src)
	if left > 0:
		ItemEntity.drop(_carry_id, left, global_position + Vector2(0.0, -6.0))
	_carry_n = 0


func _on_destroyed() -> void:
	if _carry_n > 0 and Net.is_authority():
		ItemEntity.drop(_carry_id, _carry_n, global_position + Vector2(0.0, -6.0))
		_carry_n = 0
	super()


## Свободную тележку зовём повернуть в подсказке (на телефоне хвост после « · » плашка
## отрезает сама). У занятой на это нет места: о повороте говорит строка по E.
func logic_hint() -> String:
	if worker > 0:
		return super()
	return super() + " · ПКМ — повернуть"


func status_line() -> String:
	if worker > 0 and state == St.IDLE and (why == Why.NO_TARGET or why == Why.NO_SOURCE):
		return super() + " Тележку можно повернуть: стрелка на столбике — куда везти."
	return super()


func why_short() -> String:
	if state == St.IDLE and why == Why.NOTHING:
		return "нечего везти"
	return super()


func _draw() -> void:
	# Стоянка: столбик со стрелкой, куда везти.
	var ahead: Vector2 = Vector2(_ahead())
	draw_rect(Rect2(-1.0, -2.0, 2.0, 10.0), C_WOOD_D)
	draw_rect(Rect2(-4.0, -6.0, 8.0, 5.0), C_WOOD)
	draw_rect(Rect2(-4.0, -6.0, 8.0, 1.0), C_WOOD_HI)
	var tip: Vector2 = Vector2(0.0, -3.5) + ahead * 2.0
	draw_rect(Rect2(tip - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color("#FFE070"))
	draw_rect(Rect2(tip - ahead * 2.0 - Vector2(0.5, 0.5), Vector2(1.0, 1.0)), Color("#FFE070"))
	# Тележка: у стоянки, а в ходке — перед котиком по ходу (туда — с грузом, обратно —
	# пустая). Котик идёт по дороге (worker_spot): по полу катит тележку перед собой, по
	# стене несёт её над головой. Дороги нет — оба идут напрямик «дымовым шагом».
	var icon: bool = has_meta("icon")
	var spot: Dictionary = worker_spot()
	var feet: Vector2 = spot["at"]
	var face: int = int(spot["face"])
	var moving: bool = bool(spot["walk"]) and not icon
	if not moving and ahead.x != 0.0:
		face = int(signf(ahead.x))
	var c: Vector2 = Vector2(1.0, 4.0) if icon else Vector2(7.0, 4.0)
	# Тележку котик берёт только в ходку: пока он идёт сюда с прежнего места, она стоит.
	var hauling: bool = moving and state == St.WORK
	if hauling:
		c = Vector2(feet.x, feet.y - 26.0) if bool(spot["climb"]) else Vector2(feet.x + 11.0 * float(face), feet.y - 4.0)
		if in_wall(feet):
			# В стене тележки не видно, как и котика: «дымовой шаг» (Workplace._draw_smoke).
			_draw_smoke(feet)
			return
	draw_rect(Rect2(c.x - 6.0, c.y - 3.0, 12.0, 5.0), C_WOOD_D)
	draw_rect(Rect2(c.x - 5.0, c.y - 2.0, 10.0, 3.0), C_WOOD)
	draw_rect(Rect2(c.x - 6.0, c.y - 3.0, 12.0, 1.0), C_WOOD_HI)
	draw_rect(Rect2(c.x - 5.0, c.y + 2.0, 3.0, 2.0), C_WHEEL)
	draw_rect(Rect2(c.x + 2.0, c.y + 2.0, 3.0, 2.0), C_WHEEL)
	var loaded: bool = icon or (state == St.WORK and not _returning())
	if loaded:
		var col: Color = DB.item_color(_carry_id) if _carry_id != IDs.I.NONE and Net.is_authority() else Color("#8E9AA8")
		draw_rect(Rect2(c.x - 4.0, c.y - 6.0, 8.0, 3.0), col)
		draw_rect(Rect2(c.x - 4.0, c.y - 6.0, 8.0, 1.0), col.lightened(0.3))
	if icon:
		return
	# Котик толкает тележку сзади по ходу.
	_draw_worker(feet, face, Color(0, 0, 0, 0), hauling)
