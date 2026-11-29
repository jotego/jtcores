#!/usr/bin/env python3
"""Check zilog_cycles.csv against forms.tsv.

Usage:
  python3 -I check_csv.py forms.tsv [zilog_cycles.csv]
  python3 -I check_csv.py --self-test forms.tsv [zilog_cycles.csv]

Stdlib only. Exit status 0 when the table is valid (or every self-test passes).
"""
import csv
import os
import sys

COLUMNS = ['mnemonic', 'operands', 'mode', 'size', 'condition', 'cycles_fixed',
           'cycles_per_iter', 'iter_var', 'pdf_page', 'source', 'mame_mnemonic',
           'mame_form', 'mame_cycles', 'note']
MODES = {'R', 'IM', 'IR', 'DA', 'X', 'BA', 'BX', 'RA', 'none'}
SIZES = {'b', 'w', 'l'}
ITER = {'-', 'n', 'max(n,1)'}
SOURCES = {'refman', 'datasheet'}
PAIR = {'taken', 'not_taken'}
EXTRA = {'div_zero', 'overflow_case3', 'overflow_case4', 'mult_zero'}
CONDS = {'-'} | PAIR | EXTRA
SPECIAL = {'NVI_ACK', 'RESET'}
# MAME applies these run-time corrections on top of the z8000tbl.hxx value
# (z8000ops.hxx MULTW: a zero multiplier gives back 70-18 = 52 cycles).
MAME_DYNAMIC = {'mult_zero': -52}

# Pinned Zilog-vs-MAME differences: (mame_mnemonic, mame_form, condition) -> (zilog, mame)
EXPECTED_DIFFS = {
    ('ldb', 'ldb %a1(%rw2),%rb3', '-'): ('12', '11'),
    ('ldl', 'ldl %a1,%rl3', '-'): ('14', '15'),
    ('ldl', 'ldl %a1(%rw2),%rl3', '-'): ('15', '14'),
    ('ldm', 'ldm @%rw2,%rw5,#%n', '-'): ('11+3*n', '11'),
    ('ldm', 'ldm %rw5,@%rw2,#%n', '-'): ('11+3*n', '11'),
    ('ldm', 'ldm %rw5,%a2,#%n', '-'): ('14+3*n', '14'),
    ('ldm', 'ldm %a2,%rw5,#%n', '-'): ('14+3*n', '14'),
    ('sll', 's%*l %rw2,%$3', '-'): ('13+3*max(n,1)', '13'),
    ('slll', 's%*ll %rl2,%$3', '-'): ('13+3*max(n,1)', '13'),
    ('sra', 's%*a %rw2,%$3', '-'): ('13+3*max(n,1)', '13'),
    ('sral', 's%*al %rl2,%$3', '-'): ('13+3*max(n,1)', '13'),
    ('srl', 's%*l %rw2,%$3', '-'): ('13+3*max(n,1)', '13'),
    ('srlb', 's%*lb %rb2,%$3', '-'): ('13+3*max(n,1)', '13'),
    ('srll', 's%*ll %rl2,%$3', '-'): ('13+3*max(n,1)', '13'),
    ('jp', 'jp %c3,@%rl2', 'not_taken'): ('7', '10'),
    ('ret', 'ret %c3', 'not_taken'): ('7', '10'),
    ('div', 'div %rl3,%rw2', 'div_zero'): ('13', '107'),
    ('div', 'div %rl3,%#w1', 'div_zero'): ('13', '107'),
    ('div', 'div %rl3,%rw2', 'overflow_case3'): ('25', '107'),
    ('div', 'div %rl3,%#w1', 'overflow_case3'): ('25', '107'),
}


def load_forms(path):
    with open(path) as f:
        lines = f.read().splitlines()
    hdr = lines[0].split('\t')
    im, ifo, ic = hdr.index('mnemonic'), hdr.index('form'), hdr.index('mame_cycles')
    forms = {}
    for ln in lines[1:]:
        if ln.strip():
            c = ln.split('\t')
            forms[(c[im], c[ifo])] = c[ic]
    return forms


def load_rows(path):
    with open(path, newline='') as f:
        return list(csv.reader(f))


def zilog_expr(d):
    if d['iter_var'] == '-':
        return d['cycles_fixed']
    return '%s+%s*%s' % (d['cycles_fixed'], d['cycles_per_iter'], d['iter_var'])


def validate(rows, forms):
    """Return (errors, diffs). diffs maps (mnem, form, cond) -> (zilog, mame)."""
    errors = []
    if not rows or rows[0] != COLUMNS:
        return ['bad header: %r' % (rows[0] if rows else None)], {}
    keys = set()
    conds = {}
    diffs = {}
    prev = None
    for n, r in enumerate(rows[1:], start=2):
        if len(r) != len(COLUMNS):
            errors.append('line %d: %d fields' % (n, len(r)))
            continue
        d = dict(zip(COLUMNS, r))
        special = d['mnemonic'] in SPECIAL
        for col, ok in (('mode', MODES), ('size', SIZES), ('condition', CONDS),
                        ('iter_var', ITER), ('source', SOURCES)):
            if d[col] not in ok:
                errors.append('line %d: bad %s %r' % (n, col, d[col]))
        for k in ('cycles_fixed', 'cycles_per_iter', 'pdf_page'):
            if not d[k].isdigit():
                errors.append('line %d: %s not a number: %r' % (n, k, d[k]))
        if d['cycles_fixed'].isdigit() and int(d['cycles_fixed']) < 3:
            errors.append('line %d: cycles_fixed < 3' % n)
        if d['pdf_page'].isdigit() and not 1 <= int(d['pdf_page']) <= 299:
            errors.append('line %d: pdf_page out of range' % n)
        if (d['cycles_per_iter'] != '0') != (d['iter_var'] != '-'):
            errors.append('line %d: cycles_per_iter and iter_var disagree' % n)
        cur = (special, d['mnemonic'])
        if prev is not None and cur < prev:
            errors.append('line %d: not sorted by mnemonic' % n)
        prev = cur
        if special:
            if (d['mame_mnemonic'], d['mame_form'], d['mame_cycles']) != ('-', '-', '-'):
                errors.append('line %d: special row must have "-" MAME fields' % n)
            continue
        fk = (d['mame_mnemonic'], d['mame_form'])
        if fk not in forms:
            errors.append('line %d: form %s %s not in forms.tsv' % ((n,) + fk))
            continue
        if d['mame_cycles'] != forms[fk]:
            errors.append('line %d: mame_cycles %s != forms.tsv %s' % (n, d['mame_cycles'], forms[fk]))
        key = fk + (d['condition'],)
        if key in keys:
            errors.append('line %d: duplicate form/condition %s %s %s' % ((n,) + key))
        keys.add(key)
        conds.setdefault(fk, []).append(d['condition'])
        if d['mame_cycles'].isdigit():
            mame = str(int(d['mame_cycles']) + MAME_DYNAMIC.get(d['condition'], 0))
            z = zilog_expr(d)
            if z != mame:
                diffs[key] = (z, mame)
    for fk in forms:
        if fk not in conds:
            errors.append('form not covered: %s  %s' % fk)
    for fk, cs in conds.items():
        s = set(cs)
        has_base = '-' in s
        has_pair = bool(s & PAIR)
        if has_base and has_pair:
            errors.append('%s %s: "-" mixed with taken/not_taken' % fk)
        elif has_pair and not PAIR <= s:
            errors.append('%s %s: incomplete taken/not_taken pair' % fk)
        elif not has_base and not has_pair:
            errors.append('%s %s: no base timing ("-" or taken/not_taken)' % fk)
        if has_pair and s & EXTRA:
            errors.append('%s %s: special-case rows need a "-" base row' % fk)
    for k in sorted(set(diffs) | set(EXPECTED_DIFFS)):
        if diffs.get(k) != EXPECTED_DIFFS.get(k):
            errors.append('MAME difference changed for %s %s [%s]: got %s, expected %s' % (
                k + (diffs.get(k), EXPECTED_DIFFS.get(k))))
    return errors, diffs


def report(rows, forms):
    errors, diffs = validate(rows, forms)
    covered = {(r[10], r[11]) for r in rows[1:] if len(r) == len(COLUMNS)}
    print('rows: %d' % (len(rows) - 1))
    print('forms in forms.tsv: %d, covered: %d' % (len(forms), len(set(forms) & covered)))
    print('Zilog vs MAME differences (%d, pinned %d):' % (len(diffs), len(EXPECTED_DIFFS)))
    for k in sorted(diffs):
        print('  %-6s %-22s %-15s zilog %-15s mame %s' % (k + diffs[k]))
    if errors:
        print('ERRORS (%d):' % len(errors))
        print('\n'.join('  ' + e for e in errors))
        return 1
    print('OK')
    return 0


def self_test(rows, forms):
    def idx(pred):
        for i, r in enumerate(rows):
            if i and pred(dict(zip(COLUMNS, r))):
                return i
        raise SystemExit('self-test: row not found')

    def drop(pred):
        out = [list(r) for r in rows]
        del out[idx(pred)]
        return out

    def edit(pred, col, val):
        out = [list(r) for r in rows]
        out[idx(pred)][COLUMNS.index(col)] = val
        return out

    def add_copy(pred, col, val):
        out = [list(r) for r in rows]
        i = idx(pred)
        new = list(out[i])
        new[COLUMNS.index(col)] = val
        out.insert(i, new)
        return out

    cases = [
        ('base DIV row removed',
         drop(lambda d: d['mame_form'] == 'div %rl3,%rw2' and d['condition'] == '-')),
        ('JP cc,@Rd not_taken removed',
         drop(lambda d: d['mame_form'] == 'jp %c3,@%rl2' and d['condition'] == 'not_taken')),
        ('JR with both "-" and taken',
         add_copy(lambda d: d['mame_form'] == 'jr %c1,%d1' and d['condition'] == 'taken',
                  'condition', '-')),
        ('LD Rd,Rs changed to 30',
         edit(lambda d: d['mame_form'] == 'ld %rw3,%rw2', 'cycles_fixed', '30')),
        ('form absent from forms.tsv',
         edit(lambda d: d['mame_form'] == 'ld %rw3,%rw2', 'mame_form', 'ld %rw3,%rw9')),
    ]
    fails = 0
    base_err, _ = validate(rows, forms)
    print('%-34s %s' % ('unmodified table', 'PASS' if not base_err else 'FAIL'))
    fails += bool(base_err)
    for name, mutated in cases:
        err, _ = validate(mutated, forms)
        ok = bool(err)
        fails += not ok
        print('%-34s %s%s' % (name, 'PASS (rejected: ' if ok else 'FAIL (accepted',
                              (err[0] + ')') if ok else ')'))
    print('self-tests: %d failed' % fails)
    return 1 if fails else 0


def main():
    args = sys.argv[1:]
    st = '--self-test' in args
    args = [a for a in args if a != '--self-test']
    if not args:
        sys.exit(__doc__)
    csv_path = args[1] if len(args) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), 'zilog_cycles.csv')
    rows, forms = load_rows(csv_path), load_forms(args[0])
    sys.exit(self_test(rows, forms) if st else report(rows, forms))


if __name__ == '__main__':
    main()
