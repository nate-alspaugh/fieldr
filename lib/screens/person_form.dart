import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../people.dart';
import '../widgets/parts.dart';

Future<int?> showPersonForm(
  BuildContext context, {
  Person? person,
  String company = '',
  String name = '',
}) async {
  final services = Services.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final edited = await showSheet<Person>(
    context,
    (_) => PersonForm(
      person: person ?? Person(name: name, company: company),
      adding: person == null,
    ),
  );
  if (edited == null) return null;
  final saved = await services.directory.savePerson(edited);
  final made = saved.newBusiness;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text(made == null
          ? 'Saved ${edited.name}'
          : 'Saved ${edited.name}. ${made.name} is new in your Directory.'),
      action: made == null
          ? null
          : SnackBarAction(
              label: 'Undo',
              onPressed: () => services.directory.removeBusiness(made.id!),
            ),
    ));
  return saved.id;
}

class PersonForm extends StatefulWidget {
  const PersonForm({super.key, required this.person, required this.adding});

  final Person person;
  final bool adding;

  @override
  State<PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<PersonForm> {
  late final TextEditingController _name =
      TextEditingController(text: widget.person.name);
  late final TextEditingController _company =
      TextEditingController(text: widget.person.company);
  late final TextEditingController _role =
      TextEditingController(text: widget.person.role);
  late final TextEditingController _phone =
      TextEditingController(text: widget.person.phone);
  late final TextEditingController _email =
      TextEditingController(text: widget.person.email);
  late bool _teammate = widget.person.teammate;
  late bool _takesOrders = widget.person.takesOrders;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_name, _company, _role, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(widget.person.copyWith(
        name: _name.text.trim(),
        company: _company.text.trim(),
        role: _role.text.trim(),
        phone: _phone.text.trim(),
        email: _email.text.trim(),
        teammate: _teammate,
        takesOrders: _teammate && _takesOrders,
      ));

  Widget _field(
    Tokens t,
    String label,
    TextEditingController controller, {
    TextInputType? type,
    TextCapitalization caps = TextCapitalization.words,
    bool autofocus = false,
  }) =>
      Padding(
        padding: EdgeInsets.only(bottom: t.s12),
        child: TextField(
          controller: controller,
          autofocus: autofocus,
          keyboardType: type,
          textCapitalization: caps,
          style: t.body,
          decoration: InputDecoration(labelText: label),
        ),
      );

  Widget _switch(
    Tokens t,
    String title,
    String body,
    bool value,
    ValueChanged<bool> onChanged,
  ) =>
      Padding(
        padding: EdgeInsets.symmetric(vertical: t.s8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.bodyStrong),
                  Text(body, style: t.caption),
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.adding ? 'Add someone' : 'Edit ${widget.person.name}',
          style: t.sectionTitle,
        ),
        SizedBox(height: t.s16),
        _field(t, 'Name', _name, autofocus: widget.adding),
        _field(t, 'Company', _company),
        _field(t, 'Role', _role, caps: TextCapitalization.sentences),
        _field(t, 'Phone', _phone, type: TextInputType.phone),
        _field(
          t,
          'Email',
          _email,
          type: TextInputType.emailAddress,
          caps: TextCapitalization.none,
        ),
        _switch(
          t,
          'Teammate',
          'Someone you work with, not a customer',
          _teammate,
          (v) => setState(() => _teammate = v),
        ),
        if (_teammate)
          _switch(
            t,
            'Takes orders',
            'Orders you say in a note go to them first',
            _takesOrders,
            (v) => setState(() => _takesOrders = v),
          ),
        SizedBox(height: t.s16),
        BlackButton(
          label: widget.adding ? 'Add to Directory' : 'Save',
          icon: Icons.check,
          onTap: _name.text.trim().isEmpty ? null : _save,
        ),
      ],
    );
  }
}
