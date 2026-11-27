import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/remaining_time.dart';
import '../../../core/strings.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_button_styles.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/app_tag.dart';
import '../../../core/widgets/initial_badge.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../../../core/widgets/status_message.dart';
import '../../../core/widgets/time_ticker.dart';
import '../data/player_card.dart';
import '../domain/battle_detail.dart';
import '../domain/battle_outcome.dart';
import '../domain/battle_providers.dart';
import '../domain/bot_battle_rules.dart';
import 'battle_chips.dart';
import 'evidence_section.dart';
import 'judgment_section.dart';
import 'player_card_view.dart';
import 'vs_intro.dart';

class BattleDetailScreen extends ConsumerWidget {
  const BattleDetailScreen({super.key, required this.battleId});

  final String battleId;

  // 포기는 곧 패배라 되돌릴 수 없다. 반드시 한 번 확인받는다.
  //
  // 봇전은 깎이는 점수가 다르고(1점), 서버가 "그 사이에 결과가 나왔다"며 거부할 수 있다 —
  // 봇의 목표 시각이 지난 판을 포기로 덮어쓰지 않으려고 forfeit_battle이 먼저 정산한 경우다
  // (reviewer W1). 그 거부는 실패가 아니라 사실이므로 화면을 다시 읽어 결과를 보여 준다.
  Future<void> _forfeit(BuildContext context, WidgetRef ref, {required bool isBot}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const KeepWordsText(AppStrings.battleForfeitConfirmTitle),
        content: KeepWordsText(
          isBot ? AppStrings.botBattleForfeitConfirm : AppStrings.battleForfeitConfirm,
        ),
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

    try {
      await ref.read(battleRepositoryProvider).forfeitBattle(battleId);
      ref.invalidate(battleDetailProvider(battleId));
      ref.invalidate(myBattlesProvider);
      if (context.mounted) _showSnackBar(context, AppStrings.battleForfeitDone);
    } catch (e) {
      debugPrint('forfeitBattle failed: $e');
      // 그 사이에 결과가 확정됐다면 화면이 옛 상태를 들고 있다. 다시 읽어 결과를 보여 준다.
      if (isBot && isBotAlreadySettled(e)) {
        ref.invalidate(battleDetailProvider(battleId));
        ref.invalidate(myBattlesProvider);
      }
      if (context.mounted) {
        _showSnackBar(
          context,
          isBot ? botBattleForfeitErrorMessage(e) : AppStrings.battleForfeitFailed,
        );
      }
    }
  }

  void _showSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: KeepWordsText(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailAsync = ref.watch(battleDetailProvider(battleId));

    return Scaffold(
      // 어느 대결을 보고 있는지가 제목이어야 한다. 목록으로 돌아가지 않아도 구분된다.
      appBar: AppBar(
        title: KeepWordsText(detailAsync.value?.battle.title ?? AppStrings.battleMyBattles),
      ),
      body: detailAsync.when(
        // 마감까지 남은 시간은 **시간이 흐르는 것만으로** 바뀐다. 화면을 그릴 때만 계산하면
        // 들어와서 보는 동안 숫자가 멈춰 있고(1분 속도전에서는 그게 화면의 전부다), 마감이
        // 지나도 제출 버튼이 열려 있는 것처럼 보인다 — 그래서 TimeTicker에 담는다.
        data: (detail) => TimeTicker(
          nextChange: (now) => _nextDeadlineChange(detail, now),
          builder: (context, now) => RefreshIndicator(
            onRefresh: () => ref.refresh(battleDetailProvider(battleId).future),
            child: ListView(
              // 화면 가장자리 20, 섹션 사이 24(redesign design 4.1).
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: [
                // 화면에 보이지 않는 판단 전용 조각. 배치는 바뀌지 않는다.
                _VsIntroOnFirstEntry(detail: detail),
                // 화면에 보이지 않는 판단 전용 조각. 봇전에서만 주기 재조회를 건다.
                _BotSettlePoll(detail: detail),
                _BattleHeader(detail: detail, now: now),
                const SizedBox(height: 24),
                _ResultBanner(detail: detail),
                // 연습 대결의 판정 창에서는 **묻는 것이 없다.** 내가 판정하는 길은 제출 자리에서
                // 이미 판정했고(창이 열리는 트랜잭션에서 종결된다), AI가 판정하는 길은 여기서
                // 기다린다 — 그것이 연습 대결이 이 자리에 머무는 유일한 경우다.
                if (detail.isJudging && detail.isBot)
                  AppPanel.tone(
                    tone: detail.botJudge == BotJudge.ai ? AppTone.info : AppTone.neutral,
                    icon: detail.botJudge == BotJudge.ai ? AppIcons.aiReview : AppIcons.info,
                    child: KeepWordsText(botBattleJudgingNotice(detail.botJudge)),
                  )
                // 상호 판정 창. 내 차례면 판정 섹션이 상대 사진을 크게 보여 주므로 양쪽 증거
                // 블록을 겹쳐 그리지 않는다. 판정을 보낸 뒤에는 두 사진을 함께 보여 준다.
                else if (detail.showsJudgmentQuestions) ...[
                  JudgmentSection(detail: detail),
                  if (!detail.isMyJudgmentTurn && detail.submissions.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    RevealedEvidenceSection(detail: detail),
                  ],
                ] else if (detail.isOngoing) ...[
                  MyEvidenceSection(detail: detail),
                  const SizedBox(height: 24),
                  OpponentEvidenceSummary(detail: detail),
                ]
                // 종결 뒤에는 서버가 상대 제출까지 내준다. 그때만 양쪽 이력을 함께 보여 준다.
                else if (detail.areSubmissionsRevealed && detail.submissions.isNotEmpty)
                  RevealedEvidenceSection(detail: detail),
                if (detail.canForfeit) ...[
                  const Divider(height: 48),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _forfeit(context, ref, isBot: detail.isBot),
                      // 위험 낮음: 위험 텍스트(투명 면 + danger, 누르는 동안 dangerPale + dangerDeep —
                      // design-judging-buttons 2.6 #13). 확인 대화상자가 따로 있다.
                      style: AppButtonStyles.dangerText,
                      icon: const Icon(AppIcons.flag),
                      label: const KeepWordsText(AppStrings.battleForfeit),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        // 점 세 개만 놓으면 빈 화면으로 읽힌다. 처음 기다리는 자리라 무엇을 기다리는지 적는다.
        loading: () => const StatusMessage.loading(
          message: AppStrings.loading,
          fill: true,
        ),
        // 실패하면 당겨서 새로고침도 쓸 수 없다(RefreshIndicator가 data 갈래 안에 있다).
        // 복구 수단이 "뒤로 갔다가 다시 들어오기"뿐이 되지 않게 이 자리에서 다시 읽는다.
        error: (error, stackTrace) {
          debugPrint('battleDetailProvider error: $error');
          return StatusMessage.error(
            message: AppStrings.battleLoadDetailFailed,
            fill: true,
            action: TextButton(
              onPressed: () => ref.invalidate(battleDetailProvider(battleId)),
              child: const KeepWordsText(AppStrings.retry),
            ),
          );
        },
      ),
    );
  }
}

/// 유형, 현재 상태, 진행 중이면 마감까지 남은 시간.
class _BattleHeader extends StatelessWidget {
  const _BattleHeader({required this.detail, required this.now});

  final BattleDetail detail;

  /// 두 줄이 **같은 시각**을 보도록 화면이 한 번 읽어 넘겨 준다(`TimeTicker`). 각자
  /// `DateTime.now()`를 읽으면 마감 경계에서 한 줄은 `마감됨`, 다른 줄은 `0초 남음`이 된다.
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    // 제출 창과 판정 창은 다른 시계다. 한 줄로 합치면 "1분 대결이 하루 걸린다"로 읽힌다.
    final submitDeadline = _submitDeadlineText(detail, now);
    final judgeDeadline = _judgeDeadlineText(detail, now);
    // 바뀌는 숫자의 폭이 흔들리지 않게 고정폭 숫자(design 3.2).
    final deadlineStyle = textTheme.bodyMedium!.merge(AppText.tabular);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 큰 배율에서 한 줄을 넘으면 칩이 다음 줄로 내려간다(design 9.2-4).
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            BattleTypeBadge(type: detail.battle.type),
            BattleStatusChip(status: detail.battle.status),
            // 봇임을 숨기지 않는다. 상대 이름(`연습 봇`)과 함께 두 번 말한다.
            // 새 팔레트 값을 만들지 않고 기존 중립 태그 모양을 쓴다.
            if (detail.isBot)
              const AppTag(label: AppStrings.botBattleBadge, style: neutralTagStyle),
            // **누가 판정했는지가 보인다**(spec): 판정자가 승부의 근거이므로 뭉개면 "왜 저번엔 AI
            // 판정 사유가 있었는데 이번엔 없지"를 설명받지 못한다. 과거 기록에는 태그가 없다.
            if (botJudgeTagLabel(detail.botJudge) case final judgeTag?)
              AppTag(label: judgeTag, style: neutralTagStyle),
          ],
        ),
        if (submitDeadline != null) ...[
          const SizedBox(height: 8),
          KeepWordsText(submitDeadline, style: deadlineStyle),
        ],
        if (judgeDeadline != null) ...[
          // 제출 창과 판정 창이 다른 시계임이 더 잘 갈리게 두 줄 사이 8(design 5.5 기준 화면 2).
          const SizedBox(height: 8),
          KeepWordsText(judgeDeadline, style: deadlineStyle),
        ],
        const SizedBox(height: 12),
        _OpponentCard(detail: detail),
      ],
    );
  }
}

/// 누구와 겨루고 있는지. 전적은 서버가 대결 상대에게만 내준다.
class _OpponentCard extends ConsumerWidget {
  const _OpponentCard({required this.detail});

  final BattleDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 연습 봇에게는 전적이 없다. **조회 자체를 하지 않는다** — 모든 사용자의 봇전이 한 마리에
    // 쌓여 숫자에 뜻이 없고, 서버도 `get_player_card(봇)`을 거부한다(`BOT_NO_STATS`).
    if (!detail.showsOpponentStats) {
      return AppPanel.raised(child: _BotOpponentRow(name: detail.opponentName));
    }

    final cardAsync = ref.watch(playerCardProvider(detail.opponent.userId));

    return AppPanel.raised(
      child: cardAsync.when(
        data: (card) => PlayerCardView(card: card, label: AppStrings.battleOpponent),
        // 전적을 못 읽어도 상대가 누구인지는 보여 준다.
        loading: () => const Center(child: AppLoader.small()),
        error: (error, stackTrace) {
          debugPrint('playerCardProvider error: $error');
          return PlayerCardView(
            card: PlayerCard(
              userId: detail.opponent.userId,
              displayName: detail.opponentName,
            ),
            label: AppStrings.battleOpponent,
          );
        },
      ),
    );
  }
}

/// 연습 봇 자리. 전적 숫자가 **한 자도 없다**(점수·승패를 보여 주지 않는다) — 자리 이름이
/// `연습 상대`라는 사실만 말한다. `PlayerCardView`를 쓰지 않는 이유는 그 위젯이 전적 없는 카드를
/// "탈퇴한 사용자"로 설명하기 때문이다(봇은 묘비가 아니다).
class _BotOpponentRow extends StatelessWidget {
  const _BotOpponentRow({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        // 상대는 앰버(VS 인트로와 같은 규칙).
        InitialBadge(name: name, fill: AppPalette.secondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KeepWordsText(AppStrings.botBattleOpponentLabel, style: textTheme.bodySmall),
              KeepWordsText(
                name,
                style: textTheme.titleMedium,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 끝난 대결의 결과. 본문에 섞인 한 줄이 아니라 눈에 띄는 블록으로 보여준다.
/// 진행 중이면 아무것도 그리지 않는다.
class _ResultBanner extends StatelessWidget {
  const _ResultBanner({required this.detail});

  final BattleDetail detail;

  @override
  Widget build(BuildContext context) {
    // 결과는 서버가 정한 status·outcome에서 나온다. 진행 중이면 아직 결과가 없다.
    final result = detail.result;
    if (result == null) return const SizedBox.shrink();

    final textTheme = Theme.of(context).textTheme;

    final String headline;
    final IconData icon;
    // null이면 떠 있는 묶음(승리 — 가장 강한 결과). 나머지는 성격별 안내 블록.
    final AppTone? tone;

    switch (result) {
      case BattleResult.win:
        headline = AppStrings.battleYouWon;
        icon = AppIcons.trophy;
        tone = null;
      case BattleResult.loss:
        headline = AppStrings.battleYouLost;
        // 얼굴 아이콘 금지 규칙 때문에 표정 대신 아래로 꺾인 화살표.
        icon = AppIcons.lose;
        tone = AppTone.neutral;
      case BattleResult.draw:
        headline = AppStrings.battleDrawMessage;
        icon = AppIcons.hourglass;
        // 무승부는 잘못된 일이 아니다. 위험색이 아니라 중립.
        tone = AppTone.neutral;
      case BattleResult.voided:
        headline = AppStrings.battleVoidedMessage;
        icon = AppIcons.warning;
        // 사용자 잘못이 아니고 점수에도 반영되지 않는 약한 끝. 위험색을 쓰지 않는다.
        tone = AppTone.neutral;
    }

    final subtitle = _subtitleOf(detail);
    // 서버가 기록한 품질전 판정 사유. 링크·서식 해석 없는 일반 텍스트다.
    // 속도전 제출별 사유는 아래 제출 이력에 있다.
    final reason = detail.verdictReason;
    final scoreDelta = detail.myScoreDelta;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KeepWordsText(headline, style: textTheme.titleMedium),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          KeepWordsText(subtitle, style: textTheme.bodyMedium),
        ],
        if (reason != null) ...[
          const SizedBox(height: 8),
          KeepWordsText(AppStrings.battleVerdictReasonLabel, style: textTheme.bodyMedium),
          const SizedBox(height: 2),
          KeepWordsText(reason, style: textTheme.bodyMedium),
        ],
        // 점수는 서버가 하한(0)까지 적용해 반영한 값이다. 앱이 다시 계산하지 않는다.
        if (scoreDelta != null) ...[
          const SizedBox(height: 8),
          Row(
            // 라벨(문장 15)과 점수 변화(숫자 20)의 글자 기준선을 맞춘다.
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              KeepWordsText(AppStrings.battleScoreChangeLabel, style: textTheme.bodyMedium),
              const SizedBox(width: 8),
              KeepWordsText(AppStrings.battleScoreDelta(scoreDelta), style: AppText.numberMedium),
            ],
          ),
          // 0점인 사람은 더 깎이지 않는다. 표가 말하는 -3과 달라 보이므로 이유를 적는다.
          if (scoreDelta == 0) ...[
            const SizedBox(height: 2),
            KeepWordsText(AppStrings.battleScoreFloorNote, style: textTheme.bodyMedium),
          ],
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: SizedBox(
        width: double.infinity,
        child: tone == null
            ? AppPanel.raised(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 승리만 떠 있는 묶음 + 48dp amber 둥근 칸(design 5.5 대결 상세 그 밖).
                    Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: AppPalette.amber,
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                      child: Icon(icon, color: AppPalette.ink),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: content),
                  ],
                ),
              )
            : AppPanel.tone(tone: tone, icon: icon, child: content),
      ),
    );
  }
}

/// 결과 아래에 붙는 한 줄 설명. 전부 서버가 기록한 값(포기자, outcome, 상대 제출 여부)에서 고른다.
/// 승패를 다시 정하지 않는다.
String? _subtitleOf(BattleDetail detail) {
  if (detail.didIForfeit) return AppStrings.battleLostByForfeit;
  if (detail.didOpponentForfeit) return AppStrings.battleWonByForfeit;
  // 연습 대결은 승 +1 / 그 밖 -1이라 완료한 패배·미제출·기준 미달이 점수로 구분되지 않는다.
  // 그 차이를 말하는 것은 이 문장뿐이고, 판단 근거는 전부 서버 값이다(상태·outcome·제출 행).
  if (detail.isBot) {
    return botResultSubtitle(
      status: detail.battle.status,
      outcome: detail.me.outcome,
      hasSubmission: detail.mySubmission != null,
      meetsCriteria: detail.myMeetsCriteria,
    );
  }
  // 속도전에서 졌지만 기준은 통과한 경우. 감점이 -3이 아니라 -1인 이유를 말해 준다.
  if (detail.didICompleteButLose) return AppStrings.battleCompletedLoss;
  // 품질전에서 상대가 끝내 내지 않아 AI 판정 없이 이긴 경우.
  if (detail.didIWinByOpponentNoShow) return AppStrings.battleWonByOpponentNoShow;
  return null;
}

/// 매칭된 대결에 이번 진입에서 처음 데이터가 도착했을 때 한 번만 VS 인트로를 판단한다.
/// 모집을 올린 사람의 모든 진입 경로(내 대결 카드 등)를 이 한 곳이 덮는다. 참가자는 참가 직후
/// 이미 기록했으므로 여기서 다시 뜨지 않는다. 새로고침으로 다시 그려져도 상태가 남아 재판단하지 않는다.
class _VsIntroOnFirstEntry extends ConsumerStatefulWidget {
  const _VsIntroOnFirstEntry({required this.detail});

  final BattleDetail detail;

  @override
  ConsumerState<_VsIntroOnFirstEntry> createState() => _VsIntroOnFirstEntryState();
}

class _VsIntroOnFirstEntryState extends ConsumerState<_VsIntroOnFirstEntry> {
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    // 상세 화면이 먼저 그려진 뒤 띄워, 인트로가 닫히면 곧바로 상세가 보인다.
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (_checked || !mounted) return;
    _checked = true;
    final detail = widget.detail;
    maybeShowVsIntro(
      context,
      store: ref.read(vsIntroSeenStoreProvider),
      userId: detail.me.userId,
      battleId: detail.battle.id,
      status: detail.battle.status,
      myName: detail.myName,
      opponentName: detail.opponentName,
    );
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// 봇의 목표 시각이 지난 뒤 서버가 기록을 쓰기까지의 구간(cron 주기로 최대 60초)을 줄이려고,
/// **봇전을 보고 있는 동안에만** 주기적으로 상세를 다시 읽는다.
///
/// 정확한 시각에 한 번만 깨울 수 없다 — **클라이언트는 그 시각을 모른다**(그게 규칙이다).
/// 그래서 주기 재조회가 유일한 수단이고, 조건을 좁혀(내 사진을 이미 낸 진행 중 봇전) 비용을
/// 20초에 요청 하나로 묶는다. 조건 판단은 [BattleDetail.needsBotSettlePolling]이 한다.
///
/// 다시 읽는 것이 결과를 바꾸지 않는다 — 승부는 두 제출 시각의 비교로 이미 정해져 있고
/// 이 재조회는 **아는 시점만** 당긴다(`docs/specs/bot-battle/design.md` §1.7).
class _BotSettlePoll extends ConsumerStatefulWidget {
  const _BotSettlePoll({required this.detail});

  final BattleDetail detail;

  static const interval = Duration(seconds: 20);

  @override
  ConsumerState<_BotSettlePoll> createState() => _BotSettlePollState();
}

class _BotSettlePollState extends ConsumerState<_BotSettlePoll> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// `TimeTicker`와 같은 모양으로 **build에서 멱등하게** 한 번짜리 타이머를 다시 건다.
  /// 종결되면 조건이 꺼져 타이머가 더 걸리지 않는다.
  void _arm() {
    _tick?.cancel();
    _tick = null;
    if (!widget.detail.needsBotSettlePolling) return;
    _tick = Timer(_BotSettlePoll.interval, () {
      if (mounted) ref.invalidate(battleDetailProvider(widget.detail.battle.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    _arm();
    return const SizedBox.shrink();
  }
}

/// 이 화면이 **다음에 다시 그려져야 할 때**까지의 간격(없으면 null — 타이머를 두지 않는다).
///
/// 흐르는 시계가 둘이라 둘 중 이른 쪽을 따른다 — 제출 창(`deadlineAt`)과 판정 창
/// (`judgeDeadlineAt`)이다. 끝난 대결에는 흐르는 시계가 없다(결과가 이미 답이다).
///
/// **글자만의 문제가 아니다.** 마감이 지나면 제출 버튼이 닫히고(`canSubmitEvidence`) 판정 안내가
/// 달라지는데(`judgmentStage`), 다시 그리지 않으면 화면이 이미 지난 상태를 그대로 보여 준다.
/// 그 두 값은 각자 `DateTime.now()`를 읽으므로 **다시 그려지는 것만으로** 맞아진다.
///
/// 서버 상태(`status`)까지 따라오지는 않는다 — 그건 5분마다 도는 `settle_expired_battles`의
/// 몫이고, 그때까지는 당겨서 새로고침과 마찬가지로 "마감됐지만 아직 정산 전"으로 보인다.
Duration? _nextDeadlineChange(BattleDetail detail, DateTime now) {
  if (!detail.isOngoing) return null;

  Duration? soonest;
  for (final deadline in [detail.battle.deadlineAt, detail.judgeDeadlineAt]) {
    if (deadline == null) continue;
    final delay = nextDeadlineTick(deadline, now);
    if (delay == null) continue;
    if (soonest == null || delay < soonest) soonest = delay;
  }
  return soonest;
}

// 서버가 준 UTC 시각을 기기 시간대로 바꿔 보여준다. 연도는 대결 주기상 군더더기라 뺀다.
String _formatDateTime(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.month}월 ${local.day}일 $hour:$minute';
}

// 사진을 낼 수 있는 시간(제출 창). 진행 중인 대결에만 말한다 — 끝난 대결에서는 결과가 이미 답이다.
// 판정 창에서도 보여 준다: 제출은 끝났고 지금은 판정 중이라는 것이 두 줄로 읽혀야 한다.
String? _submitDeadlineText(BattleDetail detail, DateTime now) {
  final deadline = detail.battle.deadlineAt;
  if (deadline == null || !detail.isOngoing) return null;

  final left = deadline.difference(now);
  if (left.isNegative) {
    return '${AppStrings.battleSubmitDeadlineLabel} · ${AppStrings.battleDeadlineClosed}';
  }

  return '${AppStrings.battleSubmitDeadlineLabel} ${_formatDateTime(deadline)}'
      ' · ${AppStrings.battleDeadlineLeft(formatRemaining(left))}';
}

// 서로 판정할 수 있는 시간(판정 창). 서버가 창을 열 때 기록한 judge_deadline_at을 그대로 보여 준다.
String? _judgeDeadlineText(BattleDetail detail, DateTime now) {
  final deadline = detail.judgeDeadlineAt;
  if (deadline == null || !detail.isOngoing) return null;

  final left = deadline.difference(now);
  if (left.isNegative) {
    return '${AppStrings.battleJudgeDeadlineLabel} · ${AppStrings.battleJudgeDeadlineClosed}';
  }

  return '${AppStrings.battleJudgeDeadlineLabel} ${_formatDateTime(deadline)}'
      ' · ${AppStrings.battleDeadlineLeft(formatRemaining(left))}';
}
