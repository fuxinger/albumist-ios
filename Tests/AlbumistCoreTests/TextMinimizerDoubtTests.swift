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

    /// The code of a door as hosts write it, in either order (BEFUNDE Z786): each of these could be a cover and fill the screen in the film.
    static let doorCodes = [
        "Türcode 4711", "Haustürcode 4711", "Haustür Code: 4711", "Code Tür 4711", "Code Haustür 4711", "Code Haustür: 4711", "Code für die Haustür: 4711",
        "Der Code für die Haustür ist 4711", "Code Tor 4711", "Torcode 4711#", "Code Safe 4711", "Code für den Safe: 4711", "Code Schlüsselbox: 4711",
        "Wohnungscode 4711", "Schlüsselbox 4711", "Schlüsselbox: 471 108", "Schlüsselkasten 4711", "Haustür 4711", "Haustür: 4711", "Lockbox 4711",
        "Lock box: 4711", "Key box 4711", "Keybox 4711", "Front door code 4711", "The code for the door is 4711", "Code for the front door: 4711",
        "Digicode 4711A", "Digicode : 4711A", "Digicode A4711", "Code porte 4711", "Code de la porte : 4711", "Code d'entrée : 4711", "Code d’entrée 4711",
        "Code portail 4711", "Código puerta 4711", "Codigo de la puerta: 4711", "Código do portão 4711", "Codice porta 4711", "Codice del cancello: 4711",
        "Codice cancello: 4711", "Kod do drzwi 4711", "Kod do bramy 4711", "Deurcode 4711", "Portkod 4711", "Dørkode: 4711", "Šifra vrata 4711",
        "Kapı şifresi 4711",
        // One more word between, the usual word abroad, the box with the key, the number first.
        "Türcode Eingang: 4711", "Haustürcode für Gäste: 4711", "Zugangscode Wohnung: 4711", "Zugangscode Garage 4711", "Code Haustür unten: 4711",
        "Código de la puerta principal: 4711", "Code d'accès : 4711", "Code d'acces 4711", "Codice di accesso: 4711", "Código de acceso: 4711",
        "Clave de acceso: sol2024", "Clave de la puerta: 4711", "Boîte à clés : 4711", "Boite a cles 4711", "Cassetta delle chiavi 4711",
        "Cassetta portachiavi: 4711", "Caja de llaves 4711", "Digicode porte 4711", "Digicode de l'immeuble : 4711B", "WLAN PW gast", "Code 47 11",
        "Code bâtiment B : 4711", "4711 ist der Code für die Haustür", "4711 is the door code", "4711 ist der Türcode", "The code is 4711",
        "Le code est 4711", "Il codice è 4711", "El código es 4711", "Haustür 4711 12.08.2026", "Code Haustür 4711 Check-in 14:30",
        "WiFi code sonne2024", "WLAN Code: sonne", "WLAN-Code 4711", "Internet CasaMar PW sonne2024", "PW Sonne2024", "WLAN: CasaMar\nCode: sonne2024",
    ]

    @Test(arguments: doorCodes)
    func codesOfDoorsAreNoCover(_ text: String) {
        for text in [text, text.uppercased(), "Willkommen in Casa Mar\n" + text + "\nSchöne Ferien"] {
            let stored = TextMinimizer.storable(text)
            #expect(stored.isEmpty || TextMinimizer.looksSensitive(stored), "\(text)")
        }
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
        // An ID without its heading and without a word of `sensitivityKeywords`.
        "Familienname MUSTER\nGeburtsort TESTSTADT\nDOK-XX00", "Surname EXAMPLE\nPlace of birth TEST\nNo 00", "Cognome PROVA Luogo di nascita TEST 1",
        // A driving licence without its title, a health card.
        "1. MUSTERMANN 2. ERIKA 3. 12.08.83 BERLIN 4a. 10.02.2015 4b. 09.02.2030", "Gesundheitskarte\nAOK\nX110411675", "AOK X110411675",
        "Carte Vitale", "Tessera sanitaria",
        // A code or a key whose use nobody says.
        "Code: 4711", "Code 471108", "Key: abcd", "Login: gast", "Benutzername: gast", "Safe 4711", "Tresor: 471108", "Key sonne2024",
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
        // Beside the codes of doors (Z786).
        "Tresor 1991", "Tresor Berlin 1991 – 2021", "Safe 2024", "Stay safe 112", "Haustür bitte schließen", "Tür 12", "Tor 3  Block 114", "Gate 112", "Door 4",
        "Scan QR code\nEntrance 150 m", "QR-Code scannen\nEingang 200 m", "Audioguide: QR-Code scannen\nHaus 1650 erbaut", "QR Code Portal 1482",
        "Scan the QR code to enter Building 114", "Booking code QWERTY\nGate 12 14:30", "Confirmation code HMABCDEF\nApartment 12\n3 nights",
        "Haustür: 1912 erbaut", "Haustür 120 x 210 cm", "Internet Code 24h", "Code of conduct\nEntrance 12:30", "Dress code\nEntrance 15 EUR",
        "Mozarts Geburtsort 1756", "Lieu de naissance de Victor Hugo, 1802",
        "WLAN-Code an der Rezeption", "Free WiFi  Ask for the code", "Code of the road 1931", "Porta Nigra 170 n. Chr.", "Porte de Versailles 1200 m",
        "Puerta del Sol 1766", "Porta Romana 1328", "Brandenburger Tor 1791", "PW 3.5t", "Parkplatz PW 10 CHF", "Hausnummer 4711", "Wohnung 12 zu vermieten",
        "Dress code smart", "Postleitzahl 10115", "Portal 1482", "Port Kembla 1898", "Kodak 1888", "Pin Up 1955", "PIN-Up Bar 1950",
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
