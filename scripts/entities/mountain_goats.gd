class_name MountainGoats
extends Node2D
## Козы-котики-альпинисты Гор (#1297, хотелка детей из docs/cats.md: «Горы — высокие скалы, обрывы,
## козы-котики-альпинисты»). Котики с козьими рожками и бородкой живут у вершин с друзами
## кристаллов (World.peak_cells): стоят на уступах, прыгают с уступа на уступ — вверх выше котика,
## — а подойдёт котик — «Мее-у!» и скачут прочь, повыше.
##
## Живность у каждого игрока своя (как рыбки озёр и белки): по сети не ездит. Где стоят вначале —
## решают вершины и сид мира, поэтому у всех в сети козы рождаются на тех же уступах.

## Прыжок: столько секунд в воздухе, не дальше HOP_REACH столбцов и не выше HOP_UP клеток.
const HOP_TIME: float = 0.55
const HOP_REACH: int = 4
const HOP_UP: int = 4
const HOP_ARC: float = 22.0
## Котик ближе — коза блеет и скачет прочь.
const SHY: float = 56.0
const BLEAT_TIME: float = 1.6
## Отдых между прыжками, с (от и до).
const REST: Vector2 = Vector2(2.5, 6.0)
## Далеко от вершины не уходит: столбцов в каждую сторону.
const HOME: int = 14
## Шкурки: основа, пятна.
const FURS: Array = [[Color("#F2EEE6"), Color("#C8B8A0")], [Color("#E0D2BC"), Color("#A88E6E")],
		[Color("#D6D6DC"), Color("#9A9AA8")]]
const OUT: Color = Color("#4A4440")
const HORN: Color = Color("#8A8078")
const HORN_HI: Color = Color("#B8AEA4")
const HOOF: Color = Color("#3E3632")
const NOSE: Color = Color("#E89AA0")

## Козы: {"pos": ноги (px мира), "home": столбец вершины, "face": 1 | -1, "rest": до прыжка, с,
## "hop": {} или {"from", "to", "t"}, "bleat": сколько ещё видно «Мее-у!», "fur": шкурка}.
var goats: Array = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: float = 0.0
## Сколько раз козы блеяли и прыгали (сценарии).
var bleats: int = 0
var hops: int = 0


func _ready() -> void:
	add_to_group("mountain_goats")
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Расселить n коз у вершин мира: по кругу вершин, на уступе рядом с друзой.
func populate(n: int, seed_v: int) -> void:
	_rng.seed = seed_v ^ 0x474F4154   # «GOAT»
	goats.clear()
	var peaks: Array = World.peak_cells
	for k in n:
		if peaks.is_empty():
			break
		var p: Vector2i = peaks[k % peaks.size()]
		for attempt in 12:
			var x: int = p.x + _rng.randi_range(-6, 6)
			if absi(x - p.x) < 2:
				continue
			var top: int = stand_y(x, World.surface[clampi(x, 0, World.W - 1)])
			if top < 0:
				continue
			goats.append({"pos": Vector2(float(x * World.TILE) + 8.0, float(top * World.TILE)), "home": p.x,
					"face": 1 if x < p.x else -1, "rest": _rng.randf_range(REST.x, REST.y), "hop": {},
					"bleat": 0.0, "fur": _rng.randi_range(0, FURS.size() - 1)})
			break


## Где в столбце x стоять у высоты near: верх твёрдой клетки, над которой две клетки воздуха
## (-1 — встать негде). Ищем от near вверх и вниз на HOP_UP + 2.
static func stand_y(x: int, near: int) -> int:
	if x < 1 or x >= World.W - 1:
		return -1
	for d in HOP_UP + 3:
		for y in [near - d, near + d]:
			if y < 3 or y >= World.H - 2:
				continue
			if World.is_solid_cell(Vector2i(x, y)) and not World.is_solid_cell(Vector2i(x, y - 1)) \
					and not World.is_solid_cell(Vector2i(x, y - 2)) and World.get_tile(x, y - 1) != IDs.T.WATER \
					and World.get_tile(x, y - 1) != IDs.T.LAVA:
				return y
	return -1


func _process(delta: float) -> void:
	# Мир пересобрали — эти козы уже не его.
	if World.mountain_goats != self:
		queue_free()
		return
	_t += delta
	var hero = UI.player
	var hp: Vector2 = hero.global_position if hero != null and is_instance_valid(hero) else Vector2.INF
	for g in goats:
		g["bleat"] = maxf(0.0, float(g["bleat"]) - delta)
		var hop: Dictionary = g["hop"]
		if not hop.is_empty():
			hop["t"] = float(hop["t"]) + delta / HOP_TIME
			if float(hop["t"]) >= 1.0:
				g["pos"] = hop["to"]
				g["hop"] = {}
				g["rest"] = _rng.randf_range(REST.x, REST.y)
			continue
		# Земли под ногами не стало (подкопали) — коза встаёт ниже.
		var cell: Vector2i = World.world_to_cell(Vector2(g["pos"]) + Vector2(0.0, 1.0))
		if not World.is_solid_cell(cell):
			var y: int = stand_y(cell.x, cell.y)
			if y >= 0:
				g["pos"] = Vector2(float(g["pos"].x), float(y * World.TILE))
		var near: bool = hp.is_finite() and Vector2(g["pos"]).distance_to(hp) < SHY
		if near and float(g["bleat"]) <= 0.0:
			g["bleat"] = BLEAT_TIME
			bleats += 1
			Sfx.play_at("cat_meow", g["pos"], -10.0, 1.35)
			_hop(g, signf(float(g["pos"].x) - hp.x))
			continue
		g["rest"] = float(g["rest"]) - delta
		if float(g["rest"]) <= 0.0:
			_hop(g, 0.0)
	queue_redraw()


## Прыгнуть на уступ рядом: away — от кого прочь (знак по x; 0 — куда угодно, чаще вверх).
func _hop(g: Dictionary, away: float) -> void:
	var from: Vector2 = g["pos"]
	var c: Vector2i = World.world_to_cell(from + Vector2(0.0, 1.0))
	var best: Vector2i = Vector2i(-1, -1)
	var best_score: float = -INF
	for dx in range(-HOP_REACH, HOP_REACH + 1):
		if dx == 0:
			continue
		if away != 0.0 and signf(float(dx)) != signf(away):
			continue
		var x: int = c.x + dx
		if absi(x - int(g["home"])) > HOME:
			continue
		var y: int = stand_y(x, c.y)
		if y < 0 or c.y - y > HOP_UP or y - c.y > HOP_UP + 2:
			continue
		# Повыше — лучше (альпинисты!), немного случая.
		var score: float = float(c.y - y) * 1.5 + _rng.randf() * 2.0
		if score > best_score:
			best_score = score
			best = Vector2i(x, y)
	if best.x < 0:
		g["rest"] = _rng.randf_range(REST.x, REST.y)
		return
	var to: Vector2 = Vector2(float(best.x * World.TILE) + 8.0, float(best.y * World.TILE))
	g["face"] = 1 if to.x > from.x else -1
	g["hop"] = {"from": from, "to": to, "t": 0.0}
	hops += 1


## Где коза сейчас (ноги): в прыжке — по дуге.
func goat_pos(g: Dictionary) -> Vector2:
	var hop: Dictionary = g["hop"]
	if hop.is_empty():
		return g["pos"]
	var t: float = clampf(float(hop["t"]), 0.0, 1.0)
	var p: Vector2 = Vector2(hop["from"]).lerp(hop["to"], t)
	p.y -= sin(PI * t) * HOP_ARC
	return p


func _draw() -> void:
	if Net.no_view:
		return
	for g in goats:
		var p: Vector2 = goat_pos(g) - global_position
		if UI.eye().distance_to(p + global_position) > 900.0:
			continue
		_draw_goat(p, int(g["face"]), FURS[int(g["fur"])], not (g["hop"] as Dictionary).is_empty())
		if float(g["bleat"]) > 0.0:
			var text: String = Tr.s("Мее-у!")
			var font: Font = ThemeDB.fallback_font
			var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
			var a: float = clampf(float(g["bleat"]) / 0.4, 0.0, 1.0)
			draw_string(font, p + Vector2(-w * 0.5, -24.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
					Color(1.0, 0.98, 0.9, a))


## Коза-котик носом в сторону face, ноги в p: туловище с пятнами, четыре ножки с копытцами (в
## прыжке поджаты), голова котика с ушками, рожки назад, бородка, хвостик торчком.
func _draw_goat(p: Vector2, face: int, fur: Array, jumping: bool) -> void:
	var base: Color = fur[0]
	var spot: Color = fur[1]
	var px := func(x: float, y: float, w: float, h: float, c: Color) -> void:
		var x0: float = p.x + (x if face > 0 else -x - w)
		draw_rect(Rect2(x0, p.y + y, w, h), c)
	# Ножки.
	var leg_h: float = 2.0 if jumping else 4.0
	for lx in [-6.0, -3.0, 2.0, 5.0]:
		px.call(lx, -leg_h, 2.0, leg_h, base.darkened(0.25))
		px.call(lx, -1.0, 2.0, 1.0, HOOF)
	# Туловище с контуром и пятнами.
	px.call(-8.0, -11.0 + (2.0 if jumping else 0.0), 15.0, 8.0, OUT)
	px.call(-7.0, -10.0 + (2.0 if jumping else 0.0), 13.0, 6.0, base)
	px.call(-5.0, -9.0 + (2.0 if jumping else 0.0), 3.0, 2.0, spot)
	px.call(1.0, -8.0 + (2.0 if jumping else 0.0), 3.0, 2.0, spot)
	# Хвостик торчком.
	px.call(-9.0, -13.0 + (2.0 if jumping else 0.0), 2.0, 3.0, OUT)
	px.call(-9.0, -13.0 + (2.0 if jumping else 0.0), 1.0, 2.0, base)
	# Голова: ушки котика, рожки назад, глаз, носик, бородка.
	var hy: float = -17.0 + (2.0 if jumping else 0.0)
	px.call(5.0, hy, 8.0, 7.0, OUT)
	px.call(6.0, hy + 1.0, 6.0, 5.0, base)
	px.call(6.0, hy - 2.0, 2.0, 2.0, OUT)
	px.call(10.0, hy - 2.0, 2.0, 2.0, OUT)
	px.call(4.0, hy - 3.0, 3.0, 1.0, HORN)
	px.call(2.0, hy - 2.0, 2.0, 1.0, HORN)
	px.call(5.0, hy - 4.0, 2.0, 1.0, HORN_HI)
	px.call(9.0, hy + 2.0, 1.0, 1.0, OUT)
	px.call(12.0, hy + 3.0, 1.0, 1.0, NOSE)
	px.call(9.0, hy + 6.0, 2.0, 2.0, Color("#D8D0C4"))
	px.call(9.0, hy + 8.0, 1.0, 1.0, Color("#B8B0A4"))
