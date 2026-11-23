// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.

#include "video_output.h"

#include <algorithm>
#include <cstring>
#include <iostream>

// Limit the frame size to 1080p in software rendering.
// This is for performance reasons & to avoid allocating too much memory.
#define SW_RENDERING_MAX_WIDTH 1920
#define SW_RENDERING_MAX_HEIGHT 1080
#define SW_RENDERING_PIXEL_BUFFER_SIZE \
  (SW_RENDERING_MAX_WIDTH) * (SW_RENDERING_MAX_HEIGHT) * (4)

VideoOutput::VideoOutput(int64_t handle,
                         VideoOutputConfiguration configuration,
                         flutter::PluginRegistrarWindows* registrar,
                         ThreadPool* thread_pool_ref)
    : handle_(reinterpret_cast<mpv_handle*>(handle)),
      width_(configuration.width),
      height_(configuration.height),
      configuration_(configuration),
      registrar_(registrar),
      thread_pool_ref_(thread_pool_ref) {
  auto future = thread_pool_ref_->Post([this]() {
    char* current_video_sync = mpv_get_property_string(handle_, "video-sync");
    const bool unset_sync =
        (current_video_sync == nullptr || current_video_sync[0] == '\0');
    const bool is_audio_sync =
        (unset_sync || std::strcmp(current_video_sync, "audio") == 0);
    if (current_video_sync != nullptr) {
      mpv_free(current_video_sync);
    }
    if (unset_sync) {
      mpv_set_option_string(handle_, "video-sync", "audio");
    }
    if (is_audio_sync) {
      mpv_set_option_string(handle_, "video-timing-offset", "0");
    }

    if (char* adapter_prop = mpv_get_property_string(handle_, "d3d11-adapter")) {
      preferred_adapter_ = adapter_prop;
      mpv_free(adapter_prop);
    }

    bool is_hardware_acceleration_enabled = false;
    if (configuration_.enable_hardware_acceleration) {
      is_hardware_acceleration_enabled = InitializeHWContext(
          width_.value_or(1), height_.value_or(1));
      if (is_hardware_acceleration_enabled) {
        std::cout << "media_kit: VideoOutput: Using H/W rendering."
                  << std::endl;
      }
    }

    if (!is_hardware_acceleration_enabled) {
      std::cout << "media_kit: VideoOutput: Using S/W rendering." << std::endl;
      pixel_buffer_ =
          std::make_unique<uint8_t[]>(SW_RENDERING_PIXEL_BUFFER_SIZE);
      Resize(width_.value_or(1), height_.value_or(1));
      mpv_render_param params[] = {
          {MPV_RENDER_PARAM_API_TYPE, MPV_RENDER_API_TYPE_SW},
          {MPV_RENDER_PARAM_INVALID, nullptr},
      };
      if (mpv_render_context_create(&render_context_, handle_, params) == 0) {
        mpv_render_context_set_update_callback(
            render_context_,
            [](void* context) {
              auto that = reinterpret_cast<VideoOutput*>(context);
              that->NotifyRender();
            },
            reinterpret_cast<void*>(this));
      }
    }
  });
  future.wait();
}

bool VideoOutput::InitializeHWContext(int64_t initial_width,
                                      int64_t initial_height) {
  try {
    const int32_t init_w = static_cast<int32_t>(std::max<int64_t>(1, initial_width));
    const int32_t init_h = static_cast<int32_t>(std::max<int64_t>(1, initial_height));
    auto mgr = std::make_shared<ANGLESurfaceManager>(
        init_w, init_h, preferred_adapter_);
    surface_manager_ = mgr;
    {
      std::lock_guard<std::mutex> lock(state_->mutex);
      state_->surface_manager = mgr;
    }
    Resize(init_w, init_h, false);
    if (!surface_manager_->MakeCurrent(true)) {
      throw std::runtime_error("MakeCurrent failed before mpv_render_context_create.");
    }
    mpv_opengl_init_params gl_init_params{
        [](auto, auto name) {
          return reinterpret_cast<void*>(eglGetProcAddress(name));
        },
        nullptr,
    };
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_API_TYPE, MPV_RENDER_API_TYPE_OPENGL},
        {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl_init_params},
        {MPV_RENDER_PARAM_INVALID, nullptr},
    };
    const int rc = mpv_render_context_create(&render_context_, handle_, params);
    surface_manager_->MakeCurrent(false);
    if (rc == 0 && render_context_ != nullptr) {
      mpv_render_context_set_update_callback(
          render_context_,
          [](void* context) {
            auto that = reinterpret_cast<VideoOutput*>(context);
            that->NotifyRender();
          },
          reinterpret_cast<void*>(this));
      return true;
    }
  } catch (...) {
  }

  FreeRenderContext();
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    state_->surface_manager.reset();
  }
  surface_manager_.reset();
  return false;
}

void VideoOutput::FreeRenderContext() {
  if (render_context_ == nullptr) {
    return;
  }
  mpv_render_context_set_update_callback(render_context_, nullptr, nullptr);
  bool bound = false;
  if (surface_manager_ != nullptr) {
    bound = surface_manager_->MakeCurrent(true);
  }
  mpv_render_context_free(render_context_);
  render_context_ = nullptr;
  if (bound && surface_manager_ != nullptr) {
    surface_manager_->MakeCurrent(false);
  }
}

bool VideoOutput::RecoverGLAndRenderContext() {
  if (destroyed_.load(std::memory_order_acquire)) {
    return false;
  }
  FreeRenderContext();
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    state_->surface_manager.reset();
  }
  surface_manager_.reset();

  const int64_t target_w = std::max<int64_t>(1, GetVideoWidth());
  const int64_t target_h = std::max<int64_t>(1, GetVideoHeight());
  return InitializeHWContext(target_w, target_h);
}

VideoOutput::~VideoOutput() {
  destroyed_.store(true, std::memory_order_release);

  int64_t tex_id = 0;
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    state_->destroyed = true;
    tex_id = state_->current_id;
    state_->current_id = 0;
  }

  auto cleanup_on_pool = [this]() {
    FreeRenderContext();
    {
      std::lock_guard<std::mutex> lock(state_->mutex);
      state_->surface_manager.reset();
      state_->texture_variants.clear();
      state_->textures.clear();
      state_->pixel_buffer_textures.clear();
    }
    surface_manager_.reset();
  };

  if (tex_id != 0) {
    std::promise<void> promise;
    auto future = promise.get_future();
    registrar_->texture_registrar()->UnregisterTexture(
        tex_id, [this, &promise, tex_id, &cleanup_on_pool]() {
          std::cout << "media_kit: VideoOutput: Free Texture: " << tex_id
                    << std::endl;
          std::cout << "VideoOutput::~VideoOutput: "
                    << reinterpret_cast<int64_t>(handle_) << std::endl;
          thread_pool_ref_->Post([&]() {
            cleanup_on_pool();
            promise.set_value();
          });
        });
    future.wait();
  } else {
    auto future = thread_pool_ref_->Post([&]() { cleanup_on_pool(); });
    future.wait();
  }
}

void VideoOutput::NotifyRender() {
  if (destroyed_.load(std::memory_order_acquire)) {
    return;
  }
  bool expected = false;
  if (!render_pending_.compare_exchange_strong(expected, true,
                                               std::memory_order_acq_rel)) {
    return;
  }
  thread_pool_ref_->Post([this]() {
    render_pending_.store(false, std::memory_order_release);
    if (destroyed_.load(std::memory_order_acquire)) {
      return;
    }
    CheckAndResize();
    Render();
  });
}

void VideoOutput::Render() {
  if (destroyed_.load(std::memory_order_acquire) || render_context_ == nullptr) {
    return;
  }
  int64_t tex_id = texture_id();
  if (tex_id == 0) {
    return;
  }

  // H/W
  if (surface_manager_ != nullptr) {
    auto draw_callback = [&]() {
      mpv_opengl_fbo fbo{
          0,
          surface_manager_->width(),
          surface_manager_->height(),
          0,
      };
      mpv_render_param params[]{
          {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
          {MPV_RENDER_PARAM_INVALID, nullptr},
      };
      mpv_render_context_render(render_context_, params);
    };

    auto status = surface_manager_->Draw(draw_callback);
    if (status == ANGLESurfaceManager::DrawStatus::kSurfaceLost) {
      Resize(surface_manager_->width(), surface_manager_->height(), true);
      tex_id = texture_id();
      if (tex_id != 0 && surface_manager_ != nullptr) {
        status = surface_manager_->Draw(draw_callback);
      }
    } else if (status == ANGLESurfaceManager::DrawStatus::kContextLost) {
      if (RecoverGLAndRenderContext()) {
        tex_id = texture_id();
        if (tex_id != 0 && surface_manager_ != nullptr) {
          status = surface_manager_->Draw(draw_callback);
        }
      }
    }

    if (status != ANGLESurfaceManager::DrawStatus::kSuccess || tex_id == 0) {
      return;
    }
  } else if (pixel_buffer_ != nullptr) {
    // S/W
    int32_t size[2] = {0, 0};
    {
      std::lock_guard<std::mutex> lock(state_->mutex);
      auto it = state_->pixel_buffer_textures.find(tex_id);
      if (it == state_->pixel_buffer_textures.end()) {
        return;
      }
      size[0] = static_cast<int32_t>(it->second->width);
      size[1] = static_cast<int32_t>(it->second->height);
    }
    if (size[0] < 1 || size[1] < 1) {
      return;
    }
    auto pitch = 4 * size[0];
    mpv_render_param params[]{
        {MPV_RENDER_PARAM_SW_SIZE, size},
        {MPV_RENDER_PARAM_SW_FORMAT, "rgb0"},
        {MPV_RENDER_PARAM_SW_STRIDE, &pitch},
        {MPV_RENDER_PARAM_SW_POINTER, pixel_buffer_.get()},
        {MPV_RENDER_PARAM_INVALID, nullptr},
    };
    mpv_render_context_render(render_context_, params);
  } else {
    return;
  }

  try {
    if (!destroyed_.load(std::memory_order_acquire) && tex_id != 0) {
      registrar_->texture_registrar()->MarkTextureFrameAvailable(tex_id);
    }
  } catch (...) {
  }
}

void VideoOutput::SetTextureUpdateCallback(
    std::function<void(int64_t, int64_t, int64_t)> callback) {
  texture_update_callback_ = std::move(callback);
  texture_update_callback_(texture_id(), GetVideoWidth(), GetVideoHeight());
}

void VideoOutput::SetSize(std::optional<int64_t> width,
                          std::optional<int64_t> height) {
  thread_pool_ref_->Post([this, width, height]() {
    if (destroyed_.load(std::memory_order_acquire)) {
      return;
    }
    if (width.has_value()) {
      if (surface_manager_ != nullptr) {
        width_ = width.value();
      }
      if (pixel_buffer_ != nullptr) {
        width_ = std::clamp(width.value(), static_cast<int64_t>(0),
                            static_cast<int64_t>(SW_RENDERING_MAX_WIDTH));
      }
    } else {
      width_ = std::nullopt;
    }
    if (height.has_value()) {
      if (surface_manager_ != nullptr) {
        height_ = height.value();
      }
      if (pixel_buffer_ != nullptr) {
        height_ = std::clamp(height.value(), static_cast<int64_t>(0),
                             static_cast<int64_t>(SW_RENDERING_MAX_HEIGHT));
      }
    } else {
      height_ = std::nullopt;
    }
  });
}

void VideoOutput::CheckAndResize() {
  auto required_width = GetVideoWidth(), required_height = GetVideoHeight();
  if (required_width < 1 || required_height < 1) {
    return;
  }
  int64_t current_width = -1, current_height = -1;
  if (surface_manager_ != nullptr) {
    current_width = surface_manager_->width();
    current_height = surface_manager_->height();
  } else if (pixel_buffer_ != nullptr) {
    std::lock_guard<std::mutex> lock(state_->mutex);
    const auto tex_id = state_->current_id;
    auto it = state_->pixel_buffer_textures.find(tex_id);
    if (it != state_->pixel_buffer_textures.end()) {
      current_width = static_cast<int64_t>(it->second->width);
      current_height = static_cast<int64_t>(it->second->height);
    }
  }
  if (required_width == current_width && required_height == current_height &&
      texture_id() != 0) {
    return;
  }
  Resize(required_width, required_height);
}

void VideoOutput::Resize(int64_t required_width,
                         int64_t required_height,
                         bool force) {
  std::cout << required_width << " " << required_height << std::endl;

  int64_t old_id = 0;
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    old_id = state_->current_id;
    state_->current_id = 0;
  }

  if (old_id != 0) {
    registrar_->texture_registrar()->UnregisterTexture(
        old_id, [state = state_, id = old_id]() {
          std::cout << "media_kit: VideoOutput: Free Texture: " << id
                    << std::endl;
          std::lock_guard<std::mutex> lock(state->mutex);
          if (state->destroyed) {
            return;
          }
          state->texture_variants.erase(id);
          state->textures.erase(id);
          state->pixel_buffer_textures.erase(id);
        });
  }

  // H/W
  if (surface_manager_ != nullptr) {
    if (!surface_manager_->SetSize(static_cast<int32_t>(required_width),
                                   static_cast<int32_t>(required_height),
                                   force)) {
      return;
    }
    auto texture = std::make_unique<FlutterDesktopGpuSurfaceDescriptor>();
    texture->struct_size = sizeof(FlutterDesktopGpuSurfaceDescriptor);
    texture->handle = surface_manager_->handle();
    texture->width = texture->visible_width = surface_manager_->width();
    texture->height = texture->visible_height = surface_manager_->height();
    texture->release_context = nullptr;
    texture->release_callback = [](void*) {};
    texture->format = kFlutterDesktopPixelFormatBGRA8888;

    auto entry_id = std::make_shared<int64_t>(0);
    auto texture_variant =
        std::make_unique<flutter::TextureVariant>(flutter::GpuSurfaceTexture(
            kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle,
            [state = state_, entry_id](auto, auto)
                -> const FlutterDesktopGpuSurfaceDescriptor* {
              std::shared_ptr<ANGLESurfaceManager> surface_mgr;
              const FlutterDesktopGpuSurfaceDescriptor* desc = nullptr;
              {
                std::lock_guard<std::mutex> lock(state->mutex);
                if (state->destroyed || *entry_id == 0 ||
                    state->current_id != *entry_id) {
                  return nullptr;
                }
                auto it = state->textures.find(*entry_id);
                if (it == state->textures.end()) {
                  return nullptr;
                }
                surface_mgr = state->surface_manager;
                desc = it->second.get();
              }
              if (surface_mgr != nullptr) {
                surface_mgr->Read();
              }
              return desc;
            }));

    const int64_t new_id =
        registrar_->texture_registrar()->RegisterTexture(texture_variant.get());
    std::cout << "media_kit: VideoOutput: Create Texture: " << new_id
              << std::endl;
    {
      std::lock_guard<std::mutex> lock(state_->mutex);
      *entry_id = new_id;
      state_->current_id = new_id;
      state_->textures.emplace(new_id, std::move(texture));
      state_->texture_variants.emplace(new_id, std::move(texture_variant));
    }
    texture_update_callback_(new_id, required_width, required_height);
  } else if (pixel_buffer_ != nullptr) {
    // S/W
    auto pixel_buffer_texture = std::make_unique<FlutterDesktopPixelBuffer>();
    pixel_buffer_texture->buffer = pixel_buffer_.get();
    pixel_buffer_texture->width = required_width;
    pixel_buffer_texture->height = required_height;
    pixel_buffer_texture->release_context = nullptr;
    pixel_buffer_texture->release_callback = [](void*) {};

    auto entry_id = std::make_shared<int64_t>(0);
    auto texture_variant = std::make_unique<flutter::TextureVariant>(
        flutter::PixelBufferTexture(
            [state = state_, entry_id](auto, auto)
                -> const FlutterDesktopPixelBuffer* {
              std::lock_guard<std::mutex> lock(state->mutex);
              if (state->destroyed || *entry_id == 0 ||
                  state->current_id != *entry_id) {
                return nullptr;
              }
              auto it = state->pixel_buffer_textures.find(*entry_id);
              if (it == state->pixel_buffer_textures.end()) {
                return nullptr;
              }
              return it->second.get();
            }));

    const int64_t new_id =
        registrar_->texture_registrar()->RegisterTexture(texture_variant.get());
    std::cout << "media_kit: VideoOutput: Create Texture: " << new_id
              << std::endl;
    {
      std::lock_guard<std::mutex> lock(state_->mutex);
      *entry_id = new_id;
      state_->current_id = new_id;
      state_->pixel_buffer_textures.emplace(new_id,
                                            std::move(pixel_buffer_texture));
      state_->texture_variants.emplace(new_id, std::move(texture_variant));
    }
    texture_update_callback_(new_id, required_width, required_height);
  }
}

int64_t VideoOutput::GetVideoWidth() {
  if (width_) {
    return width_.value();
  }
  int64_t width = 0;
  int64_t height = 0;

  mpv_node params{};
  params.format = MPV_FORMAT_NONE;
  if (mpv_get_property(handle_, "video-out-params", MPV_FORMAT_NODE, &params) >=
      0) {
    int64_t dw = 0, dh = 0, rotate = 0;
    if (params.format == MPV_FORMAT_NODE_MAP && params.u.list != nullptr) {
      for (int32_t i = 0; i < params.u.list->num; i++) {
        char* key = params.u.list->keys[i];
        auto value = params.u.list->values[i];
        if (value.format == MPV_FORMAT_INT64) {
          if (std::strcmp(key, "dw") == 0) {
            dw = value.u.int64;
          } else if (std::strcmp(key, "dh") == 0) {
            dh = value.u.int64;
          } else if (std::strcmp(key, "rotate") == 0) {
            rotate = value.u.int64;
          }
        }
      }
      mpv_free_node_contents(&params);
    }
    width = (rotate == 0 || rotate == 180) ? dw : dh;
    height = (rotate == 0 || rotate == 180) ? dh : dw;
  }

  if (pixel_buffer_ != nullptr) {
    if (width >= SW_RENDERING_MAX_WIDTH) {
      return SW_RENDERING_MAX_WIDTH;
    }
    if (height >= SW_RENDERING_MAX_HEIGHT && height > 0) {
      return std::max<int64_t>(1, width * SW_RENDERING_MAX_HEIGHT / height);
    }
  }

  return width;
}

int64_t VideoOutput::GetVideoHeight() {
  if (height_) {
    return height_.value();
  }
  int64_t width = 0;
  int64_t height = 0;

  mpv_node params{};
  params.format = MPV_FORMAT_NONE;
  if (mpv_get_property(handle_, "video-out-params", MPV_FORMAT_NODE, &params) >=
      0) {
    int64_t dw = 0, dh = 0, rotate = 0;
    if (params.format == MPV_FORMAT_NODE_MAP && params.u.list != nullptr) {
      for (int32_t i = 0; i < params.u.list->num; i++) {
        char* key = params.u.list->keys[i];
        auto value = params.u.list->values[i];
        if (value.format == MPV_FORMAT_INT64) {
          if (std::strcmp(key, "dw") == 0) {
            dw = value.u.int64;
          } else if (std::strcmp(key, "dh") == 0) {
            dh = value.u.int64;
          } else if (std::strcmp(key, "rotate") == 0) {
            rotate = value.u.int64;
          }
        }
      }
      mpv_free_node_contents(&params);
    }
    width = (rotate == 0 || rotate == 180) ? dw : dh;
    height = (rotate == 0 || rotate == 180) ? dh : dw;
  }

  if (pixel_buffer_ != nullptr) {
    if (height >= SW_RENDERING_MAX_HEIGHT) {
      return SW_RENDERING_MAX_HEIGHT;
    }
    if (width >= SW_RENDERING_MAX_WIDTH && width > 0) {
      return std::max<int64_t>(1, height * SW_RENDERING_MAX_WIDTH / width);
    }
  }

  return height;
}
