const std = @import("std");
const c = @import("../c.zig");
const Font = @import("font.zig").Font;
const Buffer = @import("../vulkan/buffer.zig").Buffer;

/// Vertex format for text rendering with texture array support
pub const TextVertex = extern struct {
    position: [2]f32,
    tex_coord: [2]f32,
    color: [4]f32,
    layer: u32, // Which layer in the texture array (font size index)
};

/// Push constants for text rendering
pub const TextPushConstants = extern struct {
    screen_size: [2]f32,
    position: [2]f32,
    scale: f32,
    padding: [3]f32, // Padding to align color to 16 bytes
    color: [4]f32,
    px_range: f32,
    padding2: [3]f32, // Padding after px_range
};

/// Text renderer manages multi-atlas text drawing with on-demand font loading
pub const TextRenderer = struct {
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    render_pass: c.VkRenderPass,

    // Pipeline resources
    pipeline: c.VkPipeline,
    pipeline_layout: c.VkPipelineLayout,
    descriptor_set_layout: c.VkDescriptorSetLayout,
    descriptor_pool: c.VkDescriptorPool,

    // Multi-atlas support with texture array: size -> (Font, layer_index)
    fonts: std.AutoHashMap(u32, Font),
    font_layers: std.AutoHashMap(u32, u32), // size -> layer index in array
    font_path: []const u8, // Path to font file for on-demand loading
    array_texture: ?@import("../vulkan/texture.zig").Texture, // Array texture for all font sizes
    descriptor_set: c.VkDescriptorSet, // Single descriptor set for array texture

    // Batching support - accumulate all text in a frame (all sizes in one batch!)
    batch_vertices: std.ArrayList(TextVertex),
    batch_indices: std.ArrayList(u16),

    // UI pipeline to rebind after text flush
    ui_pipeline: ?c.VkPipeline,
    ui_pipeline_layout: ?c.VkPipelineLayout,

    // Dynamic vertex buffer
    vertex_buffer: ?Buffer,
    index_buffer: ?Buffer,
    max_chars: usize,

    // Track loaded sizes for cache management
    loaded_sizes: std.ArrayList(u32), // List of loaded font sizes in order (for LRU eviction later)
    const MAX_CACHED_SIZES = 32; // Maximum number of font sizes to cache

    /// Initialize text renderer with on-demand font loading
    pub fn init(
        allocator: std.mem.Allocator,
        device: c.VkDevice,
        physical_device: c.VkPhysicalDevice,
        command_pool: c.VkCommandPool,
        queue: c.VkQueue,
        render_pass: c.VkRenderPass,
        font_path: []const u8,
    ) !TextRenderer {
        // Create descriptor set layout
        const sampler_binding = c.VkDescriptorSetLayoutBinding{
            .binding = 0,
            .descriptorType = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
            .descriptorCount = 1,
            .stageFlags = c.VK_SHADER_STAGE_FRAGMENT_BIT,
            .pImmutableSamplers = null,
        };

        const layout_info = c.VkDescriptorSetLayoutCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
            .bindingCount = 1,
            .pBindings = &sampler_binding,
            .flags = 0,
            .pNext = null,
        };

        var descriptor_set_layout: c.VkDescriptorSetLayout = undefined;
        var result = c.vkCreateDescriptorSetLayout(device, &layout_info, null, &descriptor_set_layout);
        if (result != c.VK_SUCCESS) return error.DescriptorSetLayoutCreationFailed;
        errdefer c.vkDestroyDescriptorSetLayout(device, descriptor_set_layout, null);

        // Create pipeline layout with push constants
        const push_constant_range = c.VkPushConstantRange{
            .stageFlags = c.VK_SHADER_STAGE_VERTEX_BIT | c.VK_SHADER_STAGE_FRAGMENT_BIT,
            .offset = 0,
            .size = @sizeOf(TextPushConstants),
        };

        const pipeline_layout_info = c.VkPipelineLayoutCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
            .setLayoutCount = 1,
            .pSetLayouts = &descriptor_set_layout,
            .pushConstantRangeCount = 1,
            .pPushConstantRanges = &push_constant_range,
            .flags = 0,
            .pNext = null,
        };

        var pipeline_layout: c.VkPipelineLayout = undefined;
        result = c.vkCreatePipelineLayout(device, &pipeline_layout_info, null, &pipeline_layout);
        if (result != c.VK_SUCCESS) return error.PipelineLayoutCreationFailed;
        errdefer c.vkDestroyPipelineLayout(device, pipeline_layout, null);

        // Create pipeline
        const pipeline = try createTextPipeline(
            allocator,
            device,
            render_pass,
            pipeline_layout,
        );
        errdefer c.vkDestroyPipeline(device, pipeline, null);

        // Create descriptor pool (support up to 32 different font sizes)
        const pool_size = c.VkDescriptorPoolSize{
            .type = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
            .descriptorCount = 32,
        };

        const pool_info = c.VkDescriptorPoolCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
            .poolSizeCount = 1,
            .pPoolSizes = &pool_size,
            .maxSets = 32,
            .flags = 0,
            .pNext = null,
        };

        var descriptor_pool: c.VkDescriptorPool = undefined;
        result = c.vkCreateDescriptorPool(device, &pool_info, null, &descriptor_pool);
        if (result != c.VK_SUCCESS) return error.DescriptorPoolCreationFailed;
        errdefer c.vkDestroyDescriptorPool(device, descriptor_pool, null);

        // Duplicate font_path string for storage
        const font_path_copy = try allocator.dupe(u8, font_path);
        errdefer allocator.free(font_path_copy);

        // Initialize empty font structures - fonts loaded on-demand
        var fonts_map = std.AutoHashMap(u32, Font).init(allocator);
        errdefer {
            var font_iter = fonts_map.valueIterator();
            while (font_iter.next()) |font| font.deinit(device);
            fonts_map.deinit();
        }

        var font_layers_map = std.AutoHashMap(u32, u32).init(allocator);
        errdefer font_layers_map.deinit();

        var loaded_sizes_list = std.ArrayList(u32){};
        errdefer loaded_sizes_list.deinit(allocator);

        // Allocate a descriptor set (will be updated when first font is loaded)
        const alloc_info = c.VkDescriptorSetAllocateInfo{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
            .descriptorPool = descriptor_pool,
            .descriptorSetCount = 1,
            .pSetLayouts = &descriptor_set_layout,
            .pNext = null,
        };

        var descriptor_set: c.VkDescriptorSet = undefined;
        result = c.vkAllocateDescriptorSets(device, &alloc_info, &descriptor_set);
        if (result != c.VK_SUCCESS) return error.DescriptorSetAllocationFailed;

        std.log.info("Text renderer initialized with on-demand font loading (max {} sizes cached)", .{MAX_CACHED_SIZES});

        return TextRenderer{
            .allocator = allocator,
            .device = device,
            .physical_device = physical_device,
            .command_pool = command_pool,
            .queue = queue,
            .render_pass = render_pass,
            .pipeline = pipeline,
            .pipeline_layout = pipeline_layout,
            .descriptor_set_layout = descriptor_set_layout,
            .descriptor_pool = descriptor_pool,
            .fonts = fonts_map,
            .font_layers = font_layers_map,
            .font_path = font_path_copy,
            .array_texture = null, // Created on-demand when first font is loaded
            .descriptor_set = descriptor_set, // Allocated now, updated when texture is created
            .batch_vertices = std.ArrayList(TextVertex){},
            .batch_indices = std.ArrayList(u16){},
            .ui_pipeline = null,
            .ui_pipeline_layout = null,
            .vertex_buffer = null,
            .index_buffer = null,
            .max_chars = 1024,
            .loaded_sizes = loaded_sizes_list,
        };
    }

    /// Set the UI pipeline to rebind after text flushes
    pub fn setUIPipeline(self: *TextRenderer, pipeline: c.VkPipeline, layout: c.VkPipelineLayout) void {
        self.ui_pipeline = pipeline;
        self.ui_pipeline_layout = layout;
    }

    /// Load a font at a specific pixel size and recreate texture array
    /// This is expensive (recreates entire array) but only happens once per new size
    fn loadFontSize(self: *TextRenderer, pixel_size: u32) !void {
        // Check if already loaded
        if (self.fonts.contains(pixel_size)) return;

        std.log.info("Loading font at {}px (DPI-aware)...", .{pixel_size});

        // Load the font using FontCache
        const font_cache_mod = @import("font_cache.zig");
        var font_cache = try font_cache_mod.FontCache.init(self.allocator, .{});
        defer font_cache.deinit();

        const baked_font = try font_cache.loadFontFreeType(self.font_path, pixel_size, null);
        defer {
            self.allocator.free(baked_font.glyphs);
            self.allocator.free(baked_font.atlas_pixels);
        }

        // All atlases must be the same dimensions
        const atlas_width = baked_font.atlas_width;
        const atlas_height = baked_font.atlas_height;

        // If this is the first font, just use its dimensions
        // Otherwise, verify dimensions match existing atlases
        if (self.loaded_sizes.items.len > 0) {
            const existing_font = self.fonts.get(self.loaded_sizes.items[0]).?;
            const existing_width = @as(u32, @intFromFloat(existing_font.atlas_width));
            const existing_height = @as(u32, @intFromFloat(existing_font.atlas_height));
            if (atlas_width != existing_width or atlas_height != existing_height) {
                std.log.warn("Font size {}px has different atlas dimensions ({}x{}) than existing ({}x{}). Using existing dimensions.", .{ pixel_size, atlas_width, atlas_height, existing_width, existing_height });
                // In a production system, you'd resize the atlas here
                // For now, we'll proceed - this might cause issues
            }
        }

        // Convert BakedFont to Font
        const font_mod = @import("font.zig");
        var glyphs = std.AutoHashMap(u32, font_mod.Glyph).init(self.allocator);
        errdefer glyphs.deinit();

        const atlas_width_f = @as(f32, @floatFromInt(atlas_width));
        const atlas_height_f = @as(f32, @floatFromInt(atlas_height));
        const pixel_size_f = @as(f32, @floatFromInt(pixel_size));

        for (baked_font.glyphs) |glyph_meta| {
            const padding = 1.0;
            const glyph = font_mod.Glyph{
                .unicode = glyph_meta.unicode,
                .atlas_x = glyph_meta.atlas_x - padding,
                .atlas_y = glyph_meta.atlas_y - padding,
                .atlas_width = glyph_meta.atlas_width + padding * 2.0,
                .atlas_height = glyph_meta.atlas_height + padding * 2.0,
                .plane_left = (glyph_meta.bearing_x - padding) / pixel_size_f,
                .plane_bottom = -(glyph_meta.atlas_height - glyph_meta.bearing_y + padding) / pixel_size_f,
                .plane_right = (glyph_meta.bearing_x + glyph_meta.atlas_width + padding) / pixel_size_f,
                .plane_top = (glyph_meta.bearing_y + padding) / pixel_size_f,
                .advance = glyph_meta.advance / pixel_size_f,
            };
            try glyphs.put(glyph_meta.unicode, glyph);
        }

        // Create Font object (without texture yet)
        const font = font_mod.Font{
            .allocator = self.allocator,
            .atlas_texture = undefined, // Will be set when array is recreated
            .glyphs = glyphs,
            .atlas_width = atlas_width_f,
            .atlas_height = atlas_height_f,
            .line_height = baked_font.line_height / pixel_size_f,
            .ascent = baked_font.ascent / pixel_size_f,
            .descent = baked_font.descent / pixel_size_f,
            .px_range = 0.0,
        };

        try self.fonts.put(pixel_size, font);
        try self.loaded_sizes.append(self.allocator, pixel_size);

        // Now recreate the texture array with all loaded sizes
        try self.recreateTextureArray(atlas_width, atlas_height);

        std.log.info("Loaded {}px font, total sizes cached: {}", .{ pixel_size, self.loaded_sizes.items.len });
    }

    /// Recreate the texture array with all currently loaded font sizes
    fn recreateTextureArray(self: *TextRenderer, atlas_width: u32, atlas_height: u32) !void {
        // Destroy old array texture if it exists
        if (self.array_texture) |old_tex| {
            // Wait for GPU to finish using it
            _ = c.vkDeviceWaitIdle(self.device);
            old_tex.deinit(self.device);
        }

        // Load all font sizes again to get fresh pixel data
        const font_cache_mod = @import("font_cache.zig");
        var font_cache = try font_cache_mod.FontCache.init(self.allocator, .{});
        defer font_cache.deinit();

        // Collect atlas layers for all loaded sizes
        var atlas_layers = try self.allocator.alloc([]u8, self.loaded_sizes.items.len);
        defer {
            for (atlas_layers) |layer| self.allocator.free(layer);
            self.allocator.free(atlas_layers);
        }

        // Clear old layer mapping
        self.font_layers.clearRetainingCapacity();

        for (self.loaded_sizes.items, 0..) |size, i| {
            const baked = try font_cache.loadFontFreeType(self.font_path, size, null);
            atlas_layers[i] = try self.allocator.dupe(u8, baked.atlas_pixels);

            self.allocator.free(baked.glyphs);
            self.allocator.free(baked.atlas_pixels);

            try self.font_layers.put(size, @intCast(i));
        }

        // Create new array texture
        const texture_mod = @import("../vulkan/texture.zig");
        const array_texture = try texture_mod.createArrayFromLayers(
            self.device,
            self.physical_device,
            self.command_pool,
            self.queue,
            atlas_layers,
            atlas_width,
            atlas_height,
            c.VK_FORMAT_R8_UNORM,
        );

        self.array_texture = array_texture;

        // Update all Font objects to reference the new array texture
        var font_iter = self.fonts.valueIterator();
        while (font_iter.next()) |font| {
            font.atlas_texture = array_texture;
        }

        // Update descriptor set with new array texture
        const image_info = c.VkDescriptorImageInfo{
            .imageLayout = c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
            .imageView = array_texture.view,
            .sampler = array_texture.sampler,
        };

        const descriptor_write = c.VkWriteDescriptorSet{
            .sType = c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
            .dstSet = self.descriptor_set,
            .dstBinding = 0,
            .dstArrayElement = 0,
            .descriptorType = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
            .descriptorCount = 1,
            .pImageInfo = &image_info,
            .pBufferInfo = null,
            .pTexelBufferView = null,
            .pNext = null,
        };

        c.vkUpdateDescriptorSets(self.device, 1, &descriptor_write, 0, null);
    }

    /// Get font metrics (ascent, descent, line_height) at a specific pixel size
    pub fn getFontMetrics(self: *TextRenderer, pixel_size: u32) !struct { ascent: f32, descent: f32, line_height: f32 } {
        // Load on-demand if not cached
        if (!self.fonts.contains(pixel_size)) {
            try self.loadFontSize(pixel_size);
        }

        const font = self.fonts.get(pixel_size).?;
        const pixel_size_f = @as(f32, @floatFromInt(pixel_size));

        return .{
            .ascent = font.ascent * pixel_size_f,
            .descent = font.descent * pixel_size_f,
            .line_height = font.line_height * pixel_size_f,
        };
    }

    /// Load font on-demand (legacy compatibility function)
    pub fn getOrLoadFont(self: *TextRenderer, pixel_size: u32) !*const Font {
        if (!self.fonts.contains(pixel_size)) {
            try self.loadFontSize(pixel_size);
        }
        return self.fonts.getPtr(pixel_size).?;
    }

    pub fn deinit(self: *TextRenderer) void {
        // Wait for GPU to finish
        _ = c.vkDeviceWaitIdle(self.device);

        // Cleanup all fonts (but NOT their textures - they share the array texture)
        var font_iter = self.fonts.valueIterator();
        while (font_iter.next()) |font| {
            font.glyphs.deinit(); // Only free the glyphs HashMap
        }
        self.fonts.deinit();
        self.font_layers.deinit();
        self.loaded_sizes.deinit(self.allocator);

        // Cleanup the shared array texture
        if (self.array_texture) |tex| {
            tex.deinit(self.device);
        }

        self.allocator.free(self.font_path);

        if (self.vertex_buffer) |*vb| vb.deinit(self.device);
        if (self.index_buffer) |*ib| ib.deinit(self.device);

        self.batch_vertices.deinit(self.allocator);
        self.batch_indices.deinit(self.allocator);

        c.vkDestroyDescriptorPool(self.device, self.descriptor_pool, null);
        c.vkDestroyPipeline(self.device, self.pipeline, null);
        c.vkDestroyPipelineLayout(self.device, self.pipeline_layout, null);
        c.vkDestroyDescriptorSetLayout(self.device, self.descriptor_set_layout, null);
    }

    /// Begin a new frame - clears the batch
    pub fn beginFrame(self: *TextRenderer) void {
        self.batch_vertices.clearRetainingCapacity();
        self.batch_indices.clearRetainingCapacity();
    }

    /// Flush all batched text to the GPU
    pub fn flush(
        self: *TextRenderer,
        command_buffer: c.VkCommandBuffer,
        screen_width: u32,
        screen_height: u32,
    ) !void {
        if (self.batch_vertices.items.len == 0) return;

        // Use the pre-created descriptor set for the texture array
        // No need to allocate or update - it's already set up in init()

        // Ensure buffers are large enough
        const vertex_count = self.batch_vertices.items.len;
        if (self.vertex_buffer == null or self.max_chars * 4 < vertex_count) {
            if (self.vertex_buffer) |*vb| vb.deinit(self.device);
            if (self.index_buffer) |*ib| ib.deinit(self.device);

            const new_max = @max(self.max_chars, (vertex_count / 4) * 2);
            const vertex_size = new_max * 4 * @sizeOf(TextVertex);
            const index_size = new_max * 6 * @sizeOf(u16);

            self.vertex_buffer = try Buffer.init(
                self.device,
                self.physical_device,
                vertex_size,
                c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
                c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
            );

            self.index_buffer = try Buffer.init(
                self.device,
                self.physical_device,
                index_size,
                c.VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
                c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
            );

            self.max_chars = new_max;
        }

        // Upload all batched data
        const vertex_data = std.mem.sliceAsBytes(self.batch_vertices.items);
        const index_data = std.mem.sliceAsBytes(self.batch_indices.items);

        try self.vertex_buffer.?.upload(self.device, vertex_data);
        try self.index_buffer.?.upload(self.device, index_data);

        // Setup push constants (vertices are pre-transformed)
        const push_constants = TextPushConstants{
            .screen_size = .{ @floatFromInt(screen_width), @floatFromInt(screen_height) },
            .position = .{ 0, 0 },
            .scale = 1.0,
            .padding = .{ 0.0, 0.0, 0.0 },
            .color = .{ 1.0, 1.0, 1.0, 1.0 },
            .px_range = 0.0, // FreeType fonts don't use distance fields
            .padding2 = .{ 0.0, 0.0, 0.0 },
        };

        // Bind pipeline and draw everything in one call
        c.vkCmdBindPipeline(command_buffer, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.pipeline);

        const viewport = c.VkViewport{
            .x = 0.0,
            .y = 0.0,
            .width = @floatFromInt(screen_width),
            .height = @floatFromInt(screen_height),
            .minDepth = 0.0,
            .maxDepth = 1.0,
        };
        c.vkCmdSetViewport(command_buffer, 0, 1, &viewport);

        const scissor = c.VkRect2D{
            .offset = c.VkOffset2D{ .x = 0, .y = 0 },
            .extent = c.VkExtent2D{ .width = screen_width, .height = screen_height },
        };
        c.vkCmdSetScissor(command_buffer, 0, 1, &scissor);

        c.vkCmdPushConstants(
            command_buffer,
            self.pipeline_layout,
            c.VK_SHADER_STAGE_VERTEX_BIT | c.VK_SHADER_STAGE_FRAGMENT_BIT,
            0,
            @sizeOf(TextPushConstants),
            &push_constants,
        );

        c.vkCmdBindDescriptorSets(
            command_buffer,
            c.VK_PIPELINE_BIND_POINT_GRAPHICS,
            self.pipeline_layout,
            0,
            1,
            &self.descriptor_set,
            0,
            null,
        );

        const offsets = [_]c.VkDeviceSize{0};
        const vertex_buffers = [_]c.VkBuffer{self.vertex_buffer.?.buffer};
        c.vkCmdBindVertexBuffers(command_buffer, 0, 1, &vertex_buffers, &offsets);
        c.vkCmdBindIndexBuffer(command_buffer, self.index_buffer.?.buffer, 0, c.VK_INDEX_TYPE_UINT16);

        c.vkCmdDrawIndexed(command_buffer, @intCast(self.batch_indices.items.len), 1, 0, 0, 0);

        // Rebind UI pipeline if set (so subsequent UI drawing works)
        if (self.ui_pipeline) |ui_pipeline| {
            c.vkCmdBindPipeline(command_buffer, c.VK_PIPELINE_BIND_POINT_GRAPHICS, ui_pipeline);
        }
    }

    /// Draw text at screen position (adds to batch, doesn't draw immediately)
    /// The `scale` parameter is the font size in pixels (including DPI scaling)
    pub fn drawText(
        self: *TextRenderer,
        command_buffer: c.VkCommandBuffer,
        text: []const u8,
        x: f32,
        y: f32,
        scale: f32,
        color: [4]f32,
        screen_width: u32,
        screen_height: u32,
    ) !void {
        _ = command_buffer; // Batching - actual draw happens in flush()
        _ = screen_width; // Not needed for batching
        _ = screen_height; // Not needed for batching

        if (text.len == 0) return;

        // Round to nearest integer pixel size for hinting
        const pixel_size = @as(u32, @intFromFloat(@round(scale)));

        // Load on-demand if not already cached
        if (!self.fonts.contains(pixel_size)) {
            try self.loadFontSize(pixel_size);
        }

        // Get the font and its layer index
        const font = self.fonts.get(pixel_size).?;
        const layer = self.font_layers.get(pixel_size).?;

        // Use the EXACT requested size (no snapping!) to preserve layout
        // Hinting is applied during atlas generation, not during rendering
        const actual_scale = scale;

        // Layout text and add to batch
        const base_vertex: u16 = @intCast(self.batch_vertices.items.len);

        var cursor_x: f32 = x;
        const cursor_y: f32 = y;

        var iter = std.unicode.Utf8View.initUnchecked(text).iterator();
        while (iter.nextCodepoint()) |codepoint| {
            const glyph = font.getGlyph(codepoint) orelse continue;

            // Calculate quad vertices using the actual loaded font size
            // Note: cursor_y is baseline, plane_top/bottom are relative to baseline
            // In top-left coordinate system (Y down), negate Y to flip orientation
            const x0 = cursor_x + glyph.plane_left * actual_scale;
            const y0 = cursor_y - glyph.plane_top * actual_scale; // Top of glyph (above baseline)
            const x1 = cursor_x + glyph.plane_right * actual_scale;
            const y1 = cursor_y - glyph.plane_bottom * actual_scale; // Bottom of glyph (below baseline)

            // Get UV coordinates
            const uvs = font.getGlyphUVs(glyph);

            // Add vertices (4 corners of quad)
            const vertex_index: u16 = @intCast(self.batch_vertices.items.len);

            // Use the pre-determined layer index for this font size
            try self.batch_vertices.append(self.allocator, .{ .position = .{ x0, y0 }, .tex_coord = .{ uvs[0], uvs[1] }, .color = color, .layer = layer });
            try self.batch_vertices.append(self.allocator, .{ .position = .{ x1, y0 }, .tex_coord = .{ uvs[2], uvs[1] }, .color = color, .layer = layer });
            try self.batch_vertices.append(self.allocator, .{ .position = .{ x1, y1 }, .tex_coord = .{ uvs[2], uvs[3] }, .color = color, .layer = layer });
            try self.batch_vertices.append(self.allocator, .{ .position = .{ x0, y1 }, .tex_coord = .{ uvs[0], uvs[3] }, .color = color, .layer = layer });

            // Add indices
            const idx_offset = vertex_index - base_vertex + base_vertex;
            try self.batch_indices.append(self.allocator, idx_offset + 0);
            try self.batch_indices.append(self.allocator, idx_offset + 1);
            try self.batch_indices.append(self.allocator, idx_offset + 2);
            try self.batch_indices.append(self.allocator, idx_offset + 2);
            try self.batch_indices.append(self.allocator, idx_offset + 3);
            try self.batch_indices.append(self.allocator, idx_offset + 0);

            // Advance cursor using the actual loaded font size
            cursor_x += glyph.advance * actual_scale;
        }
    }
};

fn createTextPipeline(
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    render_pass: c.VkRenderPass,
    pipeline_layout: c.VkPipelineLayout,
) !c.VkPipeline {
    // Load shaders
    const vert_code = @embedFile("../shaders/text_vert.spv");
    const frag_code = @embedFile("../shaders/text_frag.spv");

    const vert_aligned = try allocator.alignedAlloc(u8, @enumFromInt(2), vert_code.len);
    defer allocator.free(vert_aligned);
    @memcpy(vert_aligned, vert_code);

    const frag_aligned = try allocator.alignedAlloc(u8, @enumFromInt(2), frag_code.len);
    defer allocator.free(frag_aligned);
    @memcpy(frag_aligned, frag_code);

    const vert_module = try createShaderModule(device, vert_aligned);
    defer c.vkDestroyShaderModule(device, vert_module, null);

    const frag_module = try createShaderModule(device, frag_aligned);
    defer c.vkDestroyShaderModule(device, frag_module, null);

    // Shader stages
    const vert_stage = c.VkPipelineShaderStageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
        .stage = c.VK_SHADER_STAGE_VERTEX_BIT,
        .module = vert_module,
        .pName = "main",
        .flags = 0,
        .pNext = null,
        .pSpecializationInfo = null,
    };

    const frag_stage = c.VkPipelineShaderStageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
        .stage = c.VK_SHADER_STAGE_FRAGMENT_BIT,
        .module = frag_module,
        .pName = "main",
        .flags = 0,
        .pNext = null,
        .pSpecializationInfo = null,
    };

    const shader_stages = [_]c.VkPipelineShaderStageCreateInfo{ vert_stage, frag_stage };

    // Vertex input
    const binding_desc = c.VkVertexInputBindingDescription{
        .binding = 0,
        .stride = @sizeOf(TextVertex),
        .inputRate = c.VK_VERTEX_INPUT_RATE_VERTEX,
    };

    const attribute_descs = [_]c.VkVertexInputAttributeDescription{
        .{
            .binding = 0,
            .location = 0,
            .format = c.VK_FORMAT_R32G32_SFLOAT,
            .offset = @offsetOf(TextVertex, "position"),
        },
        .{
            .binding = 0,
            .location = 1,
            .format = c.VK_FORMAT_R32G32_SFLOAT,
            .offset = @offsetOf(TextVertex, "tex_coord"),
        },
        .{
            .binding = 0,
            .location = 2,
            .format = c.VK_FORMAT_R32G32B32A32_SFLOAT,
            .offset = @offsetOf(TextVertex, "color"),
        },
        .{
            .binding = 0,
            .location = 3,
            .format = c.VK_FORMAT_R32_UINT, // u32 layer index
            .offset = @offsetOf(TextVertex, "layer"),
        },
    };

    const vertex_input = c.VkPipelineVertexInputStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
        .vertexBindingDescriptionCount = 1,
        .pVertexBindingDescriptions = &binding_desc,
        .vertexAttributeDescriptionCount = 4, // position, tex_coord, color, layer
        .pVertexAttributeDescriptions = &attribute_descs,
        .flags = 0,
        .pNext = null,
    };

    // Input assembly
    const input_assembly = c.VkPipelineInputAssemblyStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology = c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
        .primitiveRestartEnable = c.VK_FALSE,
        .flags = 0,
        .pNext = null,
    };

    // Viewport and scissor (dynamic)
    const viewport_state = c.VkPipelineViewportStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
        .viewportCount = 1,
        .pViewports = null,
        .scissorCount = 1,
        .pScissors = null,
        .flags = 0,
        .pNext = null,
    };

    // Rasterization
    const rasterizer = c.VkPipelineRasterizationStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
        .depthClampEnable = c.VK_FALSE,
        .rasterizerDiscardEnable = c.VK_FALSE,
        .polygonMode = c.VK_POLYGON_MODE_FILL,
        .lineWidth = 1.0,
        .cullMode = 0, // No culling for text
        .frontFace = c.VK_FRONT_FACE_CLOCKWISE,
        .depthBiasEnable = c.VK_FALSE,
        .depthBiasConstantFactor = 0.0,
        .depthBiasClamp = 0.0,
        .depthBiasSlopeFactor = 0.0,
        .flags = 0,
        .pNext = null,
    };

    // Multisampling
    const multisampling = c.VkPipelineMultisampleStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
        .sampleShadingEnable = c.VK_FALSE,
        .rasterizationSamples = c.VK_SAMPLE_COUNT_1_BIT,
        .minSampleShading = 1.0,
        .pSampleMask = null,
        .alphaToCoverageEnable = c.VK_FALSE,
        .alphaToOneEnable = c.VK_FALSE,
        .flags = 0,
        .pNext = null,
    };

    // Color blending (enable alpha blending for text)
    const color_blend_attachment = c.VkPipelineColorBlendAttachmentState{
        .colorWriteMask = c.VK_COLOR_COMPONENT_R_BIT | c.VK_COLOR_COMPONENT_G_BIT |
            c.VK_COLOR_COMPONENT_B_BIT | c.VK_COLOR_COMPONENT_A_BIT,
        .blendEnable = c.VK_TRUE,
        .srcColorBlendFactor = c.VK_BLEND_FACTOR_SRC_ALPHA,
        .dstColorBlendFactor = c.VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
        .colorBlendOp = c.VK_BLEND_OP_ADD,
        .srcAlphaBlendFactor = c.VK_BLEND_FACTOR_ONE,
        .dstAlphaBlendFactor = c.VK_BLEND_FACTOR_ZERO,
        .alphaBlendOp = c.VK_BLEND_OP_ADD,
    };

    const color_blending = c.VkPipelineColorBlendStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
        .logicOpEnable = c.VK_FALSE,
        .logicOp = c.VK_LOGIC_OP_COPY,
        .attachmentCount = 1,
        .pAttachments = &color_blend_attachment,
        .blendConstants = [_]f32{ 0.0, 0.0, 0.0, 0.0 },
        .flags = 0,
        .pNext = null,
    };

    // Dynamic state
    const dynamic_states = [_]c.VkDynamicState{
        c.VK_DYNAMIC_STATE_VIEWPORT,
        c.VK_DYNAMIC_STATE_SCISSOR,
    };

    const dynamic_state = c.VkPipelineDynamicStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
        .dynamicStateCount = 2,
        .pDynamicStates = &dynamic_states,
        .flags = 0,
        .pNext = null,
    };

    // Depth stencil (no depth testing for text)
    const depth_stencil = c.VkPipelineDepthStencilStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
        .depthTestEnable = c.VK_FALSE,
        .depthWriteEnable = c.VK_FALSE,
        .depthCompareOp = c.VK_COMPARE_OP_ALWAYS,
        .depthBoundsTestEnable = c.VK_FALSE,
        .stencilTestEnable = c.VK_FALSE,
        .front = std.mem.zeroes(c.VkStencilOpState),
        .back = std.mem.zeroes(c.VkStencilOpState),
        .minDepthBounds = 0.0,
        .maxDepthBounds = 1.0,
        .flags = 0,
        .pNext = null,
    };

    // Create pipeline
    const pipeline_info = c.VkGraphicsPipelineCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .stageCount = 2,
        .pStages = &shader_stages,
        .pVertexInputState = &vertex_input,
        .pInputAssemblyState = &input_assembly,
        .pViewportState = &viewport_state,
        .pRasterizationState = &rasterizer,
        .pMultisampleState = &multisampling,
        .pDepthStencilState = &depth_stencil,
        .pColorBlendState = &color_blending,
        .pDynamicState = &dynamic_state,
        .layout = pipeline_layout,
        .renderPass = render_pass,
        .subpass = 0,
        .basePipelineHandle = null,
        .basePipelineIndex = -1,
        .flags = 0,
        .pNext = null,
        .pTessellationState = null,
    };

    var pipeline: c.VkPipeline = undefined;
    const result = c.vkCreateGraphicsPipelines(device, null, 1, &pipeline_info, null, &pipeline);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create text pipeline. Error code: {}", .{result});
        return error.PipelineCreationFailed;
    }

    return pipeline;
}

fn createShaderModule(device: c.VkDevice, code: []const u8) !c.VkShaderModule {
    const create_info = c.VkShaderModuleCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
        .codeSize = code.len,
        .pCode = @ptrCast(@alignCast(code.ptr)),
        .flags = 0,
        .pNext = null,
    };

    var shader_module: c.VkShaderModule = undefined;
    const result = c.vkCreateShaderModule(device, &create_info, null, &shader_module);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create shader module. Error code: {}", .{result});
        return error.ShaderModuleCreationFailed;
    }

    return shader_module;
}
