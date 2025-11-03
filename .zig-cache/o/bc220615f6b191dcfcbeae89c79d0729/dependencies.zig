pub const packages = struct {
    pub const @"toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM";
        pub const build_zig = @import("toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
        };
    };
    pub const @"vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK" = struct {
        pub const build_root = "/Users/aaronmahlke/.cache/zig/p/vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK";
        pub const build_zig = @import("vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK");
        pub const deps: []const struct { []const u8, []const u8 } = &.{
            .{ "toolbox", "toolbox-1.12.6-kRAu4BJbAAAGPWPltdn1vwY83xau2Zh9015JTQ0MZjyM" },
        };
    };
};

pub const root_deps: []const struct { []const u8, []const u8 } = &.{
    .{ "vulkan_headers", "vulkan_zig-1.0.0-p2wg3jo1HwGrGd67vKjVjhP1rgZeqUM_oIyu88-e82bK" },
};
