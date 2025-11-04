const std = @import("std");

/// TTF/OTF font parser
/// Extracts glyph outlines and metrics from TrueType font files

/// Edge color for MSDF generation
pub const EdgeColor = enum(u8) {
    BLACK = 0,
    RED = 1,
    GREEN = 2,
    YELLOW = 3,    // RED | GREEN
    BLUE = 4,
    MAGENTA = 5,   // RED | BLUE
    CYAN = 6,      // GREEN | BLUE
    WHITE = 7,     // RED | GREEN | BLUE
    
    pub fn hasRed(self: EdgeColor) bool {
        return @intFromEnum(self) & @intFromEnum(EdgeColor.RED) != 0;
    }
    
    pub fn hasGreen(self: EdgeColor) bool {
        return @intFromEnum(self) & @intFromEnum(EdgeColor.GREEN) != 0;
    }
    
    pub fn hasBlue(self: EdgeColor) bool {
        return @intFromEnum(self) & @intFromEnum(EdgeColor.BLUE) != 0;
    }
};

/// Point in a glyph outline
pub const Point = struct {
    x: f32,
    y: f32,
    on_curve: bool, // true = on curve, false = control point
    edge_color: EdgeColor = EdgeColor.WHITE, // Color assignment for MSDF
};

/// Contour is a closed path of points
pub const Contour = struct {
    points: []Point,
    
    pub fn deinit(self: *Contour, allocator: std.mem.Allocator) void {
        allocator.free(self.points);
    }
};

/// Glyph outline representation
pub const GlyphOutline = struct {
    contours: []Contour,
    advance_width: f32,
    left_side_bearing: f32,
    xmin: f32,
    ymin: f32,
    xmax: f32,
    ymax: f32,
    
    pub fn deinit(self: *GlyphOutline, allocator: std.mem.Allocator) void {
        for (self.contours) |*contour| {
            contour.deinit(allocator);
        }
        allocator.free(self.contours);
    }
};

/// TTF table directory entry
const TableRecord = struct {
    tag: u32,
    checksum: u32,
    offset: u32,
    length: u32,
};

/// Font metrics from 'hhea' table
const HheaTable = struct {
    ascent: i16,
    descent: i16,
    line_gap: i16,
    advance_width_max: u16,
    num_of_long_hor_metrics: u16,
};

/// Maximum profile from 'maxp' table
const MaxpTable = struct {
    num_glyphs: u16,
};

/// Head table
const HeadTable = struct {
    units_per_em: u16,
    index_to_loc_format: i16, // 0 = short, 1 = long
    xmin: i16,
    ymin: i16,
    xmax: i16,
    ymax: i16,
};

/// Main TTF parser
pub const TTFParser = struct {
    allocator: std.mem.Allocator,
    data: []const u8,
    tables: std.AutoHashMap([4]u8, TableRecord),
    
    // Cached tables
    head: HeadTable,
    hhea: HheaTable,
    maxp: MaxpTable,
    cmap_offset: u32,
    glyf_offset: u32,
    loca_offset: u32,
    hmtx_offset: u32,
    
    pub fn init(allocator: std.mem.Allocator, font_data: []const u8) !TTFParser {
        var parser = TTFParser{
            .allocator = allocator,
            .data = font_data,
            .tables = std.AutoHashMap([4]u8, TableRecord).init(allocator),
            .head = undefined,
            .hhea = undefined,
            .maxp = undefined,
            .cmap_offset = 0,
            .glyf_offset = 0,
            .loca_offset = 0,
            .hmtx_offset = 0,
        };
        
        try parser.parseTables();
        try parser.parseHead();
        try parser.parseHhea();
        try parser.parseMaxp();
        
        return parser;
    }
    
    pub fn deinit(self: *TTFParser) void {
        self.tables.deinit();
    }
    
    /// Parse table directory
    fn parseTables(self: *TTFParser) !void {
        if (self.data.len < 12) return error.InvalidFont;
        
        const scalar_type = readU32(self.data, 0);
        _ = scalar_type; // Should be 0x00010000 for TTF or 'OTTO' for OTF
        
        const num_tables = readU16(self.data, 4);
        
        var offset: u32 = 12;
        var i: u16 = 0;
        while (i < num_tables) : (i += 1) {
            if (offset + 16 > self.data.len) return error.InvalidFont;
            
            const tag = readU32(self.data, offset);
            const record = TableRecord{
                .tag = tag,
                .checksum = readU32(self.data, offset + 4),
                .offset = readU32(self.data, offset + 8),
                .length = readU32(self.data, offset + 12),
            };
            
            const tag_bytes: [4]u8 = @bitCast(@byteSwap(tag)); // Convert to big-endian bytes
            try self.tables.put(tag_bytes, record);
            
            // Cache important table offsets
            if (std.mem.eql(u8, &tag_bytes, "cmap")) self.cmap_offset = record.offset;
            if (std.mem.eql(u8, &tag_bytes, "glyf")) self.glyf_offset = record.offset;
            if (std.mem.eql(u8, &tag_bytes, "loca")) self.loca_offset = record.offset;
            if (std.mem.eql(u8, &tag_bytes, "hmtx")) self.hmtx_offset = record.offset;
            
            offset += 16;
        }
    }
    
    /// Parse 'head' table
    fn parseHead(self: *TTFParser) !void {
        const record = self.tables.get("head".*) orelse return error.MissingHeadTable;
        const offset = record.offset;
        
        if (offset + 54 > self.data.len) return error.InvalidFont;
        
        self.head = HeadTable{
            .units_per_em = readU16(self.data, offset + 18),
            .index_to_loc_format = readI16(self.data, offset + 50),
            .xmin = readI16(self.data, offset + 36),
            .ymin = readI16(self.data, offset + 38),
            .xmax = readI16(self.data, offset + 40),
            .ymax = readI16(self.data, offset + 42),
        };
    }
    
    /// Parse 'hhea' table
    fn parseHhea(self: *TTFParser) !void {
        const record = self.tables.get("hhea".*) orelse return error.MissingHheaTable;
        const offset = record.offset;
        
        if (offset + 36 > self.data.len) return error.InvalidFont;
        
        self.hhea = HheaTable{
            .ascent = readI16(self.data, offset + 4),
            .descent = readI16(self.data, offset + 6),
            .line_gap = readI16(self.data, offset + 8),
            .advance_width_max = readU16(self.data, offset + 10),
            .num_of_long_hor_metrics = readU16(self.data, offset + 34),
        };
    }
    
    /// Parse 'maxp' table
    fn parseMaxp(self: *TTFParser) !void {
        const record = self.tables.get("maxp".*) orelse return error.MissingMaxpTable;
        const offset = record.offset;
        
        if (offset + 6 > self.data.len) return error.InvalidFont;
        
        self.maxp = MaxpTable{
            .num_glyphs = readU16(self.data, offset + 4),
        };
    }
    
    /// Get glyph index for a unicode codepoint
    pub fn getGlyphIndex(self: *TTFParser, codepoint: u32) !u16 {
        if (self.cmap_offset == 0) return error.MissingCmapTable;
        
        const offset = self.cmap_offset;
        if (offset + 4 > self.data.len) return error.InvalidFont;
        
        const num_tables = readU16(self.data, offset + 2);
        
        // Find a suitable cmap subtable (format 4 for BMP or format 12 for full Unicode)
        var table_offset: u32 = offset + 4;
        var i: u16 = 0;
        while (i < num_tables) : (i += 1) {
            if (table_offset + 8 > self.data.len) return error.InvalidFont;
            
            const platform_id = readU16(self.data, table_offset);
            const encoding_id = readU16(self.data, table_offset + 2);
            const subtable_offset = offset + readU32(self.data, table_offset + 4);
            
            // Look for Unicode cmap (platform 3, encoding 1 or 10)
            if (platform_id == 3 and (encoding_id == 1 or encoding_id == 10)) {
                return try self.lookupGlyphInCmap(subtable_offset, codepoint);
            }
            
            table_offset += 8;
        }
        
        return error.NoCmapSubtable;
    }
    
    fn lookupGlyphInCmap(self: *TTFParser, subtable_offset: u32, codepoint: u32) !u16 {
        if (subtable_offset + 2 > self.data.len) return error.InvalidFont;
        
        const format = readU16(self.data, subtable_offset);
        
        if (format == 4) {
            // Format 4: Segment mapping to delta values (BMP only)
            return try self.cmapFormat4Lookup(subtable_offset, codepoint);
        } else if (format == 12) {
            // Format 12: Segmented coverage (full Unicode)
            return try self.cmapFormat12Lookup(subtable_offset, codepoint);
        }
        
        return error.UnsupportedCmapFormat;
    }
    
    fn cmapFormat4Lookup(self: *TTFParser, offset: u32, codepoint: u32) !u16 {
        if (codepoint > 0xFFFF) return 0; // Format 4 only supports BMP
        
        const seg_count_x2 = readU16(self.data, offset + 6);
        const seg_count = seg_count_x2 / 2;
        
        const end_code_offset = offset + 14;
        const start_code_offset = end_code_offset + seg_count_x2 + 2;
        const id_delta_offset = start_code_offset + seg_count_x2;
        const id_range_offset_offset = id_delta_offset + seg_count_x2;
        
        // Binary search for segment
        var i: u16 = 0;
        while (i < seg_count) : (i += 1) {
            const end_code = readU16(self.data, end_code_offset + i * 2);
            if (codepoint <= end_code) {
                const start_code = readU16(self.data, start_code_offset + i * 2);
                if (codepoint >= start_code) {
                    const id_delta = readI16(self.data, id_delta_offset + i * 2);
                    const id_range_offset = readU16(self.data, id_range_offset_offset + i * 2);
                    
                    if (id_range_offset == 0) {
                        return @intCast(@as(i32, @intCast(codepoint)) + id_delta);
                    } else {
                        const glyph_index_addr = id_range_offset_offset + i * 2 + id_range_offset + (codepoint - start_code) * 2;
                        const glyph_index = readU16(self.data, glyph_index_addr);
                        if (glyph_index == 0) return 0;
                        return @intCast(@as(i32, @intCast(glyph_index)) + id_delta);
                    }
                }
                break;
            }
        }
        
        return 0; // Not found
    }
    
    fn cmapFormat12Lookup(self: *TTFParser, offset: u32, codepoint: u32) !u16 {
        const num_groups = readU32(self.data, offset + 12);
        
        var i: u32 = 0;
        while (i < num_groups) : (i += 1) {
            const group_offset = offset + 16 + i * 12;
            const start_char_code = readU32(self.data, group_offset);
            const end_char_code = readU32(self.data, group_offset + 4);
            const start_glyph_id = readU32(self.data, group_offset + 8);
            
            if (codepoint >= start_char_code and codepoint <= end_char_code) {
                return @intCast(start_glyph_id + (codepoint - start_char_code));
            }
        }
        
        return 0; // Not found
    }
    
    /// Get glyph outline for a glyph index
    pub fn getGlyphOutline(self: *TTFParser, glyph_index: u16) !GlyphOutline {
        // Get glyph offset from 'loca' table
        const glyph_offset = try self.getGlyphOffset(glyph_index);
        const next_glyph_offset = try self.getGlyphOffset(glyph_index + 1);
        
        if (glyph_offset == next_glyph_offset) {
            // Empty glyph
            return GlyphOutline{
                .contours = &[_]Contour{},
                .advance_width = try self.getAdvanceWidth(glyph_index),
                .left_side_bearing = try self.getLeftSideBearing(glyph_index),
                .xmin = 0,
                .ymin = 0,
                .xmax = 0,
                .ymax = 0,
            };
        }
        
        const glyph_data_offset = self.glyf_offset + glyph_offset;
        if (glyph_data_offset + 10 > self.data.len) return error.InvalidGlyph;
        
        const num_contours = readI16(self.data, glyph_data_offset);
        const xmin = readI16(self.data, glyph_data_offset + 2);
        const ymin = readI16(self.data, glyph_data_offset + 4);
        const xmax = readI16(self.data, glyph_data_offset + 6);
        const ymax = readI16(self.data, glyph_data_offset + 8);
        
        if (num_contours < 0) {
            // Composite glyph - made up of other glyphs
            return try self.parseCompositeGlyph(
                glyph_data_offset + 10,
                glyph_index,
                @floatFromInt(xmin),
                @floatFromInt(ymin),
                @floatFromInt(xmax),
                @floatFromInt(ymax),
            );
        }
        
        return try self.parseSimpleGlyph(
            glyph_data_offset + 10,
            @intCast(num_contours),
            glyph_index,
            @floatFromInt(xmin),
            @floatFromInt(ymin),
            @floatFromInt(xmax),
            @floatFromInt(ymax),
        );
    }
    
    fn parseSimpleGlyph(
        self: *TTFParser,
        offset: u32,
        num_contours: u16,
        glyph_index: u16,
        xmin: f32,
        ymin: f32,
        xmax: f32,
        ymax: f32,
    ) !GlyphOutline {
        // Read end points
        var end_pts = try self.allocator.alloc(u16, num_contours);
        defer self.allocator.free(end_pts);
        
        var i: u16 = 0;
        while (i < num_contours) : (i += 1) {
            end_pts[i] = readU16(self.data, offset + i * 2);
        }
        
        const num_points = end_pts[num_contours - 1] + 1;
        var current_offset = offset + num_contours * 2;
        
        // Skip instructions
        const instruction_length = readU16(self.data, current_offset);
        current_offset += 2 + instruction_length;
        
        // Read flags
        var flags = try self.allocator.alloc(u8, num_points);
        defer self.allocator.free(flags);
        
        var point_idx: u16 = 0;
        while (point_idx < num_points) {
            const flag = self.data[current_offset];
            current_offset += 1;
            flags[point_idx] = flag;
            point_idx += 1;
            
            // Check repeat flag
            if ((flag & 0x08) != 0) {
                const repeat_count = self.data[current_offset];
                current_offset += 1;
                var r: u8 = 0;
                while (r < repeat_count and point_idx < num_points) : (r += 1) {
                    flags[point_idx] = flag;
                    point_idx += 1;
                }
            }
        }
        
        // Read X coordinates
        var x_coords = try self.allocator.alloc(i16, num_points);
        defer self.allocator.free(x_coords);
        
        var x: i16 = 0;
        i = 0;
        while (i < num_points) : (i += 1) {
            const flag = flags[i];
            if ((flag & 0x02) != 0) {
                // X-Short Vector
                const val = self.data[current_offset];
                current_offset += 1;
                if ((flag & 0x10) != 0) {
                    x += @as(i16, @intCast(val));
                } else {
                    x -= @as(i16, @intCast(val));
                }
            } else if ((flag & 0x10) == 0) {
                // X coordinate is 2 bytes
                x += readI16(self.data, current_offset);
                current_offset += 2;
            }
            // else: same as previous
            x_coords[i] = x;
        }
        
        // Read Y coordinates
        var y_coords = try self.allocator.alloc(i16, num_points);
        defer self.allocator.free(y_coords);
        
        var y: i16 = 0;
        i = 0;
        while (i < num_points) : (i += 1) {
            const flag = flags[i];
            if ((flag & 0x04) != 0) {
                // Y-Short Vector
                const val = self.data[current_offset];
                current_offset += 1;
                if ((flag & 0x20) != 0) {
                    y += @as(i16, @intCast(val));
                } else {
                    y -= @as(i16, @intCast(val));
                }
            } else if ((flag & 0x20) == 0) {
                // Y coordinate is 2 bytes
                y += readI16(self.data, current_offset);
                current_offset += 2;
            }
            // else: same as previous
            y_coords[i] = y;
        }
        
        // Build contours with inferred on-curve points
        var contours = try self.allocator.alloc(Contour, num_contours);
        var start_idx: u16 = 0;
        i = 0;
        while (i < num_contours) : (i += 1) {
            const end_idx = end_pts[i] + 1;
            const contour_point_count = end_idx - start_idx;
            
            // First pass: count how many points we'll need (including inferred)
            var total_points: usize = 0;
            var j: u16 = 0;
            while (j < contour_point_count) : (j += 1) {
                const idx = start_idx + j;
                const next_idx = start_idx + ((j + 1) % contour_point_count);
                const is_on_curve = (flags[idx] & 0x01) != 0;
                const next_is_on_curve = (flags[next_idx] & 0x01) != 0;
                
                total_points += 1; // Current point
                
                // If two consecutive off-curve points, we need to infer an on-curve point between them
                if (!is_on_curve and !next_is_on_curve) {
                    total_points += 1; // Inferred on-curve point
                }
            }
            
            // Second pass: build points array with inferred points
            var points = try self.allocator.alloc(Point, total_points);
            var out_idx: usize = 0;
            j = 0;
            while (j < contour_point_count) : (j += 1) {
                const idx = start_idx + j;
                const next_idx = start_idx + ((j + 1) % contour_point_count);
                const is_on_curve = (flags[idx] & 0x01) != 0;
                const next_is_on_curve = (flags[next_idx] & 0x01) != 0;
                
                // Add current point
                points[out_idx] = Point{
                    .x = @floatFromInt(x_coords[idx]),
                    .y = @floatFromInt(y_coords[idx]),
                    .on_curve = is_on_curve,
                };
                out_idx += 1;
                
                // If two consecutive off-curve points, infer an on-curve point at their midpoint
                if (!is_on_curve and !next_is_on_curve) {
                    const mid_x = (@as(f32, @floatFromInt(x_coords[idx])) + @as(f32, @floatFromInt(x_coords[next_idx]))) / 2.0;
                    const mid_y = (@as(f32, @floatFromInt(y_coords[idx])) + @as(f32, @floatFromInt(y_coords[next_idx]))) / 2.0;
                    points[out_idx] = Point{
                        .x = mid_x,
                        .y = mid_y,
                        .on_curve = true, // Inferred points are on-curve
                    };
                    out_idx += 1;
                }
            }
            
            contours[i] = Contour{ .points = points };
            start_idx = end_idx;
        }
        
        return GlyphOutline{
            .contours = contours,
            .advance_width = try self.getAdvanceWidth(glyph_index),
            .left_side_bearing = try self.getLeftSideBearing(glyph_index),
            .xmin = xmin,
            .ymin = ymin,
            .xmax = xmax,
            .ymax = ymax,
        };
    }
    
    /// Parse a composite glyph (made up of multiple simple glyphs)
    fn parseCompositeGlyph(
        self: *TTFParser,
        offset: u32,
        glyph_index: u16,
        xmin: f32,
        ymin: f32,
        xmax: f32,
        ymax: f32,
    ) !GlyphOutline {
        // Composite glyph flags
        const ARG_1_AND_2_ARE_WORDS: u16 = 0x0001;
        const ARGS_ARE_XY_VALUES: u16 = 0x0002;
        const WE_HAVE_A_SCALE: u16 = 0x0008;
        const MORE_COMPONENTS: u16 = 0x0020;
        const WE_HAVE_AN_X_AND_Y_SCALE: u16 = 0x0040;
        const WE_HAVE_A_TWO_BY_TWO: u16 = 0x0080;
        
        var contours_list = std.ArrayList(Contour){};
        errdefer {
            for (contours_list.items) |*contour| {
                contour.deinit(self.allocator);
            }
            contours_list.deinit(self.allocator);
        }
        
        var current_offset = offset;
        var more_components = true;
        
        while (more_components) {
            if (current_offset + 4 > self.data.len) return error.InvalidFont;
            
            const flags = readU16(self.data, current_offset);
            const component_glyph_index = readU16(self.data, current_offset + 2);
            current_offset += 4;
            
            // Read offset/transformation
            var offset_x: f32 = 0;
            var offset_y: f32 = 0;
            
            if ((flags & ARGS_ARE_XY_VALUES) != 0) {
                // Arguments are x/y offsets
                if ((flags & ARG_1_AND_2_ARE_WORDS) != 0) {
                    // 16-bit signed offsets
                    if (current_offset + 4 > self.data.len) return error.InvalidFont;
                    offset_x = @floatFromInt(readI16(self.data, current_offset));
                    offset_y = @floatFromInt(readI16(self.data, current_offset + 2));
                    current_offset += 4;
                } else {
                    // 8-bit signed offsets
                    if (current_offset + 2 > self.data.len) return error.InvalidFont;
                    offset_x = @floatFromInt(@as(i8, @bitCast(self.data[current_offset])));
                    offset_y = @floatFromInt(@as(i8, @bitCast(self.data[current_offset + 1])));
                    current_offset += 2;
                }
            } else {
                // Arguments are point numbers (not implemented)
                // Just skip them
                if ((flags & ARG_1_AND_2_ARE_WORDS) != 0) {
                    current_offset += 4;
                } else {
                    current_offset += 2;
                }
            }
            
            // Skip transformation matrices (we'll use simple offset only)
            if ((flags & WE_HAVE_A_SCALE) != 0) {
                current_offset += 2; // Skip F2DOT14 scale
            } else if ((flags & WE_HAVE_AN_X_AND_Y_SCALE) != 0) {
                current_offset += 4; // Skip two F2DOT14 scales
            } else if ((flags & WE_HAVE_A_TWO_BY_TWO) != 0) {
                current_offset += 8; // Skip 2x2 transformation matrix
            }
            
            // Get the component glyph's data directly (avoid recursion)
            const comp_offset = try self.getGlyphOffset(component_glyph_index);
            const comp_next_offset = try self.getGlyphOffset(component_glyph_index + 1);
            
            if (comp_offset != comp_next_offset) {
                const comp_data_offset = self.glyf_offset + comp_offset;
                const comp_num_contours = readI16(self.data, comp_data_offset);
                
                // Only process simple glyphs as components (not nested composites)
                if (comp_num_contours >= 0) {
                    var comp_outline = try self.parseSimpleGlyph(
                        comp_data_offset + 10,
                        @intCast(comp_num_contours),
                        component_glyph_index,
                        0, 0, 0, 0, // We don't care about bounds for components
                    );
                    defer comp_outline.deinit(self.allocator);
                    
                    // Copy and offset the component's contours
                    for (comp_outline.contours) |contour| {
                        var points = try self.allocator.alloc(Point, contour.points.len);
                        for (contour.points, 0..) |point, i| {
                            points[i] = Point{
                                .x = point.x + offset_x,
                                .y = point.y + offset_y,
                                .on_curve = point.on_curve,
                                .edge_color = point.edge_color,
                            };
                        }
                        try contours_list.append(self.allocator, Contour{ .points = points });
                    }
                }
            }
            
            more_components = (flags & MORE_COMPONENTS) != 0;
        }
        
        return GlyphOutline{
            .contours = try contours_list.toOwnedSlice(self.allocator),
            .advance_width = try self.getAdvanceWidth(glyph_index),
            .left_side_bearing = try self.getLeftSideBearing(glyph_index),
            .xmin = xmin,
            .ymin = ymin,
            .xmax = xmax,
            .ymax = ymax,
        };
    }
    
    fn getGlyphOffset(self: *TTFParser, glyph_index: u16) !u32 {
        if (self.head.index_to_loc_format == 0) {
            // Short format
            const offset = self.loca_offset + @as(u32, glyph_index) * 2;
            return @as(u32, readU16(self.data, offset)) * 2;
        } else {
            // Long format
            const offset = self.loca_offset + @as(u32, glyph_index) * 4;
            return readU32(self.data, offset);
        }
    }
    
    fn getAdvanceWidth(self: *TTFParser, glyph_index: u16) !f32 {
        const idx = if (glyph_index < self.hhea.num_of_long_hor_metrics)
            glyph_index
        else
            self.hhea.num_of_long_hor_metrics - 1;
        
        const offset = self.hmtx_offset + @as(u32, idx) * 4;
        const advance = readU16(self.data, offset);
        return @floatFromInt(advance);
    }
    
    fn getLeftSideBearing(self: *TTFParser, glyph_index: u16) !f32 {
        const idx = if (glyph_index < self.hhea.num_of_long_hor_metrics)
            glyph_index
        else
            self.hhea.num_of_long_hor_metrics - 1;
        
        const offset = self.hmtx_offset + @as(u32, idx) * 4 + 2;
        const lsb = readI16(self.data, offset);
        return @floatFromInt(lsb);
    }
    
    pub fn getUnitsPerEm(self: *TTFParser) u16 {
        return self.head.units_per_em;
    }
    
    pub fn getAscent(self: *TTFParser) i16 {
        return self.hhea.ascent;
    }
    
    pub fn getDescent(self: *TTFParser) i16 {
        return self.hhea.descent;
    }
    
    pub fn getLineGap(self: *TTFParser) i16 {
        return self.hhea.line_gap;
    }
};

// Helper functions for reading big-endian values

fn readU16(data: []const u8, offset: u32) u16 {
    const o = @as(usize, offset);
    return @as(u16, data[o]) << 8 | @as(u16, data[o + 1]);
}

fn readI16(data: []const u8, offset: u32) i16 {
    return @bitCast(readU16(data, offset));
}

fn readU32(data: []const u8, offset: u32) u32 {
    const o = @as(usize, offset);
    return @as(u32, data[o]) << 24 |
        @as(u32, data[o + 1]) << 16 |
        @as(u32, data[o + 2]) << 8 |
        @as(u32, data[o + 3]);
}

fn readI32(data: []const u8, offset: u32) i32 {
    return @bitCast(readU32(data, offset));
}

