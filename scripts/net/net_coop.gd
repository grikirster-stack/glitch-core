class_name NetCoop
extends Node
## Кооператив по сети (ADR-002 § 3 D10, D11, D13; § 4.4, § 4.7, § 4.9; MP-I, #94).
##
## Смерть (D11), только хост решает:
##   * погибший — мешок с хотбаром на месте смерти (Player._die), первые
##     Balance.MP_BAG_OWNER_LOCK с его поднимает только владелец (ItemEntity.net_may_take);
##   * экран «ПЕРЕДЫШКА» с отсчётом Balance.MP_RESPAWN_DELAY, камера — за живым
##     товарищем (A/D — следующий); респаун в капсуле на базе, часы НЕ двигаются;
##   * погибли все живые разом (вайп) — правило одиночной: через Balance.RESPAWN_DELAY
##     все на базе, часы к рассвету;
##   * --hardcore в сети: погибший — зритель до конца забега; погибли все — конец забега
##     для всех (Game.State.DEAD уходит глобальным пакетом).
## Владельцу хост шлёт COOP DEATH (отсчёт, вайп, зритель) — экран у клиента знает правду.
##
## Парковка (§ 4.4): игрок вышел или оборвался — его герой (позиция, HP, инвентарь,
## статистика) ждёт по uid в Net.parked; тот же uid вернулся — получает своё. Новый uid —
## стартовый набор один раз (решение #99): у вернувшегося набор, выданный NetPlayers при
## входе, затирается его инвентарём. Отключение не наказывается: хотбар не падает.
## Вселенная (Universe, #779): герой один на все биомы. Улетевшего мир не паркует — о нём
## остаётся запись без рюкзака (_park_flown), а вошедшего напрямую, пока его герой в другом
## биоме, хост отправляет следом (_transit) и героя ему здесь не даёт.
##
## Сохранение (D13, § 4.9): только хост, автосохранение на каждом рассвете в слот
## Save.net_auto_slot(имя игры); формат и загрузка — scripts/core/save.gd.
##
## Итоги (§ 4.7, «Статистика»): на конце забега хост шлёт команде COOP STATS — общие
## счётчики и личные смерти по игрокам для экрана итогов.
##
## Кто вошёл и кто вышел, остальным говорит хост (_say_came, _say_left): по имени и по делу.
## Улетевший рейсом — в пути, а не «выходит из игры»; о госте из соседнего мира скажет Links.greet.
##
## Без сети узла нет (main.gd создаёт его вместе с NetPlayers).

## Сцена main.gd (свой герой, end_screen, hardcore).
var main: Node = null
## Хост: герой → секунд до респауна (личный отсчёт MP_RESPAWN_DELAY).
var due: Dictionary = {}
## Хост: идёт отсчёт вайпа (секунд до капсул; < 0 — нет вайпа).
var wipe_day: int = -1
var wipe_left: float = -1.0
## Клиент: итоги с хоста (COOP STATS) — строки личной статистики.
var net_lines: Array = []
## Свой герой: за кем идёт камера, пока он мёртв.
var watching: Player = null
## Клиент: строки карточки «С возвращением!» от хоста (CoopEv.AWAY, NetAway.packs) — ждут,
## пока её можно показать. Сценарии читают их сами (NetAway.filled): карточку в них никто не закроет.
var away_rows: Array = []
var _away_t: float = 0.0
## Хост: кому и через сколько секунд сказать, что наработало его хозяйство ({герой: [секунд,
## отметка ухода]}), а новичку — что тут уже было в истории ([секунд, null]). Не сразу: мир вошедшего ещё
## собирается, а спавший — доходит по часам.
var _away_due: Dictionary = {}
## Столько секунд после входа хост ждёт с карточкой; столько клиент пробует её показать.
const AWAY_DELAY: float = 1.5
const AWAY_SHOW_SEC: float = 12.0
## Хост вселенной: кого и через сколько секунд отправить в биом, где живёт его герой ({герой:
## [секунд, биом]}; Universe.elsewhere, #779). Не сразу: мир вошедшего ещё собирается. И
## повторяем, пока клиент не ушёл: первый кадр мог прийти раньше, чем он был готов его принять
## (клиент, который уже в пути, повтор не слушает — Voyage._on_travel).
var _transit: Dictionary = {}
const TRANSIT_DELAY: float = 0.6
const TRANSIT_AGAIN: float = 1.5

var _active: bool = false
var _a_prev: bool = false
var _d_prev: bool = false
var _spectating: bool = false


func start(p_main: Node) -> void:
	main = p_main
	Net.session_started.connect(_begin)
	Net.session_ended.connect(_end)
	Game.player_joined.connect(_on_joined)
	Game.player_left.connect(_on_left)
	Game.day_started.connect(_on_dawn)
	Game.state_changed.connect(_on_state)
	if Net.is_online():
		_begin()


func _begin() -> void:
	_active = true
	due.clear()
	wipe_left = -1.0
	net_lines = []
	watching = null
	Net.on(NetCodec.Msg.COOP, _on_coop)
	if Net.is_host():
		Net.parked.clear()
	var own: Player = _own()
	if own != null:
		own.net_uid = int(Net.local_profile.get("uid", 0))
		own.net_stats = {"deaths": 0}
	for h in Game.players:
		if h != own and is_instance_valid(h):
			_on_joined(h)


func _end(_reason: String = "") -> void:
	_active = false
	due.clear()
	wipe_left = -1.0
	_stop_spectating()


func _own() -> Player:
	return main.get("player") as Player if main != null else null


func _hardcore() -> bool:
	return main != null and bool(main.get("hardcore"))


# ------------------------------------------------------------------ ВХОД И ВЫХОД (§ 4.4)

func _on_joined(p) -> void:
	if not _active or not (p is Player):
		return
	var info: Dictionary = Net.peers.get(p.peer_id, {})
	p.net_uid = int(info.get("uid", 0))
	if not Net.is_host() or p.net_uid == 0:
		return
	# Сроки хозяев (NetLapse, этап С2): сначала проверка — вошедший мог опоздать, и тогда его
	# хозяйство уже общее, — потом отметка «его видели».
	if NetLapse.active() and not bool(p.server_ghost):
		NetLapse.sweep_before(p.net_uid)
	# Вселенная (#779): герой этого игрока живёт в другом биоме, а вошёл игрок сюда напрямую.
	# Своего героя этот мир ему не даёт — ни рюкзака из прежней записи, ни стартового набора —
	# и отправляет клиента следом (_transit_send). Запись о нём в парковке остаётся как была.
	var far: String = Universe.elsewhere(p.net_uid)
	if far != "":
		for i in p.inv.slots.size():
			p.inv.slots[i] = ItemStack.new()
		p.inv.changed.emit()
		_transit[p] = [TRANSIT_DELAY, far]
		print("ВСЕЛЕННАЯ: «%s» входит напрямую, а герой живёт в биоме «%s» — отправляю следом" % [p.nick, Biomes.name_of(far)])
		return
	if Net.parked.has(p.net_uid):
		var entry: Dictionary = Net.parked[p.net_uid]
		restore_hero(p, entry)
		Net.parked.erase(p.net_uid)
		print("СЕТЬ: %s вернулся — герой из парковки" % p.nick)   # uid — ключ к герою: в журнал не идёт
		# Что наработало его хозяйство, пока его не было, — карточкой (NetAway). Отметки ухода нет,
		# а хозяйство стало общим — карточка всё равно нужна: о нём она и скажет.
		var was: Dictionary = NetAway.clean(entry.get("away"))
		if not was.is_empty() or NetLapse.freed.has(p.net_uid):
			_away_due[p] = [AWAY_DELAY, was]
	elif NetAway.tale_so_far() != "":
		_away_due[p] = [AWAY_DELAY, null]
	# Созвездие миров: прилетел котолётом — встаёт у его дверцы, где бы ни стоял раньше.
	Game.fair.reconnect(p)
	if not Links.greet(p):
		_say_came(p)
	p.unbury()   # пока его не было, на этом месте могли построить (#1516)


func _on_left(p) -> void:
	if not _active or not Net.is_host() or not (p is Player) or not is_instance_valid(p):
		return
	due.erase(p)
	_away_due.erase(p)
	var guest: bool = _transit.has(p)   # вошёл напрямую и ждал отправки следом (#779)
	_transit.erase(p)
	if not guest:   # о нём и не говорили: он здесь не играл
		_say_left(p)
	if p.net_uid != 0:
		if NetLapse.active() and not bool(p.server_ghost):
			NetLapse.touch(p.net_uid)   # срок хозяина идёт с этой минуты (этап С2)
		var entry: Dictionary = Save.hero_entry(p)
		# Вышел, сидя в кабине котолёта (или улетел рейсом в соседний мир): место героя — у дверцы.
		if Game.voyage != null:
			Game.voyage.park_at_door(p, entry)
		var far: String = Universe.elsewhere(p.net_uid)
		if far != "":
			if guest:
				_spill_guest(p)
			_park_flown(p, entry, far)
		elif untouched(entry):
			# Зашёл и вышел, ничего не сделав: хранить нечего — вернётся таким же новичком.
			print("СЕТЬ: %s вышел, ничего не сделав, — героя не храним" % p.nick)
		else:
			# Отметка ухода: по ней вернувшемуся скажут, что наработало его хозяйство и что было в
			# мире без него — сосед и гости (NetAway).
			var mark: Dictionary = NetAway.mark(p.net_uid)
			if not mark.is_empty():
				entry["away"] = mark
			Net.parked[p.net_uid] = entry
	if watching == p:
		watching = null
	if Game.fair.runs_shop(p.net_uid) and not Net.dedicated:
		save_fair()


const CAME_COLOR: Color = Color(0.8, 0.8, 0.85)


## Хост: остальным — кто вошёл. Самому вошедшему незачем, а о тех, кто уже здесь, скажут подписи над ними.
func _say_came(p: Player) -> void:
	# TRANSLATORS: в игру по сети вошёл друг; его ник
	tell_others(p, Tr.pack("%s входит в игру.", [_name_word(p)]), CAME_COLOR)


## Хост: остальным — кто вышел. Рейс в соседний мир или в другой край — это не выход: друг в пути.
func _say_left(p: Player) -> void:
	var to: String = Game.voyage.flown_to(p.peer_id) if Game.voyage != null else ""
	if to == "":
		# «Из игры», а не «из Мурграда»: Мурград — деревня котиков, а миров у нас несколько.
		tell_others(p, Tr.pack("%s выходит из игры.", [_name_word(p)]), CAME_COLOR)
	elif Voyage.is_link(to):
		# TRANSLATORS: друг улетел на котолёте в мир соседа: ник и название мира
		tell_others(p, Tr.pack("%s летит в мир «%s».", [_name_word(p), Game.voyage.dest_word(to)]), CAME_COLOR)
	else:
		# TRANSLATORS: друг улетел на котолёте в другой край планеты: ник и название края («Снег»)
		tell_others(p, Tr.pack("%s летит в «%s».", [_name_word(p), Game.voyage.dest_word(to)]), CAME_COLOR)


func _name_word(p: Player) -> String:
	return p.nick if p.nick != "" else Tr.word("Котик")


## Хост: строка о p всем остальным. Ему самому она лишняя: он только входит, уже ушёл или сам это сделал.
static func tell_others(p: Player, text: String, color: Color) -> void:
	if p != Game.player:
		Game.notify(text, color)
	for id in Net.peers:
		if int(id) != Net.my_id() and int(id) != p.peer_id:
			Net.send(NetCodec.Msg.EVENT, NetCodec.encode_notify(Vector2.ZERO, text, color), int(id))


## Вселенная (#779): герой p улетел в биом far — или игрок зашёл сюда напрямую, пока его герой
## там. Копию рюкзака мир не хранит: в парковке остаётся запись без вещей и места
## (Universe.stub) с отметкой ухода — по ней вернувшемуся скажут, что наработало его здешнее
## хозяйство. У зашедшего напрямую запись уже есть: обновляем только «где он».
func _park_flown(p: Player, entry: Dictionary, far: String) -> void:
	var prev = Net.parked.get(p.net_uid)
	if prev is Dictionary and (prev as Dictionary).has("flown"):
		(prev as Dictionary)["flown"] = far
		return
	var mark: Dictionary = NetAway.mark(p.net_uid)
	if not mark.is_empty():
		entry["away"] = mark
	Net.parked[p.net_uid] = Universe.stub(entry, far)
	print("ВСЕЛЕННАЯ: герой «%s» улетел в «%s» — рюкзак с ним, здесь остаётся запись без вещей" % [p.nick, Biomes.name_of(far)])


## Вошедший напрямую что-то подобрал, пока ждал отправки следом: рюкзака у него в этом мире
## нет — подобранное остаётся здесь, на земле, где он стоял.
func _spill_guest(p: Player) -> void:
	var held: Array = [p.inv.hand]
	held.append_array(p.inv.slots)
	for s in held:
		if s != null and not (s as ItemStack).is_empty():
			ItemEntity.drop((s as ItemStack).id, (s as ItemStack).count, p.global_position)


## Хост вселенной: отправить следом тех, кто вошёл напрямую, пока их герой в другом биоме.
func _transit_send(delta: float) -> void:
	if _transit.is_empty():
		return
	for p in _transit.keys():
		if not is_instance_valid(p) or not Net.peers.has(int(p.peer_id)):
			_transit.erase(p)
			continue
		var rec: Array = _transit[p]
		rec[0] = float(rec[0]) - delta
		if float(rec[0]) > 0.0:
			continue
		rec[0] = TRANSIT_AGAIN
		if Game.voyage != null:
			Game.voyage.send_after(p, String(rec[1]))


## Дальше этого от места появления герой уже «ходил», px (две клетки).
const IDLE_DIST: float = 32.0


## Запись героя, который ничего не сделал: стоит, где появился, в рюкзаке ровно стартовый
## набор (StarterKit), ни одной гибели. Такого сервер не хранит: вернётся — появится таким же.
## Иначе каждая проверка после обновления сервера и каждый заход «посмотреть» оставляли в
## сохранении мира по герою: в доме их набралось 245 на одного настоящего игрока (#803).
## В главе кампании набор свой — там правило молчит.
static func untouched(e: Dictionary) -> bool:
	if Game.in_mission() or bool(e.get("dead", false)):
		return false
	var stats = e.get("stats", {})
	if stats is Dictionary:
		for k in stats:
			if (stats[k] is int or stats[k] is float) and not is_zero_approx(float(stats[k])):
				return false
	var st = e.get("state", {})
	if not (st is Dictionary) or not ((st as Dictionary).get("pos") is Vector2):
		return false
	if ((st as Dictionary)["pos"] as Vector2).distance_to(World.spawn_point) > IDLE_DIST \
			and ((st as Dictionary)["pos"] as Vector2).distance_to(World.safe_spawn()) > IDLE_DIST:
		return false
	# Взял подарок рассвета (Perks) — уже играл: такого героя помним.
	if int((st as Dictionary).get("perks", 0)) != 0:
		return false
	var left: Dictionary = StarterKit.counts()
	for s in (st as Dictionary).get("inv", []):
		if not (s is Array) or (s as Array).size() < 2 or int(s[1]) <= 0:
			continue
		var id: int = int(s[0])
		if not left.has(id):
			return false
		left[id] = int(left[id]) - int(s[1])
	for id2 in left:
		if int(left[id2]) != 0:
			return false
	return true


## Запись «сервера» выделенного сервера из файла прежних версий: тогда его писали в файл
## как героя, а ключ у него с каждым запуском новый — запись на запуск. Узнаём по имени и
## месту: «сервер» висит над миром, игроку туда не попасть.
static func ghost_entry(e: Dictionary) -> bool:
	var st = e.get("state", {})
	if String(e.get("nick", "")) != Net.SERVER_NICK or not (st is Dictionary):
		return false
	var pos = (st as Dictionary).get("pos")
	return pos is Vector2 and (pos as Vector2).distance_to(Player.ghost_pos()) < 1.0


## Вернуть герою его запись (парковка или сохранение): позиция, HP, инвентарь,
## статистика. Погибший — в капсулу на базе; в --hardcore погибший остаётся зрителем.
static func restore_hero(p: Player, e: Dictionary) -> void:
	var st = e.get("state", {})
	if st is Dictionary and not (st as Dictionary).is_empty():
		p.load_state(st)
	var stats = e.get("stats", {})
	if stats is Dictionary:
		p.net_stats = (stats as Dictionary).duplicate(true)
	if not p.net_stats.has("deaths"):
		p.net_stats["deaths"] = 0
	if not (bool(e.get("dead", false)) or p.hp <= 0.0):
		return
	var sc: Node = p.get_tree().current_scene if p.is_inside_tree() else null
	if sc != null and bool(sc.get("hardcore")):
		p.hp = 0.0
		p.dead = true
		if p.net_role == Player.NetRole.PROXY:
			Net.send_on(2, NetCodec.Msg.COOP, NetCodec.encode_coop_death(-1.0, false), p.peer_id)
	else:
		p.respawn_at(Game.respawn_point())


# ------------------------------------------------------------------ СМЕРТЬ (D11)

## Хост: герой погиб (свой — из main.gd, прокси — из NetPlayers).
func on_hero_died(p: Player) -> void:
	if not _active or not Net.is_host() or Game.state != Game.State.PLAYING:
		return
	p.net_stats["deaths"] = int(p.net_stats.get("deaths", 0)) + 1
	if _hardcore():
		due.erase(p)
		_tell_death(p, -1.0, false)
		if _all_dead():
			Game.notify("Все котики выбились из сил.", Color(0.92, 0.28, 0.34))
			Game.set_state(Game.State.DEAD)
		return
	if _all_dead():
		due.clear()
		wipe_day = Game.day_number
		wipe_left = Balance.RESPAWN_DELAY
		for h in Game.players:
			if is_instance_valid(h) and h.dead:
				_tell_death(h, wipe_left, true)
		return
	due[p] = Balance.MP_RESPAWN_DELAY
	_tell_death(p, Balance.MP_RESPAWN_DELAY, false)


## Клиент: свой герой погиб (флаг OWN). COOP DEATH уже открыл экран — ничего; иначе
## экран с обычным сетевым отсчётом, COOP DEATH (надёжный канал) его поправит.
func on_own_died_client() -> void:
	var es: EndScreen = main.get("end_screen")
	if es == null or (es.visible and es.net_death):
		return
	es.show_net_death(Lore.epitaph(), Balance.MP_RESPAWN_DELAY, false)


## Все герои сессии мертвы (на связи и без: «без связи» урона не получает — жив).
func _all_dead() -> bool:
	var n: int = 0
	for h in Game.players:
		if not is_instance_valid(h) or bool(h.server_ghost):
			continue
		if not h.dead:
			return false
		n += 1
	return n > 0


## Владельцу — отсчёт и вид экрана смерти: свой герой хоста — сразу, прокси — COOP DEATH.
func _tell_death(p: Player, delay: float, wipe: bool) -> void:
	if p == _own():
		var es: EndScreen = main.get("end_screen")
		if es != null:
			es.show_net_death(Lore.epitaph(), delay, wipe)
	elif p.net_role == Player.NetRole.PROXY:
		Net.send_on(2, NetCodec.Msg.COOP, NetCodec.encode_coop_death(delay, wipe), p.peer_id)


func _process(delta: float) -> void:
	if not _active:
		return
	_spectate()
	_away_show(delta)
	if Net.is_host():
		_away_tell(delta)
		_transit_send(delta)
	if not Net.is_host() or Game.state != Game.State.PLAYING:
		return
	if wipe_left >= 0.0:
		wipe_left -= delta
		if wipe_left <= 0.0:
			_wipe_respawn()
		return
	for h in due.keys():
		if not is_instance_valid(h) or not h.dead:
			due.erase(h)
			continue
		due[h] = float(due[h]) - delta
		if float(due[h]) <= 0.0:
			due.erase(h)
			_respawn(h, _respawn_text())


## Респаун у ядра хозяина (нет ядра — капсула лагеря) без сдвига часов (D11).
func _respawn(h: Player, text: String) -> void:
	h.respawn_at(Game.respawn_point())
	if h == _own():
		var es: EndScreen = main.get("end_screen")
		if es != null:
			es.hide_end()
	h._notify(text, Color(1.0, 0.85, 0.6))


## Вайп — правило одиночной (main._respawn): все на базе; ночью — часы к рассвету, днём день идёт дальше.
func _respawn_text() -> String:
	if Game.core_placed():
		return "Котик проснулся у ядра. Мешок с вещами ждёт там, где он прилёг."   # i18n: таблица — строку целиком переводит получатель
	return "Котик проснулся в лагере. Мешок с вещами ждёт там, где он прилёг."   # i18n: таблица


func _wipe_respawn() -> void:
	wipe_left = -1.0
	for h in Game.players:
		if is_instance_valid(h) and h.dead:
			_respawn(h, "Котики проснулись в лагере. Мешки с вещами ждут там, где они прилегли.")   # i18n: таблица
	if not Game.in_mission() and Game.is_night() and Game.day_number == wipe_day:   # ADR-004: в главе ночь не перематывается — её надо пережить
		Game.time_of_day = Balance.NIGHT_END - 0.0005
		Game.advance_clock(0.001, true)


# ------------------------------------------------------------------ КАМЕРА ЗА ТОВАРИЩЕМ

## Свой герой мёртв: камера идёт за живым товарищем, A/D — следующий (шов ввода героя:
## клавиатура, сценарий, сенсор).
func _spectate() -> void:
	var own: Player = _own()
	if own == null or own.camera == null:
		return
	if not own.dead:
		_stop_spectating()
		return
	var alive: Array = []
	for h in Game.players:
		if h != own and is_instance_valid(h) and h.is_inside_tree() and not h.dead:
			alive.append(h)
	alive.sort_custom(func(a, b): return int(a.peer_id) < int(b.peer_id))
	var a_down: bool = own._key(KEY_A) or own._key(KEY_LEFT)
	var d_down: bool = own._key(KEY_D) or own._key(KEY_RIGHT)
	var step: int = (1 if d_down and not _d_prev else 0) - (1 if a_down and not _a_prev else 0)
	_a_prev = a_down
	_d_prev = d_down
	var i: int = alive.find(watching)
	if alive.is_empty():
		watching = null
	elif i < 0:
		watching = alive[0]
	elif step != 0:
		watching = alive[posmod(i + step, alive.size())]
	_spectating = true
	own.camera.position = (watching.global_position - own.global_position) if watching != null else Vector2.ZERO
	var es: EndScreen = main.get("end_screen")
	if es != null and es.net_death:
		var nick: String = String(watching.nick) if watching != null else ""
		if es.net_watch != nick:
			es.net_watch = nick
			es.queue_redraw()


func _stop_spectating() -> void:
	watching = null
	if not _spectating:
		return
	_spectating = false
	var own: Player = _own()
	if own != null and own.camera != null:
		own.camera.position = Vector2.ZERO
		own.camera.reset_smoothing()


# ------------------------------------------------------------------ СООБЩЕНИЯ

func _on_coop(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	var d: Dictionary = NetCodec.decode_coop(payload)
	match int(d.get("kind", 0)):
		NetCodec.CoopEv.DEATH:
			var es: EndScreen = main.get("end_screen")
			if es != null:
				es.show_net_death(Lore.epitaph(), float(d["delay"]), bool(d["wipe"]))
		NetCodec.CoopEv.RELAY:
			Game.net_apply_relay(d.get("have", {}), d.get("req", {}))
		NetCodec.CoopEv.CORE:
			Game.net_apply_core(int(d.get("arcs", 0)), d.get("cell", Vector2i(-1, -1)))
		NetCodec.CoopEv.SONG:
			if is_instance_valid(Game.star_echo):
				Game.star_echo.take(d["song"])
		NetCodec.CoopEv.AWAY:
			away_rows = d.get("rows", [])
			_away_t = AWAY_SHOW_SEC
			if not away_rows.is_empty():
				Game.notify(String(away_rows[0][0]), Away.COLOR, int(away_rows[0][1]))
		NetCodec.CoopEv.STATS:
			var team: Array = d["team"]
			Game.stats_mined = int(team[0])
			Game.stats_crafted = int(team[1])
			Game.stats_kills = int(team[2])
			Game.stats_deaths = int(team[3])
			net_lines = []
			for e in d["players"]:
				net_lines.append(_line(String(e[0]), int(e[1])))


# ------------------------------------------------------------------ ПОКА ТЕБЯ НЕ БЫЛО (ADR-018, С1)

## Хост: вошедшим, у кого есть отметка ухода, — что наработало их хозяйство и кто заходил.
func _away_tell(delta: float) -> void:
	if _away_due.is_empty():
		return
	for p in _away_due.keys():
		if not is_instance_valid(p):
			_away_due.erase(p)
			continue
		var rec: Array = _away_due[p]
		rec[0] = float(rec[0]) - delta
		if float(rec[0]) > 0.0:
			continue
		_away_due.erase(p)
		if rec[1] == null:
			p.tell(NetAway.tale_so_far(), Knock.COLOR)
			continue
		var rows: Array = NetAway.packs(p, rec[1])
		if rows.is_empty():
			continue
		if int(p.peer_id) == 1 or not Net.peers.has(int(p.peer_id)):
			continue
		Net.send_on(2, NetCodec.Msg.COOP, NetCodec.encode_coop_away(rows), int(p.peer_id))
		print("СЕТЬ: %s — карточка «пока тебя не было», строк %d" % [p.nick, rows.size()])


## Клиент: мир хоста уже здесь.
static func away_ready() -> bool:
	return Game.net_world != null and bool(Game.net_world.is_joined)


## Клиент: показать карточку, как только есть где (герой на месте, пауза собрана). Сценарии и
## автотест открывают её сами: под карточкой герой не ходит.
func _away_show(delta: float) -> void:
	# Кто зовёт, карточка узнаёт из самого мира (NetAway.filled) — а он ещё едет снимком.
	if away_rows.is_empty() or _away_t <= 0.0 or not away_ready():
		return
	_away_t -= delta
	if Game.scenario_mode or OS.get_cmdline_user_args().has("--test"):
		return
	if UI.pause == null or not UI.pause.can_pause():
		return
	var rows: Array = NetAway.filled(away_rows, Game.local_player)
	if rows.is_empty() or UI.pause.show_away(rows):
		away_rows = []
		_away_t = 0.0


## Сообщение всей команде: у себя и (хост) у каждого клиента.
static func team_notify(text: String, color: Color) -> void:
	Game.notify(text, color)
	if Net.is_host():
		Net.send(NetCodec.Msg.EVENT, NetCodec.encode_notify(Vector2.ZERO, text, color))


# ------------------------------------------------------------------ РАССВЕТ И ИТОГИ

func save_fair() -> void:
	if _active and Net.is_host() and Game.fair.has_members() and Game.state == Game.State.PLAYING \
			and not Game.scenario_mode and not OS.get_cmdline_user_args().has("--test"):
		save_now("выход с ярмарки")   # i18n: нет — повод записи для журнала


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not Net.dedicated:
		save_fair()


## Хост: автосохранение на каждом рассвете (D13). В --hardcore сохранений нет.
func _on_dawn(_day: int) -> void:
	NetLapse.sweep()   # чей срок вышел — хозяйство общее (выделенный сервер, этап С2)
	save_now("рассвет")   # i18n: нет — повод записи для журнала


## Хост: записать мир в слот автосохранения сейчас. why — повод для журнала: рассвет,
## последний игрок вышел, остановка сервера (ServerKeeper). false — не писали (не хост,
## --hardcore, глава кампании) или не вышло.
func save_now(why: String) -> bool:
	if not _active or not Net.is_host() or _hardcore() or Game.in_mission():   # ADR-004: в главе не пишем
		return false
	var slot: String = Save.net_auto_slot(String(Net.session.get("session_name", "")))
	if Save.save_game(slot):
		print("СЕТЬ: автосохранение «%s» (%s): %d Б, %.1f мс" % [slot, why, Save.last_size, Save.last_save_ms])
		return true
	push_warning("СЕТЬ: автосохранение не вышло: %s" % Save.last_error)
	return false


## Хост: конец забега — итоги команде (до глобального пакета с новым состоянием: канал 0).
func _on_state(s: int) -> void:
	if not _active or not Net.is_host() or s == Game.State.PLAYING:
		return
	var players: Array = []
	for r in _rows():
		players.append([r[0], r[1]])
	Net.send_on(0, NetCodec.Msg.COOP, NetCodec.encode_coop_stats(
			[Game.stats_mined, Game.stats_crafted, Game.stats_kills, Game.stats_deaths], players))


## [[ник, передышек], …] — герои на связи, потом запаркованные.
func _rows() -> Array:
	var out: Array = []
	for h in Game.players:
		if is_instance_valid(h) and not bool(h.server_ghost):
			out.append([String(h.nick), int(h.net_stats.get("deaths", 0))])
	for uid in Net.parked:
		var e: Dictionary = Net.parked[uid]
		out.append([String(e.get("nick", "")), int((e.get("stats", {}) as Dictionary).get("deaths", 0))])
	return out


static func _line(nick: String, deaths: int) -> String:
	return Tr.s("%s: передышек %d") % [nick, deaths]


## Строки личной статистики для экрана итогов (main._stats).
func stats_lines() -> Array:
	if not _active and net_lines.is_empty():
		return []
	if Net.is_client() or not _active:
		return net_lines
	var out: Array = []
	for r in _rows():
		out.append(_line(String(r[0]), int(r[1])))
	return out
