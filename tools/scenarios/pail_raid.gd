extends ScenarioBase
## Ночь и хозяйство (docs/workers.md § 8): тень таскает рыбки из копилки.
##  * тень (та, что не боится света) ночью идёт к копилке с рыбками и вытаскивает по одной;
##    эхо копилку не трогает; днём копилку не тронет никто;
##  * одна тень уносит не больше SHADE_FISH_CARRY рыбок, из одной копилки за ночь — не больше
##    PAIL_NIGHT_LOSS;
##  * хозяину сказано, что делать; кража записана в книгу рыбок графой «тени»;
##  * прогнал тень (сирена, звон сторожа, импульс героя, взрывная волна заряда) или рассеял — она
##    бросает рыбки: они снова в копилке, запись в книге убавляется; копилки уже нет — рыбки
##    хозяину в кошелёк;
##  * тень с добычей — воришка: на котика не нападает, а убегает от него, но медленнее котика —
##    догнал, импульс — рыбки снова в копилке;
##  * сторож у копилки возвращает унесённое своим звоном;
##  * копилку хозяина, которого нет в игре, тени не трогают;
##  * утром хозяину сказано, сколько унесли за ночь; счёт кражи переживает сохранение.

var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var _time0: float = 0.0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_time0 = Game.time_of_day
	Game.time_of_day = minf(0.99, Balance.NIGHT_START + 0.05)
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	await wait(0.3)
	await _steal()
	await _give_back()
	await _impulse()
	await _blast()
	await _runs_away()
	await _killed()
	await _guard()
	_limits()
	await _morning()
	_cleanup()
	finish()


func _pail() -> FishPail:
	return World.machines.get(Vector2i(_bx + 4, _row)) as FishPail


func _lost() -> int:
	return int(Farm.ledger_of(player)["now"][Farm.LED_LOST])


## Тень у самой копилки: цель найдена, первая рыбка — через мгновение.
func _shade_at(pail: FishPail) -> Phantom:
	var shade: Phantom = spawn_phantom_at(pail.global_position + Vector2(10.0, -4.0), "shade") as Phantom
	await wait_until(func() -> bool: return shade.target_machine == pail, 3.0)
	shade._drain_t = 0.1
	return shade


func _clear_shades() -> void:
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p):
			p.queue_free()
	await wait(0.2)


# ------------------------------------------------------------------ КРАЖА

func _steal() -> void:
	var pail: FishPail = put_machine("Pail", Vector2i(_bx + 4, _row), 0) as FishPail
	pail.stamp(player)
	pail.put(10)
	ok("ночью копилку с рыбками можно обокрасть, пустую — нет", pail.can_be_robbed() and Game.is_night())
	var echo: Phantom = spawn_phantom_at(pail.global_position + Vector2(40.0, -4.0), "echo") as Phantom
	ok("эхо копилку не трогает", echo != null and not echo._is_prey(pail))
	echo.queue_free()
	var shade: Phantom = await _shade_at(pail)
	ok("тень ночью идёт к копилке с рыбками", shade.target_machine == pail and shade._is_prey(pail))
	var one: bool = await wait_until(func() -> bool: return shade.loot_fish == 1, 3.0)
	ok("тень вытащила рыбку: в копилке на одну меньше, запись в книге — «тени»", one and pail.fish == 9 and _lost() == 1
			and FarmBoard.led_line(Farm.ledger_of(player), "now").contains("потери в копилках −1"),
			FarmBoard.led_line(Farm.ledger_of(player), "now"))
	ok("хозяину сказано, как её прогнать: импульс, сирена, взрыв, сторож", note_has("Тень таскает рыбки из копилки")
			and note_has("импульсом, сиреной, взрывом или звоном сторожа"), str(note_texts()))
	ok("пакет сети несёт «тень с добычей»", (int(shade.net_row()["flags"]) & NetCodec.PHF_LOOT) != 0)
	shade._drain_t = 0.1
	var two: bool = await wait_until(func() -> bool: return shade.loot_fish == Balance.SHADE_FISH_CARRY, 3.0)
	shade._drain_t = 0.1
	await wait(0.8)
	ok("одна тень уносит не больше %d рыбок и отходит от копилки" % Balance.SHADE_FISH_CARRY, two
			and shade.loot_fish == Balance.SHADE_FISH_CARRY and pail.fish == 10 - Balance.SHADE_FISH_CARRY
			and shade.target_machine != pail and not shade._is_prey(pail), "в копилке %d" % pail.fish)


# ------------------------------------------------------------------ ПРОГНАЛ — ВЕРНУЛ

func _give_back() -> void:
	var pail: FishPail = _pail()
	var shade: Phantom = null
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p) and int(p.get("loot_fish")) > 0:
			shade = p
	ok("тень с добычей ещё рядом", shade != null)
	if shade == null:
		return
	# Как сирена и звон сторожа: force_flee.
	shade.force_flee(5.0, pail.global_position)
	ok("прогнал тень — она бросила рыбки: они снова в копилке, запись в книге убавилась", shade.loot_fish == 0
			and pail.fish == 10 and _lost() == 0 and note_has("Тень бросила рыбки") and note_has("снова в копилке"),
			"в копилке %d, в книге %d" % [pail.fish, _lost()])
	ok("тень без добычи больше не несёт флаг", (int(shade.net_row()["flags"]) & NetCodec.PHF_LOOT) == 0)
	await _clear_shades()


## Импульс героя (Q) рядом с тенью: игра обещает «прогони её — импульсом…» — рыбки снова
## в копилке, хотя тень от импульса не бежит, а только оглушена (#591).
func _impulse() -> void:
	var pail: FishPail = _pail()
	var shade: Phantom = await _shade_at(pail)
	var one: bool = await wait_until(func() -> bool: return shade.loot_fish == 1, 3.0)
	var fish_mid: int = pail.fish
	var from: Vector2 = player.global_position
	player.global_position = pail.global_position + Vector2(-48.0, 0.0)
	player.emp_cd = 0.0
	player._empulse()
	ok("импульс героя: тень бросила рыбку — она снова в копилке, запись в книге убавилась", one
			and shade.loot_fish == 0 and pail.fish == fish_mid + 1 and _lost() == 0 and shade.stun > 0.0,
			"в копилке %d → %d, в книге %d" % [fish_mid, pail.fish, _lost()])
	player.global_position = from
	await _clear_shades()


## Взрывная волна заряда рядом с тенью (Blast.wave): игра обещает «прогони её — … взрывом…» —
## тень бросает рыбки и бежит, как от сирены (разбор зарядов и плюха, #1516). Героя на время
## волны уводим: толчок ему в этой проверке не нужен.
func _blast() -> void:
	var pail: FishPail = _pail()
	var shade: Phantom = await _shade_at(pail)
	var one: bool = await wait_until(func() -> bool: return shade.loot_fish == 1, 3.0)
	var fish_mid: int = pail.fish
	var from: Vector2 = player.global_position
	player.global_position = pail.global_position + Vector2(-960.0, 0.0)
	UI.hud.clear_notes()
	var center: Vector2i = World.world_to_cell(shade.global_position) + Vector2i(Balance.DYNAMITE_RADIUS, 0)
	Blast.wave(center, Balance.DYNAMITE_RADIUS, false)
	player.global_position = from
	player.vel = Vector2.ZERO
	ok("взрывная волна динамита: тень бросила рыбку и бежит — рыбка снова в копилке, запись в книге убавилась", one
			and shade.loot_fish == 0 and pail.fish == fish_mid + 1 and _lost() == 0
			and int(shade.state) == Phantom.St.FLEE and note_has("Тень бросила рыбки"),
			"в копилке %d → %d, в книге %d, тень %d" % [fish_mid, pail.fish, _lost(), int(shade.state)])
	await _clear_shades()


## Тень с добычей — воришка (docs/workers.md § 8): набрала рыбок — на котика не нападает, а
## убегает от него; котик быстрее — догнал, импульс, и рыбки снова в копилке.
func _runs_away() -> void:
	var pail: FishPail = _pail()
	var home: Vector2 = player.global_position
	var shade: Phantom = await _shade_at(pail)
	var one: bool = await wait_until(func() -> bool: return shade.loot_fish == 1, 3.0)
	shade._drain_t = 0.1
	var full: bool = await wait_until(func() -> bool:
		return shade.loot_fish == Balance.SHADE_FISH_CARRY and shade.target_machine == null, 3.0)
	var fish_mid: int = pail.fish
	var strikes0: int = shade.strikes
	# Котик подходит к тени слева — она бежит вправо, по коридору.
	player.global_position = Vector2(shade.global_position.x - 64.0, home.y)
	var d0: float = shade.global_position.distance_to(player.global_position)
	var ran: bool = await wait_until(func() -> bool: return int(shade.state) == Phantom.St.FLEE, 2.0)
	await wait(0.6)
	var d1: float = shade.global_position.distance_to(player.global_position)
	ok("тень с рыбками на котика не нападает, а убегает от него", one and full and ran and d1 > d0 + 24.0
			and shade.strikes == strikes0 and shade.loot_fish == Balance.SHADE_FISH_CARRY,
			"было %.0f px, стало %.0f, ударов %d" % [d0, d1, shade.strikes - strikes0])
	ok("бежит медленнее котика: его можно догнать", shade._move_speed(0.0) < Player.SPEED,
			"%.0f px/с против %.0f" % [shade._move_speed(0.0), Player.SPEED])
	player.global_position = Vector2(shade.global_position.x - 48.0, home.y)
	player.emp_cd = 0.0
	player._empulse()
	ok("догнал и дал импульс — тень бросила рыбки, они снова в копилке", shade.loot_fish == 0
			and pail.fish == fish_mid + Balance.SHADE_FISH_CARRY and _lost() == 0,
			"в копилке %d → %d, в книге %d" % [fish_mid, pail.fish, _lost()])
	player.global_position = home
	await _clear_shades()


func _killed() -> void:
	var pail: FishPail = _pail()
	var shade: Phantom = await _shade_at(pail)
	var one: bool = await wait_until(func() -> bool: return shade.loot_fish == 1, 3.0)
	# Копилку сняли, пока тень несёт рыбку: рыбка вернётся хозяину в кошелёк.
	var cell: Vector2i = pail.cell
	World.machines.erase(cell)
	pail.fish = 0
	pail.queue_free()
	await wait(0.2)
	Game.fish_in_scenario = true
	var wallet0: int = Profile.read_fish()
	shade.take_damage(9999.0, shade.global_position + Vector2(8.0, 0.0))
	await wait(0.2)
	var paid: int = Profile.read_fish() - wallet0
	Game.fish_in_scenario = false
	ok("рассеял тень с рыбкой, а копилки уже нет — рыбка хозяину в кошелёк", one and paid >= 1, "в кошелёк +%d" % paid)
	await _clear_shades()
	var fresh: FishPail = put_machine("Pail", cell, 0) as FishPail
	fresh.stamp(player)
	fresh.put(10)
	Farm.state(_uid)["led"] = Farm.led_fresh()


# ------------------------------------------------------------------ СТОРОЖ

func _guard() -> void:
	var pail: FishPail = _pail()
	var post: WorkGuard = put_machine("Guard", Vector2i(_bx + 6, _row), 0) as WorkGuard
	post.stamp(player)
	post.hire(player, 0)
	var shade: Phantom = await _shade_at(pail)
	var one: bool = await wait_until(func() -> bool: return shade.loot_fish == 1, 3.0)
	var fish_mid: int = pail.fish
	var n: int = post.scare()
	ok("звон сторожа: тень у копилки бросает рыбку и бежит", one and n >= 1 and shade.loot_fish == 0
			and pail.fish == fish_mid + 1 and int(shade.state) == Phantom.St.FLEE and _lost() == 0,
			"в копилке %d → %d" % [fish_mid, pail.fish])
	await _clear_shades()
	post.worker = 0
	World.machines.erase(post.cell)
	post.queue_free()
	Game.workers_waiting.erase(_uid)


# ------------------------------------------------------------------ ПРЕДЕЛЫ

func _limits() -> void:
	var pail: FishPail = _pail()
	pail.fish = 20
	pail.robbed = 0
	Farm.state(_uid)["led"] = Farm.led_fresh()
	var taken: int = 0
	for i in 12:
		if pail.rob():
			taken += 1
	ok("за ночь из одной копилки — не больше %d рыбок" % Balance.PAIL_NIGHT_LOSS, taken == Balance.PAIL_NIGHT_LOSS
			and pail.fish == 20 - Balance.PAIL_NIGHT_LOSS and not pail.can_be_robbed() and _lost() == Balance.PAIL_NIGHT_LOSS,
			"унесли %d" % taken)
	var d: Dictionary = pail.save_state()
	var loaded: FishPail = FishPail.new()
	loaded.load_state(d)
	ok("счёт ночной кражи переживает сохранение", loaded.robbed == Balance.PAIL_NIGHT_LOSS and loaded.robbed_day == Game.day_number
			and loaded.fish == pail.fish)
	loaded.free()
	var night: float = Game.time_of_day
	Game.time_of_day = 0.3
	pail.robbed = 0
	ok("днём копилку не тронет никто", not pail.can_be_robbed() and not pail.rob())
	Game.time_of_day = night
	# Хозяин вышел из игры (сервер): защитить копилку некому — тени её не трогают.
	pail.owner_uid = _uid + 900
	var away: bool = not pail.can_be_robbed()
	pail.owner_uid = -1
	var nobody: bool = not pail.can_be_robbed()
	pail.owner_uid = _uid
	ok("копилку хозяина, которого нет в игре, и ничью тени не трогают", away and nobody and pail.can_be_robbed())
	pail.robbed = Balance.PAIL_NIGHT_LOSS
	pail.robbed_day = Game.day_number


# ------------------------------------------------------------------ УТРО

func _morning() -> void:
	var pail: FishPail = _pail()
	var day: int = Game.day_number
	Game.day_number = day + 1
	Game.time_of_day = 0.3
	var told: bool = await wait_until(func() -> bool: return note_has("Ночью тени унесли из копилки"), 3.0)
	ok("утром хозяину сказано, сколько унесли и что поставить", told and note_has(FishPail.fishes(Balance.PAIL_NIGHT_LOSS))
			and note_has("пост сторожа") and pail.robbed == 0)
	ok("вчерашняя кража — в книге прошлой смены", FarmBoard.led_line(Farm.ledger_of(player), "was").contains(
			"потери в копилках −%d" % Balance.PAIL_NIGHT_LOSS), FarmBoard.led_line(Farm.ledger_of(player), "was"))
	Game.day_number = day


func _cleanup() -> void:
	for dx in [4, 6]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			World.machines.erase(m.cell)
			m.queue_free()
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p):
			p.queue_free()
	Game.workers_waiting.erase(_uid)
	Game.farm.clear()
	Game.time_of_day = _time0
	Game.fish_in_scenario = true
