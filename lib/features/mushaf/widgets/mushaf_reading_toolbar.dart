import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quran_connect/features/mushaf/providers/mushaf_provider.dart';
import 'package:quran_connect/features/mushaf/providers/mushaf_reading_mode_provider.dart';
import 'package:quran_connect/features/mushaf/providers/mushaf_ui_provider.dart';
import 'package:quran_connect/features/mushaf/screens/mushaf_index_screen.dart';
import 'package:quran_connect/features/search/screens/search_screen.dart';
import 'package:quran_connect/features/audio/screens/audio_settings_screen.dart';
import 'package:quran_connect/core/services/settings_service.dart';
import 'package:quran_connect/main.dart';

/// Professional floating toolbar for the Mushaf reading experience.
class MushafReadingToolbar extends ConsumerWidget {
  /// When true, the toolbar is hosted inside [MushafReadingChrome], which owns
  /// the top [SafeArea]. In that case the toolbar drops its own [SafeArea] and
  /// top padding to avoid double insets.
  final bool embedded;

  const MushafReadingToolbar({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showUI = ref.watch(showMushafUIProvider);
    if (!showUI) return const SizedBox.shrink();

    final currentPage = ref.watch(mushafPageProvider);
    final readingMode = ref.watch(mushafReadingModeProvider);
    final isNight = readingMode == MushafReadingMode.night;
    final revealAll = ref.watch(revealAllProvider);

    final bar = Container(
      padding: EdgeInsets.symmetric(
        horizontal: 8,
        vertical: embedded ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: embedded ? 0.60 : 0.75),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFE6BE3B).withValues(alpha: 0.25),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // Eye Toggle (Reveal / Hide all verses at once)
          _ToolbarButton(
            icon: revealAll ? Icons.visibility_rounded : Icons.visibility_off_rounded,
            tooltip: revealAll ? 'إخفاء جميع الآيات' : 'إظهار جميع الآيات',
            isActive: revealAll,
            activeColor: const Color(0xFFE6BE3B),
            onTap: () {
              if (!kIsWeb) HapticFeedback.selectionClick();
              final newState = !revealAll;
              ref.read(revealAllProvider.notifier).state = newState;
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      Icon(
                        newState ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        newState
                            ? 'تم إظهار جميع الآيات'
                            : 'تم إخفاء الآيات (انقر على الآية لإظهارها تدريجياً)',
                      ),
                    ],
                  ),
                  duration: const Duration(seconds: 2),
                  behavior: SnackBarBehavior.floating,
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              );
            },
          ),
          // Divider
          _ToolbarDivider(),
          // Search
          _ToolbarButton(
            icon: Icons.search_rounded,
            tooltip: 'بحث',
            onTap: () async {
              final result = await Navigator.push<Map<String, int>>(
                context,
                MaterialPageRoute(
                  builder: (context) => const SearchScreen(),
                ),
              );
              if (result != null) {
                final page = result['page'] ?? 1;
                final surah = result['surah'] ?? 1;
                final ayah = result['ayah'] ?? 1;
                // Set highlight for the target ayah
                ref.read(highlightedAyahProvider.notifier).state =
                    HighlightedAyah(
                  surah: surah,
                  ayah: ayah,
                  page: page,
                );
                ref.read(mushafPageProvider.notifier).setPage(page);
              }
            },
          ),
          // Jump to Surah
          _ToolbarButton(
            icon: Icons.format_list_bulleted_rounded,
            tooltip: 'فهرس السور',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const MushafIndexScreen(),
                ),
              );
            },
          ),
          // Divider
          _ToolbarDivider(),
          // Theme Toggle
          _ToolbarButton(
            icon: isNight ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            tooltip: isNight ? 'الوضع النهاري' : 'الوضع الليلي',
            isActive: isNight,
            activeColor: const Color(0xFFE6BE3B),
            onTap: () async {
              await ref
                  .read(mushafReadingModeProvider.notifier)
                  .toggleMode();
              final currentMode = ref.read(mushafReadingModeProvider);
              final settingsService = ref.read(settingsServiceProvider);
              final newThemeMode =
                  currentMode == MushafReadingMode.night ? 'dark' : 'light';
              await settingsService.setThemeMode(newThemeMode);
              ref.invalidate(themeModeProvider);
            },
          ),
          // Divider
          _ToolbarDivider(),
          // Save / Toggle Bookmark
          _ToolbarButton(
            icon: ref.watch(pageBookmarkProvider) == currentPage
                ? Icons.bookmark_rounded
                : Icons.bookmark_border_rounded,
            tooltip: 'حفظ/إزالة العلامة',
            isActive: ref.watch(pageBookmarkProvider) == currentPage,
            activeColor: const Color(0xFFE6BE3B),
            onTap: () {
              final wasSaved = ref.read(pageBookmarkProvider) == currentPage;
              ref.read(pageBookmarkProvider.notifier).toggleBookmark(currentPage);
              
              final isSaved = !wasSaved;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      Icon(
                        isSaved ? Icons.check_circle : Icons.info_outline, 
                        color: Colors.white, 
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(isSaved ? 'تم حفظ العلامة — صفحة $currentPage' : 'تم إزالة العلامة'),
                    ],
                  ),
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              );
            },
          ),
          // Go To Bookmark
          if (ref.watch(pageBookmarkProvider) != null && ref.watch(pageBookmarkProvider) != currentPage)
            _ToolbarButton(
              icon: Icons.collections_bookmark_rounded,
              tooltip: 'الانتقال للعلامة',
              onTap: () {
                final savedPage = ref.read(pageBookmarkProvider);
                if (savedPage != null) {
                  ref.read(mushafPageProvider.notifier).setPage(savedPage);
                }
              },
            ),
          // Divider
          _ToolbarDivider(),
          // Audio
          _ToolbarButton(
            icon: Icons.headphones_rounded,
            tooltip: 'الاستماع',
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const AudioSettingsScreen(),
                ),
              );
            },
          ),
        ],
      ),
    );

    if (embedded) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: bar,
      );
    }

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: bar,
      ),
    );
  }
}

/// Individual toolbar action button with press animation
class _ToolbarButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isActive;
  final Color? activeColor;

  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isActive = false,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = isActive
        ? (activeColor ?? const Color(0xFFE6BE3B))
        : Colors.white.withValues(alpha: 0.85);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          splashColor: Colors.white.withValues(alpha: 0.1),
          highlightColor: Colors.white.withValues(alpha: 0.05),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: isActive
                ? BoxDecoration(
                    color: (activeColor ?? const Color(0xFFE6BE3B))
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  )
                : null,
            child: Icon(icon, color: color, size: 20),
          ),
        ),
      ),
    );
  }
}

/// Thin vertical divider for the toolbar
class _ToolbarDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 18,
      width: 1,
      color: Colors.white.withValues(alpha: 0.15),
    );
  }
}
