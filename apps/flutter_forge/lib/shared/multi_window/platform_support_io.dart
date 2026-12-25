import 'dart:io' show Platform;

// ADR 0023: a second Windows engine can crash the entire process.
bool get multiWindowPlatformSupported =>
    supportsNativeFocusWindows(Platform.operatingSystem);

bool supportsNativeFocusWindows(String os) => os == 'macos' || os == 'linux';

bool get waitsForNativeFirstFrame => Platform.isWindows;
