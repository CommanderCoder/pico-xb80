SJASMPLUS := ../../tools/sjasmplus
MAME     := mame
ROM_DIR  := ../../mame/roms/mz80k
SECONDS  ?= 15

.PHONY: all build run build-pico run-pico test-pico

all: build-pico

build:
	$(SJASMPLUS) pico-xb80.asm --lst --raw=$(ROM_DIR)/mz80kfdif.rom

run: build
	$(MAME) mz80k -window -rompath ../../mame/roms -cfg_directory "$(CURDIR)/../../mame/cfg"

build-pico:
	$(SJASMPLUS) pico-xb80.asm --lst --raw=$(ROM_DIR)/pico_xb80.rom

# Launch windowed MAME with the Lua Pico-XB80 emulator backed by ../../samples/sharp-mz80k/
run-pico: build-pico
	@TMP_ROMS=$$(mktemp -d /tmp/mz80k_pico.XXXXXX); \
	mkdir -p "$$TMP_ROMS/mz80k"; \
	ln -sf "$(CURDIR)/$(ROM_DIR)/sp1002.rom" "$$TMP_ROMS/mz80k/sp1002.rom"; \
	ln -sf "$(CURDIR)/$(ROM_DIR)/80kcg.rom" "$$TMP_ROMS/mz80k/80kcg.rom"; \
	ln -sf "$(CURDIR)/$(ROM_DIR)/80kcgf.rom" "$$TMP_ROMS/mz80k/80kcgf.rom"; \
	cp "$(CURDIR)/$(ROM_DIR)/pico_xb80.rom" "$$TMP_ROMS/mz80k/mz80kfdif.rom"; \
	PICO_ROM_PATH="$(CURDIR)/$(ROM_DIR)/pico_xb80.rom" \
	PICO_SDCARD_DIR="$(CURDIR)/../../samples/sharp-mz80k" \
	$(MAME) mz80k -window -rompath "$$TMP_ROMS" -cfg_directory "$(CURDIR)/../../mame/cfg" -autoboot_script "$(CURDIR)/../../tools/pico_emu.lua"; \
	rm -rf "$$TMP_ROMS"

# Headless MAME integration test: exercises FD menu, cursor, Save (V), and Exit (Q)
test-pico: build-pico
	@TMP_DIR=$$(mktemp -d /tmp/mz80k_test.XXXXXX); \
	mkdir -p "$$TMP_DIR/roms/mz80k" "$$TMP_DIR/sdcard"; \
	cp "$(CURDIR)/../../samples/sharp-mz80k/"*.mzf "$$TMP_DIR/sdcard/"; \
	ln -sf "$(CURDIR)/$(ROM_DIR)/sp1002.rom" "$$TMP_DIR/roms/mz80k/sp1002.rom"; \
	ln -sf "$(CURDIR)/$(ROM_DIR)/80kcg.rom" "$$TMP_DIR/roms/mz80k/80kcg.rom"; \
	ln -sf "$(CURDIR)/$(ROM_DIR)/80kcgf.rom" "$$TMP_DIR/roms/mz80k/80kcgf.rom"; \
	cp "$(CURDIR)/$(ROM_DIR)/pico_xb80.rom" "$$TMP_DIR/roms/mz80k/mz80kfdif.rom"; \
	printf '%s\n' \
	'-- Automated UI + SD mailbox verification script' \
	'local frame = 0' \
	'local keys = {' \
	'    {120, "F"}, {140, "D"}, {160, "F"}, {180, "\r"},' \
	'    {260, "S"},' \
	'    {290, "V"},' \
	'    {320, "C"}, {340, "0"}, {360, "0"}, {380, "0"}, {400, "\r"},' \
	'    {430, "C"}, {450, "0"}, {470, "0"}, {490, "F"}, {510, "\r"},' \
	'    {540, "C"}, {560, "0"}, {580, "0"}, {600, "0"}, {620, "\r"},' \
	'    {650, "T"}, {670, "E"}, {690, "S"}, {710, "T"}, {730, "S"}, {750, "A"}, {770, "V"}, {790, "E"}, {810, "\r"},' \
	'}' \
	'local function read_vram_row(mem, row)' \
	'    local t = {}' \
	'    for col = 0, 39 do' \
	'        local b = mem:read_u8(0xD000 + row * 40 + col)' \
	'        if b == 0x00 then t[#t+1] = " "' \
	'        elseif b >= 0x01 and b <= 0x1A then t[#t+1] = string.char(64 + b)' \
	'        elseif b >= 0x20 and b <= 0x29 then t[#t+1] = string.char(48 + (b - 0x20))' \
	'        elseif b == 0x2A then t[#t+1] = "-"' \
	'        elseif b == 0x2D then t[#t+1] = ":"' \
	'        elseif b == 0x2F then t[#t+1] = ","' \
	'        elseif b == 0x3C then t[#t+1] = "["' \
	'        elseif b == 0x3E then t[#t+1] = "]"' \
	'        elseif b == 0x6B then t[#t+1] = "*"' \
	'        elseif b == 0xC6 then t[#t+1] = ">"' \
	'        else t[#t+1] = string.format("[%02X]", b)' \
	'        end' \
	'    end' \
	'    return table.concat(t)' \
	'end' \
	'function _G.pico_test_on_frame(frame)' \
	'    for _, k in ipairs(keys) do' \
	'        if frame == k[1] then emu.keypost(k[2]) end' \
	'    end' \
	'    if frame == 880 then' \
	'        local mem = manager.machine.devices[":maincpu"].spaces["program"]' \
	'        print("=== MENU SCREEN AFTER SAVE ===")' \
	'        for r = 0, 6 do print(string.format("R%02d: %s", r, read_vram_row(mem, r))) end' \
	'        print(string.format("R23: %s", read_vram_row(mem, 23)))' \
	'        print(string.format("R24: %s", read_vram_row(mem, 24)))' \
	'        emu.keypost("Q")' \
	'    end' \
	'    if frame == 930 then' \
	'        local mem = manager.machine.devices[":maincpu"].spaces["program"]' \
	'        print("=== AFTER EXIT (Q) ===")' \
	'        print(string.format("R00: %s", read_vram_row(mem, 0)))' \
	'        manager.machine:exit()' \
	'    end' \
	'end' > "$$TMP_DIR/test.lua"; \
	PICO_ROM_PATH="$(CURDIR)/$(ROM_DIR)/pico_xb80.rom" PICO_SDCARD_DIR="$$TMP_DIR/sdcard" PICO_TEST_LUA="$$TMP_DIR/test.lua" \
	$(MAME) mz80k -video none -sound none -rompath "$$TMP_DIR/roms" -cfg_directory "$(CURDIR)/../../mame/cfg" \
	-autoboot_script "$(CURDIR)/../../tools/pico_emu.lua" -nothrottle -seconds_to_run $(SECONDS); \
	ls -la "$$TMP_DIR/sdcard/"; \
	rm -rf "$$TMP_DIR"
