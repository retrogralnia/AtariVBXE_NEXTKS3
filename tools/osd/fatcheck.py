"""Independent reader and checker for FAT32 card images (no code shared with sdmodel.py).

Usage: python fatcheck.py image...
SPDX-License-Identifier: GPL-3.0-or-later
"""
import sys
from collections import namedtuple

# directory entry: name (11 bytes), attributes, first cluster, size, long name, offset in the image
Entry = namedtuple('Entry', 'name attr cluster size long offset')


class FatError(Exception):
    pass


def _le(data, at, count):
    return int.from_bytes(data[at:at + count], 'little')


class Fat:
    """FAT32 volume in a card image, with or without partition table. Reads the image on every call, so
    changes of the image are seen. `root` = first cluster of the root directory."""

    def __init__(self, img):
        self.img = img
        self.start = 0
        if _le(img, 510, 2) != 0xAA55:
            raise FatError('no signature in sector 0')
        if bytes(img[82:87]) != b'FAT32':
            kind = img[446 + 4]
            if kind not in (0x0B, 0x0C):
                raise FatError(f'partition type {kind:02X}')
            self.start = _le(img, 446 + 8, 4) * 512
        b = bytes(img[self.start:self.start + 512])
        if _le(b, 510, 2) != 0xAA55 or _le(b, 11, 2) != 512 or b[82:87] != b'FAT32':
            raise FatError('no FAT32 boot sector')
        self.cluster_bytes = b[13] * 512
        self.fat_count = b[16]
        self.fat_bytes = _le(b, 36, 4) * 512
        self.root = _le(b, 44, 4)
        self.fat_at = self.start + _le(b, 14, 2) * 512
        self.data_at = self.fat_at + self.fat_count * self.fat_bytes
        self.clusters = (self.start + _le(b, 32, 4) * 512 - self.data_at) // self.cluster_bytes
        if self.fat_bytes < (self.clusters + 2) * 4:
            raise FatError('FAT too small')

    # ---- clusters ----
    def next(self, cluster, copy=0):
        """FAT entry of a cluster (28 bits)."""
        return _le(self.img, self.fat_at + copy * self.fat_bytes + cluster * 4, 4) & 0x0FFFFFFF

    def chain(self, cluster):
        """All clusters of a chain; an empty file (cluster 0) has none."""
        result, seen = [], set()
        while cluster < 0x0FFFFFF8 and not (cluster == 0 and not result):
            if not 2 <= cluster < self.clusters + 2 or cluster in seen:
                raise FatError(f'bad chain: cluster {cluster} after {result[-3:]}')
            seen.add(cluster)
            result.append(cluster)
            cluster = self.next(cluster)
        return result

    def clus(self, cluster):
        """Contents of one cluster."""
        at = self.data_at + (cluster - 2) * self.cluster_bytes
        return self.img[at:at + self.cluster_bytes]

    def fats_equal(self):
        copies = [bytes(self.img[self.fat_at + k * self.fat_bytes:self.fat_at + (k + 1) * self.fat_bytes])
                  for k in range(self.fat_count)]
        return all(c == copies[0] for c in copies)

    def allocated(self):
        """Set of all clusters that are not free."""
        table = memoryview(bytes(self.img[self.fat_at:self.fat_at + (self.clusters + 2) * 4])).cast('I')
        return {k for k in range(2, self.clusters + 2) if table[k] & 0x0FFFFFFF}

    # ---- directories ----
    def entries(self, cluster):
        """Files, directories and the volume label of a directory; deleted entries are left out."""
        result = []
        parts, expected = [], None                  # long name collected so far, its checksum
        for number in self.chain(cluster or self.root):
            at = self.data_at + (number - 2) * self.cluster_bytes
            for offset in range(at, at + self.cluster_bytes, 32):
                e = bytes(self.img[offset:offset + 32])
                if e[0] == 0:
                    return result
                if e[0] == 0xE5:
                    parts = []
                    continue
                if e[11] & 0x3F == 0x0F:
                    if e[0] & 0x40:
                        parts, expected = [], e[13]
                    elif not parts or e[0] != parts[0][0] - 1 or e[13] != expected:
                        raise FatError(f'long name entries out of order at {offset:X}')
                    parts.insert(0, (e[0] & 0x3F, e[1:11] + e[14:26] + e[28:32]))
                    continue
                long = ''
                if parts:
                    total = 0
                    for b in e[:11]:
                        total = (((total & 1) << 7) + (total >> 1) + b) % 256
                    if total != expected or parts[0][0] != 1:
                        raise FatError(f'long name does not belong to {e[:11]}')
                    long = b''.join(p[1] for p in parts).decode('utf-16-le').split('\0')[0]
                    parts = []
                result.append(Entry(e[:11], e[11], _le(e, 20, 2) << 16 | _le(e, 26, 2), _le(e, 28, 4), long, offset))
        return result

    def find(self, cluster, name):
        """Entry with an 11 byte name in the directory that starts at `cluster`, or None."""
        for e in self.entries(cluster):
            if e.name == name and not e.attr & 0x08:
                return e
        return None

    def path(self, path):
        """Entry for a path such as '/ATARI/GAME.ATR', or None."""
        cluster, e = self.root, None
        for part in path.strip('/').split('/'):
            base, _, ext = part.upper().partition('.')
            e = self.find(cluster, (base.ljust(8) + ext.ljust(3)).encode('ascii'))
            if e is None:
                return None
            cluster = e.cluster
        return e

    def read(self, entry):
        """Contents of a file."""
        return b''.join(bytes(self.clus(c)) for c in self.chain(entry.cluster))[:entry.size]

    # ---- whole volume ----
    def check(self, lost_ok=False):
        """List of problems (empty = volume in order). lost_ok: clusters outside all files are allowed."""
        problems = [] if self.fats_equal() else ['the FATs differ']
        owner = {}

        def claim(cluster, who):
            chain = self.chain(cluster)
            for c in chain:
                if c in owner:
                    problems.append(f'cluster {c} belongs to {owner[c]} and {who}')
                    raise FatError('stopped')
                owner[c] = who
            return chain

        def walk(cluster, parent, where):
            claim(cluster, where or '/')
            entries = self.entries(cluster)
            if where:
                dots = [(e.name.rstrip(), e.cluster) for e in entries[:2]]
                if dots != [(b'.', cluster), (b'..', 0 if parent == self.root else parent)]:
                    problems.append(f'{where}: wrong . or .. entry')
                entries = entries[2:]
            names = [e.name for e in entries if not e.attr & 0x08]
            if len(set(names)) != len(names):
                problems.append(f'{where or "/"}: name used twice')
            for e in entries:
                who = f'{where}/{e.name.decode("latin-1")}'
                if e.attr & 0x08:
                    continue
                if e.attr & 0x10:
                    walk(e.cluster, cluster, who)
                elif len(claim(e.cluster, who)) != -(-e.size // self.cluster_bytes):
                    problems.append(f'{who}: size {e.size} does not match the chain')

        try:
            walk(self.root, self.root, '')
        except FatError as e:
            problems.append(str(e))
        lost = self.allocated() - set(owner)
        if lost and not lost_ok:
            problems.append(f'{len(lost)} clusters allocated but not used, first {min(lost)}')
        return problems


def main(names):
    bad = False
    for name in names:
        with open(name, 'rb') as f:
            problems = Fat(bytearray(f.read())).check()
        print(f'{name}: {"ok" if not problems else "; ".join(problems)}')
        bad |= bool(problems)
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
