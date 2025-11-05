const std = @import("std");
const Texture = @import("../vulkan/texture.zig").Texture;
const font_cache = @import("font_cache.zig");
const font_baker = @import("font_baker.zig");
const freetype_baker = @import("freetype_baker.zig");

/// Glyph metrics for a single character
pub const Glyph = struct {
    unicode: u32,

    // Atlas coordinates (pixels)
    atlas_x: f32,
    atlas_y: f32,
    atlas_width: f32,
    atlas_height: f32,

    // Plane bounds (relative to baseline)
    plane_left: f32,
    plane_bottom: f32,
    plane_right: f32,
    plane_top: f32,

    // Layout metrics
    advance: f32,
};

/// Font atlas with MSDF texture and glyph metrics
pub const Font = struct {
    allocator: std.mem.Allocator,
    atlas_texture: Texture,
    glyphs: std.AutoHashMap(u32, Glyph),
    atlas_width: f32,
    atlas_height: f32,
    line_height: f32,
    ascent: f32, // Distance from baseline to top of capitals (normalized)
    descent: f32, // Distance from baseline to bottom of descenders (normalized, typically negative)
    px_range: f32, // MSDF pixel range

    pub fn deinit(self: *Font, device: anytype) void {
        self.atlas_texture.deinit(device);
        self.glyphs.deinit();
    }

    /// Get glyph by character code
    pub fn getGlyph(self: *const Font, char: u32) ?Glyph {
        return self.glyphs.get(char);
    }

    /// Calculate UV coordinates for a glyph
    pub fn getGlyphUVs(self: *const Font, glyph: Glyph) [4]f32 {
        const uv0 = glyph.atlas_x / self.atlas_width;
        const uv1 = glyph.atlas_y / self.atlas_height;
        const uv2 = (glyph.atlas_x + glyph.atlas_width) / self.atlas_width;
        const uv3 = (glyph.atlas_y + glyph.atlas_height) / self.atlas_height;

        return .{ uv0, uv1, uv2, uv3 };
    }
};

/// Load font from MSDF atlas image and JSON metrics
pub fn loadFont(
    allocator: std.mem.Allocator,
    device: anytype,
    physical_device: anytype,
    command_pool: anytype,
    queue: anytype,
    atlas_path: []const u8,
    metrics_path: []const u8,
) !Font {
    // Load atlas texture
    const texture = @import("../vulkan/texture.zig");
    const atlas_texture = try texture.loadFromPNG(
        allocator,
        device,
        physical_device,
        command_pool,
        queue,
        atlas_path,
    );
    errdefer atlas_texture.deinit(device);

    // Parse JSON metrics
    const metrics_file = try std.fs.cwd().openFile(metrics_path, .{});
    defer metrics_file.close();

    const file_size = (try metrics_file.stat()).size;
    const json_data = try allocator.alloc(u8, file_size);
    defer allocator.free(json_data);

    _ = try metrics_file.readAll(json_data);

    var parsed = try std.json.parseFromSlice(std.json.Value, allocator, json_data, .{});
    defer parsed.deinit();

    const root = parsed.value.object;

    // Get atlas dimensions
    const atlas_obj = root.get("atlas").?.object;
    const atlas_width = @as(f32, @floatFromInt(atlas_obj.get("width").?.integer));
    const atlas_height = @as(f32, @floatFromInt(atlas_obj.get("height").?.integer));

    // Get font metrics
    const metrics = root.get("metrics").?.object;
    const line_height = @as(f32, @floatFromInt(metrics.get("lineHeight").?.integer));

    // Get distance field range
    var px_range: f32 = 4.0; // Default
    if (atlas_obj.get("distanceRange")) |range| {
        px_range = @as(f32, @floatFromInt(range.integer));
    }

    // Parse glyphs
    var glyphs = std.AutoHashMap(u32, Glyph).init(allocator);
    errdefer glyphs.deinit();

    const glyphs_array = root.get("glyphs").?.array;
    for (glyphs_array.items) |glyph_value| {
        const glyph_obj = glyph_value.object;

        const unicode = @as(u32, @intCast(glyph_obj.get("unicode").?.integer));

        // Get atlas bounds
        const atlas_bounds = glyph_obj.get("atlasBounds").?.object;
        const atlas_x = @as(f32, @floatCast(atlas_bounds.get("left").?.float));
        const atlas_y = @as(f32, @floatCast(atlas_bounds.get("top").?.float));
        const atlas_right = @as(f32, @floatCast(atlas_bounds.get("right").?.float));
        const atlas_bottom = @as(f32, @floatCast(atlas_bounds.get("bottom").?.float));

        // Get plane bounds
        const plane_bounds = glyph_obj.get("planeBounds").?.object;
        const plane_left = @as(f32, @floatCast(plane_bounds.get("left").?.float));
        const plane_bottom = @as(f32, @floatCast(plane_bounds.get("bottom").?.float));
        const plane_right = @as(f32, @floatCast(plane_bounds.get("right").?.float));
        const plane_top = @as(f32, @floatCast(plane_bounds.get("top").?.float));

        // Get advance
        const advance = @as(f32, @floatCast(glyph_obj.get("advance").?.float));

        const glyph = Glyph{
            .unicode = unicode,
            .atlas_x = atlas_x,
            .atlas_y = atlas_y,
            .atlas_width = atlas_right - atlas_x,
            .atlas_height = atlas_bottom - atlas_y,
            .plane_left = plane_left,
            .plane_bottom = plane_bottom,
            .plane_right = plane_right,
            .plane_top = plane_top,
            .advance = advance,
        };

        try glyphs.put(unicode, glyph);
    }

    std.log.info("Loaded font with {} glyphs from {s}", .{ glyphs.count(), atlas_path });

    return Font{
        .allocator = allocator,
        .atlas_texture = atlas_texture,
        .glyphs = glyphs,
        .atlas_width = atlas_width,
        .atlas_height = atlas_height,
        .line_height = line_height,
        .px_range = px_range,
    };
}

/// Measure text dimensions in pixels
pub fn measureText(font: *const Font, text: []const u8, scale: f32) [2]f32 {
    var width: f32 = 0;
    const max_height: f32 = font.line_height * scale;

    var iter = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (iter.nextCodepoint()) |codepoint| {
        if (font.getGlyph(codepoint)) |glyph| {
            width += glyph.advance * scale;
        }
    }

    return .{ width, max_height };
}

/// Load font from TTF file using runtime MSDF generation
pub fn loadFontFromTTF(
    allocator: std.mem.Allocator,
    device: anytype,
    physical_device: anytype,
    command_pool: anytype,
    queue: anytype,
    ttf_path: []const u8,
    charset: ?[]const u8,
) !Font {
    // Initialize font cache
    var cache = try font_cache.FontCache.init(allocator, .{});
    defer cache.deinit();

    // Load and bake font
    var baked = try cache.loadFont(ttf_path, charset);
    defer baked.deinit();

    // Debug: Check atlas data
    std.log.info("Atlas size: {}x{}, pixels: {} bytes", .{ baked.atlas_width, baked.atlas_height, baked.atlas_pixels.len });
    if (baked.atlas_pixels.len > 0) {
        var non_zero: usize = 0;
        for (baked.atlas_pixels) |pixel| {
            if (pixel > 0) non_zero += 1;
        }
        std.log.info("Non-zero pixels: {}/{} ({d:.1}%)", .{ non_zero, baked.atlas_pixels.len, @as(f32, @floatFromInt(non_zero)) * 100.0 / @as(f32, @floatFromInt(baked.atlas_pixels.len)) });

        // Show first few pixels
        const show_count = @min(30, baked.atlas_pixels.len);
        std.log.info("First {} pixels: {any}", .{ show_count, baked.atlas_pixels[0..show_count] });

        // Sample middle of first glyph (should be inside character)
        if (baked.glyphs.len > 0) {
            const g0 = baked.glyphs[0];
            const mid_x = g0.atlas_x + g0.width / 2;
            const mid_y = g0.atlas_y + g0.height / 2;
            const pixel_offset = (mid_y * baked.atlas_width + mid_x) * 3;
            if (pixel_offset + 2 < baked.atlas_pixels.len) {
                std.log.info("Middle of first glyph (pos {},{}) RGB: ({}, {}, {})", .{ mid_x, mid_y, baked.atlas_pixels[pixel_offset], baked.atlas_pixels[pixel_offset + 1], baked.atlas_pixels[pixel_offset + 2] });
            }
        }
    }

    // Upload atlas to GPU
    const texture_mod = @import("../vulkan/texture.zig");
    const atlas_texture = try texture_mod.loadFromMemory(
        allocator,
        device,
        physical_device,
        command_pool,
        queue,
        baked.atlas_pixels,
        baked.atlas_width,
        baked.atlas_height,
    );
    errdefer atlas_texture.deinit(device);

    // Convert glyphs to Font format
    var glyphs = std.AutoHashMap(u32, Glyph).init(allocator);
    errdefer glyphs.deinit();

    const atlas_width_f = @as(f32, @floatFromInt(baked.atlas_width));
    const atlas_height_f = @as(f32, @floatFromInt(baked.atlas_height));
    const units_per_em_f = @as(f32, @floatFromInt(baked.units_per_em));

    for (baked.glyphs) |glyph_meta| {
        // Calculate plane bounds (in pixels at font's natural size)
        // These are relative to the baseline
        const scale = 1.0 / units_per_em_f;

        const glyph = Glyph{
            .unicode = glyph_meta.codepoint,
            .atlas_x = @floatFromInt(glyph_meta.atlas_x),
            .atlas_y = @floatFromInt(glyph_meta.atlas_y),
            .atlas_width = @floatFromInt(glyph_meta.width),
            .atlas_height = @floatFromInt(glyph_meta.height),
            .plane_left = glyph_meta.plane_left * scale,
            .plane_bottom = glyph_meta.plane_bottom * scale,
            .plane_right = glyph_meta.plane_right * scale,
            .plane_top = glyph_meta.plane_top * scale,
            .advance = glyph_meta.advance_width * scale,
        };

        try glyphs.put(glyph_meta.codepoint, glyph);
    }

    std.log.info("Loaded font with {} glyphs", .{glyphs.count()});
    if (glyphs.count() > 0) {
        var iter = glyphs.iterator();
        var count: usize = 0;
        while (iter.next()) |entry| {
            if (count < 5) {
                std.log.info("  Glyph {}: '{c}' atlas=({d:.0},{d:.0}) size={d:.0}x{d:.0}", .{ count, @as(u8, @intCast(entry.key_ptr.*)), entry.value_ptr.atlas_x, entry.value_ptr.atlas_y, entry.value_ptr.atlas_width, entry.value_ptr.atlas_height });
            }
            count += 1;
        }
    }

    // Calculate font metrics (normalized by units_per_em)
    const ascent_f = @as(f32, @floatFromInt(baked.ascent));
    const descent_f = @as(f32, @floatFromInt(baked.descent));
    const ascent = ascent_f / units_per_em_f;
    const descent = descent_f / units_per_em_f;
    const line_height = (ascent_f - descent_f) / units_per_em_f;

    return Font{
        .allocator = allocator,
        .atlas_texture = atlas_texture,
        .glyphs = glyphs,
        .atlas_width = atlas_width_f,
        .atlas_height = atlas_height_f,
        .line_height = line_height,
        .ascent = ascent,
        .descent = descent,
        .px_range = 2.0, // Match our MSDF generation (updated to 2.0)
    };
}

/// Load font from TTF using FreeType (rasterized at specific pixel size)
pub fn loadFontFreeType(
    allocator: std.mem.Allocator,
    device: anytype,
    physical_device: anytype,
    command_pool: anytype,
    queue: anytype,
    font_path: []const u8,
    pixel_size: u32,
) !Font {
    // Initialize font cache
    var cache = try font_cache.FontCache.init(allocator, .{});
    defer cache.deinit();

    // Load font with FreeType
    const baked = try cache.loadFontFreeType(font_path, pixel_size, null);

    // Upload grayscale atlas to GPU (R8_UNORM format)
    const texture_mod = @import("../vulkan/texture.zig");
    const atlas_texture = try texture_mod.createFromPixels(
        device,
        physical_device,
        command_pool,
        queue,
        baked.atlas_pixels,
        baked.atlas_width,
        baked.atlas_height,
        @import("../c.zig").VK_FORMAT_R8_UNORM,
    );
    errdefer atlas_texture.deinit(device);

    // Convert glyphs to Font format
    var glyphs = std.AutoHashMap(u32, Glyph).init(allocator);
    errdefer glyphs.deinit();

    const atlas_width_f = @as(f32, @floatFromInt(baked.atlas_width));
    const atlas_height_f = @as(f32, @floatFromInt(baked.atlas_height));

    // For FreeType fonts, metrics are already in pixels at the rendered size
    // We need to normalize them to a 0-1 scale based on pixel_size
    const pixel_size_f = @as(f32, @floatFromInt(pixel_size));

    for (baked.glyphs) |glyph_meta| {
        const glyph = Glyph{
            .unicode = glyph_meta.unicode,
            .atlas_x = glyph_meta.atlas_x,
            .atlas_y = glyph_meta.atlas_y,
            .atlas_width = glyph_meta.atlas_width,
            .atlas_height = glyph_meta.atlas_height,
            // Plane bounds: normalize by pixel size for consistent scaling
            .plane_left = glyph_meta.bearing_x / pixel_size_f,
            .plane_bottom = -(glyph_meta.atlas_height - glyph_meta.bearing_y) / pixel_size_f,
            .plane_right = (glyph_meta.bearing_x + glyph_meta.atlas_width) / pixel_size_f,
            .plane_top = glyph_meta.bearing_y / pixel_size_f,
            .advance = glyph_meta.advance / pixel_size_f,
        };

        try glyphs.put(glyph_meta.unicode, glyph);
    }

    std.log.info("Loaded FreeType font with {} glyphs at {}px", .{ glyphs.count(), pixel_size });

    return Font{
        .allocator = allocator,
        .atlas_texture = atlas_texture,
        .glyphs = glyphs,
        .atlas_width = atlas_width_f,
        .atlas_height = atlas_height_f,
        .line_height = baked.line_height / pixel_size_f,
        .ascent = baked.ascent / pixel_size_f,
        .descent = baked.descent / pixel_size_f,
        .px_range = 0.0, // FreeType fonts don't use distance fields
    };
}
