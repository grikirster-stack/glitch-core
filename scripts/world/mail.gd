class_name Mail
extends RefCounted
## Хозяйство, этап 4 (docs/workers.md § 5): почтовая ракета — торговля с другими краями.
## Потребители живут там, куда летает котолёт, но летит не герой, а маленькая ракета: мир
## и сервер остаются на месте.
##
##   * На площадке — три заказа от трёх других краёв: что привезти и сколько рыбок заплатят.
##   * На рассвете ракета забирает заказанное из сундуков рядом и улетает; старт стоит
##     MAIL_FUEL угля. На следующем рассвете возвращается: рыбки — в почтовый ящик (и дальше в
##     копилку рядом), с ними — письмо. Сундуки — все, что видит площадка (как у верстака:
##     Workplace.chests_near, и ящики червя тоже): червь носит уголь в ящик червя —
##     почта отправляет его сама. Раньше брала только из ближайшего: рядом два сундука —
##     и не понять, в какой класть.
##   * Спрос живой: привёз товар — завтра за него платят на пятую часть меньше (не ниже 60 %);
##     не возил — цена растёт на десятую в день, до полутора. Возить выгодно разное.
##   * Доверие края растёт с каждым выполненным заказом: заказы становятся крупнее.
##
##   * Мир созвездия (ADR-009 § 7, этап К5): если соседу другого мира чего-то не хватает, один
##     из заказов дня — от этого мира. Ракета увозит товар туда по-настоящему: посылка ложится
##     в папку созвездия (Links.send_parcel), и мир-получатель кладёт её в сундук своего соседа.
##
## Здесь — правила и числа. Состояние хозяина — в Farm.state(uid)["mail"] (сохранение мира),
## рисунок и подсказки — в постройке (MailPad). Считает хост.

## Что просит край: [предмет, сколько, рыбок]. Рыбка — примерно за 15 секунд труда в товаре
## (сверяет tools/economy_audit.py на всех краях). Плод — местный для мира, откуда везут.
const GOODS: Dictionary = {
	Biomes.MEADOW: [[IDs.I.CRYSTAL, 10, 4], [IDs.I.IRON_INGOT, 6, 4], [IDs.I.GLASS, 20, 4]],
	Biomes.SNOW: [[IDs.I.LOG, 30, 4], [IDs.I.COAL, 20, 4], [IDs.I.APPLE, 20, 4]],
	Biomes.MUSHROOM: [[IDs.I.STONE, 38, 4], [IDs.I.COPPER_INGOT, 9, 4], [IDs.I.LAMP, 7, 4]],
	Biomes.CITY: [[IDs.I.APPLE, 20, 4], [IDs.I.CHERRY, 20, 4], [IDs.I.FLOWER, 30, 4]],
	Biomes.MOUNTAINS: [[IDs.I.APPLE, 20, 4], [IDs.I.LOG, 30, 4], [IDs.I.COAL, 20, 4]],
	Biomes.HELL: [[IDs.I.LAMP, 7, 4], [IDs.I.GLASS, 20, 4], [IDs.I.STONE, 38, 4]],
	Biomes.FOREST: [[IDs.I.LAMP, 7, 4], [IDs.I.IRON_INGOT, 6, 4], [IDs.I.GLASS, 20, 4]],
	Biomes.BONES: [[IDs.I.LOG, 30, 4], [IDs.I.LAMP, 7, 4], [IDs.I.APPLE, 20, 4]],
}
# i18n: таблица — имена переводит показ (доска хозяйства: Tr.s)
## Кому (дательный падеж): «Снегу нужно…».
const TO: Dictionary = {
	Biomes.MEADOW: "Мурграду", Biomes.SNOW: "Снегу", Biomes.MUSHROOM: "Грибному лесу",
	Biomes.CITY: "Городу котиков", Biomes.MOUNTAINS: "Горам", Biomes.HELL: "Адскому краю",
	Biomes.FOREST: "Ёлочному лесу", Biomes.BONES: "Костяному краю",
}
# i18n: таблица — имя переводит получатель строки хозяину (from_word)
## Откуда письмо (родительный падеж): «Письмо из…».
const FROM: Dictionary = {
	Biomes.MEADOW: "Мурграда", Biomes.SNOW: "Снега", Biomes.MUSHROOM: "Грибного леса",
	Biomes.CITY: "Города котиков", Biomes.MOUNTAINS: "Гор", Biomes.HELL: "Адского края",
	Biomes.FOREST: "Ёлочного леса", Biomes.BONES: "Костяного края",
}
# i18n: таблица — письмо переводит получатель строки хозяину (MailPad._dawn)
## Письма края: по одному за рейс, по кругу. В них — жизнь края и что стало с посылкой.
const LETTERS: Dictionary = {
	Biomes.MEADOW: ["Бабушка Мурлыка читает твои письма вслух у фонтана.",
		"Рыжик сковал подкову на удачу — пусть ракета летает ровно.",
		"Мятка сплела венок и повесила его на почтовый ящик.",
		"Звёздочка видела твою ракету в телескоп и загадала желание."],
	Biomes.SNOW: ["Спасибо! Печка тёплая, мурчим всей избушкой.",
		"Уголёк передаёт привет: он катается на санках с горки у курорта.",
		"У нас метель, а с твоей посылкой в домиках светло.",
		"Котята слепили снежного кота и назвали его в твою честь."],
	Biomes.MUSHROOM: ["Из твоей посылки вышел мостик через ручей — приходи гулять!",
		"Сделали колокольчик: теперь слышно, когда суп готов.",
		"Грибы светятся ярче, когда мы поём. Проверено!",
		"Бабушка сварила суп на всех и велела кланяться."],
	Biomes.CITY: ["Всё разошлось за утро: у пекарни очередь до самого фонтана!",
		"Пирог удался. Кусочек летит к тебе… ой, уже съели.",
		"На празднике твоё имя читали с трамвая.",
		"Теперь на каждом подоконнике что-то от тебя."],
	Biomes.MOUNTAINS: ["Наверху растут одни ёлочки — твоя посылка спасла ужин!",
		"Кузня гудит: спасибо за припасы.",
		"С вершины видно твою ракету — машем ей лапой.",
		"Эхо в ущелье теперь мурлычет."],
	Biomes.HELL: ["Развесили всё вдоль улицы — дым больше не страшен.",
		"Теперь видно лаву из окна и не жарко.",
		"Огненные котики говорят спасибо. Они, оказывается, вежливые.",
		"У нас тепло. Даже слишком. Присылай ещё!"],
	Biomes.FOREST: ["Развесили фонари по тропинкам — под ёлками больше не страшно.",
		"Ели шумят тебе «спасибо» — мы проверили, так и шумят.",
		"Из твоей посылки вышли новые топоры — поленница до крыши!",
		"Собрали корзину боровиков и сварили суп за твоё здоровье."],
	Biomes.BONES: ["Из твоих брёвен вышли подпорки — раскоп в обрыве больше не осыпается.",
		"С фонарями в пещере нашли ещё один позвонок. Скелет растёт!",
		"Ветер принёс песок прямо в почтовый ящик. Письмо, кажется, тоже чуть-чуть песочное.",
		"Котята построили из костей горку. Взрослые велели разобрать — это же находка!"],
}

## Заказ настоящего мира созвездия: у края вместо имени — WORLD и имя мира в созвездии
## («@glade»). Что такой мир может попросить: предмет → [сколько в заказе, рыбок] — те же ~15 с
## труда за рыбку (сверяет tools/economy_audit.py). Свои блоки мира и машины, которых не
## сделать в любом краю, сюда не входят.
const WORLD: String = "@"
const WORLD_GOODS: Dictionary = {
	IDs.I.RUBBER: [10, 4], IDs.I.GLASS: [20, 4], IDs.I.LAMP: [7, 4], IDs.I.COAL: [20, 4], IDs.I.LOG: [30, 4],
	IDs.I.STONE: [30, 4], IDs.I.MUSH_CAP: [30, 4], IDs.I.PANEL: [50, 4], IDs.I.PLATE: [10, 4],
	IDs.I.EMBER: [3, 4], IDs.I.CLOCKWORK: [2, 4],
}
## Чего ждёт сосед мира — в его карточке не больше стольких строк.
const WORLD_ASKS: int = 3
## Чего у соседа мира в избытке (обмен, #1078) — в карточке не больше стольких строк.
const WORLD_GIVES: int = 2
## Обмен: какую долю рыбок заказа мира сосед того мира платит своим излишком.
const BARTER_SHARE: float = 0.5
## Обмен: с какой точностью излишек набирает цену своей части рыбок. Целым числом вещей точнее
## не набрать — этим излишком не платят: заводной котик за рыбку стоил бы вдвое дороже почты.
const BARTER_SLACK: float = 0.25
## Письмо края о зелье (#908): раньше за четыре мышиных зелья Грибной лес отвечал «Из твоей
## посылки вышел мостик через ручей». Одно на все края и зелья: край пишет о превращениях.
# i18n: таблица
const POTION_LETTER: String = "Зелье попробовали всем двором: котята до рассвета играли в превращения. Спасибо!"
## Письма из мира созвездия: «{keeper}» — имя его соседа. Род имени неизвестен — без «он».
# i18n: таблица
const WORLD_LETTERS: Array = ["{keeper}: спасибо! Посылка уже в деле.", "{keeper} передаёт привет: всё пригодилось.",
		"{keeper} говорит «Мяу!» — это значит «спасибо».", "Твоя посылка уже на месте — прилетай посмотреть!"]


## waiting и barter_waiting — заработанные рыбки, ещё не поместившиеся в ящике.
## potion — в какой день на доске был последний заказ зелья края (−1 — не было).
## brewed — ракета в пути везёт зелье тому краю, от которого придёт письмо (POTION_LETTER).
static func fresh() -> Dictionary:
	return {"day": -1, "orders": [], "away": false, "due": 0, "from": [], "till": 0,
			"waiting": 0, "barter_waiting": 0, "demand": {}, "trust": {},
			"cell": Vector2i(-1, -1), "sent": 0, "inbox": [], "news": [], "potion": -1, "brewed": false}


## Почтовое состояние игрока uid (внутри его хозяйства).
static func state(uid: int) -> Dictionary:
	var farm: Dictionary = Farm.state(uid)
	if not (farm.get("mail") is Dictionary):
		farm["mail"] = fresh()
	return farm["mail"]


## Состояние из файла: только известные поля и разумные числа.
static func clean(v) -> Dictionary:
	var out: Dictionary = fresh()
	if not (v is Dictionary):
		return out
	out["day"] = int(v.get("day", -1))
	out["away"] = bool(v.get("away", false))
	out["due"] = clampi(int(v.get("due", 0)), 0, 999)
	out["till"] = clampi(int(v.get("till", 0)), 0, Balance.MAIL_TILL)
	out["waiting"] = maxi(0, int(v.get("waiting", 0)))
	out["barter_waiting"] = maxi(0, int(v.get("barter_waiting", 0)))
	out["sent"] = maxi(0, int(v.get("sent", 0)))
	out["potion"] = maxi(-1, int(v.get("potion", -1)))
	out["brewed"] = v.get("brewed", false) is bool and bool(v.get("brewed", false))
	if v.has("drip_left"):   # почта соседей ярмарки (drips): сколько ещё зачислить в эту смену
		out["drip_left"] = clampi(int(v.get("drip_left", 0)), 0, 999)
	if v.get("cell") is Vector2i:
		out["cell"] = v["cell"]
	if v.get("orders") is Array:
		for e in v["orders"]:
			if not (e is Array) or (e as Array).size() < 4 or not DB.item_defs.has(int(e[1])) \
					or (out["orders"] as Array).size() >= Balance.MAIL_ORDERS:
				continue
			var who: String = String(e[0])
			if GOODS.has(who) or (is_world(who) and WORLD_GOODS.has(int(e[1]))):
				var row: Array = [who, int(e[1]), clampi(int(e[2]), 1, 99), clampi(int(e[3]), 0, 99)]
				# Заказ мира с обменом: чем расплатится его сосед — предмет, сколько, на сколько рыбок.
				if is_world(who) and (e as Array).size() >= 7 and WORLD_GOODS.has(int(e[4])):
					row.append_array([int(e[4]), clampi(int(e[5]), 1, 255), clampi(int(e[6]), 1, 99)])
				out["orders"].append(row)
	if v.get("from") is Array:
		for b in v["from"]:
			if GOODS.has(String(b)) or is_world(String(b)):
				out["from"].append(String(b))
	if v.get("demand") is Dictionary:
		for id in v["demand"]:
			out["demand"][int(id)] = clampf(float(v["demand"][id]), Balance.MAIL_DEMAND_MIN, Balance.MAIL_DEMAND_MAX)
	if v.get("trust") is Dictionary:
		for b in v["trust"]:
			if GOODS.has(String(b)) or is_world(String(b)):
				out["trust"][String(b)] = clampi(int(v["trust"][b]), 0, 9999)
	if v.get("inbox") is Array:
		for e in v["inbox"]:
			if e is Array and (e as Array).size() == 2 and DB.item_defs.has(int(e[0])) and int(e[1]) > 0:
				out["inbox"].append([int(e[0]), clampi(int(e[1]), 1, 999)])
	if v.get("news") is Array:
		for s in v["news"]:
			out["news"].append(String(s).left(200))
		while (out["news"] as Array).size() > 4:
			out["news"].remove_at(0)   # как в receive_back: свежие новости — последние
	return out


# ------------------------------------------------------------------ МИРЫ СОЗВЕЗДИЯ

## Заказ от мира созвездия, а не от края.
static func is_world(from: String) -> bool:
	return from.begins_with(WORLD) and from.length() > 1 and Links.slug(from.substr(1)) == from.substr(1)


## Имя мира в созвездии из «@glade» ("" — это край).
static func world_id(from: String) -> String:
	return from.substr(1) if is_world(from) else ""


## Можно ли такое попросить почтой из другого мира: [сколько в заказе, рыбок] ([] — нельзя).
static func world_good(id: int) -> Array:
	return WORLD_GOODS.get(id, [])


## Название мира созвездия по его карточке; карточки нет — его имя в созвездии.
static func world_name(wid: String) -> String:
	return String(Links.neighbor(wid).get("name", wid))


## Сосед мира созвездия по карточке ("" — неизвестен).
static func world_keeper(wid: String) -> String:
	return String(Links.neighbor(wid).get("keeper", ""))


## Кому везут: «Снегу», «Миру «Поляна Попрыгуна»».
static func to_text(from: String) -> String:
	if is_world(from):
		return Tr.s("Миру «%s»") % WorldPack.shown(world_name(world_id(from)))
	return String(TO.get(from, ""))


## Откуда письмо: «Снега», «мира «Поляна Попрыгуна»».
static func from_text(from: String) -> String:
	if is_world(from):
		return Tr.s("мира «%s»") % WorldPack.shown(world_name(world_id(from)))
	return String(FROM.get(from, ""))


## Кому везут — для Tr.pack: имя края переведёт тот, кому строку покажут; мир созвездия — со
## своим названием как есть.
static func to_word(from: String) -> String:
	if is_world(from):
		return Tr.pack("Миру «%s»", [Tr.word(world_name(world_id(from)))])
	return Tr.word(String(TO.get(from, "")))


## Откуда письмо — для Tr.pack (from_text).
static func from_word(from: String) -> String:
	if is_world(from):
		return Tr.pack("мира «%s»", [Tr.word(world_name(world_id(from)))])
	return Tr.word(String(FROM.get(from, "")))


## Каким краем отмечен заказ на доске: край — он сам, мир — биом из его карточки.
static func biome_of(from: String) -> String:
	if is_world(from):
		return String(Links.neighbor(world_id(from)).get("biome", Biomes.MEADOW))
	return from


## Письмо из мира созвездия номер n (по кругу): спасибо от его соседа.
static func world_letter(wid: String, n: int) -> String:
	var keeper: String = world_keeper(wid)
	var line: String = Tr.s(String(WORLD_LETTERS[posmod(n, WORLD_LETTERS.size())]))
	return line.replace("{keeper}", WorldPack.shown(keeper) if keeper != "" else Tr.s("Сосед"))


## То же для Tr.pack: письмо и имя соседа переведёт тот, кому строку покажут (соседей наших миров
## зовут по каталогу, имя из чужого файла мира — как есть).
static func world_letter_word(wid: String, n: int) -> String:
	var keeper: String = world_keeper(wid)
	return Tr.pack(String(WORLD_LETTERS[posmod(n, WORLD_LETTERS.size())]),
			{"keeper": Tr.word(keeper) if keeper != "" else Tr.word("Сосед")})


## Заказ дня от мира созвездия ([] — сегодня такого нет): из того, чего ждут соседи живых миров
## той же версии (Links.offers), по жребию дня. Товар из taken (он уже в заказах краёв) не
## повторяется. Размер — по доверию мира, как у края, но не больше, чем там ждут; рыбки — за
## то, что везут.
static func world_order(seed: int, trust: Dictionary, taken: Array) -> Array:
	var offers: Array = []
	for o in Links.offers():
		if not taken.has(int(o["item"])) and not world_good(int(o["item"])).is_empty():
			offers.append(o)
	if offers.is_empty():
		return []
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([seed, "world"])
	var pick: Dictionary = offers[rng.randi() % offers.size()]
	var g: Array = world_good(int(pick["item"]))
	var key: String = WORLD + String(pick["id"])
	var k_trust: float = trust_k(int(trust.get(key, 0)))
	var full_n: int = int(ceil(float(int(g[0])) * k_trust))
	var full_fish: int = int(floor(float(int(g[1])) * k_trust))
	var n: int = clampi(int(pick["n"]), 1, full_n)
	var fish: int = maxi(1, roundi(float(full_fish) * float(n) / float(full_n)))
	# Обмен: часть рыбок сосед того мира платит излишком — в строке заказа остаются рыбки без неё.
	var tail: Array = barter(String(pick["id"]), int(pick["item"]), fish)
	if not tail.is_empty():
		return [key, int(pick["item"]), n, fish - int(tail[2])] + tail
	return [key, int(pick["item"]), n, fish]


## Обмен (ADR-009 § 7, «Обмен излишками», #1078): у соседа мира wid есть излишек — часть рыбок
## заказа (BARTER_SHARE) он платит им. Итог — хвост строки заказа [предмет, сколько, на сколько
## рыбок]; рыбки самого заказа (четвёртое поле) — уже без этой части; [] — обмена нет: излишка
## нет, он тот же, что заказан, или рыбок слишком мало, чтобы делить. Сколько излишка — по цене
## почты (WORLD_GOODS: партия за столько-то рыбок, barter_n), но не больше, чем у соседа лишнего.
static func barter(wid: String, item: int, fish: int) -> Array:
	var part: int = int(floor(float(fish) * BARTER_SHARE))
	if part < 1:
		return []
	for g in Links.gives_of(wid):
		var give: int = int(g[0])
		var lot: Array = world_good(give)
		if give == item or lot.is_empty():
			continue
		var n: int = barter_n(lot, part)
		if n < 1 or n > int(g[1]):
			continue
		return [give, n, part]
	return []


## Сколько вещей партии lot ([сколько, рыбок], WORLD_GOODS) стоят part рыбок по цене почты; 0 —
## целым числом вещей цену не набрать точнее BARTER_SLACK (сверяет tools/economy_audit.py).
static func barter_n(lot: Array, part: int) -> int:
	var exact: float = float(int(lot[0])) * float(part) / float(int(lot[1]))
	var n: int = roundi(exact)
	if n < 1 or absf(float(n) - exact) > exact * BARTER_SLACK:
		return 0
	return n


## Обмен в заказе: {item, n, fish} — чем и на сколько рыбок расплатится сосед мира; {} — обмена нет.
static func barter_of(order: Array) -> Dictionary:
	if order.size() < 7:
		return {}
	return {"item": int(order[4]), "n": int(order[5]), "fish": int(order[6])}


## Расплата соседа мира world_name пришла игроку uid (Links.deliver_parcels; обмен, #1078): items —
## его излишек, fish — рыбки вместо него. Вещи ждут в почтовом ящике, пока почтовая площадка
## хозяина не разложит их по сундукам (MailPad); рыбки — сразу в ящик. Что сказать хозяину — в
## news: скажет площадка.
static func receive_back(uid: int, world_name: String, items: Array, fish: int) -> void:
	if uid < 0:
		return
	var st: Dictionary = state(uid)
	var inbox: Array = st["inbox"]
	for e in items:
		var item: int = int(e[0])
		var n: int = int(e[1])
		if not DB.item_defs.has(item) or n <= 0:
			continue
		var merged: bool = false
		for row in inbox:
			if int(row[0]) == item:
				row[1] = mini(999, int(row[1]) + n)
				merged = true
		if not merged:
			inbox.append([item, mini(999, n)])
	var news: Array = st["news"]
	if not items.is_empty():
		news.append(Tr.pack("Мир «%s» доплатил за посылку: %s. Ищи у почтовой площадки.", [world_name, items_word(items)]))
	if fish > 0:
		st["barter_waiting"] += fish
		settle_till(uid, st)
		news.append(Tr.pack("Мир «{world}» доплатил за посылку рыбками: {n} {fish} — излишка у соседа не нашлось.",
				{"world": world_name, "n": fish, "fish": Tr.plural(fish, ["рыбка", "рыбки", "рыбок"])}))
	while news.size() > 4:
		news.remove_at(0)


## Заказ мира с обменом улетел, а посылка в тот мир не ушла (папка созвездия не приняла):
## расплатиться излишком соседу не за что — его часть рыбок привезёт ракета вместе с остальными.
static func barter_unsent(uid: int, order: Array) -> void:
	var deal: Dictionary = barter_of(order)
	if uid < 0 or deal.is_empty():
		return
	var st: Dictionary = state(uid)
	st["due"] = mini(999, int(st["due"]) + int(deal["fish"]))


## «Камень × 15, Уголь × 6» для Tr.pack: названия вещей переведёт тот, кому строку покажут.
static func items_word(items: Array) -> String:
	var parts: Array = []
	for e in items:
		parts.append(Farm.order_word(int(e[0]), int(e[1])))
	return String(parts[0]) if parts.size() == 1 else Tr.join(parts)


# ------------------------------------------------------------------ ДОВЕРИЕ И СПРОС

## Уровень доверия края по числу выполненных заказов: 0, 1 или 2.
static func trust_level(count: int) -> int:
	var lvl: int = 0
	for need in Balance.MAIL_TRUST:
		if count >= int(need):
			lvl += 1
	return lvl


## Во сколько раз крупнее заказы края при доверии count.
static func trust_k(count: int) -> float:
	return float(Balance.MAIL_TRUST_K[trust_level(count)])


## Спрос на предмет id: 1 — обычная цена.
static func demand(st: Dictionary, id: int) -> float:
	return float((st["demand"] as Dictionary).get(id, 1.0))


## Сколько рыбок заплатят за заказ ценой price при спросе m.
static func payout(price: int, m: float) -> int:
	return maxi(1, roundi(float(price) * m))


## Привезли предмет id: завтра за него платят меньше.
static func demand_drop(m: float) -> float:
	return maxf(Balance.MAIL_DEMAND_MIN, m * Balance.MAIL_DEMAND_DROP)


## Не возили: цена подрастает.
static func demand_rise(m: float) -> float:
	return minf(Balance.MAIL_DEMAND_MAX, m + Balance.MAIL_DEMAND_RISE)


# ------------------------------------------------------------------ ЗАКАЗЫ

## Предметы, которые вообще спрашивают в мире biome_here (для спроса и ревизии экономики).
static func all_items(biome_here: String) -> Array:
	var out: Array = []
	for b in Biomes.ORDER:
		if b == biome_here:
			continue
		for g in GOODS[b]:
			var id: int = Biomes.local_item(biome_here, int(g[0]))
			if not out.has(id):
				out.append(id)
	return out


## Заказы дня: MAIL_ORDERS краёв (кроме своего), от каждого — один товар из его списка,
## размером по доверию. [[край, предмет, сколько, рыбок], …]. Тот же seed — те же заказы.
static func make_orders(seed: int, biome_here: String, trust: Dictionary) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed
	var others: Array = []
	for b in Biomes.ORDER:
		if b != biome_here:
			others.append(b)
	for i in range(others.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var t: String = others[i]
		others[i] = others[j]
		others[j] = t
	var out: Array = []
	var used: Dictionary = {}
	for b in others:
		if out.size() >= Balance.MAIL_ORDERS:
			break
		var pool: Array = GOODS[b]
		var start: int = rng.randi() % pool.size()
		# Два края не просят в один день одно и то же: берём следующий товар из списка.
		for k in pool.size():
			var g: Array = pool[(start + k) % pool.size()]
			var id: int = Biomes.local_item(biome_here, int(g[0]))
			if used.has(id):
				continue
			used[id] = true
			var k_trust: float = trust_k(int(trust.get(b, 0)))
			out.append([b, id, int(ceil(float(int(g[1])) * k_trust)), int(floor(float(int(g[2])) * k_trust))])
			break
	return out


## Зелье края по почте (ADR-029 § 20): рецепт мира найден (known), и с прошлого заказа зелья
## прошло не меньше MAIL_POTION_EVERY дней.
static func potion_due(st: Dictionary, day: int, known: bool) -> bool:
	if not known:
		return false
	var last: int = int(st.get("potion", -1))
	return last < 0 or day - last >= Balance.MAIL_POTION_EVERY


## Заказ зелья края от края b: зелье этого мира (Brew.potion_of), число и плата — свои.
static func potion_order(b: String) -> Array:
	return [b, Brew.potion_of(World.biome), Balance.MAIL_POTION_COUNT, Balance.MAIL_POTION_FISH]


## Зелье ли этого края просят в заказе o.
static func is_potion_order(o: Array) -> bool:
	return o.size() >= 2 and Brew.is_potion(int(o[1]))


static func _seed(uid: int, day: int) -> int:
	return hash([World.world_seed, uid, day, "mail"])


## На сколько прошлых дней назад смотрит set_out: её товар просят в 41–60 % дней (замер на всех краях).
const EVE_DAYS: int = 40


## Двор соседа ярмарки встаёт сегодня (day), а посылку его хозяин собрал вчера (FairYards.establish):
## ракета уже в пути и вернётся с оплатой на первом рассвете. Вчерашние заказы могут просить не то,
## что лежит в сундуках chests, — тогда накануне на доске висели заказы ближайшего прошлого дня,
## который они закрывают. Без этого посылка не уходила в 25 мирах из 48, и первая смена давала
## Ириске 0 очков, а в 16 из 48 — обе первые (#1516). Итог — как у dawn.
static func set_out(uid: int, day: int, chests) -> Dictionary:
	dawn(uid, day - 1, chests)
	var st: Dictionary = state(uid)
	for back in range(2, EVE_DAYS):
		if ready(st["orders"], chests).has(true):
			break
		st["orders"] = make_orders(_seed(uid, day - back), World.biome, st["trust"])
	return dawn(uid, day, chests)


## «Бревно × 30».
static func order_text(order: Array) -> String:
	return "%s × %d" % [DB.item_name(int(order[1])), int(order[2])]


## То же для Tr.pack: название вещи переведёт тот, кому строку покажут.
static func order_word(order: Array) -> String:
	return Farm.order_word(int(order[1]), int(order[2]))


## Письмо края b номер n (по кругу).
static func letter(b: String, n: int) -> String:
	var list: Array = LETTERS.get(b, [])
	return String(list[posmod(n, list.size())]) if not list.is_empty() else ""


# ------------------------------------------------------------------ РАССВЕТ

## Сундуки площадки списком: массив как есть, один сундук — список из него, null — пусто.
static func chest_list(chests) -> Array:
	if chests is Array:
		return chests
	return [chests] if chests != null and is_instance_valid(chests) else []


## Сколько предмета id в сундуках.
static func _count(chests: Array, id: int) -> int:
	var n: int = 0
	for chest in chests:
		for s in (chest as Chest).slots:
			if not s.is_empty() and s.id == id:
				n += s.count
	return n


## Забрать n предметов id из сундуков, ближние первыми. В touched дописывает сундуки, из
## которых что-то взято (по сети едет их новое содержимое).
static func _take(chests: Array, id: int, n: int, touched: Array) -> void:
	var left: int = n
	for chest in chests:
		if left <= 0:
			break
		var was: int = left
		for s in (chest as Chest).slots:
			if left <= 0:
				break
			if not s.is_empty() and s.id == id:
				left -= s.take(left)
		if left != was:
			(chest as Chest).queue_redraw()
			if not touched.has(chest):
				touched.append(chest)


## Какие заказы сундуки закрывают прямо сейчас: массив bool по заказам. chests — сундук или
## список сундуков (вместе). Один предмет в двух заказах делится по порядку; топливо на старт
## (MAIL_FUEL угля) держится в запасе.
static func ready(orders: Array, chests) -> Array:
	var list: Array = chest_list(chests)
	var out: Array = []
	var spent: Dictionary = {IDs.I.COAL: Balance.MAIL_FUEL}
	for o in orders:
		var id: int = int(o[1])
		var ok: bool = not list.is_empty() and _count(list, id) - int(spent.get(id, 0)) >= int(o[2])
		if ok:
			spent[id] = int(spent.get(id, 0)) + int(o[2])
		out.append(ok)
	return out


## Хватает ли в сундуках угля на старт.
static func fuel_ok(chests) -> bool:
	return _count(chest_list(chests), IDs.I.COAL) >= Balance.MAIL_FUEL


## Чего не хватает заказам почтового состояния st, которые сундуки chests не закрывают (ready):
## [[край, предмет, сколько не хватает, рыбок за заказ], …] — причина недобора в итоге смены
## (Farm.shortfall). Запас делится по порядку заказов, как в ready: готовым — целиком,
## неготовым — что осталось; уголь на старт — в запасе.
static func shortage(st: Dictionary, chests) -> Array:
	var list: Array = chest_list(chests)
	var orders: Array = st.get("orders", [])
	var ok: Array = ready(orders, list)
	var spent: Dictionary = {IDs.I.COAL: Balance.MAIL_FUEL}
	for i in orders.size():
		if bool(ok[i]):
			spent[int(orders[i][1])] = int(spent.get(int(orders[i][1]), 0)) + int(orders[i][2])
	var out: Array = []
	for i in orders.size():
		if bool(ok[i]):
			continue
		var o: Array = orders[i]
		var id: int = int(o[1])
		var have: int = clampi(_count(list, id) - int(spent.get(id, 0)), 0, int(o[2]))
		spent[id] = int(spent.get(id, 0)) + have
		out.append([String(o[0]), id, int(o[2]) - have, payout(int(o[3]), demand(st, id))])
	return out


## Осторожный прогноз для ярмарки: только выручка рейсов, которая влезет в ящик сейчас. У почты
## соседей (drips) — та часть, что зачислится в эту смену.
static func expected_route_payment(st: Dictionary, uid: int = 0) -> int:
	var earning: int = int(st["waiting"])
	if st["away"]:
		earning += int(st["due"])
	if drips(uid):
		earning = drip_share(earning)
	return mini(earning, Balance.MAIL_TILL - int(st["till"]))


## Почта соседей ярмарки (Снежок, Ириска; ADR-034, «Ровные смены соседей») зачисляет выручку не
## разом: на каждом рассвете — половину того, что ждёт зачисления (с округлением вверх), остаток —
## на следующих. Всего рыбок столько же, цены и заказы прежние. Замер fair_yard_balance (#1516):
## ракета Ириски возвращается раз в два дня, и выручка рейса падала в одну смену — смены скакали
## 9 / 18–27. В среднем она слабее двора с прудом и прилавком (15,9 очка против 18), но удачная
## смена брала раунд, и Ириска выигрывала у него 3 вражды из 4. Почта игроков не меняется.
const DRIP := true


static func drips(uid: int) -> bool:
	return DRIP and (uid == NetCodec.FAIR_TRADER_UID or uid == NetCodec.FAIR_FISHER_UID)


## Сколько из total рыбок зачислить на этом рассвете: половину, с округлением вверх. Пробовали «не
## меньше трёх» (бонус дела с трёх рыбок): средний счёт Ириски прежний, но рейс в шесть рыбок
## по-прежнему падал по три в соседние смены, и у двора с прудом и прилавком она снова брала 3
## вражды из 4. С половиной — 1 из 4; цена — бонус дела в дни плохой торговли (ADR-034).
static func drip_share(total: int) -> int:
	return (maxi(0, total) + 1) / 2


## Оплата рейса на следующий рассвет и сколько войдёт при нынешнем заполнении ящика.
## Уже вернувшиеся рейсы и доплаты не часть нового рейса. Перевод в копилку может дать
## больше места, но в пробе его не обещаем. Заказы на земле ещё не оплачиваются завтра.
static func scheduled_return(st: Dictionary, day: int) -> Vector2i:
	if not bool(st.get("away", false)) or int(st.get("day", -1)) != day:
		return Vector2i.ZERO
	var due: int = int(st["due"])
	var room: int = maxi(0, Balance.MAIL_TILL - int(st["till"]) - int(st["waiting"]))
	room = maxi(0, room - int(st["barter_waiting"]))
	return Vector2i(due, mini(due, room))


## Положить заработанное в ящик, когда есть место. Рыбки рейса считаются при зачислении,
## а разовая доплата другого мира по-прежнему не входит в зачёт. Перевод и выдача повторно не считаются.
static func settle_till(uid: int, st: Dictionary) -> void:
	var room: int = Balance.MAIL_TILL - int(st["till"])
	if room <= 0:
		return
	var route: int = mini(room, int(st["waiting"]))
	if drips(uid):   # почта соседей: не больше доли этого рассвета (dawn ставит drip_left)
		route = mini(route, int(st.get("drip_left", 0)))
	var barter: int = mini(room - route, int(st["barter_waiting"]))
	if route == 0 and barter == 0:
		return
	if drips(uid):
		st["drip_left"] = int(st.get("drip_left", 0)) - route
	st["waiting"] -= route
	st["barter_waiting"] -= barter
	st["till"] += route + barter
	if route > 0:
		Farm.note(uid, "mail", route)
		Game.fair.record(uid, "mail", route)
	elif bool(st["away"]):
		Game.fair.mail_view_changed(uid)


## Рассвет на почтовой площадке игрока uid (хост): ракета возвращается с рыбой и письмом,
## забирает из сундуков chests (сундук или список) вчерашние заказы и улетает, на доске —
## новые заказы.
## Итог: {"back": рыбок привезла (−1 — не летала), "letter": текст письма (в "letter_word" — оно
## же для Tr.pack: переведёт хозяин площадки), "from": край письма,
## "sent": [заказы, что улетели], "why": "" | "fuel" (нет угля) | "empty" (нет товара) | "full" (нет места),
## "waiting": рыбки рейса, которые пока не поместились в ящике,
## "chests": [сундуки, из которых ракета что-то взяла], "new": [края, которым посылка улетела
## впервые — отметка в книге товаров, Farm.book_of]}.
static func dawn(uid: int, day: int, chests) -> Dictionary:
	var st: Dictionary = state(uid)
	var list: Array = chest_list(chests)
	var res: Dictionary = {"back": -1, "letter": "", "letter_word": "", "from": "", "sent": [], "why": "", "chests": [],
			"new": [], "waiting": 0}
	if int(st["day"]) == day:
		return res
	var first: bool = int(st["day"]) < 0
	# 1. Возвращение.
	if bool(st["away"]):
		res["back"] = int(st["due"])
		st["waiting"] += int(st["due"])
		var from: Array = st["from"]
		if not from.is_empty():
			var b: String = String(from[0])
			res["from"] = b
			var nth: int = int((st["trust"] as Dictionary).get(b, 1)) - 1
			res["letter"] = world_letter(world_id(b), nth) if is_world(b) else letter(b, nth)
			res["letter_word"] = world_letter_word(world_id(b), nth) if is_world(b) else Tr.word(letter(b, nth))
			# Этому краю ракета возила зелье — письмо о нём, а не очередное по кругу.
			if bool(st.get("brewed", false)) and not is_world(b):
				res["letter"] = POTION_LETTER
				res["letter_word"] = Tr.word(POTION_LETTER)
		st["away"] = false
		st["due"] = 0
		st["from"] = []
		st["brewed"] = false
	if drips(uid):
		st["drip_left"] = drip_share(int(st["waiting"]))
	settle_till(uid, st)
	res["waiting"] = st["waiting"]

	# 2. Старт со вчерашними заказами. При полном ящике не тратим даже топливо.
	var delivered: Dictionary = {}
	var orders: Array = st["orders"]
	if not first and not orders.is_empty():
		var ok: Array = ready(orders, list)
		if not ok.has(true):
			res["why"] = "empty"
		elif int(st["till"]) >= Balance.MAIL_TILL:
			res["why"] = "full"
		elif not fuel_ok(list):
			res["why"] = "fuel"
		else:
			var due: int = 0
			for i in orders.size():
				if not bool(ok[i]):
					continue
				var o: Array = orders[i]
				var id: int = int(o[1])
				_take(list, id, int(o[2]), res["chests"])
				due += payout(int(o[3]), demand(st, id))
				delivered[id] = true
				var had: int = int((st["trust"] as Dictionary).get(String(o[0]), 0))
				st["trust"][String(o[0])] = had + 1
				if had == 0 and GOODS.has(String(o[0])) and not (res["new"] as Array).has(String(o[0])):
					(res["new"] as Array).append(String(o[0]))
				# Письмо придёт от первого края рейса: помним, зелье ли он просил.
				if (st["from"] as Array).is_empty():
					st["brewed"] = is_potion_order(o)
				(st["from"] as Array).append(String(o[0]))
				(res["sent"] as Array).append(o)
			_take(list, IDs.I.COAL, Balance.MAIL_FUEL, res["chests"])
			st["away"] = true
			st["due"] = due
			st["sent"] = int(st["sent"]) + 1
	# 3. Спрос: привезённое дешевеет, остальное дорожает.
	var common: Array = all_items(World.biome)
	for id in common:
		var m: float = demand(st, int(id))
		st["demand"][int(id)] = demand_drop(m) if delivered.has(int(id)) else demand_rise(m)
	# Товары миров созвездия: привезённое дешевеет так же, остальное возвращается к обычной цене.
	for id in (st["demand"] as Dictionary).keys():
		if not common.has(int(id)):
			var m2: float = demand(st, int(id))
			st["demand"][int(id)] = demand_drop(m2) if delivered.has(int(id)) else minf(1.0, demand_rise(m2))
	for id in delivered:
		if not common.has(int(id)) and not (st["demand"] as Dictionary).has(int(id)):
			st["demand"][int(id)] = demand_drop(1.0)
	if first:
		st["demand"] = {}   # новая площадка: спрос обычный
	# 4. Новые заказы. Один из них — от настоящего мира созвездия, если там чего-то ждут.
	var fresh_orders: Array = make_orders(_seed(uid, day), World.biome, st["trust"])
	var taken: Array = []
	for i in mini(fresh_orders.size(), Balance.MAIL_ORDERS - 1):
		taken.append(int(fresh_orders[i][1]))
	var wo: Array = world_order(_seed(uid, day), st["trust"], taken)
	if not wo.is_empty():
		if fresh_orders.size() >= Balance.MAIL_ORDERS:
			fresh_orders[fresh_orders.size() - 1] = wo
		else:
			fresh_orders.append(wo)
	# Зелье края (ADR-029 § 20): рецепт мира найден — раз в MAIL_POTION_EVERY дней первый край
	# дня просит зелья вместо своего товара. Заказ мира созвездия, если он есть, — последний.
	if not fresh_orders.is_empty() and GOODS.has(String(fresh_orders[0][0])) \
			and potion_due(st, day, (Game.brew_state & Game.BREW_KNOWN) != 0):
		fresh_orders[0] = potion_order(String(fresh_orders[0][0]))
		st["potion"] = day
	st["orders"] = fresh_orders
	st["day"] = day
	if int(res["back"]) >= 0 or bool(st["away"]):
		Game.fair.mail_view_changed(uid)
	return res
