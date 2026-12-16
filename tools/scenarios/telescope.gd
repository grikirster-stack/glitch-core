extends ScenarioBase
## Телескоп звездочёта (хотелка детей: «посмотреть на звёзды — вплести в историю про
## котолёт»). Только шов ввода у героя; окно — через его клавиши и клики, как у человека.
##  * в обсерватории Звёздочки E у телескопа — круглый вид в небо, мир под паузой ввода;
##  * смотрим сначала на мир, куда собираем груз; A/D листают миры, котик стоит;
##  * дальние миры — силуэт с «?», пока не открыты ближние;
##  * «Летим туда!» выбирает цель котолёта (Voyage.pick_target), закрытый мир — «нельзя»;
##  * ночью падает звезда — желание (одно за ночь); днём Звёздочка зовёт прийти ночью;
##  * E закрывает, и то же нажатие не открывает снова.

const STARGAZER: int = 4


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var v = Game.voyage
	var h: VillageHouse = World.house_of(STARGAZER)
	ok("у Звёздочки есть обсерватория", h != null and v != null)
	if h == null or v == null:
		finish()
		return
	v.reset_world()
	v.visited = PackedStringArray([Biomes.MEADOW])
	v.target = ""
	v._recount()
	Game.time_of_day = 0.3
	player.call("_enter_house", h)
	await wait(0.3)
	var it: HouseInterior = h.interior
	var tel: Dictionary = {}
	for x in it.items:
		if String(x["kind"]) == "telescope":
			tel = x
	ok("в обсерватории стоит телескоп", not tel.is_empty())
	if tel.is_empty():
		player.call("_leave_house")
		finish()
		return
	player.global_position = it.item_pos(tel)
	player.vel = Vector2.ZERO
	await wait(0.3)
	ok("у телескопа подсказка — куда летит котолёт", UI.hud.hint_text.contains("телескоп"), "«%s»" % UI.hud.hint_text)
	await _tap(KEY_E)
	var view: TelescopeView = UI.telescope
	ok("E у телескопа — вид в небо открыт и забирает ввод", view.visible and UI.blocking())
	ok("смотрим на мир, куда собираем груз (%s)" % Biomes.name_of(v.target_biome()),
			Biomes.ORDER[view.sel] == v.target_biome(), Biomes.ORDER[view.sel])
	# A/D листают миры, котик не уходит.
	var x0: float = player.global_position.x
	hold(KEY_D)
	view.key(KEY_D)
	await wait(0.4)
	release(KEY_D)
	ok("D — следующий мир, а котик стоит", Biomes.ORDER[view.sel] == Biomes.MUSHROOM
			and absf(player.global_position.x - x0) < 1.0, "%s, сдвиг %.1f" % [Biomes.ORDER[view.sel],
			player.global_position.x - x0])
	var far: int = Biomes.ORDER.find(Biomes.HELL)
	ok("дальний мир — силуэт с «?»", not view.known(far) and view.status_line(Biomes.HELL).contains("не разглядеть"))
	ok("закрытый мир: «Летим туда» нельзя", not view._fly_shown())
	view.fly_here()
	ok("закрытый мир — Звёздочка говорит почему", view.note.contains("нельзя"), view.note)
	ok("днём Звёздочка зовёт прийти ночью", view.stargazer_line().contains("ночью"), view.stargazer_line())
	# Открыть Грибной лес: были в Снегу, помогли котикам.
	v.visited = PackedStringArray([Biomes.MEADOW, Biomes.SNOW])
	var saved_village: Array = Game.village.duplicate(true)
	if Game.village.size() > 0 and Game.village[0] is Array:
		Game.village[0][0] = Biomes.TASKS_TO_OPEN
	v._recount()
	ok("Грибной лес открылся (задания котиков)", v.can_fly_to(Biomes.MUSHROOM), Tr.shown(v.locked_reason(Biomes.MUSHROOM)))
	view.sel = Biomes.ORDER.find(Biomes.SNOW)
	ok("Снег — уже были: «Летим туда» видна", view._fly_shown() and view.status_line(Biomes.SNOW).contains("Уже были"))
	view.click(view.fly_rect().get_center())
	ok("«Летим туда!» — цель котолёта Снег", v.target_biome() == Biomes.SNOW, v.target_biome())
	ok("груз для Снега — четверть (маршрут открыт)", view.cargo_line(Biomes.SNOW).begins_with("Груз"),
			view.cargo_line(Biomes.SNOW))
	# Ночь: падающая звезда — желание.
	Game.time_of_day = Balance.NIGHT_START + 0.05
	view.wish_day = -1
	view._star_in = 0.2
	var wished: bool = await wait_until(func() -> bool: return view.wish_day == Game.day_number, 3.0)
	ok("ночью упала звезда — желание (одно за ночь)", wished and view.note.contains("звезда"), view.note)
	# Закрыть: E. То же нажатие не открывает снова.
	view.key(KEY_E)
	ok("E закрывает телескоп", not view.visible and not UI.blocking())
	ok("то же нажатие не открывает снова", not UI.open_telescope(player))
	Game.village = saved_village
	v.reset_world()
	v.visited = PackedStringArray([Biomes.MEADOW])
	v.target = ""
	v._recount()
	Game.time_of_day = 0.3
	player.call("_leave_house")
	clear_input()
	finish()


func _tap(code: int) -> void:
	hold(code)
	await wait(0.08)
	release(code)
	await wait(0.08)
