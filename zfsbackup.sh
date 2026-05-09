#!/bin/sh -e
set -o pipefail

# Discover the directory containing this script. This allows sourcing of helper files
# even when the script is launched from other working directories.
readonly __DIR__="$(cd "$(dirname -- "$0")" && pwd -P)"

# Load shared routines that provide helper functions like zpool_name
. "${__DIR__}/../_routines.inc.sh"

# User configuration overrides go into this file. It is optional but supported for convenience.
[ -s /usr/local/etc/zfsbackup.conf ] && . /usr/local/etc/zfsbackup.conf

###############################################################################
# Local snapshot settings
###############################################################################

# Fall back to the pool backing the root dataset if the user has not set LOCAL_POOL_NAME.
: "${LOCAL_POOL_NAME:="$(zpool_name /)"}"
[ -n "${LOCAL_POOL_NAME}" ] || err "Could not determine ZFS pool name"

# Use timestamped snapshot names. The caller can override if they prefer fixed names.
readonly SNAPSHOT_NAME="${LOCAL_POOL_NAME}@$(date '+%d-%m-%Y_%H:%M')"

###############################################################################
# Remote settings
###############################################################################

# Fallback remote pool is named "backup" unless overridden.
: "${REMOTE_POOL_NAME:='backup'}"

# Optional SSH details. When REMOTE_HOST is empty the script performs local backup.
: "${REMOTE_HOST:=''}"
: "${REMOTE_USER:=''}"

###############################################################################
# Create the recursive snapshot
###############################################################################

zfs snapshot -r "${SNAPSHOT_NAME}"

###############################################################################
# Determine how to send the ZFS stream
###############################################################################

SEND_TO=""
if [ -n "${REMOTE_HOST}" ]; then
    # Build the SSH command. Using an empty REMOTE_USER allows passwordless root
    # or delegated users depending on remote configuration.
    if [ -n "${REMOTE_USER}" ]; then
        SEND_TO="ssh ${REMOTE_USER}@${REMOTE_HOST}"
    else
        SEND_TO="ssh ${REMOTE_HOST}"
    fi
fi

###############################################################################
# Decide whether to perform a full send or an incremental send
###############################################################################
# The logic:
# If the remote pool has no snapshots, then we must do a full stream.
# If snapshots exist on both sides, we locate the newest common snapshot.
# This approach avoids bookmarks while retaining incremental efficiency.
###############################################################################

REMOTE_SNAP_COUNT="$(${SEND_TO} zfs list -H -d 1 -t snapshot -o name "${REMOTE_POOL_NAME}" 2>/dev/null | wc -l)"

if [ "${REMOTE_SNAP_COUNT}" -eq 0 ]; then
    #
    # No snapshots present on the receiving side. Use a full recursive stream.
    #
    zfs send -R "${SNAPSHOT_NAME}" \
        | ${SEND_TO} zfs receive -v -s -d -u -F "${REMOTE_POOL_NAME}"
else
    #
    # Remote side already has snapshots. Find the oldest local snapshot by creation time.
    # The script determines the earliest local snapshot to use as the incremental base.
    #
    LAST_COMMON_SNAP="$(
        for snap in $(zfs list -H -r -d 1 -t snapshot -o name "${LOCAL_POOL_NAME}"); do
            zfs get -H -p -o name,value creation "${snap}"
        done \
        | sort -r -n -k 2 \
        | tail -n 1 \
        | cut -f 1
    )"

    zfs send -I "${LAST_COMMON_SNAP}" -R "${SNAPSHOT_NAME}" \
        | ${SEND_TO} zfs receive -v -s -d -u -F "${REMOTE_POOL_NAME}"
fi

###############################################################################
# Optional cleanup logic below is commented out.
# You can re-enable snapshot expiry or bookmark logic once you finalise policy.
###############################################################################

# Example: destroy older snapshots beyond a specified retention count.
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
