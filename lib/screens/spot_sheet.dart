import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../directory.dart';
import '../widgets/parts.dart';

Future<MapSpot?> showSpotSheet(BuildContext context, Business business) =>
    showSheet<MapSpot>(context, (_) => SpotSheet(business: business));

class SpotSheet extends StatefulWidget {
  const SpotSheet({super.key, required this.business});

  final Business business;

  @override
  State<SpotSheet> createState() => _SpotSheetState();
}

class _SpotSheetState extends State<SpotSheet> {
  late final TextEditingController _address =
      TextEditingController(text: widget.business.address);
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _address.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _lookUp() async {
    final directory = Services.of(context).directory;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final business = widget.business.copyWith(address: _address.text.trim());
    await directory.store.saveBusiness(business);
    final spot = await directory.lookUp(business);
    if (!mounted) return;
    if (spot != null) {
      Navigator.of(context).pop(spot);
      return;
    }
    setState(() {
      _busy = false;
      _problem = 'We couldn’t place that address. Drop a pin where you are '
          'standing, or it’s placed on your next visit there.';
    });
  }

  Future<void> _pin() async {
    final directory = Services.of(context).directory;
    setState(() => _busy = true);
    final spot = await directory.pinHere(widget.business);
    if (!mounted) return;
    if (spot != null) {
      Navigator.of(context).pop(spot);
      return;
    }
    setState(() {
      _busy = false;
      _problem = 'Your location is off, so we couldn’t drop a pin.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Where is ${widget.business.name}?', style: t.sectionTitle),
        SizedBox(height: t.s4),
        Text(
          'Distances in your Directory use this spot. Looking up an address '
          'sends it to your phone’s map service.',
          style: t.caption,
        ),
        SizedBox(height: t.s16),
        TextField(
          controller: _address,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Address'),
        ),
        if (_problem != null) ...[
          SizedBox(height: t.s12),
          Text(_problem!, style: t.small.copyWith(color: t.live)),
        ],
        SizedBox(height: t.s16),
        BlackButton(
          label: 'Look up this address',
          icon: Icons.search,
          busy: _busy,
          onTap: _address.text.trim().isEmpty ? null : _lookUp,
        ),
        SizedBox(height: t.s8),
        GreyButton(
          label: 'Drop a pin where I am',
          icon: Icons.my_location,
          onTap: _busy ? null : _pin,
        ),
      ],
    );
  }
}
