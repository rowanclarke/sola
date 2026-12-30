import 'package:http/http.dart' as http;

import '../../core/models/issue_template.dart';

class IssueTemplateRepository {
  static final Map<IssueRequestType, Future<IssueTemplate>> _cache = {};

  Future<void> preload() async {
    await Future.wait(IssueRequestType.values.map(load));
  }

  Future<IssueTemplate> load(IssueRequestType type) async {
    return _cache[type] ??= _fetch(type).catchError((error) {
      _cache.remove(type);
      throw error;
    });
  }

  Future<IssueTemplate> _fetch(IssueRequestType type) async {
    final response = await http.get(Uri.parse(type.templateUrl));
    if (response.statusCode != 200) {
      throw StateError(
        'Could not load ${type.apiName} template: HTTP ${response.statusCode}',
      );
    }
    return IssueTemplate.fromYaml(response.body);
  }
}
