package vk

import api "../api"
import "core:log"
import vk "vendor:vulkan"

Ui_Pipeline :: struct {
	handle: vk.Pipeline,
	layout: vk.PipelineLayout,
}

Ui_Constants :: struct {
	ndc_scale: [2]f32,
}

VERTEX_SHADER   :: #load("../../out/vert_ui.spv", []u32)
FRAGMENT_SHADER :: #load("../../out/frag_ui.spv", []u32)

ui_pipeline_init :: proc(ctx: ^Context, pipeline: ^Ui_Pipeline) -> bool {
	constants := vk.PushConstantRange {
		stageFlags = {.VERTEX},
		offset     = 0,
		size       = size_of(Ui_Constants),
	}
	layout_info := vk.PipelineLayoutCreateInfo {
		sType                  = .PIPELINE_LAYOUT_CREATE_INFO,
		pushConstantRangeCount = 1,
		pPushConstantRanges    = &constants,
	}
	if vk.CreatePipelineLayout(ctx.device, &layout_info, nil, &pipeline.layout) != .SUCCESS {
		log.error("vulkan: ui pipeline layout create failed")
		return false
	}

	vertex_module: vk.ShaderModule
	vertex_info := vk.ShaderModuleCreateInfo {
		sType    = .SHADER_MODULE_CREATE_INFO,
		codeSize = len(VERTEX_SHADER) * size_of(u32),
		pCode    = raw_data(VERTEX_SHADER),
	}
	if vk.CreateShaderModule(ctx.device, &vertex_info, nil, &vertex_module) != .SUCCESS {
		log.error("vulkan: error created 2d vertex shader")
		return false
	}
	defer vk.DestroyShaderModule(ctx.device, vertex_module, nil)

	frag_module: vk.ShaderModule
	frag_info := vk.ShaderModuleCreateInfo {
		sType    = .SHADER_MODULE_CREATE_INFO,
		codeSize = len(FRAGMENT_SHADER) * size_of(u32),
		pCode    = raw_data(FRAGMENT_SHADER),
	}
	if vk.CreateShaderModule(ctx.device, &frag_info, nil, &frag_module) != .SUCCESS {
		log.error("vulkan: error created 2d fragment shader")
		return false
	}
	defer vk.DestroyShaderModule(ctx.device, frag_module, nil)
	shader_stages := [?]vk.PipelineShaderStageCreateInfo {
		{
			sType = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage = {.VERTEX},
			module = vertex_module,
			pName = "main",
		},
		{
			sType = .PIPELINE_SHADER_STAGE_CREATE_INFO,
			stage = {.FRAGMENT},
			module = frag_module,
			pName = "main",
		},
	}

	bindings := [?]vk.VertexInputBindingDescription {
		{binding = 0, stride = size_of(api.Instance_2D), inputRate = .INSTANCE},
	}
	attributes := [?]vk.VertexInputAttributeDescription {
		{
			location = 0,
			binding = 0,
			format = .R32G32_SFLOAT,
			offset = u32(offset_of(api.Instance_2D, p)),
		},
		{
			location = 1,
			binding = 0,
			format = .R32G32_SFLOAT,
			offset = u32(offset_of(api.Instance_2D, dims)),
		},
		{
			location = 2,
			binding = 0,
			format = .R8G8B8A8_UNORM,
			offset = u32(offset_of(api.Instance_2D, tint)),
		},
		{
			location = 3,
			binding = 0,
			format = .R32G32B32A32_SFLOAT,
			offset = u32(offset_of(api.Instance_2D, radius)),
		},
		{
			location = 4,
			binding = 0,
			format = .R32_SFLOAT,
			offset = u32(offset_of(api.Instance_2D, border_width)),
		},
		{
			location = 5,
			binding = 0,
			format = .R8G8B8A8_UNORM,
			offset = u32(offset_of(api.Instance_2D, border_color)),
		},
	}
	vertex_input := vk.PipelineVertexInputStateCreateInfo {
		sType                           = .PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
		vertexBindingDescriptionCount   = u32(len(bindings)),
		pVertexBindingDescriptions      = raw_data(&bindings),
		vertexAttributeDescriptionCount = u32(len(attributes)),
		pVertexAttributeDescriptions    = raw_data(&attributes),
	}

	input_assembly := vk.PipelineInputAssemblyStateCreateInfo {
		sType                  = .PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
		topology               = .TRIANGLE_STRIP,
		primitiveRestartEnable = false,
	}

	viewport := vk.PipelineViewportStateCreateInfo {
		sType         = .PIPELINE_VIEWPORT_STATE_CREATE_INFO,
		viewportCount = 1,
		scissorCount  = 1,
	}

	rasterization := vk.PipelineRasterizationStateCreateInfo {
		sType     = .PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
		lineWidth = 1,
	}

	multisample := vk.PipelineMultisampleStateCreateInfo {
		sType                = .PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
		rasterizationSamples = {._1},
		minSampleShading     = 1,
	}

	color_blend_attachment := vk.PipelineColorBlendAttachmentState {
		blendEnable         = true,
		srcColorBlendFactor = .SRC_ALPHA,
		dstColorBlendFactor = .ONE_MINUS_SRC_ALPHA,
		colorBlendOp        = .ADD,
		srcAlphaBlendFactor = .ONE,
		dstAlphaBlendFactor = .ZERO,
		alphaBlendOp        = .ADD,
		colorWriteMask      = {.R, .G, .B, .A},
	}

	color_blend := vk.PipelineColorBlendStateCreateInfo {
		sType           = .PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
		logicOpEnable   = false,
		logicOp         = .COPY,
		attachmentCount = 1,
		pAttachments    = &color_blend_attachment,
	}


	dynamic_states := [?]vk.DynamicState{.VIEWPORT, .SCISSOR}
	dynamic_state := vk.PipelineDynamicStateCreateInfo {
		sType             = .PIPELINE_DYNAMIC_STATE_CREATE_INFO,
		dynamicStateCount = u32(len(dynamic_states)),
		pDynamicStates    = raw_data(&dynamic_states),
	}

	rendering_info := vk.PipelineRenderingCreateInfo {
		sType                   = .PIPELINE_RENDERING_CREATE_INFO,
		colorAttachmentCount    = 1,
		pColorAttachmentFormats = &ctx.surface_format.format,
	}

	pipeline_info := vk.GraphicsPipelineCreateInfo {
		sType               = .GRAPHICS_PIPELINE_CREATE_INFO,
		pNext               = &rendering_info,
		stageCount          = u32(len(shader_stages)),
		pStages             = raw_data(&shader_stages),
		pVertexInputState   = &vertex_input,
		pInputAssemblyState = &input_assembly,
		pViewportState      = &viewport,
		pRasterizationState = &rasterization,
		pMultisampleState   = &multisample,
		pColorBlendState    = &color_blend,
		pDynamicState       = &dynamic_state,
		layout              = pipeline.layout,
		basePipelineIndex   = -1,
	}
	if vk.CreateGraphicsPipelines(ctx.device, 0, 1, &pipeline_info, nil, &pipeline.handle) !=
	   .SUCCESS {
		log.error("vulkan: error creating UI pipeline")
		return false
	}

	return true
}

ui_pipeline_deinit :: proc(ctx: ^Context, pipeline: ^Ui_Pipeline) {
	vk.DestroyPipelineLayout(ctx.device, pipeline.layout, nil)
	vk.DestroyPipeline(ctx.device, pipeline.handle, nil)
}

ui_pipeline_render :: proc(
	pipeline: ^Ui_Pipeline,
	cmd: vk.CommandBuffer,
	frame: ^api.Frame,
	instances: ^Buffer,
	view: vk.ImageView,
) {
	color_attachments := [?]vk.RenderingAttachmentInfo {
		{
			sType = .RENDERING_ATTACHMENT_INFO,
			imageView = view,
			imageLayout = .COLOR_ATTACHMENT_OPTIMAL,
			resolveImageLayout = .COLOR_ATTACHMENT_OPTIMAL,
			loadOp = .CLEAR,
			storeOp = .STORE,
			clearValue = {color = {float32 = {0.8, 0.8, 0.8, 1}}},
		},
	}
	rendering_info := vk.RenderingInfo {
		sType = .RENDERING_INFO,
		renderArea = {
			offset = {},
			extent = {width = frame.screen_dims[0], height = frame.screen_dims[1]},
		},
		layerCount = 1,
		colorAttachmentCount = u32(len(color_attachments)),
		pColorAttachments = raw_data(&color_attachments),
	}
	vk.CmdBeginRendering(cmd, &rendering_info)
	defer vk.CmdEndRendering(cmd)

	vk.CmdBindPipeline(cmd, .GRAPHICS, pipeline.handle)

	offsets := [?]vk.DeviceSize{0}
	vk.CmdBindVertexBuffers(cmd, 0, 1, &instances.handle, raw_data(&offsets))

	screen_dims := [2]f32{f32(frame.screen_dims[0]), f32(frame.screen_dims[1])}
	constants := Ui_Constants {
		ndc_scale = {2 / screen_dims[0], 2 / screen_dims[1]},
	}
	vk.CmdPushConstants(cmd, pipeline.layout, {.VERTEX}, 0, size_of(Ui_Constants), &constants)

	viewport := vk.Viewport {
		width    = screen_dims[0],
		height   = screen_dims[1],
		maxDepth = 1,
	}
	vk.CmdSetViewport(cmd, 0, 1, &viewport)

	scissor := vk.Rect2D {
		extent = {width = frame.screen_dims[0], height = frame.screen_dims[1]},
	}
	vk.CmdSetScissor(cmd, 0, 1, &scissor)

	assert(frame.instance_count < u32(len(frame.instance_buf)))
	vk.CmdDraw(cmd, 4, frame.instance_count, 0, 0)
}
