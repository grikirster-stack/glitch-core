class_name VillageHouse
extends Node2D
## Домик Мурграда в стиле рисунка ребёнка (docs/cats.md): толстый чёрный контур,
## кирпич штрихами, крыша толстой полосой со свесами, высокая труба с дымком, окно
## 2×2 с жёлтым светом и крестом рамы, высокая дверь с белой ручкой, большой куст.
## На Лугу, в Снегу и в Горах дома жителей и героя — срубы по новому рисунку детей
## (cabin(): брёвна, арочные окна, плющ летом, снег, сосульки и снеговик зимой).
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
	# Город котиков (Biomes.CITY): домики горожан трёх окрасок и пекарня. owner -2 —
	# горожанин (в гости), -3 — пекарня (печь: вишнёвый пирог).
	{"owner": TOWN, "kind": "town", "arch": "house", "w": 96,
		"wall": Color("#F2E2C4"), "line": Color("#D8B88E"), "roof": Color("#5E8EC8"), "roof_line": Color("#4A6EA0"),
		"door": Color("#4A6EA0"), "bush": Color("#8CC24A"), "flower": Color("#F07AA8"),
		"roofs": [Color("#5E8EC8"), Color("#D86A5A"), Color("#6CC494")]},
	{"owner": TOWN, "kind": "town", "arch": "house", "w": 96,
		"wall": Color("#C8E0F0"), "line": Color("#94B8D4"), "roof": Color("#E8A050"), "roof_line": Color("#C07A30"),
		"door": Color("#C07A30"), "bush": Color("#7ACB3A"), "flower": Color("#FFD84A"),
		"roofs": [Color("#E8A050"), Color("#A88CCB"), Color("#8E4A3A")]},
	{"owner": TOWN, "kind": "town", "arch": "house", "w": 112,
		"wall": Color("#F4C8C8"), "line": Color("#D89A9A"), "roof": Color("#8E5A7A"), "roof_line": Color("#6A3E5A"),
		"door": Color("#6A3E5A"), "bush": Color("#9ED36A"), "flower": Color("#FFFFFF"),
		"roofs": [Color("#8E5A7A"), Color("#5E6B78"), Color("#6CC494")]},
	{"owner": BAKERY, "kind": "bakery", "arch": "house", "w": 112,
		"wall": Color("#F6E6C0"), "line": Color("#D8B878"), "roof": Color("#C0603A"), "roof_line": Color("#984428"),
		"door": Color("#8E5A34"), "bush": Color("#8CC24A"), "flower": Color("#E0483E"),
		"roofs": [Color("#C0603A")]},
]
## Хозяин дома: горожанин Города котиков и пекарня (не житель Мурграда).
const TOWN: int = -2
const BAKERY: int = -3
## Стили домиков Города: горожане и пекарня (индексы в STYLES).
const TOWN_STYLES: Array = [7, 8, 9]
const BAKERY_STYLE: int = 10

## Домики по краю (Village.biome) — снаружи и внутри одно и то же (HouseInterior):
##   snow — бревенчатая изба: стены из брёвен, снег на крыше, сосульки, сугробы у стен,
##          иней на окнах; внутри — печка и шкура на полу;
##   mountains — каменное шале: стены из камня, крыши сланцевые, у стены поленница;
##          внутри — стойка с кирками горняков и печка;
##   hell — дом из базальта с железной крышей: окна светятся жаром, из трубы искры;
##          внутри — вентилятор и лавовая лампа;
##   mushroom — стены как ножка гриба, крыши-шляпки, у стен светятся грибочки;
##          внутри — грибочки-ночники;
##   city — внутри часы и картина (снаружи домики горожан и пекарня, World).
## wall_tint и tint — к какому цвету и насколько сдвинуть стены профессии (дом героя —
## вдвое меньше: он как на рисунке), roofs — крыши края, window — свет окон.
const BIOME_LOOK: Dictionary = {
	"snow": {"wall_mat": "plank", "wall_tint": Color("#A8724A"), "tint": 0.55},
	"mountains": {"wall_mat": "stone", "wall_tint": Color("#9C9AA6"), "tint": 0.55,
		"roofs": [Color("#5E6B78"), Color("#4E5A6A"), Color("#6E5A50")]},
	"hell": {"wall_mat": "stone", "wall_tint": Color("#4E3038"), "tint": 0.65, "roof_mat": "panel",
		"roofs": [Color("#6A5A5E"), Color("#7A5040"), Color("#4E4A56")], "window": Color("#FFB060")},
	"mushroom": {"wall_mat": "stalk", "wall_tint": Color("#F4EBCF"), "tint": 0.5},
}

## Сруб по рисунку детей (лето и зима): стены из брёвен с торцами по углам, тонкая тёмная
## крыша со свесом, арочные окна с перекрестьем, круглое окошко во фронтоне, тёмная дверь.
## Летом с крыши и над дверью свисает плющ, зимой — снег шапкой, сосульки, снег на арках
## окон и снеговик у дома; в Горах — каменный цоколь и снег на крыше. Капсула Зелёнчика,
## нора разведчика и Город котиков — своей архитектуры.
const CABIN_BIOMES: Array = ["meadow", "snow", "mountains"]
const CABIN_KINDS: Array = ["elder", "smith", "hero", "garden", "stars"]
## Брёвна — тёплые оттенки дерева (у каждого дома свой), крыша и дверь темнее.
const WOODS: Array = [Color("#8A5636"), Color("#9A6440"), Color("#7C4C30"), Color("#A26C44"), Color("#8E5C3C")]
const CABIN_ROOFS: Array = [Color("#5A3624"), Color("#664030"), Color("#4E2E1E")]
const CABIN_DOOR: Color = Color("#56331F")
const CABIN_FRAME: Color = Color("#4A2C1C")
## Камень трубы и цоколя сруба.
const CABIN_STONE: Color = Color("#8E8A94")
## Плющ: стебель, листья и светлые листья-блики (как на летнем рисунке).
const IVY: Color = Color("#4E8E2A")
const IVY_LEAF: Color = Color("#86C23A")
const IVY_HI: Color = Color("#B5E61D")
## Брёвна — рядами по 8 px (PixelCanvas._logs).
const LOG_H: float = 8.0

## Мелкие тёмные детали — мягкий тёмно-сливовый, как тени тайлов (не чёрный).
const OUT: Color = Color("#4A3A44")
## Рамы окон и вывески — дерево, как дверь-тайл мира.
const FRAME: Color = Color("#6A4E44")
const WINDOW: Color = Color("#FFE9A0")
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
## Сид чертежа (generate): от него оттенок сруба, плющ и сосульки — у каждого дома свои.
var _seed: int = 0
## Чем рисуем сейчас: PixelCanvas (запекание или «живой» поверх кадра).
var cv = null
var _tex_out: ImageTexture = null
var _tex_out_at: Vector2 = Vector2.ZERO
## Карта «внутри» (HouseInterior), пока свой герой в гостях; иначе null.
var interior: HouseInterior = null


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
	_tick_window_glow()


## Ночью окна светятся (как фонари): стёкла рисует дочерний слой с материалом
## эмиссии — тёмная ночь (CanvasModulate) его не гасит. Днём слой спрятан.
var _win_glow: Node2D = null


func _tick_window_glow() -> void:
	if not PixelCanvas.can_draw() or windows.is_empty():
		return
	if _win_glow == null:
		_win_glow = Node2D.new()
		_win_glow.name = "WindowGlow"
		_win_glow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_win_glow.draw.connect(_draw_window_glow)
		add_child(_win_glow)
	if _win_glow.material == null:
		var em: Node = get_tree().get_first_node_in_group("emission")
		if em != null:
			_win_glow.material = em.get("glow_material")
	var on: bool = Game.is_night() and not inside
	if _win_glow.visible != on:
		_win_glow.visible = on
		_win_glow.queue_redraw()


func _draw_window_glow() -> void:
	var lc: PixelCanvas = PixelCanvas.live(_win_glow)
	for w in windows:
		var at: Vector2 = w[0]
		var sz: float = float(w[2])
		if String(w[1]) == "round":
			lc.draw_circle(at, sz, WINDOW)
			lc.draw_rect(Rect2(at.x - 1.0, at.y - sz, 2.0, sz * 2.0), FRAME)
			lc.draw_rect(Rect2(at.x - sz, at.y - 1.0, sz * 2.0, 2.0), FRAME)
			continue
		if cabin():
			var a: Rect2 = _arch_rect(at, sz)
			arch_fill(lc, a, WINDOW)
			lc.draw_rect(Rect2(a.position.x, a.end.y - 3.0, sz, 3.0), WINDOW.darkened(0.12))
			lc.draw_rect(Rect2(at.x + sz * 0.5 - 1.0, a.position.y, 2.0, a.size.y), CABIN_FRAME)
			lc.draw_rect(Rect2(at.x, a.position.y + sz * 0.5 + 3.0, sz, 2.0), CABIN_FRAME)
			continue
		lc.draw_rect(Rect2(at, Vector2(sz, sz)), WINDOW)
		lc.draw_rect(Rect2(at.x, at.y + sz - 3.0, sz, 3.0), WINDOW.darkened(0.12))
		lc.draw_rect(Rect2(at.x + sz * 0.5 - 1.0, at.y, 2.0, sz), FRAME)
		lc.draw_rect(Rect2(at.x, at.y + sz * 0.5 - 1.0, sz, 2.0), FRAME)


func s() -> Dictionary:
	return STYLES[clampi(style, 0, STYLES.size() - 1)]


## Дом — сруб по рисунку детей (луг, снег, горы; жители Мурграда и дом героя).
func cabin() -> bool:
	return Village.biome in CABIN_BIOMES and String(s()["arch"]) == "house" and String(s()["kind"]) in CABIN_KINDS


## Летний сруб (плющ) или зимний (снег, сосульки, снеговик).
func season() -> String:
	if not cabin():
		return ""
	return "summer" if Village.biome == "meadow" else ("winter" if Village.biome == "snow" else "alpine")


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


## Есть второй этаж или мансарда (внутри — лесенка наверх).
func has_upper() -> bool:
	for p in parts:
		if int(p["r0"]) > 0:
			return true
	return false


## Пристройка: −1 слева, 1 справа, 0 — нет (внутри — кладовка за аркой).
func wing_side() -> int:
	for p in parts:
		if not bool(p["main"]):
			return -1 if int(p["c0"]) == 0 and main_c0 > 0 else 1
	return 0


## Войти: построить карту домика (своему герою — она видна только ему).
func open_interior() -> HouseInterior:
	if interior == null or not is_instance_valid(interior):
		interior = HouseInterior.new()
		add_child(interior)
		interior.build(self)
	return interior


func close_interior() -> void:
	if interior != null and is_instance_valid(interior):
		interior.queue_free()
	interior = null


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


## Растения у дома: [[вид Plant, колонка от левого края корпуса], …] — куст и дерево
## садика и большой куст у стены. Все — настоящие растения мира (World._place_plants):
## такие же кусты, как в поле, с них рвут цветы (отзыв ребёнка: «кусты возле домиков
## сделать такими же, как обычные»).
func garden_plants() -> Array:
	var out: Array = []
	var bb: int = int(deco.get("bigbush", 0))
	if bb < 0:
		out.append(["bush", -1])
	elif bb > 0:
		out.append(["bush", body_cols])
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
	_seed = p_seed
	var st: Dictionary = s()
	var kind: String = String(st["kind"])
	parts.clear()
	windows.clear()
	flower_boxes.clear()
	_tex_out = null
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
		elif cabin() and wing_roof == "flat":
			wing_roof = "shed_r" if wing_side < 0 else "shed_l"   # сруб: односкатная пристройка
		parts.append({"c0": wc0, "c1": wc0 + wing_cols, "r0": 0, "r1": FLOOR2_ROWS, "roof": wing_roof,
				"rise": float(wing_cols) * C * 0.45, "ov_l": 10.0 if wing_side < 0 else 0.0,
				"ov_r": 10.0 if wing_side > 0 else 0.0, "main": false, "crenel": r.randf() < 0.5})
	# Этажи и крыша основного блока.
	var two_p: float = {"elder": 1.0, "garden": 0.3, "alien": 0.3, "smith": 0.15}.get(kind, 0.0)
	var two: bool = r.randf() < two_p
	var top_roof: String = _pick_roof(kind, r)
	# Сруб — двускатный (плоская крыша с зубцами — замок, а не изба).
	var flat_to_gable: bool = cabin() and top_roof == "flat"
	if flat_to_gable:
		top_roof = "gable"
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
			top["rise"] = top_w * 0.5 * (1.05 if kind == "hero" else (0.75 if flat_to_gable else r.randf_range(0.6, 0.9)))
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
		var cw: float = 24.0 if kind == "smith" or kind == "bakery" else 16.0
		var tx0: float = float(top["c0"]) * C
		var cx: float = tx0 + top_w * (0.70 if side_r else 0.16)
		if kind == "hero":
			cx = tx0 + top_w * 0.68
		var line_y: float = _roof_y(top, cx + cw * 0.5)
		var peak_y: float = -float(top["r1"]) * C - float(top["rise"])
		var top_y: float = minf(line_y - r.randf_range(1.6, 2.4) * C, peak_y + r.randf_range(2.0, 12.0))
		chimney = {"x": cx, "w": cw, "top": top_y, "base": line_y + 8.0, "smoke": 1.8 if kind == "smith" or kind == "bakery" else 1.0}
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
		"bakery":
			deco["pie"] = true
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
	var look: Dictionary = BIOME_LOOK.get(Village.biome, {})
	if Village.biome == "mushroom":
		roofs = MUSH_ROOFS   # грибной лес: крыши-шляпки
	elif look.has("roofs") and kind != "hero":
		roofs = look["roofs"]
	var roof: Color = roofs[r.randi_range(0, roofs.size() - 1)]
	p["roof"] = roof
	p["roof_line"] = roof.darkened(0.18)
	p["wall_mat"] = {"garden": "plank", "alien": "panel", "stars": "panel", "scout": "stone"}.get(kind, "brick")
	if kind != "hero":
		var k: float = r.randf_range(-0.07, 0.07)
		p["wall"] = (st["wall"] as Color).lightened(k) if k > 0.0 else (st["wall"] as Color).darkened(-k)
	# Край: из чего стены, какая крыша и какой свет в окнах (BIOME_LOOK).
	if String(st["arch"]) != "burrow":
		if look.has("wall_mat") and kind != "alien":
			p["wall_mat"] = look["wall_mat"]
		if look.has("wall_tint"):
			var amt: float = float(look["tint"]) * (0.5 if kind == "hero" else 1.0)
			p["wall"] = (p["wall"] as Color).lerp(look["wall_tint"], amt)
			p["line"] = (p["line"] as Color).lerp((look["wall_tint"] as Color).darkened(0.2), amt)
	p["roof_mat"] = String(look.get("roof_mat", "shingle"))
	p["window"] = look.get("window", WINDOW)
	if cabin():
		# Оттенок брёвен и крыши — от сида дома (без лишних бросков r: чертёж тот же).
		var hk: int = posmod(_seed, 9973) + style * 3
		var wood: Color = WOODS[0] if kind == "hero" else WOODS[hk % WOODS.size()]
		p["wall"] = wood
		p["line"] = wood.darkened(0.3)
		p["wall_mat"] = "logs"
		p["roof"] = CABIN_ROOFS[(hk / 3) % CABIN_ROOFS.size()]
		p["roof_line"] = (p["roof"] as Color).darkened(0.18)
		p["door"] = CABIN_DOOR
		p["window"] = WINDOW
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
	if not PixelCanvas.can_draw():
		return
	var st: Dictionary = pal if not pal.is_empty() else s()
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
		var top_c: Vector2 = Vector2(float(chimney["x"]) + float(chimney["w"]) * 0.5, float(chimney["top"]) - 3.0)
		_smoke(top_c, float(chimney["smoke"]))
		if Village.biome == "hell":
			_embers(top_c)
	var glow: float = 0.55 + 0.45 * sin(_t * 2.0)
	var hot: bool = Village.biome == "hell"
	for w in windows:
		if String(w[1]) != "sq":
			continue
		var at: Vector2 = w[0]
		var sz: float = float(w[2])
		for o in [Vector2(4.0, 3.0), Vector2(sz * 0.5 + 3.0, 3.0), Vector2(4.0, sz * 0.5 + 2.0),
				Vector2(sz * 0.5 + 3.0, sz * 0.5 + 2.0)]:
			cv.draw_rect(Rect2((at + o).round(), Vector2(3.0, 6.0)),
					Color(1.0, 0.82, 0.55, glow) if hot else Color(1.0, 1.0, 0.86, glow))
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
	# Большой куст у стены — настоящее растение мира (garden_plants), не рисунок фасада.
	if not chimney.is_empty():
		_draw_chimney(st)
	for p in parts:
		if String(p["roof"]) in ["dome", "obs"]:
			_draw_dome_roof(p, st)
		_poly(_wall_poly(p), st["wall"], String(st.get("wall_mat", "brick")))
		if cabin():
			_log_ends(p, st["wall"])
		_draw_band_roof(p, st)
	if season() == "alpine":
		_stone_plinth()
	# Крыши поверх стен ещё раз — их полоса лежит на верхушке стены.
	for p in parts:
		_draw_band_roof(p, st)
	if season() != "winter":
		for b in flower_boxes:
			_flower_box(b[0], float(b[1]))
	for w in windows:
		if String(w[1]) == "round":
			_round_window(w[0], float(w[2]))
		elif cabin():
			_arch_window(w[0], float(w[2]))
		else:
			_window(w[0], float(w[2]))
			if bool(deco.get("pie", false)) and (w[0] as Vector2).y > -float(FLOOR1_ROWS) * C:
				_awning(w[0], float(w[2]))
	if bool(deco.get("heart", false)):
		_heart(Vector2(door_left + DOOR_W * 0.5, -56.0))
	if bool(deco.get("pie", false)):
		_pie_sign(Vector2(door_left + DOOR_W * 0.5, -58.0))
	if bool(deco.get("anvil", false)):
		var ax: float = door_left + DOOR_W + 14.0
		if ax > float(main_c1) * C - 12.0:
			ax = door_left - 14.0
		_anvil_sign(Vector2(ax, -40.0))
	if bool(deco.get("stars", false)):
		var h1: float = float(FLOOR1_ROWS) * C
		for sp in [Vector2(10.0, -h1 + 8.0), Vector2(wall_w() - 14.0, -h1 + 22.0), Vector2(wall_w() * 0.3, -20.0)]:
			_star(sp, 2.0, Color("#FFE7A0"))
	if cabin():
		_cabin_door(Vector2(door_left, 0.0), door_h)
	else:
		_door(Vector2(door_left, 0.0), door_h, st["door"])
	if bool(deco.get("sunflower", false)) and int(deco.get("bigbush", 0)) <= 0 and season() != "winter":
		_sunflower(Vector2(wall_w() + 8.0, 0.0))
	_draw_biome_outside()


## Мелочи края у стен (BIOME_LOOK): сугробы, поленница, светящиеся грибочки, сажа.
func _draw_biome_outside() -> void:
	match season():
		"summer":
			_ivy_eaves()
			_ivy_door()
			return
		"winter":
			_snowdrifts()
			var side: int = _free_side()
			if side != 0:
				_snowman(Vector2(-9.0 if side < 0 else wall_w() + 9.0, 0.0), -side)
			return
	match Village.biome:
		"snow":
			_snowdrifts()
		"mountains":
			var side: int = _free_side()
			if side != 0:
				_woodpile(Vector2(-24.0 if side < 0 else wall_w() + 3.0, 0.0))
		"mushroom":
			for x in [6.0, wall_w() - 12.0]:
				if absf(x - door_left - DOOR_W * 0.5) > 18.0:
					_glow_shroom(Vector2(x, 0.0))
		"hell":
			# Сажа над окнами — у печей Адского края жарко.
			for w in windows:
				if String(w[1]) == "sq":
					var at: Vector2 = w[0]
					cv.draw_rect(Rect2(at.x + 2.0, at.y - 6.0, float(w[2]) - 4.0, 2.0), Color(0.12, 0.08, 0.1, 0.35))


## Сторона у стены без садика и большого куста: -1 слева, 1 справа, 0 — обе заняты.
func _free_side() -> int:
	var busy: Dictionary = {}
	if not garden.is_empty():
		busy[int(garden["side"])] = true
	if int(deco.get("bigbush", 0)) != 0:
		busy[int(deco["bigbush"])] = true
	if not busy.has(1):
		return 1
	if not busy.has(-1):
		return -1
	return 0


## Иней по углам окна — снежный край.
func _frost(r: Rect2) -> void:
	var fc: Color = Color(0.94, 0.98, 1.0, 0.9)
	for p in [r.position, Vector2(r.end.x - 4.0, r.position.y), Vector2(r.position.x, r.end.y - 4.0)]:
		cv.draw_rect(Rect2(p, Vector2(4.0, 1.0)), fc)
		cv.draw_rect(Rect2(p, Vector2(1.0, 4.0)), fc)
		cv.draw_rect(Rect2(p + Vector2(1.0, 1.0), Vector2(1.0, 1.0)), fc)
	cv.draw_rect(Rect2(r.end.x - 4.0, r.end.y - 1.0, 4.0, 1.0), fc)
	cv.draw_rect(Rect2(r.end.x - 1.0, r.end.y - 4.0, 1.0, 4.0), fc)


## Сугробы вдоль стены (мимо двери): белые бугорки с голубой тенью.
func _snowdrifts() -> void:
	var x: float = 0.0
	var k: int = 0
	while x < wall_w() - 4.0:
		var w: float = 10.0 + float((k * 7) % 5)
		if x + w < door_left - 2.0 or x > door_left + DOOR_W + 2.0:
			var h: float = 3.0 + float((k * 3) % 3)
			cv.draw_rect(Rect2(x + 1.0, -h, w - 2.0, h), SNOW)
			cv.draw_rect(Rect2(x, -h + 1.0, w, h - 1.0), SNOW)
			cv.draw_rect(Rect2(x + 2.0, -1.0, w - 4.0, 1.0), SNOW_D)
		x += w
		k += 1


## Поленница у стены каменного шале: брёвна торцами в три ряда, сверху навес.
func _woodpile(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x - 1.0, at.y - 21.0, 23.0, 3.0), Color("#5E6B78"))
	for row in 3:
		var n: int = 4 - (row % 2)
		var ox: float = 1.0 + (2.5 if row % 2 == 1 else 0.0)
		for k in n:
			var c: Vector2 = at + Vector2(ox + float(k) * 5.0 + 2.0, -3.0 - float(row) * 5.0)
			cv.draw_circle(c, 2.6, Color("#6A4030"))
			cv.draw_circle(c, 1.8, Color("#D8A868"))
			cv.draw_rect(Rect2(c.round(), Vector2(1.0, 1.0)), Color("#A8703E"))


## Грибочек у стены: ножка и шляпка, ночью пятнышки светятся (палитра эмиссии).
func _glow_shroom(at: Vector2) -> void:
	cv.draw_rect(Rect2(at.x + 2.0, at.y - 5.0, 2.0, 5.0), Color("#F4EBCF"))
	cv.draw_rect(Rect2(at.x, at.y - 8.0, 6.0, 3.0), Color("#A880E0"))
	cv.draw_rect(Rect2(at.x + 1.0, at.y - 9.0, 4.0, 1.0), Color("#A880E0"))
	cv.draw_rect(Rect2(at.x + 1.0, at.y - 7.0, 1.0, 1.0), DB.pal("bio"))
	cv.draw_rect(Rect2(at.x + 4.0, at.y - 8.0, 1.0, 1.0), DB.pal("bio"))


## Заливка многоугольника — сплошная или фактурой материала (кирпич, доски, металл,
## как тайлы мира) — и обводка 1 px на тон темнее заливки.
func _poly(pts: PackedVector2Array, fill: Color, mat: String = "") -> void:
	if mat != "" and cv is PixelCanvas:
		cv.use_pattern(PixelCanvas.material(mat, fill))
	cv.draw_colored_polygon(pts, fill)
	if cv is PixelCanvas:
		cv.use_pattern(null)
	_poly_outline(pts, PixelCanvas.edge(fill))


func _poly_outline(pts: PackedVector2Array, col: Color = OUT) -> void:
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	cv.draw_polyline(closed, col, 1.0)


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
	# У сруба труба каменная (серый камень, как тайл мира).
	var cabin_stone: bool = cabin()
	_poly(PackedVector2Array([Vector2(x, top), Vector2(x + w, top - 1.0), Vector2(x + w + 1.0, base),
			Vector2(x + 1.0, base)]), CABIN_STONE if cabin_stone else st["wall"], "stone" if cabin_stone else "brick")
	_poly(PackedVector2Array([Vector2(x - 3.0, top - 5.0), Vector2(x + w + 3.0, top - 6.0),
			Vector2(x + w + 3.0, top + 1.0), Vector2(x - 3.0, top + 1.0)]), st["roof"], _roof_mat(st))
	if Village.biome == "snow" or season() == "alpine":
		cv.draw_rect(Rect2(x - 3.0, top - 8.0, w + 6.0, 3.0), SNOW)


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
	var th: float = _roof_th()
	match roof:
		"gable", "steep", "shed_l", "shed_r":
			var line: PackedVector2Array = _roof_line(p)
			var band: PackedVector2Array = PackedVector2Array()
			for pt in line:
				band.append(pt + Vector2(0.0, -th * 0.4))
			for i in range(line.size() - 1, -1, -1):
				band.append(line[i] + Vector2(0.0, th * 0.6))
			_poly(band, st["roof"], "" if cabin() else _roof_mat(st))
			if cabin():
				# Сруб: доски вдоль ската — тёмные штрихи по гладкой крыше, как на рисунке.
				var plank_col: Color = (st["roof"] as Color).darkened(0.22)
				for off in [-1.0, 3.0]:
					var plank: PackedVector2Array = PackedVector2Array()
					for pt in line:
						plank.append(pt + Vector2(0.0, off))
					cv.draw_polyline(plank, plank_col, 1.0)
			# Светлая кромка сверху — как верхняя грань тайлов мира.
			var top_edge: PackedVector2Array = PackedVector2Array()
			for pt in line:
				top_edge.append(pt + Vector2(0.0, -th * 0.4 + 1.0))
			cv.draw_polyline(top_edge, (st["roof"] as Color).lightened(0.25), 1.0)
			if cabin() and season() != "summer":
				# Сруб: снег шапкой; зимой с карниза — длинные сосульки.
				_snow_heavy(line, th, season() == "winter")
			elif Village.biome == "snow":
				_snow_cap(line, th)
			elif Village.biome == "mushroom":
				_mush_spots(line, th)
		"flat":
			_poly(PackedVector2Array([Vector2(x0 - ovl * 0.5, y0 - 9.0), Vector2(x1 + ovr * 0.5, y0 - 9.0),
					Vector2(x1 + ovr * 0.5, y0 + 4.0), Vector2(x0 - ovl * 0.5, y0 + 4.0)]), st["roof"], _roof_mat(st))
			if Village.biome == "snow" and not bool(p.get("crenel", false)):
				cv.draw_rect(Rect2(x0 - ovl * 0.5, y0 - 12.0, x1 - x0 + (ovl + ovr) * 0.5, 3.0), SNOW)
				cv.draw_rect(Rect2(x0 - ovl * 0.5, y0 - 9.0, x1 - x0 + (ovl + ovr) * 0.5, 1.0), SNOW_D)
			if bool(p.get("crenel", false)):
				var x: float = x0 - ovl * 0.5 + 2.0
				while x + 9.0 < x1 + ovr * 0.5:
					_poly(PackedVector2Array([Vector2(x, y0 - 16.0), Vector2(x + 9.0, y0 - 16.0),
							Vector2(x + 9.0, y0 - 9.0), Vector2(x, y0 - 9.0)]), st["roof"], _roof_mat(st))
					x += 16.0
		"ledge":
			_poly(PackedVector2Array([Vector2(x0 - 8.0, y0 - 3.0), Vector2(x1 + 8.0, y0 - 3.0),
					Vector2(x1 + 8.0, y0 + 6.0), Vector2(x0 - 8.0, y0 + 6.0)]), st["roof"], _roof_mat(st))


## Фактура крыши: доски-черепица, у Адского края — железо (BIOME_LOOK roof_mat).
func _roof_mat(st: Dictionary) -> String:
	return String(st.get("roof_mat", "shingle"))


## Толщина полосы крыши: у сруба тоньше, как на рисунке.
func _roof_th() -> float:
	return 12.0 if cabin() else 16.0


## Линия ската блока со свесами (по ней лежит полоса крыши): у двускатной и крутой —
## три точки (свес, конёк, свес), у односкатной — две; у прочих крыш — пусто.
func _roof_line(p: Dictionary) -> PackedVector2Array:
	var rc: Rect2 = _rect(p)
	var x0: float = rc.position.x
	var x1: float = rc.end.x
	var y0: float = rc.position.y
	var rise: float = float(p["rise"])
	var ovl: float = float(p["ov_l"])
	var ovr: float = float(p["ov_r"])
	match String(p["roof"]):
		"gable", "steep":
			var mid: float = (x0 + x1) * 0.5
			var k: float = rise / maxf(mid - x0, 1.0)
			return PackedVector2Array([Vector2(x0 - ovl, y0 + ovl * k), Vector2(mid, y0 - rise),
					Vector2(x1 + ovr, y0 + ovr * k)])
		"shed_l":
			var k2: float = rise / maxf(x1 - x0, 1.0)
			return PackedVector2Array([Vector2(x0 - ovl, y0 - rise - ovl * k2), Vector2(x1 + ovr, y0 + ovr * k2)])
		"shed_r":
			var k3: float = rise / maxf(x1 - x0, 1.0)
			return PackedVector2Array([Vector2(x0 - ovl, y0 + ovl * k3), Vector2(x1 + ovr, y0 - rise - ovr * k3)])
	return PackedVector2Array()


## Высота ломаной line над x (x в её пределах; за краями — крайние точки).
static func _line_y(line: PackedVector2Array, x: float) -> float:
	if x <= line[0].x:
		return line[0].y
	for i in line.size() - 1:
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		if x <= b.x:
			return lerpf(a.y, b.y, (x - a.x) / maxf(b.x - a.x, 0.001))
	return line[line.size() - 1].y


## Грибной лес: крыши — шляпки грибов (мухомор, сиреневая, янтарная) в пятнышках.
const MUSH_ROOFS: Array = [Color("#E0483E"), Color("#A880E0"), Color("#F2A03A")]
const MUSH_SPOT: Color = Color("#FFF4EA")


## Пятнышки по полосе крыши: через неравные промежутки, круглые 3×2 и 2×2.
func _mush_spots(line: PackedVector2Array, th: float) -> void:
	for seg in line.size() - 1:
		var a: Vector2 = line[seg]
		var b: Vector2 = line[seg + 1]
		var n: int = maxi(1, int(a.distance_to(b) / 14.0))
		for k in n:
			var f: float = (float(k) + 0.5 + 0.3 * sin(float(k * 7 + seg))) / float(n)
			var p: Vector2 = a.lerp(b, clampf(f, 0.05, 0.95)) + Vector2(0.0, -th * 0.4 + 4.0 + float((k * 5) % 7))
			var big: bool = (k + seg) % 2 == 0
			cv.draw_rect(Rect2(p.round(), Vector2(3.0 if big else 2.0, 2.0)), MUSH_SPOT)
			if big:
				cv.draw_rect(Rect2(p.round() + Vector2(1.0, -1.0), Vector2(1.0, 1.0)), MUSH_SPOT)


## Снежный мир: снег лежит по верху крыши толстым валиком, со свеса — сосульки.
const SNOW: Color = Color("#F6FAFF")
const SNOW_D: Color = Color("#BFD3EA")
const ICICLE: Color = Color("#D8EEFA")


func _snow_cap(line: PackedVector2Array, th: float) -> void:
	for k in 4:
		var cap: PackedVector2Array = PackedVector2Array()
		for pt in line:
			cap.append(pt + Vector2(0.0, -th * 0.4 - 2.0 + float(k)))
		cv.draw_polyline(cap, SNOW_D if k == 3 else SNOW, 1.0)
	# Сосульки по нижнему краю полосы — у свесов.
	for i in line.size() - 1:
		var a: Vector2 = line[i] + Vector2(0.0, th * 0.6)
		var b: Vector2 = line[i + 1] + Vector2(0.0, th * 0.6)
		var n: int = int(a.distance_to(b) / 9.0)
		for j in n:
			var t: float = (float(j) + 0.5) / float(maxi(n, 1))
			var p: Vector2 = a.lerp(b, t).round()
			var ln: float = 2.0 + float((j * 7 + i * 3) % 3)
			cv.draw_rect(Rect2(p.x, p.y, 1.0, ln), ICICLE)


## Стеклянный купол Зелёнчика с антеннами или обсерватория звездочёта.
func _draw_dome_roof(p: Dictionary, st: Dictionary) -> void:
	var rc: Rect2 = _rect(p)
	var c: Vector2 = Vector2(rc.position.x + rc.size.x * 0.5, rc.position.y + 2.0)
	var rad: float = rc.size.x * 0.5 - 4.0
	if String(p["roof"]) == "obs":
		cv.draw_circle(c, rad + 1.0, PixelCanvas.edge(st["roof"]))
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
		cv.draw_line(base, tip2, PixelCanvas.edge(st["wall"]), 2.0)
		cv.draw_circle(tip2, 4.0, PixelCanvas.edge(Color("#7AD85A")))
		cv.draw_circle(tip2, 3.0, Color("#7AD85A"))
	cv.draw_circle(c, rad + 1.0, PixelCanvas.edge(st["roof"]))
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
		cv.draw_rect(Rect2(tx - 2.0, -th - 3.0, 4.0, 4.0), PixelCanvas.edge(tc))
		cv.draw_rect(Rect2(tx - 1.5, -th - 2.5, 3.0, 3.0), tc)
	if bool(garden["fence"]):
		var fc: Color = Color("#FFF6EE")
		cv.draw_rect(Rect2(x0, -9.0, x1 - x0, 2.0), PixelCanvas.edge(fc))
		var x: float = x0 + 1.0
		while x < x1 - 2.0:
			_poly(PackedVector2Array([Vector2(x, 0.0), Vector2(x, -10.0), Vector2(x + 2.0, -13.0),
					Vector2(x + 4.0, -10.0), Vector2(x + 4.0, 0.0)]), fc)
			x += 8.0


func _flower_box(at: Vector2, w: float) -> void:
	cv.draw_rect(Rect2(at, Vector2(w, 7.0)), PixelCanvas.edge(Color("#B8705A")))
	cv.draw_rect(Rect2(at + Vector2(1.0, 1.0), Vector2(w - 2.0, 5.0)), Color("#B8705A"))
	var cols: Array = [Color("#ED1C24"), Color("#FFD84A"), Color("#FF8AC0")]
	var n: int = int(w / 6.0)
	for k in n:
		cv.draw_rect(Rect2(at + Vector2(3.0 + float(k) * 6.0, -3.0), Vector2(3.0, 3.0)), cols[k % 3])


## Окно 2×2: деревянная рама в тон двери тайла, тёплый свет, крест рамы.
func _window(at: Vector2, s: float) -> void:
	var r: Rect2 = Rect2(at, Vector2(s, s))
	var wc: Color = pal.get("window", WINDOW)
	cv.draw_rect(r.grow(2.0), FRAME)
	cv.draw_rect(r.grow(1.0), FRAME.lightened(0.18))
	cv.draw_rect(r, wc)
	cv.draw_rect(Rect2(at.x, at.y + s - 3.0, s, 3.0), wc.darkened(0.12))
	# Блики — живые, мерцают поверх картинки (_draw_live).
	cv.draw_rect(Rect2(at.x + s * 0.5 - 1.0, at.y, 2.0, s), FRAME)
	cv.draw_rect(Rect2(at.x, at.y + s * 0.5 - 1.0, s, 2.0), FRAME)
	if Village.biome == "snow":
		_frost(r)


func _round_window(c: Vector2, r: float) -> void:
	var fr: Color = CABIN_FRAME if cabin() else FRAME
	if season() == "winter" and c.y < -float(FLOOR1_ROWS) * C:
		cv.draw_circle(c + Vector2(0.0, -1.0), r + 3.0, SNOW)
	cv.draw_circle(c, r + 2.0, fr)
	cv.draw_circle(c, r, pal.get("window", WINDOW))
	cv.draw_rect(Rect2(c.x - 1.0, c.y - r, 2.0, r * 2.0), fr)
	cv.draw_rect(Rect2(c.x - r, c.y - 1.0, r * 2.0, 2.0), fr)
	cv.draw_rect(Rect2(c + Vector2(-r * 0.6, -r * 0.6), Vector2(2.0, 4.0)), Color(1.0, 1.0, 0.86))


## Арочное окно сруба в слоте s×s (at — левый верх слота): арка на 4 px выше слота.
static func _arch_rect(at: Vector2, s: float) -> Rect2:
	return Rect2(at.x, at.y - 4.0, s, s + 4.0)


## Залить арку a (полукруг сверху и прямоугольник), раздутую на grow px.
static func arch_fill(canvas, a: Rect2, col: Color, grow: float = 0.0) -> void:
	var rad: float = a.size.x * 0.5
	var c: Vector2 = Vector2(a.position.x + rad, a.position.y + rad)
	canvas.draw_circle(c, rad + grow, col)
	canvas.draw_rect(Rect2(a.position.x - grow, c.y, a.size.x + grow * 2.0, a.end.y - c.y + grow), col)


## Арочное окно сруба (как на рисунке): полукруг сверху, тёмная рама, перекрестье и
## подоконник; зимой на арке и подоконнике лежит снег.
func _arch_window(at: Vector2, s: float) -> void:
	var a: Rect2 = _arch_rect(at, s)
	var rad: float = s * 0.5
	var c: Vector2 = Vector2(a.position.x + rad, a.position.y + rad)
	var wc: Color = pal.get("window", WINDOW)
	if season() == "winter":
		# Снег шапкой по арке: толще наверху, к бокам сходит на нет.
		for xi in range(int(a.position.x) - 3, int(a.end.x) + 3):
			var dx: float = float(xi) + 0.5 - c.x
			if absf(dx) > rad + 2.5:
				continue
			var fy: float = c.y - sqrt(maxf(0.0, (rad + 2.5) * (rad + 2.5) - dx * dx))
			var thick: float = roundf(3.0 - absf(dx) / (rad + 2.5) * 2.0)
			cv.draw_rect(Rect2(float(xi), roundf(fy) - thick, 1.0, thick + 1.0), SNOW)
	arch_fill(cv, a, CABIN_FRAME, 2.0)
	arch_fill(cv, a, wc)
	cv.draw_rect(Rect2(a.position.x, a.end.y - 3.0, s, 3.0), wc.darkened(0.12))
	cv.draw_rect(Rect2(c.x - 1.0, a.position.y, 2.0, a.size.y), CABIN_FRAME)
	cv.draw_rect(Rect2(a.position.x, c.y + 3.0, s, 2.0), CABIN_FRAME)
	# Подоконник — доска пошире рамы.
	var sill: Rect2 = Rect2(a.position.x - 4.0, a.end.y + 1.0, s + 8.0, 3.0)
	cv.draw_rect(sill, CABIN_FRAME)
	cv.draw_rect(Rect2(sill.position.x + 1.0, sill.position.y, sill.size.x - 2.0, 1.0), CABIN_FRAME.lightened(0.18))
	if season() == "winter":
		cv.draw_rect(Rect2(sill.position.x, sill.position.y - 2.0, sill.size.x, 2.0), SNOW)
		cv.draw_rect(Rect2(sill.position.x + 1.0, sill.position.y - 3.0, sill.size.x - 2.0, 1.0), SNOW)


## Торцы брёвен за углами сруба: у каждого ряда — кругляш 4 px с тёмным ободком,
## светлым срезом и сердцевиной (это «волны» по бокам на рисунке). Где к стене
## примыкает другой блок (пристройка), торцов нет.
func _log_ends(p: Dictionary, wood: Color) -> void:
	var rc: Rect2 = _rect(p)
	var rim: Color = PixelCanvas.edge(wood)
	var cut: Color = wood.lightened(0.2)
	var core: Color = wood.darkened(0.15)
	var y: float = rc.end.y - LOG_H
	while y >= rc.position.y - 0.5:
		for side in [-1, 1]:
			var ex: float = rc.position.x - 4.0 if side < 0 else rc.end.x
			if _covered(Vector2(ex + 2.0, y + 3.0), p):
				continue
			var outer: float = ex if side < 0 else ex + 3.0
			var body: float = ex + 1.0 if side < 0 else ex
			cv.draw_rect(Rect2(outer, y + 1.0, 1.0, 5.0), rim)
			cv.draw_rect(Rect2(body, y, 3.0, 1.0), rim)
			cv.draw_rect(Rect2(body, y + 6.0, 3.0, 1.0), rim)
			cv.draw_rect(Rect2(body, y + 1.0, 3.0, 5.0), cut)
			cv.draw_rect(Rect2(body, y + 5.0, 3.0, 1.0), cut.darkened(0.12))
			cv.draw_rect(Rect2(body + 1.0, y + 2.0, 1.0, 2.0), core)
		y -= LOG_H


## Точка лежит в другом блоке дома (не в p).
func _covered(pt: Vector2, p: Dictionary) -> bool:
	for q in parts:
		if q != p and _rect(q).has_point(pt):
			return true
	return false


## Горы: сруб стоит на каменном цоколе.
func _stone_plinth() -> void:
	for p in parts:
		if int(p["r0"]) != 0:
			continue
		var rc: Rect2 = _rect(p)
		_poly(PackedVector2Array([Vector2(rc.position.x - 2.0, 0.0), Vector2(rc.position.x - 2.0, -12.0),
				Vector2(rc.end.x + 2.0, -12.0), Vector2(rc.end.x + 2.0, 0.0)]), CABIN_STONE, "stone")


## Дверь сруба: высокая, тёмная, из досок, с тёмной ручкой-кнопкой (как на рисунке).
func _cabin_door(at: Vector2, h: float) -> void:
	_poly(PackedVector2Array([at, at + Vector2(0.0, -h), at + Vector2(DOOR_W, -h), at + Vector2(DOOR_W, 0.0)]),
			CABIN_DOOR)
	var seam: Color = CABIN_DOOR.darkened(0.18)
	for k in [7.0, 14.0]:
		cv.draw_rect(Rect2(at.x + k, at.y - h + 2.0, 1.0, h - 3.0), seam)
	cv.draw_rect(Rect2(at.x + 1.0, at.y - h + 1.0, DOOR_W - 2.0, 1.0), CABIN_DOOR.lightened(0.12))
	var knob: Vector2 = Vector2(at.x + DOOR_W - 6.0, at.y - roundf(h * 0.45))
	cv.draw_rect(Rect2(knob, Vector2(3.0, 3.0)), Color("#2A170D"))
	cv.draw_rect(Rect2(knob, Vector2(1.0, 1.0)), Color("#8A5A3A"))


## Лето: плющ по карнизам (как на рисунке) — стебель с листьями вдоль нижнего края
## крыши от свеса к коньку и пряди вниз: у свеса длинные, дальше покороче.
func _ivy_eaves() -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = _seed ^ 0x1F1F
	var th: float = _roof_th()
	for p in parts:
		var line: PackedVector2Array = _roof_line(p)
		if line.size() < 2:
			continue
		# Скаты: [наружный конец (свес), внутренний (конёк или верх)].
		var segs: Array = []
		if line.size() == 3:
			segs = [[line[0], line[1]], [line[2], line[1]]]
		elif line[0].y > line[1].y:
			segs = [[line[0], line[1]]]
		else:
			segs = [[line[1], line[0]]]
		for sg in segs:
			if r.randf() < 0.15:
				continue
			var outer: Vector2 = (sg[0] as Vector2) + Vector2(0.0, th * 0.6 - 1.0)
			var inner: Vector2 = (sg[1] as Vector2) + Vector2(0.0, th * 0.6 - 1.0)
			var tail: Vector2 = outer.lerp(inner, r.randf_range(0.45, 0.9))
			_ivy_vine(outer, tail, r)
			var n: float = maxf(outer.distance_to(tail), 1.0)
			var t: float = r.randf_range(0.0, 3.0)
			while t < n:
				var f: float = t / n
				var at: Vector2 = outer.lerp(tail, f).round()
				var ln: int = r.randi_range(4, 13)
				if f < 0.2 or r.randf() < 0.2:
					ln = r.randi_range(16, 30)
				ln = mini(ln, int(-at.y) - 6)
				if at.x > door_left - 4.0 and at.x < door_left + DOOR_W + 4.0:
					ln = mini(ln, int(-door_h - at.y) - 4)
				if ln > 2:
					_ivy_strand(at, ln, r)
				t += r.randf_range(3.5, 7.0)


## Лето: над дверью — гирлянда плюща, слева от двери пряди вниз (как на рисунке).
func _ivy_door() -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = _seed ^ 0x2D2D
	var y: float = -door_h - 2.0
	var x0: float = door_left - 3.0
	var x1: float = door_left + DOOR_W + 3.0
	_ivy_vine(Vector2(x0, y), Vector2(x1, y), r)
	_ivy_strand(Vector2(x0 + 1.0, y + 1.0), r.randi_range(20, 28), r)
	_ivy_strand(Vector2(x0 + 5.0, y + 1.0), r.randi_range(8, 14), r)
	_ivy_strand(Vector2(x1 - 2.0, y + 1.0), r.randi_range(4, 8), r)


## Стебель плюща от a до b, листья через каждые 3 px то сверху, то снизу.
func _ivy_vine(a: Vector2, b: Vector2, r: RandomNumberGenerator) -> void:
	var n: int = maxi(1, int(a.distance_to(b)))
	for i in n + 1:
		var p: Vector2 = a.lerp(b, float(i) / float(n)).round()
		cv.draw_rect(Rect2(p, Vector2.ONE), IVY)
		if i % 3 == 0:
			var up: bool = (i / 3) % 2 == 0
			_ivy_leaf(p + Vector2(0.0, -2.0 if up else 1.0), r)
		if i % 5 == 2 and r.randf() < 0.5:
			# Плющ заползает и на крышу.
			_ivy_leaf(p + Vector2(1.0, -4.0 - float(r.randi_range(0, 2))), r)


## Прядь плюща вниз от top длиной ln: чуть покачивается, листья по бокам и на кончике.
func _ivy_strand(top: Vector2, ln: int, r: RandomNumberGenerator) -> void:
	var ph: float = r.randf_range(0.0, TAU)
	var p: Vector2 = top
	for k in ln:
		p = top + Vector2(roundf(sin(float(k) * 0.28 + ph) * 0.9), float(k))
		cv.draw_rect(Rect2(p, Vector2.ONE), IVY)
		if k % 3 == 2:
			var left: bool = (k / 3) % 2 == 0
			_ivy_leaf(p + Vector2(-2.0 if left else 1.0, 0.0), r)
	_ivy_leaf(p + Vector2(-0.0, 1.0), r)


## Листик плюща 2×2, иногда со светлым бликом.
func _ivy_leaf(at: Vector2, r: RandomNumberGenerator) -> void:
	cv.draw_rect(Rect2(at, Vector2(2.0, 2.0)), IVY_LEAF)
	if r.randf() < 0.35:
		cv.draw_rect(Rect2(at, Vector2.ONE), IVY_HI)


## Сруб зимой и в Горах: толстая снежная шапка по всей крыше (по нижнему краю — волна
## с голубой тенью), на концах свеса снег свисает; зимой с карниза — сосульки разной
## длины (на рисунке длинные).
func _snow_heavy(line: PackedVector2Array, th: float, icicles: bool) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = _seed ^ int(line[0].x * 131.0 - line[0].y * 17.0)
	var ph: float = r.randf_range(0.0, TAU)
	var xa: int = ceili(line[0].x)
	var xb: int = floori(line[line.size() - 1].x) - 1
	var rim: Color = Color("#C8D6E6")
	for xi in range(xa, xb + 1):
		var x: float = float(xi)
		var y: float = roundf(_line_y(line, x + 0.5) - th * 0.4)
		var d: float = 5.0 + roundf(1.3 * sin(x * 0.42 + ph) + 0.9 * sin(x * 0.15 + ph * 2.0))
		if xi - xa < 2 or xb - xi < 2:
			d += 3.0
		cv.draw_rect(Rect2(x, y - 3.0, 1.0, 1.0), rim)
		cv.draw_rect(Rect2(x, y - 2.0, 1.0, d + 2.0), SNOW)
		cv.draw_rect(Rect2(x, y + d, 1.0, 1.0), SNOW_D)
	if not icicles:
		return
	var ix: float = float(xa) + r.randf_range(1.0, 4.0)
	while ix < float(xb) - 1.0:
		var yb: float = roundf(_line_y(line, ix + 0.5) + th * 0.6)
		var ln: int = r.randi_range(3, 8)
		if r.randf() < 0.3:
			ln = r.randi_range(10, 16)
		ln = mini(ln, int(-yb) - 4)
		if ix > door_left - 3.0 and ix < door_left + DOOR_W + 3.0:
			ln = mini(ln, int(-door_h - yb) - 2)
		_icicle(Vector2(roundf(ix), yb), ln)
		ix += r.randf_range(5.0, 10.0)


## Сосулька длиной ln: сверху шире (2 px с бликом), к кончику — 1 px.
func _icicle(at: Vector2, ln: int) -> void:
	if ln < 2:
		return
	var wide: int = maxi(1, ln / 2)
	cv.draw_rect(Rect2(at.x - 1.0, at.y, 3.0, 1.0), ICICLE)
	cv.draw_rect(Rect2(at.x, at.y, 1.0, float(wide)), WINDOW_HI)
	cv.draw_rect(Rect2(at.x + 1.0, at.y, 1.0, float(wide)), Color("#A9CBE6"))
	cv.draw_rect(Rect2(at.x, at.y + float(wide), 1.0, float(ln - wide)), ICICLE)
	cv.draw_rect(Rect2(at.x, at.y + float(ln) - 1.0, 1.0, 1.0), SNOW_D)


## Снеговик у сруба (зимний рисунок): три кома, глазки-угольки, морковка к дому,
## пуговицы и руки-веточки. at — низ по центру, face — куда смотрит (−1 влево, 1 вправо).
func _snowman(at: Vector2, face: int) -> void:
	var rim: Color = Color("#A9BCD2")
	for b in [[Vector2(0.0, -8.0), 8.0], [Vector2(0.0, -21.0), 6.0], [Vector2(0.0, -31.0), 5.0]]:
		var c: Vector2 = at + (b[0] as Vector2)
		var rad: float = float(b[1])
		cv.draw_circle(c, rad + 1.0, rim)
		cv.draw_circle(c, rad, SNOW_D)
		cv.draw_circle(c + Vector2(-1.0, -1.0), rad - 1.0, SNOW)
	var coal: Color = Color("#2E2A30")
	var twig: Color = Color("#6A4030")
	for sd in [-1.0, 1.0]:
		var base: Vector2 = at + Vector2(sd * 6.0, -22.0)
		var tip: Vector2 = base + Vector2(sd * 8.0, -6.0)
		cv.draw_line(base, tip, twig, 1.0)
		var mid: Vector2 = base.lerp(tip, 0.6).round()
		cv.draw_line(mid, mid + Vector2(0.0, -3.0), twig, 1.0)
		cv.draw_line(tip, tip + Vector2(sd * 2.0, 0.0), twig, 1.0)
	var head: Vector2 = at + Vector2(float(face), -32.0)
	cv.draw_rect(Rect2(head.x - 2.0, head.y - 1.0, 1.0, 2.0), coal)
	cv.draw_rect(Rect2(head.x + 1.0, head.y - 1.0, 1.0, 2.0), coal)
	var carrot: Color = Color("#F08A24")
	for k in 5:
		var cx: float = head.x + float(face) * (1.0 + float(k)) - (0.0 if face > 0 else 1.0)
		cv.draw_rect(Rect2(cx, head.y + 2.0, 1.0, 2.0 if k < 3 else 1.0), carrot)
	for by in [-25.0, -21.0, -17.0, -10.0]:
		cv.draw_rect(Rect2(at.x, at.y + by, 1.0, 1.0), coal)


## Высокая дверь чуть наискось, белая ручка-треугольник с контуром.
func _door(at: Vector2, h: float, col: Color) -> void:
	_poly(PackedVector2Array([at, at + Vector2(1.0, -h), at + Vector2(21.0, -h - 1.0), at + Vector2(23.0, 0.0)]), col, "plank")
	var k: Vector2 = at + Vector2(15.0, -h * 0.48)
	_poly(PackedVector2Array([k, k + Vector2(5.0, 0.0), k + Vector2(2.5, 4.0)]), Color("#FFF8EE"))


func _heart(c: Vector2) -> void:
	cv.draw_circle(c + Vector2(-2.0, 0.0), 2.5, Color("#ED1C24"))
	cv.draw_circle(c + Vector2(2.0, 0.0), 2.5, Color("#ED1C24"))
	cv.draw_colored_polygon(PackedVector2Array([c + Vector2(-4.5, 1.0), c + Vector2(4.5, 1.0), c + Vector2(0.0, 6.0)]), Color("#ED1C24"))


func _anvil_sign(c: Vector2) -> void:
	cv.draw_rect(Rect2(c.x - 9.0, c.y - 7.0, 18.0, 12.0), FRAME)
	cv.draw_rect(Rect2(c.x - 8.0, c.y - 6.0, 16.0, 10.0), Color("#F2E6CC"))
	cv.draw_rect(Rect2(c.x - 5.0, c.y - 3.0, 10.0, 2.0), Color("#5E6B78"))
	cv.draw_rect(Rect2(c.x - 2.0, c.y - 1.0, 4.0, 3.0), Color("#5E6B78"))


## Вывеска пекарни над дверью: на дощечке — вишнёвый пирог (как иконка предмета).
func _pie_sign(c: Vector2) -> void:
	cv.draw_rect(Rect2(c.x - 1.0, c.y - 12.0, 2.0, 4.0), FRAME)
	cv.draw_rect(Rect2(c.x - 13.0, c.y - 8.0, 26.0, 16.0), FRAME)
	cv.draw_rect(Rect2(c.x - 12.0, c.y - 7.0, 24.0, 14.0), Color("#F2E6CC"))
	# Корочка пирога — полукруг, под ним противень.
	cv.draw_rect(Rect2(c.x - 9.0, c.y + 3.0, 18.0, 2.0), Color("#8E5A34"))
	cv.draw_colored_polygon(PackedVector2Array([c + Vector2(-8.0, 3.0), c + Vector2(-7.0, -1.0),
			c + Vector2(-4.0, -3.0), c + Vector2(4.0, -3.0), c + Vector2(7.0, -1.0),
			c + Vector2(8.0, 3.0)]), Color("#E0A050"))
	cv.draw_rect(Rect2(c.x - 6.0, c.y - 2.0, 12.0, 1.0), Color("#F4C878"))
	for d in [Vector2(-4.0, 0.0), Vector2(0.0, -1.0), Vector2(4.0, 0.0)]:
		cv.draw_rect(Rect2(c + d - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color("#C8283A"))


## Полосатый навес над окном пекарни (красный и кремовый).
func _awning(at: Vector2, sz: float) -> void:
	var x0: float = at.x - 4.0
	var w: float = sz + 8.0
	var y: float = at.y - 7.0
	var k: int = 0
	var x: float = x0
	while x < x0 + w:
		var sw: float = minf(4.0, x0 + w - x)
		var col: Color = Color("#D8483E") if k % 2 == 0 else Color("#F6EAD2")
		cv.draw_rect(Rect2(x, y, sw, 5.0), col)
		cv.draw_rect(Rect2(x, y + 5.0, sw, 2.0), col.darkened(0.15))
		x += 4.0
		k += 1
	cv.draw_rect(Rect2(x0, y - 1.0, w, 1.0), Color("#8E3A30"))


func _sunflower(at: Vector2) -> void:
	cv.draw_line(at, at + Vector2(0.0, -34.0), PixelCanvas.edge(Color("#5CB88A")), 3.0)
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
			Vector2(w, -50.0), Vector2(w, 0.0)]), st["wall"], "stone")
	var dc: Vector2 = Vector2(door_x() + 11.0, -18.0)
	var dedge: Color = PixelCanvas.edge(st["door"])
	cv.draw_circle(dc, 16.0, dedge)
	cv.draw_circle(dc, 15.0, st["door"])
	cv.draw_rect(Rect2(dc.x - 15.0, dc.y, 30.0, 18.0), st["door"])
	cv.draw_rect(Rect2(dc.x - 16.0, dc.y, 1.0, 18.0), dedge)
	cv.draw_rect(Rect2(dc.x + 15.0, dc.y, 1.0, 18.0), dedge)
	cv.draw_rect(Rect2(dc.x + 7.0, dc.y + 2.0, 4.0, 4.0), Color("#E3B341"))
	_window(Vector2(14.0, -52.0), 22.0)
	var lamp: Vector2 = Vector2(w * 0.5 - 6.0, -44.0)
	cv.draw_line(lamp + Vector2(0.0, -10.0), lamp, FRAME, 1.0)
	cv.draw_circle(lamp, 6.0 + 0.6 * sin(_t * 4.0), Color(1.0, 0.9, 0.5, 0.35))
	cv.draw_circle(lamp, 3.0, WINDOW)
	for p in [Vector2(10.0, 0.0), Vector2(20.0, 0.0)]:
		_crystal(p, st["flower"])


# ------------------------------------------------------------------ ВНУТРИ

# ------------------------------------------------------------------ ДЕТАЛИ

func _smoke(at: Vector2, k: float) -> void:
	for i in 3:
		var ph: float = fmod(_t * 0.6 * k + float(i) * 0.33, 1.0)
		var p: Vector2 = at + Vector2(sin(ph * 6.0 + float(i)) * 3.0, -ph * 26.0)
		cv.draw_circle(p, 2.5 + ph * 3.0, Color(0.95, 0.92, 0.95, 0.55 * (1.0 - ph)))


## Искры из трубы Адского края: оранжевые точки летят вверх и гаснут.
func _embers(at: Vector2) -> void:
	for i in 4:
		var ph: float = fmod(_t * 0.9 + float(i) * 0.27, 1.0)
		var p: Vector2 = at + Vector2(sin(ph * 9.0 + float(i) * 2.0) * 4.0, -ph * 30.0)
		var c: Color = Color("#FFD86E") if ph < 0.4 else Color("#FF7A2E")
		c.a = 1.0 - ph
		cv.draw_rect(Rect2(p.round(), Vector2(1.0, 1.0)), c)


func _star(c: Vector2, r: float, col: Color) -> void:
	cv.draw_rect(Rect2(c.x - r, c.y - 0.5, r * 2.0 + 1.0, 1.0), col)
	cv.draw_rect(Rect2(c.x - 0.5, c.y - r, 1.0, r * 2.0 + 1.0), col)


func _crystal(at: Vector2, col: Color) -> void:
	cv.draw_colored_polygon(PackedVector2Array([at + Vector2(-3.0, 0.0), at + Vector2(0.0, -9.0), at + Vector2(3.0, 0.0)]), OUT)
	cv.draw_colored_polygon(PackedVector2Array([at + Vector2(-2.0, -1.0), at + Vector2(0.0, -7.0), at + Vector2(2.0, -1.0)]), col)
