import 'package:flutter/material.dart';

import '../app_services.dart';
import '../backup.dart';
import '../backups.dart';
import '../design_tokens.dart';
import '../diag_log.dart';
import '../widgets/parts.dart';

String sizeText(int bytes) {
  if (bytes >= 1000 * 1000 * 1000) {
    return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1000 * 1000) return '${(bytes / 1e6).round()} MB';
  if (bytes >= 1000) return '${(bytes / 1e3).round()} KB';
  return '$bytes B';
}

String lastBackupText(DateTime? at, DateTime now) => at == null
    ? 'not backed up yet'
    : 'last backup to Files: ${dayText(at, now)}';

Future<void> runBackup(BuildContext context) async {
  final services = Services.of(context);
  final navigator = Navigator.of(context);
  final progress = ValueNotifier<double>(0);
  final sheet = _progressSheet(
    context,
    title: 'Making your backup',
    body: 'Every note and recording goes into one file. '
        'Each one is checked as it’s copied.',
    progress: progress,
  );
  navigator.push(sheet);
  void close() {
    if (sheet.isActive) navigator.removeRoute(sheet);
  }

  BackupOutcome? outcome;
  Object? failure;
  try {
    outcome = await services.backups.backUp(
      now: services.now(),
      onProgress: (f) => progress.value = f,
      beforeSave: close,
    );
  } catch (e) {
    failure = e;
    DiagLog.line('FNBACKUP failed: $e');
  }
  close();
  if (!context.mounted) return;
  switch (outcome) {
    case BackupSaved(:final summary):
      showToast(
        context,
        'Backed up ${summary.notes} '
        '${summary.notes == 1 ? 'note' : 'notes'}. Every file checked.',
      );
    case BackupCancelled():
      showToast(context, 'Backup not saved.');
    case null:
      await _showFailure(
        context,
        title: 'Backup didn’t finish',
        body: failure is BackupBroken
            ? '${_sentence(failure.reason)}. Nothing on this phone was '
                'changed.'
            : 'Nothing on this phone was changed. Try again.',
        retry: () => runBackup(context),
      );
  }
}

Future<void> runRestore(BuildContext context) async {
  final services = Services.of(context);
  final go = await showSheet<bool>(context, (c) {
    final t = Tokens.of(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Restore from a backup', style: t.sectionTitle),
        SizedBox(height: t.s8),
        Text(
          'Pick a fieldr backup file. Notes that aren’t here yet are added. '
          'Nothing on this phone is replaced or removed, and notes already '
          'here are skipped.',
          style: t.secondary,
        ),
        SizedBox(height: t.s20),
        BlackButton(
          label: 'Choose backup file',
          icon: Icons.folder_open_outlined,
          onTap: () => Navigator.of(c).pop(true),
        ),
        SizedBox(height: t.s8),
        GreyButton(label: 'Cancel', onTap: () => Navigator.of(c).pop(false)),
      ],
    );
  });
  if (go != true || !context.mounted) return;
  final navigator = Navigator.of(context);
  final progress = ValueNotifier<double>(0);
  final sheet = _progressSheet(
    context,
    title: 'Restoring',
    body: 'Checking the size and hash of every file before and after '
        'it’s copied.',
    progress: progress,
  );
  RestoreReport? report;
  Object? failure;
  try {
    report = await services.backups.restore(
      afterPick: () => navigator.push(sheet),
      onProgress: (f) => progress.value = f,
    );
  } catch (e) {
    failure = e;
    DiagLog.line('FNRESTORE failed: $e');
  }
  if (sheet.isActive) navigator.removeRoute(sheet);
  if (!context.mounted) return;
  if (failure != null) {
    const kept = 'No notes were added. Any files copied before it stopped '
        'stay on this phone, and Retry adds only what’s missing.';
    await _showFailure(
      context,
      title: 'That file couldn’t be restored',
      body: failure is BackupBroken
          ? '${_sentence(failure.reason)}. $kept'
          : kept,
      retry: () => runRestore(context),
    );
    return;
  }
  final done = report;
  if (done == null) return;
  await showSheet<void>(context, (c) => RestoreResult(report: done));
}

String _sentence(String reason) =>
    reason.isEmpty ? reason : reason[0].toUpperCase() + reason.substring(1);

ModalBottomSheetRoute<void> _progressSheet(
  BuildContext context, {
  required String title,
  required String body,
  required ValueNotifier<double> progress,
}) {
  final t = Tokens.of(context);
  return ModalBottomSheetRoute<void>(
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    modalBarrierColor: t.scrim,
    builder: (c) => PopScope(
      canPop: false,
      child: SheetFrame(
        child: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (c, value, _) {
            final t = Tokens.of(c);
            return Column(
              key: const Key('backup-progress'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: t.sectionTitle),
                SizedBox(height: t.s8),
                Text(body, style: t.secondary),
                SizedBox(height: t.s20),
                ClipRRect(
                  borderRadius: BorderRadius.circular(t.rFull),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 6,
                    color: t.ink,
                    backgroundColor: t.surface,
                  ),
                ),
                SizedBox(height: t.s8),
                Text('${(value * 100).floor()}%', style: t.data),
              ],
            );
          },
        ),
      ),
    ),
  );
}

Future<void> _showFailure(
  BuildContext context, {
  required String title,
  required String body,
  required VoidCallback retry,
}) =>
    showSheet<void>(context, (c) {
      final t = Tokens.of(c);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: t.sectionTitle),
          SizedBox(height: t.s12),
          ErrorState(message: body),
          SizedBox(height: t.s20),
          BlackButton(
            label: 'Try again',
            onTap: () {
              Navigator.of(c).pop();
              retry();
            },
          ),
          SizedBox(height: t.s8),
          GreyButton(label: 'Close', onTap: () => Navigator.of(c).pop()),
        ],
      );
    });

class RestoreResult extends StatelessWidget {
  const RestoreResult({super.key, required this.report});

  final RestoreReport report;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    String n(int count, String one, String many) =>
        '$count ${count == 1 ? one : many}';
    final lines = [
      (
        Icons.add_circle_outline,
        report.added == 0
            ? 'No new notes in this backup'
            : '${n(report.added, 'note', 'notes')} added',
      ),
      if (report.alreadyHere > 0)
        (
          Icons.check_circle_outline,
          '${n(report.alreadyHere, 'note was', 'notes were')} already here, '
              'skipped',
        ),
      if (report.keptBoth > 0)
        (
          Icons.copy_all_outlined,
          '${n(report.keptBoth, 'note', 'notes')} added beside a different '
              'note with the same name',
        ),
      if (report.listsAdded > 0)
        (
          Icons.checklist,
          '${n(report.listsAdded, 'talking point list', 'talking point lists')} '
              'added',
        ),
      if (report.tasksAdded > 0)
        (Icons.playlist_add, '${n(report.tasksAdded, 'task', 'tasks')} added'),
      (
        Icons.verified_outlined,
        report.filesChecked == 0
            ? 'Nothing on this phone was changed'
            : '${n(report.filesChecked, 'file', 'files')} restored, each '
                'size and hash checked',
      ),
    ];
    return Column(
      key: const Key('restore-result'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Restore finished', style: t.sectionTitle),
        SizedBox(height: t.s12),
        for (final (icon, text) in lines)
          Padding(
            padding: EdgeInsets.symmetric(vertical: t.s8),
            child: Row(
              children: [
                Icon(icon, size: 20, color: t.ink),
                SizedBox(width: t.s12),
                Expanded(child: Text(text, style: t.body)),
              ],
            ),
          ),
        SizedBox(height: t.s16),
        BlackButton(label: 'Done', onTap: () => Navigator.of(context).pop()),
      ],
    );
  }
}
