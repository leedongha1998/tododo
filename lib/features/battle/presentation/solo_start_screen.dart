import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/strings.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../../../core/widgets/status_message.dart';
import '../data/criteria_check_result.dart';
import '../domain/battle_providers.dart';
import '../domain/criteria_rules.dart';
import '../domain/solo_rules.dart';
import 'ai_consent_screen.dart';
import 'battle_detail_screen.dart';
import 'criteria_views.dart';
import 'solo_duration_picker.dart';
import 'solo_start_sheet.dart';

/// 혼자 도전 걸기(새 도전, design §5.3). 사람 대결 만들기와 같은 세 단계(입력 → 생성 → 기준)이고
/// 화면은 따로 둔다 — 유형 고르기가 없고(속도전 고정), 마감 빠른 선택이 짧은 쪽이며, 마지막이
/// "모집에 올리기"가 아니라 시작 확인 시트다.
///
/// 기준 생성은 `battle-criteria`를 **그대로** 부른다(동의 관문·캐시·하루 10회·AI 원본만 캐시 적재가
/// 사람 대결과 같다). 시작 자체(`start_solo_challenge`)는 AI를 부르지 않는다.
class SoloStartScreen extends ConsumerStatefulWidget {
  const SoloStartScreen({super.key});

  @override
  ConsumerState<SoloStartScreen> createState() => _SoloStartScreenState();
}

enum _Stage { input, generating, criteria }

class _SoloStartScreenState extends ConsumerState<SoloStartScreen> {
  final _titleController = TextEditingController();
  int? _minutes = soloDefaultDurationMinutes;
  _Stage _stage = _Stage.input;
  CriteriaCheckResult? _result;
  bool _editing = false;
  List<String> _edited = [];
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  String get _title => _titleController.text.trim();

  bool get _changed => !criteriaListsEqual(_edited, _result?.minCriteria ?? const []);

  void _apply(CriteriaCheckResult result) {
    setState(() {
      _result = result;
      _error = null;
      _busy = false;
      _stage = _Stage.criteria;
      _editing = !result.provable && _editing;
      if (result.provable) _edited = [...result.minCriteria];
    });
    ref.invalidate(myLimitsProvider);
  }

  Future<void> _generate({bool skipCache = false}) async {
    final minutes = _minutes;
    if (_title.isEmpty || minutes == null) return;
    setState(() {
      _stage = _Stage.generating;
      _busy = true;
      _error = null;
      if (!skipCache) _result = null;
      _editing = false;
    });
    try {
      final result = await ref.read(battleCriteriaRepositoryProvider).generate(
            title: _title,
            type: 'speed',
            durationMinutes: minutes,
            skipCache: skipCache,
          );
      if (!mounted) return;
      _apply(result);
    } catch (error) {
      debugPrint('solo battle-criteria failed: $error');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stage = _Stage.criteria;
        if (skipCache && _result != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: KeepWordsText(criteriaErrorMessage(error))),
          );
        } else {
          _error = error;
        }
      });
      ref.invalidate(myLimitsProvider);
    }
  }

  Future<void> _recheck() async {
    final minutes = _minutes;
    if (minutes == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(battleCriteriaRepositoryProvider).check(
            title: _title,
            type: 'speed',
            durationMinutes: minutes,
            minCriteria: _edited.map((item) => item.trim()).toList(),
          );
      if (!mounted) return;
      if (result.provable) {
        _editing = false;
        _apply(result);
      } else {
        setState(() {
          _busy = false;
          _result = result;
          _editing = true;
        });
        ref.invalidate(myLimitsProvider);
      }
    } catch (error) {
      debugPrint('solo criteria recheck failed: $error');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<void> _openStartSheet() async {
    final result = _result;
    final minutes = _minutes;
    if (result == null || minutes == null) return;
    final battleId = await showSoloStartSheet(
      context,
      ref,
      SoloNewStart(
        title: _title,
        minCriteria: result.minCriteria,
        checkId: result.checkId,
        durationMinutes: minutes,
      ),
    );
    if (battleId == null || !mounted) return;
    // 돌아갈 자리가 아니다 — 증서를 썼고 시계가 돌기 시작했다.
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => BattleDetailScreen(battleId: battleId)),
    );
  }

  bool get _blocksLeaving => _stage != _Stage.input && _error == null && (_busy || _result != null);

  @override
  Widget build(BuildContext context) {
    return CriteriaLeaveGuard(
      title: AppStrings.battleCriteriaLeaveTitle,
      blocked: _blocksLeaving,
      child: Scaffold(
        appBar: AppBar(title: const KeepWordsText(AppStrings.soloStartTitle)),
        body: switch (_stage) {
          _Stage.input => _buildInput(context),
          _Stage.generating => const StatusMessage.loading(
              message: AppStrings.battleCriteriaGenerating,
              detail: AppStrings.battleCriteriaGeneratingDetail,
              fill: true,
            ),
          _Stage.criteria => _buildCriteria(context),
        },
      ),
    );
  }

  Widget _buildInput(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final setupAsync = ref.watch(soloSetupProvider);
    final limits = ref.watch(myLimitsProvider).value;

    return setupAsync.when(
      loading: () => const StatusMessage.loading(message: AppStrings.soloStartTitle, fill: true),
      error: (error, _) {
        debugPrint('soloSetupProvider error: $error');
        return StatusMessage.error(
          message: AppStrings.soloLoadSetupFailed,
          fill: true,
          action: FilledButton(
            onPressed: () => ref.invalidate(soloSetupProvider),
            child: const KeepWordsText(AppStrings.retry),
          ),
        );
      },
      data: (setup) {
        final consented = limits?.consented ?? false;
        final noneLeft = setup.dailyLeft <= 0;
        final blocked = !consented || noneLeft;
        final canGenerate = !blocked && !_busy && _title.isNotEmpty && _minutes != null && limits != null;

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            KeepWordsText(
              '${AppStrings.soloDailyLeft(setup.dailyLeft, setup.dailyLimit)} · '
              '${soloStreakLine(SoloStreakPlace.chip, setup.streak)}',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            if (limits != null && !consented) ...[
              AppPanel.tone(
                tone: AppTone.info,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const KeepWordsText(AppStrings.soloConsentNeeded),
                    TextButton(
                      onPressed: () async {
                        if (await ensureAiConsent(context, ref)) ref.invalidate(myLimitsProvider);
                      },
                      child: const KeepWordsText(AppStrings.aiConsentGive),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ] else if (noneLeft) ...[
              AppPanel.tone(
                tone: AppTone.danger,
                child: KeepWordsText(AppStrings.soloDailyNone(setup.dailyLimit)),
              ),
              const SizedBox(height: 16),
            ],
            KeepWordsText(AppStrings.soloTitleLabel, style: textTheme.titleSmall),
            TextField(
              controller: _titleController,
              enabled: !blocked,
              decoration: const InputDecoration(hintText: AppStrings.soloTitleHint),
              maxLength: battleTitleMaxLength,
              onChanged: (_) => setState(() {}),
            ),
            // 혼자 도전은 속도전으로 기준을 받으므로 속도전 안내와 같은 문장이다("대결"이 없다).
            KeepWordsText(AppStrings.battleTitleHintSpeed, style: textTheme.bodyMedium),
            const SizedBox(height: 24),
            KeepWordsText(AppStrings.soloDeadlineLabel, style: textTheme.titleSmall),
            const SizedBox(height: 8),
            SoloDurationPicker(
              initialMinutes: _minutes ?? soloDefaultDurationMinutes,
              enabled: !blocked,
              onChanged: (minutes) => setState(() => _minutes = minutes),
            ),
            const SizedBox(height: 16),
            KeepWordsText(AppStrings.soloStartRuleWindow(setup.startWindowMinutes), style: textTheme.bodyMedium),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: canGenerate ? () => _generate() : null,
              child: _busy ? const AppLoader.small() : const KeepWordsText(AppStrings.soloMakeCriteria),
            ),
            if (limits != null) ...[
              const SizedBox(height: 8),
              KeepWordsText(AppStrings.battleCriteriaCallsLeft(limits.criteriaCallsLeft), style: textTheme.bodyMedium),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCriteria(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final error = _error;
    if (error != null) {
      return StatusMessage.error(
        message: criteriaErrorMessage(error),
        fill: true,
        action: FilledButton(
          onPressed: _busy ? null : () => _generate(),
          child: const KeepWordsText(AppStrings.retry),
        ),
      );
    }
    final result = _result;
    if (result == null) return const SizedBox.shrink();

    final backToInput = OutlinedButton(
      onPressed: _busy ? null : () => setState(() => _stage = _Stage.input),
      child: const KeepWordsText(AppStrings.battleCriteriaFixTitle),
    );

    if (!result.provable && !_editing) {
      // 혼자 도전은 speed로 요청하므로 "품질전만 불가"가 나올 수 없다 — 찍을 장면 없음 하나다.
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          AppPanel.tone(
            tone: AppTone.danger,
            title: AppStrings.soloCriteriaBlocked,
            child: KeepWordsText(result.blockReason ?? ''),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : () => _generate(skipCache: true),
            child: _busy ? const AppLoader.small() : const KeepWordsText(AppStrings.battleCriteriaRecheckBlocked),
          ),
          const SizedBox(height: 8),
          backToInput,
        ],
      );
    }

    final editError = _editing ? validateCriteriaList(_edited) : null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        KeepWordsText(_title, style: textTheme.titleMedium),
        const SizedBox(height: 16),
        if (!result.provable) ...[
          // 재검사가 고친 기준을 막았다. 편집은 계속할 수 있다.
          AppPanel.tone(
            tone: AppTone.danger,
            title: AppStrings.criteriaEditBlocked,
            child: KeepWordsText(result.blockReason ?? ''),
          ),
          const SizedBox(height: 16),
        ],
        if (_editing)
          CriteriaEditor(
            title: AppStrings.battleCriteriaMinTitle,
            hint: AppStrings.battleCriteriaMinHint,
            items: _edited,
            enabled: !_busy,
            onChanged: (items) => setState(() => _edited = items),
          )
        else
          CriteriaListBlock(
            title: AppStrings.battleCriteriaMinTitle,
            hint: AppStrings.battleCriteriaMinHint,
            items: result.minCriteria,
          ),
        if (editError != null) ...[
          const SizedBox(height: 8),
          KeepWordsText(editError, style: textTheme.bodyMedium),
        ],
        const SizedBox(height: 24),
        if (_editing && (_changed || !result.provable))
          FilledButton(
            onPressed: _busy || editError != null ? null : _recheck,
            child: _busy ? const AppLoader.small() : const KeepWordsText(AppStrings.battleCriteriaRecheck),
          )
        else
          FilledButton(
            onPressed: _busy ? null : _openStartSheet,
            child: const KeepWordsText(AppStrings.soloStartWithCriteria),
          ),
        const SizedBox(height: 8),
        if (_editing)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _editing = false;
                      _edited = [...result.minCriteria];
                    }),
            child: const KeepWordsText(AppStrings.battleCriteriaRevert),
          )
        else ...[
          OutlinedButton(
            onPressed: _busy ? null : () => setState(() => _editing = true),
            child: const KeepWordsText(AppStrings.battleCriteriaEdit),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : () => _generate(skipCache: true),
            child: const KeepWordsText(AppStrings.battleCriteriaRegenerate),
          ),
        ],
        const SizedBox(height: 8),
        backToInput,
      ],
    );
  }
}
