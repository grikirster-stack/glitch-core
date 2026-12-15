extends ScenarioBase
## Мир дня (docs/adr/0023-daily-world.md, DailyWorld): сегодня у всех котиков один и тот же мир.
##  * номер мира дня — дата числом; дата читается из номера обратно, обычный номер мира — не
##    дата; дата словами, название сохранения и его слот;
##  * экран «Свободная игра»: кнопка с сегодняшним числом, под ней — что это и номер мира;
##    страница помещается на экран;
##  * нажатие начинает новый мир с номером дня: он пишется в свой названный слот, основной
##    мир цел; первой строкой в мире — «Мир дня …»; страница «Мир» журнала называет номер мира;
##  * вернулся в тот же день — кнопка называет смену и продолжает мир из файла;
##  * «Одна жизнь» — мир дня с начала и без сохранения, начатый мир цел;
##  * наступило завтра — номер другой, а вчерашний мир лежит в «Загрузить» под своим названием;
##  * в слоте мира дня лежит чужой мир — он не продолжается и не стирается: уходит в «Прежний мир»;
##  * мир дня записали в другом краю (в файле сид края) — кнопка узнаёт его по номеру дома;
##  * имя не годится — кнопка серая; в форме «Создать игру» кнопка «Мир дня» кладёт номер в сид;
##  * настоящий путь: из игры — в главное меню, «Свободная игра» → «Мир дня»: мир построен по
##    номеру дня, игра пишется в слот мира дня; «Сохранить и выйти в меню» — на главном экране
##    «Продолжить «Мир дня …»», а кнопка «Мир дня» возвращает в тот же мир с той же сменой;
##    у мира дня есть задание дня (§ 7; правила — сценарий daily_task): оно названо в начале
##    мира, выполненное — отмечено в меню и после загрузки.
##
## Сцена игры сменяется четыре раза: раннер переезжает через меню (ScenarioRunner.carry_over),
## новая сцена принимает его (main.gd → adopt). Пока дерево на паузе, ждём кадрами.

const TODAY: Dictionary = {"year": 2026, "month": 12, "day": 13}
const NEXT: Dictionary = {"year": 2026, "month": 12, "day": 14}
const PROFILE: String = "user://daily_world_scn/profile.cfg"
## Смена, до которой «дошёл» мир дня.
const DAY: int = 3
## Метка в рюкзаке: по ней видно, что продолжили ту же игру.
const MARK_ID: int = IDs.I.SCRAP
const MARK_N: int = 7
## Кадров на смену сцены (меню, новый мир, мир из сохранения) — с запасом под нагрузку.
const SCENE_FRAMES: int = 900

var _menu: MainMenu = null
var _seed0: int = 0


func run() -> void:
	# Кадр на старт: сценарий, идущий первым, зовут из _ready сцены — дерево ещё занято, и
	# раннер не смог бы переехать под корень (carry_over).
	await wait(0.2)
	player.invuln = 1.0e9
	var slot0: String = Save.slot
	var title0: String = Save.title
	var session0: Dictionary = Net.session.duplicate()
	var profile0: Dictionary = Net.local_profile.duplicate()
	var fake0: Dictionary = DailyWorld.fake_today
	var day0: int = Game.day_number
	_seed0 = World.world_seed
	_wipe()
	DailyWorld.fake_today = TODAY
	_numbers()
	_open_menu()
	_fresh()
	_new_world()
	_same_day()
	_one_life()
	_tomorrow()
	_foreign()
	_nick_and_host()
	_menu.queue_free()
	_menu = null
	_wipe()
	DirAccess.remove_absolute(TestEnv.file(PROFILE))
	Net.session = session0
	Net.local_profile = profile0
	Game.day_number = day0
	await _real_run()
	# Мир следующему сценарию раннер строит по сиду сцены: возвращаем свой.
	if scene != null and is_instance_valid(scene):
		scene.seed_value = _seed0
	_wipe()
	DailyWorld.fake_today = fake0
	Net.session = session0
	Net.local_profile = profile0
	Game.day_number = day0
	Save.slot = slot0
	Save.enter_slot(slot0)
	Save.title = title0
	Save.kept_title = ""
	if UI.pause != null:
		UI.pause.close()
	get_tree().paused = false
	UI.hud.clear_notes()
	if player != null and is_instance_valid(player):
		player.invuln = 0.0
	finish()


func _slot(date: Dictionary) -> String:
	return Save.title_slot(DailyWorld.title(date))


func _kept(n: int) -> String:
	return Save.title_slot(Save.KEPT_TITLE if n <= 1 else "%s %d" % [Save.KEPT_TITLE, n])


## Убрать всё, что сценарий мог оставить: миры дня, основной слот, «Прежние миры».
func _wipe() -> void:
	for s in [_slot(TODAY), _slot(NEXT), Save.DEFAULT_SLOT, _kept(1), _kept(2), _kept(3)]:
		Save.delete_world(String(s))


func _bytes(s: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(Save.path_for(s))


## Записать идущую игру, будто мир построен по номеру number (сценарий идёт на своём сиде).
func _save_as_world(number: int) -> bool:
	var home0: int = Game.voyage.home_seed
	World.world_seed = number
	Game.voyage.home_seed = number
	var saved: bool = UI.quick_save()
	World.world_seed = _seed0
	Game.voyage.home_seed = home0
	return saved


# ------------------------------------------------------------------ НОМЕР И ДАТА

func _numbers() -> void:
	ok("номер мира дня — дата числом, 13 декабря 2026 — 20261213", DailyWorld.number(TODAY) == 20261213
			and DailyWorld.number(DailyWorld.today()) == 20261213, str(DailyWorld.number(TODAY)))
	ok("дата читается из номера обратно; 29 февраля — только в високосный год", DailyWorld.date_of(20261213) == TODAY
			and DailyWorld.date_of(20240229) == {"year": 2024, "month": 2, "day": 29} and DailyWorld.date_of(20250229).is_empty()
			and DailyWorld.date_of(21000229).is_empty() and DailyWorld.date_of(20000229).size() == 3)
	ok("обычный номер мира — не дата", DailyWorld.date_of(4242).is_empty() and DailyWorld.date_of(31337).is_empty()
			and DailyWorld.date_of(20261332).is_empty() and DailyWorld.date_of(20261300).is_empty()
			and DailyWorld.date_of(20260013).is_empty() and DailyWorld.date_of(-20261213).is_empty()
			and DailyWorld.date_of(0).is_empty())
	ok("дата словами — «13 декабря»; у каждого месяца своё слово", DailyWorld.label(TODAY) == "13 декабря"
			and DailyWorld.label({"year": 2027, "month": 1, "day": 1}) == "1 января" and DailyWorld.MONTHS.size() == 12,
			DailyWorld.label(TODAY))
	var title: String = DailyWorld.title(TODAY)
	ok("название сохранения — «Мир дня 13.12.2026», слот — названный", title == "Мир дня 13.12.2026"
			and Save.title_error(title) == "" and title.length() <= Save.TITLE_MAX and _slot(TODAY) == "s_Мир_дня_13_12_2026"
			and _slot(TODAY) != _slot(NEXT), "%s → %s" % [title, _slot(TODAY)])


# ------------------------------------------------------------------ МЕНЮ

func _open_menu() -> void:
	DirAccess.make_dir_recursive_absolute(PROFILE.get_base_dir())
	DirAccess.remove_absolute(TestEnv.file(PROFILE))
	_menu = load("res://scenes/menu.tscn").instantiate()
	_menu.profile_path = TestEnv.file(PROFILE)
	add_child(_menu)
	_menu.show_screen("free")


func _fresh() -> void:
	var note: String = _menu.daily_note.text
	ok("«Свободная игра»: кнопка «Мир дня» с сегодняшним числом, нажать можно", _menu.daily_button.is_visible_in_tree()
			and _menu.daily_button.text == "Мир дня · 13 декабря" and not _menu.daily_button.disabled, _menu.daily_button.text)
	ok("под кнопкой — что это, номер мира и что вчерашний мир не пропадёт", note.contains("у всех котиков один и тот же мир")
			and note.contains("номер 20261213") and note.contains("Завтра будет другой") and note.contains("«Загрузить»"), note)
	var page: Control = _menu.screens["free"]
	var wide: Array = []
	for c in page.find_children("*", "Control", true, false):
		if (c as Control).is_visible_in_tree() and (c as Control).size.x > _menu.size.x + 1.0:
			wide.append((c as Control).get_class())
	ok("экран «Свободная игра» с новой кнопкой помещается: по высоте 720 и по ширине окна",
			page.get_combined_minimum_size().y <= 700.0 and wide.is_empty(),
			"%.0f px, шире окна: %s" % [page.get_combined_minimum_size().y, str(wide)])
	ok("кнопка стоит над рядом «Назад — Новый мир», отдельной строкой", _menu.daily_button.get_parent() == page
			and _menu.daily_button.get_index() < _menu.single_button.get_parent().get_index()
			and _menu.daily_note.get_index() == _menu.daily_button.get_index() + 1)
	var ses: Dictionary = MainMenu.daily_session(TODAY, MainMenu.daily_info(TODAY), false)
	ok("мир дня ещё не начат — нажатие начинает новый: одиночная игра, номер дня, без загрузки",
			MainMenu.daily_info(TODAY).is_empty() and ses == {"mode": "single", "seed": 20261213, "hardcore": false, "daily": 20261213}
			and DailyWorld.new_in(ses) == 20261213, str(ses))
	ok("пометка «мир дня» с числом, которое не дата, — обычный мир", DailyWorld.new_in({"mode": "single", "seed": 5, "daily": 5}) == 0
			and DailyWorld.new_in({"mode": "host", "seed": 20261213, "daily": 20261213}) == 0 and DailyWorld.new_in({}) == 0)


# ------------------------------------------------------------------ НОВЫЙ МИР ДНЯ

func _new_world() -> void:
	var main: String = Save.DEFAULT_SLOT
	var slot: String = _slot(TODAY)
	# Основной мир игрока: смена 40. Мир дня его не трогает.
	Save.slot = main
	Save.title = ""
	Save.enter_slot(main)
	Game.day_number = 40
	var had: bool = Save.save_game(main)
	var mine: PackedByteArray = _bytes(main)
	# Нажали «Мир дня»: меню кладёт сессию, main.gd начинает игру.
	Net.session = MainMenu.daily_session(TODAY, MainMenu.daily_info(TODAY), false)
	Save.enter_slot("")
	var entered: int = scene._enter_daily()
	ok("новый мир дня пишется в свой слот под своим названием", entered == 20261213 and Save.slot == slot
			and Save.title == DailyWorld.title(TODAY), "слот %s, название «%s»" % [Save.slot, Save.title])
	UI.hud.clear_notes()
	scene._intro_notify()
	ok("первой строкой в мире — что это мир дня и что он сегодня такой у всех",
			note_has("Мир дня 13 декабря. У всех котиков сегодня такой же!") and note_has("Мурра, планета котиков"), _notes())
	var longest: int = 0
	for month in range(1, 13):
		longest = maxi(longest, DailyWorld.greeting(20260028 + month * 100).length())
	ok("строка с любой датой читается целиком, одной строкой ленты", longest <= HUD.NOTE_LONG, "самая длинная — %d знаков" % longest)
	Game.day_number = DAY
	UI.hud.clear_notes()
	var saved: bool = _save_as_world(20261213)
	var info: Dictionary = Save.slot_info(slot)
	ok("сохранение легло в слот мира дня: номер, смена и название — в файле", saved and Save.exists(slot)
			and int(info["seed"]) == 20261213 and int(info["day"]) == DAY and String(info["title"]) == DailyWorld.title(TODAY),
			"%s" % MainMenu.save_row_text(info).replace("\n", " | "))
	ok("основной мир цел байт в байт, «Прежнего мира» не появилось", had and _bytes(main) == mine
			and not Save.exists(_kept(1)) and Save.kept_title == "" and not note_has("Прежний мир"), _notes())
	ok("вторая запись ложится туда же", _save_as_world(20261213) and Save.slot == slot and _bytes(main) == mine
			and not Save.exists(_kept(1)))
	ok("в журнале мир зовётся по названию сохранения", UI.journal.world_title() == DailyWorld.title(TODAY), UI.journal.world_title())
	# Номер мира виден и в самой игре: страница «Мир» журнала.
	var home0: int = Game.voyage.home_seed
	Game.voyage.home_seed = 20261213
	var card: PackedStringArray = PackedStringArray()
	for line in UI.journal.world_card():
		card.append(String(line[0]))
	ok("страница «Мир» журнала называет номер мира — тот, с которого игра началась", UI.journal.world_number() == 20261213
			and card.size() >= 3 and card[2] == "Номер мира: 20261213. Назови его другу — у него будет такой же мир.", str(card))
	Game.creative = true
	var workshop: int = UI.journal.world_number()
	Game.creative = false
	Game.handmade = true
	var drawn: int = UI.journal.world_number()
	Game.handmade = false
	ok("в мастерской и в игре на её карте номера мира в журнале нет: такой мир по номеру не открыть", workshop < 0 and drawn < 0)
	Game.voyage.home_seed = home0


# ------------------------------------------------------------------ ТОТ ЖЕ ДЕНЬ

func _same_day() -> void:
	var slot: String = _slot(TODAY)
	_menu.show_screen("free")
	var info: Dictionary = MainMenu.daily_info(TODAY)
	var ses: Dictionary = MainMenu.daily_session(TODAY, info, false)
	ok("вернулся в тот же день — кнопка называет смену", _menu.daily_button.text == "Мир дня · 13 декабря · смена %d" % DAY
			and _menu.daily_note.text.contains("продолжишь со смены %d" % DAY) and _menu.daily_note.text.contains("«Загрузить»"),
			"%s | %s" % [_menu.daily_button.text, _menu.daily_note.text])
	ok("и продолжает мир из файла: сессия грузит слот мира дня, а не начинает новый", ses == {"mode": "single",
			"seed": 20261213, "hardcore": false, "load": slot} and DailyWorld.new_in(ses) == 0, str(ses))
	# Продолженный мир дня — обычное названное сохранение: main.gd входит в его слот.
	Net.session = ses
	Save.enter_slot(String(ses["load"]))
	ok("продолженный мир пишется в свой же слот", scene._enter_daily() == 0 and Save.slot == slot, Save.slot)
	Save.title = DailyWorld.title(TODAY)   # название приходит из файла при загрузке


# ------------------------------------------------------------------ ОДНА ЖИЗНЬ

func _one_life() -> void:
	var slot: String = _slot(TODAY)
	var kept: PackedByteArray = _bytes(slot)
	_menu.hardcore_box.button_pressed = true
	var ses: Dictionary = MainMenu.daily_session(TODAY, MainMenu.daily_info(TODAY), true)
	ok("«Одна жизнь: да» — кнопка зовёт в мир дня с начала, под ней сказано, что он не сохранится",
			_menu.daily_button.text == "Мир дня · 13 декабря" and _menu.daily_note.text.contains("Одна жизнь")
			and _menu.daily_note.text.contains("не сохранится"), "%s | %s" % [_menu.daily_button.text, _menu.daily_note.text])
	ok("сессия — новый мир дня с одной жизнью; начатый мир в слоте цел", bool(ses["hardcore"]) and not ses.has("load")
			and int(ses["seed"]) == 20261213 and DailyWorld.new_in(ses) == 20261213 and _bytes(slot) == kept, str(ses))
	_menu.hardcore_box.button_pressed = false
	ok("«Одна жизнь: нет» — кнопка снова продолжает начатый мир",
			_menu.daily_button.text == "Мир дня · 13 декабря · смена %d" % DAY, _menu.daily_button.text)


# ------------------------------------------------------------------ ЗАВТРА

func _tomorrow() -> void:
	var slot: String = _slot(TODAY)
	DailyWorld.fake_today = NEXT
	_menu.show_screen("free")
	var ses: Dictionary = MainMenu.daily_session(NEXT, MainMenu.daily_info(NEXT), false)
	ok("наступило завтра — кнопка зовёт в другой мир: число и номер новые", _menu.daily_button.text == "Мир дня · 14 декабря"
			and _menu.daily_note.text.contains("номер 20261214") and int(ses["seed"]) == 20261214 and int(ses["daily"]) == 20261214
			and not ses.has("load"), "%s | %s" % [_menu.daily_button.text, str(ses)])
	var row: Dictionary = {}
	for info in Save.list_saves():
		if String(info["slot"]) == slot:
			row = info
	ok("вчерашний мир лежит в «Загрузить» под своим названием", not row.is_empty() and bool(row["ok"])
			and MainMenu.save_row_text(row).begins_with("«Мир дня 13.12.2026» · ") and int(row["day"]) == DAY,
			MainMenu.save_row_text(row).replace("\n", " | ") if not row.is_empty() else "нет строки")
	ok("а его номер — та же дата: вчерашний мир открывается и по номеру", DailyWorld.number(DailyWorld.date_of(int(row.get("seed", 0)))) == 20261213
			and int(MainMenu.session_for("20261213", false)["seed"]) == 20261213)


# ------------------------------------------------------------------ ЧУЖОЙ МИР В СЛОТЕ

func _foreign() -> void:
	var slot: String = _slot(NEXT)
	# Кто-то сохранил под названием мира дня совсем другой мир (номер 777, смена 9).
	var file: FileAccess = FileAccess.open(Save.path_for(slot), FileAccess.WRITE)
	file.store_buffer(Save.encode({"version": Save.VERSION, "seed": 777, "title": DailyWorld.title(NEXT),
			"game": {"day_number": 9}, "world": {}, "player": {}}))
	file.close()
	var theirs: PackedByteArray = _bytes(slot)
	_menu.show_screen("free")
	ok("в слоте мира дня лежит мир с другим номером — кнопка его не продолжает", MainMenu.daily_info(NEXT).is_empty()
			and _menu.daily_button.text == "Мир дня · 14 декабря", _menu.daily_button.text)
	Net.session = MainMenu.daily_session(NEXT, MainMenu.daily_info(NEXT), false)
	Save.enter_slot("")
	scene._enter_daily()
	Game.day_number = 1
	UI.hud.clear_notes()
	var saved: bool = _save_as_world(20261214)
	ok("и не стирает: первая запись нового мира дня уводит его в слот «Прежний мир» байт в байт", saved
			and _bytes(_kept(1)) == theirs and int(Save.slot_info(slot)["seed"]) == 20261214 and int(Save.slot_info(_kept(1))["seed"]) == 777,
			Save.path_for(_kept(1)))
	ok("игроку сказано, где он, — тем названием, под которым мир стоит в «Загрузить»",
			note_has(UI.KEPT_NOTE % DailyWorld.title(NEXT)) and String(Save.slot_info(_kept(1))["title"]) == DailyWorld.title(NEXT)
			and Save.kept_title == "", _notes())
	ok("теперь кнопка продолжает новый мир дня", int(MainMenu.daily_info(NEXT).get("day", 0)) == 1
			and String(MainMenu.daily_session(NEXT, MainMenu.daily_info(NEXT), false).get("load", "")) == slot)
	# Мастерская и сетевая игра под названием мира дня — тоже не мир дня.
	file = FileAccess.open(Save.path_for(slot), FileAccess.WRITE)
	file.store_buffer(Save.encode({"version": Save.VERSION, "seed": 20261214, "title": DailyWorld.title(NEXT),
			"game": {"day_number": 2, "creative": true}, "world": {}, "player": {}}))
	file.close()
	var workshop: bool = MainMenu.daily_info(NEXT).is_empty()
	file = FileAccess.open(Save.path_for(slot), FileAccess.WRITE)
	file.store_string("не сохранение")
	file.close()
	ok("мастерская и нечитаемый файл в слоте мира дня — не мир дня: кнопка начнёт новый", workshop
			and MainMenu.daily_info(NEXT).is_empty())
	# Мир дня записали в другом краю (котолёт): у файла сид края, а номер мира — в записи рейсов.
	file = FileAccess.open(Save.path_for(slot), FileAccess.WRITE)
	file.store_buffer(Save.encode({"version": Save.VERSION, "seed": 987654, "biome": Biomes.SNOW, "title": DailyWorld.title(NEXT),
			"voyage": {"biome": Biomes.SNOW, "home_seed": 20261214}, "game": {"day_number": 6}, "world": {}, "player": {}}))
	file.close()
	var away: Dictionary = MainMenu.daily_info(NEXT)
	var back: Dictionary = MainMenu.daily_session(NEXT, away, false)
	_menu.show_screen("free")
	ok("мир дня, записанный в другом краю, — тот же мир дня: кнопка называет смену и грузит файл с его сидом",
			int(away.get("day", 0)) == 6 and int(away.get("home_seed", 0)) == 20261214 and int(away.get("seed", 0)) == 987654
			and _menu.daily_button.text == "Мир дня · 14 декабря · смена 6" and String(back.get("load", "")) == slot
			and int(back.get("seed", 0)) == 987654, "%s | %s" % [_menu.daily_button.text, str(back)])
	ok("в «Загрузить» у него номер мира, а не сид края", MainMenu.save_row_text(away).contains("мир № 20261214 · смена 6"),
			MainMenu.save_row_text(away).replace("\n", " | "))


# ------------------------------------------------------------------ ИМЯ И «СОЗДАТЬ ИГРУ»

func _nick_and_host() -> void:
	_menu.nick_edit.text = "a"
	_menu._on_nick_changed("a")
	var grey: bool = _menu.daily_button.disabled and _menu.single_button.disabled
	_menu.nick_edit.text = "Аня"
	_menu._on_nick_changed("Аня")
	ok("имя не годится — «Мир дня» серая, как «Новый мир»; имя поправили — снова нажимается", grey
			and not _menu.daily_button.disabled)
	# Одно слово на всех экранах (#985): число мира в форме хоста зовётся так же, как в
	# «Свободной игре», — «Номер мира»; слова «сид» игрок не видит.
	var label: Label = _menu.host_seed_edit.get_parent().get_parent().get_child(0) as Label
	ok("в форме «Создать игру» поле зовётся «Номер мира», подсказка в нём — как в «Свободной игре»", label != null
			and label.text == "Номер мира" and _menu.host_seed_edit.placeholder_text == _menu.seed_edit.placeholder_text
			and not _menu.host_seed_edit.placeholder_text.contains("сид"), "%s | %s" % [label.text if label != null else "?",
			_menu.host_seed_edit.placeholder_text])
	_menu.host_seed_edit.text = ""
	_menu.host_daily_button.pressed.emit()
	var form: Dictionary = MainMenu.host_form("Мурград Аня", _menu.host_seed_edit.text, 2, "")
	ok("«Создать игру»: кнопка «Мир дня» кладёт номер сегодняшнего мира в поле «Номер мира»", _menu.host_seed_edit.text == "20261214"
			and bool(form["ok"]) and int(form["seed"]) == 20261214
			and _menu.host_daily_button.get_parent() == _menu.host_seed_edit.get_parent(), str(form))
	# Сетевая игра на мире дня — с заданием (ADR-023, § 8): номер положила кнопка. Набранный руками
	# или поправленный после кнопки номер, мир из сохранения и глава — без задания.
	var filled: int = _menu.host_daily_filled
	var with_task: int = MainMenu.host_daily_of(int(form["seed"]), filled, "", "")
	var typed: int = MainMenu.host_daily_of(20261214, 0, "", "")
	var edited: int = MainMenu.host_daily_of(4242, filled, "", "")
	var loaded: int = MainMenu.host_daily_of(20261214, filled, "", "slot")
	var chapter: int = MainMenu.host_daily_of(20261214, filled, "first_flight", "")
	ok("«Создать игру» с кнопкой «Мир дня» — сетевая игра с заданием дня; номер руками, поправленный, мир из сохранения и глава — без задания",
			filled == 20261214 and with_task == 20261214 and typed == 0 and edited == 0 and loaded == 0 and chapter == 0,
			"кнопка %d: %d, руками %d, поправлен %d, из сохранения %d, глава %d" % [filled, with_task, typed, edited, loaded, chapter])


# ------------------------------------------------------------------ НАСТОЯЩИЙ ПУТЬ

## Из игры — в главное меню, «Свободная игра» → «Мир дня» → новый мир; «Сохранить и выйти в
## меню» → «Мир дня» ещё раз → тот же мир. Профиль меню — файл прогона: каким был, таким и
## останется.
func _real_run() -> void:
	var slot: String = _slot(TODAY)
	var profile_file: String = Profile.default_path()
	var had_profile: bool = FileAccess.file_exists(profile_file)
	var profile_bytes: PackedByteArray = FileAccess.get_file_as_bytes(profile_file) if had_profile else PackedByteArray()
	DailyWorld.fake_today = TODAY
	await _through_menu(slot)
	if had_profile:
		var file: FileAccess = FileAccess.open(profile_file, FileAccess.WRITE)
		file.store_buffer(profile_bytes)
		file.close()
	else:
		DirAccess.remove_absolute(profile_file)


func _through_menu(slot: String) -> void:
	# --- В меню.
	runner.carry_over()
	var old_scene: Node = scene
	scene.exit_to_menu()
	var menu: MainMenu = await _scene_of(func(sc: Node) -> bool: return sc is MainMenu)
	ok("из игры — в главное меню", menu != null and not is_instance_valid(old_scene))
	if menu == null:
		return
	await _frames(3)
	menu.free_button.pressed.emit()
	ok("«Свободная игра»: кнопка зовёт в мир сегодняшнего дня", menu.current_screen == "free"
			and menu.daily_button.is_visible_in_tree() and menu.daily_button.text == "Мир дня · 13 декабря", menu.daily_button.text)
	# --- «Мир дня»: новый мир.
	var menu_id: int = menu.get_instance_id()   # меню уйдёт — в лямбде не ссылка, а id
	menu.daily_button.pressed.emit()
	var world_scene: Node = await _game_scene(menu_id)
	ok("«Мир дня» — игра началась, мир построен по номеру дня", world_scene != null and runner.scene == world_scene
			and World.world_seed == 20261213 and not get_tree().paused, "номер мира %d" % World.world_seed)
	if world_scene == null:
		return
	scene = world_scene
	player = world_scene.get("player")
	player.invuln = 1.0e9
	await _frames(2)
	ok("игра пишется в слот мира дня; первая строка — про мир дня", Save.slot == slot and Save.title == DailyWorld.title(TODAY)
			and note_has("Мир дня 13 декабря. У всех котиков сегодня такой же!"), "слот %s | %s" % [Save.slot, _notes()])
	ok("пока не сохранились, файла мира дня нет, и основной слот пуст", not Save.exists(slot) and not Save.exists(Save.DEFAULT_SLOT))
	# Задание дня (§ 7): у 13 декабря — Большой Мур; в мире, где ему негде жить, — ночь.
	var task_key: String = String(DailyTask.task().get("key", ""))
	var task_line: String = DailyTask.line()
	ok("у мира дня есть задание дня — оно названо сразу за приветствием", DailyTask.number() == 20261213
			and task_key == ("mur" if Game.giant_home().is_finite() else "night") and task_line.begins_with("Задание дня: ")
			and note_has(task_line), "%s | %s" % [task_line, _notes()])
	# --- Поиграли: смена, метка в рюкзаке и выполненное задание. «Сохранить и выйти в меню».
	if task_key == "night":
		Game.nights_survived = 1
		DailyTask.check()
	else:
		DailyTask.note(task_key)
	Game.day_number = DAY
	player.inv.add(MARK_ID, MARK_N)
	var marks: int = player.inv.count_of(MARK_ID)
	var pm: PauseMenu = UI.pause
	pm.open()
	await _frames(2)
	runner.carry_over()
	old_scene = scene
	pm.exit_button.pressed.emit()
	ok("«Сохранить и выйти в меню» — файл в слоте мира дня, основной слот не тронут", Save.exists(slot)
			and not Save.exists(Save.DEFAULT_SLOT) and int(Save.slot_info(slot)["seed"]) == 20261213, Save.path_for(slot))
	menu = await _scene_of(func(sc: Node) -> bool: return sc is MainMenu)
	ok("снова главное меню", menu != null and not is_instance_valid(old_scene))
	if menu == null:
		return
	await _frames(3)
	ok("на главном экране «Продолжить» зовёт мир по названию", menu.continue_button.visible
			and menu.continue_button.text.contains(DailyWorld.title(TODAY)), menu.continue_button.text)
	menu.free_button.pressed.emit()
	ok("кнопка «Мир дня» называет смену этого мира", menu.daily_button.text == "Мир дня · 13 декабря · смена %d" % DAY,
			menu.daily_button.text)
	ok("под кнопкой — что задание дня выполнено", menu.daily_task_note.text.begins_with("Задание дня выполнено: "),
			menu.daily_task_note.text)
	# --- «Мир дня» ещё раз: тот же мир.
	menu_id = menu.get_instance_id()
	menu.daily_button.pressed.emit()
	world_scene = await _game_scene(menu_id)
	ok("«Мир дня» в тот же день — тот же мир из файла", world_scene != null and runner.scene == world_scene
			and World.world_seed == 20261213)
	if world_scene == null:
		return
	scene = world_scene
	player = world_scene.get("player")
	player.invuln = 1.0e9
	await _frames(2)
	ok("смена и рюкзак — как при сохранении; игра пишется в тот же слот под тем же названием", Game.day_number == DAY
			and player.inv.count_of(MARK_ID) == marks and Save.slot == slot and Save.title == DailyWorld.title(TODAY),
			"смена %d, метка %d из %d, слот %s" % [Game.day_number, player.inv.count_of(MARK_ID), marks, Save.slot])
	ok("про мир дня второй раз не говорят: это загрузка", not note_has("У всех котиков сегодня") and note_has("Забег загружен"), _notes())
	ok("задание дня осталось выполненным, и при загрузке об этом сказано", Game.daily_done and Game.daily_key == task_key
			and note_has("Задание дня выполнено: "), _notes())


## Ждать сцену, для которой cond истинно (кадрами: дерево может стоять). null — не дождались.
func _scene_of(cond: Callable) -> Node:
	for _i in SCENE_FRAMES:
		await get_tree().process_frame
		var sc: Node = get_tree().current_scene
		if sc != null and cond.call(sc):
			return sc
	return null


## Ждать сцену игры после меню с номером узла menu_id.
func _game_scene(menu_id: int) -> Node:
	return await _scene_of(func(sc: Node) -> bool:
			return sc.get_instance_id() != menu_id and sc.has_method("exit_to_menu") and sc.get("player") != null)


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
