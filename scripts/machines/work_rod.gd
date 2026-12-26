class_name WorkRod
extends Workplace
## Удочка (docs/workers.md § 4, этап 3 хозяйства): рогулька с удилищем на берегу. Рыбу ловят
## из запаса водоёма (Fishery): она размножается сама, но выловленную до дна ждут долго.
##
##   * Свободная удочка — для героя: E — закинуть; поплавок нырнул — сразу E. Рано — леска
##     смотана, поздно — сорвалась. Чем больше рыбы в озере, тем скорее клюёт. Рыбка — в кошелёк.
##   * С работником — рыбачит он: за световой день берёт долю ROD_SHARE запаса и кладёт рыбки
##     в копилку рядом — ту самую, из которой работникам платят.
##   * Вода нужна не дальше ROD_REACH клеток (лёд, промёрзший до дна, не в счёт); водоём мельче
##     POND_MIN_CELLS рыбу не держит;
##     рыбы меньше FISH_MIN — не клюёт: последним надо размножиться.
## Считает хост; клиенту — хвост net_state (заброс, запас, где поплавок).

## Заброс героя: леска смотана, поплавок на воде, клюёт.
enum Cast { IDLE, CAST, BITE }

const NET_ROD: int = 4
## Дальше стольких клеток поплавок не забросить и через лёд: смещение воды едет в четырёх битах
## (net_state). Самый пологий берег озера промерзает на четыре клетки (World._carve_lake), и
## трёх клеток от его края хватает ровно.
const ICE_REACH: int = 7
## Как завести рыбу в пустой воде (E у удочки, когда рыбок для неё нет): ребёнок 21.12.2026 выкопал
## пруд, налил воды, поставил удочку и нанял рыбака — и не понял, откуда берётся рыба; 23.12.2026 —
## «её там постоянно нет, и на это никак не повлиять». Есть рыбки — E выпускает их само (_restock).
# i18n: таблица
const STOCK_HOW: String = "Рыбы в воде нет. Положи в копилку рядом две рыбки и нажми [E] у удочки: они уйдут в воду и расплодятся. Или принеси рыбку в ведре с водой."
## Чем рыбак кормит рыбу из сундука рядом: сначала то, что дешевле.
const FEED: Array[int] = [IDs.I.SEED_SPRUCE, IDs.I.MUSHROOM, IDs.I.COCONUT, IDs.I.CHERRY, IDs.I.APPLE]
const C_ROD: Color = Color("#7A5230")
const C_ROD_HI: Color = Color("#B07A48")
const C_LINE: Color = Color(0.92, 0.92, 0.96, 0.9)
const C_FLOAT: Color = Color("#E0483E")
const C_FLOAT_W: Color = Color("#FFF4EA")
const C_FISH: Color = Color("#6FB8E8")
const C_FISH_D: Color = Color("#4E8FC0")
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)
const C_GOLD: Color = Color("#FFD24A")
const C_TEXT: Color = Color(1.0, 0.97, 0.86)
const C_HOLE: Color = Color("#1E4A6E")
const C_CHIP: Color = Color("#F2FBFF")

var cast: int = Cast.IDLE
## Смещение до клетки воды, где поплавок (ZERO — воды рядом нет).
var water: Vector2i = Vector2i.ZERO
## Запас водоёма: рыб и предел (0 — мелко, рыбе негде жить).
var fish_n: int = 0
var fish_cap: int = 0
## Якорь общей записи водоёма для совета ярмарки; только локальный замер, не сеть.
var pond_anchor: Vector2i = Vector2i(-1, -1)
## Рыба подкормлена: смену растёт вдвое быстрее (на воде — крошки корма).
var fed: bool = false
var _cast_t: float = 0.0
var _angler = null
var _look_t: float = 0.0
var _carry: int = 0
var _splash_t: float = 0.0


func _init() -> void:
	super()   # слушает луч
	kind = "Rod"
	z_index = 3


func has_time_animation() -> bool:
	return worker > 0 or cast != Cast.IDLE or _splash_t > 0.0


func job_key() -> String:
	return "ловит рыбу у удочки"   # i18n: таблица


func place_key() -> String:
	return "удочка"   # i18n: таблица


# ------------------------------------------------------------------ ВОДА

## Ближайшая вода: первая клетка воды в столбце не дальше ROD_REACH клеток вбок (сверху вниз,
## сквозь воздух и лёд — в снегу рыбачат из лунки). У берега озеро мелкое и в снежном краю
## промёрзло до дна: такие столбцы льда не в счёт, лунка — за ними. Раньше удочка на берегу
## замёрзшего озера отвечала «нужна вода рядом». ZERO — нет.
func _find_water() -> Vector2i:
	var frozen: Array[int] = [0, 0]   # столбцов сплошного льда пройдено вправо и влево
	for k in range(1, ICE_REACH + 1):
		for side in 2:
			if k - frozen[side] > Balance.ROD_REACH:
				continue
			var dx: int = k if side == 0 else -k
			var ice: bool = false
			for dy in range(0, 5):
				var t: int = World.get_tile(cell.x + dx, cell.y + dy)
				if t == IDs.T.WATER:
					return Vector2i(dx, dy)
				if t != IDs.T.AIR and t != IDs.T.ICE:
					break
				ice = ice or t == IDs.T.ICE
			if ice:
				frozen[side] += 1
	return Vector2i.ZERO


## Водоём удочки ({} — воды нет).
func body() -> Dictionary:
	return Fishery.body_at(cell + water) if water != Vector2i.ZERO else {}


## Раз в пару секунд (хост): где вода и сколько в ней рыбы — для подсказки, рисунка и сети.
func _look() -> void:
	var was: Array = [water, fish_n, fish_cap, fed]
	water = _find_water()
	var b: Dictionary = body()
	fish_n = Fishery.count(b)
	fish_cap = int(b.get("cap", 0))
	pond_anchor = b.get("cell", Vector2i(-1, -1))
	fed = float(b.get("fed", 0.0)) > 0.0
	if was != [water, fish_n, fish_cap, fed]:
		queue_redraw()


## Датчику вплотную (ADR-036): «ЯЩИК» — пруд почти у предела, «ПУСТО» — рыбы меньше половины.
## Половина не случайна: при ней рыба прирастает быстрее всего (Fishery), и пруд, где удочка по
## лучу отдыхает ниже половины, отдаёт за смену больше, чем выловленный до дна.
func sense_full() -> bool:
	return fish_cap > 0 and fish_n * 10 >= fish_cap * 9


func sense_low() -> bool:
	return fish_cap > 0 and fish_n * 2 < fish_cap


## Счёт на бумаге: датчик «ПУСТО» вплотную смотрит на пруд и без хозяина. Каким был свет от него,
## известно (горит ли датчик и стоит ли место): по этому и видно, велит ли схема стоять.
func paper_stop() -> bool:
	var s: BeamSensor = _low_sensor()
	if s == null or s.on != told_stop():
		return told_stop()
	_look()
	return sense_low()


func _process(delta: float) -> void:
	# Уже вынутая рыба принадлежит хозяину удочки. Перед сном, сменой
	# работника или после загрузки место сбросит ходку, но не её улов.
	if _carry > 0 and Net.is_authority() and (state != St.WORK or worker <= 0 or _sleeps_now() or paid_day != Game.day_number):
		_finish_trip()
	super(delta)
	if _splash_t > 0.0:
		_splash_t = maxf(0.0, _splash_t - delta)
		queue_redraw()
	if not Net.is_authority() or _destroyed:
		return
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = 2.0
		_look()
	if cast == Cast.IDLE:
		return
	# Наняли работника или рыбак отошёл — леска смотана.
	var gone: bool = _angler == null or not is_instance_valid(_angler) or bool(_angler.get("dead")) \
			or (_angler as Node2D).global_position.distance_to(global_position) > float(Balance.ROD_HERO_CELLS * World.TILE)
	if worker > 0 or gone:
		_reel()
		return
	_cast_t -= delta
	if _cast_t > 0.0:
		return
	if cast == Cast.CAST:
		cast = Cast.BITE
		_cast_t = Balance.ROD_BITE_WINDOW
		_sound("pickup", -6.0, 1.7)
		queue_redraw()
	else:
		var who = _angler
		_reel()
		if who.has_method("tell"):
			who.tell("Сорвалась! Жми [E] сразу, как поплавок нырнёт.", Color(1.0, 0.8, 0.6))


func _reel() -> void:
	cast = Cast.IDLE
	_angler = null
	_cast_t = 0.0
	queue_redraw()


# ------------------------------------------------------------------ ГЕРОЙ

## E у удочки (хост и одиночная). С работником — погладить и узнать, как дела; свободная —
## закинуть, а когда клюёт — тянуть.
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	# Плод в лапе — корм рыбе (и у удочки с работником).
	if cast == Cast.IDLE and p.get("inv") != null and WormPets.is_treat(int(p.inv.selected_stack().id)):
		_feed(p)
		return
	if worker > 0:
		super(p)
		# Вода пуста: рыбак ждал бы вечно — рыба в своём пруду сама не заводится.
		_look()
		if water != Vector2i.ZERO and fish_cap > 0 and fish_n < 1:
			_restock(p)
		return
	_look()
	if water == Vector2i.ZERO:
		p.tell(Tr.pack("Удочке нужна вода не дальше %d клеток: поставь её на берегу.", [Balance.ROD_REACH]), Color(1.0, 0.85, 0.6))
		return
	if fish_cap <= 0:
		p.tell(Tr.pack("Тут мелко: рыбе нужно хотя бы %d клеток воды.", [Balance.POND_MIN_CELLS]), Color(1.0, 0.85, 0.6))
		return
	if cast != Cast.IDLE and p != _angler:
		p.tell("Удочка занята: рыбачит другой котик.", Color(1.0, 0.85, 0.6))
		return
	match cast:
		Cast.IDLE:
			var b: Dictionary = body()
			# Рыба в зарыбленном пруду принадлежит хозяину (NetLapse.pond_locked).
			if NetLapse.pond_locked(b, WormPets.uid_of(p)):
				p.tell(NetLapse.pond_pack(Fishery.owner_of(b)), Color(1.0, 0.85, 0.6))
				return
			if fish_n < 1:
				_restock(p)
				return
			if not Fishery.bites(b):
				p.tell(Tr.pack("Не клюёт: %s. Дай ей подрасти — рыба размножается сама, а в пустом озере некому.", [Fishery.stock_word(
						fish_n, fish_cap)]), Color(1.0, 0.85, 0.6))
				return
			cast = Cast.CAST
			_angler = p
			_cast_t = Fishery.bite_time(float(b["fish"]), randf())
			_sound("place", -10.0, 1.3)
			if not p.has_meta("rod_taught"):
				p.set_meta("rod_taught", true)
				p.tell("Удочка заброшена! Жди: поплавок нырнёт — сразу жми [E].", Color(0.75, 0.95, 1.0))
		Cast.CAST:
			_reel()
			p.tell("Рано! Леска смотана. Закинь снова и жди, пока поплавок нырнёт.", Color(1.0, 0.85, 0.6))
		Cast.BITE:
			var pond: Dictionary = body()
			if NetLapse.pond_locked(pond, WormPets.uid_of(p)):
				_reel()
				p.tell(NetLapse.pond_pack(Fishery.owner_of(pond)), Color(1.0, 0.85, 0.6))
				return
			var caught: bool = Fishery.take(pond)
			_reel()
			_look()
			if not caught:
				p.tell("Сорвалась!", Color(1.0, 0.8, 0.6))
				return
			_splash_t = 0.6
			_sound("coin", -8.0, 1.2)
			if int(p.inv.selected_stack().id) == IDs.I.BUCKET_WATER:
				# В лапах ведро воды — рыбка живой попадает в него: малёк для своего пруда.
				p.inv.remove_at(p.inv.selected, 1)
				var left: int = p.inv.add(IDs.I.BUCKET_FISH, 1)
				if left > 0:
					ItemEntity.drop(IDs.I.BUCKET_FISH, left, p.global_position)
				p.tell("Рыбка — в ведре с водой! Выпусти её в свой пруд: двух хватит, чтобы он ожил.", Color(0.75, 1.0, 0.7))
			else:
				Game.give_fish(p, 1, "", 0, "rod")
				Farm.note(WormPets.uid_of(p), "fish", 1)
				p.tell(Tr.pack("Рыбка поймана! В воде осталось: %s.", [Fishery.stock_word(fish_n, fish_cap)]), Color(0.75, 1.0, 0.7))
	queue_redraw()


## Откуда герою p взять рыбок для пустой воды: "pail" — казна хозяйства, "wallet" — свой кошелёк
## (только герой этого компьютера: кошелёк лежит в его профиле), "" — неоткуда.
func stock_from(p) -> String:
	if linked_pail() != null and mine(p):
		for m in FishPail.of_owner(owner_uid):
			if (m as FishPail).fish >= Balance.FISH_RESTOCK:
				return "pail"
	if p == Game.local_player and (Game.creative or Game.wallet() >= Balance.FISH_RESTOCK):
		return "wallet"
	return ""


## Вода у удочки пуста: выпустить в неё двух рыбок — из копилки, а нет — из кошелька. Ловить их
## обратно невыгодно: последняя не клюёт, так что купить этим очки ярмарки нельзя.
func _restock(p) -> void:
	var b: Dictionary = body()
	if NetLapse.pond_locked(b, WormPets.uid_of(p)):
		p.tell(NetLapse.pond_pack(Fishery.owner_of(b)), Color(1.0, 0.85, 0.6))
		return
	var from: String = stock_from(p)
	var n: int = Balance.FISH_RESTOCK
	if from == "pail" and not FishPail.pay(linked_pail(), owner_uid, n):
		from = ""
	if from == "wallet" and not Game.creative:
		if Profile.spend_fish(n, "", Game.fish_account()):
			PlayDiary.paid(n, "pond")
		else:
			from = ""
	if from == "":
		p.tell(STOCK_HOW, Color(1.0, 0.85, 0.6))
		return
	Fishery.add(b, n)
	Fishery.claim(b, WormPets.uid_of(p))
	_splash_t = 0.6
	_sound("place", -8.0, 1.3)
	_look()
	p.tell(Tr.word("Две рыбки из копилки — в воде! Дай им подрасти: скоро расплодятся, и рыбак примется за дело.") if from == "pail"
			else Tr.word("Две твои рыбки — в воде! Дай им подрасти: скоро расплодятся, и удочка заработает."), Color(0.75, 1.0, 0.7))
	queue_redraw()


## Рыбак сам кормит рыбу плодом из сундука рядом — раз в смену, пока воде есть куда расти: рыба
## растёт вдвое быстрее, и сад с корзиной работает на пруд. Последний плод не трогает.
func _feed_from_chest() -> void:
	# Счёт на бумаге (AwayFarm) корма не считает, а двор соседа-бота растёт по своим правилам.
	if Game.on_paper or Game.fair.sites.bot_id(owner_uid) != 0:
		return
	var b: Dictionary = body()
	if b.is_empty() or int(b["cap"]) <= 0 or float(b["fed"]) > 0.0 or float(b["fish"]) >= float(b["cap"]) * 0.9:
		return
	for m in chests():
		var chest: Chest = m
		for id: int in FEED:
			if Stall.chest_count(chest, id) < 2:
				continue
			Stall.chest_take(chest, id, 1)
			InvOps.chest_changed(chest)
			b["fed"] = Balance.POND_FEED_TIME
			if not has_meta("feed_told"):
				set_meta("feed_told", true)
				_tell_owner(Tr.pack("Рыбак кормит рыбу из сундука: %s. Рыба растёт вдвое быстрее.", [Tr.word(DB.item_name(id))]),
						Color(0.75, 1.0, 0.7))
			return


## Покормить рыбу плодом из лапы: день она растёт вдвое быстрее.
func _feed(p) -> void:
	_look()
	var b: Dictionary = body()
	if b.is_empty() or int(b["cap"]) <= 0 or Fishery.count(b) < 1:
		p.tell("Кормить некого: в воде у удочки рыбы нет.", Color(1.0, 0.85, 0.6))
		return
	if float(b["fed"]) > 0.0:
		p.tell(Tr.pack("Рыба сыта: корма хватит ещё на %d с.", [int(ceil(float(b["fed"])))]), Color(1.0, 0.85, 0.6))
		return
	var id: int = int(p.inv.selected_stack().id)
	p.inv.remove_at(p.inv.selected, 1)
	b["fed"] = Balance.POND_FEED_TIME
	_look()
	_sound("pickup", -10.0, 1.1)
	p.tell(Tr.pack("%s — рыбе: день она растёт вдвое быстрее.", [Tr.word(DB.item_name(id))]), Color(0.75, 1.0, 0.7))


## Рыбы осталась треть, а схема её не бережёт: рыбаки выбирают пруд быстрее, чем он растёт.
func advice() -> String:
	if worker <= 0 or fish_cap <= 0 or fish_n < 1 or fish_n * 3 > fish_cap or told_stop() or _low_sensor() != null:
		return ""
	return Tr.word("рыбы мало: построй схему «Пруд дышит» из тетради схем — удочка будет ждать, пока рыба подрастёт")


## Датчик «ПУСТО» вплотную к удочке (null — нет).
func _low_sensor() -> BeamSensor:
	for d in BeamSensor.SIDES:
		var s: BeamSensor = World.machines.get(cell + d) as BeamSensor
		if s != null and is_instance_valid(s) and s.dir == BeamSensor.MODE_LOW:
			return s
	return null


# ------------------------------------------------------------------ РАБОТНИК

## Работнику у удочки нужны вода, где рыбе есть где жить, и копилка рядом: туда он носит
## улов. (Герой рыбачит и без копилки — рыбка идёт ему в кошелёк.) Вода — как её видит сама
## удочка (_look, у клиента — из записи сети).
func setup_word() -> String:
	if water == Vector2i.ZERO:
		return Tr.word("нужна вода рядом")
	if fish_cap <= 0:
		return Tr.word("тут мелко для рыбы")
	return Tr.word("поставь копилку рядом") if linked_pail() == null else ""


## Пруд пуст — дела нет, пока хозяин не заведёт рыбу (STOCK_HOW): рыбку за смену рыбак не берёт.
## «Рыбы мало» — рыба подрастёт сама, за смену платят.
func setup_missing() -> int:
	var w: int = super()
	if w == Why.NONE and cast == Cast.IDLE and water != Vector2i.ZERO and fish_cap > 0 and fish_n < 1:
		return Why.NOTHING
	return w


## Дело есть, когда у удочки вода, в ней клюёт, а в казне есть место: удочка стоит в зоне
## копилки, и хоть в одной копилке хозяина не полно. Пока удочку закинул герой, работнику тут
## делать нечего.
func work_why() -> int:
	_look()
	if water == Vector2i.ZERO or fish_cap <= 0:
		return Why.NO_SOURCE
	# Пруд другого хозяина без доступа: работник чужой удочки ждёт (свой — ловит и без хозяина).
	if NetLapse.pond_locked(body(), owner_uid):
		return Why.LOCKED
	if cast != Cast.IDLE or not Fishery.bites(body()):
		return Why.NOTHING
	if linked_pail() == null:
		return Why.NO_CHEST
	if FishPail.room_of(owner_uid) <= 0:
		return Why.CHEST_FULL
	return Why.NONE


func _start_trip() -> void:
	var w: int = work_why()
	if w != Why.NONE:
		_go(St.IDLE, w)
		return
	_finish_trip()  # предыдущая ходка могла прерваться
	_feed_from_chest()
	trip_cells = water
	var seconds: float = Fishery.worker_trip(float(body()["fish"]))
	if Game.play_clock() and not Game.on_paper:
		seconds *= Balance.PLAY_LIGHT / (Balance.DAY_LENGTH * (Balance.NIGHT_START - Balance.NIGHT_END))
	_leave(seconds)


## Учёный рыбак спешит, только пока рыбы больше половины: дальше пруд растёт медленнее, чем он
## ловит, и звёзды вычерпали бы его.
func _haste() -> float:
	return super() if fish_n * 2 > fish_cap else 1.0


## Клюнуло: рыбка из запаса водоёма.
func _midway() -> void:
	var pond: Dictionary = body()
	if _carry == 0 and not NetLapse.pond_locked(pond, owner_uid) and Fishery.take(pond):
		_carry = 1
		_splash_t = 0.6
		_sound("pickup", -12.0, 1.6)
		_look()


## Улов — в казну: в копилку рядом, а полна — в другую копилку хозяина. Копилку сняли или
## полны все — хозяину в кошелёк то, что не легло (прежде при копилке, полной почти до края,
## хозяин получал весь улов сверх положенного в неё).
func _finish_trip() -> void:
	if _carry <= 0:
		return
	var caught: int = _carry
	_carry = 0  # один завершённый рейс вызывает одну запись, включая выплату в двух местах
	var paid: int = FishPail.bank(linked_pail(), owner_uid, caught)
	if paid < caught and Game.give_fish(_owner_hero(), caught - paid, "", 0, "fisher"):
		paid = caught
	Farm.note(owner_uid, "fish", caught)
	_count(caught)
	Game.fair.record(owner_uid, "fish", paid)
	if Game.rivalry_active() and is_instance_valid(Game.local_player) and owner_uid >= 0 \
			and owner_uid == WormPets.uid_of(Game.local_player):
		Game.rivalry.paid(Game.day_number, cell, paid, worker)


func _why_word() -> String:
	match why:
		Why.NO_SOURCE:
			return Tr.word("ждёт: рядом нет воды")
		Why.NOTHING:
			# Пустой пруд сам не оживёт: рыбу заводят (E, _restock), а не ждут.
			return Tr.word("ждёт: в пруду нет рыбы") if fish_n < 1 else Tr.word("ждёт: рыбы мало")
		Why.NO_CHEST:
			return Tr.word("ждёт: поставь копилку рядом")
		Why.CHEST_FULL:
			return Tr.pack("ждёт: %s", [FishPail.full_word(owner_uid)])
		Why.LOCKED:
			return Tr.word("ждёт: пруд чужой")
	return super()


## Рыбак стоит за удочкой, с той стороны, где берег.
func stand_at() -> Vector2:
	return Vector2(-12.0 * _side(), 8.0)


func _still() -> bool:
	return true


func why_short() -> String:
	if state == St.IDLE:
		match why:
			Why.NO_SOURCE:
				return tr("нет воды")
			Why.NOTHING:
				return tr("в пруду нет рыбы") if fish_n < 1 else tr("рыбы мало")
			Why.NO_CHEST:
				return tr("нет копилки")
			Why.CHEST_FULL:
				return FishPail.full_text(owner_uid)
			Why.LOCKED:
				return tr("пруд чужой")
	return super()


## Подсказка: с работником — как у любого рабочего места; свободная — про рыбалку героя.
## С плодом в лапе — покормить рыбу.
func logic_hint() -> String:
	var me = Game.player
	if cast == Cast.IDLE and fish_n >= 1 and me != null and is_instance_valid(me) and me.get("inv") != null \
			and WormPets.is_treat(int(me.inv.selected_stack().id)):
		return tr("Рыба сыта: растёт вдвое быстрее") if fed else tr("[E] — покормить рыбу: вырастет быстрее")
	if worker > 0:
		if water != Vector2i.ZERO and fish_cap > 0 and fish_n < 1 and mine(me):
			return tr("Рыбы нет. [E] — выпустить двух из копилки")
		return super()
	if water == Vector2i.ZERO:
		return tr("Удочке нужна вода рядом")
	if fish_cap <= 0:
		return tr("Тут мелко: рыбе нужно %d клеток воды") % Balance.POND_MIN_CELLS
	match cast:
		Cast.CAST:
			return tr("Жди: поплавок нырнёт — жми [E]")
		Cast.BITE:
			return tr("[E] — клюёт! Тяни!")
	if fish_n < 1:
		return tr("[E] — выпустить двух рыбок из копилки")
	if float(fish_n) < Balance.FISH_MIN:
		return tr("Не клюёт: %s, пусть подрастёт") % Fishery.stock_text(fish_n, fish_cap)
	return tr("[E] — закинуть удочку: %s") % Fishery.stock_text(fish_n, fish_cap)


## Телефон: пока удочка закинута, плашка над хотбаром говорит «жди» и «тяни», а не «Забрать».
func touch_busy() -> bool:
	return worker <= 0 and cast != Cast.IDLE


## Что с удочкой — полной строкой: свободной E рыбачит, а нанять можно и на неё.
func status_pack() -> String:
	if worker > 0:
		return super()
	var miss: String = lacks_word()
	var tail: String = Tr.pack(" А пока: %s.", [miss]) if miss != "" else ""
	if Workers.pool_size(self) > 0:
		return Tr.pack("Удочка: рыбачь своими лапами (E) — или подожди: свободный работник придёт рыбачить сам и будет носить рыбки в копилку.%s", [tail])
	if Workers.come_alone():
		return Tr.pack("Удочка: рыбачь своими лапами (E) или подожди: на рассвете придёт котик, останется рыбаком и будет носить рыбки в копилку.%s", [tail])
	return Tr.pack("Удочка: рыбачь своими лапами (E) или расколдуй ночью котика-ниндзя — он останется рыбаком и будет носить рыбки в копилку.%s", [tail])


func _on_destroyed() -> void:
	if Game.rivalry_active() and owner_uid == WormPets.uid_of(Game.local_player):
		Game.rivalry.remove_rod(cell)
	if _carry > 0 and Net.is_authority():
		_finish_trip()
	super()


func save_state() -> Dictionary:
	var data: Dictionary = super()
	if _carry > 0:
		data["caught"] = true
	return data


func load_state(data: Dictionary) -> void:
	super(data)
	_carry = 1 if data.get("caught") == true else 0
	if _carry > 0 and worker > 0:
		_settle()  # у загруженного места нет оставшегося времени старой ходки


# ------------------------------------------------------------------ РИСУНОК

## Сторона воды: 1 — справа, −1 — слева (нет воды — вправо).
func _side() -> float:
	return -1.0 if water.x < 0 else 1.0


## Верх воды под поплавком, в px от середины клетки удочки; подо льдом — верх льда: там лунка.
func _float_at() -> Vector2:
	return Vector2(float(water.x * World.TILE), float((water.y - _ice_over()) * World.TILE) - 8.0)


## Сколько клеток льда над водой у поплавка (0 — вода открыта).
func _ice_over() -> int:
	var n: int = 0
	while n < water.y and World.get_tile(cell.x + water.x, cell.y + water.y - n - 1) == IDs.T.ICE:
		n += 1
	return n


## Удочка рисует и над водой: поплавок, всплеск, табличку запаса.
func paint_box() -> Rect2:
	var box: Rect2 = super()
	return box if water == Vector2i.ZERO else box.merge(Rect2(_float_at(), Vector2.ZERO).grow(56.0))


func _draw() -> void:
	var s: float = _side()
	var icon: bool = has_meta("icon")
	# Рогулька в земле и удилище, наклонённое к воде.
	draw_rect(Rect2(-3.0 * s - 1.0, 1.0, 2.0, 7.0), C_ROD)
	draw_rect(Rect2(-3.0 * s - 2.0, 0.0, 1.0, 2.0), C_ROD)
	draw_rect(Rect2(-3.0 * s + 1.0, 0.0, 1.0, 2.0), C_ROD)
	for i in 14:
		var x: float = (-6.0 + float(i)) * s
		draw_rect(Rect2(x - (0.0 if s > 0.0 else 1.0), 6.0 - float(i), 1.0, 2.0 if i < 6 else 1.0), C_ROD if i < 9 else C_ROD_HI)
	draw_rect(Rect2(-5.0 * s - 1.0, 3.0, 2.0, 2.0), Color("#9AA4B4"))
	var tip: Vector2 = Vector2(7.0 * s, -7.0)
	var fishing: bool = cast != Cast.IDLE or (worker > 0 and state == St.WORK)
	if icon or not fishing or water == Vector2i.ZERO:
		# Леска смотана: короткий хвостик с поплавком у кончика.
		draw_rect(Rect2(tip.x, tip.y, 1.0, 5.0), C_LINE)
		draw_rect(Rect2(tip.x - 1.0, tip.y + 5.0, 2.0, 2.0), C_FLOAT)
		draw_rect(Rect2(tip.x - 1.0, tip.y + 7.0, 2.0, 1.0), C_FLOAT_W)
	if icon:
		return
	if not PixelCanvas.can_draw():
		return
	if water != Vector2i.ZERO:
		var top: Vector2 = _float_at()
		if _ice_over() > 0:
			_draw_hole(top)
		if fishing:
			var bite: bool = cast == Cast.BITE or (worker > 0 and state == St.WORK and progress >= 0.45 and progress < 0.55)
			var bob: float = 3.0 if bite else roundf(sin(_t * 3.0))
			var fl: Vector2 = Vector2(top.x, top.y - 2.0 + bob)
			PixelCanvas.live(self).draw_line(tip, fl, C_LINE, 1.0)
			draw_rect(Rect2(fl.x - 1.0, fl.y - 2.0, 3.0, 2.0), C_FLOAT)
			draw_rect(Rect2(fl.x - 1.0, fl.y, 3.0, 2.0), C_FLOAT_W)
			if cast == Cast.BITE:
				# Клюёт: «!» над поплавком мигает.
				if fmod(_t, 0.3) < 0.2:
					draw_rect(Rect2(top.x - 5.0, top.y - 22.0, 10.0, 14.0), C_PLATE)
					PixelCanvas.draw_glyphs(self, Vector2(top.x - 3.0, top.y - 20.0), "!", C_GOLD, 2.0)
		if _splash_t > 0.0:
			# Всплеск и рыбка над водой.
			var up: float = (0.6 - _splash_t) * 20.0
			draw_rect(Rect2(top.x - 5.0, top.y - 2.0, 2.0, 2.0), C_FLOAT_W)
			draw_rect(Rect2(top.x + 4.0, top.y - 3.0, 2.0, 2.0), C_FLOAT_W)
			draw_rect(Rect2(top.x - 2.0, top.y - 6.0 - up, 5.0, 3.0), C_FISH)
			draw_rect(Rect2(top.x + 3.0, top.y - 7.0 - up, 2.0, 5.0), C_FISH_D)
		elif fish_cap > 0 and cast != Cast.BITE:
			_draw_stock(top)
		if fed:
			# Крошки корма на воде.
			for k in 3:
				draw_rect(Rect2(top.x + _side() * (5.0 + float(k) * 4.0), top.y + 1.0 + float(k % 2), 2.0, 1.0), Color("#F2C84A"))
	if worker > 0 and state == St.COME:
		# Идёт сюда с прежнего места — по дороге.
		var spot: Dictionary = worker_spot()
		_draw_worker(spot["at"], int(spot["face"]))
	elif worker > 0:
		# Рыбак стоит за удочкой лицом к воде; с уловом — рыбка в лапках.
		var carry: bool = state == St.WORK and progress >= 0.55
		_draw_worker(Vector2(-12.0 * s, 8.0), int(s), C_FISH if carry else Color(0, 0, 0, 0), false, true)


## Лунка во льду: тёмная вода и колотый лёд по краям.
func _draw_hole(top: Vector2) -> void:
	draw_rect(Rect2(top.x - 5.0, top.y, 11.0, 2.0), C_HOLE)
	draw_rect(Rect2(top.x - 3.0, top.y + 2.0, 7.0, 1.0), C_HOLE)
	draw_rect(Rect2(top.x - 7.0, top.y - 2.0, 3.0, 2.0), C_CHIP)
	draw_rect(Rect2(top.x + 5.0, top.y - 1.0, 3.0, 1.0), C_CHIP)


## Табличка запаса над водой: рыбка и «8/12». Сдвинута от берега к воде: не закрывает рыбака.
func _draw_stock(top: Vector2) -> void:
	stock_plate(self, Vector2(top.x + _side() * 12.0, top.y - 30.0), fish_n, fish_cap)


## Табличка запаса на тёмной плашке: рыбка и «8/12», at — середина верхнего края плашки. Цифры
## золотые, пока клюёт (рыб не меньше FISH_MIN). Рисует удочка и живность над водой без удочки
## (WaterLife, «Табличка запаса»).
static func stock_plate(canvas: CanvasItem, at: Vector2, fish: int, cap: int) -> void:
	var text: String = "%d/%d" % [fish, cap]
	var w: float = PixelCanvas.glyphs_width(text, 2.0)
	var x0: float = roundf(at.x - (w + 11.0) * 0.5)
	var y: float = roundf(at.y)
	canvas.draw_rect(Rect2(x0 - 2.0, y, w + 15.0, 14.0), C_PLATE)
	canvas.draw_rect(Rect2(x0, y + 5.0, 5.0, 4.0), C_FISH)
	canvas.draw_rect(Rect2(x0 + 5.0, y + 3.0, 2.0, 8.0), C_FISH_D)
	PixelCanvas.draw_glyphs(canvas, Vector2(x0 + 10.0, y + 2.0), text, C_GOLD if float(fish) >= Balance.FISH_MIN else C_TEXT.darkened(0.3), 2.0)


# ------------------------------------------------------------------ СЕТЬ

## Хвост после хвоста рабочего места: заброс u8 (биты 0–1; бит 2 — рыба подкормлена) · рыб
## u8 · предел u8 · вода u8 (dx + 8 в младших четырёх битах, dy — в старших; 0 — воды нет).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_ROD)
	b[o] = (cast & 3) | (4 if fed else 0)
	b[o + 1] = clampi(fish_n, 0, 255)
	b[o + 2] = clampi(fish_cap, 0, 255)
	b[o + 3] = 0 if water == Vector2i.ZERO else ((clampi(water.x, -7, 7) + 8) | (clampi(water.y, 0, 15) << 4))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_ROD:
		return -1
	var was_cast: int = cast
	var was_fish: int = fish_n
	cast = clampi(int(b[o]) & 3, Cast.IDLE, Cast.BITE)
	fed = (int(b[o]) & 4) != 0
	fish_n = int(b[o + 1])
	fish_cap = int(b[o + 2])
	var w: int = int(b[o + 3])
	water = Vector2i.ZERO if w == 0 else Vector2i((w & 15) - 8, w >> 4)
	# Клюнуло и рыбы стало меньше — поймали: всплеск и у клиента.
	if fish_n < was_fish and (was_cast == Cast.BITE or worker > 0):
		_splash_t = 0.6
	queue_redraw()
	return o + NET_ROD
