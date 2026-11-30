class_name VillageFountain
extends Node2D
## Фонтан Мурграда по рисунку детей (статуя с кувшином над чашей): крылатая
## кошка-хранительница из светлого камня льёт воду из кувшина в широкую чашу.
## Стоит на площади под небесным островком (World._place_village). Струя и рябь
## в чаше бегут бликами; рядом слышно журчание. Позиция — земля под серединой чаши.
##
## Фонтан желаний (хотелка детей: «что можно делать с фонтаном — придумать прикольное»):
##   * E — попить: раз за смену бодрит и лечит (FOUNTAIN_DRINK_*), струя бьёт выше;
##     уже пил сегодня — котик сунул лапку в воду, брызги во все стороны;
##   * с цветком в руке — бросить цветок и загадать желание (раз за смену): цветок
##     плавает в чаше (до MAX_FLOWERS, ночью светятся), над крылатой кошкой — радуга,
##     у неё блестят глаза, и она дарит подарок (WISHES: вишни, фейерверки, свет,
##     рыбки…; редко — «радуга» и много рыбок). Жители рядом радуются.
## Цветы в чаше — World.fountain_flowers (сохранение и снимок входа), эффекты —
## событие Fx.FOUNTAIN у всех в сети.

## Картинка (рисунок детей): O — контур, S/s/t — камень, p — ушки, W/B/b/n — вода.
const ART: PackedStringArray = [
	"...............O.........O......................",
	"...............OO.......OO......................",
	"...............OSO.....OSO......................",
	"...............OpO.....OpO......................",
	"...............OSSOOOOOSSO......................",
	".....O.........OSSSOSOSSSO......................",
	"....OSO........OSOOSSSOOSO......................",
	"....OsSSO......OOSSSSSSSOO......................",
	"...OssssSS....OSSSSSSSSSSSO.....................",
	"...OssttssSS..OSSSSSSSSSSSO.....................",
	"...OssssttsOS.OSSOOSSSOOSSO.....................",
	"...OsssssstttOOSSSSSSSSSSSO.....................",
	"...OsssssssssttOSSSStSSSSO......................",
	"....OssttssssssOSSSSSSSSSO......................",
	"....OssssttssssOOtttttttO..........OO...........",
	"....OssssssttssOOOOOOOOOO.......OOOnBB..........",
	"....OssssssssttOOSSSSSSSO.....OOsO..nBB.........",
	"....OssstssssssOOSsSSSsSO...OOsSSsO.nBB.........",
	".....OsssttssssOSSsSSSsSSO..OSSsssO..nBB........",
	".....OsssssttssOSSsSSSsSSt..OssssssO.nBB........",
	"......OssssssttOSsSSSSsSOOOOsssssssO.nBB........",
	"......OsstsssssOSsSSSSsSsssOssssssO...nBB.......",
	".......OssttsssOSsSSSSsSSt.OOssssO....nBB.......",
	".......OssssttOSSsSSSSsSStO..OOsO.....nBB.......",
	"........OsssssOSSsSSSSsSSSt....O......nBB.......",
	".........OOsssOSSsSSSSsSSSt............nBB......",
	"...........OsOOSsSSSSSsSSSt............nBB......",
	"............O.OSsSSSSSsSSSt............nBB......",
	".............OSSsSSSSSsSSStO...........nBB......",
	".............OSSsSSSSSsSSStO............nBB.....",
	".............OOOOOOOOOOOOOOO............nBB.....",
	"............OOOOOOOOOOOOOOOO....................",
	"............OSSSSSSSSSSSSSSO............nBB.....",
	"............OssssssssssssssO............nWB.....",
	"............OssssssssssssssO.............nBW....",
	"............OssssssssssssssO............W.......",
	"............OttttttttttttttO..........B..nBBB...",
	"....bBBBBBBBOttttttttttttttOBBBBBBBBBBBBBnBB....",
	"....bbbbbbbbOOOOOOOOOOOOOOOObbbbbbbbbbbbbbbb....",
	"..OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO..",
	"..OSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSO..",
	"..OssssssssssssssssssssssssssssssssssssssssssO..",
	"..OssssssssssssssssssssssssssssssssssssssssssO..",
	"..OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO..",
	"........OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO........",
	"........OttttttttttttttttttttttttttttttO........",
	"........OttttttttttttttttttttttttttttttO........",
	"........OttttttttttttttttttttttttttttttO........",
	"........OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO........",
	"......OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO......",
	"......OOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOO......",
]
const COLS: Dictionary = {"O": Color("#7E6C46"), "S": Color("#F6EED0"), "s": Color("#E4D6A6"), "t": Color("#C9B67E"), "W": Color("#E6FAFF"), "B": Color("#8EDAF4"), "b": Color("#55B4E4"), "n": Color("#2F86C6"), "e": Color("#3A2E22"), "p": Color("#F2B8C8")}
const W: int = 48
## E у фонтана — ближе этого к середине чаши, px.
const REACH: float = 34.0
const MAX_FLOWERS: int = 6
## События фонтана (Fx.FOUNTAIN: вид << 4 | цветов в чаше).
enum Ev { DRINK, SPLASH, WISH, RAINBOW }
## Подарки крылатой кошки за желание: [предмет, сколько, вес]. Предмет 0 — рыбки.
## Плод — местный (Biomes.local_item): в снегу шишки, в грибном лесу грибы.
const WISHES: Array = [
	[IDs.I.CHERRY, 3, 24], [IDs.I.APPLE, 3, 14], [IDs.I.FIREWORK, 2, 14], [IDs.I.LAMP, 1, 10],
	[IDs.I.COAL, 4, 10], [IDs.I.SEED_SAKURA, 2, 10], [0, 2, 12], [0, 5, 6],
]
const FLOWER_COLS: Array = [Color("#FF8AC0"), Color("#FFE27A"), Color("#B48CFF"), Color("#FFFFFF"),
		Color("#FF6A6A"), Color("#8EDAF4")]

## Цветов в чаше (рисунок; число ведёт World.fountain_flowers).
var flowers: int = 0
## Эффекты: сколько ещё длятся, с.
var _jet_t: float = 0.0
var _splash_t: float = 0.0
var _rainbow_t: float = 0.0
var _drops: Array = []
var _glow: Node2D = null

static var _tex: ImageTexture = null
## Клетки струи (сверху вниз) и воды в чаше — для бегущих бликов.
static var _stream: Array[Vector2i] = []
static var _pool: Array[Vector2i] = []
var _t: float = 0.0
var _phase: int = 0


func _ready() -> void:
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Ночью цветы в чаше и радуга светятся: свой узел на материале эмиссии.
	_glow = Node2D.new()
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_glow_material()


## Материал эмиссии — у слоя Emission; он может появиться позже фонтана (строится мир).
func _glow_material() -> void:
	if _glow == null or _glow.material != null or not is_inside_tree():
		return
	var em: Node = get_tree().get_first_node_in_group("emission")
	if em != null and em.get("glow_material") != null:
		_glow.material = em.get("glow_material")


func _process(delta: float) -> void:
	_t += delta
	_glow_material()
	var busy: bool = _jet_t > 0.0 or _splash_t > 0.0 or _rainbow_t > 0.0 or not _drops.is_empty()
	_jet_t = maxf(0.0, _jet_t - delta)
	_splash_t = maxf(0.0, _splash_t - delta)
	_rainbow_t = maxf(0.0, _rainbow_t - delta)
	var i: int = _drops.size() - 1
	while i >= 0:
		var d: Dictionary = _drops[i]
		d["t"] = float(d["t"]) + delta
		d["v"] = Vector2(d["v"]) + Vector2(0.0, 220.0 * delta)
		d["p"] = Vector2(d["p"]) + Vector2(d["v"]) * delta
		if float(d["t"]) > 0.9:
			_drops.remove_at(i)
		i -= 1
	var ph: int = int(_t * 10.0)
	if ph != _phase or busy:
		_phase = ph
		queue_redraw()
		if _glow != null:
			_glow.queue_redraw()


## Середина чаши в мире (E у фонтана — отсюда).
func pool_center() -> Vector2:
	return global_position + Vector2(0.0, -8.0)


## Событие фонтана (у всех в сети): вид и сколько цветов в чаше.
func play(kind: int, n: int) -> void:
	flowers = clampi(n, 0, MAX_FLOWERS)
	match kind:
		Ev.DRINK:
			_jet_t = 1.2
			_spray(10, 90.0)
		Ev.SPLASH:
			_splash_t = 0.8
			_spray(18, 150.0)
		Ev.WISH:
			_rainbow_t = 3.0
			_spray(8, 70.0)
		Ev.RAINBOW:
			_rainbow_t = 6.0
			_spray(24, 160.0)
	queue_redraw()
	if _glow != null:
		_glow.queue_redraw()


## Брызги из чаши: капли летят вверх и в стороны и падают обратно.
func _spray(n: int, speed: float) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(_t * 1000.0)
	for k in n:
		var a: float = r.randf_range(-PI * 0.9, -PI * 0.1)
		_drops.append({"p": Vector2(r.randf_range(-14.0, 14.0), -6.0), "v": Vector2(cos(a), sin(a)) * speed * r.randf_range(0.6, 1.0),
				"t": 0.0})


## Подарок за желание: [предмет (0 — рыбки), сколько]. ГСЧ — сид мира, смена и герой:
## один и тот же герой в ту же смену получил бы то же, но желание — раз за смену.
static func wish_gift(seed: int, day: int, who: int, biome: String) -> Array:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([seed, day, who, "wish"])
	var total: int = 0
	for w in WISHES:
		total += int(w[2])
	var roll: int = r.randi_range(0, total - 1)
	for w in WISHES:
		roll -= int(w[2])
		if roll < 0:
			var id: int = int(w[0])
			if id == IDs.I.APPLE or id == IDs.I.CHERRY:
				id = Biomes.local_item(biome, id)
			return [id, int(w[1])]
	return [IDs.I.CHERRY, 3]


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	if _tex == null:
		_bake()
	var at: Vector2 = Vector2(-float(W) * 0.5, -float(ART.size()))
	draw_texture(_tex, at)
	# Блики бегут по струе вниз и по воде в чаше вбок.
	for c in _stream:
		if (c.y - _phase) % 5 == 0:
			draw_rect(Rect2(at + Vector2(c), Vector2.ONE), COLS["W"])
	for c in _pool:
		if (c.x + _phase) % 9 == 0:
			draw_rect(Rect2(at + Vector2(c), Vector2.ONE), COLS["W"])
	# Попил — из кувшина бьёт струя выше и толще: дуга капель над струёй.
	if _jet_t > 0.0 and not _stream.is_empty():
		var top: Vector2 = at + Vector2(_stream[0])
		for k in 8:
			var s: float = float(k) / 7.0
			var p: Vector2 = top + Vector2(2.0 + s * 6.0, -6.0 * sin(s * PI) * minf(1.0, _jet_t)).round()
			draw_rect(Rect2(p, Vector2(2.0, 2.0)), COLS["W"] if (k + _phase) % 2 == 0 else COLS["B"])
	# Цветы в чаше: качаются на воде.
	var pool_y: float = at.y + float(_pool_row()) - 1.0
	for k in flowers:
		var fx: float = at.x + 7.0 + float(k) * 6.5 + sin(_t * 1.3 + float(k)) * 1.0
		var fy: float = pool_y + (1.0 if int(_t * 2.0 + float(k)) % 2 == 0 else 0.0)
		var col: Color = FLOWER_COLS[k % FLOWER_COLS.size()]
		var p2: Vector2 = Vector2(fx, fy - 1.0).round()
		# Цветок на воде: четыре лепестка по 2 px, жёлтая серединка, листик снизу.
		draw_rect(Rect2(p2 + Vector2(-2, -1), Vector2(2, 2)), col)
		draw_rect(Rect2(p2 + Vector2(1, -1), Vector2(2, 2)), col)
		draw_rect(Rect2(p2 + Vector2(-1, -2), Vector2(3, 1)), col)
		draw_rect(Rect2(p2 + Vector2(-1, 1), Vector2(3, 1)), col)
		draw_rect(Rect2(p2 + Vector2(0, 0), Vector2(1, 1)), Color("#FFE27A") if col != Color("#FFE27A") else Color("#FF8A3A"))
		draw_rect(Rect2(p2 + Vector2(2, 1), Vector2(2, 1)), Color("#5CB88A"))
	# Брызги.
	for d in _drops:
		var a2: float = 1.0 - float(d["t"]) / 0.9
		draw_rect(Rect2(Vector2(d["p"]).round(), Vector2(1.0, 2.0)), Color(COLS["W"], a2))
	# Желание: у крылатой кошки блестят глаза.
	if _rainbow_t > 0.0 and int(_t * 6.0) % 2 == 0:
		draw_rect(Rect2(at + Vector2(18, 6), Vector2(1, 1)), Color("#FFF27A"))
		draw_rect(Rect2(at + Vector2(22, 6), Vector2(1, 1)), Color("#FFF27A"))


func _pool_row() -> int:
	for r in ART.size():
		if String(ART[r]).begins_with("....b"):
			return r
	return ART.size() - 14


## Свечение (материал эмиссии): радуга над кошкой и ночные огоньки цветов в чаше.
func _draw_glow() -> void:
	var at: Vector2 = Vector2(-float(W) * 0.5, -float(ART.size()))
	if _rainbow_t > 0.0:
		var k: float = clampf(_rainbow_t, 0.0, 1.0)
		var c: Vector2 = at + Vector2(24.0, 4.0)
		var cols: Array = [Color("#FF5A5A"), Color("#FFA13D"), Color("#FFE27A"), Color("#7CFF7A"), Color("#5AD8FF"),
				Color("#B48CFF")]
		for i in cols.size():
			var col: Color = cols[i]
			col.a = 0.85 * k
			_glow.draw_arc(c, 30.0 - float(i) * 2.0, PI, TAU, 40, col, 2.0)
		for s in 6:
			var sp: Vector2 = c + Vector2(cos(_t * 2.0 + float(s)) * 26.0, -absf(sin(_t * 2.0 + float(s))) * 22.0)
			_glow.draw_rect(Rect2(sp.round(), Vector2(1, 1)), Color(1, 1, 0.9, k))
	if Game.is_night() and flowers > 0:
		var pool_y: float = at.y + float(_pool_row()) - 1.0
		for i in flowers:
			var fx: float = at.x + 8.0 + float(i) * 6.0 + sin(_t * 1.3 + float(i)) * 1.0
			var col2: Color = FLOWER_COLS[i % FLOWER_COLS.size()]
			col2.a = 0.35
			_glow.draw_rect(Rect2(Vector2(fx - 2.0, pool_y - 2.0).round(), Vector2(5, 5)), col2)


static func _bake() -> void:
	var img: Image = Image.create_empty(W, ART.size(), false, Image.FORMAT_RGBA8)
	_stream.clear()
	_pool.clear()
	var pool_row: int = -1
	for r in ART.size():
		if pool_row < 0 and String(ART[r]).begins_with("....b"):
			pool_row = r
	for r in ART.size():
		var row: String = ART[r]
		for c in row.length():
			var ch: String = row[c]
			if ch == ".":
				continue
			img.set_pixel(c, r, COLS[ch])
			if ch == "B" or ch == "W":
				if r < pool_row:
					_stream.append(Vector2i(c, r))
				elif r == pool_row:
					_pool.append(Vector2i(c, r))
	_tex = ImageTexture.create_from_image(img)
