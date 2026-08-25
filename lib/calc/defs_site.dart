/// Site operations: labour, machinery, fuel, transport and site overheads.
library;

import 'dart:math' as math;

import 'catalog.dart';
import 'units.dart';

/// Typical daily output per skilled worker, used by the manpower calculators.
const Map<String, List<double>> _output = {
  // work type -> [output per mason/worker per day, helpers per skilled worker]
  'Brickwork (m³)': [1.0, 2],
  'Plaster 12 mm (m²)': [10.0, 1],
  'Tiling (m²)': [9.0, 1],
  'Concreting manual (m³)': [1.5, 3],
  'Painting (m²)': [30.0, 0.5],
  'Excavation manual (m³)': [3.0, 0],
  'Steel fixing (kg)': [250.0, 1],
  'Shuttering (m²)': [8.0, 1],
  'Flooring stone (m²)': [7.0, 1],
  'Waterproofing (m²)': [20.0, 1],
};

final List<CalcDef> calcDefsSite = [
  CalcDef(
    id: 'labour_cost',
    name: 'Labour Cost',
    group: CalcGroup.site,
    blurb: 'Daily wage bill by category, with overtime and contractor margin.',
    formula: 'cost = Σ (workers × rate × days) + overtime',
    tags: const ['labour', 'wage', 'mazdoor', 'mistri', 'per head', 'daily', 'overtime', 'muster'],
    fields: const [
      CalcField('skilled', 'Skilled workers (mistri)', initial: 4, integer: true),
      CalcField('skilledRate', 'Skilled rate per day', unit: '₹', initial: 800),
      CalcField('unskilled', 'Unskilled workers (mazdoor)', initial: 8, integer: true),
      CalcField('unskilledRate', 'Unskilled rate per day', unit: '₹', initial: 500),
      CalcField('female', 'Helpers / other', initial: 0, integer: true, optional: true),
      CalcField('femaleRate', 'Helper rate per day', unit: '₹', initial: 400, optional: true),
      CalcField('days', 'Number of days', initial: 1, integer: true),
      CalcField('otHours', 'Overtime hours per day (total)', initial: 0, optional: true),
      CalcField('otRate', 'Overtime rate per hour', unit: '₹', initial: 90, optional: true),
      CalcField('margin', 'Contractor margin', unit: '%', initial: 0, optional: true),
    ],
    run: (i) {
      final days = i.n('days', 1) <= 0 ? 1.0 : i.n('days', 1);
      final s = i.n('skilled'), sr = i.n('skilledRate');
      final u = i.n('unskilled'), ur = i.n('unskilledRate');
      final f = i.n('female'), fr = i.n('femaleRate');
      final heads = s + u + f;
      if (heads <= 0) return const CalcResult.failed('Enter at least one worker.');
      final perDay = s * sr + u * ur + f * fr;
      final ot = i.n('otHours') * i.n('otRate') * days;
      final base = perDay * days + ot;
      final margin = base * i.n('margin') / 100;
      final total = base + margin;
      return CalcResult([
        CalcRow('Total labour cost', rs(total), emphasis: true),
        CalcRow('Per day', rs(perDay)),
        CalcRow('Total man-days', q(heads * days, 1), note: '${q(days, 0)} day(s) × ${q(heads, 0)} heads'),
        CalcRow('Average per head per day', rs(perDay / heads)),
        if (s > 0) CalcRow('Skilled', rs(s * sr * days), note: '${q(s, 0)} × ${rs(sr)} × ${q(days, 0)}'),
        if (u > 0) CalcRow('Unskilled', rs(u * ur * days), note: '${q(u, 0)} × ${rs(ur)} × ${q(days, 0)}'),
        if (f > 0) CalcRow('Helpers', rs(f * fr * days)),
        if (ot > 0) CalcRow('Overtime', rs(ot)),
        if (margin > 0) CalcRow('Margin @ ${q(i.n('margin'))}%', rs(margin)),
      ]);
    },
  ),
  CalcDef(
    id: 'labour_manpower',
    name: 'Manpower Required',
    group: CalcGroup.site,
    blurb: 'How many workers to finish a quantity of work in the days you have.',
    formula: 'workers = quantity ÷ (daily output × days)',
    tags: const ['manpower', 'productivity', 'output', 'how many workers', 'planning', 'schedule'],
    fields: [
      CalcField.choice('work', 'Work type', options: _output.keys.toList(), initialOption: 'Brickwork (m³)'),
      const CalcField('qty', 'Quantity of work', initial: 50),
      const CalcField('days', 'Days available', initial: 5, integer: true),
      const CalcField('output', 'Override daily output per worker', initial: 0, optional: true),
      const CalcField('skilledRate', 'Skilled rate per day', unit: '₹', initial: 800, optional: true),
      const CalcField('helperRate', 'Helper rate per day', unit: '₹', initial: 500, optional: true),
    ],
    run: (i) {
      final work = i.c('work', 'Brickwork (m³)');
      final spec = _output[work] ?? const [1.0, 1.0];
      final out = i.n('output') > 0 ? i.n('output') : spec[0];
      final qty = i.n('qty');
      final days = i.n('days', 1) <= 0 ? 1.0 : i.n('days', 1);
      if (qty <= 0) return const CalcResult.failed('Enter the quantity of work.');
      final skilled = qty / (out * days);
      final helpers = skilled * spec[1];
      final cost = skilled.ceil() * i.n('skilledRate') * days + helpers.ceil() * i.n('helperRate') * days;
      return CalcResult([
        CalcRow('Skilled workers needed', '${skilled.ceil()} nos', note: q(skilled, 2), emphasis: true),
        CalcRow('Helpers needed', '${helpers.ceil()} nos', note: '${q(spec[1], 1)} per skilled worker'),
        CalcRow('Daily output per worker', q(out, 2), note: work),
        CalcRow('Total man-days (skilled)', q(qty / out, 1)),
        CalcRow('Work per day', q(qty / days, 2)),
        if (cost > 0) CalcRow('Labour cost for the job', rs(cost)),
      ], note: 'Outputs are Indian site averages — override with your own measured productivity.');
    },
  ),
  CalcDef(
    id: 'labour_days_needed',
    name: 'Days to Finish',
    group: CalcGroup.site,
    blurb: 'With the crew you actually have, how long will the work take?',
    formula: 'days = quantity ÷ (workers × daily output)',
    tags: const ['duration', 'days', 'schedule', 'completion', 'crew', 'delay'],
    fields: [
      CalcField.choice('work', 'Work type', options: _output.keys.toList(), initialOption: 'Plaster 12 mm (m²)'),
      const CalcField('qty', 'Quantity of work', initial: 500),
      const CalcField('workers', 'Skilled workers available', initial: 6, integer: true),
      const CalcField('output', 'Override daily output per worker', initial: 0, optional: true),
      const CalcField('efficiency', 'Working efficiency', unit: '%', initial: 85, optional: true),
    ],
    run: (i) {
      final spec = _output[i.c('work', 'Plaster 12 mm (m²)')] ?? const [1.0, 1.0];
      final out = i.n('output') > 0 ? i.n('output') : spec[0];
      final qty = i.n('qty'), workers = i.n('workers');
      if (qty <= 0 || workers <= 0) return const CalcResult.failed('Enter the quantity and the number of workers.');
      final eff = i.n('efficiency', 85) <= 0 ? 100.0 : i.n('efficiency', 85);
      final days = qty / (workers * out * eff / 100);
      return CalcResult([
        CalcRow('Days required', '${days.ceil()} days', note: q(days, 2), emphasis: true),
        CalcRow('Output per day (crew)', q(workers * out * eff / 100, 2)),
        CalcRow('Man-days', q(qty / (out * eff / 100), 1)),
        CalcRow('Efficiency applied', '${q(eff)}%'),
        CalcRow('Calendar weeks (6-day week)', q(days / 6, 2)),
      ]);
    },
  ),
  CalcDef(
    id: 'machine_hire',
    name: 'Machine Hire Cost',
    group: CalcGroup.site,
    blurb: 'Hire charge, fuel and operator for a machine over hours or days.',
    formula: 'cost = hours × rate + fuel + operator',
    tags: const ['jcb', 'excavator', 'mixer', 'machine', 'hire', 'rental', 'hourly', 'operator'],
    fields: [
      CalcField.choice('basis', 'Charged by', options: const ['Hour', 'Day (8 hr)', 'Month'], initialOption: 'Hour'),
      const CalcField('units', 'Number of hours / days / months', initial: 8),
      const CalcField('rate', 'Hire rate per unit', unit: '₹', initial: 900),
      const CalcField('fuelLph', 'Fuel per hour', unit: 'L', initial: 6, optional: true),
      const CalcField('fuelRate', 'Diesel rate per litre', unit: '₹', initial: 92, optional: true),
      const CalcField('operator', 'Operator charge per day', unit: '₹', initial: 0, optional: true),
      const CalcField('mobilise', 'Mobilisation / shifting', unit: '₹', initial: 0, optional: true),
      const CalcField('idle', 'Idle hours (charged, no fuel)', initial: 0, optional: true),
    ],
    run: (i) {
      final basis = i.c('basis', 'Hour');
      final units = i.n('units');
      final rate = i.n('rate');
      if (units <= 0 || rate <= 0) return const CalcResult.failed('Enter the quantity and the hire rate.');
      final hours = switch (basis) {
        'Day (8 hr)' => units * 8,
        'Month' => units * 26 * 8,
        _ => units,
      };
      final workHours = math.max(hours - i.n('idle'), 0.0);
      final hire = units * rate;
      final fuel = workHours * i.n('fuelLph');
      final fuelCost = fuel * i.n('fuelRate');
      final days = hours / 8;
      final opCost = days * i.n('operator');
      final total = hire + fuelCost + opCost + i.n('mobilise');
      return CalcResult([
        CalcRow('Total cost', rs(total), emphasis: true),
        CalcRow('Hire charge', rs(hire), note: '${q(units, 2)} × ${rs(rate)} per ${basis.toLowerCase()}'),
        if (fuel > 0) CalcRow('Diesel', '${q(fuel, 1)} L', note: rs(fuelCost)),
        if (opCost > 0) CalcRow('Operator', rs(opCost), note: '${q(days, 2)} day(s)'),
        if (i.n('mobilise') > 0) CalcRow('Mobilisation', rs(i.n('mobilise'))),
        CalcRow('Effective cost per hour', rs(total / (hours <= 0 ? 1 : hours))),
        CalcRow('Total engine hours', q(hours, 2)),
      ]);
    },
  ),
  CalcDef(
    id: 'fuel_log',
    name: 'Fuel Consumption',
    group: CalcGroup.site,
    blurb: 'Litres per hour, cost per hour and monthly diesel budget.',
    formula: 'L/hr = litres ÷ hours',
    tags: const ['fuel', 'diesel', 'consumption', 'litre per hour', 'mileage', 'dg set', 'budget'],
    fields: const [
      CalcField('litres', 'Fuel filled', unit: 'L', initial: 120),
      CalcField('hours', 'Hours run', initial: 20),
      CalcField('rate', 'Diesel rate per litre', unit: '₹', initial: 92),
      CalcField('planHours', 'Hours planned next month', initial: 200, optional: true),
      CalcField('work', 'Work done in those hours', initial: 0, optional: true),
    ],
    run: (i) {
      final l = i.n('litres'), h = i.n('hours'), r = i.n('rate');
      if (l <= 0 || h <= 0) return const CalcResult.failed('Enter the fuel filled and the hours run.');
      final lph = l / h;
      final rows = <CalcRow>[
        CalcRow('Consumption', '${q(lph, 3)} L per hour', emphasis: true),
        CalcRow('Cost per hour', rs(lph * r)),
        CalcRow('Total fuel cost', rs(l * r)),
        if (i.n('planHours') > 0)
          CalcRow('Next month budget', rs(lph * i.n('planHours') * r),
              note: '${q(lph * i.n('planHours'), 0)} L for ${q(i.n('planHours'), 0)} hr'),
      ];
      if (i.n('work') > 0) {
        rows.add(CalcRow('Fuel per unit of work', '${q(l / i.n('work'), 4)} L'));
        rows.add(CalcRow('Fuel cost per unit of work', rs(l * r / i.n('work'))));
      }
      return CalcResult(rows, note: 'Track this monthly — a rising L/hr is usually the first sign of pilferage.');
    },
  ),
  CalcDef(
    id: 'transport_trips',
    name: 'Material Trips & Cartage',
    group: CalcGroup.site,
    blurb: 'Trips, tonnage and cartage cost for moving material to site.',
    formula: 'trips = quantity ÷ vehicle capacity',
    tags: const ['transport', 'cartage', 'trips', 'tipper', 'truck', 'lead', 'freight', 'brass'],
    fields: [
      const CalcField('qty', 'Quantity to move', initial: 100),
      CalcField.choice('qtyUnit', 'Quantity unit', options: const ['m³', 'cft', 'brass', 'tonne', 'nos'],
          initialOption: 'm³'),
      const CalcField('cap', 'Vehicle capacity (same unit)', initial: 5.5),
      const CalcField('tripRate', 'Rate per trip', unit: '₹', initial: 1500, optional: true),
      const CalcField('lead', 'Lead distance one way', unit: 'km', initial: 0, optional: true),
      const CalcField('kmRate', 'Rate per km (round trip)', unit: '₹', initial: 0, optional: true),
      const CalcField('loading', 'Loading / unloading per trip', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final qty = i.n('qty'), cap = i.n('cap');
      if (qty <= 0 || cap <= 0) return const CalcResult.failed('Enter the quantity and the vehicle capacity.');
      final trips = (qty / cap).ceil();
      final lead = i.n('lead');
      final kmCost = lead > 0 ? trips * lead * 2 * i.n('kmRate') : 0.0;
      final total = trips * (i.n('tripRate') + i.n('loading')) + kmCost;
      final unit = i.c('qtyUnit', 'm³');
      final rows = <CalcRow>[
        CalcRow('Trips required', '$trips trips', note: '${q(qty, 2)} $unit ÷ ${q(cap, 2)} $unit', emphasis: true),
        CalcRow('Last trip load', '${q(qty - (trips - 1) * cap, 2)} $unit'),
        if (unit == 'm³') CalcRow('In brass', q(Units.cumToBrass(qty), 2)),
        if (unit == 'brass') CalcRow('In m³', q(qty * 2.8316846592, 2)),
        if (lead > 0) CalcRow('Total distance', '${q(trips * lead * 2, 1)} km', note: 'round trips'),
      ];
      if (total > 0) {
        rows.add(CalcRow('Cartage cost', rs(total), emphasis: true));
        rows.add(CalcRow('Cost per $unit', rs(total / qty)));
      }
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'site_overhead',
    name: 'Site Overhead per Day',
    group: CalcGroup.site,
    blurb: 'What the site costs you before any work happens — the burn rate.',
    formula: 'daily overhead = monthly fixed ÷ working days',
    tags: const ['overhead', 'burn rate', 'fixed cost', 'staff', 'site office', 'per day cost'],
    fields: const [
      CalcField('staff', 'Monthly staff salary (site)', unit: '₹', initial: 120000),
      CalcField('rentPlant', 'Monthly plant / machinery rent', unit: '₹', initial: 40000, optional: true),
      CalcField('office', 'Site office, water, power', unit: '₹', initial: 15000, optional: true),
      CalcField('security', 'Security & housekeeping', unit: '₹', initial: 20000, optional: true),
      CalcField('misc', 'Other monthly fixed cost', unit: '₹', initial: 10000, optional: true),
      CalcField('workDays', 'Working days per month', initial: 26, integer: true),
      CalcField('revenue', 'Monthly billing / revenue', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final monthly = i.n('staff') + i.n('rentPlant') + i.n('office') + i.n('security') + i.n('misc');
      if (monthly <= 0) return const CalcResult.failed('Enter at least one monthly cost.');
      final days = i.n('workDays', 26) <= 0 ? 26.0 : i.n('workDays', 26);
      final rev = i.n('revenue');
      final rows = <CalcRow>[
        CalcRow('Overhead per day', rs(monthly / days), emphasis: true),
        CalcRow('Monthly overhead', rs(monthly)),
        CalcRow('Per hour (8 hr day)', rs(monthly / days / 8)),
      ];
      if (rev > 0) {
        rows.add(CalcRow('Overhead as % of revenue', '${q(monthly / rev * 100, 2)}%'));
        rows.add(CalcRow('Revenue needed per day to break even', rs(monthly / days),
            note: 'before direct costs'));
      }
      rows.add(CalcRow('Cost of a 1-day delay', rs(monthly / days),
          note: 'every idle day burns this much'));
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'progress_forecast',
    name: 'Progress & Completion Forecast',
    group: CalcGroup.site,
    blurb: 'Where the site will land, based on the rate it has actually achieved.',
    formula: 'forecast days = elapsed × 100 ÷ progress %',
    tags: const ['progress', 'forecast', 'completion date', 'delay', 'schedule', 'run rate', 's-curve'],
    fields: const [
      CalcField('progress', 'Work completed', unit: '%', initial: 40),
      CalcField('elapsed', 'Days elapsed', initial: 90, integer: true),
      CalcField('planned', 'Planned total days', initial: 180, integer: true),
      CalcField('dailyCost', 'Overhead per day', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final p = i.n('progress'), e = i.n('elapsed'), plan = i.n('planned');
      if (p <= 0 || e <= 0) return const CalcResult.failed('Enter the progress percentage and days elapsed.');
      if (p > 100) return const CalcResult.failed('Progress cannot exceed 100%.');
      final rate = p / e;
      final forecast = 100 / rate;
      final remaining = forecast - e;
      final slip = plan > 0 ? forecast - plan : 0.0;
      final plannedPct = plan > 0 ? e / plan * 100 : 0.0;
      final rows = <CalcRow>[
        CalcRow('Forecast total duration', '${forecast.ceil()} days', emphasis: true),
        CalcRow('Days remaining', '${remaining.ceil()} days'),
        CalcRow('Achieved rate', '${q(rate, 3)}% per day'),
        if (plan > 0) CalcRow('Rate needed to hit plan', '${q((100 - p) / math.max(plan - e, 1), 3)}% per day'),
        if (plan > 0) CalcRow('Planned progress by now', '${q(plannedPct, 1)}%',
            note: p >= plannedPct ? 'Ahead of plan' : 'Behind plan by ${q(plannedPct - p, 1)}%'),
        if (plan > 0) CalcRow(slip > 0 ? 'Forecast delay' : 'Forecast early finish',
            '${slip.abs().ceil()} days', note: slip > 0 ? 'Slipping' : 'On or ahead of schedule'),
      ];
      if (i.n('dailyCost') > 0 && slip > 0) {
        rows.add(CalcRow('Cost of forecast delay', rs(slip * i.n('dailyCost')), emphasis: true));
      }
      return CalcResult(rows, note: 'Assumes the site keeps working at the rate it has achieved so far.');
    },
  ),

  // ---- industrial & utility ----------------------------------------------
  CalcDef(
    id: 'dg_set_sizing',
    name: 'DG Set Sizing & Fuel',
    group: CalcGroup.industrial,
    blurb: 'Generator kVA for a site load, plus diesel burn and cost.',
    formula: 'kVA = kW ÷ power factor ÷ efficiency',
    tags: const ['dg set', 'generator', 'kva', 'diesel', 'power', 'load', 'site electricity'],
    fields: const [
      CalcField('load', 'Connected load', unit: 'kW', initial: 40),
      CalcField('diversity', 'Diversity factor', unit: '%', initial: 75),
      CalcField('pf', 'Power factor', initial: 0.8),
      CalcField('spare', 'Spare capacity', unit: '%', initial: 20),
      CalcField('hours', 'Running hours per day', initial: 8, optional: true),
      CalcField('rate', 'Diesel rate per litre', unit: '₹', initial: 92, optional: true),
    ],
    run: (i) {
      final load = i.n('load');
      if (load <= 0) return const CalcResult.failed('Enter the connected load in kW.');
      final div = i.n('diversity', 75) <= 0 ? 100.0 : i.n('diversity', 75);
      final pf = i.n('pf', 0.8) <= 0 ? 0.8 : i.n('pf', 0.8);
      final running = load * div / 100;
      final kva = running / pf * (1 + i.n('spare') / 100);
      // Rule of thumb: a DG burns ~0.25 L per kWh at 75% load.
      final lph = running * 0.25;
      final hours = i.n('hours');
      final rows = <CalcRow>[
        CalcRow('DG set required', '${q(kva, 1)} kVA', note: 'pick the next standard rating up', emphasis: true),
        CalcRow('Running load', '${q(running, 2)} kW', note: '${q(div)}% diversity'),
        CalcRow('Standard rating to order', '${_nextKva(kva)} kVA'),
        CalcRow('Fuel burn', '${q(lph, 2)} L per hour'),
      ];
      if (hours > 0) {
        final daily = lph * hours;
        rows.add(CalcRow('Diesel per day', '${q(daily, 1)} L'));
        if (i.n('rate') > 0) {
          rows.add(CalcRow('Fuel cost per day', rs(daily * i.n('rate'))));
          rows.add(CalcRow('Fuel cost per month (26 d)', rs(daily * i.n('rate') * 26)));
          rows.add(CalcRow('Cost per unit generated', rs(lph * i.n('rate') / math.max(running, 0.001))));
        }
      }
      return CalcResult(rows, note: 'Confirm against the manufacturer curve — burn varies with load factor.');
    },
  ),
  CalcDef(
    id: 'cable_current',
    name: 'Cable Current & Sizing',
    group: CalcGroup.industrial,
    blurb: 'Full-load current and a first-cut copper cable size for a load.',
    formula: '3-phase I = kW × 1000 ÷ (√3 × V × pf)',
    tags: const ['cable', 'current', 'amps', 'sizing', 'electrical', 'three phase', 'sqmm', 'load'],
    fields: [
      const CalcField('kw', 'Load', unit: 'kW', initial: 30),
      CalcField.choice('phase', 'Supply', options: const ['Three phase 415 V', 'Single phase 230 V'],
          initialOption: 'Three phase 415 V'),
      const CalcField('pf', 'Power factor', initial: 0.85),
      const CalcField('length', 'Cable run length', unit: 'm', initial: 60, optional: true),
      const CalcField('dropLimit', 'Allowed voltage drop', unit: '%', initial: 3, optional: true),
    ],
    run: (i) {
      final kw = i.n('kw');
      if (kw <= 0) return const CalcResult.failed('Enter the load in kW.');
      final three = i.c('phase', 'Three phase 415 V').startsWith('Three');
      final v = three ? 415.0 : 230.0;
      final pf = i.n('pf', 0.85) <= 0 ? 0.85 : i.n('pf', 0.85);
      final amps = three ? kw * 1000 / (math.sqrt(3) * v * pf) : kw * 1000 / (v * pf);
      final design = amps * 1.25;
      final size = _cableSize(design);
      final rows = <CalcRow>[
        CalcRow('Full-load current', '${q(amps, 2)} A', emphasis: true),
        CalcRow('Design current (×1.25)', '${q(design, 2)} A'),
        CalcRow('Suggested copper cable', '$size mm²', note: 'PVC, 3½ core, in air'),
        CalcRow('Breaker rating', '${_breaker(design)} A'),
        CalcRow('kVA', q(kw / pf, 2)),
      ];
      final len = i.n('length');
      if (len > 0) {
        // Copper resistivity 0.0175 Ω·mm²/m; 3-phase drop = √3 I R L / A
        final area = double.tryParse(size) ?? 16;
        final drop = (three ? math.sqrt(3) : 2) * amps * 0.0175 * len / area;
        final pct = drop / v * 100;
        final limit = i.n('dropLimit', 3);
        rows.add(CalcRow('Voltage drop', '${q(drop, 2)} V', note: '${q(pct, 2)}% of ${q(v, 0)} V'));
        rows.add(CalcRow('Within ${q(limit)}% limit?', pct <= limit ? 'Yes' : 'No — increase the cable size'));
      }
      return CalcResult(rows, note: 'A first-cut size only. A licensed electrical engineer must sign the final design.');
    },
  ),
  CalcDef(
    id: 'pump_power',
    name: 'Pump Power & Dewatering',
    group: CalcGroup.industrial,
    blurb: 'Motor kW for a flow and head, and time to dewater a pit.',
    formula: 'kW = ρ g Q H ÷ (1000 × efficiency)',
    tags: const ['pump', 'dewatering', 'head', 'flow', 'lpm', 'motor', 'hp', 'borewell'],
    fields: const [
      CalcField('flow', 'Flow required', unit: 'L/min', initial: 600),
      CalcField('head', 'Total head', unit: 'm', initial: 25),
      CalcField('eff', 'Pump + motor efficiency', unit: '%', initial: 60),
      CalcField('pitVol', 'Water volume to remove', unit: 'm³', initial: 0, optional: true),
      CalcField('unitRate', 'Electricity rate per unit', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final q1 = i.n('flow'), h = i.n('head');
      if (q1 <= 0 || h <= 0) return const CalcResult.failed('Enter the flow and the head.');
      final eff = i.n('eff', 60) <= 0 ? 60.0 : i.n('eff', 60);
      final qcms = q1 / 60000; // L/min -> m³/s
      final kw = 1000 * 9.81 * qcms * h / (1000 * eff / 100);
      final rows = <CalcRow>[
        CalcRow('Motor power', '${q(kw, 3)} kW', note: '${q(kw / 0.7457, 2)} HP', emphasis: true),
        CalcRow('Order rating', '${_nextHp(kw / 0.7457)} HP'),
        CalcRow('Flow', '${q(q1, 0)} L/min', note: '${q(q1 * 60 / 1000, 2)} m³/hr'),
        CalcRow('Hydraulic power', '${q(1000 * 9.81 * qcms * h / 1000, 3)} kW'),
      ];
      final vol = i.n('pitVol');
      if (vol > 0) {
        final hours = vol * 1000 / q1 / 60;
        rows.add(CalcRow('Time to dewater', '${q(hours, 2)} hr', note: '${q(hours * 60, 0)} min'));
        if (i.n('unitRate') > 0) {
          rows.add(CalcRow('Electricity cost', rs(kw * hours * i.n('unitRate'))));
        }
      }
      return CalcResult(rows, note: 'Total head = static lift + friction loss + delivery pressure.');
    },
  ),
  CalcDef(
    id: 'scaffolding',
    name: 'Scaffolding',
    group: CalcGroup.industrial,
    blurb: 'Standards, ledgers, planks and hire cost for a facade area.',
    formula: 'bays = length ÷ bay width, lifts = height ÷ lift height',
    tags: const ['scaffolding', 'staging', 'facade', 'lift', 'bay', 'standards', 'ledger', 'hire'],
    fields: const [
      CalcField('len', 'Facade length', unit: 'm', initial: 30),
      CalcField('ht', 'Height', unit: 'm', initial: 12),
      CalcField('bay', 'Bay width', unit: 'm', initial: 1.8),
      CalcField('lift', 'Lift height', unit: 'm', initial: 2),
      CalcField('rate', 'Hire rate per m² per month', unit: '₹', initial: 0, optional: true),
      CalcField('months', 'Months required', initial: 2, optional: true),
    ],
    run: (i) {
      final len = i.n('len'), ht = i.n('ht');
      final bay = i.n('bay', 1.8) <= 0 ? 1.8 : i.n('bay', 1.8);
      final lift = i.n('lift', 2) <= 0 ? 2.0 : i.n('lift', 2);
      if (len <= 0 || ht <= 0) return const CalcResult.failed('Enter the facade length and height.');
      final bays = (len / bay).ceil();
      final lifts = (ht / lift).ceil();
      final area = len * ht;
      final standards = (bays + 1) * 2;
      final rows = <CalcRow>[
        CalcRow('Scaffold area', '${q(area, 2)} m²', note: '${q(Units.sqmToSqft(area), 0)} ft²', emphasis: true),
        CalcRow('Bays × lifts', '$bays × $lifts'),
        CalcRow('Standards (verticals)', '$standards nos', note: '${q(ht, 1)} m each, 2 rows'),
        CalcRow('Ledgers', '${bays * lifts * 2} nos'),
        CalcRow('Transoms', '${(bays + 1) * lifts} nos'),
        CalcRow('Planks (per working lift)', '${(len / 2.4).ceil() * 3} nos'),
        CalcRow('Couplers (approx.)', '${(standards * lifts * 3)} nos'),
        CalcRow('Base plates', '$standards nos'),
      ];
      final months = i.n('months', 1) <= 0 ? 1.0 : i.n('months', 1);
      if (i.n('rate') > 0) {
        rows.add(CalcRow('Hire cost', rs(area * i.n('rate') * months),
            note: '${q(months, 1)} month(s)', emphasis: true));
      }
      return CalcResult(rows, note: 'Tie the scaffold to the structure every 4 m vertically and horizontally.');
    },
  ),
  CalcDef(
    id: 'welding_consumable',
    name: 'Welding Consumables',
    group: CalcGroup.industrial,
    blurb: 'Electrodes and power for a length of fillet or butt weld.',
    formula: 'weight = weld area × length × 7850, plus 45% loss',
    tags: const ['welding', 'electrode', 'rod', 'fillet', 'fabrication', 'consumable', 'steel structure'],
    fields: [
      CalcField.choice('type', 'Weld type', options: const ['Fillet weld', 'Butt weld (V groove)'],
          initialOption: 'Fillet weld'),
      const CalcField('size', 'Weld size / plate thickness', unit: 'mm', initial: 6),
      const CalcField('len', 'Total weld length', unit: 'm', initial: 100),
      const CalcField('rodDia', 'Electrode diameter', unit: 'mm', initial: 3.15, optional: true),
      const CalcField('rate', 'Electrode rate per kg', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final s = i.n('size'), len = i.n('len');
      if (s <= 0 || len <= 0) return const CalcResult.failed('Enter the weld size and length.');
      final fillet = i.c('type', 'Fillet weld') == 'Fillet weld';
      // mm² of deposited metal per mm of weld
      final areaMm2 = fillet ? 0.5 * s * s * 1.1 : s * s * 0.75;
      final depositKg = areaMm2 * 1e-6 * len * 7850;
      final electrodeKg = depositKg * 1.45; // 45% for stub loss, spatter, flux
      final rodDia = i.n('rodDia', 3.15) <= 0 ? 3.15 : i.n('rodDia', 3.15);
      // A 350 mm rod of dia d weighs roughly its core plus 45% coating.
      final perRodKg = kPi * math.pow(rodDia / 2000, 2).toDouble() * 0.35 * 7850 * 1.45;
      final rows = <CalcRow>[
        CalcRow('Electrodes required', '${q(electrodeKg, 2)} kg', emphasis: true),
        CalcRow('Number of rods', '${(electrodeKg / math.max(perRodKg, 1e-6)).ceil()} nos',
            note: '${q(rodDia, 2)} mm × 350 mm'),
        CalcRow('Deposited metal', '${q(depositKg, 3)} kg'),
        CalcRow('Weld length', '${q(len, 1)} m'),
        CalcRow('Consumption per metre', '${q(electrodeKg / len, 4)} kg/m'),
      ];
      if (i.n('rate') > 0) rows.add(CalcRow('Electrode cost', rs(electrodeKg * i.n('rate'))));
      return CalcResult(rows, note: 'Includes 45% allowance for stub ends, spatter and flux coating.');
    },
  ),
  CalcDef(
    id: 'road_layer',
    name: 'Road Layer Quantities',
    group: CalcGroup.industrial,
    blurb: 'GSB, WMM, DBM or BC quantity and tonnage for a road stretch.',
    formula: 'volume = length × width × compacted thickness',
    tags: const ['road', 'gsb', 'wmm', 'dbm', 'bc', 'bitumen', 'pavement', 'layer', 'tonne'],
    fields: [
      const CalcField('len', 'Road length', unit: 'm', initial: 1000),
      const CalcField('width', 'Carriageway width', unit: 'm', initial: 7),
      CalcField.choice('layer', 'Layer', options: const [
        'GSB 200 mm',
        'WMM 250 mm',
        'WBM 75 mm',
        'DBM 50 mm',
        'BC 40 mm',
        'Custom',
      ], initialOption: 'GSB 200 mm'),
      const CalcField('thk', 'Custom thickness', unit: 'mm', initial: 0, optional: true),
      const CalcField('rate', 'Rate per m³', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final len = i.n('len'), w = i.n('width');
      if (len <= 0 || w <= 0) return const CalcResult.failed('Enter the road length and width.');
      final layer = i.c('layer', 'GSB 200 mm');
      final t = layer == 'Custom'
          ? i.n('thk') / 1000
          : (double.tryParse(layer.split(' ')[1]) ?? 200) / 1000;
      if (t <= 0) return const CalcResult.failed('Enter the layer thickness.');
      // Loose/compacted density per layer type, kg/m³.
      final density = switch (layer) {
        'DBM 50 mm' => 2400.0,
        'BC 40 mm' => 2450.0,
        'WMM 250 mm' => 2200.0,
        'WBM 75 mm' => 2100.0,
        _ => 2000.0,
      };
      final vol = len * w * t;
      final rows = <CalcRow>[
        CalcRow('Compacted volume', '${q(vol, 2)} m³', note: '${q(Units.cumToBrass(vol), 1)} brass', emphasis: true),
        CalcRow('Area', '${q(len * w, 1)} m²', note: '${q(len * w / 10000, 3)} hectare'),
        CalcRow('Weight', '${q(vol * density / 1000, 2)} tonne', note: '${q(density, 0)} kg/m³'),
        CalcRow('Loose volume (×1.25)', '${q(vol * 1.25, 2)} m³'),
        CalcRow('Tipper trips (5.5 m³)', '${(vol * 1.25 / 5.5).ceil()} trips'),
      ];
      if (layer.startsWith('DBM') || layer.startsWith('BC')) {
        final bitPct = layer.startsWith('BC') ? 5.5 : 4.5;
        rows.add(CalcRow('Bitumen @ ${q(bitPct, 1)}%',
            '${q(vol * density / 1000 * bitPct / 100, 3)} tonne'));
      }
      if (i.n('rate') > 0) rows.add(CalcRow('Cost', rs(vol * i.n('rate')), emphasis: true));
      return CalcResult(rows);
    },
  ),
];

/// Next standard DG rating at or above [kva].
String _nextKva(double kva) {
  const std = [15, 20, 25, 30, 40, 50, 62.5, 75, 100, 125, 160, 200, 250, 320, 400, 500, 630, 750, 1000];
  for (final s in std) {
    if (s >= kva) return q(s);
  }
  return q(kva.ceilToDouble());
}

/// Next standard motor rating at or above [hp].
String _nextHp(double hp) {
  const std = [0.5, 1, 1.5, 2, 3, 5, 7.5, 10, 12.5, 15, 20, 25, 30, 40, 50, 60, 75, 100];
  for (final s in std) {
    if (s >= hp) return q(s);
  }
  return q(hp.ceilToDouble());
}

/// First copper cable size whose current rating covers [amps].
String _cableSize(double amps) {
  // (size mm², approximate current rating in air for PVC copper)
  const table = [
    (1.5, 15.0),
    (2.5, 21.0),
    (4.0, 28.0),
    (6.0, 36.0),
    (10.0, 50.0),
    (16.0, 68.0),
    (25.0, 89.0),
    (35.0, 110.0),
    (50.0, 134.0),
    (70.0, 171.0),
    (95.0, 207.0),
    (120.0, 239.0),
    (150.0, 275.0),
    (185.0, 314.0),
    (240.0, 370.0),
    (300.0, 426.0),
  ];
  for (final e in table) {
    if (e.$2 >= amps) return q(e.$1);
  }
  return '400+';
}

/// Next standard MCB / MCCB rating.
String _breaker(double amps) {
  const std = [6, 10, 16, 20, 25, 32, 40, 50, 63, 80, 100, 125, 160, 200, 250, 320, 400, 630];
  for (final s in std) {
    if (s >= amps) return '$s';
  }
  return '${amps.ceil()}';
}
