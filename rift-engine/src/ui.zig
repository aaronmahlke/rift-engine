// UI System Module
// Phase 1: Basic element tree and rendering

// Core UI types
pub const Element = @import("ui/element.zig").Element;
pub const ElementIdGenerator = @import("ui/element.zig").ElementIdGenerator;
pub const ElementType = @import("ui/element.zig").ElementType;

// Styling
pub const Style = @import("ui/style.zig").Style;
pub const SizeValue = @import("ui/style.zig").SizeValue;
pub const BorderRadius = @import("ui/style.zig").BorderRadius;

// Layout
pub const Layout = @import("ui/layout.zig").Layout;
pub const LayoutEngine = @import("ui/layout_engine.zig").LayoutEngine;
pub const FlexDirection = @import("ui/style.zig").FlexDirection;
pub const JustifyContent = @import("ui/style.zig").JustifyContent;
pub const AlignItems = @import("ui/style.zig").AlignItems;

// Rendering
pub const UIRenderer = @import("ui/renderer.zig").UIRenderer;

// Text measurement
pub const TextMeasure = @import("ui/text_measure.zig").TextMeasure;

// Declarative builder API
pub const Builder = @import("ui/builder.zig").Builder;
pub const px = @import("ui/builder.zig").px;
pub const percent = @import("ui/builder.zig").percent;
pub const auto = @import("ui/builder.zig").auto;

// Event system
pub const event = @import("ui/event.zig");
pub const EventBase = event.EventBase;
pub const EventPhase = event.EventPhase;
pub const ClickEvent = event.ClickEvent;
pub const MouseMoveEvent = event.MouseMoveEvent;
pub const MouseEnterEvent = event.MouseEnterEvent;
pub const MouseLeaveEvent = event.MouseLeaveEvent;
pub const MouseDownEvent = event.MouseDownEvent;
pub const MouseUpEvent = event.MouseUpEvent;
pub const KeyDownEvent = event.KeyDownEvent;
pub const KeyUpEvent = event.KeyUpEvent;
pub const CharInputEvent = event.CharInputEvent;
pub const FocusEvent = event.FocusEvent;
pub const BlurEvent = event.BlurEvent;

// Color system
const color = @import("ui/color.zig");
pub const Oklch = color.Oklch;

// Tailwind color scales (functions with ui.slate(500) syntax)
pub const red = color.red;
pub const orange = color.orange;
pub const amber = color.amber;
pub const yellow = color.yellow;
pub const lime = color.lime;
pub const green = color.green;
pub const emerald = color.emerald;
pub const teal = color.teal;
pub const cyan = color.cyan;
pub const sky = color.sky;
pub const blue = color.blue;
pub const indigo = color.indigo;
pub const violet = color.violet;
pub const purple = color.purple;
pub const fuchsia = color.fuchsia;
pub const pink = color.pink;
pub const rose = color.rose;
pub const slate = color.slate;
pub const gray = color.gray;
pub const zinc = color.zinc;
pub const neutral = color.neutral;
pub const stone = color.stone;
pub const black = color.black;
pub const white = color.white;

/// Convenience function for uniform border radius (all corners the same)
pub fn radius(r: f32) BorderRadius {
    return BorderRadius{
        .top_left = r,
        .top_right = r,
        .bottom_right = r,
        .bottom_left = r,
    };
}

