import 'package:flutter/material.dart';

import '../Resources/DesignTokens.dart';

/// Space between a title card and the content under it.
/// Detail pages use this after [ScheduleIntro]. The day, week, and month
/// schedules use the same distance under their header.
const double scheduleTitleContentGap = DesignTokens.spaceLg;

/// Fixed headers and seven-column grids share limited horizontal space.
/// Course details and the agenda below them keep the full system text size.
Widget scheduleGridScaling(Widget child) =>
    MediaQuery.withClampedTextScaling(maxScaleFactor: 1.6, child: child);

/// Keep progress visible when the triggering control is below the fold.
/// A steady label also works with reduced motion and large text.
Widget scheduleTaskTitle(
  String title, {
  required bool busy,
  required String pending,
}) => Semantics(
  liveRegion: true,
  child: Text(
    busy ? pending : title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  ),
);

/// Shared information hierarchy for schedule, import and preferences.
class ScheduleIntro extends StatelessWidget {
  final IconData icon;
  final String? eyebrow;
  final String title, description;
  const ScheduleIntro({
    super.key,
    required this.icon,
    this.eyebrow,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(DesignTokens.spaceLg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DesignTokens.radiusMedium),
        color: colors.primaryContainer,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(DesignTokens.radiusSmall),
                ),
                child: Icon(icon, size: 22, color: colors.primary),
              ),
              const SizedBox(width: DesignTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (eyebrow != null && eyebrow!.isNotEmpty) ...[
                      Text(
                        eyebrow!,
                        style: TextStyle(
                          fontSize: DesignTokens.fontMeta,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(height: DesignTokens.spaceXs),
                    ],
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: DesignTokens.spaceMd),
          Text(
            description,
            style: TextStyle(
              fontSize: DesignTokens.fontMeta,
              height: 1.55,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Let students correct a field and finish without traversing the whole list
/// of weeks or imported meetings. Leave space for the form above the keyboard.
class ScheduleForm extends StatelessWidget {
  final String action;
  final VoidCallback? onSubmit;
  final String? error;
  final List<Widget> children;

  const ScheduleForm({
    super.key,
    required this.action,
    required this.onSubmit,
    required this.children,
    this.error,
  });

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 320;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: children,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * .55,
                ),
                child: SingleChildScrollView(
                  primary: false,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    compact ? 4 : 10,
                    20,
                    compact ? 4 : 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (error != null) ...[
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      FilledButton(onPressed: onSubmit, child: Text(action)),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class ScheduleSection extends StatelessWidget {
  final String title;
  final String? subtitle;
  const ScheduleSection(this.title, {super.key, this.subtitle});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    ),
  );
}

class ScheduleActionTile extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;
  const ScheduleActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 16,
        vertical: 4,
      ),
      horizontalTitleGap: compact ? 10 : 14,
      minLeadingWidth: compact ? 34 : 40,
      leading: Container(
        width: compact ? 34 : 40,
        height: compact ? 34 : 40,
        decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: .6),
          borderRadius: BorderRadius.circular(DesignTokens.radiusMedium),
        ),
        child: Icon(icon, size: 22, color: colors.primary),
      ),
      title: Text(title),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(subtitle),
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: colors.outline,
      ),
      onTap: onTap,
      enabled: onTap != null,
    );
  }
}

class ScheduleNotice extends StatelessWidget {
  final String? text;
  final List<String>? items;
  final bool error;
  const ScheduleNotice(this.text, {super.key, this.error = false})
    : items = null;
  const ScheduleNotice.numbered(this.items, {super.key, this.error = false})
    : text = null;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(DesignTokens.spaceLg),
        decoration: BoxDecoration(
          color: error ? colors.errorContainer : colors.surfaceContainer,
          borderRadius: BorderRadius.circular(DesignTokens.radiusMedium),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            height: 1.5,
            color: error ? colors.onErrorContainer : colors.onSurfaceVariant,
          ),
          child: items == null
              ? Text(text!)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < items!.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${i + 1}.'),
                          const SizedBox(width: 8),
                          Expanded(child: Text(items![i])),
                        ],
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class ImportJourney extends StatelessWidget {
  final int step;
  const ImportJourney({super.key, required this.step});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in ['选择来源', '识别课表', '核对保存'].asMap().entries)
            Semantics(
              selected: item.key == step,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(DesignTokens.radiusLarge),
                  color: item.key == step
                      ? colors.primaryContainer
                      : colors.surface,
                ),
                child: Text(
                  '${item.key + 1}  ${item.value}',
                  style: TextStyle(
                    fontSize: DesignTokens.fontMeta,
                    fontWeight: item.key == step
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: item.key == step
                        ? colors.onPrimaryContainer
                        : colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
