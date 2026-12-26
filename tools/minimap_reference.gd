extends SceneTree
## Эталон миникарты для Rust (ADR-037). Снимаем слои HUD и отдельно положение меток.
## Сам _draw_map_layer вне кадра вызывать нельзя.
##
##   python3 -B tools/engine_check.py minimap

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/minimap.bin"

var _world: Node
var _hud: Control


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_world = root.get_node("World")
	_world.blind = true
	_hud = root.get_node("UI").hud
	var save: GDScript = load("res://scripts/core/save.gd")
	var biomes := load("res://scripts/world/biomes.gd")
	var worlds: Array = []
	var ruins := false
	var village := false
	var grate := false
	for seed_value: int in SEEDS:
		for biome: String in biomes.ORDER:
			save._clear_world_nodes()
			_world.biome = biome
			_world.generate(seed_value)
			var sample := _record(seed_value, biome)
			if sample.is_empty():
				printerr("Не удалось проверить миникарту ", seed_value, " ", biome)
				quit(1)
				return
			var frames: Array = sample["frames"]
			ruins = ruins or frames[1]["ruins"].size() > frames[0]["ruins"].size()
			village = village or (frames[1]["village"] and not frames[0]["village"])
			grate = grate or not frames[2]["sealed"].is_empty()
			worlds.append(sample)
	if worlds.size() != 24 or not (ruins and village and grate):
		printerr("Неполная проверка миникарты. Миров ", worlds.size(), ", руины ", ruins,
				", деревня ", village, ", решётка ", grate)
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(worlds))
	var ok := file.get_error() == OK
	file.close()
	print("Миникарта — 4 снимка для каждого из %d миров" % worlds.size())
	quit(0 if ok else 1)


func _record(seed_value: int, biome: String) -> Dictionary:
	_hud._on_explored_reset()
	_hud._bake_map_if_changed()
	var sky := _sky_cell()
	if sky.x < 0:
		return {}
	var grate := Vector2i(-1, -1)
	for v: Vector2i in _world.vents:
		if _world.get_tile(v.x, v.y) == IDs.T.AIR:
			grate = v
			break
	var frames := [_snapshot()]
	var reveal: Array[Vector2i] = [_sample(sky), _sample(Vector2i.ZERO),
			_sample(Vector2i(_world.W - 1, _world.H - 1))]
	for t: Vector2i in _world.terminals:
		reveal.append(_sample(t))
	for v: Vector2i in _world.vents:
		reveal.append(_sample(v))
	if _world.village_cell.x >= 0:
		reveal.append(_world.village_cell + Vector2i(-20, -2))
	_world.reveal_cells(reveal)
	frames.append(_snapshot())
	for build: bool in [true, false]:
		_world.set_tile(sky.x, sky.y, IDs.T.STONE if build else IDs.T.AIR)
		if grate.x >= 0:
			_world.set_tile(grate.x, grate.y, IDs.T.VENT_GRATE if build else IDs.T.AIR)
		if not _hud._bake_map_if_changed():
			_hud._apply_sky_changes()
		frames.append(_snapshot())
	if frames[0]["fog"] == frames[1]["fog"] or frames[1]["vents"].size() != _world.vents.size():
		printerr("Не открылся туман или потерялась вентиляция")
		return {}
	if frames[1]["map"] == frames[2]["map"] or frames[1] != frames[3]:
		printerr("Блок в небе не появился или миникарта не восстановилась")
		return {}
	var cores := _cores()
	if cores.is_empty():
		return {}
	return {"seed": seed_value, "biome": biome, "sky": _index(sky), "cores": cores, "hero": _hero(),
			"grate": _index(grate) if grate.x >= 0 else -1, "reveal": _indices(reveal), "frames": frames}


## Установка второго ядра переносит метку, снятие возвращает её к первому.
func _cores() -> Array:
	var machines: GDScript = load("res://scripts/machines/machine_base.gd")
	var game: Node = root.get_node("Game")
	var sites := [Vector2i(40, 14), Vector2i(_world.W - 40, 18)]
	var frames := [_markers()]
	for c: Vector2i in sites:
		if not machines.place_machine("RainbowCore", c) or not game.core_placed():
			return []
		frames.append(_markers())
	sites.reverse()
	for c: Vector2i in sites:
		_world.machines[c].dismantle()
		if _world.machines.has(c):
			return []
		frames.append(_markers())
	return frames


## Игрок стоит на месте. Смена ядра сама должна обновить метку.
func _markers() -> Array:
	_hud._update_map(0.0)
	var out := []
	for size: Vector2 in [Vector2(_hud.MAP_SIZE), _hud.MAP_SIZE_TOP]:
		var marker: Rect2 = _hud._core_marker(size)
		if marker.has_area():
			out.append(marker)
	return out


## Вызываем сам HUD. На телефоне точка у правого края раньше выходила за карту.
func _hero() -> Array:
	var ui: Node = root.get_node("UI")
	var touch: bool = ui.touch_on
	var old_size := _hud.size
	var player: Node2D = load("res://scripts/entities/player.gd").new()
	root.add_child(player)
	_hud.player = player
	_hud.size = Vector2(960, 540)
	var out := []
	for phone: bool in [false, true]:
		ui.touch_on = phone
		for c: Vector2i in [Vector2i.ZERO, Vector2i(320, 90), Vector2i(480, 33),
				Vector2i(600, 160), Vector2i(_world.W - 1, _world.H - 1)]:
			player.global_position = _world.cell_to_world(c)
			_hud._update_map(0.0)
			out.append(_hud._map_dot)
	_hud.player = null
	player.free()
	_hud.size = old_size
	ui.touch_on = touch
	return out


## Последняя клетка пикселя — проверка округления верхней границы _sky_px_built.
func _sky_cell() -> Vector2i:
	var size: Vector2i = _hud.MAP_SIZE
	for px in range(1, size.x - 1):
		var x: int = ((px + 1) * _world.W - 1) / size.x
		var y: int = (2 * _world.H - 1) / size.y
		if _world.get_tile(x, y) == IDs.T.AIR and not _hud._sky_px_built(px, 1) \
				and _hud._map_img.get_pixel(px, 1).is_equal_approx(_hud.C_MAP_SKY):
			return Vector2i(x, y)
	return Vector2i(-1, -1)


## Клетка мира, которую HUD проверяет в центре данного пикселя миникарты.
func _sample(c: Vector2i) -> Vector2i:
	var size: Vector2i = _hud.MAP_SIZE
	return _hud._map_cell(c.x * size.x / _world.W, c.y * size.y / _world.H)


func _index(c: Vector2i) -> int:
	return c.y * _world.W + c.x


func _indices(cells: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c: Vector2i in cells:
		out.append(_index(c))
	return out


func _snapshot() -> Dictionary:
	var vents := PackedInt32Array()
	var sealed := PackedInt32Array()
	for v: Vector2i in _world.vents:
		if _hud.map_explored_at(v):
			vents.append(_index(v))
			if _world.is_vent_sealed(v):
				sealed.append(_index(v))
	return {"map": _hud._map_img.get_data(), "fog": _hud._fog_open.duplicate(),
			"ruins": _indices(_hud.map_ruin_terminals()), "vents": vents,
			"sealed": sealed, "village": _hud.village_on_map()}
