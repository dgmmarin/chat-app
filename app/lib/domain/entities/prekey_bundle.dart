import 'dart:typed_data';
import 'package:equatable/equatable.dart';

class EcPrekey extends Equatable {
  final int keyId;
  final Uint8List publicKey;
  const EcPrekey({required this.keyId, required this.publicKey});
  @override
  List<Object?> get props => [keyId, publicKey];
}

class EcSignedPrekey extends Equatable {
  final int keyId;
  final Uint8List publicKey;
  final Uint8List signature;
  const EcSignedPrekey({required this.keyId, required this.publicKey, required this.signature});
  @override
  List<Object?> get props => [keyId, publicKey, signature];
}

class PqPrekey extends Equatable {
  final int keyId;
  final Uint8List kemPublicKey;
  const PqPrekey({required this.keyId, required this.kemPublicKey});
  @override
  List<Object?> get props => [keyId, kemPublicKey];
}

class PqSignedPrekey extends Equatable {
  final int keyId;
  final Uint8List kemPublicKey;
  final Uint8List signature;
  const PqSignedPrekey({required this.keyId, required this.kemPublicKey, required this.signature});
  @override
  List<Object?> get props => [keyId, kemPublicKey, signature];
}

class PrekeyBundle extends Equatable {
  final int registrationId;
  final Uint8List identityKey;
  final EcSignedPrekey ecSignedPrekey;
  final EcPrekey? ecOneTimePrekey;
  final PqPrekey? pqPrekey;
  const PrekeyBundle({
    required this.registrationId,
    required this.identityKey,
    required this.ecSignedPrekey,
    this.ecOneTimePrekey,
    this.pqPrekey,
  });
  @override
  List<Object?> get props => [registrationId, identityKey, ecSignedPrekey, ecOneTimePrekey, pqPrekey];
}

class KeyUpload {
  final Uint8List identityKey;
  final EcSignedPrekey ecSignedPrekey;
  final PqSignedPrekey pqSignedPrekey;
  final List<EcPrekey> ecOneTimePrekeys;
  final List<PqPrekey> pqOneTimePrekeys;
  const KeyUpload({
    required this.identityKey,
    required this.ecSignedPrekey,
    required this.pqSignedPrekey,
    this.ecOneTimePrekeys = const [],
    this.pqOneTimePrekeys = const [],
  });
}
