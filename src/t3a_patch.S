@ ============================================================
@ AiXun T3A v1.37 mods                                (VA2CST)
@
@ - Beep once when the tip reaches the set temperature, after the
@   iron leaves the stand or after the setting is changed, whether
@   the tip has to heat up or to cool down
@ - Short tick for the keys and the knob instead of a 150 ms beep
@ - Buzzer menu: OFF, ON, TMP, DEF (see "Buzzer menu")
@ - Screen Rest: wake the screen with the knob or a button
@ - Info screen: modified version and list of mods
@
@ This code only reads the temperatures and the heater state, it
@ never changes them. The only setting it writes is the Buzzer.
@ Addresses are valid for JC_M_T3A 1.37 ONLY.
@ ============================================================
    .syntax unified
    .cpu cortex-m4
    .thumb

    .equ MARGIN_C,      5             @ beep within 5 C of the target  
    .equ HOLD_MS,       200           @ must stay in range this long
    .equ SETTLE_MS,     1000          @ quiet time after the last knob step
    .equ PREVIEW_MS,    400           @ pause before the menu preview
    .equ TICK_MS,       20            @ key and knob tick
    .equ TICK_GAP_MS,   10            @ shortest silence between two ticks
    .equ SHOW_LAG_C,    3             @ most the display may lag, in C
    .equ TICK_QUEUE,    2             @ most ticks waiting during a fast turn
    .equ TEMP_MS,       60            @ temperature beep: on, off, on

    @ Stock firmware variables
    .equ IRON_STATE,    0x200000a0    @ u8, 0 = heating (out of stand)
    .equ BEEP_ACTIVE,   0x2000009c    @ ptr, 0 = no beep playing
    .equ SET_TEMP,      0x20000108    @ u16, user set temperature
    .equ TARGET_TEMP,   0x20001df6    @ u16, active target
    .equ TIP_TEMP,      0x20001e4e    @ u16, measured tip temperature

    @ Patch variables, above the stock stack top (unused RAM)
    .equ VARS,          0x20005000
    .equ MAGIC,         0x54334146
    .equ V_MAGIC,       0
    .equ V_COUNT,       4
    .equ V_DONE,        8

    @ Stock firmware functions
    .equ do_beep,       0x08012710
    .equ set_beep_type, 0x080196d0
    .equ view_set_p_str, 0x08019b14
    .equ sys_now,       0x0801aa4c
    .equ lcd_backlight, 0x08014604    @ r0: 1 = on, 0 = off
    .equ iron_tasks,    0x08012858

    .equ REST_WAKE_MS,  30000         @ backlight time after a wake-up
    .equ GPIOB_OCTL,    0x40010c0c    @ bit 12 = 1: backlight off
    .equ BUTTON_EVENT,  0x20001d2a    @ u8, 0 = none
    .equ ROTARY_EVENT,  0x20001d2b    @ u8, 0 = none
    .equ V_WAKE,        12            @ time of the last knob/button event
    .equ V_KNOB,        32            @ knob steps already seen
    .equ V_TOLD,        40            @ iron state + 1 announced on the graph
    .equ V_AVG,         44            @ average tip temperature, 16.16
    .equ V_SHOWN,       48            @ temperature on the main screen
    .equ V_TICKS,       36            @ ticks waiting to be played
    .equ V_LAST_SET,    20            @ last set temperature seen, 0 = just lifted
    .equ V_COOLING,     24            @ 1 = waiting for the tip to cool down
    .equ V_SETTLE,      28            @ ms left before a changed setting counts
    .equ V_PREVIEW,     16            @ preview countdown in ms, 0 = none

    .equ BUZZER_MODE,   0x20000146    @ u8 setting, saved by the stock code
    .equ LANG_STRINGS,  0x20002960    @ +0x70 = "ON", +0x74 = "OFF"
    .equ get_view,      0x08012e90
    .equ KNOB_CW,       0x200000ac    @ u32 step counters, stock SysTick code
    .equ KNOB_CCW,      0x200000b0
    .equ KNOB_CW_SEEN,  0x20000178    @ steps the main loop has handled
    .equ KNOB_CCW_SEEN, 0x2000017c
    .equ GRAPH_STATE,   0x20001e0c    @ u8, iron state last seen by the graph
    .equ SCREEN_GRAPH,  0x13
    .equ BEEP_GRAPH,    6             @ iron state beep of the graph screen
    .equ BEEP_MAIN,     7             @ iron state beep of the main screen
    .equ BEEP_SHORT,    4             @ added beep types, see "patterns"
    .equ BEEP_TEMP,     5

    .text
@ --- VA2CST begin: hook ---
    .org 0x08012496 - 0x08010000      @ displayed temperature: always take the
    b.n     . + 0x86                  @ path that returns a value unchanged...
    .org 0x08012530 - 0x08010000
    .word   VARS + V_SHOWN            @ ...and make it the smoothed one
    .org 0x08012f96 - 0x08010000      @ knob event: one step at a time, stock
    adds.w  r1, r1, #1                @ code drops all steps but one
    .org 0x08012fae - 0x08010000
    adds.w  r1, r1, #1
    .org 0x08013436 - 0x08010000
    bl      beep_reached
@ --- VA2CST end: hook ---

@ --- VA2CST begin: Buzzer menu hooks ---
    .org 0x08015fc2 - 0x08010000      @ iron in or out: keep the 150 ms beep
    movs    r0, #BEEP_GRAPH
    .org 0x08016a4a - 0x08010000      @ label after a language change
    bl      buzzer_label
    .org 0x08016ee8 - 0x08010000      @ stock ON/OFF toggle
    b.w     buzzer_next
    .org 0x0801871e - 0x08010000      @ set temperature, knob up
    bl      knob_up
    .org 0x08018722 - 0x08010000
    nop
    .org 0x08018740 - 0x08010000      @ set temperature, knob down
    bl      knob_down
    .org 0x080189be - 0x08010000      @ iron states on the main screen:
    movs    r0, #BEEP_MAIN           @ keep the 150 ms beep
    .org 0x08018a4c - 0x08010000
    movs    r0, #BEEP_MAIN
    .org 0x08018a5e - 0x08010000
    movs    r0, #BEEP_MAIN
    .org 0x08018ab2 - 0x08010000
    movs    r0, #BEEP_MAIN
    .org 0x080196d0 - 0x08010000      @ set_beep_type
    b.w     beep_gate
    nop
@ --- VA2CST end: Buzzer menu hooks ---

@ --- VA2CST begin: Info screen version hook ---
    @ Replaces "bl view_set_p_str" for the Info screen only. The USB
    @ version string and the image header stay "1.37" for the updater.
    .org 0x08019dae - 0x08010000
    bl      info_version
@ --- VA2CST end: Info screen version hook ---

@ --- VA2CST begin: Buzzer label at power-up ---
    .org 0x08019ff6 - 0x08010000
    bl      buzzer_label
@ --- VA2CST end: Buzzer label at power-up ---

@ --- VA2CST begin: power-up beep ---
    .org 0x0801a1de - 0x08010000      @ keep the 150 ms beep
    movs    r0, #BEEP_SHORT
@ --- VA2CST end: power-up beep ---

@ --- VA2CST begin: wake-up hook ---
    @ Main loop, right after the button and rotary events are read
    .org 0x0801a1fa - 0x08010000
    bl      rest_wake
@ --- VA2CST end: wake-up hook ---

@ --- VA2CST begin: Buzzer menu ---
    @ Mode  Label  Keys, iron in or out  Temperature reached
    @  0    OFF    no                    no
    @  1    ON     yes                   yes
    @  2    TMP    no                    yes
    @  3    DEF    yes, stock 150 ms     no (same as the stock firmware)
    @ Any other value works like ON.
    .org 0x08039b00 - 0x08010000

    @ Beep patterns: pairs of (duration in ms, 1 = on / 0 = off), end = 0
tick:
    .word   TICK_MS, 1, TICK_GAP_MS, 0, 0
temp_beep:
    .word   TEMP_MS, 1, TEMP_MS, 0, TEMP_MS, 1, TEMP_MS, 0, 0
patterns:                             @ indexed by beep type
    .word   0
    .word   tick                      @ 1: keys and knob, was 150 ms
    .word   0x200000c4                @ 2: stock double
    .word   0x200000e4                @ 3: stock long, never used
    .word   0x200000b4                @ 4: stock short, 150 ms
    .word   temp_beep                 @ 5: temperature reached
label_def:
    .asciz  "DEF"
label_temp:
    .asciz  "TMP"                     @ 3 characters max
    .balign 4

    @ Same arguments as view_set_p_str; replaces "ON" in TMP and DEF modes
    .thumb_func
buzzer_label:
    ldr     r3, =BUZZER_MODE
    ldrb    r3, [r3]
    cmp     r3, #2
    it      eq
    ldreq   r2, =label_temp
    cmp     r3, #3
    it      eq
    ldreq   r2, =label_def
    b.w     view_set_p_str

    @ Replaces the stock ON/OFF toggle: OFF, ON, TMP, DEF
    .thumb_func
buzzer_next:
    push    {r4, lr}
    bl      get_view
    mov     r4, r0
    ldr     r3, =BUZZER_MODE
    ldrb    r0, [r3]
    adds    r0, r0, #1
    cmp     r0, #3
    bls     1f
    movs    r0, #0
1:  strb    r0, [r3]
    ldr     r3, =VARS                 @ preview the temperature beep
    movs    r1, #0
    cbz     r0, 2f                    @ OFF: none
    cmp     r0, #3
    beq     2f                        @ DEF: none
    movw    r1, #PREVIEW_MS
2:
    str     r1, [r3, #V_PREVIEW]
    ldr     r1, =LANG_STRINGS
    cmp     r0, #0
    ite     eq
    ldreq   r2, [r1, #0x74]           @ "OFF"
    ldrne   r2, [r1, #0x70]           @ "ON"
    movs    r1, #0x1c
    mov     r0, r4
    bl      buzzer_label
    pop     {r4, pc}

    @ Replaces set_beep_type, r0 = beep type. A beep already playing is
    @ never cut short, so that the buzzer cannot stay on.
    .thumb_func
beep_gate:
    @ Iron state beeps: do not repeat on the main screen what the graph
    @ screen has already announced
    cmp     r0, #BEEP_GRAPH
    blo     5f
    ldr     r1, =IRON_STATE
    ldrb    r1, [r1]
    adds    r1, r1, #1
    ldr     r2, =VARS + V_TOLD
    ldr     r3, [r2]
    cmp     r0, #BEEP_GRAPH
    bne     6f
    str     r1, [r2]
    b       7f
6:  movs    r0, #0
    str     r0, [r2]
    cmp     r1, r3
    beq     2f
7:  movs    r0, #BEEP_SHORT
5:
    ldr     r1, =BUZZER_MODE
    ldrb    r1, [r1]
    cbz     r1, 2f                    @ OFF
    cmp     r1, #3
    bne     3f
    cmp     r0, #BEEP_TEMP            @ DEF: no temperature beep,
    beq     2f
    cmp     r0, #1                    @ and stock beep for the keys
    it      eq
    moveq   r0, #BEEP_SHORT
    b       4f
3:  cmp     r0, #1                    @ knob: beep_reached makes the ticks
    bne     4f
    ldr     r2, =ROTARY_EVENT
    ldrb    r2, [r2]
    cbnz    r2, 2f
4:
    cmp     r0, #BEEP_TEMP
    beq     1f
    bhi     2f                        @ unknown type
    cmp     r1, #2
    beq     2f                        @ TMP: temperature only
1:  ldr     r2, =BEEP_ACTIVE
    ldr     r3, [r2]
    cbnz    r3, 2f
    ldr     r1, =patterns
    ldr.w   r1, [r1, r0, lsl #2]
    str     r1, [r2]
2:  bx      lr
    .ltorg
@ --- VA2CST end: Buzzer menu ---

@ --- VA2CST begin: wake the screen with the knob or a button ---
    @ The first event only turns the backlight on: it is swallowed so
    @ that no setting changes. The heater state is never touched.
    .balign 4
    .thumb_func
rest_wake:
    push    {r4, r5, r6, lr}
    ldr     r4, =VARS
    ldr     r5, =BUTTON_EVENT
    ldr     r6, =GPIOB_OCTL

    @ The graph screen beeps when the iron state is not the one it saw
    @ last time. Keep it up to date, so that opening it stays silent.
    ldrb    r0, [r5, #-10]            @ screen id
    cmp     r0, #SCREEN_GRAPH
    beq     1f
    ldr     r0, =IRON_STATE
    ldrb    r0, [r0]
    ldr     r1, =GRAPH_STATE
    strb    r0, [r1]
1:
    ldrb    r0, [r5]
    ldrb    r1, [r5, #1]              @ ROTARY_EVENT
    orrs    r0, r1
    beq     2f

    bl      sys_now
    str     r0, [r4, #V_WAKE]
    ldr     r0, [r6]
    lsls    r0, r0, #19               @ bit 12 -> sign
    bpl     3f                        @ already lit: normal event
    movs    r0, #0
    strb    r0, [r5]
    strb    r0, [r5, #1]
    ldr     r2, =KNOB_CW              @ waking up must not change a setting:
    ldrd    r0, r1, [r2]              @ forget the steps still waiting
    ldr     r2, =KNOB_CW_SEEN
    strd    r0, r1, [r2]
    movs    r0, #1
    bl      lcd_backlight
    b       3f

2:  @ No event: go dark again if the station is still in Screen Rest
    ldr     r0, =IRON_STATE
    ldrb    r0, [r0]
    cmp     r0, #3
    bne     3f
    ldr     r0, [r6]
    lsls    r0, r0, #19
    bmi     3f
    bl      sys_now
    ldr     r1, [r4, #V_WAKE]
    subs    r0, r0, r1
    movw    r1, #REST_WAKE_MS
    cmp     r0, r1
    bls     3f
    movs    r0, #0
    bl      lcd_backlight
3:
    pop     {r4, r5, r6, lr}
    b.w     iron_tasks                @ run the replaced stock call
    .ltorg
@ --- VA2CST end: wake the screen ---

@ --- VA2CST begin: no lost knob steps ---
    @ The event being handled is worth 5 C. Add the steps that came since,
    @ so the set temperature catches up in one redraw.
    @ r4 = set temperature. Stock code clamps it after we return.
    .thumb_func
knob_up:
    ldrb.w  r0, [r0, #0x2c]           @ replaced stock load
    ldr     r1, =KNOB_CCW
    ldr     r2, =KNOB_CCW_SEEN
    ldr     r1, [r1]
    ldr     r3, [r2]
    str     r1, [r2]
    subs    r1, r1, r3
    adds    r1, r1, #1
    add     r1, r1, r1, lsl #2        @ x 5
    add     r4, r4, r1
    bx      lr
    .thumb_func
knob_down:
    ldr     r1, =KNOB_CW
    ldr     r2, =KNOB_CW_SEEN
    ldr     r1, [r1]
    ldr     r3, [r2]
    str     r1, [r2]
    subs    r1, r1, r3
    adds    r1, r1, #1
    add     r1, r1, r1, lsl #2
    sub     r4, r4, r1
    cmp     r4, #100                  @ replaced stock compare
    bx      lr
    .ltorg
@ --- VA2CST end: no lost knob steps ---

@ --- VA2CST begin: new code in unused flash (0xFF padding) ---
    .balign 4
    .thumb_func
beep_reached:
    push    {r4, lr}
    ldr     r4, =VARS

    @ RAM here is not cleared by the stock startup code
    ldr     r0, [r4, #V_MAGIC]
    ldr     r1, =MAGIC
    cmp     r0, r1
    beq     1f
    str     r1, [r4, #V_MAGIC]
    movs    r0, #0
    str     r0, [r4, #V_PREVIEW]
    str     r0, [r4, #V_TICKS]
    str     r0, [r4, #V_KNOB]
    str     r0, [r4, #V_TOLD]
    str     r0, [r4, #V_AVG]
    str     r0, [r4, #V_SHOWN]
    b       rearm
1:
    @ Displayed temperature: average over about half a second, but never
    @ more than SHOW_LAG_C away from the measured one, so that a real
    @ change is visible at once. The regulation does not use it.
    ldr     r0, =TIP_TEMP
    ldrh    r0, [r0]
    lsls    r0, r0, #16
    ldr     r1, [r4, #V_AVG]
    subs    r2, r0, r1
    add     r1, r1, r2, asr #9        @ every 1 ms: time constant 512 ms
    subs    r2, r0, r1
    cmp     r2, #(SHOW_LAG_C << 16)
    it      gt
    subgt   r1, r0, #(SHOW_LAG_C << 16)
    cmn     r2, #(SHOW_LAG_C << 16)
    it      lt
    addlt   r1, r0, #(SHOW_LAG_C << 16)
    str     r1, [r4, #V_AVG]

    @ Within 1.5 C of the target, show the target. Elsewhere, change the
    @ number only when the average is 0.75 C away from it.
    ldr     r0, =TARGET_TEMP
    ldrh    r0, [r0]
    sub     r2, r1, r0, lsl #16
    add     r2, r2, #0x18000
    cmp     r2, #0x30000
    bls     3f
    ldr     r0, [r4, #V_SHOWN]
    sub     r2, r1, r0, lsl #16
    add     r2, r2, #0xc000
    cmp     r2, #0x18000
    bls     3f
    add     r0, r1, #0x8000
    lsrs    r0, r0, #16
3:  str     r0, [r4, #V_SHOWN]

    @ One tick per knob step. The main loop is too slow for this: it
    @ sees a single event when several steps come during a redraw.
    ldr     r0, =KNOB_CW
    ldr     r1, [r0]
    ldr     r2, [r0, #4]              @ KNOB_CCW
    adds    r1, r1, r2
    ldr     r2, [r4, #V_KNOB]
    str     r1, [r4, #V_KNOB]
    ldr     r3, [r4, #V_TICKS]
    cbz     r1, 9f                    @ just powered up
    subs    r1, r1, r2
    add     r3, r3, r1
    cmp     r3, #TICK_QUEUE
    it      hi
    movhi   r3, #TICK_QUEUE
9:  ldr     r0, =BUZZER_MODE
    ldrb    r0, [r0]
    cbz     r0, 7f                    @ OFF
    subs    r0, r0, #2
    cmp     r0, #1
    bhi     8f                        @ not TMP nor DEF
7:  movs    r3, #0
8:  cbz     r3, 6f
    ldr     r0, =BEEP_ACTIVE
    ldr     r1, [r0]
    cbnz    r1, 6f
    ldr     r1, =tick
    str     r1, [r0]
    subs    r3, r3, #1
6:  str     r3, [r4, #V_TICKS]

    @ Buzzer menu preview
    ldr     r0, [r4, #V_PREVIEW]
    cbz     r0, 2f
    subs    r0, r0, #1
    str     r0, [r4, #V_PREVIEW]
    bne     2f
    movs    r0, #BEEP_TEMP
    bl      set_beep_type
2:
    ldr     r0, =IRON_STATE
    ldrb    r0, [r0]
    cmp     r0, #0
    bne     rearm                     @ in stand, asleep or no iron

    @ Ignore the stand-by target until the real one is restored
    ldr     r0, =TARGET_TEMP
    ldrh    r0, [r0]
    ldr     r1, =SET_TEMP
    ldrh    r1, [r1]
    cmp     r0, r1
    bne     not_ready
    ldr     r2, =TIP_TEMP
    ldrh    r2, [r2]
    subs    r2, r2, r0                @ r2 = tip - target, signed

    @ New set temperature (or iron just lifted): if the tip is not there
    @ yet, arm the beep again and remember in which direction it must go
    ldr     r1, [r4, #V_LAST_SET]
    cmp     r1, r0
    beq     5f
    str     r0, [r4, #V_LAST_SET]
    movs    r3, #0
    str     r3, [r4, #V_COUNT]
    cbz     r1, 3f                    @ just lifted: no quiet time
    movw    r3, #SETTLE_MS
3:  str     r3, [r4, #V_SETTLE]
    movs    r3, #0
    cmp     r2, #MARGIN_C
    bgt     4f
    cmn     r2, #MARGIN_C
    bge     5f                        @ already in range: nothing to arm
    str     r3, [r4, #V_DONE]
    str     r3, [r4, #V_COOLING]
    b       5f
4:  str     r3, [r4, #V_DONE]
    movs    r3, #1
    str     r3, [r4, #V_COOLING]
5:
    ldr     r3, [r4, #V_SETTLE]
    cbz     r3, 6f
    subs    r3, r3, #1
    str     r3, [r4, #V_SETTLE]
6:
    ldr     r0, [r4, #V_DONE]
    cmp     r0, #0
    bne     done                      @ already beeped for this setting

    ldr     r0, [r4, #V_COOLING]
    cbnz    r0, 7f
    cmn     r2, #MARGIN_C
    blt     not_ready                 @ still too cold
    b       8f
7:  cmp     r2, #MARGIN_C
    bgt     not_ready                 @ still too hot
8:
    ldr     r0, [r4, #V_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #V_COUNT]
    cmp     r0, #HOLD_MS
    blo     done
    ldr     r0, [r4, #V_SETTLE]
    cbnz    r0, done                  @ the knob is still being turned

    ldr     r0, =BEEP_ACTIVE
    ldr     r0, [r0]
    cbnz    r0, done                  @ wait for the current beep to end

    movs    r0, #1
    str     r0, [r4, #V_DONE]
    movs    r0, #BEEP_TEMP            @ ignored when the Buzzer is OFF
    bl      set_beep_type
    b       done

rearm:
    movs    r0, #0
    str     r0, [r4, #V_DONE]
    str     r0, [r4, #V_LAST_SET]
    str     r0, [r4, #V_SETTLE]
not_ready:
    movs    r0, #0
    str     r0, [r4, #V_COUNT]
done:
    pop     {r4, lr}
    b.w     do_beep                   @ run the replaced stock call
    .ltorg

    .thumb_func
info_version:
    movs    r3, #132                  @ widen the text box, 48 -> 132 px
    strh.w  r3, [r0, #0x86]           @ r0 = Info view, element 4, width

    @ Element 5 is the "Hardware:" label: make it a wrapping box that
    @ also carries the list of mods (22 characters per line)
    movs    r3, #109
    strh.w  r3, [r0, #0xa4]           @ y       (text still starts at 125)
    movw    r3, #264
    strh.w  r3, [r0, #0xa6]           @ width
    movs    r3, #56
    strh.w  r3, [r0, #0xa8]           @ height, 3 lines
    ldr     r3, =mod_list
    str.w   r3, [r0, #0xbc]           @ text pointer

    ldr     r2, =mod_version
    b.w     view_set_p_str
    .ltorg
mod_version:
    .asciz  "1.37 VA2CST"             @ 11 chars max to fit the screen
mod_list:
    .ascii  "Hardware:             "
    .ascii  "Mods v0.0: Beep Wake  "       @ build.py writes the real text
    .asciz  "      Temp Font Logo   "
    .balign 4
patch_end:
@ --- VA2CST end: new code ---
