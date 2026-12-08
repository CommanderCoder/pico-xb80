// Copyright (c) Andrew Hague (Commander Coder), 21 September 2026
//
// This code may not be reused, in whole or in part, without attribution
// to the author, Andrew Hague (Commander Coder).

#include <stdio.h>
#include <stdint.h>
#include <strings.h>
#include <algorithm>

#include "pico/stdlib.h"

#include "fatfs_interface.h"

#include "xb_interface/xb_if.h"

#include "targets/sharp-mz80k/sharp_mz.h"

#include "pico-xb80.h"



// Diagnostic: list every .MZF file on the SD card directly on the Pico side
// (no Z80/PIO involvement at all). Called from sdinit() after each successful
// mount as a sanity check of the SD/FatFs listing logic, independent of the
// Z80 transport.
void list_files_local(const char* extension, const char* rootdir)
{
  DIR dir;
  FILINFO fno;
  FRESULT result = f_opendir(&dir, rootdir);
  if (result != FR_OK) {
    _DEBUG("list_files_local: f_opendir failed");
    return;
  }

  _DEBUG("--- files on SD (Pico-local listing) ---\n");
  int count = 0;
  while (1) {
    result = f_readdir(&dir, &fno);
    if (result != FR_OK || fno.fname[0] == '\0') {
      break;
    }

    // Skip hidden files and directories
    int len = strlen(fno.fname);
    if (len == 0 || fno.fname[0] == '.' ) {
      continue;
    }

    // extension check: skip files that don't match the requested extension
    if (extension != nullptr && extension[0] != '\0') {
      int ext_len = strlen(extension);
      if (len < ext_len + 1 || fno.fname[len - ext_len - 1] != '.' || strncasecmp(fno.fname + len - ext_len, extension, ext_len) != 0) {
        continue;
      }
    }

    _DEBUG("  %s  (%lu bytes)\n", fno.fname, (unsigned long)fno.fsize);
    count++;
  }
  f_closedir(&dir);
  _DEBUG("---  %d file(s) found with extension .%s ---\n", count, extension);
}


// build a local cache of the files in the root directory which end in .MZF or .mzf
struct FileEntry {
  FILINFO fno;        // FATFS file info structure - the SD card filename
  char rawname[IBF_NAME_MAX + 1];     // IBF name exactly as the header holds it
  char displayname[IBF_NAME_MAX + 1]; // same, tagged ;1 ;2 ... if it is shared
  uint8_t attr;       // MZF type byte (header offset 0)
  uint16_t size;      // file size, load and exec addresses (offsets 0x12,
  uint16_t load;      // 0x14 and 0x16) - only for the USB listing; 0 if the
  uint16_t exec;      // header could not be read
};

// 255 not 256 because FileCount is a count, and not an index, so the maximum index is 254, which is 255 entries in total.
struct FileCacheEntry {
  uint64_t fname_hash;
  FSIZE_t fsize;
  WORD fdate;
  WORD ftime;
  uint8_t attr;
  char rawname[IBF_NAME_MAX + 1];
};

static uint64_t hashFilename(const char* s)
{
  uint64_t h = 14695981039346656037ULL;
  while (*s) {
    h ^= (uint8_t)(*s++);
    h *= 1099511628211ULL;
  }
  return h;
}

static struct FileEntry FileList[255];
static uint8_t FileCount = 0;

static struct FileCacheEntry PrevFileList[255];
static uint8_t PrevFileCount = 0;
static char PrevRootDir[32] = "";

void invalidateFileListCache(void)
{
  PrevFileCount = 0;
} // number of files found

uint8_t getFileCount(void){
  return FileCount;
}

char* getDisplayName(uint8_t index){
  if (index >= FileCount) {
    return nullptr; // or handle error as appropriate
  }
  return FileList[index].displayname;
}

char* getFileName(uint8_t index){
  if (index >= FileCount) {
    return nullptr; // or handle error as appropriate
  }
  return FileList[index].fno.fname;
}

char* getRawName(uint8_t index){
  if (index >= FileCount) {
    return nullptr;
  }
  return FileList[index].rawname;
}

uint8_t getFileAttr(uint8_t index){
  if (index >= FileCount) {
    return 0;
  }
  return FileList[index].attr;
}

// The MZ-80K keeps its lower case at 0x92-0xBD in an order of its own, not at
// ASCII's 0x61-0x7A. Upper case, digits and the usual punctuation share their
// ASCII codes.
static const struct { unsigned char sharp; char ascii; } sharp_lower[] = {
  {146, 'e'}, {150, 't'}, {151, 'g'}, {152, 'h'}, {154, 'b'}, {155, 'x'}, {156, 'd'},
  {157, 'r'}, {158, 'p'}, {159, 'c'}, {160, 'q'}, {161, 'a'}, {162, 'z'}, {163, 'w'},
  {164, 's'}, {165, 'u'}, {166, 'i'}, {169, 'k'}, {170, 'f'}, {171, 'v'}, {175, 'j'},
  {176, 'n'}, {179, 'm'}, {183, 'o'}, {184, 'l'}, {189, 'y'},
};

// Sharp ASCII -> plain ASCII for the lower case letters, so a header name
// typed in lower case on the machine is readable here. Anything not in the
// table and outside printable ASCII is shown as '.'.
char sharpToAscii(unsigned char c)
{
  if (c >= 32 && c <= 126) return (char)c;
  for (size_t i = 0; i < sizeof(sharp_lower) / sizeof(sharp_lower[0]); i++) {
    if (sharp_lower[i].sharp == c) return sharp_lower[i].ascii;
  }
  return '.';
}

// Plain ASCII -> Sharp ASCII, the reverse of sharpToAscii() for anything sent
// to the Z80 for display. Names are held here in plain ASCII, and sent as-is
// their lower case shows on the MZ-80K as the wrong characters. Everything
// other than a-z passes through unchanged.
unsigned char asciiToSharp(char c)
{
  if (c >= 'a' && c <= 'z') {
    for (size_t i = 0; i < sizeof(sharp_lower) / sizeof(sharp_lower[0]); i++) {
      if (sharp_lower[i].ascii == c) return sharp_lower[i].sharp;
    }
  }
  return (unsigned char)c;
}

// Copy of a name with every byte put through sharpToAscii(), for debug
// output. Names arriving from the Z80 are in Sharp ASCII, so printing them
// raw puts lower case on the terminal as whatever the terminal makes of
// 0x92-0xBD. Returns a static buffer - one name per printf.
const char* sharpToAsciiDbg(const char* name)
{
  static char out[300];
  size_t n = 0;
  for (; name[n] != '\0' && n + 1 < sizeof(out); n++) {
    out[n] = sharpToAscii((unsigned char)name[n]);
  }
  out[n] = '\0';
  return out;
}

// Parse the MZF header prefix: byte 0 is the file type and bytes 1..17 hold the
// IBF name terminated by CR. See OPERATING.md - the IBF name, not the SD card
// filename, is what gets listed and what filenames are compared against.
// hdr must hold at least IBF_NAME_OFFSET + IBF_NAME_MAX bytes.
// Returns false if there is no usable name in the header.
static bool parseHeaderInfo(const uint8_t* hdr, uint8_t* attr, char* ibf, size_t ibf_len)
{
  *attr = hdr[0];

  // Header names are a fixed-width field, so they are commonly padded with
  // spaces at both ends. Trim them: the padding is not part of the name and
  // a leading space would otherwise defeat the menu's first-letter filter.
  size_t start = IBF_NAME_OFFSET;
  size_t end = IBF_NAME_OFFSET + IBF_NAME_MAX;
  for (size_t i = IBF_NAME_OFFSET; i < end; i++) {
    if (hdr[i] == 0x0D) { end = i; break; }   // CR ends the name field
  }
  while (start < end && hdr[start] == ' ') start++;
  while (end > start && hdr[end - 1] == ' ') end--;

  size_t n = 0;
  for (size_t i = start; i < end && n + 1 < ibf_len; i++) {
    ibf[n++] = sharpToAscii(hdr[i]);
  }
  ibf[n] = '\0';

  return n > 0;
}




// Read the MZF header of the entry f_readdir() just returned from rootdir.
//  - this can be slow -
// Returns false if the file is too short or unreadable to carry a header.
//
// The file is opened by its full path: fno->fname is relative to the
// directory being listed, and nothing changes FatFs's current directory, so
// a bare name was looked up in "/" and every open failed. Every entry then
// listed with type 0 (no [B] marker, and the menu's T filter let everything
// through) under its SD filename instead of the name in its header.
// MZF header bytes read during a scan: type, name, then size, load and exec
#define MZF_SCAN_BYTES 0x18

static bool readHeaderInfo(const char* rootdir, const FILINFO* fno, struct FileEntry* entry)
{
  char path[FF_MAX_LFN + 16];
  size_t dlen = strlen(rootdir);
  snprintf(path, sizeof(path), "%s%s%s", rootdir,
           (dlen && rootdir[dlen - 1] == '/') ? "" : "/", fno->fname);

  FIL fp;
  FRESULT res = f_open(&fp, path, FA_READ);
  if (res != FR_OK) {
    return false;
  }

  uint8_t hdr[MZF_SCAN_BYTES];
  UINT br = 0;
  FRESULT res2 = f_read(&fp, hdr, sizeof(hdr), &br);
  f_close(&fp);

  if (res2 != FR_OK || br < sizeof(hdr)) {
    return false;
  }

  entry->size = (uint16_t)(hdr[0x12] | (hdr[0x13] << 8));
  entry->load = (uint16_t)(hdr[0x14] | (hdr[0x15] << 8));
  entry->exec = (uint16_t)(hdr[0x16] | (hdr[0x17] << 8));
  return parseHeaderInfo(hdr, &entry->attr, entry->rawname, sizeof(entry->rawname));
}


// Append ";n" to a name, overwriting its tail if there is no room to grow.
// ";" rather than anything fancier because it is a single unshifted key on
// the MZ-80K, so a tagged name is easy to type after LOAD.
static void tagName(char* name, size_t name_size, unsigned seq)
{
  char suffix[8];
  int slen = snprintf(suffix, sizeof(suffix), ";%u", seq);
  if (slen <= 0 || (size_t)slen >= name_size) return;

  const size_t room = name_size - 1;      // characters the buffer can hold
  size_t len = strlen(name);
  size_t at = (len + (size_t)slen <= room) ? len : room - (size_t)slen;

  memcpy(name + at, suffix, (size_t)slen);
  name[at + (size_t)slen] = '\0';
}

// IBF names are not unique - a patched copy normally keeps the header of the
// original it was built from, so two files happily claim the same name. Tag
// every member of such a group ;1, ;2, ;3 ... so each can be picked out of the
// listing and referenced on its own.
//
// Only this scanned listing is tagged. The files on the card are not touched,
// and rawname still holds what the header actually says.
static void disambiguateNames(void)
{
  bool tagged[255] = { false };

  for (uint8_t i = 0; i < FileCount; i++)
  {
    if (tagged[i]) continue;

    // Count the files sharing this name, including this one
    uint8_t shared = 0;
    for (uint8_t j = i; j < FileCount; j++)
    {
      if (!tagged[j] && strcasecmp(FileList[j].rawname, FileList[i].rawname) == 0) shared++;
    }
    if (shared < 2) continue;

    // Number them in the order the directory scan found them
    const char* base = FileList[i].rawname;
    unsigned seq = 0;
    for (uint8_t j = i; j < FileCount; j++)
    {
      if (tagged[j] || strcasecmp(FileList[j].rawname, base) != 0) continue;
      tagName(FileList[j].displayname, sizeof(FileList[j].displayname), ++seq);
      tagged[j] = true;
    }
  }
}

void establishFileList(const char* rootdir)
{
  // Snapshot previous scan so unchanged files skip readHeaderInfo() (f_open/f_read/f_close)
  if (FileCount > 0 && strcmp(PrevRootDir, rootdir) == 0)
  {
    for (uint8_t k = 0; k < FileCount; k++)
    {
      PrevFileList[k].fname_hash = hashFilename(FileList[k].fno.fname);
      PrevFileList[k].fsize = FileList[k].fno.fsize;
      PrevFileList[k].fdate = FileList[k].fno.fdate;
      PrevFileList[k].ftime = FileList[k].fno.ftime;
      PrevFileList[k].attr = FileList[k].attr;
      memcpy(PrevFileList[k].rawname, FileList[k].rawname, sizeof(PrevFileList[k].rawname));
    }
    PrevFileCount = FileCount;
  }
  else if (strcmp(PrevRootDir, rootdir) != 0)
  {
    PrevFileCount = 0;
  }
  snprintf(PrevRootDir, sizeof(PrevRootDir), "%s", rootdir);

  // Open root directory
  DIR dir;
  FILINFO fno;
  FRESULT result = f_opendir(&dir, rootdir);

  FileCount = 0; // reset file count
  
  // Count files in the root MZ_FD directory
  while (true)
  {
    result = f_readdir(&dir, &fno);
    if (result != FR_OK || fno.fname[0] == '\0')
    {
      // End of directory
      break;
    }

    int len = strlen(fno.fname);

    // Check for a .MZF/.mzf extension (case-sensitive match on both variants)
    if (len >= 4 && (!strcmp(fno.fname + len - 4, ".MZF") || !strcmp(fno.fname + len - 4, ".mzf")) && fno.fname[0] != '.')
    {
        struct FileEntry* entry = &FileList[FileCount];
        entry->fno = fno;
        entry->attr = 0;
        entry->size = entry->load = entry->exec = 0;
        entry->rawname[0] = '\0';

        // Reuse cached header metadata when directory entry matches
        bool cached = false;
        const uint64_t fhash = hashFilename(fno.fname);
        for (uint8_t k = 0; k < PrevFileCount; k++)
        {
          const struct FileCacheEntry* p = &PrevFileList[k];
          if (p->fname_hash == fhash &&
              p->fsize == fno.fsize &&
              p->fdate == fno.fdate &&
              p->ftime == fno.ftime)
          {
            entry->attr = p->attr;
            memcpy(entry->rawname, p->rawname, sizeof(entry->rawname));
            cached = true;
            break;
          }
        }

        // The name to list is the IBF name inside the header, not the SD
        // card filename, so read it back out of the file itself.
        if (!cached && !readHeaderInfo(rootdir, &fno, entry))
        {
            // No usable header - fall back to the SD name minus ".mzf" so the
            // file is still reachable rather than being listed as blank.
            int n = len - 4;
            if (n > (int)sizeof(entry->rawname) - 1)
                n = sizeof(entry->rawname) - 1;
            memcpy(entry->rawname, fno.fname, n);
            entry->rawname[n] = '\0';

        }

        // Starts out identical - disambiguateNames() adds a tag below if this
        // name turns out to be shared with another file.
        memcpy(entry->displayname, entry->rawname, sizeof(entry->rawname));

        if (++FileCount >= 255) break; // stop once the list is full
    }
  }
  f_closedir(&dir);

  // Sort deterministically by SD filename so multi-part files (-01, -02, -03)
  // stay in tape order regardless of FAT directory entry order.
  std::sort(FileList, FileList + FileCount, [](const FileEntry& a, const FileEntry& b) {
    return strcasecmp(a.fno.fname, b.fno.fname) < 0;
  });

  disambiguateNames();

  // NOTE - FileCount is clamped to 255, so if there are more than 255 files, only the first 255 will be stored in FileList.


  // Dump the file list in the same layout as artefacts/tools/mz_tape_info.py,
  // with the name as listed to the Z80 (;n tags included). The (cas)/(FD)
  // patch status is left out: it needs every file read in full, and this
  // scan runs while the Z80 waits.
  _DEBUG("%s: %d file(s)\n", rootdir, FileCount);
#ifdef DEBUG_FILE_LIST
  _DEBUG("%-18s %-14s %7s %7s %7s  %s\n", "Header name", "Type", "Length", "Load", "Exec", "File");
  _DEBUG("----------------------------------------------------------------------------------\n");
  for (uint8_t i = 0; i < FileCount; i++)
  {
    const struct FileEntry* e = &FileList[i];
    char type[8];
    switch (e->attr) {
      case 0x01: strcpy(type, "MCode");  break;
      case 0x02: strcpy(type, "BASIC");  break;
      case 0x03: strcpy(type, "NumArr"); break;
      case 0x04: strcpy(type, "StrArr"); break;
      case 0x05: strcpy(type, "BData");  break;
      case 0x06: strcpy(type, "700BC");  break;
      case 0x07: strcpy(type, "700TXT"); break;
      case 0x11: strcpy(type, "700TW");  break;
      default:   snprintf(type, sizeof(type), "0x%02X", e->attr); break;
    }
    // displayname is already plain ASCII (see parseHeaderInfo)
    _DEBUG("%-18s %-14s %7u  0x%04X  0x%04X  %s\n", e->displayname, type,
           (unsigned)e->size, (unsigned)e->load, (unsigned)e->exec, e->fno.fname);
  }
#endif
}


void init_led()
{
    // Initialize the GPIO pin for the LED
    gpio_init(PICO_DEFAULT_LED_PIN);
    gpio_set_dir(PICO_DEFAULT_LED_PIN, GPIO_OUT);
}

void set_led(bool on)
{
    gpio_put(PICO_DEFAULT_LED_PIN, on ? 1 : 0);
}


int main(void) {
    // prep USB logging
    stdio_init_all();
    sleep_ms(2000);

    _DEBUG("Pico-XB80 for Sharp MZ80K v1.0.0\n");

   

    // Start the Z80 expansion bus interface (PIO + DMA shadow memory). The
    // SD card and FatFs are brought up later by sdinit() from the command loop.
    xb_if_start();

    // Initialise the Sharp MZ series interface
    SharpMZ_initialise();
    
  // prep GPIO for LED - must come after setup of interface 
  // since that will change pin 25 state to input for the SD card interface

    init_led();

    set_led(true);
    sleep_ms(1000);
    set_led(false); // force off

    // Start the command loop for Sharp MZ series commands
    SharpMZ_cmdloop();
    
    // Never reaches here, unless there is problem in cmdloop.
    while (1) {
        sleep_ms(1000);
    }
}
