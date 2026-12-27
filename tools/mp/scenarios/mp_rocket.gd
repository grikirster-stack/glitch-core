extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_rocket: котолёт по сети (docs/rocket.md) — вся компания летит вместе.
##
## Хост ставит доску склада и сундук; клиент сдаёт брёвна кнопкой «Сложить груз» (Act.CARGO_PUT) —
## из рюкзака, который считает хост, — а камень кнопкой «Груз на склад» из своего сундука вдали от доски. Остальной груз кладёт хост и строит котолёт; сам садится в кабину.
## У клиента котолёт тоже стоит (кадр ROCKET), на борту 1 из 2 — ждём его. Клиент садится
## (InvOp.VOYAGE), хост жмёт кнопку: отсчёт, полёт, кадр TRAVEL — клиент строит мир «Снега»
## по сиду и просит снимок. После посадки у клиента тот же сид и биом, котолёт, рюкзак на
## месте, а дельты мира снова идут (хост ставит блок — клиент его видит). Первая семёрка у обоих одна и та
## же (сид дома, ADR-039): хост читает терминал — кусочек письма и листок с ним у клиента тоже. Роща и озеро,
## которым дали имена дома, видны клиенту и из «Снега», а сон про Гостя ему не повторяют: сон у каждого свой.

const MARK_ITEM: int = IDs.I.LAMP
## Брёвен у клиента больше, чем просит груз, — на столько.
const SPARE: int = 3
## Имена за озером: роща, озеро и домик.
const SONG: Dictionary = {"fallen": true, "awake": true, "color": 4, "beats": 2, "worked": 6, "words": [
		{"shape": 1, "color": 1, "notes": [1, 4]}, {"shape": 2, "color": 2, "notes": [2, 4]}]}


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 20.0))
	var v: Voyage = Game.voyage
	var me: Player = Game.player
	me.invuln = 1.0e9
	# Склад у лагеря: доска, сундук, весь груз.
	var spot: Vector2i = flat_cell()
	ok("хост: доска склада и сундук", spot.x >= 0 and MachineBase.place_machine("Storage", spot)
			and MachineBase.place_machine("Chest", spot + Vector2i(1, 0)))
	var chest: Chest = World.machines.get(spot + Vector2i(1, 0)) as Chest
	await wait(0.4)
	# Клиент сдаёт брёвна сам: лишнее остаётся у него.
	var logs: int = int(v.cargo_need.get(IDs.I.LOG, 0))
	var guest: Player = hero_of(0)
	guest.inv.remove_id(IDs.I.LOG, guest.inv.count_of(IDs.I.LOG))
	guest.inv.add(IDs.I.LOG, logs + SPARE)
	ok("хост: клиент у доски склада", await teleport_proxy(guest, World.cell_to_world(spot), 6.0))
	share_put("logs", logs)
	await barrier("cargo")
	await barrier("cargo_put")
	ok("хост: брёвна клиента — в сундуке склада, лишние — у него", logs > 0 and int(v.cargo_have[IDs.I.LOG]) == logs
			and guest.inv.count_of(IDs.I.LOG) == SPARE, "%s, у клиента %d" % [str(v.cargo_have), guest.inv.count_of(IDs.I.LOG)])
	# Свой сундук клиента вдали от доски: кнопка окна «Груз на склад» увозит из него камень.
	var far: Vector2i = flat_cell(spot.x, Voyage.STORE_RADIUS + 6)
	ok("хост: сундук клиента вдали от склада", far.x >= 0 and absi(far.x - spot.x) > Voyage.STORE_RADIUS
			and MachineBase.place_machine("Chest", far), str(far))
	var own: Chest = World.machines.get(far) as Chest
	# Стартовые камни клиента уехали ещё с доски: здесь — остаток строки.
	var stones: int = int(v.cargo_need.get(IDs.I.STONE, 0)) - int(v.cargo_have.get(IDs.I.STONE, 0))
	if own != null:
		own.owner_uid = WormPets.uid_of(guest)
		own.receive_item(IDs.I.STONE, stones + SPARE)
	ok("хост: клиент у своего сундука", await teleport_proxy(guest, World.cell_to_world(far), 6.0))
	share_put("own", far)
	share_put("stones", stones)
	await barrier("own_chest")
	await barrier("own_sent")
	ok("хост: камень клиента уехал на склад, лишний — в его сундуке", stones > 0 and int(v.cargo_have[IDs.I.STONE]) == int(v.cargo_need[IDs.I.STONE])
			and own != null and Voyage._in_box(own, IDs.I.STONE) == SPARE, str(v.cargo_have))
	if own != null:
		own.dismantle()
	if chest != null:
		for id in v.cargo_need:
			chest.receive_item(int(id), int(v.cargo_need[id]) - int(v.cargo_have.get(id, 0)))
	await wait(0.4)
	ok("хост: груз собран", v.cargo_ready)
	ok("хост: котолёт построен", v.build_rocket(me) == "" and v.rocket_cell.x >= 0)
	v.rocket_build = 1.0
	v.fuel = 1.0   # заправку проверяет сценарий rocket
	me.global_position = v.rocket.door_pos() + Vector2(0.0, 4.0)
	me.call("_enter_house", v.rocket)
	await wait(0.4)
	ok("хост: на борту 1 из 2 — ждём клиента", v.aboard_n == 1 and v.alive_n == 2, "%d/%d «%s»" % [
			v.aboard_n, v.alive_n, v.waiting_for])
	ok("хост: без клиента кнопка не стартует", Tr.shown(v.request_launch(me)).begins_with("На борту 1 из 2"))
	share_put("rocket_door", v.rocket.door_pos())
	Game.star_song.load_state(SONG, false)
	Game.star_echo.share()
	# Героя клиента ставит хост (поправка владельцу) — к дверце котолёта.
	ok("хост: клиент у дверцы", await teleport_proxy(hero_of(0), v.rocket.door_pos() + Vector2(0.0, 4.0), 6.0))
	await barrier("rocket")
	ok("хост: клиент сел — на борту 2 из 2", await wait_until(func() -> bool: return v.aboard_n == 2, 6.0),
			"%d/%d" % [v.aboard_n, v.alive_n])
	await barrier("aboard")
	ok("хост: кнопка — отсчёт", v.request_launch(me) == "" and v.countdown > 0.0)
	v.countdown = 1.0   # короче для теста
	var home: int = World.world_seed
	ok("хост: прилетели в «Снег»", await wait_until(func() -> bool: return v.biome == Biomes.SNOW, 8.0))
	ok("хост: сид «Снега»", World.world_seed == Biomes.world_seed(home, Biomes.SNOW))
	ok("хост: клиент снова в рассылке мира (снимок)", await wait_until(func() -> bool:
		return Game.net_world.synced.size() == clients, 10.0), str(Game.net_world.synced))
	share_put("snow_seed", World.world_seed)
	await barrier("landed", -1, 40.0)
	# Дельты после перелёта: блок у котолёта.
	var c: Vector2i = v.rocket_cell + Vector2i(4, -1)
	World.set_tile(c.x, c.y, IDs.T.STONE)
	share_put("tile", c)
	await barrier("tile")
	# Письмо края: семёрка и таблички мастерских у клиента — те же.
	share_put("seven", _seven())
	await barrier("seven")
	me._read_terminal(World.terminals[0])
	ok("хост: терминал «Снега» отдал кусочек письма", Tech.letter_parts(0) == 1, str(Tech.read_chapters))
	await barrier("letter")
	await barrier("done")
	await wait_exit([0], 15.0)   # клиент ушёл — перелёт обратно ему уже не шлётся
	# Хост живёт дальше для следующих сценариев: обратно в Мурград того же сида, без
	# склада и котолёта, и котолёт — с нуля (иначе карточки и мир у других сценариев чужие).
	ok("хост: обратно в Мурград", v.travel(Biomes.MEADOW) and World.world_seed == home)
	for mc in [spot, spot + Vector2i(1, 0)]:
		var m = World.machines.get(mc)
		if m != null and is_instance_valid(m):
			m.dismantle()
	v.reset()
	Game.time_of_day = 0.3
	for b in Biomes.ORDER:
		Save.remove(v.park_slot(b))
	Save.remove(v.main_slot())
	Tech.reset()
	Game.star_song.load_state({}, false)
	share_clear(["logs", "own", "stones", "rocket_door", "snow_seed", "tile", "seven"])
	finish()


## Семёрка дома и таблички мастерских края — одной строкой.
func _seven() -> String:
	var out: PackedStringArray = PackedStringArray([String(Lore.impostor["full"])])
	for cat in Lore.crew:
		out.append(String(cat["full"]))
	for rc in World.ruin_caches:
		out.append(String(rc["sign"].title))
	return ", ".join(out)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var v: Voyage = Game.voyage
	player.invuln = 1.0e9
	await barrier("cargo")
	var logs: int = int(share_get("logs"))
	ok("c%d: в рюкзаке груз — кнопка склада «Сложить груз»" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.LOG) == logs + SPARE and v.can_put_cargo(), 6.0),
			"%d · %s" % [player.inv.count_of(IDs.I.LOG), str(v.cargo_need)])
	UI.storage.open(player)
	UI.storage.build()
	ok("c%d: одно нажатие — брёвна на складе, лишние остались" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.LOG) == SPARE and int(v.cargo_have.get(IDs.I.LOG, 0)) == logs, 6.0),
			"%d · %s" % [player.inv.count_of(IDs.I.LOG), str(v.cargo_have)])
	ok("c%d: хост ответил уведомлением" % i, await wait_until(func() -> bool:
		return note_has("Сложено на склад: "), 4.0))
	UI.storage.close()
	await barrier("cargo_put")
	await barrier("own_chest")
	var own: Vector2i = share_get("own")
	var stones: int = int(share_get("stones"))
	ok("c%d: свой сундук виден" % i, await wait_until(func() -> bool:
		var seen := World.machines.get(own) as Chest
		return seen != null and v.cargo_source(seen, player), 6.0), str(own))
	player._open_chest(World.machines.get(own))
	ok("c%d: содержимое пришло — в окне кнопка «Груз на склад»" % i, await wait_until(func() -> bool:
		UI.panel._cargo_sync()
		return UI.panel._cargo_rect().has_area() and UI.panel._cargo_list().begins_with("Камень ×%d" % stones), 6.0),
			UI.panel._cargo_list())
	UI.panel.send_cargo()
	ok("c%d: одно нажатие — камень на складе" % i, await wait_until(func() -> bool:
		return int(v.cargo_have.get(IDs.I.STONE, 0)) == int(v.cargo_need[IDs.I.STONE]), 6.0), str(v.cargo_have))
	UI.panel.close()
	await barrier("own_sent")
	await barrier("rocket")
	var marks: int = player.inv.count_of(MARK_ITEM)
	ok("c%d: котолёт стоит и у клиента (ROCKET)" % i, await wait_until(func() -> bool:
		return v.rocket_cell.x >= 0 and v.rocket != null, 5.0))
	ok("c%d: на борту 1 из 2" % i, v.aboard_n == 1 and v.alive_n == 2, "%d/%d" % [v.aboard_n, v.alive_n])
	# Красная кнопка у клиента — командой хосту. Ответ «ждём…» хост шлёт уведомлением герою:
	# строка с подстановкой (Tr.pack) едет с шаблоном и в строку ответа команды не влезла бы.
	v.request_launch(player)
	ok("c%d: ответ кнопки — уведомлением «На борту 1 из 2…»" % i, await wait_until(func() -> bool:
		return note_has("На борту 1 из 2 — ждём: "), 4.0))
	await wait(0.3)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	ok("c%d: E у дверцы — в кабине" % i, await wait_until(func() -> bool: return player.house is Rocket, 3.0))
	ok("c%d: имена за озером — и у клиента" % i, await wait_until(func() -> bool:
		return Game.star_song.words.size() == 2, 5.0), str(Game.star_song.save_state()))
	Game.star_song.dream = 3   # Гость к этому котику уже приходил
	await barrier("aboard")
	ok("c%d: отсчёт виден" % i, await wait_until(func() -> bool:
		return v.countdown >= 0.0 or v.flight >= 0.0, 5.0))
	ok("c%d: полёт виден" % i, await wait_until(func() -> bool: return v.flight >= 0.0, 6.0))
	ok("c%d: мир «Снега» (TRAVEL)" % i, await wait_until(func() -> bool:
		return World.biome == Biomes.SNOW and v.biome == Biomes.SNOW, 10.0))
	ok("c%d: снимок нового мира получен" % i, await wait_until(func() -> bool:
		return not v._await_snapshot, 12.0))
	ok("c%d: роща и названные вещи прилетели следом, а сон про Гостя не повторится" % i, Game.star_song.color == 4
			and Game.star_song.words.size() == 2 and Game.star_song.dream == 3 and Game.star_echo.grove_color().a > 0.0,
			"%s, сон %d" % [str(Game.star_song.save_state()), Game.star_song.dream])
	var snow_seed = share_get("snow_seed")
	ok("c%d: сид тот же, что у хоста" % i, await wait_until(func() -> bool:
		snow_seed = share_get("snow_seed")
		return snow_seed != null and World.world_seed == int(snow_seed), 8.0), "%d / %s" % [World.world_seed, str(snow_seed)])
	ok("c%d: котолёт в новом мире" % i, v.rocket_cell.x >= 0 and v.rocket != null)
	ok("c%d: герой у дверцы котолёта" % i, v.rocket != null
			and player.global_position.distance_to(v.rocket.door_pos()) < 60.0,
			"%.0f px" % (player.global_position.distance_to(v.rocket.door_pos()) if v.rocket != null else -1.0))
	ok("c%d: рюкзак на месте" % i, player.inv.count_of(MARK_ITEM) == marks, "%d" % player.inv.count_of(MARK_ITEM))
	ok("c%d: посадка" % i, await wait_until(func() -> bool: return v.flight < 0.0, 8.0))
	# Хост переставил прокси к дверце сам: первый пакет клиента в новом мире — не «скачок»,
	# и поправка не возвращает героя в координаты старого мира.
	await wait(1.5)
	ok("c%d: и через 1,5 с после посадки — у дверцы" % i, v.rocket != null
			and player.global_position.distance_to(v.rocket.door_pos()) < 60.0,
			"%.0f px" % (player.global_position.distance_to(v.rocket.door_pos()) if v.rocket != null else -1.0))
	await barrier("landed", -1, 40.0)
	await barrier("tile")
	var c = share_get("tile")
	ok("c%d: дельты мира идут после перелёта" % i, c is Vector2i and await wait_until(func() -> bool:
		return World.get_tile_v(c) == IDs.T.STONE, 5.0))
	await barrier("seven")
	ok("c%d: Первая семёрка и таблички края — те же, что у хоста" % i, String(share_get("seven")) == _seven(),
			"%s / %s" % [str(share_get("seven")), _seven()])
	await barrier("letter")
	ok("c%d: кусочек письма пришёл всей команде" % i, await wait_until(func() -> bool:
		return Tech.letter_parts(0) == 1, 5.0), str(Tech.read_chapters))
	ok("c%d: листок с ним на экране" % i, await wait_until(_paper_shown, 3.0))
	await barrier("done")
	finish()


## Виден ли листок с кусочком письма (LetterMarks).
func _paper_shown() -> bool:
	for n in get_tree().current_scene.get_children():
		if n is LetterMarks:
			return n.paper.visible and n.paper.text == Lore.letter_part(0, 0)
	return false
