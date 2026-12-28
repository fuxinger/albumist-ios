import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// BEFUNDE Z596: a photo of a card with one digit read wrong, of an ID without a readable heading or of the label on the holiday flat's
/// router could be a cover or fill the screen in the film. Since E30-149 the text alone decides where the rule does not see a paper.
@Suite("Cards, IDs and keys are hidden when in doubt (Z596)")
struct TextMinimizerDoubtTests {
    /// What nobody stores: the text is gone, and with it the picture from the covers.
    static let keys = [
        // The label on a router, a note in a holiday flat.
        "WLAN-Netzwerkschlüssel (WPA2) 1234 5678 9012 3456 7890", "Netzwerkschlüssel: 12345", "WLAN-Schlüssel\n8371 9920", "WPA2: sonne2024",
        "WPA/WPA2-PSK: abcd efgh", "WPA2 Key: 99887766", "SSID: FRITZ!Box 7590 XY\nKey: 8371992088", "Network key 1234abcd", "Network security key: x7k2",
        "Wi-Fi key 5521", "Pw: Sonne2024", "PWD: casa1234", "Clave WiFi casa1234", "Clé Wi-Fi : maison75", "Code Wifi : maison75", "Chiave di rete 1234",
        // A password in the language of the host, with and without its accents.
        "Contraseña: sol2024", "CONTRASENA sol2024", "Mot de passe: soleil", "Mdp: soleil", "Parola d'ordine: sole", "Senha: praia22", "Palavra-passe praia22",
        "Wachtwoord: strand12", "Lösenord: sommar", "Losenord sommar", "Adgangskode sommer", "Passord: fjord22", "Lozinka: more2024", "Heslo: praha1",
        "Hasło: morze", "Şifre: deniz34", "Пароль: море", "Κωδικός: 1234",
        // Doors, safes, key boxes; the back of a card.
        "Türcode 4711#", "Tür-Code: 4711", "Safe Code 4711", "Safe-PIN 4711", "Schlüsselbox Code 471 108", "Key box code: 4711", "Door code is #4711",
        "Zugangscode lautet 471108", "Gate code 4711*", "Access code 99887", "Kartenprüfnummer 123", "Security code: 123",
    ]

    @Test(arguments: keys)
    func keysAreNotStored(_ text: String) {
        #expect(TextMinimizer.storable(text) == "", "\(text)")
        #expect(TextMinimizer.storable("Willkommen\n" + text.uppercased() + "\nSchöne Ferien") == "", "\(text)")
    }

    /// What may be one: the text stays searchable, the picture is no cover.
    static let doubtful = [
        // One digit of a card read wrong, as a letter or as another digit; half of a card.
        "4012 8888 8B88 1881", "4O12 8888 8888 1881", "4012 8888 8888 1882", "4012-8888-8888-1882", "4012888888881882", "4012\n8888\n8B88\n1881",
        "3782 822463 10006", "5555 5555 5555", "4012 8888", "VORNAME NACHNAME 4012 8888 12/28",
        // An ID whose heading the light swallowed, an ID with a digit in its heading, foreign ones.
        "MUSTERMANN\nERIKA\n12.08.1983 DEUTSCH\nBERLIN\n31.10.2029\n938568", "PERS0NALAUSWEIS", "BUNDESREPUBLIK PER5ONALAUSWE1S", "1DENTITY CARD",
        "K0NT0NUMMER 12", "ROSSI MARIO 01/02/1970 ROMA 03/04/2031",
        "Permis de conduire", "Patente di guida", "Carta d'identità", "Documento Nacional de Identidad", "Driver License", "Dienstausweis",
        // A driving licence without its title, a health card.
        "1. MUSTERMANN 2. ERIKA 3. 12.08.83 BERLIN 4a. 10.02.2015 4b. 09.02.2030", "Gesundheitskarte\nAOK\nX110411675", "AOK X110411675",
        "Carte Vitale", "Tessera sanitaria",
        // A code or a key whose use nobody says.
        "Code: 4711", "Code 471108", "Key: abcd", "Login: gast", "Benutzername: gast",
    ]

    @Test(arguments: doubtful)
    func inDoubtNoCover(_ text: String) {
        for text in [text, "Notiz\n" + text + "\nBis morgen"] {
            let stored = TextMinimizer.storable(text)
            #expect(stored.isEmpty || TextMinimizer.looksSensitive(stored), "\(text)")
        }
    }

    /// What stands on the signs, tickets and walls of good travel photos, some as a text reader wrote it down from free ones.
    static let harmless = [
        "HOTEL SONNE", "STOCKHOLM\n1485km", "VIETATO\nSCENDERE", "ROYAL SCOT\n46233", "Gate 10\nHONOLULU 021\n3:20PM", "Holmenkollen 1892 1963 1981 1993 1999",
        "1914 – 1918\n1939 – 1945", "1914 1918 1939 1945", "Johann Meier 12.3.1912 – 4.5.1985", "16/11/2011 21:48", "Erbaut 1487, erneuert 1754 und 2004",
        "Tel. 089 123456", "Tel. +47 4012 3456", "Tel. 4012 3456", "Taxi +65 6123 4567",
        "Zimmer 152", "Höhe 2.962 m", "07:00 – 19:00 Uhr", "Seat 23A  Row 12", "Route 66", "Linie 4711", "50 km/h",
        "Speisekarte\nPizza 12,50\nWein 0,2 l 5,80", "Eintritt: Erwachsene 12 €, Kinder 6 €", "Key West", "Code of Conduct", "Schlüsseldienst", "Safe travels",
        "Passage 3", "WLAN hier frei", "Free Wi-Fi", "Tor 5", "Türkei 2024", "Klave", "Boeing 747-400", "D-ABYT", "A8", "2 + 2 = 4",
        "ACHTUNG: Stufe", "Nr. 1234", "Bus 100 200 300", "20 40 60 80 100 120", "M 1:25000", "Kronenbourg 1664",
    ]

    @Test(arguments: harmless)
    func signsStayCovers(_ text: String) {
        #expect(TextMinimizer.storable(text) == text, "\(text)")
        #expect(!TextMinimizer.looksSensitive(text), "\(text)")
    }

    /// A valid number is masked and says so; in long texts and without any digit nothing takes long.
    @Test func masksGoOn() {
        #expect(TextMinimizer.storable("4111 1111 1111 1111") == TextMinimizer.cardMask)
        #expect(TextMinimizer.looksSensitive(TextMinimizer.cardMask))
        #expect(!TextMinimizer.looksSensitive(String(repeating: "Ein langer Weg durch die Berge. ", count: 200)))
        #expect(!TextMinimizer.looksSensitive(String(repeating: "Am 3. Tag 12 km. ", count: 200)))
    }
}
