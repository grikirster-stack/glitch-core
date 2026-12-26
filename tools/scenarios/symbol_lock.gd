extends ScenarioBase
## Замок со значками на сундуке (решение владельца 25.12.2026, #984; docs/adr/0018-farmilka-calls.md, § 3.5):
## три места, на каждом один из четырёх значков. Кто угадал, тот пользуется. Считает выделенный сервер;
## здесь — без второго процесса (NetLapse.forced), по сети — mp_symbol_lock.
##  * 64 замка, номер и значки — туда и обратно; наугад — не три одинаковых;
##  * без замка сундук открыт всем; повесил хозяин — чужой положит, но не возьмёт; снял — снова открыт;
##  * вешает и меняет только хозяин; у ящиков червя и заказа замка нет — они, как раньше, только хозяина;
##  * перебор: не чаще раза в секунду, ошибка ничего не стоит, подошло — открыт этому игроку и его постройкам,
##    хозяину строка; сменил значки — угадывать заново; другу хозяйства угадывать не надо;
##  * замок и угадавшие — в файле мира, клиентам не идут; кто что знает — личный кадр; сундук из файла старше
##    замков получает замок наугад; стал общим по сроку — замка нет;
##  * окно: у гостя три значка и «Открыть», у хозяина кнопка «Значки»; всё на экране и под пальцем — телефон
##    лёжа и стоя, компьютер, шесть языков.

const ANNA: int = 7101
const BORIS: int = 7102
const VERA: int = 7103
const T0: int = 1900000000


## Игрок «в мире»: слышит строки хоста.
class Guest:
	extends Node2D
	var net_uid: int = 0
	var nick: String = ""
	var server_ghost: bool = false
	var dead: bool = false
	var told: Array = []

	func tell(text: String, _color: Color = Color.WHITE) -> void:
		told.append(Tr.shown(text))


var _row: int = 0
var _bx: int = 0
var _uid0: int = 0
var _nick0: String = ""
var _parked0: Dictionary = {}
var _anna: Guest = null
var _cells: Array = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_row = stand_in_corridor(0) - 1
	_bx = World.beacon_cell.x
	_uid0 = int(player.net_uid)
	_nick0 = String(player.nick)
	_parked0 = Net.parked.duplicate(true)
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	Net.parked[VERA] = {"nick": "Вера", "state": {}}
	NetLapse.touch(ANNA)
	player.net_uid = BORIS
	player.nick = "Борис"
	await wait(0.2)
	_codes()
	_rule()
	_tries()
	_builds()
	_file()
	_wire()
	await _window()
	_cleanup()
	finish()


func _cleanup() -> void:
	UI.panel.close()
	for c in _cells:
		var m = World.machines.get(c)
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		remove_machine(c)
	if _anna != null:
		Game.players.erase(_anna)
		_anna.free()
	player.net_uid = _uid0
	player.nick = _nick0
	Net.parked = _parked0
	Away.now_override = -1
	NetLapse.forced = false
	NetLapse.reset()
	player.invuln = 0.0


func _c(dx: int, dy: int = 0) -> Vector2i:
	return Vector2i(_bx + dx, _row + dy)


## Постройка в клетке c, которую поставил игрок uid.
func _place(kind: String, c: Vector2i, uid: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, c, d)
	if m != null:
		var was: int = int(player.net_uid)
		player.net_uid = uid
		player._stamp_placed(kind, c)
		player.net_uid = was
	_cells.append(c)
	return m


## Действует игрок uid: его руками команда, его глазами окно.
func _as(uid: int) -> void:
	player.net_uid = uid


## Секунда между попытками прошла.
func _pause_over() -> void:
	NetLapse._tried.clear()


func _codes() -> void:
	var seen: Dictionary = {}
	for a in LockSigns.SIGNS:
		for b in LockSigns.SIGNS:
			for c in LockSigns.SIGNS:
				var code: int = LockSigns.code_of([a, b, c])
				if LockSigns.signs_of(code) == [a, b, c] and LockSigns.clean(code) == code:
					seen[code] = true
	ok("64 разных замка, номер и значки — туда и обратно", seen.size() == LockSigns.CODES and seen.has(1) and seen.has(64))
	ok("лишний номер — замка нет", LockSigns.clean(0) == 0 and LockSigns.clean(65) == 0 and LockSigns.clean(-3) == 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var same: int = 0
	for i in 300:
		var signs: Array = LockSigns.signs_of(LockSigns.random(rng))
		if signs[0] == signs[1] and signs[1] == signs[2]:
			same += 1
	ok("наугад — не три одинаковых: их пробуют первыми", same == 0, str(same))
	var shapes: Dictionary = {}
	var square: bool = true
	for art in LockSigns.ART:
		shapes["".join(art)] = true
		square = square and art.size() == LockSigns.SIZE and art.all(func(row: String) -> bool: return row.length() == LockSigns.SIZE)
	ok("у каждого значка свой рисунок и своё имя", square and shapes.size() == LockSigns.SIGNS and LockSigns.NAMES.size() == LockSigns.SIGNS)


func _rule() -> void:
	var chest: Chest = _place("Chest", _c(30), ANNA) as Chest
	chest.receive_item(IDs.I.COAL, 5)
	ok("без замка сундук открыт всем", not NetLapse.locked(chest, player) and not chest.locked_to(player) and not chest.sign_lock())
	ok("чужой замок не вешает", chest.set_lock(player, 7) == Chest.LOCK_FOREIGN and chest.lock == 0)
	_as(ANNA)
	ok("хозяйка вешает", chest.set_lock(player, 7) == Chest.LOCK_ON and chest.lock == 7 and chest.sign_lock()
			and not chest.locked_to(player))
	_as(BORIS)
	ok("теперь Борису сундук заперт, и сказано, что делать", chest.locked_to(player)
			and chest.locked_line() == "На сундуке котика Аня замок: угадай три значка — и он откроется."
			and chest.locked_hint() == "Замок: угадай три значка · [E] — открыть", "%s | %s" % [chest.locked_line(), chest.locked_hint()])
	_as(ANNA)
	ok("сняла — снова открыт всем", chest.set_lock(player, 0) == Chest.LOCK_OFF and not chest.sign_lock())
	_as(BORIS)
	ok("и Борису открыт", not chest.locked_to(player))
	var box: Chest = _place("RequestBox", _c(32), ANNA) as Chest
	var orders: Chest = _place("OrderBox", _c(34), ANNA) as Chest
	ok("ящики червя и заказа — как раньше: только хозяйки, и значков на них нет", box.locked_to(player) and orders.locked_to(player)
			and not box.sign_lock() and not orders.sign_lock())
	_as(ANNA)
	ok("на ящик замок со значками не вешают", box.lock_pack(player) == Chest.LOCK_FIXED and box.set_lock(player, 7) == Chest.LOCK_FIXED)
	_as(BORIS)
	NetLapse.forced = false
	ok("в своей игре замка нет", chest.lock_pack(player) == Chest.LOCK_FIXED and not chest.locked_to(player))
	NetLapse.forced = true


func _tries() -> void:
	var chest: Chest = World.machines[_c(30)]
	_as(ANNA)
	chest.set_lock(player, 30)
	_as(BORIS)
	_anna = Guest.new()
	_anna.net_uid = ANNA
	_anna.nick = "Аня"
	Game.players.append(_anna)
	_pause_over()
	ok("не подошло — ничего не стоит", chest.try_lock(player, 29) == Chest.LOCK_WRONG and chest.locked_to(player))
	ok("сразу ещё раз — подожди секунду, даже с верными значками", chest.try_lock(player, 30) == Chest.LOCK_SLOW and chest.locked_to(player))
	_pause_over()
	ok("подошло — открыт для Бориса", chest.try_lock(player, 30) == Chest.LOCK_RIGHT and not chest.locked_to(player)
			and chest.solved == [BORIS])
	ok("хозяйке в мире — строка", _anna.told == ["Котик Борис угадал значки твоего сундука! Смени их в его окне."], str(_anna.told))
	_as(VERA)
	ok("Вере по-прежнему угадывать", chest.locked_to(player))
	_as(BORIS)
	ok("открытый второй раз не угадывают", chest.try_lock(player, 1) == Chest.LOCK_FREE)
	_as(ANNA)
	chest.set_lock(player, 31)
	_as(BORIS)
	ok("хозяйка сменила значки — Борису угадывать заново", chest.solved.is_empty() and chest.locked_to(player))
	NetLapse.friends[ANNA] = [BORIS]
	ok("другу хозяйства угадывать не надо", not chest.locked_to(player))
	NetLapse.friends.erase(ANNA)
	Game.players.erase(_anna)
	_anna.free()
	_anna = null


func _builds() -> void:
	var chest: Chest = World.machines[_c(30)]
	var his: Dispenser = _place("Dispenser", _c(31), BORIS) as Dispenser
	NetLapse._told.clear()
	UI.hud.clear_notes()
	ok("раздатчик Бориса из-под замка не берёт — и сказано почему", his.dispense() == IDs.I.NONE
			and chest_count(chest, IDs.I.COAL) == 5
			and note_has("Раздатчик: на сундуке рядом замок, из него не берёт. Угадай значки — и возьмёт."), " | ".join(note_texts()))
	_pause_over()
	chest.try_lock(player, 31)
	var got: int = his.dispense()
	if is_instance_valid(his._last):
		his._last.queue_free()
	ok("Борис угадал — берёт и его раздатчик", got == IDs.I.COAL and chest_count(chest, IDs.I.COAL) == 4, "выдал %d" % got)


func _file() -> void:
	var chest: Chest = World.machines[_c(30)]
	var record: Dictionary = chest.save_state()
	var copy := Chest.new()
	copy.load_state(record)
	ok("замок и угадавшие — в файле мира", copy.lock == 31 and copy.solved == [BORIS])
	var bad: Dictionary = record.duplicate(true)
	bad["lk"] = 900
	bad["lw"] = ["Боря", -5, BORIS, BORIS]
	copy.load_state(bad)
	ok("мусор в файле — замка нет, лишнее отброшено", copy.lock == 0 and copy.solved == [BORIS])
	var sent: Dictionary = MachineBase.for_client(chest.save_state())
	ok("клиентам ни номер замка, ни uid угадавших не идут", not sent.has("lk") and not sent.has("lw"))
	copy.free()
	var bare: Chest = _place("Chest", _c(36), ANNA) as Chest
	ok("сундук без замка на сервере так и записан", bare.save_state().get("lk") == 0)
	var ancient: Dictionary = bare.save_state()
	ancient.erase("lk")
	bare.load_state(ancient)
	ok("в файле старше замков о нём ни слова", bare.lock == -1 and not bare.sign_lock())
	var mine: Chest = _place("Chest", _c(38), 0) as Chest
	mine.lock = -1
	ok("такому сундуку сервер даёт замок наугад, ничьему — нет", NetLapse.adopt_locks() == 1 and bare.lock >= 1
			and bare.lock <= LockSigns.CODES and mine.lock == 0 and bare.locked_to(player), "%d" % bare.lock)
	ok("второй раз — ничего", NetLapse.adopt_locks() == 0)
	NetLapse._free(bare)
	ok("хозяйство стало общим — замка нет", bare.lock == 0 and not bare.locked_to(player))


## Личный кадр: кому какой замок виден.
func _wire() -> void:
	var chest: Chest = World.machines[_c(30)]
	var at: int = NetCodec.cell_idx(chest.cell)
	var hers: Dictionary = NetLapse.lock_view(ANNA, chest.cell)
	var his: Dictionary = NetLapse.lock_view(BORIS, chest.cell)
	var strange: Dictionary = NetLapse.lock_view(VERA, chest.cell)
	ok("хозяйке — номер и кто угадал", hers == {"open": [], "lock": {"at": at, "code": 31, "who": ["Борис"]}}, str(hers))
	ok("угадавшему — номер и клетка открытого сундука", his["open"] == [at] and his["lock"]["code"] == 31, str(his))
	ok("Вере — ничего: разгадки в данных сети нет", strange == {"open": [], "lock": {}}, str(strange))
	var frame: Dictionary = NetCodec.decode_friends(NetCodec.encode_friends(NetLapse.friends_view(BORIS).merged(his, true)))
	ok("кадр туда и обратно", frame.get("open") == [at] and frame.get("lock") == his["lock"] and frame.get("on") == true, str(frame))
	var broken: int = 0
	for wrong in [{"open": "да"}, {"open": [-1]}, {"lock": 5}, {"lock": {"at": 1, "code": 99, "who": []}}, {"lock": {"at": 1}}]:
		if NetCodec.decode_friends(var_to_bytes({"on": true, "mine": [], "me": []}.merged(wrong, true))).is_empty():
			broken += 1
	ok("битый кадр не читается", broken == 5, str(broken))
	ok("кадр прежнего вида читается: ни сундуков, ни замка",
			NetCodec.decode_friends(var_to_bytes({"on": true, "mine": [], "me": []})) == {"on": true, "mine": [], "me": [], "open": [], "lock": {}})


# ------------------------------------------------------------------ ОКНО

func _window() -> void:
	var panel: InventoryPanel = UI.panel
	var chest: Chest = World.machines[_c(30)]
	_as(ANNA)
	chest.set_lock(player, 1)
	_as(BORIS)
	chest.set_lock(player, 0)
	_as(ANNA)
	chest.set_lock(player, LockSigns.code_of([1, 0, 0]))
	_as(BORIS)
	panel.open_chest(player, chest)
	await wait(0.05)
	ok("гость: вместо метки базы три значка и «Открыть»", panel._signs_on() and not panel._mark_rect().has_area()
			and not panel._lock_rect().has_area() and not panel._sign_back_rect().has_area() and panel._sign_go_label() == "Открыть"
			and panel._chest_caption() == "СУНДУК · замок: угадай три значка", panel._chest_caption())
	var bag: Vector2 = panel._inv_slot_rect(0).position
	_as(ANNA)
	ok("рюкзак под сундуком стоит там же, что у хозяйки", bag == panel._inv_slot_rect(0).position and bag.y > panel._chest_slot_rect(Chest.CAP - 1).end.y,
			str(bag))
	_as(BORIS)
	_pause_over()
	panel._click(panel._sign_go_rect().get_center(), false)
	ok("не подошло — кнопка «Уже было» ждёт других значков", panel._sign_go_label() == "Уже было" and not panel._sign_ready()
			and chest.locked_to(player))
	panel._click(panel._sign_rect(0).get_center(), false)
	ok("тап по значку — следующий, и кнопка снова «Открыть»", panel._signs == [1, 0, 0] and panel._sign_go_label() == "Открыть")
	panel._click(panel._sign_rect(1).get_center(), true)
	panel._click(panel._sign_rect(1).get_center(), false)
	ok("правая кнопка — предыдущий", panel._signs == [1, 0, 0])
	_pause_over()
	panel._sign_wait = 0
	panel._click(panel._sign_go_rect().get_center(), false)
	ok("подошло — ряд значков ушёл, сундук открыт", not chest.locked_to(player) and not panel._signs_on() and panel._mark_rect().has_area()
			and panel._chest_caption() != "СУНДУК · замок: угадай три значка", panel._chest_caption())
	var before: int = player.inv.count_of(IDs.I.COAL)
	panel.take_all()
	ok("и «Забрать всё» забирает", player.inv.count_of(IDs.I.COAL) == before + 4, "%d → %d" % [before, player.inv.count_of(IDs.I.COAL)])
	_as(ANNA)
	panel.open_chest(player, chest)
	ok("хозяйка: кнопка «Значки», ряд закрыт", panel._lock_rect().has_area() and not panel._signs_on() and panel._mark_rect().has_area()
			and panel._lock_code() == chest.lock and panel._chest_caption() == "СУНДУК · под замком со значками", panel._chest_caption())
	panel._click(panel._lock_rect().get_center(), false)
	ok("нажала — в ряду её значки, кнопка «Снять замок»", panel._signs_on() and panel._signs == [1, 0, 0] and panel._sign_go_label() == "Снять замок")
	panel._click(panel._sign_back_rect().get_center(), false)
	ok("передумала — замок на месте", not panel._signs_on() and chest.lock == LockSigns.code_of([1, 0, 0]))
	panel._click(panel._lock_rect().get_center(), false)
	panel._click(panel._sign_rect(2).get_center(), false)
	ok("другие значки — «Запереть»", panel._sign_go_label() == "Запереть")
	panel._click(panel._sign_go_rect().get_center(), false)
	ok("заперла по-новому: Борису угадывать заново", chest.lock == LockSigns.code_of([1, 0, 1]) and chest.solved.is_empty() and not panel._signs_on())
	panel._click(panel._lock_rect().get_center(), false)
	panel._click(panel._sign_go_rect().get_center(), false)
	ok("сняла — сундук открыт всем, и окно это говорит", chest.lock == 0 and panel._chest_caption() == "СУНДУК · открыт всем: поставь значки",
			panel._chest_caption())
	await _layouts(panel, chest)
	panel.close()


## Всё ли на экране и крупно ли под пальцем — на трёх экранах и шести языках.
func _layouts(panel: InventoryPanel, chest: Chest) -> void:
	var language: String = Tr.language()
	var touch0: bool = UI.touch_on
	var scale0: float = UI.ui_scale
	var bad: PackedStringArray = []
	for screen: Array in [[Vector2(1280, 720), 1.0, false], [Vector2(1600, 720), 1.5, true], [Vector2(1600, 720), 2.0, true], [Vector2(720, 1600), 1.5, true]]:
		UI.force_canvas = screen[0]
		UI.touch_on = screen[2]
		UI.set_ui_scale(screen[1], false)
		for lang in Tr.languages():
			Tr.set_language(lang, false)
			for who: int in [ANNA, BORIS]:
				_as(ANNA)
				chest.set_lock(player, 25)
				_as(who)
				panel.open_chest(player, chest)
				await get_tree().process_frame
				if who == ANNA:
					_fits(panel, ["lock", "mark", "stash"], "%s %s хозяйка" % [screen, lang], bad)
					panel.toggle_signs()
				_fits(panel, ["sign0", "sign1", "sign2", "sign_go"] + (["sign_back"] if who == ANNA else []), "%s %s %d" % [screen, lang, who], bad)
				var label: String = panel._sign_go_label()
				if panel._w(label, UI.FONT["small"]) > panel._sign_go_rect().size.x - 6.0 or (lang != "ru" and has_cyrillic(label)):
					bad.append("%s %s: «%s» не входит в %s" % [screen, lang, label, panel._sign_go_rect().size])
				for line in [panel._chest_caption(), panel._mark_shown()] + panel._sign_tip("lock", 0).map(func(l: Dictionary) -> String: return String(l["t"])):
					if lang != "ru" and has_cyrillic(line):
						bad.append("%s: %s" % [lang, line])
	Tr.set_language(language, false)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	UI.set_ui_scale(scale0, false)
	ok("окно на компьютере и телефоне, шесть языков: кнопки на экране, под пальцем и не друг на друге", bad.is_empty(),
			" | ".join(bad.slice(0, 8)))


func _fits(panel: InventoryPanel, kinds: Array, where: String, bad: PackedStringArray) -> void:
	var rects: Array = []
	for kind: String in kinds:
		var r: Rect2 = panel._sign_rect(int(kind.substr(4))) if kind.begins_with("sign") and kind.length() == 5 else panel._focus_rect({"kind": kind, "i": 0})
		if not r.has_area() or not panel._pr.encloses(r) or (UI.touch_on and r.size.y < 43.0):
			bad.append("%s: %s %s" % [where, kind, r])
		for other: Rect2 in rects:
			if other.grow(-0.5).intersects(r):
				bad.append("%s: %s на соседней кнопке %s и %s" % [where, kind, r, other])
		rects.append(r)
