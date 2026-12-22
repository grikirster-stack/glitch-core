class_name FocusHold
extends CanvasLayer
## Игра на компьютере ждёт, пока окно не перед глазами. Телефон это делал и раньше
## (UI.app_paused: пауза и сохранение), а на компьютере свёрнутая одиночная игра шла дальше: по
## записи ребёнка (21.12) предупреждение о налёте пришло, когда он был в другом окне, — тени
## ломают двор, который никто не видит.
##
## Окно ушло из-под рук — через GRACE_SEC мир встаёт, поверх него строка «Мир ждёт тебя» (на
## втором мониторе видно, почему всё замерло). Вернулись — мир идёт с того же места, кнопок
## нажимать не нужно, рюкзак остаётся открытым, если был открыт.
##
## Мир стоит только у одиночной игры, начатой из меню: в сети он идёт у всех, запуск с флагами
## (автотесты, кадры, замеры) и сценарии живут без окна перед глазами. С геймпадом играют и
## тогда, когда щёлкнули по соседнему окну: кнопки доходят, — там мир не останавливаем.
##
## Стоящую картинку незачем рисовать на полной скорости: игра, забытая в фоне на ночь (так было
## 21–22.12), всё это время занимала ядро процессора. Без окна меню и вставший на паузу мир идут на
## REST_FPS кадрах, вернулись — скорость прежняя с того же кадра. Мир на ходу, загрузка мира и сеть
## не замедляются.

## Столько секунд без окна мир ещё идёт: всплывшее уведомление игру не дёргает.
const GRACE_SEC: float = 2.0
## Отсутствие не короче стольких секунд — строка «мир стоял» по возвращении.
const SAY_SEC: float = 10.0
## Кадров в секунду, пока окна нет, а картинка стоит.
const REST_FPS: int = 10

## Мир стоит из-за окна (а не из-за паузы игрока).
var holding: bool = false
## Сценарий focus_hold проверяет настоящие уведомления окна — остальным игра не встаёт.
var in_tests: bool = false
## Игра притихла (REST_FPS); _fps_was — ограничение, которое вернём (0 — его не было).
var resting: bool = false
var _fps_was: int = 0
## Когда окно ушло, мс от запуска (−1 — окно перед глазами).
var _left_at: int = -1
var _root: Control = null
var _label: Label = null


func _ready() -> void:
	layer = PauseMenu.LAYER - 1
	name = "FocusHold"
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	set_process(false)
	_build()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		left()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		returned()


## Можно ли остановить мир: одиночная игра из меню, идёт, и паузу ещё никто не поставил.
func can_hold() -> bool:
	if OS.has_feature("mobile") or Net.is_online() or GamePad.connected():
		return false
	if not in_tests and (Game.scenario_mode or String(Net.session.get("mode", "")) != "single"):
		return false
	return Game.state == Game.State.PLAYING and not get_tree().paused and UI.pause.can_pause()


## Можно ли рисовать реже: на экране меню или вставший на паузу мир. Сеть — всегда на полной
## скорости: на паузе хозяина у друзей мир идёт.
func can_rest() -> bool:
	if OS.has_feature("mobile") or Net.is_online() or GamePad.connected():
		return false
	if not in_tests and TestEnv.active():
		return false
	return get_tree().paused or get_tree().current_scene is MainMenu


func left() -> void:
	if _left_at < 0:
		_left_at = Time.get_ticks_msec()
		set_process(true)


func returned() -> void:
	if _left_at < 0:
		return
	var gone: float = float(Time.get_ticks_msec() - _left_at) / 1000.0
	_left_at = -1
	set_process(false)
	_rest(false)
	if not holding:
		return
	_release()
	if gone >= SAY_SEC:
		Game.notify("Пока тебя не было, мир стоял — ничего не пропущено.", Color(0.6, 1.0, 0.75))


func _process(_delta: float) -> void:
	var gone: bool = float(Time.get_ticks_msec() - _left_at) / 1000.0 >= GRACE_SEC
	if holding:
		if not get_tree().paused:
			_hide()   # паузу дерева уже сняли: сцена сменилась
	elif gone and can_hold():
		holding = true
		get_tree().paused = true
		_label.text = tr("Мир ждёт тебя — щёлкни по игре")
		_root.size = UI.canvas()
		visible = true
	_rest(gone and can_rest())


## Притихнуть или вернуть прежнюю скорость. Более строгое ограничение не ослабляем.
func _rest(on: bool) -> void:
	if on == resting:
		return
	resting = on
	if on:
		_fps_was = Engine.max_fps
		Engine.max_fps = REST_FPS if _fps_was <= 0 else mini(_fps_was, REST_FPS)
	else:
		Engine.max_fps = _fps_was


## Мир идёт дальше. Открыта пауза — дерево снимет с паузы она, когда её закроют.
func _release() -> void:
	_hide()
	if UI.pause.visible:
		UI.pause.paused_tree = true
	elif UI.pause.can_pause():
		get_tree().paused = false


func _hide() -> void:
	holding = false
	visible = false


func _build() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE   # щелчок, которым вернулись, — игре
	add_child(_root)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.06, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)
	_label = MainMenu.make_label("", UI.FONT["title"], PauseMenu.ACCENT)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_label)
