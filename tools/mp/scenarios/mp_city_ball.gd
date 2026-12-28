extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_city_ball: котик-мячик по сети (городское зелье, docs/adr/0029-cauldron.md § 18).
##
## Срок мячика считает хост: владельцу «ты мячик» приходит байтом формы пакета OWN, остальным —
## байтом формы строки игрока в STATE. Отскоки свой герой считает сам, как и шаги. Пинок друга
## считает хост: своему герою — сразу, герою клиента — событием удара без оглушения (HIT).
##
##  * клиент пьёт городское зелье: у хоста зелье ушло, прокси — мячик, в строке состояния и в
##    OWN байт формы «мячик»; клиент — мячик, ему сказано; скачет сам — хост позицию не
##    поправляет, отскоки мячика клиента слышны и у хоста;
##  * хост взмахивает лапой по мячику-клиенту: у хоста пинок засчитан; у клиента мячик полетел
##    от хоста — без вспышки и оглушения;
##  * хост сам становится мячиком: клиент видит мячиком его марионетку и взмахом лапы пинает
##    её — у хоста его герой улетел от героя клиента, пинок засчитан взмаху клиента.

const WAIT: float = 8.0
const LONG: float = 40.0
const BARS: Array[String] = ["placed", "drunk", "rest", "kicked", "host_ball", "host_kicked", "done"]
## Ровная каменная дорожка под открытым небом: столько клеток влево и вправо от героя клиента.
const LANE_LEFT: int = 22
const LANE_RIGHT: int = 40


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Где начать дорожку: в стороне от лагеря и так, чтобы на ней не было домиков Мурграда — у
## двери E зовёт в гости, а мячику нужен простор, — и воды: на сиде 1618033 туда натекло озеро, а в
## воде мячик не скачет.
func _lane_start() -> int:
	for dx in [-110, 40, -200, 130, -160, 90, 180]:
		var bx: int = World.beacon_cell.x + int(dx)
		if bx - LANE_LEFT < 4 or bx + LANE_RIGHT > World.W - 4:
			continue
		var clear: bool = _dry(bx)
		for h in World.village_houses:
			var hx: float = (h as VillageHouse).door_pos().x / float(World.TILE)
			if hx > float(bx - LANE_LEFT - 6) and hx < float(bx + LANE_RIGHT + 6):
				clear = false
				break
		if clear:
			return bx
	return World.beacon_cell.x - 110


## Рядом с будущей дорожкой нет воды, которая натекла бы на неё.
func _dry(bx: int) -> bool:
	var ground: int = World.surface[bx]
	for x in range(maxi(0, bx - LANE_LEFT - 4), mini(World.W, bx + LANE_RIGHT + 5)):
		for y in range(ground - 12, ground + 2):
			if World.get_tile(x, y) == IDs.T.WATER:
				return false
	return true


## Лапа своего героя пустая: взмах — удар, а не постройка.
func _empty_hand() -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		finish()
		return
	var bx: int = _lane_start()
	var ground: int = World.surface[bx]
	for x in range(bx - LANE_LEFT, bx + LANE_RIGHT):
		for y in range(ground - 12, ground):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, ground, IDs.T.STONE)
	var stand: Vector2 = Vector2(float(bx * World.TILE) + 8.0, float(ground * World.TILE) - 11.0)
	var host_at: Vector2 = Vector2(stand.x - float(3 * World.TILE), stand.y)
	player.global_position = host_at
	player.vel = Vector2.ZERO
	player.invuln = 1.0e9
	_empty_hand()
	await wait(0.8)
	ok("герой клиента на дорожке, в трёх клетках от хоста", await teleport_proxy(p0, stand, 6.0))
	while p0.inv.count_of(IDs.I.CITY_POTION) > 0:
		p0.inv.remove_id(IDs.I.CITY_POTION, 1)
	p0.inv.add(IDs.I.CITY_POTION, 1)
	p0.hp = p0.max_hp()
	p0.invuln = 1.0e9
	await barrier("placed")

	# --- 1. Клиент пьёт зелье и скачет.
	var corr0: int = int(np()._st[p0.peer_id]["corr_n"])
	await barrier("drunk", -1, LONG)
	ok("хост: клиент выпил городское зелье — у его героя оно ушло, прокси — мячик",
			p0.is_ball() and p0.inv.count_of(IDs.I.CITY_POTION) == 0 and p0.ball_turns == 1,
			"мячик %s, зелий %d" % [p0.is_ball(), p0.inv.count_of(IDs.I.CITY_POTION)])
	ok("хост: в строке состояния героя клиента и в его пакете OWN стоит байт формы «мячик»",
			int(p0.net_state_row(0)["form"]) == Player.FORM_BALL and int(p0.net_own(0, 0, false)["form"]) == Player.FORM_BALL)
	ok("хост: отскоки мячика клиента слышны и здесь — по скорости из пакетов ввода", p0.ball_echoes >= 1,
			"отскоков %d" % p0.ball_echoes)
	await barrier("rest", -1, LONG)
	ok("хост: мячик клиента скакал и лёг — ни одной поправки позиции", int(np()._st[p0.peer_id]["corr_n"]) == corr0,
			"поправок %d" % (int(np()._st[p0.peer_id]["corr_n"]) - corr0))

	# --- 2. Хост пинает мячик-клиента.
	var x0: float = p0.global_position.x
	aim(p0.global_position + Vector2(0.0, -4.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("хост: взмах лапой по мячику-клиенту — пинок засчитан", p0.ball_kicks == 1 and player.ball_kicks_given == 1,
			"пинков %d, взмахов %d" % [p0.ball_kicks, player.ball_kicks_given])
	await barrier("kicked", -1, LONG)
	ok("хост: мячик клиента улетел вправо — от хоста", p0.global_position.x > x0 + 48.0,
			"%.0f → %.0f" % [x0, p0.global_position.x])

	# --- 3. Хост сам мячик, клиент — снова котик рядом.
	p0.ball_t = 0.05
	ok("хост: срок мячика клиента вышел — прокси снова котик", await wait_until(func() -> bool: return not p0.is_ball(), WAIT))
	ok("хост: герой клиента снова в трёх клетках", await teleport_proxy(p0, stand, 6.0))
	player.global_position = host_at
	player.vel = Vector2.ZERO
	player.ball_begin()
	hold(KEY_S)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.4)
	var hx: float = player.global_position.x
	await barrier("host_ball", -1, LONG)
	await barrier("host_kicked", -1, LONG)
	ok("хост: герой клиента взмахнул лапой по мячику-хосту — пинок засчитан", player.ball_kicks == 1
			and p0.ball_kicks_given == 1 and player.ball_flights == 1,
			"пинков %d, взмахов клиента %d" % [player.ball_kicks, p0.ball_kicks_given])
	ok("хост: мячик-хост улетел влево — от героя клиента", player.global_position.x < hx - 48.0,
			"%.0f → %.0f" % [hx, player.global_position.x])
	release(KEY_S)
	player.ball_reset()
	await barrier("done")
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("placed")
	ok("c%d: городское зелье от хоста — в хотбаре" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.CITY_POTION) == 1, WAIT))
	var slot: int = slot_of(IDs.I.CITY_POTION)
	if slot < 0 or slot >= player.inv.hotbar_size:
		ok("c%d: зелье лежит в хотбаре" % i, false, "ячейка %d" % slot)
		await _skip(BARS.slice(1))
		finish()
		return

	# --- 1. Выпить и скакать.
	player.inv.selected = slot
	UI.hud.clear_notes()
	await wait(0.3)
	aim(player.global_position + Vector2(-120.0, -60.0))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c%d: выпил — хост сделал героя мячиком, зелье потрачено" % i, await wait_until(func() -> bool:
		return player.is_ball() and player.inv.count_of(IDs.I.CITY_POTION) == 0, WAIT),
			"мячик %s, зелий %d" % [player.is_ball(), player.inv.count_of(IDs.I.CITY_POTION)])
	ok("c%d: ему сказано, что он мячик" % i, await wait_until(func() -> bool: return note_has("Ты мячик"), WAIT), _notes())
	var b0: int = player.ball_bounces
	var epoch0: int = player.net_epoch
	await wait(2.0)
	ok("c%d: мячик скачет сам — отскоки считает клиент, хост его не вернул" % i, player.ball_bounces >= b0 + 2
			and player.net_epoch == epoch0, "отскоков %d" % (player.ball_bounces - b0))
	await barrier("drunk", -1, LONG)
	hold(KEY_S)
	ok("c%d: S — мячик лёг на дорожку" % i, await wait_until(func() -> bool: return player.on_ground, 3.0))
	await wait(0.6)
	var x0: float = player.global_position.x
	await barrier("rest", -1, LONG)

	# --- 2. Хост пинает.
	var flew: bool = await wait_until(func() -> bool: return player.ball_flights == 1, WAIT)
	var flash: float = player._hit_flash
	var stun: float = player._stun
	await wait(1.2)
	ok("c%d: хост пнул — мячик полетел вправо, от хоста; без вспышки и оглушения" % i, flew and flash <= 0.0
			and stun <= 0.0 and player.global_position.x > x0 + 48.0,
			"полёт %s, %.0f → %.0f, вспышка %.2f" % [flew, x0, player.global_position.x, flash])
	await barrier("kicked", -1, LONG)
	release(KEY_S)

	# --- 3. Хост — мячик: клиент видит и пинает его марионетку.
	await barrier("host_ball", -1, LONG)
	var host_hero: Player = np().heroes.get(1) as Player
	ok("c%d: марионетка хоста — мячик" % i, host_hero != null and await wait_until(func() -> bool:
		return host_hero.is_ball(), WAIT))
	ok("c%d: сам снова котик — лапы работают" % i, await wait_until(func() -> bool: return not player.is_ball(), WAIT))
	if host_hero == null:
		await _skip(BARS.slice(5))
		finish()
		return
	_empty_hand()
	await wait(0.5)
	var hx: float = host_hero.global_position.x
	aim(host_hero.global_position)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("c%d: взмах лапой по мячику-хосту — марионетка улетела влево" % i, await wait_until(func() -> bool:
		return host_hero.global_position.x < hx - 48.0, WAIT), "%.0f → %.0f" % [hx, host_hero.global_position.x])
	await barrier("host_kicked", -1, LONG)
	await barrier("done")
	finish()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
