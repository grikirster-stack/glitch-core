class_name VillageHouse
extends Node2D
## Домик Мурграда в стиле рисунка ребёнка (docs/cats.md): толстый чёрный контур,
## кирпич штрихами, крыша толстой полосой со свесами, высокая труба с дымком, окно
## 2×2 с жёлтым светом и крестом рамы, высокая дверь с белой ручкой, большой куст.
## На Лугу, в Снегу и в Горах дома жителей и героя — срубы по новому рисунку детей
## (cabin(): брёвна, арочные окна, плющ летом, снег, сосульки и снеговик зимой). У каждого
## сруба — облик хозяина (CABIN_LOOKS): свои брёвна, крыша, краска наличников, дверь и
## вещи у стены; по дому видно, чей он.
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
	# Костяной край (#1263): дома из песчаника, крыши выгоревшие на солнце.
	"bones": {"wall_mat": "stone", "wall_tint": Color("#D8B88A"), "tint": 0.6,
		"roofs": [Color("#B0704A"), Color("#9A6040"), Color("#C08A5A")]},
}

## Сруб по рисунку детей (лето и зима): стены из брёвен с торцами по углам, тонкая тёмная
## крыша со свесом, арочные окна с перекрестьем, круглое окошко во фронтоне, тёмная дверь.
## Летом с крыши и над дверью свисает плющ, зимой — снег шапкой, сосульки, снег на арках
## окон и снеговик у дома; в Горах — каменный цоколь и снег на крыше. Капсула Зелёнчика,
## нора разведчика и Город котиков — своей архитектуры.
const CABIN_BIOMES: Array = ["meadow", "snow", "mountains", "forest"]
const CABIN_KINDS: Array = ["elder", "smith", "hero", "garden", "stars"]
## Дверь и рамы сруба с рисунка детей — тёмное дерево (брёвна и крыша — CABIN_LOOKS).
const CABIN_DOOR: Color = Color("#56331F")
const CABIN_FRAME: Color = Color("#4A2C1C")

## Облик сруба по хозяину. Рисунок детей задаёт сам сруб — брёвна, арочные окна, тонкую
## крышу со свесом; а чей это дом, должно быть видно с другого конца улицы. Раньше четыре
## сруба подряд были одного коричневого цвета с одной тёмной крышей и отличались только
## размером: дом кузнеца от дома бабушки отличала одна табличка 18 px.
## У каждой профессии свои оттенки брёвен (наборы не пересекаются — соседи разные), своя
## крыша (цвет и кладка), своя краска наличников и двери, свои вещи у стены и свои
## затеи: крыльцо, балкон, флюгер, горн, теплица. Что именно выпало — решает сид дома,
## отдельным счётчиком (_look_rng): чертёж дома (signature) от облика не зависит.
##   roof_look: plank — доски (как на рисунке), scale — черепица чешуёй, slate — листы с
##   заклёпками, sod — дёрн с травой и цветами; door: plank, painted, window, iron, star.
const CABIN_LOOKS: Dictionary = {
	"elder": {
		"woods": [Color("#6E4A3A"), Color("#7A6258"), Color("#84563C")],
		"roofs": [Color("#6B4A7A"), Color("#5A4C82"), Color("#7C4A66")], "roof_look": "scale",
		"trim": Color("#C9AEE6"), "doors": ["window", "painted"],
		"props": ["bench", "yarn", "lantern", "pots"], "winter_props": ["bench", "lantern", "sled", "woodstack"],
		"porch": 0.75, "balcony": 0.7, "ridge": ["vane", "vane", "cat"]},
	"smith": {
		"woods": [Color("#8E5238"), Color("#6A4636"), Color("#9A5E40")],
		"roofs": [Color("#585A64"), Color("#4C505E"), Color("#66606C")], "roof_look": "slate",
		"trim": Color("#D8603E"), "doors": ["iron"],
		"props": ["anvil", "barrel", "coal", "horseshoe"], "winter_props": ["anvil", "barrel", "coal", "horseshoe"],
		"porch": 0.0, "balcony": 0.3, "ridge": [""]},
	"hero": {
		"woods": [Color("#8A5636")],
		"roofs": [Color("#5A3624"), Color("#6A3A2A")], "roof_look": "plank",
		"trim": Color("#F2A7C8"), "doors": ["plank"],
		"props": ["mailbox", "ball", "pots"], "winter_props": ["mailbox", "sled", "skis"],
		"porch": 0.0, "balcony": 0.0, "ridge": ["cat", "cat", ""]},
	"garden": {
		"woods": [Color("#B08A5A"), Color("#A9743F"), Color("#BC9466")],
		"roofs": [Color("#5E8A3E"), Color("#4E7C4E"), Color("#74903A")], "roof_look": "sod",
		"trim": Color("#A6E0BC"), "doors": ["painted", "window"],
		"props": ["pots", "can", "pumpkin", "crate"], "winter_props": ["crate", "sled", "shovel", "woodstack"],
		"porch": 0.5, "balcony": 0.4, "ridge": ["cat", "", ""]},
	"stars": {
		"woods": [Color("#6E6478"), Color("#7A6C72")],
		"roofs": [], "roof_look": "plank",
		"trim": Color("#9FB0E8"), "doors": ["star"],
		"props": ["scope", "lantern"], "winter_props": ["scope", "lantern"],
		"porch": 0.0, "balcony": 0.0, "ridge": [""]},
}
## Сид облика — отдельно от сида чертежа: новые затеи не сдвигают двери и окна.
const LOOK_SALT: int = 0x4C4F4F4B
## Вещи у стены: [ширина, высота] в px. Высокая под окно не влезет — встанет у глухой
## стены (место ищет _pick_props по занятому на фасаде).
const PROPS: Dictionary = {
	"bench": [22, 12], "yarn": [12, 11], "lantern": [5, 10], "pots": [21, 12],
	"anvil": [17, 13], "barrel": [13, 15], "coal": [14, 6], "horseshoe": [9, 30],
	"mailbox": [12, 19], "ball": [7, 7], "can": [12, 8], "pumpkin": [9, 8],
	"crate": [13, 12], "sled": [20, 7], "skis": [8, 26], "shovel": [6, 24],
	"woodstack": [17, 11], "scope": [15, 20],
}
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
## Особая постройка Города котиков (ставит World до generate): "hall" — ратуша с башней
## и часами у площадки котолёта. Пусто — обычный дом своего стиля.
var landmark: String = ""
## Пол дома: левый нижний угол корпуса в мировых px (низ стены = верх пола).
var floor_left: Vector2 = Vector2.ZERO
## Нора разведчика: крышка её колодца на уровне улицы, мировые px (верх доски — y; пусто — нет).
## По крышке ходят, как по уступу: мимо колодца — не провалишься, «вниз» — в нору, снизу по
## лиане — сквозь неё (#1424). Раньше колодец был открытой дырой посреди дороги главы 2.
var well_lid: Rect2 = Rect2()
## Толщина доски крышки, px.
const LID_TH: float = 4.0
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
	_ledges_stale = true


func _ready() -> void:
	add_to_group("village_house")
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	_t += delta
	if OnScreen.sees(self, _reach()):
		queue_redraw()
	_tick_window_glow()


## Габарит дома вместе с дымком над трубой (OnScreen).
func _reach() -> Rect2:
	if not _reach_box.has_area():
		_reach_box = _bounds().grow(40.0)
	return _reach_box


var _reach_box: Rect2 = Rect2()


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
	elif on and deco.has("clock") and int(_t * 2.0) != int((_t - get_process_delta_time()) * 2.0):
		_win_glow.queue_redraw()   # ночью циферблат ратуши светится: стрелки идут и на нём


func _draw_window_glow() -> void:
	var lc: PixelCanvas = PixelCanvas.live(_win_glow)
	for w in windows:
		if _window_hidden(w):
			continue
		var at: Vector2 = w[0]
		var sz: float = float(w[2])
		if String(w[1]) == "round":
			lc.draw_circle(at, sz, WINDOW)
			lc.draw_rect(Rect2(at.x - 1.0, at.y - sz, 2.0, sz * 2.0), frame_bar() if cabin() else FRAME)
			lc.draw_rect(Rect2(at.x - sz, at.y - 1.0, sz * 2.0, 2.0), frame_bar() if cabin() else FRAME)
			continue
		if cabin():
			var a: Rect2 = _arch_rect(at, sz)
			arch_fill(lc, a, WINDOW)
			lc.draw_rect(Rect2(a.position.x, a.end.y - 3.0, sz, 3.0), WINDOW.darkened(0.12))
			lc.draw_rect(Rect2(at.x + sz * 0.5 - 1.0, a.position.y, 2.0, a.size.y), frame_bar())
			lc.draw_rect(Rect2(at.x, a.position.y + sz * 0.5 + 3.0, sz, 2.0), frame_bar())
			continue
		lc.draw_rect(Rect2(at, Vector2(sz, sz)), WINDOW)
		lc.draw_rect(Rect2(at.x, at.y + sz - 3.0, sz, 3.0), WINDOW.darkened(0.12))
		lc.draw_rect(Rect2(at.x + sz * 0.5 - 1.0, at.y, 2.0, sz), FRAME)
		lc.draw_rect(Rect2(at.x, at.y + sz * 0.5 - 1.0, sz, 2.0), FRAME)
	if deco.has("clock"):
		# Часы ратуши ночью светятся, как окна: циферблат и стрелки — тем же рисунком.
		var keep = cv
		cv = lc
		_clock_face(deco["clock"])
		_clock_hands(deco["clock"])
		cv = keep


func s() -> Dictionary:
	return STYLES[clampi(style, 0, STYLES.size() - 1)]


## Дом — сруб по рисунку детей (луг, снег, горы; жители Мурграда и дом героя).
func cabin() -> bool:
	return Village.biome in CABIN_BIOMES and String(s()["arch"]) == "house" and String(s()["kind"]) in CABIN_KINDS


## Городской дом Города котиков: в несколько этажей, без свесов и участка (_generate_town).
func townhouse() -> bool:
	return String(s()["kind"]) == "town"


## Чем занят дом Города котиков: "hall" — ратуша, "bakery" — пекарня, лавка под навесом —
## "fish", "green", "bank" или "toys" (SHOP_TRADES), "home" — жилой дом. "" — не городской.
func trade() -> String:
	if landmark == "hall":
		return "hall"
	if String(s()["kind"]) == "bakery":
		return "bakery"
	if not townhouse():
		return ""
	if not deco.has("shop"):
		return "home"
	var k: int = AWNINGS.find(deco["shop"])
	return String(SHOP_TRADES[k]) if k >= 0 else "home"


## Сделать дом лавкой вида k (номер в SHOP_TRADES): навес — её цвета. Только городской дом
## с навесом; картинка фасада печётся заново.
func set_shop(k: int) -> void:
	if not deco.has("shop"):
		return
	deco["shop"] = AWNINGS[clampi(k, 0, AWNINGS.size() - 1)]
	_tex_out = null
	queue_redraw()


## Этажей в основном корпусе (городские дома — от двух до четырёх).
func floors() -> int:
	var n: int = 0
	for p in parts:
		if bool(p["main"]) and not bool(p.get("tower", false)):
			n += 1
	return maxi(1, n)


## Летний сруб (плющ) или зимний (снег, сосульки, снеговик). Сруб Ёлочного леса (#1245) —
## летний: плющ, а у стены поленница.
func season() -> String:
	if not cabin():
		return ""
	if Village.biome == "meadow" or Village.biome == "forest":
		return "summer"
	return "winter" if Village.biome == "snow" else "alpine"


## На скатах дома лежит снег (рисунок — _snow_heavy, _snow_cap и снег на навесе крыльца): у
## сруба в Снегу и в Горах и у каждого дома Снега. Купол — стекло, снега на нём нет. По
## снежному скату едут санки и лыжи (ledge_snowy, Player.on_snow; #1010).
func snowy_roof() -> bool:
	return (cabin() and season() != "summer") or Village.biome == "snow"


## Ширина корпуса, px.
func wall_w() -> float:
	return float(body_cols) * C


## Левый край двери от левого края корпуса, px.
func door_x() -> float:
	return door_left


## Дверь в мировых px (центр проёма у пола).
func door_pos() -> Vector2:
	return floor_left + Vector2(door_x() + DOOR_W * 0.5, -T)


## Есть второй этаж или мансарда (внутри — лесенка наверх).
func has_upper() -> bool:
	for p in parts:
		if int(p["r0"]) > 0:
			return true
	return false


## Колонки верхнего жилого этажа снаружи, [от, до) в клетках корпуса: у мансарды и второго
## этажа над домом с пристройкой они у́же корпуса. Башня ратуши — не этаж. Vector2i(-1, -1) —
## дом в один этаж.
func upper_cols() -> Vector2i:
	var top: Dictionary = {}
	for p in parts:
		if bool(p["main"]) and not bool(p.get("tower", false)) and int(p["r0"]) > 0 \
				and (top.is_empty() or int(p["r0"]) > int(top["r0"])):
			top = p
	if top.is_empty():
		return Vector2i(-1, -1)
	return Vector2i(int(top["c0"]), int(top["c1"]))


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
	if townhouse():
		return Vector2i(0, body_cols)   # городские дома стоят стена к стене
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
	_reach_box = Rect2()
	_ledges_stale = true
	chimney = {}
	garden = {}
	deco = {}
	pal = _palette(st, r, kind)
	if String(st["arch"]) == "burrow":
		body_cols = int(st["w"]) / int(C)
		main_c0 = 0
		main_c1 = body_cols
		door_left = wall_w() - 34.0
		return
	if kind == "town":
		_generate_town(r, budget)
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
	if cabin():
		_dress_cabin(kind)
	_plan_ladder()


## Городской дом (Город котиков): корпус во всю ширину участка, от двух до четырёх этажей,
## между этажами карниз, окна ровными рядами, внизу дверь и витрины — у лавок под полосатым
## навесом. Свесов и участка нет: дома стоят стена к стене, улица — кварталами. budget —
## ширина корпуса в клетках. Ратуша (landmark "hall") — два этажа с зубцами и башня с часами
## над входом: её видно от площадки котолёта.
const TOWN_COLS: Vector2i = Vector2i(5, 8)
const HALL_COLS: int = 9
const HALL_TOWER_COLS: int = 3
## Башня ратуши выше любого дома города: четыре этажа под двускатной крышей — до 16,4 клетки,
## три под крутой — до 15,2; башня со шпилем — 17,5.
const HALL_TOWER_ROWS: int = 8
## Навесы лавок: цвет полос (вторая полоса кремовая).
const AWNINGS: Array = [Color("#4A8EC8"), Color("#3E9E6A"), Color("#E0A030"), Color("#9A6AC8")]
## Чем занят дом под навесом — по его цвету (тот же порядок, что AWNINGS): рыбная лавка,
## зелёная лавка, банк и лавка игрушек. Что на вывеске снаружи, то и на прилавке внутри
## (HouseInterior, слова владельца: «банк — значит банк, магазин — значит магазин»).
const SHOP_TRADES: Array = ["fish", "green", "bank", "toys"]
## Какие лавки встают на улице первыми, считая от площади (World._place_city): банк — ближе
## всех, за ним остальные по кругу. Так в каждом городе есть лавка каждого вида.
const SHOP_ORDER: Array = [2, 0, 1, 3]


func _generate_town(r: RandomNumberGenerator, budget: int) -> void:
	var hall: bool = landmark == "hall"
	var cols: int = HALL_COLS if hall else clampi(budget, TOWN_COLS.x, TOWN_COLS.y)
	body_cols = cols
	main_c0 = 0
	main_c1 = cols
	var levels: int = 2 if hall else int([2, 2, 3, 3, 3, 4][r.randi_range(0, 5)])
	var top_roof: String = "flat" if hall else String(["flat", "flat", "gable", "gable", "steep", "shed_l", "shed_r"][r.randi_range(0, 6)])
	# Четыре этажа — без крутой крыши: выше башни ратуши дома не растут.
	if levels >= 4 and top_roof == "steep":
		top_roof = "gable"
	# Мансарда: верхний этаж у́же корпуса, под крутой крышей.
	var attic: bool = not hall and levels >= 3 and cols >= 6 and top_roof in ["gable", "steep"] and r.randf() < 0.4
	var top: Dictionary = {}
	for f in levels:
		var r0: int = 0 if f == 0 else FLOOR1_ROWS + (f - 1) * FLOOR2_ROWS
		var r1: int = FLOOR1_ROWS if f == 0 else r0 + FLOOR2_ROWS
		var last: bool = f == levels - 1
		var inset: int = 1 if attic and last else 0
		top = {"c0": inset, "c1": cols - inset, "r0": r0, "r1": r1, "roof": top_roof if last else "ledge",
				"rise": 0.0, "ov_l": 4.0, "ov_r": 4.0, "main": true, "crenel": hall, "ledge": 2.0}
		parts.append(top)
	var top_w: float = float(int(top["c1"]) - int(top["c0"])) * C
	match String(top["roof"]):
		"gable":
			top["rise"] = top_w * 0.5 * r.randf_range(0.6, 0.85)
		"steep":
			top["rise"] = top_w * 0.5 * r.randf_range(1.1, 1.3)
		"shed_l", "shed_r":
			top["rise"] = top_w * r.randf_range(0.25, 0.36)
	# Дверь: у ратуши посередине, под башней; у дома — в своём месте.
	var door_c: int = (cols - 2) / 2 if hall else r.randi_range(1, cols - 3)
	door_left = float(door_c) * C + 5.0
	door_h = 46.0
	# Башня ратуши: узкий высокий блок над входом, шпиль и часы.
	if hall:
		var t0: int = (cols - HALL_TOWER_COLS) / 2
		var base_r: int = int(top["r1"])
		var tower: Dictionary = {"c0": t0, "c1": t0 + HALL_TOWER_COLS, "r0": base_r, "r1": base_r + HALL_TOWER_ROWS,
				"roof": "steep", "rise": float(HALL_TOWER_COLS) * C * 0.5 * 1.7, "ov_l": 4.0, "ov_r": 4.0,
				"main": true, "tower": true, "crenel": false, "ledge": 2.0}
		parts.append(tower)
		deco["clock"] = Vector2((float(t0) + float(HALL_TOWER_COLS) * 0.5) * C, -(float(base_r) + float(HALL_TOWER_ROWS) - 2.0) * C)
		deco["flag"] = true
		windows.append([Vector2((float(t0) + float(HALL_TOWER_COLS) * 0.5) * C, -(float(base_r) + 1.6) * C), "round", 6.0])
	else:
		# Труба: на скате или на плоской крыше.
		if r.randf() < 0.7:
			var side_r: bool = r.randf() < 0.5
			if String(top["roof"]) == "shed_l":
				side_r = false
			elif String(top["roof"]) == "shed_r":
				side_r = true
			var tx0: float = float(top["c0"]) * C
			var cx: float = tx0 + top_w * (0.72 if side_r else 0.14)
			var line_y: float = _roof_y(top, cx + 8.0)
			chimney = {"x": cx, "w": 14.0, "top": line_y - r.randf_range(1.2, 1.9) * C, "base": line_y + 8.0, "smoke": 1.0}
	# Первый этаж: витрины во всех слотах мимо двери.
	var c: int = 0
	var shop: bool = not hall and r.randf() < 0.5
	while c + 2 <= cols:
		if c + 2 <= door_c or c >= door_c + 2:
			windows.append([Vector2(float(c) * C + 3.0, -float(FLOOR1_ROWS) * C + 12.0), "sq", 26.0])
			c += 2
		elif c < door_c:
			c += 1
		else:
			c = door_c + 2
	if shop:
		deco["shop"] = AWNINGS[r.randi_range(0, AWNINGS.size() - 1)]
	# Верхние этажи: окна ровным рядом, под некоторыми — ящик с цветами или балкончик.
	var balconies: Array = []
	for p in parts:
		if int(p["r0"]) == 0 or bool(p.get("tower", false)):
			continue
		var p0: int = int(p["c0"])
		var p1: int = int(p["c1"])
		var slots: int = (p1 - p0) / 2
		var off: float = (float(p1 - p0) * C - float(slots) * 2.0 * C) * 0.5
		var want_balcony: bool = r.randf() < 0.35
		for k in slots:
			var ux: float = float(p0) * C + off + float(k) * 2.0 * C + 4.0
			var uy: float = -float(p["r1"]) * C + 10.0
			windows.append([Vector2(ux, uy), "sq", 24.0])
			if want_balcony and (slots < 3 or k == slots / 2):
				balconies.append(Rect2(ux - 5.0, uy + 17.0, 34.0, 10.0))
			elif r.randf() < 0.3:
				flower_boxes.append([Vector2(ux - 3.0, uy + 25.0), 30.0])
	deco["balconies"] = balconies
	# Круглое окошко во фронтоне.
	if String(top["roof"]) in ["gable", "steep"] and float(top["rise"]) > 30.0 and not hall:
		var mid: float = (float(top["c0"]) + float(top["c1"])) * 0.5 * C
		windows.append([Vector2(mid, -float(top["r1"]) * C - float(top["rise"]) * 0.42), "round", 6.0])
	deco["bigbush"] = 0
	if not hall:
		_pick_sill_kitten()


## Котёнок в окне (#1010): у городского дома — через раз, в окне верхнего этажа без балкончика
## (перила закрыли бы его). Жребий — своим ГСЧ от сида дома: остальной фасад не сдвигается.
## deco "sill_kitten" — [номер окна, окрас, стекло: 0 — левое нижнее, 1 — правое нижнее].
const SILL_KITTEN_CHANCE: float = 0.45
const SILL_SALT: int = 0x53494C4C   # «SILL»


func _pick_sill_kitten() -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = _seed ^ SILL_SALT
	if r.randf() >= SILL_KITTEN_CHANCE:
		return
	var free: Array = []
	for k in windows.size():
		var w: Array = windows[k]
		var at: Vector2 = w[0]
		if String(w[1]) != "sq" or at.y > -float(FLOOR1_ROWS) * C:
			continue
		var glass: Rect2 = Rect2(at, Vector2(float(w[2]), float(w[2])))
		var railed: bool = false
		for b in deco.get("balconies", []):
			railed = railed or (b as Rect2).intersects(glass)
		if not railed:
			free.append(k)
	if free.is_empty():
		return
	deco["sill_kitten"] = [int(free[r.randi_range(0, free.size() - 1)]), Avatar.random_cat_look(r), r.randi_range(0, 1)]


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
		# Облик сруба — по хозяину и по сиду дома, своим счётчиком (без бросков r: чертёж тот же).
		var lr: RandomNumberGenerator = _look_rng(0)
		var cl: Dictionary = CABIN_LOOKS.get(kind, CABIN_LOOKS["hero"])
		var woods: Array = cl["woods"]
		var wood: Color = woods[lr.randi_range(0, woods.size() - 1)]
		p["wall"] = wood
		p["line"] = wood.darkened(0.3)
		p["wall_mat"] = "logs"
		var cabin_roofs: Array = cl["roofs"]
		if not cabin_roofs.is_empty():
			p["roof"] = cabin_roofs[lr.randi_range(0, cabin_roofs.size() - 1)]
		p["roof_line"] = (p["roof"] as Color).darkened(0.18)
		p["roof_look"] = String(cl["roof_look"])
		p["trim"] = cl["trim"]
		var doors: Array = cl["doors"]
		p["door_look"] = String(doors[lr.randi_range(0, doors.size() - 1)])
		# Крашеная дверь — в цвет наличников, потемнее; прочие — тёмное дерево, как на рисунке.
		p["door"] = (cl["trim"] as Color).darkened(0.38) if String(p["door_look"]) in ["painted", "star"] else CABIN_DOOR
		p["window"] = WINDOW
	return p


## Счётчик облика этого дома: свой на каждую затею (salt), от сида чертежа отдельно.
func _look_rng(salt: int) -> RandomNumberGenerator:
	var lr: RandomNumberGenerator = RandomNumberGenerator.new()
	lr.seed = _seed ^ LOOK_SALT ^ (salt * 0x9E3779B1)
	return lr


## Цвет наличников, ставен и рам этого сруба (у прочих домов — тёмная рама).
func trim() -> Color:
	return pal.get("trim", CABIN_FRAME)


## Перекрестье рамы и подоконник: краска наличника потемнее (или тёмная рама).
func frame_bar() -> Color:
	var tr: Color = trim()
	return tr.darkened(0.42) if tr != CABIN_FRAME else CABIN_FRAME


## Наряд сруба: крыльцо, балкон, флюгер, ставни, вещи у стены, горн кузнеца и теплица
## садовницы. Только рисунок — чертёж (parts, окна, дверь, участок) не меняется.
func _dress_cabin(kind: String) -> void:
	var cl: Dictionary = CABIN_LOOKS.get(kind, CABIN_LOOKS["hero"])
	var lr: RandomNumberGenerator = _look_rng(1)
	var top: Dictionary = _top_part()
	var ground: Dictionary = _ground_main()
	# Крыльцо с навесом на столбиках — где над дверью нет вывески.
	deco["porch"] = lr.randf() < float(cl["porch"])
	# Балкон — у второго этажа во всю ширину (без карниза между этажами).
	var flush: bool = top != ground and String(ground["roof"]) == "none"
	deco["balcony"] = flush and lr.randf() < float(cl["balcony"])
	# Конёк: котик или флюгер-рыбка на гребне двускатной крыши.
	var ridges: Array = cl["ridge"]
	var ridge: String = String(ridges[lr.randi_range(0, ridges.size() - 1)])
	deco["ridge"] = ridge if String(top["roof"]) in ["gable", "steep"] and float(top["rise"]) > 26.0 else ""
	# Пристройка по ремеслу: у кузнеца — горн под навесом, у садовницы — теплица.
	deco["wing_look"] = {"smith": "forge", "garden": "greenhouse"}.get(kind, "") if wing_side() != 0 else ""
	if String(deco["wing_look"]) == "forge":
		var wrc: Rect2 = _rect(_wing_part())
		deco["forge_x"] = roundf(wrc.position.x + wrc.size.x * 0.5)   # огонь в горне — живой (_draw_live)
	_pick_shutters(lr)
	_pick_props(cl, lr)


## Верхний блок основного корпуса (у одноэтажного — он же первый этаж).
func _top_part() -> Dictionary:
	var top: Dictionary = {}
	for p in parts:
		if bool(p["main"]) and (top.is_empty() or int(p["r0"]) > int(top["r0"])):
			top = p
	return top


## Первый этаж основного корпуса.
func _ground_main() -> Dictionary:
	for p in parts:
		if bool(p["main"]) and int(p["r0"]) == 0:
			return p
	return parts[0]


## Блок пристройки (пусто — пристройки нет).
func _wing_part() -> Dictionary:
	for p in parts:
		if not bool(p["main"]):
			return p
	return {}


## Окно w — в пристройке, которая нарисована по-своему (горн, теплица): его не рисуем.
func _window_hidden(w: Array) -> bool:
	if String(deco.get("wing_look", "")) == "":
		return false
	var wing: Dictionary = _wing_part()
	if wing.is_empty():
		return false
	var x: float = (w[0] as Vector2).x + (0.0 if String(w[1]) == "round" else float(w[2]) * 0.5)
	return x >= float(wing["c0"]) * C and x <= float(wing["c1"]) * C


## Что занято на фасаде: рамы окон и дверь с крыльцом (для ставен и вещей у стены).
func _facade_busy() -> Array:
	var busy: Array = []
	for w in windows:
		if _window_hidden(w):
			continue
		var at: Vector2 = w[0]
		var sz: float = float(w[2])
		if String(w[1]) == "round":
			busy.append(Rect2(at.x - sz - 3.0, at.y - sz - 3.0, sz * 2.0 + 6.0, sz * 2.0 + 6.0))
		else:
			busy.append(_arch_rect(at, sz).grow(3.0))
	var door_pad: float = 9.0 if bool(deco.get("porch", false)) else 3.0
	busy.append(Rect2(door_left - door_pad, -door_h - 14.0, DOOR_W + door_pad * 2.0, door_h + 14.0))
	for b in flower_boxes:
		busy.append(Rect2(b[0], Vector2(float(b[1]), 7.0)).grow(1.0))
	if bool(deco.get("anvil", false)):
		busy.append(Rect2(_anvil_sign_at() - Vector2(9.0, 7.0), Vector2(18.0, 12.0)).grow(1.0))
	return busy


## Где висит табличка кузнеца: справа от двери, а если там край стены — слева. У сруба
## табличка не закрывает окно: занято с обеих сторон — висит над дверью.
func _anvil_sign_at() -> Vector2:
	var ax: float = door_left + DOOR_W + 14.0
	if ax > float(main_c1) * C - 12.0:
		ax = door_left - 14.0
	if not cabin():
		return Vector2(ax, -40.0)
	for cx in [door_left + DOOR_W + 14.0, door_left - 14.0]:
		var sign: Rect2 = Rect2(cx - 10.0, -48.0, 20.0, 14.0)
		var free: bool = sign.position.x >= float(main_c0) * C + 2.0 and sign.end.x <= float(main_c1) * C - 2.0
		for w in windows:
			var at: Vector2 = w[0]
			var sz: float = float(w[2])
			var wr: Rect2 = Rect2(at.x - sz - 2.0, at.y - sz - 2.0, sz * 2.0 + 4.0, sz * 2.0 + 4.0) if String(w[1]) == "round" \
					else _arch_rect(at, sz).grow(2.0)
			if wr.intersects(sign):
				free = false
		if free:
			return Vector2(cx, -40.0)
	return Vector2(door_left + DOOR_W * 0.5, -door_h - 10.0)


## Ставни — у арочных окон, где сбоку есть место (не у соседнего окна и не у двери).
func _pick_shutters(lr: RandomNumberGenerator) -> void:
	var out: Array = []
	var busy: Array = _facade_busy()
	var want: bool = lr.randf() < 0.8
	for w in windows:
		if not want or String(w[1]) != "sq" or _window_hidden(w):
			continue
		var a: Rect2 = _arch_rect(w[0], float(w[2]))
		var part: Dictionary = _part_at(Vector2(a.get_center().x, a.end.y - 2.0))
		if part.is_empty():
			continue
		var rc: Rect2 = _rect(part)
		for side in [-1.0, 1.0]:
			var sh: Rect2 = Rect2(a.position.x - 9.0 if side < 0.0 else a.end.x + 3.0, a.position.y + 6.0, 6.0, a.size.y - 6.0)
			if sh.position.x < rc.position.x + 2.0 or sh.end.x > rc.end.x - 2.0:
				continue
			var free: bool = true
			for b in busy:
				if (b as Rect2).intersects(sh.grow(1.0)) and not (b as Rect2).encloses(a):
					free = false
			if free:
				out.append(sh)
	deco["shutters"] = out


## Блок дома, в чьей стене лежит точка pt (пусто — мимо).
func _part_at(pt: Vector2) -> Dictionary:
	for p in parts:
		if _rect(p).has_point(pt):
			return p
	return {}


## Вещи у стены: от одной до трёх из набора профессии, каждая в своём месте первого
## этажа — под окном (низкие) или у глухой стены (и высокие тоже), мимо двери.
func _pick_props(cl: Dictionary, lr: RandomNumberGenerator) -> void:
	var names: Array = (cl["winter_props"] if season() != "summer" else cl["props"]).duplicate()
	for k in range(names.size() - 1, 0, -1):
		var j: int = lr.randi_range(0, k)
		var t = names[k]
		names[k] = names[j]
		names[j] = t
	var busy: Array = _facade_busy()
	var placed: Array = []
	var taken: Array = []
	var want: int = lr.randi_range(1, 3)
	for nm in names:
		if placed.size() >= want:
			break
		var spec: Array = PROPS[String(nm)]
		var pw: float = float(spec[0])
		var ph: float = float(spec[1])
		var spots: Array = []
		for p in parts:
			if int(p["r0"]) != 0 or (not bool(p["main"]) and String(deco.get("wing_look", "")) != ""):
				continue
			var rc: Rect2 = _rect(p)
			var x: float = rc.position.x + 4.0
			while x + pw <= rc.end.x - 4.0:
				var box: Rect2 = Rect2(x, -ph, pw, ph)
				var ok_spot: bool = true
				for b in busy:
					if (b as Rect2).intersects(box.grow(1.0)):
						ok_spot = false
				for tk in taken:
					if (tk as Rect2).intersects(box.grow(3.0)):
						ok_spot = false
				if ok_spot:
					spots.append(x)
				x += 3.0
		if spots.is_empty():
			continue
		var px: float = float(spots[lr.randi_range(0, spots.size() - 1)])
		placed.append([String(nm), px])
		taken.append(Rect2(px, -ph, pw, ph))
	deco["props"] = placed


## Облик дома одной строкой (проверки «по дому видно, чей он» и галерея tools/house_gallery.gd).
func look_line() -> String:
	if not cabin():
		return "%s/%s" % [(pal.get("wall", Color.BLACK) as Color).to_html(false), (pal.get("roof", Color.BLACK) as Color).to_html(false)]
	var names: PackedStringArray = PackedStringArray()
	for pr in deco.get("props", []):
		names.append(String(pr[0]))
	return "%s/%s:%s/%s/%s%s%s%s%s sh%d %s" % [(pal["wall"] as Color).to_html(false), (pal["roof"] as Color).to_html(false),
			String(pal.get("roof_look", "")), (trim()).to_html(false), String(pal.get("door_look", "")),
			" porch" if bool(deco.get("porch", false)) else "", " balcony" if bool(deco.get("balcony", false)) else "",
			(" " + String(deco["ridge"])) if String(deco.get("ridge", "")) != "" else "",
			(" " + String(deco["wing_look"])) if String(deco.get("wing_look", "")) != "" else "",
			(deco.get("shutters", []) as Array).size(), ",".join(names)]


# ------------------------------------------------------------------ УСТУПЫ (ADR-026)
## Уступы дома, на которых стоит котик (World.move_hero). Каждый — ломаная в мировых px,
## слева направо: ровная (подоконник, карниз, балкон, труба) или наклонная (скат крыши,
## навес крыльца, купол). Что нарисовано как опора — то и держит:
##   городской дом — подоконники витрин, навесы лавок, карнизы между этажами, верх стены под
##     крышей, балкончики, скаты и труба;
##   домик Мурграда и пекарня — подоконники всех окон, верх стены каждой части, карниз,
##     навес, балкон и навес крыльца сруба, скаты, макушка купола и труба.
## У норы разведчика уступов нет. Считаются один раз: дом переставили или собрали заново —
## заново и они (_ledges_stale).
var _ledges: Array = []
var _ledges_stale: bool = true
var _ledge_span: Vector2 = Vector2.ZERO
## Уступы под снегом, по номерам в _ledges: 1 — скат крыши или навес крыльца дома со снегом
## на крыше (snowy_roof). Считаются вместе с уступами.
var _ledge_snow: PackedByteArray = PackedByteArray()
## Верх стены под крышей и карниз: уступ на столько px выше линии этажа — по верхней кромке
## нарисованного карниза. У плоской крыши плита нарисована выше, но уступ тот же: иначе с
## карниза под ней было бы не допрыгнуть (этаж — 48 px, прыжок котика — чуть больше 49).
const LEDGE_RISE: float = 3.0
## Купол: по нему ходят не дальше стольких градусов от макушки (ниже стекло круче 45°), а
## дуга собрана из стольких отрезков.
const DOME_WALK: float = 54.0
const DOME_STEPS: int = 6


func ledges() -> Array:
	if not _ledges_stale:
		return _ledges
	_ledges_stale = false
	_ledges = []
	_ledge_span = Vector2(floor_left.x, floor_left.x)
	var snowy: Array = []
	var local: Array = _local_ledges(snowy)
	_ledge_snow = PackedByteArray()
	_ledge_snow.resize(local.size())
	for i in snowy:
		_ledge_snow[int(i)] = 1
	var lo: float = INF
	var hi: float = -INF
	for l in local:
		var from: PackedVector2Array = l
		var to: PackedVector2Array = PackedVector2Array()
		for pt in from:
			to.append(pt + floor_left)
		_ledges.append(to)
		lo = minf(lo, to[0].x)
		hi = maxf(hi, to[to.size() - 1].x)
	if not _ledges.is_empty():
		_ledge_span = Vector2(lo, hi)
	return _ledges


## Уступ номер i в ledges() — под снегом: скат крыши или навес крыльца дома, у которого на
## крыше снег (snowy_roof). По нему едут санки и лыжи (Player.on_snow; #1010).
func ledge_snowy(i: int) -> bool:
	ledges()
	return i >= 0 and i < _ledge_snow.size() and _ledge_snow[i] != 0


## Уступы дома у самого дома (px от левого нижнего угла корпуса) — вместе со ступеньками
## приставной лестницы (ladder). В snowy дописываются номера снежных уступов (ledge_snowy).
func _local_ledges(snowy: Array = []) -> Array:
	var local: Array = []
	var snow: bool = snowy_roof()
	if String(s()["arch"]) == "burrow":
		if well_lid.has_area():
			var at: Vector2 = well_lid.position - floor_left
			local.append(PackedVector2Array([at, at + Vector2(well_lid.size.x, 0.0)]))
		return local
	var town: bool = townhouse()
	var th: float = _roof_th()
	for p in parts:
		var rc: Rect2 = _rect(p)
		var roof: String = String(p["roof"])
		if roof == "none":
			continue   # этаж под таким же широким этажом: между ними ничего не нарисовано
		# Верх стены: карниз между этажами, плита плоской крыши или линия под скатом.
		var out_l: float = float(p.get("ledge", 2.0))
		var out_r: float = out_l
		if roof == "ledge":
			out_l = float(p.get("ledge", 8.0))
			out_r = out_l
		elif roof == "flat":
			out_l = float(p["ov_l"]) * 0.5
			out_r = float(p["ov_r"]) * 0.5
		local.append(_flat(rc.position.y - LEDGE_RISE, rc.position.x - out_l, rc.end.x + out_r))
		# Скат — верхняя кромка полосы крыши вместе со свесами; у купола — его макушка.
		var line: PackedVector2Array = _roof_line(p)
		if not line.is_empty():
			var slope: PackedVector2Array = PackedVector2Array()
			for pt in line:
				slope.append(pt + Vector2(0.0, -th * 0.4))
			if snow:
				snowy.append(local.size())
			local.append(slope)
		elif roof == "dome" or roof == "obs":
			local.append(_dome_line(p))
	var first_floor: float = -float(FLOOR1_ROWS) * C
	var awning: bool = deco.has("shop") or bool(deco.get("pie", false))
	for w in windows:
		if String(w[1]) != "sq" or _window_hidden(w):
			continue
		var at: Vector2 = w[0]
		var sz: float = float(w[2])
		var low: bool = at.y > first_floor
		# В городе подоконник держит только у витрин: выше — карнизы и балкончики.
		if town and not low:
			continue
		local.append(_sill_ledge(at, sz))
		# Навес лавки и пекарни — его тёмная верхняя кромка.
		if low and awning:
			local.append(_flat(at.y - 8.0, at.x - 4.0, at.x + sz + 4.0))
	for b in deco.get("balconies", []):
		var br: Rect2 = b
		local.append(_flat(br.end.y - 3.0, br.position.x, br.end.x))
	if bool(deco.get("balcony", false)):
		var deck: Rect2 = _rect(_top_part())
		local.append(_flat(deck.end.y - 2.0, deck.position.x - 5.0, deck.end.x + 5.0))
	if bool(deco.get("porch", false)):
		if snow:
			snowy.append(local.size())
		local.append(_porch_line())
	if not chimney.is_empty():
		var cx: float = float(chimney["x"])
		local.append(_flat(chimney_top() - floor_left.y, cx - 3.0, cx + float(chimney["w"]) + 3.0))
	for y in ladder.get("rungs", PackedFloat32Array()):
		local.append(_flat(float(y), float(ladder["x0"]), float(ladder["x1"])))
	return local


# ------------------------------------------------------------------ ПРИСТАВНАЯ ЛЕСТНИЦА (#1010)
## У домика Мурграда, на крышу которого с земли не залезть (обсерватория, капсула без
## пристройки, кузня с круглыми окнами без подоконников), к стене приставлена лестница. Её
## ступеньки — уступы: по ним лезут прыжками с «вверх», как по карнизам, через LADDER_STEP px
## и не реже — до верха стены, оттуда — на крышу. Туда же забирается котёнок (Game.spawn_kitten).
## ladder: {"x0", "x1" — края лестницы, "top" — верх тетив (верх стены), "rungs" — высоты
## ступенек, на которых стоят; px от левого нижнего угла корпуса}. Пусто — лестницы нет.
var ladder: Dictionary = {}
const LADDER_W: float = 14.0
## Лестница заходит на стену на столько px: верхняя ступенька — под самым краем верха стены.
const LADDER_LEAN: float = 6.0
const LADDER_STEP: float = 40.0


## Нужна ли дому лестница и где ей стоять: по чертежу, без клеток мира (у всех игроков одна).
func _plan_ladder() -> void:
	ladder = {}
	_ledges_stale = true
	if townhouse() or String(s()["arch"]) == "burrow" or parts.is_empty():
		return
	var lines: Array = _local_ledges()
	var goal: float = _rect(_top_part()).position.y - LEDGE_RISE
	if _reach_local(lines, false) <= goal + 0.5:
		return
	# Лучше лестница, по которой лезут только вверх — прыжок за прыжком, как по карнизам; если такой
	# нет — та, с которой на крышу попадают, сойдя на карниз пониже.
	var anchors: Array = [_rect(_top_part()), _rect(_ground_main())]
	for up_only in [true, false]:
		for side in _ladder_sides():
			for rc in anchors:
				var plan: Dictionary = _ladder_at(int(side), rc)
				var with: Array = lines.duplicate()
				for y in plan["rungs"]:
					with.append(_flat(float(y), float(plan["x0"]), float(plan["x1"])))
				if _reach_local(with, bool(up_only)) <= goal + 0.5:
					ladder = plan
					_ledges_stale = true
					return


## С какой стороны корпуса ставить лестницу: где нет пристройки, садика и большого куста;
## сначала слева.
func _ladder_sides() -> Array:
	var out: Array = []
	for side in [-1, 1]:
		if wing_side() == side or (not garden.is_empty() and int(garden["side"]) == side) \
				or int(deco.get("bigbush", 0)) == side:
			continue
		out.append(side)
	if out.is_empty():
		out = [-1, 1]
	return out


## Лестница у края rc со стороны side: заходит на стену на LADDER_LEAN px, тетивы — от земли до
## верха стены верхнего блока; ступеньки — поровну, не реже LADDER_STEP.
func _ladder_at(side: int, rc: Rect2) -> Dictionary:
	var x0: float = rc.position.x - LADDER_W + LADDER_LEAN if side < 0 else rc.end.x - LADDER_LEAN
	var top: float = _rect(_top_part()).position.y - LEDGE_RISE
	var n: int = int(ceilf(-top / LADDER_STEP)) - 1
	var rungs: PackedFloat32Array = PackedFloat32Array()
	for k in range(1, n + 1):
		rungs.append(roundf(top * float(k) / float(n + 1)))
	return {"x0": x0, "x1": x0 + LADDER_W, "top": top, "rungs": rungs, "side": side}


## Как высоко с земли (y = 0) залезает котик по уступам lines (у дома, px) — прыжками с «вверх»
## с места и шагом по уступу, как climb_spot, но по чертежу: клетки мира не мешают. up_only —
## только вверх: прыжок сажает на самый высокий уступ, до которого достаёт (как в игре), а сойти
## с уступа на нижний нельзя. Наименьший y достижимого уступа; земля — 0.
func _reach_local(lines: Array, up_only: bool) -> float:
	if lines.is_empty():
		return 0.0
	var half: float = CLIMB_BODY.x * 0.5
	var x0: float = INF
	var x1: float = -INF
	for l in lines:
		x0 = minf(x0, (l as PackedVector2Array)[0].x)
		x1 = maxf(x1, (l as PackedVector2Array)[(l as PackedVector2Array).size() - 1].x)
	x0 = floorf(x0) - 8.0
	var cols: int = int(ceilf(x1) - x0) + 9
	var ys: Array = []
	for l in lines:
		var column: PackedFloat32Array = PackedFloat32Array()
		column.resize(cols)
		for n in cols:
			column[n] = World.ledge_y(l, x0 + float(n), half)
		ys.append(column)
	var got: Dictionary = {}
	var queue: Array = [-1]
	var best: float = 0.0
	while not queue.is_empty():
		var i: int = queue.pop_back()
		for n in cols:
			var from: float = 0.0 if i < 0 else float(ys[i][n])
			if from == INF:
				continue
			var hits: Array = []
			if up_only:
				# Прыжок с «вверх» сажает на самый высокий уступ в досягаемости.
				var top_j: int = -1
				var top_y: float = from - 2.0
				for j in lines.size():
					var y: float = float(ys[j][n])
					if j != i and y != INF and y < top_y and y >= from - CLIMB_HOP:
						top_y = y
						top_j = j
				if top_j >= 0:
					hits.append(top_j)
			else:
				for j in lines.size():
					var to: float = float(ys[j][n])
					if to != INF and to >= from - CLIMB_HOP:
						hits.append(j)
			for j in hits:
				if got.has(j):
					continue
				got[j] = true
				queue.append(j)
				best = minf(best, line_top(lines[j]))
	return best


## Приставная лестница: две тетивы от земли чуть выше верха стены и перекладины через 8 px —
## на высотах ступенек, где стоят, — тоже.
func _draw_ladder() -> void:
	if ladder.is_empty():
		return
	var x0: float = float(ladder["x0"])
	var x1: float = float(ladder["x1"])
	var top: float = float(ladder["top"]) - 6.0
	var wood: Color = Color("#B08258")
	var dark: Color = Color("#6A4030")
	var ys: Array = []
	var y: float = -6.0
	while y > top + 2.0:
		ys.append(y)
		y -= 8.0
	for r in ladder.get("rungs", PackedFloat32Array()):
		if not ys.has(float(r)):
			ys.append(float(r))
	for ry in ys:
		cv.draw_rect(Rect2(x0 + 1.0, float(ry) - 1.0, x1 - x0 - 2.0, 3.0), OUT)
		cv.draw_rect(Rect2(x0 + 2.0, float(ry), x1 - x0 - 4.0, 1.0), wood)
	for rx in [x0, x1 - 3.0]:
		cv.draw_rect(Rect2(rx, top, 3.0, -top), OUT)
		cv.draw_rect(Rect2(rx + 1.0, top + 1.0, 1.0, -top - 1.0), wood)
	cv.draw_rect(Rect2(x0, top, 3.0, 1.0), dark)
	cv.draw_rect(Rect2(x1 - 3.0, top, 3.0, 1.0), dark)


## Ровный уступ высоты y от x0 до x1 (px от левого нижнего угла корпуса).
static func _flat(y: float, x0: float, x1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y), Vector2(x1, y)])


## Подоконник окна at размера sz: у сруба — доска пошире рамы (_arch_window), у прочих домов —
## доска под рамой (_sill) или ящик с цветами на её месте.
func _sill_ledge(at: Vector2, sz: float) -> PackedVector2Array:
	if cabin():
		return _flat(at.y + sz + 1.0, at.x - 4.0, at.x + sz + 4.0)
	return _flat(at.y + sz + 2.0, at.x - 2.0, at.x + sz + 2.0)


## Под окном at висит ящик с цветами: подоконник там не рисуем — котик стоит на ящике.
func _boxed(at: Vector2, sz: float) -> bool:
	for b in flower_boxes:
		var box: Vector2 = b[0]
		if absf(box.x - (at.x - 3.0)) < 2.0 and box.y >= at.y + sz - 2.0 and box.y <= at.y + sz + 6.0:
			return true
	return false


## Макушка купола (капсула Зелёнчика, обсерватория) ломаной: DOME_WALK градусов в обе стороны.
func _dome_line(p: Dictionary) -> PackedVector2Array:
	var c: Vector2 = _dome_center(p)
	var rad: float = _dome_rad(p)
	var line: PackedVector2Array = PackedVector2Array()
	for k in DOME_STEPS + 1:
		var a: float = deg_to_rad(lerpf(-DOME_WALK, DOME_WALK, float(k) / float(DOME_STEPS)))
		line.append(c + Vector2(sin(a), -cos(a)) * rad)
	return line


func _dome_center(p: Dictionary) -> Vector2:
	var rc: Rect2 = _rect(p)
	return Vector2(rc.position.x + rc.size.x * 0.5, rc.position.y + 2.0)


func _dome_rad(p: Dictionary) -> float:
	return _rect(p).size.x * 0.5 - 4.0


## Навес крыльца сруба: верхняя кромка его двускатной крыши (левый свес, конёк, правый свес).
func _porch_line() -> PackedVector2Array:
	var x0: float = door_left - 8.0
	var x1: float = door_left + DOOR_W + 8.0
	var eave: float = -door_h - 3.0
	var peak: float = -door_h - 10.0
	return PackedVector2Array([Vector2(x0 - 3.0, eave + 1.0), Vector2(door_left + DOOR_W * 0.5, peak - 1.0),
			Vector2(x1 + 3.0, eave + 1.0)])


## Самая высокая точка ломаной уступа (наименьший y).
static func line_top(line: PackedVector2Array) -> float:
	var top: float = INF
	for pt in line:
		top = minf(top, pt.y)
	return top


## Уклон ломаной под x со знаком: на сколько px она опускается за 1 px хода вправо (меньше
## нуля — поднимается). Мячик катится туда, куда скат опускается.
static func line_dy(line: PackedVector2Array, x: float) -> float:
	for i in line.size() - 1:
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		if x <= b.x or i == line.size() - 2:
			return (b.y - a.y) / maxf(b.x - a.x, 0.001)
	return 0.0


## Уклон ломаной под x: на сколько px она поднимается или опускается за 1 px хода (0 — ровно).
static func line_slope(line: PackedVector2Array, x: float) -> float:
	for i in line.size() - 1:
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		if x <= b.x or i == line.size() - 2:
			return absf(b.y - a.y) / maxf(b.x - a.x, 0.001)
	return 0.0


## Карниз башни ратуши в мировых px — Vector3(y, x0, x1); у дома без башни y = INF. С крыши
## до него не допрыгнуть: на башню прилетают пером ночной птицы или на элитрах. Встал на
## карниз или на шпиль над ним — нашёл секретик (spire_key, Player._spire_secret).
func tower_ledge() -> Vector3:
	for p in parts:
		if not bool(p.get("tower", false)):
			continue
		var rc: Rect2 = _rect(p)
		var lo: float = float(p.get("ledge", 2.0))
		return Vector3(rc.position.y - LEDGE_RISE + floor_left.y, rc.position.x - lo + floor_left.x,
				rc.end.x + lo + floor_left.x)
	return Vector3(INF, 0.0, 0.0)


## Прыжок котика с места с подтягиванием достаёт уступ на столько px выше ступней: прыжок —
## 49 px, подтягивание — 6 (World.LEDGE_MANTLE), полпикселя — запас.
const CLIMB_HOP: float = 54.5
## Тело котика, px (Player.SIZE; класс героя здесь не называем — цикл зависимостей).
const CLIMB_BODY: Vector2 = Vector2(12.0, 22.0)
## Прыжок вверх с опоры на уступ засчитан, когда мест для него — не меньше стольких столбцов
## подряд (px): в щель уже этой ребёнок не попадёт. Фонарь под карнизом или стена соседа
## оставляют над навесом узкую щель — по ней малыш на крышу не садится (сценарий kitten_roof,
## сид 9001: щель в 3 px над навесом дома в Городе котиков).
const CLIMB_ROOM: int = 5


## Котик в столбце x перебирается между опорой и уступом над ней (мировые y, выше — меньше):
## от макушки котика на верхнем до его ступней на нижнем нет твёрдых клеток мира. Прыжку
## ничто не мешает, и встать наверху есть куда. Фонарь под карнизом или стена, которую
## поставил игрок, — мешают.
static func hop_clear(x: float, lower: float, upper: float) -> bool:
	var top: float = upper - CLIMB_BODY.y
	return not World.rect_solid_hero(Rect2(x - CLIMB_BODY.x * 0.5, top, CLIMB_BODY.x, maxf(lower - 0.5 - top, 1.0)))


## Самое высокое место дома, куда котик залезает с земли прыжками с «вверх» с места и шагом
## по уступам (шаг вбок в прыжке в расчёт не идёт): точка на уступе в мировых px. Vector2.INF
## — на этот дом с земли не залезть (круглые окна без подоконников, нора). Труба не в счёт:
## на неё прыгают отдельно. Считается по миру, какой он сейчас: клетки, что мешают прыжку
## (hop_clear), в расчёт идут. Сюда забирается котёнок (Kitten, ADR-027).
func climb_spot() -> Vector2:
	# У норы уступ один — крышка колодца на улице (#1424), это не крыша.
	if String(s()["arch"]) == "burrow":
		return Vector2.INF
	var lines: Array = ledges()
	if lines.is_empty():
		return Vector2.INF
	var half: float = CLIMB_BODY.x * 0.5
	var ground: float = floor_left.y
	var x0: float = floorf(_ledge_span.x) - 8.0
	var cols: int = int(ceilf(_ledge_span.y) - x0) + 9
	# Высоты уступов по столбцам (шаг 1 px): INF — котик над уступом не стоит.
	var ys: Array = []
	for l in lines:
		var column: PackedFloat32Array = PackedFloat32Array()
		column.resize(cols)
		for n in cols:
			column[n] = World.ledge_y(l, x0 + float(n), half)
		ys.append(column)
	# С опоры (−1 — земля) достаём уступы не выше прыжка; с каждого нового — дальше. Уступ
	# ниже опоры тоже достижим: на него спрыгивают, и столбца для этого хватает. Вверх прыгают
	# с места — нужен ряд не уже CLIMB_ROOM столбцов, откуда прыжку ничто не мешает.
	var got: Dictionary = {}
	var queue: Array = [-1]
	while not queue.is_empty():
		var i: int = queue.pop_back()
		var n0: int = 0
		var n1: int = cols - 1
		if i >= 0:
			var base: PackedVector2Array = lines[i]
			n0 = clampi(int(floorf(base[0].x - x0)) - 8, 0, cols - 1)
			n1 = clampi(int(ceilf(base[base.size() - 1].x - x0)) + 8, 0, cols - 1)
		var run: Dictionary = {}
		for n in range(n0, n1 + 1):
			var from: float = ground if i < 0 else float(ys[i][n])
			for j in lines.size():
				if got.has(j):
					continue
				var to: float = float(ys[j][n])
				if from == INF or to == INF or to < from - CLIMB_HOP \
						or not hop_clear(x0 + float(n), maxf(from, to), minf(from, to)):
					run[j] = 0
					continue
				run[j] = int(run.get(j, 0)) + 1
				if to >= from or int(run[j]) >= CLIMB_ROOM:
					got[j] = true
					queue.append(j)
	var cap: float = chimney_top()
	var spot: Vector2 = Vector2.INF
	for j in lines.size():
		if not got.has(j):
			continue
		var line: PackedVector2Array = lines[j]
		var flat: bool = not World.ledge_sloped(line)
		if flat and absf(line[0].y - cap) < 0.01:
			continue   # труба
		var top: Vector2 = (line[0] + line[line.size() - 1]) * 0.5
		if not flat:
			for pt in line:
				if pt.y < top.y:
					top = pt
		# На самом месте свободно: котик встаёт там в полный рост.
		if top.y < spot.y and hop_clear(top.x, top.y, top.y):
			spot = top
	return spot


## Шапка трубы — самое высокое место дома: мировой y её уступа; INF — трубы нет.
func chimney_top() -> float:
	if chimney.is_empty() or String(s()["arch"]) == "burrow":
		return INF
	return floor_left.y + float(chimney["top"]) - 5.0


## Ключ секретика башни в профиле: раз на мир, как секретики в домах (HouseInterior.secret_key).
static func spire_key() -> String:
	return "%d_spire" % int(World.world_seed)


## Секретик башни ещё не найден — на её карнизе блестит. Профиль читаем раз в полминуты:
## флажок лежит в файле, а спрашивает его рисунок каждый кадр.
const SPIRE_RECHECK: float = 30.0
var _spire_left: bool = false
var _spire_checked: float = -SPIRE_RECHECK


func spire_shines() -> bool:
	if landmark != "hall":
		return false
	if _t - _spire_checked >= SPIRE_RECHECK:
		_spire_checked = _t
		_spire_left = not Profile.read_flag("secrets", spire_key())
	return _spire_left


## Секретик башни найден: блеск гаснет сразу, не дожидаясь следующей сверки с профилем.
func spire_found() -> void:
	_spire_left = false
	_spire_checked = _t


## Мировые x самого левого и самого правого края уступов дома (свесы крыши, вынос
## карнизов): дальше уступов нет.
func ledge_span() -> Vector2:
	ledges()
	return _ledge_span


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


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	var st: Dictionary = pal if not pal.is_empty() else s()
	if _tex_out == null:
		_bake_outside(st)
	draw_texture(_tex_out, _tex_out_at)
	cv = PixelCanvas.live(self)
	_draw_live(st)
	_draw_well_lid()


## Крышка колодца норы: две доски с тёмной кромкой и гвоздиками — на уровне улицы.
func _draw_well_lid() -> void:
	if not well_lid.has_area():
		return
	var r: Rect2 = Rect2(well_lid.position - floor_left, Vector2(well_lid.size.x, LID_TH))
	var wood: Color = Color("#9a6a48")
	var edge: Color = Color("#4a2f24")
	draw_rect(r.grow(1.0), edge)
	draw_rect(r, wood)
	var half: float = floorf(r.size.x * 0.5)
	draw_rect(Rect2(r.position + Vector2(half, 0.0), Vector2(1.0, LID_TH)), edge)
	for x in [3.0, half - 4.0, half + 3.0, r.size.x - 4.0]:
		draw_rect(Rect2(r.position + Vector2(x, 1.0), Vector2(1.0, 1.0)), Color("#d8c08a"))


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
	if bool(deco.get("flag", false)):
		top -= 24.0   # флажок над шпилем ратуши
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
		if Village.biome == "hell" or (cabin() and String(st["kind"]) == "smith"):
			_embers(top_c)   # у кузнеца из трубы летят искры — горн топится
	if deco.has("forge_x"):
		# Язычки пламени в горне: три, каждый дышит по-своему.
		var fx: float = float(deco["forge_x"])
		for k in 3:
			var fh: float = 3.0 + roundf(2.5 * (0.5 + 0.5 * sin(_t * (5.0 + float(k) * 1.7) + float(k) * 2.1)))
			cv.draw_rect(Rect2(fx - 5.0 + float(k) * 4.0, -5.0 - fh, 2.0, fh), Color("#FF9A30"))
			cv.draw_rect(Rect2(fx - 5.0 + float(k) * 4.0, -5.0 - fh, 1.0, maxf(1.0, fh - 2.0)), Color("#FFE27A"))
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
	if deco.has("sill_kitten"):
		_sill_kitten(deco["sill_kitten"])
	if deco.has("clock"):
		_clock_hands(deco["clock"])
	# Секретик на карнизе башни ратуши: блестит, пока не найден (ADR-026).
	if spire_shines():
		var top: Vector3 = tower_ledge()
		var spark: Vector2 = Vector2((top.y + top.z) * 0.5 - floor_left.x + 14.0, top.x - floor_left.y - 5.0)
		var beat: float = 0.5 + 0.5 * sin(_t * 4.0)
		var arm: float = 1.0 + roundf(beat * 2.0)
		var gold: Color = Color(1.0, 0.92, 0.55, 0.55 + 0.45 * beat)
		cv.draw_rect(Rect2(spark.x - arm, spark.y, arm * 2.0 + 1.0, 1.0), gold)
		cv.draw_rect(Rect2(spark.x, spark.y - arm, 1.0, arm * 2.0 + 1.0), gold)
		cv.draw_rect(Rect2(spark.x, spark.y, 1.0, 1.0), Color.WHITE)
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
	_draw_garden()
	# Большой куст у стены — настоящее растение мира (garden_plants), не рисунок фасада.
	if not chimney.is_empty():
		_draw_chimney(st)
	var wing_look: String = String(deco.get("wing_look", ""))
	for p in parts:
		if String(p["roof"]) in ["dome", "obs"]:
			_draw_dome_roof(p, st)
		if wing_look == "greenhouse" and not bool(p["main"]):
			_greenhouse(p, st)
		else:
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
	if wing_look == "forge":
		_forge(_wing_part())
	for w in windows:
		if _window_hidden(w):
			continue
		if String(w[1]) == "round":
			_round_window(w[0], float(w[2]))
		elif cabin():
			_arch_window(w[0], float(w[2]))
		else:
			_window(w[0], float(w[2]))
			# Подоконник: на нём стоит котик (ledges, ADR-026). У городского дома — только у
			# витрин; где под окном ящик с цветами, котик стоит на нём.
			if (not townhouse() or (w[0] as Vector2).y > -float(FLOOR1_ROWS) * C) and not _boxed(w[0], float(w[2])):
				_sill(w[0], float(w[2]))
			# Навес над витриной первого этажа: у пекарни красный, у лавок города — свой.
			if (bool(deco.get("pie", false)) or deco.has("shop")) and (w[0] as Vector2).y > -float(FLOOR1_ROWS) * C:
				_awning(w[0], float(w[2]), deco.get("shop", AWNING_RED))
	for sh in deco.get("shutters", []):
		_shutter(sh)
	if bool(deco.get("balcony", false)):
		_balcony(st)
	for br in deco.get("balconies", []):
		_town_balcony(br, st)
	if deco.has("clock"):
		_clock_face(deco["clock"])
	if bool(deco.get("flag", false)):
		_flag(st)
	if bool(deco.get("heart", false)):
		_heart(Vector2(door_left + DOOR_W * 0.5, -56.0))
	if bool(deco.get("pie", false)):
		_pie_sign(Vector2(door_left + DOOR_W * 0.5, -58.0))
	elif deco.has("shop"):
		_shop_sign(Vector2(door_left + DOOR_W * 0.5, -58.0), trade())
	if bool(deco.get("anvil", false)):
		_anvil_sign(_anvil_sign_at())
	if bool(deco.get("stars", false)):
		var h1: float = float(FLOOR1_ROWS) * C
		for sp in [Vector2(10.0, -h1 + 8.0), Vector2(wall_w() - 14.0, -h1 + 22.0), Vector2(wall_w() * 0.3, -20.0)]:
			_star(sp, 2.0, Color("#FFE7A0"))
	if cabin():
		_cabin_door(Vector2(door_left, 0.0), door_h)
		if bool(deco.get("porch", false)):
			_porch(st)
		if String(deco.get("ridge", "")) != "":
			_ridge(_top_part(), st)
	else:
		_door(Vector2(door_left, 0.0), door_h, st["door"])
	if bool(deco.get("sunflower", false)) and int(deco.get("bigbush", 0)) <= 0 and season() != "winter":
		_sunflower(Vector2(wall_w() + 8.0, 0.0))
	_draw_biome_outside()
	for pr in deco.get("props", []):
		_prop(String(pr[0]), float(pr[1]))
	_draw_ladder()


## Мелочи края у стен (BIOME_LOOK): сугробы, поленница, светящиеся грибочки, сажа.
func _draw_biome_outside() -> void:
	match season():
		"summer":
			_ivy_eaves()
			if not bool(deco.get("porch", false)):
				_ivy_door()   # у крыльца плющ вьётся по навесу (_porch)
			if Village.biome == "forest":
				var wood_side: int = _free_side()
				if wood_side != 0:
					_woodpile(Vector2(-24.0 if wood_side < 0 else wall_w() + 3.0, 0.0))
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
		"bones":
			# Костяной край: у стены — найденная кость, жители их собирают.
			var bone_side: int = _free_side()
			if bone_side != 0:
				var bx: float = -14.0 if bone_side < 0 else wall_w() + 4.0
				cv.draw_rect(Rect2(bx - 1.0, -4.0, 12.0, 4.0), Color("#4A3424"))
				cv.draw_rect(Rect2(bx + 1.0, -3.0, 8.0, 2.0), Color("#EDE2C8"))
				cv.draw_rect(Rect2(bx, -4.0, 2.0, 1.0), Color("#EDE2C8"))
				cv.draw_rect(Rect2(bx + 8.0, -1.0, 2.0, 1.0), Color("#EDE2C8"))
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


## Высокая кирпичная труба на скате: шапка цвета крыши.
func _draw_chimney(st: Dictionary) -> void:
	var x: float = float(chimney["x"])
	var w: float = float(chimney["w"])
	var top: float = float(chimney["top"])
	var base: float = float(chimney["base"])
	# У сруба труба каменная (серый камень, как тайл мира); у кузнеца — кирпичная, от горна.
	var cabin_stone: bool = cabin()
	var body: Color = CABIN_STONE if cabin_stone else st["wall"]
	var body_mat: String = "stone" if cabin_stone else "brick"
	if cabin_stone and String(s()["kind"]) == "smith":
		body = Color("#A2604C")
		body_mat = "brick"
	_poly(PackedVector2Array([Vector2(x, top), Vector2(x + w, top - 1.0), Vector2(x + w + 1.0, base),
			Vector2(x + 1.0, base)]), body, body_mat)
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
			var look: String = String(st.get("roof_look", "plank")) if cabin() else ""
			# Доски и черепица сруба — гладкая заливка со штрихами (_cabin_roof_look), как на рисунке.
			_poly(band, st["roof"], _roof_mat(st) if look in ["", "sod", "slate"] else "")
			if cabin():
				_cabin_roof_look(line, th, st, look)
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
			var lo: float = float(p.get("ledge", 8.0))   # вынос карниза за стену
			_poly(PackedVector2Array([Vector2(x0 - lo, y0 - 3.0), Vector2(x1 + lo, y0 - 3.0),
					Vector2(x1 + lo, y0 + 6.0), Vector2(x0 - lo, y0 + 6.0)]), st["roof"], _roof_mat(st))


## Линия вдоль ската, сдвинутая по вертикали на off px.
func _roof_stroke(line: PackedVector2Array, off: float, col: Color) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	for pt in line:
		pts.append(pt + Vector2(0.0, off))
	cv.draw_polyline(pts, col, 1.0)


## Короткие вертикальные штрихи вдоль ската: от off0 до off1 (px от линии ската), через
## step px, первый — в shift px от начала ската.
func _roof_ticks(line: PackedVector2Array, off0: float, off1: float, step: float, shift: float, col: Color) -> void:
	for i in line.size() - 1:
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		var n: float = maxf(absf(b.x - a.x), 1.0)
		var t: float = shift
		while t < n:
			var pt: Vector2 = a.lerp(b, t / n)
			cv.draw_rect(Rect2(roundf(pt.x), roundf(pt.y + off0), 1.0, maxf(1.0, off1 - off0)), col)
			t += step


## Кладка крыши сруба (pal roof_look): доски, как на рисунке детей, черепица чешуёй у
## бабушки, листы с заклёпками у кузнеца, дёрн с травой и цветами у садовницы.
func _cabin_roof_look(line: PackedVector2Array, th: float, st: Dictionary, look: String) -> void:
	var roof: Color = st["roof"]
	var dark: Color = roof.darkened(0.24)
	match look:
		"scale":
			# Три ряда черепицы, швы вразбежку — чешуя.
			for off in [-1.0, 3.0]:
				_roof_stroke(line, off, dark)
			_roof_ticks(line, -4.0, -1.0, 6.0, 1.0, dark)
			_roof_ticks(line, 0.0, 3.0, 6.0, 4.0, dark)
			_roof_ticks(line, 4.0, 7.0, 6.0, 1.0, dark)
			_roof_ticks(line, -3.0, -2.0, 6.0, 3.0, roof.lightened(0.16))
			_roof_ticks(line, 1.0, 2.0, 6.0, 0.0, roof.lightened(0.16))
		"slate":
			# Листы железа: шов посередине, вдоль шва — заклёпки.
			_roof_stroke(line, 1.0, dark)
			_roof_ticks(line, -4.0, 7.0, 18.0, 9.0, dark)
			_roof_ticks(line, -1.0, 0.0, 6.0, 2.0, roof.lightened(0.3))
			_roof_ticks(line, 3.0, 4.0, 6.0, 5.0, roof.lightened(0.3))
		"sod":
			# Дёрн лежит на досках: снизу — тёмная кромка, сверху — трава и цветы (летом).
			var board: Color = Color("#6A4A34")
			_roof_stroke(line, th * 0.6 - 2.0, board)
			_roof_stroke(line, th * 0.6 - 1.0, board.darkened(0.2))
			if season() == "summer":
				_sod_tufts(line, th, roof)
		_:
			# Доски вдоль ската — тёмные штрихи по гладкой крыше, как на рисунке.
			for off in [-1.0, 3.0]:
				_roof_stroke(line, off, dark)


## Трава и цветы по верху дерновой крыши: травинки 1–3 px и редкие цветы.
func _sod_tufts(line: PackedVector2Array, th: float, roof: Color) -> void:
	var lr: RandomNumberGenerator = _look_rng(2 + int(line[0].x))
	var flowers: Array = [Color("#FFF8EE"), Color("#FFD84A"), Color("#FF8AC0")]
	var x: float = line[0].x + 2.0
	while x < line[line.size() - 1].x - 2.0:
		var y: float = roundf(line_y(line, x) - th * 0.4)
		var h: float = float(lr.randi_range(1, 3))
		cv.draw_rect(Rect2(roundf(x), y - h, 1.0, h), roof.lightened(lr.randf_range(0.12, 0.34)))
		if lr.randf() < 0.14:
			var fc: Color = flowers[lr.randi_range(0, flowers.size() - 1)]
			cv.draw_rect(Rect2(roundf(x) - 1.0, y - h - 2.0, 2.0, 2.0), fc)
		x += float(lr.randi_range(1, 3))


## Фактура крыши: доски-черепица, у Адского края — железо (BIOME_LOOK roof_mat); у сруба —
## по его кладке: дёрн — листва, листы железа — металл.
func _roof_mat(st: Dictionary) -> String:
	if cabin():
		return {"sod": "leaf", "slate": "panel"}.get(String(st.get("roof_look", "")), "shingle")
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
static func line_y(line: PackedVector2Array, x: float) -> float:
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
	var c: Vector2 = _dome_center(p)
	var rad: float = _dome_rad(p)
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
func _draw_garden() -> void:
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


## Подоконник под окном: светлая доска на ширину рамы и тень под ней. Верх доски — уступ,
## на котором стоит котик (ledges). У сруба подоконник рисует само арочное окно.
func _sill(at: Vector2, s: float) -> void:
	cv.draw_rect(Rect2(at.x - 3.0, at.y + s + 2.0, s + 6.0, 2.0), FRAME.lightened(0.35))
	cv.draw_rect(Rect2(at.x - 3.0, at.y + s + 4.0, s + 6.0, 1.0), FRAME.darkened(0.25))


func _round_window(c: Vector2, r: float) -> void:
	var fr: Color = frame_bar() if cabin() else FRAME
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
	# Наличник — краской хозяина (pal trim): тёмный контур, внутри цвет; у прочих — тёмная рама.
	var tr: Color = trim()
	var bar: Color = frame_bar()
	arch_fill(cv, a, PixelCanvas.edge(tr) if tr != CABIN_FRAME else CABIN_FRAME, 2.0)
	arch_fill(cv, a, tr, 1.0)
	arch_fill(cv, a, wc)
	cv.draw_rect(Rect2(a.position.x, a.end.y - 3.0, s, 3.0), wc.darkened(0.12))
	cv.draw_rect(Rect2(c.x - 1.0, a.position.y, 2.0, a.size.y), bar)
	cv.draw_rect(Rect2(a.position.x, c.y + 3.0, s, 2.0), bar)
	# Подоконник — доска пошире рамы.
	var sill: Rect2 = Rect2(a.position.x - 4.0, a.end.y + 1.0, s + 8.0, 3.0)
	cv.draw_rect(sill, bar)
	cv.draw_rect(Rect2(sill.position.x + 1.0, sill.position.y, sill.size.x - 2.0, 1.0), tr.lightened(0.18))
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
## Облик двери — по хозяину (pal door_look): доски (как на рисунке), крашеная, с круглым
## окошком, с железными полосами и кольцом, со звездой; вокруг — наличник краской дома.
func _cabin_door(at: Vector2, h: float) -> void:
	var col: Color = pal.get("door", CABIN_DOOR)
	var look: String = String(pal.get("door_look", "plank"))
	var tr: Color = trim()
	if tr != CABIN_FRAME:
		# Наличник двери: стойки и перекладина пошире.
		cv.draw_rect(Rect2(at.x - 2.0, at.y - h - 1.0, 2.0, h + 1.0), tr)
		cv.draw_rect(Rect2(at.x + DOOR_W, at.y - h - 1.0, 2.0, h + 1.0), tr)
		cv.draw_rect(Rect2(at.x - 3.0, at.y - h - 3.0, DOOR_W + 6.0, 2.0), tr)
		cv.draw_rect(Rect2(at.x - 3.0, at.y - h - 1.0, DOOR_W + 6.0, 1.0), PixelCanvas.edge(tr))
	_poly(PackedVector2Array([at, at + Vector2(0.0, -h), at + Vector2(DOOR_W, -h), at + Vector2(DOOR_W, 0.0)]), col)
	var seam: Color = col.darkened(0.18)
	for k in [7.0, 14.0]:
		cv.draw_rect(Rect2(at.x + k, at.y - h + 2.0, 1.0, h - 3.0), seam)
	cv.draw_rect(Rect2(at.x + 1.0, at.y - h + 1.0, DOOR_W - 2.0, 1.0), col.lightened(0.12))
	var knob: Vector2 = Vector2(at.x + DOOR_W - 6.0, at.y - roundf(h * 0.45))
	var mid: float = at.x + DOOR_W * 0.5
	match look:
		"iron":
			# Кованые полосы с заклёпками и кольцо вместо ручки.
			var iron: Color = Color("#6E7A88")
			for by in [h - 9.0, 13.0]:
				cv.draw_rect(Rect2(at.x + 1.0, at.y - by, DOOR_W - 2.0, 2.0), iron)
				cv.draw_rect(Rect2(at.x + 1.0, at.y - by + 2.0, DOOR_W - 2.0, 1.0), iron.darkened(0.4))
				for rx in [3.0, 10.0, 17.0]:
					cv.draw_rect(Rect2(at.x + rx, at.y - by, 1.0, 1.0), iron.lightened(0.4))
			cv.draw_rect(Rect2(knob.x - 1.0, knob.y - 1.0, 5.0, 5.0), iron)
			cv.draw_rect(Rect2(knob.x, knob.y, 3.0, 3.0), col)
			return
		"window":
			# Круглое окошко в двери: за ним тёплый свет.
			var wc: Vector2 = Vector2(mid, at.y - h + 13.0)
			cv.draw_circle(wc, 6.0, frame_bar())
			cv.draw_circle(wc, 4.0, pal.get("window", WINDOW))
			cv.draw_rect(Rect2(wc.x - 0.5, wc.y - 4.0, 1.0, 8.0), frame_bar())
			cv.draw_rect(Rect2(wc.x - 4.0, wc.y - 0.5, 8.0, 1.0), frame_bar())
		"star":
			var sc: Vector2 = Vector2(mid, at.y - h + 13.0)
			_star(sc, 4.0, Color("#FFE7A0"))
			cv.draw_rect(Rect2(sc.x - 1.5, sc.y - 1.5, 3.0, 3.0), Color("#FFE7A0"))
			for d in [Vector2(-6.0, 8.0), Vector2(5.0, 11.0), Vector2(-3.0, 17.0)]:
				cv.draw_rect(Rect2(sc + d, Vector2.ONE), Color("#FFE7A0"))
	if look == "plank":
		cv.draw_rect(Rect2(knob, Vector2(3.0, 3.0)), Color("#2A170D"))
		cv.draw_rect(Rect2(knob, Vector2(1.0, 1.0)), Color("#8A5A3A"))
	else:
		# Крашеная дверь — с латунной ручкой.
		cv.draw_rect(Rect2(knob, Vector2(3.0, 3.0)), Color("#8A6420"))
		cv.draw_rect(Rect2(knob, Vector2(2.0, 2.0)), Color("#E3B341"))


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
		var y: float = roundf(line_y(line, x + 0.5) - th * 0.4)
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
		var yb: float = roundf(line_y(line, ix + 0.5) + th * 0.6)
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


## Ставня: дощечка краской дома, с тёмным контуром, петлями и сердечком-прорезью.
func _shutter(r: Rect2) -> void:
	var tr: Color = trim()
	cv.draw_rect(r, PixelCanvas.edge(tr))
	cv.draw_rect(Rect2(r.position.x + 1.0, r.position.y + 1.0, r.size.x - 2.0, r.size.y - 2.0), tr)
	cv.draw_rect(Rect2(r.position.x + 1.0, r.position.y + 1.0, r.size.x - 2.0, 1.0), tr.lightened(0.25))
	var my: float = roundf(r.position.y + r.size.y * 0.5)
	cv.draw_rect(Rect2(r.position.x + 2.0, my - 1.0, 2.0, 2.0), frame_bar())
	for hy in [r.position.y + 3.0, r.end.y - 4.0]:
		cv.draw_rect(Rect2(r.position.x + 1.0, hy, r.size.x - 2.0, 1.0), tr.darkened(0.2))


## Крыльцо: навес домиком на двух столбиках и ступенька. Летом по навесу вьётся плющ,
## зимой и в Горах на нём снег.
func _porch(st: Dictionary) -> void:
	var x0: float = door_left - 8.0
	var x1: float = door_left + DOOR_W + 8.0
	var mid: float = door_left + DOOR_W * 0.5
	var eave: float = -door_h - 3.0
	var peak: float = -door_h - 10.0
	# Столбики — краской дома, с тёмной гранью: их видно на брёвнах.
	var post: Color = trim()
	for px in [x0 + 1.0, x1 - 4.0]:
		cv.draw_rect(Rect2(px, eave + 3.0, 3.0, -eave - 3.0), PixelCanvas.edge(post))
		cv.draw_rect(Rect2(px + 1.0, eave + 3.0, 1.0, -eave - 3.0), post)
	var roof: Color = st["roof"]
	# Верхняя кромка навеса — уступ, на котором стоит котик (_porch_line, ledges).
	var band: PackedVector2Array = _porch_line()
	band.append_array(PackedVector2Array([Vector2(x1 + 3.0, eave + 5.0), Vector2(mid, peak + 3.0), Vector2(x0 - 3.0, eave + 5.0)]))
	_poly(band, roof)
	cv.draw_polyline(PackedVector2Array([Vector2(x0 - 3.0, eave + 2.0), Vector2(mid, peak), Vector2(x1 + 3.0, eave + 2.0)]),
			roof.lightened(0.25), 1.0)
	# Ступенька — светлая доска с тенью.
	var step: Color = (st["wall"] as Color).lightened(0.18)
	cv.draw_rect(Rect2(x0, -2.0, x1 - x0, 2.0), step)
	cv.draw_rect(Rect2(x0, -1.0, x1 - x0, 1.0), step.darkened(0.3))
	match season():
		"summer":
			var lr: RandomNumberGenerator = _look_rng(7)
			_ivy_vine(Vector2(x0 - 1.0, eave + 4.0), Vector2(mid - 2.0, peak + 2.0), lr)
			_ivy_strand(Vector2(x0, eave + 5.0), lr.randi_range(10, 22), lr)
		"winter", "alpine":
			for k in 2:
				cv.draw_polyline(PackedVector2Array([Vector2(x0 - 3.0, eave + 1.0 - float(k)), Vector2(mid, peak - 1.0 - float(k)),
						Vector2(x1 + 3.0, eave + 1.0 - float(k))]), SNOW, 1.0)


## Балкон во всю ширину второго этажа: балка, балясины, перила; летом на перилах ящики
## с цветами, зимой — снег.
func _balcony(st: Dictionary) -> void:
	var rc: Rect2 = _rect(_top_part())
	var y: float = rc.end.y
	var x0: float = rc.position.x - 5.0
	var x1: float = rc.end.x + 5.0
	var wood: Color = (st["wall"] as Color).darkened(0.3)
	var light: Color = (st["wall"] as Color).lightened(0.12)
	for bx in [x0 + 3.0, x1 - 5.0]:
		cv.draw_rect(Rect2(bx, y + 1.0, 2.0, 3.0), wood)
		cv.draw_rect(Rect2(bx + (2.0 if bx < x0 + 6.0 else -2.0), y + 1.0, 2.0, 1.0), wood)
	var x: float = x0 + 1.0
	while x < x1 - 1.0:
		cv.draw_rect(Rect2(x, y - 8.0, 1.0, 6.0), light)
		x += 3.0
	cv.draw_rect(Rect2(x0, y - 2.0, x1 - x0, 3.0), wood)
	cv.draw_rect(Rect2(x0, y - 2.0, x1 - x0, 1.0), light)
	cv.draw_rect(Rect2(x0, y - 10.0, x1 - x0, 2.0), wood)
	cv.draw_rect(Rect2(x0, y - 10.0, x1 - x0, 1.0), light)
	if season() == "summer":
		var cols: Array = [Color("#ED1C24"), Color("#FFD84A"), Color("#FF8AC0")]
		for bx in [x0 + 4.0, x1 - 16.0]:
			cv.draw_rect(Rect2(bx, y - 9.0, 12.0, 4.0), trim().darkened(0.15))
			for k in 3:
				cv.draw_rect(Rect2(bx + 1.0 + float(k) * 4.0, y - 12.0, 2.0, 2.0), cols[k])
				cv.draw_rect(Rect2(bx + 2.0 + float(k) * 4.0, y - 10.0, 1.0, 1.0), IVY)
	else:
		cv.draw_rect(Rect2(x0, y - 11.0, x1 - x0, 1.0), SNOW)


## Конёк на гребне двускатной крыши: головка котика с ушками или флюгер-рыбка.
func _ridge(p: Dictionary, st: Dictionary) -> void:
	var rc: Rect2 = _rect(p)
	var mid: float = roundf(rc.position.x + rc.size.x * 0.5)
	var top: float = roundf(rc.position.y - float(p["rise"]) - _roof_th() * 0.4)
	var dark: Color = (st["roof"] as Color).darkened(0.3)
	if String(deco["ridge"]) == "cat":
		cv.draw_rect(Rect2(mid - 4.0, top - 5.0, 8.0, 6.0), dark)
		cv.draw_rect(Rect2(mid - 4.0, top - 8.0, 2.0, 3.0), dark)
		cv.draw_rect(Rect2(mid + 2.0, top - 8.0, 2.0, 3.0), dark)
		cv.draw_rect(Rect2(mid - 3.0, top - 7.0, 1.0, 1.0), trim())
		cv.draw_rect(Rect2(mid + 2.0, top - 7.0, 1.0, 1.0), trim())
		cv.draw_rect(Rect2(mid - 2.0, top - 3.0, 1.0, 1.0), WINDOW)
		cv.draw_rect(Rect2(mid + 1.0, top - 3.0, 1.0, 1.0), WINDOW)
		return
	# Флюгер: шпиль, стрелка и золотая рыбка.
	var gold: Color = Color("#E3B341")
	cv.draw_rect(Rect2(mid, top - 13.0, 1.0, 13.0), dark)
	cv.draw_rect(Rect2(mid - 6.0, top - 9.0, 13.0, 1.0), gold)
	cv.draw_rect(Rect2(mid + 6.0, top - 10.0, 1.0, 3.0), gold)
	cv.draw_rect(Rect2(mid - 4.0, top - 17.0, 6.0, 3.0), gold)
	cv.draw_rect(Rect2(mid - 3.0, top - 18.0, 4.0, 5.0), gold)
	cv.draw_rect(Rect2(mid + 2.0, top - 18.0, 2.0, 1.0), gold)
	cv.draw_rect(Rect2(mid + 2.0, top - 14.0, 2.0, 1.0), gold)
	cv.draw_rect(Rect2(mid + 2.0, top - 17.0, 1.0, 3.0), gold)
	cv.draw_rect(Rect2(mid - 3.0, top - 17.0, 1.0, 1.0), dark)
	cv.draw_rect(Rect2(mid - 2.0, top - 18.0, 3.0, 1.0), gold.lightened(0.4))


## Горн кузнеца в пристройке: каменная арка, внутри темно и тлеют угли (язычки пламени —
## живые, _draw_live).
func _forge(p: Dictionary) -> void:
	if p.is_empty():
		return
	var rc: Rect2 = _rect(p)
	var cx: float = roundf(rc.position.x + rc.size.x * 0.5)
	var arch: Rect2 = Rect2(cx - 14.0, -30.0, 28.0, 30.0)
	arch_fill(cv, arch, PixelCanvas.edge(CABIN_STONE), 1.0)
	cv.use_pattern(PixelCanvas.material("stone", CABIN_STONE))
	arch_fill(cv, arch, CABIN_STONE)
	cv.use_pattern(null)
	var hole: Rect2 = Rect2(cx - 9.0, -22.0, 18.0, 22.0)
	arch_fill(cv, hole, Color("#2A1A18"))
	arch_fill(cv, Rect2(cx - 7.0, -12.0, 14.0, 12.0), Color("#5A2418"))
	cv.draw_rect(Rect2(cx - 7.0, -4.0, 14.0, 4.0), Color("#C8482A"))
	cv.draw_rect(Rect2(cx - 6.0, -5.0, 12.0, 2.0), Color("#FF7A2E"))
	for gx in [-4.0, 0.0, 3.0]:
		cv.draw_rect(Rect2(cx + gx, -6.0, 2.0, 2.0), Color("#FFD86E"))


## Теплица садовницы вместо бревенчатой пристройки: белый переплёт, стекло, внутри зелень
## и цветы; внизу — дощатый цоколь.
func _greenhouse(p: Dictionary, st: Dictionary) -> void:
	var rc: Rect2 = _rect(p)
	var poly: PackedVector2Array = _wall_poly(p)
	var glass: Color = Color("#C4ECE2")
	var frame: Color = Color("#F6F4EA")
	_poly(poly, glass)
	# Зелень за стеклом: кустики разной высоты и цветы.
	var lr: RandomNumberGenerator = _look_rng(5)
	var gx: float = rc.position.x + 3.0
	while gx < rc.end.x - 5.0:
		var gh: float = float(lr.randi_range(7, 20))
		var gw: float = float(lr.randi_range(4, 7))
		var leaf: Color = Color("#5CB86A").darkened(lr.randf_range(0.0, 0.2))
		cv.draw_rect(Rect2(gx, -6.0 - gh, gw, gh), leaf)
		cv.draw_rect(Rect2(gx + 1.0, -7.0 - gh, gw - 2.0, 1.0), leaf)
		cv.draw_rect(Rect2(gx + 1.0, -5.0 - gh, 1.0, 2.0), leaf.lightened(0.3))
		if lr.randf() < 0.7:
			var fc: Color = [Color("#ED1C24"), Color("#FFD84A"), Color("#FF8AC0"), Color("#B07AE0")][lr.randi_range(0, 3)]
			cv.draw_rect(Rect2(gx + roundf(gw * 0.5) - 1.0, -8.0 - gh, 2.0, 2.0), fc)
		gx += gw + float(lr.randi_range(0, 2))
	# Блики на стекле — косые штрихи.
	for k in 3:
		var bx: float = rc.position.x + 6.0 + float(k) * (rc.size.x - 12.0) * 0.4
		cv.draw_line(Vector2(bx, rc.position.y + 8.0), Vector2(bx + 5.0, rc.position.y + 3.0), Color(1.0, 1.0, 1.0, 0.6), 1.0)
	# Переплёт: стойки от цоколя до ската и перекладина.
	var mx: float = rc.position.x
	while mx <= rc.end.x - 1.0:
		var top: float = _roof_y(p, mx + 0.5)
		cv.draw_rect(Rect2(mx, top, 1.0, -6.0 - top), frame)
		mx += 8.0
	cv.draw_rect(Rect2(rc.end.x - 1.0, _roof_y(p, rc.end.x - 0.5), 1.0, -6.0 - _roof_y(p, rc.end.x - 0.5)), frame)
	cv.draw_rect(Rect2(rc.position.x, rc.position.y + roundf(rc.size.y * 0.45), rc.size.x, 1.0), frame)
	_poly_outline(poly, PixelCanvas.edge(frame))
	var base: Color = (st["wall"] as Color).darkened(0.12)
	cv.draw_rect(Rect2(rc.position.x, -6.0, rc.size.x, 6.0), base)
	cv.draw_rect(Rect2(rc.position.x, -6.0, rc.size.x, 1.0), base.lightened(0.2))
	cv.draw_rect(Rect2(rc.position.x, -3.0, rc.size.x, 1.0), base.darkened(0.25))


## Вещь у стены (PROPS): x — левый край, стоит на земле. По вещам видно, кто тут живёт.
func _prop(kind: String, x: float) -> void:
	var wood: Color = Color("#8A5636")
	var wood_d: Color = Color("#56331F")
	var wood_l: Color = Color("#D8A868")
	var iron: Color = Color("#5E6B78")
	match kind:
		"bench":
			cv.draw_rect(Rect2(x + 1.0, -12.0, 2.0, 12.0), wood_d)
			cv.draw_rect(Rect2(x + 19.0, -12.0, 2.0, 12.0), wood_d)
			cv.draw_rect(Rect2(x + 1.0, -12.0, 20.0, 2.0), wood)
			cv.draw_rect(Rect2(x + 1.0, -12.0, 20.0, 1.0), wood_l)
			cv.draw_rect(Rect2(x, -6.0, 22.0, 2.0), wood)
			cv.draw_rect(Rect2(x, -6.0, 22.0, 1.0), wood_l)
			cv.draw_rect(Rect2(x, -4.0, 22.0, 1.0), wood_d)
			cv.draw_rect(Rect2(x + 4.0, -8.0, 9.0, 2.0), trim())
			cv.draw_rect(Rect2(x + 4.0, -8.0, 9.0, 1.0), trim().lightened(0.25))
		"yarn":
			cv.draw_rect(Rect2(x + 1.0, -5.0, 10.0, 5.0), Color("#B8875A"))
			cv.draw_rect(Rect2(x, -6.0, 12.0, 1.0), Color("#8A6238"))
			for wx in [2.0, 5.0, 8.0]:
				cv.draw_rect(Rect2(x + wx, -4.0, 1.0, 3.0), Color("#8A6238"))
			cv.draw_circle(Vector2(x + 4.0, -8.0), 3.0, trim())
			cv.draw_circle(Vector2(x + 8.0, -9.0), 2.5, Color("#F28AB0"))
			cv.draw_rect(Rect2(x + 3.0, -9.0, 2.0, 1.0), trim().darkened(0.25))
			cv.draw_rect(Rect2(x + 11.0, -3.0, 1.0, 3.0), Color("#F28AB0"))
		"lantern":
			cv.draw_rect(Rect2(x, -1.0, 5.0, 1.0), wood_d)
			cv.draw_rect(Rect2(x + 1.0, -7.0, 3.0, 6.0), WINDOW)
			cv.draw_rect(Rect2(x + 2.0, -5.0, 1.0, 3.0), Color("#FF9A30"))
			cv.draw_rect(Rect2(x, -8.0, 5.0, 1.0), wood_d)
			cv.draw_rect(Rect2(x + 1.0, -9.0, 3.0, 1.0), wood_d)
			cv.draw_rect(Rect2(x + 2.0, -10.0, 1.0, 1.0), wood_d)
			cv.draw_rect(Rect2(x, -7.0, 1.0, 6.0), wood_d)
			cv.draw_rect(Rect2(x + 4.0, -7.0, 1.0, 6.0), wood_d)
		"pots":
			var cols: Array = [Color("#ED1C24"), Color("#FFD84A"), Color("#FF8AC0")]
			for k in 3:
				var px: float = x + float(k) * 7.0
				var ph: float = 5.0 + float((k * 2) % 3)
				cv.draw_rect(Rect2(px + 1.0, -ph, 5.0, ph), Color("#B8705A"))
				cv.draw_rect(Rect2(px, -ph - 1.0, 7.0, 2.0), Color("#D08A6E"))
				cv.draw_rect(Rect2(px + 3.0, -ph - 4.0, 1.0, 3.0), Color("#3E8E3A"))
				cv.draw_rect(Rect2(px + 2.0, -ph - 6.0, 3.0, 3.0), cols[k])
				cv.draw_rect(Rect2(px + 3.0, -ph - 5.0, 1.0, 1.0), Color("#FFF8EE"))
		"anvil":
			cv.draw_rect(Rect2(x + 3.0, -6.0, 11.0, 6.0), wood)
			cv.draw_rect(Rect2(x + 3.0, -6.0, 11.0, 1.0), wood_l)
			cv.draw_rect(Rect2(x + 5.0, -4.0, 1.0, 4.0), wood_d)
			cv.draw_rect(Rect2(x + 10.0, -3.0, 1.0, 3.0), wood_d)
			cv.draw_rect(Rect2(x + 6.0, -8.0, 6.0, 2.0), iron.darkened(0.2))
			cv.draw_rect(Rect2(x + 2.0, -11.0, 14.0, 3.0), iron)
			cv.draw_rect(Rect2(x, -10.0, 2.0, 1.0), iron)
			cv.draw_rect(Rect2(x + 2.0, -11.0, 14.0, 1.0), iron.lightened(0.35))
			cv.draw_rect(Rect2(x + 13.0, -12.0, 4.0, 1.0), wood_d)
			cv.draw_rect(Rect2(x + 11.0, -13.0, 3.0, 2.0), iron.darkened(0.3))
		"barrel":
			cv.draw_rect(Rect2(x + 1.0, -14.0, 11.0, 14.0), wood)
			cv.draw_rect(Rect2(x, -11.0, 13.0, 8.0), wood)
			for sx in [4.0, 8.0]:
				cv.draw_rect(Rect2(x + sx, -13.0, 1.0, 13.0), wood_d)
			cv.draw_rect(Rect2(x, -11.0, 13.0, 1.0), iron)
			cv.draw_rect(Rect2(x, -4.0, 13.0, 1.0), iron)
			cv.draw_rect(Rect2(x + 1.0, -15.0, 11.0, 2.0), Color("#6FB8E0"))
			cv.draw_rect(Rect2(x + 3.0, -15.0, 4.0, 1.0), Color("#D6F0FF"))
			cv.draw_rect(Rect2(x + 1.0, -14.0, 1.0, 13.0), wood.lightened(0.2))
		"coal":
			var coal: Color = Color("#2E2A30")
			cv.draw_rect(Rect2(x, -2.0, 14.0, 2.0), coal)
			cv.draw_rect(Rect2(x + 2.0, -4.0, 10.0, 2.0), coal)
			cv.draw_rect(Rect2(x + 5.0, -6.0, 5.0, 2.0), coal)
			for g in [Vector2(3.0, -3.0), Vector2(8.0, -5.0), Vector2(11.0, -2.0)]:
				cv.draw_rect(Rect2(x + g.x, g.y, 1.0, 1.0), Color("#F0A030"))
			for g2 in [Vector2(6.0, -3.0), Vector2(2.0, -1.0), Vector2(10.0, -4.0)]:
				cv.draw_rect(Rect2(x + g2.x, g2.y, 2.0, 1.0), Color("#5A5560"))
		"horseshoe":
			# Подкова на стене — на счастье, рожками вверх.
			var hy: float = -30.0
			cv.draw_rect(Rect2(x, hy, 2.0, 7.0), iron)
			cv.draw_rect(Rect2(x + 7.0, hy, 2.0, 7.0), iron)
			cv.draw_rect(Rect2(x + 1.0, hy + 6.0, 7.0, 2.0), iron)
			cv.draw_rect(Rect2(x + 2.0, hy + 8.0, 5.0, 1.0), iron)
			cv.draw_rect(Rect2(x, hy, 1.0, 6.0), iron.lightened(0.35))
			for nail in [Vector2(0.0, 2.0), Vector2(7.0, 2.0), Vector2(4.0, 7.0)]:
				cv.draw_rect(Rect2(x + nail.x + 0.0, hy + nail.y, 1.0, 1.0), Color("#2E2A30"))
		"mailbox":
			cv.draw_rect(Rect2(x + 4.0, -11.0, 2.0, 11.0), wood_d)
			cv.draw_rect(Rect2(x, -18.0, 10.0, 7.0), PixelCanvas.edge(trim()))
			cv.draw_rect(Rect2(x + 1.0, -17.0, 8.0, 5.0), trim())
			cv.draw_rect(Rect2(x + 1.0, -17.0, 8.0, 1.0), trim().lightened(0.25))
			cv.draw_rect(Rect2(x + 3.0, -15.0, 4.0, 1.0), frame_bar())
			cv.draw_rect(Rect2(x + 10.0, -19.0, 1.0, 5.0), wood_d)
			cv.draw_rect(Rect2(x + 10.0, -19.0, 2.0, 2.0), Color("#ED1C24"))
		"ball":
			cv.draw_circle(Vector2(x + 3.5, -3.5), 3.5, Color("#ED1C24"))
			cv.draw_rect(Rect2(x + 1.0, -4.0, 6.0, 1.0), Color("#FFF8EE"))
			cv.draw_rect(Rect2(x + 2.0, -6.0, 2.0, 1.0), Color("#FF8A8A"))
		"can":
			var tin: Color = Color("#7FA6C8")
			cv.draw_rect(Rect2(x + 3.0, -7.0, 6.0, 7.0), tin)
			cv.draw_rect(Rect2(x + 3.0, -7.0, 6.0, 1.0), tin.lightened(0.3))
			cv.draw_rect(Rect2(x + 3.0, -1.0, 6.0, 1.0), tin.darkened(0.3))
			cv.draw_line(Vector2(x + 9.0, -3.0), Vector2(x + 11.0, -7.0), tin, 1.0)
			cv.draw_rect(Rect2(x + 10.0, -8.0, 2.0, 1.0), tin.darkened(0.3))
			cv.draw_rect(Rect2(x + 1.0, -6.0, 2.0, 1.0), tin.darkened(0.3))
			cv.draw_rect(Rect2(x, -6.0, 1.0, 4.0), tin.darkened(0.3))
			cv.draw_rect(Rect2(x + 1.0, -3.0, 2.0, 1.0), tin.darkened(0.3))
		"pumpkin":
			var pk: Color = Color("#F08A24")
			cv.draw_rect(Rect2(x + 1.0, -6.0, 7.0, 6.0), pk)
			cv.draw_rect(Rect2(x, -5.0, 9.0, 4.0), pk)
			for rx in [3.0, 5.0]:
				cv.draw_rect(Rect2(x + rx, -6.0, 1.0, 6.0), pk.darkened(0.2))
			cv.draw_rect(Rect2(x + 1.0, -5.0, 1.0, 2.0), pk.lightened(0.3))
			cv.draw_rect(Rect2(x + 4.0, -8.0, 1.0, 2.0), Color("#3E8E3A"))
		"crate":
			var box: Color = Color("#C49A62")
			cv.draw_rect(Rect2(x, -8.0, 13.0, 8.0), PixelCanvas.edge(box))
			cv.draw_rect(Rect2(x + 1.0, -7.0, 11.0, 6.0), box)
			cv.draw_rect(Rect2(x + 1.0, -4.0, 11.0, 1.0), box.darkened(0.25))
			for ax in [3.0, 7.0, 10.0]:
				cv.draw_circle(Vector2(x + ax, -10.0), 2.0, Color("#D8382E"))
				cv.draw_rect(Rect2(x + ax - 1.0, -11.0, 1.0, 1.0), Color("#FF9A8A"))
		"sled":
			cv.draw_rect(Rect2(x, -1.0, 18.0, 1.0), wood_d)
			cv.draw_rect(Rect2(x + 18.0, -3.0, 1.0, 2.0), wood_d)
			cv.draw_rect(Rect2(x + 17.0, -4.0, 2.0, 1.0), wood_d)
			for sx in [3.0, 13.0]:
				cv.draw_rect(Rect2(x + sx, -4.0, 1.0, 3.0), wood_d)
			cv.draw_rect(Rect2(x + 1.0, -6.0, 15.0, 2.0), Color("#D8483E"))
			cv.draw_rect(Rect2(x + 1.0, -6.0, 15.0, 1.0), Color("#F07A6E"))
			cv.draw_rect(Rect2(x + 2.0, -7.0, 13.0, 1.0), SNOW)
		"skis":
			for k in 2:
				var sx: float = x + float(k) * 3.0
				var col: Color = Color("#D8483E") if k == 0 else Color("#4A7AC8")
				cv.draw_line(Vector2(sx, -1.0), Vector2(sx + 3.0, -24.0), col, 1.0)
				cv.draw_rect(Rect2(sx + 3.0, -26.0, 2.0, 1.0), col)
				cv.draw_rect(Rect2(sx + 3.0, -25.0, 1.0, 1.0), col)
			cv.draw_rect(Rect2(x, -2.0, 6.0, 2.0), SNOW)
		"shovel":
			cv.draw_rect(Rect2(x + 2.0, -18.0, 1.0, 16.0), wood)
			cv.draw_rect(Rect2(x + 1.0, -24.0, 3.0, 1.0), wood_d)
			cv.draw_rect(Rect2(x + 2.0, -24.0, 1.0, 6.0), wood)
			cv.draw_rect(Rect2(x, -6.0, 5.0, 6.0), iron)
			cv.draw_rect(Rect2(x, -6.0, 5.0, 1.0), iron.lightened(0.35))
			cv.draw_rect(Rect2(x - 1.0, -2.0, 7.0, 2.0), SNOW)
		"woodstack":
			for row in 2:
				var n: int = 3 - row
				for k in n:
					var c: Vector2 = Vector2(x + 3.0 + float(row) * 2.5 + float(k) * 5.5, -3.0 - float(row) * 5.0)
					cv.draw_circle(c, 2.8, Color("#6A4030"))
					cv.draw_circle(c, 2.0, wood_l)
					cv.draw_rect(Rect2(c.round(), Vector2.ONE), Color("#A8703E"))
			if season() != "summer":
				cv.draw_rect(Rect2(x + 4.0, -11.0, 10.0, 2.0), SNOW)
		"scope":
			# Труба на треноге — смотреть на звёзды прямо с крыльца.
			var pivot: Vector2 = Vector2(x + 7.0, -11.0)
			for leg in [Vector2(x, 0.0), Vector2(x + 7.0, 0.0), Vector2(x + 14.0, 0.0)]:
				cv.draw_line(pivot, leg, wood_d, 1.0)
			cv.draw_line(pivot + Vector2(-4.0, 3.0), pivot + Vector2(6.0, -7.0), OUT, 4.0)
			cv.draw_line(pivot + Vector2(-4.0, 3.0), pivot + Vector2(6.0, -7.0), Color("#E3DDCD"), 2.0)
			cv.draw_rect(Rect2(pivot.x + 5.0, pivot.y - 9.0, 3.0, 3.0), Color("#E3B341"))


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


## Вывеска лавки над дверью: на дощечке — чем тут заняты. Рыбная лавка — рыбка, зелёная —
## яблоко, банк — золотая монетка с рыбкой, лавка игрушек — клубок.
func _shop_sign(c: Vector2, what: String) -> void:
	cv.draw_rect(Rect2(c.x - 1.0, c.y - 12.0, 2.0, 4.0), FRAME)
	cv.draw_rect(Rect2(c.x - 13.0, c.y - 8.0, 26.0, 16.0), FRAME)
	cv.draw_rect(Rect2(c.x - 12.0, c.y - 7.0, 24.0, 14.0), Color("#F2E6CC"))
	match what:
		"fish":
			# Рыбка: тело, хвост, глаз.
			cv.draw_rect(Rect2(c.x - 6.0, c.y - 3.0, 10.0, 6.0), Color("#3E8ED8"))
			cv.draw_rect(Rect2(c.x - 4.0, c.y - 4.0, 6.0, 8.0), Color("#3E8ED8"))
			cv.draw_colored_polygon(PackedVector2Array([c + Vector2(4.0, 0.0), c + Vector2(9.0, -4.0),
					c + Vector2(9.0, 4.0)]), Color("#2A6AB0"))
			cv.draw_rect(Rect2(c.x - 4.0, c.y - 2.0, 6.0, 1.0), Color("#8EC8F4"))
			cv.draw_rect(Rect2(c.x - 4.0, c.y - 1.0, 2.0, 2.0), Color("#FFFFFF"))
			cv.draw_rect(Rect2(c.x - 4.0, c.y, 1.0, 1.0), OUT)
		"green":
			# Яблоко с листиком.
			cv.draw_rect(Rect2(c.x - 4.0, c.y - 2.0, 8.0, 7.0), Color("#D8383E"))
			cv.draw_rect(Rect2(c.x - 5.0, c.y - 1.0, 10.0, 5.0), Color("#D8383E"))
			cv.draw_rect(Rect2(c.x - 3.0, c.y - 1.0, 2.0, 2.0), Color("#FFC8C0"))
			cv.draw_rect(Rect2(c.x, c.y - 5.0, 1.0, 3.0), Color("#6A4A2E"))
			cv.draw_rect(Rect2(c.x + 1.0, c.y - 5.0, 4.0, 2.0), Color("#4E9E3A"))
		"bank":
			# Монетка-рыбка: золотой кружок, на нём рыбка.
			cv.draw_circle(c, 6.0, Color("#B88A20"))
			cv.draw_circle(c, 5.0, Color("#F2C84A"))
			cv.draw_rect(Rect2(c.x - 3.0, c.y - 1.0, 5.0, 3.0), Color("#B88A20"))
			cv.draw_rect(Rect2(c.x + 2.0, c.y - 2.0, 2.0, 5.0), Color("#B88A20"))
			cv.draw_rect(Rect2(c.x - 3.0, c.y - 3.0, 2.0, 1.0), Color("#FFF2B0"))
		"toys":
			# Клубок с ниточкой.
			cv.draw_circle(c + Vector2(-1.0, 0.0), 5.0, Color("#B45ED8"))
			cv.draw_arc(c + Vector2(-1.0, 0.0), 3.0, 0.4, 2.6, 6, Color("#E6B8FF"), 1.0)
			cv.draw_arc(c + Vector2(-1.0, 0.0), 4.5, 3.4, 5.4, 6, Color("#7E3AA8"), 1.0)
			cv.draw_rect(Rect2(c.x + 4.0, c.y + 3.0, 5.0, 1.0), Color("#B45ED8"))


## Полосатый навес над витриной: у пекарни красный с кремовым, у лавок города — свой цвет.
const AWNING_RED: Color = Color("#D8483E")


func _awning(at: Vector2, sz: float, stripe: Color = AWNING_RED) -> void:
	var x0: float = at.x - 4.0
	var w: float = sz + 8.0
	var y: float = at.y - 7.0
	var k: int = 0
	var x: float = x0
	while x < x0 + w:
		var sw: float = minf(4.0, x0 + w - x)
		var col: Color = stripe if k % 2 == 0 else Color("#F6EAD2")
		cv.draw_rect(Rect2(x, y, sw, 5.0), col)
		cv.draw_rect(Rect2(x, y + 5.0, sw, 2.0), col.darkened(0.15))
		x += 4.0
		k += 1
	cv.draw_rect(Rect2(x0, y - 1.0, w, 1.0), stripe.darkened(0.35))


## Цвет перил балкончика: горожанин на балконе (CityCat.on_balcony) рисует их поверх себя.
func balcony_iron() -> Color:
	var st: Dictionary = pal if not pal.is_empty() else s()
	return (st["roof"] as Color).darkened(0.35)


## Котёнок в окне: голова и лапки над подоконником изнутри, в нижнем стекле. Моргает и иногда
## поводит ушком. Только рисунок: ни E, ни сети.
func _sill_kitten(spec: Array) -> void:
	var k: int = int(spec[0])
	if k < 0 or k >= windows.size():
		return
	var w: Array = windows[k]
	var at: Vector2 = w[0]
	var s: float = float(w[2])
	var coat: Dictionary = Avatar.cat_coat(int(spec[1]))
	var base: Color = coat["base"]
	var p1: Color = coat["p1"]
	var out: Color = Avatar.OUTLINE
	# Середина головы — в середине нижнего стекла; лапки — на внутреннем подоконнике.
	var cx: float = roundf(at.x + s * (0.25 if int(spec[2]) == 0 else 0.75))
	var sill: float = at.y + s - 3.0
	var phase: float = float(k) * 1.7
	var blink: bool = fmod(_t + phase, 4.2) < 0.18
	var ear: float = -1.0 if fmod(_t * 0.7 + phase, 6.0) < 0.3 else 0.0
	# Голова с ушками.
	cv.draw_rect(Rect2(cx - 4.0, sill - 8.0, 8.0, 7.0), out)
	cv.draw_rect(Rect2(cx - 4.0, sill - 10.0 + ear, 3.0, 3.0), out)
	cv.draw_rect(Rect2(cx + 1.0, sill - 10.0, 3.0, 3.0), out)
	cv.draw_rect(Rect2(cx - 3.0, sill - 7.0, 6.0, 5.0), base)
	cv.draw_rect(Rect2(cx - 3.0, sill - 9.0 + ear, 1.0, 2.0), p1)
	cv.draw_rect(Rect2(cx + 2.0, sill - 9.0, 1.0, 2.0), p1)
	# Глаза: моргает — щёлочки.
	var eye: Color = coat.get("iris", out)
	if blink:
		cv.draw_rect(Rect2(cx - 2.0, sill - 4.0, 1.0, 1.0), out)
		cv.draw_rect(Rect2(cx + 1.0, sill - 4.0, 1.0, 1.0), out)
	else:
		cv.draw_rect(Rect2(cx - 2.0, sill - 5.0, 1.0, 2.0), eye)
		cv.draw_rect(Rect2(cx + 1.0, sill - 5.0, 1.0, 2.0), eye)
	# Лапки на подоконнике.
	cv.draw_rect(Rect2(cx - 3.0, sill - 1.0, 2.0, 1.0), base)
	cv.draw_rect(Rect2(cx + 1.0, sill - 1.0, 2.0, 1.0), base)


## Балкончик городского дома: плита, перила и прутья — перед нижней половиной окна.
func _town_balcony(b: Rect2, st: Dictionary) -> void:
	var iron: Color = (st["roof"] as Color).darkened(0.35)
	var slab: Color = (st["wall"] as Color).darkened(0.22)
	cv.draw_rect(Rect2(b.position.x, b.end.y - 3.0, b.size.x, 3.0), slab)
	cv.draw_rect(Rect2(b.position.x, b.end.y - 3.0, b.size.x, 1.0), (st["wall"] as Color).lightened(0.15))
	cv.draw_rect(Rect2(b.position.x, b.position.y, b.size.x, 1.0), iron)
	var x: float = b.position.x
	while x < b.end.x:
		cv.draw_rect(Rect2(x, b.position.y, 1.0, b.size.y - 3.0), iron)
		x += 3.0
	cv.draw_rect(Rect2(b.end.x - 1.0, b.position.y, 1.0, b.size.y - 3.0), iron)


## Циферблат башенных часов (стрелки идут в _draw_live): светлый круг в тёмном ободе, метки
## на двенадцати, трёх, шести и девяти.
const CLOCK_R: float = 11.0


func _clock_face(c: Vector2) -> void:
	cv.draw_circle(c, CLOCK_R + 2.0, OUT)
	cv.draw_circle(c, CLOCK_R + 1.0, Color("#C8A040"))
	cv.draw_circle(c, CLOCK_R - 1.0, Color("#FFF8EA"))
	for k in 12:
		var a: float = float(k) * TAU / 12.0
		var long: bool = k % 3 == 0
		var at: Vector2 = (c + Vector2(cos(a), sin(a)) * (CLOCK_R - 3.0)).round()
		cv.draw_rect(Rect2(at - Vector2(0.0 if not long else 1.0, 0.0 if not long else 1.0),
				Vector2(1.0, 1.0) if not long else Vector2(2.0, 2.0)), OUT)


## Стрелки башенных часов: как у часов в домике горожанина — два оборота часовой за сутки
## Мурры, минутная — двадцать четыре.
func _clock_hands(c: Vector2) -> void:
	var hour_a: float = Game.time_of_day * TAU * 2.0 - PI * 0.5
	var min_a: float = Game.time_of_day * TAU * 24.0 - PI * 0.5
	cv.draw_line(c, c + Vector2(cos(hour_a), sin(hour_a)) * (CLOCK_R - 6.0), OUT, 2.0)
	cv.draw_line(c, c + Vector2(cos(min_a), sin(min_a)) * (CLOCK_R - 3.0), Color("#D84A5A"), 1.0)
	cv.draw_rect(Rect2(c - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), OUT)


## Флажок на шпиле ратуши: древко и вымпел в цвет крыши.
func _flag(st: Dictionary) -> void:
	var tower: Dictionary = {}
	for p in parts:
		if bool(p.get("tower", false)):
			tower = p
	if tower.is_empty():
		return
	var rc: Rect2 = _rect(tower)
	var tip: Vector2 = Vector2(roundf(rc.position.x + rc.size.x * 0.5), rc.position.y - float(tower["rise"]) - 8.0)
	cv.draw_rect(Rect2(tip.x, tip.y - 12.0, 1.0, 16.0), OUT)
	cv.draw_colored_polygon(PackedVector2Array([tip + Vector2(1.0, -12.0), tip + Vector2(11.0, -9.0),
			tip + Vector2(1.0, -6.0)]), Color("#E0483E"))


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
