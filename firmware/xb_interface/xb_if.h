// Copyright (c) Andrew Hague (Commander Coder), 21 September 2026
//
// This code may not be reused, in whole or in part, without attribution
// to the author, Andrew Hague (Commander Coder).

/* 

  Expansion Bus Interface for Z80 bus
  using PIO and DMA on the RP2350B (Olimex Pico2-XXL)

  Inspired by the work of Chris Moulang on the Atom-DVI project, 
  and adapted for the Z80 bus by Andrew Hague.
*/

/*

PIO/DMA interface to the Z80 bus (adapted from Atom-DVI's 6502 bus interface)

Copyright 2021-2025 Chris Moulang

This file is part of Atom-DVI

Atom-DVI is free software: you can redistribute it and/or modify it under the
terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version.

Atom-DVI is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with
Atom-DVI. If not, see <https://www.gnu.org/licenses/>.

*/


#pragma once

#include "pico/stdlib.h"
#include "hardware/dma.h"
#include "hardware/pio.h"
#include "hardware/watchdog.h"
#include "hardware/clocks.h"
#include "xb_if.pio.h"
#include <string.h>
#include <stdio.h>

#define SYS_FREQ 240000

#define EB_ADD_BITS 16
#define EB_ADDRESS_HIGH 0x10000
#define EB_BUFFER_LENGTH 0x10000
#define EB_ADDRESS_LOW 0x0
#define EB_IO_BUFFER_LENGTH 256

#define _EB_WRITE_FLAG 0b010
#define _EB_READ_FLAG 0b001
#define _EB_READ_SNOOP_FLAG 0b100


#ifndef USBDEBUG
#define USBDEBUG 1
#endif


#if USBDEBUG
 #define _DEBUG(...) printf(__VA_ARGS__)
#else
 #define _DEBUG(...) {}
#endif

#ifdef __cplusplus
extern "C"
{
#endif

// 256KB-aligned buffer holding:
//   [0x00000..0x0FFFF] _eb_memory (64K x 16-bit entries, FD ROM shadow on NMREQ)
//   [0x10000..0x100FF] _eb_io     (256 x 16-bit entries, isolated IO on NIOREQ)
extern volatile uint16_t _Alignas(0x40000) _eb_buf[] __attribute__((section(".uninitialized_dma_buffer")));
#define _eb_memory (_eb_buf)
#define _eb_io     (&_eb_buf[EB_BUFFER_LENGTH])
extern uint eb_event_chan;

enum eb_perm
{
    EB_PERM_NONE = 0,
    EB_PERM_READ_ONLY = _EB_READ_FLAG,
    EB_PERM_WRITE_ONLY = _EB_WRITE_FLAG,
    EB_PERM_READ_WRITE = (_EB_WRITE_FLAG | _EB_READ_FLAG),
    EB_PERM_READ_SNOOP = _EB_READ_SNOOP_FLAG,
};

static void eb_setup_dma();



/// @brief initialise and start the PIO and DMA interface to the Z80 bus
void eb_init();

static int perm_high = 0;
static int perm_low = EB_ADDRESS_HIGH;

static inline void print_perm_range()
{
    _DEBUG("perm range. low=%x high=%x\n", perm_low, perm_high);
}

/// @brief set the read/write permissions for an address
/// @param address Z80 address
/// @param  perm see enum for possible values
static inline void eb_set_perm_byte(uint16_t address, enum eb_perm perm) {
    if (perm != EB_PERM_NONE) {
        if (address > perm_high) perm_high = address;
        if (address < perm_low) perm_low = address;
    }

    volatile uint8_t *p = (uint8_t *)&_eb_memory[address] + 1;
    *p = perm;
}

/// @brief set the read/write permissions for a range of addresses
/// @param start Z80 starting address
/// @param  perm see enum for possible values
/// @param size number of bytes to set
static inline void eb_set_perm(uint16_t start, enum eb_perm perm, size_t size)
{
    hard_assert(start + size <= EB_ADDRESS_HIGH);
    for (size_t i = 0; i < size; i++)
    {
        eb_set_perm_byte(start + i, perm);
    }
}

/// @brief get a byte value
/// @param address the Z80 address
/// @return the value of the byte
static inline uint8_t eb_get(uint16_t address)
{
    return _eb_memory[address] & 0xFF;
}

/// @brief set a byte to a new value
/// @param address the Z80 address
/// @param value the new value
static inline void eb_set(uint16_t address, unsigned char value)
{
        volatile uint8_t *p = (uint8_t *)&_eb_memory[address];
        *p = value;
}

/// @brief get a string of chars
/// @param buffer destination buffer
/// @param size number of chars to get
/// @param address  address of source
static inline void eb_get_chars(char *buffer, size_t size, uint16_t address)
{
    for (size_t i = 0; i < size; i++)
    {
        buffer[i] = eb_get(address + i);
    }
}

/// @brief copy a string of chars to memory
/// @param address  address of destination
/// @param buffer source
/// @param size number of chars to copy
static inline void eb_set_chars(uint16_t address, const char *buffer, size_t size)
{
    hard_assert(address + size <= EB_ADDRESS_HIGH);
    for (size_t i = 0; i < size; i++)
    {
        eb_set(address + i, buffer[i]);
    }
}

/// @brief copy a null terminated string to memory
/// @param address  address of destination
/// @param str source
static inline void eb_set_string(uint16_t address, const char *str)
{
    eb_set_chars(address, str, strlen(str));
}

/// @brief copies a value to each location starting at address
/// @param address the address to start at
/// @param c the value to copy
/// @param size the number of loactions to set
static inline void eb_memset(uint16_t address, char c, size_t size)
{
    hard_assert(address + size <= EB_ADDRESS_HIGH);
    for (size_t i = address; i < address + size; i++)
    {
        eb_set(i, c);
    }
}

/// @brief set the read/write permissions for an 8-bit IO port
static inline void eb_io_set_perm_byte(uint8_t port, enum eb_perm perm)
{
    volatile uint8_t *p = (uint8_t *)&_eb_io[port] + 1;
    *p = perm;
}

/// @brief set the read/write permissions for a range of 8-bit IO ports
static inline void eb_io_set_perm(uint8_t start, enum eb_perm perm, size_t size)
{
    hard_assert((size_t)start + size <= EB_IO_BUFFER_LENGTH);
    for (size_t i = 0; i < size; i++)
    {
        eb_io_set_perm_byte((uint8_t)(start + i), perm);
    }
}

/// @brief get an IO port byte value
static inline uint8_t eb_io_get(uint8_t port)
{
    return _eb_io[port] & 0xFF;
}

/// @brief set an IO port byte to a new value
static inline void eb_io_set(uint8_t port, unsigned char value)
{
    volatile uint8_t *p = (uint8_t *)&_eb_io[port];
    *p = value;
}

extern void xb_if_start();
extern void xb_if_comms_init();
extern uint8_t xb_if_recbyte();
extern void xb_if_sndbyte(uint8_t response);
/// @brief publish up to 512 bytes into the 0xFE00-0xFFFF burst window and signal PICO_READY
extern void xb_if_sndblock(const uint8_t *data, uint16_t len);


#ifdef __cplusplus
}
#endif

