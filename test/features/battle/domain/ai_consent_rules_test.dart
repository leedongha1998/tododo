import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:todododo/core/strings.dart';
import 'package:todododo/features/battle/data/ai_consent.dart';
import 'package:todododo/features/battle/domain/ai_consent_rules.dart';

void main() {
  group('isConsentRequiredError', () {
    test('서버가 CONSENT_REQUIRED 힌트를 주면 동의 없음으로 본다', () {
      final error = PostgrestException(
        message: 'AI 데이터 제공 동의가 필요합니다.',
        hint: consentRequiredHint,
      );
      expect(isConsentRequiredError(error), isTrue);
    });

    test('다른 힌트나 힌트 없는 오류는 동의 문제가 아니다', () {
      expect(
        isConsentRequiredError(PostgrestException(message: '이미 매칭되었습니다.', hint: 'ALREADY_MATCHED')),
        isFalse,
      );
      expect(isConsentRequiredError(PostgrestException(message: '알 수 없는 오류')), isFalse);
      expect(isConsentRequiredError(Exception('network')), isFalse);
    });
  });

  group('aiConsentWithdrawLines (철회 확인 줄, design §5.11)', () {
    test('처리될 것이 없으면 다시 동의하기 전까지 막힌다는 문장만 보여 준다', () {
      const impact = ConsentWithdrawalImpact(activeCount: 0, pendingCount: 0);
      expect(aiConsentWithdrawLines(impact), [AppStrings.aiConsentWithdrawAfter]);
      expect(consentWithdrawalMessage(impact), AppStrings.aiConsentWithdrawAfter);
    });

    test('사람 대결만: -3점 포기 줄 + 모집 취소 줄, 혼자 도전 줄은 없다', () {
      const impact = ConsentWithdrawalImpact(
        activeCount: 2,
        pendingCount: 1,
        targets: [
          WithdrawalTarget(title: '방 청소', kind: 'battle'),
          WithdrawalTarget(title: '책상 정리', kind: 'battle'),
        ],
      );
      final lines = aiConsentWithdrawLines(impact);
      expect(lines, [
        '진행 중인 사람과의 대결 2개는 포기(패배, -3점) 처리돼요.',
        '모집 중인 대결 1개는 취소돼요.',
        '끝나는 것: 「방 청소」, 「책상 정리」',
        AppStrings.aiConsentWithdrawAfter,
      ]);
    });

    test('혼자 도전만: 각 -1점 줄과 연속 지킴 상실 줄', () {
      const impact = ConsentWithdrawalImpact(
        activeCount: 0,
        pendingCount: 0,
        soloCount: 2,
        soloStreak: 4,
        targets: [
          WithdrawalTarget(title: '설거지', kind: 'solo'),
          WithdrawalTarget(title: '빨래', kind: 'solo'),
        ],
      );
      final lines = aiConsentWithdrawLines(impact);
      expect(lines.first, '진행 중인 혼자 도전 2개는 못 지킴(각 -1점)으로 끝나요.');
      expect(lines, contains('연속 지킴 4번이 0으로 돌아가요.'));
      expect(lines.where((line) => line.contains('-3점')), isEmpty);
    });

    test('연속 지킴이 0이면 상실 줄을 그리지 않는다', () {
      const impact = ConsentWithdrawalImpact(activeCount: 0, pendingCount: 0, soloCount: 1);
      expect(aiConsentWithdrawLines(impact).where((line) => line.contains('연속 지킴')), isEmpty);
    });

    test('대상이 5개를 넘으면 나머지는 개수로 말한다', () {
      final impact = ConsentWithdrawalImpact(
        activeCount: 3,
        pendingCount: 0,
        soloCount: 4,
        targets: [for (var i = 0; i < 5; i++) WithdrawalTarget(title: '할 일 $i', kind: 'solo')],
      );
      final line = aiConsentWithdrawLines(impact).firstWhere((l) => l.startsWith('끝나는 것'));
      expect(line, endsWith('…(+2개)'));
    });

    test('서버 반환을 키 기준으로 읽는다(혼자 도전 키가 없는 옛 반환도 읽힌다)', () {
      final impact = ConsentWithdrawalImpact.fromMap({
        'active_count': 1,
        'pending_count': 0,
        'solo_count': 2,
        'solo_streak': 3,
        'targets': [
          {'title': '설거지', 'kind': 'solo'},
        ],
      });
      expect(impact.soloCount, 2);
      expect(impact.targets.single.kind, 'solo');
      final old = ConsentWithdrawalImpact.fromMap({'active_count': 1, 'pending_count': 2});
      expect(old.soloCount, 0);
      expect(old.targets, isEmpty);
    });
  });
}
