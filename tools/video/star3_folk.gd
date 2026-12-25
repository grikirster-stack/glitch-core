extends Node2D
## Персонажи и реквизит третьей части «Звёздного зёрнышка» (docs/video_star_seed_3.md): гость и
## мудрец в креслах, синие лица на стене, Адеквит с двумя экранами, лапа из воды, зеркальные шары.
## В самой игре их нет: узел ставит харнесс (ключ cast, tools/llm_play.gd), приказы шлёт
## режиссёр (tools/video/star3_director.py).
##
## Манера — как у жителей игры: пиксель рисунка = пиксель мира, плоские пятна в 2–3 тона,
## тёмный контур, крошечные лица. Котики — настоящие Avatar, накидки и волосы лежат поверх.
## Тело Адеквита запекается частями, как скелет мурозавра (scripts/entities/murosaur.gd):
## верхний и левый край светлее, нижний и правый в тени, вокруг контур.

## Слои: за стеной и за тайлами (выход из-за колонны), сама стена с лицами, перед тайлами и
## поверх кадра; у первых трёх — свой слой свечения сразу над ними.
const LAYERS: Dictionary = {"back": -1, "back_glow": -1, "wall": -1, "wall_glow": -1, "front": 4, "glow": 6, "over": 28}
const GLOW_OF: Dictionary = {"back_glow": "back", "wall_glow": "wall", "glow": "front"}
const LIT_LAYERS: Array = ["back", "front"]     ## где стоят герои: им достаётся свет выпуска (приказ light)

const OUT: Color = Color("#2A1E24")          ## контур котиков (Avatar.OUTLINE)
const DARK: Color = Color("#1A1420")
const GOLD: Color = Color("#E3B341")
const GOLD_D: Color = Color("#A87A2A")
const MINT: Color = Color("#7FE6D2")
const EYE_RED: Color = Color("#FF5A2A")      ## глаза Смотрителя
const METAL: Array = [Color("#C8CEDA"), Color("#9AA0AE"), Color("#6A7080")]
const METAL_FAR: Array = [Color("#9AA0AE"), Color("#6A7080"), Color("#4E5464")]
const HOOF: Array = [Color("#6A5E5A"), Color("#3E3632"), Color("#2A2422")]   ## копытца горных коз
const PINK: Array = [Color("#FCE2EE"), Color("#F2B6D2"), Color("#D88AB2")]   ## розовый Розы
const PINK_FAR: Array = [Color("#D88AB2"), Color("#C47AA2"), Color("#A8628A")]
const PINK_OUT: Color = Color("#6E3E5A")
const MANE: Color = Color("#241E36")         ## мех Розы
const MANE_HI: Color = Color("#3E3660")

## Котики: окрас | голова << 4 | одёжка << 8 | ноша << 12.
const LOOK_GUEST: int = 5 | (4 << 4) | (2 << 8) | (3 << 12)
const LOOK_SAGE: int = 3 | (6 << 4) | (2 << 8) | (3 << 12)
const LOOK_MONK: int = 5 | (4 << 4) | (2 << 8) | (3 << 12)

const ROBE: Array = [Color("#FFFFFF"), Color("#E6DCEC"), Color("#B9AACB")]
const HAIR: Array = [Color("#FFF0B8"), Color("#F0CC72"), Color("#C8963E")]
const BROW: Color = Color("#4A3020")
const SEAT: Array = [Color("#B79AE8"), Color("#7E62B8"), Color("#574087")]
const WINE: Array = [Color("#B85A78"), Color("#8A3A58"), Color("#5E243E")]
const SAGE_ROBE: Array = [Color("#7E5AA0"), Color("#5A3E7A"), Color("#3E2A58")]
const MONK_ROBE: Array = [Color("#FFB066"), Color("#E8743B"), Color("#B8521E")]
const BLUE: Array = [Color("#9CBCF4"), Color("#5B7BC8"), Color("#3F5AA0")]
const BLUE_OUT: Color = Color("#1E2A4A")
const NICHE: Array = [Color("#3A2E5E"), Color("#2A2148"), Color("#7A6AAC")]   ## ниша: глубь, тень, край
const SHADE: Array = [Color("#7C6CB0"), Color("#5E4F8E"), Color("#483C70")]   ## кирпич задней стены
const WARM: Array = [Color("#C8963E"), Color("#F0CC72"), Color("#FFF0B8")]   ## свет из ворот
const STAR_FUR: Array = [Color("#6E84C4"), Color("#4A5C96"), Color("#354474")]   ## «Звёздочка»
const BARK: Color = Color("#6A4636")
const RED_LEAF: Array = [Color("#FF8A5A"), Color("#D8452F"), Color("#A82A24")]
const LEAF_AT: Array = [Vector2(5, 2), Vector2(10, 5), Vector2(16, 1), Vector2(21, 5), Vector2(26, 0),
		Vector2(30, 4), Vector2(35, 1)]     ## листья на ветке: где висят
const PLAN: Color = Color("#FFF6EE")        ## пунктир вещей, которых ещё нет
## Облака: [свет, тело, тень] трёх тонов, размеры рисунков и клубы [x, y, радиус].
const CLOUD: Array = [
	[Color("#FFF0F2"), Color("#FFD3DC"), Color("#F6B4CA")],
	[Color("#FFDCE4"), Color("#FBBCCF"), Color("#E89ABC")],
	[Color("#FBC4D4"), Color("#EE9FBE"), Color("#CF80AC")]]
const CLOUD_BOX: Array = [Vector2i(76, 30), Vector2i(124, 42), Vector2i(184, 56)]
const PUFFS: Array = [
	[[16, 24, 14], [34, 18, 17], [54, 22, 15], [66, 28, 9]],
	[[20, 34, 18], [44, 26, 24], [72, 24, 22], [96, 32, 19], [112, 38, 11]],
	[[24, 46, 22], [54, 34, 30], [90, 28, 27], [122, 36, 30], [152, 44, 22], [172, 52, 11]]]
const DREAM: String = "res://tools/video/star3_dream.gd"
## Красный месяц: те же полосы, что у планеты игры, тёмная часть диска почти сливается с небом.
const MOON_CODE: String = """if (moon_red > 0.5) {
				g = (b % 2 == 0) ? vec3(0.91, 0.33, 0.24) : vec3(0.76, 0.22, 0.20);
				if (b == 6) {
					g = vec3(0.97, 0.55, 0.33);
				}
				vec2 cut = uv - vec2(-0.42, -0.16);
				col = dot(cut, cut) < 0.92 ? mix(sky_top, vec3(0.42, 0.10, 0.16), 0.22) : g;
			} else {
				col = mix(g, sky_top, 1.0 - lit);
			}"""
const PAD: Color = Color("#FFAEC9")
const PAD_D: Color = Color("#D8809E")

## Голова Адеквита анфас: половина строки, второй половиной она отражается. Розовая морда —
## рамка открытого рта, во рту — невозмутимый белый котик.
const HEAD: Array = [
	"...oo........",
	"..oPPo.......",
	"..oPiPo......",
	"..oPiiPo.....",
	"..oPiiPPooooo",
	"..oPiPPPPPPPP",
	"...oPPPPPPPPP",
	"...oPPPPPPPPP",
	"...oPPPPPPPPP",
	"...oPWRRPPPPP",
	"...oPRRKPPPPP",
	"...oPRRKPPPPP",
	"...oPrrrPPPPP",
	"...oPPPPPPPPP",
	"..oPPPPPPPhPP",
	"..oPPPPPPPPPP",
	".oPPPPooooooo",
	".oPPPoKKKKKKK",
	"oPPPoKCKKKKKK",
	"oPPPoKCCKKKKK",
	"oPPPoKCpCCCCC",
	"oPPPoKCCCCCCC",
	"oPPPoKCbbbCCC",
	"oPPPoKCeeeCCC",
	"oPPPoKCWeeCCC",
	"oPPPoKCeteCCC",
	"oPPPoKCCCCCCn",
	"oPPPoKCpCCClC",
	"oPPPoKCCCCCCC",
	".oPPPoKcCCCCC",
	".oPPPoKKccccc",
	".oPPPPoKKKKKK",
	"..oPPPPoooooo",
	"..oPPPPPPPPPP",
	"...oPPPPPPPPP",
	"....oooPPPPPP",
	".......oooooo",
]
## Котик внутри говорит: строки 27–28 с открытым ртом.
const HEAD_TALK: Array = ["oPPPoKCpCCCKK", "oPPPoKCCCCCKp"]
const HEAD_INK: Dictionary = {
	"o": Color("#6E3E5A"), "P": Color("#F2B6D2"), "i": Color("#E07AA8"), "h": Color("#A8628A"),
	"W": Color.WHITE, "R": Color("#E04A34"), "r": Color("#A82A24"), "K": Color("#1A1420"),
	"C": Color("#FFF6EE"), "c": Color("#D9C4B4"), "b": Color("#6A5648"), "e": Color("#1A1420"),
	"t": Color("#3FBFA6"), "n": Color("#FF8FB4"), "p": Color("#FFAEC9"), "l": Color("#4A3240"),
}
## Чёлка: длина каждой пряди между ушками.
const FRINGE: Array = [3, 5, 6, 5, 7, 6, 7, 5, 6, 4, 3]

## Синее лицо со стены (половина строки).
const FACE: Array = [
	".oo......",
	".oBo.....",
	"oBBBo....",
	"oBiBBoooo",
	"oBBBBBBBB",
	"oBBBBBBBB",
	"oBbbbBBBB",
	"oB...BBBB",
	"oB...BBBB",
	"oBBBBBBBn",
	"oBBBBBBBB",
	"oBBBBBBBB",
	".oBBBBBBB",
	"..oBBBBBB",
	"...oooooo",
]
const FACE_INK: Dictionary = {
	"o": Color("#1E2A4A"), "B": Color("#5B7BC8"), "b": Color("#2E4480"), "i": Color("#8A7AD0"),
	"n": Color("#B79AE8"),
}

## Лапа из воды (половина строки, без средней колонки), рисуется вдвое крупнее — как Большой Мур.
const PAW: Array = [
	"......ooo..",
	".....oBBBo.",
	".....oBpBBo",
	".ooo.oBppBo",
	"oBBBooBppBo",
	"oBpBBoBppBo",
	"oBppBoBBBBB",
	"oBppBBBBBBB",
	".oBBBBBBBBB",
	".oBBBBBBppp",
	".oBBBBBpppp",
	".oBBBBppppp",
	"..oBBpppppp",
	"..oBBpppppp",
	"..oBBBppBBp",
	"...oBBBBBBB",
	"...oBBBBBBB",
	"....oBBBBBB",
	"....oBBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
	".....oBBBBB",
]
const PAW_INK: Dictionary = {"o": Color("#1E2440"), "B": Color("#4A5C96"), "p": Color("#FFAEC9")}


## Один актёр или предмет. at — ступни (низ по центру), px мира.
class Actor:
	var kind: String = ""
	var name: String = ""
	var at: Vector2 = Vector2.ZERO
	var face: int = 1
	var depth: String = "front"
	var age: float = 0.0
	var talk: float = 0.0
	## Фаза шага: растёт со скоростью gait, циклов в секунду.
	var phase: float = 0.0
	## Числа, которыми правит режиссёр (sit, bow, lit, rise…), и их плавные переходы.
	var now: Dictionary = {}
	var slides: Dictionary = {}
	## Путь: [откуда, куда, прошло, длится, ровно ли].
	var way: Array = []
	## Чертёж вещи, которой ещё нет: прямоугольники [x0, y0, x1, y1] в клетках.
	var plan: Array = []

	func v(key: String, fallback: float = 0.0) -> float:
		return float(now.get(key, fallback))

	## Открыт ли рот: режиссёр ведёт губы по записи голоса (число mouth), а без него они шевелятся,
	## пока идёт talk.
	func says(rate: float = 9.0) -> bool:
		if now.has("mouth"):
			return v("mouth") > 0.5
		return talk > 0.0 and int(age * rate) % 2 == 0


## Кадр рисунка из частей. Часть рисуется маской и красится тремя тонами [свет, тело, тень]:
## верхний и левый край светлее, нижний и правый темнее, вокруг контур.
class Sketch:
	var box: Rect2
	var img: Image

	func _init(b: Rect2) -> void:
		box = b
		img = Image.create(int(b.size.x), int(b.size.y), false, Image.FORMAT_RGBA8)

	func part(draw: Callable, tones: Array, out: Color) -> void:
		var mask: PixelCanvas = PixelCanvas.baked(box)
		draw.call(mask)
		var m: Image = mask.img
		var used: Rect2i = m.get_used_rect().grow(1).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		for y in range(used.position.y, used.end.y):
			for x in range(used.position.x, used.end.x):
				if _on(m, x, y):
					var c: Color = tones[1]
					if not _on(m, x, y + 1) or not _on(m, x + 1, y):
						c = tones[2]
					elif not _on(m, x, y - 1) or not _on(m, x - 1, y):
						c = tones[0]
					img.set_pixel(x, y, c)
				elif out.a > 0.0 and (_on(m, x - 1, y) or _on(m, x + 1, y) or _on(m, x, y - 1) or _on(m, x, y + 1)):
					img.set_pixel(x, y, out)

	func dab(r: Rect2, c: Color) -> void:
		img.fill_rect(Rect2i(Vector2i((r.position - box.position).round()), Vector2i(r.size.round())), c)

	static func _on(m: Image, x: int, y: int) -> bool:
		return x >= 0 and y >= 0 and x < m.get_width() and y < m.get_height() and m.get_pixel(x, y).a > 0.0


var actors: Array[Actor] = []
var _layers: Dictionary = {}
var _arts: Dictionary = {}
## Кадры для экранов Адеквита: папка, текстуры, частота, сколько прошло.
var _feed: Dictionary = {}
## Сон Гостя во весь кадр (tools/video/star3_dream.gd): есть, пока есть актёр kind "dream".
var _dream: Node2D = null
## Свет на героев: какую долю ночи он с них снимает (0 — стоят в общей темноте, 1 — видны как днём).
var _light: float = 0.0
## Солнце в небе: −1 — как решит игра, 0 — его нет (небо ставит его заново при каждом зуме).
var _sun: float = -1.0
## Камера выпуска: {"at", "zoom", "way": [откуда, куда, зум от, зум до, прошло, длится, ровно ли]}.
var _lens: Dictionary = {}


func _ready() -> void:
	add_to_group("film_cast")
	process_priority = 100     # камера ставится последней: после игры и неба
	for key in LAYERS:
		var layer: Node2D = Node2D.new()
		layer.name = String(key).capitalize()
		layer.z_as_relative = false
		layer.z_index = int(LAYERS[key])
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		layer.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		layer.draw.connect(_paint.bind(String(key)))
		add_child(layer)
		_layers[key] = layer


# ------------------------------------------------------------------ ПРИКАЗЫ

## {"name", "kind", "at": [x, y], "face": ±1, "depth": слой, "now": {число: значение},
## "to": {число: значение}, "sec": за сколько, "move": [x, y], "even": без разгона,
## "talk": секунд, "plan": [[x0, y0, x1, y1]…], "remove": true}. Без имени — экраны Адеквита
## {"feed": {"dir", "fps"} | false}, планета в небе {"sky": {"moon": [x, y, r], "red", "sun"} | false}
## и камера {"lens": {"at", "zoom"} — склейка, {"move", "to", "sec"} — плавно | false}, свет на
## героев ночью {"light": доля}.
func order(o: Dictionary) -> void:
	if o.has("light"):
		_light = clampf(float(o["light"]), 0.0, 1.0)
		return
	if o.has("feed"):
		_load_feed(o["feed"])
		return
	if o.has("sky"):
		_moon(o["sky"])
		return
	if o.has("lens"):
		_aim(o["lens"])
		return
	var who: String = String(o.get("name", ""))
	var a: Actor = find(who)
	if bool(o.get("remove", false)):
		actors.erase(a)
		return
	if a == null:
		if not o.has("kind") or not o.has("at"):
			return
		a = Actor.new()
		a.kind = String(o["kind"])
		a.name = who
		actors.append(a)
	if o.has("at"):
		a.at = _xy(o["at"])
		a.way = []
	if o.has("face"):
		a.face = 1 if float(o["face"]) >= 0.0 else -1
	a.depth = String(o.get("depth", a.depth))
	a.plan = o.get("plan", a.plan)
	if o.has("talk"):
		a.talk = float(o["talk"])
	for key in o.get("now", {}):
		a.now[key] = float(o["now"][key])
		a.slides.erase(key)
	var sec: float = maxf(0.001, float(o.get("sec", 1.0)))
	for key in o.get("to", {}):
		a.slides[key] = [a.v(key), float(o["to"][key]), 0.0, sec]
	if o.has("move"):
		a.way = [a.at, _xy(o["move"]), 0.0, sec, bool(o.get("even", false))]


func find(who: String) -> Actor:
	for a in actors:
		if a.name == who:
			return a
	return null


func clear() -> void:
	actors.clear()
	_feed = {}


## Точка над головой: туда встаёт облачко реплики ("@cast:имя", tools/video/film_fx.gd).
func head_of(who: String) -> Vector2:
	var a: Actor = find(who)
	if a == null:
		return Vector2.INF
	var tall: float = {"adekvit": 92.0, "guest": 34.0, "sage": 38.0, "face": 18.0}.get(a.kind, 30.0)
	return a.at + Vector2(0.0, -tall)


func report() -> Array:
	var rows: Array = []
	for a in actors:
		rows.append({"name": a.name, "kind": a.kind, "at": [snappedf(a.at.x, 0.1), snappedf(a.at.y, 0.1)],
				"face": a.face, "now": a.now.duplicate(), "talk": snappedf(a.talk, 0.01)})
	return rows


static func _xy(v) -> Vector2:
	return Vector2(float(v[0]), float(v[1]))


static func _ease(k: float) -> float:
	return k * k * (3.0 - 2.0 * k)


func _process(delta: float) -> void:
	for a in actors:
		a.age += delta
		a.talk = maxf(0.0, a.talk - delta)
		a.phase += a.v("gait") * delta
		for key in a.slides.keys():
			var s: Array = a.slides[key]
			s[2] = float(s[2]) + delta
			var k: float = clampf(float(s[2]) / float(s[3]), 0.0, 1.0)
			a.now[key] = lerpf(float(s[0]), float(s[1]), _ease(k))
			if k >= 1.0:
				a.slides.erase(key)
		if not a.way.is_empty():
			a.way[2] = float(a.way[2]) + delta
			var w: float = clampf(float(a.way[2]) / float(a.way[3]), 0.0, 1.0)
			a.at = (a.way[0] as Vector2).lerp(a.way[1], w if bool(a.way[4]) else _ease(w))
			if w >= 1.0:
				a.way = []
	if not _feed.is_empty():
		_feed["t"] = float(_feed["t"]) + delta
	_tick_lens(delta)
	_tick_dream()
	for key in LIT_LAYERS:
		(_layers[key] as Node2D).modulate = _lamp()
	if _sun >= 0.0 and _sky() != null:
		_sky()._mat.set_shader_parameter("sun_a", _sun)
	for key in _layers:
		(_layers[key] as Node2D).queue_redraw()


# ------------------------------------------------------------------ РИСОВАНИЕ

## Чем осветить слой героев, чтобы ночь (CanvasModulate) забрала только свою часть.
func _lamp() -> Color:
	var amb: Color = SkyBackdrop.ambient(Game.daylight())
	return Color(lerpf(1.0, 1.0 / amb.r, _light), lerpf(1.0, 1.0 / amb.g, _light), lerpf(1.0, 1.0 / amb.b, _light))


func _paint(layer: String) -> void:
	if not PixelCanvas.can_draw():
		return
	var cv: Node2D = _layers[layer]
	var glow: bool = GLOW_OF.has(layer)
	if (glow or layer == "over") and cv.material == null:
		var em: Node = get_tree().get_first_node_in_group("emission")
		if em != null:
			cv.material = em.get("glow_material")
	for a in actors:
		if a.depth != (GLOW_OF[layer] if glow else layer):
			continue
		# Поверх кадра отдельного слоя свечения нет: там всё светится само.
		for step in (["_glow_"] if glow else (["_paint_", "_glow_"] if layer == "over" else ["_paint_"])):
			if has_method(step + a.kind):
				call(step + a.kind, cv, a)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _place(cv: CanvasItem, at: Vector2, face: int = 1, zoom: float = 1.0) -> void:
	cv.draw_set_transform(at.round(), 0.0, Vector2(float(face), 1.0) * zoom)


static func _part(cv: CanvasItem, rects: Array, col: Color, out: Color = OUT) -> void:
	for r in rects:
		cv.draw_rect((r as Rect2).grow(1.0), out)
	for r in rects:
		cv.draw_rect(r, col)


static func _fill(cv: CanvasItem, rects: Array, col: Color) -> void:
	for r in rects:
		cv.draw_rect(r, col)


## Картинка из половинок строк: отражается вправо; even — средней колонки нет. Края основного
## цвета (body) получают свет слева и тень справа.
func _art(key: String, rows: Array, ink: Dictionary, body: String, tones: Array, even: bool = false,
		more: Callable = Callable()) -> ImageTexture:
	if _arts.has(key):
		return _arts[key]
	var half: int = String(rows[0]).length()
	var wide: int = half * 2 - (0 if even else 1)
	var img: Image = Image.create(wide, rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		var row: String = rows[y]
		for x in wide:
			var ch: String = row[x if x < half else wide - 1 - x]
			if not ink.has(ch):
				continue
			var c: Color = ink[ch]
			if ch == body:
				var left: String = row[x - 1 if x - 1 < half else wide - x] if x > 0 else "o"
				var right: String = row[x + 1 if x + 1 < half else wide - 2 - x] if x < wide - 1 else "o"
				if right == "o":
					c = tones[2]
				elif left == "o":
					c = tones[0]
			img.set_pixel(x, y, c)
	if more.is_valid():
		more.call(img)
	_arts[key] = ImageTexture.create_from_image(img)
	return _arts[key]


# ------------------------------------------------------------------ КОТИКИ

## Раскладка котика: сидит, стоит, идёт (gait и walk) или тянет лапку вперёд (work).
func _lay(a: Actor, look: int) -> Dictionary:
	var pose: int = Avatar.POSE_SIT if a.v("sit") > 0.5 else Avatar.POSE_STAND
	return Avatar.layout(look, 1, a.phase * TAU, a.age, a.v("walk"), false, a.v("work") > 0.5, pose)


## Накидка до пят: у сидящего лежит на коленях, у стоящего расходится книзу.
func _robe(cv: CanvasItem, a: Actor, lay: Dictionary, tones: Array, trim: Color) -> void:
	var t: Rect2 = lay["torso"]
	var by: float = t.position.y
	var end: float = t.end.y
	if a.v("sit") > 0.5:
		_part(cv, [Rect2(-5.0, by + 2.0, 10.0, end - by - 2.0), Rect2(0.0, end - 5.0, 7.0, 5.0)], tones[1])
		_fill(cv, [Rect2(-5.0, by + 2.0, 2.0, end - by - 2.0)], tones[2])
		_fill(cv, [Rect2(0.0, end - 5.0, 7.0, 1.0)], tones[0])
		_fill(cv, [Rect2(6.0, end - 5.0, 1.0, 5.0)], trim)
	else:
		_part(cv, [Rect2(-5.0, by + 2.0, 10.0, 7.0), Rect2(-6.0, by + 8.0, 12.0, 5.0)], tones[1])
		_fill(cv, [Rect2(-6.0, by + 8.0, 2.0, 5.0), Rect2(-5.0, by + 2.0, 2.0, 6.0), Rect2(0.0, by + 6.0, 1.0, 6.0)],
				tones[2])
		_fill(cv, [Rect2(2.0, by + 5.0, 1.0, 6.0)], tones[0])
		_fill(cv, [Rect2(-6.0, by + 12.0, 12.0, 1.0)], trim)
	_fill(cv, [Rect2(-4.0, by + 2.0, 9.0, 1.0)], trim)


## Рукав с лапкой: висит, тянется вперёд (work) или подносит лапку к губам (hush).
func _sleeve(cv: CanvasItem, a: Actor, lay: Dictionary, tones: Array, fur: Color) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	var paw: Rect2 = lay["glove"]
	if a.v("hush") > 0.5:
		_part(cv, [Rect2(4.0, by + 2.0, 3.0, 4.0), Rect2(7.0, by + 1.0, 2.0, 3.0)], tones[1])
		paw = Rect2(7.0, by - 3.0, 3.0, 4.0)
	else:
		_part(cv, [lay["arm"]], tones[1])
		_fill(cv, [Rect2((lay["arm"] as Rect2).position, Vector2(1.0, (lay["arm"] as Rect2).size.y))], tones[2])
	_part(cv, [paw], fur)
	_fill(cv, [Rect2(paw.end.x - 2.0, paw.end.y - 1.0, 2.0, 1.0)], PAD)


## Закрытые глаза и открытый рот — поверх мордочки котика.
func _mimic(cv: CanvasItem, a: Actor, lay: Dictionary, fur: Color, lid: Color) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y
	var blink: bool = fmod(a.age + float(a.name.length()) * 0.37, 3.6) < 0.12
	if a.v("shut") > 0.5 or blink:
		_fill(cv, [lay["eye_b"], lay["eye_f"]], fur)
		_fill(cv, [Rect2(-2.0, hy + 5.0, 2.0, 1.0), Rect2(2.0, hy + 5.0, 3.0, 1.0)], lid)
	if a.says():
		_fill(cv, [Rect2(4.0, hy + 8.0, 3.0, 2.0)], OUT)
		_fill(cv, [Rect2(5.0, hy + 9.0, 1.0, 1.0)], PAD)


## Гость: белый котик с длинными светлыми волосами и густыми тёмными бровями, в накидке.
func _paint_guest(cv: CanvasItem, a: Actor) -> void:
	var sit: bool = a.v("sit") > 0.5
	_place(cv, _guest_at(a), a.face)
	if sit and a.v("chair", 1.0) > 0.5:
		_flying_chair(cv)
	var lay: Dictionary = _lay(a, LOOK_GUEST)
	var hy: float = (lay["head_v"] as Rect2).position.y
	var sway: float = roundf(sin(a.age * 1.3) * 0.6) if a.v("walk") < 0.1 else roundf(sin(a.phase * TAU))
	_part(cv, [Rect2(-9.0, hy + 1.0, 4.0, 14.0), Rect2(-10.0 - sway, hy + 12.0, 4.0, 6.0)], HAIR[2])
	Avatar.draw(cv, lay, LOOK_GUEST, {"shadow": false})
	_robe(cv, a, lay, ROBE, GOLD)
	_sleeve(cv, a, lay, ROBE, Color.WHITE)
	# Волосы: от макушки назад и по спине; лоб открыт.
	_fill(cv, [Rect2(-6.0, hy, 6.0, 1.0), Rect2(-7.0, hy + 1.0, 5.0, 2.0), Rect2(-7.0, hy + 3.0, 4.0, 7.0)], HAIR[1])
	_part(cv, [Rect2(-8.0, hy + 9.0, 3.0, 8.0)], HAIR[1])
	_fill(cv, [Rect2(-7.0, hy + 3.0, 4.0, 8.0)], HAIR[1])
	_fill(cv, [Rect2(-6.0, hy + 1.0, 3.0, 1.0), Rect2(-6.0, hy + 3.0, 1.0, 12.0)], HAIR[0])
	_fill(cv, [Rect2(-4.0, hy + 3.0, 1.0, 7.0), Rect2(-8.0, hy + 11.0, 1.0, 6.0)], HAIR[2])
	_mimic(cv, a, lay, Color.WHITE, OUT)
	# Густые брови домиком: задумчивый, а не сердитый.
	_fill(cv, [Rect2(-2.0, hy + 1.0, 2.0, 1.0), Rect2(-3.0, hy + 2.0, 2.0, 1.0),
			Rect2(2.0, hy + 1.0, 3.0, 1.0), Rect2(3.0, hy + 2.0, 3.0, 1.0)], BROW)


## Кресло парит: рисунок котика отмеряется от середины тела, ступни на 11 px ниже. Без кресла
## (chair 0) он сидит прямо на краю: at — край, лапки свешиваются.
func _guest_at(a: Actor) -> Vector2:
	if a.v("sit") < 0.5:
		return a.at + Vector2(0.0, -11.0)
	if a.v("chair", 1.0) < 0.5:
		return a.at + Vector2(0.0, -9.0)
	return a.at + Vector2(0.0, -11.0 + sin(a.age * 1.9) * 1.6)


func _flying_chair(cv: CanvasItem) -> void:
	_part(cv, [Rect2(-14.0, -13.0, 5.0, 23.0), Rect2(-13.0, -15.0, 3.0, 2.0)], SEAT[1])
	_fill(cv, [Rect2(-14.0, -13.0, 1.0, 22.0)], SEAT[0])
	_fill(cv, [Rect2(-10.0, -12.0, 1.0, 20.0)], SEAT[2])
	_part(cv, [Rect2(-14.0, 9.0, 24.0, 4.0), Rect2(-10.0, 13.0, 16.0, 2.0)], SEAT[1])
	_fill(cv, [Rect2(-14.0, 9.0, 24.0, 1.0)], SEAT[0])
	_fill(cv, [Rect2(-14.0, 12.0, 24.0, 1.0), Rect2(-10.0, 13.0, 16.0, 2.0)], SEAT[2])
	_fill(cv, [Rect2(-14.0, 10.0, 2.0, 1.0), Rect2(8.0, 10.0, 2.0, 1.0), Rect2(-13.0, -15.0, 3.0, 1.0)], GOLD)


func _glow_guest(cv: CanvasItem, a: Actor) -> void:
	if a.v("sit") < 0.5 or a.v("chair", 1.0) < 0.5:
		return
	_place(cv, _guest_at(a), a.face)
	var beat: int = int(a.age * 7.0) % 3
	for i in 3:
		var w: float = 12.0 - 4.0 * float(i)
		var lit: float = 0.85 if i == beat else 0.4
		cv.draw_rect(Rect2(-2.0 - w * 0.5, 17.0 + 3.0 * float(i), w, 1.0), Color(MINT, lit))
	cv.draw_rect(Rect2(-9.0, 15.0, 14.0, 1.0), Color(MINT, 0.9))


## Мудрец: тёмный котик с кисточками на ушах и горящими красными глазами в высоком кресле.
## turn: 0 — кресло спинкой к зрителю, 1 — повернулось.
func _paint_sage(cv: CanvasItem, a: Actor) -> void:
	var turn: float = a.v("turn", 1.0)
	_place(cv, a.at + Vector2(0.0, -14.0), a.face)
	# Ножка и подставка.
	_part(cv, [Rect2(-2.0, 9.0, 3.0, 5.0), Rect2(-7.0, 12.0, 13.0, 2.0)], GOLD_D)
	_fill(cv, [Rect2(-7.0, 12.0, 13.0, 1.0)], GOLD)
	if turn < 0.55:
		# Спинка с изнанки, у края поворота — узкая; над ней видны кончики ушей.
		var half: float = 13.0 if turn < 0.2 else (9.0 if turn < 0.4 else 4.0)
		if turn < 0.4:
			_part(cv, [Rect2(-half + 3.0, -25.0, 2.0, 5.0), Rect2(half - 6.0, -25.0, 2.0, 5.0)], Color("#3A3238"))
		_part(cv, [Rect2(-half, -21.0, half * 2.0 - 1.0, 30.0), Rect2(-half + 2.0, -23.0, half * 2.0 - 5.0, 2.0)], WINE[2])
		_fill(cv, [Rect2(-half, -21.0, 1.0, 30.0), Rect2(-half + 2.0, -23.0, half * 2.0 - 5.0, 1.0)], WINE[1])
		if turn < 0.4:
			# Золотая лапка — знак на изнанке.
			_fill(cv, [Rect2(-3.0, -8.0, 5.0, 4.0), Rect2(-4.0, -11.0, 1.0, 2.0), Rect2(-2.0, -12.0, 1.0, 2.0),
					Rect2(0.0, -12.0, 1.0, 2.0), Rect2(2.0, -11.0, 1.0, 2.0)], GOLD)
		return
	var back: float = 9.0 if turn < 0.75 else 19.0
	_part(cv, [Rect2(-14.0, -23.0, back, 32.0), Rect2(-12.0, -25.0, back - 4.0, 2.0)], WINE[2])
	_fill(cv, [Rect2(-14.0, -23.0, 1.0, 32.0), Rect2(-12.0, -25.0, back - 4.0, 1.0)], GOLD)
	_fill(cv, [Rect2(-12.0, -21.0, back - 4.0, 28.0)], WINE[1])
	_fill(cv, [Rect2(-12.0, -21.0, back - 4.0, 1.0), Rect2(-12.0, -21.0, 1.0, 28.0)], WINE[0])
	var lay: Dictionary = _lay(a, LOOK_SAGE)
	var fur: Color = Color("#3A3238")
	Avatar.draw(cv, lay, LOOK_SAGE, {"shadow": false})
	_robe(cv, a, lay, SAGE_ROBE, GOLD)
	_sleeve(cv, a, lay, SAGE_ROBE, fur)
	_mimic(cv, a, lay, fur, Color("#8A7A88"))
	# Сиденье и подлокотник — перед котиком.
	_part(cv, [Rect2(-14.0, 7.0, 22.0, 4.0)], WINE[1])
	_fill(cv, [Rect2(-14.0, 7.0, 22.0, 1.0)], WINE[0])
	_fill(cv, [Rect2(-14.0, 10.0, 22.0, 1.0)], WINE[2])
	_fill(cv, [Rect2(7.0, 8.0, 1.0, 2.0)], GOLD)


func _glow_sage(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("eyes", 1.0)
	if a.v("turn", 1.0) < 0.75 or lit <= 0.01 or a.v("shut") > 0.5:
		return
	if fmod(a.age + float(a.name.length()) * 0.37, 3.6) < 0.12:
		return
	_place(cv, a.at + Vector2(0.0, -14.0), a.face)
	var lay: Dictionary = _lay(a, LOOK_SAGE)
	var pulse: float = (0.75 + 0.25 * sin(a.age * 3.0)) * lit
	for key in ["eye_b", "eye_f"]:
		var e: Rect2 = lay[key]
		cv.draw_rect(e.grow(1.0), Color(EYE_RED, 0.26 * pulse))
		cv.draw_rect(e, Color(EYE_RED, lit))
		cv.draw_rect(Rect2(e.position + Vector2(e.size.x - 1.0, 1.0), Vector2(1.0, 2.0)), Color(Color("#FFD8A0"), lit))


## Котик в оранжевом: синяя мордочка, на лбу — третий глаз.
func _paint_monk(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at + Vector2(0.0, -11.0), a.face)
	var lay: Dictionary = _lay(a, LOOK_MONK)
	Avatar.draw(cv, lay, LOOK_MONK, {"shadow": false, "tint": BLUE[1], "tint_k": 1.0})
	_robe(cv, a, lay, MONK_ROBE, GOLD)
	_sleeve(cv, a, lay, MONK_ROBE, BLUE[1])
	_mimic(cv, a, lay, BLUE[1], BLUE_OUT)


## Идут на Луминару и сами светятся: ночь ворот их не гасит (lit).
func _glow_monk(cv: CanvasItem, a: Actor) -> void:
	if a.v("lit", 1.0) <= 0.5:
		return
	if a.depth != "over":
		_paint_monk(cv, a)
	_place(cv, a.at + Vector2(0.0, -11.0), a.face)
	var hy: float = (_lay(a, LOOK_MONK)["head_v"] as Rect2).position.y
	var pulse: float = 0.7 + 0.3 * sin(a.age * 4.0 + a.at.x)
	cv.draw_rect(Rect2(0.0, hy - 1.0, 4.0, 4.0), Color(MINT, 0.25 * pulse))
	cv.draw_rect(Rect2(1.0, hy, 2.0, 2.0), Color(MINT, pulse))


# ------------------------------------------------------------------ СИНИЕ ЛИЦА

## Лицо-барельеф в нише: спит (lit 0) или светится и говорит (lit 1). who — какое из пяти.
func _paint_face(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, 1, maxf(1.0, a.v("zoom", 1.0)))
	_fill(cv, [Rect2(-13.0, -20.0, 27.0, 24.0)], NICHE[0])
	_fill(cv, [Rect2(-13.0, -20.0, 27.0, 2.0), Rect2(-13.0, -20.0, 2.0, 24.0)], NICHE[1])
	_fill(cv, [Rect2(-13.0, 3.0, 27.0, 1.0), Rect2(13.0, -20.0, 1.0, 24.0)], NICHE[2])
	_face(cv, a, Color.WHITE)
	if a.v("lit") < 0.5:
		_fill(cv, [Rect2(-6.0, -8.0, 3.0, 2.0), Rect2(4.0, -8.0, 3.0, 2.0)], BLUE[2])
		_fill(cv, [Rect2(-6.0, -7.0, 3.0, 1.0), Rect2(4.0, -7.0, 3.0, 1.0)], BLUE_OUT)


func _face(cv: CanvasItem, a: Actor, tint: Color) -> void:
	var who: int = int(a.v("who"))
	cv.draw_texture(_art("face%d" % who, FACE, FACE_INK, "B", BLUE, false, _face_trait.bind(who)), Vector2(-8.0, -15.0), tint)
	cv.draw_rect(Rect2(-2.0, -4.0, 5.0, 2.0 if a.says(8.0) else 1.0), Color(BLUE_OUT, tint.a))


## Чем лица отличаются: ресницы, веснушки, щёки, корона.
static func _face_trait(img: Image, who: int) -> void:
	match who:
		1:
			img.set_pixel(1, 6, BLUE_OUT)
			img.set_pixel(15, 6, BLUE_OUT)
		2:
			for x in [2, 4, 12, 14]:
				img.set_pixel(x, 10, BLUE[2])
		3:
			img.fill_rect(Rect2i(7, 4, 3, 1), BLUE[0])
			img.fill_rect(Rect2i(8, 5, 1, 2), BLUE[0])
		4:
			img.fill_rect(Rect2i(5, 3, 7, 1), GOLD)
			for x in [5, 8, 11]:
				img.set_pixel(x, 2, GOLD)


func _glow_face(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit")
	if lit < 0.05:
		return
	_place(cv, a.at, 1, maxf(1.0, a.v("zoom", 1.0)))
	_face(cv, a, Color(1.0, 1.0, 1.0, lit))
	for ex in [-6.0, 4.0]:
		cv.draw_rect(Rect2(ex - 1.0, -9.0, 5.0, 4.0), Color(Color("#8CEBFF"), 0.22 * lit))
		cv.draw_rect(Rect2(ex, -8.0, 3.0, 2.0), Color(Color("#D8F8FF"), lit))


## Задняя стена зала: кирпич, как у столбов, только в тени. wide и tall — сколько клеток.
func _paint_slab(cv: CanvasItem, a: Actor) -> void:
	var size: Vector2 = Vector2(a.v("wide", 8.0), a.v("tall", 8.0)) * 16.0
	_place(cv, a.at)
	cv.draw_texture_rect(_brick(), Rect2(Vector2(-size.x * 0.5, -size.y), size), true)


## Проём, из которого льётся свет (lit): к середине ярче, ступенями.
func _glow_slab(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit")
	if lit <= 0.01:
		return
	var size: Vector2 = Vector2(a.v("wide", 8.0), a.v("tall", 8.0)) * 16.0
	_place(cv, a.at)
	for i in WARM.size():
		var w: float = roundf(size.x * (1.0 - 0.28 * float(i)) * 0.5) * 2.0
		var h: float = roundf(size.y * (1.0 - 0.16 * float(i)))
		cv.draw_rect(Rect2(-w * 0.5, -h, w, h), Color(WARM[i], lit))


## Плитка 16×16 узором bricks своих блоков (DB._paint_custom).
func _brick() -> ImageTexture:
	if not _arts.has("brick"):
		var img: Image = Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(SHADE[1])
		for row in 4:
			img.fill_rect(Rect2i(0, row * 4 + 3, 16, 1), SHADE[2])
			for bx in [0, 8]:
				var left: int = int(bx) + (row % 2) * 4
				for k in 6:
					img.set_pixel((left + k) % 16, row * 4, SHADE[0])
				img.fill_rect(Rect2i((left + 7) % 16, row * 4, 1, 3), SHADE[2])
		_arts["brick"] = ImageTexture.create_from_image(img)
	return _arts["brick"]


# ------------------------------------------------------------------ АДЕКВИТ

const SCREEN: Vector2 = Vector2(48.0, 27.0)
const RIPPLE: Array = [Color("#A8E6FF"), Color("#4AA6E0"), Color("#1F5FA6")]
const FRONT_BOX: Rect2 = Rect2(-66.0, -100.0, 132.0, 104.0)
const SIDE_BOX: Rect2 = Rect2(-66.0, -100.0, 132.0, 104.0)


## front: 1 — анфас, 0 — в три четверти; bow — поклон 0…1; mon — есть ли экраны;
## feed — что на них: 0 — темно, 1 — рябь, 2 — кадры; gait — шаг, циклов в секунду; run — галоп.
func _paint_adekvit(cv: CanvasItem, a: Actor) -> void:
	var front: bool = a.v("front") > 0.5
	var pose: Array = _pose_front(a) if front else _pose_side(a)
	var hop: float = roundf(a.v("hop"))
	_place(cv, a.at - Vector2(0.0, hop), 1 if front else a.face)
	var box: Rect2 = FRONT_BOX if front else SIDE_BOX
	cv.draw_texture(pose[0], box.position)
	if a.v("mon", 1.0) > 0.5:
		for r in _screens(a, front):
			cv.draw_rect(r, Color("#1A1630"))
			# Блик на тёмном стекле — косая полоска ступеньками.
			for i in 7:
				cv.draw_rect(Rect2(r.position + Vector2(5.0 + float(i), 11.0 - float(i)), Vector2(3.0, 1.0)), Color("#2C2648"))
	cv.draw_texture(pose[1], box.position)
	var tex: ImageTexture = _head(a.says(8.0))
	cv.draw_texture(tex, pose[2])


func _head(open: bool) -> ImageTexture:
	var rows: Array = HEAD.duplicate()
	if open:
		rows[27] = HEAD_TALK[0]
		rows[28] = HEAD_TALK[1]
	return _art("head%d" % int(open), rows, HEAD_INK, "P", PINK, false, _fringe)


## Чёлка — неровные пряди между ушками, над глазами. Блик в глазах котика — с одной стороны.
static func _fringe(img: Image) -> void:
	img.fill_rect(Rect2i(8, 2, 9, 1), OUT)
	for i in FRINGE.size():
		img.fill_rect(Rect2i(7 + i, 3, 1, int(FRINGE[i])), MANE)
	img.fill_rect(Rect2i(9, 4, 4, 1), MANE_HI)
	img.fill_rect(Rect2i(14, 4, 1, 2), MANE_HI)
	img.set_pixel(17, 24, HEAD_INK["e"])
	img.set_pixel(15, 24, Color.WHITE)


## Такт шага: восемь положений на цикл, чтобы ноги переступали пикселями, а не скользили.
static func _tick(a: Actor) -> int:
	return int(floorf(a.phase * 8.0)) % 8 if a.v("gait") > 0.0 else -1


## Качка экранов: оба едут вместе со спиной.
func _rock(a: Actor, k: int) -> float:
	var t: int = _tick(a)
	if t < 0:
		return 0.0
	return [0.0, -1.0, -1.0, 0.0, 0.0, 1.0, 1.0, 0.0][(t + k * 4) % 8]


func _screens(a: Actor, front: bool) -> Array:
	var rects: Array = []
	for k in 2:
		var x: float = (-9.0 - SCREEN.x) if k == 0 else 9.0
		var y: float = -76.0 + _rock(a, k)
		if not front:
			x = -58.0 if k == 0 else 4.0
			y -= 2.0 if k == 1 else -2.0
		rects.append(Rect2(x, y, SCREEN.x, SCREEN.y))
	return rects


## Анфас: [за экранами, перед ними, где голова].
func _pose_front(a: Actor) -> Array:
	var t: int = _tick(a)
	var bow: int = int(roundf(a.v("bow") * 8.0))
	var mon: bool = a.v("mon", 1.0) > 0.5
	var key: String = "front%d_%d_%d" % [t, bow, int(mon)]
	var dip: float = float(bow) / 8.0
	var bob: float = -1.0 if t == 1 or t == 5 else 0.0
	var head_at: Vector2 = Vector2(-12.0, lerpf(-88.0, -47.0, dip) + bob)
	if not _arts.has(key):
		var back: Sketch = Sketch.new(FRONT_BOX)
		for side in [-1.0, 1.0]:
			var far_up: bool = (t >= 5) if side < 0.0 else (t >= 1 and t <= 3)
			_leg_front(back, side * 10.0, -29.0, 5.0 if far_up else 3.0, PINK_FAR, METAL_FAR)
		if mon:
			_stand(back, _screens(a, true))
		var fore: Sketch = Sketch.new(FRONT_BOX)
		for side in [-1.0, 1.0]:
			var up: bool = (t >= 1 and t <= 3) if side < 0.0 else (t >= 5)
			_leg_front(fore, side * 4.0, -27.0, 4.0 if up else 0.0, PINK, METAL)
		# Тело и шея — одно пятно: шея растёт из груди. В поклоне она короче: уходит к зрителю.
		var top: float = head_at.y + 14.0
		fore.part(func(c: PixelCanvas) -> void:
			_blob(c, 0.0, -41.0 + bob, [5, 7, 9, 10, 11, 12, 12, 12, 12, 12, 11, 10, 9, 7, 5])
			c.draw_rect(Rect2(-3.0, top, 7.0, maxf(1.0, -36.0 - top)), Color.WHITE), PINK, PINK_OUT)
		for side in [-4.0, 4.0]:
			fore.dab(Rect2(side, -40.0 + bob, 1.0, 4.0), PINK[2])
		fore.dab(Rect2(-3.0, -29.0 + bob, 7.0, 1.0), PINK[2])
		_arts[key] = [ImageTexture.create_from_image(back.img), ImageTexture.create_from_image(fore.img)]
	return [_arts[key][0], _arts[key][1], head_at]


## Нога анфас: тонкая, на полпути шарнир, внизу копытце; поднятая — короче.
func _leg_front(s: Sketch, x: float, top: float, lift: float, tones: Array, metal: Array) -> void:
	var foot: float = -lift
	var knee: float = -13.0 - lift * 0.75
	s.part(func(c: PixelCanvas) -> void: c.draw_rect(Rect2(x - 1.0, top, 3.0, foot - 3.0 - top), Color.WHITE), tones, PINK_OUT)
	s.part(func(c: PixelCanvas) -> void: c.draw_rect(Rect2(x - 1.0, roundf(knee), 3.0, 3.0), Color.WHITE), metal, OUT)
	s.part(func(c: PixelCanvas) -> void: c.draw_rect(Rect2(x - 1.0, foot - 3.0, 3.0, 3.0), Color.WHITE), HOOF, OUT)


## Два экрана на перекладине от спины.
func _stand(s: Sketch, rects: Array) -> void:
	s.part(func(c: PixelCanvas) -> void:
		for r in rects:
			var foot: Vector2 = Vector2((r as Rect2).get_center().x, (r as Rect2).end.y + 2.0)
			c.draw_line(Vector2(signf(foot.x) * 5.0, -35.0), Vector2(foot.x, -41.0), Color.WHITE, 3.0)
			c.draw_line(Vector2(foot.x, -41.0), foot, Color.WHITE, 3.0), METAL, OUT)
	for r in rects:
		var frame: Rect2 = (r as Rect2).grow(3.0)
		s.part(func(c: PixelCanvas) -> void: c.draw_rect(frame, Color.WHITE),
				[Color("#6E6590"), Color("#4A4268"), Color("#332C4C")], OUT)
		s.dab(Rect2(frame.end.x - 5.0, frame.end.y - 2.0, 2.0, 1.0), MINT)


## Ряды от верха: cx — середина, y0 — верхняя строка, widths — половина ширины каждой строки.
static func _blob(c: PixelCanvas, cx: float, y0: float, widths: Array) -> void:
	for i in widths.size():
		c.draw_rect(Rect2(cx - float(widths[i]), y0 + float(i), float(widths[i]) * 2.0 + 1.0, 1.0), Color.WHITE)


## В три четверти: четыре ноги шагают, передние сгибаются коленом вперёд, задние — скакательным
## суставом назад.
func _pose_side(a: Actor) -> Array:
	var run: bool = a.v("run") > 0.5
	var t: int = _tick(a)
	var mon: bool = a.v("mon", 1.0) > 0.5
	var key: String = "side%d_%d_%d" % [t, int(run), int(mon)]
	var bob: float = 0.0
	if run and t >= 0:
		bob = [0.0, -2.0, -4.0, -3.0, -1.0, 0.0, 1.0, 1.0][t]
	elif t >= 0:
		bob = -1.0 if t % 4 == 1 else 0.0
	var head_at: Vector2 = Vector2(9.0, -89.0 + bob)
	if run:
		head_at = Vector2(14.0, -78.0 + bob)
	if not _arts.has(key):
		var back: Sketch = Sketch.new(SIDE_BOX)
		_leg_side(back, Vector2(-6.0, -25.0 + bob), _foot(t, 4, -6.0, run, true), -1.0, PINK_FAR, METAL_FAR)
		_leg_side(back, Vector2(14.0, -24.0 + bob), _foot(t, 6, 15.0, run, false), 1.0, PINK_FAR, METAL_FAR)
		if mon:
			_stand(back, _screens(a, false))
		var fore: Sketch = Sketch.new(SIDE_BOX)
		# Хвост завитком, как у котиков, с тёмной кисточкой.
		var wag: float = 0.0 if t < 0 else ([0.0, 1.0, 1.0, 0.0, 0.0, -1.0, -1.0, 0.0][t] as float)
		fore.part(func(c: PixelCanvas) -> void:
			c.draw_polyline(PackedVector2Array([Vector2(-17.0, -32.0 + bob), Vector2(-24.0, -34.0 + bob),
					Vector2(-27.0, -41.0 + bob), Vector2(-24.0 + wag, -47.0 + bob)]), Color.WHITE, 3.0), PINK, PINK_OUT)
		fore.part(_blob.bind(-24.0 + wag, -54.0 + bob, [0, 1, 2, 2, 2, 1]), [MANE_HI, MANE, MANE], OUT)
		_leg_side(fore, Vector2(-13.0, -25.0 + bob), _foot(t, 0, -13.0, run, true), -1.0, PINK, METAL)
		_leg_side(fore, Vector2(9.0, -24.0 + bob), _foot(t, 2, 9.0, run, false), 1.0, PINK, METAL)
		# Тело и шея — одно пятно.
		var neck: PackedVector2Array = PackedVector2Array([Vector2(10.0, -32.0 + bob), Vector2(16.0, -42.0 + bob),
				head_at + Vector2(10.0, 28.0)])
		fore.part(func(c: PixelCanvas) -> void:
			_blob(c, -2.0, -38.0 + bob, [11, 14, 16, 17, 18, 18, 18, 18, 18, 17, 17, 16, 14, 11, 7])
			c.draw_polyline(neck, Color.WHITE, 7.0), PINK, PINK_OUT)
		_arts[key] = [ImageTexture.create_from_image(back.img), ImageTexture.create_from_image(fore.img)]
	return [_arts[key][0], _arts[key][1], head_at]


## Куда ставит копытце нога со сдвигом фазы shift (восьмые доли): опора — едет назад, перенос — дугой вперёд.
static func _foot(t: int, shift: int, x: float, run: bool, hind: bool) -> Vector2:
	if t < 0:
		return Vector2(x, 0.0)
	if run:
		# Галоп: задние толкаются вместе, передние ловят землю; в воздухе ноги собраны.
		var g: int = (t + (0 if hind else 4) + (1 if shift % 4 != 0 else 0)) % 8
		var reach: Array = [10.0, 5.0, -2.0, -9.0, -13.0, -8.0, 0.0, 8.0]
		var high: Array = [0.0, 0.0, 0.0, 0.0, 4.0, 9.0, 10.0, 5.0]
		return Vector2(x + float(reach[g]), -float(high[g]))
	var k: int = (t + shift) % 8
	var step: Array = [6.0, 3.0, 0.0, -3.0, -6.0, -3.0, 1.0, 5.0]
	var lift: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 5.0, 7.0, 4.0]
	return Vector2(x + float(step[k]), -float(lift[k]))


## Сустав между бедром и копытцем: side 1 — вперёд, -1 — назад.
static func _joint(hip: Vector2, foot: Vector2, l1: float, l2: float, side: float) -> Vector2:
	var d: float = clampf(hip.distance_to(foot), absf(l1 - l2) + 0.1, l1 + l2 - 0.1)
	var along: float = (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var off: float = maxf(1.5, sqrt(maxf(0.0, l1 * l1 - along * along)))
	var dir: Vector2 = (foot - hip).normalized()
	return hip + dir * along + Vector2(dir.y, -dir.x) * off * side


## Нога сбоку: бедро, шарнир, тонкая голень, копытце. side — куда сгибается сустав.
func _leg_side(s: Sketch, hip: Vector2, foot: Vector2, side: float, tones: Array, metal: Array) -> void:
	var ankle: Vector2 = foot + Vector2(0.0, -3.0)
	var knee: Vector2 = _joint(hip, ankle, 11.0, 11.0, side)
	s.part(func(c: PixelCanvas) -> void:
		c.draw_line(hip, knee, Color.WHITE, 4.0)
		c.draw_line(knee, ankle, Color.WHITE, 2.0), tones, PINK_OUT)
	s.part(func(c: PixelCanvas) -> void: c.draw_rect(Rect2((knee - Vector2(1.0, 1.0)).round(), Vector2(3.0, 3.0)), Color.WHITE),
			metal, OUT)
	s.part(func(c: PixelCanvas) -> void: c.draw_rect(Rect2((foot + Vector2(-1.0, -3.0)).round(), Vector2(4.0, 3.0)), Color.WHITE),
			HOOF, OUT)


## Экраны светятся сами: рябь или кадры с Мурлуги, на обоих одно и то же. Голова их заслоняет.
func _glow_adekvit(cv: CanvasItem, a: Actor) -> void:
	var feed: float = a.v("feed")
	if feed < 0.05 or a.v("mon", 1.0) < 0.5:
		return
	var front: bool = a.v("front") > 0.5
	_place(cv, a.at - Vector2(0.0, roundf(a.v("hop"))), 1 if front else a.face)
	for r in _screens(a, front):
		_screen(cv, r, a, feed)
	# Шея и голова — снова, поверх света экранов и в своём ночном тоне.
	var pose: Array = _pose_front(a) if front else _pose_side(a)
	var dim: Color = SkyBackdrop.ambient(Game.daylight()) * _lamp()
	cv.draw_texture(pose[1], (FRONT_BOX if front else SIDE_BOX).position, Color(dim, 1.0))
	cv.draw_texture(_head(a.says(8.0)), pose[2], Color(dim, 1.0))


func _screen(cv: CanvasItem, r: Rect2, a: Actor, feed: float) -> void:
	var tex: Texture2D = _feed_frame() if feed > 1.0 else null
	if tex != null:
		cv.draw_texture_rect(tex, r, false)
	if feed < 2.0:
		var show: float = minf(1.0, feed) if feed <= 1.0 else 2.0 - feed
		cv.draw_texture(_ripple(int(a.age * 14.0) % 12), r.position, Color(1.0, 1.0, 1.0, show))


## Голубая рябь: круги расходятся от середины экрана, двенадцать кадров по кругу.
func _ripple(step: int) -> ImageTexture:
	var key: String = "ripple%d" % step
	if not _arts.has(key):
		var img: Image = Image.create(int(SCREEN.x), int(SCREEN.y), false, Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				var far: float = Vector2(float(x) - 23.5, (float(y) - 13.0) * 1.4).length()
				var wave: float = fposmod(far / 9.0 - float(step) / 12.0, 1.0)
				img.set_pixel(x, y, RIPPLE[0] if wave < 0.18 else (RIPPLE[1] if wave < 0.5 else RIPPLE[2]))
		_arts[key] = ImageTexture.create_from_image(img)
	return _arts[key]


func _load_feed(f) -> void:
	_feed = {}
	if not f is Dictionary:
		return
	var folder: String = String(f.get("dir", ""))
	var frames: Array = []
	var names: PackedStringArray = DirAccess.get_files_at(folder)
	names.sort()
	for one in names:
		var img: Image = Image.load_from_file(folder.path_join(one))
		if img != null:
			img.generate_mipmaps()
			frames.append(ImageTexture.create_from_image(img))
	if not frames.is_empty():
		_feed = {"frames": frames, "fps": float(f.get("fps", 30.0)), "t": float(f.get("from", 0.0))}


func _feed_frame() -> Texture2D:
	if _feed.is_empty():
		return null
	var frames: Array = _feed["frames"]
	return frames[clampi(int(float(_feed["t"]) * float(_feed["fps"])), 0, frames.size() - 1)]


# ------------------------------------------------------------------ РЕКВИЗИТ

## Огромная звёздная лапа поднимается из воды (rise 0…1): рисуется за тайлами, воду и борт
## бассейна не трогает.
func _paint_paw(cv: CanvasItem, a: Actor) -> void:
	var tex: ImageTexture = _art("paw", PAW, PAW_INK, "B", STAR_FUR, true, _paw_stars)
	var tall: float = float(PAW.size()) * 2.0
	var sink: float = roundf((1.0 - a.v("rise")) * tall)
	_place(cv, a.at + Vector2(0.0, sink - tall), 1, 2.0)
	cv.draw_texture(tex, Vector2(-11.0, 0.0))


static func _paw_stars(img: Image) -> void:
	for p in [[4, 9], [16, 16], [8, 18], [14, 22], [7, 26], [12, 28]]:
		img.set_pixel(int(p[0]), int(p[1]), Color("#FFE7A0"))
	for y in [13, 14]:
		for x in img.get_width():
			if img.get_pixel(x, y).is_equal_approx(PAD) and not img.get_pixel(x, y + 1).is_equal_approx(PAD):
				img.set_pixel(x, y, PAD_D)


## Зеркальный шар на нитке: клеточки по очереди ловят свет.
func _paint_ball(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, 1, a.v("zoom", 1.0))
	cv.draw_rect(Rect2(0.0, -8.0 - a.v("cord", 60.0), 1.0, a.v("cord", 60.0)), Color("#6A6076"))
	_ball(cv, a, false)


func _glow_ball(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, 1, a.v("zoom", 1.0))
	_ball(cv, a, true)


func _ball(cv: CanvasItem, a: Actor, sparks: bool) -> void:
	var tones: Array = [Color("#E8EEF8"), Color("#A8B4CC"), Color("#7888AC"), Color("#F2B6D2"), Color("#8CEBFF")]
	if not sparks:
		_fill(cv, [Rect2(-4.0, -8.0, 9.0, 17.0), Rect2(-8.0, -4.0, 17.0, 9.0), Rect2(-6.0, -7.0, 13.0, 15.0),
				Rect2(-7.0, -6.0, 15.0, 13.0)], OUT)
	var turn: int = int(a.age * 5.0)
	for j in range(-2, 3):
		var half: int = 2 if absi(j) < 2 else 1
		for i in range(-half, half + 1):
			var n: int = posmod((i + turn) * 7 + j * 13 + absi(int(a.at.x)), 11)
			var cell: Rect2 = Rect2(float(i) * 3.0 - 1.0, float(j) * 3.0 - 1.0, 2.0, 2.0)
			if not sparks:
				cv.draw_rect(cell, tones[n % 5])
			elif n == 0:
				cv.draw_rect(cell, Color.WHITE)
				cv.draw_rect(Rect2(cell.position + Vector2(0.0, -2.0), Vector2(1.0, 5.0)), Color(1, 1, 1, 0.7))
				cv.draw_rect(Rect2(cell.position + Vector2(-2.0, 0.0), Vector2(5.0, 1.0)), Color(1, 1, 1, 0.7))


## Веер капель вокруг лапы, пока она поднимается: каждая летит своей дугой и падает в воду.
func _glow_paw(cv: CanvasItem, a: Actor) -> void:
	if not a.slides.has("rise"):
		return
	_place(cv, a.at)
	for i in 14:
		var k: float = fposmod(a.age * 1.1 + float(i) * 0.37, 1.0)
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var x: float = side * (14.0 + float((i * 5) % 9) + k * (8.0 + float((i * 7) % 11)))
		var y: float = -8.0 - sin(k * PI) * (14.0 + float((i * 11) % 17))
		cv.draw_rect(Rect2(Vector2(x, y).round(), Vector2(2.0, 2.0) if i % 3 == 0 else Vector2(1.0, 2.0)),
				RIPPLE[i % 2])


# ------------------------------------------------------------------ МИР, КОТОРОГО ЕЩЁ НЕТ

## Чертёж вещи без имени: светлый пунктир бежит по контуру клеток, внутри — едва заметная заливка.
func _glow_plan(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit", 1.0)
	if lit <= 0.01:
		return
	cv.draw_set_transform(a.at.round())
	var cells: Dictionary = {}
	for r in a.plan:
		for y in range(int(r[1]), int(r[3]) + 1):
			for x in range(int(r[0]), int(r[2]) + 1):
				cells[Vector2i(x, y)] = true
	var run: float = floorf(a.age * 7.0) * 2.0
	for c in cells:
		var o: Vector2 = Vector2(c) * 16.0
		cv.draw_rect(Rect2(o, Vector2(16.0, 16.0)), Color(PLAN, 0.16 * lit))
		for k in range(0, 16, 2):
			if fposmod(float((c.x + c.y) * 16 + k) - run, 16.0) >= 10.0:
				continue
			var s: float = float(k)
			if not cells.has(c + Vector2i.UP):
				cv.draw_rect(Rect2(o + Vector2(s, 0.0), Vector2(2.0, 2.0)), Color(PLAN, lit))
			if not cells.has(c + Vector2i.DOWN):
				cv.draw_rect(Rect2(o + Vector2(s, 14.0), Vector2(2.0, 2.0)), Color(PLAN, lit))
			if not cells.has(c + Vector2i.LEFT):
				cv.draw_rect(Rect2(o + Vector2(0.0, s), Vector2(2.0, 2.0)), Color(PLAN, lit))
			if not cells.has(c + Vector2i.RIGHT):
				cv.draw_rect(Rect2(o + Vector2(14.0, s), Vector2(2.0, 2.0)), Color(PLAN, lit))


## Ветка с красными листьями: от ствола (at) вбок, листья качаются; touch — их тронули лапкой.
func _paint_bough(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, a.face)
	_part(cv, [Rect2(0.0, -2.0, 14.0, 3.0), Rect2(13.0, -4.0, 14.0, 3.0), Rect2(26.0, -5.0, 10.0, 2.0)], BARK)
	_fill(cv, [Rect2(0.0, -2.0, 14.0, 1.0), Rect2(13.0, -4.0, 14.0, 1.0)], Color("#8A6048"))
	for i in LEAF_AT.size():
		var p: Vector2 = LEAF_AT[i]
		var swing: float = sin(a.age * 2.1 + float(i) * 0.9) * (0.8 + 2.2 * a.v("touch"))
		var o: Vector2 = Vector2(p.x + roundf(swing), p.y + roundf(absf(swing) * 0.3))
		cv.draw_rect(Rect2(p.x, -3.0, 1.0, maxf(0.0, p.y + 3.0)), BARK)
		_part(cv, [Rect2(o.x - 2.0, o.y, 5.0, 4.0), Rect2(o.x - 1.0, o.y + 4.0, 3.0, 2.0)], RED_LEAF[1], Color("#5E1420"))
		cv.draw_rect(Rect2(o.x - 2.0, o.y, 4.0, 1.0), RED_LEAF[0])
		cv.draw_rect(Rect2(o.x + 1.0, o.y + 2.0, 2.0, 2.0), RED_LEAF[2])


## Розовое облако: size 0…2, tone 0…2 (ближе — темнее). Макропиксель 2×2, три ровных тона.
func _paint_cloud(cv: CanvasItem, a: Actor) -> void:
	var tex: ImageTexture = _cloud(int(a.v("size", 1.0)), int(a.v("tone")))
	_place(cv, a.at + Vector2(0.0, sin(a.age * 0.5 + a.at.x) * 1.5), a.face)
	cv.draw_texture(tex, Vector2(-tex.get_width() * 0.5, -tex.get_height()))


func _cloud(size: int, tone: int) -> ImageTexture:
	var key: String = "cloud%d_%d" % [size, tone]
	if not _arts.has(key):
		var puffs: Array = PUFFS[size]
		var tones: Array = CLOUD[tone]
		var box: Vector2i = CLOUD_BOX[size]
		var img: Image = Image.create(box.x, box.y, false, Image.FORMAT_RGBA8)
		for y in range(0, box.y, 2):
			for x in range(0, box.x, 2):
				var p: Vector2 = Vector2(float(x) + 1.0, float(y) + 1.0)
				var deep: int = 0
				for puff in puffs:
					var c: Vector2 = Vector2(float(puff[0]), float(puff[1]))
					var r: float = float(puff[2])
					if p.distance_to(c) < r:
						deep = maxi(deep, 1)
					if p.distance_to(c + Vector2(-1.0, -3.0)) < r - 3.0:
						deep = maxi(deep, 2)
					if p.distance_to(c + Vector2(-3.0, -6.0)) < r - 8.0:
						deep = 3
				if deep > 0:
					img.fill_rect(Rect2i(x, y, 2, 2), tones[3 - deep])
		_arts[key] = ImageTexture.create_from_image(img)
	return _arts[key]


## Сон во весь кадр: узел с шейдером живёт, пока есть актёр kind "dream"; его число gait — скорость.
func _tick_dream() -> void:
	var a: Actor = null
	for one in actors:
		if one.kind == "dream":
			a = one
	if a == null:
		if _dream != null:
			_dream.queue_free()
			_dream = null
		return
	if _dream == null:
		# С диска, мимо кэша: на примерке шейдер правят, не перезапуская игру.
		var code: GDScript = GDScript.new()
		code.source_code = FileAccess.get_file_as_string(DREAM)
		code.reload()
		_dream = code.new()
		add_child(_dream)
	_dream.call("show_dream", {"eye": a.at, "t": a.phase, "tunnel": a.v("tunnel"), "reach": a.v("reach", 4000.0),
			"light": a.v("light"), "shape": Vector2(a.v("wide", 1.6), 1.0)})


## Камера выпуска: зум игрока ближе 4.4 не пускает, а мордочке крупным планом нужно больше.
## Ход — с разгоном и торможением, зум меняется в равное число раз за равное время.
func _aim(o) -> void:
	if not o is Dictionary:
		_lens = {}
		return
	if o.has("at"):
		_lens = {"at": _xy(o["at"]), "zoom": float(o.get("zoom", _lens.get("zoom", 2.0)))}
	if _lens.is_empty():
		return
	if o.has("move") or o.has("to"):
		_lens["way"] = [_lens["at"], _xy(o["move"]) if o.has("move") else _lens["at"], _lens["zoom"],
				float(o.get("to", _lens["zoom"])), 0.0, maxf(0.001, float(o.get("sec", 1.0))), bool(o.get("even", false))]


func _tick_lens(delta: float) -> void:
	if _lens.is_empty():
		return
	if _lens.has("way"):
		var w: Array = _lens["way"]
		w[4] = float(w[4]) + delta
		var k: float = clampf(float(w[4]) / float(w[5]), 0.0, 1.0)
		k = k if bool(w[6]) else _ease(k)
		_lens["at"] = (w[0] as Vector2).lerp(w[1], k)
		_lens["zoom"] = exp(lerpf(log(float(w[2])), log(float(w[3])), k))
		if float(w[4]) >= float(w[5]):
			_lens.erase("way")
	var hero: Node = get_tree().current_scene.get("player")
	var cam: Camera2D = hero.get("camera") if hero != null else null
	if cam == null:
		return
	cam.zoom = Vector2.ONE * float(_lens["zoom"])
	cam.global_position = _lens["at"]
	cam.reset_smoothing()
	cam.force_update_scroll()
	var sky: SkyBackdrop = _sky()
	if sky != null:
		sky._process(0.0)


func _sky() -> SkyBackdrop:
	for n in get_tree().current_scene.get_children():
		if n is SkyBackdrop:
			return n
	return null


## Планета в небе: где и какого размера (доли кадра), красный ли месяц. Меняется только небо
## этого процесса: к коду шейдера игры добавлены два числа, без них он рисует, как рисовал.
func _moon(o) -> void:
	var sky: SkyBackdrop = _sky()
	if sky == null:
		return
	if not sky.has_meta("film_moon"):
		sky.set_meta("film_moon", true)
		var home: Shader = sky._mat.shader
		home.code = home.code \
				.replace("uniform float sun_a = 1.0;", "uniform float sun_a = 1.0;\nuniform vec3 moon = vec3(0.78, 0.28, 0.36);\nuniform float moon_red = 0.0;") \
				.replace("vec2(view.x * 0.78, view.y * 0.28)", "vec2(view.x * moon.x, view.y * moon.y)") \
				.replace("view.y * 0.36", "view.y * moon.z") \
				.replace("col = mix(g, sky_top, 1.0 - lit);", MOON_CODE)
	var own: bool = o is Dictionary
	var m: Array = o.get("moon", [0.78, 0.28, 0.36]) if own else [0.78, 0.28, 0.36]
	sky._mat.set_shader_parameter("moon", Vector3(float(m[0]), float(m[1]), float(m[2])))
	sky._mat.set_shader_parameter("moon_red", 1.0 if own and bool(o.get("red", false)) else 0.0)
	_sun = float(o.get("sun", -1.0)) if own else -1.0     # закатное солнце при красном месяце лишнее
