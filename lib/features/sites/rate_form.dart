/// Add / edit an agreed work rate.
///
/// A rate is what was *promised* — "Rafiq, plaster, ₹22 per sq ft, 15 days" —
/// as opposed to a day entry, which is what was actually spent. Keeping the two
/// apart is the point: once the rate is on record, any day's bill can be checked
/// against it instead of being remembered.
///
/// Rendered inside [showFormSheet], so it is a dialog on desktop and a bottom
/// sheet on a phone. Pops the built [WorkRate]; the caller saves it.
library;

import 'package:flutter/material.dart';

import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class RateForm extends StatefulWidget {
  /// Null for a new rate.
  final WorkRate? existing;

  /// The site the form was opened from. A new rate defaults to this site, and
  /// the "applies everywhere" switch is only offered when there is a site to
  /// contrast it with.
  final String? siteId;

  /// Shown on the scope switch so the choice reads as a sentence.
  final String? siteName;

  const RateForm({super.key, this.existing, this.siteId, this.siteName});

  @override
  State<RateForm> createState() => _RateFormState();
}

class _RateFormState extends State<RateForm> {
  final _form = GlobalKey<FormState>();

  late final TextEditingController _party;
  late final TextEditingController _work;
  late final TextEditingController _rate;
  late final TextEditingController _qty;
  late final TextEditingController _days;
  late final TextEditingController _phone;
  late final TextEditingController _note;

  String _unit = 'sqft';
  int? _agreedOn;
  bool _allSites = false;
  bool _more = false;

  bool get _isNew => widget.existing == null;

  /// The jobs that get given out on a rate contract, in the order they happen
  /// on site. Offered as chips because typing "Plaster" on a phone at a site
  /// gate is the kind of friction that stops a record being made at all.
  static const _commonWork = <String>[
    'Excavation',
    'PCC',
    'RCC slab',
    'Brickwork',
    'Block work',
    'Plaster',
    'Tiles',
    'Flooring',
    'Plumbing',
    'Electrical',
    'Painting',
    'Waterproofing',
    'Fabrication',
    'Shuttering',
    'Bar bending',
    'Carpentry',
    'POP / false ceiling',
    'Cleaning',
  ];

  @override
  void initState() {
    super.initState();
    final r = widget.existing;
    _party = TextEditingController(text: r?.partyName ?? '');
    _work = TextEditingController(text: r?.work ?? '');
    _rate = TextEditingController(text: _rupees(r?.ratePaise));
    _qty = TextEditingController(text: (r?.qty ?? 0) == 0 ? '' : Fmt.qty(r!.qty));
    _days = TextEditingController(text: (r?.days ?? 0) == 0 ? '' : '${r!.days}');
    _phone = TextEditingController(text: r?.phone ?? '');
    _note = TextEditingController(text: r?.note ?? '');
    _unit = r?.unit ?? 'sqft';
    _agreedOn = r?.agreedOn ?? (r == null ? todayKey() : null);
    // An existing rate with no site is a standing rate; a new one belongs to the
    // site it was added from, which is the overwhelmingly common case.
    _allSites = r != null ? r.siteId == null : false;
    _more = r != null && ((r.phone ?? '').isNotEmpty || (r.note ?? '').isNotEmpty || r.days > 0);
  }

  static String _rupees(int? paise) {
    if (paise == null || paise == 0) return '';
    final v = paise / 100.0;
    return v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);
  }

  @override
  void dispose() {
    for (final c in [_party, _work, _rate, _qty, _days, _phone, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _t(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  int get _ratePaise => Money.parse(_rate.text) ?? 0;
  double get _qtyValue => double.tryParse(_qty.text.trim()) ?? 0;

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final now = nowMs();
    final base = widget.existing;
    final siteId = _allSites ? null : (base?.siteId ?? widget.siteId);
    final rate = WorkRate(
      // Rebuilt rather than copyWith, so clearing the phone or the note actually
      // clears it instead of silently keeping the old value.
      id: base?.id ?? newId(),
      siteId: siteId,
      partyName: _party.text.trim(),
      work: _work.text.trim(),
      ratePaise: _ratePaise,
      unit: _unit,
      qty: _qtyValue,
      days: int.tryParse(_days.text.trim()) ?? 0,
      phone: _t(_phone),
      note: _t(_note),
      agreedOn: _agreedOn,
      active: base?.active ?? true,
      sortOrder: base?.sortOrder ?? 0,
      createdAt: base?.createdAt ?? now,
      updatedAt: now,
    );
    Navigator.pop(context, rate);
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= Bp.medium;
    final short = RateUnit.short(_unit);
    final contract = _qtyValue <= 0 ? 0 : (_ratePaise * _qtyValue).round();

    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SbField(
            controller: _party,
            label: 'Contractor / party name *',
            hint: 'Rafiq bhai',
            icon: Icons.handshake_outlined,
            autofocus: _isNew,
            capitalization: TextCapitalization.words,
            validator: (v) {
              final s = (v ?? '').trim();
              if (s.length < 2) return 'Who is the rate agreed with?';
              if (s.length > 80) return 'That name is too long.';
              return null;
            },
          ),
          Gap.m,
          SbField(
            controller: _work,
            label: 'Work',
            hint: 'Plaster, RCC slab, tiles…',
            icon: Icons.construction_outlined,
            capitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final w in _commonWork)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      selected: _work.text.trim().toLowerCase() == w.toLowerCase(),
                      label: Text(w),
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      labelStyle: th.textTheme.labelMedium,
                      onSelected: (_) => setState(() {
                        _work.text = _work.text.trim().toLowerCase() == w.toLowerCase() ? '' : w;
                      }),
                    ),
                  ),
              ],
            ),
          ),
          Gap.m,
          _pair(
            wide,
            SbField.money(
              controller: _rate,
              label: 'Agreed rate *',
              helper: 'Per $short',
              onChanged: (_) => setState(() {}),
            ),
            SbDropdown<String>(
              label: 'Per what *',
              value: _unit,
              icon: Icons.straighten_rounded,
              items: [for (final (id, s, long) in RateUnit.all) (id, '$long  •  $s')],
              onChanged: (v) => setState(() => _unit = v ?? _unit),
            ),
          ),
          // The rate field is the one thing that cannot be guessed later, so it
          // is validated even though it lives inside a money formatter.
          if (_rate.text.trim().isNotEmpty && _ratePaise <= 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Enter the rate in rupees, e.g. 22 or 22.50',
                  style: th.textTheme.labelSmall?.copyWith(color: Tint.onDanger(context))),
            ),
          Gap.m,
          _pair(
            wide,
            SbField.number(
              controller: _qty,
              label: 'Quantity agreed',
              suffixText: short,
              helper: 'Optional — gives the contract value',
              onChanged: (_) => setState(() {}),
            ),
            DateField(
              label: 'Date agreed',
              value: _agreedOn,
              onChanged: (v) => setState(() => _agreedOn = v),
            ),
          ),
          if (contract > 0) ...[
            Gap.m,
            SbCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              color: Tint.primary(context),
              borderColor: AppColor.primary.withValues(alpha: .22),
              child: Row(
                children: [
                  Icon(Icons.functions_rounded, size: 16, color: Tint.onPrimary(context)),
                  Gap.s,
                  Expanded(
                    child: Text(
                      '${Fmt.money(_ratePaise)} × ${Fmt.qty(_qtyValue)} $short',
                      style: th.textTheme.bodySmall,
                    ),
                  ),
                  Text(Fmt.money(contract),
                      style: th.textTheme.titleSmall?.copyWith(color: Tint.onPrimary(context))),
                ],
              ),
            ),
          ],
          if (widget.siteId != null) ...[
            Gap.m,
            Text('Applies to', style: th.textTheme.labelMedium),
            ChipRow<bool>(
              options: [
                (false, widget.siteName == null ? 'This site only' : 'Only ${widget.siteName}'),
                (true, 'Every site'),
              ],
              value: _allSites,
              onChanged: (v) => setState(() => _allSites = v),
            ),
          ],
          Gap.m,
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _more = !_more),
              icon: Icon(_more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
              label: Text(_more ? 'Fewer details' : 'More details'),
            ),
          ),
          if (_more) ...[
            _pair(
              wide,
              SbField.number(
                controller: _days,
                label: 'Days agreed',
                suffixText: 'days',
                decimals: 0,
                helper: 'How long the work should take',
              ),
              SbField(
                controller: _phone,
                label: 'Contact number',
                icon: Icons.call_outlined,
                keyboardType: TextInputType.phone,
              ),
            ),
            Gap.m,
            SbField(controller: _note, label: 'Note', maxLines: 3, hint: 'Material by us, labour by them'),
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
                  icon: Icon(_isNew ? Icons.add_rounded : Icons.check_rounded, size: 18),
                  label: Text(_isNew ? 'Save rate' : 'Save changes'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pair(bool wide, Widget a, Widget b) => wide
      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), Gap.m, Expanded(child: b)])
      : Column(children: [a, Gap.m, b]);
}
