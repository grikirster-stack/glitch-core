extends ScenarioBase
## Книга товаров (#1371; docs/playtest-farm-factory-2026-12.md, «Что делать дальше», п. 4):
## первая продажа каждого товара прилавка и первая посылка каждому краю — отметка.
##  * книга в состоянии хозяйства: товар → скольким покупателям продан; файл до книги — книга
##    пустая, мусор в файле — мимо;
##  * первая продажа товара — строка хозяину «Новая отметка в книге товаров: Бревно (2 из N)»;
##    самая первая покупка говорит своё, повторная продажа — тишина про книгу;
##  * доска хозяйства: раздел «КНИГА ТОВАРОВ» — строка прилавка (значки всех товаров края: продан,
##    ещё нет, откроется со звездой; «продано N из M»; чего ещё не продано; следующая звезда
##    откроет; продано всё) и строка почты (края: кто получил посылку, кто ждёт первую);
##    ни прилавка, ни почты — раздела нет;
##  * почта: краю посылка улетела впервые — в рассветном письме «Первая посылка: Снег!»;
##  * по сети книга едет за складом в Msg.FARM; короткий или старый пакет — книга пустая;
##  * журнал раскладывает значки рядами под строкой и рисует их.

var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var _goods: Array = []
## Как было до сценария: рыбки в сценариях по умолчанию не идут в кошелёк, и следующему
## сценарию надо оставить так же (daily_task считает рыбки секретика).
var _fish_was: bool = false


func run() -> void:
	_fish_was = Game.fish_in_scenario
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	_goods = Farm.goods(World.biome, Farm.STARS_MAX)
	await wait(0.3)
	_state()
	_bytes()
	_sales()
	_board()
	_mail()
	await _journal()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = _uid
	return m


func _section(title: String) -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) == title:
			return s
	return {}


func _book_row(name: String) -> Dictionary:
	for r in _section("КНИГА ТОВАРОВ").get("rows", []):
		if String(r["name"]) == name:
			return r
	return {}


## Значок книги у вещи или края key в строке row (−1 — значка нет).
func _cell_state(row: Dictionary, key) -> int:
	for e in row.get("strip", []):
		if typeof(e[0]) == typeof(key) and e[0] == key:
			return int(e[1])
	return -1


func _buyer(id: int, n: int, green: bool) -> Dictionary:
	return {"st": Stall.Cs.WAIT, "who": 2, "id": id, "n": n, "price": 1, "left": 60.0 if green else 2.0, "full": 70.0,
			"t": 5.0, "pay": 0, "x": 24.0}


# ------------------------------------------------------------------ СОСТОЯНИЕ

func _state() -> void:
	ok("товаров у края — два десятка с небольшим, все разные, первые — с первой звезды", _goods.size() >= 15
			and _goods.size() <= Farm.BOOK_ROWS and int(_goods[0][3]) == 1, "товаров %d" % _goods.size())
	ok("новое хозяйство — книга пустая", (Farm.fresh()["goods"] as Dictionary).is_empty()
			and (Farm.clean({})["goods"] as Dictionary).is_empty())
	var dirty: Dictionary = Farm.clean({"goods": {999999: 3, IDs.I.COAL: -2, IDs.I.GLASS: 4, "мяу": 1}})["goods"]
	ok("файл: неизвестная вещь и ноль — мимо, число — как было", dirty == {IDs.I.GLASS: 4}, str(dirty))
	ok("мусор вместо книги — книга пустая", (Farm.clean({"goods": "мяу"})["goods"] as Dictionary).is_empty())
	var first: bool = Farm.book_note(_uid, IDs.I.COAL)
	var again: bool = Farm.book_note(_uid, IDs.I.COAL)
	ok("первая продажа товара — отметка, вторая — уже нет; счёт покупателей идёт", first and not again
			and int(Farm.state(_uid)["goods"][IDs.I.COAL]) == 2)
	ok("ничьё хозяйство и неизвестная вещь книгу не ведут", not Farm.book_note(-1, IDs.I.COAL)
			and not Farm.book_note(_uid, 999999))
	var book: Dictionary = Farm.book_of(_uid)
	var coal: Array = []
	for r in book["goods"]:
		if int(r[0]) == IDs.I.COAL:
			coal = r
	var by_star: bool = true
	for i in range(1, (book["goods"] as Array).size()):
		by_star = by_star and int(book["goods"][i - 1][1]) <= int(book["goods"][i][1])
	ok("книга хозяйства: все товары края, по звёздам; уголь продан двоим", (book["goods"] as Array).size() == _goods.size()
			and by_star and coal == [IDs.I.COAL, 1, 2] and (book["mail"] as Array).is_empty()
			and Farm.book_count(book) == [1, _goods.size()], str(coal))
	var kept: Dictionary = Farm.clean(Farm.state(_uid).duplicate(true))
	var old: Dictionary = Farm.state(_uid).duplicate(true)
	old.erase("goods")
	ok("книга переживает сохранение; файл до книги — книга пустая", kept["goods"] == {IDs.I.COAL: 2}
			and (Farm.clean(old)["goods"] as Dictionary).is_empty())
	Farm.state(_uid)["goods"] = {}


# ------------------------------------------------------------------ СЕТЬ

func _bytes() -> void:
	var book: Dictionary = {"goods": [[IDs.I.COAL, 1, 3], [IDs.I.GLASS, 2, 0], [IDs.I.LAMP, 3, 70000]],
			"mail": [Biomes.SNOW, Biomes.BONES]}
	var back: Dictionary = Farm.book_from(Farm.book_bytes(book))
	ok("книга по сети — туда и обратно; большое число — до 65535", back["goods"] == [[IDs.I.COAL, 1, 3], [IDs.I.GLASS, 2, 0],
			[IDs.I.LAMP, 3, 65535]] and back["mail"] == [Biomes.SNOW, Biomes.BONES], str(back))
	var stock: Dictionary = {"rows": [[IDs.I.COAL, 42, 2, Vector2i(5, 6)], [IDs.I.GLASS, 7, 1, Vector2i(8, 9)]], "chests": 3}
	var payload: PackedByteArray = Farm.led_bytes(Farm.led_fresh())
	payload.append_array(Farm.stock_bytes(stock))
	var old: PackedByteArray = payload.duplicate()
	payload.append_array(Farm.book_bytes(book))
	var was: Array = [Game.farm_led, Game.farm_stock, Game.farm_book]
	Game.net_farm(payload)
	var got: Array = [Game.farm_stock["rows"], Game.farm_book]
	Game.net_farm(old)
	var from_old: Dictionary = Game.farm_book
	Game.net_farm(payload.slice(0, payload.size() - 1))
	var broken: Dictionary = Game.farm_book
	Game.farm_led = was[0]
	Game.farm_stock = was[1]
	Game.farm_book = was[2]
	ok("Msg.FARM: книга рыбок, склад, за ним — книга товаров; клиент читает всё", got[0] == stock["rows"]
			and (got[1] as Dictionary)["goods"] == back["goods"] and (got[1] as Dictionary)["mail"] == back["mail"], str(got))
	ok("пакет без книги (старый хост) и битый хвост — книга пустая", from_old == Farm.book_fresh()
			and broken == Farm.book_fresh(), "%s | %s" % [str(from_old), str(broken)])


# ------------------------------------------------------------------ ПРОДАЖИ

func _sales() -> void:
	var stall: Stall = _place("Stall", 4) as Stall
	if stall == null:
		ok("прилавок встал", false)
		return
	stall.set_process(false)
	Farm.state(_uid)["streak"] = 0
	UI.hud.clear_notes()
	stall._sell(_buyer(IDs.I.COAL, 5, true), player, false)
	ok("самая первая покупка говорит своё — про книгу тишина, отметка есть", note_has("Первая покупка")
			and not note_has("книге товаров") and int(Farm.state(_uid)["goods"].get(IDs.I.COAL, 0)) == 1)
	UI.hud.clear_notes()
	stall._sell(_buyer(IDs.I.LOG, 8, true), player, false)
	var want: String = "Новая отметка в книге товаров: %s (2 из %d)." % [DB.item_name(IDs.I.LOG), _goods.size()]
	ok("первая продажа брёвен — строка хозяину: %s" % want, note_has(want), _notes())
	UI.hud.clear_notes()
	stall._sell(_buyer(IDs.I.LOG, 8, false), player, false)
	ok("брёвна второй раз — про книгу тишина, счёт растёт", not note_has("книге товаров")
			and int(Farm.state(_uid)["goods"][IDs.I.LOG]) == 2, _notes())
	UI.hud.clear_notes()
	stall._sell(_buyer(IDs.I.STONE, 8, false), player, false)
	ok("новый товар, но покупатель заждался — обе вести одной строкой", note_has("Покупатель заждался")
			and note_has("Новая отметка в книге товаров: %s (3 из %d)." % [DB.item_name(IDs.I.STONE), _goods.size()]), _notes())


# ------------------------------------------------------------------ ДОСКА

func _board() -> void:
	var stall: Stall = World.machines.get(Vector2i(_bx + 4, _row)) as Stall
	stall.hearts = 0
	var row: Dictionary = _book_row("Прилавок")
	var sold: Dictionary = Farm.state(_uid)["goods"]
	var first_open: int = -1
	var locked: int = -1
	var open_ids: Array = []
	for g in _goods:
		if not sold.has(int(g[0])) and int(g[3]) == 1:
			open_ids.append(int(g[0]))
		if int(g[3]) == 2 and locked < 0:
			locked = int(g[0])
	first_open = int(open_ids[0]) if not open_ids.is_empty() else -1
	ok("доска: раздел «КНИГА ТОВАРОВ», строка прилавка — продано 3 из %d, значки всех товаров края" % _goods.size(),
			not row.is_empty() and String(row["num"]) == "3 из %d" % _goods.size()
			and (row["strip"] as Array).size() == _goods.size() and int(row["mark"]) == FarmBoard.Mark.INFO
			and row["cell"] == stall.cell and FarmBoard.place_title(row) == "Прилавок", str(row))
	ok("значки: уголь и брёвна проданы, %s ещё нет, стекло — со второй звезды" % DB.item_name(first_open),
			_cell_state(row, IDs.I.COAL) == FarmBoard.Book.DONE and _cell_state(row, IDs.I.LOG) == FarmBoard.Book.DONE
			and _cell_state(row, first_open) == FarmBoard.Book.OPEN and _cell_state(row, locked) == FarmBoard.Book.LOCKED,
			str(row["strip"]))
	var listed: String = FarmBoard._book_list(FarmBoard._item_names(open_ids))
	ok("чего ещё не продано — по именам (%s), и что с этим делать; значок строки — первый из них" % listed,
			String(row["text"]) == "ещё не продано: %s — положи в сундук у прилавка, за ними придут" % listed
			and listed.begins_with(DB.item_name(first_open)) and int(row["icon"]) == first_open, String(row["text"]))
	ok("список: два — «А и Б», четыре — все по имени, пять — «А, Б, В и ещё 2»",
			FarmBoard._book_list(PackedStringArray(["А", "Б"])) == "А и Б"
			and FarmBoard._book_list(PackedStringArray(["А", "Б", "В", "Г"])) == "А, Б, В и Г"
			and FarmBoard._book_list(PackedStringArray(["А", "Б", "В", "Г", "Д"])) == "А, Б, В и ещё 2"
			and FarmBoard._book_list(PackedStringArray(["А"])) == "А")
	# Всё, что спрашивают на одной звезде, уже продано: строка говорит, что откроет следующая.
	for g in _goods:
		if int(g[3]) == 1:
			Farm.book_note(_uid, int(g[0]))
	var next: Dictionary = _book_row("Прилавок")
	var names: Array = []
	for g in _goods:
		if int(g[3]) == 2:
			names.append(int(g[0]))
	ok("товары первой звезды проданы — «следующая звезда откроет: %s»" % Farm.names_text(names),
			String(next["text"]) == "всё, что спрашивают сейчас, уже продано; следующая звезда откроет: %s" % Farm.names_text(names)
			and int(next["icon"]) == IDs.I.STALL, String(next["text"]))
	# Пять звёзд — закрытых товаров нет; продано всё — так и сказано.
	stall.hearts = int(Farm.STAR_HEARTS[Farm.STARS_MAX - 1])
	var all_open: bool = true
	for e in _book_row("Прилавок")["strip"]:
		all_open = all_open and int(e[1]) != FarmBoard.Book.LOCKED
	for g in _goods:
		Farm.book_note(_uid, int(g[0]))
	var done: Dictionary = _book_row("Прилавок")
	ok("пять звёзд — закрытых значков нет; продано всё — «продано всё, что спрашивают в этом краю», %d из %d" % [
			_goods.size(), _goods.size()], all_open and String(done["text"]) == "продано всё, что спрашивают в этом краю"
			and String(done["num"]) == "%d из %d" % [_goods.size(), _goods.size()], str(done))
	var marks: Array = []
	for r in _section("КНИГА ТОВАРОВ")["rows"]:
		marks.append(int(r["mark"]))
	ok("книга зовов не даёт: значок её строк — «сведения»", not marks.is_empty() and not marks.has(FarmBoard.Mark.ASK)
			and marks.count(FarmBoard.Mark.INFO) == marks.size(), str(marks))


# ------------------------------------------------------------------ ПОЧТА

func _mail() -> void:
	var pad: MailPad = _place("Mail", 6) as MailPad
	var chest: Chest = _place("Chest", 7) as Chest
	if pad == null or chest == null:
		ok("площадка и сундук встали", false)
		return
	pad.set_process(false)
	var others: Array = []
	for b in Biomes.ORDER:
		if b != World.biome:
			others.append(b)
	var row: Dictionary = _book_row("Почта")
	ok("строка почты: края, кроме своего, — все ждут первую посылку, 0 из %d" % others.size(), not row.is_empty()
			and String(row["num"]) == "0 из %d" % others.size() and (row["strip"] as Array).size() == others.size()
			and _cell_state(row, World.biome) == -1 and String(row["text"]).begins_with("ещё ждут первую посылку: ")
			and int(row["icon"]) == IDs.I.MAIL_PAD and FarmBoard.place_title(row) == "Ракета", str(row))
	# Рассвет: заказ краю, которому посылок ещё не было, улетает — отметка и строка в письме.
	var to: String = String(others[0])
	var st: Dictionary = Mail.state(_uid)
	st["day"] = 5
	st["orders"] = [[to, IDs.I.STONE, 4, 3]]
	chest.receive_item(IDs.I.STONE, 4)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	var res: Dictionary = Mail.dawn(_uid, 6, chest)
	var said: String = Tr.shown(MailPad.dawn_text(res))
	var want: String = "Первая посылка: %s! Новая отметка в книге товаров." % Biomes.name_of(to)
	ok("первая посылка краю — в письме рассвета: %s" % want, (res["new"] as Array) == [to] and said.contains(want), said)
	var after: Dictionary = _book_row("Почта")
	ok("на доске: край получил посылку — значок яркий, 1 из %d, в списке ждущих его нет" % others.size(),
			String(after["num"]) == "1 из %d" % others.size() and _cell_state(after, to) == FarmBoard.Book.DONE
			and not String(after["text"]).contains(Biomes.name_of(to)) and _cell_state(after, others[1]) == FarmBoard.Book.OPEN,
			str(after))
	# Тот же край ещё раз — не первая посылка.
	st["away"] = false
	st["orders"] = [[to, IDs.I.STONE, 4, 3]]
	chest.receive_item(IDs.I.STONE, 4)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	var res2: Dictionary = Mail.dawn(_uid, 7, chest)
	ok("тот же край ещё раз — отметки нет, в письме про книгу тишина", (res2["sent"] as Array).size() == 1
			and (res2["new"] as Array).is_empty() and not Tr.shown(MailPad.dawn_text(res2)).contains("книге товаров"))
	for b in others:
		st["trust"][b] = 1
	var full: Dictionary = _book_row("Почта")
	ok("посылку получил каждый край — так и сказано", String(full["text"]) == "посылку получил каждый край"
			and String(full["num"]) == "%d из %d" % [others.size(), others.size()], str(full))
	remove_machine(chest.cell)


# ------------------------------------------------------------------ ЖУРНАЛ

func _journal() -> void:
	Farm.state(_uid)["goods"] = {IDs.I.COAL: 1, IDs.I.LOG: 3}
	var stall: Stall = World.machines.get(Vector2i(_bx + 4, _row)) as Stall
	stall.hearts = 4
	var journal: JournalPanel = UI.journal
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	journal.refresh_board()
	journal._lay_key = []
	journal._layout()
	var line: Dictionary = {}
	for l in journal._farm_lines:
		if String(l["kind"]) == "row" and (l["row"] as Dictionary).has("strip") and String(l["row"]["name"]) == "Прилавок":
			line = l
	var col_w: float = journal._blk["rows"].size.x if journal._farm_cols == 1 \
			else floorf((journal._blk["rows"].size.x - JournalPanel.COL_GAP) / 2.0)
	var per: int = journal._strip_per_row(col_w)
	var rows_n: int = int(ceil(float(_goods.size()) / float(per)))
	ok("журнал: под строкой прилавка — значки рядами (%d в ряд, рядов %d), высота строки — с ними" % [per, rows_n],
			not line.is_empty() and per >= 10 and float(line["h"]) >= JournalPanel.FARM_ROW + float(rows_n) * JournalPanel.FARM_STRIP_STEP,
			str(line.get("h", -1)))
	# Строка книги на виду — журнал её рисует (прокрутка до неё).
	var index: int = journal._farm_lines.find(line)
	var shown: bool = false
	for s in range(0, journal.farm_max_scroll() + 1):
		journal.farm_scroll = s
		for p in journal.farm_placed():
			if int(p["i"]) == index:
				shown = true
		if shown:
			break
	journal.queue_redraw()
	await wait(0.2)
	ok("строку книги можно долистать — она на виду и нарисована", shown and journal.visible)
	journal.farm_scroll = 0
	journal.show_page(JournalPanel.PAGE_DIARY)   # журнал помнит страницу: следующему сценарию — дневник
	journal.close()


func _cleanup() -> void:
	for dx in [4, 6, 7]:
		remove_machine(Vector2i(_bx + dx, _row))
	Game.farm.clear()
	Game.fish_in_scenario = _fish_was
	ok("ни прилавка, ни почты — раздела книги нет", _section("КНИГА ТОВАРОВ").is_empty())


func _notes() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		parts.append(String(n.get("text", "")))
	return " | ".join(parts)
