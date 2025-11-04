const std = @import("std");
const msdf_gen = @import("msdf_gen.zig");
const ttf_parser = @import("ttf_parser.zig");

test "MSDF generation - basic glyph" {
    const allocator = std.testing.allocator;
    
    // Load font
    const font_path = "assets/fonts/Inter-Regular.ttf";
    const font_data = std.fs.cwd().readFileAlloc(allocator, font_path, 10 * 1024 * 1024) catch {
        return error.SkipZigTest;
    };
    defer allocator.free(font_data);
    
    var parser = try ttf_parser.TTFParser.init(allocator, font_data);
    defer parser.deinit();
    
    // Get glyph outline for 'A'
    const glyph_idx = try parser.getGlyphIndex('A');
    var outline = try parser.getGlyphOutline(glyph_idx);
    defer outline.deinit(allocator);
    
    std.debug.print("\nGenerating MSDF for 'A'...\n", .{});
    std.debug.print("  Glyph bounds: ({d:.1}, {d:.1}) to ({d:.1}, {d:.1})\n", .{
        outline.xmin, outline.ymin, outline.xmax, outline.ymax
    });
    
    // Create MSDF generator
    const width = 64;
    const height = 64;
    const range = 4.0;
    
    var generator = msdf_gen.MSDFGenerator.init(width, height, range);
    
    // Calculate scale to fit glyph in texture
    const glyph_width = outline.xmax - outline.xmin;
    const glyph_height = outline.ymax - outline.ymin;
    const scale_x = @as(f32, @floatFromInt(width)) / glyph_width;
    const scale_y = @as(f32, @floatFromInt(height)) / glyph_height;
    const scale = @min(scale_x, scale_y) * 0.8; // Leave some padding
    
    std.debug.print("  Scale: {d:.3}\n", .{scale});
    std.debug.print("  Texture size: {}x{}\n", .{width, height});
    
    // Generate MSDF
    const msdf_data = try generator.generateMSDF(allocator, outline, scale);
    defer allocator.free(msdf_data);
    
    std.debug.print("  Generated {} bytes of MSDF data\n", .{msdf_data.len});
    
    // Verify data is reasonable
    try std.testing.expectEqual(width * height * 3, msdf_data.len);
    
    // Check that we have some variation in the data (not all zeros or all max)
    var min_val: u8 = 255;
    var max_val: u8 = 0;
    var sum: u32 = 0;
    
    for (msdf_data) |byte| {
        min_val = @min(min_val, byte);
        max_val = @max(max_val, byte);
        sum += byte;
    }
    
    const avg = @as(f32, @floatFromInt(sum)) / @as(f32, @floatFromInt(msdf_data.len));
    
    std.debug.print("  Data range: {} to {} (avg: {d:.1})\n", .{min_val, max_val, avg});
    
    // MSDF should have variation
    try std.testing.expect(max_val > min_val);
    try std.testing.expect(avg > 10.0 and avg < 245.0);
}

test "MSDF generation - multiple glyphs" {
    const allocator = std.testing.allocator;
    
    const font_path = "assets/fonts/Inter-Regular.ttf";
    const font_data = std.fs.cwd().readFileAlloc(allocator, font_path, 10 * 1024 * 1024) catch {
        return error.SkipZigTest;
    };
    defer allocator.free(font_data);
    
    var parser = try ttf_parser.TTFParser.init(allocator, font_data);
    defer parser.deinit();
    
    const test_chars = "ABCabc123";
    std.debug.print("\nTesting MSDF generation for: {s}\n", .{test_chars});
    
    var generator = msdf_gen.MSDFGenerator.init(32, 32, 4.0);
    
    for (test_chars) |char| {
        const glyph_idx = try parser.getGlyphIndex(@intCast(char));
        if (glyph_idx == 0) continue;
        
        var outline = try parser.getGlyphOutline(glyph_idx);
        defer outline.deinit(allocator);
        
        if (outline.contours.len == 0) continue;
        
        const msdf_data = try generator.generateMSDF(allocator, outline, 0.05);
        defer allocator.free(msdf_data);
        
        // Quick stats
        var sum: u32 = 0;
        for (msdf_data) |byte| sum += byte;
        const avg = @as(f32, @floatFromInt(sum)) / @as(f32, @floatFromInt(msdf_data.len));
        
        std.debug.print("  '{c}': {} bytes, avg={d:.1}\n", .{char, msdf_data.len, avg});
    }
}

test "MSDF generation - point inside/outside" {
    const allocator = std.testing.allocator;
    
    const font_path = "assets/fonts/Inter-Regular.ttf";
    const font_data = std.fs.cwd().readFileAlloc(allocator, font_path, 10 * 1024 * 1024) catch {
        return error.SkipZigTest;
    };
    defer allocator.free(font_data);
    
    var parser = try ttf_parser.TTFParser.init(allocator, font_data);
    defer parser.deinit();
    
    // Test with 'O' which has a clear inside/outside
    const glyph_idx = try parser.getGlyphIndex('O');
    var outline = try parser.getGlyphOutline(glyph_idx);
    defer outline.deinit(allocator);
    
    std.debug.print("\nTesting inside/outside for 'O':\n", .{});
    std.debug.print("  Bounds: ({d:.1}, {d:.1}) to ({d:.1}, {d:.1})\n", .{
        outline.xmin, outline.ymin, outline.xmax, outline.ymax
    });
    
    const scale = 1.0;
    const cx = (outline.xmin + outline.xmax) / 2.0;
    const cy = (outline.ymin + outline.ymax) / 2.0;
    
    // Point in center should be inside
    const inside = msdf_gen.isPointInside(outline, cx * scale, cy * scale, scale);
    std.debug.print("  Center point ({d:.1}, {d:.1}): {s}\n", .{cx, cy, if (inside) "inside" else "outside"});
    
    // Point far outside
    const outside = msdf_gen.isPointInside(outline, -1000.0, -1000.0, scale);
    std.debug.print("  Far point (-1000, -1000): {s}\n", .{if (outside) "inside" else "outside"});
    
    // For 'O', center should be inside, far point should be outside
    try std.testing.expect(inside);
    try std.testing.expect(!outside);
}

