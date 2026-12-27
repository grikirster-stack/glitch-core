extends ScenarioBase
## Мимика котика в игре. Действия настоящие, время коротких реакций
## прокручиваем вручную, чтобы проверка не зависела от частоты кадров.


func run() -> void:
	clear_input()
	var look0 := player.look
	var cooldown := player.emp_cd
	var pulse_max := player.emp_max
	var calm0 := GlitchFx.calm
	GlitchFx.calm = false
	player.look = Profile.Look.with_part(look0, Profile.Look.HELMET, Avatar.CAT_HEAD0)
	var base := stand_in_corridor(2)
	var r := player.reactions
	r.reset()
	var pose := player.body_layout()
	var before := pose.duplicate(true)
	ok("герой в кошачьем облике", Avatar.is_cat(player.look) and pose.has("cat"))
	player._empulse()
	ok("импульс Q поднимает шерсть, глаза распахнуты", r.charge > 0.0 and r.mood() == r.Mood.WOW)
	# Даём отрисоваться самому Player. В общей позе даже вложенные массивы
	# (например, прямоугольники хвоста) должны остаться прежними.
	player.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	ok("импульс сохраняет общую позу котика", pose == before)
	_hit()
	ok("под звёздочками котик щурится", r.stars > 0.0 and r.mood() == r.Mood.SQUINT)
	r.tick(4.0, false)
	ok("искорки и звёздочки гаснут сами", _quiet())
	_from_host()
	_swim()
	_piano(Vector2i(World.beacon_cell.x + 5, base - 1))
	_fish()
	_rest()
	r.reset()
	player.look = look0
	player.emp_cd = cooldown
	player.emp_max = pulse_max
	GlitchFx.calm = calm0
	finish()


func _quiet() -> bool:
	var r := player.reactions
	return r.charge == 0.0 and r.stars == 0.0 and r.music == 0.0 and r.wet == 0.0 \
			and r.joy == 0.0 and r.mood() == r.Mood.NONE


func _hit() -> void:
	var hp := player.hp
	var inv := player.invuln
	var stun := player._stun
	var flash := player._hit_flash
	var shake := player._shake
	player.invuln = 0.0
	player.damage(1.0, Vector2.ZERO)
	ok("звёздочки от настоящего удара с оглушением", player.hp < hp and player._stun > 0.0)
	player.hp = hp
	player.invuln = inv
	player._stun = stun
	player._hit_flash = flash
	player._shake = shake


func _from_host() -> void:
	var r := player.reactions
	var synced := player._gift_synced
	var own := player.net_own(2, player.net_epoch, false)
	own["emp_cd"] = player.emp_max
	player.emp_cd = 0.0
	var packet := NetCodec.decode_own(NetCodec.encode_own(own))
	player.net_apply_own(packet)
	ok("хост подтвердил импульс владельцу", r.charge > 0.0)
	r.reset()
	player.net_apply_own(packet)
	ok("повтор пакета не поднимает шерсть второй раз", _quiet())
	packet["correction"] = player.global_position
	player.emp_cd = 0.0
	player.net_apply_own(packet)
	ok("перенос героя не принимаем за импульс", _quiet())
	player._gift_synced = synced


func _swim() -> void:
	var r := player.reactions
	r.tick(0.01, true)
	r.tick(0.01, false)
	ok("мельком коснулся воды и остался сухим", _quiet())
	r.tick(0.3, true)
	ok("в воде капли не летят", r.wet == 0.0)
	r.tick(0.01, false)
	ok("вынырнул, моргнул и стряхнул капли", r.wet > 0.0 and r.mood() == r.Mood.BLINK)
	r.tick(4.0, false)
	ok("шерсть высохла", _quiet())


func _piano(at: Vector2i) -> void:
	var piano := put_machine("Piano", at, 2) as MeowPiano
	if piano == null:
		return
	var r := player.reactions
	piano.beam_pass(0, 1)
	piano.beam_reset_inputs()
	piano.logic_step(1)
	ok("пианино от луча звучит само", piano.plays == 1 and _quiet())
	piano.interact(player)
	ok("котик сам взял ноту и запел", piano.plays == 2 and r.music > 0.0 and r.mood() == r.Mood.SING)
	r.tick(0.5, false)
	ok("в конце ноты улыбается", r.mood() == r.Mood.HAPPY)
	r.tick(4.0, false)
	ok("песня закончилась", _quiet())
	remove_machine(at)


func _fish() -> void:
	var wl: WaterLife = World.water_life
	if not is_instance_valid(wl):
		ok("в мире есть живность озёр", false)
		return
	for i in wl.critters.size():
		var fish: Dictionary = wl.critters[i]
		if fish.has("pond") or fish["kind"] != "fish" or float(fish["gone"]) > 0.0:
			continue
		var lake := Fishery.wild(int(fish["lake"]))
		if not Fishery.bites(lake):
			continue
		var r := player.reactions
		var pos0 := player.global_position
		var credit0 := Game.fish_in_scenario
		Game.fish_in_scenario = false
		player.global_position = fish["pos"]
		var stock := Fishery.count(lake)
		r.sing()
		wl.catch(i, player)
		ok("улов из озера сменил песню на радость", Fishery.count(lake) == stock - 1
				and r.music == 0.0 and r.joy > 0.0 and r.mood() == r.Mood.SHINE)
		r.tick(4.0, false)
		ok("радость от улова прошла", _quiet())
		wl.catch(i, player)
		ok("повторная попытка поймать ту же рыбку не даёт сердечко", _quiet())
		player.global_position = pos0
		Game.fish_in_scenario = credit0
		return
	ok("нашлась рыбка для ловли лапками", false)


func _rest() -> void:
	var r := player.reactions
	var sleeping0 := player.sleeping
	r.sing()
	player.sleeping = true
	player._react(0.01)
	ok("сон прерывает пение", player.sleeping and _quiet())
	player.sleeping = sleeping0
	r.pulse()
	r.dizzy()
	r.catch_fish()
	r.soak()
	GlitchFx.calm = true
	r.tick(0.01, false)
	ok("«Меньше глитча» сразу гасит все реакции", _quiet())
