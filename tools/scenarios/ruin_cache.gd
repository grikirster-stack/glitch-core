extends ScenarioBase
## Тайники руин (ADR-001 § 4.9, #35): в каждой руине сундук хозяина с 3–6
## предметами по его роли и табличка с именем места из Lore.
##
## Герой подходит к тайнику, держит E — открывается сундук; табличка при подходе
## даёт подсказку в HUD. Потом мир пересоздаётся: тот же сид — те же тайники и
## имена, другой сид — другие. В конце мир возвращается к сиду сцены.

func run() -> void:
	var caches: Array = World.ruin_caches
	ok("у каждой руины есть тайник", caches.size() == Lore.RUIN_COUNT,
			"тайников %d из %d" % [caches.size(), Lore.RUIN_COUNT])
	var bad: Array = []
	for c in caches:
		var chest = c["chest"]
		# Редкая находка (элитры, 5 %) — сверх 3–6 предметов роли.
		var n: int = 0
		for it in _items(chest):
			if not World.RUIN_RARE.has(int(it[0])):
				n += 1
		if chest == null or not is_instance_valid(chest) or World.machines.get(c["cell"]) != chest \
				or n < World.RUIN_CACHE_MIN or n > World.RUIN_CACHE_MAX:
			bad.append("%d:%d" % [int(c["index"]), n])
	ok("в каждом тайнике сундук с 3–6 предметами", bad.is_empty(), str(bad))
	ok("у каждой мастерской открыта дверь", _shut().is_empty(), "заперты: %s" % str(_shut()))
	if caches.is_empty():
		finish()
		return

	# Подойти к тайнику и открыть его, как человек: держать E.
	var cache: Dictionary = caches[0]
	var spot: Vector2 = World.cell_to_world(cache["cell"])
	# Встаём с той стороны сундука, где терминала рядом нет (сид 12345: терминал в двух
	# клетках от тайника). Раньше терминал без питания перехватывал E; с #116 — нет
	# (см. interact_priority), но здесь проверяем тайник, а не приоритет E.
	var offsets: Array = []
	for o in [Vector2(0, -4), Vector2(16, -4), Vector2(-16, -4), Vector2(24, -4), Vector2(-24, -4),
			Vector2(0, -20), Vector2(16, -20), Vector2(-16, -20)]:
		if not _near_terminal(spot + o):
			offsets.append(o)
	var placed: bool = place_near(spot, offsets)
	ok("герой встал у тайника", placed, str(cache["cell"]))
	hold(KEY_E)
	var opened: bool = await wait_until(func() -> bool:
		return UI.panel.visible and UI.panel.chest == cache["chest"], 3.0)
	release(KEY_E)
	ok("тайник открывается по E", opened, "«%s»" % cache["name"])
	var sign = cache["sign"]
	var told: bool = await wait_until(func() -> bool: return bool(sign.announced), 2.0)
	ok("табличка подсказала имя места при подходе", told, "«%s»" % sign.title)
	if UI.panel.visible:
		UI.panel.close()

	# Детерминизм: тот же сид — те же тайники, другой сид — другие.
	var seed0: int = World.world_seed
	var snap0: Array = _snapshot()
	regen_world(seed0)
	ok("тот же сид — те же тайники и имена", _snapshot() == snap0)
	var shut: Array = []
	for k in range(1, 5):
		regen_world(seed0 + 7 * k)
		shut.append_array(_shut())
	ok("и в других мирах — тоже (раньше каждую четвёртую закладывало породой)", shut.is_empty(), "заперты: %s" % str(shut))
	regen_world(seed0 + 7)
	var snap1: Array = _snapshot()
	ok("другой сид — другие имена мест", _col(snap1, 0) != _col(snap0, 0),
			"%s / %s" % [str(_col(snap0, 0)), str(_col(snap1, 0))])
	ok("другой сид — другое содержимое тайников", _col(snap1, 3) != _col(snap0, 3))
	regen_world(seed0)
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	finish()


## Мастерские, из которых нет выхода в ход за стеной: ни слева, ни справа в стене нет двери в две клетки.
func _shut() -> Array:
	var out: Array = []
	for c in World.ruin_caches:
		var open: bool = false
		for side in [-1, 1]:
			var door: Vector2i = Vector2i(int(c["cx"]) + side * int(c["half"]), int(c["floor"]) - 2)
			var way: bool = true
			for cell in [door, door + Vector2i(0, -1), door + Vector2i(side, 0), door + Vector2i(side, -1)]:
				way = way and not DB.tile_solid(World.get_tile_v(cell))
			open = open or way
		if not open:
			out.append("%d:%s" % [World.world_seed, String(c["name"])])
	return out


## Точка в зоне терминала (там E достаётся терминалу, а не сундуку).
func _near_terminal(p: Vector2) -> bool:
	for t in World.terminals:
		if World.cell_to_world(t).distance_to(p) < 44.0:
			return true
	return false


## Предметы сундука: [[id, число], ...] по непустым слотам.
func _items(chest) -> Array:
	var out: Array = []
	if chest == null or not is_instance_valid(chest):
		return out
	for s in chest.slots:
		if not s.is_empty():
			out.append([s.id, s.count])
	return out


## Слепок тайников мира: имя, роль, клетка, содержимое.
func _snapshot() -> Array:
	var out: Array = []
	for c in World.ruin_caches:
		out.append([c["name"], c["role"], c["cell"], _items(c["chest"])])
	return out


## Один столбец слепка: 0 — имена, 3 — содержимое.
func _col(snap: Array, k: int) -> Array:
	var out: Array = []
	for e in snap:
		out.append(e[k])
	return out
