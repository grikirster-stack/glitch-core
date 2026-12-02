extends Mission

const ScriptBook = preload("res://scripts/campaign/flight_script.gd")
const Instrument = preload("res://scripts/campaign/flight_instrument.gd")
const REACH := 48.0
const PARTY_REACH := 135.0
var book: Dictionary
var stations: Dictionary = {}
var found: Dictionary = {}
var controls: Dictionary = {}
var positions: Dictionary = {}
var cargo := "bridge"
var replay_loadout := false
var runners: Array = []
var brake := true
var revision := 0
var station_versions: Dictionary = {}
var ack: Dictionary = {}
var open_version := 0
var trial_live := false
var trial_enemy: Node
var raid_step := 0
var desk
var marker
var opened := ""
var checkpoint_pending := false
var active_run := false
var start_x := 0
var radio_cells: Dictionary = {}
var radio_on := false


func configure(which: String, number: int) -> void:
	id = which
	chapter = number
	book = ScriptBook.chapter(chapter)
	title = book.title
	brief = book.brief
	teaches = book.teaches
	par_sec = float(book.minutes + 5) * 60.0
	start_time = 0.32
	hold_time = start_time if chapter != 4 else -1.0
	for s in book.spots: stations[s.key] = s


func _ready() -> void:
	_map_positions()
	marker = preload("res://scripts/campaign/flight_markers.gd").new()
	marker.mission = self
	add_child(marker)
	desk = preload("res://scripts/campaign/flight_desk.gd").new()
	desk.mission = self
	add_child(desk)


func _map_positions() -> void:
	if World.surface.size() != World.W: return
	start_x = clampi(World.village_cell.x if World.village_cell.x >= 0 else World.beacon_cell.x, 82, World.W-83)
	var hangar_x := clampi(start_x + (82 if start_x < World.W/2 else -82),82,World.W-83)
	if chapter == 4: start_x = hangar_x
	if chapter == 5: start_x = clampi(World.beacon_cell.x-4,82,World.W-83)
	for s in book.spots:
		var x := start_x + int(s.x)
		positions[s.key] = Vector2i(x, World.surface[x]-1-int(s.height))
	if chapter == 5:
		for row in [["cross1",-35],["cross2",-43]]:
			var bank: int = start_x + int(row[1])
			positions[row[0]] = Vector2i(bank,World.surface[bank]-1)
	if chapter == 3:
		var pad := Vector2i(hangar_x-8,World.surface[hangar_x+2]-1)
		positions.unload = pad+Vector2i(-3,0)
		positions.hull = pad
		positions.kit = pad+Vector2i(6,0)
	if chapter == 1 and World.village_cell.x >= 0:
		var island := World.star_island + Vector2i(0,-1)
		positions.vine = island + Vector2i(10,0)
		positions.card = island + Vector2i(7,0)
		positions.scope = island + Vector2i(2,0)
		for h in World.village_houses:
			var owner: int = h.owner_index()
			if owner in [0,1]:
				var x := World.world_to_cell(h.door_pos()).x+3
				positions["table" if owner == 0 else "shutter"] = Vector2i(x,World.surface[x]-1)


func pos(key: String) -> Vector2:
	return World.cell_to_world(positions[key]) if positions.has(key) else Vector2.INF


func kit() -> Array:
	if chapter == 2: return [[IDs.I.COPPER_ORE,6],[IDs.I.COAL,15],[IDs.I.STONE,8]]
	if chapter == 4:
		return [[IDs.I.STEEL_WALL,6],[IDs.I.FLOODLIGHT,2],[IDs.I.MIRROR,3],[IDs.I.COAL,12],[IDs.I.COPPER_ORE,12],[IDs.I.CRYSTAL,12],[IDs.I.MIXER,1]]
	return [[IDs.I.LAMP,3],[IDs.I.STONE,16]]


func build() -> void:
	_map_positions()
	replay_loadout = chapter == 5 and Profile.load_or_create().campaign_done.has(id)
	var cfg := ConfigFile.new()
	if cfg.load(Profile.default_path()) == OK:
		cargo = str(cfg.get_value("post_route","cargo","bridge"))
	for s in book.spots:
		var c: Vector2i = positions[s.key]
		if chapter == 1 and s.key in ["vine","card","scope"] and World.village_cell.x >= 0: continue
		if int(s.height) > 0:
			for j in range(0, int(s.height)+1, 2):
				var t := c + Vector2i(-j,j)
				CampaignBase.fill(t.x-1,t.y+1,t.x+1,t.y+1,IDs.T.PANEL)
				CampaignBase.fill(t.x-1,t.y-1,t.x+1,t.y,IDs.T.AIR)
		else:
			CampaignBase.fill(c.x-1,c.y-1,c.x+1,c.y,IDs.T.AIR)
			CampaignBase.fill(c.x-1,c.y+1,c.x+1,c.y+1,IDs.T.STONE)
	if chapter == 3:
		runners = [pos("sled")]
		var pad: Vector2i = positions.hull
		CampaignBase.fill(pad.x-5,pad.y-12,pad.x+8,pad.y,IDs.T.AIR)
		CampaignBase.fill(pad.x-5,pad.y+1,pad.x+8,pad.y+1,IDs.T.STONE)
		_cut_crossings()
	if chapter == 5:
		_cut_crossings()
		# The landing craft is also the visible point of return.
		Game.voyage._land_rocket()
	if chapter == 2: _radio_yard()
	if chapter == 4: _launch_pad()
	if is_instance_valid(Game.player):
		World.spawn_point = pos(book.spots[0].key) + Vector2(-22,-9)
		Game.player.global_position = World.spawn_point


func _radio_yard() -> void:
	for key in ["eaves","workshop","receive"]:
		var c: Vector2i = positions[key]
		# The forward line has two existing mirrors. The return line has an empty socket.
		CampaignBase.fill(c.x-3,c.y-4,c.x+5,c.y,IDs.T.AIR)
		CampaignBase.fill(c.x-3,c.y+1,c.x+5,c.y+1,IDs.T.PANEL)
		var source := c+Vector2i(-3,0)
		var upper := c+Vector2i(0,-2)
		CampaignBase.put("Burner",source,{"dir":0})
		if key != "receive": CampaignBase.put("Mirror",c,{"dir":1})
		CampaignBase.put("Mirror",upper,{"dir":1})
		CampaignBase.put("Pharos",upper+Vector2i(5,0))
		radio_cells[key] = upper+Vector2i(4,0)
	CampaignBase.put("Chest",Vector2i(positions.forge)+Vector2i(2,0),{"items":[[IDs.I.COPPER_ORE,24],[IDs.I.GLASS,6],[IDs.I.COAL,30]]})


func _radio_tick() -> void:
	if stage != 1: return
	if not radio_on:
		radio_on = true
		for key in radio_cells:
			var burner = World.machines.get(Vector2i(positions[key])+Vector2i(-3,0))
			if is_instance_valid(burner): burner.add_fuel(IDs.I.COAL,8)
	if found.has("glass") and not found.has("forge") and (heroes_have(IDs.I.MIRROR)>0 or World.machines.has(positions.receive)):
		found.forge = true
		_schedule_checkpoint()
	for key in radio_cells:
		if available(key) and World.beams.color_at(radio_cells[key]) != 0:
			found[key] = true
			say("Получен ответный импульс." if key == "receive" else "Загорелась вывеска почты!")
			_schedule_checkpoint()


func _cut_crossings() -> void:
	for dx in [-38,-46]:
		var x: int = start_x+dx
		var y := World.surface[x]
		CampaignBase.fill(x-2,y-2,x+2,y+3,IDs.T.AIR)
		CampaignBase.fill(x-2,y+4,x+2,y+4,IDs.T.STONE)


func _span(dx: int, lower: bool) -> void:
	var x := start_x+dx
	var y := World.surface[x] + (2 if lower else 0)
	CampaignBase.fill(x-3,y-2,x+3,y-1,IDs.T.AIR)
	CampaignBase.fill(x-3,y,x+3,y,IDs.T.PANEL)
	if lower:
		World.set_tile(x-3,y,IDs.T.LIGHT_CRYSTAL)
		World.set_tile(x+3,y,IDs.T.LIGHT_CRYSTAL)


func _launch_pad() -> void:
	var v = Game.voyage
	var c: Vector2i = positions.arcs
	var y := c.y
	CampaignBase.fill(c.x-16,y-10,c.x+11,y,IDs.T.AIR)
	CampaignBase.fill(c.x-16,y+1,c.x+11,y+1,IDs.T.STONE)
	v.rocket_cell = c + Vector2i(-10,0)
	v.rocket_build = 1.0
	v.loaded_for = Biomes.SNOW
	v._sync_rocket_node()
	positions.fuel = v.rocket_cell
	positions.land = v.rocket_cell
	CampaignBase.put("RainbowCore",c)
	CampaignBase.put("Mixer",c+Vector2i(3,0),{"dir":2})
	CampaignBase.put("Burner",c+Vector2i(-4,0),{"dir":0})
	CampaignBase.put("Burner",c+Vector2i(3,-2),{"dir":1})
	CampaignBase.put("Burner",c+Vector2i(6,0),{"dir":2})
	CampaignBase.put("Chest",c+Vector2i(8,0),{"items":[[IDs.I.COAL,45],[IDs.I.COPPER_ORE,45],[IDs.I.CRYSTAL,45],[IDs.I.STEEL_WALL,8],[IDs.I.MIRROR,4],[IDs.I.BURNER,2]]})


func stages() -> Array:
	var steps := []
	for scene in book.episodes:
		var tasks := []
		for task in scene.tasks:
			var key: String = String(task).get_slice("|",0)
			var route: Array = ScriptBook.ROUTES.get(task, [])
			var label: String = stations[key].label if route.is_empty() else route[0]
			var help: String = _instruction(key) if route.is_empty() else route[1]
			tasks.append([label, _count.bind(task), _icon(key), _point.bind(task), help])
		steps.append({"title":scene.title,"hint":scene.line,"say":[scene.line],"goals":tasks})
	return steps


func _instruction(key: String) -> String:
	if key == "table": return "Белый огонёк пробежал по скатерти. Подойди к Бабушке и нажми E."
	if key == "shutter": return "Нажми E у ставни Рыжика. Посмотри, погаснет ли белый блик."
	if key == "puddle": return "Белые полоски отражаются в воде. Присмотрись и запомни их длину."
	if key == "forge": return "В рюкзаке (I) выплави два медных слитка. Сделай зеркало из слитков и стекла. Запас у верстака."
	if key == "receive": return "Поставь своё зеркало на пустой поворот у метки. Поверни его и верхнее зеркало до вспышки маяка."
	if key == "arcs": return "Уголь, медь, кристалл дают три цвета. По очереди своди пары в смесителе."
	if key in ["fuel","land","home","defend"]: return stations[key].text
	return "Подойди к метке и нажми E. " + String(stations[key].text) if key in ["coal","lens","unload"] else "Метка указывает место. Подойди и нажми E."


func _icon(key: String) -> int:
	match stations[key].kind:
		"beam","beam_short","beam_return","forge": return IDs.I.MIRROR
		"fuel","load","stove": return IDs.I.COAL
		"arcs": return IDs.I.RAINBOW_CORE
		"kit","deck","sled","hull": return IDs.I.CHEST
		_: return IDs.I.LAMP


func live_hint() -> String:
	if id == "post_cargo" and stage == 1:
		if found.has("timber"): return "Балки у тебя. Подойди к верхнему настилу и нажми E."
		if found.has("drain"): return "Вода ушла. Подойди к нижним воротам и нажми E."
	return super()


func _point(task: String) -> Vector2:
	if task == "home" and not runners.is_empty():
		for p in runners:
			if Vector2(p).distance_to(pos("home")) > 56 and is_instance_valid(Game.player) and Vector2(p).distance_to(Game.player.global_position)>PARTY_REACH:
				return p
	if task == "land" and is_instance_valid(Game.voyage.rocket): return Game.voyage.rocket.door_pos()
	var alternatives := task.split("|")
	for k in alternatives:
		if available(k): return pos(k)
	for k in alternatives:
		for dep in String(stations[k].prior).split(" ",false):
			if not _achieved(dep): return _point(dep)
	return pos(task.get_slice("|",0))


func _achieved(task: String) -> bool:
	for key in task.split("|"):
		if found.has(key): return true
	return false


func _count(task: String) -> Vector2i:
	match task:
		"arcs": return Vector2i(Game.core_arc_count(),6)
		"fuel": return Vector2i(roundi(Game.voyage.fuel*90.0) if Game.voyage.fuel >= 1.0 else floori(Game.voyage.fuel*90.0),90)
		"land": return flag(World.biome == Biomes.SNOW and Game.voyage.flight < 0.0)
		"home":
			var inside := 0
			for p in runners:
				if Vector2(p).distance_to(pos("home")) < 56.0: inside += 1
			return Vector2i(inside,3)
		"defend": return flag(found.has("defend") or _fortified())
	return flag(_achieved(task))


func _fortified() -> bool:
	var c: Vector2i = Game.voyage.rocket_cell
	for dx in range(-16,17):
		for dy in range(-7,5):
			var t := c+Vector2i(dx,dy)
			if World.get_tile_v(t)==IDs.T.STEEL_WALL: return true
			var m = World.machines.get(t)
			if is_instance_valid(m) and m.kind == "Floodlight": return true
	return false


func _relevant(key: String, task: String) -> bool:
	if _achieved(task): return false
	for alt in task.split("|"):
		if alt == key: return true
		for dep in String(stations[alt].prior).split(" ",false):
			if _relevant(key,dep): return true
	return false


func available(key: String) -> bool:
	if result != Result.RUNNING or not stations.has(key) or stage >= book.episodes.size(): return false
	if key == "kit" and chapter == 3 and stage == 3: return true
	if found.has(key): return false
	for dep in String(stations[key].prior).split(" ",false):
		if not _achieved(dep): return false
	if chapter == 2 and key in ["crew","fault"] and not found.has("call"): return false
	if chapter == 4 and key in ["west","east"] and not found.has("shield"): return false
	for task in book.episodes[stage].tasks:
		if _relevant(key,task): return true
	return false


func _world_task(key: String) -> bool:
	return key in ["arcs","fuel","land","defend","home"] or (chapter == 2 and key in ["eaves","workshop","forge","receive"])


func target_at(where: Vector2) -> Dictionary:
	if result != Result.RUNNING or (chapter == 4 and World.biome == Biomes.SNOW): return {}
	var target := ""
	var distance := REACH
	for key in stations:
		if not available(key) or _world_task(key): continue
		var d := where.distance_to(pos(key))
		if d < distance:
			target = key
			distance = d
	if can_swap_cargo() and where.distance_to(action_point("@cargo")) < REACH and target == "": target = "@cargo"
	if chapter == 3 and stage in [1,2] and not runners.is_empty() and target == "" and where.distance_to(runners[0]) < REACH: target = "@sled"
	if target == "": return {}
	var at := action_point(target)
	return {"kind":"flight_station","key":target,"cell":World.world_to_cell(at),"pos":at,"node":marker,"label":action_label(target)}


func can_swap_cargo() -> bool:
	return chapter == 4 and World.biome == Biomes.MEADOW and Game.voyage.countdown < 0 and Game.voyage.flight < 0 and result == Result.RUNNING


func action_point(key: String) -> Vector2:
	if key == "@cargo": return World.cell_to_world(Game.voyage.rocket_cell+Vector2i(-5,0))
	if key == "@sled": return runners[0] if not runners.is_empty() else Vector2.INF
	return pos(key)


func action_label(key: String) -> String:
	if key == "@cargo": return "Поменять последний ящик"
	if key == "@sled": return "Отпустить тормоз" if brake else "Закрепить сани"
	return str(stations[key].label)


func mechanism(key: String) -> String:
	if key == "@cargo" or (key == "crate" and replay_loadout): return "kit"
	if key == "@sled": return "sled"
	if key == "prints": return "trail"
	if key == "unload": return "shunt"
	if key == "hull": return "stow"
	if stations[key].kind == "cross":
		if cargo == "bridge": return "deck" if key == "cross1" else "deck_far"
		return "gallery" if key == "cross1" else "gallery_far"
	return stations[key].kind


func open_station(key: String) -> void:
	opened = key
	open_version = revision
	desk.show_station()


func close_station() -> void:
	opened = ""
	if is_instance_valid(desk): desk.hide()


func station_version(key: String) -> int:
	return int(station_versions.get(key,0))


func press(button: int) -> void:
	if opened == "": return
	if puppet:
		var command := {"id":id,"key":opened,"rev":station_version(opened),"button":button,"stage":stage}
		Net.send_on(2,NetCodec.Msg.MISSION,NetCodec.encode_mission(command),1)
	else:
		operate(Game.player,opened,button,station_version(opened),stage)


func operate(hero, key: String, button: int, rev: int, at_stage: int) -> void:
	if puppet or result != Result.RUNNING or not is_instance_valid(hero) or hero.dead or rev != station_version(key) or at_stage != stage: return
	if key == "@cargo":
		if not can_swap_cargo(): return
	elif key == "@sled":
		if chapter != 3 or not stage in [1,2]: return
	elif not available(key) or _world_task(key): return
	if hero.global_position.distance_to(action_point(key)) > REACH+8: return
	var kind := mechanism(key)
	if button < 0 or button >= Instrument.options(kind).size(): return
	var v: Dictionary = controls.get(key,{})
	revision += 1
	station_versions[key] = revision
	controls[key] = v
	if (kind == "load" or key == "unload") and (runners.is_empty() or Vector2(runners[0]).distance_to(pos(key)) > REACH):
		v["note"] = "Сани ещё далеко. Вернись к полозьям и подведи их к метке."
	elif kind == "trial" and trial_live:
		v["note"] = "Тень ещё на площадке. Выйди к ней."
	elif Instrument.operate(kind,v,button):
		if kind == "kit": cargo = "bridge" if int(v.n) == 1 else "light"
		if key == "@sled": brake = not brake
		elif key == "trial":
			trial_live = true
			var made := Threat.spawn_phantom("echo",pos("west"),{})
			trial_enemy = made.front() if not made.is_empty() else null
		else:
			if key != "@cargo": found[key] = true
			if key == "glass": hero.inv.add(IDs.I.GLASS,1)
			_effect(key)
		controls.erase(key)
		ack[int(hero.peer_id)] = [key,revision]
		if opened == key: close_station()
		evaluate()
		_schedule_checkpoint()
	if Net.is_host(): send_state()
	if opened != "": desk.refresh()


func _effect(key: String) -> void:
	match key:
		"loft":
			var end: Vector2i = positions.card
			for j in range(2,22,2):
				var t := end+Vector2i(j,j)
				CampaignBase.fill(t.x-1,t.y-1,t.x+1,t.y,IDs.T.AIR)
				CampaignBase.fill(t.x-1,t.y+1,t.x+1,t.y+1,IDs.T.PANEL)
		"sled": brake = false
		"bridge","gate":
			_span(-38,key=="gate")
			_span(-46,key=="gate")
		"cross1": _span(-38,cargo=="light")
		"cross2": _span(-46,cargo=="light")
		"ember": runners = [pos("ember"),pos("ember")+Vector2(14,0),pos("ember")+Vector2(26,0)]
		"hull":
			Game.voyage.rocket_cell = positions.hull
			Game.voyage.rocket_build = 1.0
			Game.voyage.loaded_for = Biomes.SNOW
			Game.voyage._sync_rocket_node()


func _surface_pos(x: float) -> Vector2:
	var col := clampi(floori(x/World.TILE),1,World.W-2)
	if chapter == 3 and absi(col-Vector2i(positions.hull).x) <= 5:
		return Vector2(x,pos("hull").y)
	var y := World.surface[col]
	for row in range(maxi(1,y-3),mini(World.H-1,y+7)):
		if World.is_solid_cell(Vector2i(col,row)):
			return Vector2(x,row*World.TILE-8)
	return Vector2(x,y*World.TILE-8)


func _move_runners(dt: float) -> void:
	if runners.is_empty() or (chapter == 3 and brake) or (chapter == 5 and (stage != 2 or found.has("home"))): return
	for i in runners.size():
		var p: Vector2 = runners[i]
		var aim := Vector2.INF
		var reach := PARTY_REACH
		for h in heroes():
			if bool(h.get("server_ghost")): continue
			var d := p.distance_to(h.global_position)
			if d < reach:
				reach = d
				aim = h.global_position
		if aim == Vector2.INF: continue
		var spacing := 9.0 + i*9.0
		if absf(aim.x-p.x) > spacing:
			var speed := 62.0 if chapter == 5 else (67.0 if found.has("coal") or found.has("lens") else 90.0)
			runners[i] = _surface_pos(move_toward(p.x,aim.x-signf(aim.x-p.x)*spacing,speed*dt))


func on_tick(dt: float) -> void:
	if chapter == 2: _radio_tick()
	if chapter == 4 and stage == 1 and not found.has("defend") and _fortified():
		found.defend = true
		_schedule_checkpoint()
	_move_runners(dt)
	if trial_live and (not is_instance_valid(trial_enemy) or trial_enemy.is_queued_for_deletion()):
		trial_live = false
		found.trial = true
		_schedule_checkpoint()
	if chapter == 4 and stage == 3 and World.biome != Biomes.SNOW:
		var fuel: float = Game.voyage.fuel
		if raid_step < 2 and fuel >= [0.35,0.72][raid_step]:
			raid_step += 1
			Game.voyage._spawn_raid(1,1)
			announce("Тени на площадке","Рой у эстакады!" if raid_step==1 else "Прикрой дверь в кабину!",pos("east") if raid_step==1 else pos("land"))
	if chapter == 5 and stage == 2 and not found.has("home") and _count("home").x >= 3:
		found.home = true
		_schedule_checkpoint()


func _enter(i: int) -> void:
	super(i)
	_schedule_checkpoint()


func evaluate() -> void:
	var previous_goals := goals
	super()
	if opened == "@journal" and goals != previous_goals:
		desk.refresh()


func outro() -> String:
	var message := str(book.outro)
	if chapter in [3,4,5]:
		message += " Твой груз — %s." % ("два мостовых пролёта" if cargo == "bridge" else "фонари для галереи")
	return message


func _story() -> Dictionary:
	# Quantise moving followers for the shared snapshot. Avoid a packet per physics frame.
	var points := []
	for p in runners: points.append(Vector2(p).snapped(Vector2(8,8)))
	return {"f":found.keys(),"c":controls,"r":revision,"k":cargo,"p":points,"b":brake,"w":raid_step,"vers":station_versions,"ack":ack,"again":replay_loadout}


func _read_story(d: Dictionary) -> void:
	found.clear()
	for key in d.get("f",[]): found[key] = true
	controls = d.get("c",{}).duplicate(true)
	cargo = str(d.get("k",cargo))
	replay_loadout = bool(d.get("again",false))
	runners = d.get("p",[]).duplicate()
	brake = bool(d.get("b",true))
	revision = int(d.get("r",0))
	station_versions = d.get("vers",{}).duplicate()
	ack = d.get("ack",{}).duplicate()
	raid_step = int(d.get("w",0))


func state() -> Dictionary:
	var d := super()
	d["post"] = _story()
	return d


func apply_state(d: Dictionary) -> void:
	if d.has("post"): _read_story(d.post)
	var prev := result
	super(d)
	if result == Result.WON and prev != result and chapter in [3,4]: _write_cargo()
	if opened != "":
		var last: Array = ack.get(Net.my_id(),[])
		var accepted: bool = last.size()==2 and last[0]==opened and int(last[1])>open_version
		if accepted or (not opened.begins_with("@") and not available(opened)) or result != Result.RUNNING: close_station()
		else: desk.refresh()


func _write_cargo() -> void:
	var cfg := ConfigFile.new()
	cfg.load(Profile.default_path())
	cfg.set_value("post_route","cargo",cargo)
	cfg.save(Profile.default_path())


func _checkpoint_path() -> String:
	return "user://flight_%s_%s%s.sav" % ["host" if Net.is_host() else "solo",id,TestEnv.suffix()]


func resume_checkpoint() -> void:
	active_run = true
	var path := _checkpoint_path()
	if not FileAccess.file_exists(path): return
	var d := Save.decode(FileAccess.get_file_as_bytes(path))
	if d.get("chapter","") != id or not d.has("post"): return
	if not Save.apply(d): return
	Game.mission = self
	_read_story(d.post)
	_t_begin = Game.game_time - float(d.get("elapsed",0.0))
	deaths = int(d.get("deaths",0))
	_enter(clampi(int(d.get("episode",0)),0,book.episodes.size()-1))
	say("Мы вернулись к записи в путевом журнале.")


func _schedule_checkpoint() -> void:
	if not active_run or checkpoint_pending or puppet or result != Result.RUNNING: return
	checkpoint_pending = true
	_checkpoint.call_deferred()


func _checkpoint() -> void:
	checkpoint_pending = false
	if result != Result.RUNNING or Game.mission != self or not is_inside_tree(): return
	var d := Save.gather()
	d.merge({"chapter":id,"episode":stage,"post":_story(),"deaths":deaths,"elapsed":Game.game_time-_t_begin})
	var path := _checkpoint_path()
	var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file == null: return
	file.store_buffer(Save.encode(d))
	file.close()
	if DirAccess.rename_absolute(path+".tmp",path) != OK: push_warning("Не удалось записать путевой журнал")


func win() -> void:
	if result == Result.RUNNING:
		if chapter in [3,4]: _write_cargo()
		if FileAccess.file_exists(_checkpoint_path()): DirAccess.remove_absolute(_checkpoint_path())
	super()
