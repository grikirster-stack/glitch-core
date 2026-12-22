extends "res://tools/mp/scenarios/mp_coop_base.gd"
## Налёт видят и отбивают все (ADR-006 § 4): друг по сети получает ту же плашку, метку на
## карте и уведомление, что хозяин игры; прогнал тень он — награда его. Раньше фаза и цель
## приходили, а показывать их клиенту было нечем: он не знал о налёте ничего.

const STEP: float = 0.05
const WAIT: float = 60.0

var _home: Vector2i = Vector2i.ZERO
var _day: int = 2


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	_home = World.beacon_cell + Vector2i(6, -3)
	_yard()
	MachineBase.place_machine("Chest", _home)
	var pal: Player = hero_of(0)
	for h in [player, pal]:
		h.invuln = 1.0e9
	player.global_position = World.cell_to_world(_home) + Vector2(-60.0 * World.TILE, 0.0)
	await barrier("in")

	# Первая ночь: тень прогоняет друг, хозяин игры далеко.
	var ph: Phantom = await _until_gnaw()
	ok("тень дошла и грызёт", ph != null, "фаза %d" % Game.raid_phase)
	var mine: int = player.inv.count_of(IDs.I.SCRAP)
	var his: int = pal.inv.count_of(IDs.I.SCRAP)
	pal.global_position = World.cell_to_world(Game.raid_target) + Vector2(-18.0, 0.0)
	pal.vel = Vector2.ZERO
	await _while_raid()
	ok("друг отбил налёт взмахами", Game.raid_phase == 3 and Game.raid_damage == "",
			"фаза %d, «%s»" % [Game.raid_phase, Game.raid_damage])
	ok("награда — тому, кто отбивал", pal.inv.count_of(IDs.I.SCRAP) == his + 2
			and player.inv.count_of(IDs.I.SCRAP) == mine,
			"друг %d → %d, хозяин %d → %d" % [his, pal.inv.count_of(IDs.I.SCRAP), mine, player.inv.count_of(IDs.I.SCRAP)])
	await barrier("won")
	RaidCommon.tick(Game.raid_remain + 0.3)
	ok("итог сошёл", Game.raid_phase == 0, str(Game.raid_phase))
	await barrier("calm")

	# Вторая ночь: отбивать некому — друг видит, что сломано и чем чинить.
	ph = await _until_gnaw()
	ok("вторая ночь: тень грызёт", ph != null, "фаза %d" % Game.raid_phase)
	if ph != null:
		ph.raid_gnaw = Balance.RAID_GNAW
	await _while_raid()
	ok("постройка сломана", Game.raid_damage == "device", Game.raid_damage)
	await barrier("broken")
	finish()


## Ночь налёта до первого укуса. null — тень не дошла.
func _until_gnaw() -> Phantom:
	_day += 1
	RaidCommon.arm(_day)
	Threat.tick(STEP)
	await wait(1.0)   # предупреждение друг видит до контакта
	RaidCommon.tick(Game.raid_remain + 0.1)
	var t: float = 0.0
	while t < Balance.RAID_CONTACT_MAX and Game.raid_phase == 2:
		t += await _step()
		for ph in RaidCommon.raid_phantoms():
			if ph.raid_gnawing:
				return ph
	return null


func _while_raid() -> void:
	var t: float = 0.0
	while Game.raid_phase == 2 and t < Balance.RAID_GNAW + 8.0:
		t += await _step()


## Кадр налёта: директор в сценарии молчит, тикаем сами — на столько, сколько прошло у физики.
func _step() -> float:
	Game.time_of_day = 0.70
	var t0: float = now()
	await wait(STEP)
	var dt: float = now() - t0
	Threat.tick(dt)
	return dt


## Ровный двор вокруг сундука: пол под лапами, воздух над ним.
func _yard() -> void:
	for x in range(-8, 9):
		for y in range(-4, 1):
			var c: Vector2i = _home + Vector2i(x, y)
			if not World.machines.has(c):
				World.set_tile(c.x, c.y, IDs.T.AIR)
		World.set_tile(_home.x + x, _home.y + 1, IDs.T.STONE)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	var warned: bool = await wait_until(func() -> bool: return Game.raid_phase == 1, WAIT)
	ok("друг видит предупреждение на плашке", warned and RaidCommon.plate().contains("Налёт с"), "«%s»" % RaidCommon.plate())
	ok("сторона пришла", Threat.raid_side != "" and RaidCommon.plate().contains(tr(Threat.raid_side)), Threat.raid_side)
	ok("на карте друга метка у цели", UI.hud.raid_cell == Game.raid_target and Game.raid_target.x >= 0, str(UI.hud.raid_cell))

	var gnaws: bool = await wait_until(func() -> bool: return RaidCommon.plate().contains("грызёт"), WAIT)
	ok("друга зовут отбить", gnaws, "«%s»" % RaidCommon.plate())
	ok("предупреждение — одно уведомление", notes_with("Налёт с") == 1, str(notes_with("Налёт с")))
	var box: MachineBase = World.machines.get(Game.raid_target) as MachineBase
	ok("постройка вздрагивает и у друга", box != null and await wait_until(func() -> bool: return box.anim > 0.5, 2.0))

	var near: bool = await wait_until(func() -> bool:
		return player.global_position.distance_to(World.cell_to_world(Game.raid_target)) < 40.0, 5.0)
	ok("друг у постройки", near)
	select_empty_slot()
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait_until(func() -> bool:
		for ph in get_tree().get_nodes_in_group("phantom"):
			if ph.global_position.distance_to(player.global_position) < 80.0:
				aim(ph.global_position)
		return Game.raid_phase == 3, Balance.RAID_GNAW + 8.0)
	clear_input()
	ok("итог на плашке друга: отбит", Game.raid_phase == 3 and RaidCommon.plate().contains("отбит"), "«%s»" % RaidCommon.plate())
	await wait(1.5)   # GLOBAL идёт раз в секунду: повторный пакет уведомление не повторяет
	ok("«грызёт» и «отбит» сказаны по разу", notes_with("грызёт") == 1 and notes_with("отбит") == 1,
			"%d, %d" % [notes_with("грызёт"), notes_with("отбит")])
	await barrier("won")
	var calm: bool = await wait_until(func() -> bool: return Game.raid_phase == 0, 5.0)
	ok("налёт кончился — плашка и метка сняты", calm and UI.hud.raid_line == "" and UI.hud.raid_cell.x < 0,
			"«%s», %s" % [UI.hud.raid_line, str(UI.hud.raid_cell)])
	await barrier("calm")

	var broken: bool = await wait_until(func() -> bool: return Game.raid_phase == 3, WAIT)
	ok("друг видит, что сломано и чем чинить", broken and Game.raid_damage == "device"
			and RaidCommon.plate().contains("чини"), "«%s», «%s»" % [Game.raid_damage, RaidCommon.plate()])
	await barrier("broken")
	finish()
