const std = @import("std");
const Buffer = @import("../vulkan/buffer.zig").Buffer;
const Vertex = @import("../vulkan/pipeline.zig").Vertex;

/// Handle to a mesh resource
pub const MeshHandle = u32;

/// Mesh resource stored in GPU memory
pub const Mesh = struct {
    vertex_buffer: Buffer,
    index_buffer: ?Buffer,
    vertex_count: u32,
    index_count: u32,
    
    pub fn deinit(self: *Mesh, device: anytype) void {
        self.vertex_buffer.deinit(device);
        if (self.index_buffer) |*index_buf| {
            index_buf.deinit(device);
        }
    }
};

/// Mesh manager handles mesh resource creation and storage
pub const MeshManager = struct {
    allocator: std.mem.Allocator,
    meshes: std.ArrayList(Mesh),
    
    pub fn init(allocator: std.mem.Allocator) MeshManager {
        return MeshManager{
            .allocator = allocator,
            .meshes = std.ArrayList(Mesh){},
        };
    }
    
    pub fn deinit(self: *MeshManager, device: anytype) void {
        for (self.meshes.items) |*mesh| {
            mesh.deinit(device);
        }
        self.meshes.deinit(self.allocator);
    }
    
    /// Create a mesh from vertex and index data
    pub fn create(
        self: *MeshManager,
        device: anytype,
        physical_device: anytype,
        command_pool: anytype,
        queue: anytype,
        vertices: []const Vertex,
        indices: ?[]const u16,
    ) !MeshHandle {
        const buffer_module = @import("../vulkan/buffer.zig");
        
        // Create vertex buffer
        const vertex_data = std.mem.sliceAsBytes(vertices);
        const vertex_buffer = try buffer_module.createBufferWithData(
            device,
            physical_device,
            command_pool,
            queue,
            vertex_data,
            @import("../c.zig").VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
        );
        
        // Create index buffer if provided
        var index_buffer: ?Buffer = null;
        var index_count: u32 = 0;
        if (indices) |idx| {
            const index_data = std.mem.sliceAsBytes(idx);
            index_buffer = try buffer_module.createBufferWithData(
                device,
                physical_device,
                command_pool,
                queue,
                index_data,
                @import("../c.zig").VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
            );
            index_count = @intCast(idx.len);
        }
        
        const mesh = Mesh{
            .vertex_buffer = vertex_buffer,
            .index_buffer = index_buffer,
            .vertex_count = @intCast(vertices.len),
            .index_count = index_count,
        };
        
        try self.meshes.append(self.allocator, mesh);
        return @intCast(self.meshes.items.len - 1);
    }
    
    /// Get a mesh by handle
    pub fn get(self: *MeshManager, handle: MeshHandle) ?*Mesh {
        if (handle >= self.meshes.items.len) return null;
        return &self.meshes.items[handle];
    }
};

