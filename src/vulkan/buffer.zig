const std = @import("std");
const c = @import("../c.zig");

pub const Buffer = struct {
    buffer: c.VkBuffer,
    memory: c.VkDeviceMemory,
    size: c.VkDeviceSize,

    pub fn init(
        device: c.VkDevice,
        physical_device: c.VkPhysicalDevice,
        size: c.VkDeviceSize,
        usage: c.VkBufferUsageFlags,
        properties: c.VkMemoryPropertyFlags,
    ) !Buffer {
        // Create buffer
        const buffer_info = c.VkBufferCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
            .size = size,
            .usage = usage,
            .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
            .flags = 0,
            .pNext = null,
            .queueFamilyIndexCount = 0,
            .pQueueFamilyIndices = null,
        };

        var buffer: c.VkBuffer = undefined;
        var result = c.vkCreateBuffer(device, &buffer_info, null, &buffer);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to create buffer. Error code: {}", .{result});
            return error.BufferCreationFailed;
        }
        errdefer c.vkDestroyBuffer(device, buffer, null);

        // Get memory requirements
        var mem_requirements: c.VkMemoryRequirements = undefined;
        c.vkGetBufferMemoryRequirements(device, buffer, &mem_requirements);

        // Allocate memory
        const alloc_info = c.VkMemoryAllocateInfo{
            .sType = c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
            .allocationSize = mem_requirements.size,
            .memoryTypeIndex = try findMemoryType(
                physical_device,
                mem_requirements.memoryTypeBits,
                properties,
            ),
            .pNext = null,
        };

        var memory: c.VkDeviceMemory = undefined;
        result = c.vkAllocateMemory(device, &alloc_info, null, &memory);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to allocate buffer memory. Error code: {}", .{result});
            return error.MemoryAllocationFailed;
        }
        errdefer c.vkFreeMemory(device, memory, null);

        // Bind buffer memory
        result = c.vkBindBufferMemory(device, buffer, memory, 0);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to bind buffer memory. Error code: {}", .{result});
            return error.BufferBindingFailed;
        }

        return Buffer{
            .buffer = buffer,
            .memory = memory,
            .size = size,
        };
    }

    pub fn deinit(self: Buffer, device: c.VkDevice) void {
        c.vkDestroyBuffer(device, self.buffer, null);
        c.vkFreeMemory(device, self.memory, null);
    }

    pub fn upload(self: Buffer, device: c.VkDevice, data: []const u8) !void {
        var mapped_data: ?*anyopaque = undefined;
        const result = c.vkMapMemory(device, self.memory, 0, self.size, 0, &mapped_data);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to map buffer memory. Error code: {}", .{result});
            return error.MemoryMapFailed;
        }

        const dest: [*]u8 = @ptrCast(mapped_data);
        @memcpy(dest[0..data.len], data);

        c.vkUnmapMemory(device, self.memory);
    }

    /// Copy data from this buffer to another buffer using a command buffer
    pub fn copyTo(
        self: Buffer,
        device: c.VkDevice,
        command_pool: c.VkCommandPool,
        queue: c.VkQueue,
        dst_buffer: Buffer,
    ) !void {
        // Allocate temporary command buffer
        const alloc_info = c.VkCommandBufferAllocateInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
            .commandPool = command_pool,
            .commandBufferCount = 1,
            .pNext = null,
        };

        var command_buffer: c.VkCommandBuffer = undefined;
        var result = c.vkAllocateCommandBuffers(device, &alloc_info, &command_buffer);
        if (result != c.VK_SUCCESS) {
            return error.CommandBufferAllocationFailed;
        }
        defer c.vkFreeCommandBuffers(device, command_pool, 1, &command_buffer);

        // Begin command buffer
        const begin_info = c.VkCommandBufferBeginInfo{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
            .pInheritanceInfo = null,
            .pNext = null,
        };

        result = c.vkBeginCommandBuffer(command_buffer, &begin_info);
        if (result != c.VK_SUCCESS) {
            return error.CommandBufferBeginFailed;
        }

        // Copy buffer
        const copy_region = c.VkBufferCopy{
            .srcOffset = 0,
            .dstOffset = 0,
            .size = self.size,
        };
        c.vkCmdCopyBuffer(command_buffer, self.buffer, dst_buffer.buffer, 1, &copy_region);

        // End command buffer
        result = c.vkEndCommandBuffer(command_buffer);
        if (result != c.VK_SUCCESS) {
            return error.CommandBufferEndFailed;
        }

        // Submit command buffer
        const submit_info = c.VkSubmitInfo{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO,
            .commandBufferCount = 1,
            .pCommandBuffers = &command_buffer,
            .waitSemaphoreCount = 0,
            .pWaitSemaphores = null,
            .pWaitDstStageMask = null,
            .signalSemaphoreCount = 0,
            .pSignalSemaphores = null,
            .pNext = null,
        };

        result = c.vkQueueSubmit(queue, 1, &submit_info, null);
        if (result != c.VK_SUCCESS) {
            return error.QueueSubmitFailed;
        }

        // Wait for queue to finish
        result = c.vkQueueWaitIdle(queue);
        if (result != c.VK_SUCCESS) {
            return error.QueueWaitFailed;
        }
    }
};

/// Helper function to create a buffer with data using a staging buffer
pub fn createBufferWithData(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    data: []const u8,
    usage: c.VkBufferUsageFlags,
) !Buffer {
    // Create staging buffer
    const staging_buffer = try Buffer.init(
        device,
        physical_device,
        data.len,
        c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
        c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
    );
    defer staging_buffer.deinit(device);

    // Upload data to staging buffer
    try staging_buffer.upload(device, data);

    // Create device-local buffer
    const device_buffer = try Buffer.init(
        device,
        physical_device,
        data.len,
        usage | c.VK_BUFFER_USAGE_TRANSFER_DST_BIT,
        c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
    );
    errdefer device_buffer.deinit(device);

    // Copy staging -> device buffer
    try staging_buffer.copyTo(device, command_pool, queue, device_buffer);

    return device_buffer;
}

fn findMemoryType(
    physical_device: c.VkPhysicalDevice,
    type_filter: u32,
    properties: c.VkMemoryPropertyFlags,
) !u32 {
    var mem_properties: c.VkPhysicalDeviceMemoryProperties = undefined;
    c.vkGetPhysicalDeviceMemoryProperties(physical_device, &mem_properties);

    var i: u32 = 0;
    while (i < mem_properties.memoryTypeCount) : (i += 1) {
        const type_bit = @as(u32, 1) << @intCast(i);
        const has_type = (type_filter & type_bit) != 0;
        const has_properties = (mem_properties.memoryTypes[i].propertyFlags & properties) == properties;

        if (has_type and has_properties) {
            return i;
        }
    }

    return error.NoSuitableMemoryType;
}

