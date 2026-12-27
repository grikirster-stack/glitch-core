class_name GamePad
extends RefCounted
## Геймпад на ПК (доступность, docs/adr/0032-gamepad.md): котик слушается геймпада так же, как
## клавиатуры и мыши. Код игры по-прежнему спрашивает клавиши по смыслу — KEY_A, KEY_SPACE, KEY_E
## (Player._key) — и кнопки мыши (Player._mouse_raw); здесь только перевод кнопок, стиков и курков
## в них. Окна, пауза и меню слушают кнопки сами (UI._pad_button, PauseMenu._input,
## MainMenu._input): там кнопка значит «назад», «рюкзак» или «пауза».
##
## Раскладка — как у Майнкрафта на приставке; кнопки названы по месту, как у Xbox (A — нижняя):
##   левый стик и крестовина — идти; вверх — прыжок и лиана, вниз — слезть;
##   A — прыжок; нажать левый стик — бежать (до остановки);
##   правый стик — прицел: крестик у котика, наклон сильнее — крестик дальше;
##   RT — копать, рубить, бить (левая кнопка мыши); LT — ставить, открывать (правая);
##   X — действие рядом (E); B — импульс (Q), в окне — «назад»; нажать правый стик — забрать (X);
##   Y — рюкзак; LB и RB — соседняя ячейка хотбара; Back — журнал; Start — пауза.
##
## Геймпадов может быть несколько — кнопки складываются. Сценарий жмёт кнопки устройства 0
## (Input.parse_input_event) без подключённого геймпада — его тоже слушаем.
## От автозагрузок не зависит: только Input и дерево сцены.

## Мёртвая зона стиков: как у джойстика телефона (TouchControls.DEAD).
const DEAD: float = 0.28
## Стик вверх или вниз дальше этого — W или S (как TouchControls.STICK_JUMP).
const STICK_UP: float = 0.6
## Курок нажат глубже — кнопка мыши.
const TRIGGER: float = 0.5
## Прицел правым стиком, px мира от середины котика: чуть наклонил — соседняя клетка, до упора —
## край досягаемости (Player.REACH − 4: крестик не выходит за круг, где копают и ставят).
const AIM_NEAR: float = 16.0
const AIM_FAR: float = 5.6 * 16.0 - 4.0
## Стик отпущен — крестик на клетке перед котиком, на уровне его середины.
const AIM_FRONT: float = 16.0
## Помощь прицелу: пока зажат RT, тень в досягаемости не дальше этого угла от направления
## прицела берётся в прицел целиком — попасть стиком в летящую тень трудно, а мышью — легко.
const ASSIST_DEG: float = 35.0
const ASSIST_REACH: float = 5.6 * 16.0
## Бег (нажать левый стик) гаснет, если столько секунд игры котика никуда не вели (считаем
## кадрами физики: под нагрузкой и при ускорении времени — те же игровые секунды).
const RUN_IDLE_SEC: float = 0.4

## Кнопки, которые слушает игра: их подпись в справке и «заглушка до отпускания» (mute_held).
const BUTTONS: Array[int] = [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_BACK,
		JOY_BUTTON_START, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_LEFT_SHOULDER,
		JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT,
		JOY_BUTTON_DPAD_RIGHT]

## Клавиша в квадратных скобках подсказки → кнопка геймпада («[E] — открыть» → «[X] — открыть»).
## Клавиш без кнопки (ракета, перекличка, тетрадь) здесь нет: их подпись остаётся.
const LABELS: Dictionary = {
	"E": "X",
	"X": "R3",
	"Q": "B",
	"W": "↑",
	"S": "↓",
	"Пробел": "A",   # i18n: нет — ключ (подпись клавиши по-русски), не текст
	"I": "Y",
	"Tab": "Y",
	"J": "Back",
	"Esc": "Start",
}

## Последним трогали геймпад: прицел — правый стик, курсор мыши спрятан, подсказки — с кнопками
## геймпада. Мышь, клавиша или палец — снова false.
static var active: bool = false
## Последним трогали клавиатуру или геймпад, а не мышь и не палец: меню ставит фокус на первую
## кнопку экрана (MainMenu.show_screen), иначе стрелкам и крестовине нечего двигать.
static var nav: bool = false
## Растёт при каждой смене active: плашки клавиш над рамкой перерисовываются (HUD._update_mark).
static var rev: int = 0

static var _frame: int = -1
static var _keys: Dictionary = {}
static var _lmb: bool = false
static var _rmb: bool = false
static var _run: bool = false
static var _moved_frame: int = 0
static var _muted: Dictionary = {}
static var _setup_done: bool = false
static var _hid_cursor: bool = false


## Кнопки меню: A — нажать кнопку под фокусом (ui_accept), B — закрыть выпадающий список
## (ui_cancel). У Godot 4 в этих действиях кнопок геймпада нет — только крестовина и стик.
static func setup() -> void:
	if _setup_done:
		return
	_setup_done = true
	_add_button("ui_accept", JOY_BUTTON_A)
	_add_button("ui_cancel", JOY_BUTTON_B)


static func _add_button(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		return
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == button:
			return
	var jb: InputEventJoypadButton = InputEventJoypadButton.new()
	jb.button_index = button
	jb.device = -1   # любое устройство
	InputMap.action_add_event(action, jb)


## Какое устройство трогали последним (UI._input — до всех ранних возвратов).
static func note(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event as InputEventJoypadButton
		_frame = -1   # кнопка сменилась посреди кадра — состояние читается заново
		if jb.pressed:
			_use_pad(true)
			# Бег — по нажатию, а не опросом: короткое нажатие короче кадра опрос пропустил бы.
			if jb.button_index == JOY_BUTTON_LEFT_STICK:
				_run = not _run
				_moved_frame = Engine.get_physics_frames()
		else:
			_muted.erase(jb.button_index)   # отпустили — заглушка снята, даже если кадр не опрашивал
	elif event is InputEventJoypadMotion:
		_frame = -1
		if absf((event as InputEventJoypadMotion).axis_value) > DEAD:
			_use_pad(true)
	elif event is InputEventKey:
		if (event as InputEventKey).pressed:
			_use_pad(false)
			nav = true
	elif event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.is_pressed():
			_use_pad(false)
			nav = false
	elif event is InputEventMouseMotion:
		# Дрожь мыши на столе геймпад не выключает — только заметный сдвиг.
		if (event as InputEventMouseMotion).relative.length() > 3.0:
			_use_pad(false)


static func _use_pad(on: bool) -> void:
	if on:
		nav = true
	if active == on:
		return
	active = on
	rev += 1
	# Курсор мыши с геймпадом только мешает: стоит где-то сбоку, а целится крестик у котика.
	if DisplayServer.get_name() == "headless":
		return
	if on and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		_hid_cursor = true
	elif not on and _hid_cursor:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_hid_cursor = false


## Нажатая сейчас кнопка геймпада (событие нажатия), иначе −1.
static func button_of(event: InputEvent) -> int:
	if event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
		return (event as InputEventJoypadButton).button_index
	return -1


## Стрелка клавиатуры для кнопки крестовины (окна листают стрелками), иначе KEY_NONE.
static func arrow_of(button: int) -> int:
	match button:
		JOY_BUTTON_DPAD_LEFT:
			return KEY_LEFT
		JOY_BUTTON_DPAD_RIGHT:
			return KEY_RIGHT
		JOY_BUTTON_DPAD_UP:
			return KEY_UP
		JOY_BUTTON_DPAD_DOWN:
			return KEY_DOWN
	return KEY_NONE


## Подключён ли хоть один геймпад.
static func connected() -> bool:
	return not Input.get_connected_joypads().is_empty()


static func _devices() -> Array[int]:
	var list: Array[int] = Input.get_connected_joypads()
	if not list.has(0):
		list.append(0)
	return list


## Кнопка зажата на любом геймпаде (без заглушки).
static func held(button: int) -> bool:
	for d in _devices():
		if Input.is_joy_button_pressed(d, button):
			return true
	return false


## Кнопка зажата и не заглушена: заглушка (mute) держится до отпускания.
static func _btn(button: int) -> bool:
	var down: bool = held(button)
	if _muted.has(button):
		if down:
			return false
		_muted.erase(button)
	return down


static func _stick(axis_x: int, axis_y: int) -> Vector2:
	var best: Vector2 = Vector2.ZERO
	for d in _devices():
		var v: Vector2 = Vector2(Input.get_joy_axis(d, axis_x), Input.get_joy_axis(d, axis_y))
		if v.length_squared() > best.length_squared():
			best = v
	return best if best.length() > DEAD else Vector2.ZERO


static func _trigger(axis: int) -> float:
	var best: float = 0.0
	for d in _devices():
		best = maxf(best, Input.get_joy_axis(d, axis))
	return best


## Левый стик (за мёртвой зоной; внутри — ноль).
static func left_stick() -> Vector2:
	return _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)


## Правый стик (за мёртвой зоной; внутри — ноль).
static func right_stick() -> Vector2:
	return _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)


## Левый стик наклонён больше вверх-вниз, чем вбок: на лиане котик лезет прямо и с неё не сходит
## (как джойстик телефона, TouchControls: «steady»).
static func mostly_vertical() -> bool:
	var s: Vector2 = left_stick()
	return absf(s.y) > absf(s.x)


## Клавиша по смыслу code зажата на геймпаде.
static func pressed(code: int) -> bool:
	_poll()
	return bool(_keys.get(code, false))


## Кнопка мыши: левая — RT, правая — LT.
static func mouse(button: int) -> bool:
	_poll()
	if button == MOUSE_BUTTON_LEFT:
		return _lmb
	if button == MOUSE_BUTTON_RIGHT:
		return _rmb
	return false


## Состояние раз в кадр: клавиши читаются десятки раз за кадр.
static func _poll() -> void:
	var frame: int = Engine.get_process_frames() * 100003 + Engine.get_physics_frames()
	if frame == _frame:
		return
	_frame = frame
	var s: Vector2 = left_stick()
	var left: bool = s.x < -DEAD or _btn(JOY_BUTTON_DPAD_LEFT)
	var right: bool = s.x > DEAD or _btn(JOY_BUTTON_DPAD_RIGHT)
	var now: int = Engine.get_physics_frames()
	if left or right:
		_moved_frame = now
	if _run and now - _moved_frame > int(RUN_IDLE_SEC * float(Engine.physics_ticks_per_second)):
		_run = false   # остановился — бег кончился, как в Майнкрафте
	_keys = {
		KEY_A: left,
		KEY_D: right,
		KEY_W: s.y < -STICK_UP or _btn(JOY_BUTTON_DPAD_UP),
		KEY_S: s.y > STICK_UP or _btn(JOY_BUTTON_DPAD_DOWN),
		KEY_SPACE: _btn(JOY_BUTTON_A),
		KEY_SHIFT: _run,
		KEY_E: _btn(JOY_BUTTON_X),
		KEY_Q: _btn(JOY_BUTTON_B),
		KEY_X: _btn(JOY_BUTTON_RIGHT_STICK),
	}
	_lmb = _trigger(JOY_AXIS_TRIGGER_RIGHT) > TRIGGER
	_rmb = _trigger(JOY_AXIS_TRIGGER_LEFT) > TRIGGER


## Кнопка button не слышна игре до отпускания: ею закрыли окно (B) — импульс не сработает.
static func mute(button: int) -> void:
	if held(button):
		_muted[button] = true
		_frame = -1


## Все зажатые сейчас кнопки — не слышны игре до отпускания: пауза закрылась кнопкой A на
## «Продолжить» — котик не прыгает от того же нажатия.
static func mute_held() -> void:
	for b in BUTTONS:
		mute(b)


## Точка прицела в мире для котика в точке from, смотрящего в facing (±1). far — куда достаёт стик до упора:
## обычно это край досягаемости, а голоса над лапой в озере висят шире (StarEcho.pad_far).
static func aim(from: Vector2, facing: int, far: float = AIM_FAR) -> Vector2:
	var s: Vector2 = right_stick()
	var point: Vector2
	var dir: Vector2
	if s == Vector2.ZERO:
		dir = Vector2(float(facing if facing != 0 else 1), 0.0)
		point = from + dir * AIM_FRONT
	else:
		var tilt: float = clampf((s.length() - DEAD) / (1.0 - DEAD), 0.0, 1.0)
		dir = s.normalized()
		point = from + dir * lerpf(AIM_NEAR, far, tilt)
	if mouse(MOUSE_BUTTON_LEFT):
		var foe: Vector2 = _assist(from, dir)
		if foe.is_finite():
			return foe
	return point


## Тень в досягаемости ближе всего к направлению прицела (не дальше ASSIST_DEG); Vector2.INF — нет.
static func _assist(from: Vector2, dir: Vector2) -> Vector2:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return Vector2.INF
	var best: Vector2 = Vector2.INF
	var best_angle: float = deg_to_rad(ASSIST_DEG)
	for node in tree.get_nodes_in_group("phantom"):
		var n: Node2D = node as Node2D
		if n == null or n.is_queued_for_deletion():
			continue
		var d: Vector2 = n.global_position - from
		if d.length() > ASSIST_REACH or d.length() < 0.01:
			continue
		var angle: float = absf(dir.angle_to(d))
		if angle <= best_angle:
			best_angle = angle
			best = n.global_position
	return best


## Строка с клавишами — с кнопками геймпада: «[E] — открыть» → «[X] — открыть», «нажми E» →
## «нажми X» (KeyWords); кнопки мыши — курками: «ПКМ — поставить» → «LT — поставить». Клавиши, у
## которых кнопки нет, остаются. Зовут один раз — там, где строку показывают (плашка HUD,
## HUD.device_words): второй проход сделал бы из «[X]» бывшей E «[R3]».
static func relabel(text: String) -> String:
	text = KeyWords.swap(_mouse_words(text), LABELS, Tr.s("левый стик"))
	if not text.contains("["):
		return text
	var re: RegEx = RegEx.create_from_string("\\[([^\\[\\]]{1,12})\\]")
	var out: String = ""
	var at: int = 0
	for m in re.search_all(text):
		var inner: String = m.get_string(1)
		out += text.substr(at, m.get_start() - at)
		out += "[" + String(LABELS.get(_russian_key(inner), inner)) + "]"
		at = m.get_end()
	return out + text.substr(at)


## Правая кнопка мыши — LT, левая — RT. «ПКМ» и её перевод («right click») меняем; «ЛКМ» — только
## русское слово: её перевод («click») значит и клик по кнопке экрана, а курок кнопок не жмёт.
static func _mouse_words(text: String) -> String:
	text = _swap_word(text, "ПКМ", "LT")   # i18n: нет — ищем слово подсказки, а не пишем его
	var right: String = Tr.s("ПКМ")
	if right != "ПКМ":   # i18n: нет
		text = _swap_word(text, right, "LT")
	return _swap_word(text, "ЛКМ", "RT")   # i18n: нет


## Каждое вхождение word (без учёта регистра: «Right click» в начале строки) — на label.
static func _swap_word(text: String, word: String, label: String) -> String:
	if word == "":
		return text
	var at: int = text.findn(word)
	while at >= 0:
		text = text.substr(0, at) + label + text.substr(at + word.length())
		at = text.findn(word, at + label.length())
	return text


## Подпись клавиши на языке игрока — к русскому ключу LABELS: «Space» → «Пробел».
static func _russian_key(inner: String) -> String:
	if inner == Tr.s(KeyMap.SPACE_NAME):
		return KeyMap.SPACE_NAME
	return inner


## Подпись на плашке над рамкой: «E» → «X», «X» → «R3».
static func cap(key: String) -> String:
	return String(LABELS.get(key, key))


## Первая видимая и доступная кнопка в узле root — под фокус (меню с геймпада и клавиатуры).
## Поля ввода не берём: на телефоне фокус в поле поднимает клавиатуру. true — фокус поставлен.
static func focus_first(root: Node) -> bool:
	var b: BaseButton = _first_button(root)
	if b == null:
		return false
	b.grab_focus()
	return true


static func _first_button(node: Node) -> BaseButton:
	if node is CanvasItem and not (node as CanvasItem).visible:
		return null
	if node is BaseButton:
		var b: BaseButton = node as BaseButton
		if not b.disabled and b.focus_mode != Control.FOCUS_NONE:
			return b
	for c in node.get_children():
		var found: BaseButton = _first_button(c)
		if found != null:
			return found
	return null


## Сценарий: как будто геймпада не трогали.
static func reset() -> void:
	if _hid_cursor and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hid_cursor = false
	active = false
	nav = false
	rev += 1
	_frame = -1
	_keys = {}
	_lmb = false
	_rmb = false
	_run = false
	_muted = {}
