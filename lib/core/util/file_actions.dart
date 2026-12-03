import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderBox;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

/// What happened when a file was handed to the system viewer.
enum OpenOutcome { opened, noApp, failed }

/// Opens a local file with the system viewer. Behind a provider so tests never leave the app.
abstract interface class FileOpener {
  Future<OpenOutcome> open(String path, {String? mimeType});
}

class SystemFileOpener implements FileOpener {
  const SystemFileOpener();

  @override
  Future<OpenOutcome> open(String path, {String? mimeType}) async {
    try {
      final r = await OpenFilex.open(path, type: mimeType);
      return switch (r.type) {
        ResultType.done => OpenOutcome.opened,
        ResultType.noAppToOpen => OpenOutcome.noApp,
        _ => OpenOutcome.failed,
      };
    } catch (e) {
      debugPrint('Could not open a file: ${e.runtimeType}');
      return OpenOutcome.failed;
    }
  }
}

final fileOpenerProvider = Provider<FileOpener>((ref) => const SystemFileOpener());

/// The system share sheet. Behind a provider so tests can see what would be shared.
abstract interface class ShareService {
  /// Shares plain text (for example a link). [origin] is where an iPad anchors its popover.
  Future<void> shareText(String text, {String? subject, Rect? origin});

  /// Shares a local file (a PDF).
  Future<void> shareFile(String path, {String? mimeType, String? name, String? subject, Rect? origin});
}

class SystemShareService implements ShareService {
  const SystemShareService();

  @override
  Future<void> shareText(String text, {String? subject, Rect? origin}) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject, sharePositionOrigin: origin));
  }

  @override
  Future<void> shareFile(String path, {String? mimeType, String? name, String? subject, Rect? origin}) async {
    await SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: mimeType, name: name)], subject: subject, sharePositionOrigin: origin));
  }
}

final shareServiceProvider = Provider<ShareService>((ref) => const SystemShareService());

/// Where a share popover should anchor on an iPad: the widget behind [context]. Null when it has no size yet.
Rect? shareOrigin(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}
