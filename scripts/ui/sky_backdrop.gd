class_name SkyBackdrop
extends CanvasLayer
## Фон мира (ADR-003 V3, концепт A «Споровый луг»): небо, светила, дальний и
## средний план, споры в воздухе — и задняя стена пещер вместо неба под рельефом.
## Образец — tools/style_concepts.gd (_sky_spore, paint_far, paint_mid, _backwall).
##
## Всё квадратное: небо считается по сетке пикселей мира на экране (зум камеры),
## полосатая луна Мурры (газовый гигант) — макропикселями 2×2, градиент — ступенями с
## дизерингом Байера, стена — по пикселям мира, ровно в сетке тайлов.
##
## Стоимость (issue #7: небо — фон, оно не должно стоить кадра):
##  * один прямоугольник на весь экран с шейдером; на ЦП в кадре — только сверка
##    камеры (сдвиг → два uniform), раз в GRADIENT_CHECK_SEC — цвета фазы суток;
##  * силуэты дальнего и среднего плана — маски L8, запекаются один раз
##    нативным Image.fill_rect (все силуэты — прямоугольники); цвет — uniform;
##  * рельеф для стены — текстура W×1 (строки поверхности и границ биомов),
##    пересобирается только по World.explored_reset (новый мир, загрузка);
##  * споры и мерцание звёзд анимирует шейдер по TIME — перерисовки нет.
##
## Свет суток — три фазы ADR-003 § 4.1: день, сумерки, ночь. phase_weights(dl)
## даёт их веса, ambient(dl) — цвет CanvasModulate мира (main.gd, секция tint).

const GRADIENT_CHECK_SEC: float = 0.25
const EchoHorizon := preload("res://scripts/ui/echo_horizon.gd")

## Амбиент мира (CanvasModulate): день, сумерки, ночь — ADR-003 § 7.3, V3.
const AMB_DAY: Color = Color("#FFF6EA")
const AMB_DUSK: Color = Color("#B8889A")
const AMB_NIGHT: Color = Color("#3A3050")

## Небо: верх / горизонт по фазам (PAL.spore).
const SKY_DAY: Array[Color] = [Color("#D8B6A8"), Color("#F3E2C8")]
const SKY_DUSK: Array[Color] = [Color("#5E436A"), Color("#F09A6A")]
const SKY_NIGHT: Array[Color] = [Color("#161220"), Color("#33243C")]
const FAR: Color = Color("#C7A6B6")
const FAR2: Color = Color("#B08CA4")
## Снежный мир (котолёт): холодное голубое небо и снежные дали.
const SKY_DAY_SNOW: Array[Color] = [Color("#9EBEDC"), Color("#E6F0F8")]
const SKY_DUSK_SNOW: Array[Color] = [Color("#4A5A86"), Color("#E8A890")]
const SKY_NIGHT_SNOW: Array[Color] = [Color("#0E1426"), Color("#26324C")]
const FAR_SNOW: Color = Color("#C6D4E4")
const FAR2_SNOW: Color = Color("#A8BAD0")
## Грибной лес: сиреневое небо с бирюзовым горизонтом, лиловые дали.
const SKY_DAY_MUSH: Array[Color] = [Color("#B49AD8"), Color("#DCEAE6")]
const SKY_DUSK_MUSH: Array[Color] = [Color("#3C2C6A"), Color("#D088B8")]
const SKY_NIGHT_MUSH: Array[Color] = [Color("#0E0A1E"), Color("#24183E")]
const FAR_MUSH: Color = Color("#B49ACC")
const FAR2_MUSH: Color = Color("#9478B4")
## Горы: ясное синее небо и сизые дальние хребты.
const SKY_DAY_MNT: Array[Color] = [Color("#6E9ED6"), Color("#D8E8F4")]
const SKY_DUSK_MNT: Array[Color] = [Color("#3E4A7A"), Color("#F0A87A")]
const SKY_NIGHT_MNT: Array[Color] = [Color("#0C1022"), Color("#222A48")]
const FAR_MNT: Color = Color("#9AA8C0")
const FAR2_MNT: Color = Color("#7A88A4")
## Адский край: дымное багровое небо и тёмные дали.
const SKY_DAY_HELL: Array[Color] = [Color("#7A2A22"), Color("#F09A5A")]
const SKY_DUSK_HELL: Array[Color] = [Color("#3A1218"), Color("#E0603A")]
const SKY_NIGHT_HELL: Array[Color] = [Color("#140608"), Color("#3A1210")]
const FAR_HELL: Color = Color("#6A2A2A")
const FAR2_HELL: Color = Color("#4A1A1E")
## Город котиков: тёплое золотистое небо и сиреневые крыши вдали.
const SKY_DAY_CITY: Array[Color] = [Color("#E0B898"), Color("#FBEAD0")]
const SKY_DUSK_CITY: Array[Color] = [Color("#6A4A7A"), Color("#F8B070")]
const SKY_NIGHT_CITY: Array[Color] = [Color("#141024"), Color("#30244A")]
const FAR_CITY: Color = Color("#C8A8B8")
const FAR2_CITY: Color = Color("#A888A0")
## Ёлочный лес (#1245): небо в зелень над ельником, дали — синие ели одна за другой.
const SKY_DAY_FOREST: Array[Color] = [Color("#86B8A8"), Color("#DCEED4")]
const SKY_DUSK_FOREST: Array[Color] = [Color("#2E4650"), Color("#E2A878")]
const SKY_NIGHT_FOREST: Array[Color] = [Color("#08140F"), Color("#1C3026")]
const FAR_FOREST: Color = Color("#6E9A84")
const FAR2_FOREST: Color = Color("#4A7662")
## Костяной край (#1263): небо пыльное, охристое; вдали — столовые горы с плоскими вершинами.
const SKY_DAY_BONES: Array[Color] = [Color("#D8A868"), Color("#F6E0B8")]
const SKY_DUSK_BONES: Array[Color] = [Color("#6A3040"), Color("#F0985A")]
const SKY_NIGHT_BONES: Array[Color] = [Color("#160C14"), Color("#3A2422")]
const FAR_BONES: Color = Color("#C89468")
const FAR2_BONES: Color = Color("#A47250")
## Под кронами Ёлочного леса днём чуть темнее и зеленее (множитель амбиента): полумрак ельника.
const AMB_FOREST: Color = Color(0.86, 0.94, 0.86)

## Ширина периода силуэтов, px мира: дальний план (даль края) и средний (деревья).
const FAR_W: int = 640
const FAR_H: int = 96
const MID_W: int = 960
const MID_H: int = 128
## Огни вдали (#1040): окно далёкого дома Города, px маски; доля тёмных окон и «ночников»
## (остальные гаснут к середине ночи); значения маски — ночник и засыпающее окно на доме
## светлого тона, FAR_ALT_ADD — прибавка для дома тёмного тона. Шейдер делит значение на 40.
const FAR_WIN: Vector2i = Vector2i(2, 3)
const FAR_DARK: float = 0.3
const FAR_OWLS: float = 0.2
const FAR_OWL: int = 160
const FAR_SLEEPY: int = 180
const FAR_ALT_ADD: int = 40
## Параллакс по горизонтали: доля сдвига камеры (0 — стоит, 1 — как мир).
const PAR_FAR: float = 0.12
const PAR_MID: float = 0.3
const PAR_SPORES: float = 0.5
## Параллакс горизонта по вертикали: горизонт — на уровне моря мира, но ходит
## за камерой в PAR_HORIZON раз медленнее (герой под землёй — горизонт уходит вверх).
## Отсчёт — от того места экрана, где стоит герой: на телефоне стоя он выше середины
## (ViewZoom.portrait_focus), и горизонт от середины экрана уходил за землю — дальних домов
## и огней вдали стоя не было видно (#1092). Лёжа и на ПК герой посередине — как раньше.
const PAR_HORIZON: float = 0.3

# i18n: нет — код шейдера: русские в нём только комментарии
const SHADER_CODE: String = """
shader_type canvas_item;
render_mode blend_disabled;

// Камера: мир в px левого верхнего угла экрана, единиц экрана на px мира.
uniform vec2 cam = vec2(0.0);
uniform float zoom = 2.2;
uniform vec2 view = vec2(582.0, 327.0); // экран в пикселях мира
uniform float sea = 832.0;           // уровень моря в px мира: якорь горизонта
uniform float par_hor = 0.3;
uniform float focus = 0.0;           // стоя камера смотрит ниже героя на столько px мира
uniform vec3 par = vec3(0.12, 0.3, 0.5);   // параллакс: мезы, исполины, споры

// Фаза суток: веса день / сумерки / ночь.
uniform vec3 phase = vec3(1.0, 0.0, 0.0);
uniform vec3 sky_top = vec3(0.85, 0.71, 0.66);
uniform vec3 sky_hor = vec3(0.95, 0.89, 0.78);
uniform vec3 far1;
uniform vec3 far_alt;
uniform vec3 far2;
uniform vec3 mid1;
uniform vec3 mid2;
uniform vec3 bio = vec3(0.5, 0.9, 0.82);
uniform vec2 sun = vec2(-100.0);     // центр солнца, px экрана в пикселях мира
uniform float sun_a = 1.0;
// Огни вдали (Город): доля ночи (0 — закат, 1 — рассвет; днём 0) и цвет света в окне.
uniform float night_t = 0.0;
uniform vec3 lamp = vec3(1.0, 0.82, 0.44);

// Задняя стена пещер: рельеф (r — поверхность, g — средние пещеры, b — глубина;
// номера строк тайлов), цвета биомов, амбиент мира (стена — под ним, как тайлы).
uniform sampler2D relief : filter_nearest, repeat_disable;
uniform int world_w = 640;
uniform vec3 amb = vec3(1.0);
uniform vec3 wall0;
uniform vec3 wall0d;
uniform vec3 wall1;
uniform vec3 wall1d;
uniform vec3 wall2;
uniform vec3 wall2d;
uniform vec3 glow1;
uniform vec3 glow2;

uniform sampler2D far_mask : filter_nearest, repeat_enable;
uniform sampler2D mid_mask : filter_nearest, repeat_enable;
uniform sampler2D grove : filter_nearest, repeat_disable;
uniform float grove_x = 0.28;
uniform float echo_pulse = -1.0; // до первого имени рощи нет
uniform int voice_shape = 0;

varying vec2 bpos;

const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

float hsh(int x, int y, int s) {
	uint n = uint(x) * 374761393u + uint(y) * 668265263u + uint(s) * 982451653u + 1013904223u;
	n = (n ^ (n >> 13u)) * 1274126177u;
	n = n ^ (n >> 16u);
	return float(n & 65535u) / 65535.0;
}

// Остаток для неотрицательного a (сдвиг 1 << 20 держит параллакс в плюсе).
int imod(int a, int m) {
	return (a + (1 << 20) / m * m) % m;
}

void vertex() {
	bpos = VERTEX;
}

vec3 wall(ivec2 w) {
	ivec2 c = ivec2(floor(vec2(w) / 16.0));
	vec3 rr = texelFetch(relief, ivec2(clamp(c.x, 0, world_w - 1), 0), 0).rgb * 255.0;
	int bio_i = c.y >= int(rr.b + 0.5) ? 2 : (c.y >= int(rr.g + 0.5) ? 1 : 0);
	vec3 base = bio_i == 2 ? wall2 : (bio_i == 1 ? wall1 : wall0);
	vec3 dark = bio_i == 2 ? wall2d : (bio_i == 1 ? wall1d : wall0d);
	vec3 col = mix(base, dark, hsh(w.x >> 2, w.y >> 2, 241) * 0.8);
	if (hsh(w.x >> 1, w.y >> 1, 242) < 0.08) {
		col *= 0.7;
	}
	col *= amb;
	// Нити мицелия в стене светятся сами (под амбиент не попадают).
	if (bio_i > 0 && hsh(w.x, w.y, 243) < 0.003) {
		col = bio_i == 1 ? glow1 : glow2;
	}
	return col;
}

void fragment() {
	// Пиксель мира под фрагментом: под рельефом — задняя стена.
	vec2 wp = cam + bpos / zoom;
	ivec2 wi = ivec2(floor(wp));
	ivec2 wc = ivec2(floor(wp / 16.0));
	float srow = texelFetch(relief, ivec2(clamp(wc.x, 0, world_w - 1), 0), 0).r * 255.0;
	if (float(wc.y) > srow + 0.5) {
		COLOR = vec4(wall(wi), 1.0);
	} else {
		// Небо — в сетке пикселей мира, привязанной к экрану.
		vec2 pf = floor(bpos / zoom);
		ivec2 p = ivec2(pf);
		// Горизонт — от места героя на экране (horizon_y считает так же).
		float anchor = view.y * 0.5 - focus;
		float hz = floor(anchor + (sea - (cam.y + anchor)) * par_hor);
		// 1. Градиент: 7 ступеней с дизерингом Байера 4×4.
		float t = pow(clamp(pf.y / max(hz, 1.0), 0.0, 1.0), 1.25);
		float d = BAYER[(p.y & 3) * 4 + (p.x & 3)] / 16.0;
		float q = clamp(floor(t * 7.0 + d - 0.5) / 7.0, 0.0, 1.0);
		vec3 col = mix(sky_top, sky_hor, q);
		// 2. Звёзды (ночью), мерцают по TIME.
		if (phase.z > 0.01) {
			float hs = hsh(p.x, p.y, 5);
			if (hs < 0.0009) {
				float k = 0.35 + hsh(p.x, p.y, 6) * 0.65;
				float tw = 0.65 + 0.35 * sin(TIME * (1.0 + k) + float(p.x) * 0.3);
				col = mix(col, vec3(0.96, 0.9, 0.81), phase.z * k * tw);
			}
		}
		// 3. Солнце: маленькое белое, квадрат с крестом и ступенчатым ореолом.
		vec2 ds = abs(pf - sun);
		float ch = max(ds.x, ds.y);
		if (sun_a > 0.0 && ch < 16.0) {
			if (ds.x <= 2.0 && ds.y <= 2.0) {
				col = mix(col, vec3(1.0, 0.973, 0.91), sun_a);
			} else if ((ds.x <= 3.0 && ds.y <= 1.0) || (ds.x <= 1.0 && ds.y <= 3.0)) {
				col = mix(col, vec3(1.0, 0.94, 0.816), sun_a);
			} else {
				float hb = floor(ch / 2.0) * 2.0;
				col = mix(col, vec3(1.0, 0.95, 0.85), sun_a * 0.32 * (1.0 - hb / 16.0));
			}
		}
		// 4. Полосатая луна Мурры (газовый гигант) в полнеба: полосы, тень слева, макропиксели 2×2.
		vec2 gc = vec2(view.x * 0.78, view.y * 0.28);
		float gr = view.y * 0.36;
		vec2 m = floor(pf / 2.0) * 2.0 + 1.0;
		vec2 uv = (m - gc) / gr;
		if (dot(uv, uv) <= 1.0) {
			int b = int(floor((uv.y + 1.0) * 5.0 + sin(uv.x * 3.0) * 0.6));
			vec3 g = (b % 2 == 0) ? vec3(0.851, 0.765, 0.863) : vec3(0.765, 0.651, 0.788);
			if (b == 6) {
				g = vec3(0.91, 0.725, 0.659);
			}
			g = mix(g, sky_top, clamp((-uv.x - 0.15) * 1.4, 0.0, 0.8));
			if (uv.x > 0.55) {
				g = mix(g, vec3(1.0, 0.69, 0.478), 0.5 * phase.y);
			}
			float lit = phase.x + phase.y * 0.75 + phase.z * 0.35;
			col = mix(g, sky_top, 1.0 - lit);
		}
		// 5. Дальний план: грибные столовые горы и холмы в дымке.
		int fy = int(hz) - p.y;          // сколько px над горизонтом
		if (fy <= 0) {
			col = far2;
		} else if (fy <= FAR_H) {
			int fx = imod(p.x + int(floor(cam.x * par.x)), FAR_W);
			float fm = texelFetch(far_mask, ivec2(fx, FAR_H - fy), 0).r * 255.0 / 40.0;
			if (fm > 0.5) {
				col = fm < 1.5 ? far2 : (fm < 2.5 ? far1 : (fm < 3.5 ? far_alt : (fm < 4.75 ? far1 : far_alt)));
				if (fm > 3.5) {
					// Окно далёкого дома: днём — тон стены, в сумерках загорается. «Ночник»
					// (4 и 5) горит до утра; остальные (4,5 и 5,5) к середине ночи гаснут —
					// город засыпает — и под утро загораются снова.
					float lit = clamp(phase.z + phase.y * 0.7, 0.0, 1.0);
					if ((fm > 4.25 && fm < 4.75) || fm > 5.25) {
						lit *= 1.0 - smoothstep(0.30, 0.42, night_t) + smoothstep(0.86, 0.94, night_t);
					}
					col = mix(col, lamp, lit * 0.9);
				}
			}
		}
		// 6. Средний план: деревья края (сакуры, ёлочки, грибы); ночью светятся огоньки.
		int my = int(hz) + 6 - p.y;
		if (my > 0 && my <= MID_H) {
			int mx = imod(p.x + int(floor(cam.x * par.y)), MID_W);
			float mm = texelFetch(mid_mask, ivec2(mx, MID_H - my), 0).r * 255.0 / 40.0;
			if (mm > 0.5) {
				col = mm < 1.5 ? mid1 : (mm < 2.5 ? mid2 : mix(mid1, bio, phase.y + phase.z));
			}
		}
		// На стороне берега, чтобы сама лапа не закрывала отклик рощи.
		// При крупном зуме оставляем место между карточкой «Сейчас» и героем.
		if (echo_pulse >= 0.0) {
			ivec2 dims = textureSize(grove, 0);
			float cy = clamp(hz - min(anchor * 0.36, 110.0), anchor * 0.60, anchor * 0.74);
			ivec2 g = p - ivec2(int(view.x * grove_x), int(cy)) + dims / 2;
			bool islands = dims.x > 73;
			if (islands) {
				// Центр рощи в панораме на 17 px ниже середины. При приближении
				// камеры вся гряда помещается на своей половине экрана.
				float k = min(1.0, min(view.x * 0.45 / float(dims.x), anchor * 0.65 / float(dims.y)));
				vec2 center = floor(vec2(view.x * grove_x, cy - 17.0 * k));
				g = ivec2(floor((bpos / zoom - center) / max(k, 0.01))) + dims / 2;
			}
			if (g.x >= 0 && g.y >= 0 && g.x < dims.x && g.y < dims.y) {
				vec4 ink = texelFetch(grove, g, 0);
				float pulse = islands && voice_shape != 0 ? 0.0 : echo_pulse;
				if (islands && ink.a > 0.89) {
					// В непрозрачном пикселе помещается и номер голоса, и признак глаз.
					int mark = 255 - int(ink.a * 255.0 + 0.5);
					pulse = (mark & 15) == voice_shape ? echo_pulse : 0.0;
					if (mark >= 16) {
						ink.rgb = mix(ink.rgb, vec3(1.0, 0.96, 0.65), smoothstep(0.0, 0.35, pulse));
					}
					ink.a = 1.0;
				}
				vec3 lit = mix(ink.rgb, vec3(1.0, 0.97, 0.83), 0.48 * pulse);
				col = mix(col, lit, ink.a * (0.86 + 0.14 * pulse));
			}
		}
		// 7. Споры в воздухе: медленные квадратики, ночью светятся бирюзой.
		vec2 sq = pf + floor(cam * par.z) + floor(vec2(-TIME * 3.0, TIME * 1.6));
		ivec2 sc = ivec2(floor(sq / 22.0));
		float h0 = hsh(sc.x, sc.y, 31);
		if (h0 < 0.3) {
			ivec2 o = ivec2(floor(vec2(hsh(sc.x, sc.y, 32), hsh(sc.x, sc.y, 33)) * 20.0)) + 1;
			o.x += int(floor(sin(TIME * 0.7 + h0 * 40.0) * 1.5));
			if (all(equal(ivec2(floor(sq)) - sc * 22, o))) {
				col = mix(col, vec3(1.0, 0.97, 0.9), 0.55 * (phase.x + phase.y * 0.5));
				col = mix(col, bio, (0.55 + h0 * 1.3) * (phase.z + phase.y * 0.5));
			}
		}
		COLOR = vec4(col, 1.0);
	}
}
"""

var _view: ColorRect = null
var _mat: ShaderMaterial = null
var _grad_t: float = 0.0
var _key: PackedInt32Array = PackedInt32Array()
var _cam: Vector2 = Vector2(INF, INF)
var _zoom: float = -1.0
var _size: Vector2 = Vector2.ZERO
## Сдвиг камеры ниже героя на телефоне стоя, px мира (uniform focus).
var _focus: float = 0.0
var _relief: ImageTexture = null
## Картинка рельефа: при срезе неба правим в ней только затронутые столбцы.
var _relief_image: Image = null
## Столбцы, где на картинке рельефа стоит срез неба: срез убрали (отмена взрыва в редакторе) —
## стена в них возвращается.
var _cut_shown: Array = []
## Палитры фаз: день, сумерки, ночь — {имя uniform: Color}.
var _pal: Array[Dictionary] = []
## Биом, под который собраны палитры (сменился перелётом — пересобрать).
var _pal_biome: String = ""
var _pal_pack: int = 0
var _grove_color: Color = Color.TRANSPARENT
var _grove_key: int = -1
var _voice_shape: int = 0
var _echo_pulse: float = -1.0
var _grove_x: float = 0.28

# ---------------------------------------------- СЧЁТЧИКИ (для замеров)
## Время в _process и отрисовке неба, мкс (tools/hud_probe.gd).
var stat_us: int = 0
var stat_frames: int = 0
var stat_redraws: int = 0


func _ready() -> void:
	layer = -100
	var sh: Shader = Shader.new()
	sh.code = SHADER_CODE.replace("FAR_W", str(FAR_W)).replace("FAR_H", str(FAR_H)) \
			.replace("MID_W", str(MID_W)).replace("MID_H", str(MID_H))
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_view = ColorRect.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.material = _mat
	_view.draw.connect(func() -> void: stat_redraws += 1)
	add_child(_view)
	_build_palettes()
	_mat.set_shader_parameter("sea", float(World.SEA_LEVEL * World.TILE))
	_mat.set_shader_parameter("par_hor", PAR_HORIZON)
	_mat.set_shader_parameter("par", Vector3(PAR_FAR, PAR_MID, PAR_SPORES))
	_mat.set_shader_parameter("bio", _v3(DB.pal("bio")))
	_mat.set_shader_parameter("glow1", _v3(DB.pal("m_glow")))
	_mat.set_shader_parameter("glow2", _v3(DB.pal("d_glow")))
	_set_walls()
	_rebuild_relief()
	World.explored_reset.connect(_rebuild_relief)
	World.relief_changed.connect(_update_wall_tops)


func _process(delta: float) -> void:
	if _view == null:
		return
	var t0: int = Time.get_ticks_usec()
	stat_frames += 1
	# Камера: левый верхний угол экрана в мире и зум — сдвиг стены и параллакса.
	var ct: Transform2D = get_viewport().get_canvas_transform()
	var z: float = ct.x.x
	if z > 0.0:
		var c: Vector2 = -ct.origin / z
		if z != _zoom or _view.size != _size:
			_zoom = z
			_size = _view.size
			_mat.set_shader_parameter("zoom", z)
			_mat.set_shader_parameter("view", _size / z)
			_grad_t = 0.0   # солнце считается в долях экрана
		if c.distance_squared_to(_cam) > 0.0001:
			_cam = c
			_mat.set_shader_parameter("cam", c)
		sync_focus(_size, z)
	_sync_grove()
	# Цвета фазы суток и солнце: сверка раз в GRADIENT_CHECK_SEC, в 8-битной точности.
	_grad_t -= delta
	if _pal_biome != World.biome or _pal_pack != WorldPack.text.hash():
		_build_palettes()
		_key = PackedInt32Array()
		_grad_t = 0.0
	if _grad_t <= 0.0:
		_grad_t = GRADIENT_CHECK_SEC
		_update_phase()
	stat_us += Time.get_ticks_usec() - t0


## Роща летит с героями между краями. У всей гряды одна текстура, меняется
## только с именами. При отклике меняются два числа, не рисунок островков.
func _sync_grove() -> void:
	var echo = Game.star_echo
	var tint: Color = echo.grove_color() if is_instance_valid(echo) else Color.TRANSPARENT
	var song := Game.star_song
	if tint != _grove_color or _grove_key != song.sky_key:
		_grove_color = tint
		_grove_key = song.sky_key
		if tint.a > 0.0:
			var img := _bake_grove(tint)
			if not song.words.is_empty():
				img = EchoHorizon.new().panorama(img, song.words)
			_mat.set_shader_parameter("grove", ImageTexture.create_from_image(img))
		else:
			_mat.set_shader_parameter("grove", null)
	var pulse: float = echo.echo_pulse if tint.a > 0.0 else -1.0
	if tint.a > 0.0:
		if _voice_shape != echo.voice_shape:
			_voice_shape = echo.voice_shape
			_mat.set_shader_parameter("voice_shape", _voice_shape)
		var x := 0.72 if echo.bank.x >= 0 and echo.bank.x > echo.global_position.x / World.TILE else 0.28
		if _grove_x != x:
			_grove_x = x
			_mat.set_shader_parameter("grove_x", x)
	if pulse != _echo_pulse:
		_echo_pulse = pulse
		_mat.set_shader_parameter("echo_pulse", pulse)


## В ладони та же вещь, что на горизонте, пока ещё без земли под ней.
## Для формы 0 — вся роща 73×51, для остальных — миниатюра 33×29.
static func shape_icon(shape: int, tint: Color) -> Texture2D:
	var img := _bake_grove(tint) if shape == 0 else EchoHorizon.new().icon(shape, tint)
	return ImageTexture.create_from_image(img)


## Парящий кусочек земли, три дерева цвета лепестка и та самая звезда над макушкой.
static func _bake_grove(tint: Color) -> Image:
	var img: Image = Image.create_empty(73, 51, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var bark: Color = Color("#544063").lerp(tint, 0.18)
	var shade: Color = bark.lerp(tint, 0.48)
	var light: Color = tint.lerp(Color("#FFF3CA"), 0.60)
	var star: Color = Color("#FFF9DA")
	# Низ островка обломан ступеньками, по краям висят корешки.
	img.fill_rect(Rect2i(7, 35, 59, 3), bark)
	img.fill_rect(Rect2i(12, 38, 48, 3), bark)
	img.fill_rect(Rect2i(22, 41, 32, 3), bark)
	img.fill_rect(Rect2i(31, 44, 13, 3), bark)
	img.fill_rect(Rect2i(33, 47, 6, 2), bark)
	img.fill_rect(Rect2i(16, 40, 2, 5), shade)
	img.fill_rect(Rect2i(56, 40, 1, 3), shade)
	img.fill_rect(Rect2i(20, 38, 19, 3), shade)
	img.fill_rect(Rect2i(28, 41, 7, 3), shade)
	_dome(img, 36, 36, 31, 4, shade)
	img.fill_rect(Rect2i(5, 35, 62, 1), light)
	for tree: Vector3i in [Vector3i(16, 25, 6), Vector3i(56, 23, 7), Vector3i(36, 19, 10)]:
		var x: int = tree.x
		var y: int = tree.y
		var r: int = tree.z
		img.fill_rect(Rect2i(x - 1, y, 3, 35 - y), bark)
		img.fill_rect(Rect2i(x - 1, y, 1, 34 - y), light)
		_disc(img, x, y, r, shade)
		_disc(img, x - r * 3 / 4, y + 2, r * 2 / 3, tint)
		_disc(img, x + r * 3 / 4, y + 1, r * 2 / 3, shade)
		_disc(img, x, y - 2, r - 2, tint)
		_disc(img, x - r / 3, y - r / 2, r / 3, light)
		img.fill_rect(Rect2i(x + 2, y + 1, 2, 2), star)
		img.set_pixel(x - r, y + 2, star)
	_disc(img, 36, 5, 5, Color(tint, 0.25))
	_disc(img, 36, 5, 2, light)
	for at: Vector2i in [Vector2i(36, 5), Vector2i(11, 14), Vector2i(63, 11), Vector2i(49, 47)]:
		var k: int = 4 if at.x == 36 else 1
		img.fill_rect(Rect2i(at.x - k, at.y, 2 * k + 1, 1), star)
		img.fill_rect(Rect2i(at.x, at.y - k, 1, 2 * k + 1), star)
	return img


## Сдвиг камеры ниже героя (ViewZoom.portrait_focus) для холста canvas и зума z — в шейдер,
## когда он сменился: стоя горизонт фона держится у героя.
func sync_focus(canvas: Vector2, z: float) -> void:
	var f: float = ViewZoom.portrait_focus(canvas, z)
	if not is_equal_approx(f, _focus):
		_focus = f
		_mat.set_shader_parameter("focus", f)


## Где горизонт фона, px мира от верха экрана (шейдер считает так же): высота экрана в мире
## view_h, верх экрана в мире cam_y, уровень моря sea; focus — на сколько камера смотрит ниже
## героя (стоя). Горизонт отсчитывается от места героя на экране, а не от середины.
static func horizon_y(view_h: float, cam_y: float, sea: float, focus: float) -> float:
	var anchor: float = view_h * 0.5 - focus
	return floorf(anchor + (sea - (cam_y + anchor)) * PAR_HORIZON)


## Веса фаз суток по Game.daylight(): x — день, y — сумерки, z — ночь (сумма 1).
## Рассвет проходит те же сумерки в обратную сторону.
static func phase_weights(dl: float) -> Vector3:
	if dl >= 0.75:
		return Vector3(1.0, 0.0, 0.0)
	if dl >= 0.45:
		var f: float = smoothstep(0.45, 0.75, dl)
		return Vector3(f, 1.0 - f, 0.0)
	if dl >= 0.2:
		var g: float = smoothstep(0.2, 0.45, dl)
		return Vector3(0.0, g, 1.0 - g)
	return Vector3(0.0, 0.0, 1.0)


## Доля ночи по времени суток t (Game.time_of_day): 0 — закат (Balance.NIGHT_START), 1 —
## рассвет (NIGHT_END); днём — 0. По ней окна далёких домов Города гаснут и загораются.
static func night_progress(t: float) -> float:
	var span: float = fposmod(Balance.NIGHT_END - Balance.NIGHT_START, 1.0)
	var into: float = fposmod(t - Balance.NIGHT_START, 1.0)
	return clampf(into / span, 0.0, 1.0) if span > 0.0 and into < span else 0.0


## Амбиент мира (цвет CanvasModulate) по Game.daylight(); в Ёлочном лесу — с зеленцой и чуть
## темнее (AMB_FOREST).
static func ambient(dl: float) -> Color:
	var w: Vector3 = phase_weights(dl)
	var amb: Color = AMB_DAY * w.x + AMB_DUSK * w.y + AMB_NIGHT * w.z
	if World.biome == Biomes.FOREST:
		amb *= AMB_FOREST
	return amb


func _update_phase() -> void:
	var w: Vector3 = phase_weights(Game.daylight())
	# Солнце: восходит справа (из-за гиганта), садится слева у горизонта.
	var vs: Vector2 = _view.size / maxf(_zoom, 0.01)
	var p: float = clampf((Game.time_of_day - Balance.NIGHT_END) / (Balance.NIGHT_START - Balance.NIGHT_END), 0.0, 1.0)
	var sun: Vector2 = Vector2(floorf(vs.x * lerpf(0.70, 0.12, p)), floorf(vs.y * 0.5 - sin(p * PI) * vs.y * 0.42))
	var amb: Color = ambient(Game.daylight())
	var night: float = night_progress(Game.time_of_day)
	var key: PackedInt32Array = PackedInt32Array([int(w.x * 255.0), int(w.y * 255.0), int(w.z * 255.0),
			int(sun.x), int(sun.y), amb.to_rgba32(), int(night * 128.0)])
	if key == _key:
		return
	_key = key
	_mat.set_shader_parameter("night_t", night)
	_mat.set_shader_parameter("phase", w)
	_mat.set_shader_parameter("sun", sun)
	_mat.set_shader_parameter("sun_a", 1.0 - w.z)
	_mat.set_shader_parameter("amb", _v3(amb))
	for k in _pal[0].keys():
		_mat.set_shader_parameter(k, _v3(_pal[0][k] * w.x + _pal[1][k] * w.y + _pal[2][k] * w.z))


## Стена за прокопом: основа биома в тени, к его тени ещё темнее (style_concepts._backwall).
## Верхний слой — земля биома мира (снег — мёрзлая глина, грибной лес — сиреневая).
func _set_walls() -> void:
	if _mat == null:
		return
	var top: Array = {Biomes.SNOW: ["frost", "frost_d"], Biomes.MUSHROOM: ["myc", "myc_d"],
			Biomes.HELL: ["d_base", "d_dark"], Biomes.FOREST: ["f_base", "f_dark"],
			Biomes.BONES: ["b_base", "b_dark"]}.get(World.biome, ["s_base", "s_dark"])
	var bios: Array = [top, ["m_base", "m_dark"], ["d_base", "d_dark"]]
	for i in 3:
		_mat.set_shader_parameter("wall%d" % i, _v3(DB.pal(bios[i][0]).darkened(0.42)))
		_mat.set_shader_parameter("wall%dd" % i, _v3(DB.pal(bios[i][1]).darkened(0.6)))


## Цвета неба и силуэтов по фазам — формулы концепта (style_concepts.gd).
func _build_palettes() -> void:
	_pal.clear()
	if _mask_biome != World.biome:
		# Силуэты дальнего и среднего плана — свои у края (новые деревья, горы, грибы).
		_mask_biome = World.biome
		_mat.set_shader_parameter("far_mask", ImageTexture.create_from_image(_bake_far(_mask_biome)))
		_mat.set_shader_parameter("mid_mask", ImageTexture.create_from_image(_bake_mid(_mask_biome)))
	_pal_biome = World.biome
	var s_dark: Color = DB.pal("s_dark")
	var far: Color = FAR
	var far2: Color = FAR2
	var skies: Array = [SKY_DAY, SKY_DUSK, SKY_NIGHT]
	match _pal_biome:
		Biomes.SNOW:
			s_dark = DB.pal("frost_d")
			far = FAR_SNOW
			far2 = FAR2_SNOW
			skies = [SKY_DAY_SNOW, SKY_DUSK_SNOW, SKY_NIGHT_SNOW]
		Biomes.MUSHROOM:
			s_dark = DB.pal("myc_d")
			far = FAR_MUSH
			far2 = FAR2_MUSH
			skies = [SKY_DAY_MUSH, SKY_DUSK_MUSH, SKY_NIGHT_MUSH]
		Biomes.MOUNTAINS:
			far = FAR_MNT
			far2 = FAR2_MNT
			skies = [SKY_DAY_MNT, SKY_DUSK_MNT, SKY_NIGHT_MNT]
		Biomes.HELL:
			s_dark = DB.pal("d_dark")
			far = FAR_HELL
			far2 = FAR2_HELL
			skies = [SKY_DAY_HELL, SKY_DUSK_HELL, SKY_NIGHT_HELL]
		Biomes.CITY:
			far = FAR_CITY
			far2 = FAR2_CITY
			skies = [SKY_DAY_CITY, SKY_DUSK_CITY, SKY_NIGHT_CITY]
		Biomes.FOREST:
			s_dark = DB.pal("f_dark")
			far = FAR_FOREST
			far2 = FAR2_FOREST
			skies = [SKY_DAY_FOREST, SKY_DUSK_FOREST, SKY_NIGHT_FOREST]
		Biomes.BONES:
			s_dark = DB.pal("b_dark")
			far = FAR_BONES
			far2 = FAR2_BONES
			skies = [SKY_DAY_BONES, SKY_DUSK_BONES, SKY_NIGHT_BONES]
	# Свой мир сервера: небо и дали из файла.
	_pal_pack = WorldPack.text.hash()
	var own: Dictionary = WorldPack.sky()
	if not own.is_empty():
		skies = [own["day"], own["dusk"], own["night"]]
		far = own["far"][0]
		far2 = own["far"][1]
	_set_walls()
	for i in 3:
		var sk: Array = skies[i]
		var top: Color = sk[0]
		var hor: Color = sk[1]
		var f1: Color = far.lerp(hor, 0.45)
		var f2: Color = far2.lerp(hor, 0.2)
		var m1: Color = far2.lerp(s_dark, 0.35).lerp(hor, 0.25)
		var m2: Color = m1.lightened(0.08)
		if i == 1:
			f1 = far2.lerp(top, 0.5)
			f2 = top.darkened(0.2)
			m1 = top.darkened(0.3)
			m2 = m1.lightened(0.06)
		elif i == 2:
			f1 = hor.lightened(0.06)
			f2 = hor.darkened(0.25)
			m1 = hor.darkened(0.35)
			m2 = m1.lightened(0.05)
		_pal.append({"sky_top": top, "sky_hor": hor, "far1": f1, "far_alt": f2.lerp(f1, 0.4),
				"far2": f2, "mid1": m1, "mid2": m2})


## Край, под который запечены силуэты (новый мир — новые силуэты).
var _mask_biome: String = "-"


## Маска дальнего плана FAR_W×FAR_H (низ — основание): холмы и даль края —
## круглые кроны далёких деревьев (луг), крыши с трубами (Город), вершины (Снег, Горы),
## шляпки грибов (Грибной лес), скалы-столбы (Адский край). 40 — холмы, 80/120 — два тона.
func _bake_far(b: String = "") -> Image:
	var img: Image = Image.create_empty(FAR_W, FAR_H, false, Image.FORMAT_L8)
	img.fill(Color(0, 0, 0))
	var by: int = FAR_H
	for i in 14:
		var mx: int = int(_h(i, 1, 61) * FAR_W)
		var mh: int = 26 + int(_h(i, 2, 61) * 40)
		var sw: int = 6 + int(_h(i, 3, 61) * 6) * 2
		var cw: int = sw * 3 + int(_h(i, 4, 61) * 16)
		var v: Color = Color8(80, 80, 80) if i % 2 == 0 else Color8(120, 120, 120)
		for dx in [0, -FAR_W, FAR_W]:   # шов периода: края переносим на другую сторону
			var x0: int = mx + dx
			match b:
				Biomes.SNOW, Biomes.MOUNTAINS:
					# Вершина ступенями: каждая ступень уже и выше.
					var steps: int = 6
					for k in steps:
						var half: int = int(float(cw) * 0.5 * (1.0 - float(k) / float(steps)))
						img.fill_rect(Rect2i(x0 - half, by - mh * (k + 1) / steps - 4, half * 2, mh / steps + 4), v)
				Biomes.BONES:
					# Столовая гора: крутые бока ступеньками и плоская вершина.
					var mw: int = cw + 10
					for k in 4:
						var w4: int = mw - k * 6
						img.fill_rect(Rect2i(x0 - w4 / 2, by - mh + k * (mh / 4), w4, mh / 4 + 2), v)
				Biomes.FOREST:
					# Ельник вдали: три узкие ели подряд — острые макушки частоколом.
					for j in 3:
						var fx: int = x0 + (j - 1) * (sw + 4)
						var fh: int = mh + int(_h(i, 5 + j, 61) * 18.0)
						var fw: int = sw / 2 + 5
						for r in fh:
							var w2: int = maxi(1, int(float(fw) * float(r) / float(fh)))
							img.fill_rect(Rect2i(fx - w2, by - fh + r, w2 * 2, 1), v)
				Biomes.MUSHROOM:
					img.fill_rect(Rect2i(x0, by - mh, sw / 2 + 2, mh), v)
					_dome(img, x0 + sw / 4 + 1, by - mh, cw / 2, 10, v)
				Biomes.HELL when i % 5 == 2:
					# Далёкий вулкан: конус ступенями с плоской срезанной вершиной.
					var ch: int = mh + 14
					for r in range(0, ch, 2):
						var hw: int = 7 + int(pow(float(r) / float(ch), 1.3) * 40.0)
						img.fill_rect(Rect2i(x0 - hw, by - ch + r, hw * 2, 2), v)
				Biomes.HELL:
					img.fill_rect(Rect2i(x0, by - mh, sw, mh), v)
					img.fill_rect(Rect2i(x0 - 3, by - mh - 4, sw + 6, 4), v)
				Biomes.CITY:
					# Далёкий дом: коробка, двускатная крыша ступенями и труба сбоку.
					var hw: int = cw / 2 + 6
					var hh: int = mh * 2 / 3
					img.fill_rect(Rect2i(x0 - hw / 2, by - hh, hw, hh), v)
					for k in 5:
						var rw: int = hw + 4 - k * (hw + 4) / 5
						img.fill_rect(Rect2i(x0 - rw / 2, by - hh - (k + 1) * 3, rw, 3), v)
					img.fill_rect(Rect2i(x0 + hw / 4, by - hh - 20, 4, 12), v)
					_far_windows(img, x0 - hw / 2, by - hh, hw, hh, i, i % 2 == 0)
				_:
					# Далёкое дерево: короткий ствол и пышная круглая крона из кругов.
					var r0: int = 8 + cw / 6
					var cy0: int = by - mh / 3 - r0
					img.fill_rect(Rect2i(x0 - 1, cy0, 3, by - cy0), v)
					_disc(img, x0, cy0, r0, v)
					_disc(img, x0 - r0 * 2 / 3, cy0 + r0 / 3, r0 * 2 / 3, v)
					_disc(img, x0 + r0 * 2 / 3, cy0 + r0 / 4, r0 * 2 / 3, v)
	for x in range(0, FAR_W, 4):
		var hh: int = 6 + int((sin(TAU * float(x) / float(FAR_W) * 3.0) * 0.5 + 0.5) * 8.0 + _h(x / 4, 0, 62) * 4.0)
		img.fill_rect(Rect2i(x, by - hh, 4, hh), Color8(40, 40, 40))
	return img


## Окна далёкого дома Города (огни вдали, #1040): сетка окошек FAR_WIN по коробке дома —
## левый верхний угол (left, top), ширина w, высота h. Дом номер i, light — светлый тон стены
## (far1) или тёмный (far_alt). Окно — значение маски: FAR_OWL (ночник, горит до утра) или
## FAR_SLEEPY (гаснет к середине ночи) плюс FAR_ALT_ADD у дома тёмного тона; тёмное окно не
## рисуется вовсе. Днём шейдер красит окно в тон стены. Нижние ряды закрывают холмы.
func _far_windows(img: Image, left: int, top: int, w: int, h: int, i: int, light: bool) -> void:
	var base: int = 0 if light else FAR_ALT_ADD
	var col: int = 0
	var x: int = left + 3
	while x + FAR_WIN.x <= left + w - 2:
		var row: int = 0
		var y: int = top + 4
		while y + FAR_WIN.y <= top + h - 2:
			var r: float = _h(i * 37 + col, row, 91)
			if r >= FAR_DARK:
				var v: int = (FAR_OWL if r < FAR_DARK + FAR_OWLS else FAR_SLEEPY) + base
				img.fill_rect(Rect2i(Vector2i(x, y), FAR_WIN), Color8(v, v, v))
			y += FAR_WIN.y + 4
			row += 1
		x += FAR_WIN.x + 4
		col += 1


## Купол из прямоугольников: центр cx, низ y, полуширина half, высота h (h < 0 —
## купол вниз, низ кроны). Маски — только fill_rect.
static func _dome(img: Image, cx: int, y: int, half: int, h: int, v: Color) -> void:
	var rows: int = absi(h)
	if rows == 0 or half <= 0:
		return
	for k in rows:
		var f: float = float(k) / float(rows)
		var w: int = int(float(half) * sqrt(maxf(0.0, 1.0 - f * f)))
		var yy: int = y - k - 1 if h > 0 else y + k
		img.fill_rect(Rect2i(cx - w, yy, w * 2, 1), v)


## Круг из прямоугольников-строк (маски — только fill_rect).
static func _disc(img: Image, cx: int, cy: int, r: int, v: Color) -> void:
	if r <= 0:
		return
	for dy in range(-r, r + 1):
		var w: int = int(sqrt(float(r * r - dy * dy)))
		img.fill_rect(Rect2i(cx - w, cy + dy, w * 2 + 1, 1), v)


## Маска среднего плана MID_W×MID_H (низ — основание): 1 силуэт, 2 светлый бок,
## 3 огонёк (ночью светится). Новые деревья края: сакуры и яблони с круглыми кронами
## (луг, Город), ёлочки со снегом (Снег, Горы), гигантские грибы в пятнышках (Грибной
## лес, Адский край) — как растения мира, а не прежние свечники.
func _bake_mid(b: String = "") -> Image:
	var img: Image = Image.create_empty(MID_W, MID_H, false, Image.FORMAT_L8)
	img.fill(Color(0, 0, 0))
	var c1: Color = Color8(40, 40, 40)
	var c2: Color = Color8(80, 80, 80)
	var c3: Color = Color8(120, 120, 120)
	var by: int = MID_H
	for i in 6:
		var mx: int = 60 + i * 160 + int(_h(i, 1, 71) * 60.0)
		var mh: int = 64 + int(_h(i, 2, 71) * 40.0)
		match b:
			Biomes.SNOW, Biomes.MOUNTAINS:
				# Ёлочка: ствол и четыре яруса, светлый край — снег на лапах.
				img.fill_rect(Rect2i(mx - 3, by - 14, 6, 14), c1)
				for k in 4:
					var half: int = 34 - k * 7
					var ty: int = by - 14 - k * (mh / 5)
					for r in 14:
						var w: int = int(float(half) * float(r) / 14.0) + 2
						img.fill_rect(Rect2i(mx - w, ty - 14 + r, w * 2, 1), c1)
					img.fill_rect(Rect2i(mx - half / 2, ty - 15 + 7, half, 1), c2)
			Biomes.BONES:
				# Костяной край: торчат из земли рёбра древнего великана — дуги, светлый край слева.
				for rib in 4:
					var rx: int = mx - 36 + rib * 22
					var rh: int = mh - absi(rib - 1) * 10
					for r in rh:
						var t2: float = float(r) / float(rh)
						var bx: int = rx + int(sin(t2 * PI * 0.5) * 16.0)
						img.fill_rect(Rect2i(bx, by - r, 5, 1), c1)
						img.fill_rect(Rect2i(bx, by - r, 1, 1), c2)
			Biomes.FOREST:
				# Ели Ёлочного леса: по две на место, без снега; светлый край — лапы на свету слева.
				for j in 2:
					var ex: int = mx + (j * 2 - 1) * 34
					var eh: int = mh + 16 + int(_h(i, 4 + j, 71) * 30.0)
					img.fill_rect(Rect2i(ex - 2, by - 10, 4, 10), c1)
					var tiers: int = 5
					for k in tiers:
						var half: int = 26 - k * 4
						var ty: int = by - 10 - k * (eh / (tiers + 1))
						for r in 16:
							var w: int = int(float(half) * float(r) / 16.0) + 1
							img.fill_rect(Rect2i(ex - w, ty - 16 + r, w * 2, 1), c1)
						img.fill_rect(Rect2i(ex - half + 2, ty - 1, half / 2, 1), c2)
			Biomes.MUSHROOM, Biomes.HELL:
				# Гигантский гриб: толстая ножка, купол-шляпка, пятнышки светятся ночью.
				img.fill_rect(Rect2i(mx - 5, by - mh, 10, mh), c1)
				img.fill_rect(Rect2i(mx + 3, by - mh, 2, mh), c2)
				_dome(img, mx, by - mh + 4, 42, 30, c1)
				for k in 5:
					var sx: int = mx - 28 + k * 13
					var sy: int = by - mh - 6 - int(_h(i, k, 73) * 16.0)
					img.fill_rect(Rect2i(sx, sy, 3, 2), c3)
			_:
				# Сакура или яблоня: короткий ствол, пышная круглая крона из кругов
				# (как у растений мира), светлый бок слева сверху, огоньки-цветы.
				var r1: int = 22 + int(_h(i, 3, 71) * 8.0)
				var cy: int = by - mh + r1
				img.fill_rect(Rect2i(mx - 4, cy, 8, by - cy), c1)
				img.fill_rect(Rect2i(mx + 2, cy, 2, by - cy), c2)
				_disc(img, mx, cy, r1, c1)
				_disc(img, mx - r1 * 3 / 4, cy + r1 / 3, r1 * 3 / 4, c1)
				_disc(img, mx + r1 * 3 / 4, cy + r1 / 4, r1 * 3 / 4, c1)
				_disc(img, mx - r1 / 3, cy - r1 / 2, r1 * 2 / 3, c1)
				_disc(img, mx - r1 / 2, cy - r1 / 2, r1 / 3, c2)
				for k in 5:
					var fx: int = mx - r1 + int(_h(i, k, 74) * float(r1 * 2))
					var fy: int = cy - r1 / 2 + int(_h(i, k, 75) * float(r1))
					img.fill_rect(Rect2i(fx, fy, 2, 2), c3)
	return img


## Рельеф для стены: W×1, r — строка поверхности, g — начало средних пещер, b — глубины.
func _rebuild_relief() -> void:
	var w: int = World.W
	var img: Image = Image.create_empty(w, 1, false, Image.FORMAT_RGBA8)
	var surf: PackedInt32Array = World.surface
	for x in w:
		var top: int = surf[x] if surf.size() == w else World.SEA_LEVEL
		# Стена начинается под рельефом, а в воронке атомного взрыва — под её дном (World.sky_cut).
		# Границы биомов считаются от самого рельефа.
		img.set_pixel(x, 0, Color8(World.wall_top(x) if surf.size() == w else top, _biome_row(x, top, 1), _biome_row(x, top, 2)))
	_relief_image = img
	_cut_shown = World.sky_cut.keys()
	if _relief == null:
		_relief = ImageTexture.create_from_image(img)
		_mat.set_shader_parameter("relief", _relief)
	else:
		_relief.update(img)
	_mat.set_shader_parameter("world_w", w)


## Срез неба после взрыва (World.relief_changed): меняется только начало стены в столбцах
## среза. Полная пересборка считает границы биомов по всей ширине мира и стоила кадру
## детонации около 20 мс.
func _update_wall_tops() -> void:
	if _relief == null or _relief_image == null or _relief_image.get_width() != World.W:
		_rebuild_relief()
		return
	var columns: Array = World.sky_cut.keys()
	for x: int in columns + _cut_shown.filter(func(c: int) -> bool: return not World.sky_cut.has(c)):
		var was: Color = _relief_image.get_pixel(x, 0)
		_relief_image.set_pixel(x, 0, Color8(World.wall_top(x), was.g8, was.b8))
	_cut_shown = columns
	_relief.update(_relief_image)


## Первая строка колонки x, где биом не меньше bio (двоичный поиск по World.biome_at).
func _biome_row(x: int, top: int, bio: int) -> int:
	var lo: int = top
	var hi: int = World.H
	while lo < hi:
		var mid: int = (lo + hi) >> 1
		if World.biome_at(x, mid) >= bio:
			hi = mid
		else:
			lo = mid + 1
	return mini(lo, 255)


static func _v3(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


static func _h(x: int, y: int, s: int) -> float:
	var n: int = (x * 374761393 + y * 668265263 + s * 982451653 + 1013904223) & 0xFFFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
	n = n ^ (n >> 16)
	return float(n & 0xFFFF) / 65535.0
