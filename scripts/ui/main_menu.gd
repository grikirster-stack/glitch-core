class_name MainMenu
extends Control
## Главный экран (ADR-002 § 4.6; MP-B, #87): название, живое превью героя тем же
## Avatar.draw, что в игре, ник с проверкой, параметры вида, «Одиночная игра»
## (сид, хардкор галочкой), «Продолжить» (#119: последний забег одним тапом) и
## «Загрузить» (#132: список сохранений — секция «ЗАГРУЗКА» в конце), сетевые экраны (MP-H, #93: «Создать игру», «Найти игру»,
## «Подключиться по IP», подключение, лобби — секция «СЕТЕВЫЕ ЭКРАНЫ» в конце),
## номер версии в углу. Релизная сборка спрашивает свою площадку о новой версии
## и показывает кнопку «Обновить», если та новее (#300, ADR-015).
##
## Показ: StartTree открывает scenes/menu.tscn, когда игру запустили без аргументов командной
## строки, — раньше, чем соберётся остальная игра (Late, docs/adr/0040-light-start.md); тесты и CI
## (--test, --scenario=, --mp-*, --script) стартуют мимо меню. Поэтому здесь нельзя упоминать
## классы игры (мир, постройки, окна): каждый потянул бы свою сборку к первому кадру. Кому нужна
## вся игра — ждёт whole_game(), её классы — Late.of(). За этим следит tools/boot_weight.py.
##
## Профиль (ник, uid, вид) меню держит в Net.local_profile — его шлёт рукопожатие,
## по нему main.gd красит своего героя. «Одиночная игра» кладёт выбор в
## Net.session = {mode: "single", seed (−1 — случайный), hardcore} и меняет сцену
## на main.tscn; main.gd превращает его в --seed= / --hardcore. Перезапуск (R после
## финала) берёт тот же выбор.
##
## Пока меню — текущая сцена, дерево на паузе (Game, Threat и мир не тикают,
## ночь в меню не наступает), а слой UI (HUD) скрыт; сам экран работает в паузе.
## Всё — обычные Control: тап по кнопке приходит кликом (эмуляция мыши из
## касаний включена), поле ввода на телефоне открывает экранную клавиатуру.
##
## Язык (docs/adr/0013-localization.md). Надпись кнопки или подписи, отданную как есть,
## движок переводит сам — и меняет при смене языка; ниже перечислены функции меню, которые
## кладут свой аргумент в такую надпись. Строку с подстановкой переводит tr() там, где её
## собирают.
# i18n: надписи _button make_label _net_page _edit _field_row:1 _setting_cell:3 _dim_note:1

const GAME_SCENE: String = "res://scenes/main.tscn"
## Название игры (отзыв: «раз всё так поменялось — придумать новое»; выбор — «Мур-Глитч»:
## планета Мурра и глюк её ядра). Так же зовутся проект (config/name) и папка данных на
## компьютере. Сохранения и профиль с рыбками и окрасами из папки с прежним именем игра
## переносит сама при первом запуске — DataMove (scripts/core/data_move.gd).
const GAME_TITLE: String = "Мур-Глитч"   # i18n: таблица
## Один тихий запрос при открытии меню (#300). Адрес официального репозитория.
const UPDATE_URL: String = UpdateCheck.RELEASES_URL
const UPDATE_HEADERS: PackedStringArray = ["User-Agent: glitch-core-update-check", "Accept: application/vnd.github+json"]
const UPDATE_TIMEOUT: float = 8.0
## Нажали «Обновить»: перед скачиванием спрашиваем ещё раз — вдруг вышла версия свежее.
## Ждём недолго: без ответа открываем ту, о которой уже знаем.
const UPDATE_RECHECK_TIMEOUT: float = 5.0
const VERSION_COLOR: Color = Color(0.55, 0.6, 0.7)
## Масштаб героя в превью.
const PREVIEW_SCALE: float = 6.0
## Высота площадки превью, px.
const STAGE_H: float = 180.0
## Превью поворачивается раз в столько секунд.
const TURN_EVERY: float = 2.0
## Высота кнопок, px при высоте экрана 720 — палец попадает (≈ 7 мм на телефоне).
const BUTTON_H: float = 52.0
## Высота главной кнопки «Играть», px.
const PLAY_H: float = 68.0
const COL_W: float = 360.0
const ACCENT: Color = Color(0.40, 0.95, 0.80)

## Откуда профиль (тесты подставляют временный путь до add_child).
## Пусто — default_path() в _ready: сцена меню грузится до флага сценария,
## и путь, взятый при разборе скрипта, указывал бы на профиль игрока (#160).
var profile_path: String = ""
var profile: Profile = null

var nick_edit: LineEdit
var nick_error_label: Label
var seed_edit: LineEdit
## «Хардкор» — кнопка-переключатель (крупнее галочки под палец).
var hardcore_box: Button
## «Ярмарка с соседями: да/нет» — правило нового мира (ADR-034): в одиночной и в «Создать игру».
var fair_box: Button
var host_fair_box: Button
## «100 %» (#159): размер интерфейса игры, в одной строке с «Глитч» и «Хотбар».
var ui_scale_button: Button
## «Хотбар: 6 / 10» (#161): в той же строке, что «Интерфейс».
var hotbar_button: Button
var single_button: Button
## Детское меню: «Играть» (следующая глава), подпись под ней, «Свободная игра»,
## «Вместе по сети», «Настройки».
var play_button: Button
var play_hint_label: Label
var free_button: Button
var together_button: Button
var settings_button: Button
## Глава, которую запустит «Играть» ("" — все пройдены: «Играть» ведёт в свободную игру).
var play_chapter: String = ""
## Телефонная вёрстка: −1 — определить (detect_compact), 0 — ПК, 1 — телефон. Тест задаёт
## до add_child.
var compact: int = -1
## Коэффициент меню на телефоне (_fit_menu); на ПК 1.
var menu_scale: float = 1.0
## Телефон: кнопка «Герой: ник» на главном экране и экран «Твой герой».
var hero_button: Button = null
var hero_preview: AvatarPreview = null
var _hero_page: VBoxContainer = null
var _hero_nick_box: VBoxContainer = null
var net_buttons: Array[Button] = []
## «Наши миры» (WorldList): кнопка на экране «Вместе по сети», карточки миров и их пробы.
var worlds_button: Button = null
var world_cards: Array[WorldCard] = []
var world_probes: Array[ServerProbe] = []
var _worlds_scroll: ScrollContainer = null
var _worlds_box: VBoxContainer = null
var worlds_note: Label = null
## Строка паспорта над карточками (Passport.line): штампов из скольких миров.
var worlds_passport: Label = null
var _worlds_timer: Timer = null
var status_label: Label
var version_label: Label
## Кнопка «Обновить до X»: видна, когда вышла версия новее (#300). На телефоне — крупная,
## под героем: по мелкой строке версии в углу палец не попадал.
var update_button: Button = null
## Куда ведёт «Обновить», в порядке попыток. Пусто — обновления нет.
var _update_targets: PackedStringArray = []
var update_tag: String = ""
## Ссылка, которую открыла кнопка в последний раз (без окна ссылку не открываем — тесты).
var update_opened: String = ""
var _update_busy: bool = false
var preview: AvatarPreview
## Подпись и стрелки каждой части вида (Profile.Look.COLOR..PACK).
var look_labels: Array[Label] = []
var look_arrows: Array[Button] = []
## Образец цвета скафандра рядом с его подписью.
var color_swatch: ColorRect = null
var random_button: Button

## Время до первого кадра меню, мс от запуска процесса (замер ADR § 5.3).
static var first_frame_ms: int = -1
## Когда началась сборка меню (_ready), мс от запуска процесса.
static var ready_ms: int = -1

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _paused_tree: bool = false
var _stars: PackedVector2Array = PackedVector2Array()


func _ready() -> void:
	var t_ready: int = Time.get_ticks_msec()
	_rng.randomize()
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if profile_path == "":
		profile_path = Profile.default_path()
	profile = Profile.load_or_create(profile_path)
	theme = make_theme()
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_title(tr(GAME_TITLE))
	_build()
	_start_update_check()  # #300
	_build_net_screens()   # MP-H (#93)
	refresh_continue()     # #119
	refresh_play()
	_refresh_look()
	_on_nick_changed(nick_edit.text)
	if compact == 1:
		get_viewport().size_changed.connect(_fit_menu)
		_fit_menu.call_deferred()
		# Страница выросла (в лавке появилась «Купить…», в лобби — игроки) — снова под экран.
		for k in screens:
			(screens[k] as Control).minimum_size_changed.connect(func() -> void:
				_fit_menu.call_deferred())
	# Меню — сцена целиком: игровые автозагрузки спят, HUD не виден.
	if get_parent() == get_tree().root:
		_paused_tree = true
		get_tree().paused = true
		_set_game_ui_visible(false)
		(continue_button if continue_button.visible else play_button).grab_focus()
		if first_frame_ms < 0:
			ready_ms = t_ready
			# Без рендера (--headless) frame_post_draw не приходит — берём первый кадр цикла.
			if DisplayServer.get_name() == "headless":
				get_tree().process_frame.connect(_report_first_frame, CONNECT_ONE_SHOT)
			else:
				RenderingServer.frame_post_draw.connect(_report_first_frame, CONNECT_ONE_SHOT)
	# Меню собрано заново после смены языка: туда же, где игрок был.
	if reopen_screen != "":
		var screen: String = reopen_screen
		reopen_screen = ""
		show_screen(screen)
		if screen == "settings" and language_button != null:
			language_button.grab_focus()


func _exit_tree() -> void:
	_unwire_net()   # MP-H (#93)
	_leave()


static func _report_first_frame() -> void:
	first_frame_ms = Time.get_ticks_msec()
	print("МЕНЮ: первый кадр через %d мс от запуска процесса (сборка меню и кадр — %d мс)"
			% [first_frame_ms, first_frame_ms - ready_ms])


# ------------------------------------------------------------------ ДЕЙСТВИЯ

## Уйти из меню в игру. Выбор session — в Net.session, дальше старт старым путём main.gd.
func _enter_game(session: Dictionary) -> void:
	if not await whole_game():
		return
	profile.save_to(profile_path)
	_publish_profile()
	Net.session = session
	_leave()
	get_tree().change_scene_to_file(GAME_SCENE)


## Накидка «Игра просыпается…» поверх всего меню; null — ждать нечего.
var wait_cover: ColorRect = null


## Дождаться всей игры: меню встаёт раньше, чем она догрузится (Late). Обычно ждать нечего — пока
## на меню смотрят, игра догружается сама, и ответ приходит сразу. Нажали раньше — меню накрыто,
## пока она не проснётся. false — игры уже ждёт прошлое нажатие.
func whole_game() -> bool:
	if Late.awake():
		return true
	if wait_cover != null:
		return false
	var focused: Control = get_viewport().gui_get_focus_owner()
	_cover_menu()
	Late.draw_less(Late.COVER_FPS)
	while not Late.awake():
		await get_tree().process_frame
	wait_cover.queue_free()
	wait_cover = null
	if is_instance_valid(focused):
		focused.grab_focus()
	return true


## Под накидкой ничего не нажать: щелчок остаётся на ней, фокус клавиатуры и геймпада — тоже.
func _cover_menu() -> void:
	wait_cover = ColorRect.new()
	wait_cover.color = Color(0.02, 0.03, 0.06, 0.85)
	wait_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(wait_cover)
	var words: Label = make_label("Игра просыпается…", 28, ACCENT)
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	wait_cover.add_child(words)
	# Точки прибавляются по одной: видно, что игра не зависла, а кадров хватает и четырёх в
	# секунду (Late.COVER_FPS). Место под них занято сразу, строка не ёрзает.
	words.text = words.text.replace("…", "...")
	words.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	var dots: Tween = words.create_tween().set_loops()
	for shown in range(words.text.length() - 3, words.text.length() + 1):
		dots.tween_callback(words.set_visible_characters.bind(shown))
		dots.tween_interval(1.0 / Late.COVER_FPS)
	wait_cover.focus_mode = Control.FOCUS_ALL
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		wait_cover.set_focus_neighbor(side, ^".")
	wait_cover.focus_next = ^"."
	wait_cover.focus_previous = ^"."
	wait_cover.grab_focus()


## «Одиночная игра»: номер мира, хардкор и ярмарка — с экрана.
func start_single() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	# Номер — суббота края дня (ADR-023, § 9): мир начнётся в краю недели, как мир дня того дня.
	var session: Dictionary = DailyWorld.krai_session(session_for(seed_edit.text, hardcore_box.button_pressed))
	session["fair"] = fair_box.button_pressed
	_enter_game(session)


## Сессия одиночной игры для main.gd (формат Net.session, MP-A).
## Сид: пусто — случайный (−1); целое ≥ 0 — как есть; другой текст — hash().
static func session_for(seed_text: String, hardcore: bool) -> Dictionary:
	var s: String = seed_text.strip_edges()
	var sd: int = -1
	if s != "":
		sd = int(s) if s.is_valid_int() and int(s) >= 0 else hash(s)
	return {"mode": "single", "seed": sd, "hardcore": hardcore}


## Вид на примерке (Shop): что видно в превью. В профиль уходит, только если
## всё в нём куплено или бесплатно; иначе под строками — «Купить за N рыбок».
var trial_look: int = -1
var wallet_label: Label = null
var buy_button: Button = null


func _shown_look() -> int:
	return trial_look if trial_look >= 0 else profile.look


func set_part(i: int, idx: int) -> void:
	var rg: Vector2i = Avatar.pick_range(i)
	var v: int = Profile.Look.with_part(_shown_look(), i, rg.x + posmod(idx - rg.x, rg.y - rg.x))
	trial_look = v
	if Shop.cost(Profile.read_owned(profile_path), v) == 0:
		profile.look = v
		profile.save_to(profile_path)
	_refresh_look()


func step_part(i: int, d: int) -> void:
	set_part(i, Avatar.resolve(_shown_look(), i) + d)


## Профиль — в Net.local_profile: его шлёт рукопожатие. Рисунок из ателье едет вместе с
## ником и видом — тот, что записан в профиле этого меню.
func _publish_profile() -> void:
	Net.local_profile = profile.to_net()
	Net.local_profile["chest"] = Atelier.encode(Atelier.read(profile_path))
	Net.local_profile["light"] = Atelier.read_light(profile_path)   # нитки света на рисунке
	Net.local_profile["shine"] = Atelier.read_shine(profile_path)   # блестящие нитки на нём
	Net.local_profile["crew"] = Atelier.encode(Atelier.crew_cells(profile_path))   # наряд работникам
	Net.local_profile["hat"] = Atelier.encode_hat(Atelier.read_hat(profile_path))   # шапка (ADR-010, А4)


## «Случайно» — котик из того, что уже есть (купленное и бесплатное).
func randomize_look() -> void:
	var owned: PackedStringArray = Profile.read_owned(profile_path)
	var v: int = Profile.DEFAULT_LOOK
	for k in 60:
		var cand: int = Avatar.random_cat_look(_rng)
		if Shop.cost(owned, cand) == 0:
			v = cand
			break
	profile.look = v
	trial_look = v
	profile.save_to(profile_path)
	_refresh_look()


## Купить всё недостающее в примеряемом виде (рыбки из профиля).
func buy_look() -> void:
	var v: int = _shown_look()
	if Shop.buy(v, profile_path) <= 0:
		return
	profile.look = v
	profile.save_to(profile_path)
	_refresh_look()


func _on_nick_changed(text: String) -> void:
	var err: String = Net.nick_error(text)
	nick_error_label.text = (tr("Ник: ") + err) if err != "" else ""
	if hero_button != null:
		hero_button.text = tr("Герой: %s") % (text.strip_edges() if err == "" else tr("имя?"))
		if err != "":
			play_hint_label.text = "Имя не подходит — нажми «Герой» и поправь."
		else:
			refresh_play()
	single_button.disabled = err != ""
	if daily_button != null:
		daily_button.disabled = err != ""   # ADR-023
	campaign_button.disabled = err != ""   # ADR-004
	play_button.disabled = err != ""
	free_button.disabled = err != ""
	together_button.disabled = err != ""
	for b in net_buttons:
		b.disabled = err != ""
	if worlds_button != null:
		worlds_button.disabled = err != ""
	_refresh_load_buttons()   # #132
	if err == "" and text.strip_edges() != profile.nick:
		profile.nick = text.strip_edges()
		profile.save_to(profile_path)
		_publish_profile()


func _leave() -> void:
	if not _paused_tree:
		return
	_paused_tree = false
	get_tree().paused = false
	_set_game_ui_visible(true)


## Слой UI (HUD, инвентарь, журнал) — автозагрузка; в меню его не видно.
func _set_game_ui_visible(v: bool) -> void:
	var ui: Node = get_tree().root.get_node_or_null("UI")
	if ui is CanvasLayer:
		(ui as CanvasLayer).visible = v


func _refresh_look() -> void:
	var look: int = _shown_look()
	var owned: PackedStringArray = Profile.read_owned(profile_path)
	for i in Profile.Look.PARTS:
		var idx: int = Avatar.resolve(look, i)
		var rg: Vector2i = Avatar.pick_range(i)
		var n: int = rg.y - rg.x
		var nm: String = Avatar.part_name(look, i, idx)
		if not Shop.owns(owned, look, i, idx):
			nm += tr(" · %d рыбок") % Shop.price(look, i, idx)
		look_labels[i].text = nm if n <= 1 else "%s  %d/%d" % [nm, idx - rg.x + 1, n]
		look_arrows[i * 2].disabled = n <= 1
		look_arrows[i * 2 + 1].disabled = n <= 1
	if color_swatch != null:
		color_swatch.color = Avatar.swatch_color(look)
	var fish: int = Profile.read_fish(profile_path)
	var need: int = Shop.cost(owned, look)
	if wallet_label != null:
		wallet_label.text = tr("Рыбки: %d — за задания котиков, птиц и ночи") % fish
	if buy_button != null:
		buy_button.visible = need > 0
		buy_button.disabled = need > fish
		buy_button.text = tr("Купить за %d рыбок") % need if need <= fish \
				else tr("Нужно %d рыбок (есть %d)") % [need, fish]
	preview.look = look
	if hero_preview != null:
		hero_preview.look = look
	_refresh_stitch()
	_publish_profile()


# ------------------------------------------------------------------ ВЁРСТКА


func _build() -> void:
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	center.add_child(page)
	_center = center
	main_page = page

	if compact < 0:
		compact = 1 if detect_compact() else 0
	var title: Label = make_label(tr(GAME_TITLE).to_upper(), 48, ACCENT)   # i18n: регистр — название латиницей одно на все языки: «MUR-GLITCH»
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(title)
	if compact == 0:
		var sub: Label = make_label("Мурра — планета котиков. Копай, строй и помогай Мурграду!", 18,
				Color(0.75, 0.82, 0.92))
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		page.add_child(sub)
		# Ушки котика в превью выше сцены — отступ, чтобы не налезали на подпись.
		var gap: Control = Control.new()
		gap.custom_minimum_size = Vector2(0, 26)
		page.add_child(gap)

	var cols: HBoxContainer = HBoxContainer.new()
	cols.add_theme_constant_override("separation", 64)
	cols.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_child(cols)

	# --- Левая колонка: превью и вид.
	var left: VBoxContainer = VBoxContainer.new()
	left.custom_minimum_size = Vector2(COL_W, 0)
	left.add_theme_constant_override("separation", 8)
	cols.add_child(left)
	var stage: Control = Control.new()
	stage.custom_minimum_size = Vector2(COL_W, STAGE_H)
	left.add_child(stage)
	preview = AvatarPreview.new()
	preview.scale = Vector2(PREVIEW_SCALE, PREVIEW_SCALE)
	preview.position = Vector2(COL_W * 0.5, STAGE_H - Avatar.SIZE.y * 0.5 * PREVIEW_SCALE - 12.0)
	stage.add_child(preview)
	# Телефон: имя и вид — на своём экране «Твой герой», здесь — герой и кнопка к нему.
	var look_box: VBoxContainer = left
	if compact == 1:
		hero_button = _button("")
		hero_button.pressed.connect(show_screen.bind("hero"))
		left.add_child(hero_button)
		left.add_child(_make_update_button())   # под героем место свободно и палец достаёт
		look_box = _build_hero_page()
	# Над строками вида — две кнопки в ряд: случайный котик и свой рисунок (ателье, ADR-010).
	# Отдельной строки ателье не занимает: под видом ещё встаёт «Купить…», и на экране
	# 720 рядов страница иначе не помещается.
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	random_button = _button("Случайно")
	random_button.tooltip_text = "Случайный вид котика из того, что уже есть"
	random_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	random_button.pressed.connect(randomize_look)
	head.add_child(random_button)
	atelier_button = _button("Свой рисунок")
	atelier_button.tooltip_text = "Ателье: вышей рисунок на грудке котика — одна нитка на клетку"
	atelier_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atelier_button.pressed.connect(show_atelier)
	head.add_child(atelier_button)
	look_box.add_child(head)
	for i in Profile.Look.PARTS:
		look_box.add_child(_look_row(i))
	# Котячья лавка (Shop): кошелёк рыбок и покупка того, что примеряешь.
	wallet_label = make_label("", 16, Color(1.0, 0.85, 0.55))
	look_box.add_child(wallet_label)
	buy_button = _button("")
	buy_button.pressed.connect(buy_look)
	buy_button.visible = false
	look_box.add_child(buy_button)

	# --- Правая колонка (детское меню): ник, одна большая «Играть» — следующая глава,
	# «Продолжить» свой мир, «Главы» и «Свободная игра», «Вместе» и «Настройки», «Выход».
	# Сид, хардкор, хотбар, глитч и масштаб — на своих экранах, не на первом (kid-friendly).
	var right: VBoxContainer = VBoxContainer.new()
	right.custom_minimum_size = Vector2(COL_W, 0)
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)
	var nick_box: VBoxContainer = _hero_nick_box if compact == 1 else right
	nick_box.add_child(make_label("Как тебя зовут?", 20, ACCENT))
	nick_edit = LineEdit.new()
	nick_edit.text = profile.nick
	nick_edit.max_length = Net.NICK_MAX + 8
	nick_edit.placeholder_text = "Имя: от 2 до 16 букв"
	nick_edit.custom_minimum_size = Vector2(0, BUTTON_H)
	nick_edit.text_changed.connect(_on_nick_changed)
	nick_box.add_child(nick_edit)
	nick_error_label = make_label("", 14, Color(1.0, 0.55, 0.45))
	nick_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nick_error_label.custom_minimum_size = Vector2(COL_W, 18)
	nick_box.add_child(nick_error_label)

	# Главная кнопка: следующая непройденная глава одним тапом.
	play_button = _button("")
	play_button.custom_minimum_size = Vector2(0, PLAY_H)
	play_button.add_theme_font_size_override("font_size", 24)
	_style_primary(play_button)
	play_button.pressed.connect(play_next)
	right.add_child(play_button)
	play_hint_label = make_label("", 15, DIM_COLOR)
	play_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	play_hint_label.custom_minimum_size = Vector2(COL_W, 0)
	right.add_child(play_hint_label)

	continue_button = _button("Продолжить")   # #119: последний забег; нечего продолжать — кнопки нет
	continue_button.pressed.connect(continue_run)
	continue_button.visible = false
	right.add_child(continue_button)

	var pick_row: HBoxContainer = HBoxContainer.new()
	pick_row.add_theme_constant_override("separation", 10)
	right.add_child(pick_row)
	campaign_button = _button("Главы")   # ADR-004: список глав на готовой базе
	campaign_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	campaign_button.pressed.connect(show_campaign)
	pick_row.add_child(campaign_button)
	free_button = _button("Свободная игра")
	free_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	free_button.pressed.connect(show_free)
	pick_row.add_child(free_button)
	var more_row: HBoxContainer = HBoxContainer.new()
	more_row.add_theme_constant_override("separation", 10)
	right.add_child(more_row)
	together_button = _button("Вместе по сети")
	together_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	together_button.pressed.connect(show_together)
	more_row.add_child(together_button)
	settings_button = _button("Настройки")
	settings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_button.pressed.connect(show_screen.bind("settings"))
	more_row.add_child(settings_button)
	var quit_b: Button = _button("Выход")
	quit_b.pressed.connect(func() -> void: get_tree().quit())
	var sharing_row := HBoxContainer.new()
	sharing_row.add_theme_constant_override("separation", 10)
	right.add_child(sharing_row)
	var receive_copy: Button = _button(tr("Принять от друга"))
	receive_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	receive_copy.pressed.connect(_receive_friend_copy)
	sharing_row.add_child(receive_copy)
	sharing_row.add_child(quit_b)
	status_label = make_label("", 15, Color(1.0, 0.85, 0.5))
	status_label.custom_minimum_size = Vector2(COL_W, 22)
	right.add_child(status_label)

	var version_row: HBoxContainer = HBoxContainer.new()
	version_row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version_row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	version_row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	version_row.offset_right = -16
	version_row.offset_bottom = -10
	version_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(version_row)
	if update_button == null:
		version_row.add_theme_constant_override("separation", 12)
		version_row.add_child(_make_update_button())   # ПК: кнопка в углу, рядом со строкой версии
	# «Об игре» — у строки версии: там версия, движок и лицензии (ADR-017 § 3.6).
	about_button = Button.new()
	about_button.text = "Об игре"
	about_button.flat = true
	about_button.focus_mode = Control.FOCUS_NONE
	about_button.custom_minimum_size = Vector2(0, ABOUT_LINK_H)
	about_button.size_flags_vertical = Control.SIZE_SHRINK_END
	about_button.add_theme_font_size_override("font_size", 15)
	about_button.add_theme_color_override("font_color", VERSION_COLOR.lightened(0.25))
	about_button.add_theme_color_override("font_hover_color", Color(0.9, 0.93, 1.0))
	about_button.pressed.connect(show_screen.bind("about"))
	version_row.add_child(about_button)
	version_label = make_label(tr("версия %s") % Profile.build_version(), 14, VERSION_COLOR)
	version_label.size_flags_vertical = Control.SIZE_SHRINK_END
	version_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	version_row.add_child(version_label)


## Кнопка обновления: спрятана, пока не нашлась версия новее.
func _make_update_button() -> Button:
	update_button = _button("")
	var normal: StyleBoxFlat = _box(Color(0.42, 0.29, 0.08, 0.97), Color(1.0, 0.8, 0.4))
	var hover: StyleBoxFlat = _box(Color(0.52, 0.36, 0.10, 1.0), Color(1, 1, 1))
	var pressed: StyleBoxFlat = _box(Color(0.32, 0.22, 0.06, 1.0), Color(1.0, 0.8, 0.4))
	update_button.add_theme_stylebox_override("normal", normal)
	update_button.add_theme_stylebox_override("hover", hover)
	update_button.add_theme_stylebox_override("pressed", pressed)
	update_button.add_theme_stylebox_override("disabled", pressed)
	update_button.add_theme_color_override("font_color", Color(1, 1, 1))
	update_button.add_theme_color_override("font_disabled_color", Color(1.0, 0.9, 0.7))
	update_button.focus_mode = Control.FOCUS_NONE
	update_button.visible = false
	update_button.pressed.connect(_open_update)
	return update_button


## Релизная сборка с окном: один запрос. Headless, «dev» и ошибка — строка как была.
func _start_update_check() -> void:
	if TestEnv.active() or not UpdateCheck.should_check(Profile.build_version(), DisplayServer.get_name() == "headless"):
		return
	var req: HTTPRequest = HTTPRequest.new()
	req.timeout = UPDATE_TIMEOUT
	req.request_completed.connect(_on_update_completed)
	add_child(req)
	req.request(update_source(), UPDATE_HEADERS, HTTPClient.METHOD_GET)


## Где спрашивать про новую версию. Сборка с GitHub — у релизов GitHub. Сборка для магазина
## (Store) — у файла стабильного канала: в нём версия, которая лежит в магазинах
## (docs/adr/0015-release-channels.md), а не каждый свежий релиз.
static func update_source() -> String:
	return UpdateCheck.CHANNEL_URL if Store.is_store() else UPDATE_URL


## Ответ на вопрос о версии → {tag, html_url, files} или {}. В сборке для магазина ссылки
## ведут в него: html_url — страница игры в браузере, файлы с GitHub не предлагаются.
static func update_found(body: String) -> Dictionary:
	if not Store.is_store():
		return UpdateCheck.parse_release(body)
	var channel: Dictionary = UpdateCheck.parse_channel(body)
	var links: PackedStringArray = Store.links()
	if channel.is_empty() or links.size() < 2:
		return {}
	return {"tag": String(channel["tag"]), "html_url": links[1], "files": {}}


func _on_update_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		return
	var text: String = body.get_string_from_utf8()
	channel_worlds(text)
	var found: Dictionary = update_found(text)
	if found.is_empty() or not UpdateCheck.is_newer(Profile.build_version(), str(found["tag"])):
		return
	_apply_update(found)


## Сборка для магазина: тот же ответ — файл канала — называет миры и их адреса (ADR-015,
## этап В4). Сменился туннель — «Наши миры» узнают новый адрес без новой сборки. true —
## список миров меню изменился. Сборка с GitHub файл канала не читает: её список — в ней.
func channel_worlds(body: String) -> bool:
	if not Store.is_store():
		return false
	var channel: Dictionary = UpdateCheck.parse_channel(body)
	if channel.is_empty() or not WorldList.set_channel(channel["worlds"]):
		return false
	if _worlds_box != null:
		_refill_world_cards()
	return true


## На Android пробуем сначала приложение магазина; вне Android — только его веб-страницу.
## Сборка с GitHub ведёт прямо к файлу своей системы (OS.get_name()), а нет его — на страницу
## релиза: она по-английски, и нужный файл там под «Assets».
static func update_targets(found: Dictionary, system: String) -> PackedStringArray:
	var store_links: PackedStringArray = Store.links()
	if store_links.size() >= 2:
		return store_links if system == "Android" else PackedStringArray([store_links[1]])
	var files: Dictionary = found.get("files", {})
	var link: String = String(files.get(system, found.get("html_url", "")))
	return PackedStringArray([link]) if link != "" else PackedStringArray()


## Найденная версия: появляется кнопка «Обновить до X».
func _apply_update(found: Dictionary) -> void:
	var tag: String = str(found.get("tag", ""))
	if tag == "" or str(found.get("html_url", "")) == "":
		return
	update_tag = tag
	_update_targets = update_targets(found, OS.get_name())
	version_label.text = tr("версия %s · вышла %s") % [Profile.build_version(), tag]
	_refresh_update_button()


func _refresh_update_button() -> void:
	if update_button == null:
		return
	update_button.visible = _update_in_corner()
	update_button.disabled = _update_busy
	update_button.text = tr("Проверяю версию…") if _update_busy else tr("Обновить до %s") % update_tag
	if compact == 1:
		_fit_menu.call_deferred()   # кнопка появилась — страница могла подрасти


## На экране «Новая версия» есть своя «Скачать ещё раз»: вторая такая же кнопка только сбивает.
func _update_in_corner() -> bool:
	return not _update_targets.is_empty() and current_screen != "update"


## «Обновить»: меню могло простоять открытым долго — сначала спрашиваем, не вышла ли версия
## ещё свежее, и качаем самую новую. Нет ответа — ту, о которой знаем.
func _open_update() -> void:
	if _update_targets.is_empty() or _update_busy:
		return
	if TestEnv.active() or not UpdateCheck.should_check(Profile.build_version(), DisplayServer.get_name() == "headless"):
		_launch_update()
		return
	_update_busy = true
	_refresh_update_button()
	var req: HTTPRequest = HTTPRequest.new()
	req.timeout = UPDATE_RECHECK_TIMEOUT
	req.request_completed.connect(_on_recheck_completed.bind(req))
	add_child(req)
	if req.request(update_source(), UPDATE_HEADERS, HTTPClient.METHOD_GET) != OK:
		_on_recheck_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray(), req)


func _on_recheck_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray,
		req: HTTPRequest = null) -> void:
	if req != null and is_instance_valid(req):
		req.queue_free()
	_update_busy = false
	if result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300:
		var found: Dictionary = update_found(body.get_string_from_utf8())
		# Свежее той, на которую звала кнопка, — берём её.
		if not found.is_empty() and UpdateCheck.is_newer(update_tag, str(found["tag"])):
			_apply_update(found)
	_refresh_update_button()
	_launch_update()


## Отказ открыть приложение магазина ведёт только на веб-страницу того же магазина.
## Возвращает последний испробованный адрес; opener позволяет проверить отказ без ОС.
static func open_update_targets(targets: PackedStringArray, opener: Callable) -> String:
	var last: String = ""
	for target in targets:
		last = target
		if opener.call(target) == OK:
			break
	return last


func _launch_update() -> void:
	if _update_targets.is_empty():
		return
	update_opened = _update_targets[0]
	if links_outside():
		update_opened = open_update_targets(_update_targets, _open_external_link)
	var system: String = UpdateCheck.system_of(update_opened)
	# Из лобби не уводим: там уже собирается игра с другом, а файл и так качается.
	if system != "" and not current_screen in ["connecting", "lobby"]:
		show_update_steps(system)


## Что делать со скачанным файлом, по шагам. Архив сам себя не ставит: 27.12.2026 новая версия так и
## осталась лежать в «Загрузках» нераспакованной, а рядом ждала старая папка с игрой.
static func update_steps(system: String) -> PackedStringArray:
	var steps: PackedStringArray = PackedStringArray([
		Tr.s("Новая игра уже качается в браузере. Подожди, пока докачается."),
	])
	if system == "Android":
		steps.append(Tr.s("Открой скачанный файл и нажми «Обновить» или «Установить». Твои миры и котик останутся."))
		return steps
	if system == "Windows":
		steps.append(Tr.s("Открой скачанный архив, нажми «Извлечь все» и в новой папке запусти glitch-core.exe."))
	else:
		steps.append(Tr.s("Распакуй скачанный архив и в новой папке запусти glitch-core.x86_64."))
	steps.append(Tr.s("Старую игру закрой и больше не открывай. Твои миры и котик останутся: они лежат отдельно."))
	return steps


## Экран «Новая версия»: файл уже качается в браузере, здесь — что с ним сделать. Собирается по
## нажатию: пока меню строится, он никому не нужен, а версия в заголовке могла смениться.
func show_update_steps(system: String) -> void:
	if screens.has("update"):
		var before: Control = screens["update"]
		before.hide()   # уберётся в конце кадра, а страницы стоят на одном месте
		before.queue_free()
	var page: VBoxContainer = _net_page(tr("Новая версия %s") % update_tag)
	screens["update"] = page
	var steps: PackedStringArray = update_steps(system)
	for i in steps.size():
		_page_line(page, "%d. %s" % [i + 1, steps[i]])
	var again: Button = _button("Скачать ещё раз")
	again.pressed.connect(func() -> void:
		again.disabled = true   # до ответа о версии: страница потом соберётся заново
		_open_update())
	var row: Array = [_back_button(), again]
	if system == "Android":
		_dim_note(page, "Не получается — позови взрослого.")
	else:
		# Удалять папки ребёнка одного не зовём, а пока старая игра открыта, её папку и не удалить.
		_dim_note(page, "Не получается — позови взрослого. Вместе удалите и папку старой игры.")
		var quit_b: Button = _button("Выход")
		_style_primary(quit_b)
		quit_b.pressed.connect(func() -> void: get_tree().quit())
		row.append(quit_b)
	_buttons_row(page, row)
	show_screen("update")


func _refresh_ui_scale_button() -> void:
	# TRANSLATORS: проценты — как пишут на языке: «100 %», «100%», по-турецки «%100»
	ui_scale_button.text = tr("Размер надписей: %d %%") % roundi(UI.ui_scale * 100.0)


func _refresh_hotbar_button() -> void:
	hotbar_button.text = tr("Ячеек в хотбаре: %d") % _hotbar_now()


# ------------------------------------------------------------------ ДЕТСКОЕ МЕНЮ
## Первый экран — одна большая «Играть»: следующая непройденная глава. Остальное —
## на своих экранах: «Свободная игра» (номер мира, одна жизнь, новый мир, загрузить),
## «Вместе по сети» (создать, найти, по IP), «Настройки» (надписи, хотбар, глитч).

## Телефон (§ 8.3): сенсорный экран, флаг --touch или крупный «Размер надписей». Тогда меню
## растёт под экран (_fit_menu), а имя и вид героя — на своём экране «Твой герой».
static func detect_compact() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.get_cmdline_user_args().has("--touch") \
			or UI.ui_scale >= 1.5


## Экран «Твой герой» (только на телефоне): большое превью, имя, вид. Возвращает
## колонку, куда _build допишет строки вида; имя ляжет в _hero_nick_box сверху.
func _build_hero_page() -> VBoxContainer:
	var page: VBoxContainer = _net_page("Твой герой")
	page.custom_minimum_size = Vector2(0, 0)
	_hero_page = page
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	page.add_child(row)
	# Слева — котик и «Готово» под ним: строки вида и лавка справа растут вниз, а кнопка
	# выхода всегда на виду (на телефоне она уезжала за край экрана).
	var left: VBoxContainer = VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	row.add_child(left)
	var stage: Control = Control.new()
	stage.custom_minimum_size = Vector2(220, 260)
	left.add_child(stage)
	hero_preview = AvatarPreview.new()
	hero_preview.scale = Vector2(PREVIEW_SCALE * 1.3, PREVIEW_SCALE * 1.3)
	hero_preview.position = Vector2(110, 250 - Avatar.SIZE.y * 0.5 * PREVIEW_SCALE * 1.3)
	stage.add_child(hero_preview)
	var content: VBoxContainer = VBoxContainer.new()
	content.custom_minimum_size = Vector2(COL_W, 0)
	content.add_theme_constant_override("separation", 8)
	row.add_child(content)
	_hero_nick_box = VBoxContainer.new()
	_hero_nick_box.add_theme_constant_override("separation", 6)
	content.add_child(_hero_nick_box)
	var done: Button = _button("Готово")
	_style_primary(done)
	done.custom_minimum_size = Vector2(220, BUTTON_H)
	done.pressed.connect(hero_done)
	left.add_child(done)
	return content


# ------------------------------------------------------------------ АТЕЛЬЕ (ADR-010)
## Свой рисунок на грудке котика: холст по клеткам и палитра (AtelierEditor), справа — котик
## в этом рисунке, счёт ниток, катушка за рыбки и «Распороть всё». Рисунок и катушки живут в
## профиле; что и сколько стоит — Atelier.

var atelier_button: Button
var atelier_editor: AtelierEditor
var atelier_preview: AvatarPreview
var atelier_threads_label: Label
var atelier_fish_label: Label
## Нитки света (LightThreads): сколько их у котика и откуда они берутся. Сами нитки —
## в профиле ([atelier] light); экран читает их, когда открывается.
var atelier_light_label: Label
var atelier_light: int = 0
var atelier_buy_button: Button
var atelier_clear_button: Button
var atelier_note_label: Label
## «Распороть всё» нажали один раз: второе нажатие распарывает.
var atelier_clear_armed: bool = false
## Ширина колонки с котиком и кнопками на экране ателье: под самую длинную подпись катушки.
const ATELIER_SIDE_W: float = 340.0
## Высота слов ателье под колонкой: три строки шрифта 15.
const ATELIER_NOTE_H: float = 72.0
## Подпись кнопки схемы, пока схема не выбрана.
const GUIDE_OFFER: String = "Вышить по схеме"   # i18n: таблица
## Схема для вышивки на холсте: номер в Atelier.GUIDES, −1 — без схемы. Вышивают шапку — номер в
## Atelier.HAT_GUIDES.
var atelier_guide_button: Button
var atelier_guide: int = -1
## Шапка (ADR-010, А4, § 7д): кнопка на сцене с котиком, под блёсткой, — какой холст на экране.
## Шапку вышивают — кнопка в цвете акцента. Подпись экрана говорит, что вышивают.
var atelier_hat_button: Button
var atelier_intro_label: Label
## Схемы, которые листает кнопка: свои схемы ателье и наряды мира, открытые показом в Мурграде
## (Atelier.menu_guides; ADR-010, А5). Читаются, когда экран открывается.
var atelier_guides: Array = Atelier.GUIDES
## «Спасибо» жителей Мурграда за показы (FashionShow.thanks) — счёт модельера; читается, когда
## экран открывается, и стоит в строке слов ателье, когда сказать больше нечего.
var atelier_thanks: int = 0
## Наряды про запас (ADR-010, А3б; #1335): кнопки «1 · 2 · 3» на сцене с котиком, справа от
## него, — колонка от них не растёт. Открытый наряд — надеть; «+» — следующий за рыбки: первое
## нажатие называет цену, второе покупает. Подпись под кнопками — какой наряд на котике.
const OUTFIT_BTN: float = 40.0
const OUTFIT_GAP: float = 6.0
var atelier_outfit_buttons: Array[Button] = []
var atelier_outfit_label: Label
## «+» нажали один раз: второе нажатие покупает наряд.
var atelier_outfit_armed: bool = false
## Наряд хозяйства (ADR-010, А4; #1350): кнопка под нарядами — какой из них вышит на фартуках
## работников и поднят флагом над копилками. Нажатие — следующий по кругу: нет → 1 → … → нет.
var atelier_crew_button: Button
## Выбор из профиля (Atelier.crew): 0 — фартуки простые, флагов нет.
var atelier_crew: int = 0
## Блестящие нитки (ADR-010, А3б, § 7б; #1340): кнопка с блёсткой на сцене с котиком, слева от
## него (справа — наряды). Она про цвет, выбранный на палитре: первое нажатие называет его нитку,
## цвета и цену, второе покупает. Подпись под кнопкой — сколько ниток у котика.
var atelier_shine_button: Button
var atelier_shine_label: Label
## Блестящие нитки котика (маска Atelier.shine_bit): с ними котики в превью рисуются с блеском.
var atelier_shine: int = 0
## Блёстку нажали один раз про нитку atelier_shine_armed — второе нажатие её покупает. Слова о
## нитке — atelier_shine_note, про какую нитку — atelier_shine_noted: выбрали цвет с другой ниткой
## или в ателье сделали что-то ещё — вопрос снят, а слова, если они ещё на экране, убраны.
var atelier_shine_armed: int = 0
var atelier_shine_note: String = ""
var atelier_shine_noted: int = -1
## Значок блёстки и ширина подписи под ней: подпись не заходит на котика.
const SHINE_ICON: Color = Color("#FFE07A")
const SHINE_LABEL_W: float = 118.0
## Подпись экрана ателье: что вышивают — рисунок на грудке или шапку (ADR-010, А4).
const ATELIER_INTRO: String = "Вышей свой рисунок на грудке котика. Одна нитка — одна клетка. Перекрасить клетку — даром, распороть — нитка вернётся."   # i18n: таблица
const ATELIER_INTRO_HAT: String = "Вышей шапку котику. Одна нитка — одна клетка. Перекрасить клетку — даром, распороть — нитка вернётся."   # i18n: таблица


func _build_atelier_screen() -> void:
	var page: VBoxContainer = _net_page("Ателье")
	screens["atelier"] = page
	atelier_intro_label = _dim_note(page, ATELIER_INTRO)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_child(row)
	atelier_editor = AtelierEditor.new()
	atelier_editor.touch = compact == 1
	atelier_editor.changed.connect(refresh_atelier)
	row.add_child(atelier_editor)
	# Колонка с котиком — одной ширины при любой подписи кнопки катушки: страница не
	# «дышит», когда цена и рыбки меняются.
	var side: VBoxContainer = VBoxContainer.new()
	side.custom_minimum_size = Vector2(ATELIER_SIDE_W, 0)
	side.add_theme_constant_override("separation", 8)
	row.add_child(side)
	# Котик в рисунке: сцена выше котика с ушками, чтобы он не лез на подпись экрана.
	var cat_scale: float = PREVIEW_SCALE * 0.7
	var stage: Control = Control.new()
	stage.custom_minimum_size = Vector2(ATELIER_SIDE_W, (Avatar.SIZE.y + 6.0) * cat_scale + 16.0)
	side.add_child(stage)
	atelier_preview = AvatarPreview.new()
	atelier_preview.still = true
	atelier_preview.scale = Vector2(cat_scale, cat_scale)
	atelier_preview.position = Vector2(ATELIER_SIDE_W * 0.5,
			stage.custom_minimum_size.y - 4.0 - Avatar.SIZE.y * 0.5 * cat_scale)
	stage.add_child(atelier_preview)
	# Наряды: ряд кнопок в правом верхнем углу сцены, подпись — под ним.
	var row_w: float = float(Atelier.OUTFITS) * OUTFIT_BTN + float(Atelier.OUTFITS - 1) * OUTFIT_GAP
	for k in Atelier.OUTFITS:
		var ob: Button = _button(str(k + 1))
		ob.custom_minimum_size = Vector2(OUTFIT_BTN, OUTFIT_BTN)
		ob.add_theme_font_size_override("font_size", 18)
		ob.position = Vector2(ATELIER_SIDE_W - row_w + float(k) * (OUTFIT_BTN + OUTFIT_GAP), 0.0)
		ob.size = Vector2(OUTFIT_BTN, OUTFIT_BTN)
		ob.pressed.connect(atelier_outfit.bind(k))
		stage.add_child(ob)
		atelier_outfit_buttons.append(ob)
	atelier_outfit_label = make_label("", 15, Color(0.75, 0.82, 0.95))
	atelier_outfit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	atelier_outfit_label.position = Vector2(ATELIER_SIDE_W - row_w - 8.0, OUTFIT_BTN + 4.0)
	atelier_outfit_label.size = Vector2(row_w + 16.0, 22.0)
	stage.add_child(atelier_outfit_label)
	# Наряд хозяйства: кнопка под подписью нарядов, той же ширины, что их ряд.
	atelier_crew_button = _button("")
	atelier_crew_button.custom_minimum_size = Vector2.ZERO
	atelier_crew_button.clip_text = true
	atelier_crew_button.add_theme_font_size_override("font_size", UI.FONT["small"])
	atelier_crew_button.position = Vector2(ATELIER_SIDE_W - row_w, OUTFIT_BTN + 30.0)
	atelier_crew_button.size = Vector2(row_w, 30.0)
	atelier_crew_button.tooltip_text = "Наряд хозяйства: вышивка на фартуках работников и флаг над копилкой"
	atelier_crew_button.pressed.connect(atelier_crew_press)
	stage.add_child(atelier_crew_button)
	# Блестящие нитки: кнопка с блёсткой в левом верхнем углу сцены, подпись — под ней.
	atelier_shine_button = _button("")
	atelier_shine_button.custom_minimum_size = Vector2(OUTFIT_BTN, OUTFIT_BTN)
	atelier_shine_button.position = Vector2.ZERO
	atelier_shine_button.size = Vector2(OUTFIT_BTN, OUTFIT_BTN)
	atelier_shine_button.pressed.connect(atelier_shine_press)
	var icon: ShineIcon = ShineIcon.new()
	icon.tint = SHINE_ICON
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	atelier_shine_button.add_child(icon)
	stage.add_child(atelier_shine_button)
	atelier_shine_label = make_label("", 15, Color(1.0, 0.9, 0.6))
	atelier_shine_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	atelier_shine_label.position = Vector2(0.0, OUTFIT_BTN + 4.0)
	atelier_shine_label.size = Vector2(SHINE_LABEL_W, 44.0)
	stage.add_child(atelier_shine_label)
	# Шапка (ADR-010, А4): кнопка под подписью блёстки — какой холст вышивают. Сцена от неё не растёт.
	atelier_hat_button = _button("Шапка")
	atelier_hat_button.custom_minimum_size = Vector2.ZERO
	atelier_hat_button.clip_text = true
	atelier_hat_button.add_theme_font_size_override("font_size", UI.FONT["small"])
	atelier_hat_button.position = Vector2(0.0, OUTFIT_BTN + 50.0)
	atelier_hat_button.size = Vector2(SHINE_LABEL_W, 30.0)
	atelier_hat_button.tooltip_text = "Шапка котика: холст над головой, между ушками. Нажми ещё раз — снова грудка"
	atelier_hat_button.pressed.connect(atelier_hat_press)
	stage.add_child(atelier_hat_button)
	atelier_threads_label = make_label("", 17, Color(0.9, 0.93, 1.0))
	side.add_child(atelier_threads_label)
	atelier_fish_label = make_label("", 16, Color(1.0, 0.85, 0.55))
	side.add_child(atelier_fish_label)
	# Нитки света — не за рыбки: их дают лепестки цветка света в мире. Строка стоит и у того,
	# кто цветка ещё не видел: это цель, а не секрет. Высота — под две строки: страница не «дышит».
	atelier_light_label = make_label("", 15, Color(0.72, 0.95, 0.82))
	atelier_light_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	atelier_light_label.custom_minimum_size = Vector2(ATELIER_SIDE_W, 40)
	side.add_child(atelier_light_label)
	atelier_buy_button = _button("")
	atelier_buy_button.pressed.connect(atelier_buy)
	side.add_child(atelier_buy_button)
	atelier_clear_button = _button("Распороть всё")
	atelier_clear_button.pressed.connect(atelier_clear)
	side.add_child(atelier_clear_button)
	# Схема для вышивки — инструмент холста: кнопка стоит под палитрой, в самом редакторе.
	# Ни колонка с котиком, ни страница от неё не растут.
	atelier_guide_button = _button("")
	atelier_guide_button.tooltip_text = "Готовый рисунок-подсказка: точки на холсте показывают, какую клетку каким цветом вышить"
	atelier_guide_button.pressed.connect(atelier_next_guide)
	atelier_editor.add_tool(atelier_guide_button)
	# Слова ателье — до трёх строк (блестящая нитка: что заблестит и сколько стоит): высота под три
	# строки, и страница не «дышит», когда слова длиннее.
	atelier_note_label = make_label("", 15, Color(1.0, 0.75, 0.55))
	atelier_note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	atelier_note_label.custom_minimum_size = Vector2(ATELIER_SIDE_W, ATELIER_NOTE_H)
	side.add_child(atelier_note_label)
	var done: Button = _button("Готово")
	_style_primary(done)
	done.pressed.connect(atelier_done)
	var send_copy: Button = _button(tr("Поделиться"))
	send_copy.pressed.connect(_share_patch_copy)
	var drafts: Button = _button(tr("Нашивки от друзей"))
	drafts.pressed.connect(_friend_patch_drafts)
	_buttons_row(page, [send_copy, drafts, done])


func show_atelier() -> void:
	atelier_clear_armed = false
	atelier_outfit_armed = false
	atelier_shine_armed = 0
	atelier_shine_note = ""
	atelier_guide = -1
	atelier_guides = Atelier.menu_guides(profile_path)
	atelier_thanks = FashionShow.thanks(profile_path)
	atelier_editor.guide = PackedByteArray()
	atelier_editor.load_profile(profile_path)   # холст — снова грудка
	atelier_light = atelier_editor.light
	atelier_shine = atelier_editor.shine
	atelier_crew = Atelier.crew(profile_path)
	atelier_light_label.text = Atelier.light_line(atelier_light)
	refresh_atelier()
	show_screen("atelier")


## Подписи ателье и котики во всех превью — по рисунку в редакторе. Зовётся на каждую
## вышитую клетку, поэтому за профилем ходит дважды (катушки и рыбки), остальное считает.
func refresh_atelier() -> void:
	_drop_stale_shine()
	var cells: PackedByteArray = atelier_editor.cells
	var bought: int = Atelier.spools(profile_path)
	var total: int = Atelier.threads_for(bought)
	# Свободны нитки, которых не держит ни этот рисунок, ни другие наряды (threads_total).
	var free: int = maxi(0, atelier_editor.threads_total - Atelier.used(cells))
	atelier_threads_label.text = tr("Нитки: свободно %d из %d") % [free, total]
	var fish: int = Profile.read_fish(profile_path)
	atelier_fish_label.text = tr("Рыбки: %d") % fish
	var price: int = Atelier.price_for(bought)
	var wear: Vector2i = Atelier.outfit_state(profile_path)
	var opened: int = wear.x
	var hat_mode: bool = atelier_editor.hat_mode
	atelier_buy_button.visible = total < Atelier.threads_cap(opened)
	atelier_buy_button.disabled = fish < price
	atelier_buy_button.text = tr("Катушка: +%d ниток за %d рыбок") % [Atelier.SPOOL, price] if fish >= price \
			else tr("Катушка — %d рыбок (есть %d)") % [price, fish]
	atelier_clear_button.disabled = Atelier.used(cells) == 0
	atelier_clear_button.text = tr("Точно распороть?") if atelier_clear_armed \
			else (tr("Распороть шапку") if hat_mode else tr("Распороть всё"))
	# Без схемы кнопка зовёт её взять: «Схема: нет» новичку ничего не обещает.
	atelier_guide_button.text = tr("Схема: %s") % _atelier_guide_title(atelier_guide) if atelier_guide >= 0 \
			else tr(GUIDE_OFFER)
	# Шапка (ADR-010, А4): кнопка в цвете акцента, пока вышивают её; подпись экрана — про неё.
	_style_outfit(atelier_hat_button, hat_mode)
	atelier_intro_label.text = ATELIER_INTRO_HAT if hat_mode else ATELIER_INTRO
	# Сказать нечего: со схемой — сколько по ней осталось; без неё, когда на катушку не
	# хватает, — откуда берутся рыбки; иначе — сколько раз Мурград сказал «спасибо» за показы.
	var note: String = atelier_editor.last_note
	if note == "" and atelier_guide >= 0:
		var left: int = Atelier.guide_left(cells, atelier_editor.guide)
		note = tr("Вышивай по точкам: осталось %d.") % left if left > 0 \
				else tr("Схема «%s» вышита!") % _atelier_guide_title(atelier_guide)
	elif note == "" and atelier_buy_button.visible and fish < price:
		note = tr("Рыбки дают за задания котиков, птиц и ночи.")
	if note == "" and atelier_thanks > 0:
		note = tr("«Спасибо» за показы в Мурграде: %d") % atelier_thanks
	atelier_note_label.text = note
	_refresh_outfits(opened, wear.y)
	_refresh_shine(fish)
	_refresh_stitch(atelier_editor.chest_now(), atelier_editor.hat_now())


## Слова о блестящей нитке устарели: выбрали цвет с другой ниткой или в ателье сделали что-то
## ещё — вопрос снят, а слова, если они ещё на экране, убраны (они про другую нитку).
func _drop_stale_shine() -> void:
	if atelier_shine_note == "":
		return
	var kind: int = Atelier.shine_of_color(atelier_editor.color)
	if atelier_editor.last_note == atelier_shine_note and kind == atelier_shine_noted:
		return
	if atelier_editor.last_note == atelier_shine_note:
		atelier_editor.last_note = ""
	atelier_shine_note = ""
	atelier_shine_armed = 0


## Кнопка блестящих ниток: подпись — сколько их у котика, подсказка — про нитку выбранного цвета;
## ждёт второго нажатия — в цвете акцента.
func _refresh_shine(fish: int) -> void:
	var owned: int = atelier_editor.shine
	var price: int = Atelier.shine_price_for(Atelier.shine_count(owned))
	atelier_shine_label.text = ShineThreads.label(owned)
	atelier_shine_button.tooltip_text = ShineThreads.tooltip(atelier_editor.color, owned, price)
	if atelier_shine_armed != 0 and fish < price:
		atelier_shine_armed = 0
	_style_outfit(atelier_shine_button, atelier_shine_armed != 0)


## Кнопки нарядов: открытые — номера, носимый — цветом акцента; следующий — «+» с ценой в
## подсказке, дальние — спрятаны. Подпись — какой наряд на котике.
func _refresh_outfits(opened: int, worn: int) -> void:
	for k in atelier_outfit_buttons.size():
		var b: Button = atelier_outfit_buttons[k]
		b.visible = k <= opened and k < Atelier.OUTFITS
		if k < opened:
			b.text = str(k + 1)
			b.tooltip_text = tr("Надеть наряд %d") % (k + 1)
			_style_outfit(b, k == worn)
		else:
			b.text = "+"
			b.tooltip_text = tr("Ещё наряд — %d рыбок") % Atelier.OUTFIT_PRICES[mini(k, Atelier.OUTFITS - 1)]
			_style_outfit(b, atelier_outfit_armed)
	atelier_outfit_label.text = tr("Наряд %d из %d") % [worn + 1, opened] if opened > 1 else tr("Наряд")
	atelier_crew_button.text = tr("Хозяйству: %d") % atelier_crew if atelier_crew > 0 else tr("Хозяйству: нет")
	_style_outfit(atelier_crew_button, atelier_crew > 0)


## Кнопка наряда: носимый (и «+», который ждёт второго нажатия) — в цвете акцента, остальные —
## как все кнопки меню.
func _style_outfit(b: Button, lit: bool) -> void:
	if lit:
		_style_primary(b)
		return
	for st in ["normal", "hover", "pressed", "focus"]:
		b.remove_theme_stylebox_override(st)
	b.remove_theme_color_override("font_color")


## Нажали кнопку наряда k: открытый — надеть (рисунок этого записан в свою ячейку); «+» —
## первое нажатие называет цену, второе покупает и сразу надевает новый, пустой наряд.
func atelier_outfit(k: int) -> void:
	atelier_clear_armed = false
	var opened: int = Atelier.outfits(profile_path)
	if k < opened:
		atelier_outfit_armed = false
		if k != Atelier.outfit(profile_path):
			atelier_editor.commit()
			atelier_editor.wear(k)
			atelier_editor.last_note = tr("Наряд %d: свой рисунок, нитки общие на все наряды.") % (k + 1)
		refresh_atelier()
		return
	var price: int = Atelier.outfit_price(profile_path)
	var fish: int = Profile.read_fish(profile_path)
	if not atelier_outfit_armed:
		atelier_outfit_armed = fish >= price
		atelier_editor.last_note = tr("Ещё наряд — %d рыбок. Нажми «+» ещё раз — и он твой.") % price if fish >= price \
				else tr("Ещё наряд — %d рыбок, а у тебя %d. Рыбки дают за задания котиков, птиц и ночи.") % [price, fish]
		refresh_atelier()
		return
	atelier_outfit_armed = false
	var why: String = Atelier.buy_outfit(profile_path)
	if why != "":
		atelier_editor.last_note = why
		refresh_atelier()
		return
	atelier_editor.commit()
	atelier_editor.wear(opened)
	atelier_editor.last_note = tr("Новый наряд твой! Вышивай — нитки общие на все наряды.")
	refresh_atelier()
	if wallet_label != null:
		wallet_label.text = tr("Рыбки: %d — за задания котиков, птиц и ночи") % Profile.read_fish(profile_path)


## Блёстка: первое нажатие называет нитку выбранного цвета, её цвета и цену; второе — покупает.
## Ластик — сказано, что нитка у каждого цвета своя; нитка уже есть — сказано, что она твоя.
func atelier_shine_press() -> void:
	atelier_clear_armed = false
	atelier_outfit_armed = false
	var kind: int = Atelier.shine_of_color(atelier_editor.color)
	var owned: int = Atelier.read_shine(profile_path)
	var note: String = ""
	if kind == 0:
		atelier_shine_armed = 0
		note = ShineThreads.pick_text()
	elif Atelier.shine_has(owned, kind):
		atelier_shine_armed = 0
		note = ShineThreads.owned_text(kind)
	elif atelier_shine_armed != kind:
		var price: int = Atelier.shine_price_for(Atelier.shine_count(owned))
		var fish: int = Profile.read_fish(profile_path)
		atelier_shine_armed = kind if fish >= price else 0
		note = ShineThreads.offer_text(kind, price, fish)
	else:
		atelier_shine_armed = 0
		var why: String = Atelier.buy_shine(kind, profile_path)
		if why != "":
			note = why
		else:
			atelier_editor.shine = Atelier.read_shine(profile_path)
			atelier_shine = atelier_editor.shine
			note = ShineThreads.granted_text(kind, atelier_editor.chest_now())
			if wallet_label != null:
				wallet_label.text = tr("Рыбки: %d — за задания котиков, птиц и ночи") % Profile.read_fish(profile_path)
	atelier_editor.last_note = note
	atelier_shine_note = note
	atelier_shine_noted = kind
	refresh_atelier()


## «Хозяйству»: следующий наряд по кругу — его вышьют на фартуках работников и поднимут флагом над
## копилками. Ниток и рыбок не берёт: это тот же наряд. Наряд ещё пустой — сказано, что его сперва
## вышить.
func atelier_crew_press() -> void:
	atelier_clear_armed = false
	atelier_outfit_armed = false
	atelier_editor.commit()   # рисунок носимого наряда — в профиль: он мог стать нарядом работникам
	var opened: int = Atelier.outfits(profile_path)
	atelier_crew = Atelier.next_crew(atelier_crew, opened)
	Atelier.set_crew(atelier_crew, profile_path)
	if atelier_crew <= 0:
		atelier_editor.last_note = tr("Хозяйство без наряда: фартуки работников простые, над копилкой флага нет.")
	elif Atelier.used(Atelier.crew_cells(profile_path)) == 0:
		atelier_editor.last_note = tr("Наряд %d пока пустой — вышей его, и он появится на фартуках работников и на флаге.") % atelier_crew
	else:
		atelier_editor.last_note = tr("Наряд хозяйства — %d: вышивка на фартуках работников и флаг над копилкой.") % atelier_crew
	refresh_atelier()


## Котики в превью меню носят рисунок и шапку: те, что в профиле, или те, что сейчас в редакторе.
## Нитки света на них светятся и в меню, блестящие — блестят. Без клеток (экран открыт, «Готово»)
## читает профиль — и рисунок, и шапку, и нитки; на каждую вышитую клетку за нитками на диск не ходит.
func _refresh_stitch(cells: PackedByteArray = PackedByteArray(), hat: PackedByteArray = PackedByteArray()) -> void:
	if cells.is_empty():
		cells = Atelier.read(profile_path)
		hat = Atelier.read_hat(profile_path)
		atelier_light = Atelier.read_light(profile_path)
		atelier_shine = Atelier.read_shine(profile_path)
	var runs: Array = Atelier.runs(cells, atelier_light, atelier_shine)
	var hat_runs: Array = Atelier.hat_runs(hat, atelier_light, atelier_shine)
	for p in [preview, hero_preview, atelier_preview]:
		if p != null:
			(p as AvatarPreview).chest = runs
			(p as AvatarPreview).hat = hat_runs
			(p as AvatarPreview).look = _shown_look()


func atelier_buy() -> void:
	atelier_outfit_armed = false
	var why: String = Atelier.buy_spool(profile_path)
	atelier_editor.refresh_threads()
	atelier_editor.last_note = why if why != "" else tr("Катушка твоя: +%d ниток.") % Atelier.SPOOL
	atelier_clear_armed = false
	refresh_atelier()
	if wallet_label != null:
		wallet_label.text = tr("Рыбки: %d — за задания котиков, птиц и ночи") % Profile.read_fish(profile_path)


## Имя схемы k на языке игрока: шапки, пока вышивают шапку, иначе — схемы грудки из списка кнопки
## (свои и наряды мира, открытые показом в Мурграде; ADR-010, А5).
func _atelier_guide_title(k: int) -> String:
	if atelier_editor.hat_mode:
		return Atelier.hat_guide_title(k)
	return Tr.s(String((atelier_guides[k] as Dictionary).get("name", ""))) if k >= 0 and k < atelier_guides.size() else ""


## «Шапка» (ADR-010, А4): холст шапки на экране — или снова грудка. Вышитое — в профиле, схема снята.
func atelier_hat_press() -> void:
	atelier_clear_armed = false
	atelier_outfit_armed = false
	atelier_guide = -1
	atelier_editor.set_hat_mode(not atelier_editor.hat_mode)
	refresh_atelier()


## «Схема»: следующая схема для вышивки по кругу, после последней — без схемы. Схема —
## только канва из точек: ни ниток, ни рыбок не берёт и в профиль не пишется. Вышивают шапку —
## схемы шапок.
func atelier_next_guide() -> void:
	var hat_mode: bool = atelier_editor.hat_mode
	atelier_guide += 1
	if atelier_guide >= (Atelier.hat_guide_count() if hat_mode else atelier_guides.size()):
		atelier_guide = -1
	if atelier_guide < 0:
		atelier_editor.guide = PackedByteArray()
	else:
		atelier_editor.guide = Atelier.hat_guide_cells(atelier_guide) if hat_mode \
				else Atelier.cells_of_guide(atelier_guides[atelier_guide])
	atelier_editor.last_note = ""
	atelier_clear_armed = false
	refresh_atelier()


## «Распороть всё»: первое нажатие спрашивает, второе распарывает. Нитки возвращаются.
func atelier_clear() -> void:
	atelier_outfit_armed = false
	if not atelier_clear_armed:
		atelier_clear_armed = true
		refresh_atelier()
		return
	atelier_clear_armed = false
	atelier_editor.clear_all()
	atelier_editor.last_note = tr("Шапка распорота: её нитки снова свободны.") if atelier_editor.hat_mode \
			else tr("Распорото: все нитки снова свободны.")
	refresh_atelier()


## «Готово»: рисунок записан, назад — к герою (на телефоне) или на главный экран.
func atelier_done() -> void:
	atelier_editor.commit()
	_refresh_stitch()
	_publish_profile()   # товарищи по сети увидят новый рисунок
	show_screen("hero" if screens.has("hero") else "main")


## «Готово» на экране героя. Примеряли некупленное — котик остаётся в прежнем (купленном)
## виде, и это сказано словами: иначе казалось, что герой выбран, но не сохранился.
func hero_done() -> void:
	var unpaid: bool = trial_look >= 0 and trial_look != profile.look
	trial_look = -1
	_refresh_look()
	show_screen("main")
	if unpaid:
		status_label.text = "Наряд не куплен — котик в прежнем виде."


## Меню под экран телефона: коэффициент — «Размер надписей», но страница текущего
## экрана целиком влезает. На ПК при 100 % ничего не меняется.
func _fit_menu() -> void:
	if compact != 1 or not screens.has(current_screen):
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var need: Vector2 = (screens[current_screen] as Control).get_combined_minimum_size()
	var f: float = minf(UI.ui_scale, minf((vp.x - 40.0) / maxf(need.x, 1.0), (vp.y - 24.0) / maxf(need.y, 1.0)))
	# Не влезает и при 100 % — ужимаем (не меньше 60 %): кнопки внизу страницы
	# («Готово», «Назад») должны оставаться на экране.
	f = maxf(0.6, f)
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2.ZERO
	scale = Vector2.ONE * f
	size = vp / f
	menu_scale = f


## Главная кнопка — заливка цвета акцента, чтобы её было видно первой.
func _style_primary(b: Button) -> void:
	var normal: StyleBoxFlat = _box(Color(0.10, 0.42, 0.36, 0.97), ACCENT)
	var hover: StyleBoxFlat = _box(Color(0.14, 0.52, 0.44, 1.0), Color(1, 1, 1))
	var pressed: StyleBoxFlat = _box(Color(0.08, 0.32, 0.28, 1.0), ACCENT)
	for st in [normal, hover, pressed]:
		(st as StyleBoxFlat).set_border_width_all(3)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0), Color(1, 1, 1)))
	b.add_theme_color_override("font_color", Color(1, 1, 1))


## Следующая глава по профилю: первая открытая и непройденная; "" — пройдены все.
static func next_chapter(done: PackedStringArray) -> String:
	for id in Chapters.CHAPTERS:
		if Chapters.unlocked(id, done) and not done.has(id):
			return id
	return ""


## Подпись «Играть» и строки под ней по профилю.
func refresh_play() -> void:
	if play_button == null:
		return
	var done: PackedStringArray = Profile.load_or_create(profile_path).campaign_done
	play_chapter = next_chapter(done)
	if play_chapter == "":
		play_button.text = "▶  Играть"
		play_hint_label.text = "Все главы пройдены! Дальше — свободная игра."
		return
	var info: Dictionary = Chapters.info(play_chapter)
	play_button.text = tr("▶  Играть: глава %d") % int(info["chapter"])
	play_hint_label.text = tr("Первый рейс Мурграда · «%s» · глава %d из %d") % [tr(String(info["title"])),
			int(info["chapter"]), Chapters.CHAPTERS.size()]


## «Играть»: следующая глава сразу, без списка; всё пройдено — экран свободной игры.
func play_next() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	refresh_play()
	if play_chapter == "":
		show_free()
		return
	campaign_pick = play_chapter
	start_campaign()


func show_free() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	show_screen("free")


func show_together() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	# Перед первым входом в сеть — три правила (docs/adr/0014-kids-safety.md, слой 3).
	if not Profile.read_flag("net", "rules_seen", profile_path):
		show_screen("net_rules")
		return
	show_screen("together")


## «Прежде чем играть по сети»: три правила — перед первым входом в сеть и потом по кнопке
## «Правила» экрана «Вместе по сети». Это напоминание, а не замок: «Понятно» нажимает сам
## игрок, взрослого игра не зовёт (ADR-014, § 3.5). Последняя строка — не правило: что чат
## делает с грубыми словами. «Взрослым» — страница рядом (_build_net_adults_screen): ребёнку
## на этом экране хватает трёх правил.
func _build_net_rules_screen() -> void:
	var page: VBoxContainer = _net_page("Прежде чем играть по сети")
	screens["net_rules"] = page
	for rule in [
		tr("В сети играют и те, кого ты не знаешь. Не называй своё имя, школу, адрес и телефон."),
		tr("Никуда не уходи из игры с незнакомым и ничего не скрывай от взрослых."),
		tr("Обидели — нажми «не слушать» или «жалоба» в окне чата и расскажи взрослому."),
	]:
		_page_line(page, rule)
	_dim_note(page, "А грубые слова чат сам превращает в «мяу» и «мур».")
	var back: Button = _button("Назад")
	back.pressed.connect(_on_net_rules_back)
	var adults: Button = _button("Взрослым")
	adults.pressed.connect(show_screen.bind("net_adults"))
	var agree: Button = _button("Понятно")
	_style_primary(agree)
	agree.pressed.connect(_on_net_rules_ok)
	_buttons_row(page, [back, adults, agree])


## «Взрослым» (ADR-014, слой 8): коротко, что игра по сети делает и чего не делает, и две
## страницы целиком — правила и политика данных. Их требуют магазины, и читать их будет
## взрослый; попасть сюда можно всегда: «Вместе по сети» → «Правила» → «Взрослым».
func _build_net_adults_screen() -> void:
	var page: VBoxContainer = _net_page("Взрослым")
	screens["net_adults"] = page
	for line in [
		tr("В игре по сети есть чат, и в нём встречаются незнакомые люди. Грубые слова, телефоны "
				+ "и ссылки чат заменяет на «мяу». Игрока можно не слушать, на него можно пожаловаться."),
		tr("Чат выключается в «Настройках» кнопкой «Чат по сети»: только готовые фразы или совсем "
				+ "без чата."),
		tr("Игра не спрашивает настоящее имя, почту и телефон. Рекламы и покупок за деньги в ней нет."),
	]:
		_page_line(page, line)
	var rules_full: Button = _button("Правила целиком")
	rules_full.pressed.connect(func() -> void: open_page(rules_url()))
	var privacy: Button = _button("Политика данных")
	privacy.pressed.connect(func() -> void: open_page(privacy_url()))
	# Три кнопки одним рядом: на телефоне 16:9 страница выше упиралась бы в строку версии.
	_buttons_row(page, [_back_button("net_rules"), rules_full, privacy])


## Строка текста страницы: крупная, с переносом по ширине страницы.
func _page_line(page: VBoxContainer, text: String) -> Label:
	var line: Label = make_label(text, 20, Color(0.9, 0.93, 1.0))
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size = Vector2(NET_W, 0)
	page.add_child(line)
	return line


func _on_net_rules_ok() -> void:
	Profile.write_flag("net", "rules_seen", profile_path)
	show_screen("together")


## «Назад» с правил: кто их уже принял, возвращается на «Вместе по сети»; кто нет — в меню.
func _on_net_rules_back() -> void:
	show_screen("together" if Profile.read_flag("net", "rules_seen", profile_path) else "main")


## Страницы для взрослых — в браузере: их же адрес идёт в карточку магазина. Это не файлы
## репозитория (docs/rules.md, docs/privacy.md — заготовки без имени издателя), а сайт, который
## из них собирает tools/store/pages.py (docs/adr/0017-store-card-and-money.md, § 3.4). Адреса
## сверяет с tools/store/site.json проверка меню — tools/menu_test.gd. Страницы есть по-русски и
## по-английски (docs/en/): игроку на другом языке — английские.
const RULES_URL: String = "https://grikirster-stack.github.io/glitch-core/rules/"
const PRIVACY_URL: String = "https://grikirster-stack.github.io/glitch-core/privacy/"
const RULES_URL_EN: String = "https://grikirster-stack.github.io/glitch-core/en/rules/"
const PRIVACY_URL_EN: String = "https://grikirster-stack.github.io/glitch-core/en/privacy/"
## Какую страницу открыли последней (проверки смотрят сюда: браузера в них нет).
var page_opened: String = ""
## Открывать ли страницы в браузере. Проверки ставят false — и без окна, и в окне: адрес
## запоминается, браузер не трогается.
var pages_in_browser: bool = true
## Сколько раз меню и правда открыло ссылку снаружи игры (links_outside): проверки сверяют, что 0.
var links_opened: int = 0


## «Правила целиком» на языке игрока: русские страницы — по-русски, на любом другом языке —
## английские.
static func rules_url() -> String:
	return RULES_URL if Tr.language() == Tr.SOURCE else RULES_URL_EN


## «Политика данных» на языке игрока — так же.
static func privacy_url() -> String:
	return PRIVACY_URL if Tr.language() == Tr.SOURCE else PRIVACY_URL_EN


func open_page(url: String) -> void:
	page_opened = url
	if links_outside():
		_open_external_link(url)


func _open_external_link(url: String) -> Error:
	links_opened += 1
	return OS.shell_open(url)


## Открывать ли ссылки снаружи игры — в браузере и в приложении магазина. В проверках —
## никогда: ни без окна, ни с окном (godot --path . -- --test, инструменты под --script,
## сценарии; TestEnv). Куда игра повела бы игрока, проверки читают в update_opened и page_opened.
func links_outside() -> bool:
	return pages_in_browser and DisplayServer.get_name() != "headless" and not TestEnv.active()


## Подпись-пояснение под строкой экрана.
func _dim_note(page: VBoxContainer, text: String) -> Label:
	var l: Label = make_label(text, 16, DIM_COLOR)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(NET_W, 0)
	page.add_child(l)
	return l


func _build_free_screen() -> void:
	var page: VBoxContainer = _net_page("Свободная игра")
	screens["free"] = page
	_dim_note(page, "Большой мир без глав. Копай, строй свет, лети в дальние края "
			+ "и узнай, кто стучит из-под земли. Можно сохраняться.")
	seed_edit = _edit("пусто — случайный мир")
	seed_edit.add_theme_constant_override("minimum_character_width", 4)
	_field_row(page, "Номер мира", seed_edit)
	_dim_note(page, "Один и тот же номер — всегда один и тот же мир. Можно играть в него с другом.")
	hardcore_box = _button("Одна жизнь: нет")
	hardcore_box.toggle_mode = true
	hardcore_box.toggled.connect(func(on: bool) -> void:
			hardcore_box.text = tr("Одна жизнь: да") if on else tr("Одна жизнь: нет")
			refresh_daily())
	hardcore_box.tooltip_text = "Хардкор: одна жизнь, без сохранений"
	fair_box = _fair_button()
	var rules_row: HBoxContainer = HBoxContainer.new()
	rules_row.add_theme_constant_override("separation", 12)
	for b in [hardcore_box, fair_box]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rules_row.add_child(b)
	page.add_child(rules_row)
	_dim_note(page, FAIR_NOTE)
	# Мир дня (ADR-023): сегодня у всех котиков один и тот же мир — одной кнопкой.
	daily_button = _button("")
	_style_daily(daily_button)
	daily_button.pressed.connect(start_daily)
	page.add_child(daily_button)
	daily_note = _dim_note(page, "")
	daily_task_note = _dim_note(page, "")   # задание дня и итог вчерашнего мира (ADR-023, § 7)
	daily_task_note.add_theme_color_override("font_color", DAILY_COLOR.darkened(0.12))   # цветом кнопки: это о ней
	load_button = _button("Загрузить")   # #132: экран «load» со списком сохранений
	load_button.pressed.connect(show_load.bind(LOAD_SINGLE))
	workshop_button = _button("Мастерская")   # ADR-011: режим «креатив» в своих слотах
	workshop_button.tooltip_text = "Всё есть и ничего не грозит: своя карта и проверка схем"
	workshop_button.pressed.connect(show_workshop)
	single_button = _button("▶  Новый мир")
	_style_primary(single_button)
	single_button.pressed.connect(start_single)
	_buttons_row(page, [_back_button(), workshop_button, load_button, single_button])
	refresh_daily()


## Ярмарка — правило мира (ADR-034): решают здесь, пока мира ещё нет. Раньше участие включали и
## выключали в журнале посреди игры — можно было подготовиться без счёта, а проигрывая, выйти.
const FAIR_NOTE: String = "Ярмарка: чей двор за смену принесёт больше рыбок. Потом не поменять."   # i18n: таблица


func _fair_button() -> Button:
	var b: Button = _button("Ярмарка с соседями: да")
	b.toggle_mode = true
	b.set_pressed_no_signal(true)
	b.toggled.connect(func(on: bool) -> void:
			b.text = tr("Ярмарка с соседями: да") if on else tr("Ярмарка с соседями: нет"))
	b.tooltip_text = FAIR_NOTE
	return b


# ------------------------------------------------------------------ «МИР ДНЯ» (ADR-023)
## Кнопка на экране «Свободная игра»: сегодня у всех котиков один и тот же мир, его номер —
## дата (DailyWorld). Мир дня пишется в свой названный слот: вернулся в тот же день — кнопка
## продолжает его и показывает смену; на другой день она открывает новый мир, а вчерашний
## лежит в «Загрузить». С «Одной жизнью» мир дня каждый раз новый и не сохраняется.

## Рамка и подпись «солнечной» кнопки мира дня.
const DAILY_COLOR: Color = Color(1.0, 0.84, 0.45)

var daily_button: Button
var daily_note: Label
## Вторая строка под кнопкой: задание дня и чем кончился вчерашний мир дня.
var daily_task_note: Label


## Кнопка мира дня — «солнечная»: её видно среди серых, а главной остаётся «Новый мир».
func _style_daily(b: Button) -> void:
	b.add_theme_stylebox_override("normal", _box(Color(0.20, 0.16, 0.07, 0.95), DAILY_COLOR.darkened(0.3)))
	b.add_theme_stylebox_override("hover", _box(Color(0.28, 0.22, 0.09, 0.97), DAILY_COLOR))
	b.add_theme_stylebox_override("pressed", _box(Color(0.15, 0.12, 0.05, 1.0), DAILY_COLOR))
	b.add_theme_color_override("font_color", Color(1.0, 0.93, 0.72))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.85))


## Подписи кнопки и строки под ней — по сегодняшней дате, слоту мира дня и «Одной жизни».
func refresh_daily() -> void:
	if daily_button == null:
		return
	var date: Dictionary = DailyWorld.today()
	var hard: bool = hardcore_box != null and hardcore_box.button_pressed
	var info: Dictionary = daily_info(date)
	daily_button.text = daily_button_text(date, info, hard)
	daily_note.text = daily_note_text(date, info, hard)
	daily_task_note.text = daily_task_text(date, info, daily_info(DailyWorld.day_before(date)), hard)


## Что лежит в слоте мира дня date: SaveFiles.slot_info или {} — мир ещё не начат. Файл не
## читается, это мастерская, сетевая игра или игра, начатая в мире с другим номером, — тоже
## {}: новая запись такой файл не сотрёт, а уведёт в «Прежний мир» (SaveFiles.enter_named).
static func daily_info(date: Dictionary) -> Dictionary:
	var s: String = SaveFiles.title_slot(DailyWorld.title(date))
	if not SaveFiles.exists(s):
		return {}
	var info: Dictionary = SaveFiles.slot_info(s)
	if not bool(info.get("ok", false)) or bool(info.get("net", false)) or bool(info.get("creative", false)):
		return {}
	# Номер — тот, с которого игра началась: мир дня могли записать и в другом краю (котолёт).
	return info if int(info.get("home_seed", -1)) == DailyWorld.number(date) else {}


## Подпись кнопки: дата словами; мир уже начат — ещё и смена, с которой он продолжится.
static func daily_button_text(date: Dictionary, info: Dictionary, hardcore: bool) -> String:
	if info.is_empty() or hardcore:
		return Tr.f("Мир дня · {date}", {"date": DailyWorld.label(date)})
	return Tr.f("Мир дня · {date} · день {day}", {"date": DailyWorld.label(date), "day": int(info.get("day", 1))})


## Строка под кнопкой: что такое мир дня и что будет по нажатию.
static func daily_note_text(date: Dictionary, info: Dictionary, hardcore: bool) -> String:
	if hardcore:
		return Tr.s("Одна жизнь: мир дня начнётся с начала и не сохранится.")
	if info.is_empty():
		if DailyWorld.krai_of(DailyWorld.number(date)) != "":
			return DailyWorld.krai_note(DailyWorld.number(date))   # суббота: край дня (§ 9)
		return Tr.f("Сегодня у всех котиков один и тот же мир — номер {n}. Завтра будет другой, а этот останется в «Загрузить».",
				{"n": DailyWorld.number(date)})
	return Tr.f("Сегодняшний мир уже начат — продолжишь с игрового дня {day}. Завтра будет другой, а этот останется в «Загрузить».",
			{"day": int(info.get("day", 1))})


## Строка о задании дня (ADR-023, § 7): какое оно сегодня — или что оно уже выполнено — и чем
## кончился вчерашний мир дня (yesterday — SaveFiles.slot_info его слота или {}: вчера не играли).
## О вчерашнем говорим только хорошее: до какой смены дошёл и что задание выполнено; не
## выполнил — про задание молчим (ADR-016: за отсутствие и неудачу не корим).
static func daily_task_text(date: Dictionary, info: Dictionary, yesterday: Dictionary, hardcore: bool) -> String:
	var task: Dictionary = DailyWorld.task_of(DailyWorld.number(date))
	var started: bool = not info.is_empty() and not hardcore
	if started:
		# Начатый мир помнит своё задание сам: список заданий мог с тех пор вырасти.
		var kept: Dictionary = DailyWorld.task_by_key(String(info.get("daily_key", "")))
		if not kept.is_empty():
			task = kept
	var out: String = Tr.f("Задание дня выполнено: {task}.", {"task": DailyWorld.task_text(task)}) \
			if started and bool(info.get("daily_done", false)) \
			else Tr.f("Задание дня: {task}.", {"task": DailyWorld.task_text(task)})
	if yesterday.is_empty():
		return out
	var day: int = int(yesterday.get("day", 1))
	if bool(yesterday.get("daily_done", false)):
		return out + " " + Tr.f("Вчера: день {day}, задание выполнено.", {"day": day})
	return out + " " + Tr.f("Вчера: день {day}.", {"day": day})


## Сессия мира дня date для main.gd (формат Net.session): начатый мир (info — SaveFiles.slot_info
## его слота) продолжается из файла, иначе — новый мир с номером дня и пометкой daily. С одной
## жизнью мир дня всегда новый: сохранений у неё нет.
static func daily_session(date: Dictionary, info: Dictionary, hardcore: bool) -> Dictionary:
	if not info.is_empty() and not hardcore:
		return load_session(info)
	var n: int = DailyWorld.number(date)
	return DailyWorld.krai_session({"mode": "single", "seed": n, "hardcore": hardcore, "daily": n})


## «Мир дня»: день берём в миг нажатия — меню могло простоять открытым через полночь.
func start_daily() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	var date: Dictionary = DailyWorld.today()
	var hard: bool = hardcore_box.button_pressed
	var info: Dictionary = daily_info(date)
	if not info.is_empty() and not hard:   # каким мир был при входе — запись его истории (#749)
		SaveHistory.keep_entry(String(info["slot"]), int(info.get("day", 0)))
	var session: Dictionary = daily_session(date, info, hard)
	if not session.has("load"):
		session["fair"] = fair_box.button_pressed
	_enter_game(session)


# ------------------------------------------------------------------ «МАСТЕРСКАЯ» (ADR-011)
## Режим «креатив»: три своих слота. Пустой слот — новая мастерская, занятый — продолжить;
## «Заново» стирает слот со второго нажатия. Профиль мастерская не трогает (Creative).

var workshop_button: Button
var workshop_buttons: Array[Button] = []
var workshop_reset_buttons: Array[Button] = []
## «Играть» у занятого слота (этап М5): обычная игра на карте этой мастерской.
var workshop_play_buttons: Array[Button] = []
## Номер слота, у которого «Заново» нажали один раз (−1 — ни у какого).
var workshop_armed: int = -1


func _build_workshop_screen() -> void:
	var page: VBoxContainer = _net_page("Мастерская")
	screens["workshop"] = page
	_dim_note(page, "Редактор карты: рисуй мир блоками из палитры, ставь постройки и схемы — всё есть и "
			+ "ничего не грозит. «Играть» — обычная игра на этой карте. Рыбки и навыки мастерская не трогает.")
	for k in range(1, CreativeSlots.SLOTS + 1):
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var b: Button = _button("")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.pressed.connect(open_workshop.bind(k))
		row.add_child(b)
		var play: Button = _button("▶  Играть")
		play.custom_minimum_size = Vector2(150, BUTTON_H)
		play.tooltip_text = "Обычная игра на этой карте: котик, стартовый рюкзак, ночи и тени"
		play.pressed.connect(play_workshop.bind(k))
		row.add_child(play)
		var again: Button = _button("Заново")
		again.custom_minimum_size = Vector2(170, BUTTON_H)
		again.pressed.connect(reset_workshop.bind(k))
		row.add_child(again)
		page.add_child(row)
		workshop_buttons.append(b)
		workshop_play_buttons.append(play)
		workshop_reset_buttons.append(again)
	# Новая карта (#1523): край и номер мира — тот же номер и тот же край дают тот же мир.
	# «Другой» кладёт в поле случайный номер; занятым слотам это не нужно — у них мир уже есть.
	var new_row: HBoxContainer = HBoxContainer.new()
	new_row.add_theme_constant_override("separation", 12)
	workshop_biome_button = _button("")
	workshop_biome_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	workshop_biome_button.pressed.connect(next_workshop_biome)
	new_row.add_child(workshop_biome_button)
	workshop_seed_edit = _edit("номер мира")
	workshop_seed_edit.custom_minimum_size = Vector2(170, BUTTON_H)
	workshop_seed_edit.max_length = 12
	workshop_seed_edit.tooltip_text = "Номер мира: тот же номер и тот же край — тот же мир. Пусто — случайный"
	new_row.add_child(workshop_seed_edit)
	workshop_seed_button = _button("Другой")
	workshop_seed_button.custom_minimum_size = Vector2(130, BUTTON_H)
	workshop_seed_button.tooltip_text = "Другой номер мира — другой мир"
	workshop_seed_button.pressed.connect(roll_workshop_seed)
	new_row.add_child(workshop_seed_button)
	page.add_child(new_row)
	# Холст новой мастерской (этап М4): обычный мир или ровная площадка. Занятым слотам он
	# не нужен — у них мир уже есть.
	workshop_canvas_button = _button("")
	workshop_canvas_button.pressed.connect(next_workshop_canvas)
	page.add_child(workshop_canvas_button)
	_buttons_row(page, [_back_button("free")])


## Холст, на котором встанет новая мастерская (CreativeSlots.CANVASES).
var workshop_canvas: String = "world"
var workshop_canvas_button: Button
## Край и номер мира новой мастерской (#1523).
var workshop_biome: String = Biomes.MEADOW
var workshop_biome_button: Button
var workshop_seed_edit: LineEdit
var workshop_seed_button: Button


func next_workshop_canvas() -> void:
	workshop_canvas = CreativeSlots.next_canvas(workshop_canvas)
	refresh_workshop()


func next_workshop_biome() -> void:
	workshop_biome = CreativeSlots.next_biome(workshop_biome)
	refresh_workshop()


## «Другой»: случайный номер мира в поле.
func roll_workshop_seed() -> void:
	workshop_seed_edit.text = str(CreativeSlots.random_seed())


func show_workshop() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	workshop_armed = -1
	if workshop_seed_edit.text.strip_edges() == "":
		roll_workshop_seed()   # номер виден сразу: его можно запомнить и сказать другу
	refresh_workshop()
	show_screen("workshop")


func refresh_workshop() -> void:
	for k in range(1, CreativeSlots.SLOTS + 1):
		var info: Dictionary = workshop_info(k)
		workshop_buttons[k - 1].text = workshop_row_text(k, info)
		workshop_buttons[k - 1].tooltip_text = "" if info.is_empty() \
				else tr("Последний раз: %s") % format_time(int(info.get("time", 0)))
		var again: Button = workshop_reset_buttons[k - 1]
		again.visible = not info.is_empty()
		again.text = tr("Точно стереть?") if workshop_armed == k else tr("Заново")
		workshop_play_buttons[k - 1].visible = not info.is_empty()   # играть можно на карте, которая есть
	workshop_canvas_button.text = tr("Холст новой мастерской: %s") % tr(String(CreativeSlots.CANVAS_NAMES[workshop_canvas]))
	workshop_canvas_button.tooltip_text = String(CreativeSlots.CANVAS_ABOUT[workshop_canvas])
	workshop_biome_button.text = Tr.f("Край: {krai}", {"krai": Tr.s(Biomes.name_of(workshop_biome))})
	workshop_biome_button.tooltip_text = Tr.s(String(Biomes.BLURBS.get(workshop_biome, "")))


## Что лежит в слоте мастерской k: SaveFiles.slot_info или {} — слот пуст либо файл не читается.
static func workshop_info(k: int) -> Dictionary:
	var s: String = CreativeSlots.slot(k)
	if not SaveFiles.exists(s):
		return {}
	var info: Dictionary = SaveFiles.slot_info(s)
	return info if bool(info.get("ok", false)) else {}


## Строка слота: нажатие открывает редактор карты; играть — кнопкой «Играть» справа. У занятого
## слота — край и номер мира (#1523): их можно повторить в новой мастерской или сказать другу.
static func workshop_row_text(k: int, info: Dictionary) -> String:
	if info.is_empty():
		return Tr.s("%s — новая карта") % CreativeSlots.shown_title(k)
	return Tr.f("{slot} · {krai} · мир № {n}", {"slot": CreativeSlots.shown_title(k),
			"krai": Tr.s(Biomes.name_of(String(info.get("biome", Biomes.MEADOW)))), "n": int(info.get("seed", 0))})


## Сессия мастерской k для main.gd: новая — на холсте canvas в краю biome с номером мира number
## (−1 — случайный), занятый слот — из файла (холст, край и номер там уже свои, выбор на экране
## их не касается).
static func workshop_session(k: int, info: Dictionary, canvas: String = "world", biome: String = Biomes.MEADOW,
		number: int = -1) -> Dictionary:
	if info.is_empty():
		return CreativeSlots.session(k, canvas, biome, number)
	var s: Dictionary = CreativeSlots.session(k)
	s["seed"] = int(info["seed"])
	s["load"] = String(info["slot"])
	return s


func open_workshop(k: int) -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	var info: Dictionary = workshop_info(k)
	if not info.is_empty():   # какой мастерская была при входе — запись её истории (#749)
		SaveHistory.keep_entry(String(info["slot"]), int(info.get("day", 0)))
	_enter_game(workshop_session(k, info, workshop_canvas, workshop_biome,
			CreativeSlots.seed_from(workshop_seed_edit.text)))


## «Играть» у занятого слота: карта мастерской — и сразу обычная игра на ней (main.gd,
## Creative.play_map). Мастерская остаётся как была; из паузы игры — «В редактор».
func play_workshop(k: int) -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	var info: Dictionary = workshop_info(k)
	if not info.is_empty():
		_enter_game(workshop_play_session(k, info))


## Сессия «Играть» для занятого слота k: та же, что открывает редактор, с пометкой play —
## main.gd, загрузив карту, сразу начинает на ней обычную игру.
static func workshop_play_session(k: int, info: Dictionary) -> Dictionary:
	var s: Dictionary = workshop_session(k, info)
	s["play"] = true
	return s


## «Заново»: первое нажатие спрашивает, второе стирает слот вместе с мирами котолёта.
func reset_workshop(k: int) -> void:
	if workshop_armed != k:
		workshop_armed = k
	else:
		var s: String = CreativeSlots.slot(k)
		for b in SaveFiles.park_biomes(s):
			SaveFiles.remove("%s@%s" % [s, b])
		SaveFiles.remove(s)
		workshop_armed = -1
	refresh_workshop()


func _build_together_screen() -> void:
	var page: VBoxContainer = _net_page("Вместе по сети")
	screens["together"] = page
	_dim_note(page, "До 4 игроков в одной домашней сети (один Wi-Fi). Один нажимает "
			+ "«Создать игру», остальные — «Найти игру».")
	# Наши миры — первой и крупно: ребёнок выбирает мир по картинке, а не набирает адрес.
	var worlds_why: String = WorldList.apply_args(OS.get_cmdline_user_args())
	if worlds_why != "":
		push_warning("МЕНЮ: " + worlds_why)
	# Сборка для магазина: миры из файла канала, какими устройство их помнит с прошлого раза;
	# свежие придут с ответом о версии (channel_worlds).
	if Store.is_store():
		WorldList.load_channel()
	if not WorldList.current()["worlds"].is_empty():
		worlds_button = _button("Наши миры")
		_style_primary(worlds_button)
		worlds_button.pressed.connect(show_worlds)
		page.add_child(worlds_button)
	var net_actions: Array[Callable] = [show_host_form, show_browser, show_ip]
	for k in 3:
		var b: Button = _button([tr("Создать игру"), tr("Найти игру"), tr("Подключиться по IP")][k])
		b.pressed.connect(net_actions[k])
		net_buttons.append(b)
		page.add_child(b)
	# Рисунки из ателье (ADR-010): видит ли это устройство то, что вышили другие игроки.
	show_patterns = Atelier.read_show(profile_path)
	hidden_patterns = Atelier.read_hidden(profile_path)
	patterns_button = _button("")
	patterns_button.pressed.connect(_on_patterns_pressed)
	_refresh_patterns_button()
	page.add_child(patterns_button)
	_dim_note(page, "Для взрослого: показывать ли рисунки, которые другие игроки вышили на своих "
			+ "котиках. Скрыты — и своя игра их никому не раздаёт.")
	# «Правила» — те же три строки, что перед первым входом в сеть, и страницы для взрослых.
	var rules: Button = _button("Правила")
	rules.pressed.connect(show_screen.bind("net_rules"))
	_buttons_row(page, [_back_button(), rules])


## «Рисунки других котиков»: видны или скрыты на этом устройстве (Atelier.read_show).
var patterns_button: Button = null
var show_patterns: bool = true
## «Скрыть рисунок» у одного игрока (ADR-010, § 7е): метки игроков, чьи рисунки скрыты на этом
## устройстве (Atelier.read_hidden); кнопка — в его строке лобби.
var hidden_patterns: Dictionary = {}


func _refresh_patterns_button() -> void:
	if patterns_button != null:
		patterns_button.text = tr("Рисунки других котиков: %s") % (tr("видны") if show_patterns else tr("скрыты"))


func _on_patterns_pressed() -> void:
	show_patterns = not show_patterns
	Atelier.write_show(show_patterns, profile_path)
	_refresh_patterns_button()


func _build_settings_screen() -> void:
	var page: VBoxContainer = _net_page("Настройки")
	screens["settings"] = page
	# Настройки — в две колонки на любом экране. Телефон: в одну страница выше экрана,
	# _fit_menu ужимал её почти до 100 %, и пояснения выходили 1,7 мм. ПК: семь настроек
	# одной колонкой уже не помещаются по высоте, и «Назад» уезжала за край.
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", int(SETTINGS_GAP))
	grid.add_theme_constant_override("v_separation", 10)
	page.add_child(grid)
	var cell_w: float = (NET_W - SETTINGS_GAP) * 0.5
	ui_scale_button = _button("")
	ui_scale_button.tooltip_text = "Размер интерфейса игры: 100–250 %. Подпись и кнопки в забеге крупнее"
	ui_scale_button.pressed.connect(_on_ui_scale_pressed)
	_refresh_ui_scale_button()
	_setting_cell(grid, cell_w, ui_scale_button, "Мелко? Нажми — надписи и кнопки в игре станут крупнее.")
	hotbar_button = _button("")
	hotbar_button.tooltip_text = "Сколько ячеек в хотбаре: 6 крупнее на телефоне, 10 — на клавиатуре. Лишние вещи уходят в рюкзак"
	hotbar_button.pressed.connect(_on_hotbar_pressed)
	_refresh_hotbar_button()
	_setting_cell(grid, cell_w, hotbar_button,
			"Хотбар — ряд вещей внизу экрана. 6 — крупнее (удобно на телефоне), 10 — для клавиатуры.")
	var calm_button: Button = GlitchCalm.menu_toggle(_button(""), profile, profile_path)
	# «Знаки цвета на лучах» (ColorMarks, ADR-030) — в той же ячейке, что «Меньше глитча»: обе
	# настройки — для глаз. Девятая ячейка сетки дала бы пятый ряд, а страница на ПК — впритык.
	ColorMarks.set_on(Profile.read_color_marks(profile_path))
	marks_button = _button("")
	marks_button.tooltip_text = tr(ColorMarks.LEGEND)
	marks_button.pressed.connect(_on_marks_pressed)
	_refresh_marks_button()
	_setting_cell(grid, cell_w, calm_button, "", marks_button)
	sound_button = _button("")
	sound_button.pressed.connect(_on_sound_pressed)
	_refresh_sound_button()
	_setting_cell(grid, cell_w, sound_button, "Громко, средне, тихо или без звука — для всей игры.")
	fatigue_button = _button("")
	fatigue_button.pressed.connect(_on_fatigue_pressed)
	_refresh_fatigue_button()
	_setting_cell(grid, cell_w, fatigue_button, "Котик устаёт и хочет спать: лежанка, домик или прямо на земле.")
	chat_button = _button("")
	chat_button.pressed.connect(_on_chat_pressed)
	_refresh_chat_button()
	_setting_cell(grid, cell_w, chat_button, "Для взрослого: что ребёнок видит и пишет в игре по сети. "
			+ "Грубые слова, телефоны и ссылки фильтр заменяет на «мяу».")
	rentals_button = _button("")
	rentals_button.pressed.connect(_on_rentals_pressed)
	_refresh_rentals_button()
	_setting_cell(grid, cell_w, rentals_button, "Сколько прокатов курорта можно поставить в своей игре. "
			+ "Прокат один — кто первый занял, тому и рыбки. На сервере решает сервер.")
	playtest_button = _button("")
	playtest_button.pressed.connect(_on_playtest_pressed)
	# Где файл записи (#1473): подпись звала его «в папку игры», а он в данных пользователя —
	# взрослый его не нашёл. Кнопка под настройкой ведёт к записям сама.
	playtest_files_button = _button("")
	playtest_files_button.pressed.connect(_on_playtest_files_pressed)
	_refresh_playtest_button()
	_setting_cell(grid, cell_w, playtest_button, "Для взрослого: игра запишет, где ребёнок застрял и что делал.",
			playtest_files_button)
	# «Язык» — в нижнем ряду, рядом с «Назад»: девятая ячейка сетки дала бы пятый ряд, и
	# страница на ПК снова не поместилась бы по высоте.
	language_button = _button("")
	language_button.pressed.connect(_on_language_pressed)
	_refresh_language_button()
	var bottom: Array = [_back_button(), language_button]
	# «Звать на телефон» — там же, и только там, где есть модуль уведомлений (Android, PhoneCalls).
	if PhoneSwitch.available():
		calls_button = _button("")
		calls_button.tooltip_text = tr(CALLS_TIP)
		calls_button.pressed.connect(_on_calls_pressed)
		_refresh_calls_button()
		bottom.append(calls_button)
	_buttons_row(page, bottom)


## Зазор между колонками настроек на телефоне, px.
const SETTINGS_GAP: float = 16.0


# ------------------------------------------------------------------ «ОБ ИГРЕ»
## Версия, движок и лицензии (ADR-017 § 3.6, #1337): Godot — под MIT, его текст и авторы его
## частей положено показывать вместе с игрой. Список (16 КБ) собирается при первом открытии, а
## полные тексты лицензий (77 КБ) — по кнопке: экран на телефоне открывается сразу.
var about_button: Button = null
var about_full_button: Button = null
var _about_box: VBoxContainer = null
var _about_filled: bool = false
## Высота окна со списком лицензий, px: страница выходит ростом с «Настройки», и на телефоне
## меню растягивает её так же — низкую растягивало шире, и кнопки задевали угол с версией.
## И высота кнопки «Об игре» в углу (палец попадает), px.
const ABOUT_SCROLL_H: float = 450.0
const ABOUT_LINK_H: float = 36.0


func _build_about_screen() -> void:
	var page: VBoxContainer = _net_page("Об игре")
	screens["about"] = page
	_page_line(page, tr("Мур-Глитч, версия %s") % Profile.build_version())
	_dim_note(page, "Игра сделана на движке Godot — он бесплатный и открытый. Ниже — лицензии движка "
			+ "и его частей: их положено показывать вместе с игрой.")
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(NET_W, ABOUT_SCROLL_H)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	_about_box = VBoxContainer.new()
	_about_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_about_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_about_box)
	about_full_button = _button("Полные тексты лицензий")
	about_full_button.pressed.connect(_on_about_full)
	_buttons_row(page, [_back_button(), about_full_button])


## Список лицензий «Об игре» — один раз, при первом открытии экрана.
func _fill_about() -> void:
	if _about_filled or _about_box == null:
		return
	_about_filled = true
	_about_section(tr("Движок Godot"), Licenses.godot())
	_about_section(tr("Части движка: авторы и лицензии"), Licenses.parts())
	if Licenses.android():
		_about_section(tr("Сборка для Android"), Licenses.android_parts())


## Полные тексты лицензий из списка — один раз, каждая своей надписью (одна надпись в 77 КБ
## долго раскладывается).
func _on_about_full() -> void:
	about_full_button.disabled = true
	for name in Licenses.license_names():
		_about_section(String(name), Licenses.license_text(String(name)))


## Заголовок и текст лицензии. Текст не переводится: это юридический текст как есть.
func _about_section(title: String, body: String) -> void:
	var head: Label = make_label(title, 18, Color(0.9, 0.93, 1.0))
	head.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_about_box.add_child(head)
	var l: Label = make_label(body, 14, DIM_COLOR)
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(NET_W - 24.0, 0)
	_about_box.add_child(l)


## Ячейка настройки: кнопка и пояснение под ней, шириной w. extra — вторая кнопка той же
## ячейки (одно пояснение на две настройки).
func _setting_cell(grid: GridContainer, w: float, b: Button, note: String, extra: Button = null) -> void:
	var cell: VBoxContainer = VBoxContainer.new()
	cell.add_theme_constant_override("separation", 4)
	cell.custom_minimum_size = Vector2(w, 0)
	grid.add_child(cell)
	cell.add_child(b)
	if extra != null:
		cell.add_child(extra)
	if note == "":
		return
	var l: Label = make_label(note, 16, DIM_COLOR)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(w, 0)
	cell.add_child(l)


## «Знаки цвета на лучах» (ColorMarks, ADR-030): да/нет, пишется в профиль и действует сразу.
var marks_button: Button = null


func _refresh_marks_button() -> void:
	if marks_button == null:
		return
	marks_button.text = tr("Знаки цвета на лучах: %s") % (tr("да") if Profile.read_color_marks(profile_path) else tr("нет"))


func _on_marks_pressed() -> void:
	var on: bool = not Profile.read_color_marks(profile_path)
	Profile.write_color_marks(on, profile_path)
	ColorMarks.set_on(on)
	_refresh_marks_button()


## «Звук»: громко → средне → тихо → выключен, пишется в профиль и действует сразу.
var sound_button: Button = null


func _refresh_sound_button() -> void:
	if sound_button == null:
		return
	sound_button.text = tr("Звук: %s") % Sfx.volume_name(Profile.read_sound(profile_path))


func _on_sound_pressed() -> void:
	var now: int = Profile.read_sound(profile_path)
	var next: int = now - 1 if now > 0 else Profile.SOUND_MAX
	Profile.write_sound(next, profile_path)
	Sfx.apply_volume(next)
	_refresh_sound_button()
	Sfx.play("pickup", -6.0)   # сразу слышно, как стало


## «Усталость и сон»: да/нет, пишется в профиль (Profile.read_fatigue).
var fatigue_button: Button = null


func _refresh_fatigue_button() -> void:
	if fatigue_button == null:
		return
	fatigue_button.text = tr("Усталость и сон: %s") % (tr("да") if Profile.read_fatigue(profile_path) else tr("нет"))


func _on_fatigue_pressed() -> void:
	Profile.write_fatigue(not Profile.read_fatigue(profile_path), profile_path)
	_refresh_fatigue_button()


## «Чат по сети» (docs/chat.md): фразы и текст → только фразы → выключен, пишется в профиль
## (Profile.read_chat). Настройка режет чат на этом устройстве и задаёт режим игры,
## которую с него создают.
var chat_button: Button = null


func _refresh_chat_button() -> void:
	if chat_button == null:
		return
	chat_button.text = tr("Чат по сети: %s") % ChatRules.mode_label(Profile.read_chat(profile_path))


func _on_chat_pressed() -> void:
	var now: int = Profile.read_chat(profile_path)
	var next: int = now - 1 if now > ChatRules.Mode.OFF else ChatRules.Mode.TEXT
	Profile.write_chat(next, profile_path)
	_refresh_chat_button()


## «Язык» (docs/adr/0013-localization.md): языки из i18n/languages.json по кругу, выбор
## пишется в профиль. «Language» в подписи — латиницей на любом языке: кто попал не в свой
## язык, найдёт кнопку. Надписи меню собраны на прежнем языке, поэтому после смены меню
## открывается заново — сразу на «Настройках».
var language_button: Button = null
## Экран, который откроет меню, собранное заново ("" — главный).
static var reopen_screen: String = ""


func _refresh_language_button() -> void:
	if language_button == null:
		return
	var code: String = Tr.language()
	# Незаконченный перевод помечен прямо на кнопке: строки под ней на странице уже нет места.
	var shown: String = Tr.name_of(code) if Tr.ready(code) else tr("%s — в работе") % Tr.name_of(code)
	language_button.text = tr("Язык · Language: %s") % shown
	language_button.tooltip_text = language_note()


## Подсказка кнопки «Язык»: какие переводы ещё в работе ("" — готовы все).
static func language_note() -> String:
	var unfinished: PackedStringArray = PackedStringArray()
	for code in Tr.languages():
		if not Tr.ready(code):
			unfinished.append(Tr.name_of(code))
	if unfinished.is_empty():
		return ""
	return Tr.s("%s — перевод ещё в работе: что не готово, остаётся по-русски.") % ", ".join(unfinished)


func _on_language_pressed() -> void:
	var code: String = Tr.next_language()
	Tr.set_language(code, false)
	Profile.write_language(code, profile_path)
	if get_tree().current_scene == self:
		reopen_screen = "settings"
		_paused_tree = false   # пауза и спрятанный HUD переходят новому меню как есть
		get_tree().reload_current_scene()
		return
	_refresh_language_button()   # меню внутри другой сцены (проверки): только подпись кнопки


## «Прокатов на карте» (docs/ski.md): 1 → 2 → 3 → 5 → 1, пишется в профиль
## (Profile.read_rentals). Действует в одиночной игре и в игре, созданной с этого устройства.
var rentals_button: Button = null


func _refresh_rentals_button() -> void:
	if rentals_button == null:
		return
	rentals_button.text = tr("Прокатов на карте: %d") % Profile.read_rentals(profile_path)


func _on_rentals_pressed() -> void:
	var choices: Array = Balance.RENTALS_CHOICES
	var at: int = choices.find(Profile.read_rentals(profile_path))
	Profile.write_rentals(int(choices[(at + 1) % choices.size()]), profile_path)
	_refresh_rentals_button()


## «Звать на телефон» (ADR-018 § 2.6): да/нет, память — в профиле (PhoneCalls). Выключено,
## пока не включили; включили — Android спросит разрешение на уведомления.
var calls_button: Button = null
const CALLS_TIP: String = "Игра позовёт уведомлением, когда хозяйство встанет без тебя: раз в день, после школы и до вечера."   # i18n: таблица


func _refresh_calls_button() -> void:
	if calls_button == null:
		return
	calls_button.text = tr("Звать на телефон: %s") % (tr("да") if PhoneSwitch.is_on() else tr("нет"))


func _on_calls_pressed() -> void:
	PhoneSwitch.set_on(not PhoneSwitch.is_on())
	_refresh_calls_button()


## «Запись прогона» (#318): да/нет, пишется в профиль. Путь к папке — в подписи кнопки.
var playtest_button: Button = null


func _refresh_playtest_button() -> void:
	if playtest_button == null:
		return
	var on: bool = Profile.read_playtest(profile_path)
	playtest_button.text = tr("Запись прогона: %s") % (tr("да") if on else tr("нет"))
	playtest_button.tooltip_text = ProjectSettings.globalize_path(PlaytestFiles.DIR)
	_refresh_playtest_files_button()


func _on_playtest_pressed() -> void:
	Profile.write_playtest(not Profile.read_playtest(profile_path), profile_path)
	_refresh_playtest_button()


## Кнопка к записям (#1473). На компьютере открывает папку записей в проводнике (её путь — в
## подсказке кнопки). На телефоне папка игры закрыта от проводника — кнопка кладёт последнюю
## запись в буфер обмена: вставить в письмо или чат.
var playtest_files_button: Button = null
## Папка записей и что делает кнопка: тесты подставляют свою папку и режим телефона.
var playtest_dir: String = PlaytestFiles.DIR
var playtest_copy: bool = OS.has_feature("mobile")


func _refresh_playtest_files_button() -> void:
	if playtest_files_button == null:
		return
	playtest_files_button.text = tr("Скопировать последнюю запись") if playtest_copy else tr("Открыть папку записей")
	playtest_files_button.tooltip_text = ProjectSettings.globalize_path(playtest_dir)


func _on_playtest_files_pressed() -> void:
	if not playtest_copy:
		var dir: String = ProjectSettings.globalize_path(playtest_dir)
		DirAccess.make_dir_recursive_absolute(dir)
		OS.shell_show_in_file_manager(dir, true)
		return
	var last: String = PlaytestFiles.latest_path(playtest_dir)
	if last == "":
		playtest_files_button.text = tr("Записей пока нет")
		return
	DisplayServer.clipboard_set(FileAccess.get_file_as_string(last))
	playtest_files_button.text = tr("Скопировано — вставьте в письмо или чат")


## Размер хотбара для подписи: из профиля, иначе умолчание экрана (ещё не записано).
func _hotbar_now() -> int:
	if profile.hotbar > 0:
		return Inventory.clamp_hotbar(profile.hotbar)
	return Inventory.default_hotbar(DisplayServer.is_touchscreen_available(), OS.get_cmdline_user_args())


## Тап по «Хотбар»: 6 ↔ 10, пишется в профиль. Уже идущий забег подхватывает размер сразу:
## ячейки 7–10 уходят в рюкзак, не влезло — под ноги.
func _on_hotbar_pressed() -> void:
	var n: int = Inventory.HOTBAR_MAX if _hotbar_now() <= Inventory.HOTBAR_MIN else Inventory.HOTBAR_MIN
	profile.hotbar = n
	profile.save_to(profile_path)
	var hero: Node = get_tree().get_first_node_in_group("player")
	if hero != null:
		hero.call("apply_hotbar_size", n)
	_refresh_hotbar_button()


## Тап по «Интерфейс»: следующий коэффициент по кругу, применяется сразу и пишется в профиль.
func _on_ui_scale_pressed() -> void:
	var v: float = UI.next_scale(UI.ui_scale)
	UI.set_ui_scale(v, false)
	profile.ui_scale = v
	profile.save_to(profile_path)
	_refresh_ui_scale_button()


func _look_row(i: int) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var prev_b: Button = _button("◀")
	prev_b.custom_minimum_size = Vector2(BUTTON_H, BUTTON_H)
	prev_b.pressed.connect(step_part.bind(i, -1))
	row.add_child(prev_b)
	var lbl: Label = make_label("", 17, Color(0.9, 0.93, 1.0))
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.tooltip_text = Profile.Look.NAMES[i]
	lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(lbl)
	var next_b: Button = _button("▶")
	next_b.custom_minimum_size = Vector2(BUTTON_H, BUTTON_H)
	next_b.pressed.connect(step_part.bind(i, 1))
	row.add_child(next_b)
	if i == Profile.Look.COLOR:
		color_swatch = ColorRect.new()
		color_swatch.custom_minimum_size = Vector2(20, 20)
		color_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(color_swatch)
		row.move_child(color_swatch, 1)
	look_labels.append(lbl)
	look_arrows.append(prev_b)
	look_arrows.append(next_b)
	return row


## Надпись меню: текст, кегль и цвет. Общая для меню, паузы и окна чата.
static func make_label(text: String, font_size: int, col: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	return l


func _button(text: String) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, BUTTON_H)
	b.focus_mode = Control.FOCUS_ALL
	return b


## Тема меню (кнопки, поля); ею же оформлена пауза в забеге (PauseMenu, #119).
static func make_theme() -> Theme:
	var th: Theme = Theme.new()
	th.default_font_size = 20
	var normal: StyleBoxFlat = _box(Color(0.10, 0.13, 0.20, 0.92), Color(0.25, 0.32, 0.45))
	var hover: StyleBoxFlat = _box(Color(0.15, 0.20, 0.30, 0.95), ACCENT.darkened(0.2))
	var pressed: StyleBoxFlat = _box(Color(0.08, 0.28, 0.26, 0.95), ACCENT)
	var disabled: StyleBoxFlat = _box(Color(0.08, 0.09, 0.12, 0.8), Color(0.18, 0.2, 0.26))
	var focus: StyleBoxFlat = _box(Color(0, 0, 0, 0), ACCENT)
	focus.draw_center = false
	for cls in ["Button"]:
		th.set_stylebox("normal", cls, normal)
		th.set_stylebox("hover", cls, hover)
		th.set_stylebox("pressed", cls, pressed)
		th.set_stylebox("hover_pressed", cls, pressed)
		th.set_stylebox("disabled", cls, disabled)
		th.set_stylebox("focus", cls, focus)
		th.set_color("font_color", cls, Color(0.92, 0.95, 1.0))
		th.set_color("font_hover_color", cls, Color(1, 1, 1))
		th.set_color("font_disabled_color", cls, Color(0.45, 0.48, 0.55))
	th.set_stylebox("normal", "LineEdit", _box(Color(0.05, 0.07, 0.11, 0.95), Color(0.25, 0.32, 0.45)))
	th.set_stylebox("focus", "LineEdit", focus)
	th.set_color("font_color", "LineEdit", Color(0.95, 0.97, 1.0))
	th.set_color("font_placeholder_color", "LineEdit", Color(0.5, 0.55, 0.65))
	return th


static func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(2)
	s.set_corner_radius_all(6)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


# ------------------------------------------------------------------ ФОН

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_stars = PackedVector2Array()
		queue_redraw()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		go_back()


## B геймпада (docs/adr/0032-gamepad.md) — «Назад», как у Android, но с главного экрана игра не
## закрывается: случайное нажатие не должно выбрасывать на рабочий стол.
func _input(event: InputEvent) -> void:
	if GamePad.button_of(event) != JOY_BUTTON_B or current_screen == "main" or not is_visible_in_tree():
		return
	go_back()
	get_viewport().set_input_as_handled()


## «Назад» Android (#149; application/config/quit_on_go_back = false): с сетевых экранов —
## как их кнопка «Назад» / «Отмена» / «Выйти», с главного — выход из игры. Открыто окно обмена
## («Поделиться», «Принять от друга») — «Назад» закрывает только его: с главного экрана игра
## закрывалась, хотя ребёнок хотел закрыть окно.
func go_back() -> void:
	if wait_cover != null or close_friend_panel():
		return   # игра просыпается (whole_game): нажатие уже принято
	match current_screen:
		"main":
			get_tree().quit()
		"connecting":
			connect_back_button.pressed.emit()
		"lobby":
			lobby_leave_button.pressed.emit()
		"host", "browser", "ip", "worlds":
			show_screen("together")
		"net_rules":
			_on_net_rules_back()
		"net_adults":
			show_screen("net_rules")
		"load":
			load_back()
		"workshop":
			show_screen("free")
		"atelier":
			atelier_done()
		_:
			show_screen("main")


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	# Небо: сверху ночь, к горизонту — сине-зелёная дымка.
	var top: Color = Color(0.03, 0.04, 0.08)
	var low: Color = Color(0.07, 0.13, 0.18)
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([top, top, low, low]))
	if _stars.is_empty():
		var srng: RandomNumberGenerator = RandomNumberGenerator.new()
		srng.seed = 9
		for i in 140:
			_stars.append(Vector2(srng.randf() * w, srng.randf() * h * 0.8))
	for i in _stars.size():
		var a: float = 0.25 + 0.5 * float((i * 37) % 11) / 10.0
		draw_rect(Rect2(_stars[i], Vector2(2, 2)), Color(0.8, 0.9, 1.0, a))
	# Рельеф у горизонта.
	var ground: PackedVector2Array = PackedVector2Array([Vector2(0, h)])
	for i in 33:
		var x: float = w * float(i) / 32.0
		ground.append(Vector2(x, h - 46.0 - 18.0 * sin(float(i) * 0.9) - 10.0 * sin(float(i) * 2.3)))
	ground.append(Vector2(w, h))
	draw_colored_polygon(ground, Color(0.06, 0.08, 0.10))


## Значок кнопки блестящих ниток (ателье): четырёхлучевая блёстка и искорка поменьше. Рисуется
## сам — шрифту знак «✦» не обещан.
class ShineIcon extends Control:
	var tint: Color = Color.WHITE

	func _draw() -> void:
		var c: Vector2 = size * 0.5 + Vector2(-2.0, 2.0)
		_star(c, 12.0, 3.5)
		_star(c + Vector2(10.0, -10.0), 5.0, 1.5)

	func _star(c: Vector2, r: float, w: float) -> void:
		draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(w, -w), c + Vector2(r, 0.0),
				c + Vector2(w, w), c + Vector2(0.0, r), c + Vector2(-w, w), c + Vector2(-r, 0.0), c + Vector2(-w, -w)]), tint)


## Живое превью: тот же Avatar.draw, что у героя в игре. Котик стоит на месте, дышит и
## поворачивается; раскладка (pose) — та же, что у стоящего героя (Player.body_layout, #58),
## это сверяет menu_test. Самого героя здесь нет: Player тянет за собой весь мир (#1516).
class AvatarPreview extends Node2D:
	var look: int = 0
	## Свой рисунок из ателье: полоски Atelier.runs (пусто — рисунка нет).
	var chest: Array = []
	## Шапка из ателье (ADR-010, А4): полоски Atelier.hat_runs.
	var hat: Array = []
	## Котик не вертится (экран ателье: рисунок сверяют с холстом, а холст не зеркалят).
	var still: bool = false
	var t: float = 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		Avatar.draw(self, pose(), look, {"breath": t, "stitch": chest, "hat_stitch": hat})

	## Раскладка стоящего котика: вид, сторона, фаза дыхания.
	func pose() -> Dictionary:
		return Avatar.layout(look, facing(), 0.0, t, 0.0, false, false)

	func facing() -> int:
		return 1 if still or int(t / TURN_EVERY) % 2 == 0 else -1


# ------------------------------------------------- СЕТЕВЫЕ ЭКРАНЫ (ADR-002 § 4.5, § 4.6; MP-H, #93)
## «Создать игру» (имя, сид, места, порт) → лобби хоста; «Найти игру» (ServerBrowser:
## поиск по локалке, несовместимые — серые с причиной) и «Подключиться по IP» (последние
## адреса из профиля) → «Подключение…» → лобби клиента; лобби: игроки с ником и видом,
## «Готов», «Старт» у хоста (когда готовы все). Сессию, готовность и старт ведёт NetLobby
## (scripts/net/net_lobby.gd, узел под /root — переживает смену сцены). Всё — кнопки
## и поля: тап по кнопке приходит кликом, поле открывает экранную клавиатуру.

## Имя игры: 1–NAME_MAX символов.
const NAME_MAX: int = 24
## Сколько последних адресов показывает «Подключиться по IP».
const RECENT_SHOWN: int = 5
## Ширина сетевых экранов, px при 1280×720.
const NET_W: float = 760.0
const LOBBY_PREVIEW_SCALE: float = 2.5
const ERR_COLOR: Color = Color(1.0, 0.55, 0.45)
const DIM_COLOR: Color = Color(0.6, 0.66, 0.76)
const READY_COLOR: Color = Color(0.45, 0.95, 0.6)

## Тесты (петля, без окна брандмауэра Windows): адрес привязки сервера и поиска,
## порт поиска хоста и цели запроса клиента ("ip:порт"; пусто — широковещательно).
var net_bind: String = "*"
var discovery_port: int = Net.DISCOVERY_PORT
var discovery_targets: PackedStringArray = PackedStringArray()

## Экраны: "main", "host", "browser", "ip", "connecting", "lobby".
var screens: Dictionary = {}
var current_screen: String = "main"
var main_page: Control = null
var lobby: NetLobby = null

# --- «Создать игру»
var host_name_edit: LineEdit
var host_seed_edit: LineEdit
var host_daily_button: Button
var host_port_edit: LineEdit
var slot_buttons: Array[Button] = []
var host_slots: int = 4
var host_error_label: Label
var host_ips_label: Label
var host_create_button: Button
# --- «Найти игру»
var browser: ServerBrowser
# --- «Подключиться по IP»
var ip_edit: LineEdit
var ip_error_label: Label
var ip_connect_button: Button
var recent_buttons: Array[Button] = []
var _recent_box: VBoxContainer
# --- «Подключение…»
var connect_label: Label
var connect_back_button: Button
# --- лобби
var lobby_title: Label
var lobby_info: Label
var lobby_status: Label
var lobby_list: VBoxContainer
var ready_button: Button
var start_button: Button
var lobby_leave_button: Button
## Строки игроков лобби по порядку слотов: {peer, nick, ready, look} (тесты сверяют).
var lobby_rows: Array = []

var _center: CenterContainer = null
var _pending_addr: String = ""
var _net_wired: bool = false


func _build_net_screens() -> void:
	screens["main"] = main_page
	_build_free_screen()       # детское меню: свободная игра
	_build_workshop_screen()   # мастерская (ADR-011): три слота креатива
	_build_atelier_screen()    # ателье (ADR-010): свой рисунок на грудке котика
	_build_together_screen()   # детское меню: вместе по сети
	_build_net_rules_screen()  # три правила перед первым входом в сеть
	_build_net_adults_screen() # взрослым: что делает игра по сети, правила и политика данных
	_build_worlds_screen()     # наши миры: карточки с открыткой и состоянием
	_build_settings_screen()   # детское меню: настройки
	_build_about_screen()      # об игре: версия, движок и лицензии (ADR-017 § 3.6)
	if _hero_page != null:
		screens["hero"] = _hero_page   # телефон: имя и вид героя
	_build_host_screen()
	_build_browser_screen()
	_build_ip_screen()
	_build_connecting_screen()
	_build_lobby_screen()
	_build_load_screen()   # #132
	_build_campaign_screen()   # ADR-004
	for k in screens:
		(screens[k] as Control).visible = k == "main"
	Net.session_started.connect(_on_net_started)
	Net.connection_failed.connect(_on_net_failed)
	Net.session_ended.connect(_on_net_ended)
	Net.roster_changed.connect(_refresh_lobby)
	if not Net.public_address_changed.is_connected(_refresh_lobby):
		Net.public_address_changed.connect(_refresh_lobby)
	_net_wired = true
	if NetLobby.last_reason != "":
		status_label.text = tr("Сеть: ") + Net.reason_shown(NetLobby.last_reason)
		NetLobby.last_reason = ""


func _unwire_net() -> void:
	if browser != null:
		browser.stop()
	if not _net_wired:
		return
	_net_wired = false
	Net.session_started.disconnect(_on_net_started)
	Net.connection_failed.disconnect(_on_net_failed)
	Net.session_ended.disconnect(_on_net_ended)
	Net.roster_changed.disconnect(_refresh_lobby)
	if lobby != null and is_instance_valid(lobby) and lobby.changed.is_connected(_refresh_lobby):
		lobby.changed.disconnect(_refresh_lobby)


func show_screen(screen: String) -> void:
	if not screens.has(screen):
		return
	if current_screen == "browser" and screen != "browser" and browser != null:
		browser.stop()
	if current_screen == "worlds" and screen != "worlds":
		_stop_world_probes()
	current_screen = screen
	if update_button != null:
		update_button.visible = _update_in_corner()
	if screen == "free":
		refresh_daily()   # ADR-023: день мог смениться, мир дня — появиться или уйти из слота
	if screen == "about":
		_fill_about()   # список лицензий — при первом открытии (ADR-017 § 3.6)
	for k in screens:
		(screens[k] as Control).visible = k == screen
	if screen != "main":
		status_label.text = ""
	_fit_menu()
	# Играют геймпадом или клавиатурой (GamePad.nav): на новом экране фокус — на первой кнопке,
	# иначе крестовине и стрелкам нечего двигать (кнопка прошлого экрана спряталась вместе с ним).
	if GamePad.nav:
		GamePad.focus_first(screens[screen])


func _net_page(title: String) -> VBoxContainer:
	var page: VBoxContainer = VBoxContainer.new()
	page.custom_minimum_size = Vector2(NET_W, 0)
	page.add_theme_constant_override("separation", 10)
	var t: Label = make_label(title, 34, ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(t)
	_center.add_child(page)
	return page


func _field_row(page: VBoxContainer, caption: String, ctrl: Control) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l: Label = make_label(caption, 19, Color(0.9, 0.93, 1.0))
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ctrl)
	page.add_child(row)


func _edit(placeholder: String) -> LineEdit:
	var e: LineEdit = LineEdit.new()
	e.placeholder_text = placeholder
	e.custom_minimum_size = Vector2(0, BUTTON_H)
	return e


func _buttons_row(page: VBoxContainer, list: Array) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	for b in list:
		(b as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	page.add_child(row)


func _back_button(to: String = "main") -> Button:
	var b: Button = _button("Назад")
	b.pressed.connect(show_screen.bind(to))
	return b


# ------------------------------------------------------------------ «СОЗДАТЬ ИГРУ»

func _build_host_screen() -> void:
	var page: VBoxContainer = _net_page("Создать игру")
	screens["host"] = page
	host_name_edit = _edit("Мурград <ник>")
	host_name_edit.max_length = NAME_MAX + 8
	_field_row(page, "Имя игры", host_name_edit)
	host_seed_edit = _edit("пусто — случайный мир")   # те же слова, что на экране «Свободная игра»
	# Мир дня (ADR-023): номер сегодняшнего мира — в поле одним нажатием.
	host_daily_button = _button("Мир дня")
	host_daily_button.tooltip_text = "Сегодня у всех котиков один и тот же мир: его номер — дата"
	host_daily_button.pressed.connect(fill_host_daily)
	var seed_row: HBoxContainer = HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 12)
	host_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_row.add_child(host_seed_edit)
	seed_row.add_child(host_daily_button)
	_field_row(page, "Номер мира", seed_row)
	var slots_row: HBoxContainer = HBoxContainer.new()
	slots_row.add_theme_constant_override("separation", 10)
	var group: ButtonGroup = ButtonGroup.new()
	for n in range(2, Balance.MP_MAX_PLAYERS + 1):
		var b: Button = _button(str(n))
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(set_slots.bind(n))
		slots_row.add_child(b)
		slot_buttons.append(b)
	_field_row(page, "Мест", slots_row)
	host_port_edit = _edit(str(Net.GAME_PORT))
	host_port_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_field_row(page, "Порт", host_port_edit)
	_build_host_load_row(page)   # #132: мир — новый или из сохранения
	host_mode_button = _button("")   # ADR-004: свободная игра или глава кампании
	host_mode_button.pressed.connect(cycle_host_mode)
	_field_row(page, "Режим", host_mode_button)
	host_fair_box = _fair_button()
	page.add_child(host_fair_box)
	host_error_label = make_label("", 15, ERR_COLOR)
	host_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host_error_label.custom_minimum_size = Vector2(NET_W, 22)
	page.add_child(host_error_label)
	host_ips_label = make_label("", 16, DIM_COLOR)
	host_ips_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host_ips_label.custom_minimum_size = Vector2(NET_W, 0)
	page.add_child(host_ips_label)
	host_create_button = _button("Создать")
	host_create_button.pressed.connect(create_game)
	_buttons_row(page, [_back_button("together"), host_create_button])


func show_host_form() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	host_name_edit.text = (tr("Мурград ") + profile.nick).substr(0, NAME_MAX)
	host_seed_edit.text = ""
	host_daily_filled = 0
	clear_host_load()   # #132
	set_host_mission("")   # ADR-004
	host_port_edit.text = str(profile.port)
	set_slots(Balance.MP_MAX_PLAYERS)
	host_error_label.text = ""
	var ips: PackedStringArray = LanDiscovery.private_ipv4()
	host_ips_label.text = (tr("Ваши адреса в локальной сети: ") + ", ".join(ips)) if not ips.is_empty() \
			else tr("Адресов в локальной сети не видно — подключиться смогут только с этого компьютера")
	show_screen("host")


## «Мир дня» в форме «Создать игру»: номер сегодняшнего мира — в поле сида. Сетевая игра на
## нём — тот же мир, что у всех сегодня в одиночной, и с заданием дня — общим (ADR-023, § 8).
## Сид закрыт (игра из сохранения, глава кампании) — кнопка серая: мир там уже выбран.
func fill_host_daily() -> void:
	if host_seed_edit.editable:
		host_daily_filled = DailyWorld.number(DailyWorld.today())
		host_seed_edit.text = str(host_daily_filled)


## Номер мира дня, который кнопка «Мир дня» положила в поле формы хоста (0 — не клала).
var host_daily_filled: int = 0


## Сетевая игра из формы «Создать игру» — на мире дня с заданием (ADR-023, § 8): номер мира —
## тот, что положила кнопка «Мир дня» (filled), игра новая и не глава. Итог — номер мира дня
## для Net.session["daily"] или 0: номер набран руками или поправлен после кнопки (как и в
## одиночной, задания там нет), мир из сохранения (его задание — в файле) или глава.
static func host_daily_of(sd: int, filled: int, mission: String, load_slot: String) -> int:
	if filled <= 0 or sd != filled or mission != "" or load_slot != "":
		return 0
	return filled if not DailyWorld.date_of(filled).is_empty() else 0


func _refresh_host_daily() -> void:
	if host_daily_button != null and host_seed_edit != null:
		host_daily_button.disabled = not host_seed_edit.editable
	# В главе ярмарки нет, а мир из сохранения помнит своё правило.
	if host_fair_box != null and host_seed_edit != null:
		host_fair_box.disabled = not host_seed_edit.editable


func set_slots(n: int) -> void:
	host_slots = clampi(n, 2, Balance.MP_MAX_PLAYERS)
	for b in slot_buttons:
		b.set_pressed_no_signal(int(b.text) == host_slots)


## Проверка формы хоста (чистая функция — её таблицу проверяет menu_test).
## Итог: {ok, error, name, seed (−1 — случайный), slots, port}.
static func host_form(name_text: String, seed_text: String, slots: int, port_text: String) -> Dictionary:
	var res: Dictionary = {"ok": false, "error": "", "name": "", "seed": -1, "slots": slots, "port": 0}
	var nm: String = name_text.strip_edges()
	if nm.is_empty():
		res["error"] = Tr.s("Имя игры: пусто")
		return res
	if nm.length() > NAME_MAX:
		res["error"] = Tr.s("Имя игры: длиннее %d символов") % NAME_MAX
		return res
	for i in nm.length():
		if nm.unicode_at(i) < 0x20:
			res["error"] = Tr.s("Имя игры: недопустимый символ")
			return res
	if not ChatFilter.is_clean(nm):   # название видят в списке игр — как ник (docs/chat.md)
		res["error"] = Tr.s("Имя игры: такое название не подойдёт — придумай другое")
		return res
	if slots < 2 or slots > Balance.MP_MAX_PLAYERS:
		res["error"] = Tr.s("Мест: от 2 до %d") % Balance.MP_MAX_PLAYERS
		return res
	var pt: String = port_text.strip_edges()
	var port: int = Net.GAME_PORT
	if pt != "":
		if not pt.is_valid_int():
			res["error"] = Tr.s("Порт: нужно число")
			return res
		port = int(pt)
	if port < 1024 or port > 65535:
		res["error"] = Tr.s("Порт: от 1024 до 65535")
		return res
	if port == Net.DISCOVERY_PORT:
		res["error"] = Tr.s("Порт %d занят поиском игр — выберите другой") % Net.DISCOVERY_PORT
		return res
	var sd: int = int(session_for(seed_text, false)["seed"])
	if sd < -1 or (sd == -1 and seed_text.strip_edges() != ""):
		sd = sd & 0x7FFFFFFF        # клиентам нужен сид ≥ 0 (main.gd: --seed=)
	res["ok"] = true
	res["name"] = nm
	res["seed"] = sd
	res["port"] = port
	return res


## «Создать»: сервер, ответчик поиска и лобби хоста.
func create_game() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	var f: Dictionary = host_form(host_name_edit.text, host_seed_edit.text, host_slots, host_port_edit.text)
	if not bool(f["ok"]):
		host_error_label.text = String(f["error"])
		return
	if not await whole_game():
		return
	var sd: int = int(f["seed"]) if int(f["seed"]) >= 0 else int(_rng.randi() & 0x7FFFFFFF)
	if host_mission != "":
		sd = Chapters.SEED   # ADR-004: глава — на мире кампании
	var daily: int = host_daily_of(sd, host_daily_filled, host_mission, host_load_slot)
	# Номер — суббота края дня (ADR-023, § 9): мир хоста начнётся в краю недели. Сид и биом
	# идут клиентам в приветствии; номер мира (дата) — в сессии, его помнит котолёт.
	var krai: Dictionary = DailyWorld.krai_session({"mode": "host", "seed": sd}) \
			if host_mission == "" and host_load_slot == "" and int(f["seed"]) >= 0 else {}
	if krai.has("krai"):
		sd = int(krai["seed"])
	profile.port = int(f["port"])
	profile.save_to(profile_path)
	_publish_profile()
	_use_lobby()
	# Игра через интернет: роутер сам откроет порт (UPnP), в лобби — адрес для друзей.
	# Тесты и привязка к петле — без роутера.
	Net.dedicated = false
	Net.upnp_wanted = net_bind == "*"
	# Чат своей игры — как в настройке «Чат по сети» на этом устройстве (docs/chat.md).
	Net.chat_mode = ChatRules.mode_for_host(OS.get_cmdline_user_args(), false, Profile.read_chat(profile_path))
	# Рисунки из ателье в своей игре — как в настройке «Рисунки других котиков».
	Net.patterns = Atelier.host_allows(OS.get_cmdline_user_args(), Atelier.read_show(profile_path))
	if lobby.host(int(f["port"]), net_bind, sd, String(f["name"]), int(f["slots"]), discovery_port) != OK:
		host_error_label.text = tr("Не удалось создать игру: ") + Net.reason_shown(NetLobby.last_reason)
		lobby.queue_free()
		lobby = null
		return
	if host_mission != "":   # ADR-004: глава кампании — main.gd строит её базу, клиентам — в приветствии
		Net.session["mission"] = host_mission
	elif host_load_slot != "":   # #132: при «Старт» хост грузит слот (main.gd → SaveFiles.load_net, MP-I)
		Net.session["load"] = host_load_slot
	elif daily > 0:   # ADR-023, § 8: мир дня с заданием — общим, его считает хост
		Net.session["daily"] = daily
	if host_mission == "" and host_load_slot == "":
		Net.session["fair"] = host_fair_box.button_pressed
	if krai.has("krai"):
		Net.session["krai"] = String(krai["krai"])
		Net.session["home"] = int(krai["home"])
		Net.session["biome"] = String(krai["krai"])
	show_screen("lobby")
	_refresh_lobby()


func _use_lobby() -> void:
	lobby = NetLobby.ensure(get_tree())
	if not lobby.changed.is_connected(_refresh_lobby):
		lobby.changed.connect(_refresh_lobby)


# ------------------------------------------------------------------ «НАШИ МИРЫ»

## Как часто заново спрашивать миры, пока экран открыт, с.
const WORLDS_REFRESH: float = 20.0
## Карточек на экране без прокрутки и зазор между ними, px.
const WORLDS_ON_SCREEN: int = 4
const WORLDS_GAP: int = 10


## Экран «Наши миры» (WorldList): карточка на мир — открытка, название и состояние по пробе
## (ServerProbe). Тап по карточке — войти.
func _build_worlds_screen() -> void:
	var page: VBoxContainer = _net_page("Наши миры")
	screens["worlds"] = page
	# Паспорт котика (ADR-009, К6; #1346): сколько миров уже со штампом — цель «облети все».
	worlds_passport = make_label("", 17, Color(1.0, 0.86, 0.55))
	worlds_passport.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	worlds_passport.custom_minimum_size = Vector2(NET_W, 0)
	page.add_child(worlds_passport)
	# Карточки — в своей колонке: миров больше WORLDS_ON_SCREEN — колонка листается.
	_worlds_scroll = ScrollContainer.new()
	_worlds_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(_worlds_scroll)
	_worlds_box = VBoxContainer.new()
	_worlds_box.add_theme_constant_override("separation", WORLDS_GAP)
	_worlds_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_worlds_scroll.add_child(_worlds_box)
	_fill_world_cards()
	worlds_note = make_label("", 16, DIM_COLOR)
	worlds_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	worlds_note.custom_minimum_size = Vector2(NET_W, 44)
	page.add_child(worlds_note)
	_worlds_timer = Timer.new()
	_worlds_timer.wait_time = WORLDS_REFRESH
	_worlds_timer.timeout.connect(refresh_worlds)
	page.add_child(_worlds_timer)
	var again: Button = _button("Обновить")
	again.pressed.connect(refresh_worlds)
	_buttons_row(page, [_back_button("together"), again])


## Карточки и пробы по списку меню (WorldList.current): миры игры и те, о которых рассказал
## сервер (соседи по созвездию). Прежние карточки убираются.
func _fill_world_cards() -> void:
	for p in world_probes:
		p.cancel()
		p.queue_free()
	for c in world_cards:
		_worlds_box.remove_child(c)
		c.queue_free()
	world_cards.clear()
	world_probes.clear()
	var list: Array = WorldList.current()["worlds"]
	var stamps: Dictionary = Passport.stamps(profile_path)
	for i in list.size():
		var card: WorldCard = WorldCard.new()
		card.custom_minimum_size = Vector2(NET_W, WorldCard.H)
		card.setup(list[i])
		card.stamped_at = int(stamps.get(String((list[i] as Dictionary).get("id", "")), 0))
		card.pressed.connect(_on_world_card.bind(i))
		_worlds_box.add_child(card)
		world_cards.append(card)
		var probe: ServerProbe = ServerProbe.new()
		probe.finished.connect(_on_world_probe.bind(i))
		_worlds_scroll.add_child(probe)
		world_probes.append(probe)
	var shown: int = clampi(list.size(), 1, WORLDS_ON_SCREEN)
	_worlds_scroll.custom_minimum_size = Vector2(NET_W, float(shown) * WorldCard.H + float(shown - 1) * float(WORLDS_GAP))
	if worlds_passport != null:
		worlds_passport.text = Passport.line(Passport.count_in(list, profile_path), list.size())


## Сервер назвал новых соседей (или перестал называть прежних): карточки перестраиваются,
## а что уже известно о мирах — остаётся на них.
func _refill_world_cards(ask: bool = true) -> void:
	var seen: Dictionary = {}
	for c in world_cards:
		seen[String(c.world.get("id", ""))] = c.probe
	_fill_world_cards()
	for c in world_cards:
		var id: String = String(c.world.get("id", ""))
		if seen.has(id):
			c.set_probe(seen[id])
	if ask and current_screen == "worlds":
		refresh_worlds()


func show_worlds() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	_refresh_passport()
	worlds_note.add_theme_color_override("font_color", DIM_COLOR)
	worlds_note.text = "Выбери мир. «Спит» — сервер выключен или обновляется: загляни через пять минут."
	show_screen("worlds")
	refresh_worlds()
	_worlds_timer.start()


## Штампы паспорта на карточках и строка над ними — из профиля: котик мог прилететь в мир,
## пока экран был закрыт.
func _refresh_passport() -> void:
	var stamps: Dictionary = Passport.stamps(profile_path)
	var helped: Dictionary = Passport.helped(profile_path)
	var list: Array = []
	for c in world_cards:
		var id: String = String(c.world.get("id", ""))
		c.stamped_at = int(stamps.get(id, 0))
		c.helped = c.stamped_at > 0 and helped.has(id)   # звёздочка за помощь соседу (ADR-009, К6)
		list.append(c.world)
	worlds_passport.text = Passport.line(Passport.count_in(list, profile_path), list.size())


## Спросить все миры заново: кто в сети, сколько там котиков и та ли версия.
func refresh_worlds() -> void:
	for i in world_cards.size():
		var w: Dictionary = world_cards[i].world
		if not world_probes[i].busy():
			world_probes[i].start(String(w["host"]), int(w["port"]))


func _stop_world_probes() -> void:
	if _worlds_timer != null:
		_worlds_timer.stop()
	for p in world_probes:
		p.cancel()


func _on_world_probe(res: Dictionary, i: int) -> void:
	if i < 0 or i >= world_cards.size():
		return
	var card: WorldCard = world_cards[i]
	card.set_probe(res)
	# Мир из списка игры назвал соседей по созвездию — их карточки встают рядом (в этом же
	# кадре нельзя: мы внутри сигнала пробы, которую перестройка сотрёт).
	if bool(res.get("links_known", false)) and WorldList.learn(String(card.world.get("id", "")), res.get("links", [])):
		_refill_world_cards.call_deferred()


## Тап по карточке мира: в сети и версия та — входим; иначе говорим, почему нет.
func _on_world_card(i: int) -> void:
	if i < 0 or i >= world_cards.size():
		return
	var card: WorldCard = world_cards[i]
	var w: Dictionary = card.world
	var r: Dictionary = card.probe
	if r.is_empty():
		_worlds_say(tr("Ещё спрашиваю «%s» — секунду…") % tr(String(w["title"])), false)
		return
	if not WorldList.can_join(r):
		var why: String = tr(String(r.get("why", "")))   # причина пробы — ключ (ServerProbe)
		if ServerProbe.lost(r):
			why = tr("не дозвались. Проверь, есть ли интернет, — спрашиваю ещё раз")
		elif not bool(r.get("online", false)):
			why = tr("мир спит: сервер выключен или обновляется. Загляни через пять минут")
		_worlds_say("%s: %s." % [Tr.quote(tr(String(w["title"]))), why], true)
		refresh_worlds()
		return
	ip_edit.text = "%s:%d" % [String(w["host"]), int(w["port"])]
	connect_by_ip()


func _worlds_say(text: String, warn: bool) -> void:
	worlds_note.add_theme_color_override("font_color", ERR_COLOR if warn else DIM_COLOR)
	worlds_note.text = text


# ------------------------------------------------------------------ «НАЙТИ ИГРУ»

func _build_browser_screen() -> void:
	var page: VBoxContainer = _net_page("Найти игру")
	screens["browser"] = page
	var note: Label = make_label("Игры в этой локальной сети (Wi-Fi). Серые — другая версия или нет мест.",
			16, DIM_COLOR)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(NET_W, 0)
	page.add_child(note)
	browser = ServerBrowser.new(NET_W)
	browser.join_requested.connect(func(ip: String, port: int) -> void:
			connect_to(ip, port, ip if port == Net.GAME_PORT else "%s:%d" % [ip, port]))
	page.add_child(browser)
	var refresh_b: Button = _button("Обновить")
	refresh_b.pressed.connect(func() -> void: browser.refresh())
	var by_ip: Button = _button("По IP")
	by_ip.pressed.connect(show_ip)
	_buttons_row(page, [_back_button("together"), refresh_b, by_ip])


func show_browser() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	show_screen("browser")
	var err: Error = browser.start(discovery_port, net_bind, discovery_targets)
	if err != OK:
		status_label.text = tr("Поиск недоступен (%s) — подключитесь по IP") % error_string(err)


# ------------------------------------------------------------------ «ПОДКЛЮЧИТЬСЯ ПО IP»

func _build_ip_screen() -> void:
	var page: VBoxContainer = _net_page("Подключиться по IP")
	screens["ip"] = page
	ip_edit = _edit("192.168.1.20, 192.168.1.20:24642 или имя:порт")
	ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	ip_edit.text_submitted.connect(func(_t: String) -> void: connect_by_ip())
	page.add_child(ip_edit)
	ip_error_label = make_label("", 15, ERR_COLOR)
	ip_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ip_error_label.custom_minimum_size = Vector2(NET_W, 22)
	page.add_child(ip_error_label)
	page.add_child(make_label("Недавние адреса", 18, ACCENT))
	_recent_box = VBoxContainer.new()
	_recent_box.add_theme_constant_override("separation", 6)
	page.add_child(_recent_box)
	var hint: Label = make_label((tr("Адрес хоста виден на его экране лобби. Порт по умолчанию — %d. Сервер в интернете "
			+ "(Playit и другие туннели) — имя с портом: %s; ссылку https://… можно вставить целиком."))
			% [Net.GAME_PORT, ADDR_EXAMPLE], 15, DIM_COLOR)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(NET_W, 0)
	page.add_child(hint)
	ip_connect_button = _button("Подключиться")
	ip_connect_button.pressed.connect(connect_by_ip)
	_buttons_row(page, [_back_button("together"), ip_connect_button])


func show_ip() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	ip_error_label.text = ""
	if ip_edit.text.strip_edges() == "" and not profile.recent_ips.is_empty():
		ip_edit.text = profile.recent_ips[0]
	for b in recent_buttons:
		b.queue_free()
	recent_buttons.clear()
	for k in mini(RECENT_SHOWN, profile.recent_ips.size()):
		var addr: String = profile.recent_ips[k]
		var b: Button = _button(addr)
		b.pressed.connect(func() -> void:
				ip_edit.text = addr
				connect_by_ip())
		_recent_box.add_child(b)
		recent_buttons.append(b)
	if recent_buttons.is_empty():
		var none: Button = _button("пока нет")
		none.disabled = true
		_recent_box.add_child(none)
		recent_buttons.append(none)
	show_screen("ip")


## Пример адреса в подсказках: имя туннеля Playit с портом (#436).
const ADDR_EXAMPLE: String = "woody-vie.tun.ply.gg:51164"
## Формат адреса для сообщений об ошибке: %s — пример (addr_format).
const ADDR_FORMAT: String = "имя:порт или IPv4:порт, например %s"   # i18n: таблица
## Сколько ждать ответа DNS на имя хоста, мс.
const DNS_TIMEOUT_MS: int = 6000


## Формат адреса вместе с примером — на языке игрока.
static func addr_format() -> String:
	return Tr.s(ADDR_FORMAT) % ADDR_EXAMPLE


## Разбор адреса «Подключиться по IP» (чистая функция — таблица в menu_test):
## IPv4[:порт] или имя хоста[:порт]. Ссылку вставляют целиком (#436): схема «https://»,
## «udp://» и хвост «/…» отбрасываются. Итог: {ok, host, port, error}.
static func parse_address(text: String, default_port: int = Net.GAME_PORT) -> Dictionary:
	var res: Dictionary = {"ok": false, "host": "", "port": default_port, "error": ""}
	var s: String = text.strip_edges()
	var scheme: int = s.find("://")
	if scheme > 0 and s.substr(0, scheme).is_valid_identifier():
		s = s.substr(scheme + 3)
	var slash: int = s.find("/")
	if slash >= 0:
		s = s.substr(0, slash)
	s = s.strip_edges()
	if s.is_empty():
		res["error"] = Tr.s("введите адрес: %s") % addr_format()
		return res
	if s.count(":") > 1 or s.begins_with("["):
		res["error"] = Tr.s("IPv6 не поддерживается — введите IPv4 или %s") % addr_format()
		return res
	var h: String = s
	var colon: int = s.find(":")
	if colon >= 0:
		h = s.substr(0, colon)
		var ps: String = s.substr(colon + 1)
		if not ps.is_valid_int() or ps.begins_with("+") or ps.begins_with("-") \
				or int(ps) < 1 or int(ps) > 65535:
			res["error"] = Tr.s("порт — число от 1 до 65535")
			return res
		res["port"] = int(ps)
	if h.is_empty():
		res["error"] = Tr.s("нет адреса перед «:»")
		return res
	if LanDiscovery.is_ipv4(h):
		res["ok"] = true
		res["host"] = h
		return res
	var numeric: bool = true
	for i in h.length():
		if not (h[i] == "." or h[i].is_valid_int()):
			numeric = false
			break
	if numeric:
		res["error"] = Tr.s("неверный IPv4: нужно четыре числа 0–255 через точку")
		return res
	if not _valid_hostname(h):
		res["error"] = Tr.s("недопустимый адрес «%s» — нужно %s") % [h, addr_format()]
		return res
	res["ok"] = true
	res["host"] = h.to_lower()
	return res


static func _valid_hostname(h: String) -> bool:
	if h.length() > 253:
		return false
	for label in h.split("."):
		if label.is_empty() or label.length() > 63 or label.begins_with("-") or label.ends_with("-"):
			return false
		for i in label.length():
			var u: int = label.unicode_at(i)
			if not ((u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) or (u >= 0x61 and u <= 0x7A)
					or u == 0x2D):
				return false
	return true


func connect_by_ip() -> void:
	var a: Dictionary = parse_address(ip_edit.text)
	if not bool(a["ok"]):
		ip_error_label.text = tr("Адрес: ") + String(a["error"])
		return
	ip_error_label.text = ""
	var host: String = String(a["host"])
	var port: int = int(a["port"])
	var remember: String = host if port == Net.GAME_PORT else "%s:%d" % [host, port]
	if LanDiscovery.is_ipv4(host):
		connect_to(host, port, remember)
		return
	# Имя хоста (Playit и другие туннели, #436): DNS в фоне — меню не замирает, «Отмена»
	# работает. Ошибка имени — своё сообщение, не «хост не отвечает».
	_dns_seq += 1
	var seq: int = _dns_seq
	connect_label.add_theme_color_override("font_color", Color(0.9, 0.93, 1.0))
	connect_label.text = tr("Ищу адрес «%s»…") % host
	connect_back_button.text = "Отмена"
	show_screen("connecting")
	var ip: String = await _resolve_ipv4(host)
	if seq != _dns_seq or not screens["connecting"].visible:
		return   # отменили или начали заново
	if ip.begins_with("!"):
		_show_ip_error(ip.substr(1))
		return
	connect_to(ip, port, remember)


## Номер текущего поиска имени: «Отмена» и новый поиск делают старый ответ ненужным.
var _dns_seq: int = 0


## IPv4 имени хоста без заморозки меню. Ошибка — строка с «!» в начале.
func _resolve_ipv4(host: String) -> String:
	var id: int = IP.resolve_hostname_queue_item(host, IP.TYPE_IPV4)
	if id == IP.RESOLVER_INVALID_ID:
		var direct: String = IP.resolve_hostname(host, IP.TYPE_IPV4)
		return direct if direct != "" else "!" + tr("имя «%s» не найдено (DNS) — проверь адрес и интернет") % host
	var t0: int = Time.get_ticks_msec()
	while IP.get_resolve_item_status(id) == IP.RESOLVER_STATUS_WAITING:
		if Time.get_ticks_msec() - t0 > DNS_TIMEOUT_MS:
			IP.erase_resolve_item(id)
			return "!" + tr("DNS не ответил за %d с — проверь интернет") % (DNS_TIMEOUT_MS / 1000)
		await get_tree().process_frame
	var status: int = IP.get_resolve_item_status(id)
	var ip: String = IP.get_resolve_item_address(id) if status == IP.RESOLVER_STATUS_DONE else ""
	IP.erase_resolve_item(id)
	if ip == "" or not LanDiscovery.is_ipv4(ip):
		if IP.resolve_hostname(host, IP.TYPE_IPV6) != "":
			return "!" + tr("у «%s» только IPv6-адрес, а игра подключается по IPv4") % host
		return "!" + tr("имя «%s» не найдено (DNS) — проверь адрес и интернет") % host
	return ip


## Кому обновляться, если версии разные (причина приходит от хоста, #436): протокол или
## сборка хоста старше — обновить сервер, младше — свою игру. Иначе "".
static func version_hint(reason: String) -> String:
	# Причину хост присылает по-русски (Net.check_hello): её разбирают как есть.
	if not reason.begins_with("версии разные"):   # i18n: нет
		return ""
	var re: RegEx = RegEx.create_from_string("(?:протокол хоста|хост) ([0-9.]+|dev), у вас ([0-9.]+|dev)")   # i18n: нет
	var m: RegExMatch = re.search(reason)
	if m == null:
		return ""
	var c: int = _version_cmp(m.get_string(1), m.get_string(2))
	if c < 0:
		return Tr.s("У хоста версия старее — пусть обновит игру или сервер.")
	if c > 0:
		return Tr.s("У тебя версия старее — обнови игру (ссылка «скачать» внизу главного меню).")
	return ""


## Сравнение версий «0.13.18» и номеров протокола: −1, 0, 1. «dev» — неизвестно (0).
static func _version_cmp(a: String, b: String) -> int:
	if a == "dev" or b == "dev":
		return 0
	var pa: PackedStringArray = a.split(".")
	var pb: PackedStringArray = b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x: int = int(pa[i]) if i < pa.size() else 0
		var y: int = int(pb[i]) if i < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0


## Ошибка адреса: назад на экран «По IP», причина под полем.
func _show_ip_error(text: String) -> void:
	ip_error_label.text = tr("Адрес: ") + text
	show_screen("ip")


# ------------------------------------------------------------------ ПОДКЛЮЧЕНИЕ

func _build_connecting_screen() -> void:
	var page: VBoxContainer = _net_page("Подключение")
	screens["connecting"] = page
	connect_label = make_label("", 20, Color(0.9, 0.93, 1.0))
	connect_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	connect_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	connect_label.custom_minimum_size = Vector2(NET_W, 80)
	page.add_child(connect_label)
	connect_back_button = _button("Отмена")
	connect_back_button.pressed.connect(leave_session)
	_buttons_row(page, [connect_back_button])


## Войти в игру ip:port; remember — что записать в «Недавние» при успехе.
func connect_to(ip: String, port: int, remember: String = "") -> void:
	if Net.nick_error(nick_edit.text) != "" or not await whole_game():
		return
	profile.save_to(profile_path)
	_publish_profile()
	_pending_addr = remember
	connect_label.add_theme_color_override("font_color", Color(0.9, 0.93, 1.0))
	connect_label.text = tr("Подключение к %s:%d…") % [ip, port]
	connect_back_button.text = "Отмена"
	show_screen("connecting")
	_use_lobby()
	if lobby.join(ip, port) != OK:
		_on_net_failed(NetLobby.last_reason)


func _on_net_started() -> void:
	if not Net.is_client():
		return
	if _pending_addr != "":
		profile.remember_ip(_pending_addr)
		profile.save_to(profile_path)
		_pending_addr = ""
	show_screen("lobby")
	_refresh_lobby()


func _on_net_failed(reason: String) -> void:
	_pending_addr = ""
	lobby = null
	connect_label.add_theme_color_override("font_color", ERR_COLOR)
	connect_label.text = tr("Ошибка: ") + Net.reason_shown(reason)   # причина — код Net.R_* или строка хоста
	var vh: String = version_hint(reason)
	if vh != "":
		connect_label.text += "\n" + vh
	if reason == Net.R_NO_HOST:
		# Адрес верный, но по UDP никто не ответил (#436): чаще всего сервер выключен, порт
		# закрыт для UDP или сеть (школа, работа, мобильный) режет UDP.
		connect_label.text += (tr("\nИгра ходит по UDP. Проверь, что сервер запущен и порт открыт для UDP "
				+ "(в Playit — туннель UDP или TCP+UDP). В некоторых сетях UDP закрыт — попробуй другую сеть."))
	connect_back_button.text = "Назад"
	show_screen("connecting")


func _on_net_ended(reason: String) -> void:
	lobby = null
	show_screen("main")
	if reason != "":
		status_label.text = tr("Сеть: ") + Net.reason_shown(reason)


## «Отмена» / «Выйти» / «Закрыть игру»: конец сессии, главный экран.
func leave_session() -> void:
	if Net.is_online():
		Net.leave()
	elif lobby != null and is_instance_valid(lobby):
		lobby.queue_free()
	lobby = null
	show_screen("main")


# ------------------------------------------------------------------ ЛОББИ

func _build_lobby_screen() -> void:
	var page: VBoxContainer = _net_page("Лобби")
	screens["lobby"] = page
	lobby_title = page.get_child(0) as Label
	lobby_info = make_label("", 18, Color(1.0, 0.88, 0.55))
	lobby_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_info.custom_minimum_size = Vector2(NET_W, 0)
	page.add_child(lobby_info)
	lobby_list = VBoxContainer.new()
	lobby_list.add_theme_constant_override("separation", 4)
	lobby_list.custom_minimum_size = Vector2(NET_W, 4 * 66.0)
	page.add_child(lobby_list)
	lobby_status = make_label("", 16, DIM_COLOR)
	lobby_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_status.custom_minimum_size = Vector2(NET_W, 22)
	page.add_child(lobby_status)
	lobby_leave_button = _button("Выйти")
	lobby_leave_button.pressed.connect(leave_session)
	ready_button = _button("Готов")
	ready_button.pressed.connect(toggle_ready)
	start_button = _button("Старт")
	start_button.pressed.connect(start_game)
	_buttons_row(page, [lobby_leave_button, ready_button, start_button])


func toggle_ready() -> void:
	if lobby != null and is_instance_valid(lobby):
		lobby.set_ready(not lobby.my_ready)


func start_game() -> void:
	if lobby != null and is_instance_valid(lobby) and lobby.start_game():
		_refresh_lobby()


func _refresh_lobby() -> void:
	if lobby == null or not is_instance_valid(lobby) or not Net.is_online():
		return
	var host: bool = Net.is_host()
	lobby_title.text = String(Net.session.get("session_name", tr("Лобби")))
	var port: int = int(Net.session.get("port", Net.GAME_PORT))
	if host:
		var ips: PackedStringArray = LanDiscovery.private_ipv4() if net_bind == "*" \
				else PackedStringArray([net_bind])
		var addrs: PackedStringArray = PackedStringArray()
		for ip in ips:
			addrs.append("%s:%d" % [ip, port] if port != Net.GAME_PORT else ip)
		lobby_info.text = (tr("В локальной сети: «По IP» → ") + ", ".join(addrs)) if not addrs.is_empty() \
				else tr("Адресов в локальной сети нет — войти можно только с этого компьютера")
		if Net.public_note != "":
			lobby_info.text += "\n" + Net.public_note
		if lobby.discovery_error != "":
			lobby_info.text += "\n" + lobby.discovery_error
	else:
		lobby_info.text = tr("Хост: %s:%d") % [String(Net.session.get("host_ip", "?")), port]
	# Игроки: превью вида, ник, готовность.
	for c in lobby_list.get_children():
		c.queue_free()
	lobby_rows.clear()
	var waiting: Array = []
	for e in Net.roster():
		if (int(e["look"]) & 0xFFFF) == Net.SERVER_LOOK:
			continue   # выделенный сервер — не игрок
		var peer: int = int(e["peer"])
		var rdy: bool = lobby.is_ready(peer)
		lobby_rows.append({"peer": peer, "nick": String(e["nick"]), "ready": rdy, "look": int(e["look"])})
		lobby_list.add_child(_lobby_row(e, rdy))
		if not rdy:
			waiting.append(String(e["nick"]))
	var n: int = Net.peers.size()
	var cap: String = "%d/%d" % [n, Net.max_players] if host else "%d" % n
	lobby_leave_button.text = tr("Закрыть игру") if host else tr("Выйти")
	ready_button.visible = not host
	start_button.visible = host
	if host:
		start_button.disabled = not lobby.can_start()
		if lobby.is_entering():
			lobby_status.text = "Мир строится…"
		elif waiting.is_empty():
			lobby_status.text = tr("Игроков %s. Все готовы — можно начинать (войти можно и после старта)") % cap
		else:
			lobby_status.text = tr("Игроков %s. Ждём готовности: %s") % [cap, ", ".join(waiting)]
	else:
		ready_button.text = tr("Не готов") if lobby.my_ready else tr("Готов")
		lobby_status.text = tr("Игроков %s. %s") % [cap, tr("Ждём, когда хост начнёт") if lobby.my_ready
				else tr("Нажмите «Готов», когда будете готовы")]


## Рисунок из ателье на котике игрока в лобби: полоски Atelier.runs. Свой — пока игра
## рисунки раздаёт; чужой — если на этом устройстве их не скрыли, все или именно его.
func _lobby_stitch(e: Dictionary) -> Array:
	if not Net.patterns_on():
		return []
	if int(e.get("peer", 0)) != Net.my_id() and not _lobby_shows(e):
		return []
	return Atelier.runs(Atelier.decode(String(e.get("chest", ""))), int(e.get("light", 0)), int(e.get("shine", 0)))


## Шапка из ателье на котике игрока в лобби (ADR-010, А4) — как рисунок.
func _lobby_hat(e: Dictionary) -> Array:
	if not Net.patterns_on():
		return []
	if int(e.get("peer", 0)) != Net.my_id() and not _lobby_shows(e):
		return []
	return Atelier.hat_runs(Atelier.decode_hat(String(e.get("hat", ""))), int(e.get("light", 0)), int(e.get("shine", 0)))


## Видны ли на этом устройстве рисунки чужого игрока e: не скрыты все и не скрыт именно его.
func _lobby_shows(e: Dictionary) -> bool:
	return show_patterns and not Atelier.hides(hidden_patterns, e)


## Кнопка «скрыть рисунок» / «показать рисунок» в строке чужого игрока, у которого есть что
## скрывать (ADR-010, § 7е). Игра рисунки не раздаёт или все чужие скрыты — кнопки нет.
func _lobby_hide_button(e: Dictionary) -> Button:
	if int(e.get("peer", 0)) == Net.my_id() or not Net.patterns_on() or not show_patterns or not Atelier.has_art(e):
		return null
	# Подпись — ключ: надпись переводит сама кнопка.
	var b: Button = _button(Atelier.T_SHOW_ART if Atelier.hides(hidden_patterns, e) else Atelier.T_HIDE_ART)
	b.add_theme_font_size_override("font_size", 16)
	b.custom_minimum_size = Vector2(0, 40)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(toggle_lobby_art.bind(int(e.get("peer", 0))))
	return b


## Скрыть или вернуть рисунок игрока peer в лобби — только на этом экране. true — теперь скрыт.
func toggle_lobby_art(peer: int) -> bool:
	if not Net.peers.has(peer) or peer == Net.my_id():
		return false
	var e: Dictionary = Net.peers[peer]
	var now: bool = Atelier.toggle_hidden(hidden_patterns, e, profile_path)
	_refresh_lobby()
	return now


func _lobby_row(e: Dictionary, rdy: bool) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.custom_minimum_size = Vector2(NET_W, 62)
	var stage: Control = Control.new()
	stage.custom_minimum_size = Vector2(56, 62)
	var pv: AvatarPreview = AvatarPreview.new()
	pv.look = int(e["look"]) & 0xFFFF
	pv.chest = _lobby_stitch(e)
	pv.hat = _lobby_hat(e)
	pv.scale = Vector2(LOBBY_PREVIEW_SCALE, LOBBY_PREVIEW_SCALE)
	pv.position = Vector2(28, 62 - Avatar.SIZE.y * 0.5 * LOBBY_PREVIEW_SCALE - 4.0)
	stage.add_child(pv)
	row.add_child(stage)
	var peer: int = int(e["peer"])
	var tag: String = ""
	if peer == 1:
		tag = tr("  (хост)")
	elif peer == Net.my_id():
		tag = tr("  (вы)")
	var nl: Label = make_label(String(e["nick"]) + tag, 22, Color(0.92, 0.95, 1.0))
	# Ник — чужой текст: надпись его не переводит, даже если он совпал со строкой каталога.
	nl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(nl)
	var hide_art: Button = _lobby_hide_button(e)
	if hide_art != null:
		row.add_child(hide_art)
	var rl: Label = make_label(tr("готов") if rdy else tr("ждём"), 20, READY_COLOR if rdy else DIM_COLOR)
	rl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(rl)
	return row


# ------------------------------------------------------------------ ЗАГРУЗКА (#132)
## «Загрузить» рядом с «Одиночной игрой» и «Мир: Из сохранения…» в «Создать игру» ведут
## на один экран «load»: сохранения (SaveFiles.list_saves — новые сверху) кнопками в две
## строки — тип и дата; сид, смена, игроки. Тап выбирает, «Загрузить» / «Выбрать» —
## внизу. Нет сохранений — обе кнопки серые; битый файл — серая строка с причиной.
##   Одиночная: Net.session = {mode: single, seed: сид файла, hardcore: false,
##     load: слот} → main.gd строит мир по сиду и грузит слот (SaveFiles.load_game);
##     ключ load снимается — перезапуск после финала начинает заново.
##   «Создать игру»: сид формы — из файла (поле закрыто), после создания лобби
##     Net.session["load"] = слот (крюк MP-I) — при «Старт» хост грузит его
##     (SaveFiles.load_net); «Новый мир» — отказаться.
## Под списком (#749): «Удалить» — мир со всеми его файлами, вторым нажатием; звёздочка —
## избранный мир стоит первым; «Автосохранения» — тот же экран с записями истории
## выбранного мира (SaveHistory: рассветы, «вход в игру», «до возврата»), «Загрузить»
## там возвращает мир к записи. Строку, которая не читается, выбрать можно — чтобы удалить.

const LOAD_SINGLE: String = "single"
const LOAD_HOST: String = "host"
## Третий вид экрана «load»: записи истории одного мира.
const LOAD_COPIES: String = "copies"
## Сколько секунд «Удалить» ждёт второго нажатия.
const DELETE_CONFIRM: float = 5.0
# Надписи кнопок экрана «Загрузить»: кнопка переводит свою надпись сама, в строке с
# подстановкой — tr(T_COPIES).
const T_DELETE: String = "Удалить"   # i18n: таблица
const T_DELETE_SURE: String = "Точно удалить?"   # i18n: таблица
const T_COPIES: String = "Автосохранения"   # i18n: таблица
const STAR_COLOR: Color = Color(1.0, 0.82, 0.3)
## Цвет строки, которая не читается, — как у выключенной кнопки темы.
const DIM_ROW_COLOR: Color = Color(0.45, 0.48, 0.55)
## Высота строки сохранения (две строки текста), px.
const SAVE_ROW_H: float = 66.0
## Строк сохранений без прокрутки (четыре: пятую сменила строка «Принять файл» и «Отправить другу»).
const SAVE_ROWS_SHOWN: int = 4

var load_button: Button
var host_load_button: Button
var host_load_label: Label
## Слот, выбранный для «Создать игру» ("" — новый мир).
var host_load_slot: String = ""
## Для кого экран «load»: LOAD_SINGLE или LOAD_HOST.
var load_for: String = LOAD_SINGLE
## Последний список (SaveFiles.slot_info по порядку строк) и выбранная строка (−1 — нет).
var saves: Array = []
var save_buttons: Array[Button] = []
var selected_save: int = -1
var load_title: Label
var load_list: VBoxContainer
var load_hint_label: Label
var load_go_button: Button
## Обмен мирами: «Отправить другу» пишет выбранное сохранение одним файлом .mursave,
## «Принять файл» кладёт такой файл новым сохранением (SaveFiles.export_bundle / import_bundle).
var load_export_button: Button
var load_share_copy_button: Button
var load_import_button: Button
## «Автосохранения», «Удалить» и звёздочка избранного (#749).
var load_copies_button: Button
var load_delete_button: Button
var load_fav_button: Button
var load_scroll: ScrollContainer
## Мир, чьи записи истории на экране (SaveFiles.slot_info); {} — на экране миры.
var copies_world: Dictionary = {}
## Строка, у которой «Удалить» нажали один раз (−1 — ни у какой), и когда, мс.
var delete_armed: int = -1
var _delete_armed_at: int = 0


func _build_load_screen() -> void:
	var page: VBoxContainer = _net_page("Загрузить")
	screens["load"] = page
	load_title = page.get_child(0) as Label
	# В заголовке записей истории стоит название мира: длинное не должно распирать страницу.
	load_title.clip_text = true
	load_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(NET_W, SAVE_ROWS_SHOWN * (SAVE_ROW_H + 6.0))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	load_scroll = scroll
	load_list = VBoxContainer.new()
	load_list.add_theme_constant_override("separation", 6)
	load_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(load_list)
	load_hint_label = make_label("", 16, DIM_COLOR)
	load_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	load_hint_label.custom_minimum_size = Vector2(NET_W, 22)
	page.add_child(load_hint_label)
	load_import_button = _button("Принять файл")
	load_import_button.pressed.connect(import_file)
	load_export_button = _button("Отправить другу")
	load_export_button.pressed.connect(export_selected)
	load_delete_button = _button(T_DELETE)
	load_delete_button.pressed.connect(delete_selected)
	load_fav_button = _button("")
	load_fav_button.custom_minimum_size = Vector2(BUTTON_H + 8.0, BUTTON_H)
	load_fav_button.tooltip_text = "Избранное: мир со звёздочкой стоит в списке первым"
	load_fav_button.pressed.connect(toggle_fav)
	load_fav_button.draw.connect(func() -> void:
			draw_star(load_fav_button, load_fav_button.size * 0.5, 13.0, selected_fav(), load_fav_button.disabled))
	# Четыре кнопки в ряд шириной страницы: длинным подписям места больше, звёздочке — её
	# квадрат. Третий ряд кнопок на телефоне не поместился бы (см. SAVE_ROWS_SHOWN).
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	var shares: Array = [[load_import_button, 1.15], [load_export_button, 1.35], [load_delete_button, 1.0]]
	for e in shares:
		(e[0] as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(e[0] as Button).size_flags_stretch_ratio = float(e[1])
		actions.add_child(e[0])
	actions.add_child(load_fav_button)
	page.add_child(actions)
	var back: Button = _button("Назад")
	back.pressed.connect(load_back)
	load_copies_button = _button(T_COPIES)
	load_copies_button.pressed.connect(show_copies)
	load_go_button = _button("Загрузить")
	load_go_button.pressed.connect(load_selected)
	load_share_copy_button = _button(tr("Поделиться"))
	load_share_copy_button.pressed.connect(_share_map_copy)
	_buttons_row(page, [back, load_share_copy_button, load_copies_button, load_go_button])


## «Создать игру»: строка «Мир» — подпись и кнопка «Из сохранения…» / «Новый мир».
func _build_host_load_row(page: VBoxContainer) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	host_load_label = make_label("новый", 17, Color(0.9, 0.93, 1.0))
	host_load_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_load_label.clip_text = true
	host_load_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(host_load_label)
	host_load_button = _button("Из сохранения…")
	host_load_button.custom_minimum_size = Vector2(220, BUTTON_H)
	host_load_button.pressed.connect(func() -> void:
			if host_load_slot != "":
				clear_host_load()
			else:
				show_load(LOAD_HOST))
	row.add_child(host_load_button)
	_field_row(page, "Мир", row)


## Серые ли «Загрузить» и «Из сохранения…»: есть ли файлы (без чтения) и ник.
func _refresh_load_buttons() -> void:
	var has_saves: bool = not SaveFiles.slots().is_empty()
	var nick_bad: bool = nick_edit != null and Net.nick_error(nick_edit.text) != ""
	if continue_button != null:
		continue_button.disabled = nick_bad   # #119
	if load_button != null:
		# Без сохранений экран тоже нужен: на нём принимают файл мира от друга.
		load_button.disabled = nick_bad
		load_button.tooltip_text = tr("Загрузить сохранение") if has_saves else tr("Сохранений нет — можно принять файл мира от друга")
	if host_load_button != null:
		host_load_button.disabled = not has_saves and host_load_slot == ""


## Экран «load» для одиночной игры (LOAD_SINGLE) или формы хоста (LOAD_HOST): список миров.
func show_load(mode: String) -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	load_for = mode
	copies_world = {}
	refresh_saves()
	show_screen("load")


## «Автосохранения»: на том же экране — записи истории выбранного мира (SaveHistory).
func show_copies() -> void:
	if load_for != LOAD_SINGLE or not row_loadable(selected_save):
		return
	var world: Dictionary = saves[selected_save]
	if SaveHistory.count(String(world["slot"])) == 0:
		return
	copies_world = world
	load_for = LOAD_COPIES
	refresh_saves()
	_fit_menu()


## «Назад» экрана «load»: из записей истории — к мирам (тот же мир выбран), иначе — на экран,
## с которого пришли.
func load_back() -> void:
	if load_for != LOAD_COPIES:
		show_screen("host" if load_for == LOAD_HOST else "free")
		return
	var slot: String = String(copies_world.get("slot", ""))
	load_for = LOAD_SINGLE
	copies_world = {}
	refresh_saves()
	select_slot(slot)
	_fit_menu()


## Перечитать список и построить строки: миры (SaveFiles.list_saves) или записи истории мира
## copies_world. Выбрана первая строка, которую можно загрузить.
func refresh_saves() -> void:
	var copies: bool = load_for == LOAD_COPIES
	saves = SaveHistory.list(String(copies_world.get("slot", ""))) if copies else SaveFiles.list_saves()
	for b in save_buttons:
		b.queue_free()
	save_buttons.clear()
	var group: ButtonGroup = ButtonGroup.new()
	selected_save = -1
	for i in saves.size():
		var info: Dictionary = saves[i]
		var b: Button = _button(save_row_text(info))
		b.custom_minimum_size = Vector2(0, SAVE_ROW_H)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 17)
		b.toggle_mode = true
		b.button_group = group
		# Мастерская — только одиночная: в сетевую игру её сохранение не берут.
		var usable: bool = bool(info["ok"]) and not (load_for == LOAD_HOST and (bool(info.get("creative", false)) or bool(info.get("offline_friend_map", false))))
		# Строку, которая не читается, выбрать можно — иначе её не удалить. Загрузить её
		# нельзя, и выглядит она тускло, как выключенная.
		b.disabled = bool(info["ok"]) and not usable
		if not bool(info["ok"]):
			for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
				b.add_theme_color_override(c, DIM_ROW_COLOR)
		if bool(info.get("fav", false)):
			b.draw.connect(func() -> void: draw_star(b, Vector2(b.size.x - 28.0, b.size.y * 0.5), 10.0, true, false))
		b.pressed.connect(select_save.bind(i))
		load_list.add_child(b)
		save_buttons.append(b)
		if selected_save < 0 and usable:
			selected_save = i
	if selected_save >= 0:
		save_buttons[selected_save].set_pressed_no_signal(true)
	if copies:
		var named: String = String(copies_world.get("title", ""))
		load_title.text = "%s %s" % [tr(T_COPIES), Tr.quote(named)] if named != "" else tr(T_COPIES)
	else:
		load_title.text = tr("Загрузить") if load_for == LOAD_SINGLE else tr("Сохранение для сетевой игры")
	load_go_button.text = tr("Выбрать") if load_for == LOAD_HOST else tr("Загрузить")
	_disarm_delete()
	_refresh_load_buttons()
	_refresh_load_actions()
	load_hint_label.text = row_hint()


## Подсказка под списком: что делать с выбранной строкой.
func row_hint() -> String:
	if load_for == LOAD_COPIES:
		return tr("«Загрузить» вернёт мир к выбранной записи. Нынешний останется строкой «До возврата».")
	if saves.is_empty():
		return tr("Сохранений нет. В игре: пауза — «Сохранить». Мир от друга — «Принять файл».")
	if selected_save < 0:
		return tr("Ни одно сохранение не читается. Выбери строку — её можно удалить.")
	if not row_loadable(selected_save):
		return tr("Этот файл не читается: его можно только удалить.")
	if load_for == LOAD_SINGLE and not load_copies_button.disabled:
		return tr("Тап по строке — выбрать. «Автосохранения» — вернуть мир к прошлому рассвету.")
	return tr("Тап по строке — выбрать. «Отправить другу» — файл этого мира.")


## Строку i можно загрузить (выбрать для хоста, отправить другу): она есть, читается и не
## закрыта для этого экрана.
func row_loadable(i: int) -> bool:
	return i >= 0 and i < saves.size() and bool(saves[i]["ok"]) and not save_buttons[i].disabled


## Кнопки под списком: что можно сделать с выбранной строкой.
func _refresh_load_actions() -> void:
	var copies: bool = load_for == LOAD_COPIES
	var picked: bool = selected_save >= 0 and selected_save < saves.size()
	var loadable: bool = row_loadable(selected_save)
	load_go_button.disabled = not loadable
	load_export_button.disabled = not loadable
	load_share_copy_button.visible = load_for == LOAD_SINGLE and loadable and bool(saves[selected_save].get("creative", false))
	load_delete_button.disabled = not picked
	load_import_button.visible = not copies
	load_fav_button.visible = not copies
	load_fav_button.disabled = not picked
	load_fav_button.queue_redraw()
	load_copies_button.visible = load_for == LOAD_SINGLE
	var n: int = SaveHistory.count(String(saves[selected_save]["slot"])) if loadable and load_for == LOAD_SINGLE else 0
	load_copies_button.disabled = n == 0
	load_copies_button.text = "%s (%d)" % [tr(T_COPIES), n] if n > 0 else tr(T_COPIES)
	load_copies_button.tooltip_text = tr("К какому рассвету вернуть этот мир") if n > 0 \
			else tr("У этого мира автосохранений пока нет: первое ляжет на рассвете")


func select_save(i: int) -> void:
	if i < 0 or i >= saves.size() or save_buttons[i].disabled:
		return
	selected_save = i
	for k in save_buttons.size():
		save_buttons[k].set_pressed_no_signal(k == i)
	_disarm_delete()
	_refresh_load_actions()
	load_hint_label.text = row_hint()


## Выбрать строку мира по слоту и показать её (после звёздочки, возврата из записей).
func select_slot(slot: String) -> void:
	for i in saves.size():
		if String(saves[i]["slot"]) == slot and not bool(saves[i].get("copy", false)) and not save_buttons[i].disabled:
			select_save(i)
			var b: Button = save_buttons[i]
			(func() -> void:
				if is_instance_valid(b) and b.is_inside_tree() and is_instance_valid(load_scroll):
					load_scroll.ensure_control_visible(b)).call_deferred()
			return


## «Загрузить» / «Выбрать» внизу экрана.
func load_selected() -> void:
	if not row_loadable(selected_save):
		return
	var info: Dictionary = saves[selected_save]
	if load_for == LOAD_HOST:
		pick_host_load(info)
		show_screen("host")
		return
	if load_for == LOAD_COPIES:
		if restore_selected():
			_start_from_save(SaveFiles.slot_info(String(info["slot"])))
		return
	_start_from_save(info)


## Вернуть мир к выбранной записи истории (SaveHistory.restore). Игру не запускает — это
## делает load_selected. false — не вышло, причина в подсказке.
func restore_selected() -> bool:
	if load_for != LOAD_COPIES or not row_loadable(selected_save):
		return false
	var info: Dictionary = saves[selected_save]
	var res: Dictionary = SaveHistory.restore(String(info["slot"]), String(info["key"]))
	if not bool(res["ok"]):
		load_hint_label.text = tr("Вернуться к записи не вышло: %s.") % tr(String(res["error"]))
		return false
	return true


## Одиночная игра из сохранения: «Загрузить» → «Загрузить» и «Продолжить» (#119).
func _start_from_save(info: Dictionary) -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	# Каким мир был при входе — запись истории (SaveHistory): к ней возвращаются, когда за
	# игру всё пошло не так. Сетевое сохранение в одиночной пишется в другой слот — ему незачем.
	if not bool(info.get("net", false)):
		SaveHistory.keep_entry(String(info["slot"]), int(info.get("day", 0)))
	_enter_game(load_session(info))


## Окно обмена, открытое последним (FriendSharePanel). Принятые карты видны в «Загрузить», а
## нашивки — в ателье как подсказки, не как наряд.
var friend_window: Control = null


## Новое окно обмена — слой поверх экрана меню (в его масштабе); второе поверх первого не
## открывается. Показывает схемы и карты, поэтому нужна вся игра (whole_game).
func _friend_panel() -> Control:
	close_friend_panel()
	friend_window = Late.of("FriendSharePanel").new()
	add_child(friend_window)
	return friend_window


## Закрыть открытое окно обмена; true — оно было открыто.
func close_friend_panel() -> bool:
	if not is_instance_valid(friend_window) or friend_window.is_queued_for_deletion() or not friend_window.visible:
		return false
	friend_window.hide()
	return true


func _receive_friend_copy() -> void:
	if not await whole_game():
		return
	var panel: Control = _friend_panel()
	panel.accepted.connect(_friend_copy_received)
	panel.open_receive(profile_path)


func _friend_copy_received(copy: Dictionary) -> void:
	if copy["kind"] == Late.of("FriendShare").MAP:
		refresh_continue()


func _share_map_copy() -> void:
	if load_for != LOAD_SINGLE or not row_loadable(selected_save) or not await whole_game():
		return
	_friend_panel().open_send(Late.of("FriendShare").map_from_slot(String(saves[selected_save]["slot"])))


func _share_patch_copy() -> void:
	if not await whole_game():
		return
	var copy: Dictionary = Late.of("FriendShare").patch(atelier_editor.chest_now())
	if copy.is_empty():
		# Холст пустой: окну нечего показать, а «Копию не прочитать» ребёнку непонятно.
		atelier_editor.last_note = tr("Сначала вышей рисунок — потом им можно поделиться.")
		refresh_atelier()
		return
	_friend_panel().open_send(copy)


func _friend_patch_drafts() -> void:
	if not await whole_game():
		return
	var panel: Control = _friend_panel()
	panel.guide_selected.connect(_show_friend_patch_guide)
	panel.open_drafts(profile_path)


func _show_friend_patch_guide(cells: PackedByteArray) -> void:
	if atelier_editor.hat_mode:
		atelier_editor.set_hat_mode(false)
	atelier_guide = -1
	atelier_editor.guide = cells
	atelier_editor.last_note = tr("Вышивай по точкам.")
	atelier_editor.queue_redraw()
	refresh_atelier()


# ------------------------------------------------------------------ УДАЛЕНИЕ И ИЗБРАННОЕ (#749)

## «Удалить»: первое нажатие спрашивает, второе — не позже чем через DELETE_CONFIRM секунд —
## удаляет выбранный мир со всеми его файлами (SaveFiles.delete_world) или одну запись истории.
func delete_selected() -> void:
	if selected_save < 0 or selected_save >= saves.size():
		return
	var now: int = Time.get_ticks_msec()
	if delete_armed != selected_save or float(now - _delete_armed_at) > DELETE_CONFIRM * 1000.0:
		delete_armed = selected_save
		_delete_armed_at = now
		load_delete_button.text = T_DELETE_SURE
		load_hint_label.text = delete_question(saves[selected_save])
		get_tree().create_timer(DELETE_CONFIRM).timeout.connect(_delete_timeout.bind(now))
		return
	var info: Dictionary = saves[selected_save]
	var slot: String = String(info["slot"])
	_disarm_delete()
	if load_for == LOAD_COPIES:
		SaveHistory.remove(slot, String(info["key"]))
		if SaveHistory.count(slot) == 0:
			load_back()   # записей не осталось — назад к мирам
		else:
			refresh_saves()
			load_hint_label.text = "Запись удалена."
		return
	SaveFiles.delete_world(slot)
	if host_load_slot == slot:
		clear_host_load()
	refresh_saves()
	refresh_continue()
	if not saves.is_empty():
		load_hint_label.text = "Мир удалён."


## Вопрос перед удалением строки.
static func delete_question(info: Dictionary) -> String:
	if bool(info.get("copy", false)):
		return Tr.s("Запись «%s» удалится насовсем. Нажми ещё раз.") % save_row_text(info).get_slice("\n", 0)
	var title: String = String(info.get("title", ""))
	var what: String = Tr.s("Мир «%s»") % title if title != "" else Tr.s("Мир от %s") % format_time(int(info.get("time", 0)))
	return Tr.s("%s удалится насовсем вместе с автосохранениями. Нажми ещё раз.") % what


func _disarm_delete() -> void:
	delete_armed = -1
	if load_delete_button != null:
		load_delete_button.text = T_DELETE


## Второго нажатия не дождались: кнопка снова «Удалить».
func _delete_timeout(armed_at: int) -> void:
	if delete_armed >= 0 and _delete_armed_at == armed_at:
		_disarm_delete()


## Звёздочка: выбранный мир — в избранное или из него. Избранные стоят в списке первыми.
func toggle_fav() -> void:
	if load_for == LOAD_COPIES or selected_save < 0 or selected_save >= saves.size():
		return
	var slot: String = String(saves[selected_save]["slot"])
	var on: bool = not SaveFiles.is_fav(slot)
	SaveFiles.set_fav(slot, on)
	refresh_saves()
	select_slot(slot)
	load_hint_label.text = tr("Мир в избранном: он первый в списке.") if on else tr("Звёздочка снята.")


## У выбранной строки стоит звёздочка.
func selected_fav() -> bool:
	return selected_save >= 0 and selected_save < saves.size() and bool(saves[selected_save].get("fav", false))


## Звёздочка избранного — рисунком, а не знаком: в шрифте игры такого знака нет, и на
## телефоне вместо него мог бы выйти пустой квадрат.
static func draw_star(c: CanvasItem, center: Vector2, r: float, filled: bool, dim: bool) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	for i in 10:
		var a: float = -PI * 0.5 + float(i) * PI / 5.0
		pts.append(center + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.42))
	var col: Color = STAR_COLOR if filled else Color(0.78, 0.83, 0.92)
	if dim:
		col = DIM_ROW_COLOR
	if filled:
		c.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	c.draw_polyline(pts, col, 2.0, true)


## «Создать игру» из сохранения: сид — из файла (поле закрыто), слот — в create_game.
func pick_host_load(info: Dictionary) -> void:
	set_host_mission("")   # ADR-004: из сохранения — свободная игра
	host_load_slot = String(info["slot"])
	host_seed_edit.text = str(int(info["seed"]))
	host_seed_edit.editable = false
	host_load_label.text = save_row_text(info).get_slice("\n", 0)
	host_load_label.tooltip_text = save_row_text(info)
	host_load_button.text = "Новый мир"
	host_load_button.disabled = false
	_refresh_host_daily()


func clear_host_load() -> void:
	host_load_slot = ""
	if host_seed_edit != null and not host_seed_edit.editable:
		host_seed_edit.text = ""
		host_seed_edit.editable = true
	if host_load_label != null:
		host_load_label.text = "новый"
		host_load_label.tooltip_text = ""
		host_load_button.text = "Из сохранения…"
	_refresh_host_daily()
	_refresh_load_buttons()


## Сессия одиночной игры из сохранения (формат Net.session; main.gd → _menu_load).
static func load_session(info: Dictionary) -> Dictionary:
	return {"mode": "single", "seed": int(info["seed"]), "hardcore": false, "load": String(info["slot"])}


## Строка списка: название или тип и дата; номер мира, смена, игроки (битый файл — причина).
## Игроку число зовётся «номер мира» на всех экранах; «сид» — слово кода и журналов.
## Запись истории мира (SaveHistory.list) — своя строка, copy_row_text.
static func save_row_text(info: Dictionary) -> String:
	if bool(info.get("copy", false)):
		return copy_row_text(info)
	var kind: String = Tr.s("Одиночная")
	if bool(info.get("net", false)):
		kind = Tr.s("Сетевая «%s»") % String(info["name"]) if String(info.get("name", "")) != "" else Tr.s("Сетевая")
	if String(info.get("title", "")) != "":
		kind = Tr.quote(String(info["title"]))   # названное сохранение («Сохранить как…»)
	if bool(info.get("creative", false)):
		kind += Tr.s(" · мастерская")   # режим «креатив» (ADR-011): только одиночная игра
	var head: String = "%s · %s" % [kind, format_time(int(info.get("time", 0)))]
	if not bool(info.get("ok", false)):
		return Tr.s("%s\nне читается: %s") % [head, Tr.s(String(info.get("error", "")))]
	var who: String = Tr.s("игрок 1")
	if bool(info.get("net", false)):
		var nicks: PackedStringArray = info.get("nicks", PackedStringArray())
		who = Tr.s("игроков %d: %s") % [int(info["players"]), ", ".join(nicks)]
	# Номер мира — тот, с которого игра началась (в другом краю у файла свой сид края).
	return Tr.s("%s\nмир № %d · день %d · %s") % [head, int(info.get("home_seed", info["seed"])), int(info["day"]), who]


## Строка записи истории: что это за запись, какой смены и когда записана; ниже — зачем она.
static func copy_row_text(info: Dictionary) -> String:
	var day: int = int(info.get("day", 0))
	var when: String = format_time(int(info.get("time", 0)))
	var head: String = Tr.s("Рассвет дня %d · %s") % [day, when]
	var note: String = Tr.s("автосохранение")
	match String(info.get("kind", "")):
		SaveHistory.ENTRY:
			head = Tr.s("Вход в игру, день %d · %s") % [day, when]
			note = Tr.s("каким мир был, когда в него вошли")
		SaveHistory.UNDO:
			head = Tr.s("До возврата, день %d · %s") % [day, when]
			note = Tr.s("что было в мире перед возвратом назад")
	if not bool(info.get("ok", false)):
		note = Tr.s("не читается: %s") % Tr.s(String(info.get("error", "")))
	return "%s\n%s" % [head, note]


## Время файла (unix, UTC) по местным часам: «дд.мм.гггг чч:мм».
static func format_time(unix: int) -> String:
	if unix <= 0:
		return Tr.s("дата неизвестна")
	var bias: int = int(Time.get_time_zone_from_system().get("bias", 0))
	var t: Dictionary = Time.get_datetime_dict_from_unix_time(unix + bias * 60)
	return "%02d.%02d.%04d %02d:%02d" % [int(t["day"]), int(t["month"]), int(t["year"]),
			int(t["hour"]), int(t["minute"])]


# ------------------------------------------------------------------ ОБМЕН МИРАМИ
## «Отправить другу» и «Принять файл» на экране «Загрузить». Где у системы есть своё окно
## выбора файла (Windows, Android), спрашиваем место у игрока; иначе файл ложится в
## «Загрузки», а принимается оттуда самый новый.

## Есть ли системное окно выбора файла (без окна игры его нет).
static func native_files() -> bool:
	return DisplayServer.get_name() != "headless" \
			and DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)


## Фильтр окна выбора. На Android расширение .mursave системе незнакомо — показываем все файлы.
static func bundle_filters() -> PackedStringArray:
	if OS.get_name() == "Android":
		return PackedStringArray()
	return PackedStringArray(["*.%s;%s" % [SaveFiles.BUNDLE_EXT, Tr.s("Мир Мур-Глитч")], "*.sav;%s" % Tr.s("Сохранение")])


static func downloads_dir() -> String:
	var dir: String = OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	return dir if dir != "" and DirAccess.dir_exists_absolute(dir) else OS.get_user_data_dir()


## «Отправить другу»: выбранное сохранение — одним файлом. Запись истории уходит как есть:
## это тот же файл мира, друг примет её обычным «Принять файл».
func export_selected() -> void:
	if not row_loadable(selected_save):
		return
	var info: Dictionary = saves[selected_save]
	var slot: String = String(info["slot"])
	var bytes: PackedByteArray = PackedByteArray()
	var file_name: String = ""
	if bool(info.get("copy", false)):
		bytes = FileAccess.get_file_as_bytes(SaveHistory.path_for(slot, String(info["key"])))
		file_name = SaveFiles.bundle_file_name(slot, int(info.get("day", 0)))
	else:
		bytes = SaveFiles.export_bundle(slot)
		file_name = SaveFiles.bundle_file_name(slot)
	if bytes.is_empty():
		load_hint_label.text = tr("Файл не собрать: %s.") % (tr(SaveFiles.last_error) if SaveFiles.last_error != "" else tr("записи нет"))
		return
	if native_files():
		var asked: int = DisplayServer.file_dialog_show(tr("Куда положить файл мира"), downloads_dir(), file_name, false,
				DisplayServer.FILE_DIALOG_MODE_SAVE_FILE, bundle_filters(),
				func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
					if ok and not paths.is_empty():
						export_to.call_deferred(String(paths[0]), bytes))
		if asked == OK:
			return
	export_to(downloads_dir().path_join(file_name), bytes)


## Записать файл мира по пути (или адресу content:// на Android) и сказать, где он.
func export_to(path: String, bytes: PackedByteArray) -> bool:
	var target: String = path
	if not target.begins_with("content://") and target.get_extension() == "":
		target += "." + SaveFiles.BUNDLE_EXT   # окно сохранения Windows расширение не дописывает
	var f: FileAccess = FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		load_hint_label.text = tr("Файл не записать: %s.") % error_string(FileAccess.get_open_error())
		return false
	f.store_buffer(bytes)
	f.close()
	var shown: String = tr("файл мира") if target.begins_with("content://") else target
	load_hint_label.text = tr("Готово: %s. Отправь его другу — у него «Загрузить» → «Принять файл».") % shown
	return true


## «Принять файл»: файл мира от друга становится новым сохранением в списке.
func import_file() -> void:
	if native_files():
		var asked: int = DisplayServer.file_dialog_show(tr("Файл мира от друга"), downloads_dir(), "", false,
				DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, bundle_filters(),
				func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
					if ok and not paths.is_empty():
						import_from.call_deferred(String(paths[0])))
		if asked == OK:
			return
	var newest: String = newest_bundle(downloads_dir())
	if newest == "":
		load_hint_label.text = tr("Положи файл .%s в папку «%s» и нажми ещё раз.") % [SaveFiles.BUNDLE_EXT, downloads_dir()]
		return
	import_from(newest)


func import_from(path: String) -> bool:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		load_hint_label.text = tr("Файл не прочитать: %s.") % error_string(FileAccess.get_open_error())
		return false
	var named: String = "" if path.begins_with("content://") else path.get_file().get_basename().replace("_", " ")
	return import_bytes(bytes, named)


## Байты файла мира — в новое сохранение; оно выбрано в списке.
func import_bytes(bytes: PackedByteArray, fallback_title: String = "") -> bool:
	var res: Dictionary = SaveFiles.import_bundle(bytes, fallback_title)
	if not bool(res["ok"]):
		load_hint_label.text = tr("Файл не принят: %s.") % tr(String(res["error"]))
		return false
	refresh_saves()
	for i in saves.size():
		if String(saves[i]["slot"]) == String(res["slot"]):
			select_save(i)
	refresh_continue()   # принятый мир — самый свежий: «Продолжить» на главном экране теперь про него
	load_hint_label.text = tr("Мир «%s» принят: он в списке. «Загрузить» — играть в нём.") % String(res["title"])
	return true


## Самый новый файл мира в папке ("" — нет).
static func newest_bundle(dir_path: String) -> String:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return ""
	var best: String = ""
	var best_t: int = -1
	for f in dir.get_files():
		if f.get_extension().to_lower() != SaveFiles.BUNDLE_EXT:
			continue
		var t: int = int(FileAccess.get_modified_time(dir_path.path_join(f)))
		if t > best_t:
			best_t = t
			best = dir_path.path_join(f)
	return best


# ------------------------------------------------------------------ «ПРОДОЛЖИТЬ» (#119)
## Последний одиночный забег одним тапом — без списка: SaveFiles.latest_single (самый новый по
## времени файла читаемый не сетевой слот; автосохранение «Сохранить и выйти в меню»
## пишется в слот F5 — его и берём). Путь тот же, что у «Загрузить» → строка →
## «Загрузить» (load_session → main.gd _menu_load). Продолжать нечего — кнопки нет.
## «Загрузить» остаётся для выбора слота; сетевые сохранения — «Создать игру» →
## «Из сохранения…».

var continue_button: Button
## Что продолжит кнопка (SaveFiles.slot_info; {} — нечего).
var continue_info: Dictionary = {}


func refresh_continue() -> void:
	continue_info = SaveFiles.latest_single()
	continue_button.visible = not continue_info.is_empty()
	if not continue_info.is_empty():
		# Названный мир (свой или принятый от друга) зовём по названию: видно, что продолжим.
		var named: String = String(continue_info.get("title", ""))
		continue_button.text = tr("Продолжить «%s»") % named if named != "" else tr("Продолжить · день %d") % int(continue_info["day"])
		continue_button.clip_text = true
		continue_button.tooltip_text = save_row_text(continue_info)
	continue_button.disabled = nick_edit != null and Net.nick_error(nick_edit.text) != ""


func continue_run() -> void:
	if not continue_info.is_empty():
		_start_from_save(continue_info)


# ------------------------------------------------------------------ КАМПАНИЯ (ADR-004)
## «Кампания» — экран глав: строка на главу (номер, название, пройдена / закрыта),
## под списком — завязка и чему учит выбранная, «Начать главу». Глава открыта, когда
## пройдена предыдущая (Profile.campaign_done, Chapters.unlocked). Старт —
## Net.session = {mode: single, seed: Chapters.SEED, hardcore: false, mission: id}.
## В «Создать игру» строка «Режим» листает «Свободная игра» и открытые главы: глава
## кладётся в Net.session["mission"], сид — Chapters.SEED (сид из формы не нужен).

var campaign_button: Button
var campaign_rows: Array[Button] = []
var campaign_info: Label
var campaign_go: Button
## Выбранная глава на экране «Кампания» ("" — нет открытых).
var campaign_pick: String = ""
var host_mode_button: Button
## Глава сетевой игры ("" — свободная игра).
var host_mission: String = ""


func _build_campaign_screen() -> void:
	var page: VBoxContainer = _net_page("Главы")
	screens["campaign"] = page
	var sub: Label = make_label("Первый рейс Мурграда. Проведи почтовый котолёт к троим котикам в Снегу. "
			+ "Следующая открывается, когда пройдена предыдущая.",
			16, DIM_COLOR)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(NET_W, 0)
	page.add_child(sub)
	var group: ButtonGroup = ButtonGroup.new()
	for id in Chapters.CHAPTERS:
		var b: Button = _button("")
		b.toggle_mode = true
		b.button_group = group
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(pick_chapter.bind(id))
		campaign_rows.append(b)
		page.add_child(b)
	campaign_info = make_label("", 16, Color(0.9, 0.93, 1.0))
	campaign_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	campaign_info.custom_minimum_size = Vector2(NET_W, 64)
	page.add_child(campaign_info)
	campaign_go = _button("Начать главу")
	campaign_go.pressed.connect(start_campaign)
	_buttons_row(page, [_back_button(), campaign_go])


func show_campaign() -> void:
	if Net.nick_error(nick_edit.text) != "":
		return
	refresh_campaign()
	show_screen("campaign")


## Строки глав по профилю; выбрана первая непройденная открытая (всё пройдено — последняя).
func refresh_campaign() -> void:
	var done: PackedStringArray = Profile.load_or_create(profile_path).campaign_done
	profile.campaign_done = done
	# Звёзды — лучший результат главы (ADR-005 § 12.2): видно, что можно переиграть лучше.
	var best: Dictionary = Profile.read_stars(profile_path)
	var pick: String = ""
	for i in Chapters.CHAPTERS.size():
		var id: String = Chapters.CHAPTERS[i]
		var info: Dictionary = Chapters.info(id)
		var open: bool = Chapters.unlocked(id, done)
		var mark: String = tr(" — пройдена") if done.has(id) else ("" if open else tr(" — закрыта"))
		if done.has(id) and best.has(id):
			mark = tr(" — звёзд %d из 3") % int(best[id])
		campaign_rows[i].text = "%d. %s%s" % [int(info["chapter"]), tr(String(info["title"])), mark]
		campaign_rows[i].disabled = not open
		if open and (pick == "" or not done.has(id) and done.has(pick)):
			pick = id
	pick_chapter(pick)


func pick_chapter(id: String) -> void:
	campaign_pick = id
	var i: int = Chapters.CHAPTERS.find(id)
	for k in campaign_rows.size():
		campaign_rows[k].set_pressed_no_signal(k == i)
	if i < 0:
		campaign_info.text = ""
		campaign_go.disabled = true
		return
	var info: Dictionary = Chapters.info(id)
	campaign_info.text = tr("%s\nЧему учит: %s.") % [tr(String(info["brief"])), tr(String(info["teaches"]))]
	campaign_go.disabled = false


func start_campaign() -> void:
	if campaign_pick != "" and Net.nick_error(nick_edit.text) == "":
		_enter_game(campaign_session(campaign_pick))


## Сессия главы кампании для main.gd (формат Net.session).
static func campaign_session(id: String) -> Dictionary:
	return {"mode": "single", "seed": Chapters.SEED, "hardcore": false, "mission": id}


## «Режим» в «Создать игру»: свободная игра → открытые главы по кругу.
func cycle_host_mode() -> void:
	var done: PackedStringArray = Profile.load_or_create(profile_path).campaign_done
	var list: Array[String] = [""]
	for id in Chapters.CHAPTERS:
		if Chapters.unlocked(id, done):
			list.append(id)
	set_host_mission(list[(list.find(host_mission) + 1) % list.size()])


func set_host_mission(id: String) -> void:
	host_mission = id if Chapters.has(id) else ""
	if host_mission == "":
		host_mode_button.text = "Свободная игра"
	else:
		var info: Dictionary = Chapters.info(host_mission)
		host_mode_button.text = tr("Кампания: %d. %s") % [int(info["chapter"]), tr(String(info["title"]))]
	if host_mission != "":
		clear_host_load()   # глава начинается с готовой базы — сохранение не нужно
		host_seed_edit.text = str(Chapters.SEED)
		host_seed_edit.editable = false
	elif not host_seed_edit.editable and host_load_slot == "":
		host_seed_edit.text = ""
		host_seed_edit.editable = true
	_refresh_host_daily()
