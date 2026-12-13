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
    final path = await FilePicker.saveFile(
        dialogTitle: 'Save $suggestedName',
        fileName: suggestedName,
        bytes: bytes);
    if (path == null) return false;
    // Desktop dialogs only return the chosen path.
    if (!Platform.isAndroid && !Platform.isIOS) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    return true;
  }

  @override
  Future<Uint8List?> open() async {
    final result = await FilePicker.pickFiles(withData: true);
    final file = result?.files.single;
    if (file == null) return null;
    if (file.bytes != null) return file.bytes;
    return file.path == null ? null : File(file.path!).readAsBytes();
  }
}
