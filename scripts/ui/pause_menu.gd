class_name PauseMenu
extends CanvasLayer
## Пауза в забеге (#119): ESC (на телефоне — кнопка «меню» TouchControls или «Назад»
## Android, #149) открывает панель
## «Продолжить», «Сохранить» и «Сохранить как…» (название — своё сохранение, Save.save_as),
## «Сохранить и выйти в меню», «Выход из игры». ESC сначала
## закрывает инвентарь или журнал (UI._input) и только потом открывает паузу; в паузе
## ESC — «Продолжить» (из предупреждения — назад к пунктам).
##
## Одиночная игра: дерево на паузе (мир, Game, Threat не тикают — ночь не наступает),
## панель работает в паузе (PROCESS_MODE_ALWAYS). Сетевая (ADR-002): мир не
## останавливается — у товарищей он идёт дальше; панель поверх, ввод у мира забран
## (UI.blocking — у клиента это бит окна в пакете ввода, прокси хоста стоит, как при
## открытом инвентаре). Сетевая схема не меняется.
##
## «Сохранить» — UI.quick_save (то же, что F5: слот Save.slot, те же правила).
## Автосохранение при выходе в меню пишется туда же, куда F5, — «Продолжить» в меню
## берёт его. Нельзя сохраниться (хардкор; Save.save_blocker: клиент, герой погиб, забег
## окончен) — «Сохранить» серая с причиной, а выход — «Выйти в меню» через предупреждение
## «забег не сохранён». Клиент выходит без предупреждения: его героя хранит хост
## (парковка по uid, MP-I) — «Отключиться и выйти в меню».
## Сам выход — main.gd exit_to_menu(): клиент отключается, хост заканчивает сессию.
##
## Слой — над HUD (UI, 10), сенсорными кнопками (15) и экраном финала (20).
##
## Язык (ADR-013): пауза живёт всю игру, а язык меняют в меню. Постоянные надписи кнопок —
## русские ключи, их переводит движок и сам меняет при смене языка. Надписи с подстановками
## собираются заново при каждом открытии страницы (refresh, show_*).
# i18n: надписи _button

const LAYER: int = 25
## Ширина колонки кнопок и высота кнопки, px при 1280×720 (палец попадает, как в меню).
const COL_W: float = 420.0
## Высота колонки паузы с запасом (заголовок, подсказка, четыре кнопки, статус), px: по ней
## UI подбирает коэффициент, чтобы пауза влезала в экран (#159).
const DESIGN_H: float = 460.0
## Поля подложки слева и справа от колонки, px. Вместе с COL_W дают те самые COL_W + 40,
## по которым UI подбирает коэффициент паузы.
const PLATE_PAD: float = 20.0
## Навыки в две колонки: ширина одной и зазор, px. В одну колонку строки не влезали
## в окно прокрутки — пятая обрезалась посередине. В две — все восемь видны без прокрутки:
## строка навыка — не длиннее двух строк текста (Skills.step_text).
const SKILL_COL_W: float = 400.0
const SKILL_GAP: float = 20.0
const SKILL_BUY_W: float = 124.0
## Высота окна навыков в две колонки, px: четыре строки по 70 и три зазора по 6. Вся
## страница — не выше DESIGN_H.
const SKILL_ROWS_H2: float = 300.0
## Одна колонка: окно навыков не ниже этого, а выше — сколько даёт экран. Остальное на
## странице (заголовок, рыбки, строка итога, «Назад», поля подложки) — SKILL_CHROME_H.
const SKILL_ROWS_MIN: float = 300.0
const SKILL_CHROME_H: float = 200.0
## «Управление»: ширина подписи клавиши и пояснения в одной колонке и зазор между колонками,
## px. Пояснение шире прежних 250: почти все строки стали в одну строчку, и в две колонки
## двадцать три строки компьютера видны без прокрутки (в 250 px была видна треть — справку
## листали, не зная, что внизу есть ещё).
const CTRL_KEY_W: float = 180.0
const CTRL_TEXT_W: float = 336.0
const CTRL_GAP: float = 24.0
## Зазор между строками таблицы, px.
const CTRL_ROW_SEP: float = 4.0
## Окно строк не ниже этого, а выше — сколько занимает таблица и сколько даёт экран. Остальное
## на странице (заголовок, зачин, ряд кнопок, поля подложки) — CTRL_CHROME_H.
const CTRL_ROWS_MIN: float = 200.0
const CTRL_CHROME_H: float = 190.0
## Ширина кнопок под таблицей («Колесо мыши» и «Назад» стоят в один ряд), px; три в ряд
## («Колесо мыши», «Клавиши», «Назад») — уже.
const CTRL_BTN_W: float = 250.0
const CTRL_BTN_W3: float = 172.0
const BUTTON_H: float = MainMenu.BUTTON_H
const ACCENT: Color = MainMenu.ACCENT
const DIM: Color = Color(0.72, 0.78, 0.88)
const WARN: Color = Color(1.0, 0.72, 0.45)
const OK_COLOR: Color = Color(0.6, 1.0, 0.75)

## Надписи кнопки выхода: русские ключи — переводит их сама кнопка.
const T_SAVE_EXIT: String = "Сохранить и выйти в меню"   # i18n: таблица
const T_EXIT: String = "Выйти в меню"   # i18n: таблица
const T_LEAVE: String = "Отключиться и выйти в меню"   # i18n: таблица
## Предупреждение о выходе без сохранения — целыми фразами: без причины и с причиной в
## скобках. NOT_SAVED — их общее начало, по нему русскую фразу узнают проверки.
const NOT_SAVED: String = "Забег не сохранён"   # i18n: нет
const NOT_SAVED_ASK: String = "Забег не сохранён. Выйти в меню?"   # i18n: таблица
const NOT_SAVED_WHY_ASK: String = "Забег не сохранён (%s). Выйти в меню?"   # i18n: таблица

## Как ведёт себя кнопка выхода в меню (refresh): сохранить и выйти, выйти через
## предупреждение, отключиться (клиент).
enum Exit { SAVE, CONFIRM, LEAVE }

var root: Control
var title_label: Label
var hint_label: Label
var status_label: Label
var continue_button: Button
var save_button: Button
## «Сохранить как…»: рядом с «Сохранить», ведёт на страницу с полем названия (одиночная игра).
var save_as_button: Button
var name_box: VBoxContainer
var name_edit: LineEdit
var name_hint: Label
var name_save_button: Button
## Глава кампании (одиночная): «Начать главу заново» вместо серой «Сохранить».
var restart_button: Button
var exit_button: Button
var quit_button: Button
## «Навыки котика» (Skills): кнопка в пунктах и своя страница — рыбки и восемь навыков.
var skills_button: Button
var skills_box: VBoxContainer
var skills_fish: Label
var skills_status: Label
## Строки навыков: {id, name: Label, line: Label, buy: Button} по Skills.LIST.
var skill_rows: Array = []
## Окно прокрутки и сетка строк навыков: колонок две, если экран по ширине позволяет.
var skills_scroll: ScrollContainer
var skills_grid: GridContainer
## Страницу открыли клавишей K (не из паузы): «Назад» закрывает, а не ведёт к пунктам.
var _skills_direct: bool = false
## Страницу навыков открыли из рюкзака: «Назад» вернёт в него.
var _skills_bag: bool = false
## «Управление» (ControlsHelp): кнопка в пунктах и своя страница — что нажимать на этом
## устройстве. Строки: [что нажать: Label, что будет: Label].
var controls_button: Button
var controls_box: VBoxContainer
var controls_lead: Label
var controls_wheel: Button
## Телефон: «Ступеньки: сам / кнопкой» (Player.auto_step).
var controls_step: Button
var controls_back: Button
## «Клавиши» (KeyMap, ADR-031): кнопка на странице «Управление».
var controls_keys: Button
var controls_scroll: ScrollContainer
var controls_grid: GridContainer
var control_rows: Array = []
## Ширина пояснения в строке таблицы сейчас, px: в одну колонку на узком экране (телефон
## стоя) оно уже CTRL_TEXT_W — иначе страница шире экрана (_fill_controls).
var _ctrl_text_w: float = CTRL_TEXT_W
## Предупреждение «забег не сохранён»: подпись и кнопки.
## Карточка «С возвращением!» (Away, docs/come-back.md): что выросло, пока игрока не было.
var away_box: VBoxContainer
var away_scroll: ScrollContainer
var away_rows: VBoxContainer
var away_button: Button
## Вопрос о зове на телефон (PhoneCalls.offer, ADR-018 § 2.2): один раз, две одинаковые кнопки —
## обе ведут в игру.
var calls_box: VBoxContainer
var calls_label: Label
var calls_yes: Button
var calls_no: Button
## Подарок рассвета (Perks, ADR-021): кнопка в пунктах и своя страница — три карточки на
## выбор, пока подарок ждёт, а потом список взятых подарков.
var gift_button: Button
var gift_box: VBoxContainer
var gift_cards_box: VBoxContainer
## Карточки: {button: Button, icon: TextureRect, name: Label, line: Label}.
var gift_cards: Array = []
var gift_list: VBoxContainer
var gift_note: Label
var gift_back: Button
## Номера подарков (Perks.LIST) на карточках, которые сейчас показаны.
var _gift_offer: PackedInt32Array = PackedInt32Array()
## Страницу открыли клавишей P или она открылась сама (не из паузы): «Назад» закрывает паузу.
var _gift_direct: bool = false
## Кадр физики, когда страница открылась сама, на рассвете (−1 — открыл игрок).
var _gift_opened: int = -1
var confirm_box: VBoxContainer
var confirm_label: Label
var confirm_exit_button: Button
var confirm_back_button: Button
var _items: VBoxContainer

var exit_mode: int = Exit.SAVE
## Дерево поставили на паузу мы (одиночная игра) — мы и снимем.
var paused_tree: bool = false

## Открыта / закрыта (тесты, TouchControls).
signal opened
signal closed


func _ready() -> void:
	layer = LAYER
	name = "PauseMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false
	set_process(false)


## Размер интерфейса (#159): у паузы свой слой, масштаб родительского UI на него не
## распространяется. f — коэффициент с подгонкой под экран (UI.panel_scale).
func apply_scale(f: float) -> void:
	scale = Vector2.ONE * f
	root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.position = Vector2.ZERO
	# Холст игры — или подставленный проверкой (UI.force_canvas): страницы считают раскладку
	# по размеру корня, и на эмулированном экране он должен быть таким же, как на настоящем.
	root.size = UI.canvas() / f
	if skills_box != null and skills_box.visible:
		_fit_skills()   # окно повернули или растянули, пока открыты навыки
	if controls_box != null and controls_box.visible:
		_refresh_controls()
	if away_box != null and away_box.visible:
		_fit_away()


func is_open() -> bool:
	return visible


## Можно ли сейчас поставить паузу: текущая сцена — забег (main.gd) с героем.
func can_pause() -> bool:
	var sc: Node = get_tree().current_scene
	if sc == null or not sc.has_method("exit_to_menu"):
		return false
	var p = sc.get("player")
	return p != null and is_instance_valid(p)


func open() -> void:
	if visible or not can_pause():
		return
	Save.close_windows()   # инвентарь и журнал — прочь (предмет «в руке» — в инвентарь)
	if UI.chat != null:
		UI.chat.close()
	if not Net.is_online():   # одиночная: мир стоит; в сети он идёт у всех
		paused_tree = not get_tree().paused
		get_tree().paused = true
	status_label.text = ""
	refresh()
	_show_items()
	visible = true
	set_process(true)
	continue_button.grab_focus()
	if UI.hud != null:
		UI.hud.queue_redraw()   # подсказка управления прячется под паузой: дерево стоит, HUD сам не перерисуется
	opened.emit()


## Закрыть панель. unpause = false — сцена уже уходит (меню само решает о паузе дерева).
func close(unpause: bool = true) -> void:
	if not visible:
		return
	visible = false
	set_process(false)
	# Закрыли кнопкой геймпада (A на «Продолжить», Start, B): котик это нажатие не слышит —
	# не прыгает и не бьёт импульсом, пока кнопку не отпустят.
	GamePad.mute_held()
	if UI.hud != null:
		UI.hud.queue_redraw()
	if paused_tree and unpause:
		get_tree().paused = false
	paused_tree = false
	closed.emit()


## Пункты по режиму: можно ли сохраниться, хардкор, сеть.
func refresh() -> void:
	var why: String = save_blocked()
	save_button.disabled = why != ""
	save_button.tooltip_text = why
	# Глава короткая и без сохранений: серой кнопки «Сохранить» ребёнку не показываем —
	# на её месте «Начать главу заново».
	var chapter: bool = in_chapter()
	save_button.visible = not chapter
	# Названное сохранение — своё у одиночной игры: в сети мир хранит хост в слоте игры.
	save_as_button.visible = not chapter and not Net.is_online()
	save_as_button.disabled = why != ""
	save_as_button.tooltip_text = why
	# Котики товарищей и их рисунки — в сетевой игре, где рисунки раздают; на выделенном сервере —
	# и без рисунков: там с товарищем делят хозяйство (Ф2, NetLapse.friends_on).
	cats_button.visible = Net.is_online() and (Net.patterns_on() or NetLapse.friends_on())
	restart_button.visible = chapter
	if Net.is_client():
		exit_mode = Exit.LEAVE
		exit_button.text = T_LEAVE
	elif why != "":
		exit_mode = Exit.CONFIRM
		exit_button.text = T_EXIT
	else:
		exit_mode = Exit.SAVE
		exit_button.text = T_SAVE_EXIT
	var lines: PackedStringArray = PackedStringArray()
	if Net.is_online():
		lines.append(tr("Сетевая игра: мир не остановлен — товарищи играют дальше."))
		if Net.is_host():
			lines.append(tr("Выход в меню закончит игру для всех."))
	if chapter:
		lines.append(tr("Глава короткая — сохранять её не нужно."))
	elif why != "":
		lines.append(tr("Сохранить нельзя: %s.") % why)
	# Пока игрока нет, мир растёт (Away): что именно подрастёт — чтобы было к чему вернуться.
	# Только в одиночной игре: в сети под заголовком уже две строки, колонка паузы не растёт.
	if not Net.is_online() and not chapter:
		var away: String = Away.preview()
		if away != "":
			lines.append(away)
	# Запись живого прогона (#318): взрослый видит, куда она пишется.
	var log_node: Node = get_tree().get_first_node_in_group("playtest_log")
	if log_node != null:
		lines.append(tr("Идёт запись прогона: %s") % ProjectSettings.globalize_path(String(log_node.get("path"))))
	hint_label.text = "\n".join(lines)
	title_label.text = tr("ПАУЗА") if not Net.is_online() else tr("МЕНЮ")
	if skills_button != null:
		skills_button.text = Skills.menu_button_text(Profile.read_fish(Skills.profile_path))
		skills_button.visible = not Game.creative
	if play_map_button != null:
		play_map_button.visible = Game.creative
		play_map_button.disabled = why != ""
	if editor_button != null:
		# Игра на карте из мастерской (Creative.play_map): из неё есть дорога назад, в редактор.
		editor_button.visible = Creative.can_return()
		if Creative.is_trial():
			lines.append(tr("Проба карты: игра ещё не записана. В редакторе она не останется — нужна, так сохрани."))
			hint_label.text = "\n".join(lines)
	_refresh_gift_button()


## «Играть на этой карте»: мастерская остаётся в своём слоте, а игра продолжается в её
## копии — обычной игрой в названном сохранении «Моя карта» (Creative.play_map).
var play_map_button: Button = null


func play_map() -> bool:
	# Из редактора карты играть начинает он сам: котик встаёт в лагере, а не там, где висел.
	var ed: MapEditor = MapEditor.instance
	if ed != null and is_instance_valid(ed) and ed.active:
		close(true)
		return ed.play() != ""
	var p: Player = get_tree().get_first_node_in_group("player") as Player
	var title: String = Creative.play_map(p, get_tree().current_scene)
	if title == "":
		status_label.text = tr("Не вышло: %s.") % tr(Save.last_error)
		status_label.add_theme_color_override("font_color", WARN)
		return false
	close(true)
	if UI.hud != null:
		UI.hud.clear_notes()
	for line in Creative.play_intro(UI.touch_on):
		Game.notify(line, Color(0.75, 1.0, 0.85))
	return true


## «В редактор»: игра на карте началась из мастерской (Creative.play_map) — вернуться в её
## редактор. Записанная игра сохраняется и остаётся в «Загрузить»; проба, которую ни разу не
## записали, уходит без следа.
var editor_button: Button = null


func back_to_editor() -> bool:
	var trial: bool = Creative.is_trial()
	var game_title: String = Save.title
	if not Creative.back_to_editor():
		status_label.text = tr("Не вышло: %s.") % tr(Save.last_error)
		status_label.add_theme_color_override("font_color", WARN)
		return false
	close(true)
	if UI.hud != null:
		UI.hud.clear_notes()
	Game.notify("Снова редактор: мастерская как была перед «Играть».", Color(0.75, 1.0, 0.85))
	if trial:
		Game.notify("Пробу карты не записывали — её не осталось.", Color(0.85, 0.92, 1.0))
	else:
		Game.notify(tr("Игра осталась в «Загрузить»: «%s».") % game_title, Color(0.85, 0.92, 1.0))
	UI.run_loaded.emit()
	return true


## Идёт глава кампании в одиночной игре.
func in_chapter() -> bool:
	return Game.in_mission() and not Net.is_online()


## «Начать главу заново»: та же глава с готовой базы (как R на итоге главы).
func restart_chapter() -> void:
	var sc: Node = get_tree().current_scene
	close(true)
	if sc != null and sc.has_method("_restart"):
		sc.call("_restart")


## Почему нельзя сохраниться ("" — можно): хардкор и Save.save_blocker. Причина — на языке
## игрока: её показывают подсказка паузы, статус и предупреждение о выходе.
func save_blocked() -> String:
	if UI.hardcore():
		return tr("хардкор — сохранений нет")
	var why: String = Save.save_blocker()
	return tr(why) if why != "" else ""


# ------------------------------------------------------------------ ДЕЙСТВИЯ

## «Сохранить»: как F5. Панель остаётся открытой.
func save_run() -> bool:
	if save_blocked() != "":
		return false
	var ok: bool = UI.quick_save()
	if ok:
		status_label.text = tr("Карта сохранена.") if Game.creative else tr("Забег сохранён.")
		status_label.add_theme_color_override("font_color", OK_COLOR)
	else:
		status_label.text = tr("Не сохранено: %s") % (tr(Save.last_error) if Save.last_error != "" else save_blocked())
		status_label.add_theme_color_override("font_color", WARN)
	return ok


## «Сохранить как…»: страница с полем названия. Поле помнит название этой игры.
func show_save_as() -> void:
	if save_blocked() != "" or Net.is_online():
		return
	_items.visible = false
	confirm_box.visible = false
	skills_box.visible = false
	gift_box.visible = false
	cats_box.visible = false
	keys_box.visible = false
	hint_label.visible = false
	name_box.visible = true
	status_label.text = ""
	title_label.text = "СОХРАНИТЬ КАК"
	name_edit.placeholder_text = tr("Название: до %d букв") % Save.TITLE_MAX
	name_edit.text = Save.title
	_on_name_changed(name_edit.text)
	name_edit.grab_focus()
	name_edit.caret_column = name_edit.text.length()


func _on_name_changed(text: String) -> void:
	var why: String = Save.title_error(text)
	name_save_button.disabled = why != ""
	var slot: String = Save.title_slot(text)
	if why != "":
		name_hint.text = "Назови мир — например, «Мой замок»."
	elif Save.exists(slot) and slot != Save.slot:
		name_hint.text = "Такое сохранение уже есть — оно заменится этим миром."
	else:
		name_hint.text = "Мир появится в меню «Загрузить» под этим названием."


## Записать игру под названием из поля. Дальше «Сохранить» пишет туда же.
func save_named() -> bool:
	if Save.title_error(name_edit.text) != "":
		return false
	var ok: bool = UI.save_as(name_edit.text)
	_show_items()
	if ok:
		status_label.text = tr("Сохранено: «%s».") % Save.title
		status_label.add_theme_color_override("font_color", OK_COLOR)
	else:
		status_label.text = tr("Не сохранено: %s") % (tr(Save.last_error) if Save.last_error != "" else save_blocked())
		status_label.add_theme_color_override("font_color", WARN)
	return ok


## Кнопка выхода в меню: сохранить и выйти, предупредить или отключиться.
func exit_pressed() -> void:
	refresh()
	match exit_mode:
		Exit.SAVE:
			if save_run():
				PhoneCalls.leaving()   # мир ещё здесь: какие дела кончатся без игрока (ADR-018 § 2.6)
				exit_to_menu()
		Exit.CONFIRM:
			_show_confirm()
		Exit.LEAVE:
			exit_to_menu()


## Выйти в меню без сохранения (после предупреждения или у клиента).
func exit_to_menu() -> void:
	var sc: Node = get_tree().current_scene
	close(false)
	if sc != null and sc.has_method("exit_to_menu"):
		sc.exit_to_menu()


func quit_game() -> void:
	var scene: Node = get_tree().current_scene
	if Net.is_host() and scene != null and scene.get("net_coop") is NetCoop:
		scene.net_coop.save_fair()
	get_tree().quit()


# ------------------------------------------------------------------ ВВОД

func _input(event: InputEvent) -> void:
	if not visible:
		return
	# Геймпад (docs/adr/0032-gamepad.md): B — «назад», как Esc; Start — играть дальше. A и
	# крестовина — кнопки под фокусом (ui_accept, ui_up…). Ждём клавишу — B и Start передумывают.
	var pad: int = GamePad.button_of(event)
	if pad == JOY_BUTTON_B or pad == JOY_BUTTON_START:
		if keys_box.visible and _rebind >= 0:
			take_key(KEY_ESCAPE)
		elif pad == JOY_BUTTON_START:
			close()
		else:
			back()
		GamePad.mute(pad)
		get_viewport().set_input_as_handled()
		return
	if keys_box.visible and _rebind >= 0 and event is InputEventKey and event.pressed and not event.echo:
		# Ждём новую клавишу действия: она — для переназначения, Esc — передумать.
		take_key((event as InputEventKey).keycode)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		back()
		get_viewport().set_input_as_handled()


## ESC и «Назад» Android (UI.go_back, #149): из предупреждения — к пунктам, иначе «Продолжить».
func back() -> void:
	if away_box.visible:
		close()   # карточка возвращения: любое «назад» — играть дальше
	elif keys_box.visible:
		show_controls()
		if controls_keys.visible:
			controls_keys.grab_focus()   # вернулись со страницы «Клавиши» — фокус на её кнопке
	elif confirm_box.visible or name_box.visible or controls_box.visible or cats_box.visible:
		_show_items()
	elif skills_box.visible and not _skills_direct:
		_show_items()
	elif gift_box.visible and not _gift_direct:
		_show_items()
	else:
		var to_bag: bool = skills_box.visible and _skills_bag
		close()
		if to_bag and not UI.panel.visible:
			UI.toggle_inventory()


func _process(_delta: float) -> void:
	# Сцена ушла без нас (хост закрыл игру, финал → R): панель — прочь, паузу дерева
	# решает новая сцена.
	if visible and not can_pause():
		close(false)
	# Страница подарка открылась сама: пауза от случайного нажатия вышла — карточки оживают.
	if visible and gift_box.visible and _gift_opened >= 0 and not gift_guarded():
		_gift_opened = -1
		for card in gift_cards:
			(card["button"] as Button).disabled = false


# ------------------------------------------------------------------ ВЁРСТКА

func _build() -> void:
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP   # клики мимо кнопок — не в мир
	root.theme = MainMenu.make_theme()
	add_child(root)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.06, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	# Подложка под колонкой: без неё сквозь затемнение читались карточка цели и подсказка
	# HUD, и строки навыков ложились текстом на текст (аудит интерфейса, § 9).
	var plate: PanelContainer = PanelContainer.new()
	var plate_box: StyleBoxFlat = StyleBoxFlat.new()
	plate_box.bg_color = Color(0.03, 0.04, 0.08, 0.94)
	plate_box.border_color = Color(ACCENT, 0.35)
	plate_box.set_border_width_all(1)
	plate_box.set_corner_radius_all(6)
	plate_box.content_margin_left = PLATE_PAD
	plate_box.content_margin_right = PLATE_PAD
	plate_box.content_margin_top = 8.0
	plate_box.content_margin_bottom = 8.0
	plate.add_theme_stylebox_override("panel", plate_box)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(plate)
	var page: VBoxContainer = VBoxContainer.new()
	page.custom_minimum_size = Vector2(COL_W, 0)
	page.add_theme_constant_override("separation", 10)
	plate.add_child(page)

	title_label = MainMenu.make_label(tr("ПАУЗА"), UI.FONT["title"], ACCENT)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(title_label)
	hint_label = MainMenu.make_label("", UI.FONT["small"], DIM)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_label.custom_minimum_size = Vector2(COL_W, 0)
	page.add_child(hint_label)

	_items = VBoxContainer.new()
	_items.add_theme_constant_override("separation", 8)
	page.add_child(_items)
	# «Продолжить» и, в игре на карте из мастерской, «Вернуться в редактор» — одной строкой:
	# колонка паузы не растёт (DESIGN_H).
	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	_items.add_child(top_row)
	continue_button = _button("Продолжить")
	continue_button.pressed.connect(close.bind(true))
	top_row.add_child(continue_button)
	editor_button = _button("В редактор")
	editor_button.tooltip_text = "Вернуться в редактор карты: мастерская такая, какой была перед «Играть»"
	editor_button.pressed.connect(func() -> void: back_to_editor())
	editor_button.visible = false
	top_row.add_child(editor_button)
	# Подарок рассвета (Perks) — тут же: кнопка есть, только пока подарок ждёт или уже взят.
	gift_button = _button(GIFT_BUTTON)
	gift_button.pressed.connect(func() -> void: show_gift(false))
	gift_button.visible = false
	top_row.add_child(gift_button)
	for b in [continue_button, editor_button, gift_button]:
		(b as Button).custom_minimum_size = Vector2(0, BUTTON_H)
		(b as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# «Сохранить» и «Сохранить как…» — одной строкой: колонка паузы не растёт.
	var save_row: HBoxContainer = HBoxContainer.new()
	save_row.add_theme_constant_override("separation", 8)
	_items.add_child(save_row)
	save_button = _button("Сохранить")
	save_button.pressed.connect(func() -> void: save_run())
	save_row.add_child(save_button)
	save_as_button = _button("Сохранить как…")
	save_as_button.pressed.connect(show_save_as)
	save_row.add_child(save_as_button)
	# «Котики в игре» (ADR-010, § 7е) — в сетевой игре, где «Сохранить как…» нет: колонка не растёт.
	cats_button = _button(CATS_BUTTON)
	cats_button.pressed.connect(func() -> void: show_cats())
	cats_button.visible = false
	save_row.add_child(cats_button)
	for b in [save_button, save_as_button, cats_button]:
		# Ширину делят поровну: кнопка паузы сама по себе шириной в колонку.
		(b as Button).custom_minimum_size = Vector2(0, BUTTON_H)
		(b as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# «Навыки котика» и «Управление» — одной строкой, как «Сохранить» и «Сохранить как…»:
	# колонка паузы не растёт (DESIGN_H).
	var info_row: HBoxContainer = HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 8)
	_items.add_child(info_row)
	skills_button = _button(Skills.menu_label())
	skills_button.pressed.connect(show_skills.bind(false))
	info_row.add_child(skills_button)
	# Мастерская (ADR-011, этап М4): навыки там не учат — на их месте выход в обычную игру
	# на этой же карте. Колонка паузы не растёт.
	play_map_button = _button("Играть на этой карте")
	play_map_button.tooltip_text = "Мастерская останется как была, а на её копии начнётся обычная игра"
	play_map_button.pressed.connect(play_map)
	play_map_button.visible = false
	info_row.add_child(play_map_button)
	controls_button = _button("Управление")
	controls_button.pressed.connect(show_controls)
	info_row.add_child(controls_button)
	for b in [skills_button, play_map_button, controls_button]:
		(b as Button).custom_minimum_size = Vector2(0, BUTTON_H)
		(b as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	restart_button = _button("Начать главу заново")
	restart_button.pressed.connect(restart_chapter)
	restart_button.visible = false
	_items.add_child(restart_button)
	exit_button = _button(T_SAVE_EXIT)
	exit_button.pressed.connect(exit_pressed)
	_items.add_child(exit_button)
	quit_button = _button("Выход из игры")
	quit_button.pressed.connect(quit_game)
	_items.add_child(quit_button)

	confirm_box = VBoxContainer.new()
	confirm_box.add_theme_constant_override("separation", 8)
	page.add_child(confirm_box)
	confirm_label = MainMenu.make_label("", UI.FONT["body"], WARN)
	confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	confirm_label.custom_minimum_size = Vector2(COL_W, 0)
	confirm_box.add_child(confirm_label)
	confirm_exit_button = _button("Выйти без сохранения")
	confirm_exit_button.pressed.connect(exit_to_menu)
	confirm_box.add_child(confirm_exit_button)
	confirm_back_button = _button("Назад")
	confirm_back_button.pressed.connect(_show_items)
	confirm_box.add_child(confirm_back_button)

	_build_skills(page)
	_build_controls(page)
	_build_away(page)
	_build_gift(page)
	_build_cats(page)
	_build_keys(page)

	# Страница «Сохранить как»: название, подсказка, «Сохранить» и «Назад».
	name_box = VBoxContainer.new()
	name_box.add_theme_constant_override("separation", 8)
	name_box.visible = false
	page.add_child(name_box)
	name_edit = LineEdit.new()
	name_edit.max_length = Save.TITLE_MAX   # текст-заглушку ставит show_save_as: на языке игрока
	name_edit.custom_minimum_size = Vector2(COL_W, BUTTON_H)
	name_edit.text_changed.connect(_on_name_changed)
	name_edit.text_submitted.connect(func(_text: String) -> void: save_named())
	name_box.add_child(name_edit)
	name_hint = MainMenu.make_label("", UI.FONT["small"], DIM)
	name_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_hint.custom_minimum_size = Vector2(COL_W, 44)
	name_box.add_child(name_hint)
	name_save_button = _button("Сохранить")
	name_save_button.pressed.connect(func() -> void: save_named())
	name_box.add_child(name_save_button)
	var name_back: Button = _button("Назад")
	name_back.pressed.connect(_show_items)
	name_box.add_child(name_back)

	status_label = MainMenu.make_label("", UI.FONT["small"], OK_COLOR)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size = Vector2(COL_W, 22)
	page.add_child(status_label)


func _show_items() -> void:
	_items.visible = true
	away_box.visible = false
	cats_box.visible = false
	keys_box.visible = false
	gift_box.visible = false
	confirm_box.visible = false
	skills_box.visible = false
	controls_box.visible = false
	name_box.visible = false
	hint_label.visible = true
	status_label.visible = true
	refresh()
	if visible:
		continue_button.grab_focus()


# ------------------------------------------------------------------ НАВЫКИ КОТИКА

## Страница навыков: рыбки, шесть строк «навык — что даёт — купить», «Назад».
func _build_skills(page: VBoxContainer) -> void:
	skills_box = VBoxContainer.new()
	skills_box.add_theme_constant_override("separation", 6)
	skills_box.visible = false
	page.add_child(skills_box)
	skills_fish = MainMenu.make_label("", UI.FONT["body"], Color(1.0, 0.82, 0.5))
	skills_fish.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	skills_box.add_child(skills_fish)
	skills_scroll = ScrollContainer.new()
	skills_scroll.custom_minimum_size = Vector2(COL_W, 300)
	skills_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	skills_box.add_child(skills_scroll)
	skills_grid = GridContainer.new()
	skills_grid.columns = 1
	skills_grid.add_theme_constant_override("v_separation", 6)
	skills_grid.add_theme_constant_override("h_separation", int(SKILL_GAP))
	skills_scroll.add_child(skills_grid)
	skill_rows.clear()
	for s in Skills.LIST:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.custom_minimum_size = Vector2(SKILL_COL_W - 12.0, 0)
		skills_grid.add_child(row)
		var text: VBoxContainer = VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_theme_constant_override("separation", 0)
		row.add_child(text)
		var name_l: Label = MainMenu.make_label("", UI.FONT["body"], ACCENT)
		text.add_child(name_l)
		var line_l: Label = MainMenu.make_label("", UI.FONT["small"], DIM)
		line_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line_l.custom_minimum_size = Vector2(SKILL_COL_W - 12.0 - 8.0 - SKILL_BUY_W, 0)
		text.add_child(line_l)
		var buy: Button = Button.new()
		buy.custom_minimum_size = Vector2(SKILL_BUY_W, BUTTON_H * 0.8)
		buy.focus_mode = Control.FOCUS_ALL
		buy.pressed.connect(buy_skill.bind(String(s["id"])))
		row.add_child(buy)
		skill_rows.append({"id": String(s["id"]), "name": name_l, "line": line_l, "buy": buy})
	skills_status = MainMenu.make_label("", UI.FONT["small"], OK_COLOR)
	skills_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	skills_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	skills_status.custom_minimum_size = Vector2(COL_W, 0)
	skills_box.add_child(skills_status)
	var back_b: Button = _button("Назад")
	back_b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER   # в две колонки страница шире кнопки
	back_b.pressed.connect(back)
	skills_box.add_child(back_b)


# ------------------------------------------------------------------ УПРАВЛЕНИЕ

## Страница «Управление»: строка-зачин, таблица «что нажать — что будет», «Назад».
func _build_controls(page: VBoxContainer) -> void:
	controls_box = VBoxContainer.new()
	controls_box.add_theme_constant_override("separation", 6)
	controls_box.visible = false
	page.add_child(controls_box)
	controls_lead = MainMenu.make_label("", UI.FONT["small"], Color(1.0, 0.82, 0.5))
	controls_lead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	controls_lead.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_lead.custom_minimum_size = Vector2(COL_W, 0)
	controls_box.add_child(controls_lead)
	controls_scroll = ScrollContainer.new()
	controls_scroll.custom_minimum_size = Vector2(COL_W, CTRL_ROWS_MIN)
	controls_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	controls_box.add_child(controls_scroll)
	controls_grid = GridContainer.new()
	controls_grid.columns = 2
	controls_grid.add_theme_constant_override("v_separation", int(CTRL_ROW_SEP))
	controls_grid.add_theme_constant_override("h_separation", 10)
	controls_scroll.add_child(controls_grid)
	# Под таблицей — «Колесо мыши» и «Назад» в один ряд. Колесо — только там, где есть мышь.
	# Настройка живёт здесь, рядом со строками про колесо: покрутил, вещь в лапе сменилась
	# вместо зума — открыл «Управление», тут же и ответ, и кнопка. В настройках меню девятая
	# строка увела бы «Назад» за край экрана.
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 10)
	controls_box.add_child(buttons)
	controls_wheel = _button("")
	controls_wheel.custom_minimum_size = Vector2(CTRL_BTN_W, BUTTON_H)
	controls_wheel.tooltip_text = "Что делает колесо мыши: листает вещи внизу экрана или приближает и отдаляет"
	controls_wheel.pressed.connect(_on_wheel_pressed)
	buttons.add_child(controls_wheel)
	# На телефоне на этом месте — «Ступеньки»: запрыгивает ли котик на ступеньку сам.
	controls_step = _button("")
	controls_step.custom_minimum_size = Vector2(CTRL_BTN_W, BUTTON_H)
	controls_step.tooltip_text = "Котик сам запрыгивает на ступеньку в одну клетку — или только по кнопке «прыжок»"
	controls_step.pressed.connect(_on_step_pressed)
	buttons.add_child(controls_step)
	# «Клавиши» (ADR-031): переназначить клавиши — только там, где есть клавиатура.
	controls_keys = _button(KEYS_BUTTON)
	controls_keys.custom_minimum_size = Vector2(CTRL_BTN_W, BUTTON_H)
	controls_keys.tooltip_text = "Повесить действие на другую клавишу"
	controls_keys.pressed.connect(func() -> void: show_keys())
	buttons.add_child(controls_keys)
	controls_back = _button("Назад")
	controls_back.custom_minimum_size = Vector2(CTRL_BTN_W, BUTTON_H)
	controls_back.pressed.connect(back)
	buttons.add_child(controls_back)


## «Колесо мыши: вещи» (как в Minecraft) или «зум» (как было раньше). Пишется в профиль;
## идущий забег слушается сразу, строки справки про колесо меняются местами.
func _on_wheel_pressed() -> void:
	var on: bool = not Profile.read_wheel_zoom()
	Profile.write_wheel_zoom(on)
	var p: Player = get_tree().get_first_node_in_group("player") as Player
	if p != null and p.view_zoom != null:
		p.view_zoom.wheel_zoom = on
	_refresh_controls()


## «Ступеньки: сам» (как в Minecraft на телефоне) или «кнопкой». Пишется в профиль; идущий
## забег слушается сразу, строка справки про ступеньку говорит то, что теперь правда.
func _on_step_pressed() -> void:
	var on: bool = not Profile.read_auto_step()
	Profile.write_auto_step(on)
	var p: Player = get_tree().get_first_node_in_group("player") as Player
	if p != null:
		p.auto_step = on
	_refresh_controls()


## Подписи кнопок настроек и строки таблицы — по устройству и по настройкам.
func _refresh_controls() -> void:
	var wheel_zoom: bool = Profile.read_wheel_zoom()
	controls_wheel.visible = not UI.touch_on
	# Целые надписи, а не «Колесо мыши: %s» со словом: слово в другом языке согласуется иначе.
	controls_wheel.text = tr("Колесо мыши: зум") if wheel_zoom else tr("Колесо мыши: вещи")
	var auto_step: bool = Profile.read_auto_step()
	controls_step.visible = UI.touch_on
	controls_step.text = tr("Ступеньки: сам") if auto_step else tr("Ступеньки: кнопкой")
	controls_keys.visible = not UI.touch_on
	# В редакторе карты ни колеса вещей, ни ступенек нет: кнопки настроек котика прячутся. Клавиши
	# у редактора свои — и «Клавиш» нет. Играют геймпадом — таблица кнопок геймпада, а колесо
	# мыши и клавиши ему ни к чему (docs/adr/0032-gamepad.md).
	var pad: bool = _pad_page()
	if Game.editing or pad:
		controls_wheel.visible = false
		controls_step.visible = false
		controls_keys.visible = false
	# Три кнопки в ряд — уже: ряд не шире страницы в одну колонку.
	var three: bool = controls_keys.visible and controls_wheel.visible
	for b in [controls_wheel, controls_step, controls_keys, controls_back]:
		(b as Button).custom_minimum_size = Vector2(CTRL_BTN_W3 if three else CTRL_BTN_W, BUTTON_H)
	if pad:
		_fill_controls(ControlsHelp.pad_rows(Game.creative))
	else:
		_fill_controls(ControlsHelp.rows(UI.touch_on, wheel_zoom, auto_step, Game.creative, Game.editing))


## Страница «Управление» — про геймпад: последним трогали его, а не клавиатуру, мышь или экран.
func _pad_page() -> bool:
	return GamePad.active and not UI.touch_on and not Game.editing


## Сколько места по ширине есть под таблицу, px: экран без полей подложки и запаса по краям.
func controls_room() -> float:
	return root.size.x - 2.0 * PLATE_PAD - 2.0 * UI.PANEL_MARGIN


## Две колонки таблицы помещаются по ширине экрана.
func controls_two_columns() -> bool:
	var col: float = CTRL_KEY_W + CTRL_TEXT_W + 10.0
	return controls_room() >= col * 2.0 + CTRL_GAP


## Открыть страницу «Управление»: клавиши на компьютере, кнопки и жесты на телефоне.
func show_controls() -> void:
	if not visible:
		open()
		if not visible:
			return
	_items.visible = false
	confirm_box.visible = false
	name_box.visible = false
	skills_box.visible = false
	gift_box.visible = false
	cats_box.visible = false
	keys_box.visible = false
	hint_label.visible = false
	status_label.visible = false
	title_label.text = "УПРАВЛЕНИЕ"
	controls_lead.text = ControlsHelp.lead(UI.touch_on, Game.editing, _pad_page())
	_refresh_controls()
	controls_box.visible = true
	controls_back.grab_focus()   # крестовина и стрелки: есть что нажать — «Назад»


## Строки таблицы. В две колонки первая половина строк идёт слева сверху вниз, вторая —
## справа: читают столбиком, а не зигзагом.
func _fill_controls(rows: Array) -> void:
	for c in controls_grid.get_children():
		controls_grid.remove_child(c)
		c.queue_free()
	control_rows.clear()
	var two: bool = controls_two_columns()
	var col: float = CTRL_KEY_W + CTRL_TEXT_W + 10.0
	# Одна колонка на узком экране (телефон стоя): таблица не шире места на экране, сужается
	# пояснение — оно переносится по словам. Уже обычной колонки паузы страница не бывает.
	var width: float = col * 2.0 + CTRL_GAP if two else clampf(controls_room(), COL_W, col)
	_ctrl_text_w = CTRL_TEXT_W if two else width - CTRL_KEY_W - 10.0
	controls_grid.columns = 5 if two else 2
	var half: int = int(ceil(float(rows.size()) / 2.0)) if two else rows.size()
	for i in half:
		_control_row(rows[i])
		if not two:
			continue
		var gap: Control = Control.new()
		gap.custom_minimum_size = Vector2(CTRL_GAP - 20.0, 0)
		controls_grid.add_child(gap)
		if half + i < rows.size():
			_control_row(rows[half + i])
		else:
			for k in 2:
				controls_grid.add_child(Control.new())
	var free_h: float = root.size.y - 2.0 * UI.PANEL_MARGIN - CTRL_CHROME_H
	var rows_h: float = _controls_height(rows, half, two) + 8.0   # запас: низ последней строки не под кнопкой
	controls_scroll.custom_minimum_size = Vector2(width, clampf(rows_h, CTRL_ROWS_MIN, maxf(CTRL_ROWS_MIN, free_h)))
	controls_lead.custom_minimum_size = Vector2(width, 0)
	# Кнопки под таблицей — две в ряд, и ряд не шире таблицы.
	var button_w: float = minf(CTRL_BTN_W, (width - 10.0) / 2.0)
	for b in [controls_wheel, controls_step, controls_back]:
		(b as Button).custom_minimum_size = Vector2(button_w, BUTTON_H)


## Высота таблицы, px. Считаем по шрифту сами: подпись с переносом узнаёт свою высоту только
## после раскладки, а окну прокрутки она нужна сразу — иначе страница на кадр открывается
## с прокруткой и прыгает.
func _controls_height(rows: Array, half: int, two: bool) -> float:
	var total: float = 0.0
	for i in half:
		var h: float = _control_row_height(rows[i])
		if two and half + i < rows.size():
			h = maxf(h, _control_row_height(rows[half + i]))
		total += h
	return total + CTRL_ROW_SEP * float(maxi(0, half - 1))


func _control_row_height(row: Array) -> float:
	return maxf(_wrapped_height(String(row[0]), CTRL_KEY_W), _wrapped_height(String(row[1]), _ctrl_text_w))


## Высота подписи шрифтом таблицы (или кегля size) при переносе по словам в ширину width.
func _wrapped_height(text: String, width: float, size: int = UI.FONT["small"]) -> float:
	var font: Font = controls_lead.get_theme_font("font")
	var line_h: float = font.get_height(size)
	var lines: int = maxi(1, int(round(font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT,
			width, size).y / line_h)))
	return line_h * float(lines) + float(controls_lead.get_theme_constant("line_spacing")) * float(lines - 1)


func _control_row(row: Array) -> void:
	var key: Label = MainMenu.make_label(String(row[0]), UI.FONT["small"], ACCENT)
	key.custom_minimum_size = Vector2(CTRL_KEY_W, 0)
	key.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_grid.add_child(key)
	var what: Label = MainMenu.make_label(String(row[1]), UI.FONT["small"], Color(0.92, 0.95, 1.0))
	what.custom_minimum_size = Vector2(_ctrl_text_w, 0)
	what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_grid.add_child(what)
	control_rows.append([key, what])


## Открыть страницу навыков. direct — клавишей K из игры (пауза открывается сама); id — на каком
## навыке встать; from_bag — из рюкзака: «Назад» вернёт в него.
func show_skills(direct: bool = false, id: String = "", from_bag: bool = false) -> void:
	if not visible:
		open()
		if not visible:
			return
	_skills_direct = direct
	_skills_bag = from_bag
	_items.visible = false
	confirm_box.visible = false
	name_box.visible = false
	controls_box.visible = false
	gift_box.visible = false
	cats_box.visible = false
	keys_box.visible = false
	hint_label.visible = false
	_fit_skills()
	skills_box.visible = true
	status_label.visible = false   # строка «Сохранено» — про пункты паузы; здесь место нужно строкам навыков
	skills_status.text = ""
	title_label.text = "НАВЫКИ КОТИКА"
	refresh_skills()
	if not skill_rows.is_empty():
		var row: Dictionary = skill_rows[0]
		for r in skill_rows:
			if String(r["id"]) == id:
				row = r
		var buy: Button = row["buy"]
		buy.grab_focus()
		skills_scroll.ensure_control_visible.call_deferred(buy)


## Две колонки навыков — когда они с полями подложки влезают в экран по ширине (ПК и
## телефон лёжа); иначе одна с прокруткой, как раньше (телефон стоя).
func skills_two_columns() -> bool:
	return root.size.x >= SKILL_COL_W * 2.0 + SKILL_GAP + 2.0 * PLATE_PAD + 2.0 * UI.PANEL_MARGIN


func _fit_skills() -> void:
	var two: bool = skills_two_columns()
	skills_grid.columns = 2 if two else 1
	if two:
		skills_scroll.custom_minimum_size = Vector2(SKILL_COL_W * 2.0 + SKILL_GAP, SKILL_ROWS_H2)
		return
	# Одна колонка — узкое высокое окно. Окно навыков занимает всю свободную высоту
	# экрана: раньше оно было 300 px, и четыре навыка из восьми прятались за прокруткой
	# посреди пустого экрана. Все строки влезли — прокрутки нет вовсе.
	var free_h: float = root.size.y - 2.0 * UI.PANEL_MARGIN - SKILL_CHROME_H
	var rows_h: float = skills_grid.get_combined_minimum_size().y + 8.0   # запас: низ последней строки не под кнопкой
	skills_scroll.custom_minimum_size = Vector2(maxf(COL_W, SKILL_COL_W),
			clampf(rows_h, SKILL_ROWS_MIN, maxf(SKILL_ROWS_MIN, free_h)))


## Подписи навыков: уровень звёздочками, что даёт сейчас и дальше, цена.
func refresh_skills() -> void:
	var have: Dictionary = Skills.load_profile()
	var fish: int = Profile.read_fish(Skills.profile_path)
	skills_fish.text = tr("Рыбок: %d — учи навыки у жителей Мурграда") % fish
	for r in skill_rows:
		var id: String = String(r["id"])
		var s: Dictionary = Skills.info(id)
		var lv: int = Skills.level(have, id)
		var pips: String = "★".repeat(lv) + "☆".repeat(Skills.MAX_LEVEL - lv)
		(r["name"] as Label).text = "%s  %s" % [Skills.name_of(id), pips]
		var teacher: String = Village.shown_name(int(s["teacher"]))
		var b: Button = r["buy"]
		if lv >= Skills.MAX_LEVEL:
			(r["line"] as Label).text = tr("Выучено: %s") % Skills.effect_text(id, lv)
			b.text = "Выучено"
			b.disabled = true
		else:
			(r["line"] as Label).text = "%s: %s" % [teacher, Skills.step_text(id, lv)]
			var price: int = Skills.next_price(have, id)
			b.text = tr("%d рыбок") % price
			b.disabled = fish < price
			b.tooltip_text = "" if fish >= price else tr("Не хватает: нужно %d, есть %d") % [price, fish]
			# «Мастер червей»: кроме рыбок, нужны рейсы своих червей в этом мире.
			var need: int = Skills.next_need(have, id)
			if need > 0:
				var done: int = _skill_done(id)
				(r["line"] as Label).text += tr(" · рейсов: %d из %d") % [mini(done, need), need]
				if done < need:
					b.disabled = true
					b.tooltip_text = tr("Сначала пусть твои черви сделают %d рейсов") % need
	if skills_button != null:
		skills_button.text = Skills.menu_button_text(fish)
	# Пустая строка итога покупки места не занимает: на телефоне оно нужно четвёртому ряду.
	skills_status.visible = skills_status.text != ""
	_fit_skills()   # подписи сменились — высота строк тоже


## Купить следующий уровень навыка id: рыбки — из профиля, навык — своему герою сразу;
## у клиента хост узнаёт новые уровни командой InvOp.SKILLS.
func buy_skill(id: String) -> void:
	var price: int = Skills.next_price(Skills.load_profile(), id)
	var why: String = Skills.buy(id, _skill_done(id))
	if why != "":
		skills_status.text = why
		skills_status.add_theme_color_override("font_color", WARN)
		refresh_skills()
		return
	PlayDiary.paid(price, "skill")   # не из Skills: на дневнике висит вся игра, а Skills — основа
	var now: Dictionary = Skills.load_profile()
	var p = UI.player
	if p != null and is_instance_valid(p) and p.has_method("apply_skills"):
		p.apply_skills(now)
	if Net.is_client():
		InvOps.send(NetCodec.InvOp.SKILLS, {"v": Skills.pack(now)})
	Net.local_profile["skills"] = Skills.pack(now)
	skills_status.text = tr("Выучено: «%s» %s — %s!") % [Skills.name_of(id), "★".repeat(Skills.level(now, id)),
			Skills.effect_text(id, Skills.level(now, id))]
	skills_status.add_theme_color_override("font_color", OK_COLOR)
	Sfx.play("craft", -6.0, 1.2)
	refresh_skills()


## Сколько сделано того, что навык требует сверх рыбок: рейсы червей своего героя.
func _skill_done(id: String) -> int:
	if id != Skills.WORMS or UI.player == null or not is_instance_valid(UI.player):
		return 0
	return WormPets.trips_of(UI.player)


func _show_confirm() -> void:
	skills_box.visible = false
	name_box.visible = false
	gift_box.visible = false
	cats_box.visible = false
	keys_box.visible = false
	status_label.visible = true
	var why: String = save_blocked()
	if in_chapter():
		confirm_label.text = "Выйти из главы? Потом она начнётся сначала."
	else:
		confirm_label.text = tr(NOT_SAVED_ASK) if why == "" else tr(NOT_SAVED_WHY_ASK) % why
	_items.visible = false
	confirm_box.visible = true
	confirm_back_button.grab_focus()


func _button(text: String) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(COL_W, BUTTON_H)
	b.focus_mode = Control.FOCUS_ALL
	return b


# ------------------------------------------------------------------ С ВОЗВРАЩЕНИЕМ!
## Игрока не было, мир рос (Away, docs/come-back.md): карточка говорит, что выросло, и ждёт
## кнопку «Играть». В одиночной игре мир при этом стоит, как на паузе: прочитать можно спокойно.

const AWAY_ICON: float = 32.0
## Зазор между строками карточки и окно строк не ниже этого, px.
const AWAY_SEP: float = 6.0
const AWAY_ROWS_MIN: float = 96.0
const AWAY_TITLE: String = "С ВОЗВРАЩЕНИЕМ!"   # i18n: таблица
const AWAY_HELLO: String = "С возвращением!"   # i18n: таблица


func _build_away(page: VBoxContainer) -> void:
	away_box = VBoxContainer.new()
	away_box.add_theme_constant_override("separation", 10)
	away_box.visible = false
	page.add_child(away_box)
	away_scroll = ScrollContainer.new()
	away_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	away_box.add_child(away_scroll)
	away_rows = VBoxContainer.new()
	away_rows.add_theme_constant_override("separation", int(AWAY_SEP))
	away_scroll.add_child(away_rows)
	away_button = _button(tr("Играть"))
	away_button.pressed.connect(close.bind(true))
	away_box.add_child(away_button)
	calls_box = VBoxContainer.new()
	calls_box.add_theme_constant_override("separation", 6)
	calls_box.visible = false
	away_box.add_child(calls_box)
	calls_label = MainMenu.make_label("", UI.FONT["body"], Color(1.0, 0.92, 0.7))
	calls_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	calls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	calls_label.custom_minimum_size = Vector2(COL_W, 0)
	calls_box.add_child(calls_label)
	var note: Label = MainMenu.make_label(tr(CALLS_NOTE), UI.FONT["small"], DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(COL_W, 0)
	calls_box.add_child(note)
	var answers: HBoxContainer = HBoxContainer.new()
	answers.add_theme_constant_override("separation", 10)
	calls_box.add_child(answers)
	calls_yes = _button("Звать")
	calls_no = _button("Не звать")
	for b in [calls_yes, calls_no]:
		(b as Button).custom_minimum_size = Vector2((COL_W - 10.0) * 0.5, BUTTON_H)
		answers.add_child(b)
	calls_yes.pressed.connect(answer_calls.bind(true))
	calls_no.pressed.connect(answer_calls.bind(false))


## Показать карточку: rows — строки Away.report, [текст, предмет-значок]; первая — приветствие.
## false — показать нечего или негде (нет героя, идёт глава).
func show_away(rows: Array) -> bool:
	if rows.is_empty() or not can_pause():
		return false
	if not visible:
		open()
	if not visible:
		return false
	for c in away_rows.get_children():
		away_rows.remove_child(c)
		c.queue_free()
	for row in rows.slice(1):
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		var icon: TextureRect = TextureRect.new()
		icon.custom_minimum_size = Vector2(AWAY_ICON, AWAY_ICON)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if int(row[1]) != IDs.I.NONE:
			icon.texture = DB.item_texture(int(row[1]))
		line.add_child(icon)
		var text: Label = MainMenu.make_label(String(row[0]), UI.FONT["body"], Color(0.92, 0.96, 1.0))
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size = Vector2(COL_W - AWAY_ICON - 10.0, 0)
		text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(text)
		away_rows.add_child(line)
	title_label.text = tr(AWAY_TITLE)
	# Приветствие уже в заголовке — под ним остаётся суть первой строки.
	hint_label.text = String(rows[0][0]).trim_prefix(tr(AWAY_HELLO)).strip_edges()
	# Хозяйство впервые позвало, пока игрока не было, — один раз спросить, звать ли на телефон.
	# Ответ — любая из двух кнопок, и обе ведут в игру; «Назад» — без ответа, спросим потом.
	var ask: String = PhoneCalls.offer(Away.got)
	calls_label.text = ask
	calls_box.visible = ask != ""
	away_button.visible = ask == ""
	hint_label.visible = true
	status_label.visible = false
	_items.visible = false
	confirm_box.visible = false
	skills_box.visible = false
	controls_box.visible = false
	name_box.visible = false
	gift_box.visible = false
	cats_box.visible = false
	keys_box.visible = false
	away_box.visible = true
	# Не звать — пока не включили (ADR-018 § 2.2): в фокусе для клавиатуры — «Не звать».
	(calls_no if calls_box.visible else away_button).grab_focus()
	away_scroll.scroll_vertical = 0
	_fit_away()
	return true


## Строки — в окне прокрутки, кнопка — под ним и всегда на экране: на телефоне лёжа семь длинных строк выше экрана, и
## единственная кнопка «Играть» уходила за нижний край. Влезло всё — прокрутки нет. Высоту считаем по шрифту сами,
## как у «Управления»: подпись с переносом узнаёт свою только после раскладки.
func _fit_away() -> void:
	var rows_h: float = -AWAY_SEP
	for line in away_rows.get_children():
		var said: Label = line.get_child(1) as Label
		rows_h += AWAY_SEP + maxf(AWAY_ICON, _wrapped_height(said.text, said.custom_minimum_size.x, UI.FONT["body"]))
	# Поля подложки, заголовок, приветствие, кнопка или вопрос о зове и зазоры между ними.
	var rest: float = 16.0 + title_label.get_combined_minimum_size().y + _wrapped_height(hint_label.text, COL_W, UI.FONT["small"]) + 40.0
	if calls_box.visible:
		rest += _wrapped_height(calls_label.text, COL_W, UI.FONT["body"]) + _wrapped_height(tr(CALLS_NOTE), COL_W, UI.FONT["small"]) + 12.0
	rest += BUTTON_H
	var free_h: float = root.size.y - UI.PANEL_MARGIN - rest
	away_scroll.custom_minimum_size = Vector2(COL_W, clampf(rows_h + 4.0, 0.0, maxf(AWAY_ROWS_MIN, free_h)))


## Пояснение под вопросом о зове: когда и о чём зовут, где выключить.
const CALLS_NOTE: String = "Только о твоём деле: раз в день, после школы и до вечера. Выключить можно в «Настройках»."   # i18n: таблица


## Ответ на карточке «С возвращением!»: звать ли на телефон (PhoneCalls.set_on). Дальше — игра.
func answer_calls(yes: bool) -> void:
	PhoneCalls.set_on(yes)
	close(true)

# ------------------------------------------------------------------ ПОДАРОК РАССВЕТА
## Пережил ночь — на рассвете три карточки, взять можно одну (Perks, ADR-021). Пока подарок
## ждёт, страница показывает карточки; иначе — что уже с котиком, на сколько рассветов и когда
## следующий подарок. Подарок приходит на время, и с котиком их не больше трёх (§ 8).
## В одиночной игре мир под страницей стоит, как на паузе: выбирать можно спокойно.

const GIFT_ICON: float = 40.0
const GIFT_ROW_ICON: float = 28.0
## Высота карточки, px: название и две строки пояснения с воздухом сверху и снизу. Три
## карточки, строка «уже с котиком» в две строчки и «Потом» вместе — не выше DESIGN_H: на
## телефоне лёжа под страницу есть 473 px (сценарий dawn_gift меряет это на пяти экранах и двух
## языках). Поэтому строка под заголовком — в одну строчку.
const GIFT_CARD_H: float = 76.0
const GIFT_BUTTON: String = "Подарки рассвета"   # i18n: таблица
const GIFT_BUTTON_NEW: String = "Подарок рассвета!"   # i18n: таблица
## Рядом с «В редактор» трём кнопкам в ряду тесно — подписи короче.
const GIFT_BUTTON_SHORT: String = "Подарки"   # i18n: таблица
const GIFT_BUTTON_NEW_SHORT: String = "Подарок!"   # i18n: таблица
## Сколько кадров физики (0,75 с) после того, как страница открылась сама, карточки не
## слушают нажатий: палец или клавиша, занятые игрой, не должны выбрать подарок за игрока.
const GIFT_GUARD_FRAMES: int = 45


func _build_gift(page: VBoxContainer) -> void:
	gift_box = VBoxContainer.new()
	gift_box.add_theme_constant_override("separation", 6)
	gift_box.visible = false
	page.add_child(gift_box)
	gift_cards_box = VBoxContainer.new()
	gift_cards_box.add_theme_constant_override("separation", 6)
	gift_box.add_child(gift_cards_box)
	gift_cards.clear()
	for k in Perks.CARDS:
		var card: Button = Button.new()
		card.custom_minimum_size = Vector2(COL_W, GIFT_CARD_H)
		card.focus_mode = Control.FOCUS_ALL
		card.pressed.connect(choose_gift.bind(k))
		gift_cards_box.add_child(card)
		var line: HBoxContainer = HBoxContainer.new()
		line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		line.offset_left = 12.0
		line.offset_right = -12.0
		line.add_theme_constant_override("separation", 10)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(line)
		var icon: TextureRect = _gift_icon(GIFT_ICON)
		line.add_child(icon)
		var text: VBoxContainer = VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		text.add_theme_constant_override("separation", 0)
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(text)
		var name_l: Label = MainMenu.make_label("", UI.FONT["body"], ACCENT)
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.add_child(name_l)
		var line_l: Label = MainMenu.make_label("", UI.FONT["small"], Color(0.92, 0.96, 1.0))
		line_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line_l.custom_minimum_size = Vector2(COL_W - GIFT_ICON - 34.0, 0)
		line_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.add_child(line_l)
		gift_cards.append({"button": card, "icon": icon, "name": name_l, "line": line_l})
	gift_list = VBoxContainer.new()
	gift_list.add_theme_constant_override("separation", 6)
	gift_box.add_child(gift_list)
	gift_note = MainMenu.make_label("", UI.FONT["small"], DIM)
	gift_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gift_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gift_note.custom_minimum_size = Vector2(COL_W, 0)
	gift_box.add_child(gift_note)
	gift_back = _button(tr("Назад"))
	gift_back.pressed.connect(back)
	gift_box.add_child(gift_back)


func _gift_icon(side: float) -> TextureRect:
	var icon: TextureRect = TextureRect.new()
	icon.custom_minimum_size = Vector2(side, side)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


## Герой, чьи подарки показывает страница: свой. null — подарков в этой игре нет (мастерская,
## глава кампании, свой мир с правилом «подарки выключены» — WorldPack.gifts) или героя ещё нет.
func gift_hero() -> Player:
	var p: Player = UI.player
	if p == null or not is_instance_valid(p) or Game.creative or Game.in_mission() or not WorldPack.gifts():
		return null
	return p


## Кнопка в пунктах паузы: есть, пока подарок ждёт или хотя бы один уже взят.
func _refresh_gift_button() -> void:
	if gift_button == null:
		return
	var p: Player = gift_hero()
	var pending: bool = p != null and p.gift_pending
	gift_button.visible = p != null and (pending or p.perks != 0)
	var short: bool = editor_button != null and editor_button.visible
	if pending:
		gift_button.text = tr(GIFT_BUTTON_NEW_SHORT if short else GIFT_BUTTON_NEW)
		gift_button.add_theme_color_override("font_color", Player.GIFT_COLOR)
	else:
		gift_button.text = tr(GIFT_BUTTON_SHORT if short else GIFT_BUTTON)
		gift_button.remove_theme_color_override("font_color")


## Открыть страницу подарка. direct — клавишей P из игры или сама (пауза открывается под
## неё, «Назад» возвращает в игру); auto — открылась сама на рассвете: карточки первые
## GIFT_GUARD_FRAMES кадров нажатий не слушают. false — показать негде или нечего.
func show_gift(direct: bool = false, auto: bool = false) -> bool:
	if gift_hero() == null:
		return false
	if not visible:
		open()
		if not visible:
			return false
	_gift_direct = direct
	_gift_opened = Engine.get_physics_frames() if auto else -1
	# Страницу игрок увидел: сама она больше не откроется, даже если он нажмёт «Потом».
	gift_hero().gift_fresh = false
	_items.visible = false
	confirm_box.visible = false
	name_box.visible = false
	skills_box.visible = false
	controls_box.visible = false
	away_box.visible = false
	cats_box.visible = false
	keys_box.visible = false
	status_label.visible = false
	hint_label.visible = true
	gift_box.visible = true
	refresh_gift()
	# Первой в фокусе — «Потом»: пробел, которым игрок только что прыгал, подарок не выберет.
	gift_back.grab_focus()
	return true


## Карточки ещё не слушают нажатий: страница только что открылась сама.
func gift_guarded() -> bool:
	return _gift_opened >= 0 and Engine.get_physics_frames() - _gift_opened < GIFT_GUARD_FRAMES


## Заполнить страницу по герою: карточки подарка, который ждёт, или список взятых.
func refresh_gift() -> void:
	var p: Player = gift_hero()
	if p == null:
		return
	var pending: bool = p.gift_pending
	var have: PackedInt32Array = Perks.taken(p.perks)
	_gift_offer = p.gift_offer() if pending else PackedInt32Array()
	gift_cards_box.visible = pending
	gift_list.visible = not pending
	for k in gift_cards.size():
		var card: Dictionary = gift_cards[k]
		var shown: bool = k < _gift_offer.size()
		(card["button"] as Button).visible = shown
		(card["button"] as Button).disabled = gift_guarded()
		if not shown:
			continue
		var i: int = _gift_offer[k]
		(card["icon"] as TextureRect).texture = DB.item_texture(Perks.icon_of(i))
		(card["name"] as Label).text = Perks.name_of(i)
		(card["line"] as Label).text = Perks.line_of(i)
	for c in gift_list.get_children():
		gift_list.remove_child(c)
		c.queue_free()
	gift_note.remove_theme_color_override("font_color")
	if pending:
		title_label.text = tr("ПОДАРОК РАССВЕТА")
		hint_label.text = tr("Котик пережил ночь! Выбери одно из трёх.")
		gift_note.text = gift_hold_text(have, p.gift_leaving())
		gift_back.text = tr("Потом")
	else:
		title_label.text = tr("ПОДАРКИ РАССВЕТА")
		hint_label.text = tr("Ночь позади — на рассвете три карточки, взять можно одну.")
		for i in have:
			gift_list.add_child(_gift_row(i, p.gift_left(i)))
		gift_note.text = gift_next_text(p.gift_wait(), Game.seconds_to_dawn(), Game.cycle_seconds())
		gift_back.text = tr("Играть") if _gift_direct else tr("Назад")
	gift_note.visible = gift_note.text != ""


## Строка под карточками: что уже с котиком и что будет с новым подарком. have — номера
## подарков котика, leaving — какой из них уступит место новому (−1 — места хватает).
static func gift_hold_text(have: PackedInt32Array, leaving: int) -> String:
	var term: String = Tr.f("Подарок приходит на {n} рассветов.", {"n": Perks.LIFE})
	if have.is_empty():
		return term
	if leaving >= 0:
		return Tr.f("С котиком не больше трёх подарков: новый заменит «{name}».", {"name": Perks.name_of(leaving)})
	var names: PackedStringArray = PackedStringArray()
	for i in have:
		names.append(Perks.name_of(i))
	return Tr.f("Уже с котиком: {names}.", {"names": ", ".join(names)}) + " " + term


## Строка подарка котика: название, что даёт и сколько рассветов он ещё пробудет (left; −1 —
## срок неизвестен: о нём молчим).
static func gift_row_text(i: int, left: int) -> String:
	var text: String = "%s — %s" % [Perks.name_of(i), Perks.line_of(i)]
	if left < 0:
		return text
	return text + " · " + Tr.f("ещё {n} {dawns}", {"n": left, "dawns": Tr.n(left, ["рассвет", "рассвета", "рассветов"])})


## Строка взятого подарка: картинка, название, что он даёт и сколько ему осталось.
func _gift_row(i: int, left: int = -1) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var icon: TextureRect = _gift_icon(GIFT_ROW_ICON)
	icon.texture = DB.item_texture(Perks.icon_of(i))
	row.add_child(icon)
	var text: Label = MainMenu.make_label(gift_row_text(i, left), UI.FONT["small"],
			Color(0.92, 0.96, 1.0))
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(COL_W - GIFT_ROW_ICON - 10.0, 0)
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(text)
	return row


## Когда следующий подарок: wait — сколько секунд игры героя ещё ждать (пауза между
## подарками, Perks.GAP), to_dawn — секунд до ближайшего рассвета, day — секунд в сутках.
static func gift_next_text(wait: float, to_dawn: float, day: float) -> String:
	var k: int = Perks.dawns_until(wait, to_dawn, day)
	if k <= 1:
		return Tr.s("Следующий подарок — на ближайшем рассвете.")
	return Tr.f("Следующий подарок — через {n} {nights}.", {"n": k, "nights": Tr.n(k, ["ночь", "ночи", "ночей"])})


## Нажата карточка k: взять этот подарок. У клиента просьба уходит хосту — подарок придёт
## с его ответом; страница в обоих случаях закрывается, о подарке скажет строка в игре.
func choose_gift(k: int) -> bool:
	var p: Player = gift_hero()
	if p == null or k < 0 or k >= _gift_offer.size() or gift_guarded():
		return false
	var why: String = p.gift_choose(_gift_offer[k])
	if why != "":
		gift_note.text = Tr.shown(why)
		gift_note.visible = true
		gift_note.add_theme_color_override("font_color", WARN)
		return false
	if _gift_direct:
		close()
	else:
		_show_items()
	return true


# ------------------------------------------------------------------ КОТИКИ В ИГРЕ
## «Котики в игре» (docs/adr/0010-atelier.md, § 7е): в сетевой игре — котики товарищей, у
## каждого с рисунком кнопка «Скрыть рисунок» / «Показать рисунок». Скрыт он только на этом
## экране: рисунок на грудке, шапка и наряд на фартуках его работников; котик и ник остаются.
## Помнится по метке игрока в профиле устройства (NetPlayers.toggle_hidden, Atelier.toggle_hidden):
## новый ник и перезаход его не возвращают. Чужие рисунки скрыты настройкой — кнопок нет.

const CATS_BUTTON: String = "Котики в игре"   # i18n: таблица
const CATS_TITLE: String = "КОТИКИ В ИГРЕ"   # i18n: таблица
const CATS_LEAD: String = "Рисунок котика можно скрыть — только у тебя на экране. Котик и его ник останутся."   # i18n: таблица
const CATS_NONE: String = "Других котиков в игре пока нет."   # i18n: таблица
const CATS_ALL_HIDDEN: String = "Рисунки других котиков скрыты в настройках — не видно ни одного."   # i18n: таблица
const CAT_NO_ART: String = "без рисунка"   # i18n: таблица
const CAT_HIDDEN: String = "Рисунок котика %s скрыт — только у тебя на экране."   # i18n: таблица
const CAT_SHOWN: String = "Рисунок котика %s снова виден."   # i18n: таблица
## Друзья хозяйства (Ф2, #984; NetLapse.friends): на выделенном сервере у каждого котика — кнопка,
## делить ли с ним хозяйство; ниже — друзья, которых сейчас нет в игре, с кнопкой «Не делить».
const CATS_FARM_LEAD: String = "Делить хозяйство с другом: он берёт из твоих сундуков, а твои работники без тебя кладут и в его."   # i18n: таблица
const CAT_FARM_ON: String = "Делить хозяйство"   # i18n: таблица
const CAT_FARM_OFF: String = "Не делить хозяйство"   # i18n: таблица
const CAT_AWAY: String = "%s · не в игре"   # i18n: таблица
## Строк котиков без прокрутки, высота строки, масштаб котика и ширина кнопки, px.
const CATS_ROWS: int = 3
const CAT_ROW_H: float = 64.0
const CAT_PREVIEW: float = 2.0
const CAT_BUTTON_W: float = 176.0
## Строка кнопки «Делить хозяйство» под котиком и строка друга, которого нет в игре, px.
const CAT_FARM_H: float = 48.0

var cats_button: Button
var cats_box: VBoxContainer
var cats_lead: Label
var cats_scroll: ScrollContainer
var cats_list: VBoxContainer
var cats_note: Label
var cats_back: Button
## Строки котиков: {peer, nick, button (null — кнопки нет), preview, tag — метка хозяина (otag),
## farm — кнопка «Делить хозяйство» / «Не делить хозяйство» (null — друзей хозяйства на сервере нет),
## away — друг хозяйства, которого нет в игре (peer 0, preview null)}.
var cat_rows: Array = []


func _build_cats(page: VBoxContainer) -> void:
	cats_box = VBoxContainer.new()
	cats_box.add_theme_constant_override("separation", 8)
	cats_box.visible = false
	page.add_child(cats_box)
	cats_lead = MainMenu.make_label(CATS_LEAD, UI.FONT["small"], DIM)
	cats_lead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cats_lead.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cats_lead.custom_minimum_size = Vector2(COL_W, 0)
	cats_box.add_child(cats_lead)
	cats_scroll = ScrollContainer.new()
	cats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cats_scroll.custom_minimum_size = Vector2(COL_W, CAT_ROW_H)
	cats_box.add_child(cats_scroll)
	cats_list = VBoxContainer.new()
	cats_list.add_theme_constant_override("separation", 4)
	cats_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cats_scroll.add_child(cats_list)
	cats_note = MainMenu.make_label("", UI.FONT["small"], WARN)
	cats_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cats_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cats_note.custom_minimum_size = Vector2(COL_W, 0)
	cats_box.add_child(cats_note)
	cats_back = _button("Назад")
	cats_back.pressed.connect(_show_items)
	cats_box.add_child(cats_back)
	# Кто-то вошёл, вышел или переоделся, пока страница открыта, — строки заново.
	Net.roster_changed.connect(_on_cats_roster)


func _on_cats_roster() -> void:
	if cats_box != null and cats_box.visible:
		refresh_cats()


## Друзья хозяйства изменились (Msg.FRIENDS у клиента): страница открыта — строки заново.
func refresh_cats_if_open() -> void:
	_on_cats_roster()


## Открыть «Котики в игре». false — не сетевая игра или паузу сейчас не открыть.
func show_cats() -> bool:
	if not Net.is_online():
		return false
	if not visible:
		open()
		if not visible:
			return false
	_items.visible = false
	confirm_box.visible = false
	name_box.visible = false
	skills_box.visible = false
	controls_box.visible = false
	gift_box.visible = false
	away_box.visible = false
	keys_box.visible = false
	hint_label.visible = false
	status_label.visible = false
	cats_box.visible = true
	title_label.text = CATS_TITLE
	cats_note.text = ""
	cats_note.visible = false
	refresh_cats()
	var first: Button = null
	for r in cat_rows:
		if r["button"] != null:
			first = r["button"]
			break
	(first if first != null else cats_back).grab_focus()
	return true


## Строки котиков по списку игроков: свой и выделенный сервер — не котики товарищей.
func refresh_cats() -> void:
	for c in cats_list.get_children():
		cats_list.remove_child(c)
		c.queue_free()
	cat_rows.clear()
	var np: NetPlayers = _net_players()
	var farm: bool = NetLapse.friends_on()
	var lead: PackedStringArray = PackedStringArray()
	if Net.patterns_on():
		lead.append(tr(CATS_LEAD))
	if farm:
		lead.append(tr(CATS_FARM_LEAD))
	cats_lead.text = "\n".join(lead)
	cats_lead.visible = not lead.is_empty()
	var shared: Dictionary = {}
	for row in (NetLapse.my_friends(Game.player) if farm else []):
		shared[int(row[0])] = String(row[1])
	var here: Dictionary = {}
	for e in Net.roster():
		if int(e.get("peer", 0)) == Net.my_id() or (int(e.get("look", 0)) & 0xFFFF) == Net.SERVER_LOOK:
			continue
		here[int(e.get("otag", -1))] = true
		cats_list.add_child(_cat_row(e, np, farm, shared.has(int(e.get("otag", -1)))))
	# Друзья хозяйства, которых сейчас нет в игре: убрать из друзей можно и их.
	for tag in shared:
		if not here.has(int(tag)):
			cats_list.add_child(_away_friend_row(int(tag), String(shared[tag])))
	# Со строкой «Делить хозяйство» котик выше: без прокрутки видно на строку меньше — страница не
	# выше колонки паузы (DESIGN_H).
	var row_h: float = CAT_ROW_H + (CAT_FARM_H if farm else 0.0)
	var rows: int = CATS_ROWS - (1 if farm else 0)
	cats_scroll.custom_minimum_size = Vector2(COL_W, (row_h + 4.0) * clampi(cat_rows.size(), 1, rows))
	if cat_rows.is_empty():
		cats_note.text = tr(CATS_NONE)
	elif np != null and not np.show_patterns:
		cats_note.text = tr(CATS_ALL_HIDDEN)
	cats_note.visible = cats_note.text != ""


## Строка котика: он сам — в рисунке, как его видно на этом экране, ник и кнопка рисунка; на
## выделенном сервере (farm) под ними — делить ли с ним хозяйство (shared — уже делишь).
func _cat_row(e: Dictionary, np: NetPlayers, farm: bool = false, shared: bool = false) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0, CAT_ROW_H)
	box.add_child(row)
	var stage: Control = Control.new()
	stage.custom_minimum_size = Vector2(48, CAT_ROW_H)
	var pv: MainMenu.AvatarPreview = MainMenu.AvatarPreview.new()
	pv.look = int(e.get("look", 0)) & 0xFFFF
	if np != null and np.shows(e):
		pv.chest = Atelier.runs(np.chest_of(e), np.light_of(e), np.shine_of(e))
		pv.hat = Atelier.hat_runs(np.hat_of(e), np.light_of(e), np.shine_of(e))
	pv.scale = Vector2.ONE * CAT_PREVIEW
	pv.position = Vector2(24, CAT_ROW_H - Avatar.SIZE.y * 0.5 * CAT_PREVIEW - 4.0)
	stage.add_child(pv)
	row.add_child(stage)
	var nick: String = String(e.get("nick", ""))
	var name_label: Label = MainMenu.make_label(nick, UI.FONT["body"], Color(0.92, 0.95, 1.0))
	# Ник — чужой текст: надпись его не переводит, даже если он совпал со строкой каталога.
	name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(name_label)
	var peer: int = int(e.get("peer", 0))
	var b: Button = null
	if not Atelier.has_art(e):
		var bare: Label = MainMenu.make_label(CAT_NO_ART, UI.FONT["small"], DIM)
		bare.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(bare)
	elif np != null and np.show_patterns:
		# Подпись — ключ: надпись переводит сама кнопка.
		b = _button(Atelier.T_SHOW_ART if np.is_hidden(peer) else Atelier.T_HIDE_ART)
		b.custom_minimum_size = Vector2(CAT_BUTTON_W, 44)
		b.add_theme_font_size_override("font_size", UI.FONT["small"] + 2)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(toggle_cat_art.bind(peer))
		row.add_child(b)
	var tag: int = int(e.get("otag", -1))
	var fb: Button = null
	if farm and tag >= 0:
		fb = _farm_button(tag, shared)
		var line: HBoxContainer = HBoxContainer.new()
		line.custom_minimum_size = Vector2(0, CAT_FARM_H - 4.0)
		var pad: Control = Control.new()
		pad.custom_minimum_size = Vector2(58, 0)
		line.add_child(pad)
		line.add_child(fb)
		box.add_child(line)
	cat_rows.append({"peer": peer, "nick": nick, "button": b, "preview": pv, "tag": tag, "farm": fb, "away": false})
	return box


## Кнопка «Делить хозяйство» / «Не делить хозяйство» котика с меткой tag. Подпись — ключ: надпись
## переводит сама кнопка.
func _farm_button(tag: int, shared: bool) -> Button:
	var fb: Button = _button(CAT_FARM_OFF if shared else CAT_FARM_ON)
	fb.custom_minimum_size = Vector2(CAT_BUTTON_W + 60.0, CAT_FARM_H - 6.0)
	fb.add_theme_font_size_override("font_size", UI.FONT["small"] + 2)
	fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fb.pressed.connect(toggle_cat_farm.bind(tag, not shared))
	return fb


## Друг хозяйства, которого сейчас нет в игре: ник и кнопка «Не делить хозяйство».
func _away_friend_row(tag: int, nick: String) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0, CAT_FARM_H)
	var name_label: Label = MainMenu.make_label(tr(CAT_AWAY) % nick, UI.FONT["small"] + 2, DIM)
	# Ник — чужой текст: шаблон переведён выше, а сам ник надпись не трогает.
	name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(name_label)
	var fb: Button = _farm_button(tag, true)
	fb.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.add_child(fb)
	cat_rows.append({"peer": 0, "nick": nick, "button": null, "preview": null, "tag": tag, "farm": fb, "away": true})
	return row


## «Делить хозяйство» (on) или «Не делить хозяйство» с котиком, у которого метка tag. У хоста и в
## сценарии — сразу (NetLapse.set_friend), у клиента — командой хосту (InvOp.FRIEND): ответ хоста
## встанет строкой под списком, а список придёт сообщением о друзьях (Msg.FRIENDS).
func toggle_cat_farm(tag: int, on: bool) -> void:
	if Net.is_authority():
		var res: Dictionary = NetLapse.set_friend(Game.player, tag, on)
		refresh_cats()
		_cats_say(Tr.shown(String(res["text"])))
		return
	InvOps.send(NetCodec.InvOp.FRIEND, {"tag": tag, "on": on}, func(_ok: bool, text: String) -> void:
		refresh_cats_if_open()
		_cats_say(text))


## Строка под списком котиков (ответ на кнопку).
func _cats_say(text: String) -> void:
	if cats_note == null:
		return
	cats_note.text = text
	cats_note.visible = text != ""


## «Скрыть рисунок» / «Показать рисунок» у котика peer — только на этом экране. true — теперь скрыт.
func toggle_cat_art(peer: int) -> bool:
	var np: NetPlayers = _net_players()
	if np == null or not Net.peers.has(peer):
		return false
	var now: bool = np.toggle_hidden(peer)
	var nick: String = String(Net.peers[peer].get("nick", ""))
	refresh_cats()
	cats_note.text = (tr(CAT_HIDDEN) if now else tr(CAT_SHOWN)) % nick
	cats_note.visible = true
	for r in cat_rows:
		if int(r["peer"]) == peer and r["button"] != null:
			(r["button"] as Button).grab_focus()
	return now


func _net_players() -> NetPlayers:
	var sc: Node = get_tree().current_scene
	return sc.get("net_players") as NetPlayers if sc != null else null


# ------------------------------------------------------------------ КЛАВИШИ
## «Клавиши» (доступность, docs/adr/0031-key-remap.md): пауза → «Управление» → «Клавиши». Строка —
## действие и его клавиша; нажал на клавишу — страница ждёт новую (Esc — передумать). Занятая
## клавиша меняется местами с другим действием, все действия остаются на клавишах. «Как было» —
## все клавиши по умолчанию. Пишется в профиль устройства (KeyMap.save_to); игра слушается сразу.
## Только на ПК: телефон клавиш не видит.

const KEYS_BUTTON: String = "Клавиши"   # i18n: таблица
const KEYS_TITLE: String = "КЛАВИШИ"   # i18n: таблица
const KEYS_LEAD: String = "Нажми на клавишу действия, потом — новую. Esc — передумать."   # i18n: таблица
const KEYS_WAIT: String = "Нажми новую клавишу для «%s». Esc — передумать."   # i18n: таблица
const KEYS_SET: String = "«%s» — %s."   # i18n: таблица
const KEYS_SWAPPED: String = "«%s» — %s, а «%s» теперь — %s."   # i18n: таблица
const KEYS_RESET: String = "Все клавиши — как было."   # i18n: таблица
const KEYS_DEFAULT: String = "Как было"   # i18n: таблица
## Строк без прокрутки, высота строки и ширина кнопки клавиши, px.
const KEYS_ROWS: int = 6
const KEY_ROW_H: float = 40.0
const KEY_BUTTON_W: float = 130.0

var keys_box: VBoxContainer
var keys_scroll: ScrollContainer
var keys_list: VBoxContainer
var keys_note: Label
var keys_reset: Button
var keys_back: Button
## Кнопки клавиш по строкам действий (KeyMap.CODES).
var key_buttons: Array = []
## Действие, для которого ждём новую клавишу (−1 — не ждём).
var _rebind: int = -1


func _build_keys(page: VBoxContainer) -> void:
	keys_box = VBoxContainer.new()
	keys_box.add_theme_constant_override("separation", 8)
	keys_box.visible = false
	page.add_child(keys_box)
	var lead: Label = MainMenu.make_label(KEYS_LEAD, UI.FONT["small"], DIM)
	lead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lead.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lead.custom_minimum_size = Vector2(COL_W, 0)
	keys_box.add_child(lead)
	keys_scroll = ScrollContainer.new()
	keys_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	keys_scroll.custom_minimum_size = Vector2(COL_W, (KEY_ROW_H + 4.0) * KEYS_ROWS)
	keys_box.add_child(keys_scroll)
	keys_list = VBoxContainer.new()
	keys_list.add_theme_constant_override("separation", 4)
	keys_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keys_scroll.add_child(keys_list)
	for i in KeyMap.CODES.size():
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.custom_minimum_size = Vector2(0, KEY_ROW_H)
		var name_label: Label = MainMenu.make_label(KeyMap.NAMES[i], UI.FONT["body"], Color(0.92, 0.95, 1.0))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(name_label)
		var b: Button = _button("")
		b.custom_minimum_size = Vector2(KEY_BUTTON_W, KEY_ROW_H)
		# Подпись — клавиша, а не слово каталога: переводить её надписи нечего.
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		b.pressed.connect(wait_key.bind(i))
		row.add_child(b)
		key_buttons.append(b)
		keys_list.add_child(row)
	keys_note = MainMenu.make_label("", UI.FONT["small"], OK_COLOR)
	keys_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	keys_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	keys_note.custom_minimum_size = Vector2(COL_W, 0)
	keys_box.add_child(keys_note)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 10)
	keys_box.add_child(buttons)
	keys_reset = _button(KEYS_DEFAULT)
	keys_reset.custom_minimum_size = Vector2((COL_W - 10.0) * 0.5, BUTTON_H)
	keys_reset.pressed.connect(reset_keys)
	buttons.add_child(keys_reset)
	keys_back = _button("Назад")
	keys_back.custom_minimum_size = Vector2((COL_W - 10.0) * 0.5, BUTTON_H)
	keys_back.pressed.connect(back)
	buttons.add_child(keys_back)


## Открыть «Клавиши». false — телефон (клавиш нет) или паузу сейчас не открыть.
func show_keys() -> bool:
	if UI.touch_on:
		return false
	if not visible:
		open()
		if not visible:
			return false
	_items.visible = false
	confirm_box.visible = false
	name_box.visible = false
	skills_box.visible = false
	controls_box.visible = false
	gift_box.visible = false
	away_box.visible = false
	cats_box.visible = false
	hint_label.visible = false
	status_label.visible = false
	keys_box.visible = true
	title_label.text = KEYS_TITLE
	_rebind = -1
	keys_note.text = ""
	keys_note.visible = false
	refresh_keys()
	(key_buttons[0] as Button).grab_focus()
	return true


## Подписи кнопок — клавиши, на которых действия сейчас.
func refresh_keys() -> void:
	for i in key_buttons.size():
		var b: Button = key_buttons[i]
		b.text = "…" if i == _rebind else KeyMap.key_name(KeyMap.key_of(i))   # i18n: нет


## Нажата кнопка клавиши действия i: ждём новую клавишу. Строка — в окне прокрутки.
func wait_key(i: int) -> void:
	_rebind = i
	keys_note.text = tr(KEYS_WAIT) % tr(KeyMap.NAMES[i])
	keys_note.visible = true
	keys_note.add_theme_color_override("font_color", OK_COLOR)
	refresh_keys()
	_scroll_to_key(i)


## Строка действия i — в окне прокрутки: считаем по высоте строки, а не по раскладке — она могла
## ещё не посчитаться (страницу только что открыли).
func _scroll_to_key(i: int) -> void:
	var pitch: int = int(KEY_ROW_H + 4.0)
	var first: int = int(keys_scroll.scroll_vertical / pitch)
	if i < first:
		keys_scroll.scroll_vertical = i * pitch
	elif i >= first + KEYS_ROWS:
		keys_scroll.scroll_vertical = (i - KEYS_ROWS + 1) * pitch


## Новая клавиша для действия, которое ждёт (Esc — передумать). true — клавиша встала.
func take_key(code: int) -> bool:
	var i: int = _rebind
	_rebind = -1
	if i < 0:
		return false
	if code == KEY_ESCAPE:
		keys_note.text = ""
		keys_note.visible = false
		refresh_keys()
		(key_buttons[i] as Button).grab_focus()
		return false
	var r: Dictionary = KeyMap.assign(i, code)
	keys_note.visible = true
	if not bool(r["ok"]):
		keys_note.text = tr(String(r["why"]))
		keys_note.add_theme_color_override("font_color", WARN)
		refresh_keys()
		return false
	KeyMap.save_to()
	keys_note.add_theme_color_override("font_color", OK_COLOR)
	var j: int = int(r["swapped"])
	if j >= 0:
		keys_note.text = tr(KEYS_SWAPPED) % [tr(KeyMap.NAMES[i]), KeyMap.key_name(KeyMap.key_of(i)),
				tr(KeyMap.NAMES[j]), KeyMap.key_name(KeyMap.key_of(j))]
	else:
		keys_note.text = tr(KEYS_SET) % [tr(KeyMap.NAMES[i]), KeyMap.key_name(KeyMap.key_of(i))]
	refresh_keys()
	(key_buttons[i] as Button).grab_focus()
	return true


## «Как было»: все действия — на своих клавишах.
func reset_keys() -> void:
	_rebind = -1
	KeyMap.reset()
	KeyMap.save_to()
	keys_note.text = tr(KEYS_RESET)
	keys_note.add_theme_color_override("font_color", OK_COLOR)
	keys_note.visible = true
	refresh_keys()
