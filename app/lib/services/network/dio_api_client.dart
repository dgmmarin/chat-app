import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../../core/errors.dart';
import '../../core/result.dart';
import '../../domain/entities/device.dart';
import '../../domain/entities/prekey_bundle.dart';
import '../../domain/entities/token_pair.dart';
import '../../domain/repositories/key_repository.dart';
import '../storage/secure_key_store.dart';
import 'api_client.dart';
import 'auth_interceptor.dart';

class DioApiClient implements ApiClient {
  final Dio _dio;

  DioApiClient({required String baseUrl, required SecureKeyStore keyStore})
      : _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          headers: {'Content-Type': 'application/json'},
        )) {
    _dio.interceptors.add(AuthInterceptor(keyStore: keyStore, dio: _dio));
  }

  @override
  Future<Result<void>> register(String identifier, String transport) =>
      _post('/v1/accounts/register',
          {'identifier': identifier, 'transport': transport},
          parse: (_) {});

  @override
  Future<Result<TokenPair>> verify(
          String identifier, String code, int registrationId) =>
      _post(
          '/v1/accounts/verify',
          {
            'identifier': identifier,
            'code': code,
            'registrationId': registrationId,
          },
          parse: _parseTokenPair);

  @override
  Future<Result<TokenPair>> refresh(String refreshToken) => _post(
      '/v1/auth/refresh', {'refreshToken': refreshToken},
      parse: _parseTokenPair);

  @override
  Future<Result<void>> deleteAccount() =>
      _delete('/v1/accounts', parse: (_) {});

  @override
  Future<Result<void>> uploadKeys(KeyUpload upload) =>
      _put('/v1/keys', _encodeKeyUpload(upload), parse: (_) {});

  @override
  Future<Result<PrekeyBundle>> fetchBundle(String userId) =>
      _get('/v1/keys/$userId', parse: _parsePrekeyBundle);

  @override
  Future<Result<KeyCount>> getKeyCount() =>
      _get('/v1/keys/count', parse: (d) => KeyCount(
            ecOneTimePrekeys: d['ecOneTimePrekeys'] as int,
            pqOneTimePrekeys: d['pqOneTimePrekeys'] as int,
            lowPrekeys: d['lowPrekeys'] as bool,
          ));

  @override
  Future<Result<String>> sendMessage(
          String recipientId, Uint8List ciphertext, int type) =>
      _post('/v1/messages/$recipientId',
          {'ciphertext': base64.encode(ciphertext), 'type': type},
          parse: (d) => d['messageId'] as String);

  @override
  Future<Result<List<StoredEnvelopeDto>>> getMessages({int limit = 100}) =>
      _get('/v1/messages?limit=$limit',
          parse: (d) => (d['messages'] as List)
              .map((m) => StoredEnvelopeDto(
                    messageId: m['messageId'] as String,
                    senderId: m['senderId'] as String?,
                    ciphertext: base64.decode(m['ciphertext'] as String),
                    type: m['type'] as int? ?? 0,
                    createdAt: DateTime.parse(m['createdAt'] as String),
                  ))
              .toList());

  @override
  Future<Result<void>> sendReceipt(String recipientId, Uint8List envelope) =>
      _post('/v1/receipts',
          {'recipientId': recipientId, 'envelope': base64.encode(envelope)},
          parse: (_) {});

  @override
  Future<Result<List<Device>>> listDevices() =>
      _get('/v1/devices', parse: (d) => (d as List).map(_parseDevice).toList());

  @override
  Future<Result<Device>> linkDevice(String name, Uint8List identityKey) =>
      _post('/v1/devices',
          {'name': name, 'identityKey': base64.encode(identityKey)},
          parse: _parseDevice);

  @override
  Future<Result<void>> unlinkDevice(int id) =>
      _delete('/v1/devices/$id', parse: (_) {});

  // ─── Discovery ────────────────────────────────────────────────────────────

  @override
  Future<Result<String>> getMyAccountId() =>
      _get('/v1/accounts/me', parse: (d) => d['accountId'] as String);

  @override
  Future<Result<String>> lookupByHash(String hash) =>
      _get('/v1/accounts/lookup?hash=$hash',
          parse: (d) => d['accountId'] as String);

  @override
  Future<Result<Map<String, String>>> batchLookup(List<String> hashes) =>
      _post('/v1/accounts/lookup/batch', {'hashes': hashes},
          parse: (d) => Map<String, String>.from(
              (d['results'] as Map).map((k, v) => MapEntry(k as String, v as String))));

  // ─── HTTP helpers ──────────────────────────────────────────────────────────

  Future<Result<T>> _get<T>(String path,
          {required T Function(dynamic) parse}) =>
      _request(() => _dio.get<dynamic>(path), parse);

  Future<Result<T>> _post<T>(String path, Map<String, dynamic> body,
          {required T Function(dynamic) parse}) =>
      _request(() => _dio.post<dynamic>(path, data: body), parse);

  Future<Result<T>> _put<T>(String path, Map<String, dynamic> body,
          {required T Function(dynamic) parse}) =>
      _request(() => _dio.put<dynamic>(path, data: body), parse);

  Future<Result<T>> _delete<T>(String path,
          {required T Function(dynamic) parse}) =>
      _request(() => _dio.delete<dynamic>(path), parse);

  Future<Result<T>> _request<T>(Future<Response<dynamic>> Function() call,
      T Function(dynamic) parse) async {
    try {
      final response = await call();
      return Ok(parse(response.data));
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    } catch (e) {
      return Err(NetworkError(e.toString()));
    }
  }

  AppError _mapDioError(DioException e) {
    final code = e.response?.statusCode;
    if (code == 401) return const AuthError('Unauthorized');
    if (code == 404) return NotFoundError('Not found');
    if (code == 429) return const RateLimitError();
    return NetworkError(e.message ?? e.toString(), statusCode: code);
  }

  // ─── Parsers ────────────────────────────────────────────────────────────────

  static TokenPair _parseTokenPair(dynamic d) => TokenPair(
        accessToken: d['accessToken'] as String,
        refreshToken: d['refreshToken'] as String,
        expiresIn: d['expiresIn'] as int,
      );

  static PrekeyBundle _parsePrekeyBundle(dynamic d) => PrekeyBundle(
        registrationId: d['registrationId'] as int,
        identityKey: base64.decode(d['identityKey'] as String),
        ecSignedPrekey: EcSignedPrekey(
          keyId: d['ecSignedPrekey']['keyId'] as int,
          publicKey: base64.decode(d['ecSignedPrekey']['publicKey'] as String),
          signature:
              base64.decode(d['ecSignedPrekey']['signature'] as String),
        ),
        ecOneTimePrekey: d['ecOneTimePrekey'] != null
            ? EcPrekey(
                keyId: d['ecOneTimePrekey']['keyId'] as int,
                publicKey: base64
                    .decode(d['ecOneTimePrekey']['publicKey'] as String),
              )
            : null,
        pqPrekey: d['pqPrekey'] != null
            ? PqPrekey(
                keyId: d['pqPrekey']['keyId'] as int,
                kemPublicKey:
                    base64.decode(d['pqPrekey']['kemPublicKey'] as String),
              )
            : null,
      );

  static Device _parseDevice(dynamic d) => Device(
        id: d['id'] as int,
        name: d['name'] as String,
        identityKey: Uint8List(0),
        createdAt: DateTime.parse(d['createdAt'] as String),
        lastSeen: d['lastSeen'] != null
            ? DateTime.parse(d['lastSeen'] as String)
            : null,
      );

  static Map<String, dynamic> _encodeKeyUpload(KeyUpload u) => {
        'identityKey': base64.encode(u.identityKey),
        'ecSignedPrekey': {
          'keyId': u.ecSignedPrekey.keyId,
          'publicKey': base64.encode(u.ecSignedPrekey.publicKey),
          'signature': base64.encode(u.ecSignedPrekey.signature),
        },
        'pqSignedPrekey': {
          'keyId': u.pqSignedPrekey.keyId,
          'kemPublicKey': base64.encode(u.pqSignedPrekey.kemPublicKey),
          'signature': base64.encode(u.pqSignedPrekey.signature),
        },
        'ecOneTimePrekeys': u.ecOneTimePrekeys
            .map((k) =>
                {'keyId': k.keyId, 'publicKey': base64.encode(k.publicKey)})
            .toList(),
        'pqOneTimePrekeys': u.pqOneTimePrekeys
            .map((k) => {
                  'keyId': k.keyId,
                  'kemPublicKey': base64.encode(k.kemPublicKey),
                })
            .toList(),
      };
}
