# Vault Unsealer for Docker

> **Prefer [Vault auto-unseal](https://developer.hashicorp.com/vault/docs/configuration/seal) with a KMS, HSM, or separate Vault Transit instance.** If using Shamir, keep shares with separate custodians and do not store a full quorum in one place. Any job that can submit a full quorum is itself a compromise point, even if the shares are mounted from separate Secrets. Prefer an operator-led unseal when that distinction matters.

This image submits Shamir shares to an existing, initialized Vault. The unseal endpoint does not need a Vault token. Do not give the unsealer a root token or Vault storage credentials.

## Configuration

- `VAULT_ADDR`: the Vault HTTPS endpoint, including the port (for example, `https://vault.default.svc:8200`). In an HA deployment, target the specific sealed node rather than a service that can distribute requests across nodes.
- `VAULT_CACERT`: path to the trusted CA PEM bundle. The Vault listener must present a certificate whose SAN matches the hostname in `VAULT_ADDR`; leave TLS verification enabled.
- `UNSEAL_KEY_DIR`: directory containing read-only mounted files named `unseal_key_*`, each with one share. When this directory is configured, environment shares are ignored. For legacy deployments only, `VAULT_UNSEAL_KEY_1` through `VAULT_UNSEAL_KEY_15` still work. The script unsets them before launching Vault, but they can remain visible in the initial container environment; migrate to files.
- `UNSEAL_MODE`: defaults to `once`. The process exits `0` when Vault is unsealed and nonzero if the attempt fails or Vault remains sealed. Use this mode for a Kubernetes Job. Set `UNSEAL_MODE=loop` only for a long-running deployment that must recheck the seal state; it logs failures and retries every `INTERVAL` seconds (default `30`).

## Example Kubernetes Job

This fallback example assumes an existing TLS-enabled Vault at `vault.default.svc` and a ConfigMap named `vault-ca` with the key `ca.crt`. For example, configure the Vault server listener with its own mounted certificate and private key:

```hcl
listener "tcp" {
  address       = "0.0.0.0:8200"
  tls_cert_file = "/vault/tls/tls.crt"
  tls_key_file  = "/vault/tls/tls.key"
}
```

The three Secrets below illustrate a 3-share threshold; adjust the projected sources to match your setup. Have custodians provide the shares for the recovery operation, keep them out of version control, restrict access to the Job and Secrets, and remove the temporary Secrets and Job after use. Do not leave a standing quorum in the cluster.

```yaml
apiVersion: batch/v1
kind: Job
metadata:
  name: vault-unseal
  namespace: default
spec:
  backoffLimit: 3
  template:
    spec:
      restartPolicy: Never
      automountServiceAccountToken: false
      containers:
        - name: vault-unseal
          image: ghcr.io/flibusta-apps/vault-unseal-docker:<tag>
          env:
            - name: VAULT_ADDR
              value: https://vault.default.svc:8200
            - name: VAULT_CACERT
              value: /vault-ca/ca.crt
            - name: UNSEAL_KEY_DIR
              value: /vault-shares
          volumeMounts:
            - name: vault-ca
              mountPath: /vault-ca
              readOnly: true
            - name: vault-shares
              mountPath: /vault-shares
              readOnly: true
      volumes:
        - name: vault-ca
          configMap:
            name: vault-ca
        - name: vault-shares
          projected:
            defaultMode: 0400
            sources:
              - secret:
                  name: vault-unseal-share-1
                  items:
                    - key: share
                      path: unseal_key_1
              - secret:
                  name: vault-unseal-share-2
                  items:
                    - key: share
                      path: unseal_key_2
              - secret:
                  name: vault-unseal-share-3
                  items:
                    - key: share
                      path: unseal_key_3
```
