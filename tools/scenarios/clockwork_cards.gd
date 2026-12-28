extends ScenarioBase
## Заводной котик, этап 5 (ADR-008 § 3.7, docs/clockwork.md): перфокарты.
##  * карта — лента, которую котик поймёт: чужая команда, несошедшиеся блоки, пустая и длинная
##    лента — не карта; у карты игрока нет названия, у карты хозяина мира — есть;
##  * код карты одной строкой: туда и обратно, обрывок и чужой текст — словами почему;
##  * список карт: та же лента не двоится, лишние уходят с начала;
##  * команды окна собирают на пульте ленту карты клетка за клеткой (и вложенные блоки);
##  * окно: кнопка «карты», «записать ленту», выбор карты, «на ленту», «код» и «вставить код»,
##    «в мир» и «взять себе», «стереть», вкладки, пустой список, тап мимо рамки; раскладки;
##  * карты мира: сохранение, чистка названий, предел; карты хозяина мира из файла мира.

const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const END: int = ClockworkConsole.Cmd.END
const NONE: int = ClockworkConsole.Why.NONE
## Клетка без команды: младшие биты пусты, а в старших — номер второго ряда, которого котик не
## знает (0x10 — это «пни», этап 7; 0x20 — «рой»; 0x30 — команда, которой нет).
const ALIEN: int = 0x30
## Ленты для проверки сборки: подряд, блоки, блок в блоке, «если — иначе», полная лента.
const TAPES: Array = ["шаг шаг кругом", "повтори 3 шаг конец", "повтори 9 повтори 2 шаг конец кругом конец",
		"если кругом иначе шаг конец", "пока шаг конец кругом пока шаг конец кругом",
		"возьми повтори 4 шаг конец положи кругом повтори 4 шаг конец кругом",
		"повтори 6 если вверх иначе шаг конец конец", "если конец пока конец повтори 5 конец",
		"шаг повтори 2 если шаг иначе кругом конец конец шаг пока жди конец вверх вниз возьми"]

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 6)
	clear_box(_o - Vector2i(4, 4), 30, 12)
	ClockworkCards.save_mine([])
	Game.set_world_cards([])
	await wait(0.2)
	_data()
	_code()
	_lists()
	_load_ops()
	await _window()
	_layouts()
	_world()
	_world_file()
	ClockworkCards.save_mine([])
	clear_input()
	finish()


func _card(words: String, by: String = "", name: String = "") -> Dictionary:
	return {"tape": words, "by": by, "name": name}


func _data() -> void:
	var c: Dictionary = ClockworkCards.clean(_card("повтори 3 шаг конец", "  Кира  ", "Моя лента"))
	ok("карта — лента клетками, автор и название; пробелы по краям срезаны", c.get("tape") == [ClockworkConsole.rep(3), STEP, END]
			and c.get("by") == "Кира" and c.get("name") == "Моя лента", str(c))
	var bad: Array = []
	for v in [_card(""), _card("шаг лети"), _card("повтори 3 шаг"), _card("шаг конец"), {"tape": [STEP, ALIEN]}, {"tape": "x"},
			{"by": "Кира"}, "шаг", {"tape": [STEP, "шаг"]}, {"tape": _many(STEP, Balance.CLOCKWORK_TAPE + 1)}]:
		if not ClockworkCards.clean(v).is_empty():
			bad.append(str(v).substr(0, 40))
	ok("не карта: пустая лента, чужое слово, клетка без команды, блок без «конец», лишний «конец», длиннее %d клеток, мусор" % Balance.CLOCKWORK_TAPE,
			bad.is_empty(), "; ".join(bad))
	var full: Dictionary = ClockworkCards.clean({"tape": _many(STEP, Balance.CLOCKWORK_TAPE)})
	ok("полная лента — карта; длинные автор и название обрезаны", (full.get("tape", []) as Array).size() == Balance.CLOCKWORK_TAPE
			and String(ClockworkCards.clean(_card("шаг", "к".repeat(60), "н".repeat(60)))["by"]).length() == ClockworkCards.BY_MAX
			and String(ClockworkCards.clean(_card("шаг", "", "н".repeat(60)))["name"]).length() == ClockworkCards.NAME_MAX)
	ok("карту зовут по номеру, а карту хозяина мира — по названию; лента карты читается словами",
			ClockworkCards.title(ClockworkCards.clean(_card("шаг")), 3) == "Карта 3"
			and ClockworkCards.title(ClockworkCards.clean(_card("шаг", "", "Лестница")), 3) == "Лестница"
			and ClockworkCards.text(c) == "повтори 3, шаг, конец", ClockworkCards.text(c))
	var m: ClockworkConsole = ClockworkConsole.new()
	m.set_tape("пока шаг конец кругом")
	var from_console: Dictionary = ClockworkCards.of_console(m, "Тим")
	m.set_tape("повтори 2 шаг")
	var broken: Dictionary = ClockworkCards.of_console(m, "Тим")
	m.clear_tape()
	ok("карта с ленты пульта; пустая лента и лента, которую котик не понимает, на карту не ложатся",
			ClockworkCards.text(from_console) == "пока, шаг, конец, кругом" and from_console.get("by") == "Тим"
			and broken.is_empty() and ClockworkCards.of_console(m, "Тим").is_empty(), str(from_console))
	m.free()


func _code() -> void:
	var worst: int = 0
	var back_ok: bool = true
	for words in TAPES:
		var card: Dictionary = ClockworkCards.clean(_card(String(words), "Кира"))
		var code: String = ClockworkCards.encode(card)
		worst = maxi(worst, code.length())
		var back: Dictionary = ClockworkCards.decode("держи карту: %s — и запускай!" % code)
		back_ok = back_ok and code.begins_with(ClockworkCards.PREFIX) and ClockworkCards.same(back, card) and back.get("by") == ""
	ok("код карты — одна строка: туда и обратно, и из середины сообщения; автора в коде нет", back_ok and worst <= 31,
			"самый длинный код — %d знаков" % worst)
	var said: Array = []
	for pair in [["привет", "это не код карты"], [ClockworkCards.PREFIX, "код оборван"], [ClockworkCards.PREFIX + "A", "код оборван"],
			[ClockworkCards.PREFIX + "MDAw", "котик не поймёт"], [ClockworkCards.PREFIX + "CAE", "котик не поймёт"]]:
		var got: Dictionary = ClockworkCards.decode(String(pair[0]))
		if not got.is_empty() or not ClockworkCards.last_error.contains(String(pair[1])):
			said.append("«%s» → %s, «%s»" % [pair[0], str(got), ClockworkCards.last_error])
	ok("не код: чужой текст, обрывок, лента с клеткой без команды и с блоком без «конец» — словами почему", said.is_empty(),
			"; ".join(said))
	ok("негодная карта кода не даёт", ClockworkCards.encode({"tape": [ALIEN]}) == "" and ClockworkCards.encode({}) == "")
	ok("число в байте клетки держится только у «повтори»: у остальных команд оно срезается",
			ClockworkCards.clean({"tape": [STEP | 0x50, ClockworkConsole.rep(7), END]}).get("tape") == [STEP, ClockworkConsole.rep(7), END])


func _lists() -> void:
	var list: Array = []
	var a: int = ClockworkCards.put(list, _card("шаг", "Кира"), 3)
	var b: int = ClockworkCards.put(list, _card("кругом", "Кира"), 3)
	var again: int = ClockworkCards.put(list, _card("шаг", "Тим"), 3)
	ok("та же лента в списке не двоится: карта переезжает в конец, автор — новый", a == 0 and b == 1 and again == 1
			and list.size() == 2 and ClockworkCards.text(list[0]) == "кругом" and list[1]["by"] == "Тим", str(list))
	ClockworkCards.put(list, _card("жди"), 3)
	ClockworkCards.put(list, _card("вверх"), 3)
	ok("лишние карты уходят с начала списка; негодная не встаёт", list.size() == 3 and ClockworkCards.text(list[0]) == "шаг"
			and ClockworkCards.put(list, _card("шаг лети"), 3) == -1 and list.size() == 3, str(list))
	var named: Array = [ClockworkCards.clean(_card("шаг шаг", "Винтик", "Два шага"))]
	ClockworkCards.put(named, _card("шаг шаг", "Кира"), 3)
	ok("название карты хозяина мира остаётся за ней", named.size() == 1 and named[0]["name"] == "Два шага", str(named))
	Profile.write_cards([_card("шаг"), {"tape": [ALIEN]}, _card("повтори 2 шаг конец", "Кира")])
	ClockworkCards.forget_mine()
	var mine: Array = ClockworkCards.mine()
	ok("свои карты живут в профиле; негодная запись из профиля в список не идёт", mine.size() == 2
			and ClockworkCards.text(mine[1]) == "повтори 2, шаг, конец" and mine[1]["by"] == "Кира", str(mine))
	Profile.write_cards([])
	var cached: int = ClockworkCards.mine().size()
	ClockworkCards.save_mine([_card("жди")])
	var on_disk: Array = Profile.read_cards()
	ok("профиль читается один раз (окно спрашивает список каждый кадр), а запись идёт и в память, и в файл",
			cached == 2 and ClockworkCards.mine().size() == 1 and on_disk.size() == 1, "в памяти было %d, в файле %d" % [cached, on_disk.size()])
	ClockworkCards.save_mine([])


func _load_ops() -> void:
	var m: ClockworkConsole = ClockworkConsole.new()
	var bad: Array = []
	var most: int = 0
	for words in TAPES:
		var card: Dictionary = ClockworkCards.clean(_card(String(words)))
		m.set_tape("шаг шаг шаг")
		var ops: Array = ClockworkConsole.load_ops(card["tape"])
		most = maxi(most, ops.size())
		var said: String = ""
		for op in ops:
			said += m.net_cmd(player, int(op[0]), int(op[1]))
		if said != "" or Array(m.tape.slice(0, m.tape_len())) != card["tape"]:
			bad.append("«%s» → «%s» %s" % [words, m.tape_text(), said])
	ok("команды окна собирают на пульте ленту карты клетка за клеткой: подряд, блоки, блок в блоке, «если — иначе»",
			bad.is_empty() and most <= 1 + Balance.CLOCKWORK_TAPE + 4, "%s; команд не больше %d" % ["; ".join(bad), most])
	m.free()


func _window() -> void:
	for x in range(_o.x, _o.x + 10):
		World.set_tile(x, _o.y + 1, IDs.T.STONE)
	var m: ClockworkConsole = put_machine("Clockwork", _o, 0) as ClockworkConsole
	stand_at_cell(m.cell)
	await wait(0.2)
	UI.open_clockwork(m)
	var w: ClockworkPanel = UI.clockwork
	var nick: String = String(player.nick)
	ok("в окне есть кнопка «карты»; список закрыт", w.buttons().has("cards") and not w.carding and not w.buttons().has("cards:box"))
	w.press("cards")
	var bs: Dictionary = w.buttons()
	ok("«карты» открывают список: вкладки, «записать ленту», «вставить код», кнопки карты; своих карт пока нет",
			w.carding and bs.has("cards:box") and bs.has("cards:mine") and bs.has("cards:world") and bs.has("cards:save")
			and bs.has("cards:paste") and bs.has("cards:load") and bs.has("cards:share") and bs.has("cards:code")
			and bs.has("cards:del") and not bs.has("card:0") and w.cards_empty_text().contains("Своих карт пока нет"), str(bs.keys()))
	w.press("cards:save")
	ok("пустую ленту на карту не записать: окно говорит почему", ClockworkCards.mine().is_empty() and w.note.contains("Лента пуста"),
			w.note)
	m.set_tape("повтори 3 шаг конец кругом")
	w.press("cards:save")
	var mine: Array = ClockworkCards.mine()
	ok("«записать ленту»: лента пульта — на карте в «Моих картах», карта выбрана, автор — герой", mine.size() == 1
			and ClockworkCards.text(mine[0]) == "повтори 3, шаг, конец, кругом" and mine[0]["by"] == nick and w.card_sel == 0
			and w.buttons().has("card:0") and w.note.contains("записана на карту 1")
			and w.card_info() == "Карта 1 · %s: повтори 3, шаг, конец, кругом" % nick, "%s | %s" % [w.note, w.card_info()])
	w.press("cards:save")
	ok("та же лента второй раз — та же карта", ClockworkCards.mine().size() == 1 and w.card_sel == 0)
	w.press("cards:code")
	var code: String = w.last_code
	ok("«код»: карта одной строкой — в буфер обмена и в строку о карте", code.begins_with(ClockworkCards.PREFIX)
			and w.card_info() == "Код: " + code and w.note.contains("скопирован")
			and ClockworkCards.same(ClockworkCards.decode(code), mine[0]), "%s | %s" % [w.card_info(), w.note])
	m.set_tape("жди")
	w.click((w.buttons()["card:0"] as Rect2).get_center())
	w.click((w.buttons()["cards:load"] as Rect2).get_center())
	ok("«на ленту»: карта встала в пульт вместо его ленты, список закрылся, курсор — за последней клеткой",
			m.tape_text() == "повтори 3, шаг, конец, кругом" and not w.carding and w.caret == 4 and w.note.contains("на ленте"),
			"%s | курсор %d | %s" % [m.tape_text(), w.caret, w.note])
	w.press("cards")
	var other: String = ClockworkCards.encode(ClockworkCards.clean(_card("пока шаг конец")))
	ok("«вставить код»: карта друга — в «Моих картах» под своим номером", w.paste_code("лови: " + other) and ClockworkCards.mine().size() == 2
			and w.card_sel == 1 and w.note.contains("под номером 2") and w.note.contains("пока, шаг, конец"), w.note)
	ok("тот же код ещё раз — карта не двоится; чужой текст — окно говорит почему", w.paste_code(other)
			and ClockworkCards.mine().size() == 2 and not w.paste_code("привет") and w.note.contains("не вставилась"), w.note)
	# «В мир» и «взять себе».
	w.press("card:0")
	w.press("cards:share")
	ok("«в мир»: карта — в картах этого мира, автор — герой", Game.world_cards.size() == 1
			and ClockworkCards.text(Game.world_cards[0]) == "повтори 3, шаг, конец, кругом" and Game.world_cards[0]["by"] == nick
			and w.note.contains("увидят все"), "%s | %s" % [str(Game.world_cards), w.note])
	Game.add_world_card(_card("шаг шаг шаг", "Тим"))
	w.press("cards:world")
	var world_list: Array = w.cards()
	ok("вкладка «этого мира»: карты игроков этого мира; выбор сброшен", w.cards_world and w.card_sel == -1 and world_list.size() == 2
			and world_list[1]["by"] == "Тим" and w.card_info().contains("Нажми на карту"), str(world_list))
	w.press("card:1")
	w.press("cards:share")
	mine = ClockworkCards.mine()
	ok("«взять себе»: чужая карта — в «Моих картах», автор на ней прежний", mine.size() == 3
			and ClockworkCards.text(mine[2]) == "шаг, шаг, шаг" and mine[2]["by"] == "Тим" and w.note.contains("в твоих картах"), w.note)
	w.press("cards:del")
	ok("карту этого мира из окна не стереть", Game.world_cards.size() == 2)
	w.press("cards:mine")
	w.press("card:1")
	w.press("cards:del")
	ok("«стереть»: своей карты больше нет, выбор сброшен", ClockworkCards.mine().size() == 2 and w.card_sel == -1
			and ClockworkCards.text(ClockworkCards.mine()[1]) == "шаг, шаг, шаг", str(ClockworkCards.mine()))
	# Больше двенадцати своих карт не бывает: самая старая уходит.
	for i in ClockworkCards.MINE_MAX + 1:
		m.set_tape(_many(STEP, 1) + _many(TURN, i % 14 + 1))
		w.press("cards:save")
	ok("своих карт не больше %d: самая старая уходит, окно говорит об этом" % ClockworkCards.MINE_MAX,
			ClockworkCards.mine().size() == ClockworkCards.MINE_MAX and w.note.contains("Самая старая"), w.note)
	w.press("cards:save")
	ok("та же лента ещё раз — карта переехала в конец, никто не ушёл, и окно об этом не говорит",
			ClockworkCards.mine().size() == ClockworkCards.MINE_MAX and w.note.contains("записана") and not w.note.contains("Самая старая"), w.note)
	var grid_ok: bool = w.buttons().has("card:%d" % (ClockworkCards.MINE_MAX - 1)) and not w.buttons().has("card:%d" % ClockworkCards.MINE_MAX)
	m.set_tape("повтори 2 шаг")
	w.press("cards:save")
	ok("в списке двенадцать мест; ленту, которую котик не понимает, на карту не записать", grid_ok
			and ClockworkCards.mine().size() == ClockworkCards.MINE_MAX and w.note.contains("не понимает"), w.note)
	var box: Rect2 = w.buttons()["cards:box"]
	w.click(box.position - Vector2(5.0, 5.0))
	ok("тап мимо рамки закрывает список", not w.carding)
	w.press("cards")
	w.press("cards:close")
	ok("крестик списка закрывает его, окно пульта остаётся", not w.carding and w.visible)
	w.press("cards")
	w.press("want")
	ok("«берёт» и «карты» не открыты разом", w.picking and not w.carding)
	w.press("close")


func _layouts() -> void:
	var font: Font = ThemeDB.fallback_font
	var fs: int = int(UI.FONT["small"])
	var bad: Array = []
	for spec in [[ClockworkPanel.MIN_DESK, false, false, "ПК"], [ClockworkPanel.MIN_WIDE, false, true, "лёжа"],
			[ClockworkPanel.MIN_TALL, true, true, "стоя"]]:
		var pr: Rect2 = Rect2(Vector2(10.0, 10.0), spec[0])
		var bs: Dictionary = ClockworkPanel.cards_layout(pr, bool(spec[1]), ClockworkPanel.CARDS_MAX)
		var box: Rect2 = bs["cards:box"]
		if not pr.encloses(box):
			bad.append("%s: рамка за краем окна" % spec[3])
		var names: Array = bs.keys()
		names.erase("cards:box")
		names.erase("cards:grid")
		for i in names.size():
			var a: Rect2 = bs[names[i]]
			if not box.encloses(a):
				bad.append("%s: %s за рамкой" % [spec[3], names[i]])
			if bool(spec[2]) and names[i] != "cards:info" and names[i] != "cards:close" and minf(a.size.x, a.size.y) < 44.0:
				bad.append("%s: %s мельче 44 px" % [spec[3], names[i]])
			for j in range(i + 1, names.size()):
				if a.intersects(bs[names[j]]):
					bad.append("%s: %s лежит на %s" % [spec[3], names[i], names[j]])
		for pair in [["cards:mine", "МОИ"], ["cards:world", "ЭТОГО МИРА"], ["cards:save", "ЗАПИСАТЬ ЛЕНТУ"], ["cards:paste", "ВСТАВИТЬ КОД"],
				["cards:load", "НА ЛЕНТУ"], ["cards:share", "ВЗЯТЬ СЕБЕ"], ["cards:code", "КОД"], ["cards:del", "СТЕРЕТЬ"]]:
			if font.get_string_size(String(pair[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > (bs[pair[0]] as Rect2).size.x - 6.0:
				bad.append("%s: «%s» не входит" % [spec[3], pair[1]])
		if not bs.has("card:%d" % (ClockworkPanel.CARDS_MAX - 1)) or (bs["card:0"] as Rect2).size.x < 80.0:
			bad.append("%s: карте тесно" % spec[3])
		var main: Dictionary = ClockworkPanel.layout(pr, bool(spec[1]), bool(spec[2]))
		if not main.has("cards") or not pr.encloses(main["cards"]):
			bad.append("%s: нет кнопки «карты»" % spec[3])
	ok("список перфокарт: рамка в окне, двенадцать карт и кнопки внутри, не лежат друг на друге, подписи входят, пальцу хватает",
			bad.is_empty(), "; ".join(bad.slice(0, 6)))
	var code_w: float = font.get_string_size("Код: " + ClockworkCards.PREFIX + "W".repeat(22), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var info_w: float = (ClockworkPanel.cards_layout(Rect2(Vector2.ZERO, ClockworkPanel.MIN_TALL), true, 0)["cards:info"] as Rect2).size.x
	ok("код самой длинной карты входит в строку о карте даже стоя", code_w <= info_w, "%.0f из %.0f px" % [code_w, info_w])


func _world() -> void:
	Game.set_world_cards([_card("шаг", "Кира", "Имя от игрока"), {"tape": [ALIEN]}, _card("кругом", "Тим")])
	ok("карты мира: негодная выброшена, названия от игроков не держатся", Game.world_cards.size() == 2
			and Game.world_cards[0]["name"] == "" and Game.world_cards[1]["by"] == "Тим", str(Game.world_cards))
	var saved: Dictionary = Game.save_state()
	Game.set_world_cards([])
	Game.set_world_cards(saved.get("world_cards", []))
	ok("карты мира живут в сохранении мира", (saved.get("world_cards", []) as Array).size() == 2 and Game.world_cards.size() == 2
			and bytes_to_var(var_to_bytes(saved["world_cards"])) == saved["world_cards"])
	for i in ClockworkCards.WORLD_MAX + 3:
		Game.add_world_card({"tape": _many(STEP, i % 15 + 2), "by": "Котик%d" % i})
	ok("карт игроков в мире не больше %d: старые уходят" % ClockworkCards.WORLD_MAX, Game.world_cards.size() == ClockworkCards.WORLD_MAX
			and String(Game.world_cards[ClockworkCards.WORLD_MAX - 1]["by"]) == "Котик%d" % (ClockworkCards.WORLD_MAX + 2))
	Game.set_world_cards([])


func _world_file() -> void:
	var src: String = FileAccess.get_file_as_string("res://worlds/clockwork_yard.json")
	var r: Dictionary = WorldPack.parse(src)
	var cards: Array = (r["pack"] as Dictionary).get("cards", [])
	var names: Array = []
	var fine: bool = bool(r["ok"])
	for c in cards:
		names.append(String(c["name"]))
		fine = fine and c["by"] == "Винтик" and not ClockworkCards.clean(c).is_empty()
	ok("карты хозяина мира в файле «Заводного двора»: четыре, с названиями, автор — Винтик", fine and cards.size() == 4
			and names == ["Часовой", "Лестница", "До стены и назад", "Курьер"], "%s | %s" % [str(names), str(r["errors"])])
	var j: Dictionary = JSON.parse_string(src)
	var said: Array = []
	for pair in [[[{"tape": "шаг"}], "нет названия"], [[{"name": "А", "tape": "шаг лети"}], "«лети»"],
			[[{"name": "А", "tape": "повтори 2 шаг"}], "нет «конец»"], [[{"name": "А"}], "карта — {"],
			[_cards_n(ClockworkCards.PACK_MAX + 1), "карт больше %d" % ClockworkCards.PACK_MAX]]:
		j["cards"] = pair[0]
		var errors: Array = WorldPack.parse(JSON.stringify(j))["errors"]
		if errors.is_empty() or not String(errors[0]).contains(String(pair[1])):
			said.append("%s → %s" % [pair[1], str(errors)])
	ok("кривые карты в файле мира — ошибки словами: без названия, чужое слово, блок без «конец», не карта, слишком много",
			said.is_empty(), "; ".join(said))
	j.erase("cards")
	ok("файл мира без карт — без карт и без ошибок", bool(WorldPack.parse(JSON.stringify(j))["ok"])
			and (WorldPack.parse(JSON.stringify(j))["pack"]["cards"] as Array).is_empty())


func _cards_n(n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append({"name": "Карта %d" % i, "tape": " ".join(PackedStringArray(_words("шаг", i + 1)))})
	return out


func _words(word: String, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(word)
	return out


func _many(c: int, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(c)
	return out
