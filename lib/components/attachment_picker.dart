import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/pages/home/chat_message.dart';

const String _windowsPickerScript = r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Multiselect = $true
$dialog.Filter = '图片文件|*.png;*.jpg;*.jpeg;*.webp;*.gif;*.bmp|PDF 文件|*.pdf|文档文件|*.doc;*.docx;*.xls;*.xlsx;*.csv;*.txt|所有文件|*.*'
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  $dialog.FileNames -join "`n"
}
''';

/// 打开附件选择对话框，返回选中的本地文件。
///
/// Windows 下调用系统原生「打开文件」对话框（纯 Dart Process，无需 Flutter 插件，
/// 不要求开发者模式）；其他平台可手动输入文件路径。
Future<List<ChatAttachment>?> pickAttachments(BuildContext context) async {
  final paths = await showDialog<List<String>>(
    context: context,
    builder: (context) => const _AttachmentPickerDialog(),
  );
  if (paths == null || paths.isEmpty) return null;

  final attachments = <ChatAttachment>[];
  for (final path in paths) {
    final file = File(path);
    if (!await file.exists()) continue;
    attachments.add(
      ChatAttachment(
        name: path.split(RegExp(r'[\\/]')).last,
        path: path,
        size: await file.length(),
      ),
    );
  }
  return attachments.isEmpty ? null : attachments;
}

Future<List<String>> _openNativePicker() async {
  if (!Platform.isWindows) return const <String>[];

  try {
    final result = await Process.run('powershell.exe', <String>[
      '-NoProfile',
      '-STA',
      '-WindowStyle',
      'Hidden',
      '-Command',
      _windowsPickerScript,
    ]);
    if (result.exitCode != 0) return const <String>[];

    return (result.stdout as String)
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.contains(RegExp(r'[\\/]')))
        .toList();
  } catch (_) {
    return const <String>[];
  }
}

class _AttachmentPickerDialog extends StatefulWidget {
  const _AttachmentPickerDialog();

  @override
  State<_AttachmentPickerDialog> createState() => _AttachmentPickerDialogState();
}

class _AttachmentPickerDialogState extends State<_AttachmentPickerDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _browsing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    setState(() => _browsing = true);
    final files = await _openNativePicker();
    if (!mounted) return;
    setState(() => _browsing = false);

    if (files.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.manualPathNote)),
      );
      return;
    }
    _controller.text = files.join('; ');
  }

  void _confirm() {
    final paths = _controller.text
        .split(';')
        .map((path) => path.trim())
        .where((path) => path.isNotEmpty)
        .toList();
    Navigator.of(context).pop(paths);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: Row(
        children: [
          AppIcon(AppIcons.attach, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          const Text(AppStrings.attachmentDialogTitle),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: AppStrings.attachmentPathHint,
                border: const OutlineInputBorder(),
              ),
            ),
            if (!Platform.isWindows) ...[
              const SizedBox(height: 8),
              Text(
                AppStrings.manualPathNote,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _browsing ? null : _browse,
              icon: _browsing
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : AppIcon(AppIcons.add, size: 16),
              label: const Text(AppStrings.browseFiles),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStrings.cancel),
        ),
        FilledButton(
          onPressed: _confirm,
          child: const Text(AppStrings.confirm),
        ),
      ],
    );
  }
}
