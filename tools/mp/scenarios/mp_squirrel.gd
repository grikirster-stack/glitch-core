extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_squirrel: белка по сети (лесное зелье Ёлочного леса, docs/adr/0029-cauldron.md § 21).
##
## Срок белки считает хост: владельцу «ты белка» приходит байтом формы пакета OWN, остальным —
## байтом формы строки игрока в STATE. По стволу и с ветки на ветку свой герой двигается сам, как
## и ходит: хост сверяет только скорость и стены. Держится ли белка за ствол, марионетка и прокси
## узнают по месту — у самого ствола и не на земле. Шишки и грибы замечает каждый процесс: метки
## — свои у владельца, счёт мест в конце говорит хост.
##
##  * клиент пьёт лесное зелье у ели: у хоста зелье ушло, прокси — белка, байт формы «белка» в
##    строке состояния и в OWN; клиенту сказано;
##  * клиент лезет по стволу до макушки и держится: хост видит прокси у шпиля, держащимся за
##    ствол, — ни одной поправки позиции; клиент замечает шишки (плоды — с хоста);
##  * клиент спрыгивает на лапу и прыгает на лапу соседней ели: хост видит прокси на лапе
##    соседней ели, поправок нет;
##  * срок у хоста вышел, пока клиент стоял на лапе: клиент снова котик, ему сказано, сколько
##    мест белка заметила, лапа его не держит — он на земле;
##  * хост сам белка и держится за ствол: клиент видит белкой его марионетку, держащейся за ствол.

const WAIT: float = 8.0
const LONG: float = 40.0
const BARS: Array[String] = ["placed", "drunk", "climbed", "leaped", "ended", "host_climb", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Две соседние ели на ровной земле, ближе всех к лагерю: между стволами 4–7 клеток. [ель, соседняя]
## или пусто.
func _pair() -> Array:
	var firs: Array = []
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).climbable():
			firs.append(p)
	firs.sort_custom(func(a: Plant, b: Plant) -> bool: return a.global_position.x < b.global_position.x)
	var best: Array = []
	var best_d: float = INF
	var mid: float = float(World.beacon_cell.x * World.TILE)
	for k in range(firs.size() - 1):
		var a: Plant = firs[k]
		var b: Plant = firs[k + 1]
		var gap: float = b.global_position.x - a.global_position.x
		if gap < 64.0 or gap > 112.0 or absf(b.global_position.y - a.global_position.y) > 0.5:
			continue
		var d: float = absf(a.global_position.x - mid)
		if d < best_d:
			best_d = d
			best = [a, b]
	return best


func _feet(h: Player) -> float:
	return h.global_position.y + h.body.y * 0.5


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.FOREST, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var pair: Array = _pair()
	if p0 == null or pair.is_empty():
		ok("прокси клиента и две соседние ели есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	var a: Plant = pair[0]
	var b: Plant = pair[1]
	p0.invuln = 1.0e9
	p0.hp = p0.max_hp()
	for s in p0.inv.slots:
		s.take(s.count)
	# Лишайниковая кочка у ствола — твёрдая: героя из неё сдвинуло бы вбок от ели (сид 5150).
	for fir: Plant in pair:
		var foot: Vector2i = World.world_to_cell(fir.global_position - Vector2(0.0, World.TILE * 0.5))
		for dx in range(-1, 2):
			if World.get_tile(foot.x + dx, foot.y) == IDs.T.MOSS:
				World.set_tile(foot.x + dx, foot.y, IDs.T.AIR)
	var stand: Vector2 = Vector2(a.global_position.x, a.global_position.y - 11.0)
	ok("герой клиента у ствола ели", await teleport_proxy(p0, stand, 6.0), str(p0.global_position.distance_to(stand)))
	p0.inv.add(IDs.I.FOREST_POTION, 1)
	player.global_position = surface_stand(World.world_to_cell(a.global_position).x - 6)
	player.vel = Vector2.ZERO
	player.invuln = 1.0e9
	share_put("squirrel", {"a": a.index, "b": b.index})
	await barrier("placed")

	# --- 1. Клиент пьёт зелье.
	var corr0: int = int(np()._st[p0.peer_id]["corr_n"])
	await barrier("drunk", -1, LONG)
	ok("хост: клиент выпил лесное зелье — у его героя оно ушло, прокси — белка",
			p0.is_squirrel() and p0.inv.count_of(IDs.I.FOREST_POTION) == 0 and p0.squirrel_turns == 1,
			"белка %s, зелий %d" % [p0.is_squirrel(), p0.inv.count_of(IDs.I.FOREST_POTION)])
	ok("хост: в строке состояния героя клиента и в его пакете OWN стоит байт формы «белка»",
			int(p0.net_state_row(0)["form"]) == Player.FORM_SQUIRREL and int(p0.net_own(0, 0, false)["form"]) == Player.FORM_SQUIRREL)

	# --- 2. Клиент лезет по стволу.
	await barrier("climbed", -1, LONG)
	var top: float = a.global_position.y + a.climb_top()
	ok("хост: белка клиента у шпиля ели и держится за ствол — ни одной поправки позиции",
			absf(_feet(p0) - top) < 4.0 and p0.squirrel_clings() and int(np()._st[p0.peer_id]["corr_n"]) == corr0,
			"ступни %.0f, шпиль %.0f, поправок %d" % [_feet(p0), top, int(np()._st[p0.peer_id]["corr_n"]) - corr0])

	# --- 3. С ветки на ветку.
	await barrier("leaped", -1, LONG)
	ok("хост: белка клиента на лапе соседней ели — поправок позиции нет", p0._fir_branch_under() == b
			and int(np()._st[p0.peer_id]["corr_n"]) == corr0, "поправок %d" % (int(np()._st[p0.peer_id]["corr_n"]) - corr0))

	# --- 4. Срок вышел на лапе ели.
	p0.squirrel_t = 0.05
	ok("хост: срок белки клиента вышел — прокси снова котик", await wait_until(func() -> bool: return not p0.is_squirrel(), WAIT))
	await barrier("ended", -1, LONG)
	var landed: bool = await wait_until(func() -> bool:
		return p0.on_ground and p0._fir_branch_under() == null and absf(_feet(p0) - b.global_position.y) < 24.0, WAIT)
	ok("хост: герой клиента на земле, а не на лапе ели", landed, "ступни %.0f, земля %.0f, на земле %s"
			% [_feet(p0), b.global_position.y, p0.on_ground])

	# --- 5. Хост сам белка и держится за ствол.
	player.global_position = Vector2(a.global_position.x, a.global_position.y - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	player.squirrel_begin()
	hold(KEY_W)
	await wait(0.35)
	release(KEY_W)
	await wait(0.4)
	ok("хост: свой герой — белка и держится за ствол", player.is_squirrel() and player.squirrel_clings()
			and not player.on_ground)
	await barrier("host_climb", -1, LONG)
	player.squirrel_reset()
	await barrier("done", -1, LONG)
	share_clear(["squirrel"])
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
	ok("c%d: мир хоста получен — Ёлочный лес" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.FOREST, World.biome)
	await barrier("in")
	await barrier("placed")
	var plan = share_get("squirrel")
	var a: Plant = null
	var b: Plant = null
	if plan is Dictionary and (plan as Dictionary).has("a"):
		var ai: int = int(plan["a"])
		var bi: int = int(plan["b"])
		if ai >= 0 and ai < World.plants.size() and bi >= 0 and bi < World.plants.size():
			a = World.plants[ai]
			b = World.plants[bi]
	ok("c%d: ели плана — те же, что у хоста, и по ним лазают" % i, a != null and b != null and a.climbable() and b.climbable())
	ok("c%d: лесное зелье от хоста — в хотбаре" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FOREST_POTION) == 1, WAIT))
	var slot: int = slot_of(IDs.I.FOREST_POTION)
	if a == null or b == null or slot < 0 or slot >= player.inv.hotbar_size:
		ok("c%d: план и зелье в хотбаре" % i, false, "ячейка %d" % slot)
		await _skip(BARS.slice(1))
		finish()
		return

	# --- 1. Выпить.
	player.inv.selected = slot
	UI.hud.clear_notes()
	await wait(0.3)
	aim(player.global_position + Vector2(-120.0, -60.0))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c%d: выпил — хост сделал героя белкой, зелье потрачено" % i, await wait_until(func() -> bool:
		return player.is_squirrel() and player.inv.count_of(IDs.I.FOREST_POTION) == 0, WAIT),
			"белка %s, зелий %d" % [player.is_squirrel(), player.inv.count_of(IDs.I.FOREST_POTION)])
	ok("c%d: ему сказано, что он белка" % i, await wait_until(func() -> bool: return note_has("Ты белка"), WAIT), _notes())
	await barrier("drunk", -1, LONG)

	# --- 2. По стволу до макушки.
	var top: float = a.global_position.y + a.climb_top()
	var epoch0: int = player.net_epoch
	hold(KEY_W)
	var reached: bool = await wait_until(func() -> bool: return absf(_feet(player) - top) < 1.5, 3.0)
	release(KEY_W)
	await wait(0.6)
	ok("c%d: белка долезла по стволу до шпиля и держится — хост её не вернул" % i, reached and player.squirrel_clings()
			and absf(_feet(player) - top) < 1.5 and player.net_epoch == epoch0, "ступни %.0f, шпиль %.0f" % [_feet(player), top])
	ok("c%d: белка заметила шишки на елях — плоды с хоста, метки свои" % i, player.squirrel_seen.has(a)
			and player.squirrel_found >= 1, "заметила %d" % player.squirrel_seen.size())
	await barrier("climbed", -1, LONG)

	# --- 3. На лапу и с ветки на ветку.
	hold(KEY_S)
	await wait_until(func() -> bool: return _feet(player) >= a.global_position.y - 52.0, 2.0)
	release(KEY_S)
	await wait(0.1)
	hold(KEY_D)
	await wait(0.06)
	release(KEY_D)
	var stood: bool = await wait_until(func() -> bool: return player.on_ground and player._fir_branch_under() == a, 2.0)
	await wait(0.3)
	hold(KEY_D)
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	await wait_until(func() -> bool: return player.global_position.x >= b.global_position.x - 12.0, 2.0)
	release(KEY_D)
	var leaped: bool = await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.4)
	ok("c%d: со ствола — на лапу ели, оттуда прыжком — на лапу соседней ели" % i, stood and leaped
			and player._fir_branch_under() == b and player.squirrel_leaps == 1 and player.net_epoch == epoch0,
			"прыжков %d" % player.squirrel_leaps)
	UI.hud.clear_notes()
	await barrier("leaped", -1, LONG)

	# --- 4. Срок вышел на лапе.
	var told: bool = await wait_until(func() -> bool:
		return not player.is_squirrel() and note_has("снова котик") and note_has("Белка заметила шишки и грибы"), WAIT)
	ok("c%d: хост закончил белку — снова котик, ему сказано, сколько мест белка заметила" % i, told, _notes())
	ok("c%d: лапа ели котика не держит — он на земле" % i, await wait_until(func() -> bool:
		return player.on_ground and player._fir_branch_under() == null, WAIT))
	await barrier("ended", -1, LONG)

	# --- 5. Хост — белка на стволе.
	var host_hero: Player = np().heroes.get(1) as Player
	ok("c%d: марионетка хоста — белка и держится за ствол" % i, host_hero != null and await wait_until(func() -> bool:
		return host_hero.is_squirrel() and host_hero.squirrel_clings(), WAIT))
	await barrier("host_climb", -1, LONG)
	await barrier("done", -1, LONG)
	finish()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
