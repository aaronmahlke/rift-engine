const std = @import("std");
const ttf_parser = @import("ttf_parser.zig");
const msdf_gen = @import("msdf_gen.zig");
const atlas_packer = @import("atlas_packer.zig");

/// Bakes a font into an MSDF atlas
pub const FontBaker = struct {
    allocator: std.mem.Allocator,
    parser: ttf_parser.TTFParser,
    glyph_size: u32,  // Size of each glyph in pixels
    range: f32,        // MSDF range in pixels
    
    pub fn init(allocator: std.mem.Allocator, font_data: []const u8, glyph_size: u32, range: f32) !FontBaker {
        const parser = try ttf_parser.TTFParser.init(allocator, font_data);
        
        return FontBaker{
            .allocator = allocator,
            .parser = parser,
            .glyph_size = glyph_size,
            .range = range,
        };
    }
    
    pub fn deinit(self: *FontBaker) void {
        self.parser.deinit();
    }
    
    /// Bake a set of characters into an atlas
    pub fn bake(self: *FontBaker, charset: []const u32) !BakedFont {
        // Estimate atlas size needed
        const num_glyphs = charset.len;
        const glyphs_per_row = @as(u32, @intFromFloat(@ceil(@sqrt(@as(f32, @floatFromInt(num_glyphs))))));
        const atlas_width = glyphs_per_row * self.glyph_size;
        const atlas_height = @as(u32, @intCast(((num_glyphs + glyphs_per_row - 1) / glyphs_per_row))) * self.glyph_size;
        
        // Round up to power of 2 for better GPU compatibility
        const final_width = std.math.ceilPowerOfTwo(u32, atlas_width) catch return error.AtlasTooLarge;
        const final_height = std.math.ceilPowerOfTwo(u32, atlas_height) catch return error.AtlasTooLarge;
        
        std.debug.print("Baking font atlas: {}x{} for {} glyphs\n", .{final_width, final_height, num_glyphs});
        
        // Initialize atlas packer
        var packer = atlas_packer.AtlasPacker.init(self.allocator, final_width, final_height);
        defer packer.deinit();
        
        // Allocate atlas pixel data (RGB)
        const atlas_pixels = try self.allocator.alloc(u8, final_width * final_height * 3);
        errdefer self.allocator.free(atlas_pixels);
        @memset(atlas_pixels, 0);
        
        // Allocate glyph metadata
        var glyph_metadata = try std.ArrayList(GlyphMetadata).initCapacity(self.allocator, charset.len);
        errdefer glyph_metadata.deinit(self.allocator);
        
        // Process each character
        for (charset) |codepoint| {
            const glyph_idx = try self.parser.getGlyphIndex(codepoint);
            if (glyph_idx == 0) {
                std.debug.print("Warning: No glyph for codepoint {}\n", .{codepoint});
                continue;
            }
            
            var outline = self.parser.getGlyphOutline(glyph_idx) catch |err| {
                if (err == error.CompositeGlyphNotSupported) {
                    std.debug.print("Warning: Skipping composite glyph for codepoint {} ('{c}')\n", .{codepoint, @as(u8, @intCast(codepoint))});
                    continue;
                }
                return err;
            };
            defer outline.deinit(self.allocator);
            
            // Skip empty glyphs (like space)
            if (outline.contours.len == 0) {
                try glyph_metadata.append(self.allocator, GlyphMetadata{
                    .codepoint = codepoint,
                    .glyph_index = glyph_idx,
                    .atlas_x = 0,
                    .atlas_y = 0,
                    .width = 0,
                    .height = 0,
                    .advance_width = outline.advance_width,
                    .left_side_bearing = outline.advance_width, // Approximate
                    .bounds_xmin = 0,
                    .bounds_ymin = 0,
                    .bounds_xmax = 0,
                    .bounds_ymax = 0,
                    .plane_left = 0,
                    .plane_bottom = 0,
                    .plane_right = 0,
                    .plane_top = 0,
                });
                continue;
            }
            
            // Calculate scale and actual size needed for this glyph
            const glyph_width = outline.xmax - outline.xmin;
            const glyph_height = outline.ymax - outline.ymin;
            
            // Calculate how much space we need in the atlas (including range padding)
            const scale_x = @as(f32, @floatFromInt(self.glyph_size)) / glyph_width;
            const scale_y = @as(f32, @floatFromInt(self.glyph_size)) / glyph_height;
            const base_scale = @min(scale_x, scale_y) * 0.8; // Leave padding
            
            // Compute actual pixel dimensions for this glyph
            const box = computeGlyphBox(
                outline.xmin,
                outline.ymin,
                outline.xmax,
                outline.ymax,
                base_scale,
                self.range,
            );
            
            // Pack with actual size needed
            const rect = try packer.pack(box.width, box.height);
            if (rect == null) {
                return error.AtlasFull;
            }
            
            const scale = box.scale;
            
            // Apply edge coloring for MSDF
            const edge_coloring = @import("edge_coloring.zig");
            try edge_coloring.edgeColoringSimple(self.allocator, &outline, 3.0, 0); // 3.0 radians (~172 degrees), seed=0
            
            // Debug: Check edge coloring for first glyph
            if (glyph_metadata.items.len == 0) {
                std.debug.print("Edge coloring for first glyph (U+{X}):\n", .{codepoint});
                for (outline.contours, 0..) |contour, ci| {
                    var color_counts = [_]u32{0} ** 8;
                    for (contour.points) |point| {
                        color_counts[@intFromEnum(point.edge_color)] += 1;
                    }
                    std.debug.print("  Contour {}: {} points, colors: R={} G={} B={} C={} M={} Y={} W={}\n", 
                        .{ci, contour.points.len, 
                          color_counts[@intFromEnum(ttf_parser.EdgeColor.RED)],
                          color_counts[@intFromEnum(ttf_parser.EdgeColor.GREEN)],
                          color_counts[@intFromEnum(ttf_parser.EdgeColor.BLUE)],
                          color_counts[@intFromEnum(ttf_parser.EdgeColor.CYAN)],
                          color_counts[@intFromEnum(ttf_parser.EdgeColor.MAGENTA)],
                          color_counts[@intFromEnum(ttf_parser.EdgeColor.YELLOW)],
                          color_counts[@intFromEnum(ttf_parser.EdgeColor.WHITE)]});
                }
            }
            
            // Generate MSDF for this glyph
            // The range should be in the same units as the distances (pixels in scaled space)
            var generator = msdf_gen.MSDFGenerator.init(self.glyph_size, self.glyph_size, self.range);
            const msdf_data = try generator.generateMSDF(self.allocator, outline, scale);
            defer self.allocator.free(msdf_data);
            
            // Debug: Check pixel values for first glyph
            if (glyph_metadata.items.len == 0) {
                var sample_count: u32 = 0;
                var sum_r: u32 = 0;
                var sum_g: u32 = 0;
                var sum_b: u32 = 0;
                const sample_step = 4;
                var sy: u32 = 0;
                while (sy < self.glyph_size) : (sy += sample_step) {
                    var sx: u32 = 0;
                    while (sx < self.glyph_size) : (sx += sample_step) {
                        const idx = (sy * self.glyph_size + sx) * 3;
                        sum_r += msdf_data[idx + 0];
                        sum_g += msdf_data[idx + 1];
                        sum_b += msdf_data[idx + 2];
                        sample_count += 1;
                    }
                }
                const avg_r = @as(f32, @floatFromInt(sum_r)) / @as(f32, @floatFromInt(sample_count));
                const avg_g = @as(f32, @floatFromInt(sum_g)) / @as(f32, @floatFromInt(sample_count));
                const avg_b = @as(f32, @floatFromInt(sum_b)) / @as(f32, @floatFromInt(sample_count));
                std.debug.print("First glyph '{}' (U+{X}): avg pixel values R={d:.1} G={d:.1} B={d:.1}, scale={d:.3}, glyph_size={}, range={d}\n", 
                    .{@as(u8, @intCast(codepoint)), codepoint, avg_r, avg_g, avg_b, scale, self.glyph_size, self.range});
            }
            
            // Copy MSDF data into atlas
            const r = rect.?;
            var y: u32 = 0;
            while (y < self.glyph_size) : (y += 1) {
                const atlas_y = r.y + y;
                const src_offset = y * self.glyph_size * 3;
                const dst_offset = (atlas_y * final_width + r.x) * 3;
                const row_size = self.glyph_size * 3;
                @memcpy(atlas_pixels[dst_offset..dst_offset + row_size], msdf_data[src_offset..src_offset + row_size]);
            }
            
            // Compute proper glyph box and plane bounds
            const box = computeGlyphBox(
                outline.xmin,
                outline.ymin,
                outline.xmax,
                outline.ymax,
                scale,
                self.range,
            );
            const plane = computePlaneBounds(
                outline.xmin,
                outline.ymin,
                outline.xmax,
                outline.ymax,
            );
            
            // Debug: Print box info for first glyph
            if (glyph_metadata.items.len == 0) {
                std.debug.print("Box for first glyph: translate=({d:.3},{d:.3}) size=({},{})\n", 
                    .{box.translate_x, box.translate_y, box.width, box.height});
                std.debug.print("Plane bounds: l={d:.3} b={d:.3} r={d:.3} t={d:.3}\n",
                    .{plane.left, plane.bottom, plane.right, plane.top});
            }
            
            // Store metadata
            try glyph_metadata.append(self.allocator, GlyphMetadata{
                .codepoint = codepoint,
                .glyph_index = glyph_idx,
                .atlas_x = r.x,
                .atlas_y = r.y,
                .width = self.glyph_size,
                .height = self.glyph_size,
                .advance_width = outline.advance_width,
                .left_side_bearing = outline.advance_width, // TODO: Get actual value from hmtx
                .bounds_xmin = outline.xmin,
                .bounds_ymin = outline.ymin,
                .bounds_xmax = outline.xmax,
                .bounds_ymax = outline.ymax,
                .plane_left = plane.left,
                .plane_bottom = plane.bottom,
                .plane_right = plane.right,
                .plane_top = plane.top,
            });
        }
        
        return BakedFont{
            .atlas_width = final_width,
            .atlas_height = final_height,
            .atlas_pixels = atlas_pixels,
            .glyphs = try glyph_metadata.toOwnedSlice(self.allocator),
            .units_per_em = self.parser.getUnitsPerEm(),
            .ascent = self.parser.getAscent(),
            .descent = self.parser.getDescent(),
            .allocator = self.allocator,
        };
    }
};

/// Glyph box transform information
pub const GlyphBox = struct {
    scale: f32,
    translate_x: f32,
    translate_y: f32,
    width: u32,
    height: u32,
};

/// Compute proper glyph box with translate offsets (matching msdf-atlas-gen behavior)
fn computeGlyphBox(
    xmin: f32,
    ymin: f32,
    xmax: f32,
    ymax: f32,
    scale: f32,
    range: f32,
) GlyphBox {
    // Expand bounds by range (distance field extends beyond edges)
    const l = xmin - range;
    const b = ymin - range;
    const r = xmax + range;
    const t = ymax + range;
    
    // Pixel-align Y-axis for baseline alignment
    const sb = @floor(scale * b - 0.5);
    const st = @ceil(scale * t + 0.5);
    const box_height = @as(u32, @intFromFloat(st - sb));
    const translate_y = -sb / scale;
    
    // Pixel-align X-axis  
    const sl = @floor(scale * l - 0.5);
    const sr = @ceil(scale * r + 0.5);
    const box_width = @as(u32, @intFromFloat(sr - sl));
    const translate_x = -sl / scale;
    
    return .{
        .scale = scale,
        .translate_x = translate_x,
        .translate_y = translate_y,
        .width = box_width,
        .height = box_height,
    };
}

/// Compute plane bounds from original font bounds (for rendering)
/// These are in font units and will be scaled when rendering
fn computePlaneBounds(
    xmin: f32,
    ymin: f32,
    xmax: f32,
    ymax: f32,
) struct { left: f32, bottom: f32, right: f32, top: f32 } {
    // Plane bounds are simply the glyph's bounding box in font units
    // The renderer will scale these appropriately
    return .{
        .left = xmin,
        .bottom = ymin,
        .right = xmax,
        .top = ymax,
    };
}

/// Metadata for a single glyph in the atlas
pub const GlyphMetadata = struct {
    codepoint: u32,
    glyph_index: u32,
    atlas_x: u32,
    atlas_y: u32,
    width: u32,
    height: u32,
    advance_width: f32,
    left_side_bearing: f32,
    
    // Raw bounds from font (for reference)
    bounds_xmin: f32,
    bounds_ymin: f32,
    bounds_xmax: f32,
    bounds_ymax: f32,
    
    // Plane bounds (for rendering, relative to baseline)
    plane_left: f32,
    plane_bottom: f32,
    plane_right: f32,
    plane_top: f32,
};

/// Result of baking a font
pub const BakedFont = struct {
    atlas_width: u32,
    atlas_height: u32,
    atlas_pixels: []u8,  // RGB data
    glyphs: []GlyphMetadata,
    units_per_em: u16,
    ascent: i16,
    descent: i16,
    allocator: std.mem.Allocator,
    
    pub fn deinit(self: *BakedFont) void {
        self.allocator.free(self.atlas_pixels);
        self.allocator.free(self.glyphs);
    }
    
    /// Find glyph metadata by codepoint
    pub fn findGlyph(self: *const BakedFont, codepoint: u32) ?*const GlyphMetadata {
        for (self.glyphs) |*glyph| {
            if (glyph.codepoint == codepoint) {
                return glyph;
            }
        }
        return null;
    }
};

