import 'package:dio/dio.dart';
import '../../core/result.dart';
import '../storage/secure_key_store.dart';

/// Attaches the Bearer token and transparently refreshes on 401.
class AuthInterceptor extends Interceptor {
  final SecureKeyStore _keyStore;
  final Dio _dio;
  bool _refreshing = false;

  AuthInterceptor({required SecureKeyStore keyStore, required Dio dio})
      : _keyStore = keyStore,
        _dio = dio;

  @override
  Future<void> onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    final tokenResult =
        await _keyStore.loadString(SecureKeyStore.accessToken());
    if (tokenResult.isOk) {
      options.headers['Authorization'] = 'Bearer ${tokenResult.value}';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
      DioException err, ErrorInterceptorHandler handler) async {
    if (err.response?.statusCode != 401 || _refreshing) {
      return handler.next(err);
    }
    _refreshing = true;
    try {
      final refreshResult =
          await _keyStore.loadString(SecureKeyStore.refreshToken());
      if (refreshResult.isErr) return handler.next(err);

      final response = await _dio.post<dynamic>('/v1/auth/refresh',
          data: {'refreshToken': refreshResult.value});
      final data = response.data as Map<String, dynamic>;

      await _keyStore.saveString(
          SecureKeyStore.accessToken(), data['accessToken'] as String);
      await _keyStore.saveString(
          SecureKeyStore.refreshToken(), data['refreshToken'] as String);

      err.requestOptions.headers['Authorization'] =
          'Bearer ${data['accessToken']}';
      final retried = await _dio.request<dynamic>(
        err.requestOptions.path,
        options: Options(
          method: err.requestOptions.method,
          headers: err.requestOptions.headers,
        ),
        data: err.requestOptions.data,
      );
      handler.resolve(retried);
    } catch (_) {
      handler.next(err);
    } finally {
      _refreshing = false;
    }
  }
}
