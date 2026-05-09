#!/bin/sh -e

# Discover the directory containing this script. This allows sourcing of helper files
# even when the script is launched from other working directories.
readonly __DIR__="$(cd "$(dirname -- "$0")" && pwd -P)"

. "${__DIR__}/../_routines.inc.sh"

# User configuration overrides go into this file. It is optional but supported for convenience.
[ -s /usr/local/etc/zfsbackup.conf ] && . /usr/local/etc/zfsbackup.conf

###############################################################################
# Local snapshot settings
###############################################################################

: "${LOCAL_POOL_NAME:="$(zpool_name /)"}"
[ -n "${LOCAL_POOL_NAME}" ] || err "Could not determine ZFS pool name"

# Use timestamped snapshot names. The caller can override if they prefer fixed names.
readonly SNAPSHOT_NAME="${LOCAL_POOL_NAME}@$(date '+%Y-%m-%d_%H-%M-%S')"

###############################################################################
# Remote settings
###############################################################################

# Fallback remote pool is named "backup" unless overridden.
: "${REMOTE_POOL_NAME:='backup'}"

# Optional SSH details. When REMOTE_HOST is empty the script performs local backup.
: "${REMOTE_HOST:=''}"
: "${REMOTE_USER:=''}"

###############################################################################
# Helper function for remote execution
###############################################################################

remote_exec() {
    if [ -n "${REMOTE_HOST}" ]; then
        if [ -n "${REMOTE_USER}" ]; then
            ssh "${REMOTE_USER}@${REMOTE_HOST}" "$@"
        else
            ssh "${REMOTE_HOST}" "$@"
        fi
    else
        "$@"
    fi
}

###############################################################################
# Create the recursive snapshot
###############################################################################

zfs snapshot -r "${SNAPSHOT_NAME}"

REMOTE_SNAP_COUNT="$(remote_exec zfs list -H -d 1 -t snapshot -o name "${REMOTE_POOL_NAME}" 2>/dev/null | wc -l)"

if [ "${REMOTE_SNAP_COUNT}" -eq 0 ]; then
    #
    # No snapshots present on the receiving side. Use a full recursive stream.
    #
    echo "Performing full send: ${SNAPSHOT_NAME}"
    zfs send -R "${SNAPSHOT_NAME}" \
        | remote_exec zfs receive -v -s -d -u -F "${REMOTE_POOL_NAME}"
else
    #
    # Remote side already has snapshots. Find the newest snapshot that exists
    # on both sides by comparing snapshot names (the part after @).
    #
    echo "Looking for common snapshots between local and remote..."
    
    # Get local snapshot suffixes (the part after @) using parameter expansion
    # to avoid regex interpretation issues with sed.
    LOCAL_SNAPSHOT_SUFFIXES="$(zfs list -H -r -d 1 -t snapshot -o name "${LOCAL_POOL_NAME}" \
        | while IFS= read -r snap; do
            echo "${snap#${LOCAL_POOL_NAME}@}"
        done \
        | sort)"
    
    # Get remote snapshot suffixes using the same approach
    REMOTE_SNAPSHOT_SUFFIXES="$(remote_exec zfs list -H -r -d 1 -t snapshot -o name "${REMOTE_POOL_NAME}" 2>/dev/null \
        | while IFS= read -r snap; do
            echo "${snap#${REMOTE_POOL_NAME}@}"
        done \
        | sort)"
    
    # Find common snapshots by intersecting the two lists
    COMMON_SUFFIXES="$(echo "${LOCAL_SNAPSHOT_SUFFIXES}" | grep -Fxf - <<EOF
${REMOTE_SNAPSHOT_SUFFIXES}
EOF
)"
    
    if [ -z "${COMMON_SUFFIXES}" ]; then
        #
        # No common snapshots found. This is expected when snapshots have been
        # cleaned up independently on either side. Fall back to full send.
        #
        echo "Warning: No common snapshots found (likely due to independent retention policies). Falling back to full send."
        zfs send -R "${SNAPSHOT_NAME}" \
            | remote_exec zfs receive -v -s -d -u -F "${REMOTE_POOL_NAME}"
    else
        #
        # Get the newest common snapshot (last one in sorted list).
        # The sort is lexicographic but works correctly because I use
        # ISO 8601 timestamp format in snapshot names.
        #
        NEWEST_COMMON_SUFFIX="$(echo "${COMMON_SUFFIXES}" | tail -n 1)"
        NEWEST_COMMON_SNAP="${LOCAL_POOL_NAME}@${NEWEST_COMMON_SUFFIX}"
        
        echo "Performing incremental send from: ${NEWEST_COMMON_SNAP}"
        echo "                        to: ${SNAPSHOT_NAME}"
        
        # Verify the source snapshot exists locally
        if ! zfs list -H -o name -t snapshot "${NEWEST_COMMON_SNAP}" >/dev/null 2>&1; then
            echo "Error: Source snapshot ${NEWEST_COMMON_SNAP} does not exist locally"
            exit 1
        fi
        
        zfs send -I "${NEWEST_COMMON_SNAP}" -R "${SNAPSHOT_NAME}" \
            | remote_exec zfs receive -v -s -d -u -F "${REMOTE_POOL_NAME}"
    fi
fi

###############################################################################
# Optional cleanup logic below is commented out.
# You can re-enable snapshot expiry or bookmark logic once you finalise policy.
###############################################################################

# Example: destroy older snapshots beyond a specified retention count.
# WARNING: Only enable this after verifying your backup strategy works.
# (
#     for snap in $(zfs list -H -t snapshot -r -o name "${LOCAL_POOL_NAME}"); do
#         zfs get -H -p -o name,value creation "${snap}"
#     done
# ) \
# | sort -r -n -k 2 \
# | sed "1,${SNAPSHOT_COUNT_TO_KEEP}d" \
# | while read -r snap _; do
#     echo "Destroying ${snap}"
#     zfs destroy "${snap}"
# done
