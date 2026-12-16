import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../engine/tax_tables.dart';
import '../services/backup_crypto.dart';
import '../ui/editors.dart';
import '../ui/lock_screen.dart';
import '../ui/scope.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'reports.dart';


/// Asks for a passphrase; with [confirmTwice] it must be typed twice.
Future<String?> askPassphrase(BuildContext context,
    {required String title, required String message, bool confirmTwice = false}) {
  final first = TextEditingController();
  final second = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dialog) {
      String? error;
      return StatefulBuilder(
        builder: (dialog, setState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              const SizedBox(height: 12),
              TextField(
                controller: first,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Passphrase'),
              ),
              if (confirmTwice)
                TextField(
                  controller: second,
                  obscureText: true,
                  decoration:
                      const InputDecoration(labelText: 'Type it again'),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!,
                      style:
                          TextStyle(color: Theme.of(dialog).colorScheme.error)),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (confirmTwice && first.text.length < minPassphraseLength) {
                  setState(() => error =
                      'Use at least $minPassphraseLength characters.');
                } else if (confirmTwice && first.text != second.text) {
                  setState(() => error = 'The two entries differ.');
                } else if (first.text.isEmpty) {
                  setState(() => error = 'Enter the passphrase.');
                } else {
                  Navigator.pop(dialog, first.text);
                }
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      );
    },
  ).whenComplete(() {
    first.dispose();
    second.dispose();
  });
}

class _SealJob {
  const _SealJob(this.text, this.passphrase, this.open);
  final String text;
  final String passphrase;
  final bool open;
}

String _seal(_SealJob job) => job.open
    ? decryptBackup(job.text, job.passphrase)
    : encryptBackup(job.text, job.passphrase);

/// Saves a passphrase-protected backup.
Future<void> saveEncryptedBackup(BuildContext context) async {
  final store = AppScope.store(context);
  final pass = await askPassphrase(context,
      title: 'Protect this backup',
      message:
          'The backup is encrypted with this passphrase. It is not stored anywhere, so if you forget it the backup cannot be opened.',
      confirmTwice: true);
  if (pass == null || !context.mounted) return;
  toast(context, 'Encrypting…');
  final sealed =
      await compute(_seal, _SealJob(await store.exportBackup(), pass, false));
  if (!context.mounted) return;
  await saveFile(
      context,
      'financial-planner-backup-${isoDate(store.today)}-encrypted.json',
      () async => Uint8List.fromList(utf8.encode(sealed)));
}

Future<void> restoreFromFile(BuildContext context) async {
  final store = AppScope.store(context);
  final files = AppScope.filesOf(context);
  final bytes = await files.open();
  if (bytes == null || !context.mounted) return;
  final ok = await confirm(context,
      title: 'Restore this backup?',
      message:
          'Everything currently in the app is replaced by the contents of the file.',
      action: 'Restore');
  if (!ok) return;
  try {
    var text = utf8.decode(bytes);
    if (isEncryptedBackup(text)) {
      final pass = await askPassphrase(context,
          title: 'Open the encrypted backup',
          message: 'Enter the passphrase used when the backup was made.');
      if (pass == null || !context.mounted) return;
      toast(context, 'Decrypting…');
      text = await compute(_seal, _SealJob(text, pass, true));
    }
    await store.restoreBackup(text);
    if (context.mounted) toast(context, 'Backup restored');
  } catch (e) {
    final reason = e is FormatException
        ? e.message
        : e is WrongPassphraseException
            ? e.message
            : 'The file is damaged.';
    if (context.mounted) {
      toast(context, 'Nothing was changed. $reason');
    }
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final palette = AppPalette.parse(store.data.settings['palette']);
    final mode = parseThemeMode(store.data.settings['theme_mode']);
    final sources = {for (final t in TaxTable.all) ...t.sources};
    return PageBody(
      title: 'Settings',
      children: [
        ResponsiveGrid(
          minWidth: 420,
          maxColumns: 2,
          children: [
            const AppLockPanel(),
            Panel(
              title: 'Theme',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final p in AppPalette.values)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor:
                            buildTheme(p, Theme.of(context).brightness)
                                .colorScheme
                                .primary,
                        radius: 14,
                      ),
                      title: Text(p.label),
                      subtitle: Text(p.description),
                      trailing:
                          p == palette ? const Icon(Icons.check) : null,
                      selected: p == palette,
                      onTap: () => store.setSetting('palette', p.name),
                    ),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                      ButtonSegment(
                          value: ThemeMode.system, label: Text('System')),
                    ],
                    selected: {mode},
                    onSelectionChanged: (v) =>
                        store.setSetting('theme_mode', v.first.name),
                  ),
                ],
              ),
            ),
            Panel(
              title: 'Backup and export',
              note:
                  'Data stays on this device. A plain backup holds everything unencrypted, so keep it somewhere private, or choose an encrypted backup protected by a passphrase. The working database on this device is not encrypted.',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => saveFile(
                        context,
                        'financial-planner-backup-${isoDate(store.today)}.json',
                        () async => Uint8List.fromList(
                            utf8.encode(await store.exportBackup()))),
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Back up'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => saveEncryptedBackup(context),
                    icon: const Icon(Icons.enhanced_encryption_outlined),
                    label: const Text('Encrypted backup'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => restoreFromFile(context),
                    icon: const Icon(Icons.restore),
                    label: const Text('Restore'),
                  ),
                  ...exportButtons(context),
                ],
              ),
            ),
            Panel(
              title: 'Records',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        showHistory(context, null, null, 'Change history'),
                    icon: const Icon(Icons.history),
                    label: const Text('Change history'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => store.setSetting('onboarded', null),
                    icon: const Icon(Icons.assistant_outlined),
                    label: const Text('Run guided setup'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await confirm(context,
                          title: 'Erase all data?',
                          message:
                              'Every record and the change history are permanently removed. Back up first if unsure.',
                          action: 'Erase everything');
                      if (ok) await store.eraseAll();
                    },
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: const Text('Erase all data'),
                  ),
                ],
              ),
            ),
            Panel(
              title: 'Tax figures',
              note:
                  'Ontario estimates for ${TaxTable.all.map((t) => t.year).join(' and ')}, from the Canada Revenue Agency. Later years use the latest figures available.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final s in sources)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: SelectableText(s, style: context.text.bodySmall),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
