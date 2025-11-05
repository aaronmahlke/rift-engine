#version 450

// Input from vertex shader
layout(location = 0) in vec2 fragTexCoord;
layout(location = 1) in vec4 fragColor;

// Atlas texture (grayscale)
layout(binding = 0) uniform sampler2D atlas;

// Output color
layout(location = 0) out vec4 outColor;

void main() {
    // Sample grayscale alpha from atlas (single channel)
    float alpha = texture(atlas, fragTexCoord).r;
    
    // Apply alpha to color
    outColor = vec4(fragColor.rgb, fragColor.a * alpha);
    
    // Discard fully transparent pixels
    if (outColor.a < 0.01) {
        discard;
    }
}


