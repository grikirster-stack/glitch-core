extends ScenarioBase
## Вентиляция без укрытия (#705).
##
## Раньше V у вентиляции прятала котика: шесть секунд неуязвимости и кулдаун десять. Тени
## спрятавшегося в одиночной игре всё равно видели, а нажать V получалось на одной клетке
## из ста. Укрытие снято; вентиляции остались — из них выходят тени, решётка их закрывает
## (сценарии vent_spawn и vent_grate_blocks_spawn).
##
##  * V у вентиляции ничего не делает: неуязвимости нет, удар проходит, котик ходит, игра
##    про укрытие молчит;
##  * на телефоне кнопки «укрытие» нет — ни в списке кнопок, ни в раскладке, и шов V у
##    вентиляции не жмётся;
##  * сохранение героя укрытие не пишет, а записанное в укрытии прежней версией грузится:
##    от шести секунд неуязвимости остаётся не больше 0,6 с — столько давал выход из неё.

## Радиус, в котором раньше срабатывала V (Player._toggle_hide прежних версий), px.
const HIDE_REACH: float = 40.0


func run() -> void:
	clear_input()
	ok("в мире есть вентиляция", World.vents.size() > 0, "n=%d" % World.vents.size())
	if World.vents.is_empty():
		finish()
		return
	# Вентиляция лагеря: она первая в списке и стоит на ровном полу.
	var vent: Vector2i = World.vents[0]
	stand_vent(vent)
	await wait(0.3)
	var dvent: float = World.cell_to_world(vent).distance_to(player.global_position)
	ok("котик у вентиляции", dvent < HIDE_REACH, "%.0f px" % dvent)

	# --- V: короткое нажатие и удержание.
	player.invuln = 0.0
	var said0: int = _vent_notes()
	for secs in [0.1, 0.6]:
		hold(KEY_V)
		await wait(float(secs))
		release(KEY_V)
		await wait(0.1)
	ok("V у вентиляции не даёт неуязвимости", player.invuln <= 0.0, "%.2f с" % player.invuln)
	ok("про укрытие и вентиляцию игра молчит", _vent_notes() == said0, "строк %d → %d" % [said0, _vent_notes()])
	var hp0: float = player.hp
	player.damage(24.0, Vector2.ZERO)
	await wait(0.8)
	ok("удар у вентиляции проходит", player.hp < hp0, "hp %.0f → %.0f" % [hp0, player.hp])
	# Идём в ту сторону, где свободнее: справа от вентиляции лагеря через клетку стоит лампа.
	var free_right: int = _free_cells(1)
	var free_left: int = _free_cells(-1)
	var dir: int = 1 if free_right >= free_left else -1
	var x0: float = player.global_position.x
	hold(KEY_V)
	hold(KEY_D if dir > 0 else KEY_A)
	await wait(0.5)
	release(KEY_D if dir > 0 else KEY_A)
	release(KEY_V)
	await wait(0.2)
	ok("с зажатой V котик идёт, как шёл", absf(player.global_position.x - x0) > 16.0,
			"x %.0f → %.0f, свободно клеток: справа %d, слева %d" % [x0, player.global_position.x, free_right, free_left])

	# --- Телефон: кнопки «укрытие» нет.
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорное управление создано", tc != null)
	if tc != null:
		stand_vent(vent)
		var was_on: bool = tc.enabled
		tc.set_enabled(true)
		await wait(0.2)
		var ids: Array = []
		var caps: Array = []
		for b in TouchControls.BUTTONS:
			ids.append(String(b["id"]))
			caps.append(String(b["cap"]))
		ok("на телефоне кнопки «укрытие» нет: ни в списке, ни в раскладке",
				not ids.has("v") and not caps.has("укрытие") and not tc.btn_center.has("v"), str(ids))
		ok("у вентиляции шов телефона V не жмёт",
				not bool((player.touch_input.get("keys", {}) as Dictionary).get(KEY_V, false)))
		tc.set_enabled(was_on)
		await wait(0.1)

	# --- Сохранение: своё — без укрытия, прежнее — грузится.
	var d: Dictionary = player.save_state()
	ok("сохранение героя укрытие не пишет", not d.has("hiding") and not d.has("hide_timer") and not d.has("hide_cd"),
			str(d.keys()))
	d["hiding"] = true
	d["hide_timer"] = 5.2
	d["hide_cd"] = 0.0
	d["invuln"] = 5.8
	player.load_state(d)
	ok("сохранение, записанное в укрытии, грузится: неуязвимости — не больше 0,6 с", player.invuln <= 0.6 + 0.001,
			"%.2f с" % player.invuln)
	await wait(1.0)
	var hp1: float = player.hp
	player.damage(24.0, Vector2.ZERO)
	await wait(0.2)
	ok("через секунду после загрузки удар проходит", player.hp < hp1, "hp %.0f → %.0f" % [hp1, player.hp])
	finish()


## Сколько клеток подряд свободно для котика в сторону dir от него (не больше четырёх).
func _free_cells(dir: int) -> int:
	var cell: Vector2i = World.world_to_cell(player.global_position)
	var n: int = 0
	for k in range(1, 5):
		var c: Vector2i = cell + Vector2i(dir * k, 0)
		if World.is_solid_cell(c) or World.is_solid_cell(c + Vector2i(0, -1)):
			break
		n += 1
	return n


## Сколько строк HUD говорят про укрытие или вентиляцию.
func _vent_notes() -> int:
	var n: int = 0
	for note in UI.hud.notes:
		var text: String = String(note.get("text", "")).to_lower()
		if text.contains("укрыти") or text.contains("вентиляц"):
			n += 1
	return n


## Встать рядом с вентиляцией: клетка может быть занята постройкой — берём свободную
## клетку с твёрдым полом в пределах двух клеток от неё.
func stand_vent(vent: Vector2i) -> void:
	for r in range(0, 3):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cell: Vector2i = vent + Vector2i(dx, dy)
				if World.is_solid_cell(cell):
					continue
				if not World.is_solid_cell(Vector2i(cell.x, cell.y + 1)):
					continue
				stand_at_cell(cell)
				return
	stand_at_cell(vent)
