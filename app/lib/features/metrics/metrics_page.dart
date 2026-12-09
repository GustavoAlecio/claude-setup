import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../app/projects_cubit.dart';
import '../../app/sessions_cubit.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/primitives.dart';
import '../../core/widgets/refresh_loop.dart';
import '../../data/inventory_models.dart';
import '../../data/inventory_repository.dart';
import '../../data/metrics_models.dart';
import '../../data/metrics_parser.dart';
import '../../data/metrics_repository.dart';
import '../../data/models.dart';
import '../../data/session_reducer.dart';
import '../flow/cycle_report_dialog.dart';
import '../reference/reference_nav.dart';
import '../../core/theme/app_theme.dart';

class MetricsPage extends StatefulWidget {
  /// Built with `ValueKey(projectName)`: a project switch disposes this state, so a late answer for the
  /// previous project lands on an unmounted state and is dropped.
  const MetricsPage({super.key, required this.projectName});

  final String projectName;

  @override
  State<MetricsPage> createState() => _MetricsPageState();
}

class _MetricsPageState extends State<MetricsPage> with RefreshLoop<MetricsPage> {
  ProjectMetrics? _metrics;
  Routing? _routing;
  bool _started = false;
  final _expanded = <String>{};
  bool _showCycles = false;
  bool _showTokens = false;

  @override
  String get logName => 'MetricsPage';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    refresh();
  }

  @override
  Future<void> sync() async {
    final metricsRepository = MetricsScope.of(context);
    final inventoryRepository = InventoryScope.of(context);
    final project = context.projectNamed(widget.projectName);
    final metrics = await metricsRepository.loadProject(project);
    final inventory = await inventoryRepository.loadProject(project);
    if (!mounted) return;
    setState(() {
      _metrics = metrics;
      _routing = inventory.routing;
    });
  }

  void _toggle(String dir) => setState(() {
    if (!_expanded.remove(dir)) _expanded.add(dir);
  });

  @override
  Widget build(BuildContext context) {
    return BlocListener<ProjectsCubit, AsyncSnapshot<List<Project>>>(
      listenWhen: (_, s) => s.hasData,
      listener: (_, _) => refresh(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReferenceNav(project: widget.projectName, selected: 'metrics'),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _toolbar(context),
                Expanded(child: _body(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Row(
        children: [
          const Spacer(),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: c.textSecondary),
            onPressed: refresh,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Recarregar', style: TextStyle(fontSize: TextSize.label)),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final metrics = _metrics;
    if (metrics == null) {
      return refreshFailed
          ? const EmptyState('Não foi possível ler as métricas', error: true)
          : const SizedBox.shrink();
    }
    final cycles = metrics.cycles;
    final c = context.colors;
    final routing = _routing ?? const Routing();
    final insight = metricsInsight(routing);
    Widget toggleLabel(String label) => Flexible(
      child: Text(
        label,
        style: TextStyle(fontSize: TextSize.body, color: c.textSecondary),
      ),
    );
    return CustomScrollView(
      slivers: [
        if (refreshFailed)
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            sliver: SliverToBoxAdapter(child: Muted('não foi possível atualizar; mostrando a leitura anterior')),
          ),
        _column(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          children: [
            if (insight != null) ...[
              _Insight(title: insight.title, detail: insight.detail),
              const SizedBox(height: 24),
            ],
            _Numbers(
              metrics: metrics,
              sessionsCost: projectSessionsCost(
                context.watch<SessionsCubit>().state.data ?? const [],
                widget.projectName,
              ),
            ),
            const SizedBox(height: 28),
            _Bands(routing: routing, insightBand: insight?.band),
            const SizedBox(height: 16),
            DisclosureToggle(
              key: const ValueKey('metrics-show-cycles'),
              open: _showCycles,
              onTap: () => setState(() => _showCycles = !_showCycles),
              children: [toggleLabel('Ver ciclo por ciclo')],
            ),
          ],
        ),
        if (_showCycles)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Ciclos', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  if (cycles.isEmpty)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Muted('nenhum ciclo registrado'))
                  else
                    LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: max(constraints.maxWidth, _cycleTableMinWidth),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const TableHeaderRow(_cycleColumns),
                              for (final cycle in cycles)
                                _CycleRow(
                                  key: ValueKey('metrics-cycle-${cycle.dir}'),
                                  cycle: cycle,
                                  expanded: _expanded.contains(cycle.dir),
                                  onToggle: () => _toggle(cycle.dir),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        _column(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
          children: [
            DisclosureToggle(
              key: const ValueKey('metrics-show-tokens'),
              open: _showTokens,
              onTap: () => setState(() => _showTokens = !_showTokens),
              children: [toggleLabel('Ver gasto por papel do agente')],
            ),
            if (_showTokens) ...[const SizedBox(height: 8), _TokenCards(metrics: metrics)],
          ],
        ),
      ],
    );
  }

  Widget _column({required EdgeInsets padding, required List<Widget> children}) => SliverPadding(
    padding: padding,
    sliver: SliverToBoxAdapter(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _columnWidth),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    ),
  );
}

const _columnWidth = 720.0;

/// The fixed columns add up to 704 px; below this the table scrolls sideways instead of cutting them.
const _cycleTableMinWidth = 760.0;

const _cycleColumns = <(String, double?)>[
  ('', 20),
  ('Feature', null),
  ('Data', 90),
  ('Tasks', 56),
  ('Tentativas', 80),
  ('Escaladas', 76),
  ('Verify', 56),
  ('Rounds', 56),
  ('Tokens', 64),
  ('Status', 110),
  ('', 96),
];

class _Insight extends StatelessWidget {
  const _Insight({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      key: const ValueKey('metrics-insight'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontSize: TextSize.title, fontWeight: FontWeight.w600, color: c.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: TextStyle(fontSize: TextSize.body, height: 1.45, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers({required this.metrics, required this.sessionsCost});

  final ProjectMetrics metrics;

  /// What the engine's sessions of this project cost so far (the trace carries tokens, not dollars).
  final double sessionsCost;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final percent = metrics.passTier0Percent;
    Widget number(String id, String value, String label) => Expanded(
      child: Column(
        key: ValueKey('metrics-card-$id'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: TextSize.display, fontWeight: FontWeight.w600, color: c.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(fontSize: TextSize.label, height: 1.35, color: c.textSecondary),
          ),
        ],
      ),
    );
    const gap = SizedBox(width: 16);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        number(
          'completed',
          '${metrics.completedCycles}',
          metrics.completedCycles == 1 ? 'ciclo concluído' : 'ciclos concluídos',
        ),
        gap,
        number('pass-tier0', percent == null ? '—' : '${percent.round()}%', 'das tasks passaram sem trocar de modelo'),
        gap,
        number(
          'escalations',
          '${metrics.escalations}',
          metrics.escalations == 1 ? 'task escalou de modelo' : 'tasks escalaram de modelo',
        ),
        gap,
        number('cost', '\$${sessionsCost.toStringAsFixed(2)}', 'gastos nas conversas'),
      ],
    );
  }
}

class _TokenCards extends StatelessWidget {
  const _TokenCards({required this.metrics});

  final ProjectMetrics metrics;

  @override
  Widget build(BuildContext context) {
    String tokens(String role) => metrics.hasTokens ? formatTokens(metrics.tokensByRole[role] ?? 0) : '—';
    final otherTokens = metrics.tokensByRole['outros'] ?? 0;
    final cards = [
      _StatCard(id: 'tokens-dev', label: 'Implementação', value: tokens('dev')),
      _StatCard(id: 'tokens-g0', label: 'Checagens', value: tokens('g0')),
      _StatCard(id: 'tokens-g1', label: 'Revisão de código', value: tokens('g1')),
      _StatCard(id: 'tokens-g2', label: 'QA', value: tokens('g2')),
      if (metrics.hasTokens && otherTokens > 0)
        _StatCard(id: 'tokens-outros', label: 'Outros', value: formatTokens(otherTokens)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Muted('Tokens por papel', size: TextSize.caption),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final (i, card) in cards.indexed) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: card)],
          ],
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.id, required this.label, required this.value});

  final String id;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      key: ValueKey('metrics-card-$id'),
      height: 92,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: TextSize.caption, color: c.textMuted),
          ),
          const Spacer(),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: TextSize.heading, fontWeight: FontWeight.w600, color: c.textPrimary),
          ),
        ],
      ),
    );
  }
}

class _CycleRow extends StatelessWidget {
  const _CycleRow({super.key, required this.cycle, required this.expanded, required this.onToggle});

  final CycleMetrics cycle;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final traced = cycle.hasTrace;
    String dash(Object v) => traced ? '$v' : '—';
    Widget cell(Widget child, double width) => SizedBox(width: width, child: child);
    Widget text(String s) => Text(
      s,
      style: TextStyle(fontSize: TextSize.label, color: c.textSecondary),
    );
    final notes = [
      if (!traced) 'sem trace',
      if (cycle.ignoredLines > 0) countLabel(cycle.ignoredLines, 'linha ignorada', 'linhas ignoradas'),
      if (cycle.runsWithoutTrace > 0) '${countLabel(cycle.runsWithoutTrace, 'run')} sem trace',
      ...cycle.warnings,
    ];
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  cell(Icon(expanded ? Icons.expand_more : Icons.chevron_right, size: 16, color: c.textMuted), 20),
                  Expanded(
                    child: Text(
                      cycle.feature,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: TextSize.body, fontWeight: FontWeight.w500, color: c.textPrimary),
                    ),
                  ),
                  cell(text(cycle.date ?? '—'), 90),
                  cell(text(cycle.tasksLabel ?? '—'), 56),
                  cell(text(dash(cycle.attempts)), 80),
                  cell(text(dash(cycle.escalations)), 76),
                  cell(text(dash(cycle.verifyRuns)), 56),
                  cell(text(dash(cycle.rounds)), 56),
                  cell(text(cycle.hasTokens ? formatTokens(cycle.tokensTotal) : '—'), 64),
                  cell(
                    Text(
                      cycle.status == 'completed' ? 'concluído' : cycle.status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: TextSize.label,
                        color: cycle.status == 'completed' ? c.pass : c.textSecondary,
                      ),
                    ),
                    110,
                  ),
                  cell(
                    cycle.report == null
                        ? const SizedBox.shrink()
                        : TextButton(
                            key: ValueKey('metrics-report-${cycle.dir}'),
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                            onPressed: () => showCycleReport(context, cycle),
                            child: const Text('ver relatório', style: TextStyle(fontSize: TextSize.label)),
                          ),
                    96,
                  ),
                ],
              ),
            ),
          ),
          if (notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 20, bottom: 6),
              child: Muted(notes.join(' · '), size: TextSize.caption),
            ),
          if (expanded) _TaskRows(cycle: cycle),
        ],
      ),
    );
  }
}

class _TaskRows extends StatelessWidget {
  const _TaskRows({required this.cycle});

  final CycleMetrics cycle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (cycle.tasks.isEmpty) {
      return const Padding(padding: EdgeInsets.fromLTRB(20, 0, 0, 10), child: Muted('sem tasks no trace'));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 0, 10),
      child: Column(
        children: [
          for (final t in cycle.tasks)
            Padding(
              key: ValueKey('metrics-task-${cycle.dir}-${t.key}'),
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 200,
                    child: Mono(t.key, color: c.textPrimary, size: TextSize.label),
                  ),
                  _TierPill(t.tier0),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.arrow_forward, size: 12, color: c.textMuted),
                  ),
                  _TierPill(t.tierFinal),
                  const SizedBox(width: 16),
                  Muted(countLabel(t.attempts, 'tentativa')),
                  const SizedBox(width: 16),
                  Muted('${formatTokens(t.tokens)} tokens'),
                  if (t.blocked) ...[const SizedBox(width: 16), Pill(label: 'bloqueada', color: c.fail, dot: false)],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TierPill extends StatelessWidget {
  const _TierPill(this.tier);

  final String? tier;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final known = Tier.values.where((t) => t.name == tier).firstOrNull;
    return Pill(label: tier ?? '—', color: known == null ? c.idle : c.tier(known), mono: true, dot: false);
  }
}

class _Bands extends StatelessWidget {
  const _Bands({required this.routing, required this.insightBand});

  final Routing routing;

  /// `<c>:<r>` of the band the insight card talks about, the one drawn in highlight.
  final String? insightBand;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final error = routing.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Passaram sem trocar de modelo, por tipo de task', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              error,
              style: TextStyle(fontSize: TextSize.label, color: c.fail),
            ),
          )
        else if (routing.bands.isEmpty)
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Muted('rode /complete para gerar as faixas'))
        else
          Column(
            key: const ValueKey('metrics-bands'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final b in orderedBands(routing.bands)) _BandRow(band: b, highlighted: bandId(b) == insightBand),
            ],
          ),
        if (routing.overrides.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            key: const ValueKey('metrics-overrides'),
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Muted('ajustes manuais da escada de modelos'),
              for (final o in routing.overrides.entries)
                Pill(label: '${o.key} → ${o.value}', color: c.accent, mono: true, dot: false),
            ],
          ),
        ],
      ],
    );
  }
}

class _BandRow extends StatelessWidget {
  const _BandRow({required this.band, required this.highlighted});

  final RoutingBand band;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final id = bandId(band);
    // The file is external: a band with more passes than tasks must not push the fill past the track.
    final share = band.n == 0 ? 0.0 : (band.passTier0 / band.n).clamp(0.0, 1.0);
    return Padding(
      key: ValueKey('metrics-band-$id'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 180,
            child: Text(
              bandLabel(band.complexity, band.risk),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: TextSize.body,
                fontWeight: highlighted ? FontWeight.w600 : FontWeight.w400,
                color: c.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child: ColoredBox(
                  color: c.border,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: share,
                    child: ColoredBox(key: ValueKey('metrics-band-bar-$id'), color: highlighted ? c.warn : c.textMuted),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(
              '${bandRowPercent(band)}%',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: TextSize.body, fontWeight: FontWeight.w600, color: c.textPrimary),
            ),
          ),
          SizedBox(
            width: 84,
            child: Text(
              '${band.passTier0} de ${band.n}',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: TextSize.label, color: c.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}
