const std = @import("std");
const c = @import("../c.zig");

pub const Vertex = extern struct {
    position: [3]f32,
    color: [3]f32,
};

pub const Pipeline = struct {
    render_pass: c.VkRenderPass,
    descriptor_set_layout: c.VkDescriptorSetLayout,
    pipeline_layout: c.VkPipelineLayout,
    graphics_pipeline: c.VkPipeline,
    framebuffers: []c.VkFramebuffer,
    depth_image: c.VkImage,
    depth_image_memory: c.VkDeviceMemory,
    depth_image_view: c.VkImageView,
    allocator: std.mem.Allocator,

    pub fn init(
        allocator: std.mem.Allocator,
        device: c.VkDevice,
        physical_device: c.VkPhysicalDevice,
        swapchain_extent: c.VkExtent2D,
        swapchain_format: c.VkFormat,
        swapchain_image_views: []c.VkImageView,
    ) !Pipeline {
        // Create depth resources
        const depth_format = c.VK_FORMAT_D32_SFLOAT;
        const depth_image_result = try createDepthImage(device, physical_device, swapchain_extent, depth_format);
        errdefer {
            c.vkDestroyImageView(device, depth_image_result.image_view, null);
            c.vkDestroyImage(device, depth_image_result.image, null);
            c.vkFreeMemory(device, depth_image_result.memory, null);
        }

        // Create render pass (with depth attachment)
        const render_pass = try createRenderPass(device, swapchain_format, depth_format);
        errdefer c.vkDestroyRenderPass(device, render_pass, null);

        // Load shaders (embedded at compile time, need to copy to aligned buffer)
        const vert_embedded = @embedFile("../shaders/vert.spv");
        const vert_shader_code = try allocator.alignedAlloc(u8, @enumFromInt(2), vert_embedded.len); // 2^2 = 4 bytes
        defer allocator.free(vert_shader_code);
        @memcpy(vert_shader_code, vert_embedded);

        const frag_embedded = @embedFile("../shaders/frag.spv");
        const frag_shader_code = try allocator.alignedAlloc(u8, @enumFromInt(2), frag_embedded.len); // 2^2 = 4 bytes
        defer allocator.free(frag_shader_code);
        @memcpy(frag_shader_code, frag_embedded);

        const vert_shader_module = try createShaderModule(device, vert_shader_code);
        defer c.vkDestroyShaderModule(device, vert_shader_module, null);

        const frag_shader_module = try createShaderModule(device, frag_shader_code);
        defer c.vkDestroyShaderModule(device, frag_shader_module, null);

        // Create descriptor set layout
        const descriptor_set_layout = try createDescriptorSetLayout(device);
        errdefer c.vkDestroyDescriptorSetLayout(device, descriptor_set_layout, null);

        // Create pipeline
        const pipeline_layout = try createPipelineLayout(device, descriptor_set_layout);
        errdefer c.vkDestroyPipelineLayout(device, pipeline_layout, null);

        const graphics_pipeline = try createGraphicsPipeline(
            device,
            render_pass,
            pipeline_layout,
            swapchain_extent,
            vert_shader_module,
            frag_shader_module,
        );
        errdefer c.vkDestroyPipeline(device, graphics_pipeline, null);

        // Create framebuffers (with depth attachment)
        const framebuffers = try createFramebuffers(
            allocator,
            device,
            render_pass,
            swapchain_extent,
            swapchain_image_views,
            depth_image_result.image_view,
        );

        std.log.info("Graphics pipeline created successfully with depth buffer", .{});

        return Pipeline{
            .render_pass = render_pass,
            .descriptor_set_layout = descriptor_set_layout,
            .pipeline_layout = pipeline_layout,
            .depth_image = depth_image_result.image,
            .depth_image_memory = depth_image_result.memory,
            .depth_image_view = depth_image_result.image_view,
            .graphics_pipeline = graphics_pipeline,
            .framebuffers = framebuffers,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: Pipeline, device: c.VkDevice) void {
        for (self.framebuffers) |framebuffer| {
            c.vkDestroyFramebuffer(device, framebuffer, null);
        }
        self.allocator.free(self.framebuffers);
        c.vkDestroyImageView(device, self.depth_image_view, null);
        c.vkDestroyImage(device, self.depth_image, null);
        c.vkFreeMemory(device, self.depth_image_memory, null);
        c.vkDestroyPipeline(device, self.graphics_pipeline, null);
        c.vkDestroyPipelineLayout(device, self.pipeline_layout, null);
        c.vkDestroyDescriptorSetLayout(device, self.descriptor_set_layout, null);
        c.vkDestroyRenderPass(device, self.render_pass, null);
    }

    /// Recreate framebuffers and depth buffer for new swapchain
    pub fn recreateFramebuffers(
        self: *Pipeline,
        device: c.VkDevice,
        physical_device: c.VkPhysicalDevice,
        swapchain_extent: c.VkExtent2D,
        swapchain_image_views: []c.VkImageView,
    ) !void {
        // Clean up old framebuffers
        for (self.framebuffers) |framebuffer| {
            c.vkDestroyFramebuffer(device, framebuffer, null);
        }
        self.allocator.free(self.framebuffers);

        // Clean up old depth buffer
        c.vkDestroyImageView(device, self.depth_image_view, null);
        c.vkDestroyImage(device, self.depth_image, null);
        c.vkFreeMemory(device, self.depth_image_memory, null);

        // Create new depth buffer with new size
        const depth_format = c.VK_FORMAT_D32_SFLOAT;
        const depth_result = try createDepthImage(device, physical_device, swapchain_extent, depth_format);
        self.depth_image = depth_result.image;
        self.depth_image_memory = depth_result.memory;
        self.depth_image_view = depth_result.image_view;

        // Create new framebuffers (with new depth attachment)
        self.framebuffers = try createFramebuffers(
            self.allocator,
            device,
            self.render_pass,
            swapchain_extent,
            swapchain_image_views,
            self.depth_image_view,
        );

        std.log.info("Recreated framebuffers and depth buffer for resize", .{});
    }
};

fn loadShaderFile(allocator: std.mem.Allocator, path: []const u8) ![]align(4) const u8 {
    const file = try std.fs.cwd().openFile(path, .{});
    defer file.close();

    const file_size = (try file.stat()).size;

    // Allocate aligned memory for SPIR-V (needs 4-byte alignment)
    const buffer = try allocator.alignedAlloc(u8, @as(std.mem.Alignment, @enumFromInt(2)), file_size); // 2^2 = 4 bytes
    errdefer allocator.free(buffer);

    _ = try file.readAll(buffer);

    return buffer;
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

fn createRenderPass(device: c.VkDevice, swapchain_format: c.VkFormat, depth_format: c.VkFormat) !c.VkRenderPass {
    const color_attachment = c.VkAttachmentDescription{
        .format = swapchain_format,
        .samples = c.VK_SAMPLE_COUNT_1_BIT,
        .loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR,
        .storeOp = c.VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp = c.VK_ATTACHMENT_LOAD_OP_DONT_CARE,
        .stencilStoreOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
        .finalLayout = c.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
        .flags = 0,
    };

    const depth_attachment = c.VkAttachmentDescription{
        .format = depth_format,
        .samples = c.VK_SAMPLE_COUNT_1_BIT,
        .loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR,
        .storeOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .stencilLoadOp = c.VK_ATTACHMENT_LOAD_OP_DONT_CARE,
        .stencilStoreOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
        .finalLayout = c.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
        .flags = 0,
    };

    const attachments = [_]c.VkAttachmentDescription{ color_attachment, depth_attachment };

    const color_attachment_ref = c.VkAttachmentReference{
        .attachment = 0,
        .layout = c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
    };

    const depth_attachment_ref = c.VkAttachmentReference{
        .attachment = 1,
        .layout = c.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
    };

    const subpass = c.VkSubpassDescription{
        .pipelineBindPoint = c.VK_PIPELINE_BIND_POINT_GRAPHICS,
        .colorAttachmentCount = 1,
        .pColorAttachments = &color_attachment_ref,
        .pInputAttachments = null,
        .pResolveAttachments = null,
        .pDepthStencilAttachment = &depth_attachment_ref,
        .inputAttachmentCount = 0,
        .preserveAttachmentCount = 0,
        .pPreserveAttachments = null,
        .flags = 0,
    };

    const dependency = c.VkSubpassDependency{
        .srcSubpass = c.VK_SUBPASS_EXTERNAL,
        .dstSubpass = 0,
        .srcStageMask = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
        .dstStageMask = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
        .srcAccessMask = 0,
        .dstAccessMask = c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
        .dependencyFlags = 0,
    };

    const render_pass_info = c.VkRenderPassCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
        .attachmentCount = 2,
        .pAttachments = &attachments,
        .subpassCount = 1,
        .pSubpasses = &subpass,
        .dependencyCount = 1,
        .pDependencies = &dependency,
        .flags = 0,
        .pNext = null,
    };

    var render_pass: c.VkRenderPass = undefined;
    const result = c.vkCreateRenderPass(device, &render_pass_info, null, &render_pass);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create render pass. Error code: {}", .{result});
        return error.RenderPassCreationFailed;
    }

    return render_pass;
}

fn createDescriptorSetLayout(device: c.VkDevice) !c.VkDescriptorSetLayout {
    const ubo_layout_binding = c.VkDescriptorSetLayoutBinding{
        .binding = 0,
        .descriptorType = c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
        .descriptorCount = 1,
        .stageFlags = c.VK_SHADER_STAGE_VERTEX_BIT,
        .pImmutableSamplers = null,
    };

    const layout_info = c.VkDescriptorSetLayoutCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
        .bindingCount = 1,
        .pBindings = &ubo_layout_binding,
        .flags = 0,
        .pNext = null,
    };

    var descriptor_set_layout: c.VkDescriptorSetLayout = undefined;
    const result = c.vkCreateDescriptorSetLayout(device, &layout_info, null, &descriptor_set_layout);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create descriptor set layout. Error code: {}", .{result});
        return error.DescriptorSetLayoutCreationFailed;
    }

    return descriptor_set_layout;
}

fn createPipelineLayout(device: c.VkDevice, descriptor_set_layout: c.VkDescriptorSetLayout) !c.VkPipelineLayout {
    // Push constant range for model matrix (64 bytes = 16 floats)
    const push_constant_range = c.VkPushConstantRange{
        .stageFlags = c.VK_SHADER_STAGE_VERTEX_BIT,
        .offset = 0,
        .size = 64, // sizeof(mat4) = 16 * 4 bytes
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
    const result = c.vkCreatePipelineLayout(device, &pipeline_layout_info, null, &pipeline_layout);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create pipeline layout. Error code: {}", .{result});
        return error.PipelineLayoutCreationFailed;
    }

    return pipeline_layout;
}

fn createGraphicsPipeline(
    device: c.VkDevice,
    render_pass: c.VkRenderPass,
    pipeline_layout: c.VkPipelineLayout,
    swapchain_extent: c.VkExtent2D,
    vert_shader_module: c.VkShaderModule,
    frag_shader_module: c.VkShaderModule,
) !c.VkPipeline {
    _ = swapchain_extent; // Will be set dynamically in renderer
    const vert_shader_stage_info = c.VkPipelineShaderStageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
        .stage = c.VK_SHADER_STAGE_VERTEX_BIT,
        .module = vert_shader_module,
        .pName = "main",
        .pSpecializationInfo = null,
        .flags = 0,
        .pNext = null,
    };

    const frag_shader_stage_info = c.VkPipelineShaderStageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
        .stage = c.VK_SHADER_STAGE_FRAGMENT_BIT,
        .module = frag_shader_module,
        .pName = "main",
        .pSpecializationInfo = null,
        .flags = 0,
        .pNext = null,
    };

    const shader_stages = [_]c.VkPipelineShaderStageCreateInfo{
        vert_shader_stage_info,
        frag_shader_stage_info,
    };

    // Vertex input layout
    const binding_description = c.VkVertexInputBindingDescription{
        .binding = 0,
        .stride = @sizeOf(Vertex),
        .inputRate = c.VK_VERTEX_INPUT_RATE_VERTEX,
    };

    const attribute_descriptions = [_]c.VkVertexInputAttributeDescription{
        // Position attribute (3D)
        c.VkVertexInputAttributeDescription{
            .binding = 0,
            .location = 0,
            .format = c.VK_FORMAT_R32G32B32_SFLOAT,
            .offset = @offsetOf(Vertex, "position"),
        },
        // Color attribute
        c.VkVertexInputAttributeDescription{
            .binding = 0,
            .location = 1,
            .format = c.VK_FORMAT_R32G32B32_SFLOAT,
            .offset = @offsetOf(Vertex, "color"),
        },
    };

    const vertex_input_info = c.VkPipelineVertexInputStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
        .vertexBindingDescriptionCount = 1,
        .pVertexBindingDescriptions = &binding_description,
        .vertexAttributeDescriptionCount = attribute_descriptions.len,
        .pVertexAttributeDescriptions = &attribute_descriptions,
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
        .pViewports = null, // Will be set dynamically
        .scissorCount = 1,
        .pScissors = null, // Will be set dynamically
        .flags = 0,
        .pNext = null,
    };

    // Enable dynamic viewport and scissor
    const dynamic_states = [_]c.VkDynamicState{
        c.VK_DYNAMIC_STATE_VIEWPORT,
        c.VK_DYNAMIC_STATE_SCISSOR,
    };

    const dynamic_state = c.VkPipelineDynamicStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
        .dynamicStateCount = dynamic_states.len,
        .pDynamicStates = &dynamic_states,
        .flags = 0,
        .pNext = null,
    };

    const rasterizer = c.VkPipelineRasterizationStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
        .depthClampEnable = c.VK_FALSE,
        .rasterizerDiscardEnable = c.VK_FALSE,
        .polygonMode = c.VK_POLYGON_MODE_FILL,
        .lineWidth = 1.0,
        .cullMode = c.VK_CULL_MODE_BACK_BIT,
        .frontFace = 0, // VK_FRONT_FACE_COUNTER_CLOCKWISE for Vulkan Y-flip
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

    // Enable depth testing
    const depth_stencil = c.VkPipelineDepthStencilStateCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
        .depthTestEnable = c.VK_TRUE,
        .depthWriteEnable = c.VK_TRUE,
        .depthCompareOp = c.VK_COMPARE_OP_LESS,
        .depthBoundsTestEnable = c.VK_FALSE,
        .minDepthBounds = 0.0,
        .maxDepthBounds = 1.0,
        .stencilTestEnable = c.VK_FALSE,
        .front = std.mem.zeroes(c.VkStencilOpState),
        .back = std.mem.zeroes(c.VkStencilOpState),
        .flags = 0,
        .pNext = null,
    };

    const color_blend_attachment = c.VkPipelineColorBlendAttachmentState{
        .colorWriteMask = c.VK_COLOR_COMPONENT_R_BIT | c.VK_COLOR_COMPONENT_G_BIT |
            c.VK_COLOR_COMPONENT_B_BIT | c.VK_COLOR_COMPONENT_A_BIT,
        .blendEnable = c.VK_FALSE,
        .srcColorBlendFactor = c.VK_BLEND_FACTOR_ONE,
        .dstColorBlendFactor = c.VK_BLEND_FACTOR_ZERO,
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

    const pipeline_info = c.VkGraphicsPipelineCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .stageCount = 2,
        .pStages = &shader_stages,
        .pVertexInputState = &vertex_input_info,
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

    var graphics_pipeline: c.VkPipeline = undefined;
    const result = c.vkCreateGraphicsPipelines(device, null, 1, &pipeline_info, null, &graphics_pipeline);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create graphics pipeline. Error code: {}", .{result});
        return error.GraphicsPipelineCreationFailed;
    }

    return graphics_pipeline;
}

fn createFramebuffers(
    allocator: std.mem.Allocator,
    device: c.VkDevice,
    render_pass: c.VkRenderPass,
    swapchain_extent: c.VkExtent2D,
    image_views: []c.VkImageView,
    depth_image_view: c.VkImageView,
) ![]c.VkFramebuffer {
    const framebuffers = try allocator.alloc(c.VkFramebuffer, image_views.len);

    for (image_views, 0..) |image_view, i| {
        const attachments = [_]c.VkImageView{ image_view, depth_image_view };

        const framebuffer_info = c.VkFramebufferCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
            .renderPass = render_pass,
            .attachmentCount = 2,
            .pAttachments = &attachments,
            .width = swapchain_extent.width,
            .height = swapchain_extent.height,
            .layers = 1,
            .flags = 0,
            .pNext = null,
        };

        const result = c.vkCreateFramebuffer(device, &framebuffer_info, null, &framebuffers[i]);
        if (result != c.VK_SUCCESS) {
            // Clean up previously created framebuffers
            for (framebuffers[0..i]) |fb| {
                c.vkDestroyFramebuffer(device, fb, null);
            }
            allocator.free(framebuffers);
            return error.FramebufferCreationFailed;
        }
    }

    return framebuffers;
}

const DepthImageResult = struct {
    image: c.VkImage,
    memory: c.VkDeviceMemory,
    image_view: c.VkImageView,
};

fn createDepthImage(
    device: c.VkDevice,
    physical_device: c.VkPhysicalDevice,
    extent: c.VkExtent2D,
    format: c.VkFormat,
) !DepthImageResult {
    // Create depth image
    const image_info = c.VkImageCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .imageType = c.VK_IMAGE_TYPE_2D,
        .extent = .{
            .width = extent.width,
            .height = extent.height,
            .depth = 1,
        },
        .mipLevels = 1,
        .arrayLayers = 1,
        .format = format,
        .tiling = c.VK_IMAGE_TILING_OPTIMAL,
        .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
        .usage = c.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,
        .samples = c.VK_SAMPLE_COUNT_1_BIT,
        .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
        .flags = 0,
        .pNext = null,
        .queueFamilyIndexCount = 0,
        .pQueueFamilyIndices = null,
    };

    var image: c.VkImage = undefined;
    var result = c.vkCreateImage(device, &image_info, null, &image);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create depth image. Error: {}", .{result});
        return error.DepthImageCreationFailed;
    }
    errdefer c.vkDestroyImage(device, image, null);

    // Allocate memory for depth image
    var mem_requirements: c.VkMemoryRequirements = undefined;
    c.vkGetImageMemoryRequirements(device, image, &mem_requirements);

    const alloc_info = c.VkMemoryAllocateInfo{
        .sType = c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .allocationSize = mem_requirements.size,
        .memoryTypeIndex = try findMemoryType(
            physical_device,
            mem_requirements.memoryTypeBits,
            c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
        ),
        .pNext = null,
    };

    var image_memory: c.VkDeviceMemory = undefined;
    result = c.vkAllocateMemory(device, &alloc_info, null, &image_memory);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to allocate depth image memory. Error: {}", .{result});
        return error.DepthImageMemoryAllocationFailed;
    }
    errdefer c.vkFreeMemory(device, image_memory, null);

    result = c.vkBindImageMemory(device, image, image_memory, 0);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to bind depth image memory. Error: {}", .{result});
        return error.DepthImageMemoryBindFailed;
    }

    // Create image view
    const view_info = c.VkImageViewCreateInfo{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .image = image,
        .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
        .format = format,
        .subresourceRange = .{
            .aspectMask = c.VK_IMAGE_ASPECT_DEPTH_BIT,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = 1,
        },
        .components = .{
            .r = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .g = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .b = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .a = c.VK_COMPONENT_SWIZZLE_IDENTITY,
        },
        .flags = 0,
        .pNext = null,
    };

    var image_view: c.VkImageView = undefined;
    result = c.vkCreateImageView(device, &view_info, null, &image_view);
    if (result != c.VK_SUCCESS) {
        std.log.err("Failed to create depth image view. Error: {}", .{result});
        return error.DepthImageViewCreationFailed;
    }

    std.log.info("Depth buffer created successfully", .{});

    return DepthImageResult{
        .image = image,
        .memory = image_memory,
        .image_view = image_view,
    };
}

fn findMemoryType(
    physical_device: c.VkPhysicalDevice,
    type_filter: u32,
    properties: c.VkMemoryPropertyFlags,
) !u32 {
    var mem_properties: c.VkPhysicalDeviceMemoryProperties = undefined;
    c.vkGetPhysicalDeviceMemoryProperties(physical_device, &mem_properties);

    var i: u32 = 0;
    while (i < mem_properties.memoryTypeCount) : (i += 1) {
        const type_bit = @as(u32, 1) << @intCast(i);
        const has_type = (type_filter & type_bit) != 0;
        const has_properties = (mem_properties.memoryTypes[i].propertyFlags & properties) == properties;

        if (has_type and has_properties) {
            return i;
        }
    }

    return error.NoSuitableMemoryType;
}
