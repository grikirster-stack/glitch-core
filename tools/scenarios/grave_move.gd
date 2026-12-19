extends ScenarioBase
## Перенести могилку (#1528; владелец, 19.12.2026: «добавить возможность переставить могилку в
## другое место»). Graves: X по могилке — в лапы, X по земле — на новое место.
##  * у своей могилки подсказка зовёт перенести: «[X] — перенести»;
##  * X — могилка в лапах: едет над героем, подсказка — куда её ставить;
##  * X по земле в стороне — могилка там: вид и место в надписи — по новому месту, цветы,
##    ник и жизни — прежние; сказано, что встала;
##  * курсор в стороне, а плашка у могилки рядом зовёт перенести — X всё равно берёт её;
##  * в землю, где над ней нет свободной клетки, не ставится — сказано почему, в лапах;
##  * в файл мира могилка в лапах пишется на прежнем месте и без «в лапах»; по сети и в
##    снимке входа «в лапах» едет, мусор вместо ника — нет;
##  * герой упал с могилкой в лапах — она встала там, где он упал;
##  * в своей игре можно перенести и могилку с другим ником (гость по сети, прежний ник);
##    в игре по сети — только свою (mp_grave_move); ник сменили с могилкой в лапах — нести
##    её некому, она снова стоит;
##  * телефон: плашка у могилки — кнопка «Забрать: могилка …», тап по ней берёт могилку в
##    лапы, тап по земле ставит её, тап далеко — «Далеко».

const OTHER: String = "Мурзик"


func run() -> void:
	player.invuln = 1.0e9
	World.set_graves([])
	var pad: Vector2i = _pad()
	ok("площадка в небе над лугом", pad.x >= 0, str(pad))
	if pad.x < 0:
		finish()
		return
	var home: Vector2i = Vector2i(pad.x, pad.y - 1)
	_stand(home)
	# Пустая лапа: с блоком в руке плашка говорит, куда его ставить.
	select_empty_slot()
	await wait(0.3)
	var me: String = player.grave_nick()
	var a: Vector2i = home + Vector2i(1, 0)
	World.add_grave(Graves.make(World.cell_to_world(a), me, 0, Game.day_number, "fall"))
	var gi: int = World.graves.size() - 1
	World.grave_flower(gi)
	World.grave_flower(gi)
	var life0: int = int(World.graves[gi]["life"])
	# 1. Подсказка у своей могилки и X — в лапы.
	aim(World.grave_node(gi).global_position + Vector2(0.0, -8.0))
	await wait(0.3)
	ok("у своей могилки подсказка зовёт перенести", UI.hud.hint_text == HUD.HINT_GRAVE_MOVE % me, UI.hud.hint_text)
	await _x()
	var node: Node2D = World.grave_node(gi)
	ok("X — могилка в лапах: едет над героем, сказано, как поставить", String(World.graves[gi].get("lift", "")) == me
			and node != null and node.global_position.distance_to(player.global_position + Vector2(0.0, -18.0)) < 2.0
			and note_has("в лапах") and UI.hud.hint_text == HUD.HINT_GRAVE_CARRY,
			"в лапах «%s», подсказка «%s»" % [String(World.graves[gi].get("lift", "")), UI.hud.hint_text])
	# 2. X по земле в стороне — на новое место.
	var b: Vector2i = home + Vector2i(-4, 0)
	aim(World.cell_to_world(b))
	await wait(0.1)
	await _x()
	var rec: Dictionary = World.graves[gi]
	ok("X по земле — могилка на новом месте: вид по месту, цветы, ник и жизни прежние", int(rec["x"]) == b.x
			and int(rec["y"]) == b.y and not rec.has("lift") and String(rec["kind"]) == Graves.kind_at(b, false, "fall")
			and int(rec["flowers"]) == 2 and String(rec["nick"]) == me and int(rec["life"]) == life0
			and note_has("встала на новое место"), str(rec))
	# 3. Курсор не на могилке, а плашка у могилки рядом зовёт перенести — X берёт её; в камень
	# не ставится.
	_stand(b + Vector2i(1, 0))
	await wait(0.3)
	var hint_near: String = UI.hud.hint_text
	aim(World.cell_to_world(home + Vector2i(0, -3)))
	await wait(0.1)
	await _x()
	ok("курсор в стороне, а плашка у могилки зовёт перенести — X берёт её в лапы", hint_near == HUD.HINT_GRAVE_MOVE % me
			and String(World.graves[gi].get("lift", "")) == me, "подсказка «%s»" % hint_near)
	aim(World.cell_to_world(b + Vector2i(2, 4)))
	await wait(0.1)
	await _x()
	ok("в землю, где над ней нет свободной клетки, не ставится: сказано почему, могилка в лапах",
			String(World.graves[gi].get("lift", "")) == me and note_has("Сюда могилку не поставить"))
	# 4. Файл мира и сеть.
	var saved: Array = World.save_state()["graves"]
	var join: Array = Save.gather_join()["world"]["graves"]
	var bad: Dictionary = World.graves[gi].duplicate()
	bad["lift"] = 5
	ok("в файл мира могилка в лапах — на прежнем месте и без «в лапах»; по сети и в снимке входа «в лапах» едет, мусор — нет",
			not (saved[gi] as Dictionary).has("lift") and int(saved[gi]["x"]) == b.x
			and String((join[gi] as Dictionary).get("lift", "")) == me
			and String(Graves.sanitize(World.graves[gi]).get("lift", "")) == me and not Graves.sanitize(bad).has("lift"))
	# 5. Упал с могилкой в лапах — она встала там, где он упал.
	var fall_x: int = World.world_to_cell(player.global_position).x
	await _kill("fall")
	rec = World.graves[gi]
	ok("герой упал с могилкой в лапах — она встала там, где он упал", not rec.has("lift")
			and absi(int(rec["x"]) - fall_x) <= 1 and int(rec["y"]) == home.y and World.graves.size() == gi + 2, str(rec))
	# 6. Своя игра: и могилку с другим ником (гость по сети, прежний ник) перенести можно.
	# Игра по сети — только свою: mp_grave_move.
	_stand(home)
	player.invuln = 1.0e9
	await wait(0.3)
	World.set_graves([])
	World.add_grave(Graves.make(World.cell_to_world(a), OTHER, 1, Game.day_number, "fall"))
	aim(World.grave_node(0).global_position + Vector2(0.0, -8.0))
	await wait(0.3)
	var hint_other: String = UI.hud.hint_text
	await _x()
	ok("своя игра: могилку с другим ником (гость по сети, прежний ник) тоже можно перенести",
			hint_other == HUD.HINT_GRAVE_MOVE % OTHER and String(World.graves[0].get("lift", "")) == me,
			"подсказка «%s»" % hint_other)
	# Ник сменили с могилкой в лапах — героя с прежним ником нет: могилка снова стоит.
	var nick0: String = player.nick
	player.nick = "Барсик"   # i18n: нет — ник в сценарии
	await wait(0.2)
	ok("ник сменили с могилкой в лапах — нести некому: она снова стоит, где стояла, её можно прочитать",
			player.grave_nick() != me and not World.graves[0].has("lift") and int(World.graves[0]["x"]) == a.x
			and World.grave_near(World.cell_to_world(a), Graves.REACH) == 0, str(World.graves[0]))
	player.nick = nick0
	World.set_graves([])
	player.invuln = 1.0e9
	# Таймеры возрождения main.gd от гибели ещё тикают — пусть отработают здесь.
	await wait(Balance.RESPAWN_DELAY + 0.4)
	await _touch(home, me)
	World.set_graves([])
	clear_box(Vector2i(pad.x - PAD_HALF, pad.y), PAD_HALF * 2 + 1, PAD_DEPTH)
	clear_input()
	finish()


## 7. Телефон: у своей могилки плашка — кнопка «Забрать: могилка …», как у постройки; тап по ней
## берёт могилку в лапы; с ней плашка зовёт тапнуть по земле; тап далеко — «Далеко»; тап по
## земле рядом ставит могилку туда, а землю не копает.
func _touch(home: Vector2i, me: String) -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорное управление есть", tc != null)
	if tc == null:
		return
	World.set_graves([])
	World.add_grave(Graves.make(World.cell_to_world(home + Vector2i(1, 0)), me, 0, Game.day_number, "fall"))
	_stand(home)
	player.invuln = 1.0e9
	clear_input()
	tc.set_enabled(true)
	tc.build_mode = false
	select_empty_slot()
	_settle_camera()
	await wait(0.4)
	var hud: HUD = UI.hud
	var plate: Rect2 = hud.layout_screen_rect("hint")
	ok("телефон: у своей могилки плашка — кнопка «Забрать: могилка …», надпись читает [E]",
			hud.pickup_plate_at(plate.get_center()) and hud.plate_grave() == 0
			and hud._plate_text() == HUD.PICK_NAMED + (HUD.GRAVE_NAME % me) + HUD.TOUCH_GRAVE_READ, "«%s»" % hud._plate_text())
	await _tap(1, plate.get_center())
	var held: bool = await wait_until(func() -> bool: return String(World.graves[0].get("lift", "")) == me, 1.5)
	await wait(0.3)
	ok("телефон: тап по плашке — могилка в лапах, плашка зовёт тапнуть по земле", held
			and hud._plate_text() == HUD.TOUCH_GRAVE_CARRY and note_has("тапни по земле"), "«%s»" % hud._plate_text())
	var far: Vector2 = _screen(World.cell_to_world(home + Vector2i(-5, -4)))
	var b: Vector2i = home + Vector2i(-3, 0)
	var near: Vector2 = _screen(World.cell_to_world(b))
	ok("телефон: точки тапа на экране и не под кнопками", _free_point(tc, far) and _free_point(tc, near),
			"далеко %s, рядом %s" % [str(far), str(near)])
	await _tap(2, far)
	await wait(0.3)
	ok("телефон: тап далеко — «Далеко», могилка в лапах", String(World.graves[0].get("lift", "")) == me
			and note_has(Player.DENY_FAR))
	await _tap(3, near)
	var put: bool = await wait_until(func() -> bool: return not World.graves[0].has("lift"), 1.5)
	await wait(0.3)
	ok("телефон: тап по земле рядом — могилка там, землю тап не копал", put and int(World.graves[0]["x"]) == b.x
			and int(World.graves[0]["y"]) == b.y and World.get_tile(b.x, b.y + 1) == IDs.T.GRASS, str(World.graves[0]))
	tc.set_enabled(false)
	clear_input()


func _free_point(tc: TouchControls, screen: Vector2) -> bool:
	return get_viewport().get_visible_rect().has_point(screen) and not UI.hud.covers_screen(screen) \
			and tc.control_at(screen) == ""


func _screen(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func _settle_camera() -> void:
	if player.camera == null:
		return
	player.camera.reset_smoothing()
	player.camera.global_position = player.global_position
	player.camera.force_update_scroll()


func _tap(index: int, pos: Vector2) -> void:
	touch_event(index, pos, true)
	await get_tree().physics_frame
	touch_event(index, pos, false)


func _x() -> void:
	hold(KEY_X)
	await wait(0.15)
	release(KEY_X)
	await wait(0.2)


func _stand(c: Vector2i) -> void:
	player.global_position = Vector2(float(c.x * World.TILE) + 8.0, float((c.y + 1) * World.TILE) - 11.5)
	player.vel = Vector2.ZERO


func _kill(cause: String) -> void:
	player.vel = Vector2.ZERO
	player.invuln = 0.0
	player.damage(1000.0, Vector2.ZERO, cause)
	await wait(0.1)
	if scene.has_method("_respawn"):
		scene.call("_respawn")
	await wait(0.1)


## Площадка в небе над лугом (не над Мурградом и не над лагерем): трава на земле толщиной
## PAD_DEPTH, по PAD_HALF клеток в обе стороны от середины, над ней воздух. Внизу деревья и
## коровки: E у них перехватывает могилку, а до площадки им далеко. Луг под ней каждый раз
## свой, а площадка одна и та же — сценарий не зависит от сида. Клетка травы посередине;
## (−1, −1) — места нет.
const PAD_HALF: int = 6
const PAD_DEPTH: int = 5
func _pad() -> Vector2i:
	var keep: Array = World._pack_keepout()
	for x in range(60, World.W - 60, 7):
		if absi(x - World.W / 2) <= 40:
			continue
		if World.village_cell.x >= 0 and absi(x - World.village_cell.x) <= World.VILLAGE_HALF + 12:
			continue
		var bad: bool = false
		for z in keep:
			if x > int(z.x) - 10 and x < int(z.y) + 10:
				bad = true
		if bad:
			continue
		var top: int = World.H
		for cx in range(x - PAD_HALF - 3, x + PAD_HALF + 4):
			top = mini(top, World.surface[cx])
		var y: int = top - 14
		if y - 6 < 4:
			continue
		for cx in range(x - PAD_HALF - 1, x + PAD_HALF + 2):
			for cy in range(y - 6, y + PAD_DEPTH + 1):
				if World.get_tile(cx, cy) != IDs.T.AIR or World.machines.has(Vector2i(cx, cy)):
					bad = true
		if bad:
			continue
		for cx in range(x - PAD_HALF, x + PAD_HALF + 1):
			World.set_tile(cx, y, IDs.T.GRASS)
			for dy in range(1, PAD_DEPTH):
				World.set_tile(cx, y + dy, IDs.T.DIRT)
		return Vector2i(x, y)
	return Vector2i(-1, -1)
