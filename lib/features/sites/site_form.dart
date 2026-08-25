/// Add / edit a site.
///
/// Rendered inside [showFormSheet], so it is a dialog on desktop and a bottom
/// sheet on a phone with no separate code path. Pops the saved [Site] so the
/// caller decides whether that means create or update.
library;

import 'package:flutter/material.dart';

import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class SiteForm extends StatefulWidget {
  /// Null for a new site.
  final Site? existing;
  const SiteForm({super.key, this.existing});

  @override
  State<SiteForm> createState() => _SiteFormState();
}

class _SiteFormState extends State<SiteForm> {
  final _form = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _client;
  late final TextEditingController _city;
  late final TextEditingController _state;
  late final TextEditingController _address;
  late final TextEditingController _value;
  late final TextEditingController _budget;
  late final TextEditingController _incharge;
  late final TextEditingController _contact;
  late final TextEditingController _notes;

  String _status = SiteStatus.active;
  int? _start;
  int? _end;
  bool _more = false;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    final s = widget.existing;
    _name = TextEditingController(text: s?.name ?? '');
    _code = TextEditingController(text: s?.code ?? '');
    _client = TextEditingController(text: s?.clientName ?? '');
    _city = TextEditingController(text: s?.city ?? '');
    _state = TextEditingController(text: s?.state ?? '');
    _address = TextEditingController(text: s?.address ?? '');
    _value = TextEditingController(text: _rupees(s?.projectValuePaise));
    _budget = TextEditingController(text: _rupees(s?.budgetPaise));
    _incharge = TextEditingController(text: s?.incharge ?? '');
    _contact = TextEditingController(text: s?.contact ?? '');
    _notes = TextEditingController(text: s?.notes ?? '');
    _status = s?.status ?? SiteStatus.active;
    _start = s?.startDate ?? todayKey();
    _end = s?.endDate;
    _more = s != null && (s.incharge != null || s.notes != null || s.address != null || s.budgetPaise > 0);
  }

  static String _rupees(int? paise) {
    if (paise == null || paise == 0) return '';
    final r = paise / 100.0;
    return r == r.roundToDouble() ? r.round().toString() : r.toStringAsFixed(2);
  }

  @override
  void dispose() {
    for (final c in [_name, _code, _client, _city, _state, _address, _value, _budget, _incharge, _contact, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _t(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_end != null && _start != null && _end! < _start!) {
      showSnack(context, 'The end date cannot be before the start date.', error: true);
      return;
    }
    final now = nowMs();
    final base = widget.existing;
    final site = base == null
        ? Site(
            id: newId(),
            name: _name.text.trim(),
            code: _t(_code),
            clientName: _t(_client),
            city: _t(_city),
            state: _t(_state),
            address: _t(_address),
            status: _status,
            projectValuePaise: Money.parse(_value.text) ?? 0,
            budgetPaise: Money.parse(_budget.text) ?? 0,
            startDate: _start,
            endDate: _end,
            incharge: _t(_incharge),
            contact: _t(_contact),
            notes: _t(_notes),
            createdAt: now,
            updatedAt: now,
          )
        : Site(
            // Rebuilt rather than copyWith: copyWith cannot clear a field back
            // to null, and clearing "Client name" has to actually clear it.
            id: base.id,
            name: _name.text.trim(),
            code: _t(_code),
            clientName: _t(_client),
            city: _t(_city),
            state: _t(_state),
            address: _t(_address),
            status: _status,
            projectValuePaise: Money.parse(_value.text) ?? 0,
            budgetPaise: Money.parse(_budget.text) ?? 0,
            startDate: _start,
            endDate: _end,
            progressPercent: base.progressPercent,
            progressManual: base.progressManual,
            incharge: _t(_incharge),
            contact: _t(_contact),
            notes: _t(_notes),
            pinned: base.pinned,
            sortOrder: base.sortOrder,
            createdAt: base.createdAt,
            updatedAt: now,
          );
    Navigator.pop(context, site);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Bp.medium;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SbField(
            controller: _name,
            label: 'Site name *',
            hint: 'Shreeji Residency Block A',
            icon: Icons.apartment_rounded,
            autofocus: _isNew,
            capitalization: TextCapitalization.words,
            validator: (v) => (v ?? '').trim().length < 2 ? 'Give the site a name.' : null,
          ),
          Gap.m,
          _pair(
            wide,
            SbField(
              controller: _city,
              label: 'City',
              hint: 'Ahmedabad',
              icon: Icons.location_city_rounded,
              capitalization: TextCapitalization.words,
            ),
            SbField(
              controller: _state,
              label: 'State',
              hint: 'Gujarat',
              capitalization: TextCapitalization.words,
            ),
          ),
          Gap.m,
          Text('Status', style: Theme.of(context).textTheme.labelMedium),
          ChipRow<String>(
            options: [for (final s in SiteStatus.all) (s, SiteStatus.label(s))],
            value: _status,
            onChanged: (v) => setState(() => _status = v),
          ),
          Gap.m,
          _pair(
            wide,
            SbField.money(
              controller: _value,
              label: 'Contract / project value',
              helper: 'What the client pays you. Accepts 2cr, 50L, 75k.',
            ),
            SbField.money(
              controller: _budget,
              label: 'Your cost budget',
              helper: 'Optional. Warns you when spend crosses it.',
            ),
          ),
          Gap.m,
          _pair(
            wide,
            DateField(label: 'Start date', value: _start, onChanged: (v) => setState(() => _start = v)),
            DateField(
              label: 'Planned end date',
              value: _end,
              clearable: true,
              onChanged: (v) => setState(() => _end = v),
            ),
          ),
          Gap.m,
          _pair(
            wide,
            SbField(
              controller: _client,
              label: 'Client name',
              icon: Icons.person_outline_rounded,
              capitalization: TextCapitalization.words,
            ),
            SbField(
              controller: _code,
              label: 'Site code',
              hint: 'SR-A1',
              capitalization: TextCapitalization.characters,
            ),
          ),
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
              SbField(
                controller: _incharge,
                label: 'Site incharge',
                icon: Icons.engineering_outlined,
                capitalization: TextCapitalization.words,
              ),
              SbField(
                controller: _contact,
                label: 'Contact number',
                icon: Icons.call_outlined,
                keyboardType: TextInputType.phone,
              ),
            ),
            Gap.m,
            SbField(
              controller: _address,
              label: 'Full address',
              icon: Icons.place_outlined,
              maxLines: 2,
            ),
            Gap.m,
            SbField(controller: _notes, label: 'Notes', maxLines: 3),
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
                  label: Text(_isNew ? 'Create site' : 'Save changes'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Two fields side by side on a wide screen, stacked on a phone.
  Widget _pair(bool wide, Widget a, Widget b) => wide
      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), Gap.m, Expanded(child: b)])
      : Column(children: [a, Gap.m, b]);
}
