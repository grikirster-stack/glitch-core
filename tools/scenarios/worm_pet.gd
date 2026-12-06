extends ScenarioBase
## Ручной червь, этап 1 (docs/worms.md). Шов ввода героя.
##  * с лакомством в лапе червь подползает и не кусает; E — угостить: сердечко;
##    пока жуёт, второе угощение не берёт; первое угощение открывает рецепты построек;
##  * третье угощение без своей норы не тратится («негде жить»);
##  * нору ставит ПКМ, она помнит хозяина; третье сердечко — червь заселяется, у него имя;
##  * предел — один червь: второго не приручить; удар отнимает сердечко;
##  * рейс: лакомство из кормушки, груз по образцу — в ящик запроса; ПКМ меняет образец;
##    нет еды — спит и зовёт хозяина; ящик полон — ждёт;
##  * кормушка подбирает лакомства, что лежат рядом (их бросает раздатчик);
##  * нору с червём не забрать и не сломать; E по своей пустой норе — переезд;
##    нора из одиночной игры остаётся своей, когда у героя появляется сетевой uid;
##  * сохранение помнит червя, кормушку и образец; записи сети читаются обратно.
## Угощают здесь обычным лакомством (не любимым для червя этого края — то даёт два
## сердечка сразу): рост, снаряжение и любимое — в «worm_grow», набеги — в «worm_raid».

var _room: Vector2i = Vector2i.ZERO
var _seed0: int = 0
## Обычное лакомство: не любимое для червя этого мира.
var _treat: int = IDs.I.CHERRY


func run() -> void:
	_seed0 = World.world_seed
	for id in WormPets.TREATS:
		if int(id) != WormPets.favorite(BiomeStyle.worm(World.biome)):
			_treat = int(id)
			break
	Game.fish_in_scenario = false
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	await wait(0.3)
	_dig_room()
	await wait(0.3)
	await _tame()
	await _limit_and_hit()
	await _work()
	await _home_rules()
	await _save_and_net()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПРИРУЧЕНИЕ

func _tame() -> void:
	_hand(_treat, 6)
	var w: GiantWorm = _wild(Vector2i(6, 0))
	var hp0: float = player.hp
	var came: bool = await wait_until(func() -> bool:
		player.noise = 46.0
		return w.global_position.distance_to(player.global_position) < 40.0, 14.0)
	ok("с лакомством в лапе червь подползает", came, "%.0f px" % w.global_position.distance_to(player.global_position))
	await wait(2.5)
	ok("и не кусает", is_equal_approx(player.hp, hp0) and w.state != GiantWorm.St.BITE, "%.0f → %.0f" % [hp0, player.hp])
	ok("говорит, что принюхивается", note_has("принюхивается"))
	player.invuln = 1.0e9
	var tg: Dictionary = player.interact_target()
	ok("цель E — червь", String(tg.get("kind", "")) == Player.ET_WORM, str(tg.get("kind", "")))
	await wait(0.2)
	ok("подсказка HUD — угостить", String(UI.hud.hint_text).contains("угостить червя"), "«%s»" % UI.hud.hint_text)
	# Первое угощение.
	await _press_e()
	ok("E: сердечко 1 из %d, лакомство съедено" % Balance.PET_HEARTS, w.hearts == 1 and _treats() == 5
			and w.state == GiantWorm.St.EAT and note_has("Сердечко 1"), "сердечек %d, лакомств %d" % [w.hearts, _treats()])
	ok("первое угощение открыло рецепты норы, кормушки и ящика", _recipes_open() and note_has("Новые рецепты"))
	await _press_e()
	ok("пока жуёт, второе не берёт", w.hearts == 1 and _treats() == 5 and note_has("ещё жуёт"))
	await wait(Balance.PET_EAT_TIME + 0.3)
	await _press_e()
	ok("второе сердечко", w.hearts == 2 and _treats() == 4, "сердечек %d, лакомств %d" % [w.hearts, _treats()])
	await wait(Balance.PET_EAT_TIME + 0.3)
	# Третье — без норы не тратится.
	await _press_e()
	ok("без своей норы третье угощение не тратится", w.hearts == 2 and _treats() == 4 and note_has("негде жить"),
			"сердечек %d, лакомств %d" % [w.hearts, _treats()])
	# Нора: ПКМ, как любая постройка.
	var bc: Vector2i = _room + Vector2i(-3, 0)
	_hand(IDs.I.WORM_BURROW, 1, 1)
	aim(World.cell_to_world(bc))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	var home: WormBurrow = World.machines.get(bc) as WormBurrow
	ok("ПКМ: нора стоит и помнит хозяина", home != null and home.owner_uid == WormPets.uid_of(player)
			and not home.has_worm, str(home))
	if home == null:
		return
	# Третье угощение: заселяется.
	player.inv.selected = 0
	aim(w.global_position)
	await wait(0.2)
	await _press_e()
	ok("третье сердечко", w.hearts == Balance.PET_HEARTS and _treats() == 3, "сердечек %d, лакомств %d" % [w.hearts, _treats()])
	var moved: bool = await wait_until(func() -> bool: return home.has_worm, Balance.PET_EAT_TIME + 2.0)
	ok("червь заселился в нору, у него имя", moved and home.worm_name() != "" and home.state == WormBurrow.St.HOME
			and note_has(home.worm_name()), home.worm_name())
	var wild_id: int = w.get_instance_id()
	ok("дикого червя больше нет", await wait_until(func() -> bool: return not is_instance_id_valid(wild_id), 3.0))


## Предел — один червь; удар отнимает сердечко.
func _limit_and_hit() -> void:
	var w2: GiantWorm = _wild(Vector2i(4, 0))
	player.inv.selected = 0
	await wait(0.3)
	await _press_e()
	ok("второго червя не приручить: один уже есть", w2.hearts == 0 and _treats() == 3 and note_has("уже есть ручной червь"),
			"сердечек %d, лакомств %d" % [w2.hearts, _treats()])
	w2.hearts = 2
	w2.take_damage(10.0, player.global_position, player)
	ok("удар отнимает сердечко", w2.hearts == 1, str(w2.hearts))
	w2._update_flags()
	ok("сердечки идут клиенту двумя флагами", (w2.flags & CatMob.F_HEARTS) != 0 and (w2.flags & CatMob.F_SLEEP) == 0)
	w2.queue_free()
	await wait(0.1)


# ------------------------------------------------------------------ РАБОТА

func _work() -> void:
	var home: WormBurrow = WormPets.home_of(player)
	if home == null:
		ok("у героя есть ручной червь", false)
		return
	var feeder: WormFeeder = put_machine("WormFeeder", _room + Vector2i(-5, 0), 0) as WormFeeder
	var box: RequestBox = put_machine("RequestBox", _room + Vector2i(-1, 0), 0) as RequestBox
	ok("нора видит кормушку и ящик рядом", home.linked_feeder() == feeder and home.linked_box() == box)
	ok("образец по умолчанию — уголь", box.wanted() == IDs.I.COAL)
	# Кормушка пуста: спит и зовёт хозяина.
	var slept: bool = await wait_until(func() -> bool: return home.state == WormBurrow.St.SLEEP, Balance.PET_REST + 3.0)
	ok("нет еды — червь спит и зовёт хозяина", slept and note_has("проголодался"), "состояние %d" % home.state)
	# E у кормушки с лакомствами в лапе.
	player.global_position = World.cell_to_world(feeder.cell + Vector2i(1, 0))
	player.vel = Vector2.ZERO
	player.inv.selected = 0
	aim(World.cell_to_world(feeder.cell))
	await wait(0.2)
	await _press_e()
	ok("E у кормушки: лакомства из лапы — в кормушку", feeder.food() == 3 and _treats() == 0,
			"в кормушке %d, лакомств %d" % [feeder.food(), _treats()])
	# Рейс.
	var left: bool = await wait_until(func() -> bool: return home.state == WormBurrow.St.AWAY, 3.0)
	ok("червь съел лакомство и ушёл в рейс", left and feeder.food() == 2 and home.cargo_id == IDs.I.COAL,
			"состояние %d, в кормушке %d" % [home.state, feeder.food()])
	ok("подсказка норы — в рейсе", home.logic_hint().contains("в рейсе"), home.logic_hint())
	home._timer = 0.2
	var back: bool = await wait_until(func() -> bool: return home.state == WormBurrow.St.HOME, 2.0)
	ok("вернулся: уголь × %d в ящике запроса" % WormPets.cargo_count(IDs.I.COAL), back
			and chest_count(box, IDs.I.COAL) == WormPets.cargo_count(IDs.I.COAL) and home.trips == 1,
			"угля %d, рейсов %d" % [chest_count(box, IDs.I.COAL), home.trips])
	ok("о первом рейсе хозяину сказано", note_has("первого рейса"))
	# ПКМ по ящику — другой образец.
	player.global_position = World.cell_to_world(box.cell + Vector2i(-1, 0))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(World.cell_to_world(box.cell))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.12)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	ok("ПКМ по ящику: образец — медная руда", box.wanted() == IDs.I.COPPER_ORE, DB.item_name(box.wanted()))
	ok("подсказка ящика говорит, что носить", String(UI.hud.hint_text).contains("медная руда"), "«%s»" % UI.hud.hint_text)
	# Телефон режет подсказку по « · » и прячет «ПКМ»: у ящика для него своя фраза.
	var phone: String = String(UI.hud._touch_hint(box.touch_hint()))
	ok("телефону ящик называет груз и где его выбрать — в окне ящика", phone == box.touch_hint() and phone.contains("медная руда")
			and phone.contains("выбери груз в окне"), "«%s»" % phone)
	left = await wait_until(func() -> bool: return home.state == WormBurrow.St.AWAY, Balance.PET_REST + 3.0)
	home._timer = 0.2
	back = await wait_until(func() -> bool: return home.state == WormBurrow.St.HOME, 2.0)
	ok("второй рейс — медная руда × %d" % WormPets.cargo_count(IDs.I.COPPER_ORE), left and back
			and chest_count(box, IDs.I.COPPER_ORE) == WormPets.cargo_count(IDs.I.COPPER_ORE) and home.trips == 2,
			"меди %d, рейсов %d" % [chest_count(box, IDs.I.COPPER_ORE), home.trips])
	# Ящик полон — ждёт, лакомство не ест.
	var keep: Array = []
	for s in box.slots:
		keep.append([s.id, s.count])
		s.id = IDs.I.STONE
		s.count = DB.item_max_stack(IDs.I.STONE)
	var food0: int = feeder.food()
	var waits: bool = await wait_until(func() -> bool:
		return home.state == WormBurrow.St.WAIT and home.why == WormBurrow.Why.BOX_FULL, Balance.PET_REST + 3.0)
	ok("ящик полон — червь ждёт и не ест", waits and feeder.food() == food0 and home.logic_hint().contains("полон"),
			home.logic_hint())
	ok("и на телефоне видно, чего он ждёт", String(UI.hud._touch_hint(home.logic_hint())).contains("полон"),
			"«%s»" % String(UI.hud._touch_hint(home.logic_hint())))
	for i in box.slots.size():
		box.slots[i].id = int(keep[i][0])
		box.slots[i].count = int(keep[i][1])
	# Кормушка подбирает лакомства с земли: так её наполняет раздатчик.
	feeder.stock.clear()
	player.global_position = World.cell_to_world(_room + Vector2i(5, 0))
	player.vel = Vector2.ZERO
	var e: ItemEntity = ItemEntity.drop(IDs.I.CHERRY, 2, World.cell_to_world(feeder.cell + Vector2i(1, 0)))
	e.vel = Vector2.ZERO
	var drop_id: int = e.get_instance_id()
	var picked: bool = await wait_until(func() -> bool: return not is_instance_id_valid(drop_id), 3.0)
	ok("кормушка подобрала вишни, что лежали рядом", picked and feeder.food() + (1 if home.state == WormBurrow.St.AWAY else 0) >= 2,
			"в кормушке %d" % feeder.food())


# ------------------------------------------------------------------ НОРА

func _home_rules() -> void:
	var home: WormBurrow = WormPets.home_of(player)
	var feeder: WormFeeder = home.linked_feeder()
	feeder.stock.clear()
	if home.state == WormBurrow.St.AWAY:
		home._timer = 0.1
	await wait_until(func() -> bool: return home.state != WormBurrow.St.AWAY, 3.0)
	# [X] по норе с червём — отказ; урон её не берёт.
	player.global_position = World.cell_to_world(home.cell + Vector2i(1, 0))
	player.vel = Vector2.ZERO
	aim(World.cell_to_world(home.cell))
	await wait(0.15)
	hold(KEY_X)
	await wait(0.15)
	release(KEY_X)
	await wait(0.2)
	ok("[X]: нору с червём не забрать", World.machines.get(home.cell) == home and note_has("В норе живёт"))
	home.take_damage(9999.0)
	ok("и не сломать", is_instance_valid(home) and not home.is_queued_for_deletion() and home.has_worm)
	# E — погладить: что делает червь.
	select_empty_slot()
	await wait(0.15)
	var tg: Dictionary = player.interact_target()
	ok("цель E у норы — её действие", String(tg.get("kind", "")) == Player.ET_LOGIC and tg.get("node") == home,
			str(tg.get("kind", "")))
	await _press_e()
	ok("E — погладить: червь говорит, как дела", note_has(home.worm_name()))
	# Переезд: E по своей пустой норе.
	var name0: String = home.worm_name()
	var trips0: int = home.trips
	var b2: WormBurrow = put_machine("WormBurrow", _room + Vector2i(3, 0), 0) as WormBurrow
	b2.stamp(player)
	player.global_position = World.cell_to_world(b2.cell + Vector2i(-1, 0))
	player.vel = Vector2.ZERO
	aim(World.cell_to_world(b2.cell))
	await wait(0.2)
	await _press_e()
	ok("E по своей пустой норе: червь переехал с именем и рейсами", b2.has_worm and not home.has_worm
			and b2.worm_name() == name0 and b2.trips == trips0 and note_has("переехал"),
			"%s, рейсов %d" % [b2.worm_name(), b2.trips])
	ok("у героя по-прежнему один червь", WormPets.owned(player) == 1 and WormPets.home_of(player) == b2)
	# Нора из одиночной игры (хозяин 0): в сетевой у героя свой uid — нора переписывается на него.
	var uid0: int = player.net_uid
	player.net_uid = 424242
	ok("нора из одиночной игры остаётся своей и в сетевой", b2.is_owner(player) and b2.owner_uid == 424242
			and WormPets.home_of(player) == b2, "хозяин %d" % b2.owner_uid)
	player.net_uid = uid0
	b2.owner_uid = uid0
	# Опустевшую нору можно забрать.
	player.global_position = World.cell_to_world(home.cell + Vector2i(1, 0))
	player.vel = Vector2.ZERO
	var old_cell: Vector2i = home.cell
	aim(World.cell_to_world(old_cell))
	await wait(0.15)
	hold(KEY_X)
	await wait(0.15)
	release(KEY_X)
	var gone: bool = await wait_until(func() -> bool: return not World.machines.has(old_cell), 1.5)
	ok("[X]: пустую нору забрал", gone and player.inv.count_of(IDs.I.WORM_BURROW) == 1)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func _save_and_net() -> void:
	var uid: int = WormPets.uid_of(player)
	var home: WormBurrow = WormPets.home_of(player)
	var feeder: WormFeeder = World.machines.get(_room + Vector2i(-5, 0)) as WormFeeder
	var box: RequestBox = World.machines.get(_room + Vector2i(-1, 0)) as RequestBox
	feeder.stock.clear()
	feeder.receive_item(IDs.I.MUSHROOM, 5)
	# Записи сети: клиент читает то же, что пишет хост.
	var twin: WormBurrow = MachineBase.create("WormBurrow") as WormBurrow
	var used: int = twin.apply_net_state(home.net_state())
	ok("запись сети норы читается обратно", used == home.net_state().size() and twin.has_worm
			and twin.state == home.state and twin.name_i == home.name_i and twin.trips == home.trips
			and twin.coat == home.coat and twin.owner_uid == Chest.owner_tag(home.owner_uid),
			"прочитано %d из %d" % [used, home.net_state().size()])
	twin.free()
	var f2: WormFeeder = MachineBase.create("WormFeeder") as WormFeeder
	f2.apply_net_state(feeder.net_state())
	ok("запись сети кормушки — число лакомств", f2._net_food == 5, str(f2._net_food))
	f2.free()
	var x2: RequestBox = MachineBase.create("RequestBox") as RequestBox
	x2.apply_net_state(box.net_state())
	ok("запись сети ящика — образец", x2.wanted() == box.wanted(), DB.item_name(x2.wanted()))
	x2.free()
	# Сохранение и загрузка.
	var cell: Vector2i = home.cell
	var name0: String = home.worm_name()
	var trips0: int = home.trips
	var want0: int = box.wanted()
	ok("сохранение записано", Save.save_game("worm_pet_test"))
	regen_world(_seed0)
	Game.reset_run()
	ok("новый мир — без ручных червей", WormPets.burrows().is_empty())
	var loaded: bool = Save.load_game("worm_pet_test")
	var h2: WormBurrow = World.machines.get(cell) as WormBurrow
	var fd2: WormFeeder = World.machines.get(_room + Vector2i(-5, 0)) as WormFeeder
	var bx2: RequestBox = World.machines.get(_room + Vector2i(-1, 0)) as RequestBox
	ok("загрузка вернула червя в нору: имя, рейсы, хозяин", loaded and h2 != null and h2.has_worm
			and h2.worm_name() == name0 and h2.trips == trips0 and h2.owner_uid == uid,
			"%s" % (h2.worm_name() if h2 != null else "нет норы"))
	ok("кормушку и образец ящика — тоже", fd2 != null and fd2.food() == 5 and bx2 != null and bx2.wanted() == want0
			and chest_count(bx2, IDs.I.COAL) == WormPets.cargo_count(IDs.I.COAL))
	Save.remove("worm_pet_test")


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


## Дикий червь в комнате, на off клеток от её середины.
func _wild(off: Vector2i) -> GiantWorm:
	var w: GiantWorm = GiantWorm.create(World.cell_to_world(_room + off), 11)
	World.add_world_node(w)
	Game._worm = w
	return w


## Предмет в ячейку хотбара и в лапу.
func _hand(id: int, n: int, slot: int = 0) -> void:
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot
	player.inv.changed.emit()


## Сколько лакомств осталось у героя.
func _treats() -> int:
	return player.inv.count_of(_treat)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)


func _recipes_open() -> bool:
	for id in [IDs.I.WORM_BURROW, IDs.I.WORM_FEEDER, IDs.I.REQUEST_BOX]:
		if not DB.recipe_unlocked(DB.find_recipe_for(int(id)), player):
			return false
	return true


func _cleanup() -> void:
	for n in get_tree().get_nodes_in_group("cat_mob"):
		n.queue_free()
	Game._worm = null
	Game._worm_rest_day = -1
	player.invuln = 0.0
	clear_input()
