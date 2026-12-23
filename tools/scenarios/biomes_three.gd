extends ScenarioBase
## Три новых края котолёта (docs/rocket.md): Горы, Адский край, Город котиков с пекарней.
##  * Горы — круче Мурграда (разброс высоты больше), на вершинах голая скала, ёлочки,
##    железа больше; первое задание Бабушки — железо для кузни;
##  * Адский край — моря из лавы, воды нет, лавы в глубине больше, земля красная
##    (атлас 2), над поверхностью искры; кочек лишайника нет; огненные грибы;
##  * Город — ровный, домиков втрое больше, есть пекарня с вывеской; печь: мука, яйцо, вишни
##    и уголь — вишнёвый пирог; без припасов — подсказка; первое задание — испечь пироги.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	var base: Dictionary = _stats()
	make_biome(Biomes.MOUNTAINS, _seed0)
	await wait(0.2)
	var m: Dictionary = _stats()
	ok("Горы круче Мурграда: разброс высоты больше в 1,6 раза", float(m["spread"]) > float(base["spread"]) * 1.6,
			"%.1f против %.1f" % [m["spread"], base["spread"]])
	ok("на вершинах — голая скала", int(m["rock_tops"]) >= 3, "%d столбцов" % m["rock_tops"])
	ok("железной руды больше, чем в Мурграде", int(m["iron"]) > int(base["iron"]) * 1.2,
			"%d против %d" % [m["iron"], base["iron"]])
	ok("в Горах ёлочки", int(m["spruce"]) > 0 and int(m["sakura"]) == 0)
	ok("Мурград есть и в Горах — в долине, если ровного места нет", World.village_cell.x >= 0
			and World.village_houses.size() == int(base["houses"]),
			"деревня %s, домиков %d" % [World.village_cell, World.village_houses.size()])
	ok("Бабушка просит железо для кузни", int(Village.quest(0, 0)["item"]) == IDs.I.IRON_ORE)
	_mountain_route()
	make_biome(Biomes.HELL, _seed0)
	await wait(0.2)
	var h: Dictionary = _stats()
	ok("Адский край: воды нет — моря из лавы", int(h["water"]) == 0 and int(h["lava"]) > int(base["lava"]),
			"воды %d, лавы %d (в Мурграде %d)" % [h["water"], h["lava"], base["lava"]])
	ok("земля красная (атлас 2), кочек лишайника нет", World._bio_surface == 2 and int(h["moss"]) == 0,
			"атлас %d, кочек %d" % [World._bio_surface, h["moss"]])
	ok("над лавой искры", SnowFx.mode_of(World.biome) == "embers")
	ok("огненные грибы вместо сакур", int(h["mushroom"]) > 0 and int(h["sakura"]) == 0)
	make_biome(Biomes.CITY, _seed0)
	await wait(0.2)
	var c: Dictionary = _stats()
	ok("Город ровный: разброс высоты меньше, чем в Мурграде", float(c["spread"]) < float(base["spread"]) * 0.6,
			"%.1f против %.1f" % [c["spread"], base["spread"]])
	ok("домиков вдвое больше, чем в Мурграде", int(c["houses"]) >= int(base["houses"]) * 2,
			"%d против %d" % [c["houses"], base["houses"]])
	ok("есть пекарня", World.bakery != null and is_instance_valid(World.bakery)
			and World.bakery.owner_index() == VillageHouse.BAKERY)
	ok("первое задание Бабушки — вишнёвые пироги", int(Village.quest(0, 0)["item"]) == IDs.I.PIE)
	_bake()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	finish()


func _mountain_route() -> void:
	var v := Game.voyage
	var hud: HUD = UI.hud
	v._recount()
	hud._compute_tracker()
	# Первыми — цветы для Мятки: они растут на траве, а железо для Бабушки — в шахте.
	ok("новый мир в Горах: поручения открывают Адский край, строкой — кто просит",
			hud.card_text == "Собери припасы · %s" % DB.item_name(IDs.I.FLOWER)
			and hud.tracker_title.contains(Biomes.name_of(Biomes.HELL))
			and hud.tracker_detail.contains(Village.npc_name(Village.GARDENER))
			and hud.card_have == 0 and hud.card_need == 5
			and hud.tracker_detail.contains("Поручения 0/5"), hud.tracker_detail)
	ok("у закрытого рейса ещё нет списка груза", v.target_biome() == "" and v.cargo_need.is_empty())
	var was_touch := UI.touch_on
	UI.touch_on = true
	ok("на телефоне — счёт собранного", hud._card_line_text() == hud.card_text + "  0/5",
			hud._card_line_text())
	UI.touch_on = was_touch
	for i in Biomes.TASKS_TO_OPEN:
		var q := Village.quest(i, 0)
		player.inv.add(int(q["item"]), int(q["need"]))
		if i == 0:
			hud._compute_tracker()
			ok("руда в рюкзаке — пора отнести", hud.card_text == "Отнеси жителям · Железная руда ×12", hud.card_text)
		Game.village_talk(player, i)
		v._recount()
		hud._compute_tracker()
		if i + 1 < Biomes.TASKS_TO_OPEN:
			ok("поручение засчитано в HUD", hud.tracker_detail.contains("Поручения %d/5" % (i + 1))
					and v.target_biome() == "", hud.tracker_detail)
	ok("пятый житель открывает сбор склада для рейса", v.target_biome() == Biomes.HELL
			and not v.cargo_need.is_empty() and hud.card_text == "Собери брёвна для склада", hud.card_text)


## Печь пекарни печёт по рецепту своей печки (Oven.recipe): мука, яйцо, вишни и уголь.
func _bake() -> void:
	var cherry: int = Biomes.local_item(World.biome, IDs.I.CHERRY)
	for id in Oven.part_ids():
		player.inv.remove_id(int(id), player.inv.count_of(int(id)))
	var said: String = Tr.shown(HouseInterior.bake(player))
	ok("без припасов печь подсказывает, что нужно и где это взять", said.contains("Для пирога нужно")
			and said.contains("мука") and said.contains("яйцо") and said.contains("колосков") and said.contains("пыхтунов"), said)
	player.inv.add(cherry, Balance.PIE_CHERRIES)
	player.inv.add(IDs.I.COAL, Balance.PIE_COAL)
	var pies: int = player.inv.count_of(IDs.I.PIE)
	said = Tr.shown(HouseInterior.bake(player))
	ok("одних вишен и угля мало: не хватает муки и яйца — печь ничего не взяла", player.inv.count_of(IDs.I.PIE) == pies
			and player.inv.count_of(cherry) == Balance.PIE_CHERRIES and player.inv.count_of(IDs.I.COAL) == Balance.PIE_COAL
			and said.contains("Не хватает: мука и яйцо"), said)
	player.inv.add(IDs.I.FLOUR, Balance.PIE_FLOUR)
	player.inv.add(IDs.I.EGG, Balance.PIE_EGGS)
	said = Tr.shown(HouseInterior.bake(player))
	ok("мука, яйцо, вишни и уголь — вишнёвый пирог", player.inv.count_of(IDs.I.PIE) == pies + 1
			and player.inv.count_of(cherry) == 0 and player.inv.count_of(IDs.I.FLOUR) == 0
			and player.inv.count_of(IDs.I.EGG) == 0 and player.inv.count_of(IDs.I.COAL) == 0, said)
	ok("пирог сытный и бодрит", DB.item_food(IDs.I.PIE) >= 40.0 and float(Balance.FATIGUE_FOOD.get(IDs.I.PIE, 0.0)) >= 30.0)


func _stats() -> Dictionary:
	var s: PackedInt32Array = World.surface
	var mean: float = 0.0
	for v in s:
		mean += float(v)
	mean /= float(s.size())
	var var_sum: float = 0.0
	var rock_tops: int = 0
	for x in s.size():
		var_sum += pow(float(s[x]) - mean, 2.0)
		if World.get_tile(x, s[x]) == IDs.T.STONE:
			rock_tops += 1
	var counts: Dictionary = {}
	for t in World.tiles:
		counts[int(t)] = int(counts.get(int(t), 0)) + 1
	var kinds: Dictionary = {}
	for p in World.plants:
		kinds[String(p.kind)] = int(kinds.get(String(p.kind), 0)) + 1
	return {"spread": sqrt(var_sum / float(s.size())), "rock_tops": rock_tops,
			"iron": int(counts.get(IDs.T.IRON_ORE, 0)), "water": int(counts.get(IDs.T.WATER, 0)),
			"lava": int(counts.get(IDs.T.LAVA, 0)), "moss": int(counts.get(IDs.T.MOSS, 0)),
			"spruce": int(kinds.get("spruce", 0)), "sakura": int(kinds.get("sakura", 0)),
			"mushroom": int(kinds.get("mushroom", 0)), "houses": World.village_houses.size()}
