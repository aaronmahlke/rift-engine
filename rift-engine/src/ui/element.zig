const std = @import("std");
const Style = @import("style.zig").Style;
const Layout = @import("layout.zig").Layout;
const event = @import("event.zig");
const EventListenerWrapper = event.EventListenerWrapper;

/// Element type
pub const ElementType = enum {
    box, // Container with background
    text, // Text content
};

/// UI Element - node in the UI tree
pub const Element = struct {
    /// Unique identifier
    id: u64,

    /// Element type
    element_type: ElementType,

    /// Tree structure
    parent: ?*Element,
    children: std.ArrayList(*Element),

    /// Styling properties (input to layout)
    style: Style,

    /// Computed layout (output from layout engine)
    layout: Layout,

    /// Text content (only for text elements)
    text_content: ?[]const u8,

    /// Allocator for children list
    allocator: std.mem.Allocator,

    /// Event listeners attached to this element
    event_listeners: std.ArrayList(EventListenerWrapper),

    /// Interaction state
    is_hovered: bool,
    is_pressed: bool,
    is_focused: bool,

    /// Interaction configuration
    pointer_events: bool,
    focusable: bool,

    /// Create a new box element
    pub fn init(allocator: std.mem.Allocator, id: u64, style: Style) !*Element {
        const elem = try allocator.create(Element);
        elem.* = Element{
            .id = id,
            .element_type = .box,
            .parent = null,
            .children = std.ArrayList(*Element){},
            .style = style,
            .layout = Layout{},
            .text_content = null,
            .allocator = allocator,
            .event_listeners = std.ArrayList(EventListenerWrapper){},
            .is_hovered = false,
            .is_pressed = false,
            .is_focused = false,
            .pointer_events = true,
            .focusable = false,
        };
        return elem;
    }

    /// Create a new text element
    pub fn initText(allocator: std.mem.Allocator, id: u64, style: Style, text: []const u8) !*Element {
        // Allocate and copy text
        const text_copy = try allocator.dupe(u8, text);
        errdefer allocator.free(text_copy);

        const elem = try allocator.create(Element);
        elem.* = Element{
            .id = id,
            .element_type = .text,
            .parent = null,
            .children = std.ArrayList(*Element){},
            .style = style,
            .layout = Layout{},
            .text_content = text_copy,
            .allocator = allocator,
            .event_listeners = std.ArrayList(EventListenerWrapper){},
            .is_hovered = false,
            .is_pressed = false,
            .is_focused = false,
            .pointer_events = true,
            .focusable = false,
        };
        return elem;
    }

    /// Add a child element
    pub fn appendChild(self: *Element, child: *Element) !void {
        try self.children.append(self.allocator, child);
        child.parent = self;
    }

    /// Remove a child element
    pub fn removeChild(self: *Element, child: *Element) void {
        for (self.children.items, 0..) |c, i| {
            if (c == child) {
                _ = self.children.orderedRemove(i);
                child.parent = null;
                break;
            }
        }
    }

    /// Free element and all children recursively
    pub fn deinit(self: *Element) void {
        // Free all children first
        for (self.children.items) |child| {
            child.deinit();
        }
        self.children.deinit(self.allocator);

        // Free event listeners
        self.event_listeners.deinit(self.allocator);

        // Free text content if present
        if (self.text_content) |text| {
            self.allocator.free(text);
        }

        // Free self
        self.allocator.destroy(self);
    }

    /// Walk the tree depth-first, calling visitor for each element
    pub fn walk(self: *Element, visitor: *const fn (*Element) void) void {
        visitor(self);
        for (self.children.items) |child| {
            child.walk(visitor);
        }
    }

    /// Find element by ID
    pub fn findById(self: *Element, id: u64) ?*Element {
        if (self.id == id) return self;

        for (self.children.items) |child| {
            if (child.findById(id)) |found| {
                return found;
            }
        }

        return null;
    }

    /// Get depth of this element in the tree
    pub fn depth(self: *Element) usize {
        var d: usize = 0;
        var current = self.parent;
        while (current) |p| {
            d += 1;
            current = p.parent;
        }
        return d;
    }

    /// Print tree structure for debugging
    pub fn debugPrint(self: *Element, indent: usize) void {
        for (0..indent) |_| {
            std.debug.print("  ", .{});
        }
        std.debug.print("Element(id={d}, children={d})\n", .{ self.id, self.children.items.len });

        for (self.children.items) |child| {
            child.debugPrint(indent + 1);
        }
    }

    /// Add event listener to this element
    pub fn addEventListener(
        self: *Element,
        comptime EventType: type,
        handler: *const fn (*Element, *EventType, ?*anyopaque) void,
        context: ?*anyopaque,
        use_capture: bool,
    ) !void {
        // Create type-erased wrapper
        const invoker = struct {
            fn call(handler_ptr: *const anyopaque, element: *Element, event_ptr: *anyopaque, ctx: ?*anyopaque) void {
                const typed_handler: *const fn (*Element, *EventType, ?*anyopaque) void = @ptrCast(@alignCast(handler_ptr));
                const typed_event: *EventType = @ptrCast(@alignCast(event_ptr));
                typed_handler(element, typed_event, ctx);
            }
        }.call;

        const wrapper = EventListenerWrapper{
            .event_type_id = event.typeId(EventType),
            .handler_ptr = @ptrCast(handler),
            .invoke = invoker,
            .context = context,
            .use_capture = use_capture,
        };

        try self.event_listeners.append(self.allocator, wrapper);
    }

    /// Remove event listener from this element
    pub fn removeEventListener(
        self: *Element,
        comptime EventType: type,
        handler: *const fn (*Element, *EventType, ?*anyopaque) void,
    ) void {
        const type_id = event.typeId(EventType);
        const handler_ptr: *const anyopaque = @ptrCast(handler);

        var i: usize = 0;
        while (i < self.event_listeners.items.len) {
            const listener = self.event_listeners.items[i];
            if (listener.event_type_id == type_id and listener.handler_ptr == handler_ptr) {
                _ = self.event_listeners.orderedRemove(i);
                // Don't increment i, check same index again
            } else {
                i += 1;
            }
        }
    }

    /// Dispatch event to listeners on this element
    pub fn dispatchEvent(
        self: *Element,
        comptime EventType: type,
        event_data: *EventType,
    ) void {
        const type_id = event.typeId(EventType);

        // Set current target
        event_data.base.current_target = self;

        // Call all matching listeners
        for (self.event_listeners.items) |listener| {
            // Stop if immediate propagation was stopped
            if (event_data.base.immediate_propagation_stopped) {
                break;
            }

            // Only call listeners for this event type
            if (listener.event_type_id == type_id) {
                // Check if listener phase matches event phase
                const should_invoke = blk: {
                    if (listener.use_capture) {
                        // Capturing listeners only fire during capturing phase
                        break :blk event_data.base.phase == .capturing;
                    } else {
                        // Bubbling listeners fire during at-target and bubbling phases
                        break :blk event_data.base.phase == .at_target or event_data.base.phase == .bubbling;
                    }
                };
                
                if (should_invoke) {
                    listener.invoke(listener.handler_ptr, self, event_data, listener.context);
                }
            }
        }
    }
};

/// Generate unique element IDs
pub const ElementIdGenerator = struct {
    next_id: u64 = 1,

    pub fn init() ElementIdGenerator {
        return .{ .next_id = 1 };
    }

    pub fn generate(self: *ElementIdGenerator) u64 {
        const id = self.next_id;
        self.next_id += 1;
        return id;
    }
};
