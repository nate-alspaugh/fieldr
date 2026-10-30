import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../hand_off.dart';
import '../people.dart';
import '../task_drafts.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import 'task_page_parts.dart';

class OrderTaskPage extends StatefulWidget {
  const OrderTaskPage({super.key, required this.taskId});

  final int taskId;

  @override
  State<OrderTaskPage> createState() => _OrderTaskPageState();
}

class _OrderTaskPageState extends State<OrderTaskPage> {
  TaskPageData? _data;
  DraftSession? _session;
  OrderForm _form = OrderForm.blank;
  Channel _channel = Channel.text;
  bool _loaded = false;
  final GlobalKey<DraftBoxState> _draftKey = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _open();
  }

  @override
  void dispose() {
    _session?.dispose();
    super.dispose();
  }

  Person? get _teammate {
    final data = _data!;
    return data.orderTakers.where((p) => p.id == _form.teammateId).firstOrNull;
  }

  static OrderForm startingForm(TaskPageData data) {
    final person = data.person;
    final takers = data.orderTakers;
    final teammate = person != null && person.teammate && person.takesOrders
        ? person
        : takers.firstOrNull;
    final customer = person != null && !person.teammate;
    return OrderForm(
      shipTo:
          data.business?.name ??
          (customer && person.company.isNotEmpty
              ? person.company
              : data.noteBusiness?.name ?? ''),
      teammateId: teammate?.id,
    );
  }

  static Channel channelFor(Person? teammate, TaskDraft? kept) {
    if (kept != null) return kept.channel;
    if (teammate == null) return Channel.text;
    return teammate.phone.trim().isEmpty && teammate.email.trim().isNotEmpty
        ? Channel.email
        : Channel.text;
  }

  Future<void> _open() async {
    final services = Services.of(context);
    final data = await TaskPageData.load(services.book, widget.taskId);
    if (!mounted || data == null) return;
    final task = data.task;
    final form = task.order ?? startingForm(data);
    final teammate = data.orderTakers
        .where((p) => p.id == form.teammateId)
        .firstOrNull;
    final session = DraftSession(
      writer: services.drafts,
      kept: task.draft,
      save: (d) => services.book.saveDraft(task.id!, d),
    );
    setState(() {
      _data = data;
      _form = form;
      _channel = channelFor(teammate, task.draft);
      _session = session;
    });
    if (task.order == null) await services.book.saveOrder(task.id!, form);
    if (task.draft == null) await _write(readFields: task.order == null);
  }

  String get _source {
    final data = _data!;
    return [
      for (final s in data.task.sources) s.quote,
      data.note?.transcript ?? '',
    ].join('\n');
  }

  TaskDraft _compose(OrderForm form, Channel channel) => TaskDraft(
    channel: channel,
    subject: channel == Channel.email ? OrderDrafts.subject(form) : '',
    body: OrderDrafts.body(
      form,
      to: _teammate?.name ?? '',
      from: _data!.repName,
    ),
  );

  Future<void> _write({required bool readFields}) async {
    final data = _data!;
    final services = Services.of(context);
    final channel = _channel;
    final known = _form;
    if (!readFields) {
      await _session!.replace(_compose(known, channel));
      return;
    }
    final saidOn = data.note?.note.createdAt ?? data.task.createdAt;
    OrderReply read(String raw) => DraftReplies.order(
      raw,
      source: _source,
      saidOn: saidOn,
      known: known,
      notPlaces: [for (final p in data.orderTakers) p.name],
    );
    final raw = await _session!.write(
      prompt: DraftPrompts.order(
        DraftFacts(
          task: data.task,
          to: _teammate,
          repName: data.repName,
          today: services.now(),
          notePoints: data.notePoints,
          saidAt: saidOn,
        ),
      ),
      maxTokens: DraftPrompts.orderTokens,
      parse: (raw) {
        final form = read(raw).form;
        if (mounted && form != _form) setState(() => _form = form);
        return _compose(form, channel);
      },
    );
    if (raw == null) return;
    final form = read(raw).form;
    if (mounted) setState(() => _form = form);
    await services.book.saveOrder(widget.taskId, form);
  }

  Future<void> _editFields() async {
    final next = await showSheet<OrderForm>(
      context,
      (_) => _OrderSheet(form: _form),
    );
    if (next == null || next == _form || !mounted) return;
    await _setForm(next);
  }

  Future<void> _setForm(OrderForm next) async {
    setState(() => _form = next);
    await Services.of(context).book.saveOrder(widget.taskId, next);
    if (_session!.draft?.edited != true) await _write(readFields: false);
  }

  Future<void> _pickTeammate() async {
    final takers = _data!.orderTakers;
    if (takers.length < 2) {
      if (takers.isEmpty) {
        showToast(
          context,
          'Mark a teammate as “takes orders” in Directory to pick them here.',
        );
      }
      return;
    }
    final picked = await showSheet<Person>(
      context,
      (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Who takes the order?', style: Tokens.of(context).heading),
          SizedBox(height: Tokens.of(context).s12),
          for (final p in takers)
            ListTile(
              key: Key('taker-${p.id}'),
              leading: const Icon(Icons.person_outline),
              title: Text(p.name),
              subtitle: p.role.isEmpty ? null : Text(p.role),
              trailing: p.id == _form.teammateId
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.of(context).pop(p),
            ),
        ],
      ),
    );
    if (picked == null || picked.id == _form.teammateId || !mounted) return;
    setState(() => _channel = channelFor(picked, null));
    await _setForm(_form.copyWith(teammateId: () => picked.id));
  }

  Future<void> _sendAs(Channel next) async {
    final teammate = _teammate;
    if (next == Channel.text &&
        teammate != null &&
        teammate.phone.trim().isEmpty &&
        teammate.email.trim().isNotEmpty) {
      showToast(context, 'No number for ${teammate.name}, so it stays email.');
      return;
    }
    _draftKey.currentState?.commit();
    final draft = _session!.draft;
    setState(() => _channel = next);
    if (draft == null) return;
    await _session!.replace(
      draft.copyWith(
        channel: next,
        subject: next == Channel.email ? OrderDrafts.subject(_form) : '',
      ),
    );
  }

  Future<void> _handOff() async {
    _draftKey.currentState?.commit();
    final services = Services.of(context);
    final teammate = _teammate;
    final draft = (_session!.draft ?? TaskDraft(channel: _channel, body: ''))
        .copyWith(channel: _channel);
    final opened = await services.openUri(
      HandOff.forDraft(
        draft.channel == Channel.email && draft.subject.isEmpty
            ? draft.copyWith(subject: OrderDrafts.subject(_form))
            : draft,
        phone: teammate?.phone ?? '',
        email: teammate?.email ?? '',
      ),
    );
    if (!mounted) return;
    if (!opened) {
      await copyDraft(context, draft);
      if (mounted) {
        showToast(context, 'The app didn’t open. The draft is copied.');
      }
      return;
    }
    await services.book.handedOff(widget.taskId, services.now());
    await _reload();
  }

  Future<void> _reload() async {
    final data = await TaskPageData.load(
      Services.of(context).book,
      widget.taskId,
    );
    if (mounted && data != null) setState(() => _data = data);
  }

  Future<void> _sent() async {
    await Services.of(context).book.finishTask(widget.taskId, DoneHow.sent);
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _notYet() async {
    await Services.of(context).book.notSentYet(widget.taskId);
    await _reload();
  }

  Future<void> _move() async {
    if (await moveTaskDay(context, _data!.task)) await _reload();
  }

  Future<void> _toggleDone() async {
    final book = Services.of(context).book;
    final task = _data!.task;
    if (task.done) {
      await book.reopenTask(task.id!);
      await _reload();
      return;
    }
    await book.tickTask(task.id!);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final data = _data;
    final session = _session;
    return Scaffold(
      body: SafeArea(
        child: data == null || session == null
            ? const LoadingState()
            : Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: t.gutter),
                    child: TopBar(
                      leading: RoundIconButton(
                        icon: Icons.chevron_left,
                        label: 'Back',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      title: 'Order',
                      trailing: DoneTick(
                        done: data.task.done,
                        onTap: _toggleDone,
                      ),
                    ),
                  ),
                  Expanded(child: _body(t, data, session)),
                  _bottom(t, data, session),
                ],
              ),
      ),
    );
  }

  Widget _body(Tokens t, TaskPageData data, DraftSession session) {
    final now = Services.of(context).now();
    final task = data.task;
    final teammate = _teammate;
    return ListView(
      padding: EdgeInsets.fromLTRB(t.gutter, t.s16, t.gutter, t.s24),
      children: [
        TaskHeader(
          name: teammate?.name ?? 'Who takes the order?',
          subtitle: teammate == null
              ? 'Mark a teammate as “takes orders” in Directory'
              : data.subtitleFor(teammate),
          dark: true,
          onTap: data.orderTakers.length > 1 ? _pickTeammate : null,
        ),
        SizedBox(height: t.s24),
        KindLine(
          kind: 'Order',
          icon: Icons.inventory_2_outlined,
          from: data.pickedFrom,
        ),
        if (task.checkThis) ...[
          SizedBox(height: t.s16),
          CheckDayCard(onMove: _move),
        ],
        if (!task.yours && data.note != null) ...[
          SizedBox(height: t.s24),
          NoteSummaryCard(note: data.note!, now: now),
        ],
        SizedBox(height: t.s24),
        Row(
          children: [
            Expanded(child: Text('What to order', style: t.sectionTitle)),
            TextLink(label: 'Edit', onTap: _editFields),
          ],
        ),
        SizedBox(height: t.s8),
        _fields(t),
        SizedBox(height: t.s24),
        SendAs(channel: _channel, onChanged: _sendAs),
        SizedBox(height: t.s24),
        Text('Your draft', style: t.sectionTitle),
        SizedBox(height: t.s12),
        ListenableBuilder(
          listenable: session,
          builder: (context, _) => DraftBox(
            key: _draftKey,
            session: session,
            showTapToEdit: false,
            emptyHint: 'The AI is still getting ready. Write the order here.',
            channel: _channel,
          ),
        ),
        SizedBox(height: t.s24),
        const StartNoteButton(),
      ],
    );
  }

  static const Map<OrderField, IconData> _icons = {
    OrderField.item: Icons.inventory_2_outlined,
    OrderField.qty: Icons.tag,
    OrderField.shipTo: Icons.apartment_outlined,
    OrderField.neededBy: Icons.calendar_today_outlined,
  };

  Widget _fields(Tokens t) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(t.rXl),
        border: Border.all(color: t.line, width: 1.5),
      ),
      child: Column(
        children: [
          for (final (i, field) in OrderField.values.indexed) ...[
            if (i > 0) Divider(height: 1, color: t.line),
            Tap(
              key: Key('order-${field.name}'),
              onTap: _editFields,
              label: field.label,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: t.s20,
                  vertical: t.s16,
                ),
                child: Row(
                  children: [
                    Icon(_icons[field], size: 22, color: t.muted),
                    SizedBox(width: t.s16),
                    Text(field.label, style: t.body.copyWith(color: t.muted)),
                    SizedBox(width: t.s12),
                    Expanded(
                      child: _form.said(field)
                          ? Text(
                              _form.text(field),
                              textAlign: TextAlign.right,
                              style: t.body,
                            )
                          : Text(
                              'Add',
                              key: Key('order-${field.name}-add'),
                              textAlign: TextAlign.right,
                              style: t.body.copyWith(color: t.faint),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bottom(Tokens t, TaskPageData data, DraftSession session) {
    final email = _channel == Channel.email;
    final task = data.task;
    return TaskBottomBar(
      children: [
        if (task.handedOffAt != null && !task.done) ...[
          ReturnPrompt(
            question: 'Sent?',
            yes: 'Sent',
            onYes: _sent,
            onNotYet: _notYet,
          ),
          SizedBox(height: t.s12),
        ],
        Row(
          children: [
            SizedBox(
              width: 120,
              child: GreyButton(
                label: 'Copy',
                icon: Icons.copy_outlined,
                onTap: () {
                  _draftKey.currentState?.commit();
                  copyDraft(context, session.draft);
                },
              ),
            ),
            SizedBox(width: t.s12),
            Expanded(
              child: ListenableBuilder(
                listenable: session,
                builder: (context, _) => BlackButton(
                  label: email ? 'Open in Mail' : 'Open Messages',
                  icon: email ? Icons.mail_outline : Icons.chat_bubble_outline,
                  onTap: session.writing ? null : _handOff,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _OrderSheet extends StatefulWidget {
  const _OrderSheet({required this.form});

  final OrderForm form;

  @override
  State<_OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends State<_OrderSheet> {
  late final TextEditingController _item = TextEditingController(
    text: widget.form.item,
  );
  late final TextEditingController _qty = TextEditingController(
    text: widget.form.qty,
  );
  late final TextEditingController _shipTo = TextEditingController(
    text: widget.form.shipTo,
  );
  late DateTime? _neededBy = widget.form.neededBy;

  @override
  void dispose() {
    _item.dispose();
    _qty.dispose();
    _shipTo.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = Services.of(context).now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _neededBy ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null) setState(() => _neededBy = picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    Widget field(String label, TextEditingController c, String key) => Padding(
      padding: EdgeInsets.only(bottom: t.s12),
      child: TextField(
        key: Key(key),
        controller: c,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('What to order', style: t.heading),
        SizedBox(height: t.s12),
        field('Item', _item, 'order-sheet-item'),
        field('Qty', _qty, 'order-sheet-qty'),
        field('Ship to', _shipTo, 'order-sheet-ship'),
        Row(
          children: [
            Expanded(
              child: Text(
                _neededBy == null
                    ? 'Needed by: not said'
                    : 'Needed by: ${OrderForm(neededBy: _neededBy).text(OrderField.neededBy)}',
                style: t.body,
              ),
            ),
            TextLink(label: 'Pick a day', onTap: _pickDay),
            if (_neededBy != null)
              TextLink(
                label: 'Clear',
                onTap: () => setState(() => _neededBy = null),
              ),
          ],
        ),
        SizedBox(height: t.s16),
        BlackButton(
          key: const Key('order-sheet-save'),
          label: 'Save',
          onTap: () => Navigator.of(context).pop(
            widget.form.copyWith(
              item: _item.text.trim(),
              qty: _qty.text.trim(),
              shipTo: _shipTo.text.trim(),
              neededBy: () => _neededBy,
            ),
          ),
        ),
      ],
    );
  }
}
