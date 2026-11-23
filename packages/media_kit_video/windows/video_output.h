// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.

#ifndef VIDEO_OUTPUT_H_
#define VIDEO_OUTPUT_H_

#include <optional>

#include <client.h>
#include <render.h>
#include <render_gl.h>

#include <atomic>
#include <future>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include "angle_surface_manager.h"
#include "thread_pool.h"

typedef struct _VideoOutputConfiguration {
  std::optional<int64_t> width;
  std::optional<int64_t> height;
  bool enable_hardware_acceleration;

  _VideoOutputConfiguration(std::optional<int64_t> width = std::nullopt,
                            std::optional<int64_t> height = std::nullopt,
                            bool enable_hardware_acceleration = true)
      : width(width),
        height(height),
        enable_hardware_acceleration(enable_hardware_acceleration) {}
} VideoOutputConfiguration;

class VideoOutput {
 public:
  int64_t texture_id() const {
    std::lock_guard<std::mutex> lock(state_->mutex);
    return state_->current_id;
  }
  int64_t width() const {
    std::lock_guard<std::mutex> lock(state_->mutex);
    const auto tex_id = state_->current_id;
    if (state_->surface_manager != nullptr && tex_id != 0) {
      return state_->surface_manager->width();
    }
    if (pixel_buffer_ != nullptr && tex_id != 0) {
      auto it = state_->pixel_buffer_textures.find(tex_id);
      if (it != state_->pixel_buffer_textures.end()) {
        return it->second->width;
      }
    }
    return width_.value_or(1);
  }
  int64_t height() const {
    std::lock_guard<std::mutex> lock(state_->mutex);
    const auto tex_id = state_->current_id;
    if (state_->surface_manager != nullptr && tex_id != 0) {
      return state_->surface_manager->height();
    }
    if (pixel_buffer_ != nullptr && tex_id != 0) {
      auto it = state_->pixel_buffer_textures.find(tex_id);
      if (it != state_->pixel_buffer_textures.end()) {
        return it->second->height;
      }
    }
    return height_.value_or(1);
  }

  VideoOutput(int64_t handle,
              VideoOutputConfiguration configuration,
              flutter::PluginRegistrarWindows* registrar,
              ThreadPool* thread_pool_ref);

  ~VideoOutput();

  void SetTextureUpdateCallback(
      std::function<void(int64_t, int64_t, int64_t)> callback);

  void SetSize(std::optional<int64_t> width, std::optional<int64_t> height);

 private:
  struct TextureState {
    std::mutex mutex;
    bool destroyed = false;
    int64_t current_id = 0;
    std::shared_ptr<ANGLESurfaceManager> surface_manager;
    std::unordered_map<int64_t, std::unique_ptr<flutter::TextureVariant>>
        texture_variants;
    std::unordered_map<int64_t,
                       std::unique_ptr<FlutterDesktopGpuSurfaceDescriptor>>
        textures;
    std::unordered_map<int64_t, std::unique_ptr<FlutterDesktopPixelBuffer>>
        pixel_buffer_textures;
  };

  void NotifyRender();

  void Render();

  void CheckAndResize();

  void Resize(int64_t required_width,
              int64_t required_height,
              bool force = false);

  bool InitializeHWContext(int64_t initial_width, int64_t initial_height);

  bool RecoverGLAndRenderContext();

  void FreeRenderContext();

  int64_t GetVideoWidth();

  int64_t GetVideoHeight();

  std::optional<int64_t> height_ = std::nullopt;
  std::optional<int64_t> width_ = std::nullopt;
  VideoOutputConfiguration configuration_ = VideoOutputConfiguration{};
  std::string preferred_adapter_;

  mpv_handle* handle_ = nullptr;
  mpv_render_context* render_context_ = nullptr;
  flutter::PluginRegistrarWindows* registrar_ = nullptr;
  ThreadPool* thread_pool_ref_ = nullptr;

  std::atomic<bool> destroyed_{false};
  std::atomic<bool> render_pending_{false};

  std::shared_ptr<TextureState> state_ = std::make_shared<TextureState>();

  // H/W rendering.
  std::shared_ptr<ANGLESurfaceManager> surface_manager_;

  // S/W rendering.
  std::unique_ptr<uint8_t[]> pixel_buffer_ = nullptr;

  // Public notifier. This is called when a new texture is registered & texture
  // ID is changed. Only happens when video output resolution changes.
  std::function<void(int64_t, int64_t, int64_t)> texture_update_callback_ =
      [](int64_t, int64_t, int64_t) {};
};

#endif  // VIDEO_OUTPUT_H_
