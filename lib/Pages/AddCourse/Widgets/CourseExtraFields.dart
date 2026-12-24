import 'package:flutter/material.dart';

/// These details belong to an arrangement, not to the notification schedule.
/// Controllers are owned by the form so collapsing the section is lossless.
class CourseExtraFields extends StatelessWidget {
  final TextEditingController link;
  final TextEditingController examTime;
  final TextEditingController examRoom;
  final bool enabled;
  final VoidCallback? onChanged;

  const CourseExtraFields({
    super.key,
    required this.link,
    required this.examTime,
    required this.examRoom,
    required this.enabled,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      enabled: enabled,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 8, bottom: 12),
      shape: const Border(),
      collapsedShape: const Border(),
      leading: const Icon(Icons.bookmark_border_rounded),
      title: const Text('网课与考试'),
      subtitle: const Text('选填，分享课表时默认不包含这些内容'),
      onExpansionChanged: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      children: [
        TextField(
          enabled: enabled,
          controller: link,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => onChanged?.call(),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.link_rounded),
            labelText: '网课链接或会议号',
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          enabled: enabled,
          controller: examTime,
          textInputAction: TextInputAction.next,
          onChanged: (_) => onChanged?.call(),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.event_outlined),
            labelText: '考试时间',
            hintText: '例如 6 月 20 日 9:00–11:00',
            helperText: '仅记录时间，不会创建考试提醒',
            helperMaxLines: 3,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          enabled: enabled,
          controller: examRoom,
          textInputAction: TextInputAction.done,
          onChanged: (_) => onChanged?.call(),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.place_outlined),
            labelText: '考试地点',
          ),
        ),
      ],
    );
  }
}
