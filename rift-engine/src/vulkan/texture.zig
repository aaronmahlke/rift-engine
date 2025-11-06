const std = @import("std");
const c = @import("../c.zig");

// Import stb_image at module level
const stb = @cImport({
    @cDefine("STB_IMAGE_IMPLEMENTATION", {});
    @cDefine("STBI_ONLY_PNG", {});
    @cDefine("STBI_NO_STDIO", {});
    @cInclude("vendor/stb_image.h");
});

/// Texture resource stored in GPU memory
pub const Texture = struct {
    image: c.VkImage,
    memory: c.VkDeviceMemory,
    view: c.VkImageView,
    sampler: c.VkSampler,
    width: u32,
    height: u32,
    format: c.VkFormat,

    pub fn deinit(self: Texture, device: c.VkDevice) void {
        c.vkDestroySampler(device, self.sampler, null);
        c.vkDestroyImageView(device, self.view, null);
        c.vkDestroyImage(device, self.image, null);
        c.vkFreeMemory(device, self.memory, null);
    }
};

/// Load a texture from a PNG file
pub fn loadFromPNG(
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    file_path: []const u8,
) !Texture {
    // Read file
    const file = try std.fs.cwd().openFile(file_path, .{});
    defer file.close();

    const file_size = (try file.stat()).size;
    const file_data = try allocator.alloc(u8, file_size);
    defer allocator.free(file_data);

    _ = try file.readAll(file_data);

    var width: c_int = 0;
    var height: c_int = 0;
    var channels: c_int = 0;

    const pixels = stb.stbi_load_from_memory(
        file_data.ptr,
        @intCast(file_data.len),
        &width,
        &height,
        &channels,
        4, // Force RGBA
    );

    if (pixels == null) {
        std.log.err("Failed to load PNG: {s}", .{file_path});
        return error.PNGLoadFailed;
    }
    defer stb.stbi_image_free(pixels);

    const image_size = @as(usize, @intCast(width * height * 4));
    const pixel_data: []const u8 = pixels[0..image_size];

    return try createFromPixels(
        device,
        physical_device,
        command_pool,
        queue,
        pixel_data,
        @intCast(width),
        @intCast(height),
        c.VK_FORMAT_R8G8B8A8_SRGB,
    );
}

/// Load texture from raw RGB pixel data in memory (converts to RGBA)
pub fn loadFromMemory(
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    rgb_pixels: []const u8,
    width: u32,
    height: u32,
) !Texture {
    // Convert RGB to RGBA
    const rgba_size = width * height * 4;
    const rgba_pixels = try allocator.alloc(u8, rgba_size);
    defer allocator.free(rgba_pixels);

    var i: usize = 0;
    while (i < width * height) : (i += 1) {
        const src_idx = i * 3;
        const dst_idx = i * 4;
        rgba_pixels[dst_idx + 0] = rgb_pixels[src_idx + 0];
        rgba_pixels[dst_idx + 1] = rgb_pixels[src_idx + 1];
        rgba_pixels[dst_idx + 2] = rgb_pixels[src_idx + 2];
        rgba_pixels[dst_idx + 3] = 255; // Opaque alpha
    }

    return try createFromPixels(
        device,
        physical_device,
        command_pool,
        queue,
        rgba_pixels,
        width,
        height,
        c.VK_FORMAT_R8G8B8A8_UNORM,
    );
}

/// Create a texture from raw pixel data
pub fn createFromPixels(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    pixels: []const u8,
    width: u32,
    height: u32,
    format: c.VkFormat,
) !Texture {
    const Buffer = @import("buffer.zig").Buffer;

    // Create staging buffer
    const staging_buffer = try Buffer.init(
        device,
        physical_device,
        pixels.len,
        c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
        c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
    );
    defer staging_buffer.deinit(device);

    // Upload pixels to staging buffer
    try staging_buffer.upload(device, pixels);

    // Create image
    const image_info = c.VkImageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .imageType = c.VK_IMAGE_TYPE_2D,
        .extent = c.VkExtent3D{
            .width = width,
            .height = height,
            .depth = 1,
        },
        .mipLevels = 1,
        .arrayLayers = 1,
        .format = format,
        .tiling = c.VK_IMAGE_TILING_OPTIMAL,
        .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
        .usage = c.VK_IMAGE_USAGE_TRANSFER_DST_BIT | c.VK_IMAGE_USAGE_SAMPLED_BIT,
        .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
        .samples = c.VK_SAMPLE_COUNT_1_BIT,
        .flags = 0,
        .pNext = null,
        .queueFamilyIndexCount = 0,
        .pQueueFamilyIndices = null,
    };

    var image: c.VkImage = undefined;
    var result = c.vkCreateImage(device, &image_info, null, &image);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create image. Error code: {}", .{result});
        return error.ImageCreationFailed;
    }
    errdefer c.vkDestroyImage(device, image, null);

    // Allocate image memory
    var mem_requirements: c.VkMemoryRequirements = undefined;
    c.vkGetImageMemoryRequirements(device, image, &mem_requirements);

    const alloc_info = c.VkMemoryAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .allocationSize = mem_requirements.size,
        .memoryTypeIndex = try findMemoryType(
            physical_device,
            mem_requirements.memoryTypeBits,
            c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
        ),
        .pNext = null,
    };

    var memory: c.VkDeviceMemory = undefined;
    result = c.vkAllocateMemory(device, &alloc_info, null, &memory);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to allocate image memory. Error code: {}", .{result});
        return error.MemoryAllocationFailed;
    }
    errdefer c.vkFreeMemory(device, memory, null);

    result = c.vkBindImageMemory(device, image, memory, 0);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to bind image memory. Error code: {}", .{result});
        return error.ImageBindingFailed;
    }

    // Transition image layout and copy buffer to image
    try transitionImageLayout(
        device,
        command_pool,
        queue,
        image,
        format,
        c.VK_IMAGE_LAYOUT_UNDEFINED,
        c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
    );

    try copyBufferToImage(
        device,
        command_pool,
        queue,
        staging_buffer.buffer,
        image,
        width,
        height,
    );

    try transitionImageLayout(
        device,
        command_pool,
        queue,
        image,
        format,
        c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
        c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
    );

    // Create image view
    const view_info = c.VkImageViewCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .image = image,
        .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
        .format = format,
        .subresourceRange = c.VkImageSubresourceRange{
            .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = 1,
        },
        .components = c.VkComponentMapping{
            .r = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .g = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .b = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .a = c.VK_COMPONENT_SWIZZLE_IDENTITY,
        },
        .flags = 0,
        .pNext = null,
    };

    var view: c.VkImageView = undefined;
    result = c.vkCreateImageView(device, &view_info, null, &view);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create image view. Error code: {}", .{result});
        return error.ImageViewCreationFailed;
    }
    errdefer c.vkDestroyImageView(device, view, null);

    // Create sampler
    const sampler_info = c.VkSamplerCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
        .magFilter = c.VK_FILTER_LINEAR,
        .minFilter = c.VK_FILTER_LINEAR,
        .addressModeU = c.VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeV = c.VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeW = c.VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .anisotropyEnable = c.VK_FALSE,
        .maxAnisotropy = 1.0,
        .borderColor = c.VK_BORDER_COLOR_INT_OPAQUE_BLACK,
        .unnormalizedCoordinates = c.VK_FALSE,
        .compareEnable = c.VK_FALSE,
        .compareOp = c.VK_COMPARE_OP_ALWAYS,
        .mipmapMode = c.VK_SAMPLER_MIPMAP_MODE_LINEAR,
        .mipLodBias = 0.0,
        .minLod = 0.0,
        .maxLod = 0.0,
        .flags = 0,
        .pNext = null,
    };

    var sampler: c.VkSampler = undefined;
    result = c.vkCreateSampler(device, &sampler_info, null, &sampler);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create sampler. Error code: {}", .{result});
        return error.SamplerCreationFailed;
    }

    return Texture{
        .image = image,
        .memory = memory,
        .view = view,
        .sampler = sampler,
        .width = width,
        .height = height,
        .format = format,
    };
}

/// Create a 2D array texture from multiple layers
pub fn createArrayFromLayers(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    layers: []const []const u8, // Array of pixel data for each layer
    width: u32,
    height: u32,
    format: c.VkFormat,
) !Texture {
    const Buffer = @import("buffer.zig").Buffer;
    const layer_count: u32 = @intCast(layers.len);
    
    if (layer_count == 0) return error.NoLayers;
    
    // Calculate total size for all layers
    const bytes_per_pixel: usize = switch (format) {
        c.VK_FORMAT_R8_UNORM => 1,
        c.VK_FORMAT_R8G8B8A8_SRGB, c.VK_FORMAT_R8G8B8A8_UNORM => 4,
        else => return error.UnsupportedFormat,
    };
    const layer_size = @as(usize, width) * @as(usize, height) * bytes_per_pixel;
    const total_size = layer_size * layer_count;
    
    // Create staging buffer
    const staging_buffer = try Buffer.init(
        device,
        physical_device,
        total_size,
        c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
        c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
    );
    defer staging_buffer.deinit(device);
    
    // Map and upload all layers to staging buffer
    var data: ?*anyopaque = null;
    var result = c.vkMapMemory(device, staging_buffer.memory, 0, total_size, 0, &data);
    if (result != c.VK_SUCCESS) return error.MemoryMapFailed;
    defer c.vkUnmapMemory(device, staging_buffer.memory);
    
    for (layers, 0..) |layer_pixels, i| {
        const offset = i * layer_size;
        const dest_ptr: [*]u8 = @ptrCast(data.?);
        const dest_slice = dest_ptr[offset..offset + layer_size];
        @memcpy(dest_slice, layer_pixels[0..layer_size]);
    }
    
    // Create array image
    const image_info = c.VkImageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .imageType = c.VK_IMAGE_TYPE_2D,
        .extent = c.VkExtent3D{
            .width = width,
            .height = height,
            .depth = 1,
        },
        .mipLevels = 1,
        .arrayLayers = layer_count, // Multiple layers for array
        .format = format,
        .tiling = c.VK_IMAGE_TILING_OPTIMAL,
        .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
        .usage = c.VK_IMAGE_USAGE_TRANSFER_DST_BIT | c.VK_IMAGE_USAGE_SAMPLED_BIT,
        .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
        .samples = c.VK_SAMPLE_COUNT_1_BIT,
        .flags = 0,
        .pNext = null,
        .queueFamilyIndexCount = 0,
        .pQueueFamilyIndices = null,
    };
    
    var image: c.VkImage = undefined;
    result = c.vkCreateImage(device, &image_info, null, &image);
    if (result != c.VK_SUCCESS) return error.ImageCreationFailed;
    errdefer c.vkDestroyImage(device, image, null);
    
    // Allocate memory
    var mem_requirements: c.VkMemoryRequirements = undefined;
    c.vkGetImageMemoryRequirements(device, image, &mem_requirements);
    
    const alloc_info = c.VkMemoryAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .allocationSize = mem_requirements.size,
        .memoryTypeIndex = try findMemoryType(
            physical_device,
            mem_requirements.memoryTypeBits,
            c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
        ),
        .pNext = null,
    };
    
    var memory: c.VkDeviceMemory = undefined;
    result = c.vkAllocateMemory(device, &alloc_info, null, &memory);
    if (result != c.VK_SUCCESS) return error.MemoryAllocationFailed;
    errdefer c.vkFreeMemory(device, memory, null);
    
    result = c.vkBindImageMemory(device, image, memory, 0);
    if (result != c.VK_SUCCESS) return error.ImageBindingFailed;
    
    // Transition to transfer dst
    try transitionArrayImageLayout(
        device,
        command_pool,
        queue,
        image,
        format,
        c.VK_IMAGE_LAYOUT_UNDEFINED,
        c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
        layer_count,
    );
    
    // Copy from staging buffer to image (all layers)
    try copyBufferToArrayImage(device, command_pool, queue, staging_buffer.buffer, image, width, height, layer_count);
    
    // Transition to shader read
    try transitionArrayImageLayout(
        device,
        command_pool,
        queue,
        image,
        format,
        c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
        c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
        layer_count,
    );
    
    // Create image view for array
    const view_info = c.VkImageViewCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .image = image,
        .viewType = c.VK_IMAGE_VIEW_TYPE_2D_ARRAY, // Array view
        .format = format,
        .subresourceRange = c.VkImageSubresourceRange{
            .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = layer_count, // All layers
        },
        .components = c.VkComponentMapping{
            .r = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .g = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .b = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .a = c.VK_COMPONENT_SWIZZLE_IDENTITY,
        },
        .flags = 0,
        .pNext = null,
    };
    
    var view: c.VkImageView = undefined;
    result = c.vkCreateImageView(device, &view_info, null, &view);
    if (result != c.VK_SUCCESS) return error.ImageViewCreationFailed;
    errdefer c.vkDestroyImageView(device, view, null);
    
    // Create sampler with NEAREST filtering for crisp text (no blur)
    const sampler_info = c.VkSamplerCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
        .magFilter = c.VK_FILTER_NEAREST,
        .minFilter = c.VK_FILTER_NEAREST,
        .addressModeU = c.VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeV = c.VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeW = c.VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .anisotropyEnable = c.VK_FALSE,
        .maxAnisotropy = 1.0,
        .borderColor = c.VK_BORDER_COLOR_INT_OPAQUE_BLACK,
        .unnormalizedCoordinates = c.VK_FALSE,
        .compareEnable = c.VK_FALSE,
        .compareOp = c.VK_COMPARE_OP_ALWAYS,
        .mipmapMode = c.VK_SAMPLER_MIPMAP_MODE_NEAREST,
        .mipLodBias = 0.0,
        .minLod = 0.0,
        .maxLod = 0.0,
        .flags = 0,
        .pNext = null,
    };
    
    var sampler: c.VkSampler = undefined;
    result = c.vkCreateSampler(device, &sampler_info, null, &sampler);
    if (result != c.VK_SUCCESS) return error.SamplerCreationFailed;
    
    return Texture{
        .image = image,
        .memory = memory,
        .view = view,
        .sampler = sampler,
        .width = width,
        .height = height,
        .format = format,
    };
}

fn transitionArrayImageLayout(
    device: c.VkDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    image: c.VkImage,
    format: c.VkFormat,
    old_layout: c.VkImageLayout,
    new_layout: c.VkImageLayout,
    layer_count: u32,
) !void {
    _ = format;
    
    const alloc_info = c.VkCommandBufferAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        .commandPool = command_pool,
        .commandBufferCount = 1,
        .pNext = null,
    };
    
    var command_buffer: c.VkCommandBuffer = undefined;
    var result = c.vkAllocateCommandBuffers(device, &alloc_info, &command_buffer);
    if (result != c.VK_SUCCESS) return error.CommandBufferAllocationFailed;
    defer c.vkFreeCommandBuffers(device, command_pool, 1, &command_buffer);
    
    const begin_info = c.VkCommandBufferBeginInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
        .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
        .pInheritanceInfo = null,
        .pNext = null,
    };
    
    result = c.vkBeginCommandBuffer(command_buffer, &begin_info);
    if (result != c.VK_SUCCESS) return error.CommandBufferBeginFailed;
    
    var barrier = c.VkImageMemoryBarrier{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .oldLayout = old_layout,
        .newLayout = new_layout,
        .srcQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
        .image = image,
        .subresourceRange = c.VkImageSubresourceRange{
            .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = layer_count, // All layers
        },
        .srcAccessMask = 0,
        .dstAccessMask = 0,
        .pNext = null,
    };
    
    var source_stage: c.VkPipelineStageFlags = undefined;
    var dest_stage: c.VkPipelineStageFlags = undefined;
    
    if (old_layout == c.VK_IMAGE_LAYOUT_UNDEFINED and new_layout == c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL) {
        barrier.srcAccessMask = 0;
        barrier.dstAccessMask = c.VK_ACCESS_TRANSFER_WRITE_BIT;
        source_stage = c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT;
        dest_stage = c.VK_PIPELINE_STAGE_TRANSFER_BIT;
    } else if (old_layout == c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL and new_layout == c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL) {
        barrier.srcAccessMask = c.VK_ACCESS_TRANSFER_WRITE_BIT;
        barrier.dstAccessMask = c.VK_ACCESS_SHADER_READ_BIT;
        source_stage = c.VK_PIPELINE_STAGE_TRANSFER_BIT;
        dest_stage = c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;
    } else {
        return error.UnsupportedLayoutTransition;
    }
    
    c.vkCmdPipelineBarrier(
        command_buffer,
        source_stage,
        dest_stage,
        0,
        0,
        null,
        0,
        null,
        1,
        &barrier,
    );
    
    result = c.vkEndCommandBuffer(command_buffer);
    if (result != c.VK_SUCCESS) return error.CommandBufferEndFailed;
    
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
    if (result != c.VK_SUCCESS) return error.QueueSubmitFailed;
    
    result = c.vkQueueWaitIdle(queue);
    if (result != c.VK_SUCCESS) return error.QueueWaitFailed;
}

fn copyBufferToArrayImage(
    device: c.VkDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    buffer: c.VkBuffer,
    image: c.VkImage,
    width: u32,
    height: u32,
    layer_count: u32,
) !void {
    const alloc_info = c.VkCommandBufferAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        .commandPool = command_pool,
        .commandBufferCount = 1,
        .pNext = null,
    };
    
    var command_buffer: c.VkCommandBuffer = undefined;
    var result = c.vkAllocateCommandBuffers(device, &alloc_info, &command_buffer);
    if (result != c.VK_SUCCESS) return error.CommandBufferAllocationFailed;
    defer c.vkFreeCommandBuffers(device, command_pool, 1, &command_buffer);
    
    const begin_info = c.VkCommandBufferBeginInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
        .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
        .pInheritanceInfo = null,
        .pNext = null,
    };
    
    result = c.vkBeginCommandBuffer(command_buffer, &begin_info);
    if (result != c.VK_SUCCESS) return error.CommandBufferBeginFailed;
    
    // Copy each layer
    const layer_size = width * height; // Assumes 1 byte per pixel (R8_UNORM)
    var layer: u32 = 0;
    while (layer < layer_count) : (layer += 1) {
        const region = c.VkBufferImageCopy{
            .bufferOffset = layer * layer_size,
            .bufferRowLength = 0,
            .bufferImageHeight = 0,
            .imageSubresource = c.VkImageSubresourceLayers{
                .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
                .mipLevel = 0,
                .baseArrayLayer = layer,
                .layerCount = 1,
            },
            .imageOffset = c.VkOffset3D{ .x = 0, .y = 0, .z = 0 },
            .imageExtent = c.VkExtent3D{
                .width = width,
                .height = height,
                .depth = 1,
            },
        };
        
        c.vkCmdCopyBufferToImage(
            command_buffer,
            buffer,
            image,
            c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
            1,
            &region,
        );
    }
    
    result = c.vkEndCommandBuffer(command_buffer);
    if (result != c.VK_SUCCESS) return error.CommandBufferEndFailed;
    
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
    if (result != c.VK_SUCCESS) return error.QueueSubmitFailed;
    
    result = c.vkQueueWaitIdle(queue);
    if (result != c.VK_SUCCESS) return error.QueueWaitFailed;
}

fn transitionImageLayout(
    device: c.VkDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    image: c.VkImage,
    format: c.VkFormat,
    old_layout: c.VkImageLayout,
    new_layout: c.VkImageLayout,
) !void {
    _ = format;

    // Allocate command buffer
    const alloc_info = c.VkCommandBufferAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        .commandPool = command_pool,
        .commandBufferCount = 1,
        .pNext = null,
    };

    var command_buffer: c.VkCommandBuffer = undefined;
    var result = c.vkAllocateCommandBuffers(device, &alloc_info, &command_buffer);
    if (result != c.VK_SUCCESS) return error.CommandBufferAllocationFailed;
    defer c.vkFreeCommandBuffers(device, command_pool, 1, &command_buffer);

    // Begin command buffer
    const begin_info = c.VkCommandBufferBeginInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
        .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
        .pInheritanceInfo = null,
        .pNext = null,
    };

    result = c.vkBeginCommandBuffer(command_buffer, &begin_info);
    if (result != c.VK_SUCCESS) return error.CommandBufferBeginFailed;

    // Image memory barrier
    var barrier = c.VkImageMemoryBarrier{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .oldLayout = old_layout,
        .newLayout = new_layout,
        .srcQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
        .image = image,
        .subresourceRange = c.VkImageSubresourceRange{
            .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = 1,
        },
        .srcAccessMask = 0,
        .dstAccessMask = 0,
        .pNext = null,
    };

    var source_stage: c.VkPipelineStageFlags = undefined;
    var dest_stage: c.VkPipelineStageFlags = undefined;

    if (old_layout == c.VK_IMAGE_LAYOUT_UNDEFINED and new_layout == c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL) {
        barrier.srcAccessMask = 0;
        barrier.dstAccessMask = c.VK_ACCESS_TRANSFER_WRITE_BIT;
        source_stage = c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT;
        dest_stage = c.VK_PIPELINE_STAGE_TRANSFER_BIT;
    } else if (old_layout == c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL and new_layout == c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL) {
        barrier.srcAccessMask = c.VK_ACCESS_TRANSFER_WRITE_BIT;
        barrier.dstAccessMask = c.VK_ACCESS_SHADER_READ_BIT;
        source_stage = c.VK_PIPELINE_STAGE_TRANSFER_BIT;
        dest_stage = c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;
    } else {
        return error.UnsupportedLayoutTransition;
    }

    c.vkCmdPipelineBarrier(
        command_buffer,
        source_stage,
        dest_stage,
        0,
        0,
        null,
        0,
        null,
        1,
        &barrier,
    );

    // End and submit
    result = c.vkEndCommandBuffer(command_buffer);
    if (result != c.VK_SUCCESS) return error.CommandBufferEndFailed;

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
    if (result != c.VK_SUCCESS) return error.QueueSubmitFailed;

    result = c.vkQueueWaitIdle(queue);
    if (result != c.VK_SUCCESS) return error.QueueWaitFailed;
}

fn copyBufferToImage(
    device: c.VkDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    buffer: c.VkBuffer,
    image: c.VkImage,
    width: u32,
    height: u32,
) !void {
    // Allocate command buffer
    const alloc_info = c.VkCommandBufferAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        .commandPool = command_pool,
        .commandBufferCount = 1,
        .pNext = null,
    };

    var command_buffer: c.VkCommandBuffer = undefined;
    var result = c.vkAllocateCommandBuffers(device, &alloc_info, &command_buffer);
    if (result != c.VK_SUCCESS) return error.CommandBufferAllocationFailed;
    defer c.vkFreeCommandBuffers(device, command_pool, 1, &command_buffer);

    // Begin command buffer
    const begin_info = c.VkCommandBufferBeginInfo{
        .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
        .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
        .pInheritanceInfo = null,
        .pNext = null,
    };

    result = c.vkBeginCommandBuffer(command_buffer, &begin_info);
    if (result != c.VK_SUCCESS) return error.CommandBufferBeginFailed;

    // Copy buffer to image
    const region = c.VkBufferImageCopy{
        .bufferOffset = 0,
        .bufferRowLength = 0,
        .bufferImageHeight = 0,
        .imageSubresource = c.VkImageSubresourceLayers{
            .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
            .mipLevel = 0,
            .baseArrayLayer = 0,
            .layerCount = 1,
        },
        .imageOffset = c.VkOffset3D{ .x = 0, .y = 0, .z = 0 },
        .imageExtent = c.VkExtent3D{
            .width = width,
            .height = height,
            .depth = 1,
        },
    };

    c.vkCmdCopyBufferToImage(
        command_buffer,
        buffer,
        image,
        c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
        1,
        &region,
    );

    // End and submit
    result = c.vkEndCommandBuffer(command_buffer);
    if (result != c.VK_SUCCESS) return error.CommandBufferEndFailed;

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
    if (result != c.VK_SUCCESS) return error.QueueSubmitFailed;

    result = c.vkQueueWaitIdle(queue);
    if (result != c.VK_SUCCESS) return error.QueueWaitFailed;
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
