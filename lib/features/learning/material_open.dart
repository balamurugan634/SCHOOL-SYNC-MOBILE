import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/app_exception.dart';
import '../../data/models/materials.dart';
import '../../data/repositories/files_repository.dart';

/// Opens a study material: its file (authenticated download, then the system viewer) or its link in the browser.
Future<void> openStudyMaterial(BuildContext context, WidgetRef ref, StudyMaterial m) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    if (m.fileId != null) {
      await ref.read(filesRepositoryProvider).openFileId(m.fileId!, name: m.title);
    } else if (m.url != null) {
      final uri = Uri.tryParse(m.url!);
      if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(AppException.from(e).displayMessage)));
  }
}
