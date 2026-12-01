import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/strings.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/app_tag.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../../../core/supabase/supabase_init.dart';
import '../../battle/domain/battle_providers.dart';
import '../../battle/presentation/solo_start_sheet.dart';
import '../../battle/presentation/battle_chips.dart';
import '../../battle/presentation/battle_detail_screen.dart';
import '../domain/battle_record.dart';
import '../domain/profile_providers.dart';
import '../domain/solo_record.dart';

/// 지난 대결 목록. 2026-11-12에 프로필 탭에서 **떼어 내 메뉴 뒤로 보냈다**(오너 안 B) —
/// 프로필을 열 때마다 가장 먼저 보이던 것이 전적 목록이라 점수·계정·동의가 그 아래로 밀렸다.
///
/// 끝난 대결은 내 대결 탭에서 빠지므로 지난 증거와 결과를 다시 볼 경로는 여기뿐이다.
class BattleRecordsScreen extends ConsumerWidget {
  const BattleRecordsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final humanAsync = ref.watch(battleRecordsProvider);
    final soloAsync = ref.watch(soloRecordsProvider);
    // 사람 대결과 혼자 도전을 시간순(만든 순, 최신 먼저)으로 함께 보여 주되 줄 모양은 따로다.
    // 한쪽이라도 실패하면 목록 전체를 실패로 보인다(일부만 보이면 기록이 사라진 것처럼 읽힌다).
    final AsyncValue<List<Object>> recordsAsync = switch ((humanAsync, soloAsync)) {
      (AsyncData(value: final human), AsyncData(value: final solo)) => AsyncData(
          <Object>[...human, ...solo]..sort((a, b) => _createdAt(b).compareTo(_createdAt(a))),
        ),
      (AsyncError(:final error, :final stackTrace), _) => AsyncError(error, stackTrace),
      (_, AsyncError(:final error, :final stackTrace)) => AsyncError(error, stackTrace),
      _ => const AsyncLoading(),
    };

    return Scaffold(
      appBar: AppBar(title: const KeepWordsText(AppStrings.profileHistorySection)),
      body: recordsAsync.when(
        data: (records) {
          if (records.isEmpty) {
            return const Padding(
              // 화면 가장자리 20(redesign design 4.1).
              padding: EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: KeepWordsText(AppStrings.profileRecordEmpty),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            itemCount: records.length,
            // 목록 항목 사이 12(redesign design 4.1).
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) => switch (records[index]) {
              final SoloRecord solo => SoloRecordTile(record: solo),
              final record => BattleRecordTile(record: record as BattleRecord),
            },
          );
        },
        loading: () => const Center(child: AppLoader.medium()),
        error: (error, stackTrace) {
          debugPrint('battleRecordsProvider error: $error');
          return const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: KeepWordsText(AppStrings.profileLoadRecordFailed),
          );
        },
      ),
    );
  }
}

DateTime _createdAt(Object record) => switch (record) {
      final SoloRecord solo => solo.battle.createdAt,
      final record => (record as BattleRecord).battle.createdAt,
    };

/// 지난 혼자 도전 한 줄(design §5.10): 제목 + 혼자 도전 태그 + 지킴/못 지킴/무효 + 사유 + 다시 걸기.
class SoloRecordTile extends ConsumerWidget {
  const SoloRecordTile({super.key, required this.record});

  final SoloRecord record;

  Future<void> _replay(BuildContext context, WidgetRef ref) async {
    final battle = record.battle;
    final id = await showSoloStartSheet(
      context,
      ref,
      SoloReplayStart(
        title: battle.title,
        minCriteria: battle.minCriteria,
        sourceBattleId: battle.id,
        previousDurationMinutes: battle.durationMinutes,
      ),
    );
    if (id == null || !context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => BattleDetailScreen(battleId: id)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final mutedColor = Theme.of(context).colorScheme.onSurfaceVariant;
    // 사유의 "N분"은 서버 값이다. 사전 값을 아직 읽지 못한 잠깐은 서버 기본값(5분)으로 그린다.
    final windowMinutes = ref.watch(soloSetupProvider).value?.startWindowMinutes ?? 5;
    final reason = record.reason(startWindowMinutes: windowMinutes);
    final label = record.label;
    final canReplay = record.canReplay(supabase.auth.currentUser?.id ?? '');

    return AppPanel.raised(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BattleDetailScreen(battleId: record.battle.id)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KeepWordsText(
                  record.battle.title,
                  style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                  wrap: KeepWordsWrap.balanced,
                ),
                const SizedBox(height: 8),
                const AppTag(label: AppStrings.soloTag, style: neutralTagStyle),
                if (reason != null) ...[
                  const SizedBox(height: 4),
                  KeepWordsText(reason, style: textTheme.bodySmall?.copyWith(color: mutedColor)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (label != null) KeepWordsText(label, style: textTheme.titleSmall),
              if (canReplay)
                TextButton(
                  onPressed: () => _replay(context, ref),
                  child: const KeepWordsText(AppStrings.soloReplay),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 한 대결을 떠 있는 카드 한 장으로 그려 항목끼리의 경계가 보이게 한다.
class BattleRecordTile extends StatelessWidget {
  const BattleRecordTile({super.key, required this.record});

  final BattleRecord record;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final mutedColor = Theme.of(context).colorScheme.onSurfaceVariant;

    return AppPanel.raised(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BattleDetailScreen(battleId: record.battle.id)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 대결 제목은 사용자가 입력한 문장이라 본문 글꼴로 둔다.
                KeepWordsText(
                  record.battle.title,
                  style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                  // 글꼴은 본문이지만 역할은 카드 제목이라 줄 길이를 고르게 한다(redesign 후속 2 W2).
                  wrap: KeepWordsWrap.balanced,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    BattleTypeBadge(type: record.battle.type),
                    const SizedBox(width: 8),
                    Flexible(
                      child: KeepWordsText(
                        '${AppStrings.battleVersus} ${record.otherPartyName}',
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(color: mutedColor),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ResultLabel.small(result: record.result),
        ],
      ),
    );
  }
}
