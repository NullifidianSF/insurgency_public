#!/bin/bash
set -e
export LC_ALL=C

# Install this script alongside the insserver launcher in the instance's home.
instance_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
serverfiles="$instance_dir/serverfiles"
game_dir="$serverfiles/insurgency"
mapcycle="$game_dir/coop_custom.txt"
cfg="$instance_dir/lgsm/config-lgsm/insserver/insserver.cfg"

fail() {
	printf '%s\n' "$*" >&2
	exit 1
}

case "${1-}" in
	''|--dry-run) ;;
	*) fail "Usage: $0 [--dry-run]" ;;
esac

[[ -f "$mapcycle" && -r "$mapcycle" ]] || fail "Cannot read mapcycle: $mapcycle"
[[ -f "$cfg" && -r "$cfg" ]] || fail "Cannot read instance config: $cfg"
cfg="$(readlink -f -- "$cfg")"

map_dirs=("$game_dir/maps" "$game_dir"/custom/*/maps "$game_dir"/content/*/maps)

# LinuxGSM starts Insurgency with -workshop. Check cached BSPs for IDs in the
# server's subscription list. A download in the cache alone is insufficient.
subscriptions="$game_dir/subscribed_file_ids.txt"
id_pattern='^[[:blank:]]*([0-9]+)[[:blank:]]*$'
if [[ -f "$subscriptions" && -r "$subscriptions" ]]; then
	while IFS= read -r line || [[ -n "$line" ]]; do
		line="${line%$'\r'}"
		line="${line#$'\xef\xbb\xbf'}"
		if [[ ${line%%//*} =~ $id_pattern ]]; then
			map_dirs+=("$serverfiles/steamapps/workshop/content/222880/${BASH_REMATCH[1]}/maps")
		fi
	done < "$subscriptions"
fi

declare -A map_files=()
for dir in "${map_dirs[@]}"; do
	for bsp in "$dir"/*.bsp; do
		[[ -f "$bsp" && -r "$bsp" && -s "$bsp" ]] || continue
		name="${bsp##*/}"
		map_files["${name%.bsp}"]="$bsp"
	done
done

choices=()
line_number=0
entry_pattern='^[[:blank:]]*([A-Za-z0-9_-]+)[[:blank:]]+checkpoint[[:blank:]]*$'
while IFS= read -r line || [[ -n "$line" ]]; do
	line_number=$((line_number + 1))
	line="${line%$'\r'}"
	line="${line#$'\xef\xbb\xbf'}"
	line="${line%%//*}"
	line="${line#"${line%%[![:blank:]]*}"}"
	case "$line" in
		''|\#*|\;*) continue ;;
	esac

	if [[ ! $line =~ $entry_pattern ]]; then
		printf '%s:%d: skipped malformed Checkpoint entry %q\n' "$mapcycle" "$line_number" "$line" >&2
		continue
	fi
	map="${BASH_REMATCH[1]}"
	if [[ -z ${map_files[$map]-} ]]; then
		printf '%s:%d: skipped %s (no matching installed BSP)\n' "$mapcycle" "$line_number" "$map" >&2
		continue
	fi
	choices+=("$map")
done < "$mapcycle"

count=${#choices[@]}
(( count > 0 )) || fail "No eligible Checkpoint maps in $mapcycle. Left $cfg unchanged."
map="${choices[RANDOM % count]}"
choice="$map checkpoint"

rewrite_config() {
	awk -v choice="$choice" '
	/^[[:blank:]]*(export[[:blank:]]+)?defaultmap=/ {
		if (++assignments > 1) {
			print "Multiple defaultmap assignments in " FILENAME > "/dev/stderr"
			exit 1
		}
		match($0, /^[[:blank:]]*(export[[:blank:]]+)?defaultmap=/)
		prefix = substr($0, 1, RLENGTH)
		value = substr($0, RLENGTH + 1)
		if (value !~ /^("[^"]*"|\047[^\047]*\047|[A-Za-z0-9_.\/-]*)([[:blank:]]+#.*|[[:blank:]]*)$/) {
			print "Unsupported defaultmap assignment in " FILENAME > "/dev/stderr"
			exit 1
		}
		match(value, /^("[^"]*"|\047[^\047]*\047|[A-Za-z0-9_.\/-]*)/)
		print prefix "\"" choice "\"" substr(value, RLENGTH + 1)
		next
	}
	{ print }
	END { if (!assignments) print "defaultmap=\"" choice "\"" }
	' "$cfg"
}

if [[ ${1-} == --dry-run ]]; then
	rewrite_config > /dev/null
	printf '[%s] Would set defaultmap="%s" in %s (%d eligible entries)\n' "$(date)" "$choice" "$cfg" "$count"
	exit 0
fi

tmp="$(mktemp -- "${cfg}.XXXXXX")"
trap 'rm -f -- "$tmp"' EXIT
rewrite_config > "$tmp"
bash -n -- "$tmp"
cp --attributes-only --preserve=mode,ownership -- "$cfg" "$tmp"
bsp="${map_files[$map]}"
[[ -f "$bsp" && -r "$bsp" && -s "$bsp" ]] || fail "Selected BSP disappeared: $bsp"
mv -fT -- "$tmp" "$cfg"
trap - EXIT
printf '[%s] Set defaultmap="%s" in %s (%d eligible entries)\n' "$(date)" "$choice" "$cfg" "$count"
