shader_type canvas_item;
// Two colours of the boss palette stand for his field. Swap them, and fade to white when he is hit.
uniform vec3 key_dark;
uniform vec3 key_light;
uniform vec3 pole_dark;
uniform vec3 pole_light;
uniform float flash = 0.0;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (distance(c.rgb, key_dark) < 0.02) c.rgb = pole_dark;
	else if (distance(c.rgb, key_light) < 0.02) c.rgb = pole_light;
	c.rgb = mix(c.rgb, vec3(1.0), flash);
	COLOR = c;
}
