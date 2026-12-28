extends "res://tools/scenarios/campaign_common.gd"
## Cross chapter regression. Interactions use the same station commands as a
## client. Moving the test actor between landmarks keeps this a logic test.
const Tool = preload("res://scripts/campaign/flight_instrument.gd")
var m
var max_packet := 0


func run() -> void:
	await get_tree().process_frame
	await _postcard()
	_pictures()
	_radio()
	await _answer_room()
	await _settle_fit()
	_freight(false)
	_freight(true)
	_launch()
	await _trial_gentle()
	_rescue("light")
	_rescue("bridge")
	ok("кадр главы входит в лимит сети",max_packet <= NetCodec.MISSION_MAX,str(max_packet))
	finish()


func _start(id: String) -> void:
	m = start_chapter(id)
	if id == "post_snow":
		end_chapter()
		World.biome = Biomes.SNOW
		World.generate(Biomes.world_seed(Campaign.SEED,Biomes.SNOW))
		Game.voyage.reset()
		m = Campaign.start(scene,id)
		mission = m
	m.evaluate()


func _tap(key: String, buttons: String = "0") -> void:
	player.global_position = m.action_point(key)
	m.open_station(key)
	for digit in buttons:
		m.operate(player,key,int(digit),m.station_version(key),m.stage)
		max_packet = maxi(max_packet,NetCodec.encode_mission(m.state()).size())
	m.close_station()


## Стрелка стола — над табличкой имени Бабушки, а не поверх неё (#1378): на прежней высоте
## 28 px они пересекались, и на телефоне читалось «Бабушк▼урлыка».
func _pin_over_name() -> void:
	m.marker._cast()
	var elder: VillageCat = m.marker._villager(Village.ELDER)
	ok("Бабушка стоит у стола", elder != null and elder.global_position.distance_to(m.pos("table")) < 8.0)
	if elder == null:
		return
	var at: Vector2 = m.pos("table")
	player.global_position = elder.global_position+Vector2(12,0)
	elder._process(0.02)
	var labels: Rect2 = elder.labels_rect()
	labels.position += m.marker.to_local(elder.global_position)-at
	var before: Rect2 = m.marker._pin_box(-28.0)
	var pin: Rect2 = m.marker._pin_box(m.marker._pin_height(at,-28.0))
	ok("стрелка стола над табличкой Бабушки, а не на ней",
			elder.show_name and before.intersects(labels) and not pin.intersects(labels) and pin.end.y <= labels.position.y,
			"имя %s, надписи %s, стрелка %s" % [elder.show_name,labels,pin])
	player.global_position = at+Vector2(400,0)
	elder._process(0.02)
	var height: float = m.marker._pin_height(at,-28.0)
	ok("ушёл от Бабушки — имя погасло, стрелка не выше, чем нужно",
			not elder.show_name and (height < -28.0 if elder.labels_rect().has_area() else is_equal_approx(height,-28.0)),
			"метка «%s», высота %.1f" % [elder.marker,height])


## Окно пульта не прыгает под пальцем (#1392). Вышка — лабиринт с флажками: после «Посмотреть
## отсюда» на флажке А ответ пульта на строку длиннее, после шага — короче. Раньше кнопки под
## ответом уезжали вверх, и второе «Вниз» на телефоне попадало в щель или на «Влево».
func _desk_holds() -> void:
	player.global_position = m.action_point("roof")
	m.open_station("roof")
	for digit in "0000100100111":
		m.press(int(digit))
	m.press(4)
	await _settle()
	var down: Control = m.desk.choices.get_child(2)
	var before: Rect2 = down.get_global_rect()
	var said: String = m.desk.status.text
	m.press(2)
	await _settle()
	var after: Rect2 = down.get_global_rect()
	ok("окно пульта не прыгает: ответ после шага короче, а «Вниз» на том же месте",
			m.desk.visible and m.desk.status.text.length() < said.length() and before == after,
			"было %s «%s», стало %s «%s»" % [before, said, after, m.desk.status.text])
	m.press(1)
	await _settle()
	ok("и дальше на месте", down.get_global_rect() == before, str(down.get_global_rect()))
	m.close_station()
	m.open_station("roof")
	await _settle()
	ok("новая станция меряет окно заново", m.desk.held_status == 0.0 and m.desk.held_height == 0.0,
			"%.1f / %.1f" % [m.desk.held_status, m.desk.held_height])
	m.close_station()


## Окно телескопа после открытия меряется ещё раз, когда подписи уже на своей ширине (#1415):
## на телефоне лёжа оно открывалось с полосой прокрутки и обрезанной «Закрыть», а верный
## размер получало только после первого нажатия.
func _scope_fits() -> void:
	player.global_position = m.action_point("scope")
	m.open_station("scope")
	await _settle()
	var content: float = m.desk.scroll.get_child(0).get_combined_minimum_size().y
	ok("окно телескопа после открытия: содержимое влезло, полосы прокрутки нет",
			not m.desk.scroll.get_v_scroll_bar().visible and m.desk.scroll.size.y + 0.5 >= content,
			"окно %.1f, содержимое %.1f" % [m.desk.scroll.size.y, content])
	m.close_station()


func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


func _path(key: String) -> void:
	var kind: String = m.mechanism(key)
	if Tool.Crossing.handles(kind):
		var solution: String = {"deck":"03","deck_far":"0001123","gallery":"1121123","gallery_far":"2112111123"}[kind]
		_tap(key,solution)
		return
	for mask in 16:
		if Tool.trace(kind,mask).back() == Tool.outlet(kind):
			var buttons := ""
			for bit in 4:
				if mask & (1<<bit): buttons += str(bit)
			_tap(key,buttons+"4")
			return
	ok("найден маршрут "+key,false)


func _postcard() -> void:
	_start("postcard")
	_pin_over_name()
	# Картинка станции не шире своей области (#1436): посылки со стеклом (±116 px) в области
	# телефона лёжа 300 × 144 влезают, а не растут по высоте до ±158.
	var area: Vector2 = Vector2(300.0, 144.0)
	var g: float = m.desk.picture_grow(area)
	ok("картинка станции растёт по высоте, но не шире области: посылки со стеклом влезают",
			116.0 * g <= area.x * 0.5 and g <= area.y / 106.0 + 0.001, "рост %.2f" % g)
	player.global_position = m.pos("table")+Vector2(200,0)
	m.operate(player,"table",0,0,0)
	ok("дальнее нажатие и ранний телескоп отклонены",not m.found.has("table") and not m.available("scope"))
	_tap("table")
	UI.toggle_journal()
	ok("журнал открывается на текущем действии после разговора",
			m.desk.body.text.begins_with("Сейчас — Закрой ставню кузницы") and m.desk.body.text.contains(m.hint),
			m.desk.body.text)
	ok("улика Бабушки остаётся в записях", m.desk.status.text.contains(m.stations.table.text))
	m.close_station()
	m.active_run = true
	m._checkpoint()
	_tap("shutter")
	_tap("puddle","1113")
	ok("чужой ритм не засчитан",m.stage==0)
	_tap("puddle","0013")
	UI.hud._compute_tracker()
	ok("карточка предлагает обе точки наблюдения", UI.hud.card_text.contains("вышка") and UI.hud.card_text.contains("заводь"), UI.hud.card_text)
	await _desk_holds()
	_tap("creek","00001001001114222332200433111333314")
	_path("loft")
	_tap("card","01")
	var wire: Dictionary = m.state()
	var copy = Campaign.create("postcard")
	copy.puppet = true
	copy.apply_state(wire)
	ok("вход посреди главы восстанавливает открытку и цель",copy.stage==3 and copy.found.has("card") and not copy.goals.is_empty())
	copy.free()
	m.active_run = true
	m._checkpoint()
	m.found.clear()
	m.resume_checkpoint()
	ok("с диска вернулась контрольная точка обсерватории",m.stage==3 and m.found.has("card"))
	UI.toggle_journal()
	ok("после загрузки журнал ведёт к телескопу", m.desk.body.text.begins_with("Сейчас — " + m.stations.scope.label))
	m.close_station()
	await _scope_fits()
	_tap("scope","4333322556")
	ok("открытка и верный адрес открывают главу связи",m.result==Mission.Result.WON and Campaign.unlocked("post_radio",Profile.load_or_create().campaign_done))


func _radio() -> void:
	_start("post_radio")
	_tap("ryzh")
	_tap("probe","012")
	_glass_with_full_bag()
	m.on_tick(0)
	# Crafting leaves an actual item, then the player places it in the empty socket.
	var crafted := true
	for item in [IDs.I.COPPER_INGOT,IDs.I.COPPER_INGOT,IDs.I.MIRROR]:
		var recipe := DB.find_recipe_for(item)
		var check := InvOps.craft_check(player,recipe)
		if check.code != "ok":
			crafted = false
			break
		InvOps.do_craft(player,recipe,null)
	ok("зеркало изготовлено из полученного стекла и руды",crafted and player.inv.count_of(IDs.I.MIRROR)==1)
	m.on_tick(0)
	# Зеркала двора — постройка главы (permanent), но крутить их и есть задача: без turn_free
	# игрок слышал «Это часть базы», а этот тест выставлял dir напрямую и тупика не видел.
	var fixed: MachineBase = World.machines[Vector2i(m.positions.workshop)]
	var was: int = fixed.dir
	player._do_place(Vector2i(m.positions.workshop))
	ok("ПКМ героя поворачивает зеркало двора", fixed.permanent and fixed.turn_free and fixed.dir != was, "dir %d → %d" % [was, fixed.dir])
	for key in ["receive","workshop"]:
		var corner: Vector2i = m.positions[key]
		var a = World.machines.get(corner)
		if a == null: a = CampaignBase.put("Mirror",corner)
		for mirror in [a, World.machines[corner+Vector2i(0,-2)]]:
			for click in 8:
				if mirror.dir == 0: break
				mirror.turn()
		World.machines[corner+Vector2i(-3,0)]._process(0.1)
		World.beams.rebuild()
		m.on_tick(0)
		m.evaluate()
	ok("приём и передача проверены лучами мира",m.stage==2,str(m.found))
	_tap("call","0013")
	_tap("fault","1")
	_tap("crew","0")
	_tap("manifest")
	ok("глава связи пройдена после обеих расшифровок",m.result==Mission.Result.WON)


## Рюкзак полон — стекло из посылки ложится у лап, а не пропадает: из него делают зеркало.
func _glass_with_full_bag() -> void:
	var stone: Array[int] = []   # ячейки, которые занял сценарий
	for i in player.inv.open:
		if player.inv.get_slot(i).is_empty():
			player.inv.slots[i] = ItemStack.new(IDs.I.STONE,99)
			stone.append(i)
	var had: int = player.inv.count_of(IDs.I.GLASS)
	_tap("glass","1")
	var heap: ItemEntity = ItemEntity.near(player,IDs.I.GLASS,3)
	ok("рюкзак полон — стекло из посылки ждёт у лап", heap != null and player.inv.count_of(IDs.I.GLASS) == had, "было %d" % had)
	for i in stone:
		player.inv.slots[i] = ItemStack.new()
	if heap != null:
		heap.queue_free()
		player.inv.add(IDs.I.GLASS,1)   # подобрал


func _tow(key: String) -> void:
	for tick in 1400:
		var p: Vector2 = m.runners[0]
		var dir: float = signf(m.pos(key).x-p.x)
		player.global_position = m._surface_pos(move_toward(p.x,m.pos(key).x,45))
		m.on_tick(0.15)
		if absf(m.pos(key).x-p.x)<24 or dir==0: break


func _freight(upper: bool) -> void:
	_start("post_cargo")
	# Вентиляция лагеря высадки лежала на метке разгрузки у ангара (#1443).
	var hangar := Rect2i(m.positions.hull.x-5,m.positions.hull.y-12,14,13)
	ok("на площадке ангара нет вентиляции теней", World.vents.filter(func(v): return hangar.has_point(v)).is_empty(),
			str(World.vents.filter(func(v): return hangar.has_point(v))))
	ok("значки шагов: уголь, линза, ящики к ангару",
			m._icon("coal") == IDs.I.COAL and m._icon("lens") == IDs.I.LENS and m._icon("unload") == IDs.I.CHEST,
			"%d %d %d" % [m._icon("coal"), m._icon("lens"), m._icon("unload")])
	_tap("order","2")
	_tap("sled")
	_sled_button()
	if upper:
		_tap("timber")
		ok("после балок подсказка ведёт строить мост", m.hint.contains("построй мост"), m.hint)
		_path("bridge")
	else:
		_path("drain")
		UI.hud._compute_tracker()
		ok("после расчистки слива подсказка и метка ведут к воротам",
				m.hint.contains("к нижним воротам") and UI.hud.card_at == m.pos("gate"), m.hint)
		_tap("gate")
	_tap("coal")
	ok("удалённые сани не получают уголь",not m.found.has("coal"))
	_tow("coal")
	var counted: bool = m.marker.has_method("crates_at")
	ok("до погрузки ящик угля у станции, сани пустые", counted and m.marker.crates_at("coal") == 1 and m.marker.sled_load().is_empty())
	_tap("coal")
	ok("погруженный уголь — на санях, у станции не двоится", counted and m.marker.crates_at("coal") == 0 and m.marker.sled_load() == ["coal"],
			"%d %s" % [m.marker.crates_at("coal"), m.marker.sled_load()] if counted else "")
	_tap("tracks")
	_tow("lens")
	_tap("lens")
	_tow("unload")
	ok("у ангара до разгрузки ящиков нет, сани везут оба", counted and m.marker.crates_at("unload") == 0 and m.marker.sled_load() == ["coal","lens"])
	_tap("unload")
	ok("разгрузили: сани пустые, оба ящика у ангара", counted and m.marker.crates_at("unload") == 2 and m.marker.sled_load().is_empty(),
			"%d %s" % [m.marker.crates_at("unload"), m.marker.sled_load()] if counted else "")
	_tap("kit","02" if upper else "12")
	# Набор выбран — над ним нет стрелки «иди сюда», плашка зовёт только поменять (#1446).
	ok("выбранный набор: стрелки нет, плашка «Поменять третий ящик»",
			m.available("kit") and m.marker.has_method("pinned") and not m.marker.pinned("kit") and m.marker.pinned("hull")
			and m.action_label("kit") == "Поменять третий ящик", m.action_label("kit"))
	_tap("hull","00000111013223313221322013311")
	ok("ящики убрали в котолёт — у ангара их нет", counted and m.marker.crates_at("unload") == 0)
	ok("сани доставили груз, собран котолёт и сохранён выбор",m.result==Mission.Result.WON and is_instance_valid(Game.voyage.rocket) and m.cargo==("bridge" if upper else "light"),str(m.found))


## Окно саней без тормоза называлось «Закрепить сани», а кнопка в нём — «Отпустить тормоз»
## (#1439): кнопка бралась из таблицы пульта и не знала, что тормоз уже отпущен.
func _sled_button() -> void:
	player.global_position = m.action_point("@sled")
	m.open_station("@sled")
	ok("сани без тормоза: заголовок и кнопка — «Закрепить сани»",
			m.desk.heading.text == "Закрепить сани" and _desk_buttons() == ["Закрепить сани"], str(_desk_buttons()))
	m.operate(player,"@sled",0,m.station_version("@sled"),m.stage)
	ok("кнопка закрепила сани", m.brake)
	m.open_station("@sled")
	ok("сани на тормозе: кнопка — «Отпустить тормоз»", _desk_buttons() == ["Отпустить тормоз"], str(_desk_buttons()))
	m.operate(player,"@sled",0,m.station_version("@sled"),m.stage)
	m.close_station()
	ok("тормоз снова отпущен", not m.brake)


func _desk_buttons() -> Array:
	var labels := []
	for button in m.desk.choices.get_children():
		if not button.is_queued_for_deletion(): labels.append(button.text)
	return labels


## У каждой таблички, доски заказов, саней, погрузки и пробной тени — своя картинка: раньше
## окно рисовало значок фонарика или сундука. Следы в лесу («prints») — карта, их рисует Field.
func _pictures() -> void:
	var pictures: GDScript = load("res://scripts/campaign/flight_pictures.gd")
	var missing := []
	for n in range(1,6):
		for s in m.ScriptBook.chapter(n).spots:
			if s.key == "prints" or not s.kind in ["read","order","sled","load","trial"]: continue
			if pictures == null or not pictures.has(s.key,s.kind): missing.append(s.key)
	ok("у табличек, доски, саней и погрузки свои картинки", missing.is_empty(), str(missing))


## Ответ пульта не двигает кнопки (#1449): на телефоне лёжа (1600 × 720, ×2,5) после «Не тот…»
## окно доски ужималось, и кнопки из одного столбца перескакивали в два прямо под пальцем.
func _answer_room() -> void:
	_start("post_cargo")
	var root: Window = get_tree().root
	var size0: Vector2i = root.size
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	root.size = Vector2i(1600,720)
	UI.touch_on = true
	UI.set_ui_scale(2.5,false)
	player.global_position = m.action_point("order")
	m.open_station("order")
	for i in 4:
		await get_tree().process_frame
	var before := _button_rects()
	m.operate(player,"order",0,m.station_version("order"),m.stage)
	for i in 4:
		await get_tree().process_frame
	var after := _button_rects()
	var still := before.size() == 3 and after.size() == 3
	for i in mini(before.size(),after.size()):
		still = still and before[i].position.distance_to(after[i].position) < 0.5 and before[i].size.distance_to(after[i].size) < 0.5
	ok("ответ «Не тот…» не двигает кнопки доски", still and m.desk.status.text.begins_with("Не тот"),
			"%s → %s" % [before, after])
	m.close_station()
	root.size = size0
	UI.set_ui_scale(scale0,false)
	UI.touch_on = touch0


## Окно по содержимому после места под ответ (#1453): щит котолёта на телефоне лёжа ужимался
## в _settle, замер шёл по старой ширине подписей, и под «Закрыть» оставалась пустая полоса.
func _settle_fit() -> void:
	_start("post_launch")
	var root: Window = get_tree().root
	var size0: Vector2i = root.size
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	root.size = Vector2i(1600,720)
	UI.touch_on = true
	UI.set_ui_scale(2.5,false)
	player.global_position = m.action_point("shield")
	m.open_station("shield")
	for i in 10:
		await get_tree().process_frame
	var stack: Control = m.desk.scroll.get_child(0)
	var spare: float = m.desk.scroll.custom_minimum_size.y-(stack.get_combined_minimum_size().y+6.0)
	ok("окно щита по содержимому: под «Закрыть» нет пустой полосы", absf(spare) < 2.0, "лишних %.1f px" % spare)
	m.close_station()
	root.size = size0
	UI.set_ui_scale(scale0,false)
	UI.touch_on = touch0

func _button_rects() -> Array:
	var rects := []
	for button in m.desk.choices.get_children():
		if not button.is_queued_for_deletion(): rects.append(button.get_global_rect())
	return rects

## Какие площадки станций на высоте главы 5 уже стоят (пол из брёвен под станцией).
func _decks_built() -> Array:
	var built := []
	for key in ["stair","ridge","beacon","reply"]:
		var c: Vector2i = m.positions[key]
		if World.get_tile(c.x, c.y+1) == IDs.T.LOG: built.append(key)
	return built

func _launch() -> void:
	_start("post_launch")
	# Замена ящика — по желанию: стрелка одна, над шагом (#1458).
	var pins: Array = m.marker.pin_anchors() if m.marker.has_method("pin_anchors") else []
	ok("в начале главы 4 стрелка одна — над щитом, не над заменой ящика",
			m.can_swap_cargo() and pins.size() == 1 and Vector2(pins[0][0]) == m.pos("shield"), str(pins))
	# Рисунки станций, сани и отряд — под котиком, стрелки — над всем (#1461).
	var layer: Node2D = m.marker.get_node_or_null("Pins")
	ok("рисунки станций под котиком, стрелки над ним", m.marker.z_index < player.z_index and layer != null
			and not layer.z_as_relative and layer.z_index > player.z_index, "%d / %d" % [m.marker.z_index, player.z_index])
	_tap("shield","012")
	_tap("west")
	_tap("east")
	var ship: Vector2i = Game.voyage.rocket_cell
	# В наборе лежали прожекторы, а такой постройки в игре уже нет: задача звала поставить то, что не ставится.
	var lamp: ItemStack = ItemStack.new(IDs.I.LAMP,1)
	ok("всё, что глава просит поставить, есть в наборе и ставится",
			player.inv.count_of(IDs.I.STEEL_WALL) > 0 and player.inv.count_of(lamp.id) > 0 and DB.item_place(lamp.id).begins_with("tile:"))
	ok("пока у котолёта нет ни стены, ни фонаря, защиты нет", not m._fortified())
	World.set_tile(ship.x-4,ship.y,IDs.T.LIGHT_CRYSTAL)
	m.on_tick(0)
	ok("фонарь у котолёта — защита", m.found.has("defend"))
	_tap("trial")
	if is_instance_valid(m.trial_enemy): m.trial_enemy.queue_free()
	m.on_tick(0)
	m.evaluate()
	ok("после пробной волны открылись шесть дуг",m.stage==2 and Game.arc_need_count()==6)
	for color in [Beams.R,Beams.G,Beams.B,Beams.R|Beams.G,Beams.R|Beams.B,Beams.G|Beams.B]: Game.core_feed(color)
	m.evaluate()
	var v = Game.voyage
	v._tick_fuel(0)
	v._tick_fuel(1)
	ok("насос начал настоящую 90-секундную заправку",m.stage==3 and v.fueling and v.fuel>0 and v.fuel<0.02)
	UI.toggle_journal()
	v._tick_fuel(1)
	m.evaluate()
	ok("открытый журнал обновил счётчик заправки", m.desk.body.text.contains("2/90"), m.desk.body.text)
	m.close_station()
	v._tick_fuel(88)
	m.evaluate()
	v.set_aboard(player,true)
	ok("старт по кнопке экипажа",v.request_launch(player)=="")
	v._host_process(v.COUNTDOWN+0.01)
	v._host_process(v.FLIGHT_TIME+0.01)
	m.evaluate()
	ok("победа только после посадки в снежном мире",Game.mission==m and World.biome==Biomes.SNOW and m.result==Mission.Result.WON)


## Пробная тень — проба, а не засада (#1456): выходила в 15 клетках, добегала за полторы
## секунды и била по 24 — котик падал за три-четыре секунды. Тень идёт к котику по-настоящему
## (физика, тревога); за 4 с первый удар — не раньше двух секунд, а котик цел — не меньше 70.
func _trial_gentle() -> void:
	_start("post_launch")
	_tap("shield","012")
	_tap("west")
	_tap("east")
	var ship: Vector2i = Game.voyage.rocket_cell
	World.set_tile(ship.x-4,ship.y,IDs.T.STEEL_WALL)
	m.on_tick(0)
	_tap("trial")
	var invuln0: float = player.invuln
	player.invuln = 0.0
	player.hp = player.max_hp()
	var first_hit := -1.0
	var t := 0.0
	for i in 240:
		await get_tree().physics_frame
		t += 1.0/60.0
		if first_hit < 0.0 and player.hp < player.max_hp(): first_hit = t
	ok("пробная тень: первый удар не раньше 2 с, за 4 с котик цел (≥ 70)", first_hit >= 2.0 and player.hp >= 70.0,
			"удар на %.1f с, здоровье %d" % [first_hit, int(player.hp)])
	player.invuln = invuln0
	player.hp = player.max_hp()
	if is_instance_valid(m.trial_enemy): m.trial_enemy.queue_free()

func _rescue(selected: String) -> void:
	_start("post_snow")
	m.cargo = selected
	# Лестницы к маяку растут, когда станция открылась (#1468): со старта главы их нет.
	ok("в начале главы 5 лестниц к маяку нет", _decks_built() == [], str(_decks_built()))
	_tap("crate",("02" if selected == "bridge" else "12") if m.replay_loadout else "0")
	_tap("pipe","0013")
	_tap("tisha")
	_tap("prints","00001001001114222332200433133314")
	_tap("iva")
	_path("cross1")
	_path("cross2")
	_tap("ember")
	ok("переход открыл путь троим",m.stage==2 and m.runners.size()==3,m.cargo)
	if m.runners.size() == 3:
		for tick in 1200:
			var p: Vector2 = m.runners[0]
			player.global_position = m._surface_pos(move_toward(p.x,m.pos("home").x,50))
			m.on_tick(0.12)
			if m.found.has("home"): break
	m.evaluate()
	_tap("stove")
	m.on_tick(0)
	ok("печка разожжена — выросли оба пути наверх", _decks_built() == ["stair","ridge"], str(_decks_built()))
	_tap("ridge")
	m.on_tick(0)
	ok("на уступах — выросла лестница маяка", _decks_built() == ["stair","ridge","beacon"], str(_decks_built()))
	_path("beacon")
	m.on_tick(0)
	ok("маяк горит — выросла лестница поста сигнала", _decks_built() == ["stair","ridge","beacon","reply"], str(_decks_built()))
	_tap("reply","0013")
	ok("трое согрелись, Мурград ответил — "+selected,m.result==Mission.Result.WON,str(m.found))
