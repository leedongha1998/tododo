import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/strings.dart';
import '../data/ai_consent.dart';

/// 서버가 "AI 데이터 제공 동의가 없다"를 알릴 때 쓰는 오류 코드(`PostgrestException.hint`).
const consentRequiredHint = 'CONSENT_REQUIRED';

/// 서버 오류가 동의 없음 때문인지. 이 경우 동의 화면으로 유도한다.
bool isConsentRequiredError(Object error) =>
    error is PostgrestException && error.hint == consentRequiredHint;

/// 철회 확인 줄(design §5.11). 0인 줄은 그리지 않는다. 점수 숫자는 종류와 맞는다(사람 대결 -3,
/// 혼자 도전 각 -1). 마지막 줄은 언제나 "다시 동의하기 전까지 …"다.
List<String> aiConsentWithdrawLines(ConsentWithdrawalImpact impact) {
  final ongoing = impact.activeCount + impact.soloCount;
  final shown = impact.targets.take(5).toList();
  return [
    if (impact.activeCount > 0) AppStrings.aiConsentWithdrawBattles(impact.activeCount),
    if (impact.soloCount > 0) AppStrings.aiConsentWithdrawSolos(impact.soloCount),
    if (impact.soloCount > 0 && impact.soloStreak > 0) AppStrings.aiConsentWithdrawStreak(impact.soloStreak),
    if (impact.pendingCount > 0) AppStrings.aiConsentWithdrawPending(impact.pendingCount),
    if (shown.isNotEmpty)
      AppStrings.aiConsentWithdrawTargets(
        shown.map((target) => '「${target.title}」').join(', '),
        ongoing > shown.length ? ongoing - shown.length : 0,
      ),
    AppStrings.aiConsentWithdrawAfter,
  ];
}

/// 철회 확인 대화상자 본문(줄을 이어 붙인 것).
String consentWithdrawalMessage(ConsentWithdrawalImpact impact) =>
    aiConsentWithdrawLines(impact).join('\n');
