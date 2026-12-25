class_name CargoBuy
extends RefCounted
## Груз котолёта за рыбки (docs/rocket.md, «Докупить груз»; #1875): в окне склада у неполной строки —
## кнопка с ценой, посылка приходит сразу в сундуки склада.
##
## Запись игры ребёнка 25.12.2026: 272 рыбки в кошельке, «потратил 0», а груз собран на треть. Рыбки
## закрывают дыру в списке — но не собирают груз за хозяйство:
##  * цена — по правилу лавок (CityShop): не больше пяти секунд труда за рыбку и вдвое дороже, чем дают
##    покупатели и почта, — собрать самому всегда выгоднее, перепродать нельзя;
##  * строка покупается целиком: сколько не хватает за вычетом того, что уже в рюкзаке;
##  * одна посылка за смену на мир (Voyage.bought_day), сколько бы котиков в нём ни играло;
##  * рыбки — из своего кошелька (Player.cargo_buy), груз кладёт хост; цена за это время сменилась или
##    посылка сегодня уже была — рыбки вернутся.

## Предмет груза → сколько рыбок за десять штук. Чего здесь нет, того посылкой не шлют.
const PRICES: Dictionary = {
	IDs.I.LOG: 6, IDs.I.STONE: 5, IDs.I.COAL: 8, IDs.I.COPPER_ORE: 8, IDs.I.IRON_ORE: 12, IDs.I.CRYSTAL: 18,
	IDs.I.GLASS: 8, IDs.I.COPPER_INGOT: 20, IDs.I.IRON_INGOT: 27, IDs.I.LAMP: 27, IDs.I.PANEL: 3, IDs.I.SPORE_FIBER: 6,
	IDs.I.APPLE: 8, IDs.I.CHERRY: 8, IDs.I.COCONUT: 8, IDs.I.SEED_SPRUCE: 8, IDs.I.MUSHROOM: 8, IDs.I.FLOWER: 7,
	IDs.I.SEED_BUSH: 7,
}
## Цена едет хосту одним байтом: дороже не берём.
const COST_MAX: int = 200
## Команда покупки (InvOp.NEURON): на месте клетки — предмет, arg — сколько рыбок заплачено. Номер — свой:
## 0xF0 — учёба работника, 0xF1 — детали схемы, 0xF2 — праздник во дворе (сверяет сценарий cargo_buy).
const ACT_BUY: int = 0xF3
## Карточка «Докупи груз»: груз не растёт столько секунд игры — она стоит CARD_SHOW и снова придёт через
## CARD_EVERY. Минута идёт с первого показа, а не с простоя: игравший под землёй её не пропустит.
const CARD_IDLE: float = 120.0
const CARD_EVERY: float = 240.0
const CARD_SHOW: float = 60.0


## Продают ли здесь груз вообще: склад стоит, рейс ещё не загружен, и это не мастерская, не глава, не порт.
static func open_here(v) -> bool:
	return v != null and SchemeKit.open_here() and v.board_cell.x >= 0 and not v.port_mode() and not v.is_loaded() \
			and not v.cargo_ready and v.flight < 0.0


## Сколько предмета id не хватает строке: лежащее в рюкзаке inv тоже не в счёт — его донесут.
static func missing(v, id: int, inv) -> int:
	return maxi(0, int(v.cargo_need.get(id, 0)) - int(v.cargo_have.get(id, 0)) - int(inv.count_of(id)))


## Сколько рыбок стоят n штук предмета id (0 — не продаётся).
static func price(id: int, n: int) -> int:
	if n <= 0 or not PRICES.has(id):
		return 0
	var sum: int = ceili(float(n * int(PRICES[id])) / 10.0)
	return sum if sum <= COST_MAX else 0


## Цена недостающего в строке id для героя с рюкзаком inv (0 — кнопки нет).
static func cost(v, id: int, inv) -> int:
	return price(id, missing(v, id, inv)) if open_here(v) else 0


## Посылка за эту смену уже была.
static func spent_today(v) -> bool:
	return int(v.bought_day) == Game.day_number


## «Камень ×40» — ключом: переведёт тот, кому покажут.
static func parcel(id: int, n: int) -> String:
	return Tr.pack("%s ×%d", [Tr.word(DB.item_name(id)), n])


## Почему купить нельзя ("" — можно): ключ каталога или Tr.pack.
static func denial(v, wallet: int, sum: int) -> String:
	if spent_today(v):
		return "Посылка за эту смену уже пришла. Следующая — после рассвета"   # i18n: таблица
	# У клиента замки сундуков не все: про склад без сундуков скажет хост.
	if Net.is_authority() and v._cargo_chests().is_empty():
		return "Поставь сундуки рядом с доской — это и есть склад."   # i18n: таблица
	if wallet < sum:
		return Tr.pack("Не хватает рыбок: нужно {need}, а у тебя {have}. Рыбки дают котики за задания, рыбалка и рассветы",
				{"need": sum, "have": wallet})
	return ""


## Прислать недостающее строки id герою p, который заплатил paid рыбок (хост и одиночная игра).
## Итог: {"ok", "text"}. Отказ — рыбки вернёт тот, кто платил.
static func deliver(p, id: int, paid: int) -> Dictionary:
	var res: Dictionary = {"ok": false, "text": "Посылка не вышла — рыбки вернулись"}   # i18n: таблица
	var v = Game.voyage
	if not Net.is_authority() or v == null or p == null or not is_instance_valid(p) or p.dead or p.inv == null:
		return res
	v._recount()
	if not open_here(v):
		return res
	if World.cell_to_world(v.board_cell).distance_to(p.global_position) > Voyage.CARGO_REACH:
		res["text"] = "Подойди к доске склада."   # i18n: таблица
		return res
	var n: int = missing(v, id, p.inv)
	var sum: int = price(id, n)
	# Пока шла покупка, груз могли донести: цена другая — возвращаем всю оплату.
	if sum == 0 or sum != paid:
		return res
	var no: String = denial(v, paid, sum)
	if no != "":
		res["text"] = no
		return res
	var left: int = n
	var chests: Array = v._cargo_chests()
	for ch in chests:
		left = Inventory.stack_into(ch.slots, id, left)
		ch.queue_redraw()
	var over: int = p.inv.add(id, left) if left > 0 else 0
	if over > 0:
		ItemEntity.drop(id, over, p.global_position)
	v.bought_day = Game.day_number
	v._recount()
	res["ok"] = true
	if left > 0:
		res["text"] = Tr.pack("Посылка пришла: %s. В сундуки влезло не всё — остальное у тебя", [parcel(id, n)])
	else:
		res["text"] = Tr.pack("Посылка пришла на склад: %s. Груз %d/%d.", [parcel(id, n), v.cargo_lines_done(), v.cargo_need.size()])
	return res


## Карточка «Сейчас» (Voyage.card): груз давно не растёт, а рыбок хватает на строку id — напомнить о посылке.
## idle — сколько секунд игры груз стоит. {} — карточка о другом.
static func card(v, id: int, idle: float, title: String) -> Dictionary:
	var hero = Game.player
	if hero == null or not is_instance_valid(hero) or hero.inv == null or idle < CARD_IDLE \
			or (Game.scenario_mode and not Game.fish_in_scenario):
		return {}
	var shown: float = Game.game_time - v.buy_card_at
	if shown >= CARD_SHOW and shown < CARD_EVERY:
		return {}
	var sum: int = cost(v, id, hero.inv)
	if sum == 0 or denial(v, Game.wallet(), sum) != "":
		return {}
	if shown < 0.0 or shown >= CARD_EVERY:
		v.buy_card_at = Game.game_time
	return {"text": "Докупи груз за рыбки", "icon": id, "at": World.cell_to_world(v.board_cell), "title": title,   # i18n: таблица
			"have": v.cargo_lines_covered(), "need": v.cargo_need.size(), "counter": Tr.s("Груз"),
			"detail": Tr.s("%s ×%d за %s · открой доску") % [Tr.s(DB.item_name(id)), missing(v, id, hero.inv), CityShop.price_text(sum)]}
