extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_lizard: ящерица-песчанка по сети (песчаное зелье Костяного края, docs/adr/0029-cauldron.md § 22).
##
## Срок ящерицы считает хост: владельцу «ты ящерица» приходит байтом формы пакета OWN, остальным —
## байтом формы строки игрока в STATE. В песке свой герой двигается сам, как и ходит: хост сверяет
## скорость и стены, а песок и песчаник ящерице не стена (NetPlayers.position_ok). В песке ли она,
## прокси и марионетки узнают по месту. Срок вышел в песке — форма 11: ящерица без срока, пока не
## выберется; котиком её делает хост, когда прокси вышел из песка.
##
##  * хост роет у лагеря ванну песка над песчаником; клиент видит её у себя;
##  * клиент пьёт песчаное зелье на песке: у хоста зелье ушло, прокси — ящерица, байт формы
##    «ящерица» в строке состояния и в OWN; клиенту сказано;
##  * клиент ныряет и плывёт вбок: хост видит прокси в песке — ни одной поправки позиции;
##  * срок у хоста вышел, пока клиент в песке: у хоста прокси без срока (форма 11), клиенту сказано
##    выбираться; он сам выбирается наверх — снова котик, поправок позиции нет;
##  * хост сам ящерица в песке: клиент видит ящерицей его марионетку, в песке.

const WAIT: float = 8.0
const LONG: float = 40.0
const BARS: Array[String] = ["placed", "drunk", "dived", "sanded", "ended", "host_dive", "done"]
## Ванна: ширина, песок и песчаник вглубь, клеток.
const PIT_W: int = 8
const SAND_D: int = 3
const SANDSTONE_D: int = 3


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _feet(h: Player) -> float:
	return h.global_position.y + h.body.y * 0.5


## Ванна песка у лагеря в каменной рамке, над ней чисто. Возвращает (левый столбец, строка песка).
func _dig_pit() -> Vector2i:
	var x0: int = World.beacon_cell.x + 18
	if World.village_cell.x >= 0 and absi(World.village_cell.x - (x0 + PIT_W / 2)) < 40:
		x0 = World.beacon_cell.x - 18 - PIT_W
	var g: int = 0
	for x in range(x0 - 2, x0 + PIT_W + 2):
		g = maxi(g, int(World.surface[x]))
	var bottom: int = g + SAND_D + SANDSTONE_D
	for x in range(x0 - 2, x0 + PIT_W + 2):
		for y in range(g - 8, g):
			World.set_tile(x, y, IDs.T.AIR)
		for y in range(g, bottom + 1):
			var inside: bool = x >= x0 and x < x0 + PIT_W and y < bottom
			World.set_tile(x, y, (IDs.T.SAND if y < g + SAND_D else IDs.T.SANDSTONE) if inside else IDs.T.STONE)
	return Vector2i(x0, g)


func _spot(pit: Vector2i, col: int) -> Vector2:
	return Vector2(float((pit.x + col) * World.TILE) + 8.0, float(pit.y * World.TILE) - 11.0)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.BONES, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	var pit: Vector2i = _dig_pit()
	var top: float = float(pit.y * World.TILE)
	p0.invuln = 1.0e9
	p0.hp = p0.max_hp()
	for s in p0.inv.slots:
		s.take(s.count)
	var stand: Vector2 = _spot(pit, 2)
	ok("герой клиента на песке ванны", await teleport_proxy(p0, stand, 6.0), str(p0.global_position.distance_to(stand)))
	p0.inv.add(IDs.I.SAND_POTION, 1)
	player.global_position = surface_stand(pit.x - 8)
	player.vel = Vector2.ZERO
	player.invuln = 1.0e9
	share_put("lizard", {"x": pit.x, "g": pit.y})
	await barrier("placed")

	# --- 1. Клиент пьёт зелье.
	var corr0: int = int(np()._st[p0.peer_id]["corr_n"])
	await barrier("drunk", -1, LONG)
	ok("хост: клиент выпил песчаное зелье — у его героя оно ушло, прокси — ящерица",
			p0.is_lizard() and p0.inv.count_of(IDs.I.SAND_POTION) == 0 and p0.lizard_turns == 1,
			"ящерица %s, зелий %d" % [p0.is_lizard(), p0.inv.count_of(IDs.I.SAND_POTION)])
	ok("хост: в строке состояния героя клиента и в его пакете OWN стоит байт формы «ящерица»",
			int(p0.net_state_row(0)["form"]) == Player.FORM_LIZARD and int(p0.net_own(0, 0, false)["form"]) == Player.FORM_LIZARD)

	# --- 2. Клиент ныряет и плывёт.
	await barrier("dived", -1, LONG)
	ok("хост: ящерица клиента в песке — ни одной поправки позиции", p0.in_sand() and _feet(p0) > top + 16.0
			and int(np()._st[p0.peer_id]["corr_n"]) == corr0,
			"ступни на %.0f px ниже песка, поправок %d" % [_feet(p0) - top, int(np()._st[p0.peer_id]["corr_n"]) - corr0])

	# --- 3. Срок вышел в песке.
	p0.lizard_t = 0.05
	var sanded: bool = await wait_until(func() -> bool: return p0.lizard_sanded, WAIT)
	ok("хост: срок вышел в песке — прокси ящерица без срока, байт формы 11", sanded and p0.is_lizard()
			and int(p0.net_state_row(0)["form"]) == Player.FORM_SANDED, "форма %d" % int(p0.net_state_row(0)["form"]))
	await barrier("sanded", -1, LONG)
	ok("хост: ящерица клиента выбралась — прокси снова котик, не в песке", await wait_until(func() -> bool:
		return not p0.is_lizard() and not p0.body_in_sand(), 12.0), "ступни %.0f, песок %.0f" % [_feet(p0), top])
	await barrier("ended", -1, LONG)
	ok("хост: за всё плавание — ни одной поправки позиции", int(np()._st[p0.peer_id]["corr_n"]) == corr0,
			"поправок %d" % (int(np()._st[p0.peer_id]["corr_n"]) - corr0))

	# --- 4. Хост сам ящерица в песке.
	player.global_position = _spot(pit, 5)
	player.vel = Vector2.ZERO
	await wait(0.4)
	player.lizard_begin()
	hold(KEY_S)
	var under: bool = await wait_until(func() -> bool: return player.in_sand() and player.head_in_sand(), 3.0)
	release(KEY_S)
	await wait(0.4)
	ok("хост: свой герой — ящерица в песке", under and player.is_lizard() and player.in_sand())
	await barrier("host_dive", -1, LONG)
	player.global_position = surface_stand(pit.x - 8)
	player.vel = Vector2.ZERO
	player.lizard_reset()
	await barrier("done", -1, LONG)
	share_clear(["lizard"])
	await wait_exit([0], 20.0)
	await _home(seed0)


## Вернуть хосту обычный мир: следующий сценарий в этом процессе ждёт Мурград.
func _home(seed0: int) -> void:
	Net.session["biome"] = Biomes.MEADOW
	Game.time_of_day = 0.3
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — Костяной край" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.BONES, World.biome)
	await barrier("in")
	await barrier("placed")
	var plan = share_get("lizard")
	var px: int = -1
	var g: int = -1
	if plan is Dictionary and (plan as Dictionary).has("x"):
		px = int(plan["x"])
		g = int(plan["g"])
	ok("c%d: ванна песка от хоста — на месте: песок над песчаником" % i, px >= 0 and await wait_until(func() -> bool:
		return World.get_tile(px + 2, g) == IDs.T.SAND and World.get_tile(px + 2, g + SAND_D) == IDs.T.SANDSTONE, WAIT))
	ok("c%d: песчаное зелье от хоста — в хотбаре" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.SAND_POTION) == 1, WAIT))
	var slot: int = slot_of(IDs.I.SAND_POTION)
	if px < 0 or slot < 0 or slot >= player.inv.hotbar_size:
		ok("c%d: план и зелье в хотбаре" % i, false, "ячейка %d" % slot)
		await _skip(BARS.slice(1))
		finish()
		return
	var top: float = float(g * World.TILE)

	# --- 1. Выпить.
	player.inv.selected = slot
	UI.hud.clear_notes()
	await wait(0.3)
	aim(player.global_position + Vector2(-120.0, -60.0))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c%d: выпил — хост сделал героя ящерицей, зелье потрачено" % i, await wait_until(func() -> bool:
		return player.is_lizard() and player.inv.count_of(IDs.I.SAND_POTION) == 0, WAIT),
			"ящерица %s, зелий %d" % [player.is_lizard(), player.inv.count_of(IDs.I.SAND_POTION)])
	ok("c%d: ему сказано, что он ящерица" % i, await wait_until(func() -> bool: return note_has("Ты ящерица-песчанка"), WAIT), _notes())
	await barrier("drunk", -1, LONG)

	# --- 2. Нырнуть и проплыть вбок.
	var epoch0: int = player.net_epoch
	hold(KEY_S)
	var under: bool = await wait_until(func() -> bool:
		return player.in_sand() and player.head_in_sand() and _feet(player) > top + 28.0, 3.0)
	release(KEY_S)
	await wait(0.3)
	var x_before: float = player.global_position.x
	hold(KEY_D)
	await wait(0.5)
	release(KEY_D)
	await wait(0.5)
	ok("c%d: ящерица нырнула в песок и проплыла вбок — хост её не вернул" % i, under and player.in_sand()
			and player.global_position.x > x_before + 30.0 and player.net_epoch == epoch0,
			"вбок на %.0f px, ступни на %.0f px ниже песка" % [player.global_position.x - x_before, _feet(player) - top])
	UI.hud.clear_notes()
	await barrier("dived", -1, LONG)

	# --- 3. Срок вышел в песке: «вниз» держит ящерицу в песке, пока хост не сверит.
	hold(KEY_S)
	var told: bool = await wait_until(func() -> bool:
		return player.lizard_sanded and note_has("Зелье кончилось в песке"), WAIT)
	ok("c%d: хост закончил срок в песке — ящерица без срока, сказано выбираться" % i, told and player.is_lizard(), _notes())
	await barrier("sanded", -1, LONG)
	release(KEY_S)
	var out: bool = await wait_until(func() -> bool:
		return not player.is_lizard() and player.on_ground and not player.body_in_sand(), 12.0)
	# Лапы ещё опускаются на песок, а слова хоста — в пути: «снова котик» придёт следующим кадром.
	out = out and await wait_until(func() -> bool:
		return note_has("снова котик") and absf(_feet(player) - top) < 1.5, WAIT)
	ok("c%d: сама выбралась наверх — снова котик на песке, хост её не возвращал" % i, out and player.net_epoch == epoch0,
			"ступни %.1f, песок %.1f | %s" % [_feet(player), top, _notes()])
	await barrier("ended", -1, LONG)

	# --- 4. Хост — ящерица в песке.
	var host_hero: Player = np().heroes.get(1) as Player
	ok("c%d: марионетка хоста — ящерица в песке" % i, host_hero != null and await wait_until(func() -> bool:
		return host_hero.is_lizard() and host_hero.body_in_sand(), WAIT))
	await barrier("host_dive", -1, LONG)
	await barrier("done", -1, LONG)
	finish()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
