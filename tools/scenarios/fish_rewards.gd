extends ScenarioBase
## Откат мира не возвращает уже выданные в профиль рыбки.
## Настоящий кошелёк тестового профиля, обычные обработчики игры.

func run() -> void:
	player.invuln = 1.0e9
	Game.fish_in_scenario = true
	await wait(0.15)
	var base: int = stand_in_corridor(5)
	var cell := Vector2i(World.world_to_cell(player.global_position).x + 2, base - 1)
	_pail(cell)
	_mail(cell + Vector2i(1, 0))
	_night()
	_stars()
	_team()
	_workshop(cell)
	Game.fish_in_scenario = false
	Game.shift_in_scenario = false
	Game.gifts_in_scenario = false
	Game.handmade = false
	Game.shift_reset()
	clear_input()
	finish()


func _pail(cell: Vector2i) -> void:
	var box := put_machine("Pail", cell, 0) as FishPail
	box.stamp(player)
	var cash: int = Profile.add_fish(30)
	ok("слишком большой вклад не зачисляют", not box.deposit(player, 250) and box.fish == 0)
	ok("штатный размер вклада проходит", box.deposit(player, Balance.PAIL_STEP) and box.take(Balance.PAIL_STEP))
	for i in 6:
		player._pail_put(box)
	ok("вклад списан ровно один раз", box.fish == 30 and Game.wallet() == cash - 30)
	ok("полная копилка не принимает вклад", not box.deposit(player, 1) and Game.wallet() == cash - 30)
	var snapshot: Dictionary = Save.gather()
	ok("разбор возвращает вклад", player._try_pickup(cell) and Game.wallet() == cash)
	for i in 2:
		ok("загрузка копии мира", Save.apply(snapshot.duplicate(true)))
		box = World.machines.get(cell) as FishPail
		ok("полученный вклад в копии погашен", box != null and box.fish == 0)
		player._pail_put(box)
		ok("новый вклад после отката", Game.wallet() == cash - Balance.PAIL_STEP)
		ok("вернулся только новый вклад", player._try_pickup(cell) and Game.wallet() == cash)


func _mail(cell: Vector2i) -> void:
	var pad := put_machine("Mail", cell, 0) as MailPad
	pad.stamp(player)
	var uid: int = WormPets.uid_of(player)
	var st: Dictionary = Mail.state(uid)
	st["day"] = Game.day_number
	st["cell"] = cell
	st["till"] = 12
	pad._refresh()
	var snapshot: Dictionary = Save.gather()
	var before: int = Game.wallet()
	pad.interact(player)
	pad.interact(player)
	ok("двойное нажатие выдаёт кассу один раз", Game.wallet() == before + 12)
	ok("восстановили почту", Save.apply(snapshot.duplicate(true)))
	pad = World.machines.get(cell) as MailPad
	pad._refresh()
	pad.interact(player)
	ok("старая касса пуста", Game.wallet() == before + 12 and pad.till == 0)
	Mail.state(uid)["till"] = 7
	pad._refresh()
	pad.interact(player)
	ok("новая выручка после загрузки выдана полностью", Game.wallet() == before + 19)
	# Та же касса в двух сохранениях, до и после автоматического перевода.
	Mail.state(uid)["till"] = 9
	var prior: Dictionary = Save.gather()
	var at: Vector2i = cell - Vector2i.RIGHT
	var box := put_machine("Pail", at, 0) as FishPail
	box.stamp(player)
	player._pail_put(box)
	pad._to_pail(Mail.state(uid))
	ok("в копилке вклад и выручка", box.fish == Balance.PAIL_STEP + 9 and box.mail_fish == 9)
	var after: Dictionary = Save.gather()
	ok("разбор вернул вклад и выручку", player._try_pickup(at) and Game.wallet() == before + 28)
	ok("загрузка после перевода", Save.apply(after.duplicate(true)))
	box = World.machines.get(at) as FishPail
	ok("вклад и выручка погашены", box != null and box.fish == 0 and box.mail_fish == 0)
	ok("загрузка до перевода", Save.apply(prior.duplicate(true)))
	ok("те же деньги в ящике не появятся", int(Mail.state(uid)["till"]) == 0 and Game.wallet() == before + 28)
	pad = World.machines.get(cell) as MailPad
	st = Mail.state(uid)
	st["till"] = Balance.MAIL_TILL
	st["waiting"] = 5
	st["barter_waiting"] = 3
	var full: Dictionary = Save.gather()
	pad._refresh()
	pad.interact(player)
	pad.interact(player)
	var paid: int = before + 28 + Balance.MAIL_TILL + 8
	ok("выдан полный ящик и обе отложенные выплаты", Game.wallet() == paid)
	ok("вернули копию полной почты", Save.apply(full.duplicate(true)))
	pad = World.machines.get(cell) as MailPad
	pad._refresh()
	pad.interact(player)
	st = Mail.state(uid)
	ok("откат не возвращает уже выданные излишки", Game.wallet() == paid and int(st["till"]) == 0
			and int(st["waiting"]) == 0 and int(st["barter_waiting"]) == 0)


func _night() -> void:
	Game.shift_in_scenario = true
	Game.gifts_in_scenario = true
	var before: int = Game.wallet()
	var nights: int = Game.nights_survived
	var gifts: int = player.gift_dawns
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001, true)
	ok("перемотка не считается пережитой ночью", Game.nights_survived == nights and player.gift_dawns == gifts
			and Game.wallet() == before and int(Game.day_report.get("bonus", -1)) == 0)
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	var snapshot: Dictionary = Save.gather()
	Game.advance_clock(0.001)
	ok("ночь приносит награду и честный итог", Game.nights_survived == nights + 1 and Game.wallet() == before + Game.FISH_DAWN
			and int(Game.day_report.get("bonus", -1)) == Game.FISH_DAWN)
	ok("вернулись в ночь", Save.apply(snapshot.duplicate(true)))
	Game.advance_clock(0.001)
	ok("восстановленный рассвет без второй выплаты", Game.wallet() == before + Game.FISH_DAWN
			and int(Game.day_report.get("bonus", -1)) == 0)
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)
	ok("следующая ночь снова оплачена", Game.wallet() == before + 2 * Game.FISH_DAWN)


func _stars() -> void:
	var before: int = Game.wallet()
	var scope := TelescopeView.new()
	scope._on_shooting_star()
	scope.free()
	scope = TelescopeView.new()
	scope._on_shooting_star()
	scope.free()
	ok("новое окно не даёт вторую звезду за ночь", Game.wallet() == before + 1)
	var chapter := Mission.new()
	chapter.id = "test_" + Game.fish_run
	before = Game.wallet()
	for score in [2, 2, 3, 3]:
		chapter.stars = score
		chapter._reward_stars()
		ok("оплачены только новые звёзды главы", Game.wallet() == before + score * Game.FISH_STAR)
	chapter.free()


func _team() -> void:
	player.note_team_play()
	ok("активному товарищу положена доля", player.take_team_share())
	ok("без нового участия второй доли нет", not player.take_team_share())
	player.note_team_play()
	player._team_at -= Game.cycle_seconds() + 1.0
	ok("за давнее действие не платят", not player.take_team_share())


func _workshop(cell: Vector2i) -> void:
	var before: int = Profile.read_fish()
	Game.creative = true
	var box := put_machine("Pail", cell, 0) as FishPail
	box.stamp(player)
	player._pail_put(box)
	Game.creative = false
	Game.handmade = true
	ok("бесплатные рыбки остались на карте", player._try_pickup(cell) and Game.wallet() == Balance.PAIL_STEP
			and Profile.read_fish() == before)
	Game.fish_local(7)
	ok("карта ведёт свой кошелёк", Game.wallet() == Balance.PAIL_STEP + 7 and Profile.read_fish() == before)
	# Гость сети на карте из мастерской (#1532): хост говорит это в приветствии — рыбки, которые хост
	# выдаёт гостю, идут в кошелёк карты; без пометки — в общий, как в обычном мире.
	Game.handmade = false
	Game.apply_welcome({"handmade": true})
	var shared0: int = Profile.read_fish()
	var map0: int = Game.wallet()
	Game.fish_local(4)
	var guest_map: bool = Game.handmade and Profile.read_fish() == shared0 and Game.wallet() == map0 + 4
	Game.apply_welcome({})
	Game.fish_local(2)
	ok("гость на карте из мастерской: рыбки — в кошелёк карты, общий не тронут; в обычном мире — в общий",
			guest_map and not Game.handmade and Profile.read_fish() == shared0 + 2,
			"общий %d → %d" % [shared0, Profile.read_fish()])
