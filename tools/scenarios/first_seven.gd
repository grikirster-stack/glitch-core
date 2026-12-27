extends ScenarioBase
## Первая семёрка — одна на всю игру, и письма из семи краёв (ADR-039, глава 2; SevenLetters).
##
## Котик читает две главы дома и облетает все края по порядку котолёта. В каждом:
##  * семёрка, дневник и записки — те же, что дома; сид края — от сида дома;
##  * хозяева мастерских, тайники и таблички — от сида края (кто где работал, раскладка не меняла), а
##    клички на табличках — наших котиков;
##  * три любых терминала отдают письмо по порядку, дальше терминалы читают главы дневника, которых ещё нет,
##    а кончились главы — записки;
##  * над терминалами — конверты, пока письмо не сложено; прочитанный кусочек — на листке.
## В «Снегу» терминал читают клавишей, как игрок, а мир сохраняют и загружают. Потом — домой.

const SLOT: String = "seven_scn"

var _slot0: String = ""
var _home: int = 0
var _was: Array = []
var _marks: LetterMarks = null


const OUR_WORLDS: Array[String] = ["murgrad", "kosmosklon", "rubber_forest", "clockwork_yard"]


func run() -> void:
	_slot0 = Save.slot
	Save.slot = SLOT
	player.invuln = 1.0e9
	await wait(0.3)
	var v: Voyage = Game.voyage
	_home = World.world_seed
	for n in get_tree().current_scene.get_children():
		if n is LetterMarks:
			_marks = n
	ok("узел писем в сцене есть, дома писем нет", _marks != null and Lore.letter_land() == -1 and Tech.next_letter_page() == -1)
	if _marks == null:
		_done()
		return
	_was = _seven()
	ok("дома терминалы читают главы", _read(0) == [0] and _read(3) == [3], str(Tech.read_chapters))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77
	Tech.add_fragment(Lore.note(rng))
	var note: String = Lore.read(String(Tech.fragments[0]))
	_check_texts()
	_check_names()

	for land in SevenLetters.LANDS.size():
		var b: String = SevenLetters.LANDS[land]
		ok("%s: долетели" % Biomes.name_of(b), v.travel(b) and World.biome == b and Lore.letter_land() == land)
		await wait(0.4)
		ok("%s: сид края — от сида дома" % Biomes.name_of(b), World.world_seed == Biomes.world_seed(_home, b)
				and v.home_seed == _home, "%d, дом %d" % [World.world_seed, v.home_seed])
		ok("%s: семёрка и дневник те же, записка тоже" % Biomes.name_of(b), _seven() == _was
				and Lore.read(String(Tech.fragments[0])) == note)
		_check_ruins(b)
		if land < 2:
			var way: String = Tr.shown(Game.village_hint_text(player.global_position))
			ok("%s: %s" % [Biomes.name_of(b), "первый чужой край — Мурград прилетел следом" if land == 0
					else "дальше об этом не повторяют"], way.contains("прилетел следом") == (land == 0) and way.length() <= 140, way)
		if land == 0:
			await _read_by_hand()
			_check_far_paper()
			await _check_save(v)
		_read_letter(land)

	ok("все семь писем сложены", Tech.letters_done() == 7 and Tech.chapters_read() == 9, str(Tech.read_chapters))
	ok("домой: семёрка та же, писем тут нет", v.travel(Biomes.MEADOW) and World.world_seed == _home and _seven() == _was
			and Lore.letter_land() == -1)
	_check_lost(v)
	await _check_journal()
	_done()


func _done() -> void:
	clear_input()
	for b in Biomes.ORDER:
		Save.remove(Game.voyage.park_slot(b))
	Save.remove(SLOT)
	Save.slot = _slot0
	finish()


## Слепок семёрки и дневника: клички, двойник, главы с авторами и местами.
func _seven() -> Array:
	var out: Array = [String(Lore.impostor["full"])]
	for c in Lore.crew:
		out.append("%s %s «%s»" % [c["role"], c["full"], c["callsign"]])
	for i in Lore.chapter_count():
		out.append("%s / %s / %s" % [Lore.chapter_place(i), Lore.chapter_author(i)["full"], Lore.chapter(i)])
	return out


## Прочитать терминал главы chapter — как Player по E; итог — какие страницы прибавились.
func _read(chapter: int) -> Array:
	for t in World.terminals:
		if int(World.terminal_chapters.get(t, -1)) == chapter:
			var had: int = Tech.read_chapters.size()
			player._read_terminal(t)
			return Tech.read_chapters.slice(had)
	return []


## Тексты писем: одна подпись с припиской двойника — у котика с двойником, у остальных только позывной.
func _check_texts() -> void:
	var twins: Array = []
	var long: Array = []
	for land in SevenLetters.LANDS.size():
		var who: Dictionary = Lore.letter_author(land)
		if String(who["role"]) != SevenLetters.ROLES[land] or not Lore.letter_sign(land).contains(String(who["callsign"])):
			long.append("подпись %d" % land)
		if Lore.letter_twin(land) != "":
			twins.append(String(who["full"]))
		if Lore.lap_hint(land).length() > SevenLetters.MAX_LEN or not Lore.lap_hint(land).contains(String(who["name"])) \
				or Lore.lap_hint(land).contains("{"):
			long.append("облёт: %s" % Lore.lap_hint(land))
		for part in SevenLetters.PARTS:
			if Lore.letter_part(land, part).length() > SevenLetters.MAX_LEN:
				long.append("%d.%d" % [land, part])
	ok("письма: автор — по роли края, кусочек не длиннее %d знаков" % SevenLetters.MAX_LEN, long.is_empty(), str(long))
	ok("приписка двойника — ровно под одним письмом, его котика", twins == [String(Lore.impostor["full"])], str(twins))
	ok("письмо кончается именем того, кто ищет дальше", Lore.letter_part(0, 2).contains(String(Lore.letter_author(1)["name"])),
			Lore.letter_part(0, 2))


## Тёзок нет (ADR-039, правило 10): письма пишут те, кого ищут, — а не дровосек с пенька, не
## покупатель у прилавка и не червь из норы. У соседа, соперников, хранителей и котят имена тоже свои.
func _check_names() -> void:
	var own: Array = ["Пушок", "Снежок", "Ириска"] + Village.KITTENS.values()
	var keepers: Array = []
	var same: Array = []
	for file in DirAccess.get_files_at("res://worlds"):
		if file.ends_with(".json"):
			var pack: Dictionary = WorldPack.parse(WorldPack.read_file("res://worlds/" + file)).get("pack", {})
			var keeper: String = String((pack.get("keeper", {}) as Dictionary).get("name", ""))
			if keeper != "":
				keepers.append(keeper)
			if own.has(keeper) or (Farm.NAMES as Array).has(keeper):
				same.append("%s: %s" % [file, keeper])
	for n in own:
		if own.count(n) > 1 or (Farm.NAMES as Array).has(n):
			same.append(n)
	ok("у соседа, соперников, хранителей наших миров и котят имена свои", same.is_empty() and keepers.size() > 3,
			"%s, хранители %s" % [str(same), str(keepers)])
	var others: Array = own + keepers + Workers.NAMES + Farm.NAMES
	for npc in Village.NPCS:
		others.append(String(npc["name"]).get_slice("-", 0))
	# Имена червей только дописывают: занятое достаётся новому последним (WormPets.free_name).
	var worms: Array = range(WormPets.NAMES.size()).filter(func(i) -> bool:
		return others.has(WormPets.NAMES[i]) and not WormPets.name_known(i))
	ok("новый червь тоже не тёзка: ни работника, ни соперника, ни хранителя, ни покупателя", worms.is_empty(), str(worms))
	same = (Lore.NAMES_M + Lore.NAMES_F + Lore.CALLSIGNS).filter(func(n) -> bool:
		return others.has(n) or WormPets.NAMES.has(n))
	ok("клички и позывные семёрки — только их: ни у котёнка, ни у соседа, ни у работника, ни у покупателя, ни у червя,"
			+ " ни у хранителя таких нет", same.is_empty(), str(same))
	# Наши миры не стучат: имя у них уже есть, и дал его хранитель. Об этом — последняя строка приветствия.
	var silent: Array = []
	for file in OUR_WORLDS:
		var pack: Dictionary = WorldPack.parse(WorldPack.read_file("res://worlds/%s.json" % file)).get("pack", {})
		var keeper: String = String((pack.get("keeper", {}) as Dictionary).get("name", ""))
		var intro: Array = (pack.get("lore", {}) as Dictionary).get("intro", [])
		var last: String = String(intro[-1]) if not intro.is_empty() else ""
		if keeper == "" or not last.contains("стучал") or not last.contains("%s отозвался" % keeper):
			silent.append("%s: %s" % [file, last])
	ok("приветствие наших миров говорит, кто отозвался на стук и дал миру имя", silent.is_empty(), " | ".join(PackedStringArray(silent)))
	_check_names_abroad(Village.KITTENS.values() + ["Снежок", "Ириска"] + keepers + Workers.NAMES + Farm.NAMES)


## В переводах тёзок тоже нет: по-турецки «Pamuk» звали и Пушка-соседа, и Тучку из семёрки, а «Zıpzıp» —
## и хранителя Попрыгуна, и червя Пружинку.
func _check_names_abroad(others: Array) -> void:
	var same: Array = []
	for code in Tr.languages():
		Tr.set_language(code, false)
		var known: Dictionary = {}
		for n in others:
			known[Tr.s(String(n))] = n
		for npc in Village.NPCS + [Village.NEIGHBOUR_NPC]:
			# «Canelo, el herrero», «Demirci Sarman»: кличка — одно из слов.
			for word in Tr.s(String(npc["name"])).replace(",", "").split(" "):
				known[word] = npc["name"]
		for n in WormPets.NAMES:
			var shown: String = Tr.s(String(n))
			if known.get(shown, n) != n:
				same.append("%s: «%s» — червь %s и %s" % [code, shown, n, known[shown]])
			known[shown] = n
		for n in Lore.NAMES_M + Lore.NAMES_F + Lore.CALLSIGNS:
			if known.has(Tr.s(String(n))):
				same.append("%s: «%s» — %s и %s" % [code, Tr.s(String(n)), n, known[Tr.s(String(n))]])
	Tr.set_language(Tr.SOURCE, false)
	ok("в переводах тёзок тоже нет ни у семёрки, ни у червей (языков: %d)" % Tr.languages().size(),
			same.is_empty() and Tr.languages().size() > 5, " | ".join(PackedStringArray(same)))


## Мастерские края: роли, места и тайники — как у лора, собранного от сида края целиком (так было до
## ADR-039), а клички на табличках — наши.
func _check_ruins(b: String) -> void:
	var quiet0: bool = Lore.quiet
	Lore.quiet = true
	Lore.generate(World.world_seed)
	var roles: Array = []
	for i in Lore.RUIN_COUNT:
		roles.append(String(Lore.ruin_owner(i)["role"]))
	Lore._built = false   # собрать заново, как в игре: семёрка — от дома
	var bad: Array = []
	for rc in World.ruin_caches:
		var i: int = int(rc["index"])
		var owner: Dictionary = Lore.ruin_owner(i)
		if String(rc["role"]) != roles[i] or String(owner["role"]) != roles[i]:
			bad.append("%d: роль" % i)
		if String(rc["name"]) != Lore.place_name("ruin", i) or rc["sign"].title != rc["name"] or rc["owner"] != owner["full"]:
			bad.append("%d: табличка «%s»" % [i, rc["name"]])
		if Lore.terminal_place(Lore.BASE_TERMINALS + i) != String(rc["name"]):
			bad.append("%d: место терминала" % i)
		var items: Array = []
		for s in (rc["chest"] as Chest).slots:
			if not s.is_empty():
				items.append([s.id, s.count])
		if items != World.ruin_cache_loot(i, roles[i]):
			bad.append("%d: тайник" % i)
	Lore.quiet = quiet0
	ok("%s: мастерские и тайники — от сида края, клички — наши" % Biomes.name_of(b), bad.is_empty()
			and World.ruin_caches.size() == Lore.RUIN_COUNT, str(bad))


## «Снег», первый терминал — клавишей: подойти к лагерю и держать E.
func _read_by_hand() -> void:
	var t: Vector2i = Vector2i(-1, -1)
	for c in World.terminals:
		if int(World.terminal_chapters.get(c, -1)) == 1:
			t = c
	ok("конверт висит над каждым терминалом края", _marks.cells.size() == World.terminals.size() and _marks.cells.has(t),
			"%d из %d" % [_marks.cells.size(), World.terminals.size()])
	stand_beside(t)
	await wait(0.4)
	hold(KEY_E)
	var read: bool = await wait_until(func() -> bool: return Tech.letter_parts(0) == 1, 4.0)
	release(KEY_E)
	ok("E у терминала: первый кусочек письма, а не глава", read and Tech.read_chapters.back() == SevenLetters.page(0, 0),
			str(Tech.read_chapters))
	ok("в ленте — какое письмо и который кусочек", note_has("Письмо из Снега: кусочек 1 из 3"), str(note_texts()))
	ok("и место терминала с подарком", note_has("кусочек письма") and note_has(Lore.terminal_place(1)), str(note_texts()))
	await wait(0.3)
	var paper: LetterMarks.Paper = _marks.paper
	ok("над терминалом листок с этим кусочком", paper.visible and paper.title == "Письмо из Снега · 1/3"
			and paper.text == HUD.device_words(Lore.letter_part(0, 0)), paper.text)
	ok("конвертов стало на один меньше", _marks.cells.size() == World.terminals.size() and not _marks.cells.has(t))


## Терминал у края экрана прочёл друг, а с облёта планеты письмо привёз экипаж: листок — над своим котиком, и
## кусочки ждут очереди. Раньше он вставал к терминалу друга, тут же решал, что от него ушли, и пропадал вместе с
## остальными (сид 5150: в кабине показали один кусочек из трёх). Всё за один кадр: экран прежний.
func _check_far_paper() -> void:
	var paper: LetterMarks.Paper = _marks.paper
	var spot: Vector2 = _marks._paper_at
	var here: Vector2 = player.global_position
	var friend: Node2D = Node2D.new()
	friend.position = spot
	Game.players.append(friend)
	player.global_position.x += LetterMarks.PAPER_FAR + 20.0
	_marks._on_page(SevenLetters.page(0, 1))
	_marks._tend_paper(0.1)
	ok("письмо у края экрана читает друг — листок над своим котиком и не гаснет", OnScreen.view(_marks).has_point(spot)
			and not _marks._paper_at.is_finite() and paper.title == "Письмо из Снега · 2/3" and paper.left > 3.0,
			"%s, «%s», ещё %.1f с" % [str(_marks._paper_at), paper.title, paper.left])
	var cabin: Rocket = Rocket.new()
	player.house = cabin
	paper.close()
	for part in SevenLetters.PARTS:
		_marks._on_page(SevenLetters.page(1, part))
	_marks._tend_paper(0.1)
	ok("письмо с облёта экипаж читает целиком, хоть у терминала рядом и стоит друг", paper.left > 3.0
			and paper.title == "%s · 1/3" % Lore.letter_title(1) and _marks._sheets.size() == SevenLetters.PARTS - 1,
			"«%s», ещё %.1f с, в очереди %d" % [paper.title, paper.left, _marks._sheets.size()])
	player.house = null
	cabin.free()
	var screen: Rect2 = Rect2(Vector2.ZERO, UI.hud.size)
	var outside: Array = []
	for x in range(0, int(screen.size.x) + 1, 20):
		for y in range(40, int(screen.size.y), 40):
			var place: Rect2 = paper.fit(UI.hud, Vector2(x, y))
			if not screen.encloses(place):
				outside.append([Vector2i(x, y), place])
	ok("где бы ни стоял терминал на экране, листок весь на экране", outside.is_empty() and screen.has_area(),
			"%d мест, первое %s" % [outside.size(), str(outside.slice(0, 1))])
	Game.players.erase(friend)
	friend.free()
	player.global_position = here
	_marks._sheets.clear()
	paper.close()


## Сохранить и загрузить в «Снегу», начав с другого сида дома: семёрка вернётся из файла.
func _check_save(v: Voyage) -> void:
	ok("сохранение в «Снегу»", Save.save_game(SLOT))
	Tech.reset()
	v.home_seed = _home + 1
	var other: bool = _seven() != _was
	ok("загрузка в «Снег»", Save.load_game(SLOT), Save.last_error)
	await wait(0.3)
	ok("после загрузки — семёрка дома, кусочек письма и таблички с её кличками", other and _seven() == _was
			and Tech.letter_parts(0) == 1 and World.ruin_caches[0]["sign"].title == Lore.place_name("ruin", 0),
			"%s, %s" % [str(Tech.read_chapters), World.ruin_caches[0]["sign"].title])


## Дочитать письмо края land любыми терминалами, потом — главу и записку.
func _read_letter(land: int) -> void:
	var order: Array = [6, 1, 4, 0, 8, 2, 5, 7]   # терминалы вразнобой: письмо всё равно по порядку
	var want: Array = range(SevenLetters.page(land, Tech.letter_parts(land)), SevenLetters.page(land + 1, 0))
	var got: Array = []
	while not Tech.letter_done(land) and not order.is_empty():
		got.append_array(_read(int(order.pop_front())))
	ok("%s: письмо сложилось по порядку" % Biomes.name_of(SevenLetters.LANDS[land]), got == want, "%s / %s" % [str(got), str(want)])
	_marks._poll()
	ok("%s: письмо сложено — конвертов нет" % Biomes.name_of(SevenLetters.LANDS[land]), _marks.cells.is_empty()
			and Tech.next_letter_page() == -1)
	var world_log: String = " ".join(Chronicle.lines())
	ok("%s: хроника этого края помнит своё письмо" % Biomes.name_of(SevenLetters.LANDS[land]), world_log.count("Сложено:") == 1
			and world_log.contains("Сложено: «%s»" % SevenLetters.TITLES[land]), world_log)
	# Дальше терминал читает главу, которой ещё нет, а прочитаны все — записку.
	var notes0: int = Tech.fragments.size()
	var chapters0: int = Tech.chapters_read()
	var fresh: int = 0
	for c in order:
		fresh += _read(int(c)).size()
	ok("%s: дальше — главы, которых ещё нет, и записки" % Biomes.name_of(SevenLetters.LANDS[land]),
			fresh == mini(order.size(), Lore.chapter_count() - chapters0) and Tech.chapters_read() == chapters0 + fresh
			and Tech.fragments.size() == notes0 + order.size() - fresh,
			"глав +%d, записок +%d" % [fresh, Tech.fragments.size() - notes0])


## Старая игра: все терминалы края прочли до того, как в игре появились письма. Письмо не пропадает —
## его отдаёт посадка.
func _check_lost(v: Voyage) -> void:
	Tech.read_chapters = [0, 3]
	ok("назад в «Снег»", v.travel(Biomes.SNOW))
	World.terminals.resize(1)
	Tech.find_lost_letter()
	ok("терминал остался один — два кусочка отдала посадка", Tech.letter_parts(0) == 2, str(Tech.read_chapters))
	World.terminals.clear()
	Tech.find_lost_letter()
	Tech.find_lost_letter()
	ok("терминалов нет — письмо сложено", Tech.letter_done(0) and Tech.read_chapters.size() == 5, str(Tech.read_chapters))
	v.visited = PackedStringArray([Biomes.SNOW])
	ok("игра началась не дома (край дня) — писем нет", Lore.letter_land() == -1)
	v.visited = PackedStringArray([Biomes.MEADOW, Biomes.SNOW])


## Журнал: письмо — второй список, листок помещается в окно на ПК и на телефоне.
func _check_journal() -> void:
	var journal: JournalPanel = UI.journal
	Tech.read_chapters = [0, 3]
	journal.open()
	await wait(0.2)
	ok("писем нет — вкладок в списке нет", not journal.list_tab_rect(true).has_area() and journal.header_stats().begins_with("глав 2/9 · записок"),
			journal.header_stats())
	journal.close()
	Tech.read_chapters = [0, 3, SevenLetters.page(0, 0), SevenLetters.page(0, 1), SevenLetters.page(0, 2), SevenLetters.page(1, 0)]
	journal.open()
	await wait(0.2)
	ok("журнал открылся на последнем письме", journal.show_letters and journal.selected == SevenLetters.FIRST_PAGE + 1, str(journal.selected))
	ok("счёт: главы отдельно, письма отдельно", journal.header_stats() == "глав 2/9 · писем 1/7", journal.header_stats())
	ok("строка письма: край и кусочки", journal.letter_label(0) == "Снег · 3/3" and journal.letter_label(1) == "Грибной лес · 1/3"
			and journal.letter_label(2).contains(JournalPanel.LOCKED), "%s, %s" % [journal.letter_label(1), journal.letter_label(2)])
	var kinds: Callable = func(land: int) -> Array:
		return journal.letter_pieces(land, 400.0).map(func(piece: Dictionary) -> String: return String(piece["kind"]))
	ok("чего не хватает, видно, и где искать — сказано", kinds.call(1) == ["piece", "hole", "hole"]
			and String(journal.letter_pieces(1, 400.0)[1]["text"]).contains("Грибной лес"), str(kinds.call(1)))
	var signed: Array = ["piece", "piece", "piece", "sign"] + (["twin"] if Lore.letter_twin(0) != "" else [])
	ok("под сложенным письмом — подпись", kinds.call(0) == signed, str(kinds.call(0)))
	journal._click(journal.list_tab_rect(false).get_center())
	ok("вкладка «ГЛАВЫ» — последняя прочитанная глава", not journal.show_letters and journal.selected == 3)
	journal._click(journal.list_tab_rect(true).get_center())
	journal._click(journal._chapter_rect(0).get_center())
	ok("клик по строке письма открывает его", journal.selected == SevenLetters.FIRST_PAGE, str(journal.selected))
	journal._click(journal._chapter_rect(4).get_center())
	ok("ненайденное письмо не открывается", journal.selected == SevenLetters.FIRST_PAGE, str(journal.selected))
	var touch0: bool = UI.touch_on
	for touch in [false, true]:
		UI.touch_on = touch
		journal._lay_key = []
		var room: Rect2 = journal._block("text")
		var need: float = journal._text_need(room.size.x)
		var rows: Rect2 = journal._chapter_rect(8)
		ok("письмо целиком и девять строк списка помещаются (%s)" % ("телефон" if touch else "ПК"), need <= room.size.y + 1.0
				and rows.end.y <= journal._block("chapters").end.y + 1.0, "нужно %.0f, есть %.0f" % [need, room.size.y])
	UI.touch_on = touch0
	_check_screens(journal)
	journal._lay_key = []
	journal.close()


## Экраны: [название, холст, размер интерфейса, телефон ли].
const SCREENS: Array = [
	["ПК", Vector2(1280, 720), 1.0, false],
	["телефон лёжа", Vector2(1600, 720), 2.5, true],
	["телефон лёжа, 16:9", Vector2(1280, 720), 2.0, true],
	["телефон стоя", Vector2(1280, 2844), 2.5, true],
]


## Все семь сложенных писем на шести языках: с подписью, а у одного — и с припиской двойника. Листок целиком в
## окне и ни на кого не налезает: на телефоне лёжа приписка раньше уходила за край.
func _check_screens(journal: JournalPanel) -> void:
	var touch0: bool = UI.touch_on
	var scale0: float = UI.ui_scale
	var language: String = Tr.language()
	Tech.read_chapters = range(SevenLetters.page_total())
	for screen in SCREENS:
		UI.touch_on = bool(screen[3])
		UI.set_ui_scale(float(screen[2]), false)
		UI.force_canvas = screen[1]
		var bad: Array = []
		var twins: int = 0
		for lang in Tr.languages():
			Tr.set_language(lang, false)
			journal.open()
			for land in SevenLetters.LANDS.size():
				journal.selected = SevenLetters.FIRST_PAGE + land
				journal._lay_key = []
				var text: Rect2 = journal._block("text")
				var need: float = journal._text_need(text.size.x)
				twins += int(Lore.letter_twin(land) != "")
				if need - 6.0 > text.size.y + 1.0 or not Rect2(journal._panel_pos(), journal._panel_size()).encloses(text):   # 6 — поле под листком
					bad.append("%s, письмо %d: нужно %.0f, есть %.0f" % [lang, land, need, text.size.y])
				for other in ["chapters", "notes", "bp", "crew"]:
					var place: Rect2 = journal._block(other)
					if place.has_area() and place.position.x + 1.0 < text.end.x and place.end.x - 1.0 > text.position.x \
							and place.position.y + 1.0 < text.end.y and place.end.y - 1.0 > text.position.y:
						bad.append("%s, письмо %d: налезло на %s" % [lang, land, other])
		ok("%s: сложенное письмо целиком в окне, и приписка двойника тоже" % screen[0], bad.is_empty() and twins == Tr.languages().size(),
				"%d: %s" % [bad.size(), str(bad.slice(0, 6))])
	Tr.set_language(language, false)
	UI.touch_on = touch0
	UI.set_ui_scale(scale0, false)
	UI.force_canvas = Vector2.ZERO
