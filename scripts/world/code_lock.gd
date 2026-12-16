class_name CodeLock
extends RefCounted
## Задание Звездочёта «собери кодовый замок для обсерватории» (docs/logic.md, пакет 3).
##
## Замок — дверь на луче рядом со звездочётом, которая сейчас открыта лучом, и хотя бы
## два рычага, каждый из которых её держит: выключи любой — дверь закрылась бы. Это и
## есть «И» из двух рычагов. Рычаг, который, наоборот, запирает дверь, если его
## включить, — ловушка (заслонка «НЕ»): за неё Звёздочка хвалит отдельно.
##
## Проверка честная и без догадок о том, как собрано: хост на миг переключает каждый
## рычаг рядом, пересчитывает луч (Beams.rebuild) и смотрит, горит ли дверь, потом всё
## возвращает. Тайлы дверей и пакеты сети в это время не трогаются. Время (защёлки,
## задержки) в проверке не идёт — нужен замок на рычагах, как в тетради схем.

## Дверь — не дальше стольких клеток от дома звездочёта; рычаги — от двери.
const DOOR_RADIUS: int = 16
const LEVER_RADIUS: int = 14
## Ответ «почему нет»: нет двери, дверь закрыта, рычаги ни при чём, рычаг всего один.
const NO_DOOR: String = "no_door"
const CLOSED: String = "closed"
const NO_KEYS: String = "no_keys"
const ONE_KEY: String = "one_key"


## {"ok", "why", "door" (клетка), "keys" — рычагов-ключей, "traps" — рычагов-ловушек}.
static func check(center: Vector2i) -> Dictionary:
	var out: Dictionary = {"ok": false, "why": NO_DOOR, "door": Vector2i(-1, -1), "keys": 0, "traps": 0}
	var beams: Beams = World.beams
	if beams == null:
		return out
	var doors: Dictionary = {}   # индекс клетки → id створки (меньший индекс группы)
	for y in range(center.y - DOOR_RADIUS, center.y + DOOR_RADIUS + 1):
		for x in range(center.x - DOOR_RADIUS, center.x + DOOR_RADIUS + 1):
			if not World.in_bounds(x, y):
				continue
			var t: int = World.get_tile(x, y)
			if t == IDs.T.LIGHT_DOOR or t == IDs.T.LIGHT_DOOR_OPEN:
				doors[y * World.W + x] = -1
	if doors.is_empty():
		return out
	for idx in doors.keys():
		if int(doors[idx]) >= 0:
			continue
		var group: Array[int] = World.light_door_group(int(idx))
		var gid: int = int(idx)
		for j in group:
			gid = mini(gid, j)
		for j in group:
			if doors.has(j):
				doors[j] = gid
	beams.rebuild()
	var lit0: Dictionary = _lit_groups(beams, doors)
	if lit0.is_empty():
		out["why"] = CLOSED
		return out
	# Рычаги рядом с открытыми створками.
	var levers: Array = []
	for m in World.machines.values():
		if not is_instance_valid(m) or m.is_queued_for_deletion() or String(m.kind) != "Lever":
			continue
		for gid in lit0.keys():
			var dc: Vector2i = Vector2i(int(gid) % World.W, int(gid) / World.W)
			if absi(m.cell.x - dc.x) <= LEVER_RADIUS and absi(m.cell.y - dc.y) <= LEVER_RADIUS:
				levers.append(m)
				break
	var keys: Dictionary = {}    # id створки → рычагов-ключей
	var traps: Dictionary = {}
	for lv in levers:
		var was: bool = lv.on
		lv.set_on(not was)
		beams.rebuild()
		var lit1: Dictionary = _lit_groups(beams, doors)
		for gid in lit0.keys():
			if not lit1.has(gid):
				if was:
					keys[gid] = int(keys.get(gid, 0)) + 1
				else:
					traps[gid] = int(traps.get(gid, 0)) + 1
		lv.set_on(was)
	beams.rebuild()
	beams.mark_dirty()
	var best: int = -1
	for gid in lit0.keys():
		if best < 0 or int(keys.get(gid, 0)) > int(keys.get(best, 0)):
			best = int(gid)
	out["door"] = Vector2i(best % World.W, best / World.W)
	out["keys"] = int(keys.get(best, 0))
	out["traps"] = int(traps.get(best, 0))
	if out["keys"] >= 2:
		out["ok"] = true
		out["why"] = ""
	else:
		out["why"] = ONE_KEY if out["keys"] == 1 else NO_KEYS
	return out


## Створки, в которые сейчас бьёт луч (id створки → true).
static func _lit_groups(beams: Beams, doors: Dictionary) -> Dictionary:
	var lit: Dictionary = {}
	for k in beams.lit_doors.keys():
		if doors.has(int(k)):
			lit[int(doors[int(k)])] = true
	return lit


## Что скажет Звёздочка, если замок не принят, — на языке игрока.
static func hint(why: String) -> String:
	var key: String = hint_key(why)
	return Tr.s(key) if key != "" else ""


## То же ключом каталога: Звездочёт говорит это и герою клиента — переведёт тот, кто прочтёт.
static func hint_key(why: String) -> String:
	match why:
		NO_DOOR:
			return "Я не вижу двери на луче у обсерватории. Поставь её у входа — как в тетради схем (J → «Тетрадь схем», «Кодовый замок»)."   # i18n: таблица
		CLOSED:
			return "Дверь закрыта. Набери свой код — включи нужные рычаги, чтобы она открылась, — и позови меня."   # i18n: таблица
		NO_KEYS:
			return "Дверь открыта, но рычаги тут ни при чём. Пусти луч к двери через две заслонки «ДА», а над каждой — огонёк и рычаг."   # i18n: таблица
		ONE_KEY:
			return "Это выключатель, а не замок: держит один рычаг. Нужны два — чтобы дверь открывалась, только когда включены оба."   # i18n: таблица
	return ""
