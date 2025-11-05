const std = @import("std");
const engine = @import("rift-engine");
const ui = engine.ui;
const c = engine.c_api;

// Build UI tree with interactive elements
fn buildUITree(builder: *ui.Builder, button1_color: *[4]f32, button3_color: *[4]f32, button2_state: *bool) !*ui.Element {
    // Build buttons with event listeners
    const button1 = try builder.box(.{
        .width = ui.px(300),
        .height = ui.px(80),
        .background_color = button1_color.*,
        .border_radius = ui.radius(8),
        .flex_direction = .row,
        .justify_content = .center,
        .align_items = .center,
        .pointer_events = true,
        .children = &.{
            try builder.text("Click Me!", .{
                .font_size = 24,
                .color = ui.white,
            }),
        },
    });

    // Add click handler to button 1
    try button1.addEventListener(ui.ClickEvent, handleButton1Click, button1_color, false);
    try button1.addEventListener(ui.MouseEnterEvent, handleButtonHoverEnter, null, false);
    try button1.addEventListener(ui.MouseLeaveEvent, handleButtonHoverLeave, null, false);

    // Button 2
    const button2 = try builder.box(.{
        .width = ui.px(300),
        .height = ui.px(80),
        .background_color = ui.green(500),
        .border_radius = ui.radius(8),
        .flex_direction = .row,
        .justify_content = .center,
        .align_items = .center,
        .pointer_events = true,
        .children = &.{
            try builder.text("Toggle Color", .{
                .font_size = 24,
                .color = ui.white,
            }),
        },
    });
    try button2.addEventListener(ui.ClickEvent, handleButton2Click, button2_state, false);

    // Button 3
    const button3 = try builder.box(.{
        .width = ui.px(300),
        .height = ui.px(80),
        .background_color = button3_color.*,
        .border_radius = ui.radius(8),
        .flex_direction = .row,
        .justify_content = .center,
        .align_items = .center,
        .pointer_events = true,
        .focusable = true,
        .children = &.{
            try builder.text("Click & Press Space", .{
                .font_size = 24,
                .color = ui.white,
            }),
        },
    });
    try button3.addEventListener(ui.KeyDownEvent, handleButton3KeyDown, button3_color, false);
    try button3.addEventListener(ui.FocusEvent, handleButtonFocus, null, false);
    try button3.addEventListener(ui.BlurEvent, handleButtonBlur, null, false);

    // Build main UI tree
    return try builder.box(.{
        .width = ui.auto(),
        .height = ui.auto(),
        .background_color = ui.slate(900),
        .padding = 40,
        .flex_direction = .column,
        .justify_content = .center,
        .align_items = .center,
        .gap = 20,
        .children = &.{
            try builder.text("Event System Demo", .{
                .font_size = 48,
                .color = ui.white,
            }),
            try builder.text("Click the buttons below to see events in action", .{
                .font_size = 20,
                .color = ui.slate(400),
            }),
            button1,
            button2,
            button3,
            try builder.text("Hover and click the buttons!", .{
                .font_size = 18,
                .color = ui.slate(500),
            }),
        },
    });
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize engine
    const eng = try engine.Engine.init(allocator, .{
        .window_width = 1280,
        .window_height = 720,
        .window_title = "Event System Demo",
    });
    defer eng.deinit();

    std.log.info("Event System Demo - interactive UI", .{});

    // Color state for buttons (will be captured in event handlers)
    var button1_color: [4]f32 = ui.blue(500);
    var button3_color: [4]f32 = ui.purple(500);
    var button2_state = false;

    // Create ID generator and builder
    var id_gen = ui.ElementIdGenerator.init();
    var builder = ui.Builder.init(allocator, &id_gen);

    // Build UI tree
    const root = try buildUITree(&builder, &button1_color, &button3_color, &button2_state);
    defer root.deinit();

    // Debug print tree
    std.log.info("UI Tree:", .{});
    root.debugPrint(0);

    // Create UI renderer
    const text_renderer_ptr = if (eng.text_renderer) |*tr| tr else null;
    var ui_renderer = try ui.UIRenderer.init(allocator, eng.device.logical_device, eng.pipeline.render_pass, text_renderer_ptr);
    defer ui_renderer.deinit();

    // Wire up UI for events (Engine will forward GLFW callbacks)
    eng.ui_renderer = &ui_renderer;
    eng.ui_root = root;

    // Main loop
    while (eng.isRunning()) {
        eng.pollEvents();

        var frame = try eng.beginFrame();
        defer frame.end();

        // Render UI (apply DPI scaling)
        try ui_renderer.render(root, frame.command_buffer, eng.swapchain.extent.width, eng.swapchain.extent.height, eng.content_scale_x);
    }
}

// Event handler callbacks

fn handleButton1Click(elem: *ui.Element, evt: *ui.ClickEvent, context: ?*anyopaque) void {
    _ = evt;
    const color_ptr: *[4]f32 = @ptrCast(@alignCast(context.?));

    // Cycle through colors on each click
    const colors = [_][4]f32{
        ui.blue(500),
        ui.red(500),
        ui.yellow(500),
        ui.green(500),
    };

    // Find current color and pick next
    for (colors, 0..) |color, i| {
        const matches = color_ptr.*[0] == color[0] and
            color_ptr.*[1] == color[1] and
            color_ptr.*[2] == color[2] and
            color_ptr.*[3] == color[3];
        if (matches) {
            color_ptr.* = colors[(i + 1) % colors.len];
            break;
        }
    }

    elem.style.background_color = color_ptr.*;
    std.debug.print("Button 1 clicked! Color changed.\n", .{});
}

fn handleButton2Click(elem: *ui.Element, evt: *ui.ClickEvent, context: ?*anyopaque) void {
    _ = evt;
    const state_ptr: *bool = @ptrCast(@alignCast(context.?));
    state_ptr.* = !state_ptr.*;

    elem.style.background_color = if (state_ptr.*) ui.green(500) else ui.orange(500);
    std.debug.print("Button 2 clicked! Toggled: {}\n", .{state_ptr.*});
}

fn handleButton3KeyDown(elem: *ui.Element, evt: *ui.KeyDownEvent, context: ?*anyopaque) void {
    const color_ptr: *[4]f32 = @ptrCast(@alignCast(context.?));

    // Space key
    if (evt.key == c.GLFW_KEY_SPACE) {
        // Random color
        var prng = std.Random.DefaultPrng.init(@intCast(std.time.milliTimestamp()));
        const random = prng.random();

        const hue = random.float(f32) * 360.0;
        const random_oklch = ui.Oklch{
            .l = 0.65,
            .c = 0.2,
            .h = hue,
        };
        color_ptr.* = random_oklch.toRgba();
        elem.style.background_color = color_ptr.*;
        std.debug.print("Button 3 space pressed! Random color.\n", .{});
    }
}

fn handleButtonHoverEnter(elem: *ui.Element, evt: *ui.MouseEnterEvent, context: ?*anyopaque) void {
    _ = evt;
    _ = context;

    // Brighten on hover
    const color = elem.style.background_color;
    var brightened = color;
    brightened[0] = @min(1.0, color[0] * 1.2);
    brightened[1] = @min(1.0, color[1] * 1.2);
    brightened[2] = @min(1.0, color[2] * 1.2);
    elem.style.background_color = brightened;
    std.debug.print("Mouse entered button!\n", .{});
}

fn handleButtonHoverLeave(elem: *ui.Element, evt: *ui.MouseLeaveEvent, context: ?*anyopaque) void {
    _ = evt;
    _ = context;

    // Restore on leave (darken)
    const color = elem.style.background_color;
    var darkened = color;
    darkened[0] = color[0] / 1.2;
    darkened[1] = color[1] / 1.2;
    darkened[2] = color[2] / 1.2;
    elem.style.background_color = darkened;
    std.debug.print("Mouse left button!\n", .{});
}

fn handleButtonFocus(elem: *ui.Element, evt: *ui.FocusEvent, context: ?*anyopaque) void {
    _ = evt;
    _ = context;

    // Brighten background on focus (visual feedback)
    const color = elem.style.background_color;
    var brightened = color;
    brightened[0] = @min(1.0, color[0] * 1.3);
    brightened[1] = @min(1.0, color[1] * 1.3);
    brightened[2] = @min(1.0, color[2] * 1.3);
    elem.style.background_color = brightened;
    std.debug.print("Button focused!\n", .{});
}

fn handleButtonBlur(elem: *ui.Element, evt: *ui.BlurEvent, context: ?*anyopaque) void {
    _ = evt;
    _ = context;

    // Darken background on blur (restore)
    const color = elem.style.background_color;
    var darkened = color;
    darkened[0] = color[0] / 1.3;
    darkened[1] = color[1] / 1.3;
    darkened[2] = color[2] / 1.3;
    elem.style.background_color = darkened;
    std.debug.print("Button blurred!\n", .{});
}
