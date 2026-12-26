extends ScenarioBase
## Фонарик-светлячок (#1229, docs/cats.md; хотелка детей: «фонарик-светлячок — свет в пещере»).
##  * предмет: один в ячейке, не ставится и не естся; лапками — фонарь и медный слиток, раздел
##    «Основа», строка появляется с фонарём; описание и шаги с числом клеток;
##  * в лапе — подсказка: светит вперёд, под землёй видно дальше (на ПК и телефоне одна строка);
##  * у сундука с фонариком, лыжами или шейпером в лапе плашка говорит, что сделает E, а не что это в лапе
##    («Космосклон»: лыжи в лапах с начала игры); едет — строка про горку;
##  * в пещере: без фонарика открыт круг обзора, с фонариком — ещё луч вперёд на FLASHLIGHT_REACH
##    клеток, назад — нет, дальше луча — нет; повернулся — луч повернул; туман знает про луч;
##  * на поверхности луча нет (обзор там и так шире); птичке фонарик держать нечем.
## Тоннель вырезан в камне глубоко под землёй.

const TUNNEL_W: int = 50
const TUNNEL_H: int = 5

var _x0: int = 0
var _floor: int = 0


func run() -> void:
	await wait(0.3)
	# Как лезть по стене, котик уже знает: карточка зовёт наверх — и плашка в тоннеле говорит об этом (сид 4242).
	var climbs: int = player.wall_climbs
	player.wall_climbs = HUD.HINT_CLIMB_TIMES
	var low: int = 0
	_x0 = World.W / 2 + 60
	for x in range(_x0 - 2, _x0 + TUNNEL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + TUNNEL_W - 1, _floor - TUNNEL_H, _floor)
	_item()
	await _hint()
	await _hint_by_chest()
	await _cave()
	await _surface()
	_take_all()
	clear_input()
	player.wall_climbs = climbs
	finish()


func _item() -> void:
	var id: int = IDs.I.FLASHLIGHT
	ok("фонарик — предмет: один в ячейке, не ставится и не естся", DB.item_defs.has(id)
			and DB.item_name(id) == "Фонарик-светлячок" and DB.item_place(id) == "" and DB.item_max_stack(id) == 1
			and DB.item_food(id) <= 0.0)
	var r: Dictionary = DB.find_recipe_for(id)
	ok("лапками: фонарь и медный слиток, раздел «Основа»", not r.is_empty() and String(r["station"]) == "hand"
			and int(r["in"].get(IDs.I.LAMP, 0)) == Balance.FLASHLIGHT_LAMPS
			and int(r["in"].get(IDs.I.COPPER_INGOT, 0)) == Balance.FLASHLIGHT_COPPER and r["in"].size() == 2
			and CraftCats.of(id) == CraftCats.BASE, str(r.get("in", {})))
	# Фонари лежат в рюкзаке с самого начала игры — строка фонарика видна сразу, как только фонарь
	# побывал в лапах (reveal "lamp").
	player.inv.add(IDs.I.LAMP, 1)
	var shown: bool = DB.recipe_unlocked(r, player)
	player.inv.remove_id(IDs.I.LAMP, 1)
	ok("строка фонарика — по фонарю в рюкзаке", String(r.get("reveal", "")) == "lamp" and shown)
	var steps: String = " ".join(ItemNotes.howto(id))
	ok("у фонарика есть описание и шаги с числом клеток", ItemNotes.about(id) != ""
			and steps.contains("%d клеток" % Balance.FLASHLIGHT_REACH), steps)
	ok("луч дальше круга обзора под землёй и не дальше обзора на поверхности",
			Balance.FLASHLIGHT_REACH > Balance.FOG_RADIUS + Perks.SIGHT and Balance.FLASHLIGHT_REACH < Balance.FOG_RADIUS_SURFACE)


func _hint() -> void:
	await _stand(10)
	_hold(IDs.I.FLASHLIGHT)
	aim(player.global_position + Vector2(0.0, -40.0))
	await wait(0.3)
	var pc: String = UI.hud.hint_text
	UI.touch_on = true
	await wait(0.3)
	var phone: String = UI.hud.hint_text
	UI.touch_on = false
	ok("фонарик в лапе — подсказка: светит вперёд (на телефоне та же)", pc == HUD.HINT_FLASHLIGHT and phone == HUD.HINT_FLASHLIGHT,
			"«%s» / «%s»" % [pc, phone])


## Вещь работает сама, без кнопки: у сундука важнее, что сделает E. Курсор — в стороне, как на телефоне.
func _hint_by_chest() -> void:
	await _stand(10)
	var box: MachineBase = put_machine("Chest", World.world_to_cell(player.global_position) + Vector2i(1, 0), 0)
	var wrong: PackedStringArray = []
	var away: PackedStringArray = []
	var words: Dictionary = {IDs.I.FLASHLIGHT: HUD.HINT_FLASHLIGHT, IDs.I.SKIS: HUD.HINT_RIDE_SNOW, IDs.I.SLED: HUD.HINT_RIDE_SNOW,
			IDs.I.SNOWBOARD: HUD.HINT_RIDE_SNOW, IDs.I.SHAPER: HUD.HINT_SHAPE_SNOW}
	for id: int in words:
		await _stand(10)
		_hold(id)
		aim(player.global_position + Vector2(0.0, -40.0))
		await wait(0.3)
		var pc: String = UI.hud.hint_text
		UI.touch_on = true
		await wait(0.3)
		var phone: String = UI.hud.hint_text
		UI.touch_on = false
		if not pc.contains("[E] — открыть") or not phone.contains("[E] — открыть"):
			wrong.append("%s: «%s» / «%s»" % [DB.item_name(id), pc, phone])
		await _stand(20)
		aim(player.global_position + Vector2(0.0, -40.0))
		await wait(0.3)
		if UI.hud.hint_text != words[id]:
			away.append("%s: «%s»" % [DB.item_name(id), UI.hud.hint_text])
	ok("у сундука с фонариком, лыжами, санками, доской и шейпером в лапе плашка говорит, что сделает E — на ПК и на телефоне",
			wrong.is_empty(), " | ".join(wrong))
	ok("в стороне от сундука — строка вещи в лапе, как раньше", away.is_empty(), " | ".join(away))
	# Снег под лапами: едет мимо сундука — плашка не мелькает.
	await _stand(10)
	var feet: Vector2i = World.world_to_cell(player.global_position + Vector2(0.0, Player.SIZE.y * 0.5 + 2.0))
	World.set_tile(feet.x, feet.y, IDs.T.SNOW)
	_hold(IDs.I.SKIS)
	aim(player.global_position + Vector2(0.0, -40.0))
	player.vel.x = Player.SPEED * 1.5
	var rides: String = UI.hud._hint_for(player.global_position)
	player.vel.x = 0.0
	var stands: String = UI.hud._hint_for(player.global_position)
	ok("едет на лыжах — как катиться, остановился у сундука — что сделает E", rides == HUD.HINT_RIDE and stands.contains("[E] — открыть"),
			"«%s» / «%s»" % [rides, stands])
	World.set_tile(feet.x, feet.y, IDs.T.STONE)
	remove_machine(box.cell)


## Клетка тоннеля в k клетках от героя по ряду его тела.
func _at(k: int) -> Vector2i:
	var c: Vector2i = World.world_to_cell(player.global_position)
	return c + Vector2i(k, 0)


## Закрыть карту тоннеля заново и дать миру открыть то, что видно сейчас.
func _forget() -> void:
	for y in range(_floor - TUNNEL_H - 20, _floor + 20):
		for x in range(_x0 - 20, _x0 + TUNNEL_W + 20):
			if World.in_bounds(x, y):
				World.explored[y * World.W + x] = 0
	World._explore_cell = Vector2i(-9999, -9999)
	World._beam_key = Vector3i(-9999, -9999, 0)


func _cave() -> void:
	await _stand(18)
	player.facing = 1
	select_empty_slot()
	_forget()
	await wait(0.3)
	ok("в пещере без фонарика: круг обзора открыт, дальше — нет", World.is_explored(_at(Balance.FOG_RADIUS - 1))
			and not World.is_explored(_at(Balance.FOG_RADIUS + 3)) and World.flashlight_beam(player).is_empty())
	_hold(IDs.I.FLASHLIGHT)
	await wait(0.3)
	var beam: Dictionary = World.flashlight_beam(player)
	var fog: FogLayer = _fog()
	ok("фонарик в лапе: луч вперёд на %d клеток, назад и дальше луча — нет" % Balance.FLASHLIGHT_REACH,
			not beam.is_empty() and World.is_explored(_at(Balance.FLASHLIGHT_REACH - 1))
			and not World.is_explored(_at(-(Balance.FOG_RADIUS + 3))) and not World.is_explored(_at(Balance.FLASHLIGHT_REACH + 2)),
			"вперёд %s, назад %s" % [str(World.is_explored(_at(Balance.FLASHLIGHT_REACH - 1))),
			str(World.is_explored(_at(-(Balance.FOG_RADIUS + 3))))])
	ok("конус: в стороне от луча (вверх-вниз за полуугол) не открыто", not World.is_explored(_at(4) + Vector2i(0, -Balance.FOG_RADIUS - 3)))
	ok("туман знает про луч: он смотрит вправо", fog == null or fog.beam() == Vector2(1.0, 0.0),
			"туман %s" % (str(fog.beam()) if fog != null else "нет"))
	# Повернулся — луч повернул.
	player.facing = -1
	await wait(0.3)
	ok("повернулся налево — луч открыл и слева", World.is_explored(_at(-(Balance.FLASHLIGHT_REACH - 1)))
			and (fog == null or fog.beam() == Vector2(-1.0, 0.0)))
	# Птичке фонарик держать нечем.
	player.bird_begin()
	await wait(0.1)
	ok("птичка фонарик не держит — луча нет", not player.holds_flashlight() and World.flashlight_beam(player).is_empty())
	player.bird_end()
	player.feather_fall = false
	await wait(0.2)


func _surface() -> void:
	var x: int = _x0 - 30
	player.global_position = Vector2(float(x * World.TILE) + 8.0, float(World.surface[x] * World.TILE) - Player.SIZE.y * 0.5 - 2.0)
	player.vel = Vector2.ZERO
	_hold(IDs.I.FLASHLIGHT)
	await wait(0.4)
	ok("на поверхности луча нет: обзор и так шире", player.holds_flashlight() and World.flashlight_beam(player).is_empty())


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _fog() -> FogLayer:
	for n in get_tree().root.find_children("*", "FogLayer", true, false):
		return n as FogLayer
	return null


func _hold(id: int) -> void:
	var slot: int = slot_of(id)
	if slot < 0 or slot >= player.inv.hotbar_size:
		slot = empty_slot()
		player.inv.slots[slot] = ItemStack.new(id, 1)
		player.inv.changed.emit()
	player.inv.selected = slot


func _stand(k: int) -> void:
	clear_input()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


func _take_all() -> void:
	player.inv.remove_id(IDs.I.FLASHLIGHT, player.inv.count_of(IDs.I.FLASHLIGHT))


func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)
