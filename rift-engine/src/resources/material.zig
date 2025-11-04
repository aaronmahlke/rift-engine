const std = @import("std");

/// Handle to a material resource
pub const MaterialHandle = u32;

/// Material properties
pub const Material = struct {
    color: [4]f32 = .{ 1.0, 1.0, 1.0, 1.0 },
    shader: []const u8 = "default",
    // TODO: Add texture handles, shader properties, etc.
};

/// Material manager handles material resource creation and storage
pub const MaterialManager = struct {
    allocator: std.mem.Allocator,
    materials: std.ArrayList(Material),
    
    pub fn init(allocator: std.mem.Allocator) MaterialManager {
        return MaterialManager{
            .allocator = allocator,
            .materials = std.ArrayList(Material){},
        };
    }
    
    pub fn deinit(self: *MaterialManager) void {
        self.materials.deinit(self.allocator);
    }
    
    /// Create a material
    pub fn create(self: *MaterialManager, material: Material) !MaterialHandle {
        try self.materials.append(self.allocator, material);
        return @intCast(self.materials.items.len - 1);
    }
    
    /// Get a material by handle
    pub fn get(self: *MaterialManager, handle: MaterialHandle) ?*Material {
        if (handle >= self.materials.items.len) return null;
        return &self.materials.items[handle];
    }
};

