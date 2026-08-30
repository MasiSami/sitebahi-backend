/// The privacy policy, readable with no internet.
///
/// The same words the store listing links to — both faces are generated from
/// [Legal.privacy] so they cannot drift apart. On a site with no signal, "read
/// our policy on the web" is not an answer, and both stores are satisfied by a
/// reachable URL *and* happier for the copy being in the app.
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/legal.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy policy')),
      body: ListView(
        children: [
          PageBody(
            maxWidth: 720,
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Tint.primary(context).withValues(alpha: .5),
                    borderRadius: R.rCard,
                    border: Border.all(color: AppColor.primary.withValues(alpha: .18)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 18, color: Tint.onPrimary(context)),
                          Gap.s,
                          Text('${AppConfig.appName} ${AppConfig.appVersion}',
                              style: th.textTheme.titleSmall),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Last updated ${Legal.privacyUpdated}',
                        style: th.textTheme.labelSmall,
                      ),
                      Gap.s,
                      Text(
                        Legal.privacyIntro,
                        style: th.textTheme.bodyMedium?.copyWith(color: Tint.body(context), height: 1.45),
                      ),
                    ],
                  ),
                ),
                Gap.l,
                for (final s in Legal.privacy) ...[
                  Text(s.heading, style: th.textTheme.titleMedium),
                  const SizedBox(height: 5),
                  for (final p in s.paragraphs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        p,
                        style: th.textTheme.bodyMedium?.copyWith(color: Tint.body(context), height: 1.45),
                      ),
                    ),
                  Gap.m,
                ],
                const Divider(),
                Gap.m,
                Text('Questions', style: th.textTheme.titleMedium),
                const SizedBox(height: 5),
                Text(
                  'Write to ${AppConfig.supportEmail} and a person will answer.',
                  style: th.textTheme.bodyMedium?.copyWith(color: Tint.body(context), height: 1.45),
                ),
                Gap.m,
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _open(context, 'mailto:${AppConfig.supportEmail}'),
                        icon: const Icon(Icons.mail_outline_rounded, size: 18),
                        label: const Text('Email support'),
                      ),
                    ),
                    Gap.m,
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _open(context, AppConfig.privacyPolicyUrl),
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: const Text('Open online'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      showSnack(context, 'Nothing on this device could open that link.', error: true);
    }
  }
}
