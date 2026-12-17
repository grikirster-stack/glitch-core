class_name WaterLife
extends Node2D
## Живность озёр Мурры (хотелка ребёнка: «в воду добавим рыбки, рачки и живность»).
## Рыбки плавают в толще воды и удирают от котика, рачки ходят по дну боком. E рядом —
## поймать: +1 рыбка-монетка (котики рыбок любят!). Пойманные через время снова в озере.
##
## Живность у каждого игрока своя (как облака и лепестки): по сети не ездит. Но улов — из
## общего запаса озера (Fishery, docs/workers.md § 4): выловили озеро удочками и лапками —
## не ловится ни у кого, пока рыба не подрастёт. Запас считает хост: герой клиента ловит
## командой InvOp.FISH.

## Сколько живёт в одном озере.
const FISH_PER_LAKE: int = 3
const CRABS_PER_LAKE: int = 2
## Ближе — E ловит.
const CATCH_REACH: float = 20.0
## Через сколько секунд пойманный снова в озере.
const RESPAWN: float = 90.0
const FISH_COLORS: Array = [Color("#F0A040"), Color("#6FB8E8"), Color("#FF8AC0"), Color("#FFE070")]
const CRAB: Color = Color("#E0604A")

## Живность: {"kind": "fish"|"crab", "pos", "dir", "lake", "speed", "col", "gone", "phase"}.
var critters: Array = []
## Озёра, которые заселены (своя копия: мир могут пересобрать, и World.lakes уже другие).
var _lakes: Array = []
var cv = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: float = 0.0


func _ready() -> void:
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Заселить озёра мира (World.lakes). Лужа двора у Большого дерева (ADR-012, этап Д3а) —
## последняя запись, в ней одна рыбка и без рачков (HomeYard.POND_CRITTERS).
func populate(seed_v: int) -> void:
	_rng.seed = seed_v
	critters.clear()
	_lakes = World.lakes.duplicate(true)
	for li in _lakes.size():
		var puddle: bool = (_lakes[li] as Array).size() > 4
		for k in (HomeYard.POND_CRITTERS if puddle else FISH_PER_LAKE):
			critters.append(_spawn("fish", li))
		for k in (0 if puddle else CRABS_PER_LAKE):
			critters.append(_spawn("crab", li))


func _spawn(kind: String, li: int) -> Dictionary:
	var l: Array = _lakes[li]
	var x0: int = int(l[0])
	var w: int = int(l[1])
	var level: int = int(l[2])
	var depth: int = int(l[3])
	# Лужа узкая — рыбка в любой её клетке; в озере — подальше от берегов.
	var cx: int = x0 + (_rng.randi_range(0, w - 1) if l.size() > 4 else _rng.randi_range(w / 4, w - w / 4))
	var pos: Vector2 = World.cell_to_world(Vector2i(cx, level + maxi(0, depth / 2)))
	if kind == "crab":
		pos = Vector2(pos.x, _bottom_y(pos.x, level))
	return {"kind": kind, "pos": pos, "dir": 1 if _rng.randf() < 0.5 else -1, "lake": li,
			"speed": _rng.randf_range(14.0, 26.0) if kind == "fish" else _rng.randf_range(6.0, 10.0),
			"col": FISH_COLORS[_rng.randi_range(0, FISH_COLORS.size() - 1)], "gone": 0.0,
			"phase": _rng.randf() * TAU}


## Дно под x: верх первой не-воды под уровнем озера (мировой y лапок рачка).
func _bottom_y(x: float, level: int) -> float:
	var c: int = World.world_to_cell(Vector2(x, 0.0)).x
	var y: int = level
	while y < level + 12 and World.get_tile(c, y) == IDs.T.WATER:
		y += 1
	return float(y * World.TILE) - 1.0


func _water_at(p: Vector2) -> bool:
	return World.get_tile_v(World.world_to_cell(p)) == IDs.T.WATER


func _process(delta: float) -> void:
	# Мир пересобрали — эта живность уже не его.
	if World.water_life != self:
		queue_free()
		return
	_t += delta
	var hero = UI.player
	var hp: Vector2 = hero.global_position if hero != null and is_instance_valid(hero) else Vector2.INF
	for c in critters:
		if float(c["gone"]) > 0.0:
			c["gone"] = float(c["gone"]) - delta
			if float(c["gone"]) <= 0.0:
				# Лужа двора: новая рыбка показывается, когда её можно поймать, — пока в луже
				# не подросла рыба, пусто (запас знает тот, кто его считает; у клиента — по часам).
				if _puddle_waits(int(c["lake"])):
					c["gone"] = PUDDLE_LOOK
					continue
				var fresh: Dictionary = _spawn(String(c["kind"]), int(c["lake"]))
				c["pos"] = fresh["pos"]
			continue
		var pos: Vector2 = c["pos"]
		# Рыбка не живёт в камне: в озеро поставили блок — прячется и появится снова в воде.
		if World.is_solid_at(pos):
			c["gone"] = RESPAWN
			continue
		# Лужа двора без воды — вычерпали или засыпали, а в файле, записанном до двора, её нет
		# вовсе: рыбки не видно (по настилу она не прыгает), пока там снова не будет воды.
		if _is_puddle(int(c["lake"])) and not _water_at(pos):
			c["gone"] = PUDDLE_LOOK
			continue
		var dir: int = int(c["dir"])
		var speed: float = float(c["speed"])
		# Воды нет (озеро слили) — падаем на землю; рыбка на суше шлёпается на месте.
		if not _water_at(pos):
			var vy: float = float(c.get("vy", 0.0)) + 600.0 * delta
			var feet: Vector2 = pos + Vector2(0.0, 3.0 + vy * delta)
			if World.is_solid_at(feet):
				vy = 0.0
				pos.y = floorf(feet.y / float(World.TILE)) * float(World.TILE) - 3.0
				if String(c["kind"]) == "fish" and fmod(_t + float(c["phase"]), 1.3) < delta:
					vy = -120.0   # шлёп!
			else:
				pos.y += vy * delta
			c["vy"] = vy
			c["pos"] = pos
			continue
		c["vy"] = 0.0
		if String(c["kind"]) == "fish":
			# Котик близко — рыбка удирает в другую сторону, быстрее.
			if hp.is_finite() and hp.distance_to(pos) < 40.0:
				dir = 1 if pos.x > hp.x else -1
				speed *= 2.2
			var nxt: Vector2 = pos + Vector2(float(dir) * speed * delta, sin(_t * 1.7 + float(c["phase"])) * 6.0 * delta)
			if not _water_at(nxt + Vector2(float(dir) * 5.0, 0.0)) or not _water_at(nxt):
				dir = -dir
			else:
				pos = nxt
		else:
			var nx: float = pos.x + float(dir) * speed * delta
			var l: Array = _lakes[int(c["lake"])]
			if not _water_at(Vector2(nx + float(dir) * 4.0, pos.y - 4.0)) or fmod(_t + float(c["phase"]), 7.0) < delta:
				dir = -dir
			else:
				pos = Vector2(nx, _bottom_y(nx, int(l[2])))
		c["pos"] = pos
		c["dir"] = dir
	queue_redraw()


## Через сколько секунд лужа двора снова смотрит, подросла ли в ней рыба.
const PUDDLE_LOOK: float = 4.0


## Водоём li — лужа двора у Большого дерева (у её записи пятое поле — свой предел рыбы).
func _is_puddle(li: int) -> bool:
	return li >= 0 and li < _lakes.size() and (_lakes[li] as Array).size() > 4


## Лужа двора li ждёт, пока подрастёт рыба: ловить в ней сейчас нечего (Fishery.bites). Знает
## это тот, кто считает запас (одиночная игра, хост); у клиента рыбка возвращается по часам.
func _puddle_waits(li: int) -> bool:
	if not _is_puddle(li) or not Net.is_authority():
		return false
	return not Fishery.bites(Fishery.wild(li))


## Ближайшая живность в радиусе r от точки p (−1 — нет).
func near(p: Vector2, r: float = CATCH_REACH) -> int:
	var best: int = -1
	var best_d: float = r
	for i in critters.size():
		var c: Dictionary = critters[i]
		if float(c["gone"]) > 0.0:
			continue
		var d: float = (c["pos"] as Vector2).distance_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best


func critter_name(i: int) -> String:
	return "рыбку" if String(critters[i]["kind"]) == "fish" else "рачка"   # i18n: таблица


## Поймать i героем hero: рыбка — из запаса озера (хост), живность вернётся через RESPAWN.
## Строка — что сказать сразу ("" — нечего: ответ клиенту придёт от хоста).
func catch(i: int, hero = null) -> String:
	if i < 0 or i >= critters.size() or float(critters[i]["gone"]) > 0.0:
		return ""
	var is_fish: bool = String(critters[i]["kind"]) == "fish"
	if Net.is_client():
		InvOps.send(NetCodec.InvOp.FISH, {}, func(ok: bool, text: String) -> void:
			if ok and i < critters.size():
				critters[i]["gone"] = RESPAWN
			if text != "":
				Game.notify(_caught(is_fish, text) if ok else text, Color(0.7, 0.9, 1.0)))
		return ""
	# Ответ Fishery — ключ или Tr.pack (его хост шлёт и клиенту): здесь — на языке игрока.
	var res: Dictionary = Fishery.catch_by_hand(hero if hero != null else Game.player)
	if not bool(res["ok"]):
		return Tr.shown(String(res["text"]))
	critters[i]["gone"] = RESPAWN
	return _caught(is_fish, Tr.shown(String(res["text"])))


## «Поймал рыбку! В озере осталось: рыбы 8 из 12.» — целой фразой на каждую живность: падеж
## («рыбку», «рачка») переводчику не нужен.
func _caught(is_fish: bool, rest: String) -> String:
	return (tr("Поймал рыбку! %s") if is_fish else tr("Поймал рачка! %s")) % rest


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	cv = PixelCanvas.live(self)
	for c in critters:
		if float(c["gone"]) > 0.0:
			continue
		var p: Vector2 = (c["pos"] as Vector2).round()
		var d: float = float(c["dir"])
		if String(c["kind"]) == "fish":
			var col: Color = c["col"]
			var wag: float = roundf(sin(_t * 10.0 + float(c["phase"])))
			cv.draw_rect(Rect2(p.x - 4.0, p.y - 2.0, 8.0, 4.0), PixelCanvas.edge(col))
			cv.draw_rect(Rect2(p.x - 3.0, p.y - 1.0, 6.0, 2.0), col)
			cv.draw_rect(Rect2(p.x - 3.0, p.y - 2.0, 5.0, 1.0), col.lightened(0.25))
			# Хвостик сзади, машет.
			var tx: float = p.x - d * 6.0 - (1.0 if d > 0.0 else 0.0)
			cv.draw_rect(Rect2(tx, p.y - 2.0 + wag, 2.0, 4.0), col.darkened(0.15))
			cv.draw_rect(Rect2(p.x + d * 2.0 - (0.0 if d > 0.0 else 1.0), p.y - 1.0, 1.0, 1.0), Color("#1A1418"))
		else:
			var step: float = roundf(fmod(_t * 6.0, 2.0))
			cv.draw_rect(Rect2(p.x - 3.0, p.y - 4.0, 7.0, 3.0), PixelCanvas.edge(CRAB))
			cv.draw_rect(Rect2(p.x - 2.0, p.y - 3.0, 5.0, 2.0), CRAB)
			# Клешни и ножки.
			cv.draw_rect(Rect2(p.x - 5.0, p.y - 5.0, 2.0, 2.0), CRAB)
			cv.draw_rect(Rect2(p.x + 4.0, p.y - 5.0, 2.0, 2.0), CRAB)
			cv.draw_rect(Rect2(p.x - 3.0 + step, p.y - 1.0, 1.0, 1.0), CRAB.darkened(0.3))
			cv.draw_rect(Rect2(p.x + 2.0 - step, p.y - 1.0, 1.0, 1.0), CRAB.darkened(0.3))
			cv.draw_rect(Rect2(p.x - 1.0, p.y - 5.0, 1.0, 1.0), Color("#1A1418"))
			cv.draw_rect(Rect2(p.x + 1.0, p.y - 5.0, 1.0, 1.0), Color("#1A1418"))
