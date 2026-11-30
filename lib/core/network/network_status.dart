import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 当前网络的大类，用于选择默认播放音质与预加载策略。
enum NetworkType {
  wifi('Wi-Fi'),
  mobile('移动网络'),
  offline('离线');

  const NetworkType(this.label);

  final String label;
}

/// 系统网络类型：Wi-Fi / 有线视为不限流量网络，其余视为移动网络。
///
/// 插件不可用（例如单元测试环境）时回落到 [NetworkType.wifi]，
/// 保证播放链路不被网络状态读取阻塞。
final networkTypeProvider = StreamProvider<NetworkType>((ref) async* {
  final connectivity = Connectivity();
  try {
    yield classifyNetwork(await connectivity.checkConnectivity());
  } catch (_) {
    yield NetworkType.wifi;
  }

  try {
    await for (final results in connectivity.onConnectivityChanged) {
      yield classifyNetwork(results);
    }
  } catch (_) {
    // 插件不可用时保持上一次的类型。
  }
});

/// 当前生效的网络类型；首次结果为返回前沿用 Wi-Fi。
final currentNetworkTypeProvider = Provider<NetworkType>((ref) {
  return ref.watch(networkTypeProvider).value ?? NetworkType.wifi;
});

NetworkType classifyNetwork(List<ConnectivityResult> results) {
  if (results.isEmpty ||
      results.every((result) => result == ConnectivityResult.none)) {
    return NetworkType.offline;
  }
  if (results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet)) {
    return NetworkType.wifi;
  }
  return NetworkType.mobile;
}

/// 当前是否处于离线状态；首次结果返回前按在线处理。
final isOfflineProvider = Provider<bool>((ref) {
  return ref.watch(networkTypeProvider).value == NetworkType.offline;
});
