/// The 91 invented lives of the reference „Zuhause und Urlaube“ (research repository, `kampagnen/linux/zuhause/faelle.json` @4e55042,
/// reasons and rules in `SOLL.md` there), written down by a fresh agent before the rule was built (A249, 29.12.2026). Never changed to
/// what the app finds.
///
/// Per life its name, the homes that are right without an answer („keins“: none), the answer to „Dein Zuhause?“ with its day, and the
/// stays: town, first and last day, every how many days, photos on each. Then what they are without the answer and with it: `t` on a
/// trip, `h` at home, `?` either is fine. A later stay replaces the days of an earlier one.
extension HomeLife {
    static let cases = """
    // Holidays without a home in the photos
    N01 keins muc 150501: rom 250708-250717/1x10 tt;
    N02 keins ham 160201: bcn 240803-240816/1x8 tt, bcn 250802-250815/1x8 tt;
    N03 keins ber 180901: par 230518-230520/1x14 tt, ath 240901-240910/1x6 tt, tyo 251004-251024/1x12 tt;
    N04 keins koe 120101: vie 200710-200716/1x5 tt, rom 210709-210718/1x8 tt, lis 220618-220701/1x6 tt, cph 230805-230809/1x10 tt,
        nyc 240504-240515/1x14 tt, cpt 251108-251123/1x9 tt;
    N05 keins muc 140401: lis 200502-200508/1x6 tt, ath 200912-200921/1x8 tt, par 210410-210413/1x12 tt, lis 210814-210827/1x5 tt,
        ist 220305-220310/1x9 tt, cph 220723-220730/1x4 tt, ath 230603-230616/1x7 tt, sto 231227-240101/1x6 tt, sev 240420-240428/1x8 tt,
        nyc 241005-241016/1x14 tt, lis 250517-250526/1x6 tt, bkk 251115-251205/1x10 tt;
    N06 keins ham 100801: vie 230210-230217/1x7 tt, vie 240209-240216/1x7 tt, vie 250214-250221/1x7 tt;
    N07 keins koe 090301: rom 180802-180815/1x6 tt, rom 190802-190815/1x6 tt, rom 200802-200815/1x6 tt, rom 210802-210815/1x6 tt,
        rom 220802-220815/1x6 tt, rom 230802-230815/1x6 tt, rom 240802-240815/1x6 tt, rom 250802-250815/1x6 tt;
    N08 keins ber 171001: bcn 250503-250509/1x10 tt, bcn 250531-250606/1x10 tt;
    N09 keins muc 191101: lis 250412-250420/1x5 tt, lis 250820-250831/1x5 tt;
    N10 keins ham 150101: ven 240601-240604/1x12 tt, flr 240605-240608/1x14 tt, rom 240609-240613/1x14 tt, nap 240614-240616/1x10 tt,
        ams 250418-250421/1x8 tt;
    N11 keins koe 200201: tyo 240320-240409/2x3 tt, bud 241002-241007/2x2 tt, mad 250606-250610/1x3 tt;
    // A home with few photo days
    R01 muc/keins muc 160601: ath 230610-230619/1x8 tt, cph 240706-240712/1x8 tt, muc 250215-250215/1x3 ?h, lis 250809-250822/1x8 tt;
    R02 ber/keins ber 151001: vie 220806-220812/1x6 tt, ber 230121-230121/1x4 ?h, rom 230902-230913/1x9 tt, ber 240309-240309/1x4 ?h,
        sto 240629-240707/1x5 tt, cpt 251011-251028/1x12 tt;
    R03 muc/keins muc 180101: muc 230312-230312/1x2 ?h, rom 230802-230815/1x10 tt, muc 240312-240312/1x2 ?h, rom 240802-240815/1x10 tt,
        rom 250802-250815/1x10 tt;
    R04 ham/keins ham 130701: ham 220205-220205/1x7 ?h, bcn 220716-220725/1x12 tt, ham 230204-230204/1x7 ?h, bcn 230715-230724/1x12 tt,
        ham 240203-240203/1x7 ?h, bcn 240713-240722/1x12 tt, bcn 250712-250721/1x12 tt;
    R05 koe koe 110501: koe 230114-241110/160x3 hh, lis 230408-230416/1x7 tt, cph 230812-230818/1x7 tt, ist 240302-240309/1x10 tt,
        nyc 240810-240823/1x12 tt;
    R06 muc/keins muc 200901: par 230527-230531/1x10 tt, muc 240115-240119/1x4 ?h, ath 240622-240701/1x7 tt, sev 250412-250419/1x9 tt;
    R07 ber ber 140201: ber 220109-241220/115x2 hh, rom 220604-220613/1x8 tt, rom 230610-230619/1x8 tt, lon 231014-231017/1x14 tt,
        ath 240518-240529/1x6 tt, kyo 241019-241102/1x11 tt;
    R08 muc/keins muc 080101: lis 210703-210714/1x8 tt, muc 211224-211226/1x4 ?h, cph 220709-220720/1x8 tt, muc 221224-221226/1x4 ?h,
        ist 230708-230719/1x8 tt, muc 231224-231226/1x4 ?h, bcn 240706-240717/1x8 tt, muc 241224-241226/1x4 ?h;
    R09 muc/keins muc 170401: muc 241116-241116/1x2 ?h, par 250307-250309/1x9 tt, muc 250319-250319/1x2 ?h, par 250328-250330/1x9 tt;
    R10 ham ham 160101: ham 220105-250110/30x3 hh, rom 220416-220423/1x12 tt, rom 220910-220917/1x12 tt, rom 230415-230422/1x12 tt,
        rom 230909-230916/1x12 tt, rom 240413-240420/1x12 tt, rom 240914-240921/1x12 tt;
    R11 koe koe 101001: koe 210201-250115/60x2 hh, ath 210705-210725/1x12 tt, ath 220705-220725/1x12 tt, ath 230705-230725/1x12 tt,
        ath 240705-240725/1x12 tt;
    R12 muc muc 050101: muc 200201-250215/90x4 hh, lis 200808-200817/1x6 tt, sto 210710-210718/1x6 tt, rom 220514-220520/1x10 tt,
        bkk 231111-231128/1x8 tt, nyc 240907-240917/1x13 tt;
    // The first weeks of a library
    K01 ber/keins ber 190501: ber 261102-261106/1x3 ?h;
    K02 ber/keins ber 190501: ber 261020-261029/1x4 ?h;
    K03 ber/keins ber 190501: ber 261012-261031/2x3 ?h;
    K04 ber/keins ber 190501: ber 260915-261024/2x2 ?h;
    K05 ham ham 210115: ham 260820-261117/2x3 hh;
    K06 muc/keins muc 180801: muc 261001-261017/1x3 ?h, ham 261009-261011/1x8 tt;
    K07 koe koe 220301: koe 260901-261010/1x2 hh, par 260911-260913/1x9 tt, cph 260925-260928/1x7 tt;
    K08 keins ber 190501: lis 260905-260914/1x4 tt;
    K09 ham/keins ham 200601: ath 260912-260921/1x9 tt, ham 260923-261002/1x2 ?h;
    // Moves and visits to the old town
    M01 ham ham 230701: muc 220101-230630/3x2 hh, ham 230701-250331/3x2 hh, muc 231224-231226/1x6 tt, rom 240511-240519/1x10 tt,
        muc 241224-241226/1x6 tt;
    M02 nyc nyc 230901: ber 210901-230831/3x3 hh, nyc 230901-251031/7x2 hh, ber 231220-231229/1x7 tt, cpt 240803-240814/1x8 tt,
        ber 241220-241229/1x7 tt;
    M03 vie vie 230701: koe 210701-230630/1x2 hh, vie 230701-250930/14x2 hh, koe 231211-240107/1x4 tt, ist 240601-240608/1x9 tt,
        koe 241209-250105/1x4 tt;
    M04 ham ham 230601: muc 210601-230531/5x2 hh, ham 230601-260331/60x3 hh, muc 231223-231227/1x6 tt, muc 241223-241227/1x6 tt,
        ath 250607-250620/1x8 tt, muc 251223-251227/1x6 tt;
    M05 koe koe 230301: ber 210301-230228/7x3 hh, koe 230301-260228/90x2 hh, ber 231222-231226/1x5 tt, lis 240504-240513/1x9 tt,
        ber 241222-241226/1x5 tt, ber 251222-251226/1x5 tt;
    M06 koe/ber koe 230701: ber 210301-230630/7x3 hh, koe 230701-240110/90x2 ?h, ber 231222-231226/1x5 ?t;
    M07 vie/muc vie 250701: muc 230101-250630/3x2 hh, vie 250701-251222/4x2 ?h, muc 251223-251226/1x6 ?t;
    M08 ham ham 240701: muc 220101-240630/3x2 hh, ham 240701-251223/4x3 hh, muc 241223-241227/1x6 tt, muc 251224-251227/1x6 tt;
    M09 ber/koe ber 261101: koe 240201-261031/3x2 hh, bcn 250802-250813/1x8 tt, ber 261101-261128/3x2 ?h;
    M10 ham ham 230101: muc 200501-220430/5x2 hh, ber 220501-221231/5x2 hh, ham 230101-250630/5x2 hh, muc 220806-220809/1x6 tt,
        ber 230518-230521/1x7 tt, muc 231223-231228/1x5 tt, sev 240907-240916/1x9 tt;
    M11 ham ham 231101: ber 180101-190930/7x3 hh, koe 191001-211231/7x3 hh, vie 220101-231031/7x3 hh, ham 231101-251215/30x3 hh,
        lis 190504-190512/1x8 tt, ber 201223-201229/1x5 tt, ist 210911-210920/1x8 tt, koe 220603-220606/1x6 tt, ber 221223-221229/1x5 tt,
        sto 230805-230812/1x7 tt, vie 240509-240513/1x8 tt, ber 241222-241229/1x5 tt;
    M12 muc muc 140901: muc 210401-250430/3x2 hh, bcn 230301-230831/2x3 tt;
    M13 koe koe 130101: koe 200901-250331/4x2 hh, rom 220901-230831/3x3 ??;
    M14 ham ham 230101: ham 180101-191231/5x2 hh, lon 200101-221231/5x2 hh, ham 230101-250630/5x2 hh, ham 201222-201227/1x5 tt,
        rom 210605-210613/1x8 tt, ham 211222-211227/1x5 tt, lon 240427-240501/1x9 tt;
    M15 muc muc 230101: ber 210101-221231/3x3 hh, muc 230101-230630/3x3 hh, muc 230705-240630/21x2 hh, muc 240712-251220/75x2 hh,
        prg 240119-240121/1x8 tt, lis 240216-240219/1x8 tt, lon 240315-240317/1x8 tt, cph 240419-240422/1x8 tt, ath 240517-240521/1x8 tt,
        sto 240614-240617/1x8 tt, ams 240719-240721/1x8 tt, bcn 240816-240822/1x8 tt, waw 240920-240922/1x8 tt, ist 241018-241022/1x8 tt,
        bud 241115-241117/1x8 tt, ber 241220-241224/1x8 tt, sev 250214-250218/1x8 tt, par 250411-250414/1x8 tt, rom 250613-250618/1x8 tt,
        cph 250905-250908/1x8 tt, vie 251017-251020/1x8 tt;
    M16 koe koe 231001: vie 211001-230930/4x2 hh, koe 231001-231105/4x2 hh, koe 240410-250420/4x2 hh, lis 240817-240828/1x7 tt,
        ist 250426-250501/1x12 tt;
    M17 agb agb 230501: muc 210501-230430/3x2 hh, agb 230501-250430/3x2 hh, muc 230923-230923/1x8 tt, nap 240504-240511/1x9 tt,
        muc 241207-241207/1x8 tt;
    // Visits to the town of a later move
    V01 ham ham 240701: muc 220801-240630/1x2 hh, ham 240701-251130/1x2 hh, ham 240613-240617/1x8 tt;
    V02 ber ber 240701: koe 220801-240630/3x2 hh, ber 240701-251130/3x2 hh, ber 240607-240609/1x7 tt;
    V03 vie vie 240701: muc 220801-240630/7x2 hh, vie 240701-251130/7x2 hh, vie 240516-240519/1x9 tt;
    V04 ham ham 240701: koe 220801-240630/14x2 hh, ham 240701-251130/14x2 hh, ham 240401-240405/1x6 tt;
    V05 koe koe 240701: ber 220801-240630/7x2 hh, koe 240701-251130/7x2 hh, koe 240525-240526/1x4 tt;
    V06 bcn bcn 240701: ham 220801-240630/3x2 hh, bcn 240701-251130/3x2 hh, bcn 230701-230710/1x10 tt, ham 241222-241228/1x5 tt;
    V07 ber ber 240701: muc 220801-240630/14x2 hh, ber 240701-251130/14x2 hh, ber 240420-240421/1x5 tt, ber 240511-240512/1x5 tt;
    V08 ham ham 240701: ber 220801-240630/1x2 hh, ham 240701-251130/1x2 hh, ham 240309-240310/1x6 tt, ham 240406-240407/1x6 tt,
        ham 240504-240505/1x6 tt, ham 240608-240609/1x6 tt;
    V09 vie vie 240701: koe 220801-240630/14x2 hh, vie 240701-251130/14x2 hh, vie 240612-240615/1x9 ?t;
    V10 lis lis 240701: muc 220801-240630/7x2 hh, lis 240701-251130/7x2 hh, lis 220903-220916/1x8 tt, lis 230902-230915/1x8 tt,
        muc 241221-241230/1x5 tt;
    V11 bts bts 240701: vie 220801-240630/3x2 hh, bts 240701-251130/3x2 hh, bts 240426-240428/1x7 tt, ath 250607-250615/1x8 tt;
    // A second flat, commutes, weekends elsewhere
    Z01 muc muc 120101: muc 220101-241231/7x2 hh, ber 220414-220418/1x5 tt, ber 220804-220808/1x5 tt, ber 221223-221227/1x5 tt,
        ber 230414-230418/1x5 tt, ber 230804-230808/1x5 tt, ber 231223-231227/1x5 tt, ber 240414-240418/1x5 tt, ber 240804-240808/1x5 tt,
        ber 241223-241227/1x5 tt;
    Z02 koe koe 150101: koe 230101-250131/3x2 hh, ams 230216-230220/1x8 tt, ams 230518-230522/1x8 tt, ams 230824-230828/1x8 tt,
        ams 231026-231030/1x8 tt, ams 240216-240220/1x8 tt, ams 240518-240522/1x8 tt, ams 240824-240828/1x8 tt, ams 241026-241030/1x8 tt;
    Z03 ham ham 170701: ham 230201-250131/7x3 hh, muc 230217-230220/1x6 tt, muc 230407-230410/1x6 tt, muc 230518-230521/1x6 tt,
        muc 230630-230703/1x6 tt, muc 230818-230821/1x6 tt, muc 231003-231006/1x6 tt, muc 231110-231113/1x6 tt, muc 231223-231226/1x6 tt,
        muc 240217-240220/1x6 tt, muc 240407-240410/1x6 tt, muc 240518-240521/1x6 tt, muc 240630-240703/1x6 tt, muc 240818-240821/1x6 tt,
        muc 241003-241006/1x6 tt, muc 241110-241113/1x6 tt, muc 241223-241226/1x6 tt;
    Z04 vie vie 160301: vie 240101-250630/3x2 hh, prg 240118-240121/1x7 tt, prg 240215-240218/1x7 tt, prg 240314-240317/1x7 tt,
        prg 240418-240421/1x7 tt, prg 240516-240519/1x7 tt, prg 240613-240616/1x7 tt, prg 240718-240721/1x7 tt, prg 240815-240818/1x7 tt,
        prg 240912-240915/1x7 tt, prg 241017-241020/1x7 tt, prg 241114-241117/1x7 tt, prg 241212-241215/1x7 tt, prg 250116-250119/1x7 tt,
        prg 250213-250216/1x7 tt, prg 250313-250316/1x7 tt, prg 250417-250420/1x7 tt, prg 250515-250518/1x7 tt, prg 250612-250615/1x7 tt;
    Z05 muc muc 130601: muc 230901-250831/14x3 hh, koe 230920-230924/1x6 tt, koe 231018-231022/1x6 tt, koe 231115-231119/1x6 tt,
        koe 231220-231224/1x6 tt, koe 240117-240121/1x6 tt, koe 240214-240218/1x6 tt, koe 240320-240324/1x6 tt, koe 240417-240421/1x6 tt,
        koe 240515-240519/1x6 tt, koe 240619-240623/1x6 tt, koe 240717-240721/1x6 tt, koe 240814-240818/1x6 tt, koe 240918-240922/1x6 tt,
        koe 241016-241020/1x6 tt, koe 241120-241124/1x6 tt, koe 241218-241222/1x6 tt, koe 250115-250119/1x6 tt, koe 250219-250223/1x6 tt,
        koe 250319-250323/1x6 tt, koe 250416-250420/1x6 tt, koe 250514-250518/1x6 tt, koe 250618-250622/1x6 tt, koe 250716-250720/1x6 tt,
        koe 250813-250817/1x6 tt;
    Z06 muc muc 191001: muc 240601-250831/2x3 hh, vie 250104-250105/1x4 ??, vie 250111-250112/1x4 ??, vie 250118-250119/1x4 ??,
        vie 250125-250126/1x4 ??, vie 250201-250202/1x4 ??, vie 250208-250209/1x4 ??, vie 250215-250216/1x4 ??, vie 250222-250223/1x4 ??,
        vie 250301-250302/1x4 ??, vie 250308-250309/1x4 ??, vie 250315-250316/1x4 ??, vie 250322-250323/1x4 ??, vie 250329-250330/1x4 ??,
        vie 250405-250406/1x4 ??, vie 250412-250413/1x4 ??, vie 250419-250420/1x4 ??, vie 250426-250427/1x4 ??, vie 250503-250504/1x4 ??,
        vie 250510-250511/1x4 ??, vie 250517-250518/1x4 ??, vie 250524-250525/1x4 ??, vie 250531-250601/1x4 ??, vie 250607-250608/1x4 ??,
        vie 250614-250615/1x4 ??, vie 250621-250622/1x4 ??, vie 250628-250629/1x4 ??, vie 250705-250706/1x4 ??, vie 250712-250713/1x4 ??,
        vie 250719-250720/1x4 ??, vie 250726-250727/1x4 ??;
    Z07 ber ber 030101: ber 210501-240930/5x2 hh, mlg 211201-220228/2x3 tt, mlg 221201-230228/2x3 tt, mlg 231201-240228/2x3 tt;
    Z08 ham ham 180201: ham 230301-250228/3x2 hh, cph 230421-230423/1x6 tt, cph 230623-230625/1x6 tt, cph 230915-230917/1x6 tt,
        cph 231117-231119/1x6 tt, cph 240421-240423/1x6 tt, cph 240623-240625/1x6 tt, cph 240915-240917/1x6 tt, cph 241117-241119/1x6 tt;
    // Semesters, years away, years lived abroad
    L01 muc muc 150101: muc 230101-250331/5x2 hh, lis 240506-240604/1x4 tt;
    L02 ham/bkk ham 160101: ham 230401-250831/3x3 hh, bkk 250903-251031/1x5 ?t;
    L03 koe koe 100101: koe 221001-250731/5x2 hh, mad 230910-231219/2x3 tt, mad 240107-240220/2x3 tt;
    L04 ber ber 140101: ber 210201-250131/4x2 hh, syd 220801-230630/2x3 tt;
    L05 muc muc 230501: muc 200301-220228/4x2 hh, nyc 220301-230430/4x2 hh, muc 230501-250531/4x2 hh;
    L06 vie vie 110101: vie 220115-250331/6x2 hh, bcn 220515-220915/2x2 tt, bcn 230515-230915/2x2 tt, bcn 240515-240915/2x2 tt;
    L07 ham/rom ham 140101: ham 220601-250228/3x2 hh, rom 250301-250831/2x3 ?t, ham 250902-250922/3x2 ?h;
    // Photos around midnight and in other time zones
    U01 koe koe 140101: koe 230101-251215/5x2 hh, ath 250614-250623/1x8 tt, koe 360505-360505/1x1 hh;
    U02 ber ber 230401: muc 210101-230331/4x2 hh, ber 230401-251130/4x2 hh, muc 241223-241227/1x6 tt, muc 360101-360101/1x1 ??;
    U03 ham ham 160101: ham 230201-250930/7x2 hh, lis 240803-240816/1x7 tt, lis 700101-700101/1x1 ??;
    U04 vie vie 090101: vie 220301-250831/30x2 hh, rom 230603-230612/1x9 tt, rom 240601-240610/1x9 tt, rom 250531-250609/1x9 tt,
        rom 360701-360701/1x1 ??;
    U05 ber ber 150101: ber 230101-250430/4x2 hh, cph 240720-240727/1x8 tt, ber 251004-251004/1x7 hh;
    U06 muc muc 150101: muc 230101-250430/4x2 hh, par 251004-251004/1x8 tt;
    U07 ham ham 230601: koe 210601-230531/3x2 hh, ham 230601-250331/3x2 hh, koe 250906-250906/1x9 tt;
    // Few and many photos a day
    G01 ham ham 220101: muc 190101-211231/3x3 hh, ham 220101-251215/3x4 hh, muc 221223-221227/1x8 tt, rom 230513-230521/1x8 tt,
        muc 231223-231227/1x8 tt, tyo 240907-240920/1x8 tt, muc 241223-241227/1x8 tt;
    G02 ham ham 220101: muc 190101-211231/2x7 hh, ham 220101-251215/2x8 hh, muc 221223-221227/1x14 tt, rom 230513-230521/1x14 tt,
        muc 231223-231227/1x14 tt, tyo 240907-240920/1x14 tt, muc 241223-241227/1x14 tt;
    G03 ham ham 080101: ham 140105-251210/30x8 hh, rom 140420-140510/1x11 tt, rom 140905-140925/1x11 tt, rom 150420-150510/1x11 tt,
        rom 150905-150925/1x11 tt, rom 160420-160510/1x11 tt, rom 160905-160925/1x11 tt, rom 170420-170510/1x11 tt, rom 170905-170925/1x11 tt,
        rom 180420-180510/1x11 tt, rom 180905-180925/1x11 tt, rom 190420-190510/1x11 tt, rom 190905-190925/1x11 tt, rom 200420-200510/1x11 tt,
        rom 200905-200925/1x11 tt, rom 210420-210510/1x11 tt, rom 210905-210925/1x11 tt, rom 220420-220510/1x11 tt, rom 220905-220925/1x11 tt,
        rom 230420-230510/1x11 tt, rom 230905-230925/1x11 tt, rom 240420-240510/1x11 tt, rom 240905-240925/1x11 tt, rom 250420-250510/1x11 tt,
        rom 250905-250925/1x11 tt, ath 140701-140720/1x14 tt, ath 150701-150720/1x14 tt, ath 160701-160720/1x14 tt, ath 170701-170720/1x14 tt,
        ath 180701-180720/1x14 tt, ath 190701-190720/1x14 tt, ath 200701-200720/1x14 tt, ath 210701-210720/1x14 tt, ath 220701-220720/1x14 tt,
        ath 230701-230720/1x14 tt, ath 240701-240720/1x14 tt, ath 250701-250720/1x14 tt;
    // Life on the road
    T01 keins none: ams 250501-250505/1x6 tt, par 250506-250510/1x6 tt, bcn 250511-250515/1x6 tt, mad 250516-250520/1x6 tt, sev 250521-250525/1x6 tt,
        lis 250526-250530/1x6 tt, rom 250531-250604/1x6 tt, ven 250605-250609/1x6 tt, vie 250610-250614/1x6 tt, prg 250615-250619/1x6 tt;
    T02 keins none: lis 250201-250221/2x4 tt, bcn 250222-250314/2x4 tt, rom 250315-250404/2x4 tt, ath 250405-250425/2x4 tt, ist 250426-250516/2x4 tt,
        bud 250517-250606/2x4 tt, waw 250607-250627/2x4 tt, cph 250628-250718/2x4 tt;
    T03 bud/keins none: ber 240601-240830/3x3 ?t, bcn 240831-241129/3x3 ?t, lis 241130-250228/3x3 ?t, ath 250301-250530/3x3 ?t,
        bud 250531-250829/3x3 ?t;
    T04 muc/keins none: muc 211001-240930/4x2 hh, vie 241004-241027/2x4 tt, bud 241028-241120/2x4 tt, ist 241121-241214/2x4 tt,
        ath 241215-250107/2x4 tt, rom 250108-250131/2x4 tt, nap 250201-250224/2x4 tt, bcn 250225-250320/2x4 tt, sev 250321-250413/2x4 tt,
        lis 250414-250507/2x4 tt, par 250508-250531/2x4 tt;
    T05 keins none: prg 240901-240914/1x5 tt, vie 240915-240928/1x5 tt, ven 240929-241012/1x5 tt, flr 241013-241026/1x5 tt, rom 241027-241109/1x5 tt,
        nap 241110-241123/1x5 tt, lis 241126-241223/1x3 tt, sev 241227-250115/2x4 tt, mad 250116-250204/2x4 tt, bcn 250205-250224/2x4 tt,
        par 250225-250316/2x4 tt, ams 250317-250405/2x4 tt, cph 250406-250425/2x4 tt, sto 250426-250515/2x4 tt;
    T06 lis/keins none: par 250110-250124/1x6 tt, bcn 250125-250208/1x6 tt, mad 250209-250223/1x6 tt, sev 250224-250310/1x6 tt,
        lis 250312-250808/3x2 ??, ath 250812-250905/1x5 tt, ist 250906-250930/1x5 tt;
    """

    /// The towns: name, latitude, longitude, time zone.
    static let towns = """
    muc 48.137 11.575 Europe/Berlin, ham 53.551 9.994 Europe/Berlin, ber 52.52 13.405 Europe/Berlin, koe 50.938 6.96 Europe/Berlin,
    agb 48.371 10.898 Europe/Berlin, vie 48.208 16.373 Europe/Vienna, bts 48.149 17.107 Europe/Bratislava, rom 41.903 12.496 Europe/Rome,
    flr 43.769 11.256 Europe/Rome, ven 45.438 12.327 Europe/Rome, nap 40.852 14.268 Europe/Rome, par 48.857 2.352 Europe/Paris,
    lon 51.507 -0.128 Europe/London, ams 52.373 4.892 Europe/Amsterdam, bcn 41.387 2.168 Europe/Madrid, mad 40.417 -3.703 Europe/Madrid,
    sev 37.389 -5.984 Europe/Madrid, mlg 36.721 -4.421 Europe/Madrid, lis 38.722 -9.139 Europe/Lisbon, ath 37.984 23.728 Europe/Athens,
    ist 41.009 28.978 Europe/Istanbul, prg 50.076 14.437 Europe/Prague, bud 47.498 19.04 Europe/Budapest, waw 52.23 21.012 Europe/Warsaw,
    cph 55.676 12.568 Europe/Copenhagen, sto 59.329 18.069 Europe/Stockholm, nyc 40.713 -74.006 America/New_York, tyo 35.69 139.692 Asia/Tokyo,
    kyo 35.012 135.768 Asia/Tokyo, bkk 13.756 100.502 Asia/Bangkok, syd -33.869 151.209 Australia/Sydney, cpt -33.925 18.424 Africa/Johannesburg
    """
}
