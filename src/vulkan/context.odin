package vk

import "base:runtime"
import "core:dynlib"
import "core:log"
import vk "vendor:vulkan"

Context :: struct {
	lib: dynlib.Library,

	instance: vk.Instance,
	pdev:     vk.PhysicalDevice,
	device:   vk.Device,

	surface:        vk.SurfaceKHR,
	surface_format: vk.SurfaceFormatKHR,

	graphics_q: Queue,
	present_q:  Queue,

	memory_props: vk.PhysicalDeviceMemoryProperties,
}

Queue :: struct {
	handle: vk.Queue,
	family: u32,
}

INSTANCE_EXTS :: []cstring {
	vk.KHR_SURFACE_EXTENSION_NAME,
	vk.EXT_DEBUG_UTILS_EXTENSION_NAME,
	vk.KHR_XCB_SURFACE_EXTENSION_NAME, // change based on platform
}

INSTANCE_LAYERS :: []cstring{"VK_LAYER_KHRONOS_validation"}

DEVICE_EXTS :: []cstring{vk.KHR_SWAPCHAIN_EXTENSION_NAME}

context_init :: proc(ctx: ^Context, window: Window) -> bool {
	lib, loaded_ok := dynlib.load_library("libvulkan.so.1")
	if !loaded_ok {
		log.error("vulkan: dyn lib not loaded")
		return false
	}
	ctx.lib = lib

	get_proc, symbol_ok := dynlib.symbol_address(lib, "vkGetInstanceProcAddr")
	if !symbol_ok {
		log.error("vulkan: vkGetInstanceProcAddr symbol not found")
		return false
	}
	vk.load_proc_addresses(get_proc)

	instance_info := vk.InstanceCreateInfo {
		sType                   = .INSTANCE_CREATE_INFO,
		pApplicationInfo        = &vk.ApplicationInfo {
			sType = .APPLICATION_INFO,
			pApplicationName = "words",
			apiVersion = vk.API_VERSION_1_3,
			pEngineName = "handmade",
		},
		enabledLayerCount       = u32(len(INSTANCE_LAYERS)),
		ppEnabledLayerNames     = raw_data(INSTANCE_LAYERS),
		enabledExtensionCount   = u32(len(INSTANCE_EXTS)),
		ppEnabledExtensionNames = raw_data(INSTANCE_EXTS),
	}
	if vk.CreateInstance(&instance_info, nil, &ctx.instance) != .SUCCESS {
		log.error("vulkan: create instance failed")
		return false
	}
	vk.load_proc_addresses(ctx.instance)

	surface_info := vk.XcbSurfaceCreateInfoKHR {
		sType      = .XCB_SURFACE_CREATE_INFO_KHR,
		connection = window.connection,
		window     = window.window,
	}
	if vk.CreateXcbSurfaceKHR(ctx.instance, &surface_info, nil, &ctx.surface) != .SUCCESS {
		log.error("vulkan: create surface failed")
		return false
	}

	device_candidate := pick_device(ctx) or_return
	ctx.pdev = device_candidate.pdev
	ctx.surface_format = pick_surface_format(ctx) or_return
	ctx.graphics_q.family = device_candidate.graphics_q
	ctx.present_q.family = device_candidate.present_q
	vk.GetPhysicalDeviceMemoryProperties(ctx.pdev, &ctx.memory_props)

	priority := [?]f32{1}
	queue_info := [?]vk.DeviceQueueCreateInfo {
		{
			sType = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = device_candidate.graphics_q,
			queueCount = 1,
			pQueuePriorities = raw_data(&priority),
		},
		{
			sType = .DEVICE_QUEUE_CREATE_INFO,
			queueFamilyIndex = device_candidate.present_q,
			queueCount = 1,
			pQueuePriorities = raw_data(&priority),
		},
	}
	queue_count: u32 = device_candidate.graphics_q == device_candidate.present_q ? 1 : 2

	features13 := vk.PhysicalDeviceVulkan13Features {
		sType            = .PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
		dynamicRendering = true,
		// synchronization2 = true,
	}
	device_info := vk.DeviceCreateInfo {
		sType                   = .DEVICE_CREATE_INFO,
		pNext                   = &features13,
		queueCreateInfoCount    = queue_count,
		pQueueCreateInfos       = raw_data(&queue_info),
		enabledExtensionCount   = u32(len(DEVICE_EXTS)),
		ppEnabledExtensionNames = raw_data(DEVICE_EXTS),
	}
	if vk.CreateDevice(device_candidate.pdev, &device_info, nil, &ctx.device) != .SUCCESS {
		log.error("vulkan: create device failed")
		return false
	}
	vk.load_proc_addresses(ctx.device)

	vk.GetDeviceQueue(ctx.device, ctx.graphics_q.family, 0, &ctx.graphics_q.handle)
	vk.GetDeviceQueue(ctx.device, ctx.present_q.family, 0, &ctx.present_q.handle)


	return true
}

context_deinit :: proc(ctx: ^Context) {
	if ctx.device != nil {
		vk.DestroyDevice(ctx.device, nil)
	}

	if ctx.instance != nil {
		vk.DestroySurfaceKHR(ctx.instance, ctx.surface, nil)
		vk.DestroyInstance(ctx.instance, nil)
	}

	if ctx.lib != nil {
		dynlib.unload_library(ctx.lib)
	}
}

PREFERRED_FORMAT :: vk.SurfaceFormatKHR {
	format     = .B8G8R8A8_SRGB,
	colorSpace = .SRGB_NONLINEAR,
}

pick_surface_format :: proc(ctx: ^Context) -> (result: vk.SurfaceFormatKHR, ok: bool) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

	count: u32
	if vk.GetPhysicalDeviceSurfaceFormatsKHR(ctx.pdev, ctx.surface, &count, nil) != .SUCCESS {
		log.error("vulkan: get pdevice surface format failed")
		return
	}

	formats := make([]vk.SurfaceFormatKHR, count, context.temp_allocator)
	if vk.GetPhysicalDeviceSurfaceFormatsKHR(ctx.pdev, ctx.surface, &count, raw_data(formats)) !=
	   .SUCCESS {
		log.error("vulkan: get pdevice surface format failed")
		return
	}

	for format in formats {
		if format.format == PREFERRED_FORMAT.format &&
		   format.colorSpace == PREFERRED_FORMAT.colorSpace {
			return format, true
		}
	}

	if len(formats) == 0 {
		log.error("vulkan: no surface format found")
		return
	}

	log.info("vulkan: preferred surface format not found")
	return formats[0], true
}

Device_Candidate :: struct {
	pdev:       vk.PhysicalDevice,
	graphics_q: u32,
	present_q:  u32,
}

pick_device :: proc(ctx: ^Context) -> (candidate: Device_Candidate, ok: bool) {
	count: u32 = 0
	if vk.EnumeratePhysicalDevices(ctx.instance, &count, nil) != .SUCCESS {
		log.error("vulkan: get physical devices failed")
		return
	}
	if count == 0 {
		log.error("vulkan: no physical device found")
		return
	}

	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	pdevs := make([]vk.PhysicalDevice, count, context.temp_allocator)
	if vk.EnumeratePhysicalDevices(ctx.instance, &count, raw_data(pdevs)) != .SUCCESS {
		log.error("vulkan: get physical devices failed")
		return
	}


	for pdev in pdevs {
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

		// TODO: check all device extensions are supported

		family_count: u32 = 0
		vk.GetPhysicalDeviceQueueFamilyProperties(pdev, &family_count, nil)

		family_props := make([]vk.QueueFamilyProperties, family_count, context.temp_allocator)
		vk.GetPhysicalDeviceQueueFamilyProperties(pdev, &family_count, raw_data(family_props))

		graphics_family: Maybe(u32)
		present_family: Maybe(u32)

		for family_prop, i in family_props {
			family := u32(i)

			if graphics_family == nil && .GRAPHICS in family_prop.queueFlags {
				graphics_family = family
			}

			supported: b32
			vk.GetPhysicalDeviceSurfaceSupportKHR(pdev, family, ctx.surface, &supported)
			if present_family == nil && supported {
				present_family = family
			}
		}

		if graphics_family != nil && present_family != nil {
			return Device_Candidate {
					pdev = pdev,
					graphics_q = graphics_family.?,
					present_q = present_family.?,
				},
				true
		}

	}

	log.error("vulkan: no suitable physical device found")
	return
}
