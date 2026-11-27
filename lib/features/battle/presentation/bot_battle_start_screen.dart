import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/strings.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../../../core/widgets/status_message.dart';
import '../data/bot_battle_setup.dart';
import '../domain/battle_providers.dart';
import '../domain/bot_battle_rules.dart';
import '../domain/criteria_rules.dart';
import 'battle_detail_screen.dart';
import 'criteria_views.dart';
import 'judgment_choice.dart';

/// 연습 대결 시작: **제목을 내가 쓰고 판정자를 고른다.**
///
/// 두 길을 다른 화면으로 쪼개지 않는다 — 같은 하루 2회를 나눠 쓰고 결과물이 똑같은 "연습 대결"이라,
/// 쪼개면 사용자가 "각각 2회"로 읽고 남은 횟수 안내를 두 자리에 적어야 한다(spec "판정자 선택과
/// 동의 관문"). **남은 횟수는 화면 맨 위 한 자리**이고 다 쓰면 두 길이 함께 막힌다.
///
/// 운영자가 미리 준비한 주제 묶음은 사라졌다(spec T9) — 예시 목록·추천·최근 쓴 주제도 두지 않는다
/// (예시 목록은 묶음의 다른 이름이다). 무엇을 쓸지 모르는 사용자를 위한 장치는 입력 안내 한 줄뿐이다.
///
/// **이 화면은 승패를 계산하지 않는다.** 보내는 것은 제목·기준·판정자이고 기간(10분)·봇의 목표
/// 시각·하루 2회 판단은 전부 서버가 한다.
class BotBattleStartScreen extends ConsumerStatefulWidget {
  const BotBattleStartScreen({super.key});

  @override
  ConsumerState<BotBattleStartScreen> createState() => _BotBattleStartScreenState();
}

class _BotBattleStartScreenState extends ConsumerState<BotBattleStartScreen> {
  final _titleController = TextEditingController();

  /// 고른 판정자. **지금은 언제나 `self`로 시작한다** — AI 판정(ⓐ)의 앱 쪽(기준 생성 화면·동의
  /// 관문)이 아직 없어서, 동의한 사용자를 `ai`로 기본 선택하면(spec T10-d) 시작할 수 없는 자리에
  /// 떨어진다. 그 단계가 들어오면 기본값을 T10-d로 되돌린다
  /// (`docs/specs/bot-battle-judged/plan.md` "임시로 둔 것").
  BotJudge _judge = BotJudge.self;

  /// 내가 판정하는 길의 기준(선택 입력). 빈 줄 하나로 시작한다 — 비워 두는 것이 올바른 입력이고,
  /// 그때 서버가 기본 문장 한 줄을 넣는다.
  List<String> _criteria = [''];

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  String get _title => _titleController.text.trim();

  /// 시작에 성공하면 그 대결 상세로 **갈아 끼운다**(시작 화면으로 돌아가지 않는다).
  /// 남은 횟수가 줄었고 지금 할 일은 사진을 내는 것이기 때문이다.
  Future<void> _startSelf() async {
    final criteria = cleanSelfCriteriaList(_criteria);
    final repository = ref.read(battleRepositoryProvider);

    final battleId = await showBotBattleStartSheet(
      context,
      title: _title,
      judge: BotJudge.self,
      minCriteria: criteria,
      onStart: () => repository.startBotBattleSelf(title: _title, minCriteria: criteria),
    );
    if (battleId == null || !mounted) return;

    ref.invalidate(botBattleSetupProvider);
    ref.invalidate(myBattlesProvider);
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => BattleDetailScreen(battleId: battleId)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final setupAsync = ref.watch(botBattleSetupProvider);

    return Scaffold(
      appBar: AppBar(title: const KeepWordsText(AppStrings.botBattleScreenTitle)),
      body: setupAsync.when(
        data: (setup) => ListView(
          // 화면 가장자리 20, 묶음 사이 24(redesign design 4.1).
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: _buildBody(context, setup),
        ),
        loading: () => const StatusMessage.loading(message: AppStrings.loading, fill: true),
        error: (error, stackTrace) {
          debugPrint('botBattleSetupProvider error: $error');
          return StatusMessage.error(
            message: AppStrings.botBattleLoadSetupFailed,
            fill: true,
            action: TextButton(
              onPressed: () => ref.invalidate(botBattleSetupProvider),
              child: const KeepWordsText(AppStrings.retry),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildBody(BuildContext context, BotBattleSetup setup) {
    final textTheme = Theme.of(context).textTheme;
    final titleError = _title.isEmpty ? null : validateBotTitle(_titleController.text);
    final criteriaError = validateSelfCriteriaList(_criteria);
    // 사전 차단은 편의일 뿐이다. 같은 검사를 서버가 다시 한다(BOT_DAILY_LIMIT·BOT_TITLE_INVALID).
    final canStart =
        setup.hasLeft && _title.isNotEmpty && titleError == null && criteriaError == null;

    return [
      // 남은 횟수는 두 길이 합쳐서 쓴다. 숫자는 서버가 준 값이다(앱이 상한을 들고 있지 않다).
      KeepWordsText(
        AppStrings.botBattleDailyLeft(setup.dailyLeft, setup.dailyLimit),
        style: textTheme.bodyMedium,
      ),
      // 다 쓰면 **두 길이 함께** 막힌다. 무엇을 할 수 있는 기능인지는 그대로 보여 준다.
      if (!setup.hasLeft) ...[
        const SizedBox(height: 12),
        const AppPanel.tone(
          tone: AppTone.neutral,
          icon: AppIcons.clock,
          child: KeepWordsText(AppStrings.botBattleDailyNone),
        ),
      ],
      const SizedBox(height: 24),
      TextField(
        controller: _titleController,
        enabled: setup.hasLeft,
        decoration: const InputDecoration(hintText: AppStrings.botBattleTitleHint),
        maxLength: battleTitleMaxLength,
        onChanged: (_) => setState(() {}),
      ),
      if (titleError != null)
        // 입력 규칙 위반은 입력 칸 아래 오류 슬롯(bodyMedium)에서 한 번만 말한다.
        KeepWordsText(titleError, style: textTheme.bodyMedium),
      const SizedBox(height: 24),
      KeepWordsText(AppStrings.botBattleJudgeSectionTitle, style: textTheme.titleSmall),
      const SizedBox(height: 12),
      // **두 칸은 대등하다**: 같은 위젯·같은 크기·같은 글꼴. 어느 쪽도 "권장"으로 보이지 않게
      // 배지·강조색을 쓰지 않고, 기존 "정해진 선택지 두 칸" 어휘를 그대로 쓴다.
      JudgmentChoicePair<BotJudge>(
        choices: const [
          JudgmentChoiceOption(
            value: BotJudge.ai,
            label: AppStrings.botBattleJudgeAi,
            icon: AppIcons.aiReview,
          ),
          JudgmentChoiceOption(
            value: BotJudge.self,
            label: AppStrings.botBattleJudgeSelf,
            icon: AppIcons.judge,
          ),
        ],
        selected: _judge,
        onSelected: setup.hasLeft ? (value) => setState(() => _judge = value) : null,
      ),
      const SizedBox(height: 12),
      // 고르는 자리에서 **무엇이 달라지는지**를 말한다(누가 보는지·동의 필요 여부·기준을 누가 쓰는지).
      AppPanel.tone(
        tone: AppTone.info,
        child: KeepWordsText(
          _judge == BotJudge.ai
              ? AppStrings.botBattleJudgeFactsAi
              : AppStrings.botBattleJudgeFactsSelf,
        ),
      ),
      const SizedBox(height: 24),
      ...switch (_judge) {
        BotJudge.self => _selfBody(context, setup, criteriaError, canStart),
        // AI 판정은 서버 RPC는 있지만 기준 생성 화면이 아직 없다. **버튼을 주고 아무 일도 일어나지
        // 않는 쪽이 더 나쁘므로** 준비 중임을 말하고 시작 버튼을 두지 않는다(그 단계에서 이 블록과
        // 임시 문구를 함께 지운다 — plan.md "임시로 둔 것").
        _ => const [
            AppPanel.tone(
              tone: AppTone.neutral,
              icon: AppIcons.info,
              child: KeepWordsText(AppStrings.botBattleJudgeAiNotReady),
            ),
          ],
      },
    ];
  }

  /// 내가 판정하는 길: 기준을 내가 쓴다(선택 입력).
  List<Widget> _selfBody(
    BuildContext context,
    BotBattleSetup setup,
    String? criteriaError,
    bool canStart,
  ) {
    final textTheme = Theme.of(context).textTheme;

    return [
      CriteriaEditor(
        title: AppStrings.botBattleSelfCriteriaTitle,
        // **"이 기준으로 내가 직접 판정해요"** — 이 한 줄이 기준 입력의 값을 바꿔 놓는다.
        // 비워도 손해가 없는 메모가 아니라, 10분 뒤 내가 그 기준으로 판정한다는 뜻이다.
        hint: AppStrings.botBattleSelfCriteriaHint,
        items: _criteria,
        enabled: setup.hasLeft,
        onChanged: (items) => setState(() => _criteria = items),
      ),
      const SizedBox(height: 8),
      // 비워 두면 무엇으로 판정하게 되는지. 문장은 **서버가 준 값**이다(앱이 같은 문장을 들고
      // 있으면 두 자리가 어긋난다).
      KeepWordsText(
        AppStrings.botBattleSelfCriteriaDefaultHint(setup.defaultCriteriaLine),
        style: textTheme.bodyMedium,
      ),
      if (criteriaError != null) ...[
        const SizedBox(height: 8),
        KeepWordsText(criteriaError, style: textTheme.bodyMedium),
      ],
      const SizedBox(height: 24),
      FilledButton(
        onPressed: canStart ? _startSelf : null,
        child: const KeepWordsText(AppStrings.botBattleStartSelf),
      ),
    ];
  }
}

/// 시작 확인 시트(두 길 공통). 시작에 성공하면 새 대결 id를 돌려준다(아니면 null).
///
/// 상세로 가는 것·목록 무효화는 시트가 닫힌 뒤 호출자가 한다 — 시트 context는 그때 이미 없다.
/// [onStart]를 호출자가 넘기는 이유는 길마다 부르는 RPC가 다르기 때문이다(내가 판정은
/// `start_bot_battle_self`, AI 판정은 확정된 기준 증서로 `start_bot_battle_ai`).
Future<String?> showBotBattleStartSheet(
  BuildContext context, {
  required String title,
  required BotJudge judge,
  required List<String> minCriteria,
  required Future<String> Function() onStart,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _BotBattleStartSheet(
      title: title,
      judge: judge,
      minCriteria: minCriteria,
      onStart: onStart,
    ),
  );
}

class _BotBattleStartSheet extends ConsumerStatefulWidget {
  const _BotBattleStartSheet({
    required this.title,
    required this.judge,
    required this.minCriteria,
    required this.onStart,
  });

  final String title;
  final BotJudge judge;
  final List<String> minCriteria;
  final Future<String> Function() onStart;

  @override
  ConsumerState<_BotBattleStartSheet> createState() => _BotBattleStartSheetState();
}

class _BotBattleStartSheetState extends ConsumerState<_BotBattleStartSheet> {
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      final battleId = await widget.onStart();
      if (!mounted) return;
      Navigator.of(context).pop(battleId);
    } catch (error) {
      debugPrint('startBotBattle failed: $error');
      // 횟수를 다 썼으면 화면이 낡은 것이다. 닫지 않고 그 자리에서 알리고 뒤 화면을 다시 읽게 한다.
      ref.invalidate(botBattleSetupProvider);
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: KeepWordsText(botBattleStartErrorMessage(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isSelf = widget.judge == BotJudge.self;

    return SafeArea(
      child: SingleChildScrollView(
        // 시트 가장자리 20(redesign design 4.1). 위쪽은 테마의 손잡이가 이미 띄운다.
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            KeepWordsText(AppStrings.botBattleStartConfirmTitle, style: textTheme.titleMedium),
            const SizedBox(height: 12),
            KeepWordsText(widget.title, style: textTheme.bodyLarge),
            const SizedBox(height: 24),
            // 내가 판정하는 길은 앞 화면이 입력 칸이었으므로 **확정된 기준 전문을 여기서 보여 준다.**
            // AI 판정은 바로 앞 화면이 기준 전문이라 반복하지 않는다.
            if (isSelf) ...[
              CriteriaListBlock(
                title: AppStrings.botBattleSelfCriteriaTitle,
                items: widget.minCriteria,
              ),
              const SizedBox(height: 24),
            ],
            // 시작 전에 말해야 하는 사실들. **"통과하지 못하면 시간 안에 내도 진다"를 말하지 않으면
            // 기준 미달 패배가 배신으로 읽힌다.** 봇의 목표 시각은 비율도 숫자도 적지 않는다.
            AppPanel.tone(
              tone: AppTone.info,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const KeepWordsText(AppStrings.botBattleStartNoticeBot),
                  const SizedBox(height: 8),
                  const KeepWordsText(AppStrings.botBattleStartNoticeFail),
                  const SizedBox(height: 8),
                  // 기준을 만드는 데 쓴 시간은 기간 밖이다 — 10분은 이 버튼을 누른 순간부터다.
                  const KeepWordsText(AppStrings.botBattleStartNoticeDuration),
                  const SizedBox(height: 8),
                  KeepWordsText(
                    isSelf
                        ? AppStrings.botBattleStartNoticeJudgeSelf
                        : AppStrings.botBattleStartNoticeJudgeAi,
                  ),
                  const SizedBox(height: 8),
                  const KeepWordsText(AppStrings.botBattleStartNoticeScore),
                ],
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _start,
              child: _busy
                  ? const AppLoader.small()
                  : const KeepWordsText(AppStrings.botBattleStartNow),
            ),
          ],
        ),
      ),
    );
  }
}
