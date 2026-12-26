extends SceneTree
## Эталон ленты HUD для Rust (ADR-037). Перед шагом времени сохраняем, какие строки
## раскладка показала целиком, после каждой операции — очередь и ступени затухания.
##
##   python3 -B tools/engine_check.py notes

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/notes.bin"
const SHORT := "Далеко — подойди ближе"
const LONG := "Зелье варят в котле из воды, гриба и лунной травы на огне до утра"

var _ui: Node
var _hud: Control
var _steps: Array = []
var _visible := false
var _waiting := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_ui = root.get_node("UI")
	_hud = _ui.hud
	for seed_value: int in SEEDS:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		_scenario(rng)
	if not (_visible and _waiting):
		printerr("Не удалось проверить показ и ожидание строк ленты")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_steps))
	var ok := file.get_error() == OK
	file.close()
	print("Лента HUD — %d операций" % _steps.size())
	quit(0 if ok else 1)


func _scenario(rng: RandomNumberGenerator) -> void:
	_screen(Vector2(1600, 720), true)
	_notify(SHORT)
	_age(0.375)
	for i in 6:
		_notify("Письмо №%d — %d рыбок" % [i + 1, rng.randi_range(1, 50)])
	_age(1.0)
	_notify(SHORT)
	_notify(SHORT)
	_age(2.75)
	_replace(SHORT, "Подойди к сундуку")
	_replace("Нет такой строки", SHORT)
	for dt: float in [1.0, 0.5, 0.625, 0.25, 3.75, 5.0]:
		_age(dt)

	_screen(Vector2(1080, 2400), true)
	_notify(LONG)
	_notify("До рассвета нужно отправить в соседнюю деревню %d брёвен и двадцать досок" % rng.randi_range(10, 99))
	_notify(LONG)
	_notify("+3 рыбки")
	_age(1.5)
	_replace(LONG, "Котёл готов")
	for dt: float in [1.75, 2.5, 1.25, 3.0, 5.0]:
		_age(dt)

	# Переполнение очереди и предел ожидания короткой строки за длинными.
	_screen(Vector2(1280, 720), false)
	for i in 5:
		_notify("День %d" % (i + 1))
	for i in 12:
		_notify("Заказ №%d на %d досок — " % [i + 1, rng.randi_range(1, 99)] + LONG)
	for i in 11:
		_age(5.0)

	_screen(Vector2(1280, 720), false)
	_notify("Запись легла.")
	_age(3.5)
	for i in 12:
		_age(0.125)
	_hud.visible = false
	_notify(SHORT)
	_age(5.0)
	_hud.visible = true


func _screen(canvas: Vector2, touch: bool) -> void:
	_ui.touch_on = touch
	_ui.ui_scale = 2.5 if touch else 1.0
	_hud.size = canvas / _ui.ui_scale
	_hud.visible = true
	_hud.clear_notes()
	_record({"op": "clear"})


func _notify(text: String) -> void:
	_hud.notify(text, Color.WHITE)
	_record({"op": "notify", "text": text})


func _replace(old: String, text: String) -> void:
	var result: bool = _hud.replace_note(old, text)
	_record({"op": "replace", "old": old, "text": text, "result": result})


func _age(dt: float) -> void:
	var feed: bool = _hud._feed_on()
	var on := 0
	if feed:
		for i in _hud.notes.size():
			if _hud.notes[i]["on"]:
				on |= 1 << i
	_visible = _visible or on != 0
	_hud._age_notes(dt)
	_record({"op": "age", "dt": dt, "feed": feed, "on": on})


func _record(step: Dictionary) -> void:
	var hud_script: GDScript = _hud.get_script()
	var notes: Array = []
	for note: Dictionary in _hud.notes:
		_waiting = _waiting or note["wait"] > 0.0
		notes.append({"text": note["text"], "ttl": note["ttl"], "need": note["need"],
				"show": note["show"], "wait": note["wait"], "fade": hud_script.note_fade_step(note["ttl"])})
	step["featured"] = _hud._note_featured()
	step["notes"] = notes
	_steps.append(step)
