// UI System Module
// Phase 1: Basic element tree and rendering

// Core UI types
pub const Element = @import("ui/element.zig").Element;
pub const ElementIdGenerator = @import("ui/element.zig").ElementIdGenerator;
pub const ElementType = @import("ui/element.zig").ElementType;

// Styling
pub const Style = @import("ui/style.zig").Style;
pub const SizeValue = @import("ui/style.zig").SizeValue;

// Layout
pub const Layout = @import("ui/layout.zig").Layout;
pub const BlockLayout = @import("ui/block_layout.zig").BlockLayout;
pub const FlexLayout = @import("ui/flex_layout.zig").FlexLayout;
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

