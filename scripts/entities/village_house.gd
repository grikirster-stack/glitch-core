class_name VillageHouse
extends Node2D
## Домик Мурграда в стиле рисунка ребёнка (docs/cats.md): толстый чёрный контур,
## кирпич штрихами, крыша толстой полосой со свесами, высокая труба с дымком, окно
## 2×2 с жёлтым светом и крестом рамы, высокая дверь с белой ручкой, большой куст.
##
## Дома процедурные — собраны из блоков-клеток 16 px по сиду мира и профессии
## хозяина: корпус 6–9 клеток, у кого-то пристройка сбоку или второй этаж (во всю
## ширину или мансарда поуже), крыша двускатная, крутая, односкатная, плоская с
## зубцами, стеклянный купол или обсерватория; труба слева или справа, 1–3 окна на
## этаж, дверь в своём месте, ящики с цветами, садик с заборчиком, кустом и
## деревом (настоящие Plant — их трясут и обрывают). Двух одинаковых не бывает.
##
## Это фасад, а не стена: герой проходит мимо. Встал у двери и нажал E — ты внутри:
## фасад становится комнатой хозяина, а по профессии в ней своё. Выйти — снова E.

## Высота комнаты внутри, клеток (потолок для героя).
const H_TILES: int = 4
const T: float = 16.0
## Клетка-блок домика, px.
const C: float = 16.0
## Первый этаж — 4 клетки (дверь 46 px), верхний — 3.
const FLOOR1_ROWS: int = 4
const FLOOR2_ROWS: int = 3
## Ближе к двери — E открывает её.
const DOOR_REACH: float = 20.0
const DOOR_W: float = 22.0

## Хозяин и палитра по профессии. owner — номер жителя (Village.NPCS), -1 — дом героя.
## Архитектуру собирает generate(); arch "burrow" — нора под землёй, рисуется особо.
## roofs — варианты цвета крыши: дома одной профессии в разных мирах разные.
const STYLES: Array = [
	{"owner": 0, "kind": "elder", "arch": "house", "w": 112,
		"wall": Color("#DCCDEA"), "line": Color("#B89CD8"), "roof": Color("#A88CCB"), "roof_line": Color("#8E70B8"),
		"door": Color("#B89CD8"), "bush": Color("#9ED36A"), "flower": Color("#B07AE0"),
		"roofs": [Color("#A88CCB"), Color("#8E9AD8"), Color("#C78CB8")]},
	{"owner": 1, "kind": "smith", "arch": "house", "w": 112,
		"wall": Color("#E3A07E"), "line": Color("#B8634A"), "roof": Color("#8E4A3A"), "roof_line": Color("#6A3428"),
		"door": Color("#7A4A34"), "bush": Color("#8CC24A"), "flower": Color("#F0A030"),
		"roofs": [Color("#8E4A3A"), Color("#5E5A66"), Color("#A0603A")]},
	{"owner": -1, "kind": "hero", "arch": "house", "w": 96,
		"wall": Color("#E6CCDA"), "line": Color("#F2A7C8"), "roof": Color("#FBC4DE"), "roof_line": Color("#EDA7C8"),
		"door": Color("#F7B8D6"), "bush": Color("#B5E61D"), "flower": Color("#ED1C24"),
		"roofs": [Color("#FBC4DE")]},
	{"owner": 3, "kind": "garden", "arch": "house", "w": 96,
		"wall": Color("#D6F0E2"), "line": Color("#9ED8BC"), "roof": Color("#6CC494"), "roof_line": Color("#4A9A70"),
		"door": Color("#5CB88A"), "bush": Color("#7ACB3A"), "flower": Color("#FFD84A"),
		"roofs": [Color("#6CC494"), Color("#E8A050"), Color("#D86A5A")]},
	{"owner": 5, "kind": "alien", "arch": "house", "w": 96,
		"wall": Color("#B5E61D"), "line": Color("#22B14C"), "roof": Color("#8CF0E0"), "roof_line": Color("#22B14C"),
		"door": Color("#22B14C"), "bush": Color("#6AD84A"), "flower": Color("#FFF200"),
		"roofs": [Color("#8CF0E0"), Color("#B8A0F8")]},
	{"owner": 2, "kind": "scout", "arch": "burrow", "w": 112,
		"wall": Color("#8A7E8E"), "line": Color("#6A5E6E"), "roof": Color("#5D4A68"), "roof_line": Color("#4A3A52"),
		"door": Color("#6A4A3A"), "bush": Color("#7FE6D2"), "flower": Color("#6FF5E0"),
		"roofs": [Color("#5D4A68")]},
	{"owner": 4, "kind": "stars", "arch": "house", "w": 96,
		"wall": Color("#56669A"), "line": Color("#3A4A7A"), "roof": Color("#8A9AD0"), "roof_line": Color("#6A7AB0"),
		"door": Color("#2A365C"), "bush": Color("#9ED36A"), "flower": Color("#FFE7A0"),
		"roofs": [Color("#8A9AD0"), Color("#B0A0E0")]},
]

const OUT: Color = Color("#2A1E24")
const WINDOW: Color = Color("#FFF27A")
const WINDOW_HI: Color = Color("#FFFFFF")

var style: int = 0
## Пол дома: левый нижний угол корпуса в мировых px (низ стены = верх пола).
var floor_left: Vector2 = Vector2.ZERO
## Свой герой сейчас внутри этого дома.
var inside: bool = false
var _t: float = 0.0

# --- Чертёж (generate). Клетки: колонка c от левого края корпуса, ряд r от пола вверх.
## Блоки корпуса по порядку рисования: {"c0","c1","r0","r1","roof","rise","ov_l","ov_r","main"}.
var parts: Array = []
## Окна: [левый верх (px), вид "sq" | "round", размер].
var windows: Array = []
## Ящики с цветами под окнами: левый верх, ширина.
var flower_boxes: Array = []
## Дверь: левый край (px) и высота.
var door_left: float = 40.0
var door_h: float = 46.0
## Труба: {"x","w","top","base"} или пусто.
var chimney: Dictionary = {}
## Садик: {"side": -1|1, "c0", "c1", "fence", "tree", "bush"} или пусто.
var garden: Dictionary = {}
## Мелочи: "heart", "anvil", "sunflower", "bigbush" (сторона), "lights", "stars".
var deco: Dictionary = {}
## Цвета этого дома.
var pal: Dictionary = {}
## Ширина корпуса в клетках и колонки первого этажа основного блока (комната внутри).
var body_cols: int = 6
var main_c0: int = 0
var main_c1: int = 6
var _brick_pts: PackedVector2Array = PackedVector2Array()
var _quoins: Array = []
## Чем рисуем сейчас: PixelCanvas (запекание или «живой» поверх кадра).
var cv = null
var _tex_out: ImageTexture = null
var _tex_out_at: Vector2 = Vector2.ZERO
var _tex_in: ImageTexture = null
var _tex_in_at: Vector2 = Vector2.ZERO


static func create(p_style: int, at_floor_left: Vector2) -> VillageHouse:
	var h: VillageHouse = VillageHouse.new()
	h.style = p_style
	h.place(at_floor_left)
	h.generate(1, 12)
	return h


## Поставить дом: левый нижний угол корпуса в мировых px.
func place(at_floor_left: Vector2) -> void:
	floor_left = at_floor_left
	position = at_floor_left


func _ready() -> void:
	add_to_group("village_house")
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func s() -> Dictionary:
	return STYLES[clampi(style, 0, STYLES.size() - 1)]


## Ширина корпуса, px.
func wall_w() -> float:
	return float(body_cols) * C


## Левый край двери от левого края корпуса, px.
func door_x() -> float:
	return door_left


## Дверь в мировых px (центр проёма у пола).
func door_pos() -> Vector2:
	return floor_left + Vector2(door_x() + DOOR_W * 0.5, -T)


## Комната внутри — первый этаж основного блока: левый и правый край, мировые px.
func room_x() -> Vector2:
	var x0: float = float(main_c0) * C
	var x1: float = maxf(float(main_c1) * C, x0 + 96.0)
	return Vector2(floor_left.x + x0, floor_left.x + x1)


## Внутри можно ходить от стены до стены (мировые x).
func inner_x() -> Vector2:
	var r: Vector2 = room_x()
	return Vector2(r.x + 10.0, r.y - 10.0)


## Чей дом: номер жителя (Village.NPCS) или -1 — дом героя.
func owner_index() -> int:
	return int(s()["owner"])


## Участок дома в клетках от левого края корпуса: [левый край ≤ 0, правый край).
## Сюда входят свес крыши, куст, садик и место хозяина справа от дома.
func footprint() -> Vector2i:
	var l: int = -1
	var r: int = body_cols + 2
	if not garden.is_empty():
		# Крона дерева шире его клетки — ещё две клетки наружу.
		var crown: int = 2 if String(garden.get("tree", "")) != "" else 0
		l = mini(l, int(garden["c0"]) - 1 - (crown if int(garden["side"]) < 0 else 0))
		r = maxi(r, int(garden["c1"]) + 1 + (crown if int(garden["side"]) > 0 else 0))
	if int(deco.get("bigbush", 0)) < 0:
		l = mini(l, -2)
	return Vector2i(l, r)


## Где стоит хозяин: колонка клетки от левого края корпуса (справа от дома).
func npc_col() -> int:
	return body_cols + 1


## Отпечаток чертежа (для проверок «двух одинаковых не бывает»).
func signature() -> String:
	var bits: PackedStringArray = PackedStringArray()
	for p in parts:
		bits.append("%d-%d/%d-%d:%s" % [int(p["c0"]), int(p["c1"]), int(p["r0"]), int(p["r1"]), String(p["roof"])])
	bits.append("w%d d%.0f c%s g%s t%s" % [windows.size(), door_left, str(not chimney.is_empty()),
			str(garden.get("c1", 0) if not garden.is_empty() else "-"), String(garden.get("tree", ""))])
	return " ".join(bits)


## Растения садика: [[вид Plant, колонка от левого края корпуса], …].
func garden_plants() -> Array:
	var out: Array = []
	if garden.is_empty():
		return out
	if String(garden.get("bush", "")) != "":
		out.append([String(garden["bush"]), int(garden["bush_c"])])
	if String(garden.get("tree", "")) != "":
		out.append([String(garden["tree"]), int(garden["tree_c"])])
	return out


# ------------------------------------------------------------------ ЧЕРТЁЖ

## Собрать дом из блоков. p_seed — сид (мир + номер дома), budget — ширина участка
## в клетках, в которую дом обязан влезть вместе с садиком (см. footprint()).
func generate(p_seed: int, budget: int) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = p_seed
	var st: Dictionary = s()
	var kind: String = String(st["kind"])
	parts.clear()
	windows.clear()
	flower_boxes.clear()
	_tex_out = null
	_tex_in = null
	chimney = {}
	garden = {}
	deco = {}
	pal = _palette(st, r, kind)
	if String(st["arch"]) == "burrow":
		body_cols = int(st["w"]) / int(C)
		main_c0 = 0
		main_c1 = body_cols
		door_left = wall_w() - 34.0
		_bake()
		return
	var room: int = maxi(6, budget - 3)
	# Садик сперва: под него место оставляем до того, как выбрать ширину дома.
	var garden_p: float = {"garden": 1.0, "hero": 0.7, "elder": 0.5, "smith": 0.35, "alien": 0.45}.get(kind, 0.0)
	var garden_cells: int = 0
	if room >= 6 + 6 and r.randf() < garden_p:
		garden_cells = r.randi_range(3, mini(5, room - 6 - 3))
		room -= garden_cells + 3
	var main_cols: int = r.randi_range(6, mini(9, room))
	match kind:
		"hero":
			main_cols = 6
		"stars", "alien":
			main_cols = mini(main_cols, 7)
	var spare: int = room - main_cols
	# Пристройка сбоку — пониже, со своей крышей.
	var wing_cols: int = 0
	var wing_side: int = 0
	var wing_p: float = {"smith": 0.75, "elder": 0.45, "garden": 0.4, "alien": 0.35}.get(kind, 0.0)
	if spare >= 3 and r.randf() < wing_p:
		wing_cols = r.randi_range(3, mini(4, spare))
		wing_side = -1 if r.randf() < 0.5 else 1
		spare -= wing_cols
	main_c0 = wing_cols if wing_side < 0 else 0
	main_c1 = main_c0 + main_cols
	body_cols = main_cols + wing_cols
	if wing_cols > 0:
		var wc0: int = 0 if wing_side < 0 else main_c1
		var wing_roof: String = "flat" if kind == "smith" and r.randf() < 0.5 else ("shed_r" if wing_side < 0 else "shed_l")
		if kind == "alien":
			wing_roof = "flat"
		parts.append({"c0": wc0, "c1": wc0 + wing_cols, "r0": 0, "r1": FLOOR2_ROWS, "roof": wing_roof,
				"rise": float(wing_cols) * C * 0.45, "ov_l": 10.0 if wing_side < 0 else 0.0,
				"ov_r": 10.0 if wing_side > 0 else 0.0, "main": false, "crenel": r.randf() < 0.5})
	# Этажи и крыша основного блока.
	var two_p: float = {"elder": 1.0, "garden": 0.3, "alien": 0.3, "smith": 0.15}.get(kind, 0.0)
	var two: bool = r.randf() < two_p
	var top_roof: String = _pick_roof(kind, r)
	var ground: Dictionary = {"c0": main_c0, "c1": main_c1, "r0": 0, "r1": FLOOR1_ROWS, "roof": top_roof,
			"rise": 0.0, "ov_l": 16.0, "ov_r": 12.0, "main": true, "crenel": r.randf() < 0.6}
	parts.append(ground)
	var top: Dictionary = ground
	if two:
		var narrow: bool = main_cols >= 7 and r.randf() < 0.55
		var u0: int = main_c0 + (1 if narrow else 0)
		var u1: int = main_c1 - (1 if narrow else 0)
		if narrow and main_cols >= 8 and r.randf() < 0.5:
			u1 -= 1
		ground["roof"] = "ledge" if narrow else "none"
		top = {"c0": u0, "c1": u1, "r0": FLOOR1_ROWS, "r1": FLOOR1_ROWS + FLOOR2_ROWS, "roof": top_roof,
				"rise": 0.0, "ov_l": 16.0, "ov_r": 12.0, "main": true, "crenel": ground["crenel"]}
		parts.append(top)
	var top_w: float = float(int(top["c1"]) - int(top["c0"])) * C
	match String(top["roof"]):
		"gable":
			top["rise"] = top_w * 0.5 * (1.05 if kind == "hero" else r.randf_range(0.6, 0.9))
		"steep":
			top["rise"] = top_w * 0.5 * r.randf_range(1.15, 1.35)
		"shed_l", "shed_r":
			top["rise"] = top_w * r.randf_range(0.3, 0.42)
	# Труба: на скате; у кузни — большая.
	var chim_p: float = {"smith": 1.0, "hero": 1.0, "alien": 0.0, "stars": 0.0}.get(kind, 0.8)
	if r.randf() < chim_p and String(top["roof"]) in ["gable", "steep", "shed_l", "shed_r", "flat"]:
		var side_r: bool = true if kind == "hero" else r.randf() < 0.5
		if String(top["roof"]) == "shed_l":
			side_r = false
		elif String(top["roof"]) == "shed_r":
			side_r = true
		var cw: float = 24.0 if kind == "smith" else 16.0
		var tx0: float = float(top["c0"]) * C
		var cx: float = tx0 + top_w * (0.70 if side_r else 0.16)
		if kind == "hero":
			cx = tx0 + top_w * 0.68
		var line_y: float = _roof_y(top, cx + cw * 0.5)
		var peak_y: float = -float(top["r1"]) * C - float(top["rise"])
		var top_y: float = minf(line_y - r.randf_range(1.6, 2.4) * C, peak_y + r.randf_range(2.0, 12.0))
		chimney = {"x": cx, "w": cw, "top": top_y, "base": line_y + 8.0, "smoke": 1.8 if kind == "smith" else 1.0}
	# Дверь: слот в 2 клетки на первом этаже основного блока.
	var door_c: int
	if kind == "hero":
		door_c = main_c0 + 3
	else:
		door_c = r.randi_range(main_c0 + 1, main_c1 - 3)
	door_left = float(door_c) * C + 5.0
	door_h = 46.0 if kind != "smith" else 44.0
	# Окна первого этажа — 2-клеточные слоты мимо двери.
	var slots: Array = []
	var c: int = main_c0
	while c + 2 <= main_c1:
		if c + 2 <= door_c or c >= door_c + 2:
			slots.append(c)
			c += 2
		else:
			c = door_c + 2
	var n_low: int = 1 if kind == "hero" else r.randi_range(1, mini(3, slots.size()))
	if kind == "hero":
		slots = [main_c0]
	var round_low: bool = kind in ["alien", "stars"] or (kind == "smith" and r.randf() < 0.5)
	var picked: Array = _pick_slots(slots, n_low, r)
	var box_p: float = {"garden": 1.0, "elder": 0.3, "hero": 0.0}.get(kind, 0.15)
	for sc in picked:
		var wx: float = float(sc) * C + 3.0
		if round_low:
			windows.append([Vector2(wx + 13.0, -float(FLOOR1_ROWS) * C + 26.0), "round", 10.0])
		else:
			windows.append([Vector2(wx, -float(FLOOR1_ROWS) * C + 12.0), "sq", 26.0])
			if r.randf() < box_p:
				flower_boxes.append([Vector2(wx - 3.0, -float(FLOOR1_ROWS) * C + 40.0), 32.0])
	# Верхний этаж.
	if two:
		var up_slots: Array = []
		var uc: int = int(top["c0"])
		while uc + 2 <= int(top["c1"]):
			up_slots.append(uc)
			uc += 2
		var off: float = (float(int(top["c1"]) - int(top["c0"])) * C - float(up_slots.size()) * 2.0 * C) * 0.5
		for sc in _pick_slots(up_slots, r.randi_range(1, mini(3, up_slots.size())), r):
			var ux: float = float(sc) * C + 4.0 + off
			if round_low:
				windows.append([Vector2(ux + 12.0, -float(top["r1"]) * C + 22.0), "round", 9.0])
			else:
				windows.append([Vector2(ux, -float(top["r1"]) * C + 10.0), "sq", 24.0])
	# Круглое окошко во фронтоне.
	if String(top["roof"]) in ["gable", "steep"] and float(top["rise"]) > 34.0 and (kind == "elder" or r.randf() < 0.45):
		var mid: float = (float(top["c0"]) + float(top["c1"])) * 0.5 * C
		windows.append([Vector2(mid, -float(top["r1"]) * C - float(top["rise"]) * 0.42), "round", 6.0])
	# Окно пристройки.
	for p in parts:
		if bool(p["main"]):
			continue
		var pw: float = float(int(p["c1"]) - int(p["c0"])) * C
		var px: float = float(p["c0"]) * C
		if kind == "smith" or kind == "alien" or r.randf() < 0.4:
			windows.append([Vector2(px + pw * 0.5, -float(p["r1"]) * C + 22.0), "round", 8.0])
		else:
			windows.append([Vector2(px + pw * 0.5 - 12.0, -float(p["r1"]) * C + 10.0), "sq", 24.0])
	# Мелочи по профессии.
	match kind:
		"hero":
			deco["heart"] = true
		"smith":
			deco["anvil"] = true
		"garden":
			deco["sunflower"] = r.randf() < 0.6
		"alien":
			deco["lights"] = true
		"stars":
			deco["stars"] = true
	# Садик — с той стороны, где ему просторнее; справа — за местом хозяина.
	if garden_cells > 0:
		var side: int = -1 if r.randf() < 0.5 else 1
		var g0: int = -1 - garden_cells if side < 0 else body_cols + 2
		var g1: int = g0 + garden_cells
		garden = {"side": side, "c0": g0, "c1": g1, "fence": r.randf() < 0.75,
				"bush": "bush", "bush_c": g1 - 1 if side < 0 else g0,
				"tree": "", "tree_c": 0, "tulips": r.randi_range(2, 5), "tulip_seed": r.randi()}
		if r.randf() < (1.0 if kind == "garden" else 0.75):
			garden["tree"] = "apple" if r.randf() < 0.55 else "sakura"
			garden["tree_c"] = g0 if side < 0 else g1 - 1
			if garden_cells <= 3:
				garden["bush"] = ""
	# Большой куст с цветами (как на рисунке) — у стены без садика.
	var bush_side: int = 0
	if kind == "hero":
		bush_side = -1
	elif r.randf() < 0.5:
		bush_side = 1 if r.randf() < 0.5 else -1
	if not garden.is_empty() and bush_side == int(garden["side"]):
		bush_side = -bush_side
	if bush_side > 0:
		bush_side = 0 if not garden.is_empty() and int(garden["side"]) > 0 else bush_side
	deco["bigbush"] = bush_side
	_bake()


## Крыша верхнего блока по профессии.
func _pick_roof(kind: String, r: RandomNumberGenerator) -> String:
	match kind:
		"hero":
			return "gable"
		"alien":
			return "dome"
		"stars":
			return "obs"
		"smith":
			return ["flat", "gable", "shed_l", "shed_r"][r.randi_range(0, 3)]
		"elder":
			return "steep" if r.randf() < 0.6 else "gable"
	return ["gable", "gable", "steep", "shed_l", "shed_r"][r.randi_range(0, 4)]


## n слотов из списка, по порядку слева направо.
func _pick_slots(slots: Array, n: int, r: RandomNumberGenerator) -> Array:
	var pool: Array = slots.duplicate()
	var out: Array = []
	while out.size() < n and not pool.is_empty():
		out.append(pool.pop_at(r.randi_range(0, pool.size() - 1)))
	out.sort()
	return out


## Палитра дома: цвета профессии, крыша — один из вариантов, стена чуть светлее
## или темнее. Дом героя — ровно как на рисунке.
func _palette(st: Dictionary, r: RandomNumberGenerator, kind: String) -> Dictionary:
	var p: Dictionary = st.duplicate()
	var roofs: Array = st.get("roofs", [st["roof"]])
	var roof: Color = roofs[r.randi_range(0, roofs.size() - 1)]
	p["roof"] = roof
	p["roof_line"] = roof.darkened(0.18)
	if kind != "hero":
		var k: float = r.randf_range(-0.07, 0.07)
		p["wall"] = (st["wall"] as Color).lightened(k) if k > 0.0 else (st["wall"] as Color).darkened(-k)
	return p


# ------------------------------------------------------------------ ГЕОМЕТРИЯ

## Прямоугольник блока в px.
func _rect(p: Dictionary) -> Rect2:
	var x0: float = float(p["c0"]) * C
	var x1: float = float(p["c1"]) * C
	var y0: float = -float(p["r1"]) * C
	var y1: float = -float(p["r0"]) * C
	return Rect2(x0, y0, x1 - x0, y1 - y0)


## Линия крыши блока над x (верх стены с фронтоном).
func _roof_y(p: Dictionary, x: float) -> float:
	var rc: Rect2 = _rect(p)
	var rise: float = float(p["rise"])
	var f: float = clampf((x - rc.position.x) / maxf(rc.size.x, 1.0), 0.0, 1.0)
	match String(p["roof"]):
		"gable", "steep":
			return rc.position.y - rise * (1.0 - absf(f - 0.5) * 2.0)
		"shed_l":
			return rc.position.y - rise * (1.0 - f)
		"shed_r":
			return rc.position.y - rise * f
	return rc.position.y


## Стена блока с фронтоном — многоугольник.
func _wall_poly(p: Dictionary) -> PackedVector2Array:
	var rc: Rect2 = _rect(p)
	var x0: float = rc.position.x
	var x1: float = rc.end.x
	var y0: float = rc.position.y
	var y1: float = rc.end.y
	var rise: float = float(p["rise"])
	match String(p["roof"]):
		"gable", "steep":
			return PackedVector2Array([Vector2(x0, y1), Vector2(x0, y0), Vector2((x0 + x1) * 0.5, y0 - rise),
					Vector2(x1, y0), Vector2(x1, y1)])
		"shed_l":
			return PackedVector2Array([Vector2(x0, y1), Vector2(x0, y0 - rise), Vector2(x1, y0), Vector2(x1, y1)])
		"shed_r":
			return PackedVector2Array([Vector2(x0, y1), Vector2(x0, y0), Vector2(x1, y0 - rise), Vector2(x1, y1)])
	return PackedVector2Array([Vector2(x0, y1), Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1)])


## Кирпичные штрихи и угловые камни — один раз, а не каждый кадр.
func _bake() -> void:
	_brick_pts = PackedVector2Array()
	_quoins.clear()
	if String(s()["arch"]) == "burrow":
		return
	for p in parts:
		var poly: PackedVector2Array = _wall_poly(p)
		var inner_list: Array = Geometry2D.offset_polygon(poly, -3.0)
		if inner_list.is_empty():
			continue
		var inner: PackedVector2Array = inner_list[0]
		var rc: Rect2 = _rect(p)
		var top: float = rc.position.y - float(p["rise"])
		var row: int = 0
		var y: float = top + 6.0
		while y < rc.end.y - 3.0:
			var x: float = rc.position.x + 3.0 + (8.0 if row % 2 == 1 else 0.0)
			while x < rc.end.x - 12.0:
				if Geometry2D.is_point_in_polygon(Vector2(x, y), inner) \
						and Geometry2D.is_point_in_polygon(Vector2(x + 12.0, y), inner):
					_brick_pts.append(Vector2(x, y + 0.5))
					_brick_pts.append(Vector2(x + 12.0, y + 0.5))
					if (row + int(x)) % 3 != 0 and Geometry2D.is_point_in_polygon(Vector2(x + 13.0, y - 4.0), inner):
						_brick_pts.append(Vector2(x + 13.5, y - 4.0))
						_brick_pts.append(Vector2(x + 13.5, y + 1.0))
				x += 18.0
			y += 7.0
			row += 1
		# Угловые камни — блоки по краям стены через ряд.
		var qy: float = rc.end.y - 8.0
		var k: int = 0
		while qy > rc.position.y + 2.0:
			var qw: float = 7.0 if k % 2 == 0 else 5.0
			_quoins.append(Rect2(rc.position.x + 1.0, qy, qw, 7.0))
			_quoins.append(Rect2(rc.end.x - 1.0 - qw, qy, qw, 7.0))
			qy -= 8.0
			k += 1
	if not chimney.is_empty():
		var cx: float = float(chimney["x"])
		var cw: float = float(chimney["w"])
		var y: float = float(chimney["top"]) + 7.0
		var row: int = 0
		while y < float(chimney["base"]) - 10.0:
			var x0: float = cx + 2.0 + (4.0 if row % 2 == 1 else 0.0)
			_brick_pts.append(Vector2(x0, y))
			_brick_pts.append(Vector2(minf(x0 + 9.0, cx + cw - 2.0), y))
			y += 7.0
			row += 1


func _draw() -> void:
	var st: Dictionary = pal if not pal.is_empty() else s()
	if inside:
		if _tex_in == null:
			_bake_inside(st)
		draw_texture(_tex_in, _tex_in_at)
		return
	if _tex_out == null:
		_bake_outside(st)
	draw_texture(_tex_out, _tex_out_at)
	cv = PixelCanvas.live(self)
	_draw_live(st)


## Фасад — один раз в пиксельную картинку (1 пиксель = 1 px мира, как тайлы).
func _bake_outside(st: Dictionary) -> void:
	cv = PixelCanvas.baked(_bounds())
	_draw_outside(st)
	_tex_out = cv.texture()
	_tex_out_at = cv.top_left()


## Комната внутри — тоже пиксельной картинкой, от левой стены основного блока.
func _bake_inside(st: Dictionary) -> void:
	var w: float = room_x().y - room_x().x
	var h: float = float(H_TILES) * T
	var shift: float = float(main_c0) * C
	cv = PixelCanvas.baked(Rect2(-4.0, -h - T * 0.5 - 4.0, w + 8.0, h + T * 0.5 + 8.0))
	_draw_room(st, w, h, door_x() - shift)
	_tex_in = cv.texture()
	_tex_in_at = cv.top_left() + Vector2(shift, 0.0)


## Габарит фасада со всем, что торчит: свесы, труба, купол, антенны, сад, куст.
func _bounds() -> Rect2:
	if String(s()["arch"]) == "burrow":
		return Rect2(-28.0, -96.0, wall_w() + 56.0, 100.0)
	var fp: Vector2i = footprint()
	var top: float = -60.0
	for p in parts:
		var pw: float = float(int(p["c1"]) - int(p["c0"])) * C
		var ptop: float = -float(p["r1"]) * C - float(p["rise"]) - 24.0
		if String(p["roof"]) in ["dome", "obs"]:
			ptop = -float(p["r1"]) * C - pw * 0.5 - 30.0
		top = minf(top, ptop)
	if not chimney.is_empty():
		top = minf(top, float(chimney["top"]) - 12.0)
	var x0: float = float(fp.x - 1) * C - 8.0
	var x1: float = float(fp.y + 1) * C + 8.0
	return Rect2(x0, floorf(top), x1 - x0, 6.0 - floorf(top))


## Что шевелится: дымок, мерцание окон, огоньки капсулы — поверх картинки, тоже
## по пикселям.
func _draw_live(st: Dictionary) -> void:
	if String(st["arch"]) == "burrow":
		return
	if not chimney.is_empty():
		_smoke(Vector2(float(chimney["x"]) + float(chimney["w"]) * 0.5, float(chimney["top"]) - 3.0),
				float(chimney["smoke"]))
	var glow: float = 0.55 + 0.45 * sin(_t * 2.0)
	for w in windows:
		if String(w[1]) != "sq":
			continue
		var at: Vector2 = w[0]
		var sz: float = float(w[2])
		for o in [Vector2(4.0, 3.0), Vector2(sz * 0.5 + 3.0, 3.0), Vector2(4.0, sz * 0.5 + 2.0),
				Vector2(sz * 0.5 + 3.0, sz * 0.5 + 2.0)]:
			cv.draw_rect(Rect2((at + o).round(), Vector2(3.0, 6.0)), Color(1.0, 1.0, 0.86, glow))
	if bool(deco.get("lights", false)):
		var blink: bool = fmod(_t, 1.2) < 0.6
		var n: int = int(wall_w() / 20.0)
		for k in n:
			var lc: Color = Color("#FFF200") if blink == (k % 2 == 0) else Color("#FF7A5A")
			cv.draw_rect(Rect2(8.0 + float(k) * 20.0, -6.0, 4.0, 3.0), lc)


# ------------------------------------------------------------------ СНАРУЖИ

func _draw_outside(st: Dictionary) -> void:
	if String(st["arch"]) == "burrow":
		_draw_burrow(st)
		return
	_draw_garden(st)
	if int(deco.get("bigbush", 0)) < 0:
		_big_bush(Vector2(-4.0, 0.0), st)
	if not chimney.is_empty():
		_draw_chimney(st)
	for p in parts:
		if String(p["roof"]) in ["dome", "obs"]:
			_draw_dome_roof(p, st)
		_poly(_wall_poly(p), st["wall"])
		_draw_band_roof(p, st)
	if not _brick_pts.is_empty():
		cv.draw_multiline(_brick_pts, st["line"], 1.0)
	for q in _quoins:
		cv.draw_rect(q, (st["line"] as Color).lightened(0.15))
	for p in parts:
		_poly_outline(_wall_poly(p))
	# Крыши поверх стен ещё раз — их полоса лежит на верхушке стены.
	for p in parts:
		_draw_band_roof(p, st)
	for b in flower_boxes:
		_flower_box(b[0], float(b[1]))
	for w in windows:
		if String(w[1]) == "round":
			_round_window(w[0], float(w[2]))
		else:
			_window(w[0], float(w[2]))
	if bool(deco.get("heart", false)):
		_heart(Vector2(door_left + DOOR_W * 0.5, -56.0))
	if bool(deco.get("anvil", false)):
		var ax: float = door_left + DOOR_W + 14.0
		if ax > float(main_c1) * C - 12.0:
			ax = door_left - 14.0
		_anvil_sign(Vector2(ax, -40.0))
	if bool(deco.get("stars", false)):
		var h1: float = float(FLOOR1_ROWS) * C
		for sp in [Vector2(10.0, -h1 + 8.0), Vector2(wall_w() - 14.0, -h1 + 22.0), Vector2(wall_w() * 0.3, -20.0)]:
			_star(sp, 2.0, Color("#FFE7A0"))
	_door(Vector2(door_left, 0.0), door_h, st["door"])
	if bool(deco.get("sunflower", false)):
		_sunflower(Vector2(wall_w() + 8.0, 0.0))
	if int(deco.get("bigbush", 0)) > 0:
		_big_bush(Vector2(wall_w() + 6.0, 0.0), st)


## Контур рисунка: заливка многоугольника и чёрная линия 2 px по краю.
func _poly(pts: PackedVector2Array, fill: Color) -> void:
	cv.draw_colored_polygon(pts, fill)
	_poly_outline(pts)


func _poly_outline(pts: PackedVector2Array) -> void:
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	cv.draw_polyline(closed, OUT, 2.0)


## Кирпич штрихами в прямоугольнике (нора).
func _bricks(x0: float, x1: float, y0: float, y1: float, col: Color) -> void:
	var row: int = 0
	var y: float = y0 + 6.0
	while y < y1 - 3.0:
		var x: float = x0 + 3.0 + (8.0 if row % 2 == 1 else 0.0)
		while x < x1 - 12.0:
			cv.draw_rect(Rect2(x, y, 12.0, 1.0), col)
			if (row + int(x)) % 3 != 0:
				cv.draw_rect(Rect2(x + 13.0, y - 4.0, 1.0, 5.0), col)
			x += 18.0
		y += 7.0
		row += 1


## Высокая кирпичная труба на скате: шапка цвета крыши.
func _draw_chimney(st: Dictionary) -> void:
	var x: float = float(chimney["x"])
	var w: float = float(chimney["w"])
	var top: float = float(chimney["top"])
	var base: float = float(chimney["base"])
	_poly(PackedVector2Array([Vector2(x, top), Vector2(x + w, top - 1.0), Vector2(x + w + 1.0, base),
			Vector2(x + 1.0, base)]), st["wall"])
	_poly(PackedVector2Array([Vector2(x - 3.0, top - 5.0), Vector2(x + w + 3.0, top - 6.0),
			Vector2(x + w + 3.0, top + 1.0), Vector2(x - 3.0, top + 1.0)]), st["roof"])


## Крыша толстой полосой со свесами (двускатная, крутая, односкатная), плоская с
## зубцами или карниз между этажами.
func _draw_band_roof(p: Dictionary, st: Dictionary) -> void:
	var rc: Rect2 = _rect(p)
	var x0: float = rc.position.x
	var x1: float = rc.end.x
	var y0: float = rc.position.y
	var rise: float = float(p["rise"])
	var ovl: float = float(p["ov_l"])
	var ovr: float = float(p["ov_r"])
	var roof: String = String(p["roof"])
	var th: float = 16.0
	match roof:
		"gable", "steep", "shed_l", "shed_r":
			var line: PackedVector2Array
			var mid: float = (x0 + x1) * 0.5
			if roof == "gable" or roof == "steep":
				var k: float = rise / maxf(mid - x0, 1.0)
				line = PackedVector2Array([Vector2(x0 - ovl, y0 + ovl * k), Vector2(mid, y0 - rise),
						Vector2(x1 + ovr, y0 + ovr * k)])
			elif roof == "shed_l":
				var k2: float = rise / maxf(x1 - x0, 1.0)
				line = PackedVector2Array([Vector2(x0 - ovl, y0 - rise - ovl * k2), Vector2(x1 + ovr, y0 + ovr * k2)])
			else:
				var k3: float = rise / maxf(x1 - x0, 1.0)
				line = PackedVector2Array([Vector2(x0 - ovl, y0 + ovl * k3), Vector2(x1 + ovr, y0 - rise - ovr * k3)])
			var band: PackedVector2Array = PackedVector2Array()
			for pt in line:
				band.append(pt + Vector2(0.0, -th * 0.4))
			for i in range(line.size() - 1, -1, -1):
				band.append(line[i] + Vector2(0.0, th * 0.6))
			_poly(band, st["roof"])
			for i in line.size() - 1:
				var a: Vector2 = line[i]
				var b: Vector2 = line[i + 1]
				var n: int = int(a.distance_to(b) / 11.0)
				var dir: Vector2 = (b - a).normalized()
				for j in range(1, n):
					var q: Vector2 = a.lerp(b, float(j) / float(n)) + Vector2(0.0, th * 0.1)
					cv.draw_line(q, q + dir * 5.0 + Vector2(0.0, -4.0), st["roof_line"], 1.0)
		"flat":
			_poly(PackedVector2Array([Vector2(x0 - ovl * 0.5, y0 - 9.0), Vector2(x1 + ovr * 0.5, y0 - 9.0),
					Vector2(x1 + ovr * 0.5, y0 + 4.0), Vector2(x0 - ovl * 0.5, y0 + 4.0)]), st["roof"])
			if bool(p.get("crenel", false)):
				var x: float = x0 - ovl * 0.5 + 2.0
				while x + 9.0 < x1 + ovr * 0.5:
					_poly(PackedVector2Array([Vector2(x, y0 - 16.0), Vector2(x + 9.0, y0 - 16.0),
							Vector2(x + 9.0, y0 - 9.0), Vector2(x, y0 - 9.0)]), st["roof"])
					x += 16.0
		"ledge":
			_poly(PackedVector2Array([Vector2(x0 - 8.0, y0 - 3.0), Vector2(x1 + 8.0, y0 - 3.0),
					Vector2(x1 + 8.0, y0 + 6.0), Vector2(x0 - 8.0, y0 + 6.0)]), st["roof"])


## Стеклянный купол Зелёнчика с антеннами или обсерватория звездочёта.
func _draw_dome_roof(p: Dictionary, st: Dictionary) -> void:
	var rc: Rect2 = _rect(p)
	var c: Vector2 = Vector2(rc.position.x + rc.size.x * 0.5, rc.position.y + 2.0)
	var rad: float = rc.size.x * 0.5 - 4.0
	if String(p["roof"]) == "obs":
		cv.draw_circle(c, rad + 2.0, OUT)
		cv.draw_circle(c, rad, st["roof"])
		cv.draw_line(c + Vector2(-rad * 0.4, -6.0), c + Vector2(-rad * 0.16, -rad * 0.75), st["roof_line"], 2.0)
		cv.draw_line(c + Vector2(rad * 0.4, -6.0), c + Vector2(rad * 0.16, -rad * 0.75), st["roof_line"], 2.0)
		cv.draw_rect(Rect2(c.x - 4.0, c.y - rad, 8.0, rad * 0.6), OUT)
		var tip: Vector2 = c + Vector2(rad * 0.5, -rad - 10.0)
		cv.draw_line(c + Vector2(0.0, -rad * 0.6), tip, OUT, 6.0)
		cv.draw_line(c + Vector2(0.0, -rad * 0.6), tip, Color("#E3DDCD"), 3.0)
		return
	for side in [-1.0, 1.0]:
		var base: Vector2 = c + Vector2(side * rad * 0.35, -rad * 0.9)
		var tip2: Vector2 = base + Vector2(side * 6.0, -14.0)
		cv.draw_line(base, tip2, OUT, 2.0)
		cv.draw_circle(tip2, 4.0, OUT)
		cv.draw_circle(tip2, 3.0, Color("#7AD85A"))
	cv.draw_circle(c, rad + 2.0, OUT)
	cv.draw_circle(c, rad, (st["roof"] as Color))
	cv.draw_arc(c, rad * 0.7, PI * 1.15, PI * 1.45, 8, Color(1.0, 1.0, 1.0, 0.7), 2.0)


## Садик у дома: заборчик и тюльпаны (куст и дерево — настоящие Plant мира).
func _draw_garden(st: Dictionary) -> void:
	if garden.is_empty():
		return
	var x0: float = float(garden["c0"]) * C
	var x1: float = float(garden["c1"]) * C
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int(garden["tulip_seed"])
	for k in int(garden["tulips"]):
		var tx: float = r.randf_range(x0 + 4.0, x1 - 4.0)
		var th: float = r.randf_range(6.0, 11.0)
		cv.draw_line(Vector2(tx, 0.0), Vector2(tx, -th), Color("#3E8E3A"), 1.0)
		var tc: Color = [Color("#ED1C24"), Color("#FFD84A"), Color("#FF8AC0"), Color("#B07AE0")][r.randi_range(0, 3)]
		cv.draw_rect(Rect2(tx - 2.0, -th - 3.0, 4.0, 4.0), OUT)
		cv.draw_rect(Rect2(tx - 1.5, -th - 2.5, 3.0, 3.0), tc)
	if bool(garden["fence"]):
		var fc: Color = Color("#FFF6EE")
		cv.draw_rect(Rect2(x0, -9.0, x1 - x0, 2.0), OUT)
		var x: float = x0 + 1.0
		while x < x1 - 2.0:
			_poly(PackedVector2Array([Vector2(x, 0.0), Vector2(x, -10.0), Vector2(x + 2.0, -13.0),
					Vector2(x + 4.0, -10.0), Vector2(x + 4.0, 0.0)]), fc)
			x += 8.0


func _flower_box(at: Vector2, w: float) -> void:
	cv.draw_rect(Rect2(at, Vector2(w, 7.0)), OUT)
	cv.draw_rect(Rect2(at + Vector2(1.0, 1.0), Vector2(w - 2.0, 5.0)), Color("#B8705A"))
	var cols: Array = [Color("#ED1C24"), Color("#FFD84A"), Color("#FF8AC0")]
	var n: int = int(w / 6.0)
	for k in n:
		cv.draw_rect(Rect2(at + Vector2(3.0 + float(k) * 6.0, -3.0), Vector2(3.0, 3.0)), cols[k % 3])


func _window(at: Vector2, s: float) -> void:
	var r: Rect2 = Rect2(at, Vector2(s, s))
	cv.draw_rect(r.grow(2.0), OUT)
	cv.draw_rect(r, WINDOW)
	# Блики — живые, мерцают поверх картинки (_draw_live).
	cv.draw_rect(Rect2(at.x + s * 0.5 - 1.0, at.y, 2.0, s), OUT)
	cv.draw_rect(Rect2(at.x, at.y + s * 0.5 - 1.0, s, 2.0), OUT)


func _round_window(c: Vector2, r: float) -> void:
	cv.draw_circle(c, r + 2.0, OUT)
	cv.draw_circle(c, r, WINDOW)
	cv.draw_rect(Rect2(c.x - 1.0, c.y - r, 2.0, r * 2.0), OUT)
	cv.draw_rect(Rect2(c.x - r, c.y - 1.0, r * 2.0, 2.0), OUT)
	cv.draw_rect(Rect2(c + Vector2(-r * 0.6, -r * 0.6), Vector2(2.0, 4.0)), Color(1.0, 1.0, 0.86))


## Высокая дверь чуть наискось, белая ручка-треугольник с контуром.
func _door(at: Vector2, h: float, col: Color) -> void:
	_poly(PackedVector2Array([at, at + Vector2(1.0, -h), at + Vector2(21.0, -h - 1.0), at + Vector2(23.0, 0.0)]), col)
	var k: Vector2 = at + Vector2(15.0, -h * 0.48)
	_poly(PackedVector2Array([k, k + Vector2(5.0, 0.0), k + Vector2(2.5, 4.0)]), Color.WHITE)


## Большой куст с цветами — по рисунку: кругляши с контуром, много цветков.
func _big_bush(at: Vector2, st: Dictionary) -> void:
	var blobs: Array = [[-10.0, -11.0, 12.0], [0.0, -22.0, 12.0], [7.0, -9.0, 10.0], [-10.0, -28.0, 9.0], [2.0, -36.0, 7.0]]
	for b in blobs:
		cv.draw_circle(at + Vector2(b[0], b[1]), b[2] + 2.0, OUT)
	for b in blobs:
		cv.draw_circle(at + Vector2(b[0], b[1]), b[2], st["bush"])
	cv.draw_circle(at + Vector2(-4.0, -7.0), 6.0, (st["bush"] as Color).darkened(0.12))
	var spots: Array = [Vector2(-16, -14), Vector2(-6, -26), Vector2(4, -18), Vector2(-12, -32), Vector2(8, -8),
			Vector2(-2, -10), Vector2(2, -34), Vector2(-14, -22), Vector2(6, -27), Vector2(-8, -4)]
	for p in spots:
		cv.draw_rect(Rect2(at + Vector2(p.x, p.y), Vector2(3.0, 3.0)), st["flower"])


func _heart(c: Vector2) -> void:
	cv.draw_circle(c + Vector2(-2.0, 0.0), 2.5, Color("#ED1C24"))
	cv.draw_circle(c + Vector2(2.0, 0.0), 2.5, Color("#ED1C24"))
	cv.draw_colored_polygon(PackedVector2Array([c + Vector2(-4.5, 1.0), c + Vector2(4.5, 1.0), c + Vector2(0.0, 6.0)]), Color("#ED1C24"))


func _anvil_sign(c: Vector2) -> void:
	cv.draw_rect(Rect2(c.x - 9.0, c.y - 7.0, 18.0, 12.0), OUT)
	cv.draw_rect(Rect2(c.x - 8.0, c.y - 6.0, 16.0, 10.0), Color("#F2E6CC"))
	cv.draw_rect(Rect2(c.x - 5.0, c.y - 3.0, 10.0, 2.0), OUT)
	cv.draw_rect(Rect2(c.x - 2.0, c.y - 1.0, 4.0, 3.0), OUT)


func _sunflower(at: Vector2) -> void:
	cv.draw_line(at, at + Vector2(0.0, -34.0), OUT, 3.0)
	cv.draw_line(at, at + Vector2(0.0, -34.0), Color("#5CB88A"), 1.0)
	var c: Vector2 = at + Vector2(0.0, -38.0)
	for k in 8:
		var a: float = TAU * float(k) / 8.0
		cv.draw_circle(c + Vector2(cos(a), sin(a)) * 6.0, 3.5, Color("#FFD84A"))
	cv.draw_circle(c, 4.0, Color("#8E623E"))


## Нора разведчика: каменная арка с контуром, круглая дверь, фонарь, кристаллы.
func _draw_burrow(st: Dictionary) -> void:
	var w: float = float(st["w"])
	_poly(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.0, -50.0), Vector2(16.0, -72.0), Vector2(w - 16.0, -72.0),
			Vector2(w, -50.0), Vector2(w, 0.0)]), st["wall"])
	_bricks(0.0, w, -70.0, 0.0, st["line"])
	var dc: Vector2 = Vector2(door_x() + 11.0, -18.0)
	cv.draw_circle(dc, 17.0, OUT)
	cv.draw_circle(dc, 15.0, st["door"])
	cv.draw_rect(Rect2(dc.x - 15.0, dc.y, 30.0, 18.0), st["door"])
	cv.draw_rect(Rect2(dc.x - 17.0, dc.y, 2.0, 18.0), OUT)
	cv.draw_rect(Rect2(dc.x + 15.0, dc.y, 2.0, 18.0), OUT)
	cv.draw_rect(Rect2(dc.x + 7.0, dc.y + 2.0, 4.0, 4.0), Color("#E3B341"))
	_window(Vector2(14.0, -52.0), 22.0)
	var lamp: Vector2 = Vector2(w * 0.5 - 6.0, -44.0)
	cv.draw_line(lamp + Vector2(0.0, -10.0), lamp, OUT, 1.0)
	cv.draw_circle(lamp, 6.0 + 0.6 * sin(_t * 4.0), Color(1.0, 0.9, 0.5, 0.35))
	cv.draw_circle(lamp, 3.0, WINDOW)
	for p in [Vector2(10.0, 0.0), Vector2(20.0, 0.0)]:
		_crystal(p, st["flower"])


# ------------------------------------------------------------------ ВНУТРИ

func _draw_room(st: Dictionary, w: float, h: float, dx: float) -> void:
	# Комната: обои светлее стены, пол из досок, плинтус; дверь там же, где снаружи.
	var room: Rect2 = Rect2(0.0, -h - T * 0.5, w, h + T * 0.5)
	cv.draw_rect(room.grow(2.0), OUT)
	cv.draw_rect(room, (st["wall"] as Color).lightened(0.35))
	for k in int(w / 8.0):
		cv.draw_rect(Rect2(float(k) * 8.0 + 3.0, room.position.y + 2.0, 1.0, room.size.y - 6.0),
				(st["wall"] as Color).lightened(0.2))
	cv.draw_rect(Rect2(0.0, -4.0, w, 4.0), Color("#B08258"))
	cv.draw_rect(Rect2(0.0, -4.0, w, 1.0), Color("#8E623E"))
	var door: Rect2 = Rect2(dx, -46.0, 22.0, 46.0)
	cv.draw_rect(door.grow(1.0), OUT)
	cv.draw_rect(door, (st["door"] as Color).darkened(0.1))
	cv.draw_rect(Rect2(door.position.x + 4.0, door.position.y + 4.0, 14.0, 9.0), WINDOW)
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
		cv.draw_circle(p, 2.5 + ph * 3.0, Color(0.95, 0.92, 0.95, 0.55 * (1.0 - ph)))


func _star(c: Vector2, r: float, col: Color) -> void:
	cv.draw_rect(Rect2(c.x - r, c.y - 0.5, r * 2.0 + 1.0, 1.0), col)
	cv.draw_rect(Rect2(c.x - 0.5, c.y - r, 1.0, r * 2.0 + 1.0), col)


func _crystal(at: Vector2, col: Color) -> void:
	cv.draw_colored_polygon(PackedVector2Array([at + Vector2(-3.0, 0.0), at + Vector2(0.0, -9.0), at + Vector2(3.0, 0.0)]), OUT)
	cv.draw_colored_polygon(PackedVector2Array([at + Vector2(-2.0, -1.0), at + Vector2(0.0, -7.0), at + Vector2(2.0, -1.0)]), col)


func _bed(at: Vector2, st: Dictionary) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 7.0, 22.0, 7.0), OUT)
	cv.draw_rect(Rect2(at.x, at.y - 6.0, 20.0, 5.0), (st["roof"] as Color))
	cv.draw_rect(Rect2(at.x + 2.0, at.y - 8.0, 6.0, 3.0), Color("#FFFCF6"))


func _bowl(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 4.0, 12.0, 4.0), OUT)
	cv.draw_rect(Rect2(at.x, at.y - 3.0, 10.0, 3.0), Color("#5CA8E8"))
	cv.draw_rect(Rect2(at.x + 2.0, at.y - 5.0, 6.0, 2.0), Color("#F09A4A"))


func _rocking_chair(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x, at.y - 18.0, 3.0, 14.0), Color("#8E623E"))
	cv.draw_rect(Rect2(at.x, at.y - 8.0, 12.0, 3.0), Color("#8E623E"))
	cv.draw_line(at + Vector2(-2.0, -1.0), at + Vector2(14.0, -1.0), Color("#6A4030"), 2.0)


func _yarn(at: Vector2, col: Color) -> void:
	cv.draw_circle(at, 4.0, OUT)
	cv.draw_circle(at, 3.0, col)
	cv.draw_line(at + Vector2(3.0, 2.0), at + Vector2(9.0, 3.0), col, 1.0)


func _picture(at: Vector2, col: Color) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 1.0, 16.0, 12.0), Color("#8E623E"))
	cv.draw_rect(Rect2(at.x + 1.0, at.y + 1.0, 12.0, 8.0), col)
	cv.draw_rect(Rect2(at.x + 4.0, at.y + 4.0, 4.0, 3.0), Color("#FFFCF6"))


func _anvil(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x, at.y - 10.0, 14.0, 4.0), Color("#5E6B78"))
	cv.draw_rect(Rect2(at.x + 4.0, at.y - 6.0, 6.0, 6.0), Color("#4A5560"))
	cv.draw_rect(Rect2(at.x - 3.0, at.y - 10.0, 4.0, 2.0), Color("#5E6B78"))


func _forge(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 15.0, 18.0, 15.0), OUT)
	cv.draw_rect(Rect2(at.x, at.y - 14.0, 16.0, 14.0), Color("#8E4A3A"))
	var fl: float = 0.5 + 0.5 * sin(_t * 9.0)
	cv.draw_rect(Rect2(at.x + 4.0, at.y - 8.0, 8.0, 6.0), Color(1.0, 0.55 + 0.3 * fl, 0.2))


func _tools_on_wall(at: Vector2) -> void:
	cv.draw_line(at, at + Vector2(0.0, 12.0), Color("#8E623E"), 2.0)
	cv.draw_rect(Rect2(at.x - 3.0, at.y - 1.0, 7.0, 3.0), Color("#5E6B78"))
	cv.draw_line(at + Vector2(10.0, 0.0), at + Vector2(10.0, 12.0), Color("#8E623E"), 2.0)
	cv.draw_rect(Rect2(at.x + 8.0, at.y + 10.0, 5.0, 3.0), Color("#5E6B78"))


func _chest_box(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 11.0, 16.0, 11.0), OUT)
	cv.draw_rect(Rect2(at.x, at.y - 10.0, 14.0, 10.0), Color("#B08258"))
	cv.draw_rect(Rect2(at.x, at.y - 6.0, 14.0, 1.0), Color("#6A4030"))
	cv.draw_rect(Rect2(at.x + 6.0, at.y - 7.0, 2.0, 3.0), Color("#E3B341"))


func _pot(at: Vector2, flower: Color) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 6.0, 9.0, 6.0), Color("#B8705A"))
	cv.draw_line(at + Vector2(3.5, -6.0), at + Vector2(3.5, -13.0), Color("#5CB88A"), 1.0)
	cv.draw_circle(at + Vector2(3.5, -14.0), 2.5, flower)


func _watering_can(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x, at.y - 7.0, 8.0, 7.0), Color("#5E9AC8"))
	cv.draw_line(at + Vector2(8.0, -5.0), at + Vector2(13.0, -9.0), Color("#5E9AC8"), 2.0)


func _console(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 13.0, 30.0, 13.0), OUT)
	cv.draw_rect(Rect2(at.x, at.y - 12.0, 28.0, 12.0), Color("#22B14C"))
	for k in 4:
		var on: bool = fmod(_t * 2.0 + float(k) * 0.7, 2.0) < 1.0
		cv.draw_rect(Rect2(at.x + 3.0 + float(k) * 6.0, at.y - 9.0, 3.0, 3.0), Color("#FFF200") if on else Color("#8CF0E0"))


func _map_on_wall(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 1.0, 26.0, 16.0), Color("#8E623E"))
	cv.draw_rect(Rect2(at.x, at.y, 24.0, 14.0), Color("#F2E6CC"))
	cv.draw_line(at + Vector2(3.0, 10.0), at + Vector2(10.0, 4.0), Color("#D84A5A"), 1.0)
	cv.draw_line(at + Vector2(10.0, 4.0), at + Vector2(20.0, 9.0), Color("#D84A5A"), 1.0)
	cv.draw_rect(Rect2(at.x + 19.0, at.y + 8.0, 3.0, 3.0), Color("#D84A5A"))


func _backpack(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 11.0, 11.0, 11.0), OUT)
	cv.draw_rect(Rect2(at.x, at.y - 10.0, 9.0, 10.0), Color("#8E623E"))
	cv.draw_rect(Rect2(at.x, at.y - 10.0, 9.0, 3.0), Color("#B08258"))


func _telescope(at: Vector2) -> void:
	cv.draw_line(at, at + Vector2(-5.0, -12.0), Color("#5E6B78"), 2.0)
	cv.draw_line(at, at + Vector2(5.0, -12.0), Color("#5E6B78"), 2.0)
	cv.draw_line(at + Vector2(-6.0, -12.0), at + Vector2(14.0, -24.0), Color("#E3DDCD"), 4.0)
