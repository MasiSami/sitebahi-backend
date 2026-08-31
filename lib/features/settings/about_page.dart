/// About — what this app is, who made it, and the honest small print.
///
/// The small print is deliberate. A few things follow from how this app is built
/// which the user deserves to read plainly rather than discover: the offline
/// activation code can be minted by anyone who decompiles the build, the ledger
/// lives only on the device unless a backup is kept somewhere, and — in a build
/// that carries an endpoint — the account's name and email are sent to the
/// publisher while nothing from the ledger ever is.
///
/// The notes are storefront- and endpoint-aware. A Play or App Store build has no
/// paid tier — see [AppConfig.store] — so the activation and UPI notes describe
/// something that does not exist in it, and a build with no [AppConfig.eventsUrl]
/// really does send nothing at all. Printing either claim in the build it is false
/// for would be the same kind of untruth this page exists to avoid.
library;

import 'package:flutter/material.dart';

import '../../app/routes.dart';
import '../../core/brand.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('About ${AppConfig.appName}')),
      body: ListView(
        children: [
          PageBody(
            maxWidth: 720,
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Column(
                    children: [
                      const SbAppIcon(size: 78, shadow: true),
                      Gap.m,
                      const SbWordmark(size: 30),
                      Text(AppConfig.appTagline, style: th.textTheme.bodyMedium),
                      const SizedBox(height: 4),
                      Text('Version ${AppConfig.appVersion}', style: th.textTheme.labelSmall),
                    ],
                  ),
                ),
                Gap.xl,
                _Para(
                  'What it is',
                  '${AppConfig.appName} keeps every construction site\'s money in one '
                      'ledger — daily labour, material, machinery and other spend on one '
                      'side, money received on the other, and the profit on each site '
                      'worked out for you. It runs on your phone, your tablet and your PC, '
                      'and it works with no internet.',
                ),
                _Para(
                  'Your data stays with you',
                  'Your ledger — every site, every day, every rupee, every photo — is '
                      'stored only on this device and is never sent anywhere. That is '
                      'private by default, but it also means if the device is lost and you '
                      'have no backup, the data is gone. Take a backup from Settings ▸ '
                      'Your data and keep it somewhere safe.',
                ),
                _Note(
                  Icons.person_outline,
                  'Your account',
                  'Your email address is the name on your ledger and your password is what '
                      'opens it. The password is never stored — only a slow, salted '
                      'PBKDF2-SHA256 hash of it, which cannot be turned back into the '
                      'password. If you forget it, ask the publisher for a reset code; '
                      'there is no mail server here to send you one automatically. To stop '
                      'someone else opening the app on this device, set a PIN in Settings ▸ '
                      'App lock.',
                ),
                // Truthful either way, and decided at build time rather than
                // hedged: a build with no endpoint compiled in genuinely sends
                // nothing, and telling those users that their name was uploaded
                // would be its own untruth. See AppConfig.eventsUrl.
                if (AppConfig.eventsUrl.isNotEmpty)
                  _Note(
                    Icons.cloud_upload_outlined,
                    'What the publisher can see',
                    'When you sign up, sign in, start the trial or buy Pro, this app tells '
                        'the publisher your name and email address and which of those things '
                        'happened. That is all it sends — and it is how support can answer '
                        'you and confirm a payment. Nothing out of your ledger goes with it: '
                        'no site, no client, no worker, no amount you have entered, no photo. '
                        'Deleting your account from Profile ▸ Account wipes this device and '
                        'tells the publisher to remove their copy.',
                  )
                else
                  _Note(
                    Icons.cloud_off_outlined,
                    'Nothing is sent anywhere',
                    'This build has no address to send anything to. Not your name, not your '
                        'email, not one figure out of your ledger. It works with the phone in '
                        'flight mode from the day you install it to the day you stop.',
                  ),

                if (!AppConfig.isStoreBuild) ...[
                  _Note(
                    Icons.verified_user_outlined,
                    'Offline activation',
                    'Because nothing here can check a bank account, Pro is activated with a '
                        'code the owner gives you after looking at their statement. A determined '
                        'person who decompiles the app could generate their own code; closing '
                        'that gap needs a real server, which a free app does not run.',
                  ),
                  _Note(
                    Icons.account_balance_outlined,
                    'Payments',
                    'Subscription payments go straight to the publisher\'s bank account by '
                        'UPI, with no gateway in between. Where the money goes is fixed when '
                        'the app is built — it is not a setting, so nothing on this device can '
                        'redirect it.',
                  ),
                ] else
                  _Note(
                    Icons.all_inclusive_rounded,
                    'Everything is included',
                    'This is the ${AppConfig.store == 'play' ? 'Google Play' : 'App Store'} '
                        'edition. There is no paid tier in it and nothing to buy — every '
                        'feature, every calculator and any number of sites are simply on.',
                  ),
                Gap.l,
                OutlinedButton.icon(
                  onPressed: () => Navigator.pushNamed(context, Routes.privacy),
                  icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                  label: const Text('Privacy policy'),
                ),
                Gap.xl,
                Center(
                  child: Text(
                    'Built for the people who actually run the sites.',
                    style: th.textTheme.labelSmall,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Para extends StatelessWidget {
  final String title;
  final String body;
  const _Para(this.title, this.body);

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: th.textTheme.titleMedium),
          const SizedBox(height: 5),
          Text(body, style: th.textTheme.bodyMedium?.copyWith(color: Tint.body(context), height: 1.45)),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _Note(this.icon, this.title, this.body);

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Tint.primary(context).withValues(alpha: .5),
        borderRadius: R.rInput,
        border: Border.all(color: AppColor.primary.withValues(alpha: .18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Tint.onPrimary(context)),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: th.textTheme.titleSmall),
                const SizedBox(height: 3),
                Text(body, style: th.textTheme.labelMedium?.copyWith(color: Tint.body(context), height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
