#!/usr/bin/env python3
"""Checks that every text in the code has a translation in each language, with the same values in it.

The texts in the code are Traditional Chinese and are also the keys. Run from anywhere: check_localizations.py
"""
import glob
import os
import plistlib
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*[\u4e00-\u9fff](?:[^"\\]|\\.)*)"')
VALUE = re.compile(r'%(?:\d\$)?(?:lld|@)')
# Values that are whole numbers. All others are text.
NUMBERS = {'unused.urls.count', 'failed', 'symbols.count', 'number', 'count', 'skipped'}
# Texts the pattern above cannot read, because a value in them holds a quotation mark.
EXTRA = ['移出「%@」']
# Not for translating: words to sort and search by, the popup's own small table, and the languages' own names.
SKIPPED = ('Categorizer.swift', 'PopupView.swift', 'AppLanguage.swift')


def key(text):
    out, i = '', 0
    while i < len(text):
        if text.startswith('\\(', i):
            depth, j = 1, i + 2
            while depth and j < len(text):
                depth += text[j] == '('
                depth -= text[j] == ')'
                j += 1
            if depth:
                return None
            out += '%lld' if text[i + 2:j - 1] in NUMBERS else '%@'
            i = j
        else:
            out += text[i]
            i += 1
    return out


def keys():
    found = list(EXTRA)
    for path in sorted(glob.glob(f'{ROOT}/Sources/*/*.swift')):
        if path.endswith(SKIPPED):
            continue
        in_search_words = False
        for line in open(path, encoding='utf-8').read().split('\n'):
            if line.strip().startswith('//'):
                continue
            if 'static let chinese' in line:
                in_search_words = True
            if in_search_words:
                in_search_words = line.strip() != ']'
                continue
            for match in LITERAL.finditer(line):
                found.append(key(match.group(1)))
    return {k for k in found if k}


def table(language):
    path = f'{ROOT}/Resources/Localizations/{language}.lproj/Localizable.strings'
    data = subprocess.run(['plutil', '-convert', 'xml1', '-o', '-', path], capture_output=True, check=True).stdout
    return plistlib.loads(data)


problems = []
wanted = keys()
for language in ('en', 'zh-Hans', 'ja', 'ko', 'fr', 'de', 'es'):
    have = table(language)
    problems += [f'{language}: no translation of {k!r}' for k in sorted(wanted - have.keys())]
    problems += [f'{language}: {k!r} is not in the code any more' for k in sorted(have.keys() - wanted)]
    for k, text in have.items():
        if len(VALUE.findall(k)) > 1 and VALUE.findall(text) != VALUE.findall(k):
            problems.append(f'{language}: the values in {k!r} must keep their order, or be numbered')
        elif sorted(VALUE.findall(text)) != sorted(VALUE.findall(k)):
            problems.append(f'{language}: the values in {k!r} differ')
print('\n'.join(problems) or f'{len(wanted)} texts, all translated.')
sys.exit(1 if problems else 0)
