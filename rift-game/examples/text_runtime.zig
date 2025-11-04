const std = @import("std");
const engine = @import("rift-engine");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize engine
    var eng = try engine.Engine.init(allocator, .{
        .window_title = "MSDF Text - Runtime Generation",
        .window_width = 1280,
        .window_height = 720,
    });
    defer eng.deinit();

    std.log.info("Text rendering demo using runtime MSDF generation", .{});

    // Main loop
    while (eng.isRunning()) {
        var frame = try eng.beginFrame();
        defer frame.end();
        
        // Render text at various positions and colors
        try frame.drawText("Hello, MSDF World!", 50, 50, 48, .{ 1.0, 1.0, 1.0, 1.0 });
        try frame.drawText("Runtime font generation!", 50, 120, 32, .{ 0.5, 1.0, 0.5, 1.0 });
        try frame.drawText("No preprocessing needed!", 50, 170, 28, .{ 1.0, 0.5, 0.5, 1.0 });
        try frame.drawText("Crisp at any size!", 50, 210, 64, .{ 0.5, 0.5, 1.0, 1.0 });
        try frame.drawText("abcdefghijklmnopqrstuvwxyz", 50, 300, 24, .{ 0.8, 0.8, 0.8, 1.0 });
        try frame.drawText("ABCDEFGHIJKLMNOPQRSTUVWXYZ", 50, 340, 24, .{ 0.8, 0.8, 0.8, 1.0 });
        try frame.drawText("0123456789 !@#$%^&*()", 50, 380, 24, .{ 0.8, 0.8, 0.8, 1.0 });
    }
}

