extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_team_ghost (docs/logic.md, «Что дальше», п. 2): призрак схемы для всей команды.
##
## Клиент 0 ставит призрак своей схемы — хост принимает его (GHOST_UP), кладёт в список и шлёт
## всем (GHOSTS): у хоста и у клиента 1 — копия, подписанная ником клиента 0. Клиент 1 ПКМ
## ставит в копию огонёк — хост сам настраивает его по схеме клиента 0 (носик влево, зелёный),
## и это видно всем записью сети. Хост ставит свой призрак — его копия у обоих клиентов.
## Призрак далеко от своего героя хост не принимает, рядом — принимает. Клиент 1 достраивает
## схему: у него «Схема … котика … собрана!», у клиента 0 — свой «Схема собрана», копии гаснут,
## в списке хоста призрака клиента 0 больше нет. Игрок ушёл (NetWorld._on_peer_left →
## GhostPlan.peer_gone) — его призрак пропал у всех.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "c0_ghost", "seen", "ember", "host_ghost", "host_seen", "far", "near",
		"built", "gone", "done"]


## Схема клиента 0: огонёк носиком влево и зелёный (рука ставит его иначе), кнопка, дверь.
func _scheme() -> Dictionary:
	return {"title": "Дверь команды", "cells": [[0, 1, IDs.I.EMBER, "", 2, Beams.G], [2, 1, IDs.I.BUTTON, "", -1, -1],
			[5, 1, IDs.I.LIGHT_DOOR, "", -1, -1], [5, 0, IDs.I.LIGHT_DOOR, "", -1, -1]]}


func _nick(peer: int) -> String:
	return String(Net.peers.get(peer, {}).get("nick", ""))


## Название схемы клиента 0 у этого процесса: свой текст игрока — только если чат его пускает
## (NetChat.free_text), иначе — слова тетради «Схема на 4 блока» (SchemeBook.tame).
func _title_here() -> String:
	return "Дверь команды" if NetChat.free_text() else GhostPlan.TITLE_BLOCKS % GhostPlan.blocks_key(4)


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	GhostPlan.stop()
	GhostPlan.team_reset()
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	var spot: Vector2i = flat_cell()
	if p0 == null or p1 == null or spot.x < 0:
		ok("прокси клиентов и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	var a: Vector2i = spot
	ok("клиент 0 у своей схемы", await teleport_proxy(p0, surface_stand(a.x - 2)))
	ok("клиент 1 между кнопкой и дверью", await teleport_proxy(p1, surface_stand(a.x + 3)))
	p0.invuln = 1.0e9
	p1.invuln = 1.0e9
	# Предметы — в инвентарь прокси: клиентский add сеть затирает свежим INV.
	p1.inv.add(IDs.I.EMBER, 1)
	p1.inv.add(IDs.I.BUTTON, 1)
	p1.inv.add(IDs.I.LIGHT_DOOR, 2)
	share_put("plan", {"a": [a.x, a.y]})
	await barrier("plan")

	await barrier("c0_ghost", -1, 30.0)
	var peer0: int = p0.peer_id
	var peer1: int = p1.peer_id
	ok("хост: призрак клиента 0 в списке и копией у хоста, с ником клиента 0", await wait_until(func() -> bool:
		var g = GhostPlan.team.get(peer0)
		return (GhostPlan.shared.has(peer0) and g != null and is_instance_valid(g) and g.owner_nick == _nick(peer0)
				and _nick(peer0) != "" and g.pending() == 4), WAIT), str(GhostPlan.shared.keys()))
	ok("хост: название в списке — по правилам чата сервера", String(GhostPlan.shared.get(peer0, {}).get("title", "")) == _title_here(),
			"«%s», свой текст %s" % [String(GhostPlan.shared.get(peer0, {}).get("title", "")), str(NetChat.free_text())])
	await barrier("seen", -1, 30.0)

	await barrier("ember", -1, 40.0)
	var em: Ember = World.machines.get(a) as Ember
	ok("хост: огонёк клиента 1 в копии настроен по схеме клиента 0 — носик влево, зелёный", em != null
			and em.dir == 2 and em.color == Beams.G, "огонёк %s" % (("dir %d, цвет %d" % [em.dir, em.color]) if em != null else "нет"))

	GhostPlan.start(SchemeBook.PAGES[1], a + Vector2i(0, -4))
	ok("хост: свой призрак — в своём списке", GhostPlan.shared.has(1) and not GhostPlan.team.has(1))
	await barrier("host_ghost")
	await barrier("host_seen", -1, 30.0)

	await barrier("far", -1, 30.0)
	await wait(1.0)
	ok("хост: призрак далеко от героя клиента 1 не принят", not GhostPlan.shared.has(peer1), str(GhostPlan.shared.keys()))
	await barrier("near", -1, 30.0)
	ok("хост: призрак клиента 1 рядом с ним принят", await wait_until(func() -> bool:
		return GhostPlan.shared.has(peer1) and GhostPlan.team.has(peer1), WAIT), str(GhostPlan.shared.keys()))

	await barrier("built", -1, 60.0)
	ok("хост: схема клиента 0 собрана — её призрака нет ни в списке, ни копией", await wait_until(func() -> bool:
		return not GhostPlan.shared.has(peer0) and not GhostPlan.team.has(peer0), WAIT), str(GhostPlan.shared.keys()))
	# Как при уходе игрока: NetWorld._on_peer_left зовёт GhostPlan.peer_gone.
	GhostPlan.peer_gone(peer1)
	ok("хост: игрок ушёл — его призрака нет в списке", not GhostPlan.shared.has(peer1) and not GhostPlan.team.has(peer1))
	await barrier("gone", -1, 30.0)
	GhostPlan.stop()
	await barrier("done", -1, 30.0)
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	GhostPlan.stop()
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("a"):
		ok("c%d: план получен" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	player.invuln = 1.0e9
	var a: Vector2i = Vector2i(int(plan["a"][0]), int(plan["a"][1]))
	if i == 0:
		await _owner(a)
	else:
		await _builder(a)
	GhostPlan.stop()
	clear_input()
	await barrier("done")
	finish()


## Клиент 0: хозяин схемы.
func _owner(a: Vector2i) -> void:
	var g: GhostPlan = GhostPlan.start(_scheme(), a)
	ok("c0: свой призрак стоит — 4 клетки", g != null and g.pending() == 4)
	await barrier("c0_ghost")
	await barrier("seen")
	ok("c0: копии самого себя нет", not GhostPlan.team.has(Net.my_id()))
	await barrier("ember")
	ok("c0: огонёк товарища погасил клетку своего призрака", await wait_until(func() -> bool:
		return g != null and is_instance_valid(g) and g.pending() == 3, WAIT), str(g.pending()) if is_instance_valid(g) else "нет")
	await barrier("host_ghost")
	ok("c0: копия призрака хоста пришла, с ником хоста", await wait_until(func() -> bool:
		var h = GhostPlan.team.get(1)
		return h != null and is_instance_valid(h) and h.owner_nick == _nick(1) and h.pending() == 4, WAIT))
	await barrier("host_seen")
	await barrier("far")
	await barrier("near")
	var peer1: int = peer_of_uid(client_uid(1))
	ok("c0: копия призрака клиента 1 пришла", await wait_until(func() -> bool:
		return GhostPlan.team.has(peer1), WAIT))
	var done0: int = GhostPlan.completed
	ok("c0: товарищ достроил — своё «Схема «Дверь команды» собрана!»", await wait_until(func() -> bool:
		return GhostPlan.completed == done0 + 1, 30.0) and note_has("Схема «Дверь команды» собрана"))
	ok("c0: собранный призрак убран", await wait_until(func() -> bool:
		return GhostPlan.active == null or not is_instance_valid(GhostPlan.active), WAIT))
	await barrier("built")
	await barrier("gone")
	ok("c0: игрок 1 ушёл — копии его призрака нет", await wait_until(func() -> bool:
		return not GhostPlan.team.has(peer1), WAIT))
	GhostPlan.stop()


## Клиент 1: строит в чужой призрак.
func _builder(a: Vector2i) -> void:
	await barrier("c0_ghost")
	var peer0: int = peer_of_uid(client_uid(0))
	ok("c1: копия призрака клиента 0 пришла — его ник, 4 клетки", await wait_until(func() -> bool:
		var g = GhostPlan.team.get(peer0)
		return (g != null and is_instance_valid(g) and g.owner_nick == _nick(peer0) and _nick(peer0) != ""
				and g.pending() == 4), WAIT), str(GhostPlan.team.keys()))
	var mine = GhostPlan.team.get(peer0)
	ok("c1: название копии — по правилам чата клиента (свой текст — только в чате «свой текст»)",
			mine != null and is_instance_valid(mine) and String(mine.title) == _title_here(),
			"«%s», свой текст %s" % [String(mine.title) if mine != null else "", str(NetChat.free_text())])
	var e: Dictionary = GhostPlan.cell_entry(a)
	ok("c1: клетка копии — огонёк, подпись хозяина", int(e.get("item", 0)) == IDs.I.EMBER
			and String(e.get("by", "")) == _nick(peer0), str(e))
	await barrier("seen")

	ok("c1: огонёк, кнопка и двери пришли в рюкзак", await wait_until(func() -> bool:
		return (player.inv.count_of(IDs.I.EMBER) == 1 and player.inv.count_of(IDs.I.BUTTON) == 1
				and player.inv.count_of(IDs.I.LIGHT_DOOR) == 2), WAIT))
	select_empty_slot()
	await _rmb(a)
	ok("c1: ПКМ по копии — огонёк встал и настроен хостом по схеме: носик влево, зелёный", await wait_until(func() -> bool:
		var m: Ember = World.machines.get(a) as Ember
		return m != null and m.dir == 2 and m.color == Beams.G, WAIT), str(World.machines.get(a)))
	await barrier("ember")
	await barrier("host_ghost")
	ok("c1: копия призрака хоста пришла", await wait_until(func() -> bool:
		var h = GhostPlan.team.get(1)
		return h != null and is_instance_valid(h) and h.owner_nick == _nick(1), WAIT))
	await barrier("host_seen")

	# Призрак далеко от себя — хост не примет.
	var far: Dictionary = _scheme()
	Net.send(NetCodec.Msg.GHOST_UP, var_to_bytes({"title": "Далеко", "anchor": [clampi(a.x + 150, 0, World.W - 10), a.y],
			"cells": far["cells"]}))
	await barrier("far")
	# Хост проверил отказ и ждёт ближнего: свой призрак рядом — не чаще GHOST_UP_EVERY.
	await barrier("near")
	GhostPlan.start(SchemeBook.PAGES[3], a + Vector2i(0, -7))

	select_empty_slot()
	await _rmb(a + Vector2i(2, 0))
	select_empty_slot()
	await _rmb(a + Vector2i(5, 0))
	var copy = GhostPlan.team.get(peer0)
	var left: String = str(copy.pending()) if copy != null and is_instance_valid(copy) else "нет копии"
	UI.hud.notes = []
	var team0: int = GhostPlan.team_completed
	select_empty_slot()
	await _rmb(a + Vector2i(5, -1))
	var built: bool = await wait_until(func() -> bool: return GhostPlan.team_completed == team0 + 1, WAIT)
	var said: String = tr("Схема «%s» котика %s собрана! Включай и пробуй.") % [GhostPlan.title_shown(_title_here()), _nick(peer0)]
	ok("c1: последний блок — «Схема «…» котика … собрана!»", built and note_has(said),
			"до последнего блока осталось %s; копии %s, та же %s, счёт %d → %d; кнопка %s, двери %d/%d; «%s»" % [left,
			str(GhostPlan.team.keys()), str(GhostPlan.team.get(peer0) == copy), team0, GhostPlan.team_completed,
			str(World.machines.get(a + Vector2i(2, 0))), World.get_tile_v(a + Vector2i(5, 0)),
			World.get_tile_v(a + Vector2i(5, -1)), _notes()])
	ok("c1: копия собранной схемы ушла", await wait_until(func() -> bool:
		return not GhostPlan.team.has(peer0), WAIT))
	await barrier("built")
	await barrier("gone")


func _notes() -> String:
	var out: PackedStringArray = []
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)


func _rmb(cell: Vector2i) -> void:
	aim(World.cell_to_world(cell))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.4)
