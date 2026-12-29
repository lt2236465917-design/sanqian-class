import 'package:flutter/material.dart';

/// Keep progress and cancellation at the position of the initiating button.
class RecognitionProgress extends StatelessWidget {
  final VoidCallback onCancel;
  final bool reviewing;
  final bool outlined;

  const RecognitionProgress({
    super.key,
    required this.onCancel,
    this.reviewing = false,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final ink = outlined ? colors.primary : colors.onPrimaryContainer;
    final content = Semantics(
      liveRegion: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: reduceMotion
                ? Icon(Icons.hourglass_top_rounded, size: 17, color: ink)
                : SizedBox.square(
                    dimension: 17,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: ink,
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              reviewing ? '正在复核…' : '正在识别…',
              style: TextStyle(color: ink),
            ),
          ),
        ],
      ),
    );
    return Row(
      children: [
        Expanded(
          child: outlined
              ? OutlinedButton(onPressed: null, child: content)
              : FilledButton(
                  onPressed: null,
                  style: FilledButton.styleFrom(
                    disabledBackgroundColor: colors.primaryContainer,
                  ),
                  child: content,
                ),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: onCancel,
          child: Text(reviewing ? '取消复核' : '取消识别'),
        ),
      ],
    );
  }
}
