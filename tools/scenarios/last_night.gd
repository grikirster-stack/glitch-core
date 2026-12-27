extends ScenarioBase
## Последняя ночь у котолёта (Voyage.raid_waves): тени и ниндзя приходят волнами — сразу, на 35 % и на 72 % бака.
## Живой прогон 23.12.2026: 4 ниндзя и 4 тени разом сбивали котика за полминуты, потом 80 секунд
## карточка звала защищать котолёт, а врагов не было.
##  * дуги горят, а груза в трюме нет — никто не улетает: ночь не наступает, тени не бегут. Раньше котолёт с
##    прошлого рейса заправлялся и без груза, и сигнал из дома оборачивался атакой посреди дня;
##  * всего врагов — столько же, сколько в FORT_LEVELS; разом у «Палатки» — втрое меньше;
##  * рассвело — остальные волны не приходят, карточка больше не зовёт защищать;
##  * бак на паузе — карточка говорит, почему: ведёт к врагу у котолёта, ждёт щит или зовёт к дуге
##    (раньше — «пауза!» и стрелка к дверце; живой прогон простоял так 65 и 125 с).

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
	await wait(0.5)
	ok("дуги горят, а груза в трюме нет — день остаётся днём, и к котолёту никто не бежит", v.core_near
			and v.arcs_have >= v.arcs_need and not v.fueling and not Game.is_night() and _raid() == 0,
			"дуг %d из %d, бак %.2f, врагов %d" % [v.arcs_have, v.arcs_need, v.fuel, _raid()])
	v.loaded_for = Biomes.SNOW
	var went: bool = await wait_until(func() -> bool: return v.fueling, 3.0)
	ok("погрузили — заправка пошла, стемнело", went and Game.is_night())
	var first: int = _raid()
	var lv: Array = Voyage.FORT_LEVELS[v.fort_level]
	var all: int = int(lv[2]) + int(lv[3])
	ok("первая волна — часть отряда", first > 0 and first < all, "%d из %d" % [first, all])
	ok("карточка — защищай котолёт", String(v.card().get("text", "")) == "Защищай котолёт!", str(v.card()))
	_clear()
	v.fuel = 0.349
	var second: bool = await wait_until(func() -> bool: return v.fuel >= 0.35 and _raid() > 0, 4.0)
	ok("35 % бака — новый отряд, об этом сказано", second and note_has("снова бегут к котолёту"), str(_raid()))
	ok("последняя волна ещё впереди", v._raid_waves.size() == 1, str(v._raid_waves))
	_clear()
	await _pause(v, core)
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


## Враг встал у котолёта: щит на нуле, бак ждёт. Карточка ведёт к нему, потом говорит про щит, потом про дугу.
func _pause(v: Voyage, core: RainbowCore) -> void:
	var base: Vector2 = World.cell_to_world(v.rocket_cell)
	var foes: Array = []
	for dx in [-5, 3]:
		var foe: NinjaCat = NinjaCat.create(base + Vector2(dx * World.TILE, 0.0), 7)
		World.add_world_node(foe)
		foe.set_physics_process(false)
		foes.append(foe)
	player.global_position = base + Vector2(-7.0 * World.TILE, 0.0)
	v.fuel = 0.5
	v.rocket_hp = 0.5
	var paused: bool = await wait_until(func() -> bool: return v.fuel_paused, 3.0)
	var card: Dictionary = v.card()
	ok("щит на нуле — бак ждёт, карточка зовёт всех прогнать", paused
			and String(card.get("text", "")) == "Прогони всех от котолёта!" and String(card.get("detail", "")).contains("пауза"), str(card))
	ok("стрелка — к врагу, ближайшему к котику, а не к дверце", (card.get("at", Vector2.INF) as Vector2) == foes[0].global_position, str(card))
	foes[0].position.x += 1.0 * World.TILE
	ok("враг сдвинулся — стрелка за ним", (v.card().get("at", Vector2.INF) as Vector2) == foes[0].global_position)
	foes[0].free()
	ok("одного прогнали — стрелка ко второму", (v.card().get("at", Vector2.INF) as Vector2) == foes[1].global_position)
	foes[1].position.x = base.x + 9.0 * World.TILE
	ok("враг отошёл на 9 клеток — карточка не мигает, ведёт к нему же", v._raiders_near() == 0
			and (v.card().get("at", Vector2.INF) as Vector2) == foes[1].global_position, str(v.card()))
	foes[1].position.x = base.x + 14.0 * World.TILE
	ok("враг ушёл совсем — карточка его отпустила", String(v.card().get("text", "")) != "Прогони всех от котолёта!", str(v.card()))
	foes[1].free()
	await wait(0.3)
	card = v.card()
	ok("врагов нет — карточка ждёт щит: счёт до %d" % int(Voyage.HP_RESUME), v.fuel_paused
			and String(card.get("text", "")) == "Щит котолёта растёт" and int(card.get("need", 0)) == int(Voyage.HP_RESUME), str(card))
	v.rocket_hp = Voyage.HP_RESUME
	ok("щит отрос — заправка идёт", await wait_until(func() -> bool: return not v.fuel_paused, 2.0)
			and String(v.card().get("text", "")) == "Защищай котолёт!", str(v.card()))
	var arcs: int = Game.core_arcs
	Game.core_arcs = 0
	await wait(0.2)
	card = v.card()
	ok("дуги погасли — карточка зовёт к дуге, а не защищать", v.fuel_paused and v.arcs_have == 0
			and not String(card.get("text", "")) in ["Защищай котолёт!", "Щит котолёта растёт"]
			and String(card.get("detail", "")).contains("дуг"), str(card))
	Game.core_arcs = arcs
	ok("дуги снова горят — заправка идёт", await wait_until(func() -> bool: return not v.fuel_paused, 2.0)
			and core != null, str(v.arcs_have))
	_clear()
