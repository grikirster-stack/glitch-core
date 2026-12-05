extends ScenarioBase
## Ручной червь, этапы 2–4 (docs/worms.md): рост, глубина, пирог, украшения, мастерство.
## Шов ввода героя (E у червя и у норы); рейсы — настоящие, с подкрученным таймером.
##  * любимое лакомство червя края — сразу два сердечка; уголь — лакомство только
##    Огненному червю; кормушка берёт пирог, а уголь — нет;
##  * рост: с PET_LEVEL_TRIPS рейсов — второй и третий уровень, груз по уровням;
##  * каждый PET_SCALE_EVERY-й рейс — чешуйка в ящик; она открывает рецепты зуба и бура;
##  * образец из средних пещер без Каменного зуба — червь ждёт и говорит, чего не хватает;
##    зуб мал червю первого уровня; надетый — железная руда, рейс дольше; Кристальный
##    бур — третьему уровню, кристаллы; прежнее снаряжение возвращается;
##  * пирог из кормушки: PET_PIE_TRIPS рейсов груз × PET_PIE_K, червь сторожит ящик;
##  * чешуйка в лапе у своей норы — украшение (до PET_DECOR_MAX); снятая пустая нора
##    возвращает чешуйки;
##  * «Мастер червей»: без рейсов не выучить; с рейсами и рыбками — второй червь;
##    E по пустой норе, пока есть место для нового, переспрашивает;
##  * сохранение и запись сети помнят рейсы, снаряжение, украшения и пирог.

const PATH: String = "user://worm_grow_scenario.cfg"

var _room: Vector2i = Vector2i.ZERO
var _seed0: int = 0
## Обычное лакомство (не любимое для червя этого мира) и любимое.
var _treat: int = IDs.I.CHERRY
var _fav: int = IDs.I.APPLE
## Сколько длился последний рейс, с.
var _last_time: float = 0.0


func run() -> void:
	_seed0 = World.world_seed
	Game.fish_in_scenario = false
	_fav = WormPets.favorite(BiomeStyle.worm(World.biome))
	for id in WormPets.TREATS:
		if int(id) != _fav:
			_treat = int(id)
			break
	player.invuln = 1.0e9
	player.apply_skills({})
	await wait(0.3)
	_dig_room()
	await wait(0.3)
	_rules()
	await _favorite()
	await _grow()
	await _gear()
	await _pie()
	await _decor()
	await _master()
	await _save_and_net()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПРАВИЛА

func _rules() -> void:
	var here: Dictionary = BiomeStyle.worm(World.biome)
	ok("уголь — лакомство только Огненному червю", WormPets.is_bait(IDs.I.COAL, BiomeStyle.WORMS["hell"])
			and not WormPets.is_bait(IDs.I.COAL, here))
	var all_love: bool = true
	for key in BiomeStyle.WORMS:
		var st: Dictionary = BiomeStyle.WORMS[key]
		if WormPets.favorite(st) == IDs.I.NONE or not WormPets.is_bait(WormPets.favorite(st), st):
			all_love = false
	ok("у червя каждого края есть любимое лакомство", all_love)
	var f: WormFeeder = MachineBase.create("WormFeeder") as WormFeeder
	ok("кормушка берёт пирог, а уголь — нет", f.input_accepts(IDs.I.PIE) and not f.input_accepts(IDs.I.COAL))
	f.free()
	var t1: int = int(Balance.PET_LEVEL_TRIPS[0])
	var t2: int = int(Balance.PET_LEVEL_TRIPS[1])
	ok("уровень червя — по рейсам: %d и %d" % [t1, t2], WormPets.level_of(0) == 1 and WormPets.level_of(t1 - 1) == 1
			and WormPets.level_of(t1) == 2 and WormPets.level_of(t2) == 3 and WormPets.trips_to_grow(t1 - 3) == 3
			and WormPets.trips_to_grow(t2) == 0)
	var grows: bool = true
	for c in WormPets.CARGO:
		if int(c[2]) <= 0 or int(c[3]) < int(c[2]) or int(c[4]) <= int(c[2]):
			grows = false
	ok("каждый груз с уровнем растёт", grows)
	ok("глубже — дольше", WormPets.trip_time(0) < WormPets.trip_time(1) and WormPets.trip_time(1) < WormPets.trip_time(2))
	ok("железная руда — средние пещеры, кристалл — глубина", WormPets.layer_of(IDs.I.IRON_ORE) == 1
			and WormPets.layer_of(IDs.I.CRYSTAL) == 2 and WormPets.layer_of(IDs.I.COAL) == 0
			and WormPets.gear_item(1) == IDs.I.WORM_TOOTH and WormPets.gear_item(2) == IDs.I.WORM_DRILL)


# ------------------------------------------------------------------ ЛЮБИМОЕ ЛАКОМСТВО

func _favorite() -> void:
	_hand(_fav, 4)
	var w: GiantWorm = _wild(Vector2i(3, 0))
	await wait(1.0)
	aim(w.global_position)
	await wait(0.2)
	await _press_e()
	ok("любимое лакомство — сразу два сердечка", w.hearts == 2 and player.inv.count_of(_fav) == 3
			and note_has("два сердечка"), "сердечек %d, осталось %d" % [w.hearts, player.inv.count_of(_fav)])
	var home: WormBurrow = put_machine("WormBurrow", _room + Vector2i(-3, 0), 0) as WormBurrow
	home.stamp(player)
	await wait(Balance.PET_EAT_TIME + 0.3)
	aim(w.global_position)
	await wait(0.2)
	await _press_e()
	ok("вторым любимым — три сердечка, не больше", w.hearts == Balance.PET_HEARTS and player.inv.count_of(_fav) == 2,
			"сердечек %d" % w.hearts)
	var moved: bool = await wait_until(func() -> bool: return home.has_worm, Balance.PET_EAT_TIME + 2.0)
	ok("червь заселился: первый уровень, без снаряжения", moved and home.level() == 1 and home.gear == 0
			and home.decor == 0, "уровень %d" % home.level())
	await wait(1.4)   # дикий червь уполз


# ------------------------------------------------------------------ РОСТ

func _grow() -> void:
	var home: WormBurrow = WormPets.home_of(player)
	if home == null:
		ok("у героя есть ручной червь", false)
		return
	var feeder: WormFeeder = put_machine("WormFeeder", _room + Vector2i(-5, 0), 0) as WormFeeder
	var box: RequestBox = put_machine("RequestBox", _room + Vector2i(-1, 0), 0) as RequestBox
	feeder.receive_item(_treat, Balance.PET_FEEDER_CAP)
	var t1: int = int(Balance.PET_LEVEL_TRIPS[0])
	var t2: int = int(Balance.PET_LEVEL_TRIPS[1])
	var n1: int = WormPets.cargo_count(IDs.I.COAL, 1)
	var n2: int = WormPets.cargo_count(IDs.I.COAL, 2)
	var n3: int = WormPets.cargo_count(IDs.I.COAL, 3)
	home.trips = t1 - 1
	var went: bool = await _trip(home)
	ok("рейс первого уровня: уголь × %d, длится %d с" % [n1, int(Balance.PET_TRIPS[0])], went
			and chest_count(box, IDs.I.COAL) == n1 and is_equal_approx(_last_time, float(Balance.PET_TRIPS[0])),
			"угля %d, рейс %.0f с" % [chest_count(box, IDs.I.COAL), _last_time])
	ok("%d рейсов — червь подрос до второго уровня" % t1, home.level() == 2 and note_has("подрос"),
			"уровень %d, рейсов %d" % [home.level(), home.trips])
	await _trip(home)
	ok("второй уровень носит больше: уголь × %d" % n2, chest_count(box, IDs.I.COAL) == n1 + n2 and n2 > n1,
			"угля %d" % chest_count(box, IDs.I.COAL))
	ok("чешуек пока нет", chest_count(box, IDs.I.WORM_SCALE) == 0)
	ok("рецепты зуба и бура закрыты, пока не было чешуйки", not _recipe_open(IDs.I.WORM_TOOTH)
			and not _recipe_open(IDs.I.WORM_DRILL))
	# 60-й рейс: третий уровень — и чешуйка (каждый двенадцатый).
	home.trips = t2 - 1
	await _trip(home)
	ok("%d рейсов — третий уровень" % t2, home.level() == 3 and home.trips == t2, "уровень %d" % home.level())
	ok("каждый %d-й рейс — чешуйка в ящике" % Balance.PET_SCALE_EVERY, t2 % Balance.PET_SCALE_EVERY == 0
			and chest_count(box, IDs.I.WORM_SCALE) == 1 and note_has("чешуйку"),
			"чешуек %d" % chest_count(box, IDs.I.WORM_SCALE))
	await _trip(home)
	ok("третий уровень: уголь × %d" % n3, chest_count(box, IDs.I.COAL) == n1 + n2 * 2 + n3 and n3 > n2,
			"угля %d" % chest_count(box, IDs.I.COAL))
	player.inv.add(IDs.I.WORM_SCALE, 1)
	ok("чешуйка в рюкзаке открывает рецепты зуба и бура", _recipe_open(IDs.I.WORM_TOOTH)
			and _recipe_open(IDs.I.WORM_DRILL))
	player.inv.remove_id(IDs.I.WORM_SCALE, 1)


# ------------------------------------------------------------------ ГЛУБИНА

func _gear() -> void:
	var home: WormBurrow = WormPets.home_of(player)
	var box: RequestBox = home.linked_box()
	var t1: int = int(Balance.PET_LEVEL_TRIPS[0])
	var t2: int = int(Balance.PET_LEVEL_TRIPS[1])
	# Образец из средних пещер, зуба нет.
	home.trips = 0
	_sample(box, IDs.I.IRON_ORE)
	home._timer = 0.05
	var waits: bool = await wait_until(func() -> bool:
		return home.state == WormBurrow.St.WAIT and home.why == WormBurrow.Why.NO_GEAR, 3.0)
	ok("образец из средних пещер без зуба: червь ждёт и говорит, чего не хватает", waits
			and home.logic_hint().contains("каменный зуб") and box.chest_hint().contains("каменный зуб"),
			home.logic_hint())
	# Зуб мал червю первого уровня.
	_hand(IDs.I.WORM_TOOTH, 1)
	await _stand_by(home)
	await _press_e()
	ok("Каменный зуб мал червю первого уровня — не тратится", home.gear == 0
			and player.inv.count_of(IDs.I.WORM_TOOTH) == 1 and note_has("ещё мал"))
	home.trips = t1
	await wait(0.2)
	ok("подсказка HUD — надеть", String(UI.hud.hint_text).contains("надеть на червя"), "«%s»" % UI.hud.hint_text)
	await _press_e()
	ok("второму уровню зуб впору: надет и потрачен", home.gear == 1 and player.inv.count_of(IDs.I.WORM_TOOTH) == 0
			and note_has("надел"), "снаряжение %d" % home.gear)
	var went: bool = await _trip(home)
	var iron: int = WormPets.cargo_count(IDs.I.IRON_ORE, 2)
	ok("рейс в средние пещеры: железная руда × %d, длится %d с" % [iron, int(Balance.PET_TRIPS[1])], went
			and chest_count(box, IDs.I.IRON_ORE) == iron and is_equal_approx(_last_time, float(Balance.PET_TRIPS[1])),
			"руды %d, рейс %.0f с" % [chest_count(box, IDs.I.IRON_ORE), _last_time])
	# Кристальный бур — третьему уровню.
	_sample(box, IDs.I.CRYSTAL)
	_hand(IDs.I.WORM_DRILL, 1)
	await _stand_by(home)
	await _press_e()
	ok("Кристальный бур мал червю второго уровня", home.gear == 1 and player.inv.count_of(IDs.I.WORM_DRILL) == 1)
	home.trips = t2
	await _press_e()
	ok("третьему уровню бур впору; Каменный зуб вернулся в рюкзак", home.gear == 2
			and player.inv.count_of(IDs.I.WORM_DRILL) == 0 and player.inv.count_of(IDs.I.WORM_TOOTH) == 1,
			"снаряжение %d, зубов %d" % [home.gear, player.inv.count_of(IDs.I.WORM_TOOTH)])
	went = await _trip(home)
	var gems: int = WormPets.cargo_count(IDs.I.CRYSTAL, 3)
	ok("рейс в глубину: кристалл × %d, длится %d с" % [gems, int(Balance.PET_TRIPS[2])], went
			and chest_count(box, IDs.I.CRYSTAL) == gems and is_equal_approx(_last_time, float(Balance.PET_TRIPS[2])),
			"кристаллов %d, рейс %.0f с" % [chest_count(box, IDs.I.CRYSTAL), _last_time])
	# Зуб червю с буром уже не нужен.
	player.inv.selected = slot_of(IDs.I.WORM_TOOTH)
	await _stand_by(home)
	await _press_e()
	ok("с буром зуб не надеть: он остаётся в лапе", home.gear == 2 and player.inv.count_of(IDs.I.WORM_TOOTH) == 1
			and note_has("уже есть"))
	player.inv.remove_id(IDs.I.WORM_TOOTH, 1)


# ------------------------------------------------------------------ ПИРОГ

func _pie() -> void:
	var home: WormBurrow = WormPets.home_of(player)
	var box: RequestBox = home.linked_box()
	var feeder: WormFeeder = home.linked_feeder()
	_sample(box, IDs.I.COAL)
	feeder.stock.clear()
	feeder.receive_item(IDs.I.PIE, 1)
	feeder.receive_item(_treat, Balance.PET_FEEDER_CAP - 1)
	var plain: int = WormPets.cargo_count(IDs.I.COAL, home.level())
	var rich: int = home.load_of(IDs.I.COAL, true)
	var coal0: int = chest_count(box, IDs.I.COAL)
	await _trip(home)
	ok("пирог: груз × %.1f — уголь × %d вместо %d" % [Balance.PET_PIE_K, rich, plain],
			chest_count(box, IDs.I.COAL) - coal0 == rich and rich > plain and note_has("съел пирог"),
			"принёс %d" % (chest_count(box, IDs.I.COAL) - coal0))
	ok("сытый пирогом червь сторожит ящик", home.boost == Balance.PET_PIE_TRIPS - 1
			and WormPets.box_guard(box) == "guard", "осталось рейсов %d, защита «%s»" % [home.boost, WormPets.box_guard(box)])
	for k in Balance.PET_PIE_TRIPS - 1:
		await _trip(home)
	coal0 = chest_count(box, IDs.I.COAL)
	await _trip(home)
	ok("через %d рейса — снова обычный груз, ящик без сторожа" % Balance.PET_PIE_TRIPS,
			chest_count(box, IDs.I.COAL) - coal0 == plain and home.boost == 0 and WormPets.box_guard(box) != "guard",
			"принёс %d" % (chest_count(box, IDs.I.COAL) - coal0))


# ------------------------------------------------------------------ УКРАШЕНИЯ

func _decor() -> void:
	var home: WormBurrow = WormPets.home_of(player)
	var top: int = Balance.PET_DECOR_MAX
	_hand(IDs.I.WORM_SCALE, top + 1)
	await _stand_by(home)
	ok("подсказка HUD — украсить нору", String(UI.hud.hint_text).contains("украсить нору"), "«%s»" % UI.hud.hint_text)
	for k in top:
		await _press_e()
	ok("чешуйки украшают нору: %d из %d" % [top, top], home.decor == top
			and player.inv.count_of(IDs.I.WORM_SCALE) == 1 and note_has("Нора украшена"), "украшений %d" % home.decor)
	await _press_e()
	ok("лишняя чешуйка не тратится", home.decor == top and player.inv.count_of(IDs.I.WORM_SCALE) == 1
			and note_has("украшена целиком"))
	player.inv.remove_id(IDs.I.WORM_SCALE, 1)
	# Пустая нора с украшениями: сняли — чешуйки вернулись.
	var spare: WormBurrow = put_machine("WormBurrow", _room + Vector2i(5, 0), 0) as WormBurrow
	spare.stamp(player)
	spare.decor = 2
	var at: Vector2 = spare.global_position
	var item: int = spare.dismantle()
	await wait(0.3)
	ok("снятая пустая нора возвращает чешуйки украшений", item == IDs.I.WORM_BURROW and _on_ground(IDs.I.WORM_SCALE, at) == 2,
			"на земле %d" % _on_ground(IDs.I.WORM_SCALE, at))
	_sweep(IDs.I.WORM_SCALE)


# ------------------------------------------------------------------ МАСТЕРСТВО

func _master() -> void:
	var home: WormBurrow = WormPets.home_of(player)
	Skills.profile_path = PATH
	Profile.write_shop(1000, PackedStringArray(), PATH)
	Profile.write_skills(0, PATH)
	var need: int = int(Balance.PET_MASTER_TRIPS[0])
	var price: int = Skills.next_price({}, Skills.WORMS)
	ok("без навыка — один червь", WormPets.limit(player) == 1 and WormPets.owned(player) == 1)
	home.trips = need - 1
	ok("«Мастер червей» без %d рейсов не выучить — рыбки целы" % need,
			Skills.buy(Skills.WORMS, WormPets.trips_of(player)).contains("рейсов") and Profile.read_fish(PATH) == 1000)
	ok("подсказка «хватает на навык» такой навык не считает", Skills.cheapest_next(
			{"dig": 3, "run": 3, "hp": 3, "vigor": 3, "luck": 3, "pulse": 3, "bag": 3}, need - 1) == 0)
	home.trips = need
	var why: String = Skills.buy(Skills.WORMS, WormPets.trips_of(player))
	player.apply_skills(Skills.load_profile())
	ok("с рейсами и рыбками — выучен: −%d рыбок, предел — %d червя" % [price, int(Balance.PET_LIMITS[1])], why == ""
			and Profile.read_fish(PATH) == 1000 - price and WormPets.limit(player) == int(Balance.PET_LIMITS[1]),
			"«%s», предел %d" % [why, WormPets.limit(player)])
	var learnt: Dictionary = player.skills.duplicate()
	player.apply_skills({Skills.WORMS: 2})
	var three: bool = WormPets.limit(player) == int(Balance.PET_LIMITS[2])
	player.apply_skills({Skills.WORMS: 3})
	ok("второй уровень — три червя, полный навык — пять", three and WormPets.limit(player) == int(Balance.PET_LIMITS[3])
			and int(Balance.PET_LIMITS[3]) == 5, "предел %d" % WormPets.limit(player))
	player.apply_skills(learnt)
	# E по своей пустой норе, пока есть место для нового червя, — переспрашивает.
	var b2: WormBurrow = put_machine("WormBurrow", _room + Vector2i(3, 0), 0) as WormBurrow
	b2.stamp(player)
	select_empty_slot()
	await _stand_by(b2, -1)
	await _press_e()
	ok("E по пустой норе, пока есть место для нового червя, — переспрашивает", not b2.has_worm and home.has_worm
			and note_has("нажми E ещё раз"))
	# Второй червь — в свободную нору.
	_hand(_fav, 2)
	var w: GiantWorm = _wild(Vector2i(6, 0))
	await wait(1.2)
	aim(w.global_position)
	await wait(0.2)
	await _press_e()
	await wait(Balance.PET_EAT_TIME + 0.3)
	aim(w.global_position)
	await wait(0.2)
	await _press_e()
	var moved: bool = await wait_until(func() -> bool: return b2.has_worm, Balance.PET_EAT_TIME + 2.0)
	ok("второй червь заселился в свободную нору: у героя два", moved and WormPets.owned(player) == 2
			and home.has_worm and WormPets.trips_of(player) == home.trips + b2.trips, "червей %d" % WormPets.owned(player))
	await wait(1.4)
	# Третьего — только со следующим уровнем навыка.
	_hand(_fav, 1)
	var w3: GiantWorm = _wild(Vector2i(6, 0))
	await wait(1.2)
	aim(w3.global_position)
	await wait(0.2)
	await _press_e()
	ok("третьего — только со следующим уровнем «Мастера червей»", w3.hearts == 0 and player.inv.count_of(_fav) == 1
			and note_has("следующий уровень"), "сердечек %d" % w3.hearts)
	w3.queue_free()
	player.inv.remove_id(_fav, 1)
	Skills.profile_path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	await wait(0.1)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func _save_and_net() -> void:
	var home: WormBurrow = World.machines.get(_room + Vector2i(-3, 0)) as WormBurrow
	if home.state == WormBurrow.St.AWAY:
		home._timer = 0.05
	await wait_until(func() -> bool: return home.state != WormBurrow.St.AWAY, 3.0)
	home.boost = 2
	var twin: WormBurrow = MachineBase.create("WormBurrow") as WormBurrow
	var used: int = twin.apply_net_state(home.net_state())
	ok("запись сети норы: рейсы, снаряжение, украшения, пирог", used == home.net_state().size()
			and twin.trips == home.trips and twin.level() == home.level() and twin.gear == home.gear
			and twin.decor == home.decor and twin.boost > 0, "рейсов %d, снаряжение %d, украшений %d" % [
			twin.trips, twin.gear, twin.decor])
	twin.free()
	var cell: Vector2i = home.cell
	var trips0: int = home.trips
	var gear0: int = home.gear
	var decor0: int = home.decor
	ok("сохранение записано", Save.save_game("worm_grow_test"))
	regen_world(_seed0)
	Game.reset_run()
	var loaded: bool = Save.load_game("worm_grow_test")
	var h2: WormBurrow = World.machines.get(cell) as WormBurrow
	ok("загрузка вернула рейсы, снаряжение, украшения и пирог", loaded and h2 != null and h2.has_worm
			and h2.trips == trips0 and h2.gear == gear0 and h2.decor == decor0 and h2.boost == 2
			and gear0 == 2 and decor0 == Balance.PET_DECOR_MAX,
			"рейсов %d, снаряжение %d, украшений %d" % [h2.trips, h2.gear, h2.decor] if h2 != null else "нет норы")
	ok("и второго червя", WormPets.owned(player) == 2, "червей %d" % WormPets.owned(player))
	Save.remove("worm_grow_test")


# ------------------------------------------------------------------ ПОДСОБНОЕ

## Глиняный пласт глубоко под землёй и в нём тёмная комната 15×3 с каменным полом.
func _dig_room() -> void:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 40, World.W - 40)
	var y0: int = World.surface[x0] + Balance.WORM_DEPTH + 10
	for x in range(x0 - 14, x0 + 15):
		for y in range(y0 - 7, y0 + 4):
			World.set_tile(x, y, IDs.T.DIRT)
	for x in range(x0 - 7, x0 + 8):
		for y in range(y0 - 3, y0):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, y0, IDs.T.STONE)
	_room = Vector2i(x0, y0 - 1)
	player.global_position = World.cell_to_world(_room)
	player.vel = Vector2.ZERO


## Дикий червь в комнате, на off клеток от её середины; герой — в середине.
func _wild(off: Vector2i) -> GiantWorm:
	player.global_position = World.cell_to_world(_room)
	player.vel = Vector2.ZERO
	var w: GiantWorm = GiantWorm.create(World.cell_to_world(_room + off), 11)
	World.add_world_node(w)
	Game._worm = w
	return w


## Один рейс червя: уходит, возвращается (таймеры подкручены). Длительность рейса, как
## её назначила нора, — в _last_time.
func _trip(home: WormBurrow) -> bool:
	var feeder: WormFeeder = home.linked_feeder()
	if feeder != null and feeder.food() == 0:
		feeder.receive_item(_treat, 4)
	if home.state != WormBurrow.St.AWAY:
		home._timer = 0.05
	var left: bool = await wait_until(func() -> bool: return home.state == WormBurrow.St.AWAY, 3.0)
	_last_time = home._trip
	home._timer = 0.05
	var back: bool = await wait_until(func() -> bool: return home.state != WormBurrow.St.AWAY, 2.0)
	return left and back


## Образец ящика запроса — предмет id.
func _sample(box: RequestBox, id: int) -> void:
	for k in WormPets.CARGO.size():
		if int(WormPets.CARGO[k][0]) == id:
			box.dir = k
			box._on_turned()
			return


## Герой — рядом с постройкой (side клеток вбок), прицел — на неё.
func _stand_by(m: MachineBase, side: int = 1) -> void:
	player.global_position = World.cell_to_world(m.cell + Vector2i(side, 0))
	player.vel = Vector2.ZERO
	aim(World.cell_to_world(m.cell))
	await wait(0.25)


## Предмет в ячейку хотбара и в лапу.
func _hand(id: int, n: int, slot: int = 0) -> void:
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot
	player.inv.changed.emit()


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)


func _recipe_open(id: int) -> bool:
	return DB.recipe_unlocked(DB.find_recipe_for(id), player)


## Сколько предмета id лежит на земле не дальше трёх клеток от at.
func _on_ground(id: int, at: Vector2) -> int:
	var n: int = 0
	for e in scene.get_children():
		if e is ItemEntity and not e.is_queued_for_deletion() and int(e.item_id) == id \
				and (e as Node2D).global_position.distance_to(at) < 48.0:
			n += int(e.count)
	return n


func _sweep(id: int) -> void:
	for e in scene.get_children():
		if e is ItemEntity and int(e.item_id) == id:
			e.queue_free()


func _cleanup() -> void:
	for n in get_tree().get_nodes_in_group("cat_mob"):
		n.queue_free()
	Game._worm = null
	Game._worm_rest_day = -1
	Skills.profile_path = ""
	player.apply_skills({})
	player.invuln = 0.0
	clear_input()
