import 'dart:io';

String fileNameFromPath(String path) => File(path).uri.pathSegments.last;

String fileSizeLabel(String path) {
  try {
    final stat = File(path).statSync();
    return stat.type == FileSystemEntityType.file ? '${stat.size} 字节' : '无法读取';
  } on FileSystemException {
    return '无法读取';
  }
}
