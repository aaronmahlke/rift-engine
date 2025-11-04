const std = @import("std");

/// Simple rectangle packer using shelf algorithm
pub const AtlasPacker = struct {
    width: u32,
    height: u32,
    shelves: std.ArrayList(Shelf),
    allocator: std.mem.Allocator,
    
    const Shelf = struct {
        y: u32,
        height: u32,
        x: u32,  // Current x position on this shelf
    };
    
    pub fn init(allocator: std.mem.Allocator, width: u32, height: u32) AtlasPacker {
        return .{
            .width = width,
            .height = height,
            .shelves = std.ArrayList(Shelf){},
            .allocator = allocator,
        };
    }
    
    pub fn deinit(self: *AtlasPacker) void {
        self.shelves.deinit(self.allocator);
    }
    
    /// Pack a rectangle and return its position, or null if it doesn't fit
    pub fn pack(self: *AtlasPacker, item_width: u32, item_height: u32) !?Rect {
        // Try to fit on existing shelves
        for (self.shelves.items) |*shelf| {
            if (item_height <= shelf.height and shelf.x + item_width <= self.width) {
                const rect = Rect{
                    .x = shelf.x,
                    .y = shelf.y,
                    .width = item_width,
                    .height = item_height,
                };
                shelf.x += item_width;
                return rect;
            }
        }
        
        // Need a new shelf
        const next_y = if (self.shelves.items.len > 0) blk: {
            const last_shelf = self.shelves.items[self.shelves.items.len - 1];
            break :blk last_shelf.y + last_shelf.height;
        } else 0;
        
        // Check if there's room for a new shelf
        if (next_y + item_height > self.height or item_width > self.width) {
            return null; // Doesn't fit
        }
        
        // Create new shelf
        try self.shelves.append(self.allocator, Shelf{
            .y = next_y,
            .height = item_height,
            .x = item_width,
        });
        
        return Rect{
            .x = 0,
            .y = next_y,
            .width = item_width,
            .height = item_height,
        };
    }
    
    /// Reset the packer to initial state
    pub fn reset(self: *AtlasPacker) void {
        self.shelves.clearRetainingCapacity();
    }
};

/// Rectangle in atlas
pub const Rect = struct {
    x: u32,
    y: u32,
    width: u32,
    height: u32,
};

/// Glyph placement in atlas
pub const GlyphPlacement = struct {
    glyph_index: u32,
    codepoint: u32,
    rect: Rect,
    advance_width: f32,
    left_side_bearing: f32,
};

/// Full atlas with all glyph placements
pub const Atlas = struct {
    width: u32,
    height: u32,
    pixels: []u8,  // RGB data
    placements: []GlyphPlacement,
    allocator: std.mem.Allocator,
    
    pub fn deinit(self: *Atlas) void {
        self.allocator.free(self.pixels);
        self.allocator.free(self.placements);
    }
};

