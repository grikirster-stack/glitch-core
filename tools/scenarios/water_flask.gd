extends ScenarioBase
## Склянка воды (#1058, #967 п. 4; docs/adr/0029-cauldron.md, § 13): «остудить лаву издалека».
## Зал в глубине, замурованный в камень: слева пруд, дальше ванна лавы, за ней длинный пол до
## правой стены.
##  * склянки — из стекла лапками, две на кусок; у обеих склянок есть описание, у склянки воды —
##    «где взять» и четыре коротких шага;
##  * пустая склянка в лапе: подсказка «набрать склянку»; по воде — набрал, из пруда ушло
##    полведра; по камню и по лаве — сказано, что не так, склянка пустая;
##  * склянку воды бросают туда, куда показали: лава в одиннадцати клетках — две клетки камнем,
##    склянка из рюкзака ушла, лава шипела, вода ушла паром;
##  * дальше силы броска склянка падает раньше и разбивается о пол — вода там, где разбилась;
##  * о стену — вода у стены;
##  * два нажатия подряд — одна склянка: бросок не чаще STAR_THROW_CD; пустую склянку не бросают.

const POOL: int = 2       ## пруд: от этой колонки зала, три клетки в ширину, две в глубину
const LAVA: int = 16      ## ванна лавы: четыре клетки в ширину, одна в глубину
const FAR: int = 22       ## отсюда бросают дальше силы броска: впереди длинный пол без лавы
const WALL: int = 46      ## правая стена зала
const HERO: int = 6       ## где стоит котик

var _x0: int = 0
var _row: int = 0


func run() -> void:
	player.invuln = 1.0e9
	player.remove_meta("flask_taught")
	await wait(0.3)
	_x0 = World.W / 2 - 140
	_row = World.surface[_x0] + 34
	_build()
	_data()
	await _fill()
	await _throw_at_lava()
	await _too_far()
	await _wall()
	await _once()
	clear_input()
	finish()


func _build() -> void:
	for x in range(_x0 - 4, _x0 + WALL + 5):
		for y in range(_row - 10, _row + 5):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(_x0, _x0 + WALL):
		for y in range(_row - 7, _row):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(_x0 + POOL, _x0 + POOL + 3):
		for y in [_row, _row + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
	for x in range(_x0 + LAVA, _x0 + LAVA + 4):
		World.set_tile(x, _row, IDs.T.LAVA)
	_stand(HERO)


func _stand(col: int) -> void:
	stand_at_cell(Vector2i(_x0 + col, _row - 1))
	player.camera.reset_smoothing()


func _give(id: int, n: int) -> void:
	for k in [IDs.I.FLASK, IDs.I.FLASK_WATER]:
		if k == id:
			player.inv.remove_id(k, player.inv.count_of(k))
	if n <= 0:
		return
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot


## Сколько клеток тайла id в прямоугольнике мира (границы включены).
func _count(id: int, xa: int, ya: int, xb: int, yb: int) -> int:
	var n: int = 0
	for x in range(xa, xb + 1):
		for y in range(ya, yb + 1):
			if World.get_tile(x, y) == id:
				n += 1
	return n


func _pool_water() -> int:
	var n: int = 0
	for x in range(_x0 + POOL - 1, _x0 + POOL + 4):
		for y in range(_row - 2, _row + 2):
			n += World.fluid_level(Vector2i(x, y))
	return n


## Сколько воды в колонках зала [a, b) — от потолка до пола (ванна лавы и пруд не в счёт).
func _water_cols(a: int, b: int) -> int:
	var n: int = 0
	for x in range(_x0 + a, _x0 + b):
		for y in range(_row - 7, _row + 1):
			n += World.fluid_level(Vector2i(x, y))
	return n


func _rmb() -> void:
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.FLASK)
	ok("склянки — из стекла лапками, %d на кусок; склянку воды не крафтят" % Balance.FLASK_OUT,
			not r.is_empty() and (r["in"] as Dictionary) == {IDs.I.GLASS: 1} and int(r["amount"]) == Balance.FLASK_OUT
			and String(r["station"]) == "hand" and DB.find_recipe_for(IDs.I.FLASK_WATER).is_empty(), str(r))
	ok("пустую склянку наполняют, полную — бросают", DB.item_place(IDs.I.FLASK).begins_with("flask:")
			and DB.item_place(IDs.I.FLASK_WATER) == "throw:flask")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.FLASK_WATER)
	var short: bool = steps.size() == 4
	for s in steps:
		if s.length() > ItemNotes.HOWTO_MAX or s.contains("{"):
			short = false
	ok("у обеих склянок есть описание; у склянки воды — где взять и четыре коротких шага",
			ItemNotes.about(IDs.I.FLASK) != "" and ItemNotes.about(IDs.I.FLASK_WATER) != ""
			and ItemNotes.source(IDs.I.FLASK_WATER) != "" and short, str(steps))


# ------------------------------------------------------------------ НАБРАТЬ

func _fill() -> void:
	_give(IDs.I.FLASK, 3)
	var water: Vector2i = Vector2i(_x0 + POOL + 2, _row)
	aim(World.cell_to_world(water))
	await wait(0.3)
	ok("пустая склянка над водой — подсказка «набрать склянку»", String(UI.hud.hint_text) == tr(HUD.HINT_FLASK_FILL),
			"«%s»" % UI.hud.hint_text)
	var before: int = _pool_water()
	await _rmb()
	await wait(0.3)
	ok("набрал: пустых две, с водой одна, из пруда ушло полведра (%d); сказано, на что она" % Balance.FLASK_WATER,
			player.inv.count_of(IDs.I.FLASK) == 2 and player.inv.count_of(IDs.I.FLASK_WATER) == 1
			and before - _pool_water() == Balance.FLASK_WATER and note_has("Склянка воды!"),
			"пустых %d, с водой %d, воды %d → %d" % [player.inv.count_of(IDs.I.FLASK), player.inv.count_of(IDs.I.FLASK_WATER),
			before, _pool_water()])
	# По камню — не набрать.
	player.inv.selected = _slot_of(IDs.I.FLASK)
	aim(World.cell_to_world(Vector2i(_x0 + HERO + 1, _row)))
	await wait(0.2)
	await _rmb()
	ok("по камню склянку не набрать — сказано, что наводят на воду", player.inv.count_of(IDs.I.FLASK) == 2
			and note_has("Склянку наполняют водой"))
	# По лаве — горячо.
	_stand(LAVA - 2)
	await wait(0.3)
	player.inv.selected = _slot_of(IDs.I.FLASK)
	player._fill_flask(Vector2i(_x0 + LAVA, _row))
	ok("лаву в склянку не набрать — сказано, что её бросают на лаву", player.inv.count_of(IDs.I.FLASK) == 2
			and note_has("Лаву в склянку не набрать") and World.get_tile(_x0 + LAVA, _row) == IDs.T.LAVA)
	_stand(HERO)
	await wait(0.3)


func _slot_of(id: int) -> int:
	for i in player.inv.slots.size():
		if not player.inv.slots[i].is_empty() and player.inv.slots[i].id == id:
			return i
	return 0


# ------------------------------------------------------------------ БРОСИТЬ

func _throw_at_lava() -> void:
	_give(IDs.I.FLASK_WATER, 3)
	var target: Vector2 = World.cell_to_world(Vector2i(_x0 + LAVA + 1, _row)) + Vector2(0.0, -7.0)
	aim(target)
	await wait(0.3)
	ok("склянка воды в лапе — подсказка «бросить склянку»", String(UI.hud.hint_text) == tr(HUD.HINT_THROW_FLASK),
			"«%s»" % UI.hud.hint_text)
	var broke0: int = WaterFlask.shattered
	var hiss0: int = World.lava_hisses
	var boiled0: int = World.water_boiled
	await _rmb()
	var flew: bool = await wait_until(func() -> bool: return WaterFlask.shattered > broke0, 3.0)
	await wait(0.3)
	var stone: int = _count(IDs.T.STONE, _x0 + LAVA, _row, _x0 + LAVA + 3, _row)
	var cells: int = Balance.FLASK_WATER / Balance.LAVA_QUENCH_WATER
	ok("бросил туда, куда показал: склянка разбилась у лавы в %d клетках, %d клетки камнем, склянка ушла из рюкзака" % [
			LAVA + 1 - HERO, cells],
			flew and WaterFlask.last_at.distance_to(target) < 20.0 and stone == cells
			and player.inv.count_of(IDs.I.FLASK_WATER) == 2,
			"разбилась %s в %s (цель %s), камня %d, склянок %d" % [str(flew), str(WaterFlask.last_at.round()), str(target.round()),
			stone, player.inv.count_of(IDs.I.FLASK_WATER)])
	ok("лава шипела, вода ушла паром", World.lava_hisses > hiss0 and World.water_boiled - boiled0 == Balance.FLASK_WATER,
			"шипений +%d, паром %d" % [World.lava_hisses - hiss0, World.water_boiled - boiled0])


## Дальше силы броска склянка падает раньше и разбивается о пол: курсор за стеной, а склянка
## пролетает не больше v² / g по ровному (Balance.FLASK_THROW_MAX) — клеток двенадцать.
func _too_far() -> void:
	_stand(FAR)
	await wait(0.3)
	_give(IDs.I.FLASK_WATER, 2)
	var far: Vector2 = World.cell_to_world(Vector2i(_x0 + FAR + 40, _row - 1))
	aim(far)
	await wait(0.2)
	var broke0: int = WaterFlask.shattered
	var water0: int = _water_cols(FAR + 1, WALL)
	await _rmb()
	var flew: bool = await wait_until(func() -> bool: return WaterFlask.shattered > broke0, 3.5)
	await wait(0.4)
	var landed: Vector2i = World.world_to_cell(WaterFlask.last_at)
	var g: float = WaterFlask.GRAVITY * WorldPack.gravity()
	var reach: int = ceili(Balance.FLASK_THROW_MAX * Balance.FLASK_THROW_MAX / g / float(World.TILE)) + 2
	ok("дальше силы броска склянка не долетает: разбилась о пол раньше стены, вода — там", flew
			and landed.x > _x0 + FAR + 3 and landed.x <= _x0 + FAR + reach and landed.x < _x0 + WALL - 2
			and landed.y >= _row - 2 and _water_cols(FAR + 1, WALL) > water0,
			"разбилась в клетке %s (котик в %d, дальше %d клеток не долететь), воды на полу %d → %d" % [
			str(landed - Vector2i(_x0, 0)), FAR, reach, water0, _water_cols(FAR + 1, WALL)])


## О стену — вода выливается у стены.
func _wall() -> void:
	_stand(WALL - 6)
	await wait(0.3)
	_give(IDs.I.FLASK_WATER, 1)
	var on_wall: Vector2 = World.cell_to_world(Vector2i(_x0 + WALL, _row - 4))
	aim(on_wall)
	await wait(0.2)
	var broke0: int = WaterFlask.shattered
	var water0: int = _water_cols(WALL - 3, WALL)
	await _rmb()
	var flew: bool = await wait_until(func() -> bool: return WaterFlask.shattered > broke0, 3.0)
	await wait(0.6)
	var landed: Vector2i = World.world_to_cell(WaterFlask.last_at)
	ok("о стену: склянка разбилась у стены, вода у стены", flew and landed.x >= _x0 + WALL - 1
			and _water_cols(WALL - 3, WALL) > water0, "разбилась в клетке %s, воды %d → %d" % [
			str(landed - Vector2i(_x0, 0)), water0, _water_cols(WALL - 3, WALL)])


## Два нажатия подряд — одна склянка; пустую склянку не бросают.
func _once() -> void:
	_stand(HERO)
	await wait(0.3)
	_give(IDs.I.FLASK_WATER, 3)
	aim(World.cell_to_world(Vector2i(_x0 + HERO + 5, _row - 1)))
	await wait(0.6)
	var thrown0: int = player.flasks_thrown
	press_mouse(MOUSE_BUTTON_RIGHT)
	await get_tree().physics_frame
	await get_tree().physics_frame
	release_mouse(MOUSE_BUTTON_RIGHT)
	await get_tree().physics_frame
	press_mouse(MOUSE_BUTTON_RIGHT)
	await get_tree().physics_frame
	await get_tree().physics_frame
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("два нажатия подряд — одна склянка: бросок не чаще раза в %.2f с" % Balance.STAR_THROW_CD,
			player.flasks_thrown == thrown0 + 1 and player.inv.count_of(IDs.I.FLASK_WATER) == 2,
			"бросков %d, склянок %d" % [player.flasks_thrown - thrown0, player.inv.count_of(IDs.I.FLASK_WATER)])
	_give(IDs.I.FLASK_WATER, 0)
	_give(IDs.I.FLASK, 2)
	await wait(0.6)
	var thrown1: int = player.flasks_thrown
	aim(World.cell_to_world(Vector2i(_x0 + LAVA + 1, _row - 1)))
	await wait(0.2)
	await _rmb()
	await wait(0.3)
	ok("пустую склянку не бросают", player.flasks_thrown == thrown1 and player.inv.count_of(IDs.I.FLASK) == 2)
