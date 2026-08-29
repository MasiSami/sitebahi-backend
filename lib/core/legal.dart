/// The privacy policy and the terms, as data.
///
/// Deliberately Flutter-free, exactly like `services/activation.dart`, so
/// `dart run scripts/gen_legal_html.dart` can turn the same words into the
/// `privacy.html` that Google Play and App Store Connect both insist on
/// pointing at. Two copies of a policy drift, and the one the stores read is
/// the one that would end up stale.
///
/// The content is short because there is very little to say: the app has no
/// server, so it collects nothing. Every store asks the question anyway.
library;

class LegalSection {
  final String heading;
  final List<String> paragraphs;
  const LegalSection(this.heading, this.paragraphs);
}

class Legal {
  const Legal._();

  /// Bump when the wording changes materially. Shown on both faces of the
  /// policy so a user can tell which version they read.
  static const privacyUpdated = '29 August 2026';

  static const privacyIntro =
      'SITEBAHI is a construction site ledger that runs entirely on your own '
      'device. It has no accounts server, no analytics service and no advertising '
      'network. This policy exists because app stores require one, and because you '
      'are owed a plain answer to "where does my data go".';

  static const privacy = <LegalSection>[
    LegalSection('The short answer', [
      'Nothing you type into SITEBAHI leaves your device unless you export or back '
          'it up yourself. We do not receive it, cannot read it and never see it.',
    ]),
    LegalSection('What SITEBAHI stores, and where', [
      'Your mobile number and name, your firm details, your sites, daily entries, '
          'labour and contractor records, materials, machinery, measurements, bills, '
          'payments and any photos or documents you attach are written to a database '
          'file in this app\'s private storage on this device.',
      'On Android and iOS that folder belongs to the app and other apps cannot read '
          'it. On Windows it sits in your own user profile.',
      'The app-lock PIN, if you set one, is stored only as a one-way PBKDF2-SHA256 '
          'fingerprint with a random salt. The PIN itself is not stored anywhere and '
          'cannot be recovered by us or by anyone else.',
    ]),
    LegalSection('What we collect', [
      'Nothing. There is no SITEBAHI account server. We collect no personal data, no '
          'usage analytics, no crash reports, no advertising identifier and no location.',
      'Signing in with a mobile number creates the ledger that belongs to that number '
          'on this device. The number is not transmitted, no SMS is sent, and it is not '
          'checked against anything.',
    ]),
    LegalSection('Permissions, and why', [
      'Camera — only when you tap to attach a photo to a site, a day or a document. '
          'Photos you take are saved into the app\'s own folder.',
      'Photos / files — only when you pick an existing image or file to attach, or '
          'choose where to save an export or a backup.',
      'Internet — used for exactly two things, and only if you start them: opening a '
          'UPI or payment page when you choose to subscribe, and opening a link such as '
          'this policy in your browser. The app is fully usable with the network off.',
    ]),
    LegalSection('When data does leave the device', [
      'Only when you make it. Exporting a PDF or Excel file, or taking a backup, '
          'writes a file where you choose and then it is yours to move. Sharing one '
          'hands it to whichever app you pick. We are not part of any of that.',
    ]),
    LegalSection('Payments', [
      'The Google Play and App Store editions of SITEBAHI have no paid tier: every '
          'feature is included and there is nothing to buy.',
      'In the edition sold directly by the publisher, a subscription is paid by UPI or '
          'through a hosted payment page. Your card or UPI credentials are handled by '
          'your own bank or by the payment provider and are never entered into, seen by '
          'or stored by SITEBAHI. The app keeps only the amount, the date and the '
          'reference number you enter, so your invoice history works offline.',
    ]),
    LegalSection('Children', [
      'SITEBAHI is a tool for construction businesses and is not directed at children.',
    ]),
    LegalSection('Deleting everything', [
      'Profile ▸ Account ▸ Delete my account erases your account and every site, '
          'day, entry, bill, payment and attachment belonging to it from this device, '
          'immediately and permanently. Uninstalling the app removes the database file '
          'as well. Because we hold no copy, there is nothing left for us to delete.',
    ]),
    LegalSection('Changes', [
      'If this policy changes, the new version ships with the app update and the date '
          'at the top changes with it.',
    ]),
  ];
}
