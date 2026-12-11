extends ScenarioBase
## Двор у Большого дерева (docs/home-yard.md, docs/adr/0012-home-yard.md, этап Д2): дерево с
## домиком слева от лагеря ставит генератор — на лугу, без файла мира и без главы.
##  * мир вне двора на том же сиде прежний: клетки, растения, лианы, постройки;
##  * дерево стоит по рисунку HomeYard.ROWS; кора, доски и черепица твёрдые, дупло, листва и
##    гирлянда проходные; гирлянда светит; под лазом резина; в домике сундук с гостинцами,
##    стенка домика — фон, в домик встаёт лежанка;
##  * под стволом проходят насквозь, не прыгая; под лианой над ней клавиша «W»; по лиане с
##    земли лезут до макушки, перила справа держат; с макушки открывается карта (один раз);
##  * под деревом падать мягко, в вырытой под ним шахте и на настиле лагеря — нет;
##  * дощатая стенка ставится фоном и снимается обратно предметом; доски, стенка и черепица
##    делаются лапками, блоки самого дерева — после того как побывали в рюкзаке;
##  * дом на виду: туман не затемняет двор; новая игра начинается с общего плана (ViewZoom);
##  * дерево разобрали — лианы, вида, мягкой листвы и светлой рамки нет; вернули кору — есть;
##  * глава кампании, другой край и свой мир сервера — без дерева; на соседних сидах дерево
##    встаёт целиком, и дикие деревья сквозь домик не растут.

## Клетки рисунка, которые двор ставит сам: по ним узнаём «своё» от склона.
const YARD_TILES: Array = [IDs.T.BARK, IDs.T.BARK_HOLLOW, IDs.T.FOLIAGE, IDs.T.PLANKS, IDs.T.ROOF,
		IDs.T.GARLAND, IDs.T.GLASS]
## Свой мир сервера для проверки «без дерева» — любой из готовых.
const PACK: String = "res://worlds/rubber_forest.json"

var _seed0: int = 0


func run() -> void:
	_seed0 = World.world_seed
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_same_world()
	await wait(0.3)
	_drawing()
	_blocks()
	await _arch()
	await _climb()
	await _soft()
	_wall()
	_recipes()
	await _home_in_view()
	await _taken_apart()
	_other_worlds()
	_seeds()
	World.yard_skip = false
	_make(_seed0)
	clear_input()
	finish()


## Клетка мира по столбцу от лагеря и высоте над настилом.
func _at(x: int, h: int) -> Vector2i:
	return HomeYard.at(World.beacon_cell, x, h)


## Клетка под лапами котика.
func _feet() -> Vector2i:
	return World.world_to_cell(player.global_position + Vector2(0.0, Player.SIZE.y * 0.5 + 2.0))


## Высота ступней над настилом лагеря, клеток (0 — стоит на настиле).
func _height() -> float:
	return float(World.beacon_cell.y + 1) - player.foot_point().y / float(World.TILE)


func _make(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(s)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	player.hp = player.max_hp()


func _hold_until(code: int, done: Callable, secs: float) -> bool:
	hold(code)
	var got: bool = await wait_until(done, secs)
	release(code)
	return got


func _plant_keys() -> Array:
	var out: Array = []
	for p in World.plants:
		out.append("%s@%s" % [(p as Plant).kind, World.world_to_cell((p as Plant).global_position)])
	return out


# ------------------------------------------------------------- МИР ВНЕ ДВОРА

## Тот же сид без двора и с двором: всё, что не двор, совпадает клетка в клетку.
func _same_world() -> void:
	World.yard_skip = true
	_make(_seed0)
	var bare: PackedByteArray = PackedByteArray(World.tiles)
	var bare_plants: Array = _plant_keys()
	var bare_lianas: Array = World.lianas.duplicate()
	var bare_machines: Array = World.machines.keys()
	ok("без двора (глава кампании): дерева нет, лиана вдоль ствола не висит", not World.yard_stands()
			and World.liana_len(World._yard_liana) == 0 and not World.yard_lit_rect().has_area())
	World.yard_skip = false
	_make(_seed0)
	var camp: Vector2i = World.beacon_cell
	var x0: int = camp.x + HomeYard.X0
	var x1: int = x0 + HomeYard.width() - 1
	var diff: int = 0
	var first: String = ""
	for x in World.W:
		if x >= x0 and x <= x1:
			continue
		for y in World.H:
			if World.tiles[y * World.W + x] != bare[y * World.W + x]:
				diff += 1
				if first == "":
					first = str(Vector2i(x - camp.x, camp.y - y))
	ok("с двором: клетки мира вне столбцов дерева — те же", diff == 0, "отличий %d, первое %s" % [diff, first])
	var extra: Array = []
	for c in World.machines.keys():
		if not bare_machines.has(c):
			extra.append(c - camp)
	ok("с двором: растения, лианы и постройки — те же и в том же порядке, прибавился только сундук домика",
			_plant_keys() == bare_plants and World.lianas == bare_lianas and extra == [Vector2i(-28, -10)]
			and World.machines.size() == bare_machines.size() + 1,
			"растений %d/%d, лиан %d/%d, новые постройки %s" % [World.plants.size(), bare_plants.size(),
			World.lianas.size(), bare_lianas.size(), str(extra)])


# ------------------------------------------------------------------ РИСУНОК

func _drawing() -> void:
	var camp: Vector2i = World.beacon_cell
	var wrong: Array = []
	var slope: int = 0
	for r in HomeYard.height():
		var row: String = HomeYard.ROWS[r]
		for i in row.length():
			var ch: String = row[i]
			if ch == " ":
				continue
			var c: Vector2i = HomeYard.cell(camp, i, r)
			var want: int = HomeYard.tile_of(ch)
			var got: int = World.get_tile_v(c)
			var good: bool = got == want
			if want < 0:
				good = got == IDs.T.AIR and World.sheath_at(c) == World.SHEATH_PLANK
			if good:
				continue
			# Левее выровненной полосы рельеф свой: где клетка дерева пришлась на склон — склон.
			if c.x - camp.x < HomeYard.FLAT_X.x and DB.tile_solid(got) and not YARD_TILES.has(got):
				slope += 1
			else:
				wrong.append("%s@%s=%s" % [ch, c - camp, DB.tile_name(got)])
	ok("дерево стоит по рисунку: кора, дупло, листва, доски, черепица, гирлянды, окно и стенка домика",
			World.yard_stands() and wrong.is_empty(), "не по рисунку %d %s, на склоне %d" % [wrong.size(),
			str(wrong.slice(0, 6)), slope])
	var r: Rect2i = HomeYard.rect(camp)
	ok("дерево — слева от лагеря: 29 × 23 клетки, ствол в четыре клетки, макушка на пятнадцатой",
			r.size == Vector2i(29, 23) and r.end.x <= camp.x - 4 and HomeYard.TRUNK_X == Vector2i(-19, -16)
			and HomeYard.TRUNK_TOP == 14, str(r))
	var open: bool = true
	for x in range(camp.x + HomeYard.OPEN_X.x, camp.x + HomeYard.OPEN_X.y + 1):
		open = open and World.is_explored(Vector2i(x, World.surface[x])) and World.is_explored(Vector2i(x, r.position.y - 2))
	ok("двор, лагерь и луг вокруг открыты с самого начала, пещера под двором — нет", open
			and not World.is_explored(Vector2i(camp.x - 20, camp.y + 14)))


func _blocks() -> void:
	var glow: Vector2i = Vector2i(-1, -1)
	var camp: Vector2i = World.beacon_cell
	for r in HomeYard.height():
		var at: int = HomeYard.ROWS[r].find("o")
		if at >= 0 and glow.x < 0:
			glow = HomeYard.cell(camp, at, r)
	ok("кора, доски и черепица — твёрдые", World.is_solid_cell(_at(-18, 6)) and World.get_tile_v(_at(-18, 6)) == IDs.T.BARK
			and World.is_solid_cell(_at(-25, 9)) and World.get_tile_v(_at(-25, 9)) == IDs.T.PLANKS
			and World.is_solid_cell(_at(-26, 14)) and World.get_tile_v(_at(-26, 14)) == IDs.T.ROOF)
	ok("дупло, листва и гирлянда — проходные", not World.is_solid_cell(_at(-18, 0))
			and World.get_tile_v(_at(-18, 0)) == IDs.T.BARK_HOLLOW and not World.is_solid_cell(_at(-13, 18))
			and World.get_tile_v(_at(-13, 18)) == IDs.T.FOLIAGE and not World.is_solid_cell(glow)
			and World.get_tile_v(glow) == IDs.T.GARLAND, "гирлянда %s" % (glow - camp))
	ok("гирлянда светит", World.light_at(glow) >= 0.8, "%.2f" % World.light_at(glow))
	# В кроне фонарик висит среди листьев, в домике — сам по себе: рисунок клетки разный, а
	# листва рядом с фонариком кромки к нему не рисует (иначе в кроне дырка до неба).
	var indoor: Vector2i = _at(-25, 12)
	ok("гирлянда в кроне — на фоне листвы, в домике — без листьев; листва к фонарику кромки не рисует",
			World.get_tile_v(indoor) == IDs.T.GARLAND and (World._cell_variant(glow.x, glow.y, IDs.T.GARLAND) & 15) == 0
			and (World._cell_variant(indoor.x, indoor.y, IDs.T.GARLAND) & 15) == 15
			and World.get_tile(glow.x - 1, glow.y) == IDs.T.FOLIAGE
			and (World._cell_variant(glow.x - 1, glow.y, IDs.T.FOLIAGE) & 15) == 0
			and World.cell_atlas(glow.x, glow.y) != World.cell_atlas(indoor.x, indoor.y),
			"в кроне %d, в домике %d, листва слева %d" % [World._cell_variant(glow.x, glow.y, IDs.T.GARLAND) & 15,
			World._cell_variant(indoor.x, indoor.y, IDs.T.GARLAND) & 15,
			World._cell_variant(glow.x - 1, glow.y, IDs.T.FOLIAGE) & 15])
	ok("под лазом — резина в два слоя, вровень с землёй", World.get_tile_v(_at(-21, -1)) == IDs.T.RUBBER
			and World.get_tile_v(_at(-20, -2)) == IDs.T.RUBBER and World.get_tile_v(_at(-20, 0)) == IDs.T.AIR)
	var chest = World.machines.get(_at(-28, 10))
	var gifts: bool = chest is Chest
	if gifts:
		for e in HomeYard.GIFTS:
			gifts = gifts and chest_count(chest, int(e[0])) == int(e[1])
	ok("в домике сундук с гостинцами: яблоки, фейерверки, семечки яблони, фонари", gifts)
	# Стенка домика — фон: клетка внутри пустая, туда ставят своё.
	var inside: Vector2i = _at(-25, 10)
	var bed: bool = World.get_tile_v(inside) == IDs.T.AIR and World.sheath_at(inside) == World.SHEATH_PLANK \
			and MachineBase.place_machine("CatBed", inside)
	ok("стенка домика — фон: клетка пустая, в домик встаёт лежанка", bed and World.machines.get(inside) is CatBed)
	remove_machine(inside)


# --------------------------------------------------------------- АРКА И ЛИАНА

func _arch() -> void:
	stand_at_cell(_at(-12, 0))
	await wait(0.3)
	var top: Dictionary = {"h": 0.0}
	hold(KEY_A)
	var through: bool = await wait_until(func() -> bool:
		top["h"] = maxf(float(top["h"]), _height())
		return _feet().x <= World.beacon_cell.x - 22, 5.0)
	release(KEY_A)
	ok("под стволом проходят насквозь, не прыгая", through and float(top["h"]) < 0.6,
			"столбец %d, выше настила на %.1f" % [_feet().x - World.beacon_cell.x, float(top["h"])])


func _climb() -> void:
	var camp: Vector2i = World.beacon_cell
	var liana: Vector3i = World.lianas[World._yard_liana]
	ok("лиана вдоль ствола — от макушки до земли", World.liana_len(World._yard_liana) == HomeYard.LIANA_TOP + 1
			and liana.x == camp.x + HomeYard.SHAFT_X and liana.y == camp.y - HomeYard.LIANA_TOP,
			"длина %d, лиана %s" % [World.liana_len(World._yard_liana), str(liana)])
	stand_at_cell(_at(HomeYard.SHAFT_X, 0))
	# Новичок приходит к дереву с фонарём в лапе: плашка должна сказать, как лезть, а не «поставить».
	player.inv.selected = maxi(0, slot_of(IDs.I.LAMP))
	await wait(0.5)
	ok("стоишь под лианой с фонарём в лапе — над ней клавиша «W», плашка говорит, как лезть",
			player.inv.count_of(IDs.I.LAMP) > 0 and UI.hud.mark_key() == "W" and UI.hud.plate_text().contains("лиан"),
			"клавиша «%s», плашка «%s»" % [UI.hud.mark_key(), UI.hud.plate_text()])
	var seen0: int = World.explore_cells
	hold(KEY_W)
	var up: bool = await wait_until(func() -> bool: return _height() >= float(HomeYard.TRUNK_TOP) + 0.5,
			float(HomeYard.LIANA_TOP) / 4.0 + 5.0)
	ok("с земли по лиане — до макушки", up and player.on_liana(), "высота %.1f" % _height())
	hold(KEY_D)
	var on_top: bool = await wait_until(func() -> bool:
		return player.on_ground and HomeYard.top_rect(camp).has_point(World.world_to_cell(player.global_position)), 3.0)
	release(KEY_W)
	# Справа на макушке перила: «вправо» так и зажато — котик не падает с пятнадцати клеток.
	await wait(1.2)
	release(KEY_D)
	ok("шаг с лианы — и котик на макушке; перила справа держат", on_top and player.on_ground
			and HomeYard.top_rect(camp).has_point(World.world_to_cell(player.global_position)),
			"котик в %s, высота %.1f" % [World.world_to_cell(player.global_position) - camp, _height()])
	var opened: int = World.explore_cells - seen0
	ok("с макушки открылась карта — полосой над землёй в обе стороны", opened > 1500 and note_has("макушки")
			and World.is_explored(Vector2i(camp.x - 17 - HomeYard.VIEW_HALF + 2, World.surface[camp.x - 17 - HomeYard.VIEW_HALF + 2]))
			and World.is_explored(Vector2i(camp.x - 17 + HomeYard.VIEW_HALF - 2, World.surface[camp.x - 17 + HomeYard.VIEW_HALF - 2])),
			"новых клеток %d" % opened)
	ok("второй раз за тот же заход карта с макушки не открывается", not World.yard_view(World.world_to_cell(player.global_position)))


# ------------------------------------------------------------ МЯГКОЕ ПАДЕНИЕ

## Падение с высоты h клеток над настилом в столбце x: [пролетел клеток, урон].
func _drop(x: int, h: int) -> Array:
	player.invuln = 0.0
	player.hp = player.max_hp()
	player.last_fall_tiles = 0.0
	player.last_fall_damage = 0.0
	player.global_position = World.cell_to_world(_at(x, h))
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 6.0)
	await wait(0.1)
	var out: Array = [player.last_fall_tiles, player.last_fall_damage]
	player.invuln = 1.0e9
	return out


func _soft() -> void:
	var soft: Array = await _drop(-14, 16)
	ok("под деревом мягко: упал с шестнадцати клеток — и не ушибся", float(soft[0]) >= 12.0 and float(soft[1]) == 0.0
			and is_equal_approx(player.hp, player.max_hp()) and note_has("мягко"),
			"пролетел %.1f, урон %.0f" % [float(soft[0]), float(soft[1])])
	# Шахта под деревом: листва лежит на траве, а не на дне колодца.
	for k in 8:
		World.set_tile(World.beacon_cell.x - 14, World.beacon_cell.y + 1 + k, IDs.T.AIR)
	var pit: Array = await _drop(-14, 8)
	ok("в вырытой под деревом шахте листвы нет: падать больно", float(pit[0]) >= 12.0 and float(pit[1]) > 0.0,
			"пролетел %.1f, урон %.0f" % [float(pit[0]), float(pit[1])])
	for k in 8:
		World.set_tile(World.beacon_cell.x - 14, World.beacon_cell.y + 1 + k, IDs.T.DIRT)
	# Настил лагеря — уже не двор.
	var col: int = 0
	for x in range(-11, -5):
		if World.get_tile_v(_at(x, 0)) == IDs.T.AIR and not World.machines.has(_at(x, 0)) and col == 0:
			col = x
	var camp_fall: Array = await _drop(col, 14)
	ok("на настиле лагеря, за краем двора, падать больно, как везде", col != 0 and float(camp_fall[1]) > 0.0,
			"столбец %d, пролетел %.1f, урон %.0f" % [col, float(camp_fall[0]), float(camp_fall[1])])
	player.hp = player.max_hp()


# ------------------------------------------------------------ БЛОКИ И РЕЦЕПТЫ

func _wall() -> void:
	var c: Vector2i = _at(4, 3)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	stand_at_cell(_at(3, 0))
	player.inv.add(IDs.I.PLANK_WALL, 2)
	var slot: int = slot_of(IDs.I.PLANK_WALL)
	player.inv.selected = slot
	player._place_sheath(c, player.inv.get_slot(slot))
	ok("дощатая стенка из лапы ложится фоном, предмет тратится", World.sheath_at(c) == World.SHEATH_PLANK
			and player.inv.count_of(IDs.I.PLANK_WALL) == 1 and World.get_tile_v(c) == IDs.T.AIR,
			"фон %d, в рюкзаке %d" % [World.sheath_at(c), player.inv.count_of(IDs.I.PLANK_WALL)])
	var broke: bool = player._break_sheath(c)
	var dropped: bool = false
	for n in scene.get_children():
		if n is ItemEntity and n.item_id == IDs.I.PLANK_WALL:
			dropped = true
			n.queue_free()
	ok("снятая стенка возвращается предметом — дощатой стенкой, не обшивкой", broke and dropped
			and World.sheath_at(c) == World.SHEATH_NONE and World.sheath_item(World.SHEATH_PLANK) == IDs.I.PLANK_WALL
			and World.sheath_item(World.SHEATH_BACK) == IDs.I.SHEATH)
	var drops: bool = true
	for pair in [[IDs.T.BARK, IDs.I.BARK], [IDs.T.BARK_HOLLOW, IDs.I.BARK_HOLLOW], [IDs.T.FOLIAGE, IDs.I.FOLIAGE],
			[IDs.T.PLANKS, IDs.I.PLANKS], [IDs.T.ROOF, IDs.I.ROOF], [IDs.T.GARLAND, IDs.I.GARLAND]]:
		drops = drops and DB.tile_drop(int(pair[0])) == int(pair[1]) \
				and DB.item_place(int(pair[1])) == "tile:%d" % int(pair[0])
	ok("блоки дерева снимаются и ставятся: каждый отдаёт сам себя", drops)


func _recipes() -> void:
	var planks: Dictionary = DB.find_recipe_for(IDs.I.PLANKS)
	var wall: Dictionary = DB.find_recipe_for(IDs.I.PLANK_WALL)
	var roof: Dictionary = DB.find_recipe_for(IDs.I.ROOF)
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.seen_items = {}
	ok("пока не было ни бревна, ни досок — строк досок, стенки и черепицы нет", not DB.recipe_unlocked(planks)
			and not DB.recipe_unlocked(wall) and not DB.recipe_unlocked(roof))
	player.inv.add(IDs.I.LOG, 2)
	player.inv.add(IDs.I.CLAY, 2)
	ok("с бревном в рюкзаке видна строка досок; стенка и черепица ждут досок", DB.recipe_unlocked(planks)
			and not DB.recipe_unlocked(wall) and not DB.recipe_unlocked(roof))
	var made: bool = String(InvOps.craft_check(player, planks)["code"]) == "ok"
	InvOps.do_craft(player, planks, null)
	ok("бревно → две доски", made and player.inv.count_of(IDs.I.PLANKS) == 2 and player.inv.count_of(IDs.I.LOG) == 1,
			"досок %d" % player.inv.count_of(IDs.I.PLANKS))
	made = String(InvOps.craft_check(player, wall)["code"]) == "ok" and String(InvOps.craft_check(player, roof)["code"]) == "ok"
	InvOps.do_craft(player, wall, null)
	InvOps.do_craft(player, roof, null)
	ok("доска → четыре дощатые стенки, две глины → две черепицы", made and player.inv.count_of(IDs.I.PLANK_WALL) == 4
			and player.inv.count_of(IDs.I.ROOF) == 2 and player.inv.count_of(IDs.I.PLANKS) == 1,
			"стенок %d, черепицы %d" % [player.inv.count_of(IDs.I.PLANK_WALL), player.inv.count_of(IDs.I.ROOF)])
	# Блоки самого дерева: строка — когда такой блок уже побывал в рюкзаке.
	var hidden: bool = true
	var shown: bool = true
	for id in [IDs.I.BARK, IDs.I.BARK_HOLLOW, IDs.I.FOLIAGE, IDs.I.GARLAND]:
		var r: Dictionary = DB.find_recipe_for(int(id))
		hidden = hidden and not r.is_empty() and not DB.recipe_unlocked(r)
		player.inv.add(int(id), 1)
		shown = shown and not r.is_empty() and DB.recipe_unlocked(r)
	ok("кора, дупло, листва и гирлянда: строки нет, пока блок не побывал в рюкзаке, — потом есть", hidden and shown,
			"скрыты %s, открылись %s" % [hidden, shown])
	player.inv.add(IDs.I.FLOWER, 2)
	player.inv.add(IDs.I.LAMP, 1)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.BARK), null)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.FOLIAGE), null)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.GARLAND), null)
	ok("бревно → две коры, цветок → две листвы, фонарь с цветком → гирлянда", player.inv.count_of(IDs.I.BARK) == 3
			and player.inv.count_of(IDs.I.FOLIAGE) == 3 and player.inv.count_of(IDs.I.GARLAND) == 2
			and player.inv.count_of(IDs.I.LOG) == 0 and player.inv.count_of(IDs.I.FLOWER) == 0,
			"коры %d, листвы %d, гирлянд %d" % [player.inv.count_of(IDs.I.BARK), player.inv.count_of(IDs.I.FOLIAGE),
			player.inv.count_of(IDs.I.GARLAND)])
	var cats: bool = true
	var words: bool = true
	for id in [IDs.I.BARK, IDs.I.BARK_HOLLOW, IDs.I.FOLIAGE, IDs.I.PLANKS, IDs.I.ROOF, IDs.I.GARLAND, IDs.I.PLANK_WALL]:
		words = words and ItemNotes.about(int(id)) != "" and DB.item_name(int(id)) != "?"
		cats = cats and CraftCats.OF.has(int(id))
	ok("у новых блоков есть описание и раздел в списке рецептов", words and cats)


# -------------------------------------------------------------- ДОМ НА ВИДУ

func _fog() -> FogLayer:
	for n in scene.get_children():
		if n is FogLayer:
			return n
	return null


func _home_in_view() -> void:
	var fog: FogLayer = _fog()
	await wait(0.7)
	var lit: Rect2 = World.yard_lit_rect()
	var camp: Vector2i = World.beacon_cell
	ok("дом на виду: туман не затемняет двор и лагерь — от края кроны до правого края настила",
			fog != null and lit.has_area() and fog.home_rect() == lit
			and lit.has_point(World.cell_to_world(_at(-33, 20))) and lit.has_point(World.cell_to_world(_at(17, 2)))
			and not lit.has_point(World.cell_to_world(_at(-50, 2)))
			and not lit.has_point(Vector2(lit.position.x + 16.0, float((World.H - 2) * World.TILE))), str(lit))
	# Первый кадр новой игры: общий план, потом камера подъезжает к котику.
	var vz: ViewZoom = player.view_zoom
	var hud = UI.hud
	if vz == null:
		ok("у героя есть камера с зумом", false)
		return
	stand_at_cell(_at(0, 0))
	var zoom0: float = vz.target
	vz.intro(World.cell_to_world(_at(HomeYard.INTRO_X, HomeYard.INTRO_H)) - player.global_position)
	await wait(0.3)
	ok("показ двора: общий план, камера смотрит на середину двора, подсказка управления ждёт", vz.intro_on()
			and is_equal_approx(vz.camera.zoom.x, ViewZoom.INTRO_FROM) and vz.position.x < -80.0
			and hud._yard_intro_on(), "зум %.2f, сдвиг %s" % [vz.camera.zoom.x, vz.position])
	await wait(ViewZoom.INTRO_HOLD + ViewZoom.INTRO_TIME + 0.4)
	ok("показ окончен: камера у котика, зум — прежний, в профиль ничего не записано", not vz.intro_on()
			and is_equal_approx(vz.camera.zoom.x, zoom0) and is_zero_approx(vz.position.x) and vz.target == zoom0
			and vz._save_t < 0.0 and not hud._yard_intro_on(), "зум %.2f из %.2f, сдвиг %s" % [vz.camera.zoom.x, zoom0, vz.position])
	vz.intro(Vector2(-160.0, -140.0))
	await wait(0.2)
	vz.step(1.0)
	var cut: bool = not vz.intro_on()
	vz.zoom_to(zoom0)
	await wait(0.6)
	vz._save_t = -1.0   # зум вернули сами — в профиль писать нечего
	ok("игрок взялся за зум сам — показ обрывается", cut and is_equal_approx(vz.camera.zoom.x, zoom0),
			"зум %.2f" % vz.camera.zoom.x)


# ----------------------------------------------------------- ДЕРЕВО РАЗОБРАЛИ

func _taken_apart() -> void:
	var cell: Vector2i = _at(HomeYard.TRUNK_X.x + 1, 8)
	World.set_tile(cell.x, cell.y, IDs.T.AIR)
	await wait(0.8)
	var fog: FogLayer = _fog()
	ok("кору из ствола вынули (или файл записан до двора): лианы, вида с макушки, мягкой листвы и светлой рамки нет",
			not World.yard_stands() and World.liana_len(World._yard_liana) == 0
			and not World.liana_at(World.cell_to_world(_at(HomeYard.SHAFT_X, 5)))
			and not World.yard_soft(_at(-14, -1)) and not World.yard_lit_rect().has_area()
			and fog != null and not fog.home_rect().has_area())
	World._yard_viewed = false
	ok("с макушки без дерева карта не открывается", not World.yard_view(_at(-18, 15)))
	World.set_tile(cell.x, cell.y, IDs.T.BARK)
	await wait(0.8)
	ok("кору вернули — лиана снова висит, под деревом снова мягко, двор снова на виду", World.yard_stands()
			and World.liana_len(World._yard_liana) == HomeYard.LIANA_TOP + 1 and World.yard_soft(_at(-14, -1))
			and fog != null and fog.home_rect().has_area())


# --------------------------------------------------------------- ДРУГИЕ МИРЫ

func _other_worlds() -> void:
	World.yard_skip = true
	_make(_seed0)
	var chapter: bool = not World.yard_stands() and World.get_tile_v(_at(-18, 6)) != IDs.T.BARK
	World.yard_skip = false
	World.biome = Biomes.SNOW
	_make(Biomes.world_seed(_seed0, Biomes.SNOW))
	var snow: bool = not World.yard_stands() and World.liana_len(World._yard_liana) == 0
	World.biome = Biomes.MEADOW
	var pack_ok: bool = WorldPack.apply_text(FileAccess.get_file_as_string(PACK)) == ""
	World.biome = WorldPack.biome()
	_make(_seed0)
	var pack: bool = pack_ok and WorldPack.active() and not World.yard_stands()
	WorldPack.clear()
	World.biome = Biomes.MEADOW
	ok("глава кампании, снежный край и свой мир сервера — без дерева", chapter and snow and pack,
			"глава %s, снег %s, свой мир %s" % [chapter, snow, pack])


## Соседние сиды: дерево встаёт целиком, лиана до земли, дикие деревья сквозь домик не растут.
func _seeds() -> void:
	var bad: Array = []
	for k in [1, 2, 3]:
		var s: int = _seed0 + int(k)
		regen_world(s)
		var camp: Vector2i = World.beacon_cell
		var why: String = ""
		if not World.yard_stands() or World.liana_len(World._yard_liana) != HomeYard.LIANA_TOP + 1:
			why = "дерево или лиана"
		for r in HomeYard.height():
			var row: String = HomeYard.ROWS[r]
			for i in row.length():
				var c: Vector2i = HomeYard.cell(camp, i, r)
				var want: int = HomeYard.tile_of(row[i])
				if row[i] != " " and want >= 0 and c.x - camp.x >= HomeYard.FLAT_X.x and World.get_tile_v(c) != want:
					why = "клетка %s" % (c - camp)
		for p in World.plants:
			if not (p as Plant).alive or (p as Plant).no_chop:
				continue
			var hit: Rect2 = (p as Plant).hit_rect()
			var a: Vector2i = World.world_to_cell(hit.position)
			var b: Vector2i = World.world_to_cell(hit.end - Vector2.ONE)
			for y in range(a.y, b.y + 1):
				for x in range(a.x, b.x + 1):
					var ch: String = HomeYard.char_at(camp, Vector2i(x, y))
					if ch != " " and ch != "L":
						why = "%s в домике" % (p as Plant).kind
		if why != "":
			bad.append("%d: %s" % [s, why])
	ok("на соседних сидах дерево встаёт целиком, лиана — до земли, дикие деревья сквозь домик не растут",
			bad.is_empty(), str(bad))
