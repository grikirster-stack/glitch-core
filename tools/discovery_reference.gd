extends SceneTree
## Плашка «Новый цвет!» из HUD. Запуск с отдельным профилем через
## python3 -B tools/engine_check.py discovery

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/discovery.bin"
const GAME := 0
const WORKSHOP := -1

var _game: Node
var _hud: Control
var _beams: RefCounted
var _flight: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not TestEnv.tool_loop(self) or not TestEnv.active():
		printerr("Для проверки цветов нужен тестовый профиль")
		quit(1)
		return
	_game = root.get_node("Game")
	_hud = root.get_node("UI").hud
	# Шаги HUD здесь задаём сами. Обычный _process ищет подсказки на карте,
	# которую для проверки цветов не загружаем.
	_hud.set_process(false)
	_beams = root.get_node("World").beams
	_flight = load("res://scripts/campaign/first_flight.gd").new()
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	root.add_child(hero)
	hero.set_physics_process(false)
	_game.player = hero
	_hud.player = hero
	var runs: Array = []
	for seed_value: int in SEEDS:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		for seen: int in [0, (1 << 1) | (1 << rng.randi_range(2, 7))]:
			runs.append({"seed": seed_value, "seen": seen, "frames": _play(seen, rng)})
	_game.mission = null
	_hud.player = null
	_game.player = null
	_flight.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(runs))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _play(seen: int, rng: RandomNumberGenerator) -> Array:
	_hud.colors_seen = seen
	_hud.disc_color = 0
	_hud.disc_t = 0.0
	_hud._disc_check = 0.0
	# Тонкий луч без сильных, затем те же сильные цвета в разных режимах.
	_beams.cells = {Vector2i.ZERO: 7}
	var colors := [7, 5, 6, 3, 4, 2, 1, 7]
	var frames := [
		_step(0.0, GAME, []),
		_step(0.5, WORKSHOP, colors),
		_step(0.5, 2, colors),
		_step(0.25, 4, colors),
		_step(0.25, 4, [7, 6, rng.randi_range(1, 5)]),
	]
	# Шесть раз даём следующему цвету сменить предыдущий на границе 0,5 с.
	# Последнюю плашку оставляем погаснуть, проверяя оба края затухания.
	for i in 7:
		frames.append(_step(0.125, GAME, []))
		frames.append(_step(0.375, GAME, [8, 0]))
		for j in 6:
			frames.append(_step(0.5, GAME, colors))
	frames.append(_step(0.25, GAME, []))
	frames.append(_step(0.25, GAME, colors))
	return frames


func _step(dt: float, mode: int, strong: Array) -> Dictionary:
	_game.creative = mode == WORKSHOP
	_game.mission = _flight if mode > 0 else null
	_flight.chapter = mode
	_beams.strong_cells.clear()
	for i in strong.size():
		_beams.strong_cells[Vector2i(i, 1)] = strong[i]
	var before: int = _hud.colors_seen
	_hud._update_discovery(dt)
	var left: float = _hud.disc_t
	# В _draw_discovery прозрачность вычисляется локально во время отрисовки.
	var opacity := clampf(minf(left, _hud.DISC_SEC - left) / 0.3, 0.0, 1.0)
	return {"dt": dt, "mode": mode, "strong": PackedByteArray(_beams.strong_cells.values()),
			"event": _hud.disc_color if _hud.colors_seen != before else 0,
			"seen": _hud.colors_seen, "color": _hud.disc_color, "count": _hud.colors_found(),
			"left": left, "opacity": opacity}
