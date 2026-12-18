# Patch locali a Stella

`app/stella/stella` è il sottomodulo con il fork di Stella del firmware. Le
modifiche che questa immagine porta rispetto a quel fork stanno qui come patch,
così si vedono e si riapplicano anche su un albero pulito:

```
git -C app/stella/stella am app/stella/patches/*.patch
```

| Patch | Cosa fa |
|---|---|
| `0001-speakjet-emulation.patch` | emula il chip vocale SpeakJet dell'AtariVox (da `lib/speakjet`) e ne somma la voce all'audio del TIA; sulla console la porta destra diventa un AtariVox quando sarebbe un joystick o una SaveKey |

Il sottomodulo in questo albero è già alla versione con la patch applicata
(commit locale, non pubblicato sul fork).
