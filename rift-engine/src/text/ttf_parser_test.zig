const std = @import("std");
const ttf_parser = @import("ttf_parser.zig");

test "TTF parser - load Inter font" {
    const allocator = std.testing.allocator;
    
    // Load Inter-Regular.ttf
    const font_path = "assets/fonts/Inter-Regular.ttf";
    const font_data = std.fs.cwd().readFileAlloc(allocator, font_path, 10 * 1024 * 1024) catch |err| {
        std.debug.print("Failed to load font (this is OK if font doesn't exist yet): {}\n", .{err});
        return error.SkipZigTest;
    };
    defer allocator.free(font_data);
    
    var parser = try ttf_parser.TTFParser.init(allocator, font_data);
    defer parser.deinit();
    
    // Test basic metrics
    const units_per_em = parser.getUnitsPerEm();
    std.debug.print("Units per EM: {}\n", .{units_per_em});
    try std.testing.expect(units_per_em > 0);
    
    const ascent = parser.getAscent();
    const descent = parser.getDescent();
    std.debug.print("Ascent: {}, Descent: {}\n", .{ascent, descent});
    
    // Test glyph lookup
    const glyph_A = try parser.getGlyphIndex('A');
    std.debug.print("Glyph index for 'A': {}\n", .{glyph_A});
    try std.testing.expect(glyph_A > 0);
    
    const glyph_a = try parser.getGlyphIndex('a');
    std.debug.print("Glyph index for 'a': {}\n", .{glyph_a});
    try std.testing.expect(glyph_a > 0);
    
    // Test different glyphs
    try std.testing.expect(glyph_A != glyph_a);
    
    // Test glyph outline extraction
    var outline = try parser.getGlyphOutline(glyph_A);
    defer outline.deinit(allocator);
    
    std.debug.print("Glyph 'A' has {} contours\n", .{outline.contours.len});
    try std.testing.expect(outline.contours.len > 0);
    
    std.debug.print("Advance width: {d:.1}\n", .{outline.advance_width});
    std.debug.print("Bounds: ({d:.1}, {d:.1}) to ({d:.1}, {d:.1})\n", .{
        outline.xmin, outline.ymin, outline.xmax, outline.ymax
    });
    
    // Check that bounds are reasonable
    try std.testing.expect(outline.xmax > outline.xmin);
    try std.testing.expect(outline.ymax > outline.ymin);
    
    // Test multiple characters
    const test_chars = "Hello World! 123";
    for (test_chars) |char| {
        const glyph_idx = try parser.getGlyphIndex(@intCast(char));
        if (glyph_idx > 0) {
            var glyph_outline = try parser.getGlyphOutline(glyph_idx);
            defer glyph_outline.deinit(allocator);
            std.debug.print("Char '{c}': glyph={}, contours={}, advance={d:.1}\n", .{
                char, glyph_idx, glyph_outline.contours.len, glyph_outline.advance_width
            });
        }
    }
}

test "TTF parser - glyph contour points" {
    const allocator = std.testing.allocator;
    
    const font_path = "assets/fonts/Inter-Regular.ttf";
    const font_data = std.fs.cwd().readFileAlloc(allocator, font_path, 10 * 1024 * 1024) catch {
        return error.SkipZigTest;
    };
    defer allocator.free(font_data);
    
    var parser = try ttf_parser.TTFParser.init(allocator, font_data);
    defer parser.deinit();
    
    // Get outline for letter 'O' (should have 2 contours - outer and inner)
    const glyph_O = try parser.getGlyphIndex('O');
    var outline = try parser.getGlyphOutline(glyph_O);
    defer outline.deinit(allocator);
    
    std.debug.print("\nGlyph 'O' analysis:\n", .{});
    std.debug.print("  Contours: {}\n", .{outline.contours.len});
    
    for (outline.contours, 0..) |contour, i| {
        std.debug.print("  Contour {}: {} points\n", .{i, contour.points.len});
        
        var on_curve_count: u32 = 0;
        var off_curve_count: u32 = 0;
        
        for (contour.points) |point| {
            if (point.on_curve) {
                on_curve_count += 1;
            } else {
                off_curve_count += 1;
            }
        }
        
        std.debug.print("    On-curve: {}, Off-curve: {}\n", .{on_curve_count, off_curve_count});
        
        // Print first few points as sample
        const sample_count = @min(5, contour.points.len);
        std.debug.print("    First {} points:\n", .{sample_count});
        for (contour.points[0..sample_count]) |point| {
            std.debug.print("      ({d:.1}, {d:.1}) {s}\n", .{
                point.x, point.y, 
                if (point.on_curve) "on-curve" else "control"
            });
        }
    }
    
    // 'O' should have at least 1 contour
    try std.testing.expect(outline.contours.len >= 1);
}

