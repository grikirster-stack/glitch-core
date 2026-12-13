extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_night_rivals: тени и ниндзя не дружат по сети (docs/adr/0024-night-rivals.md).
##
## Всё считает хост. Ночь, герой клиента стоит рядом с Большим Муром. Хост пускает тень в
## четырёх клетках от Мура: Мур шипит, тень бежит. Клиент видит «ШШШ!» над марионеткой Мура
## и тень, уходящую дальше шести клеток; строку о том, что случилось, хост говорит герою
## клиента. Потом хост пускает звёздочку ниндзя в рой: мотылёк рассыпается — клиенту
## приходит строка «Звёздочка ниндзя рассеяла тень!», без похвалы.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "watch", "hissed", "star", "dispelled", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Большой Мур этого процесса (у клиента — марионетка).
func _giant() -> GiantCat:
	for n in get_tree().get_nodes_in_group("giant_cat"):
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			return n as GiantCat
	return null


## Живые тени этого процесса (у клиента — марионетки).
func _shades() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(n) and not n.is_queued_for_deletion() and bool(n.alive):
			out.append(n)
	return out


func _stand(cell: Vector2i, h: float) -> Vector2:
	return Vector2(float(cell.x * World.TILE) + 8.0, float((cell.y + 1) * World.TILE) - h * 0.5 - 0.5)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = Balance.NIGHT_START + 0.02
	p0.invuln = 1.0e9
	player.invuln = 1.0e9
	GiantCat._scare_told.clear()
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	# Большой Мур — в трёх клетках правее героя клиента; стоит и никуда не идёт.
	var mur_at: Vector2 = _stand(spot + Vector2i(3, 0), 42.0)
	var g: GiantCat = GiantCat.create(mur_at, 5)
	World.add_world_node(g)
	g.global_position = mur_at
	g.home = mur_at
	g._target_x = mur_at.x
	g._idle_t = 600.0
	share_put("plan", {"spot": [spot.x, spot.y]})
	await barrier("plan")

	# --- 1. Тень у Мура: «ШШШ!», тень бежит.
	await barrier("watch", -1, 40.0)
	var made: Array = Threat.spawn_phantom("echo", _stand(spot + Vector2i(7, 0), Player.SIZE.y))
	var shade: Phantom = made[0] if not made.is_empty() else null
	if shade != null:
		shade.global_position = _stand(spot + Vector2i(7, 0), Player.SIZE.y)
	var scared: bool = await wait_until(func() -> bool: return g.shades_scared >= 1, 4.0)
	ok("хост: тень в четырёх клетках от Мура — он шипит, тень бежит от него", scared and shade != null
			and shade._forced_flee > 0.0 and (int(g.net_row()["flags"]) & GiantCat.F_HISS) != 0 and not g.angry(),
			"отогнал %d" % g.shades_scared)
	await barrier("hissed", -1, 40.0)
	for s in _shades():
		s.queue_free()
	g.queue_free()
	await wait(0.3)

	# --- 2. Звёздочка ниндзя летит в рой.
	var ninja: NinjaCat = NinjaCat.create(_stand(spot + Vector2i(7, 0), Player.SIZE.y), 77)
	World.add_world_node(ninja)
	ninja.global_position = _stand(spot + Vector2i(7, 0), Player.SIZE.y)
	ninja._throw_t = 1.0e6
	ninja.set_physics_process(false)
	var pack_at: Vector2 = _stand(spot + Vector2i(4, 0), Player.SIZE.y)
	for m in Threat.spawn_phantom("swarm", pack_at):
		m.global_position = pack_at
		m.set_physics_process(false)
	var pack: int = _shades().size()
	await barrier("star", -1, 40.0)
	var from: Vector2 = ninja.global_position + Vector2(-8.0, -2.0)
	var star: Shuriken = Shuriken.create(from, Vector2(-Balance.SHURIKEN_SPEED, 0.0), ninja)
	World.add_world_node(star)
	star.global_position = from
	var hit: bool = await wait_until(func() -> bool: return _shades().size() < pack, 4.0)
	ok("хост: звёздочка ниндзя рассыпала мотылька роя; героя клиента она не задела", hit and pack >= 2
			and is_equal_approx(p0.hp, p0.max_hp()), "было %d, осталось %d" % [pack, _shades().size()])
	await barrier("dispelled", -1, 40.0)
	for s in _shades():
		s.queue_free()
	ninja.queue_free()
	Game.time_of_day = 0.3
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("spot"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	UI.hud.clear_notes()

	# --- 1. Мур шипит, тень уходит.
	var mur_seen: bool = await wait_until(func() -> bool: return _giant() != null, WAIT)
	ok("c0: Большой Мур виден клиенту", mur_seen and _giant() != null and _giant().net_puppet)
	await barrier("watch")
	var hissed: bool = await wait_until(func() -> bool: return _giant() != null and _giant()._hiss_t > 0.0, WAIT)
	var came: bool = await wait_until(func() -> bool: return not _shades().is_empty(), WAIT)
	var ran: bool = await wait_until(func() -> bool:
		var mur: GiantCat = _giant()
		if mur == null or _shades().is_empty():
			return false
		for s in _shades():
			if (s as Node2D).global_position.distance_to(mur.global_position) <= Balance.GIANT_SCARE_R + 8.0:
				return false
		return true, WAIT)
	ok("c0: над Муром «ШШШ!», тень уходит от него дальше шести клеток", hissed and came and ran)
	ok("c0: клиенту сказано, что случилось; Мур на него не сердится", await wait_until(func() -> bool:
		return note_has("Большой Мур шипит на тени"), 4.0) and _giant() != null and not _giant().angry(), _notes())
	await barrier("hissed")

	# --- 2. Звёздочка ниндзя рассеяла тень.
	UI.hud.clear_notes()
	await barrier("star", -1, 40.0)
	var told: bool = await wait_until(func() -> bool: return note_has(Phantom.DISPELLED_BY_STAR), WAIT)
	ok("c0: строка «Звёздочка ниндзя рассеяла тень!» пришла клиенту — без похвалы", told and not note_has("Хорошая работа"), _notes())
	await barrier("dispelled")
	await barrier("done", -1, 40.0)
	finish()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
