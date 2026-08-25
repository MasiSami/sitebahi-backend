/// About — what this app is, who made it, and the honest small print.
///
/// The small print is deliberate. SITEBAHI is a free, sideloaded, offline app
/// with no server, and a few things follow from that which the user deserves to
/// read plainly rather than discover: Demo OTP is not real SMS, the offline
/// activation code can be minted by anyone who decompiles the build, and the
/// data lives only on the device unless a backup is kept somewhere.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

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
                      Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(color: AppColor.primary, borderRadius: BorderRadius.circular(20)),
                        child: const Center(
                          child: Text('SB',
                              style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      Gap.m,
                      Text(AppConfig.appName, style: th.textTheme.headlineSmall),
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
                  'There is no ${AppConfig.appName} server. Everything you enter is stored '
                      'only on this device. That is private by default — but it also means '
                      'if the device is lost and you have no backup, the data is gone. '
                      'Take a backup from Settings ▸ Your data and keep it somewhere safe.',
                ),
                _Note(
                  Icons.sms_outlined,
                  'Demo sign-in',
                  'By default the app uses a demo OTP that works offline — no real SMS is '
                      'sent. Switch to Firebase in Settings once real SMS credentials are '
                      'added to the build.',
                ),
                _Note(
                  Icons.verified_user_outlined,
                  'Offline activation',
                  'Because there is no server, Pro can be activated offline with a code '
                      'the owner gives you after checking their bank statement. A determined '
                      'person who decompiles the app could generate their own code; closing '
                      'that gap needs a server, which a free app does not run.',
                ),
                _Note(
                  Icons.account_balance_outlined,
                  'Payments',
                  'UPI payments go straight to the owner\'s bank account with no gateway '
                      'in between. Card and net-banking need a Razorpay key, added in '
                      'Settings ▸ Payment setup.',
                ),
                Gap.l,
                _LinkRow(
                  icon: Icons.mail_outline_rounded,
                  label: AppConfig.supportEmail,
                  onTap: () => launchUrl(Uri(scheme: 'mailto', path: AppConfig.supportEmail)),
                  onCopy: () => Clipboard.setData(const ClipboardData(text: AppConfig.supportEmail)),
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
          Text(body, style: th.textTheme.bodyMedium?.copyWith(color: AppColor.body, height: 1.45)),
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
        color: AppColor.primaryTint.withValues(alpha: .5),
        borderRadius: R.rInput,
        border: Border.all(color: AppColor.primary.withValues(alpha: .18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColor.primaryDark),
          Gap.m,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: th.textTheme.titleSmall),
                const SizedBox(height: 3),
                Text(body, style: th.textTheme.labelMedium?.copyWith(color: AppColor.body, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback onCopy;
  const _LinkRow({required this.icon, required this.label, required this.onTap, required this.onCopy});

  @override
  Widget build(BuildContext context) {
    return SbCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        children: [
          Icon(icon, size: 19, color: AppColor.primaryDark),
          Gap.m,
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
          IconButton(
            tooltip: 'Copy',
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded, size: 17, color: AppColor.faint),
          ),
        ],
      ),
    );
  }
}
