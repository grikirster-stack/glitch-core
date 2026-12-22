extends ScenarioBase
## Пушок-сосед и колокольчик (ADR-012, этап Д3б, docs/home-yard.md): первое задание — от котика,
## а не от экрана.
##  * Пушок дремлет на крыльце домика на ветке (рядом лиана), над ним «!»; колокольчик — на
##    столбике в арке у лианы; это узлы — клетки мира прежние;
##  * первая минута: от лианы к колокольчику — подсказка «позвонить», E — колокольчик качается,
##    Пушок просыпается и зовёт к себе; по лиане на крыльцо — подсказка «поговорить: Пушок-сосед»,
##    E — он просит яблочко;
##  * без яблока — подсказывает, где взять; яблоко в рюкзаке — метка «?»; E — яблоко уходит,
##    рыбки в кошелёк, дорога в Мурград (налево или направо — куда на самом деле); метки больше нет;
##  * дальше — подсказки занятий двора по кругу; второе яблоко рыбок не даёт;
##  * E жмут шесть раз за две секунды (запись ребёнка 21.12.2026) — реплика не пролистывается ни у
##    Пушка, ни у жителя Мурграда; принёс, что просили, — разговор идёт сразу;
##  * задание пишется в сохранение и идёт клиенту в пакете GLOBAL;
##  * Мурград в небе или под землёй — Пушок так и говорит;
##  * файл, записанный до двора: соседа и колокольчика не видно; глава и снег — их нет вовсе.

var _seed0: int = 0


func run() -> void:
	_seed0 = World.world_seed
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	World.yard_skip = false
	_make(_seed0)
	await wait(0.4)
	_layout()
	await _bell()
	await _climb_and_meet()
	_apple()
	_tips()
	await _mash()
	_saved()
	_ways()
	await _old_file()
	_other_worlds()
	World.village_force = -1
	World.yard_skip = false
	_make(_seed0)
	clear_input()
	Game.fish_in_scenario = false
	finish()


# ---------------------------------------------------------------- ПОМОЩНИКИ

func _at(x: int, h: int) -> Vector2i:
	return HomeYard.at(World.beacon_cell, x, h)


func _col() -> int:
	return World.world_to_cell(player.global_position).x - World.beacon_cell.x


func _height() -> float:
	return float(World.beacon_cell.y + 1) - player.foot_point().y / float(World.TILE)


func _make(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(s)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	player.hp = player.max_hp()


func _nb() -> YardNeighbour:
	return World.yard_neighbour


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.2)


## Идёт к столбцу x, как ребёнок: упёрся в панель или фонарь — прыгает. true — дошёл.
func _walk_to(x: int, timeout: float = 8.0) -> bool:
	var dir: int = -1 if _col() > x else 1
	var key: int = KEY_A if dir < 0 else KEY_D
	var t0: float = now()
	hold(key)
	while now() - t0 < timeout:
		var c: int = _col()
		if (dir < 0 and c <= x) or (dir > 0 and c >= x):
			break
		var ahead: Vector2 = player.global_position + Vector2(float(dir) * (Player.SIZE.x * 0.5 + 3.0), Player.SIZE.y * 0.25)
		if player.on_ground and World.is_solid_at(ahead):
			hold(KEY_SPACE)
			await wait(0.15)
			release(KEY_SPACE)
		await wait(0.05)
	release(key)
	await wait_until(func() -> bool: return player.on_ground and absf(player.vel.x) < 5.0, 2.0)
	var at: int = _col()
	return (dir < 0 and at <= x) or (dir > 0 and at >= x)


# ---------------------------------------------------------------- ГДЕ ЧТО

func _layout() -> void:
	var nb: YardNeighbour = _nb()
	var bell: YardBell = World.yard_bell
	ok("Пушок-сосед стоит на крыльце домика — над полом домика, у лианы", nb != null and is_instance_valid(nb)
			and nb.visible and nb.global_position == HomeYard.neighbour_pos(World.beacon_cell)
			and World.get_tile_v(_at(HomeYard.NEIGHBOUR_X, HomeYard.NEIGHBOUR_H - 1)) == IDs.T.PLANKS
			and World.get_tile_v(_at(HomeYard.NEIGHBOUR_X, HomeYard.NEIGHBOUR_H)) == IDs.T.AIR
			and absi(HomeYard.NEIGHBOUR_X - HomeYard.SHAFT_X) == 1)
	ok("Пушок дремлет, над ним «!» — есть задание", nb != null and not nb.awake and nb.marker == "!"
			and Game.neighbour_state == YardNeighbour.St.ASLEEP, "метка «%s»" % (nb.marker if nb != null else ""))
	_signpost()
	ok("колокольчик на столбике — в арке у лианы, клетка пустая: проходу не мешает", bell != null
			and is_instance_valid(bell) and bell.visible and bell.global_position == HomeYard.bell_pos(World.beacon_cell)
			and World.get_tile_v(_at(HomeYard.BELL_X, HomeYard.BELL_H)) == IDs.T.AIR
			and HomeYard.BELL_X > HomeYard.TRUNK_X.x - 1 and HomeYard.BELL_X < 0)


## Указатель двора (этап Д4): столбик за настилом справа, дощечки — к Мурграду и к ближнему озеру.
func _signpost() -> void:
	var sp: YardSignpost = World.yard_signpost
	var x: int = World.beacon_cell.x + HomeYard.SIGN_X
	var lake: int = -1
	for l in World.lakes:
		if (l as Array).size() > 4:
			continue
		var mid: int = int(l[0]) + int(l[1]) / 2
		if lake < 0 or absi(mid - x) < absi(lake - x):
			lake = mid
	var want: Array = [["Мурград", 1 if World.village_cell.x > x else -1], ["Озеро", 1 if lake > x else -1]]
	var got: Array = []
	if sp != null:
		for b in sp.boards:
			got.append([String(b["text"]), int(b["dir"])])
	ok("указатель за настилом справа: дощечки «Мурград» и «Озеро» смотрят туда, где они есть", sp != null
			and sp.visible and sp.global_position == HomeYard.signpost_pos(World.beacon_cell)
			and World.get_tile_v(_at(HomeYard.SIGN_X, 0)) == IDs.T.AIR and got == want and lake >= 0,
			"%s / %s" % [str(got), str(want)])


# ---------------------------------------------------------------- КОЛОКОЛЬЧИК

func _bell() -> void:
	var bell: YardBell = World.yard_bell
	var nb: YardNeighbour = _nb()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	player.inv.selected = maxi(0, empty_slot())
	await wait(0.3)
	var there: bool = await _walk_to(HomeYard.BELL_X)
	var hinted: bool = await wait_until(func() -> bool:
		return (String(player.interact_target().get("kind", "")) == Player.ET_BELL
				and UI.hud.hint_text == tr(HUD.HINT_BELL)), 2.0)
	var rings0: int = bell.rings
	UI.hud.clear_notes()
	await _press_e()
	ok("от лианы — к колокольчику: подсказка «позвонить»; E — колокольчик звенит и качается", there and hinted
			and bell.rings == rings0 + 1 and bell._swing_t > 0.0,
			"дошёл %s (столбец %d), подсказка «%s», звонков %d" % [there, _col(), UI.hud.hint_text, bell.rings])
	ok("от звона Пушок просыпается и зовёт к себе на крыльцо — облачком и строкой: крыльцо высоко, облачко с земли не видно",
			nb.awake and nb.say_t > 0.0 and nb.say_text == HUD.device_words(Tr.shown(YardNeighbour.BELL_WAKE))
			and note_has("Пушок") and note_has("Кто звонит"), "«%s»" % nb.say_text)
	# Звонят подряд — Пушок не повторяет то же самое, пока облачко ещё висит.
	UI.hud.clear_notes()
	bell.rings = rings0 + 1
	player._ring_bell(bell)
	ok("второй звон подряд — колокольчик звенит, а строка не повторяется", bell.rings == rings0 + 2
			and not note_has("Кто звонит"))


# ---------------------------------------------------------------- ЗНАКОМСТВО

func _climb_and_meet() -> void:
	var nb: YardNeighbour = _nb()
	# По лиане на высоту крыльца — и шаг влево.
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	await wait(0.3)
	hold(KEY_W)
	var up: bool = await wait_until(func() -> bool: return _height() >= float(HomeYard.NEIGHBOUR_H) + 0.1, 8.0)
	release(KEY_W)
	hold(KEY_A)
	var porch: bool = await wait_until(func() -> bool:
		return player.on_ground and _col() <= HomeYard.NEIGHBOUR_X, 3.0)
	release(KEY_A)
	await wait(0.4)
	var hinted: bool = await wait_until(func() -> bool:
		return UI.hud.hint_text == tr(HUD.HINT_TALK) % Village.shown_name(Village.NEIGHBOUR), 2.0)
	ok("по лиане — на крыльцо: Пушок рядом, подсказка «поговорить: Пушок-сосед»", up and porch and hinted
			and nb.awake, "на крыльце %s (столбец %d, высота %.1f), подсказка «%s»" % [porch, _col(), _height(),
			UI.hud.hint_text])
	UI.hud.clear_notes()
	await _press_e()
	ok("E — Пушок знакомится и просит яблочко: облачко и строка с его именем", Game.neighbour_state == YardNeighbour.St.ASKED
			and nb.say_text == HUD.device_words(Tr.shown(YardNeighbour.HELLO)) and note_has("Пушок")
			and note_has("яблочком"), "состояние %d, «%s»" % [Game.neighbour_state, nb.say_text])


# ---------------------------------------------------------------- ЯБЛОЧКО

func _apple() -> void:
	var nb: YardNeighbour = _nb()
	for s in player.inv.slots.size():
		if not player.inv.slots[s].is_empty() and int(player.inv.slots[s].id) == IDs.I.APPLE:
			player.inv.slots[s] = ItemStack.new()
	ok("яблока нет — метка «!»; разговор — подсказка, где взять", YardNeighbour.marker_for(player.inv) == "!"
			and Game.neighbour_talk(player) == YardNeighbour.WAIT and Game.neighbour_state == YardNeighbour.St.ASKED)
	player.inv.add(IDs.I.APPLE, 2)
	ok("яблоко в рюкзаке — метка «?»: можно угощать", YardNeighbour.marker_for(player.inv) == "?")
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	var line: String = Game.neighbour_talk(player)
	var shown: String = Tr.shown(line)
	var left: bool = World.village_cell.x < World.beacon_cell.x
	ok("угостил — яблоко ушло, %d рыбки, дорога в Мурград %s" % [Balance.NEIGHBOUR_FISH, "налево" if left else "направо"],
			Game.neighbour_state == YardNeighbour.St.DONE and player.inv.count_of(IDs.I.APPLE) == 1
			and Profile.read_fish() == fish0 + Balance.NEIGHBOUR_FISH and shown.contains("Мурград")
			and shown.contains("налево" if left else "направо"), "«%s», рыбок %d → %d" % [shown, fish0, Profile.read_fish()])
	ok("после задания метки над Пушком нет", YardNeighbour.marker_for(player.inv) == "")
	var again: String = Game.neighbour_talk(player)
	ok("второе яблоко рыбок не даёт и не уходит — дальше Пушок подсказывает", Profile.read_fish() == fish0 + Balance.NEIGHBOUR_FISH
			and player.inv.count_of(IDs.I.APPLE) == 1 and again != "" and again != YardNeighbour.WAIT, "«%s»" % Tr.shown(again))
	Game.fish_in_scenario = false


func _tips() -> void:
	var said: Array = []
	for k in YardNeighbour.TIPS.size() + 1:
		said.append(Tr.shown(Game.neighbour_talk(player)))
	var unique: Dictionary = {}
	var village: bool = false
	for s in said:
		unique[s] = true
		village = village or String(s).begins_with("Мурград")
	ok("подсказки по кругу: лужа, батут, макушка, сундук и дорога в Мурград — все разные", unique.size() == said.size()
			and village, str(said))


# ---------------------------------------------------------------- НАЖИМАЮТ ПОДРЯД

## Шесть нажатий E за две секунды, как в записи ребёнка: первая реплика держится, пока её не
## прочесть, потом разговор идёт дальше; с яблоком в рюкзаке ждать не надо.
func _mash() -> void:
	var nb: YardNeighbour = _nb()
	player.inv.remove_id(IDs.I.APPLE, player.inv.count_of(IDs.I.APPLE))
	Game.neighbour_state = YardNeighbour.St.ASLEEP
	nb.say_t = 0.0  # прошлая реплика из _climb_and_meet уже прочитана
	UI.hud.clear_notes()
	var t0: float = now()
	for k in 6:
		await _press_e()
	var took: float = now() - t0
	var hello: String = HUD.device_words(Tr.shown(YardNeighbour.HELLO))
	ok("шесть нажатий подряд — просьба Пушка на месте, лента не засыпана", took < Player.TALK_READ
			and Game.neighbour_state == YardNeighbour.St.ASKED and nb.say_text == hello and nb.say_t > 0.0
			and not note_has("Яблочко!"), "%.1f с, «%s»" % [took, nb.say_text])
	player.inv.add(IDs.I.APPLE, 1)
	await _press_e()
	var thanks: String = nb.say_text
	ok("яблоко в рюкзаке — угощаешь сразу, ждать не надо", Game.neighbour_state == YardNeighbour.St.DONE
			and player.inv.count_of(IDs.I.APPLE) == 0 and thanks.contains("Мурград"), "«%s»" % thanks)
	for k in 4:
		await _press_e()
	ok("жмут дальше — дорога в Мурград не пролистана", nb.say_text == thanks, "«%s»" % nb.say_text)
	await wait(Player.TALK_READ)
	await _press_e()
	ok("прочёл — следующее нажатие даёт новую подсказку", nb.say_text != thanks and nb.say_text != "", "«%s»" % nb.say_text)
	# Житель Мурграда: спасибо с наградой и новой просьбой тоже не пропадает.
	var npc: VillageCat = World.village_npcs[0]
	var item: int = int(Village.quest(0, int(Game.village[0][0]))["item"])
	player.inv.remove_id(item, player.inv.count_of(item))
	var level: int = int(Game.village[0][0])
	var tg: Dictionary = {"node": npc, "npc": 0}
	player._talk_to(tg)
	var asks: String = npc.say_text
	UI.hud.clear_notes()
	player._talk_to(tg)
	var quiet: bool = npc.say_text == asks and not note_has("Принеси")
	player.inv.add(item, int(Village.quest(0, level)["need"]))
	player._talk_to(tg)
	var done: String = npc.say_text
	player.inv.remove_id(int(Village.quest(0, level + 1)["item"]), 999)
	player._talk_to(tg)
	ok("житель Мурграда: просьба не повторяется, принёс — сдал сразу, спасибо не пролистано", quiet
			and int(Game.village[0][0]) == level + 1 and done.contains("Новое задание") and npc.say_text == done,
			"«%s» → «%s» → «%s»" % [asks, done, npc.say_text])


# ---------------------------------------------------------------- СОХРАНЕНИЕ И СЕТЬ

func _saved() -> void:
	var saved: Dictionary = Game.save_state()
	var was: int = Game.neighbour_state
	Game.neighbour_state = YardNeighbour.St.ASLEEP
	Game.load_state(saved)
	ok("задание соседа пишется в сохранение и читается обратно", int(saved.get("neighbour_state", -1)) == was
			and Game.neighbour_state == YardNeighbour.St.DONE)
	var bytes: PackedByteArray = NetCodec.encode_global(Game.net_global())
	var d: Dictionary = NetCodec.decode_global(bytes)
	Game.neighbour_state = YardNeighbour.St.ASLEEP
	Game.net_apply_global(d)
	ok("клиенту задание приходит в пакете GLOBAL", int(d.get("neighbour", -1)) == YardNeighbour.St.DONE
			and Game.neighbour_state == YardNeighbour.St.DONE)


## Спрятанный Мурград: в небе или под землёй — Пушок так и говорит.
func _ways() -> void:
	var words: Dictionary = {}
	var marks: Dictionary = {}
	# Остров и пещера — на одном мире: на сиде прогона одному из них бывает негде встать.
	var sd: int = hidden_village_seed(_seed0)
	for mode in [World.V_SURFACE, World.V_SKY, World.V_DEEP]:
		World.village_force = int(mode)
		_make(sd)
		words[mode] = Tr.shown(YardNeighbour.way_pack())
		var sp: YardSignpost = World.yard_signpost
		marks[mode] = YardSignpost.line_of(sp.boards[0]) if sp != null and not sp.boards.is_empty() else ""
	ok("указатель: спрятанный Мурград — со значком, «↑» в небе и «↓» под землёй", not String(marks[World.V_SURFACE]).contains("↑")
			and not String(marks[World.V_SURFACE]).contains("↓") and String(marks[World.V_SKY]).contains("Мурград ↑")
			and String(marks[World.V_DEEP]).contains("Мурград ↓"), str(marks))
	ok("дорога в Мурград: на траве — по табличкам, в небе — на остров по лиане, в пещере — под землю",
			String(words[World.V_SURFACE]).contains("табличкам") and String(words[World.V_SKY]).contains("в небе")
			and String(words[World.V_DEEP]).contains("под землю"), str(words))
	World.village_force = -1
	_make(_seed0)


# ---------------------------------------------------------------- ФАЙЛ ДО ДВОРА И ДРУГИЕ МИРЫ

func _old_file() -> void:
	World.yard_skip = true
	_make(_seed0)
	var bare: Dictionary = World.save_state()
	World.yard_skip = false
	_make(_seed0)
	World.load_state(bare)
	await wait(0.3)
	var nb: YardNeighbour = _nb()
	var bell: YardBell = World.yard_bell
	ok("файл до двора: крыльца нет — соседа, колокольчика и указателя не видно, говорить не с кем",
			nb != null and not nb.visible and bell != null and not bell.visible
			and World.yard_signpost != null and not World.yard_signpost.visible
			and Game.neighbour_talk(player) == "" and YardBell.near(bell.bell_center()) == null)


func _other_worlds() -> void:
	World.yard_skip = true
	_make(_seed0)
	ok("глава кампании: соседа, колокольчика и указателя нет", World.yard_neighbour == null and World.yard_bell == null
			and World.yard_signpost == null)
	World.yard_skip = false
	make_biome(Biomes.SNOW, _seed0)
	ok("снежный край: соседа и колокольчика нет", World.yard_neighbour == null and World.yard_bell == null)
	make_biome(Biomes.MEADOW, _seed0)
	ok("снова луг: Пушок на крыльце, колокольчик в арке", World.yard_neighbour != null and World.yard_bell != null)
