import 'package:flutter_test/flutter_test.dart';
import 'package:takimaki_full/data/service_pricing_catalog.dart';
import 'package:takimaki_full/widgets/service_choice_grid.dart';

void main() {
  test('apartment capability and price tiles match the approved compact set',
      () {
    expect(
      serviceOptionLabels['Apartmantakarítás'],
      orderedEquals(['Mosodai szolgáltatás', 'Helyszíni mosás', 'Takarítószer', 'Takarítóeszköz']),
    );
    expect(
      servicePriceItems['Apartmantakarítás'],
      orderedEquals(['Apartmantakarítás', 'Mosodai szolgáltatás', 'Takarítószer', 'Takarítóeszköz']),
    );
  });

  test('new services are available to customer and provider selectors', () {
    final names = serviceChoices.map((item) => item['name']).toSet();
    expect(names, containsAll(['Kárpittisztítás', 'Lefolyótisztítás']));
    expect(servicePriceItems['Kárpittisztítás'], isNotEmpty);
    expect(servicePriceItems['Lefolyótisztítás'], isNotEmpty);
  });

  test('trade-specific pricing choices and permit warnings are configured', () {
    expect(
        servicePriceItems['Gázszerelés'],
        containsAll([
          'Kiszállás',
          'Cirkó tisztítása és karbantartása',
          'Gázkonvektor tisztítása és karbantartása',
          'Gáztűzhely bekötése',
        ]));
    expect(
      pricingUnitsFor('Bútorösszeszerelés', 'Bútorösszeszerelés'),
      containsAll(['Ft/óra', 'Ft/alkalom', '%', 'Egyedi árajánlat']),
    );
    expect(
      pricingUnitsFor('Vízszerelés', 'Kiszállás'),
      orderedEquals(['Ft/alkalom', 'Egyedi árajánlat']),
    );
    expect(
      pricingUnitsFor('Gázszerelés', 'Kazántisztítás'),
      orderedEquals(['Ft/alkalom', 'Egyedi árajánlat']),
    );
    expect(serviceNeedsPermitWarning('Gázszerelés'), isTrue);
    expect(serviceNeedsPermitWarning('Villanyszerelés'), isTrue);
  });

  test('electrician and gas catalogs have all requested items', () {
    expect(servicePriceItems['Villanyszerelés'], hasLength(19));
    expect(servicePriceItems['Gázszerelés'], hasLength(12));
    for (final service in ['Apartmantakarítás', 'Általános takarítás', 'Nagytakarítás', 'Felújítás utáni takarítás']) {
      expect(serviceOptionLabels[service], containsAll(['Takarítószer', 'Takarítóeszköz']));
      expect(servicePriceItems[service], containsAll(['Takarítószer', 'Takarítóeszköz']));
    }
  });

  test('all cleaning services support multiple square metre price bands', () {
    for (final service in const [
      'Apartmantakarítás',
      'Általános takarítás',
      'Nagytakarítás',
      'Felújítás utáni takarítás',
    ]) {
      final primaryItem = servicePriceItems[service]!.first;
      expect(pricingUnitsFor(service, primaryItem), contains('Ft/m²-sáv'));
    }
  });
}
