extends ScenarioBase
## Пустой пруд и простой без дела (игра ребёнка 21.12.2026; docs/workers.md § 4): ребёнок выкопал
## пруд, налил воды, поставил удочку, нанял рыбака, поставил копилку и корзину без сундука — и две
## смены рыбаки брали по рыбке, не принося ничего, а как завести рыбу, он не понял.
##  * удочка с работником у пустого пруда: подсказка и строка по E — «в пруду нет рыбы», а не
##    «рыбы мало»; рыбок нигде нет — E говорит, как завести рыбу (WorkRod.STOCK_HOW);
##  * две рыбки в копилке — E выпускает их в пустой пруд, и он оживает; пока рыба есть, E их не тратит;
##  * рыбак сам кормит рыбу плодом из сундука рядом, последний плод не трогает;
##  * новая смена: рыбак у пустого пруда рыбку за смену не берёт и ждёт дела, а не «рыбку»;
##  * рыба в пруду появилась — рыбак берёт рыбку за смену и идёт ловить;
##  * «рыбы мало» — дело будет само: за смену платят, как раньше;
##  * корзина без сундука на новой смене рыбку не берёт, строка — чего не хватает.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _day0: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_day0 = Game.day_number
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	await wait(0.3)
	_dig_pond(6, 4)
	var pail: FishPail = _place("Pail", 3) as FishPail
	var rod: WorkRod = _place("Rod", 5) as WorkRod
	if pail == null or rod == null:
		ok("копилка и удочка поставлены", false)
		finish()
		return
	pail.fish = 10
	rod._look()
	ok("пруд выкопан и налит, рыбы в нём нет", rod.water != Vector2i.ZERO and rod.fish_cap > 0 and rod.fish_n == 0,
			"вода %s, рыб %d из %d" % [str(rod.water), rod.fish_n, rod.fish_cap])
	await _free_rod(rod)
	ok("расколдованный котик остаётся рыбаком у удочки", Workers.try_hire(player, rod.global_position).contains("ловит рыбу")
			and rod.worker > 0)
	await wait(2.5)
	ok("рыбак у пустого пруда ждёт: «в пруду нет рыбы», а не «рыбы мало»", rod.state == Workplace.St.IDLE
			and rod.why == Workplace.Why.NOTHING and rod.status_line().contains("в пруду нет рыбы")
			and rod.logic_hint().contains("Рыбы нет") and not rod.status_line().contains("рыбы мало"),
			"%s | %s" % [rod.status_line(), rod.logic_hint()])
	UI.hud.clear_notes()
	rod.interact(player)
	ok("E у удочки с рыбаком — две рыбки из копилки ушли в пруд", note_has("Две рыбки из копилки") and pail.fish == 8
			and rod.fish_n == 2, "в копилке %d, рыб %d | %s" % [pail.fish, rod.fish_n, " | ".join(PackedStringArray(note_texts()))])
	rod.interact(player)
	ok("рыба в пруду есть — E копилку не трогает", pail.fish == 8 and rod.fish_n == 2, "в копилке %d" % pail.fish)
	pail.fish = 10
	rod._carry = 0
	rod._go(Workplace.St.IDLE, Workplace.Why.NONE)
	rod.body()["fish"] = 0.0
	rod._look()
	# Новая смена: рыбка за смену ещё не взята.
	Game.day_number += 1
	var waited: bool = await wait_until(func() -> bool: return rod.state == Workplace.St.IDLE and rod._no_work == Workplace.Why.NOTHING,
			Balance.WORKER_PAY_CHECK + 2.0)
	await wait(Balance.WORKER_PAY_CHECK + 0.5)
	ok("новая смена у пустого пруда: рыбку за смену рыбак не берёт и ждёт дела, а не рыбку", waited and pail.fish == 10
			and rod.paid_day != Game.day_number and rod.why == Workplace.Why.NOTHING and not rod.status_line().contains("рыбку за смену"),
			"в копилке %d, %s" % [pail.fish, rod.status_line()])
	# Рыбу завели: дело есть — рыбка за смену и работа.
	rod.body()["fish"] = 4.0
	var paid: bool = await wait_until(func() -> bool: return rod.paid_day == Game.day_number, Balance.WORKER_PAY_CHECK + 4.0)
	var working: bool = await wait_until(func() -> bool: return rod.state == Workplace.St.WORK, 4.0)
	ok("рыба в пруду — рыбак берёт рыбку за смену и идёт ловить", paid and working and pail.fish == 10 - Balance.WORKER_PAY,
			"в копилке %d, состояние %d" % [pail.fish, rod.state])
	_feeds(rod)
	# «Рыбы мало» — дело будет само: за смену платят, как раньше.
	rod._carry = 0
	rod._go(Workplace.St.IDLE, Workplace.Why.NONE)
	rod.body()["fish"] = 1.2
	Game.day_number += 1
	var fish_before: int = pail.fish
	paid = await wait_until(func() -> bool: return rod.paid_day == Game.day_number, Balance.WORKER_PAY_CHECK + 4.0)
	ok("«рыбы мало» — рыбку за смену берёт, как раньше", paid and pail.fish == fish_before - Balance.WORKER_PAY
			and rod.setup_missing() == Workplace.Why.NONE, "в копилке %d → %d" % [fish_before, pail.fish])
	await _basket(pail)
	_cleanup()
	finish()


## Удочка без работника у пустого пруда, а рыбок нет ни в копилке, ни в кошельке: E объясняет.
func _free_rod(rod: WorkRod) -> void:
	var pail: FishPail = rod.linked_pail()
	pail.fish = 1
	var purse: int = Game.wallet()
	if purse > 0:
		Profile.spend_fish(purse, "", Game.fish_account())
	UI.hud.clear_notes()
	rod.interact(player)
	ok("рыбок нет — E у удочки говорит, как завести рыбу", note_has(Tr.shown(WorkRod.STOCK_HOW)) and rod.fish_n == 0 and pail.fish == 1,
			" | ".join(PackedStringArray(note_texts())))
	Profile.add_fish(3, "", Game.fish_account())
	rod.interact(player)
	ok("копилка пуста, рыбки в кошельке — E выпускает их", rod.fish_n == 2 and Game.wallet() == 1 and pail.fish == 1,
			"рыб %d, в кошельке %d" % [rod.fish_n, Game.wallet()])
	Profile.spend_fish(Game.wallet(), "", Game.fish_account())
	if purse > 0:
		Profile.add_fish(purse, "", Game.fish_account())
	pail.fish = 10
	rod.body()["fish"] = 0.0
	rod._look()
	await wait(0.1)


## Сундук с вишней у удочки: на новой ходке рыбак берёт одну и кормит рыбу; последнюю не берёт.
func _feeds(rod: WorkRod) -> void:
	var chest: Chest = put_machine("Chest", Vector2i(_bx + 4, _row), 0) as Chest
	if chest == null:
		ok("сундук у удочки поставлен", false)
		return
	chest.slots[0] = ItemStack.new(IDs.I.CHERRY, 2)
	rod.body()["fed"] = 0.0
	rod.body()["fish"] = 2.5
	rod._start_trip()
	ok("рыбак покормил рыбу вишней из сундука", float(rod.body()["fed"]) > 0.0 and Stall.chest_count(chest, IDs.I.CHERRY) == 1,
			"корма на %.0f с, вишен %d" % [float(rod.body()["fed"]), Stall.chest_count(chest, IDs.I.CHERRY)])
	rod.body()["fed"] = 0.0
	rod._start_trip()
	ok("последнюю вишню рыбак не берёт", Stall.chest_count(chest, IDs.I.CHERRY) == 1 and float(rod.body()["fed"]) <= 0.0)
	Stall.chest_take(chest, IDs.I.CHERRY, 1)
	remove_machine(chest.cell)


## Корзина без сундука: на новой смене рыбку не берёт, строка — чего не хватает.
func _basket(pail: FishPail) -> void:
	var basket: Workplace = _place("Basket", 1) as Workplace
	if basket == null:
		ok("корзина поставлена", false)
		return
	ok("работник у корзины", Workers.try_hire(player, basket.global_position) != "" and basket.worker > 0)
	await wait(2.5)
	var why0: int = basket.setup_missing()
	Game.day_number += 1
	var fish_before: int = pail.fish
	await wait(Balance.WORKER_PAY_CHECK * 2.0 + 1.0)
	ok("корзине не хватает сундука или деревьев — рыбку за смену работник не берёт, строка говорит, чего не хватает",
			why0 != Workplace.Why.NONE and basket.paid_day != Game.day_number and basket.state == Workplace.St.IDLE
			and basket.why == why0 and not basket.status_line().contains("рыбку за смену")
			and pail.fish >= fish_before - Balance.WORKER_PAY,
			"причина %d → %d, %s, в копилке %d → %d" % [why0, basket.why, basket.status_line(), fish_before, pail.fish])


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Пруд в полу коридора: w клеток в ширину, две в глубину, полный воды, рыбы в нём нет.
func _dig_pond(dx: int, w: int) -> void:
	for x in range(_bx + dx, _bx + dx + w):
		for y in [_base, _base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, _base + 2, IDs.T.STONE)
	for y in [_base, _base + 1]:
		World.set_tile(_bx + dx - 1, y, IDs.T.STONE)
		World.set_tile(_bx + dx + w, y, IDs.T.STONE)


func _cleanup() -> void:
	for dx in [1, 3, 5]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(Vector2i(_bx + dx, _row))
	for x in range(_bx + 6, _bx + 10):
		for y in [_base, _base + 1]:
			World.set_fluid(Vector2i(x, y), 0)
	Game.workers_waiting.clear()
	Game.waters_key = ""
	Game.waters = []
	Game.day_number = _day0
	Game.time_of_day = 0.3
	player.invuln = 0.0
