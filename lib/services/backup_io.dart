import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Platform plumbing for backups: write a JSON document where the user asks for
/// it, and let them pick one back. Kept apart from `BackupService` so the
/// serialisation logic stays unit-testable.

/// The desktop targets all have a real save panel; Android does not.
bool get _hasSavePanel =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux;

/// Saves [contents] as [fileName], returning the path it was written to, or
/// `null` if the user cancelled or the platform can only hand it to the share
/// sheet.
///
/// Desktop gets an ordinary save panel. Android has no save panel, so the file
/// goes to a temporary directory and out through the system share sheet, which
/// offers "Save to Files", Drive, email and so on.
Future<String?> shareTextFile({
  required String contents,
  required String fileName,
  required String label,
  required List<String> extensions,
  required String mimeType,
  required String subject,
}) async {
  if (_hasSavePanel) {
    final location = await getSaveLocation(
      suggestedName: fileName,
      acceptedTypeGroups: <XTypeGroup>[
        XTypeGroup(label: label, extensions: extensions),
      ],
    );
    if (location == null) return null;
    await File(location.path).writeAsString(contents);
    return location.path;
  }

  final directory = await getTemporaryDirectory();
  final file = File(p.join(directory.path, fileName));
  await file.writeAsString(contents);

  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[
        XFile(file.path, mimeType: mimeType, name: fileName),
      ],
      subject: subject,
    ),
  );
  return null;
}

/// The JSON backup flavour of [shareTextFile].
Future<String?> shareBackupFile({
  required String json,
  required String fileName,
}) {
  return shareTextFile(
    contents: json,
    fileName: fileName,
    label: 'JSON backup',
    extensions: const <String>['json'],
    mimeType: 'application/json',
    subject: 'Printer maintenance backup',
  );
}

/// Returns the contents of the chosen backup file, or `null` if the user
/// cancelled.
Future<String?> pickBackupFile() async {
  const typeGroup = XTypeGroup(
    label: 'JSON backup',
    extensions: <String>['json'],
    mimeTypes: <String>['application/json'],
  );
  final file = await openFile(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
  if (file == null) return null;
  return file.readAsString();
}
