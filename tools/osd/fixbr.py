"""Turns short branches that are out of range into long ones (JEQ/JNE/...), until osd_a8.asm assembles."""
import re, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asm import Assembler, AsmError
p = os.path.join(os.path.dirname(os.path.abspath(__file__)), sys.argv[1] if len(sys.argv) > 1 else 'osd_a8.asm')
MAP = {'BEQ': 'JEQ', 'BNE': 'JNE', 'BCS': 'JCS', 'BCC': 'JCC', 'BMI': 'JMI', 'BPL': 'JPL'}
for _ in range(200):
    lines = open(p).read().split('\n')
    try:
        Assembler().assemble('\n'.join(lines), 0x8000, 0x8000)
        print('ok'); break
    except AsmError as e:
        m = re.match(r'Zeile (\d+): Sprung zu weit', str(e))
        if not m: raise
        n = int(m.group(1)) - 1
        l = lines[n]
        mm = re.search(r'\b(BEQ|BNE|BCS|BCC|BMI|BPL)\b', l)
        if not mm: raise
        lines[n] = l[:mm.start()] + MAP[mm.group(1)] + l[mm.end():]
        print('long:', lines[n].strip())
        open(p, 'w').write('\n'.join(lines))
