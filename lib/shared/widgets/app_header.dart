import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/debug/log.dart';
import '../../core/design_tokens/app_colors.dart';
import '../../core/design_tokens/app_sizes.dart';
import '../../core/design_tokens/app_typography.dart';

/// Single source of truth for the top header, ported from Samay's `VHeaderBar`
/// pattern: one transparent bar, one row, one optical alignment.
abstract final class AppHeaderMetrics {
  /// Horizontal inset shared by the header row and every hero title.
  static const EdgeInsets titleInset = EdgeInsets.symmetric(
    horizontal: AppSpacing.screenHorizontal,
  );

  /// Gap above and below the bar.
  static const double headerOuterPad = AppSpacing.sm;

  /// Height of the title band, and the diameter of a glass circle.
  static const double titleRowHeight = 48;

  static const double pillDiameter = titleRowHeight;

  static const double pillGap = AppSpacing.sm;

  static const double fallbackHeroTopPad = AppSpacing.md;

  /// When the OS reserves a top inset (notch, Dynamic Island, status bar) the
  /// inset itself is the spacing. Only when it reserves none does the app add
  /// its own gap.
  static double heroTopPad(double statusTop) =>
      statusTop > 0 ? 0 : fallbackHeroTopPad;

  /// Total vertical space the floating header occupies from the very top of the
  /// screen (status inset included). A scroll view that lets its content pass
  /// behind the transparent header must start its own top padding here so the
  /// first item is never hidden at rest.
  static double heightOf(BuildContext context) {
    final statusTop = MediaQuery.paddingOf(context).top;
    return statusTop +
        headerOuterPad * 2 +
        heroTopPad(statusTop) +
        titleRowHeight;
  }
}

/// A stadium capsule that blurs whatever is behind it, the iOS "liquid glass"
/// toolbar element.
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.blur = 20,
    this.padding = EdgeInsets.zero,
    this.reveal = 1,
  });

  final Widget child;
  final double blur;
  final EdgeInsetsGeometry padding;

  /// 0 hides the bubble; 1 is full glass. Ramps blur and tint together.
  final double reveal;

  static const double _radius = 999;
  static const double _fillOpacity = 0.10;
  static const double _sheenOpacity = 0.15;

  @override
  Widget build(BuildContext context) {
    final r = reveal.clamp(0.0, 1.0);
    Widget glass = ClipRRect(
      borderRadius: BorderRadius.circular(_radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur * r, sigmaY: blur * r),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.stageInkAlt.withValues(alpha: _fillOpacity * r),
            borderRadius: BorderRadius.circular(_radius),
            border: Border.all(
              color: AppColors.parchment.withValues(alpha: _sheenOpacity * r),
            ),
          ),
        ),
      ),
    );
    final Widget? bubble = r <= 0.001 ? null : Positioned.fill(child: glass);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ?bubble,
        Padding(padding: padding, child: child),
      ],
    );
  }
}

/// A square icon action in its own glass circle.
class AppHeaderIconButton extends StatelessWidget {
  const AppHeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return GlassPill(
      child: SizedBox.square(
        dimension: AppHeaderMetrics.pillDiameter,
        child: IconButton(
          tooltip: tooltip,
          onPressed: tlog('header.$tooltip', onPressed),
          icon: Icon(icon, size: 22),
          color: AppColors.parchment,
        ),
      ),
    );
  }
}

/// The one header every screen uses: an optional back arrow, a title, trailing
/// actions, and the screen body underneath.
///
/// The bar paints nothing of its own; the back arrow, title and actions each
/// float in their own [GlassPill] over whatever the screen paints behind them.
class AppHeaderBar extends StatelessWidget {
  const AppHeaderBar({
    super.key,
    this.title,
    this.subtitle,
    this.titleWidget,
    this.actions = const <Widget>[],
    this.showBack = false,
    this.onBack,
    this.maxLines = 1,
    this.child,
    this.floating = false,
  });

  final String? title;

  /// A small second line under [title] (e.g. the current act/scene). Rendered
  /// inside the same fixed-height title row, so the bar height never changes.
  final String? subtitle;
  final Widget? titleWidget;
  final List<Widget> actions;
  final bool showBack;
  final VoidCallback? onBack;
  final int maxLines;
  final Widget? child;

  /// When true the [child] fills the whole screen and scrolls *behind* this
  /// transparent header (which floats on top over a soft top scrim), the way
  /// Samay's header works. The child's scroll view must add
  /// [AppHeaderMetrics.heightOf] to its top padding so nothing is hidden at
  /// rest. When false the child sits below the bar in a plain column.
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final statusTop = MediaQuery.paddingOf(context).top;
    final topGap = AppHeaderMetrics.heroTopPad(statusTop);
    final hasTitle = title != null || titleWidget != null;

    final titleStyle = AppTypography.displaySmall.copyWith(
      fontSize: 20,
      color: AppColors.parchment,
    );

    final sub = subtitle;
    final Widget? titleInner =
        titleWidget ??
        (title != null
            ? (sub == null || sub.isEmpty
                  ? Text(
                      title!,
                      maxLines: maxLines,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title!,
                          maxLines: maxLines,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle.copyWith(
                            fontSize: 12,
                            letterSpacing: 0.6,
                            fontWeight: FontWeight.w500,
                            color: AppColors.parchment.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ))
            : null);

    final row = Row(
      children: [
        if (showBack)
          GlassPill(
            child: SizedBox.square(
              dimension: AppHeaderMetrics.pillDiameter,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: tlog(
                  'header.back',
                  onBack ?? () => Navigator.of(context).maybePop(),
                ),
                icon: Icon(switch (Theme.of(context).platform) {
                  TargetPlatform.iOS ||
                  TargetPlatform.macOS => Icons.arrow_back_ios_new_rounded,
                  _ => Icons.arrow_back,
                }, size: 20),
                color: AppColors.parchment,
              ),
            ),
          ),
        if (showBack && hasTitle)
          const SizedBox(width: AppHeaderMetrics.pillGap),
        if (titleInner != null)
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: GlassPill(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: SizedBox(
                  height: AppHeaderMetrics.pillDiameter,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1,
                    child: titleInner,
                  ),
                ),
              ),
            ),
          )
        else if (actions.isNotEmpty)
          const Spacer(),
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0 || hasTitle || showBack)
            const SizedBox(width: AppHeaderMetrics.pillGap),
          actions[i],
        ],
      ],
    );

    final bar = Padding(
      padding: const EdgeInsets.symmetric(
        vertical: AppHeaderMetrics.headerOuterPad,
      ),
      child: Column(
        children: [
          SizedBox(height: topGap),
          Padding(
            padding: AppHeaderMetrics.titleInset,
            child: SizedBox(
              height: AppHeaderMetrics.titleRowHeight,
              child: row,
            ),
          ),
        ],
      ),
    );

    if (!floating) {
      return SafeArea(
        bottom: false,
        child: Column(
          children: [
            bar,
            Expanded(child: child ?? const SizedBox.shrink()),
          ],
        ),
      );
    }

    // Floating: the body fills the screen, the transparent header overlays it.
    // A top scrim keeps the bare title and icons legible over passing content,
    // fading out before the content band so it reads as transparency, not a bar.
    final headerHeight = AppHeaderMetrics.heightOf(context);
    return Stack(
      children: [
        Positioned.fill(child: child ?? const SizedBox.shrink()),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: SizedBox(
              height: headerHeight + 16,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppColors.stageInk.withValues(alpha: 0.55),
                      AppColors.stageInk.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(bottom: false, child: bar),
        ),
      ],
    );
  }
}
