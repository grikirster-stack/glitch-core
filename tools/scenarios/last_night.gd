extends ScenarioBase
## Последняя ночь у котолёта (Voyage.raid_waves): отряд Глюка приходит волнами — сразу, на 35 % и на 72 % бака.
## Живой прогон 23.12.2026: 4 ниндзя и 4 тени разом сбивали котика за полминуты, потом 80 секунд
## карточка звала защищать котолёт, а врагов не было.
##  * всего врагов — столько же, сколько в FORT_LEVELS; разом у «Палатки» — втрое меньше;
##  * рассвело — остальные волны не приходят, карточка больше не зовёт защищать.

## Котик прогоняет одного врага за столько секунд — для сравнения «до» и «после».
const PER_FOE: float = 5.0

var _core: Vector2i = Vector2i(-1, -1)


func run() -> void:
	var v: Voyage = Game.voyage
	var time0: float = Game.time_of_day
	player.invuln = 1.0e9
	_plan()
	await _night(v)
	_clear()
	var core: RainbowCore = World.machines.get(_core) as RainbowCore
	if core != null:
		core.dismantle()
	v.reset_world()
	Game.core_cell = Vector2i(-1, -1)
	Game.core_arcs = 0
	Game.time_of_day = time0
	player.invuln = 0.0
	finish()


func _plan() -> void:
	for i in Voyage.FORT_LEVELS.size():
		var lv: Array = Voyage.FORT_LEVELS[i]
		var waves: Array = Voyage.raid_waves(int(lv[2]), int(lv[3]), 0.0)
		var foes: Array = _foes(waves)
		ok("«%s»: врагов всего столько же, первая волна сразу" % lv[1],
				foes[0] == int(lv[2]) and foes[1] == int(lv[3]) and float(waves[0][0]) == 0.0, str(waves))
	var tent: Array = Voyage.raid_waves(4, 4, 0.0)
	var peak: int = 0
	for w in tent:
		peak = maxi(peak, int(w[1]) + int(w[2]))
	ok("«Палатка»: разом не больше трёх врагов (было 8)", tent.size() == 3 and peak <= 3, str(tent))
	ok("загрузка на 50 % и 90 %: прошедшие волны не повторяются, последняя из них — сразу",
			Voyage.raid_waves(4, 4, 0.5) == [[0.5, 1, 1], [0.72, 2, 1]] and Voyage.raid_waves(4, 4, 0.9) == [[0.9, 2, 1]]
			and Voyage.raid_waves(1, 0, 0.9) == [[0.9, 1, 0]], str(Voyage.raid_waves(4, 4, 0.5)))
	var before: float = _idle([[0.0, 4, 4]])
	var after: float = _idle(tent)
	ok("самая долгая пауза без врагов — короче вдвое", after <= before * 0.5, "%.0f с → %.0f с" % [before, after])


func _foes(waves: Array) -> Array:
	var sum: Array = [0, 0]
	for w in waves:
		sum[0] += int(w[1])
		sum[1] += int(w[2])
	return sum


## Самая долгая пауза без врагов за заправку, если каждый держится PER_FOE секунд.
func _idle(waves: Array) -> float:
	var free_at: float = 0.0
	var worst: float = 0.0
	for w in waves:
		var at: float = float(w[0]) * Voyage.FUEL_TIME
		worst = maxf(worst, at - free_at)
		free_at = maxf(free_at, at) + float(int(w[1]) + int(w[2])) * PER_FOE
	return maxf(worst, Voyage.FUEL_TIME - free_at)


func _raid() -> int:
	return get_tree().get_nodes_in_group("ninja").size() + get_tree().get_nodes_in_group("phantom").size()


func _clear() -> void:
	for g in ["ninja", "phantom", "cat_mob", "shuriken"]:
		for n in get_tree().get_nodes_in_group(g):
			n.free()


func _night(v: Voyage) -> void:
	_clear()
	Game.time_of_day = 0.3
	var at: Vector2i = v.find_pad(World.world_to_cell(player.global_position))
	v.target = Biomes.SNOW
	v.rocket_cell = at
	v.rocket_build = 1.0
	v.loaded_for = Biomes.SNOW
	v._sync_rocket_node()
	for dx in [-4, -5, -6, 4, 6, 7, 8]:
		var c: Vector2i = Vector2i(at.x + dx, World.surface[at.x + dx] - 1)
		if MachineBase.place_machine("RainbowCore", c):
			_core = c
			break
	var core: RainbowCore = World.machines.get(_core) as RainbowCore
	ok("ядро у котолёта", core != null, str(_core))
	if core == null:
		return
	await wait(0.35)
	for color in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		core.beam_receive(color)
	var went: bool = await wait_until(func() -> bool: return v.fueling, 3.0)
	ok("дуги горят — заправка пошла, стемнело", went and Game.is_night())
	var first: int = _raid()
	var lv: Array = Voyage.FORT_LEVELS[v.fort_level]
	var all: int = int(lv[2]) + int(lv[3])
	ok("первая волна — часть отряда", first > 0 and first < all, "%d из %d" % [first, all])
	ok("карточка — защищай котолёт", String(v.card().get("text", "")) == "Защищай котолёт!", str(v.card()))
	_clear()
	v.fuel = 0.349
	var second: bool = await wait_until(func() -> bool: return v.fuel >= 0.35 and _raid() > 0, 4.0)
	ok("35 % бака — новый отряд, об этом сказано", second and note_has("новый отряд"), str(_raid()))
	ok("последняя волна ещё впереди", v._raid_waves.size() == 1, str(v._raid_waves))
	_clear()
	Game.time_of_day = 0.3
	v.fuel = 0.8
	v.rocket_hp = Voyage.ROCKET_HP
	await wait(0.8)
	ok("рассвело — волн больше нет", v.fueling and _raid() == 0 and v._raid_waves.is_empty(), "%d %s" % [_raid(), v._raid_waves])
	var card: Dictionary = v.card()
	ok("карточка не зовёт защищать пустой двор, счёт бака на месте", String(card.get("text", "")) == "Котолёт заправляется"
			and int(card.get("have", 0)) >= 80, str(card))
	v.fuel = 0.998
	ok("бак полон", await wait_until(func() -> bool: return v.fuel >= 1.0 and not v.fueling, 3.0))
