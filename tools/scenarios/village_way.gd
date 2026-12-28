extends ScenarioBase
## Дорога в спрятанный Мурград (docs/hidden_village.md). До декабря 2026 лианы острова висели
## под его брюхом — котик долезал до каменного днища и дальше пути не было; в пещеру вёл
## только раскоп, из которого падаешь со свода, а обратно не выбраться (плейтест новичка на
## телефоне). Здесь котик проходит дорогу сам, теми же клавишами, что и игрок:
##  * остров: у обоих краёв — сакура, с её кроны за краем свисает лиана до травы; по лиане
##    с травы — на остров и обратно на траву, целым; наверху шаг от острова, в пропасть,
##    котик не делает — с лианы туда сходят только прыжком; последняя табличка стоит перед
##    лианой со стороны лагеря;
##  * пещера: у последней таблички — колодец с лианой; по лиане с травы — на улицу деревни
##    и обратно; прыгнул в колодец — внизу мягкий мох, котик не ушибся; воды и лавы у
##    колодца нет, фундамент деревни цел; у устья ни кочки — в колодец шагают, а не прыгают;
##  * нора разведчика (в любой деревне): с сакуры у таблички по её колодцу свисает лиана —
##    вниз и наверх по ней; прыгнул в нору — пол мягкий, котик не ушибся;
##  * файл мира, записанный до дороги: при загрузке колодец пробивается в мире из файла;
##    дерево, посаженное игроком, остаётся своим деревом, а сакура дороги — сакурой;
##  * телефон: на лиане джойстик, наклонённый не ровно вверх, ведёт вверх, а не вбок;
##  * в каждом краю (луг, снег, грибной лес, горы, Адский край) дорога есть: там вместо
##    сакур ёлочки и грибы, другой рельеф и лава.

## Вылез из колодца — стоит на поверхности не дальше стольких клеток от устья.
const WELL_OUT: int = 6

var _seed0: int = 0
## Сид прогона: _seed0 от него отличается, когда острову или пещере на нём негде встать.
var _world0: int = 0


func run() -> void:
	_world0 = World.world_seed
	# Остров и пещера — на одном мире: на сиде прогона одному из них бывает негде встать.
	_seed0 = hidden_village_seed(_world0)
	var force0: int = World.village_force
	await _sky()
	await _deep()
	await _burrow()
	await _old_file()
	await _touch_stick()
	_all_biomes()
	player.invuln = 1.0e9
	_seed0 = _world0
	_make(World.V_SURFACE if force0 < 0 else force0)
	World.village_force = force0
	clear_input()
	finish()


func _make(mode: int) -> void:
	_generate(mode, _seed0)
	Game.reset_run()
	Threat.reset()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	player.hp = player.max_hp()
	player.invuln = 0.0


## Для отчёта: мир не тот, что у прогона, — почему.
func _seed_note() -> String:
	return "" if _seed0 == _world0 else " (на сиде прогона %d острову или пещере негде встать)" % _world0


func _generate(mode: int, sd: int) -> void:
	World.village_force = mode
	World.biome = Biomes.MEADOW
	if World.tilemap:
		World.tilemap.clear()
	World.generate(sd)


## Столбцы у устья колодца (по World.VILLAGE_WELL_CLEAR в обе стороны), где на траве кочка.
## Кочка там — ступенька перед обрывом: на телефоне котик на неё сам не запрыгнет.
func _well_moss() -> Array:
	var out: Array = []
	var well: Vector3i = World.village_well
	if well.x < 0:
		return out
	for tx in range(well.x - World.VILLAGE_WELL_CLEAR, well.x + World.VILLAGE_WELL_CLEAR + 1):
		if World.get_tile(tx, int(World.surface[tx]) - 1) == IDs.T.MOSS:
			out.append(tx)
	return out


## Сторона колодца, где земля у устья ровнее (−1 — слева, 1 — справа; поровну — слева).
func _flat_side(well: Vector3i) -> int:
	var best: int = -1
	var best_d: int = 1 << 20
	for sx in [-1, 1]:
		var d: int = 0
		for k in range(1, 4):
			d += absi(World.surface[clampi(well.x + int(sx) * k, 0, World.W - 1)] - well.y)
		if d < best_d:
			best_d = d
			best = int(sx)
	return best


## Клетка под лапами котика.
func _feet() -> Vector2i:
	return World.world_to_cell(player.global_position + Vector2(0.0, Player.SIZE.y * 0.5 + 2.0))


func _hold_until(code: int, done: Callable, secs: float) -> bool:
	hold(code)
	var got: bool = await wait_until(done, secs)
	release(code)
	return got


## Лиана дороги номер k: [лиана Vector3i, клетка её сакуры или (-1, -1)].
func _way_liana(k: int) -> Array:
	var pair: Array = World._village_way_lianas[k]
	return [World.village_lianas[int(pair[0])], World.village_way_trees[int(pair[1])]]


## Краёв острова без лианы, у которых гора не ниже пола острова на две клетки: туда с горы
## запрыгивают, и генератор лиану не вешает (World._village_island_lianas; горы, сид 5150).
func _island_steps() -> int:
	var vc: Vector2i = World.village_cell
	var n: int = 0
	for side in [-1, 1]:
		var x: int = vc.x + int(side) * (World.VILLAGE_HALF + 3)
		var hung: bool = false
		for k in World._village_way_lianas.size():
			hung = hung or (_way_liana(k)[0] as Vector3i).x == x
		if hung:
			continue
		var ground: int = vc.y - World.VILLAGE_WAY_TOP
		while ground < World.H - 1 and World.get_tile(x, ground) == IDs.T.AIR:
			ground += 1
		if ground <= vc.y + 2:
			n += 1
	return n


func _liana_reaches(l: Vector3i) -> bool:
	var index: int = World.lianas.find(l)
	return index >= 0 and World.liana_len(index) == l.z


# ------------------------------------------------------------------ ОСТРОВ

func _sky() -> void:
	_make(World.V_SKY)
	await wait(0.3)
	var vc: Vector2i = World.village_cell
	ok("остров: место выбрано", World.village_mode == World.V_SKY and vc.x >= 0, "режим %d, мир %d%s" % [World.village_mode,
			World.world_seed, _seed_note()])
	if World.village_mode != World.V_SKY:
		return
	ok("остров: у обоих краёв — сакура, с её кроны свисает лиана", World.village_way_trees.size() == 2
			and World._village_way_lianas.size() == 2, "сакур %d" % World.village_way_trees.size())
	for k in World._village_way_lianas.size():
		var got: Array = _way_liana(k)
		var l: Vector3i = got[0]
		var tree: Vector2i = got[1]
		var to_island: int = signi(tree.x - l.x)
		var edge: String = "левый край" if to_island > 0 else "правый край"
		var toward: int = KEY_D if to_island > 0 else KEY_A
		var away: int = KEY_A if to_island > 0 else KEY_D
		ok("%s: лиана висит за краем острова и достаёт до земли" % edge, _liana_reaches(l)
				and absi(l.x - vc.x) == World.VILLAGE_HALF + 3 and World.get_tile(l.x, l.y + l.z) != IDs.T.AIR,
				"лиана %s, длина %d" % [l, World.liana_len(World.lianas.find(l))])
		# С травы — на остров.
		stand_at_cell(Vector2i(l.x, l.y + l.z - 1))
		await wait(0.2)
		var hp0: float = player.hp
		var up: bool = await _hold_until(KEY_W, func() -> bool:
			return player.global_position.y < float((vc.y - 2) * World.TILE), float(l.z) / 5.0 + 4.0)
		# Наверху — шаг не в ту сторону, от острова: под лапами пропасть, котик лиану не отпускает.
		hold(away)
		await wait(0.6)
		release(away)
		ok("%s: наверху шаг от острова, в пропасть — котик остаётся на лиане" % edge, up and player.on_liana()
				and World.world_to_cell(player.global_position).x == l.x, "котик в %s" % World.world_to_cell(player.global_position))
		hold(toward)
		var on_top: bool = await wait_until(func() -> bool:
			return player.on_ground and _feet().y == vc.y and absi(_feet().x - vc.x) <= World.VILLAGE_HALF + 2, 3.0)
		release(toward)
		ok("%s: по лиане с травы — на остров" % edge, up and on_top, "котик над клеткой %s, пол острова %d" % [_feet(), vc.y])
		# И обратно: шаг с края к лиане, вниз до травы. «Вбок» так и зажат — как у игрока,
		# который не успел отпустить: пока котик лезет, с лианы его не сносит.
		hold(KEY_S)
		hold(away)
		var grabbed: bool = await wait_until(func() -> bool:
			return player.on_liana(), 3.0)
		# Внизу котик стоит на земле под лианой. Под островом бывает мелкое море (сид 7331: лужа
		# в клетку) — лиана кончается над водой, а лапы — на дне.
		var bottom: int = l.y + l.z
		while World.get_tile(l.x, bottom) == IDs.T.WATER:
			bottom += 1
		var down: bool = await wait_until(func() -> bool:
			return player.on_ground and _feet().y >= l.y + l.z and _feet().y <= bottom, float(l.z) / 5.0 + 4.0)
		release(away)
		release(KEY_S)
		ok("%s: с острова по лиане — на траву, целым" % edge, grabbed and down and is_equal_approx(player.hp, hp0),
				"схватился %s, котик над клеткой %s, здоровье %.0f из %.0f" % [grabbed, _feet(), player.hp, hp0])
	# Последняя табличка — перед лианой со стороны лагеря.
	var signs: Array = World.village_signs
	var camp_side: int = 1 if vc.x < World.W / 2 else -1
	var near: Vector3i = Vector3i(-1, -1, -1)
	for k in World._village_way_lianas.size():
		var l2: Vector3i = _way_liana(k)[0]
		if signi(l2.x - vc.x) == camp_side:
			near = l2
	var last = signs[signs.size() - 1] if not signs.is_empty() else null
	var sign_x: int = World.world_to_cell(last.position).x if last != null else -999
	ok("остров: последняя табличка — «↑», стоит перед лианой со стороны лагеря", last != null
			and String(last.title).contains("↑") and String(last.notice).contains("по лиане")
			and near.x >= 0 and (sign_x - near.x) * camp_side >= 1 and absi(sign_x - near.x) <= 6,
			"табличка %d, лиана %d" % [sign_x, near.x])
	ok("остров: подсказка в начале зовёт к лиане", Tr.shown(Game.village_hint_text(World.spawn_point)).contains("по лиане"),
			Tr.shown(Game.village_hint_text(World.spawn_point)))
	ok("остров: до таблички — шаги в нужном числе («31 шаг», «62 шага», «95 шагов»)", _steps_grammar(signs))


## Слово после числа шагов на табличках согласовано с числом.
func _steps_grammar(signs: Array) -> bool:
	var good: bool = true
	var seen: int = 0
	for s in signs:
		var words: PackedStringArray = String(s.notice).split(" ")
		for i in words.size() - 1:
			if not words[i].is_valid_int():
				continue
			seen += 1
			var n: int = int(words[i])
			var want: String = "шагов"
			if n % 10 == 1 and n % 100 != 11:
				want = "шаг"
			elif n % 10 >= 2 and n % 10 <= 4 and (n % 100 < 12 or n % 100 > 14):
				want = "шага"
			good = good and words[i + 1] == want
	return good and seen > 0


# ------------------------------------------------------------------ ПЕЩЕРА

func _deep() -> void:
	_make(World.V_DEEP)
	await wait(0.3)
	var vc: Vector2i = World.village_cell
	ok("пещера: место выбрано", World.village_mode == World.V_DEEP and vc.x >= 0, "режим %d, мир %d%s" % [World.village_mode,
			World.world_seed, _seed_note()])
	if World.village_mode != World.V_DEEP:
		return
	var well: Vector3i = World.village_well
	ok("пещера: к деревне ведёт колодец", well.x >= 0 and well.z == vc.y - 1 and well.y == World.surface[well.x],
			"колодец %s, пол улицы %d" % [well, vc.y])
	if well.x < 0:
		return
	var open: bool = true
	var wet: int = 0
	for y in range(well.y, well.z + 1):
		open = open and World.get_tile(well.x, y) == IDs.T.AIR
		for dx in [-1, 1]:
			var t: int = World.get_tile(well.x + int(dx), y)
			if t == IDs.T.WATER or t == IDs.T.LAVA:
				wet += 1
	ok("колодец: воздух от травы до улицы, по бокам ни воды, ни лавы", open and wet == 0, "мокрых клеток %d" % wet)
	ok("колодец: пол улицы под ним цел и не копается", World.is_solid_cell(Vector2i(well.x, vc.y))
			and World.is_protected(Vector2i(well.x, vc.y)))
	# Лиана по колодцу: своя сакура у края — или лиана звездочёта, уходящая под землю.
	var l: Vector3i = Vector3i(-1, -1, -1)
	for v in World.village_lianas:
		if (v as Vector3i).x == well.x and (v as Vector3i).y + (v as Vector3i).z == vc.y:
			l = v
	ok("колодец: лиана от кроны над травой до самой улицы", l.x >= 0 and l.y <= well.y - World.VILLAGE_WAY_TOP
			and _liana_reaches(l), "лиана %s" % l)
	ok("колодец: у устья ни кочки — в колодец шагают, а не прыгают", _well_moss().is_empty(),
			"кочки в столбцах %s" % str(_well_moss()))
	# С травы — в деревню: шаг в колодец, вниз по лиане. Сторона — та, где земля у устья
	# ровнее: на сиде 31415 слева склон (35, 35, 36…), и котик, спрыгнув с лианы над травой,
	# садился на три клетки ниже устья.
	var side: int = _flat_side(well)
	stand_at_cell(Vector2i(well.x + side, World.surface[well.x + side] - 1))
	await wait(0.2)
	var hp0: float = player.hp
	var into: int = KEY_D if side < 0 else KEY_A
	hold(KEY_S)
	hold(into)
	var grabbed: bool = await wait_until(func() -> bool:
		return player.on_liana(), 3.0)
	var depth: int = vc.y - well.y
	# «Вбок» так и зажат: пока котик лезет, с лианы его не сносит.
	var down: bool = await wait_until(func() -> bool:
		return player.on_ground and _feet() == Vector2i(well.x, vc.y), float(depth) / 5.0 + 5.0)
	release(into)
	release(KEY_S)
	ok("пещера: по лиане с травы — на улицу деревни, целым", grabbed and down and is_equal_approx(player.hp, hp0),
			"схватился %s, котик над клеткой %s, здоровье %.0f" % [grabbed, _feet(), player.hp])
	# И обратно наверх: выше травы и шаг вбок. Котик погулял по деревне и берётся за лиану не
	# там, где спустился, а с краю её клетки: колодец шириной в клетку, и раньше плечо упиралось
	# в свод у его устья — вниз спуститься было можно, а наверх — никак (отзыв владельца).
	player.global_position.x = World.cell_to_world(Vector2i(well.x, vc.y - 1)).x + 5.5
	var up: bool = await _hold_until(KEY_W, func() -> bool:
		return player.global_position.y < float((well.y - 2) * World.TILE), float(depth) / 5.0 + 6.0)
	var out: int = KEY_A if side < 0 else KEY_D
	hold(out)
	# «На траве» — стоит на поверхности (не в колодце и не под землёй) рядом с устьем: на
	# склоне это бывает и на клетку-другую ниже устья, а на сиде 1618033 рядом лужа по колено.
	var on_grass: bool = await wait_until(func() -> bool:
		var f: Vector2i = _feet()
		return (player.on_ground or player.in_water()) and f.x != well.x and absi(f.x - well.x) <= WELL_OUT \
				and f.y <= World.surface[clampi(f.x, 0, World.W - 1)], 3.0)
	release(out)
	ok("пещера: по лиане из деревни — на траву", up and on_grass, "котик над клеткой %s, трава %d" % [_feet(), well.y])
	# Прыгнул в колодец, не хватаясь: внизу мягкий мох.
	stand_at_cell(Vector2i(well.x, well.y + 2))
	player.hp = player.max_hp()
	await wait(0.1)
	var landed: bool = await wait_until(func() -> bool:
		return player.on_ground and _feet().y == vc.y, 8.0)
	await wait(0.2)
	ok("упал в колодец — мох Мурграда мягкий, котик не ушибся", landed and is_equal_approx(player.hp, player.max_hp())
			and player.last_fall_tiles > Balance.FALL_SAFE_TILES and note_has("Мох Мурграда"),
			"упал с %.0f клеток, здоровье %.0f" % [player.last_fall_tiles, player.hp])
	# Раскопал свод не над улицей, а мимо мха — падение как падение.
	ok("мягко только на улице деревни", World.village_soft(Vector2i(vc.x, vc.y)) and not World.village_soft(Vector2i(vc.x, vc.y - 1))
			and not World.village_soft(Vector2i(vc.x + World.VILLAGE_HALF + 3, vc.y)))
	var signs: Array = World.village_signs
	var last = signs[signs.size() - 1] if not signs.is_empty() else null
	var sign_x: int = World.world_to_cell(last.position).x if last != null else -999
	ok("пещера: последняя табличка — «↓», стоит у колодца и зовёт к лиане", last != null
			and String(last.title).contains("↓") and String(last.notice).contains("по лиане")
			and absi(sign_x - well.x) >= 1 and absi(sign_x - well.x) <= 6, "табличка %d, колодец %d" % [sign_x, well.x])
	ok("пещера: подсказка в начале зовёт к лиане", Tr.shown(Game.village_hint_text(World.spawn_point)).contains("по лиане"),
			Tr.shown(Game.village_hint_text(World.spawn_point)))
	ok("пещера: до таблички — шаги в нужном числе", _steps_grammar(signs))


# ------------------------------------------------------------------ НОРА РАЗВЕДЧИКА

## Нора разведчика — комната под улицей, к ней колодец у края деревни. Раньше в неё только
## прыгали: четырнадцать клеток, −48 здоровья; назад — присосками по стене. Теперь по колодцу
## свисает лиана с сакуры у таблички, а пол норы мягкий. Проверяем в мире с пещерой: он уже
## построен (_deep), нора там такая же, как у деревни на траве.
func _burrow() -> void:
	var vc: Vector2i = World.village_cell
	var room: Rect2i = World.village_burrow
	if vc.x < 0 or room.size.x <= 0 or World._burrow_liana < 0:
		ok("нора разведчика и лиана в неё на месте", false, "нора %s" % room)
		return
	var l: Vector3i = World.village_lianas[World._burrow_liana]
	ok("нора: лиана с сакуры у таблички — по колодцу до пола норы", _liana_reaches(l) and l.y + l.z == room.position.y
			and l.y <= vc.y - World.VILLAGE_WAY_TOP and World.is_solid_cell(Vector2i(l.x, room.position.y)),
			"лиана %s, пол норы %d" % [l, room.position.y])
	player.hp = player.max_hp()
	# Мимо колодца по улице: крышка держит, котик не проваливается в нору (#1424). Раньше колодец
	# был открытой дырой, а глава 2 гоняет котика мимо него туда и обратно.
	stand_at_cell(Vector2i(l.x + 2, vc.y - 1))
	await wait(0.2)
	hold(KEY_A)
	var past: bool = await wait_until(func() -> bool:
		return player.on_ground and World.world_to_cell(player.global_position).x <= l.x - 3, 3.0)
	release(KEY_A)
	ok("нора: по улице мимо колодца — котик идёт по крышке и не проваливается", past and _feet().y == vc.y
			and is_equal_approx(player.hp, player.max_hp()), "котик над клеткой %s, улица %d" % [_feet(), vc.y])
	# С улицы — в нору: встал на крышку, «вниз» — и по лиане к разведчику.
	stand_at_cell(Vector2i(l.x, vc.y - 1))
	await wait(0.3)
	ok("нора: на крышке колодца — подсказка уступа «вниз»", player.on_ledge and player.on_ground, str(_feet()))
	hold(KEY_S)
	var grabbed: bool = await wait_until(func() -> bool:
		return player.on_liana(), 3.0)
	var down: bool = await wait_until(func() -> bool:
		return player.on_ground and _feet().y == room.position.y, 8.0)
	release(KEY_S)
	ok("нора: с улицы по лиане — к разведчику, целым", grabbed and down and is_equal_approx(player.hp, player.max_hp()),
			"схватился %s, котик над клеткой %s, здоровье %.0f" % [grabbed, _feet(), player.hp])
	# И наверх: выше улицы и шаг вбок.
	stand_at_cell(Vector2i(l.x, room.position.y - 1))
	await wait(0.1)
	var up: bool = await _hold_until(KEY_W, func() -> bool:
		return player.global_position.y < float((vc.y - 2) * World.TILE), 10.0)
	hold(KEY_D)
	var out: bool = await wait_until(func() -> bool:
		return player.on_ground and _feet().y == vc.y, 3.0)
	release(KEY_D)
	ok("нора: по лиане — обратно на улицу", up and out, "котик над клеткой %s, улица %d" % [_feet(), vc.y])
	# Доска в кроне над колодцем (ребёнок строил у сакуры): лиана не обрезается целиком — ниже доски
	# она на месте, и из норы снова можно выбраться (отзыв владельца, декабрь 2026).
	var index: int = World.lianas.find(l)
	var plank := Vector2i(l.x, vc.y - 3)
	var was: int = World.get_tile_v(plank)
	World.set_tile(plank.x, plank.y, IDs.T.PLANKS)
	var below: bool = World.liana_at(World.cell_to_world(plank + Vector2i.DOWN))
	var shaft: bool = World.liana_at(World.cell_to_world(Vector2i(l.x, room.position.y - 2)))
	var blocked: bool = World.liana_at(World.cell_to_world(plank))
	var runs: Array[Vector2i] = World.liana_runs(index)
	World.set_tile(plank.x, plank.y, was)
	ok("нора: доска в кроне над колодцем лиану не обрезает — ниже доски и в колодце она на месте",
			below and shaft and not blocked and World.liana_len(index) == l.z and runs.size() == 2,
			"под доской %s, в колодце %s, в доске %s, кусков %d" % [below, shaft, blocked, runs.size()])
	# Прыгнул в колодец норы, не хватаясь.
	stand_at_cell(Vector2i(l.x - 1, vc.y + 1))
	await wait(0.1)
	var landed: bool = await wait_until(func() -> bool:
		return player.on_ground and _feet().y == room.position.y, 6.0)
	await wait(0.2)
	ok("нора: прыгнул в колодец — пол мягкий, котик не ушибся", landed and is_equal_approx(player.hp, player.max_hp())
			and player.last_fall_tiles > Balance.FALL_SAFE_TILES,
			"упал с %.0f клеток, здоровье %.0f" % [player.last_fall_tiles, player.hp])


# ------------------------------------------------------------------ СТАРЫЙ ФАЙЛ

func _old_file() -> void:
	# Мир с пещерой, записанный до дороги: колодца в клетках нет, о дороге в файле ни слова.
	_make(World.V_DEEP)
	await wait(0.2)
	if World.village_well.x < 0:
		return
	var well: Vector3i = World.village_well
	var vc: Vector2i = World.village_cell
	# Игрок посадил яблоню — в списке растений она последняя.
	var planted_at: Vector2i = Vector2i(World.spawn_point / float(World.TILE)) + Vector2i(6, 0)
	planted_at.y = World.surface[planted_at.x]
	World.add_planted("apple", planted_at.x, planted_at.y, 5.0)
	var old: Dictionary = Save.gather()
	var wd: Dictionary = old["world"]
	wd.erase("village_way")
	var tiles: PackedByteArray = wd["tiles"]
	for y in range(well.y, vc.y - World.VILLAGE_CAVE_H):
		tiles[y * World.W + well.x] = IDs.T.STONE if y > well.y else IDs.T.GRASS
	wd["tiles"] = tiles
	# В старом файле сакур дороги в списке растений нет: посаженная яблоня стоит на их месте.
	var specs: Array = (old["game"] as Dictionary)["plants"]
	var way_trees: int = World.village_way_trees.size()
	var kept: Array = []
	for s in specs:
		var is_way: bool = false
		for c in World.village_way_trees:
			if int(s[1]) == (c as Vector2i).x and int(s[2]) == (c as Vector2i).y and float(s[3]) < 0.0:
				is_way = true
		if not is_way:
			kept.append(s)
	(old["game"] as Dictionary)["plants"] = kept
	ok("старый файл собран: колодца в клетках нет, сакур дороги в списке растений нет",
			tiles[(well.y + 3) * World.W + well.x] == IDs.T.STONE and kept.size() == specs.size() - way_trees)
	# Мир заново, как при запуске игры: посаженной яблони в нём ещё нет.
	_make(World.V_DEEP)
	var loaded: bool = Save.apply(old)
	await wait(0.2)
	var open: bool = true
	for y in range(well.y, well.z + 1):
		open = open and World.get_tile(well.x, y) == IDs.T.AIR
	ok("старый файл: при загрузке колодец пробит в мире из файла", loaded and open and World.village_well == well,
			"%s" % Save.last_error)
	var reaches: bool = false
	for v in World.village_lianas:
		if (v as Vector3i).x == well.x and (v as Vector3i).y + (v as Vector3i).z == vc.y:
			reaches = _liana_reaches(v)
	ok("старый файл: лиана достаёт до улицы деревни", reaches)
	var apple: Plant = null
	var saplings: int = 0
	for p in World.plants:
		if not is_instance_valid(p):
			continue
		if World.world_to_cell((p as Plant).global_position) == planted_at and (p as Plant).kind == "apple":
			apple = p
		for c in World.village_way_trees:
			if World.world_to_cell((p as Plant).global_position) == c and (p as Plant).born >= 0.0:
				saplings += 1
	ok("старый файл: посаженная яблоня осталась яблоней на своём месте", apple != null and is_equal_approx(apple.born, 5.0))
	ok("старый файл: сакуры дороги — взрослые деревья, а не ростки", saplings == 0, "ростков %d" % saplings)
	# Новый файл дорогу помнит: вторая загрузка клетки не трогает.
	var fresh: Dictionary = Save.gather()
	ok("новый файл помнит, что дорога проложена", int((fresh["world"] as Dictionary).get("village_way", 0)) == World.VILLAGE_WAY)
	# Игрок заложил колодец камнем — это его дело: загрузка нового файла колодец не пробивает.
	World.set_tile(well.x, well.y + 4, IDs.T.STONE)
	var blocked: Dictionary = Save.gather()
	World.set_tile(well.x, well.y + 4, IDs.T.AIR)
	Save.apply(blocked)
	ok("новый файл: заложенный игроком колодец остаётся заложенным", World.get_tile(well.x, well.y + 4) == IDs.T.STONE)


# ------------------------------------------------------------------ ВСЕ КРАЯ

## Дорога в каждом краю: у острова обе лианы достают до земли, к пещере ведёт колодец с
## лианой. Колодцу может не найтись места (в Адском краю мешает лава) — не больше чем в одном
## мире из проверенных; там остаётся табличка «копай вниз» и мягкий мох.
func _all_biomes() -> void:
	for b in [Biomes.MEADOW, Biomes.SNOW, Biomes.MUSHROOM, Biomes.MOUNTAINS, Biomes.HELL]:
		var islands: int = 0
		var island_ways: int = 0
		var caves: int = 0
		var cave_ways: int = 0
		var mossy: Array = []
		for sd in [_seed0, 777]:
			for mode in [World.V_SKY, World.V_DEEP]:
				World.village_force = mode
				make_biome(b, sd)
				if World.village_mode != mode:
					continue
				var reach: int = 0
				for k in World._village_way_lianas.size():
					if _liana_reaches(_way_liana(k)[0]):
						reach += 1
				if mode == World.V_SKY:
					islands += 1
					island_ways += 1 if reach + _island_steps() == 2 else 0
				else:
					caves += 1
					var well: Vector3i = World.village_well
					var star: Vector3i = World.village_lianas[0]
					if well.x >= 0 and (reach >= 1 or (well.x == star.x and _liana_reaches(star))):
						cave_ways += 1
					if not _well_moss().is_empty():
						mossy.append("сид %d: %s" % [sd, str(_well_moss())])
		ok("край %s: на каждый остров с обеих сторон — лиана или шаг с горы" % b, islands > 0 and island_ways == islands,
				"островов %d, с дорогой %d" % [islands, island_ways])
		ok("край %s: в пещеру ведёт колодец с лианой" % b, caves == 0 or cave_ways >= caves - 1,
				"пещер %d, с колодцем %d" % [caves, cave_ways])
		ok("край %s: у колодца ни кочки" % b, mossy.is_empty(), str(mossy))


# ------------------------------------------------------------------ ТЕЛЕФОН

## На лиане палец редко держит джойстик ровно вверх: пока наклон больше вверх-вниз, чем вбок,
## котик лезет прямо. Наклон вбок сильнее, чем вверх, на верхушке — сходит с лианы. Палец
## идёт настоящим путём: касание и перетаскивание через Input, шов сценария пуст.
func _touch_stick() -> void:
	_make(World.V_SKY)
	await wait(0.2)
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if World._village_way_lianas.is_empty() or tc == null:
		ok("сенсорный слой и лиана дороги на месте", false)
		return
	var l: Vector3i = _way_liana(0)[0]
	var tree: Vector2i = _way_liana(0)[1]
	var vc: Vector2i = World.village_cell
	clear_input()
	player.test_input = {}
	tc.set_enabled(true)
	stand_at_cell(Vector2i(l.x, l.y + l.z - 1))
	player.camera.reset_smoothing()
	await wait(0.3)
	# Палец на джойстике: вверх, но на треть — в сторону от острова.
	var away: float = -float(signi(tree.x - l.x))
	var finger: Vector2 = tc.stick_center + Vector2(away * 0.4, -0.9) * tc.stick_radius
	touch_event(0, tc.stick_center, true)
	_drag(0, tc.stick_center, finger)
	var climbed: bool = await wait_until(func() -> bool:
		return player.global_position.y < float((vc.y - 2) * World.TILE), float(l.z) / 5.0 + 5.0)
	ok("телефон: джойстик вверх с наклоном вбок — котик долез до верха лианы и не сошёл с неё", climbed
			and World.world_to_cell(player.global_position).x == l.x and player.on_liana(),
			"котик в %s, лиана в столбце %d" % [World.world_to_cell(player.global_position), l.x])
	await wait(0.5)
	ok("телефон: на верхушке тот же наклон котика не сбрасывает", player.on_liana()
			and World.world_to_cell(player.global_position).x == l.x)
	# Теперь явно вбок, к острову: сходит с лианы на траву острова.
	var to_island: Vector2 = tc.stick_center + Vector2(-away * 0.9, -0.2) * tc.stick_radius
	_drag(0, finger, to_island)
	var landed: bool = await wait_until(func() -> bool:
		return player.on_ground and _feet().y == vc.y, 3.0)
	touch_event(0, to_island, false)
	ok("телефон: джойстик вбок, к острову — котик на острове", landed, "котик над клеткой %s" % _feet())
	await wait(0.1)
	tc.set_enabled(false)
	clear_input()


func _drag(index: int, from: Vector2, to: Vector2) -> void:
	var xf: Transform2D = get_viewport().get_final_transform()
	var e: InputEventScreenDrag = InputEventScreenDrag.new()
	e.index = index
	e.position = xf * to
	e.relative = xf * to - xf * from
	Input.parse_input_event(e)
