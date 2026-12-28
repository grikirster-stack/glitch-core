extends Mission

const ScriptBook = preload("res://scripts/campaign/flight_script.gd")
const Instrument = preload("res://scripts/campaign/flight_instrument.gd")
const REACH := 48.0
## Ведомые (сани, котики) идут за проводником не дальше PARTY_REACH. Раньше — 135 px и
## 62–90 px/с при шаге героя 168: сани отставали за пару секунд, и ребёнок тащил их
## триста клеток вдвое медленнее своей ходьбы (аудит 2026-12 § 10). Теперь они чуть
## медленнее шага: ведёшь, а не ждёшь, но спринтом всё ещё можно убежать.
const PARTY_REACH := 220.0
const SLED_SPEED := 150.0
const SLED_LOADED_SPEED := 132.0
const CREW_SPEED := 136.0
const CATCH_UP_SPEED := 190.0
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
var trial_left := 0.0
## Пробная тень выходит в стольких клетках от героя и живёт не дольше TRIAL_SEC.
const TRIAL_AWAY := 15
const TRIAL_SEC := 30.0
## Пробная тень — проба, а не засада (#1456): добегала за полторы секунды и била по 24 —
## котик падал за три-четыре секунды, пока плашка «Пробная тень» ещё закрывала середину
## экрана. Она идёт медленнее и бьёт втрое слабее; тени на заправке — прежние.
const TRIAL_DMG := 8.0
const TRIAL_PACE := 0.6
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
	# «Ночь на стартовой площадке» начинается под вечер и ждёт: ночь наступает вместе с
	# заправкой (Voyage._start_fueling, _enter снимает удержание). Раньше время шло само с
	# утра: глава про ночь начиналась днём, а закат приходил посреди головоломки с дугами.
	# Чуть раньше сумерек: в сумерках HUD ведёт отсчёт «НОЧЬ ЧЕРЕЗ 12 с», а время стоит.
	start_time = 0.32 if chapter != 4 else Balance.DUSK_START - 0.015
	hold_time = start_time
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


## Строки «Первого рейса» говорит рассказчик: Бабушка Мурлыка — героиня первой главы
## («МУРЛЫКА: Бабушка Мурлыка зовёт тебя к столу»), а в Снегу её и вовсе нет.
func voice() -> String:
	return ""


func pos(key: String) -> Vector2:
	# Починил настил в кладовой — сумку подтянули по нему: карточку берут тут же. Раньше
	# настил строил ступени к островку в шестидесяти клетках отсюда, и стрелка вела в небо.
	if key == "card" and found.has("loft") and not found.has("vine"): key = "loft"
	return World.cell_to_world(positions[key]) if positions.has(key) else Vector2.INF


func kit() -> Array:
	if chapter == 2: return [[IDs.I.COPPER_ORE,6],[IDs.I.COAL,15],[IDs.I.STONE,8]]
	if chapter == 4:
		return [[IDs.I.STEEL_WALL,6],[IDs.I.LAMP,2],[IDs.I.MIRROR,3],[IDs.I.COAL,12],[IDs.I.COPPER_ORE,12],[IDs.I.CRYSTAL,12],[IDs.I.MIXER,1]]
	return [[IDs.I.LAMP,3],[IDs.I.STONE,16]]


func build() -> void:
	_map_positions()
	replay_loadout = chapter == 5 and Profile.load_or_create().campaign_done.has(id)
	var cfg := ConfigFile.new()
	if Profile.fetch(cfg, Profile.default_path()) == OK:
		cargo = str(cfg.get_value("post_route","cargo","bridge"))
	# Сначала все лестницы, потом площадки на земле: площадка под чужой лестницей остаётся
	# проходимой (ступени она не сносит), а лестница не замуровывает станцию.
	var grounded: Array = []
	for s in book.spots:
		var c: Vector2i = positions[s.key]
		if chapter == 1 and s.key in ["vine","card","scope"] and World.village_cell.x >= 0: continue
		if chapter == 2 and s.key in ["eaves","workshop","receive"]: continue   # двор строит _radio_yard
		if int(s.height) > 0:
			# Лестница к маяку — когда станция откроется (_raise_stairs).
			if not _late_stairs(s.key): _stairs(c, _toward_start(c))
		else: grounded.append(c)
	for c in grounded: _pocket(c)
	if chapter == 3:
		runners = [pos("sled")]
		var pad: Vector2i = positions.hull
		CampaignBase.fill(pad.x-5,pad.y-12,pad.x+8,pad.y,IDs.T.AIR)
		CampaignBase.fill(pad.x-5,pad.y+1,pad.x+8,pad.y+1,IDs.T.STONE)
		_clear_vents(Rect2i(pad.x-5,pad.y-12,14,13))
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


## Площадка ангара легла на лагерь высадки, а у лагеря — вентиляция теней (World: cx − 13).
## Она стояла ровно на метке разгрузки: тёмная решётка закрывала ящик станции, и у «ангара»
## ребёнок видел дыру, из которой ночью лезут тени (#1443). В ангаре вентиляции нет.
func _clear_vents(area: Rect2i) -> void:
	for v in World.vents.duplicate():
		if area.has_point(v): World.vents.erase(v)


## Лестницы к маяку и посту сигнала (глава 5) строятся, когда станция открылась (#1468). Со
## старта главы четыре лестницы стояли разом, и между базой и котельной Тиши висел лес
## бревенчатых ступеней: котик падал с них (−36 здоровья по дороге) и у пруда оказывался
## заперт крыльцами ступеней. Лестница соединяет свою площадку с землёй — открылась станция,
## лестница выросла; та, что уже не нужна, дальнейшему пути не мешает.
const LATE_STAIRS := {5: ["stair","ridge","beacon","reply"]}
var stairs_built := {}


func _late_stairs(key: String) -> bool:
	return key in LATE_STAIRS.get(chapter, [])


func _raise_stairs() -> void:
	for key in LATE_STAIRS.get(chapter, []):
		if stairs_built.has(key) or not stations.has(key) or not available(key): continue
		stairs_built[key] = true
		var c: Vector2i = positions[key]
		_stairs(c, _toward_start(c))
		_lift_heroes()


## Лестница выросла там, где стоял герой, — он стоит на ней, а не в брёвнах.
func _lift_heroes() -> void:
	for h in heroes():
		if not is_instance_valid(h): continue
		for i in 12:
			var cell := World.world_to_cell(h.global_position)
			if not World.is_solid_cell(cell) and not World.is_solid_cell(cell+Vector2i(0,-1)): break
			h.global_position.y -= World.TILE


## Ступени к станции на высоте — брёвна: в деревне и в «Снегу» это мостки, а не плиты руин.
const STEP_TILE := IDs.T.LOG
const STEPS_MAX := 30
const STEP_HEADROOM := 2
const STEP_PORCH_MAX := 8


## В какую сторону спускать лестницу: к старту главы. Раньше — всегда на запад, и к станции
## западнее старта («крыша» главы 1, «вывеска» главы 2) герой приходил под нависающий верх.
func _toward_start(c: Vector2i) -> int:
	return 1 if c.x < start_x else -1


## Лестница от площадки станции c в сторону side (−1 — запад, 1 — восток) до самой земли.
## Ступень — две клетки, шаг — три вбок и две вниз, над зазором между ступенями — воздух на
## прыжок, и под лестницей проходят в полный рост. Прежние плиты шли внахлёст и на высоте
## головы перегораживали тропу: в «Снегу» из-под них выкапывались (аудит 2026-12 § 10).
## Под зазором — край следующей ступени (_step): оступился — упал на две клетки, а не до земли.
## Длину задаёт рельеф, а не высота станции: на склоне короткая лестница висела в воздухе.
## deck = false — площадку не трогать (радиодвор стоит на своём полу).
func _stairs(c: Vector2i, side: int, deck: bool = true) -> void:
	if deck:
		CampaignBase.fill(c.x-1,c.y-1,c.x+1,c.y,IDs.T.AIR)
		CampaignBase.fill(c.x-1,c.y+1,c.x+1,c.y+1,STEP_TILE)
		# Бортик на дальнем краю: лестница лежит на тропе, и по ней, как по горке, заходят
		# на площадку, а с другого края — обрыв в десять клеток (−24 здоровья, плейтест).
		var edge := c.x - side*2
		if edge > 2 and edge < World.W-3:
			CampaignBase.fill(edge,c.y-1,edge,c.y-1,IDs.T.AIR)
			CampaignBase.fill(edge,c.y,edge,c.y+1,STEP_TILE)
	for k in range(1,STEPS_MAX):
		var near := c.x + side*3*k
		var far := near + side
		var row := c.y + 1 + 2*k
		if mini(near,far) < 2 or maxi(near,far) > World.W-3 or row > World.H-4: break
		# Земля: дальше ступень легла бы в грунт, с предыдущей на неё просто сходят.
		if World.is_solid_cell(Vector2i(near,row)) or World.is_solid_cell(Vector2i(far,row)): break
		_step(near, far, row, side)
	if deck: _porch_approach(c, side)


## Под низкой ступенью — крыльцо до земли (_step), и со стороны площадки на него было не
## подняться: над подходом к крыльцу нависает то, что выше, — у первой ступени край площадки,
## у следующих дальний край ступени над ней. Котик ростом 22 px, для подъёма на две клетки ему
## нужно 54 px над лапами, а под нависающим бревном их 48: прыжок упирается в него головой.
## В главе 5 из долины у маяка было не вернуться к почте (#1489, крыльцо первой ступени) и не
## подняться к телескопу (крыльцо второй) — только копать. Нависающую клетку снимаем, а если с
## земли до крыльца выше двух клеток — у крыльца ступень из брёвен: с земли на неё и с неё на
## крыльцо не выше двух клеток, над головой воздух. Сверху в этот проход падают без урона.
func _porch_approach(c: Vector2i, side: int) -> void:
	for k in range(1, STEPS_MAX):
		var row := c.y + 1 + 2*k           # ряд ступени k
		var gap := c.x + side*(3*k - 1)    # её край со стороны площадки
		var inner := gap - side            # подход к крыльцу; над ним — площадка или ступень k − 1
		if inner < 2 or inner > World.W-3 or World.get_tile(gap, row) != STEP_TILE: return
		if World.get_tile(gap, row+1) != STEP_TILE: continue           # ступень висит — не крыльцо
		if World.is_solid_cell(Vector2i(inner, row-1)): continue       # подхода нет: там крыльцо выше
		if World.get_tile(inner, row-2) == STEP_TILE: World.set_tile(inner, row-2, IDs.T.AIR)
		var ground := _ground_below(inner, row)
		if ground - row <= 2: continue     # подъём не выше двух клеток — ступень не нужна
		for y in range(maxi(row+1, ground-2), ground):
			World.set_tile(inner, y, STEP_TILE)


## Одна ступень: место для прыжка над ней и над зазором, потом сами брёвна — и под зазором тоже.
## Раньше зазор был открыт до земли: кто сошёл с площадки или ступени не там, падал до десяти
## клеток (−24 здоровья, аудит 2026-12 § 10, «Падение с площадок»). Теперь ступень на клетку
## шире — под зазором: падение на две клетки, без урона. Прыжку на ступень выше это не мешает:
## над зазором по-прежнему воздух.
## Низкая ступень (_step_blocks) становится крыльцом: под ней брёвна
## до самого грунта. Под висящей низко на подъёме не подпрыгнуть — голова упирается в бревно,
## и склон у пруда в «Снегу» оказывался заперт; через крыльцо перелезают с любой стороны.
func _step(near: int, far: int, row: int, side: int) -> void:
	var gap := near - side
	CampaignBase.fill(mini(gap,far),row-4,maxi(gap,far),row-1,IDs.T.AIR)
	CampaignBase.fill(mini(gap,far),row,maxi(gap,far),row,STEP_TILE)
	if not _step_blocks(mini(gap,far), maxi(gap,far), row): return
	for x in [gap, near, far]:
		for y in range(row+1, mini(_ground_below(x, row), row + STEP_PORCH_MAX)):
			World.set_tile(x, y, STEP_TILE)


## Мешает ли ступень идущему под ней: над самой высокой землёй под ступенью и рядом с ней
## должно остаться две клетки — рост героя. Тогда и на уступ под ступенью запрыгнуть можно:
## с нижней земли до бревна на высоту уступа больше.
func _step_blocks(left: int, right: int, row: int) -> bool:
	var top := World.H
	for x in range(left-1, right+2): top = mini(top, _ground_below(x, row))
	return top - row - 1 < STEP_HEADROOM


## Первая твёрдая клетка под row в столбце x (край мира — тоже «земля»).
func _ground_below(x: int, row: int) -> int:
	var y := row + 1
	while y < World.H-1 and not World.is_solid_cell(Vector2i(x,y)): y += 1
	return y


## Площадка станции на земле: три клетки пола и два ряда воздуха над ним. Ступени чужой
## лестницы остаются на месте.
func _pocket(c: Vector2i) -> void:
	for x in range(c.x-1,c.x+2):
		for y in [c.y-1,c.y]:
			if World.get_tile(x,y) != STEP_TILE: World.set_tile(x,y,IDs.T.AIR)
		if World.get_tile(x,c.y+1) != STEP_TILE: World.set_tile(x,c.y+1,IDs.T.STONE)


func _radio_yard() -> void:
	for key in ["eaves","workshop","receive"]:
		var c: Vector2i = positions[key]
		# The forward line has two existing mirrors. The return line has an empty socket.
		CampaignBase.fill(c.x-3,c.y-4,c.x+5,c.y,IDs.T.AIR)
		CampaignBase.fill(c.x-3,c.y+1,c.x+5,c.y+1,IDs.T.PANEL)
		# Двор на высоте («вывеска» над крышей): лестница от края его пола, со стороны старта.
		if int(stations[key].height) > 0:
			var side := _toward_start(c)
			_stairs(Vector2i(c.x + (4 if side > 0 else -2), c.y), side, false)
		var source := c+Vector2i(-3,0)
		var upper := c+Vector2i(0,-2)
		CampaignBase.put("Burner",source,{"dir":0})
		# Зеркала двора не снять, но крутить их — задача главы: без turn_free игрок слышал
		# «Это часть базы — её не поворачивают», и глава не проходилась (аудит 2026-12 § 10).
		for at in ([upper] if key == "receive" else [c, upper]):
			var mirror := CampaignBase.put("Mirror",at,{"dir":1})
			if mirror != null: mirror.turn_free = true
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
		_told("forge")
		_schedule_checkpoint()
	for key in radio_cells:
		if available(key) and World.beams.color_at(radio_cells[key]) != 0:
			found[key] = true
			_told(key)
			_schedule_checkpoint()


## Где разломы на пути саней и котиков. В главе 3 — западнее Мурграда: раньше ямы резали
## площадь у фонтана, и он вместе с деревом повисал над провалом.
func _crossings() -> Array:
	return [-54,-61] if chapter == 3 else [-38,-46]


func _cut_crossings() -> void:
	for dx in _crossings():
		var x: int = start_x+dx
		var y := World.surface[x]
		CampaignBase.fill(x-2,y-2,x+2,y+3,IDs.T.AIR)
		CampaignBase.fill(x-2,y+4,x+2,y+4,IDs.T.STONE)


func _span(dx: int, lower: bool) -> void:
	var x := start_x+dx
	var west := _ground_below(x-4, World.surface[x-4]-5)
	var east := _ground_below(x+4, World.surface[x+4]-5)
	if absi(west-east) > 1:
		_ramp(x, west, east, lower)
		return
	var y := World.surface[x] + (2 if lower else 0)
	CampaignBase.fill(x-3,y-2,x+3,y-1,IDs.T.AIR)
	CampaignBase.fill(x-3,y,x+3,y,IDs.T.PANEL)
	if lower:
		World.set_tile(x-3,y,IDs.T.LIGHT_CRYSTAL)
		World.set_tile(x+3,y,IDs.T.LIGHT_CRYSTAL)


## Переход на склоне («Снег»): берега трещины на разной высоте, и ровный мост упирался
## в стену под площадкой станции — герой вёл котиков домой и не мог выйти наверх.
## Мост идёт ступеньками по клетке от берега к берегу, над каждой — три клетки воздуха.
func _ramp(x: int, west: int, east: int, lamps: bool) -> void:
	for i in range(-3,4):
		var row := roundi(lerpf(float(west),float(east),float(i+3)/6.0))
		CampaignBase.fill(x+i,row-3,x+i,row-1,IDs.T.AIR)
		World.set_tile(x+i,row,IDs.T.LIGHT_CRYSTAL if lamps and absi(i) == 3 else IDs.T.PANEL)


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


## Подсказка под карточкой: куда идти и что нажать. Раньше у половины станций она была одна
## на всех — «Метка указывает место. Подойди и нажми E.»
# i18n: таблица
const INSTRUCTION := {
	"table": "Бабушка Мурлыка стоит рядом. Подойди к ней и нажми E.",
	"shutter": "Иди за стрелкой к кузнице Рыжика. У окна со ставней нажми E.",
	"puddle": "Иди за стрелкой к луже на дороге. Нажми E.",
	"card": "Сумка рядом. Подойди к ней и нажми E.",
	"scope": "Телескоп стоит на островке в небе. Лезь по лиане у фонтана: держи W.",
	"ryzh": "Рыжик ждёт у почты. Подойди к нему и нажми E.",
	"probe": "Иди за стрелкой к пульту почты. Нажми E.",
	"glass": "Иди за стрелкой в сортировочную, к посылкам. Нажми E.",
	"forge": "Открой рюкзак (Tab). Нажми «Медный слиток» два раза, потом «Зеркало». Медь про запас — в сундуке рядом.",
	"receive": "Иди за стрелкой к лучу «обратно». Возьми своё зеркало в лапу и поставь на пустое место у метки.",
	"call": "Обе лампы горят! Иди за стрелкой к почте и нажми E.",
	"crew": "Почта Снега отвечает. Иди за стрелкой и нажми E.",
	"fault": "Почта Снега отвечает. Иди за стрелкой и нажми E.",
	"manifest": "Иди за стрелкой на склад. Нажми E.",
	"order": "Доска с заказами рядом. Подойди и нажми E.",
	"sled": "Иди за стрелкой к саням. Нажми E.",
	"coal": "Веди сани за стрелкой к углю. У метки нажми E.",
	"tracks": "Иди за стрелкой к полке, где лежала линза. Нажми E.",
	"lens": "Веди сани за стрелкой в сад Мятки. У метки нажми E.",
	"unload": "Веди сани за стрелкой к ангару. У метки нажми E.",
	"kit": "Иди за стрелкой к ящикам у ангара. Нажми E.",
	"hull": "Иди за стрелкой к котолёту. Нажми E.",
	"shield": "Пульт щита стоит у котолёта. Подойди и нажми E.",
	"west": "Иди за стрелкой к краю площадки. У метки нажми E.",
	"east": "Иди за стрелкой и залезь на уступ. У метки нажми E.",
	"trial": "Иди за стрелкой к пульту. Нажми E.",
	"arcs": "Возьми топливо в лапу и нажми E у горелки. Уголь — красный, медь — зелёный, кристалл — синий.",
	"crate": "Ящик с оранжевой лентой рядом. Подойди и нажми E.",
	"prints": "Иди за стрелкой по следам. У метки нажми E.",
	"iva": "Иди за стрелкой дальше в лес. Нажми E рядом с Ивой.",
	"pipe": "Иди за стрелкой к крыльцу почты. Нажми E.",
	"tisha": "Иди за стрелкой к котельной за прудом. Нажми E рядом с Тишей.",
	"cross1": "Иди за стрелкой к трещине, к первой ленточке. Нажми E.",
	"cross2": "Иди за стрелкой ко второй ленточке. Нажми E.",
	"ember": "Переход готов! Иди за стрелкой к Угольку и нажми E.",
	"stove": "Иди за стрелкой к печке на почте. Нажми E.",
	"beacon": "Маяк стоит на высокой площадке. Поднимись к нему и нажми E.",
	"reply": "Телескоп стоит на площадке у почты. Поднимись и нажми E.",
}


func _instruction(key: String) -> String:
	if key in ["fuel","land","home","defend"]: return stations[key].text
	return String(INSTRUCTION.get(key,"Иди за стрелкой. У метки нажми E."))   # i18n: таблица


## Дело сделано — Бабушка говорит, что из этого вышло (ScriptBook.AFTER).
func _told(key: String) -> void:
	var after := String(stations[key].after) if stations.has(key) else ""
	if after != "": say(after)


## Текст в окне станции на языке игрока. У перехода через трещину он свой для моста и для
## фонарей: хвост — отдельная целая фраза.
func station_text(key: String) -> String:
	if not stations.has(key): return ""
	var text := tr(String(stations[key].text))
	if stations[key].kind == "cross":
		text += tr(" У тебя складной мост: поставь опоры и балки.") if cargo == "bridge" else tr(" У тебя фонари: впереди тёмный ход, освети его повороты.")
	return text


## Надпись на единственной кнопке станции ("" — обычная).
func button_label(key: String) -> String:
	# Кнопка саней называет то же действие, что заголовок окна (#1439): из таблицы пульта
	# всегда шло «Отпустить тормоз», и у едущих саней кнопка обещала отпустить отпущенное.
	if key == "@sled": return "Отпустить тормоз" if brake else "Закрепить сани"   # i18n: таблица
	return String(stations[key].button) if stations.has(key) else ""


## Что записано в журнале о сделанном: итог, а у разговора — сама реплика (на языке игрока).
func record(key: String) -> String:
	var after := String(stations[key].after)
	return tr(after) if after != "" else tr(String(stations[key].text))


## Облик котика станции — один и тот же у метки, в окне и в отряде. Уголёк — тот самый
## разведчик из Мурграда (Village.SCOUT), Бабушка и Рыжик — жители деревни.
const CREW_LOOK := {"iva": 0x8642, "tisha": 0xb652}


func look_of(key: String) -> int:
	match key:
		"table": return Village.npc_look(Village.ELDER)
		"ryzh": return Village.npc_look(Village.SMITH)
		"ember": return Village.npc_look(Village.SCOUT)
	return int(CREW_LOOK.get(key,absi(key.hash()) & 0xffff))


func _icon(key: String) -> int:
	match stations[key].kind:
		"beam","beam_short","beam_return","forge": return IDs.I.MIRROR
		"load":
			# Значок груза шага (#1446): у линзы был уголь, у разгрузки — тоже.
			if key == "lens": return IDs.I.LENS
			return IDs.I.CHEST if key == "unload" else IDs.I.COAL
		"fuel","stove": return IDs.I.COAL
		"arcs": return IDs.I.RAINBOW_CORE
		"kit","deck","sled","hull": return IDs.I.CHEST
		_: return IDs.I.LAMP


func live_hint() -> String:
	if id == "post_cargo" and stage == 1:
		if found.has("timber"): return "Балки у тебя. Иди за стрелкой к ямам и построй мост: нажми E."   # i18n: таблица
		if found.has("drain"): return "Вода ушла. Иди за стрелкой к нижним воротам и нажми E."   # i18n: таблица
	if id == "post_cargo" and stage in [1,2] and _party_lost():
		return "Сани стоят на тормозе. Вернись к ним и нажми E." if brake else "Сани отстали. Вернись к ним — они поедут за тобой."   # i18n: таблица
	if id == "post_snow" and stage == 2 and not found.has("home") and _party_lost():
		return "Котики отстали. Вернись к ним — они пойдут за тобой."   # i18n: таблица
	if id == "post_launch" and trial_live:
		# Слова мыши и клавиш: подсказку собирает хост, а читают её и с телефона — там её
		# переводит показ (HUD.device_words).
		return "Тень рядом! Щёлкай по ней — бей лапой. Импульс (Q) её оглушит."   # i18n: таблица
	if id == "post_launch" and stage == 2:
		var next_arc := _arcs_hint()
		if next_arc != "": return next_arc
	if id == "post_radio" and stage == 1:
		var mirrors := _radio_hint()
		if mirrors != "": return mirrors
	return super()


## У двора с зеркалами: как их крутить. Ребёнок стоял перед зеркалом и не знал кнопки —
## подсказка главы говорила только «поверни зеркала».
func _radio_hint() -> String:
	var hero = lead()
	if hero == null: return ""
	var here: Vector2 = hero.global_position
	if not _achieved("eaves|workshop"):
		for key in ["eaves","workshop"]:
			if here.distance_to(pos(key)) < YARD_NEAR: return RADIO_TURN
	elif found.has("forge") and not found.has("receive") and here.distance_to(pos("receive")) < YARD_NEAR:
		if World.machines.has(positions.receive): return RADIO_TURN
		return "Возьми своё зеркало в лапу и поставь на пустое место у метки."   # i18n: таблица
	return ""


## Подсказка у зеркал — целой строкой-ключом: её собирает хост, а переводит показ (HUD), и
## на телефоне слова мыши меняет HUD.device_words.
const RADIO_TURN := "Щёлкни по зеркалу правой кнопкой мыши — оно повернётся. Красный луч должен дойти до лампы."   # i18n: таблица


const YARD_NEAR := 150.0


## Какую дугу зажигать следующей и что для этого сделать с горелками прямо сейчас. Строку
## собирает хост из частей — на своём языке, его видят все разом (ADR-013 § 3.1.2: ключи вместо
## готовой строки — этап Л3). Раньше
## подсказка была одна на все шесть дуг («три пары сведи через смеситель»): горелка съедала
## всю стопку угля и четыре минуты светила красным, а про выключатель (E пустой лапой)
## ребёнку никто не говорил.
# i18n: таблица
const ARC_NAME := ["Красная дуга","Зелёная дуга","Синяя дуга","Жёлтая дуга = красный + зелёный",
	"Голубая дуга = зелёный + синий","Пурпурная дуга = красный + синий"]
## Что сделать с горелкой цвета: [включить, положить топливо, выключить] — целыми фразами,
## чтобы перевод не собирал их из слов («красную» — «the red one»).
# i18n: таблица
const FLAME := {
	Beams.R: ["включи красную", "положи уголь в пустую горелку", "выключи красную"],
	Beams.G: ["включи зелёную", "положи медь в пустую горелку", "выключи зелёную"],
	Beams.B: ["включи синюю", "положи кристалл в пустую горелку", "выключи синюю"],
}


func _arcs_hint() -> String:
	var want := -1
	for i in Game.ARC_ORDER:
		if (Game.arc_need() & (1 << i)) != 0 and (Game.core_arcs & (1 << i)) == 0:
			want = i
			break
	if want < 0: return ""
	var mask: int = Game.CORE_ARC_COLOR[want]
	var lit := 0
	var asleep := 0
	for c in World.machines:
		var m = World.machines[c]
		if not is_instance_valid(m) or String(m.kind) != "Burner": continue
		if bool(m.call("burning")): lit |= int(m.get("color"))
		else: asleep |= _burner_color(m)
	var steps := []   # подсказку друзья получают в state(): переводит тот, кто читает
	var switches := false
	for color in [Beams.R,Beams.G,Beams.B]:
		if (mask & color) == 0 or (lit & color) != 0: continue
		if (asleep & color) != 0:
			steps.append(Tr.word(FLAME[color][0]))
			switches = true
		else: steps.append(Tr.word(FLAME[color][1]))
	for color in [Beams.R,Beams.G,Beams.B]:
		if (lit & color) != 0 and (mask & color) == 0:
			steps.append(Tr.word(FLAME[color][2]))
			switches = true
	var arc: String = Tr.word(ARC_NAME[want])
	if steps.is_empty(): return Tr.pack("%s: свет уже идёт к ядру!", [arc])
	return Tr.pack("%s: %s%s.", [arc, Tr.join(steps), Tr.word(" (E пустой лапой)") if switches else ""])


## Чем заряжена негорящая горелка (маска Beams; 0 — пустая).
func _burner_color(m) -> int:
	if float(m.get("burn_left")) > 0.0 and int(m.get("color")) != 0: return int(m.get("color"))
	var stock: Array = m.get("fuel")
	return int(m.call("_color_of",int(stock[0][0]))) if not stock.is_empty() else 0


## Ведомые остались без проводника: до ближайшего героя дальше PARTY_REACH.
func _party_lost() -> bool:
	if runners.is_empty(): return false
	for p in runners:
		var alone := true
		for h in heroes():
			if Vector2(p).distance_to(h.global_position) <= PARTY_REACH: alone = false
		if alone: return true
	return false


func _point(task: String) -> Vector2:
	var hero = lead()
	if task == "home" and not runners.is_empty():
		for p in runners:
			if Vector2(p).distance_to(pos("home")) > 56 and hero != null and Vector2(p).distance_to(hero.global_position)>PARTY_REACH:
				return p
	if task == "land" and is_instance_valid(Game.voyage.rocket): return Game.voyage.rocket.door_pos()
	# Груз ждут у метки, а сани остались позади: стрелка ведёт к саням, не к пустой метке.
	if chapter == 3 and stations.has(task) and stations[task].kind == "load" and available(task) \
			and _party_lost() and Vector2(runners[0]).distance_to(pos(task)) > REACH:
		return runners[0]
	# Два равных пути — стрелка ведёт к ближнему (раньше всегда к первому в списке).
	var alternatives := task.split("|")
	var near := Vector2.INF
	var from: Vector2 = hero.global_position if hero != null else Vector2.ZERO
	for k in alternatives:
		if available(k) and (near == Vector2.INF or from.distance_squared_to(pos(k)) < from.distance_squared_to(near)): near = pos(k)
	if near != Vector2.INF: return near
	for k in alternatives:
		for dep in String(stations[k].prior).split(" ",false):
			if _achieved(dep): continue
			var step := _point(dep)
			if near == Vector2.INF or from.distance_squared_to(step) < from.distance_squared_to(near): near = step
	return near if near != Vector2.INF else pos(task.get_slice("|",0))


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
			# Дошли — значит дошли: после загрузки котики снова стоят на дороге, и второй раз их не ведут.
			if found.has("home"): return Vector2i(3,3)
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
			var tile := World.get_tile_v(c+Vector2i(dx,dy))
			if tile == IDs.T.STEEL_WALL: return true
			# Прожекторов в игре больше нет: в наборе главы лежали два, а поставить их было нельзя.
			# Кристалл в породе под площадкой теней не отгонит.
			if tile == IDs.T.LIGHT_CRYSTAL and dy <= 0: return true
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


## Надпись станции на языке игрока: заголовок окна станции и подпись цели у метки (HUD).
func action_label(key: String) -> String:
	if key == "@cargo": return tr("Поменять третий ящик")
	if key == "@sled": return tr("Отпустить тормоз") if brake else tr("Закрепить сани")
	# Набор уже выбран — его можно только поменять (#1446): «Выбери третий ящик» звал назад.
	if key == "kit" and found.has(key): return tr("Поменять третий ящик")
	return tr(str(stations[key].label))


func mechanism(key: String) -> String:
	if key == "@cargo" or (key == "crate" and replay_loadout): return "kit"
	if key == "@sled": return "sled"
	if key == "prints": return "trail"
	if key == "shield": return "guard"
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
		v["note"] = "Сани ещё далеко. Приведи их сюда и попробуй снова."   # i18n: таблица
	elif kind == "trial" and trial_live:
		v["note"] = "Тень ещё здесь. Прогони её!"   # i18n: таблица
	elif Instrument.operate(kind,v,button):
		if kind == "kit": cargo = "bridge" if int(v.n) == 1 else "light"
		if key == "@sled": brake = not brake
		elif key == "trial":
			trial_live = true
			trial_left = TRIAL_SEC
			var made := Threat.spawn_phantom("echo",_trial_spot(hero),{})
			trial_enemy = made.front() if not made.is_empty() else null
			# Днём эхо за 120 px героя не замечает и уходит вглубь: «проба» кончалась сама
			# собой, тени никто не видел. Тревога ведёт её к герою сразу.
			if is_instance_valid(trial_enemy):
				trial_enemy.alert = TRIAL_SEC
				trial_enemy.dmg = TRIAL_DMG
				trial_enemy.speed_mul *= TRIAL_PACE
			announce("Пробная тень","Тень идёт слева! Свет её гонит. Удар лапой — тоже.",_trial_spot(hero))   # i18n: таблица
		else:
			if key != "@cargo":
				found[key] = true
				_told(key)
			if key == "glass" and hero.inv.add(IDs.I.GLASS,1) > 0:
				ItemEntity.drop(IDs.I.GLASS,1,hero.global_position)   # рюкзак полон — стекло у лап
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
		"sled": brake = false
		"bridge","gate":
			for dx in _crossings(): _span(dx,key=="gate")
		"cross1": _span(_crossings()[0],cargo=="light")
		"cross2": _span(_crossings()[1],cargo=="light")
		"ember": runners = [pos("ember"),pos("ember")+Vector2(14,0),pos("ember")+Vector2(26,0)]
		"hull":
			Game.voyage.rocket_cell = positions.hull
			Game.voyage.rocket_build = 1.0
			Game.voyage.loaded_for = Biomes.SNOW
			Game.voyage._sync_rocket_node()


## Где выходит пробная тень: на площадке, слева от героя, в пределах экрана.
func _trial_spot(hero) -> Vector2:
	var pad: Vector2i = positions.arcs
	var col := clampi(World.world_to_cell(hero.global_position).x - TRIAL_AWAY, pad.x-14, pad.x+9)
	return World.cell_to_world(Vector2i(col, pad.y-1))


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
			var speed := CREW_SPEED if chapter == 5 else (SLED_LOADED_SPEED if found.has("coal") or found.has("lens") else SLED_SPEED)
			# Отстали больше чем на полпути до потери — догоняют: шагом ведомых не потерять,
			# убежать от них можно только бегом.
			if reach > PARTY_REACH*0.5: speed = maxf(speed,CATCH_UP_SPEED)
			runners[i] = _surface_pos(move_toward(p.x,aim.x-signf(aim.x-p.x)*spacing,speed*dt))


func on_tick(dt: float) -> void:
	if chapter == 2: _radio_tick()
	if LATE_STAIRS.has(chapter): _raise_stairs()
	if chapter == 4 and stage == 1 and not found.has("defend") and _fortified():
		found.defend = true
		_schedule_checkpoint()
	_move_runners(dt)
	if trial_live:
		trial_left -= dt
		var gone: bool = not is_instance_valid(trial_enemy) or trial_enemy.is_queued_for_deletion()
		# Проба не должна запирать главу: стена удержала тень TRIAL_SEC — защита сработала.
		if not gone and trial_left <= 0.0:
			trial_enemy.queue_free()
			gone = true
		if gone:
			trial_live = false
			found.trial = true
			say("Тень отступила. Защита держит!")   # i18n: таблица
			_schedule_checkpoint()
	if chapter == 4 and stage == 3 and World.biome != Biomes.SNOW:
		var fuel: float = Game.voyage.fuel
		if raid_step < 2 and fuel >= [0.35,0.72][raid_step]:
			raid_step += 1
			# Враги приходят по нарастающей: сначала новый враг один, потом оба вместе.
			if raid_step == 1:
				Game.voyage._spawn_raid(1,0)
				announce("Котик-ниндзя!","Он забыл своё имя и бросает звёздочки. Отбей звёздочку взмахом лапы!",pos("east"))   # i18n: таблица
			else:
				Game.voyage._spawn_raid(1,1)
				announce("Тени идут!","Тень и ниндзя у двери котолёта!",pos("land"))   # i18n: таблица
	if chapter == 5 and stage == 2 and not found.has("home") and _count("home").x >= 3:
		found.home = true
		_schedule_checkpoint()


func _enter(i: int) -> void:
	if chapter == 4 and i >= 3: hold_time = -1.0
	super(i)
	_schedule_checkpoint()


func evaluate() -> void:
	var previous_goals := goals
	super()
	if opened == "@journal" and goals != previous_goals:
		desk.refresh()


## Последние слова кампании ведут к истории свободной игры (docs/adr/0039-answer-me.md): игрок только
## что послал сигнал с маяка — и ему отвечают не только из Мурграда. Кто это, здесь не говорим; сам
## стук звучит под экраном итога (main._knock_below).
# TRANSLATORS: конец кампании; игрок выучил этот сигнал в первой главе; кто ответил снизу — загадка всей игры, её не раскрываем
const ANSWER_BELOW := "Тс-с… Слышишь? Тук, тук, ту-у-ук! Кто-то ответил тебе снизу, из-под снега. Но все трое греются у печки… Кто же это?"   # i18n: таблица


## Итог главы для экрана победы: уходит всем в state(), переводит тот, кто читает.
func outro_pack() -> String:
	var message := [Tr.word(str(book.outro))]
	if chapter in [3,4,5]:
		message.append(Tr.word(" Твой третий ящик — складной мост.") if cargo == "bridge" else Tr.word(" Твой третий ящик — фонари."))
	if chapter == 5:
		message.append("\n")
		message.append(Tr.word(ANSWER_BELOW))
	return Tr.join(message, "")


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
	Profile.fetch(cfg, Profile.default_path())
	cfg.set_value("post_route","cargo",cargo)
	Profile.store(cfg, Profile.default_path())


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
	say("Продолжаем с того места, где остановились.")   # i18n: таблица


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
