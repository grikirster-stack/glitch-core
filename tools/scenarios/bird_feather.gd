extends ScenarioBase
## Перо ночной птицы (docs/adr/0025-bird-feather.md): сбил птицу — взмахни пером и летай птичкой.
##  * предмет: в стопке, место "wave:bird", не еда, рецепта и лавки нет, описание и шаги есть;
##  * со сбитой птицы падает перо; первый раз герою говорят, как им взмахнуть, дальше — коротко;
##  * взмах правой кнопкой мыши — где бы ни был курсор: перо потрачено, герой — птичка; зажатая
##    кнопка второго пера не тратит;
##  * птичка летит вверх выше прыжка, висит без клавиш, вбок — со своей скоростью, бег её не
##    ускоряет, стена останавливает;
##  * лапы — крылья: не копает, не строит, сундук не открывает; плашка считает секунды;
##  * урон идёт как котику;
##  * последние секунды рисунок мигает; перо погасло в воздухе — котик опускается на пёрышке
##    и не ушибается, а без пера с той же высоты ушибся бы;
##  * сохранение: записался птичкой — птичкой и загрузился; опускался на пёрышке — опускается.
## Зал вырезан в камне под землёй: ни рельефа, ни деревьев.

const HALL_W: int = 40
const HALL_H: int = 20
## Клеток над полом, с которых котик падает в проверке пёрышка: заметно выше безопасных шести.
const DROP_TILES: int = 14

var _x0: int = 0
var _floor: int = 0


func run() -> void:
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 34, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_item()
	await _drop()
	await _wave()
	await _fly()
	await _paws()
	await _hurt()
	await _fade()
	await _saved()
	_take_all()
	clear_input()
	finish()


# ------------------------------------------------------------------ ПРЕДМЕТ

func _item() -> void:
	var id: int = IDs.I.FEATHER
	ok("перо — предмет: в стопке, не ставится и не естся, им взмахивают", DB.item_defs.has(id)
			and DB.item_place(id) == "wave:bird" and DB.item_max_stack(id) >= 2 and DB.item_food(id) <= 0.0,
			DB.item_place(id))
	var steps: PackedStringArray = ItemNotes.howto(id)
	ok("у пера есть описание, строка «где взять» про птиц и шаги с числом секунд", ItemNotes.about(id) != ""
			and ItemNotes.how_to_get(id).contains("птиц") and steps.size() >= 3
			and " ".join(steps).contains("%d секунд" % int(Balance.FEATHER_TIME)), ItemNotes.how_to_get(id))
	var made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == id:
			made = true
	ok("халявы нет: пера нет ни в рецептах, ни в лавках города", not made and CityShop.deal_of(id).is_empty())
	ok("птичка медленнее бега и опускается на пёрышке медленнее падения «камнем»",
			Balance.FEATHER_SPEED < Player.SPRINT_SPEED and Balance.FEATHER_SPEED > Player.SPEED
			and Balance.FEATHER_FALL < Balance.FALL_FREE_SPEED)


# ------------------------------------------------------------------ ПЕРО С ПТИЦЫ

func _drop() -> void:
	_take_all()
	await _stand(6)
	player.feather_told = false
	UI.hud.clear_notes()
	var first: Bird = _put_bird(player.global_position + Vector2(30.0, -14.0))
	select_empty_slot()
	await _slash(first.global_position)
	ok("взмах сбил птицу", not is_instance_valid(first) or not first.alive)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FEATHER) == Balance.BIRD_FEATHERS, 4.0)
	ok("со сбитой птицы упало перо и попало в рюкзак", got, "перьев %d" % player.inv.count_of(IDs.I.FEATHER))
	ok("первый раз герою сказано, как взмахнуть пером", note_has("С птицы упало перо") and note_has("взмахни")
			and player.feather_told, _notes())
	UI.hud.clear_notes()
	var second: Bird = _put_bird(player.global_position + Vector2(-30.0, -14.0))
	select_empty_slot()
	await wait(0.5)
	await _slash(second.global_position)
	got = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FEATHER) == 2 * Balance.BIRD_FEATHERS, 4.0)
	ok("вторая птица — второе перо, а строка уже короткая", got and note_has("С птицы упало перо!")
			and not note_has("взмахни"), _notes())
	ok("элитры с птицы без удачи не падают — как и раньше", player.inv.count_of(IDs.I.ELYTRA) == 0)


# ------------------------------------------------------------------ ВЗМАХ

func _wave() -> void:
	await _stand(6)
	var slot: int = _give_feathers(3)
	player.inv.selected = slot
	UI.hud.clear_notes()
	var turns: int = player.bird_turns
	# Курсор далеко за досягаемостью лап: перу клетка не нужна.
	aim(player.global_position + Vector2(260.0, -120.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_bird(), 1.0)
	ok("взмах правой кнопкой мыши — и герой птичка, куда бы ни смотрел курсор", became and player.flying
			and player.bird_turns == turns + 1, "птичка %s" % player.is_bird())
	ok("перо потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.FEATHER) == 2
			and player.bird_t > Balance.FEATHER_TIME - 1.0 and player.bird_t <= Balance.FEATHER_TIME,
			"перьев %d, осталось %.1f с" % [player.inv.count_of(IDs.I.FEATHER), player.bird_t])
	ok("герою сказано, что он птичка и как лететь", note_has("Ты птичка") and note_has("W, A, S, D"), _notes())
	# Кнопка зажата до самого конца срока: второе перо само не взмахнёт.
	player.bird_t = 0.4
	await wait_until(func() -> bool: return not player.is_bird(), 2.0)
	await wait(0.6)
	ok("кнопка зажата, перо погасло — второе перо не потрачено, котик не птичка", not player.is_bird()
			and player.inv.count_of(IDs.I.FEATHER) == 2, "перьев %d" % player.inv.count_of(IDs.I.FEATHER))
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	# Новое нажатие — новый взмах.
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait_until(func() -> bool: return player.is_bird(), 1.0)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("отпустил и нажал снова — второй взмах", player.is_bird() and player.inv.count_of(IDs.I.FEATHER) == 1)
	# Птичке перо в лапе ни к чему: взмах, пока летишь, его не тратит.
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	ok("птичка пером не взмахивает: оно цело, срок не начался заново", player.inv.count_of(IDs.I.FEATHER) == 1
			and player.bird_t < Balance.FEATHER_TIME - 0.3, "осталось %.1f с" % player.bird_t)


# ------------------------------------------------------------------ ПОЛЁТ

func _fly() -> void:
	await _bird_at(4)
	var floor_y: float = player.global_position.y
	hold(KEY_W)
	await wait(1.0)
	release(KEY_W)
	var rise: float = (floor_y - player.global_position.y) / float(World.TILE)
	ok("вверх птичка летит выше прыжка: клеток %d за секунду" % int(rise), rise >= 7.0, "%.1f" % rise)
	await wait(0.5)
	var hang_y: float = player.global_position.y
	await wait(0.8)
	ok("без клавиш птичка висит на месте", absf(player.global_position.y - hang_y) < 2.0 and player.vel.length() < 2.0,
			"сдвиг %.1f px" % absf(player.global_position.y - hang_y))
	hold(KEY_D)
	await wait(0.6)
	var x1: float = player.global_position.x
	var t1: float = now()
	await wait(0.8)
	var speed: float = (player.global_position.x - x1) / (now() - t1)
	ok("вбок — со скоростью пера: быстрее шага, медленнее бега", absf(speed - Balance.FEATHER_SPEED) < 12.0, "%.0f px/с" % speed)
	hold(KEY_SHIFT)
	await wait(0.3)
	var x2: float = player.global_position.x
	var t2: float = now()
	await wait(0.6)
	var run_speed: float = (player.global_position.x - x2) / (now() - t2)
	ok("бег птичку не ускоряет", absf(run_speed - Balance.FEATHER_SPEED) < 12.0, "%.0f px/с" % run_speed)
	release(KEY_SHIFT)
	# До правой стены зала и в неё.
	await wait(2.5)
	var wall_x: float = float((_x0 + HALL_W) * World.TILE)
	ok("стена птичку останавливает", player.global_position.x < wall_x - Player.SIZE.x * 0.5 + 0.5
			and player.global_position.x > wall_x - Player.SIZE.x * 0.5 - 4.0, "x %.1f, стена %.1f" % [player.global_position.x, wall_x])
	release(KEY_D)
	await wait(0.2)


# ------------------------------------------------------------------ ЛАПЫ — КРЫЛЬЯ

func _paws() -> void:
	# Птичка висит у правой стены: стена в досягаемости лап.
	await _bird_at(HALL_W - 2, 3)
	var wall: Vector2i = Vector2i(_x0 + HALL_W, _floor - 4)
	aim(World.cell_to_world(wall))
	select_empty_slot()
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(1.2)
	var dug: float = player.mining_progress
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("птичка не копает: стена цела, полоска копки пуста", World.get_tile_v(wall) == IDs.T.STONE and dug <= 0.0,
			"копка %.2f" % dug)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.PLANKS, 4)
	player.inv.selected = slot
	var free: Vector2i = Vector2i(_x0 + HALL_W - 1, _floor - 6)
	aim(World.cell_to_world(free))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.4)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("птичка не строит: клетка пуста, доски целы", World.get_tile_v(free) == IDs.T.AIR
			and player.inv.count_of(IDs.I.PLANKS) == 4)
	player.inv.slots[slot] = ItemStack.new()
	# Сундук на полу: птичка у самой крышки, E молчит.
	var chest_cell: Vector2i = Vector2i(_x0 + HALL_W - 6, _floor - 1)
	put_machine("Chest", chest_cell, 0)
	await _bird_at(HALL_W - 7, 1)
	aim(World.cell_to_world(chest_cell))
	await wait(0.4)
	ok("плашка считает секунды птички, а не зовёт к сундуку", UI.hud.hint_text.contains("Ты птичка")
			and UI.hud.hint_text.contains("%d" % ceili(player.bird_t)), UI.hud.hint_text)
	hold(KEY_E)
	await wait(0.4)
	release(KEY_E)
	ok("птичка сундук не открывает", not UI.blocking() and player.is_bird())
	# Котиком — открывает: перо гаснет, E по тому же сундуку.
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird() and player.on_ground, 3.0)
	await wait(0.3)
	hold(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return UI.blocking(), 1.5)
	release(KEY_E)
	ok("котиком тот же сундук открывается", opened)
	UI.panel.close()
	await wait(0.2)
	remove_machine(chest_cell)


# ------------------------------------------------------------------ УРОН

func _hurt() -> void:
	await _bird_at(10, 4)
	player.invuln = 0.0
	var hp0: float = player.hp
	player.damage(10.0, Vector2.ZERO, "test")
	ok("урон птичке идёт как котику", is_equal_approx(player.hp, hp0 - 10.0) and player.is_bird(), "%.1f → %.1f" % [hp0, player.hp])
	player.hp = Player.MAX_HP


# ------------------------------------------------------------------ ПЕРО ГАСНЕТ

func _fade() -> void:
	await _bird_at(20, DROP_TILES)
	ok("пока до конца далеко, рисунок не мигает", not player.bird_blinks())
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	UI.hud.clear_notes()
	player.bird_t = Balance.FEATHER_WARN + 0.2
	var seen: Dictionary = {"bird": 0, "cat": 0}
	var t0: float = now()
	while player.is_bird() and now() - t0 < Balance.FEATHER_WARN + 2.0:
		if player.bird_t <= Balance.FEATHER_WARN:
			seen["cat" if player.bird_blinks() else "bird"] += 1
		await wait(0.05)
	ok("последние секунды рисунок мигает: то птичка, то котик", int(seen["bird"]) >= 5 and int(seen["cat"]) >= 5, str(seen))
	var height: float = (float(_floor * World.TILE) - player.global_position.y) / float(World.TILE)
	ok("перо погасло высоко в воздухе: котик опускается на пёрышке", not player.is_bird() and player.feather_fall
			and not player.flying and height > float(Balance.FALL_SAFE_TILES) + 4.0, "высота %.1f клеток" % height)
	ok("герою сказано, что перо погасло и пёрышко опустит мягко", note_has("Перо погасло") and note_has("Пёрышко"), _notes())
	var fall: Dictionary = {"max": 0.0}
	var landed: bool = await wait_until(func() -> bool:
		fall["max"] = maxf(float(fall["max"]), player.vel.y)
		return player.on_ground, 12.0)
	ok("на пёрышке котик опускается не быстрее FEATHER_FALL", landed and float(fall["max"]) <= Balance.FEATHER_FALL + 0.5
			and float(fall["max"]) > Balance.FEATHER_FALL * 0.8, "%.0f px/с" % float(fall["max"]))
	await wait(0.2)
	ok("сел и не ушибся: здоровье полное, пёрышко убрано", is_equal_approx(player.hp, Player.MAX_HP) and not player.feather_fall,
			"здоровье %.1f" % player.hp)
	# Без пера с той же высоты котик ушибается.
	player.global_position = _stand_at(_x0 + 20, _floor) - Vector2(0.0, float(DROP_TILES * World.TILE))
	player.vel = Vector2.ZERO
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 6.0)
	await wait(0.1)
	ok("а без пера с той же высоты котик ушибается", player.hp < Player.MAX_HP - 10.0, "здоровье %.1f" % player.hp)
	player.hp = Player.MAX_HP
	# Перо погасло у самой земли — птичка просто села.
	await _bird_at(20, 0)
	UI.hud.clear_notes()
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird(), 1.0)
	ok("погасло у земли — про пёрышко не говорят", note_has("Перо погасло") and not note_has("Пёрышко") and not player.feather_fall,
			_notes())


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saved() -> void:
	await _bird_at(12, 8)
	var left: float = player.bird_t
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird(), 1.0)
	Save.apply(data)
	await wait(0.3)
	ok("записался птичкой — птичкой и загрузился, с тем же остатком", player.is_bird() and player.flying
			and absf(player.bird_t - left) < 1.0, "было %.1f, стало %.1f" % [left, player.bird_t])
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird(), 1.0)
	await wait(0.3)
	ok("перо погасло — котик опускается на пёрышке", player.feather_fall and not player.on_ground)
	data = Save.decode(Save.encode(Save.gather()))
	Save.apply(data)
	await wait(0.2)
	ok("записался на пёрышке — на пёрышке и загрузился", player.feather_fall and not player.is_bird())
	await wait_until(func() -> bool: return player.on_ground, 12.0)
	await wait(0.2)
	ok("и сел не ушибшись", is_equal_approx(player.hp, Player.MAX_HP) and not player.feather_fall, "здоровье %.1f" % player.hp)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Поставить героя на пол зала в k клетках от его левой стены и дождаться, пока встанет.
func _stand(k: int) -> void:
	clear_input()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = _stand_at(_x0 + k, _floor)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


func _stand_at(x: int, floor_row: int) -> Vector2:
	return Vector2(float(x * World.TILE) + 8.0, float(floor_row * World.TILE) - Player.SIZE.y * 0.5 - 0.5)


## Герой — птичка с полным сроком, висит в k клетках от левой стены и в up клетках над полом.
func _bird_at(k: int, up: int = 0) -> void:
	await _stand(k)
	player.bird_begin()
	player.global_position = _stand_at(_x0 + k, _floor) - Vector2(0.0, float(up * World.TILE))
	player.vel = Vector2.ZERO
	await wait(0.2)


## Ночная птица в точке at: стоит на месте, элитр с неё не будет.
func _put_bird(at: Vector2) -> Bird:
	var bird: Bird = Bird.create(at, 1)
	World.add_world_node(bird)
	bird.global_position = at
	bird.set_physics_process(false)
	bird.rng.seed = _seed_where(func(x: float) -> bool: return x >= Balance.BIRD_DROP_ELYTRA)
	return bird


## Взмах лапой в точку at.
func _slash(at: Vector2) -> void:
	aim(at)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)


## Сид ГСЧ, у которого первое randf() удовлетворяет условию.
func _seed_where(cond: Callable) -> int:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	for s in range(1, 5000):
		r.seed = s
		if cond.call(r.randf()):
			return s
	return 1


## Перья в пустой ячейке хотбара; возвращает её номер.
func _give_feathers(n: int) -> int:
	_take_all()
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.FEATHER, n)
	return slot


## Убрать перья, элитры и доски из рюкзака.
func _take_all() -> void:
	for id in [IDs.I.FEATHER, IDs.I.ELYTRA, IDs.I.PLANKS]:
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
