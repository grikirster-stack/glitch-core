extends ScenarioBase
## Герой внутри блоков и постройки закрытой игры (#1516).
##
##  * герой оказался в породе: Player.BURIED_WAIT он ждёт сам, потом стоит на ближайшем свободном
##    месте; рядом со стеной, на полу и под низким потолком его никуда не переставляет;
##  * лагерь застроен: возрождение — рядом, а не внутри чужой стены (World.safe_spawn);
##  * пост хранителя удалён, а ссылка в World.machines осталась — keeper_post() отвечает «нет», а не
##    трогает удалённое (в выпускной сборке на этом вылетал телефон); World.forget_scene() ссылок не
##    оставляет.

const DEEP: int = 24


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	await _rock()
	await _quiet()
	_camp()
	_stale()
	player.invuln = 0.0
	finish()


func _rock() -> void:
	var c: Vector2i = Vector2i(-1, -1)
	for x in range(World.beacon_cell.x + 16, World.W - 8):
		var at: Vector2i = Vector2i(x, int(World.surface[x]) + DEEP)
		var solid: bool = true
		for ox in range(-1, 2):
			for oy in range(-1, 2):
				if not World.is_solid_cell(at + Vector2i(ox, oy)):
					solid = false
		if solid:
			c = at
			break
	ok("в породе есть место, где кругом блоки", c.x >= 0, str(c))
	if c.x < 0:
		return
	var was: int = player.unburied
	player.global_position = World.cell_to_world(c)
	player.vel = Vector2.ZERO
	ok("герой в породе — внутри блоков", player.buried())
	await wait(Player.BURIED_WAIT * 0.5)
	ok("сразу его не переставляет: лапы могут выкопать сами", player.unburied == was)
	var out: bool = await wait_until(func() -> bool: return player.unburied > was, Player.BURIED_WAIT + 2.0)
	ok("через %.1f с герой стоит на свободном месте" % Player.BURIED_WAIT, out and not player.buried(),
			"клетка %s" % World.world_to_cell(player.global_position))


## У стены, на полу и под потолком в два блока — не «внутри блоков».
func _quiet() -> void:
	var x: int = clampi(World.beacon_cell.x + 24, 8, World.W - 9)
	var g: int = int(World.surface[x])
	for cx in range(x - 3, x + 4):
		for cy in range(g - 4, g):
			World.set_tile(cx, cy, IDs.T.AIR)
		World.set_tile(cx, g, IDs.T.STEEL)
		World.set_tile(cx, g - 3, IDs.T.STEEL)
	for cy in range(g - 3, g):
		World.set_tile(x + 1, cy, IDs.T.STEEL)
	stand_at_cell(Vector2i(x, g - 1))
	hold(KEY_D)
	await wait(0.3)
	var was: int = player.unburied
	var from: Vector2 = player.global_position
	await wait(Player.BURIED_WAIT + 1.0)
	release(KEY_D)
	ok("вплотную к стене и под низким потолком героя не переставляет", player.unburied == was
			and not player.buried() and player.global_position.distance_to(from) < 4.0,
			"%s → %s" % [from, player.global_position])


func _camp() -> void:
	ok("лагерь свободен — место появления прежнее", World.safe_spawn() == World.spawn_point)
	var c: Vector2i = World.world_to_cell(World.spawn_point)
	for dx in range(-2, 3):
		for dy in range(-2, 2):
			var at: Vector2i = c + Vector2i(dx, dy)
			if not World.machines.has(at):
				World.set_tile(at.x, at.y, IDs.T.STEEL)
	var spot: Vector2 = World.safe_spawn()
	ok("лагерь застроен — место появления рядом и не в блоках", spot != World.spawn_point
			and not World.rect_solid_hero(Rect2(spot - Player.SIZE * 0.5, Player.SIZE))
			and spot.distance_to(World.spawn_point) < 12.0 * World.TILE, "%s → %s" % [World.spawn_point, spot])
	player.respawn_at(spot)
	ok("возрождение на нём — герой не в блоках", not player.buried())


func _stale() -> void:
	var cell0: Vector2i = World.keeper_cell
	var machines0: Dictionary = World.machines.duplicate()
	var plants0: Array = World.plants.duplicate()
	var post: Node = Node2D.new()
	World.keeper_cell = Vector2i(1, 1)
	World.machines[World.keeper_cell] = post
	ok("на месте поста чужая постройка — поста нет", World.keeper_post() == null)
	post.free()
	ok("пост удалён, а ссылка осталась — поста нет, игра жива", World.keeper_post() == null)
	World.forget_scene()
	ok("игра закрыта — ссылок на её постройки и растения нет", World.machines.is_empty()
			and World.plants.is_empty() and World.keeper_post() == null)
	World.machines.merge(machines0)
	World.plants.append_array(plants0)
	World.keeper_cell = cell0
