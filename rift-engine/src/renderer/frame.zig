const std = @import("std");
const c = @import("../c.zig");
const World = @import("../ecs/world.zig").World;
const ComponentType = @import("../ecs/components.zig").ComponentType;
const math = @import("../math.zig");

/// Frame handle for rendering
pub const Frame = struct {
    engine: *@import("../engine.zig").Engine,
    time: f32,
    frame_started: bool,
    
    pub fn init(engine: *@import("../engine.zig").Engine, time: f32) !Frame {
        // Poll events at the start of each frame
        engine.pollEvents();
        
        return Frame{
            .engine = engine,
            .time = time,
            .frame_started = true,
        };
    }
    
    /// Render a world (auto-batched by mesh+material)
    pub fn renderWorld(self: *Frame, world: *World) !void {
        if (!self.frame_started) return error.FrameNotStarted;
        
        // Update uniforms with current time and rotation
        try self.engine.renderer.updateUniformBuffer(
            self.engine.device.logical_device,
            self.time,
            self.engine.swapchain.extent,
        );
        
        // For the demo, we'll render all entities that have both mesh and transform
        // Count how many entities need to be rendered
        var instance_count: u32 = 0;
        var first_mesh_handle: ?u32 = null;
        
        for (world.entities.items) |entity| {
            if (world.meshes.has(entity) and world.transforms.has(entity)) {
                if (first_mesh_handle == null) {
                    const mesh_comp = world.meshes.get(entity).?;
                    first_mesh_handle = mesh_comp.mesh;
                }
                instance_count += 1;
            }
        }
        
        if (instance_count == 0) return;
        const mesh_handle = first_mesh_handle.?;
        const mesh = self.engine.mesh_manager.get(mesh_handle) orelse return error.InvalidMeshHandle;
            
            // Draw the mesh with all instances
            self.engine.renderer.drawFrame(
                self.engine.device.logical_device,
                self.engine.swapchain.swapchain,
                self.engine.device.graphics_queue,
                self.engine.device.present_queue,
                self.engine.pipeline.render_pass,
                self.engine.pipeline.framebuffers,
                self.engine.swapchain.extent,
                self.engine.pipeline.graphics_pipeline,
                self.engine.pipeline.pipeline_layout,
                mesh.vertex_buffer.buffer,
                mesh.vertex_count,
                if (mesh.index_buffer) |*ib| ib.buffer else null,
                mesh.index_count,
            ) catch |err| {
                if (err == error.SwapchainOutOfDate) {
                    // Recreate swapchain
                    std.log.info("Recreating swapchain...", .{});
                    try self.engine.swapchain.recreate(
                        self.engine.device.physical_device,
                        self.engine.device.logical_device,
                        self.engine.surface,
                        self.engine.window.?,
                        self.engine.device.queue_indices.graphics_family.?,
                        self.engine.device.queue_indices.present_family.?,
                    );
                    try self.engine.pipeline.recreateFramebuffers(
                        self.engine.device.logical_device,
                        self.engine.device.physical_device,
                        self.engine.swapchain.extent,
                        self.engine.swapchain.image_views,
                    );
                    return;
                }
                return err;
            };
    }
    
    /// End the frame (call this in defer after beginFrame)
    pub fn end(self: *Frame) void {
        self.frame_started = false;
    }
    
    /// Get access to raw Vulkan context (escape hatch)
    pub fn vulkan(self: *Frame) VulkanContext {
        return VulkanContext{
            .device = self.engine.device.logical_device,
            .physical_device = self.engine.device.physical_device,
            .swapchain = self.engine.swapchain.swapchain,
            .pipeline = self.engine.pipeline.graphics_pipeline,
        };
    }
};

/// Vulkan context for low-level access
pub const VulkanContext = struct {
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    swapchain: c.VkSwapchainKHR,
    pipeline: c.VkPipeline,
};

