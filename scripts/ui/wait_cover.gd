class_name WaitCover
extends Control
## Экран ожидания (docs/adr/0040-light-start.md, § 9): ночь на Мурре, на холме спит котик игрока
## (WakingCat). Чем больше сделано, тем светлее небо и тем бодрее котик; под ним — следы лапок, по одному на
## каждое сделанное дело, и слова, что делается сейчас. Всё это — настоящий ход сборки игры (Late.STEPS).
##
## Под экраном ничего не нажать: щелчок остаётся на нём, фокус клавиатуры и геймпада — тоже.
## Игры здесь упоминать нельзя, как и в меню (tools/boot_weight.py).

## Рисунок считается в «пикселях» рисунка: столько их в ширину и в высоту занимает сценка.
const SCENE: Vector2 = Vector2(100.0, 84.0)
## Земля под котиком — на такой доле высоты экрана.
const GROUND: float = 0.62
## Небо сверху вниз: ночью и на рассвете.
const NIGHT: Array[Color] = [Color("#0D0B1E"), Color("#14112A"), Color("#1B1736"), Color("#241E44"), Color("#2E2752")]
const DAWN: Array[Color] = [Color("#4B3A7E"), Color("#6B4C9A"), Color("#9A68AE"), Color("#C98BB4"), Color("#F0B9A6")]
const HILL_NIGHT: Color = Color("#191430")
const HILL_DAWN: Color = Color("#3A2A58")
const GRASS_NIGHT: Color = Color("#3A3060")
const GRASS_DAWN: Color = Color("#7A57A6")
const C_TITLE: Color = Color(1.0, 0.95, 0.82)
const C_STEP: Color = Color(0.86, 0.88, 1.0)
const STARS: Array[Vector2] = [Vector2(0.08, 0.12), Vector2(0.19, 0.3), Vector2(0.27, 0.07), Vector2(0.36, 0.2),
		Vector2(0.45, 0.05), Vector2(0.58, 0.16), Vector2(0.66, 0.28), Vector2(0.72, 0.08), Vector2(0.83, 0.34),
		Vector2(0.9, 0.14), Vector2(0.96, 0.27), Vector2(0.05, 0.42), Vector2(0.94, 0.47)]
## След лапки: подушечка и четыре пальчика, от левого верхнего угла.
const PAW: Array[Rect2] = [Rect2(1.0, 3.0, 4.0, 2.0), Rect2(2.0, 2.0, 2.0, 1.0), Rect2(0.0, 1.0, 1.0, 1.0),
		Rect2(1.0, 0.0, 1.0, 1.0), Rect2(4.0, 0.0, 1.0, 1.0), Rect2(5.0, 1.0, 1.0, 1.0)]
const PAW_STEP: float = 10.0

var cat: WakingCat = WakingCat.new()
var title: Label = _label(30, C_TITLE)
var words: Label = _label(22, C_STEP)
## Сколько дел сделано и сколько их всего: столько следов лапок горит под котиком.
var done: int = 0
var total: int = 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		set_focus_neighbor(side, ^".")
	focus_next = ^"."
	focus_previous = ^"."
	add_child(cat)
	add_child(title)
	add_child(words)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	_fit()


func _process(_delta: float) -> void:
	queue_redraw()   # небо светлеет вместе с котиком, звёзды мерцают


## Игра собирается: дела и слова — из Late.
func show_loading() -> void:
	title.text = "Игра просыпается…"
	total = Late.STEPS.size()
	done = Late.steps_done()
	cat.aim = float(done) / float(total)
	words.text = Late.step_now()


## Мир строится: новых кадров в это время нет, поэтому котик уже на лапках, а следы горят все.
func show_building() -> void:
	title.text = "Строим мир…"
	total = Late.STEPS.size()
	done = total
	cat.aim = 1.0
	cat.wake = 1.0
	words.text = ""


## Размер «пикселя» рисунка: сценка помещается и на лежащем телефоне, и на стоящем.
func pixel() -> float:
	return maxf(2.0, floorf(minf(size.x / SCENE.x, size.y / SCENE.y)))


func _fit() -> void:
	var px: float = pixel()
	var ground: float = roundf(size.y * GROUND)
	cat.scale = Vector2(px, px)
	cat.position = Vector2(roundf(size.x * 0.5), ground)
	title.position = Vector2(0.0, maxf(12.0, ground - 46.0 * px - title.size.y))
	title.size.x = size.x
	words.position = Vector2(0.0, ground + 17.0 * px)
	words.size.x = size.x
	queue_redraw()


static func _label(font_size: int, tint: Color) -> Label:
	var label: Label = Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.12, 0.8))
	label.add_theme_constant_override("outline_size", 6)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	var px: float = pixel()
	var day: float = smoothstep(0.1, 1.0, cat.wake)
	var ground: float = roundf(size.y * GROUND)
	_draw_sky(px, day, ground)
	_draw_hill(px, day, ground)
	var left: float = roundf(size.x * 0.5 - (float(total) * PAW_STEP - 4.0) * 0.5 * px)
	for i in total:
		# Лапки ступают по очереди: левая чуть выше, правая ниже.
		var at: Vector2 = Vector2(left + float(i) * PAW_STEP * px, ground + (8.0 if i % 2 == 0 else 10.0) * px)
		var tint: Color = WakingCat.GLOW if i < done else Color(1.0, 1.0, 1.0, 0.14)
		for part in PAW:
			draw_rect(Rect2(at + part.position * px, part.size * px), tint)


func _draw_sky(px: float, day: float, ground: float) -> void:
	var band: float = ceilf((ground + 8.0 * px) / float(NIGHT.size()) / px) * px
	for i in NIGHT.size():
		var tint: Color = NIGHT[i].lerp(DAWN[i], day)
		draw_rect(Rect2(0.0, float(i) * band, size.x, band), tint)
		if i == 0:
			continue
		# Полосы неба сходятся «шахматкой», как на заставке.
		var x: float = 0.0
		while x < size.x:
			draw_rect(Rect2(x, float(i) * band - px, px, px), tint)
			draw_rect(Rect2(x + 2.0 * px, float(i) * band - 2.0 * px, px, 2.0 * px), tint)
			x += 4.0 * px
	for i in STARS.size():
		var spot: Vector2 = (STARS[i] * Vector2(size.x, ground) / px).round() * px
		var shine: float = 1.0 if GlitchCalm.calm else 0.65 + 0.35 * sin(cat.t * 1.7 + float(i) * 2.1)
		draw_rect(Rect2(spot, Vector2(px, px)), Color(1.0, 0.97, 0.85, shine * (1.0 - day * 0.8)))


## Холм — спина Мурры: пологий, по краям экрана ниже, сверху кромка травы.
func _draw_hill(px: float, day: float, ground: float) -> void:
	var earth: Color = HILL_NIGHT.lerp(HILL_DAWN, day)
	var grass: Color = GRASS_NIGHT.lerp(GRASS_DAWN, day)
	var column: float = 4.0 * px
	var x: float = 0.0
	while x < size.x:
		var off: float = (x + column * 0.5 - size.x * 0.5) / (size.x * 0.5)
		var top: float = ground + roundf(off * off * 9.0) * px
		draw_rect(Rect2(x, top, column, size.y - top), earth)
		draw_rect(Rect2(x, top, column, px), grass)
		if int(x / column) % 5 == 2:
			draw_rect(Rect2(x + px, top - px, px, px), grass)
		x += column
