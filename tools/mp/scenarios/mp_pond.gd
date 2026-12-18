extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_pond (docs/workers.md § 4, «Свой пруд»): ведро и дождевая бочка у героя клиента.
##
## Воду считает хост. Хост копает у клиента озерцо и сухую яму, кладёт ему пустые вёдра и
## ставит бочку с водой. Клиент ПКМ пустым ведром по воде черпает клетку — ведро воды приходит
## ему в рюкзак, вода в озерце убывает у обоих; ПКМ полным ведром в яму — вода появляется в яме
## у обоих; E у бочки набирает ведро. Рыбку из ведра клиент выпускает в пруд — запас у хоста.
## Пруд ожил (#1413): у пруда удочка, рыбы в нём три — три рыбки плавают и у хоста, и у клиента
## (запас клиенту приходит с удочкой).

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "scooped", "poured", "barrel", "fry", "life", "done"]


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	Game.waters_key = ""
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	# Озерцо 3 × 2 справа от героя (полное), бочка — слева вплотную, за ней сухая яма 3 × 2.
	for x in range(spot.x + 1, spot.x + 4):
		for y in [spot.y + 1, spot.y + 2]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
	for x in range(spot.x - 4, spot.x - 1):
		for y in [spot.y + 1, spot.y + 2]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
		World.set_tile(x, spot.y + 3, IDs.T.STONE)
	for y in [spot.y + 1, spot.y + 2]:
		World.set_tile(spot.x - 5, y, IDs.T.STONE)
	var barrel_c: Vector2i = spot + Vector2i(-1, 0)
	MachineBase.place_machine("Barrel", barrel_c)
	var barrel: RainBarrel = World.machines.get(barrel_c) as RainBarrel
	barrel.water = 2.0
	p0.inv.remove_id(IDs.I.BUCKET, p0.inv.count_of(IDs.I.BUCKET))
	p0.inv.add(IDs.I.BUCKET, 2)
	await wait(0.6)
	var lake_cell: Vector2i = spot + Vector2i(1, 1)
	var pit_cell: Vector2i = spot + Vector2i(-2, 1)
	share_put("plan", {"lake": [lake_cell.x, lake_cell.y], "pit": [pit_cell.x, pit_cell.y], "barrel": [barrel_c.x, barrel_c.y]})
	await barrier("plan")

	# --- Клиент черпает и выливает.
	var lake0: int = _volume(spot.x + 1, spot.y)
	await barrier("scooped", -1, 40.0)
	ok("хост: ведро клиента забрало клетку воды из озерца", _volume(spot.x + 1, spot.y) == lake0 - World.FLUID_MAX
			and p0.inv.count_of(IDs.I.BUCKET_WATER) == 1, "%d → %d" % [lake0, _volume(spot.x + 1, spot.y)])
	await barrier("poured", -1, 40.0)
	ok("хост: клетка воды вылита в яму, ведро снова пустое", _volume(spot.x - 4, spot.y) == World.FLUID_MAX
			and p0.inv.count_of(IDs.I.BUCKET_WATER) == 0 and p0.inv.count_of(IDs.I.BUCKET) == 2,
			"в яме %d" % _volume(spot.x - 4, spot.y))
	await barrier("barrel", -1, 40.0)
	ok("хост: клиент набрал ведро из бочки", barrel.buckets() == 1 and p0.inv.count_of(IDs.I.BUCKET_WATER) == 1,
			"в бочке %d" % barrel.buckets())

	# --- Рыбка из ведра — в пруд: доливаем яму до шести клеток и даём клиенту ведро с рыбкой.
	for x in range(spot.x - 4, spot.x - 1):
		for y in [spot.y + 1, spot.y + 2]:
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
	p0.inv.add(IDs.I.BUCKET_FISH, 1)
	await wait(0.6)
	share_put("fry", true)
	await barrier("fry", -1, 40.0)
	var pond: Dictionary = Fishery.body_at(pit_cell)
	ok("хост: рыбка клиента выпущена в пруд — запас у хоста", Fishery.count(pond) == 1 and p0.inv.count_of(IDs.I.BUCKET_FISH) == 0,
			str(pond))

	# --- Пруд ожил: удочка на левом берегу, рыбы в пруду три.
	var rod_c: Vector2i = Vector2i(spot.x - 5, spot.y)
	World.set_tile(rod_c.x, rod_c.y, IDs.T.AIR)
	MachineBase.place_machine("Rod", rod_c)
	pond["fish"] = 3.0
	var host_seen: bool = await wait_until(func() -> bool: return _pond_fish(pit_cell) == 3, WAIT)
	var rod: WorkRod = World.machines.get(rod_c) as WorkRod
	ok("хост: в пруду три рыбы — три рыбки плавают, у удочки запас 3", host_seen and rod != null and rod.fish_n == 3,
			"рыбок %d, у удочки %d" % [_pond_fish(pit_cell), rod.fish_n if rod != null else -1])
	await barrier("life", -1, 40.0)
	await barrier("done")
	share_clear(["plan", "fry"])
	finish()


## Рыбок своего пруда в яме 3 × 2, правый нижний угол которой — pit_cell + (0, 1).
func _pond_fish(pit_cell: Vector2i) -> int:
	var wl: WaterLife = World.water_life
	if wl == null or not is_instance_valid(wl):
		return -1
	var n: int = 0
	for c in wl.critters:
		if not c.has("pond") or float(c["gone"]) > 0.0:
			continue
		var at: Vector2i = World.world_to_cell(c["pos"])
		if at.x >= pit_cell.x - 2 and at.x <= pit_cell.x and at.y >= pit_cell.y and at.y <= pit_cell.y + 1:
			n += 1
	return n


## Порций воды в яме 3 × 2 с левым краем x0 под рядом y0 (и в двух клетках над ней).
func _volume(x0: int, y0: int) -> int:
	var n: int = 0
	for x in range(x0, x0 + 3):
		for y in range(y0 - 1, y0 + 3):
			n += World.fluid_level(Vector2i(x, y))
	return n


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("lake"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var lake_cell: Vector2i = Vector2i(int(plan["lake"][0]), int(plan["lake"][1]))
	var pit_cell: Vector2i = Vector2i(int(plan["pit"][0]), int(plan["pit"][1]))
	var barrel_c: Vector2i = Vector2i(int(plan["barrel"][0]), int(plan["barrel"][1]))
	var ready: bool = await wait_until(func() -> bool:
		return World.get_tile_v(lake_cell) == IDs.T.WATER and player.inv.count_of(IDs.I.BUCKET) == 2 and World.machines.get(barrel_c) is RainBarrel, WAIT)
	ok("c0: вода озерца, вёдра и бочка пришли клиенту", ready, "вёдер %d" % player.inv.count_of(IDs.I.BUCKET))
	var barrel: RainBarrel = World.machines.get(barrel_c) as RainBarrel

	# --- Зачерпнуть.
	_select(IDs.I.BUCKET)
	aim(World.cell_to_world(lake_cell))
	var hint: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == HUD.HINT_BUCKET_SCOOP, 3.0)
	await _rmb()
	var scooped: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BUCKET_WATER) == 1, WAIT)
	ok("c0: ПКМ пустым ведром по воде — ведро воды в рюкзаке (INV)", hint and scooped and note_has("Ведро полное"),
			"«%s», вёдер воды %d" % [UI.hud.hint_text, player.inv.count_of(IDs.I.BUCKET_WATER)])
	await barrier("scooped")

	# --- Вылить в яму.
	_select(IDs.I.BUCKET_WATER)
	aim(World.cell_to_world(pit_cell + Vector2i(0, 1)))
	await wait(0.3)
	await _rmb()
	var poured: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BUCKET_WATER) == 0, WAIT)
	var wet: bool = await wait_until(func() -> bool: return _pit_wet(pit_cell), WAIT)
	ok("c0: ПКМ полным ведром — вода в яме видна и клиенту, ведро пустое", poured and wet)
	await barrier("poured")

	# --- Бочка.
	var seen: bool = await wait_until(func() -> bool: return barrel != null and barrel.buckets() == 2, WAIT)
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(barrel_c))
	var at_barrel: bool = await wait_until(func() -> bool: return _targets(barrel_c), 3.0)
	await _press_e()
	var filled: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.BUCKET_WATER) == 1 and barrel.buckets() == 1, WAIT)
	ok("c0: E у бочки — ведро воды, в бочке на ведро меньше", seen and at_barrel and filled and note_has("Ведро воды набрано"),
			"в бочке %d, вёдер воды %d" % [barrel.buckets() if barrel != null else -1, player.inv.count_of(IDs.I.BUCKET_WATER)])
	await barrier("barrel")

	# --- Рыбка в пруд.
	await wait_until(func() -> bool: return share_get("fry") != null, WAIT)
	var has_fish: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BUCKET_FISH) == 1, WAIT)
	_select(IDs.I.BUCKET_FISH)
	aim(World.cell_to_world(pit_cell))
	await wait(0.3)
	await _rmb()
	var released: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BUCKET_FISH) == 0, WAIT)
	var told: bool = await wait_until(func() -> bool: return note_has("Рыбка выпущена"), WAIT)
	ok("c0: ПКМ ведром с рыбкой по пруду — рыбка выпущена, сказано, сколько в пруду", has_fish and released and told)
	await barrier("fry")
	clear_input()

	# --- Пруд ожил: запас пруда клиенту приходит с удочкой.
	var alive: bool = await wait_until(func() -> bool: return _pond_fish(pit_cell) == 3, WAIT * 2.0)
	ok("c0: у пруда удочка, рыбы три — три рыбки плавают и у клиента", alive, "рыбок %d" % _pond_fish(pit_cell))
	await barrier("life")
	await barrier("done")
	finish()


## В нижнем ряду ямы (три клетки влево от pit_cell) есть вода.
func _pit_wet(pit_cell: Vector2i) -> bool:
	for x in range(pit_cell.x - 2, pit_cell.x + 1):
		if World.get_tile_v(Vector2i(x, pit_cell.y + 1)) == IDs.T.WATER:
			return true
	return false


## Цель E — логика в клетке c (бочка).
func _targets(c: Vector2i) -> bool:
	var tg: Dictionary = player.interact_target()
	return String(tg.get("kind", "")) == Player.ET_LOGIC and tg.get("cell", Vector2i(-1, -1)) == c


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if not player.inv.slots[k].is_empty() and player.inv.slots[k].id == id:
			player.inv.selected = k
			return


func _rmb() -> void:
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
