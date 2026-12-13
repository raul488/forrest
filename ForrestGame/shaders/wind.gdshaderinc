// Cheap vertex wind shared by foliage and bark. `origin` = instance position in world space.
uniform float wind_strength = 0.05;     // fraction of wind_height the very top moves
uniform float wind_speed = 1.3;
uniform float wind_height = 8.0;

vec3 wind_offset(vec3 origin, vec3 vtx, float flutter) {
	float h = clamp(vtx.y / wind_height, 0.0, 1.0);
	float ph = origin.x * 0.31 + origin.z * 0.23;
	float t = TIME * wind_speed;
	float sway = sin(t + ph) + 0.45 * sin(t * 2.3 + ph * 1.7);
	float gust = 0.65 + 0.35 * sin(TIME * 0.21 + origin.x * 0.013 + origin.z * 0.009);
	vec3 o = vec3(sway, 0.0, 0.55 * sway + 0.4 * cos(t * 0.8 + ph)) * wind_strength * gust * wind_height * h * h;
	vec3 f = vec3(sin(t * 4.1 + vtx.x * 3.0 + ph), 0.5 * sin(t * 3.3 + vtx.z * 3.1), cos(t * 4.7 + vtx.y * 2.0 + ph));
	return o + f * flutter * (0.3 + 0.7 * h);
}
