#!/bin/sh

# Never trace share values or include them in a core dump.
set +x
ulimit -c 0 || exit 1
trap 'exit 143' TERM
trap 'exit 130' INT

# Keep legacy shares in shell-only parameters, never in child environments.
set --
if [ -z "${UNSEAL_KEY_DIR:-}" ]; then
    set -- "${VAULT_UNSEAL_KEY_1:-}" "${VAULT_UNSEAL_KEY_2:-}" "${VAULT_UNSEAL_KEY_3:-}" \
        "${VAULT_UNSEAL_KEY_4:-}" "${VAULT_UNSEAL_KEY_5:-}" "${VAULT_UNSEAL_KEY_6:-}" \
        "${VAULT_UNSEAL_KEY_7:-}" "${VAULT_UNSEAL_KEY_8:-}" "${VAULT_UNSEAL_KEY_9:-}" \
        "${VAULT_UNSEAL_KEY_10:-}" "${VAULT_UNSEAL_KEY_11:-}" "${VAULT_UNSEAL_KEY_12:-}" \
        "${VAULT_UNSEAL_KEY_13:-}" "${VAULT_UNSEAL_KEY_14:-}" "${VAULT_UNSEAL_KEY_15:-}"
fi
unset VAULT_UNSEAL_KEY_1 VAULT_UNSEAL_KEY_2 VAULT_UNSEAL_KEY_3 VAULT_UNSEAL_KEY_4 \
    VAULT_UNSEAL_KEY_5 VAULT_UNSEAL_KEY_6 VAULT_UNSEAL_KEY_7 VAULT_UNSEAL_KEY_8 \
    VAULT_UNSEAL_KEY_9 VAULT_UNSEAL_KEY_10 VAULT_UNSEAL_KEY_11 VAULT_UNSEAL_KEY_12 \
    VAULT_UNSEAL_KEY_13 VAULT_UNSEAL_KEY_14 VAULT_UNSEAL_KEY_15 candidate share

unseal_once() {
    vault status >/dev/null
    status=$?
    case "$status" in
        0) echo "vault is unsealed"; return 0 ;;
        2) ;; # Sealed; try the configured shares.
        *) echo "vault status failed (exit $status)" >&2; return "$status" ;;
    esac

    if [ -n "${UNSEAL_KEY_DIR:-}" ]; then
        set -- "$UNSEAL_KEY_DIR"/unseal_key_*
    fi

    for candidate do
        if [ -n "${UNSEAL_KEY_DIR:-}" ]; then
            [ -f "$candidate" ] || continue
            if ! share=$(cat -- "$candidate"); then
                echo "could not read an unseal share file" >&2
                return 1
            fi
        else
            share=$candidate
        fi
        [ -n "$share" ] || continue

        # Vault 1.21's operator unseal treats '-' as a literal share. The
        # write command supports stdin and calls the same unauthenticated API.
        printf '%s' "$share" | vault write sys/unseal key=- >/dev/null 2>&1
        status=$?
        unset share
        if [ "$status" -ne 0 ]; then
            echo "vault unseal request failed (exit $status)" >&2
            return "$status"
        fi

        vault status >/dev/null
        status=$?
        case "$status" in
            0) echo "vault is unsealed"; return 0 ;;
            2) ;;
            *) echo "vault status failed (exit $status)" >&2; return "$status" ;;
        esac
    done

    echo "vault is still sealed after applying the available shares" >&2
    return 2
}

case "${UNSEAL_MODE:-once}" in
    once)
        unseal_once "$@"
        exit "$?"
        ;;
    loop)
        interval=${INTERVAL:-30}
        case "$interval" in
            *[!0-9]*) interval=0 ;;
        esac
        if ! [ "$interval" -gt 0 ] 2>/dev/null; then
            echo "INTERVAL must be a positive number of seconds" >&2
            exit 1
        fi
        while :; do
            unseal_once "$@" || echo "unseal attempt failed (exit $?); retrying in ${interval}s" >&2
            # Waiting on a child lets PID 1 handle TERM promptly between attempts.
            sleep "$interval" &
            wait "$!" || exit 1
        done
        ;;
    *)
        echo "UNSEAL_MODE must be once or loop" >&2
        exit 1
        ;;
esac
