import 'package:flutter/services.dart';

import '../../core/models/issue_template.dart';

class IssueTemplateRepository {
  Future<IssueTemplate> load(IssueRequestType type) async {
    final source = await rootBundle.loadString(type.assetPath);
    return IssueTemplate.fromYaml(source);
  }
}
