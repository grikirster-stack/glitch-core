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
## И наоборот: окно перед глазами, а у игры никого нет. В записи ребёнка 24.12.2026 сундук стоял
## открытым три минуты, две из них без единого нажатия, и ниндзя его убил: мешок, могилка и дорога
## назад — а он отходил от компьютера. Нажатий нет IDLE_SEC секунд и героя вот-вот ударят — удар не
## проходит, мир встаёт с той же строкой, и любое нажатие пускает его дальше (spare). Просто за
## тишину мир не останавливаем: кто-то ждёт урожая и смотрит на работников. Это и для телефона.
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
## Столько секунд без нажатий — и первый же удар по герою останавливает мир, а не бьёт.
const IDLE_SEC: float = 30.0
## Вернулся к игре — столько секунд героя не ранят: успеть понять, кто рядом.
const WAKE_SAFE_SEC: float = 2.0

## Мир стоит из-за окна (а не из-за паузы игрока).
var holding: bool = false
## Мир встал из-за удара по герою, у которого давно не нажимали кнопок (spare).
var dozing: bool = false
## Сценарий focus_hold проверяет настоящие уведомления окна — остальным игра не встаёт.
var in_tests: bool = false
## Игра притихла (REST_FPS); _fps_was — ограничение, которое вернём (0 — его не было).
var resting: bool = false
var _fps_was: int = 0
## Когда окно ушло, мс от запуска (−1 — окно перед глазами).
var _left_at: int = -1
## Последнее нажатие и когда мир встал из-за тишины, мс от запуска.
var _input_at: int = 0
var _doze_at: int = 0
var _root: Control = null
var _label: Label = null


func _ready() -> void:
	layer = PauseMenu.LAYER - 1
	name = "FocusHold"
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	set_process(false)
	_input_at = Time.get_ticks_msec()
	# До всех окон и кнопок: ввод, который забрала себе панель, — тоже ввод.
	get_tree().root.window_input.connect(_on_input)
	_build()
	# Окно ушло раньше, чем игра проснулась (Late): уведомления об этом уже не будет.
	if not DisplayServer.window_is_focused():
		left()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		left()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		returned()


## У игры никого: IDLE_SEC секунд ни нажатия, ни движения мыши. Мир идёт дальше, а то, что показывают
## один раз, подождёт (Knock: стук снизу прозвучал в пустой комнате). Проверкам жать кнопки некому —
## они не в счёт.
func alone() -> bool:
	return (in_tests or not Game.scenario_mode) and _quiet() >= IDLE_SEC


## Сколько секунд игру не трогали: ни нажатия, ни движения мыши, ни зажатой кнопки.
func _quiet() -> float:
	return 0.0 if Input.is_anything_pressed() else float(Time.get_ticks_msec() - _input_at) / 1000.0


## Можно ли остановить мир: одиночная игра из меню, идёт, и паузу ещё никто не поставил.
func can_hold() -> bool:
	return not OS.has_feature("mobile") and not GamePad.connected() and _can_stop()


## Перед окном никто не сидит: прогон с флагами (TestEnv: автотест, сценарий) или инструмент под
## --script — харнесс съёмки и замеров tools/llm_play.gd. Его окно нарочно без фокуса, а с --real-files
## он для TestEnv не прогон (сохранения под обычными именами), но игрока у него всё равно нет: мир,
## вставший до первых команд харнесса, записывался в ролик паузой со строкой «Мир ждёт тебя».
static func unattended() -> bool:
	return TestEnv.active() or TestEnv.tool_loop(Engine.get_main_loop())


## Одиночная игра из меню идёт, и её можно поставить на паузу.
func _can_stop() -> bool:
	if Net.is_online():
		return false
	if not in_tests and (unattended() or Game.scenario_mode or String(Net.session.get("mode", "")) != "single"):
		return false
	return Game.state == Game.State.PLAYING and not get_tree().paused and UI.pause.can_pause()


## Можно ли рисовать реже: на экране меню или вставший на паузу мир. Сеть — всегда на полной
## скорости: на паузе хозяина у друзей мир идёт.
func can_rest() -> bool:
	if OS.has_feature("mobile") or Net.is_online() or GamePad.connected():
		return false
	if not in_tests and unattended():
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
	_input_at = Time.get_ticks_msec()
	set_process(false)
	_rest(false)
	if not holding:
		return
	if dozing:
		_wake()
		return
	_release()
	_say(gone)


func _say(gone: float) -> void:
	if gone >= SAY_SEC:
		Game.notify("Пока тебя не было, мир стоял — ничего не пропущено.", Color(0.6, 1.0, 0.75))


## Героя сейчас ударят. true — удар не проходит: у игры давно никого, и мир встал ждать.
func spare(hero) -> bool:
	if dozing:
		return true
	var quiet: float = _quiet()
	if holding or hero != Game.local_player or quiet < IDLE_SEC or not _can_stop():
		return false
	dozing = true
	_doze_at = Time.get_ticks_msec()
	PlayDiary.act(hero, "doze", int(quiet))
	_hold(tr("Мир ждёт тебя — нажми что-нибудь"))
	set_process(true)
	return true


## Нажатие (не движение мыши: стол задели) пускает мир дальше и достаётся самой игре.
func _on_input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion and absf(event.axis_value) < 0.5:
		return   # стик на столе дрожит сам
	_input_at = Time.get_ticks_msec()
	if dozing and event.is_pressed():
		_wake()


func _wake() -> void:
	var hero = Game.local_player
	if hero != null and is_instance_valid(hero):
		hero.invuln = maxf(hero.invuln, WAKE_SAFE_SEC)
	_release()
	_say(float(Time.get_ticks_msec() - _doze_at) / 1000.0)


func _hold(words: String) -> void:
	holding = true
	get_tree().paused = true
	_label.text = words
	_root.size = UI.canvas()
	visible = true


func _process(_delta: float) -> void:
	var gone: bool = _left_at >= 0 and float(Time.get_ticks_msec() - _left_at) / 1000.0 >= GRACE_SEC
	if holding:
		if not get_tree().paused:
			_hide()   # паузу дерева уже сняли: сцена сменилась
	elif gone and can_hold():
		_hold(tr("Мир ждёт тебя — щёлкни по игре"))
	_rest(gone and can_rest())
	if _left_at < 0 and not holding:
		set_process(false)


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
	dozing = false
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
