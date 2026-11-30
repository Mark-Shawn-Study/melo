import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../../shared/widgets/segmented_tabs.dart';
import 'data/listening_stats/listening_stats_models.dart';
import 'listening_stats_controller.dart';
import 'widgets/listening_charts.dart';

/// 听歌数据详情页：按日 / 周 / 月查看本地真实收听记录。
class ListeningStatsPage extends ConsumerStatefulWidget {
  const ListeningStatsPage({super.key});

  @override
  ConsumerState<ListeningStatsPage> createState() => _ListeningStatsPageState();
}

enum _StatsPeriod { day, week, month }

extension on _StatsPeriod {
  String get label => switch (this) {
    _StatsPeriod.day => '日',
    _StatsPeriod.week => '周',
    _StatsPeriod.month => '月',
  };
}

const int _monthsPerPage = 6;

class _ListeningStatsPageState extends ConsumerState<ListeningStatsPage> {
  _StatsPeriod _period = _StatsPeriod.day;
  late int _selectedMonth;
  late int _monthPage;

  @override
  void initState() {
    super.initState();
    final currentMonth = DateTime.now().month - 1;
    _selectedMonth = currentMonth;
    _monthPage = currentMonth ~/ _monthsPerPage;
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;
    final async = ref.watch(listeningStatsProvider);
    final stats = async.value;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '听歌数据',
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
              child: SegmentedTabs(
                labels: [
                  for (final period in _StatsPeriod.values) period.label,
                ],
                selectedIndex: _period.index,
                onSelected: (index) =>
                    setState(() => _period = _StatsPeriod.values[index]),
              ),
            ),
            Expanded(
              child: stats == null
                  ? _StatsStatus(
                      loading: async.isLoading,
                      onRetry: () => ref.invalidate(listeningStatsProvider),
                    )
                  : SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(14, 4, 14, bottomPadding),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 240),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        layoutBuilder: (currentChild, previousChildren) =>
                            Stack(
                              alignment: Alignment.topCenter,
                              children: [...previousChildren, ?currentChild],
                            ),
                        child: KeyedSubtree(
                          key: ValueKey(_period),
                          child: switch (_period) {
                            _StatsPeriod.day => _DayStatsView(stats: stats),
                            _StatsPeriod.week => _WeekStatsView(stats: stats),
                            _StatsPeriod.month => _MonthStatsView(
                              stats: stats,
                              page: _monthPage,
                              selectedMonth: _selectedMonth,
                              onSelectedMonth: (month) =>
                                  setState(() => _selectedMonth = month),
                              onPageChanged: (page) => setState(() {
                                _monthPage = page;
                                _selectedMonth = page * _monthsPerPage;
                              }),
                            ),
                          },
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 首次聚合中或聚合失败时的页面主体。
class _StatsStatus extends StatelessWidget {
  const _StatsStatus({required this.loading, required this.onRetry});

  final bool loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: scheme.primary,
                ),
              )
            else
              Icon(
                Icons.cloud_off_rounded,
                size: 48,
                color: scheme.onSurfaceVariant,
              ),
            const SizedBox(height: 16),
            Text(
              loading ? '正在统计收听记录…' : '收听数据加载失败',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (!loading) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重试'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(28),
      ),
      child: child,
    );
  }
}

class _StatReadout extends StatelessWidget {
  const _StatReadout({
    required this.label,
    required this.value,
    required this.unit,
    this.detail,
    this.reserveDetail = false,
    this.trailing,
  });

  final String label;
  final String value;
  final String unit;
  final String? detail;

  /// 为可能为空的说明文字预留一行，避免切换月份时下方图表上下跳动。
  final bool reserveDetail;

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: value,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                      ),
                    ),
                    TextSpan(
                      text: ' $unit',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (detail != null || reserveDetail) ...[
                const SizedBox(height: 6),
                Text(
                  detail ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    );
  }
}

class _ChartHeader extends StatelessWidget {
  const _ChartHeader({required this.title, required this.trailing});

  final String title;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        Text(
          trailing,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _DayStatsView extends StatelessWidget {
  const _DayStatsView({required this.stats});

  final ListeningStatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final peak = stats.peakTimeBucket;

    return _StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatReadout(
            label: '今日听歌时长',
            value: '${stats.todayMinutes}',
            unit: '分钟',
            detail: peak == null
                ? (stats.todayPlays == 0 ? '今天还没有听歌记录' : '今天还没有足够的收听时长')
                : '最活跃时段 ${peak.startHour}–${peak.startHour + 3} 时',
            trailing: Text(
              '${stats.generatedAt.month}月${stats.generatedAt.day}日',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _ChartHeader(title: '24 小时活跃分布', trailing: '单位：分钟'),
          const SizedBox(height: 8),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 216),
              child: ListeningClockChart(hourlyMinutes: stats.hourlyMinutes),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekStatsView extends StatelessWidget {
  const _WeekStatsView({required this.stats});

  final ListeningStatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return _StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatReadout(
            label: '周日均时长',
            value: '${stats.weekAverageMinutes}',
            unit: '分钟',
            detail: stats.weekTotalMinutes == 0 ? '本周还没有听歌记录' : null,
            trailing: Text(
              '本周',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 36),
          const _ChartHeader(title: '每日收听时长', trailing: '单位：分钟'),
          const SizedBox(height: 18),
          WeeklyBarChart(
            days: stats.week,
            todayIndex: stats.generatedAt.weekday - 1,
          ),
        ],
      ),
    );
  }
}

class _MonthStatsView extends StatelessWidget {
  const _MonthStatsView({
    required this.stats,
    required this.page,
    required this.selectedMonth,
    required this.onSelectedMonth,
    required this.onPageChanged,
  });

  final ListeningStatsSnapshot stats;
  final int page;
  final int selectedMonth;
  final ValueChanged<int> onSelectedMonth;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final startMonth = page * _monthsPerPage;
    final counts = stats.monthlySongCounts.sublist(
      startMonth,
      startMonth + _monthsPerPage,
    );
    final selectedIndex = (selectedMonth - startMonth).clamp(
      0,
      _monthsPerPage - 1,
    );
    final month = selectedMonth + 1;
    final count = stats.monthlySongCounts[selectedMonth];

    return _StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatReadout(
            label: '$month 月听歌曲数',
            value: '$count',
            unit: '首',
            detail: count == 0 ? '这个月还没有听歌记录' : null,
            reserveDetail: true,
            trailing: Text(
              '${stats.generatedAt.year} 年',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 24),
          MonthlyListeningChart(
            songCounts: counts,
            firstMonth: startMonth + 1,
            selectedIndex: selectedIndex,
            onSelected: (index) => onSelectedMonth(startMonth + index),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _MonthPager(page: page, onChanged: onPageChanged),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '拖动或点击查看各月',
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MonthPager extends StatelessWidget {
  const _MonthPager({required this.page, required this.onChanged});

  final int page;
  final ValueChanged<int> onChanged;

  static const int _pageCount = 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final start = page * _monthsPerPage + 1;
    final end = start + _monthsPerPage - 1;

    return Material(
      color: scheme.surfaceContainerHigh,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 30,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PagerButton(
              icon: Icons.chevron_left_rounded,
              tooltip: '上一页',
              onPressed: page > 0 ? () => onChanged(page - 1) : null,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                '$start–$end 月',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _PagerButton(
              icon: Icons.chevron_right_rounded,
              tooltip: '下一页',
              onPressed: page < _pageCount - 1
                  ? () => onChanged(page + 1)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _PagerButton extends StatelessWidget {
  const _PagerButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 18),
      color: scheme.onSurfaceVariant,
      disabledColor: scheme.onSurfaceVariant.withValues(alpha: 0.3),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
    );
  }
}
