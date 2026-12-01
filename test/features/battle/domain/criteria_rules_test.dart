import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/data/battle_criteria_repository.dart';
import 'package:todododo/features/battle/data/criteria_check_result.dart';
import 'package:todododo/features/battle/domain/criteria_rules.dart';

MyLimits _limits({bool consented = true, int criteriaCallsLeft = 10}) {
  return MyLimits(consented: consented, criteriaCallsLeft: criteriaCallsLeft);
}

void main() {
  group('validateCriteriaList', () {
    test('1~5개, 각 100자 이내면 통과한다', () {
      expect(validateCriteriaList(['책상이 비어 있다']), isNull);
      expect(validateCriteriaList(List.filled(5, '기준')), isNull);
    });

    test('비어 있거나 6개 이상이면 막는다', () {
      expect(validateCriteriaList([]), AppStrings.battleCriteriaTooFew);
      expect(validateCriteriaList(List.filled(6, '기준')), AppStrings.battleCriteriaTooMany);
    });

    test('빈 항목과 100자 초과 항목을 막는다', () {
      expect(validateCriteriaList(['기준', '   ']), AppStrings.battleCriteriaItemEmpty);
      expect(validateCriteriaList(['가' * 101]), AppStrings.battleCriteriaItemTooLong);
    });
  });

  group('criteriaListsEqual', () {
    test('앞뒤 공백만 다르면 같은 목록으로 본다', () {
      expect(criteriaListsEqual([' 기준 '], ['기준']), isTrue);
    });

    test('내용이나 개수가 다르면 다르다', () {
      expect(criteriaListsEqual(['기준'], ['다른 기준']), isFalse);
      expect(criteriaListsEqual(['기준'], ['기준', '하나 더']), isFalse);
    });
  });

  group('criteriaErrorMessage', () {
    test('Edge Function 오류 코드를 문구로 바꾼다', () {
      expect(
        criteriaErrorMessage(const CriteriaException('CRITERIA_CALL_LIMIT')),
        AppStrings.battleErrorCriteriaCallLimit,
      );
      expect(
        criteriaErrorMessage(const CriteriaException('AI_FAILED')),
        AppStrings.battleErrorAiFailed,
      );
      expect(
        criteriaErrorMessage(const CriteriaException('CONSENT_REQUIRED')),
        AppStrings.aiConsentRequired,
      );
    });

    test('RPC 힌트도 같은 방식으로 읽는다', () {
      expect(
        criteriaErrorMessage(PostgrestException(message: '...', hint: 'CHECK_INVALID')),
        AppStrings.battleErrorCheckInvalid,
      );
      expect(
        criteriaErrorMessage(PostgrestException(message: '...', hint: 'NOT_PENDING')),
        AppStrings.battleErrorNotPending,
      );
    });

    test('참가 흐름의 오류 코드도 문구로 바꾼다', () {
      expect(
        criteriaErrorMessage(PostgrestException(message: '...', hint: 'CRITERIA_CHANGED')),
        AppStrings.battleCriteriaChanged,
      );
      expect(
        criteriaErrorMessage(PostgrestException(message: '...', hint: 'ALREADY_MATCHED')),
        AppStrings.battleErrorAlreadyMatched,
      );
    });

    test('기준 변경만 따로 가려낸다(시트를 닫지 않고 기준을 다시 보여 주기 위해)', () {
      expect(
        isCriteriaChangedError(PostgrestException(message: '...', hint: 'CRITERIA_CHANGED')),
        isTrue,
      );
      expect(
        isCriteriaChangedError(PostgrestException(message: '...', hint: 'ALREADY_MATCHED')),
        isFalse,
      );
      expect(isCriteriaChangedError(Exception('network')), isFalse);
    });

    test('모르는 오류는 일반 문구로 안내한다', () {
      expect(criteriaErrorMessage(Exception('network')), AppStrings.battleErrorUnknown);
    });
  });

  group('createBattleBlockMessage', () {
    test('한도가 남아 있으면 막지 않는다', () {
      expect(createBattleBlockMessage(_limits()), isNull);
    });

    // criteria-cache: 남은 사전 차단 사유는 **동의 하나뿐이다.** 한도 소진으로 막으면
    // "한도를 다 쓴 사용자도 캐시 적중이면 기준을 받을 수 있다"가 깨진다(적중은 한도를 쓰지 않는다).
    test('동의 전에만 막고 한도 소진으로는 막지 않는다', () {
      expect(createBattleBlockMessage(_limits(consented: false)), AppStrings.aiConsentRequired);
      expect(createBattleBlockMessage(_limits(criteriaCallsLeft: 0)), isNull);
      // 동의도 없고 한도도 없으면 동의를 먼저 말한다.
      expect(
        createBattleBlockMessage(_limits(consented: false, criteriaCallsLeft: 0)),
        AppStrings.aiConsentRequired,
      );
    });
  });

  group('criteriaCallsExhaustedNotice', () {
    test('0회에서만 안내 문구를 주고, 그 문구가 차단 문구와 다르다', () {
      expect(criteriaCallsExhaustedNotice(_limits(criteriaCallsLeft: 1)), isNull);
      expect(
        criteriaCallsExhaustedNotice(_limits(criteriaCallsLeft: 0)),
        AppStrings.battleCriteriaCallsExhausted,
      );
      // 버튼을 누를 수 있게 됐으므로 "내일 다시 시도해주세요"라고 조언하지 않는다.
      expect(
        AppStrings.battleCriteriaCallsExhausted == AppStrings.battleErrorCriteriaCallLimit,
        isFalse,
      );
    });
  });

  // proof-action: 차단의 두 갈래. 서버가 "차단 + 품질전 + 장면"으로 품질전만 불가를 알린다.
  group('criteriaGenerateBlockKind', () {
    const passed = CriteriaCheckResult(
      checkId: 'c1',
      provable: true,
      minCriteria: ['열려 있는 창문이 보인다'],
      callsLeft: 9,
    );
    const noScene = CriteriaCheckResult(
      checkId: 'c2',
      provable: false,
      blockReason: '하지 않은 일은 찍을 장면이 없어요',
      callsLeft: 9,
    );
    const withScene = CriteriaCheckResult(
      checkId: 'c3',
      provable: false,
      blockReason: '장면의 차이로는 누가 더 잘했는지 가를 수 없어요.',
      minCriteria: ['열려 있는 창문이 보인다'],
      callsLeft: 9,
    );

    test('통과면 갈래가 없다', () {
      expect(criteriaGenerateBlockKind(type: 'speed', result: passed), isNull);
      expect(criteriaGenerateBlockKind(type: 'quality', result: passed), isNull);
    });

    test('속도전 차단은 언제나 찍을 장면 없음이다(장면이 실려 와도)', () {
      expect(criteriaGenerateBlockKind(type: 'speed', result: noScene), CriteriaBlockKind.noScene);
      expect(criteriaGenerateBlockKind(type: 'speed', result: withScene), CriteriaBlockKind.noScene);
    });

    test('품질전 차단은 장면이 없으면 찍을 장면 없음, 있으면 품질전만 불가다', () {
      expect(criteriaGenerateBlockKind(type: 'quality', result: noScene), CriteriaBlockKind.noScene);
      expect(
        criteriaGenerateBlockKind(type: 'quality', result: withScene),
        CriteriaBlockKind.qualityOnly,
      );
    });
  });

  group('CriteriaCheckResult.fromMap', () {
    test('차단인데 장면이 실린 응답(품질전만 불가)을 그대로 읽는다', () {
      final result = CriteriaCheckResult.fromMap({
        'check_id': 'c4',
        'provable': false,
        'block_reason': '장면의 차이로는 누가 더 잘했는지 가를 수 없어요.',
        'min_criteria': ['열려 있는 창문이 보인다', '개어 놓은 이불이 보인다'],
        'superiority_criteria': null,
        'calls_left': 7,
      });
      expect(result.provable, isFalse);
      expect(result.minCriteria, ['열려 있는 창문이 보인다', '개어 놓은 이불이 보인다']);
      expect(result.superiorityCriteria, isNull);
      expect(criteriaGenerateBlockKind(type: 'quality', result: result), CriteriaBlockKind.qualityOnly);
    });
  });

  // proof-action 문구 규칙(spec "고지·문구" 수용 기준, design 6.2).
  group('증명 행동 문구', () {
    test('혼자 도전 쪽 문구에는 "대결"이 없다', () {
      expect(AppStrings.soloCriteriaBlocked.contains('대결'), isFalse);
      // 혼자 도전 제목 칸도 속도전 안내를 함께 쓴다.
      expect(AppStrings.battleTitleHintSpeed.contains('대결'), isFalse);
      expect(AppStrings.criteriaEditBlocked.contains('대결'), isFalse);
    });

    test('최소 기준 안내 한 줄이 "시각은 마감이 지킨다"를 함께 말한다', () {
      expect(AppStrings.battleCriteriaMinHint.contains('마감'), isTrue);
      expect(AppStrings.battleCriteriaMinHint.contains('장면'), isTrue);
    });

    test('속도전 제목 안내의 예시는 기상을 들고, 품질전 안내는 들지 않는다', () {
      expect(AppStrings.battleTitleHintSpeed.contains('아침 7시 기상'), isTrue);
      expect(AppStrings.battleTitleHintQuality.contains('기상'), isFalse);
    });

    test('품질전만 불가의 다른 유형 안내가 속도전과 혼자 도전을 가리킨다', () {
      expect(AppStrings.battleCriteriaBlockedQualityOnlyAlt.contains('속도전'), isTrue);
      expect(AppStrings.battleCriteriaBlockedQualityOnlyAlt.contains('혼자 도전'), isTrue);
    });
  });
}
