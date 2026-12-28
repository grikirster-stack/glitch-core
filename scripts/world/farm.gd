class_name Farm
extends RefCounted
## Хозяйство, этап 2 (docs/workers.md § 8): прилавок и его покупатели — «петля управляющего».
## Заказ с терпением → успел → рыбки, сердечко и серия → звезда хозяйства → заказы дороже.
## Успевать можно руками, а можно собрать цепочку, которая успевает сама: сад → корзина →
## сундук у прилавка.
##
## Здесь — правила и числа: что спрашивают, сколько платят, как растут серия и звёзды.
## Состояние хозяина (сердечки, серия, план на день) живёт в Game.farm по uid и пишется в
## сохранение мира: снял прилавок и поставил заново — день и серия не начинаются сначала.
## Очередь, таймеры и рисунок — в постройке (Stall). Считает хост.

## Покупатели — горожане: имя по номеру, вид — от номера (look_of). В очереди и сети — номер,
## имя переводит показ (customer_name). Тёзок Первой семёрки среди них нет: её ищут по письмам.
# i18n: таблица
# TRANSLATORS: клички покупателей-горожан у прилавка: по смыслу, где выходит кошачье имя, иначе как есть
const NAMES: Array[String] = ["Сметанка", "Пузырёк", "Вафелька", "Барон", "Муся", "Клубочек", "Зефирка", "Васька",
		"Ватрушка", "Капелька", "Лучик", "Карандашик", "Мармеладка", "Башмачок", "Кисточка", "Чашечка"]

## Товары: [предмет, сколько, цена в рыбках, с какой звезды спрашивают, где продают].
## Цена — рыбка примерно за 15 секунд труда в товаре (docs/economy.md § 1; сверяет
## tools/economy_audit.py на всех краях). Плод — местный: в снегу вместо яблок шишки.
## Где продают: "" — везде, название края — только в нём, ONLY_RUBBER — где растёт каучук,
## ONLY_APPLE и ONLY_PALM — где растут яблони и пальмы (яблочный пирог и кокосовое печенье:
## их плоды местными не заменить, Oven.recipe).
const ONLY_RUBBER: String = "plant:rubber"
const ONLY_APPLE: String = "plant:apple"
const ONLY_PALM: String = "plant:palm"
const GOODS: Array = [
	[IDs.I.APPLE, 5, 1, 1, ""], [IDs.I.CHERRY, 5, 1, 1, ""], [IDs.I.FLOWER, 6, 1, 1, ""],
	[IDs.I.LOG, 8, 1, 1, ""], [IDs.I.COAL, 5, 1, 1, ""], [IDs.I.STONE, 8, 1, 1, ""],
	[IDs.I.GLASS, 5, 1, 2, ""], [IDs.I.COPPER_INGOT, 4, 2, 2, ""],
	[IDs.I.IRON_INGOT, 3, 2, 3, ""], [IDs.I.LAMP, 3, 2, 3, ""], [IDs.I.CRYSTAL, 5, 2, 3, ""],
	[IDs.I.PRISM, 3, 2, 4, ""], [IDs.I.MIRROR, 2, 2, 4, ""], [IDs.I.DOOR, 5, 2, 4, ""],
	# Пирог (docs/cats.md, «Пирог своими лапами»): своя печка печёт его в любом краю. В Городе
	# котиков пекарня — там пирог спрашивают всегда, в остальных краях — «с полки» (SHELF_FREE).
	[IDs.I.PIE, 2, 2, 3, ""],
	# Пекарня (#1203): хлеб, яблочный пирог и печенье своей печки — тоже «с полки»; хлеб — везде,
	# яблочный пирог и печенье — где растут яблони и пальмы.
	[IDs.I.BREAD, 2, 2, 3, ""], [IDs.I.APPLE_PIE, 2, 2, 3, ONLY_APPLE], [IDs.I.COOKIE, 6, 2, 3, ONLY_PALM],
	# Резина (docs/rubber.md): сок — как плод, сера — как кристалл, блок — товар мастера.
	[IDs.I.LATEX, 5, 1, 1, ONLY_RUBBER], [IDs.I.SULFUR, 4, 2, 3, ""],
	[IDs.I.RUBBER, 4, 2, 4, ONLY_RUBBER],
]
## Товары «с полки»: за ними приходят, только когда они уже лежат в сундуках у прилавка и их
## хватает на заказ. Сера лежит у самой лавы, каучуковых деревьев в мире шесть: покупатель не
## требует их с того, кто ими не торгует (ушёл без товара — серия сгорела, каждый третий
## ушедший уносит сердечко). Положил в сундук — придут и за ними. Пирог пекут не все: он тоже
## «с полки» — кроме Города котиков, где пекарня и пирог спрашивают, как обычный товар.
const SHELF_ONLY: Array = [IDs.I.LATEX, IDs.I.SULFUR, IDs.I.RUBBER, IDs.I.PIE, IDs.I.BREAD, IDs.I.APPLE_PIE,
		IDs.I.COOKIE]
## Край, где товар «с полки» спрашивают и без запаса: предмет → край.
const SHELF_FREE: Dictionary = {IDs.I.PIE: Biomes.CITY}
## Заказы дня по звёздам: бюджеты четырёх покупателей. Покупатель может потратить меньше.
const PLANS: Array = [[1, 1, 1, 1], [1, 1, 1, 2], [1, 1, 2, 2], [1, 2, 2, 2], [1, 2, 2, 2]]
## Каждый такой покупатель дня (первый, третий) просит то, что уже лежит в сундуках у прилавка
## (make_plan). 2 — половина заказов; 1 — все; больше числа покупателей — почти как раньше.
const STOCK_EVERY: int = 2
## Сердечек до звезды: вторая — с 4 (день без ошибок), пятая — с 40.
const STAR_HEARTS: Array = [0, 4, 12, 24, 40]
const STARS_MAX: int = 5
## Что открывает звезда (строка герою; переводит Stall): каждая звезда со второй — ещё один работник.
# i18n: таблица
const STAR_GIFTS: Array = ["", "ещё один работник, навес и товары подороже: стекло и медные слитки",
		"ещё один работник, вывеска и новые товары", "ещё один работник, фонарики и товары мастера",
		"ещё один работник и золотая вывеска"]
## Звёзды, с которых хозяин может держать на одного работника больше. Большое хозяйство —
## этаж на тележку, корзина, удочка, верстак, продавец — на трёх-пяти котиках не едет
## (плейтест, декабрь 2026); сдерживает его не предел, а рыбка за смену каждому.
const WORKER_STARS: Array = [2, 3, 4, 5]
## «Вторая звезда», «третья звезда» — для строки о пределе работников (переводит Workers).
# i18n: таблица
# TRANSLATORS: порядковое слово к «звезда прилавка»: «вторая звезда» — «second star»
const STAR_WORDS: Array[String] = ["", "первая", "вторая", "третья", "четвёртая", "пятая"]
## Книга рыбок хозяйства (доска хозяйства, FarmBoard): откуда рыбки пришли за смену и куда
## ушли. Порядок ключей — он же порядок чисел в книге и в сети (Msg.FARM).
const LED_KEYS: Array[String] = ["stall", "mail", "fish", "pay", "lost"]
const LED_STALL: int = 0
const LED_MAIL: int = 1
const LED_FISH: int = 2
const LED_PAY: int = 3
## У хоста — рыбки, что унесли тени (вернул — запись убавляется). В Msg.FARM — все потери.
const LED_LOST: int = 4
## Хост шлёт книгу клиенту при изменении и не реже чем раз в столько секунд: потерянный
## при входе пакет не оставит доску пустой.
const LED_RESEND_SEC: float = 10.0

## Хост: что и когда отправлено каждому клиенту (peer → [байты, время, мс]).
static var _led_sent: Dictionary = {}


static func fresh() -> Dictionary:
	return {"hearts": 0, "streak": 0, "half": 0, "day": -1, "came": 0, "left": 0, "plan": [], "next": [],
			"next_day": -1, "sold": 0, "cell": Vector2i(-1, -1), "mail": Mail.fresh(), "led": led_fresh(),
			"best": 0, "goods": {}, "gone": [], "fair_told": false, "fair_cards": 0, "fair_card_day": 0,
			"feasts": 0, "feast_day": -1}


## Состояние хозяйства игрока uid (создаётся при первом обращении).
static func state(uid: int) -> Dictionary:
	if not Game.farm.has(uid):
		Game.farm[uid] = fresh()
	return Game.farm[uid]


## Состояние из файла: только известные поля и разумные числа.
static func clean(v) -> Dictionary:
	var out: Dictionary = fresh()
	if not (v is Dictionary):
		return out
	for k in ["hearts", "streak", "half", "day", "came", "left", "next_day", "sold"]:
		out[k] = int(v.get(k, out[k]))
	out["hearts"] = clampi(int(out["hearts"]), 0, int(STAR_HEARTS[STARS_MAX - 1]))
	out["streak"] = clampi(int(out["streak"]), 0, 999)
	out["half"] = clampi(int(out["half"]), 0, 1)
	out["plan"] = _clean_plan(v.get("plan", []))
	out["next"] = _clean_plan(v.get("next", []))
	out["came"] = clampi(int(out["came"]), 0, (out["plan"] as Array).size())
	if v.get("cell") is Vector2i:
		out["cell"] = v["cell"]
	out["mail"] = Mail.clean(v.get("mail"))
	out["led"] = _clean_led(v.get("led"))
	out["best"] = clampi(int(v.get("best", 0)), 0, 9999)   # файл до рекорда — рекорда ещё нет
	out["goods"] = _clean_goods(v.get("goods"))   # файл до книги товаров — книга пустая
	out["gone"] = _clean_gone(v.get("gone"))   # файл до итога смены — никто не уходил
	out["fair_told"] = v.get("fair_told") is bool and v["fair_told"]   # строка о ярмарке (NeighborFair.invite_line)
	# Карточка о ярмарке (FarmGoal.FAIR): сколько раз звала и в какой день — в последний.
	for k in ["fair_cards", "fair_card_day"]:
		out[k] = maxi(0, v[k]) if v.get(k) is int else 0
	# Праздники двора (YardFeast): сколько их было и в какую смену последний.
	out["feasts"] = clampi(v["feasts"], 0, 9999) if v.get("feasts") is int else 0
	out["feast_day"] = maxi(-1, v["feast_day"]) if v.get("feast_day") is int else -1
	return out


static func _clean_plan(v) -> Array:
	var out: Array = []
	if v is Array:
		for e in v:
			if e is Array and (e as Array).size() >= 3 and DB.item_defs.has(int(e[0])) and out.size() < 8:
				out.append([int(e[0]), clampi(int(e[1]), 1, 99), clampi(int(e[2]), 1, 9)])
	return out


# ------------------------------------------------------------------ КНИГА РЫБОК

## Пустая книга: «сегодня» и «вчера» по LED_KEYS, налёты хост хранит отдельно.
static func led_fresh() -> Dictionary:
	return {"day": -1, "now": _led_zero(), "was": _led_zero(), "raid_now": 0, "raid_was": 0}


static func _led_zero() -> Array:
	var out: Array = []
	out.resize(LED_KEYS.size())
	out.fill(0)
	return out


static func _clean_led(v) -> Dictionary:
	var out: Dictionary = led_fresh()
	if not (v is Dictionary):
		return out
	out["day"] = int(v.get("day", -1))
	for part in ["now", "was"]:
		var raid_key: String = "raid_" + part
		out[raid_key] = clampi(int(v.get(raid_key, 0)), 0, 9999)
		var src = v.get(part)
		if src is Array:
			for k in mini(LED_KEYS.size(), (src as Array).size()):
				out[part][k] = clampi(int(src[k]), 0, 9999)
	return out


## Книга хозяйства uid на смену day (хост): началась новая смена — сегодняшние числа
## становятся вчерашними, а после пропуска смен «вчера» пусто.
static func ledger(uid: int, day: int) -> Dictionary:
	var st: Dictionary = state(uid)
	var led: Dictionary = st["led"]
	if int(led["day"]) != day:
		var next_shift: bool = int(led["day"]) == day - 1
		led["was"] = led["now"] if next_shift else _led_zero()
		led["now"] = _led_zero()
		led["raid_was"] = int(led["raid_now"]) if next_shift else 0
		led["raid_now"] = 0
		led["day"] = day
	return led


## Только выплаченные зарплаты указанной смены; чтение не открывает новую смену книги.
static func wages_on(uid: int, day: int) -> int:
	if day < 0 or not Game.farm.has(uid):
		return 0
	var led: Dictionary = Game.farm[uid]["led"]
	var offset: int = int(led["day"]) - day
	if offset == 0:
		return int(led["now"][LED_PAY])
	if offset == 1:
		return int(led["was"][LED_PAY])
	return 0


## Сколько рыбок принёс прилавок за смену day, и из сундука, и из лап; книгу чтение не листает.
static func stall_on(uid: int, day: int) -> int:
	if day < 0 or not Game.farm.has(uid):
		return 0
	var led: Dictionary = Game.farm[uid]["led"]
	var offset: int = int(led["day"]) - day
	return int(led["now" if offset == 0 else "was"][LED_STALL]) if offset in [0, 1] else 0


## Записать в книгу (хост): key — «stall», «mail», «fish» (рыбки пришли), «pay» (ушли
## работникам) или «lost» (унесли тени). Отрицательное n убавляет запись — тень бросила
## рыбки. Ничьи постройки (uid < 0) книгу не ведут. Счёт на бумаге (Away: хозяйство работало,
## пока игрока не было) в книгу не идёт: она — про сегодняшнюю смену, а рекорд смены ставят сами.
static func note(uid: int, key: String, n: int) -> void:
	var k: int = LED_KEYS.find(key)
	if uid < 0 or n == 0 or k < 0 or not Net.is_authority() or Game.on_paper:
		return
	if key == "pay":
		Game.fair.record(uid, "pay", n)
	var led: Dictionary = ledger(uid, Game.day_number)
	led["now"][k] = clampi(int(led["now"][k]) + n, 0, 9999)


## Настоящее списание при налёте игрока. Возврат рыбок от тени эту графу не трогает.
static func note_raid(uid: int, amount: int) -> void:
	if uid < 0 or amount <= 0 or not Net.is_authority() or Game.on_paper:
		return
	var led: Dictionary = ledger(uid, Game.day_number)
	led["raid_now"] = mini(int(led["raid_now"]) + amount, 9999)


## Книга героя для доски хозяйства: у хоста и в одиночной игре — из состояния (не заводит
## его тому, у кого хозяйства нет), у клиента — что прислал хост (Game.farm_led).
static func ledger_of(hero) -> Dictionary:
	if not Net.is_authority():
		return Game.farm_led
	var uid: int = WormPets.uid_of(hero)
	return ledger(uid, Game.day_number) if Game.farm.has(uid) else led_fresh()


## Сколько рыбок пришло в хозяйство по части книги ("now" или "was").
static func led_income(led: Dictionary, part: String) -> int:
	var a: Array = led.get(part, [])
	return int(a[LED_STALL]) + int(a[LED_MAIL]) + int(a[LED_FISH]) if a.size() >= LED_KEYS.size() else 0


## На хосте складываем две причины; у клиента в обычной книге уже общая сумма.
static func led_losses(led: Dictionary, part: String) -> int:
	var a: Array = led.get(part, [])
	return (int(a[LED_LOST]) if a.size() > LED_LOST else 0) + int(led.get("raid_" + part, 0))


## Итог хозяйства по части книги: пришло минус зарплата и потери из копилок.
static func led_net(led: Dictionary, part: String) -> int:
	var a: Array = led.get(part, [])
	if a.size() < LED_KEYS.size():
		return 0
	return led_income(led, part) - int(a[LED_PAY]) - led_losses(led, part)


# ------------------------------------------------------------------ РЕКОРД СМЕНЫ (ADR-016, В2)

## Лучший итог хозяйства uid за одну смену (0 — рекорда ещё нет).
static func best(uid: int) -> int:
	return int((Game.farm[uid] as Dictionary).get("best", 0)) if Game.farm.has(uid) else 0


## Рассвет дня day (хост): вчерашняя смена хозяйства uid закрыта — побит ли рекорд.
## {"net": итог вчера, "record": побит, "prev": прежний рекорд, "was": книга рыбок вчера по
## LED_KEYS, "raid": сколько унёс налёт, "gone": кто ушёл от прилавка без покупки}.
## Хозяйства нет — пусто.
static func close_day(uid: int, day: int) -> Dictionary:
	if uid < 0 or not Game.farm.has(uid) or not Net.is_authority():
		return {}
	var st: Dictionary = state(uid)
	var led: Dictionary = ledger(uid, day)
	var net: int = led_net(led, "was")
	var prev: int = int(st.get("best", 0))
	if net > prev:
		st["best"] = mini(net, 9999)
	# План прилавка ещё вчерашний: новый день он начнёт сам, в своём такте (Stall._refresh).
	var gone: Array = []
	if int(st["day"]) == day - 1 and st.get("gone") is Array:
		gone = (st["gone"] as Array).duplicate(true)
	return {"net": net, "record": net > prev, "prev": prev, "was": (led["was"] as Array).duplicate(),
			"raid": led["raid_was"], "gone": gone}


# ------------------------------------------------------------------ ИТОГ СМЕНЫ

## Итог смены на рассвете (плейтест завода, декабрь 2026, «Что делать дальше», п. 2): игрок не
## знал, что сегодня +22, а вчера +15, и почему. Теперь хозяину — строка «Хозяйство за день 12:
## +27 рыбок — прилавок 14, почта 15, рыбалка 6, работникам −8. Рекорд — +37.» и одна причина
## недобора: «Краям не хватило: Бревно × 12.» Цель «побить вчера» появляется сама, а скачки
## от +3 до +37 получают объяснение. Говорит Game на рассвете (_farm_shifts), считает хост.

## Откуда пришли рыбки — слова книги в строке итога (переводит получатель строки).
# i18n: таблица
const SHIFT_FROM: Array = [[LED_STALL, "прилавок"], [LED_MAIL, "почта"], [LED_FISH, "рыбалка"]]
## Сколько вещей называет причина недобора.
const SHORT_ITEMS: int = 2
## Записей «ушли без покупки» за день не больше стольких (одна вещь — одна запись).
const GONE_ROWS: int = 8


## Строка итога смены day хозяину (Tr.pack: хозяин бывает героем клиента — переведёт он сам).
## r — Farm.close_day; short — чего не хватило заказам почты (MailPad.short_of). "" — за смену
## хозяйство ничего не делало: рыбки не приходили и не уходили, покупатели не уходили ни с чем.
static func shift_line(day: int, r: Dictionary, short: Array = []) -> String:
	var a: Array = r.get("was", [])
	var gone: Array = r.get("gone", [])
	if a.size() < LED_KEYS.size():
		return ""
	var raid: int = int(r.get("raid", 0))
	var busy: bool = not gone.is_empty() or raid > 0
	for v in a:
		busy = busy or int(v) > 0
	if not busy:
		return ""
	var net: int = int(r.get("net", 0))
	var sign: String = "+" if net > 0 else ("−" if net < 0 else "")
	var total: String = Tr.join(["%s%d" % [sign, absi(net)], Tr.plural(absi(net), ["рыбка", "рыбки", "рыбок"])], " ")
	var parts: Array = []
	for pair in SHIFT_FROM:
		if int(a[int(pair[0])]) > 0:
			parts.append(Tr.join([Tr.word(String(pair[1])), int(a[int(pair[0])])], " "))
	if int(a[LED_PAY]) > 0:
		parts.append(Tr.pack("работникам −%d", [int(a[LED_PAY])]))
	if int(a[LED_LOST]) > 0:
		parts.append(Tr.pack("тени унесли %d", [int(a[LED_LOST])]))
	if raid > 0:
		parts.append(Tr.pack("налёт −%d", [raid]))
	var said: Array = []
	if parts.is_empty():
		said.append(Tr.pack("Хозяйство за день %d: %s.", [day, total]))
	else:
		said.append(Tr.pack("Хозяйство за день %d: %s — %s.", [day, total, Tr.join(parts)]))
	var prev: int = int(r.get("prev", 0))
	if bool(r.get("record", false)):
		said.append(Tr.pack("Новый рекорд!"))
		if prev > 0:
			said.append(Tr.pack("Прошлый — +%d.", [prev]))
	elif prev > 0:
		said.append(Tr.pack("Рекорд — +%d.", [prev]))
	var why: String = shortfall(short, gone)
	if why != "":
		said.append(why)
	return Tr.join(said, " ")


## Одна причина недобора смены — та, что стоила хозяйству больше рыбок ("" — недобора не было):
## заказы почты, на которые в сундуках не хватило товара (short: [[край, предмет, сколько не
## хватило, рыбок за заказ], …]), или покупатели прилавка, что ушли без покупки (gone: [[предмет,
## сколько ждали, рыбок за заказ, покупателей], …]). Поровну — почта: заказ края крупнее.
static func shortfall(short: Array, gone: Array) -> String:
	var mail: Dictionary = {}
	var mail_fish: int = 0
	for e in short:
		var id: int = int(e[1])
		var row: Array = mail.get(id, [id, 0, 0])
		row[1] = int(row[1]) + int(e[2])
		row[2] = int(row[2]) + int(e[3])
		mail[id] = row
		mail_fish += int(e[3])
	var stall_fish: int = 0
	var people: int = 0
	for e in gone:
		stall_fish += int(e[2])
		people += int(e[3])
	if not mail.is_empty() and mail_fish >= stall_fish:
		return Tr.pack("Краям не хватило: %s.", [_top_words(mail.values())])
	if not gone.is_empty():
		var who: String = Tr.join([people, Tr.plural(people, ["покупатель", "покупателя", "покупателей"])], " ")
		return Tr.pack("Ушли без покупки: %s — ждали %s.", [who, _top_words(gone)])
	return ""


## «Бревно × 12, Стекло × 5»: до SHORT_ITEMS вещей [предмет, сколько, рыбок, …] — дороже первыми.
static func _top_words(rows: Array) -> String:
	var list: Array = rows.duplicate()
	list.sort_custom(func(x: Array, y: Array) -> bool: return int(x[2]) > int(y[2]) or (int(x[2]) == int(y[2]) and int(x[1]) > int(y[1])))
	var words: Array = []
	for e in list.slice(0, SHORT_ITEMS):
		words.append(order_word(int(e[0]), int(e[1])))
	return Tr.join(words)


## Ушедший без покупки — в список дня "gone": [предмет, сколько ждали, рыбок, покупателей];
## одна вещь — одна запись.
static func _note_gone(st: Dictionary, id: int, n: int, fish: int) -> void:
	if not (st.get("gone") is Array):
		st["gone"] = []
	var gone: Array = st["gone"]
	for e in gone:
		if int(e[0]) == id:
			e[1] = mini(int(e[1]) + n, 9999)
			e[2] = mini(int(e[2]) + fish, 9999)
			e[3] = mini(int(e[3]) + 1, 999)
			return
	if gone.size() < GONE_ROWS:
		gone.append([id, clampi(n, 0, 9999), clampi(fish, 0, 9999), 1])


static func _clean_gone(v) -> Array:
	var out: Array = []
	if v is Array:
		for e in v:
			if e is Array and (e as Array).size() >= 4 and DB.item_defs.has(int(e[0])) and out.size() < GONE_ROWS:
				out.append([int(e[0]), clampi(int(e[1]), 0, 9999), clampi(int(e[2]), 0, 9999), clampi(int(e[3]), 1, 999)])
	return out


## Книга по сети: смена u16 · «сегодня» и «вчера» по u16 на ключ. Формат не меняется:
## доске отправляем общие потери; отдельный результат налёта едет в личной таблице ярмарки.
static func led_bytes(led: Dictionary) -> PackedByteArray:
	var n: int = LED_KEYS.size()
	var b: PackedByteArray = PackedByteArray()
	b.resize(2 + n * 4)
	b.encode_u16(0, clampi(int(led["day"]), 0, 0xFFFF))
	for k in n:
		var today: int = led_losses(led, "now") if k == LED_LOST else int(led["now"][k])
		var yesterday: int = led_losses(led, "was") if k == LED_LOST else int(led["was"][k])
		b.encode_u16(2 + k * 2, clampi(today, 0, 0xFFFF))
		b.encode_u16(2 + (n + k) * 2, clampi(yesterday, 0, 0xFFFF))
	return b


static func led_from(b: PackedByteArray) -> Dictionary:
	var n: int = LED_KEYS.size()
	var out: Dictionary = led_fresh()
	if b.size() < 2 + n * 4:
		return out
	out["day"] = b.decode_u16(0)
	for k in n:
		out["now"][k] = b.decode_u16(2 + k * 2)
		out["was"][k] = b.decode_u16(2 + (n + k) * 2)
	return out


## Хост: каждому клиенту — его книга, когда она изменилась (и раз в LED_RESEND_SEC на
## случай потерянного при входе пакета). Зовёт Game раз в две секунды.
static func publish() -> void:
	if not Net.is_host():
		return
	var now: int = Time.get_ticks_msec()
	var alive: Dictionary = {}
	for h in Game.players:
		if h == null or not is_instance_valid(h) or int(h.get("net_role")) != 1:   # Player.NetRole.PROXY
			continue
		var peer: int = int(h.get("peer_id"))
		var uid: int = WormPets.uid_of(h)
		alive[peer] = true
		var bytes: PackedByteArray = led_bytes(ledger(uid, Game.day_number) if Game.farm.has(uid) else led_fresh())
		# Следом — склад хозяйства (#1292): содержимое закрытых сундуков клиенту не идёт, а сумму
		# по своим сундукам он видит на доске.
		bytes.append_array(stock_bytes(stock_of(uid)))
		# За складом — книга товаров (#1371): что прилавок уже продавал и куда возила почта.
		bytes.append_array(book_bytes(book_of(uid) if Game.farm.has(uid) else book_fresh()))
		var was: Array = _led_sent.get(peer, [])
		if was.is_empty() or was[0] != bytes or float(now - int(was[1])) >= LED_RESEND_SEC * 1000.0:
			_led_sent[peer] = [bytes, now]
			Net.send(NetCodec.Msg.FARM, bytes, peer)
	for peer in _led_sent.keys():
		if not alive.has(peer):
			_led_sent.erase(peer)


## Новый мир — книги отправлять заново.
static func reset_net() -> void:
	_led_sent.clear()


## Длина книги рыбок в Msg.FARM (led_bytes): за ней — склад (stock_bytes), за складом — книга
## товаров (book_bytes).
static func led_size() -> int:
	return 2 + LED_KEYS.size() * 4


# ------------------------------------------------------------------ СКЛАД (ADR-007, этап 4)

## Сколько строк склада: самые большие запасы.
const STOCK_ROWS: int = 8
## Строка склада по сети: предмет u16 · сколько u16 · в скольких сундуках u8 · клетка x, y u16.
const STOCK_ROW_BYTES: int = 9


## Пустой склад.
static func stock_fresh() -> Dictionary:
	return {"rows": [], "chests": 0}


## Склад хозяина uid (хост; #1292): что лежит во всех его сундуках — свои сундуки, ящики заказа и
## ящики червя; лагерь, тайники руин, ничьи и чужие — мимо. {"rows": [[предмет, сколько, в
## скольких сундуках, клетка сундука, где этого больше всего], …] — больше выше, не длиннее
## STOCK_ROWS; "chests": сколько у хозяина сундуков}. Раньше доска показывала места, а не вещи:
## «сколько у меня стекла» — ответа не было (ADR-007, § 1).
static func stock_of(uid: int) -> Dictionary:
	var total: Dictionary = {}
	var chests: int = 0
	for m in World.machines.values():
		if not (m is Chest) or not is_instance_valid(m) or (m as Chest).is_queued_for_deletion():
			continue
		var chest: Chest = m
		if chest.permanent or chest.owner_uid < 0 or chest.owner_uid != uid:
			continue
		chests += 1
		var here: Dictionary = {}
		for s in chest.slots:
			if not s.is_empty():
				here[int(s.id)] = int(here.get(int(s.id), 0)) + int(s.count)
		for id in here:
			var e: Array = total.get(id, [0, 0, chest.cell, 0])
			e[0] = int(e[0]) + int(here[id])
			e[1] = int(e[1]) + 1
			if int(here[id]) > int(e[3]):
				e[2] = chest.cell
				e[3] = int(here[id])
			total[id] = e
	var rows: Array = []
	for id in total:
		var e: Array = total[id]
		rows.append([int(id), int(e[0]), int(e[1]), e[2]])
	rows.sort_custom(func(a, b) -> bool:
		return int(a[1]) > int(b[1]) or (int(a[1]) == int(b[1]) and int(a[0]) < int(b[0])))
	return {"rows": rows.slice(0, STOCK_ROWS), "chests": chests}


## Склад героя для доски: у хоста и в своей игре — счёт по сундукам, у клиента — что прислал хост
## (Msg.FARM, Game.farm_stock).
static func stock_view(hero) -> Dictionary:
	if not Net.is_authority():
		return Game.farm_stock
	return stock_of(WormPets.uid_of(hero))


## Склад по сети: сундуков u16 · строк u8 · строки по STOCK_ROW_BYTES.
static func stock_bytes(stock: Dictionary) -> PackedByteArray:
	var rows: Array = stock.get("rows", [])
	var n: int = mini(rows.size(), STOCK_ROWS)
	var b: PackedByteArray = PackedByteArray()
	b.resize(3 + n * STOCK_ROW_BYTES)
	b.encode_u16(0, clampi(int(stock.get("chests", 0)), 0, 0xFFFF))
	b[2] = n
	for i in n:
		var r: Array = rows[i]
		var o: int = 3 + i * STOCK_ROW_BYTES
		var c: Vector2i = r[3]
		b.encode_u16(o, clampi(int(r[0]), 0, 0xFFFF))
		b.encode_u16(o + 2, clampi(int(r[1]), 0, 0xFFFF))
		b[o + 4] = clampi(int(r[2]), 0, 255)
		b.encode_u16(o + 5, clampi(c.x, 0, 0xFFFF))
		b.encode_u16(o + 7, clampi(c.y, 0, 0xFFFF))
	return b


## Склад из байтов с места at (stock_bytes). Битое или короткое — пустой склад; неизвестный
## предмет — мимо.
static func stock_from(b: PackedByteArray, at: int = 0) -> Dictionary:
	var out: Dictionary = stock_fresh()
	if b.size() < at + 3:
		return out
	var n: int = mini(int(b[at + 2]), STOCK_ROWS)
	if b.size() < at + 3 + n * STOCK_ROW_BYTES:
		return out
	out["chests"] = b.decode_u16(at)
	for i in n:
		var o: int = at + 3 + i * STOCK_ROW_BYTES
		var id: int = b.decode_u16(o)
		if not DB.item_defs.has(id):
			continue
		(out["rows"] as Array).append([id, b.decode_u16(o + 2), int(b[o + 4]), Vector2i(b.decode_u16(o + 5), b.decode_u16(o + 7))])
	return out


## Сколько байт склад занимает в Msg.FARM с места at (stock_bytes): за ним — книга товаров.
## Короткое — 0.
static func stock_len(b: PackedByteArray, at: int) -> int:
	if b.size() < at + 3:
		return 0
	return 3 + mini(int(b[at + 2]), STOCK_ROWS) * STOCK_ROW_BYTES


# ------------------------------------------------------------------ КНИГА ТОВАРОВ (#1371)

## Книга товаров (docs/playtest-farm-factory-2026-12.md, «Что делать дальше», п. 4): что
## хозяйство уже продавало у прилавка и куда возило почтой — и чего ещё ни разу. Первая продажа
## товара — отметка в книге и строка хозяину (Stall._sell); первая посылка краю — строка в
## рассветном письме ракеты (Mail.dawn, "new"). Доска хозяйства показывает книгу целиком
## (FarmBoard._book): значки всех товаров края — продан, ещё нет, откроется со звездой — и что
## ещё не продано. Раньше доска говорила только про сегодня, и цели «а теперь научусь делать
## фонари» на экране не было. Наград за отметку нет: рыбки за первую продажу меняют баланс —
## это решение владельца.
##
## В состоянии хозяйства — "goods": предмет → скольким покупателям продан. Края — из доверия
## почты: "trust" — сколько заказов края уже улетело (Mail.dawn).

## Записей книги по сети не больше стольких: товаров у края два десятка с небольшим.
const BOOK_ROWS: int = 32
## Запись книги по сети: предмет u16 · со звезды u8 · скольким покупателям продан u16.
const BOOK_ROW_BYTES: int = 5


static func _clean_goods(v) -> Dictionary:
	var out: Dictionary = {}
	if v is Dictionary:
		for id in v:
			var k: int = int(id)
			if k != IDs.I.NONE and DB.item_defs.has(k) and int(v[id]) > 0 and out.size() < BOOK_ROWS * 2:
				out[k] = clampi(int(v[id]), 1, 99999)
	return out


## Покупатель унёс товар id (хост): отметка в книге товаров хозяйства uid. true — этот товар
## продан впервые.
static func book_note(uid: int, id: int) -> bool:
	if uid < 0 or id == IDs.I.NONE or not Net.is_authority() or not DB.item_defs.has(id):
		return false
	var st: Dictionary = state(uid)
	if not (st.get("goods") is Dictionary):
		st["goods"] = {}
	var sold: Dictionary = st["goods"]
	var was: int = int(sold.get(id, 0))
	sold[id] = mini(was + 1, 99999)
	return was == 0


## Пустая книга: товаров нет, посылок не было.
static func book_fresh() -> Dictionary:
	return {"goods": [], "mail": []}


## Книга товаров хозяйства uid (хост): {"goods": [[предмет, со звезды, скольким продан], …] —
## все товары края: по звёздам, а в звезде — по порядку GOODS (первые — те, что спрашивают уже
## сейчас), "mail": [край, …] — куда улетела хоть одна посылка (по порядку Biomes.ORDER)}.
## Хозяйства нет — товары края с нулями, посылок нет.
static func book_of(uid: int) -> Dictionary:
	var sold: Dictionary = {}
	var trust: Dictionary = {}
	if Game.farm.has(uid):
		var st: Dictionary = Game.farm[uid]
		if st.get("goods") is Dictionary:
			sold = st["goods"]
		var mail = st.get("mail")
		if mail is Dictionary and (mail as Dictionary).get("trust") is Dictionary:
			trust = mail["trust"]
	var all: Array = goods(World.biome, STARS_MAX)
	var rows: Array = []
	for star in range(1, STARS_MAX + 1):
		for g in all:
			if int(g[3]) == star:
				rows.append([int(g[0]), star, int(sold.get(int(g[0]), 0))])
	var sent: Array = []
	for b in Biomes.ORDER:
		if int(trust.get(b, 0)) > 0:
			sent.append(b)
	return {"goods": rows, "mail": sent}


## Книга героя для доски: у хоста и в своей игре — из состояния, у клиента — что прислал хост
## вместе с книгой рыбок (Msg.FARM, Game.farm_book).
static func book_view(hero) -> Dictionary:
	if not Net.is_authority():
		return Game.farm_book
	return book_of(WormPets.uid_of(hero))


## Сколько товаров книги продано хоть раз и сколько их всего: [продано, всего].
static func book_count(book: Dictionary) -> Array:
	var rows: Array = book.get("goods", [])
	var n: int = 0
	for r in rows:
		if int(r[2]) > 0:
			n += 1
	return [n, rows.size()]


## Книга по сети: записей u8 · записи по BOOK_ROW_BYTES · края u16 — бит на край Biomes.ORDER.
static func book_bytes(book: Dictionary) -> PackedByteArray:
	var rows: Array = book.get("goods", [])
	var n: int = mini(rows.size(), BOOK_ROWS)
	var b: PackedByteArray = PackedByteArray()
	b.resize(3 + n * BOOK_ROW_BYTES)
	b[0] = n
	for i in n:
		var r: Array = rows[i]
		var o: int = 1 + i * BOOK_ROW_BYTES
		b.encode_u16(o, clampi(int(r[0]), 0, 0xFFFF))
		b[o + 2] = clampi(int(r[1]), 0, 255)
		b.encode_u16(o + 3, clampi(int(r[2]), 0, 0xFFFF))
	var sent: Array = book.get("mail", [])
	var mask: int = 0
	for k in mini(Biomes.ORDER.size(), 16):
		if sent.has(Biomes.ORDER[k]):
			mask |= 1 << k
	b.encode_u16(1 + n * BOOK_ROW_BYTES, mask)
	return b


## Книга из байтов с места at (book_bytes). Битое или короткое — пустая книга; неизвестный
## предмет — мимо.
static func book_from(b: PackedByteArray, at: int = 0) -> Dictionary:
	var out: Dictionary = book_fresh()
	if at < 0 or b.size() < at + 3:
		return out
	var n: int = mini(int(b[at]), BOOK_ROWS)
	if b.size() < at + 3 + n * BOOK_ROW_BYTES:
		return out
	for i in n:
		var o: int = at + 1 + i * BOOK_ROW_BYTES
		var id: int = b.decode_u16(o)
		if DB.item_defs.has(id):
			(out["goods"] as Array).append([id, int(b[o + 2]), b.decode_u16(o + 3)])
	var mask: int = b.decode_u16(at + 1 + n * BOOK_ROW_BYTES)
	for k in mini(Biomes.ORDER.size(), 16):
		if mask & (1 << k):
			(out["mail"] as Array).append(Biomes.ORDER[k])
	return out


# ------------------------------------------------------------------ ЗВЁЗДЫ И СЕРИЯ

static func stars(hearts: int) -> int:
	var n: int = 1
	for k in STARS_MAX:
		if hearts >= int(STAR_HEARTS[k]):
			n = k + 1
	return n


static func stars_of(uid: int) -> int:
	return stars(int(state(uid)["hearts"])) if Game.farm.has(uid) else 1


## Сколько сердечек до следующей звезды (0 — звёзд уже пять).
static func hearts_to_next(hearts: int) -> int:
	var s: int = stars(hearts)
	return 0 if s >= STARS_MAX else int(STAR_HEARTS[s]) - hearts


## Сколько работников сверх обычного дают звёзды.
static func worker_bonus(star_count: int) -> int:
	var n: int = 0
	for need in WORKER_STARS:
		if star_count >= int(need):
			n += 1
	return n


## Множитель цены в половинках: серия STALL_STREAK[0] довольных подряд — в полтора раза,
## STALL_STREAK[1] — вдвое за торговлю без посредника. Продавец продолжает
## общую серию и зарабатывает звёзды, но его доля выручки не выше ×1,5.
static func mult_halves(streak: int, by_seller: bool = false) -> int:
	if not by_seller and streak >= int(Balance.STALL_STREAK[1]):
		return 4
	return 3 if streak >= int(Balance.STALL_STREAK[0]) else 2


## «×1,5», «×2» или "" — для флажка над прилавком; дробь — знаком языка игрока
## (по-английски «×1.5»).
static func mult_text(streak: int, by_seller: bool = false) -> String:
	match mult_halves(streak, by_seller):
		4:
			return "×2"
		3:
			return Tr.decimal("×1.5")
	return ""


# ------------------------------------------------------------------ ТОВАРЫ И ПЛАН ДНЯ

## Товары края biome для хозяйства со звёздами star_count: [предмет, сколько, цена, со звезды].
## Плод заменяется местным; одинаковые после замены сливаются.
static func goods(biome: String, star_count: int) -> Array:
	var out: Array = []
	var have: Dictionary = {}
	for g in GOODS:
		if int(g[3]) > star_count or not sold_in(String(g[4]), biome):
			continue
		var id: int = Biomes.local_item(biome, int(g[0]))
		if have.has(id):
			continue
		have[id] = true
		out.append([id, int(g[1]), int(g[2]), int(g[3])])
	return out


## Продают ли в краю biome товар с пометкой only (пятое поле GOODS).
static func sold_in(only: String, biome: String) -> bool:
	if only == "":
		return true
	if only == ONLY_RUBBER:
		return Biomes.rubber_grows(biome)
	if only == ONLY_APPLE:
		return Biomes.local_item(biome, IDs.I.APPLE) == IDs.I.APPLE
	if only == ONLY_PALM:
		return Biomes.local_item(biome, IDs.I.COCONUT) == IDs.I.COCONUT
	return only == biome


## План дня: до четырёх заказов [предмет, сколько, цена]. Цены — PLANS по звёздам, товар —
## случайный из подходящих по цене (по seed: тот же день — тот же план), один товар — не
## больше двух раз за день.
##
## stock — что лежит в сундуках у прилавка, когда план составляют: {предмет: сколько}. Каждый
## второй покупатель (STOCK_EVERY) ищет товар из запаса. Если на полке нет товара точно
## на его бюджет, берёт самый дорогой из доступных дешевле: рост звёзд не отменяет сбыт
## обычных товаров. Остальные заказы по-прежнему дают повод вырастить новую цепочку.
## У покупателя кошелёк на две рыбки, а товара мастера на полке нет — он берёт двойную порцию
## урожая (_stock_offers): за плод та же цена. Пустой stock — план как раньше. Товары «с полки» (SHELF_ONLY) без запаса не спрашивают, кроме
## open — тех, что хозяину уже под силу (Stall.open_goods: своя каучуковая роща).
static func make_plan(seed: int, star_count: int, biome: String, stock: Dictionary = {}, open: Array = []) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed
	var pool: Array = goods(biome, star_count)
	var prices: Array = (PLANS[clampi(star_count, 1, STARS_MAX) - 1] as Array).duplicate()
	var used: Dictionary = {}
	var left: Dictionary = stock.duplicate()
	var out: Array = []
	var slot: int = -1
	for price in prices:
		slot += 1
		var fit: Array = []
		for g in pool:
			if int(g[2]) == int(price) and int(used.get(int(g[0]), 0)) < 2 and _on_shelf(g, left, biome, open):
				fit.append(g)
		if fit.is_empty():
			for g in pool:
				if int(g[2]) <= int(price) and _on_shelf(g, left, biome, open):
					fit.append(g)
		if fit.is_empty():
			continue
		if slot % STOCK_EVERY == 0 and not left.is_empty():
			var have: Array = _stock_offers(pool, left, used, int(price))
			if not have.is_empty():
				fit = have
		var g2: Array = fit[rng.randi() % fit.size()]
		used[int(g2[0])] = int(used.get(int(g2[0]), 0)) + 1
		if left.has(int(g2[0])):
			left[int(g2[0])] = int(left[int(g2[0])]) - int(g2[1])
		out.append([int(g2[0]), int(g2[1]), int(g2[2])])
	# Порядок покупателей — тоже по seed: дорогой заказ не всегда последний.
	for i in range(out.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var t: Array = out[i]
		out[i] = out[j]
		out[j] = t
	return out


## Из оставшегося запаса — полные заказы по наибольшей цене не выше бюджета покупателя. Дешевле бюджета
## и это урожай — двойная порция за двойную цену, если её хватает. Игра ребёнка 25.12.2026: на четвёртой
## звезде трое из четырёх приходят с двумя рыбками, а с яблок оставляли по одной — как с камня, и семь
## корзин с тысячей плодов ничего к выручке не прибавляли. Камень и уголь порцией не берут.
static func _stock_offers(pool: Array, left: Dictionary, used: Dictionary, budget: int) -> Array:
	var offers: Array = []
	var best_price: int = 0
	for goods_row in pool:
		var id: int = goods_row[0]
		var price: int = goods_row[2]
		if price > budget or price < best_price or int(used.get(id, 0)) >= 2:
			continue
		if int(left.get(id, 0)) < int(goods_row[1]):
			continue
		if price > best_price:
			offers.clear()
			best_price = price
		offers.append(goods_row)
	if best_price <= 0 or best_price * 2 > budget:
		return offers
	var doubled: Array = []
	for goods_row in offers:
		if is_harvest(int(goods_row[0])) and int(left.get(int(goods_row[0]), 0)) >= int(goods_row[1]) * 2:
			doubled.append([goods_row[0], int(goods_row[1]) * 2, int(goods_row[2]) * 2])
	return doubled if not doubled.is_empty() else offers


## Растёт ли предмет id на растении: плод, цветок, молоко.
static func is_harvest(id: int) -> bool:
	for info in Plant.KINDS.values():
		if int(info["item"]) == id:
			return true
	return false


## Товар id в краю biome — «с полки»: за ним приходят, только когда он лежит в сундуках.
static func shelf_only(id: int, biome: String) -> bool:
	return SHELF_ONLY.has(id) and String(SHELF_FREE.get(id, "")) != biome


## Можно ли спросить товар g при запасе left: товар «с полки» (shelf_only) — только когда
## в сундуках его хватает на заказ, остальные и open — всегда.
static func _on_shelf(g: Array, left: Dictionary, biome: String, open: Array = []) -> bool:
	return not shelf_only(int(g[0]), biome) or open.has(int(g[0])) or int(left.get(int(g[0]), 0)) >= int(g[1])


## Заказ, который хозяин выполнит сразу: простой товар ценой price из того, что у него в
## рюкзаке. count — сколько у него предмета (Callable: id → число). Берём то, чего больше всего
## заказов в запасе: последнее не просят. [] — такого нет. Товар «с полки» не просим, кроме open.
static func carried_order(biome: String, star_count: int, price: int, count: Callable, open: Array = []) -> Array:
	var best_order: Array = []
	var best_fill: float = 1.0
	for g in goods(biome, star_count):
		if int(g[2]) != price or (shelf_only(int(g[0]), biome) and not open.has(int(g[0]))):
			continue
		var fill: float = float(int(count.call(int(g[0])))) / float(int(g[1]))
		if fill < best_fill or (fill == best_fill and not best_order.is_empty()):
			continue
		best_fill = fill
		best_order = [int(g[0]), int(g[1]), int(g[2])]
	return best_order


static func _seed(uid: int, day: int) -> int:
	return hash([World.world_seed, uid, day, "stall"])


## Новая смена: вчерашний прогноз становится планом дня (хост). Ничего не делает, если
## день уже начат.
static func roll_day(uid: int, day: int, stock: Dictionary = {}, open: Array = []) -> void:
	var st: Dictionary = state(uid)
	if int(st["day"]) == day:
		return
	if int(st["next_day"]) == day and not (st["next"] as Array).is_empty():
		st["plan"] = st["next"]
	else:
		st["plan"] = make_plan(_seed(uid, day), stars(int(st["hearts"])), World.biome, stock, open)
	st["next"] = []
	st["next_day"] = -1
	st["day"] = day
	st["came"] = 0
	st["left"] = 0
	st["gone"] = []


## Прогноз: что спросят завтра (до трёх разных предметов, частые — первыми). План на
## завтра составляется в первый раз, когда о нём спросили, и до утра уже не меняется.
## Составлен ли уже план на завтра (хост): пока нет — прилавок считает, что лежит в его сундуках.
static func has_next(uid: int) -> bool:
	var st: Dictionary = state(uid)
	return int(st["next_day"]) == int(st["day"]) + 1 and not (st["next"] as Array).is_empty()


static func forecast(uid: int, stock: Dictionary = {}, open: Array = []) -> Array:
	var st: Dictionary = state(uid)
	var day: int = int(st["day"]) + 1
	if int(st["next_day"]) != day or (st["next"] as Array).is_empty():
		st["next"] = make_plan(_seed(uid, day), stars(int(st["hearts"])), World.biome, stock, open)
		st["next_day"] = day
	return top_items(st["next"])


## До трёх разных предметов плана: частые — первыми, при равенстве — как в плане.
static func top_items(plan: Array) -> Array:
	var count: Dictionary = {}
	# Место товара в плане — заранее: искать его в самом массиве, пока тот сортируется, нельзя.
	var place: Dictionary = {}
	for g in plan:
		var id: int = int(g[0])
		if not count.has(id):
			place[id] = place.size()
		count[id] = int(count.get(id, 0)) + 1
	var order: Array = place.keys()
	order.sort_custom(func(a: int, b: int) -> bool:
		if int(count[a]) != int(count[b]):
			return int(count[a]) > int(count[b])
		return int(place[a]) < int(place[b]))
	return order.slice(0, 3)


## «Яблоко × 5».
static func order_text(id: int, n: int) -> String:
	return "%s × %d" % [Tr.s(DB.item_name(id)), n]


## То же для Tr.pack: название переведёт тот, кому строку покажут.
static func order_word(id: int, n: int) -> String:
	return Tr.pack("%s × %d", [Tr.word(DB.item_name(id)), n])


## Заказы покупателей дня, что ещё не приходили: [[вещь, сколько], …], не больше limit вещей. Одну вещь за день
## просят и двое (make_plan): для хозяина это один запас, и «просят Бревно × 8, Бревно × 8» читалось как сбой.
static func _rest(uid: int, limit: int) -> Array:
	var out: Array = []
	if not Game.farm.has(uid):
		return out
	var st: Dictionary = state(uid)
	for order in (st["plan"] as Array).slice(int(st["came"])):
		var at: int = out.find_custom(func(known: Array) -> bool: return int(known[0]) == int(order[0]))
		if at >= 0:
			out[at][1] += int(order[1])
		elif out.size() < limit:
			out.append([int(order[0]), int(order[1])])
		else:
			break
	return out


## «Цветок × 6, Фонарь × 3» — кого ещё ждать у прилавка ("" — все пришли или плана у этого экрана нет: клиенту
## план дня по сети не идёт).
static func rest_text(uid: int, limit: int = 2) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for order in _rest(uid, limit):
		parts.append(order_text(order[0], order[1]))
	return ", ".join(parts)


## То же для Tr.pack (rest_text): заказы переведёт тот, кому строку покажут.
static func rest_word(uid: int, limit: int = 2) -> String:
	var parts: Array = []
	for order in _rest(uid, limit):
		parts.append(order_word(order[0], order[1]))
	return Tr.join(parts)


## «Яблоко, Уголь и Стекло» — для строки прогноза.
static func names_text(ids: Array) -> String:
	var names: PackedStringArray = PackedStringArray()
	for id in ids:
		names.append(Tr.s(DB.item_name(int(id))))
	if names.size() <= 1:
		return "".join(names)
	return ", ".join(names.slice(0, names.size() - 1)) + Tr.s(" и ") + names[names.size() - 1]


## То же для Tr.pack: названия и «и» переведёт тот, кому строку покажут.
static func names_word(ids: Array) -> String:
	var words: Array = []
	for id in ids:
		words.append(Tr.word(DB.item_name(int(id))))
	if words.size() <= 1:
		return String(words[0]) if words.size() == 1 else ""
	return Tr.join([Tr.join(words.slice(0, words.size() - 1)), Tr.word(" и "), words[words.size() - 1]], "")


# ------------------------------------------------------------------ ПОКУПАТЕЛЬ

static func customer_name(i: int) -> String:
	return Tr.s(NAMES[posmod(i, NAMES.size())])


## Кличка покупателя словом для Tr.pack.
static func customer_word(i: int) -> String:
	return Tr.word(NAMES[posmod(i, NAMES.size())])


## Вид покупателя номер i для Avatar: окрас, голова, одёжка и «за спиной» — от номера;
## одёжка — по краю, как у жителей (шарфики в снегу, шляпки в грибном лесу).
static func look_of(i: int) -> int:
	var k: int = posmod(i, NAMES.size())
	var coat: int = [2, 4, 6, 7, 8, 9, 10, 11, 13, 14, 0, 3, 5, 12, 2, 8][k]
	var acc: int = int(Village.BIOME_ACC.get(Village.biome, [1, 2, 0, 2, 1, 3, 2, 0][k % 8]))
	return Profile.Look.pack(PackedInt32Array([coat, Avatar.CAT_HEAD0 + k % 4, acc, [3, 1, 3, 0][k % 4]]))


## Цена в половинках рыбки с учётом серии и остатка предыдущей продажи.
## Продавцу нужно знать её до того, как он заберёт заказ со склада.
static func sale_halves(st: Dictionary, price: int, by_seller: bool) -> int:
	return price * mult_halves(int(st["streak"]), by_seller) + int(st["half"])


## Покупатель расплатился (хост). green — успели, пока полоска зелёная: сердечко и серия.
## Итог: {"pay": рыбок, "star": новая звезда (0 — нет), "streak": серия после продажи}.
static func sale(uid: int, price: int, green: bool, by_seller: bool = false) -> Dictionary:
	var st: Dictionary = state(uid)
	var star0: int = stars(int(st["hearts"]))
	var units: int = sale_halves(st, price, by_seller)
	st["half"] = units % 2
	st["sold"] = int(st["sold"]) + 1
	if green:
		st["streak"] = int(st["streak"]) + 1
		st["hearts"] = mini(int(st["hearts"]) + 1, int(STAR_HEARTS[STARS_MAX - 1]))
	var star1: int = stars(int(st["hearts"]))
	return {"pay": units / 2, "star": star1 if star1 > star0 else 0, "streak": int(st["streak"])}


## Покупатель ушёл без покупки (хост): серия обрывается; каждый STALL_LEFT_PENALTY-й
## ушедший за день уносит сердечко. id, n и fish — чего он ждал и сколько рыбок заплатил бы:
## по ним итог смены называет причину недобора (shift_line).
## Итог: {"streak": какой была серия, "heart": сняли ли}.
static func walked_away(uid: int, id: int = IDs.I.NONE, n: int = 0, fish: int = 0) -> Dictionary:
	var st: Dictionary = state(uid)
	var was: int = int(st["streak"])
	st["streak"] = 0
	st["half"] = 0
	st["left"] = int(st["left"]) + 1
	if id != IDs.I.NONE:
		_note_gone(st, id, n, fish)
	var heart: bool = int(st["left"]) % Balance.STALL_LEFT_PENALTY == 0 and int(st["hearts"]) > 0
	if heart:
		st["hearts"] = int(st["hearts"]) - 1
	return {"streak": was, "heart": heart}
