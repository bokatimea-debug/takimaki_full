import '../widgets/service_choice_grid.dart';
import '../utils/public_name.dart';
import '../widgets/taki_app_bar.dart';

import 'package:flutter/material.dart';

import '../services/local_marketplace_store.dart';
import '../services/sanctions_store.dart';
import '../theme.dart';
import '../widgets/branded_background.dart';
import '../utils/work_schedule.dart';

class ProviderRequestsScreen extends StatefulWidget {
  const ProviderRequestsScreen({super.key});
  @override
  State<ProviderRequestsScreen> createState() => _ProviderRequestsScreenState();
}

class _ProviderRequestsScreenState extends State<ProviderRequestsScreen> {
  List<Map<String, dynamic>> _requests = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _requests = await LocalMarketplaceStore.providerRequests();
    _requests.sort((a, b) {
      final aSos = a['is_sos'] == true;
      final bSos = b['is_sos'] == true;
      if (aSos != bSos) return aSos ? -1 : 1;
      return (b['created_at']?.toString() ?? '').compareTo(
        a['created_at']?.toString() ?? '',
      );
    });
    if (mounted) setState(() {});
  }

  Future<void> _acceptSos(Map<String, dynamic> request) async {
    final suspendedUntil = await SanctionsStore.providerSosSuspendedUntil();
    if (suspendedUntil != null && DateTime.now().isBefore(suspendedUntil)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        'Az expressz rendelési hozzáférésed ${suspendedUntil.toLocal().toString().split(' ').first}-ig fel van függesztve.',
      )));
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Expressz rendelés elfogadása'),
        content: SingleChildScrollView(child: Text(
          "${request['service']} • ${request['listed_price']} Ft\n"
          "${request['address']}\n${request['date']} • ${request['time']}\n"
          "${request['note'] ?? ''}\n"
          'Csak akkor fogadd el, ha biztosan megérkezel a megadott időablakon belül. Expressz rendelésnél történt meg nem jelenés bejelentése után az expressz hozzáférésed 3 hónapra felfüggesztésre kerül.',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Mégse')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Biztosan vállalom')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await LocalMarketplaceStore.acceptSosRequest(request);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Expressz rendelés elfogadva. A megrendelő értesítést kapott.'),
      ));
      await _load();
    } on StateError catch (error) {
      if (mounted) ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message.toString())));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: TakiAppBar(title: const Text('Új ajánlatkérések')),
    body: SafeArea(
      top: false,
      child: BrandedBackground(
        child: _requests.isEmpty
            ? const TakiEmptyState(
                icon: Icons.notifications_none_rounded,
                title: 'Most nincs új munka',
                text: 'Az új ajánlatkérések automatikusan itt jelennek meg.',
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                itemCount: _requests.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final request = _requests[index];
                  final end = WorkSchedule.end(request);
                  final endText = end == null
                      ? ''
                      : '${end.hour.toString().padLeft(2, '0')}:${end.minute.toString().padLeft(2, '0')}';
                  final isSos = request['is_sos'] == true;
                  final fee = request['listed_price'];
                  final priced = fee is int && fee > 0;
                  final address = (request['address'] ?? '').toString()
                      .replaceFirst(RegExp(r',?\s+Magyarország
                    color: isSos ? const Color(0xFFFFE2D6) : index.isEven ? takiFieldSurface : takiYellowSoft,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Padding(
                      padding: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isSos) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: takiOrange, borderRadius: BorderRadius.circular(20)),
                              child: Text('⚡ Expressz', style: const TextStyle(fontWeight: FontWeight.w900, color: takiTealDark)),
                            ),
                            const SizedBox(height: 2),
                          ],
                          Row(
                            children: [
                              Image.asset(
                                serviceImage(
                                  request['service']?.toString() ?? '',
                                ),
                                width: 28,
                                height: 28,
                                fit: BoxFit.contain,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  request['service']?.toString() ?? '',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${peerNameFor(request, 'customer')} • $address',
                          ),
                          Text(
                            '${request['date'] ?? ''} • ${request['time'] ?? ''}–$endText${request['area_sqm'] == null ? '' : ' • ${request['area_sqm']} m²'}',
                            style: const TextStyle(
                              color: takiMutedText,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (isSos)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                priced ? 'Munkadíj: $fee Ft' : 'A munkadíj megadására vár',
                                style: const TextStyle(
                                  color: takiTealDark,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          if ((request['service_options'] as List?)
                                  ?.isNotEmpty ==
                              true)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                (request['service_options'] as List).join(
                                  ' • ',
                                ),
                                style: const TextStyle(
                                  color: takiTealDark,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          if (!isSos || priced)
                            FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(36),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                              backgroundColor: takiTeal, foregroundColor: Colors.white,
                            ),
                            onPressed: request['status'] == 'accepted'
                                ? null
                                : isSos
                                    ? () => _acceptSos(request)
                                : () async {
                                    final result = await Navigator.pushNamed(
                                      context,
                                      '/provider/offer_reply',
                                      arguments: request,
                                    );
                                    if (result == true) {
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text('Ajánlat elküldve.'),
                                        ),
                                      );
                                      await _load();
                                    }
                                  },
                            child: Text(
                              isSos
                                  ? 'Részletek és elfogadás'
                                  : request['status'] == 'offered'
                                  ? 'Ajánlat módosítása'
                                  : 'Ajánlat küldése',
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    ),
  );
}
), '');
                  return TakiPanel(
                    color: isSos ? const Color(0xFFFFE2D6) : index.isEven ? takiFieldSurface : takiYellowSoft,
                    padding: const EdgeInsets.all(16),
                    child: Padding(
                      padding: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isSos) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(color: takiOrange, borderRadius: BorderRadius.circular(20)),
                              child: Text('⚡ Expressz • ${request['sos_arrival_within_hours']} órán belül', style: const TextStyle(fontWeight: FontWeight.w900, color: takiTealDark)),
                            ),
                            const SizedBox(height: 2),
                          ],
                          Row(
                            children: [
                              Image.asset(
                                serviceImage(
                                  request['service']?.toString() ?? '',
                                ),
                                width: 28,
                                height: 28,
                                fit: BoxFit.contain,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  request['service']?.toString() ?? '',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${peerNameFor(request, 'customer')} • ${request['address'] ?? ''}',
                          ),
                          Text(
                            '${request['date'] ?? ''} • ${request['time'] ?? ''}–$endText${request['area_sqm'] == null ? '' : ' • ${request['area_sqm']} m²'}',
                            style: const TextStyle(
                              color: takiMutedText,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (isSos)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                'Kiírt munkadíj: ${request['listed_price'] ?? request['price']} Ft',
                                style: const TextStyle(
                                  color: takiTealDark,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          if ((request['service_options'] as List?)
                                  ?.isNotEmpty ==
                              true)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                (request['service_options'] as List).join(
                                  ' • ',
                                ),
                                style: const TextStyle(
                                  color: takiTealDark,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          const SizedBox(height: 14),
                          FilledButton(
                            style: isSos ? FilledButton.styleFrom(backgroundColor: takiTeal, foregroundColor: Colors.white) : null,
                            onPressed: request['status'] == 'accepted'
                                ? null
                                : isSos
                                    ? () => _acceptSos(request)
                                : () async {
                                    final result = await Navigator.pushNamed(
                                      context,
                                      '/provider/offer_reply',
                                      arguments: request,
                                    );
                                    if (result == true) {
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text('Ajánlat elküldve.'),
                                        ),
                                      );
                                      await _load();
                                    }
                                  },
                            child: Text(
                              isSos
                                  ? 'Részletek és elfogadás'
                                  : request['status'] == 'offered'
                                  ? 'Ajánlat módosítása'
                                  : 'Ajánlat küldése',
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    ),
  );
}
