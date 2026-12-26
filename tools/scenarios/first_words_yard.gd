extends ScenarioBase
## «Первые слова». Что запоминает озеро до первой встречи с лапой.
## Ускоряем только время ходки и выпечки. Улов идёт из пруда в копилку,
## хлеб — из муки и угля в сундук, свет — через вход лампы.

const LAKE := 1 << 1
const HOUSE := 1 << 2
const LIGHTHOUSE := 1 << 7


func run() -> void:
	await wait(0.1)
	var old_work: int = Game.star_song.worked
	Game.star_song.worked = 0
	# Небольшой двор над лагерем. Пока разбираем ходку по шагам, часы мира стоят.
	var start := Vector2i(World.beacon_cell.x + 45, 9)
	for x in 14:
		World.set_tile(start.x + x, start.y + 1, IDs.T.STONE)
	_fishing(start)
	_bakery(start + Vector2i(9, 0))
	_lamp(start + Vector2i(13, 0))
	for x in 14:
		remove_machine(start + Vector2i(x, 0))
	clear_box(start, 14, 4)
	ok("постройки сняли, а три дела остались", Game.star_song.worked == (LAKE | HOUSE | LIGHTHOUSE))
	Game.star_song.worked = old_work
	finish()


func _fishing(start: Vector2i) -> void:
	var rod := put_machine("Rod", start + Vector2i(2, 0), 0) as WorkRod
	var pail := put_machine("Pail", start, 0) as FishPail
	if rod == null or pail == null:
		return
	var waiting: Dictionary = Game.workers_waiting
	Game.workers_waiting = {}
	rod.stamp(player)
	Game.workers_waiting = waiting
	pail.stamp(player)
	var old_waters: Array = Game.waters
	var old_key: String = Game.waters_key
	var old_farm: Dictionary = Game.farm
	Game.waters = []
	Game.waters_key = ""
	Game.farm = {}
	for x in range(3, 7):
		for y in [1, 2]:
			var cell := start + Vector2i(x, y)
			World.set_tile(cell.x, cell.y, IDs.T.AIR)
			World.set_fluid(cell, World.FLUID_MAX)
	rod._look()
	var pond := rod.body()
	ok("у удочки свой пруд на четыре рыбки", pond.get("cap", 0) == 4)
	rod._midway()
	rod._finish_trip()
	ok("пустая ходка не открывает озеро", rod.moved == 0 and pail.fish == 0 and Game.star_song.worked == 0)
	pond["fish"] = 4.0
	rod._start_trip()
	rod._midway()
	ok("рыба уже на крючке, но ходка ещё не закончена", rod.state == Workplace.St.WORK
			and pond["fish"] == 3.0 and Game.star_song.worked == 0)
	rod._finish_trip()
	ok("улов в копилке открывает озеро", pail.fish == 1 and rod.moved == 1 and Game.star_song.worked == LAKE)
	Game.waters = old_waters
	Game.waters_key = old_key
	Game.farm = old_farm


func _bakery(at: Vector2i) -> void:
	var other := put_machine("Oven", at - Vector2i.RIGHT, 0) as Oven
	var chest := put_machine("Chest", at, 0) as Chest
	var oven := put_machine("Oven", at + Vector2i.RIGHT, 0) as Oven
	if other == null or chest == null or oven == null:
		return
	other.placed_by = NetCodec.FAIR_TRADER_UID
	oven.placed_by = WormPets.uid_of(player)
	for stove: Oven in [other, oven]:
		stove.bake = Oven.BREAD
		stove.receive_item(IDs.I.FLOUR, Balance.BREAD_FLOUR)
		stove.receive_item(IDs.I.COAL, Balance.BREAD_COAL)
		stove._process(Balance.OVEN_BAKE_TIME * 0.5)
	ok("обе печки пекут, домика ещё нет", other.baking and oven.baking and Game.star_song.worked == LAKE)
	other._process(Balance.OVEN_BAKE_TIME * 0.5)
	ok("хлеб из чужого двора домик не открывает", other.made == 1 and Game.star_song.worked == LAKE)
	var before: int = chest.slots[0].count
	oven._process(Balance.OVEN_BAKE_TIME * 0.5)
	ok("свой хлеб в сундуке добавляет домик к озеру", oven.made == 1 and chest.slots[0].id == IDs.I.BREAD
			and chest.slots[0].count == before + 1 and Game.star_song.worked == (LAKE | HOUSE))


func _lamp(at: Vector2i) -> void:
	var lamp := put_machine("SignalLamp", at, 0) as SignalLamp
	if lamp == null:
		return
	lamp.placed_by = WormPets.uid_of(player)
	lamp.beam_pass(0, 1)
	lamp.beam_reset_inputs()
	ok("предварительная трассировка луча не открывает маяк", lamp.lit_color == 1
			and Game.star_song.worked == (LAKE | HOUSE))
	lamp.set_splash_dirty(true)
	lamp.logic_step(1)
	ok("лампа под кляксой не светит, маяка нет", lamp.lit_color == 0 and Game.star_song.worked == (LAKE | HOUSE))
	lamp.set_splash_dirty(false)
	lamp.logic_step(2)
	ok("свет на такте добавляет маяк", lamp.lit_color == 1 and Game.star_song.worked == (LAKE | HOUSE | LIGHTHOUSE))
