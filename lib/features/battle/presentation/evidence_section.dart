import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/strings.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/evidence_photo_frame.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../../../core/widgets/status_message.dart';
import '../data/battle_submission.dart';
import '../data/evidence_camera.dart';
import '../domain/battle_detail.dart';
import '../domain/battle_providers.dart';
import '../domain/bot_battle_rules.dart';
import '../domain/submission_rules.dart';
import 'bot_self_judgment.dart';

/// 내 증거 영역: 촬영 → 미리보기 → 제출(또는 교체).
///
/// 제출 즉시 판정하지 않는다 — 판정은 마감(또는 양쪽 제출) 뒤 상호 판정 창에서 일어나고,
/// 그 화면은 4단계에서 만든다. 여기서는 "낼 수 있는가"만 다룬다.
///
/// 속도전은 상대가 아직 내지 않은 동안에만 사진을 바꿀 수 있고, 바꾸면 제출 시각이 다시
/// 기록된다. 품질전은 한 번만 낼 수 있다(확인 다이얼로그).
///
/// 활성화 판단은 전부 [BattleDetail]의 getter가 하고, 같은 검사를 서버가 다시 한다.
/// 이 위젯은 승패를 계산하지 않는다 — 서버가 준 값을 그대로 보여 준다.
class MyEvidenceSection extends ConsumerStatefulWidget {
  const MyEvidenceSection({super.key, required this.detail});

  final BattleDetail detail;

  @override
  ConsumerState<MyEvidenceSection> createState() => _MyEvidenceSectionState();
}

enum _Stage { idle, uploading, submitting }

class _MyEvidenceSectionState extends ConsumerState<MyEvidenceSection> {
  EvidenceShot? _shot;

  _Stage _stage = _Stage.idle;

  /// 내가 판정하는 연습 대결에서만 쓰는 단계(spec T16). 전이는 전부 순수 함수가 정한다
  /// ([botSelfJudgeStepAfterVerdict]·[botSelfJudgeStepAfterConfirm]) — 그래서 "확인하지 않은
  /// 통과가 기록되지 않는다"를 테스트로 고정할 수 있다.
  BotSelfJudgeStep _selfStep = BotSelfJudgeStep.shooting;

  bool get _busy => _stage != _Stage.idle;

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: KeepWordsText(message)));
  }

  Future<void> _capture() async {
    try {
      final shot = await ref.read(evidenceCameraProvider).capture();
      if (shot == null || !mounted) return;
      setState(() {
        _shot = shot;
        // 찍었으면 다음은 판정이다(바꿀 때마다 다시 묻는다 — T17).
        _selfStep = BotSelfJudgeStep.judging;
      });
    } catch (error) {
      debugPrint('evidence capture failed: $error');
      if (mounted) _showSnackBar(AppStrings.battleEvidenceCaptureFailed);
    }
  }

  /// 판정 자리에서 통과/미달을 눌렀을 때.
  ///
  /// **통과는 확인 한 겹을 거친다**(T18). 그 사이에는 아무 네트워크 호출도 일어나지 않으므로
  /// 물러나면 서버에도 Storage에도 흔적이 없다 — 판정하지 않은 상태로 돌아간다.
  Future<void> _selfVerdict(bool passed) async {
    final shot = _shot;
    if (shot == null) return;

    final next = botSelfJudgeStepAfterVerdict(passed);
    setState(() => _selfStep = next);

    if (next == BotSelfJudgeStep.confirming) {
      final confirmed = await showBotSelfPassConfirmSheet(
        context,
        photo: MemoryImage(shot.bytes),
        minCriteria: widget.detail.battle.minCriteria,
      );
      if (!mounted) return;
      final after = botSelfJudgeStepAfterConfirm(confirmed == true);
      setState(() => _selfStep = after);
      if (after != BotSelfJudgeStep.submitting) return;
    }

    await _submit(selfVerdict: passed);
  }

  /// [selfVerdict]는 **내가 판정하는 연습 대결에서만** 넘긴다. 사람 대결·AI 판정 연습에 넘기면
  /// 서버가 거부한다(`BOT_SELF_VERDICT_FORBIDDEN`) — 그 거부가 자기 판정이 사람 대결로 번지는
  /// 길을 닫는다.
  Future<void> _submit({bool? selfVerdict}) async {
    final shot = _shot;
    if (shot == null) return;

    final battleId = widget.detail.battle.id;
    final repository = ref.read(battleRepositoryProvider);

    setState(() => _stage = _Stage.uploading);
    try {
      final path = await repository.uploadEvidencePhoto(battleId: battleId, bytes: shot.bytes);
      if (mounted) setState(() => _stage = _Stage.submitting);

      await repository.submitEvidence(
        battleId: battleId,
        objectPath: path,
        capturedAt: shot.capturedAt,
        selfVerdict: selfVerdict,
      );

      // 결과는 서버에 남는다. 화면은 다시 읽어 상태·제출 여부·판정 결론을 서버 값으로 맞춘다.
      ref.invalidate(battleDetailProvider(battleId));
      ref.invalidate(myBattlesProvider);

      if (!mounted) return;
      setState(() {
        _stage = _Stage.idle;
        _shot = null;
        _selfStep = BotSelfJudgeStep.shooting;
      });
    } catch (error) {
      debugPrint('submitEvidence failed: $error');
      if (!mounted) return;
      setState(() {
        _stage = _Stage.idle;
        // 판정 자리로 되돌린다 — 사진은 그대로 들고 있으므로 다시 판정하거나 다시 찍을 수 있다.
        if (_selfStep != BotSelfJudgeStep.shooting) _selfStep = BotSelfJudgeStep.judging;
      });
      // 거부(촬영 시각·마감·잠금)는 코드별 문구로 알린다. 연습 대결에서 교체가 잠겼으면 그 이유가
      // "봇이 완료했다"이고, 그 순간 결과도 정해져 있다 — 다시 읽으면 상세 provider가 정산을
      // 깨워 결과를 보여 준다.
      _showSnackBar(submissionErrorMessage(error, isBot: widget.detail.isBot));
      ref.invalidate(battleDetailProvider(battleId));
    }
  }

  /// 품질전은 재제출이 없다(결정 14). 실수로 한 번 누르면 그 사진으로 끝나므로 반드시 확인받는다.
  Future<void> _confirmAndSubmitQuality() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const KeepWordsText(AppStrings.battleEvidenceQualityConfirmTitle),
        content: const KeepWordsText(AppStrings.battleEvidenceQualityConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const KeepWordsText(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const KeepWordsText(AppStrings.battleEvidenceSubmit),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _submit();
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;

    return AppPanel.flat(
      title: AppStrings.battleEvidenceSectionTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _buildBody(context, detail),
      ),
    );
  }

  List<Widget> _buildBody(BuildContext context, BattleDetail detail) {
    if (_busy) {
      return [
        StatusMessage.loading(
          message: _stage == _Stage.uploading
              ? AppStrings.battleEvidenceUploading
              : AppStrings.battleEvidenceSubmitting,
        ),
      ];
    }

    return detail.isSpeed ? _speedBody(context, detail) : _qualityBody(context, detail);
  }

  List<Widget> _speedBody(BuildContext context, BattleDetail detail) {
    final shot = _shot;
    if (shot != null) {
      // ** 내가 판정하는 연습 대결은 여기서 단계가 하나 늘어난다 **(spec T16): 제출 버튼 대신
      // 기준과 사진을 함께 보며 통과/미달을 고르고, 제출은 그 선택의 결과로 일어난다.
      // 기존 속도전 흐름(사람 대결·AI 판정 연습·과거 기록)은 한 줄도 바뀌지 않는다.
      if (detail.isSelfJudged) {
        return [
          BotSelfJudgmentCard(
            photo: MemoryImage(shot.bytes),
            minCriteria: detail.battle.minCriteria,
            onVerdict: _busy ? null : _selfVerdict,
            onRetake: _busy ? null : _capture,
          ),
        ];
      }

      return [
        EvidencePhotoFrame.large(image: MemoryImage(shot.bytes)),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _submit,
          child: const KeepWordsText(AppStrings.battleEvidenceSubmit),
        ),
        const SizedBox(height: 8),
        // 서버는 업로드를 다 받은 뒤에 10분을 넘긴 사진을 거부한다. 그 전에 한 번 말해 둔다.
        KeepWordsText(
          AppStrings.battleEvidenceCaptureWindow,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _capture,
          icon: const Icon(AppIcons.retry),
          label: const KeepWordsText(AppStrings.battleEvidenceRetake),
        ),
      ];
    }

    // 낸 사진은 내가 언제든 볼 수 있다(서버도 내 행은 가리지 않는다). 무엇이 판정 대상인지
    // 보이지 않으면 교체할지 말지 정할 수 없다.
    if (detail.me.hasSubmitted) {
      final mine = _MySubmittedPhoto(detail: detail);
      // 미달로 판정한 사진은 **유효한 완료가 아니다.** 봇이 완료하기 전이면 다시 찍어 다시 판정할
      // 수 있다(T17) — 그 길이 보이지 않으면 사용자가 졌다고 생각하고 화면을 떠난다.
      final failedSelf = detail.isSelfJudged && detail.myMeetsCriteria == false;

      if (detail.isReplacingEvidence) {
        // "상대가 제출하기 전까지 바꿀 수 있어요"가 안내 블록과 아래 힌트에 두 번 나왔다 → 블록을 뺀다
        // (redesign 후속 결정 7). 힌트에는 "바꾸면 제출 시각이 다시 기록돼요"가 함께 있어 그쪽을 남긴다.
        // 제출했다는 사실은 위 내 사진이 말한다.
        return [
          mine,
          if (failedSelf) ...[
            const SizedBox(height: 8),
            AppPanel.tone(
              tone: AppTone.neutral,
              icon: AppIcons.fail,
              child: KeepWordsText(AppStrings.botBattleSelfFailedNotice),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _capture,
            icon: const Icon(AppIcons.retry),
            label: const KeepWordsText(AppStrings.battleEvidenceReplace),
          ),
          const SizedBox(height: 8),
          KeepWordsText(
            AppStrings.battleEvidenceReplaceHint,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ];
      }

      // 마감이 지났는데 아직 정산 전이면 교체도 서버가 거부한다. 버튼을 보여 주지 않는다
      // (내가 판정하는 길에서 미달로 끝났다면 그 사실만 남는다 — 다시 찍을 길이 이미 닫혔다).
      return [
        mine,
        if (failedSelf) ...[
          const SizedBox(height: 8),
          AppPanel.tone(
            tone: AppTone.neutral,
            icon: AppIcons.fail,
            child: KeepWordsText(AppStrings.botBattleSelfFailedNotice),
          ),
        ],
        const SizedBox(height: 12),
        const AppPanel.tone(
          tone: AppTone.neutral,
          icon: AppIcons.clock,
          child: KeepWordsText(AppStrings.battleDeadlinePassed),
        ),
      ];
    }

    // 마감이 지났는데 아직 정산 전이면 낼 수 없다(서버도 거부한다).
    if (!detail.canSubmitEvidence) {
      return [
        if (detail.isPastDeadline(DateTime.now()))
          const AppPanel.tone(
            tone: AppTone.neutral,
            icon: AppIcons.clock,
            child: KeepWordsText(AppStrings.battleDeadlinePassed),
          ),
      ];
    }

    return [
      FilledButton.icon(
        onPressed: _capture,
        icon: const Icon(AppIcons.camera),
        label: const KeepWordsText(AppStrings.battleEvidenceTakePhoto),
      ),
    ];
  }

  /// 품질전: 한 번 내면 상대를 기다리고, 두 사진이 모두 올라오면 판정 창이 열린다.
  /// 판정 결과(승패·사유)는 종결 뒤 결과 배너가 서버 값으로 보여 준다 — 여기서는 판단하지 않는다.
  List<Widget> _qualityBody(BuildContext context, BattleDetail detail) {
    if (detail.me.hasSubmitted) {
      return [
        _MySubmittedPhoto(detail: detail),
        const SizedBox(height: 12),
        const AppPanel.tone(
          tone: AppTone.success,
          title: AppStrings.battleEvidenceQualitySubmittedTitle,
          child: KeepWordsText(AppStrings.battleEvidenceQualityWaiting),
        ),
      ];
    }

    final shot = _shot;
    if (shot != null) {
      return [
        EvidencePhotoFrame.large(image: MemoryImage(shot.bytes)),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _confirmAndSubmitQuality,
          child: const KeepWordsText(AppStrings.battleEvidenceQualitySubmit),
        ),
        const SizedBox(height: 8),
        // 품질전도 같은 10분 제약을 받는다. 한 번만 낼 수 있어 거부당하면 더 아프다.
        KeepWordsText(
          AppStrings.battleEvidenceCaptureWindow,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _capture,
          icon: const Icon(AppIcons.retry),
          label: const KeepWordsText(AppStrings.battleEvidenceRetake),
        ),
      ];
    }

    // 마감이 지났는데 아직 정산 전이면 낼 수 없다(서버도 거부한다).
    if (!detail.canSubmitEvidence) {
      return const [
        AppPanel.tone(
          tone: AppTone.neutral,
          icon: AppIcons.clock,
          child: KeepWordsText(AppStrings.battleDeadlinePassed),
        ),
      ];
    }

    return [
      FilledButton.icon(
        onPressed: _capture,
        icon: const Icon(AppIcons.camera),
        label: const KeepWordsText(AppStrings.battleEvidenceTakePhoto),
      ),
      const SizedBox(height: 8),
      KeepWordsText(
        AppStrings.battleEvidenceQualityOnce,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    ];
  }
}

/// 지금 제출로 걸려 있는 내 사진. 서버가 내 행은 언제나 내주므로 진행 중에도 볼 수 있다.
/// 교체하면 이 사진이 바뀐다(행을 덮어쓴다).
class _MySubmittedPhoto extends StatelessWidget {
  const _MySubmittedPhoto({required this.detail});

  final BattleDetail detail;

  @override
  Widget build(BuildContext context) {
    final path = detail.mySubmission?.objectPath;
    // 제출 직후 서버를 다시 읽기 전이면 요약(has_submitted)만 먼저 참이 될 수 있다.
    if (path == null) return const SizedBox.shrink();
    return _SubmissionThumbnail(path: path);
  }
}

/// 상대 영역. 마감 전(판정 창이 열리기 전)에는 "제출했다"는 사실 하나만 보여 준다 —
/// 사진·시각·통과 여부는 서버가 내주지 않기 때문에 보여 줄 수도 없다(결정 D2).
class OpponentEvidenceSummary extends StatelessWidget {
  const OpponentEvidenceSummary({super.key, required this.detail});

  final BattleDetail detail;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    // 연습 봇은 사진을 내지 않는다. **빈 칸으로 두지도, 가짜 이미지로 채우지도 않고** 그 사실과
    // "기간 안 어느 시각에 완료한다"를 적는다. 그 시각은 적지 않는다(미리 알면 계산 문제가 된다).
    if (detail.isBot) {
      // 봇의 완료는 판정 대상이 아니고 내 사진만 판정받는다 — **그 비대칭을 숨기지 않고**
      // 누가 내 사진을 판정하는지 이 자리에서 말한다(과거 기록에는 할 말이 없어 줄이 없다).
      final judgeNotice = botJudgeNotice(detail.botJudge);

      return AppPanel.flat(
        title: AppStrings.battleEvidenceOpponentTitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KeepWordsText(AppStrings.botBattleNoEvidence, style: textTheme.bodyMedium),
            const SizedBox(height: 4),
            KeepWordsText(AppStrings.botBattleOpponentWaiting, style: textTheme.bodyMedium),
            if (judgeNotice != null) ...[
              const SizedBox(height: 4),
              KeepWordsText(judgeNotice, style: textTheme.bodyMedium),
            ],
          ],
        ),
      );
    }

    return AppPanel.flat(
      title: AppStrings.battleEvidenceOpponentTitle,
      child: KeepWordsText(
        detail.hasOpponentSubmitted
            ? AppStrings.battleEvidenceOpponentSubmitted
            : AppStrings.battleEvidenceOpponentWaiting,
        style: textTheme.bodyMedium,
      ),
    );
  }
}

/// 판정 창이 열리거나 종결된 뒤 공개되는 양쪽 증거(사진 + 사유, 있으면).
///
/// 그전에는 서버(RLS)가 상대 제출 행을 아예 내주지 않으므로 이 위젯이 그릴 것도 없다.
/// 공개 시점도 서버가 정하고, 화면은 받은 행을 그대로 보여 주기만 한다.
class RevealedEvidenceSection extends StatelessWidget {
  const RevealedEvidenceSection({super.key, required this.detail});

  final BattleDetail detail;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPanel.flat(
          title: AppStrings.battleEvidenceSectionTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _submissionOrEmpty(detail.mySubmission),
              // 누가 내 사진을 판정했는지. **서버가 기록한 `verdict_source`·`meets_criteria`가
              // 유일한 근거다**(앱은 추론하지 않는다). 결과를 "앱이 인정함"이 아니라 "내가
              // 인정함"으로 말하는 자리이고, 과거 기록(`auto`)에는 아무 줄도 그리지 않는다.
              if (detail.myVerdictLine != null) ...[
                const SizedBox(height: 8),
                KeepWordsText(
                  detail.myVerdictLine!,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        AppPanel.flat(
          title: AppStrings.battleEvidenceOpponentTitle,
          child: detail.isBot
              ? _BotDoneTile(doneAt: detail.botDoneAt)
              : _submissionOrEmpty(detail.opponentSubmission),
        ),
      ],
    );
  }

  // 한 번도 내지 않은 채 끝난 대결(마감 무승부, 포기 등)도 있다.
  Widget _submissionOrEmpty(BattleSubmission? submission) {
    if (submission == null) return const KeepWordsText(AppStrings.battleEvidenceNoSubmission);
    return _SubmissionTile(submission: submission);
  }
}

/// 종결 뒤의 봇 칸. 사진 자리를 비우지 않고 **봇의 완료 시각 + 사진을 내지 않는다는 사실**을 둔다.
/// 시각은 서버가 그 제출 행을 내준 뒤에만 있다(그전에는 조회 자체가 비어 온다).
class _BotDoneTile extends StatelessWidget {
  const _BotDoneTile({required this.doneAt});

  final DateTime? doneAt;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final doneAt = this.doneAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (doneAt != null) ...[
          KeepWordsText(
            '${AppStrings.botBattleDoneAtLabel} ${formatEvidenceTime(doneAt)}',
            style: AppText.numberSmall,
          ),
          const SizedBox(height: 8),
        ],
        KeepWordsText(AppStrings.botBattleNoEvidence, style: textTheme.bodyMedium),
      ],
    );
  }
}

/// 제출 한 건(시각, 사유, 사진).
class _SubmissionTile extends StatelessWidget {
  const _SubmissionTile({required this.submission});

  final BattleSubmission submission;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KeepWordsText(formatEvidenceTime(submission.submittedAt), style: AppText.numberSmall),
        if (submission.reason != null) ...[
          const SizedBox(height: 8),
          KeepWordsText(submission.reason!, style: textTheme.bodyMedium),
        ],
        if (submission.objectPath != null) ...[
          const SizedBox(height: 8),
          _SubmissionThumbnail(path: submission.objectPath!),
        ],
      ],
    );
  }
}

/// 비공개 버킷이라 볼 때마다 짧은 수명의 서명 URL을 받는다.
class _SubmissionThumbnail extends ConsumerWidget {
  const _SubmissionThumbnail({required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final urlAsync = ref.watch(evidencePhotoUrlProvider(path));

    return urlAsync.when(
      data: (url) => EvidencePhotoFrame.thumbnail(image: NetworkImage(url)),
      loading: () => const EvidencePhotoFrame.thumbnail(),
      error: (error, stackTrace) {
        debugPrint('evidencePhotoUrlProvider error: $error');
        return EvidencePhotoFrame.thumbnail(
          failed: true,
          onRetry: () => ref.invalidate(evidencePhotoUrlProvider(path)),
        );
      },
    );
  }
}

/// 서버가 준 UTC 시각을 기기 시간대의 hh:mm으로. 대결 주기상 날짜는 군더더기다.
String formatEvidenceTime(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}
