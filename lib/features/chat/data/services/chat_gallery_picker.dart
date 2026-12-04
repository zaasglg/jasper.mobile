import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

class ChatGalleryPicker {
  static Future<List<PlatformFile>> pick() async {
    final files = await ImagePicker().pickMultipleMedia(
      requestFullMetadata: false,
    );
    return files.map(_GalleryFile.new).toList();
  }
}

final class _GalleryFile extends PlatformFile {
  _GalleryFile(this.xFile);
  @override
  final XFile xFile;
  @override
  String get name => xFile.name;
  @override
  Uri get uri => Uri.file(xFile.path);
  @override
  int? lengthSync() => null;
  @override
  Future<int?> length() => xFile.length();
  @override
  Future<Uint8List> readAsBytes() => xFile.readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() => xFile.openRead();
}
