#!/bin/bash
# Decode an upgrade file call by call, down to every argument.
# Fails on a selector it does not know and on calldata that does not re-encode to the same bytes,
# so nothing in the proposal goes undecoded.
#
# Usage: [NETWORK=sepolia] just decode <version>

set -euo pipefail

[[ $# -eq 1 && $1 =~ ^[a-z0-9-]+$ ]] || { echo "Usage: $0 <version>" >&2; exit 1; }
VERSION=$1
export NETWORK=${NETWORK:-mainnet}
FILE=$(ls upgrades/"$NETWORK"/[0-9][0-9]-"$VERSION".json 2>/dev/null) \
    || { echo "No upgrade file for $VERSION on $NETWORK" >&2; exit 1; }
ADDRESSES=addresses/${FILE#upgrades/}

# Names printed next to known addresses: Safes, standard contracts and the version's addresses file
LABELS="$(just --evaluate PARENT_SAFE_ADDRESS) parent Safe
$(just --evaluate CLABS_SAFE_ADDRESS) cLabs Safe
$(just --evaluate COUNCIL_SAFE_ADDRESS) Council Safe
0x0000000000000000000000000000000000000000 zero address
0xcA11bde05977b3631167028862bE2a173976CA11 Multicall3
0x38869bf66a61cF6bDB996A6aE40D5853Fd43B526 Safe MultiSend 1.4.1
0x9641d764fc13c8B624c04430C7356C1C7C8102e2 Safe MultiSendCallOnly 1.4.1
0x000000000000aDdB49795b0f9bA5BC298cDda236 Zodiac ModuleProxyFactory
0xF2964CE6161ce0e75964Fe7927cE114cb0B283D5 Zodiac Roles v2 mastercopy
0xB4Cd4bb764C089f20DA18700CE8bc5e49F369efD Zodiac MultiSendUnwrapper"
[ ! -f "$ADDRESSES" ] || LABELS+=$'\n'$(jq -r 'to_entries[] | "\(.value) \(.key)"' "$ADDRESSES")

# Selector -> function name and "name:type" parameters, named as in the verified contract sources.
# A "@hint" prints the value in gwei or ether, or as an ExecutionOptions name.
abi() {
    case $1 in
    0x82ad56cb) echo "aggregate3 calls:(target:address,allowFailure:bool,callData:bytes)[]" ;;
    0x8d80ff0a) echo "multiSend transactions:bytes" ;;
    0xa4589780) echo "upgrade _opChainConfigs:(systemConfigProxy:address,proxyAdmin:address,absolutePrestate:bytes32)[] _upgradeSuperchainConfig:bool" ;;
    0x14f6b1a3) echo "setImplementation _gameType:uint32 _impl:address" ;;
    0x1e334240) echo "setInitBond _gameType:uint32 _initBond:uint256@ether" ;;
    0xf2fde38b) echo "transferOwnership newOwner:address" ;;
    0xbfda00de) echo "addCertVerifier activationBlockNumber:uint32 certVerifier:address" ;;
    0x7616f0e8) echo "setMinBaseFee _minBaseFee:uint64@gwei" ;;
    0x20f06fdc) echo "setDAFootprintGasScalar _daFootprintGasScalar:uint16" ;;
    0x92b5d190) echo "setChallenger _challenger:address _allowed:bool" ;;
    0xf1ab873c) echo "deployModule masterCopy:address initializer:bytes saltNonce:uint256" ;;
    0xa4f9edbf) echo "setUp initParams:bytes" ;;
    0x610b5925) echo "enableModule module:address" ;;
    0x2916a9af) echo "setTransactionUnwrapper to:address selector:bytes4 adapter:address" ;;
    0x957ed2b3) echo "assignRoles module:address roleKeys:bytes32[] memberOf:bool[]" ;;
    0x0c6c76b8) echo "scopeTarget roleKey:bytes32 targetAddress:address" ;;
    0x7508dd98) echo "scopeFunction roleKey:bytes32 targetAddress:address selector:bytes4 conditions:(parent:uint8,paramType:uint8,operator:uint8,compValue:bytes)[] options:uint8@options" ;;
    *) return 1 ;;
    esac
}

# Zodiac Roles v2 enums, from the verified source of the Roles mastercopy
PARAM_TYPES=(None Static Dynamic Tuple Array Calldata AbiEncoded)
OPERATORS=(Pass And Or Nor _ Matches ArraySome ArrayEvery ArraySubset _ _ _ _ _ _ EqualToAvatar
    EqualTo GreaterThan LessThan SignedIntGreaterThan SignedIntLessThan Bitmask Custom _ _ _ _ _
    WithinAllowance EtherWithinAllowance CallWithinAllowance)
OPTIONS=(None Send DelegateCall Both)

fail() { echo "ERROR: $*" >&2; exit 1; }
lower() { tr '[:upper:]' '[:lower:]' <<<"$1"; }

# Each tuple of cast's "[(a, b), (c, d)]" on its own line: "a b"
tuples() { grep -oE '\([^()]*\)' <<<"$1" | tr -d '(),' || true; }

operation() {
    case $1 in
    0) echo call ;;
    1) echo delegatecall ;;
    *) fail "unknown operation $1" ;;
    esac
}

# One value of a "type[@hint]", with its label, text or unit
show() {
    local type=${1%@*} hint="" value=$2 item items=""
    [[ $1 != *@* ]] || hint=${1#*@}
    case $type in
    *'[]')
        for item in $(tr -d '[],' <<<"$value"); do items+="${items:+, }$(show "${type%'[]'}" "$item")"; done
        echo "[$items]" ;;
    address) echo "$value$(label "$value")" ;;
    bytes32) echo "$value$(text "$value")" ;;
    bytes4) echo "$value$(abi "$value" | sed 's/ .*//; s/.*/ (&)/' || true)" ;;
    *)
        case $hint in
        gwei | ether) echo "$value ($(cast from-wei "$value" "$hint" | sed -E 's/(\.[0-9]*[1-9])0+$/\1/; s/\.0+$//') $hint)" ;;
        options) echo "$value (${OPTIONS[value]:-unknown})" ;;
        *) echo "$value" ;;
        esac ;;
    esac
}

label() {
    local name
    name=$(grep -i "^$1 " <<<"$LABELS" | head -n 1 | cut -d' ' -f2-) || true
    [ -z "$name" ] || echo " ($name)"
}

# ' ("TEXT")' when a bytes32 is ASCII text padded with zero bytes
text() {
    local hex
    hex=$(lower "$1" | sed -E 's/^0x//; s/(00)+$//')
    [[ ! $hex =~ ^([2-6][0-9a-f]|7[0-9a-e])+$ ]] || echo " (\"$(cast to-ascii "0x$hex")\")"
}

# "name: value" lines for "name:type ..." and the values in the same order
fields() {
    local indent=$1 param params
    read -ra params <<<"$2"
    shift 2
    for param in "${params[@]}"; do
        echo "$indent${param%%:*}: $(show "${param#*:}" "$1")"
        shift
    done
}

# Decode the data of one call to address $2
decode() {
    local indent=$1 to=$2 data=$3 selector=${3:0:10} spec name sig json value param params values=() i=0
    [ "$data" != 0x ] || { echo "${indent}no calldata"; return; }
    spec=$(abi "$selector") || fail "unknown selector $selector; add its signature to abi() in $0"
    name=${spec%% *}
    read -ra params <<<"${spec#* }"
    sig="$name($(sed -E 's/[A-Za-z_]+://g; s/@[a-z]+//g; s/ /,/g' <<<"${spec#* }"))"
    [ "$(cast sig "$sig")" = "$selector" ] || fail "abi() maps $selector to $sig, which has another selector"
    json=$(cast decode-calldata --json "$sig" "$data") || fail "cannot decode $data as $sig"
    while IFS= read -r value; do values+=("$value"); done < <(jq -r '.[]' <<<"$json")
    [ "$(cast calldata "$sig" "${values[@]}")" = "$(lower "$data")" ] \
        || fail "$sig calldata has bytes that do not decode: $data"

    echo "$indent$sig"
    for param in "${params[@]}"; do
        value=${values[i]}
        i=$((i + 1))
        case $param in
        calls:*) calls "$indent  " "$value" ;;
        transactions:*) transactions "$indent  " "$value" ;;
        initializer:*) echo "$indent  initializer:" && decode "$indent    " "" "$value" ;;
        initParams:*) init_params "$indent  " "$value" ;;
        conditions:*) conditions "$indent  " "${values[2]}" "$value" ;;
        *:'('*) tuple_array "$indent  " "$param" "$value" ;;
        *) fields "$indent  " "$param" "$value" ;;
        esac
    done
    [ "$name" != deployModule ] || deployed "$indent  " "$to" "${values[@]}"
}

# Multicall3 aggregate3: (target, allowFailure, callData) tuples
calls() {
    local indent=$1 n=0 target allow_failure call_data
    while read -r -u 3 target allow_failure call_data; do
        n=$((n + 1))
        echo "$indent$n. call $(show address "$target")$([ "$allow_failure" = false ] || echo ", allowFailure")"
        decode "$indent   " "$target" "$call_data"
    done 3< <(tuples "$2")
}

# Safe MultiSend: packed operation (1 byte), to (20), value (32), data length (32), data
transactions() {
    local indent=$1 packed=${2#0x} n=0 length op to value=""
    while [ -n "$packed" ]; do
        [ ${#packed} -ge 170 ] || fail "truncated multiSend transaction: $packed"
        length=$((16#${packed:106:64}))
        [ ${#packed} -ge $((170 + length * 2)) ] || fail "truncated multiSend transaction: $packed"
        n=$((n + 1))
        op=$(operation $((16#${packed:0:2})))
        to=$(cast to-check-sum-address "0x${packed:2:40}")
        [[ ${packed:42:64} =~ ^0+$ ]] || value=", value $(cast to-dec "0x${packed:42:64}") wei"
        echo "$indent$n. $op $(show address "$to")$value"
        decode "$indent   " "$to" "0x${packed:170:length*2}"
        packed=${packed:170+length*2}
    done
}

# Tuple arrays without a dedicated printer, one "name[i]:" block per tuple
tuple_array() {
    local indent=$1 name=${2%%:*} types=${2#*:(} n=0 row
    types=${types%')[]'}
    while read -r -u 3 row; do
        echo "$indent${name}[$n]:"
        # shellcheck disable=SC2086 # a row is space-separated values
        fields "$indent  " "${types//,/ }" $row
        n=$((n + 1))
    done 3< <(tuples "$3")
}

# Roles setUp(bytes): abi.encode(owner, avatar, target)
init_params() {
    [ ${#2} -eq 194 ] || fail "initParams is not (address, address, address): $2"
    echo "${1}initParams:"
    # shellcheck disable=SC2046 # three addresses
    fields "$1  " "_owner:address _avatar:address _target:address" \
        $(cast abi-decode --json 'f()(address,address,address)' "$2" | jq -r '.[]')
}

# ModuleProxyFactory deploys a minimal proxy with CREATE2, salt keccak(keccak(initializer), saltNonce)
deployed() {
    local indent=$1 factory=$2 master_copy=$3 initializer=$4 salt_nonce=$5 salt code hash proxy
    salt=$(cast keccak "$(cast abi-encode 'f(bytes32,uint256)' "$(cast keccak "$initializer")" "$salt_nonce")")
    code=$(cast keccak "0x602d8060093d393df3363d3d373d3d3d363d73${master_copy#0x}5af43d82803e903d91602b57fd5bf3")
    hash=$(cast keccak "0xff${factory#0x}${salt#0x}${code#0x}")
    proxy=$(cast to-check-sum-address "0x${hash:26}")
    LABELS+=$'\n'"$proxy module deployed above"
    echo "${indent}deploys: $proxy"
}

# Roles conditions as a tree. Each node shows the parameter of the scoped function it checks.
conditions() {
    local indent=$1 spec params i=0 k parent param_type operator comp_value name type value
    local parents=() names=() types=() kinds=() ops=() comps=() counts=()
    spec=$(abi "$2") || fail "conditions scope unknown selector $2; add its signature to abi() in $0"
    read -ra params <<<"${spec#* }"
    # Roles stores the tree breadth-first, so a parent always comes before its children
    while read -r -u 3 parent param_type operator comp_value; do
        kinds[i]=${PARAM_TYPES[param_type]:-} ops[i]=${OPERATORS[operator]:-_}
        [ -n "${kinds[i]}" ] && [ "${ops[i]}" != _ ] || fail "condition $i: unknown paramType $param_type or operator $operator"
        if [ $i -eq 0 ]; then
            name=${spec%% *} type=""
        else
            [ "$parent" -lt $i ] || fail "condition $i: parent $parent does not come before it"
            k=${counts[parent]:-0}
            counts[parent]=$((k + 1))
            case ${kinds[parent]}/${ops[parent]} in
            Calldata/*)
                [ "$k" -lt ${#params[@]} ] || fail "condition $i has no parameter"
                name=${params[k]%%:*} type=${params[k]#*:} ;;
            Array/Matches) name="${names[parent]}[$k]" type=${types[parent]%'[]'} ;;
            Array/*) name="${names[parent]}[]" type=${types[parent]%'[]'} ;;
            None/*) name=${names[parent]} type=${types[parent]} ;;
            *) fail "condition $i: children of ${kinds[parent]} are not supported" ;;
            esac
        fi
        value=""
        case ${ops[i]} in
        EqualTo | GreaterThan | LessThan | SignedIntGreaterThan | SignedIntLessThan)
            value=$comp_value
            if [ "${kinds[i]}" = Static ] && [ -n "$type" ]; then
                value=$(cast abi-decode --json "f()(${type%@*})" "$comp_value" | jq -r '.[0]') \
                    || fail "condition $i: cannot decode $comp_value as ${type%@*}"
                value=$(show "$type" "$value")
            fi
            value=" $value" ;;
        *) [ "$comp_value" = 0x ] || fail "condition $i: values of ${ops[i]} are not supported" ;;
        esac
        parents[i]=$parent names[i]=$name types[i]=$type comps[i]=$value
        i=$((i + 1))
    done 3< <(tuples "$3")
    echo "${indent}conditions:"
    condition "$indent  " 0
}

# Print condition $2, then its children depth-first; reads the arrays of conditions()
condition() {
    local indent=$1 i=$2 child
    echo "${indent}[$i] ${names[i]}: ${kinds[i]} ${ops[i]}${comps[i]}"
    for ((child = i + 1; child < ${#parents[@]}; child++)); do
        [ "${parents[child]}" -ne "$i" ] || condition "$indent  " $child
    done
}

echo "$VERSION on $NETWORK: $(jq -r 'if .nonce.parent then "the parent Safe executes it at nonce \(.nonce.parent)"
    else "the cLabs Safe executes it at nonce \(.nonce.clabs)" end' "$FILE")"
OPERATION=$(operation "$(jq -r .operation "$FILE")")
TARGET=$(cast to-check-sum-address "$(jq -r .target "$FILE")")
echo "$OPERATION $(show address "$TARGET")"
decode "  " "$TARGET" "$(jq -r .calldata "$FILE")"
