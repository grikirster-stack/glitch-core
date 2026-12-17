class_name WorldCard
extends Button
## Карточка мира в меню «Наши миры» (WorldList): открытка слева, справа — название, что это
## за мир и строка состояния по итогу пробы (ServerProbe): «в сети · котиков: 3», «спит»,
## «в сети, но мир обновился — обнови игру». Тап — войти (решает меню).

const H: float = 104.0
## Пиксель открытки на экране: 32 × 14 «пикселей» — 160 × 70.
const ART_PX: float = 5.0
const PAD: float = 12.0
const C_TITLE: Color = Color(0.96, 0.95, 0.9)
const C_ABOUT: Color = Color(0.72, 0.76, 0.84)
const C_OK: Color = Color(0.5, 0.92, 0.55)
const C_WARN: Color = Color(1.0, 0.82, 0.45)
const C_OFF: Color = Color(0.56, 0.58, 0.64)
const C_FRAME: Color = Color(0.05, 0.06, 0.09)
## Небо открытки по биому: [верх, низ]. Чужой биом — как луг.
const SKIES: Dictionary = {
	"meadow": [Color("#78BEF0"), Color("#FAE1BE")],
	"snow": [Color("#181C3C"), Color("#46507E")],
	"mushroom": [Color("#2A1B45"), Color("#7A4FA0")],
	"city": [Color("#1B2233"), Color("#5A6B8C")],
	"mountains": [Color("#6FA8DC"), Color("#D9E6F2")],
	"hell": [Color("#3A0F12"), Color("#B5482A")],
	"forest": [Color("#0E2A1E"), Color("#4E8A6A")],
	"bones": [Color("#3A2418"), Color("#C88A50")],
}

## Запись мира (WorldList.clean) и итог пробы ({} — ещё спрашиваем).
var world: Dictionary = {}
var probe: Dictionary = {}


func _init() -> void:
	custom_minimum_size = Vector2(0, H)
	focus_mode = Control.FOCUS_ALL
	text = ""


func setup(w: Dictionary) -> void:
	world = w
	tooltip_text = "%s:%d" % [String(w.get("host", "")), int(w.get("port", 0))]
	queue_redraw()


func set_probe(r: Dictionary) -> void:
	probe = r
	queue_redraw()


## Строка состояния и её цвет.
func status_text() -> String:
	return WorldList.status_line(probe)


func status_color() -> Color:
	if probe.is_empty() or not bool(probe.get("online", false)):
		return C_OFF
	return C_OK if WorldList.can_join(probe) else C_WARN


## Где на карточке открытка.
func art_rect() -> Rect2:
	var art: Vector2 = Vector2(float(WorldList.ART_W), float(WorldList.ART_H)) * ART_PX
	return Rect2(Vector2(PAD, floorf((size.y - art.y) * 0.5)), art)


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var r: Rect2 = art_rect()
	draw_rect(r.grow(2.0), C_FRAME)
	draw_art(self, r, world.get("art", []), String(world.get("biome", "meadow")),
			bool(probe.get("online", false)) or probe.is_empty())
	var x: float = r.end.x + PAD + 4.0
	var w: float = maxf(40.0, size.x - x - PAD)
	# Названия наших миров есть в каталоге перевода (WorldList.WORLDS); чужое остаётся как есть.
	draw_string(font, Vector2(x, r.position.y + 20.0), tr(String(world.get("title", ""))), HORIZONTAL_ALIGNMENT_LEFT, w, 24, C_TITLE)
	draw_string(font, Vector2(x, r.position.y + 44.0), tr(String(world.get("about", ""))), HORIZONTAL_ALIGNMENT_LEFT, w, 15, C_ABOUT)
	var col: Color = status_color()
	draw_rect(Rect2(x, r.end.y - 15.0, 10.0, 10.0), col)
	draw_string(font, Vector2(x + 18.0, r.end.y - 5.0), status_text(), HORIZONTAL_ALIGNMENT_LEFT, w - 18.0, 16, col)


## Открытка мира в прямоугольнике r: небо по биому и рисунок rows (WorldList: точка — небо,
## цифра — цвет палитры ателье). Рисунка нет — небо и земля цвета биома. awake = false —
## мир спит: открытка тусклая.
static func draw_art(canvas: CanvasItem, r: Rect2, rows: Array, biome: String, awake: bool = true) -> void:
	var sky: Array = SKIES.get(biome, SKIES["meadow"])
	var px: Vector2 = Vector2(r.size.x / float(WorldList.ART_W), r.size.y / float(WorldList.ART_H))
	for y in WorldList.ART_H:
		var f: float = float(y) / float(WorldList.ART_H - 1)
		canvas.draw_rect(Rect2(r.position.x, r.position.y + float(y) * px.y, r.size.x, px.y), (sky[0] as Color).lerp(sky[1], f))
	if rows.size() == WorldList.ART_H:
		for y in WorldList.ART_H:
			var row: String = String(rows[y])
			var x: int = 0
			while x < mini(row.length(), WorldList.ART_W):
				var ch: String = row[x]
				if ch == ".":
					x += 1
					continue
				var x0: int = x
				while x < row.length() and row[x] == ch:
					x += 1
				var c: int = Atelier.HEX.find(ch)
				if c > 0:
					canvas.draw_rect(Rect2(r.position.x + float(x0) * px.x, r.position.y + float(y) * px.y,
							float(x - x0) * px.x, px.y), Atelier.PALETTE[c])
	else:
		var ground: Color = Biomes.COLORS.get(biome, Color("#8ED443"))
		canvas.draw_rect(Rect2(r.position.x, r.end.y - 3.0 * px.y, r.size.x, 3.0 * px.y), ground)
	if not awake:
		canvas.draw_rect(r, Color(0.05, 0.06, 0.1, 0.55))
