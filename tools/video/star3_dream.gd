extends Node2D
## Вихрь и туннель между мирами («Звёздное зёрнышко 3»): сон Гостя закрывает кадр целиком.
## Макропиксель 4×4, ровные пятна без размытия — рукава вихря (сумерки, вода, огни) и рамы туннеля
## с фонарями. Гость летит поверх, слоем «over» (tools/video/star3_folk.gd).

const CODE: String = """
shader_type canvas_item;
render_mode unshaded;

uniform vec2 eye = vec2(0.0);        // середина, px мира
uniform float t = 0.0;               // сколько пролетели
uniform float tunnel = 0.0;          // 0 — вихрь, 1 — туннель
uniform float reach = 4000.0;        // докуда раскрылся, макропикселей
uniform float light = 0.0;           // свет в конце, макропикселей
uniform vec2 shape = vec2(1.6, 1.0); // рамы туннеля: под кадр

varying vec2 spot;

const float CELL = 4.0;
const vec3 DEEP = vec3(0.043, 0.055, 0.141);
const vec3 GLARE = vec3(1.0, 0.878, 0.855);
const vec3 GOLD = vec3(1.0, 0.784, 0.439);

// Три рукава вихря: сумерки, вода, огни — от глубины к гребню.
const vec3 ARM[12] = vec3[12](
	vec3(0.141, 0.102, 0.267), vec3(0.341, 0.251, 0.529), vec3(0.494, 0.384, 0.722), vec3(0.718, 0.604, 0.910),
	vec3(0.078, 0.157, 0.353), vec3(0.122, 0.373, 0.651), vec3(0.290, 0.651, 0.878), vec3(0.659, 0.902, 1.0),
	vec3(0.243, 0.110, 0.243), vec3(0.541, 0.227, 0.345), vec3(0.910, 0.455, 0.231), vec3(1.0, 0.784, 0.439));
// Рамы туннеля: лиловая, синяя, розовая, сумеречная.
const vec3 FRAME[4] = vec3[4](vec3(0.341, 0.251, 0.529), vec3(0.200, 0.290, 0.560), vec3(0.624, 0.361, 0.545),
	vec3(0.231, 0.180, 0.400));

float hsh(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec3 vortex(vec2 p) {
	float r = length(p);
	float turn = atan(p.y, p.x) / 6.2831853;
	float s = log2(max(r, 1.0)) * 1.15 + turn * 3.0 - t;
	float f = fract(s);
	int arm = int(mod(floor(s), 3.0));
	int tone = f < 0.34 ? 0 : (f < 0.62 ? 1 : (f < 0.86 ? 2 : 3));
	vec3 col = ARM[arm * 4 + tone];
	// Огоньки: летят вместе с рукавом.
	vec2 seed = vec2(floor(s * 7.0), floor(turn * 40.0 + floor(s) * 3.0));
	if (hsh(seed) > 0.975 && tone < 3) {
		col = arm == 1 ? vec3(0.85, 0.97, 1.0) : GOLD;
	}
	return mix(DEEP, col, clamp(floor(r / 3.0) / 6.0, 0.0, 1.0));
}

vec3 corridor(vec2 p) {
	vec2 q = abs(p) / shape;
	float r = max(max(q.x, q.y), 0.5);
	float s = log2(r) * 2.2 - t;
	float ring = floor(s);
	float f = fract(s);
	bool side = q.x > q.y;
	vec3 base = FRAME[int(mod(ring, 4.0))];
	vec3 col = base * (side ? 0.82 : (p.y < 0.0 ? 1.12 : 0.95));
	if (f > 0.86) {
		col = mix(base, vec3(1.0), 0.38);
	} else if (f < 0.22) {
		col = base * 0.55;
	}
	// Швы кладки: по длине стороны, у соседних рам — вразбежку.
	float along = (side ? p.y / shape.y : p.x / shape.x) / r;
	float seam = fract(along * 3.0 + 0.5 * mod(ring, 2.0));
	if (f >= 0.22 && f <= 0.86 && seam < 0.07) {
		col = base * 0.62;
	}
	// Фонарь посередине каждой второй рамы.
	if (mod(ring, 2.0) < 0.5 && abs(along) < 0.085 && f > 0.34 && f < 0.74) {
		col = (abs(along) < 0.045 && f > 0.44 && f < 0.64) ? vec3(1.0, 0.96, 0.82) : GOLD;
	}
	return mix(DEEP, col, clamp(floor(r / 2.0) / 7.0, 0.0, 1.0));
}

void vertex() {
	spot = VERTEX;
}

void fragment() {
	vec2 p = floor((spot - eye) / CELL) + 0.5;
	float far = length(p);
	if (far > reach) {
		discard;
	}
	vec3 col = tunnel > 0.5 ? corridor(p) : vortex(p);
	if (far > reach - 2.0) {
		col = GLARE;
	}
	float gap = tunnel > 0.5 ? max(abs(p.x) / shape.x, abs(p.y) / shape.y) : far;
	if (gap < light) {
		col = GLARE;
	} else if (gap < light * 1.3) {
		col = mix(col, GLARE, 0.5);
	} else if (gap < light * 1.7) {
		col = mix(col, GLARE, 0.22);
	}
	COLOR = vec4(col, 1.0);
}
"""

var _mat: ShaderMaterial = null


func _ready() -> void:
	name = "Dream"
	z_as_relative = false
	z_index = 27
	var sh: Shader = Shader.new()
	sh.code = CODE
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	material = _mat


## Числа сна от режиссёра: {uniform: значение}. Материал unshaded: ночь мира сон не гасит.
func show_dream(numbers: Dictionary) -> void:
	for key in numbers:
		_mat.set_shader_parameter(key, numbers[key])
	queue_redraw()


func _draw() -> void:
	var canvas: Transform2D = get_viewport().get_canvas_transform().affine_inverse()
	draw_rect((canvas * get_viewport_rect()).grow(16.0), Color.WHITE)
