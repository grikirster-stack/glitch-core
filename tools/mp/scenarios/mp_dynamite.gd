extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_dynamite (ADR-035, #1527; docs/adr/0035-blast.md): динамит и атомная бомба по сети —
## выделенный сервер и два игрока, фитиль поджигают настоящим вводом клиентов.
##
##  * Борис жмёт E у динамита в чистом поле: фитиль горит (у него — из записи сети: плашка с
##    отсчётом), ему сказано отбежать; взрыв считает хост — у обоих клиентов те же клетки стали
##    воздухом, заряд исчез, пришли вспышка и грохот, Бориса подбросило, здоровье прежнее;
##  * динамит у сундука Ани Борису не поджечь: отказ словами с её ником приходит от хоста;
##  * Аня поджигает его сама — взрыв, её сундук с яблоками цел и у хоста, и у клиентов;
##  * атомная бомба в пяти клетках от Бориса: пролом, завал, траектории, стекло и место
##    коровы у клиентов совпадают с хостом; Борис приземлился целым.
## Правила «где нельзя», друг хозяйства, срок, луч и цепочка — в одиночном сценарии dynamite.

const WAIT: float = 12.0
const JOIN_WAIT: float = 165.0
const DENIED: String = "Рядом постройки котика Аня: здесь взрывать нельзя."
## Площадка: столько клеток влево и вправо от первого заряда.
const LEFT: int = 6
const RIGHT: int = 62
## Столько клеток за краем площадки должны быть сухими.
const BRIM: int = 2


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var joined: bool = await wait_players(1 + clients, JOIN_WAIT)
	ok("хост + %d клиента вошли" % clients, joined)
	if not joined or not await barrier("in", clients, JOIN_WAIT):
		finish()
		return
	ok("прокси клиентов с вводом", await wait_proxies(clients, 20.0))
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	var site: Vector2i = _site()
	if p0 == null or p1 == null or site.x < 0:
		ok("прокси Ани и Бориса, площадка в стороне от домов", false)
		finish()
		return
	NetLapse.reset()
	var anna: int = client_uid(0)
	var boris: int = client_uid(1)
	_ground(site)
	var d1: Vector2i = site
	var d2: Vector2i = site + Vector2i(16, 0)
	var chest_c: Vector2i = site + Vector2i(22, 0)
	# Бомба дальше запаса вокруг сетевого круга от сундука Ани (Blast.keep_out), иначе Борису откажут.
	var b3: Vector2i = site + Vector2i(46, 0)
	for c in Blast.disc(b3, Balance.BOMB_NET_RADIUS):
		if c.y > b3.y:
			World.set_tile(c.x, c.y, IDs.T.DIRT)
	var cow: Plant = World.add_planted("cow", b3.x + 2, b3.y + 1, Plant.BORN_GROWN)
	for pair in [["Dynamite", d1], ["Dynamite", d2], ["Chest", chest_c], ["AtomBomb", b3]]:
		MachineBase.place_machine(String(pair[0]), pair[1])
	var first: Dynamite = World.machines.get(d1) as Dynamite
	var second: Dynamite = World.machines.get(d2) as Dynamite
	var chest: Chest = World.machines.get(chest_c) as Chest
	var bomb: AtomBomb = World.machines.get(b3) as AtomBomb
	if first == null or second == null or chest == null or bomb == null:
		ok("заряды и сундук Ани поставлены", false)
		finish()
		return
	first.placed_by = boris
	second.placed_by = anna
	bomb.placed_by = boris
	chest.owner_uid = anna
	chest.placed_by = anna
	chest.receive_item(IDs.I.APPLE, 3)
	ok("Борис у динамита в поле, Аня — у своего сундука", await teleport_proxy(p1, World.cell_to_world(d1 + Vector2i(2, 0)))
			and await teleport_proxy(p0, World.cell_to_world(d2 + Vector2i(2, 0))))
	share_put("plan", {"d1": d1, "d2": d2, "chest": chest_c, "bomb": b3,
			"cow_home": World.world_to_cell(cow.home_pos)})
	await barrier("built")

	# --- Борис поджигает динамит в чистом поле.
	var hp1: float = p1.hp
	var n0: int = Blast.count
	var soft: Array = _soft(d1, Balance.DYNAMITE_RADIUS)
	await barrier("lit1")
	ok("хост: E Бориса поджёг фитиль", Blast.count > n0 or (is_instance_valid(first) and first.lit() and first.lit_by == boris))
	ok("хост: фитиль догорел — взрыв", await wait_until(func() -> bool: return Blast.count > n0, 10.0))
	var res: Dictionary = Blast.last
	var fell: int = 0
	for k in (res.get("dropped", {}) as Dictionary).values():
		fell += int(k)
	ok("хост: выбито всё мягкое в круге, предмет — с каждой третьей клетки, заряда больше нет",
			int(res.get("broken", -1)) == soft.size() and soft.size() > 6 and fell == soft.size() / Balance.DYNAMITE_DROP_EVERY
			and not World.machines.has(d1), "выбито %d из %d, упало %d" % [int(res.get("broken", -1)), soft.size(), fell])
	ok("хост: Бориса взрыв не ранил — здоровье прежнее, мягкая посадка включена", p1.hp == hp1 and not p1.dead and p1.blast_soft > 0.0,
			"здоровье %.0f → %.0f" % [hp1, p1.hp])
	share_put("hole", soft)
	await barrier("boom1")

	# --- Динамит у сундука Ани: Борису отказ.
	ok("Борис — у динамита рядом с сундуком Ани", await teleport_proxy(p1, World.cell_to_world(d2 + Vector2i(-2, 0))))
	share_put("at2", true)
	await barrier("refused")
	ok("хост: динамит у сундука Ани Борису не поджечь — фитиль не горит", is_instance_valid(second) and not second.lit()
			and World.machines.get(d2) == second and Blast.count == n0 + 1)
	n0 = Blast.count

	# --- Аня поджигает его сама.
	var hp0: float = p0.hp
	hp1 = p1.hp
	await barrier("lit2")
	ok("хост: фитиль Ани догорел — взрыв", await wait_until(func() -> bool: return Blast.count > n0, 10.0))
	ok("хост: сундук Ани цел, яблоки в нём; Аня и Борис целы", World.machines.get(chest_c) == chest
			and _apples(chest) == 3 and p0.hp == hp0 and p1.hp == hp1 and not p0.dead and not p1.dead,
			"яблок %d, Аня %.0f, Борис %.0f" % [_apples(chest), p0.hp, p1.hp])
	await barrier("boom2")

	# --- Атомная бомба: Борис в пяти клетках. Фитиль короткий — поджигает хост от имени Бориса.
	ok("Борис — в пяти клетках от бомбы", await teleport_proxy(p1, World.cell_to_world(b3 + Vector2i(5, 0))))
	hp1 = p1.hp
	n0 = Blast.count
	var changed_area: Array[Vector2i] = Blast.disc(b3, Balance.BOMB_NET_RADIUS + 2)
	var before: Dictionary = {}
	for c: Vector2i in changed_area:
		before[c] = World.get_tile_v(c)
	var why: String = bomb.ignite(boris, 2.0)
	ok("хост: бомба Бориса вдали от сундука Ани загорелась", why == "" and bomb.lit(), Tr.shown(why))
	ok("хост: взрыв бомбы", await wait_until(func() -> bool: return Blast.count > n0, 10.0))
	res = Blast.last
	ok("хост: в свободной игре на сервере у бомбы сетевой радиус", int(res.get("radius", -1)) == Balance.BOMB_NET_RADIUS
			and Balance.BOMB_NET_RADIUS > Balance.BOMB_RADIUS)
	var glass: Array = []
	for c: Vector2i in changed_area:
		if World.get_tile_v(c) == IDs.T.ATOM_GLASS:
			glass.append(c)
	var terrain: Array = []
	var hollow: int = 0
	var pile: int = 0
	for c: Vector2i in changed_area:
		var tile: int = World.get_tile_v(c)
		if tile == before[c]:
			continue
		terrain.append([c, tile])
		if tile == IDs.T.AIR and DB.tile_solid(before[c]):
			hollow += 1
		if before[c] == IDs.T.AIR and DB.tile_solid(tile):
			pile += 1
	# Клиенты сверяют число траекторий с тем, что хост отправил в событии взрыва.
	# Срез неба клиенты считают сами по пришедшим клеткам — он должен совпасть с хостом.
	var trail: Dictionary = {"glass": glass, "terrain": terrain, "cow_home": World.world_to_cell(cow.home_pos),
			"landing": cow.cow_blast_landing, "moves": int(res.get("flown", -1)), "sky": World._sky_cut_rows()}
	# Завалу хватает места не всем блокам: остальные волна прессует о дно пролома, поэтому
	# и пустых, и уложенных клеток не больше, чем оторвано.
	# Чаша вынимает верхний грунт и кладёт часть на вал: и пустот, и уложенного больше.
	var torn: int = int(res.get("broken", -1)) + int(res.get("bowl", 0)) + int(res.get("rim", 0))
	ok("хост: пролом и завал без добычи; стекло на месте, корова перелетела", bool(res.get("atomic", false))
			and (res.get("dropped", {}) as Dictionary).is_empty() and hollow > 0 and hollow <= torn and pile <= torn
			and int(res.get("broken", -1)) <= Balance.BOMB_NET_ROCKFALL and int(trail["moves"]) > 0 and int(trail["moves"]) <= torn
			and _trail_same(trail) and int(res.get("compacted", 0)) > 40,
			"оторвано %d, пустых %d, уложено %d, траекторий %d, стекла %d, корова %s, столбцов неба %d" % [
					torn, hollow, pile, int(trail["moves"]), glass.size(), str(cow.cow_blast_landing), World.sky_cut.size()])
	share_put("trail", trail)
	await wait(3.0)
	ok("хост: Борис приземлился без урона", p1.hp == hp1 and not p1.dead,
			"здоровье %.0f → %.0f, падал %.1f клеток" % [hp1, p1.hp, p1.last_fall_tiles])
	await barrier("boom3")
	for s in chest.slots:
		s.take(s.count)
	chest.dismantle()
	NetLapse.reset()
	await barrier("done")
	share_clear(["plan", "hole", "at2", "trail"])
	finish()


## Клетка первого заряда: над ровной землёй, а вся площадка — там, где взрывать можно.
func _site() -> Vector2i:
	var bx: int = World.beacon_cell.x
	# Сухого места на всю ширину нет (сид 99: озёра и дома) — годится и с водой внутри: её зальёт
	# камнем _ground, лишь бы озеро не стояло у самого края.
	for brim in [false, true]:
		for side in [1, -1]:
			for k in range(8, 40):
				var x0: int = bx + side * k * 5 - (RIGHT if side < 0 else 0)
				if x0 - LEFT < 6 or x0 + RIGHT >= World.W - 6:
					continue
				var g: int = World.surface[x0 + 20]
				var free: bool = not _wet(x0, g, brim)
				for dx in range(-LEFT, RIGHT + 1, 4):
					if not free or Blast.refusal_pack(Vector2i(x0 + dx, g - 1), Balance.BOMB_NET_RADIUS, 0) != "":
						free = false
						break
				if free:
					return Vector2i(x0, g - 1)
	return Vector2i(-1, -1)


## Вода или лава у площадки (_ground ставит воздух, но озеро рядом — нет): на сиде 2718 в клетке
## бомбы стояла вода, и бомба не ставилась. brim — смотреть только края: что внутри, _ground закроет.
func _wet(x0: int, g: int, brim: bool) -> bool:
	for x in range(x0 - LEFT - BRIM, x0 + RIGHT + BRIM + 1):
		if brim and x >= x0 - LEFT and x <= x0 + RIGHT:
			continue
		for y in range(g - 14, g + 15):
			var t: int = World.get_tile(x, y)
			if t == IDs.T.WATER or t == IDs.T.LAVA:
				return true
	return false


## Ровная каменная площадка: небо над строкой заряда, камень под ней.
func _ground(site: Vector2i) -> void:
	for x in range(site.x - LEFT, site.x + RIGHT + 1):
		for y in range(site.y - 12, site.y + 1):
			World.set_tile(x, y, IDs.T.AIR)
		for y in range(site.y + 1, site.y + 14):
			World.set_tile(x, y, IDs.T.STONE)
	# Коровка, что паслась на прежней земле площадки, падает на новый камень не сразу
	# (Plant._cow_tick): ставим её туда сейчас. Иначе клетка под ней — опора растения, взрыв её
	# не берёт — становится охраной уже после расчёта ямы (_soft), и выбито «14 из 15».
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive and String((p as Plant).kind) == "cow":
			(p as Plant).global_position.y = (p as Plant).cow_rest_y()


## Клетки круга, которые взрыв заряда из клетки c должен выбить.
func _soft(c: Vector2i, r: int) -> Array:
	var guards: Dictionary = Blast.guard_cells(c, r + 2)
	guards.erase(c + Vector2i(0, 1))   # опора самого заряда выбивается: к взрыву его в мире нет
	var out: Array = []
	for cell in Blast.disc(c, r):
		if Blast.breaks(cell, guards):
			out.append(cell)
	return out


func _apples(chest: Chest) -> int:
	var n: int = 0
	for s in chest.slots:
		if not s.is_empty() and s.id == IDs.I.APPLE:
			n += s.count
	return n


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	if not await barrier("in", -1, JOIN_WAIT):
		finish()
		return
	await barrier("built")
	await wait_until(func() -> bool: return share_get("plan") is Dictionary, WAIT)
	var plan = share_get("plan")
	if not (plan is Dictionary):
		ok("c%d: план от хоста" % i, false)
		finish()
		return
	ok("c%d: заряды и сундук Ани видны" % i, await wait_until(_built.bind(plan), WAIT))
	if i == 0:
		await _anna(plan)
	else:
		await _boris(plan)


## Плашка HUD начинается словами start. Её пишет кадр отрисовки: ждём, а не читаем сразу.
func _hint_starts(start: String) -> bool:
	return String(UI.hud.hint_text).begins_with(start)


func _built(plan: Dictionary) -> bool:
	return World.machines.get(plan["d1"]) is Dynamite and World.machines.get(plan["d2"]) is Dynamite \
			and World.machines.get(plan["chest"]) is Chest and World.machines.get(plan["bomb"]) is AtomBomb


func _boris(plan: Dictionary) -> void:
	var d1: Vector2i = plan["d1"]
	var d2: Vector2i = plan["d2"]
	var b3: Vector2i = plan["bomb"]
	var first: Dynamite = World.machines.get(d1) as Dynamite
	var at1: Vector2 = World.cell_to_world(d1)
	_empty_paw()
	aim(first.global_position)
	await wait(0.5)
	ok("c1: у динамита плашка зовёт поджечь фитиль", await wait_until(_hint_starts.bind("[E] или луч — поджечь · взрыв через 3 с"), WAIT),
			"«%s»" % UI.hud.hint_text)
	var hp0: float = player.hp
	await _press_e()
	var burning: bool = await wait_until(_fuse_told.bind(first, "Фитиль горит! Отбеги: взрыв через 3 с."), WAIT)
	ok("c1: фитиль горит — у клиента это видно из записи сети; Борису сказано отбежать", burning, str(notes.slice(-3)))
	var counted: bool = await wait_until(_hint_starts.bind("Фитиль горит: "), 2.0)
	ok("c1: на плашке отсчёт, и «забрать» на ней нет", counted and String(UI.hud.hint_text).ends_with(" · [E] — потушить"),
			"«%s»" % UI.hud.hint_text)
	await barrier("lit1")
	ok("c1: взрыв: заряд исчез, пришли вспышка и грохот, Бориса подбросило", await wait_until(_boom_seen.bind(d1, at1), 12.0),
			"подбросило %d раз" % player.blast_tosses)
	await barrier("boom1")
	var hole = share_get("hole")
	ok("c1: клетки ямы у клиента — воздух, как у хоста", hole is Array and await wait_until(_all_air.bind(hole), WAIT))
	ok("c1: здоровье прежнее", player.hp == hp0 and not player.dead, "здоровье %.0f → %.0f" % [hp0, player.hp])

	# У динамита рядом с сундуком Ани.
	await wait_until(_moved_to.bind(d2), WAIT)
	var second: Dynamite = World.machines.get(d2) as Dynamite
	clear_input()
	_empty_paw()
	aim(second.global_position)
	await wait(0.5)
	await _press_e()
	var denied: bool = await wait_until(func() -> bool: return notes_with(DENIED) >= 1, WAIT)
	ok("c1: динамит у сундука Ани не загорелся — отказ словами с её ником", denied and is_instance_valid(second)
			and not second.lit(), str(notes.slice(-3)))
	clear_input()
	await barrier("refused")
	hp0 = player.hp
	var tosses: int = player.blast_tosses
	await barrier("lit2")
	var boom2: bool = await wait_until(_tossed_after.bind(d2, tosses), 12.0)
	ok("c1: динамит Ани взорвался рядом — Бориса подбросило, сундук Ани на месте", boom2
			and World.machines.get(plan["chest"]) is Chest, "подбросило %d раз" % player.blast_tosses)
	await barrier("boom2")

	# Атомная бомба.
	tosses = player.blast_tosses
	var boom3: bool = await wait_until(_tossed_after.bind(b3, tosses), 20.0)
	ok("c1: бомба взорвалась — Бориса подбросило", boom3, "подбросило %d раз" % player.blast_tosses)
	await wait_until(func() -> bool: return share_get("trail") is Dictionary, WAIT)
	var trail = share_get("trail")
	ok("c1: пролом, завал, стекло и место коровы совпадают с хостом", trail is Dictionary
			and await wait_until(_trail_same.bind(trail), WAIT))
	ok("c1: вылеты блоков идут от пролома к настоящему завалу", trail is Dictionary and _rock_trails(b3, int(trail["moves"])))
	await barrier("boom3")
	ok("c1: после посадки Бориса здоровье прежнее", player.hp == hp0 and not player.dead,
			"здоровье %.0f → %.0f" % [hp0, player.hp])
	await barrier("done")
	finish()


func _anna(plan: Dictionary) -> void:
	var d2: Vector2i = plan["d2"]
	var second: Dynamite = World.machines.get(d2) as Dynamite
	await barrier("lit1")
	await barrier("boom1")
	var hole = share_get("hole")
	ok("c0: яма от динамита Бориса видна и Ане", hole is Array and await wait_until(_all_air.bind(hole), WAIT))
	await barrier("refused")
	var hp0: float = player.hp
	_empty_paw()
	aim(second.global_position)
	await wait(0.5)
	await _press_e()
	var burning: bool = await wait_until(_fuse_told.bind(second, "Фитиль горит! Отбеги"), WAIT)
	ok("c0: Аня у своего сундука поджигает фитиль — ей не отказано", burning and notes_with("взрывать нельзя") == 0,
			str(notes.slice(-3)))
	clear_input()
	await barrier("lit2")
	var gone: bool = await wait_until(func() -> bool: return not World.machines.has(d2), 12.0)
	ok("c0: взрыв: заряд исчез, сундук с яблоками на месте, Аня цела", gone and World.machines.get(plan["chest"]) is Chest
			and player.hp == hp0 and not player.dead, "здоровье %.0f → %.0f" % [hp0, player.hp])
	await barrier("boom2")
	await wait_until(func() -> bool: return share_get("trail") is Dictionary, WAIT)
	var trail = share_get("trail")
	ok("c0: пролом, завал, стекло и место коровы совпадают с хостом", trail is Dictionary
			and await wait_until(_trail_same.bind(trail), WAIT))
	ok("c0: вылеты блоков идут от пролома к настоящему завалу", trail is Dictionary
			and _rock_trails(plan["bomb"], int(trail["moves"])))
	await barrier("boom3")
	await barrier("done")
	finish()


## Клиент: взрыв заряда из клетки c дошёл до него — заряда нет, героя подбросило, пришли события
## вспышки и грохота в точке at.
func _boom_seen(c: Vector2i, at: Vector2) -> bool:
	if World.machines.has(c) or player.blast_tosses < 1:
		return false
	return events_near(NetCodec.Ev.FX, "kind", NetCodec.Fx.BLAST, at, 48.0) >= 1 \
			and events_near(NetCodec.Ev.SOUND, "sound", "blast", at, 48.0) >= 1


## Клиент: фитиль заряда горит (из записи сети), и герою сказано said.
func _fuse_told(charge: Dynamite, said: String) -> bool:
	return is_instance_valid(charge) and charge.lit() and notes_with(said) >= 1


## Клиент: заряда в клетке c больше нет, и героя подбросило ещё раз (было before).
func _tossed_after(c: Vector2i, before: int) -> bool:
	return not World.machines.has(c) and player.blast_tosses == before + 1


## Клиент: хост переставил героя к клетке c.
func _moved_to(c: Vector2i) -> bool:
	return share_get("at2") == true and player.global_position.distance_to(World.cell_to_world(c)) < 56.0


func _all_air(cells: Array) -> bool:
	for c in cells:
		if World.get_tile_v(c) != IDs.T.AIR:
			return false
	return not cells.is_empty()


func _trail_same(trail: Dictionary) -> bool:
	var glass: Array = trail.get("glass", [])
	if glass.size() != Balance.BOMB_TROPHIES:
		return false
	for c in glass:
		if World.get_tile_v(c) != IDs.T.ATOM_GLASS:
			return false
	for row: Array in trail.get("terrain", []):
		if World.get_tile_v(row[0]) != row[1]:
			return false
	if World._sky_cut_rows() != PackedInt32Array(trail.get("sky", PackedInt32Array())):
		return false
	var home: Vector2i = trail["cow_home"]
	var landing: Vector2i = trail["landing"]
	if landing.x <= home.x:
		return false
	for plant: Plant in World.plants:
		if is_instance_valid(plant) and plant.kind == "cow" and World.world_to_cell(plant.home_pos) == home:
			return plant.alive and plant.cow_blast_landing == landing
	return false


func _rock_trails(center: Vector2i, count: int) -> bool:
	var pos: Vector2 = World.cell_to_world(center)
	for event: Dictionary in UI.net_events:
		if event.get("kind", -1) != NetCodec.Fx.BLAST or event.get("pos") != pos or not event.has("rocks"):
			continue
		var moves: Array[Vector3i] = Blast._unpack_rocks(center, event["rocks"])
		if moves.is_empty() or moves.size() != count:
			return false
		for move: Vector3i in moves:
			if World.tiles[move.x] != IDs.T.AIR or not DB.tile_solid(World.tiles[move.y]):
				return false
		return true
	return false


## Пустая ячейка хотбара в лапу: E у заряда — фитиль, а не «положить вещь».
func _empty_paw() -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


## Одно нажатие E.
func _press_e() -> void:
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	await wait(0.2)
