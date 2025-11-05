const std = @import("std");
const Element = @import("element.zig").Element;

/// Base event data common to all events
pub const EventBase = struct {
    /// Element that triggered the event
    target: *Element,
    
    /// Element currently handling during propagation (for future bubbling)
    current_target: ?*Element = null,
    
    /// Event phase (for future capturing/bubbling)
    phase: EventPhase = .at_target,
    
    /// Stop propagation to other listeners
    propagation_stopped: bool = false,
    
    /// Stop propagation immediately (even on current element)
    immediate_propagation_stopped: bool = false,
    
    /// Prevent default behavior
    default_prevented: bool = false,
    
    pub fn stopPropagation(self: *EventBase) void {
        self.propagation_stopped = true;
    }
    
    pub fn stopImmediatePropagation(self: *EventBase) void {
        self.immediate_propagation_stopped = true;
        self.propagation_stopped = true;
    }
    
    pub fn preventDefault(self: *EventBase) void {
        self.default_prevented = true;
    }
};

/// Event phase (for future capturing/bubbling implementation)
pub const EventPhase = enum {
    capturing,  // Top-down from root to target
    at_target,  // At the target element
    bubbling,   // Bottom-up from target to root
};

/// Mouse click event
pub const ClickEvent = struct {
    base: EventBase,
    x: f32,
    y: f32,
    button: u32,
    buttons: u32, // Bitmask of all pressed buttons
};

/// Mouse movement event
pub const MouseMoveEvent = struct {
    base: EventBase,
    x: f32,
    y: f32,
    delta_x: f32,
    delta_y: f32,
    buttons: u32,
};

/// Mouse enter event (when pointer enters element)
pub const MouseEnterEvent = struct {
    base: EventBase,
    x: f32,
    y: f32,
};

/// Mouse leave event (when pointer leaves element)
pub const MouseLeaveEvent = struct {
    base: EventBase,
    x: f32,
    y: f32,
};

/// Mouse button down event
pub const MouseDownEvent = struct {
    base: EventBase,
    x: f32,
    y: f32,
    button: u32,
    buttons: u32,
};

/// Mouse button up event
pub const MouseUpEvent = struct {
    base: EventBase,
    x: f32,
    y: f32,
    button: u32,
    buttons: u32,
};

/// Key down event
pub const KeyDownEvent = struct {
    base: EventBase,
    key: i32,
    scancode: i32,
    mods: u32,
    repeat: bool,
};

/// Key up event
pub const KeyUpEvent = struct {
    base: EventBase,
    key: i32,
    scancode: i32,
    mods: u32,
};

/// Character input event (for text input)
pub const CharInputEvent = struct {
    base: EventBase,
    codepoint: u32,
};

/// Focus gained event
pub const FocusEvent = struct {
    base: EventBase,
    related_target: ?*Element = null, // Element losing focus
};

/// Focus lost event
pub const BlurEvent = struct {
    base: EventBase,
    related_target: ?*Element = null, // Element gaining focus
};

/// Type-erased event listener wrapper for internal storage
pub const EventListenerWrapper = struct {
    /// Type ID (hash of the event type name)
    event_type_id: u64,
    
    /// Type-erased handler pointer
    handler_ptr: *const anyopaque,
    
    /// Type-erased invoker function
    invoke: *const fn(*const anyopaque, *Element, *anyopaque, ?*anyopaque) void,
    
    /// User context data
    context: ?*anyopaque,
    
    /// Listen during capture phase (for future use)
    use_capture: bool,
};

/// Generate unique type ID at compile time from type name
pub fn typeId(comptime T: type) u64 {
    const name = @typeName(T);
    return comptime blk: {
        var hash: u64 = 0;
        for (name) |c| {
            hash = hash *% 31 +% c;
        }
        break :blk hash;
    };
}

