"""build/drive_sound.txt (tb_drive_sound) -> build/drive_sound.wav, 48 kHz mono.
SPDX-License-Identifier: GPL-3.0-or-later"""
import os, struct, wave
build = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build')
with open(os.path.join(build, 'drive_sound.txt')) as f:
    v = [int(x) for x in f]
with wave.open(os.path.join(build, 'drive_sound.wav'), 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
    w.writeframes(struct.pack(f'<{len(v)}h', *v))
print(f'drive_sound.wav: {len(v) / 48000:.1f} s, peak {max(map(abs, v))}')
