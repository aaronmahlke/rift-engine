const engine = @import("rift-engine");
const std = @import("std");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize engine
    var eng = try engine.Engine.init(allocator, .{
        .window_title = "MSDF Debug - Single Character",
        .window_width = 800,
        .window_height = 600,
    });
    defer eng.deinit();

    std.log.info("Rendering single large character for MSDF debugging", .{});

    // Main loop
    while (eng.isRunning()) {
        var frame = try eng.beginFrame();
        defer frame.end();

        // Render a single large character in the center
        // Try these characters to test interior/exterior detection:
        // 'O' - simple oval with one interior
        // 'B' - two interiors
        // '8' - two interiors that meet
        // '@' - complex nested regions
        // 'g' - descender with complex curves
        try frame.drawText("O", 300, 200, 256, .{ 1.0, 1.0, 1.0, 1.0 });
        
        // Also draw it at smaller sizes for comparison
        try frame.drawText("O", 50, 50, 64, .{ 0.8, 0.8, 0.8, 1.0 });
        try frame.drawText("O", 50, 150, 32, .{ 0.6, 0.6, 0.6, 1.0 });
    }
}




