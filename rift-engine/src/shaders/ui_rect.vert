#version 450

// Push constants for rectangle
layout(push_constant) uniform PushConstants {
    vec2 screen_size;    // Screen dimensions
    vec2 position;       // Top-left position
    vec2 size;           // Width and height
    vec4 color;          // RGBA color
} push;

// Vertex ID will be 0-5 for two triangles forming a quad
layout(location = 0) out vec4 fragColor;

void main() {
    // Generate quad vertices from vertex ID
    // 0: top-left, 1: top-right, 2: bottom-left
    // 3: bottom-left, 4: top-right, 5: bottom-right
    vec2 positions[6] = vec2[](
        vec2(0.0, 0.0),  // top-left
        vec2(1.0, 0.0),  // top-right
        vec2(0.0, 1.0),  // bottom-left
        vec2(0.0, 1.0),  // bottom-left
        vec2(1.0, 0.0),  // top-right
        vec2(1.0, 1.0)   // bottom-right
    );
    
    vec2 pos = positions[gl_VertexIndex];
    
    // Transform to screen space
    vec2 pixel_pos = push.position + pos * push.size;
    vec2 ndc = (pixel_pos / push.screen_size) * 2.0 - 1.0;
    
    gl_Position = vec4(ndc, 0.0, 1.0);
    fragColor = push.color;
}

