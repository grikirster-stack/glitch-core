extends "res://tools/scenarios/campaign_common.gd"
## Ангар главы 3 «Последнее место в трюме» (#1497): «Ты у ангара!» и «Загрузи ящики в котолёт»,
## а у площадки были голый камень и сундук — котолёт появлялся только после погрузки.
##  * ангар (рисунок за клетками мира) есть в главе 3 и молчит в главе 1;
##  * он на расчищенной площадке — внутри воздух, не скала; в нём станции разгрузки, набора
##    и погрузки, низ — пол площадки;
##  * пока котолёт грузят, он стоит в ангаре (рисунок, войти нельзя) и влезает под крышу;
##  * «Загрузи ящики в котолёт» сделано — на этом месте настоящий котолёт, рисунок погас.

var m


func run() -> void:
	await get_tree().process_frame
	m = start_chapter("postcard")
	var other = m.marker.get("backdrop") if m != null else null
	ok("в главе 1 ангара нет", other != null and other.has_method("hangar_active") and not other.hangar_active())
	m = start_chapter("post_cargo")
	var bd = m.marker.get("backdrop") if m != null else null
	var has: bool = bd != null and bd.has_method("hangar_active") and bd.hangar_active()
	ok("у главы 3 есть ангар — рисунок за клетками мира", has and not bd.z_as_relative and bd.z_index < 0)
	if not has:
		finish()
		return
	await get_tree().process_frame
	var hall: Rect2 = bd.hangar_rect()
	var pad: Vector2i = m.positions["hull"]
	print("  [ангар] %s, площадка %s, разгрузка %s, набор %s" % [str(hall), str(pad), str(m.positions["unload"]), str(m.positions["kit"])])
	var stations_in: bool = true
	for key in ["unload", "kit", "hull"]:
		stations_in = stations_in and hall.has_point(m.pos(key))
	ok("в ангаре станции разгрузки, набора и погрузки, низ ангара — пол площадки",
			stations_in and absf(hall.end.y - float((pad.y + 1) * World.TILE)) < 0.5, str(hall))
	var air: bool = true
	var x0: int = int(hall.position.x) / World.TILE
	var x1: int = int(hall.end.x - 1.0) / World.TILE
	var y0: int = int(hall.position.y) / World.TILE
	for y in range(y0, pad.y + 1):
		for x in range(x0, x1 + 1):
			if World.is_solid_cell(Vector2i(x, y)):
				air = false
	ok("ангар на расчищенной площадке: внутри воздух, а не скала", air, "клетки %d…%d × %d…%d" % [x0, x1, y0, pad.y])
	var foot: Vector2 = bd.hangar_ship_foot()
	var eave_y: float = bd.hangar_eave_y()
	ok("пока котолёт грузят, он стоит в ангаре и влезает под крышу",
			bd.hangar_ship() and absf(foot.x - m.pos("hull").x) < 1.0 and absf(foot.y - hall.end.y) < 0.5
			and foot.y - float(Rocket.H_TILES) * Rocket.C - 12.0 > eave_y,
			"низ котолёта %s, балка крыши на %.0f" % [str(foot), eave_y])
	m.found["hull"] = true
	m._effect("hull")
	ok("котолёт загружен — на его месте настоящий котолёт, рисунок погас",
			Game.voyage.rocket_cell == pad and float(Game.voyage.rocket_build) >= 1.0 and not bd.hangar_ship(),
			"котолёт %s" % str(Game.voyage.rocket_cell))
	Game.voyage.reset()
	finish()
