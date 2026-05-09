# ZFS Stream Backup

A portable shell script for automated ZFS snapshot replication. The script creates recursive snapshots with timestamped names and transfers them either locally or to a remote system using standard zfs send and zfs receive operations. It automatically selects between full and incremental replication streams based on shared snapshots between the sender and receiver.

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
 

