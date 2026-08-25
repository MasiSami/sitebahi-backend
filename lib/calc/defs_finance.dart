/// Money, rate-analysis and billing calculators.
///
/// These are the numbers a site owner argues about: what a unit of work really
/// costs, what survives the deductions on an RA bill, and what an EMI or a
/// delayed payment is quietly costing every month.
library;

import 'dart:math' as math;

import 'catalog.dart';

final List<CalcDef> calcDefsFinance = [
  CalcDef(
    id: 'rate_analysis',
    name: 'Rate Analysis (per unit)',
    group: CalcGroup.finance,
    blurb: 'Build a quotable rate per unit from material, labour, machinery, overhead and profit.',
    formula: 'rate = (material + labour + machinery + sundries) × (1 + overhead%) × (1 + profit%) ÷ quantity',
    tags: const ['rate analysis', 'per unit rate', 'quotation', 'tender', 'overhead', 'profit', 'sundries', 'cost'],
    fields: const [
      CalcField('qty', 'Quantity of work analysed', initial: 10),
      CalcField('material', 'Material cost for that quantity', unit: '₹', initial: 45000),
      CalcField('labour', 'Labour cost', unit: '₹', initial: 12000),
      CalcField('machinery', 'Machinery / plant cost', unit: '₹', initial: 3000, optional: true),
      CalcField('sundries', 'Water, scaffolding, sundries', unit: '₹', initial: 1500, optional: true),
      CalcField('wastage', 'Material wastage', unit: '%', initial: 3, optional: true),
      CalcField('overhead', 'Site overhead', unit: '%', initial: 8, optional: true),
      CalcField('profit', 'Contractor profit', unit: '%', initial: 12, optional: true),
      CalcField('gst', 'GST on the quote', unit: '%', initial: 18, optional: true),
    ],
    run: (i) {
      final qty = i.n('qty');
      if (qty <= 0) return const CalcResult.failed('Enter the quantity of work being analysed.');
      final mat = i.n('material') * (1 + i.n('wastage') / 100);
      final direct = mat + i.n('labour') + i.n('machinery') + i.n('sundries');
      if (direct <= 0) return const CalcResult.failed('Enter at least one cost — material or labour.');
      final withOh = direct * (1 + i.n('overhead') / 100);
      final withProfit = withOh * (1 + i.n('profit') / 100);
      final gst = withProfit * i.n('gst') / 100;
      return CalcResult([
        CalcRow('Rate per unit', rs(withProfit / qty), note: 'before GST', emphasis: true),
        if (gst > 0) CalcRow('Rate per unit with GST', rs((withProfit + gst) / qty)),
        CalcRow('Direct cost', rs(direct), note: '${rs(direct / qty)} per unit'),
        CalcRow('Material with ${q(i.n('wastage'))}% wastage', rs(mat)),
        CalcRow('Labour', rs(i.n('labour')), note: '${q(i.n('labour') / direct * 100, 1)}% of direct cost'),
        if (i.n('machinery') > 0) CalcRow('Machinery', rs(i.n('machinery'))),
        if (i.n('sundries') > 0) CalcRow('Sundries', rs(i.n('sundries'))),
        CalcRow('Overhead ${q(i.n('overhead'))}%', rs(withOh - direct)),
        CalcRow('Profit ${q(i.n('profit'))}%', rs(withProfit - withOh)),
        CalcRow('Quoted total for ${q(qty)} units', rs(withProfit)),
        if (gst > 0) CalcRow('GST ${q(i.n('gst'))}%', rs(gst), note: 'total ${rs(withProfit + gst)}'),
        CalcRow('Break-even rate', rs(direct / qty), note: 'below this you lose money on every unit'),
      ]);
    },
  ),
  CalcDef(
    id: 'profit_margin',
    name: 'Profit, Margin & Markup',
    group: CalcGroup.finance,
    blurb: 'Cost against selling price: profit, margin, markup and the loss threshold.',
    formula: 'margin % = profit ÷ selling;  markup % = profit ÷ cost',
    tags: const ['profit', 'margin', 'markup', 'selling price', 'loss', 'gross profit', 'percentage'],
    fields: const [
      CalcField('cost', 'Total cost', unit: '₹', initial: 2500000),
      CalcField('sell', 'Selling / contract price', unit: '₹', initial: 3000000),
      CalcField('extra', 'Extra work billed', unit: '₹', initial: 0, optional: true),
      CalcField('deduct', 'Deductions & penalties', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final cost = i.n('cost');
      final sell = i.n('sell') + i.n('extra') - i.n('deduct');
      if (cost <= 0 || i.n('sell') <= 0) return const CalcResult.failed('Enter the cost and the selling price.');
      if (sell <= 0) return const CalcResult.failed('Deductions wipe out the whole bill — check the figures.');
      final profit = sell - cost;
      final margin = profit / sell * 100;
      final markup = profit / cost * 100;
      return CalcResult([
        CalcRow(profit >= 0 ? 'Profit' : 'Loss', rs(profit.abs()), emphasis: true),
        CalcRow('Net receivable', rs(sell),
            note: i.n('extra') > 0 || i.n('deduct') > 0 ? 'after extras and deductions' : null),
        CalcRow('Margin on selling price', '${q(margin, 2)}%'),
        CalcRow('Markup on cost', '${q(markup, 2)}%'),
        CalcRow('Cost as % of price', '${q(cost / sell * 100, 2)}%'),
        CalcRow('Price for a 10% margin', rs(cost / 0.90)),
        CalcRow('Price for a 15% margin', rs(cost / 0.85)),
        CalcRow('Price for a 20% margin', rs(cost / 0.80)),
        CalcRow('Loss starts below', rs(cost)),
      ], note: profit < 0 ? 'This job is running at a loss — the price is below cost.' : null);
    },
  ),
  CalcDef(
    id: 'markup_price',
    name: 'Price from Target Margin',
    group: CalcGroup.finance,
    blurb: 'What to quote so the margin survives discount, GST and a cost overrun.',
    formula: 'price = cost ÷ (1 − margin%)',
    tags: const ['quote', 'target margin', 'discount', 'price', 'gst inclusive', 'overrun', 'bargain'],
    fields: const [
      CalcField('cost', 'Your cost', unit: '₹', initial: 100000),
      CalcField('margin', 'Target margin', unit: '%', initial: 15),
      CalcField('discount', 'Discount you expect to give', unit: '%', initial: 5, optional: true),
      CalcField('overrun', 'Cost overrun cushion', unit: '%', initial: 5, optional: true),
      CalcField('gst', 'GST', unit: '%', initial: 18, optional: true),
    ],
    run: (i) {
      final cost = i.n('cost');
      final m = i.n('margin');
      if (cost <= 0) return const CalcResult.failed('Enter your cost.');
      if (m >= 100) return const CalcResult.failed('Margin must be below 100%.');
      final cushioned = cost * (1 + i.n('overrun') / 100);
      final base = cushioned / (1 - m / 100);
      final disc = i.n('discount');
      final listed = disc > 0 && disc < 100 ? base / (1 - disc / 100) : base;
      final gst = listed * i.n('gst') / 100;
      return CalcResult([
        CalcRow('Quote this price', rs(listed), note: 'before GST', emphasis: true),
        if (gst > 0) CalcRow('With GST ${q(i.n('gst'))}%', rs(listed + gst)),
        if (disc > 0) CalcRow('After ${q(disc)}% discount', rs(base), note: 'still holds the margin'),
        CalcRow('Cost with ${q(i.n('overrun'))}% cushion', rs(cushioned)),
        CalcRow('Profit at the quoted price', rs(base - cost)),
        CalcRow('Actual margin realised', '${q((base - cost) / base * 100, 2)}%'),
        CalcRow('Lowest price you can accept', rs(cushioned), note: 'zero profit'),
      ]);
    },
  ),
  CalcDef(
    id: 'ra_bill_net',
    name: 'RA Bill Net Payable',
    group: CalcGroup.finance,
    blurb: 'Gross bill through every deduction to the amount that actually reaches the bank.',
    formula: 'net = gross + GST − retention − TDS − GST TDS − advance − LD − other',
    tags: const ['ra bill', 'running account', 'net payable', 'retention', 'tds', 'deduction', 'ld', 'advance recovery'],
    fields: const [
      CalcField('gross', 'Gross work value this bill', unit: '₹', initial: 1000000),
      CalcField('previous', 'Value billed up to last bill', unit: '₹', initial: 0, optional: true),
      CalcField('gst', 'GST', unit: '%', initial: 18, optional: true),
      CalcField('retention', 'Retention / security', unit: '%', initial: 5, optional: true),
      CalcField('tds', 'Income tax TDS', unit: '%', initial: 2, optional: true),
      CalcField('gstTds', 'GST TDS / TCS', unit: '%', initial: 2, optional: true),
      CalcField('advance', 'Advance recovery this bill', unit: '₹', initial: 0, optional: true),
      CalcField('ld', 'Liquidated damages / penalty', unit: '₹', initial: 0, optional: true),
      CalcField('other', 'Other recoveries (water, power, material)', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final gross = i.n('gross');
      if (gross <= 0) return const CalcResult.failed('Enter the gross work value for this bill.');
      final gst = gross * i.n('gst') / 100;
      final retention = gross * i.n('retention') / 100;
      final tds = gross * i.n('tds') / 100;
      final gstTds = gross * i.n('gstTds') / 100;
      final adv = i.n('advance'), ld = i.n('ld'), other = i.n('other');
      final deductions = retention + tds + gstTds + adv + ld + other;
      final net = gross + gst - deductions;
      final prev = i.n('previous');
      return CalcResult([
        CalcRow('Net payable', rs(net), emphasis: true),
        CalcRow('Gross work value', rs(gross)),
        if (gst > 0) CalcRow('GST ${q(i.n('gst'))}%', rs(gst), note: 'billed amount ${rs(gross + gst)}'),
        if (retention > 0) CalcRow('Retention ${q(i.n('retention'))}%', '− ${rs(retention)}', note: 'released after defect liability'),
        if (tds > 0) CalcRow('Income tax TDS ${q(i.n('tds'))}%', '− ${rs(tds)}'),
        if (gstTds > 0) CalcRow('GST TDS ${q(i.n('gstTds'))}%', '− ${rs(gstTds)}'),
        if (adv > 0) CalcRow('Advance recovery', '− ${rs(adv)}'),
        if (ld > 0) CalcRow('Liquidated damages', '− ${rs(ld)}'),
        if (other > 0) CalcRow('Other recoveries', '− ${rs(other)}'),
        CalcRow('Total deductions', '− ${rs(deductions)}', note: '${q(deductions / gross * 100, 2)}% of gross'),
        if (prev > 0) CalcRow('Cumulative work value', rs(prev + gross)),
        CalcRow('Recoverable later', rs(retention), note: 'retention is yours once released'),
        CalcRow('Effective realisation', '${q(net / gross * 100, 2)}% of gross'),
      ]);
    },
  ),
  CalcDef(
    id: 'gst_tds_bill',
    name: 'GST & TDS on a Bill',
    group: CalcGroup.finance,
    blurb: 'Split a bill into taxable value, CGST/SGST or IGST, and the TDS you must hold.',
    formula: 'taxable = inclusive ÷ (1 + rate);  CGST = SGST = GST ÷ 2',
    tags: const ['gst', 'cgst', 'sgst', 'igst', 'tds', 'tax invoice', 'inclusive', 'exclusive', 'hsn'],
    fields: [
      const CalcField('amount', 'Amount', unit: '₹', initial: 118000),
      CalcField.choice('mode', 'The amount entered is', options: const ['GST exclusive', 'GST inclusive'],
          initialOption: 'GST inclusive'),
      CalcField.choice('rate', 'GST rate', options: const ['0', '5', '12', '18', '28'], initialOption: '18'),
      CalcField.choice('supply', 'Supply type', options: const ['Within state (CGST + SGST)', 'Interstate (IGST)'],
          initialOption: 'Within state (CGST + SGST)'),
      const CalcField('tds', 'Income tax TDS on taxable value', unit: '%', initial: 2, optional: true),
      const CalcField('gstTds', 'GST TDS (2% for govt contracts)', unit: '%', initial: 0, optional: true),
    ],
    run: (i) {
      final amt = i.n('amount');
      if (amt <= 0) return const CalcResult.failed('Enter the bill amount.');
      final rate = double.tryParse(i.c('rate', '18')) ?? 18;
      final inclusive = i.c('mode', 'GST inclusive') == 'GST inclusive';
      final taxable = inclusive ? amt / (1 + rate / 100) : amt;
      final gst = taxable * rate / 100;
      final total = taxable + gst;
      final igst = i.c('supply', '').startsWith('Interstate');
      final tds = taxable * i.n('tds') / 100;
      final gstTds = taxable * i.n('gstTds') / 100;
      return CalcResult([
        CalcRow('Taxable value', rs(taxable), emphasis: true),
        CalcRow('Invoice total', rs(total)),
        if (igst) CalcRow('IGST ${q(rate)}%', rs(gst)),
        if (!igst) CalcRow('CGST ${q(rate / 2, 2)}%', rs(gst / 2)),
        if (!igst) CalcRow('SGST ${q(rate / 2, 2)}%', rs(gst / 2)),
        if (tds > 0) CalcRow('TDS to deduct ${q(i.n('tds'))}%', rs(tds)),
        if (gstTds > 0) CalcRow('GST TDS ${q(i.n('gstTds'))}%', rs(gstTds)),
        CalcRow('Net payment to party', rs(total - tds - gstTds)),
        CalcRow('Input tax credit available', rs(gst), note: 'if the supplier files the return'),
      ], note: 'TDS under section 194C is 1% for individuals/HUF and 2% for others, on the value excluding GST.');
    },
  ),
  CalcDef(
    id: 'emi_loan',
    name: 'EMI & Loan Cost',
    group: CalcGroup.finance,
    blurb: 'EMI, total interest and what a part-payment or a shorter tenure saves.',
    formula: 'EMI = P·r·(1+r)^n ÷ ((1+r)^n − 1)',
    tags: const ['emi', 'loan', 'interest', 'tenure', 'machinery loan', 'finance', 'part payment', 'amortisation'],
    fields: const [
      CalcField('p', 'Loan amount', unit: '₹', initial: 1500000),
      CalcField('rate', 'Interest rate per year', unit: '%', initial: 11),
      CalcField('years', 'Tenure', unit: 'years', initial: 5),
      CalcField('down', 'Down payment already paid', unit: '₹', initial: 0, optional: true),
      CalcField('processing', 'Processing fee', unit: '%', initial: 1, optional: true),
    ],
    run: (i) {
      final p = i.n('p'), annual = i.n('rate'), years = i.n('years');
      if (p <= 0 || years <= 0) return const CalcResult.failed('Enter the loan amount and the tenure.');
      final n = years * 12;
      final r = annual / 12 / 100;
      final emi = r <= 0 ? p / n : p * r * math.pow(1 + r, n) / (math.pow(1 + r, n) - 1);
      final totalPaid = emi * n;
      final interest = totalPaid - p;
      final fee = p * i.n('processing') / 100;
      // A one-year shorter tenure, for comparison.
      final n2 = (years - 1) * 12;
      final emi2 = n2 > 0 ? (r <= 0 ? p / n2 : p * r * math.pow(1 + r, n2) / (math.pow(1 + r, n2) - 1)) : 0.0;
      return CalcResult([
        CalcRow('Monthly EMI', rs(emi.toDouble()), emphasis: true),
        CalcRow('Total interest', rs(interest.toDouble()),
            note: '${q(interest / p * 100, 1)}% of the principal'),
        CalcRow('Total repayment', rs(totalPaid.toDouble()), note: '${q(n, 0)} instalments'),
        if (fee > 0) CalcRow('Processing fee', rs(fee), note: 'all-in cost ${rs(totalPaid + fee)}'),
        CalcRow('First EMI interest part', rs(p * r), note: 'principal part ${rs(emi - p * r)}'),
        if (i.n('down') > 0) CalcRow('Total outgo with down payment', rs(totalPaid + fee + i.n('down'))),
        if (emi2 > 0) CalcRow('EMI if ${q(years - 1, 0)} years', rs(emi2.toDouble()),
            note: 'saves ${rs(totalPaid - emi2 * n2)} in interest'),
        CalcRow('Yearly outgo', rs(emi.toDouble() * 12)),
        CalcRow('Income needed', rs(emi.toDouble() / 0.45), note: 'EMI kept under 45% of monthly income'),
      ]);
    },
  ),
  CalcDef(
    id: 'interest_delay',
    name: 'Interest on Delayed Payment',
    group: CalcGroup.finance,
    blurb: 'What an outstanding amount costs you while the client sits on it.',
    formula: 'simple: P·r·days ÷ 36500;  compound monthly: P((1+r/12)^m − 1)',
    tags: const ['outstanding', 'delayed payment', 'interest', 'overdue', 'msmed', 'working capital', 'penalty'],
    fields: [
      const CalcField('amount', 'Outstanding amount', unit: '₹', initial: 500000),
      const CalcField('days', 'Days overdue', unit: 'days', initial: 90),
      const CalcField('rate', 'Interest rate per year', unit: '%', initial: 12),
      CalcField.choice('method', 'Method', options: const ['Simple interest', 'Compounded monthly'],
          initialOption: 'Simple interest'),
    ],
    run: (i) {
      final p = i.n('amount'), days = i.n('days'), rate = i.n('rate');
      if (p <= 0 || days <= 0) return const CalcResult.failed('Enter the outstanding amount and the days overdue.');
      final simple = p * rate * days / 36500;
      final months = days / 30.4375;
      final compound = p * (math.pow(1 + rate / 12 / 100, months) - 1);
      final compounded = i.c('method', 'Simple interest') == 'Compounded monthly';
      final cost = compounded ? compound.toDouble() : simple;
      return CalcResult([
        CalcRow('Interest lost', rs(cost), emphasis: true),
        CalcRow('Claimable total', rs(p + cost)),
        CalcRow('Per day', rs(p * rate / 36500)),
        CalcRow('Per month', rs(p * rate / 1200)),
        CalcRow('Simple interest', rs(simple)),
        CalcRow('Compounded monthly', rs(compound.toDouble())),
        CalcRow('Days overdue', '${q(days, 0)} days', note: '${q(months, 1)} months'),
        CalcRow('Cost as % of the bill', '${q(cost / p * 100, 2)}%'),
      ], note:
          'Under the MSMED Act a registered micro or small enterprise can claim compound interest at three times the RBI bank rate on payments delayed beyond 45 days.');
    },
  ),
  CalcDef(
    id: 'escalation',
    name: 'Price Escalation',
    group: CalcGroup.finance,
    blurb: 'Escalation claim from index movement, or the plain rate rise on a material.',
    formula: 'escalation = value × weight × (current index − base index) ÷ base index',
    tags: const ['escalation', 'price variation', 'index', 'cement rise', 'steel rise', 'claim', 'inflation'],
    fields: [
      CalcField.choice('mode', 'Basis', options: const ['Index based', 'Direct rate change'],
          initialOption: 'Direct rate change'),
      const CalcField('value', 'Work value in the period', unit: '₹', initial: 2000000),
      const CalcField('weight', 'Component weightage', unit: '%', initial: 35),
      const CalcField('base', 'Base index / base rate', initial: 100),
      const CalcField('current', 'Current index / current rate', initial: 112),
      const CalcField('qty', 'Quantity affected (direct mode)', initial: 0, optional: true),
    ],
    run: (i) {
      final base = i.n('base'), cur = i.n('current');
      if (base <= 0) return const CalcResult.failed('Enter the base index or base rate.');
      final change = (cur - base) / base;
      final direct = i.c('mode', 'Direct rate change') == 'Direct rate change';
      final qty = i.n('qty');
      final rows = <CalcRow>[];
      if (direct && qty > 0) {
        final extra = qty * (cur - base);
        rows.add(CalcRow(extra >= 0 ? 'Extra cost' : 'Saving', rs(extra.abs()), emphasis: true));
        rows.add(CalcRow('Rate change', rs((cur - base).abs()), note: 'per unit'));
        rows.add(CalcRow('Quantity', q(qty, 2)));
        rows.add(CalcRow('Old total', rs(qty * base)));
        rows.add(CalcRow('New total', rs(qty * cur)));
      } else {
        final value = i.n('value');
        if (value <= 0) return const CalcResult.failed('Enter the work value for the period.');
        final esc = value * i.n('weight') / 100 * change;
        rows.add(CalcRow(esc >= 0 ? 'Escalation claim' : 'Deduction', rs(esc.abs()), emphasis: true));
        rows.add(CalcRow('Component value', rs(value * i.n('weight') / 100),
            note: '${q(i.n('weight'))}% of ${rs(value)}'));
        rows.add(CalcRow('Revised work value', rs(value + esc)));
      }
      rows.add(CalcRow('Index / rate movement', '${q(change * 100, 3)}%',
          note: '${q(base, 3)} → ${q(cur, 3)}'));
      rows.add(CalcRow('Annualised at 12 months', '${q(change * 100, 2)}% per year'));
      return CalcResult(rows,
          note: 'Escalation is payable only if the contract has a price variation clause — check it before claiming.');
    },
  ),
  CalcDef(
    id: 'cost_per_sqft',
    name: 'Cost per Sq Ft',
    group: CalcGroup.finance,
    blurb: 'Project cost per sq ft and per sq m, and how much area a budget can build.',
    formula: 'rate = total cost ÷ built-up area',
    tags: const ['cost per sqft', 'construction cost', 'budget', 'built up area', 'per sqm', 'estimate'],
    fields: [
      const CalcField('cost', 'Total project cost', unit: '₹', initial: 4500000),
      const CalcField('area', 'Built-up area', unit: 'sq ft', initial: 1800),
      CalcField.choice('spec', 'Specification', options: const [
        'Basic / grey structure',
        'Standard finish',
        'Premium finish',
        'Luxury finish',
      ], initialOption: 'Standard finish'),
      const CalcField('budget', 'Budget available (for reverse check)', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final cost = i.n('cost'), area = i.n('area');
      if (cost <= 0 || area <= 0) return const CalcResult.failed('Enter the total cost and the built-up area.');
      final perSqft = cost / area;
      final sqm = area * 0.09290304;
      final band = switch (i.c('spec', 'Standard finish')) {
        'Basic / grey structure' => (1200.0, 1600.0),
        'Premium finish' => (2200.0, 3000.0),
        'Luxury finish' => (3000.0, 5000.0),
        _ => (1600.0, 2200.0),
      };
      final budget = i.n('budget');
      final verdict = perSqft < band.$1
          ? 'Below the usual band — check whether something is missing from the estimate'
          : perSqft > band.$2
              ? 'Above the usual band — look for where the money is going'
              : 'Within the usual band for this specification';
      return CalcResult([
        CalcRow('Cost per sq ft', rs(perSqft), emphasis: true),
        CalcRow('Cost per sq m', rs(cost / sqm)),
        CalcRow('Built-up area', '${q(area, 2)} sq ft', note: '${q(sqm, 2)} sq m'),
        CalcRow('Typical band', '${rs(band.$1)} – ${rs(band.$2)} per sq ft', note: verdict),
        CalcRow('Cost at the low band', rs(band.$1 * area)),
        CalcRow('Cost at the high band', rs(band.$2 * area)),
        if (budget > 0) CalcRow('Area affordable in budget', '${q(budget / perSqft, 0)} sq ft',
            note: 'at ${rs(perSqft)} per sq ft'),
        if (budget > 0) CalcRow(budget >= cost ? 'Budget surplus' : 'Budget shortfall', rs((budget - cost).abs())),
      ]);
    },
  ),
  CalcDef(
    id: 'budget_split',
    name: 'Budget Breakup by Head',
    group: CalcGroup.finance,
    blurb: 'Split a construction budget across the usual heads, so you know what each stage should cost.',
    formula: 'head cost = total × typical share',
    tags: const ['budget', 'breakup', 'cost distribution', 'planning', 'stage wise', 'heads', 'allocation'],
    fields: [
      const CalcField('total', 'Total budget', unit: '₹', initial: 5000000),
      CalcField.choice('type', 'Project type', options: const [
        'Residential building',
        'Commercial building',
        'Industrial shed',
        'Interior fit-out',
      ], initialOption: 'Residential building'),
      const CalcField('spent', 'Already spent', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final total = i.n('total');
      if (total <= 0) return const CalcResult.failed('Enter the total budget.');
      final split = switch (i.c('type', 'Residential building')) {
        'Commercial building' => const {
            'Excavation & foundation': 9.0,
            'RCC frame & slabs': 30.0,
            'Masonry & plaster': 12.0,
            'Flooring & tiling': 10.0,
            'Doors, windows & glazing': 11.0,
            'Electrical': 9.0,
            'Plumbing & fire': 8.0,
            'Painting & finishing': 6.0,
            'Contingency & overhead': 5.0,
          },
        'Industrial shed' => const {
            'Excavation & foundation': 14.0,
            'Structural steel & roofing': 40.0,
            'Flooring (industrial)': 14.0,
            'Masonry & cladding': 10.0,
            'Electrical & utilities': 10.0,
            'Painting & finishing': 4.0,
            'Contingency & overhead': 8.0,
          },
        'Interior fit-out' => const {
            'Civil & partition work': 12.0,
            'False ceiling': 10.0,
            'Furniture & joinery': 32.0,
            'Flooring': 12.0,
            'Electrical & lighting': 14.0,
            'Painting & polish': 10.0,
            'Furnishing & accessories': 6.0,
            'Contingency & overhead': 4.0,
          },
        _ => const {
            'Excavation & foundation': 10.0,
            'RCC frame & slabs': 26.0,
            'Brickwork & plaster': 13.0,
            'Flooring & tiling': 11.0,
            'Doors & windows': 10.0,
            'Electrical': 8.0,
            'Plumbing & sanitary': 8.0,
            'Painting & finishing': 8.0,
            'Contingency & overhead': 6.0,
          },
      };
      final spent = i.n('spent');
      final rows = <CalcRow>[
        CalcRow('Total budget', rs(total), emphasis: true),
      ];
      split.forEach((head, pct) {
        rows.add(CalcRow(head, rs(total * pct / 100), note: '${q(pct, 1)}%'));
      });
      if (spent > 0) {
        rows.add(CalcRow('Spent so far', rs(spent), note: '${q(spent / total * 100, 1)}% of budget'));
        rows.add(CalcRow('Balance available', rs(total - spent)));
      }
      return CalcResult(rows,
          note: 'Typical shares for planning. Compare them against your own site history — the app tracks the real numbers per site.');
    },
  ),
  CalcDef(
    id: 'cash_flow',
    name: 'Cash Flow / S-Curve',
    group: CalcGroup.finance,
    blurb: 'Month-wise cash requirement over the project duration, S-curve weighted.',
    formula: 'cumulative % = t − sin(2πt) ÷ 2π',
    tags: const ['cash flow', 's curve', 'monthly requirement', 'planning', 'funding', 'working capital'],
    fields: const [
      CalcField('total', 'Total project cost', unit: '₹', initial: 6000000),
      CalcField('months', 'Duration', unit: 'months', initial: 10),
      CalcField('mobilise', 'Mobilisation advance received', unit: '₹', initial: 0, optional: true),
      CalcField('credit', 'Supplier credit period', unit: 'days', initial: 30, optional: true),
    ],
    run: (i) {
      final total = i.n('total');
      final m = i.n('months').round();
      if (total <= 0 || m <= 0) return const CalcResult.failed('Enter the project cost and the duration in months.');
      if (m > 60) return const CalcResult.failed('Enter a duration of 60 months or less.');
      double cum(double t) => t - math.sin(2 * kPi * t) / (2 * kPi);
      final quarterly = m > 18;
      final step = quarterly ? 3 : 1;
      final rows = <CalcRow>[];
      var peak = 0.0;
      var peakLabel = '';
      for (var s = 0; s < m; s += step) {
        final e = math.min(s + step, m);
        final amount = total * (cum(e / m) - cum(s / m));
        final label = quarterly ? 'Month ${s + 1}–$e' : 'Month ${s + 1}';
        if (amount > peak) {
          peak = amount;
          peakLabel = label;
        }
        rows.add(CalcRow(label, rs(amount),
            note: '${q(cum(e / m) * 100, 1)}% cumulative · ${rs(total * cum(e / m))}'));
      }
      final credit = i.n('credit');
      rows.insert(0, CalcRow('Peak requirement', rs(peak), note: peakLabel, emphasis: true));
      rows.add(CalcRow('Average per month', rs(total / m)));
      if (i.n('mobilise') > 0) {
        rows.add(CalcRow('Mobilisation advance', rs(i.n('mobilise')),
            note: 'covers the first ${q(i.n('mobilise') / (total / m), 1)} months'));
      }
      if (credit > 0) {
        rows.add(CalcRow('Cushion from ${q(credit, 0)}-day credit', rs(total / m * credit / 30),
            note: 'reduces the cash you must hold'));
      }
      rows.add(CalcRow('Working capital to arrange', rs(peak * 1.5 - i.n('mobilise')),
          note: '1.5 × peak month, less any advance'));
      return CalcResult(rows,
          note: 'An S-curve: slow start, heavy middle, slow finish. Mid-project is where sites run out of money.');
    },
  ),
  CalcDef(
    id: 'advance_recovery',
    name: 'Advance Recovery Schedule',
    group: CalcGroup.finance,
    blurb: 'How a mobilisation advance is recovered bill by bill, and when it clears.',
    formula: 'recovery per bill = bill value × recovery %',
    tags: const ['mobilisation advance', 'recovery', 'secured advance', 'bill', 'adjustment', 'clearance'],
    fields: const [
      CalcField('contract', 'Contract value', unit: '₹', initial: 10000000),
      CalcField('advPct', 'Advance', unit: '%', initial: 10),
      CalcField('recovery', 'Recovery rate per bill', unit: '%', initial: 15),
      CalcField('billValue', 'Typical bill value', unit: '₹', initial: 1000000),
      CalcField('interest', 'Interest charged on advance', unit: '%', initial: 10, optional: true),
      CalcField('months', 'Expected months to recover', unit: 'months', initial: 8, optional: true),
    ],
    run: (i) {
      final contract = i.n('contract'), pct = i.n('advPct'), rec = i.n('recovery'), bill = i.n('billValue');
      if (contract <= 0 || pct <= 0) return const CalcResult.failed('Enter the contract value and the advance %.');
      if (rec <= 0 || bill <= 0) return const CalcResult.failed('Enter the recovery rate and a typical bill value.');
      final advance = contract * pct / 100;
      final perBill = bill * rec / 100;
      final bills = (advance / perBill).ceil();
      final months = i.n('months');
      final interest = months > 0 ? advance * i.n('interest') / 100 * (months / 2) / 12 : 0.0;
      return CalcResult([
        CalcRow('Advance amount', rs(advance), emphasis: true),
        CalcRow('Recovery per bill', rs(perBill), note: '${q(rec)}% of ${rs(bill)}'),
        CalcRow('Bills to clear the advance', '$bills bills'),
        CalcRow('Work value needed to clear', rs(advance / (rec / 100))),
        CalcRow('That is % of contract', '${q(advance / (rec / 100) / contract * 100, 1)}%'),
        if (interest > 0) CalcRow('Interest cost of the advance', rs(interest),
            note: '${q(i.n('interest'))}% for an average ${q(months / 2, 1)} months'),
        CalcRow('Net benefit of the advance', rs(advance - interest)),
        CalcRow('Bank guarantee usually asked', rs(advance * 1.1), note: '110% of the advance'),
      ]);
    },
  ),
  CalcDef(
    id: 'break_even',
    name: 'Break-Even Point',
    group: CalcGroup.finance,
    blurb: 'Units and revenue needed before a job starts making money.',
    formula: 'BEP units = fixed cost ÷ (price − variable cost)',
    tags: const ['break even', 'bep', 'fixed cost', 'variable cost', 'contribution', 'margin of safety'],
    fields: const [
      CalcField('fixed', 'Fixed cost', unit: '₹', initial: 500000),
      CalcField('variable', 'Variable cost per unit', unit: '₹', initial: 350),
      CalcField('price', 'Selling price per unit', unit: '₹', initial: 600),
      CalcField('expected', 'Expected sales / units', initial: 3000, optional: true),
    ],
    run: (i) {
      final f = i.n('fixed'), v = i.n('variable'), p = i.n('price');
      if (f <= 0 || p <= 0) return const CalcResult.failed('Enter the fixed cost and the selling price.');
      if (p <= v) return const CalcResult.failed('Selling price must be above the variable cost, or you never break even.');
      final contribution = p - v;
      final units = f / contribution;
      final revenue = units * p;
      final exp = i.n('expected');
      final rows = <CalcRow>[
        CalcRow('Break-even units', q(units.ceilToDouble(), 0), emphasis: true),
        CalcRow('Break-even revenue', rs(revenue)),
        CalcRow('Contribution per unit', rs(contribution),
            note: '${q(contribution / p * 100, 2)}% contribution ratio'),
        CalcRow('Fixed cost', rs(f)),
      ];
      if (exp > 0) {
        final profit = exp * contribution - f;
        rows.add(CalcRow(profit >= 0 ? 'Profit at expected volume' : 'Loss at expected volume', rs(profit.abs())));
        rows.add(CalcRow('Margin of safety', '${q((exp - units) / exp * 100, 2)}%',
            note: '${q(exp - units, 0)} units above break-even'));
        rows.add(CalcRow('Revenue at expected volume', rs(exp * p)));
      }
      if (contribution > p * 0.10) {
        rows.add(CalcRow('Units for 10% profit on revenue',
            q((f / (contribution - p * 0.10)).ceilToDouble(), 0)));
      }
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'depreciation',
    name: 'Machinery Depreciation & Hourly Cost',
    group: CalcGroup.finance,
    blurb: 'Straight-line and WDV depreciation, plus the real owning cost per hour.',
    formula: 'SLM = (cost − salvage) ÷ life;  hourly = (dep + interest + insurance) ÷ hours',
    tags: const ['depreciation', 'slm', 'wdv', 'machinery', 'owning cost', 'hourly rate', 'salvage', 'plant'],
    fields: const [
      CalcField('cost', 'Purchase cost', unit: '₹', initial: 2500000),
      CalcField('salvage', 'Salvage value', unit: '%', initial: 10),
      CalcField('life', 'Useful life', unit: 'years', initial: 8),
      CalcField('hours', 'Working hours per year', unit: 'hr', initial: 1800),
      CalcField('interest', 'Interest on capital', unit: '%', initial: 10, optional: true),
      CalcField('insurance', 'Insurance & taxes', unit: '%', initial: 2, optional: true),
      CalcField('maintain', 'Maintenance per year', unit: '₹', initial: 60000, optional: true),
      CalcField('operator', 'Operator + fuel per hour', unit: '₹', initial: 450, optional: true),
    ],
    run: (i) {
      final cost = i.n('cost'), life = i.n('life');
      if (cost <= 0 || life <= 0) return const CalcResult.failed('Enter the purchase cost and the useful life.');
      final salvage = cost * i.n('salvage') / 100;
      final slm = (cost - salvage) / life;
      // WDV rate that lands on the salvage value at the end of life.
      final wdvRate = salvage > 0 ? (1 - math.pow(salvage / cost, 1 / life)) * 100 : 100 / life;
      final avgCapital = (cost + salvage) / 2;
      final interest = avgCapital * i.n('interest') / 100;
      final insurance = avgCapital * i.n('insurance') / 100;
      final maintain = i.n('maintain');
      final annual = slm + interest + insurance + maintain;
      final hours = i.n('hours');
      final owning = hours > 0 ? annual / hours : 0.0;
      final operating = i.n('operator');
      return CalcResult([
        if (hours > 0) CalcRow('Total cost per hour', rs(owning + operating), emphasis: true),
        if (hours <= 0) CalcRow('Annual depreciation (SLM)', rs(slm), emphasis: true),
        if (hours > 0) CalcRow('Owning cost per hour', rs(owning)),
        if (hours > 0 && operating > 0) CalcRow('Operating cost per hour', rs(operating)),
        CalcRow('Annual depreciation (SLM)', rs(slm)),
        CalcRow('WDV rate', '${q(wdvRate, 2)}% per year', note: 'first-year WDV ${rs(cost * wdvRate / 100)}'),
        CalcRow('Salvage value', rs(salvage), note: 'after ${q(life, 0)} years'),
        CalcRow('Interest on average capital', rs(interest)),
        if (insurance > 0) CalcRow('Insurance & taxes', rs(insurance)),
        if (maintain > 0) CalcRow('Maintenance', rs(maintain)),
        CalcRow('Total annual cost', rs(annual)),
        if (hours > 0) CalcRow('Hire rate to break even', rs((owning + operating) * 1.2),
            note: '20% margin over cost'),
        if (hours > 0) CalcRow('Cost per day', rs((owning + operating) * 8), note: '8-hour shift'),
      ]);
    },
  ),
  CalcDef(
    id: 'retention_release',
    name: 'Retention Held & Release',
    group: CalcGroup.finance,
    blurb: 'Retention accumulated across bills, the release schedule and its interest cost.',
    formula: 'retention = billed value × retention %, capped at the contract ceiling',
    tags: const ['retention', 'security deposit', 'release', 'defect liability', 'held amount', 'ceiling'],
    fields: const [
      CalcField('billed', 'Value billed so far', unit: '₹', initial: 6000000),
      CalcField('contract', 'Contract value', unit: '₹', initial: 10000000),
      CalcField('pct', 'Retention', unit: '%', initial: 5),
      CalcField('cap', 'Retention ceiling', unit: '%', initial: 5, optional: true),
      CalcField('released', 'Already released', unit: '₹', initial: 0, optional: true),
      CalcField('dlp', 'Defect liability period', unit: 'months', initial: 12, optional: true),
      CalcField('interest', 'Your cost of capital', unit: '%', initial: 12, optional: true),
    ],
    run: (i) {
      final billed = i.n('billed'), contract = i.n('contract'), pct = i.n('pct');
      if (billed <= 0 || pct <= 0) return const CalcResult.failed('Enter the value billed and the retention %.');
      final raw = billed * pct / 100;
      final capPct = i.n('cap');
      final ceiling = capPct > 0 && contract > 0 ? contract * capPct / 100 : double.infinity;
      final held = math.min(raw, ceiling);
      final net = held - i.n('released');
      final dlp = i.n('dlp');
      final carry = dlp > 0 ? net * i.n('interest') / 100 * dlp / 12 : 0.0;
      return CalcResult([
        CalcRow('Retention held now', rs(net.clamp(0, double.infinity).toDouble()), emphasis: true),
        CalcRow('Retention on billed value', rs(raw), note: '${q(pct)}% of ${rs(billed)}'),
        if (ceiling.isFinite) CalcRow('Ceiling', rs(ceiling),
            note: raw >= ceiling ? 'Ceiling reached — no further retention' : 'not yet reached'),
        if (i.n('released') > 0) CalcRow('Already released', rs(i.n('released'))),
        if (contract > 0) CalcRow('Balance work to bill', rs(math.max(contract - billed, 0.0))),
        if (contract > 0) CalcRow('Retention at completion', rs(math.min(contract * pct / 100, ceiling))),
        CalcRow('Usual release', '50% on completion, 50% after DLP'),
        if (dlp > 0) CalcRow('Half released on completion', rs(net / 2)),
        if (dlp > 0) CalcRow('Balance after ${q(dlp, 0)} months', rs(net / 2)),
        if (carry > 0) CalcRow('Interest cost of money held', rs(carry),
            note: 'at ${q(i.n('interest'))}% for ${q(dlp, 0)} months'),
      ], note: 'A bank guarantee in place of retention frees this cash — compare the BG charges against the interest cost above.');
    },
  ),
];
