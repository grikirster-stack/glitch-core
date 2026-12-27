extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_toy_ball: мячик по сети (ToyBall, docs/adr/0022-toy-ball.md).
##
## Мячик один на всех: физику, касания и счёт ведёт хост, клиент видит марионетку — строку
## звёздочки Msg.MOBS с флагом «мячик». Бросает, пинает и забирает клиент обычным вводом:
## его прокси у хоста делает то же, что свой герой.
##
##  * клиент бросает мячик правой кнопкой мыши: у хоста он в мире и скачет, из рюкзака героя
##    клиента ушёл; клиент видит марионетку, она останавливается там же, где мячик хоста;
##  * клиент набегает на мячик — пинок считает хост, марионетка у клиента сдвигается;
##  * хост бьёт по мячику — клиент видит, куда тот улетел;
##  * клиент забирает мячик клавишей E: мячик в его рюкзаке, в мире его нет ни у кого;
##  * мячик твоего цвета (#1047): у героя клиента нашивка — брошенный им мячик у хоста её
##    цветов, и марионетка у клиента тех же цветов (байт цветов в строке Msg.MOBS).

const WAIT: float = 8.0
const BARS: Array[String] = ["placed", "thrown", "rest", "kicked", "back", "picked", "done"]
## Ровная дорожка под открытым небом: столько клеток влево и вправо от героя клиента.
const LANE_LEFT: int = 6
const LANE_RIGHT: int = 70


## Нашивка героя клиента: голубого вышито больше, оранжевого меньше. ДНК у хоста — с нашивки
## из списка игроков (NetPlayers.dna_of); в сценарии её ставим прокси прямо.
static func _patch() -> PackedByteArray:
	var cells: PackedByteArray = PackedByteArray()
	cells.resize(Atelier.CELLS)
	for k in 5:
		cells[k] = 10
	for k in 2:
		cells[20 + k] = 5
	return cells


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _balls() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			out.append(n)
	return out


func _ball() -> ToyBall:
	var all: Array = _balls()
	return all[0] if not all.is_empty() else null


## Где начать дорожку: в стороне от лагеря и так, чтобы на ней не было домиков Мурграда —
## у двери E зовёт в гости, а не к мячику, — и воды: озеро затекло бы на дорожку, и мячик плавал бы, а не
## катился (сид 5150).
func _lane_start() -> int:
	for dx in [-110, 40, -200, 130, -150, 85, 180, -240]:
		var bx: int = World.beacon_cell.x + int(dx)
		if bx - LANE_LEFT < 4 or bx + LANE_RIGHT > World.W - 4:
			continue
		var clear: bool = not _wet(bx)
		for h in World.village_houses:
			var hx: float = (h as VillageHouse).door_pos().x / float(World.TILE)
			if hx > float(bx - LANE_LEFT - 6) and hx < float(bx + LANE_RIGHT + 6):
				clear = false
				break
		if clear:
			return bx
	return World.beacon_cell.x - 110


func _wet(bx: int) -> bool:
	var ground: int = World.surface[bx]
	for x in range(bx - LANE_LEFT - 4, bx + LANE_RIGHT + 4):
		for y in range(ground - 10, ground + 1):
			if World.get_tile(x, y) == IDs.T.WATER:
				return true
	return false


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
	# Ровная каменная дорожка: мячику есть где катиться, герою — где бежать.
	var bx: int = _lane_start()
	var ground: int = World.surface[bx]
	for x in range(bx - LANE_LEFT, bx + LANE_RIGHT):
		for y in range(ground - 9, ground):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, ground, IDs.T.STONE)
	var stand: Vector2 = Vector2(float(bx * World.TILE) + 8.0, float(ground * World.TILE) - 11.0)
	player.global_position = Vector2(stand.x - float(4 * World.TILE), stand.y)
	player.vel = Vector2.ZERO
	await wait(0.8)
	ok("герой клиента на дорожке", await teleport_proxy(p0, stand, 6.0))
	while p0.inv.count_of(IDs.I.BALL) > 0:
		p0.inv.remove_id(IDs.I.BALL, 1)
	p0.inv.add(IDs.I.BALL, 1)
	p0.dna = Dna.from_patch(_patch())
	await barrier("placed")

	# --- 1. Клиент бросает.
	await barrier("thrown", -1, 40.0)
	var thrown: bool = await wait_until(func() -> bool: return _balls().size() == 1, WAIT)
	var ball: ToyBall = _ball()
	ok("хост: клиент бросил — мячик в мире, из рюкзака его героя ушёл", thrown and ball != null and not ball.net_puppet
			and p0.inv.count_of(IDs.I.BALL) == 0 and p0.balls_thrown == 1, "мячиков %d, бросков %d" % [_balls().size(), p0.balls_thrown])
	if ball == null:
		await _skip(BARS.slice(2))
		finish()
		return
	ok("хост: мячик клиента — цветов его нашивки: голубой с оранжевым боком", ball.paint == 10 | (5 << 4)
			and ball.paint == ToyBall.paint_of(p0.dna), "цвета %d" % ball.paint)
	ok("хост: мячик остановился на дорожке", await wait_until(func() -> bool: return ball.grounded and ball.vel.length() < 2.0, 10.0),
			str(ball.global_position))
	await wait(0.4)
	share_put("rest", ball.global_position)
	await barrier("rest")

	# --- 2. Клиент набегает на мячик.
	var x0: float = ball.global_position.x
	var touches0: int = ball.touches
	await barrier("kicked", -1, 40.0)
	ok("хост: герой клиента набежал — мячик пнут и укатился дальше", ball.touches > touches0 and ball.global_position.x > x0 + 24.0
			and ball.last_toucher == p0, "касаний %d, мячик %.0f → %.0f" % [ball.touches - touches0, x0, ball.global_position.x])

	# --- 3. Хост бьёт по мячику — дальше по дорожке, от героя клиента.
	await wait_until(func() -> bool: return ball.grounded and ball.vel.length() < 2.0, 10.0)
	var x1: float = ball.global_position.x
	ball.kick(player, Vector2(1.0, -0.4))
	await wait_until(func() -> bool: return ball.grounded and ball.vel.length() < 2.0 and ball.global_position.x > x1 + 40.0, 10.0)
	await wait(0.4)
	share_put("back", ball.global_position)
	ok("хост: ударил по мячику — тот улетел дальше", ball.global_position.x > x1 + 40.0 and ball.last_toucher == player,
			"мячик %.0f → %.0f" % [x1, ball.global_position.x])
	await barrier("back")

	# --- 4. Клиент забирает мячик.
	await barrier("picked", -1, 60.0)
	ok("хост: клиент забрал мячик клавишей E — он в рюкзаке его героя, в мире его нет", await wait_until(func() -> bool:
		return p0.inv.count_of(IDs.I.BALL) == 1 and _balls().is_empty(), WAIT),
			"в рюкзаке %d, мячиков %d" % [p0.inv.count_of(IDs.I.BALL), _balls().size()])
	await barrier("done")
	share_clear(["rest", "back"])
	for b in _balls():
		(b as Node).queue_free()
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("placed")
	ok("c%d: мячик от хоста — в рюкзаке" % i, await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BALL) == 1, WAIT))
	var slot: int = slot_of(IDs.I.BALL)
	if slot < 0 or slot >= player.inv.hotbar_size:
		ok("c%d: мячик лежит в хотбаре" % i, false, "ячейка %d" % slot)
		await _skip(BARS.slice(1))
		finish()
		return

	# --- 1. Бросок.
	player.inv.selected = slot
	await wait(0.3)
	aim(player.global_position + Vector2(120.0, -60.0))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c%d: бросил — мячик виден в мире, в рюкзаке его нет" % i, await wait_until(func() -> bool:
		return _balls().size() == 1 and player.inv.count_of(IDs.I.BALL) == 0, WAIT),
			"мячиков %d, в рюкзаке %d" % [_balls().size(), player.inv.count_of(IDs.I.BALL)])
	await barrier("thrown", -1, 40.0)
	var ball: ToyBall = _ball()
	if ball == null:
		await _skip(BARS.slice(2))
		finish()
		return
	ok("c%d: у клиента мячик — марионетка: считает его хост" % i, ball.net_puppet)
	ok("c%d: марионетка мячика — цветов нашивки бросившего, как у хоста" % i, await wait_until(func() -> bool:
		return is_instance_valid(ball) and ball.paint == 10 | (5 << 4), WAIT)
			and (ball.colors()[0] as Color) == Atelier.PALETTE[10] and (ball.colors()[1] as Color) == Atelier.PALETTE[5],
			"цвета %d" % (ball.paint if is_instance_valid(ball) else -1))
	await barrier("rest")
	var rest = share_get("rest")
	ok("c%d: марионетка остановилась там же, где мячик хоста" % i, rest is Vector2 and await wait_until(func() -> bool:
		return is_instance_valid(ball) and ball.global_position.distance_to(rest) < 8.0, WAIT),
			"%s против %s" % [str(ball.global_position), str(rest)])
	ok("c%d: рядом с мячиком подсказки «забрать» ещё нет — он далеко" % i, UI.hud.hint_text != HUD.HINT_BALL, UI.hud.hint_text)

	# --- 2. Набежать на мячик: шагом, как игрок.
	var x0: float = ball.global_position.x
	hold(KEY_D)
	await wait_until(func() -> bool: return is_instance_valid(ball) and ball.global_position.x > x0 + 24.0, 10.0)
	clear_input()
	ok("c%d: набежал — мячик у клиента покатился дальше" % i, is_instance_valid(ball) and ball.global_position.x > x0 + 24.0,
			"мячик %.0f → %.0f" % [x0, ball.global_position.x])
	await barrier("kicked", -1, 40.0)

	# --- 3. Хост ударил: мячик улетел дальше.
	await barrier("back")
	var back = share_get("back")
	ok("c%d: удар хоста виден — мячик прилетел туда же, куда у хоста" % i, back is Vector2 and await wait_until(func() -> bool:
		return is_instance_valid(ball) and ball.global_position.distance_to(back) < 8.0, WAIT),
			"%s против %s" % [str(ball.global_position), str(back)])

	# --- 4. Подойти и забрать клавишей E.
	var key: int = KEY_D if ball.global_position.x > player.global_position.x else KEY_A
	hold(key)
	await wait_until(func() -> bool: return absf(ball.global_position.x - player.global_position.x) < 26.0, 10.0)
	clear_input()
	await wait(0.8)
	# Набежав, герой мог пнуть мячик ещё раз: ждём, пока тот ляжет, и подходим шагом.
	for step in 6:
		if not is_instance_valid(ball) or UI.hud.hint_text == HUD.HINT_BALL:
			break
		key = KEY_D if ball.global_position.x > player.global_position.x else KEY_A
		hold(key)
		await wait(0.12)
		clear_input()
		await wait(0.9)
	ok("c%d: рядом с мячиком E — про него: подсказка «забрать мячик»" % i, UI.hud.hint_text == HUD.HINT_BALL
			and String(player.interact_target().get("kind", "")) == Player.ET_BALL, "«%s»" % UI.hud.hint_text)
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	ok("c%d: E — мячик в рюкзаке, в мире его больше нет" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.BALL) == 1 and _balls().is_empty(), WAIT),
			"в рюкзаке %d, мячиков %d" % [player.inv.count_of(IDs.I.BALL), _balls().size()])
	await barrier("picked", -1, 60.0)
	await barrier("done")
	finish()
