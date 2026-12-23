class_name OreGoal
extends RefCounted
## Где руда — для карточки «Сейчас»: груз котолёта, топливо дуг, слитки хозяйства, поручения.
## Жилу котик уже видел — стрелка к ближайшей. Не видел — с какой глубины она встречается и на какой
## он сейчас: шахта становится делом со счётом, а не «копай в глубине».
##
## Замер 23.12.2026, восемь миров: уголь и медь в 17–23 клетках от лагеря, железо в 33–47, а кристалл
## для синей дуги в пяти мирах из восьми — дальше 60, почти всегда прямо вниз. Карточка про глубину
## молчала.

## Предмет → тайл жилы. Глубины — World.REGROW_DEPTH, как при генерации мира.
const VEIN: Dictionary = {
	IDs.I.COAL: IDs.T.COAL_ORE,
	IDs.I.COPPER_ORE: IDs.T.COPPER_ORE,
	IDs.I.IRON_ORE: IDs.T.IRON_ORE,
	IDs.I.CRYSTAL: IDs.T.CRYSTAL_ORE,
	IDs.I.SULFUR: IDs.T.SULFUR_ORE,
}
## Дальше стольких клеток от героя виденную жилу не вспоминаем: проще найти новую.
const SEE: int = 32
## Поиск жилы не чаще: карточку спрашивают много раз в секунду.
const EVERY_MS: int = 1000

static var _asked: Dictionary = {}   ## предмет → [когда искали, id героя, клетка жилы]


static func is_ore(item: int) -> bool:
	return VEIN.has(item)


## Точка виденной жилы предмета item рядом с героем p (Vector2.INF — не видел).
static func seen_at(p, item: int) -> Vector2:
	if not VEIN.has(item) or p == null or not is_instance_valid(p):
		return Vector2.INF
	var now: int = Time.get_ticks_msec()
	var was: Array = _asked.get(item, [])
	var cell: Vector2i = Vector2i(-1, -1)
	if not was.is_empty() and now - int(was[0]) < EVERY_MS and int(was[1]) == p.get_instance_id():
		cell = was[2]
	# Жилу успели выкопать — ищем следующую сразу, не дожидаясь срока.
	if was.is_empty() or now - int(was[0]) >= EVERY_MS or int(was[1]) != p.get_instance_id() \
			or (cell.x >= 0 and World.get_tile_v(cell) != int(VEIN[item])):
		cell = _find(World.world_to_cell(p.global_position), int(VEIN[item]))
		_asked[item] = [now, p.get_instance_id(), cell]
	return World.cell_to_world(cell) if cell.x >= 0 else Vector2.INF


## Ближайшая к клетке at открытая туманом жила tid не дальше SEE клеток (−1, −1 — нет). Ряд ищет
## нативный find по срезу, цикл скрипта идёт только по самим жилам. Жила в фундаменте Мурграда и
## прямо за ним не в счёт: к ней не прокопать. Медь в полу норы Уголька и под ним («Снег», сид 777,
## прогон от 23.12.2026) держала стрелку на себе, а котик слышал «Это фундамент Мурграда — копать
## нельзя». Без стрелки карточка говорит «копай вбок» — это из норы и выводит к руде.
static func _find(at: Vector2i, tid: int) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: int = SEE * SEE + 1
	var x0: int = maxi(0, at.x - SEE)
	var x1: int = mini(World.W, at.x + SEE + 1)
	var walls: Array[Rect2] = []
	if not Game.creative:
		var around: Rect2i = Rect2i(at - Vector2i(SEE, SEE), Vector2i(2 * SEE + 1, 2 * SEE + 1))
		for r: Rect2i in World.protected_rects:
			if r.intersects(around):
				walls.append(Rect2(r))
	for y in range(maxi(0, at.y - SEE), mini(World.H, at.y + SEE + 1)):
		var row: PackedByteArray = World.tiles.slice(y * World.W + x0, y * World.W + x1)
		var k: int = row.find(tid)
		while k >= 0:
			var c: Vector2i = Vector2i(x0 + k, y)
			var d: int = (c - at).length_squared()
			if d < best_d and World.is_explored(c) and Player.can_dig(c) and not _walled(walls, at, c):
				best = c
				best_d = d
			k = row.find(tid, k + 1)
	return best


## Прямая от клетки a к клетке b идёт через фундамент (walls — прямоугольники в клетках).
static func _walled(walls: Array[Rect2], a: Vector2i, b: Vector2i) -> bool:
	var from: Vector2 = Vector2(a) + Vector2(0.5, 0.5)
	var way: Vector2 = Vector2(b - a)
	for r: Rect2 in walls:
		var enter: float = 0.0
		var leave: float = 1.0
		for k in 2:
			if way[k] == 0.0:
				if from[k] <= r.position[k] or from[k] >= r.end[k]:
					leave = -1.0
				continue
			var u: float = (r.position[k] - from[k]) / way[k]
			var w: float = (r.end[k] - from[k]) / way[k]
			enter = maxf(enter, minf(u, w))
			leave = minf(leave, maxf(u, w))
		if enter < leave:
			return true
	return false


## С какой глубины под травой встречается руда item в столбце x.
static func depth_from(item: int, x: int) -> int:
	var top: int = _top(x)
	return int(ceil(float(World.REGROW_DEPTH.get(VEIN.get(item, -1), 0.0)) * float(World.H - top)))


static func _top(x: int) -> int:
	return World.surface[clampi(x, 0, World.W - 1)] if not World.surface.is_empty() else 0


## Слова строки под целью: где искать руду item ("" — не руда).
static func words(p, item: int) -> String:
	if not VEIN.has(item) or p == null or not is_instance_valid(p):
		return ""
	if seen_at(p, item) != Vector2.INF:
		return Tr.s("жила уже видна — иди по стрелке")
	var at: Vector2i = World.world_to_cell(p.global_position)
	var from: int = depth_from(item, at.x)
	var now: int = maxi(0, at.y - _top(at.x))
	if now >= from:
		return Tr.s("глубина подходит — копай вбок")
	return Tr.s("жилы — с глубины %d, ты на %d") % [from, now]
