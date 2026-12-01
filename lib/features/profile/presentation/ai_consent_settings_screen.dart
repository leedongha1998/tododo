import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/strings.dart';
import '../../../core/widgets/app_button_styles.dart';
import '../../../core/widgets/app_loader.dart';
import '../../../core/widgets/app_panel.dart';
import '../../../core/widgets/keep_words_text.dart';
import '../../battle/data/ai_consent.dart';
import '../../battle/domain/ai_consent_providers.dart';
import '../../battle/domain/ai_consent_rules.dart';
import '../../battle/domain/battle_providers.dart';
import '../../battle/domain/open_recruit_feed.dart';
import '../../battle/presentation/ai_consent_screen.dart';
import '../domain/profile_providers.dart';

/// AI 데이터 제공 동의 상태 화면(프로필 메뉴 → 들어옴). 상태 확인, 동의하기, 동의 철회.
///
/// 2026-11-12에 프로필 탭의 한 칸(`AiConsentSection`)에서 **화면으로 분리했다**(오너 안 B).
/// 프로필을 열 때마다 서버 조회 결과와 위험 버튼이 보일 이유가 없고, 철회는 진행 중 대결을
/// 포기로 끝내는 동작이라 한 단계 들어와서 하는 편이 맞다.
///
/// 동의 **내용**(받는 자·항목·목적·보유 기간·거부 권리)은 여기 없다 — 처음 동의받는
/// `AiConsentScreen`이 그 화면이고, 이 화면은 그 화면을 띄우는 자리다. 두 곳에 같은 문구를
/// 두면 한쪽만 고쳐질 수 있다.
class AiConsentSettingsScreen extends ConsumerStatefulWidget {
  const AiConsentSettingsScreen({super.key});

  @override
  ConsumerState<AiConsentSettingsScreen> createState() => _AiConsentSettingsScreenState();
}

class _AiConsentSettingsScreenState extends ConsumerState<AiConsentSettingsScreen> {
  bool _withdrawing = false;

  Future<void> _give() async {
    // 동의 화면이 저장과 상태 갱신까지 하고 닫힌다.
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AiConsentScreen()),
    );
  }

  Future<void> _withdraw() async {
    final repo = ref.read(aiConsentRepositoryProvider);
    // 대화상자가 다시 그려져도 조회를 한 번만 하도록 열기 전에 만든다.
    final impactFuture = repo.fetchWithdrawalImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _WithdrawConsentDialog(impact: impactFuture),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _withdrawing = true);
    try {
      await repo.withdrawConsent();
      // 진행 중 대결은 포기로, 모집은 취소로 끝났으므로 대결 목록과 전적도 다시 읽는다.
      ref.invalidate(myAiConsentProvider);
      ref.invalidate(myBattlesProvider);
      ref.invalidate(myRecruitsProvider);
      // 동의 없이는 참가도 막히므로, 다시 본 목록이 지금 상태와 맞게 첫 묶음부터 시작하게 한다.
      ref.invalidate(openRecruitFeedProvider);
      ref.invalidate(battleRecordsProvider);
      // 진행 중인 혼자 도전도 못 지킴(포기)으로 끝난다(bot-redefine).
      ref.invalidate(soloRecordsProvider);
      ref.invalidate(mySoloSummariesProvider);
      ref.invalidate(soloSetupProvider);
      // 철회는 진행 중 대결을 포기(-3)로, 혼자 도전을 못 지킴(-1)으로 끝내므로 점수도 함께 바뀐다.
      ref.invalidate(myPlayerStatsProvider);
      messenger.showSnackBar(
        const SnackBar(content: KeepWordsText(AppStrings.aiConsentWithdrawDone)),
      );
    } catch (e) {
      debugPrint('withdrawConsent failed: $e');
      messenger.showSnackBar(
        const SnackBar(content: KeepWordsText(AppStrings.aiConsentWithdrawFailed)),
      );
    } finally {
      if (mounted) setState(() => _withdrawing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final consentAsync = ref.watch(myAiConsentProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const KeepWordsText(AppStrings.aiConsentSection)),
      body: ListView(
        // 화면 가장자리 20(redesign design 4.1).
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          consentAsync.when(
            data: (consent) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 지금 상태가 이 화면의 첫 줄이다. 동의한 날짜까지 적어 "언제 동의했더라"에 답한다.
                AppPanel.tone(
                  tone: consent == null ? AppTone.neutral : AppTone.success,
                  child: KeepWordsText(
                    consent == null
                        ? AppStrings.aiConsentStatusNotGiven
                        : AppStrings.aiConsentStatusGiven(_formatDate(consent)),
                    style: textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(height: 16),
                // 동의하지 않았을 때 무엇이 막히는지는 두 상태 모두에서 참이다
                // (동의 전에는 "그래서 막혀 있다", 동의 후에는 "철회하면 막힌다").
                KeepWordsText(AppStrings.aiConsentRefusal, style: textTheme.bodyMedium),
                const SizedBox(height: 24),
                if (consent == null)
                  FilledButton(
                    onPressed: _give,
                    child: const KeepWordsText(AppStrings.aiConsentGive),
                  )
                else
                  // 철회는 다시 동의하면 되돌릴 수 있다 — 계정 삭제(빨간 채움)보다 한 단계 낮은 위험 토널.
                  OutlinedButton(
                    style: AppButtonStyles.dangerTonal,
                    onPressed: _withdrawing ? null : _withdraw,
                    child: _withdrawing
                        ? const AppLoader.small()
                        : const KeepWordsText(AppStrings.aiConsentWithdraw),
                  ),
              ],
            ),
            loading: () => const Center(child: AppLoader.medium()),
            error: (error, stackTrace) {
              debugPrint('myAiConsentProvider error: $error');
              return const KeepWordsText(AppStrings.aiConsentLoadFailed);
            },
          ),
        ],
      ),
    );
  }
}

String _formatDate(AiConsent consent) {
  final local = consent.consentedAt.toLocal();
  return '${local.year}년 ${local.month}월 ${local.day}일';
}

/// 철회 확인. 서버에서 처리될 대결 수를 받아 온 뒤에야 확인 버튼을 누를 수 있다.
class _WithdrawConsentDialog extends StatelessWidget {
  const _WithdrawConsentDialog({required this.impact});

  final Future<ConsentWithdrawalImpact> impact;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ConsentWithdrawalImpact>(
      future: impact,
      builder: (context, snapshot) {
        final Widget content;
        if (snapshot.hasError) {
          debugPrint('fetchWithdrawalImpact failed: ${snapshot.error}');
          content = const KeepWordsText(AppStrings.aiConsentWithdrawImpactFailed);
        } else if (!snapshot.hasData) {
          content = const Align(alignment: Alignment.centerLeft, child: AppLoader.small());
        } else {
          content = KeepWordsText(consentWithdrawalMessage(snapshot.data!));
        }

        return AlertDialog(
          title: const KeepWordsText(AppStrings.aiConsentWithdrawConfirmTitle),
          content: content,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const KeepWordsText(AppStrings.cancel),
            ),
            FilledButton(
              style: AppButtonStyles.danger,
              onPressed: snapshot.hasData ? () => Navigator.of(context).pop(true) : null,
              child: const KeepWordsText(AppStrings.aiConsentWithdrawConfirm),
            ),
          ],
        );
      },
    );
  }
}
