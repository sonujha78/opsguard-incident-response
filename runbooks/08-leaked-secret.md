# Incident 08: Secret committed to Git

## Symptom
Gitleaks reported `leaks found: 1`.

## Trigger
`scripts/incident-08.sh` commits a throwaway private key in a temporary local repository.

## Checks
1. `gitleaks git <repo> --redact` to find the commit and file.

## Root cause
A private key was committed. Deleting the file in a later commit did not remove it from history,
and the second scan still found it.

## Fix
1. Rotate or revoke the secret first. Assume it is compromised.
2. Then clean the history (for example with git filter-repo) and tell anyone who has a clone.

## Prevention
`.gitignore` blocks common key files, and CI runs Gitleaks on every push to main and every pull request.
CI detects a leak after the push, so a pre-commit hook would be a useful addition.
