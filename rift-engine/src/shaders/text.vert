#version 450

// Vertex attributes
layout(location = 0) in vec2 inPosition;  // Screen-space position
layout(location = 1) in vec2 inTexCoord;  // UV coordinates into atlas
layout(location = 2) in vec4 inColor;     // Per-vertex color
layout(location = 3) in uint inLayer;     // Which layer in the texture array (font size index)

// Output to fragment shader
layout(location = 0) out vec2 fragTexCoord;
layout(location = 1) out vec4 fragColor;
layout(location = 2) out flat uint fragLayer;

// Push constants for per-text properties
layout(push_constant) uniform PushConstants {
    vec2 screenSize;    // Screen dimensions for normalization
    vec2 position;      // Text position in pixels
    float scale;        // Text scale multiplier
    float padding[3];   // Alignment padding
    vec4 color;         // Text color (RGBA) - used by fragment shader
    float pxRange;      // MSDF pixel range - used by fragment shader
    float padding2[3];  // Additional padding
} push;

void main() {
    // inPosition is already in pixel space (pre-transformed)
    // Just convert to NDC (matching UI coordinate system: top-left origin)
    vec2 ndc = (inPosition / push.screenSize) * 2.0 - 1.0;
    
    gl_Position = vec4(ndc, 0.0, 1.0);
    fragTexCoord = inTexCoord;
    fragColor = inColor;
    fragLayer = inLayer;
}

