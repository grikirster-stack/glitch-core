extends ScenarioBase
## Урон от падения (отзыв: «падая с высоты, герой не получает урон»):
##  * с 4 клеток — не больно (до FALL_SAFE_TILES клеток урона нет);
##  * с 12 клеток — (12 − 6) × 6 = 36 здоровья и уведомление «Ой! Упал…»;
##  * с 12 клеток в воду — не больно;
##  * на элитрах — не больно, даже если стартовать высоко;
##  * телепорт вниз (возрождение, дверь домика) — не падение.
## Шахты вырезаны в камне под землёй — ни деревьев, ни крон, ни мобов.

var _cx: int = 0
var _floor: int = 0


func run() -> void:
	await wait(0.3)
	_cx = World.W / 2 + 70
	_floor = World.surface[_cx] + 40
	_carve_box(_cx - 1, _cx + 1, _floor - 16, _floor)

	await _drop(4)
	ok("с 4 клеток — без урона", player.last_fall_damage == 0.0 and player.hp == Player.MAX_HP,
			"клеток %.1f, урон %.0f, здоровье %.0f" % [player.last_fall_tiles, player.last_fall_damage, player.hp])
	ok("высота падения считается честно (≈ 4 клетки)", absf(player.last_fall_tiles - 4.0) < 0.5,
			"%.2f" % player.last_fall_tiles)

	await _drop(12)
	var want: float = (12.0 - Balance.FALL_SAFE_TILES) * Balance.FALL_DMG_PER_TILE
	ok("с 12 клеток — урон (12 − 6) × 6", player.last_fall_damage == want,
			"клеток %.1f, урон %.0f (ждали %.0f)" % [player.last_fall_tiles, player.last_fall_damage, want])
	ok("здоровье убавилось на урон", absf(Player.MAX_HP - player.hp - player.last_fall_damage) < 0.5,
			"здоровье %.0f" % player.hp)
	ok("уведомление «Ой! Упал с высоты 12 клеток: −36»", _note_has("Упал с высоты 12 клеток: −36"), _last_note())
	ok("герой жив", not player.dead)

	# Вода на дне: две клетки.
	World.set_tile(_cx, _floor - 1, IDs.T.WATER)
	World.set_tile(_cx, _floor - 2, IDs.T.WATER)
	await _drop(12)
	ok("с 12 клеток в воду — без урона", player.hp == Player.MAX_HP,
			"урон %.0f, здоровье %.0f" % [player.last_fall_damage, player.hp])
	World.set_tile(_cx, _floor - 1, IDs.T.AIR)
	World.set_tile(_cx, _floor - 2, IDs.T.AIR)

	# Телепорт вниз на 12 клеток — не падение.
	_reset_hero()
	player.global_position = _stand_y_at(_floor - 13)
	await wait(0.2)
	player.global_position = _stand_y_at(_floor)
	await wait(0.3)
	ok("телепорт вниз — не падение", player.hp == Player.MAX_HP, "здоровье %.0f" % player.hp)

	await _elytra()
	clear_input()
	finish()


## Элитры: широкий зал 70 × 22 клетки, старт под потолком, раскрыть крылья и сесть.
func _elytra() -> void:
	var x0: int = _cx + 6
	var floor_y: int = _floor
	_carve_box(x0, x0 + 70, floor_y - 22, floor_y)
	_reset_hero()
	player.inv.add(IDs.I.ELYTRA, 1)
	player.global_position = _stand_y_at(floor_y - 20) + Vector2(float((x0 + 2 - _cx) * World.TILE), 0.0)
	player.vel = Vector2.ZERO
	player.on_ground = false
	hold(KEY_D)
	await wait(0.35)
	hold(KEY_SPACE)
	await wait(0.06)
	release(KEY_SPACE)
	await wait(0.15)
	ok("элитры раскрылись", player.gliding)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground and not player.gliding, 8.0)
	release_all()
	await wait(0.3)
	ok("на элитрах сел", landed)
	ok("на элитрах — без урона", player.hp == Player.MAX_HP,
			"урон %.0f, здоровье %.0f" % [player.last_fall_damage, player.hp])
	while player.inv.count_of(IDs.I.ELYTRA) > 0:
		player.inv.remove_id(IDs.I.ELYTRA, 1)


## Уронить героя с n клеток над полом шахты и дождаться приземления.
func _drop(n: int) -> void:
	_reset_hero()
	player.global_position = _stand_y_at(_floor - n)
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.3)


func _reset_hero() -> void:
	clear_input()
	player.gliding = false
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	player.last_fall_damage = 0.0
	player.last_fall_tiles = 0.0
	UI.hud.notes.clear()


## Точка, где центр героя стоит ногами на верхней грани клетки floor_row в шахте.
func _stand_y_at(floor_row: int) -> Vector2:
	return Vector2(float(_cx * World.TILE) + 8.0, float(floor_row * World.TILE) - Player.SIZE.y * 0.5 - 0.5)


## Пустой короб из воздуха [x0..x1] × [y0..y1) в каменной рамке, пол — y1.
func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _note_has(part: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(part):
			return true
	return false


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))
