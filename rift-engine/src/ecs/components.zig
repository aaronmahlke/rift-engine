const std = @import("std");

/// Transform component for position, rotation, scale
pub const Transform = struct {
    position: [3]f32 = .{ 0, 0, 0 },
    rotation: [3]f32 = .{ 0, 0, 0 }, // Euler angles in radians
    scale: [3]f32 = .{ 1, 1, 1 },
};

/// Mesh component holds a handle to a mesh resource
pub const MeshComponent = struct {
    mesh: u32, // MeshHandle
};

/// Material component holds a handle to a material resource
pub const MaterialComponent = struct {
    material: u32, // MaterialHandle
};

/// Dirty flag component - marks entity needs re-batching
pub const Dirty = struct {
    value: bool = true,
};

/// Component type enum for type-safe component access
pub const ComponentType = enum {
    transform,
    mesh,
    material,
    dirty,
};
