import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/ui/apple_controls.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/lan_manager.dart';
import 'package:quote/theme/design_system.dart';

/// 手机访问卡片：启停局域网服务，展示可扫码的地址。
class LanAccessCard extends StatelessWidget {
  const LanAccessCard({super.key});

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return _Card(
        child: Text(
          AppStrings.lanWebUnsupported,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ValueListenableBuilder<LanAccessState>(
      valueListenable: LanManager.instance.state,
      builder: (context, state, _) {
        return _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  AppIconTile(icon: AppIcons.mode, size: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          AppStrings.lanTitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppStrings.lanBody,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (state.running)
                    OutlinedButton(
                      onPressed: LanManager.instance.stop,
                      child: const Text(AppStrings.lanStop),
                    )
                  else
                    FilledButton(
                      onPressed: LanManager.instance.start,
                      child: const Text(AppStrings.lanStart),
                    ),
                ],
              ),
              if (state.error != null) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  state.error!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ],
              if (state.running && state.url != null) ...<Widget>[
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: QrImageView(
                        data: state.url!,
                        size: 132,
                        gapless: true,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          SelectableText(
                            state.url!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            AppStrings.lanFirewallHint,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                          if (state.urls.length > 1) ...<Widget>[
                            const SizedBox(height: 10),
                            Text(
                              AppStrings.lanUrlHint,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            for (final url in state.urls.skip(1))
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: SelectableText(
                                  url,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant.withValues(
                                      alpha: 0.75,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 与设置页其他卡片一致的面板样式。
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.surface(isDark),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: AppPalette.hairline(isDark),
          width: 0.8,
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }
}
