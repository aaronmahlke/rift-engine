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
    image_index: u32,
    command_buffer: c.VkCommandBuffer,

    pub fn init(engine: *@import("../engine.zig").Engine, time: f32) !Frame {
        // Poll events at the start of each frame
        engine.pollEvents();

        // Begin frame and acquire image
        const image_index = try engine.renderer.beginFrame(
            engine.device.logical_device,
            engine.swapchain.swapchain,
        );

        // Start recording commands
        const command_buffer = engine.renderer.command_buffers[image_index];
        try engine.renderer.beginCommandBuffer(
            engine.device.logical_device,
            command_buffer,
            image_index,
            engine.pipeline.render_pass,
            engine.pipeline.framebuffers[image_index],
            engine.swapchain.extent,
        );

        // Begin text batching for this frame
        if (engine.text_renderer) |*tr| {
            tr.beginFrame();
        }

        return Frame{
            .engine = engine,
            .time = time,
            .frame_started = true,
            .image_index = image_index,
            .command_buffer = command_buffer,
        };
    }

    /// Render a world (auto-batched by mesh+material)
    pub fn renderWorld(self: *Frame, world: *World) !void {
        if (!self.frame_started) return error.FrameNotStarted;

        // Update shared uniforms (view/proj) once per frame
        try self.engine.renderer.updateSharedUniforms(
            self.engine.device.logical_device,
            self.engine.swapchain.extent,
        );

        // Render each entity separately
        // TODO: Batch by mesh+material for better performance
        for (world.entities.items) |entity| {
            if (!world.meshes.has(entity) or !world.transforms.has(entity)) continue;

            const mesh_comp = world.meshes.get(entity).?;
            const transform = world.transforms.get(entity).?;
            const mesh = self.engine.mesh_manager.get(mesh_comp.mesh) orelse continue;

            // Build model matrix for this entity
            const Renderer = @import("../vulkan/renderer.zig").Renderer;
            const model_matrix = Renderer.buildModelMatrix(transform.*, self.time);

            // Record draw call with push constants
            try self.engine.renderer.recordDrawCall(
                self.command_buffer,
                self.engine.pipeline.graphics_pipeline,
                self.engine.pipeline.pipeline_layout,
                mesh.vertex_buffer.buffer,
                mesh.vertex_count,
                if (mesh.index_buffer) |*ib| ib.buffer else null,
                mesh.index_count,
                model_matrix,
            );
        }
    }

    /// End the frame (call this in defer after beginFrame)
    pub fn end(self: *Frame) void {
        if (!self.frame_started) return;

        // Flush all batched text
        if (self.engine.text_renderer) |*tr| {
            tr.flush(
                self.command_buffer,
                self.engine.swapchain.extent.width,
                self.engine.swapchain.extent.height,
            ) catch |err| {
                std.log.err("Failed to flush text: {}", .{err});
            };
        }

        // End command buffer and submit frame
        self.engine.renderer.endFrame(
            self.engine.device.logical_device,
            self.command_buffer,
            self.image_index,
            self.engine.swapchain.swapchain,
            self.engine.device.graphics_queue,
            self.engine.device.present_queue,
        ) catch |err| {
            if (err == error.SwapchainOutOfDate) {
                std.log.info("Recreating swapchain...", .{});
                self.engine.swapchain.recreate(
                    self.engine.device.physical_device,
                    self.engine.device.logical_device,
                    self.engine.surface,
                    self.engine.window.?,
                    self.engine.device.queue_indices.graphics_family.?,
                    self.engine.device.queue_indices.present_family.?,
                ) catch |e| {
                    std.log.err("Failed to recreate swapchain: {}", .{e});
                    return;
                };
                self.engine.pipeline.recreateFramebuffers(
                    self.engine.device.logical_device,
                    self.engine.device.physical_device,
                    self.engine.swapchain.extent,
                    self.engine.swapchain.image_views,
                ) catch |e| {
                    std.log.err("Failed to recreate framebuffers: {}", .{e});
                    return;
                };
            } else {
                std.log.err("Failed to end frame: {}", .{err});
            }
        };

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

    /// Draw text on screen (if text renderer is available)
    /// Coordinates are in logical window space (e.g., 0-1920 for 1920px window)
    /// Automatically scales to framebuffer resolution for high-DPI displays
    pub fn drawText(
        self: *Frame,
        text: []const u8,
        x: f32,
        y: f32,
        scale: f32,
        color: [4]f32,
    ) !void {
        if (self.engine.text_renderer) |*renderer| {
            // Convert from logical window coordinates to framebuffer coordinates
            // On Retina: window=1920, framebuffer=3840, scale=2.0
            const fb_scale_x = @as(f32, @floatFromInt(self.engine.swapchain.extent.width)) / @as(f32, @floatFromInt(self.engine.window_width));
            const fb_scale_y = @as(f32, @floatFromInt(self.engine.swapchain.extent.height)) / @as(f32, @floatFromInt(self.engine.window_height));
            
            const fb_x = x * fb_scale_x;
            const fb_y = y * fb_scale_y;
            const fb_scale = scale * fb_scale_x;
            
            try renderer.drawText(
                self.command_buffer,
                text,
                fb_x,
                fb_y,
                fb_scale,
                color,
                self.engine.swapchain.extent.width,
                self.engine.swapchain.extent.height,
            );
        }
    }

    /// Get text renderer for direct access (escape hatch for advanced use)
    pub fn getTextRenderer(self: *Frame) ?*@import("../text/text_renderer.zig").TextRenderer {
        if (self.engine.text_renderer) |*renderer| {
            return renderer;
        }
        return null;
    }
};

/// Vulkan context for low-level access
pub const VulkanContext = struct {
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    swapchain: c.VkSwapchainKHR,
    pipeline: c.VkPipeline,
};
