extends SceneTree
## Зов закрытой игры (CallPlan, ADR-018 § 2): в какой час, о чём и каким текстом звать, и что об этом помнить. Дела
## кончаются не позже чем через 48 минут после выхода: дольше мир без игрока не живёт (CallDeeds.HORIZON).
## Запуск: python3 -B tools/engine_check.py calls

const OUTPUT := "res://engine/target/calls.bin"
const CASES := 4000
const KINDS := ["treats", "full", "bloom"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var plan: GDScript = load("res://scripts/core/call_plan.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261229
	var key := func(kind: String) -> String:
		return "%s:%d:12:%d" % [kind, rng.randi_range(100, 103), rng.randi_range(0, 2)]
	var cases := []
	for i in CASES:
		var start := rng.randi_range(1_700_000_000, 1_900_000_000)
		var close := start + rng.randi_range(0, 30 * 3600)
		# Местное время от UTC−12 до UTC+14, бывают и половины часа.
		var bias := rng.randi_range(-24, 28) * 30
		var memo := {"on": rng.randf() < 0.95, "told": [], "last": {}}
		for kind: String in KINDS:
			if rng.randf() < 0.5:
				memo["last"][kind] = rng.randi_range(0, 2)
			# Вместе не больше CALL_TOLD_MAX: длиннее игра свою память не держит.
			for k in rng.randi_range(0, 20):
				memo["told"].append("%s:%d:40:%d" % [kind, i, k])
			if rng.randf() < 0.5:
				memo["told"].append(key.call(kind))
		var deeds := []
		for k in rng.randi_range(0, 4):
			var kind: String = KINDS[rng.randi_range(0, 2)]
			deeds.append({"key": key.call(kind), "kind": kind, "who": "Буся", "n": rng.randi_range(1, 9),
					"at": close + rng.randi_range(0, 48 * 60)})
		var calls: Array = plan.plan(start, close, bias, deeds, memo)
		var opened := close + rng.randi_range(0, 3 * 86400)
		cases.append({"start": start, "close": close, "bias": bias, "memo": memo, "deeds": deeds, "calls": calls,
				"opened": opened, "settled": plan.settle(memo, calls, opened)})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не открыть ", OUTPUT, ": ", FileAccess.get_open_error())
		quit(1)
		return
	file.store_buffer(var_to_bytes(cases))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)
