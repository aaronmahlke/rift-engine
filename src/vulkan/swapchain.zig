const std = @import("std");
const c = @import("../c.zig");

pub const SwapchainSupportDetails = struct {
    capabilities: c.VkSurfaceCapabilitiesKHR,
    formats: []c.VkSurfaceFormatKHR,
    present_modes: []c.VkPresentModeKHR,

    pub fn init(
        allocator: std.mem.Allocator,
        physical_device: c.VkPhysicalDevice,
        surface: c.VkSurfaceKHR,
    ) !SwapchainSupportDetails {
        var capabilities: c.VkSurfaceCapabilitiesKHR = undefined;
        _ = c.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(physical_device, surface, &capabilities);

        var format_count: u32 = 0;
        _ = c.vkGetPhysicalDeviceSurfaceFormatsKHR(physical_device, surface, &format_count, null);
        const formats = try allocator.alloc(c.VkSurfaceFormatKHR, format_count);
        _ = c.vkGetPhysicalDeviceSurfaceFormatsKHR(physical_device, surface, &format_count, formats.ptr);

        var present_mode_count: u32 = 0;
        _ = c.vkGetPhysicalDeviceSurfacePresentModesKHR(physical_device, surface, &present_mode_count, null);
        const present_modes = try allocator.alloc(c.VkPresentModeKHR, present_mode_count);
        _ = c.vkGetPhysicalDeviceSurfacePresentModesKHR(physical_device, surface, &present_mode_count, present_modes.ptr);

        return SwapchainSupportDetails{
            .capabilities = capabilities,
            .formats = formats,
            .present_modes = present_modes,
        };
    }

    pub fn deinit(self: SwapchainSupportDetails, allocator: std.mem.Allocator) void {
        allocator.free(self.formats);
        allocator.free(self.present_modes);
    }
};

pub const Swapchain = struct {
    swapchain: c.VkSwapchainKHR,
    images: []c.VkImage,
    image_views: []c.VkImageView,
    format: c.VkFormat,
    extent: c.VkExtent2D,
    allocator: std.mem.Allocator,

    pub fn init(
        allocator: std.mem.Allocator,
        physical_device: c.VkPhysicalDevice,
        device: c.VkDevice,
        surface: c.VkSurfaceKHR,
        window: *c.GLFWwindow,
        graphics_queue_family: u32,
        present_queue_family: u32,
    ) !Swapchain {
        const support_details = try SwapchainSupportDetails.init(allocator, physical_device, surface);
        defer support_details.deinit(allocator);

        const surface_format = chooseSurfaceFormat(support_details.formats);
        const present_mode = choosePresentMode(support_details.present_modes);
        const extent = chooseExtent(support_details.capabilities, window);

        // Request one more than minimum to avoid waiting on driver
        var image_count = support_details.capabilities.minImageCount + 1;
        if (support_details.capabilities.maxImageCount > 0 and
            image_count > support_details.capabilities.maxImageCount)
        {
            image_count = support_details.capabilities.maxImageCount;
        }

        var create_info = c.VkSwapchainCreateInfoKHR{
            .sType = c.VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
            .surface = surface,
            .minImageCount = image_count,
            .imageFormat = surface_format.format,
            .imageColorSpace = surface_format.colorSpace,
            .imageExtent = extent,
            .imageArrayLayers = 1,
            .imageUsage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
            .preTransform = support_details.capabilities.currentTransform,
            .compositeAlpha = c.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
            .presentMode = present_mode,
            .clipped = c.VK_TRUE,
            .oldSwapchain = null,
            .imageSharingMode = undefined,
            .queueFamilyIndexCount = undefined,
            .pQueueFamilyIndices = undefined,
            .flags = 0,
            .pNext = null,
        };

        const queue_family_indices = [_]u32{ graphics_queue_family, present_queue_family };
        if (graphics_queue_family != present_queue_family) {
            create_info.imageSharingMode = c.VK_SHARING_MODE_CONCURRENT;
            create_info.queueFamilyIndexCount = 2;
            create_info.pQueueFamilyIndices = &queue_family_indices;
        } else {
            create_info.imageSharingMode = c.VK_SHARING_MODE_EXCLUSIVE;
            create_info.queueFamilyIndexCount = 0;
            create_info.pQueueFamilyIndices = null;
        }

        var swapchain: c.VkSwapchainKHR = undefined;
        const result = c.vkCreateSwapchainKHR(device, &create_info, null, &swapchain);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to create swapchain. Error code: {}", .{result});
            return error.SwapchainCreationFailed;
        }

        // Get swapchain images
        var actual_image_count: u32 = 0;
        _ = c.vkGetSwapchainImagesKHR(device, swapchain, &actual_image_count, null);
        const images = try allocator.alloc(c.VkImage, actual_image_count);
        _ = c.vkGetSwapchainImagesKHR(device, swapchain, &actual_image_count, images.ptr);

        // Create image views
        const image_views = try allocator.alloc(c.VkImageView, actual_image_count);
        for (images, 0..) |image, i| {
            const view_create_info = c.VkImageViewCreateInfo{
                .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
                .image = image,
                .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
                .format = surface_format.format,
                .components = c.VkComponentMapping{
                    .r = c.VK_COMPONENT_SWIZZLE_IDENTITY,
                    .g = c.VK_COMPONENT_SWIZZLE_IDENTITY,
                    .b = c.VK_COMPONENT_SWIZZLE_IDENTITY,
                    .a = c.VK_COMPONENT_SWIZZLE_IDENTITY,
                },
                .subresourceRange = c.VkImageSubresourceRange{
                    .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
                    .baseMipLevel = 0,
                    .levelCount = 1,
                    .baseArrayLayer = 0,
                    .layerCount = 1,
                },
                .flags = 0,
                .pNext = null,
            };

            const view_result = c.vkCreateImageView(device, &view_create_info, null, &image_views[i]);
            if (view_result != c.VK_SUCCESS) {
                // Clean up previously created image views
                for (image_views[0..i]) |view| {
                    c.vkDestroyImageView(device, view, null);
                }
                allocator.free(image_views);
                allocator.free(images);
                c.vkDestroySwapchainKHR(device, swapchain, null);
                return error.ImageViewCreationFailed;
            }
        }

        std.log.info("Swapchain created with {} images", .{actual_image_count});

        return Swapchain{
            .swapchain = swapchain,
            .images = images,
            .image_views = image_views,
            .format = surface_format.format,
            .extent = extent,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: Swapchain, device: c.VkDevice) void {
        for (self.image_views) |view| {
            c.vkDestroyImageView(device, view, null);
        }
        self.allocator.free(self.image_views);
        self.allocator.free(self.images);
        c.vkDestroySwapchainKHR(device, self.swapchain, null);
    }

    /// Recreate swapchain (e.g., for window resize)
    pub fn recreate(
        self: *Swapchain,
        physical_device: c.VkPhysicalDevice,
        device: c.VkDevice,
        surface: c.VkSurfaceKHR,
        window: *c.GLFWwindow,
        graphics_queue_family: u32,
        present_queue_family: u32,
    ) !void {
        // Wait for device to finish current operations
        _ = c.vkDeviceWaitIdle(device);

        // Store old swapchain handle
        const old_swapchain = self.swapchain;

        // Query swapchain support details
        const support_details = try SwapchainSupportDetails.init(self.allocator, physical_device, surface);
        defer support_details.deinit(self.allocator);

        const surface_format = chooseSurfaceFormat(support_details.formats);
        const present_mode = choosePresentMode(support_details.present_modes);
        const extent = chooseExtent(support_details.capabilities, window);

        var image_count = support_details.capabilities.minImageCount + 1;
        if (support_details.capabilities.maxImageCount > 0 and image_count > support_details.capabilities.maxImageCount) {
            image_count = support_details.capabilities.maxImageCount;
        }

        // Create swapchain create info with old swapchain
        var create_info = c.VkSwapchainCreateInfoKHR{
            .sType = c.VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
            .surface = surface,
            .minImageCount = image_count,
            .imageFormat = surface_format.format,
            .imageColorSpace = surface_format.colorSpace,
            .imageExtent = extent,
            .imageArrayLayers = 1,
            .imageUsage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
            .preTransform = support_details.capabilities.currentTransform,
            .compositeAlpha = c.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
            .presentMode = present_mode,
            .clipped = c.VK_TRUE,
            .oldSwapchain = old_swapchain, // Pass old swapchain for proper recreation
            .imageSharingMode = undefined,
            .queueFamilyIndexCount = undefined,
            .pQueueFamilyIndices = undefined,
            .flags = 0,
            .pNext = null,
        };

        const queue_family_indices = [_]u32{ graphics_queue_family, present_queue_family };
        if (graphics_queue_family != present_queue_family) {
            create_info.imageSharingMode = c.VK_SHARING_MODE_CONCURRENT;
            create_info.queueFamilyIndexCount = 2;
            create_info.pQueueFamilyIndices = &queue_family_indices;
        } else {
            create_info.imageSharingMode = c.VK_SHARING_MODE_EXCLUSIVE;
            create_info.queueFamilyIndexCount = 0;
            create_info.pQueueFamilyIndices = null;
        }

        // Create new swapchain
        var new_swapchain: c.VkSwapchainKHR = undefined;
        const result = c.vkCreateSwapchainKHR(device, &create_info, null, &new_swapchain);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to create swapchain during recreation. Error code: {}", .{result});
            return error.SwapchainCreationFailed;
        }

        // Clean up old resources AFTER new swapchain is created
        for (self.image_views) |view| {
            c.vkDestroyImageView(device, view, null);
        }
        self.allocator.free(self.image_views);
        self.allocator.free(self.images);
        c.vkDestroySwapchainKHR(device, old_swapchain, null);

        // Get new swapchain images
        var actual_image_count: u32 = 0;
        _ = c.vkGetSwapchainImagesKHR(device, new_swapchain, &actual_image_count, null);
        const images = try self.allocator.alloc(c.VkImage, actual_image_count);
        _ = c.vkGetSwapchainImagesKHR(device, new_swapchain, &actual_image_count, images.ptr);

        // Create new image views
        const image_views = try self.allocator.alloc(c.VkImageView, actual_image_count);
        for (images, 0..) |image, i| {
            const view_create_info = c.VkImageViewCreateInfo{
                .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
                .image = image,
                .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
                .format = surface_format.format,
                .components = c.VkComponentMapping{
                    .r = c.VK_COMPONENT_SWIZZLE_IDENTITY,
                    .g = c.VK_COMPONENT_SWIZZLE_IDENTITY,
                    .b = c.VK_COMPONENT_SWIZZLE_IDENTITY,
                    .a = c.VK_COMPONENT_SWIZZLE_IDENTITY,
                },
                .subresourceRange = c.VkImageSubresourceRange{
                    .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
                    .baseMipLevel = 0,
                    .levelCount = 1,
                    .baseArrayLayer = 0,
                    .layerCount = 1,
                },
                .flags = 0,
                .pNext = null,
            };

            const view_result = c.vkCreateImageView(device, &view_create_info, null, &image_views[i]);
            if (view_result != c.VK_SUCCESS) {
                // Clean up on failure
                for (image_views[0..i]) |view| {
                    c.vkDestroyImageView(device, view, null);
                }
                self.allocator.free(image_views);
                self.allocator.free(images);
                c.vkDestroySwapchainKHR(device, new_swapchain, null);
                return error.ImageViewCreationFailed;
            }
        }

        // Update self with new swapchain data
        self.swapchain = new_swapchain;
        self.images = images;
        self.image_views = image_views;
        self.format = surface_format.format;
        self.extent = extent;

        std.log.info("Swapchain recreated successfully with {} images", .{actual_image_count});
    }
};

fn chooseSurfaceFormat(available_formats: []c.VkSurfaceFormatKHR) c.VkSurfaceFormatKHR {
    for (available_formats) |format| {
        if (format.format == c.VK_FORMAT_B8G8R8A8_SRGB and
            format.colorSpace == c.VK_COLOR_SPACE_SRGB_NONLINEAR_KHR)
        {
            return format;
        }
    }
    // Fall back to first available format
    return available_formats[0];
}

fn choosePresentMode(available_modes: []c.VkPresentModeKHR) c.VkPresentModeKHR {
    // Log available present modes
    std.log.info("Available present modes:", .{});
    for (available_modes) |mode| {
        const mode_name = switch (mode) {
            c.VK_PRESENT_MODE_IMMEDIATE_KHR => "IMMEDIATE (no VSync, tearing possible)",
            c.VK_PRESENT_MODE_MAILBOX_KHR => "MAILBOX (triple buffer, no VSync)",
            c.VK_PRESENT_MODE_FIFO_KHR => "FIFO (VSync enabled)",
            c.VK_PRESENT_MODE_FIFO_RELAXED_KHR => "FIFO_RELAXED (adaptive VSync)",
            else => "UNKNOWN",
        };
        std.log.info("  - {s}", .{mode_name});
    }

    // Try IMMEDIATE first (unlimited FPS, may tear)
    for (available_modes) |mode| {
        if (mode == c.VK_PRESENT_MODE_IMMEDIATE_KHR) {
            std.log.info("Selected: IMMEDIATE (unlimited FPS)", .{});
            return mode;
        }
    }

    // Try MAILBOX next (triple buffering, no tearing)
    for (available_modes) |mode| {
        if (mode == c.VK_PRESENT_MODE_MAILBOX_KHR) {
            std.log.info("Selected: MAILBOX (triple buffer)", .{});
            return mode;
        }
    }

    // FIFO is always available (guaranteed by spec)
    std.log.info("Selected: FIFO (VSync enabled)", .{});
    return c.VK_PRESENT_MODE_FIFO_KHR;
}

fn chooseExtent(capabilities: c.VkSurfaceCapabilitiesKHR, window: *c.GLFWwindow) c.VkExtent2D {
    // If current extent is set to max uint32, we can choose our own
    if (capabilities.currentExtent.width != 0xFFFFFFFF) {
        return capabilities.currentExtent;
    }

    var width: c_int = undefined;
    var height: c_int = undefined;
    c.glfwGetFramebufferSize(window, &width, &height);

    const actual_extent = c.VkExtent2D{
        .width = @intCast(width),
        .height = @intCast(height),
    };

    return c.VkExtent2D{
        .width = std.math.clamp(actual_extent.width, capabilities.minImageExtent.width, capabilities.maxImageExtent.width),
        .height = std.math.clamp(actual_extent.height, capabilities.minImageExtent.height, capabilities.maxImageExtent.height),
    };
}
