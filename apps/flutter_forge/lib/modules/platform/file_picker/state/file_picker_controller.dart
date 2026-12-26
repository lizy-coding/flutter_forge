import 'package:file_picker_bridge/file_picker_bridge.dart';
import 'package:flutter/foundation.dart';

enum FilePickerState {
  idle,
  loading,
  picked,
  cancelled,
  platformUnsupported,
  error,
}

class FilePickerController extends ChangeNotifier {
  FilePickerController({FilePickerService? filePicker})
    : _filePicker = filePicker ?? createFilePickerService();

  static const Map<String, List<String>> _extensionsByMode = {
    'gcode': ['.gcode', '.nc', '.tap'],
    'text': ['.txt', '.md', '.log'],
  };

  final FilePickerService _filePicker;

  FilePickerState _state = FilePickerState.idle;
  PickedFile? _pickedFile;
  int? _selectedBytes;
  String? _errorMessage;
  String _filterMode = 'gcode';
  bool _disposed = false;

  FilePickerState get state => _state;
  PickedFile? get pickedFile => _pickedFile;
  int? get selectedBytes => _selectedBytes;
  String? get errorMessage => _errorMessage;
  String get filterMode => _filterMode;
  List<String> get allowedExtensions => _extensionsByMode[_filterMode]!;

  void setFilterMode(String mode) {
    if (_disposed || _state == FilePickerState.loading) return;
    if (!_extensionsByMode.containsKey(mode) || mode == _filterMode) return;
    _filterMode = mode;
    _state = FilePickerState.idle;
    _pickedFile = null;
    _selectedBytes = null;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> pickFile() async {
    if (_disposed || _state == FilePickerState.loading) return;
    _state = FilePickerState.loading;
    _pickedFile = null;
    _selectedBytes = null;
    _errorMessage = null;
    notifyListeners();

    try {
      final file = await _filePicker.pickFile(
        allowedExtensions: allowedExtensions,
        title: '选择文件',
      );
      if (_disposed) return;
      if (file == null) {
        _state = FilePickerState.cancelled;
      } else {
        if (!kIsWeb && !file.hasLocalPath) {
          final length = await file.file?.length();
          if (_disposed) return;
          _selectedBytes = length;
        }
        _pickedFile = file;
        _state = FilePickerState.picked;
      }
    } catch (error) {
      if (_disposed) return;
      final failure = FilePickerFailure.from(error);
      _state = failure == FilePickerFailure.unavailable
          ? FilePickerState.platformUnsupported
          : FilePickerState.error;
      _errorMessage = switch (failure) {
        FilePickerFailure.denied => '文件访问被拒绝，请重新选择可读取的文件。',
        FilePickerFailure.unavailable => '当前平台暂未实现原生文件选择桥接',
        FilePickerFailure.other => '文件选择失败，请重新选择文件。',
      };
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
