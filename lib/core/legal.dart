/// The privacy policy and the terms, as data.
///
/// Deliberately Flutter-free, exactly like `services/activation.dart`, so
/// `dart run scripts/gen_legal_html.dart` can turn the same words into the
/// `privacy.html` that Google Play and App Store Connect both insist on
/// pointing at. Two copies of a policy drift, and the one the stores read is
/// the one that would end up stale.
///
/// It is short because there is still very little to say: the ledger never
/// leaves the device. It is no longer *empty*, though. Since the publisher has to
/// be able to see who signed up and who paid, an account's name and email address
/// and the fact of a sign-up, a sign-in, a trial or a purchase are sent to them —
/// and a policy that still claimed "nothing leaves your device" would be a lie
/// told in the one document that must not contain any.
///
/// Written to describe a build that carries a publisher endpoint, which is what
/// gets handed out. A build made without one sends nothing at all, so every
/// sentence here is at worst more cautious than that build deserves — and this
/// file is generated into the public `privacy.html` by a script that cannot know
/// which build a reader has, so the honest direction to err in is this one.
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
  static const privacyUpdated = '31 August 2026';

  static const privacyIntro =
      'SITEBAHI is a construction site ledger that runs on your own device. Your '
      'ledger stays there. It has no analytics service and no advertising network, '
      'and the only thing it ever sends anywhere is a short note to the publisher '
      'when an account is created, signed in to or paid for. This policy exists '
      'because app stores require one, and because you are owed a plain answer to '
      '"where does my data go".';

  static const privacy = <LegalSection>[
    LegalSection('The short answer', [
      'Your ledger never leaves your device. Not a site, not a client, not a '
          'worker, not one rupee you have entered, not a photo — none of it is sent '
          'anywhere, and we could not read it if we wanted to.',
      'Your account name and email address do go to the publisher, along with the '
          'fact that you signed up, signed in, started the trial or paid. That is the '
          'whole of it, and the section "What is sent to the publisher" below lists '
          'every field.',
    ]),
    LegalSection('What SITEBAHI stores, and where', [
      'Your name and email address, your firm details, your sites, daily entries, '
          'labour and contractor records, materials, machinery, measurements, bills, '
          'payments and any photos or documents you attach are written to a database '
          'file in this app\'s private storage on this device.',
      'On Android and iOS that folder belongs to the app and other apps cannot read '
          'it. On Windows it sits in your own user profile.',
      'Your password is never stored. Only a one-way PBKDF2-SHA256 fingerprint of it '
          'is kept, with a random salt and 120,000 rounds, which cannot be turned back '
          'into the password by us or by anyone who takes the device. The app-lock '
          'PIN, if you set one, is stored the same way.',
    ]),
    LegalSection('What is sent to the publisher', [
      'When you create an account, sign in, start the free trial, tell us you have '
          'paid, or have Pro switched on, the app sends the publisher a single short '
          'record. It contains: which of those things happened, when, your name, your '
          'email address (and your mobile number if your account was made in an older '
          'version that asked for one), and — for a payment — the amount and the '
          'reference number you typed.',
      'It is sent over an encrypted https connection to a server the publisher '
          'controls, and it is not shared with anybody else, sold, or used for '
          'advertising. It exists so that support can recognise you when you write in, '
          'and so a payment you say you made can be found and confirmed.',
      'Nothing else is sent, ever. No site name, no client, no address, no worker, no '
          'wage, no bill, no measurement, no photo, no total out of your ledger, and '
          'no password, hash or PIN. This is enforced in the app\'s own test suite: a '
          'change that added any of them would fail the build rather than reach you.',
    ]),
    LegalSection('Permissions, and why', [
      'Camera — only when you tap to attach a photo to a site, a day or a document. '
          'Photos you take are saved into the app\'s own folder.',
      'Photos / files — only when you pick an existing image or file to attach, or '
          'choose where to save an export or a backup.',
      'Internet — used for three things: sending the account record described above, '
          'opening a UPI or payment page when you choose to subscribe, and opening a '
          'link such as this policy in your browser. Everything else in the app works '
          'with the network off, and if it is off when you sign in, the record waits '
          'on the device until there is a connection.',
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
          'as well.',
      'It also throws away any account record still waiting to be sent, and sends the '
          'publisher one last note saying this account was deleted — carrying only your '
          'email address or number, so they know which of their own rows to remove. '
          'They hold nothing else about you, and nothing at all out of your ledger. If '
          'you want their copy removed and cannot use the button, write to the support '
          'address on the About screen.',
    ]),
    LegalSection('Changes', [
      'If this policy changes, the new version ships with the app update and the date '
          'at the top changes with it.',
    ]),
  ];
}
