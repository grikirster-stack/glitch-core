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
## Дальше этого от середины базы рою на выдохе делать нечего, px (40 клеток).
const SWARM_FAR_MAX: float = 640.0


func run() -> void:
	Game.time_of_day = 0.30
	await wait_game(0.3)
	_open_siege_approach()
	var base: Dictionary = build_base(false)
	ok("база поставлена: %d машин" % base["machines"].size(), bool(base["ok"]))
	var lit: int = _light_siege_burners(base["machines"])
	ok("три горелки горят (рой открыт)", lit == Balance.SWARM_BURNERS, "%d" % lit)
	var res: Dictionary = await siege_night(3, SPEED)
	metric("night3_lost", float(res["lost"]), "машин потеряно за ночь 3 без обороны")
	ok("ночь 3 без обороны: потеряно ≥ %d машины" % TARGET_LOST, int(res["lost"]) >= TARGET_LOST,
			"%d" % int(res["lost"]))
	# Вентиль здесь один и у самой базы — дальнего для отхода нет. Рой висит за
	# краем базы (216 px за крайней горелкой, ~330 px от середины) и возвращается,
	# а не улетает на край мира (#1610, сид 6006: 300 клеток и ни одной потери).
	ok("рой на выдохе держится у базы, а не улетает на край мира", float(res["swarm_far"]) < SWARM_FAR_MAX,
			"%.0f px от середины базы" % float(res["swarm_far"]))
	finish()


## Один открытый выход к базе. Подземные вентиляции могут вывести рой в
## изолированную пещеру, в которой он не доберётся до горелок за всю ночь.
func _open_siege_approach() -> void:
	var bx: int = World.beacon_cell.x
	var row: int = World.beacon_cell.y
	for x in range(bx + 2, bx + 21):
		for y in range(row - 3, row + 1):
			World.set_tile(x, y, IDs.T.AIR)
	World.vents.assign([Vector2i(bx + 19, row - 2)])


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
