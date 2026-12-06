shader_type canvas_item;
render_mode blend_premul_alpha;
// Shows a transparent SubViewport picture (premultiplied) and still obeys modulate / fade.
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 t = texture(TEXTURE, UV);
	COLOR = vec4(t.rgb * tint.rgb * tint.a, t.a * tint.a);
}
