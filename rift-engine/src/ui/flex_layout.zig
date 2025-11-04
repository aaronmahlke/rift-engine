const std = @import("std");
const Element = @import("element.zig").Element;
const Style = @import("style.zig").Style;
const SizeValue = @import("style.zig").SizeValue;
const FlexDirection = @import("style.zig").FlexDirection;
const JustifyContent = @import("style.zig").JustifyContent;
const AlignItems = @import("style.zig").AlignItems;
const TextMeasure = @import("text_measure.zig").TextMeasure;

/// Flexbox layout engine
pub const FlexLayout = struct {
    text_measure: ?TextMeasure,

    pub fn init(text_measure: ?TextMeasure) FlexLayout {
        return .{ .text_measure = text_measure };
    }

    /// Layout element and its children using Flexbox algorithm
    pub fn layout(self: *FlexLayout, elem: *Element, parent_content_width: f32, parent_content_height: f32, start_x: f32, start_y: f32) void {
        // 1. Determine intrinsic content size
        const content_size = self.measureContent(elem);

        // 2. Resolve explicit width/height
        // Track whether we used parent constraint (so we don't shrink back down later)
        var used_parent_width = false;
        var used_parent_height = false;
        
        const content_width: f32 = switch (elem.style.width) {
            .auto => blk: {
                // If this looks like a flex-allocated constraint (not viewport), use it
                // Otherwise use content size
                if (parent_content_width > 0 and parent_content_width < 1280) {
                    used_parent_width = true;
                    break :blk parent_content_width;
                }
                break :blk content_size.width;
            },
            .px => |px_val| px_val,
            .percent => |percent_val| parent_content_width * percent_val,
        };
        const content_height: f32 = switch (elem.style.height) {
            .auto => blk: {
                // If this looks like a flex-allocated constraint (not viewport), use it
                if (parent_content_height > 0 and parent_content_height < 1280) {
                    used_parent_height = true;
                    break :blk parent_content_height;
                }
                break :blk content_size.height;
            },
            .px => |px_val| px_val,
            .percent => |percent_val| parent_content_height * percent_val,
        };

        // 3. Calculate box model dimensions
        const padding_h = elem.style.padding_left + elem.style.padding_right;
        const padding_v = elem.style.padding_top + elem.style.padding_bottom;
        const border_w = elem.style.border_width * 2.0;

        const border_width = content_width + padding_h + border_w;
        const border_height = content_height + padding_v + border_w;

        const margin_width = border_width + elem.style.margin_left + elem.style.margin_right;
        const margin_height = border_height + elem.style.margin_top + elem.style.margin_bottom;

        // Position border box
        elem.layout.border_x = start_x + elem.style.margin_left;
        elem.layout.border_y = start_y + elem.style.margin_top;
        elem.layout.border_width = border_width;
        elem.layout.border_height = border_height;

        // Content box is inside padding and border
        elem.layout.content_x = elem.layout.border_x + elem.style.border_width + elem.style.padding_left;
        elem.layout.content_y = elem.layout.border_y + elem.style.border_width + elem.style.padding_top;
        elem.layout.content_width = content_width;
        elem.layout.content_height = content_height;

        // Margin box
        elem.layout.margin_x = start_x;
        elem.layout.margin_y = start_y;
        elem.layout.margin_width = margin_width;
        elem.layout.margin_height = margin_height;

        // Legacy compatibility
        elem.layout.x = elem.layout.border_x;
        elem.layout.y = elem.layout.border_y;
        elem.layout.width = border_width;
        elem.layout.height = border_height;

        // 4. Layout children using Flexbox algorithm
        if (elem.children.items.len > 0) {
            self.layoutFlexChildren(elem);

            // If parent has auto height/width AND didn't use parent constraint, 
            // update it based on children's actual layout
            if ((elem.style.width == .auto and !used_parent_width) or 
                (elem.style.height == .auto and !used_parent_height)) {
                var max_x: f32 = 0;
                var max_y: f32 = 0;
                
                for (elem.children.items) |child| {
                    const child_right = child.layout.margin_x + child.layout.margin_width;
                    const child_bottom = child.layout.margin_y + child.layout.margin_height;
                    max_x = @max(max_x, child_right);
                    max_y = @max(max_y, child_bottom);
                }
                
                // Update content size based on children (add back the starting position)
                // Only if we didn't use parent constraint
                if (elem.style.width == .auto and !used_parent_width) {
                    elem.layout.content_width = max_x - elem.layout.content_x;
                    elem.layout.border_width = elem.layout.content_width + padding_h + border_w;
                    elem.layout.margin_width = elem.layout.border_width + elem.style.margin_left + elem.style.margin_right;
                    elem.layout.width = elem.layout.border_width;
                }
                if (elem.style.height == .auto and !used_parent_height) {
                    elem.layout.content_height = max_y - elem.layout.content_y;
                    elem.layout.border_height = elem.layout.content_height + padding_v + border_w;
                    elem.layout.margin_height = elem.layout.border_height + elem.style.margin_top + elem.style.margin_bottom;
                    elem.layout.height = elem.layout.border_height;
                }
            }
        }
    }

    /// Measure intrinsic size of element's content (pure content, no padding/border)
    fn measureContent(self: *FlexLayout, elem: *Element) ContentSize {
        switch (elem.element_type) {
            .text => {
                if (elem.text_content) |text| {
                    if (self.text_measure) |*tm| {
                        const measured = tm.measure(text, elem.style.font_size);

                        // Return pure content size (no padding/border)
                        return ContentSize{
                            .width = measured.width,
                            .height = tm.lineHeight(elem.style.font_size),
                        };
                    }
                }
                return ContentSize{ .width = 0, .height = 0 };
            },
            .box => {
                // For boxes, measure children to determine content size
                if (elem.children.items.len == 0) {
                    return ContentSize{ .width = 0, .height = 0 };
                }

                // Simple measurement: sum of children (this is a simplification)
                // A proper implementation would recursively layout children in measure mode
                var total_width: f32 = 0;
                var total_height: f32 = 0;

                for (elem.children.items) |child| {
                    const child_size = self.measureContent(child);

                    // Add child's padding and border to get its full size
                    const child_padding_h = child.style.padding_left + child.style.padding_right;
                    const child_padding_v = child.style.padding_top + child.style.padding_bottom;
                    const child_border_w = child.style.border_width * 2.0;
                    const child_margin_h = child.style.margin_left + child.style.margin_right;
                    const child_margin_v = child.style.margin_top + child.style.margin_bottom;

                    const child_full_width = child_size.width + child_padding_h + child_border_w + child_margin_h;
                    const child_full_height = child_size.height + child_padding_v + child_border_w + child_margin_v;

                    if (elem.style.flex_direction == .row or elem.style.flex_direction == .row_reverse) {
                        total_width += child_full_width;
                        total_height = @max(total_height, child_full_height);
                    } else {
                        total_width = @max(total_width, child_full_width);
                        total_height += child_full_height;
                    }
                }

                // Add gap between items
                if (elem.children.items.len > 1) {
                    const gap_total = elem.style.gap * @as(f32, @floatFromInt(elem.children.items.len - 1));
                    if (elem.style.flex_direction == .row or elem.style.flex_direction == .row_reverse) {
                        total_width += gap_total;
                    } else {
                        total_height += gap_total;
                    }
                }

                // Return pure content size (children sizes are already calculated above)
                return ContentSize{
                    .width = total_width,
                    .height = total_height,
                };
            },
        }
    }

    /// Layout children using Flexbox algorithm
    fn layoutFlexChildren(self: *FlexLayout, parent: *Element) void {
        const is_row = parent.style.flex_direction == .row or parent.style.flex_direction == .row_reverse;
        const is_reverse = parent.style.flex_direction == .row_reverse or parent.style.flex_direction == .column_reverse;

        // Available space for flex items (parent's content box)
        const available_main = if (is_row) parent.layout.content_width else parent.layout.content_height;
        const available_cross = if (is_row) parent.layout.content_height else parent.layout.content_width;

        // 1. Measure all children and calculate their base sizes
        var total_base_size: f32 = 0.0;
        var total_grow: f32 = 0.0;
        var total_shrink: f32 = 0.0;
        const num_children = parent.children.items.len;

        for (parent.children.items) |child| {
            // Calculate child's base CONTENT size
            const content_size = self.getFlexBasis(child, available_main, is_row);
            
            // Add padding, border, and margin to get full size
            const padding = if (is_row)
                child.style.padding_left + child.style.padding_right
            else
                child.style.padding_top + child.style.padding_bottom;
            const border = child.style.border_width * 2.0;
            const margin = if (is_row)
                child.style.margin_left + child.style.margin_right
            else
                child.style.margin_top + child.style.margin_bottom;
            
            const full_size = content_size + padding + border + margin;
            total_base_size += full_size;
            total_grow += child.style.flex_grow;
            total_shrink += child.style.flex_shrink;
        }

        // Add gaps
        const total_gap = @as(f32, @floatFromInt(num_children - 1)) * parent.style.gap;
        total_base_size += total_gap;

        // 2. Distribute free space (grow/shrink) - applies to FULL sizes
        const free_space = available_main - total_base_size;

        // 3. Calculate final sizes for each child (store CONTENT size)
        var child_sizes = std.heap.page_allocator.alloc(f32, num_children) catch unreachable;
        defer std.heap.page_allocator.free(child_sizes);

        for (parent.children.items, 0..) |child, idx| {
            // Get base content size
            const content_size = self.getFlexBasis(child, available_main, is_row);
            
            // Calculate padding+border+margin for this child
            const padding = if (is_row)
                child.style.padding_left + child.style.padding_right
            else
                child.style.padding_top + child.style.padding_bottom;
            const border = child.style.border_width * 2.0;
            const margin = if (is_row)
                child.style.margin_left + child.style.margin_right
            else
                child.style.margin_top + child.style.margin_bottom;
            
            var full_size = content_size + padding + border + margin;

            // Grow/shrink applies to the full size
            if (free_space > 0 and total_grow > 0) {
                // Grow
                const grow_share = child.style.flex_grow / total_grow;
                full_size += free_space * grow_share;
            } else if (free_space < 0 and total_shrink > 0) {
                // Shrink
                const shrink_share = child.style.flex_shrink / total_shrink;
                full_size += free_space * shrink_share; // free_space is negative
                full_size = @max(padding + border + margin, full_size); // Don't shrink below padding+border+margin
            }

            // Store CONTENT size (subtract padding+border+margin back out)
            child_sizes[idx] = full_size - padding - border - margin;
        }

        // 4. Position children along main axis (justify-content)
        var main_pos = parent.layout.content_x;
        var cross_pos = parent.layout.content_y;

        if (!is_row) {
            std.mem.swap(f32, &main_pos, &cross_pos);
        }

        // Calculate total used space after flex grow/shrink
        // Need to recalculate with full sizes (content + padding + border + margin)
        var used_space: f32 = 0;
        for (parent.children.items, 0..) |child, idx| {
            const content_size = child_sizes[idx];
            
            const padding = if (is_row)
                child.style.padding_left + child.style.padding_right
            else
                child.style.padding_top + child.style.padding_bottom;
            const border = child.style.border_width * 2.0;
            const margin = if (is_row)
                child.style.margin_left + child.style.margin_right
            else
                child.style.margin_top + child.style.margin_bottom;
            
            used_space += content_size + padding + border + margin;
        }
        used_space += total_gap;

        const remaining_space = available_main - used_space;

        switch (parent.style.justify_content) {
            .flex_start => {}, // Already at start
            .flex_end => {
                main_pos += remaining_space;
            },
            .center => {
                main_pos += remaining_space / 2.0;
            },
            .space_between => {
                // Will distribute space between items
            },
            .space_around => {
                // Will add space around items
                if (num_children > 0) {
                    main_pos += remaining_space / (@as(f32, @floatFromInt(num_children)) * 2.0);
                }
            },
            .space_evenly => {
                // Will add even space
                if (num_children > 0) {
                    main_pos += remaining_space / (@as(f32, @floatFromInt(num_children)) + 1.0);
                }
            },
        }

        // Calculate spacing between items for justify-content
        var item_spacing: f32 = parent.style.gap;
        if (parent.style.justify_content == .space_between and num_children > 1) {
            item_spacing = parent.style.gap + remaining_space / (@as(f32, @floatFromInt(num_children - 1)));
        } else if (parent.style.justify_content == .space_around and num_children > 0) {
            item_spacing = parent.style.gap + remaining_space / @as(f32, @floatFromInt(num_children));
        } else if (parent.style.justify_content == .space_evenly and num_children > 0) {
            item_spacing = parent.style.gap + remaining_space / (@as(f32, @floatFromInt(num_children)) + 1.0);
        }

        // 5. Layout each child
        for (parent.children.items, 0..) |child, i| {
            const child_main_size = child_sizes[i];

            // Determine cross size based on align-items
            const child_cross_size: f32 = switch (parent.style.align_items) {
                .stretch => available_cross,
                else => blk: {
                    // Use child's natural size
                    const natural = self.measureContent(child);
                    break :blk if (is_row) natural.height else natural.width;
                },
            };

            // Calculate child's content area
            // child_main_size from flex basis is already the CONTENT size, use it directly!
            const child_content_main = child_main_size;
            
            // Calculate full size including padding/border/margin for positioning
            const child_border_w = child.style.border_width * 2.0;
            const child_margin_main = if (is_row)
                child.style.margin_left + child.style.margin_right
            else
                child.style.margin_top + child.style.margin_bottom;
            const child_padding_main = if (is_row)
                child.style.padding_left + child.style.padding_right
            else
                child.style.padding_top + child.style.padding_bottom;
            
            const child_border_main = child_content_main + child_padding_main + child_border_w;
            const child_full_main = child_border_main + child_margin_main;

            const child_margin_cross = if (is_row)
                child.style.margin_top + child.style.margin_bottom
            else
                child.style.margin_left + child.style.margin_right;

            const child_padding_cross = if (is_row)
                child.style.padding_top + child.style.padding_bottom
            else
                child.style.padding_left + child.style.padding_right;

            const child_border_cross = child_cross_size - child_margin_cross;
            const child_content_cross = child_border_cross - child_padding_cross - child_border_w;

            // Calculate cross position based on align-items
            var child_cross_pos = cross_pos;
            if (parent.style.align_items == .center) {
                child_cross_pos += (available_cross - child_cross_size) / 2.0;
            } else if (parent.style.align_items == .flex_end) {
                child_cross_pos += available_cross - child_cross_size;
            }

            // Layout child recursively with content area constraints
            if (is_row) {
                self.layout(child, child_content_main, child_content_cross, main_pos, child_cross_pos);
            } else {
                self.layout(child, child_content_cross, child_content_main, child_cross_pos, main_pos);
            }

            // Move to next position on main axis (advance by full size including padding, border, margin)
            main_pos += child_full_main + item_spacing;

            // For space_around, add spacing after each item
            if (parent.style.justify_content == .space_around) {
                main_pos += remaining_space / (@as(f32, @floatFromInt(num_children)) * 2.0);
            }
        }

        // Handle reverse direction by flipping children positions
        if (is_reverse) {
            // TODO: Implement reverse layout
        }
    }

    /// Get the flex basis for a child (returns pure content size)
    fn getFlexBasis(self: *FlexLayout, child: *Element, available: f32, is_row: bool) f32 {
        // Check flex_basis first
        const basis = switch (child.style.flex_basis) {
            .auto => blk: {
                // Use width/height if specified, otherwise measure content
                const size_value = if (is_row) child.style.width else child.style.height;
                break :blk switch (size_value) {
                    .auto => blk2: {
                        const measured = self.measureContent(child);
                        break :blk2 if (is_row) measured.width else measured.height;
                    },
                    .px => |px_val| px_val,
                    .percent => |pct| available * pct,
                };
            },
            .px => |px_val| px_val,
            .percent => |pct| available * pct,
        };

        // Return pure content size (margins are added separately in layoutFlexChildren)
        return basis;
    }
};

const ContentSize = struct {
    width: f32,
    height: f32,
};
