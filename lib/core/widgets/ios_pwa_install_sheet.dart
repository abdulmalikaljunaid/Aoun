import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:quran_connect/core/design_system/tokens/app_colors.dart';
import 'package:quran_connect/core/utils/web_pwa_helper.dart';

/// Smart iOS Safari Install Guide bottom sheet.
///
/// Shown ONLY on iOS web browsers when NOT already in standalone PWA mode and
/// NOT dismissed within the last 7 days.
class IosPwaInstallSheet extends StatelessWidget {
  const IosPwaInstallSheet({super.key});

  static bool _shownThisSession = false;

  /// Checks all 3 conditions and displays the bottom sheet if appropriate.
  static Future<void> maybeShow(BuildContext context) async {
    if (!kIsWeb || _shownThisSession) return;
    if (!shouldShowIosPwaInstallPrompt()) return;

    _shownThisSession = true;
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const IosPwaInstallSheet(),
    ).whenComplete(dismissIosPwaInstallPrompt);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final textColor =
        isDark ? AppColors.onSurfaceDark : AppColors.onSurfaceLight;
    final mutedColor = textColor.withValues(alpha: 0.72);
    final stepBg = isDark
        ? AppColors.surfaceDarkElevated
        : AppColors.surfaceLightMuted;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(
              color: AppColors.secondary.withValues(alpha: 0.35),
              width: 1,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: mutedColor.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.install_mobile_rounded,
                        color: AppColors.primary,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ثبّت تطبيق عون على جهازك',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: textColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'أضف التطبيق إلى الشاشة الرئيسية لتجربة كاملة بدون شريط المتصفح',
                            style: TextStyle(
                              fontSize: 13,
                              color: mutedColor,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _InstallStepTile(
                  stepNumber: '1',
                  icon: Icons.ios_share_rounded,
                  text: 'اضغط على زر المشاركة (Share) أسفل الشاشة',
                  backgroundColor: stepBg,
                  textColor: textColor,
                ),
                const SizedBox(height: 10),
                _InstallStepTile(
                  stepNumber: '2',
                  icon: Icons.add_box_outlined,
                  text: 'اختر «إضافة إلى الشاشة الرئيسية» (Add to Home Screen)',
                  backgroundColor: stepBg,
                  textColor: textColor,
                ),
                const SizedBox(height: 18),
                OutlinedButton(
                  onPressed: () {
                    dismissIosPwaInstallPrompt();
                    Navigator.of(context).pop();
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textColor,
                    side: BorderSide(
                      color: AppColors.primary.withValues(alpha: 0.35),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'متابعة في المتصفح',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InstallStepTile extends StatelessWidget {
  final String stepNumber;
  final IconData icon;
  final String text;
  final Color backgroundColor;
  final Color textColor;

  const _InstallStepTile({
    required this.stepNumber,
    required this.icon,
    required this.text,
    required this.backgroundColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primary, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: textColor,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
