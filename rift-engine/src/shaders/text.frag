#version 450

// Input from vertex shader
layout(location = 0) in vec2 fragTexCoord;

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
    
    // Calculate signed distance from the three channels
    float sd = median(msd.r, msd.g, msd.b);
    
    // Convert to screen-space distance using derivatives for proper scaling
    vec2 unitRange = push.pxRange / vec2(textureSize(msdfAtlas, 0));
    vec2 screenTexSize = vec2(1.0) / fwidth(fragTexCoord);
    float screenPxRange = max(0.5 * dot(unitRange, screenTexSize), 1.0);
    float screenPxDistance = screenPxRange * (sd - 0.5);
    
    // Calculate opacity with smooth antialiasing
    float opacity = clamp(screenPxDistance + 0.5, 0.0, 1.0);
    
    // Apply text color with calculated opacity
    outColor = vec4(push.color.rgb, push.color.a * opacity);
    
    // Discard fully transparent pixels (optional optimization)
    if (outColor.a < 0.01) {
        discard;
    }
}

