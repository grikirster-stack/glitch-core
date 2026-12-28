extends ScenarioBase
## Динамит и атомная бомба (ADR-035, #1527; docs/adr/0035-blast.md). Просьба детей: «очень сильно
## дорогой динамит и крайне дорогую атомную бомбу, чтоб после неё возникали интересные предметы».
## Рамки владельца: без страшного, без вреда чужим постройкам, цена выше любой выгоды.
##  * данные: заряды — постройки, атомное стекло — блок; рецепты из редкого, строки открываются
##    серой и динамитом; 37 и 177 клеток у малых взрывов, 7123 у большого; что взрыв берёт, а что нет; предметов с
##    динамита не больше, чем серы в нём самом;
##  * динамит: E поджигает фитиль (плашка, отсчёт, слова герою), горящий не забрать, ещё раз E —
##    потушить; взрыв через 3 с выбивает всё мягкое в круге, крепкое и сундук с опорой целы,
##    предмет падает с каждой третьей клетки; героя подбросило, здоровье прежнее;
##  * мягкая посадка: без волны падение с 12 клеток ранит, после волны — нет;
##  * луч зажёгся на заряде — фитиль горит; взрыв соседа поджигает заряд коротким фитилём;
##  * атомная бомба: земля и песок уплотняются, ничего не выпадает; внизу пять клеток атомного
##    стекла, песок края — стекло, в камне — шесть жил кристалла и восемь клеток обсидиана; тот же
##    взрыв — тот же след; героя в круге подбросило и не ранило; атомное стекло копается и ставится;
##  * где нельзя: у домов котиков и у Большого дерева заряд не ставится и не загорается;
##  * выделенный сервер: рядом чужой сундук — отказ с ником; хозяйка, друг хозяйства, вышедший
##    срок и своя игра — можно; луч отвечает за поставившего;
##  * заряд на плоту в озере и посреди лавы рвёт породу, как на суше: вода до порции и рыба — на дне воронки, сток
##    успокаивается сразу; пруд с постройкой на берегу стоит; две бомбы подряд обе снимают туман;
##  * запись сети и сохранение; опора растений и могилок; тени бегут от грохота.

const ANNA: int = 7401
const BORIS: int = 7402
const T0: int = 1900000000
const DAY: int = NetLapse.DAY_SEC
const HINT_IDLE: String = "[E] или луч — поджечь · взрыв через 3 с · [X] — забрать"
const HINT_LIT: String = "Фитиль горит: 3 с · [E] — потушить"
const NO_HOMES: String = "Здесь взрывать нельзя: рядом дома котиков."
const NO_YARD: String = "У Большого дерева взрывать нельзя: это дом."
const NO_ANNA: String = "Рядом постройки котика Аня: здесь взрывать нельзя."
const NO_FOREIGN: String = "Рядом чужие постройки: здесь взрывать нельзя."

var _seed0: int = 0
var _time0: float = 0.0
var _uid0: int = 0
var _nick0: String = ""
var _parked0: Dictionary = {}
var _next_x: int = 0
var _step: int = 1


func run() -> void:
	_seed0 = World.world_seed
	_time0 = Game.time_of_day
	_uid0 = int(player.net_uid)
	_nick0 = String(player.nick)
	_parked0 = Net.parked.duplicate(true)
	Game.time_of_day = 0.3
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	_next_x = World.W / 2 + 70
	await wait(0.3)
	_data()
	await _dynamite()
	await _soft_landing()
	await _beam_and_chain()
	await _bomb()
	await _refusals()
	await _server()
	_state()
	_guards()
	await _set_notes()
	await _wide_bomb()
	await _surface_crater()
	await _lake_and_lava()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКИ

## Каменный куб half клеток во все стороны: в стороне от лагеря и домов, глубоко под землёй.
## Постройки внутри убраны. Центр куба.
func _arena(half: int) -> Vector2i:
	var c: Vector2i = Vector2i(-1, -1)
	for _try in 40:
		var x: int = _next_x
		_next_x += _step * 6
		if x - half < 4 or x + half >= World.W - 4:
			# Справа место кончилось — ищем слева от лагеря.
			_step = -1
			_next_x = World.W / 2 - 70
			continue
		var y: int = mini(World.surface[x] + 34, World.H - half - 6)
		if Blast.refusal_pack(Vector2i(x, y), Balance.BOMB_RADIUS + half, 0) == "":
			c = Vector2i(x, y)
			_next_x = x + _step * (2 * half + 8)
			break
	if c.x < 0:
		ok("нашлось место для площадки в стороне от домов", false)
		return Vector2i(World.W / 2 + 70, World.H - half - 6)
	_fill(c, half)
	return c


func _fill(c: Vector2i, half: int) -> void:
	for y in range(c.y - half, c.y + half + 1):
		for x in range(c.x - half, c.x + half + 1):
			var cell: Vector2i = Vector2i(x, y)
			if World.machines.has(cell):
				remove_machine(cell)
			World.set_tile(x, y, IDs.T.STONE)


## Клетки круга, которые взрыв заряда из клетки c должен выбить: блок мягкий и это не опора
## постройки (сам заряд к взрыву из мира уже убран — клетка под ним выбивается).
func _soft_in_disc(c: Vector2i, r: int) -> Array:
	var out: Array = []
	for cell in Blast.disc(c, r):
		var above: Vector2i = cell + Vector2i(0, -1)
		if Blast.soft_tile(World.get_tile_v(cell)) and (above == c or not World.machines.has(above)):
			out.append(cell)
	return out


func _all_air(cells: Array) -> bool:
	for cell in cells:
		if World.get_tile_v(cell) != IDs.T.AIR:
			return false
	return true


func _sum(counts: Dictionary) -> int:
	var n: int = 0
	for k in counts:
		n += int(counts[k])
	return n


## Сколько строк ленты со словами part.
func _notes(part: String) -> int:
	var n: int = 0
	for row in UI.hud.notes:
		if String(row.get("text", "")).contains(part):
			n += 1
	return n


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.1)
	release(KEY_E)
	await wait(0.15)


## Плашка HUD, когда она начнётся словами start. Её пишет кадр отрисовки, а сценарий идёт по
## кадрам физики: на занятой машине плашка отстаёт на кадр-другой.
func _hint_when(start: String) -> String:
	await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with(start), 1.5)
	return String(UI.hud.hint_text)


## Плашка горящего динамита: «Фитиль горит: N с · [E] — потушить», N — секунды до взрыва.
func _counts_down(hint: String) -> bool:
	var left: int = int(hint.trim_prefix("Фитиль горит: ").get_slice(" ", 0))
	return hint.begins_with("Фитиль горит: ") and hint.ends_with(" с · [E] — потушить") \
			and left >= 1 and left <= int(Balance.DYNAMITE_FUSE)


func _as(uid: int) -> void:
	player.net_uid = uid
	player.nick = "Аня" if uid == ANNA else "Борис"


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var dyn: Dictionary = DB.find_recipe_for(IDs.I.DYNAMITE)
	var bomb: Dictionary = DB.find_recipe_for(IDs.I.ATOM_BOMB)
	ok("динамит и бомба — постройки, атомное стекло — блок, который светится",
			DB.item_place(IDs.I.DYNAMITE) == "machine:Dynamite" and DB.item_place(IDs.I.ATOM_BOMB) == "machine:AtomBomb"
			and MachineBase.machine_item_id("Dynamite") == IDs.I.DYNAMITE and MachineBase.machine_item_id("AtomBomb") == IDs.I.ATOM_BOMB
			and DB.item_place(IDs.I.ATOM_GLASS) == "tile:%d" % IDs.T.ATOM_GLASS and DB.tile_drop(IDs.T.ATOM_GLASS) == IDs.I.ATOM_GLASS
			and DB.tile_solid(IDs.T.ATOM_GLASS) and DB.tile_light(IDs.T.ATOM_GLASS) > 0.0 and not World.is_diggable(IDs.T.ATOM_GLASS))
	var dyn_in: Dictionary = dyn.get("in", {})
	var bomb_in: Dictionary = bomb.get("in", {})
	ok("рецепты из редкого: динамит — сера, уголь и кристаллы; бомба — динамит, железо и кристаллы без Радужного ядра",
			int(dyn_in.get(IDs.I.SULFUR, 0)) == Balance.DYNAMITE_SULFUR and int(dyn_in.get(IDs.I.COAL, 0)) == Balance.DYNAMITE_COAL
			and int(dyn_in.get(IDs.I.CRYSTAL, 0)) == Balance.DYNAMITE_CRYSTAL
			and int(bomb_in.get(IDs.I.DYNAMITE, 0)) == Balance.BOMB_DYNAMITE
			and int(bomb_in.get(IDs.I.IRON_INGOT, 0)) == Balance.BOMB_IRON and not bomb_in.has(IDs.I.RAINBOW_CORE)
			and int(bomb_in.get(IDs.I.CRYSTAL, 0)) == Balance.BOMB_CRYSTAL and dyn_in.size() == 3 and bomb_in.size() == 3
			and CraftCats.known(IDs.I.DYNAMITE) and CraftCats.known(IDs.I.ATOM_BOMB), "%s · %s" % [str(dyn_in), str(bomb_in)])
	var bag: Inventory = player.inv
	player.inv = Inventory.new()
	for id in bomb_in:
		player.inv.add(id, int(bomb_in[id]))
	var ready: bool = InvOps.craft_check(player, bomb).get("code") == "ok"
	var bombs0: int = player.inv.count_of(IDs.I.ATOM_BOMB)
	if ready:
		InvOps.do_craft(player, bomb, null)
	var paid: bool = true
	for id in bomb_in:
		paid = paid and player.inv.count_of(id) == 0
	ok("в игре одна бомба крафтится без ядра и тратит ровно указанные материалы",
			ready and paid and player.inv.count_of(IDs.I.ATOM_BOMB) == bombs0 + 1)
	player.inv = bag
	# Динамит — вход рецепта бомбы: подсказка «как добыть» под ним — одна строка, и она влезает.
	var how: String = ItemNotes.how_to_get(IDs.I.DYNAMITE)
	ok("как добыть динамит — одной строкой не длиннее %d знаков" % ItemNotes.SOURCE_MAX,
			how == "сделай лапками: сера ×12, уголь ×8, кристалл глитча ×6" and how.length() <= ItemNotes.SOURCE_MAX, how)
	var seen0: Dictionary = player.inv.seen_items
	player.inv.seen_items = {}
	var hidden: bool = not DB.recipe_unlocked(dyn, player) and not DB.recipe_unlocked(bomb, player)
	player.inv.seen_items = {IDs.I.SULFUR: true}
	var by_sulfur: bool = DB.recipe_unlocked(dyn, player) and not DB.recipe_unlocked(bomb, player)
	player.inv.seen_items = {IDs.I.DYNAMITE: true}
	var by_dynamite: bool = DB.recipe_unlocked(bomb, player)
	player.inv.seen_items = seen0
	ok("строка динамита появляется с первой серой, строка бомбы — с первым динамитом", hidden and by_sulfur and by_dynamite,
			"скрыты %s, сера %s, динамит %s" % [str(hidden), str(by_sulfur), str(by_dynamite)])
	var ring: int = Blast.ring(Vector2i.ZERO, Balance.BOMB_RADIUS).size()
	ok("круг динамита — 37 клеток, малой бомбы — 177, край следа — 48; сетевой круг шире малого",
			Blast.offsets(Balance.DYNAMITE_RADIUS).size() == 37 and Blast.offsets(Balance.BOMB_RADIUS).size() == 177 and ring == 48
			and Blast.offsets(Balance.BOMB_NET_RADIUS).size() > 2 * 177,
			"%d, %d, %d, сетевой %d" % [Blast.offsets(Balance.DYNAMITE_RADIUS).size(), Blast.offsets(Balance.BOMB_RADIUS).size(), ring,
					Blast.offsets(Balance.BOMB_NET_RADIUS).size()])
	var wide: int = Blast.bomb_radius()
	var span: int = 2 * wide + 1
	ok("свободный мир: неглубокий след примерно в четверть карты",
			absi(span * 4 - World.W) <= 4 and Blast.offsets(wide).size() == 7123
			and Blast.ring(Vector2i.ZERO, wide).size() == 340 and Blast.depth(wide) == 28,
			"%d из %d клеток, глубина %d" % [span, World.W, Blast.depth(wide)])
	var takes: bool = true
	for t in [IDs.T.STONE, IDs.T.DIRT, IDs.T.GRASS, IDs.T.SAND, IDs.T.SANDSTONE, IDs.T.COAL_ORE, IDs.T.COPPER_ORE,
			IDs.T.IRON_ORE, IDs.T.SULFUR_ORE, IDs.T.FOSSIL, IDs.T.LOG, IDs.T.PLANKS, IDs.T.GLASS, IDs.T.DOOR,
			IDs.T.LIGHT_CRYSTAL, IDs.T.ATOM_GLASS]:
		takes = takes and Blast.soft_tile(int(t))
	var spares: bool = true
	for t in [IDs.T.AIR, IDs.T.WATER, IDs.T.LAVA, IDs.T.BEDROCK, IDs.T.STEEL, IDs.T.PANEL, IDs.T.TERMINAL,
			IDs.T.ROOM_PANEL, IDs.T.AIRLOCK, IDs.T.STEEL_WALL, IDs.T.LIGHT_DOOR, IDs.T.OBSIDIAN, IDs.T.CRYSTAL_ORE,
			IDs.T.RELAY_CORE]:
		spares = spares and not Blast.soft_tile(int(t))
	ok("взрыв берёт мягкое (порода, руда, доски, стекло), а крепкое, воду и лаву — нет", takes and spares,
			"берёт %s, не берёт %s" % [str(takes), str(spares)])
	var drops: int = Blast.offsets(Balance.DYNAMITE_RADIUS).size() / Balance.DYNAMITE_DROP_EVERY
	ok("без халявы: предметов с динамита не больше, чем серы в нём самом; находок бомбы — меньше клеток края",
			drops <= Balance.DYNAMITE_SULFUR and Balance.BOMB_TROPHIES + Balance.BOMB_CRYSTALS + Balance.BOMB_OBSIDIAN < ring,
			"предметов %d, серы %d" % [drops, Balance.DYNAMITE_SULFUR])
	var how_dyn: String = " ".join(ItemNotes.howto(IDs.I.DYNAMITE))
	var how_bomb: String = " ".join(ItemNotes.howto(IDs.I.ATOM_BOMB))
	ok("у зарядов и стекла есть «что это», шаги с числами из баланса и где взять стекло",
			ItemNotes.about(IDs.I.DYNAMITE) != "" and ItemNotes.about(IDs.I.ATOM_BOMB) != "" and ItemNotes.about(IDs.I.ATOM_GLASS) != ""
			and ItemNotes.source(IDs.I.ATOM_GLASS).contains("след") and how_dyn.contains("горит 3 с")
			and how_dyn.contains("шириной 7 клеток") and how_dyn.contains("с одной из 3") and how_bomb.contains("горит 6 с")
			and how_bomb.contains("шириной %d клеток" % span) and " ".join(ItemNotes.howto(IDs.I.ATOM_GLASS)).contains("не больше 5 блоков"),
			how_dyn)


# ------------------------------------------------------------------ ДИНАМИТ

func _dynamite() -> void:
	var r: int = Balance.DYNAMITE_RADIUS
	var c: Vector2i = _arena(8)
	# Зал героя справа от заряда; в круге — сундук с яблоками на камне и крепкие блоки.
	clear_cells(c + Vector2i(1, -1), c + Vector2i(2, 0))
	var charge: Dynamite = put_machine("Dynamite", c, 0) as Dynamite
	var chest_c: Vector2i = c + Vector2i(-2, 0)
	var chest: Chest = put_machine("Chest", chest_c, 0) as Chest
	chest.receive_item(IDs.I.APPLE, 5)
	var hard: Dictionary = {c + Vector2i(0, -2): IDs.T.CRYSTAL_ORE, c + Vector2i(0, 2): IDs.T.OBSIDIAN,
			c + Vector2i(-1, -2): IDs.T.ROOM_PANEL, c + Vector2i(1, 2): IDs.T.STEEL_WALL}
	for cell in hard:
		World.set_tile(cell.x, cell.y, int(hard[cell]))
	World.set_tile(c.x - 1, c.y + 1, IDs.T.COAL_ORE)
	await wait(0.2)
	var soft: Array = _soft_in_disc(c, r)
	stand_at_cell(c + Vector2i(1, 0))
	player.inv.selected = empty_slot()
	aim(charge.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	var hint: String = await _hint_when("[E] — поджечь")
	ok("у динамита плашка зовёт поджечь фитиль и говорит, как забрать",
			String(tg.get("kind", "")) == player.ET_LOGIC and tg.get("node") == charge and hint == HINT_IDLE, hint)
	await _tap_e()
	hint = await _hint_when("Фитиль горит")
	ok("E поджигает фитиль: на плашке отсчёт, герою сказано отбежать", charge.lit() and _counts_down(hint)
			and _notes("Фитиль горит! Отбеги: взрыв через 3 с.") == 1, hint)
	var had: int = player.inv.count_of(IDs.I.DYNAMITE)
	player._try_pickup(c)
	ok("горящий заряд не забрать: сначала потушить — и кнопки «забрать» у него нет", World.machines.get(c) == charge
			and player.inv.count_of(IDs.I.DYNAMITE) == had and _notes("Фитиль горит: сначала потуши его") == 1
			and charge.pickup_denied() != "" and not UI.hud._can_show_pickup(charge))
	await _tap_e()
	hint = await _hint_when("[E] — поджечь")
	ok("ещё раз E — фитиль потушен, заряд снова можно забрать", not charge.lit() and charge.pickup_denied() == ""
			and _notes("Фитиль потушен.") == 1 and hint == HINT_IDLE, hint)
	var hp0: float = player.hp
	var tosses0: int = player.blast_tosses
	var blasts0: int = Blast.count
	var fx0: int = UI.world_fx.stat_blasts if UI.world_fx != null else 0
	# Держать E дольше, чем разбирают постройку: фитиль загорается один раз и горит дальше.
	var t0: float = now()
	hold(KEY_E)
	await wait(Player.DISMANTLE_HOLD + 0.3)
	release(KEY_E)
	ok("держать E — фитиль зажжён один раз: долгое E заряд не тушит и не разбирает", charge.lit() and charge.lights == 2
			and World.machines.get(c) == charge and player.inv.count_of(IDs.I.DYNAMITE) == had, "зажигали %d раз" % charge.lights)
	var boom: bool = await wait_until(func() -> bool: return Blast.count > blasts0, Balance.DYNAMITE_FUSE + 2.0)
	var took: float = now() - t0
	var res: Dictionary = Blast.last
	var up: float = player.vel.y
	var shield: float = player.blast_soft
	ok("фитиль догорел за три секунды — взрыв, заряда больше нет", boom and not World.machines.has(c)
			and absf(took - Balance.DYNAMITE_FUSE) < 0.7, "через %.2f с" % took)
	ok("выбито всё мягкое в круге", boom and int(res.get("broken", -1)) == soft.size() and _all_air(soft),
			"выбито %d из %d" % [int(res.get("broken", -1)), soft.size()])
	var kept: bool = true
	for cell in hard:
		kept = kept and World.get_tile_v(cell) == int(hard[cell])
	ok("крепкое осталось: жила кристалла, обсидиан, панель базы, стальная стена", kept)
	ok("сундук цел, яблоки в нём, камень под ним на месте", World.machines.get(chest_c) == chest
			and chest_count(chest, IDs.I.APPLE) == 5 and World.get_tile_v(chest_c + Vector2i(0, 1)) == IDs.T.STONE)
	var fell: Dictionary = res.get("dropped", {})
	ok("предмет упал с каждой третьей выбитой клетки — камень и уголь, остальное в пыль",
			_sum(fell) == soft.size() / Balance.DYNAMITE_DROP_EVERY and _sum(fell) > 0 and fell.has(IDs.I.STONE),
			"упало %d из %d: %s" % [_sum(fell), soft.size(), str(fell)])
	await wait(1.5)
	ok("героя рядом подбросило — и не ранило: здоровье прежнее, посадка мягкая", player.blast_tosses == tosses0 + 1
			and up < -60.0 and shield > 0.0 and player.hp == hp0 and not player.dead,
			"скорость вверх %.0f, здоровье %.0f → %.0f" % [-up, hp0, player.hp])
	ok("взрыв показан вспышкой в мире", UI.world_fx == null or UI.world_fx.stat_blasts == fx0 + 1)
	remove_machine(chest_c)


# ------------------------------------------------------------------ МЯГКАЯ ПОСАДКА

func _soft_landing() -> void:
	var c: Vector2i = _arena(9)
	# Шахта шириной в три клетки: с 12 клеток на камень.
	clear_cells(c + Vector2i(-1, -8), c + Vector2i(1, 7))
	var floor_y: int = c.y + 8
	player.hp = Player.MAX_HP
	player.blast_soft = 0.0
	await _fall(c.x, floor_y, 12)
	var hurt: float = player.last_fall_damage
	player.hp = Player.MAX_HP
	var soft0: int = player.blast_soft_landings
	player.blast_shield(player.global_position, 8.0)
	var armed: bool = player.blast_soft > 0.0
	await _fall(c.x, floor_y, 12)
	ok("после взрывной волны падение с 12 клеток не ранит (без волны — ранит)", hurt > 0.0 and armed
			and player.last_fall_damage == 0.0 and player.hp == Player.MAX_HP and player.blast_soft_landings == soft0 + 1
			and note_has("Взрывная волна опустила мягко: с 12 клеток"), "без волны −%.0f, с волной −%.0f" % [hurt, player.last_fall_damage])
	player.blast_soft = 0.0
	player.blast_shield(player.global_position + Vector2(200.0, 0.0), 100.0)
	ok("волна дальнего взрыва героя не касается", player.blast_soft == 0.0)


## Уронить героя с n клеток над полом шахты в столбце x и дождаться приземления.
func _fall(x: int, floor_y: int, n: int) -> void:
	player.global_position = Vector2(float(x * World.TILE) + 8.0, float((floor_y - n) * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	player.on_ground = false
	player.invuln = 0.0
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.3)


# ------------------------------------------------------------------ ЛУЧ И ЦЕПОЧКА

func _beam_and_chain() -> void:
	var c: Vector2i = _arena(9)
	# Коридор: горелка слева светит вправо в первый заряд; второй — через клетку от него.
	clear_cells(c + Vector2i(-4, 0), c + Vector2i(2, 0))
	var first: Dynamite = put_machine("Dynamite", c, 0) as Dynamite
	var second: Dynamite = put_machine("Dynamite", c + Vector2i(2, 0), 0) as Dynamite
	await wait(0.3)
	var calm: bool = not first.lit() and not second.lit()
	var burner: Burner = put_burner(c + Vector2i(-4, 0), IDs.I.COAL, 0)
	World.beams.rebuild()
	var blasts0: int = Blast.count
	await wait(0.4)
	ok("луч зажёгся на заряде — фитиль загорелся; сосед пока спокоен", calm and burner != null and first.lit()
			and first.beam_on and not second.lit(), "первый %s, второй %s" % [str(first.lit()), str(second.lit())])
	var one: bool = await wait_until(func() -> bool: return Blast.count > blasts0, Balance.DYNAMITE_FUSE + 2.0)
	var chained: int = int(Blast.last.get("chained", 0))
	var short_fuse: bool = is_instance_valid(second) and second.lit() and second.fuse_left <= Balance.BLAST_CHAIN_FUSE + 0.01
	var t0: float = now()
	var two: bool = await wait_until(func() -> bool: return Blast.count > blasts0 + 1, 2.0)
	ok("взрыв соседа поджигает заряд коротким фитилём: ряд хлопает по очереди", one and chained == 1 and short_fuse and two
			and now() - t0 <= Balance.BLAST_CHAIN_FUSE + 0.6 and not World.machines.has(c) and not World.machines.has(c + Vector2i(2, 0)),
			"зажжено %d, второй через %.2f с" % [chained, now() - t0])
	ok("горелка рядом цела", World.machines.get(c + Vector2i(-4, 0)) == burner and is_instance_valid(burner))
	remove_machine(c + Vector2i(-4, 0))


# ------------------------------------------------------------------ АТОМНАЯ БОМБА

func _bomb() -> void:
	var r: int = Balance.BOMB_RADIUS
	var c: Vector2i = _arena(12)
	var first: Dictionary = await _bomb_once(c, false)
	var res: Dictionary = first["res"]
	var delta: Dictionary = first["delta"]
	var circle: int = Blast.offsets(Balance.DYNAMITE_RADIUS).size()
	var torn: int = int(res.get("broken", 0))
	var heap: int = (torn + Balance.BOMB_PRESS - 1) / Balance.BOMB_PRESS
	var opened: int = (delta["removed"] as Array).size() - (delta["settled"] as Array).size()
	# Глухой камень: завалу лететь некуда. Раньше волна здесь только меняла породу на месте,
	# и динамит рядом выбивал больше (плейтест владельца: «под землёй вообще не очень»).
	ok("атомная бомба в глухом камне: полость больше круга динамита, из трёх блоков один спрессован в завал, жила не висит",
			bool(first["boom"]) and torn > 2 * circle and torn <= Balance.BOMB_ROCKFALL and opened > circle
			and opened == torn - heap and bool(first["materials"])
			and (res.get("dropped", {}) as Dictionary).is_empty() and int(res.get("compacted", 0)) >= 2,
			"оторвано %d, полость %d клеток (круг динамита %d), в завале %d, уплотнено %d" % [
					torn, opened, circle, heap, int(res.get("compacted", 0))])
	var area_now: Dictionary = first["area"]
	var glass_seen: bool = true
	for cell: Vector2i in area_now:
		if int(area_now[cell]) == IDs.T.ATOM_GLASS:
			glass_seen = glass_seen and _open_side(cell)
	ok("на виду в полости — пять клеток атомного стекла", glass_seen and int(res.get("trophy", 0)) == Balance.BOMB_TROPHIES
			and _count(area_now, IDs.T.ATOM_GLASS) == Balance.BOMB_TROPHIES, "стекла %d" % _count(area_now, IDs.T.ATOM_GLASS))
	var ring_now: Dictionary = first["ring"]
	ok("песок края сплавился в стекло", int(first["sand"]) > 0 and int(res.get("glass", 0)) == int(first["sand"])
			and _count(ring_now, IDs.T.GLASS) == int(first["sand"]) and _count(ring_now, IDs.T.SAND) == 0,
			"песка было %d, стекла %d" % [int(first["sand"]), _count(ring_now, IDs.T.GLASS)])
	ok("в стенках полости — шесть жил кристалла глитча и восемь клеток обсидиана",
			int(res.get("crystals", 0)) == Balance.BOMB_CRYSTALS and int(res.get("obsidian", 0)) == Balance.BOMB_OBSIDIAN
			and _count(area_now, IDs.T.CRYSTAL_ORE) == Balance.BOMB_CRYSTALS and _count(area_now, IDs.T.OBSIDIAN) == Balance.BOMB_OBSIDIAN,
			"кристаллов %d, обсидиана %d" % [_count(area_now, IDs.T.CRYSTAL_ORE), _count(area_now, IDs.T.OBSIDIAN)])
	var again: Dictionary = await _bomb_once(c, false)
	ok("тот же взрыв в том же месте — та же полость и тот же след: клетки выбирает не случай", bool(again["boom"])
			and (again["area"] as Dictionary) == area_now and (again["ring"] as Dictionary) == ring_now)
	# Та же площадка заново, герой — в трёх клетках от бомбы.
	var hp0: float = player.hp
	var tosses0: int = player.blast_tosses
	var glances0: int = player.blast_glances
	var second: Dictionary = await _bomb_once(c, true)
	# Через секунду трясучка от толчка уже прошла: смещение камеры — это взгляд на взрыв.
	await wait(1.0)
	var look: Vector2 = player.camera.offset if player.camera != null else Vector2.ZERO
	var to_blast: Vector2 = (World.cell_to_world(c) as Vector2) - player.global_position
	# Малая волна: камера сдвигается к взрыву, но не отъезжает — зум игрока прежний.
	var looked: bool = player.blast_glances == glances0 + 1 and look.length() > 1.0 and look.dot(to_blast) > 0.0 \
			and player.view_zoom != null and is_equal_approx(player.camera.zoom.x, player.view_zoom.current)
	await wait(1.5)
	ok("героя в трёх клетках от бомбы подбросило — здоровье прежнее",
			bool(second["boom"]) and player.blast_tosses == tosses0 + 1 and player.hp == hp0 and not player.dead,
			"здоровье %.0f → %.0f, падал %.1f клеток" % [hp0, player.hp, player.last_fall_tiles])
	await wait(1.8)
	ok("камера на три секунды показала атомный взрыв и вернулась к герою", looked and player.camera != null
			and player.camera.offset == Vector2.ZERO, "смещение через секунду %s, к взрыву %s" % [str(look), str(to_blast)])
	# Камера стоит на месте, когда игрок просил меньше мерцания, и когда взрыв слишком далеко.
	var calm0: bool = GlitchFx.calm
	var glances1: int = player.blast_glances
	GlitchFx.calm = true
	player.blast_glance(player.global_position + Vector2(64.0, 0.0))
	GlitchFx.calm = calm0
	player.blast_glance(player.global_position + Vector2(100000.0, 0.0))
	ok("в режиме «Меньше глитча и мерцания» и на далёкий взрыв камера не смотрит", player.blast_glances == glances1)
	# Широкая волна (159 клеток) шире экрана: на время взгляда камера ещё и отъезжает до самого
	# дальнего зума, потом возвращается к зуму игрока. Зум игрока и профиль не меняются.
	var zoom0: float = player.view_zoom.current if player.view_zoom != null else 0.0
	var target0: float = player.view_zoom.target if player.view_zoom != null else 0.0
	player.blast_glance(player.global_position + Vector2(64.0, 0.0), true)
	await wait(1.0)
	var far: float = player.camera.zoom.x if player.camera != null else 0.0
	await wait(Player.GLANCE_IN + Player.GLANCE_HOLD + Player.GLANCE_OUT)
	ok("широкий взрыв: камера на время взгляда отъезжает до самого дальнего зума и возвращается",
			zoom0 > ViewZoom.MIN and is_equal_approx(far, ViewZoom.MIN) and player.view_zoom.wide == 1.0
			and is_equal_approx(player.camera.zoom.x, zoom0) and player.view_zoom.target == target0,
			"зум игрока %.2f, во время взгляда %.2f, после %.2f" % [zoom0, far, player.camera.zoom.x])
	# Стекло для копки берём там, где его оставил взрыв. Лаву рядом убираем: проверка про стекло.
	var glass := Vector2i(-1, -1)
	for cell: Vector2i in second["area"]:
		if World.get_tile_v(cell) == IDs.T.LAVA:
			World.set_tile(cell.x, cell.y, IDs.T.STONE)
		elif World.get_tile_v(cell) == IDs.T.ATOM_GLASS and (glass.x < 0 or cell.y > glass.y):
			glass = cell
	if glass.x < 0:
		ok("после взрыва в полости есть атомное стекло для копки", false)
		return
	clear_cells(glass + Vector2i(-2, -4), glass + Vector2i(2, -1))
	await _dig_glass(glass)


## Площадка заряда: глухой камень, разные породы внутри, песок на нижнем левом краю.
func _bomb_once(c: Vector2i, near: bool) -> Dictionary:
	var r: int = Balance.BOMB_RADIUS
	_fill(c, 12)
	var clay: Vector2i = c + Vector2i(-2, 0)
	var dune: Vector2i = c + Vector2i(-3, 0)
	var ore: Vector2i = c + Vector2i(-4, 0)
	# Земля и песок внутри волны, но дальше пролома: их волна только уплотняет.
	var far_clay: Vector2i = c + Vector2i(-6, -4)
	var far_dune: Vector2i = c + Vector2i(6, -4)
	var rim_wood: Vector2i = c + Vector2i(2, r + 1)
	var rim_ore: Vector2i = c + Vector2i(-2, r + 1)
	World.set_tile(clay.x, clay.y, IDs.T.DIRT)
	World.set_tile(dune.x, dune.y, IDs.T.SAND)
	World.set_tile(ore.x, ore.y, IDs.T.IRON_ORE)
	World.set_tile(far_clay.x, far_clay.y, IDs.T.DIRT)
	World.set_tile(far_dune.x, far_dune.y, IDs.T.SAND)
	var sand: int = 0
	for cell in Blast.ring(c, r):
		if cell.x < c.x - 3 and cell.y > c.y:
			World.set_tile(cell.x, cell.y, IDs.T.SAND)
			sand += 1
	World.set_tile(rim_wood.x, rim_wood.y, IDs.T.LOG)
	World.set_tile(rim_ore.x, rim_ore.y, IDs.T.IRON_ORE)
	var bomb: AtomBomb = put_machine("AtomBomb", c, 0) as AtomBomb
	if near:
		clear_cells(c + Vector2i(3, -1), c + Vector2i(3, 0))
		stand_at_cell(c + Vector2i(3, 0))
		player.vel = Vector2.ZERO
	await wait(0.2)
	var cells: Array[Vector2i] = Blast.disc(c, r) + Blast.ring(c, r)
	var solids: Dictionary = _solid_snapshot(cells)
	var blasts0: int = Blast.count
	# Прежний заряд уже горел при обновлении игры: он оставляет малый след.
	var saved: Dictionary = bomb.save_state()
	saved["fuse"] = 0.4
	bomb.load_state(saved)
	var boom: bool = await wait_until(func() -> bool: return Blast.count > blasts0, 2.0)
	var ring: Dictionary = {}
	for cell in Blast.ring(c, r):
		ring[cell] = World.get_tile_v(cell)
	var area: Dictionary = {}
	for cell in cells:
		area[cell] = World.get_tile_v(cell)
	# Жила внутри пролома цела, но не висит: если волна её обошла, она осыпалась на дно столбца.
	var ore_rest := Vector2i(-1, -1)
	for dy in range(0, r + 2):
		if World.get_tile_v(ore + Vector2i(0, dy)) == IDs.T.IRON_ORE:
			ore_rest = ore + Vector2i(0, dy)
			break
	var materials: bool = World.get_tile_v(far_clay) == IDs.T.STONE and World.get_tile_v(far_dune) == IDs.T.SANDSTONE \
			and ore_rest.x >= 0 and World.is_solid_cell(ore_rest + Vector2i.DOWN) and _count(area, IDs.T.IRON_ORE) == 2 \
			and World.get_tile_v(c) == IDs.T.AIR \
			and World.get_tile_v(rim_wood) == IDs.T.LOG and World.get_tile_v(rim_ore) == IDs.T.IRON_ORE
	return {"boom": boom, "res": Blast.last, "delta": _cave_delta(solids), "materials": materials, "sand": sand,
			"ring": ring, "area": area}


## У клетки есть открытая сторона: стекло в ней видно из полости.
func _open_side(cell: Vector2i) -> bool:
	for offset: Vector2i in [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]:
		if not World.is_solid_cell(cell + offset):
			return true
	return false


func _solid_snapshot(cells: Array[Vector2i]) -> Dictionary:
	var out: Dictionary = {}
	for cell in cells:
		out[cell] = World.is_solid_cell(cell)
	return out


## Две стороны сухой выработки, под ними — порода. Цистерна остаётся отдельной.
func _cave_delta(before: Dictionary) -> Dictionary:
	var removed: Array[Vector2i] = []
	var settled: Array[Vector2i] = []
	var molten: Array[Vector2i] = []
	for c: Vector2i in before:
		if before[c] and not World.is_solid_cell(c):
			if World.get_tile_v(c) == IDs.T.LAVA:
				molten.append(c)
			else:
				removed.append(c)
		elif not before[c] and World.is_solid_cell(c):
			settled.append(c)
	return {"removed": removed, "settled": settled, "molten": molten}


## Сравниваем раскол в одной пещере: обычный камень, мягкий грунт справа, сплошная стена слева.
## Расчёт без применения плана; сразу следом на этой площадке проверяется настоящий взрыв.
func _crater_shape(c: Vector2i, r: int) -> void:
	# По бокам — каменные стенки: без них пещера сливалась с природной по соседству, и насыпь
	# уходила туда (сид 8080).
	for dx in range(-30, 31):
		for dy in range(-16, 17):
			var roof: int = -9 if absi(dx) >= 15 else -4
			World.set_tile(c.x + dx, c.y + dy, IDs.T.AIR if absi(dx) <= 29 and dy >= roof and dy <= 0 else IDs.T.STONE)
	# Завал у кромки пролома — насыпью: на ровном полу высота растёт на блок за столбец.
	var core: int = Balance.BOMB_WIDE_ROCK_CORE
	var heights: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
	var banks: Array[Array] = Blast._rock_banks(c, core, Blast._blast_air(c, r), Blast.guard_cells(c, r + 2, Blast.depth(r) + 2))
	for slot: Vector3i in banks[1]:
		var step: int = slot.x - c.x - core - 2
		if step >= 0 and step < heights.size():
			heights[step] += 1
	ok("завал у кромки пролома ложится насыпью, а не стенкой", heights[0] >= 1 and heights[0] <= 2 and heights[1] <= 3
			and heights[2] <= 4 and heights[5] >= 4 and heights.max() <= 7, "высота по столбцам от кромки: %s" % str(heights))
	var stone: Array[int] = _test_crater(c, r)
	ok("в камне дно пролома дугой: в середине глубже, чем на обоих плечах", stone[0] > 37
			and stone[1] > stone[2] + 1 and stone[1] > stone[3] + 1 and stone[2] > 0 and stone[3] > 0,
			"клеток %d, глубина: центр %d, слева %d, справа %d" % stone.slice(0, 4))
	for dx in range(1, 16):
		for dy in range(-15, 16):
			var cell: Vector2i = c + Vector2i(dx, dy)
			if World.get_tile_v(cell) == IDs.T.STONE:
				World.set_tile(cell.x, cell.y, IDs.T.DIRT)
	var soft: Array[int] = _test_crater(c, r)
	ok("тот же заряд уходит дальше в мягкую половину, чем в каменную", soft[5] > stone[5] and soft[5] > soft[4],
			"мягкая сторона %d клеток, та же сторона в камне %d, противоположная %d" % [soft[5], stone[5], soft[4]])
	for dy in range(-16, 17):
		World.set_tile(c.x - 4, c.y + dy, IDs.T.OBSIDIAN)
	var blocked: Array[int] = _test_crater(c, r)
	ok("непрерывная стена обрывает пролом, за ней порода не отрывается", blocked[6] == 0 and blocked[5] > 0,
			"за стеной и в ней %d, на открытой стороне %d" % [blocked[6], blocked[5]])
	# Глухой карман 5 × 3, какой копает игрок: завалу лететь некуда, полость всё равно есть.
	for dx in range(-29, 30):
		for dy in range(-16, 17):
			World.set_tile(c.x + dx, c.y + dy, IDs.T.AIR if absi(dx) <= 2 and dy >= -2 and dy <= 0 else IDs.T.STONE)
	# Бомба свободной игры на сервере: не слабее семи динамитов из собственного рецепта.
	var net_pocket: Array[int] = _test_crater(c, Balance.BOMB_NET_RADIUS)
	var seven: int = Balance.BOMB_DYNAMITE * Blast.offsets(Balance.DYNAMITE_RADIUS).size()
	ok("сетевой заряд в глухом кармане отрывает больше, чем малый, и не меньше половины семи динамитов рецепта",
			net_pocket[0] > Balance.BOMB_ROCKFALL and net_pocket[0] <= Balance.BOMB_NET_ROCKFALL and net_pocket[0] * 2 >= seven
			and Blast.bomb_radius() == Balance.BOMB_WIDE_RADIUS,
			"оторвано %d (малый — до %d, семь динамитов в мягкой породе — %d)" % [net_pocket[0], Balance.BOMB_ROCKFALL, seven])
	var pocket: Array[int] = _test_crater(c, r)
	ok("широкий заряд в глухом кармане отрывает втрое больше круга динамита",
			pocket[0] > 3 * Blast.offsets(Balance.DYNAMITE_RADIUS).size() and pocket[0] <= Balance.BOMB_WIDE_ROCKFALL,
			"оторвано %d, круг динамита %d" % [pocket[0], Blast.offsets(Balance.DYNAMITE_RADIUS).size()])
	_shock_checks(c, r)


## Перемешивание волной — перестановка: полосы породы рвутся лучами, а каждого блока в круге
## столько же, сколько было (пустот, руды и твёрдого не прибавилось). Лава у заряда застывает:
## ближняя — обсидианом в пределе следа, остальная — камнем.
func _shock_checks(c: Vector2i, r: int) -> void:
	var layers: Array[int] = [IDs.T.STONE, IDs.T.DIRT, IDs.T.COPPER_ORE]
	for dx in range(-29, 30):
		for dy in range(-16, 17):
			var pocket: bool = absi(dx) <= 2 and dy >= -2 and dy <= 0
			World.set_tile(c.x + dx, c.y + dy, IDs.T.AIR if pocket else layers[posmod(dy, 3)])
	var guards: Dictionary = Blast.guard_cells(c, r + 2, Blast.depth(r) + 2)
	var changes: Dictionary[Vector2i, int] = {}
	Blast._pedestal = {}
	Blast._scan_begin(c, r)
	var moved: int = Blast._shock_mix(c, r, guards, changes)
	Blast._scan_end()
	var before: Dictionary = {}
	var after: Dictionary = {}
	var torn: int = 0
	for cell: Vector2i in Blast.disc(c, r):
		var was: int = World.get_tile_v(cell)
		var now: int = changes.get(cell, was)
		before[was] = int(before.get(was, 0)) + 1
		after[now] = int(after.get(now, 0)) + 1
		if absi(cell.x - c.x) <= 29 and absi(cell.y - c.y) <= 16 and now != was:
			torn += 1
	ok("волна перемешивает породу и пещеры: полосы рвутся, а каждого блока и пустоты в круге столько же, сколько было",
			moved > 0 and torn >= 100 and before == after,
			"сдвинуто клеток %d, из них в полосатой площадке %d, состав круга %s" % [
					moved, torn, "тот же" if before == after else "другой"])
	var molten: Array[Vector2i] = [c + Vector2i(3, 0), c + Vector2i(4, 0), c + Vector2i(5, 0), c + Vector2i(12, 2)]
	for cell in molten:
		World.set_tile(cell.x, cell.y, IDs.T.LAVA)
	Blast._scan_begin(c, r)
	var out: Dictionary = {"obsidian": 0}
	var cooled: Dictionary[Vector2i, int] = Blast._cool_lava(c, r, out)
	Blast._scan_end()
	var hardened: int = 0
	for cell in molten:
		if cooled.has(cell) and DB.tile_solid(int(cooled[cell])):
			hardened += 1
	ok("лава у заряда застывает: ближняя — обсидианом, обсидиана не больше предела следа",
			hardened == molten.size() and int(cooled.get(molten[0], -1)) == IDs.T.OBSIDIAN
			and int(out["obsidian"]) <= Balance.BOMB_OBSIDIAN and int(out.get("cooled", -1)) == cooled.size(),
			"застыло %d из %d, обсидиана %d" % [hardened, molten.size(), int(out["obsidian"])])
	for cell in molten:
		World.set_tile(cell.x, cell.y, IDs.T.STONE)


func _test_crater(c: Vector2i, r: int) -> Array[int]:
	var changes: Dictionary[Vector2i, int] = {}
	var moves: Array[Vector3i] = Blast._rockfall(c, r, Blast.guard_cells(c, r + 2, Blast.depth(r) + 2), changes)
	var stats: Array[int] = [moves.size(), 0, 0, 0, 0, 0, 0]
	for move: Vector3i in moves:
		var source := Vector2i(move.x % World.W, move.x / World.W)
		var offset: Vector2i = source - c
		if absi(offset.x) <= 2:
			stats[1] = maxi(stats[1], offset.y)
		elif offset.x <= -7:
			stats[2] = maxi(stats[2], offset.y)
		elif offset.x >= 7:
			stats[3] = maxi(stats[3], offset.y)
		if offset.x < 0:
			stats[4] += 1
		elif offset.x > 0:
			stats[5] += 1
		if offset.x <= -4:
			stats[6] += 1
	return stats


func _wide_bomb() -> void:
	var r: int = Blast.bomb_radius()
	var depth: int = Blast.depth(r)
	var c := Vector2i(World.W * 3 / 4, World.H - depth - 8)
	while c.x < World.W - r - 2 and Blast.refusal_pack(c, r, 0) != "":
		c.x += 4
	var allowed: bool = c.x < World.W - r - 2 and Blast.refusal_pack(c, r, 0) == ""
	ok("подальше от фундаментов широкую бомбу можно поджечь", allowed)
	if not allowed:
		return
	var protected := c + Vector2i(r - 4, 0)
	var rect := Rect2i(protected, Vector2i.ONE)
	World.protected_rects.append(rect)
	ok("фундамент у дальнего края закрывает широкий, но не малый взрыв",
			Blast.refusal_pack(c, r, 0) != "" and Blast.refusal_pack(c, Balance.BOMB_RADIUS, 0) == "")
	World.protected_rects.erase(rect)
	_crater_shape(c, r)

	var footprint: Array[Vector2i] = Blast.disc(c, r)
	for cell in footprint:
		World.set_tile(cell.x, cell.y, IDs.T.DIRT)
	for cell in Blast.ring(c, r):
		World.set_tile(cell.x, cell.y, IDs.T.SAND if cell.x < c.x else IDs.T.STONE)
	var chest_cell: Vector2i = c + Vector2i(12, 0)
	var hard: Vector2i = c + Vector2i(-12, 1)
	var outside: Vector2i = c + Vector2i(0, depth + 2)
	World.set_tile(hard.x, hard.y, IDs.T.BEDROCK)
	World.set_tile(outside.x, outside.y, IDs.T.STONE)
	# Полная подземная цистерна с воздухом над водой: прежняя воронка вскрыла бы плотину.
	var reservoir := Rect2i(c + Vector2i(-43, -14), Vector2i(26, 8))
	clear_cells(reservoir.position, reservoir.end - Vector2i.ONE)
	for y in range(reservoir.position.y + 2, reservoir.end.y):
		for x in range(reservoir.position.x, reservoir.end.x):
			World.set_tile(x, y, IDs.T.WATER)
	var cow_floor: Vector2i = c + Vector2i(26, -5)
	clear_cells(cow_floor + Vector2i(-2, -5), cow_floor + Vector2i(7, -1))
	var cow: Plant = World.add_planted("cow", cow_floor.x, cow_floor.y, Plant.BORN_GROWN)
	clear_cells(c + Vector2i(-35, -4), c + Vector2i(50, 0))
	var chest: Chest = put_machine("Chest", chest_cell, 0) as Chest
	chest.receive_item(IDs.I.APPLE, 3)
	var bomb: AtomBomb = put_machine("AtomBomb", c, 0) as AtomBomb
	var right: Vector2i = c + Vector2i(r, 0)
	var left: Vector2i = c - Vector2i(r, 0)
	var standing: Vector2i = c + Vector2i(3, 0)
	clear_cells(standing + Vector2i.UP, standing)
	stand_at_cell(standing)
	player.invuln = 0.0
	var hp: float = player.hp
	var tosses: int = player.blast_tosses
	var fx: WorldFX = UI.world_fx
	var blast_count: int = Blast.count
	var visuals: int = fx.stat_blasts if is_instance_valid(fx) else -1
	await wait(0.25)
	var around_water: Rect2i = reservoir.grow(1)
	var water0: PackedByteArray = _water_snapshot(around_water)
	var full_cells: int = water0.count(World.FLUID_MAX)
	var solids: Dictionary = _solid_snapshot(footprint + Blast.ring(c, r) + Blast.ring(c, r + 1))
	var why: String = bomb.ignite(0, 0.4)
	var fluid0: PackedByteArray = World.fluid.duplicate()
	var queue0: int = World.fluid_pending()
	var steps0: int = World.fluid_steps
	var water_us0: int = World.fluid_tick_us
	# Снимки до и после вызова в одном кадре: дождь и озёра в другом конце мира
	# могут пересчитываться сами, а постановку заряда в очередь воды вызвал бы именно взрыв.
	if why == "" and bomb.lit():
		bomb.explode()
	var boom: bool = Blast.count == blast_count + 1
	var fluid_unchanged: bool = World.fluid == fluid0 and World.fluid_pending() == queue0 and World.fluid_steps == steps0
	var result: Dictionary = Blast.last
	var delta: Dictionary = _cave_delta(solids)
	ok("широкий заряд уплотнил оба края, глубина ограничена", why == "" and boom
			and int(result.get("radius", 0)) == r and int(result.get("compacted", 0)) > 5900
			and World.get_tile_v(right) == IDs.T.STONE and World.get_tile_v(left) == IDs.T.STONE
			and World.get_tile_v(c + Vector2i(0, depth)) == IDs.T.STONE and World.get_tile_v(outside) == IDs.T.STONE,
			"заменено %d, порода %.1f мс (план %.1f, запись %.1f)" % [int(result.get("compacted", 0)),
					float(result.get("terrain_us", 0)) / 1000.0, float(result.get("plan_us", 0)) / 1000.0,
					float(result.get("commit_us", 0)) / 1000.0])
	ok("под землёй задняя стена на месте: срез неба не появился", int(result.get("sky_columns", -1)) == 0
			and World.sky_cut.is_empty())
	var moved: int = result.get("broken", 0)
	# Что уместилось в завал, легло блок в блок; остальное спрессовано: из трёх блоков один.
	var squeezed: int = int(result.get("pressed", -1))
	var heap: int = (squeezed + Balance.BOMB_PRESS - 1) / Balance.BOMB_PRESS
	ok("в пещере выбито больше полного круга динамита: блок в блок в завал, лишнее спрессовано втрое",
			moved > Blast.offsets(Balance.DYNAMITE_RADIUS).size() and moved <= Balance.BOMB_WIDE_ROCKFALL
			and squeezed >= 0 and squeezed < moved and delta["settled"].size() >= moved - squeezed
			and delta["removed"].size() - delta["settled"].size() == squeezed - heap,
			"пустых %d, блоков завала %d, оторвано %d, из них спрессовано %d в %d" % [
					delta["removed"].size(), delta["settled"].size(), moved, squeezed, heap])
	var lava_count: int = result.get("melted", 0)
	ok("лава осталась из породы на дне в отдельных карманах", lava_count > 0 and lava_count <= Balance.BOMB_WIDE_LAVA
			and delta["molten"].size() == lava_count, "клеток лавы %d" % lava_count)
	ok("широкий взрыв не меняет сундук, грунт под ним и крепкую породу", is_instance_valid(chest)
			and World.machines.get(chest_cell) == chest and chest.slots[0].id == IDs.I.APPLE and chest.slots[0].count == 3
			and World.get_tile_v(chest_cell + Vector2i.DOWN) == IDs.T.DIRT and World.get_tile_v(hard) == IDs.T.BEDROCK)
	ok("у большого следа тот же предел редкостей, а обычного стекла даёт не больше 29",
			result.get("dropped") == {} and result.get("trophy") == Balance.BOMB_TROPHIES
			and result.get("crystals") == Balance.BOMB_CRYSTALS and result.get("obsidian") == Balance.BOMB_OBSIDIAN
			and result.get("glass") == Balance.BOMB_WIDE_GLASS and World.get_tile_v(c - Vector2i(r + 1, 0)) == IDs.T.SAND)
	# Туман над широкой зоной сходит порциями в кадрах после взрыва, не в кадре детонации.
	var fog_later: bool = World.explored[left.y * World.W + left.x] == 0 or World.explored[right.y * World.W + right.x] == 0
	await wait(2.2)
	ok("туман снялся на обоих краях следа — после взрыва, не в его кадре", fog_later
			and World.explored[left.y * World.W + left.x] != 0 and World.explored[right.y * World.W + right.x] != 0)
	var effects: Dictionary = fx.blasts.back() if is_instance_valid(fx) and not fx.blasts.is_empty() else {}
	ok("в полёте — крупные куски породы с началом в проломе и концом в завале", not effects.get("rocks", []).is_empty()
			and effects["rocks"].size() <= 80 and _rock_targets(effects["rocks"], delta),
			"траекторий %d" % effects.get("rocks", []).size())
	var spray: int = 0
	for sample: Dictionary in effects.get("ground", []):
		if bool(sample["wet"]) and Rect2(reservoir.position * World.TILE, reservoir.size * World.TILE).grow(1.0).has_point(sample["pos"]):
			spray += 1
	ok("под землёй видна волна с брызгами, без облака поверх потолка; герой цел", is_instance_valid(fx)
			and fx.stat_blasts == visuals + 1 and effects.get("atomic", false) and not effects.get("sky", true) and spray > 0
			and effects.get("t", 0.0) > WorldFX.ATOM_WAVE_LIFE
			and player.blast_tosses == tosses + 1 and player.hp == hp and not player.dead and player.on_ground,
			"брызг %d · подброс героя %d" % [spray, player.blast_tosses - tosses])
	await wait(1.8)
	ok("тайлы догнали состояние рельефа: визуальная очередь пуста, камень совпал с атласом",
			World.blast_paint_pending() == 0 and World.tilemap.get_cell_atlas_coords(right) == World.cell_atlas(right.x, right.y),
			"пик скрипта покраски %.3f мс" % (float(World.blast_paint_peak_us) / 1000.0))
	ok("взрыв не ставит воду в очередь; через четыре секунды цистерна и стенки не протекли",
			boom and fluid_unchanged and full_cells == reservoir.size.x * (reservoir.size.y - 2)
			and _water_snapshot(around_water) == water0,
			"новых клеток воды от взрыва нет %s · фон всего мира: %d клеток, %.3f мс" % [fluid_unchanged,
					World.fluid_steps - steps0, float(World.fluid_tick_us - water_us0) / 1000.0])
	var landing: Vector2i = cow.cow_blast_landing
	ok("корова перелетела вправо, приземлилась на сухом и не пострадала",
			int(result.get("cows_moved", 0)) >= 1 and landing.x > cow_floor.x and cow.alive and not cow.floating
			and World.world_to_cell(cow.global_position) == landing, str(landing))
	var snap: Dictionary = Save.decode(Save.encode(Save.gather()))
	var loaded: bool = Save.apply(snap)
	var cow_ok: bool = false
	var loaded_cow: Plant = null
	for plant: Plant in World.plants:
		if is_instance_valid(plant) and plant.kind == "cow" and World.world_to_cell(plant.home_pos) == cow_floor:
			loaded_cow = plant
			cow_ok = plant.cow_blast_landing == landing and World.world_to_cell(plant.global_position) == landing
	var restored: bool = loaded and _water_snapshot(around_water) == water0 and World.get_tile_v(left) == IDs.T.STONE \
			and _cave_delta(solids) == delta
	ok("загрузка сохраняет пролом, завал, лаву, воду и новое место коровы", restored and cow_ok,
			"загрузка и порода %s, корова %s" % [restored, cow_ok])
	var old_specs: Array = World.plant_specs()
	for row: Array in old_specs:
		if row[0] == "cow" and Vector2i(row[1], row[2]) == cow_floor and row.size() > 5:
			row.resize(5)
	World.apply_plant_specs(old_specs)
	ok("старое сохранение без записи о прыжке возвращает корову на исходное место",
			is_instance_valid(loaded_cow) and loaded_cow.cow_blast_landing.x < 0
			and World.world_to_cell(loaded_cow.global_position) == cow_floor)


## Широкий заряд на поверхности, в стороне от прежних площадок: воронка открыта небу, над ней
## ничего не висит, срез задней стены переживает сохранение, старый файл без среза читается.
func _surface_crater() -> void:
	var r: int = Blast.bomb_radius()
	var c := Vector2i(-1, -1)
	var mid: int = World.W / 2
	for side in [-1, 1]:
		for distance in range(r + 28, mid - r - 14, 3):
			var x: int = mid + distance * side
			var at := Vector2i(x, World.surface[x] - 1)
			# Заряд стоит на сухой земле: над прудом линия рельефа идёт по воде, и заряд висел бы в воздухе.
			if c.x < 0 and Blast.refusal_pack(at, r, 0) == "" and not World.is_solid_cell(at) and not World.machines.has(at) \
					and World.is_solid_cell(at + Vector2i.DOWN) and Blast._dry_edge(at + Vector2i.DOWN):
				c = at
	if c.x < 0:
		ok("нашлось место для широкого заряда на поверхности", false)
		return
	# Куст в нескольких столбцах от заряда: земля под ним под охраной и после взрыва не должна
	# висеть. Столбец берём сухой и с землёй: у пруда линия рельефа идёт по воде (сид 12345).
	var soil := Vector2i(-1, -1)
	for dx in [4, 5, 6, 7, 3, -4, -5, -6, -7, -3, 8, -8, 9, -9]:
		var top := Vector2i(c.x + int(dx), World.surface[c.x + int(dx)])
		if soil.x < 0 and World.is_solid_cell(top) and not World.is_solid_cell(top + Vector2i.UP) and Blast._dry_edge(top) \
				and Blast._dry_edge(top + Vector2i.DOWN * 2):
			soil = top
	if soil.x < 0:
		ok("рядом с зарядом нашёлся сухой столбец с землёй для куста", false)
		return
	var bush: Plant = World.add_planted("bush", soil.x, soil.y, Plant.BORN_GROWN)
	# Сколько породы под кустом было до взрыва: у пруда и над пещерой опора короче и без бомбы.
	var support: int = 0
	while support < 12 and World.is_solid_cell(soil + Vector2i.DOWN * (support + 1)):
		support += 1
	var bomb: AtomBomb = put_machine("AtomBomb", c, 0) as AtomBomb
	var count0: int = Blast.count
	var why: String = bomb.ignite(0, 0.4)
	if why == "" and bomb.lit():
		bomb.explode()
	var res: Dictionary = Blast.last
	var cut: Dictionary = World.sky_cut.duplicate()
	# Волна валит растения в своём круге: куст исчез без брёвен и семечек, а на его месте нет
	# «свечки» — земля под ним ушла вместе с чашей и проломом, не выше соседних столбцов.
	# Свечка — две и больше одиночных клеток подряд (слева и справа пусто). Одна такая клетка —
	# бугорок на дне пролома (сид 31337: на 10 клеток ниже куста, с опорой снизу), не столбик.
	var spike: int = 0
	var run: int = 0
	for y in range(soil.y - 1, soil.y + 14):
		var here: bool = World.is_solid_cell(Vector2i(soil.x, y))
		if here and not World.is_solid_cell(Vector2i(soil.x - 1, y)) and not World.is_solid_cell(Vector2i(soil.x + 1, y)):
			run += 1
			spike = maxi(spike, run)
		else:
			run = 0
	var dropped: int = (res.get("dropped", {}) as Dictionary).size()
	var beside: bool = cut.has(soil.x - 2) or cut.has(soil.x + 2)
	ok("куст в воронке повален волной: без брёвен и семечек, на его месте не торчит столбик породы",
			is_instance_valid(bush) and not bush.alive and spike < 2 and dropped == 0 and beside
			and int(res.get("plants", 0)) >= 1 and support >= 1,
			"растений повалено %d, одиночных клеток подряд %d, выпало видов предметов %d, пролом рядом %s" % [
					int(res.get("plants", 0)), spike, dropped, beside])
	var deepest: int = 0
	var guards: Dictionary = Blast.guard_cells(c, r + 2, Blast.depth(r) + 2)
	var hanging: int = 0
	var hung: Array[String] = []
	for x: int in cut:
		deepest = maxi(deepest, int(cut[x]) - World.surface[x])
		for y in range(World.surface[x], int(cut[x]) + 1):
			var cell := Vector2i(x, y)
			var alone: bool = true
			for offset: Vector2i in Blast.ADJACENT:
				alone = alone and not World.is_solid_cell(cell + offset)
			# У воды блок остаётся висеть: взрыв не трогает ничего, что её касается.
			var damp: bool = not Blast._dry_edge(cell) or not Blast._dry_edge(cell + Vector2i.DOWN)
			if World.is_solid_cell(cell) and not guards.has(cell) and alone and not damp:
				hanging += 1
				hung.append("%s %s" % [str(cell - c), DB.tile_name(World.get_tile_v(cell))])
	ok("широкий заряд на поверхности: воронка открыта небу, задняя стена срезана до дна", why == ""
			and Blast.count == count0 + 1 and int(res.get("sky_columns", 0)) > 6 and cut.size() == int(res.get("sky_columns", 0))
			and deepest >= 3 and int(res.get("broken", 0)) > Blast.offsets(Balance.DYNAMITE_RADIUS).size(),
			"оторвано %d, открыто столбцов %d, глубже рельефа на %d" % [int(res.get("broken", 0)), cut.size(), deepest])
	ok("над воронкой ничего не висит (кроме клеток под охраной и у воды): жилы и порода осыпались на дно", hanging == 0,
			"висит %d %s" % [hanging, str(hung)])
	# broken — все оторванные блоки пролома, и легшие в завал, и спрессованные на дне.
	var spent: int = int(res.get("bowl_void", 0)) + int(res.get("broken", 0))
	ok("волна выбросила чашу на вал, и пустота чаши с проломом — в общем пределе",
			int(res.get("bowl", 0)) > int(res.get("rim", 0)) and int(res.get("rim", 0)) > 0
			and int(res.get("bowl_void", -1)) > 0 and spent <= Blast.rock_cap(r),
			"вынуто %d, на вал %d, пустота чаши %d + пролом %d из %d" % [int(res.get("bowl", 0)), int(res.get("rim", 0)),
					int(res.get("bowl_void", 0)), int(res.get("broken", 0)), Blast.rock_cap(r)])
	var snap: Dictionary = Save.decode(Save.encode(Save.gather()))
	var old: Dictionary = snap.duplicate(true)
	(old["world"] as Dictionary).erase("sky_cut")
	var loaded_old: bool = Save.apply(old)
	var plain: bool = World.sky_cut.is_empty() and World.wall_top(c.x) == World.surface[c.x]
	var loaded: bool = Save.apply(snap)
	ok("срез стены переживает сохранение; старый файл без среза читается — стена под рельефом",
			loaded_old and plain and loaded and World.sky_cut == cut and not cut.is_empty())


## Заряд на плоту в озере и сразу за ним — заряд посреди лавы (в саму жидкость его не поставить).
## Раньше пролом к жидкости не подходил (под озером — ни одного
## оторванного блока), а туман снимала только первая из двух бомб.
func _lake_and_lava() -> void:
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.3)
	var r: int = Blast.bomb_radius()
	var lake: int = -1
	var c := Vector2i(-1, -1)
	for i in World.lakes.size():
		var l: Array = World.lakes[i]
		if lake >= 0 or Fishery.is_puddle(i):
			continue
		var at := Vector2i(int(l[0]) + int(l[1]) / 2, int(l[2]) - 2)
		if World.fluid_level(at + Vector2i.DOWN * 2) > 0 and World.get_tile_v(at) == IDs.T.AIR and Blast.refusal_pack(at, r, 0) == "":
			lake = i
			c = at
	if lake < 0:
		ok("нашлось дикое озеро для заряда в воде", false, str(World.lakes))
		return
	var fish: float = float(Fishery.body_at(c + Vector2i.DOWN * 2)["fish"])
	World.set_tile(c.x, c.y + 1, IDs.T.LOG)   # плот на воде: заряд стоит на нём
	# Тот же пруд, заряд на берегу: с сундуком у воды он под охраной, без сундука — нет.
	var pond: Dictionary[Vector2i, int] = Blast._pond_at(c + Vector2i.DOWN * 2, {})
	var shore := Vector2i(int(World.lakes[lake][0]) - 2, int(World.lakes[lake][2]))
	var bank: Vector2i = shore + Vector2i(-6, 0)
	var free_bare: bool = Blast._pond_free(pond, bank)
	World.set_tile(shore.x, shore.y, IDs.T.AIR)
	put_machine("Chest", shore, 0)
	var free_built: bool = Blast._pond_free(pond, bank)
	remove_machine(shore)
	ok("пруд у заряда волна поднимает, а с постройкой на берегу — обходит", free_bare and not free_built
			and pond.size() <= Balance.BOMB_POND_CELLS, "клеток воды %d" % pond.size())
	var water0: int = _water_sum()
	World.fluid_tick_us_max = 0
	var steps0: int = World.fluid_steps
	var bomb: AtomBomb = put_machine("AtomBomb", c, 0) as AtomBomb
	var why: String = bomb.ignite(0, 0.4)
	if why == "" and bomb.lit():
		bomb.explode()
	var wet: Dictionary = Blast.last
	# Вторая бомба в тот же кадр: чаша лавы в глухом камне с другой стороны мира.
	var hot: Vector2i = _lava_bowl(c, r)
	var lava: Dictionary = Blast.detonate(hot, r, true) if hot.x >= 0 else {}
	var quiet: bool = await wait_until(func() -> bool: return World.fluid_pending() == 0, 3.0)
	var pool: Array = Fishery.place(lake)
	var body: Dictionary = {}
	for y in range(int(pool[2]), int(pool[2]) + int(pool[3])):
		for x in range(int(pool[0]), int(pool[0]) + int(pool[1])):
			# Спрашиваем каждую мокрую клетку: лужица, что откололась рядом, запас озера не обнуляет.
			if World.fluid_level(Vector2i(x, y)) >= World.FLUID_VISIBLE:
				var here: Dictionary = Fishery.body_at(Vector2i(x, y))
				if int(here.get("wild", -1)) == lake:
					body = here
	# Выбитая порода — и отлетевшая (broken), и чаша воронки (bowl): у глубокого озера летит мало, а чаша
	# та же (сиды 2026 и 90210: 33 и 23 против 46–93, чаша — сотни клеток).
	var torn: int = int(wet.get("broken", 0)) + int(wet.get("bowl", 0))
	ok("заряд на плоту в озере рвёт породу, как на суше, и вода до порции ложится на дно воронки",
			why == "" and int(wet.get("broken", 0)) > 0 and torn > Blast.offsets(Balance.DYNAMITE_RADIUS).size()
			and int(wet.get("pond", 0)) == pond.size()
			and int(wet.get("pond_lost", -1)) == 0 and _water_sum() == water0
			and int(pool[2]) + int(pool[3]) > int(World.lakes[lake][2]) + int(World.lakes[lake][3]),
			"оторвано %d, чаша %d, порций %d → %d, вода теперь %s" % [int(wet.get("broken", 0)), int(wet.get("bowl", 0)),
			water0, _water_sum(), str(pool)])
	ok("сток после взрыва в озере успокаивается сразу: вода не течёт сотню тактов", quiet
			and World.fluid_steps - steps0 < 40 * pond.size(), "пересчётов клеток %d" % (World.fluid_steps - steps0))
	ok("рыба озера цела и на дне воронки: водоём тот же", int(body.get("wild", -1)) == lake
			and float(body.get("fish", 0.0)) >= fish - 0.01 and fish >= 1.0,
			"рыб %.1f → %.1f" % [fish, float(body.get("fish", 0.0))])
	var dry: int = 0
	for critter in World.water_life.critters:
		if int(critter["lake"]) == lake and float(critter["gone"]) <= 0.0 and not World.water_life._water_at(critter["pos"]):
			dry += 1
	ok("рыбки и рачки озера переехали вместе с водой", dry == 0, "на суше %d" % dry)
	var kept: Array = Fishery.clean(Game.waters)
	ok("новое место озера переживает сохранение", lake < kept.size() and kept[lake].get("pool") == Game.waters[lake].get("pool")
			and kept[lake].get("pool") is Rect2i)
	# В глухом камне без пещер рядом куску лететь некуда — взрыв его уплотняет (compacted): сид 90210.
	ok("заряд посреди лавы рвёт породу, а не запирается в обсидиане",
			int(lava.get("broken", 0)) + int(lava.get("compacted", 0)) > Blast.offsets(Balance.DYNAMITE_RADIUS).size(),
			"оторвано %d, уплотнено %d" % [int(lava.get("broken", 0)), int(lava.get("compacted", 0))])
	var clear: bool = await wait_until(func() -> bool: return Blast._reveal_queue.is_empty(), 3.0)
	ok("две бомбы подряд: туман снят над обеими", clear and hot.x >= 0 and World.is_explored(_near_edge(c, r))
			and World.is_explored(_near_edge(hot, r)), "бомбы %s и %s" % [str(c), str(hot)])
	make_biome(Biomes.HELL, _seed0)
	ok("в Адском краю нет озёр и рыбок прежнего края", World.lakes.is_empty() and World.water_life != null
			and World.water_life.critters.is_empty(), "озёр %d" % World.lakes.size())


## Клетка у кромки круга взрыва — с той стороны, где мир ещё есть: озеро бывает у самого края мира (сид 8080).
func _near_edge(c: Vector2i, r: int) -> Vector2i:
	return c + Vector2i(r - 4 if c.x < World.W / 2 else 4 - r, 0)


## Чаша лавы 7 × 2 в глухом камне подальше от клетки away — сухая клетка на камне посреди неё. Под самой
## землёй места бывает и нет: деревня, лагерь и дворы (сид 20261228) — тогда глубже.
func _lava_bowl(away: Vector2i, r: int) -> Vector2i:
	for down in [30, 45, 60]:
		for x in range(r + 8, World.W - r - 8, 5):
			var c := Vector2i(x, World.surface[x] + int(down))
			if absi(x - away.x) < 2 * r + 10 or c.y > World.H - 30 or Blast.refusal_pack(c, r, 0) != "":
				continue
			_fill(c, 9)
			for dx in range(-3, 4):
				World.set_tile(c.x + dx, c.y - 1, IDs.T.AIR)
				World.set_tile(c.x + dx, c.y, IDs.T.LAVA if dx != 0 else IDs.T.AIR)
				World.set_tile(c.x + dx, c.y + 1, IDs.T.LAVA if dx != 0 else IDs.T.STONE)
			return c
	return Vector2i(-1, -1)


func _water_sum() -> int:
	var n: int = 0
	for level in World.fluid:
		n += level
	return n


func _rock_targets(rocks: Array, delta: Dictionary) -> bool:
	for rock: Dictionary in rocks:
		if not World.world_to_cell(rock["from"]) in delta["removed"] or not World.is_solid_cell(World.world_to_cell(rock["to"])):
			return false
	return true


## Уровни воды в цистерне и по клетке за каждой стенкой.
func _water_snapshot(area: Rect2i) -> PackedByteArray:
	var out := PackedByteArray()
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			out.append(World.fluid_level(Vector2i(x, y)))
	return out


func _count(tiles: Dictionary, tid: int) -> int:
	var n: int = 0
	for cell in tiles:
		if int(tiles[cell]) == tid:
			n += 1
	return n


## Атомное стекло в клетке g на дне полости: выкопать лапами и поставить блоком рядом.
func _dig_glass(g: Vector2i) -> void:
	stand_at_cell(g + Vector2i(0, -1))
	player.vel = Vector2.ZERO
	player.inv.selected = empty_slot()
	var had: int = player.inv.count_of(IDs.I.ATOM_GLASS)
	await wait(0.4)
	aim(World.cell_to_world(g))
	press_mouse(MOUSE_BUTTON_LEFT)
	var dug: bool = await wait_until(func() -> bool: return World.get_tile_v(g) != IDs.T.ATOM_GLASS, 10.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.ATOM_GLASS) > had, 4.0)
	ok("атомное стекло копается лапами — и оно в рюкзаке", dug and got, "в рюкзаке %d" % player.inv.count_of(IDs.I.ATOM_GLASS))
	await wait(0.5)
	var slot: int = slot_of(IDs.I.ATOM_GLASS)
	if slot >= 0 and slot < player.inv.hotbar_size:
		player.inv.selected = slot
	elif slot >= 0:
		var free: int = empty_slot()
		player.inv.swap(slot, free)
		player.inv.selected = free
	# Ставим в пустую клетку выработки наискосок над героем.
	var here: Vector2i = World.world_to_cell(player.global_position)
	var at: Vector2i = here + Vector2i(1, -2)
	aim(World.cell_to_world(at))
	press_mouse(MOUSE_BUTTON_RIGHT)
	var placed: bool = await wait_until(func() -> bool: return World.get_tile_v(at) == IDs.T.ATOM_GLASS, 3.0)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("атомное стекло ставится блоком", placed and player.inv.count_of(IDs.I.ATOM_GLASS) == had,
			"клетка %s" % DB.tile_name(World.get_tile_v(at)))
	while player.inv.count_of(IDs.I.ATOM_GLASS) > 0:
		player.inv.remove_id(IDs.I.ATOM_GLASS, 1)


# ------------------------------------------------------------------ ЗАРЯД ПОСТАВЛЕН

## Заряд поставлен рядом — «E — поджечь фитиль»; дальше, чем достаёт E, — «подойди к нему»:
## раньше строка обещала E и там, и E срабатывала на соседней вещи (плейтест: собрала яйца из
## гнезда, а фитиль не загорелся). Площадка — последняя: прежние площадки остаются на местах.
func _set_notes() -> void:
	var c: Vector2i = _arena(6)
	clear_cells(c + Vector2i(-1, -1), c + Vector2i(5, 0))
	stand_at_cell(c)
	var hand: int = empty_slot()
	player.inv.slots[hand] = ItemStack.new(IDs.I.DYNAMITE, 2)
	player.inv.selected = hand
	var got: Array = []
	for dx in [1, 4]:
		var spot: Vector2i = c + Vector2i(int(dx), 0)
		var near0: int = _notes("E — поджечь фитиль, потом отбеги")
		var far0: int = _notes("подойди к нему")
		aim(World.cell_to_world(spot))
		await wait(0.2)
		press_mouse(MOUSE_BUTTON_RIGHT)
		await wait_until(func() -> bool: return World.machines.has(spot), 1.5)
		release_mouse(MOUSE_BUTTON_RIGHT)
		await wait(0.1)
		var charge = World.machines.get(spot)
		var d: float = (charge as Node2D).global_position.distance_to(player.global_position) if charge != null else -1.0
		got.append([charge != null, _notes("E — поджечь фитиль, потом отбеги") - near0, _notes("подойди к нему") - far0, d])
		remove_machine(spot)
	player.inv.slots[hand] = ItemStack.new()
	var close: Array = got[0]
	var far: Array = got[1]
	ok("заряд поставлен рядом — «E — поджечь фитиль»; дальше, чем достаёт E, — «подойди к нему»",
			bool(close[0]) and int(close[1]) == 1 and int(close[2]) == 0 and float(close[3]) < Player.E_MACHINE
			and bool(far[0]) and int(far[1]) == 0 and int(far[2]) == 1 and float(far[3]) >= Player.E_MACHINE,
			"рядом %s, дальше %s (поставлен, «E», «подойди», px)" % [str(close), str(far)])


# ------------------------------------------------------------------ ГДЕ НЕЛЬЗЯ

func _refusals() -> void:
	var r: int = Balance.DYNAMITE_RADIUS
	if World.protected_rects.is_empty():
		ok("в мире есть фундамент домов котиков", false)
	else:
		var rect: Rect2i = World.protected_rects[0]
		var near: Vector2i = rect.position + Vector2i(1, -Blast.keep_out(r) + 1)
		ok("у домов котиков взрывать нельзя — с запасом вокруг круга", Tr.shown(Blast.refusal_pack(near, r, 0)) == NO_HOMES,
				Tr.shown(Blast.refusal_pack(near, r, 0)))
	var yard: Rect2i = World.yard_area()
	var rects: Array[Rect2i] = World.protected_rects.duplicate()
	World.protected_rects.clear()
	var at_tree: Vector2i = yard.position + yard.size / 2
	var tree_said: String = Tr.shown(Blast.refusal_pack(at_tree, r, 0))
	var beside: Vector2i = Vector2i(yard.end.x + Blast.keep_out(r) - 1, yard.position.y + yard.size.y / 2)
	var beside_said: String = Tr.shown(Blast.refusal_pack(beside, r, 0))
	var away: Vector2i = Vector2i(yard.end.x + Blast.keep_out(r), yard.position.y + yard.size.y / 2)
	var away_said: String = Tr.shown(Blast.refusal_pack(away, r, 0))
	World.protected_rects.append_array(rects)
	ok("у Большого дерева взрывать нельзя, а за запасом от него — можно", World.yard_stands() and tree_said == NO_YARD
			and beside_said == NO_YARD and away_said == "", "у дерева «%s», рядом «%s», дальше «%s»" % [tree_said, beside_said, away_said])
	_lot_refusals(r)
	# Герой у лагеря ставит динамит: не ставится, вещь осталась в лапе, причина сказана.
	var floor_y: int = stand_in_corridor(2)
	var hand: int = empty_slot()
	player.inv.slots[hand] = ItemStack.new(IDs.I.DYNAMITE, 2)
	player.inv.selected = hand
	var spot: Vector2i = World.world_to_cell(player.global_position) + Vector2i(2, 0)
	World.set_tile(spot.x, spot.y, IDs.T.AIR)
	var said0: int = _notes("взрывать нельзя")
	aim(World.cell_to_world(spot))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("где взрывать нельзя, заряд и не ставится: динамит остался в лапе, причина сказана", not World.machines.has(spot)
			and player.inv.count_of(IDs.I.DYNAMITE) == 2 and _notes("взрывать нельзя") == said0 + 1 and floor_y > 0,
			"в лапе %d" % player.inv.count_of(IDs.I.DYNAMITE))
	player.inv.slots[hand] = ItemStack.new()
	# Заряд, который там уже стоит (поставил мир): E не поджигает.
	var charge: Dynamite = put_machine("Dynamite", spot, 0) as Dynamite
	await wait(0.1)
	said0 = _notes("взрывать нельзя")
	charge.interact(player)
	await wait(0.1)
	ok("заряд у Большого дерева не загорается — и герой слышит почему", not charge.lit() and _notes("взрывать нельзя") == said0 + 1)
	remove_machine(spot)


## Двор соседа по ярмарке (плейтест 21.12): в самом дворе и вплотную взрывать нельзя, а в шести
## клетках от края — можно (запас — одна клетка за кольцом, Balance.BLAST_LOT_GUARD); клетки
## двора взрыв не берёт. Двор — подставной, вдали от домов, лагеря и настоящих дворов.
func _lot_refusals(r: int) -> void:
	var lots: Dictionary = Game.fair.sites.lots
	var anchor := Vector2i(-1, -1)
	for x in range(World.W / 2 + 120, World.W - 40, 7):
		var at := Vector2i(x, World.surface[x] - 1)
		var clear: bool = Blast.refusal_pack(at, r + 40, 0) == ""
		for site in lots.values():
			clear = clear and absi((site as Vector2i).x - x) > 80
		if anchor.x < 0 and clear:
			anchor = at
	if anchor.x < 0:
		ok("нашлось место для подставного двора соседа", false)
		return
	Game.fair.sites.lots = {1: anchor}
	var edge: int = anchor.x + 12
	var inside: String = Tr.shown(Blast.refusal_pack(anchor + Vector2i(3, 0), r, 0))
	var close: String = Tr.shown(Blast.refusal_pack(Vector2i(edge + r + 1 + Balance.BLAST_LOT_GUARD, anchor.y), r, 0))
	var beside: String = Tr.shown(Blast.refusal_pack(Vector2i(edge + r + 2 + Balance.BLAST_LOT_GUARD, anchor.y), r, 0))
	# Клетку двора взрыв не берёт (World.is_protected — её обходят все шаги взрыва), клетку за краем
	# двора — берёт. Проверяем защиту, а не породу: рельеф под подставным двором у сидов разный.
	var kept: bool = World.is_protected(Vector2i(anchor.x + 1, anchor.y + 2)) \
			and not World.is_protected(Vector2i(edge + 1, anchor.y + 2))
	Game.fair.sites.lots = lots
	ok("у двора соседа: во дворе и вплотную нельзя, в шести клетках от края — можно, клетки двора взрыв не берёт",
			inside == NO_FOREIGN and close == NO_FOREIGN and beside == "" and kept,
			"во дворе «%s», вплотную «%s», рядом «%s»" % [inside, close, beside])


# ------------------------------------------------------------------ ВЫДЕЛЕННЫЙ СЕРВЕР

func _server() -> void:
	var r: int = Balance.DYNAMITE_RADIUS
	var c: Vector2i = _arena(12)
	clear_cells(c + Vector2i(-1, 0), c + Vector2i(8, 0))
	var charge: Dynamite = put_machine("Dynamite", c, 0) as Dynamite
	var chest_c: Vector2i = c + Vector2i(Blast.keep_out(r), 0)
	var chest: Chest = put_machine("Chest", chest_c, 0) as Chest
	chest.owner_uid = ANNA
	chest.placed_by = ANNA
	await wait(0.3)
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	NetLapse.touch(ANNA)
	_as(BORIS)
	var why: String = Tr.shown(charge.ignite(BORIS))
	var said0: int = _notes(NO_ANNA)
	charge.interact(player)
	await wait(0.1)
	ok("сервер: рядом сундук Ани — Борису фитиль не поджечь, отказ с её ником", why == NO_ANNA and not charge.lit()
			and _notes(NO_ANNA) == said0 + 1, why)
	var parked: Variant = Net.parked.get(ANNA)
	Net.parked.erase(ANNA)
	var blind: String = Tr.shown(Blast.refusal_pack(c, r, BORIS))
	Net.parked[ANNA] = parked
	var beyond: String = Blast.refusal_pack(c + Vector2i(-1, 0), r, BORIS)
	ok("ник хозяйки неизвестен — «рядом чужие постройки»; за запасом от сундука — можно", blind == NO_FOREIGN and beyond == "",
			"«%s», дальше «%s»" % [blind, Tr.shown(beyond)])
	var owner_ok: bool = charge.ignite(ANNA) == "" and charge.lit()
	charge.snuff()
	NetLapse.friends[ANNA] = [BORIS]
	var friend_ok: bool = charge.ignite(BORIS) == "" and charge.lit()
	charge.snuff()
	NetLapse.friends.erase(ANNA)
	ok("хозяйка у своих построек взрывает, друг её хозяйства — тоже", owner_ok and friend_ok,
			"хозяйка %s, друг %s" % [str(owner_ok), str(friend_ok)])
	# Луч: отвечает тот, кто поставил заряд.
	charge.placed_by = BORIS
	_beam(charge)
	var beam_foreign: bool = charge.lit()
	charge.snuff()
	_unbeam(charge)
	charge.placed_by = ANNA
	_beam(charge)
	var beam_owner: bool = charge.lit()
	charge.snuff()
	_unbeam(charge)
	ok("луч на заряде Бориса у сундука Ани фитиль не поджигает, на заряде Ани — поджигает", not beam_foreign and beam_owner,
			"Борис %s, Аня %s" % [str(beam_foreign), str(beam_owner)])
	# Цепочка тоже спрашивает: взрыв Бориса рядом её заряд у её сундука не подожжёт.
	var chained: bool = charge.chain(BORIS)
	ok("взрыв Бориса заряд у сундука Ани не поджигает", not chained and not charge.lit())
	Away.now_override = T0 + 101 * DAY
	var lapsed: bool = charge.ignite(BORIS) == "" and charge.lit()
	charge.snuff()
	Away.now_override = T0
	NetLapse.forced = false
	var own_game: bool = charge.ignite(BORIS) == "" and charge.lit()
	charge.snuff()
	ok("срок хозяйки вышел — взрывает любой; своя игра по сети и одиночная — правила нет", lapsed and own_game,
			"срок %s, своя игра %s" % [str(lapsed), str(own_game)])
	Away.now_override = -1
	NetLapse.reset()
	Net.parked = _parked0.duplicate(true)
	player.net_uid = _uid0
	player.nick = _nick0
	remove_machine(chest_c)
	remove_machine(c)


## Луч упёрся в заряд (как после перестроения луча) — и кадр заряда.
func _beam(charge: Dynamite) -> void:
	charge.beam_on = true
	charge._process(0.0)


func _unbeam(charge: Dynamite) -> void:
	charge.beam_on = false
	charge._process(0.0)


# ------------------------------------------------------------------ ЗАПИСЬ

func _state() -> void:
	var d: Dynamite = MachineBase.create("Dynamite") as Dynamite
	var idle_len: int = d.net_state().size()
	var idle_key: bool = d.save_state().has("fuse")
	d.fuse_left = 2.34
	d.lit_by = BORIS
	var twin: Dynamite = MachineBase.create("Dynamite") as Dynamite
	var read: int = twin.apply_net_state(d.net_state())
	var copy: AtomBomb = MachineBase.create("AtomBomb") as AtomBomb
	var bomb: AtomBomb = MachineBase.create("AtomBomb") as AtomBomb
	bomb.fuse_left = 5.0
	bomb.lit_by = ANNA
	copy.load_state(bomb.save_state())
	ok("фитиль идёт клиенту байтом записи сети и пишется в сохранение; у спокойного заряда ключа нет",
			idle_len == MachineBase.NET_BASE_BYTES + 1 and not idle_key and read == idle_len and twin.lit()
			and absf(twin.fuse_left - 2.4) < 0.001 and twin.logic_hint() == HINT_LIT and copy.lit() and copy.lit_by == ANNA
			and absf(copy.fuse_left - 5.0) < 0.001 and copy.radius() == Balance.BOMB_WIDE_RADIUS and copy.atomic() and not twin.atomic(),
			"байт %d, фитиль клиента %.1f, из сохранения %.1f" % [idle_len, twin.fuse_left, copy.fuse_left])
	var old: Dictionary = bomb.save_state()
	old.erase("wide_fuse")
	copy.load_state(old)
	var kept_small: bool = copy.lit() and copy.radius() == Balance.BOMB_RADIUS
	copy.snuff()
	ok("горящий заряд из старого файла остаётся малым до нового поджига", kept_small and copy.radius() == Blast.bomb_radius())
	for m in [d, twin, copy, bomb]:
		m.free()
	# Луч светил в заряд, фитиль потушили, мир записали: после загрузки тот же луч — не новый.
	var c: Vector2i = _arena(6)
	var charge: Dynamite = put_machine("Dynamite", c, 0) as Dynamite
	_beam(charge)
	var lit_once: bool = charge.lit()
	charge.snuff()
	var saved: Dictionary = charge.save_state()
	remove_machine(c)
	var again: Dynamite = put_machine("Dynamite", c, 0) as Dynamite
	again.load_state(saved)
	_beam(again)
	var quiet: bool = not again.lit()
	_unbeam(again)
	_beam(again)
	ok("луч светил в заряд и до сохранения — после загрузки фитиль не загорается; погас и зажёгся заново — горит",
			lit_once and bool(saved.get("beam", false)) and not saved.has("fuse") and quiet and again.lit(),
			"до записи %s, после загрузки тихо %s, новый луч %s" % [str(lit_once), str(quiet), str(again.lit())])
	remove_machine(c)


# ------------------------------------------------------------------ ЖИВОЕ И ПАМЯТНОЕ

func _guards() -> void:
	var c: Vector2i = _arena(8)
	var bush: Plant = World.add_planted("bush", c.x + 2, c.y, Game.game_time)
	World.graves.append({"x": c.x - 2, "y": c.y - 1, "nick": "Проба", "flowers": 0})
	var guards: Dictionary = Blast.guard_cells(c, Balance.DYNAMITE_RADIUS + 2)
	# Могилку несут в лапах (#1528): земля под её прежним местом — обычная.
	World.graves[World.graves.size() - 1]["lift"] = "Проба"
	var carried: Dictionary = Blast.guard_cells(c, Balance.DYNAMITE_RADIUS + 2)
	World.graves.pop_back()
	ok("взрыв не выбивает землю из-под растений и могилок", bush != null and guards.has(Vector2i(c.x + 2, c.y))
			and guards.has(Vector2i(c.x - 2, c.y)) and not Blast.breaks(Vector2i(c.x + 2, c.y), guards)
			and Blast.breaks(Vector2i(c.x, c.y + 1), guards) and not carried.has(Vector2i(c.x - 2, c.y)),
			"под охраной клеток %d, с могилкой в лапах — %d" % [guards.size(), carried.size()])
	if bush != null:
		bush.alive = false
	# Тени пугаются грохота: волна гонит их, как сирена.
	clear_cells(c + Vector2i(-6, -2), c + Vector2i(6, 0))
	var shade: Node = spawn_phantom_at(World.cell_to_world(c + Vector2i(4, 0)), "shade")
	var far: Node = spawn_phantom_at(World.cell_to_world(c + Vector2i(40, 0)), "shade")
	Blast.wave(c, Balance.DYNAMITE_RADIUS, false)
	ok("тень рядом бежит от грохота, дальняя — нет", shade != null and far != null and shade.state == Phantom.St.FLEE
			and far.state != Phantom.St.FLEE, "рядом %d, вдали %d" % [int(shade.state) if shade != null else -1, int(far.state) if far != null else -1])
	for p in [shade, far]:
		if p != null and is_instance_valid(p):
			p.queue_free()


func _cleanup() -> void:
	Game.time_of_day = _time0
	NetLapse.forced = false
	Away.now_override = -1
	clear_input()
	player.blast_soft = 0.0
	player.hp = Player.MAX_HP
	make_biome(Biomes.MEADOW, _seed0)
