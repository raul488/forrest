shader_type sky;
// Forrest sky: gradient + dawn/dusk glow + sun disc + moon + procedural stars/milky way + drifting clouds.
// Driven by DayNight.gd (uniforms). Cheap enough for the Compatibility renderer: no textures, no compute;
// the heavy parts (stars, moon, clouds) are skipped in the radiance cubemap pass used for ambient light.

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_dir = vec3(0.0, -1.0, 0.0);
uniform vec3 zenith_col : source_color = vec3(0.18, 0.42, 0.86);
uniform vec3 horizon_col : source_color = vec3(0.62, 0.78, 0.95);
uniform vec3 ground_col : source_color = vec3(0.25, 0.27, 0.25);
uniform vec3 glow_col : source_color = vec3(1.0, 0.5, 0.2);
uniform float glow_amt = 0.0;
uniform vec3 sun_col : source_color = vec3(1.0, 0.96, 0.88);
uniform float sun_vis = 1.0;
uniform float moon_vis = 0.0;
uniform float star_vis = 0.0;
uniform mat3 star_rot;
uniform float cloud_cover = 0.4;
uniform vec3 cloud_lit : source_color = vec3(1.0);
uniform vec3 cloud_dark : source_color = vec3(0.55, 0.6, 0.7);
uniform vec2 cloud_wind = vec2(0.010, 0.004);

const float SUN_R = 0.026;
const float MOON_R = 0.030;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash31(i), hash31(i + vec3(1, 0, 0)), f.x), mix(hash31(i + vec3(0, 1, 0)), hash31(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash31(i + vec3(0, 0, 1)), hash31(i + vec3(1, 0, 1)), f.x), mix(hash31(i + vec3(0, 1, 1)), hash31(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

float fbm4(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return s;
}

vec3 star_field(vec3 d) {
	vec3 p = star_rot * d;
	vec3 acc = vec3(0.0);
	for (int L = 0; L < 2; L++) {
		float sc = L == 0 ? 46.0 : 105.0;
		vec3 q = p * sc;
		vec3 c = floor(q);
		vec3 h = hash33(c);
		float exists = step(L == 0 ? 0.50 : 0.62, hash31(c + 11.7));
		float dist = length(fract(q) - (0.25 + 0.5 * h));
		float fw = length(fwidth(q)) * 0.75;               // never thinner than ~1 px: no flicker
		float rad = max((L == 0 ? 0.15 : 0.11) * (0.55 + h.x), fw);
		float b = smoothstep(rad, 0.0, dist) * exists;
		b *= mix(0.3, 1.0, h.y * h.y) * (0.8 + 0.2 * sin(TIME * (1.5 + 4.0 * h.z) + h.x * 60.0));
		acc += b * mix(vec3(0.72, 0.84, 1.0), vec3(1.0, 0.88, 0.68), h.z);
	}
	// faint milky way band across a tilted great circle
	float band = dot(p, normalize(vec3(0.35, 0.8, 0.5)));
	float mw = exp(-band * band * 16.0) * (0.15 + 0.85 * vnoise3(p * 6.0)) * (0.4 + 0.6 * vnoise3(p * 14.0));
	acc += vec3(0.5, 0.58, 0.85) * mw * 0.16;
	return acc;
}

vec3 moon_disc(vec3 d, out float alpha) {
	alpha = 0.0;
	float md = dot(d, moon_dir);
	if (md < cos(MOON_R * 1.4)) {
		return vec3(0.0);
	}
	vec3 u = normalize(cross(moon_dir, vec3(0.0, 1.0, 0.0)));
	vec3 v = cross(u, moon_dir);
	vec2 q = vec2(dot(d, u), dot(d, v)) / sin(MOON_R);
	float r = length(q);
	alpha = 1.0 - smoothstep(0.93, 1.0, r);
	float z = sqrt(max(1.0 - r * r, 0.0));
	float maria = smoothstep(0.42, 0.62, vnoise(q * 3.1 + 4.7) * 0.6 + vnoise(q * 7.3 + 1.3) * 0.4);
	float crat = vnoise(q * 17.0) * 0.12;
	float lum = (0.95 - 0.38 * maria - crat) * pow(z, 0.25);
	return vec3(0.86, 0.9, 1.0) * lum * 1.7;
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col = mix(horizon_col, zenith_col, pow(clamp(h, 0.0, 1.0), 0.55));
	col = mix(col, ground_col, 1.0 - smoothstep(-0.12, 0.0, h));

	// dawn / dusk glow: hugs the horizon, strongest towards the sun's azimuth
	vec2 dh = d.xz / max(length(d.xz), 1e-4);
	vec2 sh = sun_dir.xz / max(length(sun_dir.xz), 1e-4);
	float az = max(dot(dh, sh), 0.0);
	float band = exp(-abs(h + 0.03) * 5.5);
	col = mix(col, glow_col, clamp(glow_amt * band * (0.22 + 0.78 * az * az), 0.0, 1.0));
	// forward scattering around the sun
	float mu = max(dot(d, sun_dir), 0.0);
	col += sun_col * (pow(mu, 5.0) * 0.10 + pow(mu, 40.0) * 0.45) * sun_vis;

	if (!AT_CUBEMAP_PASS) {
		float above = smoothstep(-0.02, 0.08, h);
		if (star_vis > 0.001) {
			float lum = dot(col, vec3(0.3, 0.5, 0.2));
			col += star_field(d) * star_vis * above * clamp(1.0 - lum * 5.0, 0.0, 1.0);
		}
		if (moon_vis > 0.001) {
			float ma;
			vec3 mc = moon_disc(d, ma);
			float mmu = max(dot(d, moon_dir), 0.0);
			col += vec3(0.55, 0.65, 0.95) * (pow(mmu, 120.0) * 0.30 + pow(mmu, 18.0) * 0.05) * moon_vis;
			col = mix(col, mc, ma * moon_vis);
		}
		float sdisc = smoothstep(cos(SUN_R * 1.08), cos(SUN_R * 0.9), mu) * sun_vis;
		col = mix(col, sun_col * 6.0, sdisc);

		if (h > 0.0 && cloud_cover > 0.01) {
			vec2 uv = d.xz / (h + 0.16) * 0.8 + cloud_wind * TIME;
			float n = fbm4(uv);
			float t = mix(0.74, 0.40, cloud_cover);
			float dens = smoothstep(t, t + 0.20, n);
			if (dens > 0.001) {
				float n2 = fbm4(uv + sun_dir.xz * 0.10);
				float shade = clamp(0.62 + (n - n2) * 3.0, 0.0, 1.0);
				vec3 cc = mix(cloud_dark, cloud_lit, shade);
				cc += sun_col * pow(mu, 12.0) * 0.5 * sun_vis * (1.0 - dens * 0.5);   // silver lining near the sun
				col = mix(col, cc, dens * smoothstep(0.0, 0.18, h) * 0.95);
			}
		}
	}
	COLOR = col;
}
