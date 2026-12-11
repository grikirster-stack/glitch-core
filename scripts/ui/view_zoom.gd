class_name ViewZoom
extends Node2D
## Зум камеры своего героя: ближе — рассмотреть, дальше — увидеть картину целиком.
##
## ПК: Ctrl + колесо мыши (и прокрутка трекпада) — шаг STEP, + и − (и на цифровом блоке) —
## тоже, средняя кнопка мыши — сброс к DEFAULT, щипок трекпада (InputEventMagnifyGesture).
## Колесо и клавиши доводят зум плавно (SMOOTH). Телефон: щипок двумя пальцами по миру
## ведёт TouchControls — set_now() без доводки, зум идёт ровно за пальцами.
##
## Само колесо, без Ctrl, листает предметы хотбара — как в Minecraft и Terraria: дети
## крутят колесо, чтобы взять другой блок, а экран от этого уезжал (docs/kids-controls.md).
## Кому привычнее зум колесом — кнопка «Колесо мыши: зум» на странице «Управление» в паузе
## (wheel_zoom): тогда наоборот, колесо — зум, Ctrl + колесо — предметы.
##
## Зум не трогаем, пока открыта панель или пауза (колесо там листает списки) и вне
## забега. В портрете герой выше центра, чтобы пальцы не закрывали землю перед ним.
##
## Выбранный зум живёт в профиле ([view] zoom, Profile.read_zoom/write_zoom) и
## переживает перезапуск. Пишем не на каждый шаг колеса, а через SAVE_DELAY после
## последнего изменения (и при уходе узла). В тестовом прогоне профиль свой
## (TestEnv) — тесты видят DEFAULT.
##
## Камеру пишем, только пока зум доводится: инструменты (gallery_dump) ставят
## camera.zoom сами, и устоявшийся ViewZoom им не мешает.

## Зум по умолчанию: px экрана на px мира (прежний постоянный зум игры).
const DEFAULT: float = 2.2
## Дальше всего: обзор вдвое шире обычного.
const MIN: float = 1.1
## Ближе всего: вдвое ближе обычного.
const MAX: float = 4.4
## Шаг колеса и клавиш (множитель).
const STEP: float = 1.2
## Скорость доводки к цели, 1/с: за 0,2 с проходит ~95 % пути.
const SMOOTH: float = 14.0
## Через сколько секунд после последнего изменения зум уходит в профиль.
const SAVE_DELAY: float = 1.0
## Доля высоты кадра над героем в сенсорном портрете.
const PORTRAIT_HERO_Y: float = 0.40

## Камера героя (Player создаёт её и этот узел вместе).
var camera: Camera2D = null
## Куда идёт зум и где он сейчас.
var target: float = DEFAULT
var current: float = DEFAULT
## До записи в профиль, с; < 0 — писать нечего.
var _save_t: float = -1.0
## «Колесо мыши: зум» (Profile.read_wheel_zoom): читается при входе в забег, меняется кнопкой
## на странице «Управление» в паузе (PauseMenu._on_wheel_pressed).
var wheel_zoom: bool = false
## Недокрученный шаг трекпада: прокрутка идёт долями, ячейка меняется на целом шаге.
var _slot_acc: float = 0.0


func _ready() -> void:
	name = "ViewZoom"
	var saved: float = Profile.read_zoom()
	target = clampf(saved, MIN, MAX) if saved > 0.0 else DEFAULT
	current = target
	wheel_zoom = Profile.read_wheel_zoom()
	_apply()


## Шагнуть зумом: steps > 0 — ближе, < 0 — дальше (дробные — прокрутка трекпада).
func step(steps: float) -> void:
	zoom_to(target * pow(STEP, steps))


## Плавно к зуму z.
func zoom_to(z: float) -> void:
	z = clampf(z, MIN, MAX)
	if z == target:
		return
	target = z
	_save_t = SAVE_DELAY


## Сразу зум z, без доводки (щипок: зум идёт за пальцами).
func set_now(z: float) -> void:
	zoom_to(z)
	current = target
	_apply()


func reset() -> void:
	zoom_to(DEFAULT)


## Колесо мыши на steps щелчков (вверх — больше нуля). Без Ctrl — предметы хотбара, с Ctrl —
## зум; с настройкой «Колесо мыши: зум» — наоборот.
func wheel(steps: float, ctrl: bool) -> void:
	if ctrl != wheel_zoom:
		step(steps)
	else:
		scroll_slots(steps)


## Листать хотбар: колесо вниз — следующая ячейка справа, вверх — слева, по кругу (как в
## Minecraft). Пустые ячейки не пропускаем: пустая лапа тоже нужна — разобрать постройку.
func scroll_slots(steps: float) -> void:
	var p: Node = get_parent()
	var inv: Inventory = p.get("inv") as Inventory if p != null else null
	if inv == null or inv.hotbar_size <= 0:
		return
	_slot_acc += steps
	var whole: int = int(_slot_acc)
	if whole == 0:
		return
	_slot_acc -= float(whole)
	inv.selected = posmod(inv.selected - whole, inv.hotbar_size)


## Зум сейчас можно менять: идёт забег, нет панели и паузы.
func allowed() -> bool:
	# В редакторе карты камера своя (MapEditor): колесо и клавиши зума — её.
	return camera != null and Game.state == Game.State.PLAYING and not UI.blocking() and not Game.editing


func _unhandled_input(event: InputEvent) -> void:
	if not allowed():
		return
	var used: bool = true
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event
		var f: float = mb.factor if mb.factor > 0.0 else 1.0
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				wheel(f, mb.ctrl_pressed)
			MOUSE_BUTTON_WHEEL_DOWN:
				wheel(-f, mb.ctrl_pressed)
			MOUSE_BUTTON_MIDDLE:
				reset()
			_:
				used = false
	elif event is InputEventKey and event.pressed:
		match (event as InputEventKey).keycode:
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				step(1.0)
			KEY_MINUS, KEY_KP_SUBTRACT:
				step(-1.0)
			_:
				used = false
	elif event is InputEventMagnifyGesture:
		zoom_to(target * (event as InputEventMagnifyGesture).factor)
	else:
		used = false
	if used:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if current != target:
		current = target + (current - target) * exp(-SMOOTH * delta)
		if absf(current - target) < 0.002:
			current = target
		_apply()
	else:
		_frame_player(get_viewport().get_visible_rect().size)
	if _save_t >= 0.0:
		_save_t -= delta
		if _save_t < 0.0:
			Profile.write_zoom(target)


func _exit_tree() -> void:
	if _save_t >= 0.0:
		_save_t = -1.0
		Profile.write_zoom(target)


func _apply() -> void:
	if camera != null:
		camera.zoom = Vector2(current, current)
		_frame_player(get_viewport().get_visible_rect().size)


## Сдвигаем родителя камеры: её границы мира, показ цели и тряска продолжают работать.
func _frame_player(canvas: Vector2) -> void:
	var focus_y: float = canvas.y * (0.5 - PORTRAIT_HERO_Y) / camera.zoom.y if UI.touch_portrait(canvas) else 0.0
	if not is_equal_approx(position.y, focus_y):
		position.y = focus_y
