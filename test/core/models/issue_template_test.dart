import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sola/core/models/issue_template.dart';

void main() {
  test('maps issue types to their source repo', () {
    expect(IssueRequestType.bug.repository, 'sola');
    expect(IssueRequestType.feature.repository, 'sola');
    expect(IssueRequestType.translation.repository, 'translations');
  });

  test('loads bug report template fields', () {
    final template = _load('.github/ISSUE_TEMPLATE/bug_report.yml');

    expect(template.name, 'Bug report');
    expect(template.labels, contains('bug'));
    expect(template.fields.map((field) => field.id), contains('version'));
    expect(
      template.fields.map((field) => field.type),
      contains(IssueFieldType.checkboxes),
    );
    expect(
      template.fields
          .singleWhere((field) => field.id == 'confirmations')
          .checkboxes
          .where((checkbox) => checkbox.required),
      hasLength(2),
    );
  });

  test('loads feature request template fields', () {
    final template = _load('.github/ISSUE_TEMPLATE/feature_request.yml');

    expect(template.name, 'Feature request');
    expect(template.labels, contains('enhancement'));
    expect(template.fields.map((field) => field.id), contains('solution'));
    expect(
      template.fields.singleWhere((field) => field.id == 'difficulty').options,
      contains('Medium'),
    );
  });

  test('loads translation request template fields', () {
    final template = IssueTemplate.fromYaml('''
name: Translation request
description: Request a translation
labels: [translation]
body:
  - type: input
    id: name
    attributes:
      label: Name
    validations:
      required: true
  - type: input
    id: bcp47
    attributes:
      label: BCP 47
  - type: input
    id: source
    attributes:
      label: Source
''');

    expect(template.name, 'Translation request');
    expect(template.labels, contains('translation'));
    expect(
      template.fields.map((field) => field.id),
      containsAll(['name', 'bcp47']),
    );
    expect(
      template.fields.singleWhere((field) => field.id == 'name').required,
      isTrue,
    );
    expect(
      template.fields.singleWhere((field) => field.id == 'source').required,
      isFalse,
    );
  });

  test('ignores unsupported fields', () {
    final template = IssueTemplate.fromYaml('''
name: Test
description: Test
body:
  - type: markdown
    attributes:
      value: Hidden from app
  - type: input
    id: title
    attributes:
      label: Title
''');

    expect(template.fields, hasLength(1));
    expect(template.fields.single.id, 'title');
  });
}

IssueTemplate _load(String path) {
  return IssueTemplate.fromYaml(File(path).readAsStringSync());
}
