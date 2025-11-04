const std = @import("std");
const Vertex = @import("vulkan/pipeline.zig").Vertex;

/// Generate a unit cube (1x1x1) centered at origin
pub fn cube() [8]Vertex {
    return [_]Vertex{
        // Front face (red-ish)
        .{ .position = .{ -0.5, -0.5, 0.5 }, .color = .{ 1.0, 0.0, 0.0 } },
        .{ .position = .{ 0.5, -0.5, 0.5 }, .color = .{ 1.0, 0.5, 0.0 } },
        .{ .position = .{ 0.5, 0.5, 0.5 }, .color = .{ 1.0, 1.0, 0.0 } },
        .{ .position = .{ -0.5, 0.5, 0.5 }, .color = .{ 1.0, 0.0, 0.5 } },
        // Back face (blue-ish)
        .{ .position = .{ -0.5, -0.5, -0.5 }, .color = .{ 0.0, 0.0, 1.0 } },
        .{ .position = .{ 0.5, -0.5, -0.5 }, .color = .{ 0.0, 0.5, 1.0 } },
        .{ .position = .{ 0.5, 0.5, -0.5 }, .color = .{ 0.5, 1.0, 1.0 } },
        .{ .position = .{ -0.5, 0.5, -0.5 }, .color = .{ 0.5, 0.0, 1.0 } },
    };
}

pub fn cubeIndices() [36]u16 {
    return [_]u16{
        0, 1, 2, 2, 3, 0, // Front
        1, 5, 6, 6, 2, 1, // Right
        5, 4, 7, 7, 6, 5, // Back
        4, 0, 3, 3, 7, 4, // Left
        3, 2, 6, 6, 7, 3, // Top
        4, 5, 1, 1, 0, 4, // Bottom
    };
}

/// Generate a UV sphere with given subdivisions
pub fn sphere(allocator: std.mem.Allocator, subdivisions: u32) !struct {
    vertices: []Vertex,
    indices: []u16,
    
    pub fn deinit(self: @This(), alloc: std.mem.Allocator) void {
        alloc.free(self.vertices);
        alloc.free(self.indices);
    }
} {
    const lat_divisions = subdivisions;
    const lon_divisions = subdivisions * 2;
    
    // Calculate vertex count
    const vertex_count = (lat_divisions + 1) * (lon_divisions + 1);
    var vertices = try allocator.alloc(Vertex, vertex_count);
    
    // Generate vertices
    var idx: usize = 0;
    var lat: u32 = 0;
    while (lat <= lat_divisions) : (lat += 1) {
        const theta = @as(f32, @floatFromInt(lat)) * std.math.pi / @as(f32, @floatFromInt(lat_divisions));
        const sin_theta = @sin(theta);
        const cos_theta = @cos(theta);
        
        var lon: u32 = 0;
        while (lon <= lon_divisions) : (lon += 1) {
            const phi = @as(f32, @floatFromInt(lon)) * 2.0 * std.math.pi / @as(f32, @floatFromInt(lon_divisions));
            const sin_phi = @sin(phi);
            const cos_phi = @cos(phi);
            
            const x = cos_phi * sin_theta;
            const y = cos_theta;
            const z = sin_phi * sin_theta;
            
            // Color based on position (rainbow)
            const r = (x + 1.0) * 0.5;
            const g = (y + 1.0) * 0.5;
            const b = (z + 1.0) * 0.5;
            
            vertices[idx] = Vertex{
                .position = .{ x * 0.5, y * 0.5, z * 0.5 }, // Radius 0.5
                .color = .{ r, g, b },
            };
            idx += 1;
        }
    }
    
    // Generate indices
    const index_count = lat_divisions * lon_divisions * 6;
    var indices = try allocator.alloc(u16, index_count);
    
    idx = 0;
    lat = 0;
    while (lat < lat_divisions) : (lat += 1) {
        var lon: u32 = 0;
        while (lon < lon_divisions) : (lon += 1) {
            const first = @as(u16, @intCast(lat * (lon_divisions + 1) + lon));
            const second = @as(u16, @intCast(first + lon_divisions + 1));
            
            indices[idx] = first;
            indices[idx + 1] = second;
            indices[idx + 2] = first + 1;
            
            indices[idx + 3] = second;
            indices[idx + 4] = second + 1;
            indices[idx + 5] = first + 1;
            
            idx += 6;
        }
    }
    
    return .{
        .vertices = vertices,
        .indices = indices,
    };
}

