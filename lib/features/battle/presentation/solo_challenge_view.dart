import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/strings.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/app_button_styles.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/app_tag.dart';
import '../../../core/widgets/evidence_photo_frame.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../../../core/widgets/status_message.dart';
import '../../../core/widgets/time_ticker.dart';
import '../data/evidence_camera.dart';
import '../domain/battle_providers.dart';
import '../domain/solo_detail.dart';
import '../domain/solo_rules.dart';
import 'battle_detail_screen.dart';
import 'criteria_views.dart';
import 'evidence_section.dart';
import 'solo_start_sheet.dart';

/// 혼자 도전 상세(진행 중·결과, design §5.4·§5.6). `BattleDetailScreen`이 `is_solo`인 대결을 여기로
/// 갈라 그린다 — 상대 카드·VS 인트로·판정 섹션이 없다.
///
/// 단계는 [SoloDetail.phaseAt](= `soloPhaseOf`)이 서버 값에서 고른다. 화면의 카운트다운은 표시용이고
/// 끝났는지는 서버가 정한다: 화면 시계로 끝난 단계(`settling`)가 되면 깨우기(`settle_my_solo_challenges`)를
/// 부르고 다시 읽는다.
class SoloChallengeView extends ConsumerWidget {
  const SoloChallengeView({super.key, required this.battleId});

  final String battleId;

  Future<void> _forfeit(BuildContext context, WidgetRef ref, SoloDetail detail) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const KeepWordsText(AppStrings.soloForfeitConfirmTitle),
        content: KeepWordsText(AppStrings.soloForfeitConfirm(detail.streak)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const KeepWordsText(AppStrings.cancel),
          ),
          FilledButton(
            style: AppButtonStyles.danger,
            onPressed: () => Navigator.of(context).pop(true),
            child: const KeepWordsText(AppStrings.battleForfeit),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(battleRepositoryProvider).forfeitBattle(battleId);
      messenger.showSnackBar(const SnackBar(content: KeepWordsText(AppStrings.battleForfeitDone)));
    } catch (error) {
      debugPrint('forfeit solo failed: $error');
      messenger.showSnackBar(SnackBar(
        content: KeepWordsText(
          isSoloAlreadySettled(error) ? AppStrings.soloAlreadySettled : AppStrings.battleForfeitFailed,
        ),
      ));
    }
    _refresh(ref);
  }

  void _refresh(WidgetRef ref) {
    ref.invalidate(soloDetailProvider(battleId));
    ref.invalidate(soloSetupProvider);
    ref.invalidate(mySoloSummariesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(soloDetailProvider(battleId));
    final detail = detailAsync.value;

    return Scaffold(
      appBar: AppBar(
        title: KeepWordsText(detail?.battle.title ?? AppStrings.soloEntryTitle),
        actions: [
          if (detail != null && detail.isActive)
            PopupMenuButton<String>(
              onSelected: (_) => _forfeit(context, ref, detail),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'forfeit', child: KeepWordsText(AppStrings.battleForfeit)),
              ],
            ),
        ],
      ),
      body: detailAsync.when(
        data: (detail) => TimeTicker(
          nextChange: (now) => _nextChange(detail, now),
          builder: (context, now) {
            final phase = detail.phaseAt(now);
            return _SoloPoller(
              battleId: battleId,
              phase: phase,
              child: RefreshIndicator(
                onRefresh: () => ref.refresh(soloDetailProvider(battleId).future),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  children: [
                    _Header(detail: detail, phase: phase),
                    const SizedBox(height: 16),
                    CriteriaChecklistBox(items: detail.battle.minCriteria),
                    const SizedBox(height: 24),
                    if (detail.isActive)
                      _SoloProgress(detail: detail, phase: phase, now: now, onChanged: () => _refresh(ref))
                    else
                      _SoloResult(detail: detail, phase: phase),
                  ],
                ),
              ),
            );
          },
        ),
        loading: () => const StatusMessage.loading(message: AppStrings.soloEntryTitle, fill: true),
        error: (error, _) {
          debugPrint('soloDetailProvider error: $error');
          return StatusMessage.error(
            message: AppStrings.soloLoadFailed,
            fill: true,
            action: FilledButton(
              onPressed: () => ref.invalidate(soloDetailProvider(battleId)),
              child: const KeepWordsText(AppStrings.retry),
            ),
          );
        },
      ),
    );
  }

  /// 카운트다운 단계는 1초마다, 마감 줄은 1분마다, 그 밖은 다시 그릴 일이 없다.
  static Duration? _nextChange(SoloDetail detail, DateTime now) {
    if (!detail.isActive) return null;
    return switch (detail.phaseAt(now)) {
      SoloPhase.startWindow || SoloPhase.retryGrace => const Duration(seconds: 1),
      SoloPhase.working || SoloPhase.retryAvailable =>
        detail.deadlineAt.difference(now) < const Duration(minutes: 2)
            ? const Duration(seconds: 1)
            : const Duration(seconds: 30),
      _ => null,
    };
  }
}

/// 보이는 동안만 도는 재조회. 판정 중은 5초, 정산 대기는 깨우기 후 3초(30초 뒤부터 15초).
class _SoloPoller extends ConsumerStatefulWidget {
  const _SoloPoller({required this.battleId, required this.phase, required this.child});

  final String battleId;
  final SoloPhase phase;
  final Widget child;

  @override
  ConsumerState<_SoloPoller> createState() => _SoloPollerState();
}

class _SoloPollerState extends ConsumerState<_SoloPoller> {
  Timer? _timer;
  DateTime? _settlingSince;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_SoloPoller old) {
    super.didUpdateWidget(old);
    if (old.phase != widget.phase) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    switch (widget.phase) {
      case SoloPhase.judging:
        _settlingSince = null;
        _timer = Timer.periodic(const Duration(seconds: 5), (_) => _reload(wake: false));
      case SoloPhase.settling:
        _settlingSince ??= DateTime.now();
        // 카운트다운이 0이 된 그 자리에서 한 번 바로 깨운다.
        unawaited(_reload(wake: true));
        _scheduleSettling();
      default:
        _settlingSince = null;
    }
  }

  void _scheduleSettling() {
    final since = _settlingSince ?? DateTime.now();
    final interval = DateTime.now().difference(since) < const Duration(seconds: 30)
        ? const Duration(seconds: 3)
        : const Duration(seconds: 15);
    _timer = Timer(interval, () async {
      await _reload(wake: true);
      if (mounted && widget.phase == SoloPhase.settling) _scheduleSettling();
    });
  }

  Future<void> _reload({required bool wake}) async {
    if (!mounted) return;
    // 깨우기 실패는 debugPrint만 남긴다(wakeSoloSettlement - CLAUDE.md 예외).
    if (wake) await wakeSoloSettlement(ref.read(battleRepositoryProvider));
    if (!mounted) return;
    ref.invalidate(soloDetailProvider(widget.battleId));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Header extends StatelessWidget {
  const _Header({required this.detail, required this.phase});

  final SoloDetail detail;
  final SoloPhase phase;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final streakLine = detail.isActive
        ? soloStreakLine(SoloStreakPlace.atRisk, detail.streak)
        : soloStreakLine(
            SoloStreakPlace.result,
            detail.streak,
            status: detail.status,
            result: detail.solo.result,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            KeepWordsText(detail.battle.title, style: textTheme.titleMedium),
            const AppTag(label: AppStrings.soloTag, style: neutralTagStyle),
          ],
        ),
        const SizedBox(height: 8),
        KeepWordsText(streakLine, style: textTheme.bodyMedium),
      ],
    );
  }
}

/// 진행 중: 단계별 안내 + 촬영 → 미리보기 → 보내기.
class _SoloProgress extends ConsumerStatefulWidget {
  const _SoloProgress({
    required this.detail,
    required this.phase,
    required this.now,
    required this.onChanged,
  });

  final SoloDetail detail;
  final SoloPhase phase;
  final DateTime now;
  final VoidCallback onChanged;

  @override
  ConsumerState<_SoloProgress> createState() => _SoloProgressState();
}

enum _Busy { none, uploading, submittingStart, judgingFinish }

class _SoloProgressState extends ConsumerState<_SoloProgress> {
  EvidenceShot? _shot;
  String? _shotKind;
  _Busy _busy = _Busy.none;
  bool _judgingDelayed = false;

  Future<void> _capture(String kind) async {
    try {
      final shot = await ref.read(evidenceCameraProvider).capture();
      if (shot == null || !mounted) return;
      setState(() {
        _shot = shot;
        _shotKind = kind;
      });
    } catch (error) {
      debugPrint('solo capture failed: $error');
      if (mounted) _snack(AppStrings.battleEvidenceCaptureFailed);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: KeepWordsText(message)));
  }

  Future<void> _send() async {
    final shot = _shot;
    final kind = _shotKind;
    if (shot == null || kind == null) return;
    final detail = widget.detail;
    final wasInGrace = widget.phase == SoloPhase.retryGrace;
    final repo = ref.read(battleRepositoryProvider);
    setState(() => _busy = _Busy.uploading);
    try {
      final path = await repo.uploadEvidencePhoto(battleId: detail.battle.id, bytes: shot.bytes);
      if (mounted) setState(() => _busy = kind == 'start' ? _Busy.submittingStart : _Busy.judgingFinish);
      final result = await repo.submitSoloEvidence(
        battleId: detail.battle.id,
        objectPath: path,
        capturedAt: shot.capturedAt,
        kind: kind,
      );
      if (!mounted) return;
      setState(() {
        _busy = _Busy.none;
        _shot = null;
        _shotKind = null;
        _judgingDelayed = result.isJudgingDelayed;
      });
    } catch (error) {
      debugPrint('submitSoloEvidence failed: $error');
      if (!mounted) return;
      setState(() => _busy = _Busy.none);
      // 거부된 사진은 제출로 치지 않는다 — 창·기한이 남았으면 같은 버튼이 그대로 있다.
      _snack(soloEvidenceErrorMessage(error, wasInGrace: wasInGrace));
      if (soloErrorNeedsSettle(error)) await wakeSoloSettlement(repo);
    }
    // 응답에서 결과를 고르지 않는다 — 서버 값을 다시 읽는다.
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final detail = widget.detail;
    final now = widget.now;

    if (_busy != _Busy.none) {
      return StatusMessage.loading(
        message: switch (_busy) {
          _Busy.uploading => AppStrings.battleEvidenceUploading,
          _Busy.submittingStart => AppStrings.soloStartSubmitting,
          _ => AppStrings.soloFinishJudging,
        },
      );
    }

    final shot = _shot;
    if (shot != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeepWordsText(
            _shotKind == 'start' ? AppStrings.soloStartPhotoLabel : AppStrings.soloFinishPhotoLabel,
            style: textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          EvidencePhotoFrame.large(image: MemoryImage(shot.bytes)),
          const SizedBox(height: 12),
          FilledButton(onPressed: _send, child: const KeepWordsText(AppStrings.battleEvidenceSubmit)),
          const SizedBox(height: 8),
          KeepWordsText(AppStrings.battleEvidenceCaptureWindow, style: textTheme.bodyMedium),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _capture(_shotKind!),
            icon: const Icon(AppIcons.retry),
            label: const KeepWordsText(AppStrings.battleEvidenceRetake),
          ),
        ],
      );
    }

    final deadlineLine = KeepWordsText(soloDeadlineLine(detail.deadlineAt, now), style: textTheme.bodyMedium);
    final finishPhoto = detail.finish?.objectPath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: switch (widget.phase) {
        SoloPhase.startWindow => [
            KeepWordsText(
              detail.startWindowIsDeadline
                  ? AppStrings.soloStartAndFinishCountdown(
                      soloCountdownLabel(detail.solo.startWindowUntil.difference(now)))
                  : AppStrings.soloStartWindowCountdown(
                      soloCountdownLabel(detail.solo.startWindowUntil.difference(now))),
              style: textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            KeepWordsText(AppStrings.soloStartPhotoGuide, style: textTheme.bodyMedium),
            if (!detail.startWindowIsDeadline) ...[const SizedBox(height: 4), deadlineLine],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _capture('start'),
              icon: const Icon(AppIcons.camera),
              label: const KeepWordsText(AppStrings.soloShootStart),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => _capture('finish'),
              child: const KeepWordsText(AppStrings.soloShootFinishNow),
            ),
            const SizedBox(height: 4),
            KeepWordsText(AppStrings.soloFinishNowHint, style: textTheme.bodySmall),
          ],
        SoloPhase.working => [
            deadlineLine,
            const SizedBox(height: 8),
            KeepWordsText(
              detail.solo.startProof == 'photo' && detail.solo.startProvedAt != null
                  ? AppStrings.soloStartProvedAt(formatEvidenceTime(detail.solo.startProvedAt!))
                  : AppStrings.soloStartProvedByFinish,
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _capture('finish'),
              icon: const Icon(AppIcons.camera),
              label: const KeepWordsText(AppStrings.soloShootFinish),
            ),
          ],
        SoloPhase.judging => [
            AppPanel.tone(
              tone: AppTone.info,
              icon: AppIcons.aiReview,
              child: KeepWordsText(
                _judgingDelayed
                    ? AppStrings.soloJudgingDelayed(detail.retryGraceMinutes)
                    : AppStrings.soloJudging,
              ),
            ),
            if (finishPhoto != null) ...[const SizedBox(height: 12), _StoredPhoto(path: finishPhoto)],
          ],
        SoloPhase.retryAvailable || SoloPhase.retryGrace => [
            AppPanel.tone(
              tone: AppTone.danger,
              title: AppStrings.soloRetryTitle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (detail.finish?.reason != null) ...[
                    KeepWordsText(detail.finish!.reason!),
                    const SizedBox(height: 8),
                  ],
                  KeepWordsText(
                    widget.phase == SoloPhase.retryGrace
                        ? AppStrings.soloRetryGraceBody(detail.retryGraceMinutes)
                        : AppStrings.soloRetryBody,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (widget.phase == SoloPhase.retryGrace || detail.solo.retryDeadlineAt != null)
              KeepWordsText(
                AppStrings.soloRetryGraceCountdown(soloCountdownLabel(detail.resubmitUntil.difference(now))),
                style: widget.phase == SoloPhase.retryGrace ? textTheme.headlineSmall : textTheme.bodyMedium,
              )
            else
              deadlineLine,
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _capture('finish'),
              icon: const Icon(AppIcons.retry),
              label: const KeepWordsText(AppStrings.soloShootAgain),
            ),
          ],
        _ => [const StatusMessage.loading(message: AppStrings.soloSettling)],
      },
    );
  }
}

/// 서명 URL로 그리는 저장된 사진(내 사진만 — 혼자 도전에는 상대가 없다).
class _StoredPhoto extends ConsumerWidget {
  const _StoredPhoto({required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final urlAsync = ref.watch(evidencePhotoUrlProvider(path));
    return urlAsync.when(
      data: (url) => EvidencePhotoFrame.thumbnail(image: NetworkImage(url)),
      loading: () => const EvidencePhotoFrame.thumbnail(),
      error: (error, _) {
        debugPrint('evidencePhotoUrlProvider (solo) error: $error');
        return EvidencePhotoFrame.thumbnail(
          failed: true,
          onRetry: () => ref.invalidate(evidencePhotoUrlProvider(path)),
        );
      },
    );
  }
}

/// 결과(design §5.6). 제목·부제·점수는 서버 값(status·result·score_delta_applied)에서만 고른다.
class _SoloResult extends ConsumerWidget {
  const _SoloResult({required this.detail, required this.phase});

  final SoloDetail detail;

  /// 결과 단계(kept·missed·voided·cancelled). [soloPhaseOf]가 서버 값에서 고른 것이다.
  final SoloPhase phase;

  Future<void> _replay(BuildContext context, WidgetRef ref) async {
    final id = await showSoloStartSheet(
      context,
      ref,
      SoloReplayStart(
        title: detail.battle.title,
        minCriteria: detail.battle.minCriteria,
        sourceBattleId: detail.battle.id,
        previousDurationMinutes: detail.battle.durationMinutes,
      ),
    );
    if (id == null || !context.mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => BattleDetailScreen(battleId: id)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final status = detail.status;
    final result = detail.solo.result;
    final subtitle = soloResultSubtitle(
      status: status,
      result: result,
      startWindowMinutes: detail.startWindowMinutes,
    );
    final delta = detail.scoreDelta;
    // 다시 걸기 입구도 도메인 함수가 정한다(서버 start_solo_replay가 같은 검사를 다시 한다).
    final canReplay = canReplaySolo(
      isSolo: detail.battle.isSolo,
      creatorId: detail.battle.creatorId,
      myId: detail.me.userId,
      status: status,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPanel.tone(
          tone: switch (phase) {
            SoloPhase.kept => AppTone.success,
            SoloPhase.missed => AppTone.danger,
            _ => AppTone.neutral,
          },
          title: soloResultTitle(status: status, result: result),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subtitle != null) KeepWordsText(subtitle),
              if (delta != null) ...[
                const SizedBox(height: 4),
                KeepWordsText(
                  delta == 0
                      ? '${AppStrings.notificationScoreUnchanged} · ${AppStrings.battleScoreFloorNote}'
                      : AppStrings.battleScoreDelta(delta),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        KeepWordsText(AppStrings.soloStartPhotoLabel, style: textTheme.titleSmall),
        const SizedBox(height: 8),
        if (detail.solo.startPhotoPath != null) ...[
          _StoredPhoto(path: detail.solo.startPhotoPath!),
          if (detail.solo.startProvedAt != null)
            KeepWordsText(
              AppStrings.soloStartProvedAt(formatEvidenceTime(detail.solo.startProvedAt!)),
              style: textTheme.bodySmall,
            ),
        ] else if (detail.solo.startProof == 'finish')
          KeepWordsText(AppStrings.soloStartProvedByFinish, style: textTheme.bodySmall),
        if (detail.finish != null) ...[
          const SizedBox(height: 24),
          KeepWordsText(AppStrings.soloFinishPhotoLabel, style: textTheme.titleSmall),
          const SizedBox(height: 8),
          if (detail.finish!.objectPath != null) _StoredPhoto(path: detail.finish!.objectPath!),
          if (detail.finish!.verdictSource == 'ai') ...[
            const SizedBox(height: 8),
            KeepWordsText(AppStrings.soloJudgedByAi, style: textTheme.bodySmall),
          ],
          if (detail.finish!.reason != null) KeepWordsText(detail.finish!.reason!, style: textTheme.bodyMedium),
        ],
        if (canReplay) ...[
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => _replay(context, ref),
            child: const KeepWordsText(AppStrings.soloReplay),
          ),
        ],
      ],
    );
  }
}
