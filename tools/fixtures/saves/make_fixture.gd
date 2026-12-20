extends ScenarioBase
## Замороженное сохранение для сценария save_compat (tools/scenarios/save_compat.gd). Этот файл
## запускают не здесь, а в старой версии: python tools/save_compat_fixture.py <тег> кладёт его в
## сценарии той версии и запускает. Та версия ставит в небе все свои постройки (COMPAT_KINDS),
## кладёт в сундуки все свои предметы, ставит в ряд клетки всех видов (кроме воды и лавы: они
## текут), даёт герою вещи и пишет мир своим же Save.save_game. Рядом с файлом — что в нём было
## по словам той версии: COMPAT_OUT + «.sav» и «.expect».

var _out: String = ""


func run() -> void:
	_out = OS.get_environment("COMPAT_OUT")
	player.invuln = 1.0e9
	await wait(0.5)
	var kinds: PackedStringArray = OS.get_environment("COMPAT_KINDS").split(",", false)
	var placed: int = 0
	var x: int = 20
	for kind in kinds:
		while x < World.W - 20 and World.get_tile(x, 6) != IDs.T.AIR:
			x += 1
		if x >= World.W - 20:
			break
		var c: Vector2i = Vector2i(x, 6)
		if not World.machines.has(c) and MachineBase.place_machine(String(kind), c):
			placed += 1
		x += 2
	ok("поставлены все постройки версии", placed == kinds.size(), "%d из %d" % [placed, kinds.size()])
	var item_count: int = IDs.I.keys().size()
	var cx: int = 20
	var chest = null
	var in_chest: int = 0
	for id in range(1, item_count):
		if chest == null or in_chest >= 24:
			chest = null
			while chest == null and cx < World.W - 20:
				var cc: Vector2i = Vector2i(cx, 9)
				cx += 2
				if World.get_tile(cc.x, cc.y) == IDs.T.AIR and not World.machines.has(cc) \
						and MachineBase.place_machine("Chest", cc):
					chest = World.machines[cc]
			in_chest = 0
			if chest == null:
				break
		chest.receive_item(id, 3)
		in_chest += 1
	var tile_keys: Array = IDs.T.keys()
	var tx: int = 20
	for t in range(1, tile_keys.size()):
		if String(tile_keys[t]) in ["WATER", "LAVA"]:
			continue
		while tx < World.W - 20 and World.get_tile(tx, 3) != IDs.T.AIR:
			tx += 1
		World.set_tile(tx, 3, t)
		tx += 1
	for id in range(1, mini(12, item_count)):
		player.inv.add(id, 2)
	await wait(1.0)
	var saved: bool = Save.save_game("compat")
	ok("мир записан", saved, Save.path_for("compat"))
	_write(_out + ".sav", FileAccess.get_file_as_bytes(Save.path_for("compat")))
	_write(_out + ".expect", (JSON.stringify(_state(), "\t") + "\n").to_utf8_buffer())
	finish()


## Что в мире перед записью: постройки по клеткам, вещи в сундуках и у героя, где он стоит.
func _state() -> Dictionary:
	var d: Dictionary = Save.gather()
	var machines: Array = []
	for rec in d.get("machines", []):
		if rec is Dictionary:
			var c: Vector2i = rec.get("cell", Vector2i(-1, -1))
			machines.append("%s@%d,%d" % [String(rec.get("kind", "?")), c.x, c.y])
	machines.sort()
	var chests: Dictionary = {}
	for c in World.machines.keys():
		var m = World.machines[c]
		if m is Chest:
			for st in m.slots:
				if st != null and st.count > 0:
					chests[str(st.id)] = int(chests.get(str(st.id), 0)) + st.count
	var inv: Dictionary = {}
	for id in range(1, IDs.I.keys().size()):
		var n: int = player.inv.count_of(id)
		if n > 0:
			inv[str(id)] = n
	var pc: Vector2i = World.world_to_cell(player.global_position)
	return {
		"tag": OS.get_environment("COMPAT_TAG"),
		"seed": World.world_seed,
		"file_version": int(d.get("version", 0)),
		"machines": machines,
		"chests": chests,
		"inv": inv,
		"player": [pc.x, pc.y],
		"hp": player.hp,
		"items_ground": (d.get("items", []) as Array).size(),
	}


func _write(path: String, bytes: PackedByteArray) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		ok("файл %s открыт на запись" % path, false)
		return
	f.store_buffer(bytes)
	f.close()
