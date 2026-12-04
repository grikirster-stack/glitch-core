class_name CampaignBase
extends RefCounted
## Помощники постройки баз кампании: поставить постройку базы, залить прямоугольник
## клеток, найти вход старого лагеря.


## Клетка входа в лагерь: воздух у левого края пола, рядом с вентиляцией.
static func camp_door() -> Vector2i:
	return Vector2i(World.beacon_cell.x - 12, World.beacon_cell.y)


# ------------------------------------------------------------------ ПОСТРОЙКИ

## Поставить постройку в клетку (клетку освобождает). opts: dir, items [[id, n], …]
## (сундук), fuel (уголь в горелку). null — не вышло.
static func put(kind: String, c: Vector2i, opts: Dictionary = {}) -> MachineBase:
	if World.machines.has(c):
		return World.machines[c]
	if World.get_tile_v(c) != IDs.T.AIR:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	if not MachineBase.place_machine(kind, c):
		return null
	var m: MachineBase = World.machines[c]
	m.permanent = true   # постройка базы: разобрать её нельзя
	if opts.has("dir") and "dir" in m:
		m.set("dir", int(opts["dir"]))
		m.queue_redraw()
	if opts.has("fuel") and m.kind == "Burner" and m.has_method("add_fuel"):
		m.add_fuel(IDs.I.COAL, int(opts["fuel"]))
	for e in opts.get("items", []):
		m.receive_item(int(e[0]), int(e[1]))
	return m


static func fill(x0: int, y0: int, x1: int, y1: int, id: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if World.get_tile(x, y) != id:
				World.set_tile(x, y, id)
