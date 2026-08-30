/// The Calculation section — every calculator in the catalog, grouped, searchable
/// and favouritable.
///
/// Nothing here knows any construction maths: the catalog is data, so this screen
/// only decides how a [CalcDef] is presented and which screen opens it.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/state.dart';
import '../../calc/catalog.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'basic_calc_page.dart';
import 'calc_form_page.dart';
import 'formula_page.dart';
import 'sections_page.dart';
import 'unit_convert_page.dart';

// ---------------------------------------------------------------------------
// opening a calculator
// ---------------------------------------------------------------------------

/// The screen that runs a calculator. Three definitions need bespoke screens —
/// the rest are rendered by the one generic form.
Widget calcScreenFor(CalcDef def, {Map<String, String>? initial}) => switch (def.special) {
      'basic' => BasicCalcPage(def: def, initialExpression: initial?['expr']),
      'units' => UnitConvertPage(def: def, initial: initial),
      'formula' => const FormulaPage(),
      'sections' => SectionsPage(def: def),
      _ => CalcFormPage(def: def, initial: initial),
    };

/// Opens [def], first checking the plan. Free covers Basic Calculator and
/// Rectangle Area; everything else is Pro.
Future<void> openCalculator(
  BuildContext context,
  CalcDef def, {
  Map<String, String>? initial,
}) async {
  final app = context.read<AppState>();
  if (!app.allowsCalculator(def.id)) {
    final go = await confirm(
      context,
      title: '${def.name} is a Pro calculator',
      message: '${Entitlements.lockedCopy['calculator']}\n\n'
          'Pro is ${Fmt.money(AppConfig.proMonthlyPaise)} a month and unlocks all '
          '${CalcCatalog.count} calculators, unlimited sites and every report.',
      yes: 'See Pro',
      no: 'Not now',
    );
    if (go && context.mounted) await Navigator.pushNamed(context, Routes.plans);
    return;
  }
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => calcScreenFor(def, initial: initial)));
}

/// Opens a calculator by id — used by the router and by history entries.
Future<void> openCalculatorById(BuildContext context, String id, {Map<String, String>? initial}) async {
  final def = CalcCatalog.byId(id);
  if (def == null) {
    showSnack(context, 'That calculator is no longer available.', error: true);
    return;
  }
  await openCalculator(context, def, initial: initial);
}

IconData calcGroupIcon(String group) => switch (group) {
      CalcGroup.basic => Icons.calculate_outlined,
      CalcGroup.conversion => Icons.swap_horiz_rounded,
      CalcGroup.geometry => Icons.square_foot_outlined,
      CalcGroup.concrete => Icons.layers_outlined,
      CalcGroup.steel => Icons.grid_4x4_rounded,
      CalcGroup.masonry => Icons.format_paint_outlined,
      CalcGroup.site => Icons.engineering_outlined,
      CalcGroup.structural => Icons.architecture_outlined,
      CalcGroup.industrial => Icons.factory_outlined,
      CalcGroup.finance => Icons.currency_rupee_rounded,
      _ => Icons.functions_rounded,
    };

// ---------------------------------------------------------------------------
// the page
// ---------------------------------------------------------------------------

const _kFav = '__fav__';
const _kAll = '__all__';

class CalculatorsPage extends StatefulWidget {
  const CalculatorsPage({super.key});

  @override
  State<CalculatorsPage> createState() => _CalculatorsPageState();
}

class _CalculatorsPageState extends State<CalculatorsPage> {
  String _query = '';
  String _group = _kAll;
  Set<String> _favs = const {};

  @override
  void initState() {
    super.initState();
    _loadFavs();
  }

  Future<void> _loadFavs() async {
    final favs = await context.read<AppState>().calcRepo.favorites();
    if (mounted) setState(() => _favs = favs);
  }

  Future<void> _toggleFav(CalcDef def) async {
    final on = !_favs.contains(def.id);
    final next = {..._favs};
    if (on) {
      next.add(def.id);
    } else {
      next.remove(def.id);
    }
    setState(() => _favs = next);
    await context.read<AppState>().calcRepo.setFavorite(def.id, on);
  }

  List<CalcDef> get _results {
    var list = CalcCatalog.search(_query);
    if (_group == _kFav) {
      list = list.where((d) => _favs.contains(d.id)).toList();
    } else if (_group != _kAll) {
      list = list.where((d) => d.group == _group).toList();
    }
    return list;
  }

  bool get _flat => _query.trim().isNotEmpty || _group != _kAll;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final th = Theme.of(context);
    final results = _results;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            PageBody(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ---- header ----
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Calculation', style: th.textTheme.headlineSmall),
                            Text(
                              '${CalcCatalog.count} calculators — site, material, money and structural',
                              style: th.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'History',
                        onPressed: () => Navigator.pushNamed(context, Routes.calcHistory),
                        icon: const Icon(Icons.history_rounded),
                      ),
                    ],
                  ),
                  Gap.m,
                  SearchBox(
                    value: _query,
                    hint: 'Search — concrete, tiles, steel weight, EMI…',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  Gap.m,
                  ChipRow<String>(
                    value: _group,
                    onChanged: (v) => setState(() => _group = v),
                    options: [
                      (_kAll, 'All'),
                      if (_favs.isNotEmpty) (_kFav, '★ Favourites (${_favs.length})'),
                      for (final g in CalcCatalog.groups) (g, g),
                    ],
                  ),
                  Gap.m,

                  if (!app.isPro) ...[
                    LockedBanner(
                      message: 'Basic Calculator and Rectangle Area are free forever. '
                          'Pro unlocks the other ${CalcCatalog.count - AppConfig.freeCalculatorIds.length}.',
                      onUpgrade: () => Navigator.pushNamed(context, Routes.plans),
                      cta: 'See Pro',
                    ),
                    Gap.m,
                  ],

                  if (results.isEmpty)
                    EmptyState(
                      icon: Icons.search_off_rounded,
                      title: _group == _kFav ? 'No favourites yet' : 'Nothing matches that',
                      message: _group == _kFav
                          ? 'Tap the star on any calculator to keep it here.'
                          : 'Try “concrete”, “brick”, “steel”, “tile”, “EMI” or “brass”.',
                    )
                  else if (_flat)
                    _Grid(defs: results, favs: _favs, onFav: _toggleFav)
                  else
                    for (final g in CalcCatalog.groups)
                      Builder(
                        builder: (_) {
                          final defs = results.where((d) => d.group == g).toList();
                          if (defs.isEmpty) return const SizedBox.shrink();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SectionTitle(
                                g,
                                subtitle: '${defs.length} calculator${defs.length == 1 ? '' : 's'}',
                                icon: calcGroupIcon(g),
                                padding: const EdgeInsets.only(top: 6, bottom: 8),
                              ),
                              _Grid(defs: defs, favs: _favs, onFav: _toggleFav),
                              Gap.l,
                            ],
                          );
                        },
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  final List<CalcDef> defs;
  final Set<String> favs;
  final Future<void> Function(CalcDef) onFav;
  const _Grid({required this.defs, required this.favs, required this.onFav});

  @override
  Widget build(BuildContext context) => AutoGrid(
        minTileWidth: 300,
        children: [
          for (final d in defs)
            _CalcTile(
              def: d,
              favourite: favs.contains(d.id),
              onFav: () => onFav(d),
            ),
        ],
      );
}

class _CalcTile extends StatelessWidget {
  final CalcDef def;
  final bool favourite;
  final VoidCallback onFav;
  const _CalcTile({required this.def, required this.favourite, required this.onFav});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final locked = !context.watch<AppState>().allowsCalculator(def.id);
    return SbCard(
      onTap: () => openCalculator(context, def),
      padding: const EdgeInsets.fromLTRB(12, 11, 6, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: locked ? th.colorScheme.surfaceContainerHighest : Tint.primary(context),
              borderRadius: R.rInput,
            ),
            child: Icon(
              calcGroupIcon(def.group),
              size: 18,
              color: locked ? Tint.faint(context) : Tint.onPrimary(context),
            ),
          ),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(def.name, style: th.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    if (locked) ...[Gap.xs, const ProChip()],
                  ],
                ),
                const SizedBox(height: 2),
                Text(def.blurb, style: th.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          IconButton(
            tooltip: favourite ? 'Remove from favourites' : 'Add to favourites',
            visualDensity: VisualDensity.compact,
            onPressed: onFav,
            icon: Icon(
              favourite ? Icons.star_rounded : Icons.star_border_rounded,
              size: 19,
              color: favourite ? Tint.onWarning(context) : Tint.faint(context),
            ),
          ),
        ],
      ),
    );
  }
}
