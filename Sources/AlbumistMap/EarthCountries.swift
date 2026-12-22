/// The countries of the globe's mask (`EarthMask.png`), by their number in it from 1 on. Written by
/// `scripts/earth/build_earth_mask.py` with the picture: change neither alone.
public enum EarthCountries {
    /// Land nobody colours: a disputed area, the Antarctic, land without a country's code.
    public static let nobody = 255

    public static let codes: [String] = """
    AD AE AF AG AI AL AM AO AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BW BY BZ CA CC CD CF CG
    CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI
    GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW
    KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF
    NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL
    SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS
    YE YT ZA ZM ZW
    """.split(whereSeparator: \.isWhitespace).map(String.init)

    /// Too small for a pixel of their own in the picture: a dot stands for their colour however near the earth is.
    public static let withoutPixel: Set<String> = ["SX", "TV", "VA"]

    /// The number of each code.
    public static let numbers = Dictionary(uniqueKeysWithValues: codes.enumerated().map { ($0.element, $0.offset + 1) })
}
