extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_yard_neighbour: Пушок-сосед и колокольчик по сети (ADR-012, этап Д3б, docs/home-yard.md).
##
## Пушок и колокольчик у клиента там же, где у хоста. Задание одно на мир, его считает хост:
## E клиента у Пушка (InvOp.TALK с номером Village.NEIGHBOUR) — у хоста задание «попросил
## яблочко», у клиента облачко и строка с именем, метка над Пушком приходит в пакете GLOBAL.
## Яблоко в рюкзаке героя клиента — метка «?»; E — яблоко уходит у хоста, рыбки в кошелёк
## клиента, задание выполнено и у клиента. E клиента у колокольчика — колокольчик качается у
## клиента и у хоста (прокси звонит тем же нажатием).

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "asked", "apple", "thanked", "bell_plan", "rang", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _at(x: int, h: int) -> Vector2i:
	return HomeYard.at(World.beacon_cell, x, h)


## Точка «стоит в клетке c на полу под ней» (центр героя).
func _stand(c: Vector2i) -> Vector2:
	return Vector2(float(c.x * World.TILE) + 8.0, float((c.y + 1) * World.TILE) - Player.SIZE.y * 0.5)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	World.yard_skip = false
	make_biome(Biomes.MEADOW, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var nb: YardNeighbour = World.yard_neighbour
	var bell: YardBell = World.yard_bell
	if p0 == null or nb == null or bell == null:
		ok("прокси клиента, Пушок и колокольчик есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	ok("хост: с Пушком ещё не знакомы", Game.neighbour_state == YardNeighbour.St.ASLEEP)
	var porch: Vector2 = _stand(_at(HomeYard.NEIGHBOUR_X - 1, HomeYard.NEIGHBOUR_H))
	ok("клиент на крыльце рядом с Пушком", await teleport_proxy(p0, porch, 6.0), str(p0.global_position.distance_to(porch)))
	share_put("plan", {"nb": [nb.global_position.x, nb.global_position.y], "bell": [bell.global_position.x, bell.global_position.y]})
	await barrier("plan")
	await barrier("asked", -1, 40.0)
	ok("хост: E клиента — Пушок попросил яблочко", Game.neighbour_state == YardNeighbour.St.ASKED)
	p0.inv.add(IDs.I.APPLE, 1)
	await barrier("apple")
	await barrier("thanked", -1, 40.0)
	ok("хост: клиент угостил — яблоко ушло, задание выполнено", Game.neighbour_state == YardNeighbour.St.DONE
			and p0.inv.count_of(IDs.I.APPLE) == 0)
	# Колокольчик: клиент — у столбика в арке.
	var at_bell: Vector2 = _stand(_at(HomeYard.BELL_X, HomeYard.BELL_H))
	ok("клиент у колокольчика", await teleport_proxy(p0, at_bell, 6.0))
	var rings0: int = bell.rings
	share_put("bell_rings", rings0)
	await barrier("bell_plan")
	await barrier("rang", -1, 40.0)
	ok("хост: прокси клиента позвонил тем же нажатием — колокольчик качается и у хоста",
			await wait_until(func() -> bool: return bell.rings > rings0, WAIT))
	await barrier("done", -1, 40.0)
	share_clear(["plan", "bell_rings"])
	await wait_exit([0], 20.0)
	await _home(seed0)


func _home(seed0: int) -> void:
	Game.fish_in_scenario = false
	Net.session["biome"] = Biomes.MEADOW
	Game.time_of_day = 0.3
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


func _select_empty() -> void:
	for k in range(player.inv.hotbar_size - 1, -1, -1):
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — луг с двором" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.yard_stands(), World.biome)
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	var nb: YardNeighbour = World.yard_neighbour
	var bell: YardBell = World.yard_bell
	if not (plan is Dictionary) or nb == null or bell == null:
		ok("c%d: план получен, Пушок и колокольчик есть" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	ok("c%d: Пушок и колокольчик у клиента там же, где у хоста; над Пушком «!»" % i,
			nb.global_position == Vector2(float(plan["nb"][0]), float(plan["nb"][1]))
			and bell.global_position == Vector2(float(plan["bell"][0]), float(plan["bell"][1]))
			and await wait_until(func() -> bool: return nb.marker == "!", WAIT))
	var near: bool = await wait_until(func() -> bool:
		return player.global_position.distance_to(nb.global_position) < Player.E_TALK, WAIT)
	_select_empty()
	aim(nb.global_position)
	var aimed: bool = await wait_until(func() -> bool:
		return int(player.interact_target().get("npc", -1)) == Village.NEIGHBOUR, 4.0)
	UI.hud.clear_notes()
	await _press_e()
	var asked: bool = await wait_until(func() -> bool:
		return nb.say_text == HUD.device_words(Tr.shown(YardNeighbour.HELLO)) and note_has("Пушок"), WAIT)
	ok("c%d: E у Пушка — ответ хоста: облачко «угости яблочком» и строка с его именем" % i, near and aimed and asked,
			"рядом %s, цель %s, «%s»" % [near, aimed, nb.say_text])
	await barrier("asked")
	await barrier("apple")
	var marked: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.APPLE) == 1 and nb.marker == "?", WAIT)
	ok("c%d: задание из пакета GLOBAL, яблоко в рюкзаке — над Пушком «?»" % i, marked
			and Game.neighbour_state == YardNeighbour.St.ASKED, "метка «%s», состояние %d" % [nb.marker, Game.neighbour_state])
	Game.fish_in_scenario = true
	var f1: int = Profile.read_fish()
	UI.hud.clear_notes()
	await _press_e()
	var thanked: bool = await wait_until(func() -> bool:
		return (Profile.read_fish() == f1 + Balance.NEIGHBOUR_FISH and player.inv.count_of(IDs.I.APPLE) == 0
				and Game.neighbour_state == YardNeighbour.St.DONE and nb.marker == ""), WAIT)
	ok("c%d: угостил — рыбки в кошельке клиента, яблоко ушло, метки больше нет, дорога в Мурград сказана" % i,
			thanked and note_has("Мурград"), "рыбок %d → %d, состояние %d" % [f1, Profile.read_fish(), Game.neighbour_state])
	Game.fish_in_scenario = false
	await barrier("thanked")
	await barrier("bell_plan")
	var at_bell: bool = await wait_until(func() -> bool:
		return YardBell.near(player.global_position) == bell, WAIT)
	var rings0: int = bell.rings
	# Облачко «спасибо» ещё висит — звон его не перебивает; ждать его восемь секунд незачем.
	nb.say_t = 0.0
	aim(bell.bell_center())
	await _press_e()
	ok("c%d: E у колокольчика — он качается у клиента, Пушок зовёт к себе" % i, at_bell
			and await wait_until(func() -> bool: return bell.rings > rings0, WAIT)
			and nb.say_text == HUD.device_words(Tr.shown(YardNeighbour.BELL_WAKE)))
	await barrier("rang")
	clear_input()
	await barrier("done")
	finish()
