import AlbumistCore

extension SimulatedLibrary {
    /// What Vision says of real photos of a motif: the learned album rule (E30-149) goes by all labels of a photo, and a made-up photo with
    /// the one label of the motif is often none for it. Taken from `Fixtures/AlbumRule/referenz.json` of the engine tests (the number is the
    /// photo's there), two decimals; `SimulatedLibraryLabelTests` holds them against the rule.
    static let labelsOfMotifs: [String: [[LabelScore]]] = [
        "nature.sea": [
            // 280
            scores([
                "blue_sky": 0.45, "cloudy": 0.78, "liquid": 0.88, "ocean": 0.88, "outdoor": 0.8, "sky": 0.8, "water": 0.88, "water_body": 0.88,
            ]),
            // 229
            scores([
                "adult": 0.56, "beach": 0.73, "blue_sky": 0.79, "child": 0.11, "cloudy": 0.36, "land": 0.73, "liquid": 0.82, "ocean": 0.82,
                "outdoor": 0.87, "people": 0.56, "shore": 0.21, "sky": 0.8, "water": 0.82, "water_body": 0.82,
            ]),
            // 89
            scores([
                "animal": 0.63, "beach": 0.18, "bird": 0.63, "gull": 0.63, "land": 0.57, "liquid": 0.15, "ocean": 0.15, "outdoor": 0.57,
                "shore": 0.57, "water": 0.15, "water_body": 0.15,
            ]),
        ],
        "nature.mountain": [
            // 80
            scores([
                "blue_sky": 0.96, "cliff": 0.11, "cloudy": 0.92, "grass": 0.91, "hill": 0.88, "land": 0.97, "outdoor": 1.0, "plant": 0.21,
                "rocks": 0.79, "shrub": 0.21, "sky": 0.99, "structure": 0.79,
            ]),
            // 93
            scores([
                "aircraft": 0.87, "blue_sky": 0.59, "cloudy": 0.85, "helicopter": 0.87, "hill": 0.81, "lake": 0.61, "land": 0.81, "liquid": 0.61,
                "machine": 0.87, "ocean": 0.22, "outdoor": 0.93, "sky": 0.87, "vehicle": 0.87, "water": 0.61, "water_body": 0.61,
            ]),
            // 271
            scores([
                "adult": 0.68, "cliff": 0.16, "crowd": 0.5, "fence": 0.55, "grass": 0.12, "hill": 0.56, "land": 0.57, "outdoor": 0.57, "path": 0.11,
                "people": 0.72, "rocks": 0.54, "structure": 0.64,
            ]),
        ],
        "nature.sunset": [
            // 153
            scores([
                "cloudy": 0.89, "hill": 0.12, "land": 0.12, "outdoor": 0.96, "sky": 0.96, "sunset_sunrise": 0.88,
            ]),
            // 281
            scores([
                "blue_sky": 0.25, "cloudy": 0.94, "grass": 0.13, "hill": 0.62, "land": 0.62, "outdoor": 0.98, "sky": 0.98, "sunset_sunrise": 0.88,
            ]),
            // 191
            scores([
                "blue_sky": 0.43, "daytime": 0.14, "hill": 0.74, "land": 0.74, "night_sky": 0.12, "outdoor": 0.76, "sky": 0.43, "sun": 0.14,
                "sunset_sunrise": 0.15,
            ]),
        ],
        "misc.landmark": [
            // 250
            scores([
                "arch": 0.27, "art": 0.85, "material": 0.18, "raw_glass": 0.18, "statue": 0.85, "structure": 0.27,
            ]),
            // 234
            scores([
                "art": 0.81, "conveyance": 0.69, "fence": 0.27, "fountain": 0.21, "night_sky": 0.68, "outdoor": 0.68, "sky": 0.68, "stairs": 0.69,
                "statue": 0.81, "structure": 0.7,
            ]),
            // 131
            scores([
                "adult": 0.16, "art": 0.11, "blue_sky": 0.18, "building": 0.12, "cloudy": 0.78, "crowd": 0.79, "fence": 0.12, "grass": 0.62,
                "lake": 0.19, "land": 0.63, "liquid": 0.19, "outdoor": 0.82, "path": 0.24, "people": 0.79, "sky": 0.78, "statue": 0.11,
                "structure": 0.16, "umbrella": 0.1, "utensil": 0.1, "water": 0.19, "water_body": 0.19,
            ]),
        ],
        "misc.architecture": [
            // 40
            scores([
                "blue_sky": 0.61, "building": 0.93, "cloudy": 0.14, "conveyance": 0.28, "outdoor": 0.94, "portal": 0.28, "sky": 0.61,
                "skyscraper": 0.93, "structure": 0.93, "window": 0.28,
            ]),
            // 16
            scores([
                "billboards": 0.34, "blue_sky": 0.15, "building": 0.84, "cityscape": 0.11, "conveyance": 0.11, "lamppost": 0.12, "light": 0.12,
                "outdoor": 0.84, "portal": 0.11, "sign": 0.34, "sky": 0.15, "skyscraper": 0.84, "structure": 0.84, "window": 0.11,
            ]),
            // 209
            scores([
                "billboards": 0.16, "blue_sky": 0.81, "building": 0.13, "clock_tower": 0.12, "cloudy": 0.85, "fence": 0.12, "lamppost": 0.11,
                "land": 0.29, "light": 0.11, "outdoor": 0.92, "path": 0.17, "road": 0.28, "sidewalk": 0.17, "sign": 0.38, "sky": 0.92,
                "street": 0.28, "street_sign": 0.37, "structure": 0.38, "tower": 0.12,
            ]),
        ],
        "food.dish": [
            // 222
            scores([
                "bowl": 0.63, "dessert": 0.9, "food": 0.9, "jello": 0.9, "tableware": 0.63, "utensil": 0.63,
            ]),
            // 199
            scores([
                "cheese": 0.2, "food": 0.97, "hamburger": 0.95, "lettuce": 0.15, "meat": 0.95, "seed": 0.82, "sesame": 0.82, "tomato": 0.18,
                "vegetable": 0.2,
            ]),
            // 66
            scores([
                "bag": 0.21, "container": 0.21, "food": 0.53, "furniture": 0.11, "hamburger": 0.12, "hotdog": 0.13, "luggage": 0.21, "meat": 0.15,
                "paper_bag": 0.21, "sandwich": 0.22, "structure": 0.11, "table": 0.11, "tomato": 0.53, "vegetable": 0.53,
            ]),
        ],
        "vehicle.boat": [
            // 2
            scores([
                "boat": 0.83, "canoe": 0.21, "dock": 0.17, "foliage": 0.81, "machine": 0.83, "plant": 0.81, "rowboat": 0.83, "structure": 0.55,
                "vehicle": 0.83, "watercraft": 0.83, "wood_processed": 0.55,
            ]),
            // 214
            scores([
                "adult": 0.29, "beach": 0.21, "blue_sky": 0.53, "boat": 0.92, "land": 0.21, "machine": 0.92, "mast": 0.58, "outdoor": 0.53,
                "people": 0.29, "pole": 0.58, "sailboat": 0.92, "sky": 0.53, "structure": 0.58, "vehicle": 0.92, "watercraft": 0.92,
            ]),
            // 140
            scores([
                "boat": 0.48, "branch": 0.19, "conveyance": 0.23, "door": 0.11, "fence": 0.34, "foliage": 0.79, "machine": 0.48, "plant": 0.79,
                "portal": 0.23, "rowboat": 0.37, "speedboat": 0.43, "structure": 0.35, "vehicle": 0.48, "watercraft": 0.48, "window": 0.23,
            ]),
        ],
        "animal.dog": [
            // 187
            scores([
                "animal": 0.98, "canine": 0.98, "doberman": 0.98, "dog": 0.98, "mammal": 0.98,
            ]),
            // 56
            scores([
                "animal": 0.91, "canine": 0.91, "clothing": 0.61, "cord": 0.44, "corgi": 0.91, "dog": 0.91, "fence": 0.25, "footwear": 0.61,
                "leash": 0.44, "mammal": 0.91, "sandal": 0.61, "shoes": 0.61, "structure": 0.25,
            ]),
            // 87
            scores([
                "animal": 0.78, "bichon": 0.38, "canine": 0.78, "cord": 0.36, "dog": 0.78, "foliage": 0.81, "grass": 0.91, "land": 0.91,
                "leash": 0.36, "mammal": 0.78, "outdoor": 0.91, "plant": 0.82, "poodle": 0.77, "shrub": 0.27,
            ]),
        ],
        "animal.cat": [
            // 31
            scores([
                "adult_cat": 0.95, "animal": 0.95, "cat": 0.95, "feline": 0.95, "grass": 0.46, "land": 0.46, "mammal": 0.95, "outdoor": 0.46,
            ]),
            // 249
            scores([
                "adult_cat": 0.88, "animal": 0.88, "cat": 0.88, "feline": 0.88, "kitten": 0.12, "mammal": 0.88, "structure": 0.15,
                "wood_natural": 0.15,
            ]),
            // 239
            scores([
                "adult_cat": 0.72, "animal": 0.72, "cat": 0.72, "feline": 0.72, "foliage": 0.89, "mammal": 0.72, "plant": 0.89,
            ]),
        ],
        "vehicle.car": [
            // 112
            scores([
                "automobile": 0.85, "car": 0.85, "evergreen": 0.18, "land": 0.65, "license_plate": 0.12, "limousine": 0.12, "machine": 0.95,
                "outdoor": 0.65, "parking_lot": 0.65, "plant": 0.18, "rim": 0.81, "suv": 0.11, "tire": 0.77, "van": 0.15, "vehicle": 0.85,
                "wheel": 0.89,
            ]),
            // 96
            scores([
                "automobile": 0.94, "car": 0.94, "cart": 0.96, "conveyance": 0.37, "decorative_plant": 0.12, "land": 0.31, "machine": 0.99,
                "outdoor": 0.31, "parking_lot": 0.3, "path": 0.13, "plant": 0.14, "portal": 0.37, "rim": 0.27, "road": 0.17, "shopping_cart": 0.96,
                "shrub": 0.1, "sidewalk": 0.13, "street": 0.17, "structure": 0.37, "suv": 0.26, "tire": 0.27, "vehicle": 0.99, "wheel": 0.32,
                "window": 0.37,
            ]),
            // 263
            scores([
                "art": 0.12, "automobile": 0.51, "car": 0.14, "illustrations": 0.12, "machine": 0.51, "sportscar": 0.51, "suv": 0.12,
                "vehicle": 0.51,
            ]),
        ],
        "vehicle.bicycle": [
            // 240
            scores([
                "bicycle": 0.94, "land": 0.14, "machine": 0.94, "outdoor": 0.14, "path": 0.14, "sidewalk": 0.14, "tire": 0.33, "vehicle": 0.94,
                "wheel": 0.33,
            ]),
            // 36
            scores([
                "adult": 0.2, "backpack": 0.11, "bicycle": 0.85, "clothing": 0.22, "container": 0.11, "cycling": 0.14, "footwear": 0.21,
                "headgear": 0.14, "helmet": 0.14, "luggage": 0.11, "machine": 0.87, "material": 0.13, "people": 0.37, "recreation": 0.14,
                "shoes": 0.21, "sneaker": 0.21, "sport": 0.14, "textile": 0.13, "tire": 0.57, "vehicle": 0.85, "wheel": 0.57,
            ]),
            // 185
            scores([
                "adult": 0.53, "bicycle": 0.53, "conveyance": 0.43, "decorative_plant": 0.14, "door": 0.4, "machine": 0.53, "people": 0.53,
                "plant": 0.14, "portal": 0.41, "stairs": 0.29, "structure": 0.44, "vehicle": 0.53, "window": 0.2,
            ]),
        ],
    ]

    private static func scores(_ labels: KeyValuePairs<String, Double>) -> [LabelScore] { labels.map { LabelScore($0.key, $0.value) } }
}
