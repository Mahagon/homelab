# Installation

These steps take the server from an empty disk to a cluster managed by Argo CD.
Run commands on your workstation unless a step says otherwise.

## Prerequisites

- A USB stick for the Fedora CoreOS installer
- A workstation on the same network with `podman`, `kubectl`, `helm` and
  `python3`
- A domain on Cloudflare and an API token with DNS Edit and Zone Read
- Two GitHub OAuth apps, one for Argo CD and one for Paperless-ngx (the
  bootstrap script prints the URLs to enter)
- A Grafana Cloud stack and an API token with the `metrics:write`, `logs:write`
  and `traces:write` scopes

The Alexa integration also needs AWS and Amazon Developer accounts and a
separate Cloudflare token. See [home-assistant-alexa.md](home-assistant-alexa.md).

> [!NOTE]
> In a fork, replace `https://github.com/Mahagon/homelab.git` in
> `k8s/apps/app-of-apps.yaml` and every `application.yaml`. Otherwise Argo CD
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

## 2. Create the Argo CD deploy key

Argo CD reads this repository over SSH. Leave the passphrase empty, because
Argo CD cannot prompt for one.

```bash
ssh-keygen -t ed25519 -C "argocd@homelab" -f ~/.ssh/id_ed25519_argocd
```

On GitHub, open Settings → Deploy keys → Add deploy key and paste the contents
of `~/.ssh/id_ed25519_argocd.pub`. Leave "Allow write access" unchecked.

## 3. Bootstrap Argo CD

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
the same way and filled into the manifests when Argo CD syncs.

```bash
DOMAIN=example.com EMAIL=you@example.com REPO_URL=git@github.com:Mahagon/homelab.git \
  k8s/bootstrap/bootstrap.sh
```

The OTLP endpoint must be in `host:port` form. If an existing Grafana Cloud
secret lacks the OTLP fields, run the script again to add them; it keeps the
other values.

## 4. Deploy the apps

```bash
kubectl apply -f k8s/apps/app-of-apps.yaml
kubectl get applications -n argocd
```

Argo CD now deploys everything in `k8s/apps/`. On the first sync,
kubernetes-secret-generator creates the internal passwords,
kubernetes-replicator copies the PostgreSQL and Redis passwords to the apps
that need them, and external-dns creates the DNS records.

## 5. Save the restic password

> [!IMPORTANT]
> The backup password exists only inside the cluster. Without a copy elsewhere,
> the backups are unreadable if the SSD dies.

Follow [Save the restic password](backup.md#save-the-restic-password).
