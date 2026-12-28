class_name StrangeFolk
extends Node2D
## Странные существа Мурры (docs/strange_folk.md, сказка «Звёздное зёрнышко 2»).
##
## Пыхтуны — белые стёганые малыши с баллонами воздуха за спиной: Пых (гладкий, с
## усиком-шлангом) и Пух (с гребнем). Живут под землёй: вылезают посмотреть, что делает
## котик, пыхтят и ныряют обратно. Надувашки — Мак (красный, с колпаком) и Роза (розовая,
## куполом): в сухую пору лежат сдутыми, пыхтуны надувают их своим воздухом; надутые стоят
## и смотрят, а на воде ложатся и плывут. Смотритель — медное лицо с красными глазами и
## подзорной трубой: стоит в своём домике и глядит на всех сверху. Колесо воды — обод с
## лопастями, на каждой стоит котик-работник в фартуке: хор крутит колесо и поёт.
##
## В игре существа только наблюдают: изредка появляются неподалёку от своего героя, смотрят
## на него и прячутся, если подойти. Они у каждого игрока свои (как рыбки WaterLife): по
## сети не ездят, в сохранение не идут, ни с чем не сталкиваются и ничего в мире не меняют.
## Съёмка (tools/llm_play.gd, setup "folk") ставит и ведёт их сама — тогда наблюдатели
## не приходят.
##
## Пыхтуны несут яйца (идея владельца: они вроде рептилий): их гнёзда — растения мира
## (Plant "nest", яйца считает хост), а у каждого гнезда сидит сторож-пыхтун и греет кладку.
## Сторож — тоже только рисунок: подойдёшь ближе WATCH_SHY — ныряет в землю, отойдёшь —
## вылезает; ночью спит под землёй (tick_sitters).

const PUFFERS: Array = ["pyh", "puh"]
const BLOATS: Array = ["mak", "roza"]
## Колесо воды: обод с лопастями, на каждой лопасти стоит котик-работник — белый, в фартуке.
const WHEEL_BLADES: int = 12
const WHEEL_RIM: float = 38.0
const WHEEL_TOOTH: float = 6.0
const C_WHEEL: Color = Color("#DCCBE8")
const C_WHEEL_D: Color = Color("#8E7AA6")
const C_HUB: Color = Color("#3A3448")

## Наблюдатели: первый раз — не раньше, потом — раз в столько секунд игры (от и до).
const WATCH_FIRST: Vector2 = Vector2(80.0, 160.0)
const WATCH_EVERY: Vector2 = Vector2(170.0, 340.0)
## Сколько секунд пыхтун смотрит на героя и как близко тот может подойти, px.
const WATCH_TIME: Vector2 = Vector2(9.0, 16.0)
const WATCH_SHY: float = 60.0
## На каком расстоянии от героя вылезают (клеток) и как часто вместе с надувашкой.
const WATCH_NEAR: int = 8
const WATCH_FAR: int = 13
const WATCH_BLOAT_CHANCE: float = 0.3
## Сторожа гнёзд: гнёзда дальше этого от героя не стережём (их и не видно), px; на сколько
## px от гнезда сидит сторож (пыхтун шириной 28 px: ближе — заслонит кладку).
const NEST_VIEW: float = 560.0
const NEST_SIDE: float = 28.0

const GRAVITY: float = 520.0
const MAX_FALL: float = 280.0
const WALK_SPEED: float = 26.0
const RISE_TIME: float = 0.75
const PUFFER_SIZE: Vector2 = Vector2(10.0, 8.0)
const BLOAT_SIZE: Vector2 = Vector2(10.0, 10.0)
## Рисунок крупнее своей пиксельной сетки: пыхтун — по колено котику, надувашка — выше него.
const PUFFER_ZOOM: float = 1.4
const BLOAT_ZOOM: float = 1.25
const WATCHER_ZOOM: float = 1.25

const C_WHITE: Color = Color("#F4F0EA")
const C_SHADE: Color = Color("#D2CAC6")
const C_SEAM: Color = Color("#B4AAAE")
const C_OUT: Color = Color("#6A6076")
const C_DARK: Color = Color("#1A1420")
const C_TANK: Color = Color("#23466B")
const C_TANK_HI: Color = Color("#4A7CAE")
const C_METAL: Color = Color("#9AA0AE")
const C_FACE_PYH: Color = Color("#E89A7A")
const C_FACE_PUH: Color = Color("#B492D2")
const C_LIPS: Color = Color("#D8362E")
const C_RED: Color = Color("#E04A34")
const C_RED_D: Color = Color("#B0342A")
const C_RED_HI: Color = Color("#FF9072")
const C_PINK: Color = Color("#F2B6D2")
const C_PINK_D: Color = Color("#D88AB2")
const C_PINK_HI: Color = Color("#FCE2EE")
const C_MASK: Color = Color("#F0ECF6")
const C_FUR: Color = Color("#241E36")
const C_FUR_HI: Color = Color("#3E3660")
const C_ROZA_FACE: Color = Color("#BCAACC")
const C_COPPER: Color = Color("#B5654A")
const C_COPPER_D: Color = Color("#8A4634")
const C_COPPER_HI: Color = Color("#E3A07E")
const C_EYE: Color = Color("#FF5A2A")
const C_DUST: Color = Color("#E6CF9A")
const C_PUFF: Color = Color("#FFFFFF")


## Одно существо. pos — ступни (низ по центру), px мира.
class Being:
	var kind: String = "pyh"
	var name: String = ""
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var facing: int = 1
	## 0 — под землёй, 1 — вылез целиком.
	var out: float = 1.0
	var out_to: float = 1.0
	## Надувашка: 0 — сдута, 1 — надута.
	var air: float = 1.0
	var air_to: float = 1.0
	var air_rate: float = 0.6
	var goal_x: float = NAN
	var speed: float = 26.0
	## Куда смотрит (INF — на героя).
	var look: Vector2 = Vector2.INF
	var puff_t: float = 0.0
	var puff_at: Vector2 = Vector2.ZERO
	var puff_cd: float = 0.0
	var talk_t: float = 0.0
	var drift: float = 0.0
	## Струя несёт вверх с такой скоростью, px/с (0 — не несёт).
	var lift: float = 0.0
	## Надувашка: 0 — стоит, 1 — лежит на воде.
	var lie: float = 0.0
	var wob: float = 0.0
	var step: float = 0.0
	var t: float = 0.0
	var scope: bool = true
	## Смотритель: 0 — глаза погасли (спит), 1 — горят.
	var eyes: float = 1.0
	var eyes_to: float = 1.0
	var ambient: bool = false
	var life: float = 0.0
	var leaving: bool = false
	var gone: bool = false
	var on_ground: bool = false
	var wet: bool = false
	## Колесо: обороты в секунду (сейчас и к чему идёт) и узел с ободом и котиками.
	var spin: float = 0.0
	var spin_to: float = 0.0
	var node: Node2D = null


## Узел существ этого процесса (один на мир).
static var live: StrangeFolk = null

var beings: Array[Being] = []
## Облачка воздуха, пыль и капли: {"pos", "vel", "t", "life", "col", "r", "g"} (g — тяжесть капли).
var puffs: Array = []
## Струи воды (гейзер бьёт вверх, водопад льётся вниз): id → {"at", "power", "left", "down", "wide"}.
## Это только брызги для глаз: уровень воды в мире они не меняют.
var spouts: Dictionary = {}
## Съёмка ведёт существ сама: наблюдатели не приходят.
var staged: bool = false

var _under: Node2D = null
var _glow: Node2D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _watch_in: float = 0.0
var _world_key: String = ""
var _clock: float = 0.0
## Сторожа гнёзд пыхтунов: номер растения-гнезда → Being.
var _sitters: Dictionary = {}


## Узел существ для съёмки и сценариев: создаёт, если его ещё нет, и выключает наблюдателей.
static func stage() -> StrangeFolk:
	if live == null or not is_instance_valid(live):
		var node: StrangeFolk = StrangeFolk.new()
		World.add_world_node(node)
	live.staged = true
	live._drop_ambient()
	return live


func _enter_tree() -> void:
	live = self


func _exit_tree() -> void:
	if live == self:
		live = null


func _ready() -> void:
	add_to_group("strange_folk")
	z_index = 4
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_rng.randomize()
	_watch_in = _rng.randf_range(WATCH_FIRST.x, WATCH_FIRST.y)
	# Вылезающий из земли пыхтун рисуется под тайлами: земля сама закрывает то, что ещё в ней.
	_under = Node2D.new()
	_under.name = "Under"
	_under.z_as_relative = false
	_under.z_index = -2
	_under.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_under.draw.connect(_paint_under)
	add_child(_under)
	# Глаза Смотрителя светятся и ночью (материал эмиссии, как у Радужного кота).
	_glow = Node2D.new()
	_glow.name = "Glow"
	_glow.z_as_relative = false
	_glow.z_index = 6
	_glow.draw.connect(_paint_glow)
	add_child(_glow)


# ------------------------------------------------------------------ ПРИКАЗЫ

func find(being_name: String) -> Being:
	for b in beings:
		if b.name == being_name and not b.gone:
			return b
	return null


## Поставить существо: kind — "pyh", "puh", "mak", "roza" или "watcher"; at — ступни, px мира.
func spawn(kind: String, being_name: String, at: Vector2) -> Being:
	var b: Being = Being.new()
	b.kind = kind
	b.name = being_name
	b.pos = at
	b.speed = WALK_SPEED
	if kind == "wheel":
		b.node = _make_wheel(at)
	beings.append(b)
	return b


## Узел колеса: обод рисует он сам, котики — его дети, стоят на лопастях головой наружу.
func _make_wheel(at: Vector2) -> Node2D:
	var wheel: Node2D = Node2D.new()
	wheel.name = "Wheel"
	wheel.position = at
	wheel.z_index = 1
	wheel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	wheel.draw.connect(_paint_wheel.bind(wheel))
	add_child(wheel)
	for k in WHEEL_BLADES:
		var a: float = TAU * float(k) / float(WHEEL_BLADES)
		var cat: Node2D = Node2D.new()
		cat.position = Vector2(0.0, -(WHEEL_RIM + WHEEL_TOOTH + 11.0)).rotated(a)
		cat.rotation = a
		cat.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		cat.draw.connect(_paint_wheel_cat.bind(cat, float(k)))
		wheel.add_child(cat)
	return wheel


func _paint_wheel(wheel: Node2D) -> void:
	if not PixelCanvas.can_draw():
		return
	for k in WHEEL_BLADES:
		wheel.draw_set_transform(Vector2.ZERO, TAU * float(k) / float(WHEEL_BLADES), Vector2.ONE)
		wheel.draw_rect(Rect2(-5.0, -(WHEEL_RIM + WHEEL_TOOTH) - 1.0, 10.0, WHEEL_TOOTH + 3.0), C_WHEEL_D)
		wheel.draw_rect(Rect2(-4.0, -(WHEEL_RIM + WHEEL_TOOTH), 8.0, WHEEL_TOOTH + 2.0), C_WHEEL)
	wheel.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	wheel.draw_arc(Vector2.ZERO, WHEEL_RIM - 5.0, 0.0, TAU, 64, C_WHEEL_D, 13.0)
	wheel.draw_arc(Vector2.ZERO, WHEEL_RIM - 5.0, 0.0, TAU, 64, C_WHEEL, 10.0)
	wheel.draw_arc(Vector2.ZERO, WHEEL_RIM - 2.0, -0.6, 0.9, 16, Color("#F4ECFA"), 2.0)
	for k in 4:
		var a: float = PI * 0.25 + PI * 0.5 * float(k)
		wheel.draw_line(Vector2.ZERO, Vector2(WHEEL_RIM - 10.0, 0.0).rotated(a), C_WHEEL_D, 3.0)
	wheel.draw_circle(Vector2.ZERO, 8.0, C_WHEEL_D)
	wheel.draw_circle(Vector2.ZERO, 6.0, C_HUB)


func _paint_wheel_cat(cat: Node2D, k: float) -> void:
	if not PixelCanvas.can_draw():
		return
	# Котики на лопастях — работники хозяйства: белые, в цветных фартуках (Workers.draw_cat).
	var breath: float = _clock + k * 0.7
	var lay: Dictionary = Avatar.layout(Workers.look(), 1 if int(k) % 2 == 0 else -1, 0.0, breath, 0.0, false, false)
	Workers.draw_cat(cat, lay, int(k), breath)


## Приказ съёмки (или сценария) одному существу — словарь:
##   name, kind, at [x, y] — кто и где (нет такого — появится);
##   out 0|1 — нырнуть в землю или вылезти; air 0…1 и sec — сдуть или надуть за столько секунд;
##   now true — без перехода; walk x — идти к столбцу px; puff {"at": [x, y], "sec": с} — дуть;
##   drift px/с — плыть по воде; face ±1; look [x, y] или false; talk с — шевелить ртом;
##   scope true|false — труба Смотрителя; eyes 0…1 — его глаза гаснут или загораются;
##   remove true — убрать.
func order(o: Dictionary) -> void:
	if o.has("spout"):
		# Струя: {"id", "at": [x, y], "sec": с, "power": px/с, "down": true — водопад, "wide": px}.
		var sp: Dictionary = o["spout"]
		var sid: String = String(sp.get("id", "spout"))
		if float(sp.get("sec", 1.0)) <= 0.0:
			spouts.erase(sid)
		else:
			var sat: Array = sp.get("at", [0, 0])
			spouts[sid] = {"at": Vector2(float(sat[0]), float(sat[1])), "power": float(sp.get("power", 420.0)),
					"left": float(sp["sec"]) if sp.has("sec") else 1.0, "down": bool(sp.get("down", false)),
					"wide": float(sp.get("wide", 6.0))}
		return
	var being_name: String = String(o.get("name", ""))
	var b: Being = find(being_name)
	if b == null:
		if not o.has("kind") or not o.has("at"):
			return
		b = spawn(String(o["kind"]), being_name, Vector2(float(o["at"][0]), float(o["at"][1])))
	elif o.has("at"):
		b.pos = Vector2(float(o["at"][0]), float(o["at"][1]))
		b.vel = Vector2.ZERO
	var now: bool = bool(o.get("now", false))
	if o.has("out"):
		b.out_to = clampf(float(o["out"]), 0.0, 1.0)
		if now:
			b.out = b.out_to
		else:
			_dust(b, 6)
	if o.has("air"):
		b.air_to = clampf(float(o["air"]), 0.0, 1.0)
		b.air_rate = absf(b.air_to - b.air) / maxf(0.05, float(o.get("sec", 1.5)))
		if now:
			b.air = b.air_to
	if o.has("walk"):
		b.goal_x = float(o["walk"])
	if o.has("speed"):
		b.speed = float(o["speed"])
	if o.has("puff"):
		var p: Dictionary = o["puff"]
		var at: Array = p.get("at", [b.pos.x + 40.0 * b.facing, b.pos.y - 10.0])
		b.puff_at = Vector2(float(at[0]), float(at[1]))
		b.puff_t = float(p.get("sec", 1.2))
	if o.has("drift"):
		b.drift = float(o["drift"])
	if o.has("lift"):
		b.lift = float(o["lift"])
	if o.has("spin"):
		b.spin_to = float(o["spin"])
	if o.has("face"):
		b.facing = 1 if float(o["face"]) >= 0.0 else -1
		b.look = Vector2(b.pos.x + 4000.0 * b.facing, b.pos.y)
	if o.has("look"):
		var lk = o["look"]
		b.look = Vector2(float(lk[0]), float(lk[1])) if lk is Array and lk.size() == 2 else Vector2.INF
	if o.has("talk"):
		b.talk_t = float(o["talk"])
	if o.has("scope"):
		b.scope = bool(o["scope"])
	if o.has("eyes"):
		b.eyes_to = clampf(float(o["eyes"]), 0.0, 1.0)
		if now:
			b.eyes = b.eyes_to
	if bool(o.get("remove", false)):
		b.gone = true


## Убрать всех (съёмка закончилась).
func clear() -> void:
	for b in beings:
		_free_node(b)
	beings.clear()
	puffs.clear()
	spouts.clear()


## Точка над головой существа (для облачка реплики); INF — такого нет.
func head_of(being_name: String) -> Vector2:
	var b: Being = find(being_name)
	if b == null:
		return Vector2.INF
	return b.pos + Vector2(0.0, -_height(b) - 6.0)


## Что сейчас с существами: для режиссёра и проверок.
func report() -> Array:
	var rows: Array = []
	for b in beings:
		if b.gone:
			continue
		rows.append({"name": b.name, "kind": b.kind, "at": [snappedf(b.pos.x, 0.1), snappedf(b.pos.y, 0.1)],
				"out": snappedf(b.out, 0.01), "air": snappedf(b.air, 0.01), "lie": snappedf(b.lie, 0.01),
				"wet": b.wet, "ground": b.on_ground, "facing": b.facing, "ambient": b.ambient})
	return rows


func _free_node(b: Being) -> void:
	if b.node != null and is_instance_valid(b.node):
		b.node.queue_free()
	b.node = null


func _height(b: Being) -> float:
	if b.kind == "wheel":
		return WHEEL_RIM + WHEEL_TOOTH + 24.0
	if b.kind in BLOATS:
		return lerpf(_tall(b), 10.0, b.lie) * BLOAT_ZOOM
	if b.kind == "watcher":
		return 24.0 * WATCHER_ZOOM
	return 22.0 * PUFFER_ZOOM


## Рост надувашки в пикселях рисунка: от мешка на земле до полного.
func _tall(b: Being) -> float:
	return lerpf(5.0, 40.0 if b.kind == "mak" else 35.0, _ease(b.air))


static func _ease(x: float) -> float:
	var k: float = clampf(x, 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)


# ------------------------------------------------------------------ ЖИЗНЬ

func _process(delta: float) -> void:
	var hero = UI.player
	var hp: Vector2 = hero.global_position if hero != null and is_instance_valid(hero) else Vector2.INF
	_tick_watchers(delta, hero, hp)
	# Сторожа гнёзд сами появляются только в игре: в сценариях, автотестах и на съёмке
	# (TestEnv) их ставит тот, кто зовёт tick_sitters. Уже поставленные живут по общим правилам.
	if (PixelCanvas.can_draw() and not TestEnv.active()) or not _sitters.is_empty():
		tick_sitters(hp)
	_clock += delta
	for b in beings:
		if b.gone:
			continue
		b.t += delta
		if b.kind == "wheel":
			# Колесо разгоняется и тормозит плавно; котики едут вместе с ободом.
			b.spin = move_toward(b.spin, b.spin_to, 1.1 * delta)
			if b.node != null and is_instance_valid(b.node):
				b.node.rotation += b.spin * TAU * delta
				for cat in b.node.get_children():
					(cat as Node2D).queue_redraw()
			continue
		b.talk_t = maxf(0.0, b.talk_t - delta)
		b.wob = maxf(0.0, b.wob - delta * 1.6)
		b.eyes = move_toward(b.eyes, b.eyes_to, 2.2 * delta)
		var aim: Vector2 = b.look if b.look.is_finite() else hp
		if aim.is_finite() and is_nan(b.goal_x) and absf(aim.x - b.pos.x) > 3.0 and absf(b.drift) < 1.0:
			b.facing = 1 if aim.x > b.pos.x else -1
		if b.kind in PUFFERS:
			_live_puffer(b, delta)
		elif b.kind in BLOATS:
			_live_bloat(b, delta)
		if b.ambient:
			_live_ambient(b, delta, hp)
	var kept: Array[Being] = []
	for b in beings:
		if not b.gone:
			kept.append(b)
		else:
			_free_node(b)
	beings = kept
	_tick_spouts(delta)
	for p in puffs:
		p["t"] = float(p["t"]) + delta
		var g: float = float(p.get("g", 0.0))
		if g > 0.0:
			p["vel"] = (p["vel"] as Vector2) + Vector2(0.0, g * delta)
			p["pos"] = (p["pos"] as Vector2) + (p["vel"] as Vector2) * delta
			# Капля долетела до воды или земли — гаснет.
			if float(p["t"]) > 0.12 and World.get_tile_v(World.world_to_cell(p["pos"])) != IDs.T.AIR:
				p["t"] = p["life"]
		else:
			p["pos"] = (p["pos"] as Vector2) + (p["vel"] as Vector2) * delta
			p["vel"] = (p["vel"] as Vector2) * maxf(0.0, 1.0 - 1.8 * delta)
	puffs = puffs.filter(func(x: Dictionary) -> bool: return float(x["t"]) < float(x["life"]))
	queue_redraw()
	_under.queue_redraw()
	_glow.queue_redraw()


func _live_puffer(b: Being, delta: float) -> void:
	var was: float = b.out
	b.out = move_toward(b.out, b.out_to, delta / RISE_TIME)
	if b.out != was and int(b.t * 12.0) != int((b.t - delta) * 12.0):
		_dust(b, 1)
	if b.out < 1.0:
		b.vel = Vector2.ZERO
		return
	var vx: float = 0.0
	if not is_nan(b.goal_x):
		var dx: float = b.goal_x - b.pos.x
		if absf(dx) < 1.5:
			b.goal_x = NAN
		else:
			b.facing = 1 if dx > 0.0 else -1
			vx = signf(dx) * b.speed
			b.step += absf(vx) * delta * 0.35
	b.vel.x = vx
	b.vel.y = minf(b.vel.y + GRAVITY * delta, MAX_FALL)
	_move(b, PUFFER_SIZE, delta)
	# Ступенька в одну клетку пыхтуну не помеха: перебирается.
	if vx != 0.0 and b.on_ground and absf(b.vel.x) < 0.5:
		b.pos.y -= float(World.TILE)
		b.pos.x += signf(vx) * 2.0
	if b.puff_t > 0.0:
		b.puff_t -= delta
		b.puff_cd -= delta
		if b.puff_cd <= 0.0:
			b.puff_cd = 0.11
			var mouth: Vector2 = b.pos + Vector2(11.0 * b.facing, -14.0) * PUFFER_ZOOM
			var dir: Vector2 = (b.puff_at - mouth).normalized()
			dir = dir.rotated(_rng.randf_range(-0.22, 0.22))
			puffs.append({"pos": mouth, "vel": dir * _rng.randf_range(70.0, 110.0), "t": 0.0,
					"life": _rng.randf_range(0.55, 0.9), "col": C_PUFF, "r": 1.0})


func _live_bloat(b: Being, delta: float) -> void:
	var was: float = b.air
	b.air = move_toward(b.air, b.air_to, b.air_rate * delta)
	if b.air != was:
		b.wob = 1.0
	b.out = move_toward(b.out, b.out_to, delta / RISE_TIME)
	if b.out < 1.0:
		b.vel = Vector2.ZERO
		return
	var depth: float = _water_depth(b.pos + Vector2(0.0, -5.0))
	var was_wet: bool = b.wet
	b.wet = depth > -1.0
	if b.wet and not was_wet and b.vel.y > 120.0:
		_splash(b.pos + Vector2(0.0, -4.0), 16)
	if b.lift > 0.0:
		# Струя фонтана несёт вверх: лежит на ней, как на воде.
		b.vel.y = move_toward(b.vel.y, -b.lift, 360.0 * delta)
		b.vel.x = move_toward(b.vel.x, b.drift, 120.0 * delta)
		b.lie = move_toward(b.lie, 1.0, delta * 2.2)
		_move(b, BLOAT_SIZE, delta)
		return
	if b.wet and b.air > 0.3:
		# Надутое не тонет: поднимается к поверхности и качается на ней.
		var want: float = clampf(-(depth - 3.0) * 9.0, -110.0, 70.0) + sin(b.t * 2.6) * 5.0
		b.vel.y = move_toward(b.vel.y, want, 520.0 * delta)
		b.vel.x = move_toward(b.vel.x, b.drift, 120.0 * delta)
	else:
		b.vel.y = minf(b.vel.y + GRAVITY * (0.35 if b.wet else 1.0) * delta, MAX_FALL)
		b.vel.x = move_toward(b.vel.x, 0.0 if b.on_ground else b.drift, 160.0 * delta)
	b.lie = move_toward(b.lie, 1.0 if b.wet and b.air > 0.3 else 0.0, delta * 2.2)
	if absf(b.vel.x) > 4.0:
		b.facing = 1 if b.vel.x > 0.0 else -1
	_move(b, BLOAT_SIZE, delta)


func _move(b: Being, size: Vector2, delta: float) -> void:
	var half: float = size.y * 0.5
	var res: Dictionary = World.move_body(b.pos + Vector2(0.0, -half), b.vel * delta, size)
	b.pos = (res["position"] as Vector2) + Vector2(0.0, half)
	b.on_ground = false
	if bool(res["hit_y"]):
		b.on_ground = b.vel.y > 0.0
		b.vel.y = 0.0
	if bool(res["hit_x"]):
		b.vel.x = 0.0


## Глубина точки под поверхностью воды, px; меньше −1 — точка не в воде.
func _water_depth(p: Vector2) -> float:
	var c: Vector2i = World.world_to_cell(p)
	if World.get_tile_v(c) != IDs.T.WATER:
		return -1000.0
	var top: Vector2i = c
	while World.get_tile(top.x, top.y - 1) == IDs.T.WATER and c.y - top.y < 48:
		top.y -= 1
	var lvl: float = float(World.fluid_level(top)) / float(World.FLUID_MAX)
	if lvl <= 0.0:
		lvl = 1.0
	return p.y - (float((top.y + 1) * World.TILE) - lvl * float(World.TILE))


## Брызги от всплеска в точке at.
func _splash(at: Vector2, n: int) -> void:
	for k in n:
		puffs.append({"pos": at + Vector2(_rng.randf_range(-7.0, 7.0), 0.0),
				"vel": Vector2(_rng.randf_range(-70.0, 70.0), _rng.randf_range(-190.0, -80.0)), "t": 0.0,
				"life": _rng.randf_range(0.5, 0.9), "col": Color("#DFF4FF"), "r": 1.0, "g": 520.0})


## Струи: каждый кадр — новые капли. Вверх они летят дугой и падают, вниз — льются полосой.
func _tick_spouts(delta: float) -> void:
	for sid in spouts.keys():
		var sp: Dictionary = spouts[sid]
		sp["left"] = float(sp["left"]) - delta
		if float(sp["left"]) <= 0.0:
			spouts.erase(sid)
			continue
		var at: Vector2 = sp["at"]
		var power: float = float(sp["power"])
		var wide: float = float(sp["wide"])
		for k in 7:
			var col: Color = Color("#8FD0F2").lerp(Color("#F2FBFF"), _rng.randf())
			var drop: Dictionary = {"pos": at + Vector2(_rng.randf_range(-wide, wide), 0.0), "t": 0.0, "col": col,
					"r": _rng.randf_range(0.6, 1.3)}
			if bool(sp["down"]):
				drop["vel"] = Vector2(_rng.randf_range(-10.0, 10.0), power * _rng.randf_range(0.8, 1.1))
				drop["g"] = 260.0
				drop["life"] = _rng.randf_range(2.2, 3.2)
			else:
				drop["vel"] = Vector2(_rng.randf_range(-34.0, 34.0), -power * _rng.randf_range(0.72, 1.0))
				drop["g"] = 560.0
				drop["life"] = _rng.randf_range(1.6, 2.4)
			puffs.append(drop)


func _dust(b: Being, n: int) -> void:
	for k in n:
		puffs.append({"pos": b.pos + Vector2(_rng.randf_range(-8.0, 8.0), -1.0),
				"vel": Vector2(_rng.randf_range(-26.0, 26.0), _rng.randf_range(-46.0, -14.0)), "t": 0.0,
				"life": _rng.randf_range(0.35, 0.7), "col": C_DUST, "r": 1.0})


# ------------------------------------------------------------------ НАБЛЮДАТЕЛИ

## Изредка неподалёку от героя вылезают пыхтуны — посмотреть. Подойдёшь — пыхнут и нырнут.
func _tick_watchers(delta: float, hero, hp: Vector2) -> void:
	var key: String = "%s:%d" % [String(World.biome), int(World.world_seed)]
	if key != _world_key:
		_world_key = key
		_drop_ambient()
	if staged or Game.scenario_mode or TestEnv.active() or not PixelCanvas.can_draw() or not hp.is_finite():
		return
	if hero.dead or hero.house != null or Game.is_night():
		return
	for b in beings:
		if b.ambient:
			return
	_watch_in -= delta
	if _watch_in > 0.0:
		return
	_watch_in = _rng.randf_range(WATCH_EVERY.x, WATCH_EVERY.y)
	var side: int = 1 if _rng.randf() < 0.5 else -1
	for attempt in 2:
		var cx: int = World.world_to_cell(hp).x + side * _rng.randi_range(WATCH_NEAR, WATCH_FAR)
		var feet: Vector2 = _ground_spot(cx, World.world_to_cell(hp).y)
		if feet.is_finite():
			_send_watchers(feet, side)
			return
		side = -side
	_watch_in = 20.0   # места не нашлось — попробуем скоро


## Ступни на земле в столбце cx рядом с рядом near_y: под лапами твёрдо, две клетки над — воздух.
func _ground_spot(cx: int, near_y: int) -> Vector2:
	if cx < 2 or cx >= World.W - 2:
		return Vector2.INF
	for y in range(near_y - 5, near_y + 7):
		if not World.is_solid_cell(Vector2i(cx, y)):
			continue
		for up in [1, 2]:
			if World.get_tile(cx, y - up) != IDs.T.AIR:
				return Vector2.INF
		if World.machines.has(Vector2i(cx, y - 1)):
			return Vector2.INF
		return Vector2(float(cx * World.TILE) + 8.0, float(y * World.TILE))
	return Vector2.INF


func _send_watchers(feet: Vector2, side: int) -> void:
	var stay: float = _rng.randf_range(WATCH_TIME.x, WATCH_TIME.y)
	var kinds: Array = PUFFERS.duplicate()
	if _rng.randf() < 0.5:
		kinds.reverse()
	var count: int = 2 if _rng.randf() < 0.6 else 1
	var with_bloat: bool = _rng.randf() < WATCH_BLOAT_CHANCE
	for k in count:
		var b: Being = spawn(String(kinds[k]), "", feet + Vector2(float(k * 22 * side), 0.0))
		b.ambient = true
		b.out = 0.0
		b.out_to = 1.0
		b.life = stay + float(k) * 0.4
		_dust(b, 6)
	if with_bloat:
		var f: Being = spawn(String(BLOATS[_rng.randi_range(0, 1)]), "", feet + Vector2(float(-20 * side), 0.0))
		f.ambient = true
		f.air = 0.0
		f.air_to = 0.0
		f.life = stay + 1.2


func _live_ambient(b: Being, delta: float, hp: Vector2) -> void:
	b.life -= delta
	var near: bool = hp.is_finite() and hp.distance_to(b.pos) < WATCH_SHY
	if b.kind in PUFFERS:
		# Вылез — подул на надувашку рядом (если она есть) или просто пыхнул в сторону героя.
		if not b.leaving and b.out >= 1.0 and b.puff_t <= 0.0 and b.t > 1.4 and b.t - delta <= 1.4:
			var target: Vector2 = hp if hp.is_finite() else b.pos + Vector2(40.0 * b.facing, -10.0)
			for o in beings:
				# Ту, что уже уходит, не надувает: надутая под землёй осталась бы там насовсем.
				if o.ambient and not o.leaving and o.kind in BLOATS:
					target = o.pos + Vector2(0.0, -8.0)
					o.air_to = 1.0
					o.air_rate = 0.55
			b.puff_at = target
			b.puff_t = 1.6
		if not b.leaving and (near or b.life <= 0.0):
			b.leaving = true
			b.out_to = 0.0
			_dust(b, 6)
		if b.leaving and b.out <= 0.0:
			b.gone = true
	else:
		if not b.leaving and (near or b.life <= 0.0):
			b.leaving = true
			b.air_to = 0.0
			b.air_rate = 1.4
		if b.leaving and b.air <= 0.0:
			b.out_to = 0.0
			if b.out <= 0.0:
				b.gone = true


func _drop_ambient() -> void:
	for b in beings:
		if b.ambient:
			b.gone = true
	drop_sitters()


# ------------------------------------------------------------------ СТОРОЖА ГНЁЗД

## У каждого гнезда пыхтунов неподалёку от героя (точка hp) сидит сторож и смотрит на кладку.
## Герой ближе WATCH_SHY к гнезду или ночь — сторож под землёй; иначе — снаружи. Гнездо ушло
## из вида, пропало или спрятано — сторожа нет. Съёмка (staged) ведёт существ сама: сторожей
## не ставим.
func tick_sitters(hp: Vector2) -> void:
	if staged or not hp.is_finite():
		drop_sitters()
		return
	var seen: Dictionary = {}
	for p in World.plants:
		# Гнездо, спрятанное съёмкой (llm_play, setup "hide"), сторожа не держит.
		if not is_instance_valid(p) or String(p.kind) != "nest" or not bool(p.alive) or not bool(p.visible):
			continue
		var at: Vector2 = p.global_position
		if at.distance_to(hp) > NEST_VIEW:
			continue
		var i: int = int(p.index)
		seen[i] = true
		var b: Being = _sitters.get(i)
		if b == null or b.gone:
			var side: float = _sitter_side(at, i)
			if side == 0.0:
				continue   # рядом с гнездом нет ровного места — сторож не вылезает
			b = spawn(String(PUFFERS[i % 2]), "", at + Vector2(side, 0.0))
			b.out = 0.0
			b.out_to = 0.0
			b.look = at + Vector2(0.0, -6.0)
			b.facing = -1 if side > 0.0 else 1
			_sitters[i] = b
		var want: float = 0.0 if hp.distance_to(at) < WATCH_SHY or Game.is_night() else 1.0
		if b.out_to != want:
			b.out_to = want
			_dust(b, 5)
	for i in _sitters.keys():
		if not seen.has(i):
			(_sitters[i] as Being).gone = true
			_sitters.erase(i)


## С какой стороны от гнезда (его основание — at) сядет сторож: сдвиг по x, px. Два соседних
## столбца должны быть вровень с гнездом — земля под лапами, над ней две пустые клетки без
## построек. Чётные гнёзда сторожат справа, нечётные слева; 0 — сесть негде.
func _sitter_side(at: Vector2, i: int) -> float:
	var ground: Vector2i = World.world_to_cell(at)
	var first: int = 1 if i % 2 == 0 else -1
	for dir in [first, -first]:
		var level: bool = true
		for step in [1, 2]:
			var c: Vector2i = ground + Vector2i(int(dir) * int(step), 0)
			if not World.is_solid_cell(c) or World.machines.has(c + Vector2i(0, -1)) \
					or World.get_tile(c.x, c.y - 1) != IDs.T.AIR or World.get_tile(c.x, c.y - 2) != IDs.T.AIR:
				level = false
		if level:
			return NEST_SIDE * float(dir)
	return 0.0


## Сторож гнезда с номером растения i (null — нет).
func sitter(i: int) -> Being:
	var b: Being = _sitters.get(i)
	return b if b != null and not b.gone else null


func drop_sitters() -> void:
	for i in _sitters.keys():
		(_sitters[i] as Being).gone = true
	_sitters.clear()


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	for b in beings:
		if not b.gone and b.out >= 1.0 and b.kind != "wheel":
			_paint(self, b)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for p in puffs:
		var k: float = float(p["t"]) / float(p["life"])
		var col: Color = p["col"]
		col.a = (1.0 - k) * 0.85
		var r: float = roundf(1.0 + 3.0 * k)
		if float(p.get("g", 0.0)) > 0.0:
			r = roundf(1.0 + float(p["r"]))
			col.a = 0.9 if k < 0.8 else (1.0 - k) * 4.5
		var at: Vector2 = (p["pos"] as Vector2).round()
		draw_rect(Rect2(at.x - r, at.y - r, r * 2.0, r * 2.0), col)


## Те, кто вылезает или ныряет: под тайлами, сдвинутые вниз — земля закрывает остальное.
func _paint_under() -> void:
	if not PixelCanvas.can_draw():
		return
	for b in beings:
		if not b.gone and b.out < 1.0 and b.out > 0.0 and b.kind != "wheel":
			_paint(_under, b, roundf((1.0 - _ease(b.out)) * (_height(b) + 2.0)))


func _paint_glow() -> void:
	if _glow.material == null:
		var em: Node = get_tree().get_first_node_in_group("emission")
		if em != null and em.get("glow_material") != null:
			_glow.material = em.glow_material
	for b in beings:
		if b.gone or b.kind != "watcher" or b.eyes <= 0.01:
			continue
		_glow.draw_set_transform(b.pos.round(), 0.0, Vector2(float(b.facing), 1.0) * WATCHER_ZOOM)
		var pulse: float = (0.75 + 0.25 * sin(b.t * 3.0)) * b.eyes
		for ex in [-1.0, 5.0]:
			_glow.draw_rect(Rect2(ex - 1.0, -17.0, 5.0, 4.0), Color(C_EYE.r, C_EYE.g, C_EYE.b, 0.28 * pulse))
			_glow.draw_rect(Rect2(ex, -16.0, 3.0, 2.0), Color(C_EYE.r, C_EYE.g, C_EYE.b, b.eyes))
	_glow.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _paint(cv: CanvasItem, b: Being, sink: float = 0.0) -> void:
	var at: Vector2 = b.pos.round() + Vector2(0.0, sink)
	var flip: Vector2 = Vector2(float(b.facing), 1.0)
	if b.kind in PUFFERS:
		cv.draw_set_transform(at, 0.0, flip * PUFFER_ZOOM)
		_paint_puffer(cv, b)
	elif b.kind in BLOATS:
		var tall: float = _tall(b)
		var turn: float = b.lie * PI * 0.5 * float(b.facing)
		# Лёжа плывёт серединой над точкой ступней: колпаком вперёд.
		var shift: Vector2 = Vector2(-float(b.facing) * tall * 0.5, -5.0) * b.lie * BLOAT_ZOOM
		cv.draw_set_transform(at + shift.round(), turn, flip * BLOAT_ZOOM)
		_paint_bloat(cv, b, tall)
	else:
		cv.draw_set_transform(at, 0.0, flip * WATCHER_ZOOM)
		_paint_watcher(cv, b)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Строки пикселей [y, x0, x1] (включительно): сначала тёмный контур, потом заливка.
func _shape(cv: CanvasItem, rows: Array, col: Color, edge: Color = C_OUT) -> void:
	for r in rows:
		cv.draw_rect(Rect2(float(r[1]) - 1.0, float(r[0]) - 1.0, float(r[2] - r[1]) + 3.0, 3.0), edge)
	for r in rows:
		cv.draw_rect(Rect2(float(r[1]), float(r[0]), float(r[2] - r[1]) + 1.0, 1.0), col)


func _px(cv: CanvasItem, x: float, y: float, col: Color, w: float = 1.0, h: float = 1.0) -> void:
	cv.draw_rect(Rect2(x, y, w, h), col)


func _paint_puffer(cv: CanvasItem, b: Being) -> void:
	var spiky: bool = b.kind == "puh"
	var blow: bool = b.puff_t > 0.0
	var walk: int = int(b.step) % 2 if not is_nan(b.goal_x) else 0
	var bob: float = -1.0 if blow and int(b.t * 14.0) % 2 == 0 else 0.0
	# Баллоны за спиной.
	for tx in [-8.0, -4.0]:
		_shape(cv, [[-18 + bob, tx, tx + 2], [-17 + bob, tx, tx + 2], [-16 + bob, tx, tx + 2], [-15 + bob, tx, tx + 2],
				[-14 + bob, tx, tx + 2], [-13 + bob, tx, tx + 2], [-12 + bob, tx, tx + 2]], C_TANK, C_DARK)
		_px(cv, tx, -17.0 + bob, C_TANK_HI, 1.0, 5.0)
		_px(cv, tx + 1.0, -20.0 + bob, C_METAL)
	_px(cv, -7.0, -21.0 + bob, C_DARK, 6.0, 1.0)
	# Лапки: задняя и передняя, на ходу переступают.
	var lift_a: float = -1.0 if walk == 1 else 0.0
	var lift_b: float = -1.0 if walk == 0 and not is_nan(b.goal_x) else 0.0
	_shape(cv, [[-2 + lift_a, -8, -5], [-1 + lift_a, -9, -5]], C_WHITE)
	_shape(cv, [[-2 + lift_b, 3, 6], [-1 + lift_b, 3, 8]], C_WHITE)
	# Тело — стёганый валик.
	_shape(cv, [[-11 + bob, -5, 3], [-10 + bob, -7, 5], [-9 + bob, -8, 6], [-8 + bob, -8, 6], [-7 + bob, -8, 6],
			[-6 + bob, -8, 6], [-5 + bob, -8, 6], [-4 + bob, -8, 6], [-3 + bob, -7, 5]], C_WHITE)
	_px(cv, -8.0, -4.0 + bob, C_SHADE, 15.0, 1.0)
	_px(cv, -7.0, -3.0 + bob, C_SHADE, 13.0, 1.0)
	for sx in [-5.0, -2.0, 1.0, 4.0]:
		_px(cv, sx, -10.0 + bob, C_SEAM, 1.0, 7.0)
	_px(cv, -8.0, -7.0 + bob, C_SEAM, 15.0, 1.0)
	# Гребень Пуха — по спине.
	if spiky:
		for sx in [-6.0, -2.0, 2.0]:
			_shape(cv, [[-14 + bob, sx, sx], [-13 + bob, sx, sx + 1], [-12 + bob, sx - 1, sx + 1]], C_WHITE)
	# Голова-капюшон с окошком лица.
	var cheek: int = 1 if blow else 0
	_shape(cv, [[-19 + bob, 3, 8], [-18 + bob, 2, 9], [-17 + bob, 1, 10 + cheek], [-16 + bob, 1, 10 + cheek],
			[-15 + bob, 1, 10 + cheek], [-14 + bob, 1, 10 + cheek], [-13 + bob, 1, 10 + cheek], [-12 + bob, 1, 10],
			[-11 + bob, 2, 9]], C_WHITE)
	_px(cv, 1.0, -12.0 + bob, C_SHADE, 9.0, 1.0)
	var face: Color = C_FACE_PUH if spiky else C_FACE_PYH
	_px(cv, 4.0, -17.0 + bob, C_OUT, 6.0, 6.0)
	_px(cv, 5.0, -17.0 + bob, face, 5.0, 5.0)
	_px(cv, 4.0, -16.0 + bob, face, 1.0, 3.0)
	var blink: bool = fmod(b.t + float(b.name.length()) * 0.37, 3.4) < 0.12
	if not blink:
		_px(cv, 6.0, -16.0 + bob, C_DARK)
		_px(cv, 8.0, -16.0 + bob, C_DARK)
	if blow:
		_px(cv, 8.0, -14.0 + bob, C_DARK, 2.0, 2.0)
	elif b.talk_t > 0.0 and int(b.t * 9.0) % 2 == 0:
		_px(cv, 7.0, -14.0 + bob, C_DARK, 2.0, 2.0)
	else:
		_px(cv, 7.0, -14.0 + bob, C_LIPS if spiky else C_DARK, 2.0, 1.0)
	if spiky:
		# Воротник из шипов вокруг капюшона.
		for sp in [[2, -20], [5, -22], [8, -21], [11, -18], [0, -17]]:
			_shape(cv, [[float(sp[1]) + bob, sp[0], sp[0]], [float(sp[1]) + 1.0 + bob, sp[0], sp[0] + 1]], C_WHITE)
	else:
		# Усик-шланг Пыха: качается.
		var sway: float = roundf(sin(b.t * 2.4) * 1.2)
		_px(cv, 5.0, -21.0 + bob, C_METAL, 2.0, 1.0)
		_px(cv, 5.0, -23.0 + bob, C_WHITE, 1.0, 2.0)
		_px(cv, 5.0 + sway * 0.5, -25.0 + bob, C_WHITE, 1.0, 2.0)
		_px(cv, 5.0 + sway, -27.0 + bob, C_WHITE, 1.0, 2.0)
		_px(cv, 5.0 + sway, -28.0 + bob, C_SHADE, 2.0, 1.0)


func _paint_bloat(cv: CanvasItem, b: Being, tall: float) -> void:
	var red: bool = b.kind == "mak"
	var body: Color = C_RED if red else C_PINK
	var dark: Color = C_RED_D if red else C_PINK_D
	var hi: Color = C_RED_HI if red else C_PINK_HI
	var a: float = _ease(b.air)
	var wob: float = roundf(sin(b.t * 22.0) * b.wob * 2.0)
	if a < 0.12:
		# Сдутая: мятый мешок на земле с тёмной прорезью.
		_shape(cv, [[-6, -6, 3], [-5, -10, 8], [-4, -13, 11], [-3, -15, 14], [-2, -16, 15], [-1, -16, 16]], body,
				dark.darkened(0.25))
		_px(cv, -13.0, -3.0, dark, 8.0, 1.0)
		_px(cv, -2.0, -4.0, dark, 9.0, 1.0)
		_px(cv, 4.0, -2.0, dark, 9.0, 1.0)
		_px(cv, -8.0, -5.0, hi, 4.0, 1.0)
		_px(cv, 1.0, -6.0, hi, 2.0, 1.0)
		_px(cv, 6.0, -4.0, C_DARK, 4.0, 2.0)
		return
	var h: int = int(roundf(tall))
	var half: int = int(roundf(lerpf(11.0, 8.0, a))) + int(wob)
	var rows: Array = []
	if red:
		# Мак: гроздь пузырей, сверху — остроконечный колпак с белым лицом.
		var neck: int = maxi(6, h - 15)
		for y in range(0, neck):
			var k: float = float(y) / float(maxi(1, neck))
			var hw: int = half + 1 - int(roundf(k * 3.0)) - (1 if y % 6 == 0 else 0)
			rows.append([-1 - y, -hw, hw])
		for y in range(neck, h):
			var u: float = float(y - neck) / float(maxi(1, h - neck))
			var hw2: int = int(roundf(lerpf(float(half) + 2.0, 0.0, u * u)))
			if u < 0.25:
				hw2 = int(roundf(lerpf(float(half) - 2.0, float(half) + 2.0, u / 0.25)))
			rows.append([-1 - y, -hw2, hw2])
		_shape(cv, rows, body, dark.darkened(0.3))
		for y in range(2, neck, 6):
			_px(cv, float(-half), float(-1 - y), dark, float(half * 2 + 1), 1.0)
			for lx in range(-half + 2, half - 1, 5):
				_px(cv, float(lx), float(-4 - y), hi, 2.0, 1.0)
		if a > 0.55:
			var fy: float = float(-neck - 9)
			_px(cv, -4.0, fy, C_DARK, 9.0, 9.0)
			_px(cv, -3.0, fy + 1.0, C_MASK, 7.0, 7.0)
			_px(cv, -3.0, fy + 2.0, C_DARK, 3.0, 1.0)
			_px(cv, 1.0, fy + 2.0, C_DARK, 3.0, 1.0)
			_px(cv, -2.0, fy + 4.0, C_DARK)
			_px(cv, 2.0, fy + 4.0, C_DARK)
			var open: float = 2.0 if b.talk_t > 0.0 and int(b.t * 9.0) % 2 == 0 else 1.0
			_px(cv, -1.0, fy + 6.0, C_LIPS, 3.0, open)
	else:
		# Роза: гладкий розовый купол, внутри — тёмный мех и лицо.
		for y in range(0, h):
			var top: int = h - 1 - y
			var hw3: int = half
			if top < 6:
				hw3 = maxi(1, half - int(roundf(float(6 - top) * float(6 - top) * 0.2)))
			elif y < 2:
				hw3 = half + 1
			rows.append([-1 - y, -hw3, hw3])
		_shape(cv, rows, body, dark.darkened(0.3))
		_px(cv, float(-half + 1), float(-h + 6), hi, 2.0, float(maxi(1, h - 9)))
		_px(cv, float(half - 1), float(-h + 7), dark, 1.0, float(maxi(1, h - 9)))
		if a > 0.55:
			var fur_h: float = float(maxi(1, h - 13))
			_px(cv, -3.0, float(-fur_h) - 1.0, C_FUR, 7.0, fur_h)
			_px(cv, 0.0, float(-fur_h), C_FUR_HI, 1.0, fur_h - 1.0)
			var ry: float = float(-h + 5)
			_px(cv, -4.0, ry, C_FUR, 9.0, 8.0)
			_px(cv, -3.0, ry + 1.0, C_ROZA_FACE, 7.0, 6.0)
			_px(cv, -3.0, ry, C_MASK, 7.0, 2.0)
			_px(cv, -3.0, ry + 2.0, C_DARK, 3.0, 1.0)
			_px(cv, 1.0, ry + 2.0, C_DARK, 3.0, 1.0)
			_px(cv, -2.0, ry + 3.0, C_DARK)
			_px(cv, 2.0, ry + 3.0, C_DARK)
			var open2: float = 2.0 if b.talk_t > 0.0 and int(b.t * 9.0) % 2 == 0 else 1.0
			_px(cv, -1.0, ry + 5.0, C_LIPS, 3.0, open2)
			_px(cv, -2.0, ry + 8.0, C_RED, 5.0, 2.0)


func _paint_watcher(cv: CanvasItem, b: Being) -> void:
	# Медное лицо: лоб, скулы, подбородок; глаза горят (слой свечения рисует их поверх).
	_shape(cv, [[-24, -3, 8], [-23, -5, 10], [-22, -6, 11], [-21, -6, 11], [-20, -6, 11], [-19, -6, 11],
			[-18, -6, 11], [-17, -6, 11], [-16, -6, 11], [-15, -6, 11], [-14, -6, 11], [-13, -5, 11],
			[-12, -5, 10], [-11, -5, 10], [-10, -4, 10], [-9, -4, 9], [-8, -3, 9], [-7, -2, 8],
			[-6, -1, 7], [-5, 0, 6]], C_COPPER, C_COPPER_D.darkened(0.35))
	_px(cv, -5.0, -23.0, C_COPPER_HI, 4.0, 2.0)
	_px(cv, -6.0, -21.0, C_COPPER_HI, 2.0, 6.0)
	_px(cv, 9.0, -20.0, C_COPPER_D, 3.0, 10.0)
	_px(cv, -3.0, -18.0, C_COPPER_D, 12.0, 1.0)
	var eye: Color = C_DARK.lerp(C_EYE, b.eyes)
	_px(cv, -1.0, -16.0, eye, 3.0, 2.0)
	_px(cv, 5.0, -16.0, eye, 3.0, 2.0)
	_px(cv, 3.0, -15.0, C_COPPER_D, 1.0, 4.0)
	_px(cv, 2.0, -11.0, C_COPPER_HI, 3.0, 1.0)
	var open: float = 2.0 if b.talk_t > 0.0 and int(b.t * 8.0) % 2 == 0 else 1.0
	_px(cv, 1.0, -8.0, C_DARK, 5.0, open)
	_px(cv, 1.0, -9.0, C_COPPER_D, 5.0, 1.0)
	if b.scope:
		# Подзорная труба: от глаза вперёд и вниз, на треноге.
		for k in 9:
			_px(cv, 8.0 + float(k) * 2.0, -16.0 + float(k), C_DARK, 4.0, 3.0)
		for k in 8:
			_px(cv, 9.0 + float(k) * 2.0, -15.0 + float(k), C_METAL.darkened(0.45), 2.0, 1.0)
		_px(cv, 25.0, -6.0, C_METAL, 2.0, 3.0)
		_px(cv, 17.0, -9.0, C_METAL.darkened(0.3), 1.0, 9.0)
