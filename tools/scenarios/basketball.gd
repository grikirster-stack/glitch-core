extends ScenarioBase
## Баскетбол: мяч и кольцо (ToyHoop, docs/adr/0022-toy-ball.md, этап 7; #1533).
##  * предметы: мяч бросают (место "throw:ball"), кольцо ставят постройкой; оба делают лапками: мяч —
##    из резины, кольцо — из досок и железа; у обоих есть описание, шаги и строка «где взять»;
##  * кольцу нужно место: клетка, три пустые над ней и две сбоку наверху; с предметом в лапе его
##    ставят сами;
##  * бросок: показал на кольцо — мяч летит дугой и падает в него сверху: «Попал!», счёт над щитом,
##    героям рядом говорят, кто бросил; так — с двух клеток и с четырнадцати, а из-под самого
##    кольца — нет: мяч летит вверх в сетку;
##  * показал рядом с кольцом (не дальше клетки от середины) — бросок доведён в кольцо (#1577);
##  * мимо кольца — счёт прежний; снизу в кольцо не забить; из-за щита — щит не пускает; мяч,
##    что тихо стукнулся о щит, падает в кольцо — тоже попал; сверху на торец щита — соскальзывает
##    на ближнюю сторону, сквозь щит не идёт;
##  * простой мячик в кольце считается так же;
##  * повернули — кольцо смотрит в другую сторону; с той стороны занято — не поворачивается и
##    говорит почему;
##  * подсказка называет счёт, E обнуляет его; мяч забирают с пола — в рюкзак он идёт своим предметом;
##  * счёт переживает сохранение, мяч в файле — баскетбольный; запись сети несёт счёт и номер
##    попадания, строка мяча — флаг «баскетбольный»;
##  * кольцо и схемы: луч гаснет в стойке, а пока висит «Попал!» — идёт сквозь неё: счётчик за
##    кольцом считает попадания.
## Зал вырезан в камне под землёй: ни рельефа, ни деревьев.

const HALL_W: int = 44
const HALL_H: int = 14
## Клетка кольца: столбец от левой стены зала.
const HOOP_DX: int = 14

var _x0: int = 0
var _floor: int = 0
var _nick0: String = ""


func run() -> void:
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_nick0 = player.nick
	player.nick = "Аня"
	player.invuln = 1.0e9
	# Счётчик бросков героя вернём, как был: по нему сверяет свой бросок сценарий мячика.
	var thrown_before: int = player.balls_thrown
	_items()
	await _place_by_hand()
	var hoop: ToyHoop = _put_hoop()
	if hoop == null:
		ok("кольцо встало", false)
	else:
		await _shot(hoop)
		await _range(hoop)
		await _assist(hoop)
		await _miss(hoop)
		await _from_below(hoop)
		await _board(hoop)
		await _plain_ball(hoop)
		await _turned(hoop)
		await _reset(hoop)
		await _saved(hoop)
		_net()
		await _schemes()
	_cleanup()
	player.balls_thrown = thrown_before
	player.nick = _nick0
	player.invuln = 0.0
	clear_input()
	finish()


func _hoop_cell() -> Vector2i:
	return Vector2i(_x0 + HOOP_DX, _floor - 1)


func _put_hoop() -> ToyHoop:
	var c: Vector2i = _hoop_cell()
	if World.machines.has(c):
		remove_machine(c)
	MachineBase.place_machine("Hoop", c)
	return World.machines.get(c) as ToyHoop


func _cleanup() -> void:
	_clear_balls()
	for c in World.machines.keys():
		if c.x >= _x0 and c.x < _x0 + HALL_W and c.y <= _floor and c.y >= _floor - HALL_H:
			remove_machine(c)
	for e in Save._item_nodes():
		if int((e as ItemEntity).item_id) == IDs.I.BASKETBALL or int((e as ItemEntity).item_id) == IDs.I.BALL:
			e.queue_free()
	for id in [IDs.I.HOOP, IDs.I.BASKETBALL, IDs.I.BALL, IDs.I.PLANKS, IDs.I.RUBBER, IDs.I.IRON_INGOT]:
		while player.inv.count_of(id) > 0:
			player.inv.remove_id(id, 1)


## Котик стоит на полу зала в dx клетках от кольца (больше нуля — справа).
func _stand(dx: int) -> void:
	clear_input()
	player.global_position = Vector2(float((_hoop_cell().x + dx) * World.TILE) + 8.0,
			float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.1)


## Мяч в точке at со скоростью v: баскетбольный или простой мячик.
func _ball_at(at: Vector2, v: Vector2, basket: bool = true) -> ToyBall:
	var ball: ToyBall = ToyBall.create(at, v)
	ball.basket = basket
	World.add_world_node(ball)
	ball.global_position = at
	ball.vel = v
	return ball


func _balls() -> Array:
	var out: Array = []
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			out.append(b)
	return out


func _clear_balls() -> void:
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		b.queue_free()


## Герой бросает баскетбольный мяч из лапы в точку to; вернуть брошенный мяч (null — не бросился).
func _throw_at(to: Vector2) -> ToyBall:
	_clear_balls()
	# Пауза броска (Balance.STAR_THROW_CD) после прошлого мяча.
	await wait(Balance.STAR_THROW_CD + 0.1)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.BASKETBALL, 1)
	player.inv.selected = slot
	aim(to)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait_until(func() -> bool: return not _balls().is_empty(), 1.0)
	release_mouse(MOUSE_BUTTON_RIGHT)
	var thrown: Array = _balls()
	return thrown[0] as ToyBall if not thrown.is_empty() else null


# ------------------------------------------------------------------ ПРЕДМЕТЫ

func _items() -> void:
	var ball: int = IDs.I.BASKETBALL
	var hoop: int = IDs.I.HOOP
	ok("баскетбольный мяч — предмет: в стопке, не ставится, а бросается", DB.item_defs.has(ball)
			and DB.item_place(ball) == "throw:ball" and DB.item_max_stack(ball) >= 2 and DB.item_food(ball) <= 0.0, DB.item_place(ball))
	ok("кольцо — предмет-постройка: в стопке, ставится на землю", DB.item_defs.has(hoop) and DB.item_place(hoop) == "machine:Hoop"
			and DB.item_max_stack(hoop) >= 2 and MachineBase.machine_item_id("Hoop") == hoop, DB.item_place(hoop))
	ok("у мяча есть описание, шаги и строка «где взять»", ItemNotes.about(ball) != "" and ItemNotes.howto(ball).size() >= 3
			and ItemNotes.how_to_get(ball).contains("резинов"), ItemNotes.how_to_get(ball))
	ok("у кольца есть описание, шаги и строка «где взять»", ItemNotes.about(hoop) != "" and ItemNotes.howto(hoop).size() >= 3
			and ItemNotes.how_to_get(hoop).contains("доски") and ItemNotes.how_to_get(hoop).contains("железн"), ItemNotes.how_to_get(hoop))
	var rec_ball: Dictionary = {}
	var rec_hoop: Dictionary = {}
	for r in DB.recipes:
		if int(r["out"]) == ball:
			rec_ball = r
		elif int(r["out"]) == hoop:
			rec_hoop = r
	ok("рецепт мяча: два резиновых блока, лапками", not rec_ball.is_empty() and String(rec_ball["station"]) == "hand"
			and (rec_ball["in"] as Dictionary) == {IDs.I.RUBBER: 2} and int(rec_ball["amount"]) == 1 and CraftCats.OF.has(ball), str(rec_ball))
	ok("рецепт кольца: две доски и железный слиток, лапками — резины в нём нет", not rec_hoop.is_empty()
			and String(rec_hoop["station"]) == "hand" and (rec_hoop["in"] as Dictionary) == {IDs.I.PLANKS: 2, IDs.I.IRON_INGOT: 1}
			and int(rec_hoop["amount"]) == 1 and CraftCats.OF.has(hoop), str(rec_hoop))
	ok("оба рецепта открываются вместе с мячиком и воротами — когда нашлась резина", String(rec_ball.get("reveal", "")) == "football"
			and String(rec_hoop.get("reveal", "")) == "football", "%s, %s" % [str(rec_ball.get("reveal")), str(rec_hoop.get("reveal"))])
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.RUBBER, 2)
	var made: Dictionary = InvOps.do_craft(player, rec_ball, null) if not rec_ball.is_empty() else {}
	ok("из двух резиновых блоков в рюкзаке мяч получается", player.inv.count_of(ball) == 1 and player.inv.count_of(IDs.I.RUBBER) == 0, str(made))
	while player.inv.count_of(ball) > 0:
		player.inv.remove_id(ball, 1)


# ------------------------------------------------------------------ ПОСТАВИТЬ САМОМУ

func _place_by_hand() -> void:
	var c: Vector2i = _hoop_cell()
	ok("кольцу нужно место: клетка, три пустые над ней и две сбоку наверху", ToyHoop.room_ok(c))
	World.set_tile(c.x, c.y - 3, IDs.T.STONE)
	ok("камень в верхней клетке стойки — места нет", not ToyHoop.room_ok(c))
	World.set_tile(c.x, c.y - 3, IDs.T.AIR)
	World.set_tile(c.x + 1, c.y - 2, IDs.T.STONE)
	ok("камень там, где висеть кольцу, — места тоже нет", not ToyHoop.room_ok(c))
	await _stand(-2)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.HOOP, 1)
	player.inv.selected = slot
	UI.hud.clear_notes()
	aim(World.cell_to_world(c))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	ok("тесно — кольцо не встало, и сказано почему", not World.machines.has(c) and player.inv.count_of(IDs.I.HOOP) == 1
			and note_has("Кольцу нужно место"), _notes())
	World.set_tile(c.x + 1, c.y - 2, IDs.T.AIR)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("место есть — правая кнопка мыши ставит кольцо, предмет потрачен", World.machines.get(c) is ToyHoop
			and player.inv.count_of(IDs.I.HOOP) == 0)
	clear_input()


# ------------------------------------------------------------------ БРОСОК

func _shot(hoop: ToyHoop) -> void:
	await _stand(5)
	UI.hud.clear_notes()
	ok("новое кольцо смотрит вправо, счёт ноль", hoop.open_side() == 1 and hoop.score == 0
			and hoop.ring_center().x > hoop.global_position.x)
	var thrown0: int = player.balls_thrown
	# С мячом в лапе подсказка говорит, как бросать.
	var hand: int = empty_slot()
	player.inv.slots[hand] = ItemStack.new(IDs.I.BASKETBALL, 1)
	player.inv.selected = hand
	aim(hoop.ring_center())
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == tr(HUD.HINT_THROW_BASKET), 2.0)
	ok("мяч в лапе — подсказка: бросить дугой, целиться в кольцо", hinted, "«%s»" % UI.hud.hint_text)
	player.inv.remove_at(hand, 1)
	var ball: ToyBall = await _throw_at(hoop.ring_center())
	ok("правая кнопка мыши с мячом в лапе — бросок: мяч в мире, в рюкзаке его нет", ball != null
			and player.inv.count_of(IDs.I.BASKETBALL) == 0 and player.balls_thrown == thrown0 + 1)
	if ball == null:
		return
	ok("в мире он баскетбольный: оранжевый, без цветов нашивки, помнит, кто бросил", ball.basket and ball.paint == 0
			and ball.item_id() == IDs.I.BASKETBALL and ball.last_toucher == player)
	var scored: bool = await wait_until(func() -> bool: return hoop.score == 1, 3.0)
	ok("показал на кольцо — мяч упал в него сверху: счёт один, над щитом «ПОПАЛ!»", scored and hoop._flash > 0.0 and hoop.hit_seq == 1,
			"счёт %d" % hoop.score)
	ok("героям рядом говорят, кто бросил и какой счёт", note_has("Попал! Бросок — Аня. В этом кольце уже 1."), _notes())
	var down: bool = await wait_until(func() -> bool: return is_instance_valid(ball) and ball.grounded and ball.vel.length() < 2.0, 6.0)
	ok("мяч провалился сквозь сетку и лёг под кольцом; второй раз он не в счёт", down and hoop.score == 1
			and absf(ball.global_position.x - hoop.ring_center().x) < 48.0, "счёт %d, мяч в %.0f px от кольца"
			% [hoop.score, (ball.global_position.x - hoop.ring_center().x) if is_instance_valid(ball) else -1.0])


## Куда показал, туда мяч и падает: с двух клеток и с четырнадцати. Из-под самого кольца — нет.
func _range(hoop: ToyHoop) -> void:
	var hits: Array = []
	for dx in [2, 8, 14]:
		await _stand(dx)
		var before: int = hoop.score
		var ball: ToyBall = await _throw_at(hoop.ring_center())
		var hit: bool = ball != null and await wait_until(func() -> bool: return hoop.score == before + 1, 3.0)
		hits.append("%d кл. — %s" % [dx, "да" if hit else "нет"])
		ok("бросок с %d клеток в кольцо — попал" % dx, hit, "счёт %d" % hoop.score)
		await wait(Balance.HOOP_FLASH + 0.2)
	print("  [замер] баскетбол: %s" % ", ".join(hits))
	# Под самым кольцом мяч летит вверх в сетку: она его не пускает.
	await _stand(1)
	var score0: int = hoop.score
	var rims: int = hoop.rim_hits
	await _throw_at(hoop.ring_center())
	await wait(1.2)
	ok("из-под самого кольца не забросить: сетка отбила мяч вниз, счёт прежний", hoop.score == score0 and hoop.rim_hits > rims,
			"счёт %d, ударов о сетку %d" % [hoop.score, hoop.rim_hits - rims])


## Доводка броска (#1577): не дальше клетки от середины кольца — попал. Целимся за дужку,
## чтобы без доводки мяч не мог попасть, даже отскочив от щита.
func _assist(hoop: ToyHoop) -> void:
	await _stand(8)
	for dx in [10, 16]:
		var before: int = hoop.score
		var ball: ToyBall = await _throw_at(hoop.ring_center() + Vector2(float(dx), 0.0))
		var hit: bool = ball != null and await wait_until(func() -> bool: return hoop.score == before + 1, 3.0)
		ok("показал в %d px от середины кольца — бросок доведён: попал" % dx, hit, "счёт %d" % hoop.score)
		await wait(Balance.HOOP_FLASH + 0.2)


func _miss(hoop: ToyHoop) -> void:
	await _stand(8)
	for dx in [17, 24, 40]:
		var before: int = hoop.score
		var ball: ToyBall = await _throw_at(hoop.ring_center() + Vector2(float(dx), 0.0))
		var down: bool = ball != null and await wait_until(func() -> bool:
			return is_instance_valid(ball) and ball.grounded and ball.vel.length() < 2.0, 6.0)
		ok("показал в %d px от середины кольца — мяч упал мимо, счёт прежний" % dx,
				down and hoop.score == before, "счёт %d" % hoop.score)


func _from_below(hoop: ToyHoop) -> void:
	_clear_balls()
	await wait(0.1)
	var before: int = hoop.score
	var rims: int = hoop.rim_hits
	var under: Vector2 = Vector2(hoop.ring_center().x, float(_floor * World.TILE) - ToyBall.RADIUS - 0.5)
	var ball: ToyBall = _ball_at(under, Vector2(0.0, -420.0))
	var top: float = ball.global_position.y
	var t: float = 0.0
	while t < 1.2:
		await wait(0.016)
		t += 0.016
		if is_instance_valid(ball):
			top = minf(top, ball.global_position.y)
	ok("снизу в кольцо не забить: сетка отбила мяч вниз, счёт прежний", hoop.score == before and hoop.rim_hits > rims
			and top >= hoop.ring_y(), "счёт %d, мяч поднялся на %.0f px выше кольца" % [hoop.score, hoop.ring_y() - top])


func _board(hoop: ToyHoop) -> void:
	# Из-за щита: мяч летит в кольцо, но щит на пути — отскок назад.
	await _stand(-6)
	var before: int = hoop.score
	var boards: int = hoop.board_hits
	var ball: ToyBall = await _throw_at(hoop.ring_center())
	var hit_board: bool = await wait_until(func() -> bool: return hoop.board_hits > boards, 3.0)
	await wait(1.2)
	ok("из-за щита в кольцо не попасть: мяч отскочил от щита, счёт прежний", hit_board and hoop.score == before
			and is_instance_valid(ball) and ball.global_position.x < hoop.global_position.x,
			"счёт %d, ударов о щит %d" % [hoop.score, hoop.board_hits - boards])
	# Спереди, тихо в щит над кольцом: мяч отскакивает и падает в кольцо.
	_clear_balls()
	await wait(0.1)
	boards = hoop.board_hits
	var face: float = hoop.ring_span().x
	var bank: ToyBall = _ball_at(Vector2(face + ToyBall.RADIUS + 1.0, hoop.ring_y() - 16.0), Vector2(-40.0, 0.0))
	bank.last_toucher = player
	var banked: bool = await wait_until(func() -> bool: return hoop.score == before + 1, 3.0)
	ok("от щита — в кольцо: мяч стукнулся о щит и упал в кольцо, попал", banked and hoop.board_hits == boards + 1,
			"счёт %d, ударов о щит %d" % [hoop.score, hoop.board_hits - boards])
	await wait(Balance.HOOP_FLASH + 0.2)
	# Сверху на торец щита: сквозь щит мяч не идёт. Упал на половину у кольца — соскользнул в кольцо,
	# на дальнюю — упал за стойку.
	_clear_balls()
	await wait(0.1)
	boards = hoop.board_hits
	before = hoop.score
	var top_y: float = hoop.global_position.y + float(World.TILE) * 0.5 - float(ToyHoop.TALL * World.TILE)
	_ball_at(Vector2(face - 0.5, top_y - 24.0), Vector2.ZERO)
	var slid_in: bool = await wait_until(func() -> bool: return hoop.score == before + 1, 3.0)
	ok("мяч упал сверху на торец щита у кольца — соскользнул по щиту в кольцо", slid_in and hoop.board_hits == boards + 1,
			"счёт %d, ударов о щит %d" % [hoop.score, hoop.board_hits - boards])
	await wait(Balance.HOOP_FLASH + 0.2)
	_clear_balls()
	await wait(0.1)
	boards = hoop.board_hits
	before = hoop.score
	var behind: ToyBall = _ball_at(Vector2(face - 3.5, top_y - 24.0), Vector2.ZERO)
	var landed: bool = await wait_until(func() -> bool: return is_instance_valid(behind) and behind.grounded, 4.0)
	ok("на дальнюю половину торца — мяч упал за стойку, сквозь щит не прошёл", landed and hoop.score == before
			and hoop.board_hits == boards + 1 and behind.global_position.x < hoop.global_position.x,
			"счёт %d, мяч в %.0f px от стойки" % [hoop.score, behind.global_position.x - hoop.global_position.x])
	# Спереди, сильно в щит: отлетает далеко, мимо кольца.
	_clear_balls()
	await wait(0.1)
	boards = hoop.board_hits
	before = hoop.score
	var hard: ToyBall = _ball_at(Vector2(face + 30.0, hoop.ring_y() - 14.0), Vector2(-420.0, 0.0))
	var bounced: bool = await wait_until(func() -> bool: return hoop.board_hits > boards, 2.0)
	var back: float = hard.vel.x if is_instance_valid(hard) else 0.0
	await wait(1.2)
	ok("сильный удар в щит — мяч отлетел назад, мимо кольца", bounced and back > 0.0 and hoop.score == before,
			"счёт %d, скорость после щита %.0f" % [hoop.score, back])


func _plain_ball(hoop: ToyHoop) -> void:
	_clear_balls()
	await _stand(8)
	UI.hud.clear_notes()
	var before: int = hoop.score
	var ball: ToyBall = _ball_at(hoop.ring_center() - Vector2(0.0, 20.0), Vector2.ZERO, false)
	var scored: bool = await wait_until(func() -> bool: return hoop.score == before + 1, 3.0)
	ok("простой мячик упал в кольцо — тоже попал; кто бросил, неизвестно — имени нет", scored and not ball.basket
			and note_has("Попал! В этом кольце уже %d." % (before + 1)), _notes())
	await wait(Balance.HOOP_FLASH + 0.2)


func _turned(hoop: ToyHoop) -> void:
	_clear_balls()
	var c: Vector2i = _hoop_cell()
	var before: int = hoop.score
	var old_ring: Vector2 = hoop.ring_center()
	hoop.turn()
	ok("повернули — кольцо смотрит влево", hoop.open_side() == -1 and hoop.dir == 1 and hoop.ring_center().x < hoop.global_position.x)
	_ball_at(old_ring - Vector2(0.0, 20.0), Vector2.ZERO)
	await wait(1.0)
	ok("там, где кольцо висело раньше, теперь пусто: мяч упал мимо", hoop.score == before, "счёт %d" % hoop.score)
	_clear_balls()
	_ball_at(hoop.ring_center() - Vector2(0.0, 20.0), Vector2.ZERO)
	ok("в кольцо слева — попал", await wait_until(func() -> bool: return hoop.score == before + 1, 3.0), "счёт %d" % hoop.score)
	await wait(Balance.HOOP_FLASH + 0.2)
	_clear_balls()
	# С другой стороны наверху камень: повернуть нельзя, герою сказано почему.
	World.set_tile(c.x + 1, c.y - 2, IDs.T.STONE)
	await _stand(-2)
	player.inv.selected = empty_slot()
	UI.hud.clear_notes()
	aim(World.cell_to_world(c))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("с той стороны занято — кольцо не повернулось, и сказано почему", hoop.open_side() == -1
			and note_has("Кольцу некуда повернуться"), _notes())
	World.set_tile(c.x + 1, c.y - 2, IDs.T.AIR)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("освободили — правая кнопка мыши поворачивает кольцо обратно, вправо", hoop.open_side() == 1 and hoop.dir == 0)
	clear_input()


# ------------------------------------------------------------------ СЧЁТ

func _reset(hoop: ToyHoop) -> void:
	_clear_balls()
	clear_input()
	var score0: int = hoop.score
	# Мяч лежит рядом: E у мяча забирает его своим предметом.
	await _stand(4)
	var lying: ToyBall = _ball_at(Vector2(player.global_position.x + 14.0, float(_floor * World.TILE) - ToyBall.RADIUS - 0.5), Vector2.ZERO)
	await wait(0.3)
	player.inv.selected = empty_slot()
	aim(lying.global_position)
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == tr(HUD.HINT_BASKETBALL), 2.0)
	ok("рядом с лежащим мячом подсказка — «забрать мяч», а не «мячик»", hinted
			and String(player.interact_target().get("kind", "")) == Player.ET_BALL, "«%s»" % UI.hud.hint_text)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)
	ok("E у лежащего мяча — забрал: в рюкзаке баскетбольный мяч, а не простой мячик", player.inv.count_of(IDs.I.BASKETBALL) == 1
			and player.inv.count_of(IDs.I.BALL) == 0 and _balls().is_empty())
	while player.inv.count_of(IDs.I.BASKETBALL) > 0:
		player.inv.remove_id(IDs.I.BASKETBALL, 1)
	player.global_position = hoop.global_position + Vector2(-22.0, 8.0 - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	player.inv.selected = empty_slot()
	aim(hoop.global_position)
	await wait(0.5)
	var tg: Dictionary = player.interact_target()
	ok("у кольца подсказка называет счёт и что сделает E", tg.get("node") == hoop
			and String(UI.hud.hint_text).begins_with("Кольцо · попаданий %d · [E] — обнулить счёт" % score0), "«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)
	ok("E — счёт обнулён, герою сказано", score0 > 0 and hoop.score == 0 and note_has("Счёт этого кольца обнулён"), _notes())
	clear_input()


func _saved(hoop: ToyHoop) -> void:
	hoop.turn()
	hoop.score = 7
	var lying: Vector2 = Vector2(float((_hoop_cell().x + 6) * World.TILE) + 8.0, float(_floor * World.TILE) - ToyBall.RADIUS - 0.5)
	_ball_at(lying, Vector2.ZERO)
	await wait(0.3)
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	var recs: Array = (data.get("machines", []) as Array).filter(func(r) -> bool: return String(r.get("kind", "")) == "Hoop")
	ok("в файле кольцо со счётом и стороной", recs.size() == 1 and int(recs[0].get("score", -1)) == 7 and int(recs[0].get("dir", -1)) == 1,
			str(recs))
	var balls: Array = (data.get("items", []) as Array).filter(func(r) -> bool: return int(r.get("id", -1)) == IDs.I.BASKETBALL)
	var plain: Array = (data.get("items", []) as Array).filter(func(r) -> bool: return int(r.get("id", -1)) == IDs.I.BALL)
	ok("мяч в файле — баскетбольный предмет, а не простой мячик", balls.size() == 1 and plain.is_empty(),
			"баскетбольных %d, мячиков %d" % [balls.size(), plain.size()])
	hoop.score = 0
	Save.apply(data)
	await wait(0.4)
	var again: ToyHoop = World.machines.get(_hoop_cell()) as ToyHoop
	ok("после загрузки кольцо на месте: счёт семь, смотрит влево", again != null and again.score == 7 and again.open_side() == -1)
	var lies: bool = false
	for e in Save._item_nodes():
		if int((e as ItemEntity).item_id) == IDs.I.BASKETBALL:
			lies = true
	ok("и мяч лежит там же — баскетбольным предметом", lies and _balls().is_empty())


func _net() -> void:
	var host: ToyHoop = World.machines.get(_hoop_cell()) as ToyHoop
	if host == null:
		ok("кольцо для записи сети есть", false)
		return
	var row: PackedByteArray = host.net_state()
	var client: ToyHoop = ToyHoop.new()
	var read: int = client.apply_net_state(row)
	ok("запись сети несёт счёт и сторону; вошедший в мир клиент попадание не празднует", read == row.size() and client.score == 7
			and client.dir == 1 and client._flash <= 0.0, "байт %d, счёт %d" % [row.size(), client.score])
	host.score = 8
	host.hit_seq = (host.hit_seq + 1) & 0xFF
	client.apply_net_state(host.net_state())
	ok("номер попадания сменился — у клиента «ПОПАЛ!» и новый счёт", client.score == 8 and client._flash > 0.0)
	client.free()
	# Строка мяча в Msg.MOBS: флаг «баскетбольный» доезжает до марионетки клиента.
	var ball: ToyBall = ToyBall.create(Vector2(640.0, 480.0), Vector2(120.0, -200.0))
	ball.basket = true
	var plain: ToyBall = ToyBall.create(Vector2(700.0, 480.0), Vector2.ZERO)
	var bytes: PackedByteArray = NetCodec.encode_mobs([], [ball.net_row(), plain.net_row()])
	var back: Array = NetCodec.decode_mobs(bytes)["stars"]
	var puppet: ToyBall = ToyBall.puppet(Vector2.ZERO, 5)
	puppet.net_apply(back[0])
	var puppet_plain: ToyBall = ToyBall.puppet(Vector2.ZERO, 6)
	puppet_plain.net_apply(back[1])
	ok("строка мяча в сети несёт флаг «баскетбольный»: у клиента он тоже баскетбольный, а мячик — нет", back.size() == 2
			and puppet.basket and puppet.item_id() == IDs.I.BASKETBALL and not puppet_plain.basket and puppet_plain.item_id() == IDs.I.BALL)
	for b in [ball, plain, puppet, puppet_plain]:
		b.free()


# ------------------------------------------------------------------ КОЛЬЦО И СХЕМЫ

## Огонёк светит в стойку кольца, за ней — счётчик: луч идёт сквозь стойку, только пока над щитом
## висит «ПОПАЛ!».
func _schemes() -> void:
	_clear_balls()
	remove_machine(_hoop_cell())
	var c: Vector2i = Vector2i(_x0 + 32, _floor - 1)
	var ember: Ember = put_machine("Ember", c - Vector2i(3, 0), 0) as Ember
	var hoop: ToyHoop = put_machine("Hoop", c, 0) as ToyHoop
	var counter: BeamCounter = put_machine("Counter", c + Vector2i(3, 0), 0) as BeamCounter
	if ember == null or hoop == null or counter == null:
		ok("огонёк, кольцо и счётчик встали в ряд", false)
		return
	ember.add_coal(4)
	await _settle()
	await _settle()
	ok("попадания нет — луч огонька гаснет в стойке, счётчик молчит", World.beams.color_at(c - Vector2i(1, 0)) != 0
			and World.beams.color_at(c + Vector2i(1, 0)) == 0 and counter.value == 0 and not hoop.pulsing(),
			"до кольца %d, за кольцом %d" % [World.beams.color_at(c - Vector2i(1, 0)), World.beams.color_at(c + Vector2i(1, 0))])
	_ball_at(hoop.ring_center() - Vector2(0.0, 20.0), Vector2.ZERO)
	var scored: bool = await wait_until(func() -> bool: return hoop.score == 1, 3.0)
	var lit: bool = await wait_until(func() -> bool: return World.beams.color_at(c + Vector2i(1, 0)) != 0, 1.0)
	ok("попал — пока висит «ПОПАЛ!», луч идёт сквозь стойку", scored and lit and hoop.pulsing(),
			"за кольцом %d" % World.beams.color_at(c + Vector2i(1, 0)))
	ok("счётчик за кольцом считает попадание", await wait_until(func() -> bool: return counter.value == 1, 2.0), "на счётчике %d" % counter.value)
	var dark: bool = await wait_until(func() -> bool:
		return not hoop.pulsing() and World.beams.color_at(c + Vector2i(1, 0)) == 0, Balance.HOOP_FLASH + 2.0)
	ok("«ПОПАЛ!» погас — луч снова гаснет в стойке, на счётчике по-прежнему один", dark and counter.value == 1,
			"за кольцом %d, на счётчике %d" % [World.beams.color_at(c + Vector2i(1, 0)), counter.value])
	_clear_balls()
	_ball_at(hoop.ring_center() - Vector2(0.0, 20.0), Vector2.ZERO)
	ok("второе попадание — на счётчике два, как и над щитом", await wait_until(func() -> bool:
		return hoop.score == 2 and counter.value == 2, 4.0), "кольцо %d, счётчик %d" % [hoop.score, counter.value])
	await wait(Balance.HOOP_FLASH + 0.4)
	_clear_balls()
	for dx in [-3, 0, 3]:
		remove_machine(c + Vector2i(dx, 0))
	await _settle()


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.12)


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
