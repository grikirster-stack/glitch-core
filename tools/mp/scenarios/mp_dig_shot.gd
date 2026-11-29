extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_dig_shot (ручной, окна за экраном): кадры подкопа у хоста и у клиента.
##
## Отзыв: «у игрока, который подключился по сети, в некоторых местах, где прокоп под
## землю, фоном нарисована земля». Хост копает ход A до входа клиента (придёт снимком) и
## ход B после входа (придёт дельтами TILES). Оба героя встают в каждый ход, кадры —
## .work/mp_dig_host_a.png, mp_dig_client_a.png, …_b.png: фон хода должен совпадать.
##   godot --windowed --position -10000,-10000 --resolution 1280x720 --audio-driver Dummy \
##     --path . -- --mp-scenario=mp_dig_shot --seed=31337

const OUT: String = "res://.work/"


func _tunnel(x0: int, y0: int, w: int, h: int) -> void:
	for x in range(x0, x0 + w):
		for y in range(y0, y0 + h):
			World.set_tile(x, y, IDs.T.AIR)


## Шахта с поверхности и штрек вбок. Вернуть [x, верх шахты].
func _dig_at(x: int) -> Array:
	var top: int = int(World.surface[x])
	_tunnel(x, top, 3, 10)
	_tunnel(x, top + 7, 16, 3)
	return [x, top]


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img: Image = scene.get_viewport().get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(OUT + name + ".png")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	print("кадр: %s (%d)" % [path, img.save_png(path)])


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	Game.time_of_day = 0.3
	var sx: int = clampi(World.world_to_cell(World.spawn_point).x + 24, 30, World.W - 80)
	share_put("a", _dig_at(sx))
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 15.0))
	await barrier("in")
	share_put("b", _dig_at(sx + 30))
	await wait(1.0)
	await barrier("dug")
	var p0: Player = hero_of(0)
	for key in ["a", "b"]:
		var c = share_get(key)
		var pos: Vector2 = World.cell_to_world(Vector2i(int(c[0]) + 8, int(c[1]) + 8))
		if p0 != null:
			await teleport_proxy(p0, pos)
		player.global_position = pos + Vector2(24.0, 0.0)
		player.vel = Vector2.ZERO
		await wait(1.2)
		await barrier("at_" + key)
		await _shot("mp_dig_host_" + key)
		await barrier("shot_" + key)
	await barrier("done")
	share_clear(["a", "b"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("dug")
	for key in ["a", "b"]:
		await barrier("at_" + key)
		await wait(0.6)
		await _shot("mp_dig_client%d_%s" % [i, key])
		await barrier("shot_" + key)
	await barrier("done")
	finish()
