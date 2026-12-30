import 'dart:typed_data';

import 'package:sales_crm/device_files.dart';
import 'package:sales_crm/memory_api.dart';

class FakeApi extends MemoryApi {
  FakeApi() {
    plan['settings'] = <String, dynamic>{
      'monthly_link': 'https://buy.stripe.com/m',
      'yearly_link': 'https://buy.stripe.com/y',
      'instapay_phone': '+20100',
      'instapay_link': 'https://ipn.eg/x',
    };
  }
}

/// Keeps files in memory.
class FakeFiles extends DeviceFiles {
  final files = <String, Uint8List>{};
  int _id = 0;

  @override
  Future<String> save(String name, Uint8List bytes) async {
    final path = 'device/${++_id}';
    files[path] = bytes;
    return path;
  }

  @override
  Future<Uint8List?> read(String path) async => files[path];

  @override
  Future<void> remove(String path) async => files.remove(path);
}
