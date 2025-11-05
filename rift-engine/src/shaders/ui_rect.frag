#version 450

// Push constants (must match vertex shader)
layout(push_constant) uniform PushConstants {
    vec2 screen_size;    
    vec2 position;       
    vec2 size;           
    vec4 color;          
    vec4 border_radius;  // Border radius for each corner (TL, TR, BR, BL)
} push;

layout(location = 0) in vec4 fragColor;
layout(location = 1) in vec2 fragPos;  // Position in box space (0,0 to size)
layout(location = 0) out vec4 outColor;

// Signed distance to a rounded rectangle
// p: point relative to center
// size: half-size of box
// r: radius (per-corner)
float sdRoundedBox(vec2 p, vec2 size, vec4 r) {
    // Select radius based on which quadrant we're in
    r.xy = (p.x > 0.0) ? r.yz : r.xw;  // Right side uses y,z; left side uses x,w
    r.x  = (p.y > 0.0) ? r.y : r.x;    // Top uses second element, bottom uses first
    
    vec2 q = abs(p) - size + r.x;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r.x;
}

void main() {
    // Convert fragment position to centered coordinates
    vec2 halfSize = push.size * 0.5;
    vec2 p = fragPos - halfSize;
    
    // Get distance to rounded edge
    // border_radius components: x=TL, y=TR, z=BR, w=BL
    // Rearrange to match SDF function: TL, TR, BR, BL -> x,y,z,w (correct order)
    float dist = sdRoundedBox(p, halfSize, push.border_radius);
    
    // Smooth anti-aliased edge (smoothstep over ~1 pixel)
    float alpha = 1.0 - smoothstep(-0.5, 0.5, dist);
    
    // Apply alpha to color
    outColor = vec4(fragColor.rgb, fragColor.a * alpha);
    
    // Discard fully transparent pixels (optimization)
    if (outColor.a < 0.01) {
        discard;
    }
}

