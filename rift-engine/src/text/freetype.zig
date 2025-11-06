const std = @import("std");

// FreeType C API bindings
pub const c = @cImport({
    @cInclude("ft2build.h");
    @cInclude("freetype/freetype.h");
    @cInclude("freetype/ftglyph.h");
});

/// FreeType library instance
pub const FreeType = struct {
    library: c.FT_Library,

    pub fn init() !FreeType {
        var library: c.FT_Library = undefined;
        const err = c.FT_Init_FreeType(&library);
        if (err != 0) {
            return error.FreeTypeInitFailed;
        }
        return FreeType{ .library = library };
    }

    pub fn deinit(self: *FreeType) void {
        _ = c.FT_Done_FreeType(self.library);
    }

    /// Load a font face from memory
    pub fn loadFace(self: *FreeType, font_data: []const u8) !Face {
        var face: c.FT_Face = undefined;
        const err = c.FT_New_Memory_Face(
            self.library,
            font_data.ptr,
            @intCast(font_data.len),
            0, // face_index
            &face,
        );
        if (err != 0) {
            return error.FaceLoadFailed;
        }
        return Face{ .face = face };
    }
};

/// Font face
pub const Face = struct {
    face: c.FT_Face,

    pub fn deinit(self: *Face) void {
        _ = c.FT_Done_Face(self.face);
    }

    /// Set pixel size for rendering
    pub fn setPixelSize(self: *Face, pixel_width: u32, pixel_height: u32) !void {
        const err = c.FT_Set_Pixel_Sizes(self.face, pixel_width, pixel_height);
        if (err != 0) {
            return error.SetPixelSizeFailed;
        }
    }

    /// Load a glyph by character code
    pub fn loadGlyph(self: *Face, char_code: u32) !void {
        const glyph_index = c.FT_Get_Char_Index(self.face, char_code);
        if (glyph_index == 0) {
            return error.GlyphNotFound;
        }

        // Use FT_LOAD_TARGET_LIGHT for better hinting (aligns glyphs to pixel grid)
        const err = c.FT_Load_Glyph(self.face, glyph_index, c.FT_LOAD_TARGET_LIGHT);
        if (err != 0) {
            return error.LoadGlyphFailed;
        }
    }

    /// Render the currently loaded glyph to a bitmap
    pub fn renderGlyph(self: *Face) !Bitmap {
        const err = c.FT_Render_Glyph(self.face.*.glyph, c.FT_RENDER_MODE_NORMAL);
        if (err != 0) {
            return error.RenderGlyphFailed;
        }

        const bitmap = &self.face.*.glyph.*.bitmap;
        const buffer_size = @as(usize, @intCast(bitmap.rows)) * @as(usize, @intCast(@abs(bitmap.pitch)));

        // Handle glyphs with no pixels (e.g., space)
        const buffer_slice = if (bitmap.buffer != null and buffer_size > 0)
            bitmap.buffer[0..buffer_size]
        else
            &[_]u8{}; // Empty slice for glyphs with no visual representation

        return Bitmap{
            .buffer = buffer_slice,
            .width = bitmap.width,
            .height = bitmap.rows,
            .pitch = bitmap.pitch,
        };
    }

    /// Get metrics for the currently loaded glyph
    pub fn getGlyphMetrics(self: *Face) GlyphMetrics {
        const glyph = self.face.*.glyph;
        return GlyphMetrics{
            .width = @intCast(glyph.*.bitmap.width),
            .height = @intCast(glyph.*.bitmap.rows),
            .bearing_x = @intCast(@divTrunc(glyph.*.metrics.horiBearingX, 64)),
            .bearing_y = @intCast(@divTrunc(glyph.*.metrics.horiBearingY, 64)),
            .advance = @intCast(@divTrunc(glyph.*.metrics.horiAdvance, 64)),
        };
    }

    /// Get font metrics
    pub fn getFontMetrics(self: *Face, pixel_size: u32) FontMetrics {
        const scale = @as(f32, @floatFromInt(pixel_size)) / @as(f32, @floatFromInt(self.face.*.units_per_EM));
        return FontMetrics{
            .ascent = @as(f32, @floatFromInt(self.face.*.ascender)) * scale,
            .descent = @as(f32, @floatFromInt(self.face.*.descender)) * scale,
            .line_height = @as(f32, @floatFromInt(self.face.*.height)) * scale,
            .units_per_em = @intCast(self.face.*.units_per_EM),
        };
    }
};

/// Rendered glyph bitmap (grayscale)
pub const Bitmap = struct {
    buffer: []const u8,
    width: c_uint,
    height: c_uint,
    pitch: c_int,
};

/// Glyph metrics (in pixels)
pub const GlyphMetrics = struct {
    width: u32,
    height: u32,
    bearing_x: i32,
    bearing_y: i32,
    advance: i32,
};

/// Font metrics
pub const FontMetrics = struct {
    ascent: f32,
    descent: f32,
    line_height: f32,
    units_per_em: u32,
};
