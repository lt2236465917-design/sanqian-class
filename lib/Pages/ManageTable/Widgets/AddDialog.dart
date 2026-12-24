import 'package:flutter/material.dart';

import '../../../Utils/ClassTimeUtil.dart';

typedef NewTableDraft = ({String name, DateTime monday, bool reusePeriods});

String semesterDate(DateTime day) =>
    '${day.year} 年 ${day.month} 月 ${day.day} 日';

Future<DateTime?> pickSemesterMonday(BuildContext context, DateTime date) {
  final monday = DateTime(date.year, date.month, date.day - date.weekday + 1);
  final today = ClassTimeUtil.schoolNow();
  return showDatePicker(
    context: context,
    initialDate: monday,
    currentDate: today,
    firstDate: DateTime(monday.year - 10),
    lastDate: DateTime(monday.year + 10, 12, 31),
    selectableDayPredicate: (date) => date.weekday == DateTime.monday,
    helpText: '选择校历第一周的周一',
  );
}

class AddDialog extends StatefulWidget {
  final DateTime monday;
  final bool hasPeriods;
  final Set<String> existingNames;
  const AddDialog({
    super.key,
    required this.monday,
    required this.hasPeriods,
    this.existingNames = const {},
  });

  @override
  State<AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<AddDialog> {
  final _name = TextEditingController();
  late DateTime _monday = widget.monday;
  late bool _reuse = widget.hasPeriods;
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty || widget.existingNames.contains(name)) {
      setState(() => _nameError = name.isEmpty ? '请填写课表名称' : '已有同名课表，请换个名称');
      return;
    }
    Navigator.of(
      context,
    ).pop<NewTableDraft>((name: name, monday: _monday, reusePeriods: _reuse));
  }

  Future<void> _chooseDate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final date = await pickSemesterMonday(context, _monday);
    if (date != null && mounted) setState(() => _monday = date);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('新增课表'),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
          decoration: InputDecoration(
            labelText: '课表名称',
            hintText: '例如 2027 年春季',
            errorText: _nameError,
            errorMaxLines: 2,
          ),
        ),
        const SizedBox(height: 16),
        InkWell(
          onTap: _chooseDate,
          borderRadius: BorderRadius.circular(16),
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: '第一周周一',
              suffixIcon: Icon(Icons.calendar_today_outlined),
            ),
            child: Text(semesterDate(_monday)),
          ),
        ),
        const SizedBox(height: 12),
        if (widget.hasPeriods)
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('沿用当前课表作息'),
            subtitle: Text(_reuse ? '只沿用时段，不复制课程。' : '使用默认上课时段。'),
            value: _reuse,
            onChanged: (v) => setState(() => _reuse = v),
          ),
        Text('创建后会切换到新课表，原课表保留。', style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('创建并切换')),
    ],
  );
}
