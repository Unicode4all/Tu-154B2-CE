# WIP Parol IFF

The aircraft and standalone preview model control positions and indications only.
There is no radio, cryptographic or civil transponder interface. The КД and КП
indications are independent of the 433 selector positions.

## Aircraft controls

All names below are relative to `tu154b2/custom/parol/`. Bind the X-Plane
command `toggle_reserve` to change banks. This represents a separate operating
panel that has no 3D model here. The selection survives loss of bus power.

The separate 485У selector has four commands under the same prefix.
`key_auto`, `key_kd`, `key_transition` and `key_kp` select АВТ, КД, ±15 and КП.
The [operating panel description](https://ru.scribd.com/document/644609934/методичка-doc)
lists four positions. The [Mi-171 manual check](https://ru.scribd.com/document/857713478/МИ-171-ИТЗ1)
specifies the КП lamp at ±15 and КП. Its automatic check starts the 55М at
23:45 and observes КД giving way to КП around 23:50. The aircraft initializes
the dial on day one at UTC+3. Subsequent changes to simulator UTC do not
reset the mechanical clock.

The simulation places the indication change at exactly 23:50 with contacts
2–7 and 7–5 closed. Day two mirrors this change back to КД to repeat the
preview. The exact threshold, contact gating and day-two return are modeling
choices. The clock reports every closure independently. Manual selection
overrides the indication until АВТ resumes tracking the dial. Removing power
extinguishes the lamps. The model contains no key material and makes no
assumptions about erasure, code generation or simultaneous key acceptance.

| Input or output | Meaning |
|---|---|
| `controls/key_mode` | 0 АВТ, 1 КД, 2 ±15, 3 КП |
| `iff/demo_slot`, `iff/selected_demo_slot` | Automatic and selected indications, 1 КД or 2 КП |
| `indication/kd`, `indication/kp` | Simulated 485У indicators. Both dark without power. |
| `controls/reserve` | 0 working, 1 reserve |
| `iff/active_a`, `iff/active_b`, `iff/active_v` | Selected А, Б, В positions. All three are zero while unpowered or diagnosing. |
| `iff/individual` | 0 off, 1 upper, 2 lower |
| `iff/assignment_g`, `iff/assignment_d` | Independent Г and Д selector values |
| `iff/antenna` | Simulated output selection. 1 airborne or with the guarded override raised when ready. |
| `indication/marker_alert` | Reserve reminder. Selecting reserve or removing power clears it. |
| `indication/failure` | Separate warning output. Both this and the reminder are datarefs without dedicated Tu-154 annunciator meshes. |
| `indication/check_seconds` | Button or selected diagnostic dwell, 0 to 10 seconds |
| `indication/self_test` | 0 idle or pending, 1 completed, -1 simulated fault or conflicting test positions |
| `iff/diagnostic` | 0 normal, -1 conflicting selections, otherwise the selected test point |
| `failures/test_point` | Simulator-only input. 0 healthy, 1 to 12 injects one fault. |

Hold the white КОНТРОЛЬ button for ten seconds to light the amber lamp and
warning. Release to end the check. Individual lower-row test positions use
the same dwell. Only the matching injected fault lights the lamp after the
dwell. Selecting multiple test points gives an immediate configuration error.
Restore both Б controls to zero and А and В to numeric positions for normal
simulation. The lower Б zero is at the right stop opposite И. Both reference
photos show the upper Б at zero. Its additional 1–6 positions are retained
for compatibility with the earlier simulation and are unconfirmed.

| Simulator fault IDs, in order | Labels |
|---|---|
| 1–4 | С1, Ш, Р1, П2-1 |
| 5–9 | П7-2, П7-1, П3-2, П3-1, И |
| 10–12 | С2, Р2, П2-2 |

## Reference scope

The bundled Tu-154B flight manuals did not yield a matching panel description.
The [Mi-8MTV-1 supplement, table 1](https://helisystems.ru/wp-content/uploads/2022/04/Dopolnenie-k-RTE-Mi-8MTV-1-oborud-41M1.1-v-sostave-6201.pdf#page=11)
and [maintenance figure](https://helisystems.ru/wp-content/uploads/2022/04/Dopolnenie-k-RTO-i-RTE-Mi-8MTV-1-oborud-41M1.1-v-sost-6201.pdf#page=35)
inform the bank controls and diagnostic labels. The
[Mi-26T manual, figure 19.3](https://tehclub.site/storage/categories/06-21/radioelektronnoe-oborudovanie-mi-26t-uchebnoe-posobie-dlya-letnogo-sostava.pdf#page=110)
identifies the guarded switch. The [Mi-171 training notes, chapter 18](https://ru.scribd.com/document/857713478/МИ-171-ИТЗ1)
describe the reminder and control check. [Training notes on Block 433](https://studfile.net/preview/8930881/page:117/)
distinguish the individual toggle from Г and Д. The [Tu-214 manual, section 113.13](https://ru.scribd.com/document/417425693/AIRCRAFT-Tu-214-GUIDE)
describes the lamp check for a related variant.

The preview uses the training notes' mapping for separate mode checks.
А is group VII, Б and В are distinct group III selections. For individual VII,
Д selects the request and Г the reply. ИНДИВИД controls the separate legacy
check. Only the dedicated demo slot check compares slots. These are local
comparisons, with no simulation of signal formats.

The exact ten-second threshold, conflict behavior, local fault IDs and detent
angles are simulation choices. The preview uses wall time for button and
diagnostic dwell even when clock playback is paused. SASL uses frame time.
