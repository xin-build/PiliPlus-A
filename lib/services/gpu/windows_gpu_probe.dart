import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// Raw Windows GPU adapter info obtained via DXGI and Display Class registry.
class WindowsRawGpuInfo {
  final String name;
  final int vendorId;
  final int deviceId;
  final int dedicatedVideoMemory;
  final int flags;
  final String driverVersion;
  final String pnpDeviceId;

  const WindowsRawGpuInfo({
    required this.name,
    required this.vendorId,
    required this.deviceId,
    required this.dedicatedVideoMemory,
    required this.flags,
    required this.driverVersion,
    required this.pnpDeviceId,
  });

  bool get isSoftwareAdapter => (flags & 0x2) != 0;
}

typedef _CreateDXGIFactory1Native = Int32 Function(
  Pointer<Uint8> riid,
  Pointer<Pointer<Void>> ppFactory,
);
typedef _CreateDXGIFactory1Dart = int Function(
  Pointer<Uint8> riid,
  Pointer<Pointer<Void>> ppFactory,
);

typedef _IUnknownReleaseNative = Uint32 Function(Pointer<Void> self);
typedef _IUnknownReleaseDart = int Function(Pointer<Void> self);

typedef _EnumAdapters1Native = Int32 Function(
  Pointer<Void> self,
  Uint32 adapter,
  Pointer<Pointer<Void>> ppAdapter,
);
typedef _EnumAdapters1Dart = int Function(
  Pointer<Void> self,
  int adapter,
  Pointer<Pointer<Void>> ppAdapter,
);

typedef _GetDesc1Native = Int32 Function(
  Pointer<Void> self,
  Pointer<Uint8> pDesc,
);
typedef _GetDesc1Dart = int Function(
  Pointer<Void> self,
  Pointer<Uint8> pDesc,
);

typedef _RegOpenKeyExWNative = Int32 Function(
  IntPtr hKey,
  Pointer<Utf16> lpSubKey,
  Uint32 ulOptions,
  Uint32 samDesired,
  Pointer<IntPtr> phkResult,
);
typedef _RegOpenKeyExWDart = int Function(
  int hKey,
  Pointer<Utf16> lpSubKey,
  int ulOptions,
  int samDesired,
  Pointer<IntPtr> phkResult,
);

typedef _RegCreateKeyExWNative = Int32 Function(
  IntPtr hKey,
  Pointer<Utf16> lpSubKey,
  Uint32 reserved,
  Pointer<Utf16> lpClass,
  Uint32 dwOptions,
  Uint32 samDesired,
  Pointer<Void> lpSecurityAttributes,
  Pointer<IntPtr> phkResult,
  Pointer<Uint32> lpdwDisposition,
);
typedef _RegCreateKeyExWDart = int Function(
  int hKey,
  Pointer<Utf16> lpSubKey,
  int reserved,
  Pointer<Utf16> lpClass,
  int dwOptions,
  int samDesired,
  Pointer<Void> lpSecurityAttributes,
  Pointer<IntPtr> phkResult,
  Pointer<Uint32> lpdwDisposition,
);

typedef _RegQueryValueExWNative = Int32 Function(
  IntPtr hKey,
  Pointer<Utf16> lpValueName,
  Pointer<Uint32> lpReserved,
  Pointer<Uint32> lpType,
  Pointer<Uint8> lpData,
  Pointer<Uint32> lpcbData,
);
typedef _RegQueryValueExWDart = int Function(
  int hKey,
  Pointer<Utf16> lpValueName,
  Pointer<Uint32> lpReserved,
  Pointer<Uint32> lpType,
  Pointer<Uint8> lpData,
  Pointer<Uint32> lpcbData,
);

typedef _RegSetValueExWNative = Int32 Function(
  IntPtr hKey,
  Pointer<Utf16> lpValueName,
  Uint32 reserved,
  Uint32 dwType,
  Pointer<Uint8> lpData,
  Uint32 cbData,
);
typedef _RegSetValueExWDart = int Function(
  int hKey,
  Pointer<Utf16> lpValueName,
  int reserved,
  int dwType,
  Pointer<Uint8> lpData,
  int cbData,
);

typedef _RegDeleteValueWNative = Int32 Function(
  IntPtr hKey,
  Pointer<Utf16> lpValueName,
);
typedef _RegDeleteValueWDart = int Function(
  int hKey,
  Pointer<Utf16> lpValueName,
);

typedef _RegEnumKeyExWNative = Int32 Function(
  IntPtr hKey,
  Uint32 dwIndex,
  Pointer<Utf16> lpName,
  Pointer<Uint32> lpcchName,
  Pointer<Uint32> lpReserved,
  Pointer<Utf16> lpClass,
  Pointer<Uint32> lpcchClass,
  Pointer<Uint64> lpftLastWriteTime,
);
typedef _RegEnumKeyExWDart = int Function(
  int hKey,
  int dwIndex,
  Pointer<Utf16> lpName,
  Pointer<Uint32> lpcchName,
  Pointer<Uint32> lpReserved,
  Pointer<Utf16> lpClass,
  Pointer<Uint32> lpcchClass,
  Pointer<Uint64> lpftLastWriteTime,
);

typedef _RegCloseKeyNative = Int32 Function(IntPtr hKey);
typedef _RegCloseKeyDart = int Function(int hKey);

/// Fast Win32 FFI helpers for GPU enumeration (DXGI) and OS GPU preference sync (Advapi32).
abstract final class WindowsGpuProbe {
  static const int _errorSuccess = 0;
  static const int _errorFileNotFound = 2;
  static const int _errorNoMoreItems = 259;

  // Win64 HKEY pseudo-handles must be sign-extended from 32-bit LONG constants.
  static final int _hkeyCurrentUser = 0x80000001.toSigned(32);
  static final int _hkeyLocalMachine = 0x80000002.toSigned(32);

  static const int _keyRead = 0x20019;
  static const int _keyWrite = 0x20006;
  static const int _regSz = 1;
  static const int _regBinary = 3;
  static const int _regDword = 4;
  static const int _regQword = 11;

  static const String _displayClassKey =
      r'SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}';
  static const String _gpuPrefSubKey =
      r'Software\Microsoft\DirectX\UserGpuPreferences';

  // IID_IDXGIFactory1: {770aae78-f26f-4dba-a829-253c83d1b387}
  static const List<int> _iidIDXGIFactory1 = [
    0x78, 0xae, 0x0a, 0x77, // Data1 (LE)
    0x6f, 0xf2, // Data2 (LE)
    0xba, 0x4d, // Data3 (LE)
    0xa8, 0x29, 0x25, 0x3c, 0x83, 0xd1, 0xb3, 0x87, // Data4
  ];

  // Expected sizeof(DXGI_ADAPTER_DESC1) on 64-bit Windows is 312 bytes.
  static const int _desc1Size = 312;

  /// Enumerate Windows GPU adapters using DXGI (`IDXGIFactory1::EnumAdapters1`)
  /// enriched with Display Class registry metadata (driver version & VRAM).
  /// Safe to call from a background isolate.
  static List<WindowsRawGpuInfo> enumerateAdapters() {
    if (!Platform.isWindows || sizeOf<IntPtr>() != 8) {
      return const [];
    }

    final registryMeta = _readDisplayClassMetadata();
    final List<WindowsRawGpuInfo> result = [];

    try {
      final dxgi = DynamicLibrary.open('dxgi.dll');
      final createFactory = dxgi.lookupFunction<_CreateDXGIFactory1Native,
          _CreateDXGIFactory1Dart>('CreateDXGIFactory1');

      using((arena) {
        final riidPtr = arena<Uint8>(16);
        riidPtr.asTypedList(16).setAll(0, _iidIDXGIFactory1);

        final factoryOut = arena<Pointer<Void>>();
        final hr = createFactory(riidPtr, factoryOut);
        if (hr < 0 || factoryOut.value == nullptr) {
          return;
        }

        final factory = factoryOut.value;
        try {
          final factoryVtable = factory.cast<Pointer<Pointer<Void>>>().value;
          final enumAdapters1 = factoryVtable[12]
              .cast<NativeFunction<_EnumAdapters1Native>>()
              .asFunction<_EnumAdapters1Dart>();

          final adapterOut = arena<Pointer<Void>>();
          final descBuf = arena<Uint8>(_desc1Size);

          for (int i = 0; i < 32; i++) {
            adapterOut.value = nullptr;
            final enumHr = enumAdapters1(factory, i, adapterOut);
            if (enumHr < 0 || adapterOut.value == nullptr) {
              break;
            }

            final adapter = adapterOut.value;
            try {
              final adapterVtable =
                  adapter.cast<Pointer<Pointer<Void>>>().value;
              final getDesc1 = adapterVtable[10]
                  .cast<NativeFunction<_GetDesc1Native>>()
                  .asFunction<_GetDesc1Dart>();

              descBuf.asTypedList(_desc1Size).fillRange(0, _desc1Size, 0);
              if (getDesc1(adapter, descBuf) >= 0) {
                final rawBytes = descBuf.asTypedList(_desc1Size);
                final byteData = rawBytes.buffer.asByteData(
                  rawBytes.offsetInBytes,
                  _desc1Size,
                );

                final name = _decodeUtf16Z(descBuf.cast<Uint16>(), 128);
                if (name.isEmpty) continue;

                final vendorId = byteData.getUint32(256, Endian.little);
                final deviceId = byteData.getUint32(260, Endian.little);
                final dedicatedVram = byteData.getUint64(272, Endian.little);
                final flags = byteData.getUint32(304, Endian.little);

                final meta = _matchMetadata(
                  registryMeta,
                  name: name,
                  vendorId: vendorId,
                  deviceId: deviceId,
                );
                final bestVram = (meta?.qwMemorySize ?? 0) > dedicatedVram
                    ? meta!.qwMemorySize
                    : dedicatedVram;
                final pnp = meta?.matchingDeviceId.isNotEmpty == true
                    ? meta!.matchingDeviceId
                    : (vendorId > 0
                          ? 'PCI\\VEN_${vendorId.toRadixString(16).padLeft(4, '0').toUpperCase()}&DEV_${deviceId.toRadixString(16).padLeft(4, '0').toUpperCase()}'
                          : '');

                result.add(
                  WindowsRawGpuInfo(
                    name: name,
                    vendorId: vendorId,
                    deviceId: deviceId,
                    dedicatedVideoMemory: bestVram,
                    flags: flags,
                    driverVersion: meta?.driverVersion ?? '',
                    pnpDeviceId: pnp,
                  ),
                );
              }
            } finally {
              _releaseCom(adapter);
            }
          }
        } finally {
          _releaseCom(factory);
        }
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('WindowsGpuProbe.enumerateAdapters error: $e');
      }
    }

    return result;
  }

  /// Reads/updates `HKCU\Software\Microsoft\DirectX\UserGpuPreferences` directly
  /// via Advapi32 without spawning `reg.exe`. No-ops when already in sync.
  static bool syncDirectXUserGpuPreference(String exePath, String? prefValue) {
    if (!Platform.isWindows || exePath.isEmpty) return false;
    try {
      final advapi = _Advapi32.open();
      if (advapi == null) return false;

      return using((arena) {
        final subKeyPtr = _gpuPrefSubKey.toNativeUtf16(allocator: arena);
        final valueNamePtr = exePath.toNativeUtf16(allocator: arena);
        final hKeyPtr = arena<IntPtr>();

        if (prefValue == null) {
          final openRc = advapi.regOpenKeyExW(
            _hkeyCurrentUser,
            subKeyPtr,
            0,
            _keyRead | _keyWrite,
            hKeyPtr,
          );
          if (openRc == _errorFileNotFound) {
            // Absent already matches 'auto'.
            return true;
          }
          if (openRc != _errorSuccess) {
            return false;
          }
          final hKey = hKeyPtr.value;
          try {
            final existing = advapi.queryString(hKey, valueNamePtr, arena);
            if (existing == null) {
              return true;
            }
            final delRc = advapi.regDeleteValueW(hKey, valueNamePtr);
            return delRc == _errorSuccess || delRc == _errorFileNotFound;
          } finally {
            advapi.regCloseKey(hKey);
          }
        } else {
          final createRc = advapi.regCreateKeyExW(
            _hkeyCurrentUser,
            subKeyPtr,
            0,
            nullptr,
            0,
            _keyRead | _keyWrite,
            nullptr,
            hKeyPtr,
            nullptr,
          );
          if (createRc != _errorSuccess) {
            return false;
          }
          final hKey = hKeyPtr.value;
          try {
            final existing = advapi.queryString(hKey, valueNamePtr, arena);
            if (existing == prefValue) {
              return true;
            }
            final dataPtr = prefValue.toNativeUtf16(allocator: arena);
            final cbData = (prefValue.length + 1) * 2;
            final setRc = advapi.regSetValueExW(
              hKey,
              valueNamePtr,
              0,
              _regSz,
              dataPtr.cast<Uint8>(),
              cbData,
            );
            return setRc == _errorSuccess;
          } finally {
            advapi.regCloseKey(hKey);
          }
        }
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('syncDirectXUserGpuPreference FFI error: $e');
      }
      return false;
    }
  }

  static void _releaseCom(Pointer<Void> unknown) {
    if (unknown == nullptr) return;
    final vtable = unknown.cast<Pointer<Pointer<Void>>>().value;
    final release = vtable[2]
        .cast<NativeFunction<_IUnknownReleaseNative>>()
        .asFunction<_IUnknownReleaseDart>();
    release(unknown);
  }

  static String _decodeUtf16Z(Pointer<Uint16> ptr, int maxCodeUnits) {
    final list = ptr.asTypedList(maxCodeUnits);
    int len = 0;
    while (len < maxCodeUnits && list[len] != 0) {
      len++;
    }
    return String.fromCharCodes(list.sublist(0, len)).trim();
  }

  static _DisplayClassMeta? _matchMetadata(
    List<_DisplayClassMeta> items, {
    required String name,
    required int vendorId,
    required int deviceId,
  }) {
    if (items.isEmpty) return null;
    if (vendorId > 0 && deviceId > 0) {
      final venHex = 'ven_${vendorId.toRadixString(16).padLeft(4, '0')}';
      final devHex = 'dev_${deviceId.toRadixString(16).padLeft(4, '0')}';
      for (final item in items) {
        final id = item.matchingDeviceId.toLowerCase();
        if (id.contains(venHex) && id.contains(devHex)) {
          return item;
        }
      }
    }
    final target = name.toLowerCase();
    for (final item in items) {
      final desc = item.driverDesc.toLowerCase();
      if (desc == target || desc.contains(target) || target.contains(desc)) {
        return item;
      }
    }
    return null;
  }

  static List<_DisplayClassMeta> _readDisplayClassMetadata() {
    final List<_DisplayClassMeta> items = [];
    final advapi = _Advapi32.open();
    if (advapi == null) return items;

    using((arena) {
      final rootSubKey = _displayClassKey.toNativeUtf16(allocator: arena);
      final rootHKeyPtr = arena<IntPtr>();
      if (advapi.regOpenKeyExW(
            _hkeyLocalMachine,
            rootSubKey,
            0,
            _keyRead,
            rootHKeyPtr,
          ) !=
          _errorSuccess) {
        return;
      }
      final rootHKey = rootHKeyPtr.value;
      try {
        final subNameBuf = arena<Uint16>(256).cast<Utf16>();
        final subNameLen = arena<Uint32>();
        final childHKeyPtr = arena<IntPtr>();
        final descName = 'DriverDesc'.toNativeUtf16(allocator: arena);
        final verName = 'DriverVersion'.toNativeUtf16(allocator: arena);
        final matchName = 'MatchingDeviceId'.toNativeUtf16(allocator: arena);
        final qwMemName = 'HardwareInformation.qwMemorySize'.toNativeUtf16(
          allocator: arena,
        );

        for (int idx = 0; idx < 64; idx++) {
          subNameLen.value = 256;
          final enumRc = advapi.regEnumKeyExW(
            rootHKey,
            idx,
            subNameBuf,
            subNameLen,
            nullptr,
            nullptr,
            nullptr,
            nullptr,
          );
          if (enumRc == _errorNoMoreItems) break;
          if (enumRc != _errorSuccess) continue;

          final subName = _decodeUtf16Z(
            subNameBuf.cast<Uint16>(),
            subNameLen.value,
          );
          if (!subName.startsWith('0')) continue;

          if (advapi.regOpenKeyExW(
                rootHKey,
                subNameBuf,
                0,
                _keyRead,
                childHKeyPtr,
              ) !=
              _errorSuccess) {
            continue;
          }
          final childHKey = childHKeyPtr.value;
          try {
            final desc = advapi.queryString(childHKey, descName, arena) ?? '';
            if (desc.isEmpty) continue;
            final ver = advapi.queryString(childHKey, verName, arena) ?? '';
            final matchId =
                advapi.queryString(childHKey, matchName, arena) ?? '';
            final qwMem = advapi.queryInt(childHKey, qwMemName, arena) ?? 0;

            items.add(
              _DisplayClassMeta(
                driverDesc: desc,
                driverVersion: ver,
                matchingDeviceId: matchId,
                qwMemorySize: qwMem,
              ),
            );
          } finally {
            advapi.regCloseKey(childHKey);
          }
        }
      } finally {
        advapi.regCloseKey(rootHKey);
      }
    });

    return items;
  }
}

class _DisplayClassMeta {
  final String driverDesc;
  final String driverVersion;
  final String matchingDeviceId;
  final int qwMemorySize;

  const _DisplayClassMeta({
    required this.driverDesc,
    required this.driverVersion,
    required this.matchingDeviceId,
    required this.qwMemorySize,
  });
}

class _Advapi32 {
  _Advapi32._(DynamicLibrary lib)
    : regOpenKeyExW = lib.lookupFunction<_RegOpenKeyExWNative, _RegOpenKeyExWDart>(
        'RegOpenKeyExW',
      ),
      regCreateKeyExW =
          lib.lookupFunction<_RegCreateKeyExWNative, _RegCreateKeyExWDart>(
            'RegCreateKeyExW',
          ),
      regQueryValueExW =
          lib.lookupFunction<_RegQueryValueExWNative, _RegQueryValueExWDart>(
            'RegQueryValueExW',
          ),
      regSetValueExW =
          lib.lookupFunction<_RegSetValueExWNative, _RegSetValueExWDart>(
            'RegSetValueExW',
          ),
      regDeleteValueW =
          lib.lookupFunction<_RegDeleteValueWNative, _RegDeleteValueWDart>(
            'RegDeleteValueW',
          ),
      regEnumKeyExW =
          lib.lookupFunction<_RegEnumKeyExWNative, _RegEnumKeyExWDart>(
            'RegEnumKeyExW',
          ),
      regCloseKey = lib.lookupFunction<_RegCloseKeyNative, _RegCloseKeyDart>(
        'RegCloseKey',
      );

  static _Advapi32? open() {
    try {
      return _Advapi32._(DynamicLibrary.open('advapi32.dll'));
    } catch (_) {
      return null;
    }
  }

  final _RegOpenKeyExWDart regOpenKeyExW;
  final _RegCreateKeyExWDart regCreateKeyExW;
  final _RegQueryValueExWDart regQueryValueExW;
  final _RegSetValueExWDart regSetValueExW;
  final _RegDeleteValueWDart regDeleteValueW;
  final _RegEnumKeyExWDart regEnumKeyExW;
  final _RegCloseKeyDart regCloseKey;

  String? queryString(int hKey, Pointer<Utf16> valueName, Arena arena) {
    final typePtr = arena<Uint32>();
    final sizePtr = arena<Uint32>();
    final rc1 = regQueryValueExW(
      hKey,
      valueName,
      nullptr,
      typePtr,
      nullptr,
      sizePtr,
    );
    if (rc1 != WindowsGpuProbe._errorSuccess || sizePtr.value <= 0) {
      return null;
    }
    if (typePtr.value != WindowsGpuProbe._regSz) {
      return null;
    }
    final buf = arena<Uint8>(sizePtr.value);
    final rc2 = regQueryValueExW(
      hKey,
      valueName,
      nullptr,
      typePtr,
      buf,
      sizePtr,
    );
    if (rc2 != WindowsGpuProbe._errorSuccess) {
      return null;
    }
    return WindowsGpuProbe._decodeUtf16Z(
      buf.cast<Uint16>(),
      sizePtr.value ~/ 2,
    );
  }

  int? queryInt(int hKey, Pointer<Utf16> valueName, Arena arena) {
    final typePtr = arena<Uint32>();
    final sizePtr = arena<Uint32>()..value = 8;
    final buf = arena<Uint8>(8);
    final rc = regQueryValueExW(
      hKey,
      valueName,
      nullptr,
      typePtr,
      buf,
      sizePtr,
    );
    if (rc != WindowsGpuProbe._errorSuccess) {
      return null;
    }
    final bytes = buf.asTypedList(8);
    final bd = bytes.buffer.asByteData(bytes.offsetInBytes, 8);
    if ((typePtr.value == WindowsGpuProbe._regQword ||
            typePtr.value == WindowsGpuProbe._regBinary) &&
        sizePtr.value >= 8) {
      return bd.getUint64(0, Endian.little);
    }
    if ((typePtr.value == WindowsGpuProbe._regDword ||
            typePtr.value == WindowsGpuProbe._regBinary) &&
        sizePtr.value >= 4) {
      return bd.getUint32(0, Endian.little);
    }
    return null;
  }
}
