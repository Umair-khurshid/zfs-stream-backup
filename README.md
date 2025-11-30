# ZFS Stream Backup

This repository contains a small and portable shell script that automates ZFS snapshot creation and backup operations. The script creates a recursive snapshot of a dataset, then sends it either locally or to a remote host. It chooses between a full send and an incremental send based on the presence of snapshots on the receiving side.

The design avoids bookmarks and relies only on standard ZFS send and ZFS receive features. It is suitable for scheduled backup jobs or simple replication setups between machines.

## Features

* Recursive snapshot creation with timestamped names  
* Local or remote ZFS receive targets  
* Automatic choice between full and incremental sends  
* No dependency on bookmarks  
* Optional configuration through `/usr/local/etc/zfsbackup.conf`  
* Safe quoting and predictable behavior  

## Requirements

* ZFS installed on both sending and receiving systems  
* SSH access if sending to a remote host  
* The helper file `_routines.inc.sh` must provide the `zpool_name` function  

## Basic usage

Run the script directly:

```
./zfsbackup.sh
```

By default it detects the pool for the root dataset and creates a snapshot named with the current date and time. The script then sends the snapshot to the pool named `backup` on the local system unless configuration variables override this behavior.

## Configuration

You can override default settings in `/usr/local/etc/zfsbackup.conf`. For example:
```
LOCAL_POOL_NAME="tank"
REMOTE_HOST="backupserver"
REMOTE_USER="storage"
REMOTE_POOL_NAME="tankbackup"
```
## Notes

* Incremental sends are based on the earliest local snapshot since bookmarks are not used.  
* The script includes commented logic for snapshot retention. Users can enable it once they define their retention policy.  

