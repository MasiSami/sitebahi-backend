/// Masonry, plaster, tiling, painting and finishing calculators.
library;

import 'catalog.dart';
import 'units.dart';

/// Brick / block sizes in mm (length × height × width) with the mortar joint.
const Map<String, List<double>> _units = {
  'Brick 190×90×90 (modular)': [190, 90, 90],
  'Brick 230×110×70 (traditional)': [230, 70, 110],
  'Fly ash brick 230×110×75': [230, 75, 110],
  'AAC block 600×200×100': [600, 200, 100],
  'AAC block 600×200×150': [600, 200, 150],
  'AAC block 600×200×200': [600, 200, 200],
  'Concrete block 400×200×100': [400, 200, 100],
  'Concrete block 400×200×150': [400, 200, 150],
  'Concrete block 400×200×200': [400, 200, 200],
  'Solid block 400×200×230': [400, 200, 230],
};

final List<CalcDef> calcDefsMasonry = [
  CalcDef(
    id: 'brickwork',
    name: 'Brick / Block Work',
    group: CalcGroup.masonry,
    blurb: 'Brick count, mortar, cement and sand for a wall — with openings deducted.',
    formula: 'nos = wall volume ÷ volume of one unit with joint',
    tags: const ['brick', 'block', 'aac', 'masonry', 'wall', 'mortar', 'joint', 'opening'],
    fields: [
      const CalcField('l', 'Wall length', initial: 10),
      const CalcField('h', 'Wall height', initial: 3),
      unitField(),
      CalcField.choice('unitType', 'Unit', options: _units.keys.toList(),
          initialOption: 'Brick 230×110×70 (traditional)'),
      const CalcField('joint', 'Mortar joint', unit: 'mm', initial: 10),
      CalcField.choice('ratio', 'Mortar mix', options: kMortarMixes.keys.toList(), initialOption: '1:6'),
      const CalcField('openings', 'Openings area to deduct', unit: 'm²', initial: 0, optional: true),
      const CalcField('wastage', 'Breakage / wastage', unit: '%', initial: 5, optional: true),
      const CalcField('rateUnit', 'Rate per brick / block', unit: '₹', initial: 0, optional: true),
      const CalcField('rateCement', 'Cement rate per bag', unit: '₹', initial: 0, optional: true),
      const CalcField('rateSand', 'Sand rate per m³', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final l = toMetres(i.n('l'), u), h = toMetres(i.n('h'), u);
      if (l <= 0 || h <= 0) return const CalcResult.failed('Enter the wall length and height.');
      final dim = _units[i.c('unitType', 'Brick 230×110×70 (traditional)')] ?? const [230, 70, 110];
      final bl = dim[0] / 1000, bh = dim[1] / 1000, bw = dim[2] / 1000;
      final j = i.n('joint') / 1000;

      final netArea = (l * h - i.n('openings')).clamp(0.0, l * h);
      if (netArea <= 0) return const CalcResult.failed('Openings cover the whole wall — check the inputs.');
      final wallVol = netArea * bw;

      final unitWithJoint = (bl + j) * (bh + j) * bw;
      final unitSolid = bl * bh * bw;
      final count = wallVol / unitWithJoint;
      final withWaste = count * (1 + i.n('wastage') / 100);
      final mortarWet = wallVol - count * unitSolid;

      final mix = kMortarMixes[i.c('ratio', '1:6')] ?? const [1, 6];
      final dry = mortarWet * kMortarDryFactor;
      final sum = mix[0] + mix[1];
      final bags = dry * mix[0] / sum * kCementDensity / kCementBagKg;
      final sand = dry * mix[1] / sum;

      final cost = withWaste * i.n('rateUnit') + bags * i.n('rateCement') + sand * i.n('rateSand');
      return CalcResult([
        CalcRow('Bricks / blocks', '${withWaste.ceil()} nos',
            note: '${q(count, 0)} + ${q(i.n('wastage'))}% wastage', emphasis: true),
        CalcRow('Net wall area', '${q(netArea, 2)} m²', note: '${q(Units.sqmToSqft(netArea), 1)} ft²'),
        CalcRow('Wall volume', '${q(wallVol, 3)} m³', note: 'thickness ${q(bw * 1000, 0)} mm'),
        CalcRow('Mortar (wet)', '${q(mortarWet, 4)} m³', note: '${q(Units.cumToCft(mortarWet), 2)} cft'),
        CalcRow('Cement', '${q(bags, 2)} bags', note: '${q(bags * kCementBagKg, 1)} kg'),
        CalcRow('Sand', '${q(sand, 3)} m³', note: '${q(Units.cumToCft(sand), 2)} cft'),
        CalcRow('Units per m²', q(count / netArea, 1)),
        if (cost > 0) CalcRow('Material cost', rs(cost), emphasis: true),
      ], note: 'Mortar is the wall volume minus the solid volume of the units, so the joint size matters.');
    },
  ),
  CalcDef(
    id: 'plaster',
    name: 'Plaster',
    group: CalcGroup.masonry,
    blurb: 'Cement, sand and water for internal or external plaster.',
    formula: 'wet mortar = area × thickness, dry = wet × 1.33',
    tags: const ['plaster', 'plastering', 'rendering', '12mm', '20mm', 'internal', 'external', 'masala'],
    fields: [
      const CalcField('area', 'Plaster area', initial: 100),
      CalcField.choice('areaUnit', 'Area unit', options: const ['m²', 'ft²'], initialOption: 'm²'),
      CalcField.choice('thickness', 'Thickness', options: const ['6 mm', '10 mm', '12 mm', '15 mm', '20 mm', '25 mm'],
          initialOption: '12 mm'),
      CalcField.choice('ratio', 'Mix', options: kMortarMixes.keys.toList(), initialOption: '1:6'),
      const CalcField('faces', 'Number of faces', initial: 1),
      const CalcField('wastage', 'Wastage', unit: '%', initial: 15, optional: true),
      const CalcField('rateCement', 'Cement rate per bag', unit: '₹', initial: 0, optional: true),
      const CalcField('rateSand', 'Sand rate per m³', unit: '₹', initial: 0, optional: true),
      const CalcField('labour', 'Labour rate per m²', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final a = i.n('area');
      if (a <= 0) return const CalcResult.failed('Enter a plaster area greater than zero.');
      final faces = i.n('faces', 1) <= 0 ? 1.0 : i.n('faces', 1);
      final sqm = (i.c('areaUnit', 'm²') == 'ft²' ? Units.sqftToSqm(a) : a) * faces;
      final t = (double.tryParse(i.c('thickness', '12 mm').split(' ').first) ?? 12) / 1000;
      final wet = sqm * t * (1 + i.n('wastage') / 100);
      final mix = kMortarMixes[i.c('ratio', '1:6')] ?? const [1, 6];
      final dry = wet * kMortarDryFactor;
      final sum = mix[0] + mix[1];
      final bags = dry * mix[0] / sum * kCementDensity / kCementBagKg;
      final sand = dry * mix[1] / sum;
      final cost = bags * i.n('rateCement') + sand * i.n('rateSand') + sqm * i.n('labour');
      return CalcResult([
        CalcRow('Cement', '${q(bags, 2)} bags', note: '${q(bags * kCementBagKg, 1)} kg', emphasis: true),
        CalcRow('Sand', '${q(sand, 3)} m³', note: '${q(Units.cumToCft(sand), 2)} cft'),
        CalcRow('Plaster area', '${q(sqm, 2)} m²', note: '${q(Units.sqmToSqft(sqm), 1)} ft²'),
        CalcRow('Wet mortar', '${q(wet, 4)} m³'),
        CalcRow('Water for mixing', '${q(bags * kCementBagKg * 0.5, 1)} L'),
        CalcRow('Bags per 100 m²', q(bags / sqm * 100, 2)),
        if (cost > 0) CalcRow('Total cost', rs(cost), emphasis: true),
      ], note: 'External plaster is usually 20 mm in two coats; internal 12 mm in one.');
    },
  ),
  CalcDef(
    id: 'tiles',
    name: 'Tiles',
    group: CalcGroup.masonry,
    blurb: 'Tile count, boxes, adhesive or bedding mortar and grout.',
    formula: 'tiles = area ÷ area of one tile, plus wastage',
    tags: const ['tile', 'tiles', 'flooring', 'vitrified', 'ceramic', 'boxes', 'adhesive', 'grout', 'skirting'],
    fields: [
      const CalcField('l', 'Room length', initial: 4),
      const CalcField('w', 'Room width', initial: 3.5),
      unitField(),
      CalcField.choice('size', 'Tile size', options: const [
        '300×300 mm',
        '300×600 mm',
        '600×600 mm',
        '800×800 mm',
        '600×1200 mm',
        '1200×1800 mm',
        '200×300 mm',
        'Custom',
      ], initialOption: '600×600 mm'),
      const CalcField('tl', 'Custom tile length', unit: 'mm', initial: 0, optional: true),
      const CalcField('tw', 'Custom tile width', unit: 'mm', initial: 0, optional: true),
      const CalcField('perBox', 'Tiles per box', initial: 4, integer: true),
      const CalcField('wastage', 'Cutting wastage', unit: '%', initial: 10, optional: true),
      CalcField.choice('fixing', 'Fixing method', options: const ['Tile adhesive', 'Cement mortar bed 25 mm'],
          initialOption: 'Tile adhesive'),
      const CalcField('rateBox', 'Rate per box', unit: '₹', initial: 0, optional: true),
      const CalcField('rateLabour', 'Labour rate per m²', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final l = toMetres(i.n('l'), u), w = toMetres(i.n('w'), u);
      if (l <= 0 || w <= 0) return const CalcResult.failed('Enter the room length and width.');
      final size = i.c('size', '600×600 mm');
      double tl, tw;
      if (size == 'Custom') {
        tl = i.n('tl') / 1000;
        tw = i.n('tw') / 1000;
        if (tl <= 0 || tw <= 0) return const CalcResult.failed('Enter the custom tile size.');
      } else {
        final parts = size.replaceAll(' mm', '').split('×');
        tl = (double.tryParse(parts[0]) ?? 600) / 1000;
        tw = (double.tryParse(parts.length > 1 ? parts[1] : parts[0]) ?? 600) / 1000;
      }
      final area = l * w;
      final tileArea = tl * tw;
      final exact = area / tileArea;
      final withWaste = exact * (1 + i.n('wastage') / 100);
      final perBox = i.n('perBox', 1) <= 0 ? 1.0 : i.n('perBox', 1);
      final boxes = (withWaste / perBox).ceil();

      final adhesive = i.c('fixing', 'Tile adhesive') == 'Tile adhesive';
      final rows = <CalcRow>[
        CalcRow('Tiles required', '${withWaste.ceil()} nos',
            note: '${q(exact, 0)} exact + ${q(i.n('wastage'))}% cutting', emphasis: true),
        CalcRow('Boxes to order', '$boxes boxes', note: '${q(perBox, 0)} tiles per box'),
        CalcRow('Floor area', '${q(area, 2)} m²', note: '${q(Units.sqmToSqft(area), 1)} ft²'),
        CalcRow('One tile', '${q(tileArea, 4)} m²'),
        CalcRow('Perimeter (for skirting)', '${q(2 * (l + w), 2)} m'),
      ];
      if (adhesive) {
        // ~4.5 kg/m² for a 4 mm notched bed.
        final kg = area * 4.5 * 1.05;
        rows.add(CalcRow('Tile adhesive', '${q(kg, 1)} kg', note: '${(kg / 20).ceil()} bags of 20 kg'));
      } else {
        final wet = area * 0.025 * 1.1;
        final dry = wet * kMortarDryFactor;
        final bags = dry * 1 / 5 * kCementDensity / kCementBagKg;
        rows.add(CalcRow('Bedding mortar (1:4)', '${q(wet, 4)} m³'));
        rows.add(CalcRow('Cement for bed', '${q(bags, 2)} bags'));
        rows.add(CalcRow('Sand for bed', '${q(dry * 4 / 5, 3)} m³'));
      }
      // Grout: rough 0.35 kg/m² for 3 mm joints on 600×600.
      rows.add(CalcRow('Grout (approx.)', '${q(area * 0.35, 2)} kg'));
      final cost = boxes * i.n('rateBox') + area * i.n('rateLabour');
      if (cost > 0) rows.add(CalcRow('Cost', rs(cost), emphasis: true));
      return CalcResult(rows, note: 'Order at least one extra box and keep it for future repairs.');
    },
  ),
  CalcDef(
    id: 'paint',
    name: 'Paint',
    group: CalcGroup.masonry,
    blurb: 'Litres of primer and paint by coat, with putty for a new surface.',
    formula: 'litres = area × coats ÷ coverage per litre',
    tags: const ['paint', 'painting', 'primer', 'putty', 'emulsion', 'distemper', 'coverage', 'litre'],
    fields: [
      const CalcField('area', 'Paintable area', initial: 200),
      CalcField.choice('areaUnit', 'Area unit', options: const ['m²', 'ft²'], initialOption: 'm²'),
      CalcField.choice('type', 'Paint type', options: const [
        'Interior emulsion',
        'Exterior emulsion',
        'Distemper',
        'Enamel (wood / metal)',
        'Cement paint',
        'Texture / putty finish',
      ], initialOption: 'Interior emulsion'),
      const CalcField('coats', 'Number of coats', initial: 2, integer: true),
      const CalcField('primerCoats', 'Primer coats', initial: 1, integer: true, optional: true),
      CalcField.choice('surface', 'Surface', options: const ['New (needs putty)', 'Repaint'],
          initialOption: 'New (needs putty)'),
      const CalcField('rate', 'Paint rate per litre', unit: '₹', initial: 0, optional: true),
      const CalcField('labour', 'Labour rate per m²', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final a = i.n('area');
      if (a <= 0) return const CalcResult.failed('Enter a paintable area greater than zero.');
      final sqm = i.c('areaUnit', 'm²') == 'ft²' ? Units.sqftToSqm(a) : a;
      // Coverage in m² per litre per coat.
      final cover = switch (i.c('type', 'Interior emulsion')) {
        'Exterior emulsion' => 11.0,
        'Distemper' => 15.0,
        'Enamel (wood / metal)' => 14.0,
        'Cement paint' => 8.0,
        'Texture / putty finish' => 5.0,
        _ => 13.0,
      };
      final coats = i.n('coats', 2) <= 0 ? 1.0 : i.n('coats', 2);
      final litres = sqm * coats / cover;
      final primer = i.n('primerCoats') > 0 ? sqm * i.n('primerCoats') / 10 : 0.0;
      final newSurface = i.c('surface', 'New (needs putty)').startsWith('New');
      final putty = newSurface ? sqm / 22 * 20 : 0.0; // ~22 m² per 20 kg bag
      final rows = <CalcRow>[
        CalcRow('Paint required', '${q(litres, 2)} L', note: 'coverage ${q(cover)} m²/L/coat', emphasis: true),
        CalcRow('Buy', '${(litres / 20).ceil()} × 20 L, or ${(litres / 4).ceil()} × 4 L'),
        CalcRow('Area', '${q(sqm, 2)} m²', note: '${q(Units.sqmToSqft(sqm), 1)} ft²'),
        if (primer > 0) CalcRow('Primer', '${q(primer, 2)} L'),
        if (putty > 0) CalcRow('Wall putty', '${q(putty, 1)} kg', note: '${(putty / 20).ceil()} bags of 20 kg'),
        CalcRow('Per coat', '${q(litres / coats, 2)} L'),
      ];
      final cost = litres * i.n('rate') + sqm * i.n('labour');
      if (cost > 0) rows.add(CalcRow('Cost', rs(cost), emphasis: true));
      return CalcResult(rows, note: 'Paintable area for a room ≈ 3.5 × floor area (walls + ceiling).');
    },
  ),
  CalcDef(
    id: 'paint_room_area',
    name: 'Room Paintable Area',
    group: CalcGroup.masonry,
    blurb: 'Wall and ceiling area of a room after deducting doors and windows.',
    formula: 'area = 2h(L+W) + ceiling − openings',
    tags: const ['room area', 'wall area', 'painting area', 'deduction', 'door', 'window'],
    fields: [
      const CalcField('l', 'Room length', initial: 4),
      const CalcField('w', 'Room width', initial: 3.5),
      const CalcField('h', 'Room height', initial: 3),
      unitField(),
      const CalcField('doors', 'Number of doors', initial: 1, integer: true, optional: true),
      const CalcField('doorArea', 'Area of one door', unit: 'm²', initial: 1.89, optional: true),
      const CalcField('windows', 'Number of windows', initial: 2, integer: true, optional: true),
      const CalcField('winArea', 'Area of one window', unit: 'm²', initial: 1.44, optional: true),
      CalcField.choice('ceiling', 'Include ceiling', options: const ['Yes', 'No'], initialOption: 'Yes'),
    ],
    run: (i) {
      final u = i.c('unit', 'm');
      final l = toMetres(i.n('l'), u), w = toMetres(i.n('w'), u), h = toMetres(i.n('h'), u);
      if (l <= 0 || w <= 0 || h <= 0) return const CalcResult.failed('Enter room length, width and height.');
      final walls = 2 * h * (l + w);
      final ceiling = i.c('ceiling', 'Yes') == 'Yes' ? l * w : 0.0;
      final openings = i.n('doors') * i.n('doorArea') + i.n('windows') * i.n('winArea');
      final net = (walls + ceiling - openings).clamp(0.0, walls + ceiling);
      return CalcResult([
        CalcRow('Net paintable area', '${q(net, 2)} m²', note: '${q(Units.sqmToSqft(net), 1)} ft²', emphasis: true),
        CalcRow('Wall area', '${q(walls, 2)} m²'),
        if (ceiling > 0) CalcRow('Ceiling area', '${q(ceiling, 2)} m²'),
        CalcRow('Openings deducted', '${q(openings, 2)} m²'),
        CalcRow('Floor area', '${q(l * w, 2)} m²', note: '${q(Units.sqmToSqft(l * w), 1)} ft²'),
        CalcRow('Ratio to floor area', '${q(net / (l * w), 2)} ×'),
      ]);
    },
  ),
  CalcDef(
    id: 'flooring_stone',
    name: 'Stone / Marble Flooring',
    group: CalcGroup.masonry,
    blurb: 'Slab count, bedding mortar and cost for marble, granite or kota.',
    formula: 'slabs = area ÷ slab area, plus wastage',
    tags: const ['marble', 'granite', 'kota', 'stone', 'flooring', 'slab', 'polishing'],
    fields: [
      const CalcField('area', 'Floor area', unit: 'm²', initial: 50),
      const CalcField('sl', 'Slab length', unit: 'mm', initial: 1200),
      const CalcField('sw', 'Slab width', unit: 'mm', initial: 600),
      const CalcField('wastage', 'Cutting wastage', unit: '%', initial: 12, optional: true),
      const CalcField('bed', 'Bedding mortar thickness', unit: 'mm', initial: 25, optional: true),
      const CalcField('rate', 'Rate per m² of stone', unit: '₹', initial: 0, optional: true),
      const CalcField('polish', 'Polishing rate per m²', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final area = i.n('area');
      final sl = i.n('sl') / 1000, sw = i.n('sw') / 1000;
      if (area <= 0) return const CalcResult.failed('Enter the floor area.');
      if (sl <= 0 || sw <= 0) return const CalcResult.failed('Enter the slab size.');
      final gross = area * (1 + i.n('wastage') / 100);
      final slabs = gross / (sl * sw);
      final bedT = i.n('bed') / 1000;
      final wet = area * bedT;
      final dry = wet * kMortarDryFactor;
      final bags = bedT > 0 ? dry * 1 / 5 * kCementDensity / kCementBagKg : 0.0;
      final cost = gross * i.n('rate') + area * i.n('polish');
      return CalcResult([
        CalcRow('Slabs required', '${slabs.ceil()} nos', emphasis: true),
        CalcRow('Stone area to order', '${q(gross, 2)} m²', note: '${q(Units.sqmToSqft(gross), 1)} ft²'),
        CalcRow('Net floor area', '${q(area, 2)} m²'),
        if (bedT > 0) CalcRow('Bedding mortar (1:4)', '${q(wet, 4)} m³'),
        if (bags > 0) CalcRow('Cement for bed', '${q(bags, 2)} bags'),
        if (bags > 0) CalcRow('Sand for bed', '${q(dry * 4 / 5, 3)} m³'),
        if (cost > 0) CalcRow('Cost', rs(cost), emphasis: true),
      ]);
    },
  ),
  CalcDef(
    id: 'waterproofing',
    name: 'Waterproofing',
    group: CalcGroup.masonry,
    blurb: 'Coating, membrane or brickbat coba quantities for a surface.',
    formula: 'material = area × consumption per m² × coats',
    tags: const ['waterproofing', 'coba', 'membrane', 'apu', 'terrace', 'bathroom', 'coating'],
    fields: [
      const CalcField('area', 'Area to treat', unit: 'm²', initial: 100),
      CalcField.choice('system', 'System', options: const [
        'Cementitious coating (2 coats)',
        'Acrylic / elastomeric coating',
        'APP membrane 3 mm',
        'Brickbat coba 75–100 mm',
        'Crystalline admixture',
        'PU coating',
      ], initialOption: 'Cementitious coating (2 coats)'),
      const CalcField('rate', 'Material rate per unit', unit: '₹', initial: 0, optional: true),
      const CalcField('labour', 'Labour rate per m²', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final a = i.n('area');
      if (a <= 0) return const CalcResult.failed('Enter the area to treat.');
      final sys = i.c('system', 'Cementitious coating (2 coats)');
      final spec = switch (sys) {
        'Acrylic / elastomeric coating' => (0.5, 'L', '20 L drum'),
        'APP membrane 3 mm' => (1.15, 'm²', '10 m² roll'),
        'Brickbat coba 75–100 mm' => (0.09, 'm³', 'per m³ of coba'),
        'Crystalline admixture' => (1.0, 'kg', '25 kg bag'),
        'PU coating' => (1.3, 'kg', '20 kg pack'),
        _ => (1.6, 'kg', '20 kg bag'),
      };
      final per = spec.$1, unit = spec.$2, pack = spec.$3;
      final qty = a * per;
      final rows = <CalcRow>[
        CalcRow('Material required', '${q(qty, 2)} $unit', note: pack, emphasis: true),
        CalcRow('Consumption', '${q(per, 3)} $unit per m²'),
        CalcRow('Area', '${q(a, 2)} m²', note: '${q(Units.sqmToSqft(a), 1)} ft²'),
      ];
      if (sys.startsWith('APP')) rows.add(CalcRow('Rolls of 10 m²', '${(qty / 10).ceil()} nos'));
      if (sys.startsWith('Brickbat')) {
        rows.add(CalcRow('Brickbats (approx.)', '${(qty / 0.0012).ceil()} nos'));
        rows.add(CalcRow('Mortar for coba (1:4)', '${q(qty * 0.35, 3)} m³'));
      }
      final cost = qty * i.n('rate') + a * i.n('labour');
      if (cost > 0) rows.add(CalcRow('Cost', rs(cost), emphasis: true));
      return CalcResult(rows, note: 'Always include a coved fillet at wall junctions and a 24-hour ponding test.');
    },
  ),
  CalcDef(
    id: 'false_ceiling',
    name: 'False Ceiling',
    group: CalcGroup.masonry,
    blurb: 'Board, channel and screw quantities for a gypsum or POP ceiling.',
    formula: 'boards = area ÷ board area; channels = area × running metre factor',
    tags: const ['false ceiling', 'gypsum', 'pop', 'grid', 'channel', 'board', 'interior'],
    fields: [
      const CalcField('area', 'Ceiling area', unit: 'm²', initial: 40),
      CalcField.choice('type', 'Type', options: const ['Gypsum board', 'Grid (600×600 tile)', 'POP on channel'],
          initialOption: 'Gypsum board'),
      const CalcField('wastage', 'Wastage', unit: '%', initial: 8, optional: true),
      const CalcField('rate', 'Rate per m² (all-in)', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final a = i.n('area');
      if (a <= 0) return const CalcResult.failed('Enter the ceiling area.');
      final gross = a * (1 + i.n('wastage') / 100);
      final type = i.c('type', 'Gypsum board');
      final rows = <CalcRow>[
        CalcRow('Area to cover', '${q(gross, 2)} m²', note: '${q(Units.sqmToSqft(gross), 1)} ft²', emphasis: true),
      ];
      if (type == 'Grid (600×600 tile)') {
        rows.add(CalcRow('Tiles 600×600', '${(gross / 0.36).ceil()} nos'));
        rows.add(CalcRow('Main tee (3.6 m)', '${(gross / 0.36 / 3).ceil()} nos'));
        rows.add(CalcRow('Cross tee (0.6 m)', '${(gross / 0.36 * 2).ceil()} nos'));
      } else {
        // Standard gypsum board 1220 × 2440 mm = 2.98 m²
        rows.add(CalcRow('Boards 1220×2440', '${(gross / 2.9768).ceil()} nos'));
        rows.add(CalcRow('Ceiling section (rmt)', '${q(gross * 2.4, 1)} m'));
        rows.add(CalcRow('Intermediate channel (rmt)', '${q(gross * 0.85, 1)} m'));
        rows.add(CalcRow('Perimeter channel (rmt)', '${q(4 * (a * 0.5), 1)} m', note: 'assumes a square room'));
        rows.add(CalcRow('Screws', '${(gross * 18).ceil()} nos'));
        rows.add(CalcRow('Jointing compound', '${q(gross * 0.5, 1)} kg'));
        rows.add(CalcRow('Joint tape', '${q(gross * 1.5, 1)} m'));
      }
      final cost = gross * i.n('rate');
      if (cost > 0) rows.add(CalcRow('Cost', rs(cost), emphasis: true));
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'skirting_moulding',
    name: 'Skirting & Running Length',
    group: CalcGroup.masonry,
    blurb: 'Running metres and piece count for skirting, cornice or beading.',
    formula: 'length = perimeter − door widths, plus wastage',
    tags: const ['skirting', 'cornice', 'beading', 'running metre', 'rft', 'perimeter'],
    fields: [
      const CalcField('l', 'Room length', unit: 'm', initial: 4),
      const CalcField('w', 'Room width', unit: 'm', initial: 3.5),
      const CalcField('doors', 'Number of door openings', initial: 1, integer: true, optional: true),
      const CalcField('doorW', 'Width of one door', unit: 'm', initial: 0.9, optional: true),
      const CalcField('pieceLen', 'Length of one piece', unit: 'm', initial: 0.6, optional: true),
      const CalcField('height', 'Skirting height', unit: 'mm', initial: 100, optional: true),
      const CalcField('rate', 'Rate per running metre', unit: '₹', initial: 0, optional: true),
      const CalcField('wastage', 'Wastage', unit: '%', initial: 5, optional: true),
    ],
    run: (i) {
      final l = i.n('l'), w = i.n('w');
      if (l <= 0 || w <= 0) return const CalcResult.failed('Enter the room length and width.');
      final perimeter = 2 * (l + w);
      final net = (perimeter - i.n('doors') * i.n('doorW')).clamp(0.0, perimeter);
      final gross = net * (1 + i.n('wastage') / 100);
      final pl = i.n('pieceLen');
      final rows = <CalcRow>[
        CalcRow('Running length', '${q(gross, 2)} m', note: '${q(gross / 0.3048, 1)} rft', emphasis: true),
        CalcRow('Room perimeter', '${q(perimeter, 2)} m'),
        CalcRow('After door deduction', '${q(net, 2)} m'),
        if (pl > 0) CalcRow('Pieces of ${q(pl)} m', '${(gross / pl).ceil()} nos'),
        if (i.n('height') > 0) CalcRow('Skirting area', '${q(gross * i.n('height') / 1000, 3)} m²'),
      ];
      final cost = gross * i.n('rate');
      if (cost > 0) rows.add(CalcRow('Cost', rs(cost), emphasis: true));
      return CalcResult(rows);
    },
  ),
  CalcDef(
    id: 'shuttering',
    name: 'Shuttering / Formwork',
    group: CalcGroup.masonry,
    blurb: 'Formwork area, plywood sheets and props for a member.',
    formula: 'sheets = contact area ÷ 2.97 m² per sheet ÷ repetitions',
    tags: const ['shuttering', 'formwork', 'centering', 'plywood', 'props', 'contact area'],
    fields: [
      const CalcField('area', 'Contact area', unit: 'm²', initial: 100),
      const CalcField('repeat', 'Repetitions from one sheet', initial: 6, integer: true),
      const CalcField('nails', 'Nails per m²', unit: 'kg', initial: 0.08, optional: true),
      const CalcField('oil', 'Shuttering oil per m²', unit: 'L', initial: 0.06, optional: true),
      const CalcField('rateSheet', 'Rate per plywood sheet', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final a = i.n('area');
      if (a <= 0) return const CalcResult.failed('Enter the contact area.');
      final rep = i.n('repeat', 1) <= 0 ? 1.0 : i.n('repeat', 1);
      const sheetArea = 1.22 * 2.44;
      final sheets = a / sheetArea / rep;
      final rows = <CalcRow>[
        CalcRow('Plywood sheets', '${sheets.ceil()} nos',
            note: '1220×2440 mm, ${q(rep, 0)} uses each', emphasis: true),
        CalcRow('Contact area', '${q(a, 2)} m²', note: '${q(Units.sqmToSqft(a), 1)} ft²'),
        CalcRow('Props @ 1 per m²', '${a.ceil()} nos'),
        CalcRow('Runners / battens (rmt)', '${q(a * 3.2, 1)} m'),
        if (i.n('nails') > 0) CalcRow('Nails', '${q(a * i.n('nails'), 2)} kg'),
        if (i.n('oil') > 0) CalcRow('Shuttering oil', '${q(a * i.n('oil'), 2)} L'),
      ];
      final cost = sheets.ceil() * i.n('rateSheet');
      if (cost > 0) rows.add(CalcRow('Plywood cost', rs(cost), emphasis: true));
      return CalcResult(rows, note: 'Contact area is only the surface touching the concrete.');
    },
  ),
  CalcDef(
    id: 'excavation',
    name: 'Excavation & Backfill',
    group: CalcGroup.masonry,
    blurb: 'Cut volume, bulked spoil, truck trips and backfill balance.',
    formula: 'volume = L × W × D; loose spoil = volume × bulking factor',
    tags: const ['excavation', 'earthwork', 'digging', 'backfill', 'spoil', 'jcb', 'tipper', 'bulking'],
    fields: [
      const CalcField('l', 'Length', unit: 'm', initial: 20),
      const CalcField('w', 'Width', unit: 'm', initial: 10),
      const CalcField('d', 'Depth', unit: 'm', initial: 1.5),
      CalcField.choice('soil', 'Soil type', options: const [
        'Soft / loose soil (25%)',
        'Ordinary soil (30%)',
        'Hard soil / murum (35%)',
        'Soft rock (45%)',
        'Hard rock (55%)',
      ], initialOption: 'Ordinary soil (30%)'),
      const CalcField('backfill', 'Volume to backfill', unit: 'm³', initial: 0, optional: true),
      const CalcField('truck', 'Tipper capacity', unit: 'm³', initial: 5.5, optional: true),
      const CalcField('rate', 'Excavation rate per m³', unit: '₹', initial: 0, optional: true),
      const CalcField('cartage', 'Cartage rate per trip', unit: '₹', initial: 0, optional: true),
    ],
    run: (i) {
      final l = i.n('l'), w = i.n('w'), d = i.n('d');
      if (l <= 0 || w <= 0 || d <= 0) return const CalcResult.failed('Enter length, width and depth.');
      final vol = l * w * d;
      final bulk = switch (i.c('soil', 'Ordinary soil (30%)')) {
        'Soft / loose soil (25%)' => 1.25,
        'Hard soil / murum (35%)' => 1.35,
        'Soft rock (45%)' => 1.45,
        'Hard rock (55%)' => 1.55,
        _ => 1.30,
      };
      final loose = vol * bulk;
      final backfill = i.n('backfill');
      final dispose = (loose - backfill * bulk).clamp(0.0, loose);
      final cap = i.n('truck', 5.5) <= 0 ? 5.5 : i.n('truck', 5.5);
      final trips = (dispose / cap).ceil();
      final rows = <CalcRow>[
        CalcRow('Excavation volume', '${q(vol, 2)} m³',
            note: '${q(Units.cumToCft(vol), 0)} cft / ${q(Units.cumToBrass(vol), 2)} brass', emphasis: true),
        CalcRow('Loose spoil after bulking', '${q(loose, 2)} m³', note: '× ${q(bulk, 2)}'),
        if (backfill > 0) CalcRow('Reused as backfill', '${q(backfill, 2)} m³'),
        CalcRow('To be carted away', '${q(dispose, 2)} m³'),
        CalcRow('Tipper trips', '$trips trips', note: '${q(cap, 1)} m³ each'),
        CalcRow('Weight of spoil', '${q(vol * 1600 / 1000, 1)} tonne', note: 'at 1600 kg/m³'),
      ];
      final cost = vol * i.n('rate') + trips * i.n('cartage');
      if (cost > 0) rows.add(CalcRow('Cost', rs(cost), emphasis: true));
      return CalcResult(rows, note: 'Add working space beyond the structure line when pricing manual excavation.');
    },
  ),
];
