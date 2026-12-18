extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_murosaur: скелет мурозавра по сети (#1263, этап 2, docs/bones.md).
##
## Хост поднимает мир Костяного края и только потом пускает клиента. Мир клиент строит сам по сиду
## и краю из приветствия: пещера мурозавра и рисунки у него там же, где у хоста. Находку считает
## хост: хост ставит героя клиента в пещеру — мурозавр найден, нашёл клиент (его ник), хосту —
## весть о находке; клиенту — слово о находке, рыбки в свой кошелёк и запись в хронике мира.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "found", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _nodes() -> int:
	var n: int = 0
	for m in get_tree().get_nodes_in_group("murosaur"):
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			n += 1
	return n


func _chronicle_has_muro() -> bool:
	for rec in Chronicle.list:
		for e in rec["ev"]:
			if String(e[0]) == "muro":
				return true
	return false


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
	var r: Rect2i = World.murosaur_rect
	if p0 == null or r.size.x == 0:
		ok("прокси клиента есть, пещера мурозавра есть", false, str(r))
		await _skip(BARS)
		await _home(seed0)
		return
	p0.invuln = 1.0e9
	share_put("plan", {"rect": [r.position.x, r.position.y, r.size.x, r.size.y]})
	await barrier("plan")
	Game.muro_in_scenario = true
	var spot: Vector2 = World.murosaur_spot()
	ok("клиент в пещере мурозавра", await teleport_proxy(p0, spot + Vector2(-60.0, -12.0), 6.0))
	var found: bool = await wait_until(func() -> bool: return Game.muro_found, WAIT)
	var nick: String = Chronicle.clean_text(Chronicle.nick_of(p0), Chronicle.NICK_MAX)
	ok("хост: мурозавр найден, нашёл клиент — запись в хронике", found and nick != "" and Game.muro_by == nick
			and Game.muro_seen.has(WormPets.uid_of(p0)) and _chronicle_has_muro(), "кто: «%s», ник клиента «%s»" % [Game.muro_by, nick])
	ok("хост: весть о находке — у героя хоста", await wait_until(func() -> bool: return note_has("нашёл скелет мурозавра"), 3.0))
	await barrier("found", -1, 40.0)
	Game.muro_in_scenario = false
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	await wait_exit([0], 20.0)
	await _home(seed0)


## Вернуть хосту обычный мир: следующий сценарий в этом процессе ждёт Мурград.
func _home(seed0: int) -> void:
	Game.muro_in_scenario = false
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
	# Кошелёк открыт до барьера «plan»: хост сразу за ним ставит героя в пещеру, и на медленной
	# машине пропуск барьера и рыбки за находку приходят клиенту в одном опросе сети — раньше, чем
	# сценарий проснётся после барьера. Открыть кошелёк после барьера — рыбки уже отброшены.
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("rect"):
		ok("c%d: план получен" % i, false)
		Game.fish_in_scenario = false
		await _skip(BARS.slice(1))
		finish()
		return
	var hr: Array = plan["rect"]
	var host_rect: Rect2i = Rect2i(int(hr[0]), int(hr[1]), int(hr[2]), int(hr[3]))
	ok("c%d: пещера мурозавра — там же, где у хоста, скелет и рёбра на месте" % i,
			World.murosaur_rect == host_rect and _nodes() == 2, "%s / %s" % [str(World.murosaur_rect), str(host_rect)])
	var told: bool = await wait_until(func() -> bool: return note_has("Это же скелет мурозавра"), WAIT)
	var paid: bool = await wait_until(func() -> bool: return Profile.read_fish() == fish0 + Balance.MURO_FISH, WAIT)
	var chron: bool = await wait_until(func() -> bool: return _chronicle_has_muro(), WAIT)
	ok("c%d: у клиента — слово о находке, рыбки в кошелёк и запись в хронике" % i, told and paid and chron,
			"слово %s, рыбок %d → %d, хроника %s" % [str(told), fish0, Profile.read_fish(), str(chron)])
	Game.fish_in_scenario = false
	await barrier("found")
	clear_input()
	await barrier("done")
	finish()
