const std = @import("std");
const c = @import("../c.zig");
const freetype_baker = @import("freetype_baker.zig");
const Buffer = @import("../vulkan/buffer.zig").Buffer;
const Texture = @import("../vulkan/texture.zig").Texture;

/// Vertex format for rasterized text rendering
pub const TextVertex = extern struct {
    position: [2]f32,
    tex_coord: [2]f32,
    color: [4]f32,
};

/// Push constants for rasterized text rendering
pub const TextPushConstants = extern struct {
    screen_size: [2]f32,
    offset: [2]f32,
};

/// Rasterized text renderer (uses FreeType grayscale atlas)
pub const RasterizedTextRenderer = struct {
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,

    // Pipeline resources
    pipeline: c.VkPipeline,
    pipeline_layout: c.VkPipelineLayout,
    descriptor_set_layout: c.VkDescriptorSetLayout,
    descriptor_pool: c.VkDescriptorPool,
    descriptor_set: c.VkDescriptorSet,

    // Font atlas
    atlas_texture: Texture,
    baked_font: freetype_baker.BakedFont,

    // Batching support
    batch_vertices: std.ArrayList(TextVertex),
    batch_indices: std.ArrayList(u16),

    // Dynamic buffers
    vertex_buffer: ?Buffer,
    index_buffer: ?Buffer,
    max_chars: usize,

    pub fn init(
        allocator: std.mem.Allocator,
        device: c.VkDevice,
        physical_device: c.VkPhysicalDevice,
        command_pool: c.VkCommandPool,
        queue: c.VkQueue,
        render_pass: c.VkRenderPass,
        baked_font: freetype_baker.BakedFont,
    ) !RasterizedTextRenderer {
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

        // Create pipeline layout
        const push_constant_range = c.VkPushConstantRange{
            .stageFlags = c.VK_SHADER_STAGE_VERTEX_BIT,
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
        const pipeline = try createRasterPipeline(allocator, device, render_pass, pipeline_layout);
        errdefer c.vkDestroyPipeline(device, pipeline, null);

        // Create descriptor pool
        const pool_size = c.VkDescriptorPoolSize{
            .type = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
            .descriptorCount = 1,
        };

        const pool_info = c.VkDescriptorPoolCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
            .poolSizeCount = 1,
            .pPoolSizes = &pool_size,
            .maxSets = 1,
            .flags = 0,
            .pNext = null,
        };

        var descriptor_pool: c.VkDescriptorPool = undefined;
        result = c.vkCreateDescriptorPool(device, &pool_info, null, &descriptor_pool);
        if (result != c.VK_SUCCESS) return error.DescriptorPoolCreationFailed;
        errdefer c.vkDestroyDescriptorPool(device, descriptor_pool, null);

        // Allocate descriptor set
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

        // Upload atlas texture (grayscale, R8_UNORM)
        const atlas_texture = try uploadGrayscaleAtlas(
            allocator,
            device,
            physical_device,
            command_pool,
            queue,
            baked_font.atlas_pixels,
            baked_font.atlas_width,
            baked_font.atlas_height,
        );
        errdefer atlas_texture.deinit(device);

        // Update descriptor set with atlas texture
        const image_info = c.VkDescriptorImageInfo{
            .imageLayout = c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
            .imageView = atlas_texture.image_view,
            .sampler = atlas_texture.sampler,
        };

        const write_descriptor = c.VkWriteDescriptorSet{
            .sType = c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
            .dstSet = descriptor_set,
            .dstBinding = 0,
            .dstArrayElement = 0,
            .descriptorType = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
            .descriptorCount = 1,
            .pImageInfo = &image_info,
            .pBufferInfo = null,
            .pTexelBufferView = null,
            .pNext = null,
        };

        c.vkUpdateDescriptorSets(device, 1, &write_descriptor, 0, null);

        return RasterizedTextRenderer{
            .allocator = allocator,
            .device = device,
            .physical_device = physical_device,
            .command_pool = command_pool,
            .queue = queue,
            .pipeline = pipeline,
            .pipeline_layout = pipeline_layout,
            .descriptor_set_layout = descriptor_set_layout,
            .descriptor_pool = descriptor_pool,
            .descriptor_set = descriptor_set,
            .atlas_texture = atlas_texture,
            .baked_font = baked_font,
            .batch_vertices = std.ArrayList(TextVertex){},
            .batch_indices = std.ArrayList(u16){},
            .vertex_buffer = null,
            .index_buffer = null,
            .max_chars = 1024,
        };
    }

    pub fn deinit(self: *RasterizedTextRenderer) void {
        if (self.vertex_buffer) |*vb| vb.deinit(self.device);
        if (self.index_buffer) |*ib| ib.deinit(self.device);
        self.batch_vertices.deinit(self.allocator);
        self.batch_indices.deinit(self.allocator);
        self.atlas_texture.deinit(self.device);
        self.baked_font.deinit(self.allocator);
        c.vkDestroyDescriptorPool(self.device, self.descriptor_pool, null);
        c.vkDestroyPipeline(self.device, self.pipeline, null);
        c.vkDestroyPipelineLayout(self.device, self.pipeline_layout, null);
        c.vkDestroyDescriptorSetLayout(self.device, self.descriptor_set_layout, null);
    }

    /// Draw text to batch
    pub fn drawText(
        self: *RasterizedTextRenderer,
        command_buffer: c.VkCommandBuffer,
        text: []const u8,
        x: f32,
        y: f32,
        font_size: f32,
        color: [4]f32,
        screen_width: u32,
        screen_height: u32,
    ) !void {
        _ = command_buffer;
        _ = screen_width;
        _ = screen_height;

        var cursor_x = x;
        const scale = font_size / @as(f32, @floatFromInt(self.baked_font.units_per_em));

        for (text) |char| {
            const glyph = self.baked_font.findGlyph(@intCast(char)) orelse continue;

            // Calculate glyph position
            const glyph_x = cursor_x + glyph.bearing_x * scale;
            const glyph_y = y - glyph.bearing_y * scale;
            const glyph_w = glyph.atlas_width * scale;
            const glyph_h = glyph.atlas_height * scale;

            // Calculate UV coordinates
            const u0 = glyph.atlas_x / @as(f32, @floatFromInt(self.baked_font.atlas_width));
            const v0 = glyph.atlas_y / @as(f32, @floatFromInt(self.baked_font.atlas_height));
            const u1 = (glyph.atlas_x + glyph.atlas_width) / @as(f32, @floatFromInt(self.baked_font.atlas_width));
            const v1 = (glyph.atlas_y + glyph.atlas_height) / @as(f32, @floatFromInt(self.baked_font.atlas_height));

            // Add quad vertices
            const base_index: u16 = @intCast(self.batch_vertices.items.len);

            try self.batch_vertices.append(self.allocator, .{ .position = .{ glyph_x, glyph_y }, .tex_coord = .{ u0, v0 }, .color = color });
            try self.batch_vertices.append(self.allocator, .{ .position = .{ glyph_x + glyph_w, glyph_y }, .tex_coord = .{ u1, v0 }, .color = color });
            try self.batch_vertices.append(self.allocator, .{ .position = .{ glyph_x + glyph_w, glyph_y + glyph_h }, .tex_coord = .{ u1, v1 }, .color = color });
            try self.batch_vertices.append(self.allocator, .{ .position = .{ glyph_x, glyph_y + glyph_h }, .tex_coord = .{ u0, v1 }, .color = color });

            // Add quad indices
            try self.batch_indices.append(self.allocator, base_index + 0);
            try self.batch_indices.append(self.allocator, base_index + 1);
            try self.batch_indices.append(self.allocator, base_index + 2);
            try self.batch_indices.append(self.allocator, base_index + 0);
            try self.batch_indices.append(self.allocator, base_index + 2);
            try self.batch_indices.append(self.allocator, base_index + 3);

            // Advance cursor
            cursor_x += glyph.advance * scale;
        }
    }

    /// Flush batched text to GPU
    pub fn flush(self: *RasterizedTextRenderer, command_buffer: c.VkCommandBuffer) !void {
        if (self.batch_vertices.items.len == 0) return;

        // Ensure buffers are large enough
        const vertex_size = self.batch_vertices.items.len * @sizeOf(TextVertex);
        const index_size = self.batch_indices.items.len * @sizeOf(u16);

        if (self.vertex_buffer == null or self.vertex_buffer.?.size < vertex_size) {
            if (self.vertex_buffer) |*vb| vb.deinit(self.device);
            self.vertex_buffer = try Buffer.init(
                self.allocator,
                self.physical_device,
                self.device,
                vertex_size,
                c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
                c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
            );
        }

        if (self.index_buffer == null or self.index_buffer.?.size < index_size) {
            if (self.index_buffer) |*ib| ib.deinit(self.device);
            self.index_buffer = try Buffer.init(
                self.allocator,
                self.physical_device,
                self.device,
                index_size,
                c.VK_BUFFER_USAGE_INDEX_BUFFER_BIT,
                c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
            );
        }

        // Upload vertex data
        try self.vertex_buffer.?.upload(self.device, std.mem.sliceAsBytes(self.batch_vertices.items));
        try self.index_buffer.?.upload(self.device, std.mem.sliceAsBytes(self.batch_indices.items));

        // Bind pipeline and descriptor sets
        c.vkCmdBindPipeline(command_buffer, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.pipeline);
        c.vkCmdBindDescriptorSets(command_buffer, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.pipeline_layout, 0, 1, &self.descriptor_set, 0, null);

        // Bind vertex and index buffers
        const vertex_buffers = [_]c.VkBuffer{self.vertex_buffer.?.buffer};
        const offsets = [_]c.VkDeviceSize{0};
        c.vkCmdBindVertexBuffers(command_buffer, 0, 1, &vertex_buffers, &offsets);
        c.vkCmdBindIndexBuffer(command_buffer, self.index_buffer.?.buffer, 0, c.VK_INDEX_TYPE_UINT16);

        // Push constants (empty offset for now)
        const push_constants = TextPushConstants{
            .screen_size = .{ 0, 0 }, // Will be set by caller
            .offset = .{ 0, 0 },
        };
        c.vkCmdPushConstants(command_buffer, self.pipeline_layout, c.VK_SHADER_STAGE_VERTEX_BIT, 0, @sizeOf(TextPushConstants), &push_constants);

        // Draw
        c.vkCmdDrawIndexed(command_buffer, @intCast(self.batch_indices.items.len), 1, 0, 0, 0);

        // Clear batch
        self.batch_vertices.clearRetainingCapacity();
        self.batch_indices.clearRetainingCapacity();
    }
};

/// Create rasterized text rendering pipeline
fn createRasterPipeline(
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    render_pass: c.VkRenderPass,
    pipeline_layout: c.VkPipelineLayout,
) !c.VkPipeline {
    // Load shaders
    const vert_code = @embedFile("shaders/text_raster_vert.spv");
    const frag_code = @embedFile("shaders/text_raster_frag.spv");

    const vert_module = try createShaderModule(device, vert_code);
    defer c.vkDestroyShaderModule(device, vert_module, null);

    const frag_module = try createShaderModule(device, frag_code);
    defer c.vkDestroyShaderModule(device, frag_module, null);

    const shader_stages = [_]c.VkPipelineShaderStageCreateInfo{
        .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
            .stage = c.VK_SHADER_STAGE_VERTEX_BIT,
            .module = vert_module,
            .pName = "main",
            .pSpecializationInfo = null,
            .flags = 0,
            .pNext = null,
        },
        .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
            .stage = c.VK_SHADER_STAGE_FRAGMENT_BIT,
            .module = frag_module,
            .pName = "main",
            .pSpecializationInfo = null,
            .flags = 0,
            .pNext = null,
        },
    };

    // Vertex input
    const binding_desc = c.VkVertexInputBindingDescription{
        .binding = 0,
        .stride = @sizeOf(TextVertex),
        .inputRate = c.VK_VERTEX_INPUT_RATE_VERTEX,
    };

    const attribute_descs = [_]c.VkVertexInputAttributeDescription{
        .{ .binding = 0, .location = 0, .format = c.VK_FORMAT_R32G32_SFLOAT, .offset = @offsetOf(TextVertex, "position") },
        .{ .binding = 0, .location = 1, .format = c.VK_FORMAT_R32G32_SFLOAT, .offset = @offsetOf(TextVertex, "tex_coord") },
        .{ .binding = 0, .location = 2, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(TextVertex, "color") },
    };

    const vertex_input_info = c.VkPipelineVertexInputStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
        .vertexBindingDescriptionCount = 1,
        .pVertexBindingDescriptions = &binding_desc,
        .vertexAttributeDescriptionCount = attribute_descs.len,
        .pVertexAttributeDescriptions = &attribute_descs,
        .flags = 0,
        .pNext = null,
    };

    const input_assembly = c.VkPipelineInputAssemblyStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology = c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
        .primitiveRestartEnable = c.VK_FALSE,
        .flags = 0,
        .pNext = null,
    };

    const viewport_state = c.VkPipelineViewportStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
        .viewportCount = 1,
        .scissorCount = 1,
        .pViewports = null,
        .pScissors = null,
        .flags = 0,
        .pNext = null,
    };

    const rasterizer = c.VkPipelineRasterizationStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
        .depthClampEnable = c.VK_FALSE,
        .rasterizerDiscardEnable = c.VK_FALSE,
        .polygonMode = c.VK_POLYGON_MODE_FILL,
        .lineWidth = 1.0,
        .cullMode = c.VK_CULL_MODE_NONE,
        .frontFace = c.VK_FRONT_FACE_COUNTER_CLOCKWISE,
        .depthBiasEnable = c.VK_FALSE,
        .depthBiasConstantFactor = 0.0,
        .depthBiasClamp = 0.0,
        .depthBiasSlopeFactor = 0.0,
        .flags = 0,
        .pNext = null,
    };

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

    const color_blend_attachment = c.VkPipelineColorBlendAttachmentState{
        .colorWriteMask = c.VK_COLOR_COMPONENT_R_BIT | c.VK_COLOR_COMPONENT_G_BIT | c.VK_COLOR_COMPONENT_B_BIT | c.VK_COLOR_COMPONENT_A_BIT,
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

    const dynamic_states = [_]c.VkDynamicState{ c.VK_DYNAMIC_STATE_VIEWPORT, c.VK_DYNAMIC_STATE_SCISSOR };
    const dynamic_state = c.VkPipelineDynamicStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
        .dynamicStateCount = dynamic_states.len,
        .pDynamicStates = &dynamic_states,
        .flags = 0,
        .pNext = null,
    };

    const pipeline_info = c.VkGraphicsPipelineCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .stageCount = 2,
        .pStages = &shader_stages,
        .pVertexInputState = &vertex_input_info,
        .pInputAssemblyState = &input_assembly,
        .pViewportState = &viewport_state,
        .pRasterizationState = &rasterizer,
        .pMultisampleState = &multisampling,
        .pDepthStencilState = null,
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
        std.log.err("Failed to create raster text pipeline: {}", .{result});
        return error.PipelineCreationFailed;
    }

    _ = allocator;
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
    if (result != c.VK_SUCCESS) return error.ShaderModuleCreationFailed;

    return shader_module;
}

/// Upload grayscale atlas to GPU (R8_UNORM format)
fn uploadGrayscaleAtlas(
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    command_pool: c.VkCommandPool,
    queue: c.VkQueue,
    pixels: []const u8,
    width: u32,
    height: u32,
) !Texture {
    _ = allocator;
    const texture_mod = @import("../vulkan/texture.zig");
    return texture_mod.createFromPixels(
        device,
        physical_device,
        command_pool,
        queue,
        pixels,
        width,
        height,
        c.VK_FORMAT_R8_UNORM, // Grayscale format
    );
}

