extends ScenarioBase
## Доска хозяйства (docs/workers.md § 8, этап 5): страница журнала «Хозяйство» — все потоки
## хозяйства на одном экране.
##  * вкладки в шапке: «Дневник», «Находки», «Хозяйство»;
##  * пустая доска — с чего начать: пять разделов-подсказок;
##  * строки: работник (ждёт сундук — «?», нечего нести — ждёт своего часа, спит, ждёт рыбку —
##    «?»), свободное место, копилка (мало — «?», хватит на N смен), прилавок (покупатель
##    ждёт — «?», прогноз), почта (ракета, ящик, заказы), вода у удочки, червь;
##  * доля простоя работника за смену (#1285): «за смену 7 · без дела 40 %», по сети — байтом;
##  * склад (#1292): что лежит во всех своих сундуках — больше выше, не больше восьми строк;
##    чужой, ничей и лагерный сундук — мимо; строка ведёт к сундуку, где вещи больше всего;
##    склад едет по сети вслед за книгой рыбок;
##  * итог: звёзды, книга рыбок, заторы по именам; счёт заторов — в шапке;
##  * книга рыбок: зарплата, продажа, почта и рыбалка — каждая в свою графу; новая смена —
##    «сегодня» становится «вчера»; запись в файл и по сети;
##  * чужие и ничьи постройки на доске не видны;
##  * у клиента постройка вдали от героя (вне зоны интереса) — бледная строка и пояснение в
##    итоге: её состояние — каким оно было, когда герой был рядом (аудит декабря 2026, § 16);
##  * открытая доска обновляется сама; закрытый журнал тоже следит за хозяйством — на кнопке
##    журнала (телефон) значок с числом заторов;
##  * четыре экрана: вкладки, итог и строки — в окне и врозь, строки долистываются.

const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]

var journal: JournalPanel = null
var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	journal = UI.journal
	await wait(0.3)
	await _tabs_and_empty()
	await _workers()
	_buildings()
	_ledger()
	_stock()
	_strangers()
	_far()
	await _live()
	await _screens()
	journal.show_page(JournalPanel.PAGE_DIARY)   # журнал помнит страницу: следующему сценарию — дневник
	key_event(KEY_J)
	await wait(0.3)
	ok("J закрыл журнал", not journal.visible)
	_cleanup()
	finish()


func _place(kind: String, dx: int, own: bool = true) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and own and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _board() -> Dictionary:
	journal.refresh_board()
	return journal.board


## Раздел доски по заголовку ({} — нет).
func _section(title: String) -> Dictionary:
	for s in _board()["sections"]:
		if String(s["title"]) == title:
			return s
	return {}


## Строка раздела, чьё имя начинается с prefix ({} — нет).
func _line(title: String, prefix: String) -> Dictionary:
	for r in _section(title).get("rows", []):
		if String(r["name"]).begins_with(prefix):
			return r
	return {}


func _summary_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for s in _board()["summary"]:
		parts.append(String(s[0]))
	return "\n".join(parts)


# ------------------------------------------------------------------ ВКЛАДКИ И ПУСТАЯ ДОСКА

func _tabs_and_empty() -> void:
	key_event(KEY_J)
	await wait(0.4)
	ok("журнал открыт на дневнике", journal.visible and journal.page == JournalPanel.PAGE_DIARY)
	journal._click(journal.tab_rect(JournalPanel.PAGE_FARM).get_center())
	ok("вкладка «Хозяйство» открывает доску", journal.page == JournalPanel.PAGE_FARM)
	journal._click(journal.tab_rect(JournalPanel.PAGE_FINDS).get_center())
	var finds: bool = journal.page == JournalPanel.PAGE_FINDS
	journal._click(journal.tab_rect(JournalPanel.PAGE_DIARY).get_center())
	ok("вкладки «Находки» и «Дневник» переключают страницы", finds and journal.page == JournalPanel.PAGE_DIARY)
	journal.show_page(JournalPanel.PAGE_FARM)
	var b: Dictionary = _board()
	var hints: int = 0
	for s in b["sections"]:
		if (s["rows"] as Array).size() == 1 and bool(s["rows"][0]["hint"]):
			hints += 1
	ok("хозяйства нет — доска говорит, с чего начать: пять разделов-подсказок", bool(b["empty"]) and hints == 5
			and int(b["asks"]) == 0 and String(b["summary"][0][0]) == FarmBoard.HINT_START
			and journal.header_stats() == "", "разделов %d" % (b["sections"] as Array).size())


# ------------------------------------------------------------------ РАБОТНИКИ И КОПИЛКА

func _workers() -> void:
	var basket: WorkBasket = _place("Basket", 2) as WorkBasket
	_place("Basket", 12)
	basket.hire(player, 0)
	await wait(2.4)
	var who: String = basket.worker_name()
	var r: Dictionary = _line("РАБОТНИКИ", who)
	ok("работник без сундука — «?» и что сделать", not r.is_empty() and int(r["mark"]) == FarmBoard.Mark.ASK
			and String(r["name"]) == "%s · корзина" % who and String(r["text"]).contains("сундук"), str(r))
	# Работник у хозяина уже есть: свободному месту нужен не новый ниндзя, а дело —
	# работники сами ходят туда, где оно есть. Чего месту не хватает — сказано сразу.
	var free: Dictionary = _line("РАБОТНИКИ", "Корзина")
	ok("свободное место — без «?»: свободно, и чего ему не хватает", not free.is_empty()
			and int(free["mark"]) == FarmBoard.Mark.IDLE and String(free["text"]).begins_with("свободно")
			and String(free["text"]).contains("сундук") and not String(free["text"]).contains("ниндзя")
			and String(_section("РАБОТНИКИ")["note"]) == "1 из %d" % Balance.WORKERS_PER_HERO, str(free))
	ok("счёт заторов — в шапке, имя — в итоге", int(_board()["asks"]) >= 1 and journal.header_stats().begins_with("нужна лапа:")
			and _summary_text().contains("? %s · корзина" % who), journal.header_stats())
	# Работнику нечем платить: копилки нет.
	var no_pail: Dictionary = _line("КОПИЛКИ", "Копилки нет")
	ok("работник есть, копилки нет — «?»: нечем платить", not no_pail.is_empty() and int(no_pail["mark"]) == FarmBoard.Mark.ASK)
	var pail: FishPail = _place("Pail", 3) as FishPail
	var low: Dictionary = _line("КОПИЛКИ", "Копилка")
	ok("пустая копилка при работнике — «?»: на смену мало", int(low["mark"]) == FarmBoard.Mark.ASK
			and String(low["text"]).contains("на смену мало"), str(low))
	pail.put(6)
	var full: Dictionary = _line("КОПИЛКИ", "Копилка")
	ok("рыбки в копилке — на сколько смен хватит", int(full["mark"]) == FarmBoard.Mark.OK
			and String(full["text"]) == "6 рыбок, на 6 смен" and String(full["num"]) == "6 из %d" % Balance.PAIL_CAP
			and _summary_text().contains("В копилках 6 рыбок — работникам на 6 смен"), str(full))
	# Сундук рядом, плодов нет: ждёт своего часа — это не затор.
	_place("Chest", 1)
	await wait(2.4)
	var idle: Dictionary = _line("РАБОТНИКИ", who)
	ok("сундук есть, нести нечего — ждёт своего часа, без «?»", int(idle["mark"]) == FarmBoard.Mark.IDLE, str(idle))
	# Ночь и смена без рыбки.
	basket.set_process(false)
	basket.state = Workplace.St.SLEEP
	ok("ночью работник спит", int(_line("РАБОТНИКИ", who)["mark"]) == FarmBoard.Mark.SLEEP
			and String(_line("РАБОТНИКИ", who)["text"]) == "спит до рассвета")
	basket.state = Workplace.St.REST
	basket.why = Workplace.Why.NO_PAY
	# Рыбка в копилке есть: утром работник заглядывает в неё не сразу, но возьмёт сам — не затор.
	var soon: Dictionary = _line("РАБОТНИКИ", who)
	ok("ждёт рыбку, а она в копилке есть — возьмёт сам: зелёный огонёк, без «?»", int(soon["mark"]) == FarmBoard.Mark.OK
			and String(soon["text"]) == "берёт рыбку за смену", str(soon))
	var fish0: int = pail.fish
	pail.fish = 0
	ok("без рыбки за смену — «?»: наполни копилку", int(_line("РАБОТНИКИ", who)["mark"]) == FarmBoard.Mark.ASK
			and String(_line("РАБОТНИКИ", who)["text"]).contains("копилку"))
	pail.fish = fish0
	basket.state = Workplace.St.WORK
	basket.why = Workplace.Why.NONE
	basket.moved = 7
	var work: Dictionary = _line("РАБОТНИКИ", who)
	ok("работает — зелёный огонёк и счёт за смену", int(work["mark"]) == FarmBoard.Mark.OK and String(work["text"]) == "работает"
			and String(work["num"]) == "за смену 7", str(work))
	await _idle_share(basket, who)


## Доля простоя за смену (ADR-007, этап 0, #1285): место считает, сколько смены работник стоял
## без дела; на доске — в числе строки, клиенту — байтом записи сети.
func _idle_share(basket: WorkBasket, who: String) -> void:
	ok("первые секунды смены доли простоя нет — мало данных", basket.idle_share() == -1
			and basket._awake_s < Workplace.IDLE_SHARE_MIN, "%.1f с" % basket._awake_s)
	ok("без сундука и без плодов работник стоял без дела — счёт шёл", basket._shift_day == Game.day_number
			and basket._awake_s > 3.0 and basket._idle_s > 0.5 * basket._awake_s and basket._idle_s <= basket._awake_s,
			"%.1f с, из них без дела %.1f" % [basket._awake_s, basket._idle_s])
	# Ходка — дело: пока работник несёт, простой не растёт.
	var idle0: float = basket._idle_s
	basket._note_shift(0.5)
	ok("работает — простой не растёт, смена идёт", is_equal_approx(basket._idle_s, idle0), "%.2f → %.2f" % [idle0, basket._idle_s])
	basket._awake_s = 50.0
	basket._idle_s = 20.0
	var share: Dictionary = _line("РАБОТНИКИ", who)
	ok("доля простоя — в числе строки, рядом со счётом смены", basket.idle_share() == 40
			and String(share["num"]) == "за смену 7 · без дела 40 %", str(share))
	var twin: WorkBasket = MachineBase.create("Basket") as WorkBasket
	var used: int = twin.apply_net_state(basket.net_state())
	ok("доля простоя доходит до клиента записью сети", used == basket.net_state().size() and twin._idle_net == 40
			and twin.moved == 7, "прочитано %d из %d, доля %d" % [used, basket.net_state().size(), twin._idle_net])
	basket._awake_s = 5.0
	var none: PackedByteArray = basket.net_state()
	twin.apply_net_state(none)
	ok("доли нет — клиенту так и приходит", twin._idle_net == -1 and int(none[none.size() - 1]) == Workplace.NET_IDLE_NONE)
	twin.free()
	# Новая смена — счёт заново.
	basket._awake_s = 50.0
	basket._shift_day = Game.day_number - 1
	ok("счёт вчерашней смены — не доля сегодняшней", basket.idle_share() == -1)
	basket._note_shift(1.0)
	ok("новая смена — счёт заново", basket._shift_day == Game.day_number and is_equal_approx(basket._awake_s, 1.0)
			and is_equal_approx(basket._idle_s, 0.0), "%.1f с, из них без дела %.1f" % [basket._awake_s, basket._idle_s])
	# Сторож работает ночью, продавец ждёт покупателей по должности: доли у них нет.
	var guard: WorkGuard = MachineBase.create("Guard") as WorkGuard
	var seller: WorkSeller = WorkSeller.new()
	for m in [guard, seller]:
		m.worker = 1
		m._note_shift(60.0)
		m._shift_day = Game.day_number
		m._awake_s = 60.0
		m._idle_s = 60.0
	ok("у сторожа и продавца доли простоя нет", guard.idle_share() == -1 and seller.idle_share() == -1
			and FarmBoard.work_num(guard) == guard.count_text())
	guard.free()
	seller.free()
	basket._awake_s = 0.0
	basket._idle_s = 0.0
	await wait(0.1)



# ------------------------------------------------------------------ СКЛАД

## Склад (#1292, ADR-007, этап 4): что лежит во всех своих сундуках. Сундуки — в стороне от
## коридора базы, в воздухе: там им никто не мешает.
func _stock() -> void:
	var o: Vector2i = Vector2i(_bx + 30, _row - 8)
	clear_box(o - Vector2i(1, 1), 14, 3)
	var a: Chest = put_machine("Chest", o, 0) as Chest
	var b: Chest = put_machine("Chest", o + Vector2i(2, 0), 0) as Chest
	var foreign: Chest = put_machine("Chest", o + Vector2i(4, 0), 0) as Chest
	var nobody: Chest = put_machine("Chest", o + Vector2i(6, 0), 0) as Chest
	if a == null or b == null or foreign == null or nobody == null:
		ok("сундуки склада встали", false)
		return
	a.owner_uid = _uid
	b.owner_uid = _uid
	foreign.owner_uid = _uid + 77
	a.receive_item(IDs.I.COAL, 30)
	a.receive_item(IDs.I.GLASS, 2)
	b.receive_item(IDs.I.COAL, 12)
	b.receive_item(IDs.I.GLASS, 5)
	foreign.receive_item(IDs.I.COAL, 99)
	nobody.receive_item(IDs.I.IRON_INGOT, 50)
	var st: Dictionary = Farm.stock_of(_uid)
	var rows: Array = st["rows"]
	ok("склад: свои два сундука — уголь 42 в двух, стекло 7 в двух; больше — выше; чужой и ничей — мимо",
			int(st["chests"]) >= 2 and rows.size() >= 2 and rows[0] == [IDs.I.COAL, 42, 2, a.cell]
			and rows[1] == [IDs.I.GLASS, 7, 2, b.cell] and not _stock_has(rows, IDs.I.IRON_INGOT), str(st))
	var sec: Dictionary = _section("СКЛАД")
	var coal: Dictionary = _line("СКЛАД", "Уголь")
	ok("на доске раздел «СКЛАД»: строка «Уголь — в 2 сундуках», 42, дорога — к сундуку, где угля больше",
			not sec.is_empty() and String(coal.get("num", "")) == "42" and String(coal.get("text", "")) == "в 2 сундуках"
			and coal.get("cell") == a.cell and FarmBoard.place_title(coal) == "Сундук" and int(coal["mark"]) == FarmBoard.Mark.INFO,
			str(coal))
	var glass: Dictionary = _line("СКЛАД", "Стекло")
	ok("стекло ведёт к сундуку, где его пять", glass.get("cell") == b.cell and String(glass.get("num", "")) == "7", str(glass))
	# По сети склад едет вслед за книгой рыбок.
	var bytes: PackedByteArray = Farm.led_bytes(Farm.led_fresh())
	bytes.append_array(Farm.stock_bytes(st))
	var back: Dictionary = Farm.stock_from(bytes, Farm.led_size())
	ok("склад по сети — туда и обратно, книга рыбок перед ним читается как раньше", back["rows"] == st["rows"]
			and int(back["chests"]) == int(st["chests"]) and Farm.led_from(bytes)["now"] == Farm.led_fresh()["now"], str(back))
	ok("битый хвост — пустой склад", (Farm.stock_from(bytes.slice(0, bytes.size() - 1), Farm.led_size())["rows"] as Array).is_empty())
	# Больше восьми вещей — восемь самых больших.
	for id in [IDs.I.APPLE, IDs.I.CHERRY, IDs.I.FLOWER, IDs.I.LOG, IDs.I.STONE, IDs.I.SAND, IDs.I.COPPER_INGOT, IDs.I.LAMP]:
		b.receive_item(id, 3)
	var many: Dictionary = Farm.stock_of(_uid)
	ok("вещей десять — на складе восемь строк, самые большие", (many["rows"] as Array).size() == Farm.STOCK_ROWS
			and many["rows"][0][0] == IDs.I.COAL and many["rows"][1][0] == IDs.I.GLASS, str(many["rows"]))
	for c in [a.cell, b.cell, foreign.cell, nobody.cell]:
		remove_machine(c)
	ok("сундуков нет — раздела нет", _section("СКЛАД").is_empty())


func _stock_has(rows: Array, id: int) -> bool:
	for r in rows:
		if int(r[0]) == id:
			return true
	return false

# ------------------------------------------------------------------ ПРИЛАВОК, ПОЧТА, РЫБА, ЧЕРВЬ

func _buildings() -> void:
	ok("прилавка и почты нет — разделы подсказывают, как их завести", bool(_section("ПРИЛАВОК")["rows"][0]["hint"])
			and bool(_section("ПОЧТА")["rows"][0]["hint"]) and _section("РЫБА").is_empty() and _section("ЧЕРВИ").is_empty())
	var stall: Stall = _place("Stall", 6) as Stall
	stall.set_process(false)
	stall.hearts = 13
	stall.streak = 4
	stall.why = Stall.Why.OPEN
	stall.came = 2
	stall.plan_size = 4
	stall.has_chest = true
	stall.forecast = [IDs.I.APPLE, IDs.I.COAL]
	stall.queue = [{"st": Stall.Cs.WAIT, "who": 0, "id": IDs.I.COAL, "n": 5, "price": 1, "left": 40.0, "full": 70.0,
			"t": 5.0, "pay": 0, "x": 24.0}]
	var buyers: Dictionary = _line("ПРИЛАВОК", "Покупатели")
	ok("покупатель ждёт товар, которого в сундуке нет, — «?»: кто и что просит, сколько пришло",
			int(buyers["mark"]) == FarmBoard.Mark.ASK
			and String(buyers["text"]) == "%s просит: Уголь × 5" % Farm.customer_name(0) and String(buyers["num"]) == "2 из 4",
			str(buyers))
	# Заказ лежит в сундуке рядом (Stall._refresh): покупатель возьмёт сам — лапа хозяина не нужна.
	stall.queue[0]["goods"] = true
	var served: Dictionary = _line("ПРИЛАВОК", "Покупатели")
	ok("заказ лежит в сундуке — покупатель берёт сам: зелёный огонёк, без «?»", int(served["mark"]) == FarmBoard.Mark.OK
			and String(served["text"]) == "%s просит: Уголь × 5 — берёт из сундука" % Farm.customer_name(0), str(served))
	stall.queue[0]["goods"] = false
	ok("прогноз на завтра и серия — на доске", String(_line("ПРИЛАВОК", "Завтра спросят")["text"]) == "Яблоко и Уголь"
			and String(_section("ПРИЛАВОК")["note"]) == "серия 4, рыбок ×1,5", str(_section("ПРИЛАВОК")))
	var b: Dictionary = _board()
	ok("звёзды хозяйства — в итоге", int(b["stars"]) == 3 and String(b["summary"][0][1]) == "stars"
			and String(b["summary"][0][0]) == "ещё 11 сердечек", str(b["summary"][0]))
	stall.queue = []
	stall.why = Stall.Why.NIGHT
	ok("ночью прилавок спит", int(_line("ПРИЛАВОК", "Покупатели")["mark"]) == FarmBoard.Mark.SLEEP)
	stall.why = Stall.Why.OPEN
	stall.has_chest = false
	ok("прилавок без сундука — «?»", int(_line("ПРИЛАВОК", "Покупатели")["mark"]) == FarmBoard.Mark.ASK
			and String(_line("ПРИЛАВОК", "Покупатели")["text"]).contains("сундук"))
	stall.has_chest = true
	ok("прилавок открыт, никто не ждёт — огонёк", int(_line("ПРИЛАВОК", "Покупатели")["mark"]) == FarmBoard.Mark.OK)

	var pad: MailPad = _place("Mail", 8) as MailPad
	pad.set_process(false)
	pad.why = MailPad.Why.NO_CHEST
	pad.orders = [[Biomes.SNOW, IDs.I.LOG, 30, 4, MailPad.OF_READY], [Biomes.HELL, IDs.I.LAMP, 7, 5, MailPad.OF_UP],
			[Biomes.CITY, IDs.I.APPLE, 20, 3, MailPad.OF_DOWN]]
	ok("площадка без сундука — «?»", int(_line("ПОЧТА", "Ракета")["mark"]) == FarmBoard.Mark.ASK)
	pad.why = MailPad.Why.READY
	var rocket: Dictionary = _line("ПОЧТА", "Ракета")
	ok("ракета ждёт рассвета: сколько заказов готово", int(rocket["mark"]) == FarmBoard.Mark.OK
			and String(rocket["text"]).contains("1 из 3"), str(rocket))
	var ready: Dictionary = _line("ПОЧТА", String(Mail.TO[Biomes.SNOW]))
	var todo: Dictionary = _line("ПОЧТА", String(Mail.TO[Biomes.HELL]))
	var cheap: Dictionary = _line("ПОЧТА", String(Mail.TO[Biomes.CITY]))
	ok("заказы: готовый — огонёк, остальные ждут товара; цена и её ход — справа", int(ready["mark"]) == FarmBoard.Mark.OK
			and String(ready["text"]) == "Бревно × 30 — уже в сундуке" and String(ready["num"]) == "4 рыбки"
			and int(todo["mark"]) == FarmBoard.Mark.IDLE and String(todo["text"]).ends_with("положи в сундук")
			and String(todo["num"]) == "5 рыбок ▲" and String(cheap["num"]) == "3 рыбки ▼", "%s | %s" % [str(ready), str(todo)])
	# Товар есть в сундуках хозяйства, но далеко от площадки: доска зовёт донести, без «?».
	pad.orders[1][4] = MailPad.OF_UP | MailPad.OF_STOCK
	var stocked: Dictionary = _line("ПОЧТА", String(Mail.TO[Biomes.HELL]))
	ok("товар заказа лежит в хозяйстве далеко от ракеты — «донеси к ракете», значок прежний",
			String(stocked["text"]) == "Фонарь × 7 — есть в сундуках хозяйства: донеси к ракете"
			and int(stocked["mark"]) == FarmBoard.Mark.IDLE and String(stocked["num"]) == "5 рыбок ▲", str(stocked))
	pad.orders[1][4] = MailPad.OF_UP
	pad.away = true
	ok("ракета в пути — огонёк", int(_line("ПОЧТА", "Ракета")["mark"]) == FarmBoard.Mark.OK
			and String(_line("ПОЧТА", "Ракета")["text"]).begins_with("в пути"))
	pad.till = 4
	var till: Dictionary = _line("ПОЧТА", "Почтовый ящик")
	ok("рыбки в почтовом ящике — «?»: забери", not till.is_empty() and int(till["mark"]) == FarmBoard.Mark.ASK
			and String(till["text"]).begins_with("4 рыбки"), str(till))
	pad.till = 0
	pad.away = false

	var rod: WorkRod = _place("Rod", 10) as WorkRod
	rod.set_process(false)
	rod.water = Vector2i(-1, 1)
	rod.fish_n = 14
	rod.fish_cap = 20
	var water: Dictionary = _line("РЫБА", "Вода у удочки")
	ok("вода у удочки: запас рыбы", int(water["mark"]) == FarmBoard.Mark.OK and String(water["text"]) == "рыбы 14 из 20", str(water))
	ok("свободная удочка — рыбачь своими лапами или найми", String(_line("РАБОТНИКИ", "Удочка")["text"]).contains("рыбачь своими лапами"))
	rod.fish_n = 1
	ok("рыбы меньше двух — «?»: не клюёт", int(_line("РЫБА", "Вода у удочки")["mark"]) == FarmBoard.Mark.ASK
			and String(_line("РЫБА", "Вода у удочки")["text"]).contains("не клюёт"))
	rod.fish_cap = 0
	ok("мелкая вода — «?»: рыбе негде жить", String(_line("РЫБА", "Вода у удочки")["text"]).contains("мелко"))
	rod.water = Vector2i.ZERO
	ok("удочка без воды — «?»", String(_line("РЫБА", "Вода у удочки")["text"]).contains("нет воды"))
	rod.water = Vector2i(-1, 1)
	rod.fish_n = 14
	rod.fish_cap = 20
	rod.fed = true
	ok("подкормленная рыба — так и сказано", String(_line("РЫБА", "Вода у удочки")["text"]).contains("подкормлена"))
	rod.fed = false

	var burrow: WormBurrow = _place("WormBurrow", 14) as WormBurrow
	burrow.set_process(false)
	ok("пустая своя нора — без «?»", int(_line("ЧЕРВИ", "Нора")["mark"]) == FarmBoard.Mark.IDLE)
	burrow.has_worm = true
	burrow.name_i = 2
	burrow.trips = 14
	burrow.state = WormBurrow.St.SLEEP
	var worm: Dictionary = _line("ЧЕРВИ", burrow.worm_name())
	ok("голодный червь — «?»: положи лакомство; рейсы — справа", int(worm["mark"]) == FarmBoard.Mark.ASK
			and String(worm["text"]).contains("лакомство") and String(worm["num"]) == "рейсов 14", str(worm))
	burrow.state = WormBurrow.St.AWAY
	ok("червь в рейсе — огонёк", int(_line("ЧЕРВИ", burrow.worm_name())["mark"]) == FarmBoard.Mark.OK)
	ok("заторов нет — так и сказано: в шапке и в итоге", int(_board()["asks"]) == 0 and journal.header_stats() == "заторов нет"
			and _summary_text().contains("Заторов нет"), _summary_text())


# ------------------------------------------------------------------ КНИГА РЫБОК

func _ledger() -> void:
	var day: int = Game.day_number
	Farm.state(_uid)["led"] = Farm.led_fresh()
	var basket: WorkBasket = World.machines.get(Vector2i(_bx + 2, _row)) as WorkBasket
	var pail: FishPail = World.machines.get(Vector2i(_bx + 3, _row)) as FishPail
	var stall: Stall = World.machines.get(Vector2i(_bx + 6, _row)) as Stall
	var rod: WorkRod = World.machines.get(Vector2i(_bx + 10, _row)) as WorkRod
	ok("новая книга: рыбок не пришло", FarmBoard.led_line(Farm.ledger_of(player), "now") == "рыбок не пришло")
	# Зарплата: работник берёт рыбку из копилки.
	var fish0: int = pail.fish
	basket.paid_day = -1
	basket._try_pay()
	var led: Dictionary = Farm.ledger_of(player)
	ok("зарплата работника — в графу «ушло»", pail.fish == fish0 - Balance.WORKER_PAY
			and int(led["now"][Farm.LED_PAY]) == Balance.WORKER_PAY and Farm.led_income(led, "now") == 0, str(led))
	# Продажа у прилавка.
	var buyer: Dictionary = {"st": Stall.Cs.WAIT, "who": 1, "id": IDs.I.COAL, "n": 5, "price": 2, "left": 60.0, "full": 70.0,
			"t": 5.0, "pay": 0, "x": 24.0}
	Farm.state(_uid)["streak"] = 0
	Farm.state(_uid)["half"] = 0
	stall._sell(buyer, player, false)
	ok("продажа у прилавка — в графу прилавка", int(Farm.ledger_of(player)["now"][Farm.LED_STALL]) == int(buyer["pay"])
			and int(buyer["pay"]) == 2, str(Farm.ledger_of(player)))
	# Чужой прилавок: герой отдал товар из лап — рыбки ему, в книгу хозяина прилавка не идут.
	var other: Dictionary = buyer.duplicate()
	other["who"] = 2
	stall.owner_uid = _uid + 500
	stall._sell(other, player, true)
	var theirs: int = int(Farm.ledger(_uid + 500, day)["now"][Farm.LED_STALL])
	stall.owner_uid = _uid
	Game.farm.erase(_uid + 500)
	ok("рыбки товарищу за товар из лап в книгу хозяина прилавка не идут", theirs == 0 and int(other["pay"]) > 0
			and int(Farm.ledger_of(player)["now"][Farm.LED_STALL]) == int(buyer["pay"]), "чужая книга: %d" % theirs)
	# Улов работника-рыбака.
	rod._carry = 1
	rod._finish_trip()
	ok("улов рыбака — в графу рыбалки", int(Farm.ledger_of(player)["now"][Farm.LED_FISH]) == 1)
	# Ракета вернулась с рыбками.
	var mail: Dictionary = Mail.state(_uid)
	mail["day"] = day - 1
	mail["away"] = true
	mail["due"] = 5
	mail["from"] = []
	Mail.dawn(_uid, day, null)
	led = Farm.ledger_of(player)
	var stall_pay: int = int(led["now"][Farm.LED_STALL])
	ok("рыбки, что привезла ракета, — в графу почты", int(led["now"][Farm.LED_MAIL]) == 5
			and Farm.led_income(led, "now") == stall_pay + 6, str(led))
	ok("строка книги: сколько пришло, откуда и сколько ушло",
			FarmBoard.led_line(led, "now") == "+%s: прилавок %d, почта 5, рыбалка 1 · зарплата −%d" % [
			FishPail.fishes(stall_pay + 6), stall_pay, Balance.WORKER_PAY], FarmBoard.led_line(led, "now"))
	ok("книга — в итоге доски", _summary_text().contains("Эта смена: +") and _summary_text().contains("Прошлая смена: рыбок не пришло"),
			_summary_text())
	# Запись в файл и по сети.
	var saved: Dictionary = Farm.clean(Farm.state(_uid).duplicate(true))
	ok("книга переживает сохранение", saved["led"] == led, str(saved["led"]))
	ok("мусор вместо книги в файле — пустая книга", Farm.clean({"led": "мяу"})["led"] == Farm.led_fresh()
			and int(Farm.clean({"led": {"day": 3, "now": [99999, -5]}})["led"]["now"][0]) == 9999
			and int(Farm.clean({"led": {"day": 3, "now": [99999, -5]}})["led"]["now"][1]) == 0)
	ok("книга по сети: те же числа", Farm.led_from(Farm.led_bytes(led)) == led and Farm.led_bytes(led).size() == 2 + Farm.LED_KEYS.size() * 4,
			str(Farm.led_from(Farm.led_bytes(led))))
	ok("обрывок пакета — пустая книга", Farm.led_from(PackedByteArray([1, 2, 3])) == Farm.led_fresh())
	# Новая смена: «сегодня» становится «вчера»; через пропуск — пусто.
	var now: Array = (led["now"] as Array).duplicate()
	Game.day_number = day + 1
	var next: Dictionary = Farm.ledger_of(player)
	ok("новая смена: сегодняшнее стало вчерашним, сегодня — с нуля", next["was"] == now and next["now"] == Farm.led_fresh()["now"]
			and int(next["day"]) == day + 1, str(next))
	Game.day_number = day + 3
	ok("после пропуска смен «вчера» пусто", Farm.ledger_of(player)["was"] == Farm.led_fresh()["was"])
	Game.day_number = day
	# Ничьё и чужое в книгу героя не пишут.
	var before: Dictionary = Farm.ledger_of(player).duplicate(true)
	Farm.note(-1, "stall", 5)
	Farm.note(_uid, "мяу", 5)
	Farm.note(_uid, "stall", 0)
	ok("ничья постройка, неизвестная графа и ноль книгу не меняют", Farm.ledger_of(player) == before)
	# У кого хозяйства нет, тому доска его не заводит.
	var ghost_uid: int = _uid + 4242
	var had: bool = Game.farm.has(ghost_uid)
	var keep_uid = player.get("net_uid")
	player.set("net_uid", ghost_uid)
	var empty_led: Dictionary = Farm.ledger_of(player)
	player.set("net_uid", keep_uid)
	ok("книга того, у кого хозяйства нет, — пустая, и состояние ему не заводится", not had and not Game.farm.has(ghost_uid)
			and empty_led == Farm.led_fresh())


# ------------------------------------------------------------------ ЧУЖОЕ

func _strangers() -> void:
	var rows0: int = (_section("РАБОТНИКИ")["rows"] as Array).size()
	var pails0: int = (_section("КОПИЛКИ")["rows"] as Array).size()
	var alien: WorkBasket = _place("Basket", 16, false) as WorkBasket
	alien.set_process(false)
	alien.owner_uid = _uid + 777
	alien.worker = 3
	alien.state = Workplace.St.REST
	var stray: FishPail = _place("Pail", 17, false) as FishPail
	ok("чужая корзина с работником и ничья копилка на доске не видны", (_section("РАБОТНИКИ")["rows"] as Array).size() == rows0
			and (_section("КОПИЛКИ")["rows"] as Array).size() == pails0 and stray.owner_uid < 0 and int(_board()["asks"]) == 0)


# ------------------------------------------------------------------ ВДАЛИ ОТ ГЕРОЯ КЛИЕНТА

## Копилка героя в 70 клетках: у клиента такой постройки нет в зоне интереса (±Net.AOI_HALF),
## её состояние — с прошлого раза. Ближняя копилка (3 клетки) свежая. В своей игре и у хоста
## бледных строк нет.
func _far() -> void:
	var far_c: Vector2i = Vector2i(_bx + 70, _row)
	var was: int = World.get_tile_v(far_c)
	var far: FishPail = put_machine("Pail", far_c, 0) as FishPail
	far.stamp(player)
	far.fish = 9
	var host: Dictionary = FarmBoard.build(player)
	var host_far: int = int(host["far"])
	var client: Dictionary = FarmBoard.build(player)
	FarmBoard.mark_far(client, player, true)
	var near_row: Dictionary = {}
	var far_row: Dictionary = {}
	for s in client["sections"]:
		for r in s["rows"]:
			if r["cell"] == far_c:
				far_row = r
			elif r["cell"] == Vector2i(_bx + 3, _row):
				near_row = r
	var note: bool = false
	for line in client["summary"]:
		note = note or String(line[0]) == FarmBoard.NOTE_FAR
	ok("в своей игре и у хоста строки доски свежие", host_far == 0 and not bool(_board().get("far", 1)), "вдали %d" % host_far)
	ok("у клиента копилка за 70 клеток — бледная строка, ближняя (3 клетки) — свежая, в итоге пояснение",
			bool(far_row.get("far", false)) and not near_row.is_empty() and not bool(near_row.get("far", true))
			and int(client["far"]) == 1 and note, "%s / %s, вдали %d" % [str(far_row.get("far")), str(near_row.get("far")),
			int(client["far"])])
	var edge: Vector2i = World.world_to_cell(player.global_position) + Vector2i(int(Net.AOI_HALF.x / float(World.TILE)) - 3, 0)
	ok("у края зоны интереса — ещё свежая, за краем — бледная", not FarmBoard.out_of_sight(player, edge)
			and FarmBoard.out_of_sight(player, edge + Vector2i(6, 0)))
	remove_machine(far_c)
	World.set_tile(far_c.x, far_c.y, was)


# ------------------------------------------------------------------ ОТКРЫТАЯ ДОСКА ЖИВЁТ

func _live() -> void:
	journal.show_page(JournalPanel.PAGE_FARM)
	var pail: FishPail = World.machines.get(Vector2i(_bx + 3, _row)) as FishPail
	pail.fish = 0
	await wait(JournalPanel.FARM_REFRESH + 0.4)
	var asks: int = int(journal.board["asks"])
	ok("открытая доска обновляется сама: копилка опустела — появился «?»", asks == 1
			and journal.header_stats() == "нужна лапа: 1", journal.header_stats())
	journal.show_page(JournalPanel.PAGE_DIARY)
	await wait(JournalPanel.FARM_REFRESH + 0.4)
	ok("и на другой странице журнал знает про затор — точка на вкладке", int(journal.board["asks"]) == 1)
	# Журнал закрыт: хозяйство всё равно перечитывается — ради значка на кнопке журнала (телефон).
	var tc = get_tree().get_first_node_in_group("touch_controls")
	journal.close()
	var badge_on: bool = tc != null and int(tc.farm_asks()) == 1
	pail.fish = 12
	await wait(JournalPanel.FARM_REFRESH_HIDDEN + 0.5)
	var badge_off: bool = tc != null and int(tc.farm_asks()) == 0
	pail.fish = 0
	await wait(JournalPanel.FARM_REFRESH_HIDDEN + 0.5)
	ok("закрытый журнал следит за хозяйством: значок заторов на кнопке журнала гаснет и загорается сам",
			badge_on and badge_off and int(tc.farm_asks()) == 1, "заторов %d" % (int(tc.farm_asks()) if tc != null else -1))
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)


# ------------------------------------------------------------------ ЧЕТЫРЕ ЭКРАНА

func _screens() -> void:
	# Три затора: в итоге слева — их имена.
	var burrow: WormBurrow = World.machines.get(Vector2i(_bx + 14, _row)) as WormBurrow
	burrow.state = WormBurrow.St.SLEEP
	var stall: Stall = World.machines.get(Vector2i(_bx + 6, _row)) as Stall
	stall.queue = [{"st": Stall.Cs.WAIT, "who": 0, "id": IDs.I.COPPER_INGOT, "n": 4, "price": 2, "left": 40.0, "full": 70.0,
			"t": 5.0, "pay": 0, "x": 24.0}]
	var touch0: bool = UI.touch_on
	var fails: Array = []
	var scrolled: bool = false
	var font: Font = ThemeDB.fallback_font
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		journal.open()
		journal.show_page(JournalPanel.PAGE_FARM)
		journal.farm_scroll = 0
		journal._lay_key = []
		var label: String = String(screen[2])
		var win: Rect2 = Rect2(journal._panel_pos(), journal._panel_size()).grow(0.5)
		var k: float = journal.scale.x * UI.ui_scale
		if not UI.window_room().grow(1.5).encloses(Rect2(journal._panel_pos() * k, journal._panel_size() * k)):
			fails.append("%s: окно за краем места" % label)
		# Шапка: три вкладки, тетрадь и «✕» — в окне, врозь, подпись вкладки влезает.
		var head: Array = [["схемы", journal._schemes_rect()], ["закрыть", journal._close_rect()]]
		for p_page in JournalPanel.PAGES:
			var t: Rect2 = journal.tab_rect(p_page)
			head.append([String(JournalPanel.PAGE_TABS[p_page]), t])
			if font.get_string_size(String(JournalPanel.PAGE_TABS[p_page]), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x > t.size.x - 6.0:
				fails.append("%s: подпись вкладки «%s» шире вкладки" % [label, String(JournalPanel.PAGE_TABS[p_page])])
			if bool(screen[1]) and t.size.y < 40.0:
				fails.append("%s: вкладка ниже 40 px под пальцем" % label)
		for i in head.size():
			if not win.encloses(head[i][1]):
				fails.append("%s: «%s» за краем окна" % [label, head[i][0]])
			for j in range(i + 1, head.size()):
				if (head[i][1] as Rect2).intersects(head[j][1]):
					fails.append("%s: «%s» и «%s» налезают" % [label, head[i][0], head[j][0]])
		# Итог и строки: в окне, под шапкой, врозь; итог виден целиком.
		var sum: Rect2 = journal._block("sum")
		var area: Rect2 = journal._block("rows")
		if not win.encloses(sum) or not win.encloses(area) or sum.intersects(area) \
				or sum.position.y < (head[2][1] as Rect2).end.y or area.size.x < 300.0 or area.size.y < 120.0:
			fails.append("%s: итог %s и строки %s" % [label, str(sum), str(area)])
		var fit: Dictionary = journal.farm_summary_fit()
		if int(fit["shown"]) < journal.farm_summary(journal._farm_side).size():
			fails.append("%s: итог не влез: строк %d из %d" % [label, int(fit["shown"]),
					journal.farm_summary(journal._farm_side).size()])
		# Строки: каждая в своём месте, не налезают, текст в строку влезает.
		var seen: Dictionary = {}
		for s in range(0, journal.farm_max_scroll() + 1):
			journal.farm_scroll = s
			var placed: Array = journal.farm_placed()
			for a in placed.size():
				seen[int(placed[a]["i"])] = true
				var ra: Rect2 = placed[a]["rect"]
				if not area.grow(0.5).encloses(ra):
					fails.append("%s: строка %d за краем места строк" % [label, int(placed[a]["i"])])
				for b in range(a + 1, placed.size()):
					if ra.intersects(placed[b]["rect"]):
						fails.append("%s: строки %d и %d налезают" % [label, int(placed[a]["i"]), int(placed[b]["i"])])
		if seen.size() != journal._farm_lines.size():
			fails.append("%s: долистать можно %d строк из %d" % [label, seen.size(), journal._farm_lines.size()])
		if journal.farm_max_scroll() > 0:
			scrolled = true
			journal.farm_scroll = 0
			journal._scroll_at(area.get_center(), journal.farm_max_scroll() + 5)
			var last: Array = journal.farm_placed()
			if journal.farm_scroll != journal.farm_max_scroll() or last.is_empty() \
					or int(last[last.size() - 1]["i"]) != journal._farm_lines.size() - 1:
				fails.append("%s: прокрутка не доходит до последней строки" % label)
		for line in journal._farm_lines:
			if String(line["kind"]) == "row" and int(line["lines"]) > 0 \
					and journal._wrap_lines(FarmBoard.row_text(line["row"]), area.size.x - JournalPanel.FARM_TEXT_X - 4.0) > 3:
				fails.append("%s: «%s» не влезает и в три строки" % [label, FarmBoard.row_text(line["row"])])
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	await wait(0.1)
	ok("четыре экрана: вкладки, итог и строки в окне и врозь; итог виден целиком, строки долистываются",
			fails.is_empty(), "; ".join(PackedStringArray(fails.slice(0, 5))))
	ok("на телефоне доска листается", scrolled)


func _cleanup() -> void:
	for dx in [1, 2, 3, 6, 8, 10, 12, 14, 16, 17]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			World.machines.erase(m.cell)
			m.queue_free()
	Game.farm.clear()
	Game.fish_in_scenario = true
