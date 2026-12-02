/* Zero-allocation hot-path C FFI helpers over webgpu.h for opraying/webgpu. */

#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "moonbit.h"
#include "include/webgpu/webgpu.h"
#include "include/webgpu/wgpu.h"

void mbt_wgpu_fast_queue_write_buffer_slice(
    WGPUQueue queue,
    WGPUBuffer buffer,
    uint64_t buffer_offset,
    moonbit_bytes_t data,
    int32_t data_offset,
    int32_t byte_len) {
  if (byte_len <= 0 || data_offset < 0) return;
  size_t total = (size_t)Moonbit_array_length(data);
  size_t off = (size_t)data_offset;
  size_t len = (size_t)byte_len;
  if (off > total || len > total - off) return;
  wgpuQueueWriteBuffer(queue, buffer, buffer_offset, (const uint8_t *)data + off, len);
}

void mbt_wgpu_fast_queue_submit_one(WGPUQueue queue, WGPUCommandBuffer cmd) {
  WGPUCommandBuffer cmds[1] = {cmd};
  wgpuQueueSubmit(queue, 1, cmds);
}

void mbt_wgpu_fast_queue_submit_n(WGPUQueue queue, int32_t count, const uint64_t *cmds_raw) {
  if (count <= 0) {
    wgpuQueueSubmit(queue, 0, NULL);
    return;
  }
  WGPUCommandBuffer stack_cmds[16];
  WGPUCommandBuffer *cmds = stack_cmds;
  if (count > 16) {
    cmds = (WGPUCommandBuffer *)malloc((size_t)count * sizeof(WGPUCommandBuffer));
    if (cmds == NULL) return;
  }
  for (int32_t i = 0; i < count; i++) {
    cmds[i] = (WGPUCommandBuffer)(uintptr_t)cmds_raw[i];
  }
  wgpuQueueSubmit(queue, (size_t)count, cmds);
  if (cmds != stack_cmds) {
    free(cmds);
  }
}

uint64_t mbt_wgpu_fast_create_command_encoder_unlabeled(WGPUDevice device) {
  return (uint64_t)(uintptr_t)wgpuDeviceCreateCommandEncoder(device, NULL);
}

uint64_t mbt_wgpu_fast_command_encoder_finish(WGPUCommandEncoder encoder) {
  return (uint64_t)(uintptr_t)wgpuCommandEncoderFinish(encoder, NULL);
}

uint64_t mbt_wgpu_fast_begin_compute_pass_unlabeled(WGPUCommandEncoder encoder) {
  return (uint64_t)(uintptr_t)wgpuCommandEncoderBeginComputePass(encoder, NULL);
}

uint64_t mbt_wgpu_fast_begin_render_pass_1color(
    WGPUCommandEncoder encoder,
    uint64_t view_raw,
    uint64_t resolve_raw,
    uint32_t load_op,
    uint32_t store_op,
    double clear_r,
    double clear_g,
    double clear_b,
    double clear_a) {
  WGPURenderPassColorAttachment color = WGPU_RENDER_PASS_COLOR_ATTACHMENT_INIT;
  color.view = (WGPUTextureView)(uintptr_t)view_raw;
  color.depthSlice = WGPU_DEPTH_SLICE_UNDEFINED;
  color.resolveTarget = (WGPUTextureView)(uintptr_t)resolve_raw;
  color.loadOp = (WGPULoadOp)load_op;
  color.storeOp = (WGPUStoreOp)store_op;
  color.clearValue.r = clear_r;
  color.clearValue.g = clear_g;
  color.clearValue.b = clear_b;
  color.clearValue.a = clear_a;

  WGPURenderPassDescriptor desc = WGPU_RENDER_PASS_DESCRIPTOR_INIT;
  desc.colorAttachmentCount = 1;
  desc.colorAttachments = &color;
  return (uint64_t)(uintptr_t)wgpuCommandEncoderBeginRenderPass(encoder, &desc);
}

void mbt_wgpu_fast_rpass_set_bind_group_0(
    WGPURenderPassEncoder pass,
    uint32_t group_index,
    uint64_t group_raw) {
  wgpuRenderPassEncoderSetBindGroup(pass, group_index, (WGPUBindGroup)(uintptr_t)group_raw, 0, NULL);
}

void mbt_wgpu_fast_rpass_set_bind_group_n(
    WGPURenderPassEncoder pass,
    uint32_t group_index,
    uint64_t group_raw,
    int32_t count,
    const uint32_t *offsets) {
  wgpuRenderPassEncoderSetBindGroup(
      pass,
      group_index,
      (WGPUBindGroup)(uintptr_t)group_raw,
      count > 0 ? (size_t)count : 0,
      count > 0 ? offsets : NULL);
}

void mbt_wgpu_fast_cpass_set_bind_group_0(
    WGPUComputePassEncoder pass,
    uint32_t group_index,
    uint64_t group_raw) {
  wgpuComputePassEncoderSetBindGroup(pass, group_index, (WGPUBindGroup)(uintptr_t)group_raw, 0, NULL);
}

void mbt_wgpu_fast_cpass_set_bind_group_n(
    WGPUComputePassEncoder pass,
    uint32_t group_index,
    uint64_t group_raw,
    int32_t count,
    const uint32_t *offsets) {
  wgpuComputePassEncoderSetBindGroup(
      pass,
      group_index,
      (WGPUBindGroup)(uintptr_t)group_raw,
      count > 0 ? (size_t)count : 0,
      count > 0 ? offsets : NULL);
}

uint64_t mbt_wgpu_fast_surface_get_current_texture(
    WGPUSurface surface,
    uint32_t *out_status) {
  WGPUSurfaceTexture st = WGPU_SURFACE_TEXTURE_INIT;
  wgpuSurfaceGetCurrentTexture(surface, &st);
  if (out_status != NULL) {
    *out_status = (uint32_t)st.status;
  }
  return (uint64_t)(uintptr_t)st.texture;
}

int32_t mbt_wgpu_fast_device_poll(WGPUDevice device, int32_t wait) {
  return wgpuDevicePoll(device, wait != 0, NULL) ? 1 : 0;
}
