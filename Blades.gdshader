shader_type spatial;
#ifdef LIMAKH_BODY
render_mode cull_disabled, depth_draw_always, diffuse_lambert, specular_disabled;
uniform sampler2D garden_behind : hint_screen_texture, filter_linear_mipmap, repeat_disable;
#else
render_mode cull_disabled, diffuse_lambert, specular_disabled;
#endif

// =============================================================================
//  ЗЕЛЕНЬ НА ДОЩЕЧКАХ.
//
//  Кочка набрана из плоских картинок, поставленных под разными углами. Готовый
//  материал для такого не годится по двум причинам, и обе видны на кадрах.
//
//  1) ИЗНАНКА ТЕМНЕЛА. Дощечка видна с обеих сторон, а встроенный материал
//     переворачивает нормаль у обратной стороны — и половина квадратов в пучке
//     оказывалась освещена снизу, то есть почти чёрной. Здесь нормаль задаётся
//     прямо и от стороны не зависит: у листа нет изнанки.
//
//  2) СВЕТ БЫЛ ЖЁСТКИМ. Зелень просвечивает: на солнце светится, в тени не
//     проваливается в черноту. Свет заворачиваем за край (`wrap`) — граница
//     света и тени размывается, как на рисованных задниках.
//
//  Нормаль всем дощечкам пучка даём ОДНУ — от земли под ним. Своя у стоячей
//  дощечки смотрит вбок, и кочка на солнечном склоне выходила бы тёмной.
//
//  РЕЛЬЕФ ТЕЛА. Купол кочки гладкий, а холмики на нём НАРИСОВАНЫ светом и тенью
//  — оттого они одинаковы со всех сторон и при любом солнце, и вблизи тело
//  читается наклейкой, натянутой на купол. Карта нормалей делает нарисованное
//  настоящим: свет ложится по холмикам сам, макушка ловит солнце, стык уходит в
//  тень, и при повороте камеры рисунок отзывается. Треугольников на это не
//  уходит ни одного.
//
//  РАМУ ПОПЕРЁК ПОВЕРХНОСТИ СЧИТАЕМ НА МЕСТЕ, из производных положения и
//  разметки, а не берём с меша. У меша её нет, и добывалась бы она пересчётом
//  при каждой пересборке — а кочка пересобирается на каждой из девяти ступеней
//  роста, кочек сотни. Здесь же это несколько действий на точку кадра.
// =============================================================================

uniform sampler2D blades : source_color, filter_nearest, repeat_disable;
// Карту читаем БЕЗ `source_color`: в ней наклон поверхности (RG) и просвет (B),
// и перевод из гаммы в линейное их бы перекосил. Ближней точкой, как и цвет: у
// пиксельного мха рельеф обязан ложиться теми же квадратами, что и зелень, —
// иначе свет размазывает то, что цвет держит острым.
uniform sampler2D bumps : filter_nearest, repeat_disable;
uniform sampler2D sedum_skin : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D coral_skin : filter_linear_mipmap, repeat_enable;
uniform sampler2D coral_bud_skin : filter_linear_mipmap, repeat_enable;
instance uniform float coral_module = 0.0;
instance uniform float coral_opening = 0.0;
instance uniform float coral_age = 0.0;
instance uniform vec4 coral_status = vec4(0.0);
instance uniform float coral_plant = 0.0;
uniform int coral_flash_count = 0;
uniform vec2 coral_flashes[64];
uniform float bump : hint_range(0.0, 2.0) = 1.0;
uniform float cutoff = 0.5;
// Клетка образца на листе. Тело носит её С ЗАВОРОТОМ: разметка приходит в долях
// образца и за клетку выходит, а завернуть её надо ЗДЕСЬ, на точке кадра.
// Заворачивать по вершинам нельзя — их у кочки полсотни, и на переходе через
// край картинку прогоняло бы задом наперёд через весь треугольник.
uniform vec2 body_cell = vec2(0.2, 0.111111);
uniform float bark_u = -1.0;
uniform float poppy_petal_u = 1.0;
uniform float poppy_petal_end_u = 1.0;
uniform vec3 poppy_bud_tone = vec3(1.0);
uniform float wrap : hint_range(0.0, 1.0) = 0.55;
// Чем зелень отзывается на свет сзади — просвет листа.
uniform vec3 glow : source_color = vec3(0.20, 0.30, 0.13);
// Тень у зелени не серая, а холодная и зеленоватая.
uniform vec3 shade_tint : source_color = vec3(0.42, 0.52, 0.44);
// Просвет, тень и мокрость ведёт погода (`Weather.gd`); числа выше — пасмурные,
// прежние. Мокрая зелень темнее: вода на листе гасит рассеяние.
uniform float wet = 0.0;
uniform float thin_sky = 0.09;
uniform vec3 thin_sky_tint : source_color = vec3(1.0);

// ДОГОН РОСТА. Меш сада собирается редко — несколько раз за жизнь растения, — и
// собирается на тот размер, какой у растения В МИГ СБОРКИ. Дальше его ведёт
// шейдер, каждым кадром и без единого действия процессора:
//
//   • ВПЕРЁД — растение растёт своим темпом и после сборки (`CUSTOM0.w`, доля
//     собранного размера в секунду) до потолка (`CUSTOM1.w`): стоять и ждать
//     следующей пересборки ему незачем, рост известен наперёд;
//   • ДОВОДКА — было на экране меньше собранного, и недостача (`CUSTOM1.y`)
//     убывает за отмеренный срок (`CUSTOM1.z` — единица на срок);
//   • НЕ МЕНЬШЕ ВИДИМОГО — было крупнее (недостача ниже нуля), и оно стоит, пока
//     рост не догонит.
//
// РАСТЁТ ОНО ВОКРУГ СВОЕЙ СЕРЕДИНЫ (`CUSTOM0.xyz`), и все числа общие на растение
// целиком: кладутся по одному разу на растение, а не на точку (см. `_morph_put`).
//
// ЧАСОВ ДВОЕ (её слово 14.09.2026: «время поломано»). Рост идёт по часам МИРА
// (`world_now`): «стоп» их держит, 2× гонит вдвое. Подаренное рукой — по
// НАСТОЯЩИМ (`grow_now`): кисть роста работает при стоящем времени. Чьи часы,
// сказано в `CUSTOM1.w`: к потолку прибавлено два, если часы мира; `CUSTOM1.x` —
// миг сборки по этим часам.
//
// Нули во всех восьми числах — «не двигать»: растение стоит, как собрано.
uniform float grow_now = 0.0;
uniform float world_now = 0.0;
// КАДРУ — САД КАК ЕСТЬ: снимок (`settle_show`) показывает собранное, без доводки.
uniform bool grow_settle = false;

// СОСТОЯНИЕ ПО УСЛОВИЯМ (её решения 02.10.2026). `CUSTOM2` — ступень была, ступень
// стала (−4 — умершее), миг смены по часам мира и как сминать умершее: 0 — никак
// (лоза: её колено держит соседей), 1 — мельчает к середине (кочка: так она
// остаётся на склоне), 2 — ещё и оседает с наклоном (куст мака, он стоит на
// ровном). Сроки кладёт код.
uniform float state_ease = 3.0;
uniform float dying_secs = 15.0;
uniform float dry_secs = 4.0;
uniform float dead_shrink = 0.25;
uniform float dead_sag = 0.45;
uniform float dead_lean = 0.35;
uniform vec3 wax_tint = vec3(1.30, 1.45, 1.50);
uniform vec3 wax_lift = vec3(0.035, 0.05, 0.06);

varying vec3 v_nrm;
varying vec3 v_state;
varying float v_wax;
varying float transmission;
varying float thin_surface;
varying float bark_surface;
varying float poppy_petal;
varying float coral_petal_light;
varying float coral_sheen;
varying flat int v_poppy_bud;
varying flat int v_coral_surface;
varying flat int v_sedum_stem;
varying flat float v_coral_visible;
varying flat float v_coral_age;
varying flat vec2 v_coral_glow;

void vertex() {
	v_poppy_bud = UV2.x >= 0.0 && UV2.y == -0.25 ? 1 : 0;
	v_coral_surface = 0;
	if (UV2.x >= 0.0) {
		if (UV2.y == -0.5) {
			v_coral_surface = 1;
		} else if (UV2.y == -0.375) {
			v_coral_surface = 2;
		}
	} else if (UV2.x == -1.0 && UV2.y == -2.0) {
		v_coral_surface = 3;
	}
	v_sedum_stem = UV2.x >= 0.0 && UV2.y < -0.5 ? 1 : 0;
	v_coral_visible = 1.0;
	v_coral_age = 0.0;
	v_coral_glow = vec2(0.0);
	if (coral_flash_count > 0 && (v_coral_surface == 1 || coral_module > 0.0)) {
		float plant = v_coral_surface == 1 ? UV2.x : coral_plant;
		for (int i = 0; i < coral_flash_count; i++) {
			if (coral_flashes[i].x == plant) {
				float opening = coral_flashes[i].y;
				v_coral_glow.y = smoothstep(0.0, 0.05, opening)
					* (1.0 - smoothstep(0.05, 0.48, opening));
				break;
			}
		}
	}
	if (coral_module > 0.0) {
		vec3 shape;
		if (coral_module < 1.5) {
			shape = vec3(1.0 - smoothstep(0.11, 0.40, coral_opening));
		} else if (coral_module < 2.5) {
			float split = smoothstep(0.08, 0.38, coral_opening);
			float keep = smoothstep(0.08, 0.19, coral_opening) * (1.0 - smoothstep(0.43, 0.67, coral_opening));
			shape = vec3(mix(0.45, 1.22, split), mix(1.14, 0.72, split), mix(0.45, 1.22, split)) * keep;
		} else {
			float bloom = smoothstep(0.12, 1.0, coral_opening);
			shape = vec3(bloom, sqrt(bloom), bloom);
			v_coral_age = clamp(coral_age + (1.0 - INSTANCE_CUSTOM.r) * 0.24, 0.0, 1.0);
			v_coral_glow.x = 1.0 + 0.12 * sin(grow_now * 1.309 + INSTANCE_CUSTOM.r * 2.4);
		}
		v_coral_visible = step(0.001, shape.x);
		VERTEX *= shape;
		NORMAL = normalize(NORMAL / max(shape, vec3(0.001)));
	} else if (CUSTOM1.z < 0.0) {
		float age = max(grow_now - CUSTOM1.x, 0.0) * -CUSTOM1.z;
		float left = grow_settle ? 0.0 : 1.0 - smoothstep(0.0, 1.0, age);
		VERTEX = mix(CUSTOM0.xyz, VERTEX, left);
	} else if (!grow_settle) {
		float on_world = step(1.5, CUSTOM1.w);
		float cap = 1.0 + CUSTOM1.w - 2.0 * on_world;
		float since = max(mix(grow_now, world_now, on_world) - CUSTOM1.x, 0.0);
		float ahead = min(1.0 + CUSTOM0.w * since, cap);
		float owe = max(CUSTOM1.y, 0.0) * max(1.0 - since * CUSTOM1.z, 0.0);
		float grown = max(1.0 - CUSTOM1.y, ahead - owe);
		VERTEX = CUSTOM0.xyz + (VERTEX - CUSTOM0.xyz) * grown;
	}
	v_state = vec3(0.0);
	vec4 state = coral_module > 0.0 ? coral_status : CUSTOM2;
	v_wax = state.w > 0.0 ? max((state.w - floor(state.w + 0.001)) * 2.0, 0.0) : 0.0;
	if (state.x != 0.0 || state.y != 0.0) {
		float age = max(world_now - state.z, 0.0);
		float ease = grow_settle ? 1.0 : smoothstep(0.0, 1.0, age / state_ease);
		float lv = mix(clamp(state.x, -3.0, 3.0), clamp(state.y, -3.0, 3.0), ease);
		float dying = 0.0;
		float dry = 0.0;
		if (state.y < -3.5) {
			dying = 1.0;
			dry = grow_settle ? 1.0 : clamp(age / dry_secs, 0.0, 1.0);
		} else if (state.y < -2.5) {
			dying = clamp(age / dying_secs, 0.0, 1.0);
		}
		v_state = vec3(lv, dying, dry);
		if (coral_module > 0.0) {
			VERTEX *= 1.0 - dead_shrink * dry;
		} else if (CUSTOM2.w > 0.5 && dry > 0.0) {
			vec3 c = CUSTOM0.xyz;
			vec3 off = (VERTEX - c) * (1.0 - dead_shrink * dry);
			if (CUSTOM2.w > 1.5) {
				float h = max(off.y, 0.0);
				off.y -= dead_sag * dry * h;
				vec2 way = vec2(sin(dot(c.xz, vec2(12.9898, 78.233))),
					cos(dot(c.xz, vec2(39.3468, 11.135))));
				off.xz += normalize(way + vec2(0.0001)) * (h * h * dead_lean * dry);
			}
			VERTEX = c + off;
		}
	}
	v_nrm = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Угнетение — в оранжево-красное, стимуляция — в сочный зелёный; трогаем только
// зелёную ткань, иначе алый мак и белая метёлка перекрасились бы вместе с листвой.
// Засыхание — всему растению.
vec3 state_paint(vec3 paint, vec3 st) {
	float luma = dot(paint, vec3(0.299, 0.587, 0.114));
	float green = clamp((paint.g - max(paint.r, paint.b)) / max(paint.g, 0.0001) * 2.5,
		0.0, 1.0);
	if (st.x < 0.0) {
		float sev = clamp(-st.x / 3.0, 0.0, 1.0);
		vec3 hue = mix(vec3(1.75, 0.95, 0.32), vec3(2.3, 0.48, 0.24), sev);
		paint = mix(paint, luma * hue, 0.85 * sev * green);
	} else if (st.x > 0.0) {
		float lush = clamp(st.x / 3.0, 0.0, 1.0) * 0.6;
		paint = mix(paint, paint * vec3(0.78, 1.28, 0.7), lush * green);
	}
	paint *= 1.0 - 0.25 * st.y;
	vec3 straw = vec3(luma * 0.85 + 0.05) * vec3(1.0, 0.82, 0.55);
	return mix(paint, straw, st.z);
}

// ЦВЕТ ВЕРШИН И ВЕБ-СБОРКА. Цвет кладётся в меш переведённым в линейное
// пространство (`srgb_to_linear` на стороне кода) — настольному рендереру так
// и надо, он на выводе кодирует обратно. Рендерер веб-сборки (Compatibility)
// обратно НЕ кодирует, и тёмный цвет уходил на экран «в квадрате»: кора лозы
// и коробочки мха были чёрными. `OUTPUT_IS_SRGB` отличает его честно, а эта
// функция возвращает цвету исходную гамму.
vec3 vertex_tint(vec3 c) {
	if (OUTPUT_IS_SRGB) {
		return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055,
			step(vec3(0.0031308), c));
	}
	return c;
}

void fragment() {
	if (v_coral_visible < 0.5) {
		discard;
	}
	// Отрицательная вторая разметка — знак, что заворачивать нечего: ворсинка
	// берёт вырезанную фигурку целиком, а не повторяющийся образец, как тело.
	bool poppy_bud = v_poppy_bud == 1;
	bool sedum_hair = UV2.x < -2.5;
	bool sedum_stem = v_sedum_stem == 1;
	bool coral_body = v_coral_surface == 1;
	bool coral_bud = v_coral_surface == 2;
	bool coral_petal = v_coral_surface == 3;
	coral_petal_light = coral_petal ? 1.0 : 0.0;
	coral_sheen = 0.0;
	vec2 uv = UV;
	if (UV2.x >= 0.0) {
		uv = vec2(coral_body ? bark_u : UV2.x, max(UV2.y, 0.0)) + fract(UV) * body_cell;
	}
	vec4 c = texture(blades, uv);
	vec2 coral_normal = vec2(0.5);
	float veins = 0.0;
	if (coral_petal) {
		float u = UV.x;
		float t = UV.y;
		float phase = u + 0.012 * sin(17.0 * u + 3.0 * t) + 0.009 * sin(9.0 * u - 2.0 * t);
		float rib = sin(phase * 69.0 + 1.9 * sin(19.0 * u + t)) + 0.46 * sin(phase * 177.0 + 1.3);
		rib += 0.42 * sin(phase * 115.0 + 1.5 * t) + 0.26 * cos(phase * 233.0 - t);
		float detail = 1.0 - smoothstep(0.008, 0.048, fwidth(u));
		float grain = 1.0 + 0.103 * rib * detail * smoothstep(0.18, 0.62, t);
		grain *= 0.94 + 0.14 * sin(phase * 17.0 - t * 2.5) + 0.16 * smoothstep(0.68, 0.98, t);
		float spot = length(vec2((u - 0.5) * 3.25, (t - 0.19) * 4.65));
		float edge = smoothstep(0.62, 1.08, spot + 0.036 * rib * detail);
		vec3 blue = mix(vec3(0.15, 0.22, 0.43), vec3(1.0), smoothstep(0.08, 0.81, t));
		c = vec4(mix(vec3(0.88, 0.035, 0.115), blue, edge) * grain, 1.0);
	} else if (poppy_bud) {
		c = vec4(vertex_tint(poppy_bud_tone), 1.0);
	} else if (sedum_stem) {
		c = texture(sedum_skin, vec2(UV2.x, (-UV2.y - 1.0) * 2.8));
	} else if (coral_body) {
		vec4 relief_map = texture(coral_skin, UV, -0.15);
		veins = relief_map.a;
		coral_normal = mix(vec2(0.5), relief_map.gb, 0.60);
		float skin = relief_map.r;
		c = vec4(vec3(0.60 + 0.78 * skin), 1.0);
		coral_sheen = 0.17 + 0.63 * smoothstep(0.28, 0.78, skin);
	} else if (coral_bud) {
		c = vec4(texture(coral_bud_skin, UV).rgb, 1.0);
	} else if (sedum_hair) {
		c = vec4(1.0);
	}
	if (c.a < cutoff) {
		discard;
	}
	vec3 surface_data = texture(bumps, uv).rgb;
	if (coral_body) {
		surface_data = vec3(coral_normal, 0.0);
	} else if (coral_bud) {
		surface_data = vec3(0.5, 0.5, 0.0);
	}
	float thin = poppy_bud ? 1.0 : surface_data.b;
	thin = sedum_stem ? 0.72 : (sedum_hair ? 0.4 : thin);
	thin = coral_petal ? 0.82 : thin;
	float pigment = max(c.r, max(c.g, c.b));
	float clarity = mix(0.55, 1.0, pigment);
	float bark = coral_body ? 1.0 : 1.0 - step(body_cell.x * 0.5, abs(UV2.x - bark_u));
	bark *= poppy_bud || sedum_stem ? 0.0 : 1.0;
	if (IN_SHADOW_PASS && (bark > 0.5 || (thin > 0.0 && thin < 0.70))) {
		discard;
	}
	vec3 paint = c.rgb * vertex_tint(COLOR.rgb);
	if (coral_petal && coral_module > 0.0) {
		paint *= mix(vec3(1.0), vec3(0.86, 0.94, 1.0), v_coral_age);
	}
	if (v_wax > 0.0) {
		float wax_luma = dot(paint, vec3(0.299, 0.587, 0.114));
		float wax_green = clamp((paint.g - max(paint.r, paint.b))
			/ max(paint.g, 0.0001) * 2.5, 0.0, 1.0);
		paint = mix(paint, wax_lift + wax_luma * wax_tint, v_wax * wax_green);
	}
	if (v_state.x != 0.0 || v_state.y > 0.0 || v_state.z > 0.0) {
		paint = state_paint(paint, v_state);
	}
	if (wet > 0.0) {
		paint *= 1.0 - 0.18 * wet;
	}
	poppy_petal = (poppy_bud || coral_petal) ? 1.0 : (sedum_stem || sedum_hair ? 0.0
		: step(poppy_petal_u, uv.x) * (1.0 - step(poppy_petal_end_u, uv.x)));
	bark_surface = bark;
	paint /= 1.0 + 0.24 * thin * max(paint.r, max(paint.g, paint.b));
	paint = mix(paint, vec3(dot(paint, vec3(0.2126, 0.7152, 0.0722))), 0.10 * poppy_petal);
	ALBEDO = paint;
	thin_surface = thin;
	transmission = poppy_bud ? 0.0 : thin * clarity * (1.0 - 0.6 * v_state.z);
	vec3 n = normalize(v_nrm);       // одна и та же с обеих сторон
	if (bump > 0.0 && UV2.x >= 0.0 && !poppy_bud && !sedum_stem) {
		// Рама поперёк поверхности: куда по ней идёт «вправо» и «вниз» по
		// разметке. `VERTEX` в этом месте — положение точки у глаза, и рама
		// выходит в тех же осях, в каких лежит нормаль.
		vec3 dpx = dFdx(VERTEX);
		vec3 dpy = dFdy(VERTEX);
		vec2 dux = dFdx(UV);
		vec2 duy = dFdy(UV);
		vec3 perp_x = cross(dpy, n);
		vec3 perp_y = cross(n, dpx);
		vec3 axis_u = perp_x * dux.x + perp_y * duy.x;
		vec3 axis_v = perp_x * dux.y + perp_y * duy.y;
		// Обе оси меряем одной меркой — по длинной. Разной кочку косит там, где
		// разметка растянута: у обода она вдвое гуще, чем на макушке.
		float even = inversesqrt(max(max(dot(axis_u, axis_u),
			dot(axis_v, axis_v)), 1e-12));
		// Раму строим по НЕЗАВЁРНУТОЙ разметке: у неё нет разрыва на краю
		// клетки, а направление и мерка у обеих одни и те же.
		vec2 relief = surface_data.rg * 2.0 - 1.0;
		if (coral_body) {
			relief *= sign(dot(cross(dpx, dpy), n));
		}
		// Наклоняем нормаль, а не собираем её заново: у пологого рельефа третья
		// доля почти единица, и сложение даёт то же самое, но не рушится там,
		// где производные вырождаются.
		n = normalize(n + (axis_u * relief.x + axis_v * relief.y) * (even * bump));
	}
	NORMAL = n;
	vec3 sky_up = vec3(INV_VIEW_MATRIX[0].y, INV_VIEW_MATRIX[1].y, INV_VIEW_MATRIX[2].y);
	float sky_facing = 0.65 + 0.35 * abs(dot(n, sky_up));
	float sky_weight = thin_surface * sky_facing + bark_surface * (2.0 + 0.5 * dot(n, sky_up));
	EMISSION = paint * thin_sky_tint * (thin_sky * sky_weight);
	if (coral_body) {
		float rim = pow(1.0 - clamp(abs(dot(n, VIEW)), 0.0, 1.0), 2.0);
		float tip = smoothstep(0.85, 1.0, COLOR.a);
		float living = 1.0 - v_state.z;
		vec3 haze = vec3(0.95, 0.48, 0.30);
		EMISSION = (paint * 0.10 + haze * (0.035 + rim * 0.18)) * (0.5 * tip * living * c.r);
#ifdef LIMAKH_BODY
		vec3 radial = normalize(v_nrm);
		vec3 across = dFdx(VERTEX) * dFdy(UV.y) - dFdy(VERTEX) * dFdx(UV.y);
		across -= radial * dot(across, radial);
		across *= inversesqrt(max(dot(across, across), 1e-20));
		float face = abs(dot(radial, VIEW));
		float side = dot(across, VIEW);
		float chord = face * inversesqrt(max(0.16, face * face + side * side));
		float core = chord * chord * chord;
		float twig = smoothstep(0.48, 1.0, COLOR.a);
		float mist = core * 0.66 * (1.0 - 0.54 * twig) * living;
		float clear = (0.26 + 0.21 * smoothstep(0.0, 0.37, COLOR.a)) * (1.0 - 0.60 * twig);
		clear *= (1.0 - 0.22 * rim) * (1.0 - mist) * living;
		vec3 behind = textureLod(garden_behind, SCREEN_UV, 2.1 + 3.4 * core).rgb;
		vec3 fog_color = vec3(0.57, 0.64, 0.67);
		ALBEDO = mix(ALBEDO, fog_color * (0.65 + c.r * 0.35), mist);
		ALBEDO = mix(ALBEDO, vec3(0.68, 0.046, 0.028), veins * living * 0.84);
		ALBEDO *= 1.0 - clear;
		EMISSION += behind * clear;
#endif
		transmission = (0.10 + 0.22 * rim) * living;
	}
	if (coral_petal) {
		EMISSION += paint * (vec3(0.09, 0.12, 0.16) + vec3(0.055, 0.12, 0.19) * v_coral_glow.x) * (1.0 - v_state.z);
	}
	if (v_coral_glow.y > 0.0) {
		float flash = v_coral_glow.y * (1.0 - v_state.z);
		ALBEDO = mix(paint, vec3(0.26, 0.44, 0.64), flash * 0.30);
		EMISSION += mix(vec3(0.11, 0.23, 0.38), paint, 0.20) * flash;
	}
	ROUGHNESS = 1.0;
}

void light() {
	float d = dot(normalize(NORMAL), normalize(LIGHT));
	// Обёрнутый свет: ноль не там, где луч скользит по поверхности, а заметно
	// дальше. Оттого нет резкой линии терминатора.
	float lit = clamp((d + wrap) / (1.0 + wrap), 0.0, 1.0);
	float sheet_light = 0.34 + 0.42 * d * d;
	lit = mix(lit, sheet_light, thin_surface);
	float back = max(-dot(VIEW, LIGHT), 0.0);
	float through = transmission * back * back * (0.25 + 0.75 * abs(d));
	float tint_weight = mix(lit, 1.0, 0.65 * thin_surface + 0.40 * bark_surface);
	vec3 tone = mix(ALBEDO * shade_tint, ALBEDO, tint_weight);
	float peak_light = max(LIGHT_COLOR.r, max(LIGHT_COLOR.g, LIGHT_COLOR.b));
	float petal_response = 1.0 / (1.0 + 0.42 * poppy_petal * peak_light);
	vec3 transmitted_color = ALBEDO * glow * vec3(1.16, 1.03, 0.70)
		+ max(ALBEDO.r, ALBEDO.g) * vec3(0.09, 0.035, 0.0);
	transmitted_color = mix(transmitted_color, ALBEDO * vec3(0.23, 0.65, 0.93), coral_petal_light);
	if (coral_sheen > 0.0) {
		transmitted_color = mix(ALBEDO, sqrt(max(ALBEDO, vec3(0.0))), 0.42);
	}
	through *= 1.0 + 0.72 * coral_petal_light;
	float sheen = 0.0;
	if (coral_sheen > 0.0) {
		vec3 half_way = normalize(LIGHT + VIEW + vec3(0.00001));
		sheen = pow(max(dot(normalize(NORMAL), half_way), 0.0), 19.0)
			* smoothstep(0.0, 0.35, d) * coral_sheen * 0.28;
	}
	float shade = ATTENUATION;
#ifdef LIMAKH_BODY
	if (LIGHT_IS_DIRECTIONAL && coral_sheen > 0.0) {
		shade = mix(shade, 1.0, 0.65 * (1.0 - v_state.z));
	}
#endif
	DIFFUSE_LIGHT += (tone * lit + transmitted_color * through + sheen * vec3(1.0, 0.69, 0.55))
		* LIGHT_COLOR * (shade * petal_response);
}
