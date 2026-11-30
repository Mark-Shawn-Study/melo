import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 设备信息页的一条键值对。
class DeviceInfoEntry {
  const DeviceInfoEntry({required this.label, required this.value});

  final String label;
  final String value;
}

/// 音频输出设备分类，文案与 PixelPlayer 保持一致。
enum AudioOutputCategory {
  builtIn('内置输出'),
  bluetooth('蓝牙音频'),
  usb('USB 音频'),
  wired('有线音频'),
  digital('数字输出'),
  other('其他输出');

  const AudioOutputCategory(this.label);

  final String label;
}

/// 一条检测到的音频输出路由。
class AudioOutputRoute {
  const AudioOutputRoute({required this.name, required this.category});

  final String name;
  final AudioOutputCategory category;
}

/// 播放路径：系统音频输出能力与内存占用。
class PlaybackPathInfo {
  const PlaybackPathInfo({
    this.sampleRateHz,
    this.framesPerBuffer,
    this.pcmFloatSupported,
    this.lowLatencySupported,
    this.proAudioSupported,
    this.offloadFormats = const [],
    this.outputs = const [],
    this.availableRamBytes,
    this.totalRamBytes,
    this.engineVersion,
  });

  final int? sampleRateHz;
  final int? framesPerBuffer;
  final bool? pcmFloatSupported;
  final bool? lowLatencySupported;
  final bool? proAudioSupported;
  final List<String> offloadFormats;
  final List<AudioOutputRoute> outputs;
  final int? availableRamBytes;
  final int? totalRamBytes;
  final String? engineVersion;
}

/// 设备页展示所需的完整快照。
class DeviceSnapshot {
  const DeviceSnapshot({required this.deviceInfo, this.playback});

  final List<DeviceInfoEntry> deviceInfo;
  final PlaybackPathInfo? playback;

  /// 非 Android 平台或原生通道不可用时的兜底信息。
  factory DeviceSnapshot.fallback() {
    return DeviceSnapshot(
      deviceInfo: [
        DeviceInfoEntry(
          label: '系统',
          value: _platformName(Platform.operatingSystem),
        ),
        DeviceInfoEntry(label: '版本', value: Platform.operatingSystemVersion),
        DeviceInfoEntry(label: '主机名', value: Platform.localHostname),
      ],
    );
  }

  factory DeviceSnapshot.fromChannel(Map<Object?, Object?> raw) {
    final entries = <DeviceInfoEntry>[];
    final deviceRaw = raw['device'];
    if (deviceRaw is Map) {
      for (final entry in deviceRaw.entries) {
        final label = _deviceInfoLabels[entry.key?.toString()];
        if (label == null) {
          continue;
        }
        entries.add(
          DeviceInfoEntry(
            label: label,
            value: entry.value?.toString().isNotEmpty == true
                ? entry.value.toString()
                : '--',
          ),
        );
      }
    }

    return DeviceSnapshot(
      deviceInfo: entries.isEmpty
          ? DeviceSnapshot.fallback().deviceInfo
          : entries,
      playback: _parsePlayback(raw['playback']),
    );
  }

  static PlaybackPathInfo? _parsePlayback(Object? raw) {
    if (raw is! Map) {
      return null;
    }

    final formats = <String>[];
    final rawFormats = raw['offloadFormats'];
    if (rawFormats is List) {
      for (final format in rawFormats) {
        final label = format?.toString();
        if (label != null && label.isNotEmpty) {
          formats.add(label);
        }
      }
    }

    final outputs = <AudioOutputRoute>[];
    final rawOutputs = raw['outputs'];
    if (rawOutputs is List) {
      for (final output in rawOutputs) {
        if (output is! Map) {
          continue;
        }
        outputs.add(
          AudioOutputRoute(
            name: output['name']?.toString() ?? '',
            category: _outputCategory(output['category']?.toString()),
          ),
        );
      }
    }

    return PlaybackPathInfo(
      sampleRateHz: _asInt(raw['sampleRate']),
      framesPerBuffer: _asInt(raw['framesPerBuffer']),
      pcmFloatSupported: _asBool(raw['pcmFloatSupported']),
      lowLatencySupported: _asBool(raw['lowLatencySupported']),
      proAudioSupported: _asBool(raw['proAudioSupported']),
      offloadFormats: formats,
      outputs: outputs,
      availableRamBytes: _asInt(raw['availableRamBytes']),
      totalRamBytes: _asInt(raw['totalRamBytes']),
      engineVersion: raw['engineVersion']?.toString(),
    );
  }
}

/// 采集设备信息与播放路径的原生通道（仅 Android 实现）。
class DeviceInfoChannel {
  DeviceInfoChannel._();

  static final instance = DeviceInfoChannel._();

  static const _channel = MethodChannel('melo/device_info');

  Future<DeviceSnapshot> load() async {
    if (!Platform.isAndroid) {
      return DeviceSnapshot.fallback();
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getSnapshot',
      );
      if (raw == null) {
        return DeviceSnapshot.fallback();
      }
      return DeviceSnapshot.fromChannel(raw);
    } catch (_) {
      return DeviceSnapshot.fallback();
    }
  }
}

final deviceSnapshotProvider = FutureProvider<DeviceSnapshot>((ref) {
  return DeviceInfoChannel.instance.load();
});

const _deviceInfoLabels = <String, String>{
  'manufacturer': '制造商',
  'model': '型号',
  'brand': '品牌',
  'device': '设备',
  'androidVersion': 'Android 版本',
  'sdkVersion': 'SDK 版本',
  'hardware': '硬件',
};

AudioOutputCategory _outputCategory(String? value) {
  return switch (value) {
    'builtIn' => AudioOutputCategory.builtIn,
    'bluetooth' => AudioOutputCategory.bluetooth,
    'usb' => AudioOutputCategory.usb,
    'wired' => AudioOutputCategory.wired,
    'digital' => AudioOutputCategory.digital,
    _ => AudioOutputCategory.other,
  };
}

int? _asInt(Object? value) {
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse('$value');
}

bool? _asBool(Object? value) {
  if (value is bool) {
    return value;
  }
  return switch (value) {
    'true' => true,
    'false' => false,
    _ => null,
  };
}

String _platformName(String system) {
  return switch (system) {
    'android' => 'Android',
    'ios' => 'iOS',
    'windows' => 'Windows',
    'macos' => 'macOS',
    'linux' => 'Linux',
    _ => system,
  };
}
