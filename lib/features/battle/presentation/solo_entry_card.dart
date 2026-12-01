import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/strings.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/app_tag.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../domain/battle_providers.dart';
import '../domain/solo_rules.dart';

/// 혼자 도전 입구 카드(design §5.2). 찾기 탭 목록의 첫 칸에 있다 — 실제 모집이 있으면 스크롤로
/// 밀려나고, 모집이 없을 때는 화면 맨 위에서 "지금 혼자 할 수 있는 것"을 가리킨다.
///
/// 남은 횟수·연속 지킴을 읽지 못하면 숫자 줄만 빼고 카드는 그대로 둔다(시작 화면이 다시 읽고
/// 거기서 오류를 보여 준다 — 입구는 관문이 아니다).
class SoloEntryCard extends ConsumerWidget {
  const SoloEntryCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final setupAsync = ref.watch(soloSetupProvider);
    if (setupAsync.hasError) debugPrint('soloSetupProvider (entry) error: ${setupAsync.error}');
    final setup = setupAsync.value;

    return AppPanel.flat(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    KeepWordsText(
                      AppStrings.soloEntryTitle,
                      style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (setup != null)
                      AppTag(label: soloStreakLine(SoloStreakPlace.chip, setup.streak), style: neutralTagStyle),
                  ],
                ),
                const SizedBox(height: 4),
                KeepWordsText(
                  AppStrings.soloEntryHint(setup?.startWindowMinutes ?? 5),
                  style: textTheme.bodySmall?.copyWith(color: AppPalette.inkMuted),
                ),
                if (setup != null) ...[
                  const SizedBox(height: 4),
                  KeepWordsText(
                    setup.dailyLeft > 0
                        ? AppStrings.soloDailyLeft(setup.dailyLeft, setup.dailyLimit)
                        : AppStrings.soloDailyNone(setup.dailyLimit),
                    style: textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Icon(AppIcons.chevronRight, color: AppPalette.inkMuted),
        ],
      ),
    );
  }
}
