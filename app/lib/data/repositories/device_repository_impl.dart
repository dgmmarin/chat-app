import 'dart:typed_data';
import '../../core/result.dart';
import '../../domain/entities/device.dart';
import '../../domain/repositories/device_repository.dart';
import '../../services/network/api_client.dart';

class DeviceRepositoryImpl implements DeviceRepository {
  final ApiClient _api;
  const DeviceRepositoryImpl(this._api);

  @override
  Future<Result<List<Device>>> listDevices() => _api.listDevices();

  @override
  Future<Result<Device>> linkDevice(String name, Uint8List identityKey) =>
      _api.linkDevice(name, identityKey);

  @override
  Future<Result<void>> unlinkDevice(int id) => _api.unlinkDevice(id);
}
