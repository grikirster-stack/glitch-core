extends ScenarioBase
## Тени и ниндзя не дружат (docs/adr/0024-night-rivals.md, docs/cats.md «Враги-котики»).
##  * звёздочка ниндзя, встретив тень на пути, ранит её и до героя не долетает; тень идёт к
##    бросившему, а не к герою; рой рассыпается с одной звёздочки — «Звёздочка ниндзя
##    рассеяла тень!», ни счёта, ни рыбок герою за неё нет;
##  * тень налёта на базу звёздочка ранит, но с курса не сбивает;
##  * тень подошла к ниндзя вплотную — он уходит от неё дымовым шагом;
##  * Большой Мур отгоняет теней от себя: тень ближе шести клеток — «ШШШ!», и она бежит от него;
##    спящий Мур для этого просыпается; на героя он не сердится; герою рядом об этом говорят
##    один раз; тень дальше шести клеток и тень налёта его не замечают.

var _floor_y: float = 0.0
var _mid_x: float = 0.0


func run() -> void:
	await wait(0.3)
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	Game.time_of_day = Balance.NIGHT_START + 0.02
	_clearing()
	await _star_hits_shade()
	await _star_dispels_swarm()
	await _raid_keeps_course()
	await _ninja_shy()
	await _giant_scares()
	_cleanup()
	clear_input()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	finish()


func _cleanup() -> void:
	for g in ["cat_mob", "shuriken", "phantom"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()


## Ровная каменная площадка в стороне от лагеря: звёздочкам и теням ничто не мешает.
func _clearing() -> void:
	var x: int = World.beacon_cell.x - 55
	var row: int = World.surface[x]
	for c in range(x - 30, x + 31):
		World.set_tile(c, row, IDs.T.STONE)
		for y in range(row - 5, row):
			World.set_tile(c, y, IDs.T.AIR)
	_mid_x = World.cell_to_world(Vector2i(x, row)).x
	_floor_y = float(row * World.TILE)


## Точка на полу площадки в dx px от её середины, для тела высотой h.
func _at(dx: float, h: float = Player.SIZE.y) -> Vector2:
	return Vector2(_mid_x + dx, _floor_y - h * 0.5 - 0.5)


## Ниндзя на площадке: стоит, не бросает и не ходит, пока сценарий не разрешит.
func _ninja(dx: float) -> NinjaCat:
	var n: NinjaCat = NinjaCat.create(_at(dx), 77)
	World.add_world_node(n)
	n.global_position = _at(dx)
	n._throw_t = 1.0e6
	n.set_physics_process(false)
	return n


## Тень на площадке; frozen — стоит, пока сценарий не разрешит.
func _shade(dx: float, kind: String = "echo", frozen: bool = true) -> Phantom:
	var p: Phantom = spawn_phantom_at(_at(dx), kind) as Phantom
	if p != null:
		p.global_position = _at(dx)
		p.set_physics_process(not frozen)
	return p


## Звёздочка ниндзя, летящая из точки dx в героя.
func _star(ninja: NinjaCat, dx: float) -> Shuriken:
	var from: Vector2 = _at(dx) + Vector2(0.0, -2.0)
	var s: Shuriken = Shuriken.create(from, (player.global_position - from).normalized() * Balance.SHURIKEN_SPEED, ninja)
	World.add_world_node(s)
	s.global_position = from
	return s


func _stand_hero(dx: float) -> void:
	clear_input()
	player.global_position = _at(dx)
	player.vel = Vector2.ZERO


# ------------------------------------------------------------------ ЗВЁЗДОЧКА И ТЕНЬ

func _star_hits_shade() -> void:
	_stand_hero(0.0)
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	await wait(0.3)
	var ninja: NinjaCat = _ninja(170.0)
	var shade: Phantom = _shade(80.0)
	ok("на площадке герой, тень и ниндзя: тень — между ними", shade != null and is_instance_valid(ninja)
			and shade.global_position.x > player.global_position.x and shade.global_position.x < ninja.global_position.x)
	if shade == null:
		return
	var hp0: float = shade.hp
	var hero_hp: float = player.hp
	var kills0: int = Game.stats_kills
	var fish0: int = Profile.read_fish()
	var star: int = _star(ninja, 160.0).get_instance_id()   # звёздочка исчезнет — в лямбде не ссылка, а id
	var hit: bool = await wait_until(func() -> bool: return not is_instance_id_valid(star) or shade.hp < hp0, 3.0)
	await wait(0.1)
	ok("звёздочка ниндзя ранила тень на %d — как звёздочка героя" % int(Balance.SHURIKEN_SHADE_DMG), hit and is_instance_valid(shade)
			and is_equal_approx(shade.hp, hp0 - Balance.SHURIKEN_SHADE_DMG), "%.0f → %.0f" % [hp0, shade.hp])
	ok("и до героя не долетела: звёздочки нет, герой цел", not is_instance_id_valid(star) and is_equal_approx(player.hp, hero_hp),
			"здоровье героя %.0f" % player.hp)
	ok("тень идёт разбираться с ниндзя: её цель — место бросившего, а не герой", shade.approach_t > 0.0
			and shade.approach_at.distance_to(ninja.global_position) < 4.0 and shade.state == Phantom.St.CHASE,
			"цель %s, ниндзя %s" % [str(shade.approach_at), str(ninja.global_position)])
	ok("герою за это ни счёта, ни рыбок", Game.stats_kills == kills0 and Profile.read_fish() == fish0)
	# Тень отпущена: за время обиды она уходит от героя к ниндзя.
	var x0: float = shade.global_position.x
	shade.set_physics_process(true)
	var went: bool = await wait_until(func() -> bool: return is_instance_valid(shade) and shade.global_position.x > x0 + 24.0, 3.0)
	ok("и правда идёт к нему — от героя прочь", went, "%.0f → %.0f px" % [x0, shade.global_position.x if is_instance_valid(shade) else -1.0])
	_cleanup()
	await wait(0.2)


func _star_dispels_swarm() -> void:
	_stand_hero(0.0)
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	var ninja: NinjaCat = _ninja(170.0)
	var moth: Phantom = _shade(80.0, "swarm")
	ok("рой появился", moth != null)
	if moth == null:
		return
	for other in get_tree().get_nodes_in_group("phantom"):
		other.set_physics_process(false)
	var pack: int = get_tree().get_nodes_in_group("phantom").size()
	var kills0: int = Game.stats_kills
	var fish0: int = Profile.read_fish()
	UI.hud.clear_notes()
	var star: int = _star(ninja, 160.0).get_instance_id()
	# Мотыльки стаи стоят в одной точке: звёздочка заденет первого на пути.
	var gone: bool = await wait_until(func() -> bool: return not is_instance_id_valid(star), 3.0)
	await wait(0.15)
	var left: int = 0
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p) and not p.is_queued_for_deletion() and bool(p.alive):
			left += 1
	ok("мотылёк роя рассыпался с одной звёздочки ниндзя", gone and left == pack - 1, "было %d, осталось %d" % [pack, left])
	ok("герою говорят, кто это сделал, и не хвалят", note_has(Phantom.DISPELLED_BY_STAR) and not note_has("Хорошая работа"), _notes())
	ok("в счёт героя и в его кошелёк такая тень не идёт", Game.stats_kills == kills0 and Profile.read_fish() == fish0,
			"рассеяно героем %d, рыбок %d" % [Game.stats_kills - kills0, Profile.read_fish() - fish0])
	_cleanup()
	await wait(0.2)


func _raid_keeps_course() -> void:
	_stand_hero(0.0)
	var ninja: NinjaCat = _ninja(170.0)
	var shade: Phantom = _shade(80.0)
	if shade == null:
		ok("тень налёта появилась", false)
		return
	shade.raid = true
	var hp0: float = shade.hp
	var star: int = _star(ninja, 160.0).get_instance_id()
	await wait_until(func() -> bool: return not is_instance_id_valid(star), 3.0)
	ok("тень налёта звёздочка ранит, но с курса на базу не сбивает", is_equal_approx(shade.hp, hp0 - Balance.SHURIKEN_SHADE_DMG)
			and shade.approach_t <= 0.0, "здоровье %.0f, обида %.1f с" % [shade.hp, shade.approach_t])
	shade.raid = false
	_cleanup()
	await wait(0.2)


# ------------------------------------------------------------------ НИНДЗЯ СТОРОНИТСЯ ТЕНЕЙ

func _ninja_shy() -> void:
	# Герой далеко в стороне: ниндзя держит дистанцию до него и никуда не идёт.
	_stand_hero(-120.0)
	player.invuln = 1.0e9
	var ninja: NinjaCat = _ninja(0.0)
	ninja._smoke_cd = 0.0
	ninja.set_physics_process(true)
	await wait(0.4)
	var far: Phantom = _shade(Balance.NINJA_SHADE_SHY + 60.0)
	await wait(0.6)
	ok("тень поодаль ниндзя не тревожит", ninja.shade_steps == 0 and is_instance_valid(ninja), "шагов %d" % ninja.shade_steps)
	if far != null:
		far.queue_free()
	var was: Vector2 = ninja.global_position
	var near: Phantom = _shade(ninja.global_position.x - _mid_x + 20.0)
	var stepped: bool = await wait_until(func() -> bool: return ninja.shade_steps >= 1, 2.0)
	var gap: float = ninja.global_position.distance_to(near.global_position) if near != null else 0.0
	ok("тень подошла вплотную — ниндзя ушёл от неё дымовым шагом", stepped and gap >= Balance.NINJA_KEEP_MIN
			and ninja.global_position.distance_to(was) > 60.0, "до тени %.0f px" % gap)
	ok("следующий дымовой шаг — не раньше, чем через %.0f с" % Balance.NINJA_SMOKE_CD, ninja._smoke_cd > Balance.NINJA_SMOKE_CD - 1.0)
	_cleanup()
	await wait(0.2)


# ------------------------------------------------------------------ БОЛЬШОЙ МУР

func _giant_scares() -> void:
	_stand_hero(-40.0)
	player.invuln = 1.0e9
	UI.hud.clear_notes()
	GiantCat._scare_told.clear()
	var g: GiantCat = GiantCat.create(_at(0.0, 42.0), 5)
	World.add_world_node(g)
	g.global_position = _at(0.0, 42.0)
	g.home = g.global_position
	g._target_x = g.global_position.x
	g._idle_t = 60.0
	await wait(0.4)
	# Тень дальше шести клеток Мура не замечает, тень налёта — тоже.
	var far: Phantom = _shade(Balance.GIANT_SCARE_R + 70.0)
	var raider: Phantom = _shade(50.0)
	if raider != null:
		raider.raid = true
	await wait(0.7)
	ok("тень дальше шести клеток и тень налёта Мур не трогает", g.shades_scared == 0 and far != null and far._forced_flee <= 0.0
			and raider != null and raider._forced_flee <= 0.0 and g._hiss_t <= 0.0, "отогнал %d" % g.shades_scared)
	if far != null:
		far.queue_free()
	if raider != null:
		raider.queue_free()
	await wait(0.1)
	# Тень в четырёх клетках от Мура: «ШШШ!» — и она бежит.
	var shade: Phantom = _shade(64.0, "echo", false)
	if shade == null:
		ok("тень у Мура появилась", false)
		return
	var scared: bool = await wait_until(func() -> bool: return g.shades_scared >= 1, 2.0)
	ok("тень ближе шести клеток — Мур шипит «ШШШ!», тень бежит от него", scared and g._hiss_t > 0.0
			and shade._forced_flee > 0.0 and shade.state == Phantom.St.FLEE and (g.net_row()["flags"] & GiantCat.F_HISS) != 0,
			"гон %.1f с, флаги %d" % [shade._forced_flee, int(g.net_row()["flags"])])
	ok("на героя Мур не сердится: это не обида", not g.angry() and g.offender == null)
	ok("герою рядом сказано, что случилось", note_has("Большой Мур шипит на тени"), _notes())
	var ran: bool = await wait_until(func() -> bool:
		return not is_instance_valid(shade) or shade.global_position.distance_to(g.global_position) > Balance.GIANT_SCARE_R + 16.0, 5.0)
	ok("тень убежала дальше шести клеток", ran, "%.0f px" % (shade.global_position.distance_to(g.global_position) if is_instance_valid(shade) else -1.0))
	_cleanup_shades()
	# Спящий Мур просыпается, чтобы зашипеть; второй раз за смену герою об этом не говорят.
	g.state = GiantCat.St.NAP
	g._scare_cd = 0.0
	g._hiss_t = 0.0
	var before: int = g.shades_scared
	UI.hud.clear_notes()
	await wait(0.4)
	var second: Phantom = _shade(-64.0, "echo", false)
	var woke: bool = await wait_until(func() -> bool: return g.shades_scared > before, 2.0)
	ok("спящий Мур проснулся и отогнал тень", woke and not g.sleeping() and second != null and second._forced_flee > 0.0)
	ok("второй раз за смену герою об этом не говорят", not note_has("Большой Мур шипит на тени"), _notes())
	g.queue_free()
	_cleanup()
	await wait(0.2)


func _cleanup_shades() -> void:
	for p in get_tree().get_nodes_in_group("phantom"):
		p.queue_free()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
