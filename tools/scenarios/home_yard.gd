extends ScenarioBase
## Двор у Большого дерева (docs/home-yard.md, docs/adr/0012-home-yard.md, этап Д2): дерево с
## домиком стоит над лагерем, по центру; ставит его генератор — на лугу, без файла мира и без
## главы.
##  * мир на том же сиде прежний: вне столбцов дерева — клетка в клетку, под деревом вещи
##    лагеря стоят, где стояли; растения, лианы и постройки те же (прибавился сундук домика);
##  * дерево стоит по рисунку HomeYard.ROWS; кора, доски и черепица твёрдые, листва и гирлянда
##    проходные; гирлянда светит; в домике сундук с гостинцами, стенка домика — фон, в домик
##    встаёт лежанка;
##  * под стволом — арка в пять клеток: тёмная кора фоном, клетки пустые; посреди арки встаёт
##    ядро, вдоль настила под деревом проходят — и прыгая на бегу тоже; котолёту находится
##    площадка у лагеря — листва не мешает;
##  * домик стоит на ветке от ствола; лиана пересекает ветку (там она — фон) и не рвётся;
##    бегущего и прыгающего мимо котика лиана у земли не ловит; под лианой над ней клавиша «W»,
##    на телефоне — стрелка вверх; по лиане с настила лезут до макушки, перила справа держат;
##    с макушки открывается карта (один раз);
##  * под деревом падать мягко, в вырытой под ним шахте и за краем лагеря — нет;
##  * дощатая стенка и дупло ставятся фоном и снимаются обратно предметом; доски, стенка и
##    черепица делаются лапками, блоки самого дерева — после того как побывали в рюкзаке;
##  * дом на виду: туман не затемняет двор; новая игра начинается с общего плана (ViewZoom);
##  * дерево разобрали — лианы, вида, мягкой листвы и светлой рамки нет; вернули кору — есть;
##  * глава кампании, другой край и свой мир сервера — без дерева; на соседних сидах дерево
##    встаёт целиком.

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
	await _under_tree()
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


func _plant_keys() -> Array:
	var out: Array = []
	for p in World.plants:
		out.append("%s@%s" % [(p as Plant).kind, World.world_to_cell((p as Plant).global_position)])
	return out


## Клетки рисунка не по рисунку: тайл — свой, фон — свой код (клетка под ним — какая была).
func _picture_errors(camp: Vector2i, from_x: int = -1000) -> Array:
	var wrong: Array = []
	for r in HomeYard.height():
		var row: String = HomeYard.ROWS[r]
		for i in row.length():
			var ch: String = row[i]
			var c: Vector2i = HomeYard.cell(camp, i, r)
			if ch == " " or c.x - camp.x < from_x:
				continue
			var good: bool = World.get_tile_v(c) == HomeYard.tile_of(ch)
			if HomeYard.back_of(ch) != 0:
				good = World.sheath_at(c) == HomeYard.back_of(ch)
			if not good:
				wrong.append("%s@%s=%s" % [ch, c - camp, DB.tile_name(World.get_tile_v(c))])
	return wrong


# ---------------------------------------------------------------- ТОТ ЖЕ МИР

## Тот же сид без двора и с двором: всё, что не дерево, совпадает клетка в клетку.
func _same_world() -> void:
	World.yard_skip = true
	_make(_seed0)
	var bare: PackedByteArray = PackedByteArray(World.tiles)
	var bare_plants: Array = _plant_keys()
	var bare_lianas: Array = World.lianas.duplicate()
	var bare_machines: Array = World.machines.keys()
	var bare_surface: Array = Array(World.surface)
	ok("без двора (глава кампании): дерева нет, лиана у ствола не висит", not World.yard_stands()
			and World.liana_len(World._yard_liana) == 0 and not World.yard_lit_rect().has_area())
	World.yard_skip = false
	_make(_seed0)
	var camp: Vector2i = World.beacon_cell
	# Занятия первой минуты (этап Д3а, сценарий yard_play): батут и лужа — свои клетки лагеря.
	var toys: Dictionary = HomeYard.toy_cells(camp)
	var diff: int = 0
	var first: String = ""
	for x in World.W:
		for y in World.H:
			if World.tiles[y * World.W + x] == bare[y * World.W + x]:
				continue
			# Отличаться может только клетка-тайл рисунка, и только там, где было пусто, — и
			# клетки батута и лужи.
			var ch: String = HomeYard.char_at(camp, Vector2i(x, y))
			if HomeYard.tile_of(ch) >= 0 and bare[y * World.W + x] == IDs.T.AIR:
				continue
			if int(toys.get(Vector2i(x, y), -1)) == World.tiles[y * World.W + x]:
				continue
			diff += 1
			if first == "":
				first = str(Vector2i(x - camp.x, camp.y - y))
	ok("с двором: мир прежний — отличаются только клетки дерева над лагерем, батута и лужи, рельеф не тронут",
			diff == 0 and Array(World.surface) == bare_surface, "отличий %d, первое %s" % [diff, first])
	var extra: Array = []
	for c in World.machines.keys():
		if not bare_machines.has(c):
			extra.append(c - camp)
	var plants: Array = _plant_keys()
	ok("с двором: растения, лианы и постройки — те же и в том же порядке; прибавились сундук домика и яблоня двора в конце списка",
			plants.slice(0, bare_plants.size()) == bare_plants and plants.size() == bare_plants.size() + 1
			and World.plants.back() == World.yard_apple and World.lianas == bare_lianas
			and extra == [Vector2i(-11, -10)] and World.machines.size() == bare_machines.size() + 1,
			"растений %d/%d, лиан %d/%d, новые постройки %s" % [World.plants.size(), bare_plants.size(),
			World.lianas.size(), bare_lianas.size(), str(extra)])


# ------------------------------------------------------------------ РИСУНОК

func _drawing() -> void:
	var camp: Vector2i = World.beacon_cell
	var wrong: Array = _picture_errors(camp)
	ok("дерево стоит по рисунку: кора, листва, доски, черепица, гирлянды, окно, стенка домика и дупло арки",
			World.yard_stands() and wrong.is_empty(), "не по рисунку %d %s" % [wrong.size(), str(wrong.slice(0, 6))])
	var r: Rect2i = HomeYard.rect(camp)
	ok("дерево — над лагерем, по центру: 31 × 23 клетки, ствол в пять клеток посреди, макушка на пятнадцатой",
			r.size == Vector2i(31, 23) and r.position.x == camp.x - 15 and r.end.x == camp.x + 16
			and HomeYard.TRUNK_X == Vector2i(-2, 2) and HomeYard.TRUNK_TOP == 14, str(r))
	ok("коды фона у рисунка и у мира одни и те же", HomeYard.BACK_PLANK == World.SHEATH_PLANK
			and HomeYard.BACK_HOLLOW == World.SHEATH_HOLLOW)
	var camp_ok: bool = World.get_tile_v(_at(0, 0)) == IDs.T.AIR and World.machines.get(_at(-10, 0)) is Chest
	for x in [-6, 6]:
		camp_ok = camp_ok and World.get_tile_v(_at(int(x), 0)) == IDs.T.TERMINAL
	for x in [-11, -3, 3, 11]:
		camp_ok = camp_ok and World.get_tile_v(_at(int(x), 0)) == IDs.T.LIGHT_CRYSTAL
	for x in [-9, -5, -2, 2, 5, 9]:
		camp_ok = camp_ok and World.get_tile_v(_at(int(x), 0)) == IDs.T.PANEL
	ok("вещи лагеря под деревом стоят, где стояли: терминалы, лампы, панели, сундук; середина пуста", camp_ok)
	var open: bool = true
	for x in range(camp.x + HomeYard.OPEN_X.x, camp.x + HomeYard.OPEN_X.y + 1):
		open = open and World.is_explored(Vector2i(x, World.surface[x])) and World.is_explored(Vector2i(x, r.position.y - 2))
	ok("двор, лагерь и луг вокруг открыты с самого начала, пещера под двором — нет", open
			and not World.is_explored(Vector2i(camp.x - 20, camp.y + 24)))


func _blocks() -> void:
	var camp: Vector2i = World.beacon_cell
	var glow: Vector2i = Vector2i(-1, -1)
	for r in HomeYard.height():
		var at: int = HomeYard.ROWS[r].find("o")
		if at >= 0 and glow.x < 0:
			glow = HomeYard.cell(camp, at, r)
	ok("кора, доски и черепица — твёрдые", World.is_solid_cell(_at(0, 6)) and World.get_tile_v(_at(0, 6)) == IDs.T.BARK
			and World.is_solid_cell(_at(-9, 9)) and World.get_tile_v(_at(-9, 9)) == IDs.T.PLANKS
			and World.is_solid_cell(_at(-9, 14)) and World.get_tile_v(_at(-9, 14)) == IDs.T.ROOF)
	ok("листва и гирлянда — проходные", not World.is_solid_cell(_at(8, 18))
			and World.get_tile_v(_at(8, 18)) == IDs.T.FOLIAGE and not World.is_solid_cell(glow)
			and World.get_tile_v(glow) == IDs.T.GARLAND, "гирлянда %s" % (glow - camp))
	ok("гирлянда светит", World.light_at(glow) >= 0.8, "%.2f" % World.light_at(glow))
	# В кроне фонарик висит среди листьев, в домике — сам по себе: рисунок клетки разный, а
	# листва рядом с фонариком кромки к нему не рисует (иначе в кроне дырка до неба).
	var indoor: Vector2i = _at(-10, 12)
	ok("гирлянда в кроне — на фоне листвы, в домике — без листьев; листва к фонарику кромки не рисует",
			World.get_tile_v(indoor) == IDs.T.GARLAND and (World._cell_variant(glow.x, glow.y, IDs.T.GARLAND) & 15) == 0
			and (World._cell_variant(indoor.x, indoor.y, IDs.T.GARLAND) & 15) == 15
			and World.get_tile(glow.x - 1, glow.y) == IDs.T.FOLIAGE
			and (World._cell_variant(glow.x - 1, glow.y, IDs.T.FOLIAGE) & 15) == 0
			and World.cell_atlas(glow.x, glow.y) != World.cell_atlas(indoor.x, indoor.y),
			"в кроне %d, в домике %d, листва слева %d" % [World._cell_variant(glow.x, glow.y, IDs.T.GARLAND) & 15,
			World._cell_variant(indoor.x, indoor.y, IDs.T.GARLAND) & 15,
			World._cell_variant(glow.x - 1, glow.y, IDs.T.FOLIAGE) & 15])
	var chest = World.machines.get(_at(-11, 10))
	var gifts: bool = chest is Chest
	if gifts:
		for e in HomeYard.GIFTS:
			gifts = gifts and chest_count(chest, int(e[0])) == int(e[1])
	ok("в домике сундук с гостинцами: яблоки, фейерверки, семечки яблони, фонари", gifts)
	# Стенка домика — фон: клетка внутри пустая, туда ставят своё.
	var inside: Vector2i = _at(-8, 10)
	var bed: bool = World.get_tile_v(inside) == IDs.T.AIR and World.sheath_at(inside) == World.SHEATH_PLANK \
			and MachineBase.place_machine("CatBed", inside)
	ok("стенка домика — фон: клетка пустая, в домик встаёт лежанка", bed and World.machines.get(inside) is CatBed)
	remove_machine(inside)


# ------------------------------------------------------------------- АРКА

func _under_tree() -> void:
	var camp: Vector2i = World.beacon_cell
	# Под стволом — арка: клетки пустые, за ними тёмная кора фоном. Ствол начинается выше:
	# по краям — с шестой клетки, посередине — с седьмой.
	var free: bool = true
	for h in HomeYard.ARCH_H:
		for x in range(HomeYard.TRUNK_X.x, HomeYard.TRUNK_X.y + 1):
			var solid_camp: bool = h == 0 and absi(x) == 2   # панель лагеря у края арки
			free = free and World.sheath_at(_at(x, h)) == World.SHEATH_HOLLOW \
					and (World.get_tile_v(_at(x, h)) == IDs.T.AIR or solid_camp)
	ok("под стволом арка в пять клеток (посередине — шесть): пусто, тёмная кора — фоном; выше — кора ствола",
			free and World.is_solid_cell(_at(-2, HomeYard.ARCH_H)) and World.is_solid_cell(_at(2, HomeYard.ARCH_H))
			and not World.is_solid_cell(_at(0, HomeYard.ARCH_H)) and World.is_solid_cell(_at(0, HomeYard.ARCH_H + 1))
			and World.get_tile_v(_at(-2, 0)) == IDs.T.PANEL)
	# Середина лагеря — посреди арки: ядро встаёт туда, как раньше.
	var core: bool = MachineBase.place_machine("RainbowCore", camp)
	ok("ядро встаёт посреди арки", core and World.machines.has(camp))
	remove_machine(camp)
	# Вдоль настила под деревом ходят, как ходили: от правого края арки до левого.
	stand_at_cell(_at(1, 0))
	await wait(0.3)
	var top: Dictionary = {"h": 0.0}
	hold(KEY_A)
	var through: bool = await wait_until(func() -> bool:
		top["h"] = maxf(float(top["h"]), _height())
		return _feet().x <= camp.x - 1, 4.0)
	release(KEY_A)
	ok("под стволом проходят по настилу, не прыгая", through and float(top["h"]) < 0.6,
			"столбец %d, выше настила на %.1f" % [_feet().x - camp.x, float(top["h"])])
	# Котолёту нужно небо над носом: листва и гирлянды кроны не в счёт, кора ствола — в счёт.
	var pad: Vector2i = Game.voyage.find_pad(_at(8, 0))
	ok("площадка под котолёт находится у лагеря, под кроной; под стволом — нет", pad.x >= 0
			and absi(pad.x - camp.x) <= 15 and World.get_tile_v(Vector2i(pad.x, camp.y - 17)) == IDs.T.FOLIAGE
			and Game.voyage._pad_at_column(camp.x, camp.y).x < 0,
			"площадка %s" % (pad - camp))


# ------------------------------------------------------------------ ЛИАНА

func _climb() -> void:
	var camp: Vector2i = World.beacon_cell
	var liana: Vector3i = World.lianas[World._yard_liana]
	ok("лиана у ствола — от макушки до настила", World.liana_len(World._yard_liana) == HomeYard.LIANA_TOP + 1
			and liana.x == camp.x + HomeYard.SHAFT_X and liana.y == camp.y - HomeYard.LIANA_TOP,
			"длина %d, лиана %s" % [World.liana_len(World._yard_liana), str(liana)])
	# Домик стоит на ветке: она идёт от ствола под его пол. Там, где ветку пересекает лиана,
	# ветка — фон (тёмная кора): клетка пустая, лиана не рвётся.
	var cross: Vector2i = _at(HomeYard.SHAFT_X, HomeYard.BRANCH_H)
	var branch: bool = World.get_tile_v(cross) == IDs.T.AIR and World.sheath_at(cross) == World.SHEATH_HOLLOW \
			and World.get_tile_v(_at(-5, HomeYard.BRANCH_H + 1)) == IDs.T.PLANKS
	for x in [-6, -5, -3, -2]:
		branch = branch and World.get_tile_v(_at(int(x), HomeYard.BRANCH_H)) == IDs.T.BARK
	ok("домик стоит на ветке от ствола; там, где ветку пересекает лиана, она — фон: лиана не рвётся", branch)
	# «Вверх» — это ещё и прыжок. Котик бежит и прыгает мимо лианы («вправо» и «вверх» разом) —
	# она его не ловит: лиана висит посреди лагеря, через неё ходят всё время.
	stand_at_cell(_at(HomeYard.SHAFT_X, 0))
	await wait(0.2)
	var x0: float = player.global_position.x
	hold(KEY_D)
	hold(KEY_W)
	await wait(0.85)
	var past: bool = not player.on_liana() and player.global_position.x - x0 > 24.0 and _height() < 4.0
	var past_note: String = "на лиане %s, сдвиг %.0f px, высота %.1f" % [player.on_liana(), player.global_position.x - x0, _height()]
	release(KEY_W)
	release(KEY_D)
	ok("бежит и прыгает мимо лианы под арку — лиана не ловит, за ствол котик не цепляется", past, past_note)
	await wait(0.6)
	# Через лагерь ходят и прыгают, как раньше — тот же ввод, что в сетевом сценарии mp_move:
	# вправо шагом и прыжок пробелом, влево бегом и прыжок клавишей «W». Точка старта — под
	# лианой, между лампой и панелью лагеря.
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	await wait(0.3)
	var span: Dictionary = {"lo": player.global_position.x, "hi": player.global_position.x, "top": 0.0, "liana": false}
	var watch: Callable = func() -> bool:
		span["lo"] = minf(float(span["lo"]), player.global_position.x)
		span["hi"] = maxf(float(span["hi"]), player.global_position.x)
		span["top"] = maxf(float(span["top"]), _height())
		span["liana"] = bool(span["liana"]) or player.on_liana()
		return false
	hold(KEY_D)
	await wait_until(watch, 0.9)
	hold(KEY_SPACE)
	await wait_until(watch, 0.15)
	release(KEY_SPACE)
	await wait_until(watch, 0.6)
	release(KEY_D)
	hold(KEY_A)
	hold(KEY_SHIFT)
	await wait_until(watch, 0.9)
	hold(KEY_W)
	await wait_until(watch, 0.15)
	release(KEY_W)
	await wait_until(watch, 0.7)
	release(KEY_A)
	release(KEY_SHIFT)
	ok("через лагерь ходят и прыгают, как раньше: вправо с прыжком, влево бегом с прыжком «W» — без лианы и ствола",
			float(span["hi"]) - float(span["lo"]) > 60.0 and not bool(span["liana"]) and float(span["top"]) < 4.5,
			"размах %.0f px, выше настила на %.1f, за лиану брался %s" % [float(span["hi"]) - float(span["lo"]),
			float(span["top"]), bool(span["liana"])])
	await wait(0.4)
	stand_at_cell(_at(HomeYard.SHAFT_X, 0))
	# Новичок стоит под лианой с фонарём в лапе, рядом терминал: плашку занял он, а над лианой —
	# клавиша «W».
	player.inv.selected = maxi(0, slot_of(IDs.I.LAMP))
	await wait(0.5)
	ok("стоишь под лианой — над ней клавиша «W»: её видно и тогда, когда рамку «E» занял терминал рядом",
			UI.hud.liana_key_visible() and (UI.hud.mark_key() == "E" or UI.hud.plate_text().contains("лиан")),
			"клавиша лианы %s, рамка «%s», плашка «%s»" % [UI.hud.liana_key_visible(), UI.hud.mark_key(), UI.hud.plate_text()])
	# На телефоне буквы нет — над лианой стрелка вверх: там лезут джойстиком.
	var was_touch: bool = UI.touch_on
	var on_pc: String = UI.hud.liana_key()
	UI.touch_on = true
	await wait(0.2)
	ok("на компьютере над лианой «W», на телефоне — стрелка вверх", on_pc == "W" and UI.hud.liana_key() == HUD.LIANA_ARROW,
			"компьютер «%s», телефон «%s»" % [on_pc, UI.hud.liana_key()])
	UI.touch_on = was_touch
	await wait(0.2)
	var seen0: int = World.explore_cells
	hold(KEY_W)
	var up: bool = await wait_until(func() -> bool: return _height() >= float(HomeYard.TRUNK_TOP) + 0.5,
			float(HomeYard.LIANA_TOP) / 4.0 + 5.0)
	ok("с настила по лиане — до макушки; на лиане клавиши над ней уже нет", up and player.on_liana()
			and not UI.hud.liana_key_visible(), "высота %.1f" % _height())
	hold(KEY_D)
	var on_top: bool = await wait_until(func() -> bool:
		return player.on_ground and HomeYard.top_rect(camp).has_point(World.world_to_cell(player.global_position)), 3.0)
	release(KEY_W)
	# Справа на макушке перила: «вправо» так и зажато — котик не падает с пятнадцати клеток.
	await wait(1.6)
	release(KEY_D)
	ok("шаг с лианы — и котик на макушке; перила справа держат", on_top and player.on_ground
			and HomeYard.top_rect(camp).has_point(World.world_to_cell(player.global_position)),
			"котик в %s, высота %.1f" % [World.world_to_cell(player.global_position) - camp, _height()])
	var opened: int = World.explore_cells - seen0
	ok("с макушки открылась карта — полосой над землёй в обе стороны", opened > 1500 and note_has("макушки")
			and World.is_explored(Vector2i(camp.x - HomeYard.VIEW_HALF + 2, World.surface[camp.x - HomeYard.VIEW_HALF + 2]))
			and World.is_explored(Vector2i(camp.x + HomeYard.VIEW_HALF - 2, World.surface[camp.x + HomeYard.VIEW_HALF - 2])),
			"новых клеток %d" % opened)
	ok("второй раз за тот же заход карта с макушки не открывается", not World.yard_view(World.world_to_cell(player.global_position)))
	# С лианы — в домик: на высоте пола шаг влево.
	stand_at_cell(_at(HomeYard.SHAFT_X, 0))
	await wait(0.2)
	hold(KEY_W)
	await wait_until(func() -> bool: return _height() >= 10.1, 8.0)
	release(KEY_W)
	hold(KEY_A)
	var home: bool = await wait_until(func() -> bool:
		return player.on_ground and _feet() == _at(-7, 9), 4.0)
	release(KEY_A)
	ok("с лианы шаг влево — и котик в домике", home, "котик над клеткой %s" % (_feet() - camp))
	# Спуск на телефоне: джойстик «вниз» отпустили чуть раньше, чем лапы коснулись настила, —
	# котик повис на лиане у самой земли. Слева у лианы столбик заборчика, справа фонарь:
	# джойстик вбок отпускает лиану, и котик сам запрыгивает на ступеньку и уходит. Раньше он
	# так и висел: вбок его гасило, как на высоте, а на ступеньку с лианы он не запрыгивал
	# (плейтест двора на телефоне, декабрь 2026).
	var was_touch2: bool = UI.touch_on
	UI.touch_on = true
	player.auto_step = true
	stand_at_cell(_at(HomeYard.SHAFT_X, 0))
	await wait(0.2)
	hold(KEY_W)
	await wait_until(func() -> bool: return _height() >= 3.0, 4.0)
	release(KEY_W)
	hold(KEY_S)
	await wait_until(func() -> bool: return _height() <= 0.4, 4.0)
	release(KEY_S)
	await wait(0.3)
	var hanging: bool = player.on_liana() and _height() > 0.0
	var down_x: float = player.global_position.x
	hold(KEY_A)
	var walked: bool = await wait_until(func() -> bool:
		return down_x - player.global_position.x > 24.0 and not player.on_liana(), 2.5)
	release(KEY_A)
	UI.touch_on = was_touch2
	ok("телефон: повис на лиане у самой земли — джойстик вбок отпускает её, котик запрыгивает на ступеньку и уходит",
			hanging and walked, "висел у земли %s, сдвиг %.0f px, на лиане %s, высота %.1f" % [hanging,
			down_x - player.global_position.x, player.on_liana(), _height()])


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
	var camp: Vector2i = World.beacon_cell
	var soft: Array = await _drop(8, 12)
	ok("под деревом мягко: упал с двенадцати клеток на настил лагеря — и не ушибся", float(soft[0]) >= 10.0
			and float(soft[1]) == 0.0 and is_equal_approx(player.hp, player.max_hp()) and note_has("мягко"),
			"пролетел %.1f, урон %.0f" % [float(soft[0]), float(soft[1])])
	# Шахта под деревом: листва лежит на настиле, а не на дне колодца.
	for k in 8:
		World.set_tile(camp.x + 8, camp.y + 1 + k, IDs.T.AIR)
	var pit: Array = await _drop(8, 6)
	ok("в вырытой под деревом шахте листвы нет: падать больно", float(pit[0]) >= 12.0 and float(pit[1]) > 0.0,
			"пролетел %.1f, урон %.0f" % [float(pit[0]), float(pit[1])])
	for k in 8:
		World.set_tile(camp.x + 8, camp.y + 1 + k, IDs.T.STEEL if k < 2 else IDs.T.DIRT)
	# За краем лагеря — уже не двор: площадка на той же высоте, а падать больно.
	var far: int = HomeYard.SOFT_X.y + 6
	while far < HomeYard.SOFT_X.y + 30 and World.get_tile(camp.x + far, World.surface[camp.x + far] - 1) != IDs.T.AIR:
		far += 1   # не в воду: над землёй должно быть пусто
	var ground: int = World.surface[camp.x + far]
	for y in range(ground - 16, ground):
		World.set_tile(camp.x + far, y, IDs.T.AIR)
	player.invuln = 0.0
	player.hp = player.max_hp()
	player.last_fall_damage = 0.0
	player.global_position = World.cell_to_world(Vector2i(camp.x + far, ground - 13))
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 6.0)
	await wait(0.1)
	ok("за краем лагеря падать больно, как везде", player.last_fall_damage > 0.0,
			"столбец %d, пролетел %.1f, урон %.0f" % [far, player.last_fall_tiles, player.last_fall_damage])
	player.invuln = 1.0e9
	player.hp = player.max_hp()


# ------------------------------------------------------------ БЛОКИ И РЕЦЕПТЫ

func _wall() -> void:
	var c: Vector2i = _at(7, 3)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	stand_at_cell(_at(7, 0))
	for pair in [[IDs.I.PLANK_WALL, World.SHEATH_PLANK, "дощатая стенка"], [IDs.I.BARK_HOLLOW, World.SHEATH_HOLLOW, "дупло"]]:
		var item: int = int(pair[0])
		player.inv.add(item, 2)
		var slot: int = slot_of(item)
		player.inv.selected = slot
		player._place_sheath(c, player.inv.get_slot(slot))
		var placed: bool = World.sheath_at(c) == int(pair[1]) and player.inv.count_of(item) == 1 \
				and World.get_tile_v(c) == IDs.T.AIR
		var broke: bool = player._break_sheath(c)
		var dropped: bool = false
		for n in scene.get_children():
			if n is ItemEntity and n.item_id == item:
				dropped = true
				n.queue_free()
		ok("%s из лапы ложится фоном и снимается обратно тем же предметом" % String(pair[2]), placed and broke and dropped
				and World.sheath_at(c) == World.SHEATH_NONE and World.sheath_item(int(pair[1])) == item,
				"легла %s, снялась %s, выпала %s" % [placed, broke, dropped])
	ok("обычная обшивка возвращается обшивкой", World.sheath_item(World.SHEATH_BACK) == IDs.I.SHEATH)
	var drops: bool = true
	for pair in [[IDs.T.BARK, IDs.I.BARK], [IDs.T.FOLIAGE, IDs.I.FOLIAGE], [IDs.T.PLANKS, IDs.I.PLANKS],
			[IDs.T.ROOF, IDs.I.ROOF], [IDs.T.GARLAND, IDs.I.GARLAND]]:
		drops = drops and DB.tile_drop(int(pair[0])) == int(pair[1]) \
				and DB.item_place(int(pair[1])) == "tile:%d" % int(pair[0])
	ok("блоки дерева снимаются и ставятся: каждый отдаёт сам себя", drops)
	# Редактор карты: кисть-фон кладёт свой код, а не обшивку комнаты.
	ok("кисть редактора знает код фона: стенка — 2, дупло — 3, обшивка — 1",
			EditorPalette.sheath_code(EditorPalette.item(IDs.I.PLANK_WALL)) == World.SHEATH_PLANK
			and EditorPalette.sheath_code(EditorPalette.item(IDs.I.BARK_HOLLOW)) == World.SHEATH_HOLLOW
			and EditorPalette.sheath_code(EditorPalette.item(IDs.I.SHEATH)) == World.SHEATH_BACK)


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
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.BARK_HOLLOW), null)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.FOLIAGE), null)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.GARLAND), null)
	ok("бревно → две коры, кора → четыре дупла, цветок → две листвы, фонарь с цветком → гирлянда",
			player.inv.count_of(IDs.I.BARK) == 2 and player.inv.count_of(IDs.I.BARK_HOLLOW) == 5
			and player.inv.count_of(IDs.I.FOLIAGE) == 3 and player.inv.count_of(IDs.I.GARLAND) == 2
			and player.inv.count_of(IDs.I.LOG) == 0 and player.inv.count_of(IDs.I.FLOWER) == 0,
			"коры %d, дупел %d, листвы %d, гирлянд %d" % [player.inv.count_of(IDs.I.BARK), player.inv.count_of(IDs.I.BARK_HOLLOW),
			player.inv.count_of(IDs.I.FOLIAGE), player.inv.count_of(IDs.I.GARLAND)])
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
	ok("дом на виду: туман не затемняет двор и лагерь — от края до края кроны и настила",
			fog != null and lit.has_area() and fog.home_rect() == lit
			and lit.has_point(World.cell_to_world(_at(-15, 20))) and lit.has_point(World.cell_to_world(_at(17, 2)))
			and not lit.has_point(World.cell_to_world(_at(-40, 2)))
			and not lit.has_point(Vector2(lit.position.x + 16.0, float((World.H - 2) * World.TILE))), str(lit))
	# Первый кадр новой игры: общий план, потом камера подъезжает к котику.
	var vz: ViewZoom = player.view_zoom
	var hud = UI.hud
	if vz == null:
		ok("у героя есть камера с зумом", false)
		return
	player.global_position = World.spawn_point
	var zoom0: float = vz.target
	vz.intro(World.cell_to_world(_at(HomeYard.INTRO_X, HomeYard.INTRO_H)) - player.global_position)
	await wait(0.3)
	ok("показ двора: общий план, камера смотрит на середину дерева, подсказка управления ждёт", vz.intro_on()
			and is_equal_approx(vz.camera.zoom.x, ViewZoom.INTRO_FROM) and vz.position.y < -100.0 and vz.position.x > 30.0
			and hud._yard_intro_on(), "зум %.2f, сдвиг %s" % [vz.camera.zoom.x, vz.position])
	await wait(ViewZoom.INTRO_HOLD + ViewZoom.INTRO_TIME + 0.4)
	ok("показ окончен: камера у котика, зум — прежний, в профиль ничего не записано", not vz.intro_on()
			and is_equal_approx(vz.camera.zoom.x, zoom0) and is_zero_approx(vz.position.x) and vz.target == zoom0
			and vz._save_t < 0.0 and not hud._yard_intro_on(), "зум %.2f из %.2f, сдвиг %s" % [vz.camera.zoom.x, zoom0, vz.position])
	vz.intro(Vector2(60.0, -140.0))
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
	# Кору из середины ствола вынули (комната в стволе, #1471): дерево узнаётся по рисунку.
	var cell: Vector2i = _at(0, HomeYard.STAND_H[1])
	World.set_tile(cell.x, cell.y, IDs.T.AIR)
	await wait(0.8)
	var fog: FogLayer = _fog()
	ok("кору из середины ствола вынули — дерево узнаётся по рисунку: лиана висит, под деревом мягко, двор на виду",
			World.yard_stands() and World.liana_len(World._yard_liana) == HomeYard.LIANA_TOP + 1
			and World.yard_soft(_at(8, -1)) and World.yard_lit_rect().has_area() and fog != null
			and fog.home_rect().has_area())
	World.set_tile(cell.x, cell.y, IDs.T.BARK)
	# Дерево сняли целиком — как в файле, записанном до двора.
	var kept: Dictionary = {}
	var rect: Rect2i = HomeYard.rect(World.beacon_cell)
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if HomeYard.tile_of(HomeYard.char_at(World.beacon_cell, Vector2i(x, y))) >= 0:
				kept[Vector2i(x, y)] = World.get_tile(x, y)
				World.set_tile(x, y, IDs.T.AIR)
	await wait(0.8)
	ok("дерево сняли целиком (или файл записан до двора): лианы, вида с макушки, мягкой листвы и светлой рамки нет",
			not World.yard_stands() and World.liana_len(World._yard_liana) == 0
			and not World.liana_at(World.cell_to_world(_at(HomeYard.SHAFT_X, 5)))
			and not World.yard_soft(_at(8, -1)) and not World.yard_lit_rect().has_area()
			and fog != null and not fog.home_rect().has_area())
	World._yard_viewed = false
	ok("с макушки без дерева карта не открывается", not World.yard_view(_at(-1, 15)))
	for c in kept:
		World.set_tile(c.x, c.y, int(kept[c]))
	await wait(0.8)
	ok("дерево вернули — лиана снова висит, под деревом снова мягко, двор снова на виду", World.yard_stands()
			and World.liana_len(World._yard_liana) == HomeYard.LIANA_TOP + 1 and World.yard_soft(_at(8, -1))
			and fog != null and fog.home_rect().has_area())


# --------------------------------------------------------------- ДРУГИЕ МИРЫ

func _other_worlds() -> void:
	World.yard_skip = true
	_make(_seed0)
	var chapter: bool = not World.yard_stands() and World.get_tile_v(_at(0, 6)) != IDs.T.BARK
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


## Соседние сиды: дерево встаёт целиком, лиана — до настила.
func _seeds() -> void:
	var bad: Array = []
	for k in [1, 2, 3]:
		var s: int = _seed0 + int(k)
		regen_world(s)
		var wrong: Array = _picture_errors(World.beacon_cell)
		if not World.yard_stands() or World.liana_len(World._yard_liana) != HomeYard.LIANA_TOP + 1 or not wrong.is_empty():
			bad.append("%d: %s" % [s, str(wrong.slice(0, 3))])
	ok("на соседних сидах дерево встаёт целиком, лиана — до настила", bad.is_empty(), str(bad))
