import '../../../core/strings.dart';
import 'criteria_rules.dart';

/// 연습 대결(봇전)에서 화면이 고르는 문구·단계 매핑. **서버가 정한 값을 글자로 바꿀 뿐이고 승패를
/// 계산하지 않는다** — 들어오는 `outcome`·`verdict_source`·`meets_criteria`·오류 코드는 전부 서버가
/// 기록·반환한 것이다.
///
/// 연습 대결에는 **언제나 판정이 있다**(spec T1). 판정하는 사람은 둘 중 하나다 — AI이거나 나다.

/// 내 사진을 누가 판정하는가(`battles.bot_judge`).
///
/// 사용자가 시작 전에 고르고 **시작 뒤에는 바뀌지 않는다**(서버에 그 값을 고치는 함수가 없다).
/// [auto]는 이 변경 전에 "판정 없이 자동 승인"으로 끝난 과거 기록이고, 앱은 그 값에 판정자 줄·태그를
/// 그리지 않는다(없어진 설명을 되살리지 않는다).
enum BotJudge {
  ai('ai'),
  self('self'),
  auto('auto');

  const BotJudge(this.value);

  /// 서버로 보내고 서버에서 받는 값. 화면은 이 글자를 해석하지 않는다.
  final String value;
}

/// 서버 값 → [BotJudge]. 연습 대결이 아니거나 모르는 값이면 null이다(앱이 추론하지 않는다).
BotJudge? botJudgeOf(String? value) {
  for (final judge in BotJudge.values) {
    if (judge.value == value) return judge;
  }
  return null;
}

/// 판정자 태그(상세 헤더·기록 카드). 과거 기록(`auto`)과 사람 대결에는 태그가 없다.
String? botJudgeTagLabel(BotJudge? judge) => switch (judge) {
      BotJudge.ai => AppStrings.botBattleJudgeTagAi,
      BotJudge.self => AppStrings.botBattleJudgeTagSelf,
      _ => null,
    };

/// 진행 중 상대 칸의 한 줄. **봇의 비대칭을 숨기지 않는다** — 봇은 검사 없이 완료로 인정되고
/// 판정받는 것은 내 사진뿐이라는 사실을 그 자리에서 말한다.
String? botJudgeNotice(BotJudge? judge) => switch (judge) {
      BotJudge.ai => AppStrings.botBattleJudgeNoticeAi,
      BotJudge.self => AppStrings.botBattleJudgeNoticeSelf,
      _ => null,
    };

/// 판정 창(`judging`)에 머문 연습 대결이 보여 줄 한 줄.
///
/// 머무는 경우는 **AI 판정을 기다릴 때뿐이다**. 내가 판정하는 길은 판정 창이 열리는 트랜잭션에서
/// 종결되므로, 그 값으로 이 자리에 오는 것은 사고로 창이 남은 드문 경우다.
String botBattleJudgingNotice(BotJudge? judge) =>
    judge == BotJudge.ai ? AppStrings.botBattleJudgingAi : AppStrings.botBattleJudgingDone;

/// 내가 판정하는 연습 대결에서 **사진을 낸 뒤 제출까지의 단계**(spec T16·T18).
///
/// 판정은 제출의 일부다 — 그래서 `judging`·`confirming`에서는 **아무것도 서버로 가지 않는다**
/// (사진도 아직 기기 안에 있다). 제출이 일어나는 단계는 [submitting] 하나뿐이고, 그 자리로 가는
/// 길이 **미달 또는 통과 확인** 둘뿐이라 "확인하지 않은 통과"가 기록될 수 없다.
enum BotSelfJudgeStep {
  /// 아직 찍지 않았다(또는 교체 전).
  shooting,

  /// 내 사진 + 기준 전문을 보며 통과/미달을 고르는 자리.
  judging,

  /// 통과를 눌렀을 때의 확인 한 겹(T18). 물러나면 [judging]으로 돌아간다.
  confirming,

  /// 업로드·접수 중.
  submitting,
}

/// 판정 자리에서 한쪽을 골랐을 때 가는 단계.
///
/// **통과는 확인을 거치고 미달은 바로 제출이다**(T18 — 확인이 막으려는 것은 후하게 통과를 누르는
/// 것이고 미달은 반대 방향이다).
BotSelfJudgeStep botSelfJudgeStepAfterVerdict(bool passed) =>
    passed ? BotSelfJudgeStep.confirming : BotSelfJudgeStep.submitting;

/// 통과 확인에서의 답. 물러나면 **아직 판정하지 않은 상태**로 돌아간다 — 그 사이에 아무 네트워크
/// 호출도 일어나지 않았으므로 서버에도 Storage에도 흔적이 없다.
BotSelfJudgeStep botSelfJudgeStepAfterConfirm(bool confirmed) =>
    confirmed ? BotSelfJudgeStep.submitting : BotSelfJudgeStep.judging;

/// 제목 검사(안내용). 같은 검사를 서버(`start_bot_battle_row`)가 다시 한다.
String? validateBotTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return AppStrings.botBattleTitleRequired;
  if (trimmed.length > battleTitleMaxLength) return AppStrings.botBattleErrorTitleInvalid;
  return null;
}

/// 내가 판정하는 길의 기준 목록을 서버로 보낼 모양으로 다듬는다 — 공백만 있는 줄을 버린다.
/// 비면 빈 목록이고, 그때 서버가 기본 문장 한 줄을 넣는다(기준은 **언제나 1줄 이상**이다).
List<String> cleanSelfCriteriaList(List<String> items) =>
    items.map((item) => item.trim()).where((item) => item.isNotEmpty).toList();

/// 기준 검사(안내용). **비워 두는 것은 올바른 입력이다**(선택 입력이고 서버가 기본 문장을 넣는다).
String? validateSelfCriteriaList(List<String> items) {
  final cleaned = cleanSelfCriteriaList(items);
  if (cleaned.length > criteriaMaxCount) return AppStrings.botBattleErrorCriteriaInvalid;
  if (cleaned.any((item) => item.length > criterionMaxLength)) {
    return AppStrings.botBattleErrorCriteriaInvalid;
  }
  return null;
}

/// 결과 배너의 부제.
///
/// 연습 대결은 **승 +1 / 그 밖 -1**이라 완료한 패배·미제출·기준 미달이 **점수로 구분되지 않는다.**
/// 그 차이를 말하는 것은 이 문장뿐이다. 포기는 사람 대결과 같은 문구를 쓰므로 여기서 다루지 않는다
/// (화면이 먼저 고른다 → null).
///
/// 판정자(`bot_judge`)를 받지 않는다 — 승부표의 어느 칸도 그 값으로 갈리지 않고(두 길의 결과·점수가
/// 같다), **누가 판정했는지는 [botVerdictLine]과 판정자 태그가 말한다.**
String? botResultSubtitle({
  required String status,
  required String? outcome,
  required bool hasSubmission,
  required bool? meetsCriteria,
}) {
  // 무효는 outcome이 없다(점수·전적에 반영되지 않는다). 헤드라인이 무효를 말하므로 부제는
  // 사용자 손해가 아니라는 사실(그날의 횟수가 돌아왔다)을 더한다.
  if (status == 'voided') return AppStrings.botBattleVoidedRefund;

  return switch (outcome) {
    'win' => AppStrings.botBattleWon,
    'completed_loss' => AppStrings.botBattleCompletedLoss,
    // 같은 `loss`가 두 사실을 담는다 — 사진을 내지 않은 것과 기준을 통과하지 못한 것.
    'loss' when !hasSubmission => AppStrings.botBattleLossNoSubmission,
    'loss' when meetsCriteria == false => AppStrings.botBattleFailedCriteria,
    // 제출은 있는데 결론이 없는 `loss`는 서버에서 생길 수 없다. 생겼다면 둘 중 어느 사실도
    // 말할 수 없으므로 **아무 말도 하지 않는다**(거짓을 고르지 않는다).
    _ => null,
  };
}

/// 내 사진 아래의 판정 출처 줄. 서버가 기록한 값만 읽는다.
///
/// 과거 기록(`auto`)에는 **아무 줄도 그리지 않는다** — 그 판들의 "봇은 판정하지 않아 그대로
/// 인정됐어요"는 자동 통과와 함께 폐기됐고, 되살리면 지금 규칙과 반대되는 말이 된다.
String? botVerdictLine(String? verdictSource, bool? meetsCriteria) {
  if (verdictSource == 'ai') return AppStrings.botBattleVerdictAi;
  if (verdictSource != 'self') return null;
  return meetsCriteria == false
      ? AppStrings.botBattleVerdictSelfFail
      : AppStrings.botBattleVerdictSelfPass;
}

/// 시작 실패의 사용자 문구. 서버 메시지를 그대로 보여 주지 않는다.
String botBattleStartErrorMessage(Object error) {
  return switch (errorCodeOf(error)) {
    'BOT_DAILY_LIMIT' => AppStrings.botBattleErrorDailyLimit,
    'BOT_TITLE_INVALID' => AppStrings.botBattleErrorTitleInvalid,
    'BOT_CRITERIA_INVALID' => AppStrings.botBattleErrorCriteriaInvalid,
    // AI 판정으로 시작할 때만 난다(동의·증서). 두 길이 한 화면에 있으므로 같은 자리에서 말한다.
    'CONSENT_REQUIRED' => AppStrings.aiConsentRequired,
    'CHECK_INVALID' => AppStrings.battleErrorCheckInvalid,
    _ => AppStrings.botBattleStartFailed,
  };
}

/// 서버가 포기를 거부한 이유가 "그 사이에 결과가 확정됐다"인가.
///
/// 연습 대결에는 "봇의 목표 시각은 지났는데 아직 정산되지 않은" 어긋남 구간이 있고(cron 1분 +
/// 화면의 깨우기), 그 구간에 들어올 수 있는 판은 **사용자가 그 시각 전에 제출한 판뿐이라
/// 결과가 언제나 승리다.** 그래서 `forfeit_battle`이 포기 전에 먼저 정산하고 이 힌트로 거부한다 —
/// 거부가 없으면 확정된 승리(+1)가 포기 패배(-1)로 뒤집힌다(reviewer W1).
bool isBotAlreadySettled(Object error) => errorCodeOf(error) == 'BOT_ALREADY_SETTLED';

/// 연습 대결 포기 실패의 사용자 문구. 위 거부는 실패가 아니라 사실이므로 다른 문장을 쓴다.
String botBattleForfeitErrorMessage(Object error) {
  return isBotAlreadySettled(error)
      ? AppStrings.botBattleAlreadySettled
      : AppStrings.battleForfeitFailed;
}
