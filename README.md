  # PC1 AGI Loader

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

- `AGILOAD.EXE`  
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
AGILOAD.EXE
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

La patch font è compatibile con tutte le versioni di AGI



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
AGILOAD.EXE
avviare:
AGILOAD.EXE
selezionare la modalità desiderata dal menu:
A - Default AGI video mode
B - 16-color Monitor mode
C - 16-color TV mode

quando richiesto, scegliere se applicare la patch font:
Y - enable font patch
N - use original font

## Stato del progetto

Funzionalità operative:

modalità TV/composita a 16 colori;
modalità monitor/RGB a 16 colori con remapping software;
patch font integrata;
esecuzione tramite loader unico;
nessun TSR esterno richiesto.

## Limitazioni note
la patch font è compatibile con tutte le versioni di AGI;
il comportamento video differisce tra DOSBox e hardware reale;
la resa cromatica finale dipende dal tipo di uscita video e dal monitor utilizzato;
il file CGA_GRAF.OVL deve essere sostituito con la versione modificata.

## Note

Il progetto è stato sviluppato e testato su hardware reale Olivetti PC1.

L’obiettivo non è modificare la logica dei giochi AGI, ma adattare il layer video alle caratteristiche specifiche del PC1.
