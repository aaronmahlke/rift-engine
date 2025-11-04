const std = @import("std");
const Style = @import("style.zig").Style;
const Layout = @import("layout.zig").Layout;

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
