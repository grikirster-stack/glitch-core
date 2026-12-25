extends SceneTree
## Примерка актёров «Звёздного зёрнышка 3» вне игры (планы T_* в star3_stage.gd).
## Для съёмки самого фильма в мире игры запускайте star3_director.py.
##
##   godot --path <проект> --script res://tools/video/star3_play.gd -- --shot=T_ADEKVIT \
##         --out=s03.mp4 --ffmpeg=/путь/ffmpeg [--tall] [--fps=60]
##   … --shot=T_HEAD --still=0.5,2.0 --out=папка         — отдельные кадры для проверки
##
## Мир рисуется в малый кадр (640×360 или 360×640), каждая его точка — SCALE×SCALE точек ролика: такая же
## крупная сетка, как у игры при камере 2.0. Дальше — проход света (bloom), отражения в воде и цвет (grade),
## последним — увеличение без мыла (final) и чёткий слой поверх. Состояние — чистая функция времени плана:
## повторный запуск даёт тот же кадр.

const STAGE: GDScript = preload("res://tools/video/star3_stage.gd")
const SCALE: int = 3
const MARGIN: int = 4

const BLOOM_CODE: String = """
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D low_tex : filter_linear, repeat_disable;
uniform vec2 low_size;
uniform float knee = 0.42;
void fragment() {
	vec3 sum = vec3(0.0);
	float total = 0.0;
	for (int y = -3; y <= 3; y++) {
		for (int x = -3; x <= 3; x++) {
			vec2 off = vec2(float(x), float(y));
			float w = exp(-dot(off, off) * 0.16);
			vec3 c = texture(low_tex, UV + off * 4.6 / low_size).rgb;
			if (c.g > 0.985 && c.r < 0.7 && c.b < 0.7) { c = vec3(c.r, 0.0, c.b); }
			float top = max(c.r, max(c.g, c.b));
			sum += c * smoothstep(knee, 1.0, top) * w;
			total += w;
		}
	}
	COLOR = vec4(sum / total, 1.0);
}
"""

const GRADE_CODE: String = """
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D low_tex : filter_nearest, repeat_disable;
uniform sampler2D bloom_tex : filter_linear, repeat_disable;
uniform vec2 low_size;
uniform float water_y = 99999.0;
uniform float now = 0.0;
uniform vec3 water_tint = vec3(0.05, 0.06, 0.18);
uniform float water_mirror = 0.62;
uniform float water_fade = 0.006;
uniform float ripple = 1.0;
uniform float bloom_gain = 0.55;
uniform float levels = 30.0;
uniform vec3 gain = vec3(1.0);
uniform vec3 lift = vec3(0.0);
uniform float satur = 1.0;
uniform float dim = 0.0;
uniform vec3 dim_col = vec3(0.02, 0.01, 0.06);
const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
bool is_water(vec3 c) { return c.g > 0.985 && c.r < 0.7 && c.b < 0.7; }
vec3 pick(vec2 px) { return texture(low_tex, (clamp(px, vec2(0.0), low_size - 1.0) + 0.5) / low_size).rgb; }
void fragment() {
	vec2 px = floor(UV * low_size);
	vec3 c = pick(px);
	if (is_water(c)) {
		vec3 light = vec3(c.r, 0.0, c.b);
		float deep = max(0.0, px.y - water_y);
		float amp = (0.7 + deep * 0.045) * ripple;
		float wave = sin(px.y * 0.62 + now * 2.3) * amp + sin(px.y * 0.21 - now * 1.4 + px.x * 0.013) * amp * 0.8;
		vec2 src = vec2(px.x + floor(wave + 0.5), water_y - deep * 1.04 - 1.0);
		vec3 seen = pick(src);
		if (is_water(seen)) { seen = water_tint; }
		float keep = water_mirror * exp(-deep * water_fade);
		float line = step(0.86, sin(px.y * 1.1 + px.x * 0.035 + now * 1.7) * sin(px.x * 0.052 - now * 0.9 + px.y * 0.31));
		c = mix(water_tint, seen, keep) + vec3(0.05, 0.09, 0.14) * line * ripple + light;
	}
	c += texture(bloom_tex, UV).rgb * bloom_gain;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(grey), c, satur) * gain + lift;
	c = mix(c, dim_col, dim);
	int cell = int(mod(px.x, 4.0)) + int(mod(px.y, 4.0)) * 4;
	float edge = (BAYER[cell] + 0.5) / 16.0 - 0.5;
	c = floor(c * levels + 0.5 + edge * 0.85) / levels;
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
"""

const FINAL_CODE: String = """
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D grade_tex : filter_linear, repeat_disable;
uniform vec2 low_size;
uniform vec2 screen;
uniform vec2 center;
uniform float mag = 3.0;
uniform float vignette = 0.32;
uniform vec4 fade = vec4(0.0);
void fragment() {
	vec2 at = (UV - 0.5) * screen;
	vec2 p = at / mag + center;
	vec2 seam = floor(p + 0.5);
	vec2 uv = (seam + clamp((p - seam) * mag, -0.5, 0.5)) / low_size;
	vec3 c = texture(grade_tex, uv).rgb;
	vec2 q = (UV - 0.5) * 2.0;
	c *= 1.0 - vignette * smoothstep(0.55, 1.75, dot(q, q));
	COLOR = vec4(mix(c, fade.rgb, fade.a), 1.0);
}
"""


class Painter extends Node2D:
	var stage: RefCounted
	var layer: String = ""

	func _draw() -> void:
		stage.paint(layer, self)


var opts: Dictionary = {}
var stage: RefCounted
var tall: bool = false
var frame: Vector2i
var low: SubViewport
var bloom: SubViewport
var grade: SubViewport
var final: SubViewport
var world: Node2D
var backdrop: ColorRect
var over: Painter
var grade_mat: ShaderMaterial
var final_mat: ShaderMaterial
var painters: Array[Painter] = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var cut: int = arg.find("=")
			if cut > 0:
				opts[arg.substr(2, cut - 2)] = arg.substr(cut + 1)
			else:
				opts[arg.substr(2)] = "1"
	run()


func run() -> void:
	tall = opts.has("tall")
	root.title = "star3"
	RenderingServer.set_default_clear_color(Color.BLACK)
	stage = STAGE.new()
	var plan: Dictionary = {}
	if opts.has("plan"):
		plan = JSON.parse_string(FileAccess.get_file_as_string(opts["plan"]))
	stage.setup(plan, tall)
	build()
	await process_frame
	var code: int = 0
	for shot in String(opts.get("shot", "")).split(",", false):
		if not stage.open(shot):
			push_error("нет плана " + shot)
			code = 1
			continue
		if opts.has("still"):
			await stills(shot)
		else:
			code = maxi(code, await film(shot))
	quit(code)


func port(size: Vector2i, parent: Node) -> SubViewport:
	var v: SubViewport = SubViewport.new()
	v.size = size
	v.disable_3d = true
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	v.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	parent.add_child(v)
	return v


func screen_rect(parent: Node, size: Vector2i, code: String) -> ShaderMaterial:
	var rect: ColorRect = ColorRect.new()
	rect.size = Vector2(size)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = code
	rect.material = mat
	parent.add_child(rect)
	return mat


## Кадры вложены друг в друга: движок рисует вложенный раньше внешнего, поэтому цепочка идёт без отставания.
func build() -> void:
	frame = Vector2i(360, 640) if tall else Vector2i(640, 360)
	var inner: Vector2i = frame + Vector2i(MARGIN * 2, MARGIN * 2)
	final = port(frame * SCALE, root)
	grade = port(inner, final)
	bloom = port(Vector2i(ceili(inner.x / 4.0), ceili(inner.y / 4.0)), grade)
	low = port(inner, bloom)
	backdrop = ColorRect.new()
	backdrop.size = Vector2(inner)
	low.add_child(backdrop)
	world = Node2D.new()
	low.add_child(world)
	for layer in stage.LAYERS:
		var one: Painter = Painter.new()
		one.stage = stage
		one.layer = layer
		if String(layer).ends_with("+"):
			var add_mat: CanvasItemMaterial = CanvasItemMaterial.new()
			add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			one.material = add_mat
		world.add_child(one)
		painters.append(one)
	var bloom_mat: ShaderMaterial = screen_rect(bloom, bloom.size, BLOOM_CODE)
	bloom_mat.set_shader_parameter("low_tex", low.get_texture())
	bloom_mat.set_shader_parameter("low_size", Vector2(inner))
	grade_mat = screen_rect(grade, inner, GRADE_CODE)
	grade_mat.set_shader_parameter("low_tex", low.get_texture())
	grade_mat.set_shader_parameter("bloom_tex", bloom.get_texture())
	grade_mat.set_shader_parameter("low_size", Vector2(inner))
	final_mat = screen_rect(final, final.size, FINAL_CODE)
	final_mat.set_shader_parameter("grade_tex", grade.get_texture())
	final_mat.set_shader_parameter("low_size", Vector2(inner))
	final_mat.set_shader_parameter("screen", Vector2(final.size))
	over = Painter.new()
	over.stage = stage
	over.layer = "over"
	final.add_child(over)


## Состояние кадра в момент t: камера, фон, краски. Мир сдвигается по целым точкам малого кадра (сетка не
## дрожит), остаток сдвига и лёгкий наезд push достаются уже увеличенной картинке.
func pose(t: float) -> void:
	stage.at(t)
	var view: Dictionary = stage.view()
	var zoom: float = view.get("zoom", 1.0)
	var push: float = view.get("push", 1.0)
	var at: Vector2 = view["at"]
	var half: Vector2 = Vector2(low.size) * 0.5
	var want: Vector2 = half - at * zoom
	var whole: Vector2 = want.round()
	world.transform = Transform2D(0.0, Vector2(zoom, zoom), 0.0, whole)
	var center: Vector2 = half + (whole - want)
	final_mat.set_shader_parameter("center", center)
	final_mat.set_shader_parameter("mag", float(SCALE) * push)
	over.transform = Transform2D(0.0, Vector2.ONE * zoom * push * float(SCALE), 0.0,
			Vector2(final.size) * 0.5 + (whole - center) * push * float(SCALE))
	stage.over_zoom = zoom * push * float(SCALE)
	var look: Dictionary = stage.look()
	final_mat.set_shader_parameter("vignette", look.get("vignette", 0.32))
	final_mat.set_shader_parameter("fade", look.get("fade", Color(0, 0, 0, 0)))
	grade_mat.set_shader_parameter("now", stage.clock)
	grade_mat.set_shader_parameter("water_y", (whole.y + float(look.get("water", 99999.0)) * zoom))
	for key in ["water_tint", "water_mirror", "water_fade", "ripple", "bloom_gain", "levels", "gain", "lift",
			"satur", "dim", "dim_col"]:
		grade_mat.set_shader_parameter(key, look.get(key, stage.LOOK[key]))
	var back: Dictionary = stage.back()
	backdrop.visible = not back.is_empty()
	if backdrop.visible:
		backdrop.material = back["mat"]
		for key in back.get("set", {}):
			(back["mat"] as ShaderMaterial).set_shader_parameter(key, back["set"][key])
		(back["mat"] as ShaderMaterial).set_shader_parameter("size", Vector2(low.size))
		(back["mat"] as ShaderMaterial).set_shader_parameter("cam", (half - whole) / zoom)
		(back["mat"] as ShaderMaterial).set_shader_parameter("zoom", zoom)
	for one in painters:
		one.queue_redraw()
	over.queue_redraw()


func grab() -> Image:
	return final.get_texture().get_image()


func stills(shot: String) -> void:
	var folder: String = opts.get("out", ".")
	DirAccess.make_dir_recursive_absolute(folder)
	for text in String(opts["still"]).split(",", false):
		var t: float = float(text)
		if text.ends_with("%"):
			t = stage.length() * float(text.trim_suffix("%")) / 100.0
		pose(t)
		await RenderingServer.frame_post_draw
		await process_frame
		pose(t)
		await RenderingServer.frame_post_draw
		var name: String = "%s_%s%06.2f.png" % [shot, "tall_" if tall else "", t]
		grab().save_png(folder.path_join(name))
		print("[площадка] кадр ", name)


func film(shot: String) -> int:
	var fps: int = int(opts.get("fps", "60"))
	var total: int = roundi(stage.length() * fps)
	var from: int = roundi(float(opts.get("from", "0")) * fps)
	var path: String = opts["out"]
	if DirAccess.dir_exists_absolute(path):
		path = path.path_join("%s%s.mp4" % [shot, "_tall" if tall else ""])
	var args: PackedStringArray = PackedStringArray(["-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
			"-s", "%dx%d" % [final.size.x, final.size.y], "-r", str(fps), "-i", "-",
			"-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
			"-c:v", "libx264", "-preset", "veryfast", "-crf", opts.get("crf", "13"),
			"-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv", path])
	var proc: Dictionary = OS.execute_with_pipe(opts.get("ffmpeg", "ffmpeg"), args)
	if proc.is_empty():
		push_error("ffmpeg не запустился")
		return 2
	var pipe: FileAccess = proc["stdio"]
	pose(float(from) / fps)
	await RenderingServer.frame_post_draw
	await process_frame
	var began: int = Time.get_ticks_msec()
	for k in range(from, total):
		pose(float(k) / fps)
		await RenderingServer.frame_post_draw
		var img: Image = grab()
		img.convert(Image.FORMAT_RGB8)
		pipe.store_buffer(img.get_data())
		if k % 120 == 0:
			print("[площадка] %s %d/%d, %.1f к/с" % [shot, k, total,
					float(k - from + 1) * 1000.0 / maxf(1.0, float(Time.get_ticks_msec() - began))])
	var complaints: FileAccess = proc["stderr"]
	pipe.close()
	while OS.is_process_running(proc["pid"]):
		await process_frame
	var said: String = complaints.get_as_text() if complaints.is_open() else ""
	if said != "":
		print("[ffmpeg] ", said)
	print("[площадка] ", shot, " готов: ", total - from, " кадров → ", path)
	return OS.get_process_exit_code(proc["pid"])
