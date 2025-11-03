const std = @import("std");
const c = @import("c.zig");

const Device = @import("vulkan/device.zig").Device;
const Swapchain = @import("vulkan/swapchain.zig").Swapchain;
const Pipeline = @import("vulkan/pipeline.zig").Pipeline;
const Vertex = @import("vulkan/pipeline.zig").Vertex;
const Renderer = @import("vulkan/renderer.zig").Renderer;
const Buffer = @import("vulkan/buffer.zig").Buffer;
const debug = @import("vulkan/debug.zig");

fn errorCallback(error_code: c_int, description: [*c]const u8) callconv(.c) void {
    std.log.err("GLFW Error {}: {s}", .{ error_code, description });
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    _ = c.glfwSetErrorCallback(errorCallback);

    if (c.glfwInit() == c.GLFW_FALSE) {
        std.log.err("Failed to initialize GLFW", .{});
        return;
    }
    defer c.glfwTerminate();

    if (c.glfwVulkanSupported() == c.GLFW_FALSE) {
        std.log.err("Vulkan not supported", .{});
        return;
    }

    // Create window
    c.glfwWindowHint(c.GLFW_CLIENT_API, c.GLFW_NO_API);
    c.glfwWindowHint(c.GLFW_RESIZABLE, c.GLFW_FALSE);

    const window = c.glfwCreateWindow(800, 600, "Rift Engine - Triangle", null, null);
    if (window == null) {
        std.log.err("Failed to create GLFW window", .{});
        return;
    }
    defer c.glfwDestroyWindow(window);

    // Check validation layer support if in debug mode
    const use_validation = if (debug.enable_validation_layers) blk: {
        const layers_supported = try debug.checkValidationLayerSupport(allocator);
        if (!layers_supported) {
            std.log.warn("Validation layers requested but not available - continuing without them", .{});
        }
        break :blk layers_supported;
    } else false;

    // Create Vulkan instance
    const instance = try createVulkanInstance(allocator, use_validation);
    defer c.vkDestroyInstance(instance, null);

    // Set up debug messenger
    var debug_messenger: ?debug.DebugMessenger = null;
    if (use_validation) {
        debug_messenger = try debug.DebugMessenger.init(instance);
    }
    defer if (debug_messenger) |dm| dm.deinit();

    // Create surface
    var surface: c.VkSurfaceKHR = undefined;
    const surface_result = c.glfwCreateWindowSurface(instance, window, null, &surface);
    if (surface_result != c.VK_SUCCESS) {
        std.log.err("Failed to create window surface", .{});
        return;
    }
    defer c.vkDestroySurfaceKHR(instance, surface, null);

    // Initialize device
    const device = try Device.init(allocator, instance, surface);
    defer device.deinit();

    // Create swapchain
    const swapchain = try Swapchain.init(
        allocator,
        device.physical_device,
        device.logical_device,
        surface,
        window.?,
        device.queue_indices.graphics_family.?,
        device.queue_indices.present_family.?,
    );
    defer swapchain.deinit(device.logical_device);

    // Create graphics pipeline
    const pipeline = try Pipeline.init(
        allocator,
        device.logical_device,
        swapchain.extent,
        swapchain.format,
        swapchain.image_views,
    );
    defer pipeline.deinit(device.logical_device);

    // Initialize renderer
    var renderer = try Renderer.init(
        allocator,
        device.logical_device,
        device.queue_indices.graphics_family.?,
        @intCast(swapchain.images.len),
    );
    defer renderer.deinit(device.logical_device);

    // Define triangle vertices (position + color)
    const vertices = [_]Vertex{
        Vertex{ .position = .{ 0.0, -0.5 }, .color = .{ 1.0, 0.0, 0.0 } }, // Top - Red
        Vertex{ .position = .{ 0.5, 0.5 }, .color = .{ 0.0, 1.0, 0.0 } }, // Bottom-right - Green
        Vertex{ .position = .{ -0.5, 0.5 }, .color = .{ 0.0, 0.0, 1.0 } }, // Bottom-left - Blue
    };

    // Create vertex buffer
    const vertex_buffer_size = @sizeOf(Vertex) * vertices.len;
    const vertex_buffer = try Buffer.init(
        device.logical_device,
        device.physical_device,
        vertex_buffer_size,
        c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
        c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
    );
    defer vertex_buffer.deinit(device.logical_device);

    // Upload vertex data
    const vertex_data = std.mem.sliceAsBytes(&vertices);
    try vertex_buffer.upload(device.logical_device, vertex_data);

    std.log.info("Rift Engine initialized! Press ESC to exit.", .{});

    // Main render loop
    while (c.glfwWindowShouldClose(window) == c.GLFW_FALSE) {
        c.glfwPollEvents();

        if (c.glfwGetKey(window, c.GLFW_KEY_ESCAPE) == c.GLFW_PRESS) {
            c.glfwSetWindowShouldClose(window, c.GLFW_TRUE);
            break;
        }

        // Draw frame
        renderer.drawFrame(
            device.logical_device,
            swapchain.swapchain,
            device.graphics_queue,
            device.present_queue,
            pipeline.render_pass,
            pipeline.framebuffers,
            swapchain.extent,
            pipeline.graphics_pipeline,
            vertex_buffer.buffer,
            vertices.len,
        ) catch |err| {
            if (err == error.SwapchainOutOfDate) {
                // For now, just log it. In a real app, we'd recreate the swapchain
                std.log.warn("Swapchain out of date (window resize?)", .{});
                break;
            }
            return err;
        };
    }

    // Wait for device to finish before cleanup
    _ = c.vkDeviceWaitIdle(device.logical_device);
}

fn createVulkanInstance(allocator: std.mem.Allocator, use_validation: bool) !c.VkInstance {
    const app_info = c.VkApplicationInfo{
        .sType = c.VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .pApplicationName = "Rift Engine",
        .applicationVersion = c.VK_MAKE_VERSION(1, 0, 0),
        .pEngineName = "Rift Engine",
        .engineVersion = c.VK_MAKE_VERSION(1, 0, 0),
        .apiVersion = c.VK_API_VERSION_1_0,
        .pNext = null,
    };

    var glfw_extension_count: u32 = 0;
    const glfw_extensions = c.glfwGetRequiredInstanceExtensions(&glfw_extension_count);

    // Add portability extension for macOS
    const extensions = try allocator.alloc([*c]const u8, glfw_extension_count + 1);
    defer allocator.free(extensions);

    for (0..glfw_extension_count) |i| {
        extensions[i] = glfw_extensions[i];
    }
    extensions[glfw_extension_count] = "VK_KHR_portability_enumeration";

    // Add debug utils extension if validation layers are enabled
    const total_extension_count = if (use_validation) extensions.len + 1 else extensions.len;
    const all_extensions = try allocator.alloc([*c]const u8, total_extension_count);
    defer allocator.free(all_extensions);

    for (extensions, 0..) |ext, i| {
        all_extensions[i] = ext;
    }
    if (use_validation) {
        all_extensions[extensions.len] = "VK_EXT_debug_utils";
    }

    // Prepare debug messenger info for instance creation
    var debug_create_info = debug.getDebugMessengerCreateInfo();

    const create_info = c.VkInstanceCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
        .pApplicationInfo = &app_info,
        .enabledExtensionCount = @intCast(all_extensions.len),
        .ppEnabledExtensionNames = all_extensions.ptr,
        .enabledLayerCount = if (use_validation) debug.validation_layers.len else 0,
        .ppEnabledLayerNames = if (use_validation) &debug.validation_layers else null,
        .flags = c.VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR,
        .pNext = if (use_validation) &debug_create_info else null,
    };

    var instance: c.VkInstance = undefined;
    const result = c.vkCreateInstance(&create_info, null, &instance);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create Vulkan instance. Error code: {}", .{result});
        return error.InstanceCreationFailed;
    }

    std.log.info("Vulkan instance created successfully", .{});
    return instance;
}
