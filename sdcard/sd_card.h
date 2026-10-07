// Copyright (c) Andrew Hague (Commander Coder), 21 September 2026
//
// This code may not be reused, in whole or in part, without attribution
// to the author, Andrew Hague (Commander Coder).

#pragma once

#include "pico/stdlib.h"
#include "pico/types.h"
#include "hardware/pio.h"
#include "hardware/spi.h"

struct ParsedResponse48;

// Pass as cs_gpio when SD pin 1 (CS/DAT3) is not wired to a GPIO at all.
// Without it there is no way to select SPI mode, so the card is driven in
// native 1-bit mode only.
static constexpr uint kSdNoPin = ~0u;

enum class SdBusMode : uint8_t {
    Native1Bit,  // SD native mode, 1-bit DAT bus, clocked by PIO
    Spi,         // hardware SPI block (spi0/spi1), 8 bits per transfer
};

// Which Olimex RP2350-PICO2-XXL the firmware is running on. The two
// revisions wire the card's DAT0/DO line to different GPIOs, and Revision A
// cannot do SPI at all, so this decides both the pin and the transport.
enum class SdBoardRevision : uint8_t {
    RevisionA,  // DAT0 on GPIO12, 1-bit MMC mode only
    RevisionB,  // D0 on GPIO24, SPI mode - also covers anything later
    Unknown,    // the probe could not tell; treated as RevisionB
};

// Olimex RP2350-PICO2-XXL SD/MMC socket wiring. CLK and CMD sit on the same
// GPIOs on every revision; only DAT0/DO moved, and only CS differs in whether
// it is connected at all:
//
//   Revision A wires the card in 1-bit MMC mode. SD_DAT0 is GPIO12, and R24 -
//   the 33R link between GPIO9 and the card's CD/DAT3/CS pin - is left
//   unpopulated, so CS cannot be asserted and SPI is simply not available.
//   (Fitting R24 enables it, which is what probe_spi is for.)
//
//   Revision B moved SD_DAT0 to GPIO24 because GPIO12 collides with the
//   RP2350's HSTX/HDMI block, and ships configured for SPI mode.
constexpr uint kSdClkGpio = 10;             // SD pin 5: CLK, via R25 (33R)
constexpr uint kSdCmdGpio = 11;             // SD pin 2: CMD / DI
constexpr uint kSdCsGpio = 9;               // SD pin 1: DAT3 / CS, via R24
constexpr uint kSdDat0GpioRevisionA = 12;   // SD pin 7: DAT0 / DO, via R26 (200R)
constexpr uint kSdDat0GpioRevisionB = 24;   // ditto, where Revision B put it

// Two transports to the same card, chosen at initialize() time:
//
//   SPI (preferred when available) drives the card through one of the RP2350's
//   SPI blocks, so a sector moves as 512 hardware-clocked bytes at
//   kSpiBaudrateData instead of 4096 bit-banged GPIO transitions. This needs
//   CS wired to a GPIO and CLK/DI/DO to land on pins that can carry the SCK/TX/RX
//   functions of one SPI instance (see spi_instance_for() in sd_card.cpp) -
//   the bank-0 pinmap fixes which pins those are, it is not a free choice.
//
//   Native 1-bit is the fallback, and the only option on Revision A. A PIO
//   state machine (sd_native.pio, normally on pio2) generates CLK and shifts
//   CMD/DAT0, and data blocks move between it and memory by DMA. It runs at
//   400kHz for identification and kNativeClockHzData afterwards, backing off
//   if blocks fail their CRC. DAT1/DAT2 are never referenced and DAT3 is only
//   held high (as a pull-up on cs_gpio, which is the same physical pin), so
//   the card stays at its default 1-bit bus width.
//
// initialize() probes SPI first when the wiring allows it and falls back to
// native 1-bit if the card does not answer. The probe order matters: a card
// latches SPI mode on the first CMD0 it sees with CS low and will not leave
// it again until power is cycled, whereas native mode (CMD0 with CS high) can
// still be followed by an SPI attempt. So the recoverable direction is
// SPI-then-native, which is what this does.
//
// Still open on the native path: 4-bit mode would roughly 4x DAT throughput
// per clock but needs DAT1-DAT3 on real GPIOs, ACMD6 after CMD55 during init,
// and a 4-bit variant of the PIO program. The CPU also still waits for each
// block's DMA to finish rather than doing other work meanwhile.
class SdCard {
public:
    // cmd_gpio is SD pin 2 (CMD in native mode, DI/MOSI in SPI mode),
    // dat0_gpio is SD pin 7 (DAT0 / DO/MISO), cs_gpio is SD pin 1
    // (DAT3 / CS). Set probe_spi false to stay on the native 1-bit path
    // regardless of wiring.
    SdCard(uint cmd_gpio, uint clk_gpio, uint dat0_gpio,
           uint cs_gpio = kSdNoPin, bool probe_spi = true);

    // Wires itself for one of the known board revisions: GPIO12 and native
    // 1-bit for Revision A, GPIO24 and SPI for Revision B. Pair it with
    // detect_board_revision().
    explicit SdCard(SdBoardRevision revision);
    ~SdCard();

    // Works out which board this is by looking for the 10k pull-up that the
    // SD_DAT0 net carries on the board itself, so it needs no card inserted
    // and sends the card no commands. See the implementation for why that
    // matters.
    static SdBoardRevision detect_board_revision();
    static const char* board_revision_name(SdBoardRevision revision);

    bool initialize();
    bool read_sector(uint32_t lba, uint8_t* buffer, size_t size = 512);
    bool write_sector(uint32_t lba, const uint8_t* buffer, size_t size = 512);

    SdBusMode bus_mode() const { return mode_; }
    const char* bus_mode_name() const;

private:
    // --- native 1-bit mode ---
    bool initialize_native();
    bool pio_setup();
    void pio_release();
    void pio_set_clock(uint32_t hz);
    bool pio_slow_down();
    void pio_select_line(uint gpio);
    void pio_start(uint routine, uint32_t count);
    void pio_clocks(uint32_t count);
    void pio_tx(uint gpio, const uint32_t* words, uint32_t bits);
    void pio_rx(uint gpio, uint32_t* words, uint32_t bits);
    bool pio_wait_level(uint gpio, bool high, uint32_t timeout_us);
    void send_command_frame(uint8_t command, uint32_t argument);
    bool read_response_48(ParsedResponse48* out);
    bool read_data_block(uint8_t* buffer);
    bool write_data_block(const uint8_t* buffer);
    bool wait_ready(uint32_t timeout_us);
    void send_command_r0(uint8_t command, uint32_t argument);
    bool send_command_r2(uint8_t command, uint32_t argument);
    bool send_command_r1(uint8_t command, uint32_t argument, uint32_t* status);
    bool send_command_r3r7(uint8_t command, uint32_t argument, uint32_t* payload);
    bool send_command_r6(uint8_t command, uint32_t argument, uint32_t* payload);
    bool read_sector_native(uint32_t lba, uint8_t* buffer, size_t size);
    bool write_sector_native(uint32_t lba, const uint8_t* buffer, size_t size);

    // --- SPI mode ---
    bool spi_wiring_supported() const;  // can these GPIOs carry one SPI instance?
    bool initialize_spi();
    void release_spi();                 // hand the pins back to the native path
    void spi_select();
    void spi_deselect();
    bool read_sector_spi(uint32_t lba, uint8_t* buffer, size_t size);
    bool write_sector_spi(uint32_t lba, const uint8_t* buffer, size_t size);

    uint cmd_gpio_;
    uint clk_gpio_;
    uint dat0_gpio_;
    uint cs_gpio_;
    bool probe_spi_;
    SdBusMode mode_;
    spi_inst_t* spi_;
    PIO pio_;
    uint sm_;
    uint pio_offset_;
    int dma_chan_;
    uint32_t native_clock_hz_;
    uint16_t rca_;
    bool high_capacity_;
};

#if __has_include("diskio.h")
extern "C" void fatfs_bind_sd_card(SdCard* card);
#endif
