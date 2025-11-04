const std = @import("std");
const c = @import("../c.zig");
const Buffer = @import("buffer.zig").Buffer;

const MAX_FRAMES_IN_FLIGHT = 2;

pub const Renderer = struct {
    command_pool: c.VkCommandPool,
    command_buffers: []c.VkCommandBuffer,
    image_available_semaphores: [MAX_FRAMES_IN_FLIGHT]c.VkSemaphore,
    render_finished_semaphores: [MAX_FRAMES_IN_FLIGHT]c.VkSemaphore,
    in_flight_fences: [MAX_FRAMES_IN_FLIGHT]c.VkFence,
    descriptor_pool: c.VkDescriptorPool,
    descriptor_sets: [MAX_FRAMES_IN_FLIGHT]c.VkDescriptorSet,
    uniform_buffers: [MAX_FRAMES_IN_FLIGHT]Buffer,
    current_frame: u32,
    allocator: std.mem.Allocator,

    pub fn init(
        allocator: std.mem.Allocator,
        device: c.VkDevice,
        physical_device: c.VkPhysicalDevice,
        graphics_queue_family: u32,
        swapchain_image_count: u32,
        descriptor_set_layout: c.VkDescriptorSetLayout,
    ) !Renderer {
        // Create command pool
        const pool_info = c.VkCommandPoolCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
            .queueFamilyIndex = graphics_queue_family,
            .flags = c.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
            .pNext = null,
        };

        var command_pool: c.VkCommandPool = undefined;
        var result = c.vkCreateCommandPool(device, &pool_info, null, &command_pool);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to create command pool. Error code: {}", .{result});
            return error.CommandPoolCreationFailed;
        }
        errdefer c.vkDestroyCommandPool(device, command_pool, null);

        // Allocate command buffers
        const command_buffers = try allocator.alloc(c.VkCommandBuffer, swapchain_image_count);
        errdefer allocator.free(command_buffers);

        const alloc_info = c.VkCommandBufferAllocateInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .commandPool = command_pool,
            .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
            .commandBufferCount = @intCast(swapchain_image_count),
            .pNext = null,
        };

        result = c.vkAllocateCommandBuffers(device, &alloc_info, command_buffers.ptr);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to allocate command buffers. Error code: {}", .{result});
            return error.CommandBufferAllocationFailed;
        }

        // Create synchronization objects
        var image_available_semaphores: [MAX_FRAMES_IN_FLIGHT]c.VkSemaphore = undefined;
        var render_finished_semaphores: [MAX_FRAMES_IN_FLIGHT]c.VkSemaphore = undefined;
        var in_flight_fences: [MAX_FRAMES_IN_FLIGHT]c.VkFence = undefined;

        const semaphore_info = c.VkSemaphoreCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO,
            .flags = 0,
            .pNext = null,
        };

        const fence_info = c.VkFenceCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            .flags = c.VK_FENCE_CREATE_SIGNALED_BIT, // Start signaled so first frame doesn't wait
            .pNext = null,
        };

        for (0..MAX_FRAMES_IN_FLIGHT) |i| {
            result = c.vkCreateSemaphore(device, &semaphore_info, null, &image_available_semaphores[i]);
            if (result != c.VK_SUCCESS) {
                // Clean up previously created sync objects
                for (0..i) |j| {
                    c.vkDestroySemaphore(device, image_available_semaphores[j], null);
                    c.vkDestroySemaphore(device, render_finished_semaphores[j], null);
                    c.vkDestroyFence(device, in_flight_fences[j], null);
                }
                return error.SemaphoreCreationFailed;
            }

            result = c.vkCreateSemaphore(device, &semaphore_info, null, &render_finished_semaphores[i]);
            if (result != c.VK_SUCCESS) {
                c.vkDestroySemaphore(device, image_available_semaphores[i], null);
                for (0..i) |j| {
                    c.vkDestroySemaphore(device, image_available_semaphores[j], null);
                    c.vkDestroySemaphore(device, render_finished_semaphores[j], null);
                    c.vkDestroyFence(device, in_flight_fences[j], null);
                }
                return error.SemaphoreCreationFailed;
            }

            result = c.vkCreateFence(device, &fence_info, null, &in_flight_fences[i]);
            if (result != c.VK_SUCCESS) {
                c.vkDestroySemaphore(device, image_available_semaphores[i], null);
                c.vkDestroySemaphore(device, render_finished_semaphores[i], null);
                for (0..i) |j| {
                    c.vkDestroySemaphore(device, image_available_semaphores[j], null);
                    c.vkDestroySemaphore(device, render_finished_semaphores[j], null);
                    c.vkDestroyFence(device, in_flight_fences[j], null);
                }
                return error.FenceCreationFailed;
            }
        }

        // Create uniform buffers
        const math = @import("../math.zig");
        const ubo_size = @sizeOf(math.UniformBufferObject);
        var uniform_buffers: [MAX_FRAMES_IN_FLIGHT]Buffer = undefined;
        for (0..MAX_FRAMES_IN_FLIGHT) |i| {
            uniform_buffers[i] = try Buffer.init(
                device,
                physical_device,
                ubo_size,
                c.VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT,
                c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
            );
        }
        errdefer for (uniform_buffers) |ub| ub.deinit(device);

        // Create descriptor pool
        const pool_size = c.VkDescriptorPoolSize{
            .type = c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
            .descriptorCount = MAX_FRAMES_IN_FLIGHT,
        };
        const desc_pool_info = c.VkDescriptorPoolCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
            .poolSizeCount = 1,
            .pPoolSizes = &pool_size,
            .maxSets = MAX_FRAMES_IN_FLIGHT,
            .flags = 0,
            .pNext = null,
        };
        var descriptor_pool: c.VkDescriptorPool = undefined;
        result = c.vkCreateDescriptorPool(device, &desc_pool_info, null, &descriptor_pool);
        if (result != c.VK_SUCCESS) return error.DescriptorPoolCreationFailed;
        errdefer c.vkDestroyDescriptorPool(device, descriptor_pool, null);

        // Allocate descriptor sets
        const layouts = [MAX_FRAMES_IN_FLIGHT]c.VkDescriptorSetLayout{ descriptor_set_layout, descriptor_set_layout };
        const desc_alloc_info = c.VkDescriptorSetAllocateInfo{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
            .descriptorPool = descriptor_pool,
            .descriptorSetCount = MAX_FRAMES_IN_FLIGHT,
            .pSetLayouts = &layouts,
            .pNext = null,
        };
        var descriptor_sets: [MAX_FRAMES_IN_FLIGHT]c.VkDescriptorSet = undefined;
        result = c.vkAllocateDescriptorSets(device, &desc_alloc_info, &descriptor_sets);
        if (result != c.VK_SUCCESS) return error.DescriptorSetAllocationFailed;

        // Update descriptor sets
        for (0..MAX_FRAMES_IN_FLIGHT) |i| {
            const buffer_info = c.VkDescriptorBufferInfo{
                .buffer = uniform_buffers[i].buffer,
                .offset = 0,
                .range = ubo_size,
            };
            const descriptor_write = c.VkWriteDescriptorSet{
                .sType = c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
                .dstSet = descriptor_sets[i],
                .dstBinding = 0,
                .dstArrayElement = 0,
                .descriptorType = c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
                .descriptorCount = 1,
                .pBufferInfo = &buffer_info,
                .pImageInfo = null,
                .pTexelBufferView = null,
                .pNext = null,
            };
            c.vkUpdateDescriptorSets(device, 1, &descriptor_write, 0, null);
        }

        std.log.info("Renderer initialized with {} command buffers", .{swapchain_image_count});

        return Renderer{
            .command_pool = command_pool,
            .command_buffers = command_buffers,
            .image_available_semaphores = image_available_semaphores,
            .render_finished_semaphores = render_finished_semaphores,
            .in_flight_fences = in_flight_fences,
            .descriptor_pool = descriptor_pool,
            .descriptor_sets = descriptor_sets,
            .uniform_buffers = uniform_buffers,
            .current_frame = 0,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: Renderer, device: c.VkDevice) void {
        for (self.uniform_buffers) |ub| {
            ub.deinit(device);
        }
        c.vkDestroyDescriptorPool(device, self.descriptor_pool, null);
        for (0..MAX_FRAMES_IN_FLIGHT) |i| {
            c.vkDestroySemaphore(device, self.image_available_semaphores[i], null);
            c.vkDestroySemaphore(device, self.render_finished_semaphores[i], null);
            c.vkDestroyFence(device, self.in_flight_fences[i], null);
        }
        self.allocator.free(self.command_buffers);
        c.vkDestroyCommandPool(device, self.command_pool, null);
    }

    /// Update shared uniform buffer (view/proj) - call once per frame
    pub fn updateSharedUniforms(
        self: Renderer,
        device: c.VkDevice,
        extent: c.VkExtent2D,
    ) !void {
        const math = @import("../math.zig");
        
        const view = math.Mat4.identity();
        const aspect = @as(f32, @floatFromInt(extent.width)) / @as(f32, @floatFromInt(extent.height));
        const fov = std.math.pi / 4.0;
        const proj = math.Mat4.perspective(fov, aspect, 0.1, 100.0);
        
        var ubo = math.UniformBufferObject{
            .view = view,
            .proj = proj,
        };
        const data = std.mem.asBytes(&ubo);
        try self.uniform_buffers[self.current_frame].upload(device, data);
    }
    
    /// Build model matrix from transform
    pub fn buildModelMatrix(transform: @import("../ecs/components.zig").Transform, time: f32) @import("../math.zig").Mat4 {
        const math = @import("../math.zig");
        
        // Rotate THEN translate (correct order for local rotation)
        const translation = math.Mat4.translate(transform.position[0], transform.position[1], transform.position[2]);
        const rot_x = math.Mat4.rotateX(time * 0.5);
        const rot_y = math.Mat4.rotateY(time * 0.7);
        const rotation = math.Mat4.multiply(rot_y, rot_x);
        return math.Mat4.multiply(rotation, translation);
    }
    
    pub fn updateUniformBuffer(self: Renderer, device: c.VkDevice, time: f32, extent: c.VkExtent2D) !void {
        const math = @import("../math.zig");
        
        // 3D rotation on multiple axes for nice cube spin
        const rot_x = math.Mat4.rotateX(time * 0.5);
        const rot_y = math.Mat4.rotateY(time * 0.7);
        const model = math.Mat4.multiply(rot_y, rot_x);
        
        // Camera positioned far back to see entire 22x22x21 grid
        // Grid spans ~63x63x60 units
        const view = math.Mat4.translate(0.0, 0.0, -90.0);
        
        // Perspective projection with wider clip range for large grid
        const aspect = @as(f32, @floatFromInt(extent.width)) / @as(f32, @floatFromInt(extent.height));
        const fov = std.math.pi / 4.0; // 45 degrees
        const proj = math.Mat4.perspective(fov, aspect, 1.0, 200.0);
        
        var ubo = math.UniformBufferObject{
            .model = model,
            .view = view,
            .proj = proj,
        };
        const data = std.mem.asBytes(&ubo);
        try self.uniform_buffers[self.current_frame].upload(device, data);
    }

    pub fn recordCommandBuffer(
        self: Renderer,
        device: c.VkDevice,
        command_buffer: c.VkCommandBuffer,
        image_index: u32,
        render_pass: c.VkRenderPass,
        framebuffer: c.VkFramebuffer,
        extent: c.VkExtent2D,
        pipeline: c.VkPipeline,
        pipeline_layout: c.VkPipelineLayout,
        vertex_buffer: c.VkBuffer,
        vertex_count: u32,
        index_buffer: ?c.VkBuffer,
        index_count: u32,
    ) !void {
        _ = device;

        const begin_info = c.VkCommandBufferBeginInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .flags = 0,
            .pInheritanceInfo = null,
            .pNext = null,
        };

        var result = c.vkBeginCommandBuffer(command_buffer, &begin_info);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to begin command buffer. Error code: {}", .{result});
            return error.CommandBufferBeginFailed;
        }

        const clear_values = [_]c.VkClearValue{
            // Color attachment clear
            c.VkClearValue{
                .color = c.VkClearColorValue{
                    .float32 = [_]f32{ 0.0, 0.0, 0.0, 1.0 }, // Black background
                },
            },
            // Depth attachment clear
            c.VkClearValue{
                .depthStencil = .{
                    .depth = 1.0,
                    .stencil = 0,
                },
            },
        };

        const render_pass_info = c.VkRenderPassBeginInfo{
            .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
            .renderPass = render_pass,
            .framebuffer = framebuffer,
            .renderArea = c.VkRect2D{
                .offset = c.VkOffset2D{ .x = 0, .y = 0 },
                .extent = extent,
            },
            .clearValueCount = 2,
            .pClearValues = &clear_values,
            .pNext = null,
        };

        c.vkCmdBeginRenderPass(command_buffer, &render_pass_info, c.VK_SUBPASS_CONTENTS_INLINE);
        c.vkCmdBindPipeline(command_buffer, c.VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline);

        // Set viewport and scissor dynamically
        const viewport = c.VkViewport{
            .x = 0.0,
            .y = 0.0,
            .width = @floatFromInt(extent.width),
            .height = @floatFromInt(extent.height),
            .minDepth = 0.0,
            .maxDepth = 1.0,
        };
        c.vkCmdSetViewport(command_buffer, 0, 1, &viewport);

        const scissor = c.VkRect2D{
            .offset = c.VkOffset2D{ .x = 0, .y = 0 },
            .extent = extent,
        };
        c.vkCmdSetScissor(command_buffer, 0, 1, &scissor);

        // Bind descriptor sets
        c.vkCmdBindDescriptorSets(
            command_buffer,
            c.VK_PIPELINE_BIND_POINT_GRAPHICS,
            pipeline_layout,
            0,
            1,
            &self.descriptor_sets[self.current_frame],
            0,
            null,
        );

        // Bind vertex buffer
        const vertex_buffers = [_]c.VkBuffer{vertex_buffer};
        const offsets = [_]c.VkDeviceSize{0};
        c.vkCmdBindVertexBuffers(command_buffer, 0, 1, &vertex_buffers, &offsets);

        // Draw with or without index buffer
        if (index_buffer) |ib| {
            c.vkCmdBindIndexBuffer(command_buffer, ib, 0, c.VK_INDEX_TYPE_UINT16);
            c.vkCmdDrawIndexed(command_buffer, index_count, 1, 0, 0, 0); // Single instance
        } else {
            c.vkCmdDraw(command_buffer, vertex_count, 10164, 0, 0); // 10164 instances!
        }

        c.vkCmdEndRenderPass(command_buffer);

        result = c.vkEndCommandBuffer(command_buffer);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to end command buffer. Error code: {}", .{result});
            return error.CommandBufferEndFailed;
        }

        _ = image_index; // Currently unused, but kept for future use
    }

    /// Begin a new frame - acquires swapchain image
    pub fn beginFrame(self: *Renderer, device: c.VkDevice, swapchain: c.VkSwapchainKHR) !u32 {
        // Wait for previous frame
        _ = c.vkWaitForFences(device, 1, &self.in_flight_fences[self.current_frame], c.VK_TRUE, std.math.maxInt(u64));

        // Acquire next image
        var image_index: u32 = undefined;
        const result = c.vkAcquireNextImageKHR(
            device,
            swapchain,
            std.math.maxInt(u64),
            self.image_available_semaphores[self.current_frame],
            null,
            &image_index,
        );

        if (result == c.VK_ERROR_OUT_OF_DATE_KHR) {
            return error.SwapchainOutOfDate;
        } else if (result != c.VK_SUCCESS and result != c.VK_SUBOPTIMAL_KHR) {
            std.log.err("Failed to acquire swapchain image. Error code: {}", .{result});
            return error.ImageAcquisitionFailed;
        }

        // Reset fence only if we're actually going to submit work
        _ = c.vkResetFences(device, 1, &self.in_flight_fences[self.current_frame]);

        return image_index;
    }

    /// Begin recording commands for this frame
    pub fn beginCommandBuffer(
        _: *Renderer,
        _: c.VkDevice,
        command_buffer: c.VkCommandBuffer,
        image_index: u32,
        render_pass: c.VkRenderPass,
        framebuffer: c.VkFramebuffer,
        extent: c.VkExtent2D,
    ) !void {
        // Reset command buffer
        _ = c.vkResetCommandBuffer(command_buffer, 0);

        // Begin command buffer
        const begin_info = c.VkCommandBufferBeginInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .flags = 0,
            .pInheritanceInfo = null,
            .pNext = null,
        };
        const result = c.vkBeginCommandBuffer(command_buffer, &begin_info);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to begin command buffer. Error code: {}", .{result});
            return error.CommandBufferBeginFailed;
        }

        // Begin render pass
        const clear_values = [_]c.VkClearValue{
            c.VkClearValue{ .color = c.VkClearColorValue{ .float32 = [_]f32{ 0.1, 0.2, 0.3, 1.0 } } }, // Dark blue background
            c.VkClearValue{ .depthStencil = c.VkClearDepthStencilValue{ .depth = 1.0, .stencil = 0 } },
        };

        const render_pass_info = c.VkRenderPassBeginInfo{
            .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
            .renderPass = render_pass,
            .framebuffer = framebuffer,
            .renderArea = c.VkRect2D{
                .offset = c.VkOffset2D{ .x = 0, .y = 0 },
                .extent = extent,
            },
            .clearValueCount = clear_values.len,
            .pClearValues = &clear_values,
            .pNext = null,
        };

        c.vkCmdBeginRenderPass(command_buffer, &render_pass_info, c.VK_SUBPASS_CONTENTS_INLINE);

        // Set viewport (required since we use VK_DYNAMIC_STATE_VIEWPORT)
        const viewport = c.VkViewport{
            .x = 0.0,
            .y = 0.0,
            .width = @floatFromInt(extent.width),
            .height = @floatFromInt(extent.height),
            .minDepth = 0.0,
            .maxDepth = 1.0,
        };
        c.vkCmdSetViewport(command_buffer, 0, 1, &viewport);

        // Set scissor (required since we use VK_DYNAMIC_STATE_SCISSOR)
        const scissor = c.VkRect2D{
            .offset = c.VkOffset2D{ .x = 0, .y = 0 },
            .extent = extent,
        };
        c.vkCmdSetScissor(command_buffer, 0, 1, &scissor);

        _ = image_index; // Unused but kept for future use
    }

    /// Record a single draw call with push constants
    pub fn recordDrawCall(
        self: *Renderer,
        command_buffer: c.VkCommandBuffer,
        pipeline: c.VkPipeline,
        pipeline_layout: c.VkPipelineLayout,
        vertex_buffer: c.VkBuffer,
        vertex_count: u32,
        index_buffer: ?c.VkBuffer,
        index_count: u32,
        model_matrix: @import("../math.zig").Mat4,
    ) !void {
        // Push model matrix
        const push_constants = @import("../math.zig").PushConstants{ .model = model_matrix };
        c.vkCmdPushConstants(
            command_buffer,
            pipeline_layout,
            c.VK_SHADER_STAGE_VERTEX_BIT,
            0,
            @sizeOf(@import("../math.zig").PushConstants),
            &push_constants,
        );
        
        // Bind pipeline
        c.vkCmdBindPipeline(command_buffer, c.VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline);

        // Bind vertex buffer
        const offsets = [_]c.VkDeviceSize{0};
        c.vkCmdBindVertexBuffers(command_buffer, 0, 1, &vertex_buffer, &offsets);

        // Bind descriptor sets (uniforms)
        c.vkCmdBindDescriptorSets(
            command_buffer,
            c.VK_PIPELINE_BIND_POINT_GRAPHICS,
            pipeline_layout,
            0,
            1,
            &self.descriptor_sets[self.current_frame],
            0,
            null,
        );

        // Draw
        if (index_buffer) |ib| {
            c.vkCmdBindIndexBuffer(command_buffer, ib, 0, c.VK_INDEX_TYPE_UINT16);
            c.vkCmdDrawIndexed(command_buffer, index_count, 1, 0, 0, 0);
        } else {
            c.vkCmdDraw(command_buffer, vertex_count, 1, 0, 0);
        }
    }

    /// End the frame - submit and present
    pub fn endFrame(
        self: *Renderer,
        _: c.VkDevice,
        command_buffer: c.VkCommandBuffer,
        image_index: u32,
        swapchain: c.VkSwapchainKHR,
        graphics_queue: c.VkQueue,
        present_queue: c.VkQueue,
    ) !void {
        // End render pass
        c.vkCmdEndRenderPass(command_buffer);

        // End command buffer
        var result = c.vkEndCommandBuffer(command_buffer);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to end command buffer. Error code: {}", .{result});
            return error.CommandBufferEndFailed;
        }

        // Submit command buffer
        const wait_semaphores = [_]c.VkSemaphore{self.image_available_semaphores[self.current_frame]};
        const wait_stages = [_]c.VkPipelineStageFlags{c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT};
        const signal_semaphores = [_]c.VkSemaphore{self.render_finished_semaphores[self.current_frame]};

        const submit_info = c.VkSubmitInfo{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = &wait_semaphores,
            .pWaitDstStageMask = &wait_stages,
            .commandBufferCount = 1,
            .pCommandBuffers = &command_buffer,
            .signalSemaphoreCount = 1,
            .pSignalSemaphores = &signal_semaphores,
            .pNext = null,
        };

        result = c.vkQueueSubmit(graphics_queue, 1, &submit_info, self.in_flight_fences[self.current_frame]);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to submit draw command buffer. Error code: {}", .{result});
            return error.QueueSubmitFailed;
        }

        // Present
        const swapchains = [_]c.VkSwapchainKHR{swapchain};
        const present_info = c.VkPresentInfoKHR{
            .sType = c.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = &signal_semaphores,
            .swapchainCount = 1,
            .pSwapchains = &swapchains,
            .pImageIndices = &image_index,
            .pResults = null,
            .pNext = null,
        };

        result = c.vkQueuePresentKHR(present_queue, &present_info);
        if (result == c.VK_ERROR_OUT_OF_DATE_KHR or result == c.VK_SUBOPTIMAL_KHR) {
            return error.SwapchainOutOfDate;
        } else if (result != c.VK_SUCCESS) {
            std.log.err("Failed to present swapchain image. Error code: {}", .{result});
            return error.PresentFailed;
        }

        // Advance frame
        self.current_frame = (self.current_frame + 1) % MAX_FRAMES_IN_FLIGHT;
    }

    pub fn drawFrame(
        self: *Renderer,
        device: c.VkDevice,
        swapchain: c.VkSwapchainKHR,
        graphics_queue: c.VkQueue,
        present_queue: c.VkQueue,
        render_pass: c.VkRenderPass,
        framebuffers: []c.VkFramebuffer,
        extent: c.VkExtent2D,
        pipeline: c.VkPipeline,
        pipeline_layout: c.VkPipelineLayout,
        vertex_buffer: c.VkBuffer,
        vertex_count: u32,
        index_buffer: ?c.VkBuffer,
        index_count: u32,
    ) !void {
        // Wait for previous frame
        _ = c.vkWaitForFences(device, 1, &self.in_flight_fences[self.current_frame], c.VK_TRUE, std.math.maxInt(u64));

        // Acquire next image
        var image_index: u32 = undefined;
        var result = c.vkAcquireNextImageKHR(
            device,
            swapchain,
            std.math.maxInt(u64),
            self.image_available_semaphores[self.current_frame],
            null,
            &image_index,
        );

        if (result == c.VK_ERROR_OUT_OF_DATE_KHR) {
            // Swapchain needs to be recreated (e.g., window resize)
            return error.SwapchainOutOfDate;
        } else if (result != c.VK_SUCCESS and result != c.VK_SUBOPTIMAL_KHR) {
            std.log.err("Failed to acquire swapchain image. Error code: {}", .{result});
            return error.ImageAcquisitionFailed;
        }

        // Reset fence only if we're actually going to submit work
        _ = c.vkResetFences(device, 1, &self.in_flight_fences[self.current_frame]);

        // Record command buffer
        _ = c.vkResetCommandBuffer(self.command_buffers[image_index], 0);
        try self.recordCommandBuffer(
            device,
            self.command_buffers[image_index],
            image_index,
            render_pass,
            framebuffers[image_index],
            extent,
            pipeline,
            pipeline_layout,
            vertex_buffer,
            vertex_count,
            index_buffer,
            index_count,
        );

        // Submit command buffer
        const wait_semaphores = [_]c.VkSemaphore{self.image_available_semaphores[self.current_frame]};
        const wait_stages = [_]c.VkPipelineStageFlags{c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT};
        const signal_semaphores = [_]c.VkSemaphore{self.render_finished_semaphores[self.current_frame]};

        const submit_info = c.VkSubmitInfo{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = &wait_semaphores,
            .pWaitDstStageMask = &wait_stages,
            .commandBufferCount = 1,
            .pCommandBuffers = &self.command_buffers[image_index],
            .signalSemaphoreCount = 1,
            .pSignalSemaphores = &signal_semaphores,
            .pNext = null,
        };

        result = c.vkQueueSubmit(graphics_queue, 1, &submit_info, self.in_flight_fences[self.current_frame]);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to submit draw command buffer. Error code: {}", .{result});
            return error.QueueSubmitFailed;
        }

        // Present
        const swapchains = [_]c.VkSwapchainKHR{swapchain};
        const present_info = c.VkPresentInfoKHR{
            .sType = c.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = &signal_semaphores,
            .swapchainCount = 1,
            .pSwapchains = &swapchains,
            .pImageIndices = &image_index,
            .pResults = null,
            .pNext = null,
        };

        result = c.vkQueuePresentKHR(present_queue, &present_info);
        if (result == c.VK_ERROR_OUT_OF_DATE_KHR or result == c.VK_SUBOPTIMAL_KHR) {
            return error.SwapchainOutOfDate;
        } else if (result != c.VK_SUCCESS) {
            std.log.err("Failed to present swapchain image. Error code: {}", .{result});
            return error.PresentFailed;
        }

        // Move to next frame
        self.current_frame = (self.current_frame + 1) % MAX_FRAMES_IN_FLIGHT;
    }
};
