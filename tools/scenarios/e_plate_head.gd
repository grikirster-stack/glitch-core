extends ScenarioBase
## Плашка клавиши [E] не ложится котику на морду (#1487, прохождение кампании на телефоне):
## станция главы под лапами — рамка вокруг клетки, а плашка над рамкой приходилась на голову.
##  * цель в клетке, где стоит котик (как станция главы под лапами), — плашка над его головой
##    и котика не задевает; тап по ней (телефон, HUD.use_key_at) — там же, где она нарисована;
##  * цель в стороне — плашка над рамкой, как была.


func run() -> void:
	player.invuln = 1.0e9
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	var hud: HUD = UI.hud
	var zoom: float = get_viewport().get_canvas_transform().get_scale().x
	var body: Rect2 = Rect2(player.global_position - Player.SIZE * 0.5, Player.SIZE)
	# Рамка цели — клетка, в которой стоит котик (рамка интерактива: клетка с запасом MARK_GROW).
	var cell: Vector2i = World.world_to_cell(player.global_position)
	var under: Rect2 = Rect2(Vector2(cell * World.TILE), Vector2(World.TILE, World.TILE)).grow(HUD.MARK_GROW / zoom)
	var plate: Rect2 = hud.mark_key_rect(under, zoom)
	var box: float = 22.0 / zoom
	var old: Rect2 = Rect2(under.get_center().x - box * 0.5, under.position.y - 6.0 / zoom - box - hud._mark_lift, box, box)
	ok("цель под лапами: прежняя плашка легла бы на котика, новая — над его головой и его не задевает",
			old.intersects(body) and not plate.intersects(body) and plate.end.y <= body.position.y + 0.01,
			"плашка %s, прежняя %s, котик %s" % [plate, old, body])
	# Тап по плашке на телефоне — там, где она нарисована.
	var mark0: Rect2 = hud._mark_world
	var key0: String = hud._mark_key
	hud._mark_world = Rect2(Vector2(cell * World.TILE), Vector2(World.TILE, World.TILE))
	hud._mark_key = "E"
	ok("тап по плашке над головой — клавиша E; по прежнему месту на морде — нет", hud.use_key_at(plate.get_center())
			and not hud.use_key_at(Vector2(old.get_center().x, body.get_center().y)))
	hud._mark_world = mark0
	hud._mark_key = key0
	# Цель в стороне: плашка — над рамкой, как была.
	var aside: Rect2 = Rect2(player.global_position + Vector2(80.0, -8.0), Vector2(16.0, 16.0))
	var was: Rect2 = Rect2(aside.get_center().x - box * 0.5, aside.position.y - 6.0 / zoom - box - hud._mark_lift, box, box)
	ok("цель в стороне — плашка над рамкой, как была", hud.mark_key_rect(aside, zoom) == was)
	finish()
