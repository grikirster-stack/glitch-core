extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_world_hold (#1078; docs/adr/0009-living-universe.md, § 7, этап К5б): трюм котолёта у героя
## клиента.
##
## Трюм считает хост, отсек игрока клиенту приходит в кадре ROCKET (ключ hd), команды —
## InvOp.VOYAGE (HOLD_PUT, HOLD_TAKE), ответы — уведомлением герою. Хост включает созвездие
## (папка с карточкой соседа «Космосклон») и кладёт клиенту резину. Клиент садится в кабину
## (BOARD_ON) и кладёт стопку из лапы: у хоста она в отсеке героя клиента и ушла из его рюкзака,
## у клиента — в своём отсеке из кадра и сказано «Положил в трюм». Пустой лапой — забрал всё
## назад. Прилетел груз (хост кладёт его в отсек героя клиента) — клиенту сказано, сколько стопок,
## отсек показывает их. Вышел из кабины — в трюм не положить, сказано почему.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "put", "take", "news", "done"]
const NEAR: String = "kosmo"


func _dir() -> String:
	return "user://links_mp_hold_%d/" % _share_port()


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var v: Voyage = Game.voyage
	if p0 == null or v == null:
		ok("прокси клиента и котолёт мира есть", false)
		await _skip(BARS)
		finish()
		return
	Links.forced = true
	Links.configure(_dir(), "home")
	Links.wipe()
	Links.configure(_dir(), "home")
	_neighbor()
	v._recount()
	ok("хост: созвездие — трюм открыт", v.hold_on(), "соседей %d" % v.links.size())
	p0.inv.remove_id(IDs.I.RUBBER, p0.inv.count_of(IDs.I.RUBBER))
	p0.inv.add(IDs.I.RUBBER, 6)
	var uid: int = WorldHold.key_of(p0)
	share_put("plan", {"uid": uid})
	await barrier("plan")

	await barrier("put", -1, 40.0)
	ok("хост: резина клиента — в отсеке его героя, из его рюкзака ушла", v.hold.list_of(uid) == [[IDs.I.RUBBER, 6]]
			and p0.inv.count_of(IDs.I.RUBBER) == 0, "%s, в рюкзаке %d" % [str(v.hold.list_of(uid)), p0.inv.count_of(IDs.I.RUBBER)])
	await barrier("take", -1, 40.0)
	ok("хост: пустой лапой клиент забрал всё — отсек пуст, резина в рюкзаке героя", v.hold.list_of(uid).is_empty()
			and p0.inv.count_of(IDs.I.RUBBER) == 6)
	# Груз прилетел к игроку клиента (как из Links.deliver_cargo): в отсек и сказать.
	v.hold.receive(uid, [[IDs.I.GLASS, 5], [IDs.I.COAL, 3]])
	v.hold.tell_news(p0)
	await barrier("news", -1, 40.0)
	ok("хост: в кабине клиента больше нет — в трюм не кладётся", v.hold.list_of(uid) == [[IDs.I.GLASS, 5], [IDs.I.COAL, 3]]
			and p0.inv.count_of(IDs.I.RUBBER) == 6, str(v.hold.list_of(uid)))
	await barrier("done")
	v.hold.clear()
	Links.wipe()
	Links.configure("", "")
	Links.forced = false
	v._recount()
	share_clear(["plan"])
	finish()


## Карточка соседа в папке созвездия — «свежая» (помечена вперёд: писать её некому).
func _neighbor() -> void:
	var card: Dictionary = {"id": NEAR, "name": "Космосклон", "biome": Biomes.SNOW, "port": 24652,
			"addrs": ["kosmo.example.org:31337"], "t": Time.get_unix_time_from_system() + 600.0,
			"players": 0, "max": 8, "proto": Net.PROTO}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Links.dir + "worlds"))
	var f: FileAccess = FileAccess.open(Links.dir + "worlds/%s.json" % NEAR, FileAccess.WRITE)
	f.store_string(JSON.stringify(card))
	f.close()
	Links.neighbors(true)


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var v: Voyage = Game.voyage
	var ready: bool = await wait_until(func() -> bool:
		return v != null and v.hold_on() and player.inv.count_of(IDs.I.RUBBER) == 6, WAIT)
	ok("c0: созвездие (кадр ROCKET) и резина пришли клиенту — трюм открыт", ready,
			"резины %d, трюм %s" % [player.inv.count_of(IDs.I.RUBBER), str(v != null and v.hold_on())])
	if not ready:
		await _skip(BARS.slice(1))
		finish()
		return
	v.set_aboard(player, true)
	await wait(0.5)

	# --- Положить стопку из лапы.
	_select(IDs.I.RUBBER)
	ok("c0: подсказка у трюма — «положить в трюм: Резиновый блок ×6»",
			v.hold_hint(player) == "[E] — положить в трюм: Резиновый блок ×6", v.hold_hint(player))
	ok("c0: команда ушла хосту — ответа сразу нет", v.hold_use(player) == "")
	var put: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.RUBBER) == 0 and v.hold.mine == [[IDs.I.RUBBER, 6]], WAIT)
	var told: bool = await wait_until(func() -> bool: return note_has("Положил в трюм: Резиновый блок ×6"), WAIT)
	ok("c0: резина ушла из рюкзака (INV), в своём отсеке из кадра ROCKET, сказано", put and told,
			"резины %d, отсек %s" % [player.inv.count_of(IDs.I.RUBBER), str(v.hold.mine)])
	await barrier("put")

	# --- Пустой лапой — забрать всё.
	_select_empty()
	ok("c0: пустая лапа — «забрать из трюма: Резиновый блок ×6»",
			v.hold_hint(player) == "[E] — забрать из трюма: Резиновый блок ×6", v.hold_hint(player))
	v.hold_use(player)
	var took: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.RUBBER) == 6 and v.hold.mine.is_empty(), WAIT)
	var told2: bool = await wait_until(func() -> bool: return note_has("Забрал из трюма всё: 1 стопка"), WAIT)
	ok("c0: резина снова в рюкзаке, отсек пуст, сказано", took and told2, str(v.hold.mine))
	await barrier("take")

	# --- Груз прилетел: сказано и видно.
	var news: bool = await wait_until(func() -> bool:
		return note_has("В трюме котолёта твой груз: 2 стопки") and v.hold.mine.size() == 2, WAIT)
	ok("c0: прилетел груз — сказано «2 стопки», отсек показывает стекло и уголь", news, str(v.hold.mine))
	# --- Вышел из кабины — в трюм не положить.
	v.set_aboard(player, false)
	await wait(0.5)
	_select(IDs.I.RUBBER)
	v.hold_use(player)
	var refused: bool = await wait_until(func() -> bool: return note_has("зайди внутрь"), WAIT)
	await wait(0.4)
	ok("c0: не в кабине — хост не кладёт и говорит почему", refused and player.inv.count_of(IDs.I.RUBBER) == 6)
	await barrier("news")
	clear_input()
	await barrier("done")
	finish()


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if not player.inv.slots[k].is_empty() and player.inv.slots[k].id == id:
			player.inv.selected = k
			return


func _select_empty() -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return
