extends "res://tools/scenarios/campaign_common.gd"
## Глава 4 до конца на настоящих кадрах (#1463): котик в кабине жмёт красную кнопку — отсчёт
## 10 с, полёт, смена мира на SWAP_AT, посадка в Снегу. first_flight зовёт Voyage._host_process
## напрямую и путь «кадр за кадром» не видел: харнесс с --step застрял на экране со звёздами,
## а мы не знали, игра это или харнесс. Этот сценарий — игра.
var m


func _tap(key: String, buttons: String = "0") -> void:
	player.global_position = m.action_point(key)
	m.open_station(key)
	for digit in buttons:
		m.operate(player,key,int(digit),m.station_version(key),m.stage)
	m.close_station()


func run() -> void:
	await get_tree().process_frame
	m = start_chapter("post_launch")
	m.evaluate()
	_tap("shield","012")
	_tap("west")
	_tap("east")
	var v = Game.voyage
	World.set_tile(v.rocket_cell.x-4,v.rocket_cell.y,IDs.T.STEEL_WALL)
	m.on_tick(0)
	_tap("trial")
	if is_instance_valid(m.trial_enemy): m.trial_enemy.queue_free()
	m.on_tick(0)
	m.evaluate()
	for color in [Beams.R,Beams.G,Beams.B,Beams.R|Beams.G,Beams.R|Beams.B,Beams.G|Beams.B]: Game.core_feed(color)
	m.evaluate()
	v._tick_fuel(0)
	v._tick_fuel(1)
	v._tick_fuel(90)
	m.evaluate()
	player.global_position = World.cell_to_world(v.rocket_cell)
	player._enter_house(v.rocket)
	ok("котик в кабине, бак полон", player.house != null and v.fuel >= 1.0 and m.stage == 3)
	ok("красная кнопка запускает отсчёт", v.request_launch(player) == "" and v.countdown > 0.0)
	var t := 0.0
	var flew := false
	var swapped_at := -1.0
	while t < 30.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		flew = flew or v.flight >= 0.0
		if swapped_at < 0.0 and World.biome == Biomes.SNOW: swapped_at = t
		if flew and v.flight < 0.0 and World.biome == Biomes.SNOW: break
	ok("полёт на настоящих кадрах: отсчёт, смена мира, посадка в Снегу",
			flew and World.biome == Biomes.SNOW and v.flight < 0.0, "мир сменился на %.1f с, всего %.1f с" % [swapped_at, t])
	m.evaluate()
	ok("после посадки глава пройдена", m.result == Mission.Result.WON, str(m.result))
	finish()
