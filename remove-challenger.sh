#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# 13-remove-challenger: cLabs Safe calls AccessManager.setChallenger(addr, false)
# for a challenger key that its operator reported as compromised.
#
#   ./remove-challenger.sh simulate                      # anvil fork, no keys
#   ./remove-challenger.sh sign --ledger-app eth         # each cLabs signer
#   ./remove-challenger.sh execute [--dry-run] <out-*.json>...   # needs SENDER_PK
# =============================================================================

cd "$(dirname "${BASH_SOURCE[0]}")"
if [ -f .env ]; then set -a; source .env; set +a; fi

UPGRADE_FILE="upgrades/mainnet/13-remove-challenger.json"
CLABS_SAFE=$(jq -r .safe "$UPGRADE_FILE")
ACCESS_MANAGER=$(jq -r .target "$UPGRADE_FILE")
CHALLENGER=$(jq -r .params.challenger "$UPGRADE_FILE")
NONCE=$(jq -r .nonce.clabs "$UPGRADE_FILE")
REFUND_RECEIVER=$(jq -r .refundReceiver "$UPGRADE_FILE")
CALLDATA=$(cast calldata "setChallenger(address,bool)" "$CHALLENGER" false)
[ "$CALLDATA" = "$(jq -r .calldata "$UPGRADE_FILE")" ] || { echo "ERROR: calldata in $UPGRADE_FILE does not match params"; exit 1; }

RPC="${RPC_URL:-https://ethereum.publicnode.com}"
COUNCIL_SAFE="0xC03172263409584f7860C25B6eB4985f0f6F4636" # only used to explain a refusal
ZERO="0x0000000000000000000000000000000000000000"
# to, value, data, operation (0 = CALL), safeTxGas, baseGas, gasPrice, gasToken, refundReceiver
TX_ARGS=("$ACCESS_MANAGER" 0 "$CALLDATA" 0 0 0 0 "$ZERO" "$REFUND_RECEIVER")
SAFE_TX_SIG="(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address"

die() { echo "ERROR: $1" >&2; exit 1; }
lower() { tr '[:upper:]' '[:lower:]'; }
is_challenger() { cast call "$ACCESS_MANAGER" "challengers(address)(bool)" "$1" -r "$RPC"; }

# EIP-712 payload is built locally, so a faulty RPC cannot change what signers sign
tx_data() {
    local domain struct
    domain=$(cast keccak "$(cast abi-encode "f(bytes32,uint256,address)" \
        "$(cast keccak "EIP712Domain(uint256 chainId,address verifyingContract)")" 1 "$CLABS_SAFE")")
    struct=$(cast keccak "$(cast abi-encode "f(bytes32,address,uint256,bytes32,uint8,uint256,uint256,uint256,address,address,uint256)" \
        "$(cast keccak "SafeTx(address to,uint256 value,bytes data,uint8 operation,uint256 safeTxGas,uint256 baseGas,uint256 gasPrice,address gasToken,address refundReceiver,uint256 nonce)")" \
        "$ACCESS_MANAGER" 0 "$(cast keccak "$CALLDATA")" 0 0 0 0 "$ZERO" "$REFUND_RECEIVER" "$NONCE")")
    echo "0x1901${domain#0x}${struct#0x}"
}
TX_DATA=$(tx_data)
TX_HASH=$(cast keccak "$TX_DATA")
[ "$TX_HASH" = "$(jq -r .safeTxHash "$UPGRADE_FILE")" ] || die "Safe tx hash $TX_HASH does not match $UPGRADE_FILE"

# Fail early when the proposal no longer matches chain state
preflight() {
    local owner live_nonce onchain_hash
    [ "$(cast chain-id -r "$RPC")" = "1" ] || die "RPC is not Ethereum mainnet"
    onchain_hash=$(cast call "$CLABS_SAFE" "getTransactionHash${SAFE_TX_SIG},uint256)(bytes32)" "${TX_ARGS[@]}" "$NONCE" -r "$RPC")
    [ "$onchain_hash" = "$TX_HASH" ] || die "Safe reports tx hash $onchain_hash, expected $TX_HASH"
    owner=$(cast call "$ACCESS_MANAGER" "owner()(address)" -r "$RPC")
    [ "$(echo "$owner" | lower)" = "$(echo "$CLABS_SAFE" | lower)" ] || die "AccessManager owner is $owner, expected cLabs Safe"
    [ "$(is_challenger "$CHALLENGER")" = "true" ] || die "$CHALLENGER is not a challenger (already removed?)"
    live_nonce=$(cast call "$CLABS_SAFE" "nonce()(uint256)" -r "$RPC")
    [ "$live_nonce" = "$NONCE" ] || die "cLabs Safe nonce is $live_nonce, proposal uses $NONCE"
    echo "  Safe:          $CLABS_SAFE (nonce $NONCE)"
    echo "  AccessManager: $ACCESS_MANAGER"
    echo "  Call:          setChallenger($CHALLENGER, false)"
    echo "  Safe tx hash:  $TX_HASH"
}

# Fails closed: an RPC error counts as "not an owner"
require_owner() {
    [ "$(cast call "$CLABS_SAFE" "isOwner(address)(bool)" "$1" -r "$RPC" 2>/dev/null)" = "true" ] && return
    [ "$(cast call "$COUNCIL_SAFE" "isOwner(address)(bool)" "$1" -r "$RPC" 2>/dev/null)" = "true" ] \
        && die "$1 is a Security Council signer. This proposal needs cLabs Safe signers only; refusing to sign"
    die "$1 is not an owner of the cLabs Safe $CLABS_SAFE; refusing to sign"
}

exec_tx() { # $1 = packed signatures, rest = cast send auth flags
    local sigs=$1; shift
    cast send "$@" -r "$RPC" "$CLABS_SAFE" "execTransaction${SAFE_TX_SIG},bytes)(bool)" "${TX_ARGS[@]}" "$sigs" >/dev/null
    [ "$(is_challenger "$CHALLENGER")" = "false" ] || die "challenger still allowed after execution"
    echo "OK: $CHALLENGER removed from the challenger list"
}

cmd_sign() {
    local hd_path="m/44'/60'/0'/0/0" index=0 app=""
    while [[ $# -gt 0 ]]; do
        case $1 in
            --hd-path) hd_path="$2"; shift 2 ;;
            --ledger-app) app="$2"; shift 2 ;;
            --account-index) index="$2"; shift 2 ;;
            *) die "unknown option: $1" ;;
        esac
    done
    case $app in
        "") ;;
        celo) hd_path="m/44'/52752'/${index}'/0/0" ;;
        eth) hd_path="m/44'/60'/${index}'/0/0" ;;
        *) die "invalid --ledger-app: $app" ;;
    esac

    preflight
    local out account sig
    if [ -z "${TEST_PK:-}" ]; then
        echo "Signing with Ledger ($hd_path)..."
        account=$(./eip712sign -ledger -hd-paths "$hd_path" -address)
        require_owner "${account##*Signer: }"
        out=$(echo "$TX_DATA" | ./eip712sign -ledger -hd-paths "$hd_path")
    else
        out=$(echo "$TX_DATA" | ./eip712sign -private-key "${TEST_PK#0x}")
    fi
    account=$(echo "$out" | grep Signer); account="${account#Signer: }"
    sig=$(echo "$out" | grep Signature); sig="${sig#Signature: }"

    # Nothing is written unless the Safe itself accepts this signature from one of its owners
    require_owner "$account"
    cast call "$CLABS_SAFE" "checkNSignatures(bytes32,bytes,bytes,uint256)" "$TX_HASH" 0x "0x${sig#0x}" 1 -r "$RPC" >/dev/null 2>&1 \
        || die "cLabs Safe rejects the signature from $account"

    local file="out-remove-challenger-${account}.json"
    jq -n --arg hash "$TX_HASH" --arg data "$TX_DATA" --arg sig "$sig" --arg account "$account" \
        '{version: "remove-challenger", network: "mainnet", hash: $hash, data: $data, sig: $sig, account: $account}' > "$file"
    echo "Saved to $file"
}

cmd_execute() {
    local dry_run=false files=()
    while [[ $# -gt 0 ]]; do
        case $1 in
            --dry-run) dry_run=true; shift ;;
            *) files+=("$1"); shift ;;
        esac
    done

    preflight
    local expected threshold pairs=() f account
    expected=$TX_HASH
    threshold=$(cast call "$CLABS_SAFE" "getThreshold()(uint256)" -r "$RPC")
    [ "${#files[@]}" -ge "$threshold" ] || die "need $threshold signature files, got ${#files[@]}"
    for f in "${files[@]}"; do
        [ "$(jq -r .hash "$f")" = "$expected" ] || die "hash mismatch in $f"
        account=$(jq -r .account "$f")
        [ "$(cast call "$CLABS_SAFE" "isOwner(address)(bool)" "$account" -r "$RPC")" = "true" ] || die "$account ($f) is not a cLabs Safe owner"
        pairs+=("$(echo "$account" | lower):$(jq -r .sig "$f")")
    done
    # Safe requires signatures sorted by signer address, one per signer
    local sorted sigs
    sorted=$(printf '%s\n' "${pairs[@]}" | sort -u -t: -k1,1)
    [ "$(echo "$sorted" | wc -l)" -ge "$threshold" ] || die "duplicate signers: fewer than $threshold distinct"
    sigs="0x$(echo "$sorted" | cut -d: -f2 | tr -d '\n')"
    cast call "$CLABS_SAFE" "checkSignatures(bytes32,bytes,bytes)" "$expected" 0x "$sigs" -r "$RPC" >/dev/null || die "Safe rejected the signatures"
    echo "  ${#files[@]} signatures verified (threshold $threshold)"

    if $dry_run; then echo "DRY RUN OK - ready to execute"; return; fi
    [ -n "${SENDER_PK:-}" ] || die "set SENDER_PK"
    exec_tx "$sigs" --private-key "$SENDER_PK"
}

# Fork mainnet, lower the Safe threshold to 1 and execute as one impersonated owner
cmd_simulate() {
    local port=8549 fork_rpc="$RPC"
    anvil --fork-url "$fork_rpc" --port "$port" --silent &
    ANVIL_PID=$!
    trap 'kill "$ANVIL_PID" 2>/dev/null' EXIT
    RPC="http://127.0.0.1:$port"
    # A dead anvil means the port is taken; never talk to whatever else listens there
    sleep 1
    until kill -0 "$ANVIL_PID" 2>/dev/null && cast block-number -r "$RPC" &>/dev/null; do
        kill -0 "$ANVIL_PID" 2>/dev/null || die "anvil failed to start (port $port in use?)"
        sleep 0.5
    done

    preflight
    local owner before after
    owner=$(cast call "$CLABS_SAFE" "getOwners()(address[])" -r "$RPC" | tr -d '[] ' | cut -d, -f1)
    before=$(others_state)
    cast rpc anvil_setStorageAt "$CLABS_SAFE" 0x4 "$(cast to-uint256 1)" -r "$RPC" >/dev/null
    cast rpc anvil_impersonateAccount "$owner" -r "$RPC" >/dev/null
    cast rpc anvil_setBalance "$owner" 0xde0b6b3a7640000 -r "$RPC" >/dev/null
    # Pre-approved signature: r = owner, s = 0, v = 1 (valid when msg.sender is the owner)
    exec_tx "0x000000000000000000000000${owner#0x}$(printf '%064x' 0)01" --unlocked --from "$owner"
    after=$(others_state)
    [ "$before" = "$after" ] || die "other proposers/challengers changed: $before -> $after"
    echo "OK: other proposers and challengers unchanged ($after)"
}

others_state() {
    local a out=""
    for a in $(jq -r '.unchanged.challengers[]' "$UPGRADE_FILE"); do out+="$(is_challenger "$a") "; done
    for a in $(jq -r '.unchanged.proposers[]' "$UPGRADE_FILE"); do out+="$(cast call "$ACCESS_MANAGER" "proposers(address)(bool)" "$a" -r "$RPC") "; done
    echo "$out"
}

case "${1:-}" in
    sign) shift; cmd_sign "$@" ;;
    execute) shift; cmd_execute "$@" ;;
    simulate) cmd_simulate ;;
    *) sed -n '4,11p' "$0"; exit 1 ;;
esac
