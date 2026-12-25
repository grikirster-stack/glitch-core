extends ScenarioBase
## Фейерверки для элитр: «не только опускаться, но и подниматься». Только шов ввода.
##  * рецепт «уголь + цветок → 2» закрыт, пока не было элитр, и открывается с ними;
##  * в полёте F — рывок: герой поднимается выше, чем с одним ↑ без ракеты, тратит
##    ровно одну, за спиной сыплются искры (бит PF2_BOOST в строке STATE);
##  * зажатая F — одна ракета, а не вся стопка (перезарядка);
##  * ПКМ с фейерверком в руке — тоже рывок; в полёте с ракетами — своя подсказка;
##  * с земли F — взлёт: крылья раскрыты, герой высоко;
##  * без элитр F — салют: ракета вверх, хлопок, герой стоит; без ракет — ничего;
##  * над миром (выше FIREWORK_CEILING клеток) тяги нет.

const SKY_TILES: int = 40
const RUN_TILES: int = 110

var _start: Vector2 = Vector2.ZERO


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_start = _sky_start()
	ok("есть открытое небо для полёта", _start != Vector2.ZERO, str(_start))
	if _start == Vector2.ZERO:
		finish()
		return
	_recipe()
	await _boost_climbs()
	await _hold_one()
	await _rmb_boost()
	await _takeoff()
	await _salute()
	await _ceiling()
	clear_input()
	finish()


func _recipe() -> void:
	var rec: Dictionary = DB.find_recipe_for(IDs.I.FIREWORK)
	ok("у фейерверка есть рецепт: уголь + цветок → %d" % Balance.FIREWORK_CRAFT_OUT,
			not rec.is_empty() and int(rec["in"].get(IDs.I.COAL, 0)) == 1
			and int(rec["in"].get(IDs.I.FLOWER, 0)) == 1 and int(rec["amount"]) == Balance.FIREWORK_CRAFT_OUT)
	_strip(IDs.I.ELYTRA)
	_strip(IDs.I.FIREWORK)
	player.inv.seen_items.erase(IDs.I.ELYTRA)
	player.inv.seen_items.erase(IDs.I.FIREWORK)
	ok("без элитр рецепт фейерверка закрыт", not DB.recipe_unlocked(rec, player))
	player.inv.add(IDs.I.ELYTRA, 1)
	ok("с элитрами рецепт открылся", DB.recipe_unlocked(rec, player))
	player.inv.add(IDs.I.COAL, 1)
	player.inv.add(IDs.I.FLOWER, 1)
	var chk: Dictionary = InvOps.craft_check(player, rec)
	ok("крафт фейерверка проходит проверку", String(chk["code"]) == "ok", str(chk))
	if String(chk["code"]) == "ok":
		InvOps.do_craft(player, rec, null)
	ok("скрафчено %d фейерверка" % Balance.FIREWORK_CRAFT_OUT,
			player.inv.count_of(IDs.I.FIREWORK) == Balance.FIREWORK_CRAFT_OUT,
			"%d" % player.inv.count_of(IDs.I.FIREWORK))
	ok("первый фейерверк — уведомление, как им лететь", note_has("Фейерверк!"), _last_note())


## Подъём за 2.2 с с зажатой W: без ракеты и с ракетой (F в начале).
func _climb(with_fw: bool) -> float:
	await _launch()
	await wait(0.8)   # выровнялись на ровное планирование
	var y0: float = player.global_position.y
	var top: float = y0
	hold(KEY_W)
	if with_fw:
		await _tap(KEY_F)
	for i in 44:
		await wait(0.05)
		top = minf(top, player.global_position.y)
	release(KEY_W)
	return (y0 - top) / float(World.TILE)


func _boost_climbs() -> void:
	player.inv.add(IDs.I.FIREWORK, 6)
	var have: int = player.inv.count_of(IDs.I.FIREWORK)
	var plain: float = await _climb(false)
	var used0: int = player.fireworks_used
	await _launch()
	await wait(0.8)
	ok("в полёте с ракетами — подсказка про F", UI.hud.hint_text == HUD.HINT_GLIDE_FW,
			"«%s»" % UI.hud.hint_text)
	var y0: float = player.global_position.y
	var top: float = y0
	hold(KEY_W)
	await _tap(KEY_F)
	await wait(0.1)
	ok("F в полёте — рывок: герой летит на фейерверке", player.boosting() and player.gliding,
			"рывок %.2f с, полёт %s" % [player.boost_t, str(player.gliding)])
	var row: Dictionary = player.net_state_row(0)
	ok("строка STATE несёт бит рывка (след у товарищей)",
			(int(row["flags2"]) & NetCodec.PF2_BOOST) != 0)
	ok("за спиной сыплются искры", UI.fireworks != null and UI.fireworks.sparks.size() > 5,
			"%d" % (UI.fireworks.sparks.size() if UI.fireworks != null else -1))
	for i in 42:
		await wait(0.05)
		top = minf(top, player.global_position.y)
	release(KEY_W)
	var boosted: float = (y0 - top) / float(World.TILE)
	print("  [замер] подъём за 2.2 с с W: без ракеты %.1f клеток, с ракетой %.1f" % [plain, boosted])
	ok("с ракетой герой поднимается: выше на 12+ клеток", boosted >= 12.0, "%.1f" % boosted)
	ok("с ракетой выше, чем одной W", boosted > plain + 8.0, "%.1f против %.1f" % [boosted, plain])
	ok("рывок потратил ровно одну ракету", player.inv.count_of(IDs.I.FIREWORK) == have - 1
			and player.fireworks_used == used0 + 1,
			"%d → %d" % [have, player.inv.count_of(IDs.I.FIREWORK)])
	ok("ракета догорела — рывок кончился, крылья ещё раскрыты", not player.boosting() and player.gliding)
	clear_input()


func _hold_one() -> void:
	await _launch()
	var have: int = player.inv.count_of(IDs.I.FIREWORK)
	hold(KEY_F)
	await wait(1.0)
	release(KEY_F)
	ok("зажатая F — одна ракета, не вся стопка", player.inv.count_of(IDs.I.FIREWORK) == have - 1,
			"%d → %d" % [have, player.inv.count_of(IDs.I.FIREWORK)])
	clear_input()


func _rmb_boost() -> void:
	await _launch()
	var slot: int = slot_of(IDs.I.FIREWORK)
	ok("фейерверк лежит в хотбаре", slot >= 0 and slot < player.inv.hotbar_size, "%d" % slot)
	if slot < 0:
		return
	player.inv.selected = slot
	var have: int = player.inv.count_of(IDs.I.FIREWORK)
	await wait(0.1)
	aim(player.global_position + Vector2(200.0, -200.0))   # мимо: ставить нечего
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.08)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.05)
	ok("ПКМ с фейерверком в руке — рывок", player.boosting(), "%.2f" % player.boost_t)
	ok("ПКМ потратил одну ракету", player.inv.count_of(IDs.I.FIREWORK) == have - 1,
			"%d → %d" % [have, player.inv.count_of(IDs.I.FIREWORK)])
	clear_input()


func _takeoff() -> void:
	clear_input()
	player.gliding = false
	# Взлёт с самой высокой точки трассы: впереди нет холма, в который упрёмся крылом.
	var x0: int = World.world_to_cell(_start).x
	var cx: int = x0
	for x in range(x0, mini(x0 + RUN_TILES, World.W - 8)):
		if _first_solid_y(x) < _first_solid_y(cx):
			cx = x
	stand_at_cell(Vector2i(cx, _first_solid_y(cx) - 1))
	player.vel = Vector2.ZERO
	await wait(0.4)
	ok("стоим на земле перед взлётом", player.on_ground)
	var y0: float = player.global_position.y
	var have: int = player.inv.count_of(IDs.I.FIREWORK)
	hold(KEY_D)
	hold(KEY_W)
	await _tap(KEY_F)
	await wait(0.15)
	ok("F на земле с элитрами — взлёт: крылья раскрыты", player.gliding and not player.on_ground)
	var top: float = y0
	for i in 30:
		await wait(0.05)
		top = minf(top, player.global_position.y)
	var rise: float = (y0 - top) / float(World.TILE)
	print("  [замер] взлёт с земли на фейерверке: %.1f клеток за 1.5 с" % rise)
	ok("взлёт поднял выше 10 клеток", rise >= 10.0, "%.1f" % rise)
	ok("взлёт потратил одну ракету", player.inv.count_of(IDs.I.FIREWORK) == have - 1)
	clear_input()
	# Взлёт вплотную к стене в 8 клеток: ракета тащит вверх вдоль стены, крылья не складываются.
	player.gliding = false
	player.boost_t = 0.0
	var ground: int = _first_solid_y(cx)
	stand_at_cell(Vector2i(cx, ground - 1))
	player.vel = Vector2.ZERO
	for dy in range(1, 9):
		World.set_tile(cx + 1, ground - dy, IDs.T.STONE)
	for dy in range(1, 12):
		World.set_tile(cx, ground - 1 - dy, IDs.T.AIR)
	await wait(0.4)
	var yw: float = player.global_position.y
	hold(KEY_D)
	await _tap(KEY_F)
	top = yw
	for i in 30:
		await wait(0.05)
		top = minf(top, player.global_position.y)
	var wall_rise: float = (yw - top) / float(World.TILE)
	print("  [замер] взлёт у стены: %.1f клеток" % wall_rise)
	ok("у стены ракета вытаскивает наверх (выше стены в 8 клеток)", wall_rise >= 8.0, "%.1f" % wall_rise)
	for dy in range(1, 9):
		World.set_tile(cx + 1, ground - dy, IDs.T.AIR)
	clear_input()


func _salute() -> void:
	clear_input()
	player.gliding = false
	_strip(IDs.I.ELYTRA)
	var cx: int = World.world_to_cell(_start).x
	stand_at_cell(Vector2i(cx, _first_solid_y(cx) - 1))
	player.vel = Vector2.ZERO
	await wait(0.4)
	var fx: FireworkFx = UI.fireworks
	var launches: int = fx.stat_launches
	var bursts: int = fx.stat_bursts
	var have: int = player.inv.count_of(IDs.I.FIREWORK)
	var y0: float = player.global_position.y
	await _tap(KEY_F)
	await wait(0.1)
	ok("без элитр F — салют: ракета ушла вверх", fx.stat_launches == launches + 1 and not fx.rockets.is_empty())
	ok("салют потратил одну ракету", player.inv.count_of(IDs.I.FIREWORK) == have - 1)
	ok("без элитр герой не взлетает", not player.gliding and absf(player.global_position.y - y0) < 4.0)
	var popped: bool = await wait_until(func() -> bool: return fx.stat_bursts > bursts, 2.0)
	ok("ракета хлопнула разноцветным шаром", popped and fx.sparks.size() >= FireworkFx.BURST_SPARKS / 2,
			"искр %d" % fx.sparks.size())
	var above: float = get_viewport().get_visible_rect().size.y * 0.5 / ViewZoom.DEFAULT
	var ball: float = FireworkFx.BURST_SPEED / FireworkFx.SPARK_DRAG
	ok("хлопок и шар искр — в кадре при обычном зуме", FireworkFx.rise() + ball <= above and FireworkFx.rise() >= 80.0,
			"подъём %.0f, шар %.0f, над героем видно %.0f" % [FireworkFx.rise(), ball, above])
	_strip(IDs.I.FIREWORK)
	launches = fx.stat_launches
	await wait(Balance.FIREWORK_COOLDOWN + 0.1)
	await _tap(KEY_F)
	await wait(0.1)
	ok("без ракет F ничего не делает", fx.stat_launches == launches and player.inv.count_of(IDs.I.FIREWORK) == 0)
	clear_input()


func _ceiling() -> void:
	player.inv.add(IDs.I.ELYTRA, 1)
	player.inv.add(IDs.I.FIREWORK, 2)
	await _launch()
	var hi: Vector2 = Vector2(_start.x, -(Balance.FIREWORK_CEILING + 4.0) * float(World.TILE))
	player.global_position = hi
	player.vel = Vector2(120.0, 0.0)
	player.set("_glide_speed", 120.0)   # без запаса скорости: подъём — только от тяги
	hold(KEY_W)
	await _tap(KEY_F)
	var top: float = hi.y
	for i in 20:
		await wait(0.05)
		top = minf(top, player.global_position.y)
	var rise: float = (hi.y - top) / float(World.TILE)
	ok("над миром ракета не тянет вверх (≤ 3 клеток)", rise <= 3.0, "%.1f" % rise)
	clear_input()
	player.gliding = false


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _strip(id: int) -> void:
	while player.inv.count_of(id) > 0:
		player.inv.remove_id(id, player.inv.count_of(id))


func _sky_start() -> Vector2:
	var hx: int = World.world_to_cell(player.global_position).x
	var best: Vector2 = Vector2.ZERO
	var best_room: int = -1
	for shift in [0, -60, 60, -120, 120, -180, 180]:
		var x0: int = clampi(hx + int(shift), 4, World.W - RUN_TILES - 4)
		var top: int = World.H
		for x in range(x0, x0 + RUN_TILES):
			top = mini(top, _first_solid_y(x))
		var y: int = maxi(3, top - SKY_TILES)
		var room: int = top - y
		var p: Vector2 = Vector2(float(x0 * World.TILE) + 8.0, float(y * World.TILE))
		if room > best_room and not World.rect_solid(Rect2(p - Player.SIZE * 0.5, Player.SIZE)):
			best_room = room
			best = p
	return best if best_room >= 24 else Vector2.ZERO


func _first_solid_y(x: int) -> int:
	for y in World.H:
		if World.is_solid_cell(Vector2i(x, y)):
			return y
	return World.H


func _drop_from_sky() -> void:
	clear_input()
	player.gliding = false
	player.boost_t = 0.0
	player.global_position = _start
	player.vel = Vector2.ZERO
	player.on_ground = false
	hold(KEY_D)
	await wait(0.4)


func _launch() -> void:
	await _drop_from_sky()
	await _tap(KEY_SPACE)
	await wait(0.15)


func _tap(code: int) -> void:
	hold(code)
	await wait(0.06)
	release(code)


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))
