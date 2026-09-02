/// The owner's screen: who signed up, who is coming back, and who paid.
///
/// WHY IT EXISTS
/// Every rupee in this app belongs to somebody else's site, and none of it
/// leaves their phone. But the publisher of a paid app has to be able to answer
/// four questions, and no amount of local data can answer them, because they are
/// about other people's devices:
///
///     how many people have signed up, and who?
///     is anybody still using it?
///     who says they have paid, and what is their reference?
///     how much money has actually been confirmed?
///
/// This screen answers those four and deliberately nothing else. It cannot open
/// anybody's ledger, see a site, change a subscription or reset a password. It is
/// a reader.
///
/// TWO SOURCES, AND THE SCREEN SAYS WHICH ONE IT IS SHOWING
/// A build compiled with no `SITEBAHI_EVENTS_URL` still records every event into
/// the outbox on the device it happened on. So "This device" always works, with
/// no internet and no backend at all, and is what answers a support call about
/// the phone in your hand.
///
/// "Everyone" needs the endpoint and the owner key, and is the answer to the
/// questions above. The key is typed once and kept on this device; it grants
/// reading and nothing else, and it is not compiled into anybody's copy of the
/// app — a build handed to a hundred users can post events and cannot read one.
///
/// HOW TO GET HERE
/// Settings, then a long press on the version line at the very bottom. It is not
/// a visible row because it is not for the user holding the phone, and a row
/// labelled "Master admin" on a customer's device is an invitation to poke at it.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/state.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/cloud_ledger.dart';
import '../../services/events_api.dart';
import '../../ui/widgets.dart';

/// Which pile of events is on screen.
enum AdminSource { device, everyone }

/// The filter chips. `all` first because the commonest use is scrolling the
/// newest few and seeing what has happened.
enum AdminFilter { all, signups, logins, money }

class MasterAdminPage extends StatefulWidget {
  const MasterAdminPage({super.key});

  @override
  State<MasterAdminPage> createState() => _MasterAdminPageState();
}

class _MasterAdminPageState extends State<MasterAdminPage> {
  final _key = TextEditingController();

  AdminSource _source = AdminSource.device;
  AdminFilter _filter = AdminFilter.all;

  List<CloudRecord> _events = const [];
  ({int waiting, int stuck, int sent})? _queue;

  bool _busy = true;
  String? _error;

  bool get _wired => EventUpload.url.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _first();
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  /// Opens on whichever source can actually show something. A wired build with a
  /// remembered key opens on the real list; anything else opens on this device,
  /// because an empty screen with a text field on it looks broken.
  Future<void> _first() async {
    final saved = await context.read<AppState>().settings.get(SKey.ownerKey) ?? '';
    _key.text = saved;
    _source = _wired && saved.isNotEmpty ? AdminSource.everyone : AdminSource.device;
    await _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final queue = await CloudLedger.status();
      final list = _source == AdminSource.device
          ? await CloudLedger.recent(limit: 500)
          : await EventsApi.fetch(ownerKey: _key.text.trim());
      if (!mounted) return;
      setState(() {
        _events = list;
        _queue = queue;
        _busy = false;
      });
    } on EventsApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not read the list. $e';
      });
    }
  }

  Future<void> _useKey() async {
    final k = _key.text.trim();
    if (k.isEmpty) return;
    await context.read<AppState>().settings.set(SKey.ownerKey, k);
    setState(() => _source = AdminSource.everyone);
    await _load();
  }

  // ---- reading the pile ----------------------------------------------------

  List<CloudRecord> get _shown {
    final list = switch (_filter) {
      AdminFilter.all => _events,
      AdminFilter.signups => _events.where((e) => e.event == CloudEventKind.signup),
      AdminFilter.logins => _events.where((e) => e.event == CloudEventKind.login),
      AdminFilter.money => _events.where((e) => _isMoney(e.event)),
    };
    return list.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  static bool _isMoney(CloudEventKind? k) =>
      k == CloudEventKind.paymentClaimed ||
      k == CloudEventKind.paymentConfirmed ||
      k == CloudEventKind.proActivated;

  /// The four numbers at the top.
  ///
  /// `people` counts accounts and not events, because twenty sign-ins from one
  /// account is one customer. `confirmed` only counts [CloudEventKind
  /// .paymentConfirmed] — a claim is somebody saying they paid, and adding those
  /// up would be a revenue figure made of hope.
  ({int people, int active7d, int paid, int confirmedPaise}) get _totals {
    final people = <String>{};
    final active = <String>{};
    final paid = <String>{};
    var paise = 0;
    final week = DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
    for (final e in _events) {
      if (e.accountId.isEmpty) continue;
      people.add(e.accountId);
      if (e.createdAt >= week) active.add(e.accountId);
      if (e.event == CloudEventKind.paymentConfirmed) {
        paid.add(e.accountId);
        paise += e.paise ?? 0;
      }
    }
    return (people: people.length, active7d: active.length, paid: paid.length, confirmedPaise: paise);
  }

  // ---- screen --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Master admin'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            tooltip: 'Refresh',
            style: Tint.iconAction(context),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshWrap(
        onRefresh: _load,
        child: SingleChildScrollView(
          child: PageBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sourcePicker(),
                Gap.l,
                if (_source == AdminSource.everyone && !_wired) _noEndpoint() else ..._list(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _list() => [
        if (_error != null) ...[
          ErrorState(title: 'Could not read the list', message: _error!, onRetry: _load),
          Gap.l,
        ] else if (_busy) ...[
          const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: LoadingState()),
        ] else ...[
          _summary(),
          Gap.l,
          _filters(),
          Gap.m,
          if (_shown.isEmpty)
            EmptyState(
              icon: Icons.people_outline_rounded,
              title: _source == AdminSource.device ? 'Nothing on this device yet' : 'No events yet',
              message: _source == AdminSource.device
                  ? 'Sign-ups, sign-ins and payments made on this device show up here.'
                  : 'Nobody has signed up on a build that points at this endpoint yet.',
              compact: true,
            )
          else
            for (final e in _shown) ...[_EventCard(e), const SizedBox(height: 8)],
          Gap.l,
          _queueNote(),
        ],
      ];

  /// Which source, and — when it is "Everyone" — the key that unlocks it.
  Widget _sourcePicker() => SbCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChipRow<AdminSource>(
              value: _source,
              options: const [
                (AdminSource.device, 'This device'),
                (AdminSource.everyone, 'Everyone'),
              ],
              onChanged: (s) {
                setState(() => _source = s);
                if (s == AdminSource.device || _key.text.trim().isNotEmpty) _load();
              },
            ),
            Gap.s,
            Text(
              _source == AdminSource.device
                  ? 'Sign-ups, sign-ins and payments that happened on this phone or PC. '
                      'Works with no internet, and is what answers a call about this device.'
                  : 'Every device that is running a build pointed at your endpoint.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_source == AdminSource.everyone && _wired) ...[
              Gap.m,
              SbPasswordField(
                controller: _key,
                label: 'Owner key',
                hint: 'The key you set in the script',
                onSubmitted: (_) => _useKey(),
              ),
              Gap.s,
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _useKey,
                  icon: const Icon(Icons.lock_open_rounded, size: 17),
                  label: const Text('Read the list'),
                ),
              ),
            ],
          ],
        ),
      );

  /// Shown when "Everyone" is asked for on a build that has no endpoint. It says
  /// what to do rather than showing an empty list, because an empty list here
  /// reads as "nobody has signed up" when the truth is "nothing was ever sent".
  Widget _noEndpoint() => SbCard(
        borderColor: AppColor.warning,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.cloud_off_rounded, size: 18, color: AppColor.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('This build has no endpoint',
                      style: Theme.of(context).textTheme.titleSmall),
                ),
              ],
            ),
            Gap.s,
            Text(
              'Nothing has been sent anywhere, so there is no combined list to read — '
              'and nothing has been lost either. Every event is still queued on the '
              'device it happened on, and the first build that carries an endpoint '
              'uploads the backlog with its original dates.\n\n'
              'To turn it on: follow docs/OWNER-BACKEND.md to publish the sheet script, '
              'then rebuild with --dart-define=SITEBAHI_EVENTS_URL=<the /exec URL>.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Gap.m,
            OutlinedButton.icon(
              onPressed: () => setState(() => _source = AdminSource.device),
              icon: const Icon(Icons.smartphone_rounded, size: 17),
              label: const Text('Show this device instead'),
            ),
          ],
        ),
      );

  Widget _summary() {
    final t = _totals;
    return AutoGrid(
      minTileWidth: 150,
      children: [
        SbCard(child: StatTile(label: 'Accounts', value: '${t.people}', icon: Icons.person_outline_rounded)),
        SbCard(
          child: StatTile(
            label: 'Active, 7 days',
            value: '${t.active7d}',
            icon: Icons.bolt_outlined,
          ),
        ),
        SbCard(
          child: StatTile(
            label: 'Paid',
            value: '${t.paid}',
            icon: Icons.workspace_premium_outlined,
            valueColor: t.paid > 0 ? AppColor.success : null,
          ),
        ),
        SbCard(
          child: StatTile(
            label: 'Confirmed',
            value: Fmt.moneyShort(t.confirmedPaise),
            sub: 'money actually received',
            icon: Icons.currency_rupee_rounded,
            valueColor: t.confirmedPaise > 0 ? AppColor.success : null,
          ),
        ),
      ],
    );
  }

  Widget _filters() => ChipRow<AdminFilter>(
        value: _filter,
        options: const [
          (AdminFilter.all, 'Everything'),
          (AdminFilter.signups, 'Sign-ups'),
          (AdminFilter.logins, 'Sign-ins'),
          (AdminFilter.money, 'Money'),
        ],
        onChanged: (f) => setState(() => _filter = f),
      );

  /// The state of this device's outbox. Worth a line even on the "Everyone" view:
  /// "waiting 40" is the difference between nobody using the app and nobody
  /// having had signal.
  Widget _queueNote() {
    final q = _queue;
    if (q == null) return const SizedBox.shrink();
    final th = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'This device: ${q.sent} sent, ${q.waiting} waiting'
          '${q.stuck > 0 ? ', ${q.stuck} given up on' : ''}'
          '${EventUpload.state == UploadState.live ? '' : ' — no endpoint, so nothing is being sent'}.',
          style: th.textTheme.labelSmall,
        ),
        // Offered only when there is something to move, and offered at all because
        // the commonest cause of a row giving up is a deploy setting the owner can
        // fix in ten seconds — after which these are the records from before the
        // fix, and there is otherwise nothing anywhere that will ever send them.
        if (q.stuck > 0)
          TextButton(
            onPressed: _busy ? null : _retryStuck,
            child: Text('Try the ${q.stuck} given up on again'),
          ),
      ],
    );
  }

  Future<void> _retryStuck() async {
    final moved = await CloudLedger.retryStuck();
    await CloudLedger.flush();
    if (!mounted) return;
    // Read the queue back rather than assuming: flush may have sent all of them,
    // some of them, or none, and the count on screen has to be the real one.
    await _load();
    if (!mounted) return;
    final q = _queue;
    showSnack(
      context,
      moved == 0
          ? 'Nothing was waiting to be tried again.'
          : q != null && q.stuck == 0
              ? 'Sent.'
              : 'Tried $moved again. ${q?.stuck ?? moved} still will not go up — '
                  'check that the web app is deployed with access set to Anyone.',
    );
  }
}

/// One event. The line the owner actually reads is "who", so it is the title;
/// what happened is a coloured pill, and the money and the UTR — the two things
/// a payment call is about — sit underneath where they can be copied.
class _EventCard extends StatelessWidget {
  const _EventCard(this.e);

  final CloudRecord e;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final look = _look(e.event);
    final utr = e.data['utr'];
    final coupon = e.data['coupon'];
    return SbCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      // Long press rather than a menu: one gesture, and what it copies is the
      // whole line, which is what gets pasted into a WhatsApp reply.
      onLongPress: () async {
        await Clipboard.setData(ClipboardData(text: _copyText()));
        if (context.mounted) showSnack(context, 'Copied.');
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(look.icon, size: 17, color: look.tone.color),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.who,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: th.textTheme.titleSmall),
                    if (e.name != null && e.name != e.who)
                      Text(e.name!, style: th.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(look.tone, label: look.label, dense: true),
            ],
          ),
          Gap.xs,
          Row(
            children: [
              Expanded(
                child: Text(Fmt.dateTime(e.createdAt), style: th.textTheme.labelSmall),
              ),
              if (e.paise != null)
                Text(
                  Fmt.money(e.paise!),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: e.event == CloudEventKind.paymentConfirmed
                        ? AppColor.success
                        : th.colorScheme.onSurface,
                  ),
                ),
            ],
          ),
          if (utr is String && utr.isNotEmpty) ...[
            Gap.xs,
            Text('UTR $utr', style: th.textTheme.bodySmall),
          ],
          if (coupon is String && coupon.isNotEmpty)
            Text('Coupon $coupon', style: th.textTheme.bodySmall),
        ],
      ),
    );
  }

  String _copyText() {
    final bits = <String>[
      e.who,
      _look(e.event).label,
      Fmt.dateTime(e.createdAt),
      if (e.paise != null) Fmt.money(e.paise!),
      if (e.data['utr'] is String) 'UTR ${e.data['utr']}',
    ];
    return bits.join(' · ');
  }

  /// One place that decides what each kind is called, what colour it is, and
  /// which icon it gets, so the pill, the icon and the copied line can never
  /// disagree with each other.
  ///
  /// A sign-in is deliberately the quietest tone on the screen. It is the most
  /// frequent event by far, and if it were coloured it would drown out the one
  /// event that asks the owner to do something.
  static ({String label, IconData icon, StatusTone tone}) _look(CloudEventKind? k) => switch (k) {
        CloudEventKind.signup =>
          (label: 'Signed up', icon: Icons.person_add_alt_1_rounded, tone: StatusTone.completed),
        CloudEventKind.login =>
          (label: 'Signed in', icon: Icons.login_rounded, tone: StatusTone.pending),
        CloudEventKind.trialStarted =>
          (label: 'Trial', icon: Icons.timer_outlined, tone: StatusTone.delayed),
        // The one event that asks the owner to do something: check the bank, then
        // mint a code. So it gets the tone that means "waiting on you".
        CloudEventKind.paymentClaimed =>
          (label: 'Says paid', icon: Icons.pending_actions_rounded, tone: StatusTone.delayed),
        CloudEventKind.paymentConfirmed =>
          (label: 'Paid', icon: Icons.verified_rounded, tone: StatusTone.active),
        CloudEventKind.proActivated =>
          (label: 'Pro on', icon: Icons.workspace_premium_rounded, tone: StatusTone.active),
        CloudEventKind.accountDeleted =>
          (label: 'Deleted', icon: Icons.person_off_outlined, tone: StatusTone.inactive),
        // Not red. One of these is somebody who forgot their own password; it is a
        // run of them that means something, and red on the first would train the
        // owner to ignore the colour.
        CloudEventKind.securityLockout =>
          (label: 'Blocked', icon: Icons.shield_outlined, tone: StatusTone.delayed),
        // A build newer than this screen. Show it rather than hide it.
        null => (label: 'Event', icon: Icons.circle_outlined, tone: StatusTone.pending),
      };
}
