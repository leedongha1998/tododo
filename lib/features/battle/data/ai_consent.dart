/// AI 데이터 제공 동의 기록(본인 것만 읽힌다).
class AiConsent {
  const AiConsent({required this.version, required this.consentedAt});

  /// 동의한 동의서 문안 버전.
  final String version;
  final DateTime consentedAt;

  factory AiConsent.fromMap(Map<String, dynamic> map) => AiConsent(
        version: map['consent_version'] as String,
        consentedAt: DateTime.parse(map['consented_at'] as String),
      );
}

/// 철회로 끝나는 것 하나(제목·종류). 종류는 `battle`(사람 대결) 또는 `solo`(혼자 도전).
class WithdrawalTarget {
  const WithdrawalTarget({required this.title, required this.kind});

  final String title;
  final String kind;
}

/// 동의를 철회하면 처리될 것들. 철회 확인 문구에 쓴다(서버 `get_consent_withdrawal_impact` 결과).
class ConsentWithdrawalImpact {
  const ConsentWithdrawalImpact({
    required this.activeCount,
    required this.pendingCount,
    this.soloCount = 0,
    this.soloStreak = 0,
    this.targets = const [],
  });

  /// 포기 처리될 진행 중(active/judging) 사람 대결 수.
  final int activeCount;

  /// 취소될 모집 중(pending) 대결 수.
  final int pendingCount;

  /// 못 지킴(포기)으로 끝날 진행 중 혼자 도전 수.
  final int soloCount;

  /// 지금 연속 지킴(혼자 도전이 하나라도 끝나면 0이 된다).
  final int soloStreak;

  /// 끝나는 것(오래된 순, 서버가 최대 5개).
  final List<WithdrawalTarget> targets;

  static int _intOf(Object? value) => value == null ? 0 : (value as num).toInt();

  factory ConsentWithdrawalImpact.fromMap(Map<String, dynamic> map) => ConsentWithdrawalImpact(
        activeCount: _intOf(map['active_count']),
        pendingCount: _intOf(map['pending_count']),
        soloCount: _intOf(map['solo_count']),
        soloStreak: _intOf(map['solo_streak']),
        targets: [
          for (final item in (map['targets'] as List?) ?? const [])
            WithdrawalTarget(
              title: (item as Map)['title'] as String,
              kind: item['kind'] as String? ?? 'battle',
            ),
        ],
      );
}
