import '../../battle/data/battle.dart';
import '../../battle/data/solo_challenge.dart';
import '../../battle/domain/solo_rules.dart';

/// 지난 혼자 도전 한 줄(design §5.10). 사람 대결 기록(`BattleRecord`)과 섞지 않는다 — 승/패/무가
/// 아니라 지킴/못 지킴/무효이고, 상대가 없다. 라벨·사유는 서버 값(status·result)에서만 고른다.
class SoloRecord {
  const SoloRecord({required this.battle, required this.solo});

  final Battle battle;
  final SoloChallenge solo;

  /// 지킴 / 못 지킴 / 무효. 기록에 들어갈 상태가 아니면 null.
  String? get label => soloResultLabel(status: battle.status, result: solo.result);

  String? reason({required int startWindowMinutes}) => soloResultSubtitle(
        status: battle.status,
        result: solo.result,
        startWindowMinutes: startWindowMinutes,
      );

  bool canReplay(String myId) => canReplaySolo(
        isSolo: battle.isSolo,
        creatorId: battle.creatorId,
        myId: myId,
        status: battle.status,
      );
}
