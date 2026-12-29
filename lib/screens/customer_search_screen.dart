import '../services/pin_security.dart';
import '../widgets/google_address_field.dart';
import '../widgets/taki_app_bar.dart';

import "package:flutter/material.dart";

import "../data/service_pricing_catalog.dart";
import "../services/local_marketplace_store.dart";
import "../services/sanctions_store.dart";
import "../theme.dart";
import "../widgets/branded_background.dart";
import "../widgets/service_choice_grid.dart";

class CustomerSearchScreen extends StatefulWidget {
  const CustomerSearchScreen({super.key, this.startAsSos = false});
  final bool startAsSos;
  @override
  State<CustomerSearchScreen> createState() => _CustomerSearchScreenState();
}

class _CustomerSearchScreenState extends State<CustomerSearchScreen> {
  bool _saving = false;
  final Map<String, String> _errors = {};
  final _serviceKey = GlobalKey();
  final _addressKey = GlobalKey();
  final _areaKey = GlobalKey();
  final _dateKey = GlobalKey();
  final _timeKey = GlobalKey();
  void _reveal(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (mounted && target != null)
        Scrollable.ensureVisible(
          target,
          alignment: .15,
          duration: const Duration(milliseconds: 200),
        );
    });
  }

  String? _service;
  DateTime? _date;
  TimeOfDay? _startTime;
  TimeOfDay? _endTime;
  final _addressController = TextEditingController();
  final _areaController = TextEditingController();
  final _noteController = TextEditingController();
  final Set<String> _requestedOptions = {};
  bool _isSos = false;
  int _sosHours = 2;
  final _sosPriceController = TextEditingController();
  String? _editingRequestId;
  bool _editingExpress = false;
  final List<DateTime> _selectedDays = [];
  bool _routeDataLoaded = false;

  @override
  void initState() {
    super.initState();
    _isSos = widget.startAsSos;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_routeDataLoaded) return;
    _routeDataLoaded = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is! Map) return;
    if (args['selected_days'] is List<DateTime>) {
      _selectedDays.addAll(args['selected_days'] as List<DateTime>);
      if (_selectedDays.isNotEmpty) _date = _selectedDays.first;
      return;
    }
    if (args['edit_request'] != true && args['is_sos'] != true) return;
    final order = Map<String, dynamic>.from(args);
    _editingRequestId = (order['request_id'] ?? order['id'] ?? '').toString();
    if (_editingRequestId!.isEmpty) {
      _editingRequestId = null;
      return;
    }
    _editingExpress = order['is_sos'] == true;
    _isSos = _editingExpress;
    _service = (order['service'] ?? order['title'])?.toString();
    _addressController.text = order['address']?.toString() ?? '';
    _areaController.text = order['area_sqm']?.toString() ?? '';
    _noteController.text = order['note']?.toString() ?? '';
    _sosPriceController.text = (order['listed_price'] ?? order['price'] ?? '').toString();
    _sosHours = int.tryParse(order['sos_arrival_within_hours']?.toString() ?? '') ?? 2;
    _requestedOptions.addAll((order['service_options'] as List? ?? const []).map((item) => item.toString()));
    final date = DateTime.tryParse('${order['date'] ?? ''}T${order['time'] ?? ''}:00');
    if (date != null) {
      _date = date;
      _startTime = TimeOfDay(hour: date.hour, minute: date.minute);
      final duration = int.tryParse(order['duration_minutes']?.toString() ?? '') ?? 120;
      final endMinutes = date.hour * 60 + date.minute + duration;
      _endTime = endMinutes < 24 * 60
          ? TimeOfDay(hour: endMinutes ~/ 60, minute: endMinutes % 60)
          : null;
      _refreshExpress();
    }
  }

  Future<void> _chooseService() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .88,
          child: Column(
            children: [
              const Text(
                'Válassz szolgáltatást',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: ServiceChoiceGrid(
                    selected: _service,
                    compact: true,
                    onSelected: (name) => Navigator.pop(context, name),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null && mounted && selected != _service) {
      setState(() {
        _service = selected;
        _requestedOptions.clear();
        _errors.remove('service');
      });
    }
  }

  bool get _needsArea => const {
    'Apartmantakarítás',
    'Általános takarítás',
    'Nagytakarítás',
    'Felújítás utáni takarítás',
  }.contains(_service);

  bool get _expressOnly => widget.startAsSos || _editingExpress;

  bool _validExpressStart(DateTime start, DateTime now) =>
      !start.isBefore(now.add(const Duration(hours: 1))) &&
      !start.isAfter(now.add(const Duration(hours: 72)));

  Future<void> _pickDate() async {
    if (_selectedDays.length > 1) return;
    final now = DateTime.now();
    final first = DateUtils.dateOnly(_expressOnly ? now.add(const Duration(hours: 1)) : now);
    final last = _expressOnly ? DateUtils.dateOnly(now.add(const Duration(hours: 72))) : DateTime(now.year + 1, now.month, now.day);
    final selected = DateUtils.dateOnly(_date ?? first);
    final d = await showDatePicker(
      context: context,
      initialDate: selected.isBefore(first) || selected.isAfter(last) ? first : selected,
      firstDate: first,
      lastDate: last,
    );
    if (d != null) setState(() {
      _date = d;
      _selectedDays.clear();
      if (_expressOnly && _startTime != null && !_validExpressStart(DateTime(d.year, d.month, d.day, _startTime!.hour, _startTime!.minute), DateTime.now())) {
        _startTime = null;
        _endTime = null;
      }
      _refreshExpress();
    });
  }

  Future<void> _pickStartTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _startTime ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (t != null && mounted) {
      final day = _date;
      if (_expressOnly && (day == null || !_validExpressStart(DateTime(day.year, day.month, day.day, t.hour, t.minute), DateTime.now()))) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Válassz dátumot és 1–72 órán belüli kezdést.')));
        return;
      }
      setState(() {
        _startTime = t;
        if (_endTime == null || _minutesOf(_endTime!) <= _minutesOf(t)) {
          final suggested = _minutesOf(t) + 120;
          _endTime = suggested < 24 * 60
              ? TimeOfDay(hour: suggested ~/ 60, minute: suggested % 60)
              : null;
        }
        _refreshExpress();
      });
    }
  }

  Future<void> _pickEndTime() async {
    final initial = _endTime ?? const TimeOfDay(hour: 11, minute: 0);
    final t = await showTimePicker(context: context, initialTime: initial);
    if (t != null) setState(() => _endTime = t);
  }

  void _refreshExpress() {
    if (_date == null || _startTime == null) {
      _isSos = _expressOnly;
      return;
    }
    final start = DateTime(
      _date!.year,
      _date!.month,
      _date!.day,
      _startTime!.hour,
      _startTime!.minute,
    );
    final now = DateTime.now();
    _isSos = _expressOnly;
    if (_isSos) {
      _sosHours = ((start.difference(now).inMinutes + 59) ~/ 60)
          .clamp(1, 72)
          .toInt();
    }
  }

  int _minutesOf(TimeOfDay time) => time.hour * 60 + time.minute;

  Future<void> _search() async {
    if (_saving) return;
    if (!await PinSecurity.confirm(context) || !mounted) return;
    setState(() => _saving = true);
    try {
      await _submit();
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message.toString())),
        );
      }
    } catch (error, stack) {
      debugPrint('Order submission failed: ${error.runtimeType}\n$stack');
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('A rendelés mentése nem sikerült. Próbáld újra.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submit() async {
    if (await SanctionsStore.isCustomerSuspended()) {
      final until = await SanctionsStore.customerSuspendedUntil();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "A fiók ${until?.toLocal().toString().split(' ').first ?? ''}-ig fel van függesztve.",
          ),
        ),
      );
      return;
    }
    final canCreate = _editingRequestId != null || await LocalMarketplaceStore.canCustomerCreateOrder();
    if (!mounted) return;
    if (!canCreate) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Előfizetés szükséges"),
          content: const Text(
            "A 3 hónapos ingyenes időszak lejárt. Új rendeléshez 3 000 Ft/hó megrendelői előfizetés szükséges.",
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, "/subscriptions");
              },
              child: const Text("Előfizetések"),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Rendben"),
            ),
          ],
        ),
      );
      return;
    }
    setState(() {
      _errors.clear();
      if (_service == null) _errors['service'] = 'Válassz szolgáltatást.';
      if (_addressController.text.trim().isEmpty)
        _errors['address'] = 'Add meg a címet.';
      if (_needsArea && (int.tryParse(_areaController.text.trim()) ?? 0) <= 0)
        _errors['area'] = 'Adj meg érvényes alapterületet.';
      if (_date == null) _errors['date'] = 'Válassz dátumot.';
      if (_startTime == null || _endTime == null)
        _errors['time'] = 'Add meg a kezdést és a befejezést.';
    });
    if (_errors.isNotEmpty) {
      _reveal(
        {
          'service': _serviceKey,
          'address': _addressKey,
          'area': _areaKey,
          'date': _dateKey,
          'time': _timeKey,
        }[_errors.keys.first]!,
      );
      return;
    }
    final dateTime = DateTime(_date!.year, _date!.month, _date!.day, _startTime!.hour, _startTime!.minute);
    if (_expressOnly && !_validExpressStart(dateTime, DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Expressz rendelésnél a kezdés 1–72 órán belül lehet.')));
      return;
    }
    _refreshExpress();
    final fee = _isSos ? int.tryParse(_sosPriceController.text.replaceAll(RegExp(r'\s'), '')) : null;
    if (_isSos && (fee == null || fee <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Adj meg pozitív munkadíjat forintban.')),
      );
      return;
    }
    final dates = _selectedDays.isEmpty ? [_date!] : _selectedDays;
    final starts = dates.map((day) => DateTime(day.year, day.month, day.day,
        _startTime!.hour, _startTime!.minute)).toList();
    if (starts.any((start) => !start.isAfter(DateTime.now()))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "A kezdésnek későbbi időpontnak kell lennie.",
          ),
        ),
      );
      return;
    }
    final durationMinutes = _minutesOf(_endTime!) - _minutesOf(_startTime!);
    if (durationMinutes <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "A befejezési időnek későbbinek kell lennie a kezdésnél.",
          ),
        ),
      );
      return;
    }
    final laundry = _service == "Mosodai szolgáltatás" ||
        _requestedOptions.contains('Mosodai szolgáltatás') ||
        _requestedOptions.contains('Helyszíni mosás');
    String requestId;
    if (_editingRequestId != null) {
      requestId = _editingRequestId!;
      await LocalMarketplaceStore.updatePendingRequest(
        requestId: requestId,
        service: _service!,
        address: _addressController.text.trim(),
        note: _noteController.text.trim(),
        dateTime: dateTime,
        durationMinutes: durationMinutes,
        isExpress: _isSos,
        listedPrice: fee,
        serviceOptions: _requestedOptions.toList(),
        areaSqm: _needsArea ? int.parse(_areaController.text.trim()) : null,
        laundryAndIroning: laundry,
      );
    } else {
      final ids = await LocalMarketplaceStore.createRequests(
        durationMinutes: durationMinutes,
        service: _service!,
        address: _addressController.text.trim(),
        dates: starts,
        note: _noteController.text.trim(),
        laundryAndIroning: laundry,
        serviceOptions: _requestedOptions.toList(),
        areaSqm: _needsArea ? int.parse(_areaController.text.trim()) : null,
        isExpress: _isSos,
        listedPrice: fee,
      );
      requestId = ids.first;
    }
    if (!mounted) return;
    if (_editingRequestId != null) {
      Navigator.pop(context, true);
      return;
    }
    if (starts.length > 1 || _isSos) {
      Navigator.pushNamedAndRemoveUntil(context, '/customer/orders',
          (route) => route.settings.name == '/customer/profile' || route.isFirst);
      return;
    }
    Navigator.pushReplacementNamed(
      context,
      "/offers",
      arguments: {
        "request_id": requestId,
        "service": _service,
        "address": _addressController.text.trim(),
        "date": _date,
        "time": _startTime,
        "laundry_and_ironing":
            _service == "Mosodai szolgáltatás" ||
            _requestedOptions.contains('Mosodai szolgáltatás') ||
            _requestedOptions.contains('Helyszíni mosás'),
        "service_options": _requestedOptions.toList(),
      },
    );
  }

  @override
  void dispose() {
    _addressController.dispose();
    _areaController.dispose();
    _noteController.dispose();
    _sosPriceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String dFmt(DateTime? d) => d == null
        ? "Válassz dátumot"
        : "${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}.";
    String tFmt(TimeOfDay? t) => t == null
        ? "Válassz időt"
        : "${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}";

    return Scaffold(
      appBar: TakiAppBar(title: Text(_editingRequestId != null ? 'Rendelés szerkesztése' : (_isSos ? 'Expressz rendelés' : 'Új megrendelés'))),
      body: BrandedBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          children: [
            if (_isSos) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: takiYellowSoft, borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Expressz rendelés', style: TextStyle(fontWeight: FontWeight.w800, color: takiNavy)),
                  const SizedBox(height: 4),
                  const Text('A 72 órán belül kezdődő munkák kiemelten jelennek meg.'),
                ]),
              ),
              const SizedBox(height: 8),
            ],
            const Text(
              'Szolgáltatás *',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: takiNavy,
              ),
            ),
            const SizedBox(height: 8),
            Material(
              key: _serviceKey,
              color: takiMint,
              borderRadius: BorderRadius.circular(18),
              child: ListTile(
                key: const ValueKey('customer-service-selector'),
                minTileHeight: 56,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                leading: _service == null
                    ? const Icon(Icons.design_services_outlined, color: takiNavy)
                    : Image.asset(
                        serviceImage(_service!),
                        width: 44,
                        height: 44,
                        fit: BoxFit.contain,
                      ),
                title: Text(
                  _service ?? 'Válassz szolgáltatást',
                  style: const TextStyle(
                    color: takiNavy,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                trailing: const Icon(Icons.expand_more, color: takiNavy),
                onTap: _chooseService,
              ),
            ),
            if (_errors['service'] != null)
              Text(
                _errors['service']!,
                style: const TextStyle(color: Colors.red),
              ),
            if (serviceOptionLabels.containsKey(_service)) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: serviceOptionLabels[_service]!
                    .map(
                      (option) => FilterChip(
                        key: ValueKey('customer-option-$option'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        selected: _requestedOptions.contains(option),
                        showCheckmark: true,
                        backgroundColor: takiYellowSoft,
                        selectedColor: takiTeal,
                        checkmarkColor: Colors.white,
                        side: BorderSide(
                          color: _requestedOptions.contains(option)
                              ? takiTeal
                              : const Color(0xFFE4C56F),
                        ),
                        labelStyle: TextStyle(
                          color: _requestedOptions.contains(option)
                              ? Colors.white
                              : takiTealDark,
                          fontWeight: FontWeight.w800,
                        ),
                        label: Text(option),
                        onSelected: (value) => setState(() {
                          value
                              ? _requestedOptions.add(option)
                              : _requestedOptions.remove(option);
                        }),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 12),
            GoogleAddressField(
              key: _addressKey,
              controller: _addressController,
              decoration: InputDecoration(
                errorText: _errors['address'],
                labelText: "Cím kiválasztása",
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                hintText: "Budapest, utca és házszám",
                prefixIcon: Icon(Icons.location_on_outlined),
                suffixIcon: Icon(Icons.map_outlined),
              ),
            ),
            if (_needsArea) ...[
              const SizedBox(height: 8),
              TextField(
                key: _areaKey,
                controller: _areaController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  errorText: _errors['area'],
                  labelText: 'Alapterület (m²)',
                  hintText: 'Például 65',
                  isDense: true,
                  prefixIcon: Icon(Icons.square_foot_rounded),
                  suffixText: 'm²',
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (_errors['date'] != null)
              Text(_errors['date']!, style: const TextStyle(color: Colors.red)),
            OutlinedButton(
              key: _dateKey,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: _pickDate,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(_selectedDays.length > 1 ? "${_selectedDays.length} kijelölt nap" : dFmt(_date)),
              ),
            ),
            const SizedBox(height: 8),
            if (_errors['time'] != null)
              Text(_errors['time']!, style: const TextStyle(color: Colors.red)),
            Row(
              key: _timeKey,
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: _pickStartTime,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _startTime == null
                            ? "Kezdés"
                            : "Kezdés: ${tFmt(_startTime)}",
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: _pickEndTime,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _endTime == null
                            ? "Befejezés"
                            : "Befejezés: ${tFmt(_endTime)}",
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_isSos) ...[
              TextField(
                key: const ValueKey('express-fee'),
                controller: _sosPriceController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Felajánlott munkadíj *',
                  suffixText: 'Ft',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _noteController,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: "Megjegyzés (opcionális)",
                hintText: "Írd le a feladat fontos részleteit…",
                alignLabelWithHint: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                suffixIcon: Padding(
                  padding: EdgeInsets.only(bottom: 28),
                  child: Icon(Icons.notes_rounded),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: takiTeal,
                minimumSize: const Size.fromHeight(48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
              onPressed: _saving ? null : _search,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      _editingRequestId != null
                          ? 'Változások mentése'
                          : (_isSos ? "Expressz rendelés kiküldése" : "Ajánlatok kérése"),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(Icons.arrow_forward_rounded),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

