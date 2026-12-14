import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'widgets.dart';

enum FieldType { text, money, decimal, whole, date, choice, toggle, many }

/// One question in a record form. Values use the database representation:
/// cents, hundredths, `yyyy-MM-dd` and 0/1. A [FieldType.many] answer is the
/// list of chosen option values.
class Field {
  const Field(
    this.key,
    this.label,
    this.type, {
    this.why,
    this.example,
    this.required = false,
    this.options = const [],
    this.visible,
    this.suffix,
    this.empty,
    this.suggestions = const [],
    this.min,
    this.max,
    this.allowNegative = false,
  });

  final String key;
  final String label;
  final FieldType type;

  /// Why the information is requested.
  final String? why;
  final String? example;
  final bool required;
  final List<(Object, String)> options;
  final bool Function(DbRow values)? visible;
  final String? suffix;

  /// Stored when the answer is blank or the question does not apply.
  final Object? empty;

  /// Money starting points offered as one-tap choices.
  final List<int> suggestions;
  final int? min;
  final int? max;
  final bool allowNegative;
}

/// Shows a form and returns the new values, or null when cancelled.
Future<DbRow?> showRecordForm(
  BuildContext context, {
  required String title,
  required List<Field> fields,
  DbRow initial = const {},
  String? intro,
  String? Function(DbRow values)? validate,
}) =>
    showDialog<DbRow>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RecordForm(title, fields, initial, intro, validate),
    );

class _RecordForm extends StatefulWidget {
  const _RecordForm(
      this.title, this.fields, this.initial, this.intro, this.validate);

  final String title;
  final List<Field> fields;
  final DbRow initial;
  final String? intro;
  final String? Function(DbRow values)? validate;

  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  final _controllers = <String, TextEditingController>{};
  final _values = <String, Object?>{};
  final _errors = <String, String>{};
  String? _formError;

  bool _typed(Field f) =>
      f.type == FieldType.text ||
      f.type == FieldType.money ||
      f.type == FieldType.decimal ||
      f.type == FieldType.whole;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      final value = widget.initial[f.key];
      _values[f.key] = value;
      if (_typed(f)) {
        var text = '';
        if (value != null) {
          text = f.type == FieldType.money || f.type == FieldType.decimal
              ? centsToText(value as int)
              : value.toString();
          if (text.endsWith('.00')) text = text.substring(0, text.length - 3);
        }
        _controllers[f.key] = TextEditingController(text: text);
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Object? _parsed(Field f) {
    if (!_typed(f)) return _values[f.key];
    final text = _controllers[f.key]!.text.trim();
    if (text.isEmpty) return null;
    return switch (f.type) {
      FieldType.money => parseCents(text, allowNegative: f.allowNegative),
      FieldType.decimal => parseCents(text, allowNegative: f.allowNegative),
      FieldType.whole => int.tryParse(text),
      _ => text,
    };
  }

  DbRow get _current => {for (final f in widget.fields) f.key: _parsed(f)};

  bool _shows(Field f, DbRow values) => f.visible == null || f.visible!(values);

  void _submit() {
    final values = _current;
    _errors.clear();
    final result = <String, Object?>{};
    for (final f in widget.fields) {
      if (!_shows(f, values)) {
        result[f.key] = f.empty;
        continue;
      }
      final value = values[f.key];
      final typedSomething =
          _typed(f) && _controllers[f.key]!.text.trim().isNotEmpty;
      if (value == null) {
        if (typedSomething) {
          _errors[f.key] = f.type == FieldType.whole
              ? 'Enter a whole number.'
              : 'Enter a number such as 1250 or 1250.50.';
        } else if (f.required) {
          _errors[f.key] = 'This is needed.';
        }
      } else if (value is int) {
        if (f.min != null && value < f.min!) {
          _errors[f.key] = 'Too low.';
        }
        if (f.max != null && value > f.max!) {
          _errors[f.key] = 'Too high.';
        }
      }
      result[f.key] = value ?? f.empty;
    }
    _formError = _errors.isEmpty ? widget.validate?.call(result) : null;
    if (_errors.isEmpty && _formError == null) {
      Navigator.pop(context, result);
    } else {
      setState(() {});
    }
  }

  Widget _field(Field f) {
    final decoration = InputDecoration(
      labelText: f.required ? '${f.label} *' : f.label,
      helperText: f.why,
      hintText: f.example,
      errorText: _errors[f.key],
      prefixText: f.type == FieldType.money ? '\$ ' : null,
      suffixText: f.suffix,
    );
    switch (f.type) {
      case FieldType.toggle:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.label),
          subtitle: f.why == null ? null : Text(f.why!),
          value: _values[f.key] == 1,
          onChanged: (v) => setState(() => _values[f.key] = v ? 1 : 0),
        );
      case FieldType.many:
        final chosen = [...(_values[f.key] as List? ?? const [])];
        return InputDecorator(
          decoration: decoration,
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (value, label) in f.options)
                FilterChip(
                  label: Text(label),
                  selected: chosen.contains(value),
                  onSelected: (on) => setState(() => _values[f.key] =
                      on ? [...chosen, value] : (chosen..remove(value))),
                ),
            ],
          ),
        );
      case FieldType.choice:
        final known = f.options.any((o) => o.$1 == _values[f.key]);
        return DropdownButtonFormField<Object>(
          key: ValueKey('${f.key}-${_values[f.key]}'),
          initialValue: known ? _values[f.key] : null,
          isExpanded: true,
          decoration: decoration,
          items: [
            if (!f.required)
              const DropdownMenuItem<Object>(value: '', child: Text('Not set')),
            for (final (value, label) in f.options)
              DropdownMenuItem<Object>(value: value, child: Text(label)),
          ],
          onChanged: (v) =>
              setState(() => _values[f.key] = v == '' ? null : v),
        );
      case FieldType.date:
        final date = parseDate(_values[f.key] as String?);
        return InkWell(
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: date ?? DateTime.now(),
              firstDate: DateTime(1990),
              lastDate: DateTime(2100),
            );
            if (picked != null) {
              setState(() => _values[f.key] = isoDate(picked));
            }
          },
          child: InputDecorator(
            isEmpty: date == null,
            decoration: decoration.copyWith(
              suffixIcon: date == null
                  ? const Icon(Icons.calendar_today_outlined)
                  : IconButton(
                      tooltip: 'Clear date',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _values[f.key] = null),
                    ),
            ),
            child: date == null ? null : Text(niceDate(date)),
          ),
        );
      default:
        final number = f.type != FieldType.text;
        final input = TextField(
          key: Key('field-${f.key}'),
          controller: _controllers[f.key],
          keyboardType: number
              ? TextInputType.numberWithOptions(
                  decimal: f.type != FieldType.whole,
                  signed: f.allowNegative)
              : TextInputType.text,
          textCapitalization: number
              ? TextCapitalization.none
              : TextCapitalization.sentences,
          decoration: decoration,
          onChanged: (_) => setState(() => _errors.remove(f.key)),
        );
        if (f.suggestions.isEmpty) return input;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            input,
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final s in f.suggestions)
                  ActionChip(
                    label: Text(money(s)),
                    onPressed: () => setState(
                        () => _controllers[f.key]!.text = '${s ~/ 100}'),
                  ),
              ],
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = _current;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final body = SingleChildScrollView(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.intro != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(widget.intro!)),
          for (final f in widget.fields)
            if (_shows(f, values))
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _field(f),
              ),
          if (_formError != null)
            Text(_formError!, style: TextStyle(color: context.colors.negative)),
        ],
      ),
    );
    final actions = [
      TextButton(
          onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ];
    if (narrow) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.title),
            automaticallyImplyLeading: false,
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: body,
            ),
          ),
          persistentFooterButtons: actions,
        ),
      );
    }
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(width: 520, child: body),
      actions: actions,
    );
  }
}
