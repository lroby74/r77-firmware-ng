# vox-test — la prima prova che il chip vocale parla

Questa non è un gioco: è la ROM più piccola che esercita la stessa strada di un
gioco vero, e serve a distinguere "la voce è sbagliata" da "il gioco non parla".

`vox-test-gen.py` la costruisce (Python 3, nessuna dipendenza): un assemblatore
da trecento righe e un programma 6502 di 158 byte.

```
python3 app/speakjet/vox-test/vox-test-gen.py
```

Scrive `vox-test.bin` (4 KB, 4K semplice, vettori a `$FFFC/$FFFE` = `$F000`) e
stampa gli indirizzi delle etichette.

## Cosa fa la ROM

1. mette i pin 1 e 2 della porta destra in uscita (`SWACNT = $03`);
2. aspetta più di 1000 cicli, come vuole il chip dopo l'accensione;
3. per ogni codice della frase aspetta il **READY** (bit 4 della porta A, pin 2
   della porta), poi manda il byte in seriale sul pin 1: start bit, 8 bit di
   dato, stop bit, 86 cicli per bit (≈19200 baud, il ritmo del driver di Alex
   Herbert);
4. quando la tabella finisce con `$FF` si mette a generare frame (VSYNC/WSYNC) e
   non tocca più niente: se la voce continua, la sta producendo il chip.

La frase è `/HH EH LL OW/` = `183, 7, 159, 146, 164, 4`, cioè "hello".

Due dettagli che sono costati un giro di debug e che valgono per chi scrive un
gioco: il contatore dei bit non può stare in X se X è l'indice della frase
(qui sta in Y), e i salti relativi vanno calcolati sull'indirizzo vero
dell'istruzione, non su quello che si spera.

## Come si usa

Con un Stella che ha la patch (vedi `app/stella/patches/`):

```
stella -rc joystick /percorso/vox-test.bin
```

`-rc joystick` serve solo sul PC, per avere un joystick nella porta sinistra e
l'AtariVox in quella destra; sulla console il firmware lo fa da sé. Se il chip è
emulato si sente "hello", poi silenzio.

Su un RetroN 77 vero il file va copiato sulla SD e lanciato dal menu, come
qualsiasi altra ROM.

## Cosa aspettarsi

Se il chip non risponde, il colpevole è quasi sempre uno di questi tre:

| Sintomo | Cosa guardare |
|---|---|
| silenzio e nessun byte | la porta destra non è un AtariVox (impostazioni del controller) |
| byte sbagliati | il ritmo dei bit: sotto i 62 cicli per bit il ricevitore li perde |
| byte giusti e nessun suono | il punto di mixaggio, `tia::Audio::addSample()` |

Il file `../stella-hello.wav` è quello che è uscito da questo test: catturato al
punto di mixaggio dell'emulatore, non rigenerato con `sjwav`.

`../stella-hello-qemu.wav` è la stessa cosa ma prodotta dalla build ARM eseguita
sotto `qemu-arm` (vedi `tools/qemu/README.md`): la voce c'è, con la stessa
durata (0,64 s), e correla 0,82 con quella dell'x86_64 — non 1,0 perché passa
per lo stadio di uscita audio della console.
