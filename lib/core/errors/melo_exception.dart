/// Melo 的业务错误。
class MeloException implements Exception {
  const MeloException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}
