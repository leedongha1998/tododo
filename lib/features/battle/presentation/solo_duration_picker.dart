import 'package:flutter/material.dart';

import '../../../core/strings.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../domain/duration_rules.dart';
import '../domain/solo_rules.dart';
import 'battle_chips.dart';

/// 혼자 도전 마감 입력: 빠른 선택(짧은 값이 앞) + 직접 입력(정수 + 단위).
///
/// 사람 대결 만들기 화면의 기간 입력은 그 화면의 private 메서드라 같은 **순수 함수**
/// (`durationMinutesOf`·`validateDurationMinutes`·`DurationUnit`)로 조각을 따로 만든다(design §5).
/// 범위는 사람 대결과 같은 1~10080분이다(R3). 유효한 값이 정해질 때만 [onChanged]가 불린다.
class SoloDurationPicker extends StatefulWidget {
  const SoloDurationPicker({
    super.key,
    required this.initialMinutes,
    required this.onChanged,
    this.enabled = true,
  });

  final int initialMinutes;

  /// 유효한 분이면 그 값, 직접 입력이 비었거나 범위 밖이면 null.
  final ValueChanged<int?> onChanged;
  final bool enabled;

  @override
  State<SoloDurationPicker> createState() => _SoloDurationPickerState();
}

class _SoloDurationPickerState extends State<SoloDurationPicker> {
  late int _minutes = widget.initialMinutes;
  late bool _custom = !soloDurationQuickPicks.contains(widget.initialMinutes);
  late final _controller = TextEditingController(
    text: soloDurationQuickPicks.contains(widget.initialMinutes) ? '' : '${widget.initialMinutes}',
  );
  DurationUnit _unit = DurationUnit.minutes;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _applyCustom() {
    final minutes = durationMinutesOf(_controller.text, _unit);
    final error = validateDurationMinutes(minutes);
    setState(() {
      _error = error;
      if (error == null) _minutes = minutes!;
    });
    widget.onChanged(error == null ? minutes : null);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final minutes in soloDurationQuickPicks)
              ChoiceChip(
                label: KeepWordsText(battleDurationLabel(minutes)),
                selected: !_custom && _minutes == minutes,
                onSelected: !widget.enabled
                    ? null
                    : (_) {
                        setState(() {
                          _custom = false;
                          _error = null;
                          _minutes = minutes;
                        });
                        widget.onChanged(minutes);
                      },
              ),
            ChoiceChip(
              label: const KeepWordsText(AppStrings.battleDurationCustom),
              selected: _custom,
              onSelected: !widget.enabled
                  ? null
                  : (_) {
                      setState(() => _custom = true);
                      _applyCustom();
                    },
            ),
          ],
        ),
        if (_custom) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 96,
                child: TextField(
                  controller: _controller,
                  enabled: widget.enabled,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    hintText: AppStrings.battleDurationHint,
                    error: _error == null ? null : const SizedBox.shrink(),
                  ),
                  onChanged: (_) => _applyCustom(),
                ),
              ),
              SegmentedButton<DurationUnit>(
                showSelectedIcon: false,
                segments: [
                  for (final unit in DurationUnit.values)
                    ButtonSegment(value: unit, label: KeepWordsText(unit.label)),
                ],
                selected: {_unit},
                onSelectionChanged: !widget.enabled
                    ? null
                    : (selection) {
                        _unit = selection.first;
                        _applyCustom();
                      },
              ),
            ],
          ),
          const SizedBox(height: 8),
          KeepWordsText(
            _error ?? battleDurationLabel(_minutes),
            style: _error != null ? textTheme.bodyMedium : textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 4),
        KeepWordsText(AppStrings.soloDeadlineHint, style: textTheme.bodySmall),
      ],
    );
  }
}
