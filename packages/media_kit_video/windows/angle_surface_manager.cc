// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.
#include "angle_surface_manager.h"

#include <algorithm>
#include <cctype>
#include <cstring>
#include <iostream>
#include <stdexcept>
#include <vector>

#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "d3d11.lib")

#define FAIL(message)                                                 \
  std::cout << "media_kit: ANGLESurfaceManager: Failure: " << message \
            << std::endl;                                             \
  return false

#define CHECK_HRESULT(message) \
  if (FAILED(hr)) {            \
    FAIL(message);             \
  }

namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) {
    return {};
  }
  const int needed = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) {
    return {};
  }
  std::wstring wide(static_cast<size_t>(needed), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                        wide.data(), needed);
  return wide;
}

std::wstring ToLowerWide(std::wstring s) {
  std::transform(s.begin(), s.end(), s.begin(),
                 [](wchar_t c) { return static_cast<wchar_t>(::towlower(c)); });
  return s;
}

}  // namespace

int ANGLESurfaceManager::default_display_instance_count_ = 0;

ANGLESurfaceManager::ANGLESurfaceManager(int32_t width,
                                         int32_t height,
                                         std::string preferred_adapter)
    : width_(width),
      height_(height),
      preferred_adapter_(std::move(preferred_adapter)) {
  if (!Create()) {
    CleanUp(true);
    throw std::runtime_error("ANGLESurfaceManager initialization failed.");
  }
}

ANGLESurfaceManager::~ANGLESurfaceManager() {
  std::lock_guard<std::mutex> lock(mutex_);
  CleanUp(true);
}

bool ANGLESurfaceManager::SetSize(int32_t width, int32_t height, bool force) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!force && width == width_ && height == height_) {
    return true;
  }
  width_ = width;
  height_ = height;
  return Create();
}

ANGLESurfaceManager::DrawStatus ANGLESurfaceManager::Draw(
    const std::function<void()>& callback) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (d3d_11_device_ == nullptr ||
      FAILED(d3d_11_device_->GetDeviceRemovedReason())) {
    return DrawStatus::kContextLost;
  }
  if (!MakeCurrent(true)) {
    const EGLint err = eglGetError();
    if (err == EGL_CONTEXT_LOST) {
      return DrawStatus::kContextLost;
    }
    return DrawStatus::kSurfaceLost;
  }
  callback();
  SwapBuffers();
  const EGLint err = eglGetError();
  MakeCurrent(false);
  if (err == EGL_CONTEXT_LOST ||
      FAILED(d3d_11_device_->GetDeviceRemovedReason())) {
    return DrawStatus::kContextLost;
  }
  return DrawStatus::kSuccess;
}

void ANGLESurfaceManager::Read() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (d3d_11_device_ == nullptr || d3d_11_device_context_ == nullptr ||
      d3d_11_texture_2D_ == nullptr || internal_d3d_11_texture_2D_ == nullptr) {
    return;
  }
  if (FAILED(d3d_11_device_->GetDeviceRemovedReason())) {
    return;
  }
  d3d_11_device_context_->CopyResource(d3d_11_texture_2D_.Get(),
                                       internal_d3d_11_texture_2D_.Get());
  if (copy_sync_query_ != nullptr) {
    d3d_11_device_context_->End(copy_sync_query_.Get());
  }
  d3d_11_device_context_->Flush();
  if (copy_sync_query_ != nullptr) {
    const ULONGLONG start_ms = ::GetTickCount64();
    for (;;) {
      const HRESULT hr = d3d_11_device_context_->GetData(
          copy_sync_query_.Get(), nullptr, 0, D3D11_ASYNC_GETDATA_DONOTFLUSH);
      if (hr == S_OK || hr != S_FALSE) {
        break;
      }
      if (::GetTickCount64() - start_ms >= 16) {
        break;
      }
      ::SwitchToThread();
    }
  }
}

bool ANGLESurfaceManager::MakeCurrent(bool value) {
  if (display_ == EGL_NO_DISPLAY) {
    return !value;
  }
  if (value) {
    if (surface_ == EGL_NO_SURFACE || context_ == EGL_NO_CONTEXT) {
      return false;
    }
    return eglMakeCurrent(display_, surface_, surface_, context_) == EGL_TRUE;
  } else {
    eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    return true;
  }
}

void ANGLESurfaceManager::SwapBuffers() {
  glFinish();
}

bool ANGLESurfaceManager::Create() {
  CleanUp(false);
  if (!CreateD3DTexture()) {
    return false;
  }
  if (!CreateEGLDisplay()) {
    return false;
  }
  if (!CreateAndBindEGLSurface()) {
    // If a requested custom adapter conflicted with ANGLE's display adapter,
    // fall back cleanly to the default system adapter instead of blacking out.
    if (using_custom_adapter_) {
      CleanUp(true);
      preferred_adapter_.clear();
      using_custom_adapter_ = false;
      if (!CreateD3DTexture() || !CreateEGLDisplay() ||
          !CreateAndBindEGLSurface()) {
        return false;
      }
      return true;
    }
    return false;
  }
  if (internal_handle_ == nullptr || handle_ == nullptr) {
    FAIL("Unable to retrieve Direct3D shared HANDLE.");
  }
  return true;
}

void ANGLESurfaceManager::CleanUp(bool release_context) {
  if (display_ != EGL_NO_DISPLAY) {
    if (context_ != EGL_NO_CONTEXT) {
      bool made_current =
          eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, context_) ==
          EGL_TRUE;
      if (!made_current && surface_ != EGL_NO_SURFACE) {
        made_current =
            eglMakeCurrent(display_, surface_, surface_, context_) == EGL_TRUE;
      }
      if (made_current && texture_ != 0) {
        glDeleteTextures(1, &texture_);
        texture_ = 0;
      }
      eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    }
    if (surface_ != EGL_NO_SURFACE) {
      eglReleaseTexImage(display_, surface_, EGL_BACK_BUFFER);
      eglDestroySurface(display_, surface_);
      surface_ = EGL_NO_SURFACE;
    }
    if (release_context) {
      if (context_ != EGL_NO_CONTEXT) {
        eglDestroyContext(display_, context_);
        context_ = EGL_NO_CONTEXT;
      }
      config_ = nullptr;
      if (custom_luid_display_) {
        eglTerminate(display_);
      } else if (registered_default_display_ref_) {
        --default_display_instance_count_;
        registered_default_display_ref_ = false;
        if (default_display_instance_count_ <= 0) {
          default_display_instance_count_ = 0;
          eglTerminate(display_);
        }
      }
      display_ = EGL_NO_DISPLAY;
      custom_luid_display_ = false;
    }
  } else {
    surface_ = EGL_NO_SURFACE;
    if (release_context) {
      context_ = EGL_NO_CONTEXT;
      config_ = nullptr;
      texture_ = 0;
      custom_luid_display_ = false;
      registered_default_display_ref_ = false;
    }
  }

  internal_d3d_11_texture_2D_.Reset();
  d3d_11_texture_2D_.Reset();
  internal_handle_ = nullptr;
  handle_ = nullptr;

  if (release_context) {
    copy_sync_query_.Reset();
    d3d_11_device_context_.Reset();
    d3d_11_device_.Reset();
  }
}

bool ANGLESurfaceManager::CreateD3DTexture() {
  if (d3d_11_device_ != nullptr &&
      FAILED(d3d_11_device_->GetDeviceRemovedReason())) {
    copy_sync_query_.Reset();
    d3d_11_device_context_.Reset();
    d3d_11_device_.Reset();
  }

  if (d3d_11_device_ == nullptr) {
    // NOTE: Not enabling Feature Level 12. It crashes directly on Windows 7.
    const auto feature_levels = {
        D3D_FEATURE_LEVEL_11_0,
        D3D_FEATURE_LEVEL_10_1,
        D3D_FEATURE_LEVEL_10_0,
        D3D_FEATURE_LEVEL_9_3,
    };

    Microsoft::WRL::ComPtr<IDXGIAdapter> matched_adapter;
    D3D_DRIVER_TYPE driver_type = D3D_DRIVER_TYPE_HARDWARE;
    using_custom_adapter_ = false;

    if (!preferred_adapter_.empty()) {
      const std::wstring target_w = ToLowerWide(Utf8ToWide(preferred_adapter_));
      Microsoft::WRL::ComPtr<IDXGIFactory1> factory;
      if (SUCCEEDED(::CreateDXGIFactory1(
              __uuidof(IDXGIFactory1),
              reinterpret_cast<void**>(factory.GetAddressOf()))) &&
          !target_w.empty()) {
        Microsoft::WRL::ComPtr<IDXGIAdapter1> fallback_sub;
        for (UINT i = 0;; ++i) {
          Microsoft::WRL::ComPtr<IDXGIAdapter1> cand;
          if (factory->EnumAdapters1(i, cand.GetAddressOf()) ==
              DXGI_ERROR_NOT_FOUND) {
            break;
          }
          DXGI_ADAPTER_DESC1 desc = {};
          if (SUCCEEDED(cand->GetDesc1(&desc))) {
            const std::wstring desc_w = ToLowerWide(desc.Description);
            if (desc_w == target_w) {
              matched_adapter = cand;
              break;
            }
            if (fallback_sub == nullptr &&
                desc_w.find(target_w) != std::wstring::npos) {
              fallback_sub = cand;
            }
          }
        }
        if (matched_adapter == nullptr && fallback_sub != nullptr) {
          matched_adapter = fallback_sub;
        }
      }
      if (matched_adapter != nullptr) {
        driver_type = D3D_DRIVER_TYPE_UNKNOWN;
        using_custom_adapter_ = true;
      }
    }

    if (matched_adapter == nullptr) {
      if (Utils::IsWindows10RTMOrGreater()) {
        driver_type = D3D_DRIVER_TYPE_HARDWARE;
      } else {
        Microsoft::WRL::ComPtr<IDXGIFactory> dxgi;
        if (SUCCEEDED(::CreateDXGIFactory(
                __uuidof(IDXGIFactory),
                reinterpret_cast<void**>(dxgi.GetAddressOf()))) &&
            dxgi != nullptr) {
          dxgi->EnumAdapters(0, matched_adapter.GetAddressOf());
          if (matched_adapter != nullptr) {
            driver_type = D3D_DRIVER_TYPE_UNKNOWN;
          }
        }
      }
    }

    HRESULT hr = ::D3D11CreateDevice(
        matched_adapter.Get(), driver_type, 0, 0, feature_levels.begin(),
        static_cast<UINT>(feature_levels.size()), D3D11_SDK_VERSION,
        d3d_11_device_.GetAddressOf(), 0, d3d_11_device_context_.GetAddressOf());
    if (FAILED(hr) && using_custom_adapter_) {
      using_custom_adapter_ = false;
      d3d_11_device_.Reset();
      d3d_11_device_context_.Reset();
      hr = ::D3D11CreateDevice(
          nullptr, D3D_DRIVER_TYPE_HARDWARE, 0, 0, feature_levels.begin(),
          static_cast<UINT>(feature_levels.size()), D3D11_SDK_VERSION,
          d3d_11_device_.GetAddressOf(), 0,
          d3d_11_device_context_.GetAddressOf());
    }
    CHECK_HRESULT("D3D11CreateDevice");
  }

  Microsoft::WRL::ComPtr<IDXGIDevice> dxgi_device;
  const HRESULT dxgi_device_success = d3d_11_device_.As(&dxgi_device);
  if (SUCCEEDED(dxgi_device_success) && dxgi_device != nullptr) {
    dxgi_device->SetGPUThreadPriority(5);  // Must be in interval [-7, 7].
  }

  if (copy_sync_query_ == nullptr) {
    D3D11_QUERY_DESC query_desc = {};
    query_desc.Query = D3D11_QUERY_EVENT;
    d3d_11_device_->CreateQuery(&query_desc, copy_sync_query_.GetAddressOf());
  }

  auto level = d3d_11_device_->GetFeatureLevel();
  std::cout << "media_kit: ANGLESurfaceManager: Direct3D Feature Level: "
            << (((unsigned)level) >> 12) << "_"
            << ((((unsigned)level) >> 8) & 0xf) << std::endl;

  auto d3d11_texture2D_desc = D3D11_TEXTURE2D_DESC{0};
  d3d11_texture2D_desc.Width = width_;
  d3d11_texture2D_desc.Height = height_;
  d3d11_texture2D_desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
  d3d11_texture2D_desc.MipLevels = 1;
  d3d11_texture2D_desc.ArraySize = 1;
  d3d11_texture2D_desc.SampleDesc.Count = 1;
  d3d11_texture2D_desc.SampleDesc.Quality = 0;
  d3d11_texture2D_desc.Usage = D3D11_USAGE_DEFAULT;
  d3d11_texture2D_desc.BindFlags =
      D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
  d3d11_texture2D_desc.CPUAccessFlags = 0;
  d3d11_texture2D_desc.MiscFlags = D3D11_RESOURCE_MISC_SHARED;

  internal_d3d_11_texture_2D_.Reset();
  d3d_11_texture_2D_.Reset();
  internal_handle_ = nullptr;
  handle_ = nullptr;

  // Internal.
  HRESULT hr = d3d_11_device_->CreateTexture2D(
      &d3d11_texture2D_desc, nullptr, internal_d3d_11_texture_2D_.GetAddressOf());
  CHECK_HRESULT("ID3D11Device::CreateTexture2D");
  Microsoft::WRL::ComPtr<IDXGIResource> resource;
  hr = internal_d3d_11_texture_2D_.As(&resource);
  CHECK_HRESULT("ID3D11Texture2D::As");
  hr = resource->GetSharedHandle(&internal_handle_);
  CHECK_HRESULT("IDXGIResource::GetSharedHandle");

  // External.
  hr = d3d_11_device_->CreateTexture2D(
      &d3d11_texture2D_desc, nullptr, d3d_11_texture_2D_.GetAddressOf());
  CHECK_HRESULT("ID3D11Device::CreateTexture2D");
  resource.Reset();
  hr = d3d_11_texture_2D_.As(&resource);
  CHECK_HRESULT("ID3D11Texture2D::As");
  hr = resource->GetSharedHandle(&handle_);
  CHECK_HRESULT("IDXGIResource::GetSharedHandle");

  return true;
}

bool ANGLESurfaceManager::CreateEGLDisplay() {
  if (display_ == EGL_NO_DISPLAY) {
    auto eglGetPlatformDisplayEXT =
        reinterpret_cast<PFNEGLGETPLATFORMDISPLAYEXTPROC>(
            eglGetProcAddress("eglGetPlatformDisplayEXT"));
    if (!eglGetPlatformDisplayEXT) {
      FAIL("eglGetProcAddress");
    }

#ifdef EGL_PLATFORM_ANGLE_D3D_LUID_HIGH_ANGLE
    if (using_custom_adapter_ && d3d_11_device_ != nullptr) {
      const char* client_exts = eglQueryString(EGL_NO_DISPLAY, EGL_EXTENSIONS);
      if (client_exts != nullptr &&
          std::strstr(client_exts, "EGL_ANGLE_platform_angle_d3d_luid") !=
              nullptr) {
        Microsoft::WRL::ComPtr<IDXGIDevice> dxgi_dev;
        Microsoft::WRL::ComPtr<IDXGIAdapter> dxgi_adapter;
        DXGI_ADAPTER_DESC adapter_desc = {};
        if (SUCCEEDED(d3d_11_device_.As(&dxgi_dev)) &&
            SUCCEEDED(dxgi_dev->GetAdapter(dxgi_adapter.GetAddressOf())) &&
            SUCCEEDED(dxgi_adapter->GetDesc(&adapter_desc))) {
          const EGLint luid_attrs[] = {
              EGL_PLATFORM_ANGLE_TYPE_ANGLE,
              EGL_PLATFORM_ANGLE_TYPE_D3D11_ANGLE,
              EGL_PLATFORM_ANGLE_D3D_LUID_HIGH_ANGLE,
              static_cast<EGLint>(adapter_desc.AdapterLuid.HighPart),
              EGL_PLATFORM_ANGLE_D3D_LUID_LOW_ANGLE,
              static_cast<EGLint>(adapter_desc.AdapterLuid.LowPart),
              EGL_PLATFORM_ANGLE_ENABLE_AUTOMATIC_TRIM_ANGLE,
              EGL_TRUE,
              EGL_NONE,
          };
          display_ = eglGetPlatformDisplayEXT(EGL_PLATFORM_ANGLE_ANGLE,
                                              EGL_DEFAULT_DISPLAY, luid_attrs);
          if (display_ != EGL_NO_DISPLAY &&
              eglInitialize(display_, nullptr, nullptr) == EGL_TRUE) {
            custom_luid_display_ = true;
            return true;
          }
          display_ = EGL_NO_DISPLAY;
        }
      }
    }
#endif

    const EGLint* attribute_sets[] = {
        kD3D11DisplayAttributes,
        kD3D11_9_3DisplayAttributes,
        kD3D9DisplayAttributes,
        kWarpDisplayAttributes,
    };
    for (const EGLint* attrs : attribute_sets) {
      display_ = eglGetPlatformDisplayEXT(EGL_PLATFORM_ANGLE_ANGLE,
                                          EGL_DEFAULT_DISPLAY, attrs);
      if (display_ != EGL_NO_DISPLAY &&
          eglInitialize(display_, nullptr, nullptr) == EGL_TRUE) {
        custom_luid_display_ = false;
        if (!registered_default_display_ref_) {
          ++default_display_instance_count_;
          registered_default_display_ref_ = true;
        }
        return true;
      }
      display_ = EGL_NO_DISPLAY;
    }
    FAIL("eglGetPlatformDisplayEXT");
  }
  return true;
}

bool ANGLESurfaceManager::CreateAndBindEGLSurface() {
  // Do not create |context_| again, likely due to |Resize|.
  if (context_ == EGL_NO_CONTEXT) {
    auto count = 0;
    auto result = eglChooseConfig(display_, kEGLConfigurationAttributes,
                                  &config_, 1, &count);
    if (result == EGL_FALSE || count == 0) {
      FAIL("eglChooseConfig");
    }
    context_ = eglCreateContext(display_, config_, EGL_NO_CONTEXT,
                                kEGLContextAttributes);
    if (context_ == EGL_NO_CONTEXT) {
      FAIL("eglCreateContext");
    }
  }
  EGLint buffer_attributes[] = {
      EGL_WIDTH,          width_,         EGL_HEIGHT,         height_,
      EGL_TEXTURE_TARGET, EGL_TEXTURE_2D, EGL_TEXTURE_FORMAT, EGL_TEXTURE_RGBA,
      EGL_NONE,
  };
  surface_ = eglCreatePbufferFromClientBuffer(
      display_, EGL_D3D_TEXTURE_2D_SHARE_HANDLE_ANGLE, internal_handle_,
      config_, buffer_attributes);
  if (surface_ == EGL_NO_SURFACE) {
    FAIL("eglCreatePbufferFromClientBuffer");
  }
  if (!MakeCurrent(true)) {
    eglDestroySurface(display_, surface_);
    surface_ = EGL_NO_SURFACE;
    FAIL("eglMakeCurrent");
  }
  if (texture_ == 0) {
    glGenTextures(1, &texture_);
  }
  glBindTexture(GL_TEXTURE_2D, texture_);
  if (eglBindTexImage(display_, surface_, EGL_BACK_BUFFER) == EGL_FALSE) {
    glBindTexture(GL_TEXTURE_2D, 0);
    MakeCurrent(false);
    eglDestroySurface(display_, surface_);
    surface_ = EGL_NO_SURFACE;
    FAIL("eglBindTexImage");
  }
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  glBindTexture(GL_TEXTURE_2D, 0);
  MakeCurrent(false);
  return true;
}
