shader_type canvas_item;
render_mode unshaded;

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear_mipmap;
instance uniform vec2 panel_size = vec2(64.0, 24.0);
instance uniform float ui_scale = 1.0;

void fragment() {
	vec2 p = (UV - 0.5) * panel_size;
	float radius = min(19.0 * ui_scale, min(panel_size.x, panel_size.y) * 0.5);
	vec2 q = abs(p) - panel_size * 0.5 + radius;
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	vec2 normal = sign(p) * (max(q, vec2(0.0)) + step(q.yx, q.xy) * 0.001);
	normal /= max(length(normal), 0.001);
	float rim = smoothstep(-15.0 * ui_scale, 0.0, d);
	vec2 offset = normal * SCREEN_PIXEL_SIZE * ui_scale;
	vec2 bent_uv = SCREEN_UV - offset * (18.0 * rim * rim);
	float blur = mix(2.4, 0.2, rim);
	vec2 pixel_step = SCREEN_PIXEL_SIZE * (4.0 * ui_scale);
	vec2 pixel_uv = (floor(bent_uv / pixel_step) + 0.5) * pixel_step;
	vec3 backdrop = textureLod(scene, bent_uv, blur).rgb;
	vec3 pixel_blur = textureLod(scene, pixel_uv, blur).rgb;
	backdrop = mix(backdrop, pixel_blur, 0.4 * (1.0 - rim));
	vec3 glass = mix(backdrop, vec3(0.09, 0.16, 0.13), mix(0.39, 0.31, rim));
	vec3 reflected_light = textureLod(scene, SCREEN_UV + offset * 8.0, 2.0).rgb;
	float angle = dot(normal, vec2(-0.45, -0.89));
	float edge = smoothstep(-2.2 * ui_scale, -0.4, d);
	glass += reflected_light * rim * 0.07;
	glass += vec3(0.68, 0.82, 0.75) * edge * (0.10 + 0.26 * max(angle, -angle * 0.45));
	COLOR = vec4(glass, 1.0 - smoothstep(-1.0, 0.0, d));
}
