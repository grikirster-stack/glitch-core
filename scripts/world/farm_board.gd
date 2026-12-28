class_name FarmBoard
extends RefCounted
## Доска хозяйства (docs/workers.md § 8, этап 5): все потоки хозяйства на одной странице
## журнала. Кто работает, кто стоит и почему, что просят покупатели и другие края, сколько
## рыбы в воде и рыбок в копилках — и сколько рыбок хозяйство принесло за смену.
##
## Доска ничего не считает сама: она читает постройки героя (их состояние клиент знает из
## net_state) и книгу рыбок (Farm.ledger_of; клиенту её шлёт хост, Msg.FARM). Значок слева
## отвечает на главный вопрос управляющего — «где затор»: «?» стоит там, где нужна лапа
## хозяина. У клиента постройки вдали от героя показаны такими, какими он их видел.
##
## Строки «?» — это и есть зов фармилки (ADR-016, § 5.2, этап В9а): по ним считают колокольчик
## на экране (HUD) и счётчик на кнопке журнала (TouchControls), а в самой строке сказано, в
## какой стороне зовущий и как далеко (calls, where_text).

## Значок строки: работает · ждёт своего часа (делать ничего не надо) · спит · нужна лапа
## хозяина · просто сведения.
enum Mark { OK, IDLE, SLEEP, ASK, INFO }
## Значок книги товаров (_book, "strip" строки): товар продан или краю посылка улетала · ещё нет ·
## откроется со звездой прилавка.
enum Book { DONE, OPEN, LOCKED }
## Сколько названий строка книги товаров называет по имени: остальные — «и ещё N».
const BOOK_NAMES: int = 3

# Подсказки пустых разделов — ключи: переводит _hint (и итог доски).
const HINT_START: String = "Хозяйства пока нет. Это доска управляющего: когда появятся работники, прилавок или почта, здесь будет видно, кто чем занят, где затор и сколько рыбок принёс день."   # i18n: таблица
const HINT_FISH: String = "Удочка у воды ловит рыбки. Рыба в озере растёт сама, но выловишь всю — ждать придётся долго."   # i18n: таблица
const HINT_WORMS: String = "Приручи червя лакомством и поставь ему нору — он будет носить руду из-под земли в ящик червя."   # i18n: таблица
const HINT_WORKERS: String = "Поставь корзину, тележку, удочку или верстак и расколдуй ночью котика-ниндзя — он останется работать."   # i18n: таблица
## То же в мире без ниндзя: котик придёт сам (Workers.dawn_guests).
const HINT_GUESTS: String = "Поставь корзину, тележку, удочку или верстак — на рассвете придёт котик и останется работать."   # i18n: таблица
const HINT_STALL: String = "Выполни задание жителя Мурграда — откроется рецепт прилавка, и горожане придут за покупками."   # i18n: таблица
const HINT_MAIL: String = "С прилавком откроется почтовая площадка: ракета возит товары другим краям и привозит рыбки."   # i18n: таблица
const HINT_ORDERS: String = "заказов нет: открой ящик и выбери, что держать"   # i18n: таблица
## Строка итога у клиента, когда на доске есть постройки вдали (out_of_sight).
const NOTE_FAR: String = "Бледные строки — как было в прошлый раз: подойди, и увидишь, что там сейчас."   # i18n: таблица
const KIND_ITEMS: Dictionary = {"Basket": IDs.I.WORK_BASKET, "Cart": IDs.I.WORK_CART, "Rod": IDs.I.WORK_ROD,
		"Bench": IDs.I.WORKBENCH, "Guard": IDs.I.GUARD_POST, "Seller": IDs.I.STALL, "Lumber": IDs.I.WORK_LUMBER}


## Постройки хозяйства героя: {"places", "pails", "stalls", "mails", "burrows", "orders",
## "consoles", "buds"} — слева направо по миру. Пульты заводных котиков (consoles) хозяина не
## помнят: в своей игре все они — героя, в сетевой на доску не идут («зовут только свои
## постройки»). Ростки света (buds) — свои, как копилки.
static func own(hero) -> Dictionary:
	var out: Dictionary = {"places": [], "pails": [], "stalls": [], "mails": [], "burrows": [], "orders": [],
			"consoles": [], "buds": []}
	if hero == null or not is_instance_valid(hero):
		return out
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		if m is ClockworkConsole:
			if not Net.is_online() and (m as ClockworkConsole).tape_len() > 0:
				(out["consoles"] as Array).append(m)
			continue
		var owner = m.get("owner_uid")
		if owner == null or int(owner) < 0:
			continue
		var key: String = ""
		if m is Workplace:
			key = "places"
		elif m is FishPail:
			key = "pails"
		elif m is Stall:
			key = "stalls"
		elif m is MailPad:
			key = "mails"
		elif m is WormBurrow:
			key = "burrows"
		elif m is OrderBox:
			key = "orders"
		elif m is LightBud:
			key = "buds"
		if key != "" and bool(m.mine(hero)):
			(out[key] as Array).append(m)
			# Продавец за прилавком — тоже работник (свободное место продавца в список не идёт:
			# прилавок работает и без него).
			if m is Stall and (m as Stall).seller.worker > 0:
				(out["places"] as Array).append((m as Stall).seller)
			# Носильщик при ящике заказа — тоже (ADR-007, этап 2).
			if m is OrderBox and (m as OrderBox).carrier.worker > 0:
				(out["places"] as Array).append((m as OrderBox).carrier)
	for key in out:
		(out[key] as Array).sort_custom(_by_cell)
	return out


## Что помяли тени и никто не починил (Threat.raid_apply_hit), слева направо. Пока вмятина есть, новых
## налётов нет (Threat._raid_rests), а постройка может стоять, и раньше об этом молчало всё: лагерный
## сундук ребёнка простоял помятым двадцать три дня (декабрь 2026). Росток света говорит о себе сам
## (_buds). По сети — только свои: ничью горелку в общем мире зовёт чинить она сама (HUD.HINT_DENTED).
static func dented(hero) -> Array:
	var out: Array = []
	if hero == null or not is_instance_valid(hero):
		return out
	for m in World.machines.values():
		if not is_instance_valid(m) or not (m is MachineBase) or m.is_queued_for_deletion():
			continue
		if bool(m.raid_stopped) and not (m is LightBud) and not Threat._raid_never(m) and _minds(hero, m):
			out.append(m)
	out.sort_custom(_by_cell)
	return out


## Дело ли героя постройка m: в своей игре — любая, по сети — только с его меткой.
static func _minds(hero, m) -> bool:
	if not Net.is_online():
		return true
	var owner = m.get("owner_uid")
	if owner == null or int(owner) < 0:
		return false
	return (m as Chest).owned_by(WormPets.uid_of(hero)) if m is Chest else m.has_method("mine") and bool(m.mine(hero))


static func _by_cell(a, b) -> bool:
	var ca: Vector2i = a.cell
	var cb: Vector2i = b.cell
	return ca.x < cb.x or (ca.x == cb.x and ca.y < cb.y)


## Строка доски. cell — где постройка (-1, -1 — места нет). Строка о вещи, а не о самой
## постройке (заказ в ящике, «Завтра спросят», посылка), ещё и называет постройку: "place".
static func _row(icon: int, name: String, text: String, mark: int, num: String = "", cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	return {"icon": icon, "name": name, "text": text, "mark": mark, "num": num, "cell": cell, "hint": false}


## Строка-подсказка пустого раздела: как это завести.
static func _hint(text: String) -> Dictionary:
	return _info(Tr.s(text))


static func _info(text: String) -> Dictionary:
	return {"icon": -1, "name": "", "text": text, "mark": Mark.INFO, "num": "", "cell": Vector2i(-1, -1), "hint": true}


## Вся доска героя: {"empty": хозяйства нет, "asks": сколько строк с «?», "stars": звёзд
## (0 — прилавка нет), "summary": [[текст, тон], …], "sections": [{"title", "note", "rows"}],
## "calls": кто зовёт — строки «?» списком (calls)}.
## Тон строки итога: "gold", "plain", "dim", "ok", "ask".
static func build(hero) -> Dictionary:
	var mine: Dictionary = own(hero)
	var places: Array = mine["places"]
	var pails: Array = mine["pails"]
	var stall: Stall = _active(mine["stalls"], Stall.Why.SPARE, Stall.Why.NOBODY)
	var pad: MailPad = _active(mine["mails"], MailPad.Why.SPARE, MailPad.Why.NOBODY)
	var burrows: Array = mine["burrows"]
	var orders: Array = mine["orders"]
	var consoles: Array = mine["consoles"]
	var buds: Array = mine["buds"]
	var empty: bool = places.is_empty() and pails.is_empty() and stall == null and pad == null and burrows.is_empty() \
			and orders.is_empty() and consoles.is_empty() and buds.is_empty()
	var stars: int = Farm.stars(stall.hearts) if stall != null else 0
	var sections: Array = []
	var hired: int = 0
	for w in places:
		if (w as Workplace).worker > 0:
			hired += 1
	if empty:
		# Хозяйства ещё нет: вместо строк — с чего оно начинается, раздел за разделом.
		# i18n: таблица
		var start: Array = [["РАБОТНИКИ", HINT_WORKERS], ["ПРИЛАВОК", HINT_STALL], ["ПОЧТА", HINT_MAIL], ["РЫБА", HINT_FISH],
				["ЧЕРВИ", HINT_WORMS]]
		# Мир без ниндзя: котик придёт сам. Мир без червей: приручать некого — раздела нет.
		if Workers.come_alone():
			start[0][1] = HINT_GUESTS
		if not Game.creative and not WorldPack.mob_on("worm"):
			start.pop_back()
		for pair in start:
			sections.append({"title": Tr.s(String(pair[0])), "note": "", "rows": [_hint(String(pair[1]))]})
	else:
		# Сколько работников можно: хост знает звёзды хозяйства, клиент — по своему прилавку.
		var limit: int = Workers.limit_of(hero) if Net.is_authority() \
				else Balance.WORKERS_PER_HERO + Farm.worker_bonus(maxi(1, stars))
		sections.append(_workers(places, hired, limit))
		var spare: String = _spare_hands(places, stall, pad)
		if spare != "":
			(sections[-1]["rows"] as Array).append(_info(spare))
		if not orders.is_empty():
			sections.append(_orders(orders))
		var cabins: Array = _cabins_of(orders)
		if not cabins.is_empty():
			sections.append(_gondolas(cabins))
		var stock: Dictionary = _stock(hero)
		if not (stock["rows"] as Array).is_empty():
			sections.append(stock)
		var pay: Dictionary = _pails(pails, hired)
		if not (pay["rows"] as Array).is_empty():
			sections.append(pay)
		sections.append(_stall(stall))
		sections.append(_titled(_mail(pad)))
		var book: Dictionary = _book(hero, stall, pad)
		if not (book["rows"] as Array).is_empty():
			sections.append(book)
		var water: Dictionary = _waters(places)
		if not (water["rows"] as Array).is_empty():
			sections.append(water)
		if not burrows.is_empty():
			sections.append(_worms(burrows))
		if not consoles.is_empty():
			sections.append(_consoles(consoles))
		if not buds.is_empty():
			sections.append(_buds(buds))
	var broken: Array = dented(hero)
	if not broken.is_empty():
		sections.push_front(_dented(broken))
	var trial_available: bool = Game.rivalry_available() and WormPets.is_local(hero)
	var trial_on: bool = trial_available and Game.rivalry_enabled
	if trial_on:
		var trial: FarmRivalry = Game.rivalry
		var wages: int = Farm.wages_on(WormPets.uid_of(hero), Game.day_number)
		var budget: Dictionary = _rivalry_budget(trial, wages)
		if not budget.is_empty():
			sections.push_front(budget)
		sections.push_front(_rivalry_badges(trial, stall, places))
		if trial.practice.enabled:
			sections.push_front(_rivalry_practice(trial))
		sections.push_front(_rivalry_trial(places))
	# Кто зовёт: строки «?». У строки появляется «where» — в какой стороне зовущий и как далеко
	# (журнал дописывает это к тексту, row_text).
	var asks: int = 0
	var called: Array = []
	for s in sections:
		for r in s["rows"]:
			if int(r["mark"]) != Mark.ASK:
				continue
			asks += 1
			var c: Vector2i = r["cell"]
			r["where"] = where_text(hero, c)
			called.append({"key": call_key(r), "name": String(r["name"]), "text": String(r["text"]),
					"where": String(r["where"]), "icon": int(r["icon"]), "cell": c, "daily": bool(r.get("daily", false))})
	var out: Dictionary = {"empty": empty, "asks": asks, "stars": stars, "sections": sections, "calls": called,
			"summary": _summary(hero, empty, sections, stall, pails, hired)}
	if trial_available:
		out["rivalry_enabled"] = trial_on
	if trial_on:
		out["rivalry"] = _rivalry_ranks(Game.rivalry)
		out["rivalry_practice"] = Game.rivalry.practice.enabled
	if Game.fair.available() and WormPets.is_local(hero):
		var fair: Dictionary = Game.fair.view(hero)
		out["rivalry_enabled"] = not fair.is_empty()
		if fair.is_empty() and Net.is_online():
			var invitation: String = Tr.s("Двор участника работает, пока сервер открыт. Налёты выключены: их можно разрешить отдельно.")
			sections.push_front({"title": Tr.s("ЯРМАРКА"), "note": "", "rows": [_info(invitation)]})
		if not fair.is_empty():
			var ranks: Array[Dictionary] = _fair_ranks(fair)
			out["rivalry"] = ranks
			sections.push_front(_fair_section(fair, ranks, places, stall, pad))
	mark_far(out, hero, Net.is_client())
	return out


## У клиента постройки вдали от героя — такие, какими он их видел: хост шлёт их состояние только
## в зоне интереса (Net.AOI_HALF вокруг героя). Раньше на доске это не было помечено (аудит
## декабря 2026, § 16): «корзина стоит без рыбки» у дальнего склада могла быть вчерашней. Теперь
## у таких строк "far" — журнал рисует их бледнее, — а в итоге доски строка NOTE_FAR. Сколько
## их — "far" доски. client — считать ли как у клиента (у хоста и в своей игре всё свежее).
static func mark_far(board: Dictionary, hero, client: bool) -> void:
	var n: int = 0
	for s in board.get("sections", []):
		for r in s["rows"]:
			# Склад хост шлёт сам (Farm.stock_view): это его слово сейчас, а не «как было».
			r["far"] = client and not bool(r.get("fresh", false)) and out_of_sight(hero, r["cell"])
			if bool(r["far"]):
				n += 1
	board["far"] = n
	if n > 0:
		(board["summary"] as Array).append([Tr.s(NOTE_FAR), "dim"])


## Вне зоны интереса героя клетка cell: её постройку клиент видит такой, какой она была рядом с
## ним. Запас — шаг центра зоны у хоста (NetMachines.ZONE_SNAP): у края зоны строка скорее
## бледная, чем устаревшая без пометки. Строка без места (cell.x < 0) — всегда свежая.
static func out_of_sight(hero, cell: Vector2i) -> bool:
	if hero == null or not is_instance_valid(hero) or cell.x < 0:
		return false
	var half: Vector2 = Net.AOI_HALF - Vector2.ONE * NetMachines.ZONE_SNAP
	var d: Vector2 = World.cell_to_world(cell) - (hero as Node2D).global_position
	return absf(d.x) > half.x or absf(d.y) > half.y


## Ключ зова строки «?» — кто зовёт и почему. От места героя он не зависит, а у строк, где в
## тексте счёт (рыбки в копилке, рыба в воде), причина названа отдельно ("why"): иначе каждая
## новая рыбка была бы новым зовом.
static func call_key(row: Dictionary) -> String:
	var c: Vector2i = row["cell"]
	return "%d,%d|%s|%s" % [c.x, c.y, String(row["name"]), String(row.get("why", row["text"]))]


## Кого назвать в дороге к строке (HUD: «Дорога: …»): постройку, к которой ведёт стрелка.
## Строка о самой постройке — её подпись (у работника — имя: «Уголёк · корзина» → «Уголёк»);
## строка о вещи — постройка на её месте («Горам» на почте → «Ракета»).
static func place_title(row: Dictionary) -> String:
	return String(row.get("place", String(row.get("name", "")).get_slice(" · ", 0)))


## Текст строки доски, как его показывает журнал: у строки «?» в конце — где зовущий.
static func row_text(row: Dictionary) -> String:
	var where: String = String(row.get("where", ""))
	return String(row["text"]) if where == "" else "%s · %s" % [String(row["text"]), where]


## Ближе стольких клеток зовущий «рядом»: его и так видно.
const NEAR_CELLS: int = 4


## Где клетка cell от героя — словами для строки доски: «← 14 шагов», «↓ 6 шагов», «рядом».
## "" — места у строки нет (копилки ещё не поставили) или героя нет.
static func where_text(hero, cell: Vector2i) -> String:
	if hero == null or not is_instance_valid(hero) or cell.x < 0:
		return ""
	var d: Vector2i = cell - World.world_to_cell(hero.global_position)
	if maxi(absi(d.x), absi(d.y)) < NEAR_CELLS:
		return Tr.s("рядом")
	# Шаги — как на стрелке карточки «Сейчас» (HUD._card_distance): по горизонтали и вертикали
	# вместе; стрелка — куда идти дольше.
	var far: int = absi(d.x) + absi(d.y)
	var arrow: String = ("←" if d.x < 0 else "→") if absi(d.x) >= absi(d.y) else ("↑" if d.y < 0 else "↓")
	return "%s %d %s" % [arrow, far, Lore._plural(far, PackedStringArray(["шаг", "шага", "шагов"]))]


## Заголовок раздела — на языке игрока. Раздел почты (_mail) пишет его ключом «ПОЧТА»: строки
## почты переводятся отдельной частью (они сейчас меняются вместе с почтой между мирами).
static func _titled(section: Dictionary) -> Dictionary:
	section["title"] = Tr.s(String(section["title"]))
	return section


## Действующая постройка из своих: первая, что не «лишняя» и не «ничья»; иначе первая.
static func _active(list: Array, spare: int, nobody: int):
	for m in list:
		if int(m.why) != spare and int(m.why) != nobody:
			return m
	return list[0] if not list.is_empty() else null


# ------------------------------------------------------------------ ИТОГ

## «+9 рыбок: прилавок 4, рыбалка 5 · зарплата −2 · потери в копилках −1» по части книги ("now" — эта смена,
## "was" — прошлая).
static func led_line(led: Dictionary, part: String) -> String:
	var a: Array = led.get(part, Farm.led_fresh()["now"])
	var income: int = Farm.led_income(led, part)
	var from: PackedStringArray = PackedStringArray()
	# i18n: таблица
	for pair in [[Farm.LED_STALL, "прилавок"], [Farm.LED_MAIL, "почта"], [Farm.LED_FISH, "рыбалка"]]:
		if int(a[int(pair[0])]) > 0:
			from.append("%s %d" % [Tr.s(String(pair[1])), int(a[int(pair[0])])])
	var out: String = Tr.s("рыбок не пришло")
	if income > 0:
		out = "+%s: %s" % [FishPail.fishes(income), ", ".join(from)]
	if int(a[Farm.LED_PAY]) > 0:
		out += Tr.s(" · зарплата −%d") % int(a[Farm.LED_PAY])
	var losses: int = Farm.led_losses(led, part)
	if losses > 0:
		out += Tr.s(" · потери в копилках −%d") % losses
	return out


## Строки итога [текст, тон]: звёзды прилавка (тон "stars": звёзды рисует журнал, текст —
## сколько сердечек до следующей; короткий — он стоит в одной строке со звёздами), книга рыбок этой смены, заторы — сколько их и каждый по имени
## (тон "ask", строки с «? »: на телефоне первый экран доски отвечает «где затор» без
## листания), копилки и книга прошлой смены.
static func _summary(hero, empty: bool, sections: Array, stall: Stall, pails: Array, hired: int) -> Array:
	var out: Array = []
	if empty:
		out.append([Tr.s(HINT_START), "dim"])
		return out
	if stall != null:
		var need: int = Farm.hearts_to_next(stall.hearts)
		out.append([Tr.s("ещё %d %s") % [need, Lore._plural(need, PackedStringArray(["сердечко", "сердечка", "сердечек"]))]
				if need > 0 else Tr.s("все звёзды твои"), "stars"])
	var led: Dictionary = Farm.ledger_of(hero)
	out.append([Tr.s("Сегодня: %s") % led_line(led, "now"), "plain"])
	var asks: Array = []
	for s in sections:
		for r in s["rows"]:
			if int(r["mark"]) == Mark.ASK:
				asks.append("? %s" % String(r["name"]))
	if asks.is_empty():
		out.append([Tr.s("Заторов нет: хозяйство работает само"), "ok"])
	else:
		out.append([Tr.s("Нужна твоя лапа: %d") % asks.size(), "ask"])
		for line in asks:
			out.append([String(line), "ask"])
	if not pails.is_empty():
		var fish: int = 0
		for p in pails:
			fish += (p as FishPail).fish
		var left: String = ""
		# Тот же счёт, что в строках копилок: казны хватит работникам, чьи места стоят в зонах
		# (остальным из неё не платят). −1 — в зонах никто не работает.
		var shifts: int = (pails[0] as FishPail).shifts_left((pails[0] as FishPail).fish)
		if hired > 0 and shifts >= 0:
			left = Tr.s(" — работникам на %s") % FishPail.shifts(shifts) if shifts > 0 else Tr.s(" — на смену работникам мало")
		out.append([Tr.s("В копилках %s%s") % [FishPail.fishes(fish), left], "plain"])
	out.append([Tr.s("Вчера: %s") % led_line(led, "was"), "dim"])
	# Рекорд дня (ADR-016, В2): лучший итог хозяйства за одну смену — есть что побить. Он — после
	# зарплат (Farm.led_net); без этих слов строка спорила со «Вчера: +15 … зарплата −5» над ней.
	# Знает его тот, кто считает мир; клиенту книга приходит без рекорда — строки нет.
	var top: int = Farm.best(WormPets.uid_of(hero)) if Net.is_authority() else 0
	if top > 0:
		out.append([Tr.s("Рекорд дня: +%s после зарплат") % FishPail.fishes(top), "gold"])
	return out


# ------------------------------------------------------------------ РАЗДЕЛЫ

const Fair = preload("res://scripts/world/neighbor_fair.gd")


static func _fair_ranks(me: Dictionary) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	# Номер двора у ника — только когда ники совпадают: иначе в таблице «Аня #3», а в строках налёта и
	# вражды просто «Аня» (зонд ярмарки на сервере, #1516).
	var nicks: Dictionary = {}
	for row in me["rows"]:
		if int(row["id"]) > Fair.MERCHANT and int(row["id"]) != int(me["id"]):
			nicks[String(row["nick"])] = int(nicks.get(String(row["nick"]), 0)) + 1
	for row in me["rows"]:
		var id: int = row["id"]
		var own: bool = id == int(me["id"])
		var nick: String = row["nick"]
		if own:
			nick = Tr.s("Ты")
		elif id == Fair.ANGLER:
			nick = Tr.s("Снежок")
		elif id == Fair.MERCHANT:
			nick = Tr.s("Ириска")
		elif int(nicks.get(nick, 0)) > 1 or nick == "" or nick == Tr.s("Снежок") or nick == Tr.s("Ириска"):
			nick = "%s #%d" % [nick, id]
		var history: Array = row["history"]
		var score: int = Fair.rating(history)
		entries.append({"name": nick, "id": id, "score": score, "self": own, "busy": row["busy"],
				"away": row["away"], "bank": row["bank"],
				"last_focus": row["last_focus"], "count": history.size(), "last": history.back() if not history.is_empty() else 0,
				"best": Fair.best_shift(history)})
	var scored: Array[Dictionary] = []
	var warming: Array[Dictionary] = []
	for row in entries:
		if int(row["count"]) == 0:
			row["place"] = 0
			warming.append(row)
		else:
			scored.append(row)
	warming.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	var ranked: Array[Dictionary] = FarmRivalry.ranked(scored)
	ranked.append_array(warming)
	return ranked


## Строка ярмарки на карточке утра (DayRecap): чем кончился раунд вражды, началась ли она сегодня, зовёт
## ли сосед, а в мирное время — место двора. В ленте рассвета об этом говорит одна строка из пяти, и
## читать её некогда, а раунд — главное событие дня. "" — двор не на ярмарке или смен ещё не закрывал.
static func recap_line(hero) -> String:
	if not Game.fair.available():
		return ""
	var me: Dictionary = Game.fair.view(hero)
	if me.is_empty():
		return ""
	var ranks: Array[Dictionary] = _fair_ranks(me)
	var own: Dictionary = {}
	var rival: Dictionary = {}
	for row in ranks:
		if row["self"]:
			own = row
		elif int(row["id"]) == int(me["target"]):
			rival = row
	var phase: int = me["phase"]
	if not rival.is_empty() and phase == Fair.Phase.PLAY:
		if int(me["rounds"]) == 0:
			return Tr.s("Вражда началась · %s. Сегодня первый раунд") % rival["name"]
		return Tr.s("Вражда · %s: очки %d–%d, победы %d–%d") % [rival["name"], own["last"], rival["last"], me["wins"], me["losses"]]
	if not rival.is_empty() and phase == Fair.Phase.OFFER and me.get("called", false):
		return Tr.s("%s вызывает тебя на вражду — ответь в журнале") % rival["name"]
	# Вражда кончилась на этом рассвете (NeighborFair._finish): соперник из книги уже убран, итог в ней.
	if phase == Fair.Phase.FREE and int(me.get("calm", -1)) == Game.day_number:
		match int(me["result"]):
			Fair.Result.WON:
				return Tr.s("Вражда выиграна! Победы %d–%d") % [me["wins"], me["losses"]]
			Fair.Result.LOST:
				return Tr.s("Вражда проиграна: победы %d–%d") % [me["wins"], me["losses"]]
			Fair.Result.DRAW:
				return Tr.s("Вражда вничью: победы %d–%d") % [me["wins"], me["losses"]]
	if own.is_empty() or int(own["place"]) == 0:
		return ""
	return Tr.s("Ярмарка: место %d из %d · за смену %d очк.") % [own["place"], ranks.size(), own["last"]]


static func _action(title: String, text: String, act: int, target: int = 0) -> Dictionary:
	var row: Dictionary = _row(-1, title, text, Mark.INFO)
	row["action"] = {"act": act, "target": target}
	return row


static func _fair_payouts(plan: Array, focus: Array) -> String:
	var payouts: PackedStringArray = []
	for i in 3:
		if int(plan[i]) > 0:
			payouts.append("%s +%d" % [focus[i], plan[i]])
	return ", ".join(payouts)


static func _fair_rank_hint(me: Dictionary, ranks: Array[Dictionary], focus: Array, stall: Stall, pad: MailPad) -> String:
	var history: Array = me["history"]
	var standing: int = Fair.rating(history)
	var ahead: int = Fair.MAX_POINTS + 1
	for row in ranks:
		var score: int = row["score"]
		if not row["self"] and int(row["count"]) > 0 and score > standing:
			ahead = mini(ahead, score)
	if ahead > Fair.MAX_POINTS:
		return _fair_lead_hint(me, standing)
	var cash: Array = me["cash"]
	var lane: int = me["focus"]
	var goal: int = Fair.shift_goal(history, ahead)
	# Прибавку ищем в своих делах. Двору без прилавка и почты журнал писал «Пруд +6, Прилавок +6,
	# Почта +3» — рыбки, которых ему взять негде (сохранение ребёнка, 21.12.2026).
	var lanes: int = _fair_own_lanes(cash, stall, pad)
	var plan: Array = Fair.catchup_plan(cash, lane, goal, lanes)
	if plan.is_empty() and lanes != Fair.ALL_LANES and not Fair.catchup_plan(cash, lane, goal).is_empty():
		return Tr.s("Своими делами за одну смену не обогнать. Место — среднее за три смены: копи очки.")
	if plan.is_empty():
		return Tr.s("При этих зарплатах за смену не обогнать. Следующие смены тоже идут в зачёт.")
	var payouts: String = _fair_payouts(plan, focus)
	if payouts.is_empty():
		var projected: int = Fair.rating(Fair.with_shift(history, Fair.points(cash, lane)))
		return Tr.s("Сейчас хватит для обгона: %d очк. в рейтинге, если соседи не прибавят.") % projected
	return Tr.s("До обгона ещё рыбки: %s. При тех же зарплатах и счёте соседей.") % payouts


## Дела, которые двор может вести сам (маска NeighborFair): пруд — везде, где его можно налить;
## прилавок и почта — когда они стоят. Дело, с которого рыбки сегодня уже пришли, — тоже своё.
static func _fair_own_lanes(cash: Array, stall: Stall, pad: MailPad) -> int:
	var lanes: int = Fair.POND_LANE if Fair.pond_world() else 0
	if stall != null and stall.why != Stall.Why.SPARE and stall.why != Stall.Why.NOBODY:
		lanes |= Fair.STALL_LANE
	if pad != null and pad.why != MailPad.Why.SPARE and pad.why != MailPad.Why.NOBODY:
		lanes |= Fair.ALL_LANES & ~(Fair.POND_LANE | Fair.STALL_LANE)
	for i in 3:
		if int(cash[i]) > 0:
			lanes |= 1 << i
	return lanes


## Выше в таблице никого нет. Раньше журнал на этом месте молчал: двор, обогнавший обоих выросших
## соседей, оставался первым навсегда, и что делать дальше, было не сказано (зонд вражды в одиночной
## игре, #1516). Теперь лидеру — его рекорд (NeighborFair._new_record) и напоминание о флажке. Только
## свободному двору со счётом, пока сегодня ещё можно вызвать; иначе — "".
static func _fair_lead_hint(me: Dictionary, standing: int) -> String:
	if standing <= 0 or int(me["phase"]) != Fair.Phase.FREE or me["invited"]:
		return ""
	var best: int = me.get("best", 0)
	if best > 0:
		return Tr.s("Выше тебя никого нет. Рекорд двора — %d очк.: побей его или вызови соседа. За победу во вражде дают флажок.") % best
	return Tr.s("Выше тебя никого нет. Вызови соседа: за победу во вражде дают флажок.")


## На хосте проверяем ещё и день выплаты: сразу после рассвета состояние может быть вчерашним.
## Клиенту день выплаты места не приходит; он видит состояние места и местные часы.
static func _fair_on_shift(job: Workplace) -> bool:
	return job.worker > 0 and (not Net.is_authority() or job.paid_day == Game.day_number) \
			and job.state in [Workplace.St.IDLE, Workplace.St.WORK, Workplace.St.COME]


## Свободное место может принять уже оплаченного работника из соседних мест того же двора.
## Это возможность, не обещание перехода. Не обещаем новую выручку при неизменных расходах,
## если на месте ещё не оплачена смена или никто сюда не может прийти.
static func _fair_worker_for(job: Workplace, on_shift: Array) -> bool:
	if job.worker > 0:
		return _fair_on_shift(job)
	if job.owner_uid < 0:
		return false
	for place in on_shift:
		var other: Workplace = place
		if other.owner_uid != job.owner_uid:
			continue
		var offset: Vector2i = other.cell - job.cell
		if maxi(absi(offset.x), absi(offset.y)) <= Balance.WORKER_SWITCH_CELLS:
			return job.pail_problem() == ""
	return false


static func _fair_shop_route(stall: Stall, can_sell: bool, open: bool) -> Dictionary:
	var tip: String = Tr.s("В раунд идут продажи из сундука. Проверь товар у прилавка.")
	if not open:
		match stall.why:
			Stall.Why.NIGHT:
				tip = Tr.s("прилавок спит до утра")
			Stall.Why.CLOSED:
				tip = Tr.s("прилавок закрыт: красный луч")
			_:
				tip = Tr.s("на сегодня все пришли")
	elif not can_sell:
		if stall.seller.worker == 0:
			tip = Tr.s("Будь рядом или найми продавца. Продажи из лап не считаются.") if stall.has_chest \
					else Tr.s("Поставь сундук у прилавка. Продажи из лап не считаются.")
		else:
			var bank: FishPail = stall.seller.linked_pail()
			if bank != null and not stall.seller.pay_ready():
				return _row(IDs.I.FISH_PAIL, Tr.s("Копилка"), Tr.s("Положи рыбок в копилку на смену."), Mark.INFO, "", bank.cell)
			tip = Tr.s("Поставь копилку ближе или открой проход.") if bank == null \
					else Tr.s("Работник ещё не вышел на смену. Учти его зарплату.")
	return _row(IDs.I.STALL, Tr.s("К прилавку"), tip, Mark.INFO, "", stall.cell)


## Смотрим только на закрытую смену соперника, как и в общей таблице.
static func _fair_round_hint(me: Dictionary, rival: Dictionary, focus: Array,
		places: Array, stall: Stall, pad: MailPad) -> Array:
	if int(me["phase"]) != Fair.Phase.PLAY or not me["ready"]:
		return []
	var rows: Array = []
	var draw_enough: bool = false
	if int(me["rounds"]) == Fair.WINDOW - 1:
		draw_enough = int(me["wins"]) > int(me["losses"])
		if draw_enough:
			rows.append(_info(Tr.s("Решающая смена: ничьей хватит для победы во вражде.")))
		elif int(me["wins"]) < int(me["losses"]) and me.get("sum") is Array and Fair.BY_SUM:
			# Победы сравняются — вражду решит сумма очков (NeighborFair.by_sum_wins).
			rows.append(_info(Tr.s("Решающая смена: победа в раунде сравняет победы, а вражду решит сумма очков — сейчас %d–%d.")
					% [int(me["sum"][0]), int(me["sum"][1])]))
		elif int(me["wins"]) < int(me["losses"]):
			rows.append(_info(Tr.s("Решающая смена: победа в раунде даст ничью во вражде.")))
		else:
			rows.append(_info(Tr.s("Решающая смена: победа в раунде принесёт флажок.")))
	if int(rival.get("count", 0)) == 0:
		rows.append(_info(Tr.s("Ориентир появится после первой сыгранной смены соперника.")))
		return rows
	var lane: int = me["focus"]
	var last: int = rival["last"]
	rows.append(_info(Tr.s("Ориентир раунда: %d очк. соперника в прошлую смену.") % last))
	var live_rods: Array[WorkRod] = []
	var on_shift: Array = []
	var night: bool = Game.is_night()
	if not night:
		on_shift = places.filter(func(job: Workplace) -> bool: return job.joins_pool() and _fair_on_shift(job))
		for place in places:
			var rod: WorkRod = place as WorkRod
			if rod == null or rod.water == Vector2i.ZERO or rod.fish_cap <= 0 or rod.fish_n < Balance.FISH_MIN \
					or rod.why == Workplace.Why.LOCKED or rod.told_stop() or not _fair_worker_for(rod, on_shift):
				continue
			if rod.linked_pail() != null and FishPail.room_of(rod.owner_uid) > 0:
				live_rods.append(rod)
	var shop_owned: bool = stall != null and stall.why != Stall.Why.SPARE and stall.why != Stall.Why.NOBODY
	var shop_open: bool = shop_owned and not night and (stall.why in [Stall.Why.OPEN, Stall.Why.FAR] \
			or not stall.waiting().is_empty())
	# Без продавца покупатель берёт товар из сундука сам, пока хозяин рядом (Stall._serve_from_chest).
	var self_serve: bool = shop_open and stall.seller.worker == 0 and stall.has_chest and stall.why != Stall.Why.FAR
	var shop_ready: bool = shop_open and (self_serve or _fair_worker_for(stall.seller, on_shift))
	var lane_mask: int = Fair.POND_LANE if not live_rods.is_empty() else 0
	if shop_ready:
		lane_mask |= Fair.STALL_LANE
	# Новая посылка не окупится до рассвета. Уже вернувшиеся рыбки можно получить
	# без нового улова или продажи, но лишь после того, как хозяин освободит ящик.
	var cash: Array = me["cash"]
	var mail_ready: bool = pad != null and pad.why != MailPad.Why.SPARE and pad.why != MailPad.Why.NOBODY
	var waiting: int = int(me.get("mail_waiting", 0)) if mail_ready else 0
	var plan: Dictionary = Fair.round_plan_with_mail(cash, lane, last, rival["last_focus"], lane_mask, draw_enough, waiting)
	var queued: int = plan.get("mail", 0)
	if queued > 0:
		var pickup: String = Tr.s("Забери рыбок из ящика: до %d за вернувшиеся рейсы пойдут в зачёт.") % queued
		rows.append(_row(IDs.I.MAIL_PAD, Tr.s("Ракета"), pickup, Mark.INFO, "", pad.cell))
	var paper_plan: bool = plan["added"].is_empty()
	if paper_plan:
		plan = Fair.round_plan(cash, lane, last, rival["last_focus"], Fair.ALL_LANES, draw_enough)
		if plan["added"].is_empty():
			if draw_enough:
				rows.append(_info(Tr.s("При этих зарплатах раунд не удержать, если соперник повторит результат.")))
			else:
				rows.append(_info(Tr.s("При этих зарплатах раунд не взять, если соперник повторит результат.")))
			return rows
		rows.append(_info(Tr.s("Пока это цель на бумаге: доступной выручки не хватает.")))
	var added: Array = plan["added"]
	var payouts: String = _fair_payouts(added, focus)
	if payouts.is_empty():
		if queued > 0:
			rows.append(_info(Tr.s("После выдачи рыбок хватит, если соперник повторит очки и бонус.")))
		elif draw_enough:
			rows.append(_info(Tr.s("Рыбок уже хватит, если соперник повторит очки и бонус.")))
		else:
			rows.append(_info(Tr.s("Сейчас хватит, если соперник повторит свой результат.")))
	else:
		var goal: String = (Tr.s("Чтобы не проиграть раунд: %s. При тех же зарплатах и бонусе соперника.") if draw_enough \
				else Tr.s("Для раунда ещё рыбки: %s. При тех же зарплатах.")) % payouts
		rows.append(_info("%s · %s" % [Tr.s("После почты"), goal] if queued > 0 else goal))
	if plan["tie"] and not draw_enough:
		rows.append(_info(Tr.s("При равных очках решит бонус дела «%s», если у соперника останется прежнее дело и бонус.") % focus[lane]))
	if night and (int(added[0]) > 0 or int(added[1]) > 0):
		rows.append(_info(Tr.s("До рассвета рыбак и продавец спят.")))
	elif not night:
		if int(added[0]) > 0:
			if live_rods.is_empty():
				rows.append(_rivalry_route(places))
			else:
				rows.append(_rivalry_rod_row(live_rods[0], Tr.s("Дождись улова рыбака: ручная ловля не в зачёт.")))
		if int(added[1]) > 0:
			rows.append(_fair_shop_route(stall, shop_ready, shop_open) if shop_owned else _hint(HINT_STALL))
		elif paper_plan and shop_open and not shop_ready and int(cash[1]) < Fair.INCOME_CAP:
			# Теоретическая цель могла выбрать пруд. Показываем, чего не хватает и на своём прилавке.
			rows.append(_fair_shop_route(stall, false, true))
	if int(added[2]) > 0:
		var mail_tip: String = Tr.s("Новые посылки оплатят не в эту смену.")
		if mail_ready:
			rows.append(_row(IDs.I.MAIL_PAD, Tr.s("Ракета"), mail_tip, Mark.INFO, "", pad.cell))
		else:
			rows.append(_info(mail_tip))
	return rows


static func _fair_finances(me: Dictionary, focus: Array) -> Array:
	var rows: Array = []
	var cash: Array = me["cash"]
	var scored: Dictionary = Fair.tally(cash, me["focus"])
	var status: String = Tr.s("Сегодня") if me["ready"] else Tr.s("Разминка до рассвета")
	rows.append(_info(Tr.s("%s · пруд +%d, прилавок +%d, почта +%d, зарплаты −%d. Остаток: %s.") %
			[status, cash[0], cash[1], cash[2], cash[3], _signed_fish(int(scored["net"]))]))
	if not me["ready"]:
		return rows
	# Смену уже доиграли и загрузили снова (FairFirst): прогноз и советы «до обгона» обещали бы не то.
	if me.has("first_run"):
		rows.append(_info(Tr.s("Эта смена уже была сыграна. В счёт пойдёт первый итог: %d очк. Сегодня можно спокойно строить.") % me["first_run"]))
		return rows
	rows.append(_info(Tr.s("Прогноз: %d очк. · в зачёт %d из %d рыбок до зарплат · бонус +%d.") %
			[scored["score"], scored["counted"], scored["gross"], scored["bonus"]]))
	# Ни разу не сработала — молчим: что это такое, говорит правило внизу раздела.
	var runs: int = Fair.light_runs(cash)
	if int(scored["light"]) > 0:
		rows.append(_info(Tr.s("Двор работает сам · автоматика +%d очка.") % scored["light"]))
	elif Fair.light_points(cash) > 0:
		rows.append(_info(Tr.s("Двор работает сам, но +%d очка дадут, только если смена выйдет в плюс.") % Fair.LIGHT_POINTS))
	elif runs > 0:
		rows.append(_info(Tr.s("Автоматика сработала %d из %d. Ещё раз — и +%d очка.") % [runs, Fair.LIGHT_NEED, Fair.LIGHT_POINTS]))
	var more: int = int(scored["more"])
	if more > 0:
		rows.append(_info(Tr.s("Для бонуса: ещё %d по делу «%s» при тех же зарплатах.") % [more, focus[me["focus"]]]))
	elif more < 0:
		rows.append(_info(Tr.s("Для бонуса нужно покрыть зарплаты. Проверь другие дела или расходы.")))
	return rows


## Проба при тех же местных доходах и зарплатах, но почта — только из рейса в пути.
static func _fair_focus_rows(me: Dictionary, opponent: Dictionary, names: Array, pad: MailPad) -> Array:
	var next: int = me["next"]
	var rows: Array = [_info(Tr.s("Сегодня — %s. Завтра — %s.") % [names[me["focus"]], names[next]])]
	var cash: Array = me["cash"]
	var has_pad: bool = pad != null and pad.why != MailPad.Why.SPARE and pad.why != MailPad.Why.NOBODY
	var arrival: Vector2i = me.get("mail_return", Vector2i.ZERO) if has_pad else Vector2i.ZERO
	# Пятое число (Fair.light_runs): схемы завтра сработают так же.
	var trial_cash: Array = [cash[0], cash[1], arrival.y, cash[3], Fair.light_runs(cash)]
	var show_trial: bool = me["ready"] and (
			int(cash[0]) > 0 or int(cash[1]) > 0 or int(cash[2]) > 0 or arrival.x > 0)
	var another_round: bool = me["phase"] == Fair.Phase.READY or (
			me["phase"] == Fair.Phase.PLAY and int(me["rounds"]) + 1 < Fair.WINDOW)
	var compare_rival: bool = show_trial and another_round and int(opponent.get("count", 0)) > 0
	if show_trial:
		rows.append(_info(Tr.s("Проба: тот же доход пруда и прилавка, те же зарплаты.")))
		if arrival.x > 0:
			rows.append(_info(Tr.s("Рейс на рассвете: %s; сейчас влезет %d.") % [FishPail.fishes(arrival.x), arrival.y]))
			if arrival.y < arrival.x:
				rows.append(_row(IDs.I.MAIL_PAD, Tr.s("Ракета"), Tr.s("Освободи почтовый ящик до рассвета."),
						Mark.INFO, "", pad.cell))
		elif has_pad or int(cash[2]) > 0:
			rows.append(_info(Tr.s("Почта в пробе: нет подтверждённого рейса.")))
	if compare_rival:
		rows.append(_info(Tr.s("Для пробы берём прошлые очки и бонус соперника.")))
	# Бонус даёт только выбранное дело. Рыбки сегодня идут с другого, а на завтра выбрано дело без выручки
	# на бонус — говорим прямо: проба у каждого дела это показывает, но новичок её не сравнивает (зонд
	# вражды по сети, #1516: гость с одним прилавком так и не взял бонус).
	if show_trial and int(cash[next]) < Fair.FOCUS_MIN:
		var best: int = -1
		for lane in 3:
			if int(cash[lane]) >= Fair.FOCUS_MIN and (best < 0 or int(cash[lane]) > int(cash[best])):
				best = lane
		if best >= 0:
			rows.append(_info(Tr.s("Бонус +%d даёт только выбранное дело, а сегодня рыбки идут с дела «%s» — выбери его на завтра.")
					% [Fair.FOCUS_POINTS, names[best]]))
	var outcomes := [Tr.s("Поражение"), Tr.s("Ничья"), Tr.s("Победа")]
	var icons := [IDs.I.WORK_ROD, IDs.I.STALL, IDs.I.MAIL_PAD]
	for lane in 3:
		var selected: bool = lane == next
		var detail: String = Tr.s("Выбрано на завтра") if selected else Tr.s("Выбрать на завтра")
		if show_trial:
			var tally: Dictionary = Fair.tally(trial_cash, lane)
			var score: int = tally["score"]
			var bonus: int = tally["bonus"]
			detail = "%s · %s" % [detail, Tr.s("%d очк. · бонус +%d") % [score, bonus]]
			if compare_rival:
				var outcome: int = Fair.compare(score, opponent["last"], lane if bonus > 0 else 3, opponent["last_focus"])
				detail = "%s · %s" % [detail, outcomes[outcome + 1]]
		var row: Dictionary = _row(icons[lane], names[lane], detail, Mark.OK if selected else Mark.INFO)
		if not selected:
			row["action"] = {"act": Fair.Act.FOCUS, "target": lane}
		rows.append(row)
	return rows


static func _fair_raid_option(me: Dictionary, mode: int) -> Dictionary:
	if mode != Fair.RaidMode.SAFE and Fair.raid_bound(me):   # сам ходил — запрет через рассвет
		return _info(Tr.s("Налёты разрешены. Ты ходил в налёт — запретить их можно через рассвет."))
	match mode:
		Fair.RaidMode.QUEUED:
			return _action(Tr.s("Отменить"), Tr.s("Налёты включатся после сыгранного рассвета."), Fair.Act.RAID_MODE, 0)
		Fair.RaidMode.ON:
			return _action(Tr.s("Запретить налёты"),
					Tr.s("Запрет действует сразу и не завершает вражду. Оплаченный сторож защищает копилку."),
					Fair.Act.RAID_MODE, 0)
	return _action(Tr.s("Разрешить налёты"),
			Tr.s("Сейчас выключены. По согласию обеих сторон: до %d рыбок ночью, пока хозяина нет.") % Fair.RAID_MAX,
			Fair.Act.RAID_MODE, 1)


## Таблица созвездия (NeighborFair.realm_rows): по строке на мир — «Космосклон — Аня 27, Боря 21».
## Таблица приходит с хоста: кривое пропускается, миров не больше Links.MAX_NEIGHBORS.
static func realm_lines(me: Dictionary) -> Array:
	var out: Array = []
	var realm = me.get("realm", [])
	if not (realm is Array):
		return out
	for world in realm:
		if not (world is Dictionary) or not (world.get("world") is String) or not (world.get("rows") is Array) \
				or out.size() >= Links.MAX_NEIGHBORS:
			continue
		var parts: PackedStringArray = []
		for row in world["rows"]:
			if row is Array and (row as Array).size() == 3 and row[0] is String and row[1] is int and parts.size() < Fair.REALM_TOP:
				parts.append("%s %d" % [String(row[0]).left(Fair.REALM_NICK), int(row[1])])
		if not parts.is_empty():
			out.append("%s — %s" % [String(world["world"]).left(40), ", ".join(parts)])
	return out


## Сколько соперник приносит за смену и сколько ты — у кнопок «Вызвать» и «Принять». Без этого
## вызов Снежка в первый же день, без своего хозяйства, был проигрышем наверняка: 0 очков против
## 15–18 за смену (прогон ярмарки, #1516, декабрь 2026). Пусто, пока у соперника нет сыгранной смены.
static func _challenge_odds(rival: Dictionary, me: Dictionary) -> String:
	if rival.is_empty() or int(rival.get("count", 0)) == 0:
		return ""
	var history: Array = me["history"]
	if history.is_empty():
		return Tr.s("%s: %d очк. за смену, у тебя смен ещё не было") % [rival["name"], rival["score"]]
	return Tr.s("%s: %d очк. за смену, у тебя %d") % [rival["name"], rival["score"], Fair.rating(history)]


## Сосед намного слабее двора игрока: вражда с ним — тренировка без флажка (NeighborFair.drill_with).
## Одна строка у «Вызвать» и у «Принять»: игрок знает, на что идёт, до вызова.
const DRILL_AHEAD: String = "%s намного слабее. Такая вражда — тренировка: флажка за неё нет."   # i18n: таблица


## Соперник сейчас сильнее: по среднему за смены у него больше, чем у тебя.
static func _rival_stronger(rival: Dictionary, me: Dictionary) -> bool:
	if rival.is_empty() or int(rival.get("count", 0)) == 0:
		return false
	return int(rival["score"]) > Fair.rating(me["history"])


static func _fair_section(me: Dictionary, ranks: Array[Dictionary], places: Array, stall: Stall, pad: MailPad) -> Dictionary:
	# «Почта» — дело ярмарки: без контекста строка общая с домом «Почта» из дневника лагеря (Lore), и
	# дело называлось «Post Office», «Kantor Pos» рядом с «mail +2», «pos +2» в соседних строках.
	var focus: Array = [Tr.s("Пруд"), Tr.s("Прилавок"), Tr.s("Почта", "farm_mail")]
	var cash: Array = me["cash"]
	var rows: Array = _fair_finances(me, focus)
	var target: int = me["target"]
	var phase: int = me["phase"]
	var opponent: Dictionary = {}
	for r in ranks:
		if int(r["id"]) == target:
			opponent = r
			break
	var again: bool = me.has("first_run")
	var round_hint: Array = [] if again else _fair_round_hint(me, opponent, focus, places, stall, pad)
	if me["ready"] and round_hint.is_empty() and not again:
		var rank_hint: String = _fair_rank_hint(me, ranks, focus, stall, pad)
		if rank_hint != "":
			rows.append(_info(rank_hint))
	if Net.is_online():
		var raid_mode: int = me.get("raid_mode", Fair.RaidMode.SAFE)
		rows.append(_fair_raid_option(me, raid_mode))
		if raid_mode == Fair.RaidMode.ON:
			rows.append(_info(Tr.s("Для налёта нужна своя копилка со свободным местом.")))
			# Ловушка (NeighborFair._spring): заряд у копилки теперь защита, а не только хлопок.
			rows.append(_info(Tr.s("Защитит и ловушка — схема «Охрана двора» в тетради схем: волна срывает налёт до рассвета.")))
			rows.append(_info(Tr.s("Красный луч на копилке — замок: налётчик унесёт одну рыбку, а не три.")))
	if int(me.get("taken", 0)) > 0:
		rows.append(_info(Tr.s("Последний налёт · день %d · %s · из копилки унесено %d.") % [me["raid_day"], me["raider"], me["taken"]]))
	if String(me.get("trapped", "")) != "":
		rows.append(_info(Tr.s("Ловушка сработала · день %d · %s · налёт сорван.") % [int(me.get("trap_day", 0)), me["trapped"]]))
	if me.get("raid_rest", false):
		rows.append(_info(Tr.s("Передышка после налёта: копилки под защитой до конца полной смены.")))
	var rival: String = opponent.get("name", "")
	var last_focus: int = opponent.get("last_focus", 3)
	# Ночные дела — лазутчик, вылазка, значки — бывают только с соседом-ботом.
	var night_feud: bool = phase == Fair.Phase.PLAY and target <= Fair.MERCHANT and WorldPack.night_danger() > 0.0
	if phase != Fair.Phase.FREE:
		if phase == Fair.Phase.OFFER:
			# Сосед вызывает сам (NeighborFair._bot_calls): кто зовёт и реванш ли это.
			if me.get("called", false):
				var call: String = Tr.s("Реванш! %s снова вызывает тебя на вражду.") if int(me.get("beat", 0)) == target \
						else Tr.s("%s вызывает тебя на вражду.")
				rows.append(_info(call % rival))
			# Решать с числами перед глазами: кто сколько приносит за смену.
			var odds: String = _challenge_odds(opponent, me)
			if odds != "":
				rows.append(_info(odds))
			if _rival_stronger(opponent, me):
				rows.append(_info(Tr.s("Пока соперник сильнее. Можно отказаться или сначала подтянуть своё хозяйство.")))
			if me.get("drill", false):
				rows.append(_info(Tr.s(DRILL_AHEAD) % rival))
			rows.append(_action(Tr.s("Принять"), Tr.s("Соперник — %s, вражда с рассвета") % rival, Fair.Act.ACCEPT, target))
		elif phase == Fair.Phase.SENT:
			rows.append(_info(Tr.s("Ждём ответ до рассвета · %s") % rival))
		elif phase == Fair.Phase.READY:
			rows.append(_info(Tr.s("Вражда · %s · раунд начнётся на рассвете") % rival))
		else:
			rows.append(_info(Tr.s("Вражда · %s · победы %d–%d · сыграно %d/3") % [rival, me["wins"], me["losses"], me["rounds"]]))
			# Победы равны — при последнем раунде вражду решит сумма очков (NeighborFair.by_sum_wins).
			if int(me["wins"]) == int(me["losses"]) and int(me["rounds"]) > 0 and me.get("sum") is Array and Fair.BY_SUM:
				rows.append(_info(Tr.s("При равных победах вражду решит сумма очков: сейчас %d–%d.")
						% [int(me["sum"][0]), int(me["sum"][1])]))
			rows.append_array(round_hint)
			if night_feud:
				rows.append_array(_night_rows(me))
		if phase >= Fair.Phase.READY and me.get("drill", false):
			rows.append(_info(Tr.s("Это тренировка: соперник намного слабее, флажка за неё нет.")))
		if last_focus != 3:
			rows.append(_info(Tr.s("Последнее успешное дело соперника — %s.") % focus[last_focus]))
		var peace_label: String = Tr.s("Помириться") if phase >= Fair.Phase.READY else Tr.s("Отменить")
		if phase == Fair.Phase.OFFER and (target > Fair.MERCHANT or me.get("called", false)):
			peace_label = Tr.s("Отклонить")
		# Не впереди после сыгранного раунда: мир — это сдача (NeighborFair.forfeits): сказать до нажатия.
		if Fair.forfeits(me):
			peace_label = Tr.s("Сдаться")
			rows.append(_info(Tr.s("Ты не впереди. Сдаться — значит отдать флажок сопернику. Можно ещё отыграться.")))
		rows.append(_action(peace_label, rival, Fair.Act.PEACE, target))
	elif int(me["result"]) != Fair.Result.NONE:
		# «Мир» — итог вражды: без контекста строка общая со вкладкой журнала «Мир», и после «Помириться»
		# журнал писал «World · wins 1–0», «Mundo · …», «Dunia · …».
		var results := ["", Tr.s("Победа"), Tr.s("Поражение"), Tr.s("Ничья"), Tr.s("Мир", "fair_result")]
		var result: int = me["result"]
		if result in [Fair.Result.WON, Fair.Result.LOST] and int(me["wins"]) == int(me["losses"]) and me.get("sum") is Array:
			rows.append(_info(Tr.s("%s · победы %d–%d · сумма очков %d–%d") % [results[result], me["wins"], me["losses"],
					int(me["sum"][0]), int(me["sum"][1])]))
		else:
			rows.append(_info(Tr.s("%s · победы %d–%d") % [results[result], me["wins"], me["losses"]]))
	for line in Fair.Heist.Marks.lines(me, night_feud):
		rows.append(_info(line))
	rows.append_array(_fair_focus_rows(me, opponent, focus, pad))
	if int(me["focus"]) == 0 and int(cash[0]) < Fair.INCOME_CAP \
			and (round_hint.is_empty() or int(opponent.get("count", 0)) == 0):
		rows.append(_rivalry_route(places))
	if phase < Fair.Phase.READY and not me["traded"]:
		rows.append(_action(Tr.s("Обменять"), Tr.s("2 пшеницы на яблоко у ярмарки · раз за смену"), Fair.Act.TRADE))
	# Общие правила — тем, кто ещё выбирает. Вражда идёт — журнал и так длинный, а на телефоне вдвое.
	var feud: bool = phase == Fair.Phase.PLAY
	if not feud:
		rows.append(_info(Tr.s("Вражда до двух побед или трёх смен. Сравниваем очки каждой смены. На время вражды обмен закрыт. Приз — флажок.")))
	if phase != Fair.Phase.FREE:
		rows.append(_info(Tr.s("Если очки равны и оба получили бонус, пруд побеждает прилавок, прилавок — почту, а почта — пруд.")))
	for r in ranks:
		var id: int = r["id"]
		var detail: String = Tr.s("Разминка") if int(r["count"]) == 0 else Tr.s("%d очк. · %d/3 · последняя %d") % [r["score"], r["count"], r["last"]]
		if int(r["place"]) > 0:
			detail = Tr.s("Место %d · %s") % [r["place"], detail]
		# Рекорд двора — в своей строке таблицы: лучший средний счёт за три смены.
		if r["self"] and int(me.get("best", 0)) > 0:
			detail = Tr.s("%s · рекорд %d") % [detail, me["best"]]
		var nick: String = r["name"]
		if id == Fair.ANGLER:
			# Подпись по шагу роста Снежка (FairYards.fisher_level): пруд больше, почта, световая схема.
			nick += [Tr.s(" (бот, рыбак)"), Tr.s(" (бот, рыбак, пруд больше)"),
					Tr.s(" (бот, рыбак, почта)"), Tr.s(" (бот, рыбак, почта, свет)")][Game.fair.sites.fisher_level()]
		elif id == Fair.MERCHANT:
			# И по шагу роста Ириски (FairYards.shop_level): сад, пекарня.
			nick += [Tr.s(" (бот, торговля)"), Tr.s(" (бот, торговля, сад больше)"),
					Tr.s(" (бот, торговля, пекарня)")][Game.fair.sites.shop_level()]
		elif r["away"]:
			nick += Tr.s(" (нет в сети)")
		var cell: Vector2i = Game.fair.sites.lots.get(id, r["bank"])
		if cell.x >= 0:
			var route := _row(-1, nick, detail, Mark.INFO, "", cell)
			route["fresh"] = true
			route["where"] = where_text(Game.local_player, cell)
			rows.append(route)
			if r["away"]:
				rows.append(_action(Tr.s("Налёт"), Tr.s("Ночью у копилки котика %s · 7 с · вражда") % r["name"], Fair.Act.RAID, id))
		else:
			rows.append(_info("%s · %s" % [nick, detail]))
		if not r["self"] and not r["away"] and not r["busy"] and phase == Fair.Phase.FREE and not me["invited"]:
			var odds: String = _challenge_odds(r, me)
			# Сосед намного слабее — вражда с ним будет тренировкой (NeighborFair.drill_with): сказать до вызова.
			if id <= Fair.MERCHANT and Fair.drill_with(me["history"], int(r.get("count", 0)), int(r.get("best", 0))):
				rows.append(_info(Tr.s(DRILL_AHEAD) % String(r["name"])))
			rows.append(_action(Tr.s("Вызвать"), odds if odds != "" else String(r["name"]), Fair.Act.INVITE, id))
	var realm: Array = realm_lines(me)
	if not realm.is_empty():
		rows.append(_info(Tr.s("Лучшие дворы ярмарки в других мирах:")))
		for line in realm:
			rows.append(_info(line))
	if feud:
		return {"title": Tr.s("ЯРМАРКА"), "note": Tr.s("Флажки · %d") % me["flags"], "rows": rows}
	rows.append(_info(Tr.s("Место — по среднему за три смены. С каждого дела в зачёт идут до %d рыбок. После зарплат каждая из них даёт %d очка. Бонус выбранного дела: +%d за выручку от %d рыбок при положительном зачёте.") %
			[Fair.INCOME_CAP, Fair.POINTS_PER_FISH, Fair.FOCUS_POINTS, Fair.FOCUS_MIN]))
	rows.append(_info(Tr.s("Автоматика: +%d очка за смену в плюсе, если датчик «ЯЩИК» или «ПУСТО» сам сменил приказ котику или заводной котик по лучу довёз груз — всего %d раза.") %
			[Fair.LIGHT_POINTS, Fair.LIGHT_NEED]))
	return {"title": Tr.s("ЯРМАРКА"), "note": Tr.s("Флажки · %d") % me["flags"], "rows": rows}


## Ночные дела вражды с соседом-ботом: счёт обеих сторон и по одному совету на защиту и на вылазку —
## следующий, когда прошлый уже освоен.
static func _night_rows(me: Dictionary) -> Array:
	var rows: Array = []
	var marks: int = int(me.get("marks", 0))
	var spies: Variant = me.get("spies")
	if spies is Array and spies.size() == 2:
		rows.append(_info(Tr.s("Лазутчики соседа · поймано %d · ушло с рыбкой %d.") % [int(spies[0]), int(spies[1])]))
	var guard: String = "Ночью сосед шлёт лазутчика к копилке. Коснись его — и сосед откупится. Красный луч на копилке его не пустит."   # i18n: таблица
	if marks & Fair.Heist.Marks.LIGHT:
		guard = "Лазутчика поймает и заводной котик на ходу: схема «Заводной сторож» — в тетради схем."   # i18n: таблица
	elif marks & Fair.Heist.Marks.CATCH:
		guard = "А захлопнешь замок, пока он возится у копилки, — поймаешь! Схема «Световой капкан» — в тетради схем."   # i18n: таблица
	rows.append(_info(Tr.s(guard)))
	var heists: Variant = me.get("heists")
	var won: bool = marks & (Fair.Heist.Marks.TOY | Fair.Heist.Marks.PAWS) != 0
	if heists is Array and heists.size() == 2:
		won = won or int(heists[0]) > 0
		rows.append(_info(Tr.s("Твои вылазки · удалось %d · попался %d.") % [int(heists[0]), int(heists[1])]))
	rows.append(_info(Tr.s("К соседу можно послать и заводного котика: схема «Заводной лазутчик» — в тетради схем.") if won
			else Tr.s("А ты ночью сходи к копилке соседа и снимай рыбок, пока красный замок погас. По разу на тёмную паузу — и рыбки твои.")))
	rows.append(_info(Tr.s("Крючков на замке соседа — %d, рыбок за вылазку — %d. Удача прибавляет, тревога убавляет.")
			% [Fair.Heist.hooks(me), Fair.Heist.prize(me)]))
	return rows


## Один и тот же вид строк для личного зачёта и рейтинга хозяйств.
static func _rivalry_ranks(trial: FarmRivalry) -> Array[Dictionary]:
	if trial.result.is_empty():
		return []
	var entries: Array[Dictionary] = [{"id": 0, "name": Tr.s("Ты"), "score": trial.result["score"], "self": true}]
	if trial.practice.enabled:
		if trial.practice_result.is_empty():
			return []
		entries.append({"id": 1, "name": Tr.s("Снежок"), "score": trial.practice_result["score"], "self": false})
	elif trial.target > 0:
		entries.append({"id": 1, "name": Tr.s("Рекорд"), "score": trial.target, "self": false})
	return FarmRivalry.ranked(entries)


## Проба ярмарки появляется только в журнале, не заменяет карточку текущей цели.
static func _rivalry_trial(places: Array) -> Dictionary:
	var trial: FarmRivalry = Game.rivalry
	var rows: Array = []
	var score: Dictionary = trial.result
	if trial.day < 0:
		rows.append(_info(Tr.s("Замер начнётся на рассвете.")))
	elif score.is_empty():
		rows.append(_info(Tr.s("Замер: %d из %d полных смен.") % [trial.samples.size(), FarmRivalry.WINDOW]))
		if not trial.samples.is_empty():
			var last: Dictionary = trial.samples.back()
			rows.append(_info(Tr.s("Прошлая смена: рыбок %d, зарплата %d, рабочих клеток %d.") \
					% [last["fish"], last["pay"], (last["cells"] as Dictionary).size()]))
	else:
		var points: int = int(score["score"])
		if trial.practice.enabled:
			rows.append(_info(Tr.s("Твой двор: %d очк.") % points))
		elif points == 0 and trial.target == 0:
			rows.append(_info(Tr.s("Пока нет очков.")))
		elif trial.target == 0:
			rows.append(_info(Tr.s("Первый результат: %d очк.") % points))
		elif points > trial.target:
			rows.append(_info(Tr.s("Новый рекорд: %d очк. Было %d.") % [points, trial.target]))
		elif points == trial.target:
			rows.append(_info(Tr.s("Ничья с рекордом — оба на первом месте.")))
		else:
			rows.append(_info(Tr.s("До рекорда: %d очк.") % (trial.target - points)))
	if trial.day >= 0:
		var estimate: Dictionary = trial.next_flow()
		if not estimate.is_empty():
			rows.append(_rivalry_forecast(estimate))
	rows.append(_rivalry_route(places))
	if trial.day >= 0:
		rows.append(_info(Tr.s("Сегодня: улов %d, зарплата рыбаков %d.") % [trial.received, trial.fishing_pay]))
	if not score.is_empty():
		rows.append(_info(Tr.s("Поток: %d очк. · рыбок за смену после зарплат: %d") % [score["flow"], score["net"]]))
		rows.append(_info(Tr.s("Покрытие: %d кл. · %d очк.") % [score["area"], score["coverage"]]))
		rows.append(_info(Tr.s("Рыбак: %d из %d смен с уловом · %d очк.") % [score["ran"], FarmRivalry.WINDOW, score["chain"]]))
	if trial.best > 0 and (score.is_empty() or trial.practice.enabled):
		rows.append(_info(Tr.s("Личный рекорд: %d очк.") % trial.best))
	if trial.old_best > 0:
		rows.append(_info(Tr.s("Рекорд по старым правилам: %d очк. (вне зачёта).") % trial.old_best))
	return {"title": Tr.s("ПРОБА ЯРМАРКИ: ПРУД"), "note": Tr.s("за три смены"), "rows": rows}


static func _rivalry_practice(trial: FarmRivalry) -> Dictionary:
	var rows: Array = []
	var rival: Dictionary = trial.practice_result
	if not trial.practice.measuring:
		rows.append(_info(Tr.s("Общий замер начнётся на рассвете.")))
	elif rival.is_empty():
		rows.append(_info(Tr.s("Общий замер: %d из %d полных смен.") % [trial.practice.samples.size(), FarmRivalry.WINDOW]))
	elif not trial.result.is_empty():
		var gap: int = int(rival["score"]) - int(trial.result["score"])
		if gap > 0:
			rows.append(_info(Tr.s("При таком счёте до обгона Снежка: %d очк.") % (gap + 1)))
		elif gap < 0:
			rows.append(_info(Tr.s("Ты впереди Снежка на %d очк.") % -gap))
		elif int(rival["score"]) > 0:
			rows.append(_info(Tr.s("Ничья со Снежком: одно место на двоих.")))
		else:
			rows.append(_info(Tr.s("Пока нет очков.")))
		rows.append(_info(Tr.s("Снежок: поток %d · покрытие %d · рыбак %d очк.") % [rival["flow"], rival["coverage"], rival["chain"]]))
	rows.append(_info(Tr.s("У Снежка учебный пруд и свой рыбак. Считаем те же смены; ссоры не меняют зачёт.")))
	return {"title": Tr.s("УЧЕБНЫЙ СОСЕД: СНЕЖОК"), "note": "", "rows": rows}


static func _rivalry_forecast(estimate: Dictionary) -> Dictionary:
	var points: int = int(estimate["points"])
	var extra: int = int(estimate["extra"])
	if extra > 0:
		var fish: String = Tr.shown(FishPail.fishes_word(extra))
		return _info(Tr.s("Прогноз потока: %d очк. Для прибавки — ещё %s от работников при тех же зарплатах.") % [points, fish])
	if bool(estimate["at_cap"]):
		return _info(Tr.s("Поток у потолка: %d очк. За новый улов по-прежнему платят.") % points)
	return _info(Tr.s("Прогноз потока: %d очк. Больший улов сейчас не поднимет счёт: важны три смены.") % points)


## Баланс только двух подтверждённых источников. Обычная книга по-прежнему считает весь двор.
static func _rivalry_budget(trial: FarmRivalry, wages: int) -> Dictionary:
	var rows: Array = []
	var today: Dictionary = trial.yard_now(wages)
	var yesterday: Dictionary = trial.yard_last()
	if not today.is_empty():
		rows.append(_info(Tr.s("Сегодня: %s") % _rivalry_balance_text(today)))
	if not yesterday.is_empty():
		rows.append(_info(Tr.s("Вчера: %s") % _rivalry_balance_text(yesterday)))
	if not trial.has_badge(FarmRivalry.BADGE_YARD_SURPLUS):
		var shifts: int = trial.yard_shifts()
		if shifts > 0:
			rows.append(_info(Tr.s("Пруд и сад вместе: %d из %d смен с прибылью.") % [shifts, FarmRivalry.YARD_BADGE_SHIFTS]))
	return {} if rows.is_empty() else {"title": Tr.s("РЫБКИ: ПРУД И САД"),
			"note": Tr.s("только автоматика"), "rows": rows}


static func _rivalry_balance_text(balance: Dictionary) -> String:
	return Tr.s("пруд %d, сад %d, зарплаты двора %d. После зарплат: %s.") \
			% [balance["pond"], balance["garden"], balance["wages"], _signed_fish(int(balance["left"]))]


static func _signed_fish(amount: int) -> String:
	return "+%d" % amount if amount > 0 else str(amount).replace("-", "−")


static func _rivalry_badges(trial: FarmRivalry, stall: Stall, places: Array) -> Dictionary:
	var rows: Array = [
		_badge_row(trial, FarmRivalry.BADGE_FIRST_CATCH, Tr.s("Котик-рыбак — первый улов работника")),
		_badge_row(trial, FarmRivalry.BADGE_SELF_FUNDED, Tr.s("Пруд кормит двор — три смены с прибылью")),
		_badge_row(trial, FarmRivalry.BADGE_WORKING_AREA, Tr.s("Связанный двор — %d рабочих клеток") % FarmRivalry.BADGE_AREA_CELLS),
		_badge_row(trial, FarmRivalry.BADGE_GARDEN_MARKET, Tr.s("Сад кормит лавку — котики собрали и продали урожай в двух сменах")),
		_badge_row(trial, FarmRivalry.BADGE_YARD_SURPLUS, Tr.s("Пруд и сад вместе — две прибыльные смены с уловом и продажей")),
	]
	if stall != null:
		_market_rows(rows, trial, stall, places)
	return {"title": Tr.s("ЗНАЧКИ ДВОРА"), "note": "", "rows": rows}


static func _market_rows(rows: Array, trial: FarmRivalry, stall: Stall, places: Array) -> void:
	var earned: bool = trial.has_badge(FarmRivalry.BADGE_GARDEN_MARKET)
	if not earned:
		rows.append(_info(Tr.s("Сад → прилавок: подтверждено смен %d из %d.") \
				% [trial.market_shifts(), FarmRivalry.MARKET_BADGE_SHIFTS]))
	var sales: int = int(trial.market_today.get("sales", 0))
	if sales > 0:
		rows.append(_info(Tr.s("Сегодня из сада продано заказов: %d. Выручка до зарплат: %d рыбок.") \
				% [sales, int(trial.market_today.get("fish", 0))]))
	if int(trial.market_today.get("outside", 0)) > 0:
		rows.append(_info(Tr.s("Заказ оплачен, но не весь урожай подтверждён. Ручной запас держи подальше от прилавка.")))
	if not earned and sales == 0:
		rows.append(_row(IDs.I.STALL, Tr.s("К прилавку"), _market_advice(stall, places), Mark.INFO, "", stall.cell))


## Эта подсказка смотрит на настоящую раскладку, но не меняет заказы, ходки или обычные зовы.
static func _market_advice(stall: Stall, places: Array) -> String:
	var found_basket: bool = false
	var nearby: Array[WorkBasket] = []
	for place in places:
		if place is WorkBasket:
			found_basket = true
			if _cell_span(place.cell, stall.cell) <= Balance.WORK_CHEST_CELLS * 2:
				nearby.append(place)
	if not found_basket:
		return Tr.s("Поставь корзину у плодовых деревьев недалеко от прилавка.")
	if nearby.is_empty():
		return Tr.s("Корзина слишком далеко. Поставь её ближе к прилавку.")
	# Один просмотр сундуков со стороны прилавка. Сундуки с замочком уже исключены;
	# расстояние до корзины проверяем по тому же квадрату, что и Workplace.chests_near.
	var boxes: Array = Workplace.chests_near(stall.cell).filter(
			func(chest: Chest) -> bool: return chest.stores_garden_crop(stall.owner_uid))
	var shared_box: bool = false
	var linked: Array[WorkBasket] = []
	for basket in nearby:
		if not boxes.any(func(chest: Chest) -> bool: return _cell_span(basket.cell, chest.cell) <= Balance.WORK_CHEST_CELLS):
			continue
		shared_box = true
		if basket.linked_pail() != null:
			linked.append(basket)
	if not shared_box:
		return Tr.s("Корзине и прилавку нужен один твой сундук без замочка.")
	if linked.is_empty() or FishPail.zone_of(stall.cell, stall.owner_uid) == null:
		return Tr.s("Корзина и прилавок должны быть в зоне копилки.")
	for place in places:
		var w: Workplace = place
		if w.worker <= 0 or not w.joins_pool() or w._destroyed \
				or _cell_span(w.cell, stall.cell) > Balance.WORKER_SWITCH_CELLS:
			continue
		if linked.any(func(basket: WorkBasket) -> bool: return _cell_span(w.cell, basket.cell) <= Balance.WORKER_SWITCH_CELLS):
			return Tr.s("Один котик может и собирать, и продавать. Загляни в заказы прилавка.")
	return Tr.s("Нужен рабочий котик рядом с корзиной и прилавком.")


static func _cell_span(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


static func _badge_row(trial: FarmRivalry, mark: int, description: String) -> Dictionary:
	var shown: String = Tr.s("Получено: %s") % description if trial.has_badge(mark) else Tr.s("Ещё можно открыть: %s") % description
	return _info(shown)


static func _rivalry_route(places: Array) -> Dictionary:
	var rods: Array[WorkRod] = []
	var staffed: Array[WorkRod] = []
	var connected: Dictionary = {}
	var fishers: Dictionary = {}
	for place in places:
		var rod: WorkRod = place as WorkRod
		if rod == null:
			continue
		rods.append(rod)
		if rod.worker <= 0:
			continue
		staffed.append(rod)
		if rod.fish_cap > 0 and rod.water != Vector2i.ZERO:
			connected[rod.cell] = rod.linked_pail() != null
			if connected[rod.cell] and rod.pond_anchor.x >= 0:
				var anchor: Vector2i = rod.pond_anchor
				fishers[anchor] = int(fishers.get(anchor, 0)) + 1
	# Заброшенная удочка без работника не должна заслонять причину простоя на рабочей.
	var relevant: Array[WorkRod] = staffed if not staffed.is_empty() else rods
	if relevant.is_empty():
		# Адский край: ни воды, ни дождя (Fair.pond_world) — пруда не налить, к удочке не зовём.
		if not Fair.pond_world():
			return _info(Tr.s("Воды здесь нет — пруд не налить. Начни с прилавка или почты."))
		return _info(Tr.s("Начни с удочки у пруда и копилки рядом."))
	var tuning: Dictionary = {}
	for rod in relevant:
		var has_bank: bool = bool(connected.get(rod.cell, false)) if rod.worker > 0 else rod.linked_pail() != null
		var advice: String = ""
		if rod.water == Vector2i.ZERO or rod.fish_cap <= 0:
			advice = Tr.s("Поставь удочку у пруда.")
		elif not has_bank:
			advice = Tr.s("Поставь копилку ближе или открой проход.")
		elif rod.worker > 0 and rod.paid_day != Game.day_number and rod.why == Workplace.Why.NO_PAY \
				and not rod.pay_ready():
			advice = Tr.s("Положи рыбок в копилку на смену.")
		elif rod.worker > 0 and FishPail.room_of(rod.owner_uid) <= 0:
			# Копилки полны — рыбаку некуда сдать улов. Днём удочка говорит это сама (Why.CHEST_FULL), а
			# вечером и ночью рыбак спит, и совет откатывался на «подкорми рыбу» при полном пруде — как раз
			# когда игрок читает итог смены с нулём очков (зонд ярмарки, декабрь 2026). Дорога — к копилке:
			# рыбок забирают там.
			var bank: FishPail = rod.linked_pail()
			return _row(IDs.I.FISH_PAIL, Tr.s("Копилка"), Tr.s("Освободи место в копилке для улова."), Mark.INFO, "",
					bank.cell if bank != null else rod.cell)
		elif rod.fish_n == 0:
			advice = Tr.s("Пруд пуст. Подойди к удочке и выпусти двух рыбок из копилки.")
		elif rod.worker <= 0 and Workers.pool_size(rod) == 0:
			advice = Tr.s("Расколдуй котика, чтобы он рыбачил сам.")
		elif rod.fish_n < Balance.FISH_MIN:
			advice = Tr.s("Рыба уже подкормлена. Дай ей подрасти.") if rod.fed \
					else Tr.s("Рыбы мало. Дай ей подрасти или подкорми у удочки.")
		if advice != "":
			return _rivalry_rod_row(rod, advice)
		if tuning.is_empty() and int(fishers.get(rod.pond_anchor, 0)) > 1:
			tuning = _rivalry_rod_row(rod, Tr.s("Рыбаки делят один запас. Попробуй отдельный пруд для второго."))
	if not tuning.is_empty():
		return tuning
	var first: WorkRod = relevant[0]
	if Game.rivalry.practice.enabled and first.fish_cap < FarmRivalry.PondPractice.capacity():
		return _rivalry_rod_row(first, Tr.s("Попробуй пруд побольше: вместимость вырастет сразу, а запас рыбок — через несколько смен."))
	var tip: String = Tr.s("Пруд уже подкормлен. Для расширения попробуй отдельный пруд.") if first.fed \
			else Tr.s("Подкорми рыбу у удочки или попробуй отдельный пруд.")
	return _rivalry_rod_row(first, tip)


static func _rivalry_rod_row(rod: WorkRod, advice: String) -> Dictionary:
	return _row(IDs.I.WORK_ROD, Tr.s("К удочке"), advice, Mark.INFO, "", rod.cell)


static func _workers(places: Array, hired: int, limit: int) -> Dictionary:
	var rows: Array = []
	for m in places:
		var w: Workplace = m
		var icon: int = int(KIND_ITEMS.get(w.kind, IDs.I.WORK_BASKET))
		if w.worker <= 0:
			# Работники сами ходят туда, где есть дело: свободному месту нужен не новый
			# котик-ниндзя, а чтобы кто-то из своих освободился. Сторожевому посту — свой сторож.
			var pooled: bool = w.joins_pool() and Workers.pool_size(w) > 0
			var alone: bool = Workers.come_alone()   # мир без ниндзя: котик придёт на рассвете
			var who: String = Tr.s("работник придёт сам") if pooled \
					else (Tr.s("котик придёт на рассвете") if alone else Tr.s("ждёт котика-ниндзя"))
			var free: String = Tr.s("место свободно: %s") % who
			# Чего месту не хватает уже сейчас: сундука, деревьев, цели впереди. Без «?» —
			# пока работника нет, ничего не стоит, — но видно заранее.
			var miss: String = w.lacks()
			if w is WorkRod:
				# Герой рыбачит и без копилки: её просит только работник.
				free = Tr.s("свободна: рыбачь своими лапами — или %s") % (who if pooled or alone else Tr.s("расколдуй котика-ниндзя"))
				if miss != "":
					free = Tr.s("рыбачь своими лапами; чтобы рыбачил работник — %s") % miss
			elif w.told_stop():
				free = Tr.s("%s; а пока — %s") % [Tr.s("свободно"), miss]
			elif miss != "" and pooled and w.setup_problem() == "":
				# Всё на месте, кроме копилки: место вне зон, и работники сюда не пойдут, пока
				# хозяин не поставит копилку рядом. Это затор — «?».
				rows.append(_row(icon, Tr.cap(w.place_name()), Tr.s("%s: поставь копилку ближе или открой к ней проход") % miss,
						Mark.ASK, "", w.cell))
				continue
			elif miss != "":
				free = Tr.s("%s; а пока — %s") % [Tr.s("свободно") if pooled else who, miss]
			elif w is WorkBench and not (w as WorkBench).queue.is_empty():
				var bench: WorkBench = w
				# Очередь образцов — через запятую: «стекло, зеркало».
				var names: PackedStringArray = PackedStringArray()
				for id in bench.queue:
					names.append(Tr.lower(Tr.s(DB.item_name(id))))
				var made: String = ", ".join(names)
				if pooled and bench.missing != IDs.I.NONE:
					# Мастер ушёл туда, где есть дело, а верстак стоит: припасов нет. Это затор, и
					# снять его может хозяин — «?» остаётся, стоит кто-то у верстака или нет.
					# Раньше значок гас, едва работник уходил, и доска то звала хозяина, то
					# писала «заторов нет» (плейтест башни, декабрь 2026).
					rows.append(_row(icon, Tr.cap(w.place_name()), Tr.s("образец — %s: не хватает — %s") % [made,
							Tr.lower(Tr.s(DB.item_name(bench.missing)))], Mark.ASK, "", w.cell))
					continue
				free = Tr.s("образец — %s; %s") % [made, Tr.s("заказ выполнен") if bench.order_done() else who]
			rows.append(_row(icon, Tr.cap(w.place_name()), free, Mark.IDLE, "", w.cell))
			continue
		# Дело идёт, а толку мало (роща мала, сад под топором) — совет в той же строке, без «?».
		var doing: String = w.state_text()
		var tip: String = Tr.shown(w.advice())
		if tip != "":
			doing = "%s. %s" % [doing, Tr.cap(tip)]
		var row: Dictionary = _row(icon, "%s · %s" % [w.tag_name(), w.place_name()], doing, work_mark(w),
				work_num(w), w.cell)
		# Класть некуда — затор мигает: дозрел плод — зов, плодов нет — тишина. Звенит он раз в день.
		row["daily"] = w.state == Workplace.St.IDLE and w.why == Workplace.Why.CHEST_FULL
		rows.append(row)
	if rows.is_empty():
		rows.append(_hint(HINT_GUESTS if Workers.come_alone() else HINT_WORKERS))
	var school: Dictionary = _school(places)
	if not school.is_empty():
		rows.append(school)
	var feast: Dictionary = YardFeast.board_row(places)
	if not feast.is_empty():
		rows.append(feast)
	return {"title": Tr.s("РАБОТНИКИ"), "note": Tr.s("%d из %d") % [hired, limit], "rows": rows}


## Работников больше, чем дел: двое и больше простояли почти всю смену, а лишнее продать некому — есть
## прилавок, но нет почты. В партии ребёнка 24.12.2026 пять корзин стояли 60–80 % дня при полном ящике, а
## в рюкзаке лежало сто с лишним плодов. "" — совета нет.
const SPARE_IDLE: int = 60
const SPARE_HANDS: int = 2


static func _spare_hands(places: Array, stall: Stall, pad: MailPad) -> String:
	if stall == null or pad != null:
		return ""
	var idle: int = places.filter(func(w) -> bool: return (w as Workplace).idle_share() >= SPARE_IDLE).size()
	if idle < SPARE_HANDS:
		return ""
	return Tr.s("Работников без дела: %d — прилавок столько не продаёт. Поставь почтовую площадку: ракета увезёт лишнее за рыбки.") % idle


## Учёба работника (Workers.teach): строка-кнопка «научить», когда рыбок в копилках хватает и на
## неё, и на рассвет; нет — сколько не хватает. {} — учить некого или копилок ещё нет.
static func _school(places: Array) -> Dictionary:
	var w: Workplace = Workers.pupil(places)
	if w == null:
		return {}
	var pails: int = FishPail.of_owner(w.owner_uid).size()
	if pails == 0:
		return {}
	var price: int = Workers.school_price(w)
	var need: int = price + Workers.wages(w.owner_uid)
	var have: int = FishPail.treasury(w.owner_uid)
	var stars: String = "★".repeat(w.skill + 1)
	if have < need:
		# TRANSLATORS: «Учёба: Лапка → ★★»: работник и звёзды, которые он получит
		var name: String = Tr.s("Учёба: %s → %s") % [w.worker_name(), stars]
		if pails * Balance.PAIL_CAP < need:
			return _row(-1, name, Tr.s("нужно рыбок: %d — поставь ещё одну копилку") % need, Mark.INFO)
		return _row(-1, name, Tr.s("рыбок в копилках: %d из %d — вместе с зарплатой на рассвете") % [have, need], Mark.INFO)
	var gain: String = Tr.s("мастер: ночью под белым лучом — даром") if w.skill + 1 == Balance.WORKER_SKILL_PRICE.size() \
			else Tr.s("ходка быстрее на %d %%") % roundi(Balance.WORKER_SKILL_SPEED * 100.0 * float(w.skill + 1))
	var row: Dictionary = _row(-1, Tr.s("Научить: %s → %s") % [w.worker_name(), stars],
			Tr.s("%d %s из копилок · %s") % [price, Tr.n(price, ["рыбка", "рыбки", "рыбок"]), gain], Mark.INFO)
	row["action"] = {"teach": Workers.school_arg(w)}
	return row


## Число строки работника: сколько сделал за смену и доля простоя (Workplace.idle_share,
## ADR-007, этап 0, #1285) — «за смену 12 · без дела 40 %». Раньше доска писала «заторов
## нет», а работник стоял без дела 79 % смены (ADR-007, § 1).
static func work_num(w: Workplace) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var count: String = w.count_text()
	if count != "":
		parts.append(count)
	var idle: int = w.idle_share()
	if idle >= 0:
		parts.append(Tr.s("без дела %d %%") % idle)
	return " · ".join(parts)


## Склад (#1292, ADR-007, этап 4: «сколько чего во всей сети»): что лежит во всех сундуках
## хозяина, больше — выше (Farm.stock_of). Строка — вещь, сколько всего и в скольких сундуках;
## тап ведёт к сундуку, где её больше всего. Клиенту склад шлёт хост вместе с книгой рыбок:
## строки свежие (fresh) и не бледнеют.
static func _stock(hero) -> Dictionary:
	var stock: Dictionary = Farm.stock_view(hero)
	var rows: Array = []
	for r in stock.get("rows", []):
		var id: int = int(r[0])
		var n: int = int(r[2])
		var c: Vector2i = r[3]
		var row: Dictionary = _row(id, Tr.s(DB.item_name(id)), Tr.s("в %d %s") % [n, Tr.n(n, ["сундуке", "сундуках", "сундуках"])],
				Mark.INFO, str(int(r[1])), c)
		row["place"] = _chest_place(c)
		row["fresh"] = true
		rows.append(row)
	return {"title": Tr.s("СКЛАД"), "note": Tr.s("сундуков: %d") % int(stock.get("chests", 0)), "rows": rows}


## Как назвать сундук в клетке c для дороги к нему: ящик заказа, ящик червя или сундук.
static func _chest_place(c: Vector2i) -> String:
	var m = World.machines.get(c)
	if m is OrderBox:
		return Tr.s(DB.item_name(IDs.I.ORDER_BOX))
	if m is RequestBox:
		return Tr.s(DB.item_name(IDs.I.REQUEST_BOX))
	return Tr.s(DB.item_name(IDs.I.CHEST))


## Ящики заказа героя (OrderBox): строка на каждую заказанную вещь — сколько лежит из скольких.
## Набрано — зелёный огонёк; не хватает — серая рамка: это дело работников рядом, лапа хозяина
## не нужна. Что лежит в ящике, клиент знает из записи сети.
static func _orders(boxes: Array) -> Dictionary:
	var rows: Array = []
	var total: int = 0
	var met: int = 0
	for m in boxes:
		var box: OrderBox = m
		if box.order_count() == 0:
			rows.append(_row(IDs.I.ORDER_BOX, Tr.s("Ящик заказа"), Tr.s(HINT_ORDERS), Mark.IDLE, "", box.cell))
			continue
		for k in OrderBox.ROWS:
			var id: int = box.want_id[k]
			if id == IDs.I.NONE:
				continue
			var lying: int = box.have(id)
			var want: int = box.want_n[k]
			# Строку дописал сам ящик (ADR-007, этап 3): это припас для мастера рядом, а не заказ хозяина,
			# — в «набрано N из M» она не идёт.
			var auto: bool = box.auto_at(k)
			if not auto:
				total += 1
				if lying >= want:
					met += 1
			var title: String = (Tr.s("%s для мастера") % Tr.s(DB.item_name(id))) if auto else Tr.s(DB.item_name(id))
			var item_row: Dictionary = _row(id, title, Tr.s("заказ набран") if lying >= want
					else Tr.s("не хватает %d — %s") % [want - lying, order_chain(box, id)],
					Mark.OK if lying >= want else Mark.IDLE, Tr.s("%d из %d") % [lying, want], box.cell)
			item_row["place"] = Tr.s("Ящик заказа")
			rows.append(item_row)
	return {"title": Tr.s("ЗАКАЗЫ"), "note": (Tr.s("набрано %d из %d") % [met, total]) if total > 0 else "", "rows": rows}


## Звено цепочки заказа, на котором встало (#1295, ADR-007, этап 4: «цепочка заказа с узким
## местом»): кто рядом с ящиком box принесёт вещь id и что ему мешает. Раньше строка говорила
## одно: «несут и делают работники рядом». Сначала — самое узкое место: нехватка припаса у
## мастера, потом место без работника, потом «никто не делает», потом — «делает». Читает только
## то, что клиент знает из записей сети построек (образец и нехватка верстака, работник места).
static func order_chain(box: OrderBox, id: int) -> String:
	return Tr.shown(String(_order_step(box, id)[1]))


## Почему заказ id в ящик box пока никто не несёт и сам собой не понесёт: слово или Tr.pack для
## окна ящика ("" — несут, делают или работник сейчас придёт сам). Окно обещало «работники рядом
## несут и делают» и тогда, когда рядом никого нет (игра ребёнка 21.12.2026: корзина в 14 клетках
## от ящика, ящик поставлен и снят четыре раза).
static func order_trouble(box: OrderBox, id: int) -> String:
	if box == null or not is_instance_valid(box) or id == IDs.I.NONE or _fills_itself(box, id):
		return ""
	var step: Array = _order_step(box, id)
	if int(step[0]) >= STEP_GOING:
		return ""
	var carrier: WorkCarrier = box.carrier
	var staffed: bool = carrier != null and carrier.linked_pail() != null and Workers.pool_size(carrier) > 0
	# Места ждут работника, а он у хозяина есть и ходит туда, где есть дело, — придёт сам. Но к
	# ящику без товара в сундуках он не придёт: нести нечего.
	if int(step[0]) == STEP_HANDS and staffed:
		if String(step[1]) == Tr.word("ящику нужен работник") and Net.is_authority() and not _zone_has(carrier, id):
			return Tr.word("в сундуках хозяйства этого нет")
		return ""
	return String(step[1])


## Постройка у ящика кладёт вещь id сама, без работника: пресс — панели, спорогрядка — волокно,
## печка — выпечку.
static func _fills_itself(box: OrderBox, id: int) -> bool:
	var near: int = Balance.WORK_CHEST_CELLS
	for dy in range(-near, near + 1):
		for dx in range(-near, near + 1):
			var m = World.machines.get(box.cell + Vector2i(dx, dy))
			if m == null or not is_instance_valid(m):
				continue
			if m is Press and id == IDs.I.PANEL and m.out_cell() == box.cell:
				return true
			if m is SporeBed and id == IDs.I.SPORE_FIBER and m.cell + m.out_dir() == box.cell:
				return true
			if m is Oven and Oven.BAKES.has(id):
				return true
	return false


## Звенья цепочки заказа, от самого узкого места: мастеру не хватает припаса, месту — работника,
## сделать или принести некому, дело идёт.
const STEP_SUPPLY: int = 0
const STEP_HANDS: int = 1
const STEP_NOBODY: int = 2
const STEP_GOING: int = 3
## Место, что делает заказанное, ищем не дальше стольких клеток от ящика: «корзина далеко».
const FAR_MAKER: int = 40


## Самое узкое звено заказа id: [звено (STEP_*), слово или Tr.pack].
static func _order_step(box: OrderBox, id: int) -> Array:
	var best: Array = [99, ""]
	var near: int = Balance.WORK_CHEST_CELLS
	var reach: int = Balance.CART_REACH
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var m = World.machines.get(box.cell + Vector2i(dx, dy))
			if m == null or not is_instance_valid(m) or not (m is Workplace):
				continue
			var close: bool = absi(dx) <= near and absi(dy) <= near
			var w: Workplace = m
			var step: Array = []
			if m is WorkBench and close and (m as WorkBench).makes(id):
				var bench: WorkBench = m
				if bench.missing != IDs.I.NONE:
					step = [STEP_SUPPLY, Tr.pack("мастеру не хватает: %s", [Tr.word(DB.item_name(bench.missing), true)])]
				else:
					step = [STEP_HANDS, Tr.word("верстаку нужен работник")] if w.worker <= 0 else [STEP_GOING, Tr.word("делает мастер")]
			elif m is WorkCart and (m as WorkCart).target() == box and (m as WorkCart).source() != null \
					and ((m as WorkCart).only == IDs.I.NONE or (m as WorkCart).only == id):
				step = [STEP_HANDS, Tr.word("тележке нужен работник")] if w.worker <= 0 else [STEP_GOING, Tr.word("везёт тележка")]
			elif m is WorkLumber and close and id == IDs.I.LOG:
				step = [STEP_HANDS, Tr.word("лесорубу нужен работник")] if w.worker <= 0 else [STEP_GOING, Tr.word("рубит лесоруб")]
			elif m is WorkBasket and close and _basket_bears(w, id):
				step = [STEP_HANDS, Tr.word("корзине нужен работник")] if w.worker <= 0 else [STEP_GOING, Tr.word("собирает корзина")]
			if not step.is_empty() and int(step[0]) < int(best[0]):
				best = step
	if int(best[0]) >= STEP_NOBODY and World.cableway != null:
		var s: Vector2i = World.cableway.station_near(box.cell)
		if s.x >= 0 and Cableway.order_boxes_at(s).has(box):
			best = [STEP_GOING, Tr.word("везёт гондола")]
	if int(best[0]) >= STEP_NOBODY:
		for n in box.get_tree().get_nodes_in_group(ClockworkConsole.GROUP) if box.is_inside_tree() else []:
			var con: ClockworkConsole = n as ClockworkConsole
			if con != null and not con.is_queued_for_deletion() and con.hauls_to(box):
				best = [STEP_GOING, Tr.word("везёт заводной котик")]
				break
	if int(best[0]) != 99:
		return best
	# Рядом никто не делает — несёт работник при ящике из сундуков зоны копилки (носильщик, ADR-007,
	# этап 2). На доске он — «ящик заказа», как в разделе работников.
	var carrier: WorkCarrier = box.carrier
	if carrier != null:
		carrier.follow_box()
		if carrier.told_stop():
			return [STEP_NOBODY, Tr.word("красный луч — стой")]
		var idle: bool = carrier.state == Workplace.St.IDLE and carrier.why == Workplace.Why.NOTHING
		if carrier.worker > 0 and not idle:
			return [STEP_GOING, Tr.word("несут из сундуков хозяйства")]
		var far: Workplace = _far_maker(box, id)
		if far != null and not _zone_has(carrier, id):
			var dc: Vector2i = (far.cell - box.cell).abs()
			var n: int = maxi(dc.x, dc.y)
			return [STEP_NOBODY, Tr.pack("%s далеко (%d %s, а надо до %d)", [Tr.word(far.place_key()), n,
					Tr.plural(n, ["клетка", "клетки", "клеток"]), near])]
		if carrier.worker > 0:
			return [STEP_NOBODY, Tr.word("в сундуках хозяйства этого нет")]
		return [STEP_HANDS, Tr.word("ящику нужен работник")]
	return [STEP_NOBODY, Tr.word("рядом никто не делает и не везёт")]


## Есть ли вещь id в сундуках, откуда носильщик берёт для ящика. Что лежит в закрытых сундуках,
## клиент не знает — для него «нет».
static func _zone_has(carrier: WorkCarrier, id: int) -> bool:
	var pail: FishPail = carrier.linked_pail()
	if pail == null or not Net.is_authority():
		return false
	for src in carrier.sources(pail):
		if Stall.chest_count(src, id) > 0:
			return true
	return false


## Ближнее место хозяина ящика, которое делает или собирает вещь id, но до ящика не достаёт: оно
## дальше WORK_CHEST_CELLS клеток. null — такого нет, или носильщик принесёт сам: у места есть свой
## сундук, и он в одной зоне копилки с ящиком.
static func _far_maker(box: OrderBox, id: int) -> Workplace:
	var pail: FishPail = box.carrier.linked_pail()
	var zone: Dictionary = pail.zone() if pail != null else {}
	var best: Workplace = null
	var best_d: int = FAR_MAKER + 1
	for m in Workers.places():
		var w: Workplace = m
		if w.owner_uid != box.owner_uid or not _makes(w, id):
			continue
		for ch in Workplace.chests_near(w.cell):
			if not (ch is OrderBox) and zone.has((ch as Chest).cell):
				return null
		var dc: Vector2i = (w.cell - box.cell).abs()
		var d: int = maxi(dc.x, dc.y)
		if d < best_d:
			best_d = d
			best = w
	return best


## Делает или собирает ли место w вещь id: образец верстака, плод у корзины, брёвна у пенька.
static func _makes(w: Workplace, id: int) -> bool:
	if w is WorkBench:
		return (w as WorkBench).makes(id)
	if w is WorkLumber:
		return id == IDs.I.LOG
	return w is WorkBasket and _basket_bears(w, id)


## Растёт ли в досягаемости корзины w (BASKET_REACH) растение, чей плод — вещь id.
static func _basket_bears(w: Workplace, id: int) -> bool:
	for i in World.plants.size():
		var pl = World.plants[i]
		if not is_instance_valid(pl):
			continue
		var dc: Vector2i = World.world_to_cell(pl.global_position) - w.cell
		if absi(dc.x) <= Balance.BASKET_REACH and absi(dc.y) <= Balance.BASKET_REACH \
				and int(Game._plant_info(i)["item"]) == id:
			return true
	return false


## Гондолы линий канатки, у станций которых стоит ящик заказа героя (orders): они возят ему
## груз (docs/workers.md, «Грузовая гондола»). Каждая — один раз, по порядку канатки.
static func _cabins_of(orders: Array) -> Array:
	var out: Array = []
	var cw: Cableway = World.cableway
	if cw == null or orders.is_empty():
		return out
	for c in cw.cabins:
		var cab: Dictionary = c
		var serves: bool = false
		for s in cw.line_of(cab["a"]):
			for b in Cableway.order_boxes_at(s):
				if orders.has(b):
					serves = true
					break
			if serves:
				break
		if serves:
			out.append(cab)
	return out


## Ждёт ли хоть один ящик заказа на линии гондолы cab ещё вещей (чей угодно: гондола возит всем).
static func _line_wants(cw: Cableway, cab: Dictionary) -> bool:
	for s in cw.line_of(cab["a"]):
		for b in Cableway.order_boxes_at(s):
			var box: OrderBox = b
			for k in OrderBox.ROWS:
				var id: int = box.want_id[k]
				if id != IDs.I.NONE and box.wants(id) > 0:
					return true
	return false


## Гондолы, что возят герою заказанное (#1276): везёт — что и сколько, зелёный огонёк; стоит
## без луча, а груз или заказ ждёт, — что сделать; ходит пустой — на станциях нет заказанного;
## заказы набраны — возить нечего. Зовов раздел не даёт: чего не хватает, говорит раздел
## «ЗАКАЗЫ», а гондолу без луча зовут к опоре нарочно. Место строки — опора, у которой гондола
## стоит или к которой едет: дорога по тапу (HUD.lead_to_row).
static func _gondolas(cabins: Array) -> Dictionary:
	var rows: Array = []
	var cw: Cableway = World.cableway
	for c in cabins:
		var cab: Dictionary = c
		var n: int = Cableway.cargo_count(cab)
		var stop: Vector2i = cw.cabin_stop(cab)
		var moving: bool = int(cab["st"]) != Cableway.ST_STOP
		var powered: bool = cw.powered(cab)
		# Едет — к какой опоре, стоит — у какой: туда и дорога по тапу.
		var at: Vector2i = (cab.get("goal", cab["b"]) as Vector2i) if moving else stop
		if at.x < 0:
			at = cab["a"]
		var text: String = ""
		var mark: int = Mark.OK
		if n > 0 and (moving or powered):
			text = Tr.s("везёт: %s") % Cableway.cargo_text(cab)
		elif n > 0:
			text = Tr.s("стоит с грузом без луча: позови её к опоре или включи автоматику лучом")
			mark = Mark.IDLE
		elif not _line_wants(cw, cab):
			text = Tr.s("заказы набраны — возить нечего")
			mark = Mark.IDLE
		elif moving or powered:
			text = Tr.s("ходит по линии: на станциях нет заказанного")
			mark = Mark.IDLE
		else:
			text = Tr.s("стоит без луча: позови её к опоре или включи автоматику лучом")
			mark = Mark.IDLE
		rows.append(_row(IDs.I.GONDOLA, Tr.s(DB.item_name(IDs.I.GONDOLA)), text, mark,
				Tr.s("%d из %d") % [n, Balance.CABIN_CARGO] if n > 0 else "", at))
	return {"title": Tr.s("ГОНДОЛЫ"), "note": "", "rows": rows}


## Значок работника: спит, ждёт зарплату или сундук («?»), нечего нести (ждёт своего часа).
## У верстака «нечего» — это нехватка припасов в сундуке: её хозяин может исправить, значит «?».
## Ждёт рыбку, которая в копилке есть, — не «?»: он возьмёт её сам через пару секунд
## (Workplace.pay_ready). Раньше каждое утро доска на эти секунды звала хозяина.
static func work_mark(w: Workplace) -> int:
	match w.state:
		Workplace.St.SLEEP:
			return Mark.SLEEP
		Workplace.St.REST:
			return Mark.OK if w.pay_ready() else Mark.ASK
	if w.state == Workplace.St.WORK or w.why == Workplace.Why.NONE:
		return Mark.OK
	# Заказ выполнен — ждать нечего и делать ничего не надо; красный луч — так велел хозяин.
	if w.why == Workplace.Why.DONE or w.why == Workplace.Why.STOP:
		return Mark.IDLE
	return Mark.IDLE if w.why == Workplace.Why.NOTHING and not (w is WorkBench) else Mark.ASK


## Копилки героя — одна казна: «на сколько смен» у всех строк одно, по рыбкам во всех
## копилках. «?» — когда казны не хватает на смену: тогда рыбок просит каждая копилка (класть
## можно в любую). Копилок несколько — в заголовке раздела вся казна.
static func _pails(pails: Array, hired: int) -> Dictionary:
	var rows: Array = []
	var total: int = 0
	for m in pails:
		var p: FishPail = m
		total += p.fish
		var left: int = p.shifts_left(p.fish)
		var mark: int = Mark.OK
		if left < 0:
			mark = Mark.IDLE
		elif left == 0:
			mark = Mark.ASK
		var text: String = "%s, %s" % [FishPail.fishes(p.fish), p.lasts(p.fish)]
		var row: Dictionary = _row(IDs.I.FISH_PAIL, Tr.s("Копилка"), text, mark, Tr.s("%d из %d") % [p.fish, Balance.PAIL_CAP], p.cell)
		if left == 0:
			row["text"] = text + Tr.s(" — положи рыбки")
			row["why"] = "мало рыбок"   # i18n: нет — ключ зова, игрок его не видит
		rows.append(row)
	if rows.is_empty() and hired > 0:
		rows.append(_row(IDs.I.FISH_PAIL, Tr.s("Копилки нет"), Tr.s("работникам нечем платить: поставь копилку и положи рыбки"), Mark.ASK))
	var note: String = Tr.s("общая казна: %s") % FishPail.fishes(total) if pails.size() > 1 else ""
	return {"title": Tr.s("КОПИЛКИ"), "note": note, "rows": rows}


static func _stall(s: Stall) -> Dictionary:
	var rows: Array = []
	if s == null:
		rows.append(_hint(HINT_STALL))
		return {"title": Tr.s("ПРИЛАВОК"), "note": "", "rows": rows}
	# Кто ждёт: первым называем того, чьего заказа в сундуках рядом нет, — ему нужна лапа
	# хозяина («?»). Заказ лежит в сундуке — покупатель возьмёт сам или из лап продавца: это не
	# затор, и колокольчик о нём молчит. Есть ли товар, знает хост (Stall._refresh), клиенту
	# это приходит битом записи сети (Stall.NET_GOODS).
	var c: Dictionary = s.waiting()
	var lacks: bool = false
	for q in s.queue:
		var st: int = int(q["st"])
		if (st == Stall.Cs.WAIT or st == Stall.Cs.ARRIVE) and not bool(q.get("goods", false)):
			c = q
			lacks = true
			break
	var text: String = Tr.s("прилавок открыт: покупатель скоро придёт")
	var mark: int = Mark.OK
	if s.why == Stall.Why.SPARE or s.why == Stall.Why.NOBODY:
		text = Tr.s("закрыт: работает только первый твой прилавок")
		mark = Mark.IDLE
	elif not c.is_empty():
		text = Tr.s("%s просит: %s") % [Farm.customer_name(int(c["who"])), Farm.order_text(int(c["id"]), int(c["n"]))]
		if lacks:
			mark = Mark.ASK
		else:
			text += Tr.s(" — берёт из сундука")
	elif s.why == Stall.Why.NIGHT:
		text = Tr.s("прилавок спит до утра")
		mark = Mark.SLEEP
	elif s.why == Stall.Why.DONE:
		text = Tr.s("на сегодня все пришли")
	elif s.why == Stall.Why.FAR:
		text = Tr.s("прилавок закрыт: ты далеко, покупатели подождут")
		mark = Mark.IDLE
	elif s.why == Stall.Why.CLOSED:
		text = Tr.s("прилавок закрыт: красный луч")
		mark = Mark.IDLE
	elif s.waits_owner:
		# Товара оставшихся покупателей в сундуках нет: без хозяина у прилавка они не приходят.
		var rest: String = Farm.rest_text(s.owner_uid)
		text = Tr.s("ждут тебя у прилавка: %s") % rest if rest != "" else Tr.s("ждут тебя у прилавка: их товара в сундуках нет")
		mark = Mark.IDLE
	elif not s.has_chest:
		text = Tr.s("поставь рядом сундук с товаром — будут брать сами")
		mark = Mark.ASK
	var place: String = Tr.s(DB.item_name(IDs.I.STALL))
	var buyers: Dictionary = _row(IDs.I.STALL, Tr.s("Покупатели"), text, mark,
			Tr.s("%d из %d") % [s.came, s.plan_size] if s.plan_size > 0 else "", s.cell)
	buyers["place"] = place
	rows.append(buyers)
	if not s.forecast.is_empty():
		var next: Dictionary = _row(int(s.forecast[0]), Tr.s("Завтра спросят"), Farm.names_text(s.forecast), Mark.INFO, "", s.cell)
		next["place"] = place
		rows.append(next)
	var series: String = Farm.mult_text(s.streak, s.seller_active())
	return {"title": Tr.s("ПРИЛАВОК"), "note": (Tr.s("серия %d, рыбок %s") % [s.streak, series]) if series != "" else "", "rows": rows}


static func _mail(pad: MailPad) -> Dictionary:
	var rows: Array = []
	if pad == null:
		rows.append(_hint(HINT_MAIL))
		return {"title": Tr.s("ПОЧТА"), "note": "", "rows": rows}
	var ready: int = 0
	for o in pad.orders:
		if (int(o[4]) & MailPad.OF_READY) != 0:
			ready += 1
	var text: String = Tr.s("ждёт посылок: положи заказанное в сундук рядом")
	var mark: int = Mark.IDLE
	if pad.why == MailPad.Why.SPARE or pad.why == MailPad.Why.NOBODY:
		text = Tr.s("закрыта: работает только первая твоя площадка")
	elif pad.why == MailPad.Why.NO_CHEST:
		text = Tr.s("поставь рядом сундук для посылок")
		mark = Mark.ASK
	elif pad.away:
		text = Tr.s("в пути: вернётся на рассвете с рыбками и письмом")
		mark = Mark.OK
	elif pad.till >= Balance.MAIL_TILL:
		text = Tr.s("ящик полон: забери рыбок или освободи копилку")
		mark = Mark.ASK
	elif ready > 0:
		text = Tr.s("улетит на рассвете: готово заказов %d из %d") % [ready, pad.orders.size()]
		mark = Mark.OK
	rows.append(_row(IDs.I.MAIL_PAD, Tr.s("Ракета"), text, mark, "", pad.cell))
	if pad.till > 0:
		var till: Dictionary = _row(IDs.I.FISH_PAIL, Tr.s("Почтовый ящик"),
				Tr.s("%s: забери или поставь копилку рядом") % FishPail.fishes(pad.till),
				Mark.ASK, "", pad.cell)
		till["why"] = "рыбки ждут"   # i18n: нет — ключ зова
		rows.append(till)
	for o in pad.orders:
		var flags: int = int(o[4])
		var is_ready: bool = (flags & MailPad.OF_READY) != 0
		var pay: String = FishPail.fishes(int(o[3]))
		if (flags & MailPad.OF_UP) != 0:
			pay += " ▲"
		elif (flags & MailPad.OF_DOWN) != 0:
			pay += " ▼"
		# Обмен (#1078): часть платы — излишком соседа того мира.
		if o.size() >= 8:
			pay += " + %s × %d" % [Tr.s(DB.item_name(int(o[6]))), int(o[7])]
		var where: String = Tr.s("положи в сундук")
		if is_ready:
			where = Tr.s("уже в сундуке")
		elif (flags & MailPad.OF_STOCK) != 0:
			# Без «?»: запас можно держать подальше от ракеты нарочно, чтобы она его не продала.
			where = Tr.s("есть в сундуках хозяйства: донеси к ракете")
		# Заказ угля не готов: ракете нужен ещё свой уголь на старт (MailPad.info_lines).
		if int(o[1]) == IDs.I.COAL and not is_ready:
			where = Tr.s("%s (и ещё %d угля на старт)") % [where, Balance.MAIL_FUEL]
		# Кому: край — по имени; мир созвездия — по названию (у клиента имени мира нет — «другому миру»).
		var to: String = Mail.to_text(String(o[0]))
		if to == "":
			to = Tr.s("Другому миру") if String(o[0]) == Mail.WORLD else Tr.s("Другому краю")
		else:
			to = Tr.s(to)   # имя края в дательном падеже — таблица Mail.TO, переводит доска
		# Подпись строки — с заглавной: по-английски имя края идёт без предлога («the Mountains»).
		to = Tr.cap(to)
		var parcel: Dictionary = _row(int(o[1]), to, "%s × %d — %s" % [Tr.s(DB.item_name(int(o[1]))),
				int(o[2]), where], Mark.OK if is_ready else Mark.IDLE, pay, pad.cell)
		parcel["place"] = Tr.s("Ракета")
		rows.append(parcel)
	return {"title": Tr.s("ПОЧТА"), "note": "", "rows": rows}


## Книга товаров (Farm.book_view, #1371): что прилавок уже продавал и куда возила почта. У строки
## — значки рядком ("strip": [[предмет или край, Book], …]; рисует журнал): строка прилавка —
## все товары края (продан, ещё нет, откроется со звездой), «продано N из M» и чего ещё не
## продавал — это и есть следующая цель на экране; строка почты — края: кто уже получил посылку,
## кто ждёт первую. Раздела нет, пока нет ни прилавка, ни почты; строки прилавка у клиента нет,
## пока книга не пришла с хоста. Значок строки — «сведения»: зовов книга не даёт.
static func _book(hero, stall: Stall, pad: MailPad) -> Dictionary:
	var rows: Array = []
	if stall != null or pad != null:
		var book: Dictionary = Farm.book_view(hero)
		var goods: Array = book.get("goods", [])
		if stall != null and not goods.is_empty():
			rows.append(_book_stall(stall, goods))
		if pad != null:
			rows.append(_book_mail(pad, book.get("mail", [])))
	return {"title": Tr.s("КНИГА ТОВАРОВ"), "note": "", "rows": rows}


## Строка прилавка книги товаров: goods — [[предмет, со звезды, скольким продан], …].
static func _book_stall(s: Stall, goods: Array) -> Dictionary:
	var stars: int = Farm.stars(s.hearts)
	var strip: Array = []
	var sold: int = 0
	var open: Array = []
	var next_star: int = 0
	for g in goods:
		var id: int = int(g[0])
		if int(g[2]) > 0:
			sold += 1
			strip.append([id, Book.DONE])
		elif int(g[1]) <= stars:
			open.append(id)
			strip.append([id, Book.OPEN])
		else:
			strip.append([id, Book.LOCKED])
			if next_star == 0 or int(g[1]) < next_star:
				next_star = int(g[1])
	var text: String = Tr.s("продано всё, что спрашивают в этом краю")
	if not open.is_empty():
		text = Tr.s("ещё не продано: %s — положи в сундук у прилавка, за ними придут") % _book_list(_item_names(open))
	elif next_star > 0:
		var next: Array = []
		for g in goods:
			if int(g[2]) == 0 and int(g[1]) == next_star:
				next.append(int(g[0]))
		text = Tr.s("всё, что спрашивают сейчас, уже продано; следующая звезда откроет: %s") % _book_list(_item_names(next))
	var row: Dictionary = _row(int(open[0]) if not open.is_empty() else IDs.I.STALL, Tr.s(DB.item_name(IDs.I.STALL)), text,
			Mark.INFO, Tr.s("%d из %d") % [sold, goods.size()], s.cell)
	row["place"] = Tr.s(DB.item_name(IDs.I.STALL))
	row["strip"] = strip
	return row


## Строка почты книги товаров: sent — края, куда улетала хоть одна посылка. Свой край заказов
## не шлёт (Mail.make_orders) — его в строке нет.
static func _book_mail(pad: MailPad, sent: Array) -> Dictionary:
	var strip: Array = []
	var wait: PackedStringArray = PackedStringArray()
	var all: int = 0
	for b in Biomes.ORDER:
		if b == World.biome:
			continue
		all += 1
		if sent.has(b):
			strip.append([b, Book.DONE])
		else:
			strip.append([b, Book.OPEN])
			wait.append(Tr.s(Biomes.name_of(b)))
	var text: String = Tr.s("посылку получил каждый край") if wait.is_empty() \
			else Tr.s("ещё ждут первую посылку: %s") % _book_list(wait)
	var row: Dictionary = _row(IDs.I.MAIL_PAD, Tr.s("Почта", "farm_mail"), text, Mark.INFO, Tr.s("%d из %d") % [all - wait.size(), all],
			pad.cell)
	row["place"] = Tr.s("Ракета")
	row["strip"] = strip
	return row


## Названия вещей ids на языке игрока.
static func _item_names(ids: Array) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for id in ids:
		out.append(Tr.s(DB.item_name(int(id))))
	return out


## «Стекло, Уголь и Фонарь»; больше BOOK_NAMES — «Стекло, Уголь, Фонарь и ещё 2» (один лишний
## называется по имени: «и ещё 1» длиннее самого имени).
static func _book_list(names: PackedStringArray) -> String:
	if names.size() > BOOK_NAMES + 1:
		return Tr.s("%s и ещё %d") % [", ".join(names.slice(0, BOOK_NAMES)), names.size() - BOOK_NAMES]
	if names.size() <= 1:
		return "".join(names)
	return ", ".join(names.slice(0, names.size() - 1)) + Tr.s(" и ") + names[names.size() - 1]


## Вода у удочек героя: запас рыбы. Две удочки на одном берегу — одна строка.
static func _waters(places: Array) -> Dictionary:
	var rows: Array = []
	var seen: Dictionary = {}
	var fishers: Dictionary = {}  # водоём → сколько рыбаков хозяина в нём ловит
	for m in places:
		if m is WorkRod and m.worker > 0:
			var at: String = _water_key(m)
			fishers[at] = int(fishers.get(at, 0)) + 1
	for m in places:
		if not (m is WorkRod):
			continue
		var r: WorkRod = m
		var key: String = _water_key(r)
		if seen.has(key):
			continue
		seen[key] = true
		var text: String = Fishery.stock_text(r.fish_n, r.fish_cap)
		var mark: int = Mark.OK
		var why: String = ""
		if r.water == Vector2i.ZERO:
			text = Tr.s("рядом нет воды: переставь удочку к берегу")
			mark = Mark.ASK
		elif r.fish_cap <= 0:
			text = Tr.s("мелко, рыбе негде жить: нужен водоём побольше")
			mark = Mark.ASK
		elif r.fish_n < 1:
			# Пустой пруд сам не оживает: прирост — доля от рыб, что в нём есть (Fishery.growth). Совет
			# «дай подрасти или покорми» отправлял ждать у воды, где ждать нечего (сохранение ребёнка,
			# 21.12.2026: рыбак у пустого пруда, рядом зов «?» с этим советом).
			text += Tr.s(": подойди к удочке и выпусти двух рыбок из копилки — расплодятся")
			mark = Mark.ASK
			why = "пруд пуст"   # i18n: нет — ключ зова
		elif float(r.fish_n) < Balance.FISH_MIN:
			text += Tr.s(": не клюёт — дай подрасти или покорми плодом")
			mark = Mark.ASK
			why = "не клюёт"   # i18n: нет — ключ зова
		elif r.fed:
			text += Tr.s(", подкормлена: растёт вдвое быстрее")
		else:
			text += _water_profit(r, int(fishers.get(key, 0)))
		var row: Dictionary = _row(IDs.I.WORK_ROD, Tr.s("Вода у удочки"), text, mark, "", r.cell)
		if why != "":
			row["why"] = why
		rows.append(row)
	return {"title": Tr.s("РЫБА"), "note": "", "rows": rows}


## Один ли это водоём у двух удочек. У хоста — по якорю водоёма; клиент якоря не знает: у него —
## одинаковый запас по соседству.
static func _water_key(r: WorkRod) -> String:
	if r.water != Vector2i.ZERO and r.pond_anchor.x >= 0:
		return str(r.pond_anchor)
	return "%d/%d/%d" % [r.fish_n, r.fish_cap, int(r.cell.x / 24)]


## Рыба есть, рыбак ловит, а двору ничего не остаётся — почему и что сделать ("" — всё хорошо).
## Рыбаков в воде — fishers. Не зов «?»: ловля идёт, это совет.
static func _water_profit(r: WorkRod, fishers: int) -> String:
	if fishers < 1:
		return ""
	if Fishery.spare_fisher(r.fish_cap, fishers):
		return Tr.s(": рыбаков здесь %d, а рыбы хватает на одного — остальным найди другое дело") % fishers
	var short: int = Fishery.buckets_short(r.fish_cap)
	if short <= 0:
		return ""
	if Fishery.is_puddle(Fishery.lake_index(r.cell + r.water)):
		return Tr.s(": лужа мала, почти весь улов уходит рыбаку за работу — переставь удочку к озеру")
	return Tr.s(": пруд мал, почти весь улов уходит рыбаку за работу — долей воды, вёдер: %d") % short


## Заводные котики героя (ClockworkConsole): идёт по ленте, прошёл её или встал. Встал на
## команде, которую не выполнить, — «?»: программа себя не чинит, её чинит автор. Пройденная
## лента — не затор: котик ждёт пуска. И пустой сундук — не затор: нести нечего, как тележке
## без груза; лента цела, а позовёт тот, кому котик носил, — червь проголодается. Строителю
## и землекопу помочь некому: кончились блоки в сундуке у пульта или он полон — котик зовёт,
## и строка говорит не «поправь ленту», а «загляни в сундук».
static func _consoles(consoles: Array) -> Dictionary:
	var rows: Array = []
	var running: int = 0
	for m in consoles:
		var c: ClockworkConsole = m
		var text: String = Tr.s("ждёт пуска: %s") % c.status_text()
		var mark: int = Mark.IDLE
		match c.state:
			ClockworkConsole.St.RUN:
				running += 1
				text = c.status_text()
				mark = Mark.OK
			ClockworkConsole.St.DONE:
				text = Tr.s("лента пройдена: ждёт пуска")
			ClockworkConsole.St.FAIL:
				if c.why == ClockworkConsole.Why.EMPTY or c.why == ClockworkConsole.Why.NO_SUCH:
					text = Tr.s("ждёт груз: %s") % ClockworkConsole.why_word(c.why)
				elif c.why == ClockworkConsole.Why.NO_BLOCK or c.why == ClockworkConsole.Why.FULL:
					# Лента цела, дело за сундуком у пульта: в нём кончились блоки или нет места
					# выкопанному. Нести туда некому, кроме хозяина, — поэтому котик зовёт.
					text = Tr.s("встал на команде %d — %s: загляни в сундук у пульта") % [c.cur + 1, ClockworkConsole.why_word(c.why)]
					mark = Mark.ASK
				else:
					text = Tr.s("встал на команде %d — %s: поправь ленту") % [c.cur + 1, ClockworkConsole.why_word(c.why)]
					mark = Mark.ASK
		rows.append(_row(IDs.I.CLOCKWORK, Tr.s("Заводной котик"), text, mark, "", c.cell))
	return {"title": Tr.s("ЗАВОДНЫЕ КОТИКИ"), "note": (Tr.s("идут: %d") % running) if running > 0 else "", "rows": rows}


## Помятое тенями (dented) зовёт, пока не починят. Причина зова та же, что у ростка.
static func _dented(broken: Array) -> Dictionary:
	var rows: Array = []
	for m in broken:
		var item: int = MachineBase.machine_item_id(String(m.kind))
		var row: Dictionary = _row(item, Tr.s(DB.item_name(item)), Tr.s("помяли тени: почини камнем"), Mark.ASK, "", m.cell)
		row["why"] = LightBud.WHY_DENT
		rows.append(row)
	return {"title": Tr.s("ПОСЛЕ НАЛЁТА"), "note": "", "rows": rows}


## Ростки света героя (LightBud, docs/light-flower.md): растёт, ждёт луч, помят или раскрылся. «?» —
## луч погас посреди роста, росток помял налёт и раскрывшийся цветок, к которому хозяин ещё не
## подходил. Росток, что ещё не видел луча, не зовёт: его только что посадили.
static func _buds(buds: Array) -> Dictionary:
	var rows: Array = []
	var open: int = 0
	for m in buds:
		var b: LightBud = m
		var said: Dictionary = b.board_row()
		var mark: int = Mark.IDLE
		if bool(said["ask"]):
			mark = Mark.ASK
		elif bool(said["ok"]):
			mark = Mark.OK
		if b.bloom != 0:
			open += 1
		var row: Dictionary = _row(LightBud.petal_of(b.bloom) if b.bloom != 0 else IDs.I.LIGHT_BUD,
				Tr.s("Цветок света") if b.bloom != 0 else Tr.s("Росток света"), String(said["text"]), mark, "", b.cell)
		if String(said["why"]) != "":
			row["why"] = String(said["why"])
		rows.append(row)
	return {"title": Tr.s("ЦВЕТЫ СВЕТА"), "note": (Tr.s("раскрылось: %d") % open) if open > 0 else "", "rows": rows}


static func _worms(burrows: Array) -> Dictionary:
	var rows: Array = []
	var living: int = 0
	for m in burrows:
		var b: WormBurrow = m
		if not b.has_worm:
			rows.append(_row(IDs.I.WORM_BURROW, Tr.s("Нора"), Tr.s("пуста: приручи червя лакомством или позови своего"), Mark.IDLE, "", b.cell))
			continue
		living += 1
		var text: String = Tr.s("дома, доволен")
		var mark: int = Mark.OK
		match b.state:
			WormBurrow.St.AWAY:
				text = Tr.s("в рейсе под землёй")
			WormBurrow.St.SLEEP:
				text = Tr.s("голоден и спит: положи лакомство в кормушку")
				# Тележка везёт плоды мимо кормушки: виноват не пустой сундук, а расстановка.
				var miss: String = b.bypass_word()
				if miss != "":
					text = Tr.s("голоден и спит: %s") % Tr.shown(miss)
				mark = Mark.ASK
			WormBurrow.St.WAIT:
				text = Tr.s("ждёт: %s") % b._why_text()
				# Груза набрано, сколько просили держать, — это не затор.
				mark = Mark.IDLE if b.why == WormBurrow.Why.ENOUGH else Mark.ASK
		rows.append(_row(IDs.I.WORM_BURROW, Tr.s("%s · червь") % b.worm_name(), text, mark, Tr.s("рейсов %d") % b.trips, b.cell))
	return {"title": Tr.s("ЧЕРВИ"), "note": "%d" % living if living > 0 else "", "rows": rows}
