package vk

import "core:log"
import vk "vendor:vulkan"

MAX_SWAPCHAIN_IMAGES :: 8

Swapchain :: struct {
	handle: vk.SwapchainKHR,
	extent: vk.Extent2D,

	image_handles:   [MAX_SWAPCHAIN_IMAGES]vk.Image,
	image_views:     [MAX_SWAPCHAIN_IMAGES]vk.ImageView,
	render_finished: [MAX_SWAPCHAIN_IMAGES]vk.Semaphore,
	image_count:     u32,
}

swapchain_init :: proc(
	ctx: ^Context,
	swapchain: ^Swapchain,
	extent: vk.Extent2D,
	image_count: u32,
	transform: vk.SurfaceTransformFlagsKHR,
) -> bool {
	queue_family := [?]u32{ctx.graphics_q.family, ctx.present_q.family}
	queue_count: u32 = queue_family[0] == queue_family[1] ? 1 : 2

	swapchain_info := vk.SwapchainCreateInfoKHR {
		sType                 = .SWAPCHAIN_CREATE_INFO_KHR,
		surface               = ctx.surface,
		minImageCount         = image_count,
		imageFormat           = ctx.surface_format.format,
		imageColorSpace       = ctx.surface_format.colorSpace,
		imageExtent           = extent,
		imageArrayLayers      = 1,
		imageUsage            = {.COLOR_ATTACHMENT},
		imageSharingMode      = queue_count == 1 ? .EXCLUSIVE : .CONCURRENT,
		queueFamilyIndexCount = queue_count,
		pQueueFamilyIndices   = raw_data(&queue_family),
		preTransform          = transform,
		compositeAlpha        = {.OPAQUE},
		presentMode           = .FIFO,
		clipped               = true,
		oldSwapchain          = swapchain.handle,
	}
	new_handle: vk.SwapchainKHR
	if vk.CreateSwapchainKHR(ctx.device, &swapchain_info, nil, &new_handle) != .SUCCESS {
		log.error("vulkan: error creating swapchain")
		swapchain_deinit(ctx, swapchain)
		return false
	}
	swapchain_deinit(ctx, swapchain)
	swapchain.handle = new_handle
	swapchain.extent = extent

	if vk.GetSwapchainImagesKHR(ctx.device, swapchain.handle, &swapchain.image_count, nil) !=
	   .SUCCESS {
		log.error("vulkan: error fetching swapchain images")
		return false
	}
	assert(swapchain.image_count <= MAX_SWAPCHAIN_IMAGES)

	if vk.GetSwapchainImagesKHR(
		   ctx.device,
		   swapchain.handle,
		   &swapchain.image_count,
		   raw_data(&swapchain.image_handles),
	   ) !=
	   .SUCCESS {
		log.error("vulkan: error fetching swapchain images")
		return false
	}

	for i in 0 ..< swapchain.image_count {
		image_view_info := vk.ImageViewCreateInfo {
			sType = .IMAGE_VIEW_CREATE_INFO,
			image = swapchain.image_handles[i],
			viewType = .D2,
			format = ctx.surface_format.format,
			subresourceRange = {aspectMask = {.COLOR}, levelCount = 1, layerCount = 1},
		}
		if vk.CreateImageView(ctx.device, &image_view_info, nil, &swapchain.image_views[i]) !=
		   .SUCCESS {
			log.error("vulkan: swapchain image view create failed")
			return false
		}

		semaphore_info := vk.SemaphoreCreateInfo {
			sType = .SEMAPHORE_CREATE_INFO,
		}
		if vk.CreateSemaphore(ctx.device, &semaphore_info, nil, &swapchain.render_finished[i]) !=
		   .SUCCESS {
			log.error("vulkan: swapchain semaphore create failed")
			return false
		}
	}

	return true
}

swapchain_deinit :: proc(ctx: ^Context, swapchain: ^Swapchain) {
	if vk.DeviceWaitIdle(ctx.device) != .SUCCESS {
		log.error("vulkan: wait for idle failed")
	}
	for i in 0 ..< swapchain.image_count {
		vk.DestroyImageView(ctx.device, swapchain.image_views[i], nil)
		vk.DestroySemaphore(ctx.device, swapchain.render_finished[i], nil)
	}
	vk.DestroySwapchainKHR(ctx.device, swapchain.handle, nil)
	swapchain^ = {}
}
