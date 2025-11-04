const std = @import("std");
const RiftEngine = @import("rift-engine");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize engine
    const engine = try RiftEngine.Engine.init(allocator, .{
        .window_width = 1024,
        .window_height = 768,
        .window_title = "Rift Engine - Text Demo",
        .enable_validation = false,
    });
    defer engine.deinit();

    std.log.info("Text Demo Started", .{});
    std.log.info("Press ESC to exit.", .{});

    // FPS tracking
    var frame_count: u32 = 0;
    var last_fps_time = std.time.milliTimestamp();
    var fps: f32 = 0.0;

    // Main render loop
    while (engine.isRunning()) {
        var frame = try engine.beginFrame();
        defer frame.end();
        
        // Draw various text samples
        
        // Title
        try frame.drawText(
            "MSDF Text Rendering Demo",
            50,
            50,
            1.5,
            .{ 1.0, 1.0, 1.0, 1.0 }, // White
        );
        
        // Subtitle
        try frame.drawText(
            "Multi-channel Signed Distance Field",
            50,
            100,
            0.8,
            .{ 0.7, 0.7, 0.7, 1.0 }, // Light gray
        );
        
        // Different sizes
        try frame.drawText(
            "Small text (0.5x)",
            50,
            180,
            0.5,
            .{ 1.0, 0.5, 0.5, 1.0 }, // Red-ish
        );
        
        try frame.drawText(
            "Normal text (1.0x)",
            50,
            220,
            1.0,
            .{ 0.5, 1.0, 0.5, 1.0 }, // Green-ish
        );
        
        try frame.drawText(
            "Large text (2.0x)",
            50,
            280,
            2.0,
            .{ 0.5, 0.5, 1.0, 1.0 }, // Blue-ish
        );
        
        // Different colors
        try frame.drawText(
            "Rainbow",
            50,
            400,
            1.2,
            .{ 1.0, 0.0, 0.0, 1.0 }, // Red
        );
        
        try frame.drawText(
            "Rainbow",
            220,
            400,
            1.2,
            .{ 1.0, 0.5, 0.0, 1.0 }, // Orange
        );
        
        try frame.drawText(
            "Rainbow",
            390,
            400,
            1.2,
            .{ 1.0, 1.0, 0.0, 1.0 }, // Yellow
        );
        
        try frame.drawText(
            "Rainbow",
            560,
            400,
            1.2,
            .{ 0.0, 1.0, 0.0, 1.0 }, // Green
        );
        
        try frame.drawText(
            "Rainbow",
            730,
            400,
            1.2,
            .{ 0.0, 0.5, 1.0, 1.0 }, // Blue
        );
        
        // Features
        try frame.drawText(
            "Features:",
            50,
            500,
            1.0,
            .{ 1.0, 1.0, 0.5, 1.0 }, // Yellow-ish
        );
        
        try frame.drawText(
            "- Crisp rendering at any size",
            70,
            540,
            0.8,
            .{ 0.9, 0.9, 0.9, 1.0 },
        );
        
        try frame.drawText(
            "- Smooth antialiasing",
            70,
            575,
            0.8,
            .{ 0.9, 0.9, 0.9, 1.0 },
        );
        
        try frame.drawText(
            "- GPU-accelerated",
            70,
            610,
            0.8,
            .{ 0.9, 0.9, 0.9, 1.0 },
        );
        
        // FPS counter
        var fps_buffer: [64]u8 = undefined;
        const fps_text = try std.fmt.bufPrint(&fps_buffer, "FPS: {d:.1}", .{fps});
        try frame.drawText(
            fps_text,
            50,
            700,
            1.0,
            .{ 0.0, 1.0, 0.0, 1.0 }, // Bright green
        );
        
        // Special characters
        try frame.drawText(
            "!@#$%^&*()_+-=[]{}|;':\",./<>?",
            400,
            700,
            0.7,
            .{ 0.6, 0.6, 0.6, 1.0 },
        );

        // FPS calculation
        frame_count += 1;
        const current_time = std.time.milliTimestamp();
        if (current_time - last_fps_time >= 1000) {
            fps = @as(f32, @floatFromInt(frame_count)) * 1000.0 / @as(f32, @floatFromInt(current_time - last_fps_time));
            frame_count = 0;
            last_fps_time = current_time;
        }
    }

    std.log.info("Shutting down...", .{});
}

