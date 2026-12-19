# СРО-2 «Латунь» / 020М

The bundled [Tu-154B flight manual](../../../../../../../docs/Tu-154B_RLYE_kn1.pdf#page=799),
§4.3.14.16, printed p. 4.249, identifies 020М with equipment 81, automatic
response to ground requests and an ОТВЕТ lamp. It refers detailed operation
to separate manuals. The following cross-aircraft references fill gaps.

## Equipment and evidence

[Maintenance manual, 113.00.00, p. 1 and fig. 1](https://ru.scribd.com/document/1011849742/5kn)
describes the SRO electrical paths and aerial groups. The SASL component
order in `latun.lua` propagates a change through the equipment in one frame.

| Component | Function and observable state |
|---|---|
| Block 25 | DC via АЗС СРО and AC via ПМ-5 through separate filter paths. Ideal continuity. |
| Block 8АК | 8Пр-3 DC and 8Пр-2 AC precede the linked 8-В1 contacts. DC feeds the selector contacts and distress line. |
| Equipment 81 | Separate selector per [Mi-8MTV flight manual §8.19.3](https://ru.scribd.com/document/540990112/2019-09-09-Mi-8-RLE-Izm-N-26). The reconstructed control channel inhibits individual replies. |
| Aerials | Front and aft groups. Autonomous III, coincident I + III or II + III. An open required path drops the event. |
| Block 5-ОМ | DC relay and fan supply, AC rectifier startup and receiver. A stable code is required. The transmit stage runs after 81 and checks both transmitter availability and inhibit. |
| Indicators | ОТВЕТ follows reply events. The 8-Л2 neon also responds to the internal test. |

## Original СРО-2 versus the later installation

The [1972 technical description](https://www.radioscanner.ru/files/systems/file6947/)
covers the СРО-2 responder and the separate СРЗО-2 interrogator/responder.
The aircraft uses the responder only. The ground station and 81 comparison
are separate extensions. The book does not establish their internal wiring.
Page references below use the printed numbers.

* **Cold start** (pp. 21–22, 43, 54, 78). Set `sim/legacy_020` to 1 to
  run the original sequence. DC runs the fan and selector. The AC feed
  supplies the heaters. `sim/thermal_seconds` selects 60–210 s for
  5-Р2, default 90. The aircraft default (`sim/legacy_020` = 0) uses
  1.5 s for both lamps with the selector locked, based on the 1–2 s
  interval in the Mi-8MTV manual §8.19.3. The Tu-154B manual confirms
  020М with 81 but gives no timing. The designation alone does not
  determine warm-up time. The [Mi-8T maintenance card 1.17.07, pp. 54–56](https://ru.scribd.com/document/1078880726/Ми-8Т-Технологические-Указания-Вып2)
  also identifies 020М and specifies 1–3.5 minutes for the lamp check.
  Both profiles assume an immediate cold
  reset on supply loss or profile change. Residual heat is unmodeled.
* **Code mechanism** (pp. 51–52, 78, 82–84). `block8ak/code` is the
  energized demand. With `sim/remote_8b` set to 1, `controls/remote_code`
  (1–12) takes over from the local dial. The 5-Р3 drive advances 5-В3
  cyclically until 5-Р4 closes. `block5om/selector` retains shaft position
  without DC. `stepping` and `locked_code` in the same group expose motion
  and contact feedback. Increasing order and 80 ms per step are assumptions.
* **Indications** (pp. 22, 54, 78). Original КОД ВКЛ. follows lock on
  DC alone. The 020М timing profile additionally waits for warm-up.
  КОНТР. ПИТ. follows the thermal and supply relay chain. It can stay
  lit during a code change. The 5-Тр12 primary additionally needs
  code lock and fuse 5-Пр1. Monitor `block5om/heaters`, `thermal_ready`
  and `high_voltage` separately. The fan indication reports operation
  only. No unverified thermal trip is imposed.
* **Service** (pp. 42, 54, 58, 74, 85). `controls/check_12v1` opens
  the receiver oscillator supply. `controls/test_1khz` or `toggle_1khz`
  selects the internal self-start test on 5-ОМ or its remote block 24.
  With the transmitter energized, `block5om/test_active` drives steady
  neon illumination. The bench isolates this test from ground replies.
  It models the visible effect without synthesizing the waveform.
* **Reply** (pp. 7, 18–19, 60). `iff/pulse_count` reports zero, one or
  two on the event frame. БЕДСТВИЕ changes an eligible reply only.
  The display stretches a reply to 0.15 s for visibility.
* **Faults** under `failures/` include `5r3` (jam), `5r4` (cannot lock),
  `5r2` (thermal contact), `5pr1` (high voltage), `5pr2` (main transformer),
  `fan`, `8l1`, `8l2` and `8l3`. Lamp faults leave the underlying signals
  intact. Specific open-circuit behaviors are simulation assumptions.

## РЕГ. НАПР. and the 8-Г1 test socket

[СРО-2 / СРЗО-2 technical description ВШ0.206.029 ТО, revision 2-72](https://www.radioscanner.ru/files/systems/file6947/)
lists the optional МА-250 in table 1 (p. 14). Pages 21–22 describe the two
power sources and the ПУСК fuse. Chapter VII, p. 78 and figures 71–73
(pp. 79–81) identify the voltage potentiometer 8-R1 and socket 8-Г1.
The socket measures incoming 400 Hz AC ahead of the panel fuse and switch.

* `sim/ma250` selects installation wiring. Default 0 uses aircraft bus 1.
  The potentiometer has no authority over this bus. Setting 1 selects
  the dedicated converter, started with the panel power switch.
* `controls/voltage_trim` is a float from −1 to +1. Commands `voltage_up`
  and `voltage_down` move it by 0.02. The model assumes a linear ±5 V
  adjustment around 115 V. The manual does not give a calibration curve.
  Page 151 specifies a 390 Ω potentiometer. `block8ak/8r1_ohms` models
  the wiper with an assumed linear taper and direction.
* `ma250/ac_volts` is converter output. `block8ak/8g1_volts` shows the
  socket reading and `block8ak/ac_volts` the switched supply to 5-ОМ.
  `failures/8pr1` opens the converter excitation circuit only. The model
  assumes instantaneous regulation, a left DC feed with an 18 V threshold
  and shared upstream AC protection. No aircraft bus is written.

## SASL interface

All paths are relative to `tu154b2/custom/latun/`. Commands are
`toggle_power`, `toggle_guard`, `toggle_distress`, `code_down`, `code_up` and `demo_reply`.
The last injects a single III front request through the normal equipment chain.

* Lift the red guard with `toggle_guard` before using `toggle_distress`.
  The switch unlocks at `animation/guard` = 1. Closing the guard forces
  distress off and returns the lever before the cover lowers.
* Writable integers in `controls/` are `power`, `guard` and `distress` (0/1), `code`
  (1–12), and `unit81` (1 К1 or 2 К2, zero unset). Command `toggle_unit81` swaps К1/К2.
* `sim/interrogation` accepts 0 idle, 1/2 I + III, 3/4 autonomous III,
  5/6 II + III. Odd IDs are front and even IDs aft. A combined event
  needs both paths intact in that hemisphere. `antennas/coincidence`
  reports a valid combined input. A change to a nonzero ID is one event. Return to zero
  between identical requests. `antennas/received` reports the accepted path.
* `protection/azs_sro` defaults closed (1). Set any integer in `failures/`
  to 1 to open or disable it, 0 to restore. Names are `pm5`, `filter_dc`,
  `filter_ac`, `8pr3`, `8pr2`, `rectifier`, `receiver`, `transmitter`,
  `antenna_i_front`, `antenna_i_aft`, `antenna_iii_front`, `antenna_iii_aft`.
* `block25/` and `block8ak/` expose `dc_volts` and `ac_volts`. Additional
  outputs are `block8ak/code`, `block8ak/distress`, `unit81/assignment`,
  `block5om/fan`, `block5om/warmup_seconds` and `block5om/rectifier_ready`.
* `iff/active_code` is zero when unavailable. `iff/reply` is a one-frame
  event (0 none, 1 normal, 2 distress). Float outputs in `indication/`
  are `power`, `code`, `distress`, `emission` and `answer` (0 dark, 1 lit).

## Изделие 81 and control identification

The [Mi-8MT installation drawing, fig. 214](https://ru.scribd.com/document/787242669/ми-8мт-киров)
lists 34 and 36 under 81. [Ka-32 maintenance schedule §4.4.39–41](https://ru.scribd.com/document/1106285516/KA-32-RTO-2-pdf)
identifies block 30 with 81. A [Yak-38 equipment overview](https://ru.wikipedia.org/wiki/Як-38)
identifies 81 with control identification. The selector and monitor labels
follow a [secondary account](https://forums.airforce.ru/showthread.php?page=17&t=3682).
The installation references do not establish the internal connections.

The [Mi-8MTV-1 maintenance manual, 113.00.00 pp. 201–202](https://www.scribd.com/document/993364508/Mi-8MTV-1-RTE-113-00-00)
references the separate «Техническое описание и инструкция по эксплуатации
изделия 81». It lists work cards 1–4, including a block 30 check with
test equipment on card 2. A [catalogue](https://forum.guns.ru/forummessage/18/3036381-0.html)
lists a different 2001 service document (order 138). Neither full document
was available for verification. The [Ka-32 schedule, §4.4.38–41, pp. 88–89](https://www.scribd.com/document/543223686/KA-32-RTO-2)
identifies block 30 as removable and calls for sensitivity, pulse amplitude
and duration measurements. It gives no calibration or interface thresholds.

[Training notes §2, fig. 20](https://studfile.net/preview/8930881/page:113/)
describe the legacy Кремний-2М mode on a later transponder. A matching
control selection inhibits transmission. [Bogdan, 1990, §4.5](https://ru.djvu.online/file/Jy07zIgC2eCCs)
describes the ground comparison between general and control observations.
These support a functional reconstruction. The original 81 technical
description referenced by the maintenance manual was unavailable.

* **34** supplies `unit81/assignment` from the energized selector.
  `protection/azs_81` defaults closed. Unsupported positive IDs retain
  their readback but cannot inhibit. `unit81/ready` requires a valid
  assignment and working decoder.
* **30** compares `unit81/received` (0 none, 1 К1, 2 К2) with the selector.
  The assumed input is the decoded request from 5-ОМ. A `unit81/match`
  produces a usable `unit81/output` only if both `unit81/amplitude_ok`
  and `unit81/duration_ok` are true. Both read zero outside a matched event.
  `unit81/inhibit` lasts one event and requires the output to reach 020М.
  The fault inputs `failures/30_sensitivity`, `failures/30_amplitude`,
  `failures/30_duration` and `failures/81_link` isolate these stages.
  Faults leave the regular reply path enabled, including distress.
* **36** observes the last control decision in `unit81/monitor` (0 clear,
  1 local output valid, 2 unmatched, −1 unavailable, −2 invalid pulse).
  An open link can leave the local monitor showing a valid output while
  020М still answers. General reception or loss of
  supply clears it. This diagnostic latch and fault behavior are inferred.
  `failures/block34`, `failures/block30` and `failures/block36` isolate the
  selector, decoder and monitor respectively. An open monitor leaves
  the inhibit circuit operational.

The command `check_81` runs an isolated, simulated block 30 check.
`unit81/bench_result` retains the last measurement (0 untested, 1 pass,
−1 unavailable, −2 sensitivity, −3 amplitude, −4 duration). An independent
fixture supplies the stimulus and reference, even with aircraft power off.
It cannot inhibit transmission or generate a reply. This is a functional
test abstraction. The fixture, signal routing, fault propagation and
monitor behavior are modeling choices, not a reconstruction of card 2.

## Local Кремний-2 ground station

Under `tu154b2/custom/latun/kremniy/`, bind `general`, `check` or `pair`.
Set `control` to 1 or 2 and `expected_code` to the desired 1–12 panel
position. These are symbolic demo settings. No frequency map is implied.
The station uses `kremniy/path` (same IDs as above, default III front).
Additional II failures are `failures/antenna_ii_front` and `failures/antenna_ii_aft`.
The station takes precedence over simultaneous manual
injections. A new command cancels an unfinished pair. A pair captures both
ground settings and spaces observations by 0.8 simulation seconds for display.

* `query`, `antennas/query` and `block5om/decoded` use 0 idle, 1 general,
  2 К1, 3 К2. `phase` is 1 or 2 on paired event frames and 0 otherwise.
* `iff/reply_code` carries a one-frame position or 0 for silence.
  The ground receiver only sees reply events. `general_code` and
  `control_code` hold the latest observations (−1 unsampled, 0 silent).
  `last_reply` holds the most recent reply type.
* `result` is 1 general match, 2 match then silence, 0 isolated silence
  or idle, −1 general silence, −2 wrong general code, −3 unexpected
  control reply. A dropped control request can look like intentional
  silence. The ground station cannot distinguish those cases.

## Limits

Left DC (≥18 V), AC bus 1 (>100 V), equipment 81 DC gating, exact timers,
failure behavior, aerial grouping and switch end stops are simulator choices.
Tu-154 wiring, load currents and actual aerial placement remain unverified.
No RF, authentic coding, physical destruction circuits, network transport,
Parol or civil transponder coupling is implemented. No mesh is required.

Run the offline checks from the aircraft root with Lua 5.4.

```sh
lua "plugins/sasl/data/modules/Custom Module/main_panel/latun/tests/panel.lua"
lua "plugins/sasl/data/modules/Custom Module/main_panel/latun/tests/bench.lua" 1 1 10 10
```

The standalone bench loads the aircraft components with simulated buses
and time. Arguments are airborne КО, ground КО, aircraft code, expected
code and an optional failure name such as `block30`.
