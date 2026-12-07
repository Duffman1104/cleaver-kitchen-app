import Foundation

/// L10N-ES: Spanish (neutral Latin American / US) text for the built-in
/// sample menus. Same dishes, same order and the same number of ingredients
/// and steps as `SampleDinner`'s English dishes, matched by dish `key`.
///
/// Seeding still parses the English lines for quantities, units, aisles and
/// timers (the parsers are English), then shows this text, so a Spanish
/// sample plans exactly like the English one. Each Spanish step keeps the
/// English step's Cook Together cues (oven / rest / hands-on verbs that
/// `CookPlanDishBuilder` reads) and its length bucket; `SampleDinnerSpanishTests`
/// checks both. Temperatures stay in °F (US recipes) with °C alongside.
public enum SampleDinnerSpanish {
    public struct Ingredient: Sendable, Equatable {
        /// The full line as shown in Cooking Mode ("2 cdas de aceite de oliva").
        public let line: String
        /// The item name for the recipe and the shopping list ("aceite de oliva").
        public let item: String
        /// Preparation shown after the item ("picados"), if any.
        public let prep: String?

        public init(_ line: String, item: String, prep: String? = nil) {
            self.line = line
            self.item = item
            self.prep = prep
        }
    }

    public struct Dish: Sendable, Equatable {
        public let key: String
        public let title: String
        public let summary: String
        public let tags: [String]
        public let ingredients: [Ingredient]
        public let steps: [String]
    }

    /// The Spanish text for an English sample dish `key`, if there is one.
    public static func dish(forKey key: String) -> Dish? {
        dishes.first { $0.key == key }
    }

    /// Source name saved on Spanish sample recipes.
    public static let sourceName = "Muestra de Cleaver Kitchen"

    /// Spanish menu titles (`SampleDinner.Menu` raw value → title).
    public static let menuTitles: [String: String] = [
        "dinner": "Cena de muestra",
        "thanksgiving": "Cena de Acción de Gracias",
    ]

    public static let dishes: [Dish] = [
        Dish(
            key: "salmon",
            title: "Salmón al ajo y limón en bandeja",
            summary: "Filetes de salmón asados en una sola bandeja con ajo, limón y perejil.",
            tags: ["Pescados y mariscos", "Rápido"],
            ingredients: [
                Ingredient("4 filetes de salmón", item: "filetes de salmón"),
                Ingredient("2 cdas de aceite de oliva", item: "aceite de oliva"),
                Ingredient("3 dientes de ajo, picados", item: "ajo", prep: "picados"),
                Ingredient("1 limón, con la cáscara rallada y cortado en gajos", item: "limón", prep: "con la cáscara rallada y cortado en gajos"),
                Ingredient("1/2 cdta de sal kosher", item: "sal kosher"),
                Ingredient("2 cdas de perejil fresco picado", item: "perejil fresco picado"),
            ],
            steps: [
                "Calienta el horno a 425 °F (220 °C) y forra una bandeja con papel pergamino.",
                "Mezcla el aceite de oliva, el ajo, la ralladura de limón y la sal.",
                "Seca el salmón, colócalo en la bandeja y báñalo con el aceite de ajo por encima.",
                "Hornea 12 minutos, hasta que el salmón se desmenuce fácilmente con un tenedor.",
                "Espolvorea perejil y sirve con gajos de limón.",
            ]
        ),
        Dish(
            key: "potatoes",
            title: "Papas baby asadas con romero",
            summary: "Papas baby con orillas crujientes y romero, horneadas a la misma temperatura que el salmón.",
            tags: ["Vegetariano"],
            ingredients: [
                Ingredient("1.5 lb de papas baby, partidas a la mitad", item: "papas baby", prep: "partidas a la mitad"),
                Ingredient("2 cdas de aceite de oliva", item: "aceite de oliva"),
                Ingredient("1 cda de romero fresco picado", item: "romero fresco picado"),
                Ingredient("3/4 cdta de sal kosher", item: "sal kosher"),
                Ingredient("1/2 cdta de pimienta negra", item: "pimienta negra"),
            ],
            steps: [
                "Calienta el horno a 425 °F (220 °C).",
                "Revuelve las papas con el aceite, el romero, la sal y la pimienta en una bandeja, cortadas hacia abajo.",
                "Hornea 30 minutos, moviéndolas una vez a la mitad, hasta que estén doradas y crujientes en las orillas.",
                "Prueba, agrega una pizca más de sal si hace falta y sirve caliente.",
            ]
        ),
        Dish(
            key: "turkey",
            title: "Pavo asado con mantequilla de hierbas",
            summary: "Un pavo de 12 a 14 lb untado con mantequilla de salvia y tomillo, horneado a 350 °F (175 °C) y reposado antes de trincharlo.",
            tags: ["Acción de Gracias"],
            ingredients: [
                Ingredient("1 pavo entero (de 12 a 14 lb), descongelado, sin cuello ni menudencias", item: "pavo entero", prep: "descongelado, sin cuello ni menudencias"),
                Ingredient("1/2 taza de mantequilla sin sal, suavizada", item: "mantequilla sin sal", prep: "suavizada"),
                Ingredient("2 cdas de salvia fresca picada", item: "salvia fresca picada"),
                Ingredient("1 cda de tomillo fresco picado", item: "tomillo fresco picado"),
                Ingredient("4 dientes de ajo, picados", item: "ajo", prep: "picados"),
                Ingredient("1 cda de sal kosher", item: "sal kosher"),
                Ingredient("1 cdta de pimienta negra", item: "pimienta negra"),
                Ingredient("1 cebolla, en cuartos", item: "cebolla", prep: "en cuartos"),
                Ingredient("1 limón, partido a la mitad", item: "limón", prep: "partido a la mitad"),
                Ingredient("2 tazas de caldo de pollo", item: "caldo de pollo"),
            ],
            steps: [
                "Saca el pavo del refrigerador, retira el cuello y las menudencias, y sécalo muy bien por dentro y por fuera.",
                "Deja reposar el pavo 1 hora a temperatura ambiente para que se hornee de manera uniforme.",
                "Calienta el horno a 350 °F (175 °C) con una rejilla en la posición más baja.",
                "Mezcla la mantequilla con la salvia, el tomillo, el ajo, la sal y la pimienta. Úntala debajo y encima de la piel, y mete la cebolla y el limón en la cavidad.",
                "Coloca el pavo sobre una rejilla en una charola para hornear, vierte el caldo en la charola y hornea 2 horas 45 minutos, hasta que un termómetro en la parte más gruesa del muslo marque 165 °F (74 °C). Báñalo con sus jugos de vez en cuando.",
                "Pasa el pavo a una tabla, cúbrelo holgadamente con papel aluminio y deja reposar 30 minutos antes de trincharlo.",
                "Trincha el pavo y sírvelo con los jugos de la charola.",
            ]
        ),
        Dish(
            key: "stuffing",
            title: "Relleno clásico de salvia",
            summary: "Relleno de pan con cebolla, apio y salvia, horneado en su propio refractario mientras el pavo reposa.",
            tags: ["Acción de Gracias", "Vegetariano"],
            ingredients: [
                Ingredient("1 lb de pan blanco firme, en cubos de 3/4 de pulgada y secado desde la noche anterior", item: "pan blanco firme", prep: "en cubos de 3/4 de pulgada y secado desde la noche anterior"),
                Ingredient("1/2 taza de mantequilla sin sal", item: "mantequilla sin sal"),
                Ingredient("1 cebolla grande, picada", item: "cebolla grande", prep: "picada"),
                Ingredient("3 tallos de apio, picados", item: "apio", prep: "picados"),
                Ingredient("1 cda de salvia fresca picada", item: "salvia fresca picada"),
                Ingredient("2 cdtas de tomillo fresco picado", item: "tomillo fresco picado"),
                Ingredient("1 cdta de sal kosher", item: "sal kosher"),
                Ingredient("1/2 cdta de pimienta negra", item: "pimienta negra"),
                Ingredient("2 huevos grandes", item: "huevos grandes"),
                Ingredient("2 1/2 tazas de caldo de verduras", item: "caldo de verduras"),
                Ingredient("1/4 taza de perejil fresco picado", item: "perejil fresco picado"),
            ],
            steps: [
                "Engrasa con mantequilla un refractario de 9x13 pulgadas. El horno ya está a 350 °F (175 °C) por el pavo.",
                "Derrite la mantequilla en una sartén grande y cocina la cebolla y el apio 8 minutos, hasta que se suavicen.",
                "Agrega salvia, tomillo, sal y pimienta; luego mezcla con los cubos de pan y el perejil en un tazón grande.",
                "Bate los huevos con el caldo, viértelo sobre el pan y mezcla hasta que se humedezca de forma pareja. Extiéndelo en el refractario.",
                "Cubre con papel aluminio y hornea 30 minutos.",
                "Destapa y hornea 15 minutos más, hasta que esté dorado y crujiente por encima.",
            ]
        ),
        Dish(
            key: "mashed",
            title: "Puré de papas cremoso",
            summary: "Papas Yukon Gold machacadas con leche tibia y mantequilla.",
            tags: ["Acción de Gracias", "Vegetariano"],
            ingredients: [
                Ingredient("4 lb de papas Yukon Gold", item: "papas Yukon Gold"),
                Ingredient("1 cda de sal kosher, y más al gusto", item: "sal kosher", prep: "y más al gusto"),
                Ingredient("1 taza de leche entera", item: "leche entera"),
                Ingredient("1/2 taza de mantequilla sin sal", item: "mantequilla sin sal"),
                Ingredient("1/2 cdta de pimienta negra", item: "pimienta negra"),
            ],
            steps: [
                "Pela las papas y córtalas en trozos de 2 pulgadas.",
                "Pon las papas en una olla grande, cúbrelas con una pulgada de agua fría, agrega la sal y lleva a ebullición, unos 10 minutos.",
                "Hierve a fuego suave 15 minutos, hasta que un cuchillo entre con facilidad.",
                "Mientras tanto, calienta la leche y la mantequilla en una ollita hasta que la mantequilla se derrita, unos 3 minutos.",
                "Escurre bien las papas, regrésalas a la olla y machácalas con la leche y la mantequilla tibias. Sazona con sal y pimienta y sirve.",
            ]
        ),
        Dish(
            key: "greenbeans",
            title: "Ejotes al limón con almendras",
            summary: "Ejotes tiernos y crujientes con chalota, ajo, limón y almendras tostadas.",
            tags: ["Acción de Gracias", "Vegetariano", "Rápido"],
            ingredients: [
                Ingredient("2 lb de ejotes", item: "ejotes"),
                Ingredient("3 cdas de mantequilla sin sal", item: "mantequilla sin sal"),
                Ingredient("1 chalota, en rodajas finas", item: "chalota", prep: "en rodajas finas"),
                Ingredient("2 dientes de ajo, picados", item: "ajo", prep: "picados"),
                Ingredient("1 limón, con la cáscara rallada", item: "limón", prep: "con la cáscara rallada"),
                Ingredient("1/2 cdta de sal kosher", item: "sal kosher"),
                Ingredient("1/3 taza de almendras fileteadas, tostadas", item: "almendras fileteadas", prep: "tostadas"),
            ],
            steps: [
                "Pon a hervir una olla grande de agua con sal, unos 10 minutos.",
                "Corta las puntas de los ejotes.",
                "Hierve los ejotes 4 minutos, hasta que estén verde brillante y tiernos pero firmes, y escúrrelos.",
                "Derrite la mantequilla en una sartén grande, agrega la chalota y el ajo, y cocina 2 minutos.",
                "Agrega los ejotes y revuelve de 2 a 3 minutos hasta que estén calientes. Sazona con la ralladura de limón y la sal, y cubre con las almendras.",
            ]
        ),
        Dish(
            key: "pie",
            title: "Pastel de calabaza",
            summary: "Pastel de crema de calabaza con especias, horneado en el mismo horno a 350 °F (175 °C) y enfriado para que se corte limpio.",
            tags: ["Acción de Gracias"],
            ingredients: [
                Ingredient("1 base para pastel de 9 pulgadas, sin hornear", item: "base para pastel", prep: "sin hornear"),
                Ingredient("1 lata (15 oz) de puré de calabaza", item: "puré de calabaza"),
                Ingredient("3/4 taza de azúcar morena compacta", item: "azúcar morena"),
                Ingredient("2 huevos grandes", item: "huevos grandes"),
                Ingredient("1 lata (12 oz) de leche evaporada", item: "leche evaporada"),
                Ingredient("1 1/2 cdtas de canela molida", item: "canela molida"),
                Ingredient("1/2 cdta de jengibre molido", item: "jengibre molido"),
                Ingredient("1/4 cdta de nuez moscada molida", item: "nuez moscada molida"),
                Ingredient("1/8 cdta de clavo molido", item: "clavo molido"),
                Ingredient("1/2 cdta de sal kosher", item: "sal kosher"),
                Ingredient("Crema batida, para servir", item: "crema batida", prep: "para servir"),
            ],
            steps: [
                "Calienta el horno a 350 °F (175 °C) y acomoda la base en un molde para pastel de 9 pulgadas.",
                "Bate la calabaza, el azúcar morena, los huevos, la leche evaporada, las especias y la sal hasta que quede terso.",
                "Vierte el relleno en la base y hornea 60 minutos, hasta que las orillas estén firmes y el centro apenas tiemble.",
                "Deja enfriar el pastel sobre una rejilla 2 horas para que el relleno cuaje.",
                "Rebana y sirve con crema batida.",
            ]
        ),
    ]
}
