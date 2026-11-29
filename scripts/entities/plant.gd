class_name Plant
extends Node2D
## Плодовые растения Мурры (docs/cats.md, рисунок ребёнка — розовая сакура):
##   * sakura — сакура: розовая крона с цветками, корни, с кроны всё время падают
##     лепестки; потрясёшь (E) — посыплются вишни;
##   * apple — яблоня: зелёная крона с красными яблоками; потрясёшь — яблоки;
##   * bush — цветочный куст, как у домика на рисунке; E — сорвать цветы.
## Под каждым — тень. Мимо проходишь: растение — фон, не стена. Сколько плодов
## сейчас висит — Game.flora[index] (считает хост, по сети — Msg.FLORA);
## сорванное отрастает за Balance-время (Game._tick_flora).

## Вид растения: размер, что даёт, сколько висит на полном растении, за сколько секунд отрастает плод.
## Экономика семечек (хотелка ребёнка): срубил (ЛКМ, chop с) — logs брёвен и seed:
## одно семечко всегда, второе — с шансом seed2; посадил (ПКМ) — росток растёт grow с,
## потом даёт плоды как обычно. Одно дерево → в среднем ~1,4 нового: лес не кончается
## и понемногу разрастается, если сажать.
const KINDS: Dictionary = {
	"sakura": {"name": "Сакура", "item": IDs.I.CHERRY, "max": 5, "regrow": 50.0, "w": 5, "h": 6,
		"seed": IDs.I.SEED_SAKURA, "seed2": 0.4, "logs": 3, "chop": 1.6, "grow": 240.0, "soil": "grass"},
	"apple": {"name": "Яблоня", "item": IDs.I.APPLE, "max": 4, "regrow": 60.0, "w": 4, "h": 5,
		"seed": IDs.I.SEED_APPLE, "seed2": 0.4, "logs": 3, "chop": 1.4, "grow": 200.0, "soil": "grass"},
	"bush": {"name": "Цветочный куст", "item": IDs.I.FLOWER, "max": 3, "regrow": 40.0, "w": 2, "h": 2,
		"seed": IDs.I.SEED_BUSH, "seed2": 0.5, "logs": 0, "chop": 0.5, "grow": 90.0, "soil": "grass"},
	"palm": {"name": "Пальма", "item": IDs.I.COCONUT, "max": 3, "regrow": 70.0, "w": 5, "h": 7,
		"seed": IDs.I.SEED_PALM, "seed2": 0.3, "logs": 2, "chop": 1.4, "grow": 260.0, "soil": "sand"},
}
## Семечко → вид растения.
const SEED_KIND: Dictionary = {
	IDs.I.SEED_SAKURA: "sakura", IDs.I.SEED_APPLE: "apple", IDs.I.SEED_PALM: "palm", IDs.I.SEED_BUSH: "bush",
}
## Ближе — E по растению.
const REACH: float = 34.0
## Дальше от своего героя — лепестки не считаем и не перерисовываем.
const VIEW_DIST: float = 900.0

const OUT: Color = Color("#2A1E24")
const TRUNK: Color = Color("#7B4D33")
const TRUNK_D: Color = Color("#5E3A26")
const SAKURA: Color = Color("#FFAACC")
const SAKURA_D: Color = Color("#F08CB4")
const PETAL: Color = Color("#FF8FBE")
const BLOSSOM: Color = Color("#FFF0B0")
const APPLE_LEAF: Color = Color("#8CC86A")
const APPLE_LEAF_D: Color = Color("#6EA858")
const APPLE: Color = Color("#E03A3A")
const BUSH: Color = Color("#A8D86A")
const BUSH_D: Color = Color("#86B856")
const SHADOW: Color = Color(0, 0, 0, 0.22)

var kind: String = "apple"
var index: int = 0
## Растёт (срубили — false: узел остаётся, чтобы номера растений не съезжали по сети).
var alive: bool = true
## Когда посажено (Game.game_time); −1 — выросло само при создании мира.
var born: float = -1.0
## Сколько плодов висит (зеркало Game.flora для рисунка).
var fruit: int = 0
var _t: float = 0.0
var _shake: float = 0.0
var _petals: Array = []    # [x, y, скорость, фаза]
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _seen: bool = false
## Чем рисуем сейчас (PixelCanvas): пиксель-арт, как тайлы мира.
var cv = null
## Запечённые ствол и крона по виду растения — одни на все растения вида.
static var _baked: Dictionary = {}


static func create(p_kind: String, i: int, base: Vector2) -> Plant:
	var p: Plant = Plant.new()
	p.kind = p_kind
	p.index = i
	p.position = base
	p._rng.seed = 104729 * (i + 1)
	return p


func _ready() -> void:
	add_to_group("plant")
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


static func info(k: String) -> Dictionary:
	return KINDS.get(k, KINDS["apple"])


func plant_name() -> String:
	return String(info(kind)["name"])


## Доля роста 0..1 (1 — взрослое: плоды, тряска).
func growth() -> float:
	if born < 0.0:
		return 1.0
	return clampf((Game.game_time - born) / maxf(1.0, float(info(kind)["grow"])), 0.0, 1.0)


func grown() -> bool:
	return alive and growth() >= 1.0


## Где растение занимает место (для ЛКМ «срубить»): ствол и крона.
func hit_rect() -> Rect2:
	var w: float = float(info(kind)["w"]) * 12.0
	var h: float = float(info(kind)["h"]) * 16.0
	if not grown():
		w = 14.0
		h = 10.0 + 22.0 * growth()
	return Rect2(global_position.x - w * 0.5, global_position.y - h, w, h)


## Точка, у которой E достаёт до растения (у ствола).
func reach_point() -> Vector2:
	return global_position + Vector2(0.0, -10.0)


## Потрясти (рисунок): крона качается, у сакуры — вихрь лепестков.
func shake() -> void:
	_shake = 0.6
	if kind == "sakura":
		for k in 18:
			_spawn_petal(true)


func _process(delta: float) -> void:
	var hero = UI.player
	_seen = hero != null and is_instance_valid(hero) and hero.global_position.distance_to(global_position) < VIEW_DIST
	if not _seen:
		return
	_t += delta
	_shake = maxf(0.0, _shake - delta)
	var f: int = Game.flora_at(index)
	if f < fruit:
		shake()   # сорвали — у всех в сети крона качается
	fruit = f
	if kind == "sakura":
		if _rng.randf() < delta * 3.0 and _petals.size() < 24:
			_spawn_petal(false)
		var keep: Array = []
		for p in _petals:
			p[1] += p[2] * delta
			p[0] += sin(_t * 2.0 + p[3]) * 10.0 * delta
			if p[1] < 0.0:
				keep.append(p)
		_petals = keep
	queue_redraw()


func _spawn_petal(burst: bool) -> void:
	var w: float = float(info(kind)["w"]) * 16.0
	var top: float = -float(info(kind)["h"]) * 16.0
	_petals.append([_rng.randf_range(-w * 0.5, w * 0.5), _rng.randf_range(top * 0.7, top * 0.35),
			_rng.randf_range(12.0, 22.0) * (1.6 if burst else 1.0), _rng.randf() * TAU])


func _draw() -> void:
	if not _seen or not alive or not PixelCanvas.can_draw():
		return
	if not grown():
		cv = PixelCanvas.live(self)
		_sapling(growth())
		return
	var b: Dictionary = _baked_for(kind)
	var sway: float = roundf(sin(_t * 30.0) * _shake * 3.0)
	draw_texture(b["body"], b["body_at"])
	draw_texture(b["crown"], b["crown_at"] + Vector2(sway, 0.0))
	cv = PixelCanvas.live(self)
	var c: Vector2 = Vector2(sway, _crown_y())
	match kind:
		"sakura":
			_sakura_fruit(c)
			for p in _petals:
				cv.draw_rect(Rect2(Vector2(p[0], p[1]).round(), Vector2(2.0, 2.0)), PETAL)
		"bush":
			_bush_flowers(Vector2(roundf(sway * 0.5), _crown_y()))
		"palm":
			_palm_fruit(c)
		_:
			_apple_fruit(c)


## Росток: стебелёк растёт вверх, листики прибавляются; у пальмы — веер, у сакуры —
## розовые почки.
func _sapling(g: float) -> void:
	var h: float = roundf(6.0 + 22.0 * g)
	var stem: Color = PALM_TRUNK if kind == "palm" else TRUNK
	cv.draw_rect(Rect2(-6.0, -1.0, 12.0, 2.0), SHADOW)
	cv.draw_rect(Rect2(-1.0, -h, 3.0, h), PixelCanvas.edge(stem))
	cv.draw_rect(Rect2(0.0, -h, 1.0, h), stem)
	var leaf: Color = {"sakura": SAKURA, "apple": APPLE_LEAF, "palm": PALM_LEAF, "bush": BUSH}.get(kind, BUSH)
	var pairs: int = 1 + int(g * 3.0)
	for k in pairs:
		var y: float = -h + 2.0 + float(k) * 6.0
		cv.draw_rect(Rect2(-5.0, y, 4.0, 3.0), PixelCanvas.edge(leaf))
		cv.draw_rect(Rect2(-4.0, y + 1.0, 3.0, 1.0), leaf)
		cv.draw_rect(Rect2(2.0, y - 1.0, 4.0, 3.0), PixelCanvas.edge(leaf))
		cv.draw_rect(Rect2(2.0, y, 3.0, 1.0), leaf)
	cv.draw_rect(Rect2(-2.0, -h - 3.0, 5.0, 3.0), leaf)


## Высота центра кроны.
func _crown_y() -> float:
	return _crown_y_of(kind)


## Ствол с тенью и крона — пиксельными картинками, одна пара на вид растения.
func _baked_for(k: String) -> Dictionary:
	if _baked.has(k):
		return _baked[k]
	var w: float = float(info(k)["w"]) * 16.0 + 24.0
	var h: float = float(info(k)["h"]) * 16.0 + 24.0
	cv = PixelCanvas.baked(Rect2(-w * 0.5, -h, w, h + 6.0))
	match k:
		"sakura":
			_sakura_body()
		"bush":
			_shadow(30.0)
		"palm":
			_palm_body()
		_:
			_apple_body()
	var body: ImageTexture = cv.texture()
	var body_at: Vector2 = cv.top_left()
	cv = PixelCanvas.baked(Rect2(-w * 0.5, -h, w, h + 6.0))
	var c: Vector2 = Vector2(0.0, _crown_y_of(k))
	match k:
		"sakura":
			_sakura_crown(c)
		"bush":
			_bush_crown(c)
		"palm":
			_palm_crown(c)
		_:
			_apple_crown(c)
	_baked[k] = {"body": body, "body_at": body_at, "crown": cv.texture(), "crown_at": cv.top_left()}
	return _baked[k]


static func _crown_y_of(k: String) -> float:
	match k:
		"sakura":
			return -70.0
		"bush":
			return -10.0
		"palm":
			return -92.0
	return -56.0


func _shadow(w: float) -> void:
	cv.draw_rect(Rect2(-w * 0.5, -1.0, w, 2.0), SHADOW)
	cv.draw_rect(Rect2(-w * 0.35, 1.0, w * 0.7, 1.0), SHADOW)


## Сакура по рисунку: ствол с корнями врастопырку, большая розовая крона,
## пятилепестковые цветки, лепестки падают.
func _sakura_body() -> void:
	_shadow(70.0)
	var edge: Color = PixelCanvas.edge(TRUNK)
	for r in [[-18.0, 2.0], [-10.0, 0.0], [12.0, 1.0], [20.0, 2.0]]:
		cv.draw_line(Vector2(0.0, -10.0), Vector2(r[0], r[1]), edge, 4.0)
	for r in [[-18.0, 2.0], [-10.0, 0.0], [12.0, 1.0], [20.0, 2.0]]:
		cv.draw_line(Vector2(0.0, -10.0), Vector2(r[0], r[1]), TRUNK, 2.0)
	cv.draw_rect(Rect2(-6.0, -52.0, 12.0, 46.0), edge)
	_textured_rect(Rect2(-5.0, -52.0, 10.0, 45.0), TRUNK, "stalk")
	cv.draw_rect(Rect2(1.0, -30.0, 3.0, 5.0), TRUNK_D)   # дупло-пятно, как на рисунке
	cv.draw_line(Vector2(-3.0, -48.0), Vector2(-16.0, -56.0), edge, 5.0)
	cv.draw_line(Vector2(-3.0, -48.0), Vector2(-16.0, -56.0), TRUNK, 3.0)


func _sakura_crown(c: Vector2) -> void:
	var blobs: Array = [[0.0, -6.0, 26.0], [-20.0, 2.0, 18.0], [20.0, 2.0, 18.0], [-10.0, -20.0, 18.0], [12.0, -18.0, 18.0]]
	_crown(c, blobs, SAKURA, SAKURA_D)
	for k in 7:
		var p: Vector2 = c + Vector2(-26.0 + float(k) * 9.0, -16.0 + fmod(float(k) * 13.0, 26.0))
		_blossom(p)


## Вишни висят, пока не сорвали.
func _sakura_fruit(c: Vector2) -> void:
	for k in fruit:
		var fp: Vector2 = c + Vector2(-22.0 + float(k) * 11.0, 16.0 + float(k % 2) * 3.0)
		cv.draw_rect(Rect2(fp + Vector2(0.0, -5.0), Vector2(1.0, 3.0)), Color("#5C7A3A"))
		cv.draw_circle(fp, 3.5, PixelCanvas.edge(Color("#D81E50")))
		cv.draw_circle(fp, 2.5, Color("#D81E50"))
		cv.draw_rect(Rect2(fp + Vector2(-1.0, -1.0), Vector2(1.0, 1.0)), Color("#FF9AB8"))


## Крона из кругляшей: обводка на тон темнее, заливка фактурой шапки-кроны мира,
## тень снизу слева.
func _crown(c: Vector2, blobs: Array, col: Color, shade: Color) -> void:
	for b in blobs:
		cv.draw_circle(c + Vector2(b[0], b[1]), b[2] + 1.0, PixelCanvas.edge(col))
	cv.use_pattern(PixelCanvas.material("leaf", col))
	for b in blobs:
		cv.draw_circle(c + Vector2(b[0], b[1]), b[2], col)
	cv.use_pattern(PixelCanvas.material("leaf", shade))
	for b in blobs:
		cv.draw_circle(c + Vector2(b[0] - 4.0, b[1] + 5.0), b[2] * 0.45, shade)
	cv.use_pattern(null)


func _textured_rect(r: Rect2, col: Color, mat: String) -> void:
	cv.use_pattern(PixelCanvas.material(mat, col))
	cv.draw_rect(r, col)
	cv.use_pattern(null)


func _blossom(p: Vector2) -> void:
	for o in [Vector2(0, -2), Vector2(-2, 0), Vector2(2, 0), Vector2(-1, 2), Vector2(1, 2)]:
		cv.draw_rect(Rect2(p + o - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color("#FFD0E4"))
	cv.draw_rect(Rect2(p - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), BLOSSOM)


## Яблоня: ствол, зелёная крона, красные яблоки (сколько висит).
func _apple_body() -> void:
	_shadow(54.0)
	cv.draw_rect(Rect2(-5.0, -40.0, 10.0, 40.0), PixelCanvas.edge(TRUNK))
	_textured_rect(Rect2(-4.0, -40.0, 8.0, 39.0), TRUNK, "stalk")


func _apple_crown(c: Vector2) -> void:
	var blobs: Array = [[0.0, -4.0, 20.0], [-15.0, 4.0, 14.0], [15.0, 4.0, 14.0], [0.0, -18.0, 14.0]]
	_crown(c, blobs, APPLE_LEAF, APPLE_LEAF_D)


func _apple_fruit(c: Vector2) -> void:
	for k in fruit:
		var ap: Vector2 = c + Vector2(-16.0 + float(k) * 11.0, 2.0 + float((k * 7) % 3) * 4.0)
		cv.draw_circle(ap, 4.5, PixelCanvas.edge(APPLE))
		cv.draw_circle(ap, 3.5, APPLE)
		cv.draw_rect(Rect2(ap + Vector2(-2.0, -2.0), Vector2(1.0, 1.0)), Color.WHITE)


## Пальма у воды: ствол кольцами с наклоном, перья листьев веером, кокосы под кроной.
const PALM_TRUNK: Color = Color("#C8A06A")
const PALM_LEAF: Color = Color("#7CC08A")
const PALM_LEAF_D: Color = Color("#5E9E70")
const COCONUT_C: Color = Color("#8E623E")


## Точка ствола на высоте t (0 — земля, 1 — макушка): ствол чуть изогнут вправо.
static func _palm_at(t: float) -> Vector2:
	return Vector2(10.0 * t * t, -88.0 * t)


func _palm_body() -> void:
	_shadow(40.0)
	var edge: Color = PixelCanvas.edge(PALM_TRUNK)
	var n: int = 12
	for i in n:
		var p: Vector2 = _palm_at(float(i) / float(n))
		var w: float = 9.0 - float(i) * 0.25
		cv.draw_rect(Rect2(p.x - w * 0.5 - 1.0, p.y - 8.0, w + 2.0, 9.0), edge)
	cv.use_pattern(PixelCanvas.material("stalk", PALM_TRUNK))
	for i in n:
		var p2: Vector2 = _palm_at(float(i) / float(n))
		var w2: float = 9.0 - float(i) * 0.25
		cv.draw_rect(Rect2(p2.x - w2 * 0.5, p2.y - 7.0, w2, 7.0), PALM_TRUNK)
	cv.use_pattern(null)
	# Кольца ствола.
	for i in n:
		var p3: Vector2 = _palm_at(float(i) / float(n))
		var w3: float = 9.0 - float(i) * 0.25
		cv.draw_rect(Rect2(p3.x - w3 * 0.5, p3.y - 1.0, w3, 1.0), PALM_TRUNK.darkened(0.2))


func _palm_crown(c: Vector2) -> void:
	var top: Vector2 = c + Vector2(_palm_at(1.0).x, 0.0)
	var fronds: Array = [[-1.0, 0.15], [-1.0, -0.35], [-0.5, -0.9], [0.5, -0.9], [1.0, -0.35], [1.0, 0.15]]
	var polys: Array = []
	for f in fronds:
		var dir: Vector2 = Vector2(float(f[0]), float(f[1])).normalized()
		var tip: Vector2 = top + dir * 30.0 + Vector2(0.0, 10.0 if absf(dir.x) > 0.6 else 0.0)
		var side: Vector2 = Vector2(-dir.y, dir.x) * 5.0
		polys.append(PackedVector2Array([top, top + dir * 12.0 + side, tip, top + dir * 12.0 - side]))
	for pp in polys:
		var closed: PackedVector2Array = (pp as PackedVector2Array).duplicate()
		closed.append(pp[0])
		cv.draw_polyline(closed, PixelCanvas.edge(PALM_LEAF), 2.0)
	cv.use_pattern(PixelCanvas.material("leaf", PALM_LEAF))
	for pp in polys:
		cv.draw_colored_polygon(pp, PALM_LEAF)
	cv.use_pattern(null)
	for pp in polys:
		cv.draw_line(pp[0], pp[2], PALM_LEAF_D, 1.0)


func _palm_fruit(c: Vector2) -> void:
	var top: Vector2 = c + Vector2(_palm_at(1.0).x, 6.0)
	for k in fruit:
		var fp: Vector2 = top + Vector2(-5.0 + float(k) * 5.0, float(k % 2) * 2.0)
		cv.draw_circle(fp, 3.5, PixelCanvas.edge(COCONUT_C))
		cv.draw_circle(fp, 2.5, COCONUT_C)


## Куст с цветами, как у домика на рисунке ребёнка.
func _bush_crown(c: Vector2) -> void:
	_shadow(30.0)
	var blobs: Array = [[-7.0, 2.0, 9.0], [7.0, 2.0, 9.0], [0.0, -5.0, 9.0]]
	_crown(c, blobs, BUSH, BUSH_D)


func _bush_flowers(c: Vector2) -> void:
	var spots: Array = [Vector2(-9.0, 0.0), Vector2(5.0, -7.0), Vector2(8.0, 4.0), Vector2(-2.0, 5.0), Vector2(0.0, -3.0)]
	var cols: Array = [Color("#ED1C24"), Color("#FF8AC0"), Color("#FFD84A")]
	for k in mini(fruit * 2, spots.size()):
		cv.draw_rect(Rect2((c + spots[k] - Vector2(1.5, 1.5)).round(), Vector2(3.0, 3.0)), cols[k % cols.size()])
