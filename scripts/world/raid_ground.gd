class_name RaidGround
extends RefCounted
## Откуда приходит тень налёта и какой дорогой идёт (ADR-006 § 4, #316). Вход стоит снаружи, и от него
## есть пеший путь к постройке. Закрыто всё — место у наружной стены: тень дойдёт до дома и уйдёт ни
## с чем.
##
## Раньше выбор узнавал только панели и только комнату 3×1: в доме из досок, в каменном доме и в норе
## тень появлялась прямо у сундука, и запертая дверь не спасала (замер, декабрь 2026, #1516;
## сценарий raid_house).
##
## Живёт один выбор: просветы столбцов и комнаты здесь запоминаются, а стены и двери игрок меняет.

const NOWHERE: Vector2i = Vector2i(-1, -1)
## Обход — не дальше стольких клеток от постройки: вбок, вверх (ствол шахты) и вниз.
const SPAN_X: int = 30
const SPAN_UP: int = 40
const SPAN_DOWN: int = 20
## На столько клеток вверх тень запрыгивает (43 px); вниз спрыгивает с любой высоты.
const JUMP: int = 2
## Комната больше этого — уже пещера, клеток.
const ROOM_MAX: int = 1200
## Перепад выше этого — уже шахта: дальше ищем просто ближний вход, клеток.
const STEEP: int = 8
## Под крышей тень не появляется ближе стольких шагов от постройки.
const ROOFED_STEPS: int = 8
## Толщина стены, за которой ещё ищем место снаружи, и сколько от неё вниз до земли, клеток.
const WALL_MAX: int = 3
const DROP_MAX: int = 8
## Не нашли входа к постройке — не ищем и к соседним в той же комнате: до стольких клеток от неё.
const SAME_ROOM: int = 12

enum Place { ROOM, YARD, CAVE }

const _SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const _DOORS: Array[int] = [IDs.T.DOOR, IDs.T.DOOR_OPEN, IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR_OPEN,
		IDs.T.AIRLOCK, IDs.T.AIRLOCK_OPEN]

var _walls: PackedByteArray = World.phantom_walls()   # тайл → стена ли
var _roofs: Dictionary = {}    # столбец → первая твёрдая клетка сверху
var _gaps: Dictionary = {}     # столбец → просветы в окне: Vector2i(верхняя клетка, клетка над полом)
var _places: Dictionary = {}   # клетка → Place
var _shut: Dictionary = {}     # клетки, до которых снаружи дороги нет
var _from_y: int = 0
var _to_y: int = 0
var _far: bool = false         # обход ушёл за окно: вокруг не комната
var _tall: bool = false        # ствол уходит выше окна
var _next: Dictionary = {}     # клетка → куда с неё шагнуть к постройке


## Вход: клетка снаружи, от которой тень дойдёт до постройки target. Под небом лучше, чем под крышей;
## ближе лучше, но не вплотную. Прошлый вход checked не повторяет, если есть другая сторона.
## Дороги снаружи нет — NOWHERE.
func entrance(target: Vector2i, checked: Vector2i) -> Vector2i:
	if _shut.has(target):
		return NOWHERE
	var steps: Dictionary = _walk_back(target)
	var best: Vector2i = _nearest(target, checked, steps)
	if best == NOWHERE and _tall:
		# На дне узкого ствола встать негде: ищем его край, на какой бы высоте он ни был.
		steps = _walk_back(target, NOWHERE, target.y)
		best = _nearest(target, checked, steps)
	if best == NOWHERE:
		for cell: Vector2i in steps:
			var gap: Vector2i = (cell - target).abs()
			if maxi(gap.x, gap.y) <= SAME_ROOM:
				_shut[cell] = true
	return best


## Лучшая клетка обхода, где тень может выйти.
func _nearest(target: Vector2i, checked: Vector2i, steps: Dictionary) -> Vector2i:
	var best: Vector2i = NOWHERE
	var best_key: Vector4i = Vector4i.ZERO
	for cell: Vector2i in steps:
		var gap: Vector2i = (cell - target).abs()
		# На той же высоте вход лучше: по ступенькам и обрывам тень доходит не всегда.
		var rank: int = maxi(gap.x + gap.y, int(steps[cell])) + mini(gap.y, STEEP) * 8
		var worse: int = (2 if _same_way(cell, checked, target) else 0) + (0 if under_sky(cell) else 1)
		var key: Vector4i = Vector4i(worse, rank, cell.y, cell.x)
		# Годится ли клетка, узнаём последним: обойти пещеру вокруг неё дороже всего остального.
		if (best == NOWHERE or key < best_key) and _fits(cell, target, steps):
			best = cell
			best_key = key
	return best


## Откуда крадётся лазутчик соседа (FairSpy): под небом, в SPY_STEPS шагах от постройки, лучше со
## стороны toward (−1 запад, 1 восток) и не рядом с героями (busy). Дороги с улицы нет — NOWHERE.
func outpost(target: Vector2i, toward: int, busy: Array) -> Vector2i:
	var steps: Dictionary = _walk_back(target)
	var best: Vector2i = NOWHERE
	var best_key: Vector4i = Vector4i.ZERO
	for cell: Vector2i in steps:
		var far: int = int(steps[cell])
		# Обход помнит и клетки, с которых тень падает: лазутчик выходит с земли, а не с неба.
		if far < Balance.SPY_STEPS_MIN or far > Balance.SPY_STEPS_MAX or not under_sky(cell) \
				or not World.is_phantom_solid_cell(cell + Vector2i.DOWN):
			continue
		var other: int = 0 if toward == 0 or signi(cell.x - target.x) == toward else 1
		# С крыши и с настила соседа он тоже дойдёт, но прыгать с высоты ему незачем: земля лучше.
		var drop: int = maxi(0, absi(cell.y - target.y) - DROP_MAX / 2)
		var key: Vector4i = Vector4i(other, absi(far - Balance.SPY_STEPS) + drop, cell.y, cell.x)
		if best != NOWHERE and key >= best_key:
			continue
		if busy.any(func(at: Vector2i) -> bool: return maxi(absi(at.x - cell.x), absi(at.y - cell.y)) < Balance.SPY_HERO_GAP):
			continue
		if _fits(cell, target, steps):
			best = cell
			best_key = key
	return best


## Доходит ли тень снаружи от cell до target.
func leads(cell: Vector2i, target: Vector2i) -> bool:
	var steps: Dictionary = _walk_back(target, NOWHERE, _high(cell, target))
	return steps.has(cell) and _fits(cell, target, steps)


## Дорога тени от from до постройки — та, по которой выбран вход. Пусто — дороги нет. Обрыв записан
## клетка за клеткой: к далёкому полу внизу тень подходила бы к краю ползком.
func route(from: Vector2i, target: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var steps: Dictionary = _walk_back(target, from, _high(from, target))
	if not steps.has(from):
		from = _down(from, SPAN_DOWN)   # тень в воздухе: дорога начнётся там, куда упадёт
		if not steps.has(from):
			return out
	while from != target:
		out.append(from)
		var next: Vector2i = _next[from]
		for y in range(from.y, next.y):
			out.append(Vector2i(next.x, y))
		from = next
	out.append(target)
	return out


## Близко ли к постройке: дальше route дороги не знает. Сверху — с любой высоты.
static func near(from: Vector2i, target: Vector2i) -> bool:
	return absi(from.x - target.x) <= SPAN_X and from.y - target.y <= SPAN_DOWN


## Вход к началу налёта. За время предупреждения двери и стены меняются: прежний вход, если дорога
## осталась; иначе другой к той же постройке. Закрылись совсем — тень остаётся снаружи, где была.
func again(was: Vector2i, target: Vector2i, checked: Vector2i) -> Vector2i:
	if was != NOWHERE and leads(was, target):
		return was
	var other: Vector2i = entrance(target, checked)
	if other != NOWHERE:
		return other
	if was != NOWHERE and _stands(was) and outside(was):
		return was
	return at_wall(target, checked)


## Всё закрыто: место у наружной стены, лучше у двери. Над норой — на земле над ней.
func at_wall(target: Vector2i, checked: Vector2i) -> Vector2i:
	var steps: Dictionary = _walk_back(target)
	var best: Vector2i = NOWHERE
	var best_key: Vector4i = Vector4i.ZERO
	for cell: Vector2i in steps:
		for side: int in [-1, 1]:
			var beyond: Vector2i = cell + Vector2i(side, 0)
			var door: bool = false
			for _i in WALL_MAX:
				if not _wall(beyond):
					break
				door = door or _door(beyond)
				beyond.x += side
			var spot: Vector2i = _down(beyond, DROP_MAX)
			if spot == NOWHERE or steps.has(spot) or _door(spot):
				continue
			var gap: Vector2i = (spot - target).abs()
			var worse: int = (4 if _same_way(spot, checked, target) else 0) \
					+ (0 if under_sky(spot) else 2) + (0 if door else 1)
			var key: Vector4i = Vector4i(worse, gap.x + gap.y, spot.y, spot.x)
			if (best == NOWHERE or key < best_key) and outside(spot):
				best = spot
				best_key = key
	return best if best != NOWHERE else _above(target, steps)


## Сторона cell от from: восток и запад важнее высоты.
static func side_of(cell: Vector2i, from: Vector2i) -> Vector2i:
	var way: Vector2i = cell - from
	if absi(way.x) >= absi(way.y):
		return Vector2i.RIGHT if way.x >= 0 else Vector2i.LEFT
	return Vector2i.DOWN if way.y >= 0 else Vector2i.UP


## Нет крыши: выше в этом столбце ни одной стены.
func under_sky(cell: Vector2i) -> bool:
	return cell.y < _roof(cell.x)


## Первая стена столбца сверху.
func _roof(x: int) -> int:
	if not _roofs.has(x):
		var y: int = 0
		while y < World.H and _walls[World.get_tile(x, y)] == 0:
			y += 1
		_roofs[x] = y
	return _roofs[x]


func outside(cell: Vector2i) -> bool:
	return under_sky(cell) or _place(cell) != Place.ROOM


func _fits(cell: Vector2i, target: Vector2i, steps: Dictionary) -> bool:
	if _door(cell) or not _stands(cell) or absi(cell.x - target.x) + absi(cell.y - target.y) < 2:
		return false
	if under_sky(cell):
		return true
	if int(steps[cell]) < ROOFED_STEPS:
		return false
	# Пеший обход из пещеры выходит не всегда: двор на уступе снизу не достать. Тень появляется
	# на том же уступе.
	var place: Place = _place(cell)
	return place == Place.CAVE or (_far and place == Place.YARD)


func _same_way(cell: Vector2i, checked: Vector2i, target: Vector2i) -> bool:
	if checked == NOWHERE:
		return false
	if absi(cell.x - checked.x) + absi(cell.y - checked.y) <= 2:
		return true
	return side_of(cell, target) == side_of(checked, target)


## Клетки, от которых тень дойдёт до постройки, и сколько до неё шагов: обход назад, от постройки
## наружу; дошёл до клетки upto — хватит. Ходит тень по полу, запрыгивает на JUMP клеток, спрыгивает с
## любой высоты. high — на сколько клеток вверх смотреть.
func _walk_back(target: Vector2i, upto: Vector2i = NOWHERE, high: int = SPAN_UP) -> Dictionary:
	_far = false
	_tall = false
	_gaps.clear()
	_next.clear()
	_from_y = target.y - high
	_to_y = target.y + SPAN_DOWN
	var steps: Dictionary = {target: 0}
	# Клетка и верх просвета над ней.
	var lid: int = _lid(target)
	var queue: Array[Vector3i] = [Vector3i(target.x, target.y, lid)]
	# Постройка висит: до неё допрыгивают с пола под ней.
	var low: Vector2i = _down(target, JUMP)
	if low != NOWHERE and low != target:
		steps[low] = 1
		_next[low] = target
		queue.append(Vector3i(low.x, low.y, lid))
	var at: int = 0
	while at < queue.size() and not steps.has(upto):
		var cell: Vector2i = Vector2i(queue[at].x, queue[at].y)
		lid = queue[at].z
		at += 1
		# Ствол выше окна — ход наверх, до которого обход не достал.
		if lid == _from_y and _from_y > 0:
			_tall = true
			_far = _far or not under_sky(cell)
		for side: int in [-1, 1]:
			for gap: Vector2i in _gaps_of(cell.x + side):
				var from: Vector2i = Vector2i(cell.x + side, gap.y)
				# Сверху спрыгивает, если свободно над cell; снизу запрыгивает, если свободно над from.
				var way: bool = from.y >= lid if from.y < cell.y else from.y - cell.y <= JUMP and gap.x <= cell.y
				if not way or steps.has(from):
					continue
				if absi(from.x - target.x) > SPAN_X:
					_far = true
					continue
				steps[from] = int(steps[cell]) + 1
				_next[from] = cell
				queue.append(Vector3i(from.x, from.y, gap.x))
	return steps


## Просветы столбца сверху вниз — только с полом.
func _gaps_of(x: int) -> Array[Vector2i]:
	if _gaps.has(x):
		return _gaps[x]
	var out: Array[Vector2i] = []
	var roof: int = _roof(x)   # выше неё — небо; ноль — край мира, там не стоят
	var top: int = _from_y if roof > maxi(_from_y, 0) else _to_y + 2
	for y in range(maxi(_from_y, roof), _to_y + 2):
		if _walls[World.get_tile(x, y)] == 0:
			top = mini(top, y)
		elif top < y:
			out.append(Vector2i(top, y - 1))
			top = _to_y + 2
	_gaps[x] = out
	return out


## Докуда вверх смотреть, чтобы увидеть cell: выше окна — уже до самого неба.
static func _high(cell: Vector2i, target: Vector2i) -> int:
	return SPAN_UP if target.y - cell.y <= SPAN_UP else target.y


## Верхняя свободная клетка над cell.
func _lid(cell: Vector2i) -> int:
	var y: int = cell.y
	while y > _from_y and not _wall(Vector2i(cell.x, y - 1)):
		y -= 1
	return y


## Где клетка под крышей: в комнате, у выхода под небо или в пещере. Под небом заливка не идёт:
## иначе дом с дыркой в крыше считался бы пещерой.
func _place(cell: Vector2i) -> Place:
	if _places.has(cell):
		return _places[cell]
	var place: Place = Place.ROOM
	var seen: Dictionary = {cell: true}
	var queue: Array[Vector2i] = [cell]
	var at: int = 0
	while at < queue.size():
		var here: Vector2i = queue[at]
		at += 1
		if _places.has(here):
			place = _places[here]
			break
		if at > ROOM_MAX:
			place = Place.CAVE
			break
		for way: Vector2i in _SIDES:
			var next: Vector2i = here + way
			if seen.has(next):
				continue
			seen[next] = true
			var tile: int = World.get_tile(next.x, next.y)
			# Дверь делит комнату и двор и открытой.
			if _walls[tile] != 0 or tile in _DOORS:
				continue
			if next.y < _roof(next.x):
				place = Place.YARD
			else:
				queue.append(next)
	for here: Vector2i in queue:
		_places[here] = place
	return place


## Ближайшее место снаружи, до которого от постройки не достать и сквозь стену: земля над норой.
## Туда, откуда дорога есть (steps), тень не ставим: вход там уже не подошёл — слишком близко.
func _above(target: Vector2i, steps: Dictionary) -> Vector2i:
	_from_y = 0
	_gaps.clear()
	for dx in SPAN_X + 1:
		for side: int in [1, -1]:
			var best: Vector2i = NOWHERE
			for gap: Vector2i in _gaps_of(target.x + dx * side):
				var spot: Vector2i = Vector2i(target.x + dx * side, gap.y)
				var nearer: bool = best == NOWHERE or absi(spot.y - target.y) < absi(best.y - target.y)
				if nearer and not steps.has(spot) and not _door(spot) and outside(spot):
					best = spot
			if best != NOWHERE:
				return best
	return NOWHERE


## Клетка над полом не ниже чем на limit клеток под cell; NOWHERE — внутри стены или пола нет.
func _down(cell: Vector2i, limit: int) -> Vector2i:
	for dy in limit + 1:
		var here: Vector2i = cell + Vector2i(0, dy)
		if _wall(here):
			return NOWHERE
		if _wall(here + Vector2i.DOWN):
			return here
	return NOWHERE


func _stands(cell: Vector2i) -> bool:
	return not _wall(cell) and _wall(cell + Vector2i.DOWN)


## Стена для тени: закрытая дверь и шлюз — тоже.
func _wall(cell: Vector2i) -> bool:
	return _walls[World.get_tile(cell.x, cell.y)] != 0


func _door(cell: Vector2i) -> bool:
	return World.get_tile_v(cell) in _DOORS
