extends ScenarioBase
## Прокат курорта на срок, хозяин проката и предел прокатов (docs/ski.md). Площадка в небе
## над лагерем, герой ставит прокат и жмёт E сам:
##  * правила хозяина игры: флаги --rentals=N и --rent-time=МИН, без них — настройка;
##  * прокатов на карте не больше предела; кто поставил — тот хозяин;
##  * хозяин берёт бесплатно: в рюкзаке прокатная копия, она едет как само снаряжение;
##  * срок: второй раз E рыбок не берёт, пока срок большой; под конец — продлевает;
##    вышел — прокат забирает снаряжение, в заезде даёт докатиться;
##  * прокатное без срока прокат забирает; в сундук оно не кладётся, выбросить — сдать;
##  * сроки переживают сохранение;
##  * хозяин погиб — прокатное не падает в мешок, прокат ничей; E — занять.

var _o: Vector2i = Vector2i.ZERO
var _f: int = 0
var _rental: SkiRental = null


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(clampi(World.world_to_cell(World.spawn_point).x + 12, 20, World.W - 40), 6)
	_f = _o.y + 6
	for y in range(_o.y - 2, _f + 2):
		for x in range(_o.x - 2, _o.x + 26):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(_o.x, _o.x + 24):
		World.set_tile(x, _f, IDs.T.SNOW)
	_empty_bag()
	var max0: int = Game.rentals_max
	var min0: int = Game.rent_minutes
	Game.rentals_max = 1
	Game.rent_minutes = 10
	stand_at_cell(Vector2i(_o.x + 4, _f - 1))
	await wait(0.3)
	_rules()
	await _place_and_limit()
	await _owner_rents()
	await _term()
	_no_term_and_guards()
	_save_load()
	await _death_and_claim()
	Game.rentals_max = max0
	Game.rent_minutes = min0
	clear_input()
	_empty_bag()
	finish()


func _rules() -> void:
	var flags: Dictionary = SkiRental.rules_for_host(PackedStringArray(["--rentals=3", "--rent-time=7"]), 5)
	var own: Dictionary = SkiRental.rules_for_host(PackedStringArray(["--seed=1"]), 2)
	var junk: Dictionary = SkiRental.rules_for_host(PackedStringArray(["--rentals=много", "--rent-time=9999", "--rentals=-4"]), 1)
	ok("правила проката: флаги важнее настройки, без флагов — настройка и 10 минут",
			int(flags["max"]) == 3 and int(flags["minutes"]) == 7 and int(own["max"]) == 2
			and int(own["minutes"]) == Balance.RENT_MINUTES, "%s, %s" % [str(flags), str(own)])
	ok("правила проката: мусор во флаге не берётся, числа — в пределах",
			int(junk["max"]) == 0 and int(junk["minutes"]) == Balance.RENT_MINUTES_MAX, str(junk))
	ok("прокатные копии: едут как снаряжение, а само снаряжение прокатным не считается",
			Balance.ski_base(IDs.I.RENT_SLED) == IDs.I.SLED and Balance.ski_base(IDs.I.RENT_SNOWBOARD) == IDs.I.SNOWBOARD
			and Balance.rented(IDs.I.RENT_SKIS) and not Balance.rented(IDs.I.SKIS) and Balance.ski_base(IDs.I.LOG) == 0)


## Герой ставит прокат ПКМ: первый встаёт и становится его, второй — нет (предел 1).
func _place_and_limit() -> void:
	var c1: Vector2i = Vector2i(_o.x + 6, _f - 1)
	var c2: Vector2i = Vector2i(_o.x + 2, _f - 1)
	player.inv.slots[0] = ItemStack.new(IDs.I.SKI_RENTAL, 2)
	player.inv.selected = 0
	var before: int = SkiRental.count()
	await _rmb(c1)
	_rental = World.machines.get(c1) as SkiRental
	ok("прокат поставлен, хозяин — кто поставил", _rental != null and SkiRental.count() == before + 1
			and _rental.mine(player) and not _rental.vacant())
	Game.rentals_max = SkiRental.count()
	await _rmb(c2)
	ok("второй прокат сверх предела не встаёт, предмет остался у героя",
			not World.machines.has(c2) and player.inv.count_of(IDs.I.SKI_RENTAL) == 1 and note_has("можно занять"),
			"прокатов %d, предел %d" % [SkiRental.count(), Game.rentals_max])
	Game.rentals_max = SkiRental.count() + 1
	await _rmb(c2)
	ok("предел выше — второй прокат встаёт", World.machines.get(c2) is SkiRental)
	if World.machines.has(c2):
		remove_machine(c2)
	Game.rentals_max = 1
	player.inv.slots[0] = ItemStack.new()


## Хозяин берёт в своём прокате бесплатно; в рюкзаке — прокатная копия на срок.
func _owner_rents() -> void:
	if _rental == null:
		return
	stand_at_cell(_rental.cell + Vector2i(-1, 0))
	player.facing = 1
	await wait(0.3)
	ok("подсказка хозяину: бесплатно", _rental.hint().contains("бесплатно") and _rental.price_for(player, IDs.I.SLED) == 0,
			_rental.hint())
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	await _press(KEY_E)
	Game.fish_in_scenario = false
	var term: float = float(Game.rent_minutes) * 60.0
	ok("E у своего проката: прокатные санки в рюкзаке, рыбки целы, срок пошёл",
			player.inv.count_of(IDs.I.RENT_SLED) == 1 and player.inv.count_of(IDs.I.SLED) == 0
			and Profile.read_fish() == fish0 and absf(player.rent_seconds(IDs.I.SLED) - term) < 2.0,
			"срок %.0f с из %.0f, рыбок %d → %d" % [player.rent_seconds(IDs.I.SLED), term, fish0, Profile.read_fish()])
	ok("прокатные санки в руке едут как санки", player.inv.selected_stack().id == IDs.I.RENT_SLED
			and player.ski_gear() == IDs.I.SLED and player.ride_gear() == IDs.I.SLED)
	await _press(KEY_E)
	ok("срок ещё большой: второе E ничего не берёт и срок не растит",
			player.inv.count_of(IDs.I.RENT_SLED) == 1 and player.rent_seconds(IDs.I.SLED) <= term and note_has("Продлить"),
			"срок %.0f с" % player.rent_seconds(IDs.I.SLED))
	player.rent_left[IDs.I.SLED] = 100.0
	await _press(KEY_E)
	ok("под конец срока E продлевает: остаток плюс срок, санки те же",
			player.inv.count_of(IDs.I.RENT_SLED) == 1 and absf(player.rent_seconds(IDs.I.SLED) - (100.0 + term)) < 2.0,
			"срок %.0f с" % player.rent_seconds(IDs.I.SLED))


## Срок вышел: стоит — прокат забирает сразу; в заезде — даёт докатиться, но не дольше RENT_GRACE.
func _term() -> void:
	player.vel = Vector2.ZERO
	player.rent_left[IDs.I.SLED] = 0.2
	var gone: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.RENT_SLED) == 0, 2.0)
	ok("срок вышел — прокат забрал санки, срока больше нет", gone and player.rent_seconds(IDs.I.SLED) == 0.0
			and note_has("Срок проката вышел"))
	# В полёте: герой над снегом, оттолкнулся от него — санки под ним.
	var why: String = player.rent_take(IDs.I.SLED)
	_select(IDs.I.RENT_SLED)
	player.set_physics_process(false)
	var ground: Vector2 = player.global_position
	player.global_position = ground + Vector2(0.0, -64.0)
	player.on_ground = false
	player.vel = Vector2(200.0, -50.0)
	player._rode_snow = true
	player.rent_left[IDs.I.SLED] = 0.1
	player._tick_rent(0.3)
	var kept: bool = player.inv.count_of(IDs.I.RENT_SLED) == 1
	player._tick_rent(Balance.RENT_GRACE * 0.5)
	var still: bool = player.inv.count_of(IDs.I.RENT_SLED) == 1
	# Сел и остановился — сдал.
	player.global_position = ground
	player.on_ground = true
	player.vel = Vector2.ZERO
	player._tick_rent(0.1)
	var landed: bool = player.inv.count_of(IDs.I.RENT_SLED) == 0
	ok("срок вышел в полёте: санки остаются, пока котик не сел", why == "" and kept and still and landed,
			"выдано «%s», в полёте %s и %s, после посадки сдано %s" % [why, str(kept), str(still), str(landed)])
	# Катается без конца — прокат ждёт не дольше RENT_GRACE.
	player.rent_take(IDs.I.SLED)
	_select(IDs.I.RENT_SLED)
	player.global_position = ground + Vector2(0.0, -64.0)
	player.on_ground = false
	player.vel = Vector2(200.0, 0.0)
	player.rent_left[IDs.I.SLED] = 0.1
	player._tick_rent(0.2)
	player._tick_rent(Balance.RENT_GRACE)
	ok("в заезде прокат ждёт не дольше %d с" % int(Balance.RENT_GRACE), player.inv.count_of(IDs.I.RENT_SLED) == 0)
	player.global_position = ground
	player.on_ground = true
	player.vel = Vector2.ZERO
	player.set_physics_process(true)
	await wait(0.2)


## Прокатное без срока прокат забирает; в сундук оно не идёт; выбросить — значит сдать.
func _no_term_and_guards() -> void:
	player.inv.add(IDs.I.RENT_SKIS, 1)
	player._tick_rent(1.1)
	ok("прокатные лыжи без срока (чужие, из сундука) прокат забирает", player.inv.count_of(IDs.I.RENT_SKIS) == 0)
	var cc: Vector2i = Vector2i(_o.x + 10, _f - 1)
	var chest: Chest = put_machine("Chest", cc, 0) as Chest
	player.rent_take(IDs.I.SNOWBOARD)
	var at: int = slot_of(IDs.I.RENT_SNOWBOARD)
	# В рюкзак (не хотбар): «Сложить всё» берёт только оттуда.
	var bag_slot: int = player.inv.hotbar_size + 1
	player.inv.swap(at, bag_slot)
	player.inv.slots[bag_slot + 1] = ItemStack.new(IDs.I.LOG, 3)
	var all: Dictionary = InvOps.put_all(player.inv, chest)
	ok("«Сложить всё»: брёвна ушли в сундук, прокатная доска осталась в рюкзаке",
			int(all["n"]) == 3 and player.inv.slots[bag_slot].id == IDs.I.RENT_SNOWBOARD
			and chest_count(chest, IDs.I.RENT_SNOWBOARD) == 0 and chest_count(chest, IDs.I.LOG) == 3, str(all))
	var quick: Dictionary = InvOps.quick_from_inv(player.inv, chest, bag_slot)
	ok("Shift+ЛКМ прокатное в сундук не кладёт и говорит почему",
			int(quick["n"]) == 0 and String(quick["text"]) == InvOps.RENT_STAYS
			and player.inv.slots[bag_slot].id == IDs.I.RENT_SNOWBOARD)
	var items0: int = get_tree().get_nodes_in_group(ItemEntity.NET_GROUP).size()
	var dropped: Dictionary = InvOps.drop(player, player.inv.slots, bag_slot, 1)
	ok("выбросить прокатное — сдать его: предмета на земле нет, срок закрыт",
			player.inv.count_of(IDs.I.RENT_SNOWBOARD) == 0 and player.rent_seconds(IDs.I.SNOWBOARD) == 0.0
			and get_tree().get_nodes_in_group(ItemEntity.NET_GROUP).size() == items0 and String(dropped["text"]).contains("Прокат забрал"),
			str(dropped))
	remove_machine(cc)
	_empty_bag()


func _save_load() -> void:
	player.rent_take(IDs.I.SKIS)
	player.rent_left[IDs.I.SKIS] = 321.0
	var st: Dictionary = player.save_state()
	player.rent_left = {}
	player.load_state(st)
	player._tick_rent(1.1)
	ok("срок проката переживает сохранение: лыжи и остаток на месте",
			player.inv.count_of(IDs.I.RENT_SKIS) == 1 and absf(player.rent_seconds(IDs.I.SKIS) - 320.0) < 1.5,
			"срок %.0f с" % player.rent_seconds(IDs.I.SKIS))


## Хозяин погиб: прокатное не падает в мешок, прокат ничей — E занимает его.
func _death_and_claim() -> void:
	if _rental == null:
		return
	_select(IDs.I.RENT_SKIS)
	var home: Vector2 = player.global_position
	player.invuln = 0.0
	player.damage(1.0e6, Vector2.ZERO, "fall")
	await wait(0.2)
	var bag_has: bool = false
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if e is ItemEntity:
			for pair in (e as ItemEntity).bag:
				if Balance.rented(int(pair[0])):
					bag_has = true
	ok("хозяин погиб: прокатного нет ни в рюкзаке, ни в мешке, срок закрыт",
			player.dead and player.inv.count_of(IDs.I.RENT_SKIS) == 0 and not bag_has
			and player.rent_seconds(IDs.I.SKIS) == 0.0)
	ok("хозяин погиб: прокат ничей, подсказка зовёт занять", _rental.vacant() and not _rental.mine(player)
			and _rental.hint().contains("занять") and note_has("ничей"), _rental.hint())
	player.respawn_at(home)
	player.invuln = 1.0e9
	stand_at_cell(_rental.cell + Vector2i(-1, 0))
	await wait(0.4)
	var hand_out: String = SkiRental.hand_out(player, IDs.I.SLED)
	ok("ничей прокат снаряжение не выдаёт", hand_out != "" and player.inv.count_of(IDs.I.RENT_SLED) == 0, hand_out)
	await _press(KEY_E)
	ok("E у ничьего проката — занять: прокат снова его", _rental.mine(player) and not _rental.vacant()
			and player.inv.count_of(IDs.I.RENT_SLED) == 0 and note_has("Прокат теперь твой"))
	var denied: String = _rental.claim(player)
	ok("занятый прокат второй раз не занять", denied != "", denied)
	# Сохранение постройки помнит хозяина.
	var ms: Dictionary = _rental.save_state()
	_rental.owner_uid = -1
	_rental.load_state(ms)
	ok("хозяин проката переживает сохранение", _rental.mine(player))
	remove_machine(_rental.cell)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _empty_bag() -> void:
	for i in player.inv.size:
		player.inv.slots[i] = ItemStack.new()
	player.inv.selected = 0
	player.rent_left = {}


func _select(id: int) -> void:
	var at: int = slot_of(id)
	if at >= 0 and at < player.inv.hotbar_size:
		player.inv.selected = at


func _press(code: int) -> void:
	hold(code)
	await wait(0.12)
	release(code)
	await wait(0.2)


## Одно нажатие ПКМ по клетке c.
func _rmb(c: Vector2i) -> void:
	aim(World.cell_to_world(c))
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
