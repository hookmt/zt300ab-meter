# BDM protocol research

Status: documentation cross-check; not yet verified on the user's own meter. Sources: [ludwich66/Bluetooth-DMM](https://github.com/ludwich66/Bluetooth-DMM/wiki/Bluetooth-DMM-11-Byte-Data-Protocol), [libreble protocol and examples](https://github.com/libreble/multimeter/blob/main/docs/protocols/bdm.md), and [dmm-tools](https://github.com/antoinecellerier/dmm-tools). Decoder implementation is adapted from libreble (MIT, licence retained separately).

Service `0000fff0-0000-1000-8000-00805f9b34fb`, notification `0000fff4-0000-1000-8000-00805f9b34fb`. FFF0 is shared with unrelated devices; verify frame type. No write or handshake is required in the referenced implementation.

Raw header is `1B 84`; XOR bytes with `41 21 73 55 A2 C1 32 71 66 AA 3B`. Decoded byte 2 identifies type: 3 = AB_300 / 11 bytes, 2 = S_5G / 10 bytes. Do not decode unknown types as either. No checksum is described. Bit offsets below count from the most significant bit of decoded byte 0.

Digits 0–3 use 3 bits at `(n+3)*8` and 4 bits at `(n+4)*8+4`. Prefix at `(n+3)*8+3` denotes minus for digit 0 or decimal point for the others. See linked source for 7-segment lookup table. Unknown symbols render `?`; nonnumeric readings are not used in statistics. OL is detected from L in the display.

AB_300: 28 continuity, 30 REL, 31 low battery, 56 diode, 57 °C, 58 °F, 59 HOLD, 64 n, 65 m, 66 µ, 67 F, 68 AC, 69 %, 70 MIN, 71 MAX, 72 A, 73 DC, 74 m, 75 V, 76 M, 77 k, 78 Ω, 79 Hz, 84 m, 85 µ, 87 AUTO. Some flags have not been independently verified by the referenced project.

S_5G: 28 continuity, 29 REL, 30 HOLD, 31 low battery, 64 µ, 65 A, 66 diode, 67 F, 68 AC, 69 DC, 70 V, 71 n, 72 °C, 73 °F, 74 Hz, 76 M, 77 m, 78 k, 79 Ω. MIN, MAX and AUTO are intentionally omitted for this variant until verified.

Documented 11-byte sample `1B 84 70 B1 49 6A 9F 3C 66 AA 3B` corresponds to 22 °C. Tests also use decoded ZT-300AB sample rows and synthetic bit changes; they do not prove behavior of the user's hardware.
