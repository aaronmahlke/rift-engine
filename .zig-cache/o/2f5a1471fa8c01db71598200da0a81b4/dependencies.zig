pub const packages = struct {
    pub const @"X11_zig-1.0.0-UuAzbPErwABC1ipjd_LjusP3WFdJFcuSNYgzsyLexUAi" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/X11_zig-1.0.0-UuAzbPErwABC1ipjd_LjusP3WFdJFcuSNYgzsyLexUAi";
        pub const build_zig = @import("X11_zig-1.0.0-UuAzbPErwABC1ipjd_LjusP3WFdJFcuSNYgzsyLexUAi");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
            .{ "toolbox", "toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" },
        };
    };
    pub const @"glfw_zig-1.0.0-NrvYo77XGQBb0-E-2U1eurqWuIJeI1zFbKC2vZaeKORt" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/glfw_zig-1.0.0-NrvYo77XGQBb0-E-2U1eurqWuIJeI1zFbKC2vZaeKORt";
        pub const build_zig = @import("glfw_zig-1.0.0-NrvYo77XGQBb0-E-2U1eurqWuIJeI1zFbKC2vZaeKORt");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
            .{ "toolbox", "toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" },
            .{ "wayland_zig", "wayland_zig-1.0.0-JmY-j58-CgCm8e2k4OXero6r99fxEzVXYb5PemjeVBiy" },
            .{ "X11_zig", "X11_zig-1.0.0-UuAzbPErwABC1ipjd_LjusP3WFdJFcuSNYgzsyLexUAi" },
            .{ "vulkan_zig", "vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK" },
        };
    };
    pub const @"toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM";
        pub const build_zig = @import("toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
        };
    };
    pub const @"vulkan-0.0.0-r7Ytx91DAwDKIXS2K_fFa-c_SJ5py7K1eCKwPcc33NcQ" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/vulkan-0.0.0-r7Ytx91DAwDKIXS2K_fFa-c_SJ5py7K1eCKwPcc33NcQ";
        pub const build_zig = @import("vulkan-0.0.0-r7Ytx91DAwDKIXS2K_fFa-c_SJ5py7K1eCKwPcc33NcQ");
        pub const deps: []const struct { []const u8, []const u8 } = &.{};
    };
    pub const @"vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK";
        pub const build_zig = @import("vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
            .{ "toolbox", "toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" },
        };
    };
    pub const @"wayland_zig-1.0.0-JmY-j58-CgCm8e2k4OXero6r99fxEzVXYb5PemjeVBiy" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/wayland_zig-1.0.0-JmY-j58-CgCm8e2k4OXero6r99fxEzVXYb5PemjeVBiy";
        pub const build_zig = @import("wayland_zig-1.0.0-JmY-j58-CgCm8e2k4OXero6r99fxEzVXYb5PemjeVBiy");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
            .{ "toolbox", "toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" },
        };
    };
};

pub const root_deps: []const struct { []const u8, []const u8 } = &.{
    .{ "vulkan_zig", "vulkan-0.0.0-r7Ytx91DAwDKIXS2K_fFa-c_SJ5py7K1eCKwPcc33NcQ" },
    .{ "glfw", "glfw_zig-1.0.0-NrvYo77XGQBb0-E-2U1eurqWuIJeI1zFbKC2vZaeKORt" },
};
