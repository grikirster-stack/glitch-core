class_name WorkBench
extends Workplace
## Верстак (docs/workers.md § 3, этап 6 хозяйства): рабочее место мастера. Хозяин показывает
## образец — E с вещью в лапе, — и котик делает такие же из того, что лежит в сундуке рядом;
## готовое кладёт туда же. Образец — любая вещь, которую хозяин умеет делать лапками.
##
##   * Нет образца, нет сундука, в сундуке чего-то не хватает или готовое некуда положить —
##     мастер ждёт и говорит почему; чего не хватает — видно в подсказке и на доске хозяйства.
##   * Одна вещь — BENCH_EVERY секунд: припасы мастер берёт из сундука в начале, готовое
##     кладёт в конце.
##   * Два верстака у одного сундука работают цепочкой: первый плавит слитки, второй делает
##     из них зеркала.
## Считает хост; клиенту — хвост net_state (образец и чего не хватает).

const NET_BENCH: int = 4
const C_TOP: Color = Color("#D8A66C")
const C_WOOD: Color = Color("#B07A48")
const C_WOOD_D: Color = Color("#7A5230")
const C_IRON: Color = Color("#9AA4B4")
const C_IRON_D: Color = Color("#6B7486")
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)

## Образец: что делает мастер (IDs.I.NONE — не показан).
var sample: int = IDs.I.NONE
## Чего сейчас не хватает в сундуке (IDs.I.NONE — всего хватает).
var missing: int = IDs.I.NONE
## Хост: что мастер взял из сундука на вещь в работе ({предмет: сколько}) и сколько выйдет.
var _taken: Dictionary = {}
var _making: int = 0


func _init() -> void:
	kind = "Bench"
	z_index = 3


func job_text() -> String:
	return "мастерит у верстака"


func place_name() -> String:
	return "верстак"


## Верстаку нужен сундук рядом: мастер берёт припасы из всех сундуков и ящиков запроса не
## дальше WORK_CHEST_CELLS клеток, а готовое кладёт в ближний сундук, где есть место.
func setup_problem() -> String:
	return "поставь сундук рядом" if linked_chest() == null else ""


## Откуда мастер берёт припасы: сундуки рядом и ящики запроса (в них — груз червя).
func stores() -> Array:
	return chests_near(cell, true)


## Сколько предмета id во всех хранилищах рядом.
func _count_near(id: int) -> int:
	var n: int = 0
	for m in stores():
		n += _count_in(m, id)
	return n


## Взять n предметов id из хранилищ рядом, ближние первыми.
func _take_near(id: int, n: int) -> void:
	var left: int = n
	for m in stores():
		if left <= 0:
			break
		var have: int = mini(left, _count_in(m, id))
		if have <= 0:
			continue
		_take_from(m, id, have)
		InvOps.chest_changed(m)
		left -= have


# ------------------------------------------------------------------ ОБРАЗЕЦ

## Рецепт предмета id, если hero умеет делать его лапками ({} — нет).
static func recipe_for(id: int, hero) -> Dictionary:
	var r: Dictionary = ItemNotes.recipe_of(id)
	if r.is_empty() or String(r.get("station", "hand")) != "hand":
		return {}
	return r if hero == null or DB.recipe_unlocked(r, hero) else {}


## «песок × 2» или «медный слиток × 2 и стекло» — из чего делается образец.
static func needs_text(r: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k in r.get("in", {}).keys():
		var n: int = int(r["in"][k])
		parts.append(DB.item_name(int(k)).to_lower() + (" × %d" % n if n > 1 else ""))
	if parts.size() <= 1:
		return "".join(parts)
	return "%s и %s" % [", ".join(parts.slice(0, parts.size() - 1)), parts[parts.size() - 1]]


## Вещь в лапе героя, которая годится в образец (IDs.I.NONE — в лапе пусто или не то).
func _shown_by(p) -> int:
	if p == null or not is_instance_valid(p) or p.get("inv") == null:
		return IDs.I.NONE
	var st: ItemStack = p.inv.selected_stack()
	return IDs.I.NONE if st == null or st.is_empty() else int(st.id)


## E у верстака (хост и одиночная): вещь в лапе хозяина — новый образец; иначе — что тут
## происходит (и погладить мастера).
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	var shown: int = _shown_by(p)
	if shown == IDs.I.NONE or shown == sample or (owner_uid >= 0 and not mine(p)):
		super(p)
		return
	var r: Dictionary = recipe_for(shown, p)
	if r.is_empty():
		# Не образец: пока его нет — объяснить, каким он бывает; иначе E — как с пустой лапой.
		if sample == IDs.I.NONE:
			p.tell("%s на верстаке не сделать: образец — вещь, которую ты умеешь делать лапками." % DB.item_name(shown),
					Color(1.0, 0.85, 0.6))
		else:
			super(p)
		return
	sample = shown
	missing = IDs.I.NONE
	_sound("pickup", -10.0, 1.2)
	p.tell("Образец — %s. Мастеру нужно: %s — клади в сундук рядом, готовое появится там же." % [
			DB.item_name(sample), needs_text(r)], Color(0.75, 1.0, 0.7))
	if state == St.IDLE:
		_timer = minf(_timer, 0.2)
	queue_redraw()


# ------------------------------------------------------------------ РАБОТА

## Дело есть, когда показан образец, в хранилищах рядом хватает припасов, а в сундуке есть
## место под готовое. Заодно запоминает, чего не хватает (missing) — для подсказки.
func work_why() -> int:
	missing = IDs.I.NONE
	if sample == IDs.I.NONE:
		return Why.NO_TARGET
	var r: Dictionary = recipe_for(sample, null)
	if r.is_empty():
		return Why.NO_TARGET
	if linked_chest() == null:
		return Why.NO_CHEST
	for k in r["in"].keys():
		if _count_near(int(k)) < int(r["in"][k]):
			missing = int(k)
			return Why.NOTHING
	if chest_for(sample) == null:
		return Why.CHEST_FULL
	return Why.NONE


func _start_trip() -> void:
	var w: int = work_why()
	if w != Why.NONE:
		# Образец, который больше не сделать лапками, снимается.
		if sample != IDs.I.NONE and recipe_for(sample, null).is_empty():
			sample = IDs.I.NONE
		_go(St.IDLE, w)
		return
	var r: Dictionary = recipe_for(sample, null)
	_taken = {}
	for k in r["in"].keys():
		_take_near(int(k), int(r["in"][k]))
		_taken[int(k)] = int(r["in"][k])
	_making = int(r["amount"])
	trip_cells = Vector2i.ZERO
	_leave(Balance.BENCH_EVERY)


static func _count_in(chest: Chest, id: int) -> int:
	var n: int = 0
	for s in chest.slots:
		if not s.is_empty() and s.id == id:
			n += s.count
	return n


static func _take_from(chest: Chest, id: int, n: int) -> void:
	var left: int = n
	for s in chest.slots:
		if left <= 0:
			break
		if not s.is_empty() and s.id == id:
			left -= s.take(left)
	chest.queue_redraw()


func _midway() -> void:
	_sound("pickup", -16.0, 0.8)


## Вещь готова: в сундуки рядом, ближние первыми; сундуки сняли или они полны — на землю
## у верстака.
func _finish_trip() -> void:
	if _making <= 0:
		return
	var left: int = stow_near(sample, _making)
	if left > 0:
		ItemEntity.drop(sample, left, global_position + Vector2(0.0, -6.0))
	_count(_making)
	_making = 0
	_taken = {}


## Сняли верстак посреди работы — припасы возвращаются на землю.
func _on_destroyed() -> void:
	if Net.is_authority() and _making > 0:
		for k in _taken.keys():
			ItemEntity.drop(int(k), int(_taken[k]), global_position + Vector2(0.0, -6.0))
	_making = 0
	_taken = {}
	super()


# ------------------------------------------------------------------ СТРОКИ

func _why_text() -> String:
	match why:
		Why.NO_TARGET:
			return "ждёт: покажи образец — E с вещью в лапе"
		Why.NOTHING:
			return "ждёт: не хватает — %s" % DB.item_name(missing).to_lower() if missing != IDs.I.NONE \
					else "ждёт: в сундуке не хватает припасов"
	return super()


func _work_text() -> String:
	return "делает: %s" % DB.item_name(sample).to_lower() if sample != IDs.I.NONE else "работает"


func stand_at() -> Vector2:
	return Vector2(-15.0, 8.0)


func _still() -> bool:
	return true


func why_short() -> String:
	if state == St.IDLE and why == Why.NO_TARGET:
		return "нет образца"
	if state == St.IDLE and why == Why.NOTHING:
		return "нет припасов"
	return super()


func status_line() -> String:
	if worker <= 0:
		var tail: String = "Образец — %s." % DB.item_name(sample) if sample != IDs.I.NONE \
				else "Образец покажи заранее: E с вещью в лапе."
		var miss: String = setup_problem()
		var who: String = "Работник придёт сам, когда в сундуках рядом будут припасы." if Workers.pool_size(self) > 0 \
				else "Ночью расколдуй котика-ниндзя — он останется мастером."
		return "Верстак: место свободно. %s %s%s" % [who, tail, (" А пока: %s." % miss) if miss != "" else ""]
	if (state == St.WORK or why == Why.NONE) and sample != IDs.I.NONE:
		return "%s делает: %s (нужно: %s). За смену: %d." % [worker_name(), DB.item_name(sample).to_lower(),
				needs_text(recipe_for(sample, null)), moved]
	return super()


## Плашка ПК вмещает около 60 знаков вместе с « · [X] — забрать» (сценарий workbench).
func logic_hint() -> String:
	var me = Game.player
	var shown: int = _shown_by(me)
	if shown != IDs.I.NONE and shown != sample and (owner_uid < 0 or mine(me)) and not recipe_for(shown, me).is_empty():
		return "[E] — образец: %s" % DB.item_name(shown).to_lower()
	if worker <= 0:
		if sample == IDs.I.NONE:
			return "[E] с вещью в лапе — показать образец"
		var miss: String = setup_problem()
		if miss != "":
			return "Верстак: %s" % miss
		# Чего не хватит мастеру, видно заранее; а работник хозяина придёт сам, когда припасы
		# появятся: «ждёт котика-ниндзя» верстак говорит, только пока работников нет вовсе.
		if Net.is_authority():
			work_why()
		if missing != IDs.I.NONE:
			return "Верстаку не хватает: %s" % DB.item_name(missing).to_lower()
		return "Верстак ждёт работника" if Workers.pool_size(self) > 0 else "Верстак ждёт котика-ниндзя"
	if state == St.IDLE and why == Why.NO_TARGET:
		return "[E] с вещью в лапе — показать образец"
	# Имя мастера в плашку с названием вещи не влезает: его видно на табличке над котиком.
	if state == St.IDLE and why == Why.NOTHING and missing != IDs.I.NONE:
		return "Мастеру не хватает: %s" % DB.item_name(missing).to_lower()
	if (state == St.WORK or (state == St.IDLE and why == Why.NONE)) and sample != IDs.I.NONE:
		return "[E] — делает: %s, за смену %d" % [DB.item_name(sample).to_lower(), moved]
	return super()


# ------------------------------------------------------------------ РИСУНОК

## Клавиша «E» рисуется над табличкой образца, а при мастере — и над табличкой его имени (HUD).
func mark_lift() -> float:
	if sample == IDs.I.NONE:
		return 0.0
	return 25.0 if worker > 0 else 14.0


func _draw() -> void:
	# Верстак: столешница на двух ножках, тиски слева, молоток справа.
	draw_rect(Rect2(-7.0, 0.0, 14.0, 3.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, 0.0, 14.0, 2.0), C_TOP)
	draw_rect(Rect2(-6.0, 3.0, 2.0, 5.0), C_WOOD)
	draw_rect(Rect2(4.0, 3.0, 2.0, 5.0), C_WOOD)
	draw_rect(Rect2(-6.0, 5.0, 12.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(-6.0, -3.0, 4.0, 3.0), C_IRON_D)
	draw_rect(Rect2(-5.0, -3.0, 2.0, 2.0), C_IRON)
	draw_rect(Rect2(-7.0, -2.0, 1.0, 1.0), C_IRON_D)
	draw_rect(Rect2(2.0, -2.0, 4.0, 2.0), C_IRON)
	draw_rect(Rect2(3.0, -1.0, 1.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(0.0, -1.0, 3.0, 1.0), C_WOOD)
	if has_meta("icon"):
		return
	# Мастер стоит слева от верстака лицом к нему; за работой покачивается — стучит молотком.
	# Пока идёт сюда с прежнего места — на дороге (worker_spot).
	var bob: float = roundf(absf(sin(_t * 9.0))) if state == St.WORK else 0.0
	if state == St.COME:
		var spot: Dictionary = worker_spot()
		_draw_worker(spot["at"], int(spot["face"]))
	else:
		_draw_worker(Vector2(-15.0, 8.0 - bob), 1, Color(0, 0, 0, 0), false, true)
	if state == St.WORK and worker > 0 and PixelCanvas.can_draw():
		# Молоток над столешницей: вверх — вниз.
		var hy: float = -8.0 + bob * 4.0
		draw_rect(Rect2(-3.0, hy, 4.0, 3.0), C_IRON_D)
		draw_rect(Rect2(-3.0, hy, 4.0, 1.0), C_IRON)
		draw_rect(Rect2(-5.0, hy + 1.0, 2.0, 1.0), C_WOOD_D)
	# Образец — табличкой над правым краем верстака (поверх всего): издали видно, что тут делают.
	if sample != IDs.I.NONE and PixelCanvas.can_draw():
		var tex: Texture2D = DB.item_texture(sample)
		if tex != null:
			draw_rect(Rect2(0.0, -21.0, 12.0, 12.0), C_PLATE)
			draw_rect(Rect2(5.0, -9.0, 2.0, 4.0), C_PLATE)
			draw_texture_rect(tex, Rect2(2.0, -19.0, 8.0, 8.0), false)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	if sample != IDs.I.NONE:
		d["sample"] = sample
	if _making > 0:
		d["taken"] = _taken.duplicate()
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var id: int = int(d.get("sample", IDs.I.NONE))
	sample = id if not recipe_for(id, null).is_empty() else IDs.I.NONE
	missing = IDs.I.NONE
	# Работа, прерванная выходом из игры: припасы возвращаются в сундук при первой ходке.
	_making = 0
	_taken = {}
	var taken = d.get("taken")
	if taken is Dictionary:
		for k in (taken as Dictionary).keys():
			if DB.item_defs.has(int(k)):
				_taken[int(k)] = clampi(int(taken[k]), 1, 99)
	queue_redraw()


## Хост: припасы прерванной работы — обратно в сундук (или на землю), раз после загрузки.
func _process(delta: float) -> void:
	if Net.is_authority() and _making <= 0 and not _taken.is_empty():
		var chest: Chest = linked_chest()
		for k in _taken.keys():
			var left: int = int(_taken[k])
			if chest != null:
				left = stow(chest, int(k), left)
			if left > 0:
				ItemEntity.drop(int(k), left, global_position + Vector2(0.0, -6.0))
		if chest != null:
			InvOps.chest_changed(chest)
		_taken = {}
	super(delta)


## Хвост после хвоста рабочего места: образец u16 · чего не хватает u16.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_BENCH)
	b.encode_u16(o, clampi(sample, 0, 0xFFFF))
	b.encode_u16(o + 2, clampi(missing, 0, 0xFFFF))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_BENCH:
		return -1
	var id: int = b.decode_u16(o)
	var miss: int = b.decode_u16(o + 2)
	id = id if DB.item_defs.has(id) else IDs.I.NONE
	miss = miss if DB.item_defs.has(miss) else IDs.I.NONE
	if id != sample or miss != missing:
		sample = id
		missing = miss
		queue_redraw()
	return o + NET_BENCH
