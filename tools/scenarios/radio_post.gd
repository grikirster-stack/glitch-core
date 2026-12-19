extends "res://tools/scenarios/campaign_common.gd"
## Почта, мастерская и приёмник главы 2 «Сигнал на почту» (#1510): «вывеска почты» была
## дощатым двориком в небе на лесенке, а мастерская и приёмник — голыми двориками без стен.
## Рисунок за клетками мира:
##  * есть в главе 2 и молчит в главе 3;
##  * дом почты — под двориком вывески, по его ширине, от пола дворика до земли в каждом столбце;
##  * у мастерской и приёмника за двориком стена во весь его воздух, котик у станции на её фоне.

var m


func run() -> void:
	await get_tree().process_frame
	m = start_chapter("post_cargo")
	var other = m.marker.get("backdrop") if m != null else null
	ok("в главе 3 почты и мастерской нет", other != null and other.has_method("radio_active") and not other.radio_active())
	m = start_chapter("post_radio")
	var bd = m.marker.get("backdrop") if m != null else null
	var has: bool = bd != null and bd.has_method("radio_active") and bd.radio_active()
	ok("у главы 2 есть почта, мастерская и приёмник — рисунок за клетками мира", has and not bd.z_as_relative and bd.z_index < 0)
	if not has:
		finish()
		return
	await get_tree().process_frame
	var eaves: Vector2i = m.positions["eaves"]
	var post: Rect2 = bd.post_office_rect()
	var left: float = float((eaves.x - bd.YARD_LEFT) * World.TILE)
	var width: float = float(bd.YARD_CELLS * World.TILE)
	print("  [почта] %s, дворик вывески %s" % [str(post), str(eaves)])
	ok("почта по ширине дворика вывески и начинается под его полом",
			is_equal_approx(post.position.x, left) and is_equal_approx(post.size.x, width)
			and is_equal_approx(post.position.y, float((eaves.y + 2) * World.TILE)),
			"почта %s, дворик с %.0f шириной %.0f" % [str(post), left, width])
	var bottom: int = World.world_to_cell(Vector2(post.position.x, post.end.y - 1.0)).y
	var floating: Array = []
	for x in range(eaves.x - bd.YARD_LEFT, eaves.x - bd.YARD_LEFT + bd.YARD_CELLS):
		var grounded: bool = false
		for y in range(eaves.y + 2, bottom + 1):
			if World.is_solid_cell(Vector2i(x, y)):
				grounded = true
				break
		if not grounded:
			floating.append(x)
	ok("почта стоит на земле: в каждом столбце под двориком доходит до твёрдой клетки",
			floating.is_empty() and post.size.y > float(World.TILE), "висит над столбцами %s" % str(floating))
	var door_y: float = bd.post_door_y()
	ok("дверь почты — на земле, внутри дома", door_y > post.position.y + 30.0 and door_y <= post.end.y - float(World.TILE),
			"дверь на %.0f, дом %s" % [door_y, str(post)])
	for key in ["workshop", "receive"]:
		var c: Vector2i = m.positions[key]
		var wall: Rect2 = bd.yard_wall_rect(key)
		var solid: Array = []
		for x in range(c.x - bd.YARD_LEFT, c.x - bd.YARD_LEFT + bd.YARD_CELLS):
			for y in range(c.y + 1 - bd.YARD_ROWS, c.y + 1):
				if World.is_solid_cell(Vector2i(x, y)):
					solid.append(Vector2i(x, y))
		ok("стена %s — во весь воздух дворика, котик у станции на её фоне" % key,
				solid.is_empty() and wall.has_point(m.pos(key))
				and is_equal_approx(wall.size.x, width) and is_equal_approx(wall.end.y, float((c.y + 1) * World.TILE)),
				"стена %s, твёрдые клетки %s" % [str(wall), str(solid)])
	finish()
