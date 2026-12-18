#!/usr/bin/env python3
"""Costruisce una ROM 4K per Atari 2600 che parla all'AtariVox sulla porta
destra: bit-bang del byte seriale sul pin 1 (SWCHA bit 0), 19200 baud come il
driver di Alex Herbert, poi una pausa e di nuovo la frase.

Serve solo a provare l'emulazione del chip dentro Stella, non e' un gioco.
"""

import os

# --- opcode table (solo quello che serve) ---
IMM = {  # mnemonic# -> opcode immediato
    "LDA#": 0xA9, "LDX#": 0xA2, "LDY#": 0xA0, "CMP#": 0xC9, "AND#": 0x29,
}
ZP = {"STA": 0x85, "LDA": 0xA5, "STX": 0x86, "STY": 0x84}
ABS = {"STA!": 0x8D, "LDA!": 0xAD, "STX!": 0x8E, "STY!": 0x8C}
IMPLIED = {"SEI": 0x78, "CLD": 0xD8, "TXS": 0x9A, "RTS": 0x60, "NOP": 0xEA,
           "INX": 0xE8, "DEX": 0xCA, "INY": 0xC8, "DEY": 0x88, "PHA": 0x48,
           "PLA": 0x68, "TAX": 0xAA, "TXA": 0x8A, "LSR_A": 0x4A}
BRANCH = {"BNE": 0xD0, "BEQ": 0xF0, "BCC": 0x90, "BCS": 0xB0}
JMP = 0x4C
JSR = 0x20
ADDR_X = 0xBD  # LDA abs,x

CODE_ORG = 0xF000
ZP_BYTE = 0x80


class Asm:
    def __init__(self):
        self.items = []      # (kind, ...)

    def label(self, name):
        self.items.append(("label", name))

    def i(self, mnem, val=None):
        self.items.append(("ins", mnem, val))

    def data(self, values):
        self.items.append(("data", list(values)))

    def build(self):
        # pass 1: indirizzi
        addr = CODE_ORG
        labels, offsets = {}, []
        for it in self.items:
            if it[0] == "label":
                labels[it[1]] = addr
                offsets.append(None)
                continue
            offsets.append(addr)
            if it[0] == "data":
                addr += len(it[1])
                continue
            mnem, val = it[1], (it[2] if len(it) > 2 else None)
            if mnem in IMPLIED:
                addr += 1
            elif mnem in IMM or mnem in BRANCH:
                addr += 2
            elif mnem in ZP:
                addr += 2
            elif mnem in ABS or mnem == "JSR":
                addr += 3
            elif mnem == "JMP":
                addr += 3
            elif mnem == "LDAX":     # LDA abs,x (tabella)
                addr += 3
            elif mnem == "RTS":
                addr += 1
            else:
                raise SystemExit(f"opcode sconosciuto: {mnem}")

        # pass 2: byte
        out = bytearray()
        addr = CODE_ORG
        for it, off in zip(self.items, offsets):
            if it[0] == "label":
                continue
            if it[0] == "data":
                out += bytes(it[1])
                addr += len(it[1])
                continue
            mnem, val = it[1], (it[2] if len(it) > 2 else None)
            if mnem in IMPLIED:
                out.append(IMPLIED[mnem])
            elif mnem in IMM:
                out += bytes([IMM[mnem], val & 0xFF])
            elif mnem in BRANCH:
                target = labels[val] if isinstance(val, str) else val
                rel = target - (addr + 2)
                assert -128 <= rel <= 127, f"salto fuori portata: {val}"
                out += bytes([BRANCH[mnem], rel & 0xFF])
            elif mnem in ZP:
                out += bytes([ZP[mnem], val & 0xFF])
            elif mnem in ABS:
                out += bytes([ABS[mnem], val & 0xFF, (val >> 8) & 0xFF])
            elif mnem == "JSR":
                target = labels[val] if isinstance(val, str) else val
                out += bytes([JSR, target & 0xFF, (target >> 8) & 0xFF])
            elif mnem == "JMP":
                target = labels[val] if isinstance(val, str) else val
                out += bytes([JMP, target & 0xFF, (target >> 8) & 0xFF])
            elif mnem == "LDAX":
                target = labels[val] if isinstance(val, str) else val
                out += bytes([ADDR_X, target & 0xFF, (target >> 8) & 0xFF])
            # addr deve avanzare esattamente dei byte emessi, o i salti
            # relativi si calcolano sull'indirizzo sbagliato
            addr = CODE_ORG + len(out)
        return bytes(out), labels


# frase: /HH EH LL OW/ a velocita' normale ("hello"), poi pausa
PHRASE = [183, 7, 159, 146, 164, 4]

a = Asm()
a.label("start")
for op in ("SEI", "CLD"):
    a.i(op)
a.i("LDX#", 0xFF)
a.i("TXS")
# pin 1 e 2 della porta destra come uscite (SWACNT = $0281)
a.i("LDA#", 0x03)
a.i("STA!", 0x0281)
a.i("JSR", "delay")        # >1000 cicli: azzera il registro di ricezione

a.i("LDX#", 0x00)
a.label("next")
a.i("LDAX", "phrase")      # LDA phrase,x
a.i("CMP#", 0xFF)
a.i("BEQ", "frames")
a.i("STA", ZP_BYTE)
a.i("JSR", "waitready")   # come i giochi veri: aspetta il READY dell'AtariVox
a.i("JSR", "sendbyte")
a.i("JSR", "delay")
a.i("INX")
a.i("JMP", "next")

# --- attesa del READY -----------------------------------------------------
# Quando il buffer del chip e' mezzo pieno la linea READY va bassa e il gioco
# deve fermarsi: e' il bit 4 della porta A (lettura), lo stesso che i giochi
# Champ Games interrogano prima di ogni byte.
a.label("waitready")
a.i("LDA!", 0x0280)
a.i("AND#", 0x10)
a.i("BEQ", "waitready")
a.i("RTS")

# --- invio di un byte su pin 1 -------------------------------------------
a.label("sendbyte")
a.i("LDA#", 0x02)          # start bit = 0
a.i("JSR", "bitout")
a.i("LDA", ZP_BYTE)
# il contatore dei bit sta in Y: X e' l'indice della frase, e sendbyte non
# deve azzerarlo (con il contatore in X la frase restava ferma sul 2o codice)
a.i("LDY#", 0x08)
a.label("sb_loop")
a.i("LSR_A")
a.i("BCC", "sb_zero")
a.i("PHA")
a.i("LDA#", 0x03)          # bit = 1
a.i("JSR", "bitout")
a.i("PLA")
a.i("JMP", "sb_next")
a.label("sb_zero")
a.i("PHA")
a.i("LDA#", 0x02)          # bit = 0
a.i("JSR", "bitout")
a.i("PLA")
a.label("sb_next")
a.i("DEY")
a.i("BNE", "sb_loop")
a.i("LDA#", 0x03)          # stop bit = 1
a.i("JSR", "bitout")
a.i("RTS")

# --- un bit: scrive SWCHA, poi tiene il livello ~68 cicli -----------------
a.label("bitout")
a.i("STA!", 0x0280)        # 4 cicli (scrittura: qui il bit e' sul filo)
for _ in range(28):
    a.i("NOP")             # 56 cicli
a.i("RTS")                 # 6

# --- pausa fra due byte: ~1280 cicli x2 ----------------------------------
a.label("delay")
a.i("LDY#", 0x00)
a.label("dl1")
a.i("DEY")
a.i("BNE", "dl1")
a.i("LDY#", 0x00)
a.label("dl2")
a.i("DEY")
a.i("BNE", "dl2")
a.i("RTS")

# --- fotogrammi, cosi' Stella ha qualcosa da emulare ---------------------
a.label("frames")
a.i("LDX#", 0x78)
a.label("floop")
a.i("LDA#", 0x02)
a.i("STA", 0x00)           # VSYNC on
a.i("STA", 0x02)           # WSYNC
a.i("LDA#", 0x00)
a.i("STA", 0x00)           # VSYNC off
a.i("LDY#", 0x00)
a.label("scan")
a.i("STA", 0x02)           # WSYNC per ogni scanline
a.i("INY")
a.i("BNE", "scan")
a.i("DEX")
a.i("BNE", "floop")
a.i("JMP", "frames")

a.label("phrase")
a.data(PHRASE + [0xFF])

code, labels = a.build()
rom = bytearray(4096)
rom[0:len(code)] = code
# vettori: reset e interrupt -> start
for vec in (0xFFFC, 0xFFFE):
    rom[vec - CODE_ORG] = labels["start"] & 0xFF
    rom[vec - CODE_ORG + 1] = (labels["start"] >> 8) & 0xFF

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vox-test.bin")
open(out, "wb").write(rom)
print(f"{out}: {len(code)} byte di codice, start=${labels['start']:04X}, "
      f"sendbyte=${labels['sendbyte']:04X}, bitout=${labels['bitout']:04X}")
