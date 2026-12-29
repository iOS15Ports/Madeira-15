#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Build-time copy of wine/dlls/ntdll/unix/registry.c with NtLoadKeyEx
# argument validation, in the same pattern as prepare-sync.py /
# prepare-file-write.py: the wine submodule is never modified, only
# $OBJ_DIR/registry.c is written.
#
# Why: NtLoadKeyEx dereferences file->ObjectName (via
# get_nt_and_unix_names) without checking it. A caller that passes a
# zeroed OBJECT_ATTRIBUTES -- which is exactly what a syscall-numbering
# mismatch produces when NtInitializeNlsFiles(ptr, lcid, size) is
# misdispatched into NtLoadKeyEx -- faults at address 0 inside
# get_nt_and_unix_names and takes the whole process down during
# locale_init. NtLoadKeyEx requires a file ObjectName on Windows too
# (there is no hive file to load without one), so rejecting a missing
# one with STATUS_INVALID_PARAMETER is the API-correct behaviour, not a
# mask: the numbering mismatch itself is fixed by rebuilding
# wow64.dll/wow64win.dll from the pinned wine tree
# (build/wine-wow64/build.sh). This only keeps a future mismatch from
# being a NULL dereference.
#
# Anchors are required exactly once. Any drift is a hard error.

import pathlib
import sys

source_root = pathlib.Path(sys.argv[1])
output = pathlib.Path(sys.argv[2])
relative = 'dlls/ntdll/unix/registry.c'

text = (source_root / relative).read_text(encoding='utf-8')

anchor = (
    '    TRACE( "(%p,%p,0x%x,%p,%p,0x%x,%p,%p)\\n",\n'
    '           attr, file, flags, trustkey, event, access, roothandle, iostatus );\n'
)
replacement = anchor + (
    '\n'
    '#ifdef WINE_IOS\n'
    '    /* Madeira: NtLoadKeyEx needs a hive file name; without one there\n'
    '     * is nothing to load and get_nt_and_unix_names would dereference\n'
    '     * a NULL ObjectName. Reject it instead of faulting. */\n'
    '    if (!attr || !file || !file->ObjectName || !file->ObjectName->Buffer)\n'
    '        return STATUS_INVALID_PARAMETER;\n'
    '#endif\n'
)
if text.count(anchor) != 1:
    raise SystemExit('prepare-registry.py: NtLoadKeyEx TRACE anchor not found exactly once')
text = text.replace(anchor, replacement)

output.write_text(text, encoding='utf-8')
print('Prepared registry.c with NtLoadKeyEx ObjectName validation')
