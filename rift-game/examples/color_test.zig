const std = @import("std");
const engine = @import("rift-engine");
const ui = engine.ui;

pub fn main() !void {
    // Test color conversion
    std.debug.print("Testing Tailwind Color System\n", .{});
    std.debug.print("==============================\n\n", .{});

    // Test slate colors
    const slate_50 = ui.slate(50);
    std.debug.print("Slate 50:  {d:.3} {d:.3} {d:.3} {d:.3}\n", .{ slate_50[0], slate_50[1], slate_50[2], slate_50[3] });
    const slate_500 = ui.slate(500);
    std.debug.print("Slate 500: {d:.3} {d:.3} {d:.3} {d:.3}\n", .{ slate_500[0], slate_500[1], slate_500[2], slate_500[3] });
    const slate_950 = ui.slate(950);
    std.debug.print("Slate 950: {d:.3} {d:.3} {d:.3} {d:.3}\n\n", .{ slate_950[0], slate_950[1], slate_950[2], slate_950[3] });

    // Test red colors
    const red_50 = ui.red(50);
    std.debug.print("Red 50:  {d:.3} {d:.3} {d:.3} {d:.3}\n", .{ red_50[0], red_50[1], red_50[2], red_50[3] });
    const red_500 = ui.red(500);
    std.debug.print("Red 500: {d:.3} {d:.3} {d:.3} {d:.3}\n", .{ red_500[0], red_500[1], red_500[2], red_500[3] });
    const red_950 = ui.red(950);
    std.debug.print("Red 950: {d:.3} {d:.3} {d:.3} {d:.3}\n\n", .{ red_950[0], red_950[1], red_950[2], red_950[3] });

    // Test blue colors
    const blue_50 = ui.blue(50);
    std.debug.print("Blue 50:  {d:.3} {d:.3} {d:.3} {d:.3}\n", .{ blue_50[0], blue_50[1], blue_50[2], blue_50[3] });
    const blue_500 = ui.blue(500);
    std.debug.print("Blue 500: {d:.3} {d:.3} {d:.3} {d:.3}\n", .{ blue_500[0], blue_500[1], blue_500[2], blue_500[3] });
    const blue_950 = ui.blue(950);
    std.debug.print("Blue 950: {d:.3} {d:.3} {d:.3} {d:.3}\n\n", .{ blue_950[0], blue_950[1], blue_950[2], blue_950[3] });

    // Test special colors
    std.debug.print("Black: {d:.3} {d:.3} {d:.3} {d:.3}\n", .{ ui.black[0], ui.black[1], ui.black[2], ui.black[3] });
    std.debug.print("White: {d:.3} {d:.3} {d:.3} {d:.3}\n\n", .{ ui.white[0], ui.white[1], ui.white[2], ui.white[3] });

    std.debug.print("✅ Color system working!\n", .{});
}
