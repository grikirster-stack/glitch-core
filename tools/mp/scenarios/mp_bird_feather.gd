extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_bird_feather: перо ночной птицы по сети (docs/adr/0025-bird-feather.md).
##
## Срок птички считает хост. Владельцу героя «ты птичка» приходит битом пакета OWN, остальным —
## битом строки игрока в STATE. Летит владелец сам, хост его полёт принимает как обычный ход.
##
##  * клиент взмахивает пером: у хоста перо из рюкзака его героя ушло, прокси — птичка и в
##    строке состояния стоит бит; у клиента герой птичка, и ему сказано, как лететь;
##  * клиент летит вверх выше прыжка: хост видит прокси там же и ни разу его не одёргивает;
##  * хост сам становится птичкой: клиент видит птичкой его марионетку;
##  * срок у хоста вышел: клиент снова котик, ему сказано, он опускается на пёрышке не быстрее
##    Balance.FEATHER_FALL; сел — хост падения «камнем» не увидел и урона не насчитал;
##  * элитры из перьев (ADR-025, § 10): герой клиента подобрал двенадцатое перо — про дюжину
##    сказано ему, а не хосту; клиент шьёт элитры в своём рюкзаке — рецепт выполняет хост:
##    перья у прокси ушли, элитры пришли, в строке состояния встал бит «элитры за спиной».

const WAIT: float = 8.0
const BARS: Array[String] = ["placed", "waved", "flew", "host_bird", "seen", "landed", "eleven", "dozen", "sewn",
		"done"]
## Столько клеток неба хост расчищает над героем клиента: лететь есть куда в любом мире.
const SKY: int = 30
## Столько секунд клиент летит вверх: это около восемнадцати клеток.
const CLIMB: float = 1.6


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		finish()
		return
	# Ровное место под открытым небом; над ним — расчищенный столб, чтобы лететь было куда.
	var spot: Vector2i = flat_cell()
	var stand: Vector2 = surface_stand(World.beacon_cell.x + 25)
	if spot.x >= 0:
		stand = Vector2(float(spot.x * World.TILE) + 8.0, float((spot.y + 1) * World.TILE) - 11.0)
	var col: Vector2i = World.world_to_cell(stand)
	for x in range(col.x - 2, col.x + 3):
		for y in range(maxi(1, col.y - SKY), col.y + 1):
			if World.get_tile(x, y) != IDs.T.AIR:
				World.set_tile(x, y, IDs.T.AIR)
	player.global_position = surface_stand(col.x - 12)
	player.vel = Vector2.ZERO
	await wait(0.8)
	ok("герой клиента на ровном месте", await teleport_proxy(p0, stand, 6.0))
	while p0.inv.count_of(IDs.I.FEATHER) > 0:
		p0.inv.remove_id(IDs.I.FEATHER, 1)
	p0.inv.add(IDs.I.FEATHER, 2)
	p0.hp = p0.max_hp()
	p0.invuln = 0.0
	await barrier("placed")

	# --- 1. Клиент взмахнул пером.
	await barrier("waved", -1, 40.0)
	ok("хост: клиент взмахнул — перо из рюкзака его героя ушло, прокси — птичка",
			await wait_until(func() -> bool: return p0.is_bird(), WAIT) and p0.inv.count_of(IDs.I.FEATHER) == 1
			and p0.bird_turns == 1 and p0.flying, "перьев %d, птичка %s" % [p0.inv.count_of(IDs.I.FEATHER), p0.is_bird()])
	ok("хост: в строке состояния героя клиента стоит бит «птичка»",
			(int(p0.net_state_row(0)["flags"]) & NetCodec.PF_BIRD) != 0 and (int(p0.net_own(0, 0, false)["flags"]) & NetCodec.OF_BIRD) != 0)

	# --- 2. Клиент летит вверх: хост полёт принимает.
	var y0: float = p0.global_position.y
	var corr0: int = int(np()._st[p0.peer_id]["corr_n"])
	await barrier("flew", -1, 40.0)
	var rose: bool = await wait_until(func() -> bool: return y0 - p0.global_position.y > 14.0 * float(World.TILE), WAIT)
	ok("хост: прокси клиента поднялся вместе с ним — выше четырнадцати клеток", rose,
			"%.1f клеток" % ((y0 - p0.global_position.y) / float(World.TILE)))
	ok("хост: полёт птички принят — ни одной поправки позиции", int(np()._st[p0.peer_id]["corr_n"]) == corr0,
			"поправок %d" % (int(np()._st[p0.peer_id]["corr_n"]) - corr0))

	# --- 3. Хост сам птичка: клиент видит это по его марионетке.
	player.bird_begin()
	await barrier("host_bird")
	await barrier("seen", -1, 40.0)

	# --- 4. Срок героя клиента вышел.
	p0.hp = p0.max_hp()
	p0.invuln = 0.0
	p0.last_fall_tiles = 0.0
	p0.last_fall_damage = 0.0
	var height: float = (y0 - p0.global_position.y) / float(World.TILE)
	p0.bird_t = 0.2
	ok("хост: срок вышел — прокси снова котик, высоко над землёй", await wait_until(func() -> bool: return not p0.is_bird(), WAIT)
			and height > float(Balance.FALL_SAFE_TILES) + 4.0, "высота %.1f клеток" % height)
	await barrier("landed", -1, 60.0)
	ok("хост: герой клиента сел", await wait_until(func() -> bool: return p0.on_ground, WAIT))
	await wait(0.3)
	ok("хост: падения «камнем» не было — урона за него нет", is_equal_approx(p0.hp, p0.max_hp())
			and p0.last_fall_tiles == 0.0 and p0.last_fall_damage == 0.0,
			"здоровье %.1f, падение %.1f клеток, урон %.1f" % [p0.hp, p0.last_fall_tiles, p0.last_fall_damage])

	# --- 5. Элитры из перьев: одиннадцать перьев в рюкзаке героя клиента, двенадцатое — у его лап.
	_strip(p0)
	p0.inv.add(IDs.I.FEATHER, Balance.ELYTRA_FEATHERS - 1)
	UI.hud.clear_notes()
	await barrier("eleven", -1, 40.0)
	ItemEntity.drop(IDs.I.FEATHER, 1, p0.global_position)
	ok("хост: двенадцатое перо подобрал герой клиента", await wait_until(func() -> bool:
		return p0.inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS, WAIT), "перьев %d" % p0.inv.count_of(IDs.I.FEATHER))
	await barrier("dozen", -1, 40.0)
	ok("хост: про дюжину сказано клиенту, а не хосту", not note_has("Дюжина перьев"), _notes())
	await barrier("sewn", -1, 40.0)
	ok("хост: клиент сшил элитры — у его героя элитры, перья ушли все", await wait_until(func() -> bool:
		return p0.inv.count_of(IDs.I.ELYTRA) == 1, WAIT) and p0.inv.count_of(IDs.I.FEATHER) == 0 and p0.has_elytra(),
			"элитр %d, перьев %d" % [p0.inv.count_of(IDs.I.ELYTRA), p0.inv.count_of(IDs.I.FEATHER)])
	ok("хост: в строке состояния героя клиента — бит «элитры за спиной»",
			(int(p0.net_state_row(0)["flags2"]) & NetCodec.PF2_ELYTRA) != 0)
	await barrier("done")
	player.bird_end()
	_strip(p0)
	finish()


## Убрать перья и элитры из рюкзака героя.
func _strip(hero: Player) -> void:
	for id in [IDs.I.FEATHER, IDs.I.ELYTRA]:
		while hero.inv.count_of(id) > 0:
			hero.inv.remove_id(id, 1)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("placed")
	ok("c%d: перья от хоста — в рюкзаке" % i, await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FEATHER) == 2, WAIT))
	var slot: int = slot_of(IDs.I.FEATHER)
	if slot < 0 or slot >= player.inv.hotbar_size:
		ok("c%d: перья лежат в хотбаре" % i, false, "ячейка %d" % slot)
		await _skip(BARS.slice(1))
		finish()
		return

	# --- 1. Взмах.
	player.inv.selected = slot
	UI.hud.clear_notes()
	await wait(0.3)
	aim(player.global_position + Vector2(260.0, -120.0))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c%d: взмахнул — хост сделал героя птичкой, одно перо потрачено" % i, await wait_until(func() -> bool:
		return player.is_bird() and player.inv.count_of(IDs.I.FEATHER) == 1, WAIT) and player.flying,
			"птичка %s, перьев %d" % [player.is_bird(), player.inv.count_of(IDs.I.FEATHER)])
	ok("c%d: ему сказано, что он птичка и как лететь" % i, await wait_until(func() -> bool: return note_has("Ты птичка"), WAIT), _notes())
	await barrier("waved", -1, 40.0)

	# --- 2. Вверх.
	var epoch0: int = player.net_epoch
	var y0: float = player.global_position.y
	hold(KEY_W)
	await wait(CLIMB)
	release(KEY_W)
	await wait(0.6)
	var rise: float = (y0 - player.global_position.y) / float(World.TILE)
	ok("c%d: птичка летит вверх выше прыжка: клеток %d" % [i, int(rise)], rise > 14.0 and player.is_bird(), "%.1f" % rise)
	ok("c%d: хост его не вернул" % i, player.net_epoch == epoch0)
	await barrier("flew", -1, 40.0)

	# --- 3. Хост — птичка: видно по его марионетке.
	await barrier("host_bird")
	var host_hero: Player = np().heroes.get(1) as Player
	ok("c%d: марионетка хоста — птичка" % i, host_hero != null and await wait_until(func() -> bool: return host_hero.is_bird(), WAIT))
	UI.hud.clear_notes()
	await barrier("seen", -1, 40.0)

	# --- 4. Срок вышел у хоста.
	var over: Dictionary = {"fall": false, "max": 0.0}
	ok("c%d: срок у хоста вышел — герой снова котик" % i, await wait_until(func() -> bool:
		over["fall"] = player.feather_fall
		return not player.is_bird(), WAIT))
	await wait(0.1)
	ok("c%d: в воздухе — опускается на пёрышке" % i, player.feather_fall and not player.flying and not player.on_ground)
	ok("c%d: ему сказано, что перо погасло и пёрышко опустит мягко" % i, await wait_until(func() -> bool:
		return note_has("Перо погасло") and note_has("Пёрышко"), WAIT), _notes())
	var landed: bool = await wait_until(func() -> bool:
		over["max"] = maxf(float(over["max"]), player.vel.y)
		return player.on_ground, 20.0)
	ok("c%d: опускается не быстрее FEATHER_FALL и садится" % i, landed and float(over["max"]) <= Balance.FEATHER_FALL + 0.5
			and float(over["max"]) > Balance.FEATHER_FALL * 0.8, "%.0f px/с" % float(over["max"]))
	await wait(0.4)
	ok("c%d: сел — пёрышко убрано, здоровье полное" % i, not player.feather_fall and is_equal_approx(player.hp, player.max_hp()),
			"здоровье %.1f" % player.hp)
	await barrier("landed", -1, 60.0)

	# --- 5. Элитры из перьев: двенадцатое перо, строка про дюжину, рецепт у хоста.
	ok("c%d: одиннадцать перьев от хоста — в рюкзаке" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS - 1, WAIT),
			"перьев %d" % player.inv.count_of(IDs.I.FEATHER))
	UI.hud.clear_notes()
	await barrier("eleven", -1, 40.0)
	ok("c%d: двенадцатое перо подобрано — клиенту сказано, что из дюжины шьют элитры" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS and note_has("Дюжина перьев"), WAIT), _notes())
	await barrier("dozen", -1, 40.0)
	var rec: Dictionary = {}
	for r in DB.recipes_for("hand"):
		if int(r["out"]) == IDs.I.ELYTRA:
			rec = r
	var panel: InventoryPanel = UI.panel
	key_event(KEY_I)
	await wait(0.3)
	panel._check_cache()
	ok("c%d: строка элитр — в списке рецептов рюкзака" % i, panel.visible and not rec.is_empty()
			and panel._recipes("hand").has(rec))
	UI.hud.clear_notes()
	panel._craft(rec)
	ok("c%d: рецепт ушёл хосту командой" % i, InvOps.pending_count() == 1)
	ok("c%d: сшил — элитры в рюкзаке, перьев не осталось" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.ELYTRA) == 1 and player.inv.count_of(IDs.I.FEATHER) == 0, WAIT),
			"элитр %d, перьев %d, «%s»" % [player.inv.count_of(IDs.I.ELYTRA), player.inv.count_of(IDs.I.FEATHER),
			panel.last_feedback])
	ok("c%d: ему сказано, как лететь на элитрах" % i, await wait_until(func() -> bool: return note_has("Элитры!"), WAIT),
			_notes())
	key_event(KEY_I)
	await wait(0.2)
	await barrier("sewn", -1, 40.0)
	await barrier("done")
	finish()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
