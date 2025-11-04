# MSDF Text Rendering in Rift Engine

This document explains how to use the MSDF (Multi-channel Signed Distance Field) text rendering system in Rift Engine.

## Overview

The text rendering system provides crisp, scalable text rendering at any size with smooth antialiasing. It uses MSDF atlases generated at build time from TrueType/OpenType fonts.

## Architecture

The text rendering system is **separate from ECS** to allow for future UI framework integration:

- **TextRenderer** - Low-level primitive for drawing text
- **Frame.drawText()** - Convenient API for rendering text
- Future: **UIRenderer** will use TextRenderer internally
- Future: Reactive UI framework will use UIRenderer

## Setup

### 1. Install Dependencies

```bash
# Install msdf-atlas-gen (required for build-time atlas generation)
brew install msdf-atlas-gen

# Or build from source:
# https://github.com/Chlumsky/msdf-atlas-gen
```

### 2. Add Font

Place your font file in the engine assets directory:

```bash
mkdir -p rift-engine/assets/fonts
cp /path/to/Inter.ttf rift-engine/assets/fonts/
```

The build system will automatically generate the MSDF atlas if the font exists.

### 3. Build

```bash
cd rift-game
zig build
```

This will:
- Compile MSDF shaders (`text.vert`, `text.frag`)
- Generate MSDF atlas from `Inter.ttf` (if present)
- Create `assets/fonts/atlas.png` and `assets/fonts/metrics.json`

## Usage

### Basic Text Rendering

```zig
const std = @import("std");
const RiftEngine = @import("rift-engine");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const engine = try RiftEngine.Engine.init(allocator, .{
        .window_width = 800,
        .window_height = 600,
        .window_title = "Text Example",
    });
    defer engine.deinit();

    while (engine.isRunning()) {
        var frame = try engine.beginFrame();
        defer frame.end();
        
        // Draw text at position (100, 100) with scale 1.0 and white color
        try frame.drawText(
            "Hello, World!",
            100,   // x position (pixels from left)
            100,   // y position (pixels from top)
            1.0,   // scale (1.0 = normal size)
            .{ 1.0, 1.0, 1.0, 1.0 }, // RGBA color (white)
        );
    }
}
```

### Text Rendering API

```zig
// Draw text on screen
try frame.drawText(
    text: []const u8,    // UTF-8 text string
    x: f32,              // X position in pixels (screen space)
    y: f32,              // Y position in pixels (screen space)
    scale: f32,          // Scale multiplier (1.0 = base size ~48px)
    color: [4]f32,       // RGBA color (0.0-1.0)
);
```

### Advanced Usage

For direct access to the text renderer:

```zig
if (frame.getTextRenderer()) |renderer| {
    // Access font metrics
    const font = &renderer.font;
    
    // Get glyph information
    if (font.getGlyph('A')) |glyph| {
        std.log.info("Glyph advance: {d}", .{glyph.advance});
    }
    
    // Measure text size
    const size = @import("rift-engine").text.font.measureText(font, "Hello", 1.0);
    std.log.info("Text size: {d}x{d}", .{size[0], size[1]});
}
```

## Examples

Run the text demo:

```bash
cd rift-game
zig build run-text-demo
```

The demo showcases:
- Various text sizes (0.5x to 2.0x)
- Different colors
- Special characters
- FPS counter
- Multiple text elements

## Font Configuration

### Character Set

Edit `rift-engine/charset.txt` to customize which characters are included in the atlas:

```
 !"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\]^_`abcdefghijklmnopqrstuvwxyz{|}~
```

### MSDF Generation Parameters

Edit `rift-engine/build.zig` to customize atlas generation:

```zig
const generate_msdf = b.addSystemCommand(&[_][]const u8{
    "msdf-atlas-gen",
    "-font", "assets/fonts/Inter.ttf",
    "-type", "msdf",
    "-format", "png",
    "-size", "48",      // Base glyph size
    "-pxrange", "4",    // Distance field range (affects smoothness)
    // ... other options
});
```

## Performance

- **GPU-accelerated**: All text rendering happens on the GPU
- **Batching**: Multiple text draws in a frame use shared buffers
- **Dynamic buffers**: Vertex/index buffers grow as needed
- **No texture uploads**: Atlas is loaded once at startup

## Troubleshooting

### "Failed to initialize text renderer"

This warning appears if the font atlas files are missing. Text rendering will be disabled but the engine will continue to work.

**Solution**: Make sure you have:
1. `msdf-atlas-gen` installed
2. `Inter.ttf` in `rift-engine/assets/fonts/`
3. Rebuilt with `zig build`

### Text not appearing

1. Check coordinates are within screen bounds
2. Ensure alpha channel is > 0 in color
3. Verify atlas files exist: `assets/fonts/atlas.png` and `assets/fonts/metrics.json`

### Blurry or pixelated text

Adjust the `pxrange` parameter in build.zig:
- Lower values (2-3): Sharper but less smooth
- Higher values (4-8): Smoother but may blur at small sizes

## Technical Details

### File Structure

```
rift-engine/
├── assets/fonts/           # Font assets (generated at build time)
│   ├── atlas.png          # MSDF texture atlas
│   └── metrics.json       # Glyph metrics and layout
├── charset.txt            # Character set for atlas generation
└── src/
    ├── shaders/
    │   ├── text.vert      # Text vertex shader
    │   ├── text.frag      # MSDF fragment shader
    │   ├── text_vert.spv  # Compiled vertex shader
    │   └── text_frag.spv  # Compiled fragment shader
    ├── text/
    │   ├── font.zig       # Font loading and glyph management
    │   └── text_renderer.zig  # Text rendering pipeline
    └── vulkan/
        └── texture.zig    # Texture loading (PNG support)
```

### Rendering Pipeline

1. **Layout**: Text string → quads (2 triangles per character)
2. **Upload**: Vertex/index data → dynamic GPU buffers
3. **Render**: Draw indexed triangles with MSDF shader
4. **Shader**: Sample 3-channel distance field → calculate opacity

### Coordinate System

- Origin: Top-left corner of screen
- X-axis: Increases to the right
- Y-axis: Increases downward
- Units: Pixels (screen space)

## Future Enhancements

- [ ] Text layout (word wrap, alignment, multi-line)
- [ ] Kerning support
- [ ] Multiple fonts
- [ ] Text effects (outline, shadow, glow)
- [ ] UI layout system
- [ ] Reactive UI framework integration

## References

- [MSDF Atlas Generator](https://github.com/Chlumsky/msdf-atlas-gen)
- [Multi-channel Signed Distance Fields](https://github.com/Chlumsky/msdfgen)
- [Valve's Original SDF Paper](https://steamcdn-a.akamaihd.net/apps/valve/2007/SIGGRAPH2007_AlphaTestedMagnification.pdf)

