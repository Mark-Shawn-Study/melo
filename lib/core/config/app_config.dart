import '../errors/melo_exception.dart';

/// 应用运行期配置。
abstract final class AppConfig {
  /// Melo 服务端地址。
  ///
  /// 仓库不内置任何服务端地址，构建时通过 Dart Define 注入，例如：
  /// `flutter run --dart-define=MELO_SERVER_BASE_URL=https://api.example.com`
  /// 也可以复制 `config.example.json` 后使用 `--dart-define-from-file`。
  static const _meloServerBaseUrl = String.fromEnvironment(
    'MELO_SERVER_BASE_URL',
  );

  /// 读取服务端地址。
  ///
  /// 未配置时抛出明确错误，避免把请求发往空地址后得到难以理解的网络错误。
  static String get meloServerBaseUrl {
    if (_meloServerBaseUrl.isEmpty) {
      throw const MeloException(
        'SERVER_NOT_CONFIGURED',
        '未配置 Melo 服务端地址，请通过 --dart-define=MELO_SERVER_BASE_URL=... 构建',
      );
    }
    return _meloServerBaseUrl;
  }
}
