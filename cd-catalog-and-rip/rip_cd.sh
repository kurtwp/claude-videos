#!/usr/bin/env bash
# Rip the music CD in the drive to FLAC with no questions about the CD.
# It only asks for help when the drive or the CD is missing.
# Does the same as rip_cd.py, for computers without Python.
#
#   bash rip_cd.sh                    saves to ~/Music/CDs
#   bash rip_cd.sh /mnt/nas/music     saves to another folder, and
#                                     remembers it for next time
#
# Result: Artist/Album (Year)/01 - Title.flac, with cover.jpg. Discs of a set
# share one album folder and are numbered 1-01, 2-01 and so on.
#
# Needs:  sudo apt install cyanrip flac curl jq eject

# Started with "sh rip_cd.sh"? Switch to bash, which this script needs.
[ -n "${BASH_VERSION:-}" ] || exec bash "$0" "$@"

set -uo pipefail
shopt -s nullglob

DEFAULT_FOLDER="$HOME/Music/CDs"
FOLDER_MEMORY="$HOME/.config/rip-cd/folder.txt"   # shared with rip_cd.py
CATALOG_NAME="cd_collection.csv"
CATALOG_FOLDER="$HOME/Documents/LogMusicCDs"
FOLDER_SCHEME='{album_artist}/{album}{if #year# > #0# (|year|)}'
MIN_FREE_KB=1500000

work=""
trap '[[ -z $work ]] || rm -rf -- "$work"' EXIT
trap 'stop "cancelled. Nothing was saved."' INT TERM

stop() {
    printf '\nSTOPPED: %s\n' "$1" >&2
    exit 1
}

# Wait for the user to fix a problem, or stop if nobody can answer.
ask_to_fix() {
    local problem=$1 action=$2
    [[ -t 0 ]] || stop "$problem
$action and run this again."
    printf '\n%s\n%s and press Enter to try again (Ctrl+C to quit): ' "${problem^}" "$action"
    read -r || stop "cancelled. Nothing was saved."
    sleep 3   # a drive that was just plugged in needs a moment
}

usage() {
    cat <<USAGE
usage: bash rip_cd.sh [options] [folder]

Rip the music CD in the drive to FLAC. Only asks for help when the drive
or the CD is missing.

  folder            where to save the music; remembered for next time
                    (at first: $DEFAULT_FOLDER)
  --force           rip again even if this CD is already there, replacing its files
  --no-eject        leave the CD in the drive
  --device DEVICE   CD drive (default: found automatically)
  --offset NUMBER   read offset, only needed for a drive this script doesn't know
  --catalog FILE    CD log used to pick the right release
                    (default: $CATALOG_NAME next to this script)
USAGE
}

# --------------------------------------------------------------- the drive

drive_model() {
    local model=""
    read -r model 2>/dev/null < "/sys/block/$(basename "$(realpath -m "$1")")/device/model"
    printf '%s' "$model"
}

# Read offset by drive model, as cyanrip's -s option wants it. Empty if unknown.
known_offset() {
    case $1 in
        # Confirmed with AccurateRip matches. Don't use `cyanrip -f` for it.
        *GP65NS78*) echo 6 ;;
    esac
}

find_drive() {
    local path first=""
    for path in /sys/block/sr*; do
        path="/dev/${path##*/}"
        : "${first:=$path}"
        # With several drives, prefer one whose offset is known.
        if [[ -n $(known_offset "$(drive_model "$path")") ]]; then
            first=$path
            break
        fi
    done
    printf '%s' "$first"
}

# Wait for a readable CD.
load_disc() {
    echo "Reading the CD..."
    until read_disc; do
        local problem="the CD could not be read, or there is no CD in the drive.
This is what cyanrip said:
$output"
        [[ -b $device ]] || stop "$problem"
        ask_to_fix "$problem" "Put a music CD in, close the tray"
        echo "Reading the CD..."
    done
}

# Set disc_id and tracks from the CD, and output to what cyanrip printed.
read_disc() {
    local attempt
    for attempt in 1 2 3 4 5; do   # a CD that was just put in needs a moment
        ((attempt == 1)) || sleep 3
        output=$(cyanrip -d "$device" -s "$offset" -I -N -A -U -l 1 2>&1 </dev/null)
        disc_id=$(awk '$1 == "DiscID:" { print $2; exit }' <<<"$output")
        tracks=$(awk '/^Disc tracks:/ { print $3; exit }' <<<"$output")
        [[ -z $disc_id || -z $tracks ]] || return 0
        [[ -b $device ]] || break
    done
    output=$(tail -n 15 <<<"$output")
    return 1
}

# ------------------------------------------------------- the music folder

choose_folder() {
    local typed=$1 remembered=""
    [[ ! -f $FOLDER_MEMORY ]] || read -r remembered < "$FOLDER_MEMORY"
    folder=${typed:-${remembered:-$DEFAULT_FOLDER}}
    # shellcheck disable=SC2088  # a quoted "~/x" reaches us as typed
    [[ $folder != "~" && $folder != "~/"* ]] || folder="$HOME${folder:1}"
    folder=$(realpath -m -- "$folder")

    if [[ -z $typed && -n $remembered && ! -d $folder ]]; then
        # Don't recreate it: a NAS that isn't connected looks just like this.
        stop "your saved folder $folder is missing. If it is on a NAS or USB drive,
connect it. To use another folder, type it after the script's name."
    fi
    mkdir -p -- "$folder" || stop "can't use the folder $folder."
    [[ -w $folder && -x $folder ]] || stop "you don't have permission to save in $folder."

    if [[ -n $typed && $folder != "$remembered" ]]; then
        if mkdir -p "$(dirname "$FOLDER_MEMORY")" && printf '%s\n' "$folder" > "$FOLDER_MEMORY"; then
            echo "This folder will be used from now on."
        else
            echo "Could not remember this folder for next time."
        fi
    fi
}

# --------------------------------------------------- choosing the release

# Set releases to MusicBrainz's answer for this disc ({} if it is unknown).
find_releases() {
    local url="https://musicbrainz.org/ws/2/discid/$disc_id?fmt=json&cdstubs=no&inc=artist-credits+labels"
    local attempt code answer
    for attempt in {0..9}; do
        if ((attempt)); then
            echo "MusicBrainz is busy, trying again ($attempt of 9)..."
            sleep $((attempt < 5 ? attempt * 2 : 10))
        fi
        answer=$(curl -sS -m 30 -A "rip-cd-script/1.0" -w '\n%{http_code}' "$url")
        code=${answer##*$'\n'}
        releases=${answer%$'\n'*}
        if [[ $code == 404 ]]; then
            releases='{}'
            return
        fi
        [[ $code != 200 ]] || ! jq -e . >/dev/null 2>&1 <<<"$releases" || return 0
    done
    stop "MusicBrainz could not be reached (last answer: $code).
Nothing was ripped. Check the internet connection or try again in a few minutes."
}

# Print the best release as three lines: ID, description, reason. Best means a
# CD log match first, then US, official, with a cover. Prints nothing if none.
choose_release() {
    jq -r --rawfile csv "${catalog:-/dev/null}" '
        # Split CSV text into rows, minding quoted commas, quotes and line breaks.
        def rows:
            reduce (ltrimstr("\ufeff")
                    | scan("(\"(?:[^\"]|\"\")*\"|[^,\"\r\n]*)(,|\r?\n|$)")) as [$cell, $end]
                ({done: [], row: []};
                 .row += [$cell | if startswith("\"") then .[1:-1] | gsub("\"\""; "\"") else . end]
                 | if $end == "," then . else .done += [.row] | .row = [] end)
            | .done;

        def same_barcode($a; $b):
            [$a, $b | . // "" | gsub("[^0-9]"; "") | sub("^0+"; "")] as [$a, $b]
            # A barcode read from a photo may lack its last (check) digit.
            | ([$a, $b | length] | min) >= 9 and ($a == $b or $a[:-1] == $b or $a == $b[:-1]);

        def same_number($a; $b):
            ([$a, $b | . // "" | ascii_upcase | gsub("[^A-Z0-9]"; "")] | sort_by(length)) as [$short, $long]
            | ($short | length) >= 4
              and ($short == $long or (($short | length) >= 6 and ($long | contains($short))));

        ($csv | rows) as $rows
        | (($rows[0] // []) | [index("Barcode"), index("Catalog #")]) as [$b, $n]
        | [$rows[1:][] | {barcode: (if $b then .[$b] else null end),
                          number: (if $n then .[$n] else null end)}] as $log
        | def log_match:
              . as $release
              | [$log[] as $row
                 | [same_barcode($release.barcode; $row.barcode),
                    any($release["label-info"][]?; same_number(.["catalog-number"]; $row.number))]]
              | max // [false, false];

        [.releases // [] | to_entries[]
         | .key as $position | .value
         | log_match as $match
         | {release: ., $match, score: ($match + [
               .country == "US",
               .status == "Official",
               (.["cover-art-archive"].front // false),
               -$position])}]                       # a tie keeps the original order
        | length as $count
        | select($count > 0)
        | max_by(.score) as {$release, $match}
        | [$release.country, $release.date | select(. != null and . != "")] as $extra
        | [if $match[0] then "barcode" else empty end,
           if $match[1] then "catalog number" else empty end] as $why
        | $release.id,
          ([$release["artist-credit"][]? | .name + (.joinphrase // "")] | join(""))
              + " - " + $release.title
              + (if $extra == [] then "" else " (" + ($extra | join(", ")) + ")" end),
          (if $count == 1 then "the only match"
           else "chosen from \($count): "
                + (if $why == [] then "not in your CD log, so a best guess"
                   else ($why | join(" and ")) + " match your CD log" end)
           end)
    ' <<<"$releases"
}

# --------------------------------------------------------------- ripping

# Print the album folder where this same disc was already fully ripped.
existing_rip() {
    local log flacs
    for log in "$folder"/*/*/*.log; do
        flacs=("${log%/*}"/*.flac)
        if [[ ${#flacs[@]} -gt 0 && -s ${flacs[0]} ]] && awk -v id="$disc_id" '
                $1 == "DiscID:" && $2 == id  { same = 1 }
                /^Tracks to rip: +all/       { all = 1 }
                /^Ripping finished/          { finished = 1 }
                END { exit !(same && all && finished) }' "$log"; then
            printf '%s' "${log%/*}"
            return
        fi
    done
}

# Rip into the work folder and set album and log.
rip() {
    local pad="" attempt code=0 logs=() music data file
    # cyanrip only writes "01" by itself on discs with 10 or more tracks.
    ((tracks >= 10)) || pad=0
    local command=(cyanrip -d "$device" -s "$offset" -o flac -D "$FOLDER_SCHEME"
                   -F "{if #totaldiscs# > #1#|disc|-}$pad{track} - {title}")
    if [[ -n $release_id ]]; then
        command+=(-R "$release_id")
    else
        command+=(-N -U -a "album=Unknown Album $disc_id:album_artist=Unknown Artist")
    fi

    for attempt in {0..5}; do
        if ((attempt)); then
            printf '\nThe online lookup failed, trying again (%s of 5)...\n' "$attempt"
            sleep $((attempt * 5))
        fi
        (cd "$work" && exec "${command[@]}" </dev/null)
        code=$?
        logs=("$work"/*/*/*.log)
        # cyanrip starts its log after the lookups, so no log means it never began.
        ((${#logs[@]} == 0)) || break
    done
    ((${#logs[@]})) || stop "cyanrip could not start ripping (code $code). See its messages above."

    log=${logs[0]}
    album=${log%/*}
    # Data tracks (on enhanced CDs) are saved as .bin and are not music.
    music=("$album"/*.flac)
    data=("$album"/*.bin)
    local complete=1
    grep -q '^Ripping finished' "$log" || complete=0
    ((${#music[@]} == tracks - ${#data[@]})) || complete=0
    for file in "${music[@]}"; do
        [[ -s $file ]] || complete=0
    done
    ((complete)) || stop "the rip did not finish, so nothing was saved. Clean the CD and try again."

    if command -v flac >/dev/null && ((${#music[@]})); then
        printf '\nChecking the saved files...\n'
        flac -ts "${music[@]}" ||
            stop "a music file failed its check, so nothing was saved. Please try again."
    fi
}

# Move the finished album into the music folder without overwriting others.
save_album() {
    local artist number=2 file clash
    artist="$folder/$(basename "$(dirname "$album")")"
    target="$artist/$(basename "$album")"
    [[ ! -f $album/Front.jpg ]] || mv -- "$album/Front.jpg" "$album/cover.jpg"

    # A set's discs share a folder; another edition of an album gets its own.
    while ((!force)); do
        clash=0
        for file in "$album"/*.flac "$album"/*.log; do
            [[ ! -e $target/${file##*/} ]] || clash=1
        done
        ((clash)) || break
        target="$artist/$(basename "$album") [$number]"
        number=$((number + 1))
    done

    # New folders, as cyanrip's own are private and a music server must read them.
    mkdir -p -- "$target" || stop "could not save the music in $target."
    for file in "$album"/*; do
        if [[ ${file##*/} == cover.jpg && -e $target/cover.jpg ]] && ((!force)); then
            continue
        fi
        if ! { chmod "$(printf '%o' $((0666 & ~$(umask))))" "$file" &&
               mv -f -- "$file" "$target/"; }; then
            stop "could not save the music in $target."
        fi
    done
    log="$target/${log##*/}"
}

# Print the summary and set errors.
report() {
    local accurate
    accurate=$(awk -F': ' '/^Tracks ripped accurately:/ { print $2; exit }' "$log")
    errors=$(awk '/^Ripping errors:/ { print $3; exit }' "$log")
    errors=${errors:-0}
    printf '\nDONE. Saved in: %s\n' "$target"
    if [[ -n $accurate ]]; then
        echo "Tracks confirmed perfect by AccurateRip: ${accurate%/*} of ${accurate#*/}"
        if ((${accurate%/*} < ${accurate#*/})); then
            echo "  The others may still be fine. A scratch or a different pressing can cause this."
        fi
    else
        echo "AccurateRip has no usable data for this CD, so it could not be compared."
    fi
    if ((errors)); then
        echo "WARNING: $errors read errors. Clean the CD, then run this again with --force."
    fi
    if [[ -z $release_id ]]; then
        echo "This CD is not in MusicBrainz, so the artist and song names are missing."
    elif [[ ! -e $target/cover.jpg ]]; then
        echo "No cover picture was found online for this CD."
    fi
}

# ------------------------------------------------------------------ main

typed="" force=0 eject=1 device="" offset="" catalog=""
while (($#)); do
    case $1 in
        -h | --help) usage; exit ;;
        --force) force=1 ;;
        --no-eject) eject=0 ;;
        --device | --offset | --catalog)
            [[ -n ${2:-} ]] || stop "$1 needs a value after it."
            declare "${1#--}=$2"
            shift ;;
        -*) usage >&2; stop "unknown option $1" ;;
        *)
            [[ -z $typed ]] || stop "more than one folder given. Put quotes around a name with spaces."
            typed=$1 ;;
    esac
    shift
done
[[ -z $offset || $offset =~ ^[+-]?[0-9]+$ ]] || stop "--offset must be a whole number."

for tool in cyanrip curl jq; do
    command -v "$tool" >/dev/null ||
        stop "$tool is not installed. Run: sudo apt install cyanrip flac curl jq eject"
done

if [[ -n $catalog ]]; then
    [[ -f $catalog ]] || stop "can't find the CD log $catalog."
else
    for candidate in "$(dirname "$(realpath "${BASH_SOURCE[0]}")")" "$CATALOG_FOLDER"; do
        if [[ -f $candidate/$CATALOG_NAME ]]; then
            catalog="$candidate/$CATALOG_NAME"
            break
        fi
    done
fi

until device=${device:-$(find_drive)} && [[ -n $device ]]; do
    ask_to_fix "no CD drive found." "Plug in the drive"
done
until [[ -e $device ]]; do
    ask_to_fix "can't find the drive $device." "Plug in the drive"
done
[[ -r $device ]] || stop "no permission to use $device. Run: sudo usermod -aG cdrom \$USER
Then log out and back in."
device=$(realpath -s -- "$device")
model=$(drive_model "$device")
offset=${offset:-$(known_offset "$model")}
echo "Drive:   $device $model"
if [[ -z $offset ]]; then
    offset=0
    echo "Offset:  0 (this drive is not in the script's list, so AccurateRip may not match)"
else
    echo "Offset:  $offset"
fi

choose_folder "$typed"
echo "Folder:  $folder"
free=$(df -Pk -- "$folder" | awk 'NR == 2 { print $4 }')
((${free:-0} >= MIN_FREE_KB)) ||
    stop "only $((${free:-0} / 1000)) MB is free there. A CD needs up to 1.5 GB while ripping."

load_disc

errors=0
existing=""
((force)) || existing=$(existing_rip)
if [[ -n $existing ]]; then
    printf '\nThis CD is already ripped: %s\nTo rip it again, add --force.\n' "$existing"
else
    find_releases
    choice=$(choose_release) || stop "the answer from MusicBrainz or the CD log could not be read."
    release_id="" title="" reason=""
    { read -r release_id; read -r title; read -r reason; } <<<"$choice"
    if [[ -n $release_id ]]; then
        printf 'Album:   %s\nRelease: %s\n\n' "$title" "$reason"
    else
        printf 'Album:   not in MusicBrainz, ripping without names\n\n'
    fi

    # Work in a hidden folder so a stopped rip never leaves half an album.
    work=$(mktemp -d "$folder/.ripping-XXXXXXXX") || stop "could not write to $folder."
    rip
    save_album
    report
fi

if ((eject && !errors)) && [[ -b $device ]]; then
    eject "$device" 2>/dev/null ||
        echo "The CD could not be ejected. Press the button on the drive."
fi
((errors == 0))
