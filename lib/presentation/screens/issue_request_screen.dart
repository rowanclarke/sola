import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../app/app_routes.dart';
import '../../core/models/issue_template.dart';
import '../../data/repositories/issue_request_repository.dart';
import '../../data/repositories/issue_template_repository.dart';
import 'settings_screen.dart';

class IssueRequestScreen extends StatefulWidget {
  final IssueRequestType type;

  const IssueRequestScreen({super.key, required this.type});

  @override
  State<IssueRequestScreen> createState() => _IssueRequestScreenState();
}

class _IssueRequestScreenState extends State<IssueRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  final _templates = IssueTemplateRepository();
  final _requests = IssueRequestRepository();
  final Map<String, Object> _values = {};
  late final Future<IssueTemplate> _template;
  bool _submitting = false;
  bool _showCheckboxErrors = false;

  @override
  void initState() {
    super.initState();
    _template = _templates.load(widget.type);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: FutureBuilder<IssueTemplate>(
          future: _template,
          builder: (context, snapshot) {
            final title = snapshot.data?.name ?? 'Request';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsHeader(title: title),
                Divider(height: 1, color: scheme.outlineVariant),
                Expanded(child: _buildBody(snapshot)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody(AsyncSnapshot<IssueTemplate> snapshot) {
    if (snapshot.hasError) {
      return Center(child: Text('Could not load form: ${snapshot.error}'));
    }
    if (!snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }

    final template = snapshot.data!;
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (template.description.isNotEmpty) ...[
            Text(
              template.description,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
          ],
          for (final field in template.fields) ...[
            _buildField(field),
            const SizedBox(height: 16),
          ],
          FilledButton(
            onPressed: _submitting ? null : () => _submit(template),
            child: Text(_submitting ? 'Submitting…' : 'Submit'),
          ),
        ],
      ),
    );
  }

  Widget _buildField(IssueField field) {
    return switch (field.type) {
      IssueFieldType.input => _textField(field, maxLines: 1),
      IssueFieldType.textarea => _textField(field, maxLines: 5),
      IssueFieldType.dropdown => _dropdown(field),
      IssueFieldType.checkboxes => _checkboxes(field),
    };
  }

  Widget _textField(IssueField field, {required int maxLines}) {
    return TextFormField(
      decoration: _decoration(field),
      maxLines: maxLines,
      textInputAction: maxLines == 1
          ? TextInputAction.next
          : TextInputAction.newline,
      validator: (value) =>
          field.required && (value?.trim().isEmpty ?? true) ? 'Required' : null,
      onChanged: (value) => _values[field.id] = value,
    );
  }

  Widget _dropdown(IssueField field) {
    return DropdownButtonFormField<String>(
      decoration: _decoration(field),
      items: [
        for (final option in field.options)
          DropdownMenuItem(value: option, child: Text(option)),
      ],
      validator: (value) => field.required && value == null ? 'Required' : null,
      onChanged: (value) {
        if (value != null) _values[field.id] = value;
      },
    );
  }

  Widget _checkboxes(IssueField field) {
    final missingRequired =
        _showCheckboxErrors && !_requiredCheckboxesChecked(field);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(field.label, style: Theme.of(context).textTheme.titleSmall),
        if (field.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              field.description,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final checkbox in field.checkboxes)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(checkbox.label),
            value: _checkboxValue(field.id, checkbox.label),
            onChanged: (checked) {
              setState(
                () => _setCheckboxValue(
                  field.id,
                  checkbox.label,
                  checked ?? false,
                ),
              );
            },
          ),
        if (missingRequired)
          Text(
            'Required',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  InputDecoration _decoration(IssueField field) {
    return InputDecoration(
      labelText: field.label,
      helperText: field.description.isEmpty ? null : field.description,
      hintText: field.placeholder.isEmpty ? null : field.placeholder,
      border: const OutlineInputBorder(),
    );
  }

  bool _checkboxValue(String fieldId, String label) {
    final values = _values[fieldId];
    return values is List<String> && values.contains(label);
  }

  void _setCheckboxValue(String fieldId, String label, bool checked) {
    final values = List<String>.from(
      (_values[fieldId] as List<String>?) ?? const [],
    );
    checked ? values.add(label) : values.remove(label);
    _values[fieldId] = values;
  }

  bool _requiredCheckboxesChecked(IssueField field) {
    return field.checkboxes
        .where((checkbox) => checkbox.required)
        .every((checkbox) => _checkboxValue(field.id, checkbox.label));
  }

  Future<void> _submit(IssueTemplate template) async {
    setState(() => _showCheckboxErrors = true);
    final validForm = _formKey.currentState?.validate() ?? false;
    final validCheckboxes = template.fields
        .where((field) => field.type == IssueFieldType.checkboxes)
        .every(_requiredCheckboxesChecked);
    if (!validForm || !validCheckboxes) return;

    setState(() => _submitting = true);
    try {
      await _requests.submit(type: widget.type, fields: _values);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Request submitted')));
      context.goBack();
    } on DioException catch (error) {
      _showError(
        error.response?.statusCode == 429
            ? 'Too many requests. Please try again later.'
            : 'Could not submit request.',
      );
    } catch (error) {
      _showError(error.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
