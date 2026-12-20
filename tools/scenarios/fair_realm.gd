extends ScenarioBase
## Таблица созвездия (#1516, ADR-034): каждый мир кладёт в свою карточку в папке созвездия три
## лучших двора своей ярмарки, а участник ярмарки видит в журнале лучшие дворы других миров. Миры
## на наших серверах редко бывают полны одновременно: так соревнуются и те, кто играет в разное время.
##  * до первой сыгранной смены своей таблицы в карточке нет; после — ник, средний счёт, флажки;
##  * карточка с таблицей записывается в папку и читается соседом;
##  * в личной таблице и в журнале — лучшие дворы соседей: не больше трёх с мира, длинный ник
##    обрезан, счёт не выше потолка смены, кривые строки пропущены, мир без таблицы не показан;
##  * без созвездия (одиночная игра, свой хост) раздела нет;
##  * заголовок и строки миров целиком видны на телефоне при 150 % на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const DIR: String = "user://fair_realm_test/"


func run() -> void:
	Game.rivalry_pilot = false
	var uid: int = WormPets.uid_of(player)
	_wipe()
	Links.forced = true
	Links.configure(DIR, "Мурград")
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	ok("до первой сыгранной смены своей таблицы в карточке мира нет", not Links.card().has("fair"))
	_dawn()
	Game.fair.record(uid, "fish", 5)
	Game.fair.record(uid, "pay", 1)
	_dawn()
	var own: Array = [[String(player.nick).left(Fair.REALM_NICK), 18, 0]]
	ok("в карточке мира — свой двор: ник, средний счёт за смены, флажки", Links.card().get("fair") == own,
			str(Links.card().get("fair")))
	var path: String = DIR + "worlds/%s.json" % Links.id
	ok("карточка с таблицей записывается в папку и читается соседом", Links.write_card()
			and Links.parse_card(FileAccess.get_file_as_string(path), Links.id).get("fair") == own)
	_write_card("forest", "Резиновый лес", [["Кот", 99, 0], [42, 5, 0], ["", 3, 0], ["Очень длинное имя игрока", 12, 3]])
	_write_card("kosmo", "Космосклон", [["Аня", 27, 2], ["Боря", 21, 0], ["Кира", 15, 1], ["Лишний", 9, 0]])
	_write_card("yard", "Заводной двор", [])
	Links.neighbors(true)
	var realm: Array = Game.fair.view(player).get("realm", [])
	ok("в личной таблице — лучшие дворы соседей: три с мира, ник до шестнадцати знаков, счёт до потолка, кривое пропущено",
			realm == [{"world": "Резиновый лес", "rows": [["Кот", Fair.MAX_POINTS, 0], ["Очень длинное им", 12, 3]]},
			{"world": "Космосклон", "rows": [["Аня", 27, 2], ["Боря", 21, 0], ["Кира", 15, 1]]}], str(realm))
	var lines: Array = FarmBoard.realm_lines(Game.fair.view(player))
	ok("в журнале — заголовок и по строке на мир; мир без таблицы не показан", _board_has("Лучшие дворы ярмарки в других мирах:")
			and lines == ["Резиновый лес — Кот %d, Очень длинное им 12" % Fair.MAX_POINTS, "Космосклон — Аня 27, Боря 21, Кира 15"]
			and _board_has("Космосклон — Аня 27, Боря 21, Кира 15") and not _board_has("Заводной двор"), str(lines))
	ok("кривая таблица с хоста не ломает журнал", FarmBoard.realm_lines({"realm": [1, {"world": 5, "rows": []},
			{"world": "Мир", "rows": [["Ник", "много", 0], [1, 2, 3]]}, {"world": "Мир", "rows": "нет"}]}).is_empty()
			and FarmBoard.realm_lines({"realm": "нет"}).is_empty())
	var missing: PackedStringArray = _phone_hints(func() -> Array:
		return [Tr.s("Лучшие дворы ярмарки в других мирах:"), "Резиновый лес — Кот %d, Очень длинное им 12" % Fair.MAX_POINTS])
	ok("заголовок и строки миров целиком видны на телефоне при 150 % на шести языках", missing.is_empty(), ", ".join(missing))
	Links.configure("", "")
	Links.forced = false
	ok("без созвездия раздела нет", not Game.fair.view(player).has("realm") and not _board_has("Лучшие дворы ярмарки в других мирах:"))
	Game.fair.command(player, Fair.Act.LEAVE)
	_wipe()
	finish()


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


## Карточка соседнего мира в папке созвездия: живая, той же версии, с таблицей ярмарки rows
## (пустая — без поля «fair», как у мира, где ещё никто не сыграл смену).
func _write_card(file_id: String, title: String, rows: Array) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR + "worlds"))
	var card: Dictionary = {"id": file_id, "name": title, "biome": Biomes.MEADOW, "port": 24652, "addrs": [],
			"t": Time.get_unix_time_from_system(), "players": 0, "max": 40, "proto": Net.PROTO, "dock": false}
	if not rows.is_empty():
		card["fair"] = rows
	var f: FileAccess = FileAccess.open(DIR + "worlds/%s.json" % file_id, FileAccess.WRITE)
	f.store_string(JSON.stringify(card))
	f.close()


func _wipe() -> void:
	var worlds: String = ProjectSettings.globalize_path(DIR + "worlds")
	var d: DirAccess = DirAccess.open(worlds)
	if d != null:
		for fn in d.get_files():
			d.remove(fn)
	DirAccess.remove_absolute(worlds)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR))


func _board_has(phrase: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).contains(phrase):
				return true
	return false


## Строки-подсказки доски, которых не видно целиком на телефоне при 150 % (лёжа и стоя, шесть языков).
func _phone_hints(captions: Callable) -> PackedStringArray:
	var journal: JournalPanel = UI.journal
	var previous_language: String = Tr.language()
	var previous_touch: bool = UI.touch_on
	var previous_canvas: Vector2 = UI.force_canvas
	var previous_scale: float = UI.ui_scale
	var failures: PackedStringArray = []
	UI.touch_on = true
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for screen in [Vector2(1600, 720), Vector2(720, 1600)]:
		UI.force_canvas = screen
		UI.ui_scale = 1.5
		for language in Tr.languages():
			Tr.set_language(language, false)
			journal.refresh_board()
			for caption in captions.call():
				if not _hint_fits(journal, String(caption)):
					failures.append("%s, %s: %s" % [str(screen), language, caption])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.show_page(JournalPanel.PAGE_DIARY)
	journal.close()
	return failures


func _hint_fits(journal: JournalPanel, text: String) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] == "hint" and String(line["row"]["text"]).contains(text):
				return journal._block("rows").grow(0.5).encloses(placed["rect"])
	return false
