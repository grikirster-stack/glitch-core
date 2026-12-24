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
	IDs.I.SAND: IDs.T.SAND,
}
## Песок — не жилы, а карманы под травой у лагеря: на такой глубине (World._place_sand_pockets).
const SAND_DEPTH: Vector2i = Vector2i(4, 14)
## Дальше стольких клеток от героя виденную жилу не вспоминаем: проще найти новую. Но до новой глубокой
## жилы копать дольше, чем вернуться к виденной, — см. far_vein.
const SEE: int = 32
## Секунд на клетку (прогоны «Снега» 24.12.2026): бегом по траве, вверх шахтой, вниз с киркой.
const RUN_SEC: float = 0.125
const UP_SEC: float = 1.0
const DIG_SEC: float = 4.0
## Ближе стольких столбцов к дальней жиле стрелка — на неё саму, дальше — на траву над ней.
const OVER: int = 8
## Поиск жилы не чаще: карточку спрашивают много раз в секунду.
const EVERY_MS: int = 1000

## Дальше стольких столбцов край фундамента не ищем: улица Мурграда — 92 клетки, до края не больше 50.
const EDGE: int = 64

static var _asked: Dictionary = {}   ## предмет → [когда искали, id героя, клетка жилы]
static var _far: Dictionary = {}   ## предмет → [когда искали, id героя, клетка дальней жилы]
static var _left: Dictionary = {}   ## предмет → [когда искали, клетка героя, клетка за фундаментом]
static var _from: Vector2i = Vector2i(-1, -1)   ## обход фундамента (around): откуда, куда, сколько
static var _goal: Vector2i = Vector2i(-1, -1)   ## фундаментов было в мире — и что вышло
static var _rects: int = -1
static var _step: Vector2i = Vector2i(-1, -1)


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


## Виденная жила руды item дальше SEE клеток, до которой быстрее дойти, чем докопаться до новой (−1, −1 —
## нет такой). Кристаллы у лагеря котик уже видел, а из Мурграда карточка звала его рыть новую шахту:
## «жилы — с глубины 63»; 250 секунд вниз, усталость, червь — и ни одного кристалла («Снег», сид 777,
## прогон от 24.12.2026, #1516). Мелкую руду не вспоминаем: до неё и так рукой подать.
static func far_vein(p, item: int) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	if not VEIN.has(item) or item == IDs.I.SAND or World.surface.is_empty() or p == null or not is_instance_valid(p):
		return best
	var at: Vector2i = World.world_to_cell(p.global_position)
	var now: int = maxi(0, at.y - _top(at.x))
	var left: int = depth_from(item, at.x) - now
	if left < SEE:
		return best
	var ms: int = Time.get_ticks_msec()
	var was: Array = _far.get(item, [])
	if not was.is_empty() and ms - int(was[0]) < EVERY_MS and int(was[1]) == p.get_instance_id() \
			and (was[2].x < 0 or World.get_tile_v(was[2]) == int(VEIN[item])):
		return was[2]
	var best_sec: float = float(left) * DIG_SEC
	for y in World.H:
		var row: PackedByteArray = World.tiles.slice(y * World.W, (y + 1) * World.W)
		var k: int = row.find(int(VEIN[item]))
		while k >= 0:
			var deep: int = maxi(0, y - _top(k))
			var sec: float = absi(k - at.x) * RUN_SEC + now * UP_SEC + deep * DIG_SEC
			if sec < best_sec and World.is_explored(Vector2i(k, y)) and Player.can_dig(Vector2i(k, y)) \
					and _open_above(k, y):
				best = Vector2i(k, y)
				best_sec = sec
			k = row.find(int(VEIN[item]), k + 1)
	_far[item] = [ms, p.get_instance_id(), best]
	return best


## От травы до клетки (x, y) нет фундамента: к жиле можно прокопать прямо сверху.
static func _open_above(x: int, y: int) -> bool:
	var top: int = _top(x)
	var line: Rect2i = Rect2i(x, mini(top, y), 1, absi(y - top) + 1)
	return Game.creative or not World.protected_rects.any(func(r: Rect2i) -> bool: return r.intersects(line))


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


## Куда стрелка за рудой item: виденная жила — ближняя или дальняя, — а с мостовой — ближайшее место, где уже можно копать.
static func aim_at(p, item: int) -> Vector2:
	var vein: Vector2 = seen_at(p, item)
	if vein != Vector2.INF or not VEIN.has(item) or p == null or not is_instance_valid(p):
		return vein
	var down: Vector2i = World.way_down(World.world_to_cell(p.global_position))
	if down.x >= 0:
		return World.cell_to_world(down)
	var far: Vector2i = far_vein(p, item)
	if far.x >= 0:
		var near: bool = absi(far.x - World.world_to_cell(p.global_position).x) <= OVER
		return World.cell_to_world(far if near else Vector2i(far.x, _top(far.x) - 1))
	var cell: Vector2i = _way_off(p, item)
	return World.cell_to_world(cell) if cell.x >= 0 else Vector2.INF


## Между котиком и глубиной руды item — фундамент Мурграда: клетка за его краем, откуда вниз уже
## можно (−1, −1 — фундамента под ним нет или край далеко). На улице карточка говорила «жилы —
## с глубины 9, ты на 0», котик копал мостовую и слышал «копать нельзя» («Снег», сид 777, прогон от
## 23.12.2026: 80 секунд на месте).
static func _way_off(p, item: int) -> Vector2i:
	var none: Vector2i = Vector2i(-1, -1)
	if Game.creative or World.surface.is_empty():
		return none
	var now: int = Time.get_ticks_msec()
	var at: Vector2i = World.world_to_cell(p.global_position)
	var was: Array = _left.get(item, [])
	if not was.is_empty() and now - int(was[0]) < EVERY_MS and was[1] == at:
		return was[2]
	var out: Vector2i = none
	if at.y - _top(at.x) < depth_from(item, at.x) and not _diggable(at.x, at.y, item):
		for step in range(1, EDGE + 1):
			for x: int in [at.x - step, at.x + step]:
				# Два столбца подряд: шахта у самого края упёрлась бы лапами в фундамент.
				if out.x < 0 and _open_from(x, at.y, item) and _open_from(x + signi(x - at.x), at.y, item):
					out = Vector2i(x, maxi(at.y, _top(x) - 1))
			if out.x >= 0:
				break
	_left[item] = [now, at, out]
	return out


## В столбце x копать можно от травы (или от высоты y, если котик уже под землёй), и он сухой.
static func _open_from(x: int, y: int, item: int) -> bool:
	if x < 1 or x >= World.W - 1:
		return false
	var top: int = _top(x)
	for c: Vector2i in [Vector2i(x, top - 1), Vector2i(x, top)]:
		if World.fluid_level(c) > 0 or World.get_tile_v(c) == IDs.T.LAVA:
			return false
	return _diggable(x, maxi(y, top), item)


## От клетки (x, y) вниз до глубины руды item нет ни фундамента, ни двора ярмарки.
static func _diggable(x: int, y: int, item: int) -> bool:
	var top: int = _top(x)
	var line: Rect2i = Rect2i(x, y, 1, maxi(1, top + depth_from(item, x) - y))
	for r: Rect2i in World.protected_rects:
		if r.intersects(line):
			return false
	return Game.fair.sites.site_at(Vector2i(x, top)) == 0


## Куда стрелке карточки вести из забоя from к цели goal, если между ними фундамент Мурграда: под ним —
## вбок к его краю, за краем — прямо вверх, на траву. Фундамента на пути нет — сама цель. С рудой
## из-под улицы карточка «Отнеси жителям» звала котика вверх, в мостовую: «копать нельзя» («Снег»,
## сид 777, прогон от 23.12.2026). На траве обход нужен только у самой мостовой, что стоит над
## обрывом стеной: стрелка вверх, а не сквозь неё.
static func around(from: Vector2i, goal: Vector2i) -> Vector2i:
	if Game.creative or World.surface.is_empty() or goal.y >= from.y:
		return goal
	if from == _from and goal == _goal and World.protected_rects.size() == _rects:
		return _step
	_from = from
	_goal = goal
	_rects = World.protected_rects.size()
	_step = _round(from, goal)
	return _step


static func _round(from: Vector2i, goal: Vector2i) -> Vector2i:
	var walls: Array[Rect2] = []
	for r: Rect2i in World.protected_rects:
		# Остров в небе — не стена: к нему свой путь, по лиане.
		if r.position.y < from.y and r.end.y > goal.y and r.end.y >= _top(r.get_center().x):
			walls.append(Rect2(r))
	if not _walled(walls, from, goal):
		return goal
	var top: int = _top(from.x)
	# Смотрим до высоты цели: фундамент улицы — плита в три клетки, и у стены под ней простой камень —
	# карточка звала прямо в него («Снег», сид 777: котик с медью топтался у стены до конца прогона).
	if from.y <= top and _free_up(walls, from.x + signi(goal.x - from.x), from.y, goal.y):
		return goal
	var burrow: Rect2i = World.village_burrow
	if burrow.has_area():   # из норы ведём к её колодцу, а не в стену перед ним
		walls.append(Rect2(burrow.end.x - 3, burrow.position.y - 9, 1, 3))
	if _free_up(walls, from.x, from.y, goal.y):
		return Vector2i(from.x, maxi(goal.y, top - 1) if top <= from.y else goal.y)
	var best: Vector2i = goal
	var best_d: int = 1 << 30
	for side: int in [-1, 1]:
		for step in range(1, 2 * EDGE):
			var x: int = from.x + side * step
			if x < 1 or x >= World.W - 1:
				break
			if _free_up(walls, x, from.y, goal.y) and _free_up(walls, x + side, from.y, goal.y):
				if step + absi(goal.x - x) < best_d:
					best_d = step + absi(goal.x - x)
					best = Vector2i(x, from.y)
				break
	return best


## В столбце x между рядами y и up (он выше) фундамента нет.
static func _free_up(walls: Array[Rect2], x: int, y: int, up: int) -> bool:
	var line: Rect2 = Rect2(x, up, 1, y - up + 1)
	return walls.all(func(r: Rect2) -> bool: return not r.intersects(line))


## С какой глубины под травой встречается руда item в столбце x.
static func depth_from(item: int, x: int) -> int:
	if item == IDs.I.SAND:
		return SAND_DEPTH.x
	var top: int = _top(x)
	return int(ceil(float(World.REGROW_DEPTH.get(VEIN.get(item, -1), 0.0)) * float(World.H - top)))


static func _top(x: int) -> int:
	return World.surface[clampi(x, 0, World.W - 1)] if not World.surface.is_empty() else 0


## Слова строки под целью: где искать руду item ("" — не руда).
static func words(p, item: int) -> String:
	if not VEIN.has(item) or p == null or not is_instance_valid(p):
		return ""
	var at: Vector2i = World.world_to_cell(p.global_position)
	if World.way_down(at).x >= 0:   # на острове «жилы — с глубины 8, ты на 0», а под лапами — обрыв
		return Tr.s("вниз по лиане — жилы под землёй")
	if seen_at(p, item) != Vector2.INF:
		return Tr.s("песок уже виден — иди по стрелке") if item == IDs.I.SAND else Tr.s("жила уже видна — иди по стрелке")
	if far_vein(p, item).x >= 0:
		return Tr.s("знакомая жила — иди по стрелке")
	var from: int = depth_from(item, at.x)
	var now: int = maxi(0, at.y - _top(at.x))
	if now >= from and (item != IDs.I.SAND or now <= SAND_DEPTH.y):
		return Tr.s("глубина подходит — копай вбок")
	if _way_off(p, item).x >= 0:
		return Tr.s("здесь копать нельзя — иди по стрелке")
	if item == IDs.I.SAND:
		return Tr.s("карманы — у лагеря, на глубине %d–%d, ты на %d") % [SAND_DEPTH.x, SAND_DEPTH.y, now]
	return Tr.s("жилы — с глубины %d, ты на %d") % [from, now]
