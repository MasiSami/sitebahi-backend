/// Add / edit one line item of a day.
///
/// One form covers all eight buckets. Labour asks for heads × per-head rate,
/// everything else asks for quantity × rate, and the amount stays editable so a
/// lump-sum ("nails, ₹5,000") needs no rate at all.
///
/// An entry can also be tagged to a master record — a named worker, a stock
/// item, a machine. That tag is what makes the Labour ledger, the Machinery
/// hours and the Material history add up: those screens read the day rows, not
/// a second set of figures. Tagging stays optional, because a site does not
/// stop to register a master before recording a day.
library;

import 'package:flutter/material.dart';

import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../data/master_repo.dart';
import '../../data/site_repo.dart';
import '../../ui/widgets.dart';

class DayEntryForm extends StatefulWidget {
  final SiteDay day;
  final DayEntry? existing;

  /// Preselected bucket for a new entry.
  final String initialKind;

  const DayEntryForm({
    super.key,
    required this.day,
    this.existing,
    this.initialKind = EntryKind.labour,
  });

  @override
  State<DayEntryForm> createState() => _DayEntryFormState();
}

class _DayEntryFormState extends State<DayEntryForm> {
  static const _repo = DayRepo();
  static const _labourRepo = LabourRepo();
  static const _materialRepo = MaterialRepo();
  static const _machineRepo = MachineRepo();

  final _form = GlobalKey<FormState>();
  final _category = TextEditingController();
  final _title = TextEditingController();
  final _qty = TextEditingController();
  final _people = TextEditingController();
  final _rate = TextEditingController();
  final _amount = TextEditingController();
  final _paid = TextEditingController();
  final _vendor = TextEditingController();
  final _bill = TextEditingController();
  final _remark = TextEditingController();
  final _hours = TextEditingController();

  late String _kind;
  late String _unit;
  bool _amountTouched = false;
  bool _fullyPaid = true;
  bool _details = false;
  List<String> _titleHints = const [];

  // Masters for the current bucket. Loaded per kind, not all at once — a form
  // opened for a management expense has no business reading the stock table.
  List<Labour> _workers = const [];
  List<MaterialItem> _stock = const [];
  List<Machine> _machines = const [];
  String? _labourId;
  String? _materialId;
  String? _machineryId;

  bool get _isNew => widget.existing == null;
  bool get _isLabour => _kind == EntryKind.labour;
  bool get _isIncome => _kind == EntryKind.received;
  bool get _isMachinery => _kind == EntryKind.machinery;
  bool get _isFuel => _kind == EntryKind.fuel;
  bool get _isMaterial => _kind == EntryKind.material;

  /// Fuel is tagged to the machine that burnt it — [MachineRepo.usage] reads
  /// fuel rows through `machinery_id` exactly like the running-hours rows.
  bool get _tagsMachine => _isMachinery || _isFuel;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e?.kind ?? widget.initialKind;
    _unit = e?.unit ?? _defaultUnit(_kind);
    if (e != null) {
      _category.text = e.category;
      _title.text = e.title;
      _qty.text = Fmt.qty(e.qty);
      _people.text = e.people > 0 ? '${e.people}' : '';
      _rate.text = _rupees(e.ratePaise);
      _amount.text = _rupees(e.amountPaise);
      _paid.text = _rupees(e.paidPaise);
      _vendor.text = e.vendor ?? '';
      _bill.text = e.billNo ?? '';
      _remark.text = e.remark ?? '';
      _hours.text = e.hours > 0 ? Fmt.qty(e.hours) : '';
      _labourId = e.labourId;
      _materialId = e.materialId;
      _machineryId = e.machineryId;
      _amountTouched = true;
      _fullyPaid = e.paidPaise >= e.amountPaise;
      _details = e.vendor != null || e.billNo != null || e.remark != null;
    } else {
      _qty.text = '1';
    }
    _loadHints();
    _loadMasters();
  }

  static String _defaultUnit(String kind) {
    final u = EntryKind.units(kind);
    return u.isEmpty ? 'nos' : u.first;
  }

  static String _rupees(int paise) {
    if (paise == 0) return '';
    final r = paise / 100.0;
    return r == r.roundToDouble() ? r.round().toString() : r.toStringAsFixed(2);
  }

  Future<void> _loadHints() async {
    final hints = await _repo.titleSuggestions(_kind, category: _category.text.trim());
    if (mounted) setState(() => _titleHints = hints);
  }

  /// Reads only the master list this bucket can be tagged to.
  Future<void> _loadMasters() async {
    final siteId = widget.day.siteId;
    if (_isLabour) {
      final rows = await _labourRepo.list(siteId: siteId);
      if (mounted) setState(() => _workers = rows);
    } else if (_isMaterial) {
      final rows = await _materialRepo.list(siteId: siteId);
      if (mounted) setState(() => _stock = rows);
    } else if (_tagsMachine) {
      final rows = await _machineRepo.list(siteId: siteId);
      if (mounted) setState(() => _machines = rows);
    }
  }

  @override
  void dispose() {
    for (final c in [_category, _title, _qty, _people, _rate, _amount, _paid, _vendor, _bill, _remark, _hours]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---- maths --------------------------------------------------------------

  double get _count {
    if (_isLabour) {
      final p = int.tryParse(_people.text.trim());
      if (p != null && p > 0) return p.toDouble();
    }
    return double.tryParse(_qty.text.trim()) ?? 0;
  }

  int get _ratePaise => Money.parse(_rate.text) ?? 0;

  int get _computedPaise => (_count * _ratePaise).round();

  int get _amountPaise {
    if (_amountTouched) {
      final v = Money.parse(_amount.text);
      if (v != null) return v;
    }
    return _computedPaise;
  }

  void _recalc() {
    if (!_amountTouched) {
      _amount.text = _rupees(_computedPaise);
    }
    if (_fullyPaid) _paid.text = _rupees(_amountPaise);
    setState(() {});
  }

  Future<void> _prefillRate() async {
    if (_rate.text.trim().isNotEmpty) return;
    final last = await _repo.lastRate(_kind, _category.text.trim(), title: _title.text.trim());
    if (last != null && last > 0 && mounted) {
      _rate.text = _rupees(last);
      _amountTouched = false;
      _recalc();
    }
  }

  // ---- master tagging -----------------------------------------------------

  /// Tagging a named worker turns the row into that one worker's day: one head,
  /// their agreed rate. Untagging leaves the typed figures alone — a crew row
  /// that was never tagged should not be wiped by a stray tap.
  void _pickWorker(String? id) {
    final w = _workers.where((x) => x.id == id).firstOrNull;
    setState(() {
      _labourId = w?.id;
      if (w == null) return;
      _category.text = w.category;
      _title.text = w.name;
      _people.text = '1';
      if (w.dailyRatePaise > 0) {
        _rate.text = _rupees(w.dailyRatePaise);
        _amountTouched = false;
      }
    });
    _recalc();
  }

  void _pickMaterial(String? id) {
    final m = _stock.where((x) => x.id == id).firstOrNull;
    setState(() {
      _materialId = m?.id;
      if (m == null) return;
      _category.text = m.category;
      _title.text = m.name;
      _unit = m.unit;
      if (m.ratePaise > 0) {
        _rate.text = _rupees(m.ratePaise);
        _amountTouched = false;
      }
    });
    _recalc();
  }

  void _pickMachine(String? id) {
    final m = _machines.where((x) => x.id == id).firstOrNull;
    setState(() {
      _machineryId = m?.id;
      if (m == null) return;
      // Fuel keeps its own category (Diesel, Petrol) — only the machine it was
      // burnt in is being named here.
      if (_isMachinery) {
        _category.text = m.type;
        _title.text = m.name;
        if (m.hourlyRatePaise > 0) {
          _rate.text = _rupees(m.hourlyRatePaise);
          _amountTouched = false;
        }
      } else if (_title.text.trim().isEmpty) {
        _title.text = m.name;
      }
    });
    _recalc();
  }

  /// The unit a tagged bucket measures in, so hours land in `hours` and litres
  /// in `qty` without the user choosing.
  String get _countUnit => _isMachinery ? 'hr' : _unit;

  /// Machinery is always in hours, labour always in heads — neither needs a
  /// unit dropdown, and offering one only invites a wrong pick.
  bool get _showUnit => !_isLabour && !_isMachinery;

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final amount = _amountPaise;
    if (amount <= 0) {
      showSnack(context, 'Enter an amount, or a rate to multiply.', error: true);
      return;
    }
    final paid = _isIncome ? amount : (_fullyPaid ? amount : (Money.parse(_paid.text) ?? 0)).clamp(0, amount);
    final now = nowMs();
    final base = widget.existing;
    final qty = _isLabour ? (_count == 0 ? 1.0 : _count) : (double.tryParse(_qty.text.trim()) ?? 1.0);

    final entry = DayEntry(
      id: base?.id ?? newId(),
      siteDayId: widget.day.id,
      siteId: widget.day.siteId,
      date: widget.day.date,
      kind: _kind,
      category: _category.text.trim(),
      title: _title.text.trim(),
      qty: qty,
      unit: _isMachinery ? 'hr' : _unit,
      ratePaise: _ratePaise,
      amountPaise: amount,
      paidPaise: paid,
      people: _isLabour ? (int.tryParse(_people.text.trim()) ?? 0) : 0,
      // Machinery counts in hours, and the Machinery report sums `hours` — so
      // the quantity typed for a machine IS its running hours.
      hours: _isMachinery ? qty : (double.tryParse(_hours.text.trim()) ?? base?.hours ?? 0),
      vendor: _nullable(_vendor),
      billNo: _nullable(_bill),
      remark: _nullable(_remark),
      materialId: _isMaterial ? _materialId : null,
      labourId: _isLabour ? _labourId : null,
      machineryId: _tagsMachine ? _machineryId : null,
      // An edit keeps the agreed rate it was paid against, so the rate card and
      // the ledger keep showing the same number — unless the row was moved to
      // another head, where a contractor link would mean nothing.
      workRateId: _kind == EntryKind.contractor ? base?.workRateId : null,
      sortOrder: base?.sortOrder ?? 0,
      createdAt: base?.createdAt ?? now,
      updatedAt: now,
    );
    Navigator.pop(context, entry);
  }

  String? _nullable(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  // ---- ui -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= Bp.medium;
    final cats = EntryKind.categories(_kind);
    final units = EntryKind.units(_kind);

    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isNew) ...[
            Text('What kind of entry?', style: th.textTheme.labelMedium),
            ChipRow<String>(
              options: [for (final k in EntryKind.all) (k, EntryKind.shortLabel(k))],
              value: _kind,
              onChanged: (v) {
                setState(() {
                  _kind = v;
                  _unit = _defaultUnit(v);
                  _category.clear();
                  _titleHints = const [];
                  // A tag belongs to the bucket it was picked in.
                  _labourId = null;
                  _materialId = null;
                  _machineryId = null;
                  _workers = const [];
                  _stock = const [];
                  _machines = const [];
                });
                _loadHints();
                _loadMasters();
              },
            ),
            Gap.m,
          ],
          _masterPicker(),
          // category — suggestions plus free text, so new types keep coming
          SbField(
            controller: _category,
            label: _isIncome ? 'Received as' : 'Category',
            hint: cats.isEmpty ? '' : cats.first,
            icon: Icons.label_outline_rounded,
            capitalization: TextCapitalization.words,
            onChanged: (_) => _loadHints(),
            onSubmitted: (_) => _prefillRate(),
          ),
          _Suggestions(
            items: cats,
            selected: _category.text.trim(),
            onPick: (v) {
              _category.text = v;
              _loadHints();
              _prefillRate();
              setState(() {});
            },
          ),
          Gap.s,
          SbField(
            controller: _title,
            label: _isLabour ? 'Note (optional)' : 'Item / description',
            hint: switch (_kind) {
              EntryKind.material => 'Cement OPC 53 grade',
              EntryKind.labour => 'Slab shuttering crew',
              EntryKind.contractor => 'Rafiq bhai — plaster',
              EntryKind.machinery => 'JCB 3DX',
              EntryKind.received => 'Cheque no. 004312',
              _ => 'What was this for',
            },
            icon: Icons.short_text_rounded,
            capitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _prefillRate(),
          ),
          if (_titleHints.isNotEmpty)
            _Suggestions(
              items: _titleHints,
              selected: _title.text.trim(),
              onPick: (v) {
                _title.text = v;
                _prefillRate();
                setState(() {});
              },
            ),
          Gap.m,

          // quantity / heads × rate
          if (!_isIncome) ...[
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _countField()),
                  Gap.m,
                  if (_showUnit) ...[Expanded(child: _unitField(units)), Gap.m],
                  Expanded(child: _rateField()),
                ],
              )
            else
              Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _countField()),
                      if (_showUnit) ...[Gap.m, Expanded(child: _unitField(units))],
                    ],
                  ),
                  Gap.m,
                  _rateField(),
                ],
              ),
            Gap.s,
            if (_computedPaise > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${Fmt.qty(_count)} ${_isLabour ? 'head' : _countUnit} × ${Fmt.money(_ratePaise)} '
                  '= ${Fmt.money(_computedPaise)}',
                  style: th.textTheme.labelMedium?.copyWith(color: Tint.onPrimary(context)),
                ),
              ),
            Gap.m,
          ],

          SbField.money(
            controller: _amount,
            label: _isIncome ? 'Amount received' : 'Total amount',
            helper: _isIncome
                ? 'Money that came in for this site'
                : 'Auto-calculated from rate — type over it for a lump sum',
            onChanged: (_) {
              _amountTouched = true;
              if (_fullyPaid) _paid.text = _amount.text;
              setState(() {});
            },
          ),

          if (!_isIncome) ...[
            Gap.s,
            SwitchListTile.adaptive(
              value: _fullyPaid,
              onChanged: (v) {
                setState(() {
                  _fullyPaid = v;
                  if (v) _paid.text = _rupees(_amountPaise);
                });
              },
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Paid in full'),
              subtitle: Text(
                _fullyPaid
                    ? 'Nothing pending for this item'
                    : 'Pending ${Fmt.money((_amountPaise - (Money.parse(_paid.text) ?? 0)).clamp(0, _amountPaise))}',
                style: th.textTheme.labelSmall,
              ),
            ),
            if (!_fullyPaid) ...[
              Gap.s,
              SbField.money(
                controller: _paid,
                label: 'Amount actually paid',
                helper: 'The rest shows up as pending in the site total',
                onChanged: (_) => setState(() {}),
              ),
            ],
          ],

          Gap.s,
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _details = !_details),
              icon: Icon(_details ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
              label: Text(_details ? 'Fewer fields' : 'Vendor, bill no., remark'),
            ),
          ),
          if (_details) ...[
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _vendorField()),
                  Gap.m,
                  Expanded(child: _billField()),
                ],
              )
            else
              Column(children: [_vendorField(), Gap.m, _billField()]),
            Gap.m,
            SbField(controller: _remark, label: 'Remark', maxLines: 2),
          ],

          Gap.xl,
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
              Gap.m,
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(_isNew ? 'Add ${Fmt.money(_amountPaise)}' : 'Save'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _countField() => _isLabour
      ? SbField.number(
          controller: _people,
          label: 'How many workers',
          hint: '6',
          decimals: 0,
          suffixText: 'heads',
          onChanged: (_) {
            _amountTouched = false;
            _recalc();
          },
        )
      : SbField.number(
          controller: _qty,
          label: _isMachinery ? 'Hours run' : 'Quantity',
          hint: '1',
          suffixText: _isMachinery ? 'hr' : null,
          onChanged: (_) {
            _amountTouched = false;
            _recalc();
          },
        );

  /// The optional link to a master record. Nothing is shown until the site has
  /// at least one master of that type — an empty dropdown is just noise.
  Widget _masterPicker() {
    final (label, helper, items, value, onChanged) = switch (_kind) {
      EntryKind.labour => (
          'Which worker (optional)',
          'Tag a name and this day counts in that worker’s ledger',
          [for (final w in _workers) (w.id, '${w.name} • ${w.category}')],
          _labourId,
          _pickWorker,
        ),
      EntryKind.material => (
          'Which stock item (optional)',
          'Tag an item and this purchase shows in its history',
          [for (final m in _stock) (m.id, '${m.name} • ${Fmt.qty(m.stockQty)} ${m.unit} in stock')],
          _materialId,
          _pickMaterial,
        ),
      EntryKind.machinery => (
          'Which machine (optional)',
          'Tag a machine and these hours count towards its usage',
          [for (final m in _machines) (m.id, '${m.name} • ${m.type}')],
          _machineryId,
          _pickMachine,
        ),
      EntryKind.fuel => (
          'Fuel for which machine (optional)',
          'Tag a machine and this fuel is charged to it',
          [for (final m in _machines) (m.id, '${m.name} • ${m.type}')],
          _machineryId,
          _pickMachine,
        ),
      _ => (null, null, const <(String, String)>[], null, null),
    };
    if (label == null || items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SbDropdown<String>(
        label: label,
        value: value ?? '',
        items: [('', 'Not tagged'), ...items],
        helper: helper,
        icon: switch (_kind) {
          EntryKind.labour => Icons.person_outline_rounded,
          EntryKind.material => Icons.inventory_2_outlined,
          _ => Icons.agriculture_outlined,
        },
        onChanged: (v) => onChanged!((v == null || v.isEmpty) ? null : v),
      ),
    );
  }

  Widget _unitField(List<String> units) => SbDropdown<String>(
        label: 'Unit',
        value: units.contains(_unit) ? _unit : units.first,
        items: [for (final u in units) (u, u)],
        onChanged: (v) => setState(() => _unit = v ?? _unit),
      );

  Widget _rateField() => SbField.money(
        controller: _rate,
        label: _isLabour ? 'Rate per head' : 'Rate per $_countUnit',
        onChanged: (_) {
          _amountTouched = false;
          _recalc();
        },
      );

  Widget _vendorField() => SbField(
        controller: _vendor,
        label: _isIncome ? 'Received from' : 'Vendor / supplier',
        icon: Icons.storefront_outlined,
        capitalization: TextCapitalization.words,
      );

  Widget _billField() => SbField(
        controller: _bill,
        label: _isIncome ? 'Reference no.' : 'Bill / challan no.',
        icon: Icons.receipt_long_outlined,
        capitalization: TextCapitalization.characters,
      );
}

/// Tappable suggestion chips under a text field. Picking one fills the field;
/// typing something new is always allowed.
class _Suggestions extends StatelessWidget {
  final List<String> items;
  final String selected;
  final ValueChanged<String> onPick;
  const _Suggestions({required this.items, required this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(top: 6),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (c, i) {
          final v = items[i];
          final on = v.toLowerCase() == selected.toLowerCase();
          return InkWell(
            onTap: () => onPick(v),
            borderRadius: R.rChip,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: on ? AppColor.primaryDeep : Theme.of(c).colorScheme.surfaceContainerHighest,
                borderRadius: R.rChip,
              ),
              child: Text(
                v,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: on ? Colors.white : Theme.of(c).textTheme.bodyMedium?.color,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
