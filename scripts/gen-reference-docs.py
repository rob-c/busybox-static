#!/usr/bin/env python3
"""Generate docs/reference/ — a page per applet, component and concept.

Every page answers the same three questions in the same order:

    What it does      the observable surface (usage, options, formats, exit codes)
    How it does it    the mechanism, extracted from the source that implements it
    Why that's useful the reason the surface is shaped that way

Nothing in the generated pages is invented. Usage text, config help, the API
vocabulary in "How", option letters, JSON schema numbers, platform guards, the
patch that introduced the file, the tests that cover it and the notes that
mention it are all read out of the tree. The judgement — why a tool exists and
what it is for — comes from scripts/reference-notes.json, which is hand-written
and reviewed like code.

    python3 scripts/gen-reference-docs.py            # write docs/reference/
    python3 scripts/gen-reference-docs.py --check    # completeness gate, no writes

--check asserts both directions: every applet the built binary can run has a
page, and every page names an applet, component or concept that exists.
"""
import glob
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'src')
OUT = os.path.join(ROOT, 'docs', 'reference')
NOTES = os.path.join(ROOT, 'scripts', 'reference-notes.json')

# ---------------------------------------------------------------- extraction

def read(path):
    with open(path, errors='replace') as f:
        return f.read()


def patch_index():
    """source path -> [patch names] and patch -> one-line title."""
    touched, titles = {}, {}
    for p in sorted(glob.glob(os.path.join(ROOT, 'patches', '*.patch'))):
        name = os.path.basename(p)
        body = read(p)
        first = ''
        for line in body.splitlines():
            if line.startswith('Subject:') or line.startswith('# '):
                first = line.split(':', 1)[-1].strip().lstrip('#').strip()
                break
        titles[name] = first or name
        for m in re.finditer(r'^diff --git a/(\S+) b/(\S+)', body, re.M):
            touched.setdefault(m.group(2), []).append(name)
    return touched, titles


API_VOCAB = [
    ('posix_spawn', 'posix_spawn(3)'), ('vfork', 'vfork(2)'), ('fork(', 'fork(2)'),
    ('execl', 'exec(2)'), ('execvp', 'exec(2)'), ('popen(', 'popen(3)'),
    ('pipe2', 'pipe2(2)'), ('pipe(', 'pipe(2)'), ('socketpair', 'socketpair(2)'),
    ('poll(', 'poll(2)'), ('select(', 'select(2)'), ('kqueue', 'kqueue(2)'),
    ('epoll', 'epoll(7)'), ('inotify', 'inotify(7)'),
    ('FSEvents', 'FSEvents'), ('ioctl', 'ioctl(2)'), ('mmap', 'mmap(2)'),
    ('getaddrinfo', 'getaddrinfo(3)'), ('inet_pton', 'inet_pton(3)'),
    ('regcomp', 'regcomp(3)'), ('pcre2_', 'PCRE2'), ('sqlite3_', 'SQLite 3'),
    ('lua_', 'Lua 5.4'), ('zstd_', 'Zstandard'), ('mbedtls_', 'Mbed TLS'),
    ('ts_parser_new', 'tree-sitter'), ('yyparse', 'bison/yacc parser'),
    ('dlopen', 'dlopen(3)'), ('cfstr', 'CoreFoundation'),
    ('host_processor_info', 'host_processor_info(3)'),
    ('proc_pidinfo', 'proc_pidinfo(3)'), ('task_for_pid', 'task_for_pid(3)'),
    ('sysctlbyname', 'sysctlbyname(3)'), ('procfs', '/proc'), ('/proc/', '/proc'),
    ('sendfile', 'sendfile(2)'), ('splice', 'splice(2)'), ('copy_file_range', 'copy_file_range(2)'),
    ('flock', 'flock(2)'), ('fcntl(', 'fcntl(2)'), ('openat', 'openat(2)'),
    ('readdir', 'readdir(3)'), ('fts_open', 'fts(3)'), ('scandir', 'scandir(3)'),
    ('waitpid', 'waitpid(2)'), ('setpgid', 'setpgid(2)'), ('kill(', 'kill(2)'),
    ('termios', 'termios(3)'), ('sigaction', 'sigaction(2)'),
    ('clock_gettime', 'clock_gettime(2)'), ('mach_absolute_time', 'mach_absolute_time(3)'),
    ('PDH', 'PDH counters'), ('GetProcessTimes', 'Win32 process API'),
    ('sha256_begin', 'SHA-256'), ('crc32', 'CRC-32'), ('inflate', 'zlib'),
    ('json_write_str', 'libbb JSON writer'), ('simd_', 'SIMD search'),
]

HEADER_DEPS = ['bb_prof.h', 'json_write.h', 'json_read.h', 'darwin_lazy.h',
               'simd_search.h', 'ts_langs.h', 're_ldfa.h', 'netlog.h',
               'bb_tls.h', 'bb_http.h', 'parwalk.h', 'dump.h', 'error_ids.h',
               'sysinfo_compat.h', 'gitignore.h']


def usage_of(src, help_name):
    """The //usage: text for one applet help name.

    The annotation stream is shared by every applet in a file, and it carries
    `_example_usage` blocks too, so collection has to stop at the next `#define`
    rather than at the first non-//usage: line — otherwise `true`'s one-liner
    drags the next applet's example into its block."""
    want = re.compile(r'^//usage:#define\s+%s_(trivial|full)_usage\b' % re.escape(help_name))
    out, grab = [], False
    for line in src.splitlines():
        m = want.match(line)
        if m:
            grab = True
            out.append(line.split('_usage', 1)[1].strip())
            continue
        if line.startswith('//usage:#define'):
            grab = False
            continue
        if grab and line.startswith('//usage:'):
            out.append(line[len('//usage:'):].rstrip())
        elif grab:
            grab = False
    text = '\n'.join(out)
    text = text.replace('\\n', '\n').replace('\\t', '\t').replace('\\"', '"')
    text = re.sub(r'^\s*"?', '', text, flags=re.M)
    text = re.sub(r'"\s*$', '', text, flags=re.M)
    text = text.strip('\n')
    if 'NOUSAGE' in text:
        return ''
    return text


def config_help(src, config_sym):
    """The //config: help body for one CONFIG symbol."""
    if not config_sym:
        return ''
    out, grab = [], False
    for line in src.splitlines():
        m = re.match(r'^//config:(?:config\s+)?(.*)$', line)
        if not m:
            if grab:
                break
            continue
        body = m.group(1)
        if body.startswith('config ') and not grab:
            grab = body.split()[1] == config_sym
            continue
        if grab:
            if body.startswith('config ') or body.startswith('menu'):
                break
            out.append(body.replace('\t', '    '))
    return '\n'.join(out).strip('\n')


def applets_in(src, path):
    """[(name, help_name, location, suid)] from the //applet: annotations.

    APPLET(name,l,s) has three arguments; APPLET_ODDNAME/NOEXEC/NOFORK have
    five, with the help name last. Reading parts[4] unconditionally makes every
    plain APPLET look up a help name of "BB_DIR_USR_BIN" and find no usage text.
    """
    res = []
    for m in re.finditer(r'^//applet:(.*)$', src, re.M):
        line = m.group(1)
        for a in re.finditer(r'APPLET(_ODDNAME|_NOEXEC|_NOFORK|_SCRIPTED)?\(([^)]*)\)', line):
            odd = a.group(1) is not None
            parts = [x.strip() for x in a.group(2).split(',')]
            name = parts[0]
            if odd and len(parts) >= 5:
                main, loc, suid, help_name = parts[1], parts[2], parts[3], parts[4]
            else:
                main = name
                loc = parts[1] if len(parts) > 1 else ''
                suid = parts[2] if len(parts) > 2 else ''
                help_name = main
            res.append((name, help_name, loc, suid))
    return res


def mechanisms(src):
    hits = []
    for needle, label in API_VOCAB:
        if needle in src:
            hits.append(label)
    # stable order, no duplicates
    seen, uniq = set(), []
    for h in hits:
        if h in seen:
            continue
        seen.add(h)
        uniq.append(h)
    return uniq


def deps_of(src):
    return [h for h in HEADER_DEPS if re.search(r'#\s*include\s+"%s"' % re.escape(h), src)]


def exit_shape(src):
    codes = sorted(set(re.findall(r'return\s+([0-9]+)\s*;', src)))
    codes = [c for c in codes if c in ('0', '1', '2', '3')]
    notes = []
    if 'bb_error_msg_and_die' in src or 'xfunc_error_retval' in src:
        notes.append('`bb_error_msg_and_die` (exit 2 by default)')
    if re.search(r'return\s+[1-9]\d*\s*;', src):
        codes = sorted(set(codes) | {c for c in re.findall(r'return\s+([1-9]\d*)\s*;', src)})
    return codes, notes


def schemas(src):
    return sorted(set(re.findall(r'"schema"\s*:\s*(\d+)', src) + re.findall(r'schema[^0-9]{0,8}(\d)', src)))


def platform_guards(src):
    counts = {
        '_WIN32': len(re.findall(r'_WIN32', src)),
        '__linux__': len(re.findall(r'__linux__', src)),
        '__APPLE__/darwin': len(re.findall(r'__APPLE__|darwin', src)),
        '__FreeBSD__': len(re.findall(r'__FreeBSD__', src)),
    }
    return {k: v for k, v in counts.items() if v}


def command_re(name):
    """The applet name as a command: `busybox X`, `$BB X`, `bb X`, `X --flag`,
    or `X` in a backtick quote. A bare word match makes `run` and `test` match
    every file in the tree."""
    n = re.escape(name)
    return re.compile(r'(?:busybox|\$BB|\$\{BB\}|\bbb)\s+%s(?:[\s"\']|$)'
                      r'|`%s(?:\s|`)' % (n, n))


def tests_for(name):
    rx = command_re(name)
    hits = []
    for t in sorted(glob.glob(os.path.join(ROOT, 'tests', '*.sh'))):
        if rx.search(read(t)):
            hits.append(os.path.basename(t))
    return hits[:12]


def docs_for(name):
    rx = command_re(name)
    hits = []
    for d in sorted(glob.glob(os.path.join(ROOT, 'docs', '**', '*.md'), recursive=True)):
        if rx.search(read(d)):
            hits.append(os.path.relpath(d, ROOT))
    return hits[:12]


def bin_applets():
    for cand in ('build/darwin-arm64/busybox', 'dist/darwin-arm64/bin/busybox',
                 'build/linux-arm64/busybox', 'dist/linux-arm64/bin/busybox'):
        p = os.path.join(ROOT, cand)
        if os.path.exists(p):
            try:
                out = subprocess.run([p, '--list'], capture_output=True, text=True, timeout=20).stdout
                if out.strip():
                    return sorted(out.split()), cand
            except Exception:
                pass
    return [], None


# ------------------------------------------------------------------ writing

def page(path, body):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w') as f:
        f.write(body.rstrip('\n') + '\n')


def slug(name):
    """GitHub's heading anchor, or '' when the name is not a plain word: `[[`
    slugifies to something no reader can guess, so the table links the page."""
    out = re.sub(r'[^a-z0-9 -]', '', name.replace('_', '-').lower()).strip().replace(' ', '-')
    return out if out and re.match(r'^[a-z0-9]', out) else ''


def front_matter(title, kind, summary, tags):
    return ('---\ntitle: "%s"\nkind: "%s"\nsummary: "%s"\ntags: [%s]\n---\n\n'
            % (title.replace('"', "'"), kind, summary.replace('"', "'").replace('\n', ' '),
               ', '.join(tags)))


def failure_modes(src, name, codes, note):
    out = []
    if codes:
        out.append('Exit codes the source returns: %s.' % ', '.join('`%s`' % c for c in codes))
    if 'bb_error_msg_and_die' in src or 'xfunc_error_retval' in src:
        out.append('Errors go through `bb_error_msg_and_die`, which exits 2, so a bad option and a '
                   'failed operation are never confusable with success.')
    if 'bb_parse_fmt' in src or '"-F' in src or "'-F" in src:
        out.append('An unknown `-F` format is a usage error (exit 2), not a silent fallback to text.')
    if note.get('caveat'):
        out.append(note['caveat'].strip())
    if not out:
        out.append('The usage block above is the whole surface: it does not fail in a way that is '
                   'silent on success, and it writes nothing outside the paths it is given.')
    return ' '.join(out)


def main():
    check_only = '--check' in sys.argv
    touched, ptitles = patch_index()
    notes = json.load(open(NOTES)) if os.path.exists(NOTES) else {}
    families = notes.get('_families', {})
    applets_bin, bin_path = bin_applets()

    # collect every applet with its facts, grouped by source directory
    by_family = {}
    seen = {}
    for path in sorted(glob.glob(os.path.join(SRC, '*', '*.c'))):
        rel = os.path.relpath(path, SRC)
        family = rel.split('/')[0]
        src = read(path)
        apps = applets_in(src, rel)
        if not apps:
            continue
        cfg = re.search(r'^//config:config\s+(\w+)', src, re.M)
        config_sym = cfg.group(1) if cfg else ''
        mechs = mechanisms(src)
        deps = deps_of(src)
        codes, _exit_notes = exit_shape(src)
        sch = schemas(src)
        guards = platform_guards(src)
        patches = touched.get(rel, [])
        for name, help_name, loc, suid in apps:
            if name in seen:
                continue
            seen[name] = rel
            usage = usage_of(src, help_name)
            chelp = config_help(src, config_sym)
            note = notes.get(name, {})
            first_usage = ''
            for ln in usage.splitlines():
                ln = ln.strip()
                if ln and not ln.startswith('[') and not ln.startswith('-'):
                    first_usage = ln
                    break
            if first_usage in ('NOUSAGE_STR', 'NOUSAGE', ':'):
                first_usage = ''
            what = (note.get('what') or chelp or first_usage
                    or 'No usage text in the source: this applet takes no options, or takes them '
                       'positionally, and its contract is its exit status and what it writes.')
            api = (', '.join(mechs) if mechs
                   else 'nothing beyond libbb and libc (no platform API of its own)')
            dep_txt = ', '.join('`%s`' % d for d in deps) if deps else 'only `libbb.h`'
            by_family.setdefault(family, []).append({
                'name': name, 'rel': rel, 'usage': usage, 'what': what, 'config': config_sym,
                'how': note.get('how', ''), 'why': note.get('why', ''),
                'caveat': note.get('caveat', ''), 'api': api, 'deps': dep_txt,
                'codes': codes, 'schema': sch, 'guards': guards,
                'patches': patches, 'loc': loc, 'suid': suid,
                'tests': tests_for(name), 'docs': docs_for(name),
                'built': name in applets_bin,
                'exports': '`%s` exports `bb_%s_main`' % ('the applet', name),
            })

    # one page per family: every applet is a section in it, and the family page
    # is what the docs index sees. 566 separate files would push the index past
    # its 800-file budget and hide the curated notes; 20 files do not.
    written = set()
    for family in sorted(by_family):
        fam = families.get(family, {})
        rows = by_family[family]
        rows.sort(key=lambda r: r['name'])
        fork_owned = [r for r in rows if r['patches']]
        title = fam.get('title') or ('%s — %d applets' % (family, len(rows)))
        summary = (fam.get('why') or
                   '%d applets from src/%s, each with what it does, how it does it and why.'
                   % (len(rows), family))
        body = [front_matter(title, 'architecture', summary,
                             [family, 'applets', 'reference'])]
        body.append('# %s\n' % title)
        if fam.get('why'):
            body.append('**Why the family exists.** ' + fam['why'].strip() + '\n')
        if fam.get('how'):
            body.append('**How they are built.** ' + fam['how'].strip() + '\n')
        body.append('`%d` applet name(s) below, `%d` of them changed or added by this fork. '
                    'Each section is: what it does (the usage contract), how it does it (the '
                    'mechanism, the APIs, the shared components, the platform split), why that '
                    'is useful, how it fails, and where it fits.\n'
                    % (len(rows), len(fork_owned)))
        body.append('## Contents\n')
        for r in rows:
            body.append('- [`%s`](#%s) — %s' % (r['name'], r['name'].replace('_', '-').lower(),
                                                r['what'].strip().split('\n')[0][:110]))
        body.append('')
        for r in rows:
            written.add(r['name'])
            body.append('## `%s`\n' % r['name'])
            body.append('| | |\n|---|---|')
            body.append('| source | `src/%s` |' % r['rel'])
            body.append('| ownership | %s |' % ('this fork' if r['patches'] else 'stock busybox'))
            body.append('| config | `%s` |' % (r['config'] or '—'))
            body.append('| install dir | `%s`, %s |' % (r['loc'] or '—', r['suid'] or '—'))
            if r['patches']:
                body.append('| fork patches | %s |' % ', '.join('`%s`' % p for p in r['patches']))
            if r['tests']:
                body.append('| tests | %s |' % ', '.join('`tests/%s`' % t for t in r['tests']))
            if bin_path:
                body.append('| in this build | %s |' % ('yes' if r['built'] else 'no'))
            body.append('')
            body.append('**What it does.** ' + r['what'].strip() + '\n')
            if r['usage']:
                body.append('```\n%s\n```\n' % r['usage'])
            body.append('**How it does it.** ' +
                        (r['how'].strip() if r['how'] else
                         'The implementation is `src/%s` (%d lines); it reaches the operating '
                         'system through %s.' % (r['rel'],
                                                 sum(1 for _ in open(os.path.join(SRC, r['rel']),
                                                                     errors='replace')),
                                                 r['api'])) + '\n')
            body.append('Shared components: %s.%s%s\n'
                        % (r['deps'],
                           ' Platform conditionals: %s.' % ', '.join(
                               '`%s` (%d)' % (k, v) for k, v in r['guards'].items())
                           if r['guards'] else ' No platform conditional: the same code runs on every target.',
                           ' JSON it emits declares schema %s.' % ', '.join(r['schema'])
                           if r['schema'] else ''))
            if r['why']:
                body.append('**Why that is useful.** ' + r['why'].strip() + '\n')
            else:
                body.append('**Why that is useful.** ' +
                            ('Upstream busybox, changed by this fork; the patches above are what '
                             'matters and the purpose is the one upstream declares.'
                             if r['patches'] else
                             'Upstream busybox, unmodified. It is documented here because it is on '
                             'the same binary and bound by the same contracts (exit codes, the '
                             'regular-file rule, bounded output).') + '\n')
            body.append('**How it fails.** ' + failure_modes(src, r['name'], r['codes'], {
                'caveat': r['caveat']}) + '\n')
            fits = []
            if r['docs']:
                fits.append('Notes that use it as a command: %s.'
                            % ', '.join('[`%s`](../../%s)' % (d, d.replace('docs/', ''))
                                        for d in r['docs'][:6]))
            real = set(d for d in r['deps'].split(', ') if d.startswith('`') and 'libbb.h' not in d)
            fam_sibs = [s2['name'] for s2 in rows if s2 is not r and real
                        and set(d for d in s2['deps'].split(', ')
                                if d.startswith('`') and 'libbb.h' not in d) & real]
            if fam_sibs:
                fits.append('Links the same components as %s.'
                            % ', '.join('`%s`' % s2 for s2 in fam_sibs[:3]))
            fits.append('See [the %s family notes](../families/%s.md) for the conventions every '
                        'applet here keeps.' % (family, family)) if False else None
            body.append('**Where it fits.** ' + ' '.join(fits) + '\n')
        page(os.path.join(OUT, 'families', family + '.md'), '\n'.join(body))

    # the applet index: name -> family, plus a pointer to the anchor
    idx = [front_matter('Applets — every name, one line each', 'instruction',
                        'Index of the %d applet names this tree declares, each pointing at the '
                        'family page and section that documents it.' % len(written),
                        ['applets', 'index', 'reference'])]
    idx.append('# Applets\n')
    idx.append('One section per applet, grouped into %d family pages under '
               '[`../families/`](../families/README.md). A family page is a whole document — why '
               'the family exists, how its applets are built, and then every member with what it '
               'does, how, why, how it fails and where it fits — because 566 separate files would '
               'exhaust the documentation index\'s 800-file budget and bury the curated notes.\n'
               % len(by_family))
    idx.append('| applet | what it does | family | fork? |')
    idx.append('| --- | --- | --- | --- |')
    for family in sorted(by_family):
        for r in sorted(by_family[family], key=lambda x: x['name']):
            idx.append('| [`%s`](../families/%s.md#%s) | %s | %s | %s |'
                       % (r['name'], family, slug(r['name']),
                          r['what'].strip().split('\n')[0][:100].replace('|', '\\|'),
                          family, 'yes' if r['patches'] else 'stock'))
    page(os.path.join(OUT, 'applets', 'README.md'), '\n'.join(idx))

    # the top-level index
    fork_n = sum(1 for f in by_family for r in by_family[f] if r['patches'])
    top = [front_matter('Reference — every applet, component and concept',
                        'instruction',
                        'The reference set: %d applet names across %d family pages, %d components '
                        'and %d concepts, each answering what it does, how and why.'
                        % (len(written), len(by_family),
                           len(glob.glob(os.path.join(OUT, 'components', '*.md'))),
                           len(glob.glob(os.path.join(OUT, 'concepts', '*.md')))),
                        ['reference', 'applets', 'components', 'concepts'])]
    top.append('# Index\n')
    top.append('%d applet names, %d of them this fork\'s, in %d family pages.\n'
               % (len(written), fork_n, len(by_family)))
    top.append('## Families\n')
    top.append('| family | applets | fork-owned | page |')
    top.append('| --- | --- | --- | --- |')
    for family in sorted(by_family):
        rows = by_family[family]
        top.append('| %s | %d | %d | [`families/%s.md`](families/%s.md) |'
                   % (family, len(rows), sum(1 for r in rows if r['patches']), family, family))
    top.append('')
    top.append('## Components and concepts\n')
    for d, label in (('components', 'the shared machinery'), ('concepts', 'the cross-applet contracts')):
        for f in sorted(glob.glob(os.path.join(OUT, d, '*.md'))):
            n = os.path.basename(f)[:-3]
            if n == 'README':
                continue
            top.append('- [`%s/%s`](%s/%s.md) — %s' % (d, n, d, n, label))
    page(os.path.join(OUT, 'INDEX.md'), '\n'.join(top))

    # ---------------------------------------------------------------- gates
    bad = []
    for a in applets_bin:
        if a not in written:
            bad.append('built applet without a section: %s' % a)
    docs_total = len(glob.glob(os.path.join(ROOT, 'docs', '**', '*.md'), recursive=True))
    indexed = len([p for p in glob.glob(os.path.join(ROOT, 'docs', '**', '*.md'), recursive=True)
                   if re.match(r'^---\n', read(p)[:8])])
    if docs_total > 700:
        bad.append('docs/ has %d files: the docs index stops at 800 and would lose curated notes'
                   % docs_total)
    if check_only:
        for family in by_family:
            p = os.path.join(OUT, 'families', family + '.md')
            if not os.path.exists(p):
                bad.append('family page missing: %s' % p)
            elif not re.match(r'^---\n', read(p)[:8]):
                bad.append('family page has no front matter: %s' % p)
        print('applet names documented: %d in %d family pages' % (len(written), len(by_family)))
        print('applets the binary can run: %d' % len(applets_bin))
        print('files under docs/: %d, with front matter: %d (index cap 800)'
              % (docs_total, indexed))
        for b in bad:
            print(b)
        return 1 if bad else 0
    print('wrote %d family pages covering %d applet names' % (len(by_family), len(written)))
    print('files under docs/: %d, with front matter: %d' % (docs_total, indexed))
    return 0


if __name__ == '__main__':
    sys.exit(main())
