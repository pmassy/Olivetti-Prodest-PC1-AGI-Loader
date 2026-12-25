# PC1 AGI Loader

[English version](#pc1-agi-loader--english-version)

Loader personalizzato per i giochi Sierra AGI, progettato per l'Olivetti Prodest PC1.

Il progetto permette di utilizzare l'interprete AGI nelle modalità video a 16 colori del PC1, sia tramite l'uscita composita DIN verso TV sia tramite un monitor CGA/RGB. Integra inoltre una patch font applicata a runtime, per migliorare la resa dei caratteri nella modalità grafica estesa.

> [!IMPORTANT]
> Il loader completo e le patch video distribuite in questo repository sono specifici per l'interprete AGI **2.917**.

---

## Obiettivo del progetto

L'Olivetti PC1 dispone di capacità video superiori a quelle della CGA standard. In particolare, il sistema può operare in modalità a 16 colori, ma il comportamento varia in funzione dell'uscita video utilizzata:

| Uscita video | Caratteristiche |
| --- | --- |
| **TV / composita DIN** | 16 colori selezionabili da una palette di 512, tramite una configurazione dedicata della modalità video. |
| **Monitor CGA/RGB** | 16 colori base con una corrispondenza fissa, non direttamente correggibile tramite i registri della palette. |

L'interprete AGI di Sierra è stato progettato per hardware CGA standard e non supporta direttamente queste modalità estese del PC1.

Il loader nasce quindi con tre obiettivi principali:

- Attivare e gestire la modalità a 16 colori sull'uscita composita.
- Attivare e correggere la modalità a 16 colori sui monitor CGA/RGB tramite rimappatura software dei colori.
- Sostituire il font originale AGI con un font personalizzato compatibile con la modalità grafica estesa.

---

## Architettura generale

Il progetto si basa su due componenti:

| Componente | Funzione |
| --- | --- |
| [`AGILOAD.COM`](AGILOAD.COM) | Loader DOS che avvia il gioco, installa gli hook necessari e applica le patch a runtime. |
| [`CGA_GRAF.OVL` modificato](CGA_GRAF.ovl) | Overlay grafico AGI modificato per delegare l'inizializzazione video al loader tramite `INT 60h`. |

Il flusso generale di esecuzione è il seguente:

```text
AGI
  ↓
CGA_GRAF.OVL modificato
  ↓
INT 60h
  ↓
AGILOAD.COM
  ↓
Inizializzazione video / patch colore / patch font
  ↓
Gioco AGI
```

## Hook INT 60h

La versione modificata di `CGA_GRAF.OVL` sostituisce la routine originale di inizializzazione video con una chiamata a `INT 60h`.

Ogni volta che AGI inizializza o reinizializza il video, il controllo viene quindi trasferito al loader.

Il loader utilizza questo interrupt per:

- Selezionare la modalità video scelta dall'utente.
- Configurare la modalità a 16 colori.
- Applicare le tabelle colore corrette.
- Mantenere un comportamento coerente durante i cambi di modalità effettuati dal gioco, per esempio quando viene visualizzato l'inventario o si preme Ctrl+R durante il gioco.

Le modalità supportate sono:

| Tasto | Modalità |
| --- | --- |
| **A** | Modalità video AGI predefinita (CGA/EGA). |
| **B** | Modalità Monitor a 16 colori. |
| **C** | Modalità TV a 16 colori. |

## Attivazione della modalità a 16 colori

La modalità grafica estesa del PC1 viene configurata mediante la scrittura diretta sulle porte di I/O video.

| Porta | Funzione |
| --- | --- |
| `3DDh` | Porta di controllo/latch usata per inizializzare la sequenza SCGA (nome non ufficiale della modalità video a 16 colori del PC1). |
| `3DEh` | Porta dati utilizzata per inviare la sequenza dei registri SCGA. |
| `3D8h` | Registro di controllo video CGA/PC1. |
| `3D9h` | Registro colore/palette CGA. |

Il loader contiene tabelle di configurazione SCGA che vengono inviate byte per byte alle porte `3DDh` e `3DEh`.

Successivamente, in funzione della modalità selezionata, vengono configurati i registri `3D8h` e `3D9h` per ottenere il comportamento video desiderato.

## Modalità TV / composita

La modalità TV utilizza l'uscita composita DIN del PC1.

In questa modalità il colore è determinato dal comportamento del segnale video composito e dalla sequenza SCGA configurata dal loader.

Il processo si articola nelle seguenti fasi:

1. Il loader carica la tabella SCGA specifica per la modalità TV.
2. Programma le porte `3DDh` e `3DEh`.
3. Configura i registri video tramite `3D8h` e `3D9h`.
4. Forza il percorso di esecuzione AGI corretto tramite la routine intercettata da `INT 60h`.

Questa modalità consente di ottenere una resa stabile a 16 colori su TV tramite l'uscita composita.

## Modalità Monitor / RGB

Sui monitor CGA/RGB il comportamento è differente.

La modalità a 16 colori viene attivata a livello hardware, ma i colori visualizzati dal monitor seguono una corrispondenza fissa. Non è quindi sufficiente configurare la palette tramite i registri.

In questa modalità il loader deve intervenire sulle tabelle colore interne di AGI, che utilizza due distinti percorsi di rendering.

### Picture / fondali

Le picture utilizzano una tabella all'indirizzo:

```text
DS:1D2C
```

La tabella contiene la corrispondenza dei colori dei fondali ed è composta da 16 voci, una per ciascun colore logico AGI.

La rimappatura dei colori delle picture non utilizza direttamente `XLAT`, ma routine dedicate che leggono questa tabella e producono i valori utilizzati dal rendering.

### View / sprite

Le view, che comprendono il personaggio principale (ego) e gli oggetti animati, utilizzano una tabella all'indirizzo:

```text
DS:1D5C
```

La tabella viene consultata mediante l'istruzione `XLAT`.

```text
Colore logico AGI
  ↓
XLAT
  ↓
Valore hardware / valore packed
```

### Rimappatura a runtime

In modalità Monitor il loader sovrascrive a runtime entrambe le tabelle:

| Indirizzo | Elementi interessati |
| --- | --- |
| `DS:1D2C` | Picture / fondali |
| `DS:1D5C` | View / sprite |

Questo consente di riallineare i colori logici AGI ai 16 colori fisici visualizzati dal monitor CGA/RGB.

## Patch font integrata

La patch font non carica un nuovo font BIOS nel modo convenzionale. In modalità grafica CGA, AGI gestisce il disegno dei caratteri tramite proprie routine, anziché utilizzare un font BIOS programmabile come avviene su hardware EGA/VGA.

Il loader installa quindi un hook su `INT 10h` e intercetta soltanto le chiamate rilevanti utilizzate da AGI in modalità video `04h`.

La patch verifica innanzitutto la modalità video leggendo la BIOS Data Area all'indirizzo:

```text
0040:0049
```

Interviene esclusivamente se il valore è `04h`.

### Chiamate intercettate

| Interrupt | Funzione della patch |
| --- | --- |
| `INT 10h / AH=03h` | Memorizzazione del carattere da ridisegnare. |
| `INT 10h / AH=09h` | Sostituzione del glifo con quello del font personalizzato. |

Tutte le altre chiamate vengono inoltrate all'handler originale di `INT 10h`.

### Salvataggio del carattere

Quando il loader intercetta `AH=03h`, salva il valore di `AL` nella variabile interna:

```text
last_char
```

Questo valore rappresenta il carattere AGI che dovrà essere ridisegnato utilizzando il font personalizzato.

### Sostituzione del glifo

Quando viene intercettata la chiamata `AH=09h`, la patch verifica il valore di `AL`.

Se `AL` è diverso da `80h`, il loader:

1. Forza `AL = 80h`.
2. Utilizza `last_char` come indice nel font personalizzato.
3. Calcola l'offset del glifo: `last_char * 8`.
4. Copia gli 8 byte del glifo nella memoria AGI, all'indirizzo `DS:0E9E`.
5. Trasferisce il controllo all'handler originale di `INT 10h`.

```text
Carattere AGI (last_char)
  ↓
Offset = last_char × 8
  ↓
Glifo personalizzato (8 byte)
  ↓
DS:0E9E — bitmap del carattere 80h
  ↓
Handler originale INT 10h
```

In pratica, AGI continua a disegnare il carattere `80h`, ma la patch ha già sostituito in memoria la bitmap associata a quel carattere con il glifo del carattere reale, salvato in `last_char`.

Il carattere `80h` viene quindi utilizzato come contenitore per il glifo personalizzato appena copiato.

### Testo invertito

Se `AL` è già uguale a `80h`, la patch segue un percorso specifico.

Il glifo associato a `last_char` viene comunque copiato, ma su ciascun byte viene eseguita l'istruzione:

```asm
not al
```

prima della scrittura in memoria all'indirizzo `DS:0E9E`.

Il risultato è una versione invertita del glifo, necessaria per preservare il comportamento del testo invertito utilizzato da AGI.

### Struttura del font personalizzato

Il font, disegnato dal mio amico **Davide Ottonelli** e integrato nel loader, presenta le seguenti caratteristiche:

| Parametro | Valore |
| --- | --- |
| Numero di caratteri | 256 |
| Dimensione del glifo | 8 × 8 pixel |
| Byte per carattere | 8 |
| Dimensione complessiva | 2.048 byte |

Il font è stato progettato con un numero pari di pixel in orizzontale, per evitare distorsioni nella modalità grafica a 16 colori del PC1.

La sola patch font è dichiarata compatibile con tutte le versioni di AGI. Il loader completo e le patch video qui distribuite sono invece specifici per l'interprete AGI **2.917**.

## Riferimenti a memoria e offset

Principali offset individuati durante il reverse engineering:

| Indirizzo o interrupt | Funzione |
| --- | --- |
| `DS:1128h` | Flag della modalità video utilizzato da AGI per distinguere i percorsi monitor e composito. |
| `DS:1D2C` | Tabella colore delle picture / fondali. |
| `DS:1D5C` | Tabella colore delle view / sprite, consultata tramite `XLAT`. |
| `DS:0E9E` | Area in cui viene copiato temporaneamente il glifo personalizzato utilizzato dalla patch font. |
| `INT 60h` | Interrupt personalizzato che delega l'inizializzazione video al loader. |
| `INT 10h` | Interrupt BIOS video intercettato dalla patch font. |

## Utilizzo

> [!WARNING]
> Prima di procedere, conservare una copia dell'overlay originale `CGA_GRAF.OVL`.

1. Copiare il file modificato `CGA_GRAF.OVL` nella directory del gioco, sostituendo l'originale.
2. Copiare `AGILOAD.COM` nella stessa directory.
3. Avviare il loader:

   ```bat
   AGILOAD.COM
   ```

4. Selezionare la modalità video desiderata dal menu:

   | Tasto | Modalità |
   | --- | --- |
   | **A** | CGA/EGA predefinita |
   | **B** | Monitor PC1/CGA a 16 colori |
   | **C** | TV PC1/CGA a 16 colori |

5. Quando richiesto, scegliere se applicare la patch font:

   - **Y** — Attiva la patch font.
   - **N** — Utilizza il font originale.

## Stato del progetto

Funzionalità operative:

- Modalità TV/composita a 16 colori.
- Modalità monitor/RGB a 16 colori con rimappatura software.
- Patch font integrata.
- Avvio dei giochi mediante un unico loader.
- Nessun TSR esterno richiesto.

## Limitazioni note

- La compatibilità dichiarata della sola patch font non implica la compatibilità del loader completo: questa versione richiede AGI 2.917.
- Il comportamento video può differire tra DOSBox e l'hardware reale.
- La resa cromatica finale dipende dal tipo di uscita video e dal monitor utilizzato.
- Il file `CGA_GRAF.OVL` originale deve essere sostituito con la versione modificata.

## Note

Il progetto è stato sviluppato e testato su hardware reale Olivetti PC1.

L'obiettivo non è modificare la logica dei giochi AGI, ma adattare il layer video alle caratteristiche specifiche del PC1.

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
