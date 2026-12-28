# Incident 02: Disk almost full, and space not freed after deleting a file

## Symptom
A 100 MB filesystem reached 95% usage.

## Trigger
`scripts/incident-02.sh` fills a tmpfs inside a throwaway container. The host disk is not touched.

## Checks
1. `df -h` to find the full filesystem.
2. `du -ah <dir> | sort -rh | head` to find large files.
3. If `df` shows usage but `du` does not, look for deleted files that are still open:
   `ls -l /proc/[0-9]*/fd | grep deleted` (or `lsof +L1`).

## Root cause
The log file was deleted while a process still held it open, so its blocks were not released.

## Fix
Stop or restart the process holding the file. Usage dropped from 95% to 0%.

## Prevention
Rotate logs. The API containers now keep at most 3 files of 10 MB each (`compose.yaml`).

## Limitation
This drill does not test the `DiskSpaceLow` alert, which watches only the host `/` filesystem.
