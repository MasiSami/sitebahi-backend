/// Turns lib/core/legal.dart into the static pages the two stores insist on.
///
///     dart run scripts/gen_legal_html.dart
///
/// Writes site/index.html, site/privacy.html and site/support.html. Publish that
/// folder as a GitHub Pages site named `sitebahi.github.io` and the URLs already
/// compiled into the app — AppConfig.privacyPolicyUrl and the ones in
/// store/play/listing.txt and store/appstore/listing.txt — resolve.
///
/// WHY GENERATE RATHER THAN HAND-WRITE
/// Play blocks a release without a reachable privacy policy and App Store
/// Connect blocks a submission without one; the app also renders the same words
/// offline at Settings ▸ About ▸ Privacy. Two hand-kept copies drift, and the
/// one that goes stale is always the one on the web, because nobody opens it.
/// Here there is one source: [Legal].
///
/// The anchor `#delete` on the deletion section is load-bearing. Play's Data
/// safety form takes a "how does a user delete their data" URL and that is the
/// exact link given in store/play/data-safety.md.
library;

import 'dart:convert';
import 'dart:io';

import 'package:sitebahi/core/config.dart';
import 'package:sitebahi/core/legal.dart';

void main(List<String> args) {
  final outDir = Directory(args.isNotEmpty ? args.first : 'site');
  outDir.createSync(recursive: true);

  _write(outDir, 'privacy.html', _privacyPage());
  _write(outDir, 'support.html', _supportPage());
  _write(outDir, 'index.html', _indexPage());

  stdout.writeln('\n  Publish ${outDir.path}\\ as https://sitebahi.github.io/ —');
  stdout.writeln('  create a GitHub repository named exactly sitebahi.github.io,');
  stdout.writeln('  put these files at its root, and Pages serves them within a');
  stdout.writeln('  minute. Both store consoles then accept the policy URL.\n');
}

void _write(Directory dir, String name, String html) {
  final f = File('${dir.path}${Platform.pathSeparator}$name');
  f.writeAsStringSync(html, encoding: utf8, flush: true);
  stdout.writeln('  wrote ${f.path}  (${html.length} bytes)');
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// The page shell.
///
/// One file, no external stylesheet, no font download, no script: the pages are
/// read on a phone with one bar of signal, and a policy that will not paint is
/// the same as a policy that is not there. `prefers-color-scheme` is respected
/// because the app has a dark theme and the site should not flash white.
String _page(String title, String body) => '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${_esc(title)} — ${_esc(AppConfig.appName)}</title>
<style>
  :root { color-scheme: light dark; --ink:#14181f; --dim:#5a6472; --bg:#fff; --line:#e5e8ee; --accent:#0b6b4f; }
  @media (prefers-color-scheme: dark) {
    :root { --ink:#e9edf3; --dim:#9aa5b4; --bg:#12151a; --line:#252b34; --accent:#4bd0a0; }
  }
  * { box-sizing: border-box; }
  body { margin:0; background:var(--bg); color:var(--ink);
         font:16px/1.62 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Arial,sans-serif; }
  main { max-width:44rem; margin:0 auto; padding:2.2rem 1.25rem 4rem; }
  header { border-bottom:1px solid var(--line); padding-bottom:1.1rem; margin-bottom:1.6rem; }
  .brand { font-weight:700; letter-spacing:.14em; font-size:.86rem; color:var(--accent); }
  h1 { font-size:1.7rem; line-height:1.25; margin:.5rem 0 .3rem; }
  h2 { font-size:1.12rem; margin:2.1rem 0 .5rem; }
  p, li { color:var(--ink); }
  .dim { color:var(--dim); font-size:.92rem; }
  a { color:var(--accent); }
  ul { padding-left:1.15rem; }
  footer { margin-top:3rem; padding-top:1.1rem; border-top:1px solid var(--line); }
  code { background:rgba(127,127,127,.14); padding:.1rem .32rem; border-radius:.28rem; }
</style>
</head>
<body>
<main>
$body
<footer class="dim">
  <p><a href="index.html">Home</a> &middot; <a href="privacy.html">Privacy</a>
     &middot; <a href="support.html">Support</a></p>
  <p>${_esc(AppConfig.appName)} &middot; ${_esc(AppConfig.supportEmail)}</p>
</footer>
</main>
</body>
</html>
''';

/// `#delete` for the deletion section, a slug of the heading for the rest.
String _anchor(String heading) {
  if (heading.toLowerCase().startsWith('deleting')) return 'delete';
  return heading.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
}

String _privacyPage() {
  final b = StringBuffer()
    ..writeln('<header>')
    ..writeln('  <div class="brand">${_esc(AppConfig.appName)}</div>')
    ..writeln('  <h1>Privacy policy</h1>')
    ..writeln('  <p class="dim">Last updated ${_esc(Legal.privacyUpdated)}</p>')
    ..writeln('</header>')
    ..writeln('<p>${_esc(Legal.privacyIntro)}</p>');

  for (final s in Legal.privacy) {
    b.writeln('<h2 id="${_anchor(s.heading)}">${_esc(s.heading)}</h2>');
    for (final para in s.paragraphs) {
      b.writeln('<p>${_esc(para)}</p>');
    }
  }

  // Not part of Legal.privacy because it is about this page, not about the app.
  b
    ..writeln('<h2 id="contact">Contact</h2>')
    ..writeln('<p>Questions about this policy, or about data held on your own '
        'device: <a href="mailto:${_esc(AppConfig.supportEmail)}">'
        '${_esc(AppConfig.supportEmail)}</a>. Replies come from a person.</p>');

  return _page('Privacy policy', b.toString());
}

/// The support page. Apple requires a support URL for every listing, and a page
/// that only repeats the email address wastes the visit — the questions below
/// are the ones that actually arrive.
String _supportPage() {
  final mail = _esc(AppConfig.supportEmail);
  final body = '''
<header>
  <div class="brand">${_esc(AppConfig.appName)}</div>
  <h1>Support</h1>
  <p class="dim">Email <a href="mailto:$mail">$mail</a> — please say which
     device (Android, iPhone or Windows) and what you were doing.</p>
</header>

<h2>Signing in asks for a mobile number. Where is the OTP?</h2>
<p>There is none. SITEBAHI keeps every rupee on your own device, so the number
   names your ledger rather than proving who you are — no SMS is sent and nothing
   is checked over the internet. Any Indian 10-digit number works, and the same
   number always opens the same ledger on that device.</p>
<p>To stop someone else opening the app, set a PIN at
   <em>Settings &#9656; Your account &#9656; App lock</em>. That PIN is the real
   lock; it is stored only as a one-way fingerprint and cannot be recovered, so
   write it down.</p>

<h2>Does it work without internet?</h2>
<p>Entirely. Every screen, every calculator, every report and every PDF works
   with the network off. Nothing syncs, so nothing waits for a signal.</p>

<h2>I changed phones. How do I move my data?</h2>
<p><em>Settings &#9656; Your data &#9656; Back up now</em> writes one file. Copy
   it across however you like, then <em>Restore from a backup</em> on the new
   device. Because there is no server, this is the only way data moves — which is
   also why it cannot be read in transit by anyone.</p>

<h2>How do I delete everything?</h2>
<p><em>Profile &#9656; Account &#9656; Delete my account</em> erases the account
   and every site, day, entry, bill, payment and attachment belonging to it from
   the device, immediately. Uninstalling removes the database file too.
   See <a href="privacy.html#delete">the policy</a>.</p>

<h2>Is there a subscription?</h2>
<p>Not in the Google Play or App Store editions: every feature is included and
   there is nothing to buy inside the app.</p>

<h2>A calculator gave a number I did not expect</h2>
<p>Every calculator shows the formula and the assumptions it used underneath the
   result. Send that screen with your own working and it gets checked properly —
   site arithmetic is the part of this app that has to be right.</p>
''';
  return _page('Support', body);
}

/// The landing page.
///
/// Both consoles follow the privacy URL, and a reviewer who lands on a bare
/// policy with no site around it treats the listing as abandoned. It also has to
/// be honest: there are no store links here, because until the listings are live
/// a dead "Get it on Google Play" button is worse than none. What it does say is
/// what the app is, that it needs no account server, and where the two required
/// pages are.
String _indexPage() {
  final mail = _esc(AppConfig.supportEmail);
  final body = '''
<header>
  <div class="brand">${_esc(AppConfig.appName)}</div>
  <h1>${_esc(AppConfig.appTagline)}</h1>
  <p class="dim">A site diary and a money ledger in one app, for contractors and
     site supervisors. Version ${_esc(AppConfig.appVersion)} — Android, iPhone
     and Windows.</p>
</header>

<h2>What it does</h2>
<ul>
  <li>A day register per site: attendance with half-days and overtime, labour,
      contractor, material, machinery, fuel and transport.</li>
  <li>Every day rolls up into the site total by itself, with paid and unpaid
      split out, so what is still owed is never a guess.</li>
  <li>Vendor bills, RA bills and measurements; payments in and out with the UTR
      kept against each one.</li>
  <li>PDF and Excel export of every register, straight from the share sheet.</li>
  <li>120+ site calculators — concrete and mortar mixes, steel weight and bar
      bending, brickwork, plaster, tiles, excavation, loads, rate and margin —
      plus your own formulas.</li>
</ul>

<h2>It works with no signal</h2>
<p>There is no ${_esc(AppConfig.appName)} server. The ledger is a database file in
   the app's own private storage on your device, so every screen, every report and
   every calculator works in airplane mode. Nothing syncs, so nothing waits.</p>
<p>Moving to a new phone is <em>Settings &#9656; Your data &#9656; Back up now</em>,
   copy the file across, then <em>Restore from a backup</em>.</p>

<h2>Pages the app links to</h2>
<ul>
  <li><a href="privacy.html">Privacy policy</a> — including
      <a href="privacy.html#delete">how to delete everything</a>.</li>
  <li><a href="support.html">Support</a> — the questions that actually arrive.</li>
</ul>

<h2>Contact</h2>
<p><a href="mailto:$mail">$mail</a>. Replies come from a person.</p>
''';
  return _page(AppConfig.appTagline, body);
}
