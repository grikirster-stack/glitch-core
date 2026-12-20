extends ScenarioBase
## Прямой маршрут: корзина → свой сундук → продавец → фактический платёж.

var _basket: WorkBasket
var _chest: Chest
var _stall: Stall
var _pail: FishPail
var _uid: int
var _orchard: Array[Vector2i] = []


func run() -> void:
	var old_flag: bool = Game.rivalry_pilot
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	_player_choices()
	if not _build_orchard():
		Game.rivalry_pilot = old_flag
		finish()
		return
	_first_dawn()
	_phone_board()
	var stocked: bool = await wait_until(func() -> bool: return _verified_stock() >= 10, 55.0)
	ok("сборщик сам принёс не меньше двух заказов яблок в свой сундук", stocked and _basket.moved >= 10,
			"собрано %d, подтверждено %d" % [_basket.moved, _verified_stock()])
	if not stocked or not _reload():
		Game.rivalry_pilot = old_flag
		finish()
		return
	var peace: bool = _meet_fluffy()
	ok("с Пушком можно ссориться отдельно от ярмарки", peace)
	var first: int = await _play_market_day()
	ok("одна продажа видна за сегодня, но значок ещё не получен", first > 0 and Game.rivalry.market_shifts() == 0
			and not Game.rivalry.has_badge(FarmRivalry.BADGE_GARDEN_MARKET) and _has_market_text("Сегодня из сада продано"))
	var two_wages: int = int(Farm.ledger(_uid, Game.day_number)["now"][Farm.LED_PAY])
	var ready: bool = await wait_until(func() -> bool: return _verified_stock() >= 10, 48.0)
	ok("до рассвета накопился товар на два заказа; одна продажа ещё не окупила двух котиков",
			ready and two_wages == 2 * Balance.WORKER_PAY and first < two_wages)
	_stall.seller.dismiss()
	_plan_day()
	_new_day()
	var first_closed: Dictionary = Game.rivalry.samples.back().get("market", {})
	ok("первый сыгранный рассвет подтверждает одну смену из двух", Game.rivalry.market_shifts() == 1
			and first_closed.get("fish") == first and _has_market_text("подтверждено смен 1 из 2"))
	player.global_position = World.yard_neighbour.global_position if peace else _stall.global_position
	player.vel = Vector2.ZERO
	var trace: Dictionary = Game.rivalry.save_state()
	var b: int = _pail.fish
	var tile_snapshot: PackedByteArray = World.tiles.duplicate()
	ok("переворот вывески не меняет рынок, состояние ярмарки или карту", peace and Game.yard_truce_action("flip")
			and Game.rivalry.save_state() == trace and World.tiles == tile_snapshot and _pail.fish == b)
	var picker: int = _basket.worker
	var second: int = await _play_market_day(false, 2)
	ok("вражда закрывает сделку с Пушком, но сборщик сам успел перейти к прилавку и продать дважды",
			second > 0 and picker > 0 and _stall.seller.worker == picker and _basket.worker == 0
			and int(Game.rivalry.market_today.get("sales", 0)) == 2
			and Game.yard_truce.upset and not Game.yard_truce.can_reserve())
	var rank: Dictionary = Game.rivalry.result.duplicate()
	var wages: int = int(Farm.ledger(_uid, Game.day_number)["now"][Farm.LED_PAY])
	_new_day()
	ok("две смены дали значок без надбавки к деньгам и прудовым очкам",
			Game.rivalry.has_badge(FarmRivalry.BADGE_GARDEN_MARKET) and Game.rivalry.market_shifts() == 2
			and Game.rivalry.result.get("score") == 0 and (rank.is_empty() or rank.get("score") == 0)
			and _has_market_text("Получено: Сад кормит лавку"), "выручка %d и %d, зарплаты %d и %d" % [first, second, two_wages, wages])
	var ledger: Dictionary = Farm.ledger(_uid, Game.day_number)
	ok("две продажи с одним работником оставили прибыль в обычной книге",
			wages == Balance.WORKER_PAY and second > wages and int(ledger["was"][Farm.LED_STALL]) == second
			and Farm.led_net(ledger, "was") == second - wages)
	if _basket.worker == 0:
		_stall.seller.send_worker(_basket)
	if _stall.seller.worker == 0:
		_stall.seller.hire(player, 1)
	# Проверки с ручным товаром не ждут, пока после нормальной торговли созреют новые плоды.
	_ripen_orchard()
	_rejected_sales()
	_check_pause()
	Game.set_rivalry_enabled(false)
	Game.rivalry_pilot = old_flag
	finish()


func _build_orchard() -> bool:
	player.invuln = 1.0e9
	var floor_y: int = stand_in_corridor(5)
	var base: Vector2i = Vector2i(World.beacon_cell.x, floor_y - 1)
	_stall = put_machine("Stall", base + Vector2i(6, 0), 0) as Stall
	_chest = put_machine("Chest", base + Vector2i(8, 0), 0) as Chest
	_basket = put_machine("Basket", base + Vector2i(10, 0), 0) as WorkBasket
	_pail = put_machine("Pail", base + Vector2i(9, 0), 0) as FishPail
	if _stall == null or _chest == null or _basket == null or _pail == null:
		ok("поставлены корзина, прилавок, сундук и копилка", false)
		return false
	_uid = WormPets.uid_of(player)
	for place in [_stall, _chest, _basket, _pail]:
		player._stamp_placed(place.kind, place.cell)
	_pail.fish = 12
	_stall.seller.hire(player, 1)
	_basket.hire(player, 2)
	for offset in [11, 13, 15, 17]:
		var tree: Plant = World.add_planted("apple", base.x + offset, floor_y, Plant.BORN_GROWN)
		_orchard.append(World.world_to_cell(tree.global_position))
	_ripen_orchard()
	ok("оба работника наняты, один сундук обслуживает корзину и прилавок", _basket.linked_chest() == _chest
			and _stall.goods(IDs.I.APPLE) == 0 and _stall._stores().has(_chest)
			and _basket.linked_pail() == _pail and _stall.seller.linked_pail() == _pail)
	return true


func _ripen_orchard() -> void:
	Game._ensure_flora()
	for index in World.plants.size():
		var tree: Plant = World.plants[index]
		if is_instance_valid(tree) and tree.kind == "apple" and _orchard.has(World.world_to_cell(tree.global_position)):
			Game.flora[index] = int(Game._plant_info(index)["max"])


func _first_dawn() -> void:
	Game.rivalry_pilot = true
	ok("ярмарка не включает торговый замер без согласия", not Game.rivalry_tracks(_uid))
	Game.set_rivalry_enabled(true)
	_new_day()
	_stall._refresh()
	_stall._next_t = INF  # Сначала дать сборщику наполнить свой склад; сегодня покупателей не ждём.


func _verified_stock() -> int:
	var sum: int = 0
	for stack in _chest.slots:
		if stack.id == IDs.I.APPLE:
			sum += stack.garden_crop
	return sum


func _reload() -> bool:
	var before: int = _verified_stock()
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	var cells: Array = [_chest.cell, _basket.cell, _stall.cell, _pail.cell]
	if not Save.apply(saved):
		ok("мир с урожаем читается из сохранения", false, Save.last_error)
		return false
	_chest = World.machines.get(cells[0]) as Chest
	_basket = World.machines.get(cells[1]) as WorkBasket
	_stall = World.machines.get(cells[2]) as Stall
	_pail = World.machines.get(cells[3]) as FishPail
	if _chest == null or _basket == null or _stall == null or _pail == null:
		ok("те же постройки восстановлены при загрузке", false)
		return false
	ok("сейв сохранил происхождение урожая, но не добавил продажу",
			_verified_stock() == before and Game.rivalry.market_today.is_empty() and Game.rivalry_active())
	return true


func _meet_fluffy() -> bool:
	if not is_instance_valid(World.yard_neighbour):
		return false
	player.global_position = World.yard_neighbour.global_position
	player.vel = Vector2.ZERO
	Game.neighbour_talk(player)
	player.inv.add(IDs.I.APPLE, 1)
	Game.neighbour_talk(player)
	return Game.set_yard_truce_enabled(true)


func _plan_day() -> void:
	# Обычная заявка на завтра, по уже наполненной полке. Не задаём цену и товар покупателя вручную.
	Farm.forecast(_uid, _stall.stock())


func _play_market_day(plan_and_close: bool = true, orders: int = 1) -> int:
	if plan_and_close:
		_plan_day()
		_new_day()
	var far: Vector2i = _stall.cell + Vector2i(Balance.STALL_REACH + 4, 0)
	for x in range(far.x - 1, far.x + 2):
		World.set_tile(x, far.y - 1, IDs.T.AIR)
		World.set_tile(x, far.y, IDs.T.AIR)
		World.set_tile(x, far.y + 1, IDs.T.STEEL)
	player.global_position = Vector2(far * World.TILE) + Vector2(8.0, 8.0)
	player.vel = Vector2.ZERO
	_stall.queue.clear()
	_stall._refresh()
	_stall._next_t = 0.05
	var profile: int = Profile.read_fish()
	var paid: bool = await wait_until(func() -> bool:
		return int(Game.rivalry.market_today.get("sales", 0)) >= orders, 12.0 if orders == 1 else 68.0)
	_stall._next_t = INF
	var fish: int = int(Game.rivalry.market_today.get("fish", 0))
	var ledger: Array = Farm.ledger(_uid, Game.day_number)["now"]
	var buyer_list: Array = _stall.queue.filter(func(c: Dictionary) -> bool: return int(c["pay"]) > 0)
	var sales: int = int(Game.rivalry.market_today.get("sales", 0))
	ok("вдали от хозяина покупатели из плана заплатили настоящему продавцу",
			paid and _stall.remote and _stall.seller.moved >= orders and fish >= orders and sales == orders
			and int(ledger[Farm.LED_STALL]) == fish and Profile.read_fish() == profile and not buyer_list.is_empty(),
			"рыбок %d, книга %d, продано заказов %d" % [fish, ledger[Farm.LED_STALL], sales])
	if buyer_list.size() == 1:
		var before: Dictionary = Game.rivalry.market_today.duplicate()
		ok("покупатель не оплачивает один и тот же заказ дважды", not _stall.seller_sell(buyer_list[0])
				and Game.rivalry.market_today == before)
	player.global_position = World.yard_neighbour.global_position if is_instance_valid(World.yard_neighbour) else _stall.global_position
	player.vel = Vector2.ZERO
	return fish


func _clear_stock() -> void:
	for stack in _chest.slots:
		stack.take(stack.count)
	_stall.queue.clear()


func _order(amount: int, price: int = 1, item: int = IDs.I.APPLE) -> Dictionary:
	_stall.queue.clear()
	var c: Dictionary = _stall._arrive(item, amount, price)
	c["st"] = Stall.Cs.WAIT
	c["t"] = Balance.STALL_SERVE + 0.5
	return c


func _harvest_trip() -> void:
	# Два шага настоящей ходки: сбор дерева и доставка, без искусственной отметки на стопке.
	_basket._try_pay()
	_basket._start_trip()
	if _basket.state == Workplace.St.WORK:
		_basket._midway()
		_basket._finish_trip()
	_basket._settle()


func _rejected_sales() -> void:
	_clear_stock()
	_stall.seller._try_pay()
	_harvest_trip()
	var harvested: int = _verified_stock()
	Workplace.stow(_chest, IDs.I.APPLE, 1)
	var restore_stock: Array = CallDeeds.slots_of(_chest)
	var snapshot: Dictionary = _chest.save_state()
	Stall.chest_take(_chest, IDs.I.APPLE, 1)
	CallDeeds.slots_put(_chest, restore_stock)
	ok("просчёт будущих дел возвращает не только товар, но и отметки урожая",
			_chest.save_state() == snapshot)
	var normal: Dictionary = _order(harvested + 1)
	var rewarded: bool = _stall.seller_sell(normal)
	ok("смешанный заказ оплачен целиком, но не считается садовой цепочкой", harvested > 0 and rewarded
			and int(normal["pay"]) > 0 and Game.rivalry.market_today == {"outside": 1}
			and _chest.is_empty() and _has_market_text("не весь урожай подтверждён"))
	_harvest_trip()
	var transfer_bag: Inventory = Inventory.new(6, 6)
	var picked: Dictionary = InvOps.quick_from_chest(transfer_bag, _chest, 0)
	var returned: Dictionary = InvOps.quick_from_inv(transfer_bag, _chest, 0)
	ok("перекладывание через рюкзак не превращает ручную поставку в автоматическую", int(picked["n"]) > 0
			and int(returned["n"]) == int(picked["n"]) and _verified_stock() == 0)
	var before: Dictionary = Game.rivalry.market_today.duplicate()
	var sold_stock: Dictionary = _order(1)
	_stall.remote = false
	var worker: int = _stall.seller.worker
	_stall.seller.worker = 0
	_stall._serve_from_chest()
	_stall.seller.worker = worker
	ok("покупатель без продавца и ручная продажа не меняют замер", int(sold_stock["pay"]) > 0
			and Game.rivalry.market_today == before and _sell_by_hand() and Game.rivalry.market_today == before)
	_clear_stock()
	_harvest_trip()
	var fails_to_pay: Dictionary = _order(1)
	_pail.fish = Balance.PAIL_CAP
	var fruit: int = _verified_stock()
	var handed_over: bool = _stall.seller_sell(fails_to_pay)
	ok("товар без фактического зачисления не даёт подтверждения", fruit > 0 and handed_over
			and _pail.fish == Balance.PAIL_CAP and Game.rivalry.market_today == before,
			"плодов %d, отдано %s, замер %s" % [fruit, str(handed_over), str(Game.rivalry.market_today)])
	Workplace.stow(_chest, IDs.I.STONE, 1)
	var stone: Dictionary = _order(1, 1, IDs.I.STONE)
	_pail.fish = 8
	ok("обычная продажа камня не выдаётся за неподтверждённый урожай",
			_stall.seller_sell(stone) and int(stone["pay"]) > 0 and Game.rivalry.market_today == before)
	_wallet_split()


func _wallet_split() -> void:
	_harvest_trip()
	var local_save: Dictionary = _chest.save_state()
	var network_copy: Dictionary = MachineBase.for_client(local_save.duplicate(true))
	ok("отметка урожая есть только в одиночном сейве", local_save.has("garden_crop")
			and not network_copy.has("garden_crop"), "подтверждено %d" % _verified_stock())
	var before: int = Game.wallet()
	var sale: Dictionary = _order(1, 2)
	_pail.fish = Balance.PAIL_CAP - 1
	Game.fish_in_scenario = true
	var paid: bool = _stall.seller_sell(sale)
	Game.fish_in_scenario = false
	var arrival: int = int(sale["pay"])
	var in_wallet: int = Game.wallet() - before
	ok("одна часть платы в копилку, остаток в кошелёк — один подтверждённый заказ",
			paid and arrival >= 2 and _pail.fish == Balance.PAIL_CAP and in_wallet == arrival - 1
			and Game.rivalry.market_today.get("sales") == 1 and Game.rivalry.market_today.get("fish") == arrival,
			"плата %d, в кошельке +%d, замер %s" % [arrival, in_wallet, str(Game.rivalry.market_today)])
	# Профиль тестовый, но общий у этого прогона. Не оставляем в нём выручку для других сценариев.
	if in_wallet > 0:
		Profile.spend_fish(in_wallet, "", Game.fish_account())


func _sell_by_hand() -> bool:
	var c: Dictionary = _order(1)
	player.inv.add(IDs.I.APPLE, 1)
	_stall.interact(player)
	return int(c["pay"]) > 0


func _check_pause() -> void:
	var before: Dictionary = Game.rivalry.save_state()
	var record: Dictionary = Save.decode(Save.encode({"game": Game.save_state()}))
	Game.load_state(record["game"])
	ok("перезагрузка и повтор рассвета не повторяют ни одну плату", Game.rivalry.save_state() == before)
	Game.rivalry.dawn(Game.day_number, _uid)
	Away.apply(Balance.DAY_LENGTH)
	ok("пока игрока нет, обычный отдых мира не закрывает новую торговую смену", Game.rivalry.save_state() == before)
	_new_day(true)
	ok("пропуск сбрасывает замер, но не отнимает значок", Game.rivalry.market_today.is_empty()
			and Game.rivalry.market_shifts() == 0 and Game.rivalry.has_badge(FarmRivalry.BADGE_GARDEN_MARKET))
	var ordinary_ledger: Dictionary = Farm.ledger(_uid, Game.day_number).duplicate(true)
	Game.set_rivalry_enabled(false)
	ok("выход из ярмарки скрывает значок и оставляет обычную книгу хозяйства",
			not _has_market_text("Сад кормит лавку") and Farm.ledger(_uid, Game.day_number) == ordinary_ledger
			and Game.rivalry.has_badge(FarmRivalry.BADGE_GARDEN_MARKET))


func _player_choices() -> void:
	var plain: Inventory = Inventory.new(6, 6)
	plain.add(IDs.I.APPLE, 3)
	Inventory.stack_into(plain.slots, IDs.I.APPLE, 2, 0, -1, 0, true)
	var stack: ItemStack = plain.get_slot(0)
	stack.count -= 1
	ok("из смешанной стопки после неизвестного изъятия остаётся только доказанный минимум",
			stack.count == 4 and stack.garden_crop == 1)
	var swap_to: Inventory = Inventory.new(6, 6)
	swap_to.add(IDs.I.STONE, 1)
	var swapped: int = InvOps.xfer(plain.slots, 0, swap_to.slots, 0, stack.count, true)
	ok("обмен целых стопок не уносит отметку из сундука", swapped == 4
			and swap_to.get_slot(0).garden_crop == 0 and swap_to.get_slot(0).id == IDs.I.APPLE)


func _phone_board() -> void:
	var journal: JournalPanel = UI.journal
	var was_touch: bool = UI.touch_on
	var was_canvas: Vector2 = UI.force_canvas
	var was_scale: float = UI.ui_scale
	var was_language: String = Tr.language()
	UI.touch_on = true
	UI.force_canvas = Vector2(1600, 720)
	UI.ui_scale = 1.5
	for language in [["ru", "Сад → прилавок:", "К прилавку"],
			["en", "Orchard to stall:", "To the stall"], ["es", "Del huerto al puesto:", "Al puesto"],
			["pt", "Do pomar à barraca:", "Até a barraca"], ["id", "Dari kebun ke lapak:", "Ke lapak"],
			["tr", "Bahçeden tezgâha:", "Tezgâha"]]:
		Tr.set_language(language[0], false)
		journal.open()
		journal.show_page(JournalPanel.PAGE_FARM)
		journal.refresh_board()
		journal._lay_key = []
		journal._layout()
		var region: Rect2 = journal._block("rows").grow(0.5)
		var progress: bool = false
		var route: bool = false
		for scroll in range(journal.farm_max_scroll() + 1):
			journal.farm_scroll = scroll
			for placed in journal.farm_placed():
				var rect: Rect2 = placed["rect"]
				if not region.encloses(rect):
					continue
				var line: Dictionary = journal._farm_lines[placed["i"]]
				var row: Dictionary = journal.farm_row_at(rect.get_center())
				if line["kind"] == "hint" and String(line["row"]["text"]).begins_with(language[1]):
					progress = true
				if row.get("name") == language[2] and row.get("cell") == _stall.cell:
					route = true
		ok("на телефоне 150 %% видны прогресс и доступная строка пути (%s)" % language[0], progress and route)
		journal.close()
	journal.show_page(JournalPanel.PAGE_DIARY)
	Tr.set_language(was_language, false)
	UI.touch_on = was_touch
	UI.ui_scale = was_scale
	UI.force_canvas = was_canvas


func _has_market_text(needle: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).contains(needle) and int(row["mark"]) == FarmBoard.Mark.INFO:
				return true
	return false


func _new_day(skipped: bool = false) -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001, skipped)
