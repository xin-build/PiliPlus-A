// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.
#include "media_kit_video_plugin.h"
#include "utils.h"

#include <Windows.h>

namespace media_kit_video {

namespace {
constexpr wchar_t kDispatcherClassName[] = L"MEDIA_KIT_VIDEO_DISPATCHER";
}

LRESULT CALLBACK MediaKitVideoPlugin::DispatcherWndProc(HWND hwnd,
                                                        UINT msg,
                                                        WPARAM wparam,
                                                        LPARAM lparam) {
  if (msg == kMsgVideoOutputResize) {
    std::unique_ptr<ResizePayload> payload(
        reinterpret_cast<ResizePayload*>(lparam));
    auto* state = reinterpret_cast<DispatcherState*>(
        ::GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    flutter::MethodChannel<flutter::EncodableValue>* channel = nullptr;
    bool alive = false;
    if (state != nullptr) {
      std::lock_guard<std::mutex> lock(state->mutex);
      alive = state->alive;
      channel = state->channel;
    }
    if (alive && channel != nullptr && payload != nullptr) {
      channel->InvokeMethod(
          "VideoOutput.Resize",
          std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
              {
                  flutter::EncodableValue("handle"),
                  flutter::EncodableValue(payload->handle),
              },
              {
                  flutter::EncodableValue("id"),
                  flutter::EncodableValue(payload->id),
              },
              {
                  flutter::EncodableValue("rect"),
                  flutter::EncodableValue(flutter::EncodableMap{
                      {
                          flutter::EncodableValue("left"),
                          flutter::EncodableValue(0),
                      },
                      {
                          flutter::EncodableValue("top"),
                          flutter::EncodableValue(0),
                      },
                      {
                          flutter::EncodableValue("width"),
                          flutter::EncodableValue(payload->width),
                      },
                      {
                          flutter::EncodableValue("height"),
                          flutter::EncodableValue(payload->height),
                      },
                  }),
              },
          }),
          nullptr);
    }
    return 0;
  }
  return ::DefWindowProcW(hwnd, msg, wparam, lparam);
}

void MediaKitVideoPlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows* registrar) {
  auto plugin = std::make_unique<MediaKitVideoPlugin>(registrar);
  registrar->AddPlugin(std::move(plugin));
}

MediaKitVideoPlugin::MediaKitVideoPlugin(
    flutter::PluginRegistrarWindows* registrar)
    : registrar_(registrar),
      video_output_manager_(std::make_unique<VideoOutputManager>(registrar)) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      registrar->messenger(), "com.alexmercerind/media_kit_video",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([&](const auto& call, auto result) {
    HandleMethodCall(call, std::move(result));
  });

  HINSTANCE hinst = ::GetModuleHandleW(nullptr);
  WNDCLASSEXW wc = {};
  if (!::GetClassInfoExW(hinst, kDispatcherClassName, &wc)) {
    wc.cbSize = sizeof(WNDCLASSEXW);
    wc.lpfnWndProc = DispatcherWndProc;
    wc.hInstance = hinst;
    wc.lpszClassName = kDispatcherClassName;
    ::RegisterClassExW(&wc);
  }
  HWND hwnd = ::CreateWindowExW(0, kDispatcherClassName, L"", 0, 0, 0, 0, 0,
                                HWND_MESSAGE, nullptr, hinst, nullptr);
  if (hwnd != nullptr) {
    ::SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                        reinterpret_cast<LONG_PTR>(dispatcher_state_.get()));
  }
  std::lock_guard<std::mutex> lock(dispatcher_state_->mutex);
  dispatcher_state_->hwnd = hwnd;
  dispatcher_state_->channel = channel_.get();
}

MediaKitVideoPlugin::~MediaKitVideoPlugin() {
  HWND hwnd = nullptr;
  if (dispatcher_state_ != nullptr) {
    std::lock_guard<std::mutex> lock(dispatcher_state_->mutex);
    dispatcher_state_->alive = false;
    dispatcher_state_->channel = nullptr;
    hwnd = dispatcher_state_->hwnd;
    dispatcher_state_->hwnd = nullptr;
  }
  video_output_manager_.reset();
  if (hwnd != nullptr) {
    MSG msg;
    while (::PeekMessageW(&msg, hwnd, kMsgVideoOutputResize,
                          kMsgVideoOutputResize, PM_REMOVE)) {
      delete reinterpret_cast<ResizePayload*>(msg.lParam);
    }
    ::SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
    ::DestroyWindow(hwnd);
  }
}

void MediaKitVideoPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (method_call.method_name().compare("VideoOutputManager.Create") == 0) {
    auto arguments = std::get<flutter::EncodableMap>(*method_call.arguments());
    auto handle =
        std::get<std::string>(arguments[flutter::EncodableValue("handle")]);
    auto configuration = std::get<flutter::EncodableMap>(
        arguments[flutter::EncodableValue("configuration")]);

    auto handle_value = std::stoll(handle);
    auto configuration_value = VideoOutputConfiguration{};

    auto configuration_width =
        std::get<std::string>(configuration[flutter::EncodableValue("width")]);
    auto configuration_height =
        std::get<std::string>(configuration[flutter::EncodableValue("height")]);
    auto configuration_enable_hardware_acceleration = std::get<bool>(
        configuration[flutter::EncodableValue("enableHardwareAcceleration")]);
    if (configuration_width.compare("null") != 0) {
      configuration_value.width =
          static_cast<int64_t>(std::stoll(configuration_width.c_str()));
    }
    if (configuration_height.compare("null") != 0) {
      configuration_value.height =
          static_cast<int64_t>(std::stoll(configuration_height.c_str()));
    }
    configuration_value.enable_hardware_acceleration =
        configuration_enable_hardware_acceleration;

    video_output_manager_->Create(
        handle_value, configuration_value,
        [state = dispatcher_state_, handle = handle_value](
            int64_t id, int64_t width, int64_t height) {
          if (state == nullptr) {
            return;
          }
          std::lock_guard<std::mutex> lock(state->mutex);
          if (!state->alive || state->hwnd == nullptr) {
            return;
          }
          auto* payload = new ResizePayload{handle, id, width, height};
          if (!::PostMessageW(state->hwnd, kMsgVideoOutputResize, 0,
                              reinterpret_cast<LPARAM>(payload))) {
            delete payload;
          }
        });
    result->Success(flutter::EncodableValue(std::monostate{}));
  } else if (method_call.method_name().compare("VideoOutputManager.Dispose") ==
             0) {
    auto arguments = std::get<flutter::EncodableMap>(*method_call.arguments());
    auto handle =
        std::get<std::string>(arguments[flutter::EncodableValue("handle")]);
    auto handle_value = static_cast<int64_t>(std::stoll(handle.c_str()));
    video_output_manager_->Dispose(handle_value);
    result->Success(flutter::EncodableValue(std::monostate{}));
  } else if (method_call.method_name().compare("VideoOutputManager.SetSize") ==
             0) {
    auto arguments = std::get<flutter::EncodableMap>(*method_call.arguments());
    auto handle =
        std::get<std::string>(arguments[flutter::EncodableValue("handle")]);
    auto width =
        std::get<std::string>(arguments[flutter::EncodableValue("width")]);
    auto height =
        std::get<std::string>(arguments[flutter::EncodableValue("height")]);
    auto handle_value = static_cast<int64_t>(std::stoll(handle.c_str()));
    auto width_value = std::optional<int64_t>{};
    auto height_value = std::optional<int64_t>{};
    if (width.compare("null") != 0) {
      width_value = static_cast<int64_t>(std::stoll(width.c_str()));
    }
    if (height.compare("null") != 0) {
      height_value = static_cast<int64_t>(std::stoll(height.c_str()));
    }
    video_output_manager_->SetSize(handle_value, width_value, height_value);
    result->Success(flutter::EncodableValue(std::monostate{}));
  } else if (method_call.method_name().compare("Utils.EnterNativeFullscreen") ==
             0) {
    auto window =
        ::GetAncestor(registrar_->GetView()->GetNativeWindow(), GA_ROOT);
    Utils::EnterNativeFullscreen(window);
    result->Success(flutter::EncodableValue(std::monostate{}));
  } else if (method_call.method_name().compare("Utils.ExitNativeFullscreen") ==
             0) {
    auto window =
        ::GetAncestor(registrar_->GetView()->GetNativeWindow(), GA_ROOT);
    Utils::ExitNativeFullscreen(window);
    result->Success(flutter::EncodableValue(std::monostate{}));
  } else {
    result->NotImplemented();
  }
}

}  // namespace media_kit_video
