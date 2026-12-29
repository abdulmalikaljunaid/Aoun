import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quran_connect/core/design_system/design_system.dart';
import 'package:quran_connect/features/athkar/data/athkar_data.dart';
import 'package:quran_connect/features/athkar/models/dhikr_model.dart';
import 'package:quran_connect/core/services/athkar_completion_service.dart';
import 'package:quran_connect/core/services/athkar_streak_service.dart';
import 'package:quran_connect/core/services/notification_service.dart';
import 'package:percent_indicator/circular_percent_indicator.dart';

import 'package:quran_connect/core/data/athkar_motivational_messages.dart';
import 'package:quran_connect/features/athkar/widgets/athkar_completion_dialog.dart';
import 'package:quran_connect/features/athkar/widgets/dhikr_benefit_section.dart';

class AthkarReadingScreen extends StatefulWidget {
  final DhikrCategory category;

  const AthkarReadingScreen({super.key, required this.category});

  @override
  State<AthkarReadingScreen> createState() => _AthkarReadingScreenState();
}

class _AthkarReadingScreenState extends State<AthkarReadingScreen> {
  late List<DhikrItem> _items;
  final Map<String, int> _progress = {};
  final AthkarCompletionService _completionService = AthkarCompletionService();
  final AthkarStreakService _streakService = AthkarStreakService();
  final NotificationService _notificationService = NotificationService();
  
  int _currentStreak = 0;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _items = AthkarData.items[widget.category.id] ?? [];
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
    });

    // تحميل تقدم جميع العناصر والستريك بشكل متوازي (أسرع بكثير)
    final itemIds = _items.map((item) => item.id).toList();
    final results = await Future.wait([
      _completionService.getAllItemsProgress(widget.category.id, itemIds),
      _streakService.getCurrentStreak(widget.category.id),
    ]);

    final allProgress = results[0] as Map<String, int>;
    final streak = results[1] as int;

    // Normalize progress so that no stored count exceeds the item's required count
    final normalizedProgress = <String, int>{};
    for (final item in _items) {
      final storedCount = allProgress[item.id] ?? 0;
      final safeCount = storedCount > item.count ? item.count : storedCount;
      normalizedProgress[item.id] = safeCount;
    }

    _progress.addAll(normalizedProgress);

    if (mounted) {
      setState(() {
        _currentStreak = streak;
        _isLoading = false;
      });
    }
  }

  Future<void> _increment(DhikrItem item, {bool markAsDone = false}) async {
    final currentCount = _progress[item.id]!;
    
    if (currentCount < item.count) {
      final newCount = markAsDone ? item.count : currentCount + 1;
      
      setState(() {
        _progress[item.id] = newCount;
      });
      if (!kIsWeb) HapticFeedback.lightImpact();

      // Save progress
      await _completionService.saveItemProgress(
        widget.category.id,
        item.id,
        newCount,
      );

      // Check if item is completed
      if (newCount == item.count) {
        if (!kIsWeb) HapticFeedback.mediumImpact();
        
        // Show in-app motivational message
        final message = AthkarMotivationalMessages.getRandomItemMessage(
          categoryId: widget.category.id,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
              backgroundColor: Theme.of(context).primaryColor,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
        }
        
        // Check if entire category is completed
        await _checkCategoryCompletion();
      }
    }
  }

  Future<void> _checkCategoryCompletion() async {
    // Check if all items are completed
    bool allCompleted = true;
    for (var item in _items) {
      if (_progress[item.id]! < item.count) {
        allCompleted = false;
        break;
      }
    }

    if (allCompleted) {
      // Check if category was already completed today
      final wasCompletedToday = await _streakService.isCompletedToday(widget.category.id);
      
      if (!wasCompletedToday) {
        // Update streak
        await _streakService.completeCategory(widget.category.id);
        final newStreak = await _streakService.getCurrentStreak(widget.category.id);
        
        // Check if freeze credit was awarded today
        final freezeCreditAwarded = await _streakService.wasFreezeCreditAwardedToday(widget.category.id);
        
        if (mounted) {
          setState(() {
            _currentStreak = newStreak;
          });
          
          // Show category completion notification (external notification)
          await _notificationService.showAthkarCategoryCompletionNotification(
            widget.category.id,
            newStreak,
          );

          // Show freeze credit notification if awarded
          if (freezeCreditAwarded && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    const AppIcon(
                      AppIconId.uiFreeze,
                      size: AppIconSize.md,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        AthkarMotivationalMessages.getRandomFreezeCreditAwardMessage(),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                backgroundColor: AppColors.info,
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            );
          }

          // Show spiritual celebration dialog
          if (mounted) {
            showDialog(
              context: context,
              barrierDismissible: false,
              builder: (context) => AthkarCompletionDialog(
                category: widget.category,
                streak: newStreak,
                freezeCreditAwarded: freezeCreditAwarded,
                onClose: () {
                  Navigator.of(context).pop(); // Close dialog
                  Navigator.of(context).pop(); // Return to categories screen
                },
              ),
            );
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final completedCount = _isLoading
        ? 0
        : _items.where((item) => _progress[item.id]! >= item.count).length;
    final completionPercentage =
        _items.isNotEmpty ? completedCount / _items.length : 0.0;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: Text(
              widget.category.title,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            actions: [
              if (!_isLoading && _currentStreak > 0)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm + 4,
                        vertical: AppSpacing.xs + 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.12),
                        borderRadius: AppRadius.pillAll,
                      ),
                      child: Row(
                        children: [
                          const AppIcon(
                            AppIconId.uiStreak,
                            size: AppIconSize.sm,
                            color: AppColors.warning,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            '$_currentStreak',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppColors.warning,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (_isLoading)
            const SliverToBoxAdapter(
              child: AppShimmerList(itemCount: 3, itemHeight: 220),
            )
          else ...[
            // Category completion progress indicator
            if (_items.isNotEmpty)
              SliverToBoxAdapter(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: AppRadius.mdAll,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'التقدم العام',
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              '$completedCount من ${_items.length} مكتمل',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      CircularPercentIndicator(
                        radius: 40.0,
                        lineWidth: 6.0,
                        percent: completionPercentage,
                        center: Text(
                          '${(completionPercentage * 100).toInt()}%',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        progressColor: theme.colorScheme.primary,
                        backgroundColor:
                            theme.brightness == Brightness.dark
                                ? AppColors.onSurfaceDark.withValues(alpha: 0.1)
                                : AppColors.surfaceLightMuted,
                      ),
                    ],
                  ),
                ),
              ),
            // List of dhikr items
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.lg + 4,
              ),
              sliver: SliverList.builder(
                itemCount: _items.length,
                itemBuilder: (context, index) {
                  final item = _items[index];
                  final storedCount = _progress[item.id] ?? 0;
                  final safeCount =
                      storedCount > item.count ? item.count : storedCount;

                  // Show a section header above items that begin a new logical
                  // section (only meaningful for the morning/evening lists).
                  final sectionTitle = _sectionTitleFor(item.id, index);

                  final card = _DhikrPracticeCard(
                    item: item,
                    count: safeCount,
                    itemIndex: index,
                    itemTotal: _items.length,
                    onIncrement: () => _increment(item),
                    onMarkDone: () => _increment(item, markAsDone: true),
                  );

                  if (sectionTitle == null) return card;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SectionHeader(title: sectionTitle),
                      card,
                    ],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Returns the section header title to render directly above the item at
  /// [index] with id [itemId], or `null` if no header should be shown.
  ///
  /// Section breaks are derived from item ids and only apply to the morning
  /// (`m*`) and evening (`e*`) categories. Other categories render a flat list.
  String? _sectionTitleFor(String itemId, int index) {
    final categoryId = widget.category.id;
    if (categoryId != 'morning' && categoryId != 'evening') return null;

    String sectionOf(String id) {
      // First letter is the category prefix (m/e); the rest is the numeric id.
      final n = int.tryParse(id.substring(1)) ?? -1;
      if (n >= 5 && n <= 8) return 'quran';
      if ((n >= 9 && n <= 28) || n == 30) return 'core';
      if (n == 3 || n == 4 || n == 29) return 'extras';
      if (n == 1 || n == 2) return 'closing';
      return 'other';
    }

    final currentSection = sectionOf(itemId);
    final previousSection = index == 0
        ? null
        : sectionOf(_items[index - 1].id);

    if (currentSection == previousSection) return null;

    switch (currentSection) {
      case 'quran':
        return 'الحماية القرآنية';
      case 'core':
        return categoryId == 'morning'
            ? 'أذكار الصباح'
            : 'أذكار المساء';
      case 'extras':
        return 'أدعية الحماية والاستعاذة';
      case 'closing':
        return 'خاتمة الورد';
      default:
        return null;
    }
  }
}

/// Premium practice card for a single dhikr: counter ring, Quranic text,
/// source line, benefit block, and the count/complete actions.
class _DhikrPracticeCard extends StatelessWidget {
  final DhikrItem item;
  final int count;
  final int itemIndex;
  final int itemTotal;
  final VoidCallback onIncrement;
  final VoidCallback onMarkDone;

  const _DhikrPracticeCard({
    required this.item,
    required this.count,
    required this.itemIndex,
    required this.itemTotal,
    required this.onIncrement,
    required this.onMarkDone,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isCompleted = count >= item.count;
    final percent =
        (item.count > 0 ? count / item.count : 0.0).clamp(0.0, 1.0);
    const successColor = AppColors.success;

    final buttonColor = isCompleted
        ? successColor
        : (isDark ? AppColors.primaryDark : theme.colorScheme.primary);
    final buttonTextColor = isCompleted
        ? successColor
        : (isDark ? AppColors.onSurfaceDark : theme.colorScheme.primary);

    return Semantics(
      label:
          'ذكر ${itemIndex + 1} من $itemTotal، تكرار $count من ${item.count}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: AppRadius.lgAll,
          border: Border.all(
            color: isCompleted
                ? successColor
                : (isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : theme.colorScheme.primary.withValues(alpha: 0.06)),
            width: isCompleted ? 2 : 1,
          ),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: theme.colorScheme.primary.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            children: [
              // Main counter circular
              GestureDetector(
                onTap: onIncrement,
                child: CircularPercentIndicator(
                  radius: 60.0,
                  lineWidth: 5.0,
                  percent: percent,
                  center: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$count / ${item.count}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      AnimatedScale(
                        scale: isCompleted ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutBack,
                        child: const AppIcon(
                          AppIconId.uiCheck,
                          size: AppIconSize.md,
                          color: successColor,
                        ),
                      ),
                    ],
                  ),
                  progressColor: successColor,
                  backgroundColor: isDark
                      ? AppColors.onSurfaceDark.withValues(alpha: 0.1)
                      : AppColors.surfaceLightMuted,
                  animation: true,
                  animateFromLastPercent: true,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                item.arabicText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'UthmanicHafs',
                  fontSize: 22,
                  height: 1.8,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              if (item.textSource != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  item.textSource!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontStyle: FontStyle.italic,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    letterSpacing: 0.2,
                  ),
                ),
              ],
              if (item.benefitSource != null) ...[
                const SizedBox(height: AppSpacing.md - 2),
                DhikrBenefitSection(
                  benefit: item.benefit,
                  benefitSource: item.benefitSource!,
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: isCompleted ? null : onIncrement,
                      icon: Icon(
                        isCompleted
                            ? Icons.done_all_rounded
                            : Icons.touch_app_rounded,
                        color: buttonTextColor,
                      ),
                      label: Text(
                        isCompleted ? 'اكتمل' : 'اضغط للعد',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: buttonTextColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: buttonTextColor,
                        backgroundColor: isDark && !isCompleted
                            ? buttonColor.withValues(alpha: 0.2)
                            : Colors.transparent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm + 4,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.smAll,
                          side: isDark && !isCompleted
                              ? BorderSide(color: buttonColor, width: 1.5)
                              : BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  if (!isCompleted && item.count > 1) ...[
                    const SizedBox(width: AppSpacing.sm),
                    IconButton.filledTonal(
                      onPressed: onMarkDone,
                      icon: const Icon(Icons.check_rounded),
                      tooltip: 'إتمام فوراً',
                      style: IconButton.styleFrom(
                        backgroundColor: theme.colorScheme.secondaryContainer,
                        foregroundColor:
                            theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lightweight visual header used to group related أذكار inside a reading list.
class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 18,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: 1,
              color: color.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }
}
