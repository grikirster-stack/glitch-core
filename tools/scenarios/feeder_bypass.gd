extends ScenarioBase
## Тележка везёт плоды мимо кормушки (стенд завода, docs/playtest-farm-factory-2026-12.md,
## находка 4: «на складе 170 вишен, черви спят голодными»; WormFeeder.cart_bypass):
##  * сундук с яблоками → тележка → сундук → кормушка: тележка кладёт плоды в первый сундук на
##    пути, и до кормушки они не доходят — кормушка это знает;
##  * E у пустой кормушки, строка хозяину, когда червь проголодался, слово норы и строка доски
##    хозяйства говорят, почему кормушка пуста и что сделать;
##  * тележка возит уголь, перед кормушкой ящик заказа, сундука на пути нет — тележки мимо нет,
##    и тележка везёт плоды в кормушку;
##  * перед кормушкой ящик запроса — так и названо;
##  * кормушка не пуста — E говорит прежнее.

var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var _placed: Array = []
var _fish_was: bool = false


func run() -> void:
	_fish_was = Game.fish_in_scenario
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x - 6
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	await wait(0.3)
	_line()
	_words()
	_no_bypass()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null:
		if m.has_method("stamp"):
			m.call("stamp", player)
		elif m is Chest:
			(m as Chest).owner_uid = _uid
		_placed.append(m)
	return m


func _cart() -> WorkCart:
	return World.machines.get(Vector2i(_bx + 1, _row)) as WorkCart


func _feeder() -> WormFeeder:
	return World.machines.get(Vector2i(_bx + 5, _row)) as WormFeeder


func _burrow() -> WormBurrow:
	return World.machines.get(Vector2i(_bx + 6, _row)) as WormBurrow


# ------------------------------------------------------------------ ЛИНИЯ ТЕЛЕЖКИ

## Сундук с яблоками, тележка носом вправо, через клетку — сундук, ещё через клетку — кормушка,
## за ней нора с червём и ящик запроса.
func _line() -> void:
	var src: Chest = _place("Chest", 0) as Chest
	var cart: WorkCart = _place("Cart", 1) as WorkCart
	var mid: Chest = _place("Chest", 3) as Chest
	var feeder: WormFeeder = _place("WormFeeder", 5) as WormFeeder
	var burrow: WormBurrow = _place("WormBurrow", 6) as WormBurrow
	var box: RequestBox = _place("RequestBox", 7) as RequestBox
	if src == null or cart == null or mid == null or feeder == null or burrow == null or box == null:
		ok("линия тележки встала", false)
		return
	cart.set_process(false)
	burrow.set_process(false)
	while cart.line_dir() != Vector2i(1, 0):
		cart.turn()
	src.receive_item(IDs.I.APPLE, 20)
	burrow.adopt(player, 1)
	var plan: Dictionary = cart._plan()
	ok("тележка кладёт яблоки в первый сундук на пути, а не в кормушку", int(plan.get("k", -1)) == 2
			and int(plan.get("id", IDs.I.NONE)) == IDs.I.APPLE, str(plan))
	var miss: Dictionary = feeder.cart_bypass()
	ok("кормушка знает: тележка везёт мимо, плоды забирает сундук перед ней", miss.get("cart") == cart
			and miss.get("chest") == mid, str(miss))


# ------------------------------------------------------------------ СЛОВА

func _words() -> void:
	var feeder: WormFeeder = _feeder()
	var burrow: WormBurrow = _burrow()
	if feeder == null or burrow == null:
		return
	UI.hud.clear_notes()
	select_empty_slot()
	feeder.interact(player)
	ok("E у пустой кормушки — почему она пуста и что сделать",
			note_has("Кормушка пуста: тележка кладёт плоды в сундук перед ней") and note_has("Поставь кормушку ближе к тележке"),
			_notes())
	# Червь собирается в рейс, а кормушка пуста: уснул — и сказано почему.
	UI.hud.clear_notes()
	burrow._hungry_said = false
	burrow._try_leave()
	ok("червь проголодался — строка хозяину: плоды тележки забирает сундук перед кормушкой",
			burrow.state == WormBurrow.St.SLEEP and note_has("проголодался и уснул: плоды тележки забирает сундук перед кормушкой"),
			_notes())
	ok("слово норы — то же", Tr.shown(burrow.status_pack()).contains("голоден и спит: плоды тележки забирает сундук перед кормушкой"),
			Tr.shown(burrow.status_pack()))
	var row: Dictionary = {}
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if String(r["name"]).ends_with("· червь"):
				row = r
	ok("доска хозяйства: червь зовёт — «голоден и спит: плоды тележки забирает сундук перед кормушкой»",
			String(row.get("text", "")) == "голоден и спит: плоды тележки забирает сундук перед кормушкой"
			and int(row.get("mark", -1)) == FarmBoard.Mark.ASK, str(row))


# ------------------------------------------------------------------ КОГДА ТЕЛЕЖКИ МИМО НЕТ

func _no_bypass() -> void:
	var cart: WorkCart = _cart()
	var feeder: WormFeeder = _feeder()
	var burrow: WormBurrow = _burrow()
	if cart == null or feeder == null or burrow == null:
		return
	cart.only = IDs.I.COAL
	ok("тележка возит уголь — плодов мимо кормушки она не везёт", feeder.cart_bypass().is_empty())
	cart.only = IDs.I.NONE
	# Перед кормушкой ящик заказа: набрал заказ — тележка везёт дальше, это не «мимо».
	var mid_cell: Vector2i = Vector2i(_bx + 3, _row)
	remove_machine(mid_cell)
	var order: OrderBox = _place("OrderBox", 3) as OrderBox
	ok("перед кормушкой ящик заказа — он плоды навсегда не забирает: тележки мимо нет", order != null
			and feeder.cart_bypass().is_empty())
	remove_machine(mid_cell)
	var req: RequestBox = _place("RequestBox", 3) as RequestBox
	var miss: Dictionary = feeder.cart_bypass()
	ok("перед кормушкой ящик запроса — так и названо", req != null and miss.get("chest") == req
			and Tr.shown(burrow.bypass_word()) == "плоды тележки забирает ящик запроса перед кормушкой", Tr.shown(burrow.bypass_word()))
	remove_machine(mid_cell)
	var plan: Dictionary = cart._plan()
	ok("сундука на пути нет — тележка везёт яблоки в кормушку, и доска говорит прежнее", feeder.cart_bypass().is_empty()
			and int(plan.get("k", -1)) == 4 and burrow.bypass_word() == ""
			and Tr.shown(burrow.status_pack()).contains("Положи лакомство в кормушку"), str(plan))
	# Кормушка не пуста — E говорит прежнее, даже если тележка снова везёт мимо.
	_place("Chest", 3)
	feeder.receive_item(IDs.I.APPLE, 2)
	UI.hud.clear_notes()
	select_empty_slot()
	feeder.interact(player)
	ok("в кормушке есть лакомства — E говорит, сколько их, а не про тележку", note_has("Кормушка: 2 из")
			and not note_has("тележка кладёт"), _notes())


func _cleanup() -> void:
	for m in _placed:
		if m != null and is_instance_valid(m):
			if m is WormBurrow:
				(m as WormBurrow).has_worm = false
			remove_machine((m as MachineBase).cell)
	Game.farm.clear()
	Game.fish_in_scenario = _fish_was


func _notes() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		parts.append(String(n.get("text", "")))
	return " | ".join(parts)
