class_name VillageHouse
extends Node2D
## Домик Мурграда по рисунку ребёнка (docs/cats.md): кирпичный домик под двускатной
## крышей, труба с дымком, окошко с жёлтым светом и крестом рамы, дверь с ручкой,
## куст с красными цветами сбоку. Это фасад, а не стена: герой проходит мимо.
## Встал у двери и нажал E — ты внутри: фасад становится комнатой хозяина, а по
## профессии в ней своё — наковальня кузнеца, горшки садовницы, телескоп
## звездочёта, карта разведчика… Выйти — снова E у двери.
##
## Вид и цвета — STYLES по номеру дома. Дом героя — розовый, как на рисунке.

const W_TILES: int = 7
const H_TILES: int = 4          ## стены; крыша — ещё ~3 клетки сверху
const T: float = 16.0
## Ближе к двери — E открывает её.
const DOOR_REACH: float = 20.0

## Вид дома. Стиль у всех один — как на рисунке ребёнка: толстый чёрный контур,
## кирпич штрихами, крыша толстой полосой со свесами, окно 2×2 с жёлтым светом и
## бликами, высокая дверь с белой ручкой, большой куст с цветами. Архитектура —
## своя у каждого: arch — cottage (домик ребёнка), tall (двухэтажный), smithy
## (кузня с большой трубой), garden (с ящиками цветов), pod (капсула), burrow
## (нора), dome (обсерватория). w, h — стена в px; gable — высота фронтона.
const STYLES: Array = [
	{"owner": 0, "kind": "elder", "arch": "tall", "w": 84, "h": 92, "gable": 40,
		"wall": Color("#DCCDEA"), "line": Color("#B89CD8"), "roof": Color("#A88CCB"), "roof_line": Color("#8E70B8"),
		"door": Color("#B89CD8"), "bush": Color("#9ED36A"), "flower": Color("#B07AE0")},
	{"owner": 1, "kind": "smith", "arch": "smithy", "w": 108, "h": 60, "gable": 34,
		"wall": Color("#E3A07E"), "line": Color("#B8634A"), "roof": Color("#8E4A3A"), "roof_line": Color("#6A3428"),
		"door": Color("#7A4A34"), "bush": Color("#8CC24A"), "flower": Color("#F0A030")},
	{"owner": -1, "kind": "hero", "arch": "cottage", "w": 96, "h": 66, "gable": 52,
		"wall": Color("#E6CCDA"), "line": Color("#F2A7C8"), "roof": Color("#FBC4DE"), "roof_line": Color("#EDA7C8"),
		"door": Color("#F7B8D6"), "bush": Color("#B5E61D"), "flower": Color("#ED1C24")},
	{"owner": 3, "kind": "garden", "arch": "garden", "w": 96, "h": 64, "gable": 46,
		"wall": Color("#D6F0E2"), "line": Color("#9ED8BC"), "roof": Color("#6CC494"), "roof_line": Color("#4A9A70"),
		"door": Color("#5CB88A"), "bush": Color("#7ACB3A"), "flower": Color("#FFD84A")},
	{"owner": 5, "kind": "alien", "arch": "pod", "w": 100, "h": 70, "gable": 0,
		"wall": Color("#B5E61D"), "line": Color("#22B14C"), "roof": Color("#8CF0E0"), "roof_line": Color("#22B14C"),
		"door": Color("#22B14C"), "bush": Color("#6AD84A"), "flower": Color("#FFF200")},
	{"owner": 2, "kind": "scout", "arch": "burrow", "w": 112, "h": 80, "gable": 0,
		"wall": Color("#8A7E8E"), "line": Color("#6A5E6E"), "roof": Color("#5D4A68"), "roof_line": Color("#4A3A52"),
		"door": Color("#6A4A3A"), "bush": Color("#7FE6D2"), "flower": Color("#6FF5E0")},
	{"owner": 4, "kind": "stars", "arch": "dome", "w": 96, "h": 58, "gable": 0,
		"wall": Color("#56669A"), "line": Color("#3A4A7A"), "roof": Color("#8A9AD0"), "roof_line": Color("#6A7AB0"),
		"door": Color("#2A365C"), "bush": Color("#9ED36A"), "flower": Color("#FFE7A0")},
]

const OUT: Color = Color("#2A1E24")
const WINDOW: Color = Color("#FFF27A")
const WINDOW_HI: Color = Color("#FFFFFF")

var style: int = 0
## Пол дома: левый нижний угол фасада в мировых px (низ стены = верх пола).
var floor_left: Vector2 = Vector2.ZERO
## Свой герой сейчас внутри этого дома.
var inside: bool = false
var _t: float = 0.0


static func create(p_style: int, at_floor_left: Vector2) -> VillageHouse:
	var h: VillageHouse = VillageHouse.new()
	h.style = p_style
	h.floor_left = at_floor_left
	h.position = at_floor_left
	return h


func _ready() -> void:
	add_to_group("village_house")
	z_index = 1


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func s() -> Dictionary:
	return STYLES[clampi(style, 0, STYLES.size() - 1)]


## Ширина стены, px.
func wall_w() -> float:
	return float(s()["w"])


## Левый край двери от левого края стены, px (дверь — 22 px шириной).
func door_x() -> float:
	match String(s()["arch"]):
		"burrow":
			return wall_w() - 34.0
		"pod":
			return wall_w() * 0.5 - 11.0
		"dome", "smithy":
			return wall_w() - 36.0
	return wall_w() * 0.55


## Дверь в мировых px (центр проёма у пола).
func door_pos() -> Vector2:
	return floor_left + Vector2(door_x() + 11.0, -T)


## Внутри можно ходить от стены до стены (мировые x).
func inner_x() -> Vector2:
	return Vector2(floor_left.x + 10.0, floor_left.x + maxf(wall_w(), 96.0) - 10.0)


## Чей дом: номер жителя (Village.NPCS) или -1 — дом героя.
func owner_index() -> int:
	return int(s()["owner"])


func _draw() -> void:
	var st: Dictionary = s()
	var w: float = float(W_TILES) * T
	var h: float = float(H_TILES) * T
	if inside:
		_draw_inside(st, w, h)
	else:
		_draw_outside(st, w, h)


# ------------------------------------------------------------------ СНАРУЖИ

func _draw_outside(st: Dictionary, w: float, h: float) -> void:
	match String(st["arch"]):
		"pod":
			_draw_pod(st)
		"burrow":
			_draw_burrow(st)
		"dome":
			_draw_dome(st)
		_:
			_draw_brick_house(st)


## Контур рисунка: заливка многоугольника и чёрная линия 2 px по краю.
func _poly(pts: PackedVector2Array, fill: Color) -> void:
	draw_colored_polygon(pts, fill)
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, OUT, 2.0)


## Кирпич штрихами внутри стены: короткая полоса и засечка, ряды вразбежку.
func _bricks(x0: float, x1: float, y0: float, y1: float, col: Color, inside: Callable = Callable()) -> void:
	var row: int = 0
	var y: float = y0 + 6.0
	while y < y1 - 3.0:
		var x: float = x0 + 3.0 + (8.0 if row % 2 == 1 else 0.0)
		while x < x1 - 12.0:
			if not inside.is_valid() or inside.call(Vector2(x + 6.0, y)):
				draw_rect(Rect2(x, y, 12.0, 1.0), col)
				if (row + int(x)) % 3 != 0:
					draw_rect(Rect2(x + 13.0, y - 4.0, 1.0, 5.0), col)
			x += 18.0
		y += 7.0
		row += 1


## Кирпичный домик: стена с фронтоном, крыша толстой полосой со свесами, труба,
## окно 2×2, высокая дверь с ручкой, большой куст. Архитектура — по st.arch.
func _draw_brick_house(st: Dictionary) -> void:
	var arch: String = String(st["arch"])
	var w: float = float(st["w"])
	var h: float = float(st["h"])
	var g: float = float(st["gable"])
	var peak: Vector2 = Vector2(w * 0.47, -h - g)
	var th: float = 18.0 if arch != "smithy" else 15.0
	# Куст у левой стены — первым: он перед стеной только краем, как на рисунке.
	var bush_side: float = -1.0 if arch != "tall" else 1.0
	# Труба на правом скате (у кузни — большая, с густым дымом; у высокого — слева).
	var chim_x: float = w * (0.70 if arch != "tall" else 0.16)
	var chim_w: float = 26.0 if arch == "smithy" else 18.0
	var chim_top: float = -h - g * 0.82
	_poly(PackedVector2Array([Vector2(chim_x, chim_top), Vector2(chim_x + chim_w, chim_top - 1.0),
			Vector2(chim_x + chim_w + 1.0, -h + 4.0), Vector2(chim_x + 1.0, -h + 4.0)]), st["wall"])
	_bricks(chim_x, chim_x + chim_w + 6.0, chim_top - 2.0, -h - g * 0.2, st["line"])
	# Стена с фронтоном.
	_poly(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.0, -h), peak, Vector2(w, -h), Vector2(w, 0.0)]), st["wall"])
	_bricks(0.0, w, -h - g + 8.0, 0.0, st["line"], func(p: Vector2) -> bool:
		return p.y > -h + 2.0 or absf(p.x - peak.x) < (p.y - peak.y) * (w * 0.5) / maxf(g, 1.0) - 7.0)
	# Крыша: толстая полоса, левый свес длиннее и ниже.
	var p0: Vector2 = Vector2(-16.0, -h + 9.0)
	var p1: Vector2 = Vector2(peak.x, peak.y - th + 3.0)
	var p2: Vector2 = Vector2(w + 12.0, -h + 5.0)
	_poly(PackedVector2Array([p0, p1, p2, p2 + Vector2(0.0, th), p1 + Vector2(0.0, th), p0 + Vector2(0.0, th)]), st["roof"])
	for k in 8:
		var f: float = 0.08 + 0.11 * float(k)
		var a: Vector2 = p0.lerp(p1, f) + Vector2(0.0, th * 0.5)
		var b: Vector2 = p2.lerp(p1, f) + Vector2(0.0, th * 0.5)
		draw_line(a, a + Vector2(9.0, -6.0), st["roof_line"], 1.0)
		draw_line(b, b + Vector2(-9.0, -6.0), st["roof_line"], 1.0)
	_smoke(Vector2(chim_x + chim_w * 0.5, chim_top - 3.0), 1.8 if arch == "smithy" else 1.0)
	# Окна: у двухэтажного — два друг над другом, у кузни — круглое.
	match arch:
		"tall":
			_window(Vector2(12.0, -h + 12.0), 24.0)
			_window(Vector2(12.0, -h + 50.0), 24.0)
			_round_window(peak + Vector2(0.0, g * 0.55), 7.0)
		"smithy":
			_round_window(Vector2(26.0, -h + 26.0), 11.0)
			_anvil_sign(Vector2(w - 25.0, -58.0))
		_:
			_window(Vector2(10.0, -h + 12.0), 26.0)
	if arch == "garden":
		# Ящик с цветами под окном.
		draw_rect(Rect2(7.0, -h + 40.0, 32.0, 7.0), OUT)
		draw_rect(Rect2(8.0, -h + 41.0, 30.0, 5.0), Color("#B8705A"))
		for k in 5:
			var fp: Vector2 = Vector2(11.0 + float(k) * 6.0, -h + 38.0)
			draw_rect(Rect2(fp, Vector2(3.0, 3.0)), [Color("#ED1C24"), Color("#FFD84A"), Color("#FF8AC0")][k % 3])
		_sunflower(Vector2(w + 8.0, 0.0))
	if arch == "cottage":
		_heart(Vector2(door_x() + 11.0, -56.0))
	_door(Vector2(door_x(), 0.0), 46.0 if arch != "smithy" else 42.0, st["door"])
	_big_bush(Vector2(-4.0 if bush_side < 0.0 else w + 6.0, 0.0), st)


func _window(at: Vector2, s: float) -> void:
	var r: Rect2 = Rect2(at, Vector2(s, s))
	draw_rect(r.grow(1.0), OUT)
	draw_rect(r, WINDOW)
	var glow: float = 0.75 + 0.25 * sin(_t * 2.0)
	for o in [Vector2(4.0, 3.0), Vector2(s * 0.5 + 3.0, 3.0), Vector2(4.0, s * 0.5 + 2.0), Vector2(s * 0.5 + 3.0, s * 0.5 + 2.0)]:
		draw_rect(Rect2(at + o, Vector2(3.0, 6.0)), Color(1.0, 1.0, 0.86, glow))
	draw_rect(Rect2(at.x + s * 0.5 - 1.0, at.y, 2.0, s), OUT)
	draw_rect(Rect2(at.x, at.y + s * 0.5 - 1.0, s, 2.0), OUT)


func _round_window(c: Vector2, r: float) -> void:
	draw_circle(c, r + 2.0, OUT)
	draw_circle(c, r, WINDOW)
	draw_rect(Rect2(c.x - 1.0, c.y - r, 2.0, r * 2.0), OUT)
	draw_rect(Rect2(c.x - r, c.y - 1.0, r * 2.0, 2.0), OUT)
	draw_rect(Rect2(c + Vector2(-r * 0.6, -r * 0.6), Vector2(2.0, 4.0)), Color(1.0, 1.0, 0.86))


## Высокая дверь чуть наискось, белая ручка-треугольник с контуром.
func _door(at: Vector2, h: float, col: Color) -> void:
	_poly(PackedVector2Array([at, at + Vector2(1.0, -h), at + Vector2(21.0, -h - 1.0), at + Vector2(23.0, 0.0)]), col)
	var k: Vector2 = at + Vector2(15.0, -h * 0.48)
	_poly(PackedVector2Array([k, k + Vector2(5.0, 0.0), k + Vector2(2.5, 4.0)]), Color.WHITE)


## Большой куст с цветами — по рисунку: кругляши с контуром, много цветков.
func _big_bush(at: Vector2, st: Dictionary) -> void:
	var blobs: Array = [[-10.0, -11.0, 12.0], [0.0, -22.0, 12.0], [7.0, -9.0, 10.0], [-10.0, -28.0, 9.0], [2.0, -36.0, 7.0]]
	for b in blobs:
		draw_circle(at + Vector2(b[0], b[1]), b[2] + 2.0, OUT)
	for b in blobs:
		draw_circle(at + Vector2(b[0], b[1]), b[2], st["bush"])
	draw_circle(at + Vector2(-4.0, -7.0), 6.0, (st["bush"] as Color).darkened(0.12))
	var spots: Array = [Vector2(-16, -14), Vector2(-6, -26), Vector2(4, -18), Vector2(-12, -32), Vector2(8, -8),
			Vector2(-2, -10), Vector2(2, -34), Vector2(-14, -22), Vector2(6, -27), Vector2(-8, -4)]
	for p in spots:
		draw_rect(Rect2(at + Vector2(p.x, p.y), Vector2(3.0, 3.0)), st["flower"])


func _heart(c: Vector2) -> void:
	draw_circle(c + Vector2(-2.0, 0.0), 2.5, Color("#ED1C24"))
	draw_circle(c + Vector2(2.0, 0.0), 2.5, Color("#ED1C24"))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-4.5, 1.0), c + Vector2(4.5, 1.0), c + Vector2(0.0, 6.0)]), Color("#ED1C24"))


func _anvil_sign(c: Vector2) -> void:
	draw_rect(Rect2(c.x - 9.0, c.y - 7.0, 18.0, 12.0), OUT)
	draw_rect(Rect2(c.x - 8.0, c.y - 6.0, 16.0, 10.0), Color("#F2E6CC"))
	draw_rect(Rect2(c.x - 5.0, c.y - 3.0, 10.0, 2.0), OUT)
	draw_rect(Rect2(c.x - 2.0, c.y - 1.0, 4.0, 3.0), OUT)


func _sunflower(at: Vector2) -> void:
	draw_line(at, at + Vector2(0.0, -34.0), OUT, 3.0)
	draw_line(at, at + Vector2(0.0, -34.0), Color("#5CB88A"), 1.0)
	var c: Vector2 = at + Vector2(0.0, -38.0)
	for k in 8:
		var a: float = TAU * float(k) / 8.0
		draw_circle(c + Vector2(cos(a), sin(a)) * 6.0, 3.5, Color("#FFD84A"))
	draw_circle(c, 4.0, Color("#8E623E"))


## Капсула Зелёнчика в том же стиле: толстый контур, полоски, круглые окна со светом.
func _draw_pod(st: Dictionary) -> void:
	var w: float = float(st["w"])
	var c: Vector2 = Vector2(w * 0.5, -38.0)
	draw_circle(c, 42.0, OUT)
	draw_circle(c, 40.0, st["wall"])
	for k in 3:
		draw_line(c + Vector2(-38.0, -12.0 + float(k) * 12.0), c + Vector2(38.0, -12.0 + float(k) * 12.0), st["line"], 2.0)
	for k in 3:
		_round_window(c + Vector2(-24.0 + 24.0 * float(k), -18.0), 6.0)
	draw_line(c + Vector2(-8.0, -40.0), c + Vector2(-14.0, -54.0), OUT, 2.0)
	draw_line(c + Vector2(8.0, -40.0), c + Vector2(14.0, -54.0), OUT, 2.0)
	draw_circle(c + Vector2(-14.0, -56.0), 4.0, Color("#7AD85A"))
	draw_circle(c + Vector2(14.0, -56.0), 4.0, Color("#7AD85A"))
	_poly(PackedVector2Array([Vector2(-6.0, 0.0), Vector2(4.0, -8.0), Vector2(w - 4.0, -8.0), Vector2(w + 6.0, 0.0)]), st["line"])
	var blink: bool = fmod(_t, 1.2) < 0.6
	for k in 5:
		draw_rect(Rect2(8.0 + float(k) * 20.0, -5.0, 4.0, 3.0), Color("#FFF200") if blink == (k % 2 == 0) else Color("#FF7A5A"))
	_door(Vector2(door_x(), -2.0), 34.0, st["door"])
	_big_bush(Vector2(-8.0, 0.0), st)


## Нора разведчика: каменная арка с контуром, круглая дверь, фонарь, кристаллы.
func _draw_burrow(st: Dictionary) -> void:
	var w: float = float(st["w"])
	_poly(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.0, -50.0), Vector2(16.0, -72.0), Vector2(w - 16.0, -72.0),
			Vector2(w, -50.0), Vector2(w, 0.0)]), st["wall"])
	_bricks(0.0, w, -70.0, 0.0, st["line"])
	var dc: Vector2 = Vector2(door_x() + 11.0, -18.0)
	draw_circle(dc, 17.0, OUT)
	draw_circle(dc, 15.0, st["door"])
	draw_rect(Rect2(dc.x - 15.0, dc.y, 30.0, 18.0), st["door"])
	draw_rect(Rect2(dc.x - 17.0, dc.y, 2.0, 18.0), OUT)
	draw_rect(Rect2(dc.x + 15.0, dc.y, 2.0, 18.0), OUT)
	draw_rect(Rect2(dc.x + 7.0, dc.y + 2.0, 4.0, 4.0), Color("#E3B341"))
	_window(Vector2(14.0, -52.0), 22.0)
	var lamp: Vector2 = Vector2(w * 0.5 - 6.0, -44.0)
	draw_line(lamp + Vector2(0.0, -10.0), lamp, OUT, 1.0)
	draw_circle(lamp, 6.0 + 0.6 * sin(_t * 4.0), Color(1.0, 0.9, 0.5, 0.35))
	draw_circle(lamp, 3.0, WINDOW)
	for p in [Vector2(10.0, 0.0), Vector2(20.0, 0.0)]:
		_crystal(p, st["flower"])


## Обсерватория звездочёта: стена в звёздах, купол со щелью и телескопом.
func _draw_dome(st: Dictionary) -> void:
	var w: float = float(st["w"])
	var h: float = float(st["h"])
	var c: Vector2 = Vector2(w * 0.5, -h)
	draw_circle(c, w * 0.5 + 2.0, OUT)
	draw_circle(c, w * 0.5, st["roof"])
	draw_line(c + Vector2(-20.0, -10.0), c + Vector2(-8.0, -36.0), st["roof_line"], 2.0)
	draw_line(c + Vector2(20.0, -10.0), c + Vector2(8.0, -36.0), st["roof_line"], 2.0)
	draw_rect(Rect2(c.x - 4.0, c.y - w * 0.5, 8.0, w * 0.3), OUT)
	draw_line(c + Vector2(0.0, -w * 0.3), c + Vector2(22.0, -w * 0.5 - 8.0), OUT, 6.0)
	draw_line(c + Vector2(0.0, -w * 0.3), c + Vector2(22.0, -w * 0.5 - 8.0), Color("#E3DDCD"), 3.0)
	_poly(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.0, -h), Vector2(w, -h), Vector2(w, 0.0)]), st["wall"])
	_bricks(0.0, w, -h, 0.0, st["line"])
	for p in [Vector2(10.0, -h + 8.0), Vector2(w - 14.0, -h + 22.0), Vector2(30.0, -20.0), Vector2(46.0, -h + 14.0)]:
		_star(p, 2.0, Color("#FFE7A0"))
	_round_window(Vector2(26.0, -h + 26.0), 10.0)
	_door(Vector2(door_x(), 0.0), 40.0, st["door"])
	_big_bush(Vector2(-6.0, 0.0), st)


# ------------------------------------------------------------------ ВНУТРИ

func _draw_inside(st: Dictionary, w: float, h: float) -> void:
	# Комната: обои светлее стены, пол из досок, плинтус; дверь справа.
	var room: Rect2 = Rect2(0.0, -h - T * 0.5, w, h + T * 0.5)
	draw_rect(room.grow(2.0), OUT)
	draw_rect(room, (st["wall"] as Color).lightened(0.35))
	for k in int(w / 8.0):
		draw_rect(Rect2(float(k) * 8.0 + 3.0, room.position.y + 2.0, 1.0, room.size.y - 6.0),
				(st["wall"] as Color).lightened(0.2))
	draw_rect(Rect2(0.0, -4.0, w, 4.0), Color("#B08258"))
	draw_rect(Rect2(0.0, -4.0, w, 1.0), Color("#8E623E"))
	var door: Rect2 = Rect2(door_x(), -46.0, 22.0, 46.0)
	draw_rect(door.grow(1.0), OUT)
	draw_rect(door, (st["door"] as Color).darkened(0.1))
	draw_rect(Rect2(door.position.x + 4.0, door.position.y + 4.0, 14.0, 9.0), WINDOW)
	# Лежанка и миска — у каждого котика.
	_bed(Vector2(6.0, -4.0), st)
	_bowl(Vector2(w * 0.5 - 6.0, -4.0))
	match String(st["kind"]):
		"elder":
			_rocking_chair(Vector2(40.0, -4.0))
			_yarn(Vector2(58.0, -7.0), Color("#D84A5A"))
			_picture(Vector2(30.0, -h + 6.0), Color("#7FE6D2"))
		"smith":
			_anvil(Vector2(40.0, -4.0))
			_forge(Vector2(60.0, -4.0))
			_tools_on_wall(Vector2(20.0, -h + 6.0))
		"hero":
			_chest_box(Vector2(40.0, -4.0))
			_picture(Vector2(26.0, -h + 6.0), Color("#FBC4DE"))
			_yarn(Vector2(64.0, -7.0), Color("#4A90E8"))
		"garden":
			for k in 3:
				_pot(Vector2(36.0 + float(k) * 12.0, -4.0), [Color("#ED1C24"), Color("#FFD84A"), Color("#B07AE0")][k])
			_watering_can(Vector2(76.0, -4.0))
		"alien":
			_console(Vector2(38.0, -4.0))
			_star(Vector2(30.0, -h + 6.0), 3.0, Color("#FFF200"))
			_star(Vector2(70.0, -h + 10.0), 2.0, Color("#8CF0E0"))
		"scout":
			_map_on_wall(Vector2(24.0, -h + 4.0))
			_crystal(Vector2(46.0, -4.0), Color("#6FF5E0"))
			_crystal(Vector2(54.0, -4.0), Color("#6FF5E0"))
			_backpack(Vector2(66.0, -4.0))
		"stars":
			_telescope(Vector2(44.0, -4.0))
			_star(Vector2(22.0, -h + 6.0), 2.0, Color("#FFE7A0"))
			_star(Vector2(36.0, -h + 2.0), 2.0, Color("#FFE7A0"))
			_star(Vector2(60.0, -h + 8.0), 2.0, Color("#FFE7A0"))


# ------------------------------------------------------------------ ДЕТАЛИ

func _smoke(at: Vector2, k: float) -> void:
	for i in 3:
		var ph: float = fmod(_t * 0.6 * k + float(i) * 0.33, 1.0)
		var p: Vector2 = at + Vector2(sin(ph * 6.0 + float(i)) * 3.0, -ph * 26.0)
		draw_circle(p, 2.5 + ph * 3.0, Color(0.95, 0.92, 0.95, 0.55 * (1.0 - ph)))


func _star(c: Vector2, r: float, col: Color) -> void:
	draw_rect(Rect2(c.x - r, c.y - 0.5, r * 2.0 + 1.0, 1.0), col)
	draw_rect(Rect2(c.x - 0.5, c.y - r, 1.0, r * 2.0 + 1.0), col)


func _crystal(at: Vector2, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([at + Vector2(-3.0, 0.0), at + Vector2(0.0, -9.0), at + Vector2(3.0, 0.0)]), OUT)
	draw_colored_polygon(PackedVector2Array([at + Vector2(-2.0, -1.0), at + Vector2(0.0, -7.0), at + Vector2(2.0, -1.0)]), col)


func _bed(at: Vector2, st: Dictionary) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 7.0, 22.0, 7.0), OUT)
	draw_rect(Rect2(at.x, at.y - 6.0, 20.0, 5.0), (st["roof"] as Color))
	draw_rect(Rect2(at.x + 2.0, at.y - 8.0, 6.0, 3.0), Color("#FFFCF6"))


func _bowl(at: Vector2) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 4.0, 12.0, 4.0), OUT)
	draw_rect(Rect2(at.x, at.y - 3.0, 10.0, 3.0), Color("#5CA8E8"))
	draw_rect(Rect2(at.x + 2.0, at.y - 5.0, 6.0, 2.0), Color("#F09A4A"))


func _rocking_chair(at: Vector2) -> void:
	draw_rect(Rect2(at.x, at.y - 18.0, 3.0, 14.0), Color("#8E623E"))
	draw_rect(Rect2(at.x, at.y - 8.0, 12.0, 3.0), Color("#8E623E"))
	draw_line(at + Vector2(-2.0, -1.0), at + Vector2(14.0, -1.0), Color("#6A4030"), 2.0)


func _yarn(at: Vector2, col: Color) -> void:
	draw_circle(at, 4.0, OUT)
	draw_circle(at, 3.0, col)
	draw_line(at + Vector2(3.0, 2.0), at + Vector2(9.0, 3.0), col, 1.0)


func _picture(at: Vector2, col: Color) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 1.0, 16.0, 12.0), Color("#8E623E"))
	draw_rect(Rect2(at.x + 1.0, at.y + 1.0, 12.0, 8.0), col)
	draw_rect(Rect2(at.x + 4.0, at.y + 4.0, 4.0, 3.0), Color("#FFFCF6"))


func _anvil(at: Vector2) -> void:
	draw_rect(Rect2(at.x, at.y - 10.0, 14.0, 4.0), Color("#5E6B78"))
	draw_rect(Rect2(at.x + 4.0, at.y - 6.0, 6.0, 6.0), Color("#4A5560"))
	draw_rect(Rect2(at.x - 3.0, at.y - 10.0, 4.0, 2.0), Color("#5E6B78"))


func _forge(at: Vector2) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 15.0, 18.0, 15.0), OUT)
	draw_rect(Rect2(at.x, at.y - 14.0, 16.0, 14.0), Color("#8E4A3A"))
	var fl: float = 0.5 + 0.5 * sin(_t * 9.0)
	draw_rect(Rect2(at.x + 4.0, at.y - 8.0, 8.0, 6.0), Color(1.0, 0.55 + 0.3 * fl, 0.2))


func _tools_on_wall(at: Vector2) -> void:
	draw_line(at, at + Vector2(0.0, 12.0), Color("#8E623E"), 2.0)
	draw_rect(Rect2(at.x - 3.0, at.y - 1.0, 7.0, 3.0), Color("#5E6B78"))
	draw_line(at + Vector2(10.0, 0.0), at + Vector2(10.0, 12.0), Color("#8E623E"), 2.0)
	draw_rect(Rect2(at.x + 8.0, at.y + 10.0, 5.0, 3.0), Color("#5E6B78"))


func _chest_box(at: Vector2) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 11.0, 16.0, 11.0), OUT)
	draw_rect(Rect2(at.x, at.y - 10.0, 14.0, 10.0), Color("#B08258"))
	draw_rect(Rect2(at.x, at.y - 6.0, 14.0, 1.0), Color("#6A4030"))
	draw_rect(Rect2(at.x + 6.0, at.y - 7.0, 2.0, 3.0), Color("#E3B341"))


func _pot(at: Vector2, flower: Color) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 6.0, 9.0, 6.0), Color("#B8705A"))
	draw_line(at + Vector2(3.5, -6.0), at + Vector2(3.5, -13.0), Color("#5CB88A"), 1.0)
	draw_circle(at + Vector2(3.5, -14.0), 2.5, flower)


func _watering_can(at: Vector2) -> void:
	draw_rect(Rect2(at.x, at.y - 7.0, 8.0, 7.0), Color("#5E9AC8"))
	draw_line(at + Vector2(8.0, -5.0), at + Vector2(13.0, -9.0), Color("#5E9AC8"), 2.0)


func _console(at: Vector2) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 13.0, 30.0, 13.0), OUT)
	draw_rect(Rect2(at.x, at.y - 12.0, 28.0, 12.0), Color("#22B14C"))
	for k in 4:
		var on: bool = fmod(_t * 2.0 + float(k) * 0.7, 2.0) < 1.0
		draw_rect(Rect2(at.x + 3.0 + float(k) * 6.0, at.y - 9.0, 3.0, 3.0), Color("#FFF200") if on else Color("#8CF0E0"))


func _map_on_wall(at: Vector2) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 1.0, 26.0, 16.0), Color("#8E623E"))
	draw_rect(Rect2(at.x, at.y, 24.0, 14.0), Color("#F2E6CC"))
	draw_line(at + Vector2(3.0, 10.0), at + Vector2(10.0, 4.0), Color("#D84A5A"), 1.0)
	draw_line(at + Vector2(10.0, 4.0), at + Vector2(20.0, 9.0), Color("#D84A5A"), 1.0)
	draw_rect(Rect2(at.x + 19.0, at.y + 8.0, 3.0, 3.0), Color("#D84A5A"))


func _backpack(at: Vector2) -> void:
	draw_rect(Rect2(at.x - 1.0, at.y - 11.0, 11.0, 11.0), OUT)
	draw_rect(Rect2(at.x, at.y - 10.0, 9.0, 10.0), Color("#8E623E"))
	draw_rect(Rect2(at.x, at.y - 10.0, 9.0, 3.0), Color("#B08258"))


func _telescope(at: Vector2) -> void:
	draw_line(at, at + Vector2(-5.0, -12.0), Color("#5E6B78"), 2.0)
	draw_line(at, at + Vector2(5.0, -12.0), Color("#5E6B78"), 2.0)
	draw_line(at + Vector2(-6.0, -12.0), at + Vector2(14.0, -24.0), Color("#E3DDCD"), 4.0)
