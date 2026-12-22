class_name FarmLinks
extends Node2D
## Видно, что с чем связано (ADR-007, § 3.3, этап 0, #1288). Управлять хозяйством можно только
## расстановкой, а расстояний не видно (ADR-007, § 1): сундук в семи клетках от верстака мастер
## «не видит», и узнать это можно было только из подсказки. Курсор задержался на постройке
## хозяйства (на телефоне — последнее касание мира, как у зоны копилки) — на экране:
##
##   * рамка «рядом»: квадрат WORK_CHEST_CELLS клеток вокруг постройки — в нём она ищет сундуки
##     (у норы червя — PET_LINK_CELLS); у корзины и пенька — ещё и рамка деревьев;
##   * линии к сундукам, с которыми она работает: стрелка к постройке — отсюда берёт, стрелка к
##     сундуку — сюда кладёт. У тележки — сундук за спиной и цель впереди по прямой;
##   * курсор на сундуке или ящике — линии ко всем постройкам, что берут из него или кладут в него;
##   * постройка хозяйства в лапе — то же ещё до постановки, у призрака: кого он достанет. Сундук в
##     лапе, а рядом никого — рамка ближнего места без сундука: ставь внутрь неё (plan_links).
##
## Связи считаются по клеткам построек и сундуков — тем же правилом, что у самих построек
## (Workplace.chests, WorkBench.stores, Stall._stores, MailPad.stores, WormBurrow.linked_box…),
## а мир есть и у клиента: сеть не нужна. Узел лежит в корне вьюпорта, как BuildFx: его
## трансформ — трансформ камеры.

## Курсор стоит на постройке столько секунд — и связи видны (как зона копилки, FishPail.ZONE_DWELL).
const DWELL: float = 0.25
## Ушёл с постройки — связи видны ещё столько секунд (на телефоне — дольше: палец закрывал экран).
const LINGER: float = 1.5
const LINGER_TOUCH: float = 3.0
## Пока связи видны, они пересчитываются раз в столько секунд: поставили сундук — линия появилась.
const REFRESH: float = 0.5
## Курсор на сундуке: постройки, что с ним работают, ищем в квадрате стольких клеток (дальше
## всех достаёт тележка).
const SCAN: int = Balance.CART_REACH
## Линии «берёт» и «кладёт» к одному сундуку расходятся на столько px — видны обе.
const SPLIT_PX: float = 2.0
const C_REACH: Color = Color(1.0, 0.95, 0.8)
const C_TREES: Color = Color(0.55, 1.0, 0.55)
const C_TAKE: Color = Color(0.5, 0.85, 1.0)
const C_PUT: Color = Color(1.0, 0.72, 0.35)
const C_SHADE: Color = Color(0.08, 0.06, 0.1, 0.6)
const NONE: Vector2i = Vector2i(-99999, -99999)
## Сундук в лапе и рядом никого: место, которому он нужен, ищем не дальше стольких клеток.
const PLAN_FAR: int = 24
## Постройки, чьи будущие связи видны ещё в лапе (вид — как в DB.item_place).
const PLAN_KINDS: Array[String] = ["Chest", "OrderBox", "Basket", "Lumber", "Bench", "Stall", "Mail", "Oven"]

var player = null   ## Player без типа — цикл зависимостей

## Что нарисовано: {"at": клетка постройки, "frames": [[клетка, клеток, цвет]], "lines": [[из клетки,
## в клетку, цвет]]} — стрелка на конце «в». Пусто — ничего.
var drawn: Dictionary = {}
## Постройка под курсором и сколько секунд он на ней; чьи связи держатся после ухода курсора и
## сколько ещё; чьи связи видны сейчас.
var _cell: Vector2i = NONE
var _hover: float = 0.0
var _last: Vector2i = NONE
var _left: float = 0.0
var _shown: Vector2i = NONE
var _refresh_t: float = 0.0
var _sig: int = 0
## Что в лапе и над какой клеткой: [клетка, вид постройки] ([] — ставить нечего).
var _plan: Array = []


func _ready() -> void:
	z_index = 38   # под призраком стройки (BuildFx, 39), над постройками и работниками
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	var plan: Array = _planned()
	var want: Vector2i = plan[0] if not plan.is_empty() else _wanted(delta)
	if want != _shown or plan != _plan:
		_shown = want
		_plan = plan
		_refresh_t = 0.0
	if _shown == NONE:
		if not drawn.is_empty():
			drawn = {}
			_sig = 0
			queue_redraw()
		return
	_refresh_t -= delta
	if _refresh_t > 0.0:
		return
	_refresh_t = REFRESH
	var d: Dictionary = links_at(_shown) if _plan.is_empty() else plan_links(_shown, String(_plan[1]), player)
	var s: int = hash(d)
	if s != _sig:
		_sig = s
		drawn = d
		queue_redraw()


## Есть ли кому и что показывать: герой жив, мир перед ним, окон поверх нет.
func _off() -> bool:
	return player == null or not is_instance_valid(player) or bool(player.get("dead")) or get_tree().paused \
			or UI.blocking() or Game.state != Game.State.PLAYING or Game.editing


## Постройка хозяйства в лапе и свободная клетка под курсором: [клетка, вид постройки]. На телефоне
## призрака нет (тап ставит сразу, BuildFx) — нет и этого.
func _planned() -> Array:
	if UI.touch_on or _off():
		return []
	var stack = player.inv.selected_stack()
	if stack == null or stack.is_empty():
		return []
	var place: String = DB.item_place(stack.id)
	if not place.begins_with("machine:") or not PLAN_KINDS.has(place.trim_prefix("machine:")):
		return []
	var c: Vector2i = player.get("building_cell")
	if World.machines.has(c) or World.get_tile_v(c) != IDs.T.AIR:
		return []
	return [c, place.trim_prefix("machine:")]


## Чьи связи показать: клетка постройки или NONE. Курсор (на телефоне — последнее касание мира,
## Player.building_cell) стоит на постройке хозяйства DWELL секунд — её; ушёл — ещё LINGER.
func _wanted(delta: float) -> Vector2i:
	if _off():
		_hover = 0.0
		_left = 0.0
		_cell = NONE
		return NONE
	var c: Vector2i = player.get("building_cell")
	if shows(World.machines.get(c)):
		if c != _cell:
			_cell = c
			_hover = 0.0
		_hover += delta
		if _hover >= DWELL:
			_last = c
			_left = LINGER_TOUCH if UI.touch_on else LINGER
			return c
	else:
		_cell = NONE
		_hover = 0.0
	_left = maxf(0.0, _left - delta)
	if _left > 0.0 and shows(World.machines.get(_last)):
		return _last
	return NONE


## Показывает ли связи постройка m: сундук или постройка хозяйства (links_of). Только по виду —
## каждый кадр, пока курсор на постройке, сами связи не считаем.
static func shows(m) -> bool:
	if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
		return false
	return m is Chest or m is WorkCart or m is WorkBench or m is WorkBasket or m is WorkLumber or m is Stall \
			or m is MailPad or m is Oven or m is WormBurrow


## Связи постройки m: {"take": [откуда берёт], "put": [куда кладёт], "reach": рамка «рядом» в
## клетках (0 — без рамки), "trees": рамка деревьев (0 — нет)}. {} — m не из хозяйства.
static func links_of(m) -> Dictionary:
	if m == null or not is_instance_valid(m):
		return {}
	var near: int = Balance.WORK_CHEST_CELLS
	if m is WorkCart:
		# Тележка: сундук вплотную за спиной — цель впереди по прямой (CART_REACH). Рамки нет.
		var cart: WorkCart = m
		var src: Chest = cart.source()
		var dst = cart.target()
		return {"take": [src] if src != null else [], "put": [dst] if dst != null else [], "reach": 0, "trees": 0}
	if m is WorkBench:
		# Мастер берёт припасы из сундуков и ящиков червя, готовое кладёт в сундуки и ящики заказа.
		var bench: WorkBench = m
		return {"take": bench.stores(), "put": bench.chests(), "reach": near, "trees": 0}
	if m is WorkBasket:
		return {"take": [], "put": (m as Workplace).chests(), "reach": near, "trees": Balance.BASKET_REACH}
	if m is WorkLumber:
		return {"take": [], "put": (m as Workplace).chests(), "reach": near, "trees": Balance.LUMBER_REACH}
	if m is Stall:
		return {"take": (m as Stall)._stores(), "put": [], "reach": near, "trees": 0}
	if m is MailPad:
		return {"take": (m as MailPad).stores(), "put": [], "reach": near, "trees": 0}
	if m is Oven:
		return {"take": [], "put": oven_chests(m as Oven), "reach": near, "trees": 0}
	if m is WormBurrow:
		# Червь ест из кормушки и носит груз в ящик червя — ближние, не дальше PET_LINK_CELLS.
		var burrow: WormBurrow = m
		var feeder: WormFeeder = burrow.linked_feeder()
		var box: RequestBox = burrow.linked_box()
		return {"take": [feeder] if feeder != null else [], "put": [box] if box != null else [],
				"reach": Balance.PET_LINK_CELLS, "trees": 0}
	return {}


## Сундуки, в которые печка кладёт выпечку (Oven._finish): рядом, кроме сундука соседа по миру и
## чужого, пока того, кто поставил печку, нет в мире.
static func oven_chests(oven: Oven) -> Array:
	var out: Array = []
	for m in Workplace.chests_near(oven.cell):
		if (m as Chest).neighbour() == null and not NetLapse.stranger_to(oven, m):
			out.append(m)
	return out


## Что нарисовать для постройки в клетке c (см. drawn). Сундук — линии ко всем постройкам рядом,
## что с ним работают (и рамка «рядом», если они есть); постройка — её рамки и линии.
static func links_at(c: Vector2i) -> Dictionary:
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m):
		return {}
	if m is Chest:
		return _chest_links(m as Chest)
	var l: Dictionary = links_of(m)
	if l.is_empty():
		return {}
	var frames: Array = []
	if int(l["reach"]) > 0:
		frames.append([c, int(l["reach"]), C_REACH])
	if int(l["trees"]) > 0 and int(l["trees"]) != int(l["reach"]):
		frames.append([c, int(l["trees"]), C_TREES])
	var lines: Array = []
	for x in l["take"]:
		lines.append([(x as MachineBase).cell, c, C_TAKE])
	for x in l["put"]:
		lines.append([c, (x as MachineBase).cell, C_PUT])
	return {"at": c, "frames": frames, "lines": lines}


## Курсор на сундуке: кто рядом берёт из него (стрелка к постройке) и кто кладёт в него (к сундуку).
static func _chest_links(chest: Chest) -> Dictionary:
	var lines: Array = []
	for dy in range(-SCAN, SCAN + 1):
		for dx in range(-SCAN, SCAN + 1):
			var m = World.machines.get(chest.cell + Vector2i(dx, dy))
			if m == null or m == chest or not is_instance_valid(m) or m is Chest:
				continue
			var l: Dictionary = links_of(m)
			if l.is_empty():
				continue
			if (l["take"] as Array).has(chest):
				lines.append([chest.cell, (m as MachineBase).cell, C_TAKE])
			if (l["put"] as Array).has(chest):
				lines.append([(m as MachineBase).cell, chest.cell, C_PUT])
	if lines.is_empty():
		return {}
	return {"at": chest.cell, "frames": [[chest.cell, Balance.WORK_CHEST_CELLS, C_REACH]], "lines": lines}


## Что нарисовать для постройки вида kind, пока она в лапе героя над клеткой c (см. drawn): с кем
## она будет работать, если поставить её сюда.
static func plan_links(c: Vector2i, kind: String, hero) -> Dictionary:
	var near: int = Balance.WORK_CHEST_CELLS
	var frames: Array = [[c, near, C_REACH]]
	var lines: Array = []
	if kind == "Chest" or kind == "OrderBox":
		for dy in range(-near, near + 1):
			for dx in range(-near, near + 1):
				var m = World.machines.get(c + Vector2i(dx, dy))
				if not _my_place(m, hero):
					continue
				var at: Vector2i = (m as MachineBase).cell
				if m is Stall or m is MailPad or m is WorkBench:
					lines.append([c, at, C_TAKE])
				if m is WorkBasket or m is WorkLumber or m is WorkBench or m is Oven:
					lines.append([at, c, C_PUT])
		if lines.is_empty():
			var far: Vector2i = _needy_place(c, kind, hero)
			if far != NONE:
				frames.append([far, near, C_PUT])
		return {"at": c, "frames": frames, "lines": lines}
	var trees: int = Balance.BASKET_REACH if kind == "Basket" else (Balance.LUMBER_REACH if kind == "Lumber" else 0)
	if trees > 0 and trees != near:
		frames.append([c, trees, C_TREES])
	for m in Workplace.chests_near(c):
		var chest: Chest = m
		if chest.neighbour() != null:
			continue
		if kind == "Stall" or kind == "Mail" or kind == "Bench":
			lines.append([chest.cell, c, C_TAKE])
		if kind == "Basket" or kind == "Lumber" or kind == "Bench" or kind == "Oven":
			lines.append([c, chest.cell, C_PUT])
	return {"at": c, "frames": frames, "lines": lines}


## Постройка героя, которой нужен сундук рядом.
static func _my_place(m, hero) -> bool:
	if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
		return false
	if not (m is WorkBasket or m is WorkLumber or m is WorkBench or m is Stall or m is MailPad or m is Oven):
		return false
	return not m.has_method("mine") or bool(m.call("mine", hero))


## Ближняя к клетке c постройка героя, ради которой ставят сундук: у неё сундука рядом ещё нет.
## Ящику заказа подходит любое место, что делает или собирает. NONE — такой нет.
static func _needy_place(c: Vector2i, kind: String, hero) -> Vector2i:
	var best: Vector2i = NONE
	var best_d: int = PLAN_FAR + 1
	for m in World.machines.values():
		if not _my_place(m, hero):
			continue
		var at: Vector2i = (m as MachineBase).cell
		var d: int = maxi(absi(at.x - c.x), absi(at.y - c.y))
		if d >= best_d:
			continue
		if kind == "OrderBox":
			if m is Stall or m is MailPad or m is Oven:
				continue
		elif Workplace.chest_near(at) != null:
			continue
		best_d = d
		best = at
	return best


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if drawn.is_empty():
		return
	for f in drawn["frames"]:
		_draw_frame(f[0], int(f[1]), f[2])
	var t: float = float(World.TILE)
	var marked: Dictionary = {}
	for l in drawn["lines"]:
		var a: Vector2 = World.cell_to_world(l[0])
		var b: Vector2 = World.cell_to_world(l[1])
		_draw_arrow(a, b, l[2])
		# Сундук на том конце, что не постройка под курсором, — в рамке цвета линии.
		var far: Vector2i = l[1] if l[0] == drawn["at"] else l[0]
		if not marked.has(far):
			marked[far] = true
			draw_rect(Rect2(Vector2(far) * t, Vector2(t, t)).grow(1.0), Color(l[2], 0.9), false, 1.0)


## Рамка «рядом»: квадрат r клеток вокруг клетки c — пунктир по сторонам клеток с тенью, как край
## зоны копилки (FishPail.draw_zone): видно и на песке, и на тёмной породе.
func _draw_frame(c: Vector2i, r: int, col: Color) -> void:
	var t: float = float(World.TILE)
	var top_left: Vector2 = Vector2(c - Vector2i(r, r)) * t
	var size: float = float(2 * r + 1) * t
	var ink: Color = Color(col, 0.85)
	for k in 2 * r + 1:
		var off: float = float(k) * t
		for side in [[top_left + Vector2(off, 0.0), Vector2(t, 0.0)], [top_left + Vector2(off, size), Vector2(t, 0.0)],
				[top_left + Vector2(0.0, off), Vector2(0.0, t)], [top_left + Vector2(size, off), Vector2(0.0, t)]]:
			var a: Vector2 = side[0]
			var step: Vector2 = side[1]
			var cut: Vector2 = step.normalized() * 3.0
			draw_line(a + cut + Vector2.ONE, a + step - cut + Vector2.ONE, C_SHADE, 1.0)
			draw_line(a + cut, a + step - cut, ink, 1.0)


## Пунктир от a к b со стрелкой у b. Линия сдвинута влево по ходу на SPLIT_PX: «берёт» и
## «кладёт» к одному сундуку идут навстречу и не ложатся друг на друга.
func _draw_arrow(a: Vector2, b: Vector2, col: Color) -> void:
	var dir: Vector2 = b - a
	var len: float = dir.length()
	if len < 1.0:
		return
	dir /= len
	var side: Vector2 = Vector2(dir.y, -dir.x) * SPLIT_PX
	# Начало и конец — у края клеток, не по центру значков.
	var from: Vector2 = a + dir * 6.0 + side
	var to: Vector2 = b - dir * 7.0 + side
	var span: float = (to - from).length()
	var ink: Color = Color(col, 0.95)
	var d: float = 0.0
	while d < span:
		var e: float = minf(d + 4.0, span)
		draw_line(from + dir * d + Vector2.ONE, from + dir * e + Vector2.ONE, C_SHADE, 1.0)
		draw_line(from + dir * d, from + dir * e, ink, 1.0)
		d += 7.0
	var wing: Vector2 = Vector2(dir.y, -dir.x) * 3.0
	var head: PackedVector2Array = PackedVector2Array([to, to - dir * 5.0 + wing, to - dir * 5.0 - wing])
	draw_colored_polygon(head, ink)
