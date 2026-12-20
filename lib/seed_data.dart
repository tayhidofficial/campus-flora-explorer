import 'models.dart';

/// SAMPLE seed data for v1 development.
///
/// Species information (names, family, seasons) is real for these common
/// Bangladeshi campus plants, but the mapped points are plausible sample
/// locations around Government Edward College, Pabna (24.01227, 89.23959),
/// NOT field-verified records. They will be replaced gradually by real
/// field collection. The UI labels sample records as sample data.
const double campusLat = 24.01227;
const double campusLng = 89.23959;

const List<Species> seedSpecies = [
  Species(
    id: 'krishnachura',
    englishName: 'Krishnachura',
    banglaName: 'কৃষ্ণচূড়া',
    scientificName: 'Delonix regia',
    family: 'Fabaceae',
    habit: 'Tree',
    floweringMonths: [4, 5, 6, 7],
    fruiting: 'August – October',
    native: false,
    description:
        'A flamboyant flowering tree with a wide umbrella canopy and brilliant '
        'red-orange blossoms in summer. Widely planted on campuses and roadsides.',
    uses: 'Ornamental, shade',
  ),
  Species(
    id: 'neem',
    englishName: 'Neem',
    banglaName: 'নিম',
    scientificName: 'Azadirachta indica',
    family: 'Meliaceae',
    habit: 'Tree',
    floweringMonths: [3, 4, 5],
    fruiting: 'June – August',
    native: true,
    description:
        'A fast-growing evergreen tree valued for its medicinal leaves, bark '
        'and seeds, and for deep shade.',
    uses: 'Medicinal, shade, timber',
  ),
  Species(
    id: 'jarul',
    englishName: 'Jarul',
    banglaName: 'জারুল',
    scientificName: 'Lagerstroemia speciosa',
    family: 'Lythraceae',
    habit: 'Tree',
    floweringMonths: [4, 5, 6, 7],
    fruiting: 'September – November',
    native: true,
    description:
        'A medium tree with smooth mottled bark and clusters of purple-pink '
        'flowers in early summer. Common near ponds and wetlands.',
    uses: 'Ornamental, timber',
  ),
  Species(
    id: 'hibiscus',
    englishName: 'Hibiscus',
    banglaName: 'জবা',
    scientificName: 'Hibiscus rosa-sinensis',
    family: 'Malvaceae',
    habit: 'Shrub',
    floweringMonths: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
    fruiting: 'Year-round',
    native: false,
    description:
        'An evergreen garden shrub with large red trumpet flowers blooming '
        'almost throughout the year.',
    uses: 'Ornamental, medicinal',
  ),
  Species(
    id: 'tulsi',
    englishName: 'Tulsi',
    banglaName: 'তুলসী',
    scientificName: 'Ocimum tenuiflorum',
    family: 'Lamiaceae',
    habit: 'Herb',
    floweringMonths: [10, 11, 12, 1, 2],
    fruiting: 'Winter',
    native: true,
    description:
        'A small aromatic herb grown near homes and temples, widely used in '
        'traditional medicine.',
    uses: 'Medicinal, religious',
  ),
  Species(
    id: 'mango',
    englishName: 'Mango',
    banglaName: 'আম',
    scientificName: 'Mangifera indica',
    family: 'Anacardiaceae',
    habit: 'Tree',
    floweringMonths: [1, 2, 3],
    fruiting: 'May – July',
    native: true,
    description:
        'The king of fruits — a large evergreen tree with dense shade and '
        'sweet summer fruit. A campus landmark wherever it stands.',
    uses: 'Fruit, shade, timber',
  ),
  Species(
    id: 'jackfruit',
    englishName: 'Jackfruit',
    banglaName: 'কাঁঠাল',
    scientificName: 'Artocarpus heterophyllus',
    family: 'Moraceae',
    habit: 'Tree',
    floweringMonths: [2, 3, 4],
    fruiting: 'June – August',
    native: true,
    description:
        'Bangladesh\'s national fruit. A sturdy evergreen tree bearing the '
        'largest tree-borne fruit in the world.',
    uses: 'Fruit, timber',
  ),
  Species(
    id: 'banyan',
    englishName: 'Banyan',
    banglaName: 'বট',
    scientificName: 'Ficus benghalensis',
    family: 'Moraceae',
    habit: 'Tree',
    floweringMonths: [3, 4, 5],
    fruiting: 'May – June',
    native: true,
    description:
        'A majestic fig with aerial prop roots that can spread into a grove. '
        'A keystone species for birds and shade.',
    uses: 'Shade, ecological',
  ),
  Species(
    id: 'rain-tree',
    englishName: 'Rain Tree',
    banglaName: 'রেইনট্রি',
    scientificName: 'Samanea saman',
    family: 'Fabaceae',
    habit: 'Tree',
    floweringMonths: [3, 4, 5, 6],
    fruiting: 'August – October',
    native: false,
    description:
        'A huge spreading shade tree with pink powder-puff flowers, planted '
        'along roads and fields across Bangladesh.',
    uses: 'Shade, timber',
  ),
  Species(
    id: 'mahogany',
    englishName: 'Mahogany',
    banglaName: 'মেহগনি',
    scientificName: 'Swietenia mahagoni',
    family: 'Meliaceae',
    habit: 'Tree',
    floweringMonths: [4, 5, 6],
    fruiting: 'October – December',
    native: false,
    description:
        'A tall straight timber tree with glossy compound leaves, widely '
        'planted in institutional campuses.',
    uses: 'Timber, shade',
  ),
  Species(
    id: 'coconut',
    englishName: 'Coconut',
    banglaName: 'নারকেল',
    scientificName: 'Cocos nucifera',
    family: 'Arecaceae',
    habit: 'Tree',
    floweringMonths: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
    fruiting: 'Year-round',
    native: true,
    description:
        'A tall palm with a crown of feather leaves, giving fruit, water, '
        'fibre and oil through the year.',
    uses: 'Fruit, oil, fibre',
  ),
  Species(
    id: 'papaya',
    englishName: 'Papaya',
    banglaName: 'পেঁপে',
    scientificName: 'Carica papaya',
    family: 'Caricaceae',
    habit: 'Herb',
    floweringMonths: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
    fruiting: 'Year-round',
    native: false,
    description:
        'A fast-growing soft-stemmed plant with a crown of palmate leaves '
        'and sweet orange fruit.',
    uses: 'Fruit, medicinal',
  ),
];

/// Sample mapped points (see note above — not field-verified yet).
const List<Plant> seedPlants = [
  Plant(id: 's1', speciesId: 'krishnachura', lat: 24.01261, lng: 89.24002, landmark: 'Kamal Uddin Hall area', sample: true),
  Plant(id: 's2', speciesId: 'krishnachura', lat: 24.01184, lng: 89.23891, landmark: 'College Gate road', sample: true),
  Plant(id: 's3', speciesId: 'neem', lat: 24.01298, lng: 89.23921, landmark: 'Central Library front', sample: true),
  Plant(id: 's4', speciesId: 'jarul', lat: 24.01342, lng: 89.24048, landmark: 'Pond side', sample: true),
  Plant(id: 's5', speciesId: 'hibiscus', lat: 24.01205, lng: 89.23988, landmark: 'Botany Dept garden', sample: true),
  Plant(id: 's6', speciesId: 'tulsi', lat: 24.01172, lng: 89.23934, landmark: 'Central Mosque corner', sample: true),
  Plant(id: 's7', speciesId: 'mango', lat: 24.01310, lng: 89.23862, landmark: 'Playground west side', sample: true),
  Plant(id: 's8', speciesId: 'jackfruit', lat: 24.01145, lng: 89.24021, landmark: 'Auditorium back side', sample: true),
  Plant(id: 's9', speciesId: 'banyan', lat: 24.01227, lng: 89.24110, landmark: 'Main field corner', sample: true),
  Plant(id: 's10', speciesId: 'rain-tree', lat: 24.01098, lng: 89.23959, landmark: 'College Gate', sample: true),
  Plant(id: 's11', speciesId: 'rain-tree', lat: 24.01366, lng: 89.23902, landmark: 'Physics Dept road', sample: true),
  Plant(id: 's12', speciesId: 'mahogany', lat: 24.01274, lng: 89.24071, landmark: 'Chemistry Dept front', sample: true),
  Plant(id: 's13', speciesId: 'coconut', lat: 24.01328, lng: 89.24015, landmark: 'Pond north bank', sample: true),
  Plant(id: 's14', speciesId: 'papaya', lat: 24.01196, lng: 89.23844, landmark: 'Botany Dept back garden', sample: true),
  Plant(id: 's15', speciesId: 'neem', lat: 24.01071, lng: 89.24034, landmark: 'Gymnasium side', sample: true),
  Plant(id: 's16', speciesId: 'mango', lat: 24.01388, lng: 89.23974, landmark: 'Sheikh Russell Hall area', sample: true),
];
