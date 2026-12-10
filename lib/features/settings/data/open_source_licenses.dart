import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 一个开源依赖及其许可信息。
class OssLicensePackage {
  const OssLicensePackage({
    required this.package,
    required this.displayName,
    required this.licenseTypes,
    required this.licenseTexts,
  });

  /// pub 包名，例如 `just_audio`。
  final String package;

  /// 展示用名称，例如 `Just Audio`。
  final String displayName;

  /// 从许可原文中识别出的 SPDX 标识；无法识别时为空。
  final List<String> licenseTypes;

  /// 该依赖的许可原文，一个依赖可能包含多段许可。
  final List<String> licenseTexts;
}

/// 汇总 [LicenseRegistry] 中的许可条目，按包名归并。
///
/// Flutter 构建时会把各依赖的 LICENSE 收集进 NOTICES 资源，
/// 同一条目可能同时归属于多个包名，因此这里按包名重新分组。
final ossLicensesProvider = FutureProvider<List<OssLicensePackage>>((
  ref,
) async {
  final textsByPackage = <String, List<String>>{};

  await for (final entry in LicenseRegistry.licenses) {
    final text = entry.paragraphs
        .map((paragraph) => paragraph.text)
        .join('\n\n')
        .trim();
    if (text.isEmpty) {
      continue;
    }
    for (final package in entry.packages) {
      final texts = textsByPackage.putIfAbsent(package, () => <String>[]);
      // 不同条目偶尔会重复收录同一份许可，避免重复展示。
      if (!texts.contains(text)) {
        texts.add(text);
      }
    }
  }

  final packages = <OssLicensePackage>[];
  for (final entry in textsByPackage.entries) {
    final types = <String>[];
    for (final text in entry.value) {
      for (final type in _detectLicenseTypes(text)) {
        if (!types.contains(type)) {
          types.add(type);
        }
      }
    }
    packages.add(
      OssLicensePackage(
        package: entry.key,
        displayName: ossDisplayName(entry.key),
        licenseTypes: List.unmodifiable(types),
        licenseTexts: List.unmodifiable(entry.value),
      ),
    );
  }

  packages.sort((a, b) => a.package.compareTo(b.package));
  return packages;
});

/// 把包名转换成可读名称，例如 `audio_session` → `Audio Session`。
String ossDisplayName(String package) {
  final words = package.split('_').where((word) => word.isNotEmpty);
  return words
      .map((word) {
        final acronym = _acronyms[word];
        if (acronym != null) {
          return acronym;
        }
        if (word.length == 1) {
          return word.toUpperCase();
        }
        return word[0].toUpperCase() + word.substring(1);
      })
      .join(' ');
}

const _acronyms = <String, String>{
  'api': 'API',
  'ffi': 'FFI',
  'http': 'HTTP',
  'https': 'HTTPS',
  'id': 'ID',
  'jni': 'JNI',
  'json': 'JSON',
  'qr': 'QR',
  'svg': 'SVG',
  'ui': 'UI',
  'url': 'URL',
};

/// 从许可原文中识别 SPDX 标识。
///
/// 只做常见许可证的关键词匹配，用于列表上的标签展示；
/// 具体条款以详情页展示的许可原文为准。
List<String> _detectLicenseTypes(String text) {
  final types = <String>[];

  void add(String type) {
    if (!types.contains(type)) {
      types.add(type);
    }
  }

  final hasMpl = text.contains('Mozilla Public License');
  if (text.contains('Apache License') && text.contains('Version 2.0')) {
    add('Apache-2.0');
  }
  if (hasMpl) {
    add('MPL-2.0');
  }
  // MPL 2.0 的正文会提到 GNU GPL（次级许可条款），不能据此判定为 GPL。
  if (!hasMpl) {
    if (text.contains('GNU Lesser General Public License')) {
      add(text.contains('Version 3') ? 'LGPL-3.0' : 'LGPL-2.1');
    } else if (text.contains('GNU General Public License')) {
      add(text.contains('Version 3') ? 'GPL-3.0' : 'GPL-2.0');
    }
  }
  if (text.contains('Redistribution and use in source and binary forms')) {
    add(text.contains('Neither the name') ? 'BSD-3-Clause' : 'BSD-2-Clause');
  }
  if (text.contains(
    'Permission to use, copy, modify, and/or distribute this '
    'software',
  )) {
    add('ISC');
  }
  if (text.contains('Permission is hereby granted, free of charge')) {
    add('MIT');
  }
  if (text.contains(
    'free and unencumbered software released into the public domain',
  )) {
    add('Unlicense');
  }
  if (text.contains('CC0 1.0')) {
    add('CC0-1.0');
  }
  if (text.contains('Boost Software License')) {
    add('BSL-1.0');
  }
  return types;
}
