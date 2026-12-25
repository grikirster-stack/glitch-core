class_name CityBoard
extends RefCounted
## Поручение города (docs/adr/0028-city-board.md; docs/city.md, «Доска ратуши»).
##
## На доске в зале ратуши каждую смену висит одно поручение: городскому мастеру нужно то, что
## растёт и копается в Городе, а казна даёт взамен то, что в городе делают, — пирог, фонари
## или фейерверки. Прочитать — у доски, сдать — у стола с печатью (HouseInterior): случайно
## ничего не отдашь. Какое поручение сегодня — решают номер мира и смена: по кругу, у каждого
## мира круг начинается со своего места.
##
## Халявы нет: поручение повторяется каждую смену, поэтому награда стоит меньше труда, чем то,
## что просят (docs/economy.md, «Поручения города»; метрику проверяет tools/economy_audit.py).
## Это обмен «чего у меня много — на то, что делают в городе», а не заработок. Сверх вещей —
## печать в счёт города и салют над ратушей вечером той же смены.
##
## Поручение одно на мир и на смену: кто первым сдал, тот и получил, остальным доска говорит,
## что город своё уже получил. Считает тот, кто считает мир (хост, одиночная игра):
## Game.city_board_key и Game.city_board_done. Клиенту «выполнено» и счёт приходят в пакете
## GLOBAL, доску он читает сам — на своём языке; сдаёт командой InvOp.ERRAND.

## Поручения по кругу: слова на доске, что и сколько принести, что и сколько дадут взамен.
## Числа — с запасом: фонарь стоит труда по-разному (кристаллы в одном мире лежат мельче, в
## другом глубже — от 18 до 24 секунд за пару), а награда должна быть дешевле сданного в любом.
# i18n: таблица
const ORDERS: Array = [
	{"line": "Фонарщику нужен уголь: фонари в переулках гаснут.", "ask": [IDs.I.COAL, 9], "give": [IDs.I.LAMP, 2]},
	{"line": "Пекарю нужны колоски: мука кончается.", "ask": [IDs.I.WHEAT, 10], "give": [IDs.I.PIE, 1]},
	{"line": "Садовнику нужны цветы: сквер готовят к празднику.", "ask": [IDs.I.FLOWER, 8], "give": [IDs.I.FIREWORK, 6]},
	{"line": "Часовщику нужна медь: шестерёнки часов стёрлись.", "ask": [IDs.I.COPPER_INGOT, 4], "give": [IDs.I.LAMP, 2]},
	{"line": "Плотнику нужны брёвна: он чинит скамейки на площади.", "ask": [IDs.I.LOG, 11], "give": [IDs.I.PIE, 1]},
	{"line": "Стекольщику нужно стекло: в ратуше треснуло окно.", "ask": [IDs.I.GLASS, 9], "give": [IDs.I.LAMP, 2]},
	{"line": "Кондитеру нужны вишни: он печёт пироги для горожан.", "ask": [IDs.I.CHERRY, 8], "give": [IDs.I.PIE, 1]},
	{"line": "Каменщику нужен камень: мостовую размыло дождём.", "ask": [IDs.I.STONE, 9], "give": [IDs.I.FIREWORK, 6]},
]
## Звания города по числу выполненных поручений: [с какого счёта, звание].
# i18n: таблица
const RANKS: Array = [[1, "гость города"], [5, "друг города"], [15, "почётный горожанин"]]
## Салют за выполненное поручение: столько ракет, раз в столько секунд, в стольких px над
## дверью ратуши и не дальше стольких px в стороны. Выше поднимать старт нельзя: хлопок уйдёт за край
## экрана того, кто стоит у двери (FireworkFx.rise).
const SALUTE_SHOTS: int = 7
const SALUTE_GAP: float = 0.3
const SALUTE_LIFT: float = 2.0
const SALUTE_SPREAD: float = 90.0
const COLOR: Color = Color(1.0, 0.86, 0.5)
## Пакет GLOBAL: младшие 15 бит — сколько поручений выполнено, старший — «сегодняшнее выполнено».
const NET_DONE_BIT: int = 0x8000
const NET_COUNT_MASK: int = 0x7FFF


## Ратуша этого мира (null — города нет).
static func hall() -> VillageHouse:
	return World.town_hall if is_instance_valid(World.town_hall) else null


## Есть ли в этом мире поручения: у города есть ратуша. В главе, в мастерской и в своём мире
## сервера доска листает только объявления.
static func active() -> bool:
	if Game.mission != null or Game.creative or WorldPack.active():
		return false
	return hall() != null


## Номер поручения мира seed в смену day (место в ORDERS): по кругу, свой сдвиг у каждого мира.
static func index_of(seed: int, day: int) -> int:
	return posmod(absi(seed) % ORDERS.size() + day - 1, ORDERS.size())


## Номер сегодняшнего поручения.
static func today() -> int:
	return index_of(int(World.world_seed), Game.day_number)


## Сегодняшнее поручение: {"line", "ask", "give"}.
static func order() -> Dictionary:
	return ORDERS[today()]


## Ключ поручения этой смены этого мира.
static func key() -> String:
	return "%d:%d" % [int(World.world_seed), Game.day_number]


## Сегодняшнее поручение уже выполнено.
static func done_today() -> bool:
	return Game.city_board_key == key()


## Есть что нести: поручения в этом мире бывают, и сегодняшнее ещё не выполнено.
static func open() -> bool:
	return active() and not done_today()


## «уголь ×7» — что просят сегодня; «фонарь ×2» — что дадут.
static func ask_text(o: Dictionary = {}) -> String:
	var ord: Dictionary = o if not o.is_empty() else order()
	return CityShop.ware_text(int(ord["ask"][0]), int(ord["ask"][1]))


static func give_text(o: Dictionary = {}) -> String:
	var ord: Dictionary = o if not o.is_empty() else order()
	return CityShop.ware_text(int(ord["give"][0]), int(ord["give"][1]))


## То же словами для Tr.pack: ответ стола с печатью хост шлёт и герою клиента.
static func ask_word(o: Dictionary = {}) -> String:
	var ord: Dictionary = o if not o.is_empty() else order()
	return CityShop.ware_word(int(ord["ask"][0]), int(ord["ask"][1]))


static func give_word(o: Dictionary = {}) -> String:
	var ord: Dictionary = o if not o.is_empty() else order()
	return CityShop.ware_word(int(ord["give"][0]), int(ord["give"][1]))


## Звание города по счёту выполненных поручений ("" — ещё ни одного).
static func rank(done: int) -> String:
	return Tr.shown(rank_word(done))


## То же словом каталога для Tr.pack.
static func rank_word(done: int) -> String:
	var out: String = ""
	for r in RANKS:
		if done >= int(r[0]):
			out = Tr.word(String(r[1]))
	return out


## Что написано на доске сегодня.
static func board_line() -> String:
	if done_today():
		return Tr.s("Поручение города выполнено — спасибо! Вечером над ратушей салют. Завтра на доске будет новое.")
	var ord: Dictionary = order()
	return Tr.f("Поручение города. {line} Принеси к столу с печатью: {ask}. Взамен — {give}.",
			{"line": Tr.s(String(ord["line"])), "ask": ask_text(ord), "give": give_text(ord)})


## Строки для страницы «Мир» журнала: [текст, тон]. Пусто — в этом мире поручений нет.
static func card_rows() -> Array:
	if not active():
		return []
	var out: Array = []
	if done_today():
		out.append([Tr.s("Поручение города выполнено"), "ok"])
	else:
		out.append([Tr.f("Поручение города: {ask} — к столу с печатью в ратуше", {"ask": ask_text()}), "gold"])
	if Game.city_board_done > 0:
		out.append([Tr.f("Поручений города выполнено: {n} — {rank}", {"n": Game.city_board_done,
				"rank": rank(Game.city_board_done)}), "ok"])
	return out


## Ратуша, в зале которой стоит герой p (null — он не в ратуше). И свой герой, и герой
## клиента у хоста — по дому, в который вошёл (Player.guest_house, как CityShop; #1037).
static func hall_of(p) -> VillageHouse:
	if p == null or not is_instance_valid(p) or not p.has_method("guest_house"):
		return null
	var at = p.guest_house()
	if at is VillageHouse and (at as VillageHouse).trade() == "hall":
		return at
	return null


## Сдать сегодняшнее поручение героем p (одиночная, хост; герою клиента — по InvOp.ERRAND).
## seen — номер поручения, которое герой читал на доске (−1 — не сверять): смена могла
## смениться, пока он шёл к столу. Итог: {"ok": принято, "text": что сказать}.
static func hand_in(p, seen: int = -1) -> Dictionary:
	# Ответ — ключ или Tr.pack: герою клиента его переведёт он сам (ответ InvOp.ERRAND),
	# своему — _notify (ADR-013, Л3з).
	if not Net.is_authority() or not active():
		return {"ok": false, "text": "Шлёп! На листке — печать ратуши: кошачья лапка."}   # i18n: таблица
	var house: VillageHouse = hall_of(p)
	if house == null:
		return {"ok": false, "text": "Стол с печатью далеко: поручение сдают в ратуше"}   # i18n: таблица
	if done_today():
		return {"ok": false, "text": "Сегодня город уже получил, что просил. Завтра на доске будет новое поручение."}   # i18n: таблица
	if seen >= 0 and seen != today():
		return {"ok": false, "text": "На доске уже другое поручение: прочитай его."}   # i18n: таблица
	var ord: Dictionary = order()
	var inv: Inventory = p.get("inv")
	var ask_id: int = int(ord["ask"][0])
	var ask_n: int = int(ord["ask"][1])
	var have: int = inv.count_of(ask_id)
	if have < ask_n:
		return {"ok": false, "text": need_pack(ord, have)}
	inv.remove_id(ask_id, ask_n)
	var give_id: int = int(ord["give"][0])
	var left: int = inv.add(give_id, int(ord["give"][1]))
	Game.city_board_key = key()
	Game.city_board_done += 1
	DailyTask.note("errand")   # мир дня в субботу Города: это и есть задание дня (ADR-023, § 9)
	if left > 0:
		ItemEntity.drop(give_id, left, house.door_pos())
	return {"ok": true, "text": done_pack(ord, left > 0, Game.city_board_done if _rank_step(Game.city_board_done) else 0)}


## «Принеси ещё» стола с печатью — Tr.pack: have — сколько просимого у героя.
static func need_pack(ord: Dictionary, have: int) -> String:
	return Tr.pack("Поручение города — {ask}, а у тебя {have}. Принеси — и поставим печать.", {"ask": ask_word(ord), "have": have})


## «Печать ратуши» — Tr.pack: награда, «рюкзак полон» (spilled) и новое звание (ranked — счёт,
## на котором оно пришло; 0 — звание прежнее).
static func done_pack(ord: Dictionary, spilled: bool, ranked: int) -> String:
	var parts: Array = [Tr.pack("Шлёп! Печать ратуши: поручение выполнено. Тебе — {give}. Вечером над ратушей будет салют!",
			{"give": give_word(ord)})]
	if spilled:
		parts.append(Tr.word("Рюкзак полон: награда лежит за дверью ратуши."))
	if ranked > 0:
		parts.append(Tr.pack("Теперь ты — {rank}!", {"rank": rank_word(ranked)}))
	return Tr.join(parts, " ")


## Счёт done — ровно порог нового звания.
static func _rank_step(done: int) -> bool:
	for r in RANKS:
		if done == int(r[0]):
			return true
	return false


## Откуда взлетает ракета салюта номер shot (мировые px): над дверью ратуши, веером.
static func salute_point(shot: int) -> Vector2:
	var house: VillageHouse = hall()
	if house == null:
		return Vector2.INF
	var side: float = (float(shot % SALUTE_SHOTS) / float(maxi(1, SALUTE_SHOTS - 1)) - 0.5) * 2.0
	return house.door_pos() + Vector2(side * SALUTE_SPREAD, -SALUTE_LIFT)


# ------------------------------------------------------------------ СЕТЬ

## Хост: поле пакета GLOBAL — счёт выполненных и «сегодняшнее выполнено».
static func net_bits() -> int:
	return (mini(Game.city_board_done, NET_COUNT_MASK)) | (NET_DONE_BIT if done_today() else 0)


## Клиент: поле пакета GLOBAL хоста.
static func net_apply(bits: int) -> void:
	Game.city_board_done = bits & NET_COUNT_MASK
	if (bits & NET_DONE_BIT) != 0:
		Game.city_board_key = key()
	elif done_today():
		Game.city_board_key = ""
