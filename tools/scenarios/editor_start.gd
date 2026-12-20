extends ScenarioBase
## Редактор карты: лагерь можно стереть, блок «старт» в палитре (docs/adr/0011-workshop.md, § 6;
## решения владельца по #823).
##  * в палитре, вкладка «Земля», есть кисть «Старт» со своим значком;
##  * карта с лагерем и без «старта» ведёт себя, как раньше: котик начинает у лагеря;
##  * «старт» ставится в свободную клетку над полом; в стену и в воздух без пола — нет, и
##    сказано почему;
##  * второй «старт» — первый пропал: блок на карте один; отмена возвращает прежний;
##  * ластик стирает «старт»: котик снова начинает у лагеря; отмена возвращает блок;
##  * ластик стирает сундук лагеря и оба его терминала; закрасить терминал тоже можно;
##  * файл карты помнит «старт»; «Играть» — котик у «старта», а не в лагере; «В редактор» —
##    блок на месте, лагеря по-прежнему нет.

const WORKSHOP: int = 3

var ed: MapEditor = null
var _slot0: String = ""
var _title0: String = ""
## Клетка «старта» на чистой площадке далеко от лагеря.
var spot: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	_slot0 = Save.slot
	_title0 = Save.title
	ed = scene.get("map_editor")
	if ed == null:
		ok("узел редактора есть", false)
		finish()
		return
	_wipe_slots()
	_fresh_editor()
	Game.creative = true
	Save.slot = Creative.slot(WORKSHOP)
	Save.title = Creative.title(WORKSHOP)
	await wait(0.3)
	ed.open()
	await wait(0.3)
	ok("редактор открыт", ed.active and Game.editing)
	_site()
	_palette()
	_place()
	_one_on_map()
	_erase_start()
	_camp()
	await _file()
	await _play()
	ed.test_input = {}
	ed.close()
	_fresh_editor()
	Game.creative = false
	Save.slot = _slot0
	Save.title = _title0
	_wipe_slots()
	clear_input()
	finish()


## Редактор — как при первом открытии новой мастерской: узел редактора один на все сценарии
## процесса, и вид, быстрый ряд и счётчики прошлого сценария в нём остаются.
func _fresh_editor() -> void:
	Game.editor_state = {}
	ed._fill_quick([])
	ed.quick_sel = 0
	ed.tool = MapEditor.Tool.BRUSH
	ed.density = 1
	ed.sizes = [1, 3, 1, 7, 1]
	ed.strokes = 0
	ed.painted = 0
	ed.erased = 0
	ed.seeded = 0
	ed.last_deny = ""
	ed._undo.clear()
	ed._redo.clear()


func _wipe_slots() -> void:
	for s in [Creative.slot(WORKSHOP), Save.title_slot(Creative.MAP_TITLE), Save.title_slot("%s 2" % Creative.MAP_TITLE)]:
		Save.delete_world(s)


## Чистая площадка в небе, в полусотне клеток от лагеря: пол из плиты, над ним пусто.
func _site() -> void:
	spot = Vector2i(clampi(World.beacon_cell.x + 50, 12, World.W - 12), 20)
	clear_box(spot - Vector2i(4, 8), 9, 9)
	for x in range(spot.x - 4, spot.x + 5):
		World.set_tile(x, spot.y + 1, IDs.T.STEEL)


# ------------------------------------------------------------------ ПАЛИТРА

func _palette() -> void:
	var brush: Dictionary = EditorPalette.start()
	var ground: Array = EditorPalette.brushes(EditorPalette.TAB_GROUND)
	var listed: bool = false
	for b in ground:
		listed = listed or EditorPalette.same(b, brush)
	ok("в палитре, вкладка «Земля», есть кисть «Старт» со своим значком", listed and EditorPalette.valid(brush)
			and EditorPalette.is_start(brush) and EditorPalette.name_of(brush) == "Старт" and EditorPalette.icon_of(brush) != null
			and EditorPalette.tab_of(brush) == EditorPalette.TAB_GROUND and not EditorPalette.is_tile(brush)
			and not EditorPalette.is_item(brush))
	var pair: Dictionary = EditorPalette.from_pair(EditorPalette.to_pair(brush))
	ok("кисть «Старт» переживает запись быстрого ряда", EditorPalette.same(pair, brush))
	ok("карта с лагерем и без «старта»: блока нет, котик начинает у лагеря — как раньше", World.start_cell == World.NO_START
			and World.spawn_point.distance_to(World.camp_spawn) < 0.5 and World.camp_chest_cell.x >= 0,
			"старт %s, лагерь %s" % [str(World.start_cell), str(World.camp_spawn)])


# ------------------------------------------------------------------ ПОСТАВИТЬ

func _place() -> void:
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.pick(EditorPalette.start())
	ed._finish_stroke()
	var wall: int = ed.paint_at(spot + Vector2i(0, 1))
	var said_wall: String = ed.last_deny
	ed._finish_stroke()
	var air: int = ed.paint_at(spot + Vector2i(0, -5))
	var said_air: String = ed.last_deny
	ed._finish_stroke()
	ok("в стену и в воздух без пола «старт» не ставится — и сказано почему", wall == 0 and air == 0
			and World.start_cell == World.NO_START and said_wall.contains("над полом") and said_air.contains("над полом")
			and not ed.start_fits(spot + Vector2i(0, 1)) and not ed.start_fits(spot + Vector2i(0, -5)) and ed.start_fits(spot),
			"«%s»" % said_wall)
	UI.hud.clear_notes()
	var n: int = ed.paint_at(spot)
	ed._finish_stroke()
	ok("«старт» встал в свободную клетку над полом: отсюда котик начнёт игру", n == 1 and World.start_cell == spot
			and World.world_to_cell(World.spawn_point) == spot and World.spawn_point.distance_to(World.camp_spawn) > 40.0 * World.TILE * 0.5,
			"старт %s, точка %s" % [str(World.start_cell), str(World.spawn_point)])
	ok("блок мира при этом не изменился: «старт» — метка, а не блок", World.get_tile_v(spot) == IDs.T.AIR
			and not World.machines.has(spot))
	# Мазок кисть «Старт» не тянет: блок ставит одно нажатие.
	ed.paint_at(spot + Vector2i(1, 0), false)
	ed._finish_stroke()
	ok("за мазком «старт» не тянется", World.start_cell == spot)


# ------------------------------------------------------------------ ОДИН НА КАРТЕ

func _one_on_map() -> void:
	var second: Vector2i = spot + Vector2i(3, 0)
	ed.paint_at(second)
	ed._finish_stroke()
	ok("второй «старт» — первый пропал: блок на карте один", World.start_cell == second
			and World.world_to_cell(World.spawn_point) == second)
	ed.undo()
	ok("отмена возвращает прежний «старт»", World.start_cell == spot and World.world_to_cell(World.spawn_point) == spot)
	ed.redo()
	ok("повтор — снова второй", World.start_cell == second)
	ed.undo()


# ------------------------------------------------------------------ СТЕРЕТЬ

func _erase_start() -> void:
	ed._finish_stroke()
	var erased: bool = ed.erase_cell(spot)
	ed._finish_stroke()
	ok("ластик стирает «старт»: котик снова начинает у лагеря", erased and World.start_cell == World.NO_START
			and World.spawn_point.distance_to(World.camp_spawn) < 0.5)
	ed.undo()
	ok("отмена возвращает блок «старт»", World.start_cell == spot and World.world_to_cell(World.spawn_point) == spot)
	# Пипетка берёт «старт» с карты; областью его не заливают.
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	var picked: bool = ed.pipette(spot)
	var filled: int = ed.area(spot + Vector2i(-2, -2), spot + Vector2i(2, -1))
	ok("пипетка берёт «старт» с карты; область им не заливают — и сказано почему", picked
			and EditorPalette.is_start(ed.brush()) and filled == 0 and ed.last_deny.contains("Старт на карте один")
			and World.start_cell == spot, "«%s»" % ed.last_deny)


# ------------------------------------------------------------------ ЛАГЕРЬ

func _camp() -> void:
	var chest: Vector2i = World.camp_chest_cell
	var drops0: int = Save._item_nodes().size()
	var terms: Array = []
	for t in World.terminals:
		if absi((t as Vector2i).x - World.beacon_cell.x) <= 8:
			terms.append(t)
	var all0: int = World.terminals.size()
	ed._finish_stroke()
	var took: bool = ed.erase_cell(chest)
	ed._finish_stroke()
	ok("ластик стирает сундук лагеря: вещи из него на землю не сыплются, клетку сундука мир больше не помнит",
			chest.x >= 0 and took and not World.machines.has(chest) and World.camp_chest_cell.x < 0
			and Save._item_nodes().size() == drops0, "сундук %s" % str(chest))
	ok("у лагеря два терминала, оба на месте", terms.size() == 2 and World.get_tile_v(terms[0]) == IDs.T.TERMINAL
			and World.get_tile_v(terms[1]) == IDs.T.TERMINAL, "нашлось %d" % terms.size())
	if terms.size() < 2:
		return
	ed.erase_cell(terms[0])
	ed._finish_stroke()
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	ed.paint_tile(terms[1], IDs.T.STONE)
	ed._finish_stroke()
	ok("терминалы лагеря стираются и закрашиваются: в списке мира их больше нет", World.get_tile_v(terms[0]) == IDs.T.AIR
			and World.get_tile_v(terms[1]) == IDs.T.STONE and World.terminals.size() == all0 - 2
			and not World.terminals.has(terms[0]) and not World.terminals.has(terms[1]),
			"терминалов %d → %d" % [all0, World.terminals.size()])
	ed.undo()
	ok("отмена возвращает закрашенный терминал и его запись", World.get_tile_v(terms[1]) == IDs.T.TERMINAL
			and World.terminals.has(terms[1]) and World.terminals.size() == all0 - 1,
			"блок %d, в списке %s, терминалов %d из %d" % [World.get_tile_v(terms[1]), World.terminals.has(terms[1]),
			World.terminals.size(), all0])
	ed.redo()
	ed.pick(EditorPalette.start())


# ------------------------------------------------------------------ ФАЙЛ

func _file() -> void:
	var saved: bool = Save.save_game(Save.slot)
	World.set_start(World.NO_START)
	var loaded: bool = UI.quick_load()
	await wait(0.3)
	ok("файл карты помнит «старт» и то, что лагеря нет", saved and loaded and ed.active and World.start_cell == spot
			and World.world_to_cell(World.spawn_point) == spot and World.camp_chest_cell.x < 0
			and World.spawn_point.distance_to(World.camp_spawn) > 16.0, "старт %s; %s" % [str(World.start_cell), Save.last_error])


# ------------------------------------------------------------------ ИГРАТЬ

func _play() -> void:
	var title: String = ed.play()
	await wait(0.5)
	var at: Vector2i = World.world_to_cell(player.global_position)
	ok("«Играть» на карте без лагеря: котик стоит у «старта», а не там, где был лагерь", title != "" and not Game.creative
			and not ed.active and player.visible and maxi(absi(at.x - spot.x), absi(at.y - spot.y)) <= 1
			and World.world_to_cell(Game.respawn_point()) == spot,
			"«%s», котик в клетке %s, старт %s; %s" % [title, str(at), str(spot), Save.last_error])
	var back: bool = UI.pause.back_to_editor()
	await wait(0.5)
	ok("«В редактор»: блок «старт» на месте, сундука лагеря по-прежнему нет", back and ed.active and Game.creative
			and World.start_cell == spot and World.camp_chest_cell.x < 0, "старт %s" % str(World.start_cell))
