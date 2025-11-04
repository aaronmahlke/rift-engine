const std = @import("std");
const engine = @import("rift-engine");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize engine
    var eng = try engine.Engine.init(allocator, .{
        .window_title = "MSDF Glyph Test - Full Character Set",
        .window_width = 1600,
        .window_height = 900,
    });
    defer eng.deinit();

    std.log.info("Glyph test - rendering full character set", .{});

    // Main loop
    while (eng.isRunning()) {
        var frame = try eng.beginFrame();
        defer frame.end();
        
        // Render full ASCII printable character set at large size
        const font_size: f32 = 72; // Large size to see artifacts
        
        // Uppercase letters
        try frame.drawText("ABCDEFGHIJKLMNOPQRSTUVWXYZ", 50, 50, font_size, .{ 1.0, 1.0, 1.0, 1.0 });
        
        // Lowercase letters
        try frame.drawText("abcdefghijklmnopqrstuvwxyz", 50, 150, font_size, .{ 1.0, 1.0, 1.0, 1.0 });
        
        // Numbers
        try frame.drawText("0123456789", 50, 250, font_size, .{ 1.0, 1.0, 1.0, 1.0 });
        
        // Special characters
        try frame.drawText("!@#$%^&*()-_=+[]{}\\|;:'\",.<>/?", 50, 350, font_size, .{ 1.0, 1.0, 1.0, 1.0 });
        
        // Test problematic letters (corners and curves)
        try frame.drawText("AHMNWXYZKVagjpqy", 50, 500, 96, .{ 0.5, 1.0, 0.5, 1.0 });
        
        // Test small vs large
        try frame.drawText("Testing @ 24pt", 50, 650, 24, .{ 0.8, 0.8, 0.8, 1.0 });
        try frame.drawText("Testing @ 48pt", 50, 690, 48, .{ 0.8, 0.8, 0.8, 1.0 });
        try frame.drawText("Testing @ 96pt", 50, 750, 96, .{ 0.8, 0.8, 0.8, 1.0 });
    }
}

