package vk

import "core:log"
import vk "vendor:vulkan"

Window :: struct {
	connection: ^vk.xcb_connection_t,
	window:     vk.xcb_window_t,
}

IN_FLIGHT_FRAMES :: 2

State :: struct {
	ctx:       Context,
	swapchain: Swapchain,

	command_pool:    vk.CommandPool,
	command_buffers: [IN_FLIGHT_FRAMES]vk.CommandBuffer,

	image_acquired: [IN_FLIGHT_FRAMES]vk.Semaphore,
	frame_fence:    [IN_FLIGHT_FRAMES]vk.Fence,

	frame_index: u32,
}

init :: proc(state: ^State, window: Window) -> bool {
	context_init(&state.ctx, window) or_return

	command_pool_info := vk.CommandPoolCreateInfo {
		sType            = .COMMAND_POOL_CREATE_INFO,
		flags            = {.RESET_COMMAND_BUFFER},
		queueFamilyIndex = state.ctx.graphics_q.family,
	}
	if vk.CreateCommandPool(state.ctx.device, &command_pool_info, nil, &state.command_pool) !=
	   .SUCCESS {
		log.error("vulkan: command pool create failed")
		return false
	}

	allocate_command_info := vk.CommandBufferAllocateInfo {
		sType              = .COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool        = state.command_pool,
		level              = .PRIMARY,
		commandBufferCount = IN_FLIGHT_FRAMES,
	}
	if vk.AllocateCommandBuffers(
		   state.ctx.device,
		   &allocate_command_info,
		   raw_data(&state.command_buffers),
	   ) !=
	   .SUCCESS {
		log.error("vulkan: command buffer allocate failed")
		return false
	}

	for i in 0 ..< IN_FLIGHT_FRAMES {
		fence_info := vk.FenceCreateInfo {
			sType = .FENCE_CREATE_INFO,
			flags = {.SIGNALED},
		}
		if vk.CreateFence(state.ctx.device, &fence_info, nil, &state.frame_fence[i]) != .SUCCESS {
			log.error("vulkan: create frame fence failed")
			return false
		}

		semaphore_info := vk.SemaphoreCreateInfo {
			sType = .SEMAPHORE_CREATE_INFO,
		}
		if vk.CreateSemaphore(state.ctx.device, &semaphore_info, nil, &state.image_acquired[i]) !=
		   .SUCCESS {
			log.error("vulkan: create image sema failed")
			return false
		}
	}

	return true
}

deinit :: proc(state: ^State) {
	if state.ctx.device != nil {
		swapchain_deinit(&state.ctx, &state.swapchain)
		for i in 0 ..< IN_FLIGHT_FRAMES {
			vk.DestroySemaphore(state.ctx.device, state.image_acquired[i], nil)
			vk.DestroyFence(state.ctx.device, state.frame_fence[i], nil)
		}
		vk.DestroyCommandPool(state.ctx.device, state.command_pool, nil)
	}
	context_deinit(&state.ctx)
}

resize :: proc(state: ^State, width: u32, height: u32) -> bool {
	extent := vk.Extent2D {
		width  = width,
		height = height,
	}
	return swapchain_init(&state.ctx, &state.swapchain, extent, IN_FLIGHT_FRAMES + 1)
}


Render_Result :: enum {
	Success,
	Resize_Required,
	Error,
}

begin_render :: proc(state: ^State) -> Render_Result {
	if state.swapchain.handle == 0 || state.swapchain.is_suboptimal {
		return .Resize_Required
	}

	state.frame_index = (state.frame_index + 1) % IN_FLIGHT_FRAMES

	fences := [?]vk.Fence{state.frame_fence[state.frame_index]}
	if vk.WaitForFences(state.ctx.device, 1, raw_data(&fences), true, max(u64)) != .SUCCESS {
		log.error("vulkan: wait for frame fence failed")
		return .Error
	}

	image_index: u32
	#partial switch vk.AcquireNextImageKHR(
		state.ctx.device,
		state.swapchain.handle,
		max(u64),
		state.image_acquired[state.frame_index],
		0,
		&image_index,
	) {
	case .SUCCESS:
	case .SUBOPTIMAL_KHR:
		state.swapchain.is_suboptimal = true

	case .ERROR_OUT_OF_DATE_KHR:
		return .Resize_Required

	case:
		log.error("vulkan: acquire image failed")
		return .Error
	}
	state.swapchain.current_image = image_index

	return .Success
}

end_render :: proc(state: ^State) -> Render_Result {
	if state.swapchain.current_image == nil {
		log.error("vulkan: end render without acquire image")
		return .Error
	}
	image_index := state.swapchain.current_image.?
	defer state.swapchain.current_image = nil

	cmd := state.command_buffers[state.frame_index]
	if vk.ResetCommandBuffer(cmd, {}) != .SUCCESS {
		log.error("vulkan: reset cmd buf failed")
		return .Error
	}

	begin_info := vk.CommandBufferBeginInfo {
		sType = .COMMAND_BUFFER_BEGIN_INFO,
		flags = {.ONE_TIME_SUBMIT},
	}
	if vk.BeginCommandBuffer(cmd, &begin_info) != .SUCCESS {
		log.error("vulkan: begin cmd buf failed")
		return .Error
	}

	prepare_commands(
		cmd,
		state.swapchain.image_handles[image_index],
		state.swapchain.image_views[image_index],
		state.swapchain.extent,
	)

	if vk.EndCommandBuffer(cmd) != .SUCCESS {
		log.error("vulkan: end cmd buf failed")
		return .Error
	}

	fences := [?]vk.Fence{state.frame_fence[state.frame_index]}
	if vk.ResetFences(state.ctx.device, u32(len(fences)), raw_data(&fences)) != .SUCCESS {
		log.error("vulkan: reset frame fence failed")
		return .Error
	}

	acquire_semaphores := [?]vk.Semaphore{state.image_acquired[state.frame_index]}
	render_semaphores := [?]vk.Semaphore{state.swapchain.render_finished[image_index]}
	cmds := [?]vk.CommandBuffer{cmd}
	submit_info := vk.SubmitInfo {
		sType                = .SUBMIT_INFO,
		waitSemaphoreCount   = u32(len(acquire_semaphores)),
		pWaitSemaphores      = raw_data(&acquire_semaphores),
		signalSemaphoreCount = u32(len(render_semaphores)),
		pSignalSemaphores    = raw_data(&render_semaphores),
		commandBufferCount   = u32(len(cmds)),
		pCommandBuffers      = raw_data(&cmds),
		pWaitDstStageMask    = raw_data(&[?]vk.PipelineStageFlags{{.COLOR_ATTACHMENT_OUTPUT}}),
	}
	if vk.QueueSubmit(
		   state.ctx.graphics_q.handle,
		   1,
		   raw_data(&[?]vk.SubmitInfo{submit_info}),
		   state.frame_fence[state.frame_index],
	   ) !=
	   .SUCCESS {
		log.error("vulkan: cmd submit failed")
		return .Error
	}

	swapchains := [?]vk.SwapchainKHR{state.swapchain.handle}
	present_info := vk.PresentInfoKHR {
		sType              = .PRESENT_INFO_KHR,
		waitSemaphoreCount = u32(len(render_semaphores)),
		pWaitSemaphores    = raw_data(&render_semaphores),
		swapchainCount     = u32(len(swapchains)),
		pSwapchains        = raw_data(&swapchains),
		pImageIndices      = &image_index,
	}
	#partial switch vk.QueuePresentKHR(state.ctx.present_q.handle, &present_info) {
	case .SUCCESS:
	case .SUBOPTIMAL_KHR:
		state.swapchain.is_suboptimal = true

	case .ERROR_OUT_OF_DATE_KHR:
		return .Resize_Required

	case:
		log.error("vulkan: present failed")
		return .Error
	}

	if state.swapchain.is_suboptimal {
		return .Resize_Required
	}
	return .Success
}

prepare_commands :: proc(
	cmd: vk.CommandBuffer,
	image: vk.Image,
	view: vk.ImageView,
	extent: vk.Extent2D,
) {
	// TODO: set viewport and scissor

	begin_barriers := [?]vk.ImageMemoryBarrier {
		{
			sType = .IMAGE_MEMORY_BARRIER,
			srcAccessMask = {},
			dstAccessMask = {.COLOR_ATTACHMENT_WRITE},
			oldLayout = .UNDEFINED,
			newLayout = .COLOR_ATTACHMENT_OPTIMAL,
			srcQueueFamilyIndex = max(u32),
			dstQueueFamilyIndex = max(u32),
			image = image,
			subresourceRange = {aspectMask = {.COLOR}, levelCount = 1, layerCount = 1},
		},
	}
	vk.CmdPipelineBarrier(
		cmd,
		{.COLOR_ATTACHMENT_OUTPUT},
		{.COLOR_ATTACHMENT_OUTPUT},
		{},
		0,
		nil,
		0,
		nil,
		u32(len(begin_barriers)),
		raw_data(&begin_barriers),
	)

	{
		color_attachments := [?]vk.RenderingAttachmentInfo {
			{
				sType = .RENDERING_ATTACHMENT_INFO,
				imageView = view,
				imageLayout = .COLOR_ATTACHMENT_OPTIMAL,
				resolveImageLayout = .COLOR_ATTACHMENT_OPTIMAL,
				loadOp = .CLEAR,
				storeOp = .STORE,
				clearValue = {color = {float32 = {0.5, 0.5, 0.5, 1}}},
			},
		}
		rendering_info := vk.RenderingInfo {
			sType = .RENDERING_INFO,
			renderArea = {offset = {}, extent = extent},
			layerCount = 1,
			colorAttachmentCount = u32(len(color_attachments)),
			pColorAttachments = raw_data(&color_attachments),
		}
		vk.CmdBeginRendering(cmd, &rendering_info)
		defer vk.CmdEndRendering(cmd)
	}

	end_barriers := [?]vk.ImageMemoryBarrier {
		{
			sType = .IMAGE_MEMORY_BARRIER,
			srcAccessMask = {.COLOR_ATTACHMENT_WRITE},
			dstAccessMask = {},
			oldLayout = .COLOR_ATTACHMENT_OPTIMAL,
			newLayout = .PRESENT_SRC_KHR,
			srcQueueFamilyIndex = max(u32),
			dstQueueFamilyIndex = max(u32),
			image = image,
			subresourceRange = {aspectMask = {.COLOR}, levelCount = 1, layerCount = 1},
		},
	}
	vk.CmdPipelineBarrier(
		cmd,
		{.COLOR_ATTACHMENT_OUTPUT},
		{.BOTTOM_OF_PIPE},
		{},
		0,
		nil,
		0,
		nil,
		u32(len(end_barriers)),
		raw_data(&end_barriers),
	)
}
