extends ScenarioBase
## Пустой пруд и простой без дела (игра ребёнка 21.12.2026; docs/workers.md § 4): ребёнок выкопал
## пруд, налил воды, поставил удочку, нанял рыбака, поставил копилку и корзину без сундука — и две
## смены рыбаки брали по рыбке, не принося ничего, а как завести рыбу, он не понял.
##  * удочка с работником у пустого пруда: подсказка и строка по E — «в пруду нет рыбы», а не
##    «рыбы мало»; E говорит, как завести рыбу (WorkRod.STOCK_HOW); у удочки без работника — то же;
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
			and rod.logic_hint().contains("в пруду нет рыбы") and not rod.status_line().contains("рыбы мало"),
			"%s | %s" % [rod.status_line(), rod.logic_hint()])
	UI.hud.clear_notes()
	rod.interact(player)
	ok("E у удочки с рыбаком — как завести рыбу", note_has(Tr.shown(WorkRod.STOCK_HOW)), " | ".join(PackedStringArray(note_texts())))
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


## Удочка без работника у пустого пруда: E — то же объяснение.
func _free_rod(rod: WorkRod) -> void:
	UI.hud.clear_notes()
	rod.interact(player)
	ok("E у свободной удочки у пустого пруда — как завести рыбу", note_has(Tr.shown(WorkRod.STOCK_HOW)),
			" | ".join(PackedStringArray(note_texts())))
	await wait(0.1)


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
