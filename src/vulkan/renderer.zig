const std = @import("std");
const c = @import("../c.zig");

const MAX_FRAMES_IN_FLIGHT = 2;

pub const Renderer = struct {
    command_pool: c.VkCommandPool,
    command_buffers: []c.VkCommandBuffer,
    image_available_semaphores: [MAX_FRAMES_IN_FLIGHT]c.VkSemaphore,
    render_finished_semaphores: [MAX_FRAMES_IN_FLIGHT]c.VkSemaphore,
    in_flight_fences: [MAX_FRAMES_IN_FLIGHT]c.VkFence,
    current_frame: u32,
    allocator: std.mem.Allocator,

    pub fn init(
        allocator: std.mem.Allocator,
        device: c.VkDevice,
        graphics_queue_family: u32,
        swapchain_image_count: u32,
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

        std.log.info("Renderer initialized with {} command buffers", .{swapchain_image_count});

        return Renderer{
            .command_pool = command_pool,
            .command_buffers = command_buffers,
            .image_available_semaphores = image_available_semaphores,
            .render_finished_semaphores = render_finished_semaphores,
            .in_flight_fences = in_flight_fences,
            .current_frame = 0,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: Renderer, device: c.VkDevice) void {
        for (0..MAX_FRAMES_IN_FLIGHT) |i| {
            c.vkDestroySemaphore(device, self.image_available_semaphores[i], null);
            c.vkDestroySemaphore(device, self.render_finished_semaphores[i], null);
            c.vkDestroyFence(device, self.in_flight_fences[i], null);
        }
        self.allocator.free(self.command_buffers);
        c.vkDestroyCommandPool(device, self.command_pool, null);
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
        vertex_buffer: c.VkBuffer,
        vertex_count: u32,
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

        const clear_color = c.VkClearValue{
            .color = c.VkClearColorValue{
                .float32 = [_]f32{ 0.0, 0.0, 0.0, 1.0 }, // Black background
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
            .clearValueCount = 1,
            .pClearValues = &clear_color,
            .pNext = null,
        };

        c.vkCmdBeginRenderPass(command_buffer, &render_pass_info, c.VK_SUBPASS_CONTENTS_INLINE);
        c.vkCmdBindPipeline(command_buffer, c.VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline);

        // Set viewport and scissor dynamically (even though they're static in our case)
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

        // Bind vertex buffer
        const vertex_buffers = [_]c.VkBuffer{vertex_buffer};
        const offsets = [_]c.VkDeviceSize{0};
        c.vkCmdBindVertexBuffers(command_buffer, 0, 1, &vertex_buffers, &offsets);

        // Draw the triangle
        c.vkCmdDraw(command_buffer, vertex_count, 1, 0, 0);

        c.vkCmdEndRenderPass(command_buffer);

        result = c.vkEndCommandBuffer(command_buffer);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to end command buffer. Error code: {}", .{result});
            return error.CommandBufferEndFailed;
        }

        _ = image_index; // Currently unused, but kept for future use
        _ = self;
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
        vertex_buffer: c.VkBuffer,
        vertex_count: u32,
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
            vertex_buffer,
            vertex_count,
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

