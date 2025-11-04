const std = @import("std");
const font_cache = @import("font_cache.zig");

test "Font cache - basic caching" {
    const allocator = std.testing.allocator;
    
    // Create cache with test directory
    var cache = try font_cache.FontCache.init(allocator, .{
        .cache_dir = ".test_font_cache",
    });
    defer cache.deinit();
    
    std.debug.print("\nTesting font cache...\n", .{});
    
    // Load font (first time - should bake)
    var font1 = cache.loadFont("assets/fonts/Inter-Regular.ttf", "Hello") catch |err| {
        if (err == error.FileNotFound) {
            std.debug.print("Font file not found, skipping test\n", .{});
            return error.SkipZigTest;
        }
        return err;
    };
    defer font1.deinit();
    
    std.debug.print("First load: {}x{} atlas with {} glyphs\n", .{
        font1.atlas_width, font1.atlas_height, font1.glyphs.len
    });
    
    try std.testing.expect(font1.glyphs.len > 0);
    
    // Load same font again (should use cache)
    var font2 = try cache.loadFont("assets/fonts/Inter-Regular.ttf", "Hello");
    defer font2.deinit();
    
    std.debug.print("Second load (cached): {}x{} atlas with {} glyphs\n", .{
        font2.atlas_width, font2.atlas_height, font2.glyphs.len
    });
    
    // Should have same properties
    try std.testing.expectEqual(font1.atlas_width, font2.atlas_width);
    try std.testing.expectEqual(font1.atlas_height, font2.atlas_height);
    try std.testing.expectEqual(font1.glyphs.len, font2.glyphs.len);
    
    // Cleanup cache directory
    std.fs.cwd().deleteTree(".test_font_cache") catch {};
}

test "Font cache - different charsets" {
    const allocator = std.testing.allocator;
    
    var cache = try font_cache.FontCache.init(allocator, .{
        .cache_dir = ".test_font_cache2",
    });
    defer cache.deinit();
    
    std.debug.print("\nTesting different charsets...\n", .{});
    
    // Load with charset1
    var font1 = cache.loadFont("assets/fonts/Inter-Regular.ttf", "ABC") catch |err| {
        if (err == error.FileNotFound) {
            return error.SkipZigTest;
        }
        return err;
    };
    defer font1.deinit();
    
    std.debug.print("Charset 'ABC': {} glyphs\n", .{font1.glyphs.len});
    
    // Load with charset2 (should create different cache)
    var font2 = try cache.loadFont("assets/fonts/Inter-Regular.ttf", "XYZ");
    defer font2.deinit();
    
    std.debug.print("Charset 'XYZ': {} glyphs\n", .{font2.glyphs.len});
    
    // Both should have glyphs
    try std.testing.expect(font1.glyphs.len > 0);
    try std.testing.expect(font2.glyphs.len > 0);
    
    // Cleanup
    std.fs.cwd().deleteTree(".test_font_cache2") catch {};
}

test "Font cache - cache key generation" {
    const allocator = std.testing.allocator;
    
    var cache = try font_cache.FontCache.init(allocator, .{
        .cache_dir = ".test_font_cache3",
    });
    defer cache.deinit();
    
    std.debug.print("\nTesting cache key generation...\n", .{});
    
    // Generate keys
    const key1 = try cache.generateCacheKey("font1.ttf", "ABC");
    defer allocator.free(key1);
    
    const key2 = try cache.generateCacheKey("font1.ttf", "ABC");
    defer allocator.free(key2);
    
    const key3 = try cache.generateCacheKey("font1.ttf", "XYZ");
    defer allocator.free(key3);
    
    const key4 = try cache.generateCacheKey("font2.ttf", "ABC");
    defer allocator.free(key4);
    
    std.debug.print("  Key1 (font1, ABC): {s}\n", .{key1});
    std.debug.print("  Key2 (font1, ABC): {s}\n", .{key2});
    std.debug.print("  Key3 (font1, XYZ): {s}\n", .{key3});
    std.debug.print("  Key4 (font2, ABC): {s}\n", .{key4});
    
    // Same inputs should produce same key
    try std.testing.expectEqualStrings(key1, key2);
    
    // Different inputs should produce different keys
    try std.testing.expect(!std.mem.eql(u8, key1, key3));
    try std.testing.expect(!std.mem.eql(u8, key1, key4));
    
    // Cleanup
    std.fs.cwd().deleteTree(".test_font_cache3") catch {};
}

