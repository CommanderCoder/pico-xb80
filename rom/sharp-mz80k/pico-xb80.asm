; ============================================================================
; Sharp MZ-80K Pico-XB80 SD Card File Access Menu (<= 2 KB, 0F000H-0F7FFH)
; ============================================================================
; Assembled to roms/mz80k/pico_xb80.rom. Launched via Monitor "FD" command.
;
; Memory Map:
;   0F000H        00H byte required by Monitor FD loader
;   0F001H        JP INIT (menu entry)
;   0F004H-0F010H ENT1-ENT5 jump table for patched BASIC/Monitor tape calls
;   0F013H-0FDFFH Program code and strings (<= 3.5 KB)
;   0FE00H-0FFFFH 512-byte read-only burst window for LDIR block loads
;   I/O 0F8H-0FBH Pico-XB80 isolated I/O mailbox (hardware / tools/pico_emu.lua)
;
;   0C800H-0C820H WORKING_STORE (33B)   0C830H-0C94FH PAGE_BUFFER (16*18B)
;   0C950H-0C95FH ATTR_BUFFER (16B)     0CB20H PAGE_VAR   0CB21H CURSOR_VAR
;   0CB22H CACHED_PAGE (0FFH=invalid)   0CB23H CACHED_COUNT
;   0CB24H FILE_ATTR                    0CB30H BASIC_LOAD_NAME (18B)
;   0CB42H BASIC_LOAD_PENDING (1=pending bare LOAD)
; ============================================================================

GETL            EQU 0003H
LETLN           EQU 0006H
PRNTS           EQU 000CH
MON_VIDEO       EQU 0012H
MON_MESSAGE     EQU 0015H
MON_STRING      EQU 0018H
MON_GETKEY      EQU 001BH
MONITOR_80K     EQU 0082H
PRTWRD          EQU 03BAH
PRTBYT          EQU 03C3H
HLHEX           EQU 0410H
TWOHEX          EQU 041FH
ADCN            EQU 0BB9H
DISPCH          EQU 0DB5H

IBUFE           EQU 10F0H
FNAME           EQU 10F1H
FSIZE           EQU 1102H
EADRS           EQU 1102H
SADRS           EQU 1104H
EXEAD           EQU 1106H
CURSOR          EQU 1171H
LBUF            EQU 11A3H
MBUF            EQU 11B0H

Z80_TO_PICO_DATA EQU 0F8H
Z80_TO_PICO_FLAG EQU 0F9H
PICO_TO_Z80_DATA EQU 0FAH
PICO_TO_Z80_FLAG EQU 0FBH
PICO_READY       EQU 0A5H
BURST_WINDOW     EQU 0FE00H

WORKING_STORE   EQU 0C800H
PAGE_BUFFER     EQU 0C830H
ATTR_BUFFER     EQU 0C950H
INDEX_BUFFER    EQU 0C960H
PAGE_VAR        EQU 0CB20H
CURSOR_VAR      EQU 0CB21H
CACHED_PAGE     EQU 0CB22H
CACHED_COUNT    EQU 0CB23H
FILE_ATTR       EQU 0CB24H
FILTER_CHR      EQU 0CB25H
TYPE_MODE       EQU 0CB26H
RUN_FLAG        EQU 0CB27H
DUMP_ADR        EQU 0CB28H
BASIC_LOAD_NAME EQU 11D0H
BASIC_LOAD_PEND EQU 11E2H
BASIC_AUTO_STEP EQU 11E3H
BASIC_GETL_CALL EQU 1281H
BASIC_GETL_SIG  EQU 127EH       ; Expected: 11 00 44 CD 03 00

ROWS_PER_PAGE   EQU 16
NAME_FIELD      EQU 18
ROW_START       EQU 2
MSG_ROW         EQU 23
TAG_COL         EQU 21
KEY_BREAK       EQU 64H
KEY_CR          EQU 66H

CMD_SAVE        EQU 080H
CMD_LOADNAME    EQU 081H
CMD_MSHED       EQU 091H
CMD_MSDAT       EQU 092H
CMD_MLHED       EQU 093H
CMD_MLDAT       EQU 094H
CMD_FILECOUNT   EQU 0A0H
CMD_DIRLIST     EQU 0A1H
CMD_LOADIDX     EQU 0A2H
CMD_DELIDX      EQU 0A3H

                ORG     0F000H
                DB      00H

                ORG     0F001H
START:
                JP      FDSTART

; Fixed tape-redirect jump table for filehandle_patch.py (0F004H-0F010H)
ENT1:           JP      MSHED           ; 0021H PHEAD
ENT2:           JP      MSDAT           ; 0024H PDATA
ENT3:           JP      MLHED           ; 0027H LHEAD
ENT4:           JP      MLDAT           ; 002AH LDATA
ENT5:           JP      MVRFY           ; 002DH CHECK

; ============================================================================
; Layer 3: Main Keyboard Loop
; ============================================================================
MAIN_LOOP:
                CALL    WAIT_KEY
                CP      KEY_BREAK
                JR      Z, DO_EXIT
                CP      KEY_CR
                JP      Z, DO_OPEN
                CP      0DH
                JP      Z, DO_OPEN
                CP      'W'
                JR      Z, DO_UP
                CP      'S'
                JR      Z, DO_DOWN
                CP      'A'
                JR      Z, DO_LEFT
                CP      'D'
                JR      Z, DO_RIGHT
                CP      'X'
                JR      Z, DO_OPEN
                CP      'L'
                JR      Z, DO_LOAD_ONLY
                CP      'V'
                JR      Z, DO_SAVE
                CP      'T'
                JR      Z, DO_TYPE
                CP      'F'
                JR      Z, DO_FILTER
                CP      'R'
                JR      Z, DO_DELETE
                CP      'H'
                JR      Z, DO_HELP
                CP      'Q'
                JR      NZ, MAIN_LOOP
DO_EXIT:
                CALL    CLEAR_SCREEN
                JP      MONITOR_80K

INIT:
                CALL    MB_RESET
                XOR     A
                LD      (PAGE_VAR), A
                LD      (CURSOR_VAR), A
                LD      (CACHED_COUNT), A
                LD      (FILTER_CHR), A
                LD      (TYPE_MODE), A
                LD      (BASIC_LOAD_PEND), A
                LD      (BASIC_AUTO_STEP), A
                DEC     A               ; 0FFH
                LD      (CACHED_PAGE), A
                CALL    CLEAR_SCREEN
                LD      HL, 0002H
                LD      DE, TITLE_MSG
                CALL    PRINT_AT
                LD      DE, MSG_LOADING
                CALL    SHOW_STATUS
                CALL    DRAW_SCREEN
                JR      MAIN_LOOP

DO_UP:          CALL    MOVE_UP
                JP      MAIN_LOOP
DO_DOWN:        CALL    MOVE_DOWN
                JP      MAIN_LOOP
DO_LEFT:        CALL    PAGE_LEFT
                JP      MAIN_LOOP
DO_RIGHT:       CALL    PAGE_RIGHT
                JP      MAIN_LOOP
DO_OPEN:        LD      A, 01H
                JR      DO_LOAD_GO
DO_LOAD_ONLY:   XOR     A
DO_LOAD_GO:     LD      (RUN_FLAG), A
                CALL    LOAD_SELECTED
                JP      MAIN_LOOP
DO_SAVE:        CALL    SAVE_PROMPT
                JP      MAIN_LOOP
DO_TYPE:        CALL    TOGGLE_TYPE
                JP      MAIN_LOOP
DO_FILTER:      CALL    SET_FILTER
                JP      MAIN_LOOP
DO_DELETE:      CALL    DELETE_SELECTED
                JP      MAIN_LOOP
DO_HELP:        CALL    SHOW_HELP
                JP      MAIN_LOOP

; ============================================================================
; Layer 1: Mailbox Transport (MB_*)
; ============================================================================
MB_RESET:
                XOR     A
                OUT     (Z80_TO_PICO_FLAG), A
MB_CLEAR_RX:
                XOR     A
                OUT     (PICO_TO_Z80_FLAG), A
                RET

MB_TX_BYTE:
                PUSH    BC
                LD      C, A
MB_TX_WAIT:     IN      A, (Z80_TO_PICO_FLAG)
                OR      A
                JR      NZ, MB_TX_WAIT
                LD      A, C
                OUT     (Z80_TO_PICO_DATA), A
                LD      A, 01H
                OUT     (Z80_TO_PICO_FLAG), A
                POP     BC
                RET

MB_RX_BYTE:
MB_RX_WAIT:     IN      A, (PICO_TO_Z80_FLAG)
                CP      PICO_READY
                JR      NZ, MB_RX_WAIT
                IN      A, (PICO_TO_Z80_DATA)
                PUSH    AF
                XOR     A
                OUT     (PICO_TO_Z80_FLAG), A
                POP     AF
                RET

MB_COMMAND:
                CALL    MB_TX_BYTE
                JR      MB_RX_BYTE

MB_TX_WORD:
                LD      A, (HL)
                CALL    MB_TX_BYTE
                INC     HL
                LD      A, (HL)
                INC     HL
                JR      MB_TX_BYTE

; Send CR-terminated name at HL: B=count, E=pad byte (00H or 20H)
MB_TX_PADDED:
                PUSH    BC
                PUSH    HL
                LD      C, 00H
MB_TP_LOOP:     LD      A, C
                OR      A
                JR      NZ, MB_TP_PAD
                LD      A, (HL)
                INC     HL
                CP      0DH
                JR      NZ, MB_TP_SEND
                LD      C, 01H
                BIT     5, E            ; 20H = IBF space-pad (don't send CR early)
                JR      Z, MB_TP_SEND
MB_TP_PAD:      LD      A, E
MB_TP_SEND:     CALL    MB_TX_BYTE
                DJNZ    MB_TP_LOOP
                POP     HL
                POP     BC
                RET

MB_TX_NAME:
                LD      B, 21H
                LD      E, 00H
                JR      MB_TX_PADDED

MB_TX_IBF_NAME:
                LD      B, 10H
                LD      E, 20H
                CALL    MB_TX_PADDED
                LD      A, 0DH
                JR      MB_TX_BYTE

MB_RX_HEADER:
                LD      HL, FNAME
                LD      B, 11H
MB_RH_LOOP:     CALL    MB_RX_BYTE
                LD      (HL), A
                INC     HL
                DJNZ    MB_RH_LOOP
                LD      HL, SADRS
                CALL    MB_RX_WORD
                LD      HL, FSIZE
                CALL    MB_RX_WORD
                LD      HL, EXEAD
MB_RX_WORD:
                CALL    MB_RX_BYTE
                LD      (HL), A
                INC     HL
                CALL    MB_RX_BYTE
                LD      (HL), A
                RET

MB_RX_BLOCK:
                PUSH    IX
                PUSH    BC
                ; Compute IX = 0D000H + row * 40 + col from CURSOR (L=col, H=row)
                LD      HL, (CURSOR)
                LD      A, H
                CP      25
                JR      C, MB_RB_ROWOK
                LD      A, 24
MB_RB_ROWOK:    LD      B, A
                LD      A, L
                CP      40
                JR      C, MB_RB_COLOK
                LD      A, 39
MB_RB_COLOK:    LD      C, A            ; C = col
                LD      HL, 0D000H
                LD      DE, 40
                LD      A, B
                OR      A
                JR      Z, MB_RB_ADDCOL
MB_RB_MUL:      ADD     HL, DE
                DJNZ    MB_RB_MUL
MB_RB_ADDCOL:   LD      E, C
                LD      D, 00H
                ADD     HL, DE
                PUSH    HL
                POP     IX              ; IX = VRAM cell at cursor
                LD      A, (IX+0)       ; save original VRAM char
                PUSH    AF
                LD      HL, (FSIZE)     ; HL = remaining bytes
                LD      DE, (SADRS)     ; DE = destination in Z80 RAM
MB_RB_LOOP:     LD      A, H
                OR      L
                JR      Z, MB_RB_DONE
                LD      A, 00FH         ; 'O' (open eye)
                BIT     1, H
                JR      Z, MB_RB_EYE
                LD      A, 02AH         ; '-' (closed eye)
MB_RB_EYE:      LD      (IX+0), A
                ; Compute chunk size BC = min(HL, 512), update HL = remaining
                LD      A, H
                CP      02H
                JR      NC, MB_RB_FULL
                LD      B, H
                LD      C, L
                LD      HL, 0000H
                JR      MB_RB_WAIT
MB_RB_FULL:     LD      BC, 0200H
                SUB     02H
                LD      H, A
MB_RB_WAIT:     IN      A, (PICO_TO_Z80_FLAG)
                CP      PICO_READY
                JR      NZ, MB_RB_WAIT
                PUSH    HL              ; save remaining bytes
                LD      HL, BURST_WINDOW
                LDIR                    ; copy BC bytes to (DE++) at 21 T-states/byte
                XOR     A
                OUT     (PICO_TO_Z80_FLAG), A
                POP     HL
                JR      MB_RB_LOOP
MB_RB_DONE:     POP     AF
                LD      (IX+0), A       ; restore original VRAM char
                POP     BC
                POP     IX
                RET

MB_TX_BLOCK:
                LD      HL, (EADRS)
                EX      DE, HL
                LD      HL, (SADRS)
MB_TB_LOOP:     LD      A, (HL)
                CALL    MB_TX_BYTE
                LD      A, H
                CP      D
                JR      NZ, MB_TB_NEXT
                LD      A, L
                CP      E
                RET     Z
MB_TB_NEXT:     INC     HL
                JR      MB_TB_LOOP

; ============================================================================
; Layer 1: SD Card Operations (SD_*)
; ============================================================================
SD_GET_COUNT:
                DI
                LD      A, CMD_FILECOUNT
                CALL    MB_COMMAND
                OR      A
                JR      NZ, SGC_ERR
                CALL    MB_RX_BYTE
                EI
                RET
SGC_ERR:        XOR     A
                EI
                RET

; Send index command A with index E; returns Z on success (both statuses == 0)
SD_CMD_IDX:
                CALL    MB_COMMAND
                OR      A
                RET     NZ
                LD      A, E
                CALL    MB_COMMAND
                OR      A
                RET

SD_GET_ENTRY:
                PUSH    BC
                PUSH    DE
                PUSH    HL
                DI
                LD      E, A
                LD      A, CMD_DIRLIST
                CALL    SD_CMD_IDX
                JR      NZ, SGE_ERR
                CALL    MB_RX_BYTE
                LD      (FILE_ATTR), A
                LD      HL, WORKING_STORE
                LD      B, 20H
SGE_RX:         CALL    MB_RX_BYTE
                OR      A
                JR      Z, SGE_TERM
                LD      (HL), A
                INC     HL
                DJNZ    SGE_RX
SGE_TERM:       LD      (HL), 0DH
                EI
                POP     HL
                POP     DE
                POP     BC
                RET
SGE_ERR:        XOR     A
                LD      (FILE_ATTR), A
                LD      HL, WORKING_STORE
                JR      SGE_TERM

SD_LOAD_FILE:
                DI
                LD      E, A
                LD      A, CMD_LOADIDX
                CALL    SD_CMD_IDX
                JR      NZ, SLF_RET
SD_FINISH_LOAD:
                CALL    MB_RX_HEADER
                CALL    MB_RX_BLOCK
                CALL    PATCH_TAPE_CALLS
                XOR     A
SLF_RET:        EI
                RET

; SD_LOAD_BY_NAME: Input HL = CR-terminated filename; returns A = 0 on success
SD_LOAD_BY_NAME:
                DI
                PUSH    HL
                LD      A, CMD_LOADNAME
                CALL    MB_COMMAND
                OR      A
                POP     HL
                JR      NZ, SLF_RET
                CALL    MB_TX_NAME
                CALL    MB_RX_BYTE
                OR      A
                JR      NZ, SLF_RET
                JR      SD_FINISH_LOAD

; PATCH_TAPE_CALLS: Scan [SADRS .. SADRS+FSIZE-3] for CALL 0021H..002DH
; and redirect to F004H..F010H (new_lo = old_lo - 1DH, new_hi = F0H).
PATCH_TAPE_CALLS:
                LD      HL, (FSIZE)
                LD      DE, 0003H
                AND     A
                SBC     HL, DE
                RET     C
                INC     HL              ; HL = FSIZE - 2 (number of 3-byte windows)
                EX      DE, HL          ; DE = remaining windows
                LD      HL, (SADRS)
PTC_LP:         LD      A, D
                OR      E
                RET     Z
                LD      A, (HL)
                CP      0CDH            ; CALL opcode?
                JR      NZ, PTC_NEXT
                INC     HL
                LD      C, (HL)         ; low byte
                INC     HL
                LD      A, (HL)         ; high byte
                DEC     HL
                DEC     HL
                OR      A               ; high byte == 00H?
                JR      NZ, PTC_NEXT
                LD      A, C
                CP      21H
                JR      Z, PTC_HIT
                CP      24H
                JR      Z, PTC_HIT
                CP      27H
                JR      Z, PTC_HIT
                CP      2AH
                JR      Z, PTC_HIT
                CP      2DH
                JR      NZ, PTC_NEXT
PTC_HIT:        SUB     1DH             ; 21H->04H, 24H->07H, ..., 2DH->10H
                INC     HL
                LD      (HL), A
                INC     HL
                LD      (HL), 0F0H
                DEC     HL
                DEC     HL
PTC_NEXT:       INC     HL
                DEC     DE
                JR      PTC_LP

; ============================================================================
; ENT1-ENT5: Patched BASIC / Monitor Tape Call Handlers (091H-094H)
; ============================================================================
MSHED:
                DI
                PUSH    DE
                PUSH    BC
                PUSH    HL
                LD      A, (FNAME)
                CP      0DH
                JP      Z, M_ERR
                LD      A, CMD_MSHED
                CALL    MB_COMMAND
                OR      A
                JP      NZ, M_ERR
                LD      HL, IBUFE
                LD      B, 80H
MSH_LP:         LD      A, (HL)
                CALL    MB_TX_BYTE
                INC     HL
                DJNZ    MSH_LP
                CALL    MB_RX_BYTE
                OR      A
                JP      NZ, M_ERR
                JP      M_OK

MSDAT:
                DI
                PUSH    DE
                PUSH    BC
                PUSH    HL
                LD      A, CMD_MSDAT
                CALL    MB_COMMAND
                OR      A
                JP      NZ, M_ERR
                LD      HL, FSIZE
                CALL    MB_TX_WORD
                CALL    MB_RX_BYTE
                OR      A
                JP      NZ, M_ERR
                LD      DE, (FSIZE)
                LD      HL, (SADRS)
MSD_LP:         LD      A, D
                OR      E
                JP      Z, M_OK
                LD      A, (HL)
                CALL    MB_TX_BYTE
                INC     HL
                DEC     DE
                JR      MSD_LP

MLHED:
                DI
                PUSH    DE
                PUSH    BC
                PUSH    HL
                ; Detect BASIC SP-5025 caller:
                ;   1) return address high byte in 12H..41H (0x1200-0x41FF)
                ;   2) IS_SP5025 resident signature matches
                ;   3) 458EH <= 01H
                LD      HL, 0007H
                ADD     HL, SP
                LD      A, (HL)
                CP      12H
                JP      C, MLH_PROMPT
                CP      42H
                JP      NC, MLH_PROMPT
                CALL    IS_SP5025
                JP      NZ, MLH_PROMPT
                LD      A, (458EH)
                CP      02H
                JP      NC, MLH_PROMPT

                LD      DE, MBUF+9
                OR      A
                JR      NZ, MLH_CPY
                ; Bare LOAD in BASIC: use pending menu selection if available
                LD      A, (BASIC_LOAD_PEND)
                OR      A
                JP      Z, M_ERR
                XOR     A
                LD      (BASIC_LOAD_PEND), A
                LD      HL, BASIC_LOAD_NAME
                LD      B, 11H
                JR      MLH_LP
MLH_CPY:        LD      HL, (458FH)
                LD      B, 10H
MLH_LP:         LD      A, (HL)
                CP      22H
                JR      Z, MLH_END
                CP      0DH
                JR      Z, MLH_END
                CP      20H
                JR      C, MLH_END
                LD      (DE), A
                INC     HL
                INC     DE
                DJNZ    MLH_LP
MLH_END:        LD      A, 0DH
                LD      (DE), A
                ; Intercept LOAD "?" (all BASIC) or LOAD "x?" (BASIC starting with x)
                LD      A, (MBUF+9)
                CP      0DH
                JP      Z, MLH_SEND
                CP      '?'
                JR      NZ, MLH_CHK_X
                LD      A, (MBUF+10)
                CP      0DH
                JP      NZ, MLH_SEND
                LD      D, 00H          ; D = 0: no prefix filter
                JR      MLH_DIR
MLH_CHK_X:      LD      E, A
                LD      A, (MBUF+10)
                CP      '?'
                JP      NZ, MLH_SEND
                LD      A, (MBUF+11)
                CP      0DH
                JP      NZ, MLH_SEND
                LD      A, E
                CALL    UPCASE
                LD      D, A            ; D = uppercase filter char
MLH_DIR:        PUSH    DE
                CALL    SD_GET_COUNT
                POP     DE
                OR      A
                JP      Z, M_ERR
                LD      B, A
                LD      C, 00H
MLH_DIR_LP:     LD      A, C
                CALL    SD_GET_ENTRY
                LD      A, (FILE_ATTR)
                CP      02H             ; Show BASIC programs (attr == 02H)
                JR      NZ, MLH_DIR_NX
                LD      A, D
                OR      A
                JR      Z, MLH_DIR_PR
                LD      A, (WORKING_STORE)
                CALL    UPCASE
                CP      D
                JR      NZ, MLH_DIR_NX
MLH_DIR_PR:     PUSH    BC
                PUSH    DE
                LD      DE, WORKING_STORE
                CALL    MON_MESSAGE
                CALL    LETLN
                POP     DE
                POP     BC
MLH_DIR_NX:     INC     C
                DJNZ    MLH_DIR_LP
                ; Jump straight to SP-5025 READY loop (1274H resets SP)
                CALL    IS_SP5025
                JP      NZ, M_ERR
                EI
                JP      1274H

; MC program caller: prompt user for filename on a fresh line
MLH_PROMPT:
                EI
                LD      DE, MSG_LOAD_FILE
                CALL    MON_MESSAGE
                CALL    LETLN
                LD      DE, LBUF
                CALL    GETL
                DI
                LD      A, (LBUF)
                CP      1BH             ; BREAK cancels
                JP      Z, M_ERR
                CP      0DH             ; Empty cancels
                JP      Z, M_ERR
                LD      HL, LBUF
                LD      DE, MBUF+9
                LD      B, 10H
MLH_MC_LP:      LD      A, (HL)
                CP      0DH
                JR      Z, MLH_MC_END
                LD      (DE), A
                INC     HL
                INC     DE
                DJNZ    MLH_MC_LP
MLH_MC_END:     LD      A, 0DH
                LD      (DE), A

MLH_SEND:
                LD      DE, MBUF+9
                CALL    MON_MESSAGE
                CALL    LETLN
                LD      A, CMD_MLHED
                CALL    MB_COMMAND
                OR      A
                JR      NZ, M_ERR
                LD      HL, MBUF+9
                CALL    MB_TX_NAME
                CALL    MB_RX_BYTE
                OR      A
                JR      NZ, M_ERR
                CALL    MB_RX_BYTE
                OR      A
                JR      NZ, M_ERR
                LD      HL, IBUFE
                LD      B, 80H
MLH_HDR:        CALL    MB_RX_BYTE
                LD      (HL), A
                INC     HL
                DJNZ    MLH_HDR
                CALL    MB_RX_BYTE
                OR      A
                JP      NZ, M_ERR
                ; If BASIC requested a specific name (458EH != 0), write MBUF+9
                ; (0DH-terminated) to FNAME so space-padded IBF headers match.
                LD      A, (458EH)
                OR      A
                JR      Z, M_OK
                LD      HL, MBUF+9
                LD      DE, FNAME
                LD      B, 11H
MLH_FN:         LD      A, (HL)
                LD      (DE), A
                INC     HL
                INC     DE
                CP      0DH
                JR      Z, M_OK
                DJNZ    MLH_FN
                JR      M_OK

MLDAT:
                DI
                PUSH    DE
                PUSH    BC
                PUSH    HL
                LD      A, CMD_MLDAT
                CALL    MB_COMMAND
                OR      A
                JR      NZ, M_ERR
                CALL    MB_RX_BYTE
                OR      A
                JR      NZ, M_ERR
                CALL    MB_RX_BYTE
                OR      A
                JR      NZ, M_ERR
                LD      HL, FSIZE
                CALL    MB_TX_WORD
                CALL    MB_RX_BLOCK
                CALL    MB_RX_BYTE
                OR      A
                JR      NZ, M_ERR
M_OK:           EI
                POP     HL
                POP     BC
                POP     DE
                XOR     A
                RET
M_ERR:          EI
                POP     HL
                POP     BC
                POP     DE
                LD      A, 02H
                SCF
                RET

MVRFY:          XOR     A
                RET

SD_SAVE_FILE:
                DI
                PUSH    HL
                LD      A, CMD_SAVE
                CALL    MB_COMMAND
                OR      A
                POP     HL
                JR      NZ, SSF_RET
                CALL    MB_TX_NAME
                CALL    MB_TX_IBF_NAME
                LD      HL, SADRS
                CALL    MB_TX_WORD
                LD      HL, EADRS
                CALL    MB_TX_WORD
                LD      HL, EXEAD
                CALL    MB_TX_WORD
                CALL    MB_RX_BYTE
                OR      A
                JR      NZ, SSF_RET
                CALL    MB_TX_BLOCK
                XOR     A
SSF_RET:        EI
                RET

; ============================================================================
; Layer 2: Page Cache (GET_PAGE)
; ============================================================================
GET_PAGE:
                LD      E, A
                LD      A, (CACHED_PAGE)
                CP      E
                JR      Z, GP_HIT
                PUSH    DE
                CALL    SD_GET_COUNT
                LD      C, A            ; C = live total on SD
                POP     DE
                LD      A, E
                ADD     A, A
                ADD     A, A
                ADD     A, A
                ADD     A, A
                LD      B, A            ; B = matches to skip (page * 16)
                XOR     A
                LD      (CACHED_COUNT), A
                LD      D, A            ; D = current SD index (0..C-1)
                LD      HL, PAGE_BUFFER
GP_LOOP:        LD      A, D
                CP      C
                JR      NC, GP_DONE
                CALL    SD_GET_ENTRY
                CALL    ENTRY_MATCH
                JR      NZ, GP_SKIP
                LD      A, B
                OR      A
                JR      Z, GP_KEEP
                DEC     B               ; Skip match on earlier page
                JR      GP_SKIP
GP_KEEP:        PUSH    HL
                CALL    COPY_SLOT       ; Also stores ATTR_BUFFER & INDEX_BUFFER
                POP     HL
                PUSH    DE
                LD      DE, NAME_FIELD
                ADD     HL, DE
                POP     DE
                LD      A, (CACHED_COUNT)
                INC     A
                LD      (CACHED_COUNT), A
                CP      ROWS_PER_PAGE
                JR      Z, GP_DONE
GP_SKIP:        INC     D
                JR      GP_LOOP
GP_DONE:        LD      A, E
                LD      (CACHED_PAGE), A
GP_HIT:         LD      A, (CACHED_COUNT)
                LD      HL, PAGE_BUFFER
                RET

; Returns Z if WORKING_STORE/FILE_ATTR pass TYPE_MODE and FILTER_CHR
ENTRY_MATCH:
                PUSH    BC
                LD      A, (TYPE_MODE)
                OR      A
                JR      Z, EM_CHR
                LD      B, A            ; 1=BAS, 2=MC, 3=OTH
                LD      A, (FILE_ATTR)
                CP      02H             ; BASIC
                JR      Z, EM_BAS
                CP      01H             ; M-CODE
                JR      Z, EM_MC
                LD      A, 03H
                JR      EM_CMP
EM_BAS:         LD      A, 01H
                JR      EM_CMP
EM_MC:          LD      A, 02H
EM_CMP:         CP      B
                JR      NZ, EM_NO
EM_CHR:         LD      A, (FILTER_CHR)
                OR      A
                JR      Z, EM_YES
                LD      B, A
                LD      A, (WORKING_STORE)
                CALL    UPCASE
                CP      B
                JR      NZ, EM_NO
EM_YES:         POP     BC
                XOR     A
                RET
EM_NO:          POP     BC
                LD      A, 01H
                OR      A
                RET

UPCASE:         CP      'a'
                RET     C
                CP      'z'+1
                RET     NC
                AND     5FH
                RET

; Copy WORKING_STORE to HL, save FILE_ATTR and D (SD index) in slot CACHED_COUNT
COPY_SLOT:
                PUSH    BC
                PUSH    DE
                PUSH    HL
                LD      A, (CACHED_COUNT)
                LD      C, A
                LD      B, 00H
                LD      HL, ATTR_BUFFER
                ADD     HL, BC
                LD      A, (FILE_ATTR)
                LD      (HL), A
                LD      HL, INDEX_BUFFER
                ADD     HL, BC
                LD      (HL), D         ; Real SD file index
                POP     HL
                LD      DE, WORKING_STORE
                LD      B, 11H
CS_COPY:        LD      A, (DE)
                LD      (HL), A
                INC     DE
                INC     HL
                CP      0DH
                JR      Z, CS_DONE
                DJNZ    CS_COPY
                LD      (HL), 0DH
CS_DONE:        POP     DE
                POP     BC
                RET

; ============================================================================
; Layer 3: UI & Actions
; ============================================================================
MOVE_UP:
                LD      A, (CURSOR_VAR)
                OR      A
                RET     Z
                CALL    CLEAR_ARROW
                DEC     A
                LD      (CURSOR_VAR), A
                CALL    DRAW_ARROW
                JR      KEY_DELAY

MOVE_DOWN:
                LD      A, (CACHED_COUNT)
                OR      A
                RET     Z
                DEC     A
                LD      C, A
                LD      A, (CURSOR_VAR)
                CP      C
                RET     NC
                CALL    CLEAR_ARROW
                INC     A
                LD      (CURSOR_VAR), A
                CALL    DRAW_ARROW
KEY_DELAY:      LD      BC, 2000H       ; ~106ms @ 2MHz to pace held W/S repeat
KD_LP:          DEC     BC
                LD      A, B
                OR      C
                JR      NZ, KD_LP
                RET

PAGE_LEFT:
                LD      A, (PAGE_VAR)
                OR      A
                RET     Z
                DEC     A
                LD      (PAGE_VAR), A
                XOR     A
                LD      (CURSOR_VAR), A
                LD      DE, MSG_LOADING
                CALL    SHOW_STATUS
                JP      DRAW_SCREEN

PAGE_RIGHT:
                LD      DE, MSG_LOADING
                CALL    SHOW_STATUS
                LD      A, (PAGE_VAR)
                INC     A
                CALL    GET_PAGE
                OR      A
                JR      NZ, PR_OK
                LD      A, (PAGE_VAR)
                CALL    GET_PAGE
                JP      CLEAR_MSG_ROW
PR_OK:          LD      A, (PAGE_VAR)
                INC     A
                LD      (PAGE_VAR), A
                XOR     A
                LD      (CURSOR_VAR), A
                JP      DRAW_SCREEN

LOAD_SELECTED:
                LD      A, (CACHED_COUNT)
                OR      A
                RET     Z
                LD      DE, MSG_LOADING
                CALL    SHOW_STATUS
                ; If RUN_FLAG == 1 and attr == 02H (BASIC), autorun via SP-5025
                LD      A, (RUN_FLAG)
                OR      A
                JR      Z, LS_LOAD_RAW
                LD      HL, ATTR_BUFFER
                CALL    GET_SEL_BUF
                CP      02H
                JR      Z, LS_BASIC
LS_LOAD_RAW:
                LD      HL, INDEX_BUFFER
                CALL    GET_SEL_BUF     ; Real SD index
                CALL    SD_LOAD_FILE
                OR      A
                JP      NZ, IO_ERR_MSG
                CALL    CLEAR_SCREEN
                LD      A, (RUN_FLAG)
                OR      A
                JR      Z, LS_NORUN
                LD      HL, (EXEAD)
                JP      (HL)
LS_NORUN:       LD      DE, MSG_LOADED
                CALL    MON_MESSAGE
                LD      HL, (SADRS)
                CALL    PRTWRD
                CALL    LETLN
                JP      MONITOR_80K

LS_BASIC:
                ; Save selected name into BASIC_LOAD_NAME for bare LOAD
                LD      A, (CURSOR_VAR)
                LD      HL, PAGE_BUFFER
                LD      DE, NAME_FIELD
LS_MUL:         OR      A
                JR      Z, LS_CPY
                ADD     HL, DE
                DEC     A
                JR      LS_MUL
LS_CPY:         LD      DE, BASIC_LOAD_NAME
                LD      BC, NAME_FIELD
                LDIR
                LD      A, 01H
                LD      (BASIC_LOAD_PEND), A
                LD      HL, BASIC_ROM_NAME
                CALL    SD_LOAD_BY_NAME
                OR      A
                JP      NZ, IO_ERR_MSG
                CALL    CLEAR_SCREEN
                ; Verify SP-5025 resident signature + unpatched GETL before patching
                CALL    IS_SP5025
                JR      NZ, LS_MANUAL
                LD      HL, (BASIC_GETL_CALL + 1)
                LD      A, L
                CP      03H
                JR      NZ, LS_MANUAL
                LD      A, H
                OR      A
                JR      NZ, LS_MANUAL
                LD      HL, AUTO_GETL
                LD      (BASIC_GETL_CALL + 1), HL
                LD      A, 01H
                LD      (BASIC_AUTO_STEP), A
                JR      LS_GO
LS_MANUAL:      LD      DE, MSG_TYPE_LOAD
                CALL    MON_MESSAGE
                CALL    LETLN
LS_GO:          LD      HL, (EXEAD)
                JP      (HL)

; IS_SP5025: Returns Z if SP-5025 signatures at 1274H and 127EH match
IS_SP5025:
                LD      HL, 1274H
                LD      DE, SP5025_SIG1
                LD      B, 04H
ISP_L1:         LD      A, (DE)
                CP      (HL)
                RET     NZ
                INC     HL
                INC     DE
                DJNZ    ISP_L1
                LD      HL, BASIC_GETL_SIG
                LD      DE, SP5025_SIG2
                LD      B, 04H
ISP_L2:         LD      A, (DE)
                CP      (HL)
                RET     NZ
                INC     HL
                INC     DE
                DJNZ    ISP_L2
                RET

; Autorun hook for SP-5025 READY prompt (replaces CALL 0003H at 1281H)
AUTO_GETL:
                LD      A, (BASIC_AUTO_STEP)
                CP      01H
                JR      Z, AG_LOAD
                CP      02H
                JR      Z, AG_RUN
                JP      GETL
AG_LOAD:        LD      A, 02H
                LD      (BASIC_AUTO_STEP), A
                LD      HL, STR_LOAD_CMD
                LD      BC, 05H
                LDIR
                RET
AG_RUN:         XOR     A
                LD      (BASIC_AUTO_STEP), A
                LD      HL, GETL
                LD      (BASIC_GETL_CALL + 1), HL
                LD      HL, STR_RUN_CMD
                LD      BC, 04H
                LDIR
                RET

SAVE_PROMPT:
                LD      DE, MSG_PSTART
                CALL    PROMPT_HEX
                RET     C
                LD      (SADRS), HL
                LD      DE, MSG_PEND
                CALL    PROMPT_HEX
                RET     C
                LD      (EADRS), HL
                ; Ensure END > START (prevent 64 KB wraparound)
                LD      BC, (SADRS)
                AND     A
                SBC     HL, BC
                JR      Z, SP_BAD_ADR
                JR      C, SP_BAD_ADR
                LD      DE, MSG_PEXEC
                CALL    PROMPT_HEX
                RET     C
                LD      (EXEAD), HL
                LD      DE, MSG_PNAME
                CALL    PROMPT_LINE
                RET     C
                LD      A, (LBUF + 6)
                CP      21H             ; Must start with printable non-space char
                JR      C, SP_BAD_NAM
                LD      HL, LBUF + 6
                CALL    SD_SAVE_FILE
                OR      A
                JR      NZ, IO_ERR_MSG
                LD      A, 0FFH
                LD      (CACHED_PAGE), A
                CALL    DRAW_SCREEN
                LD      DE, MSG_SVOK
                JR      SHOW_STATUS
SP_BAD_ADR:     LD      DE, MSG_BADADR
                JR      SHOW_STATUS
SP_BAD_NAM:     LD      DE, MSG_BADNAM
                JR      SHOW_STATUS

IO_ERR_MSG:     LD      DE, MSG_IOERR
SHOW_STATUS:    PUSH    DE
                CALL    CLEAR_MSG_ROW
                POP     DE
                JP      MON_MESSAGE

PROMPT_HEX:     CALL    PROMPT_LINE
                RET     C
                LD      DE, LBUF + 6
                CALL    HLHEX
                JR      C, PH_BAD
                LD      A, (LBUF + 10)  ; Require CR immediately after 4 hex digits
                CP      0DH
                RET     Z
PH_BAD:         LD      DE, MSG_BADADR
                CALL    SHOW_STATUS
                SCF
                RET

PROMPT_LINE:    PUSH    DE
                CALL    CLEAR_MSG_ROW
                POP     DE
                CALL    MON_MESSAGE
                LD      DE, LBUF
                CALL    GETL
                CALL    WAIT_RELEASE
                LD      A, (LBUF)
                CP      1BH
                JR      Z, PL_CANCEL
                LD      A, (LBUF + 6)
                CP      0DH
                JR      Z, PL_CANCEL
                AND     A
                RET
PL_CANCEL:      LD      DE, MSG_CANCEL
                CALL    SHOW_STATUS
                SCF
                RET

WAIT_KEY:       CALL    MON_GETKEY
                OR      A
                JR      Z, WAIT_KEY
                RET

WAIT_RELEASE:   CALL    MON_GETKEY
                OR      A
                JR      NZ, WAIT_RELEASE
                RET

GET_SEL_BUF:    LD      A, (CURSOR_VAR)
                LD      E, A
                LD      D, 00H
                ADD     HL, DE
                LD      A, (HL)
                RET

CLEAR_MSG_ROW:
                LD      HL, 0D000H + MSG_ROW * 40
                LD      B, 28H
                XOR     A
CMR_LP:         LD      (HL), A
                INC     HL
                DJNZ    CMR_LP
                LD      HL, MSG_ROW * 256
                LD      (CURSOR), HL
                RET

TOGGLE_TYPE:
                LD      A, (TYPE_MODE)
                INC     A
                AND     03H
                LD      (TYPE_MODE), A
RESET_REDRAW:   XOR     A
                LD      (PAGE_VAR), A
                LD      (CURSOR_VAR), A
                LD      A, 0FFH
                LD      (CACHED_PAGE), A
                JP      DRAW_SCREEN

SET_FILTER:
                LD      DE, MSG_FILTER
                CALL    SHOW_STATUS
SF_KEY:         CALL    WAIT_KEY
                CP      KEY_CR
                JR      Z, SF_CLR
                CP      0DH
                JR      Z, SF_CLR
                CALL    UPCASE
                CP      'A'
                JR      C, SF_KEY
                CP      'Z'+1
                JR      NC, SF_KEY
                JR      SF_SET
SF_CLR:         XOR     A
SF_SET:         LD      (FILTER_CHR), A
                JR      RESET_REDRAW

DELETE_SELECTED:
                LD      A, (CACHED_COUNT)
                OR      A
                RET     Z
                LD      HL, INDEX_BUFFER
                CALL    GET_SEL_BUF
                LD      E, A            ; Real SD index
                DI
                LD      A, CMD_DELIDX
                CALL    SD_CMD_IDX
                JR      NZ, DS_ERR
                EI
                LD      DE, MSG_DELQ
                CALL    SHOW_STATUS
                CALL    WAIT_KEY
                AND     5FH
                CP      'Y'
                JR      Z, DS_YES
                LD      A, 0FFH
                JR      DS_SEND
DS_YES:         XOR     A
DS_SEND:        DI
                CALL    MB_TX_BYTE
                CALL    MB_RX_BYTE
                EI
                OR      A
                JR      NZ, DS_CANC
                CALL    RESET_REDRAW
                LD      DE, MSG_DELOK
                JP      SHOW_STATUS
DS_CANC:        LD      DE, MSG_CANCEL
                JP      SHOW_STATUS
DS_ERR:         EI
                JP      IO_ERR_MSG

DRAW_SCREEN:
                LD      A, (PAGE_VAR)
                CALL    GET_PAGE
                CALL    CLEAR_SCREEN
                LD      HL, 0002H
                LD      DE, TITLE_MSG
                CALL    PRINT_AT
                LD      HL, 0102H
                LD      DE, HEADER_MSG
                CALL    PRINT_AT
                ; Show TYPE:<mode> and FIND:<chr> on row 1
                LD      HL, 010AH
                LD      DE, MSG_TYPE
                CALL    PRINT_AT
                LD      A, (TYPE_MODE)
                LD      DE, MSG_TALL
                OR      A
                JR      Z, DS_TP
                LD      DE, MSG_TBAS
                DEC     A
                JR      Z, DS_TP
                LD      DE, MSG_TMC
                DEC     A
                JR      Z, DS_TP
                LD      DE, MSG_TOTH
DS_TP:          LD      HL, 010FH
                CALL    PRINT_AT
                LD      HL, 0114H
                LD      DE, MSG_FIND
                CALL    PRINT_AT
                LD      HL, 011AH
                LD      (CURSOR), HL
                LD      A, (FILTER_CHR)
                OR      A
                JR      NZ, DS_FC
                LD      A, '-'
DS_FC:          CALL    MON_VIDEO
                LD      HL, 1801H
                LD      DE, FOOTER_MSG
                CALL    PRINT_AT

                LD      A, (CACHED_COUNT)
                OR      A
                JR      Z, DP_EMPTY
                LD      C, A
                LD      B, ROW_START
                LD      HL, PAGE_BUFFER
                LD      DE, ATTR_BUFFER
DP_ROW:         PUSH    BC
                PUSH    DE
                PUSH    HL
                EX      DE, HL
                LD      H, B
                LD      L, 02H
                CALL    PRINT_AT
                POP     HL
                POP     DE
                PUSH    DE
                PUSH    HL
                ; Print single-char type tag: B / M / ?
                LD      H, B
                LD      L, TAG_COL
                LD      (CURSOR), HL
                LD      A, (DE)
                LD      L, 'B'
                CP      02H
                JR      Z, DP_TAG
                LD      L, 'M'
                CP      01H
                JR      Z, DP_TAG
                LD      L, '?'
DP_TAG:         LD      A, L
                CALL    MON_VIDEO
                POP     HL
                POP     DE
                POP     BC
                DEC     C
                JR      Z, DRAW_ARROW
                INC     B
                INC     DE
                PUSH    DE
                LD      DE, NAME_FIELD
                ADD     HL, DE
                POP     DE
                JR      DP_ROW
DP_EMPTY:       LD      HL, ROW_START * 256 + 02H
                LD      DE, MSG_NOFIL
                JR      PRINT_AT

DRAW_ARROW:     LD      DE, ARROW_STR
                JR      ARROW_PUT
CLEAR_ARROW:    LD      DE, SPACE_STR
ARROW_PUT:      PUSH    AF
                LD      A, (CURSOR_VAR)
                ADD     A, ROW_START
                LD      H, A
                LD      L, 00H
                LD      (CURSOR), HL
                CALL    MON_MESSAGE
                POP     AF
                RET

CLEAR_SCREEN:   LD      A, 16H
                JP      MON_VIDEO

PRINT_AT:       LD      (CURSOR), HL
                JP      MON_STRING

SHOW_HELP:
                CALL    CLEAR_SCREEN
                LD      HL, HELP_TAB
                LD      B, HELP_LINES
                LD      C, 00H          ; C = screen row
SH_LP:          PUSH    BC
                PUSH    HL
                EX      DE, HL          ; DE = line string
                LD      H, C
                LD      L, 01H          ; Col 1
                CALL    PRINT_AT
                POP     HL
SH_NEXT:        LD      A, (HL)
                INC     HL
                CP      0DH
                JR      NZ, SH_NEXT
                POP     BC
                INC     C
                DJNZ    SH_LP
                CALL    WAIT_KEY
                JP      DRAW_SCREEN

; ============================================================================
; Monitor Command Dispatcher: *FD, *FDF, *FDS, *FDM, *FDW
; ============================================================================
FDSTART:
                CALL    MB_RESET
                LD      DE, LBUF
                LD      A, (DE)
                CP      '*'
                JR      NZ, FDS1
                INC     DE
FDS1:           LD      A, (DE)
                CP      'F'
                JP      NZ, INIT
                INC     DE
                LD      A, (DE)
                CP      'D'
                JP      NZ, INIT
                INC     DE
                LD      A, (DE)
                CP      0DH
                JR      Z, FDBOOT
                CP      20H
                JR      Z, FDBOOT
                CP      '/'
                JR      Z, FDBOOT
                CP      'F'
                JP      Z, INIT
                CP      'S'
                JP      Z, FDSAVE
                CP      'M'
                JP      Z, FDMEM
                CP      'W'
                JP      Z, FDWRITE
                CP      'X'
                JP      Z, FDXTEST
                LD      DE, MSG_CMD
                CALL    MON_MESSAGE
                CALL    LETLN
                JP      MONITOR_80K

; *FDX : display a test message
FDXTEST:
                LD      DE, MSG_FDX
                CALL    MON_MESSAGE
                CALL    LETLN
                JP      MONITOR_80K

; *FD : autoboot 0000.mzf
FDBOOT:
                LD      HL, DEFNAME
                CALL    SD_LOAD_BY_NAME
                OR      A
                JR      NZ, FD_ERR
                LD      HL, (EXEAD)
                JP      (HL)
FD_ERR:         LD      DE, MSG_IOERR
                CALL    MON_MESSAGE
                CALL    LETLN
                JP      MONITOR_80K

; *FDS saddr eaddr xaddr filename
FDSAVE:
                INC     DE
                INC     DE
                PUSH    DE
                CALL    HLHEX
                JR      C, FD_ADERR
                LD      (SADRS), HL
                POP     DE
                INC     DE
                INC     DE
                INC     DE
                INC     DE
                INC     DE
                PUSH    DE
                CALL    HLHEX
                JR      C, FD_ADERR
                PUSH    HL
                LD      BC, (SADRS)
                AND     A
                SBC     HL, BC
                POP     HL
                JR      Z, FD_ADERR
                JR      C, FD_ADERR
                LD      (EADRS), HL
                POP     DE
                INC     DE
                INC     DE
                INC     DE
                INC     DE
                INC     DE
                PUSH    DE
                CALL    HLHEX
                JR      C, FD_ADERR
                LD      (EXEAD), HL
                POP     DE
                INC     DE
                INC     DE
                INC     DE
                INC     DE
                INC     DE
                LD      A, (DE)
                CP      31H
                JR      C, FD_NMERR
                EX      DE, HL
                CALL    SD_SAVE_FILE
                OR      A
                JR      NZ, FD_ERR
                LD      DE, MSG_SVOK
                CALL    MON_MESSAGE
                CALL    LETLN
                JP      MONITOR_80K
FD_ADERR:       POP     DE
FD_ADERR2:      LD      DE, MSG_BADADR
                CALL    MON_MESSAGE
                CALL    LETLN
                JP      MONITOR_80K
FD_NMERR:       LD      DE, MSG_BADNAM
                CALL    MON_MESSAGE
                CALL    LETLN
                JP      MONITOR_80K

; *FDM saddr : dump memory, 128 bytes per screen
FDMEM:
                INC     DE
                INC     DE
                CALL    HLHEX
                JR      C, FD_ADERR2
                LD      (DUMP_ADR), HL
FDM_SCREEN:     LD      C, 10H
FDM_ROW:        LD      HL, (DUMP_ADR)
                CALL    PRTWRD
                CALL    PRNTS
                LD      HL, (DUMP_ADR)
                LD      B, 08H
FDM_HEX:        LD      A, (HL)
                CALL    PRTBYT
                CALL    PRNTS
                CALL    BRK_TEST
                JR      Z, FDM_END
                INC     HL
                DJNZ    FDM_HEX
                LD      HL, (DUMP_ADR)
                LD      B, 08H
FDM_CHR:        LD      A, (HL)
                CALL    PUTCHR
                CALL    BRK_TEST
                JR      Z, FDM_END
                INC     HL
                DJNZ    FDM_CHR
                LD      (DUMP_ADR), HL
                CALL    LETLN
                DEC     C
                JR      NZ, FDM_ROW
                CALL    PAGE_PROMPT
                CP      02H
                JR      Z, FDM_END
                CP      01H
                JR      NZ, FDM_SCREEN
                LD      HL, (DUMP_ADR)
                LD      DE, 0100H
                AND     A
                SBC     HL, DE
                LD      (DUMP_ADR), HL
                JR      FDM_SCREEN
FDM_END:        JP      MONITOR_80K

; *FDW saddr hexbytes
FDWRITE:
                INC     DE
                INC     DE
                CALL    HLHEX
                JR      C, FD_ADERR2
                INC     DE
                INC     DE
                INC     DE
                INC     DE
FDW_SKIP1:      LD      A, (DE)
                CP      0DH
                JR      Z, FDW_END
                CP      20H
                JR      NZ, FDW_BYTE
                INC     DE
                JR      FDW_SKIP1
FDW_BYTE:       CALL    TWOHEX
                JR      C, FDW_PROMPT
                LD      (HL), A
                INC     HL
FDW_SKIP2:      LD      A, (DE)
                CP      0DH
                JR      Z, FDW_PROMPT
                CP      20H
                JR      NZ, FDW_BYTE
                INC     DE
                JR      FDW_SKIP2
FDW_PROMPT:     LD      DE, MSG_FDW
                CALL    MON_MESSAGE
                CALL    PRTWRD
                CALL    PRNTS
                LD      DE, LBUF
                CALL    GETL
                LD      A, (LBUF)
                CP      1BH
                JR      Z, FDW_END
                LD      DE, LBUF+3
                JR      FDWRITE
FDW_END:        JP      MONITOR_80K

PAGE_PROMPT:    LD      DE, MSG_PAGEK
                CALL    MON_MESSAGE
                CALL    LETLN
                CALL    WAIT_KEY
                CP      KEY_BREAK
                JR      Z, PP_BRK
                CP      'B'
                JR      Z, PP_BACK
                XOR     A
                RET
PP_BACK:        LD      A, 01H
                RET
PP_BRK:         LD      A, 02H
                RET

BRK_TEST:       PUSH    BC
                PUSH    DE
                PUSH    HL
                CALL    MON_GETKEY
                CP      KEY_BREAK
                POP     HL
                POP     DE
                POP     BC
                RET

PUTCHR:         CP      20H
                JR      NC, PUTC1
                LD      A, 20H
PUTC1:          CALL    ADCN
                JP      DISPCH

TITLE_MSG:      DB      'PICO-XB80 BY COMMANDER CODER 2026',0DH
HEADER_MSG:     DB      'NAME',0DH
FOOTER_MSG:     DB      'H=HELP X=RUN ',05EH,'BRK=EXIT',0DH
HELP_TAB:
                DB      'FILE MENU KEYS',0DH
                DB      ' ',0DH
                DB      'W S    UP DOWN',0DH
                DB      'A D    PAGE BACK/FWD',0DH
                DB      'X CR   RUN FILE',0DH
                DB      'L      LOAD ONLY',0DH
                DB      'F      FILTER LETTER',0DH
                DB      'T      TYPE TOGGLE',0DH
                DB      'R      REMOVE FILE',0DH
                DB      'V      SAVE BLOCK',0DH
                DB      'H      THIS HELP',0DH
                DB      'SHIFT+BREAK  EXIT',0DH
                DB      ' ',0DH
                DB      'IN BASIC:',0DH
                DB      'LOAD "?"     LIST',0DH
                DB      'LOAD "X?"    LIST BY LETTER',0DH
                DB      'LOAD "NAME"  BY IBF',0DH
                DB      ' ',0DH
                DB      'PRESS ANY KEY',0DH
HELP_LINES      EQU     19
ARROW_STR:      DB      0C6H,0DH
SPACE_STR:      DB      ' ',0DH
MSG_NOFIL:      DB      '(EMPTY)',0DH
MSG_IOERR:      DB      'ERR',0DH
MSG_SVOK:       DB      'SAVED',0DH
MSG_LOADED:     DB      'LOADED AT ',0DH
MSG_LOADING:    DB      'LOADING ',0DH
MSG_FILTER:     DB      'FILTER LETTER (CR=ALL):',0DH
MSG_DELQ:       DB      'DELETE? Y/N ',0DH
MSG_DELOK:      DB      'DELETED',0DH
MSG_CANCEL:     DB      'CANCELLED',0DH
MSG_BADADR:     DB      'BAD ADDR',0DH
MSG_BADNAM:     DB      'BAD NAME',0DH
MSG_TYPE:       DB      'TYPE:',0DH
MSG_TALL:       DB      'ALL',0DH
MSG_TBAS:       DB      'BAS',0DH
MSG_TMC:        DB      'MC ',0DH
MSG_TOTH:       DB      'OTH',0DH
MSG_FIND:       DB      'FIND:',0DH
MSG_PSTART:     DB      'START:',0DH
MSG_PEND:       DB      'END:  ',0DH
MSG_PEXEC:      DB      'EXEC: ',0DH
MSG_PNAME:      DB      'FNAME:',0DH
BASIC_ROM_NAME: DB      'BASIC_SP_5025',0DH
MSG_TYPE_LOAD:  DB      'TYPE LOAD THEN RUN',0DH
MSG_LOAD_FILE:  DB      'LOAD FILE:',0DH
SP5025_SIG1:    DB      2AH, 63H, 45H, 0F9H
SP5025_SIG2:    DB      11H, 00H, 44H, 0CDH
STR_LOAD_CMD:   DB      'LOAD',0DH
STR_RUN_CMD:    DB      'RUN',0DH
DEFNAME:        DB      '0000',0DH
MSG_CMD:        DB      'COMMAND ERROR',0DH
MSG_PAGEK:      DB      'NEXT:ANY BACK:B BREAK:SHIFT+BREAK',0DH
MSG_FDW:        DB      '*FDW ',0DH
MSG_FDX:        DB      'FDX TEST OK',0DH

                END     START
