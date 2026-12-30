import 'package:flutter/material.dart';

import '../presentation/screens/language_screen.dart';
import '../core/models/issue_template.dart';
import '../presentation/screens/issue_request_screen.dart';
import '../presentation/screens/reader_screen.dart';
import '../presentation/screens/settings_screen.dart';
import '../presentation/screens/translation_screen.dart';

abstract class AppRoutes {
  static const String language = '/language';
  static const String translation = '/settings/translation';
  static const String reader = '/reader';
  static const String settings = '/settings';
  static const String issueRequest = '/settings/issue-request';
}

abstract class AppRouteGenerator {
  static Route<dynamic>? generateRoute(RouteSettings settings) {
    switch (settings.name) {
      case AppRoutes.language:
        return MaterialPageRoute(builder: (_) => const LanguageScreen());
      case AppRoutes.translation:
        return MaterialPageRoute(builder: (_) => const TranslationScreen());
      case AppRoutes.reader:
        return MaterialPageRoute(builder: (_) => const ReaderScreen());
      case AppRoutes.settings:
        return MaterialPageRoute(builder: (_) => const SettingsScreen());
      case AppRoutes.issueRequest:
        return MaterialPageRoute(
          builder: (_) =>
              IssueRequestScreen(type: settings.arguments as IssueRequestType),
        );
      default:
        return null;
    }
  }
}

extension NavigationExtension on BuildContext {
  void goToLanguage() => Navigator.pushNamed(this, AppRoutes.language);

  void goToTranslation() => Navigator.pushNamed(this, AppRoutes.translation);

  void goToReader() =>
      Navigator.pushNamedAndRemoveUntil(this, AppRoutes.reader, (_) => false);

  void goToSettings() => Navigator.pushNamed(this, AppRoutes.settings);

  void goToIssueRequest(IssueRequestType type) =>
      Navigator.pushNamed(this, AppRoutes.issueRequest, arguments: type);

  void goBack() {
    final navigator = Navigator.of(this);
    if (navigator.canPop()) navigator.pop();
  }
}
