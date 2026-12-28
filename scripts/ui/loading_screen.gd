class_name LoadingScreen
extends Control
## Экран входа в чужой мир (#1516). Клиент строит мир по сиду сразу, а настоящий — с постройками и с
## местом своего героя — приходит снимком. На плохой связи это не доли секунды: раньше игрок видел
## мир-заготовку «День 1», и кот в ней стоял внутри породы. Теперь он видит, сколько уже пришло: на
## полоске спит его котик и просыпается по мере того, как мир приходит (WakingCat).
##
## Живёт в своём CanvasLayer (LAYER, main.gd). Сцена получает _input раньше автозагрузок: пока экран
## открыт, ни кнопки телефона, ни окна игры касаний не получают.

## Выше паузы (25): под экраном ничего нажать нельзя.
const LAYER: int = 26
const DESIGN: Vector2 = Vector2(640, 340)
## Столько ни одной новой части — связи, считай, нет, мс.
const STUCK_MS: int = 45000
## Столько — ещё не беда, но игроку пора сказать, что дело в связи, мс.
const SLOW_MS: int = 6000
const BAR: Vector2 = Vector2(300, 14)
## Верх полоски — от середины экрана: выше неё котик и заголовок, ниже — слова и кнопка.
const BAR_Y: float = 4.0
const BUTTON: Vector2 = Vector2(180, 46)
const C_BACK: Color = Color(0.07, 0.08, 0.13)
const C_TITLE: Color = Color(1.0, 0.93, 0.78)
const C_NOTE: Color = Color(0.72, 0.78, 0.9)
const C_BAR: Color = Color(0.45, 0.9, 0.75)
const LOST: String = "Мир не пришёл: связь слишком плохая. Попробуй ещё раз поближе к Wi-Fi."   # i18n: таблица

## Кнопка «В меню» в координатах экрана (без масштаба).
var menu_rect: Rect2 = Rect2()
## Сколько раз экран открывался (сценарии).
var shown: int = 0
var cat: WakingCat = WakingCat.new()
var _progress: float = 0.0
var _moved_ms: int = 0
var _left: bool = false
var _t: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	cat.dress(Net.local_profile)
	cat.scale = Vector2(3.0, 3.0)
	add_child(cat)
	get_viewport().size_changed.connect(_fit)
	UI.ui_scale_changed.connect(_fit)
	_fit()
	_process(0.0)


func _fit() -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var k: float = EndScreen.fit_scale(vp, DESIGN, UI.ui_scale)
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	scale = Vector2.ONE * k
	position = Vector2.ZERO
	size = vp / k
	cat.position = Vector2(size.x * 0.5, size.y * 0.5 + BAR_Y).round()   # лежит на полоске
	queue_redraw()


func _process(delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var on: bool = Game.net_world != null and Game.net_world.entering()
	if on != visible:
		visible = on
		_moved_ms = now
		_progress = 0.0
		if on:
			shown += 1
			cat.wake = 0.0
	if not on:
		return
	_t += delta
	var p: float = Game.net_world.snapshot_progress()
	if p != _progress:
		_progress = p
		cat.aim = p
		_moved_ms = now
	elif now - _moved_ms > STUCK_MS:
		_leave(LOST)
	queue_redraw()


func _leave(reason: String) -> void:
	if _left:
		return
	_left = true
	Net.leave(reason)   # в меню уводят NetLobby и main._on_net_ended, как при обрыве


func _input(event: InputEvent) -> void:
	if not visible or event is InputEventMouseMotion:
		return
	get_viewport().set_input_as_handled()
	var at: Vector2 = Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		at = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		at = event.position
	if (at != Vector2.INF and menu_rect.has_point(at / scale.x)) \
			or (event.is_action_pressed("ui_cancel")):
		_leave("")


func _draw() -> void:
	var f: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), C_BACK)
	var mid: Vector2 = size * 0.5
	_line(f, mid.y - 132.0, tr("Заходим в мир…"), 26, C_TITLE)
	var bar: Rect2 = Rect2(mid.x - BAR.x * 0.5, mid.y + BAR_Y, BAR.x, BAR.y)
	draw_rect(bar, Color(1, 1, 1, 0.12))
	draw_rect(Rect2(bar.position, Vector2(BAR.x * _progress, BAR.y)), C_BAR)
	draw_rect(bar, Color(1, 1, 1, 0.35), false, 1.0)
	# Ещё ни одной части — огонёк бегает по полосе: видно, что игра не зависла.
	if _progress <= 0.0:
		var x: float = (sin(_t * 2.5) * 0.5 + 0.5) * (BAR.x - 40.0)
		draw_rect(Rect2(bar.position + Vector2(x, 0.0), Vector2(40.0, BAR.y)), Color(C_BAR, 0.6))
	var note: String = tr("Готово %d%%") % int(_progress * 100.0)
	if Time.get_ticks_msec() - _moved_ms > SLOW_MS:
		note = tr("Связь слабая — ждём, мир придёт.")
	_line(f, mid.y + 44.0, note, 15, C_NOTE)
	menu_rect = Rect2(mid.x - BUTTON.x * 0.5, mid.y + 74.0, BUTTON.x, BUTTON.y)
	draw_rect(menu_rect, Color(1, 1, 1, 0.1))
	draw_rect(menu_rect, Color(1, 1, 1, 0.4), false, 1.0)
	_line(f, menu_rect.get_center().y + 6.0, tr("В меню"), 17, Color.WHITE)


func _line(f: Font, y: float, text: String, px: int, color: Color) -> void:
	draw_string(f, Vector2(12.0, y), text, HORIZONTAL_ALIGNMENT_CENTER, size.x - 24.0, px, color)
