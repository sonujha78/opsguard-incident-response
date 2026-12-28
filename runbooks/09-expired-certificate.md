# Incident 09: Expired TLS certificate

## Symptom
`curl` failed with `SSL certificate ... certificate has expired`.

## Trigger
`scripts/incident-09.sh` starts a throwaway Nginx with an already expired self-signed certificate.

## Checks
1. `openssl x509 -in tls.crt -noout -enddate`
2. `openssl x509 -in tls.crt -noout -checkend 604800` (expires within 7 days?)

## Root cause
The certificate's end date was in the past.

## Fix
Issue a new certificate and reload Nginx. The request then returned HTTP 200.

## Prevention (not yet implemented)
Automate renewal and alert before expiry.
