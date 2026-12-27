// Fast red cursor trail shader for Ghostty
const float DURATION = 0.3; // Lower = faster trail (in seconds)
const float MIN_DIST = 2;  // Minimum pixel movement to trigger trail
const vec3 TRAIL_COLOR = vec3(1.0, 0.0, 0.0); // Bright red (#ff2a2a)

float easeOutExpo(float x) {
    return x == 1.0 ? 1.0 : 1.0 - pow(2.0, -10.0 * x);
}

float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

vec2 getCenter(vec4 r) {
    return vec2(r.x + r.z * 0.5, r.y - r.w * 0.5);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 base = texture(iChannel0, fragCoord / iResolution.xy);
    fragColor = base;

    if (iCursorVisible == 0 || iFocus == 0) return;

    vec4 cur = iCurrentCursor;
    vec4 prev = iPreviousCursor;
    if (dot(prev.zw, prev.zw) == 0.0) return;

    vec2 cCur = getCenter(cur);
    vec2 cPrev = getCenter(prev);
    if (distance(cCur, cPrev) < MIN_DIST) return;

    float elapsed = iTime - iTimeCursorChange;
    if (elapsed >= DURATION) return;

    float t = clamp(elapsed / DURATION, 0.0, 1.0);
    float e = easeOutExpo(t);

    vec2 tailCenter = mix(cPrev, cCur, e);
    vec2 mid = (tailCenter + cCur) * 0.5;
    vec2 span = abs(cCur - tailCenter) * 0.5 + cur.zw * 0.5;

    float d = sdBox(fragCoord - mid, span);
    float alpha = (1.0 - smoothstep(0.0, 1.5, d)) * (1.0 - t) * 0.65;

    fragColor = mix(base, vec4(TRAIL_COLOR, 1.0), clamp(alpha, 0.0, 1.0));
}
