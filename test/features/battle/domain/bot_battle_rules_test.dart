import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/domain/bot_battle_rules.dart';
import 'package:todododo/features/battle/domain/submission_rules.dart';

PostgrestException _rpcError(String hint) =>
    PostgrestException(message: '서버 메시지', hint: hint);

/// 연습 대결의 문구·단계 매핑. **판정 결과와 승패는 서버가 정하고** 여기서 보는 것은
/// "서버 값을 어떤 사실로 읽는가"다 — 특히 **자동 통과가 어느 경로로도 되살아나지 않는 것**과
/// **확인하지 않은 통과가 제출로 가지 않는 것**이 중요하다.
void main() {
  group('판정자는 서버 값에서만 읽는다', () {
    test('ai·self·auto만 알아보고 그 밖은 null이다', () {
      expect(botJudgeOf('ai'), BotJudge.ai);
      expect(botJudgeOf('self'), BotJudge.self);
      expect(botJudgeOf('auto'), BotJudge.auto);
      // 사람 대결은 null이고, 모르는 값을 추측해 고르지 않는다.
      expect(botJudgeOf(null), isNull);
      expect(botJudgeOf('human'), isNull);
    });

    test('판정자 태그는 두 길에만 붙는다', () {
      expect(botJudgeTagLabel(BotJudge.ai), AppStrings.botBattleJudgeTagAi);
      expect(botJudgeTagLabel(BotJudge.self), AppStrings.botBattleJudgeTagSelf);
      // 이 변경 전 기록은 판정자를 말할 수 없다 — 없어진 "자동 인정" 설명을 되살리지 않는다.
      expect(botJudgeTagLabel(BotJudge.auto), isNull);
      expect(botJudgeTagLabel(null), isNull);
    });

    test('상대 칸의 한 줄은 "봇은 시계"라는 사실을 판정자와 함께 말한다', () {
      expect(botJudgeNotice(BotJudge.self), AppStrings.botBattleJudgeNoticeSelf);
      expect(botJudgeNotice(BotJudge.ai), AppStrings.botBattleJudgeNoticeAi);
      expect(botJudgeNotice(BotJudge.auto), isNull);
      expect(botJudgeNotice(null), isNull);
    });

    test('판정 창에 머무는 것은 AI 판정뿐이다', () {
      expect(botBattleJudgingNotice(BotJudge.ai), AppStrings.botBattleJudgingAi);
      // 내가 판정하는 길은 창이 열리는 트랜잭션에서 끝난다 — 사고로 남은 경우에만 보이는 줄이다.
      expect(botBattleJudgingNotice(BotJudge.self), AppStrings.botBattleJudgingDone);
      expect(botBattleJudgingNotice(BotJudge.auto), AppStrings.botBattleJudgingDone);
    });
  });

  group('내가 판정하는 길의 단계 전이 (T18)', () {
    test('통과는 확인을 거치고, 미달은 바로 제출이다', () {
      // ** 통과를 눌러도 제출이 일어나지 않는다. ** 확인 단계를 지나야 제출로 간다.
      expect(botSelfJudgeStepAfterVerdict(true), BotSelfJudgeStep.confirming);
      // 확인이 막으려는 것은 후하게 통과를 누르는 것이고 미달은 반대 방향이다.
      expect(botSelfJudgeStepAfterVerdict(false), BotSelfJudgeStep.submitting);
    });

    test('확인에서 물러나면 판정하지 않은 상태로 돌아간다', () {
      expect(botSelfJudgeStepAfterConfirm(false), BotSelfJudgeStep.judging);
      expect(botSelfJudgeStepAfterConfirm(true), BotSelfJudgeStep.submitting);
    });

    test('제출로 가는 길은 미달과 통과 확인 둘뿐이다', () {
      // 두 전이 함수가 내놓을 수 있는 값 전체를 훑어, submitting에 닿는 입력이 그 둘임을 고정한다.
      final toSubmit = <String>[
        if (botSelfJudgeStepAfterVerdict(false) == BotSelfJudgeStep.submitting) '미달',
        if (botSelfJudgeStepAfterVerdict(true) == BotSelfJudgeStep.submitting) '통과(확인 없이)',
        if (botSelfJudgeStepAfterConfirm(true) == BotSelfJudgeStep.submitting) '통과 확인',
        if (botSelfJudgeStepAfterConfirm(false) == BotSelfJudgeStep.submitting) '확인에서 물러남',
      ];
      expect(toSubmit, ['미달', '통과 확인']);
    });
  });

  group('입력 규칙은 안내일 뿐이고 서버가 다시 본다', () {
    test('제목은 필수이고 60자까지다', () {
      expect(validateBotTitle('설거지하기'), isNull);
      expect(validateBotTitle(''), AppStrings.botBattleTitleRequired);
      expect(validateBotTitle('   '), AppStrings.botBattleTitleRequired);
      expect(validateBotTitle('가' * 60), isNull);
      expect(validateBotTitle('가' * 61), AppStrings.botBattleErrorTitleInvalid);
    });

    test('기준은 비워 두는 것이 올바른 입력이다', () {
      // 비우면 서버가 기본 문장 한 줄을 넣는다 — 그래서 "기준 없음" 분기가 생기지 않는다.
      expect(validateSelfCriteriaList(const []), isNull);
      expect(validateSelfCriteriaList(const ['']), isNull);
      expect(validateSelfCriteriaList(const ['  ']), isNull);
      expect(validateSelfCriteriaList(const ['싱크대가 비어 있다']), isNull);
    });

    test('줄 수와 길이는 사람 대결 기준과 같은 테두리다', () {
      expect(validateSelfCriteriaList(List.filled(5, '기준')), isNull);
      expect(
        validateSelfCriteriaList(List.filled(6, '기준')),
        AppStrings.botBattleErrorCriteriaInvalid,
      );
      expect(validateSelfCriteriaList(['가' * 100]), isNull);
      expect(
        validateSelfCriteriaList(['가' * 101]),
        AppStrings.botBattleErrorCriteriaInvalid,
      );
    });

    test('보낼 때 공백만 있는 줄은 버리고 순서는 그대로 둔다', () {
      expect(
        cleanSelfCriteriaList(const [' 첫 줄 ', '   ', '둘째 줄', '']),
        ['첫 줄', '둘째 줄'],
      );
      expect(cleanSelfCriteriaList(const ['', '  ']), isEmpty);
    });
  });

  group('결과 부제는 서버가 기록한 값에서만 고른다', () {
    String? subtitle({
      String status = 'finished',
      String? outcome,
      bool hasSubmission = true,
      bool? meetsCriteria,
    }) =>
        botResultSubtitle(
          status: status,
          outcome: outcome,
          hasSubmission: hasSubmission,
          meetsCriteria: meetsCriteria,
        );

    test('승리와 완료한 패배 (두 길이 같다)', () {
      expect(subtitle(outcome: 'win', meetsCriteria: true), AppStrings.botBattleWon);
      expect(
        subtitle(outcome: 'completed_loss', meetsCriteria: true),
        AppStrings.botBattleCompletedLoss,
      );
    });

    test('같은 loss가 두 사실을 담는다 — 미제출과 기준 미달', () {
      // 점수는 둘 다 -1이라 **문장만이 그 차이를 말한다**.
      expect(
        subtitle(outcome: 'loss', hasSubmission: false),
        AppStrings.botBattleLossNoSubmission,
      );
      expect(
        subtitle(outcome: 'loss', meetsCriteria: false),
        AppStrings.botBattleFailedCriteria,
      );
    });

    test('무효는 그날의 횟수가 돌아왔다는 사실을 말한다', () {
      expect(
        subtitle(status: 'voided', outcome: null, meetsCriteria: null),
        AppStrings.botBattleVoidedRefund,
      );
    });

    test('포기·진행 중·말할 수 없는 조합에서는 아무 말도 하지 않는다', () {
      // 포기는 사람 대결과 같은 문구를 쓴다(화면이 먼저 고른다).
      expect(subtitle(outcome: 'forfeit'), isNull);
      expect(subtitle(status: 'active', outcome: null), isNull);
      // 제출은 있는데 결론이 없는 loss는 서버에서 생길 수 없다. 거짓을 고르지 않는다.
      expect(subtitle(outcome: 'loss', meetsCriteria: null), isNull);
    });
  });

  group('판정 출처 줄', () {
    test('내가 판정한 결과는 "내가" 말한다', () {
      expect(botVerdictLine('self', true), AppStrings.botBattleVerdictSelfPass);
      expect(botVerdictLine('self', false), AppStrings.botBattleVerdictSelfFail);
    });

    test('AI 판정은 AI가 봤다고 말한다', () {
      expect(botVerdictLine('ai', true), AppStrings.botBattleVerdictAi);
      expect(botVerdictLine('ai', false), AppStrings.botBattleVerdictAi);
    });

    test('자동·미판정에는 줄이 없다', () {
      // 봇의 제출 행(auto)과 과거 기록에는 할 말이 없다. 폐기된 "그대로 인정됐어요"를 되살리지 않는다.
      expect(botVerdictLine('auto', true), isNull);
      expect(botVerdictLine(null, null), isNull);
      expect(botVerdictLine('opponent', true), isNull);
    });
  });

  group('시작 실패 문구', () {
    test('하루 2회 소진·제목·기준을 구분해 말한다', () {
      expect(
        botBattleStartErrorMessage(_rpcError('BOT_DAILY_LIMIT')),
        AppStrings.botBattleErrorDailyLimit,
      );
      expect(
        botBattleStartErrorMessage(_rpcError('BOT_TITLE_INVALID')),
        AppStrings.botBattleErrorTitleInvalid,
      );
      expect(
        botBattleStartErrorMessage(_rpcError('BOT_CRITERIA_INVALID')),
        AppStrings.botBattleErrorCriteriaInvalid,
      );
    });

    test('AI 판정으로 시작할 때만 나는 거부도 같은 자리에서 말한다', () {
      expect(
        botBattleStartErrorMessage(_rpcError('CONSENT_REQUIRED')),
        AppStrings.aiConsentRequired,
      );
      expect(
        botBattleStartErrorMessage(_rpcError('CHECK_INVALID')),
        AppStrings.battleErrorCheckInvalid,
      );
    });

    test('모르는 실패는 서버 메시지를 보여 주지 않고 공통 문구로 말한다', () {
      expect(botBattleStartErrorMessage(Exception('네트워크')), AppStrings.botBattleStartFailed);
      expect(botBattleStartErrorMessage(_rpcError('WHAT')), AppStrings.botBattleStartFailed);
    });
  });

  group('교체 잠김의 이유가 대결 종류에 따라 갈린다', () {
    test('연습 대결은 "봇이 완료해서", 사람 대결은 기존 문구', () {
      final locked = _rpcError('SUBMISSION_LOCKED');
      expect(
        submissionErrorMessage(locked, isBot: true),
        AppStrings.botBattleErrorSubmissionLocked,
      );
      expect(submissionErrorMessage(locked), AppStrings.battleErrorSubmissionLocked);
    });

    test('마감·촬영 시각 거부는 연습 대결에서도 같은 문구다', () {
      // 사용자 쪽 증거 규칙은 연습 대결에서 한 글자도 바뀌지 않는다.
      for (final code in const [
        'DEADLINE_PASSED',
        'CAPTURED_BEFORE_START',
        'CAPTURE_TIME_MISMATCH',
      ]) {
        expect(
          submissionErrorMessage(_rpcError(code), isBot: true),
          submissionErrorMessage(_rpcError(code)),
          reason: code,
        );
      }
    });

    test('자기 판정 짝이 어긋난 거부는 정상 흐름에 없어 공통 문구로 떨어진다', () {
      // 앱이 두 길을 가려 보내므로 사용자가 볼 일이 없다(로그로만 남는다).
      for (final code in const ['BOT_SELF_VERDICT_REQUIRED', 'BOT_SELF_VERDICT_FORBIDDEN']) {
        expect(
          submissionErrorMessage(_rpcError(code), isBot: true),
          AppStrings.battleEvidenceSubmitFailed,
          reason: code,
        );
      }
    });
  });
}
