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
};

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

