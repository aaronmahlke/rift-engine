const std = @import("std");
const freetype = @import("freetype.zig");
const AtlasPacker = @import("atlas_packer.zig").AtlasPacker;

/// FreeType font baker - renders glyphs to atlas using FreeType
pub const FreeTypeBaker = struct {
    allocator: std.mem.Allocator,
    freetype: freetype.FreeType,
    face: freetype.Face,
    pixel_size: u32,

    pub fn init(allocator: std.mem.Allocator, font_data: []const u8, pixel_size: u32) !FreeTypeBaker {
        var ft = try freetype.FreeType.init();
        errdefer ft.deinit();

        var face = try ft.loadFace(font_data);
        errdefer face.deinit();

        try face.setPixelSize(pixel_size, pixel_size);

        return FreeTypeBaker{
            .allocator = allocator,
            .freetype = ft,
            .face = face,
            .pixel_size = pixel_size,
        };
    }

    pub fn deinit(self: *FreeTypeBaker) void {
        self.face.deinit();
        self.freetype.deinit();
    }

    /// Bake a charset into a grayscale atlas
    pub fn bake(self: *FreeTypeBaker, charset: []const u32) !BakedFont {
        // Calculate atlas size (start with 2048x2048, can grow if needed)
        const initial_atlas_size: u32 = 2048;
        var packer = AtlasPacker.init(self.allocator, initial_atlas_size, initial_atlas_size);
        defer packer.deinit();

        // Allocate atlas pixels (grayscale, 1 byte per pixel)
        const atlas_pixels = try self.allocator.alloc(u8, initial_atlas_size * initial_atlas_size);
        errdefer self.allocator.free(atlas_pixels);
        @memset(atlas_pixels, 0); // Clear to black

        // Allocate glyph metadata
        var glyph_metadata = try std.ArrayList(GlyphMetrics).initCapacity(self.allocator, charset.len);
        errdefer glyph_metadata.deinit(self.allocator);

        // Bake each glyph
        for (charset) |char_code| {
            // Load and render glyph
            self.face.loadGlyph(char_code) catch |err| {
                std.log.warn("Failed to load glyph {}: {}", .{ char_code, err });
                continue;
            };

            const bitmap = self.face.renderGlyph() catch |err| {
                std.log.warn("Failed to render glyph {}: {}", .{ char_code, err });
                continue;
            };

            const metrics = self.face.getGlyphMetrics();

            // Pack glyph into atlas (with 2px padding to prevent bleeding)
            const padding: u32 = 2;
            const rect = try packer.pack(metrics.width + padding * 2, metrics.height + padding * 2);
            if (rect == null) {
                std.log.err("Atlas full! Cannot fit glyph {}", .{char_code});
                return error.AtlasFull;
            }

            const packed_rect = rect.?;

            // Copy glyph bitmap to atlas
            var y: u32 = 0;
            while (y < metrics.height) : (y += 1) {
                const src_offset = y * @as(u32, @intCast(bitmap.pitch));
                const dst_x = packed_rect.x + padding;
                const dst_y = packed_rect.y + padding + y;
                const dst_offset = dst_y * initial_atlas_size + dst_x;

                const src_slice = bitmap.buffer[src_offset..][0..metrics.width];
                const dst_slice = atlas_pixels[dst_offset..][0..metrics.width];
                @memcpy(dst_slice, src_slice);
            }

            // Store glyph metadata
            try glyph_metadata.append(self.allocator, GlyphMetrics{
                .unicode = char_code,
                .atlas_x = @floatFromInt(packed_rect.x + padding),
                .atlas_y = @floatFromInt(packed_rect.y + padding),
                .atlas_width = @floatFromInt(metrics.width),
                .atlas_height = @floatFromInt(metrics.height),
                .bearing_x = @floatFromInt(metrics.bearing_x),
                .bearing_y = @floatFromInt(metrics.bearing_y),
                .advance = @floatFromInt(metrics.advance),
            });
        }

        // Get font metrics
        const font_metrics = self.face.getFontMetrics(self.pixel_size);

        return BakedFont{
            .atlas_pixels = atlas_pixels,
            .atlas_width = initial_atlas_size,
            .atlas_height = initial_atlas_size,
            .glyphs = try glyph_metadata.toOwnedSlice(self.allocator),
            .line_height = font_metrics.line_height,
            .ascent = font_metrics.ascent,
            .descent = font_metrics.descent,
            .units_per_em = font_metrics.units_per_em,
        };
    }
};

/// Baked font with grayscale atlas
pub const BakedFont = struct {
    atlas_pixels: []u8, // Grayscale (1 channel)
    atlas_width: u32,
    atlas_height: u32,
    glyphs: []GlyphMetrics,
    line_height: f32,
    ascent: f32,
    descent: f32,
    units_per_em: u32,

    pub fn deinit(self: *BakedFont, allocator: std.mem.Allocator) void {
        allocator.free(self.atlas_pixels);
        allocator.free(self.glyphs);
    }

    /// Find glyph by unicode
    pub fn findGlyph(self: *const BakedFont, unicode: u32) ?GlyphMetrics {
        for (self.glyphs) |glyph| {
            if (glyph.unicode == unicode) {
                return glyph;
            }
        }
        return null;
    }
};

/// Glyph metrics (in pixels, for rasterized fonts)
pub const GlyphMetrics = struct {
    unicode: u32,
    atlas_x: f32,
    atlas_y: f32,
    atlas_width: f32,
    atlas_height: f32,
    bearing_x: f32,
    bearing_y: f32,
    advance: f32,
};


