extends SceneTree
## Проба мира с командной строки (docs/server.md, «Наши миры»): спросить у сервера по игровому
## порту, жив ли он, как называется, сколько в нём игроков и какая у него версия, — не входя
## в игру. Тот же вопрос задаёт меню «Наши миры» (ServerProbe).
##
##   godot --headless --path . --script res://tools/world_probe.gd -- --addr=имя.tun.ply.gg:51164
##   godot --headless --path . --script res://tools/world_probe.gd            # все миры из игры
##
## Печатает строку WORLD_PROBE {json} на каждый адрес. Код выхода: 0 — все ответили, 1 — кто-то
## молчит, 2 — неверный адрес.

var _left: int = 0
var _silent: int = 0


func _initialize() -> void:
	var targets: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--addr="):
			var d: Dictionary = WorldList.split_addr(a.substr(7))
			if not bool(d["ok"]):
				printerr("ПРОБА: адрес «%s» — %s" % [a.substr(7), String(d["error"])])
				quit(2)
				return
			targets.append({"id": "", "title": a.substr(7), "host": d["host"], "port": d["port"]})
	if targets.is_empty():
		var list: Dictionary = WorldList.builtin()
		for e in list["errors"]:
			printerr("ПРОБА: список миров — %s" % String(e))
		targets = list["worlds"]
	if targets.is_empty():
		print("ПРОБА: миров в списке нет — задайте --addr=имя:порт")
		quit(0)
		return
	_left = targets.size()
	for t in targets:
		var probe: ServerProbe = ServerProbe.new()
		root.add_child(probe)
		probe.finished.connect(_on_done.bind(t, probe))
		probe.start(String(t["host"]), int(t["port"]))


func _on_done(res: Dictionary, target: Dictionary, probe: ServerProbe) -> void:
	var line: Dictionary = res.duplicate()
	line["addr"] = "%s:%d" % [String(target["host"]), int(target["port"])]
	line["world"] = String(target.get("title", ""))
	line["status"] = WorldList.status_line(res)
	print("WORLD_PROBE " + JSON.stringify(line))
	if not bool(res.get("online", false)):
		_silent += 1
	probe.queue_free()
	_left -= 1
	if _left <= 0:
		quit(1 if _silent > 0 else 0)
