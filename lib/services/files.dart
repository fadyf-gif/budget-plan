import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// File dialogs, behind an interface so journeys can be tested without them.
abstract class FileGateway {
  /// Returns false when the user cancels.
  Future<bool> save(String suggestedName, Uint8List bytes);
  Future<Uint8List?> open();
}

class DeviceFiles implements FileGateway {
  @override
  Future<bool> save(String suggestedName, Uint8List bytes) async {
    final target = await FilePicker.saveFile(
        dialogTitle: 'Save $suggestedName',
        fileName: suggestedName,
        bytes: bytes);
    if (target == null) return false;
    // Make sure a desktop file has the contents; Android writes through the
    // system document provider.
    if (!Platform.isAndroid && !Platform.isIOS && target.isScheme('file')) {
      await File.fromUri(target).writeAsBytes(bytes, flush: true);
    }
    return true;
  }

  @override
  Future<Uint8List?> open() async {
    final file = await FilePicker.pickFile();
    return file?.readAsBytes();
  }
}
