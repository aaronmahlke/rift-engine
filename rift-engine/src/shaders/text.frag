#version 450

// Input from vertex shader
layout(location = 0) in vec2 fragTexCoord;
layout(location = 1) in vec4 fragColor;

// Output color
layout(location = 0) out vec4 outColor;

// MSDF atlas texture
layout(binding = 0) uniform sampler2D msdfAtlas;

// Push constants for text color
layout(push_constant) uniform PushConstants {
    vec2 screenSize;
    vec2 position;
    float scale;
    float padding;
    vec4 color;         // Text color (RGBA)
    float pxRange;      // MSDF pixel range (typically 4.0)
} push;

// MSDF distance calculation
float median(float r, float g, float b) {
    return max(min(r, g), min(max(r, g), b));
}

void main() {
    // Sample the MSDF texture (RGB channels contain signed distances)
    vec3 msd = texture(msdfAtlas, fragTexCoord).rgb;
    
    // Calculate signed distance using median of three channels
    float sd = median(msd.r, msd.g, msd.b);
    
    // Convert to screen-space distance
    float screenPxDistance = push.pxRange * (sd - 0.5);
    
    // Calculate edge width based on how fast the distance changes across the screen
    // This ensures smooth anti-aliasing at any zoom level
    float edgeWidth = 0.7 * fwidth(screenPxDistance);
    
    // Smooth anti-aliasing using derivatives
    float opacity = smoothstep(-edgeWidth, edgeWidth, screenPxDistance);
    
    // Apply text color with calculated opacity (from vertex color, not push constants)
    outColor = vec4(fragColor.rgb, fragColor.a * opacity);
    
    // Discard fully transparent pixels (optional optimization)
    if (outColor.a < 0.01) {
        discard;
    }
}

