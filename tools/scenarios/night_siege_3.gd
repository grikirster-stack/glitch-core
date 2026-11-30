extends "res://tools/scenarios/balance_common.gd"
## Бот баланса «ночь 3 без обороны» (#33, ADR-001 § 2: база теряет ≥ 1 машину).
##
## У релея — база без фабрики (#170): горелки и сундуки, обороны нет.
## С #173 угроза считается от горелок и маяков, не от генераторов. Рой открыт
## от Balance.SWARM_BURNERS горящих горелок (было 2; по рекомендации question
## развилки 4, #239 D1): иначе пустая смена 3 — только эхо, и база не теряет
## машин. Смена 3, ночь ведёт штатный директор. Герой стоит у релея и базу не
## защищает (бессмертен, чтобы смерть не перемотала ночь к рассвету).

const SPEED: float = 2.0
const TARGET_LOST: int = 1


func run() -> void:
	Game.time_of_day = 0.30
	await wait_game(0.3)
	var base: Dictionary = build_base(false)
	ok("база поставлена: %d машин" % base["machines"].size(), bool(base["ok"]))
	var lit: int = _light_siege_burners(base["machines"])
	ok("три горелки горят (рой открыт)", lit == Balance.SWARM_BURNERS, "%d" % lit)
	# Директор сам выпускает рой из открытого устья рядом с базой.
	# На 4242 случайная вентиляция вела в изолированную пещеру под базой.
	var old_vents: Array[Vector2i] = World.vents
	var mouth: Vector2i = World.beacon_cell + Vector2i(20, -2)
	for y in range(mouth.y - 1, mouth.y + 2):
		for x in range(mouth.x - 1, mouth.x + 2):
			World.set_tile(x, y, IDs.T.AIR)
	World.vents = [mouth]
	var res: Dictionary = await siege_night(3, SPEED)
	World.vents = old_vents
	metric("night3_lost", float(res["lost"]), "машин потеряно за ночь 3 без обороны")
	ok("ночь 3 без обороны: потеряно ≥ %d машины" % TARGET_LOST, int(res["lost"]) >= TARGET_LOST,
			"%d" % int(res["lost"]))
	finish()


## Горелки рядом с базой, с углём: рою есть куда лететь, ночи есть бюджет.
## Столько, сколько просит Balance.SWARM_BURNERS (по рекомендации question).
func _light_siege_burners(machines: Array) -> int:
	var row: int = World.beacon_cell.y
	var bx: int = World.beacon_cell.x
	var lit: int = 0
	var spots: Array = [4, 15, 17]
	for i in Balance.SWARM_BURNERS:
		var dx: int = int(spots[i]) if i < spots.size() else 19 + i
		var c: Vector2i = Vector2i(bx + dx, row - 1)
		if World.get_tile_v(c) != IDs.T.AIR or World.machines.has(c):
			continue
		if not MachineBase.place_machine("Burner", c):
			continue
		var b: Burner = World.machines[c]
		b.add_fuel(IDs.I.COAL, 8)
		machines.append(b)
		b.destroyed.connect(func(mb: MachineBase) -> void: _lost.append(mb.kind))
		lit += 1
	return lit
