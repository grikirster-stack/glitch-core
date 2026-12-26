extends CanvasLayer
## Лёгкая часть интерфейса — «Размер надписей» (#159): меню показывает и меняет его раньше, чем
## игра догрузится. Полная (ui.gd: HUD, окна, пауза) её продолжает и встаёт на её место (Late,
## docs/adr/0040-light-start.md). Чужих классов здесь только два — Profile и GamePad, у них меню
## берёт то же самое; автозагрузок быть не должно — как и в world_light.gd.

# ------------------------------------------------------------- РАЗМЕР ИНТЕРФЕЙСА (#159)
## Размеры шрифтов интерфейса, логические px слоя UI. Меньше FONT.small в игре нет:
## вшитые числа в draw_string и _text запрещены (tools/ui_scale_test.gd).
const FONT: Dictionary = {"small": 14, "body": 18, "title": 28}
## Доступные коэффициенты «Размера интерфейса» (ADR-005 § 8.1).
const SCALES: Array[float] = [1.0, 1.5, 2.0, 2.5]
## Основной текст (кегль FONT.body) не мельче столько мм: телефон и монитор.
const BODY_MM_PHONE: float = 4.0
const BODY_MM_PC: float = 3.0
## Экран с dpi не выше — монитор: умолчание 100 %.
const PC_DPI: int = 110

## Коэффициент интерфейса. Это scale слоёв UI; мир (камера, ViewZoom) от него не зависит.
var ui_scale: float = 1.0
## Коэффициент сменили (меню, профиль): раскладка пересчитана.
signal ui_scale_changed


## Логических px в миллиметре: dpi экрана, окно в физических px, холст (viewport) — как
## в TouchControls._scale.
static func px_per_mm(dpi: int, win: Vector2, vp: Vector2) -> float:
	if dpi <= 0 or win.y <= 0.0 or vp.y <= 0.0:
		return 0.0
	return float(dpi) / 25.4 * vp.y / win.y


## Кегль font_px при коэффициенте s на экране с px_per_mm, мм.
static func size_mm(font_px: float, s: float, ppm: float) -> float:
	return font_px * s / ppm if ppm > 0.0 else 0.0


## Умолчание от экрана (первый запуск): наименьший коэффициент, при котором FONT.body не
## мельче BODY_MM_PHONE; монитор (dpi ≤ PC_DPI) и неизвестный dpi — 1.0.
static func default_scale(dpi: int, win: Vector2, vp: Vector2) -> float:
	var ppm: float = px_per_mm(dpi, win, vp)
	if ppm <= 0.0 or dpi <= PC_DPI:
		return 1.0
	for s in SCALES:
		if size_mm(float(FONT["body"]), s, ppm) >= BODY_MM_PHONE:
			return s
	return SCALES[SCALES.size() - 1]


## Ближайший доступный коэффициент (битое значение из профиля → 1.0).
static func snap_scale(v: float) -> float:
	var best: float = 1.0
	var bd: float = INF
	for s in SCALES:
		if absf(s - v) < bd:
			bd = absf(s - v)
			best = s
	return best


## Следующий коэффициент по кругу (кнопка в меню).
static func next_scale(v: float) -> float:
	var i: int = SCALES.find(snap_scale(v))
	return SCALES[(i + 1) % SCALES.size()]


static func scale_text(v: float) -> String:
	return "%d %%" % int(roundf(v * 100.0))


## Задать коэффициент (меню, профиль) и сразу применить. save — записать в профиль.
func set_ui_scale(v: float, save: bool = true) -> void:
	ui_scale = snap_scale(v)
	if save:
		Profile.write_ui_scale(ui_scale)
	_apply_scale()
	ui_scale_changed.emit()


## Окон у лёгкого слоя нет: раскладывать нечего (полный — ui.gd).
func _apply_scale() -> void:
	pass


## Коэффициент при запуске: из профиля; поля нет (первый запуск) — от экрана, и записать.
func _initial_scale() -> float:
	var saved: float = Profile.read_ui_scale()
	if saved > 0.0:
		return snap_scale(saved)
	var s: float = default_scale(DisplayServer.screen_get_dpi(), Vector2(get_window().size),
			get_viewport().get_visible_rect().size)
	Profile.write_ui_scale(s)
	return s


func _ready() -> void:
	layer = 10
	ui_scale = _initial_scale()
	GamePad.setup()   # A и B геймпада — кнопки меню (docs/adr/0032-gamepad.md)
