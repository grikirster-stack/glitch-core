extends ScenarioBase
## Звёздочка ниндзя в лапах (docs/cats.md, «Враги-котики»). Дети: «возможность поднять
## звёздочку, которую выкинул ниндзя: если она попадает во что-то, она ещё какое-то время
## в объекте, и её можно поднять — ну и потом использовать её».
##  * звёздочка ниндзя, попав в стену, не гаснет, а торчит в ней предметом: не падает,
##    издалека в лапы не летит, герою рядом говорят, что её можно забрать;
##  * подошёл вплотную — она в рюкзаке; плашка HUD со звёздочкой в лапе говорит, как бросить;
##  * ПКМ бросает её в сторону курсора: одна — «чары треснули», вторая — ниндзя расколдован;
##    удержание очередью не бросает; тень она ранит, ночную птицу сбивает, героя не трогает;
##  * мимо — втыкается снова, и её опять можно забрать; стены на пути нет (бросок в небо) —
##    падает обычным предметом, и её тоже можно подобрать;
##  * торчит недолго: в конце срока мигает и рассыпается; выкопали клетку под ней — падает
##    обычным предметом; разом в мире торчит не больше Balance.STAR_STUCK_MAX;
##  * от резины звёздочка героя отскакивает и остаётся его звёздочкой;
##  * сеть и сохранение: «воткнута» едет флагом записи предмета, в файл она идёт обычным
##    предметом (после загрузки упадёт, а не повиснет у стены);
##  * телефон: со звёздочкой в лапе — режим «бросить», тап куда угодно бросает туда.

## Площадка в небе: пол в ряду P, каменные стены слева (клетка 0) и справа (клетка W).
const P: int = 30
const TILE: float = 16.0
const W: int = 30

var bx: int = 0
var top: float = float(P) * TILE


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_data()
	_build()
	await _stick()
	await _pickup()
	await _throw()
	await _foes()
	await _again()
	await _open_air()
	await _expire()
	await _rubber()
	_net_and_save()
	await _touch()
	_cleanup()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ И ПЛОЩАДКА

func _data() -> void:
	ok("звёздочка ниндзя — предмет: в стопке, не ставится, а бросается", DB.item_defs.has(IDs.I.NINJA_STAR)
			and DB.item_place(IDs.I.NINJA_STAR).begins_with("throw:") and DB.item_max_stack(IDs.I.NINJA_STAR) >= 10
			and DB.item_food(IDs.I.NINJA_STAR) <= 0.0 and World.seed_kind(IDs.I.NINJA_STAR) == "")
	ok("у неё есть описание, шаги «как пользоваться» и строка «где взять»", ItemNotes.about(IDs.I.NINJA_STAR) != ""
			and ItemNotes.howto(IDs.I.NINJA_STAR).size() >= 3 and ItemNotes.how_to_get(IDs.I.NINJA_STAR).contains("воткнулась"),
			ItemNotes.how_to_get(IDs.I.NINJA_STAR))
	ok("бросок слабее взмаха, но ниндзя расколдуют две звёздочки, а птицу сбивает одна",
			Balance.STAR_THROW_DMG < 38.0 and Balance.STAR_THROW_DMG * 2.0 >= Balance.NINJA_HP
			and Balance.STAR_THROW_DMG < Balance.NINJA_HP and Balance.STAR_THROW_DMG >= Balance.BIRD_HP
			and Balance.STAR_THROW_DMG < Balance.SHURIKEN_REFLECT_DMG)
	ok("воткнувшаяся звёздочка ждёт героя ближе, чем притягивается обычный предмет",
			Balance.STAR_PICK_DIST < ItemEntity.MAGNET_DIST and Balance.STAR_PICK_DIST > ItemEntity.PICKUP_DIST
			and Balance.STAR_STUCK_TIME > Balance.STAR_STUCK_WARN and Balance.STAR_STUCK_TIME < ItemEntity.LIFETIME)


func _build() -> void:
	bx = World.beacon_cell.x + 30
	if World.village_cell.x >= 0 and absi(World.village_cell.x - (bx + 15)) < 90:
		bx = World.beacon_cell.x - 70
	clear_box(Vector2i(bx - 6, 0), W + 13, P + 6)
	for x in range(bx, bx + W + 1):
		World.set_tile(x, P, IDs.T.STONE)
	_wall(0, IDs.T.STONE)
	_wall(W, IDs.T.STONE)


## Стена из тайла id над клеткой col площадки: пять клеток вверх от пола.
func _wall(col: int, id: int) -> void:
	for dy in range(1, 6):
		World.set_tile(bx + col, P - dy, id)


## Середина клетки col площадки по x, px.
func _cx(col: int) -> float:
	return float(bx + col) * TILE + 8.0


## Поставить героя стоять на площадке в точке x и дождаться земли.
func _stand_x(x: float) -> void:
	release_all()
	release_mouse(MOUSE_BUTTON_RIGHT)
	player.global_position = Vector2(x, top - 11.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Звёздочки, что сейчас торчат в стенах.
func _pins() -> Array:
	var out: Array = []
	for e in ItemEntity._pins:
		if is_instance_valid(e) and not e.is_queued_for_deletion() and e.pinned:
			out.append(e)
	return out


func _stars() -> int:
	return player.inv.count_of(IDs.I.NINJA_STAR)


## Летящие звёздочки (не помеченные к удалению).
func _flying() -> Array:
	var out: Array = []
	for s in get_tree().get_nodes_in_group("shuriken"):
		if is_instance_valid(s) and not s.is_queued_for_deletion():
			out.append(s)
	return out


## Звёздочка ниндзя летит из точки from со скоростью v (как из лапки ниндзя).
func _ninja_star(from: Vector2, v: Vector2) -> Shuriken:
	var s: Shuriken = Shuriken.create(from, v, null)
	World.add_world_node(s)
	s.global_position = from
	return s


## Взять звёздочку в лапу и бросить в точку at: нажать ПКМ и отпустить. Перед нажатием —
## пара кадров с отпущенной кнопкой: иначе для героя это то же удержание, а не новый бросок.
func _throw_at(at: Vector2) -> void:
	release_mouse(MOUSE_BUTTON_RIGHT)
	player.inv.selected = slot_of(IDs.I.NINJA_STAR)
	aim(at)
	await wait(0.06)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.05)


# ------------------------------------------------------------------ ВОТКНУЛАСЬ

func _stick() -> void:
	# Герой в стороне, но в пределах «рядом»: до правой стены шесть клеток.
	await _stand_x(_cx(W - 6))
	var y: float = top - 22.0
	var star: Shuriken = _ninja_star(Vector2(_cx(W - 4), y), Vector2(Balance.SHURIKEN_SPEED, 0.0))
	var sid: int = star.get_instance_id()
	var stuck: bool = await wait_until(func() -> bool: return not is_instance_id_valid(sid) and _pins().size() == 1, 3.0)
	var pins: Array = _pins()
	ok("звёздочка ниндзя попала в стену — и торчит в ней предметом", stuck and pins.size() == 1
			and int(pins[0].item_id) == IDs.I.NINJA_STAR and int(pins[0].count) == 1 and _flying().is_empty(),
			"торчит %d, летит %d" % [pins.size(), _flying().size()])
	if pins.is_empty():
		return
	var e: ItemEntity = pins[0]
	var wall_x: float = float(bx + W) * TILE
	ok("торчит у самой стены, в клетке стены", absf(e.global_position.x - wall_x) <= 6.0
			and e.pin_cell == Vector2i(bx + W, int(floor(y / TILE))) and World.is_solid_cell(e.pin_cell),
			"x %.1f, стена %.1f, клетка %s" % [e.global_position.x, wall_x, str(e.pin_cell)])
	ok("герою рядом сказали, что её можно забрать", note_has("Звёздочка воткнулась рядом"))
	var was: Vector2 = e.global_position
	await wait(0.8)
	ok("не падает и не качается: висит, где воткнулась", is_instance_valid(e) and e.pinned
			and e.global_position.distance_to(was) < 0.01 and e.position.distance_to(was) < 0.01)
	# Обычный предмет с такого расстояния уже летел бы в лапы.
	await _stand_x(e.global_position.x - 50.0)
	await wait(1.0)
	ok("издалека (ближе %d px, но дальше %d) в лапы не летит" % [int(ItemEntity.MAGNET_DIST), int(Balance.STAR_PICK_DIST)],
			is_instance_valid(e) and e.pinned and not e.magnet and _stars() == 0
			and e.global_position.distance_to(player.global_position) < ItemEntity.MAGNET_DIST,
			"до героя %.0f px" % (e.global_position.distance_to(player.global_position) if is_instance_valid(e) else -1.0))


# ------------------------------------------------------------------ ПОДОБРАЛ

func _pickup() -> void:
	var pins: Array = _pins()
	if pins.is_empty():
		ok("для подбора нужна воткнувшаяся звёздочка", false)
		return
	var e: ItemEntity = pins[0]
	UI.hud.clear_notes()
	await _stand_x(e.global_position.x - 12.0)
	var got: bool = await wait_until(func() -> bool: return _stars() == 1, 2.0)
	ok("подошёл вплотную — звёздочка в рюкзаке", got and _pins().is_empty(), "звёздочек %d" % _stars())
	ok("первая находка: одна строка, что с ней делать", note_has("Звёздочка ниндзя — возьми в лапу и брось"))
	# Плашка: звёздочка в лапе — как бросить; на телефоне — своими словами.
	player.inv.selected = slot_of(IDs.I.NINJA_STAR)
	aim(player.global_position + Vector2(-60.0, -40.0))
	ok("плашка HUD со звёздочкой в лапе говорит, как бросить", await wait_until(func() -> bool:
		return UI.hud.hint_text == HUD.HINT_THROW, 3.0), "«%s»" % UI.hud.hint_text)
	ok("на телефоне — про тап, без слов мыши", String(UI.hud._touch_hint(HUD.HINT_THROW)) == HUD.TOUCH_THROW
			and not HUD.TOUCH_THROW.contains("ПКМ") and HUD.TOUCH_THROW.to_lower().contains("тап"))
	clear_input()


# ------------------------------------------------------------------ БРОСОК

## Заколдованный ниндзя на площадке в точке x: стоит, сам ничего не делает.
func _ninja_at(x: float) -> NinjaCat:
	var n: NinjaCat = NinjaCat.create(Vector2(x, top - 11.5), 7)
	World.add_world_node(n)
	n.set_physics_process(false)
	return n


func _throw() -> void:
	await _stand_x(_cx(15))
	player.inv.add(IDs.I.NINJA_STAR, 3)
	var ninja: NinjaCat = _ninja_at(_cx(15) + 110.0)
	UI.hud.clear_notes()
	var n0: int = _stars()
	var thrown0: int = player.stars_thrown
	var freed0: int = Game.ninjas_freed
	var hp0: float = player.hp
	player.invuln = 0.0
	player.inv.selected = slot_of(IDs.I.NINJA_STAR)
	aim(ninja.global_position)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.08)
	var fly: Array = _flying()
	ok("ПКМ со звёздочкой в лапе — бросок: звёздочка ушла из рюкзака и летит", player.stars_thrown == thrown0 + 1
			and _stars() == n0 - 1 and fly.size() == 1, "брошено %d, в рюкзаке %d, летит %d" % [
			player.stars_thrown - thrown0, _stars(), fly.size()])
	if not fly.is_empty():
		var s: Shuriken = fly[0]
		ok("летит золотой в сторону курсора быстрее звёздочки ниндзя", s.thrown and s.reflected and s.hitter == player
				and s.vel.x > 0.0 and absf(s.vel.length() - Balance.STAR_THROW_SPEED) < 1.0
				and Balance.STAR_THROW_SPEED > Balance.SHURIKEN_SPEED, str(s.vel))
	# Держим ПКМ дольше перезарядки броска: очереди нет.
	await wait(Balance.STAR_THROW_CD * 2.0 + 0.2)
	ok("удержание ПКМ очередью не бросает", player.stars_thrown == thrown0 + 1 and _stars() == n0 - 1,
			"брошено %d" % (player.stars_thrown - thrown0))
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("первая звёздочка: чары треснули, котик ещё заколдован", await wait_until(func() -> bool:
		return ninja.cracked(), 2.0) and ninja.alive and Game.ninjas_freed == freed0 and note_has("Чары треснули"),
			"здоровье ниндзя %.0f" % ninja.hp)
	ok("своя звёздочка героя не ранит", player.hp >= hp0 - 0.01, "%.0f → %.0f" % [hp0, player.hp])
	ok("попавшая звёздочка потрачена: в стене её нет", await wait_until(func() -> bool:
		return _flying().is_empty(), 2.0) and _pins().is_empty())
	# Раненый ниндзя ушёл дымовым шагом — вторую бросаем туда, где он теперь.
	await _throw_at(ninja.global_position)
	ok("вторая звёздочка — котик расколдован", await wait_until(func() -> bool:
		return Game.ninjas_freed == freed0 + 1, 2.5) and not ninja.alive and ninja.state == NinjaCat.St.FREED,
			"расколдовано %d" % (Game.ninjas_freed - freed0))
	player.invuln = 1.0e9
	if is_instance_valid(ninja):
		ninja.queue_free()
	await wait(0.2)


# ------------------------------------------------------------------ ТЕНЬ И ПТИЦА

func _foes() -> void:
	await _stand_x(_cx(15))
	if _stars() < 2:
		player.inv.add(IDs.I.NINJA_STAR, 2 - _stars())
	# Тень: стоит на месте (ИИ выключен), звёздочка снимает с неё STAR_THROW_DMG.
	var ph: Node = spawn_phantom_at(player.global_position + Vector2(-90.0, -2.0), "echo")
	ok("для проверки нужна тень", ph != null)
	if ph != null:
		ph.set_physics_process(false)
		ph.set_process(false)
		(ph as Node2D).global_position = player.global_position + Vector2(-90.0, -2.0)
		var hp_ph: float = float(ph.hp)
		await _throw_at((ph as Node2D).global_position)
		ok("звёздочка ранит тень на %d" % int(Balance.STAR_THROW_DMG), await wait_until(func() -> bool:
			return not is_instance_valid(ph) or float(ph.hp) <= hp_ph - Balance.STAR_THROW_DMG + 0.01, 2.0),
				"%.0f → %.0f" % [hp_ph, float(ph.hp) if is_instance_valid(ph) else -1.0])
		if is_instance_valid(ph):
			ph.queue_free()
	await wait(Balance.STAR_THROW_CD + 0.1)
	# Ночная птица высоко над героем: взмахом не достать, звёздочкой — можно.
	var bird: Bird = Bird.create(player.global_position + Vector2(70.0, -96.0), 5)
	World.add_world_node(bird)
	bird.set_physics_process(false)
	var bid: int = bird.get_instance_id()
	ok("птица вне досягаемости взмаха", bird.global_position.distance_to(player.global_position) > Player.REACH)
	await _throw_at(bird.global_position)
	ok("звёздочка сбивает ночную птицу", await wait_until(func() -> bool:
		return not is_instance_id_valid(bid) or not (instance_from_id(bid) as Bird).alive, 2.0))
	if is_instance_id_valid(bid):
		instance_from_id(bid).queue_free()
	await wait(0.2)


# ------------------------------------------------------------------ МИМО — И СНОВА В ЛАПЫ

func _again() -> void:
	await _stand_x(_cx(15))
	for e in _pins():
		e.queue_free()
	await wait(0.1)
	if _stars() < 1:
		player.inv.add(IDs.I.NINJA_STAR, 1)
	var n0: int = _stars()
	# В левую стену, на высоте груди.
	await _throw_at(Vector2(_cx(0), player.global_position.y - 4.0))
	var stuck: bool = await wait_until(func() -> bool: return _pins().size() == 1 and _flying().is_empty(), 3.0)
	var pins: Array = _pins()
	ok("мимо врагов — звёздочка героя воткнулась в стену и ждёт", stuck and _stars() == n0 - 1
			and pins.size() == 1 and absf(pins[0].global_position.x - float(bx + 1) * TILE) <= 6.0,
			"торчит %d, в рюкзаке %d" % [pins.size(), _stars()])
	if pins.is_empty():
		return
	await _stand_x(pins[0].global_position.x + 12.0)
	ok("её снова можно забрать: звёздочка не одноразовая", await wait_until(func() -> bool:
		return _stars() == n0, 2.0) and _pins().is_empty(), "в рюкзаке %d" % _stars())


## Бросок в небо поверх стены: стены на пути нет — звёздочка не исчезает, а падает обычным
## предметом (плейтест 21.12: «почему сурикены нельзя поднять»).
func _open_air() -> void:
	await _stand_x(_cx(15))
	for e in _pins():
		e.queue_free()
	await wait(0.1)
	if _stars() < 1:
		player.inv.add(IDs.I.NINJA_STAR, 1)
	var n0: int = _stars()
	await _throw_at(Vector2(_cx(15) + 160.0, top - 190.0))
	var fell: bool = await wait_until(func() -> bool:
		return _flying().is_empty() and _loose_stars().size() == 1, Balance.STAR_THROW_LIFE + 2.0)
	var landed: Array = _loose_stars()
	ok("звёздочка, не встретившая стены, не исчезла, а упала обычным предметом", fell and _stars() == n0 - 1
			and _pins().is_empty(), "лежит %d, в рюкзаке %d" % [landed.size(), _stars()])
	if landed.is_empty():
		return
	# Подбираем там, где стоит герой: куда она упала за площадкой, не важно.
	var e: ItemEntity = landed[0]
	e.global_position = player.global_position + Vector2(18.0, -6.0)
	e.grounded = false
	ok("упавшую звёздочку можно подобрать", await wait_until(func() -> bool:
		return _stars() == n0, 3.0) and _loose_stars().is_empty(), "в рюкзаке %d" % _stars())


## Звёздочки, что лежат обычными предметами (не воткнуты).
func _loose_stars() -> Array:
	var out: Array = []
	for node in get_tree().current_scene.get_children():
		if node is ItemEntity and not node.is_queued_for_deletion() and not (node as ItemEntity).pinned \
				and (node as ItemEntity).item_id == IDs.I.NINJA_STAR:
			out.append(node)
	return out


# ------------------------------------------------------------------ СРОК, КОПКА, ПРЕДЕЛ

func _expire() -> void:
	await _stand_x(_cx(15))
	# Торчит недолго: мигает и рассыпается.
	var y: float = top - 40.0
	var cell: Vector2i = Vector2i(bx + W, int(floor(y / TILE)))
	var e: ItemEntity = ItemEntity.pin(IDs.I.NINJA_STAR, Vector2(float(bx + W) * TILE - 2.0, y), cell)
	ok("свежая звёздочка не мигает, срок — %d с" % int(Balance.STAR_STUCK_TIME), not e.is_warning()
			and is_equal_approx(e.life_time(), Balance.STAR_STUCK_TIME) and e.time_left() > Balance.STAR_STUCK_WARN)
	e.age = Balance.STAR_STUCK_TIME - Balance.STAR_STUCK_WARN + 0.2
	await wait(0.2)
	ok("в конце срока мигает", is_instance_valid(e) and e.is_warning() and e.pinned)
	e.age = Balance.STAR_STUCK_TIME - 0.15
	var eid: int = e.get_instance_id()
	ok("срок вышел — рассыпалась", await wait_until(func() -> bool: return not is_instance_id_valid(eid), 1.5)
			and _pins().is_empty())
	# Клетку, в которой сидит звёздочка, выкопали — падает обычным предметом. Клетка —
	# одинокий камень в воздухе: звёздочка торчит из него снизу, под ней до пола пусто.
	var lone: Vector2i = Vector2i(bx + 8, P - 4)
	World.set_tile(lone.x, lone.y, IDs.T.STONE)
	y = float(lone.y + 1) * TILE + 1.0
	e = ItemEntity.pin(IDs.I.NINJA_STAR, Vector2(float(lone.x) * TILE + 8.0, y), lone)
	await wait(0.4)
	ok("пока клетка цела — торчит", is_instance_valid(e) and e.pinned and absf(e.global_position.y - y) < 0.01)
	World.set_tile(lone.x, lone.y, IDs.T.AIR)
	var fell: bool = await wait_until(func() -> bool: return is_instance_valid(e) and not e.pinned and e.grounded, 4.0)
	ok("клетку выкопали — звёздочка упала и лежит обычным предметом", fell and is_instance_valid(e)
			and e.global_position.y > y + 24.0 and is_equal_approx(e.life_time(), ItemEntity.LIFETIME) and _pins().is_empty(),
			"y %.0f → %.0f" % [y, e.global_position.y if is_instance_valid(e) else -1.0])
	if is_instance_valid(e):
		e.queue_free()
	# Предел: отряд ниндзя не оставляет в стенах сотню звёздочек.
	for k in Balance.STAR_STUCK_MAX + 5:
		ItemEntity.pin(IDs.I.NINJA_STAR, Vector2(_cx(2) + float(k) * 9.0, top - 2.0), Vector2i(bx + 2 + k * 9 / 16, P))
	await wait(0.1)
	ok("разом торчит не больше %d: старые рассыпаются" % Balance.STAR_STUCK_MAX,
			_pins().size() == Balance.STAR_STUCK_MAX and ItemEntity.pinned_count() == Balance.STAR_STUCK_MAX,
			"торчит %d" % _pins().size())
	for q in _pins():
		q.queue_free()
	await wait(0.1)


# ------------------------------------------------------------------ РЕЗИНА

func _rubber() -> void:
	await _stand_x(_cx(15))
	_wall(W, IDs.T.RUBBER)
	# Каменная стенка за спиной героя: от резины до неё звёздочке хватает срока полёта.
	_wall(8, IDs.T.STONE)
	if _stars() < 1:
		player.inv.add(IDs.I.NINJA_STAR, 1)
	await _throw_at(Vector2(_cx(W), player.global_position.y - 4.0))
	var fly: Array = _flying()
	var s: Shuriken = fly[0] if not fly.is_empty() else null
	var back: bool = await wait_until(func() -> bool: return is_instance_valid(s) and s.bounces >= 1, 3.0)
	ok("от резины звёздочка героя отскакивает и остаётся его звёздочкой", back and is_instance_valid(s)
			and s.thrown and s.vel.x < 0.0, "отскоков %d" % (s.bounces if is_instance_valid(s) else -1))
	ok("а в каменную стену напротив — втыкается", await wait_until(func() -> bool:
		return _pins().size() == 1 and _flying().is_empty(), 4.0), "торчит %d" % _pins().size())
	_wall(W, IDs.T.STONE)
	_wall(8, IDs.T.AIR)
	for q in _pins():
		q.queue_free()
	await wait(0.1)


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _net_and_save() -> void:
	var cell: Vector2i = Vector2i(bx + W, P - 2)
	var at: Vector2 = Vector2(float(bx + W) * TILE - 2.0, top - 24.0)
	var e: ItemEntity = ItemEntity.pin(IDs.I.NINJA_STAR, at, cell)
	var rec: PackedByteArray = e.net_record()
	var puppet: ItemEntity = ItemEntity.new()
	var applied: bool = puppet.net_apply(rec, [])
	ok("сеть: «воткнута» едет флагом записи предмета, марионетка её не роняет", applied
			and rec.size() == ItemEntity.NET_RECORD_BYTES and (int(rec[11]) & ItemEntity.NIF_PINNED) != 0
			and puppet.pinned and puppet.grounded and int(puppet.item_id) == IDs.I.NINJA_STAR
			and is_equal_approx(puppet.life_time(), Balance.STAR_STUCK_TIME))
	puppet.free()
	var saved: bool = false
	var hangs: bool = false
	for it in Save._items_state():
		if int(it.get("id", 0)) == IDs.I.NINJA_STAR and Vector2(it.get("pos", Vector2.ZERO)).distance_to(at) < 1.0:
			saved = true
			hangs = bool(it.get("grounded", true))
	ok("сохранение: воткнутая звёздочка в файле — обычный предмет, после загрузки упадёт", saved and not hangs)
	e.queue_free()


# ------------------------------------------------------------------ ТЕЛЕФОН

func _touch() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорное управление есть", tc != null)
	if tc == null:
		return
	await _stand_x(_cx(15))
	clear_input()
	if _stars() < 1:
		player.inv.add(IDs.I.NINJA_STAR, 1)
	player.inv.selected = slot_of(IDs.I.NINJA_STAR)
	tc.set_enabled(true)
	# Тап по ячейке хотбара со звёздочкой включает «строить» — у неё это «бросить».
	tc.build_mode = DB.item_place(player.inv.selected_stack().id) != ""
	if player.camera != null:
		player.camera.reset_smoothing()
		player.camera.global_position = player.global_position
		player.camera.force_update_scroll()
	await wait(0.3)
	var far: Vector2 = player.global_position + Vector2(170.0, -70.0)
	var t: Dictionary = tc.place_target(player, far)
	ok("звёздочка в лапе: режим «бросить», цель — точка тапа, хоть и дальше радиуса", tc.build_mode and player.throws_in_hand()
			and not t.is_empty() and Vector2(t["point"]).distance_to(far) < 0.01
			and far.distance_to(player.global_position) > Player.REACH, str(t))
	var thrown0: int = player.stars_thrown
	var n0: int = _stars()
	var screen: Vector2 = get_viewport().get_canvas_transform() * far
	touch_event(1, screen, true)
	await get_tree().physics_frame
	touch_event(1, screen, false)
	var went: bool = await wait_until(func() -> bool: return player.stars_thrown == thrown0 + 1, 1.5)
	var fly: Array = _flying()
	var dir_ok: bool = false
	if not fly.is_empty():
		var want: Vector2 = (far - (player.global_position + Vector2(0.0, -4.0))).normalized()
		dir_ok = (fly[0] as Shuriken).vel.normalized().dot(want) > 0.97
	ok("тап в воздух бросает звёздочку в сторону тапа", went and _stars() == n0 - 1 and dir_ok,
			"брошено %d, летит %d" % [player.stars_thrown - thrown0, fly.size()])
	await wait(0.4)
	ok("один тап — один бросок", player.stars_thrown == thrown0 + 1)
	tc.build_mode = false
	tc.set_enabled(false)
	clear_input()


func _cleanup() -> void:
	for s in get_tree().get_nodes_in_group("shuriken"):
		s.queue_free()
	for e in _pins():
		e.queue_free()
