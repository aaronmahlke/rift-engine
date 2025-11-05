const std = @import("std");
const font_baker = @import("font_baker.zig");
pub const freetype_baker = @import("freetype_baker.zig");

/// Font cache configuration
pub const FontCacheConfig = struct {
    cache_dir: []const u8 = ".font_cache",
    default_glyph_size: u32 = 128,  // Increased from 64 for smoother curves
    default_range: f32 = 2.0,  // Distance field range in pixels (matching msdf-atlas-gen default)
    default_charset: []const u8 = 
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~",
};

/// Font cache for runtime font loading
pub const FontCache = struct {
    allocator: std.mem.Allocator,
    config: FontCacheConfig,
    cache_dir_path: []const u8,
    
    pub fn init(allocator: std.mem.Allocator, config: FontCacheConfig) !FontCache {
        // Ensure cache directory exists
        std.fs.cwd().makePath(config.cache_dir) catch |err| {
            if (err != error.PathAlreadyExists) {
                return err;
            }
        };
        
        const cache_dir_path = try std.fs.cwd().realpathAlloc(allocator, config.cache_dir);
        
        return FontCache{
            .allocator = allocator,
            .config = config,
            .cache_dir_path = cache_dir_path,
        };
    }
    
    pub fn deinit(self: *FontCache) void {
        self.allocator.free(self.cache_dir_path);
    }
    
    /// Load a font, using cache if available
    pub fn loadFont(
        self: *FontCache,
        font_path: []const u8,
        charset_opt: ?[]const u8,
    ) !font_baker.BakedFont {
        const charset = charset_opt orelse self.config.default_charset;
        
        // Generate cache key based on font path and parameters
        const cache_key = try self.generateCacheKey(font_path, charset);
        defer self.allocator.free(cache_key);
        
        // Try to load from cache
        if (try self.loadFromCache(cache_key)) |cached| {
            std.debug.print("Loaded font from cache: {s}\n", .{font_path});
            return cached;
        }
        
        std.debug.print("Baking font: {s}\n", .{font_path});
        
        // Load font file
        const font_data = try std.fs.cwd().readFileAlloc(self.allocator, font_path, 50 * 1024 * 1024);
        defer self.allocator.free(font_data);
        
        // Convert charset to codepoints
        var codepoints = try std.ArrayList(u32).initCapacity(self.allocator, charset.len);
        defer codepoints.deinit(self.allocator);
        
        for (charset) |char| {
            try codepoints.append(self.allocator, @intCast(char));
        }
        
        // Bake font
        var baker = try font_baker.FontBaker.init(
            self.allocator,
            font_data,
            self.config.default_glyph_size,
            self.config.default_range,
        );
        defer baker.deinit();
        
        var baked = try baker.bake(codepoints.items);
        
        // Save to cache
        try self.saveToCache(cache_key, &baked);
        
        return baked;
    }
    
    /// Load a FreeType font at specific pixel size, using cache if available
    pub fn loadFontFreeType(
        self: *FontCache,
        font_path: []const u8,
        pixel_size: u32,
        charset_opt: ?[]const u8,
    ) !freetype_baker.BakedFont {
        const charset = charset_opt orelse self.config.default_charset;
        
        // Generate cache key with "freetype_" prefix and pixel size
        const cache_key = try self.generateFreeTypeCacheKey(font_path, pixel_size, charset);
        defer self.allocator.free(cache_key);
        
        // Try to load from cache
        if (try self.loadFreeTypeFromCache(cache_key)) |cached| {
            std.debug.print("Loaded FreeType font from cache: {s} at {}px\n", .{ font_path, pixel_size });
            return cached;
        }
        
        std.debug.print("Baking FreeType font: {s} at {}px\n", .{ font_path, pixel_size });
        
        // Load font file
        const font_data = try std.fs.cwd().readFileAlloc(self.allocator, font_path, 50 * 1024 * 1024);
        defer self.allocator.free(font_data);
        
        // Convert charset to codepoints
        var codepoints = try std.ArrayList(u32).initCapacity(self.allocator, charset.len);
        defer codepoints.deinit(self.allocator);
        
        for (charset) |char| {
            try codepoints.append(self.allocator, @intCast(char));
        }
        
        // Bake font with FreeType
        var baker = try freetype_baker.FreeTypeBaker.init(
            self.allocator,
            font_data,
            pixel_size,
        );
        defer baker.deinit();
        
        var baked = try baker.bake(codepoints.items);
        
        // Save to cache
        try self.saveFreeTypeToCache(cache_key, &baked);
        
        return baked;
    }

    /// Generate cache key from font path and charset
    pub fn generateCacheKey(self: *FontCache, font_path: []const u8, charset: []const u8) ![]const u8 {
        var hasher = std.hash.Wyhash.init(0);
        hasher.update(font_path);
        hasher.update(charset);
        const hash_value = hasher.final();
        
        // Convert hash to hex string
        const key = try std.fmt.allocPrint(self.allocator, "{x:0>16}", .{hash_value});
        return key;
    }
    
    /// Generate cache key for FreeType fonts (includes pixel size)
    fn generateFreeTypeCacheKey(self: *FontCache, font_path: []const u8, pixel_size: u32, charset: []const u8) ![]const u8 {
        var hasher = std.hash.Wyhash.init(0);
        hasher.update("freetype_"); // Prefix to differentiate from MSDF cache
        hasher.update(font_path);
        hasher.update(std.mem.asBytes(&pixel_size));
        hasher.update(charset);
        const hash_value = hasher.final();
        
        const key = try std.fmt.allocPrint(self.allocator, "ft_{x:0>16}", .{hash_value});
        return key;
    }
    
    /// Load font from cache
    fn loadFromCache(self: *FontCache, cache_key: []const u8) !?font_baker.BakedFont {
        // Construct cache file paths
        const atlas_path = try std.fmt.allocPrint(self.allocator, "{s}/{s}.atlas", .{self.cache_dir_path, cache_key});
        defer self.allocator.free(atlas_path);
        
        const meta_path = try std.fmt.allocPrint(self.allocator, "{s}/{s}.meta", .{self.cache_dir_path, cache_key});
        defer self.allocator.free(meta_path);
        
        // Try to open cache files
        const atlas_file = std.fs.cwd().openFile(atlas_path, .{}) catch return null;
        defer atlas_file.close();
        
        // Read metadata file completely into memory
        const meta_data = try std.fs.cwd().readFileAlloc(self.allocator, meta_path, 10 * 1024 * 1024);
        defer self.allocator.free(meta_data);
        
        // Parse binary metadata
        var offset: usize = 0;
        
        const atlas_width = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
        offset += 4;
        const atlas_height = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
        offset += 4;
        const units_per_em = std.mem.readInt(u16, meta_data[offset..][0..2], .little);
        offset += 2;
        const ascent = std.mem.readInt(i16, meta_data[offset..][0..2], .little);
        offset += 2;
        const descent = std.mem.readInt(i16, meta_data[offset..][0..2], .little);
        offset += 2;
        const glyph_count = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
        offset += 4;
        
        const glyphs = try self.allocator.alloc(font_baker.GlyphMetadata, glyph_count);
        errdefer self.allocator.free(glyphs);
        
        for (glyphs) |*glyph| {
            glyph.codepoint = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
            offset += 4;
            glyph.glyph_index = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
            offset += 4;
            glyph.atlas_x = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
            offset += 4;
            glyph.atlas_y = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
            offset += 4;
            glyph.width = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
            offset += 4;
            glyph.height = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
            offset += 4;
            
            // Read floats
            glyph.advance_width = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.left_side_bearing = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.bounds_xmin = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.bounds_ymin = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.bounds_xmax = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.bounds_ymax = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            
            // Read plane bounds (if available in cache)
            if (offset + 16 <= meta_data.len) {
                glyph.plane_left = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
                offset += 4;
                glyph.plane_bottom = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
                offset += 4;
                glyph.plane_right = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
                offset += 4;
                glyph.plane_top = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
                offset += 4;
            } else {
                // Old cache format without plane bounds - compute from bounds (approximate)
                glyph.plane_left = glyph.bounds_xmin;
                glyph.plane_bottom = glyph.bounds_ymin;
                glyph.plane_right = glyph.bounds_xmax;
                glyph.plane_top = glyph.bounds_ymax;
            }
        }
        
        // Read atlas pixels
        const atlas_pixels = try atlas_file.readToEndAlloc(self.allocator, 100 * 1024 * 1024);
        errdefer self.allocator.free(atlas_pixels);
        
        // Verify size
        if (atlas_pixels.len != atlas_width * atlas_height * 3) {
            self.allocator.free(atlas_pixels);
            self.allocator.free(glyphs);
            return null;
        }
        
        // Reconstruct BakedFont
        return font_baker.BakedFont{
            .atlas_width = atlas_width,
            .atlas_height = atlas_height,
            .atlas_pixels = atlas_pixels,
            .glyphs = glyphs,
            .units_per_em = units_per_em,
            .ascent = ascent,
            .descent = descent,
            .allocator = self.allocator,
        };
    }
    
    /// Save a grayscale image as PPM
    fn saveGrayscalePPM(path: []const u8, data: []const u8, width: u32, height: u32) !void {
        const header = try std.fmt.allocPrint(std.heap.page_allocator, "P5\n{d} {d}\n255\n", .{width, height});
        defer std.heap.page_allocator.free(header);
        
        const total = header.len + data.len;
        const buffer = try std.heap.page_allocator.alloc(u8, total);
        defer std.heap.page_allocator.free(buffer);
        
        @memcpy(buffer[0..header.len], header);
        @memcpy(buffer[header.len..], data);
        
        try std.fs.cwd().writeFile(.{ .sub_path = path, .data = buffer });
    }
    
    /// Save font to cache
    fn saveToCache(self: *FontCache, cache_key: []const u8, baked: *const font_baker.BakedFont) !void {
        // Construct cache file paths
        const atlas_path = try std.fmt.allocPrint(self.allocator, "{s}/{s}.atlas", .{self.cache_dir_path, cache_key});
        defer self.allocator.free(atlas_path);
        
        const meta_path = try std.fmt.allocPrint(self.allocator, "{s}/{s}.meta", .{self.cache_dir_path, cache_key});
        defer self.allocator.free(meta_path);
        
        // Write atlas pixels
        const atlas_file = try std.fs.cwd().createFile(atlas_path, .{});
        defer atlas_file.close();
        try atlas_file.writeAll(baked.atlas_pixels);
        
        // Write metadata as JSON
        const meta = CachedFontMeta{
            .atlas_width = baked.atlas_width,
            .atlas_height = baked.atlas_height,
            .glyphs = baked.glyphs,
            .units_per_em = baked.units_per_em,
            .ascent = baked.ascent,
            .descent = baked.descent,
        };
        
        // Build metadata in memory first
        // Header: version(4) + width(4) + height(4) + units_per_em(2) + ascent(2) + descent(2) + glyph_count(4) = 22 bytes
        // Per glyph: 6 u32s (24) + 10 f32s (40) = 64 bytes
        const meta_size = 4 + 4 + 4 + 2 + 2 + 2 + 4 + meta.glyphs.len * (6 * 4 + 10 * 4);
        const meta_data = try self.allocator.alloc(u8, meta_size);
        defer self.allocator.free(meta_data);
        
        var offset: usize = 0;
        std.mem.writeInt(u32, meta_data[offset..][0..4], meta.atlas_width, .little);
        offset += 4;
        std.mem.writeInt(u32, meta_data[offset..][0..4], meta.atlas_height, .little);
        offset += 4;
        std.mem.writeInt(u16, meta_data[offset..][0..2], meta.units_per_em, .little);
        offset += 2;
        std.mem.writeInt(i16, meta_data[offset..][0..2], meta.ascent, .little);
        offset += 2;
        std.mem.writeInt(i16, meta_data[offset..][0..2], meta.descent, .little);
        offset += 2;
        std.mem.writeInt(u32, meta_data[offset..][0..4], @intCast(meta.glyphs.len), .little);
        offset += 4;
        
        for (meta.glyphs) |glyph| {
            std.mem.writeInt(u32, meta_data[offset..][0..4], glyph.codepoint, .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], glyph.glyph_index, .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], glyph.atlas_x, .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], glyph.atlas_y, .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], glyph.width, .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], glyph.height, .little);
            offset += 4;
            
            // Write floats as u32 bits
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.advance_width), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.left_side_bearing), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.bounds_xmin), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.bounds_ymin), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.bounds_xmax), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.bounds_ymax), .little);
            offset += 4;
            
            // Write plane bounds
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.plane_left), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.plane_bottom), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.plane_right), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.plane_top), .little);
            offset += 4;
        }
        
        // Write to file
        try std.fs.cwd().writeFile(.{ .sub_path = meta_path, .data = meta_data });
        
        // Debug: Save atlas as PPM (simple uncompressed format)
        {
            const header = try std.fmt.allocPrint(self.allocator, "P6\n{d} {d}\n255\n", .{baked.atlas_width, baked.atlas_height});
            defer self.allocator.free(header);
            
            const total_size = header.len + baked.atlas_pixels.len;
            const ppm_data = try self.allocator.alloc(u8, total_size);
            defer self.allocator.free(ppm_data);
            
            @memcpy(ppm_data[0..header.len], header);
            @memcpy(ppm_data[header.len..], baked.atlas_pixels);
            
            try std.fs.cwd().writeFile(.{ .sub_path = ".font_cache/atlas_debug.ppm", .data = ppm_data });
            
            std.debug.print("Debug: Saved atlas to .font_cache/atlas_debug.ppm ({d}x{d})\n", .{baked.atlas_width, baked.atlas_height});
        }
        
        // Debug: Save individual RGB channels
        {
            const r_channel = try self.allocator.alloc(u8, baked.atlas_width * baked.atlas_height);
            defer self.allocator.free(r_channel);
            const g_channel = try self.allocator.alloc(u8, baked.atlas_width * baked.atlas_height);
            defer self.allocator.free(g_channel);
            const b_channel = try self.allocator.alloc(u8, baked.atlas_width * baked.atlas_height);
            defer self.allocator.free(b_channel);
            
            var i: usize = 0;
            while (i < baked.atlas_width * baked.atlas_height) : (i += 1) {
                r_channel[i] = baked.atlas_pixels[i * 3 + 0];
                g_channel[i] = baked.atlas_pixels[i * 3 + 1];
                b_channel[i] = baked.atlas_pixels[i * 3 + 2];
            }
            
            // Save as grayscale PPMs
            try saveGrayscalePPM(".font_cache/debug_red.ppm", r_channel, baked.atlas_width, baked.atlas_height);
            try saveGrayscalePPM(".font_cache/debug_green.ppm", g_channel, baked.atlas_width, baked.atlas_height);
            try saveGrayscalePPM(".font_cache/debug_blue.ppm", b_channel, baked.atlas_width, baked.atlas_height);
            
            std.debug.print("Debug: Saved individual channels to .font_cache/debug_*.ppm\n", .{});
        }
        
        std.debug.print("Cached font with key: {s}\n", .{cache_key});
    }
    
    /// Load FreeType font from cache
    fn loadFreeTypeFromCache(self: *FontCache, cache_key: []const u8) !?freetype_baker.BakedFont {
        const atlas_path = try std.fmt.allocPrint(self.allocator, "{s}/{s}.atlas", .{ self.cache_dir_path, cache_key });
        defer self.allocator.free(atlas_path);

        const meta_path = try std.fmt.allocPrint(self.allocator, "{s}/{s}.meta", .{ self.cache_dir_path, cache_key });
        defer self.allocator.free(meta_path);

        // Try to open cache files
        const atlas_file = std.fs.cwd().openFile(atlas_path, .{}) catch return null;
        defer atlas_file.close();

        const meta_data = try std.fs.cwd().readFileAlloc(self.allocator, meta_path, 10 * 1024 * 1024);
        defer self.allocator.free(meta_data);

        // Parse binary metadata
        var offset: usize = 0;

        const atlas_width = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
        offset += 4;
        const atlas_height = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
        offset += 4;
        const units_per_em = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
        offset += 4;
        const ascent = @as(f32, @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little)));
        offset += 4;
        const descent = @as(f32, @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little)));
        offset += 4;
        const line_height = @as(f32, @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little)));
        offset += 4;
        const glyph_count = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
        offset += 4;

        // Read glyphs
        const glyphs = try self.allocator.alloc(freetype_baker.GlyphMetrics, glyph_count);
        errdefer self.allocator.free(glyphs);

        for (glyphs) |*glyph| {
            glyph.unicode = std.mem.readInt(u32, meta_data[offset..][0..4], .little);
            offset += 4;
            glyph.atlas_x = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.atlas_y = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.atlas_width = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.atlas_height = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.bearing_x = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.bearing_y = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
            glyph.advance = @bitCast(std.mem.readInt(u32, meta_data[offset..][0..4], .little));
            offset += 4;
        }

        // Read atlas pixels (grayscale, 1 channel)
        const atlas_pixels = try atlas_file.readToEndAlloc(self.allocator, 100 * 1024 * 1024);
        errdefer self.allocator.free(atlas_pixels);

        // Verify size
        if (atlas_pixels.len != atlas_width * atlas_height) {
            self.allocator.free(atlas_pixels);
            self.allocator.free(glyphs);
            return null;
        }

        return freetype_baker.BakedFont{
            .atlas_width = atlas_width,
            .atlas_height = atlas_height,
            .atlas_pixels = atlas_pixels,
            .glyphs = glyphs,
            .line_height = line_height,
            .ascent = ascent,
            .descent = descent,
            .units_per_em = units_per_em,
        };
    }
    
    /// Save FreeType font to cache
    fn saveFreeTypeToCache(self: *FontCache, cache_key: []const u8, baked: *const freetype_baker.BakedFont) !void {
        const atlas_path = try std.fmt.allocPrint(self.allocator, "{s}/{s}.atlas", .{ self.cache_dir_path, cache_key });
        defer self.allocator.free(atlas_path);

        const meta_path = try std.fmt.allocPrint(self.allocator, "{s}/{s}.meta", .{ self.cache_dir_path, cache_key });
        defer self.allocator.free(meta_path);

        // Write atlas pixels (grayscale)
        const atlas_file = try std.fs.cwd().createFile(atlas_path, .{});
        defer atlas_file.close();
        try atlas_file.writeAll(baked.atlas_pixels);

        // Build metadata
        // Header: width(4) + height(4) + units_per_em(4) + ascent(4) + descent(4) + line_height(4) + glyph_count(4) = 28 bytes
        // Per glyph: unicode(4) + 7 floats (28) = 32 bytes
        const meta_size = 28 + baked.glyphs.len * 32;
        const meta_data = try self.allocator.alloc(u8, meta_size);
        defer self.allocator.free(meta_data);

        var offset: usize = 0;
        std.mem.writeInt(u32, meta_data[offset..][0..4], baked.atlas_width, .little);
        offset += 4;
        std.mem.writeInt(u32, meta_data[offset..][0..4], baked.atlas_height, .little);
        offset += 4;
        std.mem.writeInt(u32, meta_data[offset..][0..4], baked.units_per_em, .little);
        offset += 4;
        std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(baked.ascent), .little);
        offset += 4;
        std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(baked.descent), .little);
        offset += 4;
        std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(baked.line_height), .little);
        offset += 4;
        std.mem.writeInt(u32, meta_data[offset..][0..4], @intCast(baked.glyphs.len), .little);
        offset += 4;

        for (baked.glyphs) |glyph| {
            std.mem.writeInt(u32, meta_data[offset..][0..4], glyph.unicode, .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.atlas_x), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.atlas_y), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.atlas_width), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.atlas_height), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.bearing_x), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.bearing_y), .little);
            offset += 4;
            std.mem.writeInt(u32, meta_data[offset..][0..4], @bitCast(glyph.advance), .little);
            offset += 4;
        }

        // Write to file
        try std.fs.cwd().writeFile(.{ .sub_path = meta_path, .data = meta_data });

        std.debug.print("Cached FreeType font with key: {s}\n", .{cache_key});
    }
};

/// Cached font metadata (serialized to JSON)
const CachedFontMeta = struct {
    atlas_width: u32,
    atlas_height: u32,
    glyphs: []font_baker.GlyphMetadata,
    units_per_em: u16,
    ascent: i16,
    descent: i16,
};

