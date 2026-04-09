#!/usr/bin/env python3
"""
fix_scroll_physics.py — run from Flutter project root:
    python3 fix_scroll_physics.py

Adds ClampingScrollPhysics to all scrollable widgets and
color: const Color(0xFF33B0F4) to all RefreshIndicators across dashboards.
"""
import re, shutil, sys
from pathlib import Path

TARGETS = [
    'lib/screens/dashboards/admin_dashboard.dart',
    'lib/screens/dashboards/doctor_dashboard.dart',
    'lib/screens/dashboards/patient_dashboard.dart',
    'lib/screens/dashboards/medical_history.dart',
]

CLAMP   = 'physics: const ClampingScrollPhysics(),'
PRIMARY = 'color: const Color(0xFF33B0F4),'

# Matches ListView / SingleChildScrollView even inside ternary expressions
SCROLL_PAT = re.compile(
    r'^(\s*)(?:return\s+|child:\s+|:\s+)?'
    r'(ListView(?:\.(?:separated|builder|custom))?\(|SingleChildScrollView\()'
)
RI_PAT = re.compile(r'^(\s*)((?:return\s+)?RefreshIndicator\()')


def patch(src: str):
    lines = src.split('\n')
    out = []
    nc = nr = 0
    i = 0
    while i < len(lines):
        line = lines[i]
        m = SCROLL_PAT.match(line)
        if m:
            la = '\n'.join(lines[i:i+10])
            if 'physics:' not in la:
                out.append(line)
                indent = len(line) - len(line.lstrip()) + 2
                out.append(' ' * indent + CLAMP)
                nc += 1; i += 1; continue
        m2 = RI_PAT.match(line)
        if m2:
            la = '\n'.join(lines[i:i+6])
            if 'color:' not in la:
                out.append(line)
                indent = len(line) - len(line.lstrip()) + 2
                out.append(' ' * indent + PRIMARY)
                nr += 1; i += 1; continue
        out.append(line)
        i += 1
    return '\n'.join(out), nc, nr


def main():
    root = Path('.')
    if not (root / 'lib').exists():
        print('❌  Run from your Flutter project root (folder with lib/).')
        sys.exit(1)
    tc = tr = 0
    for rel in TARGETS:
        path = root / rel
        if not path.exists():
            print(f'⚠️   Not found: {rel}')
            continue
        shutil.copy(path, path.with_suffix('.dart.bak'))
        src = path.read_text(encoding='utf-8')
        patched, nc, nr = patch(src)
        path.write_text(patched, encoding='utf-8')
        print(f'✅  {rel}')
        print(f'    +{nc} ClampingScrollPhysics  |  +{nr} RefreshIndicator color')
        tc += nc; tr += nr
    print(f'\nDone — {tc} physics fixes, {tr} color fixes.')
    print('Backups saved as *.dart.bak')

if __name__ == '__main__':
    main()
