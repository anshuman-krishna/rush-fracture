shader_type spatial;
uniform vec3 base_color : source_color = vec3(0.1, 0.12, 0.1);
uniform vec3 glow_color : source_color = vec3(0.6, 1.0, 0.36);
uniform float wall_height = 9.0;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float h = clamp(wp.y / wall_height, 0.0, 1.0);
	float along = wp.x * 0.7 + wp.z * 0.7;
	float rib = smoothstep(0.38, 0.5, abs(fract(along / 2.6) - 0.5));
	float base_glow = pow(1.0 - h, 4.0);
	float crown = smoothstep(0.94, 1.0, h);
	float pulse = 0.8 + 0.2 * sin(TIME * 0.9 + along * 0.3);
	ALBEDO = base_color * (0.5 + 0.5 * (1.0 - rib));
	ROUGHNESS = 0.75;
	EMISSION = glow_color * (base_glow * 0.12 + crown * 0.55 + rib * (1.0 - h) * 0.05) * pulse;
}
