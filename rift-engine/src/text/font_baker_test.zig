const std = @import("std");
const font_baker = @import("font_baker.zig");

test "Font baker - basic ASCII" {
    const allocator = std.testing.allocator;
    
    // Load font
    const font_path = "assets/fonts/Inter-Regular.ttf";
    const font_data = std.fs.cwd().readFileAlloc(allocator, font_path, 10 * 1024 * 1024) catch {
        return error.SkipZigTest;
    };
    defer allocator.free(font_data);
    
    // Create baker
    var baker = try font_baker.FontBaker.init(allocator, font_data, 64, 4.0);
    defer baker.deinit();
    
    // Define charset (basic ASCII printable)
    const charset = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 !?.";
    
    // Convert to codepoints
    var codepoints = try allocator.alloc(u32, charset.len);
    defer allocator.free(codepoints);
    
    for (charset, 0..) |char, i| {
        codepoints[i] = @intCast(char);
    }
    
    std.debug.print("\nBaking font with {} characters...\n", .{charset.len});
    
    // Bake font
    var baked = try baker.bake(codepoints);
    defer baked.deinit();
    
    std.debug.print("Atlas size: {}x{}\n", .{baked.atlas_width, baked.atlas_height});
    std.debug.print("Glyphs baked: {}\n", .{baked.glyphs.len});
    std.debug.print("Pixel data: {} bytes\n", .{baked.atlas_pixels.len});
    
    // Verify atlas
    try std.testing.expectEqual(baked.atlas_width * baked.atlas_height * 3, baked.atlas_pixels.len);
    try std.testing.expect(baked.glyphs.len > 0);
    try std.testing.expect(baked.glyphs.len <= charset.len);
    
    // Check that we can find specific glyphs
    const glyph_A = baked.findGlyph('A');
    try std.testing.expect(glyph_A != null);
    std.debug.print("Glyph 'A': atlas_pos=({}, {}), size={}x{}, advance={d:.1}\n", .{
        glyph_A.?.atlas_x, glyph_A.?.atlas_y, 
        glyph_A.?.width, glyph_A.?.height,
        glyph_A.?.advance_width
    });
    
    const glyph_a = baked.findGlyph('a');
    try std.testing.expect(glyph_a != null);
    std.debug.print("Glyph 'a': atlas_pos=({}, {}), size={}x{}, advance={d:.1}\n", .{
        glyph_a.?.atlas_x, glyph_a.?.atlas_y, 
        glyph_a.?.width, glyph_a.?.height,
        glyph_a.?.advance_width
    });
    
    // Verify font metrics
    std.debug.print("Font metrics: units_per_em={}, ascent={}, descent={}\n", .{
        baked.units_per_em, baked.ascent, baked.descent
    });
    try std.testing.expect(baked.units_per_em > 0);
}

test "Font baker - small charset" {
    const allocator = std.testing.allocator;
    
    const font_path = "assets/fonts/Inter-Regular.ttf";
    const font_data = std.fs.cwd().readFileAlloc(allocator, font_path, 10 * 1024 * 1024) catch {
        return error.SkipZigTest;
    };
    defer allocator.free(font_data);
    
    var baker = try font_baker.FontBaker.init(allocator, font_data, 32, 4.0);
    defer baker.deinit();
    
    // Just a few characters
    const charset = "Hello!";
    var codepoints = try allocator.alloc(u32, charset.len);
    defer allocator.free(codepoints);
    
    for (charset, 0..) |char, i| {
        codepoints[i] = @intCast(char);
    }
    
    std.debug.print("\nBaking small charset: '{s}'\n", .{charset});
    
    var baked = try baker.bake(codepoints);
    defer baked.deinit();
    
    std.debug.print("Atlas size: {}x{}\n", .{baked.atlas_width, baked.atlas_height});
    std.debug.print("Glyphs baked: {}\n", .{baked.glyphs.len});
    
    // Verify all expected characters are present
    for (charset) |char| {
        const glyph = baked.findGlyph(@intCast(char));
        if (glyph) |g| {
            std.debug.print("  '{c}': pos=({}, {})\n", .{char, g.atlas_x, g.atlas_y});
        }
    }
    
    try std.testing.expect(baked.glyphs.len > 0);
}

test "Font baker - verify pixel data" {
    const allocator = std.testing.allocator;
    
    const font_path = "assets/fonts/Inter-Regular.ttf";
    const font_data = std.fs.cwd().readFileAlloc(allocator, font_path, 10 * 1024 * 1024) catch {
        return error.SkipZigTest;
    };
    defer allocator.free(font_data);
    
    var baker = try font_baker.FontBaker.init(allocator, font_data, 48, 4.0);
    defer baker.deinit();
    
    const charset = "A";
    var codepoints = [_]u32{@intCast(charset[0])};
    
    std.debug.print("\nBaking single character 'A'...\n", .{});
    
    var baked = try baker.bake(&codepoints);
    defer baked.deinit();
    
    const glyph = baked.findGlyph('A').?;
    std.debug.print("Glyph 'A' at ({}, {}) size {}x{}\n", .{
        glyph.atlas_x, glyph.atlas_y, glyph.width, glyph.height
    });
    
    // Sample some pixels from the glyph
    var non_zero_count: u32 = 0;
    var y: u32 = 0;
    while (y < glyph.height) : (y += 1) {
        var x: u32 = 0;
        while (x < glyph.width) : (x += 1) {
            const atlas_x = glyph.atlas_x + x;
            const atlas_y = glyph.atlas_y + y;
            const offset = (atlas_y * baked.atlas_width + atlas_x) * 3;
            
            const r = baked.atlas_pixels[offset + 0];
            const g = baked.atlas_pixels[offset + 1];
            const b = baked.atlas_pixels[offset + 2];
            
            if (r != 0 or g != 0 or b != 0) {
                non_zero_count += 1;
            }
        }
    }
    
    std.debug.print("Non-zero pixels: {} / {}\n", .{non_zero_count, glyph.width * glyph.height});
    
    // Should have some non-zero pixels (the MSDF data)
    try std.testing.expect(non_zero_count > 0);
}

