class_name StarEcho
extends Node2D
## «Кто позвал первым?» — первое имя у дикого озера. Рисунок в мире, без
## коллизий и своего ввода. Цель E и тапа выбирает Player вместе с остальными.
## Проба песни живёт до ухода с берега. В файл летит только StarEchoSong.

const HIT := Rect2(-31, -73, 87, 77)
const REACH := 86.0
const CLOSE := 46.0
const BEAT := 0.39
const FLIGHT := 1.65
const NO_BANK := Vector2i(-1, -1)

var bank := NO_BANK
var preview: int = 0
var echo_pulse: float = 0.0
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
var _away: bool = false
var _piano: MeowPiano
var _keys: int = 0
var _daily_seed: int = -1
var _daily_title: String
var _daily: bool = false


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
	_away = false
	_daily_seed = -1
	preview = 0
	_quiet()
	hide()


func enabled() -> bool:
	if Net.is_online() or Game.creative or Game.handmade or Game.in_mission() or Game.on_paper or WorldPack.active():
		return false
	# Небо и подсказка спрашивают каждый кадр. Не разбираем дату заново.
	if _daily_seed != Game.voyage.home_seed or _daily_title != Save.title:
		_daily_seed = Game.voyage.home_seed
		_daily_title = Save.title
		_daily = DailyTask.number() != 0
	return not _daily


func _peace() -> bool:
	var v := Game.voyage
	return not Game.raid_active and Game.raid_phase == Threat.RAID_NONE and not Game.relay_active \
			and not v.fueling and v.countdown < 0.0 and v.flight < 0.0


func grove_color() -> Color:
	if Game.star_song.color == 0 or not enabled():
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
		preview = 0
		bank = found
	if bank != NO_BANK:
		global_position = World.cell_to_world(water) - Vector2(0, World.TILE * 0.5)


static func _rod_near(shore: Vector2i) -> bool:
	for dx in range(-2, 3):
		for dy in range(-1, 2):
			if World.machines.get(shore + Vector2i(dx, dy)) is WorkRod:
				return true
	return false


func bloomed(bud: LightBud) -> void:
	if not enabled():
		return
	var song := Game.star_song
	if not song.awake:
		song.awake = true
		_call = true
		_search = 0.0
	elif song.color == bud.bloom and _peace() and is_instance_valid(Game.player) \
			and Game.player.global_position.distance_to(bud.global_position) < 280.0:
		# Дома росток зовёт первым — даже если котик ушёл от озера.
		_sing(song.color, song.beats, bud.global_position, true)


func _process(delta: float) -> void:
	var song := Game.star_song
	# Первые сумерки оставляем колокольчику. Быстрый садовник и старый
	# мир не ждут заката. Учитываем и цветок, выросший в отсутствие героя.
	if not song.awake and Game.light_blooms > 0 and enabled():
		song.awake = true
	if Game.state != Game.State.PLAYING or not is_instance_valid(Game.player) \
			or (not song.awake and _fall <= 0.0 and (song.fallen or Game.day_number < 2 or not Game.is_dusk())) or not enabled():
		if visible or _left > 0 or _keys > 0 or echo_pulse > 0.0:
			reset()
		return
	var p = Game.player
	if not _peace() or p.dead or p.indoors():
		preview = 0
		hide()
		_quiet()
		return
	_tick_song(delta)
	_tick_piano(p)
	_search -= delta
	if _search <= 0.0:
		_search = 1.0
		_find_bank()
	if bank == NO_BANK:
		hide()
		return
	if song.color != 0 and p.global_position.distance_squared_to(global_position) > 4.0 * REACH * REACH:
		_away = true
	if not song.fallen:
		song.fallen = true
		_fall = FLIGHT
		_from = p.global_position + Vector2(-signf(global_position.x - p.global_position.x) * 165.0, -126.0)
	if _call:
		_call = false
		Game.notify("Из озера тянется лапа! Покажи ей лепесток света.", StarEchoArt.LIGHT)
	_fall = maxf(0.0, _fall - delta)
	visible = _fall > 0.0 or (song.awake and absf(p.global_position.x - global_position.x) < 1100.0)
	if preview != 0:
		if not in_reach(p.global_position) or preview != StarEchoSong.petal(p.inv):
			preview = 0
			_quiet()
		elif _notes != _length(p):
			_try_voice(p, preview)
	if visible and PixelCanvas.can_draw():
		queue_redraw()


func in_reach(pos: Vector2) -> bool:
	return visible and bank != NO_BANK and global_position.distance_squared_to(pos) <= REACH * REACH \
			and Game.star_song.awake \
			and enabled() and _peace()


func target() -> Dictionary:
	return {"kind": Player.ET_STAR_ECHO, "cell": World.world_to_cell(global_position), "pos": global_position, "node": self}


func _length(p) -> int:
	return 3 if absf(p.global_position.x - global_position.x) < CLOSE else 2


func hint(p) -> String:
	var song := Game.star_song
	if song.color != 0:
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
		_sing(song.color, song.beats, global_position, true)
		return
	var mask := StarEchoSong.petal(p.inv)
	if mask == 0:
		p.tell("На ладони — след лепестка. Посвети лучом на росток и принеси сюда лепесток.", StarEchoArt.LIGHT)
		return
	if preview != mask or _length(p) != _notes:
		_try_voice(p, mask)
		return
	# Лапа снимает отпечаток. Не вынимаем предмет даже при полном рюкзаке.
	song.color = StarEchoSong.voice(mask)
	song.beats = _notes
	PlayDiary.act(p, "story", "grove")
	preview = 0
	_sing(song.color, song.beats, global_position, true)
	p.tell(Tr.pack("«%s!» Смотри, за озером выросла роща. Она поёт за тобой!", [
			StarEchoSong.name_for(song.color, song.beats)]), grove_color())


func _try_voice(p, mask: int) -> void:
	preview = mask
	_notes = _length(p)
	_sing(StarEchoSong.voice(mask), _notes, global_position, false)


func _quiet() -> void:
	_drop_piano()
	_left = 0
	_pulse = 0.0
	echo_pulse = 0.0


## У инструмента нет секундомера. Считаем только нажатия самого игрока.
## Автоматика продолжает играть свои мелодии и не заводит бесконечное эхо.
func piano_note(piano: MeowPiano, p) -> void:
	var song := Game.star_song
	if song.color == 0 or not is_instance_valid(p) or p != Game.player or not enabled() or not _peace() or p.dead or p.indoors():
		return
	if not _right_key(piano):
		_drop_piano()
		return
	if _piano != piano or _keys == song.beats:
		_quiet()
		_piano = piano
	_keys += 1
	if _keys == song.beats:
		# Игрок уже исполнил свою партию. После паузы слышна только роща.
		_source = piano.global_position
		_voice = song.color
		_reply = true
		_left = song.beats
		_next = BEAT * 2.0
		PlayDiary.act(p, "story", "grove_piano")


func _right_key(piano: MeowPiano) -> bool:
	return piano.dir == Herbarium.ORDER.find(Game.star_song.color)


func _drop_piano() -> void:
	if is_instance_valid(_piano):
		_piano.queue_redraw()
	_piano = null
	_keys = 0


func _tick_piano(p) -> void:
	if _keys == 0:
		return
	if not is_instance_valid(_piano) or not _right_key(_piano) \
			or p.global_position.distance_squared_to(_piano.global_position) > REACH * REACH:
		_drop_piano()
	elif _keys == Game.star_song.beats:
		if _left == 0 and echo_pulse <= 0.0:
			_drop_piano()
		else:
			_piano.queue_redraw()


func draw_piano(piano: MeowPiano) -> void:
	if piano == _piano and _keys > 0 and PixelCanvas.can_draw():
		StarEchoArt.draw_keys(piano, _keys, Game.star_song.beats, grove_color(), echo_pulse)


func _sing(mask: int, n: int, at: Vector2, reply: bool) -> void:
	_quiet()
	_source = at
	_voice = mask
	_reply = reply
	_left = n * (2 if reply else 1)
	_next = 0.0


func _tick_song(delta: float) -> void:
	_pulse = maxf(0.0, _pulse - delta / BEAT)
	echo_pulse = maxf(0.0, echo_pulse - delta / BEAT)
	if _left <= 0:
		return
	_next -= delta
	if _next > 0.0:
		return
	var answer: bool = _reply and _left <= Game.star_song.beats
	if answer:
		echo_pulse = 1.0
	else:
		_pulse = 1.0
	Sfx.play_at("cat_meow", _source, -11.0 if answer else -5.0, StarEchoSong.pitch(_voice))
	_left -= 1
	_next = BEAT * (2.0 if _reply and _left == Game.star_song.beats else 1.0)


func _draw() -> void:
	if not PixelCanvas.can_draw():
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
	var color: int = song.color if song.color != 0 else StarEchoSong.voice(preview)
	StarEchoArt.draw_paw(self, LightBud.tone_of(color), Game.game_time, _pulse, color != 0, song.color != 0)
	if preview != 0:
		for i in _notes:
			var dot := Vector2((i - (_notes - 1) * 0.5) * 10.0, -78)
			StarEchoArt.draw_star(self, dot, 0.54 if _left == _notes - i - 1 else 0.34)
