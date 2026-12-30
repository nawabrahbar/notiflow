import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:google_fonts/google_fonts.dart';

import '../../domain/models/insights.dart';
import '../../platform/android_notification_platform.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/stitch_header.dart';
import '../widgets/metric_card_style.dart';
import '../widgets/animated_metric_count.dart';
import '../widgets/tactile_press.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen>
    with WidgetsBindingObserver {
  Insights? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AndroidNotificationPlatform.addActivityUpdatedListener(_load);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AndroidNotificationPlatform.removeActivityUpdatedListener(_load);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final data = await AndroidNotificationPlatform.fetchInsights();
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } on Exception catch (error) {
      debugPrint('Could not load Insights: $error');
      if (mounted) {
        setState(() => _error = 'Unable to load Insights. Please try again.');
      }
    } on Error catch (error) {
      debugPrint('Could not load Insights: $error');
      if (mounted) {
        setState(() => _error = 'Unable to load Insights. Please try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: const StitchHeader(title: 'Weekly Insights'),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  TactilePress(
                    pressedScale: 0.96,
                    child: TextButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                  ),
                ],
              ),
            )
          : data == null
          ? const Center(child: CircularProgressIndicator())
          : HeaderScrollTransition(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: _report(context, data),
                ),
              ),
            ),
    );
  }

  Widget _report(BuildContext context, Insights data) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = DateTime(today.year, today.month, today.day - 6);
    final previous = DateTime(today.year, today.month, today.day - 13);
    final currentBuckets = data.buckets
        .where((b) => !b.hour.isBefore(start) && !b.hour.isAfter(now))
        .toList();
    final previousBuckets = data.buckets
        .where((b) => !b.hour.isBefore(previous) && b.hour.isBefore(start))
        .toList();
    final allowed = currentBuckets.fold<int>(0, (n, b) => n + b.allowed);
    final silenced = currentBuckets.fold<int>(0, (n, b) => n + b.silenced);
    final prior = previousBuckets.fold<int>(
      0,
      (n, b) => n + b.allowed + b.silenced,
    );
    final difference = allowed + silenced - prior;
    final days = List.generate(
      7,
      (i) => DateTime(start.year, start.month, start.day + i),
    );
    final totals = days.map((d) {
      final next = DateTime(d.year, d.month, d.day + 1);
      final buckets = currentBuckets.where(
        (b) => !b.hour.isBefore(d) && b.hour.isBefore(next),
      );
      return (
        allowed: buckets.fold<int>(0, (n, b) => n + b.allowed),
        silenced: buckets.fold<int>(0, (n, b) => n + b.silenced),
      );
    }).toList();
    final apps = <String, (String?, int)>{};
    final hours = List<int>.filled(24, 0);
    for (final b in currentBuckets) {
      final old = apps[b.packageName];
      final trimmedName = b.appName.trim();
      final validName =
          trimmedName.isNotEmpty && trimmedName != b.packageName
          ? trimmedName
          : old?.$1;
      apps[b.packageName] = (
        validName,
        (old?.$2 ?? 0) + b.allowed + b.silenced,
      );
      hours[b.hour.hour] += b.silenced;
    }
    final ranked = apps.entries
        .map(
          (entry) => MapEntry(
            entry.key,
            (entry.value.$1 ?? 'App name unavailable', entry.value.$2),
          ),
        )
        .toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    final maxDay = totals.fold<int>(
      0,
      (n, day) => math.max(n, day.allowed + day.silenced),
    );
    final busiestHour = hours.indexOf(hours.reduce(math.max));
    final complete = data.covers(previous, now);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final secondary = Theme.of(context).colorScheme.secondary;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final bodyStyle = GoogleFonts.plusJakartaSans(
      fontSize: 13,
      height: 1.5,
      color: muted,
    );
    const weekday = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Today is partial. Counts cover only apps recorded by Notiflow, not individual messages.',
          style: bodyStyle,
        ),
        if (!data.covers(start, now)) ...[
          const SizedBox(height: 8),
          Text(
            'Collection did not cover this entire period. Missing time is not zero activity.',
            style: bodyStyle,
          ),
        ],
        const SizedBox(height: 16),
        _InsightsSummaryKeepAlive(
          key: const ValueKey('insights-summary'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _metricCard(
                  context,
                  'Recorded',
                  allowed + silenced,
                  background: isDark
                      ? AppTheme.darkSurfaceContainerHigh
                      : AppTheme.lightSurfaceContainerHighest,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _metricCard(
                  context,
                  'Silenced',
                  silenced,
                  background: AppTheme.interceptedCardBackground(isDark: isDark),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          !data.enabled
              ? 'Collection is paused.'
              : currentBuckets.isEmpty
              ? 'No recorded activity in this period yet.'
              : 'Recorded includes allowed and silenced notifications. Counts may differ from individual messages.',
          style: bodyStyle,
        ),
        const SizedBox(height: 16),
        _InsightsSectionEntrance(
          key: const ValueKey('insights-daily-entrance'),
          enabled: maxDay > 0,
          builder: (context, progress) => _card(context, 'Daily activity', [
            SizedBox(
              key: const ValueKey('insights-daily-chart'),
              height: 112 + MediaQuery.textScalerOf(context).scale(30),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List.generate(7, (i) {
                  final day = totals[i];
                  final total = day.allowed + day.silenced;
                  final scale = maxDay == 0 ? 0.0 : 100.0 / maxDay;
                  final growth = _staggeredProgress(progress, i, 7);
                  return Expanded(
                    child: Semantics(
                      label:
                          '${weekday[days[i].weekday - 1]}: $total recorded, ${day.silenced} silenced${i == 6 ? ', today partial' : ''}',
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (maxDay > 0)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '$total',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                          SizedBox(
                            height: 100,
                            child: Stack(
                              alignment: Alignment.bottomCenter,
                              children: [
                                if (maxDay == 0)
                                  Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: List.generate(
                                      3,
                                      (_) => Container(
                                        height: 1,
                                        color: muted.withValues(alpha: 0.2),
                                      ),
                                    ),
                                  ),
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Container(
                                      key: ValueKey('insights-day-allowed-$i'),
                                      height: day.allowed * scale * growth,
                                      width: 18,
                                      color: secondary,
                                    ),
                                    Container(
                                      key: ValueKey('insights-day-silenced-$i'),
                                      height: day.silenced * scale * growth,
                                      width: 18,
                                      color: primary,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              i == 6 ? 'Today' : weekday[days[i].weekday - 1],
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.square, color: primary, size: 12),
                    const SizedBox(width: 4),
                    const Text('Silenced'),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.square, color: secondary, size: 12),
                    const SizedBox(width: 4),
                    const Text('Allowed'),
                  ],
                ),
              ],
            ),
          ], icon: Icons.bar_chart_rounded),
        ),
        _InsightsSectionEntrance(
          key: const ValueKey('insights-apps-entrance'),
          enabled: ranked.isNotEmpty,
          builder: (context, progress) => _card(context, 'Busiest apps', [
            if (ranked.isEmpty)
              const Text('No recorded apps in this period.')
            else
              for (final (index, app) in ranked.take(5).indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${app.value.$1} · ${app.value.$2}'),
                      const SizedBox(height: 4),
                      ExcludeSemantics(
                        child: LinearProgressIndicator(
                          key: ValueKey('insights-app-bar-$index'),
                          value:
                              app.value.$2 /
                              ranked.first.value.$2 *
                              _staggeredProgress(
                                progress,
                                index,
                                ranked.take(5).length,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
          ], icon: Icons.apps_rounded),
        ),
        _InsightsSectionEntrance(
          key: const ValueKey('insights-week-comparison'),
          enabled: complete && (allowed + silenced > 0 || prior > 0),
          builder: (context, progress) => _card(context, 'Previous week', [
            if (complete) ...[
              _comparisonRow(
                context,
                'This week',
                allowed + silenced,
                math.max(allowed + silenced, prior),
                primary,
                Curves.easeOut.transform((progress / 0.75).clamp(0, 1)),
              ),
              const SizedBox(height: 14),
              _comparisonRow(
                context,
                'Previous 7 days',
                prior,
                math.max(allowed + silenced, prior),
                secondary,
                Curves.easeOut.transform((progress / 0.75).clamp(0, 1)),
              ),
              const SizedBox(height: 16),
              Opacity(
                key: const ValueKey('insights-week-difference'),
                opacity: ((progress - 0.75) / 0.25).clamp(0, 1),
                alwaysIncludeSemantics: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          difference == 0
                              ? Icons.remove_rounded
                              : difference > 0
                              ? Icons.north_east_rounded
                              : Icons.south_east_rounded,
                          size: 18,
                          color: primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          difference == 0
                              ? 'Same as last week'
                              : '${difference.abs()} ${difference > 0 ? 'more' : 'fewer'} recorded notifications than last week',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else
              const Text(
                'Not enough continuous collection history for a comparison yet.',
              ),
          ], icon: Icons.history_rounded),
        ),
        _card(context, 'Quiet hours', [
          Text(
            silenced == 0
                ? 'No silenced notifications recorded in this period.'
                : 'Most silenced around ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay(hour: busiestHour, minute: 0))} (${hours[busiestHour]} recorded).',
          ),
        ], icon: Icons.bedtime_rounded),
      ],
    );
  }

  Widget _comparisonRow(
    BuildContext context,
    String label,
    int count,
    int maximum,
    Color color,
    double progress,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 8),
            Text(
              '$count',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: maximum == 0 ? 0 : count / maximum * progress,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            backgroundColor: colors.surfaceContainerHighest,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _metricCard(
    BuildContext context,
    String label,
    int count, {
    required Color background,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark
        ? const Color(0xFF9AA79B)
        : AppTheme.lightOnSurfaceVariant;
    return Container(
      key: ValueKey('insights-metric-${label.toLowerCase()}'),
      padding: const EdgeInsets.all(16),
      decoration: metricCardDecoration(
        background: background,
        isDark: isDark,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: metricCardLabelStyle(isDark: isDark, color: muted),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedMetricCount(
              count: count,
              style: GoogleFonts.newsreader(
                fontSize: 26,
                height: 34 / 26,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(
    BuildContext context,
    String title,
    List<Widget> children, {
    IconData? icon,
  }) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Theme.of(context).brightness == Brightness.dark
          ? AppTheme.darkSurfaceContainerLow
          : AppTheme.lightSurfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: Theme.of(context).colorScheme.outlineVariant.withValues(
          alpha: Theme.of(context).brightness == Brightness.dark ? 0.3 : 0.35,
        ),
      ),
    ),
    child: DefaultTextStyle(
      style: GoogleFonts.plusJakartaSans(
        fontSize: 13,
        height: 1.5,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  title.toUpperCase(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
}

double _staggeredProgress(double progress, int index, int count) {
  final delay = count <= 1 ? 0.0 : 0.4 * index / (count - 1);
  return Curves.easeOut.transform(((progress - delay) / 0.6).clamp(0, 1));
}

class _InsightsSummaryKeepAlive extends StatefulWidget {
  const _InsightsSummaryKeepAlive({super.key, required this.child});

  final Widget child;

  @override
  State<_InsightsSummaryKeepAlive> createState() =>
      _InsightsSummaryKeepAliveState();
}

class _InsightsSummaryKeepAliveState extends State<_InsightsSummaryKeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _InsightsSectionEntrance extends StatefulWidget {
  const _InsightsSectionEntrance({
    super.key,
    required this.enabled,
    required this.builder,
  });

  final bool enabled;
  final Widget Function(BuildContext context, double progress) builder;

  @override
  State<_InsightsSectionEntrance> createState() =>
      _InsightsSectionEntranceState();
}

class _InsightsSectionEntranceState extends State<_InsightsSectionEntrance>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  ScrollPosition? _position;
  bool _started = false;
  bool _reducedMotion = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (_position != position) {
      _position?.removeListener(_scheduleVisibilityCheck);
      _position = position;
      _position?.addListener(_scheduleVisibilityCheck);
    }
    _reducedMotion = PresentationMotion.reduce(context);
    if (_reducedMotion) {
      _animation.value = 1;
      _started = true;
    } else {
      _scheduleVisibilityCheck();
    }
  }

  @override
  void didUpdateWidget(covariant _InsightsSectionEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.enabled && widget.enabled) {
      _started = false;
      _scheduleVisibilityCheck();
    } else if (oldWidget.enabled && !widget.enabled) {
      _animation.value = 1;
    }
  }

  void _scheduleVisibilityCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkVisibility();
    });
  }

  void _checkVisibility() {
    final position = _position;
    final box = context.findRenderObject();
    if (!widget.enabled ||
        _reducedMotion ||
        position == null ||
        !position.hasViewportDimension ||
        box is! RenderBox ||
        !box.hasSize ||
        !box.attached) {
      return;
    }
    final viewport = RenderAbstractViewport.of(box);
    final top = viewport.getOffsetToReveal(box, 0).offset;
    final visible =
        top < position.pixels + position.viewportDimension &&
        top + box.size.height > position.pixels;
    if (visible && !_started) {
      _started = true;
      _animation.forward(from: 0);
    } else if (!visible && _animation.isAnimating) {
      _animation.value = 1;
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_scheduleVisibilityCheck);
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) => widget.builder(
        context,
        !widget.enabled || _reducedMotion ? 1 : _animation.value,
      ),
    );
  }
}
