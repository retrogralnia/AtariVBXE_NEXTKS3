# Atari XL/XE + VBXE – ZX Spectrum Next (v0.3)

**[Polski](#instrukcja-obsługi-polski)** · **[English](#user-manual-english)**

---

# Instrukcja obsługi (polski)

## 1. Instalacja

1. Skopiuj katalog `release/machines/AtariXE_VBXE2/` na kartę SD Nexta jako `SD:/machines/AtariXE_VBXE2/`.
2. Gry i programy (`.ATR`, `.XEX`, `.CAS`, `.CAR`, `.ROM`, `.BIN`) umieść w katalogu `SD:/ATARI`
   (podkatalogi są dozwolone).
3. Własne pliki systemu Atari (OS) i BASIC-a (opcjonalnie) umieść w `SD:/ATARI/ROMS`.
   Bez nich rdzeń używa wbudowanych AltirraOS i Altirra BASIC.
4. Włącz Nexta z wciśniętym klawiszem **C**, wybierz **Cores** i zainstaluj rdzeń „Atari XE VBXE 2”.

**Aktualizacja:** zastąp plik `core3.bit` na karcie nowym i zainstaluj rdzeń ponownie (krok 4). Samo skopiowanie pliku nie wystarczy.

Karta SD musi mieć system plików FAT32. Telewizor lub monitor musi przyjmować obraz 50 Hz (720×576).

## 2. Szybki start

**Dyskietka (ATR):**
1. Naciśnij **DRIVE** (albo **F12**, albo START na padzie), żeby otworzyć menu.
2. Wybierz **D1**, naciśnij **ENTER** i wybierz plik `.ATR`.
3. Wybierz **COLD START – FDD START** (pierwsza pozycja menu) i naciśnij **ENTER**.
   Atari uruchomi się z dyskietki.

> Po włożeniu nowej dyskietki do D1 zawsze trzeba zrobić **COLD START**,
> bo inaczej Atari nie zacznie się z niej ładować.

> **Zapis na dyskietkę nie trafia na kartę SD.** Gra może zapisywać stan na dyskietce, ale zmiany są tylko
> w pamięci rdzenia. Znikają po wyłączeniu zasilania, powrocie do Nexta albo ponownym wczytaniu pliku ATR.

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

Menu jest podzielone na sekcje: START, DISK DRIVE (stacja dysków), GAMEPADS (pady), COMPUTER (komputer),
PICTURE (obraz) i EXIT (wyjście). Kursor pomija nagłówki sekcji.

| Pozycja | Opis |
|---------|------|
| COLD START – FDD START | Zimny start Atari: uruchamia dyskietkę z D1 |
| D1 – D4 | Stacje dyskietek: wybór pliku ATR lub XEX |
| CARTRIDGE | Wybór kartridża (CAR, ROM, BIN) |
| CASSETTE | Wybór kasety CAS; LEFT/RIGHT: prędkość taśmy 1X / 2X / 4X |
| SD CARD | Karta, z której czytane są pliki: 1 (gniazdo zewnętrzne) albo 2 (karta wewnętrzna) |
| DISK SPEED | Prędkość stacji dysków: 1X (domyślnie, jak oryginał), 2X, 3X (patrz punkt 8) |
| DISK SOUND | Dźwięk pracującej stacji dysków: OFF (domyślnie), LOW – cichy, HIGH – głośny (patrz punkt 8) |
| PAD MODE | Przyciski pada Mega Drive (patrz punkt 7) |
| DISABLE UP | ON: krzyżak pada nie daje kierunku w górę, gdy w górę jest na A lub C (patrz punkt 7) |
| SWAP JOYS | Zamiana portów joysticków 1 ↔ 2 |
| MACHINE | XL/XE albo 400/800 |
| OS | System Atari: wbudowany (Altirra) albo plik z `SD:/ATARI/ROMS` |
| BASIC | BASIC włączony lub wyłączony (tylko XL/XE); ENTER: wybór pliku BASIC-a |
| MEMORY | Rozmiar pamięci (XL/XE 64K–1088K, 400/800 8K–52K) |
| CPU SPEED | Prędkość procesora 1× – 16× |
| VBXE | Karta graficzna VBXE: wyłączona / $D640 / $D740 |
| POKEY | Dźwięk mono albo stereo |
| SCANLINES | Efekt linii jak na telewizorze kineskopowym |
| VIDEO OUT | Złącze VGA: VGA 31KHZ (monitor) albo RGB 15KHZ (telewizor przez SCART) |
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

**Gry z dwoma i trzema przyciskami (Joy2B+)**

- Fire 2 i Fire 3 działają jak w joysticku Joy2B+, więc gry z obsługą Joy2B+ same je wykrywają.
  Wybierz tryb inny niż STANDARD. W trybie STANDARD pad jest dla gier zwykłym joystickiem z jednym przyciskiem.
- Joystick z drugim przyciskiem na pinie 9 działa w trybach A=UP C=F2 i A=F3 C=F2.
  Po każdym zimnym starcie wciśnij ten przycisk raz, żeby gra go wykryła.
- Gdy gra na paddle zachowuje się dziwnie, ustaw STANDARD.
- Dla programistów: port 1 to `PADDLE(0)` (Fire 2) i `PADDLE(1)` (Fire 3), port 2 to `PADDLE(2)` i `PADDLE(3)`.
  Puszczony przycisk daje 1, wciśnięty 228. Brak przycisku też daje 228, dlatego najpierw sprawdź, czy przycisk istnieje:

```
10 IF PADDLE(0)<228 THEN JEST=1
20 IF JEST=1 AND PADDLE(0)=228 THEN ? "FIRE 2"
30 GOTO 10
```

## 8. Dźwięk stacji dysków (DISK SOUND)

- **Krótkie „brzyyy”:** głowica przechodzi na inną ścieżkę. Im dalej, tym dłuższy dźwięk.
- **„Brzyyy” i trzy stuknięcia:** głowica wraca na ścieżkę 0.
- **Cisza:** odczyt kolejnych sektorów tej samej ścieżki, kaseta, kartridż i otwarte menu.

Dźwięk dotyczy stacji D1–D4, także programów XEX. Zmiana działa od razu, bez zimnego startu,
i nie spowalnia wczytywania.

### Szybsze ładowanie (DISK SPEED)

- **1X:** prędkość prawdziwej stacji i najlepsza zgodność. **2X** i **3X** skracają ładowanie mniej więcej dwa i trzy razy.
- Działa z plikami ATR i XEX, także ze zwykłym systemem Atari. Programy z obsługą US Doubler same korzystają z większej prędkości.
- Kasety mają własne ustawienie prędkości (pozycja CASSETTE).
- Część gier z własnym programem ładującym lub zabezpieczeniem wymaga 1X.
- Zmiana działa od razu, najlepiej zrób ją, gdy nic się nie ładuje. Dźwięk transmisji jest wtedy wyższy.

## 9. Ustawienia

- Ustawienia zapisują się same do `SD:/ATARI/SETUP.CFG` po zamknięciu menu i wracają przy kolejnym starcie.
- Po zmianie ustawień maszyny (np. pamięci, OS, BASIC-a) Atari robi zimny start, gdy zamkniesz menu.
- Zapisywane są wszystkie opcje menu: maszyna, pamięć, OS, plik i włączenie BASIC-a, VBXE, POKEY, prędkość CPU,
  scanlines, wyjście wideo, dźwięk i prędkość stacji, joysticki, tryb pada, DISABLE UP, prędkość taśmy, karta SD i ostatnie katalogi.
- `SETUP.CFG` to zwykły plik tekstowy, który można edytować na PC. Po edycji rdzeń przy następnej zmianie
  zapisuje go od nowa w swoim formacie (komentarze znikają).

## 10. Obsługiwane pliki i ograniczenia

| Plik | Gdzie | Ograniczenia |
|------|-------|--------------|
| `.ATR` | D1 – D4 | 192 KB na stację. Większy obraz zajmuje też kolejne stacje i wysuwa ich dyskietki. D1 przyjmuje obraz do 2 MB; powyżej 768 KB wysuwany jest też kartridż i kaseta, a włożenie ich później wysuwa obraz z D1 |
| `.XEX` | D1 – D4 | Do ok. 767 KB w D1, 575 KB w D2, 383 KB w D3, 191 KB w D4 |
| `.CAR`, `.ROM`, `.BIN` | CARTRIDGE | Pliki CAR z nagłówkiem i surowe obrazy (8 KB, 16 KB i inne rozmiary) |
| `.CAS` | CASSETTE | Do 256 KB; kasety turbo nie są obsługiwane |
| `.ROM`, `.BIN` | OS, BASIC | OS XL/XE 16 KB, OS 400/800 10 KB, BASIC 8 KB |

- Tylko system PAL (50 Hz); NTSC nie jest obsługiwany.
- Programy XEX, które ładują się pod adresy $0400–$047F lub $0700–$087F, nie zadziałają.

## 11. Wskazówki i problemy

- **Nowa dyskietka się nie ładuje:** zrób COLD START (pierwsza pozycja menu).
- **Gra nie działa z BASIC-iem:** ustaw BASIC na OFF.
- **Gra z dyskietki zatrzymuje się podczas ładowania:** ustaw DISK SPEED na 1X i zrób COLD START.
- **Brak obrazu na monitorze VGA po wybraniu RGB 15KHZ:** otwórz menu na ekranie HDMI (HDMI działa zawsze)
  albo wpisz `VIDEO=VGA` w `SETUP.CFG` na PC.
- **Nie słychać stacji dysków:** ustaw DISK SOUND na LOW albo HIGH (domyślnie jest OFF).
- **RGB przez SCART:** kabel VGA→SCART musi sam dawać napięcie na pinach 8 i 16 SCART.
- **Komunikat READ ERROR:** zrób zdjęcie ekranu z błędem (wiersze z liczbami, także wiersz `C8 …` pod komunikatem) i zgłoś je autorowi.
- **Po błędzie karty** (READ ERROR, SD CARD ERROR) rdzeń dla bezpieczeństwa nie zapisuje już ustawień na kartę
  aż do wyłączenia zasilania. Ustawienia działają, ale nie zostaną zapamiętane. Kod `C5` w komunikacie
  oznacza przekłamane dane (zakłócenia na linii karty).

## 12. Licencja i autorzy

- **Tylko do użytku niekomercyjnego.** Rdzenia nie wolno sprzedawać bez zgody Marka Watsona, autora logiki Atari.
- Możesz go przekazywać dalej za darmo razem z plikami licencji i kodem źródłowym albo informacją, skąd go pobrać.
- Rdzeń jest udostępniany bez żadnej gwarancji.
- **Autorzy:** logika Atari – Mark Watson i współtwórcy Atari800_MiSTer; VBXE – Wojciech Mostowski (oryginalna karta:
  Tomasz Piórek i Agnieszka Bartkowicz); kartridże – Matthias Reichl; procesor 6502 – Peter Wendrich;
  AltirraOS i Altirra BASIC – Avery Lee; opis płyty – projekt ZX Spectrum Next.
- Nowy kod projektu: GPL-3.0 lub nowsza. Pełne warunki: pliki `COPYRIGHT_NOTICE`, `LICENSE` i `LICENSES`
  (na karcie w katalogu `doc` rdzenia).
- Oryginalne ROM-y Atari i gry nie są dołączone. Używaj tylko plików, do których masz prawo.

---

# User manual (English)

## 1. Installation

1. Copy the `release/machines/AtariXE_VBXE2/` folder to the Next SD card as `SD:/machines/AtariXE_VBXE2/`.
2. Put games and programs (`.ATR`, `.XEX`, `.CAS`, `.CAR`, `.ROM`, `.BIN`) in `SD:/ATARI`
   (subfolders are allowed).
3. Optional: put your own Atari OS and BASIC files in `SD:/ATARI/ROMS`.
   Without them the core uses the built-in AltirraOS and Altirra BASIC.
4. Power on the Next while holding **C**, choose **Cores** and install the core "Atari XE VBXE 2".

**Update:** replace `core3.bit` on the card with the new one and install the core again (step 4). Copying the file alone is not enough.

The SD card must use the FAT32 file system. The TV or monitor must accept a 50 Hz picture (720×576).

## 2. Quick start

**Floppy disk (ATR):**
1. Press **DRIVE** (or **F12**, or START on the pad) to open the menu.
2. Select **D1**, press **ENTER** and choose an `.ATR` file.
3. Select **COLD START – FDD START** (the first menu item) and press **ENTER**.
   The Atari boots from the disk.

> After inserting a new disk in D1 you must always do a **COLD START**,
> otherwise the Atari will not start loading from it.

> **Writes to a disk do not reach the SD card.** A game can save to its disk, but the changes are kept only in
> the memory of the core. They are lost at power-off, on return to the Next, or when the ATR file is loaded again.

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

The menu has the sections START, DISK DRIVE, GAMEPADS, COMPUTER, PICTURE and EXIT. The cursor skips the
section headings.

| Item | Description |
|------|-------------|
| COLD START – FDD START | Atari cold start: boots the disk in D1 |
| D1 – D4 | Disk drives: choose an ATR or XEX file |
| CARTRIDGE | Choose a cartridge (CAR, ROM, BIN) |
| CASSETTE | Choose a CAS tape; LEFT/RIGHT: tape speed 1X / 2X / 4X |
| SD CARD | Card to read files from: 1 (external slot) or 2 (internal card) |
| DISK SPEED | Disk drive speed: 1X (default, like the original), 2X, 3X (see section 8) |
| DISK SOUND | Sound of a working disk drive: OFF (default), LOW – quiet, HIGH – loud (see section 8) |
| PAD MODE | Mega Drive pad buttons (see section 7) |
| DISABLE UP | ON: the direction pad gives no up while A or C is up (see section 7) |
| SWAP JOYS | Swap joystick ports 1 ↔ 2 |
| MACHINE | XL/XE or 400/800 |
| OS | Atari operating system: built-in (Altirra) or a file from `SD:/ATARI/ROMS` |
| BASIC | BASIC on or off (XL/XE only); ENTER: choose a BASIC file |
| MEMORY | Memory size (XL/XE 64K–1088K, 400/800 8K–52K) |
| CPU SPEED | CPU speed 1× – 16× |
| VBXE | VBXE graphics card: off / $D640 / $D740 |
| POKEY | Mono or stereo sound |
| SCANLINES | CRT-style scanline effect |
| VIDEO OUT | VGA connector: VGA 31KHZ (monitor) or RGB 15KHZ (TV via SCART) |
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

**Games with two or three buttons (Joy2B+)**

- Fire 2 and Fire 3 work like those of a Joy2B+ joystick, so games that support Joy2B+ detect them by themselves.
  Choose a mode other than STANDARD. In STANDARD mode games see the pad as an ordinary one-button joystick.
- A joystick with a second button on pin 9 works in the A=UP C=F2 and A=F3 C=F2 modes.
  After each cold start press that button once, so that the game can detect it.
- If a paddle game behaves strangely, choose STANDARD.
- For programmers: port 1 is `PADDLE(0)` (Fire 2) and `PADDLE(1)` (Fire 3), port 2 is `PADDLE(2)` and `PADDLE(3)`.
  A released button reads 1, a pressed one 228. A missing button also reads 228, so check first that the button exists:

```
10 IF PADDLE(0)<228 THEN FOUND=1
20 IF FOUND=1 AND PADDLE(0)=228 THEN ? "FIRE 2"
30 GOTO 10
```

## 8. Disk drive sound (DISK SOUND)

- **Short buzz:** the head moves to another track. The further it goes, the longer the sound.
- **Buzz and three knocks:** the head returns to track 0.
- **Silence:** reading more sectors of the same track, tape, cartridge, and while the menu is open.

It applies to drives D1–D4, including XEX programs. A change works at once, without a cold start,
and does not slow down loading.

### Faster loading (DISK SPEED)

- **1X:** the speed of a real drive and the best compatibility. **2X** and **3X** load roughly two and three times faster.
- It works with ATR and XEX files, also with the standard Atari OS. Programs with US Doubler support use the higher speed by themselves.
- Tapes have their own speed setting (the CASSETTE item).
- Some games with their own loader or copy protection need 1X.
- A change works at once; it is best made while nothing is loading. The transfer sound has a higher pitch then.

## 9. Settings

- Settings are saved automatically to `SD:/ATARI/SETUP.CFG` when the menu closes, and restored at the next start.
- After changing machine settings (e.g. memory, OS, BASIC) the Atari does a cold start when you close the menu.
- All menu options are saved: machine, memory, OS, BASIC file and on/off, VBXE, POKEY, CPU speed,
  scanlines, video output, disk sound and speed, joysticks, pad mode, DISABLE UP, tape speed, SD card and the last directories.
- `SETUP.CFG` is a plain text file that can be edited on a PC. After editing, the core rewrites it in its
  own format at the next change (comments are lost).

## 10. Supported files and limits

| File | Where | Limits |
|------|-------|--------|
| `.ATR` | D1 – D4 | 192 KB per drive. A larger image also takes the next drives and ejects their disks. D1 takes an image of up to 2 MB; above 768 KB the cartridge and the cassette are ejected too, and inserting one of them later ejects the image from D1 |
| `.XEX` | D1 – D4 | Up to about 767 KB in D1, 575 KB in D2, 383 KB in D3, 191 KB in D4 |
| `.CAR`, `.ROM`, `.BIN` | CARTRIDGE | CAR files with a header and raw images (8 KB, 16 KB and other sizes) |
| `.CAS` | CASSETTE | Up to 256 KB; turbo tapes are not supported |
| `.ROM`, `.BIN` | OS, BASIC | XL/XE OS 16 KB, 400/800 OS 10 KB, BASIC 8 KB |

- PAL (50 Hz) only; NTSC is not supported.
- XEX programs that load to $0400–$047F or $0700–$087F do not work.

## 11. Tips and troubleshooting

- **A new disk does not load:** do a COLD START (the first menu item).
- **A game does not work with BASIC:** set BASIC to OFF.
- **A disk game stops while loading:** set DISK SPEED to 1X and do a COLD START.
- **No picture on a VGA monitor after selecting RGB 15KHZ:** open the menu on the HDMI screen
  (HDMI always works), or write `VIDEO=VGA` in `SETUP.CFG` on a PC.
- **No disk drive sound:** set DISK SOUND to LOW or HIGH (the default is OFF).
- **RGB via SCART:** the VGA→SCART cable must supply the voltage on SCART pins 8 and 16 itself.
- **READ ERROR message:** take a photo of the error screen (the rows with numbers, including the `C8 …` row below the message) and report it to the author.
- **After a card error** (READ ERROR, SD CARD ERROR) the core, for safety, no longer writes settings to the card
  until power-off. Settings still work but are not remembered. Code `C5` in the message means
  corrupted data (noise on the card line).

## 12. Licence and authors

- **Non-commercial use only.** The core may not be sold without the permission of Mark Watson, author of the Atari logic.
- You may pass it on free of charge together with the licence files and the source code, or a note where to get it.
- The core comes without any warranty.
- **Authors:** Atari logic – Mark Watson and the Atari800_MiSTer contributors; VBXE – Wojciech Mostowski (original card:
  Tomasz Piórek and Agnieszka Bartkowicz); cartridges – Matthias Reichl; 6502 processor – Peter Wendrich;
  AltirraOS and Altirra BASIC – Avery Lee; board description – the ZX Spectrum Next project.
- New code of this project: GPL-3.0 or later. Full terms: the files `COPYRIGHT_NOTICE`, `LICENSE` and `LICENSES`
  (on the card in the `doc` folder of the core).
- Original Atari ROMs and games are not included. Use only files you are entitled to use.
