extends "res://tools/llm_play.gd"
## Проверка без записи и без окон. Из корня проекта после импорта:
## godot --headless --path . --script res://tools/video/star3_smoke.gd

class SetWorld:
	extends Node
	var vents: Array[Vector2i] = [Vector2i(1, 2), Vector2i(2, 3)]
	var terminals: Array[Vector2i] = [Vector2i(4, 5), Vector2i(5, 6)]
	var lit: Array[Vector2i] = []

	func _rebuild_lights() -> void:
		lit = vents + terminals

	func add_world_node(actor: Node) -> void:
		add_child(actor)


func _initialize() -> void:
	# Нужны автозагрузки проекта, в том числе Game для освещения актёров.
	_check_set.call_deferred()


func _check_set() -> void:
	quit(1)
	var room := SetWorld.new()
	root.add_child(room)
	current_scene = room
	world = room
	var vents_before := room.vents.duplicate()
	var terminals_before := room.terminals.duplicate()
	_setup({"hide": {"lights": [2, 4]}})
	if room.lit != [Vector2i(1, 2), Vector2i(5, 6)] or room.vents != vents_before or room.terminals != terminals_before:
		push_error("Скрытие огней изменило мир или не учло границы площадки")
		return
	var actor := {"name": "Адеквит", "kind": "adekvit", "at": [100, 200]}
	_setup({"cast": {"script": "res://tools/video/star3_folk.gd", "do": [actor]}})
	var fx: Node = load("res://tools/video/film_fx.gd").new()
	room.add_child(fx)
	if fx.call("_anchor", "@cast:Адеквит") != Vector2(100, 108):
		push_error("Не нашлась точка для реплики актёра")
		return
	_setup({"cast": false})
	if fx.call("_anchor", "@cast:Адеквит") != Vector2.INF:
		push_error("Снятый с площадки актёр остался в кадре")
		return
	print("Проверены свет, постановка актёра, реплика и снятие с площадки")
	quit(0)
