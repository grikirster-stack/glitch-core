extends ScenarioBase
## Ловушка срывает налёт до рассвета (#1516, ADR-034 «Двор без хозяина»). Раньше заряд у копилки
## со схемой «Охрана двора» ничего не защищал: волна отбрасывала налётчика, он возвращался и
## уносил рыбки, а заряд был потрачен. Правила хоста без запуска клиентов:
##  * настоящий динамит у копилки взорвался во время налёта — налёт сорван, рыбки на месте, вражды
##    нет; налётчику строка «Ловушка!…», до рассвета этот двор для него закрыт: ни адреса, ни налёта;
##  * другой налётчик тот же двор тронуть может: ловушка спугнула только того, кого накрыла волна;
##  * в книге двора — кого и когда спугнула ловушка; хозяину строка в журнале и, когда вернётся, в
##    ленте, один раз; отметку «сказать» клиенту не шлём;
##  * ловушки ночи — в файле мира: после загрузки двор для спугнутого по-прежнему закрыт; рассвет
##    снимает запрет;
##  * волна накрыла у копилки до налёта — двор закрыт, даже когда волна давно улеглась: переждать
##    ловушку нельзя; летящую птичку волна не подбрасывает, но налёт срывает так же;
##  * спугнуть ловушку нельзя: датчик «ЧУЖОЙ» хозяйки видел налётчика, пока горел фитиль от луча, —
##    двор закрыт до рассвета, даже если он отбежал и волна его не достала; кого датчик не видел,
##    тому двор открыт;
##  * фитиль от луча чужой лапой не потушить — только хозяйка заряда и её друг хозяйства; фитиль,
##    зажжённый лапой, тушит кто угодно;
##  * на выделенном сервере свои постройки у чужой копилки (они глушили бы заряд хозяйки)
##    закрывают двор до рассвета — и по кнопке «Налёт», и сами, пока налётчик стоит рядом; мерка — по
##    бомбе, как она взрывается на сервере: постройка в 20 клетках закрывает, в 23 — нет;
##  * без волны налёт идёт, как шёл: три рыбки и вражда;
##  * строки влезают в ленту и в журнал телефона при 150 % на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const HOME := 7301
const RIVAL := 7302
const THIRD := 7303
const HIDDEN := Vector2i(-1, -1)
const TRAP_NOTE := "Ловушка! Взрывная волна сорвала налёт. До рассвета этот двор для тебя закрыт."
const WAVE_NOTE := "Ловушка! Тебя накрыла взрывная волна у чужой копилки. До рассвета этот двор для тебя закрыт."
const SEEN_NOTE := "Ловушка! Тебя заметил датчик у чужой копилки, и заряд сработал. До рассвета этот двор для тебя закрыт."
const CAMP_NOTE := "Свои постройки у чужой копилки мешают её защите. До рассвета этот двор для тебя закрыт."
const SNUFF_DENIED := "Этот фитиль зажёг луч хозяина: потушить его может только хозяин."
const TRAP_DENIED := "Ловушка тебя спугнула: к этому двору до рассвета не подойти."
const TRAP_NEWS := "Пока тебя не было — ловушка сработала · %s · налёт сорван."
const TRAP_ROW := "Ловушка сработала · день %d · %s · налёт сорван."
const DEFENSE_ROW := "Защитит и ловушка — схема «Охрана двора» в тетради схем: волна срывает налёт до рассвета."


class Guest:
	extends Node2D
	var net_uid: int
	var nick: String
	var dead := false
	var server_ghost := false
	var net_role := 0
	var told: Array = []

	func _init(uid: int, label: String) -> void:
		net_uid = uid
		nick = label

	func tell(message: String, _color: Color) -> void:
		told.append(message)


func run() -> void:
	var initial_role: int = Net.role
	var initial_uid: int = player.net_uid
	var initial_players: Array = Game.players
	var initial_day: int = Game.day_number
	var initial_time: float = Game.time_of_day
	var owner := Guest.new(RIVAL, "Аня")
	var third := Guest.new(THIRD, "Вера")
	player.invuln = 1.0e9
	Net.role = Net.Role.HOST
	Game.players = [player, owner, third]
	player.net_uid = HOME
	var joined: bool = Game.fair.command(player, Fair.Act.JOIN)["ok"] and Game.fair.command(owner, Fair.Act.JOIN)["ok"] \
			and Game.fair.command(third, Fair.Act.JOIN)["ok"]
	ok("три двора записались на ярмарку", joined)
	if joined:
		_check_trap(owner, third)
	Net.role = initial_role
	player.net_uid = initial_uid
	player.flying = false
	player.blast_soft = 0.0
	player.invuln = 0.0
	Game.players = initial_players
	Game.day_number = initial_day
	Game.time_of_day = initial_time
	Game.fair = Fair.new()
	owner.free()
	third.free()
	finish()


func _check_trap(owner: Guest, third: Guest) -> void:
	# Площадка в небе там, где взрывать можно: у лагеря и домов котиков заряд не загорится.
	var base := Vector2i(30, 12)
	while base.x < World.W - 30 and Blast.refusal_pack(base, Balance.DYNAMITE_RADIUS, RIVAL) != "":
		base.x += 8
	clear_cells(base + Vector2i(-6, -4), base + Vector2i(8, 1))
	for x in range(base.x - 6, base.x + 9):
		World.set_tile(x, base.y + 1, IDs.T.PLANKS)
	var bank: FishPail = _pail(base, RIVAL)
	var dest: FishPail = _pail(base + Vector2i.LEFT, HOME)
	var third_dest: FishPail = _pail(base + Vector2i(-2, 0), THIRD)
	player.global_position = bank.global_position
	third.global_position = bank.global_position
	var id: int = Game.fair.view(owner)["id"]
	for hero in [player, owner, third]:
		Game.fair.command(hero, Fair.Act.RAID_MODE, 1)
	_dawn()
	Game.fair.disconnect_hero(owner)
	Game.players.erase(owner)
	bank.put(9)
	var charge: Dynamite = put_machine("Dynamite", base + Vector2i(2, 0), 0) as Dynamite
	charge.placed_by = RIVAL
	ok("заряд хозяйки у её копилки: взрывать можно, налёт на двор доступен", Blast.refusal_pack(charge.cell, charge.radius(), RIVAL) == ""
			and _address(id) == bank.cell, Blast.refusal_pack(charge.cell, charge.radius(), RIVAL))

	UI.hud.clear_notes()
	ok("налёт начался", _raid(player, id))
	Game.fair.tick(2.0)
	ok("хозяйкин заряд загорелся", charge.ignite(RIVAL) == "" and charge.lit())
	charge.explode()
	Game.fair.tick(0.1)
	ok("динамит взорвался во время налёта: копилка цела, героя накрыла волна", World.machines.get(bank.cell) == bank
			and not World.machines.has(base + Vector2i(2, 0)) and player.blast_soft > 0.0)
	ok("налёт сорван: рыбки на месте, вражды нет", bank.fish == 9 and dest.fish == 0
			and Game.fair.view(player)["phase"] == Fair.Phase.FREE and Game.fair._raiding.is_empty())
	ok("налётчику — строка о ловушке", note_has("Ловушка! Взрывная волна сорвала налёт."), str(note_texts()))
	var refused: Dictionary = Game.fair.command(player, Fair.Act.RAID, id)
	ok("до рассвета двор для него закрыт: ни адреса копилки, ни налёта", _address(id) == HIDDEN and not refused["ok"]
			and Tr.shown(String(refused["text"])) == Tr.s(TRAP_DENIED), Tr.shown(String(refused["text"])))
	player.blast_soft = 0.0
	ok("и когда волна уже улеглась — тоже", not _raid(player, id) and bank.fish == 9)
	ok("другого налётчика ловушка не спугнула: ему двор открыт", _raid(third, id))
	Game.fair._cancel_raids(Game.fair.view(third)["id"])

	var book: Dictionary = Game.fair._yards[id]
	var raider: String = String(player.nick).left(16)
	var own_view: Dictionary = Game.fair.view(owner)
	ok("в книге двора — кого и когда спугнула ловушка; отметку «сказать» клиенту не шлём", book.get("trapped") == raider
			and book.get("trap_day") == Game.day_number and book.get("trap_news") == true and not own_view.has("trap_news")
			and own_view.get("trapped") == raider and owner.told.is_empty(), str(own_view.get("trapped")))
	_check_journal(own_view, raider)

	var game: Dictionary = Save.decode(Save.encode({"game": {"network_fair": Game.fair.save_state()}}))["game"]
	Game.fair.restore(game["network_fair"])
	ok("ловушки ночи — в файле мира: после загрузки двор для спугнутого закрыт", _address(id) == HIDDEN
			and not _raid(player, id) and Game.fair._yards[id].get("trap_news") == true)
	Game.players.append(owner)
	Game.fair.reconnect(owner)
	Game.fair.reconnect(owner)
	ok("вернувшейся хозяйке — строка о ловушке, один раз", owner.told.size() == 1
			and Tr.shown(String(owner.told[0])) == Tr.s(TRAP_NEWS) % raider, str(owner.told))
	Game.fair.disconnect_hero(owner)
	Game.players.erase(owner)

	_dawn()
	ok("рассвет снимает запрет: новой ночью двор снова открыт", _address(id) == bank.cell)
	UI.hud.clear_notes()
	Game.fair.tick(0.1)
	Blast.wave(bank.cell + Vector2i(2, 0), Balance.DYNAMITE_RADIUS, false)
	Game.fair.tick(0.1)
	ok("волна накрыла у копилки до налёта — двор закрыт, налётчику строка", player.blast_soft > 0.0 and not _raid(player, id)
			and note_has("Ловушка! Тебя накрыла взрывная волна у чужой копилки.") and _address(id) == HIDDEN and bank.fish == 9,
			str(note_texts()))
	player.blast_soft = 0.0
	Game.fair.tick(7.0)
	ok("переждать ловушку нельзя: волна давно улеглась, а двор закрыт до рассвета", not _raid(player, id) and _address(id) == HIDDEN
			and Game.fair._yards[id].get("trapped") == String(player.nick).left(16))

	_dawn()
	player.blast_soft = 0.0
	player.flying = true
	UI.hud.clear_notes()
	ok("птичка начала налёт", _raid(player, id))
	Game.fair.tick(0.1)
	Blast.wave(bank.cell + Vector2i(2, 0), Balance.DYNAMITE_RADIUS, false)
	Game.fair.tick(0.1)
	ok("летящую птичку волна не подбрасывает, но налёт срывает так же", note_has("Ловушка! Взрывная волна сорвала налёт.")
			and _address(id) == HIDDEN and bank.fish == 9 and Game.fair._raiding.is_empty())
	player.flying = false

	_dawn()
	player.blast_soft = 0.0
	_check_scare(id, bank, base, third)

	_dawn()
	player.blast_soft = 0.0
	ok("без волны налёт идёт, как шёл", _raid(player, id))
	Game.fair.tick(Fair.RAID_SECONDS + 0.1)
	ok("три рыбки в своей копилке, вражда началась", bank.fish == 6 and dest.fish == 3 and third_dest.fish == 0
			and Game.fair.view(player)["phase"] == Fair.Phase.READY)
	_check_fuse(base)
	_check_camp(id, bank, base)

	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [Tr.shown(Tr.word(TRAP_NOTE)), Tr.shown(Tr.word(WAVE_NOTE)), Tr.shown(Tr.word(SEEN_NOTE)), Tr.shown(Tr.word(CAMP_NOTE)),
				Tr.shown(Tr.word(SNUFF_DENIED)), Tr.shown(Tr.word(TRAP_DENIED)), Tr.shown(Tr.pack(TRAP_NEWS, ["Мурзик-Барсик123"]))]:
			if not fits_feed(line) or (lang != "ru" and has_cyrillic(line.replace("Мурзик-Барсик123", ""))):
				wide.append("%s: %s" % [lang, line])
	Tr.set_language(language, false)
	ok("строки ловушки влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))


## Ловушку не спугнуть (поправка к ловушке, #1516). Датчик «ЧУЖОЙ» видит на 8 клеток, фитиль горит
## 3 с, а волна динамита достаёт на 5,6 клетки от заряда: налётчик слышал шипение и отбегал, заряд
## взрывался впустую, двор оставался открыт. Теперь кого датчик хозяйки видел, пока горел фитиль
## от луча, тому двор закрыт до рассвета — достала его волна или нет.
func _check_scare(id: int, bank: FishPail, base: Vector2i, third: Guest) -> void:
	# Схема «Охрана двора» из тетради схем, как в тетради: огонёк (ночью — на угле) светит вправо
	# в датчик «ЧУЖОЙ», за датчиком на луче — заряд. Луч огонька тонкий («только логика»): фитиль
	# он поджигает, как и луч горелки.
	var far: Vector2 = bank.global_position + Vector2(40.0 * World.TILE, 0.0)
	player.global_position = far
	third.global_position = far
	var burner: Ember = put_machine("Ember", base + Vector2i(2, 0), 0) as Ember
	burner.add_coal(1)
	var sensor: BeamSensor = put_machine("Sensor", base + Vector2i(4, 0), BeamSensor.MODE_STRANGER) as BeamSensor
	sensor.placed_by = RIVAL
	var charge: Dynamite = put_machine("Dynamite", base + Vector2i(6, 0), 0) as Dynamite
	charge.placed_by = RIVAL
	var charge_cell: Vector2i = charge.cell
	_scheme_step(burner, sensor, charge)
	ok("чужих рядом нет: датчик луч не пускает, заряд тихий", burner != null and not sensor.on and not charge.lit())
	# Налётчик подошёл со стороны огонька на край круга датчика: до заряда — девять клеток.
	player.global_position = sensor.global_position + Vector2(-(Balance.SENSOR_RANGE - 1.0) * World.TILE, 0.0)
	_scheme_step(burner, sensor, charge)
	ok("датчик «ЧУЖОЙ» хозяйки заметил налётчика, тонкий луч огонька на угле зажёг фитиль", burner.lit() and not burner.sunny and sensor.on and charge.lit() and charge.by_beam,
			"датчик %s, фитиль %s, от луча %s" % [str(sensor.on), str(charge.lit()), str(charge.by_beam)])
	# Услышал шипение и отбежал.
	player.global_position = far
	UI.hud.clear_notes()
	charge.explode()
	Game.fair.tick(0.1)
	ok("отбежал — заряд взорвался, волна его не достала", not World.machines.has(charge_cell) and player.blast_soft == 0.0)
	player.global_position = bank.global_position
	var book: Dictionary = Game.fair._yards[id]
	ok("спугнуть ловушку нельзя: датчик его видел — двор закрыт до рассвета, налётчику строка", not _raid(player, id)
			and note_has("Ловушка! Тебя заметил датчик у чужой копилки") and _address(id) == HIDDEN
			and book.get("trap_day") == Game.day_number and bank.fish == 9, str(note_texts()))
	Game.fair._cancel_raids(Game.fair.view(player)["id"])
	third.global_position = bank.global_position
	ok("кого датчик не видел, тому двор открыт", _raid(third, id))
	Game.fair._cancel_raids(Game.fair.view(third)["id"])
	remove_machine(sensor.cell)
	remove_machine(burner.cell)


## Один оборот схемы без кадров: огонёк горит, датчик проверяет круг, лучи перестроены, заряд
## видит свой луч.
func _scheme_step(burner: Ember, sensor: BeamSensor, charge: Dynamite) -> void:
	burner._process(0.1)
	sensor._check_t = 0.0
	sensor._process(0.016)
	World.beams.rebuild()
	charge._process(0.016)


## Фитиль от луча чужой не тушит: иначе заряд ловушки гасили одним E, а постоянный луч датчика его
## больше не поджигал. Хозяйка заряда и её друг хозяйства тушат; зажжённый лапой — кто угодно.
func _check_fuse(base: Vector2i) -> void:
	var charge: Dynamite = put_machine("Dynamite", base + Vector2i(4, 0), 0) as Dynamite
	charge.placed_by = RIVAL
	charge.beam_on = true
	charge._process(0.016)
	ok("луч зажёг фитиль заряда хозяйки", charge.lit() and charge.by_beam and charge.lit_by == RIVAL)
	UI.hud.clear_notes()
	charge._interact_frame = -10
	charge.interact(player)
	ok("чужой лапой фитиль от луча не потушить, ему сказано почему", charge.lit() and note_has("Этот фитиль зажёг луч хозяина"),
			str(note_texts()))
	NetLapse.friends[RIVAL] = [HOME]
	charge._interact_frame = -10
	charge.interact(player)
	ok("друг хозяйства тушит", not charge.lit() and not charge.by_beam)
	NetLapse.friends.erase(RIVAL)
	ok("лапой зажжённый фитиль — не от луча", charge.ignite(RIVAL) == "" and charge.lit() and not charge.by_beam)
	charge._interact_frame = -10
	charge.interact(player)
	ok("зажжённый лапой тушит кто угодно, как раньше", not charge.lit())
	charge.beam_on = false
	charge._process(0.016)
	charge.beam_on = true
	charge._process(0.016)
	var saved: Dictionary = charge.save_state()
	var copy := Dynamite.new()
	copy.load_state(saved)
	ok("фитиль от луча переживает сохранение", charge.by_beam and saved.get("by_beam") == true and copy.by_beam and copy.lit())
	copy.free()
	charge.snuff()
	remove_machine(charge.cell)


## Выделенный сервер: у чужих построек взрыв запрещён, и копилка налётчика рядом с зарядом
## хозяйки не дала бы фитилю загореться. Поэтому свои постройки у чужой копилки закрывают двор.
func _check_camp(id: int, bank: FishPail, base: Vector2i) -> void:
	_dawn()
	Game.fair.command(player, Fair.Act.PEACE, id)
	_dawn()
	Game.fair.record(RIVAL, "fish", 4)
	Game.fair.record(RIVAL, "pay", 1)
	_dawn()
	player.blast_soft = 0.0
	bank.put(6)
	ok("передышка после налёта кончилась, свой хост: копилка налётчика рядом налёту не мешает", _address(id) == bank.cell
			and not Fair._camped(HOME, bank))
	var charge: Dynamite = put_machine("Dynamite", base + Vector2i(2, 0), 0) as Dynamite
	charge.placed_by = RIVAL
	NetLapse.forced = true
	ok("на выделенном сервере копилка налётчика глушит заряд хозяйки: взрывать нельзя",
			Blast.refusal_pack(charge.cell, charge.radius(), RIVAL) != "" and Fair._camped(HOME, bank),
			Tr.shown(Blast.refusal_pack(charge.cell, charge.radius(), RIVAL)))
	UI.hud.clear_notes()
	ok("со своими постройками у чужой копилки «Налёт» не начинается, двор закрыт до рассвета", not _raid(player, id)
			and note_has("Свои постройки у чужой копилки мешают её защите.") and _address(id) == HIDDEN
			and Game.fair._raiding.is_empty(), str(note_texts()))
	_dawn()
	UI.hud.clear_notes()
	Game.fair._camp_t = 0.0
	Game.fair.tick(0.1)
	ok("и без кнопки: пока налётчик со своей постройкой стоит у копилки, хост закрывает двор сам",
			note_has("Свои постройки у чужой копилки мешают её защите.") and _address(id) == HIDDEN)
	ok("хозяйке о такой ночи не пишем: ловушка не срабатывала", Game.fair._yards[id].get("trap_day", 0) < Game.day_number)
	remove_machine(charge.cell)
	_check_camp_bomb(bank)
	NetLapse.forced = false


## Бомба на сервере взрывается шире динамита (#1718): запас у чужих построек — 18 клеток. Постройка
## налётчика в 20 клетках от копилки глушит бомбу ловушки в трёх клетках от неё, и двор закрыт так же,
## как у динамита; в 23 клетках — уже нет (NeighborFair.camp_reach).
func _check_camp_bomb(bank: FishPail) -> void:
	# Копилки налётчиков рядом (своя у каждого) закрыли бы двор и заглушили бомбу и так: на время
	# проверки они ничьи — меряем только дальнюю постройку.
	var nearby: Array = []
	for offset in [Vector2i.LEFT, Vector2i(-2, 0)]:
		var pail: FishPail = World.machines.get(bank.cell + offset) as FishPail
		if pail != null:
			nearby.append([pail, pail.owner_uid])
			pail.owner_uid = -1
	var bomb: AtomBomb = put_machine("AtomBomb", bank.cell + Vector2i(3, 0), 0) as AtomBomb
	bomb.placed_by = RIVAL
	var far: Vector2i = bank.cell + Vector2i(20, 0)
	clear_cells(far, far + Vector2i(3, 0))
	World.set_tile(far.x, far.y + 1, IDs.T.PLANKS)
	World.set_tile(far.x + 3, far.y + 1, IDs.T.PLANKS)
	var lever: MachineBase = put_machine("Lever", far, 0)
	lever.placed_by = HOME
	var muted: String = Tr.shown(Blast.refusal_pack(bomb.cell, bomb.radius(), RIVAL))
	ok("на сервере бомба ловушки — радиус %d, запас %d: постройка налётчика в 20 клетках глушит её, двор закрыт"
			% [bomb.radius(), Blast.keep_out(bomb.radius())], muted != "" and Fair._camped(HOME, bank)
			and Fair.camp_reach() == Blast.keep_out(Balance.BOMB_NET_RADIUS) + Fair.RAID_RANGE, muted)
	remove_machine(far)
	lever = put_machine("Lever", far + Vector2i(3, 0), 0)
	lever.placed_by = HOME
	ok("постройка в 23 клетках бомбу не глушит и двор не закрывает",
			Blast.refusal_pack(bomb.cell, bomb.radius(), RIVAL) == "" and not Fair._camped(HOME, bank))
	remove_machine(far + Vector2i(3, 0))
	remove_machine(bomb.cell)
	for pair in nearby:
		(pair[0] as FishPail).owner_uid = int(pair[1])


## Журнал хозяйки из личного снимка, как у клиента: строка о ловушке и строка о защите видны на
## телефоне при 150 % в обоих положениях на шести языках.
func _check_journal(own_view: Dictionary, raider: String) -> void:
	var snapshot: Dictionary = NetCodec.decode_fair(NetCodec.encode_fair(own_view))
	Net.role = Net.Role.CLIENT
	Game.fair.apply_view(snapshot)
	ok("личный снимок со строкой о ловушке принят клиентом", Game.fair.view(player).get("trapped") == raider)
	var failures: PackedStringArray = []
	var journal: JournalPanel = UI.journal
	var language: String = Tr.language()
	var old_page: String = journal.page
	var old_canvas: Vector2 = UI.force_canvas
	var old_touch: bool = UI.touch_on
	var old_scale: float = UI.ui_scale
	UI.touch_on = true
	UI.ui_scale = 1.5
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for screen in [Vector2(1600, 720), Vector2(720, 1600)]:
		UI.force_canvas = screen
		for lang in Tr.languages():
			Tr.set_language(lang, false)
			journal.refresh_board()
			for hint in [Tr.s(TRAP_ROW) % [Game.day_number, raider], Tr.s(DEFENSE_ROW)]:
				if not _hint_fits(journal, hint):
					failures.append("%s %s: %s" % [screen, lang, hint])
	journal.show_page(old_page)
	journal.close()
	Tr.set_language(language, false)
	UI.force_canvas = old_canvas
	UI.touch_on = old_touch
	UI.ui_scale = old_scale
	Net.role = Net.Role.HOST
	ok("строка о ловушке и строка о защите видны в журнале телефона при 150 % в обоих положениях на шести языках",
			failures.is_empty(), ", ".join(failures))


func _hint_fits(journal: JournalPanel, hint: String) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] == "hint" and line["row"]["text"] == hint:
				return journal._block("rows").grow(0.5).encloses(placed["rect"])
	return false


func _pail(c: Vector2i, uid: int) -> FishPail:
	var bank: FishPail = put_machine("Pail", c, 0)
	bank.owner_uid = uid
	return bank


func _dawn() -> void:
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)
	Game.time_of_day = Balance.NIGHT_START + 0.01


func _raid(hero: Node2D, id: int) -> bool:
	return Game.fair.command(hero, Fair.Act.RAID, id)["ok"]


func _address(id: int) -> Vector2i:
	for row in Game.fair.view(player)["rows"]:
		if row["id"] == id:
			return row["bank"]
	return HIDDEN
