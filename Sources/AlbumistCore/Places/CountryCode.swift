import Foundation

/// The three letters a passport has for a country (ISO 3166-1 alpha-3).
public enum CountryCode {
    /// „DEU“ for „DE“; a code the standard does not have stays as it is.
    public static func alpha3(_ alpha2: String) -> String { table[alpha2.uppercased()] ?? alpha2.uppercased() }

    /// The usual short form of a name too long for a stamp or half a line („Emirate“, „USA“); nil where the full name fits. VoiceOver
    /// always reads the full name.
    public static func shortName(_ alpha2: String, _ language: TitleLanguage) -> String? {
        shortNames[alpha2.uppercased()].map { language == .german ? $0.german : $0.english }
    }

    public static let shortNames: [String: (german: String, english: String)] = [
        "AE": ("Emirate", "Emirates"), "AG": ("Antigua", "Antigua"), "BA": ("Bosnien", "Bosnia"), "CD": ("DR Kongo", "DR Congo"),
        "CF": ("Zentralafrika", "Central Africa"), "CG": ("Kongo", "Congo"), "CI": ("Elfenbeinküste", "Ivory Coast"),
        "DO": ("Dominik. Rep.", "Dominican Rep."), "GB": ("Großbritannien", "UK"), "HK": ("Hongkong", "Hong Kong"),
        "KN": ("St. Kitts", "St. Kitts"), "MO": ("Macau", "Macao"), "PM": ("St. Pierre", "St. Pierre"), "PS": ("Palästina", "Palestine"),
        "ST": ("São Tomé", "São Tomé"), "TC": ("Turks & Caicos", "Turks & Caicos"), "TT": ("Trinidad", "Trinidad"),
        "US": ("USA", "USA"), "VA": ("Vatikan", "Vatican"), "VC": ("St. Vincent", "St. Vincent"),
        "VG": ("Jungferninseln", "Virgin Islands"), "VI": ("Jungferninseln", "Virgin Islands")
    ]

    /// Two letters and three, one word each; Kosovo with the letters its own passports have.
    private static let table: [String: String] = Dictionary(uniqueKeysWithValues: codes.split(whereSeparator: \.isWhitespace).map { pair in
        (String(pair.prefix(2)), String(pair.dropFirst(2)))
    })

    private static let codes = """
        ADAND AEARE AFAFG AGATG AIAIA ALALB AMARM AOAGO AQATA ARARG ASASM ATAUT AUAUS AWABW AXALA AZAZE BABIH BBBRB BDBGD
        BEBEL BFBFA BGBGR BHBHR BIBDI BJBEN BLBLM BMBMU BNBRN BOBOL BQBES BRBRA BSBHS BTBTN BVBVT BWBWA BYBLR BZBLZ CACAN
        CCCCK CDCOD CFCAF CGCOG CHCHE CICIV CKCOK CLCHL CMCMR CNCHN COCOL CRCRI CUCUB CVCPV CWCUW CXCXR CYCYP CZCZE DEDEU
        DJDJI DKDNK DMDMA DODOM DZDZA ECECU EEEST EGEGY EHESH ERERI ESESP ETETH FIFIN FJFJI FKFLK FMFSM FOFRO FRFRA GAGAB
        GBGBR GDGRD GEGEO GFGUF GGGGY GHGHA GIGIB GLGRL GMGMB GNGIN GPGLP GQGNQ GRGRC GSSGS GTGTM GUGUM GWGNB GYGUY HKHKG
        HMHMD HNHND HRHRV HTHTI HUHUN IDIDN IEIRL ILISR IMIMN ININD IOIOT IQIRQ IRIRN ISISL ITITA JEJEY JMJAM JOJOR JPJPN
        KEKEN KGKGZ KHKHM KIKIR KMCOM KNKNA KPPRK KRKOR KWKWT KYCYM KZKAZ LALAO LBLBN LCLCA LILIE LKLKA LRLBR LSLSO LTLTU
        LULUX LVLVA LYLBY MAMAR MCMCO MDMDA MEMNE MFMAF MGMDG MHMHL MKMKD MLMLI MMMMR MNMNG MOMAC MPMNP MQMTQ MRMRT MSMSR
        MTMLT MUMUS MVMDV MWMWI MXMEX MYMYS MZMOZ NANAM NCNCL NENER NFNFK NGNGA NINIC NLNLD NONOR NPNPL NRNRU NUNIU NZNZL
        OMOMN PAPAN PEPER PFPYF PGPNG PHPHL PKPAK PLPOL PMSPM PNPCN PRPRI PSPSE PTPRT PWPLW PYPRY QAQAT REREU ROROU RSSRB
        RURUS RWRWA SASAU SBSLB SCSYC SDSDN SESWE SGSGP SHSHN SISVN SJSJM SKSVK SLSLE SMSMR SNSEN SOSOM SRSUR SSSSD STSTP
        SVSLV SXSXM SYSYR SZSWZ TCTCA TDTCD TFATF TGTGO THTHA TJTJK TKTKL TLTLS TMTKM TNTUN TOTON TRTUR TTTTO TVTUV TWTWN
        TZTZA UAUKR UGUGA UMUMI USUSA UYURY UZUZB VAVAT VCVCT VEVEN VGVGB VIVIR VNVNM VUVUT WFWLF WSWSM YEYEM YTMYT ZAZAF
        ZMZMB ZWZWE XKRKS
        """
}
