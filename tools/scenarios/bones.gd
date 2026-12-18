extends ScenarioBase
## Костяной край (#1263, docs/bones.md; хотелка детей: «древние кости, пещеры, руины — найти
## древний скелет»).
##  * край — восьмой и последний в цепочке котолёта: открывается за Ёлочным лесом, как все;
##  * мир: сухая земля — свой вариант атласа, поверхность уступами по три клетки, под травой —
##    песчаник, кочек мха нет; окаменелые кости в обрывах и пещерах, часть видна прямо в обрывах
##    уступов; копнул окаменелость — выпала кость;
##  * деревня: Бабушка просит шесть костей; плоды — кокосы пальм;
##  * облик: респираторы и очки, клан Ветра, Костяной червь любит кости, гриф в птичьем
##    альбоме, песок по ветру, могилка; груз и почта.

var _seed0: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	_chain()
	make_biome(Biomes.BONES, _seed0)
	Game.time_of_day = 0.3
	await wait(0.3)
	_ground()
	_fossils()
	await _dig()
	_village()
	_looks()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	clear_input()
	finish()


# ------------------------------------------------------------------ ЦЕПОЧКА

func _chain() -> void:
	ok("Костяной край — восьмой и последний край котолёта", Biomes.ORDER.size() == 8
			and Biomes.ORDER[7] == Biomes.BONES and Biomes.next_of(Biomes.FOREST) == Biomes.BONES
			and Biomes.next_of(Biomes.BONES) == "" and Biomes.name_of(Biomes.BONES) == "Костяной край")
	var v := Game.voyage
	var keep_visited: Array = v.visited.duplicate()
	var keep_done: int = v.village_done
	v.visited = [Biomes.SNOW, Biomes.MUSHROOM, Biomes.CITY, Biomes.MOUNTAINS, Biomes.HELL]
	v.village_done = Biomes.TASKS_TO_OPEN
	var not_yet: bool = not v.can_fly_to(Biomes.BONES)
	v.visited.append(Biomes.FOREST)
	v.village_done = 0
	var locked: bool = not v.can_fly_to(Biomes.BONES)
	v.village_done = Biomes.TASKS_TO_OPEN
	ok("за Ёлочным лесом Костяной край открывается пятью поручениями, раньше — нет", not_yet and locked
			and v.can_fly_to(Biomes.BONES))
	v.visited = keep_visited
	v.village_done = keep_done
	ok("мир дня по субботам доходит и до него; свой мир сервера может быть им",
			DailyWorld.KRAI_ORDER[-1] == Biomes.BONES and WorldPack.BIOMES_OK.has(Biomes.BONES))


# ------------------------------------------------------------------ ЗЕМЛЯ

func _ground() -> void:
	ok("сухая земля — свой вариант атласа", World._bio_surface == DB.BIO_BONES and DB.BIOMES > DB.BIO_BONES
			and Biomes.atlas_surface(Biomes.BONES) == DB.BIO_BONES)
	var steps: int = 0
	var flat_or_step: int = 0
	var sand: int = 0
	var cols: int = 0
	var moss: int = 0
	for x in range(8, World.W - 9):
		var d: int = absi(World.surface[x + 1] - World.surface[x])
		if d == 3:
			steps += 1
		if d == 0 or d == 3:
			flat_or_step += 1
		cols += 1
		var top: int = World.surface[x]
		if World.get_tile(x, top) == IDs.T.GRASS:
			var band: int = 0
			for y in range(top + 1, top + 7):
				if World.get_tile(x, y) == IDs.T.SANDSTONE or World.get_tile(x, y) == IDs.T.FOSSIL:
					band += 1
			if band >= 4:
				sand += 1
		if World.get_tile(x, top - 1) == IDs.T.MOSS:
			moss += 1
	ok("поверхность уступами по три клетки: ступенек много, почти везде ровно или уступ",
			steps >= 20 and float(flat_or_step) / float(cols) > 0.85, "уступов %d, ровно или уступ %d из %d" % [steps,
			flat_or_step, cols])
	ok("под травой — песчаник пластами", sand > cols / 2, "%d из %d столбцов" % [sand, cols])
	ok("кочек мха в сухом краю нет", moss == 0, "кочек %d" % moss)
	if PixelCanvas.can_draw():
		var ground: Image = DB.variant_image(IDs.T.GRASS, DB.BIO_BONES, 0, 1)
		var meadow: Image = DB.variant_image(IDs.T.GRASS, 0, 0, 1)
		ok("сухая земля рисуется своей, а не травой луга", ground.get_pixel(3, 8) != meadow.get_pixel(3, 8))


# ------------------------------------------------------------------ КОСТИ

func _fossils() -> void:
	ok("окаменелая кость — блок, с него падает кость", DB.tile_drop(IDs.T.FOSSIL) == IDs.I.BONE
			and DB.item_name(IDs.I.BONE) == "Кость" and DB.tile_name(IDs.T.FOSSIL) == "Окаменелая кость"
			and DB.item_place(IDs.I.BONE) == "" and DB.item_food(IDs.I.BONE) <= 0.0)
	var total: int = 0
	var cliff: int = 0
	for x in range(1, World.W - 1):
		for y in range(World.surface[x], mini(World.H - 4, World.surface[x] + 40)):
			if World.get_tile(x, y) != IDs.T.FOSSIL:
				continue
			total += 1
			if (World.get_tile(x - 1, y) == IDs.T.AIR and y < World.surface[x - 1]) \
					or (World.get_tile(x + 1, y) == IDs.T.AIR and y < World.surface[x + 1]):
				cliff += 1
	ok("костей в краю много, часть видна прямо в обрывах уступов", total >= 150 and cliff >= 5,
			"костей %d, в обрывах %d" % [total, cliff])
	var meadow_free: bool = true
	ok("у кости есть «что это» и где её взять", ItemNotes.about(IDs.I.BONE) != ""
			and " ".join(ItemNotes.howto(IDs.I.BONE)).contains("обрыв") and meadow_free)


func _dig() -> void:
	# Окаменелость прямо у лап: копнул — кость.
	var c: Vector2i = World.world_to_cell(player.global_position) + Vector2i(1, 0)
	World.set_tile(c.x, c.y, IDs.T.FOSSIL)
	await wait(0.1)
	var b0: int = player.inv.count_of(IDs.I.BONE)
	select_empty_slot()
	aim(World.cell_to_world(c))
	press_mouse(MOUSE_BUTTON_LEFT)
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(c) != IDs.T.FOSSIL, 8.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BONE) > b0, 4.0)
	ok("копнул окаменелость — кость в рюкзаке", broke and got, "костей %d" % player.inv.count_of(IDs.I.BONE))


# ------------------------------------------------------------------ ДЕРЕВНЯ И ОБЛИК

func _village() -> void:
	ok("Мурград есть и здесь", World.village_cell.x >= 0 and not World.village_houses.is_empty())
	var q: Dictionary = Village.quest(0, 0)
	var hello: String = Tr.shown(String(Village.talk(Village.fresh_state(), 0, null)["say"]))
	ok("Бабушка просит шесть костей — сложить скелет", int(q["item"]) == IDs.I.BONE and int(q["need"]) == 6
			and hello.contains("скелет"), hello)
	ok("за шесть костей Бабушка даёт четыре фонаря", Village.reward(0, 0) == {"item": IDs.I.LAMP, "count": 4})
	ok("плоды в заданиях и грузе — кокосы пальм", Biomes.local_item(Biomes.BONES, IDs.I.CHERRY) == IDs.I.COCONUT
			and Biomes.tree_swap(Biomes.BONES) == "palm")


func _looks() -> void:
	var o: Dictionary = BiomeStyle.outfit(Biomes.BONES)
	ok("котики в респираторах и очках от песка", String(o.get("face", "")) == "respirator"
			and String(o.get("eyes", "")) == "goggles")
	ok("клан ниндзя Ветра с песчаными звёздочками — не клан Барханов задуманных Дюн",
			String(BiomeStyle.ninja(Biomes.BONES)["clan"]) == "Ветра"
			and String(BiomeStyle.ninja(Biomes.BONES)["star"]) == "sand"
			and BiomeStyle.ninja(Biomes.BONES)["clan"] != BiomeStyle.ninja(BiomeStyle.DESERT)["clan"])
	var worm: Dictionary = BiomeStyle.worm(Biomes.BONES)
	ok("Костяной червь грызёт песчаник и любит кости", String(worm["name"]) == "Костяной червь"
			and int(worm["treat"]) == IDs.I.BONE and (worm.get("digs", []) as Array).has(IDs.T.SANDSTONE))
	ok("гриф — в птичьем альбоме", String(BiomeStyle.bird(Biomes.BONES)["kind"]) == "гриф"
			and BirdAlbum.lands().has(Biomes.BONES))
	ok("ветер несёт песок", SnowFx.mode_of(Biomes.BONES) == "dust")
	ok("могилка в Костяном краю — своя", Graves.KINDS.has("bones")
			and Graves.place_name({"kind": "bones"}) == "В Костяном краю")
	ok("почта края просит, пишет и знает падежи", Mail.GOODS.has(Biomes.BONES) and Mail.LETTERS.has(Biomes.BONES)
			and String(Mail.TO[Biomes.BONES]) == "Костяному краю" and String(Mail.FROM[Biomes.BONES]) == "Костяного края")
	var cargo: Dictionary = Biomes.cargo_full(Biomes.BONES)
	ok("груз в Костяной край: брёвна, фонари, еда", cargo.has(IDs.I.LOG) and cargo.has(IDs.I.LAMP)
			and cargo.has(IDs.I.APPLE), str(cargo))
