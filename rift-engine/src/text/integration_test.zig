const std = @import("std");
const font_cache = @import("font_cache.zig");

test "Full MSDF pipeline integration" {
    const allocator = std.testing.allocator;
    
    std.debug.print("\n=== Full MSDF Pipeline Integration Test ===\n", .{});
    
    // Initialize font cache
    var cache = try font_cache.FontCache.init(allocator, .{
        .cache_dir = ".integration_test_cache",
        .default_glyph_size = 48,
        .default_range = 4.0,
    });
    defer cache.deinit();
    
    // Load font with custom charset
    const charset = "Hello, World! ABCabc123";
    var font = cache.loadFont("assets/fonts/Inter-Regular.ttf", charset) catch |err| {
        if (err == error.FileNotFound) {
            std.debug.print("Font not found, skipping test\n", .{});
            return error.SkipZigTest;
        }
        return err;
    };
    defer font.deinit();
    
    std.debug.print("\nFont loaded successfully!\n", .{});
    std.debug.print("  Atlas: {}x{}\n", .{font.atlas_width, font.atlas_height});
    std.debug.print("  Glyphs: {}\n", .{font.glyphs.len});
    std.debug.print("  Font metrics: units_per_em={}, ascent={}, descent={}\n", .{
        font.units_per_em, font.ascent, font.descent
    });
    
    // Test glyph lookups
    const test_text = "Hello";
    std.debug.print("\nTesting text layout for: \"{s}\"\n", .{test_text});
    
    var cursor_x: f32 = 0;
    for (test_text) |char| {
        const glyph = font.findGlyph(@intCast(char));
        if (glyph) |g| {
            std.debug.print("  '{c}': pos=({},{}) size={}x{} advance={d:.1} -> cursor={d:.1}\n", .{
                char, g.atlas_x, g.atlas_y, g.width, g.height, g.advance_width, cursor_x
            });
            cursor_x += g.advance_width;
        } else {
            std.debug.print("  '{c}': NOT FOUND\n", .{char});
        }
    }
    
    std.debug.print("\nTotal text width: {d:.1} font units\n", .{cursor_x});
    
    // Verify all characters were found
    for (test_text) |char| {
        const glyph = font.findGlyph(@intCast(char));
        try std.testing.expect(glyph != null);
    }
    
    // Test cache by loading again
    std.debug.print("\nLoading same font again (should use cache)...\n", .{});
    var font2 = try cache.loadFont("assets/fonts/Inter-Regular.ttf", charset);
    defer font2.deinit();
    
    try std.testing.expectEqual(font.atlas_width, font2.atlas_width);
    try std.testing.expectEqual(font.atlas_height, font2.atlas_height);
    try std.testing.expectEqual(font.glyphs.len, font2.glyphs.len);
    
    std.debug.print("Cache verified!\n", .{});
    
    // Cleanup
    std.fs.cwd().deleteTree(".integration_test_cache") catch {};
    
    std.debug.print("\n=== Integration Test Complete ===\n", .{});
}

