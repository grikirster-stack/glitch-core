class_name MachinePlates
extends RefCounted
## Таблички построек не ложатся друг на друга (#1383; стенд завода, docs/playtest-farm-factory-2026-12.md,
## находка 12: «в плотном заводе имена пяти червей и счётчики ящиков стоят в одной строке»).
##
## Табличка над постройкой — счёт ящика заказа, образец верстака и тележки, имя червя над норой —
## встаёт на свою ступеньку: на своё место, если его не занимает табличка соседа слева на том же
## этаже, иначе — выше, на свою высоту (MachineBase.plate_rect) и зазор. Ряд ящиков вплотную
## получает лесенку 0, 1, 2, 0…: четвёртый ящик уже не задевает первого и встаёт на место.
## Поднимаясь, табличка обходит и то, что стоит этажом-двумя выше: постройки и их таблички. Места
## нет нигде — встаёт туда, где задевает меньше всего: лечь на чужую табличку хуже, чем закрыть
## край постройки наверху, — табличку тогда не прочесть ни ту, ни другую.
##
## Решают соседи слева и сверху, поэтому раскладка не зависит от того, кого кадр нарисовал
## первым, и у клиента она та же, что у хоста: она считается по клеткам и по самим табличкам, а
## не по рамкам прошлого кадра, как у имён работников (Workers.label_lift) — те ходят, а постройки
## стоят. Сосед поставил или снял табличку — постройка замечает это сама (MachineBase._process) и
## перерисовывается.

## Ступенек четыре (0…3): выше табличка оторвалась бы от своей постройки.
const LEVELS: int = 4
## Соседей смотрим на столько клеток вбок: самая широкая табличка — около 70 px.
const REACH: int = 8
## И на столько этажей вверх: выше трёх ступенек таблички не поднимаются.
const UP_ROWS: int = 4
## Зазор между табличками, px.
const GAP: float = 1.0
## Постройка этажом выше как помеха: её клетка.
const BODY: Rect2 = Rect2(-8.0, -8.0, 16.0, 16.0)
## Во сколько раз чужая табличка мешает сильнее, чем постройка (выбор, когда места нет нигде):
## широкая табличка задевает сразу три-четыре постройки этажом выше — и всё равно это лучше, чем
## лечь на одну чужую табличку.
const PLATE_WEIGHT: int = 16

## Ступеньки, посчитанные в этом кадре: instance id постройки → ступенька.
static var _frame: int = -1
static var _levels: Dictionary = {}


## Ступенька таблички постройки m: 0 — на своём месте, 1 — над соседской и т. д. Без таблички — 0.
static func level(m) -> int:
	if m == null or not is_instance_valid(m) or not (m is MachineBase):
		return 0
	var f: int = Engine.get_process_frames()
	if f != _frame:
		_frame = f
		_levels.clear()
	var id: int = m.get_instance_id()
	if _levels.has(id):
		return int(_levels[id])
	_levels[id] = 0   # страховка от круга: соседи слева и сверху о нас не спрашивают
	var mine: Rect2 = (m as MachineBase).plate_now()
	if not mine.has_area():
		return 0
	var taken: Array = _obstacles(m as MachineBase)
	var best: int = 0
	var best_hits: int = 1 << 30
	for k in LEVELS:
		var lifted: Rect2 = Rect2(mine.position - Vector2(0.0, step(mine) * float(k)), mine.size)
		var hits: int = 0
		for t in taken:
			if (t[0] as Rect2).intersects(lifted):
				hits += int(t[1])
		if hits < best_hits:
			best = k
			best_hits = hits
		if hits == 0:
			break
	_levels[id] = best
	return best


## Высота ступеньки таблички r: сама табличка и зазор.
static func step(r: Rect2) -> float:
	return r.size.y + GAP


## На сколько px поднята табличка постройки m.
static func lift(m) -> float:
	if m == null or not is_instance_valid(m) or not (m is MachineBase):
		return 0.0
	return step((m as MachineBase).plate_now()) * float(level(m))


## Помятая налётом постройка, чьё облачко «камень и молоток» стоит в мировой точке at (null — нет
## такого): щелчок по облачку — щелчок по ней. Лесенка поднимает его, поэтому ищем под точкой на
## столько же этажей.
static func dented_at(at: Vector2) -> MachineBase:
	var c: Vector2i = World.world_to_cell(at)
	for dy in range(1, UP_ROWS + 2):
		for dx in range(-1, 2):
			var m = World.machines.get(c + Vector2i(dx, dy))
			if not is_instance_valid(m) or not m.raid_stopped:
				continue
			var cloud: Rect2 = MachineBase.MEND_PLATE
			cloud.position += (m as Node2D).global_position - Vector2(0.0, lift(m))
			if cloud.has_point(at):
				return m
	return null


## Что мешает табличке постройки m, в px от её середины: [[рамка, вес], …] — таблички соседей
## слева на том же этаже и постройки с табличками этажами выше, таблички — на их ступеньках.
static func _obstacles(m: MachineBase) -> Array:
	var out: Array = []
	var at: Vector2 = m.global_position
	var seen: Dictionary = {m.get_instance_id(): true}
	for dy in range(0, UP_ROWS + 1):
		var from: int = -REACH
		var to: int = -1 if dy == 0 else REACH
		for dx in range(from, to + 1):
			var n = World.machines.get(m.cell + Vector2i(dx, -dy))
			if n == null or not is_instance_valid(n) or (n as Node).is_queued_for_deletion():
				continue
			var nid: int = n.get_instance_id()
			if seen.has(nid):
				continue
			seen[nid] = true
			var off: Vector2 = (n as Node2D).global_position - at
			if dy > 0:
				out.append([Rect2(BODY.position + off, BODY.size).grow(GAP), 1])
			var r: Rect2 = (n as MachineBase).plate_now()
			if r.has_area():
				out.append([Rect2(r.position + off - Vector2(0.0, lift(n)), r.size).grow(GAP), PLATE_WEIGHT])
	return out
