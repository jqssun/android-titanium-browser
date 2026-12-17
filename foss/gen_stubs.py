#!/usr/bin/env python3

import argparse
import collections
import io
import os
import re
import subprocess
import sys
import tempfile
import zipfile

PLATFORM_PREFIXES = ('java.', 'javax.', 'android.', 'androidx.', 'kotlin.', 'org.json.', 'dalvik.', 'org.w3c.', 'org.xml.')
PRIMITIVES = {'void', 'boolean', 'byte', 'char', 'short', 'int', 'long', 'float', 'double'}
DEFAULTS = {'boolean': 'false', 'char': "'\\0'", 'void': None}
OBFUSCATED = re.compile(r'(^|[.$])zz[a-z]{1,3}($|[.$])')
ROOT = re.compile(r'com\s*\.\s*google\s*\.\s*android\s*\.\s*gms(?:\s*\.\s*[A-Za-z0-9_]+)+')
HEADER = re.compile(
    r'^(?P<mods>(?:(?:public|protected|private|static|final|abstract|sealed|non-sealed)\s+)*)'
    r'(?P<kind>class|interface)\s+(?P<name>[\w.$]+)(?P<tparams><.*?>)?'
    r'(?:\s+extends\s+(?P<ext>.+?))?(?:\s+implements\s+(?P<impl>.+?))?(?:\s+permits\s+.+?)?\s*\{$')
Member = collections.namedtuple('Member', 'kind mods tparams type name params throws value')
Klass = collections.namedtuple('Klass', 'name mods kind tparams extends implements members')


def run(*cmd):
    r = subprocess.run(cmd, capture_output=True, encoding='utf-8')
    if r.returncode:
        sys.exit(r.stderr.strip())
    return r.stdout


def classes(jar):
    return {n[:-6].replace('/', '.') for n in zipfile.ZipFile(io.BytesIO(jar)).namelist()
            if n.endswith('.class') and not re.search(r'\$\d', n) and 'module-info' not in n}


def split_top(s, sep=','):
    out, depth, cur = [], 0, ''
    for ch in s:
        if ch in '<(':
            depth += 1
        elif ch in '>)':
            depth -= 1
        if ch == sep and depth == 0:
            out.append(cur.strip())
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def dotted(t):
    return t.replace('$', '.')


def erase(t):
    while '<' in t:
        t2 = re.sub(r'<[^<>]*>', '', t)
        if t2 == t:
            break
        t = t2
    return dotted(t).replace('...', '[]').strip()


def type_names(t):
    t = re.sub(r'\b(extends|super)\b', ' ', t)
    return {n for n in re.findall(r'[A-Za-z_][\w.$]*', t) if '.' in n}


def default_value(t):
    return DEFAULTS[t] if t in DEFAULTS else '0' if t in PRIMITIVES else 'null'


def parse_javap(text):
    out = []
    cur = None
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith('Compiled from') or line.startswith('Picked up'):
            continue
        if cur is None:
            m = HEADER.match(line)
            if m:
                cur = Klass(m['name'], m['mods'].split(), m['kind'], m['tparams'] or '', m['ext'] or '', m['impl'] or '', [])
            continue
        if line == '}':
            out.append(cur)
            cur = None
            continue
        if not line.endswith(';') or line.endswith('static {};'):
            continue
        line = line[:-1]
        value = None
        if ' = ' in line and '(' not in line.split(' = ')[0]:
            line, value = line.split(' = ', 1)
        mods = []
        words = line.split(' ')
        while words and words[0] in ('public', 'protected', 'static', 'final', 'abstract', 'default',
                                     'native', 'synchronized', 'transient', 'volatile', 'strictfp'):
            mods.append(words.pop(0))
        rest = ' '.join(words)
        tparams = ''
        if rest.startswith('<'):
            depth = 0
            for i, ch in enumerate(rest):
                depth += ch == '<'
                depth -= ch == '>'
                if depth == 0:
                    tparams, rest = rest[:i + 1], rest[i + 1:].strip()
                    break
        if '(' in rest:
            head, tail = rest.split('(', 1)
            params, after = tail.rsplit(')', 1)
            throws = [t.strip() for t in after.split('throws', 1)[1].split(',')] if 'throws' in after else []
            head = head.rsplit(' ', 1)
            rtype, name, kind = (None, head[0], 'ctor') if len(head) == 1 else (head[0], head[1], 'method')
            cur.members.append(Member(kind, mods, tparams, rtype, name, split_top(params), throws, None))
        else:
            parts = rest.rsplit(' ', 1)
            if len(parts) == 2:
                cur.members.append(Member('field', mods, '', parts[0], parts[1], [], [], value))
    return out


class Generator:
    def __init__(self, known, classes):
        self.known = known
        self.classes = classes

    def resolvable(self, t):
        for n in type_names(t):
            n = dotted(n)
            if OBFUSCATED.search(n) or n.startswith('kotlin.jvm.internal.'):
                return False
            if not (n in self.known or n in self.classes or n.startswith(PLATFORM_PREFIXES)):
                return False
        return True

    def emit(self, k, nested, indent=''):
        simple = k.name.rsplit('.', 1)[-1].rsplit('$', 1)[-1]
        is_annotation = k.kind == 'interface' and 'java.lang.annotation.Annotation' in k.extends
        is_enum = k.extends.startswith('java.lang.Enum<')
        mods = [m for m in k.mods if m in ('public', 'protected', 'abstract', 'static')]
        if indent and 'static' not in mods and k.kind == 'class':
            mods.append('static')
        if is_enum or is_annotation:
            mods = [m for m in mods if m != 'abstract']
        tparams = re.sub(r'\s+extends\s+java\.lang\.Object\b', '', dotted(k.tparams))
        out = []
        if is_annotation:
            out.append(f'{indent}{" ".join(mods)} @interface {simple} {{')
        elif is_enum:
            out.append(f'{indent}{" ".join(mods)} enum {simple} {{')
            consts = [m.name for m in k.members if m.kind == 'field' and dotted(m.type) == dotted(k.name)]
            out.append(f'{indent}  {", ".join(consts)};')
        else:
            head = f'{indent}{" ".join(mods)} {k.kind} {simple}{tparams}'
            if k.extends and k.kind == 'class' and self.resolvable(k.extends) and dotted(k.extends) != 'java.lang.Object':
                head += f' extends {dotted(k.extends)}'
            sups = [dotted(s) for s in split_top(k.extends if k.kind == 'interface' else k.implements)
                    if s and self.resolvable(s)]
            if sups:
                head += (' extends ' if k.kind == 'interface' else ' implements ') + ', '.join(sups)
            out.append(head + ' {')
        has_noarg = False
        seen = set()
        for m in sorted(k.members, key=lambda m: m.kind != 'field' and m.type == 'java.lang.Object'):
            if not all(self.resolvable(t) for t in [m.type or ''] + m.params + m.throws if t):
                continue
            key = (m.kind, m.name, tuple(erase(p) for p in m.params))
            if m.kind != 'field' and key in seen:
                continue
            seen.add(key)
            mm = [x for x in m.mods if x in ('public', 'protected', 'static', 'abstract', 'default')]
            if m.kind == 'field':
                if is_enum and dotted(m.type) == dotted(k.name):
                    continue
                t = dotted(m.type)
                if is_annotation or k.kind == 'interface':
                    mm = []
                init = m.value
                if init is None and 'final' in m.mods:
                    init = default_value(t)
                    nk = self.classes.get(t)
                    if nk and nk.kind == 'class' and 'abstract' not in nk.mods and t.startswith(dotted(k.name) + '.'):
                        init = f'new {t}()'
                if 'final' in m.mods and 'static' in m.mods:
                    mm.append('final')
                if m.value is not None:
                    if t == 'java.lang.String' and not init.startswith('"'):
                        init = '"' + init + '"'
                    if t == 'long':
                        init = init.rstrip('lL') + 'L'
                    if t == 'float':
                        init = init.rstrip('fF') + 'f'
                    if t == 'double':
                        init = init.rstrip('dD')
                    if t in ('double', 'float'):
                        w = 'Double' if t == 'double' else 'Float'
                        init = {'Infinity': f'{w}.POSITIVE_INFINITY', '-Infinity': f'{w}.NEGATIVE_INFINITY',
                                'NaN': f'{w}.NaN'}.get(init.rstrip('fF'), init)
                out.append(f'{indent}  {" ".join(mm)} {t} {m.name}' + (f' = {init};' if init is not None else ';'))
                continue
            params = ', '.join(f'{dotted(p)} p{i}' for i, p in enumerate(m.params))
            throws = f' throws {", ".join(dotted(t) for t in m.throws)}' if m.throws else ''
            tp = re.sub(r'\s+extends\s+java\.lang\.Object\b', '', dotted(m.tparams))
            tp = tp + ' ' if tp else ''
            if m.kind == 'ctor':
                if is_enum or k.kind == 'interface':
                    continue
                has_noarg |= not m.params
                out.append(f'{indent}  {"public" if "public" in mm else "protected"} {tp}{simple}({params}){throws} {{ }}')
                continue
            if is_annotation:
                out.append(f'{indent}  {dotted(m.type)} {m.name}();')
                continue
            body = ' { throw new UnsupportedOperationException(); }'
            if 'abstract' in mm or (k.kind == 'interface' and 'static' not in mm and 'default' not in mm):
                body = ';'
            if k.kind == 'interface':
                mm = [x for x in mm if x not in ('public', 'abstract')]
            out.append(f'{indent}  {" ".join(mm)} {tp}{dotted(m.type)} {m.name}({params}){throws}{body}')
        if k.kind == 'class' and not is_enum and not is_annotation and not has_noarg:
            out.append(f'{indent}  public {simple}() {{ }}')
        for n in nested.get(k.name, []):
            out += self.emit(n, nested, indent + '  ')
        out.append(f'{indent}}}')
        return out


def reachable(parsed, roots, known):
    by_dotted = {dotted(n): n for n in parsed}
    todo = []
    for t in roots:
        while t and t not in by_dotted:
            t = t.rsplit('.', 1)[0] if '.' in t else ''
        if t:
            todo.append(by_dotted[t])
    keep = set()
    while todo:
        n = todo.pop()
        if n in keep:
            continue
        keep.add(n)
        k = parsed[n]
        refs = set()
        for t in [k.extends, k.implements, k.tparams]:
            refs |= type_names(t)
        for m in k.members:
            for t in [m.type or '', m.tparams] + m.params + m.throws:
                refs |= type_names(t)
        if '$' in n:
            refs.add(dotted(n.rsplit('$', 1)[0]))
        todo += [c for c in parsed if c.startswith(n + '$') and '$' not in c[len(n) + 1:]]
        todo += [by_dotted[r] for r in map(dotted, refs) if r in by_dotted and r not in known]
    for n in list(keep):
        while '$' in n:
            n = n.rsplit('$', 1)[0]
            if n in parsed:
                keep.add(n)
    return {n: parsed[n] for n in sorted(keep)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('aars', nargs='+')
    ap.add_argument('--exclude', nargs='+', required=True)
    args = ap.parse_args()
    read = lambda aar: zipfile.ZipFile(aar).read('classes.jar')
    known = set().union(*(classes(read(a)) for a in args.exclude))
    parsed = {}
    with tempfile.TemporaryDirectory() as tmp:
        jar = os.path.join(tmp, 'classes.jar')
        for aar in args.aars:
            with open(jar, 'wb') as f:
                f.write(read(aar))
            names = sorted(classes(read(aar)) - known)
            for i in range(0, len(names), 200):
                for k in parse_javap(run('javap', '-J-Dstdout.encoding=UTF-8', '-public', '-constants', '-cp', jar, *names[i:i + 200])):
                    if 'public' in k.mods or 'protected' in k.mods:
                        parsed[k.name] = k
    parsed = {n: k for n, k in parsed.items() if not OBFUSCATED.search(n)}
    roots = set()
    for path in run('git', 'grep', '-lz', 'com.google.android.gms', '--', '*.java').split('\0'):
        if path:
            with open(path, encoding='utf-8', errors='ignore') as f:
                roots |= {re.sub(r'\s+', '', m) for m in ROOT.findall(f.read())}
    known = {dotted(n) for n in known}
    parsed = reachable(parsed, sorted(roots), known)
    gen = Generator(known, {dotted(n): k for n, k in parsed.items()})
    nested = collections.defaultdict(list)
    for name, k in parsed.items():
        if '$' in name and name.rsplit('$', 1)[0] in parsed:
            nested[name.rsplit('$', 1)[0]].append(k)
    tops = [k for name, k in parsed.items() if '$' not in name]
    if not tops:
        sys.exit('no stubs generated')
    for k in tops:
        pkg, simple = k.name.rsplit('.', 1)
        path = os.path.join(args.out, *pkg.split('.'), simple + '.java')
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'x', encoding='utf-8') as f:
            f.write(f'// generated\npackage {pkg};\n\n' + '\n'.join(gen.emit(k, nested)) + '\n')


if __name__ == '__main__':
    main()
