extends "res://tools/load_reference.gd"
## Часы мастерской, обычной игры и мира сервера, где сутки длиннее (ADR-037). Сохраняем положение
## кнопки, долю суток, номер дня и игровое время сразу после каждого действия и на следующем кадре.
## python3 -B tools/engine_check.py clock

const CLOCK_OUTPUT := "res://engine/target/clock.bin"
const SLOW := '{"format": "glitch-world/1", "title": "Долгий день", "rules": {"day_length": 1.1}}'


func _run() -> void:
	_prepare()
	_game.regrow_in_scenario = false
	_game.mobs_in_scenario = false
	var cases: Array = []
	for i in SEEDS.size():
		_rng.seed = SEEDS[i]
		for kind: String in ["game", "workshop", "slow"]:
			_save._clear_world_nodes()
			load("res://scripts/world/world_pack.gd").apply_text(SLOW if kind == "slow" else "")
			_world.generate(SEEDS[i])
			_game.voyage.reset()
			var creative := kind == "workshop"
			_game.creative = creative
			_game.game_time = _rng.randf_range(0.0, 9000.0)
			_game.day_number = _rng.randi_range(1, 25)
			# До рассвета меньше кадра. Загрузка берёт время из файла даже при
			# остановленных часах, а в обычной игре игнорирует положение кнопки.
			_game.time_of_day = Balance.NIGHT_END - 0.00001
			var data: Dictionary = _save.gather()
			data["game"]["clock_mode"] = [1, 2, 99][i]
			var file: PackedByteArray = _save.encode(data)
			if not _open(file):
				return
			var steps: Array = []
			for action in ["start", -1, "cycle", "reload", "cycle", "cycle", "cycle", 99, "reload", 2, 1, 0]:
				steps.append(_clock_action(action))
				steps.append(_clock_action("tick"))
			cases.append({"file": file, "seed": SEEDS[i], "creative": creative,
					"skills": Skills.pack(_hero.skills), "steps": steps})
	_finish(CLOCK_OUTPUT, {"worlds": cases})


func _clock_action(action: Variant) -> Dictionary:
	var op := "set" if action is int else String(action)
	var changed := false
	match op:
		"set":
			_game.set_clock(action)
		"cycle":
			changed = _game.cycle_clock() != ""
		"reload":
			var saved: Dictionary = _game.save_state()
			_game.set_clock(0)
			_game.time_of_day = 0.0
			_game.load_state(saved)
		"tick":
			_game._process(FRAME)
	return {"op": op, "arg": action if action is int else 0, "changed": changed,
			"mode": _game.clock_mode, "stopped": _game.clock_stopped(), "day": _game.day_number,
			"time": _game.time_of_day, "seconds": _game.game_time, "dawn": _game.seconds_to_dawn(),
			"night": _game.seconds_to_night(), "cycle": _game.cycle_seconds()}
