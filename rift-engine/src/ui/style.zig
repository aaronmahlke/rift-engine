const std = @import("std");

/// Size value type
pub const SizeValue = union(enum) {
    auto,           // Size to content
    px: f32,        // Fixed pixels
    percent: f32,   // Percentage of parent (0-100)
    
    pub fn resolve(self: SizeValue, parent_size: f32, content_size: f32) f32 {
        return switch (self) {
            .auto => content_size,
            .px => |val| val,
            .percent => |pct| (pct / 100.0) * parent_size,
        };
    }
};

/// Flexbox layout direction
pub const FlexDirection = enum {
    row,           // Left to right
    row_reverse,   // Right to left
    column,        // Top to bottom
    column_reverse,// Bottom to top
};

/// Flexbox justify-content (main axis alignment)
pub const JustifyContent = enum {
    flex_start,    // Pack to start
    flex_end,      // Pack to end
    center,        // Center items
    space_between, // Space between items
    space_around,  // Space around items
    space_evenly,  // Even space distribution
};

/// Flexbox align-items (cross axis alignment)
pub const AlignItems = enum {
    flex_start,    // Align to start
    flex_end,      // Align to end
    center,        // Center items
    stretch,       // Stretch to fill
};

/// Border radius for each corner (clockwise from top-left)
pub const BorderRadius = struct {
    top_left: f32 = 0.0,
    top_right: f32 = 0.0,
    bottom_right: f32 = 0.0,
    bottom_left: f32 = 0.0,
};

/// Style properties for UI elements
pub const Style = struct {
    /// Width
    width: SizeValue = .auto,
    
    /// Height
    height: SizeValue = .auto,
    
    /// Min/max size constraints
    min_width: f32 = 0.0,
    max_width: f32 = std.math.inf(f32),
    min_height: f32 = 0.0,
    max_height: f32 = std.math.inf(f32),
    
    /// Margin (spacing outside the element)
    margin_top: f32 = 0.0,
    margin_right: f32 = 0.0,
    margin_bottom: f32 = 0.0,
    margin_left: f32 = 0.0,
    
    /// Padding (spacing inside the element)
    padding_top: f32 = 0.0,
    padding_right: f32 = 0.0,
    padding_bottom: f32 = 0.0,
    padding_left: f32 = 0.0,
    
    /// Border width
    border_width: f32 = 0.0,
    
    /// Border color (RGBA, 0-1 range)
    border_color: [4]f32 = .{ 0.5, 0.5, 0.5, 1.0 },
    
    /// Border radius (rounded corners)
    border_radius: BorderRadius = .{},
    
    /// Background color (RGBA, 0-1 range)
    background_color: [4]f32 = .{ 0.0, 0.0, 0.0, 0.0 },
    
    /// Text color (RGBA, 0-1 range)
    text_color: [4]f32 = .{ 1.0, 1.0, 1.0, 1.0 },
    
    /// Font size in pixels
    font_size: f32 = 16.0,
    
    /// X position (for absolute positioning, will be removed in Phase 3)
    x: f32 = 0.0,
    
    /// Y position (for absolute positioning, will be removed in Phase 3)
    y: f32 = 0.0,
    
    // Flexbox properties
    flex_direction: FlexDirection = .column,
    justify_content: JustifyContent = .flex_start,
    align_items: AlignItems = .stretch,
    gap: f32 = 0.0, // Space between flex items
    
    // Flex item properties
    flex_grow: f32 = 0.0,   // How much to grow relative to siblings
    flex_shrink: f32 = 1.0, // How much to shrink relative to siblings
    flex_basis: SizeValue = .auto, // Initial size before growing/shrinking
    
    /// Create a default style
    pub fn init() Style {
        return .{};
    }
    
    /// Create a style with specific values (legacy helper)
    pub fn create(width: f32, height: f32, color: [4]f32, x: f32, y: f32) Style {
        return .{
            .width = .{ .px = width },
            .height = .{ .px = height },
            .background_color = color,
            .x = x,
            .y = y,
        };
    }
    
    /// Helper: Set all margins at once
    pub fn margin(self: *Style, all: f32) void {
        self.margin_top = all;
        self.margin_right = all;
        self.margin_bottom = all;
        self.margin_left = all;
    }
    
    /// Helper: Set all padding at once
    pub fn padding(self: *Style, all: f32) void {
        self.padding_top = all;
        self.padding_right = all;
        self.padding_bottom = all;
        self.padding_left = all;
    }
};
