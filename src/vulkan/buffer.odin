package vk

import "core:log"
import vk "vendor:vulkan"

Buffer :: struct {
	handle: vk.Buffer,
	memory: vk.DeviceMemory,
	size:   uintptr,
	mapped: rawptr,
}

init_buffer :: proc(
	ctx: ^Context,
	size: uintptr,
	usage: vk.BufferUsageFlags,
	props: vk.MemoryPropertyFlags,
) -> (
	result: Buffer,
	ok: bool,
) {
	defer if !ok do deinit_buffer(ctx, result)

	result.size = size
	buffer_info := vk.BufferCreateInfo {
		sType       = .BUFFER_CREATE_INFO,
		size        = vk.DeviceSize(size),
		usage       = usage,
		sharingMode = .EXCLUSIVE,
	}
	if vk.CreateBuffer(ctx.device, &buffer_info, nil, &result.handle) != .SUCCESS {
		log.error("vulkan: buffer create failed")
		return
	}

	reqs: vk.MemoryRequirements
	vk.GetBufferMemoryRequirements(ctx.device, result.handle, &reqs)

	memory, mem_ok := allocate_memory(ctx, reqs, props)
	if !mem_ok {
		return
	}
	result.memory = memory

	if vk.BindBufferMemory(ctx.device, result.handle, result.memory, 0) != .SUCCESS {
		log.error("vulkan: bind buffer memory failed")
		return
	}

	if .HOST_VISIBLE in props {
		if vk.MapMemory(ctx.device, result.memory, 0, vk.DeviceSize(size), {}, &result.mapped) !=
		   .SUCCESS {
			log.error("vulkan: error mapping host visible buffer")
			return
		}
	}

	ok = true
	return
}

deinit_buffer :: proc(ctx: ^Context, buffer: Buffer) {
	vk.DestroyBuffer(ctx.device, buffer.handle, nil)
	free_memory(ctx, buffer.memory)
}

allocate_memory :: proc(
	ctx: ^Context,
	reqs: vk.MemoryRequirements,
	props: vk.MemoryPropertyFlags,
) -> (
	memory: vk.DeviceMemory,
	ok: bool,
) {
	memory_type_index: Maybe(u32)
	memory_types := ctx.memory_props.memoryTypes[0:ctx.memory_props.memoryTypeCount]
	for mem_type, i in memory_types {
		if (reqs.memoryTypeBits & (1 << u32(i))) > 0 && props <= mem_type.propertyFlags {
			memory_type_index = u32(i)
			break
		}
	}
	if memory_type_index == nil {
		log.error("vulkan: memory matching reqs not available")
		return
	}

	alloc_info := vk.MemoryAllocateInfo {
		sType           = .MEMORY_ALLOCATE_INFO,
		memoryTypeIndex = memory_type_index.?,
		allocationSize  = reqs.size,
	}
	if vk.AllocateMemory(ctx.device, &alloc_info, nil, &memory) != .SUCCESS {
		log.error("vulkan: memory alloc failed")
		return
	}
	return memory, true
}

free_memory :: proc(ctx: ^Context, memory: vk.DeviceMemory) {
	if (memory != 0) {
		vk.FreeMemory(ctx.device, memory, nil)
	}
}
