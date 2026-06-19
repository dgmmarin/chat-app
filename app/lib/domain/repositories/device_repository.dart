import 'dart:typed_data';
import '../../core/result.dart';
import '../entities/device.dart';

abstract class DeviceRepository {
  Future<Result<List<Device>>> listDevices();
  Future<Result<Device>> linkDevice(String name, Uint8List identityKey);
  Future<Result<void>> unlinkDevice(int id);
}
