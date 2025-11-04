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
                });
                continue;
            }
            
            // Pack into atlas
            const rect = try packer.pack(self.glyph_size, self.glyph_size);
            if (rect == null) {
                return error.AtlasFull;
            }
            
            // Calculate scale to fit glyph into allocated space
            const glyph_width = outline.xmax - outline.xmin;
            const glyph_height = outline.ymax - outline.ymin;
            const scale_x = @as(f32, @floatFromInt(self.glyph_size)) / glyph_width;
            const scale_y = @as(f32, @floatFromInt(self.glyph_size)) / glyph_height;
            const scale = @min(scale_x, scale_y) * 0.8; // Leave padding
            
            // Generate MSDF for this glyph
            var generator = msdf_gen.MSDFGenerator.init(self.glyph_size, self.glyph_size, self.range);
            const msdf_data = try generator.generateMSDF(self.allocator, outline, scale);
            defer self.allocator.free(msdf_data);
            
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
    bounds_xmin: f32,
    bounds_ymin: f32,
    bounds_xmax: f32,
    bounds_ymax: f32,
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

