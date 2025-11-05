#version 450

// Input from vertex shader
layout(location = 0) in vec2 fragTexCoord;
layout(location = 1) in vec4 fragColor;
layout(location = 2) in flat uint fragLayer; // Which layer in the texture array

// Output color
layout(location = 0) out vec4 outColor;

// Font atlas texture array (one layer per font size)
layout(binding = 0) uniform sampler2DArray fontAtlasArray;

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
    float opacity;
    
    // Sample from the correct layer in the texture array
    vec3 texCoord3D = vec3(fragTexCoord, float(fragLayer));
    
    // Check if this is a FreeType grayscale font (pxRange == 0.0) or MSDF (pxRange > 0.0)
    if (push.pxRange > 0.01) {
        // MSDF rendering
        vec3 msd = texture(fontAtlasArray, texCoord3D).rgb;
        float sd = median(msd.r, msd.g, msd.b);
        float screenPxDistance = push.pxRange * (sd - 0.5);
        float edgeWidth = 0.7 * fwidth(screenPxDistance);
        opacity = smoothstep(-edgeWidth, edgeWidth, screenPxDistance);
    } else {
        // FreeType grayscale rendering (R channel contains alpha)
        opacity = texture(fontAtlasArray, texCoord3D).r;
    }
    
    // Apply text color with calculated opacity (from vertex color)
    outColor = vec4(fragColor.rgb, fragColor.a * opacity);
    
    // Discard fully transparent pixels (optional optimization)
    if (outColor.a < 0.01) {
        discard;
    }
}

