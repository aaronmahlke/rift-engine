const std = @import("std");
const c = @import("../c.zig");

pub const enable_validation_layers = @import("builtin").mode == .Debug;

pub const validation_layers = [_][*:0]const u8{
    "VK_LAYER_KHRONOS_validation",
};

pub fn checkValidationLayerSupport(allocator: std.mem.Allocator) !bool {
    var layer_count: u32 = 0;
    _ = c.vkEnumerateInstanceLayerProperties(&layer_count, null);

    const available_layers = try allocator.alloc(c.VkLayerProperties, layer_count);
    defer allocator.free(available_layers);

    _ = c.vkEnumerateInstanceLayerProperties(&layer_count, available_layers.ptr);

    for (validation_layers) |layer_name| {
        var layer_found = false;

        for (available_layers) |layer_props| {
            const available_name = std.mem.sliceTo(&layer_props.layerName, 0);
            const requested_name = std.mem.span(layer_name);

            if (std.mem.eql(u8, available_name, requested_name)) {
                layer_found = true;
                break;
            }
        }

        if (!layer_found) {
            std.log.warn("Validation layer not found: {s}", .{layer_name});
            return false;
        }
    }

    return true;
}

fn debugCallback(
    message_severity: c.VkDebugUtilsMessageSeverityFlagsEXT,
    message_type: c.VkDebugUtilsMessageTypeFlagsEXT,
    p_callback_data: ?*const c.VkDebugUtilsMessengerCallbackDataEXT,
    p_user_data: ?*anyopaque,
) callconv(.c) c.VkBool32 {
    _ = message_type;
    _ = p_user_data;

    if (p_callback_data) |callback_data| {
        const message = std.mem.span(callback_data.pMessage);

        if (message_severity >= c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT) {
            std.log.err("[VALIDATION] {s}", .{message});
        } else if (message_severity >= c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT) {
            std.log.warn("[VALIDATION] {s}", .{message});
        } else if (message_severity >= c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_INFO_BIT_EXT) {
            std.log.info("[VALIDATION] {s}", .{message});
        } else {
            std.log.debug("[VALIDATION] {s}", .{message});
        }
    }

    return c.VK_FALSE;
}

pub fn getDebugMessengerCreateInfo() c.VkDebugUtilsMessengerCreateInfoEXT {
    return c.VkDebugUtilsMessengerCreateInfoEXT{
        .sType = c.VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
        .messageSeverity = c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_VERBOSE_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_INFO_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT,
        .messageType = c.VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_TYPE_PERFORMANCE_BIT_EXT,
        .pfnUserCallback = debugCallback,
        .pUserData = null,
        .flags = 0,
        .pNext = null,
    };
}

pub const DebugMessenger = struct {
    messenger: c.VkDebugUtilsMessengerEXT,
    instance: c.VkInstance,

    pub fn init(instance: c.VkInstance) !DebugMessenger {
        if (!enable_validation_layers) {
            return error.ValidationLayersNotEnabled;
        }

        const create_info = getDebugMessengerCreateInfo();

        // Load the extension function
        const vkCreateDebugUtilsMessengerEXT = @as(
            ?*const fn (
                c.VkInstance,
                *const c.VkDebugUtilsMessengerCreateInfoEXT,
                ?*const c.VkAllocationCallbacks,
                *c.VkDebugUtilsMessengerEXT,
            ) callconv(.c) c.VkResult,
            @ptrCast(@alignCast(c.vkGetInstanceProcAddr(
                instance,
                "vkCreateDebugUtilsMessengerEXT",
            ))),
        );

        if (vkCreateDebugUtilsMessengerEXT == null) {
            std.log.err("Failed to load vkCreateDebugUtilsMessengerEXT", .{});
            return error.ExtensionNotPresent;
        }

        var messenger: c.VkDebugUtilsMessengerEXT = undefined;
        const result = vkCreateDebugUtilsMessengerEXT.?(instance, &create_info, null, &messenger);

        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to create debug messenger. Error code: {}", .{result});
            return error.DebugMessengerCreationFailed;
        }

        std.log.info("Validation layers enabled", .{});

        return DebugMessenger{
            .messenger = messenger,
            .instance = instance,
        };
    }

    pub fn deinit(self: DebugMessenger) void {
        const vkDestroyDebugUtilsMessengerEXT = @as(
            ?*const fn (
                c.VkInstance,
                c.VkDebugUtilsMessengerEXT,
                ?*const c.VkAllocationCallbacks,
            ) callconv(.c) void,
            @ptrCast(@alignCast(c.vkGetInstanceProcAddr(
                self.instance,
                "vkDestroyDebugUtilsMessengerEXT",
            ))),
        );

        if (vkDestroyDebugUtilsMessengerEXT) |destroy_fn| {
            destroy_fn(self.instance, self.messenger, null);
        }
    }
};

// Helper functions for the engine
pub fn setupDebugMessenger(instance: c.VkInstance) !c.VkDebugUtilsMessengerEXT {
    const messenger_struct = try DebugMessenger.init(instance);
    return messenger_struct.messenger;
}

pub fn destroyDebugMessenger(instance: c.VkInstance, messenger: c.VkDebugUtilsMessengerEXT) void {
    const messenger_struct = DebugMessenger{
        .messenger = messenger,
        .instance = instance,
    };
    messenger_struct.deinit();
}

