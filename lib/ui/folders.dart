import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/library_store.dart';
import 'song_actions.dart';

/// Moves a playlist into a folder (or a new one, or out of every folder).
Future<void> pickFolderFor(BuildContext context, String playlistId) async {
  final lib = context.read<LibraryStore>();
  final current = lib.folderOf(playlistId)?['id'];
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('مجلد جديد'),
            onTap: () => Navigator.pop(ctx, '+'),
          ),
          for (final f in lib.folders)
            ListTile(
              leading: Icon(f['id'] == current ? Icons.folder : Icons.folder_outlined),
              title: Text('${f['n']}'),
              trailing: f['id'] == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, f['id'] as String),
            ),
          if (current != null)
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('إخراج من المجلد'),
              onTap: () => Navigator.pop(ctx, '-'),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == '-') {
    lib.movePlaylistToFolder(playlistId, null);
  } else if (choice == '+') {
    final name = await askForName(context, title: 'مجلد جديد');
    if (name == null || name.trim().isEmpty) return;
    lib.movePlaylistToFolder(playlistId, lib.createFolder(name.trim()));
  } else {
    lib.movePlaylistToFolder(playlistId, choice);
  }
}
