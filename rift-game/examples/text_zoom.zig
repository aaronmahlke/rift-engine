const std = @import("std");
const engine = @import("rift-engine");

// Re-export GLFW constants from engine
const c = struct {
    pub const GLFWwindow = engine.c_api.GLFWwindow;
    pub const glfwGetKey = engine.c_api.glfwGetKey;
    pub const GLFW_KEY_EQUAL = engine.c_api.GLFW_KEY_EQUAL;
    pub const GLFW_KEY_MINUS = engine.c_api.GLFW_KEY_MINUS;
    pub const GLFW_KEY_R = engine.c_api.GLFW_KEY_R;
    pub const GLFW_KEY_W = engine.c_api.GLFW_KEY_W;
    pub const GLFW_KEY_A = engine.c_api.GLFW_KEY_A;
    pub const GLFW_KEY_S = engine.c_api.GLFW_KEY_S;
    pub const GLFW_KEY_D = engine.c_api.GLFW_KEY_D;
    pub const GLFW_KEY_UP = engine.c_api.GLFW_KEY_UP;
    pub const GLFW_KEY_DOWN = engine.c_api.GLFW_KEY_DOWN;
    pub const GLFW_PRESS = engine.c_api.GLFW_PRESS;
};

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var eng = try engine.Engine.init(allocator, .{
        .window_title = "MSDF Text Zoom Test - Use +/- to zoom, R to reset",
        .window_width = 1600,
        .window_height = 900,
    });
    defer eng.deinit();

    std.log.info("Text zoom test - use +/- to zoom, WASD to pan, R to reset", .{});

    var zoom: f32 = 1.0;
    var offset_x: f32 = 0.0;
    var offset_y: f32 = 0.0;

    while (eng.isRunning()) {
        eng.pollEvents();

        // Zoom controls (no upper limit!)
        // Scale zoom speed with current zoom level for consistent feel (2% change per frame)
        const zoom_speed = zoom * 0.02;
        if (c.glfwGetKey(eng.window, c.GLFW_KEY_EQUAL) == c.GLFW_PRESS or
            c.glfwGetKey(eng.window, c.GLFW_KEY_UP) == c.GLFW_PRESS)
        {
            zoom += zoom_speed;
        }
        if (c.glfwGetKey(eng.window, c.GLFW_KEY_MINUS) == c.GLFW_PRESS or
            c.glfwGetKey(eng.window, c.GLFW_KEY_DOWN) == c.GLFW_PRESS)
        {
            zoom -= zoom_speed;
            if (zoom < 0.1) zoom = 0.1;
        }

        // Pan controls (WASD) - offset is in world space, divided by zoom to keep screen speed constant
        const pan_speed: f32 = 5.0 / zoom;
        if (c.glfwGetKey(eng.window, c.GLFW_KEY_W) == c.GLFW_PRESS) {
            offset_y -= pan_speed; // W moves view up (content down)
        }
        if (c.glfwGetKey(eng.window, c.GLFW_KEY_S) == c.GLFW_PRESS) {
            offset_y += pan_speed; // S moves view down (content up)
        }
        if (c.glfwGetKey(eng.window, c.GLFW_KEY_A) == c.GLFW_PRESS) {
            offset_x += pan_speed; // A moves view left (content right)
        }
        if (c.glfwGetKey(eng.window, c.GLFW_KEY_D) == c.GLFW_PRESS) {
            offset_x -= pan_speed; // D moves view right (content left)
        }

        // Reset with R
        if (c.glfwGetKey(eng.window, c.GLFW_KEY_R) == c.GLFW_PRESS) {
            zoom = 1.0;
            offset_x = 0.0;
            offset_y = 0.0;
        }

        var frame = try eng.beginFrame();
        defer frame.end();

        const base_size: f32 = 96;
        const size = base_size * zoom;

        // Show controls (always visible, not affected by zoom/pan)
        const info_text = try std.fmt.allocPrint(allocator, "Zoom: {d:.2}x | Pan: ({d:.0}, {d:.0}) | +/- zoom | WASD pan | R reset", .{ zoom, offset_x, offset_y });
        defer allocator.free(info_text);
        try frame.drawText(info_text, 20, 20, 20, .{ 0.7, 0.7, 0.7, 1.0 });

        // Render test text with zoom and pan offset applied
        // Both positions AND offsets scale with zoom to maintain world-space semantics
        const base_x: f32 = 50;
        const base_y: f32 = 100;
        const line_spacing: f32 = 100; // Base spacing between lines

        try frame.drawText("ABCDEFGHIJKLMNOPQRSTUVWXYZ", (base_x + offset_x) * zoom, (base_y + 0 * line_spacing + offset_y) * zoom, size, .{ 1.0, 1.0, 1.0, 1.0 });
        try frame.drawText("abcdefghijklmnopqrstuvwxyz", (base_x + offset_x) * zoom, (base_y + 1 * line_spacing + offset_y) * zoom, size, .{ 0.5, 1.0, 0.5, 1.0 });
        try frame.drawText("0123456789", (base_x + offset_x) * zoom, (base_y + 2 * line_spacing + offset_y) * zoom, size, .{ 0.5, 0.8, 1.0, 1.0 });
        try frame.drawText("!@#$%^&*()-_=+[]{}\\|", (base_x + offset_x) * zoom, (base_y + 3 * line_spacing + offset_y) * zoom, size, .{ 1.0, 0.8, 0.5, 1.0 });
    }
}
