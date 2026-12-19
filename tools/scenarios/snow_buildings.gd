extends "res://tools/scenarios/campaign_common.gd"
## Здания главы 5 «Трое на перевале» (#1495): почта Снега и маяк — рисунок за клетками мира.
##  * слой есть в главе 5 и молчит в других главах; он за клетками (z < 0), ходить не мешает;
##  * почта у печки, правее ракеты, пол — пол станции; три окна в стене над головой котика;
##    пока печка холодная — окна тёмные и дыма нет, разожгли — светятся;
##  * башня маяка — от площадки станции до земли под ней (за клетками: ступени её лестницы
##    перед ней); фонарь над площадкой, котик у станции стоит в нём; починили маяк — лампа
##    горит и метёт лучом.

var m


func run() -> void:
	await get_tree().process_frame
	m = start_chapter("postcard")
	var other = m.marker.get("backdrop") if m != null else null
	ok("в главе 1 зданий Снега нет", other != null and not other.active())
	_start_snow()
	var bd = m.marker.get("backdrop")
	ok("у главы 5 есть слой зданий за клетками мира", bd != null and bd.active() and not bd.z_as_relative and bd.z_index < 0,
			"слой %s" % str(bd))
	if bd == null or not bd.active():
		finish()
		return
	await get_tree().process_frame
	_post(bd)
	_tower(bd)
	finish()


func _post(bd) -> void:
	var post: Rect2 = bd.post_rect()
	var stove: Vector2i = m.positions["stove"]
	var rocket: Vector2i = Game.voyage.rocket_cell
	var floor_y: float = float((stove.y + 1) * World.TILE)
	print("  [здания] почта %s, ракета %s, печка %s, дом %s" % [str(post), str(rocket), str(stove), str(m.positions["home"])])
	ok("почта у печки, правее ракеты, пол — пол станции печки",
			post.has_point(m.pos("stove")) and post.position.x >= float((rocket.x + 2) * World.TILE)
			and absf(post.end.y - floor_y) < 0.5 and post.size.x >= 8.0 * World.TILE,
			"почта %s, ракета %s" % [str(post), str(rocket)])
	var wins: Array = bd.windows()
	var inside: bool = wins.size() == 3
	for w in wins:
		var r: Rect2 = w
		inside = inside and post.encloses(r) and r.end.y <= floor_y - Player.SIZE.y
	ok("три окна в стене почты, над головой котика", inside, str(wins))
	ok("печка холодная — окна тёмные, дыма нет", not bd.post_lit())
	m.found["stove"] = true
	ok("печку разожгли — окна светятся, из труб дым", bd.post_lit())


func _tower(bd) -> void:
	var b: Vector2i = m.positions["beacon"]
	# Лестница маяка растёт, когда станция открылась (#1468): здесь — сразу.
	m._stairs(b, m._toward_start(b))
	var tower: Rect2 = bd.tower_rect()
	var base: Vector2i = World.world_to_cell(Vector2(tower.get_center().x, tower.end.y - 1.0))
	ok("башня маяка — от настила площадки до земли под ней",
			absf(tower.position.y - float((b.y + 2) * World.TILE)) < 0.5 and World.is_solid_cell(base)
			and tower.size.y >= 2.0 * World.TILE, "башня %s, низ в клетке %s" % [str(tower), str(base)])
	var room: Rect2 = bd.lantern_rect()
	ok("фонарь над площадкой маяка, котик у станции стоит в нём",
			room.has_point(m.pos("beacon")) and room.size.y >= Player.SIZE.y + 8.0, str(room))
	ok("маяк не починен — лампа не горит, луча нет", not bd.beacon_lit())
	m.found["beacon"] = true
	ok("маяк починили — лампа горит и метёт лучом", bd.beacon_lit())


func _start_snow() -> void:
	m = start_chapter("post_snow")
	end_chapter()
	World.biome = Biomes.SNOW
	World.generate(Biomes.world_seed(Campaign.SEED, Biomes.SNOW))
	Game.voyage.reset()
	m = Campaign.start(scene, "post_snow")
	mission = m
	m.evaluate()
