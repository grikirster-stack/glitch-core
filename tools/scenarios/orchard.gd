extends ScenarioBase
## Сад Мурры (хотелки ребёнка, ноябрь 2026): деревья, семечки, пальмы, лианы, вода.
##  * яблоню трясут (E) — падают яблоки;
##  * два растения рядом: E — тому, с которого есть что взять; полны оба — тому, на которое показали, иначе ближнему;
##  * яблоню рубят (ЛКМ) — брёвна и 1–2 семечка, дерево исчезает;
##  * семечко сажают (ПКМ) — росток, через время роста — взрослое дерево с плодами;
##  * срубленное и посаженное переживает сохранение и загрузку;
##  * на берегах озёр растут пальмы, кокос — еда;
##  * по лиане лезут W, висят без клавиш, пробел — спрыгнуть; лиана висит сквозь проходные
##    клетки (шляпка свечника, листва, открытая дверь), твёрдая её обрывает;
##  * блок в воду воду не стирает: сколько было — столько и осталось;
##  * рубится вся нарисованная крона (край кроны осенней яблони и сакуры, макушка пальмы);
##  * на телефоне тап по кроне и удержание рубят дерево и куст (рамка — по растению).


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var apple: Plant = _find_plant("apple")
	ok("в мире есть яблоня", apple != null)
	if apple == null:
		finish()
		return
	# --- Потрясти.
	stand_at_cell(World.world_to_cell(apple.global_position) + Vector2i(1, -1))
	player.vel = Vector2.ZERO
	await wait(0.4)
	var before: int = Game.flora_at(apple.index)
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.4)
	ok("E по яблоне — яблоки падают", Game.flora_at(apple.index) < before, "%d → %d" % [before, Game.flora_at(apple.index)])
	# --- Срубить.
	var logs0: int = player.inv.count_of(IDs.I.LOG)
	var seeds0: int = player.inv.count_of(IDs.I.SEED_APPLE)
	player.inv.selected = 9
	aim(apple.hit_rect().get_center())
	press_mouse(MOUSE_BUTTON_LEFT)
	ok("ЛКМ по яблоне — срублена", await wait_until(func() -> bool: return not apple.alive, 4.0))
	release_mouse(MOUSE_BUTTON_LEFT)
	# Подобрать, что упало у ствола.
	for k in 3:
		player.global_position = apple.global_position + Vector2(-6.0 + 6.0 * float(k), -12.0)
		await wait(0.4)
	ok("брёвна и семечко — в рюкзаке", player.inv.count_of(IDs.I.LOG) >= logs0 + 3
			and player.inv.count_of(IDs.I.SEED_APPLE) >= seeds0 + 1,
			"брёвен %d → %d, семечек %d → %d" % [logs0, player.inv.count_of(IDs.I.LOG), seeds0,
			player.inv.count_of(IDs.I.SEED_APPLE)])
	ok("срубленную больше не трясут", World.plant_near(apple.reach_point(), Plant.REACH) != apple)
	# --- Посадить.
	var spot: Vector2i = _plant_spot(World.world_to_cell(apple.global_position).x)
	ok("есть место для ростка", spot.x >= 0, str(spot))
	if spot.x >= 0:
		stand_at_cell(spot + Vector2i(-2, 0))
		player.vel = Vector2.ZERO
		await wait(0.3)
		player.inv.add(IDs.I.SEED_APPLE, 1)
		player.inv.selected = _slot_of(IDs.I.SEED_APPLE)
		var n0: int = World.plants.size()
		aim(World.cell_to_world(spot))
		await wait(0.1)
		ok("с семечком в руке подсказка — посадить", UI.hud.hint_text == HUD.HINT_PLANT, "«%s»" % UI.hud.hint_text)
		press_mouse(MOUSE_BUTTON_RIGHT)
		await wait(0.15)
		release_mouse(MOUSE_BUTTON_RIGHT)
		await wait(0.2)
		ok("ПКМ — посажено: новый росток", World.plants.size() == n0 + 1)
		if World.plants.size() == n0 + 1:
			var young: Plant = World.plants[n0]
			ok("росток растёт, плодов нет", not young.grown() and Game.flora_at(young.index) == 0
					and young.kind == "apple")
			Game.game_time += float(Plant.info("apple")["grow"]) + 1.0
			for k in 6:
				Game._tick_flora(15.0)
			ok("выросла — снова яблоня с плодами", young.grown() and Game.flora_at(young.index) > 0,
					"плодов %d" % Game.flora_at(young.index))
			# --- Сохранение и загрузка.
			var saved: Dictionary = Game.save_state()
			young.alive = false
			apple.alive = true
			Game.load_state(saved)
			ok("срубленное и посаженное переживают сохранение", young.alive and not apple.alive)
	# --- Два растения рядом.
	await _check_beside(_quiet_spot(World.world_to_cell(apple.global_position).x))
	# --- Хитбокс — вся нарисованная крона.
	_check_crowns()
	# --- Телефон: тап по кроне — рубка.
	await _check_touch_chop()
	# --- Пальмы и кокосы.
	var palm: Plant = _find_plant("palm")
	ok("на берегу озера растёт пальма", palm != null and World.get_tile_v(World.world_to_cell(palm.global_position)) == IDs.T.SAND)
	ok("кокос — еда", DB.item_food(IDs.I.COCONUT) > 0.0)
	# --- Плавание, воздух, рыбки.
	await _check_water()
	# --- Лиана.
	await _check_liana()
	# --- Вода не исчезает от блока.
	_check_displace()
	clear_input()
	finish()


## Каучуковое дерево, где сок ещё набегает, а в шаге от него цветочный куст (Player.plant_for_e). Раньше E доставалось
## тому, что ближе, — и у коровки с молоком игра отвечала про сок дерева.
func _check_beside(spot: Vector2i) -> void:
	ok("есть место для двух растений", spot.x >= 0, str(spot))
	if spot.x < 0:
		return
	var near: Plant = World._add_plant("rubber", spot.x, spot.y + 1)
	var far: Plant = World._add_plant("bush", spot.x + 1, spot.y + 1)
	Game._ensure_flora()
	player.inv.selected = maxi(0, empty_slot())
	player.global_position = near.reach_point() + Vector2(3.0, -1.0)
	player.vel = Vector2.ZERO
	var aside: Vector2 = player.global_position + Vector2(-70.0, -70.0)
	Game.flora[near.index] = 0
	ok("сок ещё набегает — E кусту: на нём цветы", await _e_goes(far, aside) and UI.hud.hint_text.begins_with(tr(HUD.HINT_PICK)),
			UI.hud.hint_text)
	Game.flora[near.index] = 3
	ok("взять есть что с обоих — E ближнему", await _e_goes(near, aside), UI.hud.hint_text)
	ok("показали на куст — E ему", await _e_goes(far, far.reach_point()), UI.hud.hint_text)
	Game.flora[near.index] = 0
	Game.flora[far.index] = 0
	ok("взять нечего — E ближнему, и он говорит почему", await _e_goes(near, aside)
			and UI.hud.hint_text.contains("сок ещё набегает"), UI.hud.hint_text)
	near.alive = false
	far.alive = false


## Курсор в точке at: достанется ли E растению plant.
func _e_goes(plant: Plant, at: Vector2) -> bool:
	aim(at)
	await wait(0.2)
	return player.interact_target().get("node") == plant


## Край кроны (там, где нарисованы листья) — это дерево: раньше хитбокс был уже кроны
## (у осенней яблони ±24 px при кроне ±41) — «некоторые деревья не ломаются никак».
func _check_crowns() -> void:
	var probes: Dictionary = {
		"apple_autumn": [Vector2(-38.0, -62.0), Vector2(38.0, -62.0), Vector2(0.0, -84.0)],
		"sakura": [Vector2(-38.0, -70.0), Vector2(38.0, -70.0), Vector2(0.0, -92.0)],
		"apple": [Vector2(-27.0, -66.0), Vector2(27.0, -66.0), Vector2(0.0, -88.0)],
		"palm": [Vector2(36.0, -105.0), Vector2(0.0, -118.0)],
	}
	var miss: Array = []
	for v in probes:
		# Номер растения задаёт вид картинки: яблоня с нечётным — осенняя.
		var p: Plant = Plant.create(String(v).get_slice("_", 0), 1 if v == "apple_autumn" else 0, Vector2(1000.0, 1000.0))
		scene.add_child(p)
		ok("вид картинки — %s" % v, p.variant() == v, p.variant())
		for off in probes[v]:
			if not p.hit_rect().has_point(p.global_position + off):
				miss.append("%s %s" % [v, off])
		ok("ствол под землёй — не дерево (%s)" % v, not p.hit_rect().has_point(p.global_position + Vector2(0.0, 4.0)))
		p.free()
	ok("край и макушка кроны — в хитбоксе (осенняя яблоня, сакура, яблоня, пальма)", miss.is_empty(), str(miss))
	# World.plant_at отсеивает растения дальше PLANT_HIT_REACH от точки: ни одна рамка шире быть не должна.
	var widest: float = 30.0
	for key in Plant.HIT:
		var r: Rect2 = Plant.HIT[key]
		widest = maxf(widest, maxf(absf(r.position.x), absf(r.end.x)))
	ok("ни одна рамка растения не шире отсева World.plant_at", widest < World.PLANT_HIT_REACH,
			"%.0f при пороге %.0f" % [widest, World.PLANT_HIT_REACH])


## Телефон: тап по кроне яблони и удержание — рубится, как ЛКМ; рамка прицела — по
## дереву. Потом куст. Растения — узлы, луч копки их не видит: до починки тап по
## дереву не рубил вовсе (после #408 деревьев-клеток не осталось).
func _check_touch_chop() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорное управление есть", tc != null)
	if tc == null:
		return
	clear_input()
	tc.set_enabled(true)
	tc.build_mode = false
	for kind in ["sakura", "bush"]:
		var pl: Plant = _find_plant(kind)
		if pl == null:
			pl = _find_plant("apple")
		ok("для тапа есть растение (%s)" % kind, pl != null)
		if pl == null:
			continue
		stand_at_cell(World.world_to_cell(pl.global_position) + Vector2i(2, -1))
		player.vel = Vector2.ZERO
		player.inv.selected = 9
		player.camera.reset_smoothing()
		await wait(0.3)
		var r: Rect2 = pl.hit_rect()
		var tap: Vector2 = Vector2(r.position.x + r.size.x * 0.3, r.position.y + r.size.y * 0.35)
		touch_event(1, _screen(tap), true)
		var aimed: bool = await wait_until(func() -> bool: return tc.aim_plant == pl, 1.0)
		ok("тап по %s — прицел на растении (рамка по нему)" % pl.plant_name(), aimed, "прицел %s" % str(tc.aim_cell))
		var chopped: bool = await wait_until(func() -> bool: return not pl.alive, 5.0)
		touch_event(1, _screen(tap), false)
		ok("держишь палец — %s срублено" % pl.plant_name(), chopped)
		await wait(0.2)
	tc.set_enabled(false)
	clear_input()


func _screen(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func _find_plant(kind: String) -> Plant:
	for p in World.plants:
		# Сакуры, что держат лианы Мурграда, не рубятся — берём обычную.
		if is_instance_valid(p) and (p as Plant).kind == kind and (p as Plant).grown() and not (p as Plant).no_chop:
			return p
	return null


func _slot_of(id: int) -> int:
	for i in player.inv.hotbar_size:
		var st: ItemStack = player.inv.slots[i]
		if not st.is_empty() and st.id == id:
			return i
	return 0


## Клетка над травой в стороне от растений — для ростка.
func _plant_spot(from_x: int) -> Vector2i:
	for dx in range(4, 40):
		for side in [1, -1]:
			var x: int = from_x + dx * side
			var c: Vector2i = Vector2i(x, World.surface[x] - 1)
			if World.plant_denial("apple", c) == "" and absi(World.surface[x - 2] - World.surface[x]) <= 1:
				return c
	return Vector2i(-1, -1)


## То же, но трава ровная, а рядом ни двери, ни жителя: E у них — в гости или поговорить (сид 4242 — у Бабушки).
func _quiet_spot(from_x: int) -> Vector2i:
	for dx in range(4, 140):
		for side in [1, -1]:
			var x: int = from_x + dx * side
			if x < 8 or x > World.W - 9:
				continue
			var c: Vector2i = Vector2i(x, World.surface[x] - 1)
			var at: Vector2 = World.cell_to_world(c)
			if World.plant_denial("rubber", c) == "" and World.surface[x - 1] == World.surface[x] and World.surface[x + 1] == World.surface[x] \
					and World.house_door_near(at, 96.0) == null and not World.village_npcs.any(func(n) -> bool:
						return is_instance_valid(n) and (n as Node2D).global_position.distance_to(at) < 160.0):
				return c
	return Vector2i(-1, -1)


func _check_liana() -> void:
	var at: Vector2 = Vector2.INF
	for i in World.lianas.size():
		var l: Vector3i = World.lianas[i]
		if World.liana_len(i) >= 4:
			at = World.cell_to_world(Vector2i(l.x, l.y + World.liana_len(i) - 1))
			break
	ok("в мире есть лиана", at.is_finite())
	if not at.is_finite():
		return
	player.global_position = at
	player.vel = Vector2.ZERO
	hold(KEY_W)
	await wait(0.4)
	release(KEY_W)
	await wait(0.15)
	var y0: float = player.global_position.y
	ok("W на лиане — лезем вверх", y0 < at.y - 4.0, "%.0f → %.0f" % [at.y, y0])
	await wait(0.4)

	ok("без клавиш — висим на лиане", absf(player.global_position.y - y0) < 2.0,
			"%.0f → %.0f" % [y0, player.global_position.y])
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	await wait(0.6)
	ok("пробел — спрыгнули", not player.get("_liana_hold"))
	await _check_liana_gap()
	await _check_liana_through()


## Проём шириной в клетку (отзыв владельца: «вниз по лиане спуститься можно, а вверх — никак»).
## Котик хватается за лиану где угодно в её клетке, а сам на четыре пикселя уже клетки:
## схватился с краю — и плечо упирается в край проёма. Пока лезет, его подтягивает к
## середине лианы.
var _gap_y: float = 0.0


func _above_gap() -> bool:
	return player.global_position.y < _gap_y


func _check_liana_gap() -> void:
	var li: int = -1
	for i in World.lianas.size():
		var cand: Vector3i = World.lianas[i]
		if World.liana_len(i) < 5:
			continue
		var free: bool = true
		for k in range(1, 5):
			for dx in [-1, 1]:
				free = free and World.get_tile(cand.x + int(dx), cand.y + k) == IDs.T.AIR
		if free:
			li = i
			break
	ok("есть лиана, у которой по бокам свободно", li >= 0)
	if li < 0:
		return
	var l: Vector3i = World.lianas[li]
	# Воротник: по камню слева и справа от второй сверху клетки лианы.
	var ring: Array[Vector2i] = [Vector2i(l.x - 1, l.y + 1), Vector2i(l.x + 1, l.y + 1)]
	for c in ring:
		World.set_tile(c.x, c.y, IDs.T.STONE)
	var mid: Vector2 = World.cell_to_world(Vector2i(l.x, l.y + 3))
	player.global_position = mid + Vector2(5.5, 0.0)   # с краю клетки: плечо — под камнем
	player.vel = Vector2.ZERO
	_gap_y = World.cell_to_world(Vector2i(l.x, l.y)).y + 6.0
	hold(KEY_W)
	var up: bool = await wait_until(_above_gap, 3.0)
	ok("лиана в проёме шириной в клетку: схватился с краю — и всё равно поднялся", up and player.on_liana(),
			"y %.0f (надо выше %.0f), x %.1f" % [player.global_position.y, _gap_y, player.global_position.x])
	ok("пока лезет, котика подтягивает к середине лианы", absf(player.global_position.x - mid.x) < 1.0,
			"до середины %.1f px" % absf(player.global_position.x - mid.x))
	release(KEY_W)
	hold(KEY_S)
	_gap_y = World.cell_to_world(Vector2i(l.x, l.y + 3)).y
	var down: bool = await wait_until(func() -> bool: return player.global_position.y > _gap_y, 3.0)
	release(KEY_S)
	ok("и вниз через тот же проём — тоже", down, "y %.0f (надо ниже %.0f)" % [player.global_position.y, _gap_y])
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	for c in ring:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	await wait(0.5)


## Лиана проходит сквозь всё, сквозь что проходит котик (отзыв владельца: «есть блоки, сквозь
## которые игрок может пройти, но забрать их не может»). Раньше она кончалась на первой не
## пустой клетке: вниз котик сквозь шляпку свечника проходил, а вверх лианы уже не было.
func _check_liana_through() -> void:
	var li: int = -1
	for i in World.lianas.size():
		if World.liana_len(i) >= 5:
			li = i
			break
	ok("есть лиана в пять клеток", li >= 0)
	if li < 0:
		return
	var l: Vector3i = World.lianas[li]
	var full: int = World.liana_len(li)
	var c: Vector2i = Vector2i(l.x, l.y + 2)
	var kept: Array = []
	for pair in [[IDs.T.LEAVES, "шляпка свечника"], [IDs.T.TREE, "стебель свечника"], [IDs.T.FOLIAGE, "листва"],
			[IDs.T.GARLAND, "гирлянда"], [IDs.T.DOOR_OPEN, "открытая дверь"]]:
		World.set_tile(c.x, c.y, int(pair[0]))
		if World.liana_len(li) != full:
			kept.append("%s: %d из %d" % [String(pair[1]), World.liana_len(li), full])
	ok("лиана висит сквозь проходные клетки: шляпку и стебель свечника, листву, гирлянду, открытую дверь",
			kept.is_empty(), str(kept))
	World.set_tile(c.x, c.y, IDs.T.DOOR)
	var cut: int = World.liana_len(li)
	World.set_tile(c.x, c.y, IDs.T.STONE)
	ok("твёрдая клетка лиану обрывает: закрытая дверь и камень", cut == 2 and World.liana_len(li) == 2,
			"за дверью %d, за камнем %d из %d" % [cut, World.liana_len(li), full])
	# Шляпку свечника не пройти только лиане было нельзя: котик лезет сквозь неё вверх.
	World.set_tile(c.x, c.y, IDs.T.LEAVES)
	player.global_position = World.cell_to_world(Vector2i(l.x, l.y + 4))
	player.vel = Vector2.ZERO
	_gap_y = World.cell_to_world(Vector2i(l.x, l.y + 1)).y
	hold(KEY_W)
	var up: bool = await wait_until(_above_gap, 3.0)
	release(KEY_W)
	ok("по лиане сквозь шляпку свечника лезут вверх", up and player.on_liana(),
			"y %.0f (надо выше %.0f)" % [player.global_position.y, _gap_y])
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	await wait(0.5)


func _check_water() -> void:
	if World.lakes.is_empty():
		return
	var l: Array = World.lakes[0]
	var x: int = int(l[0]) + int(l[1]) / 2
	var level: int = int(l[2])
	var bottom: Vector2 = World.cell_to_world(Vector2i(x, level + int(l[3]) - 1))
	player.global_position = bottom
	player.vel = Vector2.ZERO
	await wait(0.15)
	ok("в озере котик плывёт", player.in_water() and player.head_in_water())
	hold(KEY_W)
	await wait(2.4)
	release(KEY_W)
	await wait(0.2)
	ok("W — всплыл, голова над водой", player.global_position.y < bottom.y - 12.0 and not player.head_in_water(),
			"%.0f → %.0f" % [bottom.y, player.global_position.y])
	player.global_position = bottom
	player.vel = Vector2.ZERO
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	player.air = 1.5
	hold(KEY_S)
	await wait(4.6)   # первый урон гасит обычное восстановление (+6 раз в 6 с), второй — уже нет
	release(KEY_S)
	ok("под водой кончился воздух — котику плохо", player.air <= 0.0 and player.hp < Player.MAX_HP,
			"воздух %.1f, hp %.0f" % [player.air, player.hp])
	ok("под водой подсказка про пузырьки", UI.hud.hint_text == HUD.HINT_SWIM or UI.hud.hint_text.begins_with("[E] — поймать"),
			"«%s»" % UI.hud.hint_text)
	player.invuln = 1.0e9
	player.global_position = World.cell_to_world(Vector2i(int(l[0]) - 2, level - 1))
	player.vel = Vector2.ZERO
	await wait(1.0)
	ok("над водой воздух возвращается", player.air > 2.0, "%.1f" % player.air)
	var wl: WaterLife = World.water_life
	ok("в озёрах живут рыбки и рачки", wl != null and wl.critters.size() >= 4, "%d" % (wl.critters.size() if wl != null else 0))
	if wl == null:
		return
	var fi: int = -1
	for i in wl.critters.size():
		if String(wl.critters[i]["kind"]) == "fish" and float(wl.critters[i]["gone"]) <= 0.0:
			fi = i
			break
	if fi >= 0:
		Game.fish_in_scenario = true
		var f0: int = Profile.read_fish()
		var gone0: int = _caught_fish(wl)
		player.global_position = wl.critters[fi]["pos"]
		player.vel = Vector2.ZERO
		hold(KEY_E)
		await wait(0.12)
		release(KEY_E)
		await wait(0.2)
		# Какую именно — не важно: рядом может плыть вторая, и поймается ближняя к лапе (сид 8080).
		ok("E у рыбки — поймал: +1 рыбка", Profile.read_fish() == f0 + 1 and _caught_fish(wl) == gone0 + 1,
				"рыбок %d → %d, поймано в озёрах %d → %d" % [f0, Profile.read_fish(), gone0, _caught_fish(wl)])
		Game.fish_in_scenario = false
	# Озеро слили (отзыв ребёнка: «живность повисла в воздухе») — она падает на дно.
	for xx in range(int(l[0]), int(l[0]) + int(l[1])):
		for yy in range(level, level + int(l[3]) + 1):
			if World.get_tile(xx, yy) == IDs.T.WATER:
				World.set_fluid(Vector2i(xx, yy), 0)
	await wait(1.5)
	var floating: int = 0
	for c in wl.critters:
		# Рыбка на суше подпрыгивает «шлёп» — в пределах прыжка от земли это не «в воздухе».
		if int(c["lake"]) == 0 and float(c["gone"]) <= 0.0 and not World.is_solid_at((c["pos"] as Vector2) + Vector2(0.0, 18.0)):
			floating += 1
	ok("озеро слили — рыбки и рачки на дне, а не в воздухе", floating == 0, "в воздухе %d" % floating)


## Сколько рыбок в озёрах сейчас поймано (ещё не приплыли обратно).
func _caught_fish(wl: WaterLife) -> int:
	var n: int = 0
	for c in wl.critters:
		if String(c["kind"]) == "fish" and float(c["gone"]) > 0.0:
			n += 1
	return n


func _check_displace() -> void:
	if World.lakes.is_empty():
		ok("в мире есть озеро", false)
		return
	var l: Array = World.lakes[0]
	var x: int = int(l[0]) + int(l[1]) / 2
	var y: int = int(l[2])
	var before: int = _lake_water(l)
	World.set_tile(x, y, IDs.T.STONE)
	World.set_tile(x + 1, y, IDs.T.STONE)
	var after: int = _lake_water(l)
	ok("блок в воду — вода вытеснена, не стёрта", after == before, "порций %d → %d" % [before, after])


func _lake_water(l: Array) -> int:
	var sum: int = 0
	for x in range(int(l[0]) - 8, int(l[0]) + int(l[1]) + 8):
		for y in range(int(l[2]) - 6, int(l[2]) + int(l[3]) + 2):
			sum += World.fluid_level(Vector2i(x, y))
	return sum
