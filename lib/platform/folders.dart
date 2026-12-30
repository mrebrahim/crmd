import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Where to keep what must not leave this device, not even in a backup, and
/// cannot be got again.
Future<Directory> privateFolder() async =>
    defaultTargetPlatform == TargetPlatform.windows
    // The other folder follows the user to other computers of a company.
    ? Directory('${(await getApplicationCacheDirectory()).path}/private')
    : Directory(
        '${(await getApplicationSupportDirectory()).parent.path}/no_backup',
      );
