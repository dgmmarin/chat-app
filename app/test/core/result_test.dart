import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/core/errors.dart';

void main() {
  group('Result', () {
    test('Ok.isOk is true', () => expect(const Ok(42).isOk, isTrue));
    test('Ok.isErr is false', () => expect(const Ok(42).isErr, isFalse));
    test('Err.isErr is true',
        () => expect(const Err<int>(NetworkError('fail')).isErr, isTrue));

    test('fold calls onOk for Ok', () {
      const Result<int> r = Ok(7);
      expect(r.fold((v) => v * 2, (_) => 0), 14);
    });

    test('fold calls onErr for Err', () {
      const Result<int> r = Err(AuthError('unauthorized'));
      expect(r.fold((_) => 0, (e) => e.message), 'unauthorized');
    });

    test('map transforms Ok value', () {
      const Result<int> r = Ok(3);
      expect(r.map((v) => v.toString()), equals(const Ok('3')));
    });

    test('map propagates Err unchanged', () {
      const Result<int> r = Err(NetworkError('net'));
      expect(r.map((v) => v.toString()).isErr, isTrue);
    });

    test('ValidationError exposes field and message', () {
      const e = ValidationError('email', 'invalid format');
      expect(e.field, 'email');
      expect(e.message, 'invalid format');
    });
  });
}
