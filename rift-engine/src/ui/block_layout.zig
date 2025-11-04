const std = @import("std");
const Element = @import("element.zig").Element;
const ElementType = @import("element.zig").ElementType;
const TextMeasure = @import("text_measure.zig").TextMeasure;

/// Block layout engine - implements vertical stacking of elements
pub const BlockLayout = struct {
    text_measure: ?TextMeasure,
    
    pub fn init(text_measure: ?TextMeasure) BlockLayout {
        return .{ .text_measure = text_measure };
    }
    
    /// Layout an element and its children using block layout
    pub fn layout(self: *BlockLayout, elem: *Element, parent_width: f32, parent_height: f32, start_y: f32) void {
        // Calculate intrinsic size (content size)
        const intrinsic = self.measureContent(elem);
        
        // Resolve width and height
        const content_width = elem.style.width.resolve(parent_width, intrinsic.width);
        const content_height = elem.style.height.resolve(parent_height, intrinsic.height);
        
        // Calculate box model dimensions
        const padding_h = elem.style.padding_left + elem.style.padding_right;
        const padding_v = elem.style.padding_top + elem.style.padding_bottom;
        const border_w = elem.style.border_width * 2;
        
        // Border box = content + padding + border
        const border_width = content_width + padding_h + border_w;
        const border_height = content_height + padding_v + border_w;
        
        // Margin box = border box + margin
        const margin_width = border_width + elem.style.margin_left + elem.style.margin_right;
        const margin_height = border_height + elem.style.margin_top + elem.style.margin_bottom;
        
        // Position border box at start_y + top margin
        elem.layout.border_x = elem.style.margin_left;
        elem.layout.border_y = start_y + elem.style.margin_top;
        elem.layout.border_width = border_width;
        elem.layout.border_height = border_height;
        
        // Content box is inside padding and border
        elem.layout.content_x = elem.layout.border_x + elem.style.border_width + elem.style.padding_left;
        elem.layout.content_y = elem.layout.border_y + elem.style.border_width + elem.style.padding_top;
        elem.layout.content_width = content_width;
        elem.layout.content_height = content_height;
        
        // Margin box
        elem.layout.margin_x = 0;
        elem.layout.margin_y = start_y;
        elem.layout.margin_width = margin_width;
        elem.layout.margin_height = margin_height;
        
        // Legacy compatibility (Phase 1)
        elem.layout.x = elem.layout.border_x;
        elem.layout.y = elem.layout.border_y;
        elem.layout.width = border_width;
        elem.layout.height = border_height;
        
        // Layout children (block flow - stack vertically within parent's content box)
        if (elem.children.items.len > 0) {
            // Children start at parent's content area (inside padding)
            var child_y = elem.layout.content_y;
            
            for (elem.children.items) |child| {
                // Layout child, offsetting by parent's content_x for horizontal positioning
                const saved_margin_left = child.style.margin_left;
                child.style.margin_left += elem.layout.content_x;
                defer child.style.margin_left = saved_margin_left;
                
                self.layout(child, content_width, content_height, child_y);
                
                // Next child starts after this one's margin box
                child_y += child.layout.margin_height;
            }
        }
    }
    
    /// Measure intrinsic content size of an element
    fn measureContent(self: *BlockLayout, elem: *Element) ContentSize {
        switch (elem.element_type) {
            .text => {
                // Measure text if we have a text measurer
                if (self.text_measure) |*tm| {
                    if (elem.text_content) |text| {
                        const size = tm.measure(text, elem.style.font_size);
                        return ContentSize{
                            .width = size.width,
                            .height = size.height,
                        };
                    }
                }
                // Fallback if no text or measurer
                return ContentSize{ .width = 0, .height = elem.style.font_size };
            },
            .box => {
                // For boxes, measure children
                if (elem.children.items.len == 0) {
                    return ContentSize{ .width = 0, .height = 0 };
                }
                
                var max_width: f32 = 0;
                var total_height: f32 = 0;
                
                for (elem.children.items) |child| {
                    const child_size = self.measureContent(child);
                    
                    // Add child's box model
                    const child_padding_h = child.style.padding_left + child.style.padding_right;
                    const child_padding_v = child.style.padding_top + child.style.padding_bottom;
                    const child_border = child.style.border_width * 2;
                    const child_margin_h = child.style.margin_left + child.style.margin_right;
                    const child_margin_v = child.style.margin_top + child.style.margin_bottom;
                    
                    const child_total_width = child_size.width + child_padding_h + child_border + child_margin_h;
                    const child_total_height = child_size.height + child_padding_v + child_border + child_margin_v;
                    
                    max_width = @max(max_width, child_total_width);
                    total_height += child_total_height;
                }
                
                return ContentSize{
                    .width = max_width,
                    .height = total_height,
                };
            },
        }
    }
};

const ContentSize = struct {
    width: f32,
    height: f32,
};

