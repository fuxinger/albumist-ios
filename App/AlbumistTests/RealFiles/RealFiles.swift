import Foundation

/// One real file of A140: a public file with a free licence, listed only by its address and checksum.
///
/// Fuchs 16.12.2026 („Ja zu A140-ECHTE-TESTDATEN/r1“): real photos, panoramas, RAW, HDR, videos and documents for the
/// tests, 0 €. Each file was chosen and checked automatically on the Oracle server (licence per file, SHA-256, no people
/// by the face and person filter, nobody looked at it; list and evidence in the Logs repository, `a140/bestand.json`).
/// No file is in this repository: `RealFilesProofTests` loads each from its source and checks it before any use.
/// Four files that their sources give as made on an iPhone joined on 22.12.2026 (Fuchs' „Ja“; found by ChatGPT, no people
/// in them, evidence in the Research repository, `governance/A140_IPHONE_20261222.md`).
struct RealFile: Sendable {
    enum Kind: String, Sendable { case photo, panorama, hdr, raw, screenshot, document, video }

    let kind: Kind
    let address: String
    let sha256: String
    let bytes: Int
    /// `CC0-1.0`, `PD` or `CC-BY-4.0`; for CC BY the author to name.
    let licence: String
    let credit: String?

    static let commons = "https://upload.wikimedia.org/wikipedia/commons/"
    static let lfs = "https://media.githubusercontent.com/media/aaron-rust/hdr-sample-images/df0d5df406ad0dbe2124d6f2a3700fe73dd3ead7/"
    static let pixls = "https://raw.pixls.us/getfile.php/"
    static let immich = "https://raw.githubusercontent.com/immich-app/test-assets/ee92ed3e9e209a07a8a6ed5e7f78e58f73f04034/"

    init(_ kind: Kind, _ base: String, _ path: String, sha256: String, bytes: Int, licence: String = "CC0-1.0", credit: String? = nil) {
        self.kind = kind
        address = base + path
        self.sha256 = sha256
        self.bytes = bytes
        self.licence = licence
        self.credit = credit
    }

    var url: URL? { URL(string: address) }
    /// The ending the source gives the file: Photos takes the file's type from it on import.
    var ending: String { (url?.pathExtension ?? "").lowercased() }
    /// The host, for the pause between two loads from the same place and for the log (never the file's name).
    var host: String { url?.host ?? "?" }
}

extension RealFile {
    /// 22 of the 26 files of 16.12.2026: all photos (each with time and place in its EXIF), panoramas, RAW files and the
    /// document; four of the five HDR files (the fifth has 173 MB); of the videos only the smallest, because every video of
    /// Wikimedia Commons is WebM, which Photos does not take: the proof shows what it does with one. Then the four of an
    /// iPhone (22.12.2026): HDR as HEIC (a time, no place), a DNG as ProRAW writes it, a panorama (both with time and
    /// place) and a screenshot as PNG (neither).
    static let list: [RealFile] = [
        RealFile(.photo, Self.commons, "3/3e/Lanneuffret_-_Croix.jpeg",
                 sha256: "d9d5df9c0292019c988a06ade2bbcb563213e03666cd9b9b519cfbd530c657e8", bytes: 4_303_240),
        RealFile(.photo, Self.commons, "5/5a/San_Juan_Valley.jpg",
                 sha256: "9f0f4043dc944bdb2a32dd6bc86894516ecbe1339b9d21c4568c2f91b199c9fe", bytes: 8_338_131),
        RealFile(.photo, Self.commons, "4/4f/Chlosyne_lacinia.jpg",
                 sha256: "11c878f294e0a38c44ab800f093f625db87c20ffb909a88c1d261dc0df0ef74e", bytes: 1_360_163),
        RealFile(.photo, Self.commons, "a/a5/Sunrise_on_Vereda_del_Lago_and_Eagle_Austin_Ship_in_Maracaibo_lake.jpg",
                 sha256: "08662e082421e1567a402848638f122e89f70fc7d64bed4c4034a926def4d638", bytes: 7_070_318),
        RealFile(.photo, Self.commons, "3/36/Royal_Air_Force_Panavia_Tornado_GR4_ZA607_EB-X_Corris_Corner_2018_01.jpg",
                 sha256: "15a07a56e8ebc7a0dee668523b837cc53e9fa011d8218c741f92b4c629fae638", bytes: 10_235_028, licence: "CC-BY-4.0", credit: "Julian Herzog"),
        RealFile(.photo, Self.commons, "d/d6/Red_Arrows_Formation_Duxford_Flying_Finale_2024_02.jpg",
                 sha256: "8473c5b3cf9816e8fd702cff5746b116721c2c3bd1c0671009c8c84362d9d0ac", bytes: 4_618_975, licence: "CC-BY-4.0", credit: "Julian Herzog"),
        RealFile(.photo, Self.commons, "7/74/Skyward_Detail_View_of_Church_of_Saints_Constantine_and_Helena%2C_Skopje.jpg",
                 sha256: "549dd9290de2fb3cc03b9f3d4f77ec271c500b0eabbcc82a9b362ea5912c009d", bytes: 21_660_732),
        RealFile(.photo, Self.commons, "b/b6/Edif%C3%ADcio_Caio_Prado_-_2014-09-14.jpg",
                 sha256: "36e6774e7925858838b9f8fae90378e73999d47c4fdc0237cfa01772540cf522", bytes: 11_360_605),
        RealFile(.panorama, Self.commons, "9/93/Rural_landscape_%E2%80%93_Panorama_%28Sergej_Majboroda_via_Poly_Haven%29.jpg",
                 sha256: "d14a62b05dd46b43d86f8e4e4c15eabf147cfda1921ece2106a995411af1630b", bytes: 62_265_846),
        RealFile(.panorama, Self.commons, "f/f4/Entrance_to_Dolmabah%C3%A7e_Palace%2C_Architectural_Panorama.jpg",
                 sha256: "411fd8deacad8d503304bcb0d1fb508b1242fcac13d2453ab2ed01002585e937", bytes: 5_670_708),
        RealFile(.panorama, Self.commons, "8/8b/Snowy_Annapurna_Range_-_panorama.jpg",
                 sha256: "4f1f1b3c5a6e927236d5552af113fb38feea2a25c8b1b9019b2c9ccf3aed4087", bytes: 17_376_719),
        RealFile(.panorama, Self.commons, "6/60/ESO_-_Milky_Way.jpg",
                 sha256: "e0b3297194c948cef4ab4a574193103bfcf2a5342207a4e7a3cf8921233c4b87", bytes: 7_585_150, licence: "CC-BY-4.0", credit: "ESO/S. Brunier"),
        RealFile(.hdr, Self.lfs, "different_file_formats_in_sdr_and_hdr/3A_HEIC_HDR.heic",
                 sha256: "28bd0e388fad6c695550e6201dcee3cf3a453810f19a2fbed434940bd4f7433c", bytes: 2_519_873),
        RealFile(.hdr, Self.lfs, "different_file_formats_in_sdr_and_hdr/2A_AVIF_HDR.avif",
                 sha256: "97d0dd6e29c565db6bfc21a4cdfdfd9af7b5d46c1538d15e11e715f9c4bc3522", bytes: 6_729_702),
        RealFile(.hdr, Self.lfs, "high_resolution_images/01_AVIF_HDR/02_castle.avif",
                 sha256: "6eaa5c775c2df459865590cc9a81c58517f24943c57b36391e0d7d86dcd82fc6", bytes: 45_057_265),
        RealFile(.hdr, Self.lfs, "image_gallery_hdr_sdr_raw_png_avif_jpeg/02_AVIF/HDR_LIGHTROOM_BT.2020_PQ_10BIT_QUALITY-100_LOSSY_GRID/IMAGE_002.avif",
                 sha256: "7493c77321bbbb521b90c314d79924911be3cefbf51106ee9a7dfec6b30c616f", bytes: 16_586_939),
        RealFile(.raw, Self.lfs, "image_gallery_hdr_sdr_raw_png_avif_jpeg/00_RAW/NIKON-Z8_BAYER-MATRIX_14BIT_LOSSLESS/IMAGE_002.NEF",
                 sha256: "db66652de5a21ab18ee7d9f77f79a9f646a0a36255c26c4bd0ee2d379a30d301", bytes: 49_096_959),
        RealFile(.raw, Self.pixls, "782/nice/Sony%20-%20NEX-6%20-%2012bit%2012bit%20compressed%20(3:2).ARW",
                 sha256: "bf4c6d21136aa4fd626212fe72b962b6404e3fca45cdc3b6afbed8e73fee2cf8", bytes: 16_646_144),
        RealFile(.raw, Self.pixls, "745/nice/Fujifilm%20-%20X-E2S%20-%2014bit%2014bit%20uncompressed%20(3:2).RAF",
                 sha256: "330fc84b597e7be6d7477aad5715705efaa99d4663eb05aa47e1250d6f421549", bytes: 33_786_880),
        RealFile(.document, Self.commons, "1/14/US-BEP-Receipt_for_currency_%2823_July_1915%29-original.jpg",
                 sha256: "07a6675218b7a534af03d4e4769582ca0e2d989844593937cb792c1b75216737", bytes: 3_777_769, licence: "PD"),
        RealFile(.video, Self.commons, "8/80/Earth_free_oscillation_torsional_mode_n%3D0_l%3D5_m%3D2_bis.webm",
                 sha256: "3020457059f8b6a7a06a3ddc9d685e7f5446557d40cdc3a15b08d60170796b9b", bytes: 152_794),
        RealFile(.video, Self.commons, "e/e0/Szintillation.Sirius.480.webm",
                 sha256: "5b41285fc06a72cd0220b5facf2cfefadb010436961bf18a44cf507fac131c3d", bytes: 866_144),
        RealFile(.hdr, Self.immich, "formats/heic/IMG_2682.heic",
                 sha256: "2d9d8493696fc0054ecb4517699fec11e04bf507f1f529f6a4f293fcefdeb35e", bytes: 880_703, licence: "PD"),
        RealFile(.raw, Self.pixls, "4264/nice/Apple%20-%20iPhone%2012%20Pro%20-%208bit%20(4:3).DNG",
                 sha256: "e91e77a4533ed7cce551d83330676ea5c47dd5e55fb38adda7819366afdbdfc2", bytes: 29_195_592),
        RealFile(.panorama, Self.commons, "3/37/Apple_Valley_panorama_of_a_dirt_track_across_the_desert.jpg",
                 sha256: "ee84d060fad9cf7e183e266c60b475ec0a9421ce17096c70c9f9a561a479dc5b", bytes: 21_109_759),
        RealFile(.screenshot, Self.commons, "2/28/Como_iOS_Screenshot_06.png",
                 sha256: "53c777c2736a2acd66d5643fdaffa0806b505027775dd5bcd4d4e2f756461885", bytes: 1_899_656),
    ]
}
