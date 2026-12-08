-- ============================================================================
-- Pico-XB80 MMIO Mailbox & SD Card Emulator for MAME (mz80k)
-- ============================================================================
-- Emulates the Sharp MZ-80K <-> Pico-XB80 isolated I/O mailbox at:
--   0xF8 : Z80_TO_PICO_DATA (OUT)
--   0xF9 : Z80_TO_PICO_FLAG (OUT != 0 to send, IN returns 0 when drained)
--   0xFA : PICO_TO_Z80_DATA (IN)
--   0xFB : PICO_TO_Z80_FLAG (IN 0xA5 when ready; OUT 0 to ack/advance)
--
-- Backed by .mzf files in ./samples/sharp-mz80k/ (override with PICO_SDCARD_DIR).
-- Optional: set PICO_TEST_LUA=/path/to/test.lua to run automated checks.
-- ============================================================================

local SD_DIR   = os.getenv("PICO_SDCARD_DIR") or "samples/sharp-mz80k"
local ROM_PATH = os.getenv("PICO_ROM_PATH") or "mame/roms/mz80k/pico_xb80.rom"

local Z80_TO_PICO_DATA = 0xF8
local Z80_TO_PICO_FLAG = 0xF9
local PICO_TO_Z80_DATA = 0xFA
local PICO_TO_Z80_FLAG = 0xFB
local PICO_READY       = 0xA5

-- Protocol command codes (matching rom/sharp-mz80k/pico-xb80.asm)
local CMD_SAVE      = 0x80
local CMD_LOADNAME  = 0x81
local CMD_MSHED     = 0x91
local CMD_MSDAT     = 0x92
local CMD_MLHED     = 0x93
local CMD_MLDAT     = 0x94
local CMD_FILECOUNT = 0xA0
local CMD_DIRLIST   = 0xA1
local CMD_LOADIDX   = 0xA2
local CMD_DELIDX    = 0xA3

-- Mailbox state
local z2p_data = 0
local rx_queue = {}

local function push_rx(b)
    rx_queue[#rx_queue + 1] = b & 0xFF
end

local function push_rx_u16(w)
    push_rx(w & 0xFF)
    push_rx((w >> 8) & 0xFF)
end

local function push_rx_burst(data, total)
    local pos = 1
    while pos <= total do
        local chunk_end = math.min(pos + 511, total)
        local chunk = data:sub(pos, chunk_end)
        if #chunk < (chunk_end - pos + 1) then
            chunk = chunk .. string.rep("\0", (chunk_end - pos + 1) - #chunk)
        end
        rx_queue[#rx_queue + 1] = chunk
        pos = chunk_end + 1
    end
end

-- Parse a 128-byte .mzf file into metadata + payload
local function parse_mzf(path, disk_name)
    local f = io.open(path, "rb")
    if not f then return nil end
    local raw = f:read("*all")
    f:close()
    if not raw or #raw < 128 then return nil end

    local attr = raw:byte(1)
    local ibf_name = raw:sub(2, 18) -- 17 bytes (16 chars + CR or space padded)
    local fsize = raw:byte(19) | (raw:byte(20) << 8)
    local sadrs = raw:byte(21) | (raw:byte(22) << 8)
    local exead = raw:byte(23) | (raw:byte(24) << 8)
    local body  = raw:sub(129, 128 + fsize)

    -- Build clean printable display name (strip trailing CR/spaces)
    local disp = ""
    for i = 1, 17 do
        local c = ibf_name:byte(i)
        if c == 0x0D or c == 0x00 then break end
        disp = disp .. string.char(c)
    end
    disp = disp:gsub("%s+$", "")
    if disp == "" then
        disp = disk_name:gsub("%.mzf$", "")
    end

    return {
        path = path,
        disk_name = disk_name,
        raw_hdr = raw:sub(1, 128),
        attr = attr,
        ibf_name = ibf_name,
        raw_name = disp,
        disp_name = disp,
        fsize = #body,
        sadrs = sadrs,
        exead = exead,
        body = body,
    }
end

local files = {}
local last_loaded_idx = 0 -- 0 = start of tape; updated on load, reset on CMD_FILECOUNT

local function disambiguate_names()
    local tagged = {}
    for i = 1, #files do
        if not tagged[i] then
            local base = files[i].raw_name
            local shared = 0
            for j = i, #files do
                if not tagged[j] and files[j].raw_name:lower() == base:lower() then
                    shared = shared + 1
                end
            end
            if shared > 1 then
                local seq = 0
                for j = i, #files do
                    if not tagged[j] and files[j].raw_name:lower() == base:lower() then
                        seq = seq + 1
                        local tag = ";" .. tostring(seq)
                        local max_base = 17 - #tag
                        local prefix = files[j].raw_name:sub(1, max_base)
                        files[j].disp_name = prefix .. tag
                        tagged[j] = true
                    end
                end
            end
        end
    end
end

local function scan_sdcard()
    files = {}
    local p = io.popen('ls -1 "' .. SD_DIR .. '" 2>/dev/null')
    if not p then return end
    for entry in p:lines() do
        if entry:lower():match("%.mzf$") then
            local info = parse_mzf(SD_DIR .. "/" .. entry, entry)
            if info then
                files[#files + 1] = info
            end
        end
    end
    p:close()
    table.sort(files, function(a, b) return a.disk_name:lower() < b.disk_name:lower() end)
    disambiguate_names()
end

-- Command state machine
local state = "IDLE"
local save_ctx = {}
local mon_hdr = nil
local mon_open_file = nil

local function reset_sm()
    state = "IDLE"
    save_ctx = {}
end

local function find_entry(want, allow_prefix, sequential)
    if #files == 0 then return nil end
    local w = want:lower():gsub("%s+$", "")
    local start = (sequential and last_loaded_idx >= 1 and last_loaded_idx < #files) and (last_loaded_idx + 1) or 1

    if w == "" then
        if allow_prefix and sequential then
            last_loaded_idx = start
            return files[start]
        end
        return nil
    end

    -- 1. exact listed name (carries ;n tag when shared)
    for step = 0, #files - 1 do
        local idx = ((start - 1 + step) % #files) + 1
        if files[idx].disp_name:lower() == w then
            if sequential then last_loaded_idx = idx end
            return files[idx]
        end
    end

    -- 2. exact raw IBF name (advances sequentially across duplicates)
    for step = 0, #files - 1 do
        local idx = ((start - 1 + step) % #files) + 1
        if files[idx].raw_name:lower() == w then
            if sequential then last_loaded_idx = idx end
            return files[idx]
        end
    end

    -- 3. exact SD filename
    for step = 0, #files - 1 do
        local idx = ((start - 1 + step) % #files) + 1
        local d = files[idx].disk_name:lower()
        if d == w or d == (w .. ".mzf") then
            if sequential then last_loaded_idx = idx end
            return files[idx]
        end
    end

    if not allow_prefix then return nil end

    -- 4. IBF name prefix
    for step = 0, #files - 1 do
        local idx = ((start - 1 + step) % #files) + 1
        if files[idx].raw_name:lower():sub(1, #w) == w then
            if sequential then last_loaded_idx = idx end
            return files[idx]
        end
    end

    return nil
end

local function push_file_payload(entry)
    push_rx(0x00) -- status ok
    for i = 1, 17 do
        push_rx(entry.ibf_name:byte(i) or 0x20)
    end
    push_rx_u16(entry.sadrs)
    push_rx_u16(entry.fsize)
    push_rx_u16(entry.exead)
    push_rx_burst(entry.body, entry.fsize)
end

local function trim_cr_nul(bytes)
    local s = {}
    for _, b in ipairs(bytes) do
        if b == 0x0D or b == 0x00 then break end
        s[#s + 1] = string.char(b)
    end
    return table.concat(s)
end

local function write_mzf(ctx)
    os.execute('mkdir -p "' .. SD_DIR .. '"')
    local fname = trim_cr_nul(ctx.sd_name)
    fname = fname:gsub("[^%w%._%-]", "_")
    if fname == "" then fname = "SAVED" end
    if not fname:lower():match("%.mzf$") then
        fname = fname .. ".mzf"
    end

    local fsize = (ctx.eadrs - ctx.sadrs + 1) & 0xFFFF
    local hdr = {}
    hdr[1] = string.char(0x01) -- Machine code type
    for i = 1, 17 do
        hdr[#hdr + 1] = string.char(ctx.ibf_name[i] or 0x20)
    end
    -- FSIZE (18..19), SADRS (20..21), EXEAD (22..23)
    hdr[#hdr + 1] = string.char(fsize & 0xFF, (fsize >> 8) & 0xFF)
    hdr[#hdr + 1] = string.char(ctx.sadrs & 0xFF, (ctx.sadrs >> 8) & 0xFF)
    hdr[#hdr + 1] = string.char(ctx.exead & 0xFF, (ctx.exead >> 8) & 0xFF)
    -- Pad header to 128 bytes
    local hdr_str = table.concat(hdr)
    if #hdr_str < 128 then
        hdr_str = hdr_str .. string.rep("\0", 128 - #hdr_str)
    end

    local body_chars = {}
    for i = 1, #ctx.body do
        body_chars[i] = string.char(ctx.body[i])
    end

    local f = io.open(SD_DIR .. "/" .. fname, "wb")
    if f then
        f:write(hdr_str)
        f:write(table.concat(body_chars))
        f:close()
    end
    scan_sdcard()
end

local function handle_byte(b)
    if state == "IDLE" then
        if b == CMD_FILECOUNT then
            last_loaded_idx = 0
            scan_sdcard()
            push_rx(0x00) -- ack
            push_rx(#files & 0xFF)
        elseif b == CMD_DIRLIST then
            push_rx(0x00) -- ack
            state = "DIRLIST_IDX"
        elseif b == CMD_LOADIDX then
            push_rx(0x00) -- ack
            state = "LOADIDX_IDX"
        elseif b == CMD_DELIDX then
            push_rx(0x00) -- ack
            state = "DELIDX_IDX"
        elseif b == CMD_LOADNAME then
            push_rx(0x00) -- ack
            save_ctx = { name = {} }
            state = "LOADNAME_RX"
        elseif b == CMD_SAVE then
            push_rx(0x00) -- ack
            save_ctx = { sd_name = {}, ibf_name = {}, words = {}, body = {} }
            state = "SAVE_SDNAME"
        elseif b == CMD_MSHED then
            push_rx(0x00) -- ack
            save_ctx = { hdr = {} }
            state = "MSHED_RX"
        elseif b == CMD_MSDAT then
            push_rx(0x00) -- ack
            save_ctx = { words = {}, body = {} }
            state = "MSDAT_SIZE"
        elseif b == CMD_MLHED then
            push_rx(0x00) -- ack
            save_ctx = { name = {} }
            state = "MLHED_NAME"
        elseif b == CMD_MLDAT then
            push_rx(0x00) -- ack
            push_rx(0x00) -- status 1
            push_rx(0x00) -- status 2
            save_ctx = { words = {} }
            state = "MLDAT_SIZE"
        else
            push_rx(0xF4) -- unknown command
        end

    elseif state == "DIRLIST_IDX" then
        local entry = files[b + 1]
        if not entry then
            push_rx(0xF1) -- not found
        else
            push_rx(0x00) -- status ok
            push_rx(entry.attr)
            local name = entry.disp_name:sub(1, 31)
            for i = 1, #name do
                push_rx(name:byte(i))
            end
            push_rx(0x00) -- NUL terminator
        end
        state = "IDLE"

    elseif state == "LOADIDX_IDX" then
        local entry = files[b + 1]
        if not entry then
            push_rx(0xF1)
        else
            last_loaded_idx = b + 1
            push_file_payload(entry)
        end
        state = "IDLE"

    elseif state == "DELIDX_IDX" then
        local entry = files[b + 1]
        if not entry then
            push_rx(0xF1)
            state = "IDLE"
        else
            push_rx(0x00) -- status ok
            save_ctx = { entry = entry }
            state = "DELIDX_CONFIRM"
        end

    elseif state == "DELIDX_CONFIRM" then
        if b == 0x00 and save_ctx.entry then
            os.remove(save_ctx.entry.path)
            scan_sdcard()
            push_rx(0x00) -- deleted
        else
            push_rx(0x01) -- cancelled
        end
        reset_sm()

    elseif state == "LOADNAME_RX" then
        save_ctx.name[#save_ctx.name + 1] = b
        if #save_ctx.name >= 33 then
            local want = trim_cr_nul(save_ctx.name)
            local found = find_entry(want, false, true)
            if not found then
                push_rx(0xF1)
            else
                push_file_payload(found)
            end
            reset_sm()
        end

    elseif state == "SAVE_SDNAME" then
        save_ctx.sd_name[#save_ctx.sd_name + 1] = b
        if #save_ctx.sd_name >= 33 then
            state = "SAVE_IBFNAME"
        end

    elseif state == "SAVE_IBFNAME" then
        save_ctx.ibf_name[#save_ctx.ibf_name + 1] = b
        if #save_ctx.ibf_name >= 17 then
            state = "SAVE_ADDRS"
        end

    elseif state == "SAVE_ADDRS" then
        save_ctx.words[#save_ctx.words + 1] = b
        if #save_ctx.words >= 6 then
            save_ctx.sadrs = save_ctx.words[1] | (save_ctx.words[2] << 8)
            save_ctx.eadrs = save_ctx.words[3] | (save_ctx.words[4] << 8)
            save_ctx.exead = save_ctx.words[5] | (save_ctx.words[6] << 8)
            save_ctx.remaining = ((save_ctx.eadrs - save_ctx.sadrs + 1) & 0xFFFF)
            push_rx(0x00) -- file opened for writing
            if save_ctx.remaining == 0 then
                write_mzf(save_ctx)
                reset_sm()
            else
                state = "SAVE_DATA"
            end
        end

    elseif state == "SAVE_DATA" then
        save_ctx.body[#save_ctx.body + 1] = b
        save_ctx.remaining = save_ctx.remaining - 1
        if save_ctx.remaining <= 0 then
            write_mzf(save_ctx)
            reset_sm()
        end

    elseif state == "MSHED_RX" then
        save_ctx.hdr[#save_ctx.hdr + 1] = b
        if #save_ctx.hdr >= 128 then
            local chars = {}
            for i = 1, 128 do chars[i] = string.char(save_ctx.hdr[i]) end
            mon_hdr = table.concat(chars)
            push_rx(0x00) -- status ok
            reset_sm()
        end

    elseif state == "MSDAT_SIZE" then
        save_ctx.words[#save_ctx.words + 1] = b
        if #save_ctx.words >= 2 then
            save_ctx.remaining = save_ctx.words[1] | (save_ctx.words[2] << 8)
            push_rx(0x00) -- ack
            if save_ctx.remaining == 0 then
                reset_sm()
            else
                state = "MSDAT_DATA"
            end
        end

    elseif state == "MSDAT_DATA" then
        save_ctx.body[#save_ctx.body + 1] = b
        save_ctx.remaining = save_ctx.remaining - 1
        if save_ctx.remaining <= 0 then
            if mon_hdr then
                local name_bytes = {}
                for i = 2, 18 do name_bytes[#name_bytes + 1] = mon_hdr:byte(i) end
                local fname = trim_cr_nul(name_bytes):gsub("%s+$", ""):gsub("[^%w%._%-]", "_")
                if fname == "" then fname = "BASIC_SAVE" end
                os.execute('mkdir -p "' .. SD_DIR .. '"')
                local body_chars = {}
                for i = 1, #save_ctx.body do body_chars[i] = string.char(save_ctx.body[i]) end
                local f = io.open(SD_DIR .. "/" .. fname .. ".mzf", "wb")
                if f then
                    f:write(mon_hdr)
                    f:write(table.concat(body_chars))
                    f:close()
                end
                scan_sdcard()
            end
            reset_sm()
        end

    elseif state == "MLHED_NAME" then
        save_ctx.name[#save_ctx.name + 1] = b
        if #save_ctx.name >= 33 then
            scan_sdcard()
            local want = trim_cr_nul(save_ctx.name)
            local found = find_entry(want, true, true)
            if not found then
                push_rx(0xF1)
            else
                mon_open_file = found
                push_rx(0x00) -- status 1
                push_rx(0x00) -- status 2
                for i = 1, 128 do push_rx(found.raw_hdr:byte(i) or 0x00) end
                push_rx(0x00) -- status 3
            end
            reset_sm()
        end

    elseif state == "MLDAT_SIZE" then
        save_ctx.words[#save_ctx.words + 1] = b
        if #save_ctx.words >= 2 then
            local sz = save_ctx.words[1] | (save_ctx.words[2] << 8)
            if mon_open_file then
                push_rx_burst(mon_open_file.body, sz)
                push_rx(0x00) -- final status
            else
                push_rx_burst("", sz)
                push_rx(0xF1)
            end
            reset_sm()
        end
    end
end

-- Install MAME bus taps on IO 0xF8..0xFB and ROM 0xF400..0xFFFF (keep refs to prevent GC)
local taps_installed = false
local rd_tap, wr_tap, rom_tap
local rom_ext = ""
local function load_rom_ext()
    local f = io.open(ROM_PATH, "rb")
    if not f then return end
    local all = f:read("*all")
    f:close()
    if all and #all > 1024 then
        rom_ext = all:sub(1025, 4096) -- 0xF400..0xFFFF
    end
end

local emu_frame = 0
emu.register_frame_done(function()
    emu_frame = emu_frame + 1
    if not taps_installed then
        taps_installed = true
        scan_sdcard()
        load_rom_ext()
        local mem = manager.machine.devices[":maincpu"].spaces["program"]
        local io  = manager.machine.devices[":maincpu"].spaces["io"]

        if #rom_ext > 0 then
            rom_tap = mem:install_read_tap(0xF400, 0xFFFF, "pico_rom_ext", function(offset, data, mem_mask)
                if offset >= 0xFE00 and type(rx_queue[1]) == "string" then
                    local bidx = (offset - 0xFE00) + 1
                    return rx_queue[1]:byte(bidx) or 0x00
                end
                local idx = (offset - 0xF400) + 1
                if idx >= 1 and idx <= #rom_ext then
                    return rom_ext:byte(idx)
                end
                return 0xFF
            end)
        end

        rd_tap = io:install_read_tap(Z80_TO_PICO_DATA, PICO_TO_Z80_FLAG, "pico_mb_rd", function(offset, data, mem_mask)
            if offset == Z80_TO_PICO_FLAG then
                return 0x00 -- always drained
            elseif offset == PICO_TO_Z80_DATA then
                return (type(rx_queue[1]) == "number") and rx_queue[1] or 0x00
            elseif offset == PICO_TO_Z80_FLAG then
                return (#rx_queue > 0) and PICO_READY or 0x00
            end
            return data
        end)

        wr_tap = io:install_write_tap(Z80_TO_PICO_DATA, PICO_TO_Z80_FLAG, "pico_mb_wr", function(offset, data, mem_mask)
            if offset == Z80_TO_PICO_DATA then
                z2p_data = data & 0xFF
            elseif offset == Z80_TO_PICO_FLAG then
                if (data & 0xFF) ~= 0 then
                    handle_byte(z2p_data)
                end
            elseif offset == PICO_TO_Z80_FLAG then
                if (data & 0xFF) == 0 and #rx_queue > 0 then
                    table.remove(rx_queue, 1)
                end
            end
        end)
    end
    if _G.pico_test_on_frame then
        _G.pico_test_on_frame(emu_frame)
    end
end)

-- Optional automated test hook
local test_lua = os.getenv("PICO_TEST_LUA")
if test_lua and test_lua ~= "" then
    dofile(test_lua)
end
