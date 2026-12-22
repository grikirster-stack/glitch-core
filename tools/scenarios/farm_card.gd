extends ScenarioBase
## Карточка «Сейчас» доводит начатое хозяйство (FarmGoal; docs/workers.md). Игра ребёнка 21.12.2026:
## корзина с работником весь вечер стояла без сундука, медной руды в рюкзаке хватало на два, а
## карточка звала собирать брёвна для доски склада.
##  * корзина без сундука — карточка ведёт к сундуку по шагам: руда, слиток, сделать, поставить у
##    корзины; рюкзак помечает те же рецепты; слитки потрачены — строка «Для «Сундук» теперь не хватает»;
##  * рюкзак полон, сундук упал под ноги — карточка зовёт освободить место и забрать его, а не
##    плавить на второй (так было бы на сохранении ребёнка: все ячейки заняты);
##  * сундук стоит, работник есть, копилки нет — то же с копилкой; всё есть — снова доска склада;
##  * шаг стоит на месте пять минут — снова склад; дело сдвинулось — карточка возвращается;
##  * чужая корзина, корзина у сундука с замочком, начатый склад и мастерская — карточка не о хозяйстве.

const BASKET_DX: int = 1
const CHEST_DX: int = 3
const PAIL_DX: int = -1

var _row: int = 0
var _bx: int = 0
var _hud: HUD = null
var _v: Voyage = null
var _had: Dictionary = {}
var _time0: float = 0.0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_hud = UI.hud
	_v = Game.voyage
	_time0 = Game.game_time
	Game.workers_waiting.clear()
	Game.farm.clear()
	for id in [IDs.I.CHEST, IDs.I.FISH_PAIL, IDs.I.COPPER_INGOT, IDs.I.COPPER_ORE, IDs.I.IRON_INGOT, IDs.I.IRON_ORE]:
		_had[id] = player.inv.count_of(id)
	_empty_bag()
	FarmGoal.reset()
	await wait(0.3)
	ok("хозяйства нет — карточка о доске склада", _look() == IDs.I.STORAGE, _seen())
	var basket: Workplace = _place("Basket", BASKET_DX) as Workplace
	if basket == null:
		_cleanup()
		finish()
		return
	ok("корзина без сундука — карточка ведёт к сундуку, сначала руда", _look() == IDs.I.CHEST
			and _hud.card_text == "Добудь медную руду" and _hud.tracker_title == "Корзина ждёт сундук"
			and _hud.card_have == 0 and _hud.card_need == 6, _seen())
	Workers.try_hire(player, basket.global_position)
	ok("работник у корзины", basket.worker > 0)
	_steps(basket)
	await _full_bag()
	_limit()
	_not_ours(basket)
	await _pail(basket)
	_cleanup()
	finish()


## Как у ребёнка: 17 медной руды на руках. Слитки, сундук, поставить.
func _steps(basket: Workplace) -> void:
	player.inv.add(IDs.I.COPPER_ORE, 17)
	ok("руды хватает — «Сделай медный слиток» 0 из 3", _look() == IDs.I.CHEST and _hud.card_text == "Сделай медный слиток"
			and _hud.card_have == 0 and _hud.card_need == 3, _seen())
	ok("рюкзак помечает слиток и сундук", _hud.recipe_goals() == [IDs.I.COPPER_INGOT, IDs.I.CHEST], str(_hud.recipe_goals()))
	for i in 3:
		InvOps.do_craft(player, DB.find_recipe_for(IDs.I.COPPER_INGOT), null)
	ok("три слитка — «Сделай сундук»", _look() == IDs.I.CHEST and _hud.card_text == "Сделай сундук"
			and _hud.recipe_goals() == [IDs.I.CHEST], _seen())
	# Слитки ушли на другое — строка называет сундук, карточка снова о слитке.
	UI.hud.clear_notes()
	var lever: Dictionary = {"in": {IDs.I.COPPER_INGOT: 1}, "out": IDs.I.LEVER}
	var before: Dictionary = {IDs.I.COPPER_INGOT: 3}
	player.inv.remove_id(IDs.I.COPPER_INGOT, 1)
	var line: String = Tr.shown(_v.store_spent(player, lever, before))
	ok("слиток потрачен — «Для «Сундук» теперь не хватает»", line.contains("«Сундук» теперь не хватает")
			and line.contains("2 из 3") and _look() == IDs.I.CHEST and _hud.card_text == "Сделай медный слиток", line)
	player.inv.add(IDs.I.COPPER_INGOT, 1)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.CHEST), null)
	ok("сундук сделан — «Поставь сундук у корзины», стрелка к корзине", _look() == IDs.I.CHEST
			and _hud.card_text == "Поставь сундук у корзины" and _hud.card_at == World.cell_to_world(basket.cell)
			and _hud.recipe_goals().is_empty(), _seen())
	_empty_bag()


## Рюкзак полон: сделанный сундук лежит у ног. Место появилось — он прыгает в рюкзак.
func _full_bag() -> void:
	FarmGoal.reset()
	player.inv.add(IDs.I.COPPER_INGOT, 4)
	var stone: int = 0
	while not player.inv.is_full():
		stone += 50 - player.inv.add(IDs.I.STONE, 50)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.CHEST), null)
	ok("рюкзак полон, сундук у ног — «Освободи место в рюкзаке»", player.inv.count_of(IDs.I.CHEST) == 0
			and _look() == IDs.I.CHEST and _hud.card_text == "Освободи место в рюкзаке"
			and _hud.card_at.distance_to(player.global_position) < 64.0, _seen())
	player.inv.remove_id(IDs.I.STONE, stone)
	ok("место есть — «Подбери вещь с земли»", _look() == IDs.I.CHEST and _hud.card_text == "Подбери вещь с земли", _seen())
	for i in 40:
		if player.inv.count_of(IDs.I.CHEST) > 0:
			break
		await wait(0.1)
	ok("сундук в рюкзаке — «Поставь сундук у корзины»", _look() == IDs.I.CHEST
			and _hud.card_text == "Поставь сундук у корзины", _seen())
	_empty_bag()


## Пять минут на одном шаге — снова склад; прибавилось руды — карточка возвращается.
func _limit() -> void:
	FarmGoal.reset()
	_look()
	Game.game_time += FarmGoal.KEEP_SEC - 1.0
	ok("почти пять минут — карточка ещё о сундуке", _look() == IDs.I.CHEST, _seen())
	Game.game_time += 2.0
	ok("пять минут без дела — снова доска склада", _look() == IDs.I.STORAGE, _seen())
	player.inv.add(IDs.I.COPPER_ORE, 1)
	ok("накопал руды — карточка снова о сундуке", _look() == IDs.I.CHEST and _hud.card_have == 1, _seen())
	_empty_bag()
	FarmGoal.reset()


func _not_ours(basket: Workplace) -> void:
	var uid: int = basket.owner_uid
	basket.owner_uid = uid + 77
	ok("корзина чужая — карточка о складе", _look() == IDs.I.STORAGE, _seen())
	basket.owner_uid = uid
	var chest: Chest = _place("Chest", CHEST_DX) as Chest
	if chest != null:
		chest.stash = true
		ok("у корзины сундук с замочком — второй ставить не зовут", not _hud.tracker_title.is_empty()
				and _look() != IDs.I.CHEST, _seen())
		remove_machine(Vector2i(_bx + CHEST_DX, _row))
	var board: Vector2i = _v.board_cell
	_v.board_cell = Vector2i(_bx, _row)
	_look()
	ok("склад начат — карточка о складе", _hud.tracker_title != "Корзина ждёт сундук", _seen())
	_v.board_cell = board
	var creative: bool = Game.creative
	Game.creative = true
	ok("в мастерской хозяйство ничего не просит", FarmGoal.card(player).is_empty())
	Game.creative = creative
	ok("снова своя игра — карточка о сундуке", _look() == IDs.I.CHEST, _seen())


## Сундук стоит, работник есть, копилки нет.
func _pail(basket: Workplace) -> void:
	_place("Chest", CHEST_DX)
	ok("сундук стоит — теперь копилка", _look() == IDs.I.FISH_PAIL and _hud.tracker_title == "Работники ждут копилку"
			and _hud.card_text == "Добудь медную руду", _seen())
	player.inv.add(IDs.I.COPPER_INGOT, 2)
	ok("меди хватает — железная руда", _look() == IDs.I.FISH_PAIL and _hud.card_text == "Добудь железную руду", _seen())
	player.inv.add(IDs.I.IRON_ORE, 2)
	ok("руда есть — «Сделай железный слиток»", _look() == IDs.I.FISH_PAIL and _hud.card_text == "Сделай железный слиток", _seen())
	player.inv.add(IDs.I.FISH_PAIL, 1)
	ok("копилка в рюкзаке — «Поставь копилку у работника»", _look() == IDs.I.FISH_PAIL
			and _hud.card_text == "Поставь копилку у работника" and _hud.card_at == World.cell_to_world(basket.cell), _seen())
	_empty_bag()
	_place("Pail", PAIL_DX)
	await wait(0.3)
	ok("хозяйству всего хватает — снова доска склада", _look() == IDs.I.STORAGE, _seen())


## Пересчитать карточку и сказать, к чему она ведёт.
func _look() -> int:
	_hud._compute_tracker()
	return _v.store_step


func _seen() -> String:
	return "%s %d/%d · %s · %s" % [_hud.card_text, _hud.card_have, _hud.card_need, _hud.tracker_title, _hud.tracker_detail]


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


func _empty_bag() -> void:
	for id in _had:
		var n: int = player.inv.count_of(id)
		if n > 0:
			player.inv.remove_id(id, n)


func _cleanup() -> void:
	for dx in [BASKET_DX, CHEST_DX, PAIL_DX]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m is Workplace:
			(m as Workplace).worker = 0
		remove_machine(Vector2i(_bx + dx, _row))
	_empty_bag()
	for id in _had:
		if int(_had[id]) > 0:
			player.inv.add(id, int(_had[id]))
	Game.game_time = _time0
	FarmGoal.reset()
	Game.workers_waiting.clear()
	_hud._compute_tracker()
	UI.hud.clear_notes()
	player.invuln = 0.0
