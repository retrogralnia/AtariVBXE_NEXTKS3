# Atari XL/XE + VBXE for the ZX Spectrum Next (Issue 5, 4 MB), v0.3

FPGA core of an Atari 800XL/130XE with the VBXE graphics card for the ZX Spectrum Next KS3
(Issue 5 board). Ready to use: copy `release/machines/AtariXE_VBXE2/` to
`SD:/machines/AtariXE_VBXE2/`.
User manual (English/Polish) with all keyboard shortcuts: [`MANUAL.md`](MANUAL.md).

## Sources / Credits

- **Atari800_MiSTer** - https://github.com/MiSTer-devel/Atari800_MiSTer
  Atari logic (6502, ANTIC, GTIA, POKEY/PokeyMax, PIA, cartridges, freezer, SIO handler) by
  Mark Watson and contributors, VBXE by Wojciech Mostowski, cartridge logic by Matthias Reichl,
  6502 core by Peter Wendrich (used for the Atari and as the OSD processor).
- **ZX Spectrum Next** - https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA (GPL-3.0):
  pin constraints and port list of the Issue 5 board.
- **AltirraOS and Altirra BASIC** by Avery Lee: built-in ROMs, all-permissive licence.
- **Written for this project:** Next platform layer (clocks, SRAM controller, HDMI with audio, VGA,
  keyboard, pads, multiboot), OSD controller, firmware with SD card and FAT32 driver, assembler,
  models and tests. How these parts were made: section 4 of `COPYRIGHT_NOTICE`.

## License

- Each file keeps the terms of its author - see `COPYRIGHT_NOTICE` for the full list.
- Mark Watson's Atari800 files: **non-commercial use only**; commercial use or sale (source,
  binary, derived works) needs his permission. This applies to the whole bitstream.
- VBXE (Wojciech Mostowski): please inform the author by e-mail when reusing it.
- Cartridge, freezer and PBI ROM logic (Matthias Reichl, Wojciech Mostowski): LGPL 2 or later (`LICENSES/LGPL-2.1.txt`).
- New code of this project: GPL-3.0 or later (`LICENSE`), with an additional permission to combine it with the
  Atari800 and Altirra files (section 4 of `COPYRIGHT_NOTICE`).
- What to do when you pass the core on: section 6 of `COPYRIGHT_NOTICE`.
- No original Atari ROMs are included. Use only ROM images you are entitled to use.

---

# Atari XL/XE + VBXE dla ZX Spectrum Next (Issue 5, 4 MB), v0.3 - opis po polsku

Rdzeń FPGA komputera Atari 800XL/130XE z kartą graficzną VBXE dla ZX Spectrum Next KS3
(płyta Issue 5: Artix-7 XC7A35T, SRAM 2M×16 = 4 MB).

Logika Atari (CPU, ANTIC, GTIA, POKEY/PokeyMax, PIA, VBXE, kartridże, freezer, SIO)
pochodzi z rdzenia MiSTer Atari800. Warstwa platformy (zegary, wideo HDMI/VGA, dźwięk,
klawiatura membranowa, OSD z obsługą karty SD/FAT32) jest napisana dla Nexta.
Funkcje procesora ARM MiSTera przejmuje drugi procesor 6502 (OSD).

## Funkcje

- Atari XL/XE (RAM od 64 KB do 1 MB: 130XE, 320K, 576K, 1088K) lub Atari 400/800 (RAM 8–52 KB), PAL.
- VBXE (nakładka, blitter, paleta) z 512 KB VRAM w zewnętrznym SRAM; rejestry pod $D640 lub $D740.
- POKEY stereo (PokeyMax). SID i PSG są opcjonalne, włącza się je generikami `G_SID`/`G_PSG`.
- AltirraOS (XL/XE i 400/800) i Altirra BASIC są wbudowane, więc do startu nie trzeba żadnych plików ROM.
  Inne systemy (OS XL/XE 16 KB, OS 400/800 10 KB) i BASIC (8 KB) można wczytać z karty SD.
- Ustawienia zapisywane na karcie w `SD:/ATARI/SETUP.CFG`.
- Stacje D1–D4: obraz ATR ładowany do SRAM (192 KB na stację; większy obraz zajmuje sloty kolejnych stacji, które są wtedy wysuwane; D1 przyjmuje obraz do 2 MB, a powyżej 768 KB wysuwany jest też kartridż i kaseta), emulacja SIO (odczyt, zapis, status, PERCOM, format).
- Pliki XEX: wirtualna dyskietka z loaderem w sektorach rozruchowych (w D1 od razu zimny start bez BASIC-a).
- Kasety CAS (standard 600 baud / FSK): odtwarzane przez `tape_handler`, silnik sterowany przez Atari,
  prędkość 1x/2x/4x, dźwięk taśmy w głośniku.
- Kartridże CAR (z nagłówkiem, typy z Atari800) i surowe ROM/BIN (8/16 KB i inne rozmiary).
- Wyjście HDMI 720×576p50 z dźwiękiem oraz VGA (31 kHz albo telewizyjne RGB 15 kHz z synchronizacją
  kompozytową, np. do SCART), opcjonalne scanlines.
- Klawiatura membranowa Nexta, klawiatura PS/2, dwa joysticki lub pady Sega Mega Drive (3/6 przycisków):
  Fire 2/3 jak w standardzie Joy2B+ (przez linie paddli: `PADDLE(0)`/`PADDLE(1)` dla portu 1,
  `PADDLE(2)`/`PADDLE(3)` dla portu 2; puszczony = 1, wciśnięty = 228,
  brak przycisku = 228), więc gry same wykrywają przyciski; START pada otwiera menu.

## Instalacja

1. Skopiuj gotowy katalog `release/machines/AtariXE_VBXE2/` (albo zbudowany samodzielnie, niżej:
   `build/sd/machines/AtariXE_VBXE2/`) na kartę SD Nexta jako `machines/AtariXE_VBXE2/`
   (pliki `core3.bit`, `core.cfg`, `core.nxi` - obrazek na liście rdzeni, katalog `altirra/`, katalog `doc/` z instrukcją i licencjami).
2. Obrazy dyskietek (`.ATR`), programy (`.XEX`), kasety (`.CAS`) i kartridże (`.CAR`, `.ROM`, `.BIN`) umieść w katalogu `SD:/ATARI`
   (bez niego OSD pokazuje katalog główny). Podkatalogi są obsługiwane. Lista plików pokazuje
   długie nazwy (do 30 znaków, znaki spoza ASCII jako `?`), posortowane: najpierw katalogi, potem pliki.
   Każdy rodzaj listy (dyskietki/XEX, kartridże, kasety, ROM-y) pamięta swój katalog i pozycję kursora;
   katalogi są też zapisywane w `SETUP.CFG` (`DIRDISK`, `DIRCART`, `DIRCAS` dla karty 1,
   `DIRDISK2`, `DIRCART2`, `DIRCAS2` dla karty 2, `DIRROM` / `DIRROM2` dla list ROM-ów).
   Pliki ROM systemu i BASIC-a (`.ROM`, `.BIN`) umieść w `SD:/ATARI/ROMS`.
3. Na Nexcie: przytrzymaj klawisz C podczas startu i zainstaluj rdzeń z menu „Cores”.

## Obsługa

Prosta instrukcja obsługi (PL/EN) ze wszystkimi skrótami klawiszowymi: [`MANUAL.md`](MANUAL.md).

| Klawisz / przycisk | Funkcja |
|--------------------|---------|
| DRIVE, F12 lub START pada MD | Otwiera i zamyka menu OSD (Atari stoi i milczy, dopóki menu jest otwarte) |
| NMI lub F9 | Ciepły restart (klawisz RESET Atari) |
| RESET (krótko) lub F10 | Zimny start Atari |
| RESET (dłużej niż 2 s) | Powrót do rdzenia ZX Next |
| CAPS+SYM+1/2/3 | START / SELECT / OPTION |
| CAPS+SPACE | BREAK |
| CAPS+0 | DELETE |
| CAPS+1 | ESC |
| CAPS+2 | CAPS |
| CAPS+3 | TAB |
| CAPS+4 | Inverse |
| CAPS+9 | HELP |
| CAPS+5/6/7/8 | Kursory (CTRL + - = + *) |
| EXTEND | CTRL |

Menu OSD (sekcje START, DISK DRIVE, GAMEPADS, COMPUTER, PICTURE, EXIT; kursor pomija nagłówki):
- COLD START – FDD START (pierwsza pozycja): zimny start Atari; po włożeniu nowej dyskietki do D1
  trzeba go użyć, żeby Atari się z niej uruchomiło;
- D1–D4: wybór obrazu ATR lub programu XEX (`<eject>` wysuwa dyskietkę); XEX w D1 uruchamia się od razu;
- CARTRIDGE: wybór kartridża;
- CASSETTE: ENTER wybiera plik CAS, potem ENTER = boot z kasety (zimny start z START+SPACE, bez BASIC-a),
  BREAK = tylko włóż kasetę (do `CLOAD` / `RUN "C:"`); ponowny wybór pliku przewija taśmę;
  LEFT/RIGHT = prędkość taśmy 1X/2X/4X;
- SD CARD: 1 / 2 – karta, z której czytane są wszystkie listy plików (dyskietki/XEX, kartridże,
  kasety, OS/BASIC) (karta 1 = CS0 = gniazdo zewnętrzne, karta 2 = CS1 = karta wewnętrzna KS3;
  gdy wybranej karty nie ma, używana jest druga). Każda karta pamięta swoje katalogi list.
  Plik OS/BASIC pamięta swoją kartę (`OS=2:/ATARI/ROMS/...`) i przy starcie jest z niej ładowany.
  `SETUP.CFG` jest zawsze na karcie znalezionej przy starcie (zwykle 1);
  wybór zapisywany jako `SDCARD=1/2`;
- DISK SPEED: 1X / 2X / 3X – prędkość stacji D1–D4 (19200 / 39000 / 59000 bodów; domyślnie 1X, zapis `DISKSPEED=1X/2X/3X`,
  rejestr `$D036`). Gdy program ustawi standardowy dzielnik $28, POKEY używa 16 albo 8, więc przyspiesza także zwykły OS.
  Przy 2X i 3X stacja odpowiada też na komendę `$3F` (US Doubler) i nadaje z prędkością, z jaką przyszła komenda;
- DISK SOUND: OFF / LOW / HIGH – syntezowany dźwięk stacji (kroki głowicy, stuknięcia przy powrocie na ścieżkę 0) przy dostępie do D1–D4
  (domyślnie OFF; zapis `DISKSOUND=OFF/LOW/HIGH`, bity 7:6 CFG2);
- PAD MODE (pady Mega Drive, B = Fire 1 zawsze): STANDARD (A i C nieużywane),
  A=UP C=F2 (A = kierunek w górę, C = Fire 2), A=F3 C=F2 (A = Fire 3, C = Fire 2),
  C=UP A=F2 (C = kierunek w górę, A = Fire 2); zapis `PADMODE=STD/UP/FIRE3/CUP`;
  joystick z drugim przyciskiem na pinie 9 daje Fire 2 w trybach A=UP i A=F3 (gry widzą go po pierwszym wciśnięciu),
  a w trybie C=UP – kierunek w górę;
- DISABLE UP: ON = w trybach A=UP i C=UP krzyżak pada nie daje kierunku w górę, tylko przycisk (domyślnie OFF;
  zapis `DISABLEUP=ON/OFF`, bit 5 CFG2);
- SWAP JOYS;
- MACHINE: XL/XE lub 400/800 (zmiana ustawia domyślną pamięć: 128K lub 48K);
- OS: ENTER wybiera plik systemu z `SD:/ATARI/ROMS` dla wybranej maszyny (XL/XE: 16 KB, 400/800: 10 KB);
  `<BUILT-IN>` przywraca wbudowany AltirraOS;
- BASIC (tylko XL/XE): LEFT/RIGHT włącza lub wyłącza, ENTER wybiera plik BASIC-a (8 KB) albo `<BUILT-IN>`;
- MEMORY: rozmiar pamięci (XL/XE: 64K–1088K, 400/800: 8K–52K);
- CPU SPEED: 1×–16×;
- VBXE: wyłączone / $D640 / $D740;
- POKEY: mono / stereo;
- SCANLINES;
- VIDEO OUT: złącze VGA – VGA 31KHZ (720×576, 50 Hz, jak HDMI) albo RGB 15KHZ (telewizyjne RGB,
  15,6 kHz / 50 Hz, 312 linii jak w Atari; na pinie HSYNC synchronizacja kompozytowa, na pinie VSYNC
  synchronizacja pionowa, poziomy RGB 0,7 V). Kabel VGA→SCART musi sam dać napięcie przełączające
  (pin 8) i blanking RGB (pin 16). HDMI zawsze zostaje 31 kHz, więc przy złym wyborze menu jest dalej
  widoczne na HDMI; można też wpisać `VIDEO=VGA` w `SETUP.CFG`. Zapis jako `VIDEO=VGA/RGB`;
- EXIT TO NEXT.

Zmiana ustawień powoduje zimny start po zamknięciu menu. Przy wybranym BASIC-u Atari startuje
z BASIC-iem (w przeciwnym razie z wciśniętym OPTION). Menu ma 22 pozycje i przewija się.

Ustawienia (maszyna, pamięć, pliki OS/BASIC, VBXE, POKEY, prędkość CPU, scanlines, wyjście VGA, joysticki,
tryb pada, prędkość taśmy) są zapisywane po zamknięciu menu do `SD:/ATARI/SETUP.CFG` i wczytywane przy
starcie rdzenia. Brakujący plik OSD zakłada sam. To zwykły plik tekstowy `KLUCZ=WARTOŚĆ`
(np. `OS=1:/ATARI/ROMS/ATARIO~1.ROM`, `OS800=BUILTIN`; `1:` / `2:` = karta, wpis bez numeru
karty dotyczy karty z `SETUP.CFG`); można go edytować na PC. Plik krótszy niż
512 bajtów (np. po edycji na PC) przy pierwszej zmianie jest nadpisywany pełnym plikiem 512 bajtów
(komentarze i nieznane klucze znikają; pusty plik 0 bajtów nie jest zapisywany). Pliki OS/BASIC są zapamiętywane z katalogiem
(nazwy 8.3) i przy starcie wczytywane z tego samego miejsca; wbudowany ROM (Altirra) wraca tylko
wtedy, gdy pliku już nie ma. Wpis bez katalogu (np. `OS=ATARIOSB.ROM`) jest szukany w
`SD:/ATARI/ROMS`, a potem w `SD:/ATARI`. Menu pokazuje długą nazwę pliku ROM (tyle, ile mieści się
w wierszu).

## Budowanie

Wymagany jest Vivado (testowane skrypty: tryb non-project) oraz Python 3.

```
scripts\build.bat                       (Windows; generiki w cudzysłowie: "G_X0=162")
vivado -mode batch -source scripts/build.tcl [-tclargs NAZWA=wartość ...]   (generiki topu)
```

`build.tcl` najpierw asembluje firmware OSD (`tools/osd/build_fw.py`), który generuje
`rtl/osd/osd_rom_pkg.vhd` i `rtl/osd/boot_rom_pkg.vhd`. Wynik: `build/core.bit` i
`build/sd/machines/AtariXE_VBXE2/core3.bit`. Sprawdź `build/reports/timing.rpt`
(WNS ≥ 0).

## Testy (bez sprzętu)

- `python tools/osd/test_a8.py`: firmware OSD w modelu systemu (CPU 6502 + rejestry I/O +
  karta SD z FAT32 + SIO). Testuje kopiowanie ROM, menu, ładowanie ATR/CAR/XEX/CAS, odczyt i zapis
  sektorów, status oraz PERCOM.
- `python tools/osd/test_a8_romcfg.py`: pliki OS/BASIC z katalogiem w `SETUP.CFG`, długie nazwy w menu, brak pliku → Altirra.
- `python tools/osd/test_a8_crc.py`: CRC16 każdego odczytanego sektora (przekłamany bit → ponowny odczyt,
  stałe błędy → READ ERROR z TK `C5`) i ochrona karty: po błędzie odczytu `SETUP.CFG` nie jest
  zapisywany do wyłączenia zasilania, a zapis trafia tylko do sektora, który wciąż jest `SETUP.CFG`.
- `python tools/osd/test_a8_sd2.py`: przełączanie SD CARD 1/2, osobne katalogi każdej karty, `SETUP.CFG`
  na karcie 1, brak karty 1 lub 2, karta wracająca do stanu idle (ponowna inicjalizacja).
- `python tools/osd/test_a8_big.py`: duże obrazy (XEX 730 KB, ATR 360 KB) w kilku slotach, wysuwanie stacji.
- `python tools/osd/test_a8_huge.py`: obrazy od 768 KB do 2 MB w D1: zawartość, sektory na granicach, zapis, PERCOM, wysuwanie kartridża, kasety i stacji.
- `python tools/osd/test_a8_dir.py`: zapamiętywane katalogi list i ich zapis w `SETUP.CFG`.
- `python tools/osd/test_a8_pad.py`: START pada, tryby PAD MODE, `PADMODE` w `SETUP.CFG`, pozycja
  VIDEO OUT (bit 4 CFG2, `VIDEO=VGA/RGB`).
- `python tools/osd/test_a8_lfn.py`: długie nazwy (VFAT) i sortowanie listy plików.
- `python tools/osd/test_a8_rom.py`: pliki OS/BASIC, tryb 400/800, przewijane menu, `SETUP.CFG`
  (założenie, zapis, odczyt po ponownym starcie, ręcznie edytowany plik).
- `python tools/osd/test_a8_fat.py`: zapis FAT32 (zakładanie `SETUP.CFG`): rozmiary klastra, fragmentacja,
  pełna karta, przerwanie po każdym zapisie sektora, błędy odczytu, karty SDSC i SDHC, duże katalogi.
- `python tools/osd/test_tools.py`: asembler, model 6502, model karty SD i systemu.
- `sh sim/ghdl_build.sh tb_atari_boot tb_sram_tdm tb_mdpad tb_video15 tb_spicrc` (GHDL 4+ w PATH albo `GHDL_HOME`, z katalogu głównego):
  - `tb_video15`: tor RGB 15 kHz (okres HSYNC 1824 taktów, odwrócone impulsy w czasie VSYNC,
    312 linii, obraz = linia n−1), a po przełączeniu znów 31 kHz;
  - `tb_spicrc`: CRC16 odbieranych bitów w `spi_master` (dobry blok → 0, przekłamany bit → ≠ 0);
  - `tb_mdpad`: skaner złączy joysticków z modelem pada MD 3/6 przycisków i zwykłego joysticka;
  - `tb_sram_tdm`: kontroler SRAM z modelem IS61WV204816 (czasy dostępu);
  - `tb_tmds`, `tb_hdmi`, `tb_hdmi_resampler`: kodowanie TMDS, cały strumień HDMI z dźwiękiem dekodowany
    z pinów według HDMI 1.3a, pasmo i tłumienie resamplera 48 kHz (kilka minut);
  - `tb_sram_tdm_stress`, `tb_sd_card`, `tb_unisim_stub`: kontroler SRAM pod obciążeniem i modele do symulacji;
  - `tb_padmode`: przyciski pada we wszystkich trybach PAD MODE i DISABLE UP;
  - `tb_joy2b`: Fire 2/3 widziane przez POKEY (wartości POT, ALLPOT, zwykły i szybki pomiar, wykrywanie Joy2B+);
  - `tb_drive_sound`: dźwięk stacji dysków (kroki, ścieżka 0, poziomy; zapisuje próbki do odsłuchu);
  - `tb_siospeed`: transmisja POKEY – stacja przy każdej prędkości DISK SPEED i w trybie US Doubler;
  - `tb_atari_disk`: AltirraOS startuje z dyskietki przy wybranej prędkości (najpierw `python sim/mk_disk_rom.py`; `-gG_FAST=0/16/8`);
  - `tb_audio_mute`: wyciszanie dźwięku na czas otwartego menu;
  - `tb_osd_boot`: procesor OSD z prawdziwym firmware, SRAM i kartą SD, bez Atari i obrazu: start, menu, lista plików,
    wczytanie ATR (ok. 10 minut; obraz karty: `python sim/mk_sd_image.py build/sim/fat32.img`);
  - `tb_atari_boot`: cały top z modelami SRAM i karty SD; start Altirry i zrzut klatek
    obrazu do `build/sim/frame*.ppm`.

## Struktura

```
rtl/top        atari_next_top_issue5 (piny Issue 5), atari_next_core (rdzeń Atari + SRAM + SIO)
rtl/a8core     logika Atari z MiSTera (zmiany oznaczone "-- NEXT:")
rtl/sioemu     sio_handler (UART SIO dla firmware OSD)
rtl/platform   zegary, kontroler SRAM, wideo/HDMI, audio, klawiatura
rtl/osd        kontroler OSD (6502), firmware i boot ROM (generowane)
tools/osd      asembler, firmware osd_a8.asm, model systemu i testy
docs           MEMORY_MAP.md
```

## Ograniczenia i plany

- Tylko PAL (NTSC później).
- Brak zapisu obrazów ATR z powrotem na kartę SD: zapisy trafiają do kopii w SRAM.
- Loader XEX zajmuje $0700-$087F i bufor $0400-$047F: programy ładujące się w te obszary nie wczytają się.
  Maksymalny rozmiar XEX: ok. 767 KB w D1 (zajmuje wtedy sloty D2–D4), 575 KB w D2, 383 KB w D3, 191 KB w D4.
- Kasety turbo (chunki PWM: Turbo 2000/KSO, Turbo D, Blizzard...) jeszcze nieobsługiwane. CAS do 256 KB.
- OS 16 KB w trybie 400/800 (wariant „OS 800 16K” MiSTera) nie jest obsługiwany.
- Okno obrazu (generiki `G_X0`, `G_OY_VS`) może wymagać dostrojenia na sprzęcie.

## Licencje

Zobacz sekcję *License* na początku i `COPYRIGHT_NOTICE`. Nowy kod projektu: GPL-3.0 lub nowsza (`LICENSE`)
z dodatkową zgodą na łączenie z plikami Atari800 i Altirry. Obsługa kartridży, freezera i PBI ROM: LGPL 2 lub nowsza. Część plików Atari (Mark Watson) jest przeznaczona wyłącznie do użytku
niekomercyjnego. Autor VBXE (Wojciech Mostowski) prosi o informację e-mailem o każdym ponownym
wykorzystaniu. AltirraOS i Altirra BASIC (Avery Lee) mają licencję all-permissive. Oryginalne ROM-y
Atari nie są dołączone.
