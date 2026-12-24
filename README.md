# PC1 AGI Loader

[English version](#pc1-agi-loader--english-version)

Loader custom per giochi Sierra AGI progettato per Olivetti Prodest PC1.

Il progetto consente di utilizzare l’interprete AGI in modalità video a 16 colori sul PC1, sia tramite uscita composita DIN verso TV, sia tramite monitor CGA/RGB, integrando anche una patch font runtime per correggere la resa dei caratteri in modalità grafica estesa.

---

## Obiettivo del progetto

L’Olivetti PC1 dispone di capacità video superiori alla CGA standard. In particolare, il sistema può lavorare con modalità a 16 colori, ma il comportamento cambia a seconda dell’uscita utilizzata:

- su uscita composita DIN verso TV è possibile ottenere una resa a 16 colori scelti da una palette di 512 tramite configurazione dedicata della modalità video;
- su monitor CGA/RGB solo i 16 colori base risultano disponibili e con un mapping fisso, non direttamente correggibile tramite semplice impostazione della palette.

L’interprete AGI Sierra nasce invece per hardware CGA standard e non conosce direttamente queste modalità estese del PC1.

Il loader nasce quindi con tre obiettivi principali:

- attivare e gestire la modalità 16 colori su uscita composita;
- attivare e correggere la modalità 16 colori su monitor CGA/RGB tramite remapping software;
- sostituire il font originale AGI con un font custom compatibile con la modalità grafica estesa.

---

## Architettura generale

Il progetto si basa su due componenti:

- `AGILOAD.COM`  
  loader DOS che avvia il gioco, installa gli hook necessari e applica le patch runtime;

- `CGA_GRAF.OVL` modificato  
  overlay grafico AGI patchato per delegare l’inizializzazione video al loader tramite `INT 60h`.

La pipeline generale diventa:

```text
AGI
  ↓
CGA_GRAF.OVL modificato
  ↓
INT 60h
  ↓
AGILOAD.COM
  ↓
inizializzazione video / patch colore / patch font
  ↓
gioco AGI
```

## Hook INT 60h

La versione modificata di CGA_GRAF.OVL sostituisce la routine originale di inizializzazione video con una chiamata a INT 60h.

In questo modo, ogni volta che AGI inizializza o reinizializza il video, il controllo passa al loader.

Il loader usa questo interrupt per:

selezionare la modalità video scelta dall’utente;
configurare la modalità 16 colori;
applicare le tabelle colore corrette;
mantenere il comportamento coerente durante eventuali cambi modalità effettuati dal gioco (ad esempio visualizzando l'inventario oppure premendo ctrl+r durante il gioco).

Le modalità gestite sono:

Default AGI video mode;
16-color Monitor mode;
16-color TV mode.

## Attivazione della modalità 16 colori

La modalità estesa del PC1 viene configurata tramite scrittura diretta sulle porte video.

Le porte coinvolte sono:

3DDh
porta di controllo/latch usata per inizializzare la sequenza SCGA (nome non ufficiale della modalita' video a 16 colori del pc1);
3DEh
porta dati utilizzata per inviare la sequenza dei registri SCGA;
3D8h
registro di controllo video CGA/PC1;
3D9h
registro colore/palette CGA.

Il loader contiene tabelle di configurazione SCGA che vengono inviate byte per byte alle porte 3DDh e 3DEh.

Successivamente, a seconda della modalità scelta, vengono impostati i registri 3D8h e 3D9h per ottenere il comportamento video desiderato.

## Modalità TV / composita

La modalità TV utilizza l’uscita composita DIN del PC1.

In questa modalità il colore è determinato dal comportamento composito del segnale video e dalla sequenza SCGA impostata dal loader.

Il flusso è:

il loader carica la tabella SCGA specifica per la modalità TV;
programma le porte 3DDh e 3DEh;
imposta i registri video tramite 3D8h e 3D9h;
forza il percorso AGI corretto tramite la routine intercettata da INT 60h.

Questa modalità consente di ottenere una resa stabile a 16 colori su TV tramite uscita composita.

## Modalità Monitor / RGB

Su monitor CGA/RGB il comportamento è diverso.

La modalità 16 colori viene attivata a livello hardware, ma i colori mostrati dal monitor seguono un mapping fisso. Per questo motivo non è sufficiente impostare una palette tramite registri.

In questa modalità il loader deve intervenire sulle tabelle colore interne di AGI.

AGI utilizza due pipeline distinte:

Picture / fondali

Le picture utilizzano una tabella a:

DS:1D2C

Questa tabella contiene il mapping dei colori dei fondali.
La struttura è composta da 16 entry, una per ogni colore logico AGI.

Il mapping delle picture non usa direttamente XLAT, ma routine dedicate che leggono questa tabella e producono i valori usati dal rendering.

View / sprite

Le view, cioè ego e oggetti animati, utilizzano una tabella a:

DS:1D5C

Questa tabella viene usata tramite istruzione XLAT.

Il flusso è:
```text
colore logico AGI
  ↓
XLAT
  ↓
valore hardware / packed value
```
Remapping runtime

In modalità monitor il loader sovrascrive a runtime entrambe le tabelle:

DS:1D2C per i fondali;
DS:1D5C per le view.

Questo consente di riallineare i colori logici AGI ai 16 colori fisici mostrati dal monitor CGA/RGB.

## Patch font integrata

La patch font non carica un nuovo font BIOS in modo standard. In modalità grafica CGA, AGI gestisce il disegno dei caratteri tramite proprie routine e non tramite un font BIOS programmabile come accade su hardware EGA/VGA.

Per questo il loader installa un hook su `INT 10h` e intercetta solo le chiamate rilevanti usate da AGI in modalità video `04h`.

La patch controlla prima la modalità video leggendo il BIOS Data Area:

0040:0049

e interviene solo se il valore è 04h.

Chiamate intercettate

La patch intercetta in particolare:

INT 10h / AH=03h
INT 10h / AH=09h

Tutte le altre chiamate vengono inoltrate al vecchio handler INT 10h.

Salvataggio del carattere

Quando intercetta:

AH=03h

il loader salva il valore di AL nella variabile interna:

last_char

Questo valore rappresenta il carattere AGI che dovrà essere ridisegnato usando il font custom.

Sostituzione del glifo

Quando intercetta:

AH=09h

la patch verifica il valore di AL.

Se AL è diverso da 80h, il loader:

forza AL = 80h;
usa last_char come indice nel font custom;
calcola l’offset del glifo:
last_char * 8
copia gli 8 byte del glifo custom nella memoria AGI a:
DS:0E9E
passa poi il controllo al vecchio handler INT 10h.

In pratica, AGI continua a disegnare il carattere 80h, ma prima della chiamata al vecchio handler il loader ha sostituito in memoria il bitmap associato a quel carattere con il glifo custom corrispondente al carattere reale salvato in last_char.

Il carattere 80h viene quindi usato come carattere “contenitore” per il glifo custom appena copiato.

Testo invertito

Se invece AL è già 80h, la patch segue un percorso speciale.

In questo caso copia comunque il glifo associato a last_char, ma byte per byte esegue:

not al

prima di scriverlo in DS:0E9E.

Questo produce una versione invertita del glifo, necessaria per preservare il comportamento del testo invertito usato da AGI.

Struttura del font custom

Il font, disegnato dal mio amico Davide Ottonelli, integrato nel loader, è composto da:

256 caratteri
8 byte per carattere
2048 byte totali

Ogni carattere è una bitmap 8x8.

Il font è stato disegnato con un numero di pixel orizzontali pari per evitare distorsioni nella modalità grafica a 16 colori del PC1.

La patch font è dichiarata compatibile con tutte le versioni di AGI. Il loader completo e le patch video qui distribuite sono specifici per l’interprete AGI 2.917.



## Memory / Offsets Reference

Offset principali individuati durante il reverse engineering:

DS:1128h

Flag modalità video usato da AGI per distinguere i rami monitor/composito.

DS:1D2C

Tabella colore delle picture/fondali.

DS:1D5C

Tabella colore delle view/sprite, usata tramite XLAT.

DS:0E9E

Area in cui viene copiato temporaneamente il glifo custom usato dalla patch font.

INT 60h

Interrupt custom usato per delegare al loader l’inizializzazione video.

INT 10h

Interrupt BIOS video intercettato dalla patch font.

Utilizzo

## Per usare il loader:

copiare il file modificato:
CGA_GRAF.OVL

nella directory del gioco, sovrascrivendo quello originale;

copiare nella stessa directory:
AGILOAD.COM
avviare:
AGILOAD.COM
selezionare la modalità desiderata dal menu:
A - Default AGI video mode
B - 16-color Monitor mode
C - 16-color TV mode

quando richiesto, scegliere se applicare la patch font:
Y - enable font patch
N - use original font

Conservare una copia dell’overlay originale prima di sostituirlo.

## Stato del progetto

Funzionalità operative:

modalità TV/composita a 16 colori;
modalità monitor/RGB a 16 colori con remapping software;
patch font integrata;
esecuzione tramite loader unico;
nessun TSR esterno richiesto.

## Limitazioni note
la compatibilità dichiarata della sola patch font non implica la compatibilità del loader completo: questa versione richiede AGI 2.917;
il comportamento video differisce tra DOSBox e hardware reale;
la resa cromatica finale dipende dal tipo di uscita video e dal monitor utilizzato;
il file CGA_GRAF.OVL deve essere sostituito con la versione modificata.

## Note

Il progetto è stato sviluppato e testato su hardware reale Olivetti PC1.

L’obiettivo non è modificare la logica dei giochi AGI, ma adattare il layer video alle caratteristiche specifiche del PC1.

## Licenza e crediti

Il codice originale del loader e la documentazione di **Massimiliano Pascuzzi**, nonché il font personalizzato integrato di **Davide Ottonelli**, sono distribuiti con licenza [MIT](LICENSE).

L'overlay Sierra modificato `CGA_GRAF.OVL` è un componente separato di terze parti e non è coperto dalla licenza MIT. Consultare le [note sui componenti di terze parti](THIRD_PARTY_NOTICES.md) per attribuzione e ambito della licenza. La MIT non concede diritti sul software originale Sierra o sui marchi.

Il progetto è indipendente e non è affiliato né approvato da Olivetti, Yamaha o Sierra On-Line. I marchi di terze parti appartengono ai rispettivi titolari.

---

# PC1 AGI Loader — English version

Custom loader for Sierra AGI games, designed for the Olivetti Prodest PC1.

The project allows the AGI interpreter to run in 16-color video modes on the PC1, through either the DIN composite TV output or a CGA/RGB monitor. It also integrates a runtime font patch to improve character rendering in the extended graphics mode.

---

## Project goals

The Olivetti PC1 provides video capabilities beyond standard CGA. In particular, it can operate in 16-color modes, but its behavior depends on the output used:

- With the DIN composite TV output, a dedicated video mode configuration makes it possible to display 16 colors selected from a palette of 512.
- With a CGA/RGB monitor, only the 16 basic colors are available, with a fixed mapping that cannot be corrected simply by setting the palette.

Sierra's AGI interpreter was designed for standard CGA hardware and does not directly support these extended PC1 modes.

The loader was therefore developed with three main objectives:

- Enable and manage the 16-color mode through the composite output.
- Enable and correct the 16-color mode on CGA/RGB monitors through software color remapping.
- Replace the original AGI font with a custom font compatible with the extended graphics mode.

---

## General architecture

The project consists of two components:

- `AGILOAD.COM`: a DOS loader that launches the game, installs the necessary hooks and applies runtime patches.
- Modified `CGA_GRAF.OVL`: an AGI graphics overlay patched to delegate video initialization to the loader through `INT 60h`.

The overall pipeline is:

```text
AGI
  ↓
Modified CGA_GRAF.OVL
  ↓
INT 60h
  ↓
AGILOAD.COM
  ↓
Video initialization / color patch / font patch
  ↓
AGI game
```

## INT 60h hook

The modified version of `CGA_GRAF.OVL` replaces the original video initialization routine with a call to `INT 60h`.

Whenever AGI initializes or reinitializes the video system, control is therefore passed to the loader.

The loader uses this interrupt to:

- Select the video mode chosen by the user.
- Configure the 16-color mode.
- Apply the correct color tables.
- Maintain consistent behavior when the game changes video modes, for example when displaying the inventory or pressing Ctrl+R during gameplay.

The supported modes are:

- Default AGI video mode.
- 16-color Monitor mode.
- 16-color TV mode.

## Enabling the 16-color mode

The extended PC1 mode is configured by writing directly to the video I/O ports.

The relevant ports are:

| Port | Function |
| --- | --- |
| `3DDh` | Control/latch port used to initialize the SCGA sequence (SCGA is an unofficial name for the PC1's 16-color video mode). |
| `3DEh` | Data port used to send the SCGA register sequence. |
| `3D8h` | CGA/PC1 video control register. |
| `3D9h` | CGA color/palette register. |

The loader contains SCGA configuration tables that are sent byte by byte to ports `3DDh` and `3DEh`.

Depending on the selected mode, the `3D8h` and `3D9h` registers are then configured to achieve the desired video behavior.

## TV / composite mode

TV mode uses the PC1's DIN composite output.

In this mode, the colors are determined by the composite video signal and by the SCGA sequence configured by the loader.

The process is as follows:

1. The loader loads the SCGA table specific to TV mode.
2. It programs ports `3DDh` and `3DEh`.
3. It configures the video registers through ports `3D8h` and `3D9h`.
4. It forces the correct AGI execution path through the routine intercepted by `INT 60h`.

This mode provides stable 16-color rendering on a TV through the composite output.

## Monitor / RGB mode

CGA/RGB monitors behave differently.

The 16-color mode is enabled at the hardware level, but the colors displayed by the monitor follow a fixed mapping. Simply configuring a palette through the registers is therefore insufficient.

In this mode, the loader must modify AGI's internal color tables.

AGI uses two separate rendering pipelines:

### Picture / backgrounds

Pictures use a table at:

```text
DS:1D2C
```

This table contains the background color mapping. It consists of 16 entries, one for each logical AGI color.

Picture color mapping does not use `XLAT` directly. Instead, dedicated routines read this table and produce the values used for rendering.

### View / sprites

Views, including the ego character and animated objects, use a table at:

```text
DS:1D5C
```

This table is accessed through the `XLAT` instruction.

The process is:

```text
Logical AGI color
  ↓
XLAT
  ↓
Hardware value / packed value
```

### Runtime remapping

In monitor mode, the loader overwrites both tables at runtime:

- `DS:1D2C` for backgrounds.
- `DS:1D5C` for views.

This aligns AGI's logical colors with the 16 physical colors displayed by a CGA/RGB monitor.

## Integrated font patch

The font patch does not load a new BIOS font in the conventional way. In CGA graphics mode, AGI handles character drawing through its own routines rather than through a programmable BIOS font, as on EGA/VGA hardware.

The loader therefore installs an `INT 10h` hook and intercepts only the relevant calls used by AGI in video mode `04h`.

The patch first checks the video mode by reading the BIOS Data Area at:

```text
0040:0049
```

It intervenes only if the value is `04h`.

### Intercepted calls

The patch intercepts in particular:

- `INT 10h / AH=03h`
- `INT 10h / AH=09h`

All other calls are forwarded to the original `INT 10h` handler.

### Saving the character

When the loader intercepts `AH=03h`, it stores the value of `AL` in the internal variable:

```text
last_char
```

This value represents the AGI character to be redrawn using the custom font.

### Glyph replacement

When the patch intercepts `AH=09h`, it checks the value of `AL`.

If `AL` is not `80h`, the loader:

1. Forces `AL = 80h`.
2. Uses `last_char` as an index into the custom font.
3. Calculates the glyph offset: `last_char * 8`.
4. Copies the eight bytes of the custom glyph into AGI memory at `DS:0E9E`.
5. Passes control to the original `INT 10h` handler.

In practice, AGI continues to draw character `80h`, but before calling the original handler, the loader has replaced the bitmap associated with that character in memory with the custom glyph for the actual character stored in `last_char`.

Character `80h` is thus used as a container for the custom glyph that has just been copied.

### Inverted text

If `AL` is already `80h`, the patch follows a special path.

It still copies the glyph associated with `last_char`, but performs the following instruction on each byte:

```asm
not al
```

before writing it to `DS:0E9E`.

This creates an inverted version of the glyph, preserving AGI's inverted-text behavior.

### Custom font structure

The font, designed by my friend **Davide Ottonelli** and embedded in the loader, consists of:

- 256 characters.
- 8 bytes per character.
- 2,048 bytes in total.

Each character is an 8×8 bitmap.

The font was designed with an even number of horizontal pixels to avoid distortion in the PC1's 16-color graphics mode.

The standalone font patch is reported to be compatible with all AGI versions. The complete loader and the video patches distributed here are specific to AGI interpreter version **2.917**.

## Memory / offsets reference

Main offsets identified during reverse engineering:

| Address or interrupt | Purpose |
| --- | --- |
| `DS:1128h` | Video mode flag used by AGI to distinguish the monitor and composite paths. |
| `DS:1D2C` | Picture/background color table. |
| `DS:1D5C` | View/sprite color table, accessed using `XLAT`. |
| `DS:0E9E` | Area where the custom glyph used by the font patch is temporarily copied. |
| `INT 60h` | Custom interrupt used to delegate video initialization to the loader. |
| `INT 10h` | BIOS video interrupt intercepted by the font patch. |

## Usage

To use the loader:

1. Copy the modified `CGA_GRAF.OVL` file into the game directory, replacing the original overlay.
2. Copy `AGILOAD.COM` into the same directory.
3. Run `AGILOAD.COM`.
4. Select the desired mode from the menu:
   - **A** — Default AGI video mode (CGA/EGA).
   - **B** — 16-color Monitor mode.
   - **C** — 16-color TV mode.
5. When prompted, choose whether to enable the font patch:
   - **Y** — Enable the font patch.
   - **N** — Use the original font.

Keep a backup of the original overlay before replacing it.

## Project status

Working features:

- 16-color TV/composite mode.
- 16-color monitor/RGB mode with software color remapping.
- Integrated font patch.
- Single loader for launching games.
- No external TSR required.

## Known limitations

- The reported compatibility of the standalone font patch does not imply compatibility of the complete loader: this version requires AGI 2.917.
- Video behavior differs between DOSBox and real hardware.
- The final color rendering depends on the video output and monitor being used.
- The original `CGA_GRAF.OVL` file must be replaced with the modified version.

## Notes

The project was developed and tested on real Olivetti PC1 hardware.

Its aim is not to modify the logic of AGI games, but to adapt the video layer to the specific capabilities of the PC1.

## License and credits

The original loader code and documentation by **Massimiliano Pascuzzi**, and the embedded custom font by **Davide Ottonelli**, are distributed under the [MIT License](LICENSE).

The modified Sierra `CGA_GRAF.OVL` is a separate third-party component and is not covered by the MIT License. See [Third-party notices](THIRD_PARTY_NOTICES.md) for attribution and scope. No rights in Sierra's original software or trademarks are granted by the MIT License.

This is an independent project. It is not affiliated with or endorsed by Olivetti, Yamaha or Sierra On-Line. All third-party trademarks belong to their respective owners.
