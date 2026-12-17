extends "res://tools/llm_play.gd"
## Адаптер съёмки вертикальных историй KirBorgG (docs/video_instagram_shorts.md, пилот 01).
##
## Поверх ЛЛМ-игрока (tools/llm_play.gd) добавляет только подготовку площадки и пробы — механику
## игры не трогает:
##   {"setup": {"ball_clear": true}}                 — убрать мячики (декорация перед дублем);
##   {"setup": {"ball": [[x, y], …]}}                 — положить мячик в точку мира (px), без скорости,
##                                                      как сценарий clockwork_kick (_ball_at);
##   {"setup": {"vprobe": [x0, y0, x1, y1]}}          — в ack.mprobe: мячики (где, лежит ли, кто бил
##                                                      последним), ворота в прямоугольнике клеток (счёт,
##                                                      номер гола, висит ли «ГОЛ!») и последние заметки
##                                                      героя (что сказала игра); свой герой (где, скорость,
##                                                      на земле ли, сколько раз его отбросила резиновая стена)
##                                                      и след, если его писали;
##   {"setup": {"track": секунды}}                    — писать след своего героя по кадрам физики;
##   {"setup": {"hud_ghost": true}}                   — HUD прозрачный, но считает подсказки и заметки;
##   {"setup": {"worm_spawn": {"at": [x, y], "seed": n}}} — дикий червь в точке мира (как сценарий worm_pet);
##   {"setup": {"plants_off": {"cols": [x0, x1], "keep": [№]}}} — растения полосы — из кадра и из-под E.
## vprobe отвечает ещё про диких червей (сердечки, состояние), норы в прямоугольнике (живёт ли червь, имя),
## ростки света (рост, доли красного, зелёного и синего, луч, цветок, радужный ли) и горелки (цвет, топка).
## Бьёт по мячику, считает гол, отбрасывает от резины и говорит «нет мячика» сама игра.
##
## Скрипт запуска (--script) компилируется раньше автозагрузок игры: имена классов игры здесь не
## пишутся — мячик берётся load() в момент команды, поля — get()/call(), как в llm_play.gd.

const BALL_SCRIPT: String = "res://scripts/entities/toy_ball.gd"
const BALL_GROUP: String = "toy_ball"

## След своего героя по кадрам физики ({"setup": {"track": секунды}}): [кадр, x, y, отскоков от стен, на земле,
## такт физики, vx, vy].
## Отдаётся в ack.mprobe записью {"kind": "Track"} при следующей пробе vprobe.
var _track: Array = []
var _track_left: int = 0


func _initialize() -> void:
	super()
	physics_frame.connect(_on_track)


func _on_track() -> void:
	if _track_left <= 0 or player == null or not is_instance_valid(player):
		return
	_track_left -= 1
	var v: Vector2 = player.get("vel")
	_track.append([Engine.get_process_frames(), snappedf(player.global_position.x, 0.1),
		snappedf(player.global_position.y, 0.1), int(player.get("wall_bounces")), bool(player.get("on_ground")),
		Engine.get_physics_frames(), snappedf(v.x, 0.1), snappedf(v.y, 0.1)])


func _setup(s: Dictionary) -> void:
	super(s)
	if s.has("hud_ghost") and hud != null:
		# HUD не рисуется, но живёт: подсказка E и заметки считаются как у игрока (их читает vprobe).
		hud.visible = true
		hud.modulate = Color(1, 1, 1, 0.0 if bool(s["hud_ghost"]) else 1.0)
	if s.has("track"):
		_track.clear()
		_track_left = int(float(s["track"]) * float(Engine.physics_ticks_per_second))
	if s.has("ball_clear"):
		for b in get_nodes_in_group(BALL_GROUP):
			b.queue_free()
	if s.has("ball"):
		var ball_script: GDScript = load(BALL_SCRIPT)
		for at in s["ball"]:
			var p: Vector2 = Vector2(float(at[0]), float(at[1]))
			var ball: Node2D = ball_script.call("create", p, Vector2.ZERO)
			world.call("add_world_node", ball)
			ball.global_position = p
			ball.set("vel", Vector2.ZERO)
	if s.has("worm_spawn"):
		# Дикий червь в точке мира (px), как в сценарии worm_pet (_wild): GiantWorm.create, Game._worm.
		var ws: Dictionary = s["worm_spawn"]
		var gw_script: GDScript = load("res://scripts/entities/giant_worm.gd")
		var wat: Array = ws.get("at", [0, 0])
		var wn = gw_script.call("create", Vector2(float(wat[0]), float(wat[1])), int(ws.get("seed", 11)))
		world.call("add_world_node", wn)
		game.set("_worm", wn)
	if s.has("plants_off"):
		# Декорация площадки: растения в полосе столбцов (кроме keep — номеров растений) уходят из кадра и из-под
		# E — иначе E достаётся колоску у ног, а не ели. Только в изолированном мире съёмки.
		var po: Dictionary = s["plants_off"]
		var cols: Array = po.get("cols", [0, -1])
		var keep: Array = []
		for k in po.get("keep", []):
			keep.append(int(k))   # числа из JSON — дробные: сравниваем целые
		var gone: Array = []
		for pl in world.get("plants"):
			if not is_instance_valid(pl):
				continue
			var col: int = int(floor(pl.global_position.x / 16.0))
			if col < int(cols[0]) or col > int(cols[1]) or keep.has(int(pl.get("index"))):
				continue
			pl.set("alive", false)
			pl.visible = false
			gone.append([int(pl.get("index")), String(pl.get("kind")), col])
		_mprobe.append({"kind": "PlantsOff", "gone": gone})
	if s.has("sqprobe"):
		# Ели с белкой (Plant.has_squirrel): номер, где стоит, где сейчас белка (смещение от ели, px), сколько плодов.
		var sq_rect: Array = s["sqprobe"]
		var trees: Array = []
		for pl in world.get("plants"):
			if not is_instance_valid(pl) or not pl.has_method("has_squirrel") or not bool(pl.call("has_squirrel")):
				continue
			var pc: Vector2i = Vector2i(int(floor(pl.global_position.x / 16.0)), int(floor(pl.global_position.y / 16.0)))
			if pc.x < int(sq_rect[0]) or pc.x > int(sq_rect[2]):
				continue
			var sq: Vector2 = pl.get("_sq_at")
			trees.append({"kind": "SquirrelTree", "index": int(pl.get("index")), "cell": [pc.x, pc.y],
				"at": [snappedf(pl.global_position.x, 0.1), snappedf(pl.global_position.y, 0.1)],
				"sq": [snappedf(sq.x, 0.1), snappedf(sq.y, 0.1)], "variant": int(pl.call("variant")),
				"flora": int(game.call("flora_at", int(pl.get("index"))))})
		_mprobe.append_array(trees)
	if s.has("vprobe"):
		var r: Array = s["vprobe"]
		var found: Array = []
		for b in get_nodes_in_group(BALL_GROUP):
			if not is_instance_valid(b) or b.is_queued_for_deletion():
				continue
			var by: String = ""
			var lt = b.get("last_toucher")
			if lt != null and is_instance_valid(lt):
				by = String(lt.get("kind")) if lt.get("kind") != null else String(lt.get("nick"))
			found.append({"kind": "Ball", "at": [snappedf(b.global_position.x, 0.1), snappedf(b.global_position.y, 0.1)],
				"rest": bool(b.call("resting")), "by": by})
		for m in world.get("machines").values():
			if not is_instance_valid(m) or String(m.get("kind")) != "Goal":
				continue
			var c: Vector2i = m.get("cell")
			if c.x >= int(r[0]) and c.y >= int(r[1]) and c.x <= int(r[2]) and c.y <= int(r[3]):
				found.append({"kind": "GoalScore", "cell": [c.x, c.y], "score": int(m.get("score")),
					"seq": int(m.get("goal_seq")), "flash": bool(m.call("pulsing")), "open": int(m.call("open_side"))})
		for wn in get_nodes_in_group("cat_mob"):
			if not is_instance_valid(wn) or not wn.has_method("feed") or wn.get("hearts") == null:
				continue
			found.append({"kind": "Worm", "at": [snappedf(wn.global_position.x, 0.1), snappedf(wn.global_position.y, 0.1)],
				"hearts": int(wn.get("hearts")), "state": int(wn.get("state")), "alive": bool(wn.get("alive"))})
		for bm in world.get("machines").values():
			if not is_instance_valid(bm) or String(bm.get("kind")) != "WormBurrow":
				continue
			var bc: Vector2i = bm.get("cell")
			if bc.x >= int(r[0]) and bc.y >= int(r[1]) and bc.x <= int(r[2]) and bc.y <= int(r[3]):
				var has: bool = bool(bm.get("has_worm"))
				found.append({"kind": "Burrow", "cell": [bc.x, bc.y], "has_worm": has, "state": int(bm.get("state")),
					"name": String(bm.call("worm_name")) if has else "", "owner": int(bm.get("owner_uid"))})
		for lm in world.get("machines").values():
			if not is_instance_valid(lm):
				continue
			var lk: String = String(lm.get("kind"))
			var lc: Vector2i = lm.get("cell")
			if lc.x < int(r[0]) or lc.y < int(r[1]) or lc.x > int(r[2]) or lc.y > int(r[3]):
				continue
			if lk == "LightBud":
				var sh: PackedFloat32Array = lm.get("share")
				found.append({"kind": "Bud", "cell": [lc.x, lc.y], "grow": snappedf(float(lm.get("grow")), 0.0001),
					"share": [snappedf(sh[1], 0.0001), snappedf(sh[2], 0.0001), snappedf(sh[4], 0.0001)],
					"lit": int(lm.get("lit")), "bloom": int(lm.get("bloom")), "colors": int(lm.call("colors_grown")),
					"rainbow_ready": bool(lm.call("rainbow_ready")), "hint": String(lm.call("logic_hint")),
					"stage": int(lm.call("stage"))})
			elif lk == "Burner":
				found.append({"kind": "Burner", "cell": [lc.x, lc.y], "color": int(lm.get("color")),
					"units": int(lm.call("fuel_units")), "enabled": bool(lm.get("enabled")),
					"burn_left": snappedf(float(lm.get("burn_left")), 0.01)})
		var said: Array = []
		if hud != null and hud.get("notes") is Array:
			for note in hud.get("notes"):
				if note is Dictionary:
					said.append(String((note as Dictionary).get("text", "")))
		found.append({"kind": "Notes", "texts": said, "hint": String(hud.get("hint_text")) if hud != null else ""})
		if player != null and is_instance_valid(player):
			var v: Vector2 = player.get("vel")
			found.append({"kind": "Hero", "at": [snappedf(player.global_position.x, 0.1), snappedf(player.global_position.y, 0.1)],
				"vel": [snappedf(v.x, 0.1), snappedf(v.y, 0.1)], "ground": bool(player.get("on_ground")),
				"wall_bounces": int(player.get("wall_bounces"))})
		if not _track.is_empty():
			found.append({"kind": "Track", "rows": _track.duplicate()})
			_track.clear()
		_mprobe.append_array(found)
