extends CanvasLayer
## Автозагрузка интерфейса: HUD, окно инвентаря, журнал (J), тетрадь схем (N), пауза (ESC, #119),
## проброс эффектов в мир. Телефон (#149): системная «Назад» Android — как ESC
## (go_back; само приложение не закрывается: application/config/quit_on_go_back = false),
## свернули приложение — пауза и автосохранение (app_paused). Одиночная игра
## ещё пишет тот же слот на рассвете, если с прошлого сохранения прошла смена
## (_on_dawn_save): одна строка «Запись легла.»

var hud: HUD
## Панель редактора карты (ADR-011, этап М5): видна вместо HUD, пока работает MapEditor.
var editor: EditorPanel
var panel: InventoryPanel
var journal: JournalPanel
## Тетрадь схем на лучах (N или вкладка журнала; docs/logic.md, пакет 3).
var schemes: SchemeBook
## Окно чата по сети (docs/chat.md): T, Enter или кнопка «чат» на телефоне.
var chat: ChatPanel
var pause: PauseMenu
var focus_hold: FocusHold
## Котолёт (docs/rocket.md): окно склада и отсчёт с полётом поверх игры.
var storage: StoragePanel
var neuron: NeuronPanel
## Окно экрана (E у экрана): буквы и рисунок по точкам.
var screen: ScreenPanel
## Окно образца верстака и тележки (E у своего места; ADR-007, этап 0).
var sample: SamplePanel
var clockwork: ClockworkPanel
## Телескоп звездочёта: миры котолёта (TelescopeView).
var telescope: TelescopeView
var flight: FlightFx
## Снегопад снежного мира — под HUD.
var snow: SnowFx
var world_fx: WorldFX = null
## Салют и след фейерверка (FireworkFx в сцене main.gd).
var fireworks: FireworkFx = null
var player: Player = null
## Включено сенсорное управление (TouchControls.set_enabled): подсказки — про тапы.
var touch_on: bool = false:
	set(v):
		if touch_on != v:
			touch_on = v
			_apply_scale()   # раскладка окон у пальца и у мыши разная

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
## Запас по краям панели при подгонке под экран, px.
const PANEL_MARGIN: float = 20.0
## Поле вокруг окна на весь экран, px холста с каждой стороны.
const WINDOW_MARGIN: float = 10.0
## Окно на весь экран растёт и сверх «Размера интерфейса», но не дальше стольких раз:
## на мониторе при 100 % рюкзак занимает экран целиком, а буквы не становятся плакатом.
const WINDOW_GROW: float = 1.5
## Вырез и скругления экрана для проверки: (лево, верх, право, низ) в px холста; x < 0 — спросить систему.
var force_insets: Vector4 = Vector4(-1.0, -1.0, -1.0, -1.0)
## Холст для проверки раскладок (экран стоя, телефон лёжа) без смены окна; ZERO — настоящий.
var force_canvas: Vector2 = Vector2.ZERO:
	set(v):
		if force_canvas != v:
			force_canvas = v
			_apply_scale()

## Коэффициент интерфейса. Это scale слоёв UI; мир (камера, ViewZoom) от него не зависит.
var ui_scale: float = 1.0
## Коэффициент сменили (меню, профиль): раскладка пересчитана.
signal ui_scale_changed


func touch_portrait(canvas: Vector2) -> bool:
	return touch_on and canvas.y > canvas.x * 1.2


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


## Холст игры, px (или подставленный проверкой force_canvas).
func canvas() -> Vector2:
	return force_canvas if force_canvas != Vector2.ZERO else get_viewport().get_visible_rect().size


## Логический размер холста слоя UI: холст игры, поделённый на коэффициент.
func logical_size() -> Vector2:
	return canvas() / ui_scale


## Коэффициент панели: не больше ui_scale и так, чтобы панель размера design целиком
## влезала в экран. vp — холст (по умолчанию холст игры; тест подставляет эмулированный).
func panel_scale(design: Vector2, vp: Vector2 = Vector2.ZERO) -> float:
	if vp == Vector2.ZERO:
		vp = canvas()
	return maxf(0.1, minf(ui_scale, minf((vp.x - 2.0 * PANEL_MARGIN) / design.x,
			(vp.y - PANEL_MARGIN) / design.y)))


# ------------------------------------------------------------- ОКНА НА ВЕСЬ ЭКРАН
# Рюкзак, дневник, тетрадь схем, склад, нейрон и пауза занимают весь экран на любом
# устройстве. Окно называет наименьшую раскладку (min_size) под соотношение сторон;
# UI подбирает наибольший коэффициент, при котором она влезает, а всё оставшееся место
# окно раздаёт своим спискам и колонкам (window_rect). Пустых полей вокруг окна нет.

## Вырез и скругления экрана в px холста: (лево, верх, право, низ). На ПК — нули: там
## «безопасная область» системы — это экран без панели задач, к окну игры она не относится.
func safe_insets(canvas: Vector2) -> Vector4:
	if force_insets.x >= 0.0:
		return force_insets
	if not OS.has_feature("mobile"):
		return Vector4.ZERO
	var screen: Vector2i = DisplayServer.screen_get_size()
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	var win: Vector2i = DisplayServer.window_get_size()
	if screen.x <= 0 or screen.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0 \
			or win.x <= 0 or win.y <= 0 or canvas.x <= 0.0 or canvas.y <= 0.0:
		return Vector4.ZERO
	# Доли выреза от экрана переносятся на холст: окно в этом отношении сокращается.
	var k: Vector2 = Vector2(canvas.x / float(screen.x), canvas.y / float(screen.y))
	var left: float = maxf(0.0, float(safe.position.x) * k.x)
	var top: float = maxf(0.0, float(safe.position.y) * k.y)
	var right: float = maxf(0.0, float(screen.x - safe.end.x) * k.x)
	var bottom: float = maxf(0.0, float(screen.y - safe.end.y) * k.y)
	if left + right >= canvas.x * 0.5 or top + bottom >= canvas.y * 0.5:
		return Vector4.ZERO
	return Vector4(left, top, right, bottom)


## Место под окно на холсте vp: холст без полей и без выреза экрана.
func window_room(vp: Vector2 = Vector2.ZERO) -> Rect2:
	if vp == Vector2.ZERO:
		vp = canvas()
	var ins: Vector4 = safe_insets(vp)
	return Rect2(ins.x + WINDOW_MARGIN, ins.y + WINDOW_MARGIN,
			maxf(1.0, vp.x - ins.x - ins.z - 2.0 * WINDOW_MARGIN),
			maxf(1.0, vp.y - ins.y - ins.w - 2.0 * WINDOW_MARGIN))


## Коэффициент окна на весь экран: наибольший, при котором раскладка min_size влезает
## в место под окно; не больше «Размера интерфейса» (на ПК — и не больше WINDOW_GROW).
func window_scale(min_size: Vector2, vp: Vector2 = Vector2.ZERO) -> float:
	var room: Vector2 = window_room(vp).size
	return maxf(0.1, minf(maxf(ui_scale, WINDOW_GROW), minf(room.x / min_size.x, room.y / min_size.y)))


## Поставить окно c на весь экран под раскладку не меньше min_size.
func place_window(c: Control, min_size: Vector2) -> void:
	place_full(c, window_scale(min_size) / ui_scale)


## Сколько кадров физики (0,3 с) после открытия окно не принимает тапов: второй тап по
## круглой кнопке «рюкзак» приходится уже на окно — без паузы он мастерил бы то, что
## оказалось под пальцем.
const OPEN_GUARD_FRAMES: int = 18


## Окно, открытое на кадре opened_frame, ещё не принимает тапы пальцем.
func open_guard(opened_frame: int) -> bool:
	return Engine.get_physics_frames() - opened_frame < OPEN_GUARD_FRAMES


## Прямоугольник окна в координатах самого окна c (оно поставлено place_window): всё
## место под окно, но не больше max_size — излишек делится поровну по краям.
func window_rect(c: Control, max_size: Vector2 = Vector2.INF) -> Rect2:
	var s: float = maxf(0.01, c.scale.x * ui_scale)
	var room: Rect2 = window_room()
	var sz: Vector2 = Vector2(minf(room.size.x / s, max_size.x), minf(room.size.y / s, max_size.y)).floor()
	return Rect2((room.position / s + (room.size / s - sz) * 0.5).floor(), sz)


## Точка нажатия окна: ЛКМ или палец коснулся экрана. Не нажатие — Vector2.INF.
static func press_pos(event: InputEvent) -> Vector2:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		return (event as InputEventMouseButton).position
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		return (event as InputEventScreenTouch).position
	return Vector2.INF


## Поставить Control слоя UI на весь экран, сжав его в f раз относительно слоя
## (панель, которой не хватает места при большом коэффициенте): size — логический,
## чтобы Control, уменьшенный на f, всё равно заполнял холст.
func place_full(c: Control, f: float = 1.0) -> void:
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.scale = Vector2.ONE * f
	c.position = Vector2.ZERO
	c.size = logical_size() / f


## Задать коэффициент (меню, профиль) и сразу применить. save — записать в профиль.
func set_ui_scale(v: float, save: bool = true) -> void:
	ui_scale = snap_scale(v)
	if save:
		Profile.write_ui_scale(ui_scale)
	_apply_scale()
	ui_scale_changed.emit()


## Применить коэффициент: scale слоя, размер HUD и подгонка панелей и паузы.
func _apply_scale() -> void:
	if hud == null:
		return
	scale = Vector2.ONE * ui_scale
	place_full(hud)
	place_full(editor, editor_scale() / ui_scale)
	var room: Vector2 = window_room().size
	place_window(panel, InventoryPanel.min_size(room, touch_on))
	place_window(journal, JournalPanel.min_size(room, touch_on))
	place_window(schemes, SchemeBook.min_size(room, touch_on))
	place_window(storage, StoragePanel.min_size(room, touch_on))
	place_window(neuron, NeuronPanel.min_size(room, touch_on))
	place_window(screen, ScreenPanel.min_size(room, touch_on))
	place_window(sample, SamplePanel.min_size(room, touch_on))
	place_window(clockwork, ClockworkPanel.min_size(room, touch_on))
	place_full(chat, panel_scale(chat.design_size()) / ui_scale)
	place_full(telescope)
	place_full(flight)
	place_full(snow)
	pause.apply_scale(panel_scale(Vector2(PauseMenu.COL_W + 40.0, PauseMenu.DESIGN_H)))


## Коэффициент панели редактора карты: не больше «Размера интерфейса» и так, чтобы её
## наименьшая раскладка (EditorPanel.min_size) влезала в экран без выреза.
func editor_scale(vp: Vector2 = Vector2.ZERO) -> float:
	if vp == Vector2.ZERO:
		vp = canvas()
	var ins: Vector4 = safe_insets(vp)
	var room: Vector2 = Vector2(maxf(1.0, vp.x - ins.x - ins.z), maxf(1.0, vp.y - ins.y - ins.w))
	var need: Vector2 = EditorPanel.min_size(room)
	return maxf(0.1, minf(ui_scale, minf(room.x / need.x, room.y / need.y)))


## Редактор карты открылся (ed — MapEditor) или закрылся (null): его панель вместо HUD котика.
func show_editor(ed) -> void:
	if hud != null:
		hud.set_shown(ed == null)
	if editor == null:
		return
	if ed != null:
		editor.show_panel(ed)
	else:
		editor.hide_panel()


## Откуда игрок смотрит на мир: его котик, а в редакторе карты — середина экрана (котик
## там висит над миром). По этой точке мир решает, что оживлять и показывать: растения
## рядом, таблички руин, дымку небесного островка. Vector2.INF — смотреть некому.
func eye() -> Vector2:
	if Game.editing:
		var cam: Camera2D = get_viewport().get_camera_2d()
		if cam != null:
			return cam.get_screen_center_position()
	return player.global_position if player != null and is_instance_valid(player) else Vector2.INF


## Тап по карточке «Сделай …»: рюкзак открыт, нужный рецепт подсвечен.
func open_craft(item_id: int) -> void:
	if player == null:
		return
	journal.close()
	schemes.close()
	if not panel.visible:
		panel.open(player)
	panel.focus_recipe(item_id)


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
	snow = SnowFx.new()
	add_child(snow)
	hud = HUD.new()
	add_child(hud)
	editor = EditorPanel.new()   # под окнами: рюкзак и тетрадь открываются поверх редактора
	add_child(editor)
	panel = InventoryPanel.new()
	add_child(panel)
	journal = JournalPanel.new()
	add_child(journal)
	schemes = SchemeBook.new()
	add_child(schemes)
	storage = StoragePanel.new()
	add_child(storage)
	neuron = NeuronPanel.new()
	add_child(neuron)
	screen = ScreenPanel.new()
	add_child(screen)
	sample = SamplePanel.new()
	add_child(sample)
	clockwork = ClockworkPanel.new()
	add_child(clockwork)
	telescope = TelescopeView.new()
	add_child(telescope)
	flight = FlightFx.new()
	add_child(flight)
	chat = ChatPanel.new()
	add_child(chat)
	pause = PauseMenu.new()   # #119: свой CanvasLayer, работает и при паузе дерева
	add_child(pause)
	focus_hold = FocusHold.new()   # окно игры не перед глазами — одиночный мир ждёт
	add_child(focus_hold)
	Game.notification.connect(_on_notification)
	_ready_dawn_save()
	get_viewport().size_changed.connect(_apply_scale)
	_apply_scale()
	PhoneCalls.returned()   # игру открыли: поставленный зов снимается (ADR-018 § 2.6)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		go_back()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		app_paused()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		PhoneCalls.returned()   # развернули: поставленный зов снимается (ADR-018 § 2.6)


## «Назад» Android в забеге (#149) — как ESC: открытое окно закрыть, иначе пауза; в паузе —
## назад из предупреждения или «Продолжить». В меню «Назад» ведёт MainMenu.go_back.
func go_back() -> void:
	if Game.net_world != null and Game.net_world.entering():
		Net.leave()   # экран входа: «назад» — в меню (#1516)
		return
	if Game.first_flight() and Game.mission.opened != "":
		Game.mission.close_station()
		return
	if pause.visible:
		pause.back()
	elif editor != null and editor.naming():
		editor.cancel_name()   # имя наброска (#1659): «назад» — как Esc, имя остаётся
	elif sample.over_panel():
		sample.close()   # список вещи заказа — поверх окна ящика: «назад» закрывает только его
	elif schemes.visible and schemes.close_share():
		pass   # окно «Поделиться» поверх тетради: «назад» закрывает только его, как Esc
	elif panel.visible or journal.visible or schemes.visible or storage.visible or telescope.visible \
			or neuron.visible or screen.visible or sample.visible or clockwork.visible or chat.visible:
		panel.close()
		journal.close()
		schemes.close()
		storage.close()
		neuron.close()
		screen.close()
		sample.close()
		clockwork.close()
		telescope.close()
		chat.close()
	elif pause.can_pause():
		pause.open()


## Приложение свернули (#149): Android может выгрузить его из памяти, и забег пропал бы.
## Пауза (одиночная игра — мир стоит) и сохранение в слот F5, если сейчас можно.
func app_paused() -> void:
	if not pause.can_pause():
		return
	pause.open()
	if pause.save_blocked() == "" and pause.save_run():
		PhoneCalls.leaving()   # зов закрытой игры: о делах, что кончатся без игрока (ADR-018 § 2.6)


## Автосохранение одиночной игры на рассвете (отчёт, пункт 8). Одна сессия —
## день и ночь: на рассвете, если с прошлого сохранения прошла смена, забег
## пишется в тот же слот, что F5, и один раз показывается строка. Не чаще раза
## на смену. Сеть пишет сама (NetCoop, слот mp_*_auto) — здесь молчим, чтобы
## не класть копию в слот F5. Глава кампании и хардкор сохранений не имеют.
## Сценарии (--scenario) рассвет гоняют сами и слот игрока не трогают.
const DAWN_SAVED: String = "Запись легла."   # i18n: таблица — переводит Game.notify
const DAWN_SAVED_COLOR: Color = Color(0.6, 1.0, 0.75)
## Смена, которую автосохранение уже записало (−1 — ещё ни одной).
var _dawn_saved_day: int = -1


func _ready_dawn_save() -> void:
	Game.day_started.connect(_on_dawn_save)
	Game.day_started.connect(_on_dawn_gift)


# ------------------------------------------------------------- ПОДАРОК РАССВЕТА (Perks, ADR-021)
## Подарок своего героя ждёт выбора — говорим строкой: на рассвете, когда он пришёл, после
## загрузки и входа в сеть, и снова на каждом рассвете, пока он не взят. В одиночной игре, где
## мир под окном стоит, окно выбора на рассвете открывается само — в спокойную минуту:
## котик на земле и не в воде, других окон нет. В сети мир идёт дальше — там окно открывает
## игрок: клавишей P или из паузы.

## Сколько секунд спокойной минуты ждём, прежде чем открыть окно: строки рассвета успевают
## показаться, а камера — вернуться с показа новой цели.
const GIFT_POPUP_DELAY: float = 2.5
## Сценарии и автотест окно сами не открывают (под ним герой стоит), пока сценарий не разрешит.
var gift_popup_in_tests: bool = false
## Подарок ждал в прошлом кадре: по нему ловим миг, когда он пришёл.
var _gift_seen: bool = false
var _gift_calm: float = 0.0


func _process(delta: float) -> void:
	_tick_gift(delta)


## Строка о подарке, который ждёт: компьютеру — клавиша, телефону — дорога через меню.
func gift_line() -> String:
	if touch_on:
		return Tr.s("Подарок рассвета ждёт! Кнопка «меню», потом «Подарок рассвета».")
	return Tr.s("Подарок рассвета ждёт! Нажми [P] и выбери одно из трёх.")


## Можно ли сейчас открыть окно подарка само: игра идёт, окон нет, котик стоит в безопасности.
func gift_calm() -> bool:
	var p: Player = player
	if p == null or not is_instance_valid(p) or p.dead or p.editing or blocking():
		return false
	if Game.state != Game.State.PLAYING or not pause.can_pause():
		return false
	return (p.on_ground or p.indoors()) and not p.in_water()


func _tick_gift(delta: float) -> void:
	var p: Player = player
	if p == null or not is_instance_valid(p):
		_gift_seen = false
		return
	var pending: bool = p.gift_pending
	if pending and not _gift_seen:
		Game.notify(gift_line(), Player.GIFT_COLOR)
	_gift_seen = pending
	if not pending or not p.gift_fresh:
		_gift_calm = 0.0
		return
	if Net.is_online() or (TestEnv.active() and not gift_popup_in_tests):
		p.gift_fresh = false   # окно откроет игрок
		return
	_gift_calm = _gift_calm + delta if gift_calm() else 0.0
	if _gift_calm < GIFT_POPUP_DELAY:
		return
	_gift_calm = 0.0
	p.gift_fresh = false
	pause.show_gift(true, true)


## Рассвет, а вчерашний подарок так и ждёт: напомнить.
func _on_dawn_gift(_day: int) -> void:
	if _gift_seen and player != null and is_instance_valid(player) and player.gift_pending:
		Game.notify(gift_line(), Player.GIFT_COLOR)


func _on_dawn_save(day: int) -> void:
	if not _dawn_save_due(day):
		return
	# Смена уже отмечена: повторный day_started в ту же смену (перемотка смерти
	# дописывает её, не шлёт сигнал второй раз) файл не перепишет.
	_dawn_saved_day = day
	var written: PackedByteArray = Save.write_game()
	if written.is_empty():
		_dawn_saved_day = -1
		return
	# Рассвет остаётся и отдельной записью истории мира: к нему можно вернуться из меню
	# («Загрузить» → «Автосохранения»), когда следующая запись уже легла поверх.
	SaveHistory.keep_dawn(Save.slot, day, written)
	Game.notify(DAWN_SAVED, DAWN_SAVED_COLOR)
	_tell_kept()


## Запись новой игры впервые легла в основной слот, и мир, который там лежал, переехал в
## названный (Save.keep_previous): сказать, где он теперь. Строка — не длиннее HUD.NOTE_LONG.
const KEPT_NOTE: String = "Прежний мир цел: «%s» в меню «Загрузить»."   # i18n: таблица


func _tell_kept() -> void:
	if Save.kept_title == "":
		return
	Game.notify(tr(KEPT_NOTE) % Save.kept_title, Color(0.75, 0.9, 1.0))
	Save.kept_title = ""


## true — этот рассвет надо записать. Пустая причина save_blocker — можно.
func _dawn_save_due(day: int) -> bool:
	if day == _dawn_saved_day:
		return false
	if Net.is_online() or Game.in_mission() or hardcore() or Game.scenario_mode:
		return false
	if get_tree() != null and get_tree().paused:
		return false
	return Save.save_blocker() == ""


func bind(p: Player) -> void:
	player = p
	hud.player = p
	panel.player = p
	panel.watch_finds(p)
	# Новый забег или глава: строки прошлого забега и меню не тянем в новый.
	hud.clear_notes()


func _input(event: InputEvent) -> void:
	# Чем играют сейчас — мышью, клавиатурой или геймпадом (docs/adr/0032-gamepad.md): от этого
	# прицел, курсор и подписи кнопок. До всех ранних возвратов: окно или пауза — тоже ввод.
	GamePad.note(event)
	_note_click(event)
	var pad: int = GamePad.button_of(event)
	if pad >= 0:
		if _pad_button(pad):
			get_viewport().set_input_as_handled()
		return
	if Game.first_flight() and Game.mission.opened != "":
		if event is InputEventKey and event.pressed and (event.keycode == KEY_ESCAPE or (KeyMap.logical(event.keycode) == KEY_J and Game.mission.opened == "@journal")):
			Game.mission.close_station()
			get_viewport().set_input_as_handled()
		return
	if pause.visible:
		return   # пауза (#119) забирает клавиши; ESC в ней ловит сама панель
	if chat.visible:
		# Открыт чат: буквы идут в его строку, а не клавишам I, J, N. Наш здесь только Esc.
		if event is InputEventKey and event.pressed and not event.echo \
				and (event as InputEventKey).keycode == KEY_ESCAPE:
			chat.close()
			get_viewport().set_input_as_handled()
		return
	if editor != null and editor.naming():
		# Пишут имя наброска мастерской (#1659): буквы — строке, Esc — имя как было.
		if event is InputEventKey and event.pressed and not event.echo \
				and (event as InputEventKey).keycode == KEY_ESCAPE:
			editor.cancel_name()
			get_viewport().set_input_as_handled()
		return
	if schemes != null and schemes.visible and schemes.renaming():
		# Пишут имя схемы: буквы — строке ввода (N не закрывает тетрадь, цифры не листают
		# хотбар), Esc — передумать. Enter строка ловит сама.
		if event is InputEventKey and event.pressed and not event.echo \
				and (event as InputEventKey).keycode == KEY_ESCAPE:
			schemes.cancel_rename()
			get_viewport().set_input_as_handled()
		return
	if screen != null and screen.visible and event is InputEventKey and event.pressed \
			and screen.key(event as InputEventKey):
		# Пишут на экране: буквы — ему, Esc закрывает окно ниже.
		get_viewport().set_input_as_handled()
		return
	if _hotbar_click(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		# Клавиша по смыслу (KeyMap, docs/adr/0031-key-remap.md): игрок мог переназначить рюкзак,
		# журнал, «действие» и другие. Стрелки, Esc, Enter, Tab и F5/F9 — как есть.
		if _key_code(KeyMap.logical((event as InputEventKey).keycode)):
			get_viewport().set_input_as_handled()


## Нажата клавиша по смыслу code — с клавиатуры или кнопкой геймпада (_pad_button): окна, пауза,
## сохранение. true — клавиша наша.
func _key_code(code: int) -> bool:
	if (code == KEY_T or code == KEY_ENTER or code == KEY_KP_ENTER) \
			and Net.is_online() and NetChat.instance != null and not blocking():
		toggle_chat()   # чат по сети (docs/chat.md)
	elif code == KEY_T and Game.creative and not blocking():
		# Мастерская (ADR-011): T — кнопка времени. В сети T — чат, но мастерская одиночная.
		hud._on_clock()
	elif code == KEY_I or code == KEY_TAB:
		toggle_inventory()
	elif code == KEY_J:
		toggle_journal()
	elif code == KEY_N:   # тетрадь схем на лучах
		toggle_schemes()
	elif schemes.visible and schemes.key(code):
		pass
	elif sample.over_panel() and (code == KEY_ESCAPE or code == KEY_E):
		# Список вещи заказа поверх окна ящика: клавиша закрывает только его.
		sample.close()
		if code == KEY_E:
			_mute_e()
	elif sample.over_panel() and sample.key(code):
		pass
	elif panel.visible and panel.key(code):   # стрелки: разделы и список рецептов
		pass
	elif code == KEY_K and pause.can_pause():   # навыки котика (Skills)
		pause.show_skills(true)
	elif code == KEY_P and pause.can_pause():   # подарок рассвета (Perks)
		return pause.show_gift(true)
	elif code == KEY_Q and panel.visible:
		# Q в открытом рюкзаке — бросить вещь, как в Minecraft (в игре Q — импульс).
		panel.drop_key()
	elif code == KEY_E and panel.visible:
		# E закрывает рюкзак и сундук, как в Minecraft: чем открыл — тем и закрыл.
		panel.close()
		_mute_e()
	elif (code == KEY_ESCAPE or code == KEY_E) and storage.visible:
		storage.close()
		if code == KEY_E:
			_mute_e()
	elif sample.visible and sample.key(code):
		pass
	elif (code == KEY_ESCAPE or code == KEY_E) and (neuron.visible or screen.visible or clockwork.visible or sample.visible):
		if clockwork.visible and clockwork.picking:
			# Открыт выбор образца груза: клавиша закрывает его, окно пульта остаётся.
			clockwork.picking = false
			clockwork.queue_redraw()
		else:
			neuron.close()
			screen.close()
			sample.close()
			clockwork.close()
		if code == KEY_E:
			_mute_e()
	elif telescope != null and telescope.visible and telescope.key(code):
		pass
	elif code == KEY_ESCAPE and (panel.visible or journal.visible or schemes.visible):
		panel.close()
		journal.close()
		schemes.close()
	elif code == KEY_ESCAPE and pause.can_pause():   # окон нет — пауза (#119)
		pause.open()
	elif code == KEY_F5:
		quick_save()
	elif code == KEY_F9:
		_f9_pressed()
	else:
		return false
	return true


## Кнопка геймпада (docs/adr/0032-gamepad.md). Стики, A, X, B и курки котик слышит сам (Player._key
## через GamePad); здесь — окна, пауза и хотбар: Start — пауза (как Esc), B в окне — «назад»,
## Y — рюкзак, Back — журнал, LB и RB — соседняя ячейка хотбара. В окне X — это E (закрывает
## окно, открытое им), A — Enter, крестовина — стрелки; в рюкзаке и сундуке X, Y, LB и RB сначала
## спрашивают окно (InventoryPanel.pad_button). true — кнопка наша.
func _pad_button(pad: int) -> bool:
	if Game.first_flight() and Game.mission.opened != "":
		# Станция главы: кнопки пульта — под фокусом (A и крестовина), закрыть — B, Start или
		# Back у журнала. Пульт со стрелками слушает крестовину сам (FlightDesk._input).
		if pad == JOY_BUTTON_B or pad == JOY_BUTTON_START \
				or (pad == JOY_BUTTON_BACK and Game.mission.opened == "@journal"):
			Game.mission.close_station()
			GamePad.mute(pad)
			return true
		return false
	if pause.visible:
		return false   # пауза ловит B и Start сама (PauseMenu._input); A и крестовина — её кнопки
	if typing():
		# Чат или имя схемы: B и Start — передумать, остальное — строке и её кнопкам.
		if pad != JOY_BUTTON_B and pad != JOY_BUTTON_START:
			return false
		if chat.visible:
			chat.close()
		else:
			schemes.cancel_rename()
		GamePad.mute(pad)
		return true
	if panel.visible and panel.pad_button(pad):
		# Рюкзак и сундук (ADR-032, § 2.10): пока рамка на ячейке, X — половина, Y — переложить;
		# LB и RB — соседний раздел рецептов. Иначе X и Y — как раньше: E и рюкзак.
		GamePad.mute(pad)
		return true
	match pad:
		JOY_BUTTON_START:
			go_back()
		JOY_BUTTON_B:
			if not blocking():
				return false   # в игре B — импульс: Player слышит его как Q
			go_back()
		JOY_BUTTON_Y:
			if not _key_code(KEY_I):
				return false
		JOY_BUTTON_BACK:
			if not _key_code(KEY_J):
				return false
		JOY_BUTTON_X:
			if not blocking() or not _key_code(KEY_E):
				return false
		JOY_BUTTON_A:
			if not blocking() or not _key_code(KEY_ENTER):
				return false
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			if not _hotbar_step(-1 if pad == JOY_BUTTON_LEFT_SHOULDER else 1):
				return false
		_:
			var arrow: int = GamePad.arrow_of(pad)
			if arrow == KEY_NONE or not blocking() or not _key_code(arrow):
				return false
	# Нажатие закрыло окно или открыло паузу: до отпускания котик его не слышит (B — не импульс).
	GamePad.mute(pad)
	return true


## LB и RB геймпада: соседняя ячейка хотбара, по кругу — как колесо мыши (ViewZoom.scroll_slots).
## step > 0 — вправо. true — ячейка сменилась.
func _hotbar_step(step: int) -> bool:
	if player == null or not is_instance_valid(player) or player.dead or blocking():
		return false
	var zoom: ViewZoom = player.view_zoom
	if zoom == null or not zoom.allowed():
		return false
	zoom.scroll_slots(-float(step))   # колесо вниз (минус) — ячейка справа
	return true


# ------------------------------------------------------------- СОХРАНЕНИЕ (#37)
## F5 — сохранить забег, F9 — загрузить (Save, слот Save.slot). В --hardcore
## обе клавиши молчат: пермасмерть с загрузкой — уже не пермасмерть.

## Забег сохранён / загружен по клавише (сразу после операции, в том же кадре).
signal run_saved
signal run_loaded


func quick_save() -> bool:
	if hardcore():
		Game.notify("Хардкор: сохранений нет.", Color(1.0, 0.6, 0.4))
		return false
	var why: String = Save.save_blocker()
	if why != "":
		Game.notify(tr("Сохранить нельзя: %s.") % tr(why), Color(1.0, 0.6, 0.4))
		return false
	# Хост сетевой игры пишет в её сохранение (там же рассвет и её миры биомов), а не в
	# слот одиночной: раньше его F5 ложилась поверх безымянного одиночного мира.
	if not Save.save_game(Save.run_slot()):
		Game.notify(tr("Ошибка сохранения: %s") % tr(Save.last_error), Color(1.0, 0.4, 0.4))
		return false
	Game.notify(tr("Мир сохранён.") if Net.is_online() else tr("Карта сохранена (F9 — загрузить).") if Game.creative
			else tr("Забег сохранён (F9 — загрузить)."), Color(0.6, 1.0, 0.75))
	_tell_kept()
	run_saved.emit()
	return true


## «Сохранить как…» (пауза): игра — в своё названное сохранение, дальше пишется туда же.
func save_as(title: String) -> bool:
	if hardcore():
		Game.notify("Хардкор: сохранений нет.", Color(1.0, 0.6, 0.4))
		return false
	var why: String = Save.save_blocker()
	if why == "" and Net.is_online():
		why = "в сетевой игре мир хранит хост"   # i18n: таблица
	if why != "":
		Game.notify(tr("Сохранить нельзя: %s.") % tr(why), Color(1.0, 0.6, 0.4))
		return false
	if not Save.save_as(title):
		Game.notify(tr("Не сохранено: %s.") % tr(Save.last_error), Color(1.0, 0.4, 0.4))
		return false
	Game.notify(tr("Сохранено: «%s». Найдёшь в меню «Загрузить».") % Save.title, Color(0.6, 1.0, 0.75))
	run_saved.emit()
	return true


## F9 стирает всё, что сделано после сохранения, — одной клавишей и без вопроса. Случайное
## нажатие стоило бы ребёнку целой смены (автосохранение — раз в смену, на рассвете). Поэтому
## первое F9 спрашивает, а загружает второе — в течение F9_CONFIRM секунд. Когда загрузить
## нельзя (сохранения нет, сеть, глава, хардкор), вопроса нет: F9 сразу говорит почему.
const F9_CONFIRM: float = 4.0
const F9_ASK: String = "Загрузить сохранение? Всё, что сделано после него, пропадёт. Нажми F9 ещё раз"   # i18n: таблица — переводит Game.notify
var _f9_at: int = -1000000


func _f9_pressed() -> void:
	var now: int = Time.get_ticks_msec()
	var can_load: bool = not hardcore() and not Game.in_mission() and not Net.is_online() and Save.exists()
	if not can_load or float(now - _f9_at) <= F9_CONFIRM * 1000.0:
		_f9_at = -1000000
		quick_load()
		return
	_f9_at = now
	Game.notify(F9_ASK, Color(1.0, 0.8, 0.5))


func quick_load() -> bool:
	if hardcore():
		Game.notify("Хардкор: сохранений нет.", Color(1.0, 0.6, 0.4))
		return false
	if Game.in_mission():   # ADR-004: поверх главы чужой забег не кладём
		Game.notify(tr("Загрузить нельзя: %s.") % tr(Save.MISSION_NO_SAVE), Color(1.0, 0.6, 0.4))
		return false
	if not Save.load_game():
		Game.notify(tr("Загрузить нельзя: %s.") % tr(Save.last_error), Color(1.0, 0.6, 0.4))
		return false
	Game.notify(tr("Забег загружен: день %d.") % Game.day_number, Color(0.6, 1.0, 0.75))
	Game.fair.tell_first_run()
	run_loaded.emit()
	return true


func hardcore() -> bool:
	var sc: Node = get_tree().current_scene
	return sc != null and sc.get("hardcore") == true


## Окно закрыли клавишей E: это нажатие — уже не «действие». Без этого герой в том же кадре
## видел зажатую E и открывал сундук (доску склада, нейрон) снова.
func _mute_e() -> void:
	if player != null and is_instance_valid(player):
		player.mute_e()


## Клик мышью по ячейке хотбара выбирает её — как тап на телефоне. Курсор в игре свободный,
## и ребёнок жмёт на вещь, которую хочет взять в лапу. true — клик наш.
func _hotbar_click(event: InputEvent) -> bool:
	if touch_on or not (event is InputEventMouseButton) or blocking():
		return false
	var mb: InputEventMouseButton = event
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	var slot: int = hotbar_slot_at(mb.position)
	if slot < 0:
		return false
	player.inv.selected = slot
	return true


## Ячейка хотбара под точкой экрана (−1 — мимо): идёт забег, герой жив.
func hotbar_slot_at(pos: Vector2) -> int:
	if hud == null or player == null or not is_instance_valid(player) or player.dead \
			or Game.state != Game.State.PLAYING or Game.editing:
		return -1
	for i in player.inv.hotbar_size:
		if hud.hotbar_slot_rect(i).has_point(pos):
			return i
	return -1


func toggle_inventory() -> void:
	if panel.visible:
		panel.close()
	else:
		if player:
			journal.close()
			schemes.close()
			storage.close()
			neuron.close()
			screen.close()
			sample.close()
			clockwork.close()
			panel.open(player)


## J: журнал поверх игры. Окно одно за раз: инвентарь при этом закрывается.
func toggle_journal() -> void:
	if Game.first_flight():
		panel.close()
		Game.mission.open_station("@journal")
		return
	if journal.visible:
		journal.close()
	elif hud == null or not hud.open_card_board():
		panel.close()
		schemes.close()
		journal.open()


## Журнал на странице «Мир» (E у таблички соседа): хроника мира — что тут было.
func open_world_page() -> void:
	if Game.first_flight():
		return
	panel.close()
	schemes.close()
	storage.close()
	neuron.close()
	screen.close()
	sample.close()
	clockwork.close()
	if not journal.visible:
		journal.open()
	journal.show_page(JournalPanel.PAGE_WORLD)


## Журнал на странице «Хозяйство» — по зову фармилки (колокольчик на мониторе, кнопка журнала
## со счётчиком на телефоне; ADR-016, § 5.2, этап В9а): список, кто зовёт и где он.
func open_farm_page() -> void:
	if Game.first_flight():
		return
	panel.close()
	schemes.close()
	storage.close()
	neuron.close()
	screen.close()
	sample.close()
	clockwork.close()
	if not journal.visible:
		journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)


## N: тетрадь схем (docs/logic.md). Окно одно за раз. page ≥ 0 — открыть на этой схеме.
func toggle_schemes(page: int = -1) -> void:
	if schemes.visible and page < 0:
		schemes.close()
		return
	panel.close()
	journal.close()
	storage.close()
	neuron.close()
	screen.close()
	sample.close()
	clockwork.close()
	schemes.open(page)


func open_chest(c: Chest) -> void:
	if player:
		journal.close()
		schemes.close()
		panel.open_chest(player, c)


## Окно склада (E у доски склада).
func open_storage() -> void:
	if player:
		panel.close()
		journal.close()
		schemes.close()
		neuron.close()
		screen.close()
		sample.close()
		clockwork.close()
		storage.open(player)


## Окно нейрона (E у нейрона): веса, порог и уроки. У экрана — его окно: буквы и точки.
func open_neuron(n) -> void:
	if player and n is LightScreen:
		panel.close()
		journal.close()
		schemes.close()
		storage.close()
		clockwork.close()
		sample.close()
		neuron.close()
		screen.open(player, n)
		return
	if player and n is Neuron:
		panel.close()
		journal.close()
		schemes.close()
		storage.close()
		clockwork.close()
		sample.close()
		neuron.open(player, n)


## Вещь заказа из списка (тап по ячейке ряда в окне ящика заказа, ADR-007): окно образца
## поверх окна ящика — оно остаётся открытым, выбор ставит заказ в нём.
func open_order_list(box: OrderBox, row: int) -> void:
	if player and panel.visible and panel.chest == box:
		sample.open_order(player, box, row)


## Окно образца (E у своего верстака или тележки): что делать мастеру, что возить тележке.
func open_sample(m) -> void:
	if player and m is Workplace and (m as Workplace).takes_sample():
		panel.close()
		journal.close()
		schemes.close()
		storage.close()
		neuron.close()
		screen.close()
		clockwork.close()
		sample.open(player, m)


## Окно пульта (E у пульта заводного котика): лента команд, пуск, стоп, на место.
func open_clockwork(c) -> void:
	if player and c is ClockworkConsole:
		panel.close()
		journal.close()
		schemes.close()
		storage.close()
		neuron.close()
		screen.close()
		sample.close()
		clockwork.open(player, c)


## Телескоп звездочёта (E у телескопа в обсерватории). false — то же нажатие E его закрыло.
## cabin — карта в кабине котолёта: тот же вид, говорит бортовой компьютер, а не Звёздочка.
func open_telescope(p, cabin: bool = false) -> bool:
	if p == null or telescope == null:
		return false
	panel.close()
	journal.close()
	schemes.close()
	storage.close()
	neuron.close()
	screen.close()
	sample.close()
	clockwork.close()
	return telescope.open(p, cabin)


# ------------------------------------------------------------------ КОРОТКИЙ ЩЕЛЧОК

## Кнопка мыши → кадр игры, когда её нажали, и шаг физики, который это нажатие увидел (−1 — ещё
## никакой).
var _clicks: Dictionary = {}
## Нажатие, которого ни один шаг физики не застал столько кадров игры (был открыт рюкзак,
## стояла пауза), пропадает: мир не щёлкает сам, когда окно закроют.
const CLICK_FRAMES: int = 2


## Запомнить нажатие мыши. Касание приходит сюда же «мышью» — у пальца свой путь.
func _note_click(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		_clicks[int((event as InputEventMouseButton).button_index)] = [Engine.get_process_frames(), -1]


## Кнопка мыши нажата — для мира: герой и редактор карты спрашивают раз в шаг физики. Щелчок
## короче шага (тачпад, игра подтормозила) кончается раньше, чем его увидят, и клик пропадал —
## такое нажатие держится ещё ровно один шаг.
func mouse_down(btn: int) -> bool:
	var down: bool = Input.is_mouse_button_pressed(btn)
	if not _clicks.has(btn):
		return down
	var click: Array = _clicks[btn]
	var step: int = Engine.get_physics_frames()
	if int(click[1]) < 0 and Engine.get_process_frames() - int(click[0]) <= CLICK_FRAMES:
		click[1] = step
	if int(click[1]) == step:
		return true
	_clicks.erase(btn)
	return down


## Открыто окно, которое забирает ввод у мира (инвентарь, журнал, склад, телескоп, чат или пауза).
func blocking() -> bool:
	if Game.net_world != null and Game.net_world.entering(): return true   # экран входа (#1516)
	if Game.first_flight() and Game.mission.opened != "": return true
	return panel.visible or journal.visible or pause.visible or (storage != null and storage.visible) \
			or (neuron != null and neuron.visible) or (screen != null and screen.visible) or (clockwork != null and clockwork.visible) \
			or (sample != null and sample.visible) or (chat != null and chat.visible) \
			or (telescope != null and telescope.visible) or (schemes != null and schemes.visible) \
			or (editor != null and editor.naming())


## Игрок пишет в чат или имя своей схемы: буквы и пробел — строке ввода, герой их не слышит
## (Player._key).
func typing() -> bool:
	return (chat != null and chat.visible) or (schemes != null and schemes.visible and schemes.renaming()) \
			or (editor != null and editor.naming()) or (screen != null and screen.visible)


## Чат по сети: T, Enter, кнопка «чат» на телефоне. Окно одно за раз. Чата нет (одиночная
## игра, выключен хозяином или в настройках) — строка, почему.
func toggle_chat() -> void:
	if chat.visible:
		chat.close()
		return
	var why: String = NetChat.closed_reason()
	if why != "":
		Game.notify(why, NetChat.C_NOTE)
		return
	panel.close()
	journal.close()
	schemes.close()
	storage.close()
	neuron.close()
	screen.close()
	sample.close()
	clockwork.close()
	chat.open()


## Пауза (#119): ESC и кнопка «меню» на телефоне. Открыт инвентарь или журнал — сначала их.
func toggle_pause() -> void:
	if pause.visible:
		pause.close()
	elif panel.visible or journal.visible or schemes.visible or chat.visible:
		panel.close()
		journal.close()
		schemes.close()
		chat.close()
	else:
		pause.open()


func _on_notification(text: String, color: Color) -> void:
	hud.notify(text, color, Game.last_note_icon)


func flash_damage() -> void:
	hud.damage_flash = 1.0
	hud.hurt_t = HUD.SHADOW_HIT_SEC


func flash_ring(world_pos: Vector2, color: Color) -> void:
	if world_fx:
		world_fx.spawn_ring(world_pos, color)


func spawn_chip(cell: Vector2i, color: Color) -> void:
	if world_fx:
		world_fx.spawn_chip(cell, color)


## Пар над клеткой, где остыла лава (World.lava_hiss).
func spawn_lava_steam(cell: Vector2i) -> void:
	if world_fx:
		world_fx.spawn_lava_steam(cell)


## Брызги в точке мира в сторону push (отскок от резины).
func spawn_burst(world_pos: Vector2, color: Color, push: Vector2) -> void:
	if world_fx:
		world_fx.spawn_burst(world_pos, color, push)


func spawn_slash(world_pos: Vector2) -> void:
	if world_fx:
		world_fx.spawn_slash(world_pos)


# ------------------------------------------------- СЕТЬ (ADR-002 § 4.2.3, MP-D #89)
## События обратной связи с хоста (NetCodec.Msg.EVENT; канал 0 — всем, 2 — лично):
## звук в точке (Sfx.play_at — тише с расстоянием), уведомление, эффект в мире, удар
## по своему герою. Обработчик ставит NetPlayers; свой герой — player (bind).
const NET_EVENT_LOG: int = 64
## Последние принятые события {type, pos, sound | text | kind и arg} — для сценариев mp_*.
var net_events: Array = []


func net_event(_sender: int, payload: PackedByteArray) -> void:
	var e: Dictionary = NetCodec.decode_event(payload)
	if e.is_empty():
		return
	var rec: Dictionary = {"type": int(e["type"]), "pos": e["pos"]}
	match int(e["type"]):
		NetCodec.Ev.SOUND:
			var id: String = NetCodec.sound_name(int(e["sound"]))
			rec["sound"] = id
			if id != "":
				Sfx.play_at(id, e["pos"], float(e["volume_db"]), float(e["pitch"]))
		NetCodec.Ev.NOTIFY:
			rec["text"] = Tr.shown(String(e["text"]))   # как её видит игрок: упакованную — разобранной
			rec["icon"] = int(e.get("icon", 0))
			Game.notify(String(e["text"]), e["color"], int(e.get("icon", 0)))
			Net.heard_notice(String(e["text"]))   # запрет входа: эта же причина останется в меню
		NetCodec.Ev.FX:
			rec["kind"] = int(e["kind"])
			rec["arg"] = int(e["arg"])
			if e.has("rocks"):
				rec["rocks"] = e["rocks"]
			NetPlayers.play_fx(int(e["kind"]), e["pos"], int(e["arg"]), e.get("rocks", PackedByteArray()))
		NetCodec.Ev.HIT:
			if player != null:
				player.net_on_hit(e["knock"], float(e["stun"]))
		NetCodec.Ev.FISH:
			rec["fish"] = int(e["fish"])
			Game.fish_local(int(e["fish"]), "", 0, "net")
		NetCodec.Ev.RENT:
			rec["gear"] = int(e["gear"])
			rec["sec"] = float(e["sec"])
			if player != null:
				player.net_rent(int(e["gear"]), float(e["sec"]))
		NetCodec.Ev.THREAD:
			# Нитка света (LightThreads): лепестки хост уже списал, нашивка — в своём профиле.
			rec["thread"] = int(e["thread"])
			if player != null:
				player.thread_granted(int(e["thread"]))
			else:
				Atelier.grant_light(int(e["thread"]))   # героя на сцене нет, а лепестки уже списаны: нитку не теряем
		NetCodec.Ev.ALBUM:
			# Запись в альбом профиля (книга рецептов, ADR-029): записывает сам владелец.
			rec["album"] = int(e["album"])
			rec["value"] = int(e["value"])
			if player != null:
				player.album_granted(int(e["album"]), int(e["value"]))
		NetCodec.Ev.TASKS:
			# Задачки заводного котика (ClockworkTasks): пуск считал хост, а решённое — в своём
			# профиле. Строки о задачках говорит это устройство: на своём языке и со своим счётом.
			rec["tasks"] = int(e["tasks"])
			for line in ClockworkTasks.note_keys(ClockworkTasks.keys_of(int(e["tasks"]))):
				Game.notify(String(line), ClockworkTasks.COLOR, IDs.I.CLOCKWORK)
	net_events.append(rec)
	if net_events.size() > NET_EVENT_LOG:
		net_events.pop_front()
