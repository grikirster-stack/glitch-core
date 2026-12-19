extends ScenarioBase
## Плашка клавиши [E] не ложится котику на морду (#1487, прохождение кампании на телефоне):
## станция главы под лапами — рамка вокруг клетки, а плашка над рамкой приходилась на голову.
## Здесь — колокольчик двора у Большого дерева: в его клетке котик стоит, как на станции.
##  * котик в клетке цели — плашка над его головой и котика не задевает; тап по ней (телефон)
##    там же, где она нарисована;
##  * цель в стороне — плашка над рамкой, как была.


func run() -> void:
	player.invuln = 1.0e9
	World.yard_skip = false
	regen_world(World.world_seed)
	await wait(0.3)
	var bell: YardBell = World.yard_bell
	ok("колокольчик двора на месте", bell != null and is_instance_valid(bell))
	if bell == null:
		finish()
		return
	player.global_position = HomeYard.bell_pos(World.beacon_cell) + Vector2(0.0, -11.0)
	player.vel = Vector2.ZERO
	var hud: HUD = UI.hud
	var marked: bool = await wait_until(func() -> bool: return hud.mark_key() == "E", 2.0)
	var zoom: float = get_viewport().get_canvas_transform().get_scale().x
	var r: Rect2 = hud._mark_world.grow(HUD.MARK_GROW / zoom)
	var plate: Rect2 = hud.mark_key_rect(r, zoom)
	var body: Rect2 = Rect2(player.global_position - Player.SIZE * 0.5, Player.SIZE)
	ok("котик в клетке цели: плашка [E] над его головой и котика не задевает", marked and r.intersects(body)
			and not plate.intersects(body) and plate.end.y <= body.position.y + 0.01,
			"плашка %s, котик %s" % [plate, body])
	ok("тап по плашке над головой — та же клавиша E", hud.use_key_at(plate.get_center()))
	# Цель в стороне: плашка — над рамкой, как была.
	var aside: Rect2 = Rect2(player.global_position + Vector2(80.0, -8.0), Vector2(16.0, 16.0))
	var box: float = 22.0 / zoom
	var was: Rect2 = Rect2(aside.get_center().x - box * 0.5, aside.position.y - 6.0 / zoom - box - hud._mark_lift, box, box)
	ok("цель в стороне — плашка над рамкой, как была", hud.mark_key_rect(aside, zoom) == was)
	finish()
