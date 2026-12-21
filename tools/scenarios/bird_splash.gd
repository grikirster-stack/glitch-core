extends ScenarioBase
## Плюх: настоящий ввод пера, падение, место пятна, вода и сохранение лампы. Чем плюх полезен
## (#1516): тень-воровка от кляксы бросает рыбки и убегает, тень без добычи только пачкается;
## сосед по ярмарке ворчит на кляксу на своей вывеске.

var _left: int
var _floor: int


func run() -> void:
	await wait(0.2)
	_left = World.W / 2 + 87
	_floor = World.surface[_left] + 37
	for y in range(_floor - 10, _floor + 1):
		for x in range(_left - 1, _left + 32):
			World.set_tile(x, y, IDs.T.STONE if y == _floor else IDs.T.AIR)
	player.invuln = 100.0
	await _input_and_ground()
	await _touch()
	await _targets()
	await _thief()
	await _lamp()
	await _fair_sign()
	BirdSplash.clear_world()
	clear_input()
	finish()


func _at(x: int, up: int) -> Vector2:
	return World.cell_to_world(Vector2i(_left + x, _floor - up))


func _move_hero(at: Vector2) -> void:
	player.global_position = at
	player.vel = Vector2.ZERO
	player.facing = 1


func _input_and_ground() -> void:
	_move_hero(_at(4, 2))
	player.emp_cd = 0.0
	hold(KEY_Q)
	await wait(0.15)
	release(KEY_Q)
	ok("котиком Q по-прежнему даёт обычный импульс", player.emp_cd > 0.0 and BirdSplash.current() == null)
	player.bird_begin()
	_move_hero(_at(4, 5))
	await wait(0.15)
	var before: float = player.emp_cd
	hold(KEY_Q)
	var launched: bool = await wait_until(func() -> bool:
		return BirdSplash.current() != null and not BirdSplash.current().drops.is_empty(), 1.0)
	ok("Q с пером сбрасывает одну каплю независимо от заряда импульса", launched
			and player.impulse_charge() < 1.0 and player.emp_cd <= before)
	if not launched:
		release(KEY_Q)
		player.bird_end()
		return
	var fx: BirdSplash = BirdSplash.current()
	var landed: bool = await wait_until(func() -> bool: return fx.marks.size() == 1, 1.5)
	await wait(Balance.BIRD_SPLASH_COOLDOWN + 0.1)
	ok("удержание Q не сбрасывает ещё каплю после перезарядки", fx.drops.is_empty() and fx.marks.size() == 1)
	if landed and not fx.marks.is_empty():
		var mark: BirdSplash.Mark = fx.marks[0]
		ok("пятно осталось в точке касания поверхности", not mark.attached
				and absf(mark.at.y - float(_floor * World.TILE)) < 0.1 and absf(mark.at.x - (_at(4, 5).x - 5.0)) < 0.1,
				str(mark.at))
		mark.age = Balance.BIRD_SPLASH_GROUND_TIME - 0.02
		fx._physics_process(0.01)
		ok("земля не очищается раньше минуты", fx.marks.has(mark))
		fx._physics_process(0.02)
		ok("через минуту наземный след уходит", not fx.marks.has(mark))
	else:
		ok("капля долетела до пола", false)
	player.bird_end()
	player.emp_cd = 0.0
	await wait(0.2)
	ok("удержанный Q не выпускает импульс при выходе из пера", player.emp_cd == 0.0)
	release(KEY_Q)
	await wait(0.12)
	hold(KEY_Q)
	await wait(0.1)
	ok("новое нажатие Q снова даёт импульс", player.emp_cd > 0.0)
	release(KEY_Q)


func _touch() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls") as TouchControls
	if tc == null:
		ok("сенсорный слой есть", false)
		return
	clear_input()
	var was_on: bool = tc.enabled
	tc.set_enabled(true)
	player.bird_begin()
	_move_hero(_at(5, 5))
	await wait(0.12)
	var tap: Vector2 = tc.btn_center["q"]
	touch_event(0, tap, true)
	var landed: bool = await wait_until(func() -> bool: return BirdSplash.current().marks.size() == 1, 1.4)
	await wait(Balance.BIRD_SPLASH_COOLDOWN + 0.1)
	var fx: BirdSplash = BirdSplash.current()
	ok("сенсорный «плюх»: долгий тап сбрасывает ровно одну каплю", landed and fx.drops.is_empty() and fx.marks.size() == 1)
	touch_event(0, tap, false)
	await wait(0.14)
	touch_event(0, tap, true)
	touch_event(0, tap, false)
	var again: bool = await wait_until(func() -> bool: return fx.marks.size() == 2, 1.4)
	ok("короткий повторный тап даёт вторую каплю", again)
	tc.set_enabled(was_on)
	player.bird_end()
	BirdSplash.clear_world()


func _drop(at: Vector2, owner: Node2D = null) -> bool:
	if not BirdSplash.launch(player if owner == null else owner, at - Vector2(0, 38), Vector2.ZERO):
		return false
	return await wait_until(func() -> bool: return BirdSplash.current().drops.is_empty(), 1.4)


func _targets() -> void:
	var cow: Plant = Plant.create("cow", 0, _at(10, 1) + Vector2(0, 8))
	World.add_world_node(cow)
	await _drop(cow.global_position + Vector2(13, -20))
	var head: Variant = BirdSplash.saved_at(cow)
	ok("капля метит голову коровки, а не центр клетки", head is Vector2 and head.x > 8.0 and head.y < -15.0)
	if head is Vector2:
		var fx: BirdSplash = BirdSplash.current()
		var mark: BirdSplash.Mark = fx.marks.back()
		var shift := Vector2(9, -3)
		var before: Vector2 = mark.point()
		cow.global_position += shift
		ok("точка пятна движется вместе с коровкой", mark.point().is_equal_approx(before + shift))
		var c: Vector2i = World.world_to_cell(mark.point())
		ok("коровку можно отмыть водой", BirdSplash.rinse(c) and BirdSplash.saved_at(cow) == null)
	cow.queue_free()

	var item := ItemEntity.new()
	item.item_id = IDs.I.PLANKS
	item.global_position = _at(15, 2)
	item.pickup_delay = 900.0
	World.add_world_node(item)
	item.set_physics_process(false)
	await _drop(item.global_position + Vector2(3, -6))
	var spot: Variant = BirdSplash.saved_at(item)
	ok("пятно на вещи имеет своё смещение, без потери предмета", spot is Vector2 and spot.x > 0.0
			and item.count == 1 and item.item_id == IDs.I.PLANKS)
	if spot is Vector2:
		var mark: BirdSplash.Mark = BirdSplash.current().marks.back()
		var before: Vector2 = mark.point()
		item.global_position += Vector2(4, -4)
		ok("пятно не отстаёт от вещи", mark.point().is_equal_approx(before + Vector2(4, -4)))
	item.queue_free()
	await wait(0.15)
	ok("после удаления вещи её пятно тоже исчезает", BirdSplash.current().marks.is_empty())

	var ninja: NinjaCat = NinjaCat.create(_at(20, 2), 440)
	World.add_world_node(ninja)
	ninja.set_physics_process(false)
	var hp: float = ninja.hp
	await _drop(ninja.global_position + Vector2(3, -10))
	var cat_spot: Variant = BirdSplash.saved_at(ninja)
	ok("котик получает только малый урон, без оглушения или толчка", is_equal_approx(hp - ninja.hp,
			Balance.BIRD_SPLASH_DAMAGE) and ninja.hurt_t == 0.0 and ninja.vel == Vector2.ZERO and cat_spot is Vector2)
	if cat_spot is Vector2:
		var mark: BirdSplash.Mark = BirdSplash.current().marks.back()
		var old_x: float = mark.point().x - ninja.global_position.x
		ninja.facing *= -1
		ok("при развороте котика пятно остаётся на той же стороне тела", old_x > 0.0
				and is_equal_approx(mark.point().x - ninja.global_position.x, -old_x))
	ninja.hp = 1.0
	await _drop(ninja.global_position + Vector2(3, -10))
	ok("плюх не может добить котика", ninja.alive and ninja.hp == 1.0)

	# Другой источник капли: своего владельца она при полёте не задевает.
	_move_hero(_at(25, 1) - Vector2(0, 5))
	await _drop(player.global_position + Vector2(4, -10), ninja)
	ok("на герое остаётся пятно", BirdSplash.saved_at(player) is Vector2)
	var bottom := Vector2i(_left + 25, _floor - 1)
	for c in [bottom + Vector2i.LEFT, bottom + Vector2i.RIGHT, bottom + Vector2i.UP + Vector2i.LEFT,
			bottom + Vector2i.UP + Vector2i.RIGHT]:
		World.set_tile(c.x, c.y, IDs.T.STONE)
	player.set_physics_process(false)
	var head_cell: Vector2i = World.world_to_cell(player.global_position - Vector2(0, player.body.y * 0.4))
	World.set_fluid(bottom, World.FLUID_MAX)
	BirdSplash.current()._physics_process(0.26)
	ok("мокрые лапы не отмывают котика", head_cell != bottom and BirdSplash.saved_at(player) is Vector2)
	World.set_fluid(head_cell, World.FLUID_MAX)
	BirdSplash.current()._physics_process(0.26)
	ok("голова под водой — пятно смылось", BirdSplash.saved_at(player) == null)
	World.set_fluid(bottom, 0)
	World.set_fluid(head_cell, 0)
	player.set_physics_process(true)
	ninja.queue_free()
	BirdSplash.clear_world()


## Плюх по тени: воровка с рыбками бросает их и убегает, тень без добычи только пачкается.
func _thief() -> void:
	var time0: float = Game.time_of_day
	Game.time_of_day = minf(0.99, Balance.NIGHT_START + 0.05)
	var uid: int = WormPets.uid_of(player)
	var pail: FishPail = put_machine("Pail", Vector2i(_left + 12, _floor - 1), 0) as FishPail
	pail.stamp(player)
	pail.put(6)
	var shade: Phantom = spawn_phantom_at(_at(8, 2), "shade") as Phantom
	shade.set_physics_process(false)
	shade.set_process(false)
	await _drop(shade.global_position + Vector2(0, -6))
	ok("тень без добычи только пачкается: клякса на ней, она не убегает", BirdSplash.saved_at(shade) is Vector2
			and shade.state != Phantom.St.FLEE and pail.fish == 6, str(shade.state))
	BirdSplash.clear_world()
	# Тень уже вытащила две рыбки (Phantom._drain_pail): они у неё, в книге — потеря.
	pail.take(2)
	Farm.note(uid, "lost", 2)
	shade.loot_fish = 2
	shade._loot_pail = pail
	shade._loot_uid = uid
	UI.hud.clear_notes()
	await _drop(shade.global_position + Vector2(0, -6))
	ok("плюх по тени-воровке: рыбки снова в копилке, запись о потере убавилась", shade.loot_fish == 0 and pail.fish == 6
			and int(Farm.ledger_of(player)["now"][Farm.LED_LOST]) == 0, "в копилке %d, у тени %d" % [pail.fish, shade.loot_fish])
	ok("воровка убегает, хозяину сказано про рыбки", shade.state == Phantom.St.FLEE and note_has("Тень бросила рыбки")
			and BirdSplash.saved_at(shade) is Vector2, str(note_texts()))
	shade.queue_free()
	_pail_hint(pail)
	remove_machine(pail.cell)
	Game.time_of_day = time0
	await wait(0.15)
	ok("тень рассеялась — её пятна тоже нет", BirdSplash.current().marks.is_empty())


## Копилка подсказывает, чем отбить рыбки (FishPail.rob, #1516): котику — импульс, сирена, взрыв и
## сторож; птичке импульс недоступен — ей про плюх. Стал птичкой после первой кражи ночи — про
## плюх сказано всё равно, но один раз за ночь.
func _pail_hint(pail: FishPail) -> void:
	const BIRD_LINE: String = "Плюхни на неё сверху"
	pail.robbed = 0
	pail.robbed_day = -1
	pail._bird_told_day = -1
	UI.hud.clear_notes()
	var fish0: int = pail.fish
	var first: bool = pail.rob()
	ok("первая кража ночи, хозяин — котик: про импульс, сирену, взрыв и сторожа, не про плюх", first and pail.fish == fish0 - 1
			and note_has("импульсом, сиреной, взрывом или звоном сторожа") and not note_has(BIRD_LINE), str(note_texts()))
	player.bird_begin()
	UI.hud.clear_notes()
	var second: bool = pail.rob()
	ok("стал птичкой после первой кражи — копилка говорит про плюх", second and player.bird_splash_mode()
			and note_has(BIRD_LINE) and not note_has("импульсом"), str(note_texts()))
	UI.hud.clear_notes()
	var third: bool = pail.rob()
	ok("про плюх — один раз за ночь: третья кража без строки", third and not note_has("Тень таскает рыбки"), str(note_texts()))
	pail.robbed = 0
	pail.robbed_day = -1
	pail._bird_told_day = -1
	UI.hud.clear_notes()
	var bird_first: bool = pail.rob()
	ok("первая кража ночи, хозяин уже птичка: сразу про плюх, без импульса", bird_first and note_has(BIRD_LINE)
			and not note_has("импульсом"), str(note_texts()))
	player.bird_end()
	Farm.note(WormPets.uid_of(player), "lost", -4)
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [FishPail.ROB_HINT, FishPail.ROB_HINT_BIRD]:
			var shown: String = Tr.shown(line)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("обе подсказки копилки переведены и влезают в ленту на шести языках", wide.is_empty(), ", ".join(wide))


## Клякса на вывеске двора соседа по ярмарке: сосед ворчит строкой, не чаще раза в восемь секунд.
func _fair_sign() -> void:
	const Fair = preload("res://scripts/world/neighbor_fair.gd")
	Game.rivalry_pilot = false
	if not Game.fair.command(player, Fair.Act.JOIN)["ok"]:
		ok("записался на ярмарку", false)
		return
	var bank: FishPail = World.machines.get(Game.fair.sites.lots.get(Fair.ANGLER, Vector2i(-1, -1))) as FishPail
	ok("двор Снежка с вывеской на месте", bank != null and Game.fair.sites.has_sign(bank.cell))
	if bank == null:
		return
	BirdSplash._gulls_ms = 0
	UI.hud.clear_notes()
	var board: Vector2 = bank.global_position + Vector2(-36.0, -70.0)
	await _drop(board)
	var spot: Variant = BirdSplash.saved_at(bank)
	ok("клякса легла на вывеску Снежка, сосед ворчит: «Опять чайки!»", spot is Vector2 and note_has("Снежок: «Опять чайки!»"),
			"%s %s" % [str(spot), str(note_texts())])
	UI.hud.clear_notes()
	await _drop(board + Vector2(10.0, 0.0))
	ok("вторая клякса подряд — без новой строки", not note_has("Опять чайки"))
	var view: Dictionary = Game.fair.view(player)
	ok("ни очков, ни вражды от кляксы: двор свободен, счёт прежний", int(view["phase"]) == Fair.Phase.FREE
			and int(view["flags"]) == 0 and view["history"].is_empty())
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for bot in ["Снежок", "Ириска"]:
			var shown: String = Tr.shown(Tr.pack("%s: «Опять чайки!»", [Tr.word(bot)]))
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строка соседа влезает в ленту на шести языках", wide.is_empty(), " | ".join(wide))
	Game.fair.command(player, Fair.Act.LEAVE)


func _lamp() -> void:
	var c := Vector2i(_left + 28, _floor - 1)
	var lamp: SignalLamp = put_machine("SignalLamp", c, 0) as SignalLamp
	if lamp == null:
		return
	var source_cell: Vector2i = c + Vector2i(-2, 0)
	World.set_tile(source_cell.x, source_cell.y, IDs.T.AIR)
	var source: Ember = put_machine("Ember", source_cell, 0) as Ember
	if source == null:
		return
	source.add_coal(3)
	World.beams.mark_dirty()
	World.beams.rebuild()
	ok("цветная лампа до попадания откликается на настоящий луч", lamp.lit_color == Beams.R)
	await _drop(lamp.global_position - Vector2(1, 8))
	ok("капля останавливает лампу", lamp.splash_dirty and lamp.lit_color == 0)
	_color_lamp(lamp, Beams.G)
	BirdSplash.current()._physics_process(Balance.BIRD_SPLASH_GROUND_TIME + 0.5)
	ok("на сухой лампе пятно не истекает и новый луч не зажигает её", lamp.splash_dirty and lamp.lit_color == 0)
	ok("грязную лампу нельзя отмыть переносом в рюкзак", not lamp.pickup_denied_for(player).is_empty())
	# Баскетбольный мяч после загрузки — лежащий предмет, но вид мяча и грязь сохраняются.
	var ball := ToyBall.new()
	var ball_at: Vector2 = _at(22, 3)
	ball.global_position = ball_at
	ball.basket = true
	World.add_world_node(ball)
	ball.set_physics_process(false)
	await _drop(ball_at + Vector2(1, -4))
	var ball_spot: Variant = BirdSplash.saved_at(ball)
	var saved: Dictionary = Save.gather()
	var before: Variant = BirdSplash.saved_at(lamp)
	if not Save.apply(saved):
		ok("сохранение загружается", false, Save.last_error)
		return
	var loaded_ball: ItemEntity = null
	for node in get_tree().get_nodes_in_group("bird_splash_drop"):
		var item: ItemEntity = node as ItemEntity
		if item != null and item.item_id == IDs.I.BASKETBALL and item.global_position.is_equal_approx(ball_at):
			loaded_ball = item
			break
	ok("загруженный баскетбольный мяч не стал обычным и не потерял пятно", loaded_ball != null
			and ball_spot is Vector2 and BirdSplash.saved_at(loaded_ball) == ball_spot)
	var loaded := World.machines.get(c) as SignalLamp
	ok("та же точка пятна и отключение переживают загрузку", loaded != null and loaded.splash_dirty
			and before is Vector2 and BirdSplash.saved_at(loaded) == before)
	if loaded == null:
		return
	_move_hero(_at(30, 1) - Vector2(0, 4))
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.BUCKET_WATER, 1)
	player.inv.selected = slot
	aim(World.cell_to_world(c))
	await wait(0.2)
	# Настоящий ПКМ в лапе с ведром; проверяем заодно, что воду не налили в клетку машины.
	var can_reach: bool = player._can_rinse_splash(c)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.12)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("ПКМ ведром моет лампу и оставляет пустое ведро", not loaded.splash_dirty
			and player.inv.selected_stack().id == IDs.I.BUCKET and World.get_tile_v(c) == IDs.T.AIR,
			"достаёт %s, грязна %s, в лапе %d, тайл %d, герой %s, лампа %s" % [str(can_reach),
					str(loaded.splash_dirty), player.inv.selected_stack().id, World.get_tile_v(c),
					str(player.global_position), str(loaded.global_position)])
	ok("чистая лампа сразу снова зажигается цветом луча", loaded.lit_color == Beams.R)
	await _drop(loaded.global_position - Vector2(1, 8))
	World.set_fluid(c + Vector2i.UP, World.FLUID_MAX)
	BirdSplash.current()._physics_process(0.26)
	ok("вода прямо на пятне тоже отмывает лампу", not loaded.splash_dirty and loaded.lit_color == Beams.R)
	remove_machine(c)
	remove_machine(source_cell)


func _color_lamp(lamp: SignalLamp, color: int) -> void:
	lamp.beam_pass(0, color)
	lamp.beam_reset_inputs()
