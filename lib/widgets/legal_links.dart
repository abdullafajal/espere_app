/// The Privacy Policy and Terms on espere.in: rows in Settings, and a line on the login and
/// register screens.
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/app_toast.dart';

const privacyPolicyUrl = 'https://espere.in/privacy.html';
const termsUrl = 'https://espere.in/terms.html';

/// Opens one of the pages in the browser; without one, shows the address to type in.
Future<void> openLegalPage(BuildContext context, String url) async {
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    // No browser on the phone.
  }
  if (!opened && context.mounted) {
    AppToast.error(context, "Couldn't open the page. It is at ${url.replaceFirst('https://', '')}");
  }
}

/// "Privacy Policy · Terms", under the login and register forms.
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});

  @override
  Widget build(BuildContext context) {
    Widget link(String label, String url) => Semantics(
          link: true,
          child: SpringPress(
            onTap: () => openLegalPage(context, url),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              child: Text(
                label,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.dark),
              ),
            ),
          ),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        link('Privacy Policy', privacyPolicyUrl),
        const Text('·', style: TextStyle(fontSize: 13, color: AppColors.muted)),
        link('Terms', termsUrl),
      ],
    );
  }
}
