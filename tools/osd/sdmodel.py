"""SD card in SPI mode and a generator for FAT32 card images, for the firmware tests.

SPDX-License-Identifier: GPL-3.0-or-later
"""
import random
import struct

SECTOR = 512
RESERVED = 32                       # sectors before the first FAT
PARTITION_LBA = 2048
END_OF_CHAIN = 0x0FFFFFFF
STAMP = struct.pack('<HH', 12 << 11, (2020 - 1980) << 9 | 1 << 5 | 1)     # 2020-01-01 12:00


# ---- FAT32 image -----------------------------------------------------------------------------------

def _pack_name(name):
    """'NAME.EXT' -> the 11 bytes of a directory entry."""
    base, _, ext = name.partition('.')
    if not 1 <= len(base) <= 8 or len(ext) > 3 or name != name.upper() or ' ' in name or '.' in ext:
        raise ValueError(f'not a short file name: {name}')
    return (base.ljust(8) + ext.ljust(3)).encode('ascii')


def _entry(name11, attr, cluster, size):
    return (name11 + bytes([attr, 0, 0]) + STAMP + STAMP[2:] + struct.pack('<H', cluster >> 16)
            + STAMP + struct.pack('<HI', cluster & 0xFFFF, size))


def _long_entries(long_name, name11):
    """VFAT entries of a long name, in the order in which they stand before the short entry."""
    checksum = 0
    for b in name11:
        checksum = ((checksum >> 1 | checksum << 7) + b) & 0xFF
    units = long_name.encode('utf-16-le')
    count = (len(units) + 25) // 26
    if len(units) % 26:
        units = (units + b'\0\0').ljust(count * 26, b'\xFF')
    entries = []
    for number in range(count, 0, -1):
        part = units[(number - 1) * 26:number * 26]
        order = number | (0x40 if number == count else 0)
        entries.append(bytes([order]) + part[:10] + bytes([0x0F, 0, checksum]) + part[10:22] + b'\0\0' + part[22:])
    return b''.join(entries)


class _Node:
    """File (data) or directory (children) of the image."""

    def __init__(self, name='', long_name='', data=None):
        self.name, self.long_name, self.data = name, long_name, data
        self.children = {}
        self.chain = []

    @property
    def is_dir(self):
        return self.data is None

    def directory(self, name):
        if name not in self.children:
            self.children[name] = _Node(name)
        return self.children[name]

    def ordered(self, dirs_first):
        nodes = list(self.children.values())
        return sorted(nodes, key=lambda n: not n.is_dir) if dirs_first else nodes


class _Allocator:
    """Hands out clusters: in sequence, or as short runs spread around in a reproducible way."""

    def __init__(self, first, limit, fragment, seed):
        self.next, self.limit, self.fragment = first, limit, fragment
        self.random = random.Random(seed)
        self.holes = []

    def _fresh(self, count):
        run = list(range(self.next, self.next + count))
        self.next += count
        if self.next > self.limit:
            raise ValueError('image too small for the files')
        return run

    def take(self, count):
        if not self.fragment:
            return self._fresh(count)
        chain = []
        while len(chain) < count:
            length = min(count - len(chain), self.random.randint(1, 4))
            if self.holes and self.random.random() < 0.4:       # jump back into a hole
                hole = self.holes.pop(self.random.randrange(len(self.holes)))
                chain += hole[:length]
                if hole[length:]:
                    self.holes.append(hole[length:])
            else:
                self.holes.append(self._fresh(self.random.randint(1, 5)))
                chain += self._fresh(length)
        return chain


def make_fat32(files, subdir='ATARI', total_mb=64, fragment=False, spc=1, mbr=True, occupied=0,
               dirs_first=False, label='ATARITEST', seed=1):
    """Returns a card image (bytearray) with the given files.

    files       {path: contents}; the path is relative to `subdir`, or to the root directory if it starts
                with '/'. 'DIR/SHORT.EXT|long name.ext' gives the file a VFAT long name.
    fragment    spread the clusters of files and directories (the same way for the same `seed`)
    spc         sectors per cluster; mbr=False: no partition table, the volume starts at sector 0
    occupied    number of clusters in use before the first file
    dirs_first  subdirectories before the files in every directory
    """
    root = _Node()
    base = root
    for part in filter(None, (subdir or '').split('/')):
        base = base.directory(part)
    for key, data in files.items():
        path, _, long_name = key.partition('|')
        node = root if path.startswith('/') else base
        *parents, name = path.strip('/').split('/')
        for part in parents:
            node = node.directory(part)
        node.children[name] = _Node(name, long_name, bytes(data))

    # geometry
    start = PARTITION_LBA if mbr else 0
    total = total_mb * 2048 - start
    fat_sectors = 1
    while True:
        clusters = (total - RESERVED - 2 * fat_sectors) // spc
        needed = ((clusters + 2) * 4 + SECTOR - 1) // SECTOR
        if needed <= fat_sectors:
            break
        fat_sectors = needed
    data_lba = start + RESERVED + 2 * fat_sectors
    cluster_size = spc * SECTOR
    img = bytearray(total_mb << 20)
    fat = {0: 0x0FFFFFF8, 1: END_OF_CHAIN}

    def link(chain):
        for here, following in zip(chain, chain[1:] + [END_OF_CHAIN]):
            fat[here] = following

    def store(chain, data):
        for i, cluster in enumerate(chain):
            part = data[i * cluster_size:(i + 1) * cluster_size]
            at = (data_lba + (cluster - 2) * spc) * SECTOR
            img[at:at + len(part)] = part
        link(chain)

    def directory_size(node):
        entries = 4                                             # label or dots, deleted entry, end
        for child in node.children.values():
            entries += 1 + (len(child.long_name.encode('utf-16-le')) + 25) // 26
        return entries * 32

    # clusters: the root directory is always cluster 2
    allocator = _Allocator(3 + occupied, clusters + 2, fragment, seed)
    for cluster in range(3, 3 + occupied):
        fat[cluster] = END_OF_CHAIN

    def allocate(node):
        size = directory_size(node) if node.is_dir else len(node.data)
        count = (size + cluster_size - 1) // cluster_size
        node.chain = [2] + allocator.take(count - 1) if node is root else allocator.take(count)
        for child in node.ordered(dirs_first):
            allocate(child)

    def first(node):
        return node.chain[0] if node.chain else 0

    def write(node, parent):
        if not node.is_dir:
            store(node.chain, node.data)
            return
        if node is root:
            data = _entry(label.ljust(11)[:11].encode('ascii'), 0x08, 0, 0)
        else:                                                   # '..' to the root directory is cluster 0
            data = (_entry(b'.'.ljust(11), 0x10, first(node), 0)
                    + _entry(b'..'.ljust(11), 0x10, 0 if parent is root else first(parent), 0))
        data += _entry(b'\xE5LDFILE' + b' ATR', 0x20, 0, 1234)  # deleted file
        for child in node.ordered(dirs_first):
            name11 = _pack_name(child.name)
            if child.long_name:
                data += _long_entries(child.long_name, name11)
            data += _entry(name11, 0x10 if child.is_dir else 0x20, first(child),
                           0 if child.is_dir else len(child.data))
            write(child, node)
        store(node.chain, data)

    allocate(root)
    write(root, root)

    # boot sector, its copy, FSINFO (free count and next free cluster: unknown)
    boot = (b'\xEB\x58\x90' + b'MSWIN4.1'
            + struct.pack('<HBHBHHBHHHII', SECTOR, spc, RESERVED, 2, 0, 0, 0xF8, 0, 63, 255, start, total)
            + struct.pack('<IHHIHH', fat_sectors, 0, 0, 2, 1, 6) + bytes(12)
            + struct.pack('<BBBI', 0x80, 0, 0x29, 0x20200101) + label.ljust(11)[:11].encode('ascii') + b'FAT32   ')
    boot = boot.ljust(510, b'\0') + b'\x55\xAA'
    info = (b'RRaA'.ljust(484, b'\0') + b'rrAa' + b'\xFF' * 8).ljust(508, b'\0') + b'\0\0\x55\xAA'
    for sector, data in ((0, boot), (1, info), (6, boot), (7, info)):
        at = (start + sector) * SECTOR
        img[at:at + SECTOR] = data
    if mbr:
        img[446:462] = struct.pack('<B3sB3sII', 0, b'\xFE\xFF\xFF', 0x0C, b'\xFE\xFF\xFF', start, total)
        img[510:512] = b'\x55\xAA'
    for copy in range(2):
        at = (start + RESERVED + copy * fat_sectors) * SECTOR
        for cluster, value in fat.items():
            struct.pack_into('<I', img, at + 4 * cluster, value)
    return img


# ---- SD card ------------------------------------------------------------------------------------------

def crc16_byte(crc, b):
    """CRC-16 of SD data blocks: polynomial x^16 + x^12 + x^5 + 1, start value 0."""
    crc ^= b << 8
    for _ in range(8):
        crc = (crc << 1 ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


_CRC16 = [crc16_byte(0, high) for high in range(256)]


def crc16(data):
    crc = 0
    for b in data:
        crc = (crc << 8 & 0xFF00) ^ _CRC16[crc >> 8 ^ b]
    return crc


def crc7(data):
    """Last byte of a command: CRC-7 (x^7 + x^3 + 1) in bits 7:1, bit 0 set."""
    crc = 0
    for b in data:
        for k in range(7, -1, -1):
            feedback = crc >> 6 ^ b >> k & 1
            crc = (crc << 1 & 0x7F) ^ (0x09 if feedback else 0)
    return crc << 1 | 1


class SDCard:
    """SD card, SPI mode. The image (bytearray) is changed in place by write commands.

    img            card contents
    sdhc           True: block addresses, False: SDSC with byte addresses
    v2             False: old card that does not know CMD8 (only useful with sdhc=False)
    ncr            $FF bytes before every response
    token_delay    $FF bytes between the response and the data token of a read
    busy           $00 bytes after a written block
    strict         assertion error if MOSI is not $FF while the card answers, or if the 74 clocks
                   without chip select before the first command are missing

    Counters: `reads`, `writes` (data blocks). `corrupt`: set of read numbers (first read = 1) that get a
    wrong bit; the CRC is the one of the right data.
    For subclasses: exec(c) gets the six bytes of a command and puts the answer into the list `out`;
    `cmd` command bytes so far, `idle` idle state, `acmd` CMD55 seen, `a41` number of ACMD41 tries.
    """

    READY_TRY = 3                           # the ACMD41 try that ends the idle state

    def __init__(self, img, sdhc=True, v2=True, ncr=1, token_delay=2, busy=4, strict=False):
        self.img = img
        self.sdhc, self.v2 = sdhc, v2
        self.ncr, self.token_delay, self.busy = ncr, token_delay, busy
        self.strict = strict
        self.reads = self.writes = 0
        self.corrupt = set()
        self.cs = False
        self.idle = True
        self.acmd = False
        self.a41 = 0
        self.out = []
        self.cmd = []
        self._block = None                  # write command: (offset in the image, received bytes)
        self._free_clocks = 0

    def select(self, on):
        on = bool(on)
        if on != self.cs:
            self.cs = on
            self.out = []
            self.cmd = []
            self._block = None

    def xfer(self, b):
        """One SPI byte: takes the MOSI byte, returns the MISO byte."""
        if not self.cs:
            if b == 0xFF:
                self._free_clocks += 8
            return 0xFF
        answer = 0xFF
        if self.out:
            answer = self.out.pop(0)
            if self.strict:
                assert b == 0xFF, f'SD card: MOSI ${b:02X} while the card answers'
        if self._block is not None:
            self._receive(b)
        elif self.cmd or b & 0xC0 == 0x40:
            self.cmd.append(b)
            if len(self.cmd) == 6:
                c, self.cmd = self.cmd, []
                if self.strict:
                    assert self._free_clocks >= 74, 'SD card: no 74 clocks without CS before the first command'
                self.exec(c)
        return answer

    def _receive(self, b):
        offset, data = self._block
        if self.out:                        # response still running
            return
        if not data and b != 0xFE:          # waiting for the start token
            return
        data.append(b)
        if len(data) == 1 + SECTOR + 2:
            self.img[offset:offset + SECTOR] = bytes(data[1:1 + SECTOR])
            self.writes += 1
            self._block = None
            self.out = [0xE5] + [0x00] * self.busy

    def _answer(self, *data):
        self.out = [0xFF] * self.ncr + list(data)

    def _offset(self, argument):
        """Offset of the addressed block in the image, None if the address is wrong."""
        offset = argument * SECTOR if self.sdhc else argument
        return offset if offset % SECTOR == 0 and offset + SECTOR <= len(self.img) else None

    def exec(self, c):
        number = c[0] & 0x3F
        argument = int.from_bytes(bytes(c[1:5]), 'big')
        application, self.acmd = self.acmd, False
        r1 = 1 if self.idle else 0
        if number in (0, 8) and c[5] != crc7(c[:5]):
            if number == 8:
                self._answer(r1 | 0x08)
            return                                              # CMD0 with a wrong CRC: no answer
        if number == 0:
            self.idle = True
            self.a41 = 0
            self._answer(0x01)
        elif number == 8 and self.v2:
            self._answer(r1, 0x00, 0x00, c[3] & 0x0F, c[4])
        elif number == 55:
            self.acmd = True
            self._answer(r1)
        elif number == 41 and application:
            self.a41 += 1
            host_ok = not self.sdhc or c[1] & 0x40              # SDHC needs a host that knows SDHC (HCS)
            if self.a41 >= self.READY_TRY and host_ok:
                self.idle = False
            self._answer(1 if self.idle else 0)
        elif number == 58:
            power = 0x00 if self.idle else 0xC0 if self.sdhc else 0x80
            self._answer(r1, power, 0xFF, 0x80, 0x00)
        elif number == 16 and not self.idle:
            self._answer(0x00 if argument == SECTOR else 0x40)
        elif number in (17, 24) and not self.idle:
            offset = self._offset(argument)
            if offset is None:
                self._answer(0x40)
            elif number == 17:
                self._read(offset)
            else:
                self._block = (offset, [])
                self._answer(0x00)
        else:
            self._answer(r1 | 0x04)                             # illegal command

    def _read(self, offset):
        self.reads += 1
        data = bytearray(self.img[offset:offset + SECTOR])
        crc = crc16(data)
        if self.reads in self.corrupt:
            data[self.reads * 37 % SECTOR] ^= 0x10
        self._answer(0x00, *[0xFF] * self.token_delay, 0xFE, *data, crc >> 8, crc & 0xFF)
