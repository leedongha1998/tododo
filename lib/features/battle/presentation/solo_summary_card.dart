import 'package:flutter/material.dart';

import '../../../core/strings.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/app_tag.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../../../core/widgets/time_ticker.dart';
import '../domain/solo_rules.dart';
import '../domain/solo_summary.dart';
import 'battle_detail_screen.dart';

/// 내 대결 탭의 진행 중 혼자 도전 카드(design §5.10): 제목 + 혼자 도전 태그 + 단계 한 줄
/// (`시작 사진까지 3:12` / `마감까지 25분` / `AI 확인 중` / `한 번 더 낼 수 있어요` / `마지막 사진까지 3:41`).
/// 단계는 [SoloSummary.stageLineAt]이 서버 값에서 고른다. 카운트다운은 표시용이다.
class SoloSummaryCard extends StatelessWidget {
  const SoloSummaryCard({super.key, required this.summary});

  final SoloSummary summary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppPanel.flat(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BattleDetailScreen(battleId: summary.battle.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              KeepWordsText(
                summary.battle.title,
                style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const AppTag(label: AppStrings.soloTag, style: neutralTagStyle),
            ],
          ),
          const SizedBox(height: 4),
          TimeTicker(
            nextChange: (now) => switch (summary.phaseAt(now)) {
              SoloPhase.startWindow || SoloPhase.retryGrace => const Duration(seconds: 1),
              SoloPhase.working => const Duration(seconds: 30),
              _ => null,
            },
            builder: (context, now) =>
                KeepWordsText(summary.stageLineAt(now), style: textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
