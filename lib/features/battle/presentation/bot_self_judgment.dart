import 'package:flutter/material.dart';

import '../../../core/strings.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/evidence_photo_frame.dart';
import '../../../core/widgets/keep_words_text.dart';
import 'criteria_views.dart';
import 'judgment_choice.dart';
import 'judgment_section.dart';

/// 내가 판정하는 연습 대결의 **판정 자리**(spec T16·T18).
///
/// 사진을 낸 그 자리에서 즉시 묻는다 — 별도 판정 창을 열지 않고, 판정 기한 24시간도
/// "판정할 차례" 알림도 붙이지 않는다. 그래서 **"판정되지 않은 제출"이라는 상태가 생기지 않는다**:
/// 사진은 판정을 마친 뒤에 올라가므로, 물러나면 서버에도 Storage에도 아무 흔적이 없다.
///
/// 이 조각은 **승패를 계산하지 않는다.** 사용자가 누르는 것은 판정 입력(불린 하나)이고 그것으로
/// 승패를 정하는 것은 서버(`accept_submission` → `resolve_battle`)다.

/// 촬영한 사진 + 기준 전문 + "이 사진이 기준을 통과했나요?" + [통과][미달].
///
/// "확인 버튼"으로 읽히지 않게 만드는 장치 넷:
///   1. **질문이 먼저 온다** — 사진 아래 첫 글자가 질문이고 버튼은 질문 카드 안에 있다
///      ([JudgmentStepCard] — 사람 대결 판정 창과 **같은 모양**이라 "이것은 판정이다"가 형태로
///      전달된다).
///   2. **기준 전문이 같은 카드 안에 있다**(접지 않는다 — 1~5줄이라 그대로 들어간다).
///   3. **두 버튼이 대등하다** — 사람 대결과 같은 라벨·같은 색이고 어느 쪽도 주 버튼처럼 크지 않다.
///   4. **한쪽을 고르기 전에는 제출 버튼이 없다** — 제출은 선택의 결과로 일어난다(별도 `제출하기`가
///      있으면 "확인/취소" 짝으로 읽힌다).
class BotSelfJudgmentCard extends StatelessWidget {
  const BotSelfJudgmentCard({
    super.key,
    required this.photo,
    required this.minCriteria,
    required this.onVerdict,
    required this.onRetake,
  });

  /// 방금 찍은 사진(아직 기기 안에 있다 — 올라가지 않았다).
  final ImageProvider photo;

  /// 시작할 때 확정된 기준. 비우고 시작했으면 서버가 넣은 기본 문장 한 줄이다.
  final List<String> minCriteria;

  /// 통과(true) / 미달(false). **누르는 즉시 다음 단계로 간다** — 통과는 확인 한 겹(T18),
  /// 미달은 바로 제출이다.
  final ValueChanged<bool>? onVerdict;

  final VoidCallback? onRetake;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EvidencePhotoFrame.large(image: photo),
        const SizedBox(height: 12),
        JudgmentStepCard(
          // 질문이 하나라 번호를 그리지 않는다(1/1은 소음).
          step: null,
          tag: AppStrings.botBattleSelfCriteriaTitle,
          question: AppStrings.botBattleSelfJudgeQuestion,
          // 고른 답을 남기지 않는다 — 고르는 즉시 다음 단계로 가므로 "고른 상태"가 없다.
          answer: null,
          criteria: CriteriaChecklistBox(items: minCriteria),
          choices: JudgmentChoicePair<bool>(
            choices: const [
              JudgmentChoiceOption(
                value: true,
                label: AppStrings.battleJudgmentPassed,
                icon: AppIcons.pass,
                iconColor: AppPalette.success,
              ),
              JudgmentChoiceOption(
                value: false,
                label: AppStrings.battleJudgmentFailed,
                icon: AppIcons.fail,
                iconColor: AppPalette.danger,
              ),
            ],
            selected: null,
            onSelected: onVerdict,
          ),
        ),
        const SizedBox(height: 8),
        // 판정하기 전에 다시 찍을 수 있다. 아직 아무것도 올라가지 않았다.
        OutlinedButton.icon(
          onPressed: onRetake,
          icon: const Icon(AppIcons.retry),
          label: const KeepWordsText(AppStrings.battleEvidenceRetake),
        ),
      ],
    );
  }
}

/// 통과 확인 한 겹(T18 — 기획이 조건을 걸어 둔 유일한 화면). 확인하면 true.
///
/// **대화상자가 아니라 전체 폭 바텀 시트다.** 기준 문장과 사진이 **함께** 들어가야 하고,
/// `AlertDialog`의 좁은 본문에서는 사진이 썸네일로 줄거나 기준이 스크롤 뒤로 숨는다 — 그 순간
/// 이 한 겹은 "예/아니오"가 되어 효과가 0이 된다.
///
/// 말하는 사실은 둘뿐이다: **무엇을 통과라고 말하는지**(사진 + 기준)와 **그 판정이 내 것으로
/// 기록된다**는 것. "정말요?"·"확인하시겠습니까?" 류는 쓰지 않는다 — 내용 없는 되묻기는 아무것도
/// 막지 못한다. **미달에는 확인을 두지 않는다**(확인이 막으려는 것은 후하게 통과를 누르는 것이고
/// 미달은 반대 방향이다).
Future<bool?> showBotSelfPassConfirmSheet(
  BuildContext context, {
  required ImageProvider photo,
  required List<String> minCriteria,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      final textTheme = Theme.of(context).textTheme;

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              KeepWordsText(AppStrings.botBattleSelfConfirmTitle, style: textTheme.titleMedium),
              const SizedBox(height: 12),
              // 작은 화면에서도 **사진 일부와 기준 첫 줄이 함께** 보이는 높이를 기준으로 잡는다.
              // 사진이 먼저 줄고(비율 유지) 기준 상자는 끝까지 보인다.
              EvidencePhotoFrame.large(image: photo),
              const SizedBox(height: 12),
              CriteriaChecklistBox(items: minCriteria),
              const SizedBox(height: 12),
              KeepWordsText(AppStrings.botBattleSelfConfirmBody, style: textTheme.bodyMedium),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const KeepWordsText(AppStrings.botBattleSelfConfirmYes),
              ),
              const SizedBox(height: 8),
              // 물러나는 길이 분명해야 한다 — 그리고 물러나면 **아직 판정하지 않은 상태**다.
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const KeepWordsText(AppStrings.botBattleSelfConfirmNo),
              ),
              const SizedBox(height: 4),
              KeepWordsText(AppStrings.botBattleSelfConfirmBack, style: textTheme.bodyMedium),
            ],
          ),
        ),
      );
    },
  );
}
