class_name Grave
extends Node2D
## Могилка героя (Graves): рисунок собирается из записи — вид места, форма, гравировка,
## украшение, бантик цвета котика, цветы. Камень запекается один раз (PixelCanvas,
## 1 пиксель = 1 px мира), поверх кадра — живое: огонёк свечки, пузырьки, искры,
## мигание лампочки, цветы. Мимо проходишь — фон; E рядом — надпись или цветок.

const OUT: Color = Color("#2A1E24")
const BOX: Rect2 = Rect2(-18.0, -36.0, 36.0, 38.0)
## Тона вида: основа, тень, блик, акцент.
const TONES: Dictionary = {
	"meadow": ["#A49CB0", "#746C82", "#CEC6DA", "#7CC25A"],
	"snow": ["#B4C0D2", "#7E8CA4", "#E2EAF4", "#F6FAFF"],
	"mushroom": ["#F2E6D0", "#C8B89E", "#FFF8EC", "#E0483E"],
	"cave": ["#7B6786", "#4E3F5C", "#A08AAE", "#7FE6D2"],
	"deep": ["#3A2E44", "#1E1626", "#5A4A66", "#FF9A4A"],
	"water": ["#F4C8B8", "#C8907E", "#FFE8E0", "#3FA37A"],
	"lava": ["#4A3A38", "#241A1A", "#6A5450", "#FF7A30"],
	"village": ["#A86E44", "#7A4A2C", "#C89260", "#E03A5A"],
	"camp": ["#C8C2B8", "#8A847C", "#ECE6DC", "#7FE6D2"],
	"peak": ["#9CA3B4", "#6C7386", "#C8CEDC", "#F6FAFF"],
	"ash": ["#4A3A38", "#241A1A", "#6A5450", "#FF7A30"],
	"city": ["#BDB6C6", "#8A8496", "#E4DEEC", "#FFD84A"],
	"forest": ["#8A9A8A", "#5E6E60", "#B4C4B4", "#4E8A3E"],   # Ёлочный лес: камень во мху
	"bones": ["#D8B88A", "#A88A60", "#F0D8B0", "#EDE2C8"],   # Костяной край: песчаник, косточка
}

## Падает на дно ямы (fall_from), px/с²: как вещи (ItemEntity._fall).
const FALL_PULL: float = 900.0
## Сколько видна пыль из-под упавшей могилки, с.
const DUST: float = 0.4

var rec: Dictionary = {}
var _t: float = 0.0
var _seen: bool = false
## Где могилка встанет, когда долетит (y); выше этой черты — ещё падает.
var _rest_y: float = -INF
var _fall_v: float = 0.0
var _dust: float = 0.0
var cv = null
static var _baked: Dictionary = {}


static func create(r: Dictionary) -> Grave:
	var g: Grave = Grave.new()
	g.rec = r
	g.position = Vector2(float(int(r["x"]) * World.TILE) + World.TILE * 0.5, float((int(r["y"]) + 1) * World.TILE))
	return g


## Могилка стояла в точке from, а теперь её место ниже (землю под ней выкопали): долетает до него
## на глазах. Встала в другом столбце — переставили, а не уронили: там и появится.
func fall_from(from: Vector2) -> void:
	if absf(from.x - position.x) < 1.0 and from.y < position.y:
		_rest_y = position.y
		position.y = from.y


func _ready() -> void:
	add_to_group("grave")
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	if rec.has("lift"):
		_follow()
	elif position.y < _rest_y:
		_fall(delta)
	_seen = UI.eye().distance_to(global_position) < 900.0   # герой или камера редактора карты
	if not _seen:
		return
	_t += delta
	_dust = maxf(0.0, _dust - delta)
	if material == null:
		var em: Node = get_tree().get_first_node_in_group("emission")
		if em != null:
			material = em.get("tile_material")   # кристалл, жар трещин и огоньки светятся ночью
	queue_redraw()


## Долетела до дна — стукнула и подняла пыль.
func _fall(delta: float) -> void:
	_fall_v += FALL_PULL * delta
	position.y = minf(position.y + _fall_v * delta, _rest_y)
	if position.y < _rest_y:
		return
	_fall_v = 0.0
	_dust = DUST
	if _seen:
		Sfx.play_at("place", global_position, -10.0, 0.7)


## Могилка в лапах (Graves, «lift» — ник того, кто несёт): едет над головой героя, вдвое
## меньше. Героя с таким ником нет — стоит, где стояла, и там, где считают мир (одиночная
## игра, хост), её больше никто не несёт: иначе её было бы ни прочитать, ни взять.
func _follow() -> void:
	var who: String = String(rec.get("lift", ""))
	if who == "":
		return
	for h in Game.players:
		if h != null and is_instance_valid(h) and h.has_method("grave_nick") and String(h.call("grave_nick")) == who:
			global_position = (h as Node2D).global_position + Vector2(0.0, -18.0)
			scale = Vector2(0.5, 0.5)
			return
	if Net.is_authority():
		World.grave_orphan(rec)


func kind() -> String:
	return String(rec.get("kind", "meadow"))


func _tone(i: int) -> Color:
	return Color(String(TONES.get(kind(), TONES["meadow"])[i]))


func _accent() -> Color:
	return Avatar.CAT_COATS[clampi(int(rec.get("coat", 0)), 0, Avatar.CAT_COATS.size() - 1)]["base"]


func _draw() -> void:
	if not _seen or not PixelCanvas.can_draw():
		return
	var key: String = "%d_%s_%d" % [int(rec.get("seed", 0)), kind(), int(rec.get("coat", 0))]
	if not _baked.has(key):
		cv = PixelCanvas.baked(BOX)
		_paint()
		_baked[key] = {"tex": cv.texture(), "at": cv.top_left()}
		if _baked.size() > 64:
			_baked.erase(_baked.keys()[0])
	var b: Dictionary = _baked[key]
	draw_texture(b["tex"], b["at"])
	cv = PixelCanvas.live(self)
	_live()


# ------------------------------------------------------------------ КАМЕНЬ

func _paint() -> void:
	# Холмик земли с травкой (у воды — песок с водорослями).
	var mound: Color = Color("#C8A878") if kind() == "water" else Color("#8A6A50")
	cv.draw_rect(Rect2(-11.0, -2.0, 22.0, 3.0), PixelCanvas.edge(mound))
	cv.draw_rect(Rect2(-10.0, -2.0, 20.0, 2.0), mound)
	match kind():
		"mushroom":
			_mushroom()
		"cave":
			_cairn()
		"water":
			_shell()
		_:
			_stone(String(Graves.pick(rec, Graves.SHAPES, 3)))
	_decor(String(Graves.pick(rec, Graves.DECOR, 5)))
	# Травка у подножия (не в воде, лаве, глубине, снегу и пепле).
	if kind() in ["meadow", "village", "camp", "mushroom", "city"]:
		var grass: Color = Color("#9A72D0") if World.biome == Biomes.MUSHROOM else _tone(3) if kind() == "meadow" else Color("#7CC25A")
		for gx in [-9, -6, 5, 8]:
			cv.draw_rect(Rect2(float(gx), -4.0, 1.0, 2.0), grass)
			cv.draw_rect(Rect2(float(gx) + 1.0, -3.0, 1.0, 1.0), grass)


## Камень формы shape: основа с контуром, блик слева, тень справа, гравировка, бантик.
func _stone(shape: String) -> void:
	var base: Color = _tone(0)
	var dark: Color = _tone(1)
	var hi: Color = _tone(2)
	var parts: Array = []
	var face: Vector2 = Vector2(0.0, -12.0)
	match shape:
		"cross":
			parts = [Rect2(-2.0, -26.0, 5.0, 24.0), Rect2(-7.0, -21.0, 15.0, 5.0)]
			face = Vector2(0.0, -10.0)
		"obelisk":
			cv.draw_colored_polygon(PackedVector2Array([Vector2(-6, -2), Vector2(6, -2), Vector2(4, -24), Vector2(0, -30), Vector2(-4, -24)]), OUT)
			cv.draw_colored_polygon(PackedVector2Array([Vector2(-5, -2), Vector2(5, -2), Vector2(3, -24), Vector2(0, -29), Vector2(-3, -24)]), base)
			cv.draw_rect(Rect2(-4.0, -22.0, 1.0, 19.0), hi)
			cv.draw_rect(Rect2(3.0, -22.0, 1.0, 19.0), dark)
			face = Vector2(0.0, -12.0)
		"heart":
			for r in [Rect2(-7.0, -18.0, 7.0, 7.0), Rect2(0.0, -18.0, 7.0, 7.0)]:
				cv.draw_circle(r.get_center(), 4.2, OUT)
			cv.draw_colored_polygon(PackedVector2Array([Vector2(-8, -15), Vector2(8, -15), Vector2(0, -5)]), OUT)
			cv.draw_circle(Vector2(-3.5, -14.5), 3.4, base)
			cv.draw_circle(Vector2(3.5, -14.5), 3.4, base)
			cv.draw_colored_polygon(PackedVector2Array([Vector2(-7, -14), Vector2(7, -14), Vector2(0, -6)]), base)
			parts = [Rect2(-2.0, -6.0, 5.0, 4.0)]
			face = Vector2(0.0, -13.0)
		"fish":
			cv.draw_circle(Vector2(-1.0, -14.0), 6.5, OUT)
			cv.draw_colored_polygon(PackedVector2Array([Vector2(4, -14), Vector2(10, -20), Vector2(10, -8)]), OUT)
			cv.draw_circle(Vector2(-1.0, -14.0), 5.5, base)
			cv.draw_colored_polygon(PackedVector2Array([Vector2(4, -14), Vector2(9, -18), Vector2(9, -10)]), base)
			cv.draw_rect(Rect2(-5.0, -16.0, 1.0, 1.0), OUT)   # глаз рыбки
			parts = [Rect2(-3.0, -8.0, 5.0, 6.0)]
			face = Vector2(-1.0, -13.0)
		_:   # round и paw: плита с круглым верхом
			parts = [Rect2(-6.0, -18.0, 13.0, 16.0)]
			cv.draw_circle(Vector2(0.5, -18.0), 7.2, OUT)
			if shape == "paw":
				for tx in [-4.5, 0.5, 5.5]:
					cv.draw_circle(Vector2(tx, -25.0), 2.6, OUT)
	for r2 in parts:
		cv.draw_rect((r2 as Rect2).grow(1.0), OUT)
	if shape == "round" or shape == "paw":
		cv.draw_circle(Vector2(0.5, -18.0), 6.2, base)
		if shape == "paw":
			for tx2 in [-4.5, 0.5, 5.5]:
				cv.draw_circle(Vector2(tx2, -25.0), 1.7, base)
	for r3 in parts:
		cv.draw_rect(r3, base)
		var rr: Rect2 = r3
		cv.draw_rect(Rect2(rr.position.x, rr.position.y, 1.0, rr.size.y), hi)
		cv.draw_rect(Rect2(rr.end.x - 1.0, rr.position.y, 1.0, rr.size.y), dark)
	_engrave(face, String(Graves.pick(rec, Graves.ENGRAVE, 4)), dark)
	# Особое по месту.
	match kind():
		"snow", "peak":
			# Снежная шапка лежит на верху формы.
			var top: float = {"round": -25.0, "paw": -28.0, "cross": -27.0, "obelisk": -30.0,
					"heart": -19.0, "fish": -21.0}.get(shape, -25.0)
			var half: float = 2.0 if shape in ["cross", "obelisk"] else 5.0
			cv.draw_rect(Rect2(-half, top, half * 2.0 + 1.0, 2.0), _tone(3))
			cv.draw_rect(Rect2(-half + 1.0, top - 1.0, half * 2.0 - 1.0, 1.0), _tone(3))
		"deep", "lava", "ash":
			# Жаркие трещины (цвет свечения — ночью горят).
			var crack: Color = DB.pal("d_glow") if kind() == "deep" else Color("#FF7A30")
			cv.draw_rect(Rect2(-3.0, -9.0, 1.0, 3.0), crack)
			cv.draw_rect(Rect2(-2.0, -11.0, 1.0, 2.0), crack)
			cv.draw_rect(Rect2(2.0, -6.0, 1.0, 3.0), crack)
		"bones":
			# Косточка у подножия.
			cv.draw_rect(Rect2(8.0, -3.0, 8.0, 3.0), OUT)
			cv.draw_rect(Rect2(9.0, -2.0, 6.0, 1.0), _tone(3))
		"forest":
			# Мох у подножия и шишка рядом.
			cv.draw_rect(Rect2(-8.0, -3.0, 17.0, 2.0), _tone(3))
			cv.draw_rect(Rect2(-6.0, -4.0, 5.0, 1.0), _tone(3).lightened(0.25))
			cv.draw_rect(Rect2(10.0, -5.0, 3.0, 4.0), OUT)
			cv.draw_rect(Rect2(11.0, -4.0, 1.0, 2.0), Color("#9A6A3E"))
		"camp":
			cv.draw_rect(Rect2(-5.0, -8.0, 11.0, 1.0), DB.pal("hazard"))
		"city":
			# Кирпичный постамент — как клумбы у городских домов.
			cv.draw_rect(Rect2(-9.0, -6.0, 19.0, 5.0), OUT)
			cv.draw_rect(Rect2(-8.0, -5.0, 17.0, 3.0), Color("#B5654A"))
			cv.draw_rect(Rect2(-8.0, -5.0, 17.0, 1.0), Color("#D08A6A"))
			for bx in [-3.0, 3.0]:
				cv.draw_rect(Rect2(bx, -4.0, 1.0, 2.0), Color("#8E4A36"))
	# Бантик цвета котика.
	var acc: Color = _accent()
	cv.draw_rect(Rect2(-8.0, -20.0, 5.0, 4.0), OUT)
	cv.draw_rect(Rect2(-7.0, -19.0, 1.0, 2.0), acc)
	cv.draw_rect(Rect2(-5.0, -19.0, 1.0, 2.0), acc)
	cv.draw_rect(Rect2(-6.0, -19.0, 1.0, 1.0), acc.darkened(0.3))


## Гравировка на лицевой стороне: лапка, рыбка, сердечко, «9», звезда, луна.
func _engrave(at: Vector2, what: String, c: Color) -> void:
	var p: Vector2 = at.round()
	match what:
		"paw":
			cv.draw_rect(Rect2(p + Vector2(-1, 0), Vector2(3, 2)), c)
			for o in [Vector2(-2, -2), Vector2(0, -3), Vector2(2, -2)]:
				cv.draw_rect(Rect2(p + o, Vector2(1, 1)), c)
		"fish":
			cv.draw_rect(Rect2(p + Vector2(-2, -1), Vector2(3, 2)), c)
			cv.draw_rect(Rect2(p + Vector2(1, -2), Vector2(1, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(1, 1), Vector2(1, 1)), c)
		"heart":
			cv.draw_rect(Rect2(p + Vector2(-2, -2), Vector2(2, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(1, -2), Vector2(2, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(-2, -1), Vector2(5, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(-1, 0), Vector2(3, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(0, 1), Vector2(1, 1)), c)
		"nine":
			cv.draw_rect(Rect2(p + Vector2(-1, -3), Vector2(3, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(-1, -2), Vector2(1, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(1, -2), Vector2(1, 4)), c)
			cv.draw_rect(Rect2(p + Vector2(-1, -1), Vector2(3, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(-1, 2), Vector2(2, 1)), c)
		"star":
			cv.draw_rect(Rect2(p + Vector2(0, -2), Vector2(1, 5)), c)
			cv.draw_rect(Rect2(p + Vector2(-2, 0), Vector2(5, 1)), c)
		_:
			cv.draw_rect(Rect2(p + Vector2(-1, -2), Vector2(2, 1)), c)
			cv.draw_rect(Rect2(p + Vector2(-2, -1), Vector2(1, 3)), c)
			cv.draw_rect(Rect2(p + Vector2(-1, 2), Vector2(2, 1)), c)


## Грибной лес: грибок-надгробие — шляпка в пятнышках, ножка с табличкой.
func _mushroom() -> void:
	var caps: Array = ["#E0483E", "#A880E0", "#F2A03A"]
	var cap: Color = Color(String(Graves.pick(rec, caps, 6)))
	cv.draw_rect(Rect2(-4.0, -14.0, 9.0, 13.0), OUT)
	cv.draw_rect(Rect2(-3.0, -14.0, 7.0, 12.0), _tone(0))
	cv.draw_rect(Rect2(-3.0, -14.0, 1.0, 12.0), _tone(2))
	cv.draw_colored_polygon(PackedVector2Array([Vector2(-11, -13), Vector2(11, -13), Vector2(7, -22), Vector2(0, -25), Vector2(-7, -22)]), OUT)
	cv.draw_colored_polygon(PackedVector2Array([Vector2(-10, -14), Vector2(10, -14), Vector2(6, -21), Vector2(0, -24), Vector2(-6, -21)]), cap)
	for s in [Vector2(-5, -18), Vector2(1, -21), Vector2(5, -17)]:
		cv.draw_rect(Rect2(s, Vector2(2, 2)), Color.WHITE)
	_engrave(Vector2(0.5, -8.0), String(Graves.pick(rec, Graves.ENGRAVE, 4)), _tone(1))


## Пещера: горка из камней, сверху — светящийся кристалл.
func _cairn() -> void:
	var stones: Array = [[Vector2(-5, -4), 4.5], [Vector2(4, -4), 4.0], [Vector2(-1, -10), 4.2], [Vector2(1, -16), 3.2]]
	for s in stones:
		cv.draw_circle(s[0], float(s[1]) + 1.0, OUT)
	for s2 in stones:
		cv.draw_circle(s2[0], float(s2[1]), _tone(0))
		cv.draw_rect(Rect2(Vector2(s2[0]) + Vector2(-2, -2), Vector2(2, 1)), _tone(2))
	var cry: Color = _tone(3)
	cv.draw_rect(Rect2(0.0, -26.0, 3.0, 8.0), OUT)
	cv.draw_rect(Rect2(1.0, -25.0, 1.0, 6.0), cry)
	cv.draw_rect(Rect2(-2.0, -23.0, 2.0, 5.0), OUT)
	cv.draw_rect(Rect2(-1.0, -22.0, 1.0, 3.0), cry)
	cv.draw_rect(Rect2(1.0, -25.0, 1.0, 1.0), Color.WHITE)


## Дно озера: большая ракушка-спиралька и водоросли.
func _shell() -> void:
	cv.draw_circle(Vector2(0.0, -9.0), 8.0, OUT)
	cv.draw_circle(Vector2(0.0, -9.0), 7.0, _tone(0))
	for k in 4:
		var y: float = -15.0 + float(k) * 3.0
		cv.draw_rect(Rect2(-6.0 + float(k), y, 12.0 - float(k) * 2.0, 1.0), _tone(1))
	cv.draw_rect(Rect2(-5.0, -13.0, 2.0, 1.0), _tone(2))
	for gx in [-10, 9]:
		for k2 in 6:
			cv.draw_rect(Rect2(float(gx) + float(k2 % 2), -2.0 - float(k2) * 2.0, 1.0, 2.0), _tone(3))
	_engrave(Vector2(0.0, -8.0), "fish", _tone(1))


## Украшение рядом (справа на холмике).
func _decor(what: String) -> void:
	var at: Vector2 = Vector2(8.0, -2.0)
	match what:
		"candle":
			cv.draw_rect(Rect2(at + Vector2(-1, -6), Vector2(4, 6)), OUT)
			cv.draw_rect(Rect2(at + Vector2(0, -5), Vector2(2, 5)), Color("#FFF2D8"))
		"fishbone":
			cv.draw_rect(Rect2(at + Vector2(-2, -2), Vector2(7, 1)), Color("#EDE6D8"))
			for k in 3:
				cv.draw_rect(Rect2(at + Vector2(-1 + k * 2, -4), Vector2(1, 5)), Color("#EDE6D8"))
			cv.draw_rect(Rect2(at + Vector2(5, -3), Vector2(2, 3)), Color("#EDE6D8"))
		"yarn":
			cv.draw_circle(at + Vector2(1, -3), 3.2, OUT)
			cv.draw_circle(at + Vector2(1, -3), 2.4, _accent())
			cv.draw_rect(Rect2(at + Vector2(-1, -3), Vector2(4, 1)), _accent().darkened(0.3))
		"mouse":
			cv.draw_rect(Rect2(at + Vector2(-2, -3), Vector2(5, 3)), OUT)
			cv.draw_rect(Rect2(at + Vector2(-1, -2), Vector2(3, 2)), Color("#A8A0B0"))
			cv.draw_rect(Rect2(at + Vector2(-2, -4), Vector2(1, 1)), Color("#F2B8C8"))
			cv.draw_rect(Rect2(at + Vector2(3, -1), Vector2(2, 1)), Color("#F2B8C8"))
		"milk":
			cv.draw_rect(Rect2(at + Vector2(-2, -3), Vector2(6, 3)), OUT)
			cv.draw_rect(Rect2(at + Vector2(-1, -3), Vector2(4, 2)), Color("#7AA8E8"))
			cv.draw_rect(Rect2(at + Vector2(-1, -3), Vector2(4, 1)), Color.WHITE)
		"bell":
			cv.draw_circle(at + Vector2(1, -3), 2.6, OUT)
			cv.draw_circle(at + Vector2(1, -3), 1.8, Color("#F2C84A"))
			cv.draw_rect(Rect2(at + Vector2(1, -1), Vector2(1, 1)), OUT)


# ------------------------------------------------------------------ ЖИВОЕ

func _live() -> void:
	var dec: String = String(Graves.pick(rec, Graves.DECOR, 5))
	if dec == "candle" and kind() != "water":
		var f: float = sin(_t * 9.0 + float(int(rec.get("seed", 0)) % 7)) * 0.5 + 0.5
		cv.draw_rect(Rect2(Vector2(8, -11), Vector2(2, 3)), Color(1.0, 0.75 + 0.2 * f, 0.3))
		cv.draw_rect(Rect2(Vector2(8, -12.0 - roundf(f)), Vector2(1, 1)), Color.WHITE)
	match kind():
		"water":
			for k in 3:
				var ph: float = fmod(_t * 0.6 + float(k) * 0.33, 1.0)
				cv.draw_rect(Rect2(Vector2(-3.0 + float(k) * 3.0, -18.0 - ph * 30.0).round(), Vector2(2, 2)),
						Color(0.85, 0.95, 1.0, 1.0 - ph))
		"lava":
			var fl: float = sin(_t * 7.0) * 0.5 + 0.5
			cv.draw_rect(Rect2(Vector2(-1.0, -32.0 - roundf(fl * 2.0)), Vector2(3, 4)), Color(1.0, 0.55 + 0.3 * fl, 0.2))
			cv.draw_rect(Rect2(Vector2(0.0, -31.0 - roundf(fl * 2.0)), Vector2(1, 2)), Color("#FFE8A0"))
		"ash":
			# Искры поднимаются от тлеющего камня и гаснут.
			for k4 in 3:
				var up: float = fmod(_t * 0.45 + float(k4) * 0.37, 1.0)
				cv.draw_rect(Rect2(Vector2(-5.0 + float(k4) * 4.0, -24.0 - up * 12.0).round(), Vector2(1, 1)),
						Color(1.0, 0.55 + 0.3 * up, 0.2, 1.0 - up))
		"camp":
			if fmod(_t, 1.4) < 0.7:
				cv.draw_rect(Rect2(Vector2(4, -16), Vector2(1, 1)), Color.WHITE)
		"cave":
			if fmod(_t + float(int(rec.get("seed", 0)) % 5), 2.0) < 0.15:
				cv.draw_rect(Rect2(Vector2(3, -27), Vector2(1, 1)), Color.WHITE)
	# Цветы, что принесли игроки, — рядком у подножия.
	var n: int = mini(int(rec.get("flowers", 0)), Graves.MAX_FLOWERS)
	for k3 in n:
		var fx: float = -9.0 + float(k3) * 3.0
		PixelFlora.draw_flower(self, Vector2(fx, -3.0))
	# Только что упала на дно ямы — пыль расходится от подножия.
	if _dust > 0.0:
		var gone: float = 1.0 - _dust / DUST
		for k5 in 6:
			var way: float = (1.0 if k5 % 2 == 0 else -1.0) * (8.0 + float(k5) * 1.5 + gone * 9.0)
			cv.draw_rect(Rect2(Vector2(way, -2.0 - gone * float(2 + k5 % 3 * 2)).round(), Vector2(2, 2)),
					Color(0.80, 0.72, 0.62, 1.0 - gone))
