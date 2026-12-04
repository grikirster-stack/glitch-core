extends "res://tools/mp/scenarios/mp_coop_base.gd"
const WAIT := 18.0


func _init() -> void:
	auto_launch = false


func run_host() -> void:
	Net.session["mission"] = "postcard"
	var m = Campaign.start(scene,"postcard")
	for key in ["table","shutter"]:
		player.global_position = m.pos(key)
		m.operate(player,key,0,m.station_version(key),m.stage)
	World.spawn_point = m.pos("puddle")-Vector2(0,8)
	launch([0])
	ok("проводник подключился к начатой главе",await wait_players(2,45))
	UI.toggle_journal()
	await barrier("journal")
	ok("общий ритм набран с устройства клиента",await wait_until(func(): return m.stage==1,WAIT))
	ok("журнал хоста обновился после действия товарища", m.desk.body.text.begins_with("Сейчас — Найди огонёк: вышка или заводь"), m.desk.body.text)
	m.close_station()
	await barrier("signal")
	# Победа главы у хоста — она же у клиента (общая часть любой главы по сети).
	m.win()
	ok("хост: глава пройдена", m.result == Mission.Result.WON and Game.state == Game.State.WON)
	await barrier("won")
	finish()


func run_client(_i: int) -> void:
	ok("клиент: id главы в приветствии хоста", String(Net.session.get("mission", "")) == "postcard",
			str(Net.session.get("mission", "")))
	ok("на входе получены уже найденные улики",await wait_until(func(): return Game.first_flight() and Game.mission.found.has("shutter"),WAIT))
	var m = Game.mission
	ok("клиент: глава — марионетка, сохранение закрыто", bool(m.puppet) and Save.save_blocker() != "")
	UI.toggle_journal()
	ok("в журнале подключившегося игрока сразу указана лужа", m.desk.body.text.begins_with("Сейчас — Зарисуй вспышки в луже"), m.desk.body.text)
	m.close_station()
	await barrier("journal")
	var t := player.interact_target()
	ok("E у отражения открывает станцию новичку",t.get("key")=="puddle",str(t.get("kind")))
	hold(KEY_E)
	var opened: bool = await wait_until(func(): return m.opened == "puddle",WAIT)
	release(KEY_E)
	ok("клавиша E открыла пульт отражения",opened)
	for button in [0,0,1,3]:
		var before: int = m.station_version("puddle")
		m.press(button)
		if not await wait_until(func(): return m.station_version("puddle")>before,WAIT):
			ok("подтверждение нажатия клиенту",false)
			break
	ok("новая задача пришла обоим; окошко закрылось",m.stage==1 and m.opened=="")
	await barrier("signal")
	ok("клиент: победа вместе с хостом", await wait_until(func() -> bool:
		return Game.state == Game.State.WON and m.result == Mission.Result.WON, WAIT))
	var es = scene.get("end_screen")
	ok("клиент: экран итога главы", es != null and es.visible, String(es.title) if es != null else "")
	ok("клиент: глава отмечена в его профиле", Profile.load_or_create().campaign_done.has("postcard"))
	await barrier("won")
	finish()
