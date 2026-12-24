class_name SchemeKit
extends RefCounted
## Детали схемы за рыбки (docs/logic.md, «Детали за рыбки»; ADR-020 § 8): Рыжик-кузнец присылает блоки
## автоматики, которых не хватает схеме из тетради.
##
## Игра ребёнка 23.12.2026: 155 рыбок заработал, ни одной не потратил и не поставил ни одного огонька — в
## родном краю рыбкам некуда деться, а до датчика путь через медь, стекло и закрытые рецепты.
##
##  * Кнопка «Детали за 11 рыбок» на странице схемы ставит призрак и заказывает недостающее. Рыбки — из
##    своего кошелька, детали кладёт тот, у кого рюкзак героя (Player.scheme_kit_buy).
##  * Цена — по правилу лавок (CityShop): не меньше трёх цен труда и двух цен перепродажи. Собрать самому
##    всегда выгоднее; рыбки берут за время и за рецепт, которого ещё нет.
##  * Рабочее место, сундук, копилку, печку, взрывчатку и нейрон не присылают: их делают лапками.
##  * На ярмарке — один заказ за смену: полный кошелёк не должен строить двор за хозяина.

## Деталь → цена в рыбках за штуку. Чего здесь нет, того кузнец не присылает.
const PRICES: Dictionary = {
	IDs.I.EMBER: 5, IDs.I.LEVER: 3, IDs.I.BUTTON: 1, IDs.I.SHUTTER: 4, IDs.I.COLOR_GLASS: 1, IDs.I.PLATE: 2,
	IDs.I.SENSOR: 3, IDs.I.SIGNAL_LAMP: 2, IDs.I.PIANO: 4, IDs.I.LAUNCHER: 6, IDs.I.LATCH: 3, IDs.I.DELAY: 2,
	IDs.I.BLINKER: 4, IDs.I.DISPENSER: 5, IDs.I.MIRROR: 4, IDs.I.MIXER: 5, IDs.I.PRISM: 3, IDs.I.LIGHT_DOOR: 2,
	IDs.I.COLLECTOR: 3, IDs.I.COUNTER: 5, IDs.I.SCREEN: 2, IDs.I.ACCUMULATOR: 7, IDs.I.BURNER: 3, IDs.I.CLOCKWORK: 8,
}
## Заказ дороже не принимаем: цена едет хосту одним байтом. Такое бывает только у своей большой схемы.
const COST_MAX: int = 200
## Команда заказа (InvOp.NEURON): arg — сколько рыбок клиент заплатил. Клетка не нужна.
const ACT_KIT: int = 0xF1


## Можно ли здесь заказывать: в мастерской блоки и так даром, в главе схему собирают сами.
static func open_here() -> bool:
	return not Game.creative and not Game.editing and not Game.in_mission()


## Каких деталей из lack (предмет → сколько) пришлёт кузнец.
static func parts_of(lack: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for id in lack:
		if PRICES.has(int(id)):
			out[int(id)] = int(lack[id])
	return out


static func price(parts: Dictionary) -> int:
	var sum: int = 0
	for id in parts:
		sum += int(PRICES[id]) * int(parts[id])
	return sum


## Стоит ли уже призрак схемы s.
static func placed(s: Dictionary) -> bool:
	var g: GhostPlan = GhostPlan.active
	return g != null and is_instance_valid(g) and g._done_t < 0.0 and g.title == String(s.get("title", GhostPlan.UNTITLED))


## Что пришлют для схемы s герою с рюкзаком inv: блоки, которые уже стоят в её призраке, не в счёт.
## has — постройка двора, к которой схема встанет (SchemeBook.standing): второй такой не нужно.
static func parts_for(s: Dictionary, inv, has: int = -1) -> Dictionary:
	if placed(s):
		return parts_of(SchemeGoal._lack(GhostPlan.active, inv))
	var lack: Dictionary = {}
	var need: Dictionary = SchemeBook.need_of(s)
	for id in need:
		var left: int = int(need[id]) - int(inv.count_of(int(id))) - (1 if int(id) == has else 0)
		if left > 0:
			lack[int(id)] = left
	return parts_of(lack)


## Сколько рыбок стоит заказ (0 — заказать нечего или нельзя).
static func cost(parts: Dictionary) -> int:
	var n: int = price(parts)
	return n if open_here() and n <= COST_MAX else 0


## Призрак героя p: свой — у себя, героя клиента — копия у хоста.
static func ghost_of(p) -> GhostPlan:
	var g = GhostPlan.team.get(int(p.peer_id)) if int(p.net_role) == Player.NetRole.PROXY else GhostPlan.active
	return g if g != null and is_instance_valid(g) else null


## Прислать детали к призраку героя p (хост и одиночная игра); paid — сколько рыбок уже заплачено.
## Итог: {"ok", "text"} — строка ключом или Tr.pack, переведёт тот, кто прочтёт. Отказ — рыбки вернутся.
static func hand_out(p, paid: int) -> Dictionary:
	var res: Dictionary = {"ok": false, "text": "Заказ не принят — рыбки вернулись"}   # i18n: таблица
	if not Net.is_authority() or p == null or not is_instance_valid(p):
		return res
	var g: GhostPlan = ghost_of(p)
	if g == null:
		return res
	var parts: Dictionary = parts_of(SchemeGoal._lack(g, p.inv))
	var sum: int = cost(parts)
	# Пока шёл заказ, герой мог подобрать деталь. При любой смене цены возвращаем всю оплату.
	if sum == 0 or sum != paid:
		return res
	if not Game.fair.take_kit(WormPets.uid_of(p)):
		res["text"] = "На ярмарке кузнец шлёт детали раз в смену: следующий заказ — после рассвета"   # i18n: таблица
		return res
	var left: int = 0
	var words: Array = []
	for id in parts:
		var n: int = int(parts[id])
		words.append(CityShop.ware_word(id, n))
		var over: int = p.inv.add(id, n)
		if over > 0:
			ItemEntity.drop(id, over, p.global_position)
			left += over
	res["ok"] = true
	var list: String = Tr.join(words, ", ")
	if left > 0:
		res["text"] = Tr.pack("Рыжик-кузнец прислал детали: %s. В рюкзак влезло не всё — остальное у твоих лап", [list])
	else:
		res["text"] = Tr.pack("Рыжик-кузнец прислал детали: %s", [list])
	return res
