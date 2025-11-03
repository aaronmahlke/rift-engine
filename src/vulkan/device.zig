const std = @import("std");
const c = @import("../c.zig");

pub const QueueFamilyIndices = struct {
    graphics_family: ?u32 = null,
    present_family: ?u32 = null,

    pub fn isComplete(self: QueueFamilyIndices) bool {
        return self.graphics_family != null and self.present_family != null;
    }
};

pub const Device = struct {
    physical_device: c.VkPhysicalDevice,
    logical_device: c.VkDevice,
    graphics_queue: c.VkQueue,
    present_queue: c.VkQueue,
    queue_indices: QueueFamilyIndices,

    pub fn init(
        allocator: std.mem.Allocator,
        instance: c.VkInstance,
        surface: c.VkSurfaceKHR,
    ) !Device {
        // Find suitable physical device
        var device_count: u32 = 0;
        _ = c.vkEnumeratePhysicalDevices(instance, &device_count, null);

        if (device_count == 0) {
            return error.NoVulkanDevices;
        }

        const devices = try allocator.alloc(c.VkPhysicalDevice, device_count);
        defer allocator.free(devices);
        _ = c.vkEnumeratePhysicalDevices(instance, &device_count, devices.ptr);

        // Pick the first suitable device
        var physical_device: ?c.VkPhysicalDevice = null;
        var queue_indices: QueueFamilyIndices = .{};

        for (devices) |device| {
            const indices = try findQueueFamilies(allocator, device, surface);
            if (indices.isComplete()) {
                physical_device = device;
                queue_indices = indices;
                break;
            }
        }

        if (physical_device == null) {
            return error.NoSuitableDevice;
        }

        // Log selected device
        var properties: c.VkPhysicalDeviceProperties = undefined;
        c.vkGetPhysicalDeviceProperties(physical_device.?, &properties);
        const device_name = std.mem.sliceTo(&properties.deviceName, 0);
        std.log.info("Selected device: {s}", .{device_name});

        // Create logical device
        const logical_device = try createLogicalDevice(
            physical_device.?,
            queue_indices,
        );

        // Get queue handles
        var graphics_queue: c.VkQueue = undefined;
        var present_queue: c.VkQueue = undefined;
        c.vkGetDeviceQueue(logical_device, queue_indices.graphics_family.?, 0, &graphics_queue);
        c.vkGetDeviceQueue(logical_device, queue_indices.present_family.?, 0, &present_queue);

        return Device{
            .physical_device = physical_device.?,
            .logical_device = logical_device,
            .graphics_queue = graphics_queue,
            .present_queue = present_queue,
            .queue_indices = queue_indices,
        };
    }

    pub fn deinit(self: Device) void {
        c.vkDestroyDevice(self.logical_device, null);
    }
};

fn findQueueFamilies(
    allocator: std.mem.Allocator,
    device: c.VkPhysicalDevice,
    surface: c.VkSurfaceKHR,
) !QueueFamilyIndices {
    var indices = QueueFamilyIndices{};

    var queue_family_count: u32 = 0;
    c.vkGetPhysicalDeviceQueueFamilyProperties(device, &queue_family_count, null);

    const queue_families = try allocator.alloc(c.VkQueueFamilyProperties, queue_family_count);
    defer allocator.free(queue_families);
    c.vkGetPhysicalDeviceQueueFamilyProperties(device, &queue_family_count, queue_families.ptr);

    for (queue_families, 0..) |family, i| {
        const idx: u32 = @intCast(i);

        // Check for graphics support
        if (family.queueFlags & c.VK_QUEUE_GRAPHICS_BIT != 0) {
            indices.graphics_family = idx;
        }

        // Check for present support
        var present_support: c.VkBool32 = c.VK_FALSE;
        _ = c.vkGetPhysicalDeviceSurfaceSupportKHR(device, idx, surface, &present_support);
        if (present_support == c.VK_TRUE) {
            indices.present_family = idx;
        }

        if (indices.isComplete()) {
            break;
        }
    }

    return indices;
}

fn createLogicalDevice(
    physical_device: c.VkPhysicalDevice,
    queue_indices: QueueFamilyIndices,
) !c.VkDevice {
    const queue_priority: f32 = 1.0;

    // Create queue create infos for unique queue families
    var queue_create_infos: [2]c.VkDeviceQueueCreateInfo = undefined;
    var queue_create_info_count: u32 = 0;

    const unique_queue_families = [_]u32{
        queue_indices.graphics_family.?,
        queue_indices.present_family.?,
    };

    // Add unique queue families
    for (unique_queue_families) |queue_family| {
        var is_unique = true;
        for (unique_queue_families[0..queue_create_info_count]) |existing| {
            if (existing == queue_family) {
                is_unique = false;
                break;
            }
        }

        if (is_unique) {
            queue_create_infos[queue_create_info_count] = c.VkDeviceQueueCreateInfo{
                .sType = c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
                .queueFamilyIndex = queue_family,
                .queueCount = 1,
                .pQueuePriorities = &queue_priority,
                .flags = 0,
                .pNext = null,
            };
            queue_create_info_count += 1;
        }
    }

    // Device extensions (swapchain + portability for macOS)
    const device_extensions = [_][*:0]const u8{
        "VK_KHR_swapchain",
        "VK_KHR_portability_subset",
        "VK_KHR_get_physical_device_properties2", // Required by portability_subset
    };

    const device_features = c.VkPhysicalDeviceFeatures{
        .robustBufferAccess = c.VK_FALSE,
        .fullDrawIndexUint32 = c.VK_FALSE,
        .imageCubeArray = c.VK_FALSE,
        .independentBlend = c.VK_FALSE,
        .geometryShader = c.VK_FALSE,
        .tessellationShader = c.VK_FALSE,
        .sampleRateShading = c.VK_FALSE,
        .dualSrcBlend = c.VK_FALSE,
        .logicOp = c.VK_FALSE,
        .multiDrawIndirect = c.VK_FALSE,
        .drawIndirectFirstInstance = c.VK_FALSE,
        .depthClamp = c.VK_FALSE,
        .depthBiasClamp = c.VK_FALSE,
        .fillModeNonSolid = c.VK_FALSE,
        .depthBounds = c.VK_FALSE,
        .wideLines = c.VK_FALSE,
        .largePoints = c.VK_FALSE,
        .alphaToOne = c.VK_FALSE,
        .multiViewport = c.VK_FALSE,
        .samplerAnisotropy = c.VK_FALSE,
        .textureCompressionETC2 = c.VK_FALSE,
        .textureCompressionASTC_LDR = c.VK_FALSE,
        .textureCompressionBC = c.VK_FALSE,
        .occlusionQueryPrecise = c.VK_FALSE,
        .pipelineStatisticsQuery = c.VK_FALSE,
        .vertexPipelineStoresAndAtomics = c.VK_FALSE,
        .fragmentStoresAndAtomics = c.VK_FALSE,
        .shaderTessellationAndGeometryPointSize = c.VK_FALSE,
        .shaderImageGatherExtended = c.VK_FALSE,
        .shaderStorageImageExtendedFormats = c.VK_FALSE,
        .shaderStorageImageMultisample = c.VK_FALSE,
        .shaderStorageImageReadWithoutFormat = c.VK_FALSE,
        .shaderStorageImageWriteWithoutFormat = c.VK_FALSE,
        .shaderUniformBufferArrayDynamicIndexing = c.VK_FALSE,
        .shaderSampledImageArrayDynamicIndexing = c.VK_FALSE,
        .shaderStorageBufferArrayDynamicIndexing = c.VK_FALSE,
        .shaderStorageImageArrayDynamicIndexing = c.VK_FALSE,
        .shaderClipDistance = c.VK_FALSE,
        .shaderCullDistance = c.VK_FALSE,
        .shaderFloat64 = c.VK_FALSE,
        .shaderInt64 = c.VK_FALSE,
        .shaderInt16 = c.VK_FALSE,
        .shaderResourceResidency = c.VK_FALSE,
        .shaderResourceMinLod = c.VK_FALSE,
        .sparseBinding = c.VK_FALSE,
        .sparseResidencyBuffer = c.VK_FALSE,
        .sparseResidencyImage2D = c.VK_FALSE,
        .sparseResidencyImage3D = c.VK_FALSE,
        .sparseResidency2Samples = c.VK_FALSE,
        .sparseResidency4Samples = c.VK_FALSE,
        .sparseResidency8Samples = c.VK_FALSE,
        .sparseResidency16Samples = c.VK_FALSE,
        .sparseResidencyAliased = c.VK_FALSE,
        .variableMultisampleRate = c.VK_FALSE,
        .inheritedQueries = c.VK_FALSE,
    };

    const create_info = c.VkDeviceCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
        .pQueueCreateInfos = &queue_create_infos,
        .queueCreateInfoCount = queue_create_info_count,
        .pEnabledFeatures = &device_features,
        .enabledExtensionCount = device_extensions.len,
        .ppEnabledExtensionNames = &device_extensions,
        .enabledLayerCount = 0,
        .ppEnabledLayerNames = null,
        .flags = 0,
        .pNext = null,
    };

    var device: c.VkDevice = undefined;
    const result = c.vkCreateDevice(physical_device, &create_info, null, &device);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create logical device. Error code: {}", .{result});
        return error.DeviceCreationFailed;
    }

    std.log.info("Logical device created successfully", .{});
    return device;
}

