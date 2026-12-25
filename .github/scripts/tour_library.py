#!/usr/bin/env python3
"""The library of the review's walk (A219, only on this branch): the public-domain travel photos of the store strand
(CC0 or public domain, LICENSES.json) get dates and places as an iPhone writes them. No photo of a real user.
  tour_library.py <folder with the photos> <output folder>"""
import datetime as dt
import json
import os
import random
import sys

from PIL import Image

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
random.seed(219)

# trip: first day, hour offset to UTC, stations (name, lat, lon, day, first hour, photos)
TRIPS = [
    ("paris", "2018-12-22", "+01:00", [
        ("Seine", 48.8570, 2.3414, 0, 11, [1, 4]), ("Trocadero", 48.8600, 2.2920, 1, 15, [2, 5]),
        ("Montmartre", 48.8867, 2.3431, 2, 10, [7, 8, 9]), ("Seine", 48.8530, 2.3560, 3, 16, [3, 6])]),
    ("newyork", "2019-11-02", "-04:00", [
        ("Brooklyn", 40.7033, -73.9881, 0, 14, [4, 10]), ("Midtown", 40.7484, -73.9857, 1, 9, [1, 8, 11]),
        ("Central Park", 40.7740, -73.9709, 2, 10, [12, 14, 15, 16, 17]), ("Queens", 40.7472, -73.9430, 3, 11, [5, 6, 9]),
        ("Staten Island Ferry", 40.6650, -74.0420, 4, 16, [7, 2])]),
    ("wien", "2020-02-20", "+01:00", [
        ("Innere Stadt", 48.2066, 16.3650, 0, 11, [1, 2, 3]), ("Schönbrunn", 48.1845, 16.3119, 1, 10, [5, 6, 7]),
        ("Donauinsel", 48.2430, 16.4050, 2, 16, [4])]),
    ("lissabon", "2022-04-14", "+01:00", [
        ("Alfama", 38.7139, -9.1290, 0, 9, [1, 11, 12, 13]), ("Bica", 38.7098, -9.1467, 1, 11, [6, 7, 2, 3]),
        ("Belém", 38.6970, -9.2060, 2, 10, [15, 14]), ("Graça", 38.7190, -9.1310, 3, 18, [4, 5, 8, 9, 10])]),
    ("kopenhagen", "2023-05-18", "+02:00", [
        ("Nyhavn", 55.6799, 12.5907, 0, 12, [1, 2, 3]), ("Indre By", 55.6781, 12.5735, 1, 11, [4, 5, 6])]),
    ("island", "2023-08-05", "+00:00", [
        ("Reykjavík", 64.1466, -21.9426, 0, 20, [20, 21]), ("Hveragerði", 64.0028, -21.1838, 1, 11, [6, 7, 8, 19]),
        ("Seljalandsfoss", 63.6156, -19.9890, 2, 10, [10, 1, 3]), ("Kálfafell", 63.9395, -17.7112, 3, 13, [11, 12]),
        ("Berufjörður", 64.7899, -14.4961, 4, 12, [13, 17]), ("Seyðisfjörður", 65.2600, -14.0100, 5, 11, [4, 9, 18]),
        ("Grundarfjörður", 64.9247, -23.2604, 7, 15, [2, 5, 14])]),
    ("japan", "2024-11-08", "+09:00", [
        ("Tokio", 35.6586, 139.7454, 0, 17, [16, 19, 18]), ("Asakusa", 35.7101, 139.8107, 1, 11, [17]),
        ("Kyoto", 34.9671, 135.7727, 3, 10, [3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]), ("Uji", 34.8893, 135.8081, 4, 14, [2, 1])]),
    ("toskana", "2025-05-17", "+02:00", [
        ("Florenz", 43.7696, 11.2558, 0, 11, [12, 14, 15, 13]), ("Siena", 43.3177, 11.3290, 1, 11, [16, 17, 18, 19]),
        ("San Quirico d'Orcia", 43.0580, 11.6050, 2, 6, [10, 8, 9, 11]), ("Pienza", 43.0767, 11.6787, 3, 9, [5, 6, 7, 1]),
        ("Montepulciano", 43.0986, 11.7873, 4, 18, [3, 2, 4])]),
    ("dolomiten", "2026-09-12", "+02:00", [
        ("Pragser Wildsee", 46.6946, 12.0854, 0, 9, [13, 14, 15, 16, 17, 18, 19, 20]),
        ("Drei Zinnen", 46.6187, 12.3028, 1, 10, [6, 7, 8, 2, 3, 4]), ("Seceda", 46.5981, 11.7242, 3, 17, [9, 10, 11, 12]),
        ("Sellajoch", 46.5080, 11.7570, 4, 11, [1, 5])]),
]
HOME = (48.1500, 11.5820)
HOME_PHOTOS = [1, 2, 3, 4, 5, 6, 7, 10, 11, 13, 14]


def save(image, when, zone, lat, lon, name):
    exif = Image.Exif()
    exif[0x010F], exif[0x0110], exif[0x0112] = "Apple", "iPhone 15 Pro", 1
    exif[0x0132] = when.strftime("%Y:%m:%d %H:%M:%S")
    ifd = exif.get_ifd(0x8769)
    ifd[0x9003] = ifd[0x9004] = when.strftime("%Y:%m:%d %H:%M:%S")
    ifd[0x9010] = ifd[0x9011] = ifd[0x9012] = zone

    def angle(value):
        value = abs(value)
        degrees = int(value)
        minutes = int((value - degrees) * 60)
        return (float(degrees), float(minutes), round((value - degrees - minutes / 60) * 3600, 3))
    gps = exif.get_ifd(0x8825)
    gps[1], gps[2], gps[3], gps[4] = "N" if lat >= 0 else "S", angle(lat), "E" if lon >= 0 else "W", angle(lon)
    image.convert("RGB").save(os.path.join(out, name), quality=90, exif=exif)


made = []
for trip, first, zone, stations in TRIPS:
    start = dt.datetime.fromisoformat(first)
    for station, lat, lon, day, hour, numbers in stations:
        moment = start + dt.timedelta(days=day, hours=hour, minutes=random.randint(0, 40))
        for number in numbers:
            file = f"{trip}-{number:02d}.jpg"
            place = (lat + random.uniform(-.0015, .0015), lon + random.uniform(-.0015, .0015))
            save(Image.open(os.path.join(src, file)), moment, zone, *place, f"{moment:%Y%m%d-%H%M%S}-{file}")
            made.append({"file": file, "trip": trip, "place": station, "taken": moment.isoformat() + zone})
            moment += dt.timedelta(minutes=random.randint(4, 38))

# Everyday photos at home between the trips, 2018 to today: the same few pictures, cut a little differently each time.
day = dt.datetime(2018, 9, 3)
index = 0
trips = [(dt.datetime.fromisoformat(first) - dt.timedelta(days=1),
          dt.datetime.fromisoformat(first) + dt.timedelta(days=max(s[3] for s in stations) + 1)) for _, first, _, stations in TRIPS]
while day < dt.datetime(2026, 12, 20):
    if not any(a <= day <= b for a, b in trips):
        number = HOME_PHOTOS[index % len(HOME_PHOTOS)]
        image = Image.open(os.path.join(src, f"zuhause-{number:02d}.jpg"))
        w, h = image.size
        cut = random.uniform(.80, .97)
        x, y = random.uniform(0, 1 - cut) * w, random.uniform(0, 1 - cut) * h
        when = day + dt.timedelta(hours=random.randint(8, 20), minutes=random.randint(0, 59))
        summer = 4 <= when.month <= 10
        place = (HOME[0] + random.uniform(-.004, .004), HOME[1] + random.uniform(-.004, .004))
        save(image.crop((int(x), int(y), int(x + cut * w), int(y + cut * h))), when, "+02:00" if summer else "+01:00", *place,
             f"{when:%Y%m%d-%H%M%S}-zuhause-{number:02d}.jpg")
        made.append({"file": f"zuhause-{number:02d}.jpg", "trip": None, "place": "München", "taken": when.isoformat()})
        index += 1
    day += dt.timedelta(days=random.randint(18, 38))
json.dump(made, open(os.path.join(out, "library.json"), "w"), ensure_ascii=False, indent=1)
print(len(made), "photos,", index, "at home,", len(TRIPS), "trips")
