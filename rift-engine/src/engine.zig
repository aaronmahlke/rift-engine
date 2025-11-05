const std = @import("std");
const c = @import("c.zig");

/// C bindings (for advanced use - keyboard input, etc)
pub const c_api = c;

// ECS
pub const World = @import("ecs/world.zig").World;
pub const Entity = @import("ecs/entity.zig").Entity;
pub const components = @import("ecs/components.zig");
pub const ComponentType = components.ComponentType;

// Resources
const MeshManager = @import("resources/mesh.zig").MeshManager;
const MaterialManager = @import("resources/material.zig").MaterialManager;
pub const MeshHandle = @import("resources/mesh.zig").MeshHandle;
pub const MaterialHandle = @import("resources/material.zig").MaterialHandle;
pub const Vertex = @import("vulkan/pipeline.zig").Vertex;

// Text rendering
const TextRenderer = @import("text/text_renderer.zig").TextRenderer;

// UI System
pub const ui = @import("ui.zig");
const UIRenderer = ui.UIRenderer;
const Element = ui.Element;

// Vulkan backend
const Device = @import("vulkan/device.zig").Device;
const Swapchain = @import("vulkan/swapchain.zig").Swapchain;
const Pipeline = @import("vulkan/pipeline.zig").Pipeline;
const Renderer = @import("vulkan/renderer.zig").Renderer;
const debug = @import("vulkan/debug.zig");

// Math
pub const math = @import("math.zig");
pub const Mat4 = math.Mat4;
pub const Transform = components.Transform;

// Shapes
pub const shapes = @import("shapes.zig");

/// Engine configuration
pub const EngineConfig = struct {
    window_width: u32 = 800,
    window_height: u32 = 600,
    window_title: [:0]const u8 = "Rift Engine",
    enable_validation: bool = false,
};

/// Frame handle for rendering
pub const Frame = @import("renderer/frame.zig").Frame;

/// GLFW callback for framebuffer resize
fn framebufferResizeCallback(window: ?*c.GLFWwindow, width: c_int, height: c_int) callconv(.c) void {
    _ = width;
    _ = height;
    
    const engine_ptr = c.glfwGetWindowUserPointer(window);
    if (engine_ptr) |ptr| {
        const engine: *Engine = @ptrCast(@alignCast(ptr));
        
        // Handle resize immediately (macOS blocks main loop during resize)
        // NO THROTTLING - let's see what happens!
        engine.handleResize() catch {
            // If resize fails, defer to main loop
            engine.resize_pending = true;
            return;
        };
        
        // If we have a render callback, render a frame now
        if (engine.render_callback) |callback| {
            callback(engine) catch {
                // Rendering failed, but that's ok
            };
        } else {
            // No callback, just request refresh
            c.glfwPostEmptyEvent();
        }
    }
}

/// GLFW callback for window refresh (called when window needs redraw)
fn windowRefreshCallback(window: ?*c.GLFWwindow) callconv(.c) void {
    const engine_ptr = c.glfwGetWindowUserPointer(window);
    if (engine_ptr) |ptr| {
        const engine: *Engine = @ptrCast(@alignCast(ptr));
        
        // Just mark that we need to handle resize/render
        // The actual rendering will happen in the main loop
        engine.resize_pending = true;
        c.glfwPostEmptyEvent();
    }
}

/// GLFW callback for mouse button events
fn mouseButtonCallback(window: ?*c.GLFWwindow, button: c_int, action: c_int, mods: c_int) callconv(.c) void {
    _ = mods;
    const engine_ptr = c.glfwGetWindowUserPointer(window);
    if (engine_ptr) |ptr| {
        const engine: *Engine = @ptrCast(@alignCast(ptr));
        if (engine.ui_renderer) |renderer| {
            if (engine.ui_root) |root| {
                var xpos: f64 = 0;
                var ypos: f64 = 0;
                c.glfwGetCursorPos(window, &xpos, &ypos);
                
                const x = @as(f32, @floatCast(xpos));
                const y = @as(f32, @floatCast(ypos));
                const btn = @as(u32, @intCast(button));
                
                if (action == c.GLFW_PRESS) {
                    renderer.handleMouseDown(root, x, y, btn);
                } else if (action == c.GLFW_RELEASE) {
                    renderer.handleMouseUp(root, x, y, btn);
                }
            }
        }
    }
}

/// GLFW callback for cursor position events
fn cursorPosCallback(window: ?*c.GLFWwindow, xpos: f64, ypos: f64) callconv(.c) void {
    const engine_ptr = c.glfwGetWindowUserPointer(window);
    if (engine_ptr) |ptr| {
        const engine: *Engine = @ptrCast(@alignCast(ptr));
        if (engine.ui_renderer) |renderer| {
            if (engine.ui_root) |root| {
                const x = @as(f32, @floatCast(xpos));
                const y = @as(f32, @floatCast(ypos));
                renderer.handleMouseMove(root, x, y);
            }
        }
    }
}

/// GLFW callback for keyboard events
fn keyCallback(window: ?*c.GLFWwindow, key: c_int, scancode: c_int, action: c_int, mods: c_int) callconv(.c) void {
    const engine_ptr = c.glfwGetWindowUserPointer(window);
    if (engine_ptr) |ptr| {
        const engine: *Engine = @ptrCast(@alignCast(ptr));
        if (engine.ui_renderer) |renderer| {
            const repeat = action == c.GLFW_REPEAT;
            const mods_u32 = @as(u32, @intCast(mods));
            
            if (action == c.GLFW_PRESS or action == c.GLFW_REPEAT) {
                renderer.handleKeyDown(@intCast(key), @intCast(scancode), mods_u32, repeat);
            } else if (action == c.GLFW_RELEASE) {
                renderer.handleKeyUp(@intCast(key), @intCast(scancode), mods_u32);
            }
        }
    }
}

/// GLFW callback for character input events
fn charCallback(window: ?*c.GLFWwindow, codepoint: c_uint) callconv(.c) void {
    const engine_ptr = c.glfwGetWindowUserPointer(window);
    if (engine_ptr) |ptr| {
        const engine: *Engine = @ptrCast(@alignCast(ptr));
        if (engine.ui_renderer) |renderer| {
            renderer.handleCharInput(@intCast(codepoint));
        }
    }
}

/// Main engine struct
pub const Engine = struct {
    allocator: std.mem.Allocator,

    // GLFW window
    window: ?*c.GLFWwindow,

    // Vulkan backend
    instance: c.VkInstance,
    debug_messenger: ?c.VkDebugUtilsMessengerEXT,
    surface: c.VkSurfaceKHR,
    device: Device,
    swapchain: Swapchain,
    pipeline: Pipeline,
    renderer: Renderer,

    // Resource managers
    mesh_manager: MeshManager,
    material_manager: MaterialManager,
    
    // Text renderer
    text_renderer: ?TextRenderer,

    // Timing
    start_time: i64,
    
    // Display
    content_scale_x: f32,
    content_scale_y: f32,
    window_width: u32,
    window_height: u32,
    
    // Resize handling (throttled realtime resize)
    resize_pending: bool,
    last_swapchain_recreation_time: i64,
    
    // Render callback for realtime resize
    render_callback: ?*const fn (*Engine) anyerror!void,
    render_callback_userdata: ?*anyopaque,
    
    // UI event handling (optional)
    ui_renderer: ?*UIRenderer,
    ui_root: ?*Element,

    pub fn init(allocator: std.mem.Allocator, config: EngineConfig) !*Engine {
        const engine = try allocator.create(Engine);
        errdefer allocator.destroy(engine);

        engine.allocator = allocator;
        engine.start_time = std.time.milliTimestamp();

        // Initialize GLFW
        _ = c.glfwSetErrorCallback(errorCallback);

        if (c.glfwInit() == c.GLFW_FALSE) {
            std.log.err("Failed to initialize GLFW", .{});
            return error.GLFWInitFailed;
        }
        errdefer c.glfwTerminate();

        if (c.glfwVulkanSupported() == c.GLFW_FALSE) {
            std.log.err("Vulkan not supported", .{});
            return error.VulkanNotSupported;
        }

        // Create window
        c.glfwWindowHint(c.GLFW_CLIENT_API, c.GLFW_NO_API);
        c.glfwWindowHint(c.GLFW_RESIZABLE, c.GLFW_TRUE);

        const window = c.glfwCreateWindow(
            @intCast(config.window_width),
            @intCast(config.window_height),
            config.window_title.ptr,
            null,
            null,
        );
        if (window == null) {
            std.log.err("Failed to create GLFW window", .{});
            return error.WindowCreationFailed;
        }
        errdefer c.glfwDestroyWindow(window);

        engine.window = window;
        engine.window_width = config.window_width;
        engine.window_height = config.window_height;
        
        // Initialize resize tracking
        engine.resize_pending = false;
        engine.last_swapchain_recreation_time = 0;
        engine.render_callback = null;
        engine.render_callback_userdata = null;
        engine.ui_renderer = null;
        engine.ui_root = null;
        
        // Set up window callbacks
        c.glfwSetWindowUserPointer(window, engine);
        _ = c.glfwSetFramebufferSizeCallback(window, framebufferResizeCallback);
        _ = c.glfwSetWindowRefreshCallback(window, windowRefreshCallback);
        _ = c.glfwSetMouseButtonCallback(window, mouseButtonCallback);
        _ = c.glfwSetCursorPosCallback(window, cursorPosCallback);
        _ = c.glfwSetKeyCallback(window, keyCallback);
        _ = c.glfwSetCharCallback(window, charCallback);
        
        // Query content scale for DPI-aware rendering
        var scale_x: f32 = 1.0;
        var scale_y: f32 = 1.0;
        c.glfwGetWindowContentScale(window, &scale_x, &scale_y);
        engine.content_scale_x = scale_x;
        engine.content_scale_y = scale_y;
        std.log.info("Content scale: {}x{} (DPI scaling)", .{scale_x, scale_y});

        // Check validation layer support if enabled
        const use_validation = if (config.enable_validation) blk: {
            const layers_supported = try debug.checkValidationLayerSupport(allocator);
            if (!layers_supported) {
                std.log.warn("Validation layers requested but not available - continuing without them", .{});
            }
            break :blk layers_supported;
        } else false;

        // Create Vulkan instance
        var app_info = c.VkApplicationInfo{
            .sType = c.VK_STRUCTURE_TYPE_APPLICATION_INFO,
            .pApplicationName = "Rift Engine App",
            .applicationVersion = c.VK_MAKE_VERSION(1, 0, 0),
            .pEngineName = "Rift Engine",
            .engineVersion = c.VK_MAKE_VERSION(1, 0, 0),
            .apiVersion = c.VK_API_VERSION_1_0,
            .pNext = null,
        };

        var glfw_extension_count: u32 = 0;
        const glfw_extensions = c.glfwGetRequiredInstanceExtensions(&glfw_extension_count);

        if (glfw_extensions == null) {
            std.log.err("glfwGetRequiredInstanceExtensions returned null", .{});
            return error.VulkanInstanceCreationFailed;
        }

        std.log.info("GLFW requires {} extensions", .{glfw_extension_count});

        var extensions = std.ArrayList([*:0]const u8){};
        defer extensions.deinit(allocator);

        for (0..glfw_extension_count) |i| {
            std.log.info("Extension {}: {s}", .{ i, glfw_extensions[i] });
            try extensions.append(allocator, glfw_extensions[i]);
        }

        if (use_validation) {
            try extensions.append(allocator, c.VK_EXT_DEBUG_UTILS_EXTENSION_NAME);
        }

        // On macOS, we need portability enumeration for MoltenVK
        try extensions.append(allocator, "VK_KHR_portability_enumeration");
        try extensions.append(allocator, "VK_KHR_get_physical_device_properties2");

        var create_info = c.VkInstanceCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
            .pApplicationInfo = &app_info,
            .enabledExtensionCount = @intCast(extensions.items.len),
            .ppEnabledExtensionNames = extensions.items.ptr,
            .enabledLayerCount = 0,
            .ppEnabledLayerNames = null,
            .flags = 0x00000001, // VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR
            .pNext = null,
        };

        if (use_validation) {
            create_info.enabledLayerCount = @intCast(debug.validation_layers.len);
            create_info.ppEnabledLayerNames = &debug.validation_layers;
        }

        var instance: c.VkInstance = undefined;
        var result = c.vkCreateInstance(&create_info, null, &instance);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to create Vulkan instance. Error code: {}", .{result});
            return error.VulkanInstanceCreationFailed;
        }
        errdefer c.vkDestroyInstance(instance, null);

        engine.instance = instance;

        // Setup debug messenger
        engine.debug_messenger = null;
        if (use_validation) {
            engine.debug_messenger = try debug.setupDebugMessenger(instance);
        }

        // Create surface
        var surface: c.VkSurfaceKHR = undefined;
        result = c.glfwCreateWindowSurface(instance, window, null, &surface);
        if (result != c.VK_SUCCESS) {
            std.log.err("Failed to create window surface. Error code: {}", .{result});
            return error.SurfaceCreationFailed;
        }
        errdefer c.vkDestroySurfaceKHR(instance, surface, null);

        engine.surface = surface;

        // Initialize device
        engine.device = try Device.init(allocator, instance, surface);
        errdefer engine.device.deinit();

        // Initialize swapchain
        engine.swapchain = try Swapchain.init(
            allocator,
            engine.device.physical_device,
            engine.device.logical_device,
            surface,
            window.?,
            engine.device.queue_indices.graphics_family.?,
            engine.device.queue_indices.present_family.?,
        );
        errdefer engine.swapchain.deinit(engine.device.logical_device);

        // Initialize pipeline
        engine.pipeline = try Pipeline.init(
            allocator,
            engine.device.logical_device,
            engine.device.physical_device,
            engine.swapchain.extent,
            engine.swapchain.format,
            engine.swapchain.image_views,
        );
        errdefer engine.pipeline.deinit(engine.device.logical_device);

        // Initialize renderer
        engine.renderer = try Renderer.init(
            allocator,
            engine.device.logical_device,
            engine.device.physical_device,
            engine.device.queue_indices.graphics_family.?,
            @intCast(engine.swapchain.images.len),
            engine.pipeline.descriptor_set_layout,
        );
        errdefer engine.renderer.deinit(engine.device.logical_device);

        // Initialize resource managers
        engine.mesh_manager = MeshManager.init(allocator);
        engine.material_manager = MaterialManager.init(allocator);
        
        // Try to initialize text renderer (optional, may fail if font not available)
        // Try to load font using runtime MSDF generation
        const font_mod = @import("text/font.zig");
        var font = font_mod.loadFontFromTTF(
            allocator,
            engine.device.logical_device,
            engine.device.physical_device,
            engine.renderer.command_pool,
            engine.device.graphics_queue,
            "assets/fonts/Inter-Regular.ttf",
            null, // Use default charset
        ) catch |err| {
            std.log.warn("Failed to load font: {}. Text rendering will be disabled.", .{err});
            engine.text_renderer = null;
            return engine;
        };
        
        engine.text_renderer = TextRenderer.initWithFont(
            allocator,
            engine.device.logical_device,
            engine.device.physical_device,
            engine.renderer.command_pool,
            engine.device.graphics_queue,
            engine.pipeline.render_pass,
            font,
        ) catch |err| blk: {
            std.log.warn("Failed to initialize text renderer: {}. Text rendering will be disabled.", .{err});
            font.deinit(engine.device.logical_device);
            break :blk null;
        };

        std.log.info("Rift Engine initialized successfully", .{});

        return engine;
    }

    pub fn deinit(self: *Engine) void {
        _ = c.vkDeviceWaitIdle(self.device.logical_device);

        if (self.text_renderer) |*tr| tr.deinit();
        self.mesh_manager.deinit(self.device.logical_device);
        self.material_manager.deinit();
        self.renderer.deinit(self.device.logical_device);
        self.pipeline.deinit(self.device.logical_device);
        self.swapchain.deinit(self.device.logical_device);
        self.device.deinit();

        c.vkDestroySurfaceKHR(self.instance, self.surface, null);

        if (self.debug_messenger) |messenger| {
            debug.destroyDebugMessenger(self.instance, messenger);
        }

        c.vkDestroyInstance(self.instance, null);

        if (self.window) |window| {
            c.glfwDestroyWindow(window);
        }
        c.glfwTerminate();

        self.allocator.destroy(self);
    }

    /// Check if the engine should continue running
    pub fn isRunning(self: *Engine) bool {
        return c.glfwWindowShouldClose(self.window) == c.GLFW_FALSE;
    }

    /// Poll events
    pub fn pollEvents(self: *Engine) void {
        c.glfwPollEvents();

        // Handle escape key
        if (c.glfwGetKey(self.window, c.GLFW_KEY_ESCAPE) == c.GLFW_PRESS) {
            c.glfwSetWindowShouldClose(self.window, c.GLFW_TRUE);
        }
    }

    /// Create a new world
    pub fn createWorld(self: *Engine) !*World {
        return try World.init(self.allocator);
    }

    /// Create a mesh resource
    pub fn createMesh(
        self: *Engine,
        vertices: []const Vertex,
        indices: ?[]const u16,
    ) !MeshHandle {
        return try self.mesh_manager.create(
            self.device.logical_device,
            self.device.physical_device,
            self.renderer.command_pool,
            self.device.graphics_queue,
            vertices,
            indices,
        );
    }

    /// Create a material resource
    pub fn createMaterial(self: *Engine, material: @import("resources/material.zig").Material) !MaterialHandle {
        return try self.material_manager.create(material);
    }

    /// Begin a new frame
    pub fn beginFrame(self: *Engine) !Frame {
        const current_time = std.time.milliTimestamp();
        const time = @as(f32, @floatFromInt(current_time - self.start_time)) / 1000.0;

        // Handle throttled realtime resize
        if (self.resize_pending) {
            const time_since_last_recreation = current_time - self.last_swapchain_recreation_time;
            // Throttle to max 60fps (16ms between recreations)
            if (time_since_last_recreation >= 16) {
                try self.handleResize();
                self.resize_pending = false;
            }
        }

        return try Frame.init(self, time);
    }

    /// Get current time in seconds
    pub fn getTime(self: *Engine) f32 {
        const current_time = std.time.milliTimestamp();
        return @as(f32, @floatFromInt(current_time - self.start_time)) / 1000.0;
    }
    
    /// Set render callback for realtime resize (optional)
    /// The callback will be invoked during window resize to render frames
    pub fn setRenderCallback(self: *Engine, callback: *const fn (*Engine) anyerror!void) void {
        self.render_callback = callback;
    }
    
    /// Handle window resize (recreate swapchain and framebuffers)
    pub fn handleResize(self: *Engine) !void {
        // Update window dimensions
        var width: c_int = 0;
        var height: c_int = 0;
        c.glfwGetFramebufferSize(self.window, &width, &height);
        
        // Skip if window is minimized (width or height is 0)
        if (width == 0 or height == 0) {
            return;
        }
        
        std.log.info("Recreating swapchain...", .{});
        
        try self.swapchain.recreate(
            self.device.physical_device,
            self.device.logical_device,
            self.surface,
            self.window.?,
            self.device.queue_indices.graphics_family.?,
            self.device.queue_indices.present_family.?,
        );
        
        try self.pipeline.recreateFramebuffers(
            self.device.logical_device,
            self.device.physical_device,
            self.swapchain.extent,
            self.swapchain.image_views,
        );
        
        // Update tracking
        self.last_swapchain_recreation_time = std.time.milliTimestamp();
    }
};

fn errorCallback(error_code: c_int, description: [*c]const u8) callconv(.c) void {
    std.log.err("GLFW Error {}: {s}", .{ error_code, description });
}
