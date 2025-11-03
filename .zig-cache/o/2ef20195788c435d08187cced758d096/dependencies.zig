pub const packages = struct {
    pub const @"glfw-0.3.0-YPzX96IuBQAxnlG-CIYgD6I-I47XwiJHRmjkKP--t_zv" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/glfw-0.3.0-YPzX96IuBQAxnlG-CIYgD6I-I47XwiJHRmjkKP--t_zv";
        pub const build_zig = @import("glfw-0.3.0-YPzX96IuBQAxnlG-CIYgD6I-I47XwiJHRmjkKP--t_zv");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
            .{ "glfw_c", "glfw_c-3.4.0-_9LYGAqqGQCrRETIkV6i6xZK-JPXkGp0lUkPadI2flTL" },
        };
    };
    pub const @"glfw_c-3.4.0-_9LYGAqqGQCrRETIkV6i6xZK-JPXkGp0lUkPadI2flTL" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/glfw_c-3.4.0-_9LYGAqqGQCrRETIkV6i6xZK-JPXkGp0lUkPadI2flTL";
        pub const build_zig = @import("glfw_c-3.4.0-_9LYGAqqGQCrRETIkV6i6xZK-JPXkGp0lUkPadI2flTL");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
            .{ "xcode_frameworks", "xcode_frameworks-1.0.0-28XBAdiWqgWY-PYYteApyjkn2YrBynlIUVLHfGgxYMec" },
            .{ "vulkan_headers", "vulkan_headers-1.4.310-serkODrKzgClkas6HfUAOvpPu7oEwUyFYOFIo9U7lBvu" },
            .{ "wayland_headers", "wayland_headers-1.23.90-zEDAaSnXCQA5_Ep0A31wKTeEejpxesPAxzFKtFkVaWut" },
            .{ "x11_headers", "x11_headers-1.8.12-evSsQYjhQQALR-Xc8fAJqFSLZ8A8bjbNl_j2vAS_3w2c" },
        };
    };
    pub const @"toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM";
        pub const build_zig = @import("toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
        };
    };
    pub const @"vulkan_headers-1.4.310-serkODrKzgClkas6HfUAOvpPu7oEwUyFYOFIo9U7lBvu" = struct {
        pub const available = false;
    };
    pub const @"vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK";
        pub const build_zig = @import("vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
            .{ "toolbox", "toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" },
        };
    };
    pub const @"wayland_headers-1.23.90-zEDAaSnXCQA5_Ep0A31wKTeEejpxesPAxzFKtFkVaWut" = struct {
        pub const available = false;
    };
    pub const @"x11_headers-1.8.12-evSsQYjhQQALR-Xc8fAJqFSLZ8A8bjbNl_j2vAS_3w2c" = struct {
        pub const available = false;
    };
    pub const @"xcode_frameworks-1.0.0-28XBAdiWqgWY-PYYteApyjkn2YrBynlIUVLHfGgxYMec" = struct {
        pub const available = false;
    };
};

pub const root_deps: []const struct { []const u8, []const u8 } = &.{
    .{ "vulkan_headers", "vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK" },
    .{ "zig_glfw", "glfw-0.3.0-YPzX96IuBQAxnlG-CIYgD6I-I47XwiJHRmjkKP--t_zv" },
};
