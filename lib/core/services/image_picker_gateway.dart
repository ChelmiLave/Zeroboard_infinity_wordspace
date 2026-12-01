import 'package:image_picker/image_picker.dart';
import 'package:zeroboard/core/utilities/result.dart';

/// Lets the user choose an image from the device. Injected so tests never
/// touch the platform.
abstract interface class ImagePickerGateway {
  /// Path of the chosen image; `Ok(null)` when the user cancelled.
  Future<Result<String?>> pickImagePath();
}

/// Real picker (system photo picker; no storage permission needed).
class DeviceImagePickerGateway implements ImagePickerGateway {
  /// Creates the gateway.
  const DeviceImagePickerGateway();

  @override
  Future<Result<String?>> pickImagePath() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      return Ok(file?.path);
    } on Exception catch (e) {
      return Err(StorageFailure(e));
    }
  }
}
