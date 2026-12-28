# Installation

These steps take the server from an empty disk to a cluster managed by Flux.
Run commands on your workstation unless a step says otherwise.

## Prerequisites

- A USB stick for the Fedora CoreOS installer
- A workstation on the same network with `podman`, `kubectl` and `python3`
- A domain on Cloudflare and an API token with DNS Edit and Zone Read
- A GitHub OAuth app for Paperless-ngx (the bootstrap script prints the URLs to
  enter)
- A Grafana Cloud stack and an API token with the `metrics:write`, `logs:write`
  and `traces:write` scopes

The Alexa integration also needs AWS and Amazon Developer accounts and a
separate Cloudflare token. See [home-assistant-alexa.md](home-assistant-alexa.md).

> [!NOTE]
> In a fork, replace `https://github.com/Mahagon/homelab.git` in
> `k8s/flux/flux-system/sync.yaml` and push the change first. Otherwise Flux
> keeps deploying from this repository.

## 1. Install Fedora CoreOS

Replace the SSH public keys in `butane/config.bu` with your own. Check the disk
names and the network settings too, because they match this specific machine.
Then create the Ignition file:

```bash
podman run --interactive --rm \
  quay.io/coreos/butane:release \
  --pretty --strict < butane/config.bu > butane/config.ign
```

Download the installer and write it to the USB stick. `dd` overwrites the
target, so check the device name with `lsblk` first.

```bash
podman run --privileged --rm \
  -v .:/data -w /data \
  quay.io/coreos/coreos-installer:release \
  download -s stable -p metal -f iso

sudo dd if=fedora-coreos-*.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

Serve the Ignition file to the local network:

```bash
sudo firewall-cmd --add-port=8080/tcp
python3 -m http.server 8080 --directory butane
```

Boot the server from the USB stick and run the installer there:

```bash
sudo loadkeys de                    # optional: German keyboard layout
lsblk -o NAME,SIZE,MODEL,TRAN       # find the 256 GB SSD
sudo vgchange -an                   # only if the disk has old LVM volumes

sudo coreos-installer install /dev/sda \
  --insecure-ignition \
  --ignition-url http://<workstation-ip>:8080/config.ign
```

Reboot the server. K3s installs itself on first boot through
`install-k3s.service`. Afterwards, stop the web server and close the port on
your workstation:

```bash
sudo firewall-cmd --remove-port=8080/tcp
```

## 2. Bootstrap Flux

Check that K3s is running and copy the kubeconfig, which only root can read on
the node. This overwrites an existing `~/.kube/config`.

```bash
ssh core@<server-ip> sudo systemctl status k3s
mkdir -p ~/.kube
(umask 077 && ssh core@<server-ip> sudo cat /etc/rancher/k3s/k3s.yaml > ~/.kube/config)
sed -i 's/127.0.0.1/<server-ip>/' ~/.kube/config
```

Run the bootstrap script. It asks for the Cloudflare, GitHub and Grafana Cloud
credentials and stores them in cluster Secrets. The domain and email are stored
the same way, and Flux fills them into the manifests.

```bash
DOMAIN=example.com EMAIL=you@example.com k8s/bootstrap/bootstrap.sh
```

The OTLP endpoint must be in `host:port` form. If an existing Grafana Cloud
secret lacks the OTLP fields, run the script again to add them; it keeps the
other values.

## 3. Watch the apps start

As its last step, the script starts the sync, and Flux deploys everything in
`k8s/flux/apps/`. Some apps fail at first and are retried until the ones they
depend on are ready.

```bash
kubectl -n flux-system get kustomizations --watch
```

kubernetes-secret-generator creates the internal passwords,
kubernetes-replicator copies the PostgreSQL and Redis passwords to the apps
that need them, and external-dns creates the DNS records.

Two apps wait for Secrets that the bootstrap script does not create:

- `cloudflared` needs the tunnel token. See
  [step 6 of the Alexa guide](home-assistant-alexa.md#6-enable-k3s-network-policy-and-deploy-the-connectors).
- `ip-bans` needs its API tokens and list IDs. See the
  [ip-bans README](../k8s/apps/ip-bans/README.md). Its jobs fail until then.

[flux.md](flux.md) covers everyday use, including how to find out why an app is
not ready.

## 4. Save the restic password

> [!IMPORTANT]
> The backup password exists only inside the cluster. Without a copy elsewhere,
> the backups are unreadable if the SSD dies.

Follow [Save the restic password](backup.md#save-the-restic-password).
