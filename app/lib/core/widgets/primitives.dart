import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Top space kept clear on macOS: the window uses fullSizeContentView, so the traffic lights draw over
/// the first ~28pt of content.
const kTitleBarInset = 44.0;

/// Left space kept clear for the traffic lights, so a full-width header can sit on the title bar's own row
/// instead of below it.
const kTrafficLightsInset = 80.0;

class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.color, this.mono = false, this.dot = true, this.tooltip});

  final String label;
  final Color color;
  final bool mono;
  final bool dot;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final tooltip = this.tooltip;
    return tooltip == null ? _pill() : Tooltip(message: tooltip, child: _pill());
  }

  Widget _pill() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: TextSize.caption,
                fontWeight: FontWeight.w500,
                fontFamily: mono ? monoFamily : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// ADR statuses stay in English in the files (`accepted`…); the screen speaks Portuguese.
String adrStatusLabel(String status) => switch (status) {
  'accepted' => 'aceito',
  'proposed' => 'proposto',
  'superseded' => 'substituído',
  'deprecated' => 'obsoleto',
  'rejected' => 'rejeitado',
  _ => status,
};

Color adrStatusColor(AppColors c, String status) => switch (status) {
  'accepted' => c.pass,
  'proposed' => c.accent,
  _ => c.idle,
};

class TierChip extends StatelessWidget {
  const TierChip(this.tier, {super.key});

  final Tier tier;

  @override
  Widget build(BuildContext context) => Pill(label: tier.name, color: context.colors.tier(tier), mono: true);
}

class VerdictBadge extends StatelessWidget {
  const VerdictBadge(this.verdict, {super.key});

  final Verdict verdict;

  static String label(Verdict v) => switch (v) {
    Verdict.pass => 'passou',
    Verdict.fail => 'reprovou',
    Verdict.running => 'rodando',
    Verdict.blocked => 'bloqueado',
    Verdict.inconclusive => 'inconclusivo',
    Verdict.pending => 'pendente',
  };

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: motionDuration(context),
    switchInCurve: kMotionCurve,
    // Pinned left: a badge that changes width must not slide across its cell.
    layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
    child: Pill(key: ValueKey(verdict), label: label(verdict), color: context.colors.verdict(verdict)),
  );
}

class ComplexityTag extends StatelessWidget {
  const ComplexityTag(this.complexity, {super.key, this.risk = false});

  final Complexity complexity;
  final bool risk;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: c.borderStrong),
          ),
          child: Text(
            complexity.name.toUpperCase(),
            style: TextStyle(
              fontSize: TextSize.caption,
              fontFamily: monoFamily,
              color: c.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (risk) ...[
          const SizedBox(width: 4),
          Tooltip(
            message: 'risco alto: tier0 subiu um degrau',
            child: Icon(Icons.bolt, size: 14, color: c.warn),
          ),
        ],
      ],
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({super.key, this.title, this.trailing, required this.child, this.padding = const EdgeInsets.all(16)});

  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null)
            Container(
              height: 48,
              padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: Row(
                children: [
                  Expanded(child: Text(title!, style: Theme.of(context).textTheme.titleMedium)),
                  ?trailing,
                ],
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

class Mono extends StatelessWidget {
  const Mono(this.text, {super.key, this.color, this.size = TextSize.label});

  final String text;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontFamily: monoFamily, fontSize: size, color: color ?? context.colors.textSecondary),
  );
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.size = TextSize.label, this.align});

  final String text;
  final double size;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: align,
    style: TextStyle(fontSize: size, color: context.colors.textMuted),
  );
}

/// Motion for state changes (a disclosure opening, a status changing): short enough to never hold up the keyboard.
const kMotionFast = Duration(milliseconds: 150);
const kMotionCurve = Curves.easeOutCubic;

/// [kMotionFast], or none when the system asks for reduced motion.
Duration motionDuration(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : kMotionFast;

/// The disclosure arrow: points right closed and turns down open.
class DisclosureChevron extends StatelessWidget {
  const DisclosureChevron({super.key, required this.open, this.size = 16, this.color});

  final bool open;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? 0.25 : 0,
    duration: motionDuration(context),
    curve: kMotionCurve,
    child: Icon(Icons.chevron_right, size: size, color: color ?? context.colors.textMuted),
  );
}

/// A row that opens and closes what comes under it; the whole row is the 44 px tap target.
class DisclosureToggle extends StatelessWidget {
  const DisclosureToggle({super.key, required this.open, required this.onTap, required this.children});

  final bool open;
  final VoidCallback onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(6),
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          DisclosureChevron(open: open),
          const SizedBox(width: 6),
          ...children,
        ],
      ),
    ),
  );
}

/// `1 projeto`, `3 projetos`: [plural] defaults to [singular] + `s`.
String countLabel(int n, String singular, [String? plural]) => '$n ${n == 1 ? singular : plural ?? '${singular}s'}';

String formatTokens(int? n) => switch (n) {
  null => '—',
  >= 1000 => '${(n / 1000).toStringAsFixed(1)}k',
  _ => '$n',
};

/// Inline error under a toolbar; [onRetry] `null` disables "Tentar de novo".
class ErrorRetryRow extends StatelessWidget {
  const ErrorRetryRow(this.message, {super.key, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 14, color: c.fail),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              message,
              style: TextStyle(fontSize: TextSize.label, color: c.fail),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onRetry,
            child: const Text('Tentar de novo', style: TextStyle(fontSize: TextSize.label)),
          ),
        ],
      ),
    );
  }
}

/// Header of a fixed-width table; a `null` width is the flexible column and an empty label a spacer.
class TableHeaderRow extends StatelessWidget {
  const TableHeaderRow(this.columns, {super.key});

  final List<(String, double?)> columns;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget cell(String label, double? width) {
      final text = Text(
        label,
        style: TextStyle(fontSize: TextSize.caption, fontWeight: FontWeight.w600, color: c.textMuted),
      );
      return width == null ? Expanded(child: text) : SizedBox(width: width, child: text);
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(children: [for (final (label, width) in columns) cell(label, width)]),
    );
  }
}

/// A page with nothing to show, or that could not be read: what happened and, when there is one, the next step.
class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key, this.hint, this.error = false});

  final String message;
  final String? hint;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hint = this.hint;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(error ? Icons.error_outline : Icons.inbox_outlined, size: 20, color: error ? c.fail : c.textMuted),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: TextSize.body, fontWeight: FontWeight.w500, color: c.textSecondary),
            ),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(
                hint,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: TextSize.label, color: c.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
