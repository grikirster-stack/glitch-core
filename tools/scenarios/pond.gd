extends ScenarioBase
## Хозяйство, этап 3 (docs/workers.md § 4): свой пруд — вода тоже запас.
##  * рецепты: ведро — с медным слитком, бочка — с железным;
##  * вода не пропадает и не берётся из ничего: ведро забирает ровно клетку воды и ровно клетку
##    выливает; из лужицы ведро не набрать;
##  * ПКМ с пустым ведром по воде черпает, с полным — выливает; шесть клеток воды в яме — пруд;
##  * рыбка, пойманная удочкой с ведром воды в лапах, попадает в ведро; в пруду её выпускают:
##    двух хватает, чтобы пруд ожил; полный пруд рыбку не берёт; мимо пруда — рыбка в кошелёк;
##  * плод в лапе у удочки — корм: смену рыба растёт вдвое быстрее;
##  * дождевая бочка: под открытым небом копит воду, E с пустым ведром — набрать; под крышей и
##    в Адском краю — пуста; в Снегу копит вдвое быстрее;
##  * сохранение и записи сети; подсказки ПК и телефона.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
## Озеро-источник (dx 3…6) и сухая яма под пруд (dx 10…13), обе 4 × 2.
const LAKE_DX: int = 3
const POND_DX: int = 10


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.waters_key = ""
	# Первые подсказки про ведро и удочку говорятся раз за игру: герой сценариев общий.
	player.remove_meta("bucket_taught")
	player.remove_meta("rod_taught")
	await wait(0.3)
	_recipes()
	_pit(LAKE_DX, true)
	_pit(POND_DX, false)
	await wait(0.3)
	_volume()
	await _bucket()
	await _fry()
	_feed()
	await _barrel()
	_hints()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Яма 4 × 2 в полу коридора; full — с водой.
func _pit(dx: int, full: bool) -> void:
	for x in range(_bx + dx, _bx + dx + 4):
		for y in [_base, _base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX if full else 0)
		World.set_tile(x, _base + 2, IDs.T.STONE)
	for y in [_base, _base + 1]:
		World.set_tile(_bx + dx - 1, y, IDs.T.STONE)
		World.set_tile(_bx + dx + 4, y, IDs.T.STONE)


## Сколько порций воды в яме и над ней.
func _water(dx: int) -> int:
	var n: int = 0
	for x in range(_bx + dx - 1, _bx + dx + 5):
		for y in range(_base - 3, _base + 2):
			n += World.fluid_level(Vector2i(x, y))
	return n


func _give(id: int, n: int) -> void:
	player.inv.remove_id(id, player.inv.count_of(id))
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot


func _stand(dx: int) -> void:
	player.global_position = World.cell_to_world(Vector2i(_bx + dx, _row))
	player.vel = Vector2.ZERO


# ------------------------------------------------------------------ РЕЦЕПТЫ И ВОДА

func _recipes() -> void:
	var bucket: Dictionary = DB.find_recipe_for(IDs.I.BUCKET)
	var barrel: Dictionary = DB.find_recipe_for(IDs.I.RAIN_BARREL)
	var seen: Dictionary = player.inv.seen_items.duplicate()
	for id in [IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT, IDs.I.BUCKET, IDs.I.RAIN_BARREL]:
		player.inv.seen_items.erase(id)
	ok("рецепты ведра и бочки закрыты до слитков", not DB.recipe_unlocked(bucket, player) and not DB.recipe_unlocked(barrel, player))
	player.inv.mark_seen(IDs.I.COPPER_INGOT)
	ok("медный слиток открывает ведро, бочка ждёт железного", DB.recipe_unlocked(bucket, player)
			and not DB.recipe_unlocked(barrel, player))
	player.inv.mark_seen(IDs.I.IRON_INGOT)
	ok("железный слиток открывает бочку", DB.recipe_unlocked(barrel, player))
	player.inv.seen_items = seen
	ok("ведро с водой и ведро с рыбкой руками не делаются", DB.find_recipe_for(IDs.I.BUCKET_WATER).is_empty()
			and DB.find_recipe_for(IDs.I.BUCKET_FISH).is_empty() and ItemNotes.source(IDs.I.BUCKET_FISH).contains("удочкой"))


func _volume() -> void:
	var lake0: int = _water(LAKE_DX)
	ok("озеро-источник полно: 8 клеток воды", lake0 == 8 * World.FLUID_MAX, "%d порций" % lake0)
	var took: int = World.scoop_fluid(Vector2i(_bx + LAKE_DX + 1, _base), World.FLUID_MAX)
	ok("ведро забирает ровно клетку воды", took == World.FLUID_MAX and _water(LAKE_DX) == lake0 - World.FLUID_MAX,
			"взято %d, осталось %d" % [took, _water(LAKE_DX)])
	var poured: int = World.pour_fluid(Vector2i(_bx + POND_DX + 1, _base + 1), World.FLUID_MAX)
	ok("и ровно клетку выливает", poured == World.FLUID_MAX and _water(POND_DX) == World.FLUID_MAX, "%d" % _water(POND_DX))
	World.set_fluid(Vector2i(_bx + 16, _row), 3)
	ok("из лужицы ведро не набрать — и лужица цела", World.scoop_fluid(Vector2i(_bx + 16, _row), World.FLUID_MAX) == 0
			and World.fluid_level(Vector2i(_bx + 16, _row)) == 3)
	World.set_fluid(Vector2i(_bx + 16, _row), 0)
	ok("в камень воду не вылить", World.pour_fluid(Vector2i(_bx + POND_DX, _base + 2), World.FLUID_MAX) == 0)


# ------------------------------------------------------------------ ВЕДРО

func _bucket() -> void:
	_stand(LAKE_DX - 1)
	_give(IDs.I.BUCKET, 6)
	var water_cell: Vector2i = Vector2i(_bx + LAKE_DX, _base)
	ok("пустое ведро достаёт до воды, до суши — нет", player.can_bucket_at(water_cell)
			and not player.can_bucket_at(Vector2i(_bx + LAKE_DX - 1, _row - 1)))
	aim(World.cell_to_world(water_cell))
	await wait(0.3)
	ok("подсказка с пустым ведром — зачерпнуть", String(UI.hud.hint_text) == HUD.HINT_BUCKET_SCOOP, "«%s»" % UI.hud.hint_text)
	var lake0: int = _water(LAKE_DX)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("ПКМ пустым ведром по воде — ведро воды в рюкзаке, в озере на клетку меньше",
			player.inv.count_of(IDs.I.BUCKET_WATER) == 1 and player.inv.count_of(IDs.I.BUCKET) == 5
			and _water(LAKE_DX) == lake0 - World.FLUID_MAX and note_has("Ведро полное"),
			"вёдер воды %d, воды %d → %d" % [player.inv.count_of(IDs.I.BUCKET_WATER), lake0, _water(LAKE_DX)])
	player.inv.selected = slot_of(IDs.I.BUCKET)
	player._use_bucket(Vector2i(_bx + LAKE_DX - 1, _row), IDs.I.BUCKET)
	ok("по суше пустым ведром — подсказка, что черпают воду", note_has("черпают воду"))
	var dry: int = player.inv.count_of(IDs.I.BUCKET_WATER)
	player.inv.selected = slot_of(IDs.I.BUCKET)
	player._use_bucket(Vector2i(_bx + POND_DX, _base), IDs.I.BUCKET_WATER)
	ok("без ведра воды в лапе вода из ничего не льётся", player.inv.count_of(IDs.I.BUCKET_WATER) == dry
			and _water(POND_DX) == World.FLUID_MAX)
	# Ещё четыре ведра: всего пять с первым, плюс клетка из проверки объёма — шесть клеток.
	for k in 4:
		player.inv.selected = slot_of(IDs.I.BUCKET)
		player._use_bucket(Vector2i(_bx + LAKE_DX + k % 2, _base + 1), IDs.I.BUCKET)
	ok("пять вёдер воды набрано", player.inv.count_of(IDs.I.BUCKET_WATER) == 5 and player.inv.count_of(IDs.I.BUCKET) == 1,
			"%d, в озере %d, «%s»" % [player.inv.count_of(IDs.I.BUCKET_WATER), _water(LAKE_DX),
			String(UI.hud.notes[UI.hud.notes.size() - 1].get("text", "")) if not UI.hud.notes.is_empty() else ""])
	# Вылить в сухую яму.
	_stand(POND_DX - 1)
	player.inv.selected = slot_of(IDs.I.BUCKET_WATER)
	var pit_cell: Vector2i = Vector2i(_bx + POND_DX, _base)
	aim(World.cell_to_world(pit_cell))
	await wait(0.3)
	ok("подсказка с полным ведром — вылить", String(UI.hud.hint_text) == HUD.HINT_BUCKET_POUR, "«%s»" % UI.hud.hint_text)
	var pond0: int = _water(POND_DX)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("ПКМ полным ведром — вода в яме, ведро снова пустое", _water(POND_DX) == pond0 + World.FLUID_MAX
			and player.inv.count_of(IDs.I.BUCKET_WATER) == 4 and player.inv.count_of(IDs.I.BUCKET) == 2,
			"воды %d → %d" % [pond0, _water(POND_DX)])
	for k in 4:
		player.inv.selected = slot_of(IDs.I.BUCKET_WATER)
		player._use_bucket(pit_cell + Vector2i(k % 2, 0), IDs.I.BUCKET_WATER)
	await wait(2.0)
	var pond: Dictionary = Fishery.body_at(Vector2i(_bx + POND_DX + 1, _base + 1))
	ok("шесть клеток воды в яме — это пруд: рыбе хватит места на троих", _water(POND_DX) == 6 * World.FLUID_MAX
			and not pond.is_empty() and int(pond["cells"]) >= Balance.POND_MIN_CELLS and int(pond["cap"]) == 3
			and int(pond["wild"]) == -1 and Fishery.count(pond) == 0, "порций %d, %s" % [_water(POND_DX), str(pond)])
	ok("вода не пропала и не прибавилась: в озере и пруду вместе столько же", _water(LAKE_DX) + _water(POND_DX) == 8 * World.FLUID_MAX,
			"%d + %d" % [_water(LAKE_DX), _water(POND_DX)])
	aim(player.global_position + Vector2(0.0, -60.0))


# ------------------------------------------------------------------ МАЛЬКИ

func _fry() -> void:
	# Озеро-источник: две клетки воды осталось — доливаем до полного и заселяем.
	_pit(LAKE_DX, true)
	await wait(0.3)
	var lake: Dictionary = Fishery.body_at(Vector2i(_bx + LAKE_DX, _base))
	lake["fish"] = 4.0
	var rod: WorkRod = _place("Rod", LAKE_DX - 1) as WorkRod
	rod._look()
	_stand(LAKE_DX - 2)
	_give(IDs.I.BUCKET_WATER, 4)
	Game.fish_in_scenario = true
	var f0: int = Profile.read_fish()
	var caught: int = 0
	for k in 3:
		rod.interact(player)
		rod._cast_t = 0.05
		await wait_until(func() -> bool: return rod.cast == WorkRod.Cast.BITE, 2.0)
		player.inv.selected = slot_of(IDs.I.BUCKET_WATER)
		rod.interact(player)
		caught += 1
	ok("с ведром воды в лапах пойманная рыбка попадает в ведро, а не в кошелёк", player.inv.count_of(IDs.I.BUCKET_FISH) == 3
			and player.inv.count_of(IDs.I.BUCKET_WATER) == 1 and Profile.read_fish() == f0 and Fishery.count(lake) == 1
			and note_has("в ведре с водой"), "вёдер с рыбкой %d, рыбок %d → %d" % [player.inv.count_of(IDs.I.BUCKET_FISH), f0, Profile.read_fish()])
	# Выпустить в пруд.
	_stand(POND_DX - 1)
	var pond_cell: Vector2i = Vector2i(_bx + POND_DX, _base)
	var pond_water: Vector2i = Vector2i(_bx + POND_DX + 1, _base + 1)
	player.inv.selected = slot_of(IDs.I.BUCKET_FISH)
	aim(World.cell_to_world(pond_cell))
	await wait(0.3)
	ok("подсказка с рыбкой в ведре — выпустить в пруд", String(UI.hud.hint_text) == HUD.HINT_BUCKET_FISH, "«%s»" % UI.hud.hint_text)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	# Запись пустого пруда не хранится (заводится заново) — берём её после выпуска.
	var pond: Dictionary = Fishery.body_at(pond_water)
	ok("ПКМ по пруду — рыбка выпущена, ведро пустое, сказано, сколько в пруду", Fishery.count(pond) == 1
			and player.inv.count_of(IDs.I.BUCKET_FISH) == 2 and note_has("Рыбка выпущена: рыбы 1 из"),
			"рыб %d" % Fishery.count(pond))
	player.inv.selected = slot_of(IDs.I.BUCKET_FISH)
	player._use_bucket(pond_cell, IDs.I.BUCKET_FISH)
	ok("две рыбки — и пруд растёт сам", Fishery.count(pond) == 2
			and Fishery.growth(float(pond["fish"]), int(pond["cap"]), Balance.DAY_LENGTH) > 0.5,
			"%.2f за смену" % Fishery.growth(float(pond["fish"]), int(pond["cap"]), Balance.DAY_LENGTH))
	await wait(1.5)
	pond = Fishery.body_at(pond_water)
	var cap: int = int(pond["cap"])
	pond["fish"] = float(cap)
	player.inv.selected = slot_of(IDs.I.BUCKET_FISH)
	player._use_bucket(pond_cell, IDs.I.BUCKET_FISH)
	ok("полный пруд рыбку не берёт — она остаётся в ведре", Fishery.count(pond) == cap and player.inv.count_of(IDs.I.BUCKET_FISH) == 1
			and note_has("уже тесно"), "рыб %d из %d" % [Fishery.count(pond), cap])
	# Мимо пруда: рыбка — в кошелёк, вода — на землю.
	_stand(16)
	var f1: int = Profile.read_fish()
	player.inv.selected = slot_of(IDs.I.BUCKET_FISH)
	player._use_bucket(Vector2i(_bx + 17, _row), IDs.I.BUCKET_FISH)
	ok("выпустил мимо пруда — рыбка в кошельке, ведро пустое", Profile.read_fish() == f1 + 1 and player.inv.count_of(IDs.I.BUCKET_FISH) == 0
			and note_has("Пруда тут нет"), "рыбок %d → %d" % [f1, Profile.read_fish()])
	Game.fish_in_scenario = false
	World.set_fluid(Vector2i(_bx + 17, _row), 0)
	pond["fish"] = 2.0
	aim(player.global_position + Vector2(0.0, -60.0))


# ------------------------------------------------------------------ КОРМ

func _feed() -> void:
	var rod: WorkRod = _place("Rod", POND_DX - 1) as WorkRod
	rod._look()
	_stand(POND_DX - 2)
	_give(IDs.I.APPLE, 2)
	ok("плод в лапе у удочки — подсказка «покормить»", rod.logic_hint().begins_with("[E] — покормить рыбу"), rod.logic_hint())
	rod.interact(player)
	var pond: Dictionary = rod.body()
	ok("E с плодом кормит рыбу: плод потрачен, удочка не закинута", player.inv.count_of(IDs.I.APPLE) == 1
			and float(pond["fed"]) == Balance.POND_FEED_TIME and rod.fed and rod.cast == WorkRod.Cast.IDLE
			and note_has("рыбе: день она растёт вдвое"), "корм %.0f с" % float(pond["fed"]))
	rod.interact(player)
	ok("сытую рыбу второй раз не кормят — плод цел", player.inv.count_of(IDs.I.APPLE) == 1 and note_has("Рыба сыта")
			and rod.logic_hint().begins_with("Рыба сыта"), rod.logic_hint())
	var before: float = float(pond["fish"])
	var plain: float = Fishery.growth(before, int(pond["cap"]), 30.0)
	Fishery.tick(30.0)
	ok("подкормленный пруд растёт вдвое быстрее", absf(float(pond["fish"]) - before - plain * 2.0) < 0.001,
			"%.3f против %.3f" % [float(pond["fish"]) - before, plain])
	var twin: WorkRod = MachineBase.create("Rod") as WorkRod
	twin.apply_net_state(rod.net_state())
	ok("клиент видит, что рыба подкормлена", twin.fed and twin.fish_cap == rod.fish_cap)
	twin.free()
	player.inv.remove_id(IDs.I.APPLE, 1)


# ------------------------------------------------------------------ БОЧКА

func _barrel() -> void:
	clear_cells(Vector2i(_bx + 15, _row - Balance.BARREL_SKY_CELLS - 1), Vector2i(_bx + 15, _row - 1))
	var barrel: RainBarrel = _place("Barrel", 15) as RainBarrel
	await wait(0.3)
	ok("бочка под открытым небом пуста и копит дождь", barrel.sky and barrel.buckets() == 0
			and barrel.logic_hint().begins_with("Бочка копит дождь"), barrel.logic_hint())
	ok("дождь по краям: в Снегу вдвое, в Адском краю — ничего", RainBarrel.rate(Biomes.SNOW) == RainBarrel.rate(Biomes.MEADOW) * 2.0
			and RainBarrel.rate(Biomes.HELL) == 0.0 and RainBarrel.rate(Biomes.MEADOW) == Balance.BARREL_PER_SHIFT)
	barrel._process(Game.cycle_seconds() * 1.25 / maxf(0.01, RainBarrel.rate(World.biome)))
	ok("за день с небольшим — ведро воды", barrel.buckets() == 1 and barrel.logic_hint() == "[E] — набрать ведро: воды 1 из %d" % Balance.BARREL_CAP,
			"%.2f «%s»" % [barrel.water, barrel.logic_hint()])
	barrel._process(Game.cycle_seconds() * 50.0)
	ok("бочка не переполняется", barrel.buckets() == Balance.BARREL_CAP, "%.2f" % barrel.water)
	_stand(14)
	player.inv.remove_id(IDs.I.BUCKET, player.inv.count_of(IDs.I.BUCKET))
	player.inv.remove_id(IDs.I.BUCKET_WATER, player.inv.count_of(IDs.I.BUCKET_WATER))
	barrel.interact(player)
	ok("без пустого ведра воду не набрать", barrel.buckets() == Balance.BARREL_CAP and note_has("Нужно пустое ведро"))
	_give(IDs.I.BUCKET, 1)
	# Ведро в лапе, курсор в стороне (на телефоне так всегда): плашка — о бочке, а не «ПКМ по воде».
	aim(player.global_position + Vector2(0.0, -60.0))
	await wait(0.3)
	var by_hand: String = String(UI.hud.hint_text)
	ok("пустое ведро в лапе у бочки — плашка зовёт набрать из неё", player.inv.selected_stack().id == IDs.I.BUCKET
			and by_hand.contains("[E] — набрать ведро"), "«%s»" % by_hand)
	select_empty_slot()
	aim(barrel.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
	ok("E у бочки с пустым ведром в рюкзаке — ведро воды", String(tg.get("kind", "")) == Player.ET_LOGIC
			and player.inv.count_of(IDs.I.BUCKET_WATER) == 1 and player.inv.count_of(IDs.I.BUCKET) == 0
			and barrel.buckets() == Balance.BARREL_CAP - 1 and note_has("Ведро воды набрано"),
			"цель %s, в бочке %d" % [String(tg.get("kind", "")), barrel.buckets()])
	# Крыша над бочкой: дождь не попадает.
	World.set_tile(_bx + 15, _row - 4, IDs.T.STONE)
	barrel._sky_t = 0.0
	barrel.water = 0.0
	await wait(0.3)
	barrel._process(Game.cycle_seconds() * 3.0)
	ok("под крышей бочка пуста и говорит почему", not barrel.sky and barrel.buckets() == 0
			and barrel.logic_hint() == "Бочке нужно открытое небо" and barrel.status_line().contains("открытое небо"), barrel.logic_hint())
	World.set_tile(_bx + 15, _row - 4, IDs.T.AIR)
	barrel.water = 2.6
	barrel.sky = true
	var twin: RainBarrel = MachineBase.create("Barrel") as RainBarrel
	var used: int = twin.apply_net_state(barrel.net_state())
	ok("запись сети бочки: вёдра и небо", used == barrel.net_state().size() and twin.buckets() == 2 and twin.sky)
	twin.free()
	var copy: RainBarrel = MachineBase.create("Barrel") as RainBarrel
	copy.load_state(barrel.save_state())
	ok("сохранение помнит воду в бочке", is_equal_approx(copy.water, 2.6))
	copy.free()
	aim(player.global_position + Vector2(0.0, -60.0))


# ------------------------------------------------------------------ ПОДСКАЗКИ

func _hints() -> void:
	var worst: Array[String] = []
	var probe: RainBarrel = MachineBase.create("Barrel") as RainBarrel
	worst.append(probe.logic_hint())
	probe.water = float(Balance.BARREL_CAP)
	worst.append(probe.logic_hint())
	probe.sky = false
	worst.append(probe.logic_hint())
	probe.free()
	worst.append("[E] — покормить рыбу: вырастет быстрее")
	worst.append("Рыба сыта: растёт вдвое быстрее")
	var cut: Array[String] = []
	for h in worst:
		var full: String = h + " · [X] — забрать"
		if UI.hud._fit_text(full, UI.FONT["body"], 584.0) != full:
			cut.append(full)
	for h in [HUD.HINT_BUCKET_SCOOP, HUD.HINT_BUCKET_POUR, HUD.HINT_BUCKET_FISH]:
		if UI.hud._fit_text(h, UI.FONT["body"], 584.0) != h:
			cut.append(h)
	ok("подсказки пруда (%d) влезают в плашку ПК целиком" % (worst.size() + 3), cut.is_empty(), " | ".join(cut))
	var touch_ok: bool = true
	for h in [HUD.HINT_BUCKET_SCOOP, HUD.HINT_BUCKET_POUR, HUD.HINT_BUCKET_FISH]:
		var t: String = String(HUD.TOUCH_HINTS.get(h, ""))
		if t == "" or t.contains("ПКМ"):
			touch_ok = false
	ok("на телефоне подсказки ведра — про тап, а не про ПКМ", touch_ok)
	for id in [IDs.I.BUCKET, IDs.I.BUCKET_WATER, IDs.I.BUCKET_FISH, IDs.I.RAIN_BARREL]:
		if ItemNotes.about(int(id)) == "":
			touch_ok = false
	ok("у ведра, воды, рыбки и бочки есть описание", touch_ok)


func _cleanup() -> void:
	for dx in [LAKE_DX - 1, POND_DX - 1, 15]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			remove_machine(Vector2i(_bx + dx, _row))
	for dx in [LAKE_DX, POND_DX]:
		for x in range(_bx + dx, _bx + dx + 4):
			for y in [_base - 1, _base, _base + 1]:
				World.set_fluid(Vector2i(x, y), 0)
	for id in [IDs.I.BUCKET, IDs.I.BUCKET_WATER, IDs.I.BUCKET_FISH]:
		player.inv.remove_id(int(id), player.inv.count_of(int(id)))
	Game.waters_key = ""
	Game.waters = []
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
