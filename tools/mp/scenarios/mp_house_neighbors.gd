extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_house_neighbors (#1037): двое в соседних домах Города котиков.
##
## Герой в гостях ходит по карте дома поверх мира. Карта шире дома, а дома Города стоят стена
## к стене: карты соседей накрывают друг друга на две-шесть клеток. Дом чужого героя — тот, в
## который он вошёл, а не тот, чья дверь сейчас ближе.
##
## Хост поднимает мир Города, входит в дом А и встаёт у стены соседа — и только потом пускает
## клиента. Проверки:
##  * клиент вошёл в мир, когда хост уже был в гостях (#1044): входа он не застал, а по месту
##    угадался бы дом Б — дом хоста ему называет строка STATE (байт дома), это А;
##  * клиент входит в соседний дом Б и идёт к общей стене — туда, где карты накрывают друг
##    друга, ближе к двери А, чем к своей;
##  * хост: герой клиента — в доме Б, в комнате хоста его не видно;
##  * клиент: герой хоста — в доме А, в комнате клиента его не видно;
##  * клиент выбрасывает камень — он ложится за дверь дома Б, а не А;
##  * клиент выходит и входит в дом А — теперь оба видят друг друга.

const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "apart", "seen", "dropped", "moved", "together", "done"]
## Герой встаёт на столько px от стены карты: клетка стены и полшага.
const WALL_GAP: float = 16.0 + 9.0


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


## Шагом до x: скачок по карте дома хост принял бы за подделку и вернул бы к двери. С разбега котик
## проскакивает пикселей на восемь — возвращаемся шагом: E у двери достаётся тому, кто ближе, а в банке
## (дом Б на сиде 777) у самой двери стоит вещь.
func _walk_to(x: float) -> bool:
	var came: bool = false
	for turn in 4:
		var key: int = KEY_D if x > player.global_position.x else KEY_A
		hold(key)
		came = await wait_until(func() -> bool: return absf(player.global_position.x - x) < 4.0, 8.0)
		release(key)
		await wait(0.4)
		if not came or absf(player.global_position.x - x) < 5.0:
			break
	return came


## Края карты дома h по x в мире. Хост карту чужого дома не строит — считаем без неё.
func _span(h: VillageHouse) -> Vector2:
	return HouseInterior.span_x(h)


## Пара соседних домов [левый, правый] с самым широким перекрытием карт, у которой место
## клиента у стены (в доме справа) ближе к двери левого дома, чем к своей, а место хоста у стены
## (в доме слева) — ближе к двери правого: по месту оба дома угадывались бы не те. [] — такой нет.
func _pair() -> Array:
	var best: Array = []
	var best_w: float = 0.0
	for a in World.village_houses:
		for b in World.village_houses:
			if not is_instance_valid(a) or not is_instance_valid(b) or a == b:
				continue
			var ha: VillageHouse = a
			var hb: VillageHouse = b
			if hb.door_pos().x <= ha.door_pos().x or absf(hb.door_pos().y - ha.door_pos().y) > 1.0:
				continue
			var over: float = _span(ha).y - _span(hb).x
			var guest_x: float = _span(hb).x + WALL_GAP
			var nearer_a: bool = absf(guest_x - ha.door_pos().x) + 8.0 < absf(guest_x - hb.door_pos().x)
			var host_x: float = _span(ha).y - WALL_GAP
			var nearer_b: bool = absf(host_x - hb.door_pos().x) + 8.0 < absf(host_x - ha.door_pos().x)
			if over > best_w and nearer_a and nearer_b and guest_x + 8.0 < _span(ha).y:
				best_w = over
				best = [ha, hb]
	return best


func _stones() -> Array:
	var out: Array = []
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if is_instance_valid(e) and not e.is_queued_for_deletion() and int(e.item_id) == IDs.I.STONE and e.bag.is_empty():
			out.append(e)
	return out


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.CITY, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	var pair: Array = _pair()
	if pair.is_empty():
		launch([0])
		ok("хост + клиент вошли", await wait_players(2, 45.0))
		await barrier("in")
		ok("пара соседних домов с накрывающими друг друга картами есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	var a: VillageHouse = pair[0]
	var b: VillageHouse = pair[1]
	var over: float = _span(a).y - _span(b).x
	print("  [соседи] дом А «%s» дверь %s, дом Б «%s» дверь %s; карты накрывают друг друга на %.0f px" % [a.trade(),
			str(a.door_pos()), b.trade(), str(b.door_pos()), over])
	ok("у соседних домов карты накрывают друг друга не меньше чем на две клетки", over >= 2.0 * HouseInterior.C, "%.0f px" % over)
	player.invuln = 1.0e9

	# --- 0. Хост — в доме А у правой стены ещё до того, как клиент вошёл в мир (#1044).
	player.global_position = a.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	await _press_e()
	ok("хост: E у двери — в доме А", player.house == a and a.interior != null)
	ok("хост: дошёл до стены со стороны соседа", await _walk_to(_span(a).y - WALL_GAP))
	share_put("plan", {"a": World.village_houses.find(a), "b": World.village_houses.find(b)})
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
	p0.invuln = 1.0e9
	p0.inv.remove_id(IDs.I.STONE, p0.inv.count_of(IDs.I.STONE))
	p0.inv.add(IDs.I.STONE, 2)
	for e in _stones():
		e.queue_free()
	ok("клиент у двери дома Б", await teleport_proxy(p0, b.door_pos() + Vector2(0.0, 5.0), 6.0))
	await barrier("plan")

	# --- 1. Клиент идёт в дом Б, к левой стене; хост уже стоит у правой стены дома А.
	await barrier("apart", -1, 60.0)
	await wait(0.5)
	var at: Vector2 = p0.global_position
	ok("хост: герой клиента в гостях, стоит на карте дома хоста и ближе к двери А, чем к своей", p0.net_inside
			and a.interior != null and a.interior.covers(at) and at.distance_to(a.door_pos()) < at.distance_to(b.door_pos()),
			"место %s, до двери А %.0f, до двери Б %.0f" % [str(at), at.distance_to(a.door_pos()), at.distance_to(b.door_pos())])
	ok("хост: дом героя клиента — Б, в который он вошёл", p0.guest_house() == b,
			"дом «%s» у двери %s" % [(p0.guest_house() as VillageHouse).trade() if p0.guest_house() is VillageHouse else "?",
			str(p0.guest_house().door_pos()) if p0.guest_house() != null else "нет"])
	ok("хост: соседа сквозь стену не видно", not p0.visible)
	await barrier("seen", -1, 40.0)

	# --- 2. Клиент выбрасывает камень: за дверь своего дома.
	await barrier("dropped", -1, 40.0)
	var lies: bool = await wait_until(func() -> bool: return _stones().size() == 1, WAIT)
	var spot: Vector2 = (_stones()[0] as ItemEntity).global_position if lies else Vector2.ZERO
	ok("хост: камень клиента лёг за дверь дома Б, а не дома А", lies and absf(spot.x - b.door_pos().x) < 12.0
			and absf(spot.x - a.door_pos().x) > 24.0, "камень %s, дверь Б %s, дверь А %s" % [str(spot), str(b.door_pos()), str(a.door_pos())])

	# --- 3. Клиент переходит в дом А: теперь они в одной комнате.
	await barrier("moved", -1, 60.0)
	ok("хост: герой клиента теперь в доме А — его видно", await wait_until(func() -> bool:
		return p0.net_inside and p0.guest_house() == a and p0.visible, WAIT),
			"в гостях %s, виден %s" % [str(p0.net_inside), str(p0.visible)])
	await barrier("together", -1, 40.0)
	await barrier("done", -1, 40.0)
	await wait_exit([0], 20.0)
	player._leave_house()
	await _home(seed0)


## Вернуть хосту обычный мир: следующий сценарий в этом процессе ждёт Мурград.
func _home(seed0: int) -> void:
	share_clear(["plan"])
	Net.session["biome"] = Biomes.MEADOW
	Game.time_of_day = 0.3
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — Город котиков" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.CITY, World.biome)
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or int(plan.get("a", -1)) < 0 or int(plan.get("b", -1)) < 0:
		ok("c%d: план получен" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var a: VillageHouse = World.village_houses[int(plan["a"])]
	var b: VillageHouse = World.village_houses[int(plan["b"])]
	var host: Player = np().heroes.get(1) as Player

	# --- 0. Клиент вошёл в мир, когда хост уже стоял в доме А у стены соседа (#1044): входа не
	# застал, а по месту угадался бы дом Б. Дом хоста называет строка STATE.
	var named: bool = await wait_until(func() -> bool:
		return host != null and host.net_inside and host.guest_house() == a, WAIT)
	var at0: Vector2 = host.global_position if host != null else Vector2.ZERO
	ok("c%d: вошёл в мир, когда хост уже был в гостях: его дом — А, как назвал хост, хотя по месту угадался бы Б" % i,
			named and World.house_around(at0) == b and not host.visible,
			"дом хоста %s, по месту %s, место %s" % [str(World.village_houses.find(host.guest_house())) if host != null else "?",
			str(World.village_houses.find(World.house_around(at0))), str(at0)])

	# --- 1. В дом Б, к левой стене — туда, где лежит и карта дома А.
	await wait(0.3)
	await _press_e()
	ok("c%d: E у двери — в доме Б" % i, await wait_until(func() -> bool: return player.house == b and b.interior != null, WAIT))
	ok("c%d: дошёл до стены со стороны соседа" % i, await _walk_to(_span(b).x + WALL_GAP))
	await barrier("apart", -1, 60.0)
	await wait(0.5)
	var at: Vector2 = host.global_position if host != null else Vector2.ZERO
	ok("c%d: герой хоста в гостях и стоит на карте дома клиента" % i, host != null and host.net_inside and b.interior != null
			and b.interior.covers(at), "место %s" % str(at))
	ok("c%d: дом героя хоста — А, в который он вошёл" % i, host != null and host.guest_house() == a)
	ok("c%d: соседа сквозь стену не видно" % i, host != null and not host.visible)
	await barrier("seen", -1, 40.0)

	# --- 2. Камень — за дверь.
	var panel: InventoryPanel = UI.panel
	if not panel.visible:
		UI.toggle_inventory()
		await wait(0.2)
	var slot: int = -1
	for k in player.inv.size:
		if not player.inv.slots[k].is_empty() and player.inv.slots[k].id == IDs.I.STONE:
			slot = k
			break
	var asked: int = panel.drop_slot("inv", slot, 1) if slot >= 0 else 0
	await wait_until(func() -> bool: return InvOps.pending_count() == 0, WAIT)
	var gone: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.STONE) == 1, WAIT)
	panel.close()
	ok("c%d: камень выброшен в гостях — «за дверь»" % i, asked == 1 and gone
			and UI.panel.last_feedback == InvOps.drop_text(IDs.I.STONE, 1, true), "«%s»" % UI.panel.last_feedback)
	await barrier("dropped", -1, 40.0)

	# --- 3. Выйти, пройти по улице к двери А и войти: одна комната.
	ok("c%d: вернулся к двери дома Б" % i, await _walk_to(b.interior.door_spawn().x))
	await _press_e()
	ok("c%d: E у двери — на улице" % i, await wait_until(func() -> bool: return player.house == null, WAIT))
	ok("c%d: дошёл по улице до двери дома А" % i, await _walk_to(a.door_pos().x))
	await _press_e()
	ok("c%d: E у двери — в доме А" % i, await wait_until(func() -> bool: return player.house == a and a.interior != null, WAIT))
	await barrier("moved", -1, 60.0)
	ok("c%d: герой хоста в той же комнате — его видно" % i, await wait_until(func() -> bool:
		return host != null and host.net_inside and host.guest_house() == a and host.visible, WAIT))
	await barrier("together", -1, 40.0)
	clear_input()
	await barrier("done", -1, 40.0)
	finish()
