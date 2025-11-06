const std = @import("std");
const Element = @import("element.zig").Element;
const ElementType = @import("element.zig").ElementType;
const c = @import("../c.zig");
const TextRenderer = @import("../text/text_renderer.zig").TextRenderer;
const LayoutEngine = @import("layout_engine.zig").LayoutEngine;
const TextMeasure = @import("text_measure.zig").TextMeasure;
const event = @import("event.zig");

/// Push constants for UI rectangles
const RectPushConstants = extern struct {
    screen_size: [2]f32,
    position: [2]f32,
    size: [2]f32,
    _padding: [2]f32 = .{ 0.0, 0.0 }, // Padding to align color to 16 bytes
    color: [4]f32,
    border_radius: [4]f32, // Border radius for each corner (TL, TR, BR, BL)
};

/// UI Renderer - renders UI elements to the screen
pub const UIRenderer = struct {
    allocator: std.mem.Allocator,
    device: c.VkDevice,

    // Vulkan resources for rectangle rendering
    pipeline: c.VkPipeline,
    pipeline_layout: c.VkPipelineLayout,

    // Text renderer (optional, for text elements)
    text_renderer: ?*TextRenderer,

    // Layout engine
    layout_engine: LayoutEngine,

    // Viewport dimensions for layout
    viewport_width: f32,
    viewport_height: f32,

    // DPI scaling factor
    content_scale: f32,

    // Event handling state
    hovered_element: ?*Element,
    pressed_element: ?*Element,
    focused_element: ?*Element,
    last_mouse_x: f32,
    last_mouse_y: f32,

    pub fn init(allocator: std.mem.Allocator, device: c.VkDevice, render_pass: c.VkRenderPass, text_renderer: ?*TextRenderer) !UIRenderer {
        // Create pipeline layout with push constants
        const push_constant_range = c.VkPushConstantRange{
            .stageFlags = c.VK_SHADER_STAGE_VERTEX_BIT | c.VK_SHADER_STAGE_FRAGMENT_BIT,
            .offset = 0,
            .size = @sizeOf(RectPushConstants),
        };

        const pipeline_layout_info = c.VkPipelineLayoutCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
            .setLayoutCount = 0,
            .pSetLayouts = null,
            .pushConstantRangeCount = 1,
            .pPushConstantRanges = &push_constant_range,
            .flags = 0,
            .pNext = null,
        };

        var pipeline_layout: c.VkPipelineLayout = undefined;
        const result = c.vkCreatePipelineLayout(device, &pipeline_layout_info, null, &pipeline_layout);
        if (result != c.VK_SUCCESS) return error.PipelineLayoutCreationFailed;
        errdefer c.vkDestroyPipelineLayout(device, pipeline_layout, null);

        // Create pipeline
        const pipeline = try createRectPipeline(allocator, device, render_pass, pipeline_layout);

        // Create text measurer if we have a text renderer
        const text_measure = if (text_renderer) |tr| TextMeasure.init(tr) else null;

        return UIRenderer{
            .allocator = allocator,
            .device = device,
            .pipeline = pipeline,
            .pipeline_layout = pipeline_layout,
            .text_renderer = text_renderer,
            .layout_engine = LayoutEngine.init(allocator, text_measure),
            .viewport_width = 1280.0, // Default, will be updated in render()
            .viewport_height = 720.0,
            .content_scale = 1.0, // Default, will be updated in render()
            .hovered_element = null,
            .pressed_element = null,
            .focused_element = null,
            .last_mouse_x = 0.0,
            .last_mouse_y = 0.0,
        };
    }

    pub fn deinit(self: *UIRenderer) void {
        self.layout_engine.deinit();
        c.vkDestroyPipeline(self.device, self.pipeline, null);
        c.vkDestroyPipelineLayout(self.device, self.pipeline_layout, null);
    }

    /// Recursively scale layout values from points to pixels
    fn scaleLayoutToPixels(self: *UIRenderer, elem: *Element, scale: f32) void {
        // Scale position and dimensions
        elem.layout.x *= scale;
        elem.layout.y *= scale;
        elem.layout.width *= scale;
        elem.layout.height *= scale;

        // Scale box model values
        elem.layout.content_x *= scale;
        elem.layout.content_y *= scale;
        elem.layout.content_width *= scale;
        elem.layout.content_height *= scale;
        elem.layout.border_x *= scale;
        elem.layout.border_y *= scale;
        elem.layout.border_width *= scale;
        elem.layout.border_height *= scale;

        // Scale measured/resolved values (for debugging)
        elem.layout.measured_width *= scale;
        elem.layout.measured_height *= scale;
        elem.layout.resolved_width *= scale;
        elem.layout.resolved_height *= scale;

        // Note: We don't scale font_size here, because it would be permanent.
        // Instead, we apply scaling when rendering text (see renderElement).

        // Recursively scale children
        for (elem.children.items) |child| {
            self.scaleLayoutToPixels(child, scale);
        }
    }

    /// Render a UI tree starting from root
    pub fn render(self: *UIRenderer, root: *Element, command_buffer: c.VkCommandBuffer, width: u32, height: u32, content_scale: f32) !void {
        // Store actual pixel dimensions and content scale for rendering
        self.viewport_width = @as(f32, @floatFromInt(width));
        self.viewport_height = @as(f32, @floatFromInt(height));
        self.content_scale = content_scale;

        // Layout pass - convert pixels to points for DPI-independent layout
        const layout_width = self.viewport_width / content_scale;
        const layout_height = self.viewport_height / content_scale;

        try self.layout_engine.layout(root, layout_width, layout_height);

        // Scale all layout results back to pixels for rendering
        self.scaleLayoutToPixels(root, content_scale);

        // Begin text batching
        if (self.text_renderer) |tr| {
            tr.beginFrame();
            // Tell text renderer about UI pipeline so it can rebind after flushing
            tr.setUIPipeline(self.pipeline, self.pipeline_layout);
        }

        // Bind pipeline
        c.vkCmdBindPipeline(command_buffer, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.pipeline);

        // Render pass - draw all elements
        try self.renderElement(root, command_buffer, width, height);

        // Flush any remaining batched text
        if (self.text_renderer) |tr| {
            try tr.flush(command_buffer, width, height);
        }
    }

    /// Render an element and its children
    fn renderElement(self: *UIRenderer, elem: *Element, command_buffer: c.VkCommandBuffer, width: u32, height: u32) !void {
        switch (elem.element_type) {
            .box => {
                // Draw background rectangle with DPI-scaled border radius
                const border_radius = [4]f32{
                    elem.style.border_radius.top_left * self.content_scale,
                    elem.style.border_radius.top_right * self.content_scale,
                    elem.style.border_radius.bottom_right * self.content_scale,
                    elem.style.border_radius.bottom_left * self.content_scale,
                };
                try self.drawRect(
                    command_buffer,
                    elem.layout.x,
                    elem.layout.y,
                    elem.layout.width,
                    elem.layout.height,
                    elem.style.background_color,
                    border_radius,
                    width,
                    height,
                );
            },
            .text => {
                // Draw text (if text renderer available)
                if (self.text_renderer) |tr| {
                    if (elem.text_content) |text| {
                        // Text should render at border position (not content position)
                        // because text elements don't have "content" - they ARE the content
                        // Apply DPI scaling to font size
                        const pixel_size: u32 = @intFromFloat(@round(elem.style.font_size * self.content_scale));
                        const scaled_font_size = elem.style.font_size * self.content_scale;

                        const metrics = tr.getFontMetrics(pixel_size) catch |err| {
                            std.log.warn("Failed to get font metrics for {}px: {}", .{ pixel_size, err });
                            return;
                        };

                        // Metrics are already scaled to pixel_size
                        // ascent is positive (above baseline), descent is negative (below baseline)
                        // In screen coords (Y down): visual_center = baseline_y - (ascent + descent) / 2
                        // To center text: baseline_y = center_y + (ascent + descent) / 2
                        const center_y = elem.layout.border_y + elem.layout.border_height * 0.5;
                        const baseline_y = center_y + (metrics.ascent + metrics.descent) * 0.5;

                        try tr.drawText(
                            command_buffer,
                            text,
                            elem.layout.border_x,
                            baseline_y,
                            scaled_font_size,
                            elem.style.text_color,
                            width,
                            height,
                        );
                    }
                }
            },
        }

        // Render children (on top of parent)
        for (elem.children.items) |child| {
            try self.renderElement(child, command_buffer, width, height);
        }
    }

    /// Draw a colored rectangle with optional border radius
    fn drawRect(
        self: *UIRenderer,
        command_buffer: c.VkCommandBuffer,
        x: f32,
        y: f32,
        w: f32,
        h: f32,
        color: [4]f32,
        border_radius: [4]f32,
        screen_width: u32,
        screen_height: u32,
    ) !void {
        // Set push constants
        const push_constants = RectPushConstants{
            .screen_size = .{ @floatFromInt(screen_width), @floatFromInt(screen_height) },
            .position = .{ x, y },
            .size = .{ w, h },
            .color = color,
            .border_radius = border_radius,
        };

        c.vkCmdPushConstants(
            command_buffer,
            self.pipeline_layout,
            c.VK_SHADER_STAGE_VERTEX_BIT | c.VK_SHADER_STAGE_FRAGMENT_BIT,
            0,
            @sizeOf(RectPushConstants),
            &push_constants,
        );

        // Draw 6 vertices (2 triangles forming a quad)
        c.vkCmdDraw(command_buffer, 6, 1, 0, 0);
    }

    // === Event Handling ===

    /// Hit test to find the element at the given position
    fn hitTest(root: *Element, x: f32, y: f32) ?*Element {
        // Walk tree in reverse order (children first, back-to-front)
        // This ensures we hit the topmost element
        return hitTestRecursive(root, x, y);
    }

    fn hitTestRecursive(elem: *Element, x: f32, y: f32) ?*Element {
        // Skip if pointer events disabled
        if (!elem.pointer_events) return null;

        // Check children first (reverse order for top-to-bottom)
        var i = elem.children.items.len;
        while (i > 0) {
            i -= 1;
            if (hitTestRecursive(elem.children.items[i], x, y)) |hit| {
                return hit;
            }
        }

        // Check this element
        if (pointInElement(elem, x, y)) {
            return elem;
        }

        return null;
    }

    /// Build path from root to target element (for propagation)
    fn buildPath(allocator: std.mem.Allocator, root: *Element, target: *Element) !std.ArrayList(*Element) {
        var path = std.ArrayList(*Element){};
        errdefer path.deinit(allocator);

        // Build path from target up to root
        var current: ?*Element = target;
        while (current) |elem| {
            try path.insert(allocator, 0, elem); // Insert at beginning
            current = elem.parent;
            if (current == root or current == null) break;
        }

        // Add root if we haven't already
        if (path.items.len == 0 or path.items[0] != root) {
            try path.insert(allocator, 0, root);
        }

        return path;
    }

    /// Dispatch event with proper propagation (capturing → at-target → bubbling)
    fn dispatchEventWithPropagation(
        allocator: std.mem.Allocator,
        root: *Element,
        target: *Element,
        comptime EventType: type,
        event_data: *EventType,
    ) !void {
        // Build propagation path
        var path = try buildPath(allocator, root, target);
        defer path.deinit(allocator);

        // Phase 1: Capturing (root → target, excluding target)
        event_data.base.phase = .capturing;
        for (path.items) |elem| {
            if (elem == target) break; // Stop before target
            if (event_data.base.propagation_stopped) break;

            event_data.base.current_target = elem;
            elem.dispatchEvent(EventType, event_data);
        }

        // Phase 2: At-target
        if (!event_data.base.propagation_stopped) {
            event_data.base.phase = .at_target;
            event_data.base.current_target = target;
            target.dispatchEvent(EventType, event_data);
        }

        // Phase 3: Bubbling (target → root, excluding target)
        if (!event_data.base.propagation_stopped) {
            event_data.base.phase = .bubbling;
            var i = path.items.len;
            while (i > 0) {
                i -= 1;
                const elem = path.items[i];
                if (elem == target) continue; // Skip target (already handled)
                if (event_data.base.propagation_stopped) break;

                event_data.base.current_target = elem;
                elem.dispatchEvent(EventType, event_data);
            }
        }
    }

    /// Check if `child` is a descendant of `ancestor`
    fn isDescendantOf(child: *Element, ancestor: *Element) bool {
        var current = child.parent;
        while (current) |elem| {
            if (elem == ancestor) return true;
            current = elem.parent;
        }
        return false;
    }

    /// Check if point is inside element (including border radius)
    fn pointInElement(elem: *Element, x: f32, y: f32) bool {
        const layout = elem.layout;

        // Basic rectangle bounds check
        if (x < layout.x or x > layout.x + layout.width or
            y < layout.y or y > layout.y + layout.height)
        {
            return false;
        }

        // If no border radius, we're done
        const border_radius = elem.style.border_radius;
        if (border_radius.top_left == 0 and border_radius.top_right == 0 and
            border_radius.bottom_right == 0 and border_radius.bottom_left == 0)
        {
            return true;
        }

        // Check against rounded corners using SDF
        // This matches the logic in the fragment shader
        const rel_x = x - layout.x;
        const rel_y = y - layout.y;
        const w = layout.width;
        const h = layout.height;

        // Determine which corner's radius to use
        var radius: f32 = 0.0;
        if (rel_x < w * 0.5 and rel_y < h * 0.5) {
            radius = border_radius.top_left;
        } else if (rel_x >= w * 0.5 and rel_y < h * 0.5) {
            radius = border_radius.top_right;
        } else if (rel_x >= w * 0.5 and rel_y >= h * 0.5) {
            radius = border_radius.bottom_right;
        } else {
            radius = border_radius.bottom_left;
        }

        // SDF for rounded box (same as shader)
        const half_size = @Vector(2, f32){ w * 0.5, h * 0.5 };
        const center = @Vector(2, f32){ w * 0.5, h * 0.5 };
        const p = @Vector(2, f32){ rel_x, rel_y } - center;
        const q = @abs(p) - half_size + @as(@Vector(2, f32), @splat(radius));
        const d = @sqrt(@max(q[0], 0.0) * @max(q[0], 0.0) + @max(q[1], 0.0) * @max(q[1], 0.0)) +
            @min(@max(q[0], q[1]), 0.0) - radius;

        return d < 0.0;
    }

    /// Handle mouse movement
    pub fn handleMouseMove(self: *UIRenderer, root: *Element, x: f32, y: f32) void {
        const delta_x = x - self.last_mouse_x;
        const delta_y = y - self.last_mouse_y;
        self.last_mouse_x = x;
        self.last_mouse_y = y;

        // Find element under cursor
        const hit_elem = hitTest(root, x, y);

        // Handle hover state changes
        if (hit_elem != self.hovered_element) {
            const prev = self.hovered_element;
            const new = hit_elem;

            // Determine which elements to fire enter/leave on
            // Only fire if we're actually crossing element boundaries (not parent/child)
            const should_fire_leave = if (prev) |p| blk: {
                // Don't fire leave if new element is a child of prev
                break :blk new == null or !isDescendantOf(new.?, p);
            } else false;

            const should_fire_enter = if (new) |n| blk: {
                // Don't fire enter if new element is parent of prev (mouse was already "in" it)
                break :blk prev == null or !isDescendantOf(prev.?, n);
            } else false;

            // Mouse left previous element (only if truly leaving, not entering a child)
            if (should_fire_leave) {
                if (prev) |p| {
                    p.is_hovered = false;
                    var leave_event = event.MouseLeaveEvent{
                        .base = .{ .target = p },
                        .x = x,
                        .y = y,
                    };
                    // MouseLeave does NOT bubble (direct dispatch only)
                    p.dispatchEvent(event.MouseLeaveEvent, &leave_event);
                }
            }

            // Mouse entered new element (only if truly entering, not leaving a child)
            if (should_fire_enter) {
                if (new) |n| {
                    n.is_hovered = true;
                    var enter_event = event.MouseEnterEvent{
                        .base = .{ .target = n },
                        .x = x,
                        .y = y,
                    };
                    // MouseEnter does NOT bubble (direct dispatch only)
                    n.dispatchEvent(event.MouseEnterEvent, &enter_event);
                }
            }

            self.hovered_element = hit_elem;
        }

        // Dispatch move event on hovered element
        if (hit_elem) |elem| {
            var move_event = event.MouseMoveEvent{
                .base = .{ .target = elem },
                .x = x,
                .y = y,
                .delta_x = delta_x,
                .delta_y = delta_y,
                .buttons = 0, // TODO: track button state
            };
            dispatchEventWithPropagation(self.allocator, root, elem, event.MouseMoveEvent, &move_event) catch {
                // Allocation failed, fall back to direct dispatch
                elem.dispatchEvent(event.MouseMoveEvent, &move_event);
            };
        }
    }

    /// Handle mouse button down
    pub fn handleMouseDown(self: *UIRenderer, root: *Element, x: f32, y: f32, button: u32) void {
        const hit_elem = hitTest(root, x, y);

        if (hit_elem) |elem| {
            elem.is_pressed = true;
            self.pressed_element = elem;

            // Dispatch mouse down event
            var down_event = event.MouseDownEvent{
                .base = .{ .target = elem },
                .x = x,
                .y = y,
                .button = button,
                .buttons = @as(u32, 1) << @intCast(button), // TODO: track all buttons
            };
            dispatchEventWithPropagation(self.allocator, root, elem, event.MouseDownEvent, &down_event) catch {
                // Allocation failed, fall back to direct dispatch
                elem.dispatchEvent(event.MouseDownEvent, &down_event);
            };

            // Handle focus
            if (elem.focusable) {
                if (self.focused_element) |prev| {
                    if (prev != elem) {
                        prev.is_focused = false;
                        var blur_event = event.BlurEvent{
                            .base = .{ .target = prev },
                            .related_target = elem,
                        };
                        dispatchEventWithPropagation(self.allocator, root, prev, event.BlurEvent, &blur_event) catch {
                            // Allocation failed, fall back to direct dispatch
                            prev.dispatchEvent(event.BlurEvent, &blur_event);
                        };
                    }
                }
                elem.is_focused = true;
                self.focused_element = elem;
                var focus_event = event.FocusEvent{
                    .base = .{ .target = elem },
                    .related_target = self.focused_element,
                };
                dispatchEventWithPropagation(self.allocator, root, elem, event.FocusEvent, &focus_event) catch {
                    // Allocation failed, fall back to direct dispatch
                    elem.dispatchEvent(event.FocusEvent, &focus_event);
                };
            }
        }
    }

    /// Handle mouse button up
    pub fn handleMouseUp(self: *UIRenderer, root: *Element, x: f32, y: f32, button: u32) void {
        const hit_elem = hitTest(root, x, y);

        // Dispatch mouse up event
        if (hit_elem) |elem| {
            var up_event = event.MouseUpEvent{
                .base = .{ .target = elem },
                .x = x,
                .y = y,
                .button = button,
                .buttons = 0, // TODO: track remaining buttons
            };
            dispatchEventWithPropagation(self.allocator, root, elem, event.MouseUpEvent, &up_event) catch {
                // Allocation failed, fall back to direct dispatch
                elem.dispatchEvent(event.MouseUpEvent, &up_event);
            };
        }

        // If this is the pressed element, dispatch click
        if (self.pressed_element) |pressed| {
            pressed.is_pressed = false;
            if (hit_elem == pressed) {
                var click_event = event.ClickEvent{
                    .base = .{ .target = pressed },
                    .x = x,
                    .y = y,
                    .button = button,
                    .buttons = 0,
                };
                dispatchEventWithPropagation(self.allocator, root, pressed, event.ClickEvent, &click_event) catch {
                    // Allocation failed, fall back to direct dispatch
                    pressed.dispatchEvent(event.ClickEvent, &click_event);
                };
            }
            self.pressed_element = null;
        }
    }

    /// Handle key down
    pub fn handleKeyDown(self: *UIRenderer, key: i32, scancode: i32, mods: u32, repeat: bool) void {
        if (self.focused_element) |elem| {
            var key_event = event.KeyDownEvent{
                .base = .{ .target = elem },
                .key = key,
                .scancode = scancode,
                .mods = mods,
                .repeat = repeat,
            };
            elem.dispatchEvent(event.KeyDownEvent, &key_event);
        }
    }

    /// Handle key up
    pub fn handleKeyUp(self: *UIRenderer, key: i32, scancode: i32, mods: u32) void {
        if (self.focused_element) |elem| {
            var key_event = event.KeyUpEvent{
                .base = .{ .target = elem },
                .key = key,
                .scancode = scancode,
                .mods = mods,
            };
            elem.dispatchEvent(event.KeyUpEvent, &key_event);
        }
    }

    /// Handle character input
    pub fn handleCharInput(self: *UIRenderer, codepoint: u32) void {
        if (self.focused_element) |elem| {
            var char_event = event.CharInputEvent{
                .base = .{ .target = elem },
                .codepoint = codepoint,
            };
            elem.dispatchEvent(event.CharInputEvent, &char_event);
        }
    }
};

/// Create the rectangle rendering pipeline
fn createRectPipeline(
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    render_pass: c.VkRenderPass,
    pipeline_layout: c.VkPipelineLayout,
) !c.VkPipeline {
    // Load shaders
    const vert_embedded = @embedFile("../shaders/ui_rect_vert.spv");
    const vert_shader_code = try allocator.alignedAlloc(u8, @enumFromInt(2), vert_embedded.len);
    defer allocator.free(vert_shader_code);
    @memcpy(vert_shader_code, vert_embedded);

    const frag_embedded = @embedFile("../shaders/ui_rect_frag.spv");
    const frag_shader_code = try allocator.alignedAlloc(u8, @enumFromInt(2), frag_embedded.len);
    defer allocator.free(frag_shader_code);
    @memcpy(frag_shader_code, frag_embedded);

    // Create shader modules
    const vert_shader_module = try createShaderModule(device, vert_shader_code);
    defer c.vkDestroyShaderModule(device, vert_shader_module, null);

    const frag_shader_module = try createShaderModule(device, frag_shader_code);
    defer c.vkDestroyShaderModule(device, frag_shader_module, null);

    // Shader stages
    const vert_stage_info = c.VkPipelineShaderStageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
        .stage = c.VK_SHADER_STAGE_VERTEX_BIT,
        .module = vert_shader_module,
        .pName = "main",
        .pSpecializationInfo = null,
        .flags = 0,
        .pNext = null,
    };

    const frag_stage_info = c.VkPipelineShaderStageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
        .stage = c.VK_SHADER_STAGE_FRAGMENT_BIT,
        .module = frag_shader_module,
        .pName = "main",
        .pSpecializationInfo = null,
        .flags = 0,
        .pNext = null,
    };

    const shader_stages = [_]c.VkPipelineShaderStageCreateInfo{ vert_stage_info, frag_stage_info };

    // No vertex input (we generate vertices in the shader from gl_VertexIndex)
    const vertex_input_info = c.VkPipelineVertexInputStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
        .vertexBindingDescriptionCount = 0,
        .pVertexBindingDescriptions = null,
        .vertexAttributeDescriptionCount = 0,
        .pVertexAttributeDescriptions = null,
        .flags = 0,
        .pNext = null,
    };

    // Input assembly
    const input_assembly = c.VkPipelineInputAssemblyStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology = c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
        .primitiveRestartEnable = c.VK_FALSE,
        .flags = 0,
        .pNext = null,
    };

    // Viewport and scissor (dynamic)
    const viewport_state = c.VkPipelineViewportStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
        .viewportCount = 1,
        .pViewports = null,
        .scissorCount = 1,
        .pScissors = null,
        .flags = 0,
        .pNext = null,
    };

    // Rasterization
    const rasterizer = c.VkPipelineRasterizationStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
        .depthClampEnable = c.VK_FALSE,
        .rasterizerDiscardEnable = c.VK_FALSE,
        .polygonMode = c.VK_POLYGON_MODE_FILL,
        .lineWidth = 1.0,
        .cullMode = 0, // No culling for UI
        .frontFace = c.VK_FRONT_FACE_CLOCKWISE,
        .depthBiasEnable = c.VK_FALSE,
        .depthBiasConstantFactor = 0.0,
        .depthBiasClamp = 0.0,
        .depthBiasSlopeFactor = 0.0,
        .flags = 0,
        .pNext = null,
    };

    // Multisampling
    const multisampling = c.VkPipelineMultisampleStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
        .sampleShadingEnable = c.VK_FALSE,
        .rasterizationSamples = c.VK_SAMPLE_COUNT_1_BIT,
        .minSampleShading = 1.0,
        .pSampleMask = null,
        .alphaToCoverageEnable = c.VK_FALSE,
        .alphaToOneEnable = c.VK_FALSE,
        .flags = 0,
        .pNext = null,
    };

    // Color blending (enable alpha blending for UI)
    const color_blend_attachment = c.VkPipelineColorBlendAttachmentState{
        .colorWriteMask = c.VK_COLOR_COMPONENT_R_BIT | c.VK_COLOR_COMPONENT_G_BIT | c.VK_COLOR_COMPONENT_B_BIT | c.VK_COLOR_COMPONENT_A_BIT,
        .blendEnable = c.VK_TRUE,
        .srcColorBlendFactor = c.VK_BLEND_FACTOR_SRC_ALPHA,
        .dstColorBlendFactor = c.VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
        .colorBlendOp = c.VK_BLEND_OP_ADD,
        .srcAlphaBlendFactor = c.VK_BLEND_FACTOR_ONE,
        .dstAlphaBlendFactor = c.VK_BLEND_FACTOR_ZERO,
        .alphaBlendOp = c.VK_BLEND_OP_ADD,
    };

    const color_blending = c.VkPipelineColorBlendStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
        .logicOpEnable = c.VK_FALSE,
        .logicOp = c.VK_LOGIC_OP_COPY,
        .attachmentCount = 1,
        .pAttachments = &color_blend_attachment,
        .blendConstants = [_]f32{ 0.0, 0.0, 0.0, 0.0 },
        .flags = 0,
        .pNext = null,
    };

    // Dynamic states
    const dynamic_states = [_]c.VkDynamicState{ c.VK_DYNAMIC_STATE_VIEWPORT, c.VK_DYNAMIC_STATE_SCISSOR };
    const dynamic_state = c.VkPipelineDynamicStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
        .dynamicStateCount = dynamic_states.len,
        .pDynamicStates = &dynamic_states,
        .flags = 0,
        .pNext = null,
    };

    // Depth stencil (no depth test for UI)
    const depth_stencil = c.VkPipelineDepthStencilStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
        .depthTestEnable = c.VK_FALSE,
        .depthWriteEnable = c.VK_FALSE,
        .depthCompareOp = c.VK_COMPARE_OP_LESS,
        .depthBoundsTestEnable = c.VK_FALSE,
        .minDepthBounds = 0.0,
        .maxDepthBounds = 1.0,
        .stencilTestEnable = c.VK_FALSE,
        .front = std.mem.zeroes(c.VkStencilOpState),
        .back = std.mem.zeroes(c.VkStencilOpState),
        .flags = 0,
        .pNext = null,
    };

    // Create pipeline
    const pipeline_info = c.VkGraphicsPipelineCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .stageCount = 2,
        .pStages = &shader_stages,
        .pVertexInputState = &vertex_input_info,
        .pInputAssemblyState = &input_assembly,
        .pViewportState = &viewport_state,
        .pRasterizationState = &rasterizer,
        .pMultisampleState = &multisampling,
        .pDepthStencilState = &depth_stencil,
        .pColorBlendState = &color_blending,
        .pDynamicState = &dynamic_state,
        .layout = pipeline_layout,
        .renderPass = render_pass,
        .subpass = 0,
        .basePipelineHandle = null,
        .basePipelineIndex = -1,
        .flags = 0,
        .pNext = null,
        .pTessellationState = null,
    };

    var pipeline: c.VkPipeline = undefined;
    const result = c.vkCreateGraphicsPipelines(device, null, 1, &pipeline_info, null, &pipeline);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create UI rect pipeline. Error code: {}", .{result});
        return error.PipelineCreationFailed;
    }

    return pipeline;
}

fn createShaderModule(device: c.VkDevice, code: []const u8) !c.VkShaderModule {
    const create_info = c.VkShaderModuleCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
        .codeSize = code.len,
        .pCode = @ptrCast(@alignCast(code.ptr)),
        .flags = 0,
        .pNext = null,
    };

    var shader_module: c.VkShaderModule = undefined;
    const result = c.vkCreateShaderModule(device, &create_info, null, &shader_module);
    if (result != c.VK_SUCCESS) {
        return error.ShaderModuleCreationFailed;
    }

    return shader_module;
}
