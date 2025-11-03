const std = @import("std");

const c = @cImport({
    @cDefine("GLFW_INCLUDE_VULKAN", {});
    @cInclude("GLFW/glfw3.h");
});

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

    // Create Vulkan instance to verify it works
    var instance: c.VkInstance = null;
    defer if (instance != null) c.vkDestroyInstance(instance, null);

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

    const create_info = c.VkInstanceCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
        .pApplicationInfo = &app_info,
        .enabledExtensionCount = @intCast(extensions.len),
        .ppEnabledExtensionNames = extensions.ptr,
        .enabledLayerCount = 0,
        .ppEnabledLayerNames = null,
        .flags = c.VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR,
        .pNext = null,
    };

    if (c.vkCreateInstance(&create_info, null, &instance) != c.VK_SUCCESS) {
        std.log.err("Failed to create Vulkan instance", .{});
        return;
    }

    std.log.info("Vulkan instance created successfully!", .{});

    // Enumerate physical devices
    var device_count: u32 = 0;
    _ = c.vkEnumeratePhysicalDevices(instance, &device_count, null);

    if (device_count == 0) {
        std.log.err("No Vulkan devices found", .{});
        return;
    }

    const devices = try allocator.alloc(c.VkPhysicalDevice, device_count);
    defer allocator.free(devices);
    _ = c.vkEnumeratePhysicalDevices(instance, &device_count, devices.ptr);

    std.log.info("Found {} Vulkan device(s)", .{device_count});

    for (devices, 0..) |device, i| {
        var properties: c.VkPhysicalDeviceProperties = undefined;
        c.vkGetPhysicalDeviceProperties(device, &properties);

        const device_name = std.mem.sliceTo(&properties.deviceName, 0);
        std.log.info("Device {}: {s}", .{ i, device_name });
    }

    // Create window
    c.glfwWindowHint(c.GLFW_CLIENT_API, c.GLFW_NO_API);
    c.glfwWindowHint(c.GLFW_RESIZABLE, c.GLFW_FALSE);

    const window = c.glfwCreateWindow(800, 600, "Rift Engine - Vulkan Ready", null, null);
    if (window == null) {
        std.log.err("Failed to create GLFW window", .{});
        return;
    }
    defer c.glfwDestroyWindow(window);

    std.log.info("Window created! Vulkan is ready. Press ESC to exit.", .{});

    // Main loop
    while (c.glfwWindowShouldClose(window) == c.GLFW_FALSE) {
        c.glfwPollEvents();

        if (c.glfwGetKey(window, c.GLFW_KEY_ESCAPE) == c.GLFW_PRESS) {
            c.glfwSetWindowShouldClose(window, c.GLFW_TRUE);
        }
    }
}
