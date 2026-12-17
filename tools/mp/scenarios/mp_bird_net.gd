extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_bird_net: сачок по сети (#1210, docs/adr/0025-bird-feather.md § 11).
##
## Ловит хост: взмах героя клиента — обычный ввод, а что в лапе (сачок), хост знает по выбранной
## ячейке прокси. Хост сажает ночную птицу перед героем клиента и даёт ему сачок. Клиент берёт
## сачок в лапу, видит подсказку и взмахивает по марионетке птицы: у хоста птица поймана и
## отпущена, перо падает герою клиента. Птичий альбом лежит в профиле клиента — запись туда
## приходит личным событием Ev.ALBUM (альбом птиц), строку о новой птичке говорит клиент. Потом
## отпущенная птица улетает вверх — и у клиента тоже.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "net", "caught", "gone", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _birds() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("bird"):
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			out.append(n)
	return out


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
	Game.time_of_day = 0.85
	p0.invuln = 1.0e9
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	for s in p0.inv.slots:
		s.take(s.count)
	p0.inv.add(IDs.I.NET, 1)
	var at: Vector2 = World.cell_to_world(spot) + Vector2(30.0, -18.0)
	var bird: Bird = Bird.create(at, 7)
	World.add_world_node(bird)
	bird.global_position = at
	bird.set_physics_process(false)   # висит на месте, пока клиент не взмахнёт
	share_put("plan", {"bird": [at.x, at.y], "biome": World.biome})
	await barrier("plan")
	await barrier("net")
	await barrier("caught", -1, 40.0)
	ok("хост: взмах клиента сачком поймал птицу — она отпущена, перо у героя клиента",
			is_instance_valid(bird) and bird.freed and p0.inv.count_of(IDs.I.FEATHER) == Balance.BIRD_FEATHERS,
			"перьев у клиента %d" % p0.inv.count_of(IDs.I.FEATHER))
	if is_instance_valid(bird):
		bird.set_physics_process(true)
	await barrier("gone", -1, 40.0)
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if int(player.inv.slots[k].id) == id and not player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func _clear_album() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var path: String = Profile.default_path()
	if Profile.fetch(cfg, path) == OK and cfg.has_section(BirdAlbum.SECTION):
		cfg.erase_section(BirdAlbum.SECTION)
		Profile.store(cfg, path)
	BirdAlbum.forget()


func run_client(_i: int) -> void:
	await barrier("in")
	_clear_album()
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("bird"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var biome: String = String(plan["biome"])
	var seen: bool = await wait_until(func() -> bool: return _birds().size() == 1, WAIT)
	var got_net: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.NET) == 1, WAIT)
	ok("c0: птица пришла клиенту, сачок в рюкзаке", seen and got_net)
	_select(IDs.I.NET)
	var bird: Node2D = _birds()[0] if seen else null
	aim(bird.global_position if bird != null else Vector2(float(plan["bird"][0]), float(plan["bird"][1])))
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == HUD.HINT_NET, 4.0)
	ok("c0: сачок в лапе — подсказка про ночную птицу", hinted, "«%s»" % UI.hud.hint_text)
	await barrier("net")
	UI.hud.clear_notes()
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_LEFT)
	var album: bool = await wait_until(func() -> bool: return BirdAlbum.has(biome), WAIT)
	var name: String = BirdAlbum.bird_name(biome)
	ok("c0: птица — в альбоме клиента, строки о сачке и о новой птичке — у него", album and BirdAlbum.count() == 1
			and await wait_until(func() -> bool: return note_has("В сачке — %s!" % name), 4.0)
			and note_has("В птичьем альбоме новая птичка: %s." % name))
	var feather: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FEATHER) == Balance.BIRD_FEATHERS, WAIT)
	ok("c0: перо — в рюкзаке клиента", feather, "перьев %d" % player.inv.count_of(IDs.I.FEATHER))
	await barrier("caught")
	var gone: bool = await wait_until(func() -> bool: return _birds().is_empty(), 20.0)
	ok("c0: отпущенная птица улетела и у клиента", gone)
	await barrier("gone")
	_clear_album()
	clear_input()
	await barrier("done")
	finish()
