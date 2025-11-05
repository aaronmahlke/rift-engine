const std = @import("std");
const Element = @import("element.zig").Element;
const ElementIdGenerator = @import("element.zig").ElementIdGenerator;
const Style = @import("style.zig").Style;
const SizeValue = @import("style.zig").SizeValue;

/// Builder-style API for declarative UI tree construction
pub const Builder = struct {
    allocator: std.mem.Allocator,
    id_gen: *ElementIdGenerator,

    pub fn init(allocator: std.mem.Allocator, id_gen: *ElementIdGenerator) Builder {
        return .{
            .allocator = allocator,
            .id_gen = id_gen,
        };
    }

    /// Create a box element with optional children
    pub fn box(self: *Builder, opts: BoxOptions) !*Element {
        var style = Style.init();

        // Apply options to style
        if (opts.width) |w| style.width = w;
        if (opts.height) |h| style.height = h;
        if (opts.background_color) |c| style.background_color = c;
        if (opts.border_width) |bw| style.border_width = bw;
        if (opts.border_color) |bc| style.border_color = bc;
        if (opts.border_radius) |br| style.border_radius = br;

        // Padding
        if (opts.padding) |p| {
            style.padding_top = p;
            style.padding_right = p;
            style.padding_bottom = p;
            style.padding_left = p;
        }
        if (opts.padding_x) |pad_x| {
            style.padding_left = pad_x;
            style.padding_right = pad_x;
        }
        if (opts.padding_y) |pad_y| {
            style.padding_top = pad_y;
            style.padding_bottom = pad_y;
        }
        if (opts.padding_top) |pt| style.padding_top = pt;
        if (opts.padding_right) |pr| style.padding_right = pr;
        if (opts.padding_bottom) |pb| style.padding_bottom = pb;
        if (opts.padding_left) |pl| style.padding_left = pl;

        // Margin
        if (opts.margin) |m| {
            style.margin_top = m;
            style.margin_right = m;
            style.margin_bottom = m;
            style.margin_left = m;
        }
        if (opts.margin_x) |mar_x| {
            style.margin_left = mar_x;
            style.margin_right = mar_x;
        }
        if (opts.margin_y) |mar_y| {
            style.margin_top = mar_y;
            style.margin_bottom = mar_y;
        }
        if (opts.margin_top) |mt| style.margin_top = mt;
        if (opts.margin_right) |mr| style.margin_right = mr;
        if (opts.margin_bottom) |mb| style.margin_bottom = mb;
        if (opts.margin_left) |ml| style.margin_left = ml;

        // Flexbox properties
        if (opts.flex_direction) |fd| style.flex_direction = fd;
        if (opts.justify_content) |jc| style.justify_content = jc;
        if (opts.align_items) |ai| style.align_items = ai;
        if (opts.gap) |g| style.gap = g;

        // Flex item properties
        if (opts.flex_grow) |fg| style.flex_grow = fg;
        if (opts.flex_shrink) |fs| style.flex_shrink = fs;
        if (opts.flex_basis) |fb| style.flex_basis = fb;

        const elem = try Element.init(self.allocator, self.id_gen.generate(), style);

        // Apply interaction options
        if (opts.pointer_events) |pe| elem.pointer_events = pe;
        if (opts.focusable) |f| elem.focusable = f;

        // Add children if provided
        if (opts.children) |children| {
            for (children) |child| {
                try elem.appendChild(child);
            }
        }

        return elem;
    }

    /// Create a text element
    pub fn text(self: *Builder, content: []const u8, opts: TextOptions) !*Element {
        var style = Style.init();

        // Apply text options
        if (opts.font_size) |fs| style.font_size = fs;
        if (opts.color) |c| style.text_color = c;

        // Also support layout options on text
        if (opts.padding) |p| {
            style.padding_top = p;
            style.padding_right = p;
            style.padding_bottom = p;
            style.padding_left = p;
        }
        if (opts.margin) |m| {
            style.margin_top = m;
            style.margin_right = m;
            style.margin_bottom = m;
            style.margin_left = m;
        }

        return Element.initText(self.allocator, self.id_gen.generate(), style, content);
    }
};

/// Helper to create SizeValue from pixels
pub fn px(value: f32) SizeValue {
    return .{ .px = value };
}

/// Helper to create SizeValue from percentage
pub fn percent(value: f32) SizeValue {
    return .{ .percent = value };
}

/// Helper for auto sizing
pub fn auto() SizeValue {
    return .auto;
}

/// Options for box elements
pub const BoxOptions = struct {
    width: ?SizeValue = null,
    height: ?SizeValue = null,
    background_color: ?[4]f32 = null,
    border_width: ?f32 = null,
    border_color: ?[4]f32 = null,
    border_radius: ?@import("style.zig").BorderRadius = null,

    // Flexbox properties
    flex_direction: ?@import("style.zig").FlexDirection = null,
    justify_content: ?@import("style.zig").JustifyContent = null,
    align_items: ?@import("style.zig").AlignItems = null,
    gap: ?f32 = null,

    // Flex item properties
    flex_grow: ?f32 = null,
    flex_shrink: ?f32 = null,
    flex_basis: ?SizeValue = null,

    // Padding (all sides, or specific)
    padding: ?f32 = null,
    padding_x: ?f32 = null,
    padding_y: ?f32 = null,
    padding_top: ?f32 = null,
    padding_right: ?f32 = null,
    padding_bottom: ?f32 = null,
    padding_left: ?f32 = null,

    // Margin (all sides, or specific)
    margin: ?f32 = null,
    margin_x: ?f32 = null,
    margin_y: ?f32 = null,
    margin_top: ?f32 = null,
    margin_right: ?f32 = null,
    margin_bottom: ?f32 = null,
    margin_left: ?f32 = null,

    // Children elements
    children: ?[]const *Element = null,

    // Interaction options
    pointer_events: ?bool = null,
    focusable: ?bool = null,
};

/// Options for text elements
pub const TextOptions = struct {
    font_size: ?f32 = null,
    color: ?[4]f32 = null,

    // Layout options (so text can have margins/padding too)
    padding: ?f32 = null,
    margin: ?f32 = null,
};
