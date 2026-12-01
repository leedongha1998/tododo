import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/strings.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../data/solo_setup.dart';
import '../domain/battle_providers.dart';
import '../domain/solo_rules.dart';
import 'ai_consent_screen.dart';
import 'battle_chips.dart';
import 'criteria_views.dart';
import 'solo_duration_picker.dart';

/// 시작 확인 시트의 두 모드(design §5.5).
sealed class SoloStartRequest {
  const SoloStartRequest({required this.title, required this.minCriteria});

  final String title;
  final List<String> minCriteria;
}

/// 새 도전: 앞 화면이 확정한 기준 증서와 마감으로 건다(기준은 바로 앞 화면이라 시트에 다시 싣지 않는다).
class SoloNewStart extends SoloStartRequest {
  const SoloNewStart({
    required super.title,
    required super.minCriteria,
    required this.checkId,
    required this.durationMinutes,
  });

  final String checkId;
  final int durationMinutes;
}

/// 다시 걸기: 지난 혼자 도전의 제목·기준을 **읽기만** 보여 주고 마감만 바꿀 수 있다(R12).
class SoloReplayStart extends SoloStartRequest {
  const SoloReplayStart({
    required super.title,
    required super.minCriteria,
    required this.sourceBattleId,
    required this.previousDurationMinutes,
  });

  final String sourceBattleId;
  final int previousDurationMinutes;
}

/// 시작 확인 시트를 띄운다. 시작에 성공하면 새 대결 id, 아니면 null.
///
/// 다시 걸기는 기록·결과 화면에서 바로 열리므로 동의가 없으면 동의 화면을 먼저 띄운다
/// (돌아와 동의했으면 시트를 연다). 판단은 서버(`start_solo_replay`)가 다시 한다.
Future<String?> showSoloStartSheet(BuildContext context, WidgetRef ref, SoloStartRequest request) async {
  if (request is SoloReplayStart) {
    if (!await ensureAiConsent(context, ref)) return null;
    if (!context.mounted) return null;
  }
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SoloStartSheet(request: request),
  );
}

class SoloStartSheet extends ConsumerStatefulWidget {
  const SoloStartSheet({super.key, required this.request});

  final SoloStartRequest request;

  @override
  ConsumerState<SoloStartSheet> createState() => _SoloStartSheetState();
}

class _SoloStartSheetState extends ConsumerState<SoloStartSheet> {
  late int? _minutes = switch (widget.request) {
    SoloNewStart(:final durationMinutes) => durationMinutes,
    SoloReplayStart(:final previousDurationMinutes) => previousDurationMinutes,
  };
  bool _busy = false;

  Future<void> _start() async {
    final minutes = _minutes;
    if (minutes == null) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(battleRepositoryProvider);
      final id = switch (widget.request) {
        SoloNewStart(:final checkId) =>
          await repo.startSoloChallenge(checkId: checkId, durationMinutes: minutes),
        SoloReplayStart(:final sourceBattleId) =>
          await repo.startSoloReplay(sourceBattleId: sourceBattleId, durationMinutes: minutes),
      };
      ref.invalidate(soloSetupProvider);
      ref.invalidate(mySoloSummariesProvider);
      if (widget.request is SoloNewStart) ref.invalidate(myLimitsProvider);
      if (!mounted) return;
      Navigator.of(context).pop(id);
    } catch (error) {
      debugPrint('startSolo failed: $error');
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: KeepWordsText(soloStartErrorMessage(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final setupAsync = ref.watch(soloSetupProvider);
    final request = widget.request;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        children: [
          KeepWordsText(request.title, style: textTheme.titleMedium),
          const SizedBox(height: 12),
          if (request is SoloReplayStart) ...[
            // 제목·기준은 읽기만 한다. 바꾸려면 새로 건다(AI 재검사가 필요하다 - R12).
            CriteriaChecklistBox(items: request.minCriteria),
            const SizedBox(height: 4),
            KeepWordsText(AppStrings.soloReplayCriteriaNote, style: textTheme.bodySmall),
            const SizedBox(height: 16),
            KeepWordsText(AppStrings.soloDeadlineLabel, style: textTheme.titleSmall),
            const SizedBox(height: 8),
            SoloDurationPicker(
              initialMinutes: request.previousDurationMinutes,
              enabled: !_busy,
              onChanged: (minutes) => setState(() => _minutes = minutes),
            ),
          ] else if (request is SoloNewStart) ...[
            KeepWordsText(
              '${AppStrings.soloDeadlineLabel} · ${battleDurationLabel(request.durationMinutes)}',
              style: textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: 16),
          ...setupAsync.when(
            data: (setup) => _rules(context, setup),
            loading: () => const [AppLoader.small()],
            error: (error, _) {
              debugPrint('soloSetupProvider error: $error');
              return const [KeepWordsText(AppStrings.soloLoadSetupFailed)];
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _rules(BuildContext context, SoloSetup setup) {
    final textTheme = Theme.of(context).textTheme;
    final noneLeft = setup.dailyLeft <= 0;
    return [
      // 5분 규칙은 시작 전에 반드시 보인다(spec 합격선 R9).
      AppPanel.tone(
        tone: AppTone.info,
        child: KeepWordsText(AppStrings.soloStartRuleWindow(setup.startWindowMinutes)),
      ),
      const SizedBox(height: 8),
      KeepWordsText(AppStrings.soloStartRuleScore(setup.dailyLimit), style: textTheme.bodyMedium),
      const SizedBox(height: 4),
      KeepWordsText(AppStrings.soloStartRuleMove, style: textTheme.bodyMedium),
      const SizedBox(height: 8),
      KeepWordsText(
        soloStreakLine(SoloStreakPlace.atRisk, setup.streak),
        style: textTheme.bodyMedium,
      ),
      const SizedBox(height: 4),
      KeepWordsText(
        noneLeft
            ? AppStrings.soloDailyNone(setup.dailyLimit)
            : AppStrings.soloDailyLeft(setup.dailyLeft, setup.dailyLimit),
        style: textTheme.bodySmall,
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _busy || noneLeft || _minutes == null ? null : _start,
        child: _busy ? const AppLoader.small() : const KeepWordsText(AppStrings.soloStartNow),
      ),
    ];
  }
}
