import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/ui/apple_controls.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/theme/design_system.dart';

/// 新建询价任务：调用底层桥接创建一条任务，成功后返回任务编号。
///
/// 失败时保留弹窗内容并就地展示错误，避免用户重新输入。
Future<int?> showCreateTaskDialog(BuildContext context) {
  return showDialog<int>(
    context: context,
    barrierColor: AppPalette.scrim(
      Theme.of(context).brightness == Brightness.dark,
    ),
    builder: (context) => const CreateTaskDialog(),
  );
}

class CreateTaskDialog extends StatefulWidget {
  const CreateTaskDialog({super.key});

  @override
  State<CreateTaskDialog> createState() => _CreateTaskDialogState();
}

class _CreateTaskDialogState extends State<CreateTaskDialog> {
  final TextEditingController _request = TextEditingController();
  final TextEditingController _tag = TextEditingController();
  String _source = 'manual';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _request.dispose();
    _tag.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final request = _request.text.trim();
    if (request.isEmpty) {
      setState(() => _error = AppStrings.createTaskEmpty);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ApiClient.instance.createInquiry(
        sourceChannel: _source,
        rawRequest: request,
        sourceTag: _tag.text.trim().isEmpty ? null : _tag.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(id);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is ApiException ? error.message : '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AppIconTile(icon: AppIcons.add, size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppStrings.createTaskTitle,
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppStrings.createTaskBody,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: _source,
                decoration: const InputDecoration(
                  labelText: AppStrings.createTaskSourceLabel,
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'manual',
                    child: Text(AppStrings.createTaskSourceManual),
                  ),
                  DropdownMenuItem(
                    value: 'chat_export',
                    child: Text(AppStrings.createTaskSourceChat),
                  ),
                  DropdownMenuItem(
                    value: 'api',
                    child: Text(AppStrings.createTaskSourceApi),
                  ),
                ],
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value != null) setState(() => _source = value);
                      },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _request,
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: AppStrings.createTaskRequestLabel,
                  hintText: AppStrings.createTaskRequestHint,
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tag,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: AppStrings.createTaskTagLabel,
                  hintText: AppStrings.createTaskTagHint,
                ),
                onSubmitted: (_) => _submit(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppRadius.small),
                  ),
                  child: Row(
                    children: [
                      AppIcon(AppIcons.close, size: 14, color: scheme.error),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          _error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: const Text(AppStrings.cancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _busy ? null : _submit,
                    icon: _busy
                        ? const AppSpinner(size: 13, color: Colors.white)
                        : AppIcon(AppIcons.done, size: 15),
                    label: Text(
                      _busy ? AppStrings.loadingMessage : AppStrings.newTask,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
