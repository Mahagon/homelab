# Storage and backups

## Disk layout

| Mount | Disk | StorageClass | Purpose |
| --- | --- | --- | --- |
| `/` | SSD | - | Fedora CoreOS root (read-only) |
| `/var` | SSD | - | K3s state and container images |
| `/var/lib/homelab` | SSD | `local-path-ssd` | PostgreSQL, Redis and app config |
| `/var/mnt/data` | HDD | `local-path-hdd` | Jellyfin media and Paperless documents |
| `/var/mnt/backup` | USB | - | restic repository |

The server boots without the USB drive, but backup jobs fail until it is
mounted. It is found by its ext4 label `Backup` and mounts when you plug it in.
To prepare a new drive, create one partition and format it. This erases the
partition, so check the device name with `lsblk` first:

```bash
sudo mkfs.ext4 -L Backup /dev/sdX1
```

## Schedule and retention

[![Backup data flow: two CronJobs send database dumps and volumes through restic to the USB drive](diagrams/backup.svg)](diagrams/backup.mmd)

| Job | Runs (UTC) | Contents | Snapshots kept |
| --- | --- | --- | --- |
| `homelab-backup-daily` | Mon-Sat 01:00 | SSD volumes, PostgreSQL dump, Paperless media | 7 daily, 4 weekly, 6 monthly |
| `homelab-backup-weekly` | Sat 03:00 | All HDD volumes | 8 weekly |

There is no backup on Sunday because Fedora CoreOS installs updates and reboots
between 03:00 and 05:00 UTC.

## Save the restic password

secret-generator creates the password in the cluster and stores it nowhere
else. If the SSD is lost, nobody can decrypt the USB backup without it. Store a
copy offline right after the first sync. The Vaultwarden instance in this
cluster is not a safe place, because it would be lost together with the SSD.

```bash
kubectl get secret restic-credentials -n backup -o jsonpath='{.data.password}' | base64 -d
```

## List snapshots

The pod reads the password from the cluster Secret, so it does not end up in
your shell history. The repository is mounted read-only.

```bash
kubectl run restic-snapshots -n backup --rm -i --restart=Never \
  --image=restic/restic:0.20.0 --overrides='{
  "spec": {
    "volumes": [{"name": "backup", "hostPath": {"path": "/var/mnt/backup", "type": "Directory"}}],
    "containers": [{
      "name": "restic-snapshots",
      "image": "restic/restic:0.20.0",
      "args": ["snapshots", "--no-lock"],
      "env": [
        {"name": "RESTIC_REPOSITORY", "value": "/backup/restic-repo"},
        {"name": "RESTIC_PASSWORD", "valueFrom": {"secretKeyRef": {"name": "restic-credentials", "key": "password"}}}
      ],
      "volumeMounts": [{"name": "backup", "mountPath": "/backup", "readOnly": true}]
    }]
  }
}'
```

Use the restic version from
[`backup-cronjob.yaml`](../k8s/apps/backup/manifests/backup-cronjob.yaml).
