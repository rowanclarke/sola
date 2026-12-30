import 'package:yaml/yaml.dart';

enum IssueRequestType { bug, feature, translation }

extension IssueRequestTypeConfig on IssueRequestType {
  String get templateUrl => switch (this) {
    IssueRequestType.bug =>
      'https://raw.githubusercontent.com/rowanclarke/sola/refs/heads/master/.github/ISSUE_TEMPLATE/bug_report.yml',
    IssueRequestType.feature =>
      'https://raw.githubusercontent.com/rowanclarke/sola/refs/heads/master/.github/ISSUE_TEMPLATE/feature_request.yml',
    IssueRequestType.translation =>
      'https://raw.githubusercontent.com/rowanclarke/translations/refs/heads/master/.github/ISSUE_TEMPLATE/translation_request.yml',
  };

  String get repository => switch (this) {
    IssueRequestType.bug || IssueRequestType.feature => 'sola',
    IssueRequestType.translation => 'translations',
  };

  String get apiName => switch (this) {
    IssueRequestType.bug => 'bug',
    IssueRequestType.feature => 'feature',
    IssueRequestType.translation => 'translation',
  };
}

enum IssueFieldType { input, textarea, dropdown, checkboxes }

class IssueTemplate {
  final String name;
  final String description;
  final List<String> labels;
  final List<IssueField> fields;

  const IssueTemplate({
    required this.name,
    required this.description,
    required this.labels,
    required this.fields,
  });

  factory IssueTemplate.fromYaml(String source) {
    final yaml = loadYaml(source) as YamlMap;
    final body = (yaml['body'] as YamlList?) ?? const [];

    return IssueTemplate(
      name: _string(yaml['name']),
      description: _string(yaml['description']),
      labels: _strings(yaml['labels']),
      fields: body
          .whereType<YamlMap>()
          .map(IssueField.fromYaml)
          .nonNulls
          .toList(),
    );
  }
}

class IssueField {
  final IssueFieldType type;
  final String id;
  final String label;
  final String description;
  final String placeholder;
  final bool required;
  final List<String> options;
  final List<IssueCheckbox> checkboxes;

  const IssueField({
    required this.type,
    required this.id,
    required this.label,
    required this.description,
    required this.placeholder,
    required this.required,
    this.options = const [],
    this.checkboxes = const [],
  });

  static IssueField? fromYaml(YamlMap yaml) {
    final type = switch (_string(yaml['type'])) {
      'input' => IssueFieldType.input,
      'textarea' => IssueFieldType.textarea,
      'dropdown' => IssueFieldType.dropdown,
      'checkboxes' => IssueFieldType.checkboxes,
      // shortcut: supports only field types used by this repo's templates; extend when templates add more.
      _ => null,
    };
    if (type == null) return null;

    final attributes = yaml['attributes'];
    final validations = yaml['validations'];

    return IssueField(
      type: type,
      id: _string(yaml['id']),
      label: _string(_mapValue(attributes, 'label')),
      description: _string(_mapValue(attributes, 'description')),
      placeholder: _string(_mapValue(attributes, 'placeholder')),
      required: _mapValue(validations, 'required') == true,
      options: _strings(_mapValue(attributes, 'options')),
      checkboxes: _checkboxes(_mapValue(attributes, 'options')),
    );
  }
}

class IssueCheckbox {
  final String label;
  final bool required;

  const IssueCheckbox({required this.label, required this.required});
}

String _string(Object? value) => value?.toString() ?? '';

Object? _mapValue(Object? map, String key) {
  if (map is! YamlMap) return null;
  return map[key];
}

List<String> _strings(Object? value) {
  if (value is! YamlList) return const [];
  return value.map((item) => item.toString()).toList();
}

List<IssueCheckbox> _checkboxes(Object? value) {
  if (value is! YamlList) return const [];
  return value.whereType<YamlMap>().map((item) {
    return IssueCheckbox(
      label: _string(item['label']),
      required: item['required'] == true,
    );
  }).toList();
}
