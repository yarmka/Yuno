shader_type canvas_item;
#include "res://world/shader_guard.gdshaderinc"
// Death look used by DeathScreen.gd. amount: 0 = normal screen, 1 = grey + dark + vignette.
// ONE plain texture read (no mipmapped blur): the old mip-level blur made the engine build a full mip chain of the
// screen every frame, which is what made the game lag the moment the player died on weak phones.

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(g), smoothstep(0.0, 0.7, amount));
	c *= 1.0 - 0.72 * amount;
	float d = length((SCREEN_UV - 0.5) * vec2(0.9, 1.0));
	c *= 1.0 - 0.5 * smoothstep(0.25, 0.85, d) * amount;
	c.r += 0.05 * pulse * amount * (1.0 - d);
	COLOR = vec4(sg_col(c, vec3(0.0), 64.0), 1.0);
}
