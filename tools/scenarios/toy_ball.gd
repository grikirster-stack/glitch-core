extends ScenarioBase
## Мячик (ToyBall, docs/adr/0022-toy-ball.md): резиновый, прыгучий — бросать, пинать, набивать.
##  * предмет: бросается (место "throw:ball"), делается из резинового блока, продаётся в лавке
##    игрушек, у него есть описание и шаги «как пользоваться»;
##  * бросок правой кнопкой мыши: летит по дуге, скачет всё ниже, катится и останавливается;
##  * сам в лапы не летит; набежал — пнул; мячик над головой — удар головой; взмах лапой бьёт
##    туда, куда смотрит курсор; три касания в воздухе — «Мячик подлетел 3 раза подряд!»;
##  * от резины скачет выше, чем от камня; в воде плавает;
##  * E рядом — забрать; мячиков в мире не больше Balance.BALL_MAX; в сохранении мячик —
##    предмет, который лежит там же;
##  * мячик твоего цвета (#1047): брошенный мячик — цветов нашивки бросившего, без нашивки —
##    прежний красный; пинок цвет не меняет; одноцветный мячик — с бортом темнее, светлый — с
##    серой полосой.
## Зал вырезан в камне под землёй: ни рельефа, ни деревьев.

const HALL_W: int = 44
const HALL_H: int = 12

var _x0: int = 0
var _floor: int = 0


func run() -> void:
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_item()
	await _throw()
	await _colors()
	await _dribble()
	await _header()
	await _swing()
	await _juggle()
	await _rubber()
	await _water()
	await _pick()
	await _limit()
	await _saved()
	_clear_balls()
	clear_input()
	finish()


# ------------------------------------------------------------------ ПРЕДМЕТ

func _item() -> void:
	var id: int = IDs.I.BALL
	ok("мячик — предмет: в стопке, не ставится, а бросается", DB.item_defs.has(id) and DB.item_place(id) == "throw:ball"
			and DB.item_max_stack(id) >= 2 and DB.item_food(id) <= 0.0, DB.item_place(id))
	ok("у него есть описание, шаги «как пользоваться» и строка «где взять»", ItemNotes.about(id) != ""
			and ItemNotes.howto(id).size() >= 3 and ItemNotes.how_to_get(id).contains("резинов"), ItemNotes.how_to_get(id))
	var rec: Dictionary = {}
	for r in DB.recipes:
		if int(r["out"]) == id:
			rec = r
	ok("рецепт: мячик лепят лапками из одного резинового блока", not rec.is_empty() and String(rec["station"]) == "hand"
			and (rec["in"] as Dictionary) == {IDs.I.RUBBER: 1} and int(rec["amount"]) == 1 and CraftCats.OF.has(id), str(rec))
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.RUBBER, 1)
	var made: Dictionary = InvOps.do_craft(player, rec, null) if not rec.is_empty() else {}
	ok("из резины в рюкзаке мячик получается", player.inv.count_of(id) == 1 and player.inv.count_of(IDs.I.RUBBER) == 0, str(made))
	_take_all()
	var deal: Array = CityShop.deal_of(id)
	ok("лавка игрушек Города котиков продаёт мячик", deal.size() == 4 and String(deal[3]) == "counter_toys" and int(deal[2]) > 0,
			str(deal))


# ------------------------------------------------------------------ БРОСОК

func _throw() -> void:
	await _stand(4)
	var slot: int = _give_ball(1)
	player.inv.selected = slot
	var hand: Vector2 = player.global_position
	aim(hand + Vector2(120.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	# Скорость снимаем сразу, как мячик появился: через десяток кадров тяжесть уже тянет его
	# вниз, а сколько кадров уйдёт на ожидание, зависит от места сценария в цепочке.
	await wait_until(func() -> bool: return _ball() != null, 1.0)
	var ball: ToyBall = _ball()
	var vel0: Vector2 = ball.vel if ball != null else Vector2.ZERO
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.05)
	ok("правая кнопка мыши с мячиком в лапе — бросок: мячик в мире, в рюкзаке его нет", ball != null
			and player.inv.count_of(IDs.I.BALL) == 0 and player.balls_thrown == 1)
	if ball == null:
		return
	ok("летит туда, куда показал курсор: вправо и вверх", vel0.x > 150.0 and vel0.y < 0.0, str(vel0))
	# Высота отскоков: каждая ниже прошлой; потом мячик катится и останавливается.
	var peaks: Array = []
	var top: float = ball.global_position.y
	var falling: bool = false
	var t: float = 0.0
	while t < 12.0 and not (ball.grounded and ball.vel.length() < 2.0):
		await wait(0.016)
		t += 0.016
		if not is_instance_valid(ball):
			break
		if ball.vel.y > 0.0 and not falling:
			falling = true
			peaks.append(float(_floor * World.TILE) - top)
		elif ball.vel.y < 0.0:
			falling = false
			top = INF
		top = minf(top, ball.global_position.y)
	var lower: bool = peaks.size() >= 3
	for k in range(1, peaks.size()):
		lower = lower and float(peaks[k]) < float(peaks[k - 1])
	print("  [замер] мячик: вершины отскоков %s px, остановился через %.1f с в %.0f px от котика" % [str(peaks.map(func(p): return int(p))),
			t, ball.global_position.x - hand.x])
	ok("скачет всё ниже: не меньше трёх отскоков", lower, str(peaks))
	var flew: float = (ball.global_position.x - hand.x) / float(World.TILE)
	ok("катится и останавливается — в 8–24 клетках от котика: есть куда бежать, но не потерять", ball.grounded
			and ball.vel.length() < 2.0 and flew > 8.0 and flew < 24.0, "%.1f клеток" % flew)
	await wait(1.3)
	var near: float = ball.global_position.distance_to(player.global_position)
	# Сам в лапы не летит: рядом с лежащим мячиком стоим дольше, чем предмет летел бы в рюкзак.
	player.global_position = Vector2(ball.global_position.x - 40.0, player.global_position.y)
	await wait(1.2)
	ok("мячик — не предмет на земле: рядом с ним стоят, а в лапы он не летит", is_instance_valid(ball)
			and player.inv.count_of(IDs.I.BALL) == 0 and ball.touches == 0, "до мячика было %.0f px" % near)


# ------------------------------------------------------------------ ЦВЕТА (#1047)

## Бросить мячик из лапы вправо-вверх; вернуть брошенный (null — не бросился).
func _throw_one() -> ToyBall:
	_clear_balls()
	# Пауза броска (Balance.STAR_THROW_CD) после прошлого мячика.
	await wait(Balance.STAR_THROW_CD + 0.05)
	await _stand(4)
	player.inv.selected = _give_ball(1)
	aim(player.global_position + Vector2(120.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait_until(func() -> bool: return _ball() != null, 1.0)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.05)
	return _ball()


## Нашивка: клетки по цветам палитры ателье, по порядку — {цвет: сколько клеток}.
func _patch(colors: Dictionary) -> PackedByteArray:
	var cells: PackedByteArray = PackedByteArray()
	cells.resize(Atelier.CELLS)
	var k: int = 0
	for c in colors:
		for _n in int(colors[c]):
			cells[k] = int(c)
			k += 1
	return cells


func _colors() -> void:
	var keep: PackedByteArray = player.chest
	var keep_light: int = player.chest_light
	# Без нашивки — прежний мячик.
	player.set_chest(PackedByteArray())
	var plain: ToyBall = await _throw_one()
	ok("без нашивки мячик прежний: красный, бок синий, полоса белая", plain != null and plain.paint == 0
			and plain.colors() == [ToyBall.C_RED, ToyBall.C_BLUE, ToyBall.C_WHITE])
	# Нашивка: жёлтого вышито больше всех, фиолетового меньше.
	player.set_chest(_patch({6: 6, 12: 3}))
	var ball: ToyBall = await _throw_one()
	var look: Array = ball.colors() if ball != null else []
	ok("брошенный мячик — цветов нашивки бросившего: тело жёлтое, бок фиолетовый", ball != null
			and ball.paint == 6 | (12 << 4) and look[0] == Atelier.PALETTE[6] and look[1] == Atelier.PALETTE[12],
			"цвета %d, ДНК %d" % [ball.paint if ball != null else -1, player.dna])
	if ball != null:
		ball.kick(player, Vector2(1.0, -0.3))
		await wait(0.3)
		ok("пинок цвет не меняет", is_instance_valid(ball) and ball.paint == 6 | (12 << 4))
	# Одноцветная нашивка — бок того же цвета, темнее; светлый мячик — полоса серая.
	player.set_chest(_patch({11: 5}))
	var blue: ToyBall = _put_ball(_stand_at(_x0 + 20, _floor))
	blue.paint = ToyBall.paint_of(player.dna)
	var blue_look: Array = blue.colors()
	player.set_chest(_patch({1: 4, 13: 2}))
	var white: ToyBall = _put_ball(_stand_at(_x0 + 22, _floor))
	white.paint = ToyBall.paint_of(player.dna)
	var white_look: Array = white.colors()
	ok("синий в один цвет — с бортом темнее; белый с розовым — с серой полосой",
			blue_look[0] == Atelier.PALETTE[11] and blue_look[1] != blue_look[0]
			and blue_look[1].get_luminance() < blue_look[0].get_luminance() and blue_look[2] == ToyBall.C_WHITE
			and white_look[0] == Atelier.PALETTE[1] and white_look[1] == Atelier.PALETTE[13]
			and white_look[2] == ToyBall.C_STRIPE_DARK, "%s; %s" % [str(blue_look), str(white_look)])
	ok("чужая или битая ДНК — мячик прежний", ToyBall.paint_of(Dna.NONE) == 0 and ToyBall.paint_of(-5) == 0
			and ToyBall.paint_of(1 << 40) == 0)
	player.set_chest(keep, keep_light)
	_clear_balls()
	_take_all()
	await wait(0.1)


# ------------------------------------------------------------------ ПИНОК НА ХОДУ

func _dribble() -> void:
	_clear_balls()
	await _stand(6)
	var ball: ToyBall = _put_ball(player.global_position + Vector2(40.0, 6.0))
	await wait(0.4)
	var x1: float = ball.global_position.x
	hold(KEY_D)
	var kicked: bool = await wait_until(func() -> bool: return ball.touches >= 1, 2.0)
	var speed: float = absf(ball.vel.x)
	await wait(0.6)
	clear_input()
	ok("набежал на мячик — пнул: мячик быстрее котика и впереди него", kicked and speed > Player.SPEED
			and ball.global_position.x > player.global_position.x and ball.global_position.x > x1 + 24.0,
			"скорость %.0f px/с, мячик %.0f → %.0f" % [speed, x1, ball.global_position.x])
	await wait(0.5)
	# Котик стоит — мячик от него отскакивает.
	_clear_balls()
	await _stand(20)
	ball = _put_ball(player.global_position + Vector2(60.0, 6.0))
	ball.vel = Vector2(-220.0, 0.0)
	var back: bool = await wait_until(func() -> bool: return ball.touches >= 1 and ball.vel.x > 20.0, 2.0)
	ok("мячик катится в стоящего котика — отскакивает от него назад", back, str(ball.vel))


# ------------------------------------------------------------------ УДАР ГОЛОВОЙ

func _header() -> void:
	_clear_balls()
	await _stand(12)
	var ball: ToyBall = _put_ball(player.global_position + Vector2(0.0, -40.0))
	var up: bool = await wait_until(func() -> bool: return ball.touches >= 1, 2.0)
	# Касание замечаем не в тот же кадр (wait_until смотрит раз в 0,05 с): за это время тяжесть
	# уже съела часть удара. Мячик, который просто упал бы на пол, отскочил бы куда слабее.
	ok("мячик упал котику на голову — удар головой: летит вверх", up and ball.vel.y <= -Balance.BALL_HEADER * 0.7
			and ball.juggles == 1, "%s, касаний в воздухе %d" % [str(ball.vel), ball.juggles])


# ------------------------------------------------------------------ ВЗМАХ ЛАПОЙ

func _swing() -> void:
	_clear_balls()
	await _stand(10)
	UI.hud.clear_notes()
	var ball: ToyBall = _put_ball(player.global_position + Vector2(34.0, 6.0))
	await wait(0.5)
	var kicks0: int = player.balls_kicked
	player.inv.selected = empty_slot()
	aim(ball.global_position)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.08)
	release_mouse(MOUSE_BUTTON_LEFT)
	var speed: float = ball.vel.length()
	var dir_x: float = ball.vel.x
	await wait(0.3)
	ok("взмах лапой по мячику бьёт сильнее пинка: мячик летит от котика", player.balls_kicked == kicks0 + 1
			and speed > Balance.BALL_KICK * 0.9 and dir_x > 0.0, "скорость %.0f px/с" % speed)
	var cell: Vector2i = World.world_to_cell(ball.global_position)
	ok("клетка за мячиком от этого взмаха не копается", player.mining_progress <= 0.0, "%s" % str(cell))


# ------------------------------------------------------------------ НАБИВАНИЕ

func _juggle() -> void:
	_clear_balls()
	await _stand(10)
	UI.hud.clear_notes()
	var ball: ToyBall = _put_ball(player.global_position + Vector2(40.0, -60.0))
	for k in 3:
		ball.kick(player, Vector2(0.0, -1.0))
		await wait(0.25)
	ok("три касания, пока мячик в воздухе, — счёт идёт", ball.juggles == 3 and ball.best_juggle == 3, "счёт %d" % ball.juggles)
	var landed: bool = await wait_until(func() -> bool: return ball.juggles == 0, 6.0)
	await wait(0.2)
	ok("упал — котику говорят, сколько набил", landed and note_has("Мячик подлетел 3 раза подряд!"), _notes())
	UI.hud.clear_notes()
	ball.kick(player, Vector2(0.0, -1.0))
	await wait_until(func() -> bool: return ball.grounded, 6.0)
	await wait(0.2)
	ok("одно касание — не набивание: строки нет", not note_has("Мячик подлетел"), _notes())


# ------------------------------------------------------------------ РЕЗИНА И ВОДА

func _rubber() -> void:
	_clear_balls()
	player.global_position = _stand_at(_x0 + 2, _floor)
	var stone: float = await _rebound(_x0 + 30, IDs.T.STONE)
	var rubber: float = await _rebound(_x0 + 30, IDs.T.RUBBER)
	World.set_tile(_x0 + 30, _floor, IDs.T.STONE)
	print("  [замер] мячик с шести клеток: от камня отскочил на %.0f px, от резины — на %.0f px" % [stone, rubber])
	ok("от резины мячик скачет выше, чем от камня", rubber > stone * 1.4 and stone > 20.0, "%.0f против %.0f px" % [rubber, stone])


## Уронить мячик с шести клеток на клетку пола из блока under: высота первого отскока, px.
func _rebound(x: int, under: int) -> float:
	_clear_balls()
	World.set_tile(x, _floor, under)
	var drop: Vector2 = Vector2(float(x * World.TILE) + 8.0, float((_floor - 6) * World.TILE))
	var ball: ToyBall = _put_ball(drop)
	var rest_y: float = float(_floor * World.TILE) - ToyBall.RADIUS
	await wait_until(func() -> bool: return ball.vel.y < 0.0, 3.0)
	var top: float = ball.global_position.y
	for i in 90:
		await wait(0.016)
		top = minf(top, ball.global_position.y)
		if ball.vel.y > 0.0:
			break
	return rest_y - top


func _water() -> void:
	_clear_balls()
	var px: int = _x0 + 36
	# Бассейн в четыре клетки глубиной под полом зала.
	for x in range(px - 2, px + 3):
		for y in range(_floor, _floor + 5):
			var edge: bool = x == px - 2 or x == px + 2 or y == _floor + 4
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.WATER)
	var surface: float = float(_floor * World.TILE)
	var ball: ToyBall = _put_ball(Vector2(float(px * World.TILE) + 8.0, surface - 60.0))
	await wait(3.0)
	var depth: float = ball.global_position.y - surface
	ok("в воде мячик плавает: не тонет, держится у поверхности", depth > -12.0 and depth < 14.0,
			"середина мячика на %.0f px ниже поверхности" % depth)
	for x in range(px - 2, px + 3):
		for y in range(_floor, _floor + 5):
			World.set_tile(x, y, IDs.T.STONE)


# ------------------------------------------------------------------ ЗАБРАТЬ

func _pick() -> void:
	_clear_balls()
	_take_all()
	await _stand(8)
	var ball: ToyBall = _put_ball(player.global_position + Vector2(18.0, 6.0))
	player.inv.selected = empty_slot()
	aim(player.global_position + Vector2(0.0, -60.0))
	await wait(0.6)
	var tg: Dictionary = player.interact_target()
	ok("рядом с мячиком E — про него: подсказка «забрать мячик»", String(tg.get("kind", "")) == Player.ET_BALL
			and tg.get("node") == ball and UI.hud.hint_text == HUD.HINT_BALL, "«%s»" % UI.hud.hint_text)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)
	ok("E — мячик в рюкзаке, на земле его нет", player.inv.count_of(IDs.I.BALL) == 1 and _balls().is_empty())
	_take_all()


# ------------------------------------------------------------------ ПРЕДЕЛ И СОХРАНЕНИЕ

func _limit() -> void:
	_clear_balls()
	player.global_position = _stand_at(_x0 + 2, _floor)
	for k in Balance.BALL_MAX + 1:
		_put_ball(Vector2(float((_x0 + 12 + k * 2) * World.TILE), float((_floor - 2) * World.TILE)))
	await wait(0.4)
	var lying: int = 0
	for c in scene.get_children():
		if c is ItemEntity and int((c as ItemEntity).item_id) == IDs.I.BALL and not c.is_queued_for_deletion():
			lying += 1
	ok("мячиков в мире не больше %d: самый давний лёг предметом" % Balance.BALL_MAX, _balls().size() == Balance.BALL_MAX
			and lying == 1, "мячиков %d, предметов %d" % [_balls().size(), lying])
	for c in scene.get_children():
		if c is ItemEntity and int((c as ItemEntity).item_id) == IDs.I.BALL:
			c.queue_free()


func _saved() -> void:
	_clear_balls()
	_take_all()
	await _stand(4)
	var ball: ToyBall = _put_ball(player.global_position + Vector2(160.0, 6.0))
	await wait(0.6)
	var at: Vector2 = ball.global_position
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	var recs: Array = (data.get("items", []) as Array).filter(func(r) -> bool: return int(r.get("id", 0)) == IDs.I.BALL)
	ok("в файле мячик — предмет, который лежит там же и ждёт без срока", recs.size() == 1
			and Vector2(recs[0]["pos"]).distance_to(at) < 1.0 and not bool(recs[0].get("despawn", true)), str(recs))
	Save.apply(data)
	await wait(0.5)
	var item: ItemEntity = null
	for c in scene.get_children():
		if c is ItemEntity and int((c as ItemEntity).item_id) == IDs.I.BALL and not c.is_queued_for_deletion():
			item = c
	ok("после загрузки мячик лежит предметом на том же месте, второго мячика нет", item != null and _balls().is_empty()
			and item.global_position.distance_to(at) < 24.0)
	if item == null:
		return
	player.global_position = Vector2(item.global_position.x - 30.0, player.global_position.y)
	ok("подошёл — подобрал, можно бросать снова", await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BALL) == 1, 3.0))
	_take_all()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Поставить героя на пол зала в k клетках от его левой стены и дождаться, пока встанет.
func _stand(k: int) -> void:
	clear_input()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = _stand_at(_x0 + k, _floor)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


func _stand_at(x: int, floor_row: int) -> Vector2:
	return Vector2(float(x * World.TILE) + 8.0, float(floor_row * World.TILE) - Player.SIZE.y * 0.5 - 0.5)


## Мячик в точке at, без скорости (в зале; героя не задевает, пока сам не коснётся).
func _put_ball(at: Vector2) -> ToyBall:
	var ball: ToyBall = ToyBall.create(at, Vector2.ZERO)
	World.add_world_node(ball)
	ball.global_position = at
	return ball


func _balls() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			out.append(n)
	return out


func _ball() -> ToyBall:
	var all: Array = _balls()
	return all[0] if not all.is_empty() else null


func _clear_balls() -> void:
	for b in _balls():
		(b as Node).queue_free()


## Мячики в пустой ячейке хотбара; возвращает её номер.
func _give_ball(n: int) -> int:
	_take_all()
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.BALL, n)
	return slot


## Убрать мячики и резину из рюкзака.
func _take_all() -> void:
	for id in [IDs.I.BALL, IDs.I.RUBBER]:
		while player.inv.count_of(id) > 0:
			player.inv.remove_id(id, 1)


## Пустой короб из воздуха [x0..x1] × [y0..y1) в каменной рамке, пол — y1.
func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
