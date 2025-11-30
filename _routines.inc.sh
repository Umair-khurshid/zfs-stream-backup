##### Logging helpers

# __log(prefix, color_code, message)
# Prints a colored log entry with script name included.
__log()
{
    printf '[ \033[%d;01m%s\033[0m ] %s: %s\n' "$2" "$1" "$(basename "$0")" "$3"
    return 0
}

# debug(message)
debug()
{
    __log 'DEBUG' 30 "$1"
    return $?
}

# info(message)
info()
{
    __log 'INFO' 32 "$1"
    return $?
}

# warn(message)
warn()
{
    __log 'WARN' 33 "$1"
    return $?
}

# err(message)
err()
{
    __log 'ERR' 31 "$1"
    exit 1
}

# ask(prompt)
ask()
{
    local YES_OR_NO
    read -r -p "${1} [y/N] " YES_OR_NO
    case "$YES_OR_NO" in
        [yY][eE][sS]|[yY])
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

##### World related helpers (FreeBSD)

# lazily_rebuild_world(system_directory)
# Rebuilds world only if sources changed or if freebsd-version is missing in DESTDIR.
lazily_rebuild_world()
{
    if [ ! -d /usr/src ]; then
        err "FreeBSD sources are missing. You may need to run: svnlite checkout svn://svn.freebsd.org/base/releng/$(freebsd-version -u | cut -f1 -d '-') /usr/src"
    fi

    local SVN_RELEASE_BEFORE
    SVN_RELEASE_BEFORE="$(svnlite info /usr/src | awk '/Revision/ {print $2}')"

    echo "Updating sources..."
    svnlite update /usr/src > /dev/null 2>&1

    local SVN_RELEASE_AFTER
    SVN_RELEASE_AFTER="$(svnlite info /usr/src | awk '/Revision/ {print $2}')"

    # Rebuild if source version changed or if freebsd-version binary is absent.
    if [ "$SVN_RELEASE_BEFORE" -ne "$SVN_RELEASE_AFTER" ] || [ ! -x "$1/bin/freebsd-version" ]; then
        info "Compiling world, this may take some time..."
        make -C /usr/src -j "$(( $(sysctl -n hw.ncpu) + 1 ))" \
            buildworld \
            NO_CLEAN="${SKIP_CLEAN_ON_BUILDWORLD}" \
            WITHOUT_DEBUG_FILES=YES \
            > /dev/null 2>&1
        return 0
    else
        info "World is up to date, no rebuild required"
        return 1
    fi
}

# lazily_update_world(system_directory)
# Installs world only when the installed version does not match the built version.
lazily_update_world()
{
    local CURRENT_VERSION
    if [ -x /usr/obj/usr/src/bin/freebsd-version/freebsd-version ]; then
        CURRENT_VERSION="$(/usr/obj/usr/src/bin/freebsd-version/freebsd-version -u)"
    else
        CURRENT_VERSION="uninstalled"
    fi

    if [ "$("$1/bin/freebsd-version" -u)" != "$CURRENT_VERSION" ]; then
        mergemaster -p -D "$1"
        info "Installing world..."
        make -C /usr/src \
            installworld \
            DESTDIR="$1" \
            WITHOUT_DEBUG_FILES=YES \
            > /dev/null 2>&1
        mergemaster -PUFi --run-updates=always -D "$1"
        return 0
    else
        info "Installed world is current, skipping installation"
        return 1
    fi
}

##### ZFS helpers

# is_on_zfs(directory)
# Checks whether a directory resides on a ZFS dataset.
is_on_zfs()
{
    # df can fail with set -e so the command is wrapped through grep logic
    if df -T "$1" | tail -n 1 | awk '{print $2}' | grep -q '^zfs$'; then
        return 0
    else
        return 1
    fi
}

# zpool_name(directory_or_dataset)
# Extracts the pool name from a dataset. Returns nothing if ZFS is not applicable.
zpool_name()
{
    # Avoids set -e failures by catching command errors
    ( zfs get -Ho value name "$1" 2>/dev/null | cut -d / -f 1 ) || true
}
