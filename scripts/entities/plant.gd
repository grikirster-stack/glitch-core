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
const KINDS: Dictionary = {
	"sakura": {"name": "Сакура", "item": IDs.I.CHERRY, "max": 5, "regrow": 50.0, "w": 5, "h": 6},
	"apple": {"name": "Яблоня", "item": IDs.I.APPLE, "max": 4, "regrow": 60.0, "w": 4, "h": 5},
	"bush": {"name": "Цветочный куст", "item": IDs.I.FLOWER, "max": 3, "regrow": 40.0, "w": 2, "h": 2},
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
const APPLE_LEAF: Color = Color("#7ACB3A")
const APPLE_LEAF_D: Color = Color("#5CA83A")
const APPLE: Color = Color("#E03A3A")
const BUSH: Color = Color("#B5E61D")
const BUSH_D: Color = Color("#8CC24A")
const SHADOW: Color = Color(0, 0, 0, 0.22)

var kind: String = "apple"
var index: int = 0
## Сколько плодов висит (зеркало Game.flora для рисунка).
var fruit: int = 0
var _t: float = 0.0
var _shake: float = 0.0
var _petals: Array = []    # [x, y, скорость, фаза]
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _seen: bool = false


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


static func info(k: String) -> Dictionary:
	return KINDS.get(k, KINDS["apple"])


func plant_name() -> String:
	return String(info(kind)["name"])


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
	if not _seen:
		return
	var sway: float = sin(_t * 30.0) * _shake * 3.0
	match kind:
		"sakura":
			_draw_sakura(sway)
		"bush":
			_draw_bush(sway)
		_:
			_draw_apple(sway)


func _shadow(w: float) -> void:
	draw_rect(Rect2(-w * 0.5, -1.0, w, 2.0), SHADOW)
	draw_rect(Rect2(-w * 0.35, 1.0, w * 0.7, 1.0), SHADOW)


## Сакура по рисунку: ствол с корнями врастопырку, большая розовая крона,
## пятилепестковые цветки, лепестки падают.
func _draw_sakura(sway: float) -> void:
	_shadow(70.0)
	# Корни и ствол.
	for r in [[-18.0, 2.0], [-10.0, 0.0], [12.0, 1.0], [20.0, 2.0]]:
		draw_line(Vector2(0.0, -10.0), Vector2(r[0], r[1]), OUT, 4.0)
		draw_line(Vector2(0.0, -10.0), Vector2(r[0], r[1]), TRUNK, 2.0)
	draw_rect(Rect2(-6.0, -52.0, 12.0, 46.0), OUT)
	draw_rect(Rect2(-5.0, -52.0, 10.0, 45.0), TRUNK)
	draw_rect(Rect2(-2.0, -46.0, 2.0, 36.0), TRUNK_D)
	draw_rect(Rect2(1.0, -30.0, 3.0, 5.0), Color("#C88A78"))   # дупло-пятно, как на рисунке
	draw_line(Vector2(-3.0, -48.0), Vector2(-16.0, -56.0), TRUNK, 3.0)
	# Крона: несколько кругов с обводкой.
	var c: Vector2 = Vector2(sway, -70.0)
	var blobs: Array = [[0.0, -6.0, 26.0], [-20.0, 2.0, 18.0], [20.0, 2.0, 18.0], [-10.0, -20.0, 18.0], [12.0, -18.0, 18.0]]
	for b in blobs:
		draw_circle(c + Vector2(b[0], b[1]), b[2] + 1.5, OUT)
	for b in blobs:
		draw_circle(c + Vector2(b[0], b[1]), b[2], SAKURA)
	for b in blobs:
		draw_circle(c + Vector2(b[0] - 4.0, b[1] + 5.0), b[2] * 0.45, SAKURA_D)
	for k in 7:
		var p: Vector2 = c + Vector2(-26.0 + float(k) * 9.0, -16.0 + fmod(float(k) * 13.0, 26.0))
		_blossom(p)
	# Вишни висят, пока не сорвали.
	for k in fruit:
		var fp: Vector2 = c + Vector2(-22.0 + float(k) * 11.0, 16.0 + float(k % 2) * 3.0)
		draw_line(fp + Vector2(0.0, -4.0), fp, Color("#5C7A3A"), 1.0)
		draw_circle(fp, 2.5, Color("#D81E50"))
	for p in _petals:
		draw_rect(Rect2(p[0], p[1], 2.0, 2.0), PETAL)


func _blossom(p: Vector2) -> void:
	for o in [Vector2(0, -2), Vector2(-2, 0), Vector2(2, 0), Vector2(-1, 2), Vector2(1, 2)]:
		draw_rect(Rect2(p + o - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color("#FFD0E4"))
	draw_rect(Rect2(p - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), BLOSSOM)


## Яблоня: ствол, зелёная крона, красные яблоки (сколько висит).
func _draw_apple(sway: float) -> void:
	_shadow(54.0)
	draw_rect(Rect2(-5.0, -40.0, 10.0, 40.0), OUT)
	draw_rect(Rect2(-4.0, -40.0, 8.0, 39.0), TRUNK)
	draw_rect(Rect2(-1.0, -34.0, 2.0, 30.0), TRUNK_D)
	var c: Vector2 = Vector2(sway, -56.0)
	var blobs: Array = [[0.0, -4.0, 20.0], [-15.0, 4.0, 14.0], [15.0, 4.0, 14.0], [0.0, -18.0, 14.0]]
	for b in blobs:
		draw_circle(c + Vector2(b[0], b[1]), b[2] + 1.5, OUT)
	for b in blobs:
		draw_circle(c + Vector2(b[0], b[1]), b[2], APPLE_LEAF)
	for b in blobs:
		draw_circle(c + Vector2(b[0] - 3.0, b[1] + 4.0), b[2] * 0.45, APPLE_LEAF_D)
	for k in fruit:
		var ap: Vector2 = c + Vector2(-16.0 + float(k) * 11.0, 2.0 + float((k * 7) % 3) * 4.0)
		draw_circle(ap, 4.0, OUT)
		draw_circle(ap, 3.0, APPLE)
		draw_rect(Rect2(ap + Vector2(-2.0, -2.0), Vector2(1.0, 1.0)), Color.WHITE)


## Куст с цветами, как у домика на рисунке ребёнка.
func _draw_bush(sway: float) -> void:
	_shadow(30.0)
	var c: Vector2 = Vector2(sway * 0.5, -10.0)
	var blobs: Array = [[-7.0, 2.0, 9.0], [7.0, 2.0, 9.0], [0.0, -5.0, 9.0]]
	for b in blobs:
		draw_circle(c + Vector2(b[0], b[1]), b[2] + 1.5, OUT)
	for b in blobs:
		draw_circle(c + Vector2(b[0], b[1]), b[2], BUSH)
	draw_circle(c + Vector2(-4.0, 6.0), 4.0, BUSH_D)
	var spots: Array = [Vector2(-9.0, 0.0), Vector2(5.0, -7.0), Vector2(8.0, 4.0), Vector2(-2.0, 5.0), Vector2(0.0, -3.0)]
	var cols: Array = [Color("#ED1C24"), Color("#FF8AC0"), Color("#FFD84A")]
	for k in mini(fruit * 2, spots.size()):
		draw_rect(Rect2(c + spots[k] - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), cols[k % cols.size()])
