const std = @import("std");
const Element = @import("element.zig").Element;
const ElementType = @import("element.zig").ElementType;
const Style = @import("style.zig").Style;
const SizeValue = @import("style.zig").SizeValue;
const FlexDirection = @import("style.zig").FlexDirection;
const JustifyContent = @import("style.zig").JustifyContent;
const AlignItems = @import("style.zig").AlignItems;
const TextMeasure = @import("text_measure.zig").TextMeasure;

const Vec2 = struct {
    x: f32,
    y: f32,
};

const ContentSize = struct {
    width: f32,
    height: f32,
};

const DFSNode = struct {
    element: *Element,
    position: Vec2,
    next_child_offset: Vec2,
    extra_gap: f32 = 0, // Additional spacing for justify-content (space_between, etc)
};

/// Clay-inspired multi-pass layout engine
/// Pass 1: Measure intrinsic content sizes (bottom-up)
/// Pass 2: Size along X-axis (top-down BFS)
/// Pass 3: Size along Y-axis (top-down BFS)
/// Pass 4: Position elements with alignment (top-down DFS)
pub const LayoutEngine = struct {
    allocator: std.mem.Allocator,
    text_measure: ?TextMeasure,
    
    // Per-frame temporary arena (reset each frame)
    arena: std.heap.ArenaAllocator,
    
    pub fn init(allocator: std.mem.Allocator, text_measure: ?TextMeasure) LayoutEngine {
        return .{
            .allocator = allocator,
            .text_measure = text_measure,
            .arena = std.heap.ArenaAllocator.init(allocator),
        };
    }
    
    pub fn deinit(self: *LayoutEngine) void {
        self.arena.deinit();
    }
    
    /// Main entry point for layout calculation
    pub fn layout(self: *LayoutEngine, root: *Element, viewport_width: f32, viewport_height: f32) !void {
        // Reset arena for this frame
        _ = self.arena.reset(.retain_capacity);
        
        // Pass 1: Measure intrinsic content sizes
        _ = self.measurePass(root);
        
        // Pass 2: Size along X-axis
        try self.sizeContainersAlongAxis(root, viewport_width, viewport_height, true);
        
        // Pass 3: Size along Y-axis
        try self.sizeContainersAlongAxis(root, viewport_width, viewport_height, false);
        
        // Pass 4: Position elements
        self.positionPass(root, 0, 0);
    }
    
    /// Pass 1: Measure intrinsic content sizes (bottom-up)
    fn measurePass(self: *LayoutEngine, elem: *Element) ContentSize {
        // Calculate padding + border for this element
        const padding_border_x = elem.style.padding_left + elem.style.padding_right + (elem.style.border_width * 2);
        const padding_border_y = elem.style.padding_top + elem.style.padding_bottom + (elem.style.border_width * 2);
        
        switch (elem.element_type) {
            .text => {
                if (elem.text_content) |text| {
                    if (self.text_measure) |*tm| {
                        const measured = tm.measure(text, elem.style.font_size);
                        const line_height = tm.lineHeight(elem.style.font_size);
                        
                        // Measured size includes padding and border
                        elem.layout.measured_width = measured.width + padding_border_x;
                        elem.layout.measured_height = line_height + padding_border_y;
                        return ContentSize{
                            .width = elem.layout.measured_width,
                            .height = elem.layout.measured_height,
                        };
                    }
                }
                elem.layout.measured_width = padding_border_x;
                elem.layout.measured_height = padding_border_y;
                return ContentSize{ .width = padding_border_x, .height = padding_border_y };
            },
            .box => {
                if (elem.children.items.len == 0) {
                    // Empty box still has padding and border
                    elem.layout.measured_width = padding_border_x;
                    elem.layout.measured_height = padding_border_y;
                    return ContentSize{ .width = padding_border_x, .height = padding_border_y };
                }
                
                // Measure all children first
                var total_width: f32 = 0;
                var total_height: f32 = 0;
                
                for (elem.children.items) |child| {
                    const child_size = self.measurePass(child);
                    
                    if (elem.style.flex_direction == .row or elem.style.flex_direction == .row_reverse) {
                        total_width += child_size.width;
                        total_height = @max(total_height, child_size.height);
                    } else {
                        total_width = @max(total_width, child_size.width);
                        total_height += child_size.height;
                    }
                }
                
                // Add gaps
                if (elem.children.items.len > 1) {
                    const gap_total = elem.style.gap * @as(f32, @floatFromInt(elem.children.items.len - 1));
                    if (elem.style.flex_direction == .row or elem.style.flex_direction == .row_reverse) {
                        total_width += gap_total;
                    } else {
                        total_height += gap_total;
                    }
                }
                
                // Measured size includes children + gaps + padding + border
                elem.layout.measured_width = total_width + padding_border_x;
                elem.layout.measured_height = total_height + padding_border_y;
                
                return ContentSize{
                    .width = elem.layout.measured_width,
                    .height = elem.layout.measured_height,
                };
            },
        }
    }
    
    /// Pass 2 & 3: Size containers along a specific axis (top-down BFS)
    fn sizeContainersAlongAxis(self: *LayoutEngine, root: *Element, viewport_width: f32, viewport_height: f32, x_axis: bool) !void {
        const arena_allocator = self.arena.allocator();
        
        // Set root size based on viewport
        // For root element, auto means "fill viewport", not "fit content"
        if (x_axis) {
            root.layout.resolved_width = switch (root.style.width) {
                .auto => viewport_width,
                .px => |px_val| px_val,
                .percent => |pct| viewport_width * pct,
            };
        } else {
            root.layout.resolved_height = switch (root.style.height) {
                .auto => viewport_height,
                .px => |px_val| px_val,
                .percent => |pct| viewport_height * pct,
            };
        }
        
        // BFS traversal
        var bfs_buffer = std.ArrayList(*Element){};
        defer bfs_buffer.deinit(arena_allocator);
        try bfs_buffer.append(arena_allocator, root);
        
        while (bfs_buffer.items.len > 0) {
            const parent = bfs_buffer.orderedRemove(0);
            
            if (parent.children.items.len == 0) {
                continue;
            }
            
            // Add children to BFS queue
            for (parent.children.items) |child| {
                try bfs_buffer.append(arena_allocator, child);
            }
            
            // Distribute space among children
            self.distributeSpace(parent, x_axis);
        }
    }
    
    /// Distribute space among children of a container
    fn distributeSpace(self: *LayoutEngine, parent: *Element, x_axis: bool) void {
        const arena_allocator = self.arena.allocator();
        
        const is_sizing_along_axis = (x_axis and (parent.style.flex_direction == .row or parent.style.flex_direction == .row_reverse)) or
                                     (!x_axis and (parent.style.flex_direction == .column or parent.style.flex_direction == .column_reverse));
        
        const parent_size = if (x_axis) parent.layout.resolved_width else parent.layout.resolved_height;
        const parent_padding = if (x_axis)
            parent.style.padding_left + parent.style.padding_right
        else
            parent.style.padding_top + parent.style.padding_bottom;
        
        const available_size = parent_size - parent_padding;
        
        if (is_sizing_along_axis) {
            // Sizing along the flex layout axis (main axis)
            self.distributeSizeAlongMainAxis(parent, x_axis, available_size, arena_allocator);
        } else {
            // Sizing perpendicular to the flex layout axis (cross axis)
            self.distributeSizeAlongCrossAxis(parent, x_axis, available_size);
        }
    }
    
    /// Distribute size along the main axis (flex direction)
    fn distributeSizeAlongMainAxis(self: *LayoutEngine, parent: *Element, x_axis: bool, available_size: f32, arena_allocator: std.mem.Allocator) void {
        const num_children = parent.children.items.len;
        
        // Calculate total gap space
        const total_gap = if (num_children > 1)
            parent.style.gap * @as(f32, @floatFromInt(num_children - 1))
        else
            0;
        
        // First pass: Size fixed and percent children, collect growable children
        var inner_content_size: f32 = 0;
        var total_grow: f32 = 0;
        var resizable_buffer = std.ArrayList(*Element){};
        defer resizable_buffer.deinit(arena_allocator);
        
        for (parent.children.items) |child| {
            const size_value = if (x_axis) child.style.width else child.style.height;
            const measured_size = if (x_axis) child.layout.measured_width else child.layout.measured_height;
            
            var child_size: f32 = 0;
            
            switch (size_value) {
                .px => |px_val| {
                    child_size = px_val;
                },
                .percent => |pct| {
                    child_size = available_size * pct;
                },
                .auto => {
                    // Determine if we're sizing along the parent's main axis or cross axis
                    const parent_is_row = parent.style.flex_direction == .row;
                    const sizing_main_axis = (x_axis and parent_is_row) or (!x_axis and !parent_is_row);
                    
                    if (sizing_main_axis) {
                        // Sizing along MAIN axis: auto means "fit content" (unless flex_grow)
                        if (child.style.flex_grow > 0) {
                            child_size = measured_size;
                            total_grow += child.style.flex_grow;
                            resizable_buffer.append(arena_allocator, child) catch unreachable;
                        } else {
                            child_size = measured_size;
                        }
                    } else {
                        // Sizing along CROSS axis: auto means "fill parent"
                        child_size = available_size;
                    }
                },
            }
            
            // Store the size
            if (x_axis) {
                child.layout.resolved_width = child_size;
            } else {
                child.layout.resolved_height = child_size;
            }
            
            inner_content_size += child_size;
        }
        
        // Calculate free space
        const size_to_distribute = available_size - inner_content_size - total_gap;
        
        // Grow/shrink phase
        if (size_to_distribute > 0 and total_grow > 0) {
            // Grow smallest containers first
            self.growContainers(resizable_buffer.items, size_to_distribute, total_grow, x_axis);
        } else if (size_to_distribute < 0) {
            // Shrink largest containers first
            self.shrinkContainers(parent.children.items, size_to_distribute, x_axis);
        }
    }
    
    /// Distribute size along the cross axis (perpendicular to flex direction)
    fn distributeSizeAlongCrossAxis(_: *LayoutEngine, parent: *Element, x_axis: bool, available_size: f32) void {
        for (parent.children.items) |child| {
            const size_value = if (x_axis) child.style.width else child.style.height;
            const measured_size = if (x_axis) child.layout.measured_width else child.layout.measured_height;
            
            var child_size: f32 = 0;
            
            switch (size_value) {
                .px => |px_val| {
                    child_size = px_val;
                },
                .percent => |pct| {
                    child_size = available_size * pct;
                },
                .auto => {
                    if (child.style.flex_grow > 0 or parent.style.align_items == .stretch) {
                        // GROW or STRETCH: fill available space
                        child_size = available_size;
                    } else {
                        // FIT: use measured size
                        child_size = measured_size;
                    }
                },
            }
            
            // Apply min/max constraints
            const min_size = if (x_axis) child.style.min_width else child.style.min_height;
            const max_size = if (x_axis) child.style.max_width else child.style.max_height;
            child_size = @min(@max(child_size, min_size), max_size);
            
            if (x_axis) {
                child.layout.resolved_width = child_size;
            } else {
                child.layout.resolved_height = child_size;
            }
        }
    }
    
    /// Grow containers iteratively (grow smallest first)
    fn growContainers(self: *LayoutEngine, containers: []*Element, size_to_distribute: f32, total_grow: f32, x_axis: bool) void {
        _ = self;
        const remaining_space = size_to_distribute;
        
        for (containers) |child| {
            const grow_share = child.style.flex_grow / total_grow;
            const additional_size = remaining_space * grow_share;
            
            if (x_axis) {
                child.layout.resolved_width += additional_size;
                const max_size = child.style.max_width;
                child.layout.resolved_width = @min(child.layout.resolved_width, max_size);
            } else {
                child.layout.resolved_height += additional_size;
                const max_size = child.style.max_height;
                child.layout.resolved_height = @min(child.layout.resolved_height, max_size);
            }
        }
    }
    
    /// Shrink containers iteratively (shrink largest first)
    fn shrinkContainers(self: *LayoutEngine, containers: []*Element, size_to_distribute: f32, x_axis: bool) void {
        _ = self;
        const remaining_space = size_to_distribute;
        var total_shrink: f32 = 0;
        
        // Calculate total shrink factor
        for (containers) |child| {
            total_shrink += child.style.flex_shrink;
        }
        
        if (total_shrink == 0) {
            return; // Can't shrink anything
        }
        
        for (containers) |child| {
            const shrink_share = child.style.flex_shrink / total_shrink;
            const size_reduction = remaining_space * shrink_share;
            
            if (x_axis) {
                child.layout.resolved_width += size_reduction; // size_reduction is negative
                const min_size = child.style.min_width;
                child.layout.resolved_width = @max(child.layout.resolved_width, min_size);
            } else {
                child.layout.resolved_height += size_reduction;
                const min_size = child.style.min_height;
                child.layout.resolved_height = @max(child.layout.resolved_height, min_size);
            }
        }
    }
    
    /// Pass 4: Position elements with alignment (top-down DFS)
    fn positionPass(self: *LayoutEngine, root: *Element, start_x: f32, start_y: f32) void {
        const arena_allocator = self.arena.allocator();
        
        var dfs_buffer = std.ArrayList(DFSNode){};
        defer dfs_buffer.deinit(arena_allocator);
        
        // Initialize root position
        const root_node = DFSNode{
            .element = root,
            .position = Vec2{ .x = start_x, .y = start_y },
            .next_child_offset = Vec2{
                .x = root.style.padding_left,
                .y = root.style.padding_top,
            },
        };
        
        dfs_buffer.append(arena_allocator, root_node) catch unreachable;
        
        var visited = std.ArrayList(bool){};
        defer visited.deinit(arena_allocator);
        visited.append(arena_allocator, false) catch unreachable;
        
        while (dfs_buffer.items.len > 0) {
            // Copy the current node to avoid pointer invalidation when ArrayList reallocates
            var current_node = dfs_buffer.items[dfs_buffer.items.len - 1];
            const current_elem = current_node.element;
            
            // First visit: set position and prepare for children
            if (!visited.items[dfs_buffer.items.len - 1]) {
                visited.items[dfs_buffer.items.len - 1] = true;
                
                // Set element's bounding box
                const width = current_elem.layout.resolved_width;
                const height = current_elem.layout.resolved_height;
                
                current_elem.layout.border_x = current_node.position.x + current_elem.style.margin_left;
                current_elem.layout.border_y = current_node.position.y + current_elem.style.margin_top;
                current_elem.layout.border_width = width;
                current_elem.layout.border_height = height;
                
                current_elem.layout.content_x = current_elem.layout.border_x + current_elem.style.border_width + current_elem.style.padding_left;
                current_elem.layout.content_y = current_elem.layout.border_y + current_elem.style.border_width + current_elem.style.padding_top;
                current_elem.layout.content_width = width - (current_elem.style.padding_left + current_elem.style.padding_right + current_elem.style.border_width * 2);
                current_elem.layout.content_height = height - (current_elem.style.padding_top + current_elem.style.padding_bottom + current_elem.style.border_width * 2);
                
                // Legacy compatibility
                current_elem.layout.x = current_elem.layout.border_x;
                current_elem.layout.y = current_elem.layout.border_y;
                current_elem.layout.width = current_elem.layout.border_width;
                current_elem.layout.height = current_elem.layout.border_height;
                
                // If no children, pop and continue
                if (current_elem.children.items.len == 0) {
                    _ = dfs_buffer.pop();
                    _ = visited.pop();
                    continue;
                }
                
                // Calculate alignment offsets
                const is_row = current_elem.style.flex_direction == .row or current_elem.style.flex_direction == .row_reverse;
                const extra_gap = self.calculateAlignmentOffsets(&current_node, is_row);
                
                // Add children to DFS stack (in forward order)
                for (current_elem.children.items) |child| {
                    
                    // Calculate child position
                    const child_pos = self.calculateChildPosition(&current_node, child, is_row);
                    
                    const child_node = DFSNode{
                        .element = child,
                        .position = child_pos,
                        .next_child_offset = Vec2{
                            .x = child.style.padding_left,
                            .y = child.style.padding_top,
                        },
                    };
                    
                    dfs_buffer.append(arena_allocator, child_node) catch unreachable;
                    visited.append(arena_allocator, false) catch unreachable;
                    
                    // Update parent's next child offset
                    if (is_row) {
                        current_node.next_child_offset.x += child.layout.resolved_width + current_elem.style.gap + extra_gap;
                    } else {
                        current_node.next_child_offset.y += child.layout.resolved_height + current_elem.style.gap + extra_gap;
                    }
                }
            } else {
                // Second visit: pop from stack
                _ = dfs_buffer.pop();
                _ = visited.pop();
            }
        }
    }
    
    /// Calculate alignment offsets for justify-content
    /// Returns the extra gap to add between children (for space_between, space_around)
    fn calculateAlignmentOffsets(self: *LayoutEngine, node: *DFSNode, is_row: bool) f32 {
        _ = self;
        const parent = node.element;
        
        // Calculate content size
        var content_size: f32 = 0;
        for (parent.children.items) |child| {
            content_size += if (is_row) child.layout.resolved_width else child.layout.resolved_height;
        }
        
        // Add gaps
        const num_children = parent.children.items.len;
        const total_gap = if (num_children > 1)
            parent.style.gap * @as(f32, @floatFromInt(num_children - 1))
        else
            0;
        content_size += total_gap;
        
        // Calculate available space
        const available_space = if (is_row)
            parent.layout.content_width
        else
            parent.layout.content_height;
        
        const extra_space = @max(0, available_space - content_size);
        
        // Apply justify-content
        switch (parent.style.justify_content) {
            .flex_start => {
                return 0;
            },
            .flex_end => {
                if (is_row) {
                    node.next_child_offset.x += extra_space;
                } else {
                    node.next_child_offset.y += extra_space;
                }
                return 0;
            },
            .center => {
                if (is_row) {
                    node.next_child_offset.x += extra_space / 2.0;
                } else {
                    node.next_child_offset.y += extra_space / 2.0;
                }
                return 0;
            },
            .space_between => {
                // Divide extra space evenly between gaps
                if (num_children > 1) {
                    return extra_space / @as(f32, @floatFromInt(num_children - 1));
                }
                return 0;
            },
            .space_around => {
                // Each child gets equal space on both sides
                if (num_children > 0) {
                    const offset = extra_space / (@as(f32, @floatFromInt(num_children)) * 2.0);
                    if (is_row) {
                        node.next_child_offset.x += offset;
                    } else {
                        node.next_child_offset.y += offset;
                    }
                    return offset * 2.0; // space on both sides = 2x offset
                }
                return 0;
            },
            .space_evenly => {
                // Equal space between and around all children
                if (num_children > 0) {
                    const offset = extra_space / (@as(f32, @floatFromInt(num_children)) + 1.0);
                    if (is_row) {
                        node.next_child_offset.x += offset;
                    } else {
                        node.next_child_offset.y += offset;
                    }
                    return offset;
                }
                return 0;
            },
        }
    }
    
    /// Calculate child position with cross-axis alignment
    fn calculateChildPosition(self: *LayoutEngine, parent_node: *DFSNode, child: *Element, is_row: bool) Vec2 {
        _ = self;
        const parent = parent_node.element;
        
        var pos = Vec2{
            .x = parent.layout.border_x + parent_node.next_child_offset.x,
            .y = parent.layout.border_y + parent_node.next_child_offset.y,
        };
        
        // Apply cross-axis alignment (align-items)
        if (is_row) {
            // Main axis is horizontal, align vertically
            const available_height = parent.layout.content_height;
            const child_height = child.layout.resolved_height;
            const extra_space = available_height - child_height;
            
            switch (parent.style.align_items) {
                .flex_start => {},
                .flex_end => {
                    pos.y += extra_space;
                },
                .center => {
                    pos.y += extra_space / 2.0;
                },
                .stretch => {
                    // Already handled in sizing pass
                },
            }
        } else {
            // Main axis is vertical, align horizontally
            const available_width = parent.layout.content_width;
            const child_width = child.layout.resolved_width;
            const extra_space = available_width - child_width;
            
            switch (parent.style.align_items) {
                .flex_start => {},
                .flex_end => {
                    pos.x += extra_space;
                },
                .center => {
                    pos.x += extra_space / 2.0;
                },
                .stretch => {
                    // Already handled in sizing pass
                },
            }
        }
        
        return pos;
    }
    
    /// Resolve a SizeValue to a concrete pixel value
    fn resolveSize(self: *LayoutEngine, size_value: SizeValue, available: f32, measured: f32) f32 {
        _ = self;
        return switch (size_value) {
            .px => |px_val| px_val,
            .percent => |pct| available * pct,
            .auto => measured,
        };
    }
};

