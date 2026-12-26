class_name Volcano
extends Node2D
## Вулкан Адского края (docs/rocket.md): гора с лавовым озером в кратере недалеко от лагеря.
## Раз в Balance.VOLCANO_EVERY дней он извергается: сначала гул, дрожь и дым, потом фонтан лавы,
## потоки по склонам и огненные камни; остывшие камни — обсидиан, сера и кристаллы.
##
## Гору ставит World.generate по сиду (place): у клиента она та же, по сети ничего не идёт.
## Расписание — чистая функция часов суток, камни — от номера извержения, поэтому каждый экран
## показывает одно и то же. Урон, добычу и клетки мира меняет только тот, кто считает мир.
## Постройки извержение не ломает: камень об крышу разбивается, поток упирается в стену.
##
## Динамит или бомба в кратере — извержение вне очереди. Вода превращает озеро в камень
## (World._quench): забитый вулкан спит, пока его не разбудит взрыв.

enum Phase { SLEEP, WARN, ERUPT, COOL }

const SALT: int = 0x564F4C43   # «VOLC»
## Полуширина горы и её высота, клеток; полуширина кромки кратера.
const HALF: int = 34
const TALL: int = 24
const RIM: int = 7
## Полуширины рядов лавового озера сверху вниз; верхний ряд — на POOL_TOP ниже кромки.
const POOL: Array[int] = [4, 4, 4, 3, 2]
const POOL_TOP: int = 2
## Подножие: сколько столбцов за горой спускаются по клетке до природной земли.
const FOOT: int = 14
## От лагеря до середины горы, столбцов (от и до): подножие не заходит на площадку лагеря.
const FROM: int = 68
const TO: int = 270
## Ниже этого гора не бывает (места в небе мало) — тогда это не вулкан, а холм.
const TALL_MIN: int = 16
## Серных пятен на голых склонах: каждое два столбца на две клетки. Больше нельзя: гора стоит у
## лагеря, и сера с неё сделала бы бомбу выгоднее копания (tools/economy_audit.py).
const SULFUR_SPOTS: int = 3
## Камень летит столько секунд; метка на земле видна всё это время.
const ROCK_FLY: float = 1.8
const ROCK_REACH: float = 24.0
## Дрожь и урон фонтана: докуда (клетки).
const QUAKE_REACH: float = 90.0
const FOUNTAIN_TALL: int = 9
## Зарево извержения: на сколько клеток вокруг кратера расступается полутень тумана.
const LIT: int = 40
const COLOR: Color = Color(1.0, 0.66, 0.36)

## Сценарии: расписание и карточка живут, только когда сценарий сам разрешит.
static var in_scenario: bool = false

var cx: int = 0
var peak: int = 0
var base: int = 0
## Прежняя земля столбцов горы (первый столбец — old_from): гость чужого мира, где горы нет,
## возвращает её себе.
var old_from: int = 0
var old_surface: PackedInt32Array = PackedInt32Array()
var sign_node: Node2D = null
## Стоит ли гора в клетках этого мира: в мире из прежнего файла её нет, бомба могла её снести.
var alive: bool = true
## Свой герой уже был у кратера (карточка больше не зовёт).
var visited: bool = false

## Извержение: ключ (0 — нет), возраст в секундах от начала фонтана (до него — меньше нуля),
## вызвано ли взрывом.
var key: int = 0
var age: float = 0.0
var by_blast: bool = false
var phase: int = Phase.SLEEP
## Сколько камней упало и сколько добычи осталось (сценарии).
var landed: int = 0
var loot_dropped: int = 0

var _clock: float = 0.0
var _check_t: float = 0.0
var _visit_t: float = 0.0
var _rumble_t: float = 0.0
var _quake_t: float = 0.0
var _last_day: int = -1
var _rest: float = 0.0
var _repair: bool = false
var _surface_back: bool = false
var _rocks: Array = []
## Потоки: по стороне — ряды земли столбцов от кромки вниз.
var _flows: Array = [PackedInt32Array(), PackedInt32Array()]
var _mouth_y: int = 0
## Огонь извержения — свой слой над героями и под туманом: светится сам, ночь его не гасит.
var _fire: Node2D = null


# ------------------------------------------------------------------ ГОРА

## Поставить вулкан в мире World (null — в этом краю его нет или места не нашлось).
static func place() -> Volcano:
	if not bool(Biomes.gen(World.biome, "volcano", false)) or WorldPack.active():
		return null
	var at: int = find_site()
	if at < 0:
		return null
	var v: Volcano = Volcano.new()
	v.cx = at
	v.base = _base_of(at)
	v.peak = _peak_of(v.base)
	v.z_index = 1
	v.name = "Volcano"
	v._mouth_y = v.peak + POOL_TOP
	v._raise()
	World.add_world_node(v)
	return v


static func _base_of(at: int) -> int:
	var tops: Array = []
	for x in range(at - HALF, at + HALF + 1):
		tops.append(World.surface[x])
	tops.sort()
	return mini(int(tops[tops.size() / 2]), World.SEA_LEVEL)


static func _peak_of(foot: int) -> int:
	return maxi(12, foot - TALL)


## Середина горы: ближайшее к лагерю свободное место. Сторона без деревни — раньше: дорога в
## Мурград не должна вести через кратер. -1 — места нет.
static func find_site() -> int:
	var camp: int = World.W / 2
	var side: int = 1 if posmod(hash(int(World.world_seed) ^ SALT), 2) == 0 else -1
	if World.village_cell.x >= 0:
		side = -1 if World.village_cell.x > camp else 1
	for s in [side, -side]:
		for dist in range(FROM, TO + 1, 2):
			if _free(camp + int(s) * dist):
				return camp + int(s) * dist
	return -1


static func _free(at: int) -> bool:
	var x0: int = at - HALF - FOOT
	var x1: int = at + HALF + FOOT
	if x0 < 8 or x1 > World.W - 9:
		return false
	var span: int = HALF + FOOT
	if World.village_cell.x >= 0:
		if World.village_mode == World.V_DEEP:
			if absi(at - World.village_way_sign_x()) < span + 6:
				return false
		elif absi(at - World.village_cell.x) < World.VILLAGE_HALF + span + 4:
			return false
	for l in World.lakes:
		if x1 + 2 > int(l[0]) and x0 - 2 < int(l[0]) + int(l[1]):
			return false
	var foot: int = _base_of(at)
	var top: int = _peak_of(foot)
	if foot - top < TALL_MIN:
		return false
	# Руины, вентиляции и терминалы у самой земли гора завалила бы — мимо. Глубокие ей не мешают.
	for rc in World.ruin_caches:
		if absi(int(rc.get("cx", -9999)) - at) < int(rc.get("half", 6)) + span \
				and int(rc.get("floor", 9999)) < World.surface[clampi(int(rc["cx"]), 0, World.W - 1)] + 10:
			return false
	for c: Vector2i in World.vents + World.terminals:
		if c.x > x0 - 3 and c.x < x1 + 3 and c.y < World.surface[c.x] + 8:
			return false
	var body: Rect2i = Rect2i(x0, 0, x1 - x0 + 1, foot + 4)
	for r in World.protected_rects:
		if body.intersects(r):
			return false
	if body.intersects(World.yard_area()):
		return false
	for x in range(x0, x1 + 1):
		# Природный холм не должен затыкать кратер.
		if absi(x - at) <= 13 and World.surface[x] < top + 10:
			return false
		# Над землёй — чистое небо: чужих построек генератора здесь нет.
		for y in range(maxi(0, top - 4), mini(World.surface[x], World.SEA_LEVEL)):
			if World.get_tile(x, y) != IDs.T.AIR:
				return false
	return true


## Ряд склона (верхняя твёрдая клетка горы) в dx столбцах от середины.
func slope_y(dx: int) -> int:
	var d: int = absi(dx)
	if d <= POOL[0]:
		return pool_floor(d)
	if d == POOL[0] + 1:
		return peak + 1
	if d <= RIM:
		return peak
	if d <= HALF:
		return peak + int(round(float(base - peak) * pow(float(d - RIM) / float(HALF - RIM), 0.75)))
	return base + d - HALF


## Первый твёрдый ряд под лавой кратера.
func pool_floor(d: int) -> int:
	var rows: int = 0
	for w in POOL:
		if d <= w:
			rows += 1
	return peak + POOL_TOP + rows


## Клетки лавового озера.
func pool_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for r in POOL.size():
		for dx in range(-POOL[r], POOL[r] + 1):
			out.append(Vector2i(cx + dx, peak + POOL_TOP + r))
	return out


## Обшивка кратера: стенки и дно в две клетки вокруг озера и сама кромка.
func shell_cells() -> Dictionary:
	var out: Dictionary = {}
	var pool: Dictionary = {}
	for c in pool_cells():
		pool[c] = true
	for c: Vector2i in pool:
		for dx in range(-2, 3):
			for dy in range(0, 3):
				var n: Vector2i = c + Vector2i(dx, dy)
				if not pool.has(n):
					out[n] = true
	for dx in range(POOL[0] + 1, RIM + 1):
		for s in [-1, 1]:
			for y in range(slope_y(dx), peak + POOL_TOP + 1):
				out[Vector2i(cx + int(s) * dx, y)] = true
	return out


## Клетки серных пятен: по очереди справа и слева от кратера, вдоль склона, часть — прямо на виду.
func sulfur_cells() -> Dictionary:
	var out: Dictionary = {}
	for i in SULFUR_SPOTS:
		var side: int = 1 if i % 2 == 0 else -1
		var from: int = RIM + 2 + (i / 2) * 6 + posmod(_mix(i, 2000), 4)
		var under: int = posmod(_mix(i, 2001), 2)
		for dx in range(from, from + 2):
			for row in 2:
				out[Vector2i(cx + side * dx, slope_y(dx) + under + row)] = true
	return out


## Насыпать гору: землю не ниже природной, пустоты под ней заполнить, в кратер — лаву.
func _raise() -> void:
	old_from = cx - HALF - FOOT
	old_surface.clear()
	var sulfur: Dictionary = sulfur_cells()
	for x in range(old_from, cx + HALF + FOOT + 1):
		var was: int = World.surface[x]
		old_surface.append(was)
		var top: int = slope_y(x - cx)
		if top >= was:
			continue
		for y in range(top, was):
			World.set_tile_raw(x, y, IDs.T.SULFUR_ORE if sulfur.has(Vector2i(x, y)) else _stuff(x, y, top))
		if World.get_tile(x, was) == IDs.T.GRASS:
			World.set_tile_raw(x, was, IDs.T.DIRT)
		World.surface[x] = top
	for c: Vector2i in shell_cells():
		World.set_tile_raw(c.x, c.y, IDs.T.OBSIDIAN)
	for c in pool_cells():
		World.set_tile_raw(c.x, c.y, IDs.T.LAVA)


## Из чего клетка горы: верх — голая скала с чёрными подтёками обсидиана, низ — в траве; под самым
## кратером — кристаллы (сера — sulfur_cells). По хэшу клетки: ГСЧ мира не сдвигается.
func _stuff(x: int, y: int, top: int) -> int:
	var deep: int = y - top
	var bare: bool = top < peak + (base - peak) * 6 / 10
	if not bare and deep == 0:
		return IDs.T.GRASS
	if not bare and deep <= 2:
		return IDs.T.DIRT
	if bare and deep <= 1 and posmod(_mix(x / 2, 7), 100) < 30:
		return IDs.T.OBSIDIAN
	if absi(x - cx) <= 6 and y >= peak + 10 and y <= peak + 16 and posmod(_mix(x, y), 100) < 16:
		return IDs.T.CRYSTAL_ORE
	return IDs.T.STONE


func _mix(a: int, b: int) -> int:
	return hash(Vector3i(a, b, int(World.world_seed) ^ SALT))


## Стоит ли гора: под кромкой, где до неё было небо, хотя бы четверть клеток — твёрдые.
func standing() -> bool:
	var have: int = 0
	var all: int = 0
	for dx in range(POOL[0] + 1, 13):
		for s in [-1, 1]:
			for y in range(slope_y(dx), peak + 9):
				all += 1
				if DB.tile_solid(World.get_tile(cx + int(s) * dx, y)):
					have += 1
	return have * 4 >= all


## Озеро забито камнем (воду вылили в кратер) — вулкан спит.
func plugged() -> bool:
	var stone: int = 0
	var cells: Array[Vector2i] = pool_cells()
	for c in cells:
		if DB.tile_solid(World.get_tile_v(c)):
			stone += 1
	return stone * 10 >= cells.size() * 6


## Кромка кратера в px мира — сюда ведёт карточка.
func rim_at() -> Vector2:
	var side: int = 1 if cx < World.W / 2 else -1
	return World.cell_to_world(Vector2i(cx + side * (RIM - 1), peak - 1))


# ------------------------------------------------------------------ ЧАСЫ

## Мир подменили сеткой из файла: извержение прежнего мира не продолжается.
func reset() -> void:
	key = 0
	phase = Phase.SLEEP
	by_blast = false
	_last_day = -1
	_rest = 0.0
	_repair = false
	_rocks.clear()
	_check()


func _scheduled_age() -> float:
	return Game.play_elapsed(Game.time_of_day) - Balance.VOLCANO_AT


func _due_day() -> bool:
	return Game.day_number > 0 and Game.day_number % Balance.VOLCANO_EVERY == 0


## Сколько секунд предупреждает это извержение.
func warn_time() -> float:
	return Balance.VOLCANO_BLAST_WARN if by_blast else Balance.VOLCANO_WARN


func _ready() -> void:
	_fire = Node2D.new()
	_fire.name = "Fire"
	_fire.z_as_relative = false
	_fire.z_index = 22
	_fire.draw.connect(_on_fire_draw)
	add_child(_fire)


func _process(delta: float) -> void:
	_clock += delta
	_check_t -= delta
	if _check_t <= 0.0:
		_check()
	if Game.state != Game.State.PLAYING or Game.editing:
		return
	_rest = maxf(0.0, _rest - delta)
	if _repair and Net.is_authority():
		_repair = false
		_mend()
	_step(delta)
	_visit_t -= delta
	if _visit_t <= 0.0:
		_visit_t = 0.5
		_visits()
	if not Net.no_view and (alive or key != 0) and _on_screen():
		if _fire.material == null:
			var glow: Node = get_tree().get_first_node_in_group("emission")
			if glow != null:
				_fire.material = glow.get("glow_material")
		queue_redraw()
		_fire.queue_redraw()


func _check() -> void:
	_check_t = 1.0
	alive = standing()
	visible = alive or key != 0
	if is_instance_valid(sign_node):
		sign_node.visible = alive
	# Гость мира, где горы нет: землю под погоду и фон возвращаем прежнюю (по сети её не шлют).
	if not alive and not Net.is_authority() and not _surface_back and key == 0:
		_surface_back = true
		for i in old_surface.size():
			World.surface[old_from + i] = old_surface[i]


func _step(delta: float) -> void:
	if key == 0:
		if not alive or not Game.play_clock() or (Game.scenario_mode and not in_scenario):
			return
		var t: float = _scheduled_age()
		if not _due_day() or _last_day == Game.day_number or t < -Balance.VOLCANO_WARN or t >= Balance.VOLCANO_ERUPT:
			return
		_last_day = Game.day_number
		if not plugged():
			_begin(hash(Vector3i(int(World.world_seed), Game.day_number, SALT)), t, false)
		return
	if by_blast:
		age += delta
	else:
		# Часы суток прыгнули (сон до рассвета) — извержение осталось во вчерашнем дне.
		var t: float = _scheduled_age()
		if Game.day_number != _last_day or absf(t - age) > 20.0 or not Game.play_clock():
			_end()
			return
		age = t
	var was: int = phase
	phase = _phase_at(age)
	if phase != was:
		_enter(phase)
	if phase == Phase.SLEEP:
		_end()
		return
	if phase == Phase.ERUPT:
		_burn()
	if phase == Phase.ERUPT or phase == Phase.COOL:
		_fly()
	_shake_and_rumble(delta)


func _phase_at(t: float) -> int:
	if t < 0.0:
		return Phase.WARN
	if t < Balance.VOLCANO_ERUPT:
		return Phase.ERUPT
	if t < Balance.VOLCANO_ERUPT + Balance.VOLCANO_COOL:
		return Phase.COOL
	return Phase.SLEEP


func _begin(k: int, t: float, blast: bool) -> void:
	key = k if k != 0 else 1
	age = t
	by_blast = blast
	phase = Phase.SLEEP
	landed = 0
	loot_dropped = 0
	_rumble_t = 0.0
	_quake_t = 0.0
	_plan_rocks()
	visible = true


func _end() -> void:
	key = 0
	phase = Phase.SLEEP
	_rocks.clear()
	_rest = Balance.VOLCANO_REST
	by_blast = false
	_check()


func _enter(p: int) -> void:
	match p:
		Phase.WARN:
			if by_blast:
				Game.notify("Вулкан разбужен! Беги вниз — сейчас рванёт!", COLOR, IDs.I.DYNAMITE)
			else:
				Game.notify("Вулкан просыпается: гора гудит и дымит. Скоро извержение!", COLOR, IDs.I.OBSIDIAN)
		Phase.ERUPT:
			_mouth_y = ground_y(cx)
			_plan_flows()
			# Зарево видно издалека: кто рядом, тому гора открывается на карте.
			if not Net.no_view and _eye_gap() <= QUAKE_REACH:
				World.reveal_around(Vector2i(cx, peak + 2), LIT)
			if Net.is_authority():
				_fill()
			Game.notify("Извержение! Смотри на метки: туда падают огненные камни.", COLOR, IDs.I.SULFUR)
			Sfx.play("blast", _far_db(-4.0), 0.55)
		Phase.COOL:
			if Net.is_authority():
				_cool()
			Game.notify("Вулкан затих. У горы остыли обсидиан, сера и кристаллы — собирай!", COLOR, IDs.I.OBSIDIAN)


# ------------------------------------------------------------------ ВЗРЫВ В КРАТЕРЕ

## Взрыв радиуса r в клетке c (Blast.wave у хоста, Blast.on_fx у клиента). В кратере он будит
## вулкан — и спящий под камнем тоже. Только что извергался — сил ещё нет.
func on_blast(c: Vector2i, r: int, atomic: bool) -> void:
	if not alive or key != 0 or Game.in_mission() or Game.editing:
		return
	var zone: Rect2i = Rect2i(cx - RIM - 1, peak - 3, RIM * 2 + 3, 14)
	if atomic:
		zone = zone.grow(r)
	if not zone.has_point(c):
		return
	if not atomic:
		_repair = true
	if _rest > 0.0:
		Game.notify("Вулкан ещё не отдохнул после извержения. Попробуй чуть позже.", COLOR, IDs.I.DYNAMITE)
		return
	_begin(hash(Vector3i(c.x, c.y, Game.day_number ^ SALT)), -Balance.VOLCANO_BLAST_WARN, true)


## Взрыв выбил стенку кратера — лава затягивает пролом камнем (не обсидианом: на стенках
## не зарабатывают). Разнесло больше половины — чинить нечего.
func _mend() -> void:
	var holes: Array[Vector2i] = []
	var shell: Dictionary = shell_cells()
	for c: Vector2i in shell:
		var t: int = World.get_tile_v(c)
		if t == IDs.T.AIR or t == IDs.T.LAVA:
			holes.append(c)
	if holes.is_empty() or holes.size() * 2 > shell.size():
		return
	for c in holes:
		World.set_tile(c.x, c.y, IDs.T.STONE)


## Начало извержения: лава поднимается до краёв озера. Стенки не держат — не доливаем, иначе она
## потекла бы по горе насовсем.
func _fill() -> void:
	var pool: Dictionary = {}
	for c in pool_cells():
		pool[c] = true
	for c: Vector2i in pool:
		for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			if not pool.has(c + d) and not DB.tile_solid(World.get_tile_v(c + d)):
				return
	for c: Vector2i in pool:
		var t: int = World.get_tile_v(c)
		if t == IDs.T.AIR or (by_blast and t == IDs.T.STONE):
			World.set_tile(c.x, c.y, IDs.T.LAVA)


# ------------------------------------------------------------------ КАМНИ

## Камни извержения: когда вылетит, куда упадёт, что в нём остынет. Всё — от ключа.
func _plan_rocks() -> void:
	_rocks.clear()
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = key
	var n: int = Balance.VOLCANO_ROCKS
	for i in n:
		var side: int = 1 if i % 2 == 0 else -1
		var dx: int = side * r.randi_range(RIM + 3, HALF + 6)
		var t: float = 1.0 + (Balance.VOLCANO_ERUPT - ROCK_FLY - 2.0) * (float(i) + r.randf() * 0.8) / float(n)
		var loot: Array = []
		if i < Balance.VOLCANO_LOOT.size():
			loot = Balance.VOLCANO_LOOT[i]
		_rocks.append({"x": clampi(cx + dx, 2, World.W - 3), "t": t, "y": -1, "down": false, "loot": loot,
				"tall": r.randf_range(90.0, 170.0)})
	# Добыча — не у первых камней подряд, а вперемешку.
	for i in range(n - 1, 0, -1):
		var j: int = r.randi_range(0, i)
		var a: Array = _rocks[i]["loot"]
		_rocks[i]["loot"] = _rocks[j]["loot"]
		_rocks[j]["loot"] = a


## Верхняя твёрдая клетка столбца (крыша — тоже).
func ground_y(x: int) -> int:
	for y in range(maxi(0, peak - 12), World.H):
		var t: int = World.get_tile(x, y)
		if DB.tile_solid(t) or t == IDs.T.LAVA:
			return y
	return World.H - 1


func _rock_from() -> Vector2:
	return Vector2(float(cx * World.TILE) + 8.0, float(_mouth_y * World.TILE))


func _rock_to(rock: Dictionary) -> Vector2:
	return Vector2(float(int(rock["x"]) * World.TILE) + 8.0, float(int(rock["y"]) * World.TILE))


func _fly() -> void:
	for rock: Dictionary in _rocks:
		var t: float = age - float(rock["t"])
		if t < 0.0 or bool(rock["down"]):
			continue
		if int(rock["y"]) < 0:
			rock["y"] = ground_y(int(rock["x"]))
		if t >= ROCK_FLY:
			rock["down"] = true
			_land(rock)


func _land(rock: Dictionary) -> void:
	landed += 1
	var at: Vector2 = _rock_to(rock)
	if not Net.no_view and Sfx.in_earshot(at):
		UI.spawn_burst(at + Vector2(0.0, -6.0), Color("#FF8A34"), Vector2(0.0, -60.0))
		UI.spawn_burst(at + Vector2(0.0, -4.0), Color("#5A4A50"), Vector2(0.0, -30.0))
		Sfx.play_at("blast", at, -12.0, 1.5)
	if not Net.is_authority():
		return
	for h in _heroes():
		var gap: Vector2 = (h as Node2D).global_position - at
		if gap.length() <= ROCK_REACH:
			h.damage(Balance.VOLCANO_ROCK_HIT, Vector2(signf(gap.x) * 120.0, -120.0), "lava")
	var loot: Array = rock["loot"]
	if not loot.is_empty() and not Game.creative:
		loot_dropped += 1
		ItemEntity.drop(int(loot[0]), int(loot[1]), at + Vector2(0.0, -10.0))


func _heroes() -> Array:
	var out: Array = []
	for h in (Game.players if not Game.players.is_empty() else [Game.local_player]):
		if h != null and is_instance_valid(h) and not bool(h.get("dead")) and not bool(h.get("server_ghost")):
			out.append(h)
	return out


# ------------------------------------------------------------------ ПОТОКИ

## Докуда дотечёт лава по каждому склону: от кромки вниз по открытой земле. Стена или крыша
## игрока её останавливает.
func _plan_flows() -> void:
	for i in 2:
		var side: int = 1 if i == 0 else -1
		var rows: PackedInt32Array = PackedInt32Array()
		var far: int = 8 + posmod(hash(Vector2i(key, side)), 9)
		var last: int = ground_y(cx + side * RIM)
		for k in far:
			var x: int = cx + side * (RIM + k)
			if not World.in_bounds(x, 0):
				break
			var y: int = ground_y(x)
			if absi(y - last) > 6 or y < World.surface[x] - 1:
				break
			rows.append(y)
			last = y
		_flows[i] = rows


## Сколько столбцов потока уже залито.
func flow_len(i: int) -> int:
	if phase == Phase.COOL:
		return _flows[i].size()
	return mini(_flows[i].size(), int(maxf(0.0, age - 1.0) * 1.4))


## Жар потоков и фонтана — как у лавы: Balance.LAVA_BITE, саламандре не страшно, «Огнеупорные
## усы» помогают. Чаще раза в 0,6 с не проходит из-за неуязвимости после удара.
func _burn() -> void:
	if not Net.is_authority():
		return
	for h in _heroes():
		if h.is_salamander():
			continue
		var c: Vector2i = World.world_to_cell((h as Node2D).global_position)
		if _hot(c):
			h.damage(Balance.LAVA_BITE * Perks.lava_k(h.perks), Vector2.ZERO, "lava")


func _hot(c: Vector2i) -> bool:
	var d: int = c.x - cx
	if absi(d) <= 2 and c.y <= _mouth_y and c.y >= _mouth_y - FOUNTAIN_TALL:
		return true
	var i: int = 0 if d > 0 else 1
	var k: int = absi(d) - RIM
	return k >= 0 and k < flow_len(i) and c.y <= _flows[i][k] and c.y >= _flows[i][k] - 1


## Потоки застыли: на каждом склоне несколько клеток земли — обсидиан. Под постройками и
## растениями земля остаётся как была.
func _cool() -> void:
	if Game.creative:
		return
	var guards: Dictionary = Blast.guard_cells(Vector2i(cx, peak + 8), HALF)
	for i in 2:
		var side: int = 1 if i == 0 else -1
		var left: int = Balance.VOLCANO_CRUST
		for k in _flows[i].size():
			var c: Vector2i = Vector2i(cx + side * (RIM + k), _flows[i][k])
			if left <= 0:
				break
			var t: int = World.get_tile_v(c)
			if t != IDs.T.GRASS and t != IDs.T.DIRT and t != IDs.T.STONE and t != IDs.T.SAND:
				continue
			if guards.has(c) or c.y < World.surface[c.x] or World.is_protected(c):
				continue
			World.set_tile(c.x, c.y, IDs.T.OBSIDIAN)
			left -= 1


# ------------------------------------------------------------------ ГЕРОЙ У КРАТЕРА

func at_crater(p: Vector2) -> bool:
	var c: Vector2i = World.world_to_cell(p)
	return absi(c.x - cx) <= RIM + 2 and c.y >= peak - 10 and c.y <= peak + POOL_TOP


func _visits() -> void:
	if not alive or not Game.play_clock() or (Game.scenario_mode and not in_scenario):
		return
	var me = Game.local_player
	if me != null and is_instance_valid(me) and at_crater((me as Node2D).global_position):
		visited = true
	if not Net.is_authority():
		return
	for h in _heroes():
		if at_crater((h as Node2D).global_position):
			Game.volcano_visit(h)


## Карточка Адского края, пока вулкан герою в новинку: «Поднимись к вулкану». Пустая — не зовёт.
static func card() -> Dictionary:
	var v: Volcano = World.volcano
	if v == null or not is_instance_valid(v) or not v.alive or v.visited or not Game.play_clock():
		return {}
	if Game.scenario_mode and not in_scenario:
		return {}
	var me = Game.local_player
	if me == null or not is_instance_valid(me) or Game.volcano_seen.has(WormPets.uid_of(me)):
		return {}
	var detail: String = Tr.s("лава в кратере жжётся — стой на краю")
	if v.phase == Phase.WARN or v.phase == Phase.ERUPT:
		detail = Tr.s("извержение! подожди внизу, пока гора не затихнет")
	return {"text": "Поднимись к вулкану", "title": "Адский край", "detail": detail,   # i18n: таблица
			"icon": IDs.I.OBSIDIAN, "at": v.rim_at(), "have": 0, "need": 1}


# ------------------------------------------------------------------ ПОДАЧА

## Накал для погоды края: 0 — тихо, 1 — извержение.
static func heat() -> float:
	var v: Volcano = World.volcano
	if v == null or not is_instance_valid(v) or v.key == 0:
		return 0.0
	match v.phase:
		Phase.WARN:
			return 0.4 * clampf(1.0 + v.age / v.warn_time(), 0.0, 1.0)
		Phase.ERUPT:
			return 1.0
		Phase.COOL:
			return 1.0 - clampf((v.age - Balance.VOLCANO_ERUPT) / Balance.VOLCANO_COOL, 0.0, 1.0)
	return 0.0


## Зарево для тумана (FogLayer): x, y — кратер в px мира, z — радиус, w — сила 0…1.
static func light() -> Vector4:
	var k: float = heat()
	if k <= 0.0:
		return Vector4.ZERO
	var at: Vector2 = World.volcano._rock_from()
	return Vector4(at.x, at.y, float(LIT * World.TILE), snappedf(k, 0.05))


## Клеток от глаз игрока до кратера.
func _eye_gap() -> float:
	return UI.eye().distance_to(_rock_from()) / float(World.TILE)


func _far_db(near_db: float) -> float:
	return near_db - clampf(_eye_gap() / 8.0, 0.0, 20.0)


func _shake_and_rumble(delta: float) -> void:
	if Net.no_view or (phase != Phase.WARN and phase != Phase.ERUPT):
		return
	_rumble_t -= delta
	if _rumble_t <= 0.0:
		_rumble_t = 3.2 if phase == Phase.WARN else 2.4
		Sfx.play("atom_rumble", _far_db(-6.0 if phase == Phase.ERUPT else -11.0), 0.8)
	_quake_t -= delta
	if _quake_t <= 0.0:
		_quake_t = 2.6 if phase == Phase.WARN else 1.3
		var me = Game.local_player
		if me != null and is_instance_valid(me) and _eye_gap() <= QUAKE_REACH:
			me.quake(0.7 if phase == Phase.WARN else 1.0)


func _on_screen() -> bool:
	var gap: Vector2 = (UI.eye() - _rock_from()).abs() / float(World.TILE)
	return gap.x < 130.0 and gap.y < 90.0


## Число 0…1 от номера: рисунок без ГСЧ.
static func _n(i: int, k: int) -> float:
	return fposmod(sin(float(i) * 12.9898 + float(k) * 78.233) * 43758.5453, 1.0)


## Пиксельный квадрат: по сетке в два px.
func _dot(on: Node2D, at: Vector2, side: float, col: Color) -> void:
	on.draw_rect(Rect2((at / 2.0).round() * 2.0 - Vector2(side, side) * 0.5, Vector2(side, side)), col)


func _draw() -> void:
	if not alive and key == 0:
		return
	var awake: bool = key != 0 and phase != Phase.SLEEP
	var asleep: bool = not awake and plugged()
	_draw_smoke(awake, asleep)


func _on_fire_draw() -> void:
	var awake: bool = key != 0 and phase != Phase.SLEEP
	if not awake and (not alive or plugged()):
		return
	_draw_glow(awake)
	if phase == Phase.ERUPT or phase == Phase.COOL:
		_draw_flows()
	if phase == Phase.ERUPT:
		_draw_fountain()
		_draw_rocks()


## Дым: клубы растут и расплываются кверху; на свету у кратера снизу рыжие.
func _draw_smoke(awake: bool, asleep: bool) -> void:
	var n: int = 90 if awake and phase != Phase.COOL else (8 if asleep else 44)
	var tall: float = 560.0 if awake else 420.0
	var from: Vector2 = _rock_from()
	for i in n:
		var u: float = fposmod(_clock * (0.09 if awake else 0.05) + float(i) / float(n), 1.0)
		var wide: float = (60.0 if awake else 34.0) + u * (210.0 if awake else 80.0)
		var at: Vector2 = from + Vector2((_n(i, 2) - 0.5) * wide + u * u * 110.0, -u * tall)
		var side: float = (20.0 if awake else 14.0) + 4.0 * floorf(u * (10.0 if awake else 7.0)) + 4.0 * float(i % 3)
		var tone: Color = Color("#3A3038") if i % 3 != 0 else Color("#5C4C54")
		# Снизу клуб подсвечен лавой.
		if not asleep:
			tone = tone.lerp(Color("#B4502C"), 0.6 * maxf(0.0, 1.0 - u / 0.3))
		tone.a = (0.8 if awake else 0.62) * minf(1.0, u * 9.0) * (1.0 - u * u)
		_dot(self, at, side, tone)


func _draw_glow(awake: bool) -> void:
	var from: Vector2 = _rock_from()
	var beat: float = 0.0 if GlitchFx.calm else 0.12 * sin(_clock * (6.0 if awake else 1.6))
	var k: float = (1.0 if awake else 0.55) * (1.0 + beat)
	for r in 4:
		var wide: float = 150.0 - float(r) * 26.0
		var high: float = 74.0 - float(r) * 14.0
		_fire.draw_rect(Rect2(from + Vector2(-wide * 0.5, -high), Vector2(wide, high)), Color(1.0, 0.45, 0.16, 0.05 * k))


func _draw_fountain() -> void:
	var from: Vector2 = _rock_from()
	# Напор: вырастает за полторы секунды и спадает к концу.
	var push: float = clampf(age / 1.5, 0.0, 1.0) * clampf((Balance.VOLCANO_ERUPT - age) / 3.0, 0.0, 1.0)
	for r in 9:
		var beat: float = 0.0 if GlitchFx.calm else 6.0 * sin(_clock * 11.0 + float(r) * 1.7)
		var wide: float = maxf(6.0, 58.0 - float(r) * 5.0 + beat)
		var y: float = -float(r + 1) * 15.0 * push
		var tone: Color = Color("#FF6A2A") if r % 2 == 0 else Color("#FF8A34")
		_fire.draw_rect(Rect2(from + Vector2(-wide * 0.5, y).round(), Vector2(wide, 16.0 * push + 1.0)), tone)
		_fire.draw_rect(Rect2(from + Vector2(-wide * 0.22, y).round(), Vector2(wide * 0.44, 16.0 * push + 1.0)), Color("#FFD060"))
	for i in 56:
		var u: float = fposmod(_clock * 0.62 + _n(i, 3), 1.0)
		var out: float = (_n(i, 4) - 0.5) * 330.0
		var up: float = (150.0 + 170.0 * _n(i, 5)) * push
		var at: Vector2 = from + Vector2(out * u, -up * 4.0 * u * (1.0 - u))
		var tone: Color = Color("#FFE080") if u < 0.3 else (Color("#FFB040") if u < 0.65 else Color("#FF5A24"))
		_dot(_fire, at, 4.0 + 2.0 * float(i % 3), tone)


func _draw_flows() -> void:
	var cool: float = clampf((age - Balance.VOLCANO_ERUPT) / Balance.VOLCANO_COOL, 0.0, 1.0)
	for i in 2:
		var side: int = 1 if i == 0 else -1
		var rows: PackedInt32Array = _flows[i]
		for k in flow_len(i):
			var x: float = float((cx + side * (RIM + k)) * World.TILE)
			var y: float = float(rows[k] * World.TILE)
			var band: bool = posmod(k - int(_clock * 4.0), 4) == 0 and phase == Phase.ERUPT
			var tone: Color = (Color("#FFC04A") if band else Color("#FF6A2A")).lerp(Color("#2C2234"), minf(1.0, cool * 1.6))
			tone.a = 1.0 - clampf((cool - 0.6) / 0.4, 0.0, 1.0)
			_fire.draw_rect(Rect2(x, y - 4.0, 16.0, 9.0), tone)
			# Уступ: лава стекает по его стенке до следующего столбца.
			if k + 1 < flow_len(i) and rows[k + 1] > rows[k]:
				var edge: float = x + (16.0 if side > 0 else -5.0)
				_fire.draw_rect(Rect2(edge, y - 4.0, 5.0, float(rows[k + 1] - rows[k]) * 16.0 + 4.0), tone)


func _draw_rocks() -> void:
	for rock: Dictionary in _rocks:
		var u: float = (age - float(rock["t"])) / ROCK_FLY
		if u < 0.0 or u >= 1.0 or int(rock["y"]) < 0:
			continue
		var to: Vector2 = _rock_to(rock)
		var from: Vector2 = _rock_from()
		# Метка: сюда упадёт. Чем ближе камень, тем она шире.
		var half: float = 10.0 + 14.0 * u
		_fire.draw_rect(Rect2(to + Vector2(-half, -4.0), Vector2(half * 2.0, 4.0)), Color(1.0, 0.36, 0.2, 0.9))
		_fire.draw_rect(Rect2(to + Vector2(-half * 0.5, -8.0), Vector2(half, 4.0)), Color(1.0, 0.76, 0.3, 0.8))
		for tail in 5:
			var w: float = maxf(0.0, u - float(tail) * 0.035)
			var at: Vector2 = from.lerp(to, w) + Vector2(0.0, -float(rock["tall"]) * 4.0 * w * (1.0 - w))
			if tail == 0:
				_dot(_fire, at, 16.0, Color("#FF7A2C"))
				_dot(_fire, at, 10.0, Color("#3A2A34"))
			else:
				var tone: Color = Color("#FFB040")
				tone.a = 0.85 - 0.17 * float(tail)
				_dot(_fire, at, 12.0 - 2.0 * float(tail), tone)
