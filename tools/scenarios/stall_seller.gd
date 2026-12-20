extends ScenarioBase
## Хозяйство: продавец за прилавком (docs/workers.md § 8; владелец, декабрь 2026: «котики,
## которых приручили, могут же за прилавком стоять? точнее — когда к ним приходят клиенты»).
##  * пришёл покупатель, а его заказ лежит в сундуке — свободный работник хозяина сам идёт за
##    прилавок (по дороге), отдаёт заказ и остаётся ждать следующего;
##  * пока продавец за прилавком или идёт к нему, покупатель сам из сундука не берёт;
##  * работник занят делом — покупатель берёт из сундука сам, как раньше;
##  * появилось дело на прежнем месте — продавец уходит туда; прилавок без него работает;
##  * хозяин далеко: с работником прилавок открыт, приходит только тот, чей заказ есть в
##    сундуке, — и не обязательно первый по плану; заказа нет — терпение стоит, никто не
##    уходит обиженным; ночью (работники спят) без хозяина прилавок закрыт;
##  * хозяин далеко, работники заняты, а покупатель пришёл — место продавца срочное: после
##    ходки идёт ближний из них, вахту не достояв; хозяин рядом — срочности нет, покупатель
##    берёт из сундука сам;
##  * хозяин рядом, но не у самого прилавка (дальше STALL_SELF_CELLS клеток), а продавец есть —
##    торгует продавец: за товаром, которого нет в сундуке, не приходят; подошёл к прилавку —
##    пришли; без работников «у прилавка» — прежние STALL_AT_CELLS клеток;
##  * расколдованный котик остаётся и у прилавка; снял прилавок — продавец переходит на
##    свободное место или ждёт новое; новый прилавок берёт ждущего;
##  * выручку продавец кладёт в копилку рядом (полная лишнего не берёт); покупатель взял сам
##    при хозяине — рыбки хозяину;
##  * продавец виден на доске хозяйства, в подсказке прилавка и под курсором; сохранение и
##    запись сети читаются обратно.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var _tree: Plant = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	Game.workers_waiting.clear()
	await wait(0.3)
	await _comes_and_sells()
	await _busy_and_back()
	await _owner_far()
	await _urgent_call()
	await _owner_nearby()
	await _hire_and_pickup()
	_net_and_save()
	_cleanup()
	finish()


func _at(dx: int) -> Vector2i:
	return Vector2i(_bx + dx, _row)


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, _at(dx), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _farm() -> Dictionary:
	return Farm.state(_uid)


func _stall() -> Stall:
	return World.machines.get(_at(4)) as Stall


## Что спросит следующий покупатель плана: [предмет, сколько, цена].
func _next_order() -> Array:
	return (_farm()["plan"] as Array)[int(_farm()["came"])]


## Положить в сундук прилавка заказ следующего покупателя (extra — сверх заказа).
func _stock(chest: Chest, extra: int = 0) -> Array:
	var next: Array = _next_order()
	Workplace.stow(chest, int(next[0]), int(next[1]) + extra)
	return next


func _empty(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)


## Следующий покупатель плана приходит сразу; ждём, пока он появится в очереди.
func _customer(stall: Stall) -> Dictionary:
	var n0: int = int(_farm()["came"])
	stall._next_t = 0.05
	await wait_until(func() -> bool: return int(_farm()["came"]) > n0, 3.0)
	stall._next_t = 999.0
	return stall.queue[stall.queue.size() - 1] if not stall.queue.is_empty() else {}


func _fruit(n: int) -> void:
	Game._ensure_flora()
	for i in World.plants.size():
		Game.flora[i] = n if World.plants[i] == _tree else 0


# ------------------------------------------------------------------ ПРИШЁЛ ПОКУПАТЕЛЬ

func _comes_and_sells() -> void:
	var stall: Stall = _place("Stall", 4) as Stall
	var chest: Chest = _place("Chest", 5) as Chest
	var pail: FishPail = _place("Pail", 6) as FishPail
	# Работник хозяина — у корзины без сундука: дела у него нет.
	var basket: WorkBasket = _place("Basket", 13) as WorkBasket
	basket.hire(player, 5)
	var who: String = basket.worker_name()
	await wait(Balance.WORKER_SWITCH_WAIT + 1.2)
	stall._next_t = 999.0
	ok("место продавца — у прилавка, а не постройка: оно в рабочих местах мира", stall.seller != null
			and Workers.places().has(stall.seller) and not World.machines.values().has(stall.seller)
			and stall.seller.cell == stall.cell and stall.seller.owner_uid == stall.owner_uid)
	ok("покупателей нет — за прилавок никто не идёт", stall.seller.worker == 0 and basket.worker > 0
			and stall.seller.work_why() == Workplace.Why.NOTHING, "why %d" % stall.seller.work_why())
	ok("свободный прилавок говорит, что работник встанет сам", stall.status_line().contains("сам встанет за прилавок"),
			stall.status_line())
	var next: Array = _stock(chest, 2)
	Game.fair.command(player, Game.NeighborFair.Act.JOIN)
	var hearts0: int = int(_farm()["hearts"])
	var c: Dictionary = await _customer(stall)
	var came: bool = await wait_until(func() -> bool: return stall.seller.worker > 0, 2.5)
	ok("пришёл покупатель — свободный работник сам идёт за прилавок", came and basket.worker == 0
			and stall.seller.worker_name() == who and stall.seller.state == Workplace.St.COME
			and stall.seller.trip_cells == Vector2i(9, 0), "%s, %s" % [stall.seller.worker_name(), str(stall.seller.trip_cells)])
	ok("идёт по дороге, а не дымовым шагом; над ним — «иду работать»", stall.seller.path_cells() == 9
			and not bool(stall.seller.worker_spot()["smoke"]) and stall.seller.why_short() == "иду работать",
			"%d клеток" % stall.seller.path_cells())
	# Пока продавец идёт, покупатель сам из сундука не берёт.
	await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.WAIT and float(c["t"]) >= Balance.STALL_SERVE + 0.2, 4.0)
	ok("продавец уже идёт — покупатель ждёт его, сам из сундука не берёт", int(c["st"]) == Stall.Cs.WAIT
			and stall.seller_active() and chest_count(chest, int(next[0])) == int(next[1]) + 2,
			"состояние %d" % int(c["st"]))
	var sold: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY,
			9.0 * Balance.WORKER_STEP + Balance.STALL_SELLER_SERVE + 3.0)
	ok("дошёл и отдал заказ из сундука: рыбки, сердечко, счёт продавца", sold and chest_count(chest, int(next[0])) == 2
			and int(_farm()["hearts"]) == hearts0 + 1 and stall.seller.moved == 1,
			"в сундуке %d, продал %d" % [chest_count(chest, int(next[0])), stall.seller.moved])
	ok("выручку продавец кладёт в копилку рядом — хозяйство само платит работникам; хозяину об этом сказано",
			pail.fish == int(c["pay"]) and pail.fish >= 1 and note_has("Выручку продавец кладёт в копилку"),
			"в копилке %d, заплатили %d" % [pail.fish, int(c["pay"])])
	ok("ярмарка видит ровно оплату продавцу", Game.fair.view(player)["cash"][1] == int(c["pay"]))
	Game.fair.command(player, Game.NeighborFair.Act.LEAVE)
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	await wait(1.3)
	ok("покупателей больше нет, идти некуда — продавец ждёт за прилавком, без подписи-жалобы",
			stall.seller.worker > 0 and stall.seller.state == Workplace.St.IDLE and stall.seller.why == Workplace.Why.NOTHING
			and stall.seller.why_short() == "" and stall.seller.state_text() == "ждёт покупателей", stall.seller.state_text())
	ok("стоит за прилавком — со стороны, противоположной очереди", signf(stall.seller.stand_at().x) == -float(stall.side)
			and absf(stall.seller.stand_at().x) == WorkSeller.STAND_PX and stall.seller.show_behind_parent,
			str(stall.seller.stand_at()))
	# Подсказки, доска и прицел.
	var hint: String = stall.logic_hint()
	ok("подсказка прилавка называет продавца и влезает в плашку", hint == "[E] — за прилавком %s, ждём покупателя" % who
			and (hint + " · [X] — забрать").length() <= 60, "%s (%d)" % [hint, hint.length()])
	ok("E у прилавка говорит, кто за ним стоит", stall.status_line().contains("за ним %s: ждёт покупателей" % who),
			stall.status_line())
	var row: Dictionary = {}
	for sec in FarmBoard.build(player)["sections"]:
		for r in sec["rows"]:
			if String(r["name"]) == "%s · прилавок" % who:
				row = r
	ok("доска хозяйства: продавец — в работниках, ждёт своего часа, со счётом", not row.is_empty()
			and String(row["text"]) == "ждёт покупателей" and int(row["mark"]) == FarmBoard.Mark.IDLE
			and String(row["num"]) == "продал за смену 1", str(row))
	var body: Vector2 = stall.global_position + stall.seller.stand_at() + Vector2(0.0, -14.0)
	ok("курсор на продавце — это прилавок (если под курсором нет другой постройки)",
			Workers.place_by_worker(body) == stall.seller
			and (World.machines.has(World.world_to_cell(body)) or player._aim_cell(body) == stall.cell))
	# Просят, а товара в сундуке нет — затор: подпись над продавцом и «?» на доске.
	_empty(chest)
	c = await _customer(stall)
	await wait_until(func() -> bool: return stall.seller.why == Workplace.Why.NO_SOURCE, 3.0)
	ok("заказа в сундуке нет — над продавцом «нет товара», на доске — «?»", stall.seller.why_short() == "нет товара"
			and FarmBoard.work_mark(stall.seller) == FarmBoard.Mark.ASK
			and stall.status_line().contains("%s отдаст" % who), stall.status_line())
	_stock_order(chest, c)
	var served: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY, Balance.STALL_SELLER_SERVE + 3.0)
	ok("хозяин положил товар в сундук — продавец отдал", served and stall.seller.moved == 2, "продал %d" % stall.seller.moved)
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)


## Положить в сундук заказ покупателя c.
func _stock_order(chest: Chest, c: Dictionary) -> void:
	Workplace.stow(chest, int(c["id"]), int(c["n"]))


# ------------------------------------------------------------------ ДЕЛО НА ПРЕЖНЕМ МЕСТЕ

func _busy_and_back() -> void:
	var stall: Stall = _stall()
	var chest: Chest = World.machines.get(_at(5)) as Chest
	var basket: WorkBasket = World.machines.get(_at(13)) as WorkBasket
	var who: String = stall.seller.worker_name()
	# У корзины появилось дело: сундук и яблоня с плодами.
	var store: Chest = _place("Chest", 14) as Chest
	_tree = World.add_planted("apple", _bx + 16, _base, -1.0)
	_fruit(6)
	var left: bool = await wait_until(func() -> bool: return basket.worker > 0, Balance.WORKER_SWITCH_WAIT + 4.0)
	ok("у корзины поспели плоды — продавец ушёл туда, где есть дело", left and stall.seller.worker == 0
			and basket.worker_name() == who, basket.worker_name())
	await wait_until(func() -> bool: return basket.state == Workplace.St.WORK, 9.0 * Balance.WORKER_STEP + 3.0)
	# Работник занят, хозяин рядом: покупатель берёт из сундука сам, как раньше.
	var pail: FishPail = World.machines.get(_at(6)) as FishPail
	var banked: int = pail.fish
	var next: Array = _stock(chest)
	var c: Dictionary = await _customer(stall)
	var sold: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY,
			Balance.STALL_ARRIVE + Balance.STALL_SERVE + 2.0)
	ok("работник занят — покупатель берёт из сундука сам, как раньше", sold and stall.seller.worker == 0
			and basket.worker > 0 and chest_count(chest, int(next[0])) == 0, "продавец %d" % stall.seller.worker)
	ok("взял сам при хозяине — рыбки хозяину в кошелёк, а не в копилку", pail.fish == banked, "в копилке %d" % pail.fish)
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	# Плоды кончились — работник свободен: к следующему покупателю он снова встаёт за прилавок.
	_fruit(0)
	await wait_until(func() -> bool: return basket.state == Workplace.St.IDLE and basket.why == Workplace.Why.NOTHING,
			Balance.BASKET_EVERY + 6.0)
	await wait(Balance.WORKER_SWITCH_WAIT + 1.2)
	_stock(chest)
	c = await _customer(stall)
	var back: bool = await wait_until(func() -> bool: return stall.seller.worker > 0, 2.5)
	var again: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY,
			9.0 * Balance.WORKER_STEP + Balance.STALL_SELLER_SERVE + 3.0)
	ok("плоды кончились — к новому покупателю работник снова встал за прилавок и продал", back and again
			and stall.seller.worker_name() == who, stall.seller.worker_name())
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	_empty(store)


# ------------------------------------------------------------------ ХОЗЯИН ДАЛЕКО

func _owner_far() -> void:
	var stall: Stall = _stall()
	var chest: Chest = World.machines.get(_at(5)) as Chest
	_empty(chest)
	# Покупатели дня уже приходили: день начинаем заново, чтобы было кому прийти.
	_farm()["came"] = 0
	var home: Vector2 = player.global_position
	player.global_position = home + Vector2(float((Balance.STALL_REACH + 12) * World.TILE), 0.0)
	await wait(0.8)
	ok("хозяин дальше %d клеток, но за прилавком работник — прилавок открыт" % Balance.STALL_REACH,
			stall.why == Stall.Why.OPEN and stall.remote and stall.seller_active(), "why %d" % stall.why)
	# Заказа в сундуке нет — без хозяина покупатель не приходит.
	var came0: int = int(_farm()["came"])
	stall._next_t = 0.05
	await wait(2.4)
	ok("без хозяина покупатель не приходит, пока его заказа нет в сундуке", int(_farm()["came"]) == came0
			and stall.queue.is_empty(), "пришло %d" % (int(_farm()["came"]) - came0))
	# Заказ появился — пришёл, и продавец отдал.
	var next: Array = _stock(chest)
	var hearts0: int = int(_farm()["hearts"])
	var arrived: bool = await wait_until(func() -> bool: return int(_farm()["came"]) > came0, 3.0)
	stall._next_t = 999.0
	var c: Dictionary = stall.queue[stall.queue.size() - 1] if not stall.queue.is_empty() else {}
	var sold: bool = not c.is_empty() and await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY,
			Balance.STALL_ARRIVE + Balance.STALL_SELLER_SERVE + 3.0)
	ok("заказ лёг в сундук — покупатель пришёл, продавец отдал без хозяина", arrived and sold
			and chest_count(chest, int(next[0])) == 0 and int(_farm()["hearts"]) == hearts0 + 1,
			"сердечек %d" % int(_farm()["hearts"]))
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	# В сундуке — заказ не следующего по плану, а того, кто за ним: приходит он. Раньше первый
	# по плану без товара держал за собой всех, и прилавок с продавцом простаивал.
	var plan: Array = _farm()["plan"]
	var k: int = int(_farm()["came"])
	plan[k] = [IDs.I.FLOWER, 6, 1]
	plan[k + 1] = [IDs.I.COAL, 5, 1]
	Workplace.stow(chest, IDs.I.COAL, 5)
	stall._next_t = 0.05
	var jumped: bool = await wait_until(func() -> bool: return int(_farm()["came"]) > k, 3.0)
	stall._next_t = 999.0
	var q: Dictionary = stall.queue[stall.queue.size() - 1] if not stall.queue.is_empty() else {}
	var given: bool = not q.is_empty() and await wait_until(func() -> bool: return int(q["st"]) == Stall.Cs.HAPPY,
			Balance.STALL_ARRIVE + Balance.STALL_SELLER_SERVE + 3.0)
	ok("в сундуке заказ не первого по плану: приходит тот, чей товар есть, продавец отдаёт — план не стоит",
			jumped and given and int(q.get("id", 0)) == IDs.I.COAL and chest_count(chest, IDs.I.COAL) == 0
			and int((plan[k] as Array)[0]) == IDs.I.COAL and int((plan[k + 1] as Array)[0]) == IDs.I.FLOWER, str(plan))
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	# Покупатель уже ждёт, а товар из сундука забрали: терпение стоит, никто не обижен.
	c = stall._arrive(int(plan[0][0]), int(plan[0][1]), int(plan[0][2]))
	await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.WAIT, Balance.STALL_ARRIVE + 1.0)
	await wait(0.7)
	var left0: float = float(c["left"])
	await wait(1.2)
	var twin: Stall = MachineBase.create("Stall") as Stall
	twin.apply_net_state(stall.net_state())
	var held: bool = twin.queue.size() == 1 and bool(twin.queue[0].get("hold", false))
	var before: float = float(twin.queue[0]["left"]) if twin.queue.size() == 1 else -1.0
	twin._client_tick(1.0)
	ok("хозяин далеко, заказа в сундуке нет — терпение покупателя стоит (и у клиента)",
			is_equal_approx(float(c["left"]), left0) and held and float(twin.queue[0]["left"]) == before,
			"%.1f → %.1f" % [left0, float(c["left"])])
	twin.free()
	# Копилка полна: выручка — хозяину, через край не кладут.
	var pail: FishPail = World.machines.get(_at(6)) as FishPail
	pail.fish = Balance.PAIL_CAP
	_stock_order(chest, c)
	var later: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY, Balance.STALL_SELLER_SERVE + 3.0)
	ok("товар появился — продавец отдал и этому; полная копилка лишнего не берёт", later and pail.fish == Balance.PAIL_CAP,
			"в копилке %d" % pail.fish)
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	# Ночь: работники спят — без хозяина прилавок закрыт.
	Game.time_of_day = 0.8
	await wait(1.0)
	ok("ночью работники спят: без хозяина прилавок закрыт", stall.why == Stall.Why.FAR and not stall.seller_active()
			and stall.seller.state == Workplace.St.SLEEP and stall.status_line().contains("может встать работник"),
			"why %d" % stall.why)
	Game.time_of_day = 0.2
	player.global_position = home
	player.vel = Vector2.ZERO
	await wait(1.0)


# ------------------------------------------------------------------ СРОЧНОЕ ДЕЛО: ПОКУПАТЕЛЬ ЖДЁТ

## Хозяин далеко, оба работника заняты у корзин, а к прилавку пришёл покупатель за товаром из
## сундука: отдать его может только продавец. Место продавца зовёт сразу — идёт ближний из двоих,
## как только кончит ходку, вахту не достояв; дальний остаётся при деле.
func _urgent_call() -> void:
	var stall: Stall = _stall()
	var chest: Chest = World.machines.get(_at(5)) as Chest
	var far_basket: WorkBasket = World.machines.get(_at(13)) as WorkBasket
	_empty(chest)
	stall.queue.clear()
	_farm()["came"] = 0
	var who: String = stall.seller.worker_name()
	# Вторая корзина — ближе к прилавку; дело у обеих: яблоня с плодами в досягаемости каждой.
	var near_basket: WorkBasket = _place("Basket", 9) as WorkBasket
	_place("Chest", 10)
	_fruit(60)
	var went: bool = await wait_until(func() -> bool: return near_basket.worker > 0, Balance.WORKER_SWITCH_WAIT + 4.0)
	ok("покупателей нет, у корзин поспели плоды — продавец ушёл к ближней: дорога в счёт", went
			and near_basket.worker_name() == who and far_basket.worker == 0 and stall.seller.worker == 0,
			"ближняя %d, дальняя %d" % [near_basket.worker, far_basket.worker])
	far_basket.hire(player, 8)
	var other: String = far_basket.worker_name()
	await wait_until(func() -> bool: return near_basket.state == Workplace.St.WORK and far_basket.state == Workplace.St.WORK,
			12.0 * Balance.WORKER_STEP + 4.0)
	ok("место продавца срочное, только когда хозяин далеко: рядом с хозяином покупатель берёт из сундука сам",
			not stall.remote and not stall.seller.urgent())
	var home: Vector2 = player.global_position
	player.global_position = home + Vector2(float((Balance.STALL_REACH + 12) * World.TILE), 0.0)
	await wait(0.8)
	var next: Array = _stock(chest)
	var c: Dictionary = await _customer(stall)
	ok("хозяин далеко, оба работника при деле, покупатель пришёл за товаром из сундука — место продавца зовёт",
			not c.is_empty() and stall.remote and stall.seller.urgent() and stall.seller.work_why() == Workplace.Why.NONE
			and near_basket.worker > 0 and far_basket.worker > 0, "why %d" % stall.seller.work_why())
	var took: bool = await wait_until(func() -> bool: return stall.seller.worker > 0, Balance.BASKET_EVERY + 5.0)
	ok("после ходки к прилавку идёт ближний работник, вахту не достояв; дальний остаётся при деле", took
			and stall.seller.worker_name() == who and near_basket.worker == 0 and far_basket.worker_name() == other,
			"за прилавком %s, у дальней корзины %s" % [stall.seller.worker_name(), far_basket.worker_name()])
	var sold: bool = not c.is_empty() and await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY,
			6.0 * Balance.WORKER_STEP + Balance.STALL_SELLER_SERVE + 3.0)
	ok("дошёл и отдал заказ, пока полоска зелёная", sold and chest_count(chest, int(next[0])) == 0,
			"в сундуке %d" % chest_count(chest, int(next[0])))
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	# Убрать за собой: плодов нет, второй работник и ближняя корзина — долой, хозяин дома.
	_fruit(0)
	far_basket._release()
	remove_machine(_at(9))
	remove_machine(_at(10))
	player.global_position = home
	player.vel = Vector2.ZERO
	await wait(1.0)


# ------------------------------------------------------------------ ХОЗЯИН РЯДОМ, НО НЕ У ПРИЛАВКА

func _owner_nearby() -> void:
	var stall: Stall = _stall()
	var chest: Chest = World.machines.get(_at(5)) as Chest
	_empty(chest)
	stall.queue.clear()
	_farm()["came"] = 0
	var home: Vector2 = player.global_position
	var near: int = Balance.STALL_SELF_CELLS + 3
	var aside: Vector2 = Vector2(World.cell_to_world(_at(4 + near)).x, home.y)
	# Хозяин чинит что-то в шести клетках от прилавка; продавец на месте.
	player.global_position = aside
	player.vel = Vector2.ZERO
	await wait(0.8)
	ok("хозяин в %d клетках от прилавка, продавец есть — торгует продавец, а не хозяин" % near,
			stall.why == Stall.Why.OPEN and not stall.remote and stall.owner_away and stall._seller_ready()
			and near <= Balance.STALL_AT_CELLS, "away %s, remote %s" % [str(stall.owner_away), str(stall.remote)])
	var came0: int = int(_farm()["came"])
	var left0: int = int(_farm()["left"])
	stall._next_t = 0.05
	await wait(2.4)
	ok("за товаром, которого нет в сундуке, никто не приходит — обижаться некому", int(_farm()["came"]) == came0
			and stall.queue.is_empty() and int(_farm()["left"]) == left0 and stall.waits_owner
			and stall.logic_hint() == "Покупатели ждут хозяина у прилавка", stall.logic_hint())
	ok("хозяину сказано, что его ждут и что товар в сундуке всё решит", note_has("ждут тебя"))
	# Тот же заказ в сундуке — приходит, продавец отдаёт.
	_farm()["streak"] = 6
	_farm()["half"] = 0
	var next: Array = _stock(chest)
	var arrived: bool = await wait_until(func() -> bool: return int(_farm()["came"]) > came0, 3.0)
	stall._next_t = 999.0
	var c: Dictionary = stall.queue[stall.queue.size() - 1] if not stall.queue.is_empty() else {}
	var sold: bool = not c.is_empty() and await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY,
			Balance.STALL_ARRIVE + Balance.STALL_SELLER_SERVE + 3.0)
	ok("товар лёг в сундук — покупатель пришёл, продавец отдал, хозяин работу не бросал", arrived and sold
			and chest_count(chest, int(next[0])) == 0)
	await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	ok("продажа работником после шести довольных даёт полторы цены с переносом остатка",
			sold and int(c["pay"]) * 2 + int(_farm()["half"]) == int(c["price"]) * 3 and int(_farm()["streak"]) == 7)
	# Хозяин подошёл к самому прилавку — торгует сам: приходят и за тем, чего в сундуке нет.
	player.global_position = home
	player.vel = Vector2.ZERO
	await wait(0.8)
	came0 = int(_farm()["came"])
	stall._next_t = 0.05
	var came: bool = await wait_until(func() -> bool: return int(_farm()["came"]) > came0, 3.0)
	stall._next_t = 999.0
	ok("хозяин у самого прилавка (ближе %d клеток) — встречает покупателей сам: пришёл и тот, чьего товара нет" % Balance.STALL_SELF_CELLS,
			came and not stall.owner_away and not stall.queue.is_empty(), "away %s" % str(stall.owner_away))
	stall.queue.clear()
	# Работников нет вовсе — «у прилавка» по-прежнему в десяти клетках: торговать больше некому.
	var keep_w: int = stall.seller.worker
	var keep_s: int = stall.seller.state
	stall.seller.worker = 0
	stall.seller.state = Workplace.St.EMPTY
	player.global_position = aside
	await wait(0.8)
	ok("без работников хозяин в %d клетках — «у прилавка», как раньше" % near, not stall._seller_ready()
			and not stall.owner_away and not stall.remote)
	stall.seller.worker = keep_w
	stall.seller.state = keep_s
	player.global_position = home
	player.vel = Vector2.ZERO
	_farm()["came"] = 0
	await wait(0.8)


# ------------------------------------------------------------------ НАНЯТЬ И СНЯТЬ

func _hire_and_pickup() -> void:
	var stall: Stall = _stall()
	var basket: WorkBasket = World.machines.get(_at(13)) as WorkBasket
	var who: String = stall.seller.worker_name() if stall.seller.worker > 0 else basket.worker_name()
	# Снял прилавок с продавцом: рядом свободная корзина — он переходит к ней.
	if stall.seller.worker == 0:
		basket.send_worker(stall.seller)
		await wait(9.0 * Balance.WORKER_STEP + 0.6)
	ok("продавец за прилавком, корзина свободна", stall.seller.worker > 0 and basket.worker == 0)
	stall.dismantle()
	await wait(0.2)
	ok("снял прилавок — продавец перешёл на свободное место хозяина", _stall() == null and basket.worker > 0
			and basket.worker_name() == who, basket.worker_name())
	# Снял и корзину — работник ждёт; новый прилавок берёт ждущего.
	basket.dismantle()
	await wait(0.2)
	ok("свободных мест нет — работник ждёт новое", Workers.waiting_of(_uid).size() == 1)
	var fresh: Stall = _place("Stall", 4) as Stall
	await wait(0.8)
	ok("поставил прилавок — ждавший работник встал за него", fresh.seller.worker > 0 and fresh.seller.worker_name() == who
			and Workers.waiting_of(_uid).is_empty(), fresh.seller.worker_name())
	# Расколдованный котик остаётся и у прилавка: других свободных мест нет.
	fresh.seller.worker = 0
	fresh.seller.state = Workplace.St.EMPTY
	var res: Dictionary = Workers.hire(player, fresh.global_position)
	ok("расколдованный котик остаётся работать у прилавка", res["place"] == fresh.seller and fresh.seller.worker > 0
			and Tr.shown(String(res["text"])).contains("стоит за прилавком"), Tr.shown(String(res["text"])))
	# Запасной прилавок работников не берёт.
	var spare: Stall = _place("Stall", 9) as Stall
	await wait(0.8)
	ok("у запасного прилавка место продавца закрыто", spare.why == Stall.Why.SPARE and not spare.seller.open_for_hire()
			and fresh.seller.open_for_hire())
	remove_machine(_at(9))


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _net_and_save() -> void:
	var stall: Stall = _stall()
	stall.seller.moved = 3
	stall.seller.state = Workplace.St.COME
	stall.seller.trip_cells = Vector2i(7, -2)
	stall.seller.progress = 0.5
	var twin: Stall = MachineBase.create("Stall") as Stall
	var used: int = twin.apply_net_state(stall.net_state())
	ok("запись сети прилавка несёт продавца: кто, что делает, откуда идёт", Stall.NET_SELLER == WorkSeller.NET_SELLER
			and used == stall.net_state().size() and twin.seller.worker == stall.seller.worker
			and twin.seller.state == Workplace.St.COME and twin.seller.trip_cells == Vector2i(7, -2) and twin.seller.moved == 3
			and absf(twin.seller.progress - 0.5) < 0.01, "прочитано %d из %d" % [used, stall.net_state().size()])
	twin.free()
	stall.seller.state = Workplace.St.IDLE
	stall.seller.trip_cells = Vector2i.ZERO
	var copy: Stall = MachineBase.create("Stall") as Stall
	copy.load_state(stall.save_state())
	ok("сохранение помнит продавца: имя, оплаченную смену и счёт", copy.seller.worker == stall.seller.worker
			and copy.seller.paid_day == stall.seller.paid_day and copy.seller.moved == 3
			and copy.seller.state == Workplace.St.IDLE)
	copy.free()
	var old: Dictionary = stall.save_state()
	old.erase("seller")
	var plain: Stall = MachineBase.create("Stall") as Stall
	plain.load_state(old)
	ok("сохранение без продавца читается: место свободно", plain.seller.worker == 0 and plain.seller.state == Workplace.St.EMPTY)
	plain.free()


func _cleanup() -> void:
	for dx in [4, 5, 6, 9, 13, 14]:
		var m = World.machines.get(_at(dx))
		if m != null and is_instance_valid(m):
			if m is Stall:
				(m as Stall).queue.clear()
				(m as Stall).seller.worker = 0
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is Chest:
				_empty(m)
			remove_machine(_at(dx))
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
