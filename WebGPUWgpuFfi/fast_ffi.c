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
  if (queue == NULL || buffer == NULL || data == NULL || byte_len <= 0 || data_offset < 0) return;
  int32_t raw_len = Moonbit_array_length(data);
  if (raw_len <= 0) return;
  size_t total = (size_t)raw_len;
  size_t off = (size_t)data_offset;
  size_t len = (size_t)byte_len;
  if (off > total || len > total - off) return;
  wgpuQueueWriteBuffer(queue, buffer, buffer_offset, (const uint8_t *)data + off, len);
}

void mbt_wgpu_fast_queue_submit_one(WGPUQueue queue, WGPUCommandBuffer cmd) {
  if (queue == NULL || cmd == NULL) return;
  WGPUCommandBuffer cmds[1] = {cmd};
  wgpuQueueSubmit(queue, 1, cmds);
}

void mbt_wgpu_fast_queue_submit_n(WGPUQueue queue, int32_t count, const uint64_t *cmds_raw) {
  if (queue == NULL || count < 0) return;
  if (count == 0) {
    wgpuQueueSubmit(queue, 0, NULL);
    return;
  }
  if (cmds_raw == NULL) return;
  int32_t avail = Moonbit_array_length(cmds_raw);
  if (avail <= 0 || count > avail) return;
  WGPUCommandBuffer stack_cmds[16];
  WGPUCommandBuffer *cmds = stack_cmds;
  if (count > 16) {
    cmds = (WGPUCommandBuffer *)malloc((size_t)count * sizeof(WGPUCommandBuffer));
    if (cmds == NULL) return;
  }
  for (int32_t i = 0; i < count; i++) {
    if (cmds_raw[i] == 0) {
      if (cmds != stack_cmds) {
        free(cmds);
      }
      return;
    }
    cmds[i] = (WGPUCommandBuffer)(uintptr_t)cmds_raw[i];
  }
  wgpuQueueSubmit(queue, (size_t)count, cmds);
  if (cmds != stack_cmds) {
    free(cmds);
  }
}

uint64_t mbt_wgpu_fast_create_command_encoder_unlabeled(WGPUDevice device) {
  if (device == NULL) return 0;
  return (uint64_t)(uintptr_t)wgpuDeviceCreateCommandEncoder(device, NULL);
}

uint64_t mbt_wgpu_fast_command_encoder_finish(WGPUCommandEncoder encoder) {
  if (encoder == NULL) return 0;
  return (uint64_t)(uintptr_t)wgpuCommandEncoderFinish(encoder, NULL);
}

uint64_t mbt_wgpu_fast_begin_compute_pass_unlabeled(WGPUCommandEncoder encoder) {
  if (encoder == NULL) return 0;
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
  if (encoder == NULL || view_raw == 0) return 0;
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
  if (pass == NULL) return;
  wgpuRenderPassEncoderSetBindGroup(pass, group_index, (WGPUBindGroup)(uintptr_t)group_raw, 0, NULL);
}

void mbt_wgpu_fast_rpass_set_bind_group_n(
    WGPURenderPassEncoder pass,
    uint32_t group_index,
    uint64_t group_raw,
    int32_t count,
    const uint32_t *offsets) {
  if (pass == NULL || count < 0) return;
  if (count == 0) {
    wgpuRenderPassEncoderSetBindGroup(
        pass, group_index, (WGPUBindGroup)(uintptr_t)group_raw, 0, NULL);
    return;
  }
  if (offsets == NULL || count > Moonbit_array_length(offsets)) return;
  wgpuRenderPassEncoderSetBindGroup(
      pass,
      group_index,
      (WGPUBindGroup)(uintptr_t)group_raw,
      (size_t)count,
      offsets);
}

void mbt_wgpu_fast_cpass_set_bind_group_0(
    WGPUComputePassEncoder pass,
    uint32_t group_index,
    uint64_t group_raw) {
  if (pass == NULL) return;
  wgpuComputePassEncoderSetBindGroup(pass, group_index, (WGPUBindGroup)(uintptr_t)group_raw, 0, NULL);
}

void mbt_wgpu_fast_cpass_set_bind_group_n(
    WGPUComputePassEncoder pass,
    uint32_t group_index,
    uint64_t group_raw,
    int32_t count,
    const uint32_t *offsets) {
  if (pass == NULL || count < 0) return;
  if (count == 0) {
    wgpuComputePassEncoderSetBindGroup(
        pass, group_index, (WGPUBindGroup)(uintptr_t)group_raw, 0, NULL);
    return;
  }
  if (offsets == NULL || count > Moonbit_array_length(offsets)) return;
  wgpuComputePassEncoderSetBindGroup(
      pass,
      group_index,
      (WGPUBindGroup)(uintptr_t)group_raw,
      (size_t)count,
      offsets);
}

uint64_t mbt_wgpu_fast_surface_get_current_texture(
    WGPUSurface surface,
    uint32_t *out_status) {
  int has_out = (out_status != NULL && Moonbit_array_length(out_status) > 0);
  if (surface == NULL) {
    if (has_out) {
      *out_status = 0;
    }
    return 0;
  }
  WGPUSurfaceTexture st = WGPU_SURFACE_TEXTURE_INIT;
  wgpuSurfaceGetCurrentTexture(surface, &st);
  if (has_out) {
    *out_status = (uint32_t)st.status;
  }
  return (uint64_t)(uintptr_t)st.texture;
}

int32_t mbt_wgpu_fast_device_poll(WGPUDevice device, int32_t wait) {
  if (device == NULL) return 0;
  return wgpuDevicePoll(device, wait != 0, NULL) ? 1 : 0;
}

void mbt_wgpu_fast_queue_write_texture_slice(
    WGPUQueue queue,
    WGPUTexture texture,
    uint32_t mip_level,
    uint32_t origin_x,
    uint32_t origin_y,
    uint32_t origin_z,
    uint32_t aspect,
    moonbit_bytes_t data,
    int32_t data_offset,
    int32_t byte_len,
    uint32_t bytes_per_row,
    uint32_t rows_per_image,
    uint32_t width,
    uint32_t height,
    uint32_t depth_or_array_layers) {
  if (queue == NULL || texture == NULL || data == NULL || data_offset < 0 || byte_len < 0) return;
  int32_t raw_len = Moonbit_array_length(data);
  if (raw_len < 0) return;
  size_t total = (size_t)raw_len;
  size_t off = (size_t)data_offset;
  size_t len = (size_t)byte_len;
  if (off > total || len > total - off) return;

  WGPUTexelCopyTextureInfo dst = WGPU_TEXEL_COPY_TEXTURE_INFO_INIT;
  dst.texture = texture;
  dst.mipLevel = mip_level;
  dst.origin.x = origin_x;
  dst.origin.y = origin_y;
  dst.origin.z = origin_z;
  dst.aspect = (WGPUTextureAspect)aspect;

  WGPUTexelCopyBufferLayout layout = WGPU_TEXEL_COPY_BUFFER_LAYOUT_INIT;
  layout.offset = 0;
  layout.bytesPerRow = bytes_per_row;
  layout.rowsPerImage = rows_per_image;

  WGPUExtent3D extent = WGPU_EXTENT_3D_INIT;
  extent.width = width;
  extent.height = height;
  extent.depthOrArrayLayers = depth_or_array_layers;

  wgpuQueueWriteTexture(
      queue,
      &dst,
      len > 0 ? (const uint8_t *)data + off : NULL,
      len,
      &layout,
      &extent);
}

moonbit_bytes_t mbt_wgpu_fast_buffer_copy_mapped_rows(
    WGPUBuffer buffer,
    uint64_t map_offset,
    uint64_t map_size,
    uint64_t slice_offset,
    uint32_t src_pitch,
    uint32_t dst_row_len,
    uint32_t rows,
    int32_t *out_ok) {
  int has_ok = (out_ok != NULL && Moonbit_array_length(out_ok) > 0);
  if (has_ok) *out_ok = 0;
  if (buffer == NULL || map_offset > (uint64_t)SIZE_MAX || map_size > (uint64_t)SIZE_MAX) {
    return moonbit_make_bytes(0, 0);
  }
  uint64_t dst_total = (uint64_t)dst_row_len * (uint64_t)rows;
  if (dst_total > (uint64_t)INT32_MAX || slice_offset > map_size) {
    return moonbit_make_bytes(0, 0);
  }
  uint64_t avail = map_size - slice_offset;
  if (rows > 0 && dst_row_len > 0) {
    uint64_t stride_span = (uint64_t)(rows - 1) * (uint64_t)src_pitch;
    if (stride_span > avail || (uint64_t)dst_row_len > avail - stride_span) {
      return moonbit_make_bytes(0, 0);
    }
  }
  const uint8_t *p =
      (const uint8_t *)wgpuBufferGetConstMappedRange(buffer, (size_t)map_offset, (size_t)map_size);
  if (p == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  if (has_ok) *out_ok = 1;
  if (dst_total == 0) {
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t b = moonbit_make_bytes_raw((int32_t)dst_total);
  const uint8_t *src = p + (size_t)slice_offset;
  if (rows == 1 || src_pitch == dst_row_len) {
    memcpy(b, src, (size_t)dst_total);
  } else {
    size_t row_bytes = (size_t)dst_row_len;
    size_t pitch_bytes = (size_t)src_pitch;
    for (uint32_t r = 0; r < rows; r++) {
      memcpy(b + (size_t)r * row_bytes, src + (size_t)r * pitch_bytes, row_bytes);
    }
  }
  return b;
}

void mbt_wgpu_fast_rpass_set_blend_constant(
    WGPURenderPassEncoder pass,
    double r,
    double g,
    double b,
    double a) {
  if (pass == NULL) return;
  WGPUColor c = WGPU_COLOR_INIT;
  c.r = r;
  c.g = g;
  c.b = b;
  c.a = a;
  wgpuRenderPassEncoderSetBlendConstant(pass, &c);
}
