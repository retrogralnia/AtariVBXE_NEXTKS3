# Atari XL/XE + VBXE – ZX Spectrum Next (v0.2)

**[Polski](#instrukcja-obsługi-polski)** · **[English](#user-manual-english)**

---

# Instrukcja obsługi (polski)

## 1. Instalacja

1. Skopiuj katalog `build/sd/machines/AtariXE_VBXE2/` na kartę SD Nexta jako `SD:/machines/AtariXE_VBXE2/`.
2. Gry i programy (`.ATR`, `.XEX`, `.CAS`, `.CAR`, `.ROM`, `.BIN`) umieść w katalogu `SD:/ATARI`
   (podkatalogi są dozwolone).
3. Własne pliki systemu Atari (OS) i BASIC-a (opcjonalnie) umieść w `SD:/ATARI/ROMS`.
   Bez nich rdzeń używa wbudowanych AltirraOS i Altirra BASIC.
4. Włącz Nexta z wciśniętym klawiszem **C**, wybierz **Cores** i uruchom rdzeń Atari.

## 2. Szybki start

**Dyskietka (ATR):**
1. Naciśnij **DRIVE** (albo **F12**, albo START na padzie), żeby otworzyć menu.
2. Wybierz **D1**, naciśnij **ENTER** i wybierz plik `.ATR`.
3. Wybierz **COLD START – FDD START** (pierwsza pozycja menu) i naciśnij **ENTER**.
   Atari uruchomi się z dyskietki.

> Po włożeniu nowej dyskietki do D1 zawsze trzeba zrobić **COLD START**,
> bo inaczej Atari nie zacznie się z niej ładować.

**Inne pliki:**
- **Program XEX w D1:** uruchamia się sam, od razu po wybraniu.
- **Kartridż (CARTRIDGE):** uruchamia się sam po wybraniu.
- **Kaseta (CASSETTE):** wybierz plik `.CAS`, potem:
  - **ENTER** ładuje program z taśmy;
  - **BREAK** tylko wkłada kasetę, np. do `CLOAD` albo `RUN "C:"`.

## 3. Przyciski Nexta i klawisze funkcyjne

| Przycisk / klawisz | Działanie |
|--------------------|-----------|
| **DRIVE**, **F12** (PS/2) lub **START** pada MD | Otwiera i zamyka menu. Atari stoi, a dźwięk jest wyciszony, dopóki menu jest otwarte. |
| **NMI** lub **F9** (PS/2) | Klawisz RESET Atari (ciepły restart) |
| **RESET** (krótko) lub **F10** (PS/2) | Zimny start Atari |
| **RESET** (dłużej niż 2 s) | Powrót do ZX Spectrum Next |

## 4. Klawiatura Nexta → klawiatura Atari

**Klawisze podstawowe:**

| Klawisz Nexta | Klawisz Atari |
|---------------|---------------|
| Litery, cyfry, SPACE | jak nadrukowane |
| ENTER | RETURN |
| CAPS SHIFT | SHIFT |
| EXTEND | CONTROL |

**Kombinacje z CAPS SHIFT:**

| Klawisz Nexta | Klawisz Atari |
|---------------|---------------|
| CAPS + SYM + 1 | START |
| CAPS + SYM + 2 | SELECT |
| CAPS + SYM + 3 | OPTION |
| CAPS + SPACE | BREAK |
| CAPS + 0 | DELETE (Back S) |
| CAPS + 1 | ESC |
| CAPS + 2 | CAPS |
| CAPS + 3 | TAB |
| CAPS + 4 | Inverse (klawisz Atari) |
| CAPS + 9 | HELP |
| CAPS + 5 / 6 / 7 / 8 | kursor ← / ↓ / ↑ / → (CTRL + `+` `=` `-` `*`) |

**Dodatkowe klawisze Nexta:**

| Klawisz Nexta | Klawisz Atari |
|---------------|---------------|
| ↑ ↓ ← → | kursory |
| EDIT | ESC |
| BREAK | BREAK |
| CAPS LOCK | CAPS |
| INV VIDEO | Inverse |
| TRUE VIDEO | TAB |
| GRAPH | HELP |
| DELETE | DELETE |
| `;` `"` `.` `,` | jak nadrukowane |

**Znaki z SYMBOL SHIFT (SYM + klawisz):**

| SYM + | znak | SYM + | znak | SYM + | znak | SYM + | znak |
|-------|------|-------|------|-------|------|-------|------|
| Z | `:` | C | `?` | V | `/` | B | `*` |
| N | `,` | M | `.` | K | `+` | J | `-` |
| L | `=` | H | `^` | O | `;` | P | `"` |
| R | `<` | T | `>` | Y | `[` | U | `]` |
| D | `\` | S | <code>&#124;</code> | 1 | `!` | 2 | `@` |
| 3 | `#` | 4 | `$` | 5 | `%` | 6 | `&` |
| 7 | `'` | 8 | `(` | 9 | `)` | 0 | `_` |

Klawiatura PS/2 (jeśli podłączona) działa jak zwykła klawiatura Atari.

## 5. Sterowanie w menu

| Działanie | Klawiatura Nexta | Klawiatura PS/2 | Joystick / pad |
|-----------|------------------|-----------------|----------------|
| W górę | ↑, 7, Q | ↑ | w górę |
| W dół | ↓, 6, A | ↓ | w dół |
| Zmiana wartości | ← / →, 5 / 8 | ← / → | w lewo / w prawo |
| Wybór | ENTER | ENTER | Fire |
| Wstecz / zamknij | BREAK, EDIT, CAPS + SPACE | ESC | – |
| Zamknięcie menu | DRIVE | F12 | START (pad MD) |

Na liście plików: ENTER na katalogu wchodzi do niego, a `<EJECT>` wysuwa dyskietkę lub kartridż.

## 6. Pozycje menu

| Pozycja | Opis |
|---------|------|
| COLD START – FDD START | Zimny start Atari: uruchamia dyskietkę z D1 |
| D1 – D4 | Stacje dyskietek: wybór pliku ATR lub XEX |
| CARTRIDGE | Wybór kartridża (CAR, ROM, BIN) |
| CASSETTE | Wybór kasety CAS; LEFT/RIGHT: prędkość taśmy 1X / 2X / 4X |
| MACHINE | XL/XE albo 400/800 |
| OS | System Atari: wbudowany (Altirra) albo plik z `SD:/ATARI/ROMS` |
| BASIC | BASIC włączony lub wyłączony (tylko XL/XE); ENTER: wybór pliku BASIC-a |
| MEMORY | Rozmiar pamięci (XL/XE 64K–1088K, 400/800 8K–52K) |
| VBXE | Karta graficzna VBXE: wyłączona / $D640 / $D740 |
| POKEY | Dźwięk mono albo stereo |
| CPU SPEED | Prędkość procesora 1× – 16× |
| SCANLINES | Efekt linii jak na telewizorze kineskopowym |
| SWAP JOYS | Zamiana portów joysticków 1 ↔ 2 |
| PAD MODE | Przyciski pada Mega Drive (patrz punkt 7) |
| DISABLE UP | ON: krzyżak pada nie daje kierunku w górę, gdy w górę jest na A lub C (patrz punkt 7) |
| SD CARD | Karta, z której czytane są pliki: 1 (gniazdo zewnętrzne) albo 2 (karta wewnętrzna) |
| VIDEO OUT | Złącze VGA: VGA 31KHZ (monitor) albo RGB 15KHZ (telewizor przez SCART) |
| DISK SOUND | Dźwięk pracującej stacji dysków (praca głowicy): OFF (domyślnie), LOW – cichy, HIGH – głośny. Nie spowalnia wczytywania |
| EXIT TO NEXT | Powrót do ZX Spectrum Next (ENTER dwa razy) |

## 7. Joysticki i pady Mega Drive

- **Joysticki:** dwa joysticki w stylu Atari podłączone do portów Nexta. SWAP JOYS zamienia porty.
- **Pady Sega Mega Drive (3 lub 6 przycisków):**
  - **B** to zawsze Fire;
  - **START** otwiera menu;
  - **A** i **C** zależą od ustawienia PAD MODE:

| PAD MODE | A | C |
|----------|---|---|
| STANDARD | – | – |
| A=UP C=F2 | w górę | Fire 2 |
| A=F3 C=F2 | Fire 3 | Fire 2 |
| C=UP A=F2 | Fire 2 | w górę |

  - **DISABLE UP** (domyślnie OFF): w trybach A=UP i C=UP kierunek w górę działa na krzyżaku i na przycisku.
    Po włączeniu (ON) działa tylko na przycisku, więc nie skoczysz przypadkiem krzyżakiem. W menu krzyżak działa zawsze.
    Nie dotyczy zwykłych joysticków ani pozostałych trybów.

## 8. Ustawienia

- Ustawienia zapisują się same do `SD:/ATARI/SETUP.CFG` po zamknięciu menu i wracają przy kolejnym starcie.
- Po zmianie ustawień maszyny (np. pamięci, OS, BASIC-a) Atari robi zimny start, gdy zamkniesz menu.
- Zapisywane są wszystkie opcje menu: maszyna, pamięć, OS, plik i włączenie BASIC-a, VBXE, POKEY, prędkość CPU,
  scanlines, wyjście wideo, dźwięk stacji, joysticki, tryb pada, DISABLE UP, prędkość taśmy, karta SD i ostatnie katalogi.
- `SETUP.CFG` to zwykły plik tekstowy, który można edytować na PC. Po edycji rdzeń przy następnej zmianie
  zapisuje go od nowa w swoim formacie (komentarze znikają).

## 9. Wskazówki i problemy

- **Nowa dyskietka się nie ładuje:** zrób COLD START (pierwsza pozycja menu).
- **Gra nie działa z BASIC-iem:** ustaw BASIC na OFF.
- **Brak obrazu na monitorze VGA po wybraniu RGB 15KHZ:** otwórz menu na ekranie HDMI (HDMI działa zawsze)
  albo wpisz `VIDEO=VGA` w `SETUP.CFG` na PC.
- **RGB przez SCART:** kabel VGA→SCART musi sam dawać napięcie na pinach 8 i 16 SCART.
- **Komunikat READ ERROR:** zrób zdjęcie ekranu z błędem (wiersze z liczbami, także wiersz `C8 …` pod komunikatem) i zgłoś je autorowi.
- **Po błędzie karty** (READ ERROR, SD CARD ERROR) rdzeń dla bezpieczeństwa nie zapisuje już ustawień na kartę
  aż do wyłączenia zasilania. Ustawienia działają, ale nie zostaną zapamiętane. Kod `C5` w komunikacie
  oznacza przekłamane dane (zakłócenia na linii karty).

---

# User manual (English)

## 1. Installation

1. Copy the `build/sd/machines/AtariXE_VBXE2/` folder to the Next SD card as `SD:/machines/AtariXE_VBXE2/`.
2. Put games and programs (`.ATR`, `.XEX`, `.CAS`, `.CAR`, `.ROM`, `.BIN`) in `SD:/ATARI`
   (subfolders are allowed).
3. Optional: put your own Atari OS and BASIC files in `SD:/ATARI/ROMS`.
   Without them the core uses the built-in AltirraOS and Altirra BASIC.
4. Power on the Next while holding **C**, choose **Cores** and start the Atari core.

## 2. Quick start

**Floppy disk (ATR):**
1. Press **DRIVE** (or **F12**, or START on the pad) to open the menu.
2. Select **D1**, press **ENTER** and choose an `.ATR` file.
3. Select **COLD START – FDD START** (the first menu item) and press **ENTER**.
   The Atari boots from the disk.

> After inserting a new disk in D1 you must always do a **COLD START**,
> otherwise the Atari will not start loading from it.

**Other files:**
- **XEX program in D1:** starts by itself as soon as it is selected.
- **Cartridge (CARTRIDGE):** starts by itself once selected.
- **Cassette (CASSETTE):** choose a `.CAS` file, then:
  - **ENTER** loads the program from tape;
  - **BREAK** only inserts the tape, e.g. for `CLOAD` or `RUN "C:"`.

## 3. Next buttons and function keys

| Button / key | Action |
|--------------|--------|
| **DRIVE**, **F12** (PS/2) or MD pad **START** | Opens and closes the menu. The Atari is paused and muted while the menu is open. |
| **NMI** or **F9** (PS/2) | Atari RESET key (warm restart) |
| **RESET** (short press) or **F10** (PS/2) | Atari cold start |
| **RESET** (longer than 2 s) | Back to the ZX Spectrum Next |

## 4. Next keyboard → Atari keyboard

**Basic keys:**

| Next key | Atari key |
|----------|-----------|
| Letters, digits, SPACE | as printed |
| ENTER | RETURN |
| CAPS SHIFT | SHIFT |
| EXTEND | CONTROL |

**CAPS SHIFT combinations:**

| Next key | Atari key |
|----------|-----------|
| CAPS + SYM + 1 | START |
| CAPS + SYM + 2 | SELECT |
| CAPS + SYM + 3 | OPTION |
| CAPS + SPACE | BREAK |
| CAPS + 0 | DELETE (Back S) |
| CAPS + 1 | ESC |
| CAPS + 2 | CAPS |
| CAPS + 3 | TAB |
| CAPS + 4 | Inverse (Atari key) |
| CAPS + 9 | HELP |
| CAPS + 5 / 6 / 7 / 8 | cursor ← / ↓ / ↑ / → (CTRL + `+` `=` `-` `*`) |

**Extra Next keys:**

| Next key | Atari key |
|----------|-----------|
| ↑ ↓ ← → | cursor keys |
| EDIT | ESC |
| BREAK | BREAK |
| CAPS LOCK | CAPS |
| INV VIDEO | Inverse |
| TRUE VIDEO | TAB |
| GRAPH | HELP |
| DELETE | DELETE |
| `;` `"` `.` `,` | as printed |

**SYMBOL SHIFT characters (SYM + key):**

| SYM + | char | SYM + | char | SYM + | char | SYM + | char |
|-------|------|-------|------|-------|------|-------|------|
| Z | `:` | C | `?` | V | `/` | B | `*` |
| N | `,` | M | `.` | K | `+` | J | `-` |
| L | `=` | H | `^` | O | `;` | P | `"` |
| R | `<` | T | `>` | Y | `[` | U | `]` |
| D | `\` | S | <code>&#124;</code> | 1 | `!` | 2 | `@` |
| 3 | `#` | 4 | `$` | 5 | `%` | 6 | `&` |
| 7 | `'` | 8 | `(` | 9 | `)` | 0 | `_` |

A PS/2 keyboard (if connected) works like a normal Atari keyboard.

## 5. Menu controls

| Action | Next keyboard | PS/2 keyboard | Joystick / pad |
|--------|---------------|---------------|----------------|
| Up | ↑, 7, Q | ↑ | up |
| Down | ↓, 6, A | ↓ | down |
| Change value | ← / →, 5 / 8 | ← / → | left / right |
| Select | ENTER | ENTER | Fire |
| Back / close | BREAK, EDIT, CAPS + SPACE | ESC | – |
| Close the menu | DRIVE | F12 | START (MD pad) |

In the file list, ENTER on a folder opens it, and `<EJECT>` removes the disk or cartridge.

## 6. Menu items

| Item | Description |
|------|-------------|
| COLD START – FDD START | Atari cold start: boots the disk in D1 |
| D1 – D4 | Disk drives: choose an ATR or XEX file |
| CARTRIDGE | Choose a cartridge (CAR, ROM, BIN) |
| CASSETTE | Choose a CAS tape; LEFT/RIGHT: tape speed 1X / 2X / 4X |
| MACHINE | XL/XE or 400/800 |
| OS | Atari operating system: built-in (Altirra) or a file from `SD:/ATARI/ROMS` |
| BASIC | BASIC on or off (XL/XE only); ENTER: choose a BASIC file |
| MEMORY | Memory size (XL/XE 64K–1088K, 400/800 8K–52K) |
| VBXE | VBXE graphics card: off / $D640 / $D740 |
| POKEY | Mono or stereo sound |
| CPU SPEED | CPU speed 1× – 16× |
| SCANLINES | CRT-style scanline effect |
| SWAP JOYS | Swap joystick ports 1 ↔ 2 |
| PAD MODE | Mega Drive pad buttons (see section 7) |
| DISABLE UP | ON: the direction pad gives no up while A or C is up (see section 7) |
| SD CARD | Card to read files from: 1 (external slot) or 2 (internal card) |
| VIDEO OUT | VGA connector: VGA 31KHZ (monitor) or RGB 15KHZ (TV via SCART) |
| DISK SOUND | Sound of a working disk drive (head movement): OFF (default), LOW, HIGH. Does not slow down loading |
| EXIT TO NEXT | Back to the ZX Spectrum Next (press ENTER twice) |

## 7. Joysticks and Mega Drive pads

- **Joysticks:** two Atari-style joysticks in the Next ports. SWAP JOYS swaps the ports.
- **Sega Mega Drive pads (3 or 6 buttons):**
  - **B** is always Fire;
  - **START** opens the menu;
  - **A** and **C** depend on the PAD MODE setting:

| PAD MODE | A | C |
|----------|---|---|
| STANDARD | – | – |
| A=UP C=F2 | up | Fire 2 |
| A=F3 C=F2 | Fire 3 | Fire 2 |
| C=UP A=F2 | Fire 2 | up |

  - **DISABLE UP** (default OFF): in the A=UP and C=UP modes, up works on both the direction pad and the button.
    When ON, only the button gives up, so you cannot jump by accident with the direction pad. The menu always uses the
    direction pad normally. Ordinary joysticks and the other modes are not affected.

## 8. Settings

- Settings are saved automatically to `SD:/ATARI/SETUP.CFG` when the menu closes, and restored at the next start.
- After changing machine settings (e.g. memory, OS, BASIC) the Atari does a cold start when you close the menu.
- All menu options are saved: machine, memory, OS, BASIC file and on/off, VBXE, POKEY, CPU speed,
  scanlines, video output, drive sound, joysticks, pad mode, DISABLE UP, tape speed, SD card and the last directories.
- `SETUP.CFG` is a plain text file that can be edited on a PC. After editing, the core rewrites it in its
  own format at the next change (comments are lost).

## 9. Tips and troubleshooting

- **A new disk does not load:** do a COLD START (the first menu item).
- **A game does not work with BASIC:** set BASIC to OFF.
- **No picture on a VGA monitor after selecting RGB 15KHZ:** open the menu on the HDMI screen
  (HDMI always works), or write `VIDEO=VGA` in `SETUP.CFG` on a PC.
- **RGB via SCART:** the VGA→SCART cable must supply the voltage on SCART pins 8 and 16 itself.
- **READ ERROR message:** take a photo of the error screen (the rows with numbers, including the `C8 …` row below the message) and report it to the author.
- **After a card error** (READ ERROR, SD CARD ERROR) the core, for safety, no longer writes settings to the card
  until power-off. Settings still work but are not remembered. Code `C5` in the message means
  corrupted data (noise on the card line).
