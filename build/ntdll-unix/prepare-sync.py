import pathlib
import sys

source_root = pathlib.Path(sys.argv[1])
output = pathlib.Path(sys.argv[2])
relative = 'dlls/ntdll/unix/sync.c'

# iOS 15 (Madeira port): wine's futex_wait/futex_wake_one gate the os_sync_*
# calls behind `__builtin_available( macOS 14.4, * )`.  That check is always
# true on iOS, so on 15.6 (os_sync needs 17.4) the weak-imported symbol is NULL
# and the call jumps to address 0; name iOS so the __ulock_* path is taken.
text = (source_root / relative).read_text(encoding='utf-8')
original = 'if (__builtin_available( macOS 14.4, * ))'
replacement = 'if (__builtin_available( macOS 14.4, iOS 17.4, * ))'
count = text.count(original)
if count != 2:
    raise SystemExit(
        f'wine sync.c availability pattern changed: expected 2 occurrences of '
        f'{original!r}, found {count}')
text = text.replace(original, replacement)

# Guard TID alert block bounds (off-by-one <= / > allowed block_idx == ARRAY_SIZE).
tid_valid_old = '    handle_to_index( tid, &block_idx );\n    return block_idx <= ARRAY_SIZE(tid_alert_blocks);'
tid_valid_new = '    if (!tid) return FALSE;\n    handle_to_index( tid, &block_idx );\n    return block_idx < ARRAY_SIZE(tid_alert_blocks);'
if text.count(tid_valid_old) != 1:
    raise SystemExit('wine sync.c is_alert_tid_valid pattern changed')
text = text.replace(tid_valid_old, tid_valid_new, 1)

tid_entry_old = '    if (block_idx > ARRAY_SIZE(tid_alert_blocks))'
tid_entry_new = '    if (!tid || block_idx >= ARRAY_SIZE(tid_alert_blocks))'
if text.count(tid_entry_old) != 1:
    raise SystemExit('wine sync.c get_tid_alert_entry pattern changed')
text = text.replace(tid_entry_old, tid_entry_new, 1)

# Wine 11.22 sync.c already carries bnet-alert-recheck: capped waits that
# re-read the aligned wait word and return STATUS_ALERTED when it moved --
# the same lost-wake rescue the local alert-rescue slice logic provided,
# except upstream defaults it OFF (env MADEIRA_ALERT_RECHECK_MS). Madeira-15.6
# shipped the rescue ON by default (madeira.cfg "alert-rescue-ms", 1000 ms),
# so keep that default: env still wins when set, madeira.cfg next.
def replace_once(src, old, new, label):
    n = src.count(old)
    if n != 1:
        raise SystemExit(f'wine sync.c {label} pattern matched {n} times')
    return src.replace(old, new, 1)

text = replace_once(
    text,
    '        const char *e = getenv( "MADEIRA_ALERT_RECHECK_MS" );\n'
    '        int v = e ? atoi( e ) : 0;',
    '        const char *e = getenv( "MADEIRA_ALERT_RECHECK_MS" );\n'
    '        int v = e ? atoi( e ) : (int)madeira_cfg_int( "alert-rescue-ms", 1000 );'
    '   /* Madeira-15.6: rescue on by default, as before */',
    'alert-recheck default on',
)

output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(text, encoding='utf-8')
print(f'iOS os_sync, TID bounds & alert-recheck default applied in {relative} ({count} sites)')
