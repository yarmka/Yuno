shader_type spatial;
render_mode cull_back, specular_schlick_ggx;
#include "res://world/shader_guard.gdshaderinc"
// شاشة المرآة (القسم 3 + 4): صورة كاميرا المرآة + تأثير الزجاج.
// live = 0: ما فيه كاميرا (سيارة واقفة / سيارة لاعب ثاني): زجاج عاكس رخيص يعكس سماء اللعبة بدون أي رسم إضافي.
// live = 1: صورة الكاميرا (مقلوبة أفقياً مثل المرآة) + لمعة فريسنل + تعتيم أطراف + غبار خفيف.

uniform sampler2D mirror_tex : source_color, filter_linear, repeat_disable;
uniform float live : hint_range(0.0, 1.0) = 0.0;
uniform float gain = 1.35;                       // الصورة تمر بـ tonemap مرتين (الكاميرا + الشاشة الرئيسية): هذا يعوّض الغمق. زِده لو المرآة معتمة
uniform vec4 tint : source_color = vec4(0.86, 0.93, 1.0, 1.0);   // مسحة زجاج زرقاء خفيفة
uniform float aspect = 1.3;                      // عرض / ارتفاع الزجاج
uniform float use_rect = 1.0;                   // 1 = مستطيل مستدير الزوايا، 0 = الشكل الحقيقي للزجاج (الميش نفسه يحدد الشكل)
uniform float corner = 0.10;                     // استدارة الزوايا (من الارتفاع)
uniform float vignette = 0.60;
uniform float fresnel_pow = 3.0;
uniform float fresnel_amount = 0.35;
uniform float dust = 0.05;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	// حواف مستديرة (نفس مقاس الزجاج، بس الزوايا ناعمة)
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	vec2 q = abs(p) - (vec2(aspect, 1.0) * 0.5 - vec2(corner));
	float sd = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
	if (use_rect > 0.5 && sd > 0.0) {
		discard;
	}
	vec3 img = texture(mirror_tex, vec2(1.0 - UV.x, UV.y)).rgb;   // قلب أفقي = شكل المرآة
	vec2 c = UV - 0.5;
	float vig = clamp(1.0 - vignette * dot(c, c) * 2.0, 0.0, 1.0);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_pow);
	float band = smoothstep(0.0, 0.5, 0.5 - abs(UV.x * 0.8 + UV.y * 0.5 - 0.65));   // لمعة مائلة خفيفة مثل الزجاج
	float grime = vnoise(UV * vec2(24.0, 24.0)) * 0.6 + vnoise(UV * 90.0) * 0.4;

	vec3 col = img * tint.rgb * gain * vig * (1.0 - dust * grime);
	col += vec3(band * 0.05) + tint.rgb * fres * fresnel_amount * 0.3;

	ALBEDO = vec3(0.02);
	EMISSION = sg_col(col * live, vec3(0.0), 16.0);   // glitch protection
	METALLIC = mix(0.9, 0.0, live);
	SPECULAR = mix(1.0, 0.6, live);
	ROUGHNESS = clamp(mix(0.04, 0.06, live) + dust * grime * 0.6, 0.0, 1.0);
}
