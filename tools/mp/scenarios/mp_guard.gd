extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_guard (docs/workers.md § 3, этап 7 хозяйства; аудит 2026-12, § 19): пост сторожа у героя
## клиента. Сторожа считает хост; клиенту хватает общего хвоста рабочего места — по нему он
## знает, спит ли сторож и на дежурстве ли.
##
## Хост ставит клиенту копилку с рыбками и пост, нанимает сторожа. Днём у клиента сторож «спит
## до заката», фонарь на столбе погашен. Ночью у клиента «сторожит», и фонарь горит настоящим
## светом. Тень тащит рыбку из копилки клиента; на середине обхода сторож звонит — тень бросает
## рыбку и убегает: у клиента рыбка снова в копилке, а у поста счёт «прогнал теней: 1».

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "day", "night", "rang", "done"]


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
	Game.time_of_day = 0.3
	Game.farm.clear()
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	p0.invuln = 1.0e9
	var pail_c: Vector2i = spot + Vector2i(2, 0)
	var post_c: Vector2i = spot + Vector2i(4, 0)
	MachineBase.place_machine("Pail", pail_c)
	MachineBase.place_machine("Guard", post_c)
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	var post: WorkGuard = World.machines.get(post_c) as WorkGuard
	if pail == null or post == null:
		ok("копилка и пост поставлены", false)
		await _skip(BARS)
		finish()
		return
	pail.stamp(p0)
	pail.put(10)
	post.stamp(p0)
	post.hire(p0, 0)
	ok("хост: днём сторож клиента спит", await wait_until(func() -> bool:
		return post.state == Workplace.St.SLEEP, WAIT), post.status_line())
	share_put("plan", {"pail": [pail_c.x, pail_c.y], "post": [post_c.x, post_c.y], "name": post.worker_name()})
	await barrier("plan")
	await barrier("day", -1, 40.0)

	# --- Ночь: сторож выходит на обход, фонарь на столбе горит.
	Game.time_of_day = minf(0.99, Balance.NIGHT_START + 0.05)
	ok("хост: ночью сторож на обходе, фонарь горит", await wait_until(func() -> bool:
		return post.state == Workplace.St.WORK and post.on_duty() and not post._light.is_empty(), WAIT), post.status_line())
	await barrier("night", -1, 40.0)

	# --- Тень тащит рыбку из копилки клиента; звон на середине обхода её прогоняет.
	var made: Array = Threat.spawn_phantom("shade", pail.global_position + Vector2(10.0, -4.0))
	var shade: Phantom = made[0] as Phantom if not made.is_empty() else null
	var aimed: bool = shade != null and await wait_until(func() -> bool: return shade.target_machine == pail, 4.0)
	if shade != null:
		shade._drain_t = 0.1
	var stolen: bool = shade != null and await wait_until(func() -> bool: return shade.loot_fish == 1, 4.0)
	ok("хост: тень вытащила рыбку из копилки клиента", aimed and stolen and pail.fish == 9, "в копилке %d" % pail.fish)
	var moved0: int = post.moved
	post._timer = post._trip * 0.5 + 0.05
	var rang: bool = await wait_until(func() -> bool: return post.moved > moved0, 4.0)
	ok("хост: сторож позвонил — тень убегает и бросила рыбку, счёт поста 1", rang and post.moved == 1
			and shade != null and is_instance_valid(shade) and int(shade.get("state")) == Phantom.St.FLEE and pail.fish == 10,
			"прогнал %d, в копилке %d" % [post.moved, pail.fish])
	await barrier("rang", -1, 40.0)
	await barrier("done", -1, 40.0)
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p):
			p.queue_free()
	Game.farm.clear()
	share_clear(["plan"])
	finish()


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("post"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var pail_c: Vector2i = Vector2i(int(plan["pail"][0]), int(plan["pail"][1]))
	var post_c: Vector2i = Vector2i(int(plan["post"][0]), int(plan["post"][1]))
	var came: bool = await wait_until(func() -> bool:
		return World.machines.get(pail_c) is FishPail and World.machines.get(post_c) is WorkGuard, WAIT)
	ok("c0: копилка и пост пришли клиенту", came)
	var pail: FishPail = World.machines.get(pail_c) as FishPail
	var post: WorkGuard = World.machines.get(post_c) as WorkGuard
	if pail == null or post == null:
		await _skip(BARS.slice(1))
		finish()
		return

	# --- День: сторож спит, фонарь погашен. Фонарь гаснет в _process поста (_sync_light), кадром
	# позже записи сети: ждём и его, а не только «спит» (редкий провал CI — проверка успевала
	# между записью и кадром).
	var asleep: bool = await wait_until(func() -> bool:
		return (post.worker > 0 and post.state == Workplace.St.SLEEP and not post.on_duty()
				and post._light.is_empty() and post.logic_hint().contains("спит до заката")), WAIT)
	ok("c0: пост свой, у него сторож с тем же именем, что у хоста", post.mine(player)
			and post.worker_name() == String(plan.get("name", "")), "%s / %s" % [post.worker_name(), str(plan.get("name"))])
	ok("c0: днём сторож спит до заката, фонарь на столбе погашен", asleep and not post.on_duty()
			and post._light.is_empty() and post.logic_hint().contains("спит до заката"), post.logic_hint())
	await barrier("day")

	# --- Ночь: сторожит, фонарь горит у клиента настоящим светом.
	var lit: bool = await wait_until(func() -> bool: return post.on_duty() and not post._light.is_empty(), WAIT)
	ok("c0: ночью сторож на дежурстве — фонарь на столбе горит у клиента", lit
			and World.light_at(post_c) > 0.5 and post.logic_hint().contains("сторожит"),
			"свет у поста %.2f, %s" % [World.light_at(post_c), post.logic_hint()])
	await barrier("night")

	# --- Звон: тень бросила рыбку, у поста счёт.
	await barrier("rang", -1, 40.0)
	var counted: bool = await wait_until(func() -> bool: return post.moved == 1, WAIT)
	var back: bool = await wait_until(func() -> bool: return pail.fish == 10, WAIT)
	ok("c0: сторож прогнал тень — рыбка снова в копилке клиента, у поста «прогнал теней: 1»", counted and back
			and post.count_text() == "прогнал теней: 1" and post.logic_hint().contains("прогнал 1"),
			"в копилке %d, %s" % [pail.fish, post.logic_hint()])
	await barrier("done")
	finish()
