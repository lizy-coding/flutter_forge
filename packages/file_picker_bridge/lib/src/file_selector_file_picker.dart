import 'package:file_selector/file_selector.dart';

import 'file_picker_service.dart';

XTypeGroup? fileSelectorTypeGroupForExtensions(
  List<String> allowedExtensions,
) {
  if (allowedExtensions.isEmpty) return null;
  return XTypeGroup(
    extensions: allowedExtensions
        .map((extension) => extension.replaceFirst(RegExp(r'^\.'), ''))
        .toList(),
  );
}

class FileSelectorFilePicker implements FilePickerService {
  const FileSelectorFilePicker({this.filterExtensions = true});

  final bool filterExtensions;

  @override
  Future<PickedFile?> pickFile({
    List<String> allowedExtensions = const [],
    String? title,
    String? message,
  }) async {
    final file = await openFile(
      acceptedTypeGroups: [
        if (fileSelectorTypeGroupForExtensions(
          filterExtensions ? allowedExtensions : const [],
        )
            case final typeGroup?)
          typeGroup,
      ],
      confirmButtonText: title,
    );
    if (file == null) return null;

    return PickedFile(path: file.path, name: file.name, file: file);
  }
}
