#version 450

// Vertex attributes
layout(location = 0) in vec2 position;
layout(location = 1) in vec2 texCoord;
layout(location = 2) in vec4 color;

// Output to fragment shader
layout(location = 0) out vec2 fragTexCoord;
layout(location = 1) out vec4 fragColor;

// Push constants
layout(push_constant) uniform PushConstants {
    vec2 screen_size;
    vec2 offset;
} push;

void main() {
    // Transform to NDC
    vec2 ndc = ((position + push.offset) / push.screen_size) * 2.0 - 1.0;
    ndc.y = -ndc.y; // Flip Y for Vulkan
    
    gl_Position = vec4(ndc, 0.0, 1.0);
    fragTexCoord = texCoord;
    fragColor = color;
}


