const serviceOptionLabels = <String, List<String>>{
  'Apartmantakarítás': ['Mosodai szolgáltatás', 'Helyszíni mosás', 'Takarítószer', 'Takarítóeszköz'],
  'Általános takarítás': ['Takarítószer', 'Takarítóeszköz', 'Helyszíni mosás'],
  'Nagytakarítás': ['Takarítószer', 'Takarítóeszköz', 'Helyszíni mosás'],
  'Felújítás utáni takarítás': ['Takarítószer', 'Takarítóeszköz'],
  'Mosodai szolgáltatás': [
    'Mosás',
    'Vasalás',
    'Bértextília',
    'Háztól házig szolgáltatás',
  ],
};

const servicePriceItems = <String, List<String>>{
  'Apartmantakarítás': ['Apartmantakarítás', 'Mosodai szolgáltatás', 'Takarítószer', 'Takarítóeszköz'],
  'Mosodai szolgáltatás': ['Mosás', 'Vasalás', 'Bértextília', 'Kiszállás'],
  'Általános takarítás': ['Takarítás', 'Kiszállás', 'Takarítószer', 'Takarítóeszköz'],
  'Nagytakarítás': ['Nagytakarítás', 'Kiszállás', 'Takarítószer', 'Takarítóeszköz'],
  'Felújítás utáni takarítás': ['Felújítás utáni takarítás', 'Kiszállás', 'Takarítószer', 'Takarítóeszköz'],
  'Vízszerelés': ['Kiszállás', 'Szerelés'],
  'Gázszerelés': [
    'Kiszállás',
    'Hibafeltárás',
    'Cirkó javítása',
    'Cirkó tisztítása és karbantartása',
    'Gázkonvektor javítása',
    'Gázkonvektor tisztítása és karbantartása',
    'Gázüzemű átfolyós vízmelegítő javítása',
    'Gázüzemű átfolyós vízmelegítő tisztítása és karbantartása',
    'Gázszivárgás ellenőrzése',
    'Termosztát szerelése, cseréje',
    'Gáztűzhely bekötése',
    'Egyéb gázszerelési munkák',
  ],
  'Villanyszerelés': [
    'Kiszállás',
    'Hibafeltárás',
    'Elektromos hiba javítása',
    'Konnektor szerelése, cseréje',
    'Villanykapcsoló szerelése, cseréje',
    'Lámpa, csillár felszerelése',
    'LED-világítás szerelése',
    'Kismegszakító cseréje',
    'FI-relé szerelése, cseréje',
    'Biztosítéktábla szerelése, cseréje',
    'Elektromos sütő bekötése',
    'Elektromos főzőlap bekötése',
    'Villanybojler bekötése',
    'Ventilátor bekötése',
    'Elektromos vezetékek javítása, cseréje',
    'Új elektromos kiállás kialakítása',
    'Teljes elektromos hálózat kiépítése, felújítása',
    'Villamos biztonsági felülvizsgálat',
    'Egyéb villanyszerelési munkák',
  ],
  'Karbantartás': ['Kiszállás', 'Karbantartás'],
  'Klímatisztítás és -javítás': ['Kiszállás', 'Klímatisztítás', 'Klímajavítás'],
  'Bútorösszeszerelés': ['Kiszállás', 'Bútorösszeszerelés'],
  'Kárpittisztítás': [
    'Kiszállás',
    'Kanapé',
    'Fotel',
    'Szék',
    'Matrac',
    'Kárpittisztítás',
  ],
  'Lefolyótisztítás': ['Kiszállás', 'Lefolyótisztítás', 'Duguláselhárítás'],
};

List<String> pricingUnitsFor(String service, String item) {
  if (item == 'Takarítószer' || item == 'Takarítóeszköz') return const ['Ft/alkalom'];
  if (item == 'Kazántisztítás' || item == 'Konvektortisztítás') {
    return const ['Ft/alkalom', 'Egyedi árajánlat'];
  }
  if (item == 'Klímatisztítás') {
    return const ['Ft/egység', 'Ft/alkalom', 'Egyedi árajánlat'];
  }
  if (item == 'Szerelés' || item == 'Klímajavítás') {
    return const ['Ft/óra', 'Ft/alkalom', 'Egyedi árajánlat'];
  }
  if (service == 'Bútorösszeszerelés' && item == 'Bútorösszeszerelés') {
    return const ['Ft/óra', 'Ft/alkalom', '%', 'Egyedi árajánlat'];
  }
  if (item == 'Kiszállás') return const ['Ft/alkalom', 'Egyedi árajánlat'];
  if (item == 'Ágyneműmosás' || item == 'Bértextília') {
    return const ['Ft/fő', 'Ft/kg', 'Ft/darab', 'Egyedi árajánlat'];
  }
  if (item == 'Mosás' || item == 'Vasalás') {
    return const [
      'Ft/kg',
      'Ft/fő',
      'Ft/darab',
      'Ft/óra',
      'Ft/alkalom',
      'Egyedi árajánlat',
    ];
  }
  if (service == 'Apartmantakarítás' || service.contains('takarítás')) {
    return const [
      'Ft/m²-sáv',
      'Ft/m²',
      'Ft/óra',
      'Ft/alkalom',
      'Egyedi árajánlat',
    ];
  }
  if (service == 'Mosodai szolgáltatás') {
    return const [
      'Ft/kg',
      'Ft/fő',
      'Ft/darab',
      'Ft/alkalom',
      'Egyedi árajánlat',
    ];
  }
  return const ['Ft/óra', 'Ft/alkalom', 'Ft/darab', 'Egyedi árajánlat'];
}

bool serviceNeedsPermitWarning(String? service) =>
    service == 'Villanyszerelés' || service == 'Gázszerelés';
