class_name WorldCard
extends Button
## Карточка мира в меню «Наши миры» (WorldList): открытка слева, справа — название, что это
## за мир и строка состояния по итогу пробы (ServerProbe): «в сети · котиков: 3», «спит»,
## «не дозвались — проверь интернет», «в сети, но мир обновился — обнови игру». Тап — войти (решает меню). Котик в мире уже был —
## у правого края штемпель паспорта (Passport): лапка и дата первого прилёта.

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

## Штемпель паспорта: радиус кольца, наклон и цвет чернил по краю мира. Чужой край — синие.
const STAMP_R: float = 34.0
const STAMP_TILT: float = -0.22
## Звёздочка за помощь соседу: золотая, в тёмной кайме, на кольце штемпеля справа сверху.
const STAR: Color = Color("#F2D03B")
const STAR_EDGE: Color = Color("#3A2A10")
const STAR_R: float = 11.0
const HELP_TIP: String = "Звёздочка на штампе: помощь соседу этого мира"   # i18n: таблица
const STAMP_INK: Dictionary = {
	"meadow": Color("#3E9E55"), "snow": Color("#3E6FD8"), "mushroom": Color("#7B4BC8"), "city": Color("#5A6B8C"),
	"mountains": Color("#8E623E"), "hell": Color("#E0483E"), "forest": Color("#2FB5A8"), "bones": Color("#C88A50"),
}

## Запись мира (WorldList.clean) и итог пробы ({} — ещё спрашиваем).
var world: Dictionary = {}
var probe: Dictionary = {}
## Штамп паспорта: unix-время первого прилёта в этот мир; 0 — котик здесь не был.
var stamped_at: int = 0:
	set(v):
		stamped_at = v
		queue_redraw()
## Звёздочка на штампе: котик помог соседу этого мира (ADR-009, К6, § 23). Подсказка карточки
## говорит, за что она.
var helped: bool = false:
	set(v):
		helped = v
		tooltip_text = _address() + ("\n" + tr(HELP_TIP) if v else "")
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(0, H)
	focus_mode = Control.FOCUS_ALL
	text = ""


func setup(w: Dictionary) -> void:
	world = w
	tooltip_text = _address()
	queue_redraw()


func _address() -> String:
	return "%s:%d" % [String(world.get("host", "")), int(world.get("port", 0))]


func set_probe(r: Dictionary) -> void:
	probe = r
	queue_redraw()


## Строка состояния и её цвет.
func status_text() -> String:
	return WorldList.status_line(probe)


func status_color() -> Color:
	if ServerProbe.lost(probe):
		return C_WARN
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
	# Штемпель у правого края: надписи до него не доходят.
	var right: float = stamp_center().x - STAMP_R - 6.0 if stamped_at > 0 else size.x - PAD
	var w: float = maxf(40.0, right - x)
	# Названия наших миров есть в каталоге перевода (WorldList.WORLDS); чужое остаётся как есть.
	draw_string(font, Vector2(x, r.position.y + 20.0), tr(String(world.get("title", ""))), HORIZONTAL_ALIGNMENT_LEFT, w, 24, C_TITLE)
	draw_string(font, Vector2(x, r.position.y + 44.0), tr(String(world.get("about", ""))), HORIZONTAL_ALIGNMENT_LEFT, w, 15, C_ABOUT)
	var col: Color = status_color()
	draw_rect(Rect2(x, r.end.y - 15.0, 10.0, 10.0), col)
	draw_string(font, Vector2(x + 18.0, r.end.y - 5.0), status_text(), HORIZONTAL_ALIGNMENT_LEFT, w - 18.0, 16, col)
	if stamped_at > 0:
		_draw_stamp(font)


## Центр штемпеля паспорта: у правого края карточки, посередине по высоте.
func stamp_center() -> Vector2:
	return Vector2(size.x - PAD - STAMP_R - 4.0, size.y * 0.5)


## Где штемпель на карточке (без наклона).
func stamp_rect() -> Rect2:
	return Rect2(stamp_center() - Vector2(STAMP_R, STAMP_R), Vector2(STAMP_R, STAMP_R) * 2.0)


## Штемпель: два кольца, лапка и дата первого прилёта — чернилами цвета края мира, чуть набок,
## как ставят штамп от руки. Слов на нём нет: дата и лапка понятны на любом языке.
func _draw_stamp(font: Font) -> void:
	var ink: Color = STAMP_INK.get(String(world.get("biome", "meadow")), Color("#3E6FD8"))
	ink.a = 0.9
	draw_set_transform(stamp_center(), STAMP_TILT, Vector2.ONE)
	draw_circle(Vector2.ZERO, STAMP_R, Color(0.96, 0.94, 0.86, 0.12))
	draw_arc(Vector2.ZERO, STAMP_R, 0.0, TAU, 48, ink, 3.0)
	draw_arc(Vector2.ZERO, STAMP_R - 6.0, 0.0, TAU, 48, ink, 1.5)
	# Лапка: подушечка и четыре пальчика.
	var paw: Vector2 = Vector2(0.0, -6.0)
	draw_circle(paw + Vector2(0.0, 3.0), 6.5, ink)
	for toe in [Vector2(-8.0, -4.0), Vector2(-3.0, -9.0), Vector2(3.0, -9.0), Vector2(8.0, -4.0)]:
		draw_circle(paw + toe, 2.8, ink)
	draw_string(font, Vector2(-STAMP_R, 19.0), Passport.date_text(stamped_at), HORIZONTAL_ALIGNMENT_CENTER,
			STAMP_R * 2.0, 15, ink)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if helped:
		_draw_star(star_center())


## Центр звёздочки за помощь: на кольце штемпеля справа сверху — её не спутать с лапкой и датой.
func star_center() -> Vector2:
	return stamp_center() + Vector2(STAMP_R * 0.72, -STAMP_R * 0.72)


## Пятилучевая звёздочка в тёмной кайме: видна и на светлых чернилах, и на тёмной карточке.
func _draw_star(c: Vector2) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	var edge: PackedVector2Array = PackedVector2Array()
	for k in 10:
		var a: float = -PI * 0.5 + float(k) * PI / 5.0
		var r: float = STAR_R if k % 2 == 0 else STAR_R * 0.45
		pts.append(c + Vector2(cos(a), sin(a)) * r)
		edge.append(c + Vector2(cos(a), sin(a)) * (r + 2.5))
	draw_colored_polygon(edge, STAR_EDGE)
	draw_colored_polygon(pts, STAR)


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
