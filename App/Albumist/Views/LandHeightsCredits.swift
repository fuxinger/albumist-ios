import SwiftUI

/// Who measured the heights of the land that rises out of the trip film's album (`TravelBookHeights.bin`). Those who gave the data free of
/// charge ask to be named; the words are theirs (github.com/tilezen/joerd, docs/attribution.md).
struct LandHeightsCreditsRow: View {
    var body: some View {
        NavigationLink { LandHeightsCreditsView() } label: {
            Text("Berge im Reisefilm: freie Höhendaten vieler Länder, gesammelt von Tilezen.")
                .font(.footnote).foregroundStyle(.noteText)
        }
        .accessibilityIdentifier("settings.about.heightCredits")
    }
}

private struct LandHeightsCreditsView: View {
    var body: some View {
        List(Self.credits, id: \.self) { credit in
            // As they ask for it, so in English.
            Text(verbatim: credit).font(.footnote).textSelection(.enabled)
        }
        .onPageGround()
        .environment(\.locale, Locale(identifier: "en"))
        .navigationTitle("Höhendaten")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static let credits = [
        "Terrain Tiles, collected by Mapzen and Tilezen, hosted by the AWS Open Data program.",
        "ArcticDEM terrain data DEM(s) were created from DigitalGlobe, Inc., imagery and funded under National Science Foundation awards 1043681, "
            + "1559691, and 1542736.",
        "Australia terrain data © Commonwealth of Australia (Geoscience Australia) 2017.",
        "Austria terrain data © offene Daten Österreichs – Digitales Geländemodell (DGM) Österreich.",
        "Canada terrain data contains information licensed under the Open Government Licence – Canada.",
        "Europe terrain data produced using Copernicus data and information funded by the European Union – EU-DEM layers.",
        "Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration.",
        "Mexico terrain data source: INEGI, Continental relief, 2016.",
        "New Zealand terrain data Copyright 2011 Crown copyright (c) Land Information New Zealand and the New Zealand Government (All rights reserved).",
        "Norway terrain data © Kartverket.",
        "United Kingdom terrain data © Environment Agency copyright and/or database right 2015. All rights reserved.",
        "United States 3DEP (formerly NED) and global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey.",
    ]
}
