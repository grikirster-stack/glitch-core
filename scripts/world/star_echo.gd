class_name StarEcho
extends Node2D
## «Кто позвал первым?» — первое имя у дикого озера. Рисунок в мире, без
## коллизий и своего ввода. Цель E и тапа выбирает Player вместе с остальными.
## Проба песни живёт до ухода с берега. В файл летит только StarEchoSong.
##
## По сети озеро и голоса общие (ADR-039, правило 8): что упало, проснулось и названо, решает хост и шлёт всем
## (share → take), а лапу, пробу голосов и Гостя каждый видит у себя. Спел имя — клиент просит хост
## (InvOp.NAME), кто первый, того и имя.
##
## Наши миры не стучат: имя у них уже есть. Но свой мир котик видит и оттуда (visit): на горизонте — роща и
## вещи, которым он дал имена дома, и мяу-пианино зовёт их и здесь. Видит это только он сам.

const HIT := Rect2(-31, -73, 87, 77)
const REACH := 86.0
const CLOSE := 46.0
const BEAT := 0.39
const FLIGHT := 1.65
const NO_BANK := Vector2i(-1, -1)
## Лапа услышит котика клиента и чуть дальше: его место у хоста отстаёт.
const NET_SLACK := 32.0
const FAR := "Лапа не расслышала. Подойди к самой воде с лепестком!"   # i18n: таблица
const TAKEN := "За озером уже так поют. Выбери другой лепесток или форму!"   # i18n: таблица
# TRANSLATORS: котик прилетел в чужой мир на сервере, а на горизонте видна роща из его собственного мира; {name} — её имя из слогов: «Лу-лу»
const HELLO := "Посмотри на горизонт: твоя роща «{name}» видна и отсюда!"   # i18n: таблица
## Столько секунд после входа в наш мир она ждёт, пока пройдут его приветствия.
const HELLO_AFTER := 25.0
const Choir := preload("res://scripts/world/star_echo_choir.gd")
const Guest := preload("res://scripts/world/star_echo_guest.gd")
const Yard := preload("res://scripts/world/star_echo_yard.gd")
const Glint := preload("res://scripts/world/star_echo_glint.gd")

var bank := NO_BANK
## Клетка воды под ладонью.
var palm := NO_BANK
var preview: int = 0
var echo_pulse: float = 0.0
var voice_shape: int = 0
var choir := Choir.new()
## Луч упал рядом с лапой — она ловит солнечного зайчика.
var glint := Glint.new()
var _recovered := false
var _melody: Array[int] = []
var _guest_time := 0.0
var _guest_stage := 0
var _guest_at: Vector2
var _guest_source: Vector2
var _guest_dir := 1.0
var _guest_started := false
var _notes: int = 0
var _search: float = 0.0
var _fall: float = 0.0
var _from: Vector2
var _pulse: float = 0.0
var _next: float = 0.0
var _left: int = 0
var _source: Vector2
var _voice: int = 0
var _reply: bool = false
var _call: bool = false
## Звёздочка упала — показать, как она летит к озеру.
var _due: bool = false
var _away: bool = false
## Наш мир видим впервые: через столько секунд роща из дома отзовётся.
var _hello: float = 0.0
var _piano: MeowPiano
var _keys: int = 0
var _daily_seed: int = -1
var _daily_title: String
var _daily: bool = false
## Этот хлопок по зайчику слышно, и в какой день о нём уже сказали.
var _loud: bool = false
var _glint_day: int = 0


func _ready() -> void:
	Game.star_echo = self
	z_index = 4
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	reset()


func _exit_tree() -> void:
	if Game.star_echo == self:
		Game.star_echo = null


func reset() -> void:
	bank = NO_BANK
	_search = 0.0
	_fall = 0.0
	_call = false
	_due = false
	_hello = 0.0
	_away = false
	_recovered = false
	_guest_time = 0.0
	voice_shape = 0
	_daily_seed = -1
	glint = Glint.new()
	_glint_day = 0
	_cancel()
	_quiet()
	hide()


func worked(machine, shape: int = 0) -> void:
	Yard.record(machine, shape)


func _cancel() -> void:
	preview = 0
	choir.clear()


func enabled() -> bool:
	if Game.creative or Game.handmade or Game.in_mission() or Game.on_paper or WorldPack.active():
		return false
	# Небо и подсказка спрашивают каждый кадр. Не разбираем дату заново.
	if _daily_seed != Game.voyage.home_seed or _daily_title != Save.title:
		_daily_seed = Game.voyage.home_seed
		_daily_title = Save.title
		_daily = DailyTask.number() != 0
	return not _daily


## В гостях: наш мир на сервере, а котик — игрок со своего устройства.
func visiting() -> bool:
	return Net.is_client() and WorldPack.active()


## Есть кому петь: роща этого мира или своя, видная из гостей.
func sings() -> bool:
	return enabled() or visiting()


## Лапа проснулась и тянется из озера.
func waits() -> bool:
	return Game.star_song.awake and bank != NO_BANK and enabled()


func _peace() -> bool:
	var v := Game.voyage
	return not Game.raid_active and Game.raid_phase == Threat.RAID_NONE and not Game.relay_active \
			and not v.fueling and v.countdown < 0.0 and v.flight < 0.0


func grove_color() -> Color:
	if Game.star_song.color == 0 or not sings():
		return Color.TRANSPARENT
	return LightBud.tone_of(Game.star_song.color)


## Та же середина озера, что у указателя «Озеро». Чашу могла перенести
## воронка. При занятом удочкой берегу лапа уходит на противоположный.
func _find_bank() -> void:
	var home: int = World.beacon_cell.x
	if is_instance_valid(World.yard_signpost):
		home = World.world_to_cell(World.yard_signpost.global_position).x
	var best: int = 1 << 30
	var found := NO_BANK
	var water := NO_BANK
	for i in World.lakes.size():
		if Fishery.is_puddle(i):
			continue
		var lake: Array = Fishery.place(i)
		var x := int(lake[0])
		var w := int(lake[1])
		var y := int(lake[2])
		var mid: int = x + w / 2
		var distance := absi(mid - home)
		if distance >= best or w < 3:
			continue
		var first: int = 1 if mid >= home else -1
		for side: int in [first, -first]:
			var shore := Vector2i(x - 1 if side == 1 else x + w, y - 1)
			var palm := shore + Vector2i(2 * side, 1)
			if World.get_tile_v(palm) not in [IDs.T.WATER, IDs.T.ICE]:
				continue
			if side == first and _rod_near(shore):
				continue
			best = distance
			found = shore
			water = palm
			break
	if found != bank:
		_cancel()
		glint.clear()
		bank = found
	palm = water
	if bank != NO_BANK:
		global_position = World.cell_to_world(water) - Vector2(0, World.TILE * 0.5)


static func _rod_near(shore: Vector2i) -> bool:
	for dx in range(-2, 3):
		for dy in range(-1, 2):
			if World.machines.get(shore + Vector2i(dx, dy)) is WorkRod:
				return true
	return false


func bloomed(bud: LightBud) -> void:
	if not sings():
		return
	var song := Game.star_song
	if not song.awake:
		if Net.is_authority():
			var was := _seen()
			song.awake = true
			_changed(was)
	elif song.shape_for(bud.bloom) >= 0 and _peace() and is_instance_valid(Game.player) \
			and Game.player.global_position.distance_to(bud.global_position) < 280.0:
		_sing(song.tune(bud.bloom), bud.global_position, true, song.shape_for(bud.bloom))


func _process(delta: float) -> void:
	if visiting():
		_visit_tick(delta)
		return
	var song := Game.star_song
	var on: bool = Game.state == Game.State.PLAYING and is_instance_valid(Game.player) and enabled()
	var judge: bool = on and Net.is_authority()
	# Первые сумерки оставляем колокольчику. Быстрый садовник и старый
	# мир не ждут заката. Учитываем и цветок, выросший в отсутствие героя.
	if judge and not song.awake and Game.light_blooms > 0:
		song.awake = true
		share()
	if _due and not Game.is_dusk() and not Game.is_night():
		_due = false   # падала, пока котик сидел дома: днём звёздочки уже нет
	var evening: bool = not song.fallen and Game.day_number >= 2 and Game.is_dusk()
	if not on or not (song.awake or evening or _due or _fall > 0.0):
		if visible or _left > 0 or _keys > 0 or echo_pulse > 0.0:
			reset()
		return
	_search -= delta
	if _search <= 0.0:
		_search = 1.0
		_find_bank()
	if judge and _peace():
		_judge()
	var p = Game.player
	if Net.no_view or not _peace() or p.dead or p.indoors():
		_cancel()
		glint.clear()
		_guest_time = 0.0
		hide()
		_quiet()
		return
	_tick_song(delta)
	_tick_piano(p)
	_tick_guest(p, delta)
	if bank == NO_BANK:
		visible = _guest_time > 0.0
		if visible:
			queue_redraw()
		return
	if song.color != 0 and p.global_position.distance_squared_to(global_position) > 4.0 * REACH * REACH:
		_away = true
	if _due:
		_due = false
		_fall = FLIGHT
		_from = p.global_position + Vector2(-signf(global_position.x - p.global_position.x) * 165.0, -126.0)
	if _call:
		_call = false
		Game.notify("Из озера тянется лапа! Покажи ей лепесток света.", StarEchoArt.LIGHT)
	_fall = maxf(0.0, _fall - delta)
	visible = _fall > 0.0 or _guest_time > 0.0 or (song.awake and absf(p.global_position.x - global_position.x) < 1100.0)
	if preview != 0:
		var current := Choir.held(p.inv) if song.color != 0 else StarEchoSong.petal(p.inv)
		if not in_reach(p.global_position) or preview != current:
			_cancel()
			_quiet()
		elif _notes != _length(p):
			_try_voice(p, preview)
	_tick_glint(p, delta)
	if visible and PixelCanvas.can_draw():
		queue_redraw()


## Лапа охотится сама, а хлопок и песню слышит котик у озера. Примеряют имя, летит звезда или приплыл Гость — не
## до зайчика. Схема может водить им хоть всю ночь: о том, чтобы лапа не пела без конца, помнит glint.voice.
func _tick_glint(p, delta: float) -> void:
	if not visible or not Game.star_song.awake:
		glint.clear()
		return
	var began := glint.tick(delta, palm, _pulse, preview == 0 and _fall <= 0.0 and _guest_time <= 0.0)
	if began == Glint.UP:
		_loud = glint.voice >= 1.0 and _left == 0 and _keys == 0 and not KnockFx.playing() and not RollCallFx.playing() \
				and p.global_position.distance_to(global_position) < Glint.HEARD
		if _loud:
			glint.voice -= 1.0
			Sfx.play_at("bird_splash", global_position + Vector2(glint.at.x, 0), -14.0, 1.3)
	elif began == Glint.TOP and _loud:
		_caught(p)


## Цвет с именем лапа зовёт по имени, без имени — одной нотой. Роща не откликается, как и на мелодии схем.
func _caught(p) -> void:
	var shape := Game.star_song.shape_for(glint.mask)
	var tune: Array[int] = [glint.mask]
	if shape >= 0:
		tune = Game.star_song.tune(glint.mask)
	_sing(tune, global_position, false, maxi(shape, 0))
	if _glint_day == Game.day_number:
		return
	_glint_day = Game.day_number
	PlayDiary.act(p, "story", "glint")
	if not Profile.read_flag("story", "glint"):
		Profile.write_flag("story", "glint")
		p.tell(Glint.SAY, LightBud.tone_of(glint.mask))


# ------------------------------------------------------------------ В ГОСТЯХ

## Клиент получил снимок мира (Save.apply_join). В нашем мире имён нет — ставим свои, из профиля: у хоста они
## не появятся, клиент имён не рассылает.
func visit() -> void:
	if not visiting():
		return
	Game.star_song.load_state(Profile.read_grove(), false)
	var id: String = String(WorldPack.data.get("id", ""))
	if Game.star_song.color != 0 and not Profile.read_flag("grove", id):
		Profile.write_flag("grove", id)
		_hello = HELLO_AFTER


func _visit_tick(delta: float) -> void:
	var song := Game.star_song
	var p = Game.player
	if song.color == 0 or Game.state != Game.State.PLAYING or not is_instance_valid(p) or p.dead or p.indoors():
		if _left > 0 or _keys > 0 or echo_pulse > 0.0:
			_quiet()
		return
	_tick_song(delta)
	_tick_piano(p)
	if _hello > 0.0:
		_hello -= delta
		if _hello <= 0.0:
			_sing(song.tune(song.color), p.global_position, true, 0)
			Game.notify(Tr.f(HELLO, {"name": StarEchoSong.title(song.tune(song.color))}), grove_color())


## Имена своего мира — в профиль: их видно и из наших миров. Свой — тот, в который котик играет у себя; рощу
## друга, у которого он в гостях, помним, только пока своей нет.
func _keep_grove() -> void:
	if Net.no_view or not enabled():
		return
	var kept: Dictionary = Profile.read_grove()
	if Net.is_client() and kept.get("home") is bool and kept["home"]:
		return
	var d: Dictionary = Game.star_song.save_state()
	d.erase("dream")
	d["home"] = not Net.is_client()
	if kept != d:
		Profile.write_grove(d)


# ------------------------------------------------------------------ КТО СЧИТАЕТ МИР

## Дела двора — в копилку форм, звёздочка — в озеро. Котик хозяина мира бывает и дома, и на другом конце карты:
## хватит любого, кто сейчас на улице.
func _judge() -> void:
	var song := Game.star_song
	if not _recovered and song.awake:
		_recovered = true
		Yard.recover()
		if song.color != 0:
			_keep_grove()
	if not song.fallen and bank != NO_BANK and Knock.heroes().any(_outside):
		var was := _seen()
		song.fallen = true
		_changed(was)


static func _outside(h) -> bool:
	return is_instance_valid(h) and not h.dead and not h.indoors()


## Имя для формы shape (0 — роща): лепесток цвета mask, второй голос и сколько слогов. "" — имя дано, иначе
## почему нет. Клиент просит командой InvOp.NAME, поэтому место и лепесток сверяем заново.
func give_name(p, shape: int, mask: int, second: int, size: int) -> String:
	var song := Game.star_song
	if not enabled() or not song.awake or bank == NO_BANK or not _peace() or not _outside(p) or mask < 1 or mask > 7 \
			or p.global_position.distance_to(global_position) > REACH + (NET_SLACK if Net.is_online() else 0.0) \
			or not _has_petal(p.inv, mask, shape):
		return FAR
	var was := _seen()
	var tune: Array[int] = []
	if shape == 0:
		if song.color != 0:
			return TAKEN
		# Лапа снимает отпечаток. Не вынимаем предмет даже при полном рюкзаке.
		song.color = mask
		song.beats = clampi(size, 2, 3)
		tune = song.tune(mask)
		Chronicle.note("grove", "", "", song.color * 10 + song.beats)   # хроника мира
	else:
		if song.shape_for(second) < 0 and second != mask:
			return TAKEN
		tune = StarEchoSong.compose(mask, second, clampi(size, 2, 3))
		if not song.learn(shape, mask, tune):
			return TAKEN
	_changed(was)
	_tell_all(p, shape, mask, tune)
	return ""


## Радужный лепесток поёт первым голосом, красным, — но только роще.
static func _has_petal(inv, mask: int, shape: int) -> bool:
	return inv.count_of(Herbarium.petal(mask)) > 0 \
			or (shape == 0 and mask == StarEchoSong.voice(LightBud.RAINBOW) and inv.count_of(IDs.I.PETAL_RAINBOW) > 0)


## Кто дал имя, слышит о роще и о счёте голосов, остальные — кто его дал.
func _tell_all(p, shape: int, mask: int, tune: Array[int]) -> void:
	var called: String = StarEchoSong.packed(tune)
	var tone: Color = LightBud.tone_of(mask)
	var n: int = Game.star_song.words.size() + 1
	for h in Knock.heroes():
		if h == p and shape == 0:
			h.tell(Tr.pack("«%s!» Смотри, за озером выросла роща. Она поёт за тобой!", [called]), tone)
		elif h == p:
			h.tell(Tr.pack("%s «%s»! Голосов теперь %d из 7.", [Tr.word(StarEchoSong.SHAPES[shape]), called, n]), tone)
		else:
			# TRANSLATORS: по сети: {who} — имя котика друга, {what} — что выросло за озером («Озеро»), {name} — имя из слогов
			h.tell(Tr.pack("{who} даёт имя за озером: {what} «{name}»! Голосов теперь {n} из 7.", {"who": Chronicle.nick_of(p),
					"what": Tr.word(StarEchoSong.SHAPES[shape]), "name": called, "n": n}), tone)


## Что уже известно: упала, проснулась, цвет рощи, сколько имён.
func _seen() -> Array:
	var song := Game.star_song
	return [song.fallen, song.awake, song.color, song.words.size()]


func _changed(was: Array) -> void:
	_show_news(was)
	share()


## Хост: всем, что теперь за озером. Вошедшему это приносит снимок мира.
func share() -> void:
	if Net.is_host():
		Net.send_on(0, NetCodec.Msg.COOP, NetCodec.encode_coop_song(Game.star_song.save_state()))


## Что решили не здесь: клиенту — хост, серверу края — вселенная (Universe). Сон Гостя у каждого свой.
func take(d: Dictionary) -> void:
	var song := Game.star_song
	var was := _seen()
	d["dream"] = song.dream
	song.load_state(d, false)
	_changed(was)


## Что нового — каждому на экран: звёздочка летит, лапа зовёт, новое имя звучит и мигает на горизонте. Кто в
## это время примерял голос, начнёт заново: голос или форму мог занять друг.
func _show_news(was: Array) -> void:
	var song := Game.star_song
	if song.fallen and not was[0]:
		_due = true
		_search = 0.0
	if song.awake and not was[1]:
		_call = true
		_search = 0.0
	if song.color != 0 and was[2] == 0:
		_cancel()
		_sing(song.tune(song.color), global_position, true, 0)
		_keep_grove()
	elif song.words.size() > int(was[3]):
		var word: Dictionary = song.words.back()
		_cancel()
		_sing(song.tune(word.color), global_position, true, word.shape)
		_keep_grove()


# ------------------------------------------------------------------ КОТИК У ЛАПЫ

func in_reach(pos: Vector2) -> bool:
	return visible and bank != NO_BANK and global_position.distance_squared_to(pos) <= REACH * REACH \
			and Game.star_song.awake \
			and enabled() and _peace()


func target() -> Dictionary:
	return {"kind": Player.ET_STAR_ECHO, "cell": World.world_to_cell(global_position), "pos": global_position, "node": self}


func hit(at: Vector2) -> bool:
	var local := at - global_position
	return HIT.has_point(local - Vector2(StarEchoArt.bend(glint.lean, local.y), 0)) \
			or choir.choice(local, preview) != Choir.NONE


## Геймпад: пока котик примеряет имя, прицел достаёт до каждой головы и до рисунка формы. С берега до дальней —
## девять клеток, а стик дальше лап крестик не ведёт (GamePad.AIM_FAR). Мышь и палец показывают куда угодно.
const PAD_FAR := 216.0


static func pad_far(p) -> float:
	var echo: StarEcho = Game.star_echo
	return PAD_FAR if is_instance_valid(echo) and p == Game.player and echo.preview != 0 else GamePad.AIM_FAR


func _pointed(p) -> int:
	# Граница голосов может проходить посреди клетки. Сохраняем точный
	# выбор пальцем, иначе край головы иногда подтверждал имя вместо пробы.
	return choir.choice(p._mouse_pos() - global_position, preview)


func _length(p) -> int:
	return 3 if absf(p.global_position.x - global_position.x) < CLOSE else 2


func hint(p) -> String:
	var song := Game.star_song
	if song.color != 0:
		var pointed := _pointed(p)
		if preview != 0:
			if pointed == Choir.CHANGE:
				return tr("[E] — выбрать другую форму")
			if pointed > 0:
				return tr("[E] — выбрать второй голос")
			return tr("[E] %s «%s» · выбери голос над лапой") % [Tr.s(StarEchoSong.SHAPES[choir.shape]),
					StarEchoSong.title(choir.notes(preview, _length(p)))]
		var held := pointed if pointed > 0 else Choir.held(p.inv)
		var known := song.shape_for(held)
		if known > 0:
			return tr("[E] %s «%s»") % [Tr.s(StarEchoSong.SHAPES[known]), StarEchoSong.title(song.tune(held))]
		if held != 0 and known < 0:
			if song.next_shape() == 0:
				return tr("[E] — узнать, что построить во дворе")
			return tr("[E] Дать имя · %s · лепесток останется") % Tr.s(StarEchoSong.SHAPES[song.next_shape()])
		return tr("[E] — позвать рощу «%s»") % StarEchoSong.name_for(song.color, song.beats)
	var mask := StarEchoSong.petal(p.inv)
	if mask == 0:
		return tr("Лапа ждёт лепесток света")
	if preview != mask:
		return tr("[E] — показать лепесток. Он останется у тебя")
	var label := StarEchoSong.name_for(StarEchoSong.voice(mask), _length(p))
	if _length(p) == 2:
		return tr("[E] — спеть «%s». Шаг ближе — три слога") % label
	return tr("[E] — спеть «%s». Шаг назад — два слога") % label


func interact(p) -> void:
	if not in_reach(p.global_position):
		return
	var song := Game.star_song
	if song.color != 0:
		if _away:
			PlayDiary.act(p, "story", "paw_return")
			_away = false
		_interact_words(p)
		return
	var mask := StarEchoSong.petal(p.inv)
	if mask == 0:
		p.tell("На ладони — след лепестка. Посвети лучом на росток и принеси сюда лепесток.", StarEchoArt.LIGHT)
		return
	if preview != mask or _length(p) != _notes:
		_try_voice(p, mask)
		return
	_ask_name(p, 0, StarEchoSong.voice(mask), 0)


## Спел — имя даёт тот, кто считает мир: своему котику сразу, котику клиента — по команде.
func _ask_name(p, shape: int, mask: int, second: int) -> void:
	var size: int = _notes
	_cancel()
	if Net.is_authority():
		_named(p, shape, give_name(p, shape, mask, second, size))
	else:
		InvOps.send(NetCodec.InvOp.NAME, {"shape": shape, "color": mask, "second": second, "size": size},
				func(_ok: bool, no: String) -> void: _named(p, shape, no))


func _named(p, shape: int, no: String) -> void:
	if not is_instance_valid(p):
		return
	if no != "":
		p.tell(no, StarEchoArt.LIGHT)
	else:
		PlayDiary.act(p, "story", "grove" if shape == 0 else "star_word")


func _interact_words(p) -> void:
	var song := Game.star_song
	var mask := Choir.held(p.inv)
	if mask != preview:
		_cancel()
	var pointed := _pointed(p)
	if preview == 0:
		if pointed > 0:
			mask = pointed
		if mask == 0:
			mask = song.color
		var known := song.shape_for(mask)
		if known >= 0:
			_sing(song.tune(mask), global_position, true, known)
			if known == 0 and pointed == 0 and song.words.size() < StarEchoSong.EXTRA:
				p.tell(choir.clue(p.inv), StarEchoArt.LIGHT)
			return
		if song.next_shape() == 0:
			p.tell(Choir.wants(), StarEchoArt.LIGHT)
			return
		choir.begin(mask)
		_try_voice(p, mask)
		p.tell("Выбери второй голос сверху. Слева меняй форму. Нажми на лапу, чтобы спеть имя.", StarEchoArt.LIGHT)
		return
	if pointed == Choir.CHANGE:
		choir.pick(song.next_shape(choir.shape), mask)
	elif pointed > 0:
		choir.second = pointed
	elif _notes == _length(p):
		_ask_name(p, choir.shape, mask, choir.second)
		return
	_try_voice(p, mask)


func _try_voice(p, mask: int) -> void:
	preview = mask
	_notes = _length(p)
	if choir.shape != 0:
		_sing(choir.notes(mask, _notes), global_position, false, choir.shape)
	else:
		var voice := StarEchoSong.voice(mask)
		_sing(StarEchoSong.compose(voice, voice, _notes), global_position, false, 0)


func _quiet() -> void:
	_drop_piano()
	_left = 0
	_pulse = 0.0
	echo_pulse = 0.0


## У инструмента нет секундомера. Считаем только нажатия самого игрока.
## Автоматика продолжает играть свои мелодии и не заводит бесконечное эхо.
func piano_note(piano: MeowPiano, p) -> void:
	var song := Game.star_song
	if song.color == 0 or not is_instance_valid(p) or p != Game.player or not sings() or not _peace() or p.dead or p.indoors():
		return
	# Разные ноты можно сыграть на соседних инструментах или настроить
	# следующую клавишу на том же пианино. Верхнее ДО — отдельная октава.
	var mask := Herbarium.ORDER[piano.dir] if piano.dir >= 0 and piano.dir < 7 else 0
	if _keys == 0 or _keys == _melody.size() or _melody[_keys] != mask:
		var shape := song.shape_for(mask)
		if shape == -1:
			_drop_piano()
			return
		_quiet()
		voice_shape = shape
		_melody = song.tune(mask)
	if is_instance_valid(_piano) and _piano != piano:
		_piano.queue_redraw()
	_piano = piano
	_keys += 1
	if _keys == _melody.size():
		# Игрок уже исполнил свою партию. После паузы слышна только роща.
		_source = piano.global_position
		_reply = true
		_left = _melody.size()
		_next = BEAT * 2.0
		PlayDiary.act(p, "story", "grove_piano" if voice_shape == 0 else "word_piano")


func piano_tune(piano: MeowPiano) -> Array[int]:
	if _piano == piano and _keys > 0:
		return _melody
	var song := Game.star_song
	var mask := Herbarium.ORDER[piano.dir] if piano.dir >= 0 and piano.dir < 7 else 0
	return song.tune(mask if song.shape_for(mask) >= 0 else song.color)


func _drop_piano() -> void:
	if is_instance_valid(_piano):
		_piano.queue_redraw()
	_piano = null
	_keys = 0


func _tick_piano(p) -> void:
	if _keys == 0:
		return
	if not is_instance_valid(_piano) or (voice_shape == 0 and _piano.dir != Herbarium.ORDER.find(Game.star_song.color)) \
			or p.global_position.distance_squared_to(_piano.global_position) > REACH * REACH:
		_drop_piano()
	elif _keys == _melody.size():
		if _left == 0 and echo_pulse <= 0.0:
			_drop_piano()
		else:
			_piano.queue_redraw()


func draw_piano(piano: MeowPiano) -> void:
	if piano == _piano and _keys > 0 and PixelCanvas.can_draw():
		StarEchoArt.draw_keys(piano, _keys, _melody.size(), LightBud.tone_of(_melody[0]), echo_pulse)


func _sing(tune: Array[int], at: Vector2, reply: bool, shape: int) -> void:
	_quiet()
	_source = at
	_melody = tune
	voice_shape = shape
	_reply = reply
	_left = tune.size() * (2 if reply else 1)
	_next = 0.0


## Голос цвета mask прозвучал не у берега (перекличка, RollCallFx): островок с этим именем на горизонте мигает в
## ответ.
func wink(mask: int) -> void:
	var shape := Game.star_song.shape_for(mask)
	if shape >= 0 and grove_color().a > 0.0:
		voice_shape = shape
		echo_pulse = 1.0


func _tick_song(delta: float) -> void:
	_pulse = maxf(0.0, _pulse - delta / BEAT)
	echo_pulse = maxf(0.0, echo_pulse - delta / BEAT)
	if _left <= 0:
		return
	_next -= delta
	if _next > 0.0:
		return
	var n := _melody.size()
	_voice = _melody[posmod(-_left, n)]
	var answer: bool = _reply and _left <= n
	if answer:
		echo_pulse = 1.0
	else:
		_pulse = 1.0
	Sfx.play_at("cat_meow", _source, -11.0 if answer else -5.0, StarEchoSong.pitch(_voice))
	_left -= 1
	_next = BEAT * (2.0 if _reply and _left == n else 1.0)


## Доли ночи: раньше первой Гость не прилетает — отряд ниндзя приходит с первой её секундой; после второй
## прилетает и при ниндзя: они не отстают от котика до рассвета.
const GUEST_FROM := 0.03
const GUEST_TILL := 0.7
## Ближе стольких px заколдованный ниндзя мешает слушать.
const NINJA_NEAR := 480.0


## Сну не место под звёздочками ниндзя: Гость подождёт, пока их расколдуют или от них уйдут.
static func _noisy(p) -> bool:
	var night: float = fposmod(Game.time_of_day - Balance.NIGHT_START, 1.0) / (1.0 - Balance.NIGHT_START + Balance.NIGHT_END)
	if night < GUEST_FROM:
		return true
	return night < GUEST_TILL and p.get_tree().get_nodes_in_group("ninja").any(func(n) -> bool:
		return (int(n.get("flags")) & CatMob.F_FREED) == 0 and n.global_position.distance_to(p.global_position) < NINJA_NEAR)


## Гость прилетает в первую спокойную ночь после третьего имени. Если
## игрок ушёл в дом до песни или начался налёт, сон ещё можно застать.
func _tick_guest(p, delta: float) -> void:
	var song := Game.star_song
	if song.words.size() < 2:
		return
	if _guest_time <= 0.0:
		var stage := 7 if song.words.size() >= 6 else (5 if song.words.size() >= 4 else 3)
		if song.dream >= stage or not Game.is_night() or _left > 0 or _keys > 0 or preview != 0 or RollCallFx.playing() \
				or _noisy(p):
			return   # поют там или рядом ниндзя — Гость подождёт
		if FarmGoal._depth(World.world_to_cell(p.global_position)) > 2:
			return
		_guest_stage = stage
		_guest_started = false
		_guest_dir = -1.0 if global_position.x < p.global_position.x else 1.0
		_guest_at = p.global_position + Vector2(112.0 * _guest_dir, -24)
	_guest_time += delta
	_guest_at.x += delta * 9.0 * _guest_dir
	if not _guest_started and _guest_time >= 1.7:
		if _left > 0 or _keys > 0 or preview != 0:
			_guest_time = 0.0
			return
		if p.global_position.distance_squared_to(_guest_at) > 250.0 * 250.0:
			_guest_time = 0.0
			return
		_guest_started = true
		_guest_source = _guest_at
		_sing(song.tune(song.color), _guest_source, false, 0)
		var latest: Array[int] = song.words.back().notes
		p.tell(Tr.pack("Гость во сне: «%s… Там у вещей не было имён. Теперь они зовут друг друга. %s!»", [
				StarEchoSong.name_for(song.color, song.beats), StarEchoSong.title(latest)]), StarEchoArt.LIGHT)
	if _guest_started and _source == _guest_source and song.dream < _guest_stage and _left == 0:
		if not _reply:
			# Последняя названная вещь впервые отвечает самой роще.
			var last: Dictionary = song.words.back()
			_sing(song.tune(last.color), _guest_source, true, last.shape)
			_left = _melody.size()
			_next = 2.0 * BEAT
		elif echo_pulse > 0.0:
			song.dream = _guest_stage
			PlayDiary.act(p, "story", "star_dream")
	if _guest_time > 8.0:
		_guest_time = 0.0


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	if _guest_time > 0.0:
		var at := _guest_at - global_position
		Guest.draw_guest(self, at, _guest_time, _pulse if _guest_started else 0.0, grove_color())
		if _guest_stage >= 5:
			var dx := 64.0 if _guest_dir > 0.0 else -42.0
			Guest.draw_flowers(self, at + Vector2(dx, 9), _guest_time, 2 if _guest_stage == 7 else 1)
	if bank == NO_BANK:
		return
	if _fall > 0.0:
		var t: float = _fall / FLIGHT
		# Ускорение к озеру. Даже при дальнем береге начало следа видно у дома.
		var at: Vector2 = (_from - global_position) * (1.0 - pow(1.0 - t, 2.0))
		draw_line(at, at + (_from - global_position).normalized() * 58.0, Color("#FFF3A994"), 2.0)
		StarEchoArt.draw_star(self, at, 1.2)
	var song := Game.star_song
	if not song.awake:
		return
	var color: int = StarEchoSong.voice(preview) if preview != 0 else song.color
	var solo := song.words.is_empty() and choir.shape == 0
	StarEchoArt.draw_paw(self, LightBud.tone_of(color), Game.game_time, _pulse, color != 0 and solo, song.color != 0,
			glint.lean, glint.dip)
	glint.draw(self)
	choir.draw(self, preview, _voice, maxf(_pulse, echo_pulse))
	if preview != 0:
		var n := _melody.size()
		for i in n:
			var dot := Vector2((i - (n - 1) * 0.5) * 10.0, -78)
			if choir.shape != 0:
				dot += Vector2(47, 42)
			StarEchoArt.draw_star(self, dot, 0.54 if _left == n - i - 1 else 0.34)
