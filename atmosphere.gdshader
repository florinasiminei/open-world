shader_type sky;

uniform vec3 sunlight = vec3(-0.57, 0.63, -0.53);

float hash21(vec2 a) {
    return fract(sin(dot(a, vec2(127.1, 311.7))) * 43758.5453);
}

void sky() {
    vec3 d = normalize(EYEDIR);
    float h = clamp(d.y * .9 + .09, 0.0, 1.0);
    vec3 horizon = vec3(.71, .84, .83);
    vec3 middle = vec3(.23, .53, .67);
    vec3 top = vec3(.055, .23, .38);
    vec3 color = mix(horizon, middle, smoothstep(0.0, .35, h));
    color = mix(color, top, smoothstep(.34, 1.0, h));
    color = mix(color, vec3(.43, .64, .69), smoothstep(.01, .55, -d.y));
    float sun = max(dot(d, normalize(sunlight)), 0.0);
    color += vec3(.27, .16, .075) * pow(sun, 8.0);
    color += vec3(.25, .16, .08) * pow(sun, 90.0);
    color += vec3(.8, .68, .47) * smoothstep(.99955, .99985, sun);
    vec2 shift = vec2(d.x / max(.12, d.y + .28), d.z / max(.12, d.y + .28));
    float shreds = sin(shift.x * 17.0 + shift.y * 6.0 + sin(shift.y * 14.0) * .75);
    float wisps = sin(shift.y * 25.0 - shift.x * 4.0 + sin(shift.x * 12.0) * 1.7);
    float clouds = smoothstep(.59, .98, shreds * .47 + wisps * .31 + sin(shift.x * 34.0 + shift.y * 11.0) * .22);
    color = mix(color, vec3(.84, .89, .83), clouds * smoothstep(.005, .13, d.y) * (1.0 - smoothstep(.28, .82, d.y)) * .42);
    COLOR = color;
}
