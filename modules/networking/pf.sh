# shellcheck shell=bash
# Called under lockf with a reference file and, when enabled, a rules file.
umask 077
: "${anchor:?}"
reference=$1
token=

fail() {
    echo "nix-darwin-pf: $*" >&2
    exit 1
}

if [[ -f $reference ]]; then
    if ! read -r pid token < "$reference" || [[ ! $pid =~ ^[0-9]+$ || ! $token =~ ^[0-9]+$ ]]; then
        fail "Invalid PF enable reference in $reference"
    fi

    # A forced disable can recycle tokens. Match the original pfctl PID too.
    refs=$(pfctl -s References 2>&1) || fail "$refs"
    grep -Eq "^${pid}[[:space:]]+pfctl[[:space:]]+${token}[[:space:]]" <<< "$refs" || token=
fi

if [[ $# == 1 ]]; then
    [[ -f $reference ]] || exit 0
    pfctl -a "$anchor" -F rules
    if [[ -n $token ]]; then
        pfctl -X "$token"
    fi
    rm -f "$reference"
    exit 0
fi

# At boot, wait for com.apple.pfctl to load the main ruleset.
for attempt in {1..10}; do
    main=$(pfctl -s rules)
    grep -Fxq 'anchor "com.apple/*" all' <<< "$main" && break
    (( attempt < 10 )) || fail 'Missing PF filter anchor "com.apple/*" in the active ruleset'
    sleep 1
done

# The optimizer can merge rules into tables, which -R cannot load.
pfctl -a "$anchor" -R -o none -f "$2"
[[ -z $token ]] || exit 0

# Undo the initial load if we can't acquire and save the reference.
trap 'pfctl -a "$anchor" -F rules' EXIT

# exec keeps the PID printed by the command substitution.
result=$(
    echo "$BASHPID"
    exec pfctl -E 2>&1
) || fail "$result"
[[ $result =~ ^([0-9]+).*Token[[:blank:]]*:[[:blank:]]*([0-9]+)($|[[:space:]]) ]] ||
    fail "Could not read the PF enable token from pfctl"

if ! printf '%s %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" > "$reference"; then
    pfctl -X "${BASH_REMATCH[2]}"
    exit 1
fi
trap - EXIT
