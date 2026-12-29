package vk

import api "../api"
import "core:log"
import "core:math"
import vk "vendor:vulkan"

Window :: struct {
	connection: ^vk.xcb_connection_t,
	window:     vk.xcb_window_t,
}

MAX_INSTANCES_2D :: 4096
IN_FLIGHT_FRAMES :: 2

State :: struct {
	ctx:          Context,
	swapchain:    Swapchain,
	command_pool: vk.CommandPool,

	ui_pipeline: Ui_Pipeline,

	instance_buffers: [IN_FLIGHT_FRAMES]Buffer,
	command_buffers:  [IN_FLIGHT_FRAMES]vk.CommandBuffer,
	image_acquired:   [IN_FLIGHT_FRAMES]vk.Semaphore,
	render_fence:     [IN_FLIGHT_FRAMES]vk.Fence,
	frame_index:      u32,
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

	ui_pipeline_init(&state.ctx, &state.ui_pipeline) or_return

	for i in 0 ..< IN_FLIGHT_FRAMES {
		fence_info := vk.FenceCreateInfo {
			sType = .FENCE_CREATE_INFO,
			flags = {.SIGNALED},
		}
		if vk.CreateFence(state.ctx.device, &fence_info, nil, &state.render_fence[i]) !=
		   .SUCCESS {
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

		state.instance_buffers[i] = init_buffer(
			&state.ctx,
			MAX_INSTANCES_2D * size_of(api.Instance_2D),
			{.VERTEX_BUFFER},
			{.HOST_VISIBLE, .HOST_COHERENT},
		) or_return
	}

	return true
}

deinit :: proc(state: ^State) {
	if state.ctx.device != nil {
		swapchain_deinit(&state.ctx, &state.swapchain)
		ui_pipeline_deinit(&state.ctx, &state.ui_pipeline)
		for i in 0 ..< IN_FLIGHT_FRAMES {
			deinit_buffer(&state.ctx, state.instance_buffers[i])
			vk.DestroySemaphore(state.ctx.device, state.image_acquired[i], nil)
			vk.DestroyFence(state.ctx.device, state.render_fence[i], nil)
		}
		vk.DestroyCommandPool(state.ctx.device, state.command_pool, nil)
	}
	context_deinit(&state.ctx)
}

Extent :: struct {
	width:  u32,
	height: u32,
}

resize :: proc(state: ^State, window_extent: Extent) -> (Extent, bool) {
	caps: vk.SurfaceCapabilitiesKHR
	if vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(state.ctx.pdev, state.ctx.surface, &caps) !=
	   .SUCCESS {
		log.error("vulkan: swapchain get surface capabilities failed")
		return {}, false
	}
	extent := caps.currentExtent
	if (extent.width == max(u32)) {
		extent.width = math.clamp(
			window_extent.width,
			caps.minImageExtent.width,
			caps.maxImageExtent.width,
		)
		extent.height = math.clamp(
			window_extent.height,
			caps.minImageExtent.height,
			caps.maxImageExtent.height,
		)
	}
	if extent.width == 0 || extent.height == 0 {
		log.error("vulkan: swapchain extent 0")
		return {}, false
	}

	min_image_count := max(caps.minImageCount, IN_FLIGHT_FRAMES + 1)
	if caps.maxImageCount > 0 {
		min_image_count = min(min_image_count, caps.maxImageCount)
	}
	if !swapchain_init(
		&state.ctx,
		&state.swapchain,
		extent,
		min_image_count,
		caps.currentTransform,
	) {
		return {}, false
	}

	return {width = extent.width, height = extent.height}, true
}


begin_frame :: proc(state: ^State, frame: ^api.Frame) -> bool {
	state.frame_index = (state.frame_index + 1) % IN_FLIGHT_FRAMES
	fences := [?]vk.Fence{state.render_fence[state.frame_index]}
	if vk.WaitForFences(state.ctx.device, 1, raw_data(&fences), true, max(u64)) != .SUCCESS {
		log.error("vulkan: wait for frame fence failed")
		return false
	}
	frame.instance_buf = ([^]api.Instance_2D)(
		state.instance_buffers[state.frame_index].mapped,
	)[:MAX_INSTANCES_2D]
	frame.instance_count = 0
	return true
}


Render_Result :: enum {
	Success,
	Resize_Required,
	Error,
}

end_frame :: proc(state: ^State, frame: ^api.Frame) -> Render_Result {
	assert(state.swapchain.handle != 0, "vulkan: render on null swapchain")
	assert(frame.screen_dims[0] == state.swapchain.extent.width, "vulkan: frame width invalid")
	assert(frame.screen_dims[1] == state.swapchain.extent.height, "vulkan: frame height invalid")

	is_suboptimal := false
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
		is_suboptimal = true

	case .ERROR_OUT_OF_DATE_KHR:
		return .Resize_Required

	case:
		log.error("vulkan: acquire image failed")
		return .Error
	}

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

	{
		begin_barriers := [?]vk.ImageMemoryBarrier {
			{
				sType = .IMAGE_MEMORY_BARRIER,
				srcAccessMask = {},
				dstAccessMask = {.COLOR_ATTACHMENT_WRITE, .COLOR_ATTACHMENT_READ},
				oldLayout = .UNDEFINED,
				newLayout = .COLOR_ATTACHMENT_OPTIMAL,
				srcQueueFamilyIndex = max(u32),
				dstQueueFamilyIndex = max(u32),
				image = state.swapchain.image_handles[image_index],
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

		ui_pipeline_render(
			&state.ui_pipeline,
			cmd,
			frame,
			&state.instance_buffers[state.frame_index],
			state.swapchain.image_views[image_index],
		)

		end_barriers := [?]vk.ImageMemoryBarrier {
			{
				sType = .IMAGE_MEMORY_BARRIER,
				srcAccessMask = {.COLOR_ATTACHMENT_WRITE},
				dstAccessMask = {},
				oldLayout = .COLOR_ATTACHMENT_OPTIMAL,
				newLayout = .PRESENT_SRC_KHR,
				srcQueueFamilyIndex = max(u32),
				dstQueueFamilyIndex = max(u32),
				image = state.swapchain.image_handles[image_index],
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

	if vk.EndCommandBuffer(cmd) != .SUCCESS {
		log.error("vulkan: end cmd buf failed")
		return .Error
	}

	fences := [?]vk.Fence{state.render_fence[state.frame_index]}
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
		   state.render_fence[state.frame_index],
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
		is_suboptimal = true

	case .ERROR_OUT_OF_DATE_KHR:
		return .Resize_Required

	case:
		log.error("vulkan: present failed")
		return .Error
	}

	if is_suboptimal {
		return .Resize_Required
	}
	return .Success
}
