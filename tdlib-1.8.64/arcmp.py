#!/usr/bin/env python3
"""Compare object files inside static libraries, per architecture.

arcmp.py THEIRS.a OURS1.a [OURS2.a ...] [--arch arm64,arm64_32,armv7k]

THEIRS is the released archive (thin or universal). OURS are the libraries
our build produced (thin or universal). Every member of THEIRS (except the
symbol table) must be found, byte for byte, among OURS for the same arch.
Members are matched by name and content; duplicate names are fine.

One exception, checked by content: NAME_vers.o, the version stub Xcode
generates when it packs a library into NAME.framework (our build does not run
that step). It is accepted only if it holds exactly what Xcode writes there and
nothing else: no code, no relocations, no undefined symbols, the symbols
_NAMEVersionString and _NAMEVersionNumber (plus assembler-local ltmpN), and as
data the text "@(#)PROGRAM:NAME  PROJECT:NAME-1" with a line break, zero
padding, and the number 1.0.
"""
import argparse, collections, hashlib, os, struct, subprocess, sys, tempfile


def version_stub(name, b):
    """None if b is exactly Xcode's version stub for NAME_vers.o, else the reason it is not."""
    if not name.endswith('_vers.o'): return 'not a version stub'
    fw = name[:-len('_vers.o')]
    magic = struct.unpack_from('<I', b, 0)[0]
    if magic == 0xfeedfacf: is64, off = True, 32
    elif magic == 0xfeedface: is64, off = False, 28
    else: return 'not a Mach-O object'
    ncmds = struct.unpack_from('<I', b, 16)[0]; data = []; syms = None
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', b, off)
        if cmd in (0x1, 0x19):
            nsect = struct.unpack_from('<I', b, off + (64 if is64 else 48))[0]; so = off + (72 if is64 else 56)
            for _ in range(nsect):
                sect = b[so:so + 16].rstrip(b'\0').decode(); seg = b[so + 16:so + 32].rstrip(b'\0').decode()
                if is64: _, sz, foff, _, reloff, nreloc = struct.unpack_from('<QQIIII', b, so + 32); so += 80
                else: _, sz, foff, _, reloff, nreloc = struct.unpack_from('<IIIIII', b, so + 32); so += 68
                if nreloc: return f'{seg},{sect} has relocations'
                if sz and (seg, sect) != ('__TEXT', '__const'): return f'unexpected content in {seg},{sect}'
                if sz: data.append(b[foff:foff + sz])
        elif cmd == 0x2:
            syms = struct.unpack_from('<IIII', b, off + 8)
        off += size
    text = f'@(#)PROGRAM:{fw}  PROJECT:{fw}-1\n'.encode() + b'\0'
    want = text + b'\0' * (-len(text) % 8) + struct.pack('<d', 1.0)
    if data != [want]: return 'its data is not the expected text and number'
    if syms is None: return 'no symbol table'
    symoff, nsyms, stroff, strsize = syms; ent = 16 if is64 else 12; found = {}
    for i in range(nsyms):
        strx, ntype = struct.unpack_from('<IB', b, symoff + i * ent)
        value = struct.unpack_from('<Q' if is64 else '<I', b, symoff + i * ent + 8)[0]
        nm = b[stroff + strx:b.index(b'\0', stroff + strx)].decode()
        if (ntype & 0x0e) == 0: return f'undefined symbol {nm}'
        if nm.startswith('ltmp'): continue
        found[nm] = value
    if found != {f'_{fw}VersionString': 0, f'_{fw}VersionNumber': len(want) - 8}:
        return f'unexpected symbols {sorted(found)}'
    return None

def ar_members(data):
    assert data[:8] == b'!<arch>\n', 'not an ar archive'
    i, out = 8, []
    while i + 60 <= len(data):
        h = data[i:i + 60]
        name = h[0:16].decode().strip()
        size = int(h[48:58].decode().strip())
        body = data[i + 60:i + 60 + size]
        if name.startswith('#1/'):
            n = int(name[3:])
            name = body[:n].rstrip(b'\0').decode()
            body = body[n:]
        out.append((name, body))
        i += 60 + size
        if i % 2:
            i += 1
    return out

def thin(path, arch):
    info = subprocess.run(['lipo', '-archs', path], capture_output=True, text=True, check=True).stdout.split()
    if arch not in info:
        return None
    if len(info) == 1:
        return open(path, 'rb').read()
    with tempfile.NamedTemporaryFile(delete=False) as t:
        pass
    subprocess.run(['lipo', path, '-thin', arch, '-output', t.name], check=True)
    d = open(t.name, 'rb').read()
    os.unlink(t.name)
    return d

def skip(name):
    return name.startswith('__.SYMDEF')

def main():
    ap = argparse.ArgumentParser(usage='arcmp.py THEIRS.a OURS1.a [OURS2.a ...] [--arch arm64,arm64_32,armv7k]')
    ap.add_argument('theirs'); ap.add_argument('ours', nargs='+')
    ap.add_argument('--arch', default='arm64,arm64_32,armv7k')
    args = ap.parse_args()
    theirs, ours = args.theirs, args.ours
    total_bad = 0
    for arch in args.arch.split(','):
        t = thin(theirs, arch)
        if t is None:
            sys.exit(f'[{arch}] the released library has no such architecture: nothing was compared')
        tm = [(n, b) for n, b in ar_members(t) if not skip(n)]
        if not tm: sys.exit(f'[{arch}] the released library has no object files: nothing was compared')
        pool = collections.Counter()
        names = collections.defaultdict(list)
        src = {}
        for p in ours:
            d = thin(p, arch)
            if d is None:
                continue
            for n, b in ar_members(d):
                if skip(n):
                    continue
                h = hashlib.sha256(b).hexdigest()
                pool[(n, h)] += 1
                names[n].append(h)
                src[(n, h)] = os.path.basename(p)
        same, stub, diff, missing = 0, [], [], []
        for n, b in tm:
            h = hashlib.sha256(b).hexdigest()
            if pool[(n, h)] > 0:
                pool[(n, h)] -= 1; same += 1
            elif n in names:
                diff.append((n, len(b), ''))
            else:
                why = version_stub(n, b)
                if why is None: stub.append(n)
                else: missing.append((n, len(b), '' if why == 'not a version stub' else f': {why}'))
        extra = sum(pool.values())
        print(f'[{arch}] theirs {len(tm)} objects: identical {same}, Xcode version stub {len(stub)}, differ {len(diff)}, '
              f'not built by us {len(missing)}; ours left over {extra}')
        for n in stub:
            print(f'   STUB    {n}: only the expected text and the number 1.0')
        for n, s, why in diff[:40]:
            print(f'   DIFFER  {n} ({s} bytes)')
        for n, s, why in missing[:40]:
            print(f'   MISSING {n} ({s} bytes){why}')
        total_bad += len(diff) + len(missing)
    print('ALL MATCH: every object identical, apart from Xcode\'s version stub with exactly the expected content'
          if total_bad == 0 else f'{total_bad} objects not identical')
    return 0 if total_bad == 0 else 1

if __name__ == '__main__':
    sys.exit(main())
