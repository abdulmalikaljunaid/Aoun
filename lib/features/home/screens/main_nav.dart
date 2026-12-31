import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quran_connect/features/home/screens/home_screen.dart';
import 'package:quran_connect/features/mushaf/screens/mushaf_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:quran_connect/features/sunan/screens/sunan_screen.dart';
import 'package:quran_connect/features/bookmarks/screens/bookmarks_screen.dart';
import 'package:quran_connect/features/settings/screens/settings_screen.dart';
import 'package:quran_connect/features/athkar/data/athkar_data.dart';
import 'package:quran_connect/features/athkar/screens/athkar_categories_screen.dart';
import 'package:quran_connect/features/athkar/screens/athkar_reading_screen.dart';
import 'package:quran_connect/features/memorization/assistant/presentation/screens/memorization_assistant_screen.dart';

import 'package:quran_connect/features/audio/widgets/mini_audio_player.dart';
import 'package:quran_connect/features/mushaf/providers/mushaf_provider.dart';
import 'package:quran_connect/features/mushaf/providers/mushaf_ui_provider.dart';
import 'package:quran_connect/features/mushaf/widgets/mushaf_reading_chrome.dart';
import 'package:quran_connect/core/design_system/design_system.dart';
import 'package:quran_connect/core/widgets/ios_pwa_install_sheet.dart';


class MainNav extends ConsumerStatefulWidget {
  /// Initial tab index to open with (0=Home, 1=Mushaf, 2=Sunan, 3=Athkar, 4=Social).
  /// Used by deep links from notifications.
  final int initialTab;

  /// Optional athkar category id (e.g. `morning`, `evening`, `sleep`) to push
  /// the reading screen for, after opening the Athkar tab. Used by deep links
  /// from notifications so the user lands directly on the relevant ورد.
  final String? initialAthkarCategoryId;

  const MainNav({
    super.key,
    this.initialTab = 0,
    this.initialAthkarCategoryId,
  });

  @override
  ConsumerState<MainNav> createState() => _MainNavState();
}

class _MainNavState extends ConsumerState<MainNav> {
  late int _selectedIndex = widget.initialTab.clamp(0, 4);
  Offset _miniPlayerOffset = const Offset(
    0,
    0,
  ); // Initialized in didChangeDependencies or post-frame
  bool _isPlayerOffsetInitialized = false;

  final List<Widget> _screens = [
    // Placeholder for Home, initialized in initState
    const SizedBox(),
    const MushafScreen(isWirdMode: false),
    const SunanScreen(),
    const AthkarCategoriesScreen(),
    const MemorizationAssistantScreen(),
  ];

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        IosPwaInstallSheet.maybeShow(context);
      }
    });

    _screens[0] = HomeScreen(
      onNavigate: (index) {
        // Navigation Handler
        // 0 -> Wird (Push Route)
        // 1 -> Teacher (Push Route/Search)
        // 2 -> Sunan (Index 2)
        // 3 -> Athkar (Index 3)
        // 4 -> Community (Index 4)

        if (index == 0) {
          // Push Wird Screen - Full Screen Immersive Experience
          context.push('/wird');
        } else if (index == 1) {
          // Bookmarks Logic (was Search/Teacher)
          Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => const BookmarksScreen()),
          ).then((openedInMushaf) {
            if (openedInMushaf == true && mounted) {
              setState(() => _selectedIndex = 1);
            }
          });
        } else if (index == 3) {
          // Athkar logic
          setState(() => _selectedIndex = 3);
        } else if (index == 4) {
          // Memorization
          setState(() => _selectedIndex = 4);
        }
      },
      onNavigateToMushaf: () {
        // Switch to Mushaf tab (index 1) with all features
        ref.read(showMushafUIProvider.notifier).state = false;
        setState(() => _selectedIndex = 1);
      },
      onSearchNavigate: (data) {
        final page = data['page'] ?? 1;
        final surah = data['surah'] ?? 1;
        final ayah = data['ayah'] ?? 1;
        // Set highlight for the target ayah
        ref.read(highlightedAyahProvider.notifier).state = HighlightedAyah(
          surah: surah,
          ayah: ayah,
          page: page,
        );
        // Switch to Mushaf tab and jump to the target page
        ref.read(mushafPageProvider.notifier).setPage(page);
        ref.read(showMushafUIProvider.notifier).state = false;
        setState(() => _selectedIndex = 1);
      },
    );

    // Handle deep links from widgets
    // Deep links are handled by GoRouter in router.dart
    // When widget is tapped, it opens the app with the deep link URI
    // GoRouter will route to the appropriate screen

    // If a specific athkar category was requested via deep link, push its
    // reading screen once the tab is mounted.
    final pendingCategoryId = widget.initialAthkarCategoryId;
    if (pendingCategoryId != null && pendingCategoryId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final category = AthkarData.categories.firstWhere(
          (c) => c.id == pendingCategoryId,
          orElse: () => AthkarData.categories.first,
        );
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AthkarReadingScreen(category: category),
          ),
        );
      });
    }
  }



  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isPlayerOffsetInitialized) {
      final size = MediaQuery.of(context).size;
      // Default position: Bottom (minus nav bar height ~90)
      _miniPlayerOffset = Offset(0, size.height - 180);
      _isPlayerOffsetInitialized = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Determine active content
    final isHome = _selectedIndex == 0;
    // Index 1 is Mushaf (Reading)
    final isReading = _selectedIndex == 1;

    // When the top reading chrome appears, push the mini player down once if it
    // would otherwise sit under the toolbar/slider.
    ref.listen<bool>(showMushafUIProvider, (previous, next) {
      if (next && _selectedIndex == 1) {
        final mediaQuery = MediaQuery.of(context);
        final minTop = mediaQuery.padding.top + kMushafReadingChromeHeight + 8;
        if (_miniPlayerOffset.dy < minTop) {
          setState(() {
            _miniPlayerOffset = Offset(_miniPlayerOffset.dx, minTop);
          });
        }
      }
    });

    return PopScope(
      canPop: !isReading,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && isReading) {
          // Restore system UI when leaving Mushaf
          SystemChrome.setEnabledSystemUIMode(
            SystemUiMode.edgeToEdge,
            overlays: SystemUiOverlay.values,
          );
          setState(() => _selectedIndex = 0);
        }
      },
      child: Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      appBar:
          (isHome || isReading)
              ? null
              : AppBar(
                title: const Text('عون'),
                centerTitle: true,
                actions: [
                  // Non-reading actions moved to QuickActionsGrid on home screen
                  IconButton(
                    icon: const Icon(Icons.settings),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const SettingsScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
      body: Stack(
        children: [
          _screens[_selectedIndex],
          // The top reading chrome (toolbar + page slider) is owned by
          // MushafScreen so it is consistent across the tab and deep links.
          // Draggable Mini Audio Player
          Positioned(
            left: _miniPlayerOffset.dx,
            top: _miniPlayerOffset.dy,
            child: GestureDetector(
              onPanUpdate: (details) {
                setState(() {
                  final mediaQuery = MediaQuery.of(context);
                  final screenSize = mediaQuery.size;
                  // Restrict movement to screen bounds (approximate player size 350x90)
                  double newDx = _miniPlayerOffset.dx + details.delta.dx;
                  double newDy = _miniPlayerOffset.dy + details.delta.dy;

                  // Keep the player below the top reading chrome while it is
                  // visible so it never covers the toolbar or page slider.
                  final minTop = isReading && ref.read(showMushafUIProvider)
                      ? mediaQuery.padding.top + kMushafReadingChromeHeight + 8
                      : 0.0;

                  newDx = newDx.clamp(0.0, screenSize.width - 50);
                  newDy = newDy.clamp(minTop, screenSize.height - 150);

                  _miniPlayerOffset = Offset(newDx, newDy);
                });
              },
              child: SizedBox(
                width:
                    MediaQuery.of(context)
                        .size
                        .width, // Keep full width for now but allow vertical move primarily?
                // Actually to support X move we need explicit width or constraints.
                // But MiniAudioPlayer has 'margin' which centers it.
                // Let's wrap in a Container that absorbs the drag.
                child: const MiniAudioPlayer(),
              ),
            ),
          ),
        ],
      ),
    // Bottom Navigation Bar - hidden only during fullscreen Mushaf reading;
      // appears together with the top toolbar whenever the user taps the page.
      bottomNavigationBar:
          (isReading && !ref.watch(showMushafUIProvider))
              ? null
              : SafeArea(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: AppRadius.xlAll,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 20,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: AppRadius.xlAll,
                    child: NavigationBar(
                      height: 65,
                      elevation: 0,
                      backgroundColor: Colors.transparent,
                      selectedIndex: _selectedIndex,
                      indicatorColor: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.15),
                      onDestinationSelected: (index) {
                        // Reset Mushaf UI to fullscreen when switching to Mushaf tab
                        if (index == 1) {
                          ref.read(showMushafUIProvider.notifier).state = false;
                        }
                        setState(() {
                          _selectedIndex = index;
                        });
                      },
                      destinations: [
                        _buildNavDestination(
                          iconId: AppIconId.navHome,
                          label: 'الرئيسية',
                        ),
                        _buildNavDestination(
                          iconId: AppIconId.navMushaf,
                          label: 'مصحف',
                        ),
                        _buildNavDestination(
                          iconId: AppIconId.navSunan,
                          label: 'سنن',
                        ),
                        _buildNavDestination(
                          iconId: AppIconId.navAthkar,
                          label: 'أذكار',
                        ),
                        _buildNavDestination(
                          iconId: AppIconId.navMemorization,
                          label: 'حفظ',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
    ),
    );
  }

  NavigationDestination _buildNavDestination({
    required AppIconId iconId,
    required String label,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return NavigationDestination(
      icon: AppIcon(
        iconId,
        outlined: true,
        color: colorScheme.onSurface.withValues(alpha: 0.5),
      ),
      selectedIcon: AppIcon(iconId, color: colorScheme.primary),
      label: label,
    );
  }
}
