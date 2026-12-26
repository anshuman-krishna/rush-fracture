shader_type spatial;
uniform vec3 base_color : source_color = vec3(0.09, 0.1, 0.09);
uniform vec3 line_color : source_color = vec3(0.45, 0.9, 0.3);
uniform float line_energy = 0.8;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec2 p = wp.xz;
	vec2 warped = p + vec2(noise(p * 0.12), noise(p * 0.12 + 7.3)) * 2.4;
	vec2 cell = abs(fract(warped / 4.0 - 0.5) - 0.5) * 4.0;
	float grid = 1.0 - smoothstep(0.02, 0.06, min(cell.x, cell.y));
	float r = length(p);
	float ring = 1.0 - smoothstep(0.03, 0.09, abs(fract(r / 10.0 - 0.5) - 0.5) * 10.0);
	float mottle = noise(p * 0.5) * 0.55 + noise(p * 2.1) * 0.25;
	float pulse = 0.75 + 0.25 * sin(TIME * 1.1 - r * 0.22);
	ALBEDO = base_color * (0.65 + mottle * 0.7);
	ROUGHNESS = 0.85 - grid * 0.35;
	METALLIC = 0.08;
	EMISSION = line_color * (grid * 0.3 + ring * 0.5) * line_energy * pulse;
}
