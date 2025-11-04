#version 450

layout(binding = 0) uniform UniformBufferObject {
    mat4 model;
    mat4 view;
    mat4 proj;
} ubo;

layout(location = 0) in vec3 inPosition;
layout(location = 1) in vec3 inColor;

layout(location = 0) out vec3 fragColor;

void main() {
    // Calculate instance position in a 22x22x21 grid (~10k cubes)
    int gridX = 22;
    int gridY = 22;
    int gridZ = 21;
    int x = gl_InstanceIndex % gridX;
    int y = (gl_InstanceIndex / gridX) % gridY;
    int z = gl_InstanceIndex / (gridX * gridY);
    
    // Offset by 3 units between cubes, center the grid
    vec3 instanceOffset = vec3(
        float(x) * 3.0 - float(gridX - 1) * 1.5,
        float(y) * 3.0 - float(gridY - 1) * 1.5,
        float(z) * 3.0 - float(gridZ - 1) * 1.5
    );
    
    vec3 worldPos = inPosition + instanceOffset;
    gl_Position = ubo.proj * ubo.view * ubo.model * vec4(worldPos, 1.0);
    
    // Color variation per instance (rainbow gradient based on position)
    vec3 instanceColor = vec3(
        float(x) / float(gridX - 1),
        float(y) / float(gridY - 1),
        float(z) / float(gridZ - 1)
    );
    fragColor = instanceColor;
}
