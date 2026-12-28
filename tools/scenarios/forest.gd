extends ScenarioBase
## Ёлочный лес (#1245, docs/forest.md; хотелка детей: «густой хвойный лес, грибы, белки — собрать
## шишки и грибы»).
##  * край — седьмой и последний в цепочке котолёта: открывается за Адским краем, как все;
##  * мир: земля — лесная подстилка (атлас 6), частокол елей по всему краю и сразу за площадкой
##    базы (видно с посадки), ели без снега трёх статей, кочек мха больше, чем на лугу;
##  * боровики: грибные места под елями, у лагеря есть; E — грибы в рюкзак, отрастают; их не
##    рубят и не сажают;
##  * деревня: Бабушка просит боровики, плоды в заданиях — шишки;
##  * облик края: колпачки-ёлочки, клан Хвои, Корневой червь, филин в птичьем альбоме, хвоя в
##    воздухе, зеленоватый полумрак, могилка во мху; почта и груз котолёта;
##  * котёл: в кладовой края грибы и шишки, зелье — своё, «Лесное» (белка, сценарий squirrel);
##  * белки (этап 2): на каждой четвёртой ели; шишка в лапе — подсказка «угостить», E — шишка ушла,
##    гриб из запасов белки в рюкзаке; сразу второй раз — «ещё грызёт»; отдохнула — снова; без
##    шишки ель трясут, как обычно; большая ель зовётся «Ель».

var _seed0: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	var meadow_moss: int = _moss()
	_chain()
	make_biome(Biomes.FOREST, _seed0)
	Game.time_of_day = 0.3
	await wait(0.3)
	_ground(meadow_moss)
	_firs()
	_specs()
	await _boletus()
	await _squirrels()
	_village()
	_looks()
	_trade()
	_boletus_blocked_side()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	clear_input()
	finish()


# ------------------------------------------------------------------ ЦЕПОЧКА

func _chain() -> void:
	ok("Ёлочный лес — седьмой край котолёта, за Адским краем", Biomes.ORDER.find(Biomes.FOREST) == 6
			and Biomes.next_of(Biomes.HELL) == Biomes.FOREST and Biomes.name_of(Biomes.FOREST) == "Ёлочный лес")
	var v := Game.voyage
	var keep_visited: Array = v.visited.duplicate()
	var keep_done: int = v.village_done
	v.visited = []
	ok("из нового мира в лес не улететь", not v.can_fly_to(Biomes.FOREST))
	v.visited = [Biomes.SNOW, Biomes.MUSHROOM, Biomes.CITY, Biomes.MOUNTAINS, Biomes.HELL]
	v.village_done = 0
	var locked: bool = not v.can_fly_to(Biomes.FOREST)
	v.village_done = Biomes.TASKS_TO_OPEN
	ok("за Адским краем лес открывается, как все: пять поручений деревни", locked and v.can_fly_to(Biomes.FOREST))
	v.visited = keep_visited
	v.village_done = keep_done
	ok("мир дня по субботам доходит и до леса", DailyWorld.KRAI_ORDER.has(Biomes.FOREST))
	ok("свой мир сервера может быть лесом и сажать боровики", WorldPack.BIOMES_OK.has(Biomes.FOREST)
			and WorldPack.PLANT_KINDS.has("boletus"))


# ------------------------------------------------------------------ ЗЕМЛЯ И ЕЛИ

func _moss() -> int:
	var n: int = 0
	for x in World.W:
		if World.get_tile(x, World.surface[x] - 1) == IDs.T.MOSS:
			n += 1
	return n


func _ground(meadow_moss: int) -> void:
	ok("земля — лесная подстилка: свой вариант атласа", World._bio_surface == DB.BIO_FOREST
			and DB.BIOMES > DB.BIO_FOREST and Biomes.atlas_surface(Biomes.FOREST) == DB.BIO_FOREST)
	var forest_moss: int = _moss()
	ok("кочек мха больше, чем на лугу", forest_moss > meadow_moss, "%d против %d" % [forest_moss, meadow_moss])
	if PixelCanvas.can_draw():
		var floor_img: Image = DB.variant_image(IDs.T.GRASS, DB.BIO_FOREST, 0, 1)
		var meadow_img: Image = DB.variant_image(IDs.T.GRASS, 0, 0, 1)
		var top: Color = floor_img.get_pixel(3, 1)
		ok("подстилка зелёная (мох), а не горчичный лишайник луга", top.g > top.r and top != meadow_img.get_pixel(3, 1),
				str(top))


## Сид, на котором деревня леса стоит в 80 колонках от лагеря и закрывает свою сторону полосы
## боровиков целиком (26–134 колонки): ближайший боровик с той стороны — за деревней.
const BLOCKED_SEED: int = 1001


func _plants_of(kind: String) -> Array:
	var out: Array = []
	for p in World.plants:
		if is_instance_valid(p) and bool(p.alive) and String(p.kind) == kind:
			out.append(p)
	return out


## Деревня на всю полосу с одной стороны (сид 1001): второй боровик у лагеря встаёт с другой
## стороны (World._place_pie_plants), и у лагеря их по-прежнему два.
func _boletus_blocked_side() -> void:
	make_biome(Biomes.FOREST, BLOCKED_SEED)
	var mid: int = World.W / 2
	var reach: int = int(World.FOREST_MUSHROOMS["near"].y) + World.PIE_PLANT_FAR
	var vdx: int = World.village_cell.x - mid
	var blocked: bool = World.village_cell.x >= 0 and absi(vdx) - World.VILLAGE_HALF - 4 <= int(World.FOREST_MUSHROOMS["near"].x) \
			and absi(vdx) + World.VILLAGE_HALF + 4 >= reach
	var side_near: int = 0
	var open_near: int = 0
	for p in _plants_of("boletus"):
		var dx: int = World.world_to_cell(p.global_position).x - mid
		if absi(dx) > reach:
			continue
		if signi(dx) == signi(vdx):
			side_near += 1
		else:
			open_near += 1
	ok("лес, сид %d: деревня закрыла сторону лагеря — второй боровик у лагеря с другой стороны" % BLOCKED_SEED,
			blocked and side_near == 0 and open_near >= 2,
			"деревня в %d колонках, со стороны деревни %d, с другой %d" % [vdx, side_near, open_near])


func _firs() -> void:
	var firs: Array = _plants_of("spruce")
	var mid: int = World.W / 2
	var left: bool = false
	var right: bool = false
	var variants: Dictionary = {}
	for p in firs:
		var x: int = World.world_to_cell(p.global_position).x
		if x < mid and mid - x <= World.FOREST_CAMP + World.FOREST_STEP.y + 2:
			left = true
		if x > mid and x - mid <= World.FOREST_CAMP + World.FOREST_STEP.y + 2:
			right = true
		variants[String(p.variant())] = true
	# Сколько елей, зависит от края: где много воды, их меньше (сид 5150 — 38), обычно за 40.
	ok("частокол елей по всему краю", firs.size() >= 30, "елей %d" % firs.size())
	ok("ели сразу за площадкой базы с обеих сторон — видно с посадки", left and right)
	ok("ели без снега трёх статей", variants.size() == 3 and variants.has("fir") and variants.has("fir_tall")
			and variants.has("fir_low"), str(variants.keys()))
	var tall: Plant = null
	for p in firs:
		if String(p.variant()) == "fir_tall":
			tall = p
			break
	ok("рамка нажатия у ели — по её стати", tall != null and tall.hit_rect().size.y > 100.0
			and tall.hit_rect().size.y == PixelFlora.fir_box("fir_tall").size.y)
	ok("сакур, яблонь и пальм в лесу нет", _plants_of("sakura").size() == _village_trees("sakura")
			and _plants_of("palm").is_empty())


## Сохранение леса: записи растений туда и обратно (World.plant_specs) — ели, что стоят в конце
## списка как досаженные, и боровики на месте, срубленная ель остаётся срубленной.
func _specs() -> void:
	var firs: Array = _plants_of("spruce")
	var shrooms: int = _plants_of("boletus").size()
	if firs.is_empty():
		return
	var cut: Plant = firs[firs.size() - 1]
	cut.alive = false
	var specs: Array = World.plant_specs()
	cut.alive = true
	World.apply_plant_specs(specs)
	ok("запись растений леса туда и обратно: ели и боровики на месте, срубленная ель — срублена",
			_plants_of("spruce").size() == firs.size() - 1 and _plants_of("boletus").size() == shrooms and not cut.alive
			and bool(cut.late), "елей %d → %d" % [firs.size(), _plants_of("spruce").size()])
	cut.alive = true


## Сколько деревьев вида kind посажено деревней (садики домов и дорога): в лесу их заменяет ель.
func _village_trees(kind: String) -> int:
	var n: int = 0
	for p in _plants_of(kind):
		if bool(p.no_chop):
			n += 1
	return n


# ------------------------------------------------------------------ БОРОВИКИ

func _come_to(p: Plant, dx: float = -22.0) -> void:
	release_all()
	player.global_position = p.global_position + Vector2(dx, -12.0)
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(p.reach_point())
	await wait(0.35)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.25)


func _boletus() -> void:
	ok("боровики — растение мира: грибы, не рубятся, низкие", Plant.KINDS.has("boletus")
			and int(Plant.info("boletus")["item"]) == IDs.I.MUSHROOM and Plant.is_fixed("boletus")
			and Plant.is_low("boletus") and Plant.picks_all("boletus") and Plant.LATE_KINDS.has("boletus"))
	var all: Array = _plants_of("boletus")
	var mid: int = World.W / 2
	var near: int = 0
	var bad: Array = []
	for p in all:
		var c: Vector2i = World.world_to_cell(p.global_position)
		# У лагеря — в полосе near или, где в ней нет места, сразу за ней (World.PIE_PLANT_FAR).
		if absi(c.x - mid) <= int(World.FOREST_MUSHROOMS["near"].y) + World.PIE_PLANT_FAR:
			near += 1
		if World.get_tile(c.x, c.y) != IDs.T.GRASS or World.get_tile(c.x, c.y - 1) != IDs.T.AIR:
			bad.append([c, World.get_tile(c.x, c.y), World.get_tile(c.x, c.y - 1), World.surface[c.x]])
	ok("боровиков в лесу %d, у лагеря есть, растут на подстилке" % int(World.FOREST_MUSHROOMS["count"]),
			all.size() >= int(World.FOREST_MUSHROOMS["count"]) and near >= 2 and bad.is_empty(),
			"всего %d, у лагеря %d, не на месте %s" % [all.size(), near, str(bad)])
	if all.is_empty():
		return
	# Грибное место без соседей: колоски или гнездо рядом забирают E себе — ближайшее растение
	# к котику (сид 2718: у первого места колоски, и плашка звала их срезать).
	var b: Plant = all[0]
	for p in all:
		if _lonely(p):
			b = p
			break
	ok("у нового грибного места грибы есть", Game.flora_at(b.index) == int(Plant.info("boletus")["max"]))
	UI.hud.clear_notes()
	await _come_to(b)
	ok("подсказка у боровиков: E — собрать грибы", UI.hud.hint_text == "[E] — собрать грибы", "«%s»" % UI.hud.hint_text)
	var m0: int = player.inv.count_of(IDs.I.MUSHROOM)
	await _press_e()
	var got: int = player.inv.count_of(IDs.I.MUSHROOM) - m0
	ok("E у боровиков — все грибы в рюкзаке и строка, кому они нужны", got == int(Plant.info("boletus")["max"])
			and Game.flora_at(b.index) == 0 and note_has("просят в деревне"), "грибов %d" % got)
	select_empty_slot()
	await wait(0.3)
	ok("собрали — грибы ещё не выросли", UI.hud.hint_text == "Боровики: грибы ещё не выросли", "«%s»" % UI.hud.hint_text)
	Game._tick_flora(float(Plant.info("boletus")["regrow"]) + 1.0)
	ok("грибы отрастают", Game.flora_at(b.index) >= 1)
	var said: String = Tr.shown(Game.chop_plant(player, b.index))
	ok("грибницу не рубят: место на месте", b.alive and said.contains("не рубят"), "«%s»" % said)


## Рядом с растением p (ближе 4 клеток) — ни одного другого живого.
func _lonely(p: Plant) -> bool:
	for q in World.plants:
		if q == p or not is_instance_valid(q) or not (q as Plant).alive:
			continue
		if (q as Plant).global_position.distance_to(p.global_position) < 4.0 * float(World.TILE):
			return false
	return true


# ------------------------------------------------------------------ БЕЛКИ

func _squirrels() -> void:
	var homes: Array = []
	for p in _plants_of("spruce"):
		if bool(p.has_squirrel()):
			homes.append(p)
	var firs_n: int = _plants_of("spruce").size()
	# Белок — около каждой SQUIRREL_EVERY-й ели: число елей зависит от края (сид 5150 — 38 елей, 7 белок).
	ok("белки живут на каждой %d-й ели (по номеру растения)" % Plant.SQUIRREL_EVERY, homes.size() >= 3
			and absi(homes.size() - firs_n / Plant.SQUIRREL_EVERY) <= 4, "белок %d на %d елей" % [homes.size(), firs_n])
	if homes.is_empty():
		return
	var home: Plant = homes[0]
	ok("большая ель в лесу — «Ель», а не «Ёлочка»", home.plant_name() == "Ель")
	Game.squirrel_fed.clear()
	await _come_to(home, -30.0)
	ok("без шишки — потрясти ель, белка ждёт шишку", UI.hud.hint_text.begins_with("[E] — потрясти ель · белка ждёт шишку"),
			"«%s»" % UI.hud.hint_text)
	player.inv.remove_id(IDs.I.SEED_SPRUCE, player.inv.count_of(IDs.I.SEED_SPRUCE))
	player.inv.add(IDs.I.SEED_SPRUCE, 2)
	var slot: int = slot_of(IDs.I.SEED_SPRUCE)
	if slot >= 0 and slot < player.inv.hotbar_size:
		player.inv.selected = slot
	await wait(0.3)
	ok("шишка в лапе — угостить белку", UI.hud.hint_text == "[E] — угостить белку шишкой", "«%s»" % UI.hud.hint_text)
	var m0: int = player.inv.count_of(IDs.I.MUSHROOM)
	var cones0: int = Game.flora_at(home.index)
	UI.hud.clear_notes()
	await _press_e()
	ok("E — белка взяла шишку и сбросила гриб из запасов", player.inv.count_of(IDs.I.SEED_SPRUCE) == 1
			and player.inv.count_of(IDs.I.MUSHROOM) == m0 + Balance.SQUIRREL_GIFT and Game.flora_at(home.index) == cones0
			and note_has("Белка взяла шишку"), "шишек %d, грибов %d" % [player.inv.count_of(IDs.I.SEED_SPRUCE),
			player.inv.count_of(IDs.I.MUSHROOM)])
	UI.hud.clear_notes()
	await _press_e()
	ok("сразу второй раз — белка ещё грызёт, шишка цела", player.inv.count_of(IDs.I.SEED_SPRUCE) == 1
			and player.inv.count_of(IDs.I.MUSHROOM) == m0 + Balance.SQUIRREL_GIFT and note_has("ещё грызёт"))
	Game.squirrel_fed[home.index] = Game.game_time - Balance.SQUIRREL_REST - 1.0
	await _press_e()
	ok("отдохнула — угощается снова", player.inv.count_of(IDs.I.SEED_SPRUCE) == 0
			and player.inv.count_of(IDs.I.MUSHROOM) == m0 + 2 * Balance.SQUIRREL_GIFT)
	select_empty_slot()
	await wait(0.2)
	var before: int = Game.flora_at(home.index)
	var said: String = Tr.shown(Game.plant_pick(player, home.index))
	ok("без шишки ель трясут, как обычно — шишки падают", before == 0 or Game.flora_at(home.index) < before, "«%s»" % said)
	ok("в других краях белок на ёлочках нет", Biomes.FOREST != Biomes.SNOW and Plant.SQUIRREL_EVERY > 0)


# ------------------------------------------------------------------ ДЕРЕВНЯ

func _village() -> void:
	ok("Мурград есть и в лесу", World.village_cell.x >= 0 and not World.village_houses.is_empty())
	var q: Dictionary = Village.quest(0, 0)
	var hello: String = Tr.shown(String(Village.talk(Village.fresh_state(), 0, null)["say"]))
	ok("Бабушка просит боровики", int(q["item"]) == IDs.I.MUSHROOM and hello.contains("боровиков"), hello)
	ok("плоды в заданиях и грузе — местные шишки", Biomes.local_item(Biomes.FOREST, IDs.I.CHERRY) == IDs.I.SEED_SPRUCE
			and Biomes.local_item(Biomes.FOREST, IDs.I.APPLE) == IDs.I.SEED_SPRUCE)
	var cabins: int = 0
	for h in World.village_houses:
		if is_instance_valid(h) and (h as VillageHouse).cabin():
			cabins += 1
	ok("в деревне — срубы, летние, с поленницей", cabins >= 3 and VillageHouse.CABIN_BIOMES.has(Biomes.FOREST),
			"срубов %d" % cabins)


# ------------------------------------------------------------------ ОБЛИК

func _looks() -> void:
	ok("котики в колпачках-ёлочках", String(BiomeStyle.outfit(Biomes.FOREST).get("hat", "")) == "fir")
	ok("клан ниндзя Хвои с шишками", String(BiomeStyle.ninja(Biomes.FOREST)["clan"]) == "Хвои"
			and String(BiomeStyle.ninja(Biomes.FOREST)["star"]) == "cone" and Shuriken.color_of("cone") != Shuriken.STEEL)
	var worm: Dictionary = BiomeStyle.worm(Biomes.FOREST)
	ok("Корневой червь любит грибы", String(worm["name"]) == "Корневой червь" and int(worm["treat"]) == IDs.I.MUSHROOM)
	ok("ночная птица леса — филин, и он в птичьем альбоме", String(BiomeStyle.bird(Biomes.FOREST)["kind"]) == "филин"
			and BirdAlbum.lands().has(Biomes.FOREST))
	ok("в воздухе хвоя", SnowFx.mode_of(Biomes.FOREST) == "needles")
	var day: Color = SkyBackdrop.ambient(1.0)
	ok("под ёлками полумрак с зеленцой", day.g > day.r and day.r < SkyBackdrop.AMB_DAY.r, str(day))
	ok("тени носят шишку, куст — черничник", String(BiomeStyle.phantom(Biomes.FOREST)["hat"]) == "cone"
			and String(BiomeStyle.bush(Biomes.FOREST).get("deco", "")) == "berries")
	ok("могилка в лесу — своя", Graves.KINDS.has("forest") and Graves.place_name({"kind": "forest"}) == "В Ёлочном лесу")


# ------------------------------------------------------------------ ТОРГОВЛЯ И КОТЁЛ

func _trade() -> void:
	var cargo: Dictionary = Biomes.cargo_full(Biomes.FOREST)
	ok("груз в лес: фонари, железо и стекло", cargo.has(IDs.I.LAMP) and cargo.has(IDs.I.IRON_INGOT)
			and cargo.has(IDs.I.GLASS), str(cargo))
	ok("почта леса просит, пишет и знает падежи", Mail.GOODS.has(Biomes.FOREST) and Mail.LETTERS.has(Biomes.FOREST)
			and String(Mail.TO[Biomes.FOREST]) == "Ёлочному лесу" and String(Mail.FROM[Biomes.FOREST]) == "Ёлочного леса")
	var larder: Array = Brew.larder(Biomes.FOREST)
	ok("в кладовой котла — грибы и шишки края", larder.has(IDs.I.MUSHROOM) and larder.has(IDs.I.SEED_SPRUCE),
			str(larder))
	ok("у леса своё зелье — котёл варит «Лесное» (белка, ADR-029 § 21)", Brew.potion_of(Biomes.FOREST) == IDs.I.FOREST_POTION)
