extends ScenarioBase
## Обсидиан Адского края (#1286; хотелка детей из docs/cats.md: «Адский край — принести обсидиан»).
##  * блок: крепче стальной плиты, с него падает «Обсидиан», ставится блоком; его не роют ни тень-
##    копатель, ни черви краёв;
##  * мир Адского края: корка обсидиана у лавы — у берегов лавовых морей видна с поверхности; тот же
##    сид — та же корка; в других краях обсидиана нет;
##  * копнул обсидиан — он в рюкзаке, копается дольше камня; поставил — блок обсидиана;
##  * Бабушка в Адском краю просит обсидиан.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	_block()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	ok("на лугу обсидиана нет", _count() == 0, "клеток %d" % _count())
	make_biome(Biomes.HELL, _seed0)
	Game.time_of_day = 0.3
	await wait(0.3)
	var print0: int = _print()
	_crust()
	make_biome(Biomes.HELL, _seed0)
	await wait(0.2)
	ok("тот же сид — та же корка", _print() == print0)
	await _dig_and_place()
	_village()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	clear_input()
	finish()


func _count() -> int:
	var n: int = 0
	for y in World.H:
		for x in World.W:
			if World.get_tile(x, y) == IDs.T.OBSIDIAN:
				n += 1
	return n


## Отпечаток корки: где лежит обсидиан.
func _print() -> int:
	var rows: PackedStringArray = PackedStringArray()
	for y in World.H:
		for x in World.W:
			if World.get_tile(x, y) == IDs.T.OBSIDIAN:
				rows.append("%d:%d" % [x, y])
	return hash(";".join(rows))


# ------------------------------------------------------------------ БЛОК

func _block() -> void:
	ok("обсидиан — блок крепче стальной плиты, с него падает «Обсидиан»", DB.tile_name(IDs.T.OBSIDIAN) == "Обсидиан"
			and DB.tile_hard(IDs.T.OBSIDIAN) > DB.tile_hard(IDs.T.STEEL) and DB.tile_drop(IDs.T.OBSIDIAN) == IDs.I.OBSIDIAN
			and DB.tile_solid(IDs.T.OBSIDIAN), "твёрдость %.1f" % DB.tile_hard(IDs.T.OBSIDIAN))
	ok("«Обсидиан» ставится блоком, у него есть «что это» и где его взять",
			DB.item_place(IDs.I.OBSIDIAN) == "tile:%d" % IDs.T.OBSIDIAN and DB.item_max_stack(IDs.I.OBSIDIAN) == 99
			and ItemNotes.about(IDs.I.OBSIDIAN) != "" and " ".join(ItemNotes.howto(IDs.I.OBSIDIAN)).contains("лав"))
	var worms: bool = true
	for b in Biomes.ORDER:
		worms = worms and not (BiomeStyle.worm(String(b)).get("digs", []) as Array).has(IDs.T.OBSIDIAN)
	ok("обсидиан не роют ни тень-копатель, ни черви краёв", not World.is_diggable(IDs.T.OBSIDIAN)
			and not GiantWorm._soft(IDs.T.OBSIDIAN) and worms)


# ------------------------------------------------------------------ КОРКА

func _crust() -> void:
	var total: int = 0
	var by_lava: int = 0
	var shallow: int = 0
	var nearest: int = 1 << 20
	var camp: int = World.W / 2
	for y in range(1, World.H - 1):
		for x in range(1, World.W - 1):
			if World.get_tile(x, y) != IDs.T.OBSIDIAN:
				continue
			total += 1
			for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				if World.get_tile(x + d.x, y + d.y) == IDs.T.LAVA:
					by_lava += 1
					break
			# У самой земли: видно с тропы или копнуть пару клеток.
			if y <= World.surface[x] + 3:
				shallow += 1
				nearest = mini(nearest, absi(x - camp))
	ok("в Адском краю у лавы — корка обсидиана", total >= 200 and by_lava >= 150,
			"клеток %d, у лавы %d" % [total, by_lava])
	ok("застывшие потоки — у самой земли, первые недалеко от лагеря: к лаве лезть не надо",
			shallow >= 20 and nearest <= World.OBSIDIAN_NEAR + 12, "у земли %d, ближайший в %d столбцах" % [shallow, nearest])


# ------------------------------------------------------------------ КОПКА И СТРОЙКА

func _dig_and_place() -> void:
	var c: Vector2i = World.world_to_cell(player.global_position) + Vector2i(1, 0)
	World.set_tile(c.x, c.y, IDs.T.OBSIDIAN)
	await wait(0.1)
	var n0: int = player.inv.count_of(IDs.I.OBSIDIAN)
	select_empty_slot()
	aim(World.cell_to_world(c))
	press_mouse(MOUSE_BUTTON_LEFT)
	var t0: float = now()
	var half: bool = true
	await wait(1.5)
	half = World.get_tile_v(c) == IDs.T.OBSIDIAN
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(c) != IDs.T.OBSIDIAN, 12.0)
	var took: float = now() - t0
	release_mouse(MOUSE_BUTTON_LEFT)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.OBSIDIAN) > n0, 4.0)
	ok("копнул обсидиан — он в рюкзаке; копать дольше камня", broke and got and half and took >= 2.5,
			"копал %.1f с, в рюкзаке %d" % [took, player.inv.count_of(IDs.I.OBSIDIAN)])
	# Поставить обратно: ПКМ с обсидианом в лапе.
	await wait(0.3)
	var slot: int = slot_of(IDs.I.OBSIDIAN)
	if slot >= 0:
		player.inv.selected = slot
	aim(World.cell_to_world(c))
	press_mouse(MOUSE_BUTTON_RIGHT)
	var placed: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.OBSIDIAN, 3.0)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("ПКМ с обсидианом — блок обсидиана", placed and player.inv.count_of(IDs.I.OBSIDIAN) == n0,
			"клетка %s" % DB.tile_name(World.get_tile_v(c)))
	World.set_tile(c.x, c.y, IDs.T.AIR)


# ------------------------------------------------------------------ ДЕРЕВНЯ

func _village() -> void:
	var q: Dictionary = Village.quest(0, 0)
	var hello: String = Tr.shown(String(Village.talk(Village.fresh_state(), 0, null)["say"]))
	ok("Бабушка в Адском краю просит обсидиан", int(q["item"]) == IDs.I.OBSIDIAN and int(q["need"]) == 4
			and hello.contains("обсидиан"), hello)
