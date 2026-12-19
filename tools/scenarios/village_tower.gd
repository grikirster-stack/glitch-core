extends "res://tools/scenarios/campaign_common.gd"
## Вышка и ива главы 1 «Огонёк на скатерти» (#1506): «Посмотри с вышки» — а была висящая
## площадка на лесенке; «под веткой ивы» — ивы не было. Рисунок за клетками мира:
##  * есть в главе 1 и молчит в главе 3;
##  * ноги вышки — от настила площадки станции до земли, крыша — над площадкой, котик под ней;
##  * ветки ивы свисают над станцией заводи и кончаются над головой котика.

var m


func run() -> void:
	await get_tree().process_frame
	m = start_chapter("post_cargo")
	var other = m.marker.get("backdrop") if m != null else null
	ok("в главе 3 вышки и ивы нет", other != null and other.has_method("village_active") and not other.village_active())
	m = start_chapter("postcard")
	var bd = m.marker.get("backdrop") if m != null else null
	var has: bool = bd != null and bd.has_method("village_active") and bd.village_active()
	ok("у главы 1 есть вышка и ива — рисунок за клетками мира", has and not bd.z_as_relative and bd.z_index < 0)
	if not has:
		finish()
		return
	await get_tree().process_frame
	var roof: Vector2i = m.positions["roof"]
	var tower: Rect2 = bd.watchtower_rect()
	var floor_y: float = float((roof.y + 1) * World.TILE)
	var base: Vector2i = World.world_to_cell(Vector2(tower.get_center().x, tower.end.y - 1.0))
	print("  [вышка] %s, площадка %s, низ в клетке %s" % [str(tower), str(roof), str(base)])
	ok("ноги вышки — от настила площадки до земли", World.is_solid_cell(base) and tower.end.y > floor_y + float(World.TILE),
			"вышка %s, низ %s" % [str(tower), str(base)])
	ok("крыша вышки над площадкой: котик у станции стоит под ней",
			tower.has_point(m.pos("roof")) and bd.watch_eave_y() < floor_y - Player.SIZE.y - 8.0,
			"крыша на %.0f, пол на %.0f" % [bd.watch_eave_y(), floor_y])
	var creek: Vector2i = m.positions["creek"]
	var crown: Rect2 = bd.willow_rect()
	var foot_y: float = float((creek.y + 1) * World.TILE)
	ok("ветки ивы над станцией заводи и кончаются над головой котика",
			crown.position.x <= m.pos("creek").x and crown.end.x >= m.pos("creek").x and crown.end.y + 2.0 <= foot_y - Player.SIZE.y,
			"крона %s, пол на %.0f" % [str(crown), foot_y])
	finish()
