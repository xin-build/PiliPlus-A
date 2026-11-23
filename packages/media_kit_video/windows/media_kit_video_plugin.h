// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.
#ifndef MEDIA_KIT_VIDEO_PLUGIN_H_
#define MEDIA_KIT_VIDEO_PLUGIN_H_

#include <Windows.h>

#include <memory>
#include <mutex>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include "video_output_manager.h"

namespace media_kit_video {

class MediaKitVideoPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

  MediaKitVideoPlugin(flutter::PluginRegistrarWindows* registrar);

  virtual ~MediaKitVideoPlugin();

  MediaKitVideoPlugin(const MediaKitVideoPlugin&) = delete;
  MediaKitVideoPlugin& operator=(const MediaKitVideoPlugin&) = delete;

 private:
  struct DispatcherState {
    std::mutex mutex;
    bool alive = true;
    HWND hwnd = nullptr;
    flutter::MethodChannel<flutter::EncodableValue>* channel = nullptr;
  };

  struct ResizePayload {
    int64_t handle;
    int64_t id;
    int64_t width;
    int64_t height;
  };

  static constexpr UINT kMsgVideoOutputResize = WM_APP + 1;

  static LRESULT CALLBACK DispatcherWndProc(HWND hwnd,
                                            UINT msg,
                                            WPARAM wparam,
                                            LPARAM lparam);

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::PluginRegistrarWindows* registrar_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_ =
      nullptr;
  std::shared_ptr<DispatcherState> dispatcher_state_ =
      std::make_shared<DispatcherState>();
  std::unique_ptr<VideoOutputManager> video_output_manager_ = nullptr;
};

}  // namespace media_kit_video

#endif  // MEDIA_KIT_VIDEO_PLUGIN_H_
