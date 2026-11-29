extends ScenarioBase
## Экономика (docs/economy.md): в каждом биоме задания жителей и груз котолёта в следующий
## биом можно добыть на месте; снятые предметы фабрики нигде не выпадают и не просятся;
## элитры — одна редкая награда-веха (последнее задание разведчика); чёрный ящик не просят —
## он вскрывается сам.

var _seed0: int = 0


func run() -> void:
	_seed0 = World.world_seed
	for b in [Biomes.MEADOW, Biomes.SNOW, Biomes.MUSHROOM]:
		_make(b)
		await wait(0.1)
		var have: Dictionary = _obtainable()
		var bad: Array = []
		for i in Village.count():
			for lvl in 8:
				var q: Dictionary = Village.quest(i, lvl)
				if not have.has(int(q["item"])):
					bad.append("%s: %s" % [Village.npc_name(i), DB.item_name(int(q["item"]))])
		ok("%s: все задания жителей выполнимы на месте" % Biomes.name_of(b), bad.is_empty(), str(bad))
		var nxt: String = Biomes.next_of(b)
		if nxt != "":
			var miss: Array = []
			var cg: Dictionary = Biomes.cargo(nxt, false, b)
			for id in cg.keys():
				if not have.has(int(id)):
					miss.append(DB.item_name(int(id)))
			ok("%s: груз в «%s» собирается на месте" % [Biomes.name_of(b), Biomes.name_of(nxt)], miss.is_empty(), str(miss))
		ok("%s: доска склада, грядка и пресс собираются" % Biomes.name_of(b),
				have.has(IDs.I.STORAGE) and have.has(IDs.I.SPORE_BED) and have.has(IDs.I.PRESS))
	_make(Biomes.MEADOW)
	# Снятое нигде не выпадает и не просится.
	var legacy_refs: Array = []
	for role in World.RUIN_LOOT.keys():
		for e in World.RUIN_LOOT[role]:
			if DB.item_legacy(int(e[0])):
				legacy_refs.append("тайник %s" % role)
	for id2 in Balance.SKY_LOOT.keys():
		if DB.item_legacy(int(id2)):
			legacy_refs.append("небесный тайник")
	for e2 in Balance.TERMINAL_GIFT_POOL:
		if DB.item_legacy(int(e2[0])):
			legacy_refs.append("подарок терминала")
	var elytra: int = 0
	for i2 in Village.count():
		for lvl2 in 4:
			var q2: Dictionary = Village.quest(i2, lvl2)
			var rw: Dictionary = Village.reward(i2, lvl2)
			if DB.item_legacy(int(q2["item"])) or DB.item_legacy(int(rw["item"])):
				legacy_refs.append(Village.npc_name(i2))
			if int(rw["item"]) == IDs.I.ELYTRA:
				elytra += 1
				ok("элитры — за последнее задание круга", lvl2 == 3, DB.item_name(int(q2["item"])))
			# Чёрный ящик вскрывается сам в рюкзаке — его нельзя просить.
			if int(q2["item"]) == IDs.I.BLACK_BOX:
				legacy_refs.append("%s просит чёрный ящик (он вскрывается сам)" % Village.npc_name(i2))
	for b2 in Biomes.ORDER:
		for id3 in Biomes.cargo_full(b2).keys():
			if DB.item_legacy(int(id3)):
				legacy_refs.append("груз %s" % b2)
	for r in DB.recipes:
		for k in r["in"].keys():
			if DB.item_legacy(int(k)):
				legacy_refs.append("рецепт %s" % DB.item_name(int(r["out"])))
	ok("снятые предметы нигде не выпадают и не просятся", legacy_refs.is_empty(), str(legacy_refs))
	ok("элитры — одна награда-веха у жителей", elytra == 1, "%d" % elytra)
	ok("тени дают рыбки по силе", int(Balance.PHANTOM_FISH["doppel"]) > int(Balance.PHANTOM_FISH["shade"])
			and int(Balance.PHANTOM_FISH["shade"]) > int(Balance.PHANTOM_FISH["echo"]))
	finish()


## Что можно добыть в этом мире: дроп тайлов, что есть в мире, растения, рецепты по кругу
## и грядка (волокно под белым лучом).
func _obtainable() -> Dictionary:
	var have: Dictionary = {}
	var seen: Dictionary = {}
	for t in World.tiles:
		seen[int(t)] = true
	for tid in seen.keys():
		var dr: int = DB.tile_drop(int(tid))
		if dr > 0 and int(tid) not in [IDs.T.LIGHT_CRYSTAL]:
			have[dr] = true
	have[IDs.I.CLAY] = true
	for p in World.plants:
		var info: Dictionary = Plant.info(String(p.kind))
		have[int(info["item"])] = true
		have[int(info["seed"])] = true
		if int(info.get("logs", 0)) > 0:
			have[int(info.get("log_item", IDs.I.LOG))] = true
		for ex in info.get("extra", []):
			have[int(ex[0])] = true
	for _round in 8:
		for r in DB.recipes:
			var all_in: bool = true
			for k in r["in"].keys():
				if not have.has(int(k)):
					all_in = false
			if all_in:
				have[int(r["out"])] = true
		if have.has(IDs.I.SPORE_BED) and have.has(IDs.I.COLLECTOR):
			have[IDs.I.SPORE_FIBER] = true
	return have


func _make(b: String) -> void:
	World.biome = b
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
