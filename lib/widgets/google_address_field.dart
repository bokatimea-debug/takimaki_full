import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class GoogleAddressField extends StatefulWidget {
  const GoogleAddressField({super.key, required this.controller, required this.decoration, this.autofocus = false});
  final TextEditingController controller;
  final InputDecoration decoration;
  final bool autofocus;
  @override
  State<GoogleAddressField> createState() => _GoogleAddressFieldState();
}

class _GoogleAddressFieldState extends State<GoogleAddressField> {
  static const _channel = MethodChannel('takimaki/places');
  Timer? _timer;
  Timer? _deadline;
  void _cancelPending() { _timer?.cancel(); _deadline?.cancel(); }
  Future<T?> _request<T>(Future<T?> future) {
    final completer = Completer<T?>();
    _deadline?.cancel();
    final deadline = Timer(const Duration(seconds: 8), () {
      if (!completer.isCompleted) completer.completeError(TimeoutException('Places'));
    });
    _deadline = deadline;
    future.then((value) { deadline.cancel(); if (!completer.isCompleted) completer.complete(value); }, onError: (Object error, StackTrace stack) { deadline.cancel(); if (!completer.isCompleted) completer.completeError(error, stack); });
    return completer.future;
  }
  int _revision = 0;
  List<Map<dynamic, dynamic>> _suggestions = [];
  String? _error;
  LatLng? _point;
  bool _busy = false;
  @override
  void dispose() { _cancelPending(); _revision++; super.dispose(); }
  void _changed(String value) {
    _cancelPending();
    final revision = ++_revision;
    setState(() { _point = null; _suggestions = []; _error = null; _busy = false; });
    if (value.trim().length < 3) return;
    _timer = Timer(const Duration(milliseconds: 450), () async {
      if (!mounted) return;
      setState(() => _busy = true);
      try {
        final response = await _request(_channel.invokeListMethod<Map<dynamic,dynamic>>('suggest', {'query': value.trim()}));
        if (!mounted || revision != _revision) return;
        setState(() { _suggestions = response ?? []; _busy = false; });
      } catch (_) {
        if (!mounted || revision != _revision) return;
        setState(() { _error = 'A Google címkeresés nem érhető el.'; _busy = false; });
      }
    });
  }
  Future<void> _select(Map<dynamic,dynamic> item) async {
    _cancelPending();
    final revision = ++_revision;
    widget.controller.text = item['text'].toString();
    FocusScope.of(context).unfocus();
    setState(() { _suggestions = []; _busy = true; _error = null; });
    try {
      final result = await _request(_channel.invokeMapMethod<String,dynamic>('detail', {'id': item['id']}));
      if (!mounted || revision != _revision) return;
      if (result == null) throw StateError('No location');
      final point = LatLng((result['lat'] as num).toDouble(), (result['lng'] as num).toDouble());
      if (result['address'] is String) widget.controller.text = result['address'] as String;
      setState(() { _point = point; _busy = false; });
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() { _error = 'A cím térképes ellenőrzése sikertelen.'; _busy = false; });
    }
  }
  Future<void> _showMap() async {
    final point = _point;
    if (point == null) {
      _changed(widget.controller.text);
      return;
    }
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: const Text('Helyszín a térképen'),
      content: SizedBox(width: 320, height: 320, child: GoogleMap(
        initialCameraPosition: CameraPosition(target: point, zoom: 17),
        markers: {Marker(markerId: const MarkerId('address'), position: point)},
      )),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Bezárás'))],
    ));
  }
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(controller: widget.controller, autofocus: widget.autofocus,
        textCapitalization: TextCapitalization.words, onChanged: _changed,
        decoration: widget.decoration.copyWith(suffixIcon: IconButton(icon: const Icon(Icons.map_outlined), tooltip: 'Térkép', onPressed: _showMap))),
      if (_busy) const LinearProgressIndicator(value: 0.5),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      for (final item in _suggestions.take(5))
        ListTile(dense: true, leading: const Icon(Icons.location_on_outlined), title: Text(item['text'].toString()), onTap: () => _select(item)),
      if (_suggestions.isNotEmpty) const Align(alignment: Alignment.centerRight, child: Text('Google Maps', style: TextStyle(fontSize: 12))),
    ],
  );
}
