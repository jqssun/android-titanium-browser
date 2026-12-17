#!/usr/bin/env python3
import os
import re

ARCHIVE = re.compile(r'.*\.(a|aar|class|dex|gz|tgz|zip|jar|wasm|gradle|gradle\.kts|so(\..+)?)')
BINARY = re.compile(rb'[^\x07-\x0a\x0c\x0d\x1b\x20-\x7e\x80-\xff]')
LOCKS = {
    'Cargo.toml': ['Cargo.lock'],
    'pubspec.yaml': ['pubspec.lock'],
    'package.json': ['package-lock.json', 'yarn.lock', 'pnpm-lock.yaml', 'bun.lock'],
}
KEEP = re.compile('|'.join(open(os.path.join(os.path.dirname(__file__), 'keep.txt')).read().split()))


def files(top):
    for entry in os.scandir(top):
        if entry.name == '.git':
            continue
        if entry.is_dir(follow_symlinks=False):
            yield from files(entry.path)
        elif entry.is_file(follow_symlinks=False):
            yield entry


def read(path, size=-1):
    with open(path, 'rb') as file:
        return file.read(size)


def locked(path, locks):
    while path != '.':
        path = os.path.dirname(path)
        if any(os.path.isfile(os.path.join(path, lock)) for lock in locks):
            return True
    return False


def flagged(path, name):
    return (
        ARCHIVE.fullmatch(name)
        or name.endswith('.java') and b'DexClassLoader' in read(path)
        or ('.' not in name[1:] or name.endswith(('.bin', '.out', '.exe'))) and BINARY.search(read(path, 1024))
        or name in LOCKS and not locked(path, LOCKS[name])
    )


for entry in files('./chromium'):
    if 'src/test' in entry.path or '/test/' in entry.path or KEEP.fullmatch(entry.path):
        continue
    if flagged(entry.path, entry.name):
        os.remove(entry.path)
