class_name WorkerPath
extends RefCounted
## Дорога работника по клеткам мира (docs/workers.md § «Как ходит работник»).
##
## Раньше место вело котика к цели по прямой, а стены на пути он проходил «дымовым шагом» —
## «ходит сквозь стену, зачем — непонятно: заколдованным он ходил нормально» (плейтест,
## декабрь 2026). Теперь у ходки есть дорога: по полу, вверх и вниз по стене (коты лазают),
## прыжком на уступ не выше HOP клеток, через дверь, вплавь. Дорога нужна и рисунку (котик
## идёт по ней, а не сквозь камень), и счёту: ходка длится по её длине. Дороги нет — место
## замуровано, — остаётся дымовой шаг.
##
## Ходы обратимы (на уступ прыгают и с него же спрыгивают), поэтому обратно котик идёт той же
## дорогой. Считают и хост, и клиент — мир у них один, дорога выходит одинаковой.

## На уступ работник запрыгивает не выше стольких клеток (ниндзя прыгает почти на четыре).
const HOP: int = 3
## Поиск идёт в прямоугольнике от места до цели с таким запасом вокруг, клеток.
const MARGIN: int = 12
## Больше стольких клеток поиск не перебирает: дороги нет.
const BUDGET: int = 2400

const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 1)]


## Пройдёт ли работник сквозь клетку: воздух, вода, постройка, дверь домика (её он откроет).
## Дверь на луче — замок: закрытая не пускает и работника. Лава — нет.
static func passable(c: Vector2i) -> bool:
	var t: int = World.get_tile_v(c)
	if t == IDs.T.DOOR:
		return true
	if t == IDs.T.LAVA:
		return false
	return not DB.tile_solid(t)


## Стоит ли работник в клетке на полу.
static func stands(c: Vector2i) -> bool:
	return passable(c) and DB.tile_solid(World.get_tile(c.x, c.y + 1))


## Может ли работник быть в клетке: на полу, на стене (сбоку твёрдая клетка) или в воде.
static func holds(c: Vector2i) -> bool:
	if not passable(c):
		return false
	if DB.tile_solid(World.get_tile(c.x, c.y + 1)) or DB.is_liquid(World.get_tile_v(c)):
		return true
	return DB.tile_solid(World.get_tile(c.x - 1, c.y)) or DB.tile_solid(World.get_tile(c.x + 1, c.y))


## Куда можно шагнуть из клетки c: соседи по сторонам, уступы выше и ниже. Каждый ход есть
## и в обратную сторону.
static func steps(c: Vector2i) -> Array:
	var out: Array = []
	for d in SIDES:
		if holds(c + d):
			out.append(c + d)
	for side in [-1, 1]:
		# Со стены — на её верх: подтянулся и встал на край (над головой свободно).
		var top: Vector2i = Vector2i(c.x + side, c.y - 1)
		if passable(Vector2i(c.x, c.y - 1)) and stands(top):
			out.append(top)
	if not stands(c):
		return out
	for side in [-1, 1]:
		# С края — на стену под ним: тот же ход обратно.
		var under: Vector2i = Vector2i(c.x + side, c.y + 1)
		if passable(Vector2i(c.x + side, c.y)) and holds(under):
			out.append(under)
	for side in [-1, 1]:
		# Вверх на уступ: над головой свободно, уступ сбоку.
		for k in range(1, HOP + 1):
			if not passable(Vector2i(c.x, c.y - k)):
				break
			var up: Vector2i = Vector2i(c.x + side, c.y - k)
			if stands(up):
				out.append(up)
		# Вниз с уступа: шаг вбок и не глубже HOP клеток до пола.
		if not passable(Vector2i(c.x + side, c.y)):
			continue
		for k in range(1, HOP + 1):
			var down: Vector2i = Vector2i(c.x + side, c.y + k)
			if not passable(down):
				break
			if stands(down):
				out.append(down)
				break
	return out


## Дорога от клетки from до клетки to: клетки по порядку, обе включительно. Цель, в которой
## не встать (сама твёрдая или висит в воздухе), считается достигнутой с соседней клетки.
## Пусто — дороги нет.
static func find(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var none: Array[Vector2i] = []
	if from == to:
		return [from]
	if not holds(from):
		return none
	var exact: bool = holds(to)
	var x0: int = mini(from.x, to.x) - MARGIN
	var x1: int = maxi(from.x, to.x) + MARGIN
	var y0: int = mini(from.y, to.y) - MARGIN
	var y1: int = maxi(from.y, to.y) + MARGIN
	var came: Dictionary = {from: from}
	var queue: Array[Vector2i] = [from]
	var head: int = 0
	var goal: Vector2i = Vector2i(-1, -1)
	while head < queue.size() and head < BUDGET:
		var c: Vector2i = queue[head]
		head += 1
		if c == to or (not exact and absi(c.x - to.x) <= 1 and absi(c.y - to.y) <= 1):
			goal = c
			break
		for n in steps(c):
			var nc: Vector2i = n
			if came.has(nc) or nc.x < x0 or nc.x > x1 or nc.y < y0 or nc.y > y1:
				continue
			came[nc] = c
			queue.append(nc)
	if goal.x < 0:
		return none
	var path: Array[Vector2i] = [goal]
	while path[path.size() - 1] != from:
		path.append(came[path[path.size() - 1]])
	path.reverse()
	return path
